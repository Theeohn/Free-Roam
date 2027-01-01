-- FREE ROAM / core: the generation-agnostic movement math.
--
-- Nothing in here touches the engine. It turns raw input into a heading and
-- resolves a circular body against a 16-px cell grid, given a caller-supplied
-- verdict for whether a cell blocks. Every arm (Gen 1, 2, 3) leans on the same
-- pieces so the FEEL -- the deadzone, the constant speed, the true 45-degree
-- diagonal, the sticky facing -- is identical across all three, and so the one
-- place that math can go wrong is unit-tested once.
--
-- Loaded as a plain chunk: `local C = dofile-equivalent`. The mod passes its
-- namespace in, but core needs none of it, so it ignores the vararg.

local C = {}

C.RADIUS = 5.5        -- the body as a circle in the ground plane. Half a cell
                      -- is 8, so 5.5 clears every one-cell corridor while still
                      -- reading as a body against a wall.
C.EPS = 0.01
C.STICK_DEAD = 0.28   -- past this the stick is a heading; below it, idle.
C.TIE = 0.18          -- how close to a 45-degree tie keeps the old facing.

-- ------- the heading: a UNIT vector or nil
--
-- Every caller multiplies it by the engine's own pace, so the magnitude of a
-- stick push can never become a speed. A feather touch and a hard shove return
-- the same unit vector; only the ANGLE differs.

-- The left stick's raw axes, the only place a full 360 can come from (the
-- engine quantises them into d-pad presses for the grid walk).
function C.stickHeading(input, dead)
  local ax = input and input.stickAxis
  if not ax then return nil end
  local x, y = ax.x or 0, ax.y or 0
  local mag = math.sqrt(x * x + y * y)
  if mag <= (dead or C.STICK_DEAD) then return nil end
  return x / mag, y / mag
end

-- Keys, the on-screen d-pad and a real d-pad all arrive as held buttons: eight
-- directions, normalised so a diagonal is not faster than a straight line.
-- With diagonals off it collapses to four-way but stays off-grid, keeping the
-- axis the body already shows so a corner does not snap the facing.
local INV_SQRT2 = 1 / math.sqrt(2)

function C.keyHeading(input, allowDiagonal, facing)
  local mx = (input:isDown("right") and 1 or 0) - (input:isDown("left") and 1 or 0)
  local my = (input:isDown("down") and 1 or 0) - (input:isDown("up") and 1 or 0)
  if mx == 0 and my == 0 then return nil end
  if mx ~= 0 and my ~= 0 then
    if not allowDiagonal then
      if facing == "left" or facing == "right" then my = 0 else mx = 0 end
    else
      return mx * INV_SQRT2, my * INV_SQRT2
    end
  end
  return mx, my
end

-- The resolved heading: stick first when analog is on and deflected, else keys.
function C.heading(input, o)
  o = o or {}
  -- the on-screen d-pad in DIAGONAL / 360 mode (lib/touch) wins while a
  -- finger is on it
  if C.touchHeading then
    local tx, ty = C.touchHeading()
    if tx then return tx, ty end
  end
  if o.analog ~= false then
    local sx, sy = C.stickHeading(input, o.dead)
    if sx then return sx, sy end
  end
  return C.keyHeading(input, o.diagonals ~= false, o.facing)
end

-- ------- facing: the heading as one of the grid's four directions
--
-- What the game (and the sprite sheet) reasons in: what A talks to, which way
-- a push leans, which walk frame draws. Near a 45-degree tie the body keeps
-- whichever point it already showed so a diagonal walk does not strobe; off a
-- tie the lead axis wins; on a tie with no prior match the vertical point wins
-- (the sheet has no diagonal, and a back/front view reads better than a
-- profile while walking into the screen).
function C.quantise(dx, dy, current, tie)
  tie = tie or C.TIE
  if dx == 0 and dy == 0 then return current or "down" end
  local ax, ay = math.abs(dx), math.abs(dy)
  local horiz = dx > 0 and "right" or "left"
  local vert = dy > 0 and "down" or "up"
  if dx == 0 then return vert end
  if dy == 0 then return horiz end
  if math.abs(ax - ay) <= tie * math.max(ax, ay)
     and (current == horiz or current == vert) then
    return current
  end
  return (ax > ay) and horiz or vert
end

-- The single dominant cardinal of a heading, for a native single-step call
-- that only understands up/down/left/right. Unlike quantise it has no sticky
-- tie: a native step wants the axis the body is actually travelling fastest
-- along this frame.
function C.cardinal(dx, dy)
  if (dx == 0 or dx == nil) and (dy == 0 or dy == nil) then return nil end
  if math.abs(dx) >= math.abs(dy) then
    return dx > 0 and "right" or "left"
  end
  return dy > 0 and "down" or "up"
end

-- ------- the slide: one axis at a time against a cell verdict
--
-- `blocked(cx, cz)` returns a reason string when that cell refuses the body or
-- nil when it may enter. Clamping at the first refusing cell's face is where
-- wall-sliding comes from: the blocked axis stops at the wall and the free one
-- keeps going, so a diagonal into a wall runs along it. Returns the new
-- coordinate and the refusal (or nil) so the caller can aim a push.

function C.slideX(x, z, dx, radius, blocked)
  if dx == 0 then return x, nil end
  radius = radius or C.RADIUS
  local nx = x + dx
  local z0 = math.floor((z - radius + C.EPS) / 16)
  local z1 = math.floor((z + radius - C.EPS) / 16)
  local edge = dx > 0 and math.floor((nx + radius) / 16)
               or math.floor((nx - radius) / 16)
  local hit = nil
  for zc = z0, z1 do
    hit = blocked(edge, zc)
    if hit then break end
  end
  if hit then
    if dx > 0 then nx = math.min(nx, edge * 16 - radius - C.EPS)
    else nx = math.max(nx, (edge + 1) * 16 + radius + C.EPS) end
  end
  return nx, hit
end

function C.slideZ(x, z, dz, radius, blocked)
  if dz == 0 then return z, nil end
  radius = radius or C.RADIUS
  local nz = z + dz
  local x0 = math.floor((x - radius + C.EPS) / 16)
  local x1 = math.floor((x + radius - C.EPS) / 16)
  local edge = dz > 0 and math.floor((nz + radius) / 16)
               or math.floor((nz - radius) / 16)
  local hit = nil
  for xc = x0, x1 do
    hit = blocked(xc, edge)
    if hit then break end
  end
  if hit then
    if dz > 0 then nz = math.min(nz, edge * 16 - radius - C.EPS)
    else nz = math.max(nz, (edge + 1) * 16 + radius + C.EPS) end
  end
  return nz, hit
end

-- 16 px per cell over the engine's own frames-per-cell: the px-per-frame the
-- grid walk itself covers. Whatever folds the bicycle, Cycling Road slope or a
-- movement.speed hook into that frame count carries through untouched.
function C.pace(framesPerCell)
  local frames = tonumber(framesPerCell)
  if not frames or frames < 1 then frames = 16 end
  return 16 / frames
end

-- TRUE PACE (option, default off): on foot, walk and run slower than the
-- engine. The factor is applied to the engine's OWN step length for this
-- step, so the bicycle, Gen 3's running shoes and any movement.speed mod are
-- slowed from whatever pace they set, never restated:
--
--   walking (16 frames a cell, or slower)   x 2/3   -> exactly 24 frames a
--     cell, 2 px every 3 frames
--   running (a pace faster than the walk:   x 8/11  -> the running shoes' 8
--     Gen 3's shoes, a run-button mod)          frames become exactly 11,
--                                                16 px every 11 frames
--
-- (0.5.2-0.5.22: 2/3 for both, 24 and 12; 0.5.23: 26 and 13; an earlier
-- 0.5.24: 28 and 14; 0.5.24-1.3.1: 27 and 12; 1.3.2: 24 and 11, a little
-- quicker.) Both are whole numbers of frames a cell, so every
-- landing falls on the same frame of the step. The whole-pixel position the
-- engine and other mods read still moves 0 or 1 pixel a frame walking and 1
-- or 2 running; the smooth scroll carries the fraction. The bicycle and
-- surf are never slowed: on Gen 2 and 3 those are the engine's own steps.
C.TRUE_PACE_WALK = 2 / 3
C.TRUE_PACE_RUN = 8 / 11
C.TRUE_PACE = C.TRUE_PACE_WALK   -- the walking factor, under its old name

-- the walk's own step length; any on-foot step shorter than this is a run
C.WALK_FRAMES = 16

-- the on-foot pace factor: 1 unless the option is on and the player is on
-- foot; then the walking or running factor, by the engine's step length
-- (frames a cell) for this step
function C.footFactor(on, onFoot, frames)
  if not (on and onFoot) then return 1 end
  local f = tonumber(frames)
  if f and f < C.WALK_FRAMES then return C.TRUE_PACE_RUN end
  return C.TRUE_PACE_WALK
end

-- On a Pokemon, off the grid, tiles a second (a frame is a 60th): the same in every game.
C.FLY_TILES, C.SURF_TILES, C.RIDE_TILES = 7, 6.3, 5.3
-- TRUE PACE on a Pokemon: the run's factor, like every step shorter than a walk's
function C.mountFactor(on) return on and C.TRUE_PACE_RUN or 1 end
-- px a frame on the water
function C.surfPace(on) return C.SURF_TILES * 16 / 60 * C.mountFactor(on) end

local unpackList = table.unpack or unpack

-- fill `t` with the call's results (t.n = how many) and return it; a table
-- the caller keeps, so a per-frame wrapper allocates nothing
function C.packInto(t, ...)
  local n = select("#", ...)
  for i = 1, n do t[i] = (select(i, ...)) end
  for i = n + 1, (t.n or 0) do t[i] = nil end
  t.n = n
  return t
end

-- The pace factors have no exact binary form, so adding them frame after
-- frame drifts a hair off the whole number they should hit (40 + 12 * 2/3
-- lands at 47.999999999999993, not 48), and a pixel step, cell crossing or
-- leg tick would then slip a frame late now and then. Snapping a value
-- within that rounding dust of a whole number back onto it keeps the beat
-- exact. Anything genuinely fractional is far outside the window: at TRUE
-- PACE the nearest a straight walk or run comes to a whole number without
-- being one is 1/11 of a pixel, five orders above it.
local DUST = 1e-7
function C.tidy(v)
  local r = math.floor(v + 0.5)
  if math.abs(v - r) < DUST then return r end
  return v
end

-- ------- the party follower
--
-- Every generation's native follower trails one cell behind: each time the
-- player enters a new cell, the cell they just left becomes its goal, and
-- it starts a step there, timed by the player's step length. That is right
-- for the grid walk. The free walk breaks three of its assumptions, and the
-- governor below (C.followerGovernor) wraps the follower's update to fix
-- each, on all three generations, without ever moving the player:
--
--   1. Timing. The player no longer enters a cell every step length: a
--      straight TRUE PACE walk takes 24 frames, a diagonal cuts corners. So
--      each step the engine starts is retimed, from how far it really goes
--      (Emerald and the other GBA games walk straight to the goal, up to two
--      cells at once in HALF the step length: a lunge) and how the player is
--      moving, to land as the player moves on (C.followerStepFrames).
--   2. Turning back. Reverse into the follower and the cell you just left is
--      now on the far side of you: the engine sends the follower straight
--      THROUGH you to it (on Emerald, at double speed), then back again.
--      Running and turning back and forth, it zips from side to side and you
--      seem to be shoved past it. A step that would start against the way
--      the player is going is cancelled before it is drawn, and one already
--      under way toward the player when they turn back is turned around,
--      from exactly where the follower stands, to the cell it came from: the
--      follower holds while you cross over it, then follows on the new side.
--      Stop on top of it and, after a moment, the held step is let through,
--      so it moves off you the way the game always does.
--   3. Facing (Gen 2 and 3, where facing is only how it is drawn). Cutting
--      corners, the follower's steps alternate sideways and down, so its
--      facing flipped every cell, and a follower mod that spaces its art out
--      behind the follower by facing (Wilds of Hoenn and Vivid Worlds OG,
--      PMD or HG/SS art) swung that art from side to side. Its facing now
--      points along the way it is really heading, toward the player, and
--      turns only when that way turns, with the same stickiness as the
--      player's own facing. (Gen 1 steers the step by its facing, so there
--      it is left alone.)

C.FOLLOW_MAX_SPAN = 1.5      -- a step lasts at most this many cell times
C.FOLLOW_CATCH_UP = 0.8      -- a follower more than a cell behind walks 1.25x
C.FOLLOW_AGAINST = -0.3      -- cos of the angle past which a step is "back"
C.FOLLOW_RELEASE = 8         -- frames standing on it before it moves off you

-- frames until floor(x / 16) changes, moving d a frame (nil when still)
local CROSS_EPS = 1e-9
local function axisFrames(x, d)
  if d > 1e-6 then
    local line = (math.floor(x / 16) + 1) * 16
    return math.max(1, math.ceil((line - x) / d - CROSS_EPS))
  elseif d < -1e-6 then
    local line = math.floor(x / 16) * 16
    return math.floor((x - line) / -d + CROSS_EPS) + 1
  end
  return nil
end

-- The hint an arm leaves each frame the free walk drives: how the body moved
-- (dx, dz a frame), how fast, how often it enters a cell along the grid,
-- and how many frames until it enters the next one. `fresh` says it is this
-- frame's; the motion stays for the frames after the walk stops, so a step
-- begun then is still timed at the player's last pace.
function C.newFollowHint()
  return { fresh = false, nextFrames = nil, speed = nil, steadyGrid = nil, dx = 0, dz = 0 }
end

function C.setFollowHint(h, x, z, dx, dz)
  local speed = math.sqrt(dx * dx + dz * dz)
  if speed < 1e-6 then h.fresh = false return end
  local fx, fz = axisFrames(x, dx), axisFrames(z, dz)
  local nextF = fx
  if fz and (not nextF or fz < nextF) then nextF = fz end
  h.nextFrames, h.speed, h.dx, h.dz = nextF, speed, dx, dz
  h.steadyGrid = 16 / (math.abs(dx) + math.abs(dz))
  h.fresh = true
end

-- The frames a follower step should take: `travel` px of it, `pending`
-- cells still to go to its goal (this step included), `straight` when the
-- generation walks straight to the goal (Gen 3) rather than a cell at a time,
-- `fresh` when the hint's frames-until-the-next-cell are this frame's.
--
--   Gen 1 / 2, a cell at a time: the longer of (frames until the player
--     enters their next cell) / pending and the player's average time per
--     cell along the grid (16 / (|dx| + |dz|): the follower walks the grid,
--     so it covers |dx| + |dz| of ground a frame to keep up). Never sooner
--     than the player moves on, so it never stands still between steps;
--     never quicker than the player's average, so the uneven spacing of cell
--     crossings at an in-between angle never turns into sprints.
--   Gen 3, straight to the goal: the longer of the frames until the player
--     enters their next cell and travel / the player's speed. Same pace as
--     the player, along the same line.
--
-- More than a cell behind, it walks a little faster (FOLLOW_CATCH_UP) to
-- close the gap, never the engine's double speed. A step that ends a frame
-- or two after the player moved on costs nothing: the next one is counted
-- from when it really starts. Capped at FOLLOW_MAX_SPAN cell times at the
-- player's speed, so a slow slide along a wall never hands it a step so long
-- that a turn would leave it behind.
function C.followerStepFrames(h, travel, pending, straight, fresh)
  local speed = h.speed
  if not (speed and speed > 1e-6 and travel and travel > 0) then return nil end
  local behind = straight and travel > 24 or (pending or 1) > 1
  local pace = behind and C.FOLLOW_CATCH_UP or 1
  local frames
  if straight then
    frames = travel * pace / speed
  else
    frames = (h.steadyGrid or 16 / speed) * pace
  end
  if fresh and h.nextFrames then
    local due = h.nextFrames / (straight and 1 or math.max(1, pending or 1))
    if due > frames then frames = due end
  end
  local cap = C.FOLLOW_MAX_SPAN * travel / speed
  if frames > cap then frames = cap end
  return math.max(1, math.floor(frames + 0.5))
end

-- Wrap a generation's follower update with the governor. `o`:
--   hint          the arm's follow hint (C.newFollowHint)
--   getNpc(...)   the follower npc, from the update's arguments (or nil)
--   getPlayer(...) the player table (px / py, the top-left in world px)
--   straight      the follower walks straight to its goal (Gen 3)
--   steadyFacing  its facing is only how it is drawn (Gen 2, Gen 3)
--   enabled()     the free walk is on
--   onStep(npc, frames, ...)  told after a step is retimed (Gen 1's legs)
-- Nothing here writes the player, or the follower's cell; a cancelled step
-- puts back exactly the fields the engine's start had just changed.
local SNAP = { "px", "py", "facing", "animClock", "grassShake", "inGrass",
  "stepDir", "fromX", "fromY", "idle" }

local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }

-- Turn a step under way around, to the cell it came from, without moving the
-- follower this frame. Gen 1 / 2 (`straight` false) step from cellX/cellY to
-- targetX/targetY by progress / stepFrames: swapping the two ends and
-- mirroring progress keeps it where it stands (Gen 1 also steers by facing,
-- so that turns too). Gen 3 walks fromX/fromY -> targetX * 16 by the same
-- fraction, cellX/cellY still the cell it left: it restarts from where it
-- stands, back to that cell, over the time the way back takes.
local function turnBack(npc, straight, speed)
  local L = tonumber(npc.stepFrames) or 16
  if straight then
    local backX, backY = npc.cellX * 16, npc.cellY * 16
    local dist = math.sqrt((backX - npc.px) ^ 2 + (backY - npc.py) ^ 2)
    npc.fromX, npc.fromY = npc.px, npc.py
    npc.targetX, npc.targetY = npc.cellX, npc.cellY
    npc.progress = 0
    npc.stepFrames = math.max(1, math.floor(dist / math.max(speed or 1, 1e-6) + 0.5))
  else
    local cx, cy = npc.cellX, npc.cellY
    npc.cellX, npc.cellY = npc.targetX, npc.targetY
    npc.targetX, npc.targetY = cx, cy
    npc.progress = math.max(0, L - (npc.progress or 0))
    if npc.stepDir then npc.stepDir = OPPOSITE[npc.stepDir] or npc.stepDir end
    if OPPOSITE[npc.facing] then npc.facing = OPPOSITE[npc.facing] end
  end
end

function C.followerGovernor(inner, o)
  local hint = o.hint
  local snap, snapNpc = {}, nil
  local deferred = nil        -- { npc, x, y }: a held step's goal
  local still = 0             -- frames the player has stood on the follower
  local out = { n = 0 }
  local function onTop(npc, p)
    if not (p and p.px and npc.px) then return false end
    return math.abs(p.px - npc.px) < 10 and math.abs(p.py - npc.py) < 10
  end
  return function(...)
    if o.enabled and not o.enabled() then return inner(...) end
    local npc0 = o.getNpc(...)
    local p = o.getPlayer(...)
    local fresh = hint.fresh
    hint.fresh = false
    -- a held step, let through once the player has stood on the follower
    if npc0 and deferred and deferred[1] == npc0 and not npc0.moving and not npc0.goalX then
      if not fresh and onTop(npc0, p) then
        still = still + 1
        if still >= C.FOLLOW_RELEASE then
          npc0.goalX, npc0.goalY = deferred[2], deferred[3]
          deferred, still = nil, 0
        end
      else
        still = 0
        if not onTop(npc0, p) then deferred = nil end
      end
    end
    snapNpc = npc0
    local wasMoving = npc0 and npc0.moving
    if npc0 then
      for i = 1, #SNAP do snap[i] = npc0[SNAP[i]] end
    end
    C.packInto(out, inner(...))
    local npc = o.getNpc(...)
    if npc and npc == snapNpc and not wasMoving and npc.moving
        and not npc.hopStep and not npc.jumping and not npc.marching then
      -- a step the engine started this frame
      local tx, ty = npc.targetX, npc.targetY
      local fromX = npc.fromX or (npc.cellX * 16)
      local fromY = npc.fromY or (npc.cellY * 16)
      local sx = (tx or npc.cellX) * 16 - (o.straight and fromX or npc.cellX * 16)
      local sy = (ty or npc.cellY) * 16 - (o.straight and fromY or npc.cellY * 16)
      local travel = math.sqrt(sx * sx + sy * sy)
      local back = false
      if fresh and travel > 0 and hint.speed then
        local dot = (sx * hint.dx + sy * hint.dz) / (travel * hint.speed)
        back = dot < C.FOLLOW_AGAINST
      end
      if back then
        -- cancel it: everything the start changed goes back, the goal is held
        local gx, gy = npc.goalX or tx, npc.goalY or ty
        for i = 1, #SNAP do npc[SNAP[i]] = snap[i] end
        npc.moving, npc.progress = false, 0
        npc.targetX, npc.targetY = nil, nil
        npc.goalX, npc.goalY = nil, nil
        deferred, still = { npc, gx, gy }, 0
      else
        if npc.goalX or tx then deferred = nil end
        local pending = 1
        if not o.straight and npc.goalX then
          pending = math.max(1, math.abs(npc.goalX - npc.cellX) + math.abs(npc.goalY - npc.cellY))
        end
        if travel > 0 then
          local frames = C.followerStepFrames(hint, travel, pending, o.straight, fresh)
          local old = tonumber(npc.stepFrames)
          if frames and old and old > 0 and frames ~= old then
            -- the engine already moved it this frame, at ITS length (on Gen 3
            -- a two-cell goal is half the step length: a lunge); the frames
            -- it has run stay, and where it stands is worked out again at the
            -- new length, by the engine's own formula
            local prog = npc.progress or 0
            npc.stepFrames = frames
            local t = math.min(1, prog / frames)
            if o.straight then
              npc.px = fromX + (tx * 16 - fromX) * t
              npc.py = fromY + (ty * 16 - fromY) * t
            else
              local moved = math.floor(prog * 16 / frames)
              npc.px = npc.cellX * 16 + (tx - npc.cellX) * moved
              npc.py = npc.cellY * 16 + (ty - npc.cellY) * moved
            end
          end
          if frames and o.onStep then o.onStep(npc, frames, ...) end
        end
      end
    end
    -- a step under way toward the player, against the way they are going
    -- now (they turned back into it): turn it around
    if npc and npc == snapNpc and wasMoving and npc.moving and fresh and hint.speed
        and not npc.hopStep and not npc.jumping and not npc.marching
        and npc.targetX and p and p.px and npc.px then
      local sx = npc.targetX * 16 - npc.px
      local sy = npc.targetY * 16 - npc.py
      local len = math.sqrt(sx * sx + sy * sy)
      if len > 1 then
        local dot = (sx * hint.dx + sy * hint.dz) / (len * hint.speed)
        local toward = sx * (p.px - npc.px) + sy * (p.py - npc.py)
        if dot < C.FOLLOW_AGAINST and toward > 0 then
          local gx, gy = npc.goalX, npc.goalY
          if gx then deferred, still = { npc, gx, gy }, 0 end
          npc.goalX, npc.goalY = nil, nil
          turnBack(npc, o.straight, hint.speed)
        end
      end
    end
    if o.steadyFacing and npc and p and p.px and npc.px then
      local vx, vy = p.px - npc.px, p.py - npc.py
      if vx * vx + vy * vy > 16 then
        npc.facing = C.quantise(vx, vy, npc.facing, C.TIE)
      end
    end
    return unpackList(out, 1, out.n)
  end
end

-- Gen 1's NPC legs run on a per-frame clock (animClock), not on the step, so
-- a follower taking longer than its native step would pump its legs faster
-- than its body moves. This thins the ticks by `rate` (native / actual step
-- length): of the clock's ticks, only that share are let through. Call once
-- a frame after the follower's update; it counts the ticks since the last
-- call, so it also catches the engine's own NPC loop and the step's burned
-- first frame.
function C.newLegThinner()
  local lastNpc, lastClock, acc = nil, 0, 0
  return function(npc, rate)
    if not npc then lastNpc = nil return end
    if npc ~= lastNpc then
      lastNpc, lastClock, acc = npc, npc.animClock or 0, 0
      return
    end
    local clock = npc.animClock or 0
    local ticks = clock - lastClock
    if rate and rate < 1 and ticks > 0 then
      for _ = 1, ticks do
        acc = C.tidy(acc + rate)
        if acc >= 1 then acc = acc - 1 else clock = clock - 1 end
      end
      npc.animClock = clock
    end
    lastClock = clock
  end
end

-- The walk-cycle (leg) cadence on a diagonal. A diagonal covers the same
-- ground per frame as a cardinal, but the sprite sheet has no diagonal frames,
-- so legs cycling at the full rate read as faster than the body is moving. The
-- cadence is scaled toward ANIM_DIAGONAL by how diagonal the heading is: 1.0 on
-- a cardinal, ANIM_DIAGONAL on a true 45, blended smoothly between so a stick
-- drifting off an axis never jolts the legs. Speed is untouched.
C.ANIM_DIAGONAL = 0.8
function C.animRate(hx, hz)
  local ax, az = math.abs(hx or 0), math.abs(hz or 0)
  local sum = ax + az
  if sum < 1e-9 then return 1 end
  local diag = 2 * math.min(ax, az) / sum          -- 0 cardinal .. 1 true 45
  return 1 - (1 - C.ANIM_DIAGONAL) * diag
end

-- ------- the stepper: a heading as a STREAM of cardinal steps
--
-- Gen 2 and Gen 3 both lock input for the whole of a native step, so the arms
-- there do not drive a pixel body -- they choose which cardinal the engine
-- should step next and let the untouched native step machine do the rest
-- (collision, encounters, warps, ledges, the bike and running-shoes pace, the
-- animation). A single heading cannot be one cardinal, so this turns it into
-- the right MIX over successive steps: a digital differential analyser. For a
-- 45-degree hold it alternates perfectly; for a 2-to-1 heading it spends two
-- steps on the long axis for every one on the short. The result tracks the
-- true heading at tile granularity. Deflection never enters -- the heading is
-- already a unit vector -- so the pace stays exactly the engine's own.
--
-- :choose is called once per step actually taken (callers gate it on the
-- player being idle), so the accumulator advances in step with the world and
-- does not drift while a step animates.
function C.newStepper()
  local ax, az = 0, 0
  return {
    reset = function() ax, az = 0, 0 end,
    choose = function(hx, hz)
      if not hx or (hx == 0 and hz == 0) then ax, az = 0, 0; return nil end
      -- L1-normalise the increments so they sum to exactly 1 each step; the
      -- long-run share of each axis is then |hx| : |hz|, and the accumulators
      -- stay bounded (summing the raw unit components, which total >1 on a
      -- diagonal, would let them drift and skew the ratio).
      local s = math.abs(hx) + math.abs(hz)
      ax = ax + math.abs(hx) / s
      az = az + math.abs(hz) / s
      local dir
      if ax >= az then
        dir = hx > 0 and "right" or "left"
        ax = ax - 1
      else
        dir = hz > 0 and "down" or "up"
        az = az - 1
      end
      return dir
    end,
  }
end

return C
