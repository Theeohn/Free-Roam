-- The engine's real Gen 3 follower (src/world/game3/Follower.lua, the one
-- Wilds of Hoenn and other follower mods ride) behind a simulated free-walk
-- player that crosses cells exactly the way lib/gen3.lua's foot body does:
-- the crossing frame starts a native step (moving, target = the new cell),
-- primed to land the next frame. Wrapped the way each version wraps it.
--   luajit turns3.lua <mod dir> <pacewalk|pacerun|walk|run>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, mode = assert(arg[1]), arg[2] or "pacerun"
local speeds = { pacewalk = 16 / 27, pacerun = 16 / 12, walk = 1, run = 2 }
local native = (mode == "pacerun" or mode == "run") and 8 or 16
-- the older pacerun was 12 (0.5.22) / 13 / 14 frames: the speed is the same for every version here
local speed = speeds[mode]
local V = { option = function(_, d) return d end, warnOnce = function() end, warn = function() end }
V.try = function(_, fn, ...) return select(2, pcall(fn, ...)) end
local C = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)

local P = { cellX = 40, cellY = 40, px = 640, py = 640, moving = false, stepFrames = native, facing = "right" }
package.loaded["src.core.game3.player"] = P
package.loaded["src.core.game3.field"] = { running = true, getSession = function() return { map = 1 } end }
local Follower = require("src.world.game3.Follower")
Follower.setShouldSpawn(function() return true end)
local hint = C.newFollowHint and C.newFollowHint() or nil
local update = Follower.update
if C.followerGovernor then
  update = C.followerGovernor(Follower.update, { hint = hint,
    getNpc = function() return Follower.current() end, getPlayer = function() return P end,
    straight = true, steadyFacing = true, enabled = function() return true end })
elseif C.paceFollowerUpdate and C.followerFrames then
  update = C.paceFollowerUpdate(Follower.update, { "stepFrames" }, hint, function() return P end)
end

local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", axis = { 1, 0 }, fn = function() return 1, 0 end },
  { "45 deg", axis = { 1, 1 }, fn = function() return dirAt(45) end },
  { "45 keys", axis = { 1, 1 }, fn = function() return dirAt(45) end, centred = true },
  { "30 deg", axis = { 1, 0 }, fn = function() return dirAt(30) end },
  { "rev every 40", axis = { 1, 0 }, fn = function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end },
  { "rev every 24", axis = { 1, 0 }, fn = function(f) return (math.floor(f / 24) % 2 == 0) and 1 or -1, 0 end },
  { "rev every 12", axis = { 1, 0 }, fn = function(f) return (math.floor(f / 12) % 2 == 0) and 1 or -1, 0 end },
  { "zigzag 90", axis = { 1, 1 }, fn = function(f) if math.floor(f / 30) % 2 == 0 then return 1, 0 end return 0, 1 end },
  { "diag rev 30", axis = { 1, 1 }, fn = function(f) if math.floor(f / 30) % 2 == 0 then return dirAt(45) end return dirAt(225) end },
}
for _, path in ipairs(paths) do
  Follower.reset()
  P.cellX, P.cellY, P.moving, P.targetX, P.targetY = 40, 40, false, nil, nil
  local x, z = 40 * 16 + 8, 40 * 16 + 8
  P.px, P.py = 640, 640
  update({})
  local maxJump, through, stops, idle, over = 0, 0, 0, 0, 0
  local lastX, lastY, lastPX, lastPY, lastRel
  for f = 1, 1200 do
    -- land the native step primed last frame
    if P.moving then P.cellX, P.cellY, P.moving, P.targetX, P.targetY = P.targetX, P.targetY, false, nil, nil end
    local hx, hy = 1, 0
    if f > 120 then hx, hy = path.fn(f - 120) end
    local len = math.sqrt(hx * hx + hy * hy)
    local dx, dz = hx / len * speed, hy / len * speed
    local ox, oz = x, z
    x, z = C.tidy and C.tidy(x + dx) or x + dx, C.tidy and C.tidy(z + dz) or z + dz
    local cx, cz = math.floor(x / 16), math.floor(z / 16)
    if cx ~= P.cellX or cz ~= P.cellY then
      -- one native step per frame, the way moveBody starts them
      P.moving, P.targetX, P.targetY = true, cx, cz
    end
    P.px, P.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    if hint then C.setFollowHint(hint, x, z, x - ox, z - oz) end
    update({})
    local npc = Follower.current()
    if os.getenv("TRACE") == path[1] and f > 300 and f < 345 then
      print(("f%d P %d,%d mv %s tgt %s,%s px %d,%d | fol %d,%d mv %s tgt %s,%s px %.1f,%.1f sf %s pr %s"):format(f, P.cellX, P.cellY, tostring(P.moving),
        tostring(P.targetX), tostring(P.targetY), P.px, P.py, npc.cellX, npc.cellY, tostring(npc.moving), tostring(npc.targetX), tostring(npc.targetY),
        npc.px, npc.py, tostring(npc.stepFrames), tostring(npc.progress)))
    end
    if npc and f > 140 then
      local d = lastX and math.sqrt((npc.px - lastX) ^ 2 + (npc.py - lastY) ^ 2) or 0
      if d > maxJump then maxJump = d end
      local ax, ay = path.axis[1], path.axis[2]
      local rel = (npc.px - P.px) * ax + (npc.py - P.py) * ay
      if lastRel and lastX and ((rel > 0.5 and lastRel <= 0.5) or (rel < -0.5 and lastRel >= -0.5)) then
        local mv = (npc.px - lastX) * ax + (npc.py - lastY) * ay
        local pmv = (P.px - lastPX) * ax + (P.py - lastPY) * ay
        if (rel - lastRel) * mv > 0 and math.abs(mv) > math.abs(pmv) then through = through + 1
        else over = over + 1 end
      end
      lastRel = rel
      if npc.moving then
        if idle > 1 then stops = stops + 1 end
        idle = 0
      else idle = idle + 1 end
    end
    if npc then lastX, lastY = npc.px, npc.py end
    lastPX, lastPY = P.px, P.py
  end
  print(("RES %s %s %.2f %d %d %d"):format(path[1]:gsub(" ", "_"), mode, maxJump, through, stops, over))
end
