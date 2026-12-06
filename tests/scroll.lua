-- Differential trace of the smooth-scroll layer: installs one version's
-- lib/smoothscroll.lua against recording graphics stubs, drives captures
-- and blits, and prints every graphics and blit call in order.
--   luajit scroll.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local log = {}
local function rec(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end log[#log + 1] = table.concat(t, " ") end

-- canvases with identities
local made = 0
local function newCanvas(w, h)
  made = made + 1
  local c = { id = "C" .. made, w = w, h = h }
  function c.getWidth() return c.w end
  function c.getHeight() return c.h end
  function c.release() rec("release", c.id) end
  function c.setFilter() end
  return setmetatable(c, { __tostring = function() return c.id end })
end
local cur = nil
local g = love.graphics
g.newCanvas = function(w, h) return newCanvas(w, h) end
g.getCanvas = function() return cur end
g.setCanvas = function(c) cur = c; rec("setCanvas", c) end
g.getScissor = function() return nil end
g.setScissor = function() end
g.clear = function() rec("clear", cur) end
g.push = function() rec("push") end
g.pop = function() rec("pop") end
g.origin = function() end
g.setShader = function() end
g.setColor = function() end
g.setBlendMode = function(m, a) rec("blend", m, a) end
g.getBlendMode = function() return "alpha", "alphamultiply" end
g.draw = function(src, x, y) rec("draw", src, x, y) end
g.translate = function(x, y) rec("translate", x, y) end
package.loaded["src.render.PixelCanvas"] = { new = function(w, h) return newCanvas(w, h) end }
package.loaded["src.render.PaletteFX"] = { spriteRedraws = function() return {} end }
local Renderer = { blitCanvas = function(self, canvas, sx, sy, zl, zsx, zsy, bx, by)
  rec("blit", canvas, sx, sy, bx, by)
end }
Renderer.beginWorldPass = function() rec("begin") end
Renderer.endWorldPass = function() rec("end") end
Renderer.exchangeWorldCanvas = function(_, c, r) rec("exchange", c, r) end
package.loaded["src.render.Renderer"] = Renderer

local V = { subpixel = { x = 0.25, y = -0.5 }, layerSerial = 1,
  warnOnce = function(l) rec("warn", l) end, mod = { find = function() return nil end } }
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
local M = assert(loadstring(assert(io.open(dir .. "/lib/smoothscroll.lua")):read("*a")))(V)
rec("install", M.install())
local L = V.layer
local A = newCanvas(160, 144)
local R = setmetatable({ worldCanvas = A, worldActive = true }, { __index = Renderer })

for frame = 1, 3 do
  V.layerSerial = V.layerSerial + 1
  Renderer.beginWorldPass(R)
  cur = A
  rec("active", L.active)
  -- frame 1: one capture; frame 2: two in a row; frame 3: a nested one + an error
  local r1, r2 = L.capture(function() rec("player draw"); return "a", nil, "c" end)
  rec("ret", r1, r2)
  if frame >= 2 then
    L.capture(function() rec("blob draw") end)
  end
  if frame == 3 then
    local ok = pcall(L.capture, function() error("boom") end)
    rec("errcap", ok)
  end
  rec("segs", #L.segs)
  for i, s in ipairs(L.segs) do rec("seg", i, s.canvas, s.held) end
  for i, h in ipairs(L.held) do rec("held", i, h[1], h[2]) end
  Renderer.endWorldPass(R)
  Renderer.blitCanvas(R, A, 3, 3, nil, 1, 1, 10, 20, 0, 0, 160, 144, 1, 1)
  -- a re-entrant blit from inside is passed through untouched
  L.capture(function() end)
end
-- the Wooble path: tagging draw in place for the capture only
L.active = true
local tagged = {}
L.wooble = { tagOf = function() return nil end, tag = function(img) tagged[#tagged + 1] = tostring(img) end }
local before = g.draw
L.capture(function() rec("wooble draw") end)
rec("draw restored", g.draw == before)
for _, l in ipairs(log) do print(l) end
