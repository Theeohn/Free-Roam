-- The free follower (0.6.0) on Gen 3: the engine's real game3 Follower (the
-- one Wilds of Hoenn rides) behind a player moving freely at any angle, its
-- update wrapped the way Wilds of Hoenn wraps it (a tick after ours that
-- eases a pushX / pushY spacing by facing, as lib/follower_adapter.lua does)
-- and its actor drawn the way field_view draws it. Reports wobble, gap,
-- facing turns, malformed frames, whether the mod's tick ever saw our
-- rotated spacing (it must not), and a map seam and a warp.
--   luajit freefollow3.lua <mod dir> [walk|run|pacewalk|pacerun]
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, mode = assert(arg[1]), arg[2] or "walk"
local speeds = { walk = 1, run = 2, pacewalk = 2 / 3, pacerun = 16 / 11 }
local natives = { walk = 1, run = 2, pacewalk = 1, pacerun = 2 }
local speed = speeds[mode]

local opts = { enabled = true, follower = "free" }
local warns = 0
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function(l, e) warns = warns + 1; print("WARN", l, e) end,
  warn = function(l, e) warns = warns + 1; print("WARN", l, e) end }
V.try = function(l, fn, ...)
  local ok, a, b, c = pcall(fn, ...)
  if not ok then warns = warns + 1; print("WARN", l, a); return nil end
  return a, b, c
end
local modules = {}
V.require = function(name)
  if modules[name] then return modules[name] end
  local m = assert(loadstring(assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a"), name))(V)
  modules[name] = m
  return m
end
V.core = V.require("core")
V.subpixel = { x = 0, y = 0 }

local P = { cellX = 40, cellY = 40, px = 640, py = 640, moving = false, stepFrames = 16, facing = "right", elevation = 3 }
local session = { map = 1 }
package.loaded["src.core.game3.player"] = P
package.loaded["src.core.game3.field"] = { running = true, getSession = function() return session end }
package.loaded["src.core.game3.map"] = { current = session }
local Follower = require("src.world.game3.Follower")
Follower.setShouldSpawn(function() return true end)
local Follow = V.require("follow")
local rec = Follow.installGen3(Follower, Follower.update)

-- a stand-in for Wilds of Hoenn's HG/SS renderer and its tick
local renderer = { largePushback = 0, pushX = nil, pushY = nil, frameWidth = 32 }
local drawnAt = {}
function renderer:draw(x, y, camX, camY, facing, walkPhase)
  drawnAt.x, drawnAt.y, drawnAt.facing, drawnAt.phase = x, y, facing, walkPhase
  drawnAt.pushX, drawnAt.pushY = self.pushX, self.pushY
end
local sawRotated = 0
local lastSetX, lastSetY = nil, nil
local function approach(cur, target, step)
  if cur == nil then return target end
  local d = target - cur
  if d > step then return cur + step elseif d < -step then return cur - step end
  return target
end
local innerUpdate = Follower.update
Follower.update = function(game)
  innerUpdate(game)
  local npc = Follower.current()
  if not npc then return end
  npc.sprite = renderer
  -- what the mod reads back must be what it last wrote, never our rotation
  if renderer.pushX ~= lastSetX or renderer.pushY ~= lastSetY then sawRotated = sawRotated + 1 end
  local push = 10
  local tx = npc.facing == "left" and push or npc.facing == "right" and -push or 0
  local ty = npc.facing == "up" and push or npc.facing == "down" and -push or 0
  renderer.pushX = approach(renderer.pushX, tx, 20 / 16)
  renderer.pushY = approach(renderer.pushY, ty, 20 / 16)
  lastSetX, lastSetY = renderer.pushX, renderer.pushY
  renderer.largePushback = push
end

local DIRS = { up = true, down = true, left = true, right = true }
local function isInt(v) return type(v) == "number" and v == math.floor(v) end
local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", function() return 1, 0 end },
  { "45 deg", function() return dirAt(45) end },
  { "30 deg", function() return dirAt(30) end },
  { "60 deg", function() return dirAt(60) end },
  { "100 deg", function() return dirAt(100) end },
  { "250 deg", function() return dirAt(250) end },
  { "circle", function(f) return dirAt(f * 0.8) end },
  { "rev every 40", function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end },
  { "rev every 24", function(f) return (math.floor(f / 24) % 2 == 0) and 1 or -1, 0 end },
  { "zigzag 90", function(f) if math.floor(f / 30) % 2 == 0 then return 1, 0 end return 0, 1 end },
  { "diag rev 30", function(f) if math.floor(f / 30) % 2 == 0 then return dirAt(45) end return dirAt(225) end },
  { "stop and go", function(f) if math.floor(f / 50) % 2 == 0 then return dirAt(20) end return nil end },
}

local total = 0
local x, z
V.playerCenter = function() return x, z end
local function place()
  P.px, P.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
  P.cellX, P.cellY = math.floor(x / 16), math.floor(z / 16)
end
for _, path in ipairs(paths) do
  Follower.reset()
  x, z = 40 * 16 + 8, 40 * 16 + 8
  place()
  local bad, badWhy = 0, nil
  local moves, gaps, maxStep, flips, lastFacing, lastX, lastY = {}, {}, 0, 0, nil, nil, nil
  for f = 1, 900 do
    local hx, hy = 1, 0
    if f > 60 then hx, hy = path[2](f - 60) end
    if hx then
      local l = math.sqrt(hx * hx + hy * hy)
      x, z = x + hx / l * speed, z + hy / l * speed
      V.followPace, V.followNative = speed, natives[mode]
    else
      V.followPace = nil
    end
    place()
    Follower.update({})
    -- the field draw
    local a = Follower.actor()
    if a then
      if a.draw then a:draw(P.px - 112, P.py - 72) else a.renderer:draw(a.x, a.y, 0, 0, a.facing, a.walkPhase) end
    end
    local npc = Follower.current()
    if npc and f > 2 then
      local why
      if not DIRS[npc.facing] then why = "facing " .. tostring(npc.facing) end
      if not (isInt(npc.px) and isInt(npc.py)) then why = "px not whole" end
      if not (isInt(npc.cellX) and isInt(npc.cellY)) then why = "cell not whole" end
      if npc.cellX ~= math.floor((npc.px + 8) / 16) or npc.cellY ~= math.floor((npc.py + 8) / 16) then why = "cell off its pixels" end
      if npc.moving and not (isInt(npc.targetX) and isInt(npc.targetY)) then why = "moving with no target" end
      if a and not DIRS[drawnAt.facing] then why = "drawn facing " .. tostring(drawnAt.facing) end
      if why then bad = bad + 1; badWhy = badWhy or ("f" .. f .. " " .. why) end
      if f > 120 then
        local t = rec.trail
        if lastX then
          local m = math.sqrt((t.fx - lastX) ^ 2 + (t.fz - lastY) ^ 2)
          moves[#moves + 1] = m
          if m > maxStep then maxStep = m end
        end
        lastX, lastY = t.fx, t.fz
        gaps[#gaps + 1] = math.sqrt((t.fx - x) ^ 2 + (t.fz - z) ^ 2)
        if lastFacing and npc.facing ~= lastFacing then flips = flips + 1 end
        lastFacing = npc.facing
      end
    end
  end
  local n, sum = 0, 0
  for _, m in ipairs(moves) do if m > 1e-6 then n = n + 1; sum = sum + m end end
  local mean = sum / math.max(1, n)
  local var = 0
  for _, m in ipairs(moves) do if m > 1e-6 then var = var + (m - mean) ^ 2 end end
  local gs, gmin, gmax = 0, 1e9, 0
  for _, g in ipairs(gaps) do gs = gs + g; if g < gmin then gmin = g end; if g > gmax then gmax = g end end
  total = total + bad
  print(("RES %-13s %-8s wobble %.4f speed %.3f maxStep %.2f gap %.1f [%.1f..%.1f] turns %3d bad %d %s"):format(path[1], mode,
    math.sqrt(var / math.max(1, n)) / math.max(1e-9, mean), mean, maxStep, gs / math.max(1, #gaps), gmin, gmax, flips, bad, badWhy or ""))
end
print(("PUSH the mod's tick saw a rotated spacing %d times (must be 0); last draw push %s,%s"):format(
  sawRotated, tostring(drawnAt.pushX), tostring(drawnAt.pushY)))
total = total + sawRotated

-- a map seam: the engine makes a new follower on the player's cell; the
-- free one is carried across in the new map's coordinates instead
do
  Follower.reset()
  x, z = 40 * 16 + 8, 40 * 16 + 8
  place()
  local before, after
  for f = 1, 200 do
    if f == 150 then
      before = { rec.trail.fx - 25 * 16, rec.trail.fz }
      session = { map = 2 }
      package.loaded["src.core.game3.map"].current = session
      V.seamSerial = (V.seamSerial or 0) + 1
      x = x - 25 * 16
    end
    x = x + speed
    V.followPace, V.followNative = speed, natives[mode]
    place()
    Follower.update({})
    if f == 150 then after = { rec.trail.fx, rec.trail.fz } end
  end
  local jump = math.sqrt((after[1] - before[1]) ^ 2 + (after[2] - before[2]) ^ 2)
  print(("SEAM carried: follower moved %.2f px across it"):format(jump))
  if jump > speed * 1.5 + 0.01 then total = total + 1 end
  -- a warp: a new map, no seam -- the engine's own spawn is kept
  session = { map = 3 }
  package.loaded["src.core.game3.map"].current = session
  x, z = 10 * 16 + 8, 10 * 16 + 8
  place()
  Follower.update({})
  local npc = Follower.current()
  print(("WARP set down at the engine's spawn: %s"):format(tostring(npc and npc.cellX == P.cellX and npc.cellY == P.cellY)))
end
-- stop on top of it: it steps round to the player's back
do
  local BEHIND = { up = { 0, 1 }, down = { 0, -1 }, left = { 1, 0 }, right = { -1, 0 } }
  V.cellOpen = function() return true end
  for _, f in ipairs({ "up", "down", "left", "right" }) do
    local b = BEHIND[f]
    Follower.reset()
    session = { map = 9 }
    package.loaded["src.core.game3.map"].current = session
    x, z = 40 * 16 + 8, 40 * 16 + 8
    place()
    V.playerFacing = function() return P.facing end
    P.facing = f
    for _ = 1, 80 do x, z = x - b[1] * speed, z - b[2] * speed; V.followPace = speed; place(); Follower.update({}) end
    for _ = 1, 300 do
      local dx, dz = rec.trail.fx - x, rec.trail.fz - z
      if dx * dx + dz * dz < 4 then break end
      x, z = x + b[1] * speed, z + b[2] * speed; V.followPace = speed; place(); Follower.update({})
    end
    V.followPace = nil
    for _ = 1, 150 do place(); Follower.update({}) end
    local npc = Follower.current()
    local rx, ry = npc.px - P.px, npc.py - P.py
    local ok = rx * b[1] + ry * b[2] >= 12 and math.abs(rx * b[2] - ry * b[1]) <= 2
    print(("BACK facing %-5s follower %3d,%3d from the player: %s"):format(f, rx, ry,
      ok and "at their back" or "NOT at their back"))
    if not ok then total = total + 1 end
  end
  V.cellOpen, V.playerFacing = nil, nil
end
-- GRID mode hands it straight back to the engine
opts.follower = "grid"
for _ = 1, 30 do x = x + speed; place(); Follower.update({}) end
local npc = Follower.current()
print(("GRID engine owns it again: on a cell origin %s, active %s"):format(
  tostring(npc and npc.px % 16 == 0 and npc.py % 16 == 0 or (npc and npc.moving)), tostring(rec.active)))
print(("TOTAL bad %d, warnings %d"):format(total, warns))
