-- Garbage and time the achievements (lib/achievements, 1.2.0) cost per
-- frame, with the collector stopped: bytes a frame over 3000 frames, in each
-- state the module has a per-frame path for; and the one-off costs (a map's
-- out-of-bounds walk, a roof's flood fill).
--   luajit ach_gc.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])

local function measure(label, fn, n)
  n = n or 3000
  for i = 1, 300 do fn(i) end          -- warm (first-use caches, the JIT's traces)
  collectgarbage("collect"); collectgarbage("stop")
  local before = collectgarbage("count")
  local t0 = os.clock()
  for i = 1, n do fn(i) end
  local us = (os.clock() - t0) * 1e6 / n
  local kb = collectgarbage("count") - before
  collectgarbage("restart")
  print(("%-40s %7.1f bytes a frame  %7.2f us a frame"):format(label, kb * 1024 / n, us))
  return kb * 1024 / n
end

-- ---- 1. the real Gen 1 flight, with and without the achievements ------------------
do
  local src = assert(io.open(dir .. "/tests/flight_gen1.lua")):read("*a")
  src = src:gsub('H%.report%("flight_gen1"%)',
    "return { F = F, fly = fly, frame = frame, hold = hold, mon = mon, game = game, H = H, V = V }")
  local env = assert(loadstring(src))
  local saveArg = arg
  arg = { dir }
  local T = env()
  arg = saveArg
  local F = T.F
  local submenu = T.V.mod.hookFns["ui.party.submenu"]
  local rows = submenu(function(_, items) return items end, T.game, { { label = "FLY", action = "fly" } }, T.mon,
    { battle = false })
  F.abort("bench")
  F.endPerch("bench")
  T.fly(rows)
  for _ = 1, F.RISE_FRAMES + 2 do T.frame() end
  local dirs = { { "right", "down" }, { "left", "down" }, { "left", "up" }, { "right", "up" } }
  local function fly(i)
    if i % 150 == 1 then T.hold(dirs[(math.floor(i / 150) % 4) + 1]) end
    T.frame()
  end
  T.V.ach = nil
  local base = measure("Gen 1 flying, no achievements", fly)
  local Ach = T.V.require("achievements")
  Ach._reset()
  Ach._use(T.H.achHandle(), {})
  T.V.ach = Ach
  local with = measure("Gen 1 flying, with achievements", fly)
  print(("%-40s %7.1f bytes a frame"):format("  the achievements' share", with - base))
  -- (a regression guard: 1.2.0's first build made ~450 bytes a flying frame)
  print(with - base < 32 and "ach_gc: PASS (under 32 bytes a flying frame)"
    or ("ach_gc: FAIL (%.1f bytes a flying frame)"):format(with - base))
  T.V.ach = nil
  F.abort("bench")
end

-- ---- 2. each per-frame path, on a stand-in arm ---------------------------------------
local H = require("flight_common")
local opts = { truePace = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 1)
local S = { phase = "idle", perch = nil, surf = {}, x = 50, z = 50 }
local perches = {}
V.flight = {
  state = S,
  airborne = function() return S.phase ~= "idle" end,
  aloft = function() return S.phase ~= "idle" or S.perch ~= nil end,
  perchKind = function(cx, cy) return perches[cy * 4096 + cx] end,
}
local W = { key = "ROUTE_1", cx = 3, cy = 3, x = 56, z = 56, surfing = false }
local grid = {}
for y = 0, 99 do
  for x = 0, 99 do
    grid[y * 100 + x] = (y < 40 and "land") or (y > 60 and "water") or ((x % 7 == 0) and "land") or nil
  end
end
local REACH = { W = 100, H = 100, cls = function(x, y) return grid[y * 100 + x] end,
  seeds = { { 2, 2 }, { edge = "south" } } }
local buoys = {}
V.flightArm = {
  mapKey = function() return W.key end,
  cell = function() return W.cx, W.cy end,
  center = function() return W.x, W.z end,
  surfRiding = function() return W.surfing end,
  surfMon = function() return { species = "LAPRAS" } end,
  isWater = function() return true end,
  rockKind = function(cx, cy) if buoys[cy * 4096 + cx] then return "buoy" end end,
  reach = function() return REACH end,
  learns = function() return true end,
}
local Ach = V.require("achievements")
V.ach = Ach
Ach._use(H.achHandle(), {})
Ach.familyOverride = "gen1"
Ach.frameDt = 1 / 60
local inp = { held = { right = true } }
function inp.wasPressed() return false end
function inp:isDown(k) return self.held[k] == true end

measure("walking, TRUE PACE on (frame)", function(i) W.x = 56 + i % 2; Ach.frame(inp) end)
S.phase = "air"
Ach.on("flight_takeoff", {})
W.key = "ROUTE_1"
measure("flying over a route (frame + airTick)", function(i)
  S.x = 50 + (i % 400); Ach.frame(inp); Ach.airTick()
end)
W.key = "PALLET_TOWN"
measure("flying over a town (frame + airTick)", function(i)
  S.x = 50 + (i % 400); Ach.frame(inp); Ach.airTick()
end)
W.key = "SAFARI_ZONE_EAST"
measure("flying over the Safari Zone", function(i)
  S.x = 50 + (i % 400); Ach.frame(inp); Ach.airTick()
end)
S.phase = "idle"
W.key, W.surfing, W.cx, W.cy = "ROUTE_19", true, 50, 80
measure("surfing (frame)", function() Ach.frame(inp) end)
W.surfing = false
W.key = "SAFFRON_CITY"
S.perch = { kind = "roof" }
W.cx, W.cy = 20, 10
measure("standing on a roof (frame)", function() Ach.frame(inp) end)
S.perch = { kind = "rock" }
for x = 0, 20 do buoys[5 * 4096 + x] = true end
W.cy = 5
measure("walking the buoys (frame)", function(i) W.cx = i % 20; Ach.frame(inp) end)
S.perch = nil

-- ---- 3. one-off costs -----------------------------------------------------------------
do
  collectgarbage("collect"); collectgarbage("stop")
  local before, t0 = collectgarbage("count"), os.clock()
  local n = 20
  for i = 1, n do
    W.key = "BENCH_" .. i
    Ach.outOfBounds(50, 50)
  end
  print(("%-40s %7.1f KB  %7.2f ms each"):format("out-of-bounds walk, a 100 x 100 map",
    (collectgarbage("count") - before) / n, (os.clock() - t0) * 1000 / n))
  collectgarbage("restart")
end
do
  for y = 0, 19 do for x = 0, 19 do perches[y * 4096 + x] = "roof" end end
  collectgarbage("collect"); collectgarbage("stop")
  local before, t0 = collectgarbage("count"), os.clock()
  local n = 50
  for _ = 1, n do Ach.roofId("SAFFRON_CITY", 10, 10) end
  print(("%-40s %7.1f KB  %7.2f ms each"):format("a 400-cell roof's flood fill",
    (collectgarbage("count") - before) / n, (os.clock() - t0) * 1000 / n))
  collectgarbage("restart")
end
