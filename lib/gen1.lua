-- FREE ROAM / Gen 1 arm.
--
-- On Gen 1 the overworld module src.world.OverworldController IS the running
-- singleton, and OverworldState:handleInput is the single frame-by-frame seam
-- the grid walk reads the pad through -- the same seam the engine's own
-- Cycling Road pull and collision warps live behind. So this arm wraps that
-- one method and runs a pixel-continuous body in its place, asking the
-- engine's own Collision the questions a grid step asks and firing the
-- engine's own landing pipeline (onStepComplete) once per cell crossed.
--
-- This is the original Free Roam behaviour, unchanged in substance; it now
-- draws its heading, facing, slide and pace from lib/core so all three
-- generations share one feel and one tested maths core.

local V = ...
local unpack = table.unpack or unpack
local C = V.core

local M = {}

function M.install()
  local Collision = require("src.world.Collision")
  local Runtime = require("src.mods.Runtime")

  -- the free position (player centre, world px) and the px/py we last wrote.
  -- If they differ from the player's, something else -- a warp, a script, a
  -- ledge hop -- moved them, and the free walk adopts rather than fights.
  local pos = nil
  local lastPx, lastPy = nil, nil
  local facing = nil
  local animAcc = 0       -- leg-cadence share carried between frames
  local layerPlayer = nil -- the player the free walk last drove
  local seam = nil        -- a map-connection step the free walk rides
  local followHint = C.newFollowHint()  -- the follower's step length (lib/core)
  local liveOw = nil      -- the overworld last seen (the free follower's player)

  -- the player's true centre, for the free follower (lib/follow): the free
  -- body's exact spot while it owns the player, else the engine's pixels
  V.playerCenter = function()
    local ow = liveOw
    local p = ow and ow.player
    if not (p and tonumber(p.px) and tonumber(p.py)) then return nil end
    if pos and not p.moving and p.px == lastPx and p.py == lastPy then
      return pos.x, pos.z
    end
    return p.px + 8, p.py + 8
  end

  local function adopt(p)
    pos = { x = p.px + 8, z = p.py + 8 }
    lastPx, lastPy = p.px, p.py
    facing = p.facing
  end

  local function drop()
    pos = nil
    animAcc = 0
    -- hand the whole-pixel grid walk a clean (unshifted) world
    if V.subpixel then V.subpixel.x, V.subpixel.y = 0, 0 end
  end

  -- what stands on (cx, cy) in the player's way: Collision.occupied (a mod
  -- may hook it), less the party follower, which never blocks the player
  -- (lib/follow's passesPlayer: it can be out of sight)
  local function occupant(ow, list, cx, cy, p)
    local e = Collision.occupied(list, cx, cy, p)
    if e == nil then return nil end
    local okF, Follow = pcall(V.require, "follow")
    if not (okF and type(Follow) == "table" and Follow.passesPlayer) then return e end
    if not Follow.passesPlayer(e, ow) then return e end
    return Follow.blocker(list, cx, cy, p, ow)
  end

  -- the same questions Collision.canMove asks for a grid step, asked of one
  -- cell; the player's OWN cell never blocks (it must always be free to leave
  -- wherever it stands). Returns "bounds" | "tile" | "entity" or nil.
  local function cellVerdict(state, p, cx, cy)
    local map = state.map
    if not map:inBounds(cx, cy) then return "bounds" end
    if not map:isWalkableCell(cx, cy) then
      if not (p.surfing and map:isWaterCell(cx, cy)) then return "tile" end
    end
    if Collision.pairBlocked
       and Collision.pairBlocked(map, p, p.cellX, p.cellY, cx, cy) then
      return "tile"
    end
    if occupant(state, state.entities, cx, cy, p) then return "entity" end
    -- (1.5.0) dry land seen from the water: the shore. The free body no
    -- longer glides over it half on the water; it stops where the Pokemon
    -- you surf on touches land, lines up with the tile and takes the game's
    -- own one-tile step onto it, which ends the surf as the cart's step does
    if p.surfing and not map:isWaterCell(cx, cy) then return "shore" end
    return nil
  end

  -- the movement.collision chain sees the boolean; a wrapper that flips it
  -- rewrites ctx.reason to say why (the engine's own reasons are bounds /
  -- tile / entity), so the hook stays a single-value middleware -- the exact
  -- shape Collision.canMove builds for a grid step, built here for one cell
  -- of the free walk's own sliding check. A mod that hooks that chain (a
  -- walk-through-walls cheat, a rule that adds a block) governs the free
  -- walk the same way it already governs the grid walk.
  local function passthrough(allowed) return allowed end

  -- Cells the engine moves the player through on its own grid: the spinner
  -- arrows (Viridian Gym, Rocket Hideout) and Seafoam's surf currents. The
  -- free body treats them as a wall; a firm push hands the step to the
  -- engine, which then runs the arrow or current exactly as the cart does.
  local function inList(list, cx, cy)
    for _, c in ipairs(list or {}) do
      if c.x == cx and c.y == cy then return true end
    end
    return false
  end

  local function forcedCell(state, p, cx, cy)
    local Game = require("src.core.Game")
    local field = Game.data and Game.data.field
    if not field or not state.map then return false end
    local id = state.map.id
    if field.spinners and inList(field.spinners[id], cx, cy) then return true end
    local sf = field.seafoam and field.seafoam[id]
    if sf and p.surfing then
      if inList(sf.currents, cx, cy) then return true end
      local e = sf.entryCurrent
      if e and e.x == cx and e.y == cy then return true end
      if sf.forcedExit and inList(sf.forcedExit.coords, cx, cy) then return true end
    end
    return false
  end

  local function blockedCell(state, p, cx, cy)
    if cx == p.cellX and cy == p.cellY then return nil end
    -- (1.6.3) never into a door or a cave from behind it (lib/flight)
    if V.flight and V.flight.behindEntrance(p.cellX, p.cellY, cx, cy) then return "tile" end
    local why = cellVerdict(state, p, cx, cy)
    if why == nil or why == "shore" then
      local okF, forced = pcall(forcedCell, state, p, cx, cy)
      if okF and forced then why = "forced" end
      if not okF then V.warnOnce("gen1.forced_cell", forced) end
    end
    if not Runtime.wantsHook("movement.collision") then return why end
    local dx, dy = cx - p.cellX, cy - p.cellY
    local dir = (dx == 1 and "right") or (dx == -1 and "left")
      or (dy == 1 and "down") or (dy == -1 and "up") or nil
    local ctx = { map = state.map, mover = p, dir = dir,
                  fromX = p.cellX, fromY = p.cellY, toX = cx, toY = cy,
                  reason = why }
    local allowed = Runtime.call("movement.collision", passthrough, why == nil, ctx)
    if allowed then return nil end
    return ctx.reason or why
  end

  -- for the free follower stepping round to the player's back (lib/trail):
  -- the way the player faces, and whether a cell is open by the engine's
  -- own tile and NPC rules alone (no movement.collision hook is asked: a
  -- look must never bump a mod's wild Pokemon into a battle)
  V.playerFacing = function()
    local p = liveOw and liveOw.player
    return p and p.facing
  end
  V.cellOpen = function(cx, cy)
    local ow = liveOw
    local p = ow and ow.player
    if not (p and ow.map) then return false end
    if cx == p.cellX and cy == p.cellY then return true end
    local okV, why = pcall(cellVerdict, ow, p, cx, cy)
    return okV and why == nil
  end

  -- one options table, refilled each call (C.heading reads it and is done
  -- with it before returning), instead of a new one every frame
  local headingOpts = {}
  local function heading(input)
    headingOpts.analog = V.option("analog", true) ~= false
    headingOpts.diagonals = V.option("diagonals", true) ~= false
    headingOpts.facing = facing
    return C.heading(input, headingOpts)
  end

  local function quantise(dx, dy, current) return C.quantise(dx, dy, current) end

  -- pace from the engine, never restated: Player:stepLength folds in the
  -- bicycle, the Cycling Road slope rule and any movement.speed hook.
  local function paceOf(p, dir)
    local frames = 16
    if type(p.stepLength) == "function" then
      local ok, value = pcall(p.stepLength, p, dir)
      value = ok and tonumber(value) or nil
      if value and value >= 1 then frames = value end
    end
    return C.pace(frames), frames
  end

  -- the grid game's blocked step is where half its verbs live: the map-edge
  -- crossing, the ledge hop, the boulder shove, the route-gate warp. Hand the
  -- engine the quantised direction and let its own handlers decide; each
  -- validates itself. Returns true when one took the frame over. The bonk is
  -- deliberately NOT restated: a free walk grazes rather than presses, and the
  -- wall stopping you is the feedback.
  -- start the engine's step (already begun) where the body stood along it
  local function startAt(p, along)
    if not (p.moving and along and along > 0) then return end
    local stepLen = p.stepFramesCur or p.stepFrames or 16
    p.progress = math.max(0, math.min(stepLen - 1, math.floor(along * stepLen / 16)))
    local d = Collision.DELTA and Collision.DELTA[p.facing]
    if d then
      local adv = math.floor(p.progress * 16 / stepLen)
      p.px = p.cellX * 16 + d[1] * adv
      p.py = p.cellY * 16 + d[2] * adv
    end
  end

  local function sideways(dir) return dir == "left" or dir == "right" end

  local function pushSpecials(state, dir, why, along, perp)
    local p = state.player
    p.facing = dir
    -- on a roof or a rock (lib/flight): its edge is a wall, nothing more (no
    -- ledge hop, edge exit or warp off it)
    if V.flight and V.flight.perched() then return false end
    if why == "bounds" and state:checkEdgeExit(dir) then
      -- a map connection: the engine parked the player one cell before the
      -- landing cell mid-step; ride that step at the body's sideways offset
      if p.moving and p.targetX then
        startAt(p, along)
        seam = { dir = dir, perp = perp or 0, tx = p.targetX, ty = p.targetY, player = p }
      end
      return true
    end
    if why == "forced" or why == "shore" then
      p.turnArmed = false
      local result = p:tryMove(dir, state.map, state.entities)
      if result == "moved" then
        startAt(p, along)
        return true
      end
      return false
    end
    if state:checkLedgeHop(dir) then return true end
    if state:checkBoulderPush(dir) then return true end
    if why ~= "entity" and state:canCollisionWarp() and not p.surfing then
      local Game = require("src.core.Game")
      local Warp = require("src.world.Warp")
      local w = Warp.onCollision(state.map, Game.data.field.warpCarpets,
                                 p.cellX, p.cellY, dir)
      if w then
        state:takeWarp(w.def)
        return true
      end
    end
    return false
  end

  -- the slide's cell verdict for this frame's state and player: one function
  -- for the whole session, pointed at them by tick, rather than a closure
  -- made every frame (the slide calls it synchronously, within tick)
  local bState, bPlayer = nil, nil
  local function blocked(cx, cy) return blockedCell(bState, bPlayer, cx, cy) end

  local function tick(state)
    local p = state.player
    local Game = require("src.core.Game")
    local input = Game.input

    state.bumpCooldown = math.max(0, (state.bumpCooldown or 0) - 1)

    if p.moving or p.inputLocked then
      drop()
      return
    end
    if not pos or p.px ~= lastPx or p.py ~= lastPy then adopt(p) end

    -- the free walk drives this frame: the smooth scroll may split the world
    -- pass around this player's sprite (lib/smoothscroll)
    V.layerSerial = (V.layerSerial or 0) + 1
    layerPlayer = p

    if input:wasPressed("a") then
      state:interact()
      return
    end
    if input:wasPressed("start") then
      require("src.core.Sound").play(Game.data, "Start_Menu")
      require("src.ui.Screens").push(Game, "StartMenu")
      return
    end

    local dx, dy = heading(input)
    local moving = dx ~= nil and (dx ~= 0 or dy ~= 0)

    -- Cycling Road's downhill pull: the free-walk restatement of the grid
    -- path's simulated PAD_DOWN, braked by holding A or B.
    if not moving and Game.save and Game.save.onBike
       and not (input:isDown("a") or input:isDown("b"))
       and state.onSlopeMap and state:onSlopeMap()
       and not (V.flight and V.flight.quickWaiting()) then
      dx, dy, moving = 0, 1, true
    end

    if not moving then
      p.turnArmed = true
      return
    end

    facing = quantise(dx, dy, facing or p.facing)
    p.facing = facing

    -- TRUE PACE: on foot, the walk or run factor for the engine's own step
    -- length (lib/core); the bicycle and surf never slow
    local basePace, frames = paceOf(p, facing)
    local foot = C.footFactor(V.option("truePace", false) == true,
      not (Game.save and Game.save.onBike) and not p.surfing, frames)
    -- RIDE (1.2.1): on the follower's back, 5.3 tiles a second, whatever the run
    if V.ridePace then foot = V.ridePace(frames, foot) end
    if p.surfing and not (Game.save and Game.save.onBike) then
      foot = C.surfPace(V.option("truePace", false) == true) / basePace
    end
    local pace = basePace * foot
    V.followPace, V.followNative = pace, basePace
    -- Constant speed in every direction (unit heading * pace): a diagonal moves
    -- 0.707 px/frame per axis, the same total speed as a cardinal, whatever the
    -- stick deflection. The diagonal JUDDER this used to cause is fixed at the
    -- pixel-write below, not by speeding the diagonal up.
    local vx, vy = dx * pace, dy * pace

    bState, bPlayer = state, p
    local ox, oz = pos.x, pos.z
    local hitX, hitY
    pos.x, hitX = C.slideX(pos.x, pos.z, vx, C.RADIUS, blocked)
    pos.z, hitY = C.slideZ(pos.x, pos.z, vy, C.RADIUS, blocked)
    if foot ~= 1 then pos.x, pos.z = C.tidy(pos.x), C.tidy(pos.z) end

    p.bumpFrames = 2

    -- Leg cadence. The engine's wall-bonk clock ticks animClock once per frame
    -- while bumpFrames is set; on a diagonal let only a share of those ticks
    -- through, by cancelling the engine's tick on the others (speed untouched).
    -- (slowed by the same TRUE PACE factor, so the legs match the body)
    animAcc = animAcc + C.animRate(dx, dy) * foot
    if foot ~= 1 then animAcc = C.tidy(animAcc) end
    if animAcc >= 1 then
      animAcc = animAcc - 1
    elseif (p.animClock or 0) > 0 then
      p.animClock = p.animClock - 1
    end

    -- Whole-pixel write: px/py are the contract every consumer of them has (the
    -- camera, the sprite blit, overlay anchors), so they round to the nearest
    -- pixel. The fractional remainder the rounding drops is handed to the
    -- smooth-scroll wrap (lib/smoothscroll), which rides it onto the world blit
    -- as a sub-pixel shift -- so the WHOLE-pixel part scrolls the crisp tiles
    -- and the SUB-pixel part scrolls the camera smoothly between them, summing
    -- back to the true continuous position. That is what removes the diagonal
    -- judder while keeping the exact constant speed.
    p.px = math.floor(pos.x - 8 + 0.5)
    p.py = math.floor(pos.z - 8 + 0.5)
    if V.subpixel then
      V.subpixel.x = (pos.x - 8) - p.px
      V.subpixel.y = (pos.z - 8) - p.py
    end
    lastPx, lastPy = p.px, p.py
    -- frames until the body enters its next cell, for the follower's step
    C.setFollowHint(followHint, pos.x, pos.z, pos.x - ox, pos.z - oz)

    local ncx = math.floor(pos.x / 16)
    local ncy = math.floor(pos.z / 16)
    if ncx ~= p.cellX or ncy ~= p.cellY then
      p.cellX, p.cellY = ncx, ncy
      state:onStepComplete()
      return
    end

    local why, dir
    if hitX and (not hitY or math.abs(vx) >= math.abs(vy)) then
      why, dir = hitX, (vx > 0 and "right" or "left")
    elseif hitY then
      why, dir = hitY, (vy > 0 and "down" or "up")
    end
    if why and math.max(math.abs(vx), math.abs(vy)) > 0.4 * pace then
      local sx = (dir == "right" and 1) or (dir == "left" and -1) or 0
      local sy = (dir == "down" and 1) or (dir == "up" and -1) or 0
      local cx, cz = p.cellX * 16 + 8, p.cellY * 16 + 8
      if why == "forced" or why == "shore" then
        -- along the edge slides; a push (nearly) straight in lines the body
        -- up with the cell, a glide, then hands the step to the engine.
        -- (1.5.0) the shore takes any push that leans into the land
        local side = math.abs(sx ~= 0 and dy or dx)
        local sideHit
        if sx ~= 0 then sideHit = hitY else sideHit = hitX end
        if side > (why == "shore" and 0.8 or 0.38) and not sideHit then p.facing = facing; return end
        local off = (sx ~= 0) and (cz - pos.z) or (cx - pos.x)
        local step = math.min(math.abs(off), pace)
        if sx ~= 0 then pos.z = pos.z + (off > 0 and step or -step)
        else pos.x = pos.x + (off > 0 and step or -step) end
        p.px = math.floor(pos.x - 8 + 0.5)
        p.py = math.floor(pos.z - 8 + 0.5)
        if V.subpixel then
          V.subpixel.x, V.subpixel.y = (pos.x - 8) - p.px, (pos.z - 8) - p.py
        end
        lastPx, lastPy = p.px, p.py
        if math.abs(off) - step > 0.05 then p.facing = facing; return end
        if sx ~= 0 then pos.z = cz else pos.x = cx end
      end
      local along = (sx ~= 0) and (pos.x - cx) * sx or (pos.z - cz) * sy
      local perp = (sx ~= 0) and (pos.z - cz) or (pos.x - cx)
      if pushSpecials(state, dir, why, along, perp) then
        drop()
        return
      end
      p.facing = facing
    end
  end

  -- ------- FLIGHT (lib/flight): the Gen 1 adapter ---------------------------
  --
  -- The flight body IS the free body (pos): one position, one smooth scroll,
  -- one seam ride. Everything here answers with the engine's own data.
  local F = V.flight
  local OverworldState = require("src.world.OverworldController")
  local COMPASS = { up = "north", down = "south", left = "west", right = "east" }
  local FIELD_ACTION = { fly = "FLY", cut = "CUT", surf = "SURF", strength = "STRENGTH",
    flash = "FLASH", softboiled = "SOFTBOILED" }

  local function gameOf() return require("src.core.Game") end

  -- the live overworld: the one last stepped, else the game's own
  local function owNow()
    if liveOw then return liveOw end
    local okG, Game = pcall(require, "src.core.Game")
    return okG and type(Game) == "table" and Game.overworld or nil
  end

  if V.openland and V.openland.wire then V.openland.wire(OverworldState, require("src.world.Map"), gameOf, owNow) end

  local Arm = {}
  Arm.center = function()
    local p = owNow() and owNow().player
    if not (p and tonumber(p.px)) then return nil end
    if pos and p.px == lastPx and p.py == lastPy then return pos.x, pos.z end
    return p.px + 8, p.py + 8
  end
  Arm.cell = function()
    local p = owNow() and owNow().player
    if not p then return nil end
    return p.cellX, p.cellY
  end
  -- (1.3.4) a line in the water. The game draws its far rod at ground level,
  -- so in the air that one is hidden and the ride draws the whole cast
  Arm.cast = function()
    local ow = owNow()
    local p = ow and ow.player
    if not (p and p.fishing) then return nil end
    local d = ({ down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } })[p.facing] or { 0, 1 }
    local air = F and F.phase() ~= "idle"
    if air and ow.fishing then ow.fishing.hideRod = true end
    return { facing = p.facing, rod = true, bite = (p.fishShakeDy or 0) ~= 0,
      cx = p.cellX + d[1], cy = p.cellY + d[2] }
  end
  -- (1.3.4) a ledge hop's lift, the same arc Player:pose draws
  local function hopOf(p)
    if not (p and p.hopFrames and p.hopFrames > 0) then return 0 end
    return -math.floor(10 * math.sin((1 - p.hopFrames / (p.hopTotal or 32)) * math.pi) + 0.5)
  end
  Arm.hop = function()
    local ow = owNow()
    return hopOf(ow and ow.player)
  end
  Arm.facing = function()
    local p = owNow() and owNow().player
    return p and p.facing
  end
  Arm.mapKey = function() return owNow() and owNow().map and owNow().map.id end
  -- (lib/places) the map's tileset: OVERWORLD, CAVERN, POKECENTER, ...
  Arm.mapClass = function()
    local ow = owNow()
    return ow and ow.map and ow.map.def and ow.map.def.tileset or nil
  end
  Arm.inBounds = function(cx, cy)
    local ow = owNow()
    return ow ~= nil and ow.map ~= nil and ow.map:inBounds(cx, cy) == true
  end
  -- A tile ruled by its own properties alone -- its tileset's passable,
  -- water, door and warp tile sets and the ledge tile pairs -- never by a
  -- list of places, so a mod's new map or tileset lands the same way.
  -- Plus nobody standing there.
  local function ledgeTile(ow, tile)
    local Game = gameOf()
    local field = Game.data and Game.data.field
    local tileset = ow.map.def and ow.map.def.tileset
    for _, ledge in ipairs(field and field.ledges or {}) do
      if (ledge.tileset or "OVERWORLD") == tileset and ledge.ledgeTile == tile then return true end
    end
    return false
  end
  local function tileSays(map, name, cx, cy)
    local f = map[name]
    if type(f) ~= "function" then return false end
    local ok, yes = pcall(f, map, cx, cy)
    return ok and yes == true
  end
  Arm.landable = function(cx, cy)
    local ow = owNow()
    local p = ow and ow.player
    local map = ow and ow.map
    if not (p and map) then return false end
    if not map:isWalkableCell(cx, cy) then return false end
    if tileSays(map, "isWaterCell", cx, cy) or tileSays(map, "isDoorTileCell", cx, cy)
       or tileSays(map, "isWarpTileCell", cx, cy) then
      return false
    end
    local okT, tile = pcall(map.cellTile, map, cx, cy)
    if okT and tile ~= nil and ledgeTile(ow, tile) then return false end
    if occupant(ow, ow.entities, cx, cy, p) then return false end
    return true
  end
  -- (1.6.3) a way in that opens to the south, outdoors: the game's own door
  -- tiles, which are its caves' mouths too
  Arm.entrance = function(cx, cy)
    local ow = owNow()
    local map = ow and ow.map
    if not (map and map:inBounds(cx, cy) and tileSays(map, "isDoorTileCell", cx, cy)) then return false end
    local MapMod = require("src.world.Map")
    if type(MapMod.isOutside) ~= "function" then return false end
    local Game = gameOf()
    local okF, sets = pcall(function()
      return require("src.world.FieldDefaults").field(Game and Game.data, "outsideTilesets")
    end)
    return MapMod.isOutside(map.def, okF and sets or nil) == true
  end
  Arm.isPlayer = function(m)
    local ow = owNow()
    return ow ~= nil and m ~= nil and m == ow.player
  end
  -- A perch (lib/flight): a whole roof cell -- all four of its 8x8 tiles in
  -- the tileset's ROOF palette group, the colour data the game paints its
  -- roofs by (PaletteFX.worldGroupAt, the same lookup the renderer makes)
  -- -- that cannot be walked on. Red / Blue / Yellow have no rock tiles in
  -- their water, so there are no rock perches here.
  local function roofGroupOf(map)
    local okP, PaletteFX = pcall(require, "src.render.PaletteFX")
    if not (okP and type(PaletteFX) == "table" and type(PaletteFX.worldPack) == "function"
       and type(PaletteFX.worldGroupAt) == "function") then
      return nil
    end
    local w = PaletteFX.worldPack()
    local tsId = map.def and map.def.tileset
    local group = w and w.roofGroup and tsId and w.roofGroup[tsId]
    if group == nil then return nil end
    return PaletteFX, tsId, group
  end
  -- The Pokemon League's roof on Indigo Plateau is drawn in the plateau's
  -- ground colours (no tile of it is in the ROOF group), so it is named
  -- here: the striped top and its lower edge (tile ids of PLATEAU; tile
  -- $03 alone is Route 23's rock, so this is the one map it holds on).
  local MAP_ROOF_TILES = {
    INDIGO_PLATEAU = { [0x03] = true, [0x0d] = true, [0x20] = true, [0x21] = true },
  }
  local function namedRoof(map, cx, cy)
    local set = MAP_ROOF_TILES[map.id]
    if not set or (map.def and map.def.tileset ~= "PLATEAU") then return false end
    for j = 0, 1 do
      for i = 0, 1 do
        if not set[map:tileAt(cx * 2 + i, cy * 2 + j) or -1] then return false end
      end
    end
    return true
  end
  -- Clifftops: the flat rock tops of the mountains and mesas (Route 9's
  -- pillars, Route 3's and Route 4's ranges, Route 23's stone terraces),
  -- which can't be walked on but can hold you. A cell counts when its tiles
  -- are the rock's own: the overworld's mountain texture and rim (three of
  -- four will do, for a rounded corner), the plateau's terrace top and its
  -- side posts (all four; the dark face under a terrace never). A lone cell
  -- (a post's cap) is no clifftop.
  local CLIFF_TILES = {
    OVERWORLD = { need = 3, set = { [0x01] = true, [0x02] = true, [0x11] = true, [0x1e] = true, [0x24] = true,
      [0x27] = true, [0x34] = true, [0x36] = true, [0x37] = true } },
    PLATEAU = { need = 4, set = { [0x03] = true, [0x0d] = true, [0x20] = true, [0x21] = true,
      [0x2e] = true, [0x2f] = true } },
  }
  local function cliffCell(map, cx, cy)
    local def = map.def
    local spec = CLIFF_TILES[def and def.tileset or ""]
    if not spec or not map:inBounds(cx, cy) or map:isWalkableCell(cx, cy) then return false end
    if namedRoof(map, cx, cy) then return false end
    local n = 0
    for j = 0, 1 do
      for i = 0, 1 do
        if spec.set[map:tileAt(cx * 2 + i, cy * 2 + j) or -1] then n = n + 1 end
      end
    end
    return n >= spec.need
  end
  local function cliffTop(map, cx, cy)
    if not cliffCell(map, cx, cy) then return false end
    return cliffCell(map, cx - 1, cy) or cliffCell(map, cx + 1, cy)
      or cliffCell(map, cx, cy - 1) or cliffCell(map, cx, cy + 1)
  end
  Arm.perchKind = function(cx, cy)
    local ow = owNow()
    local map = ow and ow.map
    if not (map and map:inBounds(cx, cy)) then return nil end
    -- (the land between the routes: its mountains are ground, their cliffs are none)
    if V.openland and V.openland.is(map.id) then return nil end
    if map:isWalkableCell(cx, cy) or tileSays(map, "isWaterCell", cx, cy) then return nil end
    if namedRoof(map, cx, cy) then return "roof" end
    if cliffTop(map, cx, cy) then return "top" end
    local PaletteFX, tsId, group = roofGroupOf(map)
    if not PaletteFX then return nil end
    local data = gameOf().data
    local ts = data and data.tilesets and data.tilesets[tsId]
    local sources = ts and ts.tileSources
    for j = 0, 1 do
      for i = 0, 1 do
        local tile = map:tileAt(cx * 2 + i, cy * 2 + j)
        if tile == nil or PaletteFX.worldGroupAt(tsId, map.id, tile, sources) ~= group then
          return nil
        end
      end
    end
    return "roof"
  end
  Arm.busyStep = function()
    local p = owNow() and owNow().player
    return p ~= nil and (p.moving == true or seam ~= nil)
  end
  Arm.departing = function()
    local ow = owNow()
    return ow ~= nil and (ow.flyAnim ~= nil or ow.teleportOut ~= nil)
  end

  -- a map edge: the engine's own connection, its landing cell taken as it is
  -- (the air does not care what is below), riding the body's sideways offset
  -- (1.9.9) the map over that edge, and the world as the story's look at it
  -- needs it (lib/story)
  Arm.ahead = function(dir)
    local ow = owNow()
    local conn = ow and ow.map and ow.map:connection(COMPASS[dir])
    if not conn then return nil end
    -- ...and the cell come to there
    local def, p, off = gameOf().data.maps[conn.map], ow.player, (conn.offset or 0) * 2
    if not (def and p and def.width and def.height) then return conn.map end
    if dir == "up" then return conn.map, p.cellX - off, def.height * 2 - 1
    elseif dir == "down" then return conn.map, p.cellX - off, 0
    elseif dir == "left" then return conn.map, def.width * 2 - 1, p.cellY - off end
    return conn.map, 0, p.cellY - off
  end
  Arm.maps = function() return gameOf().data and gameOf().data.maps end
  Arm.wild = function(map) return V.openland and V.openland.owner(map) or nil end
  -- out on the land between the routes (lib/openland_gen1): no map of the game's own
  Arm.stray = function()
    local ow = owNow()
    return ow ~= nil and ow.map ~= nil and V.openland ~= nil and V.openland.is(ow.map.id)
  end
  Arm.story = function(aside)
    local ow, Game = owNow(), gameOf()
    if not (ow and ow.map and Game.data and Game.save) then return nil end
    return V.require("story").gen1({ wild = V.openland and V.openland.owner or nil, data = Game.data, save = Game.save, can = function(move) return Arm.moveMon(move) ~= nil end, here = function()
      local p, last = ow.player, ow.lastOutdoor
      if aside then return nil end
      return ow.map.id, p.cellX, p.cellY, p.surfing == true, last and last.id or nil
    end })
  end
  Arm.cross = function(dir)
    local ow = owNow()
    local p = ow and ow.player
    if not (p and ow.map and type(ow.crossConnection) == "function") then return false end
    local conn = ow.map:connection(COMPASS[dir])
    if not conn then return false end
    local cx, cz = p.cellX * 16 + 8, p.cellY * 16 + 8
    local bx, bz = (pos and pos.x) or cx, (pos and pos.z) or cz
    local sx = (dir == "right" and 1) or (dir == "left" and -1) or 0
    local sy = (dir == "down" and 1) or (dir == "up" and -1) or 0
    local along = (sx ~= 0) and (bx - cx) * sx or (bz - cz) * sy
    local perp = (sx ~= 0) and (bz - cz) or (bx - cx)
    local MapMod = require("src.world.Map")
    local passable = MapMod.defPassable
    MapMod.defPassable = function() return true end
    local ok, crossed = pcall(ow.crossConnection, ow, dir, conn)
    MapMod.defPassable = passable
    if not ok then error(crossed, 0) end
    if crossed and p.moving then
      -- the seam step at flying speed (a cell at F.PACE)
      p.stepFramesCur = math.max(1, math.floor(16 / ((F and F.pace and F.pace()) or 2) + 0.5))
      startAt(p, along)
      seam = { dir = dir, perp = perp, tx = p.targetX, ty = p.targetY, player = p }
    end
    return crossed == true
  end

  -- the body to (x, z): whole pixels to the engine, the fraction to the
  -- smooth scroll, the cell kept honest -- and nothing landing on it
  Arm.write = function(x, z, f)
    local p = owNow() and owNow().player
    if not p then return end
    pos = pos or {}
    pos.x, pos.z = x, z
    p.px = math.floor(x - 8 + 0.5)
    p.py = math.floor(z - 8 + 0.5)
    if V.subpixel then
      V.subpixel.x, V.subpixel.y = (x - 8) - p.px, (z - 8) - p.py
    end
    lastPx, lastPy = p.px, p.py
    if f then facing = f; p.facing = f end
    p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
    p.bumpFrames = 0
    V.layerSerial = (V.layerSerial or 0) + 1
    layerPlayer = p
  end

  -- takeoff: off the bicycle (the rider sits, not pedals), or off the
  -- Pokemon being surfed on -- the same steps the engine takes when a surf
  -- ends on dry land (OverworldState:onStepComplete)
  Arm.prepare = function()
    local ow = owNow()
    local p = ow and ow.player
    if p and not pos then adopt(p) end
    local Game = gameOf()
    if Game.save and Game.save.onBike then
      Game.save.onBike = false
      V.try("gen1.flight_music", function()
        local Music = require("src.core.Music")
        Music.playMap(Game.data, owNow().map.id, false, false, Music.MAP_FADE)
      end)
    end
    if p and p.surfing then
      p.surfing = false
      if type(ow.syncSurfingPikachu) == "function" then V.try("gen1.flight_surf_pika", ow.syncSurfingPikachu, ow) end
      V.try("gen1.flight_surf_music", function()
        require("src.core.Music").setSurfing(Game.data, false)
      end)
    end
  end
  Arm.restore = function() end
  -- in the air: never surfing (whatever set it -- a seam's map load, a mod)
  -- Emerald Lens's family for this game (its SURF row: Mount.lensSurfKit)
  Arm.lensFamily = function() return "gb1" end
  Arm.keepDry = function()
    local ow = owNow()
    local p = ow and ow.player
    -- (nor on the bicycle: Cycling Road puts you on it)
    local save = gameOf() and gameOf().save
    if save and save.onBike then
      save.onBike = false
      V.try("gen1.flight_music", function()
        local Music = require("src.core.Music")
        Music.playMap(gameOf().data, owNow().map.id, false, false, Music.MAP_FADE)
      end)
    end
    if not (p and p.surfing) then return end
    p.surfing = false
    if type(ow.syncSurfingPikachu) == "function" then V.try("gen1.flight_surf_pika", ow.syncSurfingPikachu, ow) end
    V.try("gen1.flight_surf_music", function()
      require("src.core.Music").setSurfing(gameOf().data, false)
    end)
  end
  -- Cycling Road (lib/road): Route 17's hill, and what leads down to it on
  -- Routes 16 and 18 this side of their gates
  Arm.onRoad = function(cx, cy)
    local ow = owNow()
    local map = ow and ow.map
    if not (map and type(ow.onSlopeMap) == "function") then return false end
    if ow:onSlopeMap() then return true end
    local maps = gameOf().data and gameOf().data.maps or {}
    local edges = {}
    for dir, conn in pairs(map.def and map.def.connections or {}) do
      local id = type(conn) == "table" and (conn.map or conn.mapId) or conn
      if type(id) == "string" and ow:onSlopeMap(id) then
        local from = (type(conn) == "table" and tonumber(conn.offset) or 0) * 2
        edges[dir] = { from, from + (maps[id] and tonumber(maps[id].width) or 0) * 2 }
      end
    end
    if next(edges) == nil then return false end
    local function joins(dir, at)
      local e = edges[dir]
      return e and at >= e[1] and at < e[2]
    end
    return V.require("road").reaches(cx, cy, 0, function(x, y)
      return map:inBounds(x, y) and map:isWalkableCell(x, y) and not tileSays(map, "isWaterCell", x, y) and 0 or nil
    end, function(x, y)
      return (y == 0 and joins("north", x)) or (y == map.heightCells - 1 and joins("south", x)) or false
    end)
  end
  -- set down: on the road on the bicycle, as onto water on a Pokemon; anywhere
  -- else the ride down it is over, as after the game's own FLY
  local function roadAfter(cx, cy)
    local Game = gameOf()
    local save = Game and Game.save
    if not save then return end
    local owned = (save.inventory and tonumber(save.inventory.BICYCLE) or 0) > 0
    if not (F and F.state.target and F.state.target.perch) and owned and Arm.onRoad(cx, cy) then
      save.onBike, save.forcedBike = true, true
      V.try("gen1.flight_music", function()
        require("src.core.Music").playMap(Game.data, owNow().map.id, true)
      end)
    else
      save.forcedBike = nil
    end
  end
  Arm.land = function(cx, cy, f)
    local p = owNow() and owNow().player
    if not p then return end
    p.cellX, p.cellY = cx, cy
    p.px, p.py = cx * 16, cy * 16
    p.moving, p.targetX, p.targetY = false, nil, nil
    if f then p.facing = f; facing = f end
    pos = { x = cx * 16 + 8, z = cy * 16 + 8 }
    lastPx, lastPy = p.px, p.py
    if V.subpixel then V.subpixel.x, V.subpixel.y = 0, 0 end
    p.turnArmed = true
    V.try("gen1.cycling_road", roadAfter, cx, cy)
  end

  -- open water to land on already surfing: a party mon that can surf --
  -- taught it, or let by a mod (ow:partyKnows asks the same
  -- fieldmove.eligibility chain the party menu's SURF row does)
  Arm.surfMon = function()
    local ow = owNow()
    if not (ow and type(ow.partyKnows) == "function") then return nil end
    return Arm.moveMon("SURF")
  end
  -- who in the party can use a field move now (the engine's check, its Badge
  -- with it; another mod may say that it takes none: lib/hm)
  Arm.moveMon = function(move)
    local ow, Game = owNow(), gameOf()
    local ok, mon = pcall(ow.partyKnows, ow, move)
    if ok and type(mon) == "table" then return mon end
    if V.fieldMoves and V.require("hm").free(move) then
      return V.fieldMoves.eligibleMon(V.fieldMoves.arm(), Game, Game.save.party, move)
    end
    return nil
  end
  Arm.surfLandable = function(cx, cy)
    local ow = owNow()
    local map = ow and ow.map
    if not (map and ow.player) then return false end
    if not tileSays(map, "isWaterCell", cx, cy) then return false end
    if occupant(ow, ow.entities, cx, cy, ow.player) then return false end
    return Arm.surfMon() ~= nil
  end
  -- touch down already on the Pokemon's back: the ride's descent is the
  -- arrival, so no got-on text (trySurf's state, minus the dialogue)
  Arm.landOntoSurf = function(cx, cy, f)
    Arm.land(cx, cy, f)
    local ow = owNow()
    local p = ow and ow.player
    if not p then return end
    local Game = gameOf()
    if Game and Game.save then Game.save.onBike = false end
    p.surfing = true
    if type(ow.syncSurfingPikachu) == "function" then
      V.try("gen1.flight_surf_pika", ow.syncSurfingPikachu, ow)
    end
    V.try("gen1.flight_surf_music", function()
      local Music = require("src.core.Music")
      if ow.map and Game then Music.playMap(Game.data, ow.map.id, false, true) end
    end)
  end

  -- the surf ride (lib/flight): surfing on the water, not mid-hop, not fishing
  -- (the game draws its on-foot fishing pose there)
  Arm.surfRiding = function()
    local ow = owNow()
    local p = ow and ow.player
    return p ~= nil and p.surfing == true and not p.fishing
      and not (p.hopFrames and p.hopFrames > 0)
  end
  Arm.party = function()
    local Game = gameOf()
    return Game and Game.save and Game.save.party or nil
  end
  Arm.game = function() return gameOf() end

  -- (one list for the session, refilled per call: the flight asks every frame)
  local followerList = {}
  local function followerNpcs(ow)
    local out = followerList
    for i = #out, 1, -1 do out[i] = nil end
    if type(ow) ~= "table" then return out end
    local okP, PF = pcall(require, "src.world.PikachuFollower")
    if okP and type(PF) == "table" and type(PF.current) == "function" then
      local okC, npc = pcall(PF.current, ow)
      if okC and type(npc) == "table" then out[#out + 1] = npc end
    end
    local okU, Follow = pcall(V.require, "follow")
    if okU and Follow and Follow.findUntamed then
      local un = Follow.findUntamed(ow.npcs)
      if un then out[#out + 1] = un end
    end
    return out
  end
  Arm.followers = function() return followerNpcs(owNow()) end
  -- back beside the player on touchdown: on the player's cell, still, with
  -- nothing left to chase (it then steps out behind, as after a warp)
  Arm.placeFollowers = function()
    local ow = owNow()
    local p = ow and ow.player
    if not p then return end
    for _, npc in ipairs(followerNpcs(ow)) do
      npc.cellX, npc.cellY = p.cellX, p.cellY
      npc.px, npc.py = p.px, p.py
      npc.moving, npc.targetX, npc.targetY = false, nil, nil
      npc.goalX, npc.goalY, npc.idle = nil, nil, nil
    end
    if type(ow.pikachuTrail) == "table" then
      ow.pikachuTrail.x, ow.pikachuTrail.y = p.cellX, p.cellY
      ow.pikachuTrail.ledgeHop = nil
    end
  end

  Arm.openMenu = function()
    local Game = gameOf()
    require("src.core.Sound").play(Game.data, "Start_Menu")
    require("src.ui.Screens").push(Game, "StartMenu")
  end
  Arm.takeoffSound = function(mon)
    if type(mon) ~= "table" or not mon.species then return end
    local Game = gameOf()
    require("src.core.Sound").playCry(Game.data, mon.species)
  end

  -- the party submenu: which field move a row is (the game's rows carry an
  -- action, a mod's row a move), and FLY's row taken over
  Arm.rowMove = function(row)
    if type(row) ~= "table" or row.onSelect ~= nil then return nil end
    if row.action == "escape" then
      return row.move and tostring(row.move):upper():gsub("^MOVE_", "") or nil
    end
    if row.action ~= nil then return FIELD_ACTION[row.action] end
    if row.move ~= nil then return (tostring(row.move):upper():gsub("^MOVE_", "")) end
    return nil
  end
  -- the game's own field-move row (its party menu's `action`), not one a
  -- mod added for a move the Pokemon doesn't know (`move` alone)
  Arm.rowIsVanilla = function(row) return type(row) == "table" and row.action ~= nil end
  Arm.onWater = function()
    local ow = owNow()
    return ow ~= nil and ow.player ~= nil and ow.player.surfing == true
  end
  Arm.flyRow = function(row, onSelect)
    return { label = row.label or require("src.core.Strings")("FLY"), onSelect = onSelect }
  end
  -- (1.9.9) a forest is open to the sky, whatever the game files it under:
  -- free FLIGHT inside Viridian Forest. (Not the town map: that is no way out.)
  Arm.forest = function()
    local ow = owNow()
    return ow ~= nil and ow.map ~= nil and ow.map.id == "VIRIDIAN_FOREST"
  end
  -- the game's own FLY checks (start_sub_menus.asm .fly): THUNDERBADGE, then
  -- outdoors
  Arm.gate = function(game, mon)
    local Game = game or gameOf()
    local ow = Game.overworld or owNow()
    if not (ow and ow.map and ow.player) then return false, nil end
    local data = Game.data
    local romText = require("src.core.RomText")
    local FieldDefaults = require("src.world.FieldDefaults")
    local gates = FieldDefaults.constant(data, "hmBadges") or {}
    local badge = gates.FLY and gates.FLY.badge
    local inv = Game.save and Game.save.inventory or {}
    if badge and not inv[badge] and not V.require("hm").free("FLY") then
      return false, romText(data, "_NewBadgeRequiredText", nil)
    end
    local def = data.pokemon and data.pokemon[mon and mon.species]
    local name = (mon and mon.nickname) or (def and def.name) or "POKéMON"
    local MapMod = require("src.world.Map")
    local outside = MapMod.isOutside(ow.map.def, FieldDefaults.field(data, "outsideTilesets"))
    if not outside and not Arm.forest() then
      return false, romText(data, "_CannotFlyHereText", nil, name)
    end
    return true
  end
  -- anywhere FLY works (surfing included: off the Pokemon's back)
  Arm.canTakeOff = function() return true end
  -- FLIGHT or MAP, asked over the party menu (the same menu box the
  -- engine's own mod prompts use on Red and Gold); B goes back to it
  -- a state of WoobOS's on top (its modern menus' host, or one standing in
  -- over it): read raw, its states forward unknown keys to its menu
  local function woobOsTop(Game)
    local top = Game and Game.stack and Game.stack:top()
    return type(top) == "table" and (rawget(top, "woobOs") ~= nil or rawget(top, "woobOsAbove") ~= nil)
  end
  Arm.prompt = function(game, labels, onChoose)
    local Game = game or gameOf()
    -- WoobOS's modern party menu (an opaque state of its own on top: a box
    -- pushed over it shows on black): the question in its own window,
    -- through the game's text box it takes over, as two yes / no
    if woobOsTop(Game) and F and F.askTwice then
      local TextBox = require("src.render.TextBox")
      F.askTwice(function(text, cb)
        Game.stack:push(TextBox.new(Game, text, nil, { choice = function(yes) cb(yes == true) end }))
      end, onChoose)
      return
    end
    local Menu = require("src.ui.Menu")
    local items = {}
    for i, label in ipairs(labels) do
      local index = i
      items[i] = { label = label, onSelect = function() onChoose(index) end }
    end
    local menu = Menu.new(Game, items, { tx = 11, ty = 6, tw = 9, onCancel = function() onChoose(nil) end })
    Game.stack:push(menu)
  end
  -- MAP: the game's own FLY, exactly as its party menu runs it (the town
  -- map with the visited fly towns, then OverworldState:flyTo's departure)
  Arm.mapFly = function(game)
    local Game = game or gameOf()
    local ow = Game.overworld or owNow()
    -- (another mod's party screen -- WoobOS's: its menus closed first, as its
    -- own FLY leaves them, then the town map over the field)
    local partyMenu = Game.stack:top()
    local woob = woobOsTop(Game)
    if woob then
      Arm.closeMenus(Game)
      partyMenu = nil
    end
    require("src.ui.Screens").push(Game, "TownMap", { fly = true, onFly = function(mapId)
      local top = Game.stack:top()
      if partyMenu ~= nil and top == partyMenu then Game.stack:pop()
      elseif woob and type(top) == "table" and top.fly and top ~= ow then Game.stack:pop() end
      if ow then ow:flyTo(mapId) end
    end })
  end
  -- a message over the START menu (it stays open under it)
  Arm.landFirst = function(game, text)
    local Game = (type(game) == "table" and game.stack) and game or gameOf()
    local TextBox = require("src.render.TextBox")
    Game.stack:push(TextBox.new(Game, text))
  end
  Arm.refuse = function(game, text)
    if not text then return end
    local Game = game or gameOf()
    local TextBox = require("src.render.TextBox")
    Game.stack:push(TextBox.new(Game, text))
  end
  -- back to the field: the party menu and the start menu under it
  Arm.closeMenus = function(game)
    local Game = game or gameOf()
    local stack = Game.stack
    local ow = Game.overworld
    for _ = 1, 16 do
      local top = stack:top()
      if top == nil or top == ow then break end
      stack:pop()
    end
  end
  -- ------- achievements (lib/achievements, 1.2.0) -------------------------
  --
  -- The game's own FLY departing (its bird sweeping the player away), never
  -- Teleport or Dig (Arm.departing also counts those).
  Arm.flyDeparting = function()
    local ow = owNow()
    return ow ~= nil and ow.flyAnim ~= nil
  end
  Arm.isWater = function(cx, cy)
    local ow = owNow()
    local map = ow and ow.map
    if not (map and map:inBounds(cx, cy)) then return false end
    return tileSays(map, "isWaterCell", cx, cy)
  end
  -- Red / Blue / Yellow have no rocks in their water
  Arm.rockKind = function() return nil end
  -- The map's ground for a reachability walk: "water", "land" (walkable, a
  -- ledge, a door or warp, a tree CUT clears) or nil (a wall), and where
  -- play enters it: every warp and every edge with a connection.
  local EDGE = { north = true, south = true, east = true, west = true }
  Arm.reach = function()
    local ow = owNow()
    local map = ow and ow.map
    if not map then return nil end
    local W, H = map.widthCells, map.heightCells
    if not (tonumber(W) and tonumber(H)) then return nil end
    local ts = map.def and map.def.tileset
    local function cls(cx, cy)
      if not map:inBounds(cx, cy) then return nil end
      if tileSays(map, "isWaterCell", cx, cy) then return "water" end
      if map:isWalkableCell(cx, cy) then return "land" end
      local okT, tile = pcall(map.cellTile, map, cx, cy)
      if okT and tile ~= nil then
        if ledgeTile(ow, tile) then return "land" end
        if (ts == "OVERWORLD" and tile == 0x3d) or (ts == "GYM" and tile == 0x50) then return "land" end
      end
      if tileSays(map, "isDoorTileCell", cx, cy) or tileSays(map, "isWarpTileCell", cx, cy) then return "land" end
      return nil
    end
    local seeds = {}
    for _, w in ipairs((map.def and map.def.warps) or {}) do
      if tonumber(w.x) and tonumber(w.y) then seeds[#seeds + 1] = { w.x, w.y } end
    end
    local conns = map.def and map.def.connections
    if type(conns) == "table" then
      for dir, c in pairs(conns) do
        if c and EDGE[dir] then seeds[#seeds + 1] = { edge = dir } end
      end
    end
    return { W = W, H = H, cls = cls, seeds = seeds }
  end
  -- can this species learn `move` ("FLY" / "SURF") by TM / HM or level?
  -- nil when the game has no record of it
  Arm.learns = function(species, move)
    local Game = gameOf()
    local def = Game and Game.data and Game.data.pokemon and Game.data.pokemon[species]
    if type(def) ~= "table" then return nil end
    local num = move == "FLY" and 19 or 57
    for _, m in ipairs(def.tmhm or {}) do
      if m == move or tonumber(m) == num then return true end
    end
    for _, e in ipairs(def.learnset or {}) do
      local m = type(e) == "table" and (e.move or e[2]) or nil
      if m == move or tonumber(m) == num then return true end
    end
    return false
  end

  -- ------- RIDE (lib/ride, 1.2.1) ------------------------------------------
  local function speciesDef(mon)
    local Game = gameOf()
    local pk = Game and Game.data and Game.data.pokemon
    return type(mon) == "table" and type(pk) == "table" and pk[mon.species] or nil
  end
  -- its Pokedex height in inches (the game's own entry), else nil
  Arm.dexHeightIn = function(mon)
    local def = speciesDef(mon)
    local e = def and def.dexEntry
    if type(e) ~= "table" then return nil end
    if tonumber(e.heightM) then return tonumber(e.heightM) * 39.3701 end
    if tonumber(e.heightFt) then return tonumber(e.heightFt) * 12 + (tonumber(e.heightIn) or 0) end
    return nil
  end
  Arm.national = function(mon)
    local def = speciesDef(mon)
    return def and tonumber(def.dex) or nil
  end
  -- can it use FLY: it knows it, or the game's own FLY check (mods' ways in
  -- included) answers with this very Pokemon
  -- FLY for this Pokemon alone: true when it knows the move, "mod" when only
  -- the engine's fieldmove.eligibility chain (a mod's HM-without-teaching)
  -- grants it, false otherwise. Asked of a party of just this Pokemon, so
  -- another party member never answers for it. (The badge is the takeoff's
  -- own check, as on the party menu.)
  local function knowsFly(mon)
    for _, mv in ipairs(mon.moves or {}) do
      local id = type(mv) == "table" and (mv.id or mv.move) or mv
      if id == "FLY" or tonumber(id) == 19 then return true end
    end
    return false
  end
  Arm.canFly = function(mon)
    if type(mon) ~= "table" or mon.isEgg or mon.egg then return false end
    if knowsFly(mon) then return true end
    if not Runtime.wantsHook("fieldmove.eligibility") then return false end
    local Game = gameOf()
    local party = { mon }
    local ok, m = pcall(Runtime.call, "fieldmove.eligibility", function(_, ctx)
      return knowsFly(ctx.party[1]) and ctx.party[1] or nil
    end, "FLY", { save = Game and Game.save, data = Game and Game.data, party = party, moveId = "FLY" })
    if ok and m == mon then return "mod" end
    return false
  end
  -- the field is the player's: the overworld on top, nothing running
  Arm.fieldIdle = function()
    local ow = owNow()
    local Game = gameOf()
    if not (ow and Game and Game.stack) then return false end
    if Game.stack:top() ~= ow then return false end
    local runner = ow.runner
    if runner and runner.isRunning then
      local ok, running = pcall(runner.isRunning, runner)
      if ok and running then return false end
    end
    if ow.scriptMoves and #ow.scriptMoves > 0 then return false end
    if ow.engaging or ow.emote or ow.teleportOut or ow.flyAnim or ow.flyArrive or ow.flyFade then return false end
    local p = ow.player
    return p ~= nil and not p.moving and not p.inputLocked
  end
  -- a small windowed list over the field (the game's own ListMenu): cb(i), i
  -- 1-based, nil for B
  Arm.fieldChoice = function(labels, cb)
    local Game = gameOf()
    local ok, ListMenu = pcall(require, "src.ui.ListMenu")
    if not (ok and ListMenu and ListMenu.new and Game and Game.stack) then return false end
    local items = {}
    for i, label in ipairs(labels) do items[i] = { label = label } end
    local okM, menu = pcall(ListMenu.new, Game, "", items, {
      itemBox = true,
      onChoose = function(item, m)
        if m and m.close then pcall(m.close, m) end
        for i, it in ipairs(items) do if it == item then return cb(i) end end
        cb(nil)
      end,
      onCancel = function() cb(nil) end,
    })
    if not (okM and menu) then return false end
    return (pcall(Game.stack.push, Game.stack, menu))
  end
  Arm.fieldText = function(text, onDone)
    local Game = gameOf()
    local TextBox = require("src.render.TextBox")
    Game.stack:push(TextBox.new(Game, text, onDone))
  end
  Arm.biking = function()
    local Game = gameOf()
    return Game and Game.save and Game.save.onBike == true or false
  end
  Arm.surfing = function()
    local p = owNow() and owNow().player
    return p ~= nil and p.surfing == true
  end

  V.flightArm = Arm

  -- nothing lands while airborne: the seam step's arrival, a trainer's eyes
  if type(OverworldState.onStepComplete) == "function" and not OverworldState.freeRoamFlightHook then
    local innerLand = OverworldState.onStepComplete
    local stepping = false
    function OverworldState:onStepComplete(...)
      if F and F.airborne() then return end
      if not (F and F.perched()) then return innerLand(self, ...) end
      stepping = true
      local ok, a, b = pcall(innerLand, self, ...)
      stepping = false
      if not ok then error(a, 0) end
      return a, b
    end
    -- (1.6.2) on a roof, nothing the tile under it does to a walker: spinners,
    -- currents, the bicycle's gates, badge guards, ledges, the map's edge,
    -- boulders, doors and warp mats, and the map's own step scripts
    if F then
      -- (1.6.3) the game's own grid step: a door or a cave is no way down
      local okP, Player = pcall(require, "src.world.Player")
      if okP and type(Player) == "table" and type(Player.tryMove) == "function" and not Player.freeRoamEntranceHook then
        local tryMove = Player.tryMove
        Player.tryMove = function(self, dir, ...)
          if dir == "down" and not self.moving and F.behindEntrance(self.cellX, self.cellY, self.cellX, self.cellY + 1) then
            self.facing, self.bumpFrames = dir, self.stepFrames or 16
            return "blocked", "tile"
          end
          return tryMove(self, dir, ...)
        end
        Player.freeRoamEntranceHook = true
      end
    end
    if F and F.ground then
      F.ground(OverworldState, { no = { "checkForcedMovement", "checkSpinner", "checkBadgeGate",
        "checkSeafoamCurrent", "checkEdgeExit", "checkLedgeHop", "checkBoulderPush",
        "canCollisionWarp", "onSlopeMap" } })
      local okW, Warp = pcall(require, "src.world.Warp")
      if okW then F.ground(Warp, { none = { "onArrive", "onCollision" } }) end
      local okS, scripts = pcall(require, "data.scripts.init")
      if okS and type(scripts) == "table" and type(scripts.get) == "function" then
        local get = scripts.get
        scripts.get = function(...)
          if stepping and F.perched() then return nil end
          return get(...)
        end
      end
    end
    local innerSight = OverworldState.checkTrainerSight
    if type(innerSight) == "function" then
      function OverworldState:checkTrainerSight(...)
        if F and F.aloft() then return nil end
        return innerSight(self, ...)
      end
    end
    -- nobody is talked to from a roof or a rock either
    local innerTalk = OverworldState.interact
    if type(innerTalk) == "function" then
      function OverworldState:interact(...)
        if F and F.talkBlocked() then return nil end
        return innerTalk(self, ...)
      end
      -- (1.5.0) and stays the outermost word on the A press (lib/flight)
      if F and F.guardTalk then F.guardTalk(OverworldState, "interact", nil) end
    end
    -- the game's own Fly (the town map, chosen while airborne): the flight
    -- ends where it is and the cart's departure takes over
    local innerFlyTo = OverworldState.flyTo
    if type(innerFlyTo) == "function" then
      function OverworldState:flyTo(...)
        -- (Town Map Tourist: the next map entered is where FLY went)
        if V.ach and V.ach.flyStarted then V.try("gen1.ach_fly", V.ach.flyStarted) end
        if F and F.airborne() then F.abort("fly") end
        return innerFlyTo(self, ...)
      end
    end
    OverworldState.freeRoamFlightHook = true
  end

  -- the frame while airborne
  local function flightFrame(state)
    local Game = gameOf()
    state.bumpCooldown = math.max(0, (state.bumpCooldown or 0) - 1)
    F.tick(Game.input)
  end

  -- the seam
  if not OverworldState.freeRoamHook then
    local inner = OverworldState.handleInput
    function OverworldState:handleInput()
      followHint.fresh = false   -- set again by tick when the free walk drives
      V.followPace = nil         -- (the same, for the free follower)
      liveOw = self
      if F then
        V.try("gen1.flight_frame", F.frame, gameOf().input)
        if F.airborne() then
          local ok, err = pcall(flightFrame, self)
          if not ok then V.warn("gen1.flight", err); F.abort("failed") end
          return
        end
      end
      if V.option("enabled", true) == false then
        if pos then
          local p = self.player
          p.px, p.py = p.cellX * 16, p.cellY * 16
          p.turnArmed = true
          drop()
        end
        local r = inner(self)
        if F and F.perched() then V.try("gen1.perch_tick", F.perchTick, gameOf().input) end
        return r
      end
      local r = tick(self)
      -- (1.6.2) up on a roof: never held there by what is under it
      if F and F.perched() then V.try("gen1.perch_tick", F.perchTick, gameOf().input) end
      return r
    end
    OverworldState.freeRoamHook = true
  end

  -- The player's sprite draw. The smooth scroll shifts the world canvas by the
  -- sub-pixel remainder; the player, drawn into that canvas at whole pixels,
  -- would slide with it by up to half a game-pixel a frame. Handing the draw to
  -- the layer puts the player in its own unshifted canvas, between what was
  -- drawn before and after it, so it holds still on screen.
  -- the seam, after the engine's own step update each frame: the sideways
  -- offset back on the player (its fraction to the smooth scroll), and on
  -- landing the body rebuilt at that offset
  local function applySeam(p)
    local s = seam
    if not s or s.player ~= p then return end
    if p.moving then
      if p.targetX ~= s.tx or p.targetY ~= s.ty then seam = nil; return end
      local whole = math.floor(s.perp + 0.5)
      if sideways(s.dir) then
        p.py = p.cellY * 16 + whole
        if V.subpixel then V.subpixel.x, V.subpixel.y = 0, s.perp - whole end
      else
        p.px = p.cellX * 16 + whole
        if V.subpixel then V.subpixel.x, V.subpixel.y = s.perp - whole, 0 end
      end
      V.layerSerial = (V.layerSerial or 0) + 1
      layerPlayer = p
      return
    end
    seam = nil
    if p.cellX ~= s.tx or p.cellY ~= s.ty then return end
    local x, z = p.cellX * 16 + 8, p.cellY * 16 + 8
    if sideways(s.dir) then z = z + s.perp else x = x + s.perp end
    pos = { x = x, z = z }
    facing = p.facing
    p.px = math.floor(pos.x - 8 + 0.5)
    p.py = math.floor(pos.z - 8 + 0.5)
    if V.subpixel then
      V.subpixel.x, V.subpixel.y = (pos.x - 8) - p.px, (pos.z - 8) - p.py
    end
    lastPx, lastPy = p.px, p.py
    V.layerSerial = (V.layerSerial or 0) + 1
    layerPlayer = p
  end

  local okPl, PlayerCls = pcall(require, "src.world.Player")

  -- FLIGHT's ride, drawn in the player's own draw: the shadow, the mount,
  -- then the player (whatever sprite a mod gave them) seated on its back.
  -- Wrapped INSIDE the hold below, so the whole ride is held still with the
  -- player by the smooth scroll.
  if F and okPl and type(PlayerCls) == "table" and type(PlayerCls.draw) == "function"
     and not PlayerCls.freeRoamRideHook then
    local innerRide = PlayerCls.draw
    local rSelf, rPx, rPy = nil, 0, 0
    local rArgs = { n = 0 }
    local function standing() return 0 end
    local function rider(dx, dy)
      local me = rSelf
      me.px, me.py = rPx + dx + F.shift.x, rPy + dy + F.shift.y
      -- on the surf ride the player sits on the Pokemon's back: the on-foot
      -- sheet (not the game's surf sprite), standing
      -- (and on the ground ride, 1.2.1: seated on the follower, standing)
      local surf = F.seated()
      local wasSurf, wasPika, ownPhase
      if surf then
        wasSurf, wasPika, ownPhase = me.surfing, me.surfingPikachu, rawget(me, "walkPhase")
        me.surfing, me.surfingPikachu = false, false
        rawset(me, "walkPhase", standing)
      end
      -- (1.3.4) hopping while seated: the game would draw the hop's shadow
      -- under the raised rider, on the mount; it's drawn on the ground first
      -- (below) and left out here
      local keepShadow = nil
      if surf and me.hopFrames and me.hopFrames > 0 then
        keepShadow = rawget(me, "shadowImg")
        rawset(me, "shadowImg", false)
      end
      local ok, a, b = pcall(innerRide, me, unpack(rArgs, 1, rArgs.n))
      if surf and me.hopFrames and me.hopFrames > 0 then rawset(me, "shadowImg", keepShadow) end
      if surf then
        me.surfing, me.surfingPikachu = wasSurf, wasPika
        rawset(me, "walkPhase", ownPhase)
      end
      me.px, me.py = rPx, rPy
      if not ok then error(a, 0) end
      return a, b
    end
    -- the game's hop shadow (Player:draw), where it lies on the ground
    local function hopShadow(p, camX, camY)
      local okV, GameVersion = pcall(require, "src.core.GameVersion")
      local yellow = okV and GameVersion.isYellow() or false
      local G, img = love.graphics, p.shadowImg
      local sx = math.floor(p.px - camX)
      local sy = math.floor(p.py - camY) - 4 + 8 + (yellow and 4 or 0)
      G.draw(img, sx, sy)
      G.draw(img, sx + 16, sy, 0, -1, 1)
      if not yellow then
        G.draw(img, sx, sy + 16, 0, 1, -1)
        G.draw(img, sx + 16, sy + 16, 0, -1, -1)
      end
    end
    local function ride(self, ...)
      local owR = owNow()
      if not (F.visible() and owR and self == owR.player) then
        return innerRide(self, ...)
      end
      C.packInto(rArgs, ...)
      rSelf, rPx, rPy = self, self.px, self.py
      local camX, camY = tonumber(rArgs[1]) or 0, tonumber(rArgs[2]) or 0
      if F.seated() and (self.hopFrames or 0) > 0 and self.shadowImg then
        pcall(hopShadow, self, camX, camY)
      end
      local ok, a, b = pcall(F.drawRide, rPx, rPy, camX, camY, rider)
      self.px, self.py = rPx, rPy
      rSelf = nil
      if not ok then
        V.warnOnce("gen1.ride_draw", a)
        return innerRide(self, ...)
      end
      return a, b
    end
    -- (1.3.4) a cast: see F.castDraw
    local cArgs = { n = 0 }
    local cSelf, casting = nil, false
    local function probe()
      local ok, err = pcall(innerRide, cSelf, unpack(cArgs, 1, cArgs.n))
      if not ok then error(err, 0) end
    end
    local function drawCast()
      local sh = F.shift
      if (sh.x == 0 and sh.y == 0) or F.visible() then return ride(cSelf, unpack(cArgs, 1, cArgs.n)) end
      local me, kx, ky = cSelf, cSelf.px, cSelf.py
      me.px, me.py = kx + sh.x, ky + sh.y
      local ok, a, b = pcall(ride, me, unpack(cArgs, 1, cArgs.n))
      me.px, me.py = kx, ky
      if not ok then error(a, 0) end
      return a, b
    end
    function PlayerCls:draw(...)
      local owR = owNow()
      if casting or not (owR and self == owR.player and self.fishing) then
        if not casting then F.shift.x, F.shift.y = 0, 0 end
        return ride(self, ...)
      end
      C.packInto(cArgs, ...)
      cSelf, casting = self, true
      local ok, a, b = pcall(F.castDraw, self, probe, drawCast)
      casting = false
      if not ok then
        V.warnOnce("gen1.cast_draw", a)
        return ride(self, ...)
      end
      return a, b
    end
    PlayerCls.freeRoamRideHook = true
  end

  if okPl and type(PlayerCls) == "table" and type(PlayerCls.update) == "function"
     and not PlayerCls.freeRoamUpdateHook then
    local innerUpdate = PlayerCls.update
    function PlayerCls:update(...)
      local r1, r2 = innerUpdate(self, ...)
      if seam and seam.player == self then V.try("gen1.seam", applySeam, self) end
      return r1, r2
    end
    PlayerCls.freeRoamUpdateHook = true
  end
  if okPl and type(PlayerCls) == "table" and type(PlayerCls.draw) == "function"
     and not PlayerCls.freeRoamDrawHook then
    local innerDraw = PlayerCls.draw
    -- the held draw handed to the layer: one function and one argument
    -- table for the session, refilled each frame, instead of a new closure
    -- and table every frame the free walk drives (L.capture calls it before
    -- it returns, and the draw is never re-entered)
    local drawSelf, drawArgs = nil, { n = 0 }
    local function heldDraw()
      return innerDraw(drawSelf, unpack(drawArgs, 1, drawArgs.n))
    end
    function PlayerCls:draw(...)
      local L = V.layer
      if L and self == layerPlayer and (pos or seam) and type(L.capture) == "function" then
        drawSelf = self
        C.packInto(drawArgs, ...)
        return L.capture(heldDraw)
      end
      return innerDraw(self, ...)
    end
    PlayerCls.freeRoamDrawHook = true
  end

  -- (up on a range nobody walks to: no ledge down into what the story hasn't opened)
  local Ledges = V.try("gen1.ledges", require, "src.world.Collision")
  if type(Ledges) == "table" and type(Ledges.ledgeLanding) == "function" and not Ledges.freeRoamLedgeHook then
    local innerLedge = Ledges.ledgeLanding
    Ledges.ledgeLanding = function(map, ledges, x, y, dir, ...)
      local tx, ty, more = innerLedge(map, ledges, x, y, dir, ...)
      local F, ow = V.flight, owNow()
      if tx and F and F.state and F.state.high and ow and map == ow.map and ow.player and x == ow.player.cellX and y == ow.player.cellY then
        if map:inBounds(tx, ty) then
          if not F.footStep(tx, ty) then return nil end
        else
          local to = Arm.ahead and Arm.ahead(dir)
          if to and F.footGo(dir, to) == false then return nil end
        end
      end
      return tx, ty, more
    end
    Ledges.freeRoamLedgeHook = true
  end
  -- A map connection crossed (by the free walk or the grid walk): the free
  -- follower carries its trail into the new map's coordinates (lib/follow).
  if type(OverworldState.crossConnection) == "function" and not OverworldState.freeRoamSeamHook then
    local innerCross = OverworldState.crossConnection
    function OverworldState:crossConnection(dir, conn, ...)
      -- (up on a range, the edge to a map that the story hasn't opened)
      local F, up = V.flight, nil
      if F and F.footGo and type(conn) == "table" and conn.map and self == owNow() then
        local go, high = V.try("flight.foot_go", F.footGo, dir, conn.map)
        if go == false then return false end
        up = high and conn.map or nil
      end
      V.seamSerial = (V.seamSerial or 0) + 1
      local a, b, c = innerCross(self, dir, conn, ...)
      if a and up then F.footWent(up) end
      return a, b, c
    end
    OverworldState.freeRoamSeamHook = true
  end

  -- The party follower (Yellow's Pikachu, Vivid Worlds OG's companion on
  -- the same seam, or Untamed Tohjo's own follower NPC). With
  -- FREE ROAM on (lib/follow) it walks the player's real path, off the grid.
  -- Where lib/follow doesn't have it: 0.5.24's governor (lib/core's C.followerGovernor) -- each grid
  -- step timed to land as the player moves on, a step back through the
  -- player held while they cross over it. Gen 1 steers that grid step by
  -- the follower's facing, so its facing is left to the engine there, and
  -- its legs (a per-frame clock) are slowed to match a longer step.
  local okFol, Follower = pcall(require, "src.world.PikachuFollower")
  if okFol and type(Follower) == "table" and type(Follower.update) == "function"
     and not Follower.freeRoamPaceHook then
    local rawUpdate = Follower.update
    local legRate = 1
    local function current(ow)
      if type(Follower.current) ~= "function" then return nil end
      return Follower.current(ow)
    end
    local governed = C.followerGovernor(rawUpdate, {
      hint = followHint,
      getNpc = function(_, ow) return current(ow) end,
      getPlayer = function(_, ow) return ow and ow.player end,
      enabled = function() return V.option("enabled", true) ~= false end,
      onStep = function(_, frames, _, ow)
        local p = ow and ow.player
        local native = tonumber(p and (p.stepFramesCur or p.stepFrames)) or 16
        legRate = math.min(1, native / math.max(1, frames))
      end,
    })
    local thinLegs = C.newLegThinner()
    local out = { n = 0 }   -- reused every frame
    local function grid(game, ow, ...)
      C.packInto(out, governed(game, ow, ...))
      local npc = current(ow)
      if npc and not npc.moving then legRate = 1 end
      thinLegs(npc, npc and npc.moving and legRate or 1)
      return unpack(out, 1, out.n)
    end
    -- a scripted walk moving it (Bill's House, the Fan Club, Oak's Lab)
    local function scriptMoved(ow, npc)
      local moves = ow and ow.scriptMoves
      if type(moves) ~= "table" then return false end
      for i = 1, #moves do
        local mv = moves[i]
        if type(mv) == "table" and mv.entity == npc then return true end
      end
      return false
    end
    -- the free follower (lib/follow), guarded: if it cannot be set up the
    -- follower keeps 0.5.24's grid walk and the free walk is untouched
    local okF, err = pcall(function()
      local Follow = V.require("follow")
      local update, rec, recU = Follow.npcDriver({
        gen = 1, inner = rawUpdate, grid = grid,
        world = function(_, ow)
          if type(ow) == "table" then liveOw = ow end
          return ow
        end,
        current = current,
        owned = function(ow, npc)
          if ow.pikaHop then return false end
          if type(Follower.isFollowingDisabled) == "function"
             and Follower.isFollowingDisabled(ow) then
            return false
          end
          return not scriptMoved(ow, npc)
        end,
        ownedUntamed = function(ow, npc) return not scriptMoved(ow, npc) end,
      })
      Follower.update = update
      -- the world draw: a Wooble mod's art spacing turned along the heading
      Follow.wrapDrawMethod(OverworldState, { rec, recU })
      M.followers = { rec, recU }
    end)
    if not okF then
      V.warn("follow install", err)
      Follower.update = grid
    end
    Follower.freeRoamPaceHook = true
  end

  -- FLIGHT: no follower npc is drawn while aloft -- not even on the frame a
  -- map seam makes it anew (Yellow's Pikachu, a follower mod riding that seam,
  -- Untamed Tohjo's). The class draw, which the Pikachu's own draw calls too.
  local okNpc, NPC = pcall(require, "src.world.NPC")
  if F and okNpc and type(NPC) == "table" and type(NPC.draw) == "function" and not NPC.freeRoamFlightHook then
    local innerNpcDraw = NPC.draw
    local okFw, Follow = pcall(V.require, "follow")
    NPC.draw = function(self, ...)
      if F.followersAway() and (F.isFollowerHidden(self) or (okFw and Follow.isFollowerNpc(self))) then return end
      return innerNpcDraw(self, ...)
    end
    NPC.freeRoamFlightHook = true
  end
  -- (1.3.4) and on the water, not talked to either
  if F then
    local okOw, Ow = pcall(require, "src.world.OverworldController")
    -- (1.3.4) riding through tall grass, the feet strip isn't laid over you:
    -- it sits at ground level and cut the raised trainer off at the waist
    if F and okOw and type(Ow) == "table" and type(Ow.drawWorld) == "function" and not Ow.freeRoamRideGrassHook then
      local innerWorld = Ow.drawWorld
      Ow.drawWorld = function(self, ...)
        local map, p = self.map, self.player
        if not (F.visible() and p and map and type(map.isGrassCell) == "function") then
          return innerWorld(self, ...)
        end
        local own, test = rawget(map, "isGrassCell"), map.isGrassCell
        map.isGrassCell = function(m, cx, cy)
          if (cx == p.cellX and cy == p.cellY) or (cx == p.targetX and cy == p.targetY) then return false end
          return test(m, cx, cy)
        end
        local ok, r = pcall(innerWorld, self, ...)
        map.isGrassCell = own
        if not ok then error(r, 0) end
        return r
      end
      Ow.freeRoamRideGrassHook = true
    end
    if okOw then F.unTalkable(Ow, "npcAtCell") end
    local okFw, Follow = pcall(V.require, "follow")
    if okOw and okFw and Follow.addReach then
      -- (1.3.4) talk reaches the follower a little further back
      Follow.addReach(Ow, "interact", function(ow)
        local p = ow.player
        if not p or p.moving then return nil end
        local fx, fy = p:facingCell()
        return p.px + 8, p.py + 8, p.facing, fx, fy, ow.map:isWalkableCell(fx, fy)
      end)
    end
  end

  -- FLIGHT: the follower waits out the flight (hidden by lib/flight, its
  -- update paused) and is set down beside the player on touchdown. Outermost,
  -- so the FREE and GRID followers both wait.
  if F and okFol and type(Follower) == "table" and type(Follower.update) == "function"
     and not Follower.freeRoamFlightHook then
    local waitUpdate = Follower.update
    Follower.update = function(...)
      if F.followersAway() then return end
      return waitUpdate(...)
    end
    Follower.freeRoamFlightHook = true
  end

  -- live state the entry point exports read, plus the pure pieces the suite
  -- drives headlessly
  M.active = function() return pos ~= nil end
  M.position = function()
    if not pos then return nil end
    return pos.x, pos.z
  end
  M._internal = {
    tick = tick,
    quantise = quantise,
    heading = heading,
    blockedCell = blockedCell,
    paceOf = paceOf,
    position = function() return pos end,
    drop = drop,
    RADIUS = C.RADIUS,
    STICK_DEAD = C.STICK_DEAD,
  }
end

-- defaults before install (so exports are safe to call early)
M.active = function() return false end
M.position = function() return nil end

-- the engine module this arm's hooks hang on: the live install is kept on it
-- (main.lua), so a reload of the mods (the dev F5 hot reload) finds the hooks
-- already there and hands them the new mod instead of installing a second set
M.anchor = function()
  local ok, m = pcall(require, "src.world.OverworldController")
  if ok and type(m) == "table" then return m end
  return nil
end

return M
