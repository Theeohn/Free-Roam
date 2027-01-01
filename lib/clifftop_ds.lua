-- FREE ROAM / clifftop_ds: the mountains between Johto and Kanto (1.9.9).
--
-- HeartGold and SoulSilver have a hole there: two blocks of the big outdoor map,
-- south of the Indigo Plateau and in the middle of Route 28, Route 26 and Route 22,
-- belong to no map and hold nothing but bare filler rock. On foot nobody sees more of it than its edge. In the air it
-- is the end of the world, and Johto and Kanto lie on two sides of it.
--
-- So it's filled in with clifftop, to fly over and to land on. The three gates stay
-- what they are, each at the foot of it, as in Gold, Silver and Crystal.
-- Nobody gets to it on foot. It belongs to Route 26, so the story opens it with
-- that, and Route 22 and Route 28 behind it with themselves.
--
-- Nothing of the game's is in this file, only how high each corner of a tile is.
-- What it's made of is taken from the player's own game when it is first drawn: one
-- of each kind of cliff tile out of the blocks to its east and west.

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local V = ...

local M = {}

M.MAP, M.AREA, M.CX = 30, 10, 28        -- Route 26; the pictures of the blocks beside it
M.WEST = { map = 32, x = 27 * 32, z = 8 * 32 }
M.EAST = { map = 27, x = 29 * 32, z = 8 * 32 }
M.SOUTH = { map = 30, x = 28 * 32, z = 9 * 32 }
M.TOP, M.WALL = "cliff01gs", "wall01_d"
M.LOW = 8                               -- "0": eight steps of 16 units up

-- 65 rows of 33 corners, north to south
local rows = {}
for row in ([[
  aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 999999999999999999999999999999999 888888888888888888888888888888888
  777777777777777777777777777777777 666666666666666666666666666666666 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555555
  555555555555555555555555555555555 555555555555555555555555555555555 555555555555555555555555555555554
  455555555555555555555555555555554 455555555555555555555555555555554 455555555555555555555555555555554
  444445555555555555555555555544444 333345555555555555555555555543333 222345555555555555555555555543222
  112345555555555555555555555543211 012345555555555555555555555543210 012345555555555555555555555543210
  012345555555555555555555555543210 012345555555555555555555555543210 012345555555555555555555555543210
  012345555555555555555555555543210 012345555555555555555555555543210 112345555555555555555555555543211
  222345555555555555555555555543222 333345555555555555555555555543332 444445555555555555555555555544433
  455555555555555555555555555555443 455555555555555555555555555555543 455555555555555555555555555555544
  455555555555555555555555555555554 455555555555555555555555555555555 455555555555555555555555555555555
  455555555555555555555555555555555 455555555555555555555555555555555 455555555555555555555555555555555
  455555544444444444444455555555555 455555543333333333333455555555555 455555543222222222223455555555555
  455555543211111111123455555555555 444444443210000000123455555555555
]]):gmatch("%S+") do rows[#rows + 1] = row end

-- how high the corner (i, j) is, j counted from the top of the northern block
local function level(i, j)
  local c = rows[j + 1]:byte(i + 1)
  return M.LOW + (c >= 97 and c - 87 or c - 48)
end
M.level = level

-- Where one of each kind of cliff tile lies: which of its corners are a step up
-- (north-west, north-east, south-west, south-east), the block, and the tile in it
local KINDS = {
  ["0001"] = { "WEST", 20, 23 }, ["0010"] = { "EAST", 13, 17 }, ["0011"] = { "EAST", 12, 17 },
  ["0100"] = { "WEST", 25, 6 }, ["0101"] = { "WEST", 20, 24 }, ["0111"] = { "WEST", 28, 23 },
  ["1000"] = { "EAST", 19, 6 }, ["1010"] = { "EAST", 14, 13 }, ["1011"] = { "EAST", 13, 15 },
  ["1100"] = { "EAST", 18, 3 }, ["1101"] = { "WEST", 27, 1 }, ["1110"] = { "EAST", 10, 31 },
}
local cells = {}
for _, cz in ipairs({ 7, 8 }) do
  cells[cz] = { cx = M.CX, cz = cz, map = M.MAP, area = M.AREA, model = "clifftop" .. cz, altitude = 0, clifftop = cz }
end

-- ------- the pieces ---------------------------------------------------------------

local function copy(v)
  local t = {}
  for i = 1, #v do t[i] = v[i] end
  return t
end

-- The triangles of one tile of a block, with its lowest corner at 0, 0, 0
local function pick(parts, name, i, j)
  local x, z, low, list = i * 16 - 256, j * 16 - 256, math.huge, {}
  for _, p in ipairs(parts) do
    local what = name(p)
    local wall, top = what and what:match("^wall01") , what == M.TOP or what == "grass01gs"
    if wall or top then
      local v = p.vertices
      for k = 1, #v - 2, 3 do
        local a, b, c = v[k], v[k + 1], v[k + 2]
        if min(a[1], b[1], c[1]) >= x - 0.01 and max(a[1], b[1], c[1]) <= x + 16.01
          and min(a[3], b[3], c[3]) >= z - 0.01 and max(a[3], b[3], c[3]) <= z + 16.01 then
          low = min(low, a[2], b[2], c[2])
          list[#list + 1] = { wall and true or false, a, b, c }
        end
      end
    end
  end
  for _, t in ipairs(list) do
    for k = 2, 4 do
      local v = copy(t[k])
      v[1], v[2], v[3] = v[1] - x, v[2] - low, v[3] - z
      t[k] = v
    end
  end
  return list
end

-- The land of one block: { wall = vertices, top = vertices }. west and east are
-- the parts of the blocks beside it, name(part) the picture of one.
function M.build(cz, west, east, name)
  local from, pieces = { WEST = west, EAST = east }, {}
  local flat
  for _, p in ipairs(east) do
    if not flat and name(p) == M.TOP then
      for k = 1, #p.vertices - 2, 3 do
        local a, b, c = p.vertices[k], p.vertices[k + 1], p.vertices[k + 2]
        if a[2] == b[2] and b[2] == c[2] then flat = a break end
      end
    end
  end
  if not flat then return nil end
  local wall, top = {}, {}
  local first = (cz - 7) * 32
  for j = 0, 31 do
    for i = 0, 31 do
      local a, b = level(i, first + j), level(i + 1, first + j)
      local c, d = level(i, first + j + 1), level(i + 1, first + j + 1)
      local low = min(a, b, c, d)
      local x, z = i * 16 - 256, j * 16 - 256
      if a == b and b == c and c == d then
        for _, at in ipairs({ { 0, 0 }, { 0, 16 }, { 16, 16 }, { 0, 0 }, { 16, 16 }, { 16, 0 } }) do
          local v = copy(flat)
          v[1], v[2], v[3] = x + at[1], low * 16, z + at[2]
          v[4], v[5] = v[1] / 32, v[3] / 32
          top[#top + 1] = v
        end
      else
        local key = (a - low) .. (b - low) .. (c - low) .. (d - low)
        local kind = KINDS[key]
        if not kind then return nil end
        pieces[key] = pieces[key] or pick(from[kind[1]], name, kind[2], kind[3])
        if #pieces[key] == 0 then return nil end
        for _, t in ipairs(pieces[key]) do
          local list = t[1] and wall or top
          for k = 2, 4 do
            local v = copy(t[k])
            v[1], v[2], v[3] = v[1] + x, v[2] + low * 16, v[3] + z
            if not t[1] then v[4], v[5] = v[1] / 32, v[3] / 32 end
            list[#list + 1] = v
          end
        end
      end
    end
  end
  return { wall = wall, top = top }
end

-- ------- in the game's world --------------------------------------------------------

-- all of it is walled off, and as high as it looks
local tiles = { u16 = function() return 0x8000 end, plates = "" }
local function ground(cz)
  local first = (cz - 7) * 32
  return { plates = {}, height = function(_, x, z)
    local a, b = max(0, min(32, (x + 256) / 16)), max(0, min(32, (z + 256) / 16))
    local i, j = min(31, floor(a)), min(31, floor(b))
    local s, t = a - i, b - j
    j = j + first
    return 16 * ((level(i, j) * (1 - s) + level(i + 1, j) * s) * (1 - t)
      + (level(i, j + 1) * (1 - s) + level(i + 1, j + 1) * s) * t)
  end }
end
local grounds = { [7] = ground(7), [8] = ground(8) }

-- Is this one of the two blocks? (tiles, as the game counts them)
function M.at(x, z)
  if type(x) ~= "number" or type(z) ~= "number" or floor(x / 32) ~= M.CX then return nil end
  return cells[floor(z / 32)]
end

-- World:renderCell. Every way into the land goes through it.
function M.renderCell(before, Maps)
  return function(world, map, x, z)
    local cell = M.at(x, z)
    local row = cell and Maps[map]
    if not (row and row.matrix == 0) then return before(world, map, x, z) end
    if not world.permissions[cell.model] then
      world.permissions[cell.model], world.terrain[cell.model] = tiles, grounds[cell.clifftop]
    end
    return cell
  end
end

-- Scene:land. The parts are the neighbours' own, on meshes of this file.
local function vertices(part)
  local list = {}
  for i = 1, part.mesh:getVertexCount() do list[i] = { part.mesh:getVertex(i) } end
  return list
end

local function dressed(part, list)
  local own = {}
  for k, v in pairs(part) do own[k] = v end
  own.mesh = love.graphics.newMesh(part.mesh:getVertexFormat(), list, "triangles", "static")
  if part.image then own.mesh:setTexture(part.image) end
  own.vertices = nil
  return own
end

local function readable(parts)
  local list = {}
  for i, p in ipairs(parts) do list[i] = { part = p, alpha = p.alpha, vertices = vertices(p) } end
  return list
end

local function dress(scene, cell, before)
  local key = cell.model .. "/" .. cell.area
  local own, world = scene:area(cell.area), scene.world
  local kept = scene.lands[key]
  -- (its pictures are the neighbours': let go of with them)
  if kept and kept.own == own then
    kept.used = scene.frame
    return kept
  end
  local function name(p) return p.part.material and p.part.material.texture end
  local west = readable(before(scene, world:renderCell(M.WEST.map, M.WEST.x, M.WEST.z)).parts)
  local east = readable(before(scene, world:renderCell(M.EAST.map, M.EAST.x, M.EAST.z)).parts)
  local made = M.build(cell.clifftop, west, east, name)
  local land = { parts = {}, props = {}, used = scene.frame, area = cell.area, own = own }
  for _, p in ipairs(made and east or {}) do
    local what = name(p)
    local list = what == M.WALL and made.wall or what == M.TOP and made.top
    if list and #list > 0 then
      land.parts[#land.parts + 1] = dressed(p.part, list)
      if what == M.WALL then made.wall = {} else made.top = {} end
    end
  end
  scene.lands[key] = land
  return land
end

function M.land(before)
  return function(scene, cell)
    if not cell.clifftop then return before(scene, cell) end
    local ok, land = pcall(dress, scene, cell, before)
    if ok then return land end
    -- (better a gap in the mountains than no picture at all)
    V.warnOnce("clifftop.land", land)
    land = { parts = {}, props = {}, used = scene.frame, area = cell.area, own = scene.areas[cell.area] }
    scene.lands[cell.model .. "/" .. cell.area] = land
    return land
  end
end

return M
