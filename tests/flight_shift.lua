-- FLIGHT: the rider stays on the mount's body through its wing beat (the
-- Crobat jitter). Real Untamed Tohjo GBC frames (Crobat, Pidgeotto, Pidgeot,
-- Bulbasaur), drawn
-- through F.measureShift into a stand-in canvas; then the ride's draw with a
-- measured shift and without one.
--   luajit flight_shift.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check

-- 16 x 16 alpha masks of the two wing frames, copied from Untamed Tohjo's
-- assets/mon/atlas.png ('#' = opaque)
local FRAMES = {
  ["169_left_a"] = {
    "...........####.",
    "..........####..",
    ".....##..####...",
    "....###.#####...",
    "...#########....",
    "..##########....",
    "..##########....",
    "..########......",
    "..#######.......",
    "...#####........",
    "....#####.......",
    "........##......",
    "........##......",
    ".........#......",
    "................",
    "................",
  },
  ["169_left_b"] = {
    "................",
    "................",
    ".....##.........",
    "....###.........",
    "...#####...#....",
    "..######..##....",
    "..#######.##....",
    "..#########.....",
    "..#########.....",
    "...########.....",
    "....#######.....",
    "........####....",
    "........#####...",
    "..........###...",
    "...........###..",
    "............##..",
  },
  ["169_down_a"] = {
    "#..............#",
    "##............##",
    "###.##.##.##.###",
    "###.########.###",
    "###.########.###",
    ".###.######.###.",
    ".##############.",
    "..############..",
    "....########....",
    "...##########...",
    "...##.####.##...",
    "...#........#...",
    "................",
    "................",
    "................",
    "................",
  },
  ["169_down_b"] = {
    "................",
    "................",
    "....##.##.##....",
    "..#.########.#..",
    "..#.########.#..",
    "..##.######.##..",
    "..############..",
    "...##########...",
    ".##############.",
    ".###.######.###.",
    "###...####...###",
    "###..........###",
    "##............##",
    "#..............#",
    "................",
    "................",
  },
  ["17_down_a"] = {
    "................",
    ".......#........",
    ".......##.......",
    "......####......",
    ".#....####....#.",
    "###..######..###",
    "###..######..###",
    "####.######.####",
    "################",
    ".##############.",
    ".##############.",
    "..############..",
    "....########....",
    ".....######.....",
    ".....##..##.....",
    "................",
  },
  ["17_down_b"] = {
    "................",
    ".......#........",
    ".......##.......",
    "......####......",
    "......####......",
    ".....######.....",
    ".....######.....",
    "....########....",
    "..############..",
    ".##############.",
    ".##############.",
    "################",
    "###.########.###",
    "##...######...##",
    ".....##..##.....",
    "................",
  },
  ["18_down_a"] = {
    ".......#........",
    "......###.......",
    ".#....####....#.",
    "##....####....##",
    "###..#####...###",
    "###..######..###",
    "####.######.####",
    "################",
    "################",
    ".##############.",
    ".##############.",
    "..############..",
    "...##########...",
    ".....######.....",
    ".....######.....",
    "................",
  },
  ["18_down_b"] = {
    ".....##.........",
    ".....###........",
    "......###.......",
    "......###.......",
    ".....#####......",
    ".....#####......",
    ".....######.....",
    "....########....",
    "...##########...",
    "..############..",
    "..############..",
    ".##############.",
    ".##############.",
    ".###.######.###.",
    ".###.######.###.",
    "..##........##..",
  },
  ["1_down_a"] = {
    "................",
    ".......##.......",
    "......####......",
    "....########....",
    "...##########...",
    "..############..",
    "..############..",
    ".##############.",
    "..############..",
    "..############..",
    "..############..",
    "..############..",
    "..############..",
    "..############..",
    "...##......##...",
    "................",
  },
  ["1_down_b"] = {
    "................",
    "................",
    ".......##.......",
    "......####......",
    "....########....",
    "...##########...",
    "..############..",
    "..#############.",
    "..#############.",
    ".#############..",
    "..############..",
    "..############..",
    "..############..",
    "..###########...",
    "...##########...",
    "..........##....",
  },
}

-- an ImageData-like stand-in over a mask placed at (ox, oy) on a w x h canvas
local function maskData(mask, w, h, ox, oy)
  return {
    getDimensions = function() return w, h end,
    getPixel = function(_, x, y)
      local row = mask and mask[y - oy + 1]
      local c = row and x >= ox and x < ox + 16 and row:sub(x - ox + 1, x - ox + 1) or "."
      return 0, 0, 0, c == "#" and 1 or 0
    end,
  }
end

local opts = { flight = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 1)
local F = V.require("flight")
V.flight = F
local Mount = V.require("mount")

-- ---- the body's shift: the offset laying one frame best over the other -----------------------
local function shiftOf(key)
  return F.frameShift(maskData(FRAMES[key .. "_a"], 16, 16, 0, 0), maskData(FRAMES[key .. "_b"], 16, 16, 0, 0))
end
check(shiftOf("169_left") == 0, "Crobat facing left: a wing swings over its back, its body holds still", shiftOf("169_left"))
check(shiftOf("169_down") == 0, "Crobat facing down: its wings drop, its body does not")
check(shiftOf("17_down") == 0, "Pidgeotto facing down: body still")
check(shiftOf("18_down") == 0, "Pidgeot facing down: its wings swap, its body holds", shiftOf("18_down"))
check(shiftOf("1_down") == 1, "Bulbasaur facing down: its whole body a pixel lower on the second step",
  shiftOf("1_down"))
-- the same through raw RGBA8 bytes (LOVE's ImageData:getString), as a real canvas hands them
local function byteData(mask)
  local t = {}
  for y = 1, 16 do
    for x = 1, 16 do t[#t + 1] = (mask[y]:sub(x, x) == "#") and "\0\0\0\255" or "\0\0\0\0" end
  end
  local str = table.concat(t)
  return { getDimensions = function() return 16, 16 end, getFormat = function() return "rgba8" end,
    getString = function() return str end, getPixel = function() error("getPixel must not be needed") end }
end
check(F.frameShift(byteData(FRAMES["1_down_a"]), byteData(FRAMES["1_down_b"])) == 1
  and F.frameShift(byteData(FRAMES["169_left_a"]), byteData(FRAMES["169_left_b"])) == 0,
  "read from raw bytes: the same answers")
check(F.frameShift(maskData(nil, 16, 16, 0, 0), maskData(FRAMES["18_down_a"], 16, 16, 0, 0)) == nil,
  "nothing drawn: no measurement")

-- ---- measured through a canvas: the frame the art draws for each beat ---------------------
local painted       -- the mask the art drew last
local G = love.graphics
local realCanvas = G.newCanvas
G.newCanvas = function(w, h)
  local c = { w = w, h = h }
  function c.newImageData(self) return maskData(painted, self.w, self.h, 56, 96) end
  return c
end
local function artFor(key)
  local art = { beat = 0 }
  function art:tick(clock) self.beat = math.floor(clock / Mount.FLAP_TICKS) % 2 end
  function art:draw(tx, ty, camX, camY, facing)
    check(tx - camX == 56 and ty - camY == 96, "the art drawn on the canvas's tile")
    painted = FRAMES[key .. "_" .. facing .. "_" .. (self.beat == 0 and "a" or "b")]
  end
  return art
end
F.state.clock = 7
local crobat = artFor("169")
local d = F.measureShift(crobat, "left")
check(d == 0, "measured through the canvas: Crobat's body holds still", d)
check(crobat.beat == 0, "the art put back on the flight's own beat after measuring", crobat.beat)
check(F.measureShift(artFor("1"), "down") == 1, "measured through the canvas: Bulbasaur's drops a pixel")
G.newCanvas = realCanvas

-- ---- the ride's draw: the rider follows the body, the bob is the art's own ----------------
H.recordGraphics()
local mountY = {}
local art = { source = "test", beat = 0 }
function art:tick(clock) self.beat = math.floor(clock / Mount.FLAP_TICKS) % 2 end
function art:height() return 16 end
function art:seat() return nil end
function art:draw(_, py) mountY[self.beat] = py end
local S = F.state
S.phase, S.t, S.art, S.facing, S.dip = "air", 1, art, "left", nil
local function ride(beat, shift)
  art.beat = beat
  S.geo = { left = { h = 16, shift = shift } }
  local riderDy
  F.drawRide(100, 100, 0, 0, function(_, dy) riderDy = dy end)
  return riderDy, mountY[beat]
end
-- shifted art (Crobat left): no added bob; the rider drops with the body
local r0, m0 = ride(0, 2)
local r1, m1 = ride(1, 2)
check(m1 == m0, "art that moves its own body: the ride adds no bob of its own", m0 .. " / " .. m1)
check(r1 - r0 == 2, "the rider drops with the body, 2 px", r1 - r0)
-- art whose body holds still (or unmeasured): mount and rider rise together
r0, m0 = ride(0, 0)
r1, m1 = ride(1, 0)
check(m0 - m1 == F.BOB and r0 - r1 == F.BOB, "a still body: the whole ride bobs a pixel, together")
r0, m0 = ride(0, nil)
r1, m1 = ride(1, nil)
check(m0 - m1 == F.BOB and r0 - r1 == F.BOB, "unmeasured art: the plain bob, together")
S.phase, S.art, S.geo = "idle", nil, {}

H.report("flight_shift")
