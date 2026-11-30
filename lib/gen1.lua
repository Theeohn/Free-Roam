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
    if Collision.occupied(state.entities, cx, cy, p) then return "entity" end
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
    local why = cellVerdict(state, p, cx, cy)
    if why == nil then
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
    if why == "bounds" and state:checkEdgeExit(dir) then
      -- a map connection: the engine parked the player one cell before the
      -- landing cell mid-step; ride that step at the body's sideways offset
      if p.moving and p.targetX then
        startAt(p, along)
        seam = { dir = dir, perp = perp or 0, tx = p.targetX, ty = p.targetY, player = p }
      end
      return true
    end
    if why == "forced" then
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
       and state.onSlopeMap and state:onSlopeMap() then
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
      if why == "forced" then
        -- along the edge slides; a push (nearly) straight in lines the body
        -- up with the cell, a glide, then hands the step to the engine
        local side = math.abs(sx ~= 0 and dy or dx)
        local sideHit
        if sx ~= 0 then sideHit = hitY else sideHit = hitX end
        if side > 0.38 and not sideHit then p.facing = facing; return end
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

  -- the seam
  local OverworldState = require("src.world.OverworldController")
  if not OverworldState.freeRoamHook then
    local inner = OverworldState.handleInput
    function OverworldState:handleInput()
      followHint.fresh = false   -- set again by tick when the free walk drives
      V.followPace = nil         -- (the same, for the free follower)
      liveOw = self
      if V.option("enabled", true) == false then
        if pos then
          local p = self.player
          p.px, p.py = p.cellX * 16, p.cellY * 16
          p.turnArmed = true
          drop()
        end
        return inner(self)
      end
      return tick(self)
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

  -- A map connection crossed (by the free walk or the grid walk): the free
  -- follower carries its trail into the new map's coordinates (lib/follow).
  if type(OverworldState.crossConnection) == "function" and not OverworldState.freeRoamSeamHook then
    local innerCross = OverworldState.crossConnection
    function OverworldState:crossConnection(...)
      V.seamSerial = (V.seamSerial or 0) + 1
      return innerCross(self, ...)
    end
    OverworldState.freeRoamSeamHook = true
  end

  -- The party follower (Yellow's Pikachu, Vivid Worlds OG's companion on
  -- the same seam, or Untamed Tohjo's own follower NPC). FOLLOWER = FREE
  -- (lib/follow): it walks the player's real path, off the grid. FOLLOWER =
  -- GRID: 0.5.24's governor (lib/core's C.followerGovernor) -- each grid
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

return M
