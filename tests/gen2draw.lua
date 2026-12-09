package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local log = {}
local World = {}
function World:pollInput() end
function World:stepBody() end
function World:draw()
  local p = self.player
  log[#log + 1] = ("camera-centre px=%.6g py=%.6g"):format(p.px, p.py)
  p:draw(self.ox, self.oy, self.scale)
  if self.nested then self.nested = false; self:draw() end
  log[#log + 1] = ("after px=%.6g py=%.6g"):format(p.px, p.py)
end
package.loaded["src.world.gen2.World"] = World
local V = { option = function(_, d) return d end, warnOnce = function() end, warn = function() end }
V.try = function(_, fn, ...) return select(2, pcall(fn, ...)) end
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
local M = assert(loadstring(assert(io.open(dir .. "/lib/gen2.lua")):read("*a")))(V)
M.install()
local Sprite = {}
function Sprite.draw(pl, ox, oy, scale)
  log[#log + 1] = ("sprite at px=%.6g py=%.6g ox=%.6g oy=%.6g s=%s"):format(pl.px, pl.py, ox, oy, tostring(scale))
end
local n = 0
for _, scale in ipairs({ 1, 2, 3, 4.5 }) do
  for cx = -3.25, 3.25, 0.65 do
    for _, f in ipairs({ { 0.3, 0.7 }, { -0.4, 0.2 }, { 0, 0 }, { 0.5, -0.5 } }) do
      n = n + 1
      local p = setmetatable({ px = 40, py = 56 }, { __index = Sprite })
      local w = setmetatable({ player = p, camera = { x = cx * 7.3, y = cx * -2.9 },
        ox = 11.5 + cx, oy = 3.25 - cx, scale = scale,
        _frPx = 40, _frPy = 56, _frTrueX = 40 + f[1], _frTrueY = 56 + f[2],
        nested = (n % 9 == 0) }, { __index = World })
      w:draw()
      log[#log + 1] = ("restored draw=%s px=%s py=%s"):format(tostring(rawget(p, "draw")), p.px, p.py)
    end
  end
end
for _, l in ipairs(log) do print(l) end
