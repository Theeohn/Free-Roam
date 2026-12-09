-- Garbage made per airborne frame (movement + the ride's draw), Gen 1, with
-- the collector stopped: KB per 600 frames.
--   luajit flight_gc.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
-- reuse the Gen 1 suite's setup by running it, then fly on in its world
local src = assert(io.open(dir .. "/tests/flight_gen1.lua")):read("*a")
src = src:gsub('H%.report%("flight_gen1"%)', "return { F = F, fly = fly, frame = frame, hold = hold, rows = rows, mon = mon, game = game, p = p, PlayerCls = PlayerCls, H = H, V = V }")
local env = assert(loadstring(src))
arg = { dir }
local T = env()
local F, H = T.F, T.H
T.rows = T.rows
local submenu = T.V.mod.hookFns["ui.party.submenu"]
local rows = submenu(function(_, items) return items end, T.game, { { label = "FLY", action = "fly" } }, T.mon, { battle = false })
if not F.airborne() then T.fly(rows) end   -- (FLY, then FLIGHT at the question)
for _ = 1, F.RISE_FRAMES + 2 do T.frame() end
T.hold({ "right", "down" })
for _ = 1, 60 do T.frame() end
local function measure(label, fn)
  collectgarbage("collect"); collectgarbage("stop")
  local before = collectgarbage("count")
  for i = 1, 600 do fn(i) end
  local kb = collectgarbage("count") - before
  collectgarbage("restart")
  print(("%-28s %8.1f KB / 600 frames  (%.0f bytes a frame)"):format(label, kb, kb * 1024 / 600))
end
local dirs = { { "right", "down" }, { "left", "down" }, { "left", "up" }, { "right", "up" } }
measure("flying (tick)", function(i) if i % 150 == 1 then T.hold(dirs[(math.floor(i / 150) % 4) + 1] or dirs[1]) end T.frame() end)
-- quiet graphics (no logging), so only the mod's own garbage is counted
local G = love.graphics
local noop = function() end
G.push, G.pop, G.translate, G.scale, G.draw, G.ellipse, G.setColor = noop, noop, noop, noop, noop, noop, noop
G.getColor = function() return 1, 1, 1, 1 end
G.transformPoint = function(x, y) return x, y end
local sc
G.getScissor = function() if sc then return sc, 0, 1, 1 end end
G.setScissor = function(x) sc = x end
G.intersectScissor = function(x) sc = x end
require("src.ui.PartyMenu").drawIcon = noop
local fakeSprite = { draw = function() end }
T.PlayerCls.pose = function(self) return fakeSprite, self.px, self.py, "down", 0, false, false end
-- (the first draw of a heading measures the art's wing frames once: warmed up
-- here, so what follows is the steady per-frame cost)
T.PlayerCls.draw(T.p, 0, 0)
measure("ride draw", function() T.PlayerCls.draw(T.p, 0, 0) end)
