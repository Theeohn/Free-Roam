-- FREE ROAM / Gen 3 arm (Ruby / Sapphire / Emerald / FireRed / LeafGreen).
--
-- FireRed's player is src.core.game3.player. Its per-frame entry is
-- Player.update(game, input): Player.tick finalises any step in flight (and
-- finishStep fires every arrival: grass, step events, warps, encounters, the
-- save position), then a long gate list runs (menus, scripts, warps, trainer
-- sight), and only then does it read one cardinal from the pad and call
-- Player.tryMove(dir, game, run, input) -- the authentic single cell step.
--
-- Two paths, chosen each frame:
--
--   ON FOOT AND ON THE WATER (walk, running shoes, surf, dive): a CONTINUOUS
--   body, like the Gen 1 and Gen 2
--   arms. Native update runs with the d-pad blanked, so every gate still runs
--   and nothing starts a step by itself; if native reached the pad read, the
--   frame is ours. The heading times the engine's own pace (16 px over
--   ordinaryStepFrames, so the walk, the running shoes and any movement.speed
--   mod are the engine's numbers, never restated) moves the body, slid one axis
--   at a time against Collision.canEnter. The body's centre crossing a cell
--   boundary starts a REAL native one-cell step (tryMove) and primes it to land
--   on the next tick, so finishStep does every bit of the landing work. The
--   sprite's px/py are the body's, rounded to whole pixels.
--
--   Anything that is not a plain ordinary step is left to the engine whole:
--   ledges, stairs, warps, boulder pushes, forced tiles (ice, currents,
--   spinners, slides), the hop off the surf blob and every other special
--   tryMove outcome drop the body and the native step takes over -- lined up
--   with the cell first, and started where the body already stood. A map
--   connection keeps the body's sideways offset through the engine's seam
--   step (see applySeam).
--
--   THE BICYCLE'S OWN TILES (and mid-hop): it rides free (1.6.0), but over the
--   rails, slopes and cracked floors the Mach and Acro Bikes are made for, and
--   for the Acro Bike's tricks, the game's own code has it, so that keeps the
--   engine's native step and steers its DIRECTION. update asserts the heading's dominant
--   cardinal; tryMove swaps in a digital-differential stepper's cardinal so a
--   heading becomes an even staircase. The bicycle's speed is the engine's own.
--
-- Fails safe: no heading, a disabled option or any surprise, and native update
-- runs with the real pad and the grid walk is back.
--
-- NOTE: built against the real native contract, unit-tested at the seam and
-- (1.6.0) run on the games themselves.

local V = ...
local unpack = table.unpack or unpack
local C = V.core

local DIRS = { up = true, down = true, left = true, right = true }

local RADIUS = C.RADIUS
local CELL = 16
local PUSH_COOLDOWN = 24     -- frames between asks of native tryMove at a wall
local PUSH_COMPONENT = 0.5   -- a push is firm when the heading leans on the wall

local M = {}

local function optional(name)
  local ok, mod = pcall(require, name)
  if ok and type(mod) == "table" then return mod end
  return nil
end

function M.install()
  local Player = require("src.core.game3.player")
  if Player.freeRoamHook then return end

  local innerUpdate = Player.update
  local gameTry = Player.tryMove
  if type(innerUpdate) ~= "function" or type(gameTry) ~= "function" then return end
  -- (1.6.3) the game's own step, but never into a door or a cave from behind
  -- it (lib/flight): a door or a cave is no way down
  local function innerTry(dir, ...)
    local F = V.flight
    if dir == "down" and F and not Player.moving
       and F.behindEntrance(Player.cellX, Player.cellY, Player.cellX, Player.cellY + 1) then
      Player.facing = dir
      return "blocked", "tile"
    end
    return gameTry(dir, ...)
  end

  local Collision = optional("src.core.game3.collision")
  local MapMod = optional("src.core.game3.map")
  local ForcedMovement = optional("src.core.game3.forced_movement")

  local stepper = C.newStepper()
  local pendingHeading = nil      -- staircase path only: set around one update
  local body = nil                -- the one continuous foot body
  local seam = nil                -- a map-connection step the body rides
  local followHint = C.newFollowHint()  -- the follower's step length (lib/core)

  -- the player's true centre, for the free follower (lib/follow): the free
  -- body's exact spot while it owns the player, else the engine's pixels
  V.playerCenter = function()
    if not (tonumber(Player.px) and tonumber(Player.py)) then return nil end
    local b = body
    if b and not Player.moving and Player.px == b.lastPx and Player.py == b.lastPy then
      return b.x, b.z
    end
    return Player.px + 8, Player.py + 8
  end

  -- a map connection crossed: the free follower carries its trail over
  local function seamCrossed(result)
    if result == "connection" then V.seamSerial = (V.seamSerial or 0) + 1 end
  end

  local function enabled()
    return V.option("enabled", true) ~= false
  end

  -- one options table, refilled per call (C.heading is done with it on
  -- return), instead of a new one every frame
  local headingOpts = {}
  local function headingOf(input)
    headingOpts.analog = V.option("analog", true) ~= false
    headingOpts.diagonals = V.option("diagonals", true) ~= false
    headingOpts.facing = Player.facing
    return C.heading(input, headingOpts)
  end

  local function currentMap()
    return MapMod and MapMod.current or nil
  end

  -- ---- direction proxies ---------------------------------------------------

  -- a pad that answers true for exactly one direction and defers everything
  -- else to the real input (A/B/run/bike/Start reads pass straight through)
  local function assertDir(input, dir)
    local proxy = setmetatable({}, { __index = input })
    for _, method in ipairs({ "isDown", "wasPressed" }) do
      local real = input[method]
      if real then
        proxy[method] = function(_, key)
          if DIRS[key] then return key == dir end
          return real(input, key)
        end
      end
    end
    return proxy
  end

  -- a pad with every direction off; onPoll fires when native asks about one,
  -- which is how a frame learns that native got past all its gates
  local function blankDirs(input, onPoll)
    local proxy = setmetatable({}, { __index = input })
    for _, method in ipairs({ "isDown", "wasPressed" }) do
      local real = input[method]
      if real then
        proxy[method] = function(_, key)
          if DIRS[key] then
            if onPoll then onPoll() end
            return false
          end
          return real(input, key)
        end
      end
    end
    return proxy
  end

  -- the real pad, unchanged, that reports when native asks about a direction
  local function spyDirs(input, onPoll)
    local proxy = setmetatable({}, { __index = input })
    for _, method in ipairs({ "isDown", "wasPressed" }) do
      local real = input[method]
      if real then
        proxy[method] = function(_, key)
          if DIRS[key] and onPoll then onPoll() end
          return real(input, key)
        end
      end
    end
    return proxy
  end

  -- the free walk drives this frame: the smooth scroll may split the world
  -- pass around the player's sprite
  local function markDriven()
    V.layerSerial = (V.layerSerial or 0) + 1
  end

  -- ---- the foot body -------------------------------------------------------

  local function setSubpixel(x, y)
    if V.subpixel then V.subpixel.x, V.subpixel.y = x, y end
  end

  -- whole pixels to the engine (crisp tiles, the camera's own floor); the
  -- fraction the rounding drops goes to the smooth scroll (lib/smoothscroll)
  local function write(b)
    Player.px = math.floor(b.x - 8 + 0.5)
    Player.py = math.floor(b.z - 8 + 0.5)
    b.lastPx, b.lastPy = Player.px, Player.py
    setSubpixel((b.x - 8) - Player.px, (b.z - 8) - Player.py)
  end

  -- release the body. With snap, an idle player standing off-grid is put back
  -- on its cell's origin so a native step starts from where it expects to.
  local function dropBody(snap)
    local b = body
    body = nil
    setSubpixel(0, 0)
    if b and snap and not Player.moving
       and Player.px == b.lastPx and Player.py == b.lastPy then
      Player.px, Player.py = Player.cellX * CELL, Player.cellY * CELL
    end
  end

  -- Reconcile the body with whatever native did this frame. Returns the body,
  -- or nil when the player is mid-step in a way the body does not own.
  local function sync()
    local map = currentMap()
    local b = body
    if b and b.map ~= map then dropBody(false); b = nil end
    if b and b.pending then
      if Player.moving then return nil end            -- not landed yet
      local q = b.pending
      b.pending = nil
      if Player.cellX ~= q.x or Player.cellY ~= q.y
         or Player.px ~= Player.cellX * CELL or Player.py ~= Player.cellY * CELL then
        dropBody(false); b = nil                       -- something else moved us
      else
        write(b)                                       -- native landed: resume
      end
    elseif b and (Player.px ~= b.lastPx or Player.py ~= b.lastPy) then
      dropBody(false); b = nil                         -- warp, script, teleport
    end
    if not b then
      if Player.moving then return nil end
      b = { map = map, x = Player.px + 8, z = Player.py + 8,
        lastPx = Player.px, lastPy = Player.py, clock = 0, cooldown = 0 }
      body = b
    end
    return b
  end

  -- A cell the engine would let the player into but must move them through
  -- itself, on its own grid: ice, currents, spinners, slides, waterfalls,
  -- muddy slopes and cracked floors ("forced"), and dry land seen from the
  -- water ("dismount": the hop off the surf blob). The free body treats them
  -- as a wall; a firm push hands the step to the engine.
  -- ---- the bicycle (1.6.0) ------------------------------------------------
  --
  -- It rides free, as the feet do: any direction, at the bicycle's own speed.
  -- FireRed and LeafGreen have the one; Ruby, Sapphire and Emerald's Mach Bike
  -- gathers speed as it goes and rolls on when let go, their Acro Bike keeps a
  -- steady one. What those two are for stays the game's own, tile by tile
  -- (src/core/game3/bike/rse.lua): the rails, the bumpy and muddy slopes and the
  -- cracked floors, and every trick the Acro Bike does on B. Coming to one of
  -- those the bicycle lines up with the tile and the game takes it from there,
  -- with the speed it came with; off it again, it rides free.
  local BikeMod = optional("src.core.game3.bike")
  local function rseBike()
    if not (BikeMod and type(BikeMod.rse) == "function") then return nil end
    local ok, R = pcall(BikeMod.rse)
    return ok and type(R) == "table" and R or nil
  end
  local bike = { level = 0, dist = 0, coast = 0, hx = 0, hz = 0, native = false, own = false }
  local function bikeReset()
    bike.level, bike.dist, bike.coast = 0, 0, 0
  end
  -- a tile the Mach or the Acro Bike has its own way over
  local function trickTile(cx, cy)
    local R = rseBike()
    if not (R and Player.biking and type(Collision.behavior) == "function") then return false end
    local ok, beh = pcall(Collision.behavior, cx, cy)
    if not ok or beh == nil then return false end
    if type(R.acroCollision) == "function" and (tonumber(R.acroCollision(beh)) or 0) ~= 0 then return true end
    return (Collision.isMuddySlope and Collision.isMuddySlope(beh))
      or (Collision.isBumpySlope and Collision.isBumpySlope(beh))
      or (Collision.isCrackedFloor and Collision.isCrackedFloor(beh)) or false
  end
  -- Cycling Road's hill (FireRed / LeafGreen): it rolls you down
  local function onHill()
    if rseBike() or not Player.biking or type(Collision.behavior) ~= "function" then return false end
    local ok, beh = pcall(Collision.behavior, Player.cellX, Player.cellY)
    return ok and beh ~= nil and type(Collision.isCyclingRoadPullDown) == "function"
      and Collision.isCyclingRoadPullDown(beh) == true
  end

  local function specialCell(cx, cy)
    if trickTile(cx, cy) then return "forced" end
    if ForcedMovement and type(ForcedMovement.isForcedMovementTile) == "function"
       and type(Collision.behavior) == "function" then
      local okB, beh = pcall(Collision.behavior, cx, cy)
      if okB and beh ~= nil then
        local okF, forced = pcall(ForcedMovement.isForcedMovementTile, beh)
        if okF and forced then return "forced" end
      end
    end
    if Player.surfing and not Player.underwater
       and type(Collision.isSurfDismount) == "function" then
      local ok, d = pcall(Collision.isSurfDismount, cx, cy, Player.currentElevation)
      if ok and d then return "dismount" end
    end
    return nil
  end

  -- can the engine let the body into cell (cx, cy)? nil = yes, else the reason.
  -- A diagonal cell must be reachable by both of its cardinal approaches, so a
  -- blocked corner is never cut and one-way tiles are respected.
  -- one cardinal approach from (ax, ay) into (bx, by), as the engine judges
  -- it (named, with game passed in, so no closure per cell checked)
  local function hop(game, ax, ay, bx, by)
    local dir = (bx > ax and "right") or (bx < ax and "left")
      or (by > ay and "down") or "up"
    local ok, ent, why = pcall(Collision.canEnter, game, bx, by, {
      fromX = ax, fromY = ay, dir = dir,
      surfing = Player.surfing or Player.underwater,
      elevation = Player.currentElevation,
    })
    if not ok then return "tile" end
    if ent and Player.biking then
      -- ground no Mach or Acro Bike is ridden on (long grass, Pacifidlog's logs)
      local R = rseBike()
      if R and type(R.runningDisallowedByMetatile) == "function" then
        local okB, no = pcall(function() return R.runningDisallowedByMetatile(Collision.behavior(bx, by)) end)
        if okB and no then return "tile" end
      end
    end
    if ent then return specialCell(bx, by) end
    -- a diagonal's second leg starts from a cell beside the player, and a mod
    -- that lets the PLAYER through (GameShark's WALL WALK: steps from the
    -- player's own cell only) says no to it there. Asked again from the
    -- player's cell: a mod's yes (it names a reason; the engine's own yes
    -- names none, so a corner the game refuses stays refused) lets it by.
    -- Never for someone standing there ("entity"): asked from the player's
    -- cell, Untamed Advanced counts that as touching its wild Pokemon.
    if why ~= "entity" and (ax ~= Player.cellX or ay ~= Player.cellY) then
      local ok2, ent2, why2 = pcall(Collision.canEnter, game, bx, by, {
        fromX = Player.cellX, fromY = Player.cellY, dir = dir,
        surfing = Player.surfing or Player.underwater,
        elevation = Player.currentElevation,
      })
      if ok2 and ent2 and why2 ~= nil then return specialCell(bx, by) end
    end
    return why or "tile"
  end

  local function blockedCell(game, cx, cy)
    if not Collision or type(Collision.canEnter) ~= "function" then return "tile" end
    local fx, fy = Player.cellX, Player.cellY
    if cx == fx and cy == fy then return nil end
    if V.flight and V.flight.behindEntrance(fx, fy, cx, cy) then return "tile" end   -- (1.6.3)
    if cx ~= fx and cy ~= fy then
      return hop(game, fx, fy, cx, fy) or hop(game, cx, fy, cx, cy)
        or hop(game, fx, fy, fx, cy) or hop(game, fx, cy, cx, cy)
    end
    return hop(game, fx, fy, cx, cy)
  end

  -- for the free follower stepping round to the player's back (lib/trail):
  -- the way the player faces, and whether a cell is open by its tiles alone
  -- (bounds, walkable or water as the player is, elevation). Never
  -- Collision.canEnter: follower mods hook its entity check, and a look
  -- must never bump a wild Pokemon into a battle.
  V.playerFacing = function() return Player.facing end
  V.cellOpen = function(cx, cy)
    if not Collision then return false end
    if cx == Player.cellX and cy == Player.cellY then return true end
    if type(Collision.inBounds) == "function" and not Collision.inBounds(cx, cy) then return false end
    local onWater = Player.surfing or Player.underwater
    if onWater then
      if not (type(Collision.isWater) == "function" and Collision.isWater(cx, cy)) then return false end
    elseif not (type(Collision.isWalkable) == "function" and Collision.isWalkable(cx, cy)) then
      return false
    end
    if not onWater and type(Collision.elevationMismatchOn) == "function" then
      local mismatch = Collision.elevationMismatchOn(Collision._mapDef, Player.currentElevation, cx, cy)
      if mismatch then return false end
    end
    return true
  end

  -- the engine's own frame count for an ordinary step (walk 16, running shoes
  -- 8, then any movement.speed mod hook on top)
  local function framesFor(run, game, dir, input)
    if type(Player.ordinaryStepFrames) == "function" then
      local ok, f = pcall(Player.ordinaryStepFrames, run, game, dir, input)
      if ok and tonumber(f) then return math.max(1, tonumber(f)) end
    end
    return run and 8 or 16
  end

  -- the bicycle's frames for a cell, by what it is, how fast it's going and the
  -- hill it's on, then any movement.speed mod's word
  local SpeedHooks = nil
  local function bikeFramesFor(game, input, hx, hz)
    local R = rseBike()
    local frames
    if R then
      if Player.bikeType == "acro" then frames = R.FRAMES and R.FRAMES.FAST_2 or 6
      else frames = R.MACH_STEP_FRAMES and R.MACH_STEP_FRAMES[bike.level] or 16 end
    elseif bike.hill then
      -- (its own numbers: down it at full speed, any other way at a walk, and
      -- at a walk with the brake, B, held)
      local brake = type(input.isDown) == "function" and input:isDown("b")
      frames = (hz > 0.38 and not brake) and 4 or 16
    else
      frames = 4
    end
    if SpeedHooks == nil then SpeedHooks = optional("src.mods.Runtime") or false end
    if SpeedHooks and type(SpeedHooks.call) == "function" and type(SpeedHooks.wantsHook) == "function"
       and SpeedHooks.wantsHook("movement.speed") then
      local dir = C.cardinal(hx, hz)
      local ok, f = pcall(SpeedHooks.call, "movement.speed", function(v) return v end, frames, {
        onBike = true, slope = bike.hill and dir ~= "down" or false, dir = dir, surfing = false, player = Player,
        input = input, save = game and game.save, running = false, underwater = false })
      f = ok and tonumber(f) or nil
      if f and f == f and f > 0 and f < math.huge then frames = f end
    end
    return math.max(1, frames)
  end

  local function wantsRun(input)
    if not (input and type(input.isDown) == "function" and input:isDown("b")) then
      return false
    end
    if type(Player.canDash) ~= "function" then return false end
    local ok, can = pcall(Player.canDash)
    return ok and can == true
  end

  -- Ask native tryMove for a step in `dir`.
  --   "ordinary"  a plain one-cell step began (the body's to finish)
  --   "special"   a ledge / stairs / warp / connection / push began or fired
  --   nil         refused (wall bump, turn latch, busy): nothing started
  local ourTry = nil   -- this arm's Player.tryMove (set where it is made, below)
  local function attempt(game, dir, run, input)
    -- tryMove turns the player to the step's cardinal. On a diagonal the body
    -- crosses cell lines on alternating axes, so letting that stand would flip
    -- the sprite between its two sides on every crossing. The sprite's facing
    -- is the heading's (sticky, like Gen 1 and 2); it is restored after any
    -- plain step or refusal and left to the engine only for a special move.
    local facing = Player.facing
    Player.facing = dir
    Player.turnArmed = false
    local result = innerTry(dir, game, run, input)
    -- the free walk found the cell open (Collision.canEnter, which mods wrap)
    -- but the game's own step refused it: a mod that wrapped Player.tryMove
    -- after us (GameShark's WALL WALK: its own forced step through anything
    -- the step itself refuses) has its say, once
    if result == "blocked" and not Player.moving and ourTry ~= nil
       and type(Player.tryMove) == "function" and Player.tryMove ~= ourTry then
      result = Player.tryMove(dir, game, run, input)
    end
    seamCrossed(result)
    local ordinary = result == "step" and Player.moving and not Player.jumping
       and (not Player.biking or bike.own) and not Player.dismounting
       and math.abs((Player.targetX or 0) - Player.cellX)
         + math.abs((Player.targetY or 0) - Player.cellY) == 1
    if ordinary then
      if not Player.facingLocked then Player.facing = facing end
      return "ordinary", result
    end
    if result and result ~= "blocked" and result ~= "turned" then
      return "special", result
    end
    if not Player.facingLocked then Player.facing = facing end
    return nil, result
  end

  -- a started ordinary step: prime it to land on the next tick, where native's
  -- finishStep does the real landing work, and keep the body's px meanwhile
  local function commit(b, x, z, moved)
    b.x, b.z = x, z
    b.clock = b.clock + moved * b.animRate
    b.moving = true
    b.pending = { x = Player.targetX, y = Player.targetY }
    Player.progress = math.max(0, (Player.stepFrames or 16) - 1)
    write(b)
  end

  -- ---- the seam: a map-connection step keeps the body's line -------------
  --
  -- The engine crosses a map edge by loading the next map and parking the
  -- player one cell before the landing cell, mid-step, on the grid. The body
  -- was off the grid line, so riding that step as-is put the sprite back on
  -- a gridline the moment the route began. The seam keeps the body's
  -- sideways offset on the player for the whole step (and its fraction on
  -- the smooth scroll), starts the step where the body already stood along
  -- it, and rebuilds the body on landing at the same offset.
  local function sideways(dir) return dir == "left" or dir == "right" end

  local function applySeam(game)
    local s = seam
    if not s then return end
    if Player.moving then
      if Player.targetX ~= s.tx or Player.targetY ~= s.ty then seam = nil; return end
      local whole = math.floor(s.perp + 0.5)
      if sideways(s.dir) then
        Player.py = Player.cellY * CELL + whole
        setSubpixel(0, s.perp - whole)
      else
        Player.px = Player.cellX * CELL + whole
        setSubpixel(s.perp - whole, 0)
      end
      markDriven()
      return
    end
    seam = nil
    if Player.cellX ~= s.tx or Player.cellY ~= s.ty then setSubpixel(0, 0); return end
    -- land at the same sideways offset, unless the new map walls that side
    -- in closer than the body's radius allows
    local perp = s.perp
    local limit = CELL / 2 - RADIUS - C.EPS
    if math.abs(perp) > limit then
      local side = perp > 0 and 1 or -1
      local nx, ny = Player.cellX, Player.cellY
      if sideways(s.dir) then ny = ny + side else nx = nx + side end
      if blockedCell(game, nx, ny) then perp = side * limit end
    end
    local x, z = Player.cellX * CELL + 8, Player.cellY * CELL + 8
    if sideways(s.dir) then z = z + perp else x = x + perp end
    body = { map = currentMap(), x = x, z = z, clock = 0, cooldown = 0 }
    write(body)
    markDriven()
  end

  -- A firm push into a wall: ask native once so its own verbs (ledge hop,
  -- connection, boulder push, forced tiles, the hop off the surf blob, the
  -- collision sound) answer. A move the engine carries on its own grid first
  -- lines the body up with the cell (a glide, never a jump), and the engine's
  -- step then starts where the body already stands along it.
  local LINE_UP_SIDEWAYS = 0.38   -- a heading this far off the push only slides

  local function pushWall(game, b, dir, run, input, pace, hx, hz, sideBlocked)
    local dx = (dir == "right" and 1) or (dir == "left" and -1) or 0
    local dz = (dir == "down" and 1) or (dir == "up" and -1) or 0
    local why = blockedCell(game, Player.cellX + dx, Player.cellY + dz)
    if not why then return false end
    -- on a roof or a rock (lib/flight): its edge is a wall, nothing more
    if V.flight and V.flight.perched() then return false end
    -- a rail, a bumpy or muddy slope, a cracked floor: the bicycle's own code
    local trick = why == "forced" and trickTile(Player.cellX + dx, Player.cellY + dz)
    local ledge = false
    if why ~= "forced" and why ~= "dismount" and type(Collision.ledgeLanding) == "function" then
      local ok, lx = pcall(Collision.ledgeLanding, game, Player.cellX, Player.cellY, dir)
      ledge = ok and lx ~= nil
    end
    local cx, cz = Player.cellX * CELL + 8, Player.cellY * CELL + 8
    if why == "forced" or why == "dismount" or ledge then
      -- a heading that runs along the edge slides along it; only a push
      -- (nearly) straight in, or into a corner, takes the engine's move
      local side = math.abs((dx ~= 0) and (hz or 0) or (hx or 0))
      -- (1.5.0) the hop off the water takes any push that leans into the
      -- land, as Gold / Silver / Crystal's and Red / Blue / Yellow's shore does
      local lean = (why == "dismount") and 0.8 or LINE_UP_SIDEWAYS
      if side > lean and not sideBlocked then return false end
      local off = (dx ~= 0) and (cz - b.z) or (cx - b.x)
      local step = math.min(math.abs(off), pace or 1)
      if dx ~= 0 then b.z = b.z + (off > 0 and step or -step)
      else b.x = b.x + (off > 0 and step or -step) end
      if step > 0 then
        b.moving = true
        b.clock = b.clock + step * (b.animRate or 1)
        write(b)
      end
      if math.abs(off) - step > 0.05 then return false end
      if dx ~= 0 then b.z = cz else b.x = cx end
    end
    local along = (dx ~= 0) and (b.x - cx) * dx or (b.z - cz) * dz
    local perp = (dx ~= 0) and (b.z - cz) or (b.x - cx)
    if trick then
      dropBody(false)
      bike.native, bike.along, bike.alongDir = true, math.max(0, along), dir
      return true
    end
    b.cooldown = PUSH_COOLDOWN
    local kind, result = attempt(game, dir, run, input)
    if kind == nil then
      if Player.action and type(Player.cancelAction) == "function" then
        Player.cancelAction()
      end
      return false
    end
    dropBody(false)       -- native took it (special, or admitted what we refused)
    if Player.moving then
      -- start the engine's step (or hop) where the body already stood along
      -- it, so it never steps back to the cell's edge first
      local frames = Player.stepFrames or 16
      local span = math.max(1, math.abs((Player.targetX or Player.cellX) - Player.cellX),
        math.abs((Player.targetY or Player.cellY) - Player.cellY))
      if along > 0 then
        Player.progress = math.max(0, math.min(frames - 1,
          math.floor(along * frames / (CELL * span))))
        -- and draw it there this frame too (the engine's own interpolation)
        local adv = math.floor(Player.progress * CELL * span / frames)
        local sx = ((Player.targetX or Player.cellX) - Player.cellX) / span
        local sy = ((Player.targetY or Player.cellY) - Player.cellY) / span
        Player.px = Player.cellX * CELL + sx * adv
        Player.py = Player.cellY * CELL + sy * adv
      end
      if result == "connection" and not Player.jumping and not Player.dismounting then
        seam = { dir = dir, perp = perp, tx = Player.targetX, ty = Player.targetY }
        applySeam(game)
      end
    end
    return true, result
  end

  -- the slide's cell verdict, pointed at this frame's game by moveBody (the
  -- slide calls it synchronously): one function for the session
  local bGame = nil
  local function blocked(cx, cy) return blockedCell(bGame, cx, cy) end

  -- one free frame of motion for a synced, idle body
  local function moveBody(game, input, b, hx, hz)
    local biking = Player.biking == true
    local run = not biking and wantsRun(input)
    local frames
    if biking then frames = bikeFramesFor(game, input, hx, hz)
    else frames = framesFor(run, game, C.cardinal(hx, hz), input) end
    -- TRUE PACE: walking and the running shoes take their factors from the
    -- engine's own step length (lib/core); surf and dive (which this body
    -- also drives) never slow. The leg clock below runs on distance, so it
    -- slows with the body by itself.
    local foot = C.footFactor(V.option("truePace", false) == true,
      not (Player.surfing or Player.underwater or biking), frames)
    -- RIDE (1.2.1): on the follower's back, 5.3 tiles a second, whatever the run
    if V.ridePace and not biking then foot = V.ridePace(frames, foot) end
    if Player.surfing and not Player.underwater then
      foot = C.surfPace(V.option("truePace", false) == true) / C.pace(frames)
    end
    local pace = C.pace(frames) * foot
    V.followPace, V.followNative = pace, C.pace(frames)
    b.moving = false
    b.run = run
    b.animRate = C.animRate(hx, hz)
    b.cooldown = math.max(0, (b.cooldown or 0) - 1)

    if not Player.facingLocked then
      Player.facing = C.quantise(hx, hz, Player.facing, C.TIE)
    end

    bGame = game
    local dx, dz = hx * pace, hz * pace
    local ox, oz = b.x, b.z

    -- x axis
    local started = false           -- a native step began this frame
    local nx, hitX = C.slideX(b.x, b.z, dx, RADIUS, blocked)
    if foot ~= 1 then nx = C.tidy(nx) end
    if math.floor(nx / CELL) ~= Player.cellX then
      local dir = nx > b.x and "right" or "left"
      local kind = attempt(game, dir, run, input)
      if kind == "special" then
        dropBody(false)
        return
      elseif kind == "ordinary" then
        started = true
      else
        nx = b.x                    -- refused: hold the line
      end
    end
    b.x = nx

    -- z axis, from the x the body now has. One native step per frame: if x
    -- started one, z keeps its motion (under a pixel past its line) and the
    -- next frame's landing lets its own crossing start, so no speed is lost.
    local nz, hitZ = C.slideZ(b.x, b.z, dz, RADIUS, blocked)
    if foot ~= 1 then nz = C.tidy(nz) end
    if math.floor(nz / CELL) ~= Player.cellY then
      if not started then
        local dir = nz > b.z and "down" or "up"
        local kind = attempt(game, dir, run, input)
        if kind == "special" then
          dropBody(false)
          return
        elseif kind == "ordinary" then
          started = true
        else
          nz = b.z
        end
      end
    end
    b.z = nz

    if started then
      commit(b, b.x, b.z, math.sqrt((b.x - ox) ^ 2 + (b.z - oz) ^ 2))
      -- frames until the body enters its next cell, for the follower's step
      C.setFollowHint(followHint, b.x, b.z, b.x - ox, b.z - oz)
      return
    end

    -- the walk cycle follows the ground actually covered (Euclidean, not the sum
    -- of the two axes, which ran a diagonal's legs 1.41x fast), scaled by the
    -- diagonal cadence rate
    local moved = math.sqrt((b.x - ox) ^ 2 + (b.z - oz) ^ 2)
    b.moving = moved > 1e-6
    if b.moving then b.clock = b.clock + moved * b.animRate end
    write(b)
    C.setFollowHint(followHint, b.x, b.z, b.x - ox, b.z - oz)

    -- a firm push: the heading leans on the wall the body is stopped by
    if b.cooldown == 0 then
      local dir, comp
      if hitX and (not hitZ or math.abs(dx) >= math.abs(dz)) then
        dir, comp = dx > 0 and "right" or "left", math.abs(hx)
      elseif hitZ then
        dir, comp = dz > 0 and "down" or "up", math.abs(hz)
      end
      if dir and comp >= PUSH_COMPONENT then
        local sideHit
        if dir == "right" or dir == "left" then sideHit = hitZ else sideHit = hitX end
        pushWall(game, b, dir, run, input, pace, hx, hz, sideHit ~= nil)
      end
    end
  end

  -- ---- the foot frame ------------------------------------------------------

  -- the free body walks, runs, surfs, dives and (1.6.0) cycles; the hops on
  -- and off the surf blob and over ledges stay native
  local function footMode()
    return not (Player.surfHopping or Player.dismounting or Player.jumping)
  end

  local function footFrame(game, input, hx, hz)
    local polled = false
    local function onPoll() polled = true end
    local feed
    if hx then feed = blankDirs(input, onPoll) else feed = spyDirs(input, onPoll) end
    local result = innerUpdate(game, feed)

    -- riding a map-connection step: keep the body's line, nothing else
    if seam then
      applySeam(game)
      return result
    end

    if not hx then
      -- nothing held: native ran the real pad. A body that was landing resumes.
      if body then
        body.moving = false
        if body.pending then sync() end
        if polled and not Player.moving and body then markDriven() end
      end
      return result
    end

    -- native did not reach the pad (menu, script, warp, sight check) or a step
    -- or an action owns the player: the body rests, or yields to a foreign move
    if not polled or Player.moving or Player.action or Player.boulderPush then
      if body then
        body.moving = false
        if Player.moving and not body.pending then dropBody(false) end
      end
      return result
    end

    local b = sync()
    if not b then return result end
    moveBody(game, input, b, hx, hz)
    if body and not Player.moving then markDriven() end
    -- (1.6.2) up on a roof: never held there by what is under it
    if V.flight and V.flight.perched() then V.try("gen3.perch_tick", V.flight.perchTick, input) end
    return result
  end

  -- ---- the staircase path (the bicycle's own tiles, hops) ------------------

  local headingPair = {}   -- the staircase heading, refilled per frame
  local function stairFrame(game, input, hx, hz)
    headingPair[1], headingPair[2] = hx, hz
    pendingHeading = headingPair
    -- assert the dominant cardinal so dirs_from_input returns non-nil (stick
    -- included) and native reaches tryMove; tryMove swaps in the stepper's dir
    local result = innerUpdate(game, assertDir(input, C.cardinal(hx, hz)))
    pendingHeading = nil   -- consumed; never steer outside this frame
    return result
  end

  -- ---- the bicycle's frame ---------------------------------------------------

  -- FireRed's hill rolls the bicycle down from inside the game's own update:
  -- not while the free ride does it
  if type(Player.cyclingRoadPull) == "function" and not Player.freeRoamPullHook then
    local pull = Player.cyclingRoadPull
    Player.cyclingRoadPull = function(...)
      if bike.own or (V.flight and V.flight.airborne()) then return false end
      return pull(...)
    end
    Player.freeRoamPullHook = true
  end

  -- the pad with B newly pressed (the press that found the bicycle between tiles)
  local function pressB(input)
    local real = input.wasPressed
    if type(real) ~= "function" then return input end
    return setmetatable({ wasPressed = function(_, k) return k == "b" or real(input, k) end,
      isDown = function(_, k) return input:isDown(k) end }, { __index = input })
  end

  -- must the game's own bicycle code have this frame?
  local function bikeNative(input, hx, hz)
    local R = rseBike()
    if not R then bike.native = false return false end
    if trickTile(Player.cellX, Player.cellY) then bike.native = true return true end
    local S = R.state
    if Player.bikeType == "acro" and type(S) == "table" then
      local held = type(input.isDown) == "function" and input:isDown("b")
      if held or (S.acroState or 0) ~= 0 or Player.acroAnim or Player.facingLocked then
        bike.native = true
        return true
      end
    end
    if bike.native then
      if Player.moving or Player.action then return true end
      -- off the tile: free again, unless another is straight ahead
      local dir = hx and C.cardinal(hx, hz) or nil
      local d = dir and ({ up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } })[dir]
      if d and bike.along == nil and not trickTile(Player.cellX + d[1], Player.cellY + d[2]) then
        bike.native = false
      elseif not d then
        -- (rolling to a stop: the game's own roll, to its end)
        bike.native = (tonumber(S and S.speed) or 0) > 0
      end
    end
    return bike.native
  end

  -- the Mach Bike's speed as the game keeps it, for what asks it (its slopes)
  local function machTell(R, moving)
    local S = R and R.state
    if type(S) ~= "table" or Player.bikeType == "acro" then return end
    S.frameCounter = bike.level
    S.speed = moving and (bike.level + math.floor(bike.level / 2)) or 0
    S.running = moving and 2 or 0
  end

  local function bikeFrame(game, input, hx, hz)
    local R = rseBike()
    local S = R and R.state
    bike.hill = onHill()
    if bikeNative(input, hx, hz) then
      bike.own = false
      if type(input.wasPressed) == "function" and input:wasPressed("b") then bike.pressed = true end
      if body and not Player.moving then
        -- between tiles: on to the middle of this one first
        local polled = false
        local result = innerUpdate(game, blankDirs(setmetatable({ isDown = function(_, k)
          return k ~= "b" and input:isDown(k) end, wasPressed = function(_, k)
          return k ~= "b" and type(input.wasPressed) == "function" and input:wasPressed(k) end },
          { __index = input }), function() polled = true end))
        local b = polled and sync() or nil
        if b then
          local cx, cz = Player.cellX * CELL + 8, Player.cellY * CELL + 8
          local ox, oz = cx - b.x, cz - b.z
          local d = math.sqrt(ox * ox + oz * oz)
          if d <= 3 then
            b.x, b.z = cx, cz
            write(b)
            dropBody(true)
          else
            b.x, b.z = b.x + ox / d * 3, b.z + oz / d * 3
            b.moving = true
            b.clock = b.clock + 3
            write(b)
          end
          markDriven()
        end
        return result
      end
      local pad = input
      if bike.pressed then pad, bike.pressed = pressB(input), nil end
      local wasMoving = Player.moving
      local result
      if hx then result = stairFrame(game, pad, hx, hz) else result = innerUpdate(game, pad) end
      -- (its first step starts where the bicycle already was along it)
      if bike.along and Player.moving and not wasMoving then
        local f = Player.stepFrames or 16
        if not Player.jumping then
          Player.progress = math.max(Player.progress or 0, math.min(f - 1, math.floor(bike.along * f / CELL)))
        end
        bike.along = nil
      elseif bike.along and not Player.moving then
        bike.wait = (bike.wait or 0) + 1
        if bike.wait > 4 then bike.along, bike.wait = nil, nil end
      end
      if type(S) == "table" and Player.bikeType ~= "acro" then
        bike.level = math.max(0, math.min(2, tonumber(S.frameCounter) or 0))
        bike.dist, bike.coast = 0, 0
      end
      return result
    end
    bike.along, bike.wait, bike.pressed = nil, nil, nil

    local mach = R ~= nil and Player.bikeType ~= "acro"
    local braking = type(input.isDown) == "function" and input:isDown("b")
    local gx, gz = hx, hz
    if gx then
      -- thrown round to go back: it starts again from nothing
      if mach and gx * bike.hx + gz * bike.hz < -0.2 then bikeReset() end
      bike.hx, bike.hz, bike.coast = gx, gz, 0
    elseif bike.hill and not braking then
      gx, gz = 0, 1
    elseif mach and bike.level > 0 then
      -- let go: it rolls on, slower by the tile
      gx, gz = bike.hx, bike.hz
    end
    local before = body
    local x0, z0 = V.playerCenter()
    local seam0 = V.seamSerial
    bike.own = true
    -- (the game's own Mach Bike rolls on by itself: at a stand, as far as it
    -- knows, while the free ride has it; its Acro Bike goes on reading the
    -- real pad, for the tricks that begin with one)
    local keep = nil
    if type(S) == "table" then
      keep = S.frameCounter
      S.frameCounter, S.speed = 0, 0
    end
    bike.pad = gx and assertDir(input, C.cardinal(gx, gz)) or input
    local ok, result = pcall(footFrame, game, input, gx, gz)
    bike.own, bike.pad = false, nil
    if not ok then error(result, 0) end
    local x1, z1 = V.playerCenter()
    if mach then
      local moved = 0
      if before and body and x0 and x1 and seam0 == V.seamSerial then
        moved = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2)
      end
      if not Player.biking then
        bikeReset()
      elseif gx and moved > 0.01 then
        bike.still = 0
        bike.dist = bike.dist + moved
        if bike.dist >= CELL then
          bike.dist = bike.dist - CELL
          if hx then bike.level = math.min(2, bike.level + 1) else bike.level = math.max(0, bike.level - 1) end
        end
      elseif Player.moving == false and body and not bike.native then
        -- against a wall (one landing frame is not a wall)
        bike.still = (bike.still or 0) + 1
        if bike.still > 2 then bikeReset() end
      end
      machTell(R, gx ~= nil and bike.still == 0)
    elseif keep then
      S.frameCounter = keep
    end
    return result
  end

  do
    local R = rseBike()
    if R and type(R.historyUpdate) == "function" and not R.freeRoamHistoryHook then
      local history = R.historyUpdate
      R.historyUpdate = function(input) return history(bike.pad or input) end
      R.freeRoamHistoryHook = true
    end
  end

  -- ---- FLIGHT (lib/flight): the Gen 3 adapter --------------------------------
  --
  -- The flight body is the foot body (body / write). Map edges are crossed
  -- with Collision.scriptConnection -- the engine's own CameraMove: the
  -- connected map loads and the player stays on the spot, with no step, so
  -- nothing lands (no trainer sight, coord event, warp or wild encounter).
  local F = V.flight
  local liveGame = nil
  local Objects = optional("src.core.game3.objects")
  local FieldEffects3 = optional("src.core.game3.field_effects")
  local lifted = nil          -- the player's draw priority before takeoff
  local lastFly = nil         -- the game's own FLY verdict (MAP runs it)

  local function audio() return optional("src.core.game3.audio") end

  local Arm = {}
  Arm.center = function() return V.playerCenter() end
  Arm.cell = function() return Player.cellX, Player.cellY end
  Arm.facing = function() return Player.facing end
  -- (1.3.4) a line in the water; the fishing frames hold their own rod
  Arm.cast = function()
    if not Player.fishing then return nil end
    local d = ({ down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } })[Player.facing] or { 0, 1 }
    return { facing = Player.facing, art = true, cx = Player.cellX + d[1], cy = Player.cellY + d[2] }
  end
  Arm.mapKey = function() return currentMap() end
  -- (lib/places) the map's type: 1-3 town / city / route, 4 underground,
  -- 8 indoor, 9 secret base, ...
  Arm.mapClass = function()
    local def = MapMod and type(MapMod.currentDef) == "function" and MapMod.currentDef() or nil
    return def and tonumber(def.mapType) or nil
  end
  Arm.inBounds = function(cx, cy)
    return Collision ~= nil and type(Collision.inBounds) == "function"
      and Collision.inBounds(cx, cy) == true
  end
  -- walkable land (not water, not a wall, ledge or roof), no forced tile,
  -- nobody standing there
  -- A tile ruled by its own collision and metatile behaviour alone, never by
  -- a list of places, so a mod's new map lands the same way: walkable (no
  -- wall, roof or ledge), not water or a waterfall, not a warp or a door,
  -- not ice or a cracked floor, not a tile that moves the player itself.
  -- Plus nobody standing there.
  -- (doors and cave mouths are the warps outdoors; the engine's wider warp
  -- set also counts walkable ocean bridges, so it is not used here)
  local SLOPES = { [0xD0] = true, [0xD1] = true }
  local perchFamily   -- (below)
  local BEHAVIOUR_REFUSE = { "isWarpDoor", "isNonAnimDoor", "isWaterfall",
    "isIce", "isThinIce", "isCrackedIce", "isCrackedFloor", "isCrackedFloorHole", "isSpinTile",
    "isSecretBaseJumpMat" }
  -- (1.3.4) Hoenn's bridges. A deck cell carries elevation 15 ("keep the
  -- one you came with"), so someone set down on it has to be given the deck's
  -- own; and a bridge's cells at elevation 1 are its underside, for surfers
  local BRIDGES = {}
  for _, name in ipairs({ "BRIDGE_OVER_OCEAN", "BRIDGE_OVER_POND_LOW", "BRIDGE_OVER_POND_MED",
    "BRIDGE_OVER_POND_HIGH", "BRIDGE_OVER_POND_MED_EDGE_1", "BRIDGE_OVER_POND_MED_EDGE_2",
    "BRIDGE_OVER_POND_HIGH_EDGE_1", "BRIDGE_OVER_POND_HIGH_EDGE_2" }) do
    local MB = optional("src.core.game3.mb")
    local id = MB and type(MB.id) == "function" and MB.id(name)
    if id then BRIDGES[id] = true end
  end
  local function elevationAt(cx, cy)
    if not (Collision and type(Collision.elevationAt) == "function") then return nil end
    local ok, e = pcall(Collision.elevationAt, cx, cy)
    return ok and e or nil
  end
  -- the height a deck is walked at: the highest ground its run of elevation-15
  -- cells leads onto
  local DECK_CELLS = 256
  local function deckElevation(cx, cy)
    if elevationAt(cx, cy) ~= 15 then return nil end
    local queue, seen, best, i = { { cx, cy } }, { [cx .. "," .. cy] = true }, nil, 1
    while i <= #queue and i <= DECK_CELLS do
      local c = queue[i]
      i = i + 1
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local x, y = c[1] + d[1], c[2] + d[2]
        local key = x .. "," .. y
        if not seen[key] and Collision.isWalkable(x, y) then
          seen[key] = true
          local e = elevationAt(x, y)
          if e == 15 then
            queue[#queue + 1] = { x, y }
          elseif e and e > 1 and (not best or e > best) then
            best = e
          end
        end
      end
    end
    return best
  end
  local function setElevation(cx, cy)
    if type(Player.updateElevation) == "function" then
      V.try("gen3.flight_elevation", Player.updateElevation, cx, cy)
    end
    local deck = not Player.surfing and deckElevation(cx, cy)
    if deck then Player.currentElevation, Player.elevation = deck, deck end
  end

  Arm.landable = function(cx, cy)
    if not (Collision and type(Collision.isWalkable) == "function") then return false end
    if not Collision.isWalkable(cx, cy) then return false end
    if type(Collision.isWater) == "function" and Collision.isWater(cx, cy) then return false end
    if specialCell(cx, cy) == "forced" then return false end
    if type(Collision.behavior) == "function" then
      local okB, beh = pcall(Collision.behavior, cx, cy)
      if okB and beh ~= nil then
        if BRIDGES[beh] and elevationAt(cx, cy) == 1 then return false end
        for i = 1, #BEHAVIOUR_REFUSE do
          local f = Collision[BEHAVIOUR_REFUSE[i]]
          if type(f) == "function" then
            local okT, yes = pcall(f, beh)
            if okT and yes then return false end
          end
        end
        -- Hoenn's sandy and bumpy slopes (Route 111's, 115's, 119's, the
        -- Safari Zone's, Jagged Pass'): the game slides you down them, so
        -- no landing there (Ruby / Sapphire / Emerald's 0xD0 and 0xD1;
        -- FireRed / LeafGreen have none)
        if SLOPES[beh] then
          local fam = perchFamily and perchFamily() or nil
          if fam == "rs" or fam == "emerald" then return false end
        end
      end
    end
    if Objects and type(Objects.at) == "function" then
      local okO, obj = pcall(Objects.at, cx, cy)
      if okO and obj then return false end
    end
    return true
  end
  Arm.isPlayer = function() return false end   -- (Gen 3 has no movement.collision chain)

  -- ---- perches (lib/flight): whole roof cells and whole rock cells -----------
  --
  -- The GBA games mark no tile as a roof, so lib/perch_gba names the roof
  -- metatiles of every vanilla outdoor tileset (read from the disassemblies),
  -- and the small round rocks that sit whole in one cell. A tileset it does not
  -- know (a mod's own) is read by its shape instead: the cells of that
  -- tileset that cannot be walked on, joined to a door below them, above the
  -- door's own row and the wall row over it.
  local PerchData = nil
  local perchSets = {}
  perchFamily = function()
    local GV = optional("src.core.GameVersion")
    local id = GV and type(GV.get) == "function" and GV.get() or nil
    if id == "firered" or id == "leafgreen" then return "frlg", 640 end
    if id == "emerald" then return "emerald", 512 end
    if id == "ruby" or id == "sapphire" then return "rs", 512 end
    return nil
  end
  local function setOf(list)
    local set = perchSets[list]
    if set then return set end
    set = {}
    for _, id in ipairs(list) do set[id] = true end
    perchSets[list] = set
    return set
  end
  local function normTileset(name)
    return (tostring(name or ""):gsub("^gTileset_", ""):gsub("_", ""):lower())
  end
  -- the primary and secondary tileset names of a map's tileset pair (the
  -- engine's own registry, as lib/doors and void_fill read it)
  local pairCache = {}
  local function pairNames(pair)
    if type(pair) ~= "string" then return nil end
    local hit = pairCache[pair]
    if hit then return hit[1], hit[2] end
    local pri, sec
    -- (loaded by hand: a game started past the launcher hasn't loaded it, and
    -- every roof went unknown)
    local Versions = V.loaded("src.import.gba.versions")
    if type(Versions) == "table" then
      local okT, spec = pcall(function() return Versions.TILESET_PAIRS and Versions.TILESET_PAIRS[pair] end)
      if okT and type(spec) == "table" then pri, sec = spec.primary, spec.secondary end
    end
    if not pri then pri, sec = pair:match("^(.-)__(.+)$") end
    if not pri then return nil end
    pairCache[pair] = { normTileset(pri), normTileset(sec) }
    return pairCache[pair][1], pairCache[pair][2]
  end
  -- A tileset the lists do not know (a mod's own: new buildings, a new
  -- area, a whole region) is read from its art, as Gold / Silver / Crystal's
  -- maps are: a building is its wall with its roof on top.
  --  * Each metatile's art is cut into its 8x8 pieces (the native atlas'
  --    pixels, under and over layers: what the game draws), and a piece is
  --    known by its pixels, as the GBA tile it was drawn from.
  --  * The ground's own pieces (any cell that can be walked on) say nothing.
  --  * The wall's pieces are learned at the doors: the cells beside each
  --    door, and on along its row while they share a piece with the wall so
  --    far (a tree or fence beside a house shares none).
  --  * A cell at least half wall pieces is wall, and so is a sign or window
  --    set into a wall (a run of 4 at most, wall at both ends, the face under
  --    it); up each column, what stands on a wall and isn't wall is roof, 4
  --    rows deep at most (deeper is a tower's face).
  --  * Never a ledge of eave beside the building's own wall (2 cells at
  --    most), nor a cell the same metatile as plain ground-level terrain
  --    beside it (rocks, a cliff).
  -- Without the atlas (it isn't loaded), the plain shape rule: the cells of
  -- that tileset that can't be walked on, joined to a door, above the door's
  -- row and the wall row over it.
  local piecesCache = setmetatable({}, { __mode = "k" })
  local function piecesOf(ts, mid)
    local per = piecesCache[ts]
    if not per then
      per = {}
      piecesCache[ts] = per
    end
    local hit = per[mid]
    if hit ~= nil then return hit end
    hit = false
    local pos = ts.midToSlot and ts.midToSlot[mid]
    local blob = ts.idxBlob
    if type(pos) == "number" and type(blob) == "string" and #blob >= 12 then
      local list = {}
      local function cut(b, tag, skipBlank)
        if type(b) ~= "string" or #b < 12 then return end
        local count = b:byte(7) + b:byte(8) * 256
        local base = 13 + count * 2 + pos * 256
        if base + 255 > #b then return end
        for q = 0, 3 do
          local qx, qy = (q % 2) * 8, math.floor(q / 2) * 8
          local rows, blank = {}, true
          for r = 0, 7 do
            local at = base + (qy + r) * 16 + qx
            local row = b:sub(at, at + 7)
            if blank and row:find("[^%z]") then blank = false end
            rows[r + 1] = row
          end
          if not (skipBlank and blank) then list[#list + 1] = tag .. table.concat(rows) end
        end
      end
      cut(blob, "u", false)
      cut(ts.overBlob, "o", true)
      hit = list
    end
    per[mid] = hit
    return hit
  end
  local function nativeTileset(pair)
    local NT = V.loaded("src.core.game3.tileset_native")
    if not (type(NT) == "table" and type(NT.get) == "function" and type(pair) == "string") then return nil end
    local ok, ts = pcall(NT.get, pair)
    if ok and type(ts) == "table" and ts.midToSlot and type(ts.idxBlob) == "string" then return ts end
    return nil
  end
  local function artRoofs(w, h, layout, ts)
    local cells = {}
    local function isDoor(x, y)
      if x < 0 or y < 0 or x >= w or y >= h then return false end
      local okB, beh = pcall(Collision.behavior, x, y)
      return okB and beh ~= nil and Collision.isWarpDoor(beh) == true
    end
    local function midOf(x, y)
      if x < 0 or y < 0 or x >= w or y >= h then return nil end
      local okM, mid = pcall(layout.midAt, layout, x, y)
      return okM and mid or nil
    end
    local bldCache = {}
    local function bld(x, y)
      if x < 0 or y < 0 or x >= w or y >= h then return false end
      local key = y * 1024 + x
      local v = bldCache[key]
      if v == nil then
        v = not Collision.isWalkable(x, y) and not Collision.isWater(x, y) and not isDoor(x, y)
        bldCache[key] = v
      end
      return v
    end
    -- the ground's own pieces
    -- (and the backdrop: a piece in more than a quarter of the map's cells,
    -- such as Sootopolis' white rock under everything)
    local ground, freq = {}, {}
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local p = piecesOf(ts, midOf(x, y) or -1)
        if p then
          local walk = Collision.isWalkable(x, y)
          local seen = {}
          for _, k in ipairs(p) do
            if walk then ground[k] = true end
            if not seen[k] then seen[k] = true; freq[k] = (freq[k] or 0) + 1 end
          end
        end
      end
    end
    for k, n in pairs(freq) do if n * 4 > w * h then ground[k] = true end end
    local ownCache = {}
    local function own(x, y)
      local key = y * 1024 + x
      local o = ownCache[key]
      if o == nil then
        o = {}
        local p = piecesOf(ts, midOf(x, y) or -1)
        if p then for _, k in ipairs(p) do if not ground[k] then o[k] = true end end end
        ownCache[key] = o
      end
      return o
    end
    local function shares(a, set)
      for k in pairs(a) do if set[k] then return true end end
      return false
    end
    -- the wall's pieces, at the doors
    local wallP = {}
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        if isDoor(x, y) then
          local set, any = {}, false
          for st = -1, 1, 2 do
            if bld(x + st, y) then
              for k in pairs(own(x + st, y)) do set[k] = true; any = true end
            end
          end
          if any then
            for st = -1, 1, 2 do
              local xx, n = x + 2 * st, 0
              while bld(xx, y) and n < 10 and shares(own(xx, y), set) do
                for k in pairs(own(xx, y)) do set[k] = true end
                xx, n = xx + st, n + 1
              end
            end
            for k in pairs(set) do wallP[k] = true end
          end
        end
      end
    end
    local function hasW(x, y)
      if not bld(x, y) then return false end
      local n, m = 0, 0
      for k in pairs(own(x, y)) do
        n = n + 1
        if wallP[k] then m = m + 1 end
      end
      return n > 0 and m * 2 >= n
    end
    local function side(x, y, st)
      for k = 1, 4 do
        local xx = x + st * k
        if hasW(xx, y) then return k end
        if not bld(xx, y) then return nil end
      end
      return nil
    end
    local function wallKind(x, y)
      if isDoor(x, y) or hasW(x, y) then return "w" end
      if not bld(x, y) then return nil end
      local l, r = side(x, y, -1), side(x, y, 1)
      if l and r and l + r - 1 <= 4 and (isDoor(x, y + 1) or hasW(x, y + 1)) then return "w" end
      return nil
    end
    local run = {}
    local function flush()
      if #run <= 4 then for i = 1, #run do cells[run[i]] = true end end
      for i = #run, 1, -1 do run[i] = nil end
    end
    for x = 0, w - 1 do
      local state, below = nil, nil
      for y = h - 1, 0, -1 do
        if state ~= "roof" and #run > 0 then flush() end
        local mine = bld(x, y) and own(x, y) or nil
        if isDoor(x, y) then
          state, below = "wall", nil
        elseif not mine or next(mine) == nil then
          -- (a blocked cell of nothing but the ground's own art -- a rock
          -- face, an unseen wall -- is no part of a building)
          state, below = nil, nil
        elseif wallKind(x, y) == "w" or (state == "wall" and below and shares(mine, below)) then
          -- the wall goes on up while a cell shares a piece with the wall
          -- under it
          state, below = "wall", mine
        elseif state == "wall" or state == "roof" then
          run[#run + 1] = y * 1024 + x
          state, below = "roof", nil
        else
          state, below = nil, nil
        end
      end
      flush()
    end
    -- eaves beside the building's own wall
    local drop = {}
    for key in pairs(cells) do
      local x, y = key % 1024, math.floor(key / 1024)
      if not cells[key - 1] or x == 0 then
        local x1 = x
        while cells[y * 1024 + x1 + 1] do x1 = x1 + 1 end
        if x1 - x + 1 <= 2 and (wallKind(x - 1, y) == "w" or wallKind(x1 + 1, y) == "w") then
          for xx = x, x1 do drop[#drop + 1] = y * 1024 + xx end
        end
      end
    end
    for i = 1, #drop do cells[drop[i]] = nil end
    -- a single cell across is no roof (a cliff's top, a post)
    local lone = {}
    for key in pairs(cells) do
      if not cells[key - 1] and not cells[key + 1] then lone[#lone + 1] = key end
    end
    for i = 1, #lone do cells[lone[i]] = nil end
    -- terrain running on past a building
    local changed = true
    while changed do
      changed = false
      for key in pairs(cells) do
        local x, y = key % 1024, math.floor(key / 1024)
        local m = midOf(x, y)
        for _, xx in ipairs({ x - 1, x + 1 }) do
          if not cells[y * 1024 + xx] and bld(xx, y) and wallKind(xx, y) == nil and midOf(xx, y) == m then
            cells[key] = nil
            changed = true
            break
          end
        end
      end
    end
    return cells
  end
  local shapeCache = { def = nil, rev = nil, cells = nil }
  local function shapeRoofs(mapDef, layout, unknownHalf)
    local rev = layout._revision
    local ts = nativeTileset(mapDef.pair or layout.pair)
    if shapeCache.def == mapDef and shapeCache.rev == rev and shapeCache.cells
       and (shapeCache.art or not ts) then
      return shapeCache.cells
    end
    local cells = {}
    shapeCache.def, shapeCache.rev, shapeCache.cells, shapeCache.art = mapDef, rev, cells, false
    local w, h = Collision._widthCells or 0, Collision._heightCells or 0
    if type(Collision.isWarpDoor) ~= "function" then return cells end
    -- the art, where the atlas is loaded (read again once it is)
    if ts then
      local okA, got = pcall(artRoofs, w, h, layout, ts)
      if okA and type(got) == "table" then
        shapeCache.cells, shapeCache.art = got, true
        return got
      end
      V.warnOnce("gen3.art_roofs", got)
    end
    local function open(cx, cy)
      return Collision.isWalkable(cx, cy) or Collision.isWater(cx, cy)
    end
    for dy = 0, h - 1 do
      for dx = 0, w - 1 do
        local okB, beh = pcall(Collision.behavior, dx, dy)
        if okB and beh ~= nil and Collision.isWarpDoor(beh) then
          local seen, stack = {}, { { dx - 1, dy }, { dx + 1, dy }, { dx, dy - 1 } }
          while #stack > 0 do
            local c = table.remove(stack)
            local x, y = c[1], c[2]
            local key = y * 1024 + x
            if not seen[key] and x >= 0 and y >= 0 and x < w and y <= dy
               and math.abs(x - dx) <= 14 and dy - y <= 12 then
              seen[key] = true
              local okM, mid = pcall(layout.midAt, layout, x, y)
              if okM and mid and unknownHalf(mid) and not open(x, y) then
                if y <= dy - 2 then cells[key] = true end
                stack[#stack + 1] = { x + 1, y }
                stack[#stack + 1] = { x - 1, y }
                stack[#stack + 1] = { x, y + 1 }
                stack[#stack + 1] = { x, y - 1 }
              end
            end
          end
        end
      end
    end
    return cells
  end
  -- Clifftop ground (lib/flight): a walkable cell drawn as a mountain's top
  -- or its rim (perch_gba's walktops), so a player on a clifftop walks on
  -- onto the walkable part of the same top.
  Arm.topGround = function(cx, cy)
    if not (Collision and Collision.inBounds(cx, cy) and Collision.isWalkable(cx, cy)) then return false end
    if Collision.isWater(cx, cy) then return false end
    local mapDef = Collision._mapDef
    local layout = mapDef and mapDef.midLayout
    if not (layout and type(layout.midAt) == "function") then return false end
    local fam, npri = perchFamily()
    if not fam or not PerchData then return false end
    local walk = PerchData.walktops and PerchData.walktops[fam]
    local mid = layout:midAt(cx, cy)
    local pri, sec = pairNames(mapDef.pair or layout.pair)
    if not (walk and mid and pri) then return false end
    local list = walk[mid < npri and pri or sec]
    return list ~= nil and setOf(list)[mid] == true
  end
  local flatPerch
  -- (1.6.0) in Papermon's 3D field: what stands there (lib/depth)
  Arm.perchKind = function(cx, cy)
    local kind = flatPerch(cx, cy)
    local D = V.depth
    if D and Collision and Collision.inBounds(cx, cy) then
      -- (its roofs run on over a door; nothing you could walk on is ever one)
      if kind or Arm.solidCell(cx, cy) then return D.kindAt(cx, cy, kind) end
    end
    return kind
  end
  Arm.perchStep = function(fx, fy, tx, ty)
    local D = V.depth
    if D and F and F.state.perch and F.state.perch.kind == "roof" then return D.stepAllowed(fx, fy, tx, ty) end
    return true
  end
  -- part of something that stands there: a wall, a roof, a door
  Arm.solidCell = function(cx, cy)
    if not (Collision and Collision.inBounds(cx, cy)) or Collision.isWater(cx, cy) then return false end
    if not Collision.isWalkable(cx, cy) then return true end
    return Arm.doorCell(cx, cy)
  end
  -- a way in (a door that opens, or an open doorway)
  Arm.doorCell = function(cx, cy)
    if not (Collision and Collision.inBounds(cx, cy)) then return false end
    local okB, beh = pcall(Collision.behavior, cx, cy)
    if not okB or beh == nil then return false end
    return (type(Collision.isWarpDoor) == "function" and Collision.isWarpDoor(beh) == true)
      or (type(Collision.isNonAnimDoor) == "function" and Collision.isNonAnimDoor(beh) == true)
  end
  -- (1.6.3) between two cells side by side, both open: does the game let you
  -- step across? (walls on one side of a tile, and its own levels)
  local STEP = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
  Arm.stepOpen = function(fx, fy, dir)
    local d = STEP[dir]
    if not (d and Collision) then return true end
    local tx, ty = fx + d[1], fy + d[2]
    if type(Collision.directionallyImpassable) == "function" and Collision.directionallyImpassable(fx, fy, tx, ty, dir) then
      return false
    end
    if type(Collision.elevationMismatchOn) == "function" and type(Collision.elevationAt) == "function" then
      if Collision.elevationMismatchOn(Collision._mapDef, Collision.elevationAt(fx, fy), tx, ty) then return false end
    end
    return true
  end
  -- (1.6.3) a way in that opens to the south, outdoors: a door or a cave's
  -- mouth (Hoenn's DEEP_SOUTH_WARP is walked into southwards)
  Arm.entrance = function(cx, cy)
    if not (Arm.doorCell(cx, cy) and MapMod and type(MapMod.currentDef) == "function") then return false end
    local def = MapMod.currentDef()
    local kind = tonumber(def and def.mapType)
    -- (town, city, route, the sea floor's hatch aside, ocean route)
    if not (kind == 1 or kind == 2 or kind == 3 or kind == 6) then return false end
    return not (type(Collision.isDeepSouthWarp) == "function" and Collision.isDeepSouthWarp(Collision.behavior(cx, cy)))
  end
  Arm.flatPerch = function(cx, cy) return flatPerch(cx, cy) end
  flatPerch = function(cx, cy)
    if not (Collision and type(Collision.isWalkable) == "function" and type(Collision.isWater) == "function") then
      return nil
    end
    if not Collision.inBounds(cx, cy) or Collision.isWalkable(cx, cy) then return nil end
    local mapDef = Collision._mapDef
    local layout = mapDef and mapDef.midLayout
    if not (layout and type(layout.midAt) == "function") then return nil end
    local fam, npri = perchFamily()
    if not fam then return nil end
    if PerchData == nil then
      local okD, data = pcall(V.require, "perch_gba")
      PerchData = okD and type(data) == "table" and data or false
    end
    if not PerchData then return nil end
    local mid = layout:midAt(cx, cy)
    local pri, sec = pairNames(mapDef.pair or layout.pair)
    if not (mid and pri) then return nil end
    local name = mid < npri and pri or sec
    -- a small round rock, whole in one cell (part-cell and pointy rocks are
    -- not perches)
    local rocks = PerchData.rocks and PerchData.rocks[fam]
    if rocks and rocks[name] and setOf(rocks[name])[mid] then return "rock" end
    if Collision.isWater(cx, cy) then return nil end
    -- a clifftop: a mountain's flat rock top (no face or slope)
    local tops = PerchData.tops and PerchData.tops[fam]
    if tops and tops[name] and setOf(tops[name])[mid] then return "top" end
    local lists = PerchData[fam]
    local list = lists[name]
    if list then return setOf(list)[mid] and "roof" or nil end
    -- a tileset the lists don't know: the shape rule, on that tileset only
    local function unknownHalf(m)
      local n = m < npri and pri or sec
      return lists[n] == nil
    end
    return shapeRoofs(mapDef, layout, unknownHalf)[cy * 1024 + cx] and "roof" or nil
  end

  -- perched, the player steps only onto cells of the same kind: the
  -- engine's own grid step and the free walk both ask Collision.canEnter
  -- (wrapped once; any other wrap, GameShark's included, keeps its say)
  if F and Collision and type(Collision.canEnter) == "function" and not Collision.freeRoamPerchHook then
    local innerEnter = Collision.canEnter
    Collision.canEnter = function(game, tx, ty, opts)
      if F.perched() and type(opts) == "table" and tonumber(opts.fromX) and tonumber(opts.fromY) then
        local fx, fy = tonumber(opts.fromX), tonumber(opts.fromY)
        local fromPlayer = fx == Player.cellX and fy == Player.cellY
        local kind = F.state.perch and F.state.perch.kind
        if fromPlayer or (kind and F.perchKind(fx, fy) == kind) then
          if F.perchAllows(tx, ty) == true then return true, nil end
          return false, "perch"
        end
      end
      local ok, why, x = innerEnter(game, tx, ty, opts)
      -- (up on a range nobody walks to)
      if ok and F.state.high and type(opts) == "table" and tonumber(opts.fromX) == Player.cellX
        and tonumber(opts.fromY) == Player.cellY and not F.footStep(tx, ty) then return false, "story" end
      return ok, why, x
    end
    Collision.freeRoamPerchHook = true
  end

  Arm.busyStep = function() return Player.moving == true end
  Arm.departing = function()
    return FieldEffects3 ~= nil and type(FieldEffects3.flyActive) == "function"
      and FieldEffects3.flyActive() == true
  end

  Arm.cross = function(dir)
    if not (Collision and type(Collision.scriptConnection) == "function") then return false end
    local lx = Collision.scriptConnection(liveGame, Player.cellX, Player.cellY, dir)
    if not lx then return false end
    V.try("gen3.real_city", Arm.realCity)
    Player.moving = false
    Player.targetX, Player.targetY = Player.cellX, Player.cellY
    dropBody(false)
    return true
  end

  -- (1.6.0) FireRed and LeafGreen keep Saffron City twice. The city is reached
  -- through the doors of its gates and joins no route; the routes join
  -- SAFFRON_CITY_CONNECTION, a copy of its streets to be looked at over a gate:
  -- no doors, no people, no way in or out. On foot nobody ever gets there; by
  -- air you did, and Route 6's side of it is 12 tiles out of line besides. So
  -- the copy is only a way through: over its edge you're in the city itself,
  -- on the same tile (the copy is the city from (10, 7) on, tile for tile),
  -- and over that same edge from inside you're on the route again.
  local COPY = "_SAFFRON_CITY_CONNECTION"
  local COPY_X, COPY_Y = 10, 7
  local function gameMaps()
    local RT = V.loaded("src.core.game3.runtime")
    local game = liveGame or (RT and RT._game)
    return game and game.data and game.data.maps, game, RT
  end
  local function copyOf(id)
    return type(id) == "string" and (id:gsub("_SAFFRON_CITY$", COPY)) or nil
  end
  local function loadAt(id, x, y)
    local maps, game, RT = gameMaps()
    if not (maps and maps[id] and MapMod and type(MapMod.load) == "function") then return false end
    local facing = Player.facing
    MapMod.load(RT and RT._mod, game, id, { x = x, y = y, facing = facing, seamless = true,
      depth1Connections = true, keepScript = true })
    Player.cellX, Player.cellY = x, y
    Player.px, Player.py = x * 16, y * 16
    Player.targetX, Player.targetY = x, y
    Player.facing = facing
    return true
  end
  -- in the copy: the same tile of the city
  Arm.realCity = function()
    local here = currentMap()
    if type(here) ~= "string" or not here:find(COPY .. "$") then return false end
    local real = here:gsub("_CONNECTION$", "")
    return loadAt(real, Player.cellX + COPY_X, Player.cellY + COPY_Y)
  end
  -- the routes' own word of where the copy is, put right where it is out of
  -- line with the copy's word of them (Route 6), so the city is drawn ahead of
  -- you where you then come to it
  local BACK = { north = "south", south = "north", west = "east", east = "west" }
  local aligned = nil
  Arm.alignCity = function()
    local maps = gameMaps()
    if not maps or aligned == maps then return end
    aligned = maps
    for id, def in pairs(maps) do
      if type(id) == "string" and id:find(COPY .. "$") and type(def.connections) == "table" then
        for _, c in ipairs(def.connections) do
          local route = maps[c.map]
          for _, r in ipairs(route and type(route.connections) == "table" and route.connections or {}) do
            if r.map == id and r.dir == BACK[c.dir] and tonumber(c.offset) then r.offset = -c.offset end
          end
        end
      end
    end
  end
  -- from the city out over the copy's edge: onto the route that joins it there
  Arm.innerEdge = function(fx, fy, tx, ty, may)
    local here = currentMap()
    if type(here) ~= "string" or not here:find("_SAFFRON_CITY$") then return false end
    local maps, game = gameMaps()
    local copy = maps and maps[copyOf(here)]
    local Conn = optional("src.core.game3.connections")
    if not (copy and Conn and type(Conn.each) == "function" and type(Conn.sizeOf) == "function") then return false end
    if type(MapMod.ensureMidLayout) == "function" then MapMod.ensureMidLayout(game, copyOf(here), copy) end
    local w, h = Conn.sizeOf(copy)
    local x, y = tx - COPY_X, ty - COPY_Y
    local dir = (ty < fy and y < 0 and "north") or (ty > fy and y >= h and "south")
      or (tx < fx and x < 0 and "west") or (tx > fx and x >= w and "east") or nil
    if not dir then return false end
    for _, c in ipairs(Conn.each(copy)) do
      local dest = c.dir == dir and maps[c.map]
      if dest then
        if type(MapMod.ensureMidLayout) == "function" then MapMod.ensureMidLayout(game, c.map, dest) end
        local dw, dh = Conn.sizeOf(dest)
        local off = tonumber(c.offset) or 0
        -- the cell of the route that is the cell flown to
        local lx = (dir == "north" or dir == "south") and x - off or (dir == "west" and dw + x or x - w)
        local ly = (dir == "west" or dir == "east") and y - off or (dir == "north" and dh + y or y - h)
        if lx >= 0 and ly >= 0 and lx < dw and ly < dh then
          if may and not may(c.map, lx, ly) then return "held" end   -- (1.9.9: lib/story)
          -- (set down one short of it: the step that brought us here takes us in)
          return loadAt(c.map, lx - (tx - fx), ly - (ty - fy))
        end
      end
    end
    return false
  end

  local function bikeTune(on)
    V.try("gen3.flight_music", function()
      local A = audio()
      if A and type(A.bikeMusic) == "function" then A.bikeMusic(on) end
    end)
  end
  local function offBike()
    Player.biking = false
    local _, _, RT = gameMaps()
    local session = RT and type(RT.getSession) == "function" and RT.getSession() or nil
    if session and session.biking then session.biking = false end
    bikeTune(false)
  end
  -- Cycling Road (lib/road). Kanto's: a tile of the hill, or one that leads to
  -- the hill. Hoenn's: a raised one (level 4) of the route its gates stand on
  Arm.onRoad = function(cx, cy)
    if type(Collision.behavior) ~= "function" then return false end
    local def = Collision._mapDef
    local w, h = Collision._widthCells or 0, Collision._heightCells or 0
    local function open(x, y)
      return Collision.inBounds(x, y) and Collision.isWalkable(x, y) and not Collision.isWater(x, y)
    end
    if rseBike() then
      local gates = false
      for _, wp in ipairs(def and def.warps or {}) do
        local to = type(wp) == "table" and (wp.destMap or wp.map or wp.dest or wp.mapId)
        if type(to) == "string" and to:find("SEASIDE_CYCLING_ROAD", 1, true) then gates = true end
      end
      if not gates then return false end
      local e = elevationAt(cx, cy)
      return V.require("road").reaches(cx, cy, e == 15 and 4 or e or 0, function(x, y, level)
        if not open(x, y) then return nil end
        local to = elevationAt(x, y) or 0
        if to == 15 then return level end
        if to == 0 or level == 0 or to == level then return to end
        return nil
      end, function(_, _, level) return level == 4 end)
    end
    local function hill(x, y)
      local okB, beh = pcall(Collision.behavior, x, y)
      return okB and beh ~= nil and type(Collision.isCyclingRoadPullDown) == "function"
        and Collision.isCyclingRoadPullDown(beh) == true
    end
    if hill(cx, cy) then return true end
    local edges = {}
    local maps, game = gameMaps()
    local Conn = optional("src.core.game3.connections")
    for _, c in ipairs(Conn and type(Conn.each) == "function" and Conn.each(def) or {}) do
      if c.map:find("_ROUTE_17$") and maps and maps[c.map] then
        if type(MapMod.ensureMidLayout) == "function" then MapMod.ensureMidLayout(game, c.map, maps[c.map]) end
        edges[c.dir] = { c.offset, c.offset + (Conn.sizeOf(maps[c.map])) }
      end
    end
    if next(edges) == nil and not tostring(currentMap()):find("_ROUTE_17$") then return false end
    local function joins(dir, x)
      local e = edges[dir]
      return e and x >= e[1] and x < e[2]
    end
    return V.require("road").reaches(cx, cy, 0, function(x, y) return open(x, y) and 0 or nil end, function(x, y)
      return hill(x, y) or (y == 0 and joins("north", x)) or (y == h - 1 and joins("south", x)) or false
    end)
  end
  -- (1.9.9) the map over that edge, and the world as the story's look at it
  -- needs it (lib/story)
  Arm.ahead = function(dir)
    local Conn = optional("src.core.game3.connections")
    local compass = ({ up = "north", down = "south", left = "west", right = "east" })[dir]
    local def = MapMod and type(MapMod.currentDef) == "function" and MapMod.currentDef() or nil
    for _, c in ipairs(Conn and def and Conn.each(def) or {}) do
      if c.dir == compass then
        local at = (dir == "up" or dir == "down") and Player.cellX or Player.cellY
        local maps, game = gameMaps()
        local dest = maps and maps[c.map]
        if dest then
          if type(MapMod.ensureMidLayout) == "function" then MapMod.ensureMidLayout(game, c.map, dest) end
          local w, h = Conn.sizeOf(dest)
          local from = tonumber(c.offset) or 0
          local span = (dir == "up" or dir == "down") and w or h
          if at >= from and at < from + span then
            -- ...and the cell come to there
            local x, y
            if Collision and Collision.connectionLanding then x, y = Collision.connectionLanding(dest, c, dir, Player.cellX, Player.cellY) end
            local name = c.map:gsub(COPY .. "$", "_SAFFRON_CITY")
            if name ~= c.map then return name end
            return name, x, y
          end
        end
      end
    end
    return nil
  end
  -- (1.9.91) FireRed and LeafGreen's land between the routes (lib/openland_frlg)
  local Open = V.openland
  if Open then Open.wire(MapMod, optional("src.core.game3.connections")) end
  local View = Open and optional("src.core.game3.field_view")
  if View and type(View.draw) == "function" and not View.freeRoamBorder then
    View.freeRoamBorder = true
    local Border, seen = V.require("border"), nil
    local behind = FieldEffects3 and FieldEffects3.drawBehind
    if type(behind) == "function" then
      FieldEffects3.drawBehind = function(x, y, ...)
        if x and y then seen = { x, y } end
        return behind(x, y, ...)
      end
    end
    local draw = View.draw
    View.draw = function(game, w, h, opts)
      seen = nil
      local out = draw(game, w, h, opts)
      if opts and (opts.prepareOnly or opts.actorsOnly) or View.hideActors or not Player.px then return out end
      V.try("border.draw", function()
        local x0, y0, edge = Open.at(currentMap(), 0, 0)
        if not x0 then return end
        local cx = seen and seen[1] or Player.px + 8 - w / 2 + (View.cameraPanX or 0)
        local cy = seen and seen[2] or Player.py + 8 - h / 2 + (View.cameraPanY or 0)
        Border.flat(edge, x0 + cx / 16, y0 + cy / 16, w, h)
      end)
      return out
    end
  end
  Arm.maps = function() return (gameMaps()) end
  Arm.wild = function(map) return Open and Open.owner(map) or nil end
  Arm.stray = function() return Open ~= nil and Open.is(currentMap()) end
  -- the Safari Zone's game is on
  Arm.safari = function()
    if not Open and not tostring(currentMap()):find("^FR_") then return false end
    local Safari = optional("src.core.game3.safari")
    local _, _, RT = gameMaps()
    local session = RT and type(RT.getSession) == "function" and RT.getSession() or nil
    if not (Safari and session and type(Safari.isActive) == "function") then return false end
    local ok, on = pcall(Safari.isActive, session)
    return ok and on == true
  end
  local hasBike
  Arm.story = function(aside)
    local maps, game, RT = gameMaps()
    local Conn, Flags = optional("src.core.game3.connections"), optional("src.core.game3.scripting.flags")
    local Space = optional("src.core.game3.scripting.space")
    local session = RT and type(RT.getSession) == "function" and RT.getSession() or nil
    if not (maps and Conn and Flags and Space and Collision and MapMod and currentMap()) then return nil end
    local Bag = optional("src.core.game3.bag")
    local okG, goggles = pcall(function() return rseBike() and Bag.has(session.bag, 279) == true end)
    local FM = optional("src.core.game3.field_moves")
    local store = Space.store or session and (session.store or session)
    local party = session and session.party or {}
    local function can(move)
      if not FM then return false end
      local ctx = { game = game, session = session, store = store, party = party }
      return V.require("hm").badge(move, FM.hasBadge(ctx, move)) and FM.partyMoveUser(party, move, ctx) ~= nil
    end
    return V.require("story").gen3({ can = can, ball = rseBike() and 59 or 92, game = game, maps = maps, Map = MapMod, Collision = Collision, Connections = Open and Open.without(Conn) or Conn, wild = Open and Open.owner or nil,
      Flags = Flags, Space = Space, vars = (Flags.active and Flags.active(nil) or {}).VAR_IDS,
      store = store, ctx = Space.vm and Space.vm.ctx or nil,
      FieldMoves = FM, bicycle = hasBike(session) ~= nil, goggles = okG and goggles or false, here = function()
        return currentMap(), Player.cellX, Player.cellY, Player.surfing == true or Player.underwater == true,
          tonumber(Player.currentElevation) or 0, aside
      end })
  end
  local ridden = nil   -- (Hoenn: which bicycle was left behind at takeoff)
  function hasBike(session)
    local Bag = optional("src.core.game3.bag")
    local function has(id)
      if not (Bag and type(Bag.has) == "function" and session and session.bag and id) then return false end
      local ok, yes = pcall(Bag.has, session.bag, id)
      return ok and yes == true
    end
    if rseBike() then
      if ridden then return ridden end
      return has(259) and "mach" or has(272) and "acro" or nil
    end
    return (ridden or has(360)) and "bicycle" or nil
  end
  -- set down: on the road on the bicycle, as onto water on a Pokemon; anywhere
  -- else the ride down it is over, as after the game's own FLY
  local function roadAfter(cx, cy)
    local _, game, RT = gameMaps()
    local session = RT and type(RT.getSession) == "function" and RT.getSession() or nil
    if not session then return end
    local kind = not (F and F.state.target and F.state.target.perch) and Arm.onRoad(cx, cy) and hasBike(session) or nil
    ridden = nil
    local Flags, Profile = optional("src.core.game3.scripting.flags"), optional("src.core.game3.profile")
    local p = Flags and Profile and Profile.forSession(session)
    local defs = p and Flags.forVersion(p.id)
    local flag = defs and defs.IDS and defs.IDS[p.family == "rse" and "FLAG_SYS_CYCLING_ROAD" or "FLAG_SYS_ON_CYCLING_ROAD"]
    local Space = optional("src.core.game3.scripting.space")
    local store = Space and Space.store or session.store or session
    if flag and (Flags.getFlag(store, nil, flag) == true) ~= (kind ~= nil) then
      Flags.setFlag(store, nil, flag, kind ~= nil)
      local scene = p.family ~= "rse" and defs.VAR_IDS and defs.VAR_IDS.VAR_MAP_SCENE_ROUTE16
      if scene then Flags.setVar(store, nil, scene, kind and 1 or 0) end
    end
    if not kind or Player.biking then return end
    local R = rseBike()
    if R and type(R.getOnOff) == "function" then
      R.getOnOff(kind, session)
    else
      Player.biking, session.biking = true, true
      if game and game.save then
        game.save.biking = true
        if game.save.position then game.save.position.biking = true end
      end
      bikeTune(true)
    end
  end

  Arm.write = function(x, z, f)
    local b = body
    if not b then
      b = { clock = 0, cooldown = 0 }
      body = b
    end
    b.map = currentMap()
    b.x, b.z = x, z
    b.moving, b.pending = false, nil
    write(b)
    if f then Player.facing = f end
    local cx, cy = math.floor(x / CELL), math.floor(z / CELL)
    Player.cellX, Player.cellY = cx, cy
    Player.targetX, Player.targetY = cx, cy
    markDriven()
  end

  -- takeoff: off the bicycle, or off the Pokemon being surfed on (the surf
  -- blob gone and the map's own music back, as a dismount leaves them); the
  -- rider drawn over roofs and trees, the way the game's own Fly bird draws
  -- (and Wilds of Hoenn's Fly Mount)
  Arm.prepare = function()
    if Player.surfing and not Player.underwater then
      Player.surfing, Player.surfHopping, Player.dismounting = false, false, false
      V.try("gen3.flight_surf_music", function()
        local A = audio()
        if A and type(A.stopSurfMusic) == "function" then A.stopSurfMusic() end
      end)
    end
    ridden = Player.biking and (Player.bikeType or "bicycle") or nil
    if Player.biking then offBike() end
    if not lifted then
      lifted = { oam = Player.oamPriority, fixed = Player.fixedPriority, sub = Player.subpriority }
    end
    Player.oamPriority, Player.fixedPriority, Player.subpriority = 1, true, 1
  end
  -- in the air: never surfing (whatever set it -- a seam's map load, a mod),
  -- the blob and surf music gone with it
  -- Emerald Lens's family for this game ("frlg" or "rse": its SURF row)
  Arm.lensFamily = function()
    local Profile = optional("src.core.game3.profile")
    local RT = V.loaded("src.core.game3.runtime")
    local session = type(RT) == "table" and type(RT.getSession) == "function" and RT.getSession() or nil
    if Profile and type(Profile.family) == "function" then
      local ok, fam = pcall(Profile.family, session)
      if ok and (fam == "frlg" or fam == "rse") then return fam end
    end
    return nil
  end
  Arm.keepDry = function()
    -- Cycling Road puts whoever comes to it on the bicycle, and its hill rolls
    -- them off down it: not from up here (1.6.0)
    if Player.biking then
      offBike()
      Player.moving, Player.progress = false, 0
      Player.targetX, Player.targetY = Player.cellX, Player.cellY
    end
    if not (Player.surfing or Player.surfHopping or Player.dismounting) or Player.underwater then return end
    Player.surfing, Player.surfHopping, Player.dismounting = false, false, false
    V.try("gen3.flight_surf_music", function()
      local A = audio()
      if A and type(A.stopSurfMusic) == "function" then A.stopSurfMusic() end
    end)
  end
  Arm.restore = function()
    if lifted then
      if Player.oamPriority == 1 then Player.oamPriority = lifted.oam end
      if Player.fixedPriority == true then Player.fixedPriority = lifted.fixed end
      if Player.subpriority == 1 then Player.subpriority = lifted.sub end
      lifted = nil
    end
  end
  Arm.land = function(cx, cy, f)
    Player.cellX, Player.cellY = cx, cy
    Player.targetX, Player.targetY = cx, cy
    Player.px, Player.py = cx * CELL, cy * CELL
    Player.moving, Player.progress = false, 0
    if f then Player.facing = f end
    setElevation(cx, cy)
    if type(Player.syncSavePosition) == "function" then
      V.try("gen3.flight_save_position", Player.syncSavePosition, liveGame)
    end
    body = { map = currentMap(), x = cx * CELL + 8, z = cy * CELL + 8, clock = 0, cooldown = 0 }
    write(body)
    setSubpixel(0, 0)
    Player.turnArmed = true
    V.try("gen3.cycling_road", roadAfter, cx, cy)
  end

  -- open water to land on already surfing: a party mon that can surf --
  -- taught it, or let by a mod (FieldMoves.partyMoveUser asks the same
  -- fieldmove.eligibility chain the party menu's SURF row does)
  Arm.surfMon = function()
    local FM = optional("src.core.game3.field_moves")
    if not (FM and type(FM.partyMoveUser) == "function") then return nil end
    local PartyMenu = optional("src.ui.game3.party_menu")
    local RT = V.loaded("src.core.game3.runtime")
    local session = type(RT) == "table" and type(RT.getSession) == "function" and RT.getSession() or nil
    session = session or (PartyMenu and PartyMenu._session)
    -- the live party (the session's), the party menu's copy only failing it
    local party = (session and session.party) or (PartyMenu and PartyMenu._party)
    if type(party) ~= "table" then return nil end
    local Space = optional("src.core.game3.scripting.space")
    local ctx = { game = liveGame, session = session, store = Space and Space.store, party = party }
    -- the badge first, as trySurfOW asks it
    if type(FM.hasBadge) == "function" then
      local okH, has = pcall(FM.hasBadge, ctx, "SURF")
      if not V.require("hm").badge("SURF", okH and has) then return nil end
    end
    local ok, mon = pcall(FM.partyMoveUser, party, "SURF", ctx)
    if ok and type(mon) == "table" then return mon end
    return nil
  end
  Arm.surfLandable = function(cx, cy)
    if not (Collision and type(Collision.isWater) == "function") then return false end
    local okW, water = pcall(Collision.isWater, cx, cy)
    if not (okW and water) then return false end
    if specialCell(cx, cy) == "forced" then return false end
    if type(Collision.behavior) == "function" then
      local okB, beh = pcall(Collision.behavior, cx, cy)
      if not okB then return false end
      -- never a waterfall; and the metatile must be one the game surfs on
      if type(Collision.isWaterfall) == "function" and Collision.isWaterfall(beh) then return false end
      if type(Collision.isSurfable) == "function" and not Collision.isSurfable(beh) then return false end
    end
    if Objects and type(Objects.at) == "function" then
      local okO, obj = pcall(Objects.at, cx, cy)
      if okO and obj then return false end
    end
    return Arm.surfMon() ~= nil
  end
  -- touch down already on the Pokemon's back: no hop (Dive.syncAvatar's
  -- own way onto the water's surface), the surf music in
  Arm.landOntoSurf = function(cx, cy, f)
    Arm.land(cx, cy, f)
    Player.biking, Player.running = false, false
    Player.surfHopping, Player.dismounting, Player.underwater = false, false, false
    Player.surfing = true
    V.try("gen3.flight_surf_music", function()
      local A = audio()
      if A and type(A.startSurfMusic) == "function" then A.startSurfMusic() end
    end)
  end

  -- the surf ride (lib/flight): on the water's surface, not hopping on or
  -- off, not fishing; the player keeps the game's own seated surfing pose
  Arm.surfRiding = function()
    return Player.surfing == true and not Player.surfHopping and not Player.dismounting
      and not Player.underwater and not Player.fishing
  end
  Arm.party = function()
    local RT = V.loaded("src.core.game3.runtime")
    local session = type(RT) == "table" and type(RT.getSession) == "function" and RT.getSession() or nil
    if not session then
      local PartyMenu = optional("src.ui.game3.party_menu")
      session = PartyMenu and PartyMenu._session
    end
    return session and session.party or nil
  end
  Arm.game = function() return liveGame end
  -- the game's surf blob gives way to the Pokemon drawn under the player
  do
    local FE = optional("src.core.game3.field_effects")
    if FE and type(FE.drawSurfBlob) == "function" and not FE.freeRoamSurfRideHook then
      local innerBlob = FE.drawSurfBlob
      local liveField = false   -- inside the field's own behind-the-player draw
      FE.drawSurfBlob = function(...)
        if liveField and F and F.surfRiding() then return true end
        return innerBlob(...)
      end
      local innerBehind = FE.drawBehind
      if type(innerBehind) == "function" then
        FE.drawBehind = function(...)
          liveField = true
          local ok, a, b = pcall(innerBehind, ...)
          liveField = false
          if not ok then error(a, 0) end
          return a, b
        end
      end
      FE.freeRoamSurfRideHook = true
    end
  end

  local function untamedActor()
    local found = V.mod and type(V.mod.find) == "function" and V.mod.find("untamed_advanced")
    local E = type(found) == "table" and found.exports and found.exports.engine
    local a = type(E) == "table" and E.FOLLOWER or nil
    return type(a) == "table" and a or nil
  end
  -- the engine follower is hidden through its actor (below); Untamed
  -- Advanced's own actor through its draw
  local followerList = {}   -- (refilled per call: the flight asks every frame)
  Arm.followers = function()
    followerList[1] = untamedActor()
    return followerList
  end
  Arm.placeFollowers = function()
    local GF = V.loaded("src.world.game3.Follower")
    if type(GF) == "table" and type(GF.reset) == "function" then
      V.try("gen3.flight_follower_reset", GF.reset)
    end
    local a = untamedActor()
    if a and a.active then
      a.cellX, a.cellY = Player.cellX, Player.cellY
      a.targetX, a.targetY = Player.cellX, Player.cellY
      a.px, a.py = Player.px, Player.py
      a.moving = false
    end
  end

  -- (START is the HUD's own, above the field)
  Arm.openMenu = nil
  Arm.takeoffSound = function(mon)
    local A = audio()
    if not (A and type(A.playCry) == "function" and type(mon) == "table") then return end
    local P = optional("src.core.game3.pokemon")
    local species = P and type(P.speciesOf) == "function" and P.speciesOf(mon) or tonumber(mon.species)
    if species then A.playCry(species) end
  end

  -- the party submenu (src/ui/game3/party_menu.lua submenu_actions): a field
  -- move row is the game's own label, or a mod's { move = ... }
  local NON_FIELD = { SUMMARY = true, SWITCH = true, CANCEL = true, ITEM = true, GIVE = true,
    TAKE = true, MAIL = true, TAKE_MAIL = true, READ = true, CANCEL2 = true, SHIFT = true,
    ["SEND OUT"] = true, ENTER = true, ["NO ENTRY"] = true, STORE = true }
  local function normalise(m) return (tostring(m):upper():gsub("^MOVE_", ""):gsub("%s+", "_")) end
  Arm.rowMove = function(row)
    if type(row) ~= "table" or row.onSelect ~= nil then return nil end
    if row.move ~= nil then return normalise(row.move) end
    if type(row.action) == "string" and not NON_FIELD[row.action] then return normalise(row.action) end
    return nil
  end
  -- the game's own field-move row (its party menu's `action`), not one a
  -- mod added for a move the Pokemon doesn't know (`move`)
  Arm.rowIsVanilla = function(row)
    return type(row) == "table" and row.move == nil and type(row.action) == "string"
  end
  Arm.onWater = function() return Player.surfing == true or Player.underwater == true end
  Arm.flyRow = function(row, onSelect)
    local label = type(row.label) == "string" and row.label or "FLY"
    return { label = label, onSelect = onSelect }
  end

  local function mapFlag(def, key) return def ~= nil and (tonumber(def[key]) or 0) ~= 0 end
  -- the game's own FLY check (field_moves.lua flyFromMenu, with the context
  -- the party menu builds for it): the badge, then outdoors
  Arm.gate = function(game, mon)
    local FM = optional("src.core.game3.field_moves")
    local PartyMenu = optional("src.ui.game3.party_menu")
    local Space = optional("src.core.game3.scripting.space")
    if not (FM and type(FM.flyFromMenu) == "function") then return false, nil end
    local mapDef = MapMod and type(MapMod.currentDef) == "function" and MapMod.currentDef() or nil
    local session = PartyMenu and PartyMenu._session
    if not session then
      local RT = V.loaded("src.core.game3.runtime")
      session = type(RT) == "table" and type(RT.getSession) == "function" and RT.getSession() or nil
    end
    local ctx = {
      party = (PartyMenu and PartyMenu._party) or (session and session.party),
      mon = mon, store = Space and Space.store, session = session,
      facing = Player.facing, isSurfing = false,
      mapType = mapDef and mapDef.mapType,
      isCave = mapFlag(mapDef, "cave"),
      canEscapeRope = mapFlag(mapDef, "allowEscaping"),
    }
    local res = FM.flyFromMenu(ctx)
    if res and res.badge and V.require("hm").free("FLY") and FM.isOutdoors(ctx.mapType) then
      res = { ok = true, action = "fly", mon = mon }
    end
    lastFly = res
    if not (res and res.ok) then
      return false, { text = res and res.text, badge = res and res.badge }
    end
    if res.action ~= "fly" then
      -- Ruby / Sapphire's braille FLY: the game's own field move runs
      return false, nil, function()
        if PartyMenu and type(PartyMenu.close) == "function" then PartyMenu.close() end
        local SM = optional("src.ui.game3.start_menu")
        if SM and SM.isOpen and SM.isOpen() then SM.close(true) end
        local Field = optional("src.core.game3.field")
        if Field and type(Field.executeFieldMove) == "function" then Field.executeFieldMove(res) end
      end
    end
    return true
  end
  Arm.refuse = function(_, info)
    local PartyMenu = optional("src.ui.game3.party_menu")
    if not PartyMenu then return end
    local text = type(info) == "table" and info.text or nil
    if not text then
      local RomText = optional("src.core.game3.rom_text")
      text = RomText and type(RomText.plain) == "function" and RomText.plain("gText_CantUseHere") or nil
    end
    if not text then return end
    local show = (type(info) == "table" and info.badge) and PartyMenu.showMessage or PartyMenu.showStdMessage
    if type(show) == "function" then
      show(text, function() PartyMenu.mode = "list" end)
    end
  end
  -- the field's own message box, the START menu closed first (as it is for
  -- any message from it)
  Arm.landFirst = function(_, text)
    local SM = optional("src.ui.game3.start_menu")
    if SM and SM.isOpen and SM.isOpen() then SM.close(true) end
    local Message = optional("src.ui.game3.message")
    if Message and type(Message.show) == "function" then Message.show(text) end
  end
  Arm.closeMenus = function()
    local PartyMenu = optional("src.ui.game3.party_menu")
    if PartyMenu and type(PartyMenu.close) == "function" then
      local open = PartyMenu.open
      if type(PartyMenu.isOpen) == "function" then open = PartyMenu.isOpen() end
      if open then PartyMenu.close() end
    end
    local SM = optional("src.ui.game3.start_menu")
    if SM and SM.isOpen and SM.isOpen() then SM.close(true) end
  end
  -- diving, there is nowhere to take off from: FLY is the town map only
  -- (surfing, the player takes off from the Pokemon's back)
  Arm.canTakeOff = function()
    return not (Player.underwater or Player.surfHopping or Player.dismounting)
  end
  -- FLIGHT or MAP, asked over the party menu in its own two-row choice box
  -- (the party menu's yes / no window, its rows FLIGHT and MAP): the party
  -- menu stays on screen under it, and B goes back to the party list.
  local partyPrompt = nil      -- { labels, cancelled } while asking
  local function partyPromptHook(PartyMenu)
    if PartyMenu.freeRoamPromptHook then return end
    local innerInput = PartyMenu.handleInput
    if type(innerInput) == "function" then
      PartyMenu.handleInput = function(input, ...)
        local ask = partyPrompt
        if ask and PartyMenu.mode == "yesno" and PartyMenu._yesNoCallback == ask.cb and type(input) == "table"
           and type(input.wasPressed) == "function" and input:wasPressed("b")
           and not input:wasPressed("a") then
          ask.cancelled = true
        end
        return innerInput(input, ...)
      end
    end
    -- the two rows say FLIGHT and MAP while it asks (the window's own labels
    -- otherwise: its layout's, or the ROM's YES / NO)
    local innerDraw = PartyMenu.draw
    if type(innerDraw) == "function" then
      PartyMenu.draw = function(...)
        local ask = partyPrompt
        if not (ask and PartyMenu.mode == "yesno" and PartyMenu._yesNoCallback == ask.cb) then
          return innerDraw(...)
        end
        local RomText = optional("src.core.game3.rom_text")
        local plain = RomText and RomText.plain
        if type(plain) == "function" then
          RomText.plain = function(key, ...)
            if key == "gText_Yes" then return ask.labels[1] end
            if key == "gText_No" then return ask.labels[2] end
            return plain(key, ...)
          end
        end
        local Profile = optional("src.core.game3.profile")
        local ui, had = nil, nil
        if Profile and type(Profile.forSession) == "function" then
          local okP, row = pcall(Profile.forSession, PartyMenu._session)
          local pu = okP and type(row) == "table" and type(row.ui) == "table" and row.ui.party or nil
          if type(pu) == "string" then pu = optional(pu) end
          if type(pu) == "table" and pu.yesNoLabels ~= nil then
            ui, had = pu, pu.yesNoLabels
            pu.yesNoLabels = function() return { ask.labels[1], ask.labels[2] } end
          end
        end
        local ok, err = pcall(innerDraw, ...)
        if type(plain) == "function" then RomText.plain = plain end
        if ui then ui.yesNoLabels = had end
        if not ok then error(err, 0) end
      end
    end
    PartyMenu.freeRoamPromptHook = true
  end
  Arm.prompt = function(_, labels, onChoose)
    local PartyMenu = optional("src.ui.game3.party_menu")
    local open = PartyMenu and PartyMenu.open
    if PartyMenu and type(PartyMenu.isOpen) == "function" then open = PartyMenu.isOpen() end
    -- WoobOS's modern party menu in the game's place: its yes / no takes the
    -- question in its own window, YES / NO only -- asked as two questions
    local woob = PartyMenu and rawget(PartyMenu, "__woobOs")
    local woobOpen = false
    if type(woob) == "table" and type(woob.impl) == "table" and type(woob.impl.isOpen) == "function" then
      local okW, isW = pcall(woob.impl.isOpen)
      woobOpen = okW and isW == true
    end
    if woobOpen and type(PartyMenu.showYesNo) == "function" and F and F.askTwice then
      F.askTwice(function(text, cb)
        PartyMenu.showYesNo((text:gsub("\n", " ")), function(yes) cb(yes == true) end)
      end, onChoose)
      return
    end
    if open and type(PartyMenu.showYesNo) == "function" and #labels == 2 then
      partyPromptHook(PartyMenu)
      local ask = { labels = labels, cancelled = false }
      partyPrompt = ask
      -- (another yes / no the party menu asks later -- its own -- keeps its
      -- own labels: the wrappers act only while this callback is the one up)
      ask.cb = function(yes)
        if partyPrompt == ask then partyPrompt = nil end
        PartyMenu.mode = "list"
        if ask.cancelled then onChoose(nil) else onChoose(yes and 1 or 2) end
      end
      PartyMenu.showYesNo(F.PROMPT_TEXT, ask.cb)
      return
    end
    -- no party menu to ask over: the multichoice box, on the field
    local Choice = optional("src.ui.game3.choice")
    if not (Choice and type(Choice.multi) == "function") then error("no multichoice box", 0) end
    Arm.closeMenus()
    Choice.multi(labels, 0, function(index)
      if index == 127 then onChoose(nil) else onChoose(index + 1) end
    end)
  end
  -- MAP: the game's own FLY, as its party menu runs it (the region map,
  -- then the fly-out)
  -- MAP: the game's own FLY, as its party menu runs it (party_menu.c:3953):
  -- the menus closed, B on the fly map back to the party (_flyReturn), then
  -- the field move -- whose region map a map mod shows in its place (WoobOS's
  -- 3D map wraps region_map.show, as for its own party menu's FLY)
  Arm.mapFly = function(_, mon)
    local res = lastFly
    local PartyMenu = optional("src.ui.game3.party_menu")
    local back = nil
    if res and res.action == "fly" and PartyMenu then
      local party, slot = PartyMenu._party, PartyMenu.cursor
      if type(party) == "table" and mon ~= nil then
        for i, m in ipairs(party) do if rawequal(m, mon) then slot = i break end end
      end
      if type(party) == "table" then back = { party = party, session = PartyMenu._session, slot = slot } end
    end
    Arm.closeMenus()
    if PartyMenu and back then PartyMenu._flyReturn = back end
    local Field = optional("src.core.game3.field")
    if res and Field and type(Field.executeFieldMove) == "function" then Field.executeFieldMove(res) end
  end
  -- ------- achievements (lib/achievements, 1.2.0) -------------------------
  Arm.flyDeparting = Arm.departing
  -- the game's own FLY setting off: Town Map Tourist reads the next map
  -- entered as where it went (the seam doesn't run while FLY's animation
  -- plays, so it is told here)
  do
    local Field = optional("src.core.game3.field")
    if Field and type(Field.flyTo) == "function" and not rawget(Field, "freeRoamAchFly") then
      local innerFlyTo = Field.flyTo
      Field.flyTo = function(...)
        if V.ach and V.ach.flyStarted then V.try("gen3.ach_fly", V.ach.flyStarted) end
        return innerFlyTo(...)
      end
      rawset(Field, "freeRoamAchFly", true)
    end
  end
  local Perms = optional("src.world.gen2.Permissions")
  Arm.isWater = function(cx, cy)
    if not (Collision and type(Collision.isWater) == "function") then return false end
    if not Collision.inBounds(cx, cy) then return false end
    local ok, yes = pcall(Collision.isWater, cx, cy)
    return ok and yes == true
  end
  -- Fortree City's palm crowns (Ruby / Sapphire / Emerald): roof perches
  -- (lib/perch_gba lists them, wide enough to stand on), but a tree, not a
  -- building -- no rooftop for the achievements
  local TREE_TOPS = {}
  for _, id in ipairs({ 548, 549, 550, 584, 585, 586, 592, 593, 594 }) do TREE_TOPS[id] = true end
  Arm.treeTop = function(cx, cy)
    local mapDef = Collision and Collision._mapDef
    local layout = mapDef and mapDef.midLayout
    if not (layout and type(layout.midAt) == "function") then return false end
    local fam, npri = perchFamily()
    if fam ~= "rs" and fam ~= "emerald" then return false end
    local mid = layout:midAt(cx, cy)
    local pri, sec = pairNames(mapDef.pair or layout.pair)
    if not (mid and pri) then return false end
    return (mid < npri and pri or sec) == "fortree" and TREE_TOPS[mid] == true
  end
  -- every GBA rock perch is one small round rock, whole in one cell
  Arm.rockKind = function(cx, cy)
    if Arm.perchKind(cx, cy) == "rock" then return "single", cx, cy, 1 end
    return nil
  end
  local CONN_DIRS = { north = "north", up = "north", south = "south", down = "south",
    east = "east", right = "east", west = "west", left = "west" }
  Arm.reach = function()
    if not (Collision and type(Collision.isWalkable) == "function") then return nil end
    local W, H = Collision._widthCells, Collision._heightCells
    if not (tonumber(W) and tonumber(H) and W > 0 and H > 0) then return nil end
    local function cls(cx, cy)
      if not Collision.inBounds(cx, cy) then return nil end
      local okW, water = pcall(Collision.isWater, cx, cy)
      if okW and water then return "water" end
      local okL, land = pcall(Collision.isWalkable, cx, cy)
      if okL and land then return "land" end
      -- a ledge (not walkable on foot, but jumped down): ground all the same
      if Perms and type(Perms.isLedge) == "function" and type(Collision.cell) == "function" then
        local okC, coll = pcall(Collision.cell, cx, cy)
        if okC and coll ~= nil then
          local okG, ledge = pcall(Perms.isLedge, coll)
          if okG and ledge then return "land" end
        end
      end
      if type(Collision.warpAt) == "function" then
        local okP, wp = pcall(Collision.warpAt, cx, cy)
        if okP and wp then return "land" end
      end
      return nil
    end
    local seeds = {}
    for key in pairs(Collision._warps or {}) do
      if tonumber(key) then seeds[#seeds + 1] = { key % 1024, math.floor(key / 1024) } end
    end
    local def = MapMod and type(MapMod.currentDef) == "function" and MapMod.currentDef() or nil
    local Conn = optional("src.core.game3.connections")
    if def and Conn and type(Conn.each) == "function" then
      local okE, list = pcall(Conn.each, def)
      for _, c in ipairs(okE and list or {}) do
        local d = CONN_DIRS[tostring(c.dir or ""):lower()]
        if d then seeds[#seeds + 1] = { edge = d } end
      end
    end
    return { W = W, H = H, cls = cls, seeds = seeds }
  end
  -- ------- RIDE (lib/ride, 1.2.1) ------------------------------------------
  Arm.national = function(mon)
    local Pokemon = optional("src.core.game3.pokemon")
    local sp = type(mon) == "table" and tonumber(mon.species)
    if not (Pokemon and sp and type(Pokemon.national) == "function") then return nil end
    local ok, nat = pcall(Pokemon.national, sp)
    return ok and tonumber(nat) or nil
  end
  -- its Pokedex height in inches (the game's own entry, in decimetres; the
  -- entry is looked up by the species id, as the Pokedex screen does)
  Arm.dexHeightIn = function(mon)
    local sp = type(mon) == "table" and tonumber(mon.species)
    local Dex = optional("src.core.game3.pokedex_data")
    if not (sp and sp >= 1 and Dex and type(Dex.getEntry) == "function") then return nil end
    local ok, e = pcall(Dex.getEntry, sp)
    local dm = ok and type(e) == "table" and tonumber(e.heightDm) or nil
    if not dm or dm <= 0 then return nil end
    return dm * 3.93701
  end
  -- can it use FLY: the game's own field-move check, asked of it alone
  -- FLY for this Pokemon alone: true when it knows the move, "mod" when only
  -- the game's fieldmove.eligibility chain (a mod's HM-without-teaching)
  -- grants it, false otherwise (the badge: the takeoff's own check)
  Arm.canFly = function(mon)
    if type(mon) ~= "table" or mon.isEgg or mon.egg then return false end
    for _, mv in ipairs(mon.moves or {}) do
      local id = type(mv) == "table" and (mv.id or mv.move) or mv
      if id == "FLY" or id == "MOVE_FLY" or tonumber(id) == 19 then return true end
    end
    local FM = optional("src.core.game3.field_moves")
    if FM and type(FM.partyMoveUser) == "function" then
      local RT = V.loaded("src.core.game3.runtime")
      local session = type(RT) == "table" and type(RT.getSession) == "function" and RT.getSession() or nil
      local Space = optional("src.core.game3.scripting.space")
      local ctx = { game = liveGame, session = session, store = Space and Space.store, party = { mon } }
      local ok, m = pcall(FM.partyMoveUser, { mon }, "FLY", ctx)
      if ok and m == mon then return "mod" end
    end
    return false
  end
  Arm.fieldIdle = function()
    local Field = optional("src.core.game3.field")
    if not Field or not Field.running or Field.locked then return false end
    local Hud = optional("src.ui.game3.hud")
    if Hud and type(Hud.busy) == "function" then
      local ok, b = pcall(Hud.busy)
      if not ok or b then return false end
    end
    local RT = V.loaded("src.core.game3.runtime")
    if type(RT) == "table" and type(RT.uiBusy) == "function" then
      local ok, b = pcall(RT.uiBusy)
      if not ok or b then return false end
    end
    local Space = optional("src.core.game3.scripting.space")
    if Space and Space.vm and type(Space.vm.isRunning) == "function" then
      local ok, running = pcall(Space.vm.isRunning, Space.vm)
      if not ok or running then return false end
    end
    local Choice = optional("src.ui.game3.choice")
    if Choice and Choice.active then return false end
    local Message = optional("src.ui.game3.message")
    if Message and type(Message.isOpen) == "function" then
      local ok, open = pcall(Message.isOpen)
      if ok and open then return false end
    end
    return not Player.moving and not Player.boulderPush
  end
  -- the game's own choice menu over the field: cb(i), i 1-based, nil for B
  Arm.fieldChoice = function(labels, cb)
    local Choice = optional("src.ui.game3.choice")
    if not (Choice and type(Choice.multi) == "function") then return false end
    return (pcall(Choice.multi, labels, 0, function(index)
      local i = tonumber(index)
      cb((i and i >= 0 and i < #labels) and i + 1 or nil)
    end, { top = 3 }))
  end
  Arm.fieldText = function(text, onDone)
    local Message = optional("src.ui.game3.message")
    if Message and type(Message.show) == "function" then
      local ok = pcall(Message.show, text, { done = onDone })
      if ok then return end
    end
    if onDone then onDone() end
  end
  Arm.biking = function() return Player.biking == true end
  Arm.surfing = function() return Player.surfing == true or Player.underwater == true end

  Arm.learns = function(species, move)
    local Pokemon = optional("src.core.game3.pokemon")
    local sp = tonumber(species)
    if not (Pokemon and sp and type(Pokemon.canLearnTmItem) == "function") then return nil end
    if not Pokemon._tmhm and type(Pokemon.install) == "function" then pcall(Pokemon.install, Pokemon._cache) end
    local rows = Pokemon._tmhm and Pokemon._tmhm.learnsets
    if type(rows) ~= "table" or rows[sp] == nil then return nil end
    -- HM02 FLY is item 340, HM03 SURF item 341
    local ok, yes = pcall(Pokemon.canLearnTmItem, sp, move == "FLY" and 340 or 341)
    if not ok then return nil end
    return yes == true
  end

  V.flightArm = Arm

  -- nothing lands while airborne, nobody is talked to from the sky, and no
  -- trainer's eyes reach up
  if F then
    local TrainerSight = optional("src.core.game3.trainer_sight")
    if TrainerSight and type(TrainerSight.check) == "function" and not TrainerSight.freeRoamFlightHook then
      local innerSight = TrainerSight.check
      TrainerSight.check = function(...)
        if F.aloft() then return false end
        return innerSight(...)
      end
      TrainerSight.freeRoamFlightHook = true
    end
    local Field = optional("src.core.game3.field")
    if Field and type(Field.interact) == "function" and not Field.freeRoamFlightHook then
      local innerTalk = Field.interact
      Field.interact = function(...)
        if F.talkBlocked() then return nil end
        return innerTalk(...)
      end
      Field.freeRoamFlightHook = true
      -- (1.5.0) and stays the outermost word on the A press (lib/flight)
      F.guardTalk(Field, "interact", nil)
    end
    -- (1.6.2) on a roof, nothing the tile under it does to a walker: forced
    -- tiles (ice, currents, spinners, slides, mats, muddy slopes), doors, mats,
    -- stairs and escalators, ledges, the map's edge, the hill, step scripts
    -- and what a step does to the floor (thin ice, ash), walk-into signs
    F.ground(Collision, {
      none = { "isDoorWarp", "isExitWarp", "isEscalatorWarp", "isArrowWarp", "isStairWarp", "ledgeLanding" },
      no = { "tryWarpAt", "tryConnection" },
    })
    F.ground(Player, { no = { "cyclingRoadPull" } })
    -- (up on a range: no ledge down into what the story hasn't opened)
    if type(Collision.ledgeLanding) == "function" and not Collision.freeRoamLedgeHook then
      local innerLedge = Collision.ledgeLanding
      Collision.ledgeLanding = function(game, x, y, dir, ...)
        local tx, ty, more = innerLedge(game, x, y, dir, ...)
        if tx and F.state.high and x == Player.cellX and y == Player.cellY and not F.footStep(tx, ty) then return nil end
        return tx, ty, more
      end
      Collision.freeRoamLedgeHook = true
    end
    -- (up on a range, the edge to a map that the story hasn't opened)
    if type(Collision.tryConnection) == "function" and not Collision.freeRoamEdgeHook then
      local innerEdge = Collision.tryConnection
      Collision.tryConnection = function(game, x, y, dir, ...)
        local to, up = V.try("gen3.ahead", Arm.ahead, dir), nil
        if to then
          local go, high = V.try("flight.foot_go", F.footGo, dir, to)
          if go == false then return false end
          up = high and to or nil
        end
        local a, b, c = innerEdge(game, x, y, dir, ...)
        if a and up then F.footWent(up) end
        return a, b, c
      end
      Collision.freeRoamEdgeHook = true
    end
    F.ground("src.core.game3.forced_movement", { no = { "onStepFinished", "isForcedMovementTile", "runStepCallback",
      "isForced" } })
    F.ground("src.core.game3.field", { no = { "tryCoordEvents", "tryWalkIntoSign" } })
    -- (the mat's arrow at your feet)
    F.ground("src.core.game3.warp_arrow", { as = { update = function(arrow)
      if type(arrow.hide) == "function" then arrow.hide() end
    end } })
    -- (Ruby / Sapphire / Emerald: a secret base's door)
    F.ground("src.core.game3.rse.secret_base", { no = { "tryDoorWarp" }, when = function() return rseBike() ~= nil end })
    -- the SELECT item (the bicycle) waits until the player lands
    local Game3 = V.loaded("src.core.Game3")   -- the running game (never loaded from here)
    if type(Game3) == "table" and type(Game3._handleRegisteredItem) == "function" and not Game3.freeRoamFlightHook then
      local innerSelect = Game3._handleRegisteredItem
      Game3._handleRegisteredItem = function(self, ...)
        if F.aloft() then return end
        return innerSelect(self, ...)
      end
      Game3.freeRoamFlightHook = true
    end
  end

  -- the ride: drawn in the player's own sprite draw (inside the hold below,
  -- so the smooth scroll holds the whole ride still with the player)
  -- the player's on-foot avatar id (what OwSprites.playerGraphicsId says
  -- for the player were they not surfing): read through a stand-in, so the
  -- game's own state is never touched
  local OwSpritesMod = optional("src.core.game3.ow_sprites")
  local onFoot = setmetatable({}, { __index = function(_, k)
    if k == "surfing" or k == "flyRide" or k == "biking" then return false end
    if k == "surfJumpFrame" then return nil end
    return Player[k]
  end })
  local function surfRiderId()
    if not (OwSpritesMod and type(OwSpritesMod.playerGraphicsId) == "function") then return nil end
    local ok, id = pcall(OwSpritesMod.playerGraphicsId, liveGame, onFoot)
    if ok then return id end
    return nil
  end

  -- (1.3.2) the player as drawn on a Pokemon's back: its on-foot sprite,
  -- read off the game's own sprite record (OwSprites.get -- whatever a
  -- player-sprite mod such as Emerald Lens put there, or the game's look;
  -- no mod is needed). Its standing frame per heading (the walk sheet's
  -- first three: down, up, left; right is left mirrored), with its feet
  -- where the game draws them (the frame's bottom, less the rows a mod
  -- hangs below the feet, drawOffY). For lib/flight's ride seats.
  local RIDER_FRAME = { down = 0, up = 1, left = 2, right = 2 }
  local function riderRecord()
    if not (OwSpritesMod and type(OwSpritesMod.get) == "function") then return nil end
    local id = surfRiderId()
    if id == nil then return nil end
    local ok, rec = pcall(OwSpritesMod.get, id)
    if not (ok and type(rec) == "table") then return nil end
    return rec, id
  end
  Arm.riderKey = function()
    local rec, id = riderRecord()
    if not rec then return nil end
    -- (the record and its art: a new look is a new key)
    return tostring(id) .. ":" .. tostring(rec.imageData or rec.image or rec)
  end
  Arm.riderFrame = function(facing)
    local rec = riderRecord()
    local data = rec and rec.imageData
    local w, h = rec and tonumber(rec.width), rec and tonumber(rec.height)
    if not (data and w and h and type(data.getPixel) == "function") then return nil end
    local fi = RIDER_FRAME[facing] or 0
    local n = tonumber(rec.frameCount)
    if n and fi >= n then fi = 0 end
    local okD, dw, dh = pcall(data.getDimensions, data)
    if not okD or (fi + 1) * h > dh or w > dw then return nil end
    local rows, y0, y1 = {}, nil, nil
    for y = 0, h - 1 do
      local row = nil
      for x = 0, w - 1 do
        local _, _, _, a = data:getPixel(x, fi * h + y)
        if a > 0 then
          row = row or {}
          row[facing == "right" and (w - 1 - x) or x] = true
        end
      end
      if row then
        rows[y] = row
        y0 = y0 or y
        y1 = y
      end
    end
    if not y0 then return nil end
    return { rows = rows, y0 = y0, y1 = y1, feet = h - (tonumber(rec.drawOffY) or 0), cx = w / 2 }
  end

  -- (1.3.4) riding through tall grass, the player's grass cover isn't drawn:
  -- it sits at ground level and cut the raised trainer off at the waist
  local okFx, Effects = pcall(require, "src.core.game3.field_effects")
  if F and okFx and type(Effects) == "table" and type(Effects.collectActors) == "function"
     and not Effects.freeRoamRideGrassHook then
    local innerCollect = Effects.collectActors
    Effects.collectActors = function(actors, ...)
      local n = actors and #actors or 0
      local r = innerCollect(actors, ...)
      if actors and F.visible() then
        for i = #actors, n + 1, -1 do
          if actors[i].kind == "field_effect_grass" then table.remove(actors, i) end
        end
      end
      return r
    end
    Effects.freeRoamRideGrassHook = true
  end

  local function rideWrap(owner, key, flag, playerArgs)
    if not (F and owner and type(owner[key]) == "function") or owner[flag] then return end
    local base = owner[key]
    local rArgs = { n = 0 }
    local rPx, rPy = 0, 0
    local function rider(dx, dy)
      local a = rArgs
      local ox, oy = a[playerArgs], a[playerArgs + 1]
      a[playerArgs], a[playerArgs + 1] = rPx + dx, rPy + dy
      -- on the surf ride the player stands on the Pokemon's back as in the
      -- air: the on-foot avatar (the one Emerald Lens and other player-sprite
      -- mods dress), standing -- not the game's seated surfing one, which
      -- is drawn for the game's own blob
      local swapId, keepId, keepPhase, keepFlip = nil, nil, nil, nil
      -- (and on the ground ride, 1.2.1: seated on the follower, standing)
      if owner == OwSpritesMod and F.seated() then
        swapId = surfRiderId()
        if swapId ~= nil then
          keepId, keepPhase, keepFlip = a[1], a[7], a[8]
          a[1], a[7], a[8] = swapId, 0, false
        end
      end
      local opts = swapId ~= nil and type(a[9]) == "table" and a[9] or nil
      local keepFrame, keepRun = nil, nil
      if opts then
        keepFrame, keepRun = opts.frame, opts.running
        opts.frame, opts.running = nil, nil       -- (the surfing pose's own frame)
      end
      local ok, r1, r2 = pcall(base, unpack(a, 1, a.n))
      if opts then opts.frame, opts.running = keepFrame, keepRun end
      if swapId ~= nil then a[1], a[7], a[8] = keepId, keepPhase, keepFlip end
      a[playerArgs], a[playerArgs + 1] = ox, oy
      if not ok then error(r1, 0) end
      return r1, r2
    end
    owner[key] = function(...)
      if not F.visible() then return base(...) end
      local px, py = select(playerArgs, ...)
      if not (tonumber(px) and tonumber(py)) then return base(...) end
      local xo, yo = Player.spriteXOffset or 0, Player.spriteYOffset or 0
      -- (1.6.0: or the player's picture for a 3D field, lib/depth)
      local inDepth = V.depth ~= nil and V.depth.state.capturing
      if not inDepth
         and not ((px == Player.px or px == Player.px + xo) and (py == Player.py or py == Player.py + yo)) then
        return base(...)
      end
      C.packInto(rArgs, ...)
      rPx, rPy = px, py
      local camX = tonumber(rArgs[playerArgs + 2]) or 0
      local camY = tonumber(rArgs[playerArgs + 3]) or 0
      local ok, r1, r2 = pcall(F.drawRide, px, py, camX, camY, rider)
      if not ok then
        V.warnOnce("gen3.ride_draw", r1)
        return base(...)
      end
      return r1, r2
    end
    owner[flag] = true
  end

  -- ---- the seams -----------------------------------------------------------

  local untamedTick = nil     -- finds and follows Untamed Advanced's actor
  Player.update = function(game, input)
    followHint.fresh = false   -- set again by moveBody when the body walks
    V.followPace = nil         -- (the same, for the free follower)
    if untamedTick then V.try("follow.untamed_advanced_find", untamedTick) end
    pendingHeading = nil
    liveGame = game
    if F then
      local A3 = V.flightArm
      if A3 and A3.alignCity then
        V.try("gen3.align_city", A3.alignCity)
        -- (a save made in the copy of Saffron, before 1.6.0 kept you out of it)
        if not F.airborne() and not Player.moving then V.try("gen3.real_city", A3.realCity) end
      end
      V.try("gen3.flight_frame", F.frame, input)
      if F.airborne() then
        -- (Cycling Road put us on the bicycle over its edge)
        if Player.biking and A3 and A3.keepDry then V.try("gen3.flight_bike", A3.keepDry) end
        -- every native gate runs with the d-pad blanked; once native reaches
        -- the pad read (no menu, script, warp or message) the frame is ours
        if not input or type(input.isDown) ~= "function" then
          return innerUpdate(game, input)
        end
        local polled = false
        local result = innerUpdate(game, blankDirs(input, function() polled = true end))
        if polled and not Player.moving then
          local ok, err = pcall(F.tick, input)
          if not ok then V.warn("gen3.flight", err); F.abort("failed") end
        end
        return result
      end
    end
    if not enabled() or not input or type(input.isDown) ~= "function" then
      if body and not enabled() then dropBody(true) end
      -- (1.6.2) up on a roof: never held there by what is under it
      if F and F.perched() and input and type(input.isDown) == "function" then
        local polled = false
        local result = innerUpdate(game, spyDirs(input, function() polled = true end))
        if polled and not Player.moving then V.try("gen3.perch_tick", F.perchTick, input) end
        return result
      end
      return innerUpdate(game, input)
    end

    local hx, hz = headingOf(input)

    if not footMode() then
      seam = nil
      if body then dropBody(true) end
      setSubpixel(0, 0)
      if not hx then
        stepper.reset()
        return innerUpdate(game, input)
      end
      return stairFrame(game, input, hx, hz)
    end

    if Player.biking then return bikeFrame(game, input, hx, hz) end
    if bike.level ~= 0 or bike.native then bikeReset() bike.native, bike.along, bike.pressed = false, nil, nil end
    stepper.reset()
    return footFrame(game, input, hx, hz)
  end

  Player.tryMove = function(dir, game, run, input)
    local h = pendingHeading
    if h and enabled() and not Player.moving then
      local chosen = stepper.choose(h[1], h[2])
      if chosen then
        local a, b2, c2 = innerTry(chosen, game, run, input)
        seamCrossed(a)
        return a, b2, c2
      end
    end
    local a, b2, c2 = innerTry(dir, game, run, input)
    seamCrossed(a)
    return a, b2, c2
  end
  ourTry = Player.tryMove

  -- ---- the sprite ------------------------------------------------------------
  -- While the body walks natively the player is idle, so native would hold the
  -- standing pose and one foot. Drive both from the distance the body has
  -- travelled: 8 px per pose, the engine's own 8-frame walk cadence at 1 px a
  -- frame, alternating the stepping foot every cell.
  local walkPhase0 = Player.walkPhase
  local drawFlip0 = Player.drawFlip
  local runPose0 = Player.runPose

  local function travelled()
    local b = body
    if b and b.moving then return math.floor(b.clock / 8) end
    return nil
  end
  -- Running, as the game's ANIM_RUN times it (5 frames, then 3, at 2 px a
  -- frame): each cell 10 px on the running base pose, then 6 px on the
  -- stepping one, the stepping foot alternating cell by cell. Read from the
  -- distance, so it keeps its shape at any pace (TRUE PACE's slower run).
  local function runStep()
    local b = body
    if not (b and b.moving and b.run) then return nil end
    local d = b.clock % 32
    local cell = d < 16 and 0 or 1
    local within = d - cell * 16
    return within >= 10 and 1 or 0, cell == 0
  end

  if type(walkPhase0) == "function" then
    Player.walkPhase = function(...)
      -- (running: a sheet without running frames -- a player-sprite mod's
      -- look -- steps its walking legs on the run's stepping pose)
      local rp = runStep()
      if rp ~= nil then return rp end
      local n = travelled()
      if n then return n % 2 end
      return walkPhase0(...)
    end
  end
  if type(drawFlip0) == "function" then
    Player.drawFlip = function(...)
      local rp, flip = runStep()
      if rp ~= nil then return flip end
      local n = travelled()
      if n then return n % 4 == 0 or n % 4 == 3 end
      return drawFlip0(...)
    end
  end
  if type(runPose0) == "function" then
    Player.runPose = function(...)
      local rp = runStep()
      if rp ~= nil then return rp end
      return runPose0(...)
    end
  end

  -- The player's sprite draw. FireRed draws actors straight into the world
  -- canvas the smooth scroll shifts; handing the player's own draw to the layer
  -- keeps it fixed on screen while everything before and after it (roofs, tall
  -- grass over the feet, NPCs) stays glued to the scrolling world.
  -- the player's sprite is drawn at its px/py plus the sprite offsets (the
  -- surf bob, a field-move nudge)
  local function isPlayerAt(px, py)
    local xo, yo = Player.spriteXOffset or 0, Player.spriteYOffset or 0
    return (px == Player.px or px == Player.px + xo)
      and (py == Player.py or py == Player.py + yo)
  end

  local OwSprites = optional("src.core.game3.ow_sprites")
  local SpriteRenderer = optional("src.render.SpriteRenderer")
  -- FLIGHT's ride first, so the holds below take the whole ride with them
  rideWrap(OwSprites, "draw", "freeRoamRideHook", 2)
  rideWrap(SpriteRenderer, "draw", "freeRoamRideHook", 2)
  if OwSprites and type(OwSprites.draw) == "function" and not OwSprites.freeRoamDrawHook then
    local innerOw = OwSprites.draw
    -- the held draw: one function and argument table for the session,
    -- refilled per frame (L.capture runs it before returning)
    local owArgs = { n = 0 }
    local function heldOw() return innerOw(unpack(owArgs, 1, owArgs.n)) end
    OwSprites.draw = function(graphicsId, px, py, ...)
      local L = V.layer
      if L and (body or seam) and type(L.capture) == "function" and isPlayerAt(px, py) then
        C.packInto(owArgs, graphicsId, px, py, ...)
        return L.capture(heldOw)
      end
      return innerOw(graphicsId, px, py, ...)
    end
    OwSprites.freeRoamDrawHook = true
  end
  -- the same for the fallback sprite renderer the field view uses when the
  -- GBA overworld sprites are not ready: the player must be held still on
  -- either path, or the whole frame (player included) slides by the
  -- sub-pixel and the world appears to jitter around a wobbling player
  if SpriteRenderer and type(SpriteRenderer.draw) == "function"
     and not SpriteRenderer.freeRoamDrawHook then
    local innerSr = SpriteRenderer.draw
    local srArgs = { n = 0 }
    local function heldSr() return innerSr(unpack(srArgs, 1, srArgs.n)) end
    SpriteRenderer.draw = function(self, px, py, ...)
      local L = V.layer
      if L and (body or seam) and type(L.capture) == "function" and isPlayerAt(px, py) then
        C.packInto(srArgs, self, px, py, ...)
        return L.capture(heldSr)
      end
      return innerSr(self, px, py, ...)
    end
    SpriteRenderer.freeRoamDrawHook = true
  end
  -- the surf blob rides under the player: held still with it, or it would
  -- slide under the steady sprite by the sub-pixel every frame
  local FieldEffects = optional("src.core.game3.field_effects")
  if FieldEffects and type(FieldEffects.drawSurfBlob) == "function"
     and not FieldEffects.freeRoamBlobHook then
    local innerBlob = FieldEffects.drawSurfBlob
    local blobArgs = { n = 0 }
    local function heldBlob() return innerBlob(unpack(blobArgs, 1, blobArgs.n)) end
    FieldEffects.drawSurfBlob = function(...)
      local L = V.layer
      if L and (body or seam) and type(L.capture) == "function" then
        C.packInto(blobArgs, ...)
        return L.capture(heldBlob)
      end
      return innerBlob(...)
    end
    FieldEffects.freeRoamBlobHook = true
  end

  Player.freeRoamHook = true

  -- A follower mod's companion (Wilds of Hoenn, HG/SS or PMD art).
  -- With FREE ROAM on (lib/follow) it walks the player's real path, off the
  -- grid. Where it doesn't: 0.5.24's governor (lib/core's
  -- C.followerGovernor) -- each step timed by how far it really goes (Gen 3
  -- walks straight to its goal, two cells at once in half the step length
  -- when it can), a step back through the player held while they cross over
  -- it, and a steady facing. The field tick runs it after Player.update, so
  -- the player it follows is this frame's.
  local GenFollower = optional("src.world.game3.Follower")
  -- the free follower (lib/follow), guarded: if it cannot be set up the
  -- follower keeps 0.5.24's grid walk and the free walk is untouched
  local okLoad, Follow = pcall(V.require, "follow")
  if not okLoad then
    V.warn("follow load", Follow)
    Follow = nil
  end
  M.followers = {}
  if GenFollower and type(GenFollower.update) == "function"
     and not GenFollower.freeRoamPaceHook then
    local governed = C.followerGovernor(GenFollower.update, {
      hint = followHint,
      getNpc = function()
        return type(GenFollower.current) == "function" and GenFollower.current() or nil
      end,
      getPlayer = function() return Player end,
      straight = true,
      steadyFacing = true,
      enabled = enabled,
    })
    local okF, rec = false, nil
    if Follow then okF, rec = pcall(Follow.installGen3, GenFollower, governed) end
    if okF then
      M.followers[1] = rec
    else
      if Follow then V.warn("follow install", rec) end
      GenFollower.update = governed
    end
    GenFollower.freeRoamPaceHook = true
  end
  -- Untamed Advanced's own follower actor (found once that mod is loaded)
  if Follow then
    local okU, tick, uaRec = pcall(Follow.untamedAdvanced)
    if okU then
      untamedTick = tick
      M.followers[#M.followers + 1] = uaRec
    else
      V.warn("follow untamed advanced", tick)
    end
  end

  -- FLIGHT: the follower waits out the flight (its update paused, its actor
  -- out of the field's draw) and is made again beside the player on
  -- touchdown. Outermost, so the FREE and GRID followers both wait.
  if F and GenFollower and not GenFollower.freeRoamFlightHook then
    if type(GenFollower.update) == "function" then
      local waitUpdate = GenFollower.update
      GenFollower.update = function(...)
        if F.followersAway() then return end
        return waitUpdate(...)
      end
    end
    if type(GenFollower.actor) == "function" then
      local seenActor = GenFollower.actor
      GenFollower.actor = function(...)
        if F.followersAway() then return nil end
        local a = seenActor(...)
        -- (1.3.2) out with you on a roof: drawn over it, as you are (the
        -- engine makes this actor anew every frame)
        if type(a) == "table" and F.perched() then a.oamPriority = 1 end
        return a
      end
    end
    -- (1.3.4) and on the water, not talked to either
    F.unTalkable(GenFollower, "at")
    -- (1.3.4) talk reaches the follower a little further back
    local okFw, Follow = pcall(V.require, "follow")
    local Field = optional("src.core.game3.field")
    if okFw and Follow.addReach and Field and Collision then
      Follow.addReach(Field, "interact", function()
        if Player.moving then return nil end
        local d = ({ down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } })[Player.facing]
        if not d then return nil end
        local fx, fy = Player.cellX + d[1], Player.cellY + d[2]
        return Player.px + 8, Player.py + 8, Player.facing, fx, fy, Collision.isWalkable(fx, fy)
      end)
    end
    GenFollower.freeRoamFlightHook = true
  end

  -- Papermon's 3D field (1.6.0): roofs, clifftops, rocks and flights at their
  -- height in it. Last, so it sees every hook above as Papermon will
  if F then
    local okD, depth = pcall(V.require, "depth")
    if okD then
      local okI, on = pcall(depth.install, Player)
      if okI and on then V.depth = depth elseif not okI then V.warn("depth install", on) end
    else
      V.warn("depth load", depth)
    end
  end

  M.active = function() return enabled() end
  M.position = function()
    if body then return body.x, body.z end
    if type(Player.cellX) == "number" and type(Player.cellY) == "number" then
      return Player.cellX * CELL + 8, Player.cellY * CELL + 8
    end
    return nil
  end
  M._internal = {
    stepper = stepper,
    assertDir = assertDir,
    blankDirs = blankDirs,
    headingOf = headingOf,
    blockedCell = blockedCell,
    attempt = attempt,
    body = function() return body end,
  }
end

M.active = function() return false end
M.position = function() return nil end

-- the engine module this arm's hooks hang on: the live install is kept on it
-- (main.lua), so a reload of the mods (the dev F5 hot reload) finds the hooks
-- already there and hands them the new mod instead of installing a second set
M.anchor = function()
  local ok, m = pcall(require, "src.core.game3.player")
  if ok and type(m) == "table" then return m end
  return nil
end

return M
