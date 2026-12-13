-- F.underCeiling: the tallest fliers fly lower so the rider stays on screen
-- run from the engine root: luajit ../Free-Roam/tests/ceiling.lua ../Free-Roam
local root = (...) or "../Free-Roam"
local src = assert(io.open(root .. "/lib/flight.lua")):read("*a")
local body = assert(src:match("\n(function F%.underCeiling.-\nend)\n"))
local env = { F = { CRUISE = 28, BOB = 1 }, floor = math.floor, max = math.max, min = math.min,
  pcall = pcall, tonumber = tonumber }
local chunk = assert(loadstring(body)); setfenv(chunk, env); chunk()
local f = env.F.underCeiling
local pass, fail = 0, 0
local function eq(name, got, want)
  if got == want then pass = pass + 1
  else fail = fail + 1; print("FAIL", name, got, want) end
end
-- a canvas: screen y = (world y + off) * k
local function G(off, k) return { transformPoint = function(x, y) return x * k, (y + off) * k end } end
-- feet 80 px below the screen's top, rider 20 px tall
eq("small mount keeps its height", f(G(0, 1), 28, 14, 20, 80, true), 28)
local A = f(G(0, 1), 28, 55, 20, 80, true)
eq("tall mount flies lower", A, 3)
eq("and you're on screen", 80 - A - 55 - 20 >= 0, true)
eq("scaled draw, same answer", f(G(0, 4), 28, 55, 20, 80, true), 3)
eq("world coords under a camera", f(G(-500, 2), 28, 55, 20, 580, true), 3)
eq("never below the ground", f(G(0, 1), 28, 120, 20, 80, true), 0)
eq("takeoff climbs no higher than the cap", f(G(0, 1), 20, 55, 20, 80, false), 3)
eq("takeoff below the cap untouched", f(G(0, 1), 2, 55, 20, 80, false), 2)
eq("no transformPoint: unchanged", f({}, 28, 55, 20, 80, true), 28)
print(("ceiling: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
