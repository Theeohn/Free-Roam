-- drive the real Gen 2 arm's free walk on an open stub map; report frames per
-- cell crossing and the smooth-scroll fraction, for TRUE PACE off and on
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, truePace = assert(arg[1]), arg[2] == "on"
local World = { pollInput = function() end, stepBody = function() end, draw = function() end }
package.loaded["src.world.gen2.World"] = World
local opts = { enabled = true, analog = true, diagonals = true, truePace = truePace }
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function(l, e) print("WARN", l, e) end, warn = function(l, e) print("WARN", l, e) end }
V.try = function(l, fn, ...) local ok, a = pcall(fn, ...); if not ok then print("WARN", l, a) end; return a end
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
local M = assert(loadstring(assert(io.open(dir .. "/lib/gen2.lua")):read("*a")))(V)
M.install()
local FieldMoves = require("src.world.gen2.FieldMoves")
local map = { id = 1 }
function map:inBounds() return true end
function map:isWalkable() return true end
function map:cellCollision() return 0 end
for _, case in ipairs({ { "straight", { "right" } }, { "diagonal", { "right", "down" } } }) do
  local held = {}
  for _, k in ipairs(case[2]) do held[k] = true end
  local input = { isDown = function(_, k) return held[k] == true end }
  local p = { cellX = 4, cellY = 4, px = 64, py = 64, facing = "down" }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game, playerState = FieldMoves.PLAYER_NORMAL,
    busy = function() return false end }, { __index = World })
  game.world = w
  local last, lastF, list = p.cellX + p.cellY * 1000, 0, {}
  for f = 1, 400 do
    w:pollInput(input); w:stepBody()
    local c = p.cellX + p.cellY * 1000
    if c ~= last then list[#list + 1] = f - lastF; last, lastF = c, f end
  end
  print(("%-8s truePace=%-3s cells crossed %2d  frames between crossings: %s"):format(case[1],
    tostring(truePace), #list, table.concat(list, ",", 1, math.min(#list, 18))))
end
