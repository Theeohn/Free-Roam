-- FREE ROAM / follow: party followers off the grid (0.6.0).
--
-- lib/trail.lua walks a follower along the player's real path; this module
-- puts that walk onto the followers the game and the follower mods actually
-- draw, on every generation:
--
--   Gen 1   src.world.PikachuFollower (Yellow's Pikachu, and the companion
--           Vivid Worlds OG drives with HG/SS art)
--   Gen 2   src.world.gen2.Follower (the same, Gold / Silver / Crystal)
--   Gen 3   src.world.game3.Follower (Wilds of Hoenn's companion, HG/SS or
--           PMD art)
--   Untamed Tohjo (Gen 1 / 2): its own map NPC wearing OWM_FOLLOWER_SLOT
--   Untamed Advanced (Gen 3): its own pooled actor (exports.engine.FOLLOWER)
--
-- None of those mods know about Free Roam, so everything they need is done
-- from here, and done so that what they read is always something the grid
-- game could have produced:
--
--   * the cell (cellX / cellY) is a whole cell, the one under the follower's
--     centre; px / py are whole pixels; facing is one of the four
--     directions; a moving follower always has a whole-cell target, a still
--     one has none (Gen 3 Untamed: its own cell, as it keeps it). Each
--     engine's own step for the follower is switched off while it is ours
--     (an NPC update that would interpolate it back onto the grid, or index
--     a direction table with a facing it never expected).
--   * facing comes from where the follower is really heading, quantised
--     with the player's sticky 45-degree rule and held a few frames before
--     it turns, so the four-direction GBC, HG/SS and PMD sheets never strobe
--     on a diagonal. Things another mod does after us (a step it starts, a
--     facing it sets) are put right for the draw and put back after it.
--   * the walk cycle runs on distance walked, slowed on diagonals like the
--     player's: Gen 1's leg clock, Gen 2's step frames, the HG/SS walk hold
--     both Wooble mods time from stepFrames, the PMD walk clock (scaled
--     through its renderer's walkMul) and Untamed Advanced's anim clock.
--   * the HG/SS and PMD art a Wooble mod spaces out behind a large follower
--     (renderer pushX / pushY, along the facing) is turned to point back
--     along the follower's real heading for the draw, eased, and put back
--     before that mod's own tick reads it again.
--   * the follower is drawn held with the player (lib/smoothscroll), so on a
--     diagonal it keeps its exact distance on screen instead of wobbling by
--     the sub-pixel; Gen 2 places it at its exact position the same way it
--     places the player.
--
-- The follower is handed back to its own code -- set down on its cell, at
-- once -- whenever that code needs it: a script or cutscene that moves it,
-- Yellow's counter hop and its scripted scenes, Untamed Advanced's ball,
-- talk and scripts, the option set to GRID, or Free Roam off. Every wrap
-- here is pcall-guarded: a failure is logged once and the follower is left
-- to its own code, never broken.

local V = ...
local C = V.core
local T = V.require("trail")

local M = {}

local floor, sqrt, abs = math.floor, math.sqrt, math.abs
local unpack = table.unpack or unpack

local DIRS = { up = true, down = true, left = true, right = true }
local FORWARD = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

M.SEAM_WINDOW = 6     -- frames after a map seam a jump of the follower is a seam's
M.JUMP = 40           -- a player jump longer than this is a teleport
M.PUSH_EASE = 0.15    -- the art's spacing turns this share of the way a frame
M.PUSH_GROW = 0.12    -- its length eases this share of the way a frame
M.PUSH_GROW_MAX = 1   -- px a frame it grows or shrinks at most (at a walk's pace)
M.PUSH_PACE_MIN = 0.3 -- the least share of that, settling or barely moving
M.PUSH_WALK_MIN = 0.3 -- px a frame: a follower moving less is settling, not walking
M.PUSH_WALK_HOLD = 8  -- frames its spacing keeps the heading after the last step
M.PUSH_SETTLED = 4    -- frames the mod's own spacing holds still before it counts
M.PUSH_SWING = 1      -- px a frame the end of the spacing swings round at most (walk pace)
M.PUSH_STILL = 0.05   -- px a frame: the mod's spacing moving less has settled
M.PUSH_HOLD = 0.65    -- px past its pixel the art's true spot goes before it moves on
M.UNTAMED_SLOT = "OWM_FOLLOWER_SLOT"

-- ------- options ------------------------------------------------------------

function M.free()
  return V.option("enabled", true) ~= false and V.option("follower", "free") ~= "grid"
end

-- ------- the record ---------------------------------------------------------

local records = setmetatable({}, { __mode = "k" })

function M.newRecord(kind, gap)
  local rec = {
    kind = kind, trail = T.new(), npc = nil, map = nil, active = false,
    wx = nil, wy = nil, preNpc = nil, prePx = nil, prePy = nil,
    seamSeen = V.seamSerial or 0, seamAge = 99,
    ux = 0, uz = 1, cadence = 1, stepFrames = 16,
    dArgs = { n = 0 }, drawing = false,
  }
  rec.trail.gap = gap
  records[rec] = true
  return rec
end

local function whole(v) return floor(v + 0.5) end

-- the frames one cell of walking takes at the pace the follower walks, for
-- an engine or mod that times the walk cycle from a step length
local function framesPerCell(rec)
  local t = rec.trail
  local pace = (t.pace or 1) * C.animRate(t.dirX, t.dirZ)
  if pace < 1e-3 then return rec.stepFrames or 16 end
  local f = whole(16 / pace)
  if f < 2 then f = 2 elseif f > 64 then f = 64 end
  return f
end

-- this frame's walk cadence relative to the game's own (TRUE PACE, diagonals)
local function cadence(rec)
  local native = tonumber(V.followNative)
  local pace = tonumber(V.followPace)
  local k = 1
  if native and native > 1e-3 and pace then k = pace / native end
  k = k * C.animRate(rec.trail.dirX, rec.trail.dirZ)
  if k < 0.4 then k = 0.4 elseif k > 1.25 then k = 1.25 end
  return k
end

-- seams: the arms bump V.seamSerial when a map connection is crossed
local function seamRecent(rec)
  local serial = V.seamSerial or 0
  if serial ~= rec.seamSeen then
    rec.seamSeen, rec.seamAge = serial, 0
  else
    rec.seamAge = rec.seamAge + 1
  end
  return rec.seamAge <= M.SEAM_WINDOW
end

local function cellMultiple(v)
  return abs(v - 16 * whole(v / 16)) < 1e-6
end

-- the player crossed a seam: carry the trail into the new map's coordinates
-- by the whole cells the player's own position jumped
local function carryAcross(t, px, pz)
  if not t.lastPX then return false end
  local jx, jz = px - t.lastPX, pz - t.lastPZ
  local rx, rz = 16 * whole(jx / 16), 16 * whole(jz / 16)
  if rx == 0 and rz == 0 then return false end
  if abs(jx - rx) > 6 or abs(jz - rz) > 6 then return false end
  T.translate(t, rx, rz)
  return true
end

-- Before the follower's own update: what it looked like coming in, so a
-- move made by anything else since our last frame can be told apart from
-- the one its own update is about to make.
function M.pre(rec, npc)
  rec.preNpc = npc
  if npc then rec.prePx, rec.prePy = npc.px, npc.py else rec.prePx, rec.prePy = nil, nil end
end

-- Follow one frame. `npc` is the follower table (an engine npc or an actor),
-- `mapKey` identifies the map it is on. Returns true when the trail moved
-- it this frame (the caller then writes it).
function M.track(rec, npc, mapKey)
  local px, pz = nil, nil
  if V.playerCenter then px, pz = V.playerCenter() end
  if not (px and pz and npc and tonumber(npc.px) and tonumber(npc.py)) then return false end
  local t = rec.trail
  local seam = seamRecent(rec)
  local nx, nz = npc.px + 8, npc.py + 8
  local fresh = false
  if not rec.active or rec.npc ~= npc or rec.map ~= mapKey then
    -- a new follower (a map change re-makes it), or ours again after a
    -- hand-back: start from where its own code put it -- unless it is the
    -- same follower re-made across a seam, which carries the trail on
    local carried = rec.active and seam and t.fx ~= nil and carryAcross(t, px, pz)
    if not carried then T.reset(t, nx, nz, px, pz, npc.facing); fresh = true end
  elseif rec.preNpc == npc and rec.prePx
      and (rec.prePx ~= rec.wx or rec.prePy ~= rec.wy) then
    -- moved by something else since we placed it: a seam's rebase (whole
    -- cells) is carried; a script or a mod putting it somewhere is adopted
    local jx, jz = rec.prePx - (rec.wx or rec.prePx), rec.prePy - (rec.wy or rec.prePy)
    if seam and cellMultiple(jx) and cellMultiple(jz) then
      T.translate(t, jx, jz)
    else
      T.reset(t, rec.prePx + 8, rec.prePy + 8, px, pz, npc.facing)
      fresh = true
    end
  elseif t.lastPX then
    -- the player jumped without a seam (a warp inside the map, a teleport):
    -- set it down on them, the way the game re-makes it after a warp
    local jx, jz = px - t.lastPX, pz - t.lastPZ
    if jx * jx + jz * jz > M.JUMP * M.JUMP and not (seam and carryAcross(t, px, pz)) then
      T.reset(t, px, pz, px, pz, t.facing)
      fresh = true
    end
  end
  rec.npc, rec.map, rec.active = npc, mapKey, true
  local facing = nil
  if V.playerFacing then
    local okF, f = pcall(V.playerFacing)
    if okF and DIRS[f] then facing = f end
  end
  T.step(t, px, pz, V.followPace, facing, V.cellOpen)
  rec.stepFrames = framesPerCell(rec)
  rec.cadence = cadence(rec)
  -- the direction the art's spacing points back along: the heading while it
  -- walks, its facing standing still (where the mod's own spacing points),
  -- eased so neither a turn nor a stop jumps the art
  -- (walking: held a few frames past the last step, so the small steps of
  -- settling in behind the player never flick it between the two)
  if t.moved > M.PUSH_WALK_MIN and tonumber(t.hx) and tonumber(t.hz) then
    rec.pushWalk = M.PUSH_WALK_HOLD
  elseif (rec.pushWalk or 0) > 0 then
    rec.pushWalk = rec.pushWalk - 1
  end
  -- Standing, it keeps the line it last walked: turned to its facing at
  -- every stop and back onto the heading at every start, a large sprite's
  -- spacing swung out and back each time instead of settling. Only a
  -- follower with no line yet (just set down: a map change, a hand-back)
  -- takes its facing's.
  if fresh then rec.pushHeaded, rec.artX, rec.artY = false, nil, nil end
  local fx, fz
  if (rec.pushWalk or 0) > 0 and tonumber(t.hx) and tonumber(t.hz)
     and t.hx * t.hx + t.hz * t.hz > 1e-6 then
    fx, fz = t.hx, t.hz
    rec.pushHeaded = true
  elseif rec.pushHeaded then
    fx, fz = rec.ux, rec.uz
  else
    local d = FORWARD[t.facing] or FORWARD.down
    fx, fz = d[1], d[2]
    if fresh then rec.ux, rec.uz = fx, fz end
  end
  local ox, oz = rec.ux, rec.uz
  local ux = ox + (fx - ox) * M.PUSH_EASE
  local uz = oz + (fz - oz) * M.PUSH_EASE
  local ul = sqrt(ux * ux + uz * uz)
  if ul > 1e-3 then ux, uz = ux / ul, uz / ul else ux, uz = fx, fz end
  -- a large sprite's spacing swings no faster than PUSH_SWING px a frame at
  -- its end (a hard turn swung a big one round in a few frames, a jump)
  -- (both limits scale with the pace the follower really walks: at TRUE
  -- PACE's slow walk, a swing at the walk's own limit outran the walk)
  local spd = rec.pushSpd or 1
  spd = spd + ((t.moved or 0) - spd) * 0.1
  rec.pushSpd = spd
  local k = spd < M.PUSH_PACE_MIN and M.PUSH_PACE_MIN or (spd > 1 and 1 or spd)
  rec.pushK = k
  local m = rec.pushM
  if m and m > M.PUSH_SWING * k then
    local cross, dot = ox * uz - oz * ux, ox * ux + oz * uz
    local ang = math.atan2(cross, dot)
    local cap = M.PUSH_SWING * k / m
    if abs(ang) > cap then
      local a = cap * (ang > 0 and 1 or -1)
      local c, s2 = math.cos(a), math.sin(a)
      ux, uz = ox * c - oz * s2, ox * s2 + oz * c
    end
  end
  rec.ux, rec.uz = ux, uz
  V.try("follow.push_tick", M.pushTick, rec, npc)
  return true
end

-- the whole-pixel spot and cell the trail puts the follower on
local function spot(rec)
  local t = rec.trail
  local wx, wy = whole(t.fx - 8), whole(t.fz - 8)
  -- the cell from the whole pixel, as the engines take it (cell = px / 16
  -- rounded), so the two can never disagree on a cell line
  return wx, wy, floor((wx + 8) / 16), floor((wy + 8) / 16)
end
M.spot = spot

-- The pixel the follower is DRAWN at. Held with the player (lib/smoothscroll
-- draws it in the player's unshifted layer), its whole pixel is taken from
-- the position minus the player's sub-pixel: walking in step with the
-- player it then keeps one exact distance from them on screen, frame after
-- frame. Unheld, simply its own whole pixel.
function M.drawSpot(rec, held)
  local t = rec.trail
  local sx, sy = 0, 0
  if held and V.subpixel then sx, sy = V.subpixel.x or 0, V.subpixel.y or 0 end
  return whole(t.fx - 8 - sx), whole(t.fz - 8 - sy)
end

local function layer()
  local L = V.layer
  if L and type(L.capture) == "function" then return L end
  return nil
end

local function willHold()
  local L = layer()
  return L ~= nil and type(L.willHold) == "function" and L.willHold() == true
end
M.willHold = willHold

-- ------- Wooble's art spacing (Wilds of Hoenn, Vivid Worlds OG) -------------

-- the renderer a Wooble mod hung on the follower (Vivid OG wraps it in a
-- sprite proxy), when it is one that spaces its art out (pushX / pushY)
local function woobleRenderer(npc)
  local s = npc and npc.sprite
  if type(s) ~= "table" then return nil end
  if rawget(s, "_wilds") then s = rawget(s, "renderer") end
  if type(s) ~= "table" then return nil end
  -- only a renderer that really carries numbers there (a sprite object
  -- whose metatable answers every key must never be taken for one)
  if type(s.pushX) ~= "number" and type(s.largePushback) ~= "number" and s.isPmd ~= true then
    return nil
  end
  return s
end
M.woobleRenderer = woobleRenderer

-- The mod's own spacing, as it stands: its offset (pushX / pushY), else
-- the size it spaces a large sprite by along the facing (largePushback).
local function modPush(r, facing)
  local bx, by = r.pushX, r.pushY
  if type(bx) == "number" and type(by) == "number" then return bx, by end
  local p = tonumber(r.largePushback) or 0
  return (facing == "left" and p) or (facing == "right" and -p) or 0,
    (facing == "up" and p) or (facing == "down" and -p) or 0
end

-- The length of the art's spacing, each frame (lib/follow's track).
--
-- The mod spaces a large sprite by a length that depends on the way it faces
-- (none walking down, its height walking up, how far its head reaches
-- sideways), and eases from one to the next when the facing changes. Turned
-- onto the follower's real heading, that easing is a length that shrinks and
-- grows again on every change of facing: the art pushed out and pulled back
-- along the heading. So the length the mod SETTLES on for each facing is
-- learned (its offset, once the easing is done: on the facing's own axis
-- only, and still), the four are blended by the real heading -- so the length
-- moves only as the heading turns -- and eased.
local function learnedLen(learned, face, f, now)
  local v = learned[face]
  if v == nil then v = learned[f] or now end
  return v
end

function M.pushTick(rec, npc)
  local r = woobleRenderer(npc)
  if not r then rec.pushM = nil; return end
  if rec.pushRend ~= r then
    -- a new sprite (a swap, a map change): its own lengths
    rec.pushRend, rec.pushBy, rec.pushM, rec.pushLX, rec.pushLY = r, {}, nil, nil, nil
    rec.pushLF, rec.pushStill = nil, 0
  end
  local f = npc.facing
  local bx, by = modPush(r, f)
  local learned = rec.pushBy
  -- settled on this facing's axis: all but unchanged for a few frames (one
  -- frame alike can be a pause between two of the mod's easing ticks; the
  -- HG/SS style's spacing eases home by a share of what is left, so it never
  -- quite stops)
  local lx, ly = rec.pushLX, rec.pushLY
  if lx and abs(bx - lx) < M.PUSH_STILL and abs(by - ly) < M.PUSH_STILL and rec.pushLF == f then
    rec.pushStill = (rec.pushStill or 0) + 1
  else
    rec.pushStill = 0
  end
  rec.pushLX, rec.pushLY, rec.pushLF = bx, by, f
  local still = rec.pushStill >= M.PUSH_SETTLED
  local along, across
  if f == "left" or f == "right" then along, across = bx, by else along, across = by, bx end
  if DIRS[f] and still and abs(across) < M.PUSH_STILL then learned[f] = abs(along) end
  -- the length for each facing: what it settled on, else (not seen yet) the
  -- length it has on its own axis now
  local now = abs(along)
  local ux, uz = rec.ux or 0, rec.uz or 1
  local wx, wz = ux * ux, uz * uz
  local sum = wx + wz
  local target
  if sum < 1e-6 then
    target = learnedLen(learned, f, f, now)
  else
    target = (wx * learnedLen(learned, ux >= 0 and "right" or "left", f, now)
      + wz * learnedLen(learned, uz >= 0 and "down" or "up", f, now)) / sum
  end
  local m = rec.pushM
  if m == nil then
    m = target
  else
    local d = (target - m) * M.PUSH_GROW
    local lim = M.PUSH_GROW_MAX * (rec.pushK or 1)
    if d > lim then d = lim elseif d < -lim then d = -lim end
    m = m + d
    if abs(target - m) < 0.02 then m = target end
  end
  rec.pushM = m
end

-- Point the mod's spacing back along the follower's real heading (eased),
-- for the draw, at the length pushTick eased (the mod's own lengths).
function M.rotatePush(rec, npc)
  if rec.pushSaved or not rec.active then return end
  local r = woobleRenderer(npc)
  if not r then return end
  local m = rec.pushM
  if m == nil or rec.pushRend ~= r then
    local bx, by = modPush(r, npc.facing)
    m = sqrt(bx * bx + by * by)
  end
  -- (once its lengths are being read, always ours, none included: the mod's
  -- own spacing easing home from a turn by ever smaller fractions moved the
  -- art a fraction back and forth where ours is none)
  if rec.pushM == nil and m < 0.5
     and not (type(r.pushX) == "number" and (abs(r.pushX) >= 0.5 or abs(r.pushY or 0) >= 0.5)) then
    return
  end
  rec.pushR, rec.pushOX, rec.pushOY = r, r.pushX, r.pushY
  -- the art lands on the exact spot (the follower's true position plus the
  -- spacing), rounded once: the mod adds its rounded spacing to the
  -- follower's whole pixel, and two roundings stepped the art back a pixel
  -- now and then as it went
  local nx, ny = -rec.ux * m, -rec.uz * m
  rec.pushNX, rec.pushNY = nx, ny
  -- (Gen 2 draws the follower at its exact spot, scaled to the window: there
  -- the spacing stays exact too, and the window's pixels round it once.
  -- Gen 1 places it in the follower's own draw, once the world pass has
  -- said whether the follower is held with the player this frame; Gen 3's
  -- actor is made inside that pass, so here)
  if rec.gen == 3 then nx, ny = M.placePush(rec, willHold()) end
  r.pushX, r.pushY = nx, ny
  rec.pushWX, rec.pushWY = nx, ny
  rec.pushSaved = true
end

-- The art lands on the exact spot (the follower's true position plus the
-- spacing), rounded once: the mod adds its rounded spacing to the
-- follower's whole pixel, and two roundings stepped the art back a pixel
-- now and then as it went. And it is held on its pixel until its true spot
-- is clearly past the next one's edge: where the art all but stands still
-- (on the turn where the spacing grows while the follower walks away from
-- it), a true spot on a pixel edge flickered a pixel back and forth.
-- Returns the whole-pixel spacing from the follower's drawn pixel.
function M.placePush(rec, held)
  local nx, ny = rec.pushNX or 0, rec.pushNY or 0
  local t = rec.trail
  if not (t and tonumber(t.fx) and tonumber(t.fz)) then return nx, ny end
  local sx, sy = 0, 0
  if held and V.subpixel then sx, sy = V.subpixel.x or 0, V.subpixel.y or 0 end
  local ex, ey = t.fx - 8 - sx, t.fz - 8 - sy
  local bx, by = M.drawSpot(rec, held)
  local ax, ay = ex + nx, ey + ny
  local qx, qy = whole(ax), whole(ay)
  local lx, ly = rec.artX, rec.artY
  if lx and abs(ax - lx) < M.PUSH_HOLD and abs(ay - ly) < M.PUSH_HOLD then qx, qy = lx, ly end
  rec.artX, rec.artY = qx, qy
  return qx - bx, qy - by
end

function M.restorePush(rec)
  if not rec.pushSaved then return end
  rec.pushSaved = false
  local r = rec.pushR
  rec.pushR = nil
  if r and r.pushX == rec.pushWX and r.pushY == rec.pushWY then
    r.pushX, r.pushY = rec.pushOX, rec.pushOY
  end
end

-- PMD art (Wilds of Hoenn) walks on its own tick clock: scale its walk by
-- the follower's cadence for the advance the mod runs each tick
local function wrapPmd(rec, npc)
  local r = woobleRenderer(npc)
  if not (r and r.isPmd == true) or rawget(r, "_frCadence") then return end
  local base = r.advance
  if type(base) ~= "function" then return end
  rawset(r, "_frCadence", true)
  rawset(r, "advance", function(self, moving, ...)
    local k = rec.cadence or 1
    if not (rec.active and moving and k ~= 1 and rec.npc and rec.npc.sprite == self) then
      return base(self, moving, ...)
    end
    local mul = self.walkMul
    self.walkMul = (tonumber(mul) or 1) * k
    local ok, a, b = pcall(base, self, moving, ...)
    self.walkMul = mul
    if not ok then error(a, 0) end
    return a, b
  end)
end
M.wrapPmd = wrapPmd

-- ------- writing an engine npc (Gen 1 / Gen 2 / Gen 3 follower, Untamed) ---

-- the fields every engine's follower is read by, always in a shape the grid
-- game could produce. `gen` picks the leg clock and the engine's extras.
function M.writeNpc(rec, npc, gen, map)
  local t = rec.trail
  local wx, wy, cx, cy = spot(rec)
  local moving = t.moved > 1e-4
  local oldX, oldY = npc.cellX, npc.cellY
  npc.cellX, npc.cellY = cx, cy
  npc.px, npc.py = wx, wy
  npc.moving = moving
  if moving then
    local ax, ay = T.aheadCell(t, cx, cy)
    npc.targetX, npc.targetY = ax, ay
  else
    npc.targetX, npc.targetY = nil, nil
  end
  npc.facing = DIRS[t.facing] and t.facing or "down"
  npc.goalX, npc.goalY = nil, nil
  npc.hopStep, npc.marching, npc.jumping = nil, nil, nil
  local S = rec.stepFrames or 16
  local leg, into = T.legs(t)
  npc.stepFrames = S
  npc.progress = moving and floor(into * S / 16) or 0
  -- (Untamed Tohjo runs its own walk-in-place bob on stepFlip, always on:
  -- that one is its own)
  if not rec.ownFlip then npc.stepFlip = (leg % 2) == 1 end
  if gen == 1 then
    npc.idle = nil
    npc.animClock = floor(t.walk)
  elseif gen == 2 then
    npc.stepDir = moving and npc.facing or nil
    if (cx ~= oldX or cy ~= oldY) and map and rec.grassAt then
      local ok, g = pcall(rec.grassAt, map, cx, cy)
      if ok then
        npc.inGrass = g and true or false
        npc.grassShake = g or nil
      end
    end
  elseif gen == 3 then
    npc.fromX, npc.fromY = wx, wy
  end
  rec.wx, rec.wy = wx, wy
  rec.facing, rec.moving = npc.facing, moving
end

-- Hand the follower back to its own code: set down on the cell it stands
-- in, still, so the engine's own step starts from where it expects.
function M.release(rec, gen)
  if not rec.active then return end
  rec.active = false
  M.restorePush(rec)
  local npc = rec.npc
  if type(npc) ~= "table" then return end
  if npc.px == rec.wx and npc.py == rec.wy and tonumber(npc.cellX) and tonumber(npc.cellY) then
    npc.px, npc.py = npc.cellX * 16, npc.cellY * 16
    npc.moving = false
    if gen == 3 then
      npc.targetX, npc.targetY = npc.cellX, npc.cellY
    else
      npc.targetX, npc.targetY = nil, nil
    end
    if gen == 1 then npc.idle = nil end
    if gen == 2 then npc.stepDir = nil end
    npc.progress = 0
  end
end

-- the draw-time state (another mod's tick may have run since we wrote it)
local SAVE = { "px", "py", "facing", "moving", "animClock", "stepFlip", "progress", "stepFrames" }

local function enforce(rec, npc, held, saved)
  for i = 1, #SAVE do saved[i] = npc[SAVE[i]] end
  local t = rec.trail
  local dx, dy = M.drawSpot(rec, held)
  npc.px, npc.py = dx, dy
  npc.facing = rec.facing or npc.facing
  npc.moving = rec.moving
  local S = rec.stepFrames or 16
  local leg, into = T.legs(t)
  npc.stepFrames = S
  npc.progress = rec.moving and floor(into * S / 16) or 0
  if not rec.ownFlip then npc.stepFlip = (leg % 2) == 1 end
  if rec.gen == 1 then npc.animClock = floor(t.walk) end
end

local function restore(npc, saved)
  for i = 1, #SAVE do npc[SAVE[i]] = saved[i] end
end

-- Wrap one npc instance (once): its engine step stands down while it is
-- ours, and its draw shows the trail's state, held with the player (Gen 1)
-- or at its exact position (Gen 2: the draw is to the window, scaled).
function M.wrapNpc(rec, npc, gen)
  if rawget(npc, "_frFollow") == rec then return end
  local baseUpdate, baseDraw = npc.update, npc.draw
  if type(baseUpdate) ~= "function" or type(baseDraw) ~= "function" then return end
  rec.gen = gen
  local saved = {}
  local held = function()
    local a = rec.dArgs
    return baseDraw(a.self, a[1], a[2], a[3], a[4])
  end
  rawset(npc, "update", function(self, ...)
    if rec.active and rec.npc == self then return end
    return baseUpdate(self, ...)
  end)
  rawset(npc, "draw", function(self, a1, a2, a3, a4, ...)
    if not (rec.active and rec.npc == self) or rec.drawing then
      return baseDraw(self, a1, a2, a3, a4, ...)
    end
    if gen == 2 and a3 == nil then
      -- Gen 1's spelling of the call: the base re-enters with a scale
      return baseDraw(self, a1, a2, a3, a4, ...)
    end
    rec.drawing = true
    local L = gen ~= 2 and layer() or nil
    local hold = L ~= nil and willHold()
    enforce(rec, self, hold, saved)
    -- Gen 1: the spacing placed now, from the pixel it is drawn at
    local pr = rec.pushR
    if gen == 1 and rec.pushSaved and pr and pr.pushX == rec.pushWX and pr.pushY == rec.pushWY
       and woobleRenderer(self) == pr then
      local px2, py2 = M.placePush(rec, hold)
      pr.pushX, pr.pushY = px2, py2
      rec.pushWX, rec.pushWY = px2, py2
    end
    if gen == 2 then
      -- the window-pixel shift from the whole pixel it draws at to where it
      -- truly is (the world under it is drawn at the camera's exact spot)
      local s = tonumber(a3) or 1
      local t = rec.trail
      if tonumber(a1) and tonumber(a2) then
        a1 = a1 + whole((t.fx - 8 - self.px) * s)
        a2 = a2 + whole((t.fz - 8 - self.py) * s)
      end
    end
    local a = rec.dArgs
    a.self, a[1], a[2], a[3], a[4] = self, a1, a2, a3, a4
    local ok, r1, r2
    if L then ok, r1, r2 = pcall(L.capture, held, true) else ok, r1, r2 = pcall(held) end
    a.self = nil
    restore(self, saved)
    rec.drawing = false
    if not ok then error(r1, 0) end
    return r1, r2
  end)
  rawset(npc, "_frFollow", rec)
end

-- ------- Untamed Tohjo (its own map NPC) -------------------------------------

-- is `n` a follower npc: the engine's own (Yellow's Pikachu, Gold's
-- follower -- the seam Vivid Worlds OG and other follower mods ride) or
-- Untamed Tohjo's
function M.isFollowerNpc(n)
  if type(n) ~= "table" then return false end
  if rawget(n, "pikachuFollower") == true then return true end
  local def = rawget(n, "def")
  return type(def) == "table" and def.sprite == M.UNTAMED_SLOT
end

-- does the party follower `n` let the player walk through it? Always, but
-- for Yellow's own scenes (Bill's House, the Fan Club, Pewter's nap) that
-- stand Pikachu still as a solid npc. The follower walks where the player
-- walked, so in a free walk it is often a cell the player turns back into;
-- and it can be out of sight there -- hidden during a flight, a perch or a
-- surf ride, recalled into the player by its mod (Vivid Worlds OG while
-- biking), or a fresh npc a map reload made with none of its mod's flags --
-- so it must never be a wall nobody can see. Gen 1's own rule (pokeyellow
-- wPikachuCollisionCounter: solid for 8 frames after a turn) counts grid
-- steps a free walk never takes, and would hold it solid for as long as a
-- direction is held.
function M.passesPlayer(n, world)
  if not M.isFollowerNpc(n) then return false end
  if rawget(n, "pikachuFollower") == true and type(world) == "table" then
    local PF = package.loaded["src.world.PikachuFollower"]
    if type(PF) == "table" and type(PF.isFollowingDisabled) == "function" then
      local ok, off = pcall(PF.isFollowingDisabled, world)
      if ok and off == true then return false end
    end
  end
  return true
end

-- the first npc in `list` that blocks the player at (cx, cy): the shape of
-- src/world/Collision.lua's Collision.occupied (passable never blocks; a
-- moving npc blocks the cell it enters), less the party follower. `moving`
-- = true counts a target only while the npc is moving (Gen 2's own rule).
function M.blocker(list, cx, cy, p, world, moving)
  if type(list) ~= "table" then return nil end
  for i = 1, #list do
    local e = list[i]
    if type(e) == "table" and e ~= p and not e.passable
       and ((e.cellX == cx and e.cellY == cy)
         or ((not moving or e.moving) and e.targetX == cx and e.targetY == cy))
       and not M.passesPlayer(e, world) then
      return e
    end
  end
  return nil
end

-- ------- talking to it (1.3.4) ----------------------------------------------
--
-- Standing further back, the follower is not always on the cell next to you.
-- The talk button reaches it: facing it, up to REACH px ahead and SIDE px to
-- either side, it is counted as standing on the cell you face, for that press
-- only. Every game and follower mod asks who is on that cell, so their own
-- talk and menus answer as usual.

M.REACH = 36
M.SIDE = 12
local AHEAD = { down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }

-- the follower a press reaches from centre (px, pz), or nil. (fx, fy): the
-- cell faced
function M.reach(px, pz, facing, fx, fy)
  local d = AHEAD[facing]
  if not d then return nil end
  local best, bestAlong = nil, nil
  for rec in pairs(records) do
    local n, t = rec.npc, rec.trail
    if rec.active and type(n) == "table" and not n.hidden then
      if n.cellX == fx and n.cellY == fy then return nil end      -- already there
      local vx, vz = t.fx - px, t.fz - pz
      local along = vx * d[1] + vz * d[2]
      local side = abs(vx * d[2] - vz * d[1])
      if along >= 4 and along <= M.REACH and side <= M.SIDE and (not bestAlong or along < bestAlong) then
        best, bestAlong = n, along
      end
    end
  end
  return best
end

local reaching = false
local seams = {}

local function reachWrap(seam)
  local inner = seam.owner[seam.key]
  local args = { n = 0 }
  local function wrapped(...)
    if reaching or not M.free() or (V.followersAway and V.followersAway()) then return inner(...) end
    local ok, px, pz, facing, fx, fy, open = pcall(seam.look, ...)
    local npc = ok and px and open and M.reach(px, pz, facing, fx, fy) or nil
    if not npc then return inner(...) end
    local kx, ky = npc.cellX, npc.cellY
    npc.cellX, npc.cellY, reaching = fx, fy, true
    C.packInto(args, pcall(inner, ...))
    npc.cellX, npc.cellY, reaching = kx, ky, false
    if not args[1] then error(args[2], 0) end
    return unpack(args, 2, args.n)
  end
  seam.top = wrapped
  seam.owner[seam.key] = wrapped
end

-- the game's talk function at `owner[key]`; `look(...)` says, from its own
-- arguments, where the player is: centre x, z, facing, the cell faced, and
-- whether that cell is open ground (a sign or a counter keeps its own press)
function M.addReach(owner, key, look)
  if type(owner) ~= "table" or type(owner[key]) ~= "function" then return end
  for _, s in ipairs(seams) do if s.owner == owner and s.key == key then return end end
  local seam = { owner = owner, key = key, look = look, times = 1 }
  seams[#seams + 1] = seam
  reachWrap(seam)
end

-- a follower mod that wrapped the talk after us looks at the cell first:
-- wrap over it again
function M.keepReach()
  for i = 1, #seams do
    local s = seams[i]
    if s.owner[s.key] ~= s.top and type(s.owner[s.key]) == "function" and s.times < 4 then
      s.times = s.times + 1
      reachWrap(s)
    end
  end
end

function M.findUntamed(npcs)
  if type(npcs) ~= "table" then return nil end
  for i = 1, #npcs do
    local n = npcs[i]
    local def = type(n) == "table" and rawget(n, "def")
    if type(def) == "table" and def.sprite == M.UNTAMED_SLOT then return n end
  end
  return nil
end

-- ------- the per-generation drivers ----------------------------------------

-- One engine npc follower and (Gen 1 / 2) Untamed Tohjo's, around the
-- engine's follower update. `o`:
--   inner(...)              the engine's own update
--   grid(...)               the GRID-mode update (0.5.24's governor)
--   world(...)              the overworld the update is for
--   current(world)          the engine follower npc, or nil
--   owned(world, npc)       may the engine follower be ours this frame
--   ownedUntamed(world, n)  the same for Untamed Tohjo's
--   gen                     1 or 2
-- Returns the update and the two records.
function M.npcDriver(o)
  local rec = M.newRecord("engine")
  local recU = M.newRecord("untamed")
  local gen = o.gen
  rec.gen, recU.gen = gen, gen
  recU.ownFlip = true
  local packOut = { n = 0 }   -- this wrap's own results table, reused
  if gen == 2 then
    local okN, Npc = pcall(require, "src.world.gen2.Npc")
    if okN and type(Npc) == "table" and type(Npc.grassAt) == "function" then
      rec.grassAt, recU.grassAt = Npc.grassAt, Npc.grassAt
    end
  end
  local function drive(r, npc, world, ok)
    local map = world and world.map
    if ok and npc and M.track(r, npc, map and map.id) then
      M.wrapNpc(r, npc, gen)
      M.writeNpc(r, npc, gen, map)
    else
      M.release(r, gen)
      r.npc = npc
    end
  end
  local function update(...)
    M.restorePush(rec)
    M.restorePush(recU)
    if not M.free() then
      M.release(rec, gen)
      M.release(recU, gen)
      local w0 = o.world(...)
      local u0 = type(w0) == "table" and M.findUntamed(w0.npcs) or nil
      if u0 then u0.passable = true end   -- (as below)
      return o.grid(...)
    end
    local world = o.world(...)
    if type(world) ~= "table" then return o.inner(...) end
    local npc0 = o.current(world)
    local un0 = M.findUntamed(world.npcs)
    M.pre(rec, npc0)
    M.pre(recU, un0)
    C.packInto(packOut, o.inner(...))
    local npc = o.current(world)
    local okE = npc ~= nil and V.try("follow.owned", o.owned, world, npc) == true
    V.try("follow.engine", drive, rec, npc, world, okE)
    -- walking the player's real path, it lets the player through (the
    -- engine's own rule counts grid steps: lib/follow's passesPlayer)
    if rec.active and npc then npc.passable = true end
    local un = M.findUntamed(world.npcs)
    -- Untamed Tohjo makes its follower passable when it spawns it; an npc the
    -- engine makes anew in its place (a map reload rebuilds the pool) is not
    if un then un.passable = true end
    -- with the engine's follower out too (Yellow's Pikachu), Untamed's
    -- walks a cell further back, behind it, instead of on top of it
    recU.trail.gap = (rec.active and npc) and T.GAP * 2 or nil
    local okU = un ~= nil and V.try("follow.owned_untamed", o.ownedUntamed, world, un) == true
    V.try("follow.untamed", drive, recU, un, world, okU)
    return unpack(packOut, 1, packOut.n)
  end
  return update, rec, recU
end

-- the outer world draw: Wooble's spacing points along the heading for it
function M.drawWindow(recs, inner)
  return function(self, ...)
    for i = 1, #recs do
      local r = recs[i]
      if r.active and r.npc then V.try("follow.push", M.rotatePush, r, r.npc) end
      if r.active and r.npc then V.try("follow.pmd", wrapPmd, r, r.npc) end
    end
    local ok, a, b, c = pcall(inner, self, ...)
    for i = 1, #recs do M.restorePush(recs[i]) end
    if not ok then error(a, 0) end
    return a, b, c
  end
end

-- Wrap a world class's draw method with drawWindow, once (the arms hand in
-- their own overworld class: Gen 1's OverworldState, Gen 2's World)
function M.wrapDrawMethod(cls, recs)
  if type(cls) ~= "table" or rawget(cls, "freeRoamFollowDraw") then return end
  local inner = cls.draw
  if type(inner) ~= "function" then return end
  cls.draw = M.drawWindow(recs, inner)
  cls.freeRoamFollowDraw = true
end

-- ------- Gen 3: the engine follower ------------------------------------------

-- Follower.update (field tick, after Player.update) and Follower.actor (the
-- field draw). `grid` is the GRID-mode update (0.5.24's governor).
function M.installGen3(Follower, grid)
  local rawUpdate = Follower.update
  local rawActor = Follower.actor
  local rec = M.newRecord("engine")
  rec.gen = 3
  local packOut = { n = 0 }   -- this wrap's own results table, reused
  local function current()
    if type(Follower.current) ~= "function" then return nil end
    local ok, npc = pcall(Follower.current)
    return ok and npc or nil
  end
  local function mapKey()
    local MapMod = package.loaded["src.core.game3.map"]
    return MapMod and MapMod.current or nil
  end
  local function drive(npc)
    if npc and M.track(rec, npc, mapKey()) then
      M.writeNpc(rec, npc, 3)
      wrapPmd(rec, npc)
    else
      M.release(rec, 3)
      rec.npc = npc
    end
  end
  Follower.update = function(game, ...)
    M.restorePush(rec)
    if not M.free() then
      M.release(rec, 3)
      return grid(game, ...)
    end
    M.pre(rec, current())
    C.packInto(packOut, rawUpdate(game, ...))
    V.try("follow.gen3", drive, current())
    return unpack(packOut, 1, packOut.n)
  end
  if type(rawActor) == "function" then
    -- the actor the field view draws: the trail's facing and walk, the
    -- art's spacing along the heading, and a draw of its own (the view
    -- prefers an actor's draw) that holds it with the player
    local cur, curCX, curCY = nil, 0, 0
    local function heldDraw()
      local a = cur
      return a.renderer:draw(a.x, a.y, curCX, curCY, a.facing, a.walkPhase or 0, false)
    end
    local function actorDraw(a, camX, camY)
      cur, curCX, curCY = a, camX, camY
      local L = layer()
      local ok, r1
      if L then ok, r1 = pcall(L.capture, heldDraw, true) else ok, r1 = pcall(heldDraw) end
      cur = nil
      if not ok then error(r1, 0) end
      return r1
    end
    Follower.actor = function(...)
      local a = rawActor(...)
      if type(a) ~= "table" or not (rec.active and M.free()) then return a end
      local npc = current()
      if npc ~= rec.npc or type(a.renderer) ~= "table" or type(a.renderer.draw) ~= "function" then
        return a
      end
      V.try("follow.push", M.rotatePush, rec, npc)
      local hold = willHold()
      a.x, a.y = M.drawSpot(rec, hold)
      a.facing = DIRS[rec.facing] and rec.facing or a.facing
      a.walkPhase = rec.moving and 1 or 0
      if rawget(a, "draw") == nil then a.draw = actorDraw end
      return a
    end
  end
  return rec
end

-- ------- Gen 3: Untamed Advanced's actor -------------------------------------

-- Untamed Advanced moves its follower actor in its own tick, which it runs
-- from a wrap of the field's update. Found once it is loaded; the field's
-- update is then wrapped again, outside that, so the trail always has the
-- last word on where the actor stands this frame.
function M.untamedAdvanced()
  local rec = M.newRecord("untamed_advanced")
  rec.gen = 3
  local E, actor, A, rev = nil, nil, nil, nil
  local lookAgain, installed = 0, false

  local function engineOf()
    local mod = V.mod
    if not (mod and type(mod.find) == "function") then return nil end
    local ok, found = pcall(mod.find, mod, "untamed_advanced")
    local ex = ok and type(found) == "table" and found.exports
    local e = type(ex) == "table" and ex.engine or nil
    if type(e) == "table" and type(e.FOLLOWER) == "table" and type(e.Field) == "table"
        and type(e.Field.update) == "function" and type(e.Follower) == "table" then
      return e
    end
    return nil
  end

  -- anim table -> its kind ("go", "goFast", "face", ...)
  local function buildRev()
    rev = {}
    local anims = E.Follower.ANIMS
    if type(anims) ~= "table" then return end
    for _, set in pairs(anims) do
      if type(set) == "table" then
        for kind, dirs in pairs(set) do
          if type(dirs) == "table" then
            for _, anim in pairs(dirs) do
              if type(anim) == "table" then rev[anim] = kind end
            end
          end
        end
      end
    end
  end

  local function owned()
    if not (M.free() and actor.active) then return false end
    -- FLIGHT: hidden and left to its own code until the player lands
    if V.followersAway and V.followersAway() then return false end
    if actor.invisible or actor.ballGfx or actor.visible == false then return false end
    if A and (actor.act == A.EXIT or actor.act == A.ENTER) then return false end
    local F = E.Follower
    if type(F.talking) == "function" then
      local ok, talking = pcall(F.talking)
      if ok and talking then return false end
    end
    return true
  end

  local function mapKey()
    local MapMod = package.loaded["src.core.game3.map"]
    return MapMod and MapMod.current or nil
  end

  -- its own anim, turned to the trail's facing (walking: its walk, at the
  -- pace the follower walks, on distance; standing: whatever it plays)
  local function animate(moved)
    local anims = E.Follower.ANIMS
    local set = type(anims) == "table" and anims[actor.asym == true] or nil
    if type(set) ~= "table" then return end
    local kind = actor.anim and rev[actor.anim] or nil
    local native = tonumber(V.followNative) or 1
    if rec.moving then
      kind = (native > 1.5) and "goFast" or "go"
    end
    if not kind then return end
    local dirs = set[kind]
    local anim = type(dirs) == "table" and dirs[rec.facing] or nil
    if type(anim) == "table" and anim ~= actor.anim then actor.anim = anim end
    if rec.moving and native > 1e-3 then
      -- its tick added one; a frame's walk is the distance at the game's pace
      local t = tonumber(actor.animT) or 0
      actor.animT = t - 1 + moved * C.animRate(rec.trail.dirX, rec.trail.dirZ) / native
      if actor.animT < 0 then actor.animT = 0 end
    end
  end

  local function write()
    local t = rec.trail
    local wx, wy, cx, cy = spot(rec)
    local moving = t.moved > 1e-4
    actor.cellX, actor.cellY = cx, cy
    actor.px, actor.py = wx, wy
    actor.moving = moving
    if moving then
      local ax, ay = T.aheadCell(t, cx, cy)
      actor.targetX, actor.targetY = ax, ay
    else
      actor.targetX, actor.targetY = cx, cy
    end
    local f = DIRS[t.facing] and t.facing or "down"
    actor.facing, actor.moveDir = f, f
    rec.wx, rec.wy = wx, wy
    rec.facing, rec.moving = f, moving
    animate(t.moved)
  end

  local function drive()
    if not owned() then
      M.release(rec, 3)
      rec.npc = actor
      return
    end
    if M.track(rec, actor, mapKey()) then write() end
  end

  local function wrapDraw()
    local base = actor.draw
    if type(base) ~= "function" or rawget(actor, "_frFollow") then return end
    rawset(actor, "_frFollow", true)
    local args = { n = 0 }
    local function heldDraw() return base(args.a, args[1], args[2], args[3], args[4]) end
    actor.draw = function(a, sx, sy, p3, p4, ...)
      if not (rec.active and a == actor and tonumber(sx) and tonumber(sy) and M.free()) then
        return base(a, sx, sy, p3, p4, ...)
      end
      local L = layer()
      local dx, dy = M.drawSpot(rec, L ~= nil and willHold())
      args.a, args[1], args[2], args[3], args[4] = a, sx + (dx - a.px), sy + (dy - a.py), p3, p4
      local ok, r1
      if L then ok, r1 = pcall(L.capture, heldDraw, true) else ok, r1 = pcall(heldDraw) end
      args.a = nil
      if not ok then error(r1, 0) end
      return r1
    end
  end

  -- (a reload of the mods makes Untamed Advanced anew, wrapping the field's
  -- update again around ours: ours is made again outside it, and the one
  -- before stands aside)
  local wrapSerial = 0
  local function install()
    local Field = E.Field
    local inner = Field.update
    local packOut = { n = 0 }   -- this wrap's own results table, reused
    wrapSerial = wrapSerial + 1
    local mine = wrapSerial
    Field.update = function(...)
      if mine ~= wrapSerial then return inner(...) end
      if actor then M.pre(rec, actor) end
      C.packInto(packOut, inner(...))
      if actor then V.try("follow.untamed_advanced", drive) end
      return unpack(packOut, 1, packOut.n)
    end
    V.try("follow.untamed_advanced_draw", wrapDraw)
    installed = true
  end

  -- called once a frame from the Gen 3 arm: until found, then (as rarely)
  -- in case a reload of the mods made it anew
  return function()
    lookAgain = lookAgain - 1
    if lookAgain > 0 then return end
    lookAgain = 120
    local e = engineOf()
    if not e or (installed and e == E and e.FOLLOWER == actor) then return end
    if installed then M.release(rec, 3) end
    E = e
    actor = E.FOLLOWER
    A = type(E.Follower.A) == "table" and E.Follower.A or nil
    buildRev()
    V.try("follow.untamed_advanced_install", install)
  end, rec
end

return M
