-- FREE ROAM / Gen 2 arm (Gold / Silver / Crystal).
--
-- Gen 2's overworld is src.world.gen2.World. Its native loop, per frame, is:
--   World:pollInput(input)  sets self.heldDir from the d-pad only
--   World:stepBody()        when idle and heldDir is set, calls
--                           self:movePlayer(dir): one grid step, 16 frames,
--                           chained back-to-back while the d-pad is held.
--
-- That grid step is the reason the earlier arm did nothing useful on Gold: it
-- could only ever choose a cardinal per step, so a diagonal became a staircase
-- and the player stayed tied to the grid. This arm does what the Gen 1 arm does
-- and what Gold/Silver's own voxel free camera does: it moves the body
-- CONTINUOUSLY, once per frame, and never calls the grid step while free.
--
-- How a free frame runs (World:stepBody, after the native body):
--   * the heading (a unit vector from the stick, or the keys, normalised) is
--     multiplied by the engine's own pace: 16 px per cell over the frames the
--     native walk would take, so a walk is 1 px/frame and a bicycle is 2 px/frame
--     (Bike.stepFrames). Deflection never changes speed.
--   * the body is a circle slid one axis at a time against the engine's own cell
--     verdicts (bounds, walkability, the side-wall permission veto, NPCs and
--     entities), so walls stop the blocked axis and the free one keeps going.
--   * the body's cell is kept current, and each cell crossing runs the engine's
--     own landing pipeline (grass, trainer sight, step events, warps, coord
--     scripts, step counting, wild encounters), exactly once per cell.
--   * the sprite is driven from the same position: facing from the heading,
--     the walk leg from the distance travelled, and p.px/p.py rounded to whole
--     pixels so the tiles stay crisp.
--
-- Hand-offs to native, so nothing the engine owns is re-implemented:
--   * scripts, menus, text, field moves, fishing, headbutt, the map-setup chain
--     and the Cycling Road downhill all keep the native loop (free defers).
--   * Surfing is free like walking (the water's own permissions, the surf
--     step's own pace, stepping onto land ends it as the cart does). Forced
--     tiles (ice, currents, whirlpools, forced doors) stay native: the body
--     treats them as a wall, and a firm push lines it up and hands the step
--     to the engine, whose own permission and forced-direction logic owns
--     those cells.
--   * a blocked push into a ledge, a map edge (connection) or a boulder asks the
--     engine's own handler once (tryLedgeJump / tryConnection / tryPushBoulder).
--     If it took the push, free motion pauses briefly while the engine animates
--     the jump, connection or push, then resumes.
--
-- Fails safe: any surprise (a missing method, an error) defers to the native
-- step with its own direction, so the worst case is the stock grid walk.

local V = ...
local C = V.core

local M = {}

local RADIUS = C.RADIUS
local unpackResults = (table and table.unpack) or unpack
local WALK_FRAMES = 16
local PAUSE_FRAMES = 24     -- free motion rests while the engine animates a push

local CAST_STEP = { down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }

local function optional(name)
  local ok, mod = pcall(require, name)
  if ok and type(mod) == "table" then return mod end
  return nil
end

local function callOr(world, name, fallback, ...)
  local f = world[name]
  if type(f) ~= "function" then return fallback end
  local ok, out = pcall(f, world, ...)
  if not ok then return fallback end
  return out
end

local function busy(world)
  -- an error here means the engine's state is unclear: defer to native
  if type(world.busy) ~= "function" then return true end
  local ok, b = pcall(world.busy, world)
  return (not ok) or b == true
end

-- Gold/Silver's live game is the instance World belongs to. Free motion owns
-- the overworld only when that game's screen stack is empty (no text, menu or
-- battle on top) and this World is the one on screen.
local function driving(world)
  local game = world.game
  if not game or game.world ~= world then return false end
  local stack = game.stack
  local top = stack and type(stack.top) == "function" and stack:top() or nil
  return top == nil
end

function M.install()
  local World = optional("src.world.gen2.World")
  if not World then return end
  if World.freeRoamHook then return end
  if type(World.pollInput) ~= "function" or type(World.stepBody) ~= "function" then
    return
  end

  local innerPoll = World.pollInput
  local innerStep = World.stepBody

  local Permissions = optional("src.world.gen2.Permissions")
  local FieldMoves = optional("src.world.gen2.FieldMoves")
  local Bike = optional("src.world.gen2.Bike")
  local Player = optional("src.world.gen2.Player")
  local Runtime = optional("src.mods.Runtime")
  if Player and tonumber(Player.STEP_FRAMES) then
    WALK_FRAMES = tonumber(Player.STEP_FRAMES)
  end

  local function optionOn()
    return V.option("enabled", true) ~= false
  end

  local followHint = C.newFollowHint()  -- the follower's step length (lib/core)
  local liveWorld = nil   -- the world last stepped (the free follower's player)

  -- the player's true centre, for the free follower (lib/follow): the free
  -- body's exact spot while it owns the player, else the engine's pixels
  V.playerCenter = function()
    local w = liveWorld
    local p = w and w.player
    if not (p and tonumber(p.px) and tonumber(p.py)) then return nil end
    if w._frTrueX and not p.moving and p.px == w._frPx and p.py == w._frPy then
      return w._frTrueX + 8, w._frTrueY + 8
    end
    return p.px + 8, p.py + 8
  end

  -- ---- eligibility -------------------------------------------------------

  local function surfing(world)
    return FieldMoves and type(FieldMoves.isSurfing) == "function"
      and FieldMoves.isSurfing(world.playerState) or false
  end

  -- The cell's own direction rules belong to the engine. Returns true when
  -- the current cell forces a direction (current, door, ice, whirlpool).
  local function forcedHere(world)
    if not Permissions then return false end
    local coll = callOr(world, "playerCollision", nil)
    if coll == nil then return false end
    local function test(name)
      local f = Permissions[name]
      if type(f) ~= "function" then return false end
      local ok, out = pcall(f, coll)
      return ok and out and true or false
    end
    return test("currentDirection") or test("doorForcedDirection")
      or test("isIce") or test("isWhirlpool")
  end

  -- the same rules for any cell (the body's next one); the rule names are
  -- one list for the session, not a new table on every cell checked
  local FORCED_RULES = { "currentDirection", "isIce", "isWhirlpool" }
  local function forcedAt(world, cx, cy)
    if not Permissions or not world.map then return false end
    local ok, coll = pcall(world.map.cellCollision, world.map, cx, cy)
    if not ok or coll == nil then return false end
    for i = 1, #FORCED_RULES do
      local f = Permissions[FORCED_RULES[i]]
      if type(f) == "function" then
        local okT, out = pcall(f, coll)
        if okT and out then return true end
      end
    end
    return false
  end

  -- Everything that must stay native, checked without moving anything.
  local function freeAllowed(world)
    if not optionOn() then return false end
    if not (world.map and world.player) then return false end
    if not driving(world) then return false end
    if busy(world) then return false end
    if world.mapSetup or world.moveState or world.fieldMove
       or world.fishing or world.headbutt then
      return false
    end
    if callOr(world, "downhill", false) then return false end
    if forcedHere(world) then return false end
    return true
  end

  -- ---- speed -------------------------------------------------------------

  -- frames per cell for this step, exactly as the native walk would take it:
  -- walk 16, bicycle 8, then any movement.speed mod hook on top.
  local function framesPerCell(world)
    local p = world.player
    local frames = WALK_FRAMES
    if Bike and type(Bike.stepFrames) == "function" then
      local ok, f = pcall(Bike.stepFrames, world.playerState, p.facing,
        false, WALK_FRAMES)
      if ok and tonumber(f) then frames = tonumber(f) end
    end
    if Runtime and type(Runtime.wantsHook) == "function"
       and Runtime.wantsHook("movement.speed") and type(Runtime.call) == "function" then
      local game = world.game
      local ok, out = pcall(Runtime.call, "movement.speed",
        function(v) return v end, frames, {
          onBike = FieldMoves and FieldMoves.isBiking
            and FieldMoves.isBiking(world.playerState) or false,
          surfing = surfing(world),
          downhill = false,
          playerState = world.playerState,
          player = p,
          input = game and game.input,
          save = game and game.save,
        })
      if ok and tonumber(out) then frames = math.max(1, math.floor(tonumber(out))) end
    end
    return frames
  end

  -- ---- body --------------------------------------------------------------

  -- The body's position is ours while free; the engine's player px/py are
  -- rewritten from it each frame. If the engine moved the player some other
  -- way (a warp, a script, a map change), adopt its position instead.
  local function adopt(world)
    local p = world.player
    local mapId = world.map and world.map.id
    local stale = world._frX == nil or world._frMap ~= mapId
      or p.px ~= world._frPx or p.py ~= world._frPy
    if stale then
      world._frX = (tonumber(p.px) or (p.cellX or 0) * 16) + 8
      world._frZ = (tonumber(p.py) or (p.cellY or 0) * 16) + 8
      world._frMap = mapId
      world._frPx, world._frPy = p.px, p.py
      world._frTrueX, world._frTrueY = nil, nil    -- no sub-pixel until it moves
    end
  end

  local function ensureWalkPhase(p)
    if p._frWalkPhase then return end
    p._frWalkPhase = true
    local engine = p.walkPhase
    p.walkPhase = function(self, ...)
      -- the engine's step phase reads Player.moving, which free motion never
      -- sets, so while free moves drive the leg from their own distance
      if self._frMoved then
        local t = (self.animClock or 0) % WALK_FRAMES
        return (t >= WALK_FRAMES / 4 and t < WALK_FRAMES * 3 / 4) and 1 or 0
      end
      if type(engine) == "function" then return engine(self, ...) end
      return 0
    end
  end

  -- the same landing pipeline the engine runs when a step lands
  local function landingEvents(world, p)
    if type(world.grassAt) == "function" then
      p.inGrass = callOr(world, "grassAt", nil, p.cellX, p.cellY)
      p.grassShake = p.inGrass or nil
    end
    if callOr(world, "checkTrainerBattle", false) then return true end
    if Runtime and type(Runtime.wants) == "function"
       and Runtime.wants("world.stepped") and world.map then
      Runtime.emit("world.stepped", { mapId = world.map.id,
        x = p.cellX, y = p.cellY,
        tile = world.map:cellCollision(p.cellX, p.cellY),
        tod = world.tod, daytime = world.daytime })
    end
    if type(world.clearWarpCooldownIfLeft) == "function" then
      V.try("gen2.warp_cooldown", world.clearWarpCooldownIfLeft, world)
    end
    if callOr(world, "checkWarpOnArrive", false) then return true end
    if not world.map then return true end
    if callOr(world, "tryCoordScript", false) then return true end
    if callOr(world, "countStep", false) then return true end
    if callOr(world, "tryWildEncounter", false) then return true end
    return false
  end

  -- can the engine's cell verdict let the body into (cx, cy)? nil = yes,
  -- otherwise the reason it refused
  -- the cell's surf permission (named, so no closure per cell checked)
  local function surfableAt(map, cx, cy)
    return Permissions and Permissions.surfable(map:cellCollision(cx, cy))
  end

  -- the collision lookup Permissions.stepPermitted is handed: one function
  -- for the session, pointed at the world and map just before each call
  -- (stepPermitted runs it synchronously and is done with it on return)
  local lookWorld, lookMap = nil, nil
  local function lookAcross(x, y)
    if type(lookWorld.cellCollisionAcross) == "function" then
      return lookWorld:cellCollisionAcross(lookMap, x, y)
    end
    return lookMap:cellCollision(x, y)
  end

  -- a person in the player's way on (cx, cy): the npc the world answers
  -- for the cell (a big object fills its whole blob), then any entity on it
  -- (or, with `stepping`, moving into it). NPCs and entities block as a
  -- wall, the body is not a sprite; the party follower never blocks the
  -- player (lib/follow's passesPlayer: it can be out of sight).
  local function personAt(world, p, cx, cy, stepping)
    local okF, Follow = pcall(V.require, "follow")
    local passes = okF and type(Follow) == "table" and Follow.passesPlayer or nil
    local npc = callOr(world, "npcAt", nil, cx, cy)
    if npc and npc ~= p and not npc.passable and not (passes and passes(npc, world)) then
      return npc
    end
    for _, e in ipairs(world.entities or {}) do
      if e ~= p and not e.passable
         and ((e.cellX == cx and e.cellY == cy)
           or (stepping and e.moving and e.targetX == cx and e.targetY == cy))
         and not (passes and passes(e, world)) then
        return e
      end
    end
    return nil
  end

  local function cellVerdict(world, p, cx, cy, dir)
    local map = world.map
    if not map:inBounds(cx, cy) then return "bounds" end
    local walkable
    local shore = false
    if surfing(world) then
      -- .CheckSurfPerms: water, or dry land to step out onto
      local okS, kind = pcall(surfableAt, map, cx, cy)
      walkable = okS and kind ~= nil
      shore = okS and kind == "land"
    else
      walkable = map:isWalkable(cx, cy)
    end
    local permitted = true
    if walkable and dir and Permissions and type(Permissions.stepPermitted) == "function" then
      lookWorld, lookMap = world, map
      local ok, allowed = pcall(Permissions.stepPermitted, lookAcross, p.cellX, p.cellY, dir)
      if not ok then V.warnOnce("gen2.step_permitted", allowed) end
      permitted = (not ok) or allowed ~= false
    end
    if not (walkable and permitted) then return "tile" end
    if forcedAt(world, cx, cy) then return "forced" end
    -- NPCs and entities block as a wall; the body is not a sprite
    if personAt(world, p, cx, cy, true) then return "entity" end
    -- (1.5.0) dry land seen from the water: the shore. The free body no
    -- longer glides over it half on the water; it stops where the Pokemon
    -- you surf on touches land, lines up with the tile and takes the game's
    -- own one-tile step onto it (as Gen 3's dismount does)
    if shore then return "shore" end
    return nil
  end

  -- the movement.collision chain sees the boolean; a wrapper that flips it
  -- rewrites ctx.reason to say why -- the same shape Gen2's own Player:tryMove
  -- builds for a grid step (src/world/gen2/Player.lua), built here for one
  -- cell of the free walk's own sliding check. A mod that hooks that chain (a
  -- walk-through-walls cheat, a rule that adds a block) governs the free walk
  -- the same way it already governs the grid walk.
  local function passthrough(allowed) return allowed end

  local function blockedCell(world, p, cx, cy)
    if cx == p.cellX and cy == p.cellY then return nil end
    -- (1.6.3) never into a door or a cave from behind it (lib/flight)
    if V.flight and V.flight.behindEntrance(p.cellX, p.cellY, cx, cy) then return "tile" end
    local dx, dy = cx - p.cellX, cy - p.cellY
    local dir = (dx == 1 and "right") or (dx == -1 and "left")
      or (dy == 1 and "down") or (dy == -1 and "up") or nil
    local why = cellVerdict(world, p, cx, cy, dir)
    if not (Runtime and type(Runtime.wantsHook) == "function"
       and Runtime.wantsHook("movement.collision") and type(Runtime.call) == "function") then
      return why
    end
    local ctx = { map = world.map, mover = p, dir = dir,
                  fromX = p.cellX, fromY = p.cellY, toX = cx, toY = cy,
                  reason = why }
    local ok, allowed = pcall(Runtime.call, "movement.collision", passthrough, why == nil, ctx)
    if not ok then return why end
    if allowed then return nil end
    return ctx.reason or why
  end

  -- for the free follower stepping round to the player's back (lib/trail):
  -- the way the player faces, and whether a cell is open by the engine's
  -- own rules alone (no movement.collision hook is asked: a look must never
  -- bump a mod's wild Pokemon into a battle)
  V.playerFacing = function()
    local p = liveWorld and liveWorld.player
    return p and p.facing
  end
  V.cellOpen = function(cx, cy)
    local w = liveWorld
    local p = w and w.player
    if not (p and w.map) then return false end
    if cx == p.cellX and cy == p.cellY then return true end
    local dx, dy = cx - p.cellX, cy - p.cellY
    local dir = (dx == 1 and dy == 0 and "right") or (dx == -1 and dy == 0 and "left")
      or (dy == 1 and dx == 0 and "down") or (dy == -1 and dx == 0 and "up") or nil
    local okV, why = pcall(cellVerdict, w, p, cx, cy, dir)
    return okV and why == nil
  end

  -- start the engine's step (already begun) where the body stood along it,
  -- and draw it there this frame
  local function startAt(p, along)
    if not (p.moving and along and along > 0) then return end
    local frames = p.stepFrames or WALK_FRAMES
    local dx = (p.targetX or p.cellX) - p.cellX
    local dy = (p.targetY or p.cellY) - p.cellY
    local span = math.max(math.abs(dx), math.abs(dy), 1)
    p.progress = math.max(0, math.min(frames - 1, math.floor(along * frames / (16 * span))))
    local adv = math.floor(p.progress * 16 * span / frames)
    p.px = p.cellX * 16 + (dx / span) * adv
    p.py = p.cellY * 16 + (dy / span) * adv
  end

  local function sideways(dir) return dir == "left" or dir == "right" end

  -- The seam: the engine crosses a map edge by loading the next map and
  -- parking the player one cell before the landing cell, mid-step, on the
  -- grid line. The body's sideways offset rides that step and the body is
  -- rebuilt at the same offset when it lands, so leaving a town for a route
  -- never snaps the player onto a gridline.
  local function applySeam(world)
    local s = world._frSeam
    local p = world.player
    if not (s and p) then return end
    if p.moving then
      if p.targetX ~= s.tx or p.targetY ~= s.ty then world._frSeam = nil; return end
      local whole = math.floor(s.perp + 0.5)
      if sideways(s.dir) then p.py = p.cellY * 16 + whole
      else p.px = p.cellX * 16 + whole end
      world._frTrueX, world._frTrueY = nil, nil
      return
    end
    world._frSeam = nil
    if p.cellX ~= s.tx or p.cellY ~= s.ty then return end
    local x, z = p.cellX * 16 + 8, p.cellY * 16 + 8
    if sideways(s.dir) then z = z + s.perp else x = x + s.perp end
    world._frX, world._frZ = x, z
    world._frMap = world.map and world.map.id
    local rx, ry = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    p.px, p.py = rx, ry
    world._frPx, world._frPy = rx, ry
    world._frTrueX, world._frTrueY = x - 8, z - 8
  end

  local function pause(world)
    world._frPause = PAUSE_FRAMES
    world._frMoved = false
    if world.player then world.player._frMoved = false end
  end

  -- how far a heading may lean along the shore and still step onto it
  local SHORE_LEAN = 0.8

  local PUSH_DELTA = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

  -- a firm push into a ledge, a map edge or a boulder: hand it to the engine's
  -- own handler once; true means the engine took it
  local function pushSpecial(world, p, dir, why, along, perp)
    if not dir then return false end
    -- on a roof or a rock (lib/flight): its edge is a wall, nothing more
    if V.flight and V.flight.perched() then return false end
    if why == "bounds" and callOr(world, "tryConnection", false, dir) then
      if p.moving and p.targetX then
        startAt(p, along)
        world._frSeam = { dir = dir, perp = perp or 0, tx = p.targetX, ty = p.targetY }
        applySeam(world)
      end
      return true
    end
    if why == "forced" or why == "shore" then
      -- the engine's own step onto the forced tile; its ice / current logic
      -- carries the player from there. (1.5.0) Off the water, the same step
      -- puts the player on the land tile ahead (GetOutOfWater, the map's
      -- music and the tile's events all run as the cart's step runs them)
      p.facing = dir
      p.turnArmed = false
      local result = callOr(world, "movePlayer", nil, dir)
      if result == "moved" and p.moving then
        startAt(p, along)
        return true
      end
      return false
    end
    if why == "tile" and callOr(world, "tryLedgeJump", false, dir) then
      return true
    end
    if why == "entity" and type(world.tryPushBoulder) == "function" then
      local d = PUSH_DELTA[dir]
      if d and callOr(world, "tryPushBoulder", false, dir,
          p.cellX + d[1], p.cellY + d[2]) then
        return true
      end
    end
    return false
  end

  -- surfing onto dry land ends the surf, the way the cart's .ExitWater does
  -- (GetOutOfWater, then PlayMapMusic swaps the surf theme back)
  local function exitWaterOnto(world, cx, cy)
    if not (surfing(world) and Permissions and type(Permissions.surfable) == "function") then
      return
    end
    local ok, kind = pcall(surfableAt, world.map, cx, cy)
    if not (ok and kind == "land") then return end
    if type(world.applyPlayerState) == "function" and FieldMoves then
      V.try("gen2.exit_water", world.applyPlayerState, world, FieldMoves.PLAYER_NORMAL)
    end
    local data = world.game and world.game.data
    if data and data.audio and data.audio.runtime then
      V.try("gen2.exit_water_music", function()
        local Music = require("src.core.Music")
        Music.playMap(data, world.map.id, nil, surfing(world), nil,
          type(world.mapMusicSong) == "function" and world:mapMusicSong(world.map.id) or nil)
      end)
    end
  end

  local function crossCell(world, p, cx, cy)
    exitWaterOnto(world, cx, cy)
    p.cellX, p.cellY = cx, cy
    local held = world.heldDir
    world.heldDir = p.facing
    local taken = landingEvents(world, p)
    world.heldDir = held
    return taken
  end

  -- the slide's cell verdict, pointed at this frame's world and player by
  -- tick (the slide calls it synchronously): one function for the session
  local bWorld, bPlayer = nil, nil
  local function blocked(cx, cy) return blockedCell(bWorld, bPlayer, cx, cy) end

  -- one free frame of motion
  local function tick(world, hx, hy)
    local p = world.player
    adopt(world)
    ensureWalkPhase(p)

    p.facing = C.quantise(hx, hy, p.facing, C.TIE)
    -- TRUE PACE: on foot, the walk or run factor for the engine's own step
    -- length (lib/core); the bicycle and surf never slow
    local biking = FieldMoves and type(FieldMoves.isBiking) == "function"
      and FieldMoves.isBiking(world.playerState) or false
    local frames = framesPerCell(world)
    local foot = C.footFactor(V.option("truePace", false) == true,
      not biking and not surfing(world), frames)
    -- RIDE (1.2.1): on the follower's back, 5.3 tiles a second, whatever the run
    if V.ridePace then foot = V.ridePace(frames, foot) end
    if surfing(world) then foot = C.surfPace(V.option("truePace", false) == true) / C.pace(frames) end
    local pace = C.pace(frames) * foot
    V.followPace, V.followNative = pace, C.pace(frames)
    local dx, dz = hx * pace, hy * pace
    local ox, oz = world._frX, world._frZ

    bWorld, bPlayer = world, p
    local nx, hitX = C.slideX(ox, oz, dx, RADIUS, blocked)
    local nz, hitZ = C.slideZ(nx, oz, dz, RADIUS, blocked)
    if foot ~= 1 then nx, nz = C.tidy(nx), C.tidy(nz) end
    world._frX, world._frZ = nx, nz

    local mx, mz = nx - ox, nz - oz
    local moved = math.sqrt(mx * mx + mz * mz)
    p._frMoved = moved > 1e-6
    world._frMoved = p._frMoved
    if p._frMoved then
      -- the leg clock and the foot flip share one rate: slower on a diagonal
      -- (see core C.animRate), so the foot still changes once per leg cycle
      local rate = C.animRate(hx, hy)
      -- the leg clock ticks per frame, so TRUE PACE slows it with the body;
      -- the foot flip below already runs on distance, which slowed by itself
      world._frAnimAcc = (world._frAnimAcc or 0) + rate * foot
      if foot ~= 1 then world._frAnimAcc = C.tidy(world._frAnimAcc) end
      if world._frAnimAcc >= 1 then
        world._frAnimAcc = world._frAnimAcc - 1
        p.animClock = (p.animClock or 0) + 1
      end
      world._frDist = (world._frDist or 0) + moved * rate
      while world._frDist >= 16 do
        world._frDist = world._frDist - 16
        p.stepFlip = not p.stepFlip
      end
    end

    -- whole pixels to the engine (crisp tiles); the cell is the one under the
    -- body's centre
    local rx = math.floor(nx - 8 + 0.5)
    local ry = math.floor(nz - 8 + 0.5)
    p.px, p.py = rx, ry
    world._frPx, world._frPy = rx, ry
    -- the exact position the whole-pixel write dropped the fraction of; only
    -- World:draw sees it (see the draw seam below)
    world._frTrueX, world._frTrueY = nx - 8, nz - 8
    -- frames until the body enters its next cell, for the follower's step
    C.setFollowHint(followHint, nx, nz, nx - ox, nz - oz)

    local cx, cy = math.floor(nx / 16), math.floor(nz / 16)
    if cx ~= p.cellX or cy ~= p.cellY then
      if crossCell(world, p, cx, cy) then
        world._frX = nil          -- the engine took over; re-adopt next frame
        return
      end
    end

    -- a firm push: the body made no real progress into a wall
    local why, dir
    if hitX and (not hitZ or math.abs(dx) >= math.abs(dz)) then
      why, dir = hitX, dx > 0 and "right" or "left"
    elseif hitZ then
      why, dir = hitZ, dz > 0 and "down" or "up"
    end
    if why then
      local sx = (dir == "right" and 1) or (dir == "left" and -1) or 0
      local sy = (dir == "down" and 1) or (dir == "up" and -1) or 0
      local ccx, ccz = p.cellX * 16 + 8, p.cellY * 16 + 8
      if why == "forced" or why == "shore" then
        -- along the edge slides; a push (nearly) straight in lines the body
        -- up with the cell (a glide), then hands the step to the engine.
        -- (1.5.0) the shore takes any push that leans into the land
        local side = math.abs(sx ~= 0 and hy or hx)
        local sideHit
        if sx ~= 0 then sideHit = hitZ else sideHit = hitX end
        if side > (why == "shore" and SHORE_LEAN or 0.38) and not sideHit then return end
        local off = (sx ~= 0) and (ccz - world._frZ) or (ccx - world._frX)
        local step = math.min(math.abs(off), pace)
        if sx ~= 0 then world._frZ = world._frZ + (off > 0 and step or -step)
        else world._frX = world._frX + (off > 0 and step or -step) end
        local gx, gz = world._frX, world._frZ
        p.px, p.py = math.floor(gx - 8 + 0.5), math.floor(gz - 8 + 0.5)
        world._frPx, world._frPy = p.px, p.py
        world._frTrueX, world._frTrueY = gx - 8, gz - 8
        if math.abs(off) - step > 0.05 then return end
        if sx ~= 0 then world._frZ = ccz else world._frX = ccx end
      end
      p.facing = dir
      local along = (sx ~= 0) and (world._frX - ccx) * sx or (world._frZ - ccz) * sy
      local perp = (sx ~= 0) and (world._frZ - ccz) or (world._frX - ccx)
      if (moved < pace * 0.5 or why == "forced" or why == "shore")
         and pushSpecial(world, p, dir, why, along, perp) then
        if why == "bounds" or why == "forced" or why == "shore" then
          world._frX = nil          -- the engine's step now; re-adopt after it
          world._frMoved, p._frMoved = false, false
        else
          pause(world)
        end
      end
    end
  end

  -- The engine's cardinal for a frame that is not free (paused or deferred to
  -- an engine special), so the stick still steers the native step.
  local function nativeFallbackDir(world)
    local h = world._frHeading
    if not h or (world._frPause or 0) > 0 then return nil end
    return C.cardinal(h[1], h[2])
  end

  -- ---- FLIGHT (lib/flight): the Gen 2 adapter ------------------------------
  --
  -- The flight body is the free body (_frX/_frZ and the exact position the
  -- smooth draw centres on). Map edges are crossed WITHOUT a step: the
  -- connected map is loaded and the player parked on the very spot they were
  -- (World:tryConnection's own placement), so no step lands anywhere -- no
  -- warp, coord script, step count, wild roll or follower-mod touch battle.
  local F = V.flight
  local MapG = optional("src.world.gen2.Map")
  local DIR_CONN = { up = "north", down = "south", left = "west", right = "east" }

  -- the live world: the one last stepped, else the flight's game's own
  local function worldNow()
    if liveWorld then return liveWorld end
    local S = F and F.state
    return S and S.game and S.game.world or nil
  end

  local Arm = {}
  Arm.center = function()
    local w = worldNow()
    local p = w and w.player
    if not (p and tonumber(p.px)) then return nil end
    if w._frTrueX and not p.moving and p.px == w._frPx and p.py == w._frPy then
      return w._frTrueX + 8, w._frTrueY + 8
    end
    return p.px + 8, p.py + 8
  end
  Arm.cell = function()
    local p = worldNow() and worldNow().player
    if not p then return nil end
    return p.cellX, p.cellY
  end
  Arm.facing = function()
    local p = worldNow() and worldNow().player
    return p and p.facing
  end
  -- (1.3.4) a ledge hop's lift, as Player:draw applies it
  Arm.hop = function()
    local p = worldNow() and worldNow().player
    return p and p.jumping and p.spriteYOffset or 0
  end
  -- (1.3.4) a line in the water: its heading, the cell fished, the bite
  Arm.cast = function()
    local w = worldNow()
    local p = w and w.player
    if not (p and p.fishing) then return nil end
    local st = w.fishing or p.fishingState
    local b = st and st.bobber
    local d = CAST_STEP[p.facing] or CAST_STEP.down
    return { facing = p.facing, bite = st ~= nil and st.phase == "bite",
      cx = b and b.cellX or (p.cellX + d[1]), cy = b and b.cellY or (p.cellY + d[2]) }
  end
  Arm.mapKey = function() return worldNow() and worldNow().map and worldNow().map.id end
  -- (lib/places) the map's environment: TOWN, ROUTE, INDOOR, CAVE, GATE, DUNGEON
  Arm.mapClass = function()
    local w = worldNow()
    return w and w.map and w.map.def and w.map.def.environment or nil
  end
  Arm.inBounds = function(cx, cy)
    local w = worldNow()
    return w ~= nil and w.map ~= nil and w.map:inBounds(cx, cy) == true
  end
  -- walkable land (not water, not a wall), not ice / a current / a
  -- whirlpool, and nobody standing there
  -- A tile ruled by its own collision byte alone (Permissions: walkable
  -- land, not water, a warp, a waterfall, ice, a current or a whirlpool),
  -- never by a list of places, so a mod's new map lands the same way.
  -- Plus nobody standing there.
  local LAND_REFUSE = { "isWater", "isWaterfall" }
  -- (1.3.4) a warp-class collision byte with no warp on the cell goes
  -- nowhere: Johto's bridge decks (Route 32's and more) are COLL_LADDER with
  -- nothing to climb. A real warp, or a door that walks you down, is refused
  local function warps(w, cx, cy, coll)
    local okW, warp = pcall(Permissions.isWarpCollision, coll)
    if not (okW and warp) then return false end
    if type(Permissions.doorForcedDirection) == "function" and Permissions.doorForcedDirection(coll) then
      return true
    end
    if type(w.map.warpAt) ~= "function" then return true end
    local okA, at = pcall(w.map.warpAt, w.map, cx, cy)
    return not okA or at ~= nil
  end
  Arm.landable = function(cx, cy)
    local w = worldNow()
    local p = w and w.player
    if not (p and w.map) then return false end
    if not w.map:isWalkable(cx, cy) then return false end
    -- (1.6.1: under a building's roof in Papermon's 3D, it's the roof you see)
    if V.depth and F and F.airborne() and V.depth.covered(cx, cy) then return false end
    if Permissions then
      local okC, coll = pcall(w.map.cellCollision, w.map, cx, cy)
      if not okC or coll == nil then return false end
      if warps(w, cx, cy, coll) then return false end
      for i = 1, #LAND_REFUSE do
        local f = Permissions[LAND_REFUSE[i]]
        if type(f) == "function" then
          local okT, yes = pcall(f, coll)
          if okT and yes then return false end
        end
      end
    end
    if forcedAt(w, cx, cy) then return false end
    if personAt(w, p, cx, cy, false) then return false end
    return true
  end
  Arm.isPlayer = function(m)
    local w = worldNow()
    return w ~= nil and m ~= nil and m == w.player
  end
  -- A perch (lib/flight), read from the tile data alone: "rock" is a cell
  -- whose collision byte is COLL_BUOY ($27) -- the four small rocks drawn in
  -- one cell out in the water (Route 41, the Whirl Islands, Olivine's
  -- port); "roof" is a cell that cannot be walked on whose four 8x8 tiles
  -- all carry the ROOF palette (the tileset's per-tile palette data, the
  -- one the game paints roofs by).
  local COLL_BUOY = 0x27
  local TileAttrs = optional("src.world.gen2.TileAttrs")
  -- ---- roofs (lib/flight perches) --------------------------------------
  --
  -- A building seen from above is its wall -- door, windows, signs -- with
  -- its roof over it (roofsOf below). Trees, water, fences on the grass
  -- (GREEN / WATER palette tiles), warps and ledges are never part of a
  -- building. Read from each map's own tiles, once per map, so a mod's new
  -- maps work alike.
  local PAL_GREEN, PAL_WATER = 3, 4    -- (1-based palette slots, as TileAttrs keeps them)
  -- (doors, and the warp carpets in a gatehouse's sides: a route's gate has no door)
  local COLL_DOORS = { [0x71] = true, [0x75] = true, [0x79] = true, [0x7d] = true }
  local COLL_ENTRY = { [0x70] = true, [0x71] = true, [0x75] = true, [0x76] = true, [0x78] = true,
                       [0x79] = true, [0x7d] = true, [0x7e] = true }
  -- warp carpets leading down (0x70) and up (0x78): the way the gate's
  -- roof lies from them
  local GATE_CARPET = { [0x70] = { 1 }, [0x78] = { -1 } }
  local roofCache = setmetatable({}, { __mode = "k" })
  local function cellPalettes(map, cx, cy, out)
    for j = 0, 1 do
      for i = 0, 1 do
        local t = map:tileAt(cx * 2 + i, cy * 2 + j)
        if t == nil then return nil end
        out[j * 2 + i + 1] = TileAttrs.paletteSlot(map.tileset, t)
      end
    end
    return out
  end
  -- Roofs, read from the art: a building is its wall with its roof over it.
  -- The wall's tiles are learned at the doors (the cells either side of
  -- each door on its row, and on along that row while they share a tile);
  -- then up every column, a cell over a wall that isn't wall is roof, and
  -- the roof goes on up while it keeps sharing a tile with the cell under
  -- it. So a roof of any colour counts (the Ilex Forest gate's is brown,
  -- Kanto's grey or red), a building without a door too (its walls are
  -- the same tiles), and walls, windows, signs, fences, rocks and the next
  -- building's wall above never do: a fence or rock has no wall under it,
  -- and a cell of more than one palette (a window, a sign, an edge) breaks
  -- a roof. Any non-wall cell wholly in the ROOF palette counts as well.
  -- Worked out once per map and cached.
  local function roofsOf(w, map)
    local hit = roofCache[map]
    if hit then return hit end
    local roofs = {}
    roofCache[map] = roofs
    if not (TileAttrs and type(TileAttrs.paletteSlot) == "function" and map.tileset) then return roofs end
    local def = type(map.def) == "table" and map.def or {}
    local W = tonumber(map.widthCells) or ((tonumber(def.width) or 0) * 2)
    local H = tonumber(map.heightCells) or ((tonumber(def.height) or 0) * 2)
    roofs.W = W
    local data = w.game and w.game.data
    local roofSlot = (data and tonumber(data.roofSlot)) or 7
    local pals = {}
    -- per cell: false (not part of a building: walkable, water, a warp or
    -- door, a ledge, a buoy, grass or water colours) or { tiles, mixed, roofPal }
    local cache = {}
    local function doorAt(cx, cy)
      if cx < 0 or cy < 0 or cx >= W or cy >= H then return false end
      return COLL_ENTRY[map:cellCollision(cx, cy)] == true
    end
    local function bld(cx, cy)
      if cx < 0 or cy < 0 or cx >= W or cy >= H then return false end
      local key = cy * W + cx
      local k = cache[key]
      if k ~= nil then return k end
      k = false
      local coll = map:cellCollision(cx, cy)
      if not map:isWalkable(cx, cy) and coll ~= nil and coll ~= COLL_BUOY and not COLL_ENTRY[coll] then
        local refuse = false
        if Permissions then
          for _, name in ipairs({ "isWater", "isWarpCollision", "isWaterfall", "isLedge", "isWhirlpool" }) do
            local f = Permissions[name]
            if type(f) == "function" then
              local okT, yes = pcall(f, coll)
              if okT and yes then refuse = true break end
            end
          end
        end
        if not refuse and cellPalettes(map, cx, cy, pals) then
          local a, same, roof, green = pals[1], true, true, false
          for n = 1, 4 do
            local sl = pals[n]
            if sl ~= a then same = false end
            if sl ~= roofSlot then roof = false end
            if sl == PAL_GREEN or sl == PAL_WATER then green = true end
          end
          if not green then
            local t = {}
            for j = 0, 1 do
              for i = 0, 1 do t[j * 2 + i + 1] = map:tileAt(cx * 2 + i, cy * 2 + j) end
            end
            k = { t = t, mixed = not same, roofPal = roof }
          end
        end
      end
      cache[key] = k
      return k
    end
    local function shares(c, set)
      for n = 1, 4 do
        local t = c.t[n]
        if t ~= nil and set[t] then return true end
      end
      return false
    end
    local function setOf(c)
      local set = {}
      for n = 1, 4 do
        local t = c.t[n]
        if t ~= nil then set[t] = true end
      end
      return set
    end
    local function addAll(c, set)
      for n = 1, 4 do
        local t = c.t[n]
        if t ~= nil then set[t] = true end
      end
    end
    -- the wall tiles, from the doors (a map with none -- a route with a
    -- gatehouse -- from its warp carpets)
    local wallT = {}
    local learnAt = COLL_DOORS
    do
      local any = false
      for cy = 0, H - 1 do
        for cx = 0, W - 1 do
          if COLL_DOORS[map:cellCollision(cx, cy)] then any = true break end
        end
        if any then break end
      end
      if not any then learnAt = COLL_ENTRY end
    end
    for cy = 0, H - 1 do
      for cx = 0, W - 1 do
        if learnAt[map:cellCollision(cx, cy)] then
          local set, any = {}, false
          for st = -1, 1, 2 do
            local c = bld(cx + st, cy)
            if c then addAll(c, set); any = true end
          end
          if any then
            for st = -1, 1, 2 do
              local x = cx + st
              local c = bld(x, cy)
              while c and shares(c, set) do
                addAll(c, set)
                x = x + st
                c = bld(x, cy)
              end
            end
            for t in pairs(set) do wallT[t] = true end
          end
        end
      end
    end
    local function hasW(x, y)
      local c = bld(x, y)
      return c and shares(c, wallT) or false
    end
    local function mixed(x, y)
      local c = bld(x, y)
      return c and c.mixed or false
    end
    -- "w": wall (a wall tile, a door, or a sign / window set into a wall:
    -- a run of 4 at most with wall at both ends and the facade under it);
    -- "m": more than one palette (a window, a sign, an edge); nil: neither
    local function side(x, y, st)
      for k = 1, 4 do
        local xx = x + st * k
        if hasW(xx, y) then return k end
        if not mixed(xx, y) then
          if not bld(xx, y) then return nil end
        end
      end
      return nil
    end
    local function wallKind(x, y)
      if doorAt(x, y) or hasW(x, y) then return "w" end
      if not bld(x, y) then return nil end
      -- (set into a wall: the facade goes on under it too)
      local l, r = side(x, y, -1), side(x, y, 1)
      if l and r and l + r - 1 <= 4 and (doorAt(x, y + 1) or hasW(x, y + 1)) then return "w" end
      if mixed(x, y) then return "m" end
      return nil
    end
    -- a roof is a few rows deep: a run up a column longer than 4 is a
    -- tower's or a pillar's face
    local run = {}
    local function flush()
      if #run <= 4 then
        for i = 1, #run do roofs[run[i]] = true end
      end
      for i = #run, 1, -1 do run[i] = nil end
    end
    for x = 0, W - 1 do
      local state, prev = nil, nil
      for y = H - 1, 0, -1 do
        if state ~= "roof" and #run > 0 then flush() end
        if doorAt(x, y) then
          state = "wall"
        else
          local c = bld(x, y)
          if not c then
            state = nil
          else
            local k = wallKind(x, y)
            if k == "w" then
              state = "wall"
            elseif k == "m" then
              -- (a window or an edge: part of a building only over a wall)
              if state ~= "wall" and state ~= "roof" then state = nil else state = "wall" end
            elseif state == "wall" or (state == "roof" and prev and shares(c, prev)) then
              run[#run + 1] = y * W + x
              state = "roof"
              prev = {}
              addAll(c, prev)
            else
              state = nil
            end
          end
        end
      end
      flush()
    end
    -- a ledge of eave beside the building's own wall (a tower's tier, a
    -- balcony): a run along its row of 2 at most with a wall beside it is
    -- no roof, so nobody steps down off a roof onto it
    local ledges = {}
    for key in pairs(roofs) do
      if key ~= "W" then
        local x, y = key % W, math.floor(key / W)
        if not roofs[y * W + x - 1] or x == 0 then
          local x1 = x
          while x1 + 1 < W and roofs[y * W + x1 + 1] do x1 = x1 + 1 end
          if x1 - x + 1 <= 2 and (wallKind(x - 1, y) == "w" or wallKind(x1 + 1, y) == "w") then
            for xx = x, x1 do ledges[#ledges + 1] = y * W + xx end
          end
        end
      end
    end
    for i = 1, #ledges do roofs[ledges[i]] = nil end
    -- terrain running on past a building (rocks or a cliff over its wall):
    -- a roof cell sharing a tile with a plain, non-roof cell beside it isn't one
    local changed = true
    while changed do
      changed = false
      for key in pairs(roofs) do
        if key ~= "W" then
          local x, y = key % W, math.floor(key / W)
          local c = bld(x, y)
          for _, xx in ipairs({ x - 1, x + 1 }) do
            local n = bld(xx, y)
            if n and not roofs[y * W + xx] and wallKind(xx, y) == nil and shares(c, setOf(n)) then
              roofs[key] = nil
              changed = true
              break
            end
          end
        end
      end
    end
    -- (1.4.0) a gatehouse cut by the map's edge: a route's gate stands on
    -- the seam between two maps, its front wall on one and its roof on the
    -- other (Route 29's gate to Route 46: the roof is Route 46's bottom
    -- rows, under the gate's warp carpets). Building cells running from a
    -- warp carpet straight to the map's edge, at most 4 deep and no wall
    -- among them, are that roof, with the cells beside them in their rows
    -- drawn with the same tiles (never past a wall).
    for cy = 0, H - 1 do
      for cx = 0, W - 1 do
        -- (a carpet leading down or up through the gate: a left or right
        -- one has the gate beside it, its roof found as any other)
        local dirs = GATE_CARPET[map:cellCollision(cx, cy)]
        if dirs then
          for _, d in ipairs(dirs) do
            local k, cells = 1, {}
            while k <= 4 and cy + k * d >= 0 and cy + k * d < H and bld(cx, cy + k * d)
                and wallKind(cx, cy + k * d) ~= "w" do
              cells[#cells + 1] = cy + k * d
              k = k + 1
            end
            local y = cy + k * d
            if #cells > 0 and (y < 0 or y >= H) then
              local set = {}
              for _, yy in ipairs(cells) do addAll(bld(cx, yy), set) end
              for _, yy in ipairs(cells) do
                roofs[yy * W + cx] = true
                for _, st in ipairs({ -1, 1 }) do
                  local xx = cx + st
                  local c = bld(xx, yy)
                  while c and not doorAt(xx, yy) and wallKind(xx, yy) ~= "w" and shares(c, set) do
                    roofs[yy * W + xx] = true
                    xx = xx + st
                    c = bld(xx, yy)
                  end
                end
              end
            end
          end
        end
      end
    end
    -- the ROOF palette, off any wall
    for cy = 0, H - 1 do
      for cx = 0, W - 1 do
        local c = bld(cx, cy)
        if c and c.roofPal and wallKind(cx, cy) == nil then roofs[cy * W + cx] = true end
      end
    end
    return roofs
  end
  -- The round boulders of the Johto tileset (Route 42's, Route 27's,
  -- Blackthorn's, in the water or on land): one block drawn as one rock, its
  -- rim of pebbles round all four cells -- wide and round enough to stand on.
  -- Found by the block's 16 tiles; the rocky corners of a cliff, drawn with
  -- the same pebbles, never make the whole pattern, and the pointed rocks of
  -- a mountain are no perch.
  local BOULDER = {
    0x2b, 0x2c, 0x2c, 0x2d, 0x3b, 0x3c, 0x3c, 0x3d,
    0x3b, 0x3c, 0x3c, 0x3d, 0x4b, 0x4c, 0x4c, 0x4d,
  }
  local boulderCache = setmetatable({}, { __mode = "k" })
  local function boulderAt(map, cx, cy)
    local hit = boulderCache[map]
    if not hit then hit = {}; boulderCache[map] = hit end
    local bx, by = cx - cx % 2, cy - cy % 2
    local key = by * 4096 + bx
    local v = hit[key]
    if v == nil then
      v = type(map.tileAt) == "function"
      if v then
        for i = 0, 15 do
          local tx, ty = bx * 2 + i % 4, by * 2 + math.floor(i / 4)
          if map:tileAt(tx, ty) ~= BOULDER[i + 1] then v = false break end
        end
      end
      if v then
        for j = 0, 1 do
          for i = 0, 1 do
            if not map:inBounds(bx + i, by + j) or map:isWalkable(bx + i, by + j) then v = false end
          end
        end
      end
      hit[key] = v
    end
    return v
  end
  -- The top of a tall radio tower (1.2.0): Goldenrod's Radio Tower, its
  -- tall left section -- the two cells of its antenna row, over a shaft of
  -- windows at least five cells deep. Its shorter right section (three
  -- cells of shaft) and the shaft's face never count. Read from the tiles
  -- alone (the same in Gold, Silver and Crystal), so the tower is a perch
  -- wherever a map draws one.
  local TOWER_TOP = { ["2e565030"] = true, ["42433353"] = true }
  local TOWER_SHAFT = { ["50215026"] = true, ["1d532653"] = true }
  local TOWER_DEPTH = 5
  local function cellTiles(map, cx, cy)
    local a, b = map:tileAt(cx * 2, cy * 2), map:tileAt(cx * 2 + 1, cy * 2)
    local c, d = map:tileAt(cx * 2, cy * 2 + 1), map:tileAt(cx * 2 + 1, cy * 2 + 1)
    if not (a and b and c and d) then return nil end
    return string.format("%02x%02x%02x%02x", a, b, c, d)
  end
  local towerCache = setmetatable({}, { __mode = "k" })
  local function towerTop(map, cx, cy)
    if type(map.tileAt) ~= "function" then return false end
    local hit = towerCache[map]
    if not hit then hit = {}; towerCache[map] = hit end
    local key = cy * 4096 + cx
    local v = hit[key]
    if v == nil then
      v = TOWER_TOP[cellTiles(map, cx, cy) or ""] == true
      if v then
        for d = 1, TOWER_DEPTH do
          if not (map:inBounds(cx, cy + d) and TOWER_SHAFT[cellTiles(map, cx, cy + d) or ""]) then
            v = false
            break
          end
        end
      end
      hit[key] = v
    end
    return v
  end
  Arm.towerTop = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    return map ~= nil and map:inBounds(cx, cy) and towerTop(map, cx, cy) or false
  end
  -- perched: the tower's top is a roof of its own -- never a step onto the
  -- building beside it, nor from that building's roof onto the tower
  Arm.perchStep = function(fx, fy, tx, ty)
    -- (1.6.1) in Papermon's 3D: from roof to roof where they are as high
    local D = V.depth
    if D and D.on() and F and F.state.perch and F.state.perch.kind == "roof" then
      return D.stepAllowed(fx, fy, tx, ty)
    end
    return Arm.flatStep(fx, fy, tx, ty)
  end
  Arm.flatStep = function(fx, fy, tx, ty)
    local w = worldNow()
    local map = w and w.map
    if not (map and fx and tx) then return true end
    if not (map:inBounds(fx, fy) and map:inBounds(tx, ty)) then return true end
    return towerTop(map, fx, fy) == towerTop(map, tx, ty)
  end
  -- (1.6.1) in Papermon's 3D field: what stands there (lib/depth)
  Arm.perchKind = function(cx, cy)
    local kind = Arm.flatPerch(cx, cy)
    local D = V.depth
    if D and (kind or Arm.solidCell(cx, cy) or D.covered(cx, cy)) then return D.kindAt(cx, cy, kind) end
    return kind
  end
  -- a way in: a door, or the warp carpet at a gatehouse's side
  Arm.doorCell = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    return map ~= nil and map:inBounds(cx, cy) and COLL_DOORS[map:cellCollision(cx, cy)] == true
  end
  -- (1.6.3) between two cells side by side, both open: does the game let you
  -- step across? (the walls its tiles have on one side: a cliff's rim)
  Arm.stepOpen = function(fx, fy, dir)
    local w = worldNow()
    if not (w and w.map and Permissions and type(Permissions.stepPermitted) == "function") then return true end
    lookWorld, lookMap = w, w.map
    return Permissions.stepPermitted(lookAcross, fx, fy, dir) ~= false
  end
  -- (1.6.3) a way in that opens to the south, outdoors: a door or a cave's
  -- mouth (COLL_CAVE). (Indoors a lift's door is below you; warp carpets are
  -- walked onto along the road, from any side.)
  Arm.entrance = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    local env = map and map.def and map.def.environment
    if not (map and map:inBounds(cx, cy)) or env ~= "TOWN" and env ~= "ROUTE" then return false end
    local coll = map:cellCollision(cx, cy)
    return coll == 0x7b or COLL_DOORS[coll] == true
  end
  -- part of something that stands there: a wall, a roof, a door
  Arm.solidCell = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    if not (map and map:inBounds(cx, cy)) then return false end
    if Permissions and type(Permissions.isWater) == "function" and Permissions.isWater(map:cellCollision(cx, cy)) then
      return false
    end
    return not map:isWalkable(cx, cy) or Arm.doorCell(cx, cy)
  end
  -- ...and of a building: nothing drawn in the colours of trees or water
  local cellPals = {}
  Arm.buildingCell = function(cx, cy)
    if Arm.doorCell(cx, cy) then return true end
    local w = worldNow()
    local map = w and w.map
    if not map or map:cellCollision(cx, cy) == COLL_BUOY then return false end
    if not (TileAttrs and map.tileset and cellPalettes(map, cx, cy, cellPals)) then return true end
    for n = 1, 4 do
      if cellPals[n] == PAL_GREEN or cellPals[n] == PAL_WATER then return false end
    end
    return true
  end
  Arm.flatPerch = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    if not (map and map:inBounds(cx, cy)) then return nil end
    local coll = map:cellCollision(cx, cy)
    if coll == COLL_BUOY then return "rock" end
    if map:isWalkable(cx, cy) then return nil end
    if boulderAt(map, cx, cy) then return "rock" end
    -- (1.9.9) the shrine in Ilex Forest: one cell, in every version the same
    if map.id == "ILEX_FOREST" and cx == 8 and cy == 22 then return "roof" end
    if Permissions and type(Permissions.isWater) == "function" and Permissions.isWater(coll) then return nil end
    if towerTop(map, cx, cy) then return "roof" end
    -- (Goldenrod City's rails are ground to come down on, part of no building)
    local Open = V.openland
    if Open and Open.rail and Open.rail(map, cx, cy) then return nil end
    if Open then Open.railsOpen = true end
    local okR, roofs = pcall(roofsOf, w, map)
    if Open then Open.railsOpen = nil end
    if not okR then error(roofs, 0) end
    if roofs[cy * (roofs.W or 0) + cx] then return "roof" end
    return nil
  end
  Arm.busyStep = function()
    local p = worldNow() and worldNow().player
    return p ~= nil and p.moving == true
  end
  Arm.departing = function()
    local w = worldNow()
    return w ~= nil and w.flyAnim ~= nil
  end

  -- (1.9.9) the map over that edge, and the world as the story's look at it
  -- needs it (lib/story)
  Arm.maps = function() local w = worldNow() return w and w.maps end
  Arm.wild = function(map) return V.openland and V.openland.owner(map) or nil end
  Arm.ahead = function(dir)
    local w = worldNow()
    local conn = w and w.map and w.map:connection(DIR_CONN[dir])
    if not (conn and conn.mapId) then return nil end
    -- ...and the cell come to there
    local dest, p = w.maps and w.maps[conn.mapId], w.player
    if not (dest and p and MapG) then return conn.mapId end
    return conn.mapId, MapG.connectionLanding(dest, conn, dir, p.cellX, p.cellY)
  end
  -- aside: the player is up where nobody walks (a range that runs on into maps
  -- that aren't open), so that is no place to look from
  Arm.story = function(aside)
    local w = worldNow()
    local save = w and w.game and w.game.save
    if not (w and w.map and w.events and save and MapG and Permissions and FieldMoves) then return nil end
    local Clifftop = V.require("clifftop_gsc")
    return V.require("story").gen2({ wild = V.openland and V.openland.owner or nil, like = { [Clifftop.ID] = Clifftop.LIKE }, w = w, Map = MapG, Permissions = Permissions, FieldMoves = FieldMoves, save = save,
      can = function(move)
        return V.require("hm").badge(move, FieldMoves.hasBadge(save, FieldMoves.BADGE[move]))
          and FieldMoves.partyMoveUser(save.party or {}, move, { save = save, data = w.game.data }) ~= nil
      end,
      bicycle = (save.inventory and tonumber(save.inventory.BICYCLE) or 0) > 0, here = function()
        local p = w.player
        if w.map.id == Clifftop.ID then return Clifftop.GROUND.map, Clifftop.GROUND.x, Clifftop.GROUND.y, false end
        if aside then return nil end
        return w.map.id, p.cellX, p.cellY, FieldMoves.isSurfing(w.playerState) == true
      end })
  end
  Arm.cross = function(dir)
    local w = worldNow()
    local p = w and w.player
    if not (p and w.map and MapG and type(MapG.connectionLanding) == "function") then return false end
    local conn = w.map:connection(DIR_CONN[dir])
    if not (conn and conn.mapId) then return false end
    local dest = w.maps and w.maps[conn.mapId]
    if not dest then return false end
    local x, y = MapG.connectionLanding(dest, conn, dir, p.cellX, p.cellY)
    if not x then return false end
    w:setMap(conn.mapId, x, y, dir, { seamless = true })
    local d = (MapG.DELTA and MapG.DELTA[dir]) or { 0, 0 }
    p.cellX, p.cellY = x - d[1], y - d[2]
    p.px, p.py = p.cellX * 16, p.cellY * 16
    p.facing = dir
    p.moving, p.targetX, p.targetY, p.progress = false, nil, nil, 0
    p.bumpFrames = nil
    w._frX = nil
    w._frTrueX, w._frTrueY = nil, nil
    V.try("gen2.flight_catchup", function() require("src.core.FixedStep"):discardCatchup() end)
    return true
  end

  Arm.write = function(x, z, f)
    local w = worldNow()
    local p = w and w.player
    if not p then return end
    w._frX, w._frZ = x, z
    w._frMap = w.map and w.map.id
    p.px, p.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    w._frPx, w._frPy = p.px, p.py
    w._frTrueX, w._frTrueY = x - 8, z - 8
    if f then p.facing = f end
    p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
    p._frMoved, w._frMoved = false, false
    p.inGrass, p.grassShake = nil, nil
    p.bumpFrames = nil
  end

  -- takeoff: off the bicycle (the rider sits, not pedals), or off the
  -- Pokemon being surfed on: PLAYER_NORMAL and the map's own music, the
  -- way the game leaves either
  -- on foot (PLAYER_NORMAL, the normal sprite and palette) with the map's
  -- own music, as a dismount leaves them
  local function onFoot(w)
    w:applyPlayerState(FieldMoves.PLAYER_NORMAL)
    local data = w.game and w.game.data
    if data and data.audio and data.audio.runtime and w.map then
      V.try("gen2.flight_music", function()
        local Music = require("src.core.Music")
        Music.playMap(data, w.map.id, nil, false, nil,
          type(w.mapMusicSong) == "function" and w:mapMusicSong(w.map.id) or nil)
      end)
    end
  end
  -- in the air: never surfing (a seam landing over water, or anything else)
  -- Emerald Lens's family for this game (its SURF row: Mount.lensSurfKit)
  Arm.lensFamily = function() return "gb2" end
  Arm.keepDry = function()
    local w = worldNow()
    if not (w and FieldMoves and type(w.applyPlayerState) == "function") then return end
    -- (nor on the bicycle: Cycling Road puts you on it)
    if surfing(w) or (type(FieldMoves.isBiking) == "function" and FieldMoves.isBiking(w.playerState)) then onFoot(w) end
  end
  -- the map setup's CheckOnWater (Bike.mapSetupState) reads the cell under
  -- a seam landing: in the air that water is far below, so the state holds
  -- (no surf sprite, no surf music, not for a frame)
  do
    if type(Bike) == "table" and type(Bike.mapSetupState) == "function" and not Bike.freeRoamFlightHook then
      local innerSetup = Bike.mapSetupState
      Bike.mapSetupState = function(state, environment, alwaysOnBike, onWater, ...)
        if F and F.airborne and F.airborne() then return state end
        return innerSetup(state, environment, alwaysOnBike, onWater, ...)
      end
      Bike.freeRoamFlightHook = true
    end
    -- the hill rolls nobody away from a takeoff that's waiting for them, nor
    -- anybody in the air
    if type(Bike) == "table" and type(Bike.forcedDirection) == "function" and not Bike.freeRoamHillHook then
      local innerForced = Bike.forcedDirection
      Bike.forcedDirection = function(dir, downhill, ...)
        if downhill and F and (F.airborne() or F.quickWaiting()) then return dir end
        return innerForced(dir, downhill, ...)
      end
      Bike.freeRoamHillHook = true
    end
  end
  Arm.prepare = function()
    local w = worldNow()
    if not (w and FieldMoves) then return end
    adopt(w)
    local biking = type(FieldMoves.isBiking) == "function" and FieldMoves.isBiking(w.playerState)
    if (biking or surfing(w)) and type(w.applyPlayerState) == "function" then
      onFoot(w)
    end
  end
  Arm.restore = function() end
  -- up on the clifftop between Johto and Kanto (lib/clifftop_gsc), or out on the land between the
  -- routes (lib/openland_gsc): no map of the game's own
  Arm.stray = function()
    local w = worldNow()
    if not (w and w.map) then return false end
    return w.map.id == V.require("clifftop_gsc").ID or V.openland ~= nil and V.openland.is(w.map.id)
  end
  -- ...and a game saved there goes on there
  Arm.goStray = function(cx, cy, facing)
    local w = worldNow()
    local id = V.require("clifftop_gsc").ID
    if not (w and w.maps and w.maps[id] and type(w.setMap) == "function") then return false end
    return w:setMap(id, cx, cy, facing or "down", { seamless = true }) ~= false and w.map.id == id
  end
  -- Cycling Road (lib/road): Route 17's hill, and the part of Route 16 that
  -- leads down to it (the one other map whose own script asks for the bicycle)
  Arm.onRoad = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    if not (map and type(w.downhill) == "function") then return false end
    if w:downhill() then return true end
    if map.id ~= "ROUTE_16" then return false end
    local conn = map.def and map.def.connections and map.def.connections.south
    if not conn then return false end
    return V.require("road").reaches(cx, cy, 0, function(x, y)
      if not (map:inBounds(x, y) and map:isWalkable(x, y)) then return nil end
      local okC, coll = pcall(map.cellCollision, map, x, y)
      if okC and coll and Permissions and type(Permissions.isWater) == "function" and Permissions.isWater(coll) then return nil end
      return 0
    end, function(_, y) return y == map.heightCells - 1 end)
  end
  -- set down: on the road on the bicycle, as onto water on a Pokemon; anywhere
  -- else the ride down it is over, as after the game's own FLY
  local function roadAfter(cx, cy)
    local w = worldNow()
    if not (w and type(w.setEngineFlag) == "function" and type(w.engineFlagId) == "function") then return end
    local save = w.game and w.game.save
    local owned = (save and save.inventory and tonumber(save.inventory.BICYCLE) or 0) > 0
    local road = not (F and F.state.target and F.state.target.perch) and Arm.onRoad(cx, cy)
    w:setEngineFlag(w:engineFlagId("ENGINE_ALWAYS_ON_BIKE"), road and owned)
    if not (road and owned) then return end
    w:applyPlayerState(FieldMoves.PLAYER_BIKE)
    local data = w.game and w.game.data
    if data and data.audio and data.audio.runtime and Bike and Bike.MUSIC_BICYCLE then
      V.try("gen2.flight_music", function() require("src.core.Music").play(data, Bike.MUSIC_BICYCLE) end)
    end
  end
  Arm.land = function(cx, cy, f)
    local w = worldNow()
    local p = w and w.player
    if not p then return end
    p.cellX, p.cellY = cx, cy
    p.px, p.py = cx * 16, cy * 16
    p.moving, p.targetX, p.targetY = false, nil, nil
    if f then p.facing = f end
    w._frX, w._frZ = cx * 16 + 8, cy * 16 + 8
    w._frMap = w.map and w.map.id
    w._frPx, w._frPy = p.px, p.py
    w._frTrueX, w._frTrueY = nil, nil
    if type(w.grassAt) == "function" then
      p.inGrass = callOr(w, "grassAt", nil, cx, cy)
      p.grassShake = nil
    end
    p.turnArmed = true
    V.try("gen2.cycling_road", roadAfter, cx, cy)
  end

  -- open water to land on already surfing: a party mon that can surf --
  -- taught it, or let by a mod (FieldMoves.partyMoveUser asks the same
  -- fieldmove.eligibility chain the party menu's SURF row does)
  Arm.surfMon = function()
    local w = worldNow()
    if not (w and FieldMoves and type(FieldMoves.partyMoveUser) == "function") then return nil end
    local ctx = nil
    if type(w.fieldContext) == "function" then
      local okC, c = pcall(w.fieldContext, w)
      if okC then ctx = c end
    end
    local party = ctx and ctx.party
    if not party then
      local save = (w.game and w.game.save) or (ctx and ctx.save)
      party = save and save.party
    end
    if type(party) ~= "table" then return nil end
    -- the FOGBADGE first, as TrySurfOW asks it
    if type(FieldMoves.hasBadge) == "function" and FieldMoves.BADGE then
      local save = (ctx and ctx.save) or (w.game and w.game.save)
      local okH, has = pcall(FieldMoves.hasBadge, save, FieldMoves.BADGE.SURF)
      if not V.require("hm").badge("SURF", okH and has) then return nil end
    end
    local ok, mon = pcall(FieldMoves.partyMoveUser, party, "SURF", ctx)
    if ok and type(mon) == "table" then return mon end
    return nil
  end
  Arm.surfLandable = function(cx, cy)
    local w = worldNow()
    local p = w and w.player
    if not (p and w.map and Permissions and type(Permissions.surfable) == "function") then return false end
    local ok, kind = pcall(surfableAt, w.map, cx, cy)
    if not (ok and kind == "water") then return false end
    -- never a waterfall or a current: those take the d-pad away
    local okC, coll = pcall(w.map.cellCollision, w.map, cx, cy)
    if not okC or coll == nil then return false end
    if type(Permissions.isWaterfall) == "function" and Permissions.isWaterfall(coll) then return false end
    if forcedAt(w, cx, cy) then return false end
    if personAt(w, p, cx, cy, false) then return false end
    return Arm.surfMon() ~= nil
  end
  -- touch down already on the Pokemon's back (runSurf's player state and
  -- music, minus the got-on text: the ride's descent is the arrival)
  Arm.landOntoSurf = function(cx, cy, f)
    Arm.land(cx, cy, f)
    local w = worldNow()
    if not (w and w.player and FieldMoves) then return end
    local mon = Arm.surfMon()
    local state = type(FieldMoves.surfType) == "function" and FieldMoves.surfType(mon)
      or FieldMoves.PLAYER_SURF
    if type(w.applyPlayerState) == "function" and state ~= nil then
      V.try("gen2.flight_surf_on", w.applyPlayerState, w, state)
    end
    local data = w.game and w.game.data
    if data and data.audio and data.audio.runtime and w.map then
      V.try("gen2.flight_surf_music", function()
        local Music = require("src.core.Music")
        Music.playMap(data, w.map.id, nil, true, nil,
          type(w.mapMusicSong) == "function" and w:mapMusicSong(w.map.id) or nil)
      end)
    end
  end

  -- the surf ride (lib/flight): surfing, not fishing
  Arm.surfRiding = function()
    local w = worldNow()
    return w ~= nil and w.player ~= nil and surfing(w) and not w.player.fishing
  end
  Arm.party = function()
    local w = worldNow()
    local save = w and w.game and w.game.save
    return save and save.party or nil
  end
  Arm.game = function()
    local w = worldNow()
    return w and w.game or nil
  end

  local GenFollowerMod = optional("src.world.gen2.Follower")
  -- (one list for the session, refilled per call: the flight asks every frame)
  local followerList = {}
  local function followerNpcs(w)
    local out = followerList
    for i = #out, 1, -1 do out[i] = nil end
    if type(w) ~= "table" then return out end
    if GenFollowerMod and type(GenFollowerMod.current) == "function" then
      local okC, npc = pcall(GenFollowerMod.current, w)
      if okC and type(npc) == "table" then out[#out + 1] = npc end
    end
    local okU, Follow = pcall(V.require, "follow")
    if okU and Follow and Follow.findUntamed then
      local un = Follow.findUntamed(w.npcs)
      if un then out[#out + 1] = un end
    end
    return out
  end
  Arm.followers = function() return followerNpcs(worldNow()) end
  Arm.placeFollowers = function()
    local w = worldNow()
    local p = w and w.player
    if not p then return end
    for _, npc in ipairs(followerNpcs(w)) do
      npc.cellX, npc.cellY = p.cellX, p.cellY
      npc.px, npc.py = p.px, p.py
      npc.moving, npc.targetX, npc.targetY = false, nil, nil
      npc.goalX, npc.goalY, npc.stepDir = nil, nil, nil
    end
    if type(w.followerTrail) == "table" then
      w.followerTrail.x, w.followerTrail.y = p.cellX, p.cellY
    end
  end

  -- (Gold's START menu opens from Game2 itself, above the world)
  Arm.openMenu = nil
  Arm.takeoffSound = function(mon)
    local data = worldNow() and worldNow().game and worldNow().game.data
    if data and type(mon) == "table" and mon.species then
      require("src.core.Sound").playCry(data, mon.species)
    end
  end

  Arm.rowMove = function(row)
    if type(row) ~= "table" or row.onSelect ~= nil and not row.fieldMove then return nil end
    if row.fieldMove and row.id then return tostring(row.id):upper() end
    if row.id == nil and row.move ~= nil then
      return (tostring(row.move):upper():gsub("^MOVE_", ""):gsub("%s+", "_"))
    end
    return nil
  end
  -- the game's own field-move row (Gold's `fieldMove` rows), not one a mod
  -- added for a move the Pokemon doesn't know (`move` alone)
  Arm.rowIsVanilla = function(row) return type(row) == "table" and row.fieldMove == true end
  Arm.onWater = function()
    local w = worldNow()
    return w ~= nil and surfing(w)
  end
  Arm.flyRow = function(row, onSelect)
    return { id = "FREE_ROAM_FLIGHT", label = row.label or "FLY", onSelect = onSelect }
  end
  -- (1.9.9) a forest is open to the sky, whatever the game files it under:
  -- free FLIGHT inside Ilex Forest, a CAVE to the game. (Not the town map: that
  -- is no way out. National Park is a ROUTE: FLY works there as it is.)
  Arm.forest = function()
    local w = worldNow()
    return w ~= nil and w.map ~= nil and w.map.id == "ILEX_FOREST"
  end
  -- FlyFunction.TryFly: STORMBADGE, then a ROUTE or TOWN map
  Arm.gate = function(game, mon)
    local w = (game and game.world) or worldNow()
    if not (w and w.map and w.player and FieldMoves) then return false, nil end
    local ctx = w:fieldContext(mon)
    if Arm.forest() then ctx.environment = "ROUTE" end
    local res = FieldMoves.flyFromMenu(ctx)
    if res and res.badge and V.require("hm").free("FLY") and (ctx.environment == "ROUTE" or ctx.environment == "TOWN") then
      return true
    end
    if not (res and res.ok) then return false, res and res.text end
    return true
  end
  -- a message over the START menu, in Gold's own text box
  Arm.landFirst = function(game, text)
    local w = worldNow()
    local g = (type(game) == "table" and type(game.say) == "function" and game) or (w and w.game)
    if g and type(g.say) == "function" then
      g:say(text)
    elseif g and g.stack then
      g.stack:push(require("src.render.TextBox").new(g, text))
    end
  end
  -- anywhere FLY works (surfing included: off the Pokemon's back)
  Arm.canTakeOff = function() return true end
  -- a state of WoobOS's on top (its modern menus' host, or one standing in
  -- over it): read raw, its states forward unknown keys to its menu
  local function woobOsTop(game)
    local top = game and game.stack and game.stack:top()
    return type(top) == "table" and (rawget(top, "woobOs") ~= nil or rawget(top, "woobOsAbove") ~= nil)
  end
  -- FLIGHT or MAP, asked over the party menu in Gold's own submenu box (the
  -- one the FLY row was picked from, reopened with the two answers); B goes
  -- back to the party list. Anything else on top: the engine's menu box.
  Arm.prompt = function(game, labels, onChoose)
    local top = game and game.stack and game.stack:top()
    -- WoobOS's modern party menu (a state of its own on top, opaque: a box
    -- pushed over it would show on black): the question in its own window,
    -- through the game's text box it takes over, as two yes / no
    if woobOsTop(game) and F and F.askTwice then
      local TextBox = require("src.render.TextBox")
      F.askTwice(function(text, cb)
        game.stack:push(TextBox.new(game, text, nil, { choice = function(yes) cb(yes == true) end }))
      end, onChoose)
      return
    end
    if type(top) == "table" and type(top.updateSubmenu) == "function"
       and type(top.closeSubmenu) == "function" and type(top.party) == "table" then
      local mon = top.party[top.index]
      local items = {}
      for i, label in ipairs(labels) do
        local index = i
        items[i] = { id = "FREE_ROAM_" .. tostring(label), label = label,
          onSelect = function() onChoose(index) end }
      end
      top.submenu = { items = items, index = 1, mon = mon, slot = top.index }
      return
    end
    local Menu = require("src.ui.Menu")
    local items = {}
    for i, label in ipairs(labels) do
      local index = i
      items[i] = { label = label, onSelect = function() onChoose(index) end }
    end
    local menu = Menu.new(game, items, { tx = 11, ty = 6, tw = 9, onCancel = function() onChoose(nil) end })
    game.stack:push(menu)
  end
  -- MAP: the game's own FLY, run by Gold's party menu itself (its badge and
  -- map checks, the fly map, then the queued fly-out the world plays)
  Arm.mapFly = function(game, mon)
    local top = game and game.stack and game.stack:top()
    if top and type(top.useFieldMove) == "function" then
      top:useFieldMove("FLY", mon)
      return
    end
    -- another mod's party screen (WoobOS's): the menus closed, then the
    -- game's own FLY as its party menu runs it (PartyMenu:useFieldMove)
    local w = (game and game.world) or worldNow()
    if not (w and type(w.useFieldMove) == "function" and mon and game and game.stack) then return end
    local result = w:useFieldMove("FLY", mon)
    if not (result and result.ok) then return end
    local function fade()
      if w.exitMenusFade and not w.mapSetup then pcall(w.exitMenusFade, w) end
    end
    game.stack:clear()
    if result.action == "fly" and type(w.openFlyMap) == "function" then
      w.queuedFieldMove = nil
      local opened = w:openFlyMap(mon, {
        onChosen = function(spawnId)
          result.flySpawn = spawnId
          w.queuedFieldMove = result
          if w.exitMenusFadeForFly then w:exitMenusFadeForFly() elseif w.exitMenusFade then w:exitMenusFade() end
          game.stack:clear()
        end,
        onCancel = fade,
      })
      if opened then return end
      w.queuedFieldMove = result
    end
    fade()
  end
  Arm.refuse = function(game, text)
    local w = (game and game.world) or worldNow()
    if not (w and text) then return end
    local line = type(w.romLine) == "function" and w:romLine(text) or text
    w:showText(line)
  end
  Arm.closeMenus = function(game)
    local stack = game and game.stack
    if not stack then return end
    local top = stack:top()
    local w = game.world
    -- (1.5.0) taking off shows no white flash: the game's own menu exit
    -- fades the field in from white (World:exitMenusFade), which on a
    -- takeoff read as a flashbang. The menus close exactly as before, then
    -- any fade that close started is dropped, so the flight begins on the
    -- plain field. A fade already running (a map change) is left alone.
    local hadSetup = w ~= nil and w.mapSetup ~= nil
    if top and type(top.exitToField) == "function" then
      top:exitToField()
    elseif type(stack.clear) == "function" then
      -- (another mod's menus on top -- WoobOS's: popping its state closes
      -- its window)
      stack:clear()
    end
    if w and not hadSetup and w.mapSetup ~= nil and w.fade == "white" then
      w.mapSetup = nil
      w.fade, w.fadeLevel = nil, nil
      w.fadeHold, w.fadeWhiten = nil, nil
    end
  end
  -- ------- achievements (lib/achievements, 1.2.0) -------------------------
  Arm.flyDeparting = Arm.departing
  -- the game's own FLY setting off (the town map's pick, or FLY's own
  -- spawn): Town Map Tourist reads the next map entered as where it went.
  -- (The seam doesn't run while FLY's animation plays, so it is told here.)
  if World and type(World.flyTo) == "function" and not rawget(World, "freeRoamAchFly") then
    local innerFlyTo = World.flyTo
    function World:flyTo(...)
      if V.ach and V.ach.flyStarted then V.try("gen2.ach_fly", V.ach.flyStarted) end
      return innerFlyTo(self, ...)
    end
    rawset(World, "freeRoamAchFly", true)
  end
  local function waterColl(coll)
    if not (Permissions and coll ~= nil) then return false end
    if type(Permissions.isWater) == "function" then
      local ok, yes = pcall(Permissions.isWater, coll)
      if ok and yes then return true end
    end
    if type(Permissions.surfable) == "function" then
      local ok, kind = pcall(Permissions.surfable, coll)
      if ok and kind == "water" then return true end
    end
    return false
  end
  Arm.isWater = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    if not (map and map:inBounds(cx, cy)) then return false end
    local ok, coll = pcall(map.cellCollision, map, cx, cy)
    return ok and (coll == COLL_BUOY or waterColl(coll))
  end
  -- the kind of rock a "rock" perch is: "buoy" (the four small stones in one
  -- cell, out in the water) or "boulder" (one round boulder over a block),
  -- and for a boulder the top-left cell of its block
  Arm.rockKind = function(cx, cy)
    local w = worldNow()
    local map = w and w.map
    if not (map and map:inBounds(cx, cy)) then return nil end
    if map:cellCollision(cx, cy) == COLL_BUOY then return "buoy" end
    if not map:isWalkable(cx, cy) and boulderAt(map, cx, cy) then
      return "boulder", cx - cx % 2, cy - cy % 2, 2
    end
    return nil
  end
  local EDGE_OF = { north = "north", south = "south", east = "east", west = "west" }
  Arm.reach = function()
    local w = worldNow()
    local map = w and w.map
    if not map then return nil end
    local W, H = map.widthCells, map.heightCells
    if not (tonumber(W) and tonumber(H)) then return nil end
    local P = Permissions
    local function is(name, coll)
      local f = P and P[name]
      if type(f) ~= "function" then return false end
      local ok, yes = pcall(f, coll)
      return ok and yes ~= nil and yes ~= false
    end
    local function cls(cx, cy)
      if not map:inBounds(cx, cy) then return nil end
      local ok, coll = pcall(map.cellCollision, map, cx, cy)
      if not ok or coll == nil then return nil end
      if coll == COLL_BUOY then return nil end
      if waterColl(coll) or is("isWhirlpool", coll) or is("isWaterfall", coll) then return "water" end
      if map:isWalkable(cx, cy) then return "land" end
      if is("isCutTree", coll) or is("ledgeFacings", coll) or is("isWarpCollision", coll) then return "land" end
      return nil
    end
    local seeds = {}
    for _, wp in ipairs(map.warps or {}) do
      if tonumber(wp.x) and tonumber(wp.y) then seeds[#seeds + 1] = { wp.x, wp.y } end
    end
    for dir, c in pairs(map.connections or {}) do
      if c and EDGE_OF[dir] then seeds[#seeds + 1] = { edge = dir } end
    end
    return { W = W, H = H, cls = cls, seeds = seeds }
  end
  -- ------- RIDE (lib/ride, 1.2.1) ------------------------------------------
  local function gameData()
    local w = worldNow()
    return w and w.game and w.game.data or nil
  end
  -- its Pokedex height in inches (the game's own entry: 204 is 2'04"), else nil
  Arm.dexHeightIn = function(mon)
    local data = gameData()
    local dex = data and data.gen2Pokedex
    local e = type(mon) == "table" and dex and dex.entries and dex.entries[mon.species]
    if e and tonumber(e.heightM) then return tonumber(e.heightM) * 39.3701 end
    local h = e and tonumber(e.height)
    if not h then return nil end
    return math.floor(h / 100) * 12 + h % 100
  end
  Arm.national = function(mon)
    local data = gameData()
    if type(mon) ~= "table" then return nil end
    local dex = data and data.gen2Pokedex
    local e = dex and dex.entries and dex.entries[mon.species]
    if e and tonumber(e.dex) then return tonumber(e.dex) end
    local def = data and data.pokemon and data.pokemon[mon.species]
    if def and tonumber(def.dex) then return tonumber(def.dex) end
    return tonumber(mon.species)
  end
  -- can it use FLY: the game's own field-move check, asked of it alone (its
  -- moves, or a mod's way in)
  -- FLY for this Pokemon alone: true when it knows the move, "mod" when only
  -- the game's fieldmove.eligibility chain (a mod's HM-without-teaching)
  -- grants it, false otherwise (the badge: the takeoff's own check)
  Arm.canFly = function(mon)
    if type(mon) ~= "table" or mon.isEgg or mon.egg then return false end
    for _, mv in ipairs(mon.moves or {}) do
      local id = type(mv) == "table" and (mv.id or mv.move) or mv
      if id == "FLY" or tonumber(id) == 19 then return true end
    end
    local w = worldNow()
    if w and FieldMoves and type(FieldMoves.partyMoveUser) == "function" then
      local ctx = nil
      if type(w.fieldContext) == "function" then
        local okC, c = pcall(w.fieldContext, w)
        if okC then ctx = c end
      end
      local ok, m = pcall(FieldMoves.partyMoveUser, { mon }, "FLY", ctx)
      if ok and m == mon then return "mod" end
    end
    return false
  end
  Arm.fieldIdle = function()
    local w = worldNow()
    if not (w and w.player and w.map) then return false end
    if not driving(w) or busy(w) then return false end
    if w.battleActive or w.mapSetup ~= nil or w.flyAnim then return false end
    if type(w.scriptRunning) == "function" then
      local ok, running = pcall(w.scriptRunning, w)
      if ok and running then return false end
    end
    return not w.player.moving
  end
  -- the game's own script menu over the field: cb(i), i 1-based, nil for B
  Arm.fieldChoice = function(labels, cb)
    local w = worldNow()
    local game = w and w.game
    local okS, ScriptMenu = pcall(require, "src.ui.gen2.ScriptMenu")
    local okD, Dialog = pcall(require, "src.ui.gen2.union.Dialog")
    if not (game and game.stack and okS and ScriptMenu and ScriptMenu.new and okD and Dialog and Dialog.menuHeader) then
      return false
    end
    local okH, header = pcall(Dialog.menuHeader, labels)
    if not (okH and type(header) == "table") then return false end
    local menu
    local okM, m = pcall(ScriptMenu.new, game, {
      header = header, kind = "free_roam_ride",
      onChoose = function(index)
        if game.stack:top() == menu then pcall(game.stack.pop, game.stack) end
        local i = tonumber(index)
        cb((i and i >= 1 and i <= #labels) and i or nil)
      end,
    })
    if not (okM and m) then return false end
    menu = m
    return (pcall(game.stack.push, game.stack, menu))
  end
  Arm.fieldText = function(text, onDone)
    local w = worldNow()
    if w and type(w.showText) == "function" then return w:showText(text, onDone) end
    if onDone then onDone() end
  end
  Arm.biking = function()
    local w = worldNow()
    return w ~= nil and FieldMoves ~= nil and type(FieldMoves.isBiking) == "function"
      and FieldMoves.isBiking(w.playerState) == true
  end
  Arm.surfing = function()
    local w = worldNow()
    return w ~= nil and FieldMoves ~= nil and type(FieldMoves.isSurfing) == "function"
      and FieldMoves.isSurfing(w.playerState) == true
  end

  Arm.learns = function(species, move)
    local w = worldNow()
    local game = w and w.game
    local data = game and game.data
    local def = data and data.pokemon and data.pokemon[species]
    if type(def) ~= "table" then return nil end
    local num = move == "FLY" and 19 or 57
    for _, m in ipairs(def.tmhm or {}) do
      if m == move or tonumber(m) == num then return true end
    end
    for _, e in ipairs(def.learnset or def.learnsetLevel or {}) do
      local m = type(e) == "table" and (e.move or e[2]) or nil
      if m == move or tonumber(m) == num then return true end
    end
    return false
  end

  V.flightArm = Arm

  -- nothing lands while airborne, and nobody is talked to from the sky
  if F and not World.freeRoamFlightHook then
    for _, name in ipairs({ "checkTrainerBattle", "checkWarpOnArrive", "tryCoordScript",
                            "countStep", "tryWildEncounter", "interact" }) do
      local base = World[name]
      if type(base) == "function" then
        World[name] = function(self, ...)
          if name == "interact" then
            if F.talkBlocked() then return false end
          elseif F.aloft() then return false end
          return base(self, ...)
        end
      end
    end
    -- (1.6.2) on a roof, nothing the tile under it does to a walker: a door's
    -- step down, currents, ice and whirlpools (all read off the player's own
    -- collision), warp mats, ledges, the map's edge, boulders, the hill
    F.ground(World, {
      no = { "runForcedMovement", "checkCarpetWhileStanding", "tryLedgeJump", "tryConnection",
             "tryPushBoulder", "downhill",
             -- (1.6.3) nor any warp at all: one a talk or a script up here
             -- armed at the door below is let go of, not kept for later
             "takeWarp", "armWarpCheck" },
      as = { playerCollision = 0x00, useBike = "nowhere",   -- COLL_FLOOR
             takePendingWarp = function(_, world)
               if type(world) == "table" then world.pendingWarp = nil end
               return false
             end },
    })
    -- (1.6.3) the game's own grid step: a door or a cave is no way down
    if Player and type(Player.tryMove) == "function" then
      local tryMove = Player.tryMove
      Player.tryMove = function(self, dir, ...)
        if dir == "down" and not self.moving and F.behindEntrance(self.cellX, self.cellY, self.cellX, self.cellY + 1) then
          self.facing, self.bumpFrames = dir, 1
          return "blocked"
        end
        return tryMove(self, dir, ...)
      end
    end
    World.freeRoamFlightHook = true
    -- (1.5.0) and stays the outermost word on the A press (lib/flight)
    F.guardTalk(World, "interact", false)
    -- the SELECT item (the bicycle) waits until the player lands
    local Game2 = V.loaded("src.core.Game2")   -- the running game (never loaded from here)
    if type(Game2) == "table" and type(Game2.useSelectItem) == "function" and not Game2.freeRoamFlightHook then
      local innerSelect = Game2.useSelectItem
      function Game2:useSelectItem(...)
        if F.aloft() then return end
        return innerSelect(self, ...)
      end
      Game2.freeRoamFlightHook = true
    end
  end

  -- ---- the seams ---------------------------------------------------------

  -- pollInput: the native read stays authoritative for keys; the heading is
  -- stashed for stepBody to decide free versus native
  -- one options table, refilled per poll (C.heading is done with it on
  -- return); the heading itself goes into a table each World keeps, read
  -- the same frame by stepBody
  local headingOpts = {}
  function World:pollInput(input)
    innerPoll(self, input)
    local hx, hy = nil, nil
    if optionOn() then
      headingOpts.analog = V.option("analog", true) ~= false
      headingOpts.diagonals = V.option("diagonals", true) ~= false
      headingOpts.facing = self.player and self.player.facing
      hx, hy = C.heading(input, headingOpts)
    end
    if hx then
      local h = self._frHeadingBuf
      if not h then h = {}; self._frHeadingBuf = h end
      h[1], h[2] = hx, hy
      self._frHeading = h
    else
      self._frHeading = nil
    end
  end

  -- stepBody: free motion owns the frame when it is allowed; otherwise the
  -- native loop runs as it always does, with the stick steering its step
  local stepOut = { n = 0 }   -- the native step's results, reused per frame
  local function airCollision() return 0x00 end   -- COLL_FLOOR: nothing forces a step
  function World:stepBody(...)
    followHint.fresh = false   -- set again by tick when the free walk drives
    V.followPace = nil         -- (the same, for the free follower)
    liveWorld = self
    if F then
      V.try("gen2.flight_frame", F.frame, self.game and self.game.input)
      -- (come down beside where the track goes under: that is no step towards it yet)
      if V.openland and F.aloft() then V.openland.stoodAt = nil end
      if F.airborne() then
        -- the native loop runs (scripts, people, the menu drain) with no
        -- step; the flight moves the body once the world is idle
        self.heldDir = nil
        -- nothing underfoot in the air: the native loop's .CheckTile reads
        -- the collision of the cell the body is over, and a door there
        -- forces a step DOWN (a current, a whirlpool or an ice latch would
        -- pull the same way) -- so it reads plain floor while airborne
        self.turningDirection = nil
        local ownColl = rawget(self, "playerCollision")
        rawset(self, "playerCollision", airCollision)
        local outF = C.packInto(stepOut, pcall(innerStep, self, ...))
        rawset(self, "playerCollision", ownColl)
        if not outF[1] then error(outF[2], 0) end
        if self.player and self.map and not self.player.moving
           and driving(self) and not busy(self) then
          local game = self.game
          local ok, err = pcall(F.tick, game and game.input)
          if not ok then V.warn("gen2.flight", err); F.abort("failed") end
        end
        return unpackResults(outF, 2, outF.n)
      end
    end
    -- FREE ROAM switched off with the body between cells: back on the grid
    -- at once (as Gen 1 and Gen 3 do), so the next native step starts from
    -- its own cell instead of popping there from where the body stood
    if not optionOn() and self._frX ~= nil then
      local p = self.player
      if p and not p.moving then
        p.px, p.py = p.cellX * 16, p.cellY * 16
        p._frMoved = false
      end
      self._frX, self._frZ, self._frMoved = nil, nil, false
      self._frTrueX, self._frTrueY = nil, nil
    end
    local heading = self._frHeading
    local paused = (self._frPause or 0) > 0
    if paused then self._frPause = self._frPause - 1 end
    local wantFree = heading ~= nil and not paused and freeAllowed(self)

    if wantFree or paused then
      -- the native grid step must never start while the body moves freely, or
      -- while it rests for the engine's own jump/push animation
      self.heldDir = nil
    elseif heading and self.player and not self.player.moving then
      local dir = nativeFallbackDir(self)
      if dir then self.heldDir = dir end
    end

    local out = C.packInto(stepOut, innerStep(self, ...))

    -- riding a map-connection step: keep the body's line, nothing else
    if self._frSeam then
      applySeam(self)
      if self.player then self.player._frMoved = false end
      self._frMoved = false
      return unpackResults(out, 1, out.n)
    end

    if wantFree and self.player and not self.player.moving and freeAllowed(self) then
      tick(self, heading[1], heading[2])
    else
      self._frMoved = false
      if self.player then
        self.player._frMoved = false
        -- a native step owns the player now: its own whole pixels draw it
        if self.player.moving then self._frTrueX, self._frTrueY = nil, nil end
      end
    end
    -- (1.9.91) the Magnet Train's track where it goes under a route (lib/openland_gsc)
    if F and V.openland and V.openland.on and self.player and not F.aloft() and driving(self) and not busy(self) then
      V.try("gen2.under", V.openland.under, self, self._frHeading, F.footGo, function(id, x, y, dir)
        local function load()
          local ok = self:setMap(id, x, y, dir, { seamless = true })
          V.try("gen2.under_followers", Arm.placeFollowers)
          return ok
        end
        self._frX, self._frTrueX, self._frTrueY = nil, nil, nil
        if type(self.runMapSetup) ~= "function" then load() return end
        self:runMapSetup(V.openland.DOOR, load)
        self.fadeWhiten = nil
        if self.mapSetup then self.mapSetup.freeRoamDark = true end
      end)
    end
    -- (1.6.2) up on a roof: never held there by what is under it
    if F and F.perched() and self.player and not self.player.moving and driving(self) and not busy(self) then
      V.try("gen2.perch_tick", F.perchTick, self.game and self.game.input)
    end
    return unpackResults(out, 1, out.n)
  end

  -- ---- sub-pixel smooth scroll ---------------------------------------------
  -- Gold draws the map, its neighbours and the people straight to the window at
  -- floor((x - camera.x) * scale), with the camera centred on the player's px.
  -- With whole-pixel px, a diagonal at constant speed steps the camera unevenly
  -- (one axis moves, then both, then the other), which is the jagged scroll.
  -- For the draw only, the player's px/py carry the body's exact fractional
  -- position: the camera centres on it, the ground and NPCs scroll smoothly at
  -- window-pixel resolution, and the player stays fixed on screen. The whole
  -- pixels are put back the moment the draw returns, so no logic ever sees a
  -- fraction. Only while free motion owns the position (px still the value it
  -- wrote); otherwise the draw is untouched.
  -- FLIGHT's ride, in the player's own draw (the class method, so it is what
  -- the smooth draw's stand-in and any player-sprite mod call down into):
  -- Gold draws the player inside its own translate (ox, oy) and scale, in
  -- game pixels, so the shadow and the mount are drawn in that same space
  -- and the player itself through the untouched draw.
  local keepRideOnTop = function() end
  if F and Player and type(Player.draw) == "function" and not Player.freeRoamRideHook then
    local G2 = function() return love.graphics end
    -- the surf ride: the player on foot (Gold's normal state sprite, with its
    -- own palette), standing, seated on the Pokemon's back -- the game's surf
    -- sprite is the Pokemon, drawn under them instead
    local normal = { w = nil, name = nil, daytime = nil, sprite = nil, spriteDef = nil }
    local function normalSprite(w)
      if not (w and FieldMoves and type(FieldMoves.stateSprite) == "function") then return nil end
      local gender = type(w.playerGender) == "function" and callOr(w, "playerGender", nil) or nil
      local name = FieldMoves.stateSprite(FieldMoves.PLAYER_NORMAL, gender)
      local def = name and type(w.sprites) == "table" and w.sprites[name]
      if not def then return nil end
      if normal.w ~= w or normal.name ~= name or not normal.sprite then
        local holder = {}
        local okS = pcall(Player.setSprite, holder, def)
        if not (okS and holder.sprite) then return nil end
        normal.w, normal.name, normal.daytime = w, name, false
        normal.sprite, normal.spriteDef = holder.sprite, holder.spriteDef
      end
      if normal.daytime ~= w.daytime and type(w.applySpritePalette) == "function" then
        local entity = { sprite = normal.sprite, spriteDef = normal.spriteDef }
        if type(w.playerObjectDef) == "function" then
          local okD, d = pcall(w.playerObjectDef, w)
          if okD then entity.def = d end
        end
        V.try("gen2.surf_ride_palette", w.applySpritePalette, w, entity)
        normal.daytime = w.daytime
      end
      return normal.sprite, normal.spriteDef
    end
    local function standing() return 0 end
    -- The ride is drawn by the outermost of its wrappers: a player-sprite mod
    -- that wraps Player.draw after this one (Emerald Lens, dressing the
    -- player by the sprite it is given) must see the on-foot sprite the
    -- surf ride swaps in, so the ride wraps over it again (keepRideOnTop)
    -- and the inner wrapper only passes through while the outer one draws.
    local rideActive = false
    local castActive = false   -- (1.3.4: the outermost wrapper takes a cast)
    local function makeRide(innerRide)
      local rSelf, rOx, rOy, rScale, rPx, rPy = nil, 0, 0, 1, 0, 0
      local rArgs = { n = 0 }
      local function rider(dx, dy)
        local G = G2()
        local me = rSelf
        G.pop()                                  -- out of the ride's space
        me.px, me.py = rPx + dx + F.shift.x, rPy + dy + F.shift.y
        -- (and on the ground ride, 1.2.1: seated on the follower, standing)
        local surf = F.seated()
        local keepSprite, keepDef, ownPhase, swapped = nil, nil, nil, false
        if surf then
          local ns, nd = normalSprite(worldNow())
          if ns then
            keepSprite, keepDef, swapped = me.sprite, me.spriteDef, true
            me.sprite, me.spriteDef = ns, nd
          end
          ownPhase = rawget(me, "walkPhase")
          rawset(me, "walkPhase", standing)
        end
        local ok, a, b = pcall(innerRide, me, rOx, rOy, rScale, unpackResults(rArgs, 1, rArgs.n))
        if surf then
          if swapped then me.sprite, me.spriteDef = keepSprite, keepDef end
          rawset(me, "walkPhase", ownPhase)
        end
        me.px, me.py = rPx, rPy
        G.push()
        G.translate(rOx, rOy)
        G.scale(rScale, rScale)
        if not ok then error(a, 0) end
        return a, b
      end
      local function ride(self, ox, oy, scale, ...)
        local w = worldNow()
        if rideActive or not (F.visible() and w and self == w.player and tonumber(ox) and tonumber(oy)) then
          return innerRide(self, ox, oy, scale, ...)
        end
        -- (1.3.5) Crystal draws you in two passes around tall grass, a bottom
        -- half then a top half. The ride draws mount and rider together, so
        -- two passes laid the mount over the first half and left only the
        -- top of your head: you're drawn once, whole, on the second
        local oamRow = ...
        if oamRow == "bottom" then return end
        local G = G2()
        C.packInto(rArgs, ...)
        if oamRow == "top" then rArgs[1] = nil end
        rSelf, rOx, rOy, rScale = self, ox, oy, tonumber(scale) or 1
        rPx, rPy = self.px, self.py
        G.push()
        G.translate(rOx, rOy)
        G.scale(rScale, rScale)
        rideActive = true
        local ok, a, b = pcall(F.drawRide, rPx, rPy, 0, 0, rider)
        rideActive = false
        G.pop()
        self.px, self.py = rPx, rPy
        rSelf = nil
        if not ok then
          V.warnOnce("gen2.ride_draw", a)
          return innerRide(self, ox, oy, scale, ...)
        end
        return a, b
      end
      local cArgs = { n = 0 }
      local cSelf = nil
      local function probe()
        local was = rideActive
        rideActive = true
        local ok, err = pcall(innerRide, cSelf, unpackResults(cArgs, 1, cArgs.n))
        rideActive = was
        if not ok then error(err, 0) end
      end
      local function drawCast()
        local sh = F.shift
        if (sh.x == 0 and sh.y == 0) or F.visible() then
          return ride(cSelf, unpackResults(cArgs, 1, cArgs.n))
        end
        local me, kx, ky = cSelf, cSelf.px, cSelf.py
        me.px, me.py = kx + sh.x, ky + sh.y
        local ok, a, b = pcall(ride, me, unpackResults(cArgs, 1, cArgs.n))
        me.px, me.py = kx, ky
        if not ok then error(a, 0) end
        return a, b
      end
      return function(self, ...)
        local w = worldNow()
        if castActive or rideActive or not (w and self == w.player and self.fishing) then
          if not (castActive or rideActive) then F.shift.x, F.shift.y = 0, 0 end
          return ride(self, ...)
        end
        C.packInto(cArgs, ...)
        cSelf, castActive = self, true
        local ok, a, b = pcall(F.castDraw, self, probe, drawCast)
        castActive = false
        if not ok then
          V.warnOnce("gen2.cast_draw", a)
          return ride(self, ...)
        end
        return a, b
      end
    end
    local rideTop = makeRide(Player.draw)
    Player.draw = rideTop
    local rewraps = 0
    keepRideOnTop = function()
      local cur = Player.draw
      if cur ~= rideTop and type(cur) == "function" and rewraps < 4 then
        rewraps = rewraps + 1
        rideTop = makeRide(cur)
        Player.draw = rideTop
      end
    end
    Player.freeRoamRideHook = true
  end

  local innerDraw = World.draw
  if type(innerDraw) == "function" then
    -- One stand-in player draw for the session, pointed at this frame's
    -- values before the world draw runs, instead of a new closure (and two
    -- result tables) every frame: the world draw calls it synchronously and
    -- p.draw is put back the moment it returns. The arithmetic is 0.5.21's.
    local dWorld, dBase, dTx, dTy, dWx, dWy = nil, nil, 0, 0, 0, 0
    local spriteOut = { n = 0 }
    local drawDepth = 0   -- how many of our world draws are running
    local function standInDraw(pl, ox, oy, scale, ...)
      -- this frame's values, read once on entry
      local world, base, tx, ty, wx, wy = dWorld, dBase, dTx, dTy, dWx, dWy
      local cam = world.camera
      local s = tonumber(scale) or 1
      if cam and tonumber(ox) and tonumber(oy) then
        -- where the sprite truly belongs, rounded once to a window pixel,
        -- minus the whole-pixel offset the sprite will add itself
        local camOx, camOy = -cam.x * s, -cam.y * s
        local landX = math.floor(ox + (camOx - math.floor(camOx)) + tx * s + 0.5)
        local landY = math.floor(oy + (camOy - math.floor(camOy)) + ty * s + 0.5)
        ox = landX - wx * s
        oy = landY - wy * s
      end
      pl.px, pl.py = wx, wy
      local rr = C.packInto(spriteOut, pcall(base, pl, ox, oy, scale, ...))
      pl.px, pl.py = tx, ty
      if not rr[1] then error(rr[2], 0) end
      return unpackResults(rr, 2, rr.n)
    end
    -- 0.5.21's per-frame closure, kept for the nested case above
    local function chainedDraw(world, baseDraw, tx, ty, wx, wy)
      return function(pl, ox, oy, scale, ...)
        local cam = world.camera
        local s = tonumber(scale) or 1
        if cam and tonumber(ox) and tonumber(oy) then
          local camOx, camOy = -cam.x * s, -cam.y * s
          local landX = math.floor(ox + (camOx - math.floor(camOx)) + tx * s + 0.5)
          local landY = math.floor(oy + (camOy - math.floor(camOy)) + ty * s + 0.5)
          ox = landX - wx * s
          oy = landY - wy * s
        end
        pl.px, pl.py = wx, wy
        local rr = C.packInto({ n = 0 }, pcall(baseDraw, pl, ox, oy, scale, ...))
        pl.px, pl.py = tx, ty
        if not rr[1] then error(rr[2], 0) end
        return unpackResults(rr, 2, rr.n)
      end
    end

    function World:draw(...)
      keepRideOnTop()
      local p = self.player
      local tx, ty = self._frTrueX, self._frTrueY
      if not (p and tx and (optionOn() or (F and F.airborne())) and not p.moving
              and p.px == self._frPx and p.py == self._frPy) then
        return innerDraw(self, ...)
      end
      local wx, wy = p.px, p.py
      p.px, p.py = tx, ty
      -- The player's own sprite. SpriteRenderer floors px to whole GAME pixels
      -- while the camera origin it is drawn from is floored at WINDOW pixels;
      -- with a fractional px the two roundings disagree and the sprite lands up
      -- to a game pixel off, differently every frame. So the sprite draws from
      -- its whole-pixel px, and the dropped fraction (plus the camera floor)
      -- moves into its window-pixel origin instead: the sprite lands on the
      -- same window pixel every frame, centred where the camera put it.
      local ownDraw = rawget(p, "draw")
      local baseDraw = p.draw
      -- an enclosing world draw's values, put back after ours, so a draw
      -- made from inside a draw sees exactly what 0.5.21's closures saw
      local sWorld, sBase, sTx, sTy, sWx, sWy = dWorld, dBase, dTx, dTy, dWx, dWy
      if baseDraw == standInDraw then
        -- a world draw made from INSIDE one of ours, for the same player:
        -- the draw underneath is our own stand-in, so this level wraps it
        -- in its own closure, exactly as 0.5.21 did on every frame (the
        -- shared stand-in wrapping itself would recurse forever). Rare,
        -- so the allocation is only paid here.
        p.draw = chainedDraw(self, baseDraw, tx, ty, wx, wy)
      elseif type(baseDraw) == "function" then
        dWorld, dBase, dTx, dTy, dWx, dWy = self, baseDraw, tx, ty, wx, wy
        p.draw = standInDraw
      end
      drawDepth = drawDepth + 1
      V.smoothing = p.draw == standInDraw
      local ok, a1, a2, a3 = pcall(innerDraw, self, ...)
      V.smoothing = false
      drawDepth = drawDepth - 1
      -- only an enclosing draw's values are put back: at the top level this
      -- frame's stay, so the stand-in is never left half-empty (a late call
      -- sees the last frame, as a kept 0.5.21 closure would)
      if drawDepth > 0 then
        dWorld, dBase, dTx, dTy, dWx, dWy = sWorld, sBase, sTx, sTy, sWx, sWy
      end
      p.draw = ownDraw
      p.px, p.py = wx, wy
      if not ok then error(a1, 0) end
      return a1, a2, a3
    end
  end

  World.freeRoamHook = true

  -- the clifftop between Johto and Kanto, as soon as the maps are there
  local function clifftop(w)
    local data = w and w.game and w.game.data
    if w and w.maps then
      V.try("gen2.clifftop", V.require("clifftop_gsc").add, w.maps, data and data.audio and data.audio.mapSongs)
    end
  end
  if type(World.load) == "function" and not World.freeRoamClifftopHook then
    local innerLoad = World.load
    World.load = function(self, ...)
      -- (before the game looks up the map it was saved on, too)
      local data = self and self.game and self.game.data
      if V.openland then V.try("openland.add", V.openland.add, self.game) end
      if data and data.gen2Maps then V.try("gen2.clifftop", V.require("clifftop_gsc").add, data.gen2Maps, data.audio and data.audio.mapSongs) end
      local a, b, c = innerLoad(self, ...)
      clifftop(self)
      return a, b, c
    end
    World.freeRoamClifftopHook = true
  end
  clifftop(worldNow())
  if V.openland then V.try("openland.wire", V.openland.wire, World, MapG, worldNow) end

  -- (up on a range nobody walks to: no ledge down into what the story hasn't opened)
  if type(World.ledgeLanding) == "function" and not World.freeRoamLedgeHook then
    local innerLedge = World.ledgeLanding
    function World:ledgeLanding(x, y, dir, ...)
      local tx, ty, more = innerLedge(self, x, y, dir, ...)
      if tx and F and F.state.high and self == worldNow() and self.player and x == self.player.cellX and y == self.player.cellY
        and not F.footStep(tx, ty) then return nil end
      return tx, ty, more
    end
    World.freeRoamLedgeHook = true
  end
  -- A map connection crossed: the free follower carries its trail into the
  -- new map's coordinates (lib/follow).
  if type(World.tryConnection) == "function" and not World.freeRoamSeamHook then
    local innerConn = World.tryConnection
    function World:tryConnection(dir, ...)
      -- (up on a range, the edge to a map that the story hasn't opened)
      local conn = F and F.footGo and self.map and self.map:connection(DIR_CONN[dir])
      local up = nil
      if conn and conn.mapId and self.player and self == worldNow() then
        local go, high = V.try("flight.foot_go", F.footGo, dir, conn.mapId)
        if go == false then return false end
        up = high and conn.mapId or nil
      end
      local a, b, c = innerConn(self, dir, ...)
      if a and up then F.footWent(up) end
      if a then V.seamSerial = (V.seamSerial or 0) + 1 end
      return a, b, c
    end
    World.freeRoamSeamHook = true
  end

  -- The party follower (Vivid Worlds OG's companion, or Untamed Tohjo's own
  -- follower NPC). With FREE ROAM on (lib/follow) it walks the player's
  -- real path, off the grid. Where it doesn't: 0.5.24's governor (lib/core's
  -- C.followerGovernor) -- each grid step timed to land as the player moves
  -- on, a step back through the player held while they cross over it, and
  -- a steady facing. World:step runs it right after stepBody, so the player
  -- it follows is this frame's.
  local GenFollower = optional("src.world.gen2.Follower")
  if GenFollower and type(GenFollower.update) == "function"
     and not GenFollower.freeRoamPaceHook then
    local rawUpdate = GenFollower.update
    local governed = C.followerGovernor(rawUpdate, {
      hint = followHint,
      getNpc = function(_, world)
        return world and type(GenFollower.current) == "function" and GenFollower.current(world) or nil
      end,
      getPlayer = function(_, world) return world and world.player end,
      steadyFacing = true,
      enabled = optionOn,
    })
    -- a script or the api walking it, or one of the object's own set pieces
    local function scripted(npc)
      return npc.apiMoves ~= nil or npc.teleport ~= nil or npc.treeShake ~= nil
        or npc.rockSmash ~= nil
    end
    -- the free follower (lib/follow), guarded: if it cannot be set up the
    -- follower keeps 0.5.24's grid walk and the free walk is untouched
    local okF, err = pcall(function()
      local Follow = V.require("follow")
      local update, rec, recU = Follow.npcDriver({
        gen = 2, inner = rawUpdate, grid = governed,
        world = function(_, world)
          if type(world) == "table" then liveWorld = world end
          return world
        end,
        current = function(world)
          return type(GenFollower.current) == "function" and GenFollower.current(world) or nil
        end,
        owned = function(_, npc) return not scripted(npc) end,
        ownedUntamed = function(_, npc) return not scripted(npc) end,
      })
      GenFollower.update = update
      -- the world draw: a Wooble mod's art spacing turned along the heading
      Follow.wrapDrawMethod(World, { rec, recU })
      M.followers = { rec, recU }
    end)
    if not okF then
      V.warn("follow install", err)
      GenFollower.update = governed
    end
    GenFollower.freeRoamPaceHook = true
  end

  -- (1.3.4, 1.3.5 in the air and on water too) riding through tall grass, the grass isn't laid over you: it
  -- covers the ground under your tile, which cut the raised trainer off at
  -- the waist (and Crystal draws you in two halves around it, the mount over
  -- the first). Mounted, you are above the grass.
  if F and not World.freeRoamRideGrassHook then
    local function unGrassed(key, entityOf)
      local inner = World[key]
      if type(inner) ~= "function" then return end
      World[key] = function(self, a, ...)
        local e = entityOf(a)
        if e == nil or e ~= self.player or not F.visible() then
          return inner(self, a, ...)
        end
        local inGrass, shake = e.inGrass, e.grassShake
        e.inGrass, e.grassShake = false, nil
        local ok, r = pcall(inner, self, a, ...)
        e.inGrass, e.grassShake = inGrass, shake
        if not ok then error(r, 0) end
        return r
      end
    end
    unGrassed("drawPersonEntry", function(entry) return type(entry) == "table" and entry.entity or nil end)
    unGrassed("drawEntityComposite", function(entity) return entity end)
    -- (1.3.5) and in the air, the map's over-sprite tiles on the ground
    -- below aren't laid over you
    if type(World.drawBgPriorityOver) == "function" then
      local innerPriority = World.drawBgPriorityOver
      World.drawBgPriorityOver = function(self, entity, ...)
        if entity == self.player and (F.airborne() or F.perched() and V.depth and V.depth.state.inside) then return end
        return innerPriority(self, entity, ...)
      end
    end
    World.freeRoamRideGrassHook = true
  end

  -- FLIGHT: no follower npc is drawn while aloft -- not even on the frame a
  -- map seam makes it anew (Gold's follower, a follower mod riding that seam
  -- such as Vivid Worlds OG, Untamed Tohjo's): skipped at the world's person
  -- draw (shadow, sprite and grass alike) and at the npc's own draw.
  if F and not World.freeRoamFollowerDrawHook then
    local okFw, Follow = pcall(V.require, "follow")
    local function hidden(e)
      return F.followersAway() and (F.isFollowerHidden(e) or (okFw and Follow.isFollowerNpc(e)))
    end
    if type(World.drawPersonEntry) == "function" then
      local innerEntry = World.drawPersonEntry
      World.drawPersonEntry = function(self, entry, ...)
        if type(entry) == "table" and hidden(entry.entity) then return end
        return innerEntry(self, entry, ...)
      end
    end
    local NpcG = optional("src.world.gen2.Npc")
    if NpcG and type(NpcG.draw) == "function" and not NpcG.freeRoamFlightHook then
      local innerNpcDraw = NpcG.draw
      NpcG.draw = function(self, ...)
        if hidden(self) then return end
        return innerNpcDraw(self, ...)
      end
      NpcG.freeRoamFlightHook = true
    end
    -- (1.3.4) and on the water, not talked to either
    F.unTalkable(World, "npcAt")
    -- (1.3.4) talk reaches the follower a little further back
    if okFw and Follow.addReach then
      Follow.addReach(World, "interact", function(w)
        local p = w.player
        if not p or p.moving then return nil end
        local d = CAST_STEP[p.facing] or CAST_STEP.down
        local fx, fy = p.cellX + d[1], p.cellY + d[2]
        return p.px + 8, p.py + 8, p.facing, fx, fy, w.map:isWalkable(fx, fy)
      end)
    end
    F.unTalkable(optional("src.world.gen2.Follower"), "at")
    World.freeRoamFollowerDrawHook = true
  end

  -- FLIGHT: the follower waits out the flight (hidden by lib/flight, its
  -- update paused) and is set down beside the player on touchdown.
  -- Outermost, so the FREE and GRID followers both wait.
  if F and GenFollower and type(GenFollower.update) == "function"
     and not GenFollower.freeRoamFlightHook then
    local waitUpdate = GenFollower.update
    GenFollower.update = function(...)
      if F.followersAway() then return end
      return waitUpdate(...)
    end
    GenFollower.freeRoamFlightHook = true
  end

  -- Papermon's 3D Crystal (1.6.1): roofs, rocks and flights at their height in
  -- it. Last, so it sees every hook above as Papermon will
  if F then
    local okD, field = pcall(V.require, "depth_gb")
    if okD then
      local okI, on = pcall(field.install, World)
      if okI and on then V.depth = V.require("depth") elseif not okI then V.warn("depth_gb install", on) end
    else
      V.warn("depth_gb load", field)
    end
  end

  M.active = function() return optionOn() end
  M.position = function() return nil end
  M._internal = {
    freeAllowed = freeAllowed,
    framesPerCell = framesPerCell,
    blockedCell = blockedCell,
  }
end

M.active = function() return false end
M.position = function() return nil end

-- the engine module this arm's hooks hang on: the live install is kept on it
-- (main.lua), so a reload of the mods (the dev F5 hot reload) finds the hooks
-- already there and hands them the new mod instead of installing a second set
M.anchor = function()
  local ok, m = pcall(require, "src.world.gen2.World")
  if ok and type(m) == "table" then return m end
  return nil
end

return M
