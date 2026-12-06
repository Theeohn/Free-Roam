-- Garbage made per frame by the free follower (0.6.0), measured with
-- collectgarbage("count") and the collector stopped, after a long warm-up
-- (so the JIT's own trace building is not counted). The Gen 3 follower is
-- measured with Free Roam and with the engine alone: the engine's update
-- and actor make tables of their own every frame, and the difference is
-- Free Roam's share. Run it with NOJIT=1 too: with the JIT on, LuaJIT can
-- drop some of the ENGINE's own tables in the bare loop (allocation
-- sinking) but not behind a pcall, which reads as Free Roam's; with it off
-- every table is real and the share is Free Roam's alone (0.1 bytes).
--   [NOJIT=1] luajit benchfollow.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
if os.getenv("NOJIT") then jit.off() end
local dir = assert(arg[1])
local V = { option = function(k, d) if k == "follower" then return "free" end return d end,
  warnOnce = print, warn = print }
V.try = function(l, fn, ...) local ok, a, b, c = pcall(fn, ...); if not ok then print("WARN", l, a) end; return a, b, c end
local mods = {}
V.require = function(n)
  if not mods[n] then mods[n] = assert(loadstring(assert(io.open(dir .. "/lib/" .. n .. ".lua")):read("*a"), n))(V) end
  return mods[n]
end
V.core = V.require("core")
V.subpixel = { x = 0.3, y = 0.2 }
local T = V.require("trail")
local Fo = V.require("follow")

-- the field view keeps each actor in its draw list: so do these loops, or
-- the JIT drops a table nothing holds on to and the baseline reads low
local held = {}
_G.FREE_ROAM_BENCH_HELD = held   -- (and so does the global table)
local function measure(label, frames, fn)
  for i = 1, 3000 do fn(i) end
  collectgarbage("collect")
  collectgarbage("stop")
  local before = collectgarbage("count")
  for i = 1, frames do fn(i) end
  local after = collectgarbage("count")
  collectgarbage("restart")
  local b = (after - before) * 1024 / frames
  print(("%-40s %6.1f bytes/frame"):format(label, b))
  return b
end

local t = T.new()
T.reset(t, 0, 0, 16, 0, "right")
local x, z = 16, 0
measure("trail step (curving walk)", 20000, function(f)
  local a = f * 0.02
  x, z = x + math.cos(a), z + math.sin(a)
  T.step(t, x, z, 1)
end)

local P = { cellX = 40, cellY = 40, px = 640, py = 640, moving = false, stepFrames = 16, facing = "right" }
local session = { map = 1 }
package.loaded["src.core.game3.player"] = P
package.loaded["src.core.game3.field"] = { running = true, getSession = function() return session end }
package.loaded["src.core.game3.map"] = { current = session }
local renderer = { draw = function() end, pushX = 4, pushY = 0, largePushback = 4 }
local cx, cz = 640 + 8, 640 + 8
V.playerCenter = function() return cx, cz end
local function moveP(f)
  local a = f * 0.01
  cx, cz = cx + math.cos(a), cz + math.sin(a)
  P.px, P.py = math.floor(cx - 8 + 0.5), math.floor(cz - 8 + 0.5)
  P.cellX, P.cellY = math.floor(cx / 16), math.floor(cz / 16)
  V.followPace, V.followNative = 1, 1
end

-- the engine alone
local Raw = require("src.world.game3.Follower")
-- (a follower mod's spawn hook holds on to the world it is handed, as Wilds
-- of Hoenn's does: the engine's own per-frame world table is then real)
Raw.setShouldSpawn(function(_, w) held[2] = w; return true end)
local function rawFrame(f)
  moveP(f)
  Raw.update({})
  local npc = Raw.current()
  if npc then npc.sprite = renderer end
  local a = Raw.actor()
  held[1] = a
  if a then a.renderer:draw(a.x, a.y, 0, 0, a.facing, a.walkPhase, false) end
end
local base = measure("engine alone: update + actor + draw", 20000, rawFrame)

-- with Free Roam's free follower
package.loaded["src.world.game3.Follower"] = nil
local Follower = require("src.world.game3.Follower")
Follower.setShouldSpawn(function(_, w) held[2] = w; return true end)
Fo.installGen3(Follower, Follower.update)
local function frame(f)
  moveP(f)
  Follower.update({})
  local npc = Follower.current()
  if npc then npc.sprite = renderer end
  local a = Follower.actor()
  held[1] = a
  if a then
    if a.draw then a:draw(0, 0) else a.renderer:draw(a.x, a.y, 0, 0, a.facing, a.walkPhase, false) end
  end
end
local ours = measure("with the free follower", 20000, frame)
print(("Free Roam's share: %.1f bytes/frame"):format(ours - base))
measure("  free: update only", 20000, function(f)
  moveP(f); Follower.update({}); local npc = Follower.current(); if npc then npc.sprite = renderer end
end)
measure("  free: update + actor (no draw)", 20000, function(f)
  moveP(f); Follower.update({}); local npc = Follower.current(); if npc then npc.sprite = renderer end
  held[1] = Follower.actor()
end)
measure("  engine: update only", 20000, function(f)
  moveP(f); Raw.update({}); local npc = Raw.current(); if npc then npc.sprite = renderer end
end)
-- pieces of the update path
local recX = Fo.newRecord("x")
local npcX = { px = 640, py = 640, cellX = 40, cellY = 40, facing = "down", sprite = renderer }
measure("  pre + track + write (one npc)", 20000, function(f)
  moveP(f); Fo.pre(recX, npcX); Fo.track(recX, npcX, session); Fo.writeNpc(recX, npcX, 3)
end)
measure("  V.try(drive-like)", 20000, function(f)
  moveP(f); V.try("x", function() end)
end)
