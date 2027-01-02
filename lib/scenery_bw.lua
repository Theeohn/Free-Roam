-- FREE ROAM / scenery_bw: what this mod adds to the land of Black and White (1.9.91).
--
-- In the older games the whole region is one piece. Unova isn't: its towns and routes lie in
-- a ring with nothing in the middle, and the bridges, the big city and a dozen other places
-- are maps of their own behind a gate. So that a flight needs no gate and sees no edge:
--
--   the land      the empty middle is filled (lib/unova has its shape), out of the game's own
--                 grass, trees, cliffs and water. One can come down on it
--   the places    a place with a map of its own is seen from outside, where it belongs, and
--                 the land is seen from inside it: both show the other's own models. Where a
--                 flight crosses over, the two look the same, and nothing has to fade
--   the city      Castelia's towers get their roofs, and the black behind them a second row
--
-- Nothing of the game is changed for it: these are models shown next to its own, and the
-- cells they stand on don't exist for anything but the picture and the flight.

local V = ...
local M = {}

local Field = require("src.core.game5.Field")
local Scene = require("src.core.game5.field.Scene")
local RailCamera = require("src.core.game5.field.RailCamera")
local Castelia = V.require("castelia_bw")

local floor, abs, max, min, huge = math.floor, math.abs, math.max, math.min, math.huge

-- ------- where the places lie ----------------------------------------------------------------
--
-- zone     whose map it is                w, h   its size in tiles
-- x, y     what to add to a tile of it for one of the land    up   and to a height
-- turn     1: its north is the land's east; -1: its west
-- box      the tiles of the land it is shown on
-- side     a bridge has two ends, further apart than the gap they fill: each shows one end
-- shut     only to be looked at from there

local C = {
  { zone = 64, x = 427, y = 448, w = 64, h = 32, box = { 427, 491, 448, 480 } },          -- Nimbasa's amusement park
  { zone = 152, x = 797, y = 554, w = 64, h = 64, box = { 797, 861, 554, 618 } },         -- Dreamyard
  { zone = 155, x = 498, y = 515, w = 128, h = 96, box = { 498, 626, 515, 611 } },        -- Pinwheel Forest
  { zone = 156, x = 590, y = 483, w = 32, h = 32, box = { 590, 622, 483, 515 } },         -- Rumination Field
  { zone = 250, x = 556, y = 483, up = -16, w = 32, h = 32, box = { 556, 588, 483, 515 } },   -- the gate of Skyarrow Bridge
  { zone = 253, x = 203, y = 385, w = 256, h = 96, box = { 247, 288, 416, 448 }, side = "west", bridge = true },    -- Driftveil Drawbridge
  { zone = 253, x = 117, y = 385, w = 256, h = 96, box = { 288, 329, 416, 448 }, side = "east", bridge = true },
  { zone = 255, x = 501, y = 143, w = 96, h = 64, box = { 504, 543, 143, 207 }, side = "west", bridge = true },     -- Village Bridge
  { zone = 255, x = 490, y = 143, w = 96, h = 64, box = { 543, 583, 143, 207 }, side = "east", bridge = true },
  { zone = 263, x = 490, y = 399, w = 192, h = 64, box = { 504, 543, 399, 463 }, side = "west", bridge = true },    -- Marvelous Bridge
  { zone = 263, x = 422, y = 399, w = 192, h = 64, box = { 543, 582, 399, 463 }, side = "east", bridge = true },
  { zone = 254, x = 404, y = 163, turn = 1, w = 32, h = 192, box = { 245, 290, 163, 195 }, side = "west", bridge = true },   -- Tubeline Bridge
  { zone = 254, x = 366, y = 160, turn = 1, w = 32, h = 192, box = { 290, 334, 160, 192 }, side = "east", bridge = true },
  { zone = 158, x = 256, y = 448, w = 96, h = 96, box = { 256, 352, 448, 544 } },         -- Desert Resort
  { zone = 199, x = 64, y = 160, up = 96, w = 64, h = 64, box = { 64, 128, 160, 224 } },  -- Twist Mountain's pit
  { zone = 206, x = 158, y = 90, up = 48, w = 64, h = 64, box = { 158, 222, 90, 154 } },  -- Dragonspiral Tower
  { zone = 232, x = 658, y = 73, up = -80, w = 96, h = 96, box = { 658, 754, 73, 169 } }, -- the crater of Giant Chasm
  { zone = 346, x = 204, y = 116, w = 64, h = 64, box = { 204, 268, 116, 180 } },         -- Moor of Icirrus
  { zone = 376, x = 627, y = 303, w = 64, h = 64, box = { 627, 691, 303, 367 } },         -- Abundant Shrine
  { zone = 385, x = 471, y = 364, w = 32, h = 64, box = { 471, 503, 364, 428 } },         -- Lostlorn Forest
  { zone = 249, x = 244, y = 740, up = -32, turn = -1, w = 256, h = 384, box = { 460, 556, 600, 660 }, side = "east", bridge = true },   -- Skyarrow Bridge
  { zone = 32, x = 414, y = 583, w = 32, h = 64, box = { 414, 446, 599, 647 }, way = "north" },          -- Castelia City, its northern street
  { zone = 30, x = 414, y = 647, w = 32, h = 32, box = { 414, 446, 647, 679 }, shut = true },   -- ...and the plaza
}
M.PLACES = C
local UNDER = { { 458, 556, 600, 629, 0 }, { 228, 334, 146, 198, -64 }, { 702, 740, 224, 226, -64 } }    -- the east end of Skyarrow Bridge; Tubeline Bridge; Undella Bay
-- Black City, or White Forest in the other game
local CITY = { zone = 0, x = 632, y = 372, w = 64, h = 64, box = { 632, 696, 372, 436 } }
C[#C + 1] = CITY
-- the fronts of Castelia, from outside: no way through them
local FRONT = { 402, 458, 608, 696 }

-- Where the game itself goes from map to map with no gate between, or one that leads round a corner:
-- a flight goes over there as well. Zone and number of the one exit, and of the other
local LINES = {
  { 32, 4, 30, 0 }, { 30, 1, 31, 0 }, { 30, 2, 35, 2 }, { 30, 3, 33, 2 }, { 30, 4, 34, 3 },
  { 31, 1, 28, 7 }, { 35, 0, 28, 18 }, { 35, 3, 28, 5 }, { 33, 0, 28, 15 }, { 33, 3, 28, 2 }, { 34, 0, 28, 0 }, { 34, 4, 28, 13 },
  { 28, 8, 36, 0 }, { 28, 6, 37, 1 }, { 28, 17, 38, 0 }, { 28, 4, 38, 1 }, { 28, 16, 39, 0 }, { 28, 3, 39, 1 }, { 28, 14, 40, 0 }, { 28, 1, 40, 1 },
  { 28, 9, 249, 1 }, { 250, 1, 249, 0 },
  { 355, 1, 356, 0 }, { 356, 1, 357, 0 }, { 357, 1, 358, 0 }, { 358, 1, 359, 0 }, { 359, 1, 360, 0 }, { 360, 1, 361, 0 }, { 361, 1, 362, 0 },
  { 362, 1, 363, 0 }, { 363, 1, 364, 0 }, { 364, 1, 214, 14 }, { 214, 10, 136, 0 },
}

local LAND = 0                       -- (the matrix of the land)
local MADE = 2 ^ 24                  -- numbers of cells from here on are ours
local OUTSIDE = 2 ^ 25
local NOBODY = 4294967295
local FILL = { [104] = true, [106] = true, [204] = true }

function M.made(index) return index ~= nil and index >= MADE end

-- ------- the shape of the land --------------------------------------------------------------------

local land
local function shape()
  if land == nil then
    local ok, it = pcall(function()
      local file = V.require("unova")
      local function open(s) return love.data.decompress("string", "zlib", love.data.decode("string", "base64", s)) end
      return { w = file.WIDTH, h = file.HEIGHT, levels = file.LEVELS, corners = open(file.corners), kinds = open(file.kinds), edges = open(file.edges), seams = file.seams or {}, edge = file.EDGE }
    end)
    if not ok then V.warnOnce("scenery.land", it) end
    land = ok and it or false
  end
  return land or nil
end
-- what a corner is: 2k water and 2k + 1 land of the k-th level
local function corner(L, x, y)
  if x < 0 then x = 0 elseif x > L.w then x = L.w end
  if y < 0 then y = 0 elseif y > L.h then y = L.h end
  return L.corners:byte(y * (L.w + 1) + x + 1)
end
local function kind(L, x, y)
  if x < 0 or y < 0 or x >= L.w or y >= L.h then return 1 end
  return L.kinds:byte(y * L.w + x + 1) % 32
end
-- 1: the snow of the northern range, 2: the sand of the heights in the middle, 0: neither
local function biome(L, x, y)
  if x < 0 or y < 0 or x >= L.w or y >= L.h then return 0 end
  return floor(L.kinds:byte(y * L.w + x + 1) / 32)
end
local function edge(L, x, y)
  if x < 0 or y < 0 or x >= L.w or y >= L.h then return 0 end
  return L.edges:byte(y * L.w + x + 1)
end

-- ------- the game's own materials ------------------------------------------------------------------

-- a cell of the land that has each of them
local DONORS = { { 104, nil }, { 106, nil }, { 204, nil }, { 46, 96 }, { 61, 337 }, { 89, 370 }, { 36, 157 }, { 37, 157 }, { 183, 254 }, { at = { 13, 3 }, 355 }, { at = { 15, 5 }, 365 }, { at = { 14, 5 }, 365 }, { at = { 13, 3 }, 355 } }
-- A picture of the game's own with another light on it, made here from the player's own copy:
-- f(r, g, b) of every pixel, its see-through as it was
local function relit(like, f)
  local old = like.mesh:getTexture()
  if not old then return like end
  local g = love.graphics
  local w, h = old:getDimensions()
  local canvas = g.newCanvas(w, h, { dpiscale = 1 })
  local mode, aniso = old:getFilter()
  g.push("all") g.reset() g.setCanvas(canvas) g.clear(0, 0, 0, 0) g.setBlendMode("replace", "premultiplied")
  old:setFilter("nearest", "nearest") g.draw(old, 0, 0) g.pop()
  old:setFilter(mode, aniso)
  local data = canvas:newImageData()
  data:mapPixel(function(_, _, r, gr, b, a) local x, y, z = f(r, gr, b) return x, y, z, a end)
  local new = g.newImage(data)
  new:setFilter(old:getFilter()) new:setWrap(old:getWrap())
  local mesh = g.newMesh(3, "triangles", "static")
  mesh:setTexture(new)
  local out = {}
  for k, v in pairs(like) do out[k] = v end
  out.mesh = mesh
  return out
end
local function whiten(k, above)
  return function(r, g, b)
    if 0.3 * r + 0.55 * g + 0.15 * b < (above or 0) then return r, g, b end
    -- (towards a blue white: the game's daylight is warm)
    return r + (0.84 - r) * k, g + (0.91 - g) * k, b + (1.0 - b) * k
  end
end
-- how much snow lies on each picture of the winter's
local SNOWY = { grass01ax = whiten(0.85), kisetu_yuki = function(r, g, b) return r * 0.86, g * 0.94, b end, gake1_1 = whiten(0.65, 0.55), gake1_0 = whiten(0.65, 0.55), ga_s1_0 = whiten(0.65, 0.55),
  kusa_ec1 = whiten(0.3), kusa_ec2 = whiten(0.25), kusa_ec3 = whiten(0.2), ki02ax = whiten(0.25), ki02bx = whiten(0.3), ki02dx = whiten(0.3),
  ki02c = whiten(0.35), ki03ax = whiten(0.25), ki03bx = whiten(0.3), ki03dx = whiten(0.3),
  michi01a = function(r, g, b) return r * 0.80, g * 0.83, b * 0.90 end, michi01b = function(r, g, b) return r * 0.80, g * 0.83, b * 0.90 end }
-- a way trodden in the sand is darker than the sand
local function trod(r, g, b) return r * 0.86, g * 0.77, b * 0.68 end

-- (the snow is whiter than the game's own thaw of a winter: once for each picture)
local function settled(self, name)
  local f = name:sub(1, 2) == "w:" and SNOWY[name:sub(3)]
  if f and not self.snowed[name] then self.materials[name], self.snowed[name] = relit(self.materials[name], f), true end
  return self.materials[name]
end
local PROPS = { rock01 = true, searock1 = true, ue_grass00 = true }
local function material(self, scene, name)
  local known = self.materials[name]
  if known ~= nil then return known and settled(self, name) or nil end
  -- ("w:..." is the game's winter picture of it, which the snow country wears all year)
  if name:sub(1, 2) == "p:" then
    local like = material(self, scene, name:sub(3))
    local made = like and relit(like, trod) or nil
    self.materials[name] = made or false
    return made
  end
  local pre = name:sub(1, 2) == "w:" and "w:" or ""
  local look = pre == "" and scene or setmetatable({ season = 4 }, { __index = scene })
  for _, d in ipairs(DONORS) do
    local z = self.field:zone(self.field:mapName(d.at and d[1] or d[2] or 370))
    local index = d[1]
    if d.at then index = M.native.cell(self.field, { map = self.field:mapName(d[1]), season = self.season, vars = self.p.vars, flags = self.p.flags }, d.at[1], d.at[2]) end
    local ok, block = pcall(M.native.block, look, index, z, self.p)
    if ok and block[1] then
      -- (the ground's own first; the rocks are among what stands on it)
      for m = 1, PROPS[name:sub(#pre + 1)] and #block or 1 do
        for _, part in ipairs(block[m].parts) do
          local n = pre .. tostring(part.material or ""):gsub("_lm1$", "")
          if self.materials[n] == nil then self.materials[n] = part end
        end
      end
    end
    if self.materials[name] then return settled(self, name) end
  end
  self.materials[name] = false
  V.warnOnce("scenery.material." .. name, "not there")
end

local FORMAT = { { "VertexPosition", "float", 3 }, { "VertexTexCoord", "float", 2 }, { "VertexColor", "byte", 4 }, { "VertexNormal", "float", 4 } }

-- a part like the game's own, with triangles of ours
local function part(like, vertices, cull)
  if not like or #vertices < 3 then return nil end
  local mesh = love.graphics.newMesh(FORMAT, vertices, "triangles", "static")
  local texture = like.mesh:getTexture()
  if texture then mesh:setTexture(texture) end
  local out = {}
  for k, v in pairs(like) do out[k] = v end
  out.mesh, out.joint, out.environment, out.mapped, out.cull = mesh, nil, nil, nil, cull or "none"
  return out
end

local bank

-- ------- building the land ---------------------------------------------------------------------------
--
-- As the game's own land is: level ground, and where it ends a cliff or a bank, one and the same
-- shape drawn along the line. Those lines run straight or at 45 degrees (the corners of the tiles say
-- where). The shapes and their pictures are measured on the game's own cliffs and shores.

local TOP = { "grass01ax", "grass01ax", "sea_mizu1", "gake_futa", "sabaku01", "grass01ax", "michi01b", "gake_michi", "grass01ax", "grass01ax", "sabaku_el", "grass01ax", "p:sabaku_e01", "grass01ax", "sea_mizu1", "grass01ax" }
local WIDE = { 64, 64, 64, 16, 16, 64, 32, 64, 64, 64, 64, 64, 16, 64, 64, 64 }
-- what a level is made of under what lies or grows on it
local BASE = { 1, 1, 3, 4, 5, 1, 1, 1, 1, 1, 5, 1, 5, 1, 3, 1 }
-- a path: its ground, and the edge of it with the grass reaching in
local PATH = { [7] = { "michi01b", "michi01a" }, [8] = { "gake_michi", "gake1_1" } }
local RIM = { "gake1_1", "gake1_1", "gake1_1", "gake1_0", "ga_s1_0" }
local FACE = { "yamagake01", "yamagake01", "yamagake01", "yamagake01", "yamaga_s01" }
local FOOT = { "gake01a", "gake01a", "gake01a", "gake01a", "ga_s01a" }
-- of a strip, top and bottom: how far out, how high, down the picture, and its normal (out, up)
local BANK = {
  { "sea_gake01", 12, -15, 0, -0.2, 1, 17, -14, 0.31, 0.4, 0.9 }, { "sea_gake01", 17, -14, 0.31, 0.4, 0.9, 23, -24, 1, 0.9, 0.5 },
  { "sea_gake02", 22, -16, 0, 0, 1, 25, -21, 0.38, 0, 1 }, { "sea_gake02", 25, -21, 0.38, 0, 1, 32, -21, 0.88, 0, 1 },
  { "sea_gake02", 25, -21, 0.38, 0, 1, 23, -24, 0.56, 0, 1 },
}

-- the corners of a tile in the k-th level, and how many
local function inside(L, k, x, y)
  local t = 2 * k + 1
  local a, b, c, d = corner(L, x, y) >= t, corner(L, x + 1, y) >= t, corner(L, x, y + 1) >= t, corner(L, x + 1, y + 1) >= t
  return (a and 1 or 0) + (b and 1 or 0) + (c and 1 or 0) + (d and 1 or 0), a, b, c, d
end
local R2 = math.sqrt(0.5)
-- The pieces of the line of the k-th level that are this tile's: { x0, y0, x1, y1, nx, ny, tile it looks at }
local function lines(L, k, x, y, out)
  local n, a, b, c, d = inside(L, k, x, y)
  if n < 3 then return out end
  local function side(x0, y0, x1, y1, nx, ny) out[#out + 1] = { x0, y0, x1, y1, nx, ny, x + nx, y + ny } end
  if a and b and inside(L, k, x, y - 1) == 2 then side(x + 1, y, x, y, 0, -1) end
  if c and d and inside(L, k, x, y + 1) == 2 then side(x, y + 1, x + 1, y + 1, 0, 1) end
  if a and c and inside(L, k, x - 1, y) == 2 then side(x, y, x, y + 1, -1, 0) end
  if b and d and inside(L, k, x + 1, y) == 2 then side(x + 1, y + 1, x + 1, y, 1, 0) end
  if n == 3 then
    if not a then out[#out + 1] = { x + 1, y, x, y + 1, -R2, -R2, x, y }
    elseif not b then out[#out + 1] = { x + 1, y + 1, x, y, R2, -R2, x, y }
    elseif not c then out[#out + 1] = { x, y, x + 1, y + 1, -R2, R2, x, y }
    else out[#out + 1] = { x, y + 1, x + 1, y, R2, R2, x, y } end
  end
  return out
end
-- which way out is at a corner of that line, so that two pieces meet
local function outward(L, known, k, x, y, nx, ny)
  local key = (y * 1024 + x) * 8 + k
  local m = known[key]
  if not m then
    local list = {}
    for j = y - 1, y do for i = x - 1, x do lines(L, k, i, j, list) end end
    m = {}
    for _, p in ipairs(list) do
      if p[1] == x and p[2] == y or p[3] == x and p[4] == y then m[#m + 1] = { p[5], p[6] } end
    end
    known[key] = m
  end
  if #m ~= 2 then return nx, ny end
  local a, b = m[1], m[2]
  local dot = 1 + a[1] * b[1] + a[2] * b[2]
  if dot < 0.25 then return nx, ny end
  return (a[1] + b[1]) / dot, (a[2] + b[2]) / dot
end

-- where ours runs into a river: that has one green bed, no blue
local GREEN = { { 228, 346, 145, 206 }, { 500, 602, 128, 255 } }
local function green(x, y)
  for _, g in ipairs(GREEN) do if x >= g[1] and x < g[2] and y >= g[3] and y < g[4] then return true end end
  return false
end
-- ------- where it ends ---------------------------------------------------------------------------------
--
-- A bank of fog, as in the other regions of this mod (lib/border): it lies over the last two tiles
-- and all beyond, in sheets one above the other, and nothing clears it.
local FOG = { 0.66, 0.71, 0.78 }
M.SHEETS, M.APART = 11, 34
local mist
local function wisps()
  if mist then return mist end
  local n = 128
  local data = love.image.newImageData(n, n)
  local function value(x, y, size, seed)
    local i, j = floor(x * size), floor(y * size)
    local fx, fy = x * size - i, y * size - j
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    local function h(a, b) return math.sin((a % size) * 127.1 + (b % size) * 311.7 + seed) * 43758.5453 % 1 end
    return (h(i, j) * (1 - fx) + h(i + 1, j) * fx) * (1 - fy) + (h(i, j + 1) * (1 - fx) + h(i + 1, j + 1) * fx) * fy
  end
  for y = 0, n - 1 do
    for x = 0, n - 1 do
      local v = value(x / n, y / n, 4, 1) * 0.55 + value(x / n, y / n, 9, 7) * 0.45
      local k = 0.90 + 0.20 * v
      data:setPixel(x, y, FOG[1] * k, FOG[2] * k, FOG[3] * k, 0.55 + 0.45 * v)
    end
  end
  mist = love.graphics.newImage(data)
  mist:setFilter("linear", "linear") mist:setWrap("repeat", "repeat")
  return mist
end
-- to what is drawn of the cell whose first tile is (X, Y)
function bank(parts, like, edge, X, Y)
  if not (like and edge) then return end
  if X >= edge[1] + 4 and Y >= edge[2] + 4 and X + 32 <= edge[3] - 4 and Y + 32 <= edge[4] - 4 then return end
  for n = 0, M.SHEETS do
    local list, h = {}, -30 + n * M.APART
    local solid = n == M.SHEETS
    local function at(x, y)
      -- how far in from the nearest edge, and how thick it is there
      local inside = min(x - edge[1], edge[3] - x, y - edge[2], edge[4] - y + max(0, h) / 12)
      inside = inside + 0.35 * math.sin(x * 1.7 + y * 0.9 + n) + 0.35 * math.sin(y * 1.3 - x * 0.7 + n * 2)
      local a = max(0, min(1, (2.2 - inside + (n % 3) * 0.35) / 2.4)) * (inside < -2 and 1 or 0.62)
      return { (x - X) * 16 - 256, h, (y - Y) * 16 - 256, x / 11 + n * 0.37, y / 11 + n * 0.21, 1, 1, 1, a, 0, 1, 0, 0 }, a
    end
    for y = Y, Y + 31 do
      for x = X, X + 31 do
        local p, a = at(x, y)
        local q, b = at(x, y + 1)
        local r, c = at(x + 1, y + 1)
        local s, d = at(x + 1, y)
        if max(a, b, c, d) > 0.004 then for _, v in ipairs({ p, q, r, p, r, s }) do list[#list + 1] = v end end
      end
    end
    local p = part(like, list, "none")
    if p then
      p.mesh:setTexture(wisps())
      p.blended, p.alpha, p.fog, p.lit, p.mixed = true, 1, n, nil, nil
      parts[#parts + 1] = p
    end
  end
end

local function build(self, scene, cx, cy)
  local L = shape()
  if not L then return {} end
  local HS = L.levels
  local sheets = {}
  local function sheet(name)
    local s = sheets[name]
    if not s then s = {} sheets[name] = s end
    return s
  end
  local function vertex(s, x, y, z, u, v, nx, ny, nz)
    s[#s + 1] = { x, y, z, u, v, 1, 1, 1, 1, nx, ny, nz, 1 }
  end
  local X, Y = cx * 32, cy * 32
  local function quad(s, x0, z0, x1, z1, y, size)
    local u0, v0, u1, v1 = (X * 16 + x0 + 256) / size, (Y * 16 + z0 + 256) / size, (X * 16 + x1 + 256) / size, (Y * 16 + z1 + 256) / size
    local a, b = floor(u0), floor(v0)
    u0, u1, v0, v1 = u0 - a, u1 - a, v0 - b, v1 - b
    vertex(s, x0, y, z0, u0, v0, 0, 0.998, 0) vertex(s, x0, y, z1, u0, v1, 0, 0.998, 0) vertex(s, x1, y, z1, u1, v1, 0, 0.998, 0)
    vertex(s, x0, y, z0, u0, v0, 0, 0.998, 0) vertex(s, x1, y, z1, u1, v1, 0, 0.998, 0) vertex(s, x1, y, z0, u1, v0, 0, 0.998, 0)
  end
  local known = {}
  -- a strip along (x0, y0)-(x1, y1), corners of tiles; m: outward at either end, by so many units
  local function strip(name, e, d0, h0, v0, o0, n0, d1, h1, v1, o1, n1)
    local s = sheet(name)
    local u0, u1 = e.u0, e.u1
    local function at(px, pz, m, d, h, u, v, o, n)
      vertex(s, px + m[1] * d, h, pz + m[2] * d, u, v, e.nx * o * 0.998, n * 0.998, e.ny * o * 0.998)
    end
    at(e.ax, e.az, e.m, d0, h0, u0, v0, o0, n0) at(e.ax, e.az, e.m, d1, h1, u0, v1, o1, n1) at(e.bx, e.bz, e.w, d1, h1, u1, v1, o1, n1)
    at(e.ax, e.az, e.m, d0, h0, u0, v0, o0, n0) at(e.bx, e.bz, e.w, d1, h1, u1, v1, o1, n1) at(e.bx, e.bz, e.w, d0, h0, u1, v0, o0, n0)
  end
  -- a cliff or a bank from `top` down; sea: into water that lies on that level
  local function fall(e, top, bottom, sea, k, pre)
    pre = pre or ""
    local d, tall = 0, top - bottom
    if tall >= 12 then
      strip(pre .. RIM[k], e, 0, top, 0, 0, 1, 8, top - 4, 1, 1, 0.3)
      if tall > 20 then
        strip(pre .. FACE[k], e, 8, top - 4, 0, 1, 0.3, 8, bottom + 16, min(1, (tall - 20) / 44), 1, 0.2)
        strip(pre .. FOOT[k], e, 8, bottom + 16, 0, 1, 0.2, 16, bottom, 1, 0.9, 0.4)
      else strip(pre .. FOOT[k], e, 8, top - 4, 0, 0.7, 0.8, 16, bottom, 1, 0.8, 0.6) end
      if not sea then return end
      d = 16
      strip(pre .. TOP[k], e, 15, bottom, 0, 0, 1, 20, bottom, 0.3, 0, 1)
      d = 20
    end
    if sea then
      strip(pre .. RIM[k], e, d, bottom, 0, 0, 1, d + 8, bottom - 4, 1, 0.7, 0.8)
      strip(pre .. FOOT[k], e, d + 8, bottom - 4, 0, 0.7, 0.8, d + 16, bottom - 16, 1, 0.8, 0.6)
      for _, b in ipairs(BANK) do strip(pre .. b[1], e, d + b[2], bottom + b[3], b[4], b[5], b[6], d + b[7], bottom + b[8], b[9], b[10], b[11]) end
    end
  end
  local function piece(x0, y0, x1, y1, nx, ny, m, w)
    -- along it, as the picture runs
    local dx, dy = -ny, nx
    return { ax = (x0 - X) * 16 - 256, az = (y0 - Y) * 16 - 256, bx = (x1 - X) * 16 - 256, bz = (y1 - Y) * 16 - 256, nx = nx, ny = ny, m = m, w = w,
      u0 = ((x0 % 64) * dx + (y0 % 64) * dy), u1 = ((x0 % 64) * dx + (y0 % 64) * dy) + ((x1 - x0) * dx + (y1 - y0) * dy) }
  end
  local function wears(x, y) return biome(L, x, y) == 1 and "w:" or "" end
  -- what grows on a level, seen from a tile at its edge
  local function grows(x, y, k, lies)
    for r = 0, 2 do
      for j = -r, r do
        for i = -r, r do
          local q = kind(L, x + i, y + j)
          if q > 0 and max(corner(L, x + i, y + j), corner(L, x + i + 1, y + j), corner(L, x + i, y + j + 1), corner(L, x + i + 1, y + j + 1)) == 2 * k + 1 then
            if lies and q == 7 then return 7 end
            local b = BASE[q] or 1
            return b == 1 and biome(L, x, y) == 2 and 5 or b
          end
        end
      end
    end
    return 1
  end
  -- A tile of a path. Its corners are well in it or at its edge, and the picture of the edge runs
  -- from the one to the other. (Towards rock, water and a bank it has no edge of grass)
  local function trodden(x, y, x0, z0, h, k)
    local function of(i, j)
      local q = kind(L, i, j)
      if q == 0 or q == 4 or q == 7 or q == 8 then return true end
      local n = corner(L, i, j)
      return corner(L, i + 1, j) ~= n or corner(L, i, j + 1) ~= n or corner(L, i + 1, j + 1) ~= n
    end
    local function well(i, j) return of(i - 1, j - 1) and of(i, j - 1) and of(i - 1, j) and of(i, j) end
    local a, b, c, d = well(x, y), well(x + 1, y), well(x, y + 1), well(x + 1, y + 1)
    if a and b and c and d then return false end
    local s = sheet(wears(x, y) .. PATH[k][2])
    local across = a == b and c == d or not (a == c and b == d) and (x + y) % 2 == 0
    local function at(i, j, on) vertex(s, x0 + i * 16, h, z0 + j * 16, across and (x + i) % 64 or (y + j) % 64, on and 0.97 or 0.03, 0, 0.998, 0) end
    -- (cut along the diagonal that the one corner in or out of it is on)
    if (a ~= b or a ~= c or d ~= b) and (a ~= d or b == c) then
      at(0, 0, a) at(0, 1, c) at(1, 1, d) at(0, 0, a) at(1, 1, d) at(1, 0, b)
    else at(0, 0, a) at(0, 1, c) at(1, 0, b) at(1, 0, b) at(0, 1, c) at(1, 1, d) end
    return true
  end
  -- one flat picture over a tile, or a part of one: as the game lays its flowers and its tall grass
  local function laid(name, x0, z0, x1, z1, y, u0, v0, u1, v1)
    local s = sheet(name)
    vertex(s, x0, y, z0, u0, v0, 0, 0.998, 0) vertex(s, x0, y, z1, u0, v1, 0, 0.998, 0) vertex(s, x1, y, z1, u1, v1, 0, 0.998, 0)
    vertex(s, x0, y, z0, u0, v0, 0, 0.998, 0) vertex(s, x1, y, z1, u1, v1, 0, 0.998, 0) vertex(s, x1, y, z0, u1, v0, 0, 0.998, 0)
  end
  for j = 0, 31 do
    for i = 0, 31 do
      local x, y = X + i, Y + j
      local q = kind(L, x, y)
      local snow = biome(L, x, y) == 1
      if q == 6 or q == 9 or q == 10 or q == 12 or q >= 14 or snow and q == 11 then
        local at = corner(L, x, y)
        local h = HS[floor(at / 2) + 1]
        local x0, z0 = i * 16 - 256, j * 16 - 256
        local w = wears(x, y)
        if q == 6 then
          laid(w .. "kusa_ec3", x0, z0 + 2, x0 + 16, z0 + 18, h + 2, 0, 0, 1, 1)
          laid(w .. "kusa_ec2", x0, z0 + 2, x0 + 16, z0 + 18, h + 6, 0, 0, 1, 1)
          laid(w .. "kusa_ec1", x0, z0 + 2, x0 + 16, z0 + 18, h + 8, 0, 0, 1, 1)
        elseif q == 11 then
          -- (deep snow: soft heaps of it, no two laid alike)
          local u, v = (x * 7 + y * 3) % 5 - 2, (x * 3 + y * 11) % 5 - 2
          laid("w:kisetu_yuki", x0 - 4 + u, z0 - 4 + v, x0 + 20 + u, z0 + 20 + v, h + 3 + (x + y * 2) % 3, 0, 0, 1, 1)
        elseif q == 14 or q == 15 then
          -- a boulder, or a rock standing in the sea: the game's own picture of it, leaning back as there
          local s = sheet(q == 14 and w .. "rock01" or "searock1")
          local u, v = (x * 5 + y * 3) % 5 - 2, (x * 3 + y * 7) % 3
          local ax, bx, south, north = x0 + u, x0 + 16 + u, z0 + 16 - v, z0 - v
          local low, up = h + 2, h + 10
          if q == 15 then
            -- (bigger here and there; its foot in the water)
            local big = (x * 11 + y * 13) % 4 == 0 and 8 or 0
            ax, bx, north, low, up = ax - big, bx + big, north - big, h - 30, h - 20 + big
          end
          vertex(s, ax, low, south, 0, 1, 0, 0.998, 0) vertex(s, bx, low, south, 1, 1, 0, 0.998, 0) vertex(s, bx, up, north, 1, 0, 0, 0.998, 0)
          vertex(s, ax, low, south, 0, 1, 0, 0.998, 0) vertex(s, bx, up, north, 1, 0, 0, 0.998, 0) vertex(s, ax, up, north, 0, 0, 0, 0.998, 0)
        elseif q == 16 then laid("ue_grass00", x0, z0, x0 + 16, z0 + 16, h + 2, 0, 0, 1, 1)
        elseif q == 9 then laid("hana01_1", x0, z0, x0 + 16, z0 + 16, h + 2, 0, 0, 1, 1)
        elseif q == 10 then
          local u, v = x % 2 / 2, y % 2 / 2
          laid("kisetu_hana", x0, z0, x0 + 16, z0 + 16, h + 2, u, v, u + 0.5, v + 0.5)
        else laid(w .. "michi_isi", x0, z0, x0 + 16, z0 + 16, h + 3, 0, 0, 1, 1) end
      end
    end
  end
  for j = 0, 31 do
    local i = 0
    while i < 32 do
      local x, y = X + i, Y + j
      local q = kind(L, x, y)
      if q > 0 then
        local a, b, c, d = corner(L, x, y), corner(L, x + 1, y), corner(L, x, y + 1), corner(L, x + 1, y + 1)
        local lo, hi = min(a, b, c, d), max(a, b, c, d)
        local x0, z0 = i * 16 - 256, j * 16 - 256
        local run = 1
        if lo == hi then
          -- as long a strip of it as there is
          while i + run < 32 and not PATH[q] and TOP[kind(L, x + run, y)] == TOP[q] and biome(L, x + run, y) == biome(L, x, y)
            and corner(L, x + run + 1, y) == lo and corner(L, x + run + 1, y + 1) == lo do run = run + 1 end
        end
        if lo % 2 == 0 then
          local h = HS[lo / 2 + 1]
          if green(x, y) then quad(sheet("kawa_soko_3"), x0, z0, x0 + run * 16, z0 + 16, h - 40, 64) else
          quad(sheet("sea_mizu1_1"), x0, z0, x0 + run * 16, z0 + 16, h - 27, 64)
          quad(sheet("sea_mizu1"), x0, z0, x0 + run * 16, z0 + 16, h - 40, 64)
          end
        else
          local k = lo == hi and q or grows(x, y, (lo - 1) / 2, true)
          local h = HS[(lo - 1) / 2 + 1]
          -- (deep snow lies on snow, loose stones on whatever their country's ground is)
          local top = k == 11 and biome(L, x, y) == 1 and 1 or (k == 12 or k == 14) and biome(L, x, y) == 2 and 5 or k
          if (k == 12 or k == 14) and biome(L, x, y) ~= 2
            and (kind(L, x - 1, y) == 4 or kind(L, x + 1, y) == 4 or kind(L, x, y - 1) == 4 or kind(L, x, y + 1) == 4) then top = 4 end
          if not (PATH[k] and lo == hi and trodden(x, y, x0, z0, h, k)) then quad(sheet(wears(x, y) .. TOP[top]), x0, z0, x0 + run * 16, z0 + 16, h, WIDE[top]) end
        end
        -- the corner of a higher level on it
        for k = floor((lo + 1) / 2), floor((hi - 1) / 2) do
          local n, A, B, C_ = inside(L, k, x, y)
          local g = (n == 3 or n == 4) and grows(x, y, k, true) or 1
          if n == 3 then
            local s, size, h = sheet(wears(x, y) .. TOP[g]), WIDE[g], HS[k + 1]
            local P = not A and { { 1, 0 }, { 0, 1 }, { 1, 1 } } or not B and { { 0, 0 }, { 0, 1 }, { 1, 1 } } or not C_ and { { 0, 0 }, { 1, 1 }, { 1, 0 } } or { { 0, 0 }, { 0, 1 }, { 1, 0 } }
            for _, m in ipairs(P) do
              vertex(s, x0 + m[1] * 16, h, z0 + m[2] * 16, ((x + m[1]) * 16 / size) % 8, ((y + m[2]) * 16 / size) % 8, 0, 0.998, 0)
            end
          end
        end
        i = i + run
      else i = i + 1 end
    end
  end
  -- under a bridge the game has no water where nobody looks from its deck: { x0, x1, y0, y1, level }
  for _, u in ipairs(UNDER) do
    local x0, x1, y0, y1 = max(u[1], X), min(u[2], X + 32), max(u[3], Y), min(u[4], Y + 32)
    if x0 < x1 then
      for y = y0, y1 - 1 do
        local a, b, z = (x0 - X) * 16 - 256, (x1 - X) * 16 - 256, (y - Y) * 16 - 256
        if green(u[1], y) then quad(sheet("kawa_soko_3"), a, z, b, z + 16, u[5] - 41, 64) else
        quad(sheet("sea_mizu1_1"), a, z, b, z + 16, u[5] - 27, 64)
        quad(sheet("sea_mizu1"), a, z, b, z + 16, u[5] - 40, 64)
        end
      end
    end
  end
  -- where a level ends
  for j = 0, 31 do
    for i = 0, 31 do
      local x, y = X + i, Y + j
      local q = kind(L, x, y)
      if q > 0 then
        local lo = min(corner(L, x, y), corner(L, x + 1, y), corner(L, x, y + 1), corner(L, x + 1, y + 1))
        local hi = max(corner(L, x, y), corner(L, x + 1, y), corner(L, x, y + 1), corner(L, x + 1, y + 1))
        for k = 0, floor((hi - 1) / 2) do
          for _, p in ipairs(lines(L, k, x, y, {})) do
            local ox, oy = p[7], p[8]
            if kind(L, ox, oy) > 0 then
              local under = min(corner(L, ox, oy), corner(L, ox + 1, oy), corner(L, ox, oy + 1), corner(L, ox + 1, oy + 1))
              local m, n = { outward(L, known, k, p[1], p[2], p[5], p[6]) }, { outward(L, known, k, p[3], p[4], p[5], p[6]) }
              local e = piece(p[1], p[2], p[3], p[4], p[5], p[6], m, n)
              if under % 2 == 0 then fall(e, HS[k + 1], HS[under / 2 + 1], true, grows(x, y, k), wears(x, y))
              else fall(e, HS[k + 1], HS[(min(under, 2 * k - 1) - 1) / 2 + 1] or HS[1], false, grows(x, y, k), wears(x, y)) end
            elseif 2 * k + 1 > lo and edge(L, ox, oy) > 0 then
              -- (right at the edge of what the game has there)
              local there, n = edge(L, ox, oy), { p[5], p[6] }
              local its = there >= 200 and HS[there - 199] or (there - 64) * 4
              if its < HS[k + 1] - 6 then fall(piece(p[1], p[2], p[3], p[4], p[5], p[6], n, n), HS[k + 1], its, there >= 200, grows(x, y, k), wears(x, y)) end
            end
          end
        end
        -- where it meets what the game has there
        for _, s in ipairs({ { 0, -1, x + 1, y, x, y }, { 0, 1, x, y + 1, x + 1, y + 1 }, { -1, 0, x, y, x, y + 1 }, { 1, 0, x + 1, y + 1, x + 1, y } }) do
          local there = edge(L, x + s[1], y + s[2])
          if there > 0 then
            local wet, sea = lo % 2 == 0, there >= 200
            local ours, its = HS[floor((lo - (wet and 0 or 1)) / 2) + 1], sea and HS[there - 199] or (there - 64) * 4
            local out, back = { s[1], s[2] }, { -s[1], -s[2] }
            if not wet and sea then fall(piece(s[3], s[4], s[5], s[6], s[1], s[2], out, out), ours, min(its, ours), true, BASE[q] or 1, wears(x, y))
            elseif wet and not sea then
              if its >= ours - 20 then fall(piece(s[5], s[6], s[3], s[4], -s[1], -s[2], back, back), max(its, ours), ours, true, 1, wears(x, y)) end
            elseif wet and sea then
              -- (one water above the other: the rock between them)
              if its > ours + 2 then strip(FACE[1], piece(s[5], s[6], s[3], s[4], -s[1], -s[2], back, back), 0, its - 27, 0, 1, 0.3, 0, ours - 40, 1, 1, 0.3)
              elseif its < ours - 2 then strip(FACE[1], piece(s[3], s[4], s[5], s[6], s[1], s[2], out, out), 0, ours - 27, 0, 1, 0.3, 0, its - 40, 1, 1, 0.3)
              else
                -- (the same water, a unit apart at most: ours goes on a little under its, and its bed
                -- a tile, as far as one sees through the water near the line)
                local function on(name, by, h)
                  local x0, z0 = i * 16 - 256, j * 16 - 256
                  local x1, z1 = x0 + 16, z0 + 16
                  if s[1] > 0 then x0, x1 = x1 - 2, x1 + by elseif s[1] < 0 then x0, x1 = x0 - by, x0 + 2 end
                  if s[2] > 0 then z0, z1 = z1 - 2, z1 + by elseif s[2] < 0 then z0, z1 = z0 - by, z0 + 2 end
                  quad(sheet(name), x0, z0, x1, z1, h, 64)
                end
                if not green(x, y) then on("sea_mizu1", 16, its - 42) on("sea_mizu1", 2, its - 26.5) end
              end
            elseif not wet and its > ours + 6 then
              fall(piece(s[5], s[6], s[3], s[4], -s[1], -s[2], back, back), its, its - ours >= 12 and ours or its - 12, false, BASE[q] or 1, wears(x, y))
            elseif not wet then
              -- (well below what is there: behind the teeth of a cliff's top the game has nothing)
              local e = piece(s[3], s[4], s[5], s[6], s[1], s[2], out, out)
              strip(FACE[BASE[q] or 1], e, 0, min(ours, its + 2), 0, 1, 0.3, 0, its - 80, 1.4, 1, 0.3)
              if its < ours - 2 then strip(FACE[BASE[q] or 1], e, 0, ours, 0, 1, 0.3, 0, its - 2, min(1, (ours - its) / 60), 1, 0.3) end
            end
          end
        end
      end
    end
  end
  -- ...and where two places of the game's own meet, one higher than the other
  for _, q in ipairs(L.seams) do
    local flat, at, t0, t1, high, low, way = q[1] == 1, q[2], q[3], q[4], q[5], q[6], q[7]
    local along, across = flat and X or Y, flat and Y or X
    if t0 >= along and t0 < along + 32 and at >= across and at <= across + 32 then
      local nx, ny = flat and 0 or way, flat and way or 0
      local a, b = flat and { t0, at } or { at, t0 }, flat and { t1, at } or { at, t1 }
      if (flat and way < 0) or (not flat and way > 0) then a, b = b, a end
      local e = piece(a[1], a[2], b[1], b[2], nx, ny, { nx, ny }, { nx, ny })
      if q[8] == 1 then
        -- (the higher one is water: its own blue down to the bed, so that no rock shows through it)
        high = high - 14
        local u0, u1 = e.u0, e.u1
        e.u0, e.u1 = u0 / 4, u1 / 4
        strip((green(a[1], a[2]) or green(b[1], b[2])) and "kawa_soko_3" or "sea_mizu1", e, 0.6, high, 0, 0, 1, 0.6, max(low, high - 32), 0.5, 0, 1)
        e.u0, e.u1 = u0, u1
        high = max(low, high - 32)
      end
      if high > low then strip(FACE[1], e, 0, high, 0, 1, 0.3, 0, low, min(1.5, (high - low) / 60), 1, 0.3) end
    end
  end
  -- the trees, two tiles by two: their three rounds of leaves, and two crossed pictures of each
  local round = cx < 9 and cy >= 6 and cy <= 12 and { "ki02c", "ki03bx", "ki03dx", "ki03ax", 23, 46.3 } or { "ki02c", "ki02bx", "ki02dx", "ki02ax", 22, 46.5 }
  for j = 0, 15 do
    local i = 0
    while i < 16 do
      local x, y = X + i * 2, Y + j * 2
      if kind(L, x, y) == 2 and kind(L, x + 1, y + 1) == 2 and kind(L, x + 1, y) == 2 and kind(L, x, y + 1) == 2 then
        local at = corner(L, x + 1, y + 1)
        local h = HS[floor((at - 1) / 2) + 1]
        local run = 1
        while i + run < 16 and kind(L, x + run * 2, y) == 2 and kind(L, x + run * 2 + 1, y + 1) == 2 and corner(L, x + run * 2 + 1, y + 1) == at
          and biome(L, x + run * 2, y) == biome(L, x, y) do run = run + 1 end
        local x0, z0, x1 = i * 32 - 256, j * 32 - 256, (i + run) * 32 - 256
        local w = wears(x, y)
        quad(sheet(w .. round[1]), x0, z0, x1, z0 + 32, h + 3, 32)
        quad(sheet(w .. round[2]), x0, z0, x1, z0 + 32, h + round[5], 32)
        quad(sheet(w .. round[3]), x0, z0, x1, z0 + 32, h + round[6], 32)
        local s = sheet(w .. round[4])
        local function card(ax, az, bx, bz, long)
          local lo, up = h + 3, h + 56
          vertex(s, ax, lo, az, 0, 1, 0, 0.998, 0) vertex(s, bx, lo, bz, long, 1, 0, 0.998, 0) vertex(s, bx, up, bz, long, 0, 0, 0.998, 0)
          vertex(s, ax, lo, az, 0, 1, 0, 0.998, 0) vertex(s, bx, up, bz, long, 0, 0, 0.998, 0) vertex(s, ax, up, az, 0, 0, 0, 0.998, 0)
        end
        card(x0, z0 + 16, x1, z0 + 16, run)
        for t = 0, run - 1 do card(x0 + t * 32 + 16, z0, x0 + t * 32 + 16, z0 + 32, 1) end
        i = i + run
      else i = i + 1 end
    end
  end
  local parts = {}
  for name, vertices in pairs(sheets) do
    local like = material(self, scene, name)
    local p = part(like, vertices, "none")
    if p then parts[#parts + 1] = p end
  end
  V.try("scenery.fog", bank, parts, material(self, scene, "grass01ax"), L.edge, X, Y)
  table.sort(parts, function(p, q) 
    local a, b = p.fog and 2 + p.fog or p.blended and 1 or 0, q.fog and 2 + q.fog or q.blended and 1 or 0
    return a < b
  end)
  if #parts == 0 then return {} end
  return { { parts = parts, x = 0, y = 0, z = 0, angle = 0, land = true, freeRoam = true } }
end

-- ------- one map shown in another ----------------------------------------------------------------------

-- Cuts triangles at one side of a box. axis: 1 or 3; keep what is on the side `sign` of at
local function cut(list, axis, at, sign)
  local out = {}
  for t = 1, #list, 3 do
    local poly, n = {}, 0
    for e = 0, 2 do
      local p, q = list[t + e], list[t + (e + 1) % 3]
      local a, b = (p[axis] - at) * sign, (q[axis] - at) * sign
      if a >= 0 then n = n + 1 poly[n] = p end
      if a > 0 and b < 0 or a < 0 and b > 0 then
        local k = a / (a - b)
        local m = {}
        for i = 1, 13 do m[i] = p[i] + (q[i] - p[i]) * k end
        n = n + 1 poly[n] = m
      end
    end
    for i = 2, n - 1 do out[#out + 1] = poly[1] out[#out + 1] = poly[i] out[#out + 1] = poly[i + 1] end
  end
  return out
end

-- The parts of a model inside of boxes { x0, x1, z0, z1 } of its own units
local function clipped(parts, boxes)
  local out = {}
  for _, p in ipairs(parts) do
    local all = {}
    local mesh = p.mesh
    for i = 1, mesh:getVertexCount() do all[i] = { mesh:getVertex(i) } end
    local kept = {}
    for _, b in ipairs(boxes) do
      local list = cut(cut(cut(cut(all, 1, b[1], 1), 1, b[2], -1), 3, b[3], 1), 3, b[4], -1)
      for _, v in ipairs(list) do kept[#kept + 1] = v end
    end
    out[#out + 1] = part(p, kept, p.cull)
  end
  return out
end

local function toPlace(c, x, y)
  if c.turn == -1 then return c.y - y, x - c.x end
  if c.turn then return y - c.y, c.x - x end
  return x - c.x, y - c.y
end
local function toLand(c, x, y)
  if c.turn == -1 then return c.x + y, c.y - x end
  if c.turn then return c.x - y, c.y + x end
  return x + c.x, y + c.y
end
M.toPlace, M.toLand = toPlace, toLand

-- somebody at that place, for what its blocks depend on
local function visitor(self, zone)
  return setmetatable({ map = self.field:mapName(zone), visitor = true }, { __index = function(_, k) if k == "rail" or k == "upper" then return nil end return self.p[k] end })
end

-- What of a place is seen in a box of the land { x0, x1, y0, y1 } (tiles): models about the middle
-- of cell (cx, cy)
local function shown(self, scene, c, box, cx, cy, out)
  local field = self.field
  local z = field:zone(field:mapName(c.zone))
  if not z then return end
  local who = visitor(self, c.zone)
  local ax, ay = toPlace(c, box[1], box[3])
  local bx, by = toPlace(c, box[2], box[4])
  local px0, px1, py0, py1 = min(ax, bx), max(ax, bx), min(ay, by), max(ay, by)
  local angle = -(c.turn or 0) * math.pi / 2
  local up, n32 = c.up or 0, c.zone == 249 and 128 or 32
  local half = n32 * 8
  for j = max(0, floor(py0 / n32)), min(z.matrix.height - 1, floor((py1 - 0.01) / n32)) do
    for i = max(0, floor(px0 / n32)), min(z.matrix.width - 1, floor((px1 - 0.01) / n32)) do
      local index, owner = M.native.cell(field, who, i, j)
      if index and index < MADE then
        local area = field:zone(field:mapName(owner)) or z
        M.from = true
        local ok, block = pcall(Scene.block, scene, index, area, who)
        M.from = nil
        if ok then
          local mx, my = toLand(c, (i + 0.5) * n32, (j + 0.5) * n32)
          local ox, oz = (mx - (cx + 0.5) * 32) * 16, (my - (cy + 0.5) * 32) * 16
          local b = { max(px0, i * n32), min(px1, i * n32 + n32), max(py0, j * n32), min(py1, j * n32 + n32) }
          local whole = b[1] == i * n32 and b[2] == i * n32 + n32 and b[3] == j * n32 and b[4] == j * n32 + n32
          for n, m in ipairs(block) do
            if n == 1 or m.land then
              local parts = m.parts
              if not whole then parts = clipped(parts, { { (b[1] - i * n32) * 16 - half, (b[2] - i * n32) * 16 - half, (b[3] - j * n32) * 16 - half, (b[4] - j * n32) * 16 - half } }) end
              if #parts > 0 then out[#out + 1] = { parts = parts, x = ox, y = m.y + up, z = oz, angle = angle, land = true, freeRoam = true } end
            elseif not m.scripted and not m.smoke then
              local tx, ty = (m.x + half) / 16 + i * n32, (m.z + half) / 16 + j * n32
              if not m.inside and (m.front or tx >= px0 and tx < px1 and ty >= py0 and ty < py1) then
                local wx, wy = toLand(c, tx, ty)
                out[#out + 1] = { parts = m.parts, door = m.door, x = (wx - (cx + 0.5) * 32) * 16, y = m.y + up, z = (wy - (cy + 0.5) * 32) * 16,
                  angle = m.angle + angle, freeRoam = m.freeRoam or true, id = m.id, front = m.front }
              end
            end
          end
        end
      end
    end
  end
end

-- a cell of the land that the game leaves empty
local function landCell(self, scene, cx, cy)
  local out = build(self, scene, cx, cy)
  for _, c in ipairs(C) do
    local b = c.box
    local x0, x1, y0, y1 = max(b[1], cx * 32), min(b[2], cx * 32 + 32), max(b[3], cy * 32), min(b[4], cy * 32 + 32)
    if x0 < x1 and y0 < y1 then shown(self, scene, c, { x0, x1, y0, y1 }, cx, cy, out) end
  end
  return out
end

-- The land as it is seen from a place: the cells of it whose middle falls on cell (cx, cy) of that
-- place's own grid, without what lies inside of the place
local function around(self, scene, zone, cx, cy)
  local out = {}
  local field = self.field
  local z = field:zone(field:mapName(zone))
  local W, H = z.matrix.width * 32, z.matrix.height * 32
  local who = visitor(self, 370)
  for _, c in ipairs(C) do
    if c.zone == zone then
      -- (the land's cell, by its corners, in tiles of the place)
      local ax, ay = toLand(c, cx * 32 - 32, cy * 32 - 32)
      local bx, by = toLand(c, cx * 32 + 64, cy * 32 + 64)
      for j = floor(min(ay, by) / 32), floor(max(ay, by) / 32) do
        for i = floor(min(ax, bx) / 32), floor(max(ax, bx) / 32) do
          local mx, my = toPlace(c, (i + 0.5) * 32, (j + 0.5) * 32)
          -- which cell of the place shows it: where its middle is, or the nearest outside of it
          local hx, hy = floor(mx / 32), floor(my / 32)
          if mx > 0 and mx < W and my > 0 and my < H then
            local l, r, t, b = mx, W - mx, my, H - my
            local least = min(l, r, t, b)
            if least > 16 then hx = nil
            elseif least == l then hx = -1 elseif least == r then hx = z.matrix.width elseif least == t then hy = -1 else hy = z.matrix.height end
          end
          local here = hx == cx and hy == cy
          if here and c.side then
            local middle = c.turn and my or mx
            local long = c.turn and H or W
            here = (c.side == "west") == (c.turn == 1 and middle > long / 2 or c.turn ~= 1 and middle < long / 2)
          end
          if here then
            local index, owner = M.native.cell(field, who, i, j)
            local area, block
            if index and owner ~= NOBODY then
              area = field:zone(field:mapName(owner))
              local ok, b = pcall(Scene.block, scene, index, area or z, who)
              block = ok and b or {}
            else block = M.landCell(self, scene, i, j) end
            -- what of it is outside of the place, in the cell's own units
            local x0, y0 = toPlace(c, i * 32, j * 32)
            local x1, y1 = toPlace(c, i * 32 + 32, j * 32 + 32)
            if x0 > x1 then x0, x1 = x1, x0 end
            if y0 > y1 then y0, y1 = y1, y0 end
            local boxes = {}
            if x1 <= 0 or x0 >= W or y1 <= 0 or y0 >= H then boxes = nil
            else
              local function box(a, b, e, d) if b - a > 0.01 and d - e > 0.01 then boxes[#boxes + 1] = { a, b, e, d } end end
              box(x0, min(x1, 0), y0, y1) box(max(x0, W), x1, y0, y1)
              box(max(x0, 0), min(x1, W), y0, min(y1, 0)) box(max(x0, 0), min(x1, W), max(y0, H), y1)
            end
            local function own(b)
              local px, py = toLand(c, b[1], b[3])
              local qx, qy = toLand(c, b[2], b[4])
              return { (min(px, qx) - i * 32) * 16 - 256, (max(px, qx) - i * 32) * 16 - 256, (min(py, qy) - j * 32) * 16 - 256, (max(py, qy) - j * 32) * 16 - 256 }
            end
            local angle = (c.turn or 0) * math.pi / 2
            local ox, oz = (mx - (cx + 0.5) * 32) * 16, (my - (cy + 0.5) * 32) * 16
            for n, m in ipairs(block) do
              if n == 1 and not m.freeRoam or m.land then
                local parts = m.parts
                if boxes then
                  local list = {}
                  for k, b in ipairs(boxes) do list[k] = own(b) end
                  parts = clipped(parts, list)
                end
                local sx, sz = m.x, m.z
                if c.turn == 1 then sx, sz = m.z, -m.x elseif c.turn == -1 then sx, sz = -m.z, m.x end
                if #parts > 0 then out[#out + 1] = { parts = parts, x = ox + sx, y = m.y - (c.up or 0), z = oz + sz, angle = m.angle + angle, land = true, freeRoam = true } end
              elseif not m.scripted and not m.smoke then
                local tx, ty = toPlace(c, (m.x + 256) / 16 + i * 32, (m.z + 256) / 16 + j * 32)
                if tx < 0 or ty < 0 or tx >= W or ty >= H then
                  out[#out + 1] = { parts = m.parts, door = m.door, x = (tx - (cx + 0.5) * 32) * 16, y = m.y - (c.up or 0), z = (ty - (cy + 0.5) * 32) * 16,
                    angle = m.angle + angle, freeRoam = true, id = m.id }
                end
              end
            end
          end
        end
      end
    end
  end
  return out
end

-- ------- kept ----------------------------------------------------------------------------------------------

local function keeper(field)
  local self = M.self
  if not self or self.field ~= field then
    self = { field = field, materials = {}, snowed = {}, land = {}, far = {}, placed = {} }
    CITY.zone = field.cart and field.cart.version == "white" and 424 or 0
    for _, c in ipairs(C) do self.placed[c.zone] = true end
    M.self = self
  end
  return self
end
local function ready(field, p)
  local self = keeper(field)
  if not rawget(p, "visitor") then self.p = p end
  local season = field.scene and field.scene.season or p.season or 0
  if self.season ~= season then self.season, self.materials, self.land, self.far, self.snowed = season, {}, {}, {}, {} end
  return self
end

function M.landCell(self, scene, cx, cy)
  local k = cx * 64 + cy
  local cell = self.land[k]
  if not cell then
    local ok, made = pcall(landCell, self, scene, cx, cy)
    if not ok then V.warnOnce("scenery.cell", made) made = {} end
    cell = made
    self.land[k] = cell
  end
  return cell
end

-- The Entralink and the Entree Forest lie nowhere on the land. Around them it goes on as it is
-- in them: more of the same woods and water, to look at only
local SAME = {}
for id = 279, 288 do SAME[id] = true end

-- The cells this mod adds: what Field:cell would answer if they were there
local function number(field, p, cx, cy)
  local z = field:zone(p.map)
  if not z or z.indoor then return nil end
  if z.matrix.owners then
    if cx < -4 or cy < -4 or cx > 34 or cy > 32 then return nil end
    return MADE + (cx + 8) * 64 + cy + 8, NOBODY
  end
  if (SAME[z.id] or keeper(field).placed[z.id]) and cx >= -3 and cy >= -3 and cx < z.matrix.width + 3 and cy < z.matrix.height + 3 then
    return OUTSIDE + z.id * 4096 + (cx + 8) * 64 + cy + 8, NOBODY
  end
end
function M.cell(field, p, cx, cy)
  local index, owner = M.native.cell(field, p, cx, cy)
  if index and not (owner == NOBODY) then return index, owner end
  if M.off then return index, owner end
  local made, by = number(field, p, cx, cy)
  if made then return made, by end
  return index, owner
end

local function content(field, p, scene, index)
  local self = ready(field, p)
  if index >= OUTSIDE then
    local n = index - OUTSIDE
    local cell = self.far[n]
    if not cell then
      local zone, rest = floor(n / 4096), n % 4096
      if SAME[zone] then
        local z = field:zone(field:mapName(zone))
        local i = M.native.cell(field, p, (floor(rest / 64) - 8) % z.matrix.width, (rest % 64 - 8) % z.matrix.height)
        return i and M.native.block(scene, i, z, p) or {}
      end
      local ok, made = pcall(around, self, scene, zone, floor(rest / 64) - 8, rest % 64 - 8)
      if not ok then V.warnOnce("scenery.around", made) made = {} end
      cell = made
      self.far[n] = cell
    end
    return cell
  end
  local n = index - MADE
  return M.landCell(self, scene, floor(n / 64) - 8, n % 64 - 8)
end
M.content = content

-- ------- in the game ------------------------------------------------------------------------------------------

M.native = { cell = Field.cell, block = Scene.block }

function M.start(A, wrap)
  M.A = A
  M.native.cell, M.native.block = Field.cell, Scene.block
  wrap(Field, "cell", function(cell)
    return function(field, p, cx, cy)
      if M.drawing then return M.cell(field, p, cx, cy) end
      local index, owner = cell(field, p, cx, cy)
      -- (one cell of the land is left over from something else, with houses its bank doesn't have)
      if index and owner == NOBODY and not FILL[index] then return nil end
      return index, owner
    end
  end)
  wrap(Field, "block", function(block)
    return function(field, index)
      if M.made(index) then return nil end
      return block(field, index)
    end
  end)
  wrap(Scene, "block", function(block)
    return function(scene, index, zone, p)
      if M.made(index) then return content(scene.field, p, scene, index) end
      local list = block(scene, index, zone, p)
      if not M.off and zone and Castelia.ZONES[zone.id] then return M.city(scene, index, zone, p, list) end
      if not M.off and M.drawing and zone and SAME[zone.id] and zone.matrix.width * zone.matrix.height == 1 then return M.woods(list) end
      return list
    end
  end)
  wrap(Field, "surroundings", function(surroundings)
    return function(field, p, ...)
      local z = field:zone(p.map)
      if z and z.matrix.owners and not M.off and shape() then return nil end
      return surroundings(field, p, ...)
    end
  end)
  wrap(Scene, "draw", function(draw)
    return function(scene, p, ...)
      local was = M.drawing
      M.drawing = scene.pass ~= "none" and not M.off
      if M.drawing then V.try("scenery.sky", M.sky, scene, p) end
      local ok, err = pcall(draw, scene, p, ...)
      M.drawing = was
      if not ok then error(err, 0) end
    end
  end)
end

-- Where the camera looks far enough into the distance to see past the last house: a sky, not black
M.SKY = { { 0.36, 0.60, 0.86 }, { 0.62, 0.82, 0.95 } }
M.HOURS = { [0] = 0.95, [1] = 1, [2] = 0.72, [3] = 0.24 }
function M.sky(scene, p)
  local z = scene.field:zone(p.map)
  local S = M.A and M.A.state
  local sea = z and (z.id >= 36 and z.id <= 40 or z.id == 249)
  if not z or not (Castelia.ZONES[z.id] or sea) or not (S and (S.fly or S.perch)) then return end
  local Clock = require("src.core.game5.Clock")
  local ok, period = pcall(Clock.period, S.game)
  local k = ok and M.HOURS[period] or 1
  local G = love.graphics
  G.push("all")
  G.origin()
  G.setShader() G.setDepthMode("always", false) G.setBlendMode("alpha")
  local canvas = G.getCanvas()
  local w, h = 256, 192
  while type(canvas) == "table" do canvas = canvas[1] end
  if canvas and canvas.getDimensions then w, h = canvas:getDimensions() end
  for i = 0, 15 do
    local t = i / 15
    local c = {}
    for n = 1, 3 do c[n] = (M.SKY[1][n] + (M.SKY[2][n] - M.SKY[1][n]) * t) * k end
    if period == 2 then c[1], c[3] = min(1, c[1] * 1.45), c[3] * 0.72 end
    G.setColor(c[1], c[2], c[3], 1)
    G.rectangle("fill", 0, h * i / 32, w, h / 32 + 1)
  end
  -- (the harbor and the long bridge have open sea below it, and the game's ends early)
  if sea then
    G.setColor(0.085 * k, 0.285 * k, 0.42 * k, 1)
    G.rectangle("fill", 0, h / 2, w, h / 2)
  end
  G.pop()
end

-- Castelia's blocks, with their roofs and the houses behind
local whole = setmetatable({}, { __mode = "k" })
function M.city(scene, index, zone, p, list)
  local known = whole[list]
  if not known then known = {} whole[list] = known end
  local way = M.from and "outside" or "inside"
  if known[way] then return known[way] end
  local who = visitor(ready(scene.field, p), zone.id)
  local out = {}
  for i, m in ipairs(list) do out[i] = m end
  for cy = 0, zone.matrix.height - 1 do
    for cx = 0, zone.matrix.width - 1 do
      if M.native.cell(scene.field, who, cx, cy) == index then
        for _, e in ipairs(Castelia.extras(zone.id, cx, cy, list, scene.season)) do
          if not (e.inside and M.from) and not (e.outside and not M.from) then out[#out + 1] = e end
        end
      end
    end
  end
  known[way] = out
  return out
end

-- a place of one cell is drawn without anything around it: from above, with itself all round
local woods = setmetatable({}, { __mode = "k" })
function M.woods(list)
  local S = M.A and M.A.state
  if not (S and (S.fly or S.perch)) then return list end
  local out = woods[list]
  if not out then
    out = {}
    -- (its land reaches a little past its edge: each just as far as the next begins)
    local own = {}
    for i, m in ipairs(list) do own[i] = i == 1 and setmetatable({ parts = clipped(m.parts, { { -256, 256, -256, 256 } }) }, { __index = m }) or m end
    for i, m in ipairs(own) do out[i] = m end
    for cy = -1, 1 do
      for cx = -1, 1 do
        if cx ~= 0 or cy ~= 0 then
          for i, m in ipairs(own) do
            if not m.scripted then
              local copy = setmetatable({ x = m.x + cx * 512, z = m.z + cy * 512, freeRoam = true, land = i == 1 or m.land }, { __index = m })
              out[#out + 1] = copy
            end
          end
        end
      end
    end
    woods[list] = out
  end
  return out
end

function M.stop()
  M.self, M.drawing = nil, nil
  Castelia.forget()
end

-- Every frame: the next cells of the land, one at a time, before they come into sight
function M.frame(S, p)
  local field, scene = S.field, S.field.scene
  if not scene or type(scene) ~= "table" or M.off then return end
  local z = field:zone(p.map)
  if not z or z.indoor then return end
  local at = S.fly or S.perch
  if not at then return end
  local cx, cy = floor((at.x + 0.5) / 32), floor((at.y + 0.5) / 32)
  for r = 0, 2 do
    for j = -r, r do
      for i = -r, r do
        if max(abs(i), abs(j)) == r then
          local index = M.cell(field, p, cx + i, cy + j)
          if M.made(index) then
            local self = keeper(field)
            local n = index >= OUTSIDE and index - OUTSIDE or index - MADE
            local list = index >= OUTSIDE and self.far or nil
            local there
            if list then there = list[n] else there = self.land[(floor(n / 64) - 8) * 64 + n % 64 - 8] end
            if not there then content(field, p, scene, index) return end
          end
        end
      end
    end
  end
end

-- ------- from one to the other ------------------------------------------------------------------------------

-- is the land there, outside of every map, anything to fly over? (Only the land itself is: what is
-- around a place belongs to the land, and a flight goes over to it)
function M.mine(p, field, x, y)
  local z = field:zone(p.map)
  local L = shape()
  if not (z and z.matrix.owners and L) then return false end
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  local e = L.edge
  if e and (tx < e[1] + 4 or ty < e[2] + 4 or tx >= e[3] - 4 or ty >= e[4] - 4) then return false end
  if tx >= FRONT[1] and tx < FRONT[2] and ty >= FRONT[3] and ty < FRONT[4] then return false end
  for _, c in ipairs(C) do
    local b = c.box
    if tx >= b[1] and tx < b[2] and ty >= b[3] and ty < b[4] then return false end
  end
  return true
end

-- What a tile of this mod's own is: "land", "water", "trees" or "edge" (a bank or a cliff), and
-- the height of its level. nil: not ours
local function read(p, field, x, y, made)
  if M.off or not M.mine(p, field, x, y) then return nil end
  local L = shape()
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  local q = kind(L, tx, ty)
  if q == 0 then return nil end
  if made and not M.made((M.cell(field, p, floor(tx / 32), floor(ty / 32)))) then return nil end
  local a, b, c, d = corner(L, tx, ty), corner(L, tx + 1, ty), corner(L, tx, ty + 1), corner(L, tx + 1, ty + 1)
  if a ~= b or a ~= c or a ~= d then return "edge" end
  local h = L.levels[floor(a / 2) + 1]
  -- (a rock in the sea is in the way, as a boulder on land is)
  if a % 2 == 0 then return q == 15 and "edge" or "water", h end
  return (q == 2 or q == 14) and "trees" or "land", h, q == 6 or q == 11
end
function M.tile(p, field, x, y) return read(p, field, x, y, true) end
-- the same, with whether anything lives in its grass, for a tile whose square has not been made yet
function M.ground(p, field, x, y) return read(p, field, x, y, false) end
-- is there tall grass, or deep sand, on a tile of this mod's own?
function M.country(x, y)
  local L = shape()
  local b = L and biome(L, floor(x + 0.5), floor(y + 0.5)) or 0
  return b == 1 and "snow" or b == 2 and "sand" or nil, b > 0 and kind(L, floor(x + 0.5), floor(y + 0.5)) or nil
end

function M.grassy(p, field, x, y)
  if M.tile(p, field, x, y) ~= "land" then return false end
  local q = kind(shape(), floor(x + 0.5), floor(y + 0.5))
  return q == 6 or q == 11
end

-- places whose models are larger than their map: M.wall alone says how far it goes there
function M.fenced(p, field)
  local z = field:zone(p.map)
  return z ~= nil and (Castelia.ZONES[z.id] or z.id == 249 or z.id >= 36 and z.id <= 40) or false
end

local function inside(c, X, Y)
  local b = c.box
  return X + 0.5 >= b[1] and X + 0.5 < b[2] and Y + 0.5 >= b[3] and Y + 0.5 < b[4]
end

-- the end of a place (x, y) of it belongs to, and where that is in the land
local function outside(zone, x, y)
  local best
  for _, c in ipairs(C) do
    if c.zone == zone then
      if not c.side then best = c
      else
        local west
        if c.turn == -1 then west = y < c.h / 2 elseif c.turn then west = y > c.h / 2 else west = x < c.w / 2 end
        if west == (c.side == "west") then best = c end
      end
    end
  end
  if best then
    local X, Y = toLand(best, x + 0.5, y + 0.5)
    return best, X - 0.5, Y - 0.5
  end
end

-- a bridge is flown along, not off to its side: the reason, or nil
function M.wall(S, p, x, y, h)
  local z = S.field:zone(p.map)
  if not z then return nil end
  if z.matrix.owners then
    if x >= FRONT[1] and x < FRONT[2] and y >= FRONT[3] and y < FRONT[4] and not (x >= 413.5 and x < 445.5) then return "front" end
    return nil
  end
  if Castelia.ZONES[z.id] or z.id >= 36 and z.id <= 40 then
    Castelia.worldOf = M.A.worldOf
    return Castelia.wall(S, p, z.id, x, y)
  end
  if z.id == 249 then
    -- over the bridge, its cables, and the ramp that winds down at the south end
    if x >= 100 and x <= 126 and y >= 12 and y <= 318 or x >= 84 and x <= 154 and y >= 254 and y <= 318 then return nil end
    return "edge"
  end
  local c, X, Y = outside(z.id, x, y)
  if not (c and c.bridge) then return nil end
  local b = c.box
  if Y + 0.5 < b[3] + 2 or Y + 0.5 >= b[4] - 2 then return "edge" end
end

-- ------- lines ----------------------------------------------------------------------------------------------

local UNIT = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local BACK = { up = "down", down = "up", left = "right", right = "left" }

-- an exit of the game's own, in the map: its middle, the way out of it (a unit long), and half its width
local function exit(field, zone, n)
  local z = field:zone(field:mapName(zone))
  local w = z and z.warps[n]
  if not w then return nil end
  if w.exit then return w.exit end
  local e
  if w.rail then
    local data = field:railData(field:mapName(zone))
    local line = data and data.lines[w.rail]
    if not line then return nil end
    local half = floor(line.width / 2)
    local function at(d, l) return M.A.worldOf(data, w.rail, max(0, min(line.length, d)), max(-half, min(half, l))) end
    local d, l = w.x + (w.width - 1) / 2, w.y + (w.height - 1) / 2
    local x, y, h = at(d, l)
    if not x then return nil end
    local ax, ay, bx, by
    if w.width >= w.height and w.width > 1 or abs(w.y) >= half - 1 and w.height == 1 then
      -- over the side of the line
      ax, ay = at(d, l - (w.y > 0 and 1 or -1) * 2)
      bx, by = at(w.x - 0.5, l)
    else
      ax, ay = at(d + (d < line.length / 2 and 2 or -2), l)
      bx, by = at(d, w.y - 0.5)
    end
    local nx, ny = x - ax, y - ay
    local len = math.sqrt(nx * nx + ny * ny)
    e = { x = x, y = y, h = h, nx = nx / len, ny = ny / len, half = math.sqrt((bx - x) ^ 2 + (by - y) ^ 2), rail = true }
  else
    local d = UNIT[BACK[w.dir] or "up"]
    e = { x = w.x + (w.width - 1) / 2, y = w.y + (w.height - 1) / 2, nx = d[1], ny = d[2], half = (d[1] ~= 0 and w.height or w.width) / 2 }
  end
  w.exit = e
  return e
end
M.exit = exit

-- over one of those lines this step? Then to where
local function crossing(S, zone, x, y, wx, wy)
  local field = S.field
  local near, best
  for _, l in ipairs(LINES) do
    local n = l[1] == zone and 2 or l[3] == zone and 4 or nil
    if n then
      local e = exit(field, zone, l[n])
      if e then
        local dx, dy = x - e.x, y - e.y
        local out = dx * e.nx + dy * e.ny
        local beside = -dx * e.ny + dy * e.nx
        if out >= 0.4 and out < 3 and wx * e.nx + wy * e.ny > 0.05 and abs(beside) <= max(e.half + 1.5, M.BROAD[zone] or 0) then
          local to, k = l[n == 2 and 3 or 1], l[n == 2 and 4 or 2]
          local t = exit(field, to, k)
          -- (what is on the right on the way out is on the right on the way in)
          if t and (not near or abs(beside) < near) then
            near = abs(beside)
            local b = max(-1, min(1, beside / max(0.5, e.half))) * max(0, t.half - 0.5)
            best = { to, t.x - t.nx * 1.2 + t.ny * b, t.y - t.ny * 1.2 - t.nx * b, t, e }
          end
        end
      end
    end
  end
  if best then return unpack(best) end
  -- the plaza and the harbor are round: between two streets, the nearer of them
  local round = M.ROUND[zone]
  if round then
    local rx, ry = x - round[1], y - round[2]
    local far = math.sqrt(rx * rx + ry * ry)
    local way = (wx * rx + wy * ry) / max(far, 0.01)
    if far >= round[3] and way > 0.3 and round.out or far <= round[3] and way < -0.3 and not round.out then
      local angle = math.atan2(ry, rx)
      for _, l in ipairs(LINES) do
        local n = l[1] == zone and 2 or l[3] == zone and 4 or nil
        local e = n and exit(field, zone, l[n])
        if e and (e.nx * rx + e.ny * ry > 0) == (round.out == true) then
          local d = abs((math.atan2(e.y - round[2], e.x - round[1]) - angle + math.pi) % (2 * math.pi) - math.pi)
          if d < math.rad(40) and (not near or d < near) then
            local to, k = l[n == 2 and 3 or 1], l[n == 2 and 4 or 2]
            local t = exit(field, to, k)
            if t then near, best = d, { to, t.x - t.nx * 1.2, t.y - t.ny * 1.2, t, e } end
          end
        end
      end
      if best then return unpack(best) end
    end
  end
end
M.ROUND = { [30] = { 15.5, 12.5, 30, out = true }, [28] = { 47.8, 47, 18 } }
-- (streets are open from house to house, whatever part of them is the exit)
M.BROAD = { [31] = 17, [32] = 17, [33] = 7, [34] = 9, [35] = 7, [249] = 14, [214] = 6, [136] = 12 }

-- Does this step of a flight lead over to another map? True once it is done, or can't be
function M.portal(game, S, x, y, wx, wy)
  local p, field, f = game.player, S.field, S.fly
  local z = field:zone(p.map)
  if not z or M.off then return false end
  do
    local to, tx, ty, t, e = crossing(S, z.id, x, y, wx, wy)
    if to then
      local here, there = e.h or S.surface:floor(p, e.x - e.nx, e.y - e.ny), t.h or 0
      M.A.pass(game, S, field:mapName(to), tx, ty, f.h - here + there, { e, t })
      return true
    end
  end
  local X, Y, h, from = x, y, f.h, nil
  if not z.matrix.owners then
    local c
    c, X, Y = outside(z.id, x, y)
    if not c or c.shut then return false end
    if inside(c, X, Y) then return false end
    if c.way == "north" and Y + 0.5 >= c.box[3] then return false end
    if c.side and not (c.side == "west" and X + 0.5 < c.box[1] or c.side == "east" and X + 0.5 >= c.box[2]) then return false end
    h, from = h + (c.up or 0), c
  end
  -- the map of the land there
  local tx, ty = floor(X + 0.5), floor(Y + 0.5)
  local any = field:mapName(370)
  local index, owner = M.native.cell(field, { map = any, season = p.season, vars = p.vars, flags = p.flags }, floor(tx / 32), floor(ty / 32))
  local map = index and owner ~= NOBODY and field:mapName(owner) or nil
  if not map then
    for _, c in ipairs(C) do
      if c ~= from and not c.shut and inside(c, X, Y) then
        if from and c.zone == from.zone then return false end
        local bx, by = toPlace(c, X + 0.5, Y + 0.5)
        -- (the land's east, in that place)
        local ax, ay = toPlace(c, 1, 0)
        local ox, oy = toPlace(c, 0, 0)
        M.A.pass(game, S, field:mapName(c.zone), bx - 0.5, by - 0.5, h - (c.up or 0), c.turn and { { nx = 1, ny = 0 }, { nx = ox - ax, ny = oy - ay } } or nil)
        return true
      end
    end
    if not from then return false end
    -- (over land of ours: the nearest map of the game's own is the one the player is on)
    map = M.near(field, p, tx, ty, S.story) or any
  elseif not from then return false end
  local back
  if from and from.turn then
    local ax, ay = toLand(from, 1, 0)
    local ox, oy = toLand(from, 0, 0)
    back = { { nx = 1, ny = 0 }, { nx = ox - ax, ny = oy - ay } }
  end
  M.A.pass(game, S, map, X, Y, h, back)
  return true
end

-- the nearest map of the land to a tile that is on none (one the story has opened)
function M.near(field, p, tx, ty, story)
  local who = { map = field:mapName(370), season = p.season, vars = p.vars, flags = p.flags }
  local cx, cy = floor(tx / 32), floor(ty / 32)
  for r = 1, 29 do
    local best, far
    for j = -r, r do
      for i = -r, r do
        if max(abs(i), abs(j)) == r then
          local index, owner = M.native.cell(field, who, cx + i, cy + j)
          if index and owner ~= NOBODY then
            local d = ((cx + i + 0.5) * 32 - tx) ^ 2 + ((cy + j + 0.5) * 32 - ty) ^ 2
            if (not far or d < far) and (not story or story:map(field:mapName(owner)) == true) then far, best = d, owner end
          end
        end
      end
    end
    if best then return field:mapName(best) end
  end
end

-- the map a piece of this mod's own land belongs to: the nearest one
local homes = {}
function M.home(field, p, x, y)
  local tx, ty = floor(x / 4), floor(y / 4)
  if homes.field ~= field then homes = { field = field } end
  local key = ty * 1024 + tx
  if homes[key] == nil then homes[key] = M.near(field, p, tx * 4 + 2, ty * 4 + 2) or false end
  return homes[key] or nil
end

return M
