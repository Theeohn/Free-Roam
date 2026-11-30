-- garbage per frame on the hot paths, measured with the collector stopped
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local N = 20000
local function src(name) return assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a") end
local function measure(label, fn)
  for _ = 1, 200 do fn() end   -- warm (caches, pools)
  collectgarbage("collect"); collectgarbage("stop")
  local before = collectgarbage("count")
  for _ = 1, N do fn() end
  local kb = collectgarbage("count") - before
  collectgarbage("restart")
  print(("%-34s %8.1f bytes/frame"):format(label, kb * 1024 / N))
end
-- graphics stubs (as in the scroll trace)
local cur
local function newCanvas(w, h) local c = { w = w, h = h }
  function c.getWidth() return c.w end function c.getHeight() return c.h end
  function c.release() end function c.setFilter() end return c end
local g = love.graphics
g.newCanvas = newCanvas; g.getCanvas = function() return cur end; g.setCanvas = function(c) cur = c end
for _, k in ipairs({ "getScissor", "setScissor", "clear", "push", "pop", "origin", "setShader", "setColor",
  "setBlendMode", "draw", "translate" }) do g[k] = function() end end
g.getBlendMode = function() return "alpha", "alphamultiply" end
package.loaded["src.render.PixelCanvas"] = { new = newCanvas }
local empty = {}
package.loaded["src.render.PaletteFX"] = { spriteRedraws = function() return empty end }
local Renderer = { blitCanvas = function() end, beginWorldPass = function() end,
  endWorldPass = function() end, exchangeWorldCanvas = function() end }
package.loaded["src.render.Renderer"] = Renderer
local World = { pollInput = function() end, stepBody = function() end }
function World:draw() self.player:draw(self.ox, self.oy, self.scale) end
package.loaded["src.world.gen2.World"] = World

local opts = { enabled = true, analog = true, diagonals = true, truePace = true }
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function() end, warn = function() end, subpixel = { x = 0.25, y = -0.5 }, layerSerial = 1,
  mod = { find = function() return nil end } }
V.try = function(_, fn, ...) return select(2, pcall(fn, ...)) end
V.core = assert(loadstring(src("core")))(V)
local C = V.core
assert(loadstring(src("smoothscroll")))(V).install()
local G2 = assert(loadstring(src("gen2")))(V); G2.install()

-- 1. smooth scroll: one world pass with a held player draw and the blit
local L = V.layer
local A = newCanvas(240, 160)
local R = setmetatable({ worldCanvas = A, worldActive = true }, { __index = Renderer })
local playerDraw = function() end
measure("smooth scroll pass (capture+blit)", function()
  V.layerSerial = V.layerSerial + 1
  Renderer.beginWorldPass(R); cur = A
  L.capture(playerDraw)
  Renderer.endWorldPass(R)
  Renderer.blitCanvas(R, A, 3, 3, nil, 1, 1, 10, 20, 0, 0, 240, 160, 1, 1)
end)
-- 2. Gen 2 world draw with the sub-pixel stand-in
local p = setmetatable({ px = 40, py = 56 }, { __index = { draw = function() end } })
local w = setmetatable({ player = p, camera = { x = 3.3, y = 1.1 }, ox = 1, oy = 2, scale = 3,
  _frPx = 40, _frPy = 56, _frTrueX = 40.3, _frTrueY = 56.6 }, { __index = World })
measure("gen2 world draw (sub-pixel)", function() w:draw() end)
-- 3. the TRUE PACE follower wrapper
local fp = { stepFramesCur = 8, stepFrames = 16 }
if C.followerGovernor then
  -- the governor around a follower that starts a step every 16 frames
  local hint = C.newFollowHint()
  local npc = { cellX = 3, cellY = 3, px = 48, py = 48, moving = false, progress = 0, stepFrames = 16, facing = "right" }
  local pl = { px = 70, py = 48 }
  local tick = 0
  local inner = function()
    tick = tick + 1
    if npc.moving then
      npc.progress = npc.progress + 1
      if npc.progress >= npc.stepFrames then npc.moving = false; npc.cellX = npc.targetX; npc.px = npc.cellX * 16 end
    elseif tick % 16 == 0 then
      npc.targetX, npc.targetY, npc.goalX, npc.goalY = npc.cellX + 1, npc.cellY, npc.cellX + 1, npc.cellY
      npc.moving, npc.progress, npc.stepFrames = true, 1, 16
    end
  end
  local gov = C.followerGovernor(inner, { hint = hint, getNpc = function() return npc end,
    getPlayer = function() return pl end, steadyFacing = true })
  local x = 70
  measure("follower governor (per frame)", function()
    x = x + 16 / 27; pl.px = math.floor(x)
    C.setFollowHint(hint, x + 8, 56, 16 / 27, 0); gov()
  end)
elseif C.paceFollowerUpdate and C.followerFrames then
  local hint = C.newFollowHint()
  local fp2 = { stepFramesCur = 8, stepFrames = 16 }
  local paced = C.paceFollowerUpdate(function() end, { "stepFramesCur", "stepFrames" }, hint, function() return fp2 end)
  measure("follower update (adaptive step)", function() C.setFollowHint(hint, 30.3, 12.1, 0.4, 0.3); paced() end)
elseif C.paceFollowerUpdate then
local paced = C.paceFollowerUpdate(function() end, { "stepFramesCur", "stepFrames" },
  function() return true end, function() return fp end)
measure("follower update (TRUE PACE)", function() paced() end)
end
-- 4. the heading read every frame (keys held diagonally)
local input = { isDown = function(_, k) return k == "down" or k == "left" end }
local G2poll = World.pollInput
local w2 = setmetatable({ player = { facing = "down" } }, { __index = World })
measure("gen2 heading poll", function() G2poll(w2, input) end)
