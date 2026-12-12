-- FREE ROAM / trail: the free follower's path (pure maths, no engine).
--
-- Up to 0.5.24 a party follower stayed on the game's grid: each time the
-- player entered a cell it was sent one cell, to the cell they had left.
-- Under a free walk that reads as a stop-start shuffle, a staircase on every
-- diagonal and a jump on every turn. From 0.6.0 the follower walks the
-- player's REAL path instead, like a second free body:
--
--   * Breadcrumbs. Every frame the player's true centre is added to a short
--     trail (a point per pixel or so). The follower stands on that trail
--     GAP px of path behind the player -- one cell, the native spacing.
--   * Same pace. When the path grows longer than GAP, the follower moves
--     along it by exactly the difference: the player's own step, at the
--     player's own speed, through the same curve. A circle walked by the
--     player is a circle walked by the follower. Its step is capped at
--     CATCH_UP x the player's pace, so a held follower catches up smoothly,
--     never in a lunge.
--   * Walls. The trail is where the player's body really went, so the
--     follower never cuts a corner through a wall or a ledge.
--   * Turning back. Walk back the way you came and the newest point lands
--     next to an older one: the loop between them is cut away (CUT_RADIUS,
--     CUT_DETOUR). The path the follower has left to walk shrinks instead of
--     taking it out to the turning point and back THROUGH you. It holds
--     still while you cross over it, then follows on the new side -- the
--     same outcome 0.5.24 reached on the grid, here without a single jump.
--
-- Facing (the sheet has four directions) is the follower's own heading,
-- smoothed, quantised with the player's sticky 45-degree rule and held a few
-- frames before it turns, so a wobbling path never strobes the sprite. The
-- walk cycle runs on distance walked, slowed on diagonals like the player's.
--
-- Everything here works on plain numbers in fixed arrays: one trail is made
-- per follower and nothing is allocated per frame.

local V = ...
local C = V and V.core

local T = {}

T.GAP = 22             -- px of path kept between follower and player: about
                       -- 1.4 cells (1.3.4; one cell until then), room to turn
                       -- and face it
T.SPACING = 1          -- px between stored points
T.CUT_RADIUS = 3       -- the player back within this of an older point ...
T.CUT_DETOUR = 6       -- ... whose path to them is this much longer: cut the loop
T.CATCH_UP = 1.35      -- a frame's step is at most this share of the pace
T.MIN_PACE = 0.5       -- px a frame a held follower may always catch up at
T.PACE_CAP = 4         -- most px a frame the player's measured move counts for
T.MAX_LAG = 96         -- more path than this behind: set down LAG_KEEP behind
T.LAG_KEEP = 16        -- (that far past GAP)
T.CAP = 192            -- stored points before the arrays are compacted
T.FACE_HOLD = 3        -- frames a new facing must last before the sprite turns
T.WATCH = 12           -- standing, it turns to face a player at least this far off
T.WATCH_DELAY = 8      -- ... once it has stood this many frames
T.SMOOTH = 0.35        -- heading smoothing (share of the new direction per frame)
T.BACK_NEAR = 8        -- the player stopped this close on top of it ...
T.BACK_DELAY = 20      -- ... for this many frames: it steps off them, round
                       -- to their back (behind the way they face), GAP away
T.BACK_TO = 13         -- (the last resort, its own way back: this far off)
T.HISTORY = 48         -- px of its own walked path, and the player's, kept
T.BACK_PROBE = 4       -- px between the cells checked on the way round
T.NEAR = 10            -- never walks closer than this to the player ...
T.NEAR_SLACK = 24      -- ... and past this much path that close, re-roots the trail

local sqrt, floor, abs = math.sqrt, math.floor, math.abs

local function quantise(dx, dz, current)
  if C and C.quantise then return C.quantise(dx, dz, current, C.TIE) end
  if abs(dx) >= abs(dz) then return dx > 0 and "right" or "left" end
  return dz > 0 and "down" or "up"
end

local function animRate(dx, dz)
  if C and C.animRate then return C.animRate(dx, dz) end
  return 1
end

local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
T.OPPOSITE = OPPOSITE

function T.new()
  return {
    xs = {}, zs = {}, s = 1, e = 0,     -- stored points xs/zs[s..e]
    fx = nil, fz = nil,                 -- the follower's centre
    lastPX = nil, lastPZ = nil,         -- the player's centre last step
    gap = nil,                          -- this follower's GAP (nil: T.GAP)
    pace = 1,                           -- the player's last pace, px a frame
    moved = 0,                          -- px the follower moved this step
    dirX = 0, dirZ = 0,                 -- that move's unit direction
    hx = 0, hz = 1,                     -- smoothed heading
    facing = "down", pending = nil, pendingFor = 0,
    still = 0,                          -- frames since it last moved
    walk = 0,                           -- distance walked, cadence-weighted
    length = 0,                         -- path length follower -> player
    hxs = {}, hzs = {}, hn = 0,         -- its own walked path, newest last
    pxs = {}, pzs = {}, pn = 0,         -- the player's walked path, newest last
    rxs = {}, rzs = {}, rn = 0, ri = 1, -- the way round to the player's back
    rStraight = false,
    onTop = 0, backing = false,
  }
end

-- start over: the follower at (fx, fz), the player at (px, pz)
function T.reset(t, fx, fz, px, pz, facing)
  t.s, t.e = 1, 0
  t.fx, t.fz = fx, fz
  t.lastPX, t.lastPZ = px, pz
  t.moved, t.dirX, t.dirZ = 0, 0, 0
  t.still = 0
  if facing and OPPOSITE[facing] then t.facing = facing end
  t.pending, t.pendingFor = nil, 0
  t.hn, t.pn, t.rn, t.ri, t.onTop, t.backing = 0, 0, 0, 1, 0, false
  local vx, vz = px - fx, pz - fz
  local d = sqrt(vx * vx + vz * vz)
  if d > 1e-6 then
    t.hx, t.hz = vx / d, vz / d
  end
  t.length = d
end

-- shift everything by (dx, dz): a map seam re-expresses the same ground in
-- the next map's coordinates
function T.translate(t, dx, dz)
  if t.fx then t.fx, t.fz = t.fx + dx, t.fz + dz end
  if t.lastPX then t.lastPX, t.lastPZ = t.lastPX + dx, t.lastPZ + dz end
  local xs, zs = t.xs, t.zs
  for i = t.s, t.e do xs[i], zs[i] = xs[i] + dx, zs[i] + dz end
  local hxs, hzs = t.hxs, t.hzs
  for i = 1, t.hn do hxs[i], hzs[i] = hxs[i] + dx, hzs[i] + dz end
  local pxs, pzs = t.pxs, t.pzs
  for i = 1, t.pn do pxs[i], pzs[i] = pxs[i] + dx, pzs[i] + dz end
  local rxs, rzs = t.rxs, t.rzs
  for i = 1, t.rn do rxs[i], rzs[i] = rxs[i] + dx, rzs[i] + dz end
end

-- a walked path: a point a pixel, the oldest dropped past HISTORY;
-- returns the new count
local function record(xs, zs, n, x, z)
  if n > 0 then
    local dx, dz = x - xs[n], z - zs[n]
    if dx * dx + dz * dz < 1 then return n end
  end
  if n >= T.HISTORY then
    for i = 1, n - 1 do xs[i], zs[i] = xs[i + 1], zs[i + 1] end
    n = n - 1
  end
  n = n + 1
  xs[n], zs[n] = x, z
  return n
end

-- its own walked path
local function remember(t, x, z)
  t.hn = record(t.hxs, t.hzs, t.hn, x, z)
end

-- put (x, z) in front of the stored points (the follower is about to step
-- back from it, so the way forward runs through it again)
local function prepend(t, x, z)
  local xs, zs = t.xs, t.zs
  if t.s > t.e then
    t.s, t.e = 1, 1
    xs[1], zs[1] = x, z
    return
  end
  if t.s == 1 then
    for i = t.e, 1, -1 do xs[i + 1], zs[i + 1] = xs[i], zs[i] end
    t.e = t.e + 1
  else
    t.s = t.s - 1
  end
  xs[t.s], zs[t.s] = x, z
end

-- step back along its own walked path by up to `adv` px
local function backOff(t, adv)
  local hxs, hzs = t.hxs, t.hzs
  local fx, fz = t.fx, t.fz
  while adv > 1e-9 and t.hn > 0 do
    local n = t.hn
    local tx, tz = hxs[n], hzs[n]
    local dx, dz = tx - fx, tz - fz
    local len = sqrt(dx * dx + dz * dz)
    if len < 1e-9 then
      t.hn = n - 1
    elseif len <= adv then
      prepend(t, fx, fz)
      fx, fz = tx, tz
      adv = adv - len
      t.hn = n - 1
    else
      prepend(t, fx, fz)
      local k = adv / len
      fx, fz = fx + dx * k, fz + dz * k
      adv = 0
    end
  end
  t.fx, t.fz = fx, fz
end

-- (Slots outside s..e are never read, and are left as they are rather
-- than cleared: a table whose array keeps being emptied and refilled is
-- re-sized by the VM again and again, which is garbage every frame.)
local function compact(t)
  local xs, zs, s, e = t.xs, t.zs, t.s, t.e
  local n = e - s + 1
  for i = 1, n do xs[i], zs[i] = xs[s + i - 1], zs[s + i - 1] end
  t.s, t.e = 1, n
end

local function push(t, x, z)
  if t.e >= T.CAP then compact(t) end
  local e = t.e + 1
  t.xs[e], t.zs[e] = x, z
  t.e = e
end

-- The loop the player just closed, if any: the EARLIEST stored point (or
-- the follower itself, index s - 1) within CUT_RADIUS of the player whose
-- path to the player is at least CUT_DETOUR longer than the straight line.
-- Walked from the head backwards, so each point's path length is a running
-- sum. Returns the index to keep up to, or nil.
local function loopCut(t, px, pz)
  local xs, zs, s, e = t.xs, t.zs, t.s, t.e
  local r2 = T.CUT_RADIUS * T.CUT_RADIUS
  local acc = 0
  local ax, az = px, pz
  local found = nil
  for i = e, s, -1 do
    local x, z = xs[i], zs[i]
    local sx, sz = ax - x, az - z
    acc = acc + sqrt(sx * sx + sz * sz)
    local dx, dz = px - x, pz - z
    local d2 = dx * dx + dz * dz
    if d2 < r2 and acc - sqrt(d2) > T.CUT_DETOUR then found = i end
    ax, az = x, z
  end
  -- the follower's own spot
  local sx, sz = ax - t.fx, az - t.fz
  acc = acc + sqrt(sx * sx + sz * sz)
  local dx, dz = px - t.fx, pz - t.fz
  local d2 = dx * dx + dz * dz
  if d2 < r2 and acc - sqrt(d2) > T.CUT_DETOUR then found = s - 1 end
  return found
end

-- ---- round to the player's back -------------------------------------------

local BEHIND = { up = { 0, 1 }, down = { 0, -1 }, left = { 1, 0 }, right = { -1, 0 } }
T.BEHIND = BEHIND

local function routeAdd(t, x, z)
  local n = t.rn + 1
  t.rxs[n], t.rzs[n] = x, z
  t.rn = n
end

-- every cell a straight walk from (ax, az) to (bx, bz) passes over is one
-- the game would let a body into (the player's own always is)
local function lineOpen(open, ax, az, bx, bz, pcx, pcz)
  local dx, dz = bx - ax, bz - az
  local steps = math.max(1, math.ceil(sqrt(dx * dx + dz * dz) / T.BACK_PROBE))
  for i = 1, steps do
    local k = i / steps
    local cx, cz = floor((ax + dx * k) / 16), floor((az + dz * k) / 16)
    if not (cx == pcx and cz == pcz) then
      local ok, yes = pcall(open, cx, cz)
      if not (ok and yes) then return false end
    end
  end
  return true
end

-- The way round to the player's back, GAP behind the way they face:
--   1. straight there, when every cell on the way is open (`open`, the
--      arm's tile-only check: no mod hook is asked, so no wild Pokemon
--      standing there is ever bumped into a battle by a look);
--   2. else back along the player's own walked path (they were just there),
--      from about where the follower stands;
--   3. else nothing (it steps back along its own way, as before).
local function planBack(t, px, pz, facing, open, gap)
  t.rn, t.ri, t.rStraight = 0, 1, false
  local b = BEHIND[facing]
  if b and type(open) == "function" then
    local tx, tz = px + b[1] * gap, pz + b[2] * gap
    if lineOpen(open, t.fx, t.fz, tx, tz, floor(px / 16), floor(pz / 16)) then
      routeAdd(t, tx, tz)
      t.rStraight = true
      return true
    end
  end
  -- back along the player's own path, as far as it keeps going behind them
  -- (it may have turned back on itself further on): up to GAP of path
  if t.pn > 0 then
    local ex, ez = t.fx - px, t.fz - pz
    local from = sqrt(ex * ex + ez * ez)
    local acc, ax, az = 0, px, pz
    local best, bestN = -1e9, 0
    for i = t.pn, 1, -1 do
      local x, z = t.pxs[i], t.pzs[i]
      local sx, sz = x - ax, z - az
      acc = acc + sqrt(sx * sx + sz * sz)
      ax, az = x, z
      local along = b and ((x - px) * b[1] + (z - pz) * b[2]) or acc
      if along < best - 1 then break end           -- turning back: stop
      if acc >= from then
        routeAdd(t, x, z)
        if along > best then best, bestN = along, t.rn end
      end
      if acc >= gap then break end
    end
    t.rn = bestN
    if t.rn > 0 and best >= T.BACK_NEAR then return true end
    t.rn = 0
  end
  return false
end

-- walk the planned way round by up to `adv` px; true once it is done. The
-- spots it leaves are put in front of its path, so the way forward runs
-- through them again when the player sets off.
local function followRoute(t, adv)
  while adv > 1e-9 and t.ri <= t.rn do
    local tx, tz = t.rxs[t.ri], t.rzs[t.ri]
    local dx, dz = tx - t.fx, tz - t.fz
    local len = sqrt(dx * dx + dz * dz)
    if len < 1e-9 then
      t.ri = t.ri + 1
    else
      prepend(t, t.fx, t.fz)
      if len <= adv then
        t.fx, t.fz = tx, tz
        adv = adv - len
        t.ri = t.ri + 1
      else
        local k = adv / len
        t.fx, t.fz = t.fx + dx * k, t.fz + dz * k
        adv = 0
      end
    end
  end
  return t.ri > t.rn
end

local function pathLength(t, px, pz)
  local xs, zs = t.xs, t.zs
  local L, ax, az = 0, t.fx, t.fz
  for i = t.s, t.e do
    local x, z = xs[i], zs[i]
    local dx, dz = x - ax, z - az
    L = L + sqrt(dx * dx + dz * dz)
    ax, az = x, z
  end
  local dx, dz = px - ax, pz - az
  return L + sqrt(dx * dx + dz * dz)
end

-- move the follower `adv` px along the path (never past the player)
local function advance(t, adv, px, pz)
  local xs, zs = t.xs, t.zs
  local fx, fz = t.fx, t.fz
  while adv > 1e-9 do
    local tx, tz
    local last = t.s > t.e
    if last then tx, tz = px, pz else tx, tz = xs[t.s], zs[t.s] end
    local dx, dz = tx - fx, tz - fz
    local len = sqrt(dx * dx + dz * dz)
    if len <= adv then
      fx, fz = tx, tz
      adv = adv - len
      remember(t, fx, fz)
      if last then break end
      t.s = t.s + 1
    else
      local k = adv / len
      fx, fz = fx + dx * k, fz + dz * k
      adv = 0
      remember(t, fx, fz)
    end
  end
  if t.s > t.e then t.s, t.e = 1, 0 end
  t.fx, t.fz = fx, fz
end

-- One frame. (px, pz): the player's true centre; pace: the player's pace
-- this frame in px (nil: measured from the move); facing: the player's
-- (for the step round to their back); open(cx, cz): may a body stand in
-- that cell (nil: not known, so the way round takes the player's own path).
-- Returns the px the follower moved.
function T.step(t, px, pz, pace, facing, open)
  if not t.fx then T.reset(t, px, pz, px, pz) end
  local ox, oz = t.fx, t.fz
  local mx, mz = px - (t.lastPX or px), pz - (t.lastPZ or pz)
  local pmoved = sqrt(mx * mx + mz * mz)
  t.lastPX, t.lastPZ = px, pz
  -- the pace to keep up with: the arm's, or what the player really moved
  -- (a ledge hop or a scripted walk the arm does not drive), held to a
  -- walking step so a one-off nudge of the player never becomes a lunge
  pace = tonumber(pace) or 0
  local measured = pmoved < T.PACE_CAP and pmoved or T.PACE_CAP
  if measured > pace then pace = measured end
  if pace > 1e-6 then t.pace = pace end
  t.pn = record(t.pxs, t.pzs, t.pn, px, pz)

  -- record: the player's spot, after cutting any loop they just closed
  local lx, lz
  if t.e >= t.s then lx, lz = t.xs[t.e], t.zs[t.e] else lx, lz = t.fx, t.fz end
  local gx, gz = px - lx, pz - lz
  if gx * gx + gz * gz >= T.SPACING * T.SPACING then
    local keep = loopCut(t, px, pz)
    if keep then
      t.e = keep
      if t.e < t.s then t.s, t.e = 1, 0 end
    end
    push(t, px, pz)
  end

  -- follow: walk the path down to GAP
  local gap = tonumber(t.gap) or T.GAP
  local L = pathLength(t, px, pz)
  local over = L - gap
  -- stepping round to the player's back while they stand: that walk is
  -- its own, and the path it leaves behind must not pull it back in
  if t.backing == "round" and pmoved <= 1e-3 then over = 0 end
  local ex0, ez0 = px - t.fx, pz - t.fz
  if over > 1e-9 and ex0 * ex0 + ez0 * ez0 < T.NEAR * T.NEAR then
    -- the player is going round in a knot right next to it (a stick spun
    -- in place): it waits, and the knot is dropped from its path
    if over > T.NEAR_SLACK then
      t.s, t.e = 1, 0
      push(t, px, pz)
      L = sqrt(ex0 * ex0 + ez0 * ez0)
    end
    over = 0
  end
  if over > 1e-9 then
    local adv
    if over > T.MAX_LAG then
      adv = over - T.LAG_KEEP
    else
      local cap = math.max(t.pace or 1, T.MIN_PACE) * T.CATCH_UP
      adv = over < cap and over or cap
    end
    advance(t, adv, px, pz)
    L = L - adv
  end

  -- stopped on top of it: after a moment it steps off the player, round
  -- to their back (the game sends it off you too; this way it never ends
  -- up standing in front of them)
  local ex, ez = px - t.fx, pz - t.fz
  local near = ex * ex + ez * ez
  local stepPace = math.min(t.pace or 1, 1)
  if pmoved > 1e-3 or over > 1e-9 then
    t.onTop, t.backing = 0, false
  elseif t.backing == "round" then
    if followRoute(t, stepPace) then
      t.backing = false
      -- there by a straight, open line: that line is its way back to them
      if t.rStraight then t.s, t.e = 1, 0 end
    end
    L = pathLength(t, px, pz)
  elseif t.backing then
    local to = T.BACK_TO * gap / T.GAP
    if near >= to * to or t.hn == 0 then
      t.backing = false
    else
      backOff(t, stepPace)
      L = pathLength(t, px, pz)
    end
  elseif near < T.BACK_NEAR * T.BACK_NEAR then
    t.onTop = t.onTop + 1
    if t.onTop >= T.BACK_DELAY then
      t.onTop = 0
      if planBack(t, px, pz, facing, open, gap) then
        t.backing = "round"
      elseif t.hn > 0 then
        t.backing = true
      end
    end
  else
    t.onTop = 0
  end
  t.length = L

  -- the move, its heading and the walk clock
  local dx, dz = t.fx - ox, t.fz - oz
  local moved = sqrt(dx * dx + dz * dz)
  t.moved = moved
  if moved > 1e-4 then
    local ux, uz = dx / moved, dz / moved
    t.dirX, t.dirZ = ux, uz
    local dot = ux * t.hx + uz * t.hz
    if dot < -0.5 then
      t.hx, t.hz = ux, uz
    else
      local hx = t.hx + (ux - t.hx) * T.SMOOTH
      local hz = t.hz + (uz - t.hz) * T.SMOOTH
      local hl = sqrt(hx * hx + hz * hz)
      if hl > 1e-6 then t.hx, t.hz = hx / hl, hz / hl end
    end
    t.walk = t.walk + moved * animRate(ux, uz)
    t.still = 0
  else
    t.dirX, t.dirZ = 0, 0
    t.still = t.still + 1
  end
  T.updateFacing(t, px, pz)
  return moved
end

-- The sprite's facing: its heading while it walks; standing a while, the
-- player if they are some way off. A new facing has to last FACE_HOLD
-- frames before it shows, except a full turn-around.
function T.updateFacing(t, px, pz)
  local want
  if t.moved > 1e-4 then
    want = quantise(t.hx, t.hz, t.facing)
  elseif t.still >= T.WATCH_DELAY then
    local vx, vz = px - t.fx, pz - t.fz
    if vx * vx + vz * vz >= T.WATCH * T.WATCH then
      want = quantise(vx, vz, t.facing)
    end
  end
  if not want or want == t.facing then
    t.pending, t.pendingFor = nil, 0
    return
  end
  if want == OPPOSITE[t.facing] then
    t.facing, t.pending, t.pendingFor = want, nil, 0
    return
  end
  if want ~= t.pending then
    t.pending, t.pendingFor = want, 1
  else
    t.pendingFor = t.pendingFor + 1
  end
  if t.pendingFor >= T.FACE_HOLD then
    t.facing, t.pending, t.pendingFor = want, nil, 0
  end
end

-- the walk cycle: which 16 px leg of it, and how far into that leg (0..16)
function T.legs(t)
  local w = t.walk
  local leg = floor(w / 16)
  return leg, w - leg * 16
end

-- the cell a point 8 px ahead of the follower's move falls in, held to the
-- follower's own cell or a neighbour (what an engine "step target" means)
function T.aheadCell(t, cx, cz)
  cx, cz = cx or floor(t.fx / 16), cz or floor(t.fz / 16)
  if t.moved <= 1e-4 then return cx, cz end
  local ax = floor((t.fx + t.dirX * 8) / 16)
  local az = floor((t.fz + t.dirZ * 8) / 16)
  if ax > cx + 1 then ax = cx + 1 elseif ax < cx - 1 then ax = cx - 1 end
  if az > cz + 1 then az = cz + 1 elseif az < cz - 1 then az = cz - 1 end
  return ax, az
end

return T
