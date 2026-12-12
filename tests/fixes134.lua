-- 1.3.4: talking reaches a follower that stands further back.
--   luajit fixes134.lua <mod dir>   (from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check
local opts = {}
local V = H.newV(dir, H.newMod("Free-Roam", opts, {}), opts, 2)
local T = V.require("trail")
local Follow = V.require("follow")

check(T.GAP == 22, "the free follower walks about 1.4 cells back")

local rec = Follow.newRecord("engine")
local npc = { cellX = 5, cellY = 3 }
rec.npc, rec.active = npc, true
-- the player at cell (5,5) facing up; the follower 22 px behind them
local px, pz = 5 * 16 + 8, 5 * 16 + 8
rec.trail.fx, rec.trail.fz = px + 3, pz - 22
check(Follow.reach(px, pz, "up", 5, 4) == npc, "facing it, a cell and a bit away: reached")
check(Follow.reach(px, pz, "down", 5, 6) == nil, "facing away: not")
rec.trail.fx = px + 14
check(Follow.reach(px, pz, "up", 5, 4) == nil, "well off to one side: not")
rec.trail.fx, rec.trail.fz = px, pz - 48
check(Follow.reach(px, pz, "up", 5, 4) == nil, "three cells off: not")
rec.trail.fz = pz - 22
npc.cellY = 4
check(Follow.reach(px, pz, "up", 5, 4) == nil, "already on the cell faced: the game's own lookup has it")
npc.cellY = 3

-- through a talk function: on the faced cell for that press only
local seen
local Talk = { interact = function(_, ...) seen = { npc.cellX, npc.cellY }; return "said" end }
local open = true
Follow.addReach(Talk, "interact", function() return px, pz, "up", 5, 4, open end)
check(Talk.interact({}) == "said" and seen[1] == 5 and seen[2] == 4, "the talk finds it on the cell faced")
check(npc.cellX == 5 and npc.cellY == 3, "and it is put back")
open = false
Talk.interact({})
check(seen[2] == 3, "a sign or a counter in front keeps its own press")
open = true
local mine, outerSaw = Talk.interact, nil
Talk.interact = function(...) outerSaw = npc.cellY; return mine(...) end
Follow.keepReach()
Talk.interact({})
check(outerSaw == 4 and npc.cellY == 3, "wraps over a follower mod that wrapped afterwards")

H.report("fixes134")
