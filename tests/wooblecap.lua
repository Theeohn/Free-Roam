-- WoobleView recording the field: the player's held draw tags its own
-- untagged images (0.5.1), the free follower's tags NOTHING (0.6.0: its mod
-- sizes and tags the sheets it wants drawn sharp; a shared sprite page
-- under a palette shader must stay as that mod set it). Both are nudged by
-- the same shift so they hold still.
--   luajit wooblecap.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local g = love.graphics
local translated = {}
g.push = function() end
g.pop = function() end
g.translate = function(x, y) translated[#translated + 1] = { x, y } end
local drawnImages = 0
g.draw = function() drawnImages = drawnImages + 1 end
g.getCanvas = function() return nil end
local Renderer = { blitCanvas = function() end, beginWorldPass = function() end,
  endWorldPass = function() end, exchangeWorldCanvas = function() end }
package.loaded["src.render.Renderer"] = Renderer
local tags = {}
-- userdata images, as LOVE's are (Free Roam tags only those)
local info = setmetatable({}, { __mode = "k" })
local function image(name)
  local u = newproxy(true)
  local mt = getmetatable(u)
  local fields = { name = name }
  info[u] = fields
  mt.__index = function(_, k)
    if k == "typeOf" then return function(_, t) return t == "Image" end end
    return fields[k]
  end
  mt.__newindex = function(_, k, v) fields[k] = v end
  return u
end
local ex = {
  tag = function(img, spec) tags[#tags + 1] = img.name; img.spec = spec end,
  tagOf = function(img) return img.spec end,
  isActive = function() return true end,
  enabled = function() return true end,
}
local V = { mod = { find = function(_, id) if id == "gen3-hd-sprites" then return { exports = ex } end end },
  warnOnce = print, warn = print }
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
V.subpixel = { x = 0.4, y = 0.3 }
V.layerSerial = 1
local M = assert(loadstring(assert(io.open(dir .. "/lib/smoothscroll.lua")):read("*a")))(V)
assert(M.install())
local L = V.layer
Renderer:beginWorldPass()
L.lastSx, L.lastSy, L.lastDpiX, L.lastDpiY = 4, 4, 1, 1   -- a 4x window, as the last blit left
assert(L.active and L.wooble, "the pass should be WoobleView's")
local playerImg, pageImg, sizedSheet = image("player"), image("shared page"), image("follower sheet")
sizedSheet.spec = { scale = 1.6 }        -- tagged and sized by its mod at load
L.capture(function() g.draw(playerImg) end)
L.capture(function() g.draw(pageImg); g.draw(sizedSheet) end, true)
print(("tagged: %s"):format(table.concat(tags, ", ")))
print(("shared page left untagged: %s; follower sheet keeps its size: %s"):format(
  tostring(pageImg.spec == nil), tostring(sizedSheet.spec and sizedSheet.spec.scale == 1.6)))
print(("both nudged: %d translates (%.2f, %.2f) and (%.2f, %.2f); images drawn %d"):format(#translated,
  translated[1] and translated[1][1] or 0, translated[1] and translated[1][2] or 0,
  translated[2] and translated[2][1] or 0, translated[2] and translated[2][2] or 0, drawnImages))
local ok = #tags == 1 and tags[1] == "player" and pageImg.spec == nil and sizedSheet.spec.scale == 1.6 and #translated == 2
print(ok and "PASS" or "FAIL")
