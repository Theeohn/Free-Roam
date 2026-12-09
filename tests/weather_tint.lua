-- Gen 3 weather that tints the screen (rain, snow, storms, shade, drought:
-- field_weather_rse.lua's colorMapPass, its canvas logic copied) while the
-- smooth scroll splits the world pass (1.1.6, issue #1: the map and player
-- vanished, then "Cannot render a Canvas to itself!" every frame). The
-- engine's real Renderer and lib/smoothscroll, over a fake love.graphics
-- that keeps what each canvas holds. Each frame must show exactly what the
-- engine alone shows; nothing of ours may be the engine's world canvas or
-- the weather's spare at a pass's start; no canvases may pile up. Also a
-- whole-frame effect drawn in place (lightning flash, orb glow, mosaic) and
-- the battle transition, which copies the world canvas: the same frame as
-- the engine's; and an ordinary frame stays split.
--   luajit weather_tint.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local FRAMES = tonumber(arg[2]) or 4

-- ---- a canvas model --------------------------------------------------------
local G = love.graphics
local cur, nextId = nil, 0
local blend = "alpha"
local window = { id = "WINDOW", items = {} }
local function newCanvas(w, h)
  nextId = nextId + 1
  local c = { id = "C" .. nextId, items = {}, w = w or 240, h = h or 160 }
  function c:getWidth() return self.w end
  function c:getHeight() return self.h end
  function c:getDPIScale() return 1 end
  function c:getFormat() return "normal" end
  function c:setFilter() end
  function c:release() end
  function c:typeOf(t) return t == "Canvas" or t == "Texture" or t == "Drawable" end
  return c
end
local stack = {}
G.newCanvas = function(w, h) return newCanvas(w, h) end
G.getCanvas = function() return cur end
G.setCanvas = function(c) cur = c end
G.clear = function() local t = cur or window; t.items = {} end
G.draw = function(src)
  local t = cur or window
  if type(src) == "table" and src.items then
    if src == t then error("Cannot render a Canvas to itself!", 2) end
    if blend == "replace" then t.items = {} end
    for _, it in ipairs(src.items) do t.items[#t.items + 1] = it end
  else
    t.items[#t.items + 1] = tostring(src)
  end
end
G.push = function(kind) stack[#stack + 1] = { kind = kind, canvas = cur, blend = blend } end
G.pop = function() local s = table.remove(stack); if s and s.kind == "all" then cur, blend = s.canvas, s.blend end end
G.origin = function() end
G.setShader = function() end
G.getShader = function() return nil end
G.setBlendMode = function(m) blend = m or "alpha" end
G.getBlendMode = function() return blend, "alphamultiply" end
G.getColor = function() return 1, 1, 1, 1 end
G.setColor = function() end
G.getScissor = function() return nil end
G.setScissor = function() end
G.translate = function() end
G.isActive = function() return true end

-- ---- the engine renderer, Free-Roam's smooth scroll -------------------------
package.loaded["src.render.PixelCanvas"] = { new = function(w, h) return newCanvas(w, h) end }
local okR, Renderer = pcall(require, "src.render.Renderer")
assert(okR, Renderer)

local pass, fail = 0, 0
local function check(c, m, x) if c then pass = pass + 1 else fail = fail + 1; print("FAIL " .. m, x ~= nil and tostring(x) or "") end end

local function newV()
  local V = { option = function(_, d) return d end, warnOnce = function(l, e) print("WARN", l, e) end,
    warn = function(l, e) print("WARN", l, e) end }
  V.try = function(l, fn, ...) local ok, a, b = pcall(fn, ...); if not ok then print("WARN", l, a) end; return a, b end
  local mods = {}
  V.require = function(n) if mods[n] then return mods[n] end
    local m = assert(loadstring(assert(io.open(dir .. "/lib/" .. n .. ".lua")):read("*a"), n))(V); mods[n] = m; return m end
  V.core = V.require("core")
  V.subpixel = { x = 0, y = 0 }
  return V
end

-- field_weather_rse.lua colorMapPass, as the engine has it (canvas logic only)
local rawGetCanvas = G.getCanvas   -- (a caller holding the real one, as HD sprites does)
local function newWeather()
  local W = { tmp = nil }
  function W.pass(exchangeCanvas, raw)
    local c = raw and rawGetCanvas() or G.getCanvas()
    if not c then return end
    local cw, ch = c:getWidth(), c:getHeight()
    local tmp = W.tmp
    if not tmp or tmp:getWidth() ~= cw or tmp:getHeight() ~= ch then tmp = G.newCanvas(cw, ch); W.tmp = tmp end
    if exchangeCanvas and not G.getScissor() and exchangeCanvas(c, tmp) then
      G.push(); G.origin(); G.setCanvas(tmp)
      if c == tmp then error("Cannot render a Canvas to itself!") end
      tmp.items = {}
      for _, it in ipairs(c.items) do tmp.items[#tmp.items + 1] = "tint(" .. it .. ")" end
      G.pop()
      W.tmp = c
      return tmp
    end
    -- the other branch: the tint drawn in place
    G.push("all"); G.setCanvas(tmp); tmp.items = {}
    for _, it in ipairs(c.items) do tmp.items[#tmp.items + 1] = it end
    G.setCanvas(c); c.items = {}
    for _, it in ipairs(tmp.items) do c.items[#c.items + 1] = "tint(" .. it .. ")" end
    G.pop()
  end
  return W
end

-- a whole-frame effect drawn in place (the lightning flash, the orb glow,
-- the mosaic: each copies the current canvas and draws it back changed)
local function inPlaceEffect(name)
  local c = G.getCanvas()
  local copy = G.newCanvas(c:getWidth(), c:getHeight())
  G.push("all"); G.setCanvas(copy); copy.items = {}
  for _, it in ipairs(c.items) do copy.items[#copy.items + 1] = it end
  G.setCanvas(c); c.items = {}
  for _, it in ipairs(copy.items) do c.items[#c.items + 1] = name .. "(" .. it .. ")" end
  G.pop()
end

-- one frame of the field (game3/display.lua's order): the map, (the surf
-- blob,) the player, an NPC after, the weather (when on), the rain in front;
-- the field's push("all") popped back to the world canvas; the battle
-- transition (when on) copies the world canvas and covers it
local function frame(R, W, L, opt)
  local T = package.loaded["src.core.game3.battle_transition"]
  T.on = opt.transition and true or false
  R:beginWorldPass()
  local fieldCanvas = G.getCanvas()
  G.push("all")
  G.draw("map")
  if L and opt.blob then L.capture(function() G.draw("blob") end) end
  if L then L.capture(function() G.draw("player") end) else
    if opt.blob then G.draw("blob") end
    G.draw("player")
  end
  G.draw("npc")
  if opt.weather then
    W.pass(function(c, r) return R:exchangeWorldCanvas(c, r) end, opt.raw)
    G.draw("rain")
  end
  if opt.flash then inPlaceEffect("flash") end
  G.pop()
  G.setCanvas(R.worldCanvas)
  if opt.transition then
    local world = R.worldCanvas
    local copy = { items = {} }
    for _, it in ipairs(world.items) do copy.items[#copy.items + 1] = it end
    world.items = {}
    for _, it in ipairs(copy.items) do world.items[#world.items + 1] = "swirl(" .. it .. ")" end
  end
  R:endWorldPass()
  window.items = {}
  cur = nil
  R:blitCanvas(R.worldCanvas, 4, 4, nil, 4, 4, 0, 0, 0, 0, 960, 640, 1, 1)
  return table.concat(window.items, " ")
end

-- the engine alone, for the expected frames
local Rx = setmetatable({}, { __index = Renderer })
Rx.worldViewSize = function() return 240, 160 end
local Wx = newWeather()
local function expected(opt) return frame(Rx, Wx, nil, opt) end

package.loaded["src.core.game3.battle_transition"] = { on = false }
package.loaded["src.core.game3.battle_transition"].isActive = function()
  return package.loaded["src.core.game3.battle_transition"].on
end

local V = newV()
assert(V.require("smoothscroll").install(), "smoothscroll did not install")
local L = V.layer
local R = setmetatable({}, { __index = Renderer })
R.worldViewSize = function() return 240, 160 end
local W = newWeather()

local scenarios = {
  { "rain, walking", function() return { weather = true, walk = true } end },
  { "rain, surfing (two held draws)", function() return { weather = true, walk = true, blob = true } end },
  { "rain on and off", function(f) return { weather = f % 2 == 0, walk = true } end },
  { "walk and stand", function(f) return { weather = true, walk = f % 3 ~= 0 } end },
  { "rain every 3rd, surf every 2nd", function(f) return { weather = f % 3 == 0, walk = true, blob = f % 2 == 0 } end },
  { "lightning flash / mosaic", function(f) return { flash = f % 2 == 0, walk = true } end },
  { "flash in the rain", function(f) return { flash = true, weather = true, walk = true, blob = f % 2 == 0 } end },
  { "battle transition", function(f) return { transition = f > 5, walk = true } end },
  { "rain, canvas read past the watch", function(f) return { weather = true, raw = true, walk = true, blob = f % 2 == 0 } end },
}
local canvases = {}
local function countCanvases()
  local seen, n = {}, 0
  local function add(c) if c and not seen[c] then seen[c] = true; n = n + 1 end end
  add(R.worldCanvas); add(W.tmp); add(L.A); add(L.base)
  for _, c in pairs(L.pool) do add(c) end
  return n
end
local peak = 0
for _, sc in ipairs(scenarios) do
  local bad = 0
  for f = 1, 40 do
    local opt = sc[2](f)
    V.subpixel.x, V.subpixel.y = opt.walk and 0.37 or 0, opt.walk and 0.21 or 0
    V.layerSerial = (V.layerSerial or 0) + 1
    local want = expected(opt)
    local ok, got = pcall(frame, R, W, L, opt)
    if not ok then
      bad = bad + 1
      if bad == 1 then print("  " .. sc[1] .. " f" .. f .. ": ERROR " .. tostring(got)) end
    elseif got ~= want then
      bad = bad + 1
      if bad == 1 then print("  " .. sc[1] .. " f" .. f .. ": shows " .. got .. " / engine " .. want) end
    end
    -- nothing of ours is the engine's or the weather's
    for _, c in pairs(L.pool) do
      if c == R.worldCanvas or c == W.tmp then
        bad = bad + 1
        if bad == 1 then print("  " .. sc[1] .. " f" .. f .. ": a canvas of ours is the engine's or the weather's") end
      end
    end
    local n = countCanvases()
    if n > peak then peak = n end
  end
  check(bad == 0, sc[1] .. ": the frame as the engine draws it, nothing shared", bad)
end
check(peak <= 7, "no canvases pile up", peak)

-- an ordinary frame stays split (the player held, the world shifted): the
-- watch never folds it
do
  local folds = 0
  for f = 1, 20 do
    V.subpixel.x, V.subpixel.y = 0.37, 0.21
    V.layerSerial = (V.layerSerial or 0) + 1
    frame(R, W, L, { walk = true, blob = f % 2 == 0 })
    if L.folded then folds = folds + 1 end
  end
  check(folds == 0, "ordinary frames stay split", folds)
  check(G.getCanvas ~= nil and (debug.getinfo(G.getCanvas, "S").short_src:find("smoothscroll") == nil),
    "love.graphics.getCanvas handed back after the pass")
end
print(("weather_tint: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
