-- FREE ROAM / flight: FLIGHT, free flying off the grid (1.0.0).
--
-- With the FLIGHT option on, choosing FLY from the party menu asks FLIGHT or
-- MAP. MAP is the game's own FLY (the town map). FLIGHT: the player climbs
-- onto the Pokemon it was chosen for and flies over the overworld in any
-- direction -- a full 360 on a stick, true
-- 45-degree diagonals on the d-pad, keys and WASD, under the same STICK 360 /
-- KEY DIAGONALS / TOUCHPAD options the walk uses. Choosing FLY again while
-- airborne opens the game's own town map, so fast travel is never lost.
--
--   B            land: straight down, where the ground below can be walked
--                on, or onto a roof or a rock in the water (a perch);
--                anywhere else the ride dips and rises again
--   A (held)     a burst of speed
--   START        the menu, as on foot (saving waits until you land)
--
-- What can be landed on is what can be walked on, judged by the tile's own
-- properties (its collision / behaviour data, never a list of places), so a
-- mod's new map works with no extra support: no water, wall, tree, ledge,
-- door, warp tile or person, no ice, current or whirlpool. With GameShark's
-- WALL WALK cheat on, anywhere on the map.
--
-- Perches: a whole roof cell, or a whole cell of rock standing in the water,
-- can be landed on too (each arm's perchKind says which cells are; never a
-- part-cell). On a perch the player walks only onto cells of the same kind,
-- so a roof's edges hold them; FLY takes off again. Nothing on the ground
-- reaches a perched player (as in the air), the follower waits hidden, and
-- a save made there records the nearest ground instead, so the save is
-- always one the game itself (or the game with this mod removed) can load.
--
-- Nothing else about the world moves: the grid is still the game. While
-- airborne no step lands (no grass, warp, door, script, trainer or wild
-- battle -- the engine's, or a follower mod's touch battles), map edges are
-- crossed through the engine's own connection code, the camera and the view
-- are the engine's, and the moment anything else takes the player (the
-- game's own Fly, a warp, a blackout) the flight simply ends.
--
-- This module is generation-neutral. Each arm (lib/gen1, lib/gen2, lib/gen3)
-- hands it an adapter -- V.flightArm -- for the things only that engine
-- knows: the live player, its map's bounds and cells, crossing an edge,
-- closing its menus and drawing. Every entry point is pcall-guarded; a
-- failure ends the flight on the spot and leaves the walk untouched.

local V = ...
local C = V.core
local Mount = V.require("mount")

local F = {}
F.Mount = Mount

local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local CELL = 16
F.CRUISE = 28             -- px the mount flies above the ground (a tile higher than 12)
F.RISE_FRAMES = 20        -- takeoff and touchdown, frames
F.PACE = 1.69             -- px per frame: 15% under the bicycle's 2 (about 9.5 frames a cell)
F.BOOST = 1.75            -- A held
F.BOB = 1                 -- px the ride rises on the wing beat (art whose body holds still)
F.SHIFT_MAX = 3           -- px: a body shift between wing frames larger than this is a wing, not the body
F.DIP_FRAMES = 18         -- B where no landing is allowed: down and back up
F.DIP_DEPTH = 6           -- px of that dip
F.SHADOW_RISE = 7         -- px above the tile's bottom the shadow sits: on the cell you would land on

local r2 = Mount.r2

-- ------- state --------------------------------------------------------------

local S = {
  phase = "idle",   -- idle | rise | air | descend
  surf = nil,       -- the surf ride (below)
  perch = nil,      -- on a roof / rock / clifftop: { kind = "roof" | "rock" | "top", mapKey }
  t = 0,            -- 0 on the ground .. 1 at cruise
  clock = 0,
  mon = nil, species = nil, art = nil, artIndex = nil,
  x = nil, z = nil, -- the body: the player's centre, world px of this map
  facing = "down",
  target = nil,     -- { x, z, cx, cy } the spot a descent glides to
  mapKey = nil,
  game = nil,
}
F.state = S

-- The surf ride: surfing, the Pokemon you surf on is drawn under you, part
-- of it in the water, you seated on its back -- the same art as a flight.
local SR = { on = false, mon = nil, art = nil, geo = nil, clock = 0, pending = nil, failed = false }
S.surf = SR
F.SURF_SINK = 0.4         -- of the art's height at most, under the water line
F.SURF_SINK_MIN = 2       -- px
F.SURF_SINK_MAX = 12      -- px
F.SURF_WATERLINE = 3      -- px above the tile's bottom edge the water cuts the art
F.SURF_MENU_FRAMES = 600  -- a party-menu SURF pick counts as the surfer this long
local dropSurf                   -- (below, with the surf ride)

-- The ground ride (1.2.1, lib/ride): riding the Pokemon that follows you, on
-- foot -- drawn under you as the surf ride is, at ground level. lib/ride
-- owns it (when it starts and ends, the pace); this module draws it.
local RD = { on = false, mon = nil, art = nil, geo = {}, clock = 0 }
F.groundRide = RD
local frameNo = 0                -- frames F.frame has seen

function F.enabled() return V.option("flight", true) == true end
function F.airborne() return S.phase ~= "idle" end
function F.perched() return S.perch ~= nil end
-- in the air or on a perch: out of the ground's reach either way
function F.aloft() return S.phase ~= "idle" or S.perch ~= nil end
-- the follower is out of sight: aloft, or surfing on that very Pokemon
-- (lib/flight's surf ride: one Haunter, not one under you and one behind)
function F.followersAway()
  return S.phase ~= "idle" or S.perch ~= nil or (S.surf ~= nil and S.surf.hidFollower == true) or RD.on
end
function F.visible() return S.phase ~= "idle" or S.surf.on or (RD.on and RD.art ~= nil) end
-- the player sits on a Pokemon's back on the ground (the surf ride or the
-- ground ride): the arms draw the on-foot sprite, standing
function F.groundRiding() return RD.on and RD.art ~= nil and S.phase == "idle" end
function F.seated() return S.surf.on or F.groundRiding() end
function F.phase() return S.phase end

V.airborne = F.airborne
V.aloft = F.aloft
V.followersAway = F.followersAway

local function arm() return V.flightArm end

local function emit(name, payload)
  local mod = V.mod
  local ev = mod and mod.events
  if type(ev) == "table" and type(ev.emit) == "function" then
    pcall(ev.emit, ev, "mod." .. tostring(mod.id or "Free-Roam") .. "." .. name, payload)
  end
  -- (Free Roam's own achievements, lib/achievements: told directly, so they
  -- never depend on the event bus's order)
  local ach = V.ach
  if ach and ach.on then V.try("ach." .. name, ach.on, name, payload) end
end

-- ------- the altitude, the bob and the mount's grow -------------------------

local function ease(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

-- The art's own body shift between its two wing frames, for the heading
-- being flown: px its body sits LOWER on the current frame than on its
-- first (beat 0) frame (most overworld art draws a walk frame a pixel or two
-- down), measured from the art itself (drawRide), or nil when not measured.
-- Art may show more than two frames (Vivid Worlds OG's walk: walkA, stand,
-- walkB, stand -- beats 1, 0, 2, 0); each beat is measured against beat 0.
local function headingGeo() return S.geo and S.geo[S.facing] end
local function bodyShift(beat)
  local geo = headingGeo()
  if not geo or not beat or beat == 0 then return nil end
  if geo.shifts then return geo.shifts[beat] end
  if beat == 1 then return geo.shift end
  return nil
end
-- whether the art moves its own body on any frame of this heading
local function artMoves()
  local geo = headingGeo()
  if not geo then return false end
  if geo.shifts then
    for _, d in pairs(geo.shifts) do if d ~= 0 then return true end end
    return false
  end
  return geo.shift ~= nil and geo.shift ~= 0
end

-- the ride's own bob this frame: every frame but the first lifts the whole
-- ride a pixel -- unless the art already moves its body between its frames,
-- in which case that movement IS the bob (the rider rides it, see
-- F.riderShift)
function F.bob()
  local art = S.art
  if S.phase ~= "air" or not art or (art.beat or 0) == 0 then return 0 end
  if artMoves() then return 0 end
  return F.BOB
end

-- px the rider is moved down this frame to stay on the mount's body: the
-- art's own body shift on this frame (climbing and landing too: the wings
-- beat all the way)
function F.riderShift()
  local art = S.art
  if S.phase == "idle" or not art then return 0 end
  return bodyShift(art.beat) or 0
end

-- px above the ground the mount's feet are drawn, this frame: whole pixels,
-- the same number the rider rides on (lib/flight drawRide), so the two
-- always move together. The bob is the wing beat itself (F.bob; art that
-- animates itself, PMD, does not bob), and the ride dips when B is pressed
-- where no landing is allowed.
function F.altitude()
  if S.phase == "idle" then return 0 end
  local a = floor(F.CRUISE * ease(S.t) + 0.5)
  if S.phase == "air" then
    a = a + F.bob()
    if S.dip and S.dip > 0 then
      local k = (F.DIP_FRAMES - S.dip) / F.DIP_FRAMES
      a = a - floor(F.DIP_DEPTH * math.sin(math.pi * k) + 0.5)
    end
  end
  return a
end

-- the mount's size during takeoff and touchdown (it grows out from under the
-- rider and shrinks back), two-decimal
function F.growth()
  if S.phase == "idle" then return 0 end
  return r2(0.35 + 0.65 * ease(min(1, S.t * 1.6)))
end

-- ------- the landing rules --------------------------------------------------

-- GameShark's WALL WALK cheat: on, anything on the map can be landed on
function F.wallWalk()
  local found = Mount.find("GameShark")
  local list = found and found.exports.list
  if type(list) ~= "function" then return false end
  local ok, rows = pcall(list, S.game)
  if not ok or type(rows) ~= "table" then return false end
  for _, row in ipairs(rows) do
    if type(row) == "table" and row.effect == "walk" then return row.enabled == true end
  end
  return false
end

function F.landable(cx, cy)
  local A = arm()
  if not A then return false end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return false end
  if F.wallWalk() then return true end
  local ok, yes = pcall(A.landable, cx, cy)
  return ok and yes == true
end

-- A perch at (cx, cy): "roof" (a whole roof cell), "rock" (a rock you can
-- stand on) or "top" (a clifftop: a mountain's flat rock top that can't be
-- walked onto), else nil. The arm reads its tile data (lib/gen*).
function F.perchKind(cx, cy)
  local A = arm()
  if not (A and A.perchKind) then return nil end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return nil end
  local ok, kind = pcall(A.perchKind, cx, cy)
  if not ok then
    V.warnOnce("flight.perch_kind", kind)
    return nil
  end
  if kind == "roof" or kind == "rock" or kind == "top" then return kind end
  return nil
end

-- A water cell the body may touch down on and begin surfing at once: the
-- arm's own tile check, true only with a party mon that can surf -- taught
-- it, or a mod's own way in (the same fieldmove.eligibility chain the
-- party menu's own SURF row already asks, so QoL Comp and the like just
-- work here too). Never a rock or a roof (F.perchKind already claims those)
-- and never where F.landable already says yes.
function F.surfLandable(cx, cy)
  local A = arm()
  if not (A and A.surfLandable) then return false end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return false end
  local ok, yes = pcall(A.surfLandable, cx, cy)
  return ok and yes == true
end

-- Perched: may the player step onto (cx, cy)? Only onto a cell of the same
-- kind (a roof's edges hold them; a rock is a cell to stand on), or anywhere
-- with GameShark's WALL WALK on. nil when not perched.
-- From a clifftop the player may also walk on onto the same top where it
-- can be walked on (the arm's topGround: never down a cliff or a ledge),
-- which ends the perch there.
function F.perchAllows(cx, cy)
  local P = S.perch
  if not P then return nil end
  if F.wallWalk() then return true end
  -- an arm may keep two perches of one kind apart (Gen 2: a radio tower's
  -- top and the roof of the building beside it)
  local A0 = arm()
  if A0 and A0.perchStep then
    local okC, fx, fy = pcall(A0.cell)
    if okC and fx then
      local okS, yes = pcall(A0.perchStep, fx, fy, cx, cy)
      if okS and yes == false then return false end
    end
  end
  if F.perchKind(cx, cy) == P.kind then return true end
  if P.kind == "top" then
    local A = arm()
    if A and A.topGround then
      local ok, yes = pcall(A.topGround, cx, cy)
      if ok and yes == true then return true end
    end
  end
  return false
end

-- The nearest cell to (x, z) that can be landed on, at most `radius` cells
-- away, nearest first (ties: the one the body leans toward). Pure apart from
-- the `can` verdict. Returns cx, cy or nil.
function F.nearestLanding(x, z, radius, can)
  local cx0, cy0 = floor(x / CELL), floor(z / CELL)
  if can(cx0, cy0) then return cx0, cy0 end
  for r = 1, radius do
    local best, bestD = nil, math.huge
    for dy = -r, r do
      for dx = -r, r do
        if max(abs(dx), abs(dy)) == r then
          local cx, cy = cx0 + dx, cy0 + dy
          local ex, ez = cx * CELL + 8 - x, cy * CELL + 8 - z
          local d = ex * ex + ez * ez
          if d < bestD and can(cx, cy) then best, bestD = { cx, cy }, d end
        end
      end
    end
    if best then return best[1], best[2] end
  end
  return nil
end

-- ------- saving mid-air -------------------------------------------------------

F.SAVE_RADIUS = 24        -- cells searched for ground to record a save on

-- real ground: a cell the game itself lets a player stand on (GameShark's
-- WALL WALK doesn't count here -- a save must load as normal without it)
local function realGround(cx, cy)
  local A = arm()
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return false end
  local ok, yes = pcall(A.landable, cx, cy)
  return ok and yes == true
end

-- Put the player on the ground nearest the body for the save's snapshot
-- (lib/gen* saveAt; put back by restoreAfterSave). False when there is none.
function F.groundForSave()
  local A = arm()
  if not (A and A.saveAt) or not F.aloft() then return false end
  F.restoreAfterSave()
  local x, z, facing = S.x, S.z, S.facing
  if S.phase == "idle" then
    -- perched: from where the player stands, facing the way they face
    local okC, px, pz = pcall(A.center)
    if not (okC and px) then return false end
    x, z = px, pz
    local okF, f = pcall(A.facing)
    if okF and f then facing = f end
  end
  local cx, cy = F.nearestLanding(x, z, F.SAVE_RADIUS, realGround)
  if not cx then return false end
  local ok, restore = pcall(A.saveAt, cx, cy, facing)
  if not ok or type(restore) ~= "function" then
    if not ok then V.warnOnce("flight.save_at", restore) end
    return false
  end
  S.saveRestore = restore
  return true
end

function F.restoreAfterSave()
  local restore = S.saveRestore
  if not restore then return end
  S.saveRestore = nil
  V.try("flight.save_restore", restore)
end

-- ------- perches: the walk's edges ------------------------------------------------

-- On a perch the player steps only onto cells of the same kind. The engine's
-- own grid step and the free walk both ask the movement.collision chain (Gen
-- 1 and Gen 2; Gen 3's arm wraps its Collision.canEnter instead); this link
-- joins it only while the player is perched, so the walk costs nothing more
-- the rest of the time.
local function notPlayer() return false end
local function perchLink(nxt, allowed, ctx, ...)
  local r = nxt(allowed, ctx, ...)
  if S.perch and type(ctx) == "table" then
    local A = arm()
    local okP, mine = pcall(A and A.isPlayer or notPlayer, ctx.mover)
    if okP and mine and tonumber(ctx.toX) and tonumber(ctx.toY) then
      local ok = F.perchAllows(ctx.toX, ctx.toY) == true
      if not ok then ctx.reason = "perch" end
      return ok
    end
  end
  return r
end
local unhookPerch = nil     -- the chain's remover while the link is in
local function hookPerch()
  if unhookPerch ~= nil then return end
  local mod = V.mod
  local hooks = mod and mod.hooks
  if not (hooks and type(hooks.wrap) == "function") then return end
  local ok, remover = pcall(hooks.wrap, hooks, "movement.collision", perchLink, 100)
  if not ok then V.warnOnce("flight.perch_hook", remover) end
  unhookPerch = (ok and type(remover) == "function") and remover or false
end
local function unhookPerchLink()
  local remover = unhookPerch
  unhookPerch = nil
  if type(remover) == "function" then V.try("flight.perch_unhook", remover) end
end
F._perchLink = perchLink

-- ------- takeoff --------------------------------------------------------------

local function resolveArt()
  local art, i = Mount.resolve(V.generation or 1, S.game, S.mon, nil)
  -- its flying art where its mod has one, else its walk
  if art and art.mode then V.try("flight.art_mode", art.mode, art, "fly") end
  S.art, S.artIndex = art, i
  S.geo = {}
end

-- the flight begins (menus closed by the caller): the body is where the
-- player stands now
function F.begin(game, mon)
  local A = arm()
  if not A then return false end
  S.game, S.mon = game, mon
  S.species = type(mon) == "table" and mon.species or nil
  local px, pz = A.center()
  if not px then return false end
  S.x, S.z = px, pz
  if S.perch then
    S.perch = nil   -- (taking off from a roof or a rock)
    unhookPerchLink()
  end
  S.phase, S.t, S.clock = "rise", 0, 0
  S.target = nil
  S.facing = A.facing() or "down"
  S.mapKey = A.mapKey()
  resolveArt()
  -- (a follower mod's touch battles wait from the very first frame)
  V.try("flight.veto", F.vetoTouchBattles, true)
  V.try("flight.prepare", A.prepare)
  V.try("flight.followers_hide", F.hideFollowers)
  V.try("flight.sound_takeoff", A.takeoffSound, S.mon)
  emit("flight_takeoff", { species = S.species, level = type(mon) == "table" and mon.level or nil,
    art = S.art and S.art.source or nil })
  return true
end

-- ------- ending ----------------------------------------------------------------

local function finish(reason, landed, perch)
  local A = arm()
  local wasAir = S.phase ~= "idle"
  S.phase, S.t, S.target = "idle", 0, nil
  if perch then
    -- on a roof or a rock: the follower keeps waiting (out of sight), and
    -- the arm's draw for the air (Gen 3: over roofs) stays until it ends
    S.perch = { kind = perch, mapKey = A and A.mapKey() or S.mapKey }
    hookPerch()
  else
    if A then V.try("flight.restore", A.restore, landed) end
    if A and landed then V.try("flight.followers_place", A.placeFollowers) end
    V.try("flight.followers_show", F.showFollowers)
  end
  if wasAir then
    local cx, cy
    if A then
      local okC, a, b = pcall(A.cell)
      if okC then cx, cy = a, b end
    end
    emit("flight_landed", { reason = reason, x = cx, y = cy, species = S.species, perch = perch })
  end
  S.mon, S.art, S.artIndex = nil, nil, nil
end


-- Off the perch: walked off it (WALL WALK), carried off it (the game's own
-- Fly, a warp, a script), or a game loaded. The follower comes back; it is
-- set down beside the player only where they now stand on the same map.
function F.endPerch(reason)
  if not S.perch then return end
  local A = arm()
  local sameMap = A ~= nil and A.mapKey() == S.perch.mapKey
  S.perch = nil
  unhookPerchLink()
  if A then V.try("flight.restore", A.restore, true) end
  if A and sameMap and reason == "walked" then V.try("flight.followers_place", A.placeFollowers) end
  V.try("flight.followers_show", F.showFollowers)
  emit("flight_perch_left", { reason = reason })
end

-- the flight ends where it is, at once (the game's own Fly, a warp, a
-- blackout, a failure, the option switched off)
function F.abort(reason)
  if S.phase == "idle" then return end
  finish(reason or "ended", false)
end

-- touchdown on the cell the body stands in (a perch: on its roof or rock;
-- open water: straight into surfing, a party mon able)
local function touchdown()
  local A = arm()
  local cx, cy = floor(S.x / CELL), floor(S.z / CELL)
  local perch = S.target and S.target.perch or nil
  local surf = S.target and S.target.surf or false
  if surf and A and A.landOntoSurf then
    -- the surf ride's Pokemon: the first in the party that can SURF (the
    -- game's own surfer: the move, or a mod's way in) -- the one that let
    -- the landing happen
    dropSurf()
    if A.surfMon then
      local okM, m = pcall(A.surfMon)
      if okM and type(m) == "table" then SR.pending, SR.pendingAt = m, frameNo end
    end
    V.try("flight.land_surf", A.landOntoSurf, cx, cy, S.facing)
  elseif A then
    V.try("flight.land", A.land, cx, cy, S.facing)
  end
  if perch then
    finish("perched", true, perch)
  elseif surf then
    finish("surfed", true)
  else
    finish("landed", true)
  end
end

-- ------- movement ---------------------------------------------------------------

local headingOpts = {}
local function heading(input)
  headingOpts.analog = V.option("analog", true) ~= false
  headingOpts.diagonals = V.option("diagonals", true) ~= false
  headingOpts.facing = S.facing
  return C.heading(input, headingOpts)
end

local function isDown(input, key)
  return input and type(input.isDown) == "function" and input:isDown(key) == true
end
local function pressed(input, key)
  return input and type(input.wasPressed) == "function" and input:wasPressed(key) == true
end

-- one axis of motion: stays on the map, or crosses its edge through the
-- engine. Returns "crossed" when the engine moved the player to a new map.
local function axis(A, horizontal, v)
  if v == 0 then return nil end
  local x, z = S.x, S.z
  local nx, nz = x, z
  if horizontal then nx = x + v else nz = z + v end
  local cx, cy = floor(nx / CELL), floor(nz / CELL)
  local inside = A.inBounds(cx, cy)
  if inside then
    S.x, S.z = nx, nz
    return nil
  end
  local ccx0, ccy0 = floor(x / CELL), floor(z / CELL)
  local parked = false
  local dir
  if horizontal then dir = v > 0 and "right" or "left" else dir = v > 0 and "down" or "up" end
  if not A.inBounds(ccx0, ccy0) then
    -- parked just past an edge by a crossing (Gen 2 / Gen 3 park the player
    -- one cell outside the new map): free within that cell, and on into the
    -- map. Straight back out the side it came in by is the way it came, so
    -- that crosses back at once; never out through another edge of the NEW
    -- map (a turn at a corner takes no other connection)
    if cx == ccx0 and cy == ccy0 then S.x, S.z = nx, nz; return nil end
    local back = (dir == "left" and A.inBounds(ccx0 + 1, ccy0))
      or (dir == "right" and A.inBounds(ccx0 - 1, ccy0))
      or (dir == "up" and A.inBounds(ccx0, ccy0 + 1))
      or (dir == "down" and A.inBounds(ccx0, ccy0 - 1))
    if not back then return nil end
    parked = true
  end
  -- the offset within the current cell rides across the seam
  local ox = x - (floor(x / CELL) * CELL + 8)
  local oz = z - (floor(z / CELL) * CELL + 8)
  local okX, crossed = pcall(A.cross, dir)
  if okX and crossed then
    local bx, bz = A.center()
    if bx then
      local ccx, ccy = floor(bx / CELL), floor(bz / CELL)
      if parked then
        -- crossed back from the parked cell: that cell was the old map's
        -- edge cell all along, so the body is ON the landing cell, not
        -- parked a cell short of it (no jump back a cell)
        if dir == "left" then ccx = ccx - 1 elseif dir == "right" then ccx = ccx + 1
        elseif dir == "up" then ccy = ccy - 1 else ccy = ccy + 1 end
      end
      S.x, S.z = ccx * CELL + 8 + ox, ccy * CELL + 8 + oz
    end
    S.mapKey = A.mapKey()
    V.seamSerial = (V.seamSerial or 0) + 1
    -- (the new map's setup may have put the player on the water below)
    if A.keepDry then V.try("flight.keep_dry", A.keepDry) end
    -- the follower the new map makes is hidden before the next draw
    V.try("flight.followers_hide", F.hideFollowers)
    return "crossed"
  end
  if not okX then V.warnOnce("flight.cross", crossed) end
  -- no connection that way: the map's edge holds the body
  if horizontal then
    local ccx = floor(x / CELL)
    S.x = v > 0 and ((ccx + 1) * CELL - C.EPS) or (ccx * CELL + C.EPS)
  else
    local ccy = floor(z / CELL)
    S.z = v > 0 and ((ccy + 1) * CELL - C.EPS) or (ccy * CELL + C.EPS)
  end
  return nil
end

local function moveBody(A, hx, hz, pace)
  if axis(A, true, hx * pace) == "crossed" then return end
  axis(A, false, hz * pace)
end

-- B: straight down onto the cell below, if a player could stand there, it
-- is a perch (a whole roof or rock cell), or it is open water a party mon
-- can surf on; otherwise the ride dips and comes back up, and the flight
-- goes on
local function startDescent()
  local cx, cy = floor(S.x / CELL), floor(S.z / CELL)
  local perch, surf = nil, false
  if not F.landable(cx, cy) then
    perch = F.perchKind(cx, cy)
    if not perch then
      if F.surfLandable(cx, cy) then
        surf = true
      else
        if not (S.dip and S.dip > 0) then S.dip = F.DIP_FRAMES end
        return false
      end
    end
  end
  S.target = { x = cx * CELL + 8, z = cy * CELL + 8, cx = cx, cy = cy, perch = perch, surf = surf }
  S.phase, S.dip = "descend", nil
  return true
end

-- one airborne frame, with the world idle (the arm calls this only then)
function F.tick(input)
  local A = arm()
  if not A or S.phase == "idle" then return end
  S.clock = S.clock + 1
  if S.art then V.try("flight.art_tick", S.art.tick, S.art, S.clock) end

  -- something else took the player: the game's own Fly, a warp
  if A.departing() then F.abort("fly"); return end
  if A.mapKey() ~= S.mapKey then F.abort("warp"); return end
  -- in the air the player never surfs: a map's setup reading the water
  -- under a seam landing (Gold's CheckOnWater), or anything else, undone
  if A.keepDry then V.try("flight.keep_dry", A.keepDry) end
  -- an engine seam step still running (Gen 1): the engine owns the player
  if A.busyStep() then S.wasBusy = true; return end

  -- adopt the position something else wrote: where a seam step landed, or
  -- a script's nudge
  local bx, bz = A.center()
  if bx and (S.wasBusy or abs(bx - S.x) > CELL * 3 or abs(bz - S.z) > CELL * 3) then
    S.x, S.z = bx, bz
  end
  S.wasBusy = false
  -- one airborne frame with the world idle (lib/achievements)
  if V.ach and V.ach.airTick then V.try("ach.air", V.ach.airTick) end

  if pressed(input, "start") and A.openMenu then
    V.try("flight.menu", A.openMenu)
    return
  end

  if S.dip and S.dip > 0 then S.dip = S.dip - 1 end
  if S.phase == "rise" then
    S.t = min(1, S.t + 1 / F.RISE_FRAMES)
    if S.t >= 1 then S.phase = "air" end
  elseif S.phase == "air" then
    if pressed(input, "b") then
      startDescent()
    else
      local hx, hz = heading(input)
      if hx and (hx ~= 0 or hz ~= 0) then
        S.facing = C.quantise(hx, hz, S.facing, C.TIE)
        local pace = F.PACE * (isDown(input, "a") and F.BOOST or 1)
        moveBody(A, hx, hz, r2(pace))
      end
    end
  end

  if S.phase == "descend" then
    local tg = S.target
    local dx, dz = tg.x - S.x, tg.z - S.z
    local d = sqrt(dx * dx + dz * dz)
    local pace = F.PACE
    if d > pace then
      S.x, S.z = S.x + dx / d * pace, S.z + dz / d * pace
      S.facing = C.quantise(dx, dz, S.facing, C.TIE)
    else
      S.x, S.z = tg.x, tg.z
      S.t = max(0, S.t - 1 / F.RISE_FRAMES)
    end
    -- a change of heart: a direction pressed before touchdown lifts off again
    local hx = heading(input)
    if hx and S.t > 0.5 and d <= pace then
      S.phase, S.t, S.target = "air", 1, nil
    end
  end

  -- a crossing this frame handed the player to an engine seam step
  if A.busyStep() then S.wasBusy = true; return end
  A.write(S.x, S.z, S.facing)
  if S.phase == "descend" and S.t <= 0 then
    -- the spot may have changed on the way down (someone walked onto it):
    -- checked again at touchdown, and if it can't be landed on any more the
    -- ride climbs back up instead
    local tg = S.target
    local still
    if tg.surf then
      still = F.surfLandable(tg.cx, tg.cy)
    else
      still = F.landable(tg.cx, tg.cy) or (tg.perch ~= nil and F.perchKind(tg.cx, tg.cy) == tg.perch)
    end
    if still then
      touchdown()
    else
      S.phase, S.target = "rise", nil
    end
  end
end

-- ------- the ride: shadow, mount, rider ---------------------------------------

-- The art failed mid-draw: the next source carries on for the rest of the flight.
local function artFailed(err)
  V.warnOnce("flight.art." .. tostring(S.art and S.art.source), err)
  local art, i = Mount.resolve(V.generation or 1, S.game, S.mon, S.artIndex)
  -- (the next source flies on its flying art too, where it has one)
  if art and art.mode then V.try("flight.art_mode", art.mode, art, "fly") end
  S.art, S.artIndex = art, i
  S.geo = {}
end

local function drawShadow(lx, ly, width)
  local G = love.graphics
  local r, g, b, a = G.getColor()
  G.setColor(0, 0, 0, 0.28)
  G.ellipse("fill", lx + CELL / 2, ly + CELL - F.SHADOW_RISE, max(4, floor(width / 2 + 0.5)), 3)
  G.setColor(r, g, b, a)
end

-- everything below local row `clipY` is cut from what `fn` draws
local function withClip(clipY, fn, ...)
  local G = love.graphics
  if not (G.transformPoint and G.getScissor and G.intersectScissor) then return fn(...) end
  local _, sy = G.transformPoint(0, clipY)
  local sx0, sy0, sw, sh = G.getScissor()
  G.intersectScissor(0, 0, 32768, max(0, floor(sy + 0.5)))
  local ok, a, b = pcall(fn, ...)
  if sx0 then G.setScissor(sx0, sy0, sw, sh) else G.setScissor() end
  if not ok then error(a, 0) end
  return a, b
end

-- ------- the art's own body shift between its wing frames ----------------------
--
-- Some overworld art draws its second walk / wing frame with the whole body
-- a pixel or two lower (a hop in its walk). Lifting the ride on that frame
-- while the body inside the art drops would move the rider against the
-- mount -- a jitter. So the art is measured once per heading: both wing
-- frames are drawn into a small canvas, and the vertical shift that best
-- lays the first frame over the second (the most opaque pixels in common:
-- the body is most of the art, so flapping wings barely count) is the
-- body's shift. The rider follows that shift exactly, and the ride adds its
-- own pixel of bob only for art whose body holds still. Art that can't be
-- measured (no canvas) keeps the plain bob, mount and rider together.

-- opaque pixels of an ImageData-like `data` (getDimensions, getPixel) as a
-- set of row strings, and the opaque box: rows[y] = { [x] = true }
local function opaqueRows(data)
  local w, h = data:getDimensions()
  local rows, y0, y1 = {}, nil, nil
  -- the raw RGBA8 bytes when the data hands them over (one string read, not
  -- a call per pixel); getPixel otherwise
  local bytes = nil
  if type(data.getString) == "function" and (type(data.getFormat) ~= "function" or data:getFormat() == "rgba8") then
    local okS, str = pcall(data.getString, data)
    if okS and type(str) == "string" and #str >= w * h * 4 then bytes = str end
  end
  local byte = string.byte
  for y = 0, h - 1 do
    local row = nil
    for x = 0, w - 1 do
      local a
      if bytes then
        a = byte(bytes, (y * w + x) * 4 + 4)
      else
        a = select(4, data:getPixel(x, y))
      end
      if a > 0 then
        row = row or {}
        row[x] = true
      end
    end
    if row then
      rows[y] = row
      y0 = y0 or y
      y1 = y
    end
  end
  return rows, y0, y1
end

-- the body's shift from frame `a` to frame `b` (ImageData-like, same size):
-- the vertical offset in -SHIFT_MAX..SHIFT_MAX laying the most of a's
-- opaque pixels on b's (positive: b's body is lower). Ties, and any gain of
-- under 4% over no shift at all, count as no shift. nil when either is empty.
function F.frameShift(a, b)
  local ra, a0, a1 = opaqueRows(a)
  local rb = opaqueRows(b)
  if not a0 or not next(rb) then return nil end
  local scores = {}
  for dy = -F.SHIFT_MAX, F.SHIFT_MAX do
    local n = 0
    for y = a0, a1 do
      local rowA, rowB = ra[y], rb[y + dy]
      if rowA and rowB then
        for x in pairs(rowA) do if rowB[x] then n = n + 1 end end
      end
    end
    scores[dy] = n
  end
  local best, bestN = 0, scores[0]
  for d = 1, F.SHIFT_MAX do
    for _, dy in ipairs({ d, -d }) do
      if scores[dy] > bestN then best, bestN = dy, scores[dy] end
    end
  end
  if bestN <= scores[0] * 1.04 then return 0 end
  return best
end

local shiftCanvas = nil
local SHIFT_W, SHIFT_H = 128, 128

-- the clock that shows beat `want` of `art` (its first, searching a few
-- whole cycles), or nil
local function clockFor(art, want, beats)
  local span = math.ceil(Mount.FLAP_TICKS) * (beats + 1) * 2
  for c = 0, span do
    local ok = pcall(art.tick, art, c)
    if not ok then return nil end
    if art.beat == want then return c end
  end
  return nil
end

-- one frame of `art` facing `facing` at `clock`, drawn off screen: its
-- ImageData, or nil
local function frameAt(G, art, facing, clock)
  V.try("flight.shift_tick", art.tick, art, clock)
  G.push("all")
  local okD = pcall(function()
    G.setCanvas(shiftCanvas)
    G.origin()
    -- a clean slate: whatever the draw around it had on (a scissor, a
    -- stencil test, a shader, a blend) is put back by the pop below
    if G.setScissor then G.setScissor() end
    if G.setStencilTest then G.setStencilTest() end
    if G.setShader then G.setShader() end
    if G.setBlendMode then G.setBlendMode("alpha") end
    G.clear(0, 0, 0, 0)
    G.setColor(1, 1, 1, 1)
    -- the art's tile, low and centred: room above for tall art
    art:draw(SHIFT_W / 2 - CELL / 2, SHIFT_H - CELL * 2, 0, 0, facing)
  end)
  G.setCanvas()
  G.pop()
  if not okD then return nil end
  local okI, data = pcall(shiftCanvas.newImageData, shiftCanvas)
  if not okI then return nil end
  return data
end

-- every frame of `art` facing `facing`, drawn off screen: the body's drop
-- on each beat against beat 0, in whole px ({ [beat] = px }), or nil when
-- it can't be measured. The art is put back on the flight's own clock.
function F.measureShifts(art, facing, clock)
  local G = love and love.graphics
  if not (art and art.beat ~= nil and G and G.newCanvas and G.setCanvas and G.push and G.pop
          and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H)
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  local beats = max(2, floor(tonumber(art.beats) or 2))
  local frames = {}
  local okAll = true
  for b = 0, beats - 1 do
    local c = clockFor(art, b, beats)
    if c == nil then
      if b == 0 then okAll = false end
      break
    end
    local data = frameAt(G, art, facing, c)
    if not data then okAll = false break end
    frames[b] = data
  end
  V.try("flight.shift_tick", art.tick, art, clock or S.clock)
  local shifts = nil
  if okAll and frames[0] then
    shifts = {}
    for b = 1, beats - 1 do
      if frames[b] then
        local okS, d = pcall(F.frameShift, frames[0], frames[b])
        if okS and d then shifts[b] = d end
      end
    end
    if next(shifts) == nil then shifts = nil end
  end
  for _, data in pairs(frames) do
    if type(data.release) == "function" then pcall(data.release, data) end
  end
  return shifts
end

-- the body's drop on the second frame (beat 1) against the first, or nil
function F.measureShift(art, facing)
  local shifts = F.measureShifts(art, facing)
  return shifts and shifts[1] or nil
end

-- the mount, grown by `s` about its feet (fx, fy), A px above its tile
local function drawMount(G, art, px, py, camX, camY, fx, fy, A, s, facing)
  G.translate(fx, fy)
  G.scale(s, s)
  G.translate(-fx, -fy)
  local r, g, b, a = G.getColor()
  G.setColor(1, 1, 1, 1)
  art:draw(px, py - A, camX, camY, facing)
  G.setColor(r, g, b, a)
end

-- The ride, drawn where the player is drawn. `px, py` is the player's ground
-- tile (its whole-pixel top-left, world px); `camX, camY` what the sprite
-- draw subtracts to reach the current coordinates; `drawRider(dx, dy)` draws
-- the player's own sprite (the engine's, or any player mod's) moved by
-- (dx, dy). Returns what drawRider returned.
function F.drawRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  if G and S.phase == "idle" and SR.on then return F.drawSurfRide(px, py, camX, camY, drawRider) end
  if G and S.phase == "idle" and RD.on and RD.art then return F.drawGroundRide(px, py, camX, camY, drawRider) end
  if not G or S.phase == "idle" then return drawRider(0, 0) end
  local lx, ly = floor(px - camX), floor(py - camY)
  local A = F.altitude()
  local s = F.growth()
  local facing = S.facing
  local art = S.art
  local h, seatX, seatY = CELL, nil, nil
  if art then
    -- measured once per heading: a seat that never moves against the mount
    S.geo = S.geo or {}
    local geo = S.geo[facing]
    if not geo then
      geo = { h = CELL }
      local okH, hh = pcall(art.height, art, facing)
      if okH and tonumber(hh) then geo.h = hh end
      local okS, sx, sy = pcall(art.seat, art, facing)
      if okS and tonumber(sx) and tonumber(sy) then geo.seatX, geo.seatY = sx, sy end
      local okM, d = pcall(F.measureShifts, art, facing)
      if okM then
        geo.shifts = d
        geo.shift = d and d[1] or nil
      else
        V.warnOnce("flight.shift", d)
      end
      S.geo[facing] = geo
    end
    h, seatX, seatY = geo.h, geo.seatX, geo.seatY
  end
  drawShadow(lx, ly, min(28, max(10, h * 0.8)) * max(0.5, s))
  if art then
    -- the mount on its tile A px up, grown about its feet
    G.push()
    local ok, err = pcall(drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, s, facing)
    G.pop()
    if not ok then artFailed(err) end
  end
  -- the rider: seated on its back, its lowest rows sunk into it
  local shiftX, seatH = Mount.seatOf(h, seatX, seatY, s)
  local sink = floor(Mount.SINK * s + 0.5)
  -- A whole, plus a whole seat offset: every pixel the mount moves, the
  -- rider moves too -- and with the body inside the art when its second
  -- wing frame sits lower (F.riderShift)
  local lift = max(0, A + floor(seatH + 0.5) - sink - F.riderShift())
  local clipY = ly + CELL - lift - sink
  if sink <= 0 then return drawRider(shiftX, -lift) end
  return withClip(clipY, drawRider, shiftX, -lift)
end

-- ------- the surf ride --------------------------------------------------------------
--
-- With SURF RIDE on, surfing draws the Pokemon you surf on in place of the
-- game's own surf sprite (Gen 1 / 2) or surf blob (Gen 3): its art from the
-- same sources as a flight (Wilds of Hoenn, Untamed Advanced, Vivid Worlds
-- OG, Untamed Tohjo, else its party icon), walking its followers' own walk
-- cycle, sunk into the water to under half its height, you seated on its
-- back. Which Pokemon: the one picked from the party menu (its SURF row),
-- else the one the game itself surfs with (its own SURF check, mods'
-- fieldmove.eligibility included); landing on the water from a flight, the
-- first Pokemon in the party. Art that can't be drawn: the game's own sprite.

function F.surfOn() return V.option("surf", true) ~= false end
function F.surfRiding() return SR.on end

local menuMon, menuAt = nil, -1e9

local function isEgg(m) return type(m) ~= "table" or m.isEgg == true or m.egg == true end

-- (1.3.0) how big a Pokemon is (lib/size), loaded on first use
local SizeMod = nil
function F.size()
  if SizeMod == nil then
    local ok, Z = pcall(V.require, "size")
    SizeMod = ok and Z or false
    if not ok then V.warnOnce("flight.size", Z) end
  end
  return SizeMod or nil
end
-- big enough to carry the player for `kind` (lib/size); with no size module
-- at all, yes (as before 1.3.0)
function F.bigEnough(mon, kind)
  local Z = F.size()
  if not Z then return true end
  return (Z.carries(mon, kind))
end

-- Can `mon` carry the player in FLIGHT? The same rule as the party menu's
-- FLY: it knows FLY, or the game grants it FLY without the move (a mod's
-- HM-without-teaching, through fieldmove.eligibility -- `granted` when the
-- party menu already shows it a FLY row) and its species can learn FLY;
-- and it's 2'06" or taller. (The badge and outdoors: the takeoff's own
-- checks, as ever.) true, or false and why ("move" | "learn" | "small" |
-- "unknown").
-- the field move's user, under TRUE SPECIES: `who` (the game's and the
-- mods' answer) if it's big enough, else the first other party member big
-- enough that knows the move, else nobody
local SIZE_OF = { FLY = "fly", SURF = "surf" }
local function moveName(id)
  if type(id) == "string" then return (id:upper():gsub("^MOVE_", "")) end
  local n = tonumber(id)
  if n == 19 then return "FLY" elseif n == 57 then return "SURF" end
  return nil
end
local function knowsMove(mon, name)
  if type(mon) ~= "table" or type(mon.moves) ~= "table" then return false end
  for _, m in ipairs(mon.moves) do
    local id = type(m) == "table" and (m.id or m.move or m.name) or m
    if moveName(id) == name then return true end
  end
  return false
end
function F.eligible(who, moveId, ectx)
  local name = moveName(moveId)
  local kind = name and SIZE_OF[name]
  if not kind or type(who) ~= "table" then return who end
  if F.bigEnough(who, kind) then return who end
  local party = type(ectx) == "table" and (ectx.party or (type(ectx.save) == "table" and ectx.save.party)) or nil
  for _, m in ipairs(type(party) == "table" and party or {}) do
    if m ~= who and not isEgg(m) and knowsMove(m, name) and F.bigEnough(m, kind) then return m end
  end
  return nil
end

function F.canCarryFly(mon, granted)
  local A = arm()
  if isEgg(mon) or not A then return false, "move" end
  local how = false
  if A.canFly then
    local ok, r = pcall(A.canFly, mon)
    if ok then how = r end
  end
  if how ~= true then
    if not (how == "mod" or granted) then return false, "move" end
    local learns = nil
    if A.learns then
      local ok, r = pcall(A.learns, mon.species, "FLY")
      if ok then learns = r end
    end
    if learns ~= true then return false, "learn" end
  end
  local Z = F.size()
  if Z then
    local ok, why = Z.carries(mon, "fly")
    if not ok then return false, why end
  end
  return true
end


-- does `mon` know SURF (move 57 in every generation, or by name)?
local function knowsSurf(mon)
  if type(mon) ~= "table" or type(mon.moves) ~= "table" then return false end
  for _, m in ipairs(mon.moves) do
    local id = m
    if type(m) == "table" then id = m.id or m.move or m.name end
    if tonumber(id) == 57 then return true end
    if type(id) == "string" and id:upper():gsub("^MOVE_", ""):gsub("%s+", "_") == "SURF" then return true end
  end
  return false
end
F.knowsSurf = knowsSurf

-- the party's lead: the first Pokemon that is no egg and can still stand
local function leadMon(A)
  if not A.party then return nil end
  local ok, party = pcall(A.party)
  if not ok or type(party) ~= "table" then return nil end
  for _, m in ipairs(party) do
    if not isEgg(m) and (tonumber(m.hp) or 1) > 0 then return m end
  end
  return nil
end

-- the Pokemon walking behind the player: a follower mod's own word where it
-- says (Vivid Worlds OG's and Wilds of Hoenn's followerAdapter.mon), else
-- the party's lead (the engine's followers, Untamed Tohjo / Advanced)
local FOLLOWER_MODS = { "vivid_worlds_og", "wilds_of_hoenn" }
local function followerMon(A)
  for _, id in ipairs(FOLLOWER_MODS) do
    local found = Mount.find(id)
    local fa = found and type(found.exports) == "table" and found.exports.followerAdapter
    if type(fa) == "table" and type(rawget(fa, "mon")) == "table" then return fa.mon end
  end
  return leadMon(A)
end

local function sameMon(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  if rawequal(a, b) then return true end
  if a.species ~= b.species then return false end
  if a.personality ~= nil or b.personality ~= nil then return a.personality == b.personality end
  -- Gen 1 / 2: no personality value; the trainer, level and stats say it
  return a.level == b.level and (a.otId or a.ot) == (b.otId or b.ot) and a.exp == b.exp
end
F._sameMon = sameMon

-- back from the water with the follower hidden under the player: it comes
-- out beside them, as after a landing
function F.surfFollowerBack()
  local A = arm()
  if A and A.placeFollowers and not F.aloft() then V.try("flight.followers_place", A.placeFollowers) end
  if not F.aloft() then V.try("flight.followers_show", F.showFollowers) end
end

local pickSurfMonRaw
-- (1.3.0) under 2 feet, no Pokemon is drawn under the player: the game's own
-- surf sprite, as for a Pokemon with no art
local function pickSurfMon(A)
  local m = pickSurfMonRaw(A)
  if m ~= nil and not F.bigEnough(m, "surf") then return nil end
  return m
end
function pickSurfMonRaw(A)
  local p = SR.pending
  SR.pending = nil
  if p ~= nil and not isEgg(p) and frameNo - (SR.pendingAt or -1e9) <= 30 then return p end
  local okG, gameMon = false, nil
  if A.surfMon then okG, gameMon = pcall(A.surfMon) end
  if not okG then gameMon = nil end
  local m = menuMon
  menuMon = nil                   -- (one surf per pick)
  if m ~= nil and frameNo - menuAt <= F.SURF_MENU_FRAMES and not isEgg(m)
     and (knowsSurf(m) or rawequal(m, gameMon)) then
    return m
  end
  if type(gameMon) == "table" then return gameMon end
  -- no Pokemon the game would surf with: no ride (the game's own sprite),
  -- never just whoever leads the party
  return nil
end

function dropSurf()
  local hid = SR.hidFollower
  SR.on, SR.mon, SR.art, SR.geo, SR.failed, SR.noMon, SR.hidFollower = false, nil, nil, nil, false, false, false
  if hid then F.surfFollowerBack() end
end
F.dropSurf = dropSurf

-- each frame: is the player surfing (and the ride on)? who carries them?
-- Emerald Lens's own ridden Pokemon (its SURF row set to a kit for this
-- game) draws the surfing player: the surf ride stands aside for it. With
-- its SURF row OFF (the look's blob or the game's), the surf ride draws.
-- Read again once a second (the option can change from its menu).
local lensKit = { at = -1000, on = false }
function F.lensSurfs()
  if frameNo - lensKit.at < 60 and lensKit.at >= 0 then return lensKit.on end
  lensKit.at = frameNo
  lensKit.on = false
  local A = arm()
  if A and A.lensFamily and Mount.lensSurfKit then
    local okF, fam = pcall(A.lensFamily)
    if okF and fam then
      local okK, kit = pcall(Mount.lensSurfKit, fam)
      lensKit.on = okK and kit ~= nil
    end
  end
  return lensKit.on
end
function F._lensRecheck() lensKit.at = -1000 end

local function surfFrame()
  frameNo = frameNo + 1
  local A = arm()
  local riding = false
  if A and A.surfRiding and F.surfOn() and S.phase == "idle" and S.perch == nil and not F.lensSurfs() then
    local ok, r = pcall(A.surfRiding)
    riding = ok and r == true
  end
  if not riding then
    -- (a surf no Pokemon could be found for ends too: the next one looks again)
    if SR.mon ~= nil or SR.on or SR.noMon then dropSurf() end
    return
  end
  if SR.mon == nil and not SR.noMon then
    SR.mon = pickSurfMon(A)
    SR.noMon = SR.mon == nil
    SR.art, SR.failed, SR.clock, SR.geo = nil, false, 0, {}
  end
  if not SR.art and not SR.failed and SR.mon ~= nil then
    local game = nil
    if A.game then
      local okG, g = pcall(A.game)
      if okG then game = g end
    end
    local okR, art = pcall(Mount.resolve, V.generation or 1, game or S.game, SR.mon, nil)
    if okR and type(art) == "table" then SR.art = art else SR.failed = true end
    -- its own water art where its mod has one (it then sits in the water as
    -- that mod's followers do), else its walk, sunk to its measured depth
    if SR.art and SR.art.mode then V.try("flight.surf_mode", SR.art.mode, SR.art, "surf") end
    if not okR then V.warnOnce("flight.surf_art", art) end
    SR.geo = {}
  end
  SR.on = SR.art ~= nil
  -- the follower IS the Pokemon carrying the player: out of sight until the
  -- surf ends (a different Pokemon keeps following, as its mod has it)
  local hide = SR.on and sameMon(SR.mon, followerMon(A))
  if hide and not SR.hidFollower then
    SR.hidFollower = true
    V.try("flight.followers_hide", F.hideFollowers)
  elseif not hide and SR.hidFollower then
    SR.hidFollower = false
    F.surfFollowerBack()
  end
  if SR.hidFollower then F.keepHidden() end
  if SR.on then
    SR.clock = SR.clock + 1
    local ok, err = pcall(SR.art.tick, SR.art, SR.clock)
    if not ok then
      V.warnOnce("flight.surf_tick", err)
      SR.art, SR.on, SR.failed = nil, false, true
    end
  end
end
F.surfFrame = surfFrame

-- the shape of `art` facing `facing`, measured once (height, seat, shifts)
local function geoFor(store, art, facing, clock)
  local geo = store[facing]
  if geo then return geo end
  geo = { h = CELL }
  local okH, hh = pcall(art.height, art, facing)
  if okH and tonumber(hh) then geo.h = hh end
  local okS, sx, sy = pcall(art.seat, art, facing)
  if okS and tonumber(sx) and tonumber(sy) then geo.seatX, geo.seatY = sx, sy end
  local okM, d = pcall(F.measureShifts, art, facing, clock)
  if okM then
    geo.shifts = d
    geo.shift = d and d[1] or nil
  else
    V.warnOnce("flight.shift", d)
  end
  if store == RD.geo and F.RIDE_SEAT_STYLES[art.style] then
    local okR, seat = pcall(F.measureRideSeat, art, facing, clock)
    if okR then geo.ride = seat else V.warnOnce("flight.ride_seat", seat) end
  end
  if store == SR.geo and not art.water then
    local okK, k = pcall(F.measureSink, art, facing, clock)
    if okK then geo.sink = k end
  end
  store[facing] = geo
  return geo
end

-- px the surfing mount sits under the water line, for art `h` px tall
-- (when its shape can't be measured)
function F.surfSink(h)
  return max(F.SURF_SINK_MIN, min(F.SURF_SINK_MAX, floor((tonumber(h) or CELL) * F.SURF_SINK + 0.5)))
end

-- How deep land art sits in the water, from its own shape (`rows`, as
-- opaqueRows reads a frame): a body floats with the water at its widest --
-- a Lapras's shell, a Wailmer's belly -- so the water line goes just under
-- the widest row of its lower body, never deeper than F.SURF_SINK of its
-- height (a slim one) and never shallower than F.SURF_SINK_MIN. Pure.
function F.bodySink(rows, y0, y1)
  if not (y0 and y1) or y1 < y0 then return nil end
  local h = y1 - y0 + 1
  local deepest = max(F.SURF_SINK_MIN, floor(h * F.SURF_SINK + 0.5))
  local top = y1 - deepest
  local wide, widest = nil, -1
  for y = y1, max(y0, top), -1 do
    local n = 0
    local row = rows[y]
    if row then for _ in pairs(row) do n = n + 1 end end
    if n > widest then wide, widest = y, n end
  end
  if not wide then return nil end
  return max(F.SURF_SINK_MIN, min(deepest, F.SURF_SINK_MAX, y1 - wide))
end

-- its rest frame drawn off screen, its depth in the water measured
function F.measureSink(art, facing, clock)
  local G = love and love.graphics
  if not (art and G and G.newCanvas and G.setCanvas and G.push and G.pop and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H)
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  local c0 = 0
  if art.beat ~= nil then c0 = clockFor(art, 0, max(2, floor(tonumber(art.beats) or 2))) or 0 end
  local data = frameAt(G, art, facing, c0)
  V.try("flight.sink_tick", art.tick, art, clock or 0)
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not okR then return nil end
  return F.bodySink(rows, y0, y1)
end

-- ------- the ground ride's seat (1.3.1) --------------------------------------------
--
-- On foot the rider sits where a rider would on that Pokemon's own art, as
-- it's drawn walking: its silhouette (the rest frame, drawn off screen once
-- per heading) is read for
--   left / right  its back: the top edge of the body behind its head (the
--                 rear 35-80% of its length from the head, taken low so a
--                 tail or a mane standing up doesn't count), the rider
--                 shifted that way, drawn over it
--   down          (coming toward you) the rider behind it, raised so head
--                 and shoulders show over its head
--   up            (going away) the rider over its back, lower than its head
-- and so an upright Pokemon (a Typhlosion) carries the rider on its back
-- and shoulders, not its head. Art that can't be measured gets the same
-- poses from its height alone.
F.RIDE_BACK_FROM, F.RIDE_BACK_TO = 0.35, 0.80   -- of its length, from the head
F.RIDE_BACK_LOW = 0.65                          -- the band's tops, this far toward the lowest
F.RIDE_SEAT_MIN, F.RIDE_SEAT_MAX = 0.30, 0.62   -- side seat, of its height
F.RIDE_SEAT_DOWN = 0.50                         -- seat (of its height) coming toward you
F.RIDE_SEAT_UP = 0.45                           -- going away
F.RIDE_SHIFT_MAX = 0.35                         -- the seat's sideways shift, at most this of its length
F.RIDE_SHIFT_DEFAULT = 3                        -- (unmeasured) px toward the tail
-- the rider's own height (px above its feet: the player's sprite) and how
-- much of it shows over the Pokemon's head when it sits behind
F.RIDER_H = { 16, 16, 22 }
-- (the art styles seated this way; GBC / GBA sprites and icons keep 1.3.0's)
F.RIDE_SEAT_STYLES = { hgss = true, pmd = true }
F.RIDER_PEEK = 0.36
F.RIDER_W = 10                                  -- the rider's body, px across
F.RIDE_HEAD = 0.2                               -- its head: the top fifth of it
F.RIDE_HEAD_OVER = 4                            -- the rider's columns over it that seat it behind

-- the seat on a silhouette `rows` (opaqueRows' sets, y0..y1) whose tile
-- bottom is row `feet` and centre column `cx`: { seatH (px above the tile
-- bottom), dx (px, + right), topC (its top over the centre, px above the
-- tile bottom), behind (the rider drawn behind it) }, or nil. Pure.
function F.rideSeat(rows, y0, y1, facing, feet, cx)
  if not (y0 and y1) or y1 < y0 then return nil end
  local colTop, xmin, xmax = {}, nil, nil
  for y = y0, y1 do
    local row = rows[y]
    if row then
      for x in pairs(row) do
        if not colTop[x] then
          colTop[x] = y
          if not xmin or x < xmin then xmin = x end
          if not xmax or x > xmax then xmax = x end
        end
      end
    end
  end
  if not xmin then return nil end
  local H = feet - y0
  if H < 4 then return nil end
  local topCY = nil
  local cx0 = floor(cx)
  for x = cx0 - 3, cx0 + 3 do
    local t = colTop[x]
    if t and (not topCY or t < topCY) then topCY = t end
  end
  local topC = feet - (topCY or y0)
  local out = { topC = topC, dx = 0, behind = false }
  if facing == "left" or facing == "right" then
    local W = xmax - xmin + 1
    local tops, sumX = {}, 0
    for x = xmin, xmax do
      local f = facing == "left" and (x - xmin) / W or (xmax - x) / W
      if colTop[x] and f >= F.RIDE_BACK_FROM and f <= F.RIDE_BACK_TO then
        tops[#tops + 1] = colTop[x]
        sumX = sumX + x
      end
    end
    local seatH = H * F.RIDE_SEAT_DOWN
    if #tops > 0 then
      table.sort(tops)
      local back = tops[max(1, min(#tops, floor(#tops * F.RIDE_BACK_LOW + 0.5)))]
      seatH = feet - back
      local lim = W * F.RIDE_SHIFT_MAX
      out.dx = floor(max(-lim, min(lim, sumX / #tops + 0.5 - cx)) + 0.5)
    end
    out.seatH = max(H * F.RIDE_SEAT_MIN, min(H * F.RIDE_SEAT_MAX, seatH))
    -- clear of its head (its top fifth, in the front half of it): the seat
    -- moves back while the rider would cover the head and there's body
    -- under it; an upright one with no back clear of its head carries the
    -- rider behind it, the head in front
    local hx0, hx1 = nil, nil
    for x, t in pairs(colTop) do
      local f = facing == "left" and (x - xmin) / W or (xmax - x) / W
      if t <= y0 + H * F.RIDE_HEAD and f < 0.5 then
        if not hx0 or x < hx0 then hx0 = x end
        if not hx1 or x > hx1 then hx1 = x end
      end
    end
    if hx0 then
      local step = facing == "left" and 1 or -1
      local seatY = feet - out.seatH
      local dx = out.dx
      for _ = 1, W do
        local r0 = floor(cx + dx - F.RIDER_W / 2)
        local r1 = r0 + F.RIDER_W
        if r1 <= hx0 or r0 > hx1 then break end
        local nx = floor(cx + dx + step)
        if not colTop[nx] or colTop[nx] > seatY + 3 or abs(dx + step) > W * 0.5 then break end
        dx = dx + step
      end
      out.dx = dx
      -- (a rider over a real share of its head: 4 of its 10 columns)
      local r0 = floor(cx + dx - F.RIDER_W / 2)
      local over = min(r0 + F.RIDER_W - 1, hx1) - max(r0, hx0) + 1
      if over >= F.RIDE_HEAD_OVER then out.behind = true end
    end
  elseif facing == "up" then
    out.seatH = H * F.RIDE_SEAT_UP
  else
    out.seatH = H * F.RIDE_SEAT_DOWN
    out.behind = true
  end
  return out
end

-- (unmeasured art) the same poses from its height `h` alone
function F.rideSeatOf(h, facing)
  h = tonumber(h) or CELL
  if facing == "left" or facing == "right" then
    local dx = facing == "left" and F.RIDE_SHIFT_DEFAULT or -F.RIDE_SHIFT_DEFAULT
    return { seatH = h * 0.5, dx = dx, topC = h, behind = false }
  elseif facing == "up" then
    return { seatH = h * F.RIDE_SEAT_UP, dx = 0, topC = h, behind = false }
  end
  return { seatH = h * F.RIDE_SEAT_DOWN, dx = 0, topC = h, behind = true }
end

-- its rest frame drawn off screen, its seat measured (F.rideSeat)
function F.measureRideSeat(art, facing, clock)
  local G = love and love.graphics
  if not (art and G and G.newCanvas and G.setCanvas and G.push and G.pop and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H)
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  local c0 = 0
  if art.beat ~= nil then c0 = clockFor(art, 0, max(2, floor(tonumber(art.beats) or 2))) or 0 end
  local data = frameAt(G, art, facing, c0)
  V.try("flight.seat_tick", art.tick, art, clock or 0)
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not okR then return nil end
  -- (frameAt draws the art's tile low and centred)
  return F.rideSeat(rows, y0, y1, facing, SHIFT_H - CELL, SHIFT_W / 2)
end

-- The surf ride, drawn where the player is drawn (as F.drawRide): the
-- mount on the water, cut at the water line, the player seated on its back.
function F.drawSurfRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  local art = SR.art
  if not (G and art) then return drawRider(0, 0) end
  local A0 = arm()
  local facing = "down"
  if A0 and A0.facing then
    local okF, f = pcall(A0.facing)
    if okF and f then facing = f end
  end
  local geo = geoFor(SR.geo, art, facing, SR.clock)
  local h = geo.h
  local beat = art.beat or 0
  local moves = false
  if geo.shifts then for _, d in pairs(geo.shifts) do if d ~= 0 then moves = true end end end
  local bob = (beat ~= 0 and not moves) and F.BOB or 0
  local shift = (beat ~= 0 and geo.shifts and geo.shifts[beat]) or 0
  local lx, ly = floor(px - camX), floor(py - camY)
  local A, ok, err
  G.push()
  if art.water then
    -- its mod's own water art: drawn on its tile as that mod's followers
    -- swim (the art carries its own waterline / hover)
    A = bob
    ok, err = pcall(drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, 1, facing)
  else
    -- land art: lowered so `sink` rows of it are under the water line, cut there
    local sink = geo.sink or F.surfSink(h)
    A = bob + F.SURF_WATERLINE - sink
    local water = ly + CELL - F.SURF_WATERLINE
    ok, err = pcall(withClip, water, drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, 1,
      facing)
  end
  G.pop()
  if not ok then
    V.warnOnce("flight.surf_draw", err)
    SR.art, SR.on, SR.failed = nil, false, true
    return drawRider(0, 0)
  end
  local shiftX, seatH = Mount.seatOf(h, geo.seatX, geo.seatY, 1)
  local lift = max(0, A + floor(seatH + 0.5) - Mount.SINK - shift)
  return withClip(ly + CELL - lift - Mount.SINK, drawRider, shiftX, -lift)
end

-- The ground ride, drawn where the player is drawn (as F.drawSurfRide, on
-- dry land): the mount on its tile, walking its own walk while the player
-- moves, the player seated on its back -- the same seat, the same rider
-- draw (whatever sprite a mod gives the player) as in the air and on the
-- water.
function F.drawGroundRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  local art = RD.art
  if not (G and art) then return drawRider(0, 0) end
  local A0 = arm()
  local facing = "down"
  if A0 and A0.facing then
    local okF, f = pcall(A0.facing)
    if okF and f then facing = f end
  end
  local geo = geoFor(RD.geo, art, facing, RD.clock)
  local h = geo.h
  local beat = art.beat or 0
  local moves = false
  if geo.shifts then for _, d in pairs(geo.shifts) do if d ~= 0 then moves = true end end end
  local bob = (beat ~= 0 and not moves) and F.BOB or 0
  local shift = (beat ~= 0 and geo.shifts and geo.shifts[beat]) or 0
  local lx, ly = floor(px - camX), floor(py - camY)
  -- (1.3.1) HG/SS and PMD art: the seat on its own back, by heading
  -- (F.rideSeat); GBC / GBA follower art and party icons sit as in 1.3.0
  local seat
  if F.RIDE_SEAT_STYLES[art.style] then
    seat = geo.ride or F.rideSeatOf(h, facing)
  else
    local sx, sh = Mount.seatOf(h, geo.seatX, geo.seatY, 1)
    seat = { seatH = sh, dx = sx, topC = h, behind = false }
  end
  local lift = max(0, bob + floor(seat.seatH + 0.5) - Mount.SINK - shift)
  if seat.behind then
    -- coming toward you: head and shoulders over its head, the rest behind it
    local riderH = F.RIDER_H[V.generation or 1] or CELL
    local peek = floor(riderH * F.RIDER_PEEK + 0.5)
    lift = max(lift, bob + floor(seat.topC + 0.5) + peek - riderH)
  end
  local clipY = ly + CELL - lift - Mount.SINK
  -- coming toward you the rider goes first, behind it; else after, on it
  local ra, rb
  if seat.behind then ra, rb = withClip(clipY, drawRider, seat.dx, -lift) end
  G.push()
  local okM, errM = pcall(drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - bob, bob, 1, facing)
  G.pop()
  if not okM then
    V.warnOnce("flight.ground_ride_draw", errM)
    RD.art = nil
    if seat.behind then return ra, rb end
    return drawRider(0, 0)
  end
  if seat.behind then return ra, rb end
  return withClip(clipY, drawRider, seat.dx, -lift)
end

-- ------- followers: out of sight while airborne --------------------------------

local hiddenNpcs = setmetatable({}, { __mode = "k" })

-- an npc's draw, skipped while airborne (wrapped once per instance)
function F.hideNpc(npc)
  if type(npc) ~= "table" or rawget(npc, "_frFlightHide") then return end
  local base = npc.draw
  if type(base) ~= "function" then return end
  rawset(npc, "draw", function(self, ...)
    if F.followersAway() and hiddenNpcs[self] then return end
    return base(self, ...)
  end)
  rawset(npc, "_frFlightHide", true)
end

function F.hideFollowers()
  local A = arm()
  if not (A and A.followers) then return end
  local okF, Follow = pcall(V.require, "follow")
  for _, npc in ipairs(A.followers() or {}) do
    hiddenNpcs[npc] = true
    F.hideNpc(npc)
    -- out of sight and waiting where it stood: never a wall the player
    -- bumps into there (its own update, paused, would leave it as it was)
    if okF and type(Follow) == "table" and Follow.passesPlayer
       and Follow.passesPlayer(npc, nil) then
      npc.passable = true
    end
  end
end

-- the same, every frame: a follower the engine (or a follower mod) makes
-- anew -- at a map seam, a fade-in -- is hidden before it is ever drawn.
-- The arms also stop any follower npc's class draw while aloft
-- (F.isFollowerHidden), so not even the frame it is made on shows it.
function F.keepHidden()
  if not F.followersAway() then return end
  V.try("flight.followers_hide", F.hideFollowers)
end

-- is `npc` a follower the flight is keeping out of sight right now?
function F.isFollowerHidden(npc)
  if not F.followersAway() then return false end
  return type(npc) == "table" and hiddenNpcs[npc] == true
end

function F.showFollowers()
  for npc in pairs(hiddenNpcs) do hiddenNpcs[npc] = nil end
end

-- ------- the party menu ----------------------------------------------------------

-- FLY's row (the game's own, or one a mod added without the move) taken over
-- while FLIGHT is on and the player is not in the air. Field moves are set
-- aside where they make no sense:
--   in the air, or on a roof or a rock: every field move but FLY (in the
--     air, the game's own town map) and the game's own SOFTBOILED / MILK
--     DRINK -- no SURF, CUT or STRENGTH from the sky, and none a mod added
--   surfing or diving: only the game's own field-move rows (what the
--     Pokemon really knows, which the game itself judges), FLY, and SWEET
--     SCENT (wild Pokemon live in the water too) however it was added; any
--     other row a mod adds for a move the Pokemon doesn't know (QoL Comp's)
--     is set aside
-- This runs whether or not FLIGHT is on (the water rule is the walk's own).
local HEAL = { SOFTBOILED = true, MILK_DRINK = true }
local ON_WATER = { SWEET_SCENT = true }   -- kept on the water from any source

local function onWater(A)
  if not A.onWater then return false end
  local ok, yes = pcall(A.onWater)
  return ok and yes == true
end

local function vanillaRow(A, row)
  if not A.rowIsVanilla then return false end
  local ok, yes = pcall(A.rowIsVanilla, row)
  return ok and yes == true
end

function F.submenu(game, list, mon, ctx)
  local A = arm()
  if type(list) ~= "table" or not A or (ctx and ctx.battle) then return list end
  -- (1.3.0) TRUE SPECIES: a Pokemon too small to carry the player has no FLY
  -- (2'06") or SURF (2'00") row of any kind, the game's own included
  if type(mon) == "table" then
    local smallFly = not F.bigEnough(mon, "fly")
    local smallSurf = not F.bigEnough(mon, "surf")
    if smallFly or smallSurf then
      local kept = {}
      for _, row in ipairs(list) do
        local mv = nil
        if type(row) == "table" then
          local okM, m = pcall(A.rowMove, row)
          if okM then mv = m end
        end
        if not ((mv == "FLY" and smallFly) or (mv == "SURF" and smallSurf)) then kept[#kept + 1] = row end
      end
      list = kept
    end
  end
  -- the Pokemon whose menu this is: if its SURF row is picked, it carries
  -- the surf ride (a menu with no SURF row forgets any earlier pick)
  local hasSurf = false
  for _, row in ipairs(list) do
    if type(row) == "table" then
      local okM, mv = pcall(A.rowMove, row)
      if okM and mv == "SURF" then hasSurf = true break end
    end
  end
  if hasSurf and type(mon) == "table" then menuMon, menuAt = mon, frameNo else menuMon = nil end
  local aloft = F.aloft()
  local flight = F.enabled() or aloft
  local water = not aloft and onWater(A)
  if not (flight or water) then return list end
  local out = {}
  for _, row in ipairs(list) do
    local move = type(row) == "table" and A.rowMove(row) or nil
    if move == nil then
      out[#out + 1] = row
    elseif move == "FLY" then
      -- FLIGHT only for a Pokemon that can carry the player (F.canCarryFly:
      -- the party menu's own rule, plus 2'06" or taller); any other keeps
      -- the game's own FLY (the town map)
      if flight and not F.airborne() and (aloft or F.canCarryFly(mon, true)) then
        out[#out + 1] = A.flyRow(row, function(m, g) return F.select(g or game, m or mon) end)
      else
        -- (in the air, FLY stays the game's own: the town map, fast travel)
        out[#out + 1] = row
      end
    elseif aloft then
      if HEAL[move] and vanillaRow(A, row) then out[#out + 1] = row end
    elseif water then
      if vanillaRow(A, row) or ON_WATER[move] then out[#out + 1] = row end
    else
      out[#out + 1] = row
    end
  end
  return out
end

-- the two answers to FLY's prompt (and the line over them, where the game
-- asks with a message: the GBA party menu)
F.PROMPT = { "FLIGHT", "MAP" }
F.PROMPT_TEXT = "Fly freely, or fly to a town on the MAP?"
-- where only a yes / no can be asked (another mod's party screen: WoobOS's
-- modern menus), the same choice as two questions: YES to the first is
-- FLIGHT, YES to the second the MAP, NO (or B) to both goes back
F.ASK_FLIGHT = "Take off in\nfree FLIGHT?"
F.ASK_MAP = "Or fly to a town\non the MAP?"
function F.askTwice(ask, onChoose)
  ask(F.ASK_FLIGHT, function(yes)
    if yes then return onChoose(1) end
    ask(F.ASK_MAP, function(yes2)
      if yes2 then return onChoose(2) end
      onChoose(nil)
    end)
  end)
end

local function takeOff(game, mon)
  local A = arm()
  V.try("flight.close_menus", A.closeMenus, game)
  local okB, err = pcall(F.begin, game, mon)
  if not okB then
    V.warn("flight.begin", err)
    F.abort("failed")
  end
end

local function townMap(game, mon)
  local A = arm()
  V.try("flight.map", A.mapFly, game, mon)
end

-- FLY chosen on the ground: the game's own checks, then the question --
-- FLIGHT (fly freely) or MAP (the game's own FLY: the town map, and the
-- Pokemon sweeping the player away). Where the player can't take off
-- (diving) the game's own FLY runs straight away. Surfing, they take off
-- from the back of the Pokemon they surf on.
-- the Pokemon walking behind the player (lib/ride asks)
function F.followerMon()
  local A = arm()
  if not A then return nil end
  return followerMon(A)
end

-- FLY chosen from the follower (lib/ride): the game's own checks (its badge,
-- outdoors), then straight into the free flight -- no FLIGHT / MAP question,
-- the player asked to fly on it. Refused, the game's own reason is said.
F.CANT_FLY_HERE = "You can't fly\nhere!"
function F.flyFrom(game, mon)
  local A = arm()
  if not (A and F.enabled()) then return false end
  if not F.canCarryFly(mon) then return false end
  local ok, allowed, text, special = pcall(A.gate, game, mon)
  if not ok then
    V.warn("flight.gate", allowed)
    return false
  end
  local okC, can = pcall(A.canTakeOff)
  if special or not allowed or (okC and can == false) then
    local line = type(text) == "string" and text or (type(text) == "table" and type(text.text) == "string"
      and text.text) or F.CANT_FLY_HERE
    if A.fieldText then V.try("flight.refuse_field", A.fieldText, line) end
    return false
  end
  takeOff(game, mon)
  return true
end

function F.select(game, mon)
  local A = arm()
  if not A then return end
  local ok, allowed, text, special = pcall(A.gate, game, mon)
  if not ok then
    V.warn("flight.gate", allowed)
    return
  end
  if special then
    -- the game's own FLY has something to do here (Ruby / Sapphire's
    -- braille puzzle): it runs instead
    V.try("flight.special", special)
    return
  end
  if not allowed then
    V.try("flight.refuse", A.refuse, game, text)
    return
  end
  local okC, can = pcall(A.canTakeOff)
  if okC and can == false then
    townMap(game, mon)
    return
  end
  local okP, err = pcall(A.prompt, game, F.PROMPT, function(choice)
    if choice == 1 then
      takeOff(game, mon)
    elseif choice == 2 then
      townMap(game, mon)
    end
    -- (B: back where the question was asked)
  end)
  if not okP then
    -- no prompt could open: the free flight, as FLIGHT asks
    V.warn("flight.prompt", err)
    takeOff(game, mon)
  end
end

-- ------- no saving in the air ------------------------------------------------------

-- is `row` the START menu's SAVE row? (Gold's and the GBA games' rows say
-- `id = "save"`; Red / Blue / Yellow's is its label, as the game writes it)
local function saveLabel()
  local ok, Strings = pcall(require, "src.core.Strings")
  if ok and (type(Strings) == "function" or (type(Strings) == "table" and getmetatable(Strings))) then
    local okS, label = pcall(Strings, "SAVE")
    if okS and type(label) == "string" then return label end
  end
  return "SAVE"
end
function F.isSaveRow(row)
  if type(row) ~= "table" then return false end
  local id = row.id
  if type(id) == "string" and id:lower() == "save" then return true end
  if id ~= nil then return false end
  local label = row.label
  return type(label) == "string" and (label == "SAVE" or label == saveLabel())
end

F.LAND_FIRST = "Land first to\nsave the game!"

-- a copy of the START menu's rows whose SAVE only says to land first (the
-- arm shows it the way its game shows a message)
function F.landFirstSave(list, game)
  local A = arm()
  local out = {}
  for i, row in ipairs(list) do
    if F.isSaveRow(row) then
      local copy = {}
      for k, v in pairs(row) do copy[k] = v end
      copy.value = nil
      copy.onSelect = function(g)
        local gm = (type(g) == "table" and g) or game
        if A and A.landFirst then V.try("flight.land_first", A.landFirst, gm, F.LAND_FIRST) end
      end
      out[i] = copy
    else
      out[i] = row
    end
  end
  return out
end

-- ------- install ---------------------------------------------------------------

function F.install()
  local mod = V.mod
  -- above QoL Comp and every other row-adding mod (they run inside this
  -- wrap), so FLY rows they add without the move are seen too
  -- (1.3.0) TRUE SPECIES: the game's own FLY and SURF (a Surf prompt at the
  -- water, FLY's checks, a mod's way in) never pick a Pokemon too small to
  -- carry the player; another in the party that knows the move, if any
  mod.hooks:wrap("fieldmove.eligibility", function(nxt, moveId, ectx, ...)
    local who = nxt(moveId, ectx, ...)
    local ok, out = pcall(F.eligible, who, moveId, ectx)
    if ok then return out end
    V.warnOnce("flight.eligibility", out)
    return who
  end, 100)

  mod.hooks:wrap("ui.party.submenu", function(nxt, game, items, mon, ctx)
    local list = nxt(game, items, mon, ctx)
    local ok, out = pcall(F.submenu, game, list, mon, ctx)
    if ok and type(out) == "table" then return out end
    if not ok then V.warnOnce("flight.submenu", out) end
    return list
  end, 100)

  -- No saving in the air: the START menu's SAVE says "Land first to save
  -- the game!" while flying (every generation's menu runs this hook as it
  -- opens), and any other save (a mod's autosave) is refused until the
  -- player lands. On a
  -- roof or a rock a save records the player standing on the nearest real
  -- ground instead, so a loaded game never starts on a roof or at sea --
  -- with or without Free Roam installed.
  mod.hooks:wrap("ui.start_menu.items", function(nxt, game, items, ...)
    local list = nxt(game, items, ...)
    if not F.airborne() or type(list) ~= "table" then return list end
    local ok, out = pcall(F.landFirstSave, list, game)
    if ok and type(out) == "table" then return out end
    if not ok then V.warnOnce("flight.start_menu", out) end
    return list
  end, 100)
  mod.hooks:wrap("save.write", function(nxt, ...)
    if F.airborne() then return false end
    if not F.perched() then return nxt(...) end
    if not F.groundForSave() then return false end
    local ok, r = pcall(nxt, ...)
    -- refused further down (or failed): put the player back at once
    if not ok or r == false then F.restoreAfterSave() end
    if not ok then error(r, 0) end
    return r
  end, 100)

  -- no wild battle from the sky (or a roof)
  mod.hooks:wrap("encounter.roll", function(nxt, ...)
    if F.aloft() then return nil end
    return nxt(...)
  end, 100)

  -- (on a perch, the movement.collision link: see hookPerch. Installed again
  -- by a reload of the mods while perched, the old loader's link is gone:
  -- made again on this one)
  if S.perch ~= nil then
    unhookPerch = nil
    hookPerch()
  end

  -- the flight ends with anything that takes the player away
  local events = mod.events
  if type(events) == "table" and type(events.on) == "function" then
    -- (a perch ends with them too, but for a battle: that one is fought
    -- standing where the player is)
    -- (a new game is the save.created event -- save.new_game is a hook, never
    -- emitted -- reported as "save.new_game", the reason named since 1.0)
    for _, name in ipairs({ "world.blacked_out", "battle.started", "save.loaded", "save.created" }) do
      local reason = name == "save.created" and "save.new_game" or name
      pcall(events.on, events, name, function()
        F.abort(reason)
        if name ~= "battle.started" then
          F.endPerch(reason)
          dropSurf()
          SR.pending = nil
        end
      end)
    end
    -- the save has its snapshot: back into the air
    pcall(events.on, events, "save.writing", function() F.restoreAfterSave() end)
  end
end

-- Follower mods' touch battles wait until the player lands: Vivid Worlds OG
-- and Wilds of Hoenn (battleTrigger), Untamed Advanced (Owe.trigger). Checked
-- each frame until each is found (mods finish loading after this one).
local vetoed = {}
local function veto(obj, name)
  local base = type(obj) == "table" and obj[name]
  if type(base) ~= "function" or rawget(obj, "_frFlight_" .. name) then return end
  obj[name] = function(...)
    if S.phase ~= "idle" or S.perch ~= nil then return nil end
    return base(...)
  end
  rawset(obj, "_frFlight_" .. name, true)
end

local lookAgain = 0
function F.vetoTouchBattles(now)
  if now then lookAgain = 0 end
  lookAgain = lookAgain - 1
  if lookAgain > 0 then return end
  lookAgain = 120
  -- (by the object, not the mod: a reload of the mods makes new ones)
  for _, id in ipairs({ "vivid_worlds_og", "wilds_of_hoenn" }) do
    local found = Mount.find(id)
    local bt = found and type(found.exports) == "table" and found.exports.battleTrigger
    if type(bt) == "table" and vetoed[id] ~= bt then
      for _, m in ipairs({ "checkContact", "onPlayerStepped", "onChaserContact", "onPlayerBumped" }) do
        veto(bt, m)
      end
      vetoed[id] = bt
    end
  end
  local found = Mount.find("untamed_advanced")
  local E = found and type(found.exports) == "table" and found.exports.engine
  if type(E) == "table" and type(E.Owe) == "table" and vetoed.untamed_advanced ~= E.Owe then
    veto(E.Owe, "trigger")
    vetoed.untamed_advanced = E.Owe
  end
end

-- every frame from the arms' seams, airborne or not
-- perched: still on a perch cell of the same map? (anything that moved the
-- player off it -- a warp, the game's own Fly, a script, WALL WALK -- ends it)
local function perchFrame()
  local A = arm()
  if not A then return end
  local okM, key = pcall(A.mapKey)
  if okM and key ~= nil and key ~= S.perch.mapKey then F.endPerch("warp") return end
  local okD, dep = pcall(A.departing)
  if okD and dep then return end
  local okB, busy = pcall(A.busyStep)
  if okB and busy then return end
  local okC, cx, cy = pcall(A.cell)
  if okC and cx and not F.perchKind(cx, cy) then F.endPerch("walked") return end
  F.keepHidden()
end

function F.frame(input)
  V.try("flight.surf", surfFrame)
  if V.ach and V.ach.frame then V.try("ach.frame", V.ach.frame, input) end
  if V.ride and V.ride.frame then V.try("ride.frame", V.ride.frame, input) end
  V.try("flight.veto", F.vetoTouchBattles)
  F.restoreAfterSave()
  if S.perch and S.phase == "idle" then V.try("flight.perch", perchFrame) end
  -- (switching FLIGHT off mid-air never drops the player: it only stops the
  -- next takeoff)
  if S.phase == "idle" then return end
  -- the game's own Fly departing, or a warp / map load we did not make: the
  -- flight ends on the spot, every frame (menus and scripts included)
  local A = arm()
  if A then
    local okD, dep = pcall(A.departing)
    if okD and dep then F.abort("fly") return end
    local okM, key = pcall(A.mapKey)
    if okM and key ~= nil and S.mapKey ~= nil and key ~= S.mapKey then F.abort("warp") return end
  end
  F.keepHidden()
end

return F
