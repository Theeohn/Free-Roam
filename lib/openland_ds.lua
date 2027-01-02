-- FREE ROAM / openland_ds: the land between the routes of HeartGold and SoulSilver.
--
-- The outdoors of these two games is one big grid of squares, 32 tiles wide, and only a
-- quarter of them are maps. The others hold nothing, or the trees, water and rock one sees
-- past the edge of a route. Here they become country: woods, mountains, lakes, sea and
-- islands, on the game's own kinds of tile. So it is ground like any other: it's walked and
-- surfed on, and its tall grass and its water have the wild Pokemon of the route it lies by.
--
--   lib/johto_kanto   which kind of ground lies where, and how high
--   here              what it looks like: every tile is a copy of one of the game's own,
--                     made when a square first comes into view
--
-- The squares that are maps are left as they are. Nothing of the game's is in these files.

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local V = ...
local Track = V.require("maglev_ds")
local M = {}

M.TREE = 49.34            -- units: how high a tree is
M.hidden = 0              -- above 0: the grid as the game has it (for lib/story_ds)

-- ------- the shape --------------------------------------------------------------------------

local shape
local function data()
  if shape == nil then
    local ok, it = pcall(function()
      local file = V.require("johto_kanto")
      local function open(s) return love.data.decompress("string", "zlib", love.data.decode("string", "base64", s)) end
      file.ground, file.level, file.skin = open(file.ground), open(file.level), open(file.skin)
      file.w, file.h = file.W * 32, file.H * 32
      return file
    end)
    if not ok then V.warnOnce("openland.data", it) end
    shape = ok and it or false
  end
  return shape or nil
end

local function look(D, x, z)
  return x >= 0 and z >= 0 and x < D.w and z < D.h and D.ground:byte(floor(z) * D.w + floor(x) + 1) or 0
end
-- what it is dressed in: 0 as Johto and Kanto are, 1 snow, 2 to 4 (trees) the colours of Ecruteak
local function skin(D, x, z) return D.skin:byte(z * D.w + x + 1) end
local function level(D, x, z) return D.level:byte(z * (D.w + 1) + x + 1) end

-- past the edge of it all: seen, not entered
local function beyond(D, x, z)
  local e = D.edge
  return e ~= nil and (x < e[1] or z < e[2] or x >= e[3] or z >= e[4])
end

local SOLID = 0x8000
local function permission(D, x, z)
  local k = look(D, x, z)
  if Track.closed(floor(z) * D.w + floor(x)) then return SOLID end
  if beyond(D, x, z) then return SOLID end
  if k == 1 then return 21 elseif k == 2 or k == 3 or k == 6 then return 0 elseif k == 4 then return SOLID + 6
  elseif k == 5 or k == 0 then return SOLID end
  return D.looks[k - D.BASE + 1][8]
end
local function kindOf(D, x, z)
  local k = look(D, x, z)
  return k == 1 and "W" or k >= D.BASE and D.looks[k - D.BASE + 1][1] or k == 4 and "T" or k == 5 and "C" or "G"
end

-- How high the ground is at a point of the whole grid, in units
local function height(D, wx, wz)
  local a, b = max(0, min(D.w - 1e-3, wx / 16)), max(0, min(D.h - 1e-3, wz / 16))
  local i, j = floor(a), floor(b)
  local kind = kindOf(D, i, j)
  if kind == "W" then return 8 end
  local nw, ne, sw, se = level(D, i, j), level(D, i + 1, j), level(D, i, j + 1), level(D, i + 1, j + 1)
  local s, t = a - i, b - j
  local y = 16 * ((nw * (1 - s) + ne * s) * (1 - t) + (sw * (1 - s) + se * s) * t)
  return kind == "P" and y - 2 or y, max(nw, ne, sw, se) - min(nw, ne, sw, se)
end

-- ------- its squares in the game's grid ---------------------------------------------------------

local cells = {}
local function make(world, cx, cz, Maps)
  local D = data()
  if not D or cx < 0 or cz < 0 or cx >= D.W or cz >= D.H then return nil end
  local key = cz * D.W + cx
  if cells[key] ~= nil then return cells[key] or nil end
  local from = D.own[key + 1]
  cells[key] = false
  if from == 0 then return nil end
  from = from - 1
  local near = M.native(world, M.ANY, from % D.W * 32, floor(from / D.W) * 32)
  if not near then return nil end
  cells[key] = { cx = cx, cz = cz, map = near.map, area = near.area, model = "openland" .. key, altitude = 0, open = key }
  return cells[key]
end

local function dress(world, cell)
  if world.permissions[cell.model] then return end
  local D = data()
  local x0, z0 = cell.cx * 32, cell.cz * 32
  world.permissions[cell.model] = { plates = "", u16 = function(at)
    local i = floor(at / 2)
    return permission(D, x0 + i % 32, z0 + floor(i / 32))
  end }
  world.terrain[cell.model] = { plates = {}, height = function(_, x, z)
    return (height(D, x0 * 16 + x + 256, z0 * 16 + z + 256))
  end }
end

M.SNOW = 96               -- the pictures of Mt. Silver, outside
M.ICE = { 120, 0, 0, 20, 14 }   -- a tile of ice: the Ice Path, its square and the tile there
M.MAPLES = { 12, 4 }      -- the square with Ecruteak's trees
M.ANY = 78                -- (a map of the outdoors: which one is no matter)
-- (as the option is when the game starts: nobody is to lose the ground under their feet)
local on
function M.on()
  if on == nil then on = V.option("openLand", true) ~= false end
  return on
end

function M.renderCell(before, Maps)
  M.native, M.maps = before, Maps
  return function(world, map, x, z)
    local row = M.hidden == 0 and Maps[map]
    if row and row.matrix == 0 and type(x) == "number" and type(z) == "number" and M.on() then
      local cell = make(world, floor(x / 32), floor(z / 32), Maps)
      if cell then dress(world, cell) return cell end
    end
    local cell = before(world, map, x, z)
    if cell and row and row.matrix == 0 and M.on() then M.cover(cell) end
    return cell
  end
end

-- Trees and flowers on a bare lawn of the game's own, where nobody ever came by: the back of
-- the Safari Zone Gate's square. Solid, through what the engine has for things put down there.
function M.cover(cell)
  local D = data()
  local over = D and D.over and D.over[cell.cz * D.W + cell.cx]
  if not over or cell.freeRoamCover then return end
  cell.freeRoamCover = true
  local covered = cell.covered or {}
  for i = 0, 1023 do
    local x, z = cell.cx * 32 + i % 32, cell.cz * 32 + floor(i / 32)
    local k = look(D, x, z)
    -- (plain grass only fills a gap)
    if k ~= 0 and k ~= 2 and covered[i] == nil then covered[i] = permission(D, x, z) end
  end
  cell.covered = covered
end

-- its edges, in tiles { west, north, east, south }, for a map out there
function M.edge(map)
  local D = M.hidden == 0 and M.on() and data()
  local row = M.maps and M.maps[map]
  return D and row and row.matrix == 0 and D.edge or nil
end
function M.beyond(map, x, z)
  local D = M.on() and data()
  local row = M.maps and M.maps[map]
  return D and row and row.matrix == 0 and beyond(D, x, z) or false
end

-- The square of that land a tile of a map is on, or nil
function M.here(world, map, x, z)
  if type(x) ~= "number" or type(z) ~= "number" then return nil end
  local cell = world:renderCell(map, floor(x + 0.5), floor(z + 0.5))
  return cell and cell.open and cell or nil
end

-- Is that tile of it under snow?
function M.snow(world, map, x, z)
  local cell = M.here(world, map, x, z)
  local D = cell and data()
  x, z = floor(x + 0.5), floor(z + 0.5)
  return D and x >= 0 and z >= 0 and x < D.w and z < D.h and skin(D, x, z) == 1 or false
end

-- The grid without it, for as long as fn takes
function M.without(fn, ...)
  M.hidden = M.hidden + 1
  local r = { pcall(fn, ...) }
  M.hidden = M.hidden - 1
  if not r[1] then error(r[2], 0) end
  return unpack(r, 2)
end

-- For lib/surface_ds: height, steepness and what it is, at every sample of one square
function M.block(cell, half, n, step)
  local D = data()
  local l = { n = n, props = {}, H = {}, fall = {}, what = {} }
  local x0, z0 = cell.cx * 512 + 256, cell.cz * 512 + 256
  local from = floor((half - 256) / step)
  for j = from, n - 1 - from do
    for i = from, n - 1 - from do
      local wx, wz = x0 - half + (i + 0.5) * step, z0 - half + (j + 0.5) * step
      local y, steep = height(D, wx, wz)
      local kind, at = kindOf(D, floor(wx / 16), floor(wz / 16)), j * n + i
      local tree = kind == "T"
      l.H[at], l.fall[at] = y + (tree and M.TREE or 0), tree and 1 or steep or 0
      l.what[at] = tree and "tree01gs" or kind == "W" and "sea_on" or kind == "P" and "pond_on"
        or (steep or 0) > 0 and "wall01_d" or "grass01gs"
    end
  end
  return l
end

-- ------- the pictures ------------------------------------------------------------------------------

-- Textures that run on from tile to tile, two tiles to a repeat
local RUNS = { cliff01gs = true, grass01gs = true, tree01_un = true, sea_on = true, sea_un = true, beach01 = true, pond_on = true, road01 = true }
local SKIP = { f_kage = true, h_kage = true }

local function texture(part) return part.material and part.material.texture end

-- cut a polygon at one side of a tile
local function cut(poly, axis, at, keepAbove)
  local out, n = {}, #poly
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    local da, db = a[axis] - at, b[axis] - at
    if not keepAbove then da, db = -da, -db end
    if da >= -1e-4 then out[#out + 1] = a end
    if da > 1e-4 and db < -1e-4 or da < -1e-4 and db > 1e-4 then
      local t, v = da / (da - db), {}
      for k = 1, #a do v[k] = a[k] + (b[k] - a[k]) * t end
      out[#out + 1] = v
    end
  end
  return out
end

-- One tile of the game's: { { part, its triangles' corners, from the tile's own corner }, ... }
local function lift(parts, i, j)
  local x, z, list = i * 16 - 256, j * 16 - 256, {}
  for _, part in ipairs(parts) do
    local name = texture(part)
    if name and not SKIP[name] and not name:find("^tree01gs") and not name:find("^tree01_re") then
      local v = part.soup
      if not v then
        v = {}
        for k = 1, part.mesh:getVertexCount() do v[k] = { part.mesh:getVertex(k) } end
        part.soup = v
      end
      local own
      for k = 1, #v - 2, 3 do
        local a, b, c = v[k], v[k + 1], v[k + 2]
        if max(a[1], b[1], c[1]) > x + 0.05 and min(a[1], b[1], c[1]) < x + 15.95
          and max(a[3], b[3], c[3]) > z + 0.05 and min(a[3], b[3], c[3]) < z + 15.95 then
          local poly = cut(cut(cut(cut({ a, b, c }, 1, x, true), 1, x + 16, false), 3, z, true), 3, z + 16, false)
          for m = 2, #poly - 1 do
            own = own or { part = part, runs = RUNS[name] }
            for _, p in ipairs({ poly[1], poly[m], poly[m + 1] }) do
              local w = {}
              for q = 1, #p do w[q] = p[q] end
              w[1], w[3] = w[1] - x, w[3] - z
              own[#own + 1] = w
            end
          end
        end
      end
      if own then list[#list + 1] = own end
    end
  end
  return list
end

local function donor(scene, cx, cz, area)
  local cell = M.native(scene.world, M.ANY, cx * 32, cz * 32)
  if area then
    local other = {}
    for k, v in pairs(cell) do other[k] = v end
    other.area = area
    cell = other
  end
  return M.land0(scene, cell)
end

-- What everything is copied from. It is kept as long as the game keeps the pictures.
local function stock(scene)
  local S = scene.openStock
  local D = data()
  if S then
    local whole = true
    for key, l in pairs(S.lands) do if scene.lands[key] ~= l then whole = false break end end
    if whole then return S end
  end
  S = { lands = {}, looks = {}, materials = {}, source = {} }
  local function from(cx, cz)
    local l = donor(scene, cx, cz)
    for key, kept in pairs(scene.lands) do if kept == l then S.lands[key] = l end end
    for i, p in ipairs(l.parts) do S.source[p] = { cx, cz, i } end
    return l.parts
  end
  for i, r in ipairs(D.looks) do S.looks[i] = { from = r, list = lift(from(r[2], r[3]), r[4], r[5]) } end
  for name, r in pairs(D.plain) do S[name] = lift(from(r[1], r[2]), r[3], r[4]) S[name].base = -r[5] end
  -- snow: the same parts in the pictures of Mt. Silver's slopes, where those have them
  S.snowy = {}
  function S.cold(part)
    local own = S.snowy[part]
    if own == nil then
      own = part
      local at = S.source[part]
      if at then
        local l = donor(scene, at[1], at[2], M.SNOW)
        for key, kept in pairs(scene.lands) do if kept == l then S.lands[key] = l end end
        -- (the parts come in another order with other pictures)
        local there
        for _, p in ipairs(l.parts) do
          if p.image and texture(p) == texture(part) then
            there = there or p
            if p.mesh:getVertexCount() == part.mesh:getVertexCount() then there = p break end
          end
        end
        if there then
          own = {}
          for k, v in pairs(part) do own[k] = v end
          own.image, own.material = there.image, there.material
        end
      end
      S.snowy[part] = own
    end
    return own
  end
  local frozen = M.land0(scene, M.native(scene.world, M.ICE[1], M.ICE[2] * 32, M.ICE[3] * 32))
  for key, kept in pairs(scene.lands) do if kept == frozen then S.lands[key] = frozen end end
  S.ice = {}
  for _, piece in ipairs(lift(frozen.parts, M.ICE[4], M.ICE[5])) do
    local level = true
    for _, v in ipairs(piece) do if abs(v[2] - piece[1][2]) > 0.01 then level = false end end
    if level then S.ice[#S.ice + 1] = piece end            -- (not the rim of a hole beside it)
  end
  S.ice.size = 64
  S.maples = {}
  for _, p in ipairs(from(M.MAPLES[1], M.MAPLES[2])) do
    local n, again = (texture(p) or ""):match("^tree_en(%d)(.*)$")
    if n then
      n = tonumber(n)
      local m = S.maples[n] or {}
      S.maples[n] = m
      if again == "" then m.single = p else m.crown = p end
    end
  end
  -- the trees of the wood between the maps
  for cz = 0, D.H - 1 do
    for cx = 0, D.W - 1 do
      local cell = not S.crown and M.native(scene.world, M.ANY, cx * 32, cz * 32)
      if cell and cell.model == 208 then
        for _, p in ipairs(from(cx, cz)) do
          local n = texture(p)
          if n == "tree01gs" then S.single = p elseif n == "tree01_re" then S.crown = p elseif n == "tree01_un" then S.under = p end
        end
      end
    end
  end
  scene.openStock = S
  return S
end

local function build(scene, cell, rest)
  local D, S = data(), stock(scene)
  local lists, order = {}, {}
  local function into(part)
    local l = lists[part]
    if not l then l = {} lists[part] = l order[#order + 1] = part end
    return l
  end
  local x0, z0 = cell.cx * 32, cell.cz * 32
  -- a stretch of even ground, w tiles by h
  local function dressed(part, i, j) return skin(D, x0 + i, z0 + j) == 1 and S.cold(part) or part end
  local function sheet(tile, i, j, w, h, y)
    local size = tile.size or 32
    for _, piece in ipairs(tile) do
      local s = piece[1]
      local u, v, l = s[4] - s[1] / size, s[5] - s[3] / size, into(dressed(piece.part, i, j))
      local X, Z = i * 16 - 256, j * 16 - 256
      local function p(a, b)
        local q = {}
        for k = 1, #s do q[k] = s[k] end
        q[1], q[2], q[3], q[4], q[5] = X + a * 16, s[2] + y, Z + b * 16, u + (i + a) * 16 / size, v + (j + b) * 16 / size
        return q
      end
      local A, B, C, E = p(0, 0), p(0, h), p(w, h), p(w, 0)
      for _, q in ipairs({ A, B, C, A, C, E }) do l[#l + 1] = q end
    end
  end
  local ground = { part = S.under, { S.under.mesh:getVertex(1) } }
  ground[1][1], ground[1][2], ground[1][3], ground[1][4], ground[1][5] = 0, 0, 0, 0, 0
  local done = {}
  for j = 0, 31 do
    if rest then rest() end
    for i = 0, 31 do
      if not done[j * 32 + i] then
        local k = look(D, x0 + i, z0 + j)
        if k >= 1 and k <= 4 or k == 6 then
          local worn = skin(D, x0 + i, z0 + j) == 1
          local y = k == 1 and 0 or level(D, x0 + i, z0 + j)
          local function same(a, b)
            return a < 32 and b < 32 and not done[b * 32 + a] and look(D, x0 + a, z0 + b) == k and (skin(D, x0 + a, z0 + b) == 1) == worn and (k == 1 or level(D, x0 + a, z0 + b) == y)
          end
          local w, h = 1, 1
          while same(i + w, j) do w = w + 1 end
          local more = true
          while more do
            for a = i, i + w - 1 do if not same(a, j + h) then more = false break end end
            if more then h = h + 1 end
          end
          for b = j, j + h - 1 do for a = i, i + w - 1 do done[b * 32 + a] = true end end
          local tile = k == 1 and S.water or k == 2 and S.grass or k == 3 and S.rock or k == 6 and S.ice or { ground }
          -- (tile.base: how high the copy itself lay)
          sheet(tile, i, j, w, h, k == 1 and 0 or y * 16 - (k == 4 and 0 or tile[1][1][2]))
        elseif k >= D.BASE then
          local L = S.looks[k - D.BASE + 1]
          local r = L.from
          local low = min(level(D, x0 + i, z0 + j), level(D, x0 + i + 1, z0 + j), level(D, x0 + i, z0 + j + 1), level(D, x0 + i + 1, z0 + j + 1))
          local y = r[1] == "W" and 0 or low * 16 - r[6]
          local du, dv = (i - r[4]) % 2 * 0.5, (j - r[5]) % 2 * 0.5
          -- (a lake's bed is two tiles down. Looked at from the south, it has to run on under
          -- the northern bank)
          local function dry(a, b) return x0 + a < 0 or z0 + b < 0 or x0 + a >= D.w or kindOf(D, x0 + a, z0 + b) ~= "P" end
          if r[1] == "P" and (dry(i, j - 1) or dry(i - 1, j) or dry(i + 1, j)) then
            for _, piece in ipairs(L.list) do
              if texture(piece.part) == "pond_un" then
                local s = piece[1]
                local l = into(dressed(piece.part, i, j))
                local X, Z, b = i * 16 - 256, j * 16 - 256, s[2] + y
                local function p(u, v)
                  local q = {}
                  for c = 1, #s do q[c] = s[c] end
                  q[1], q[2], q[3] = X + u, b, Z + v
                  q[4], q[5] = s[4] + (u - s[1]) / 16, s[5] + (v - s[3]) / 16
                  return q
                end
                local A, B, C, E = p(-16, -48), p(-16, 0), p(32, 0), p(32, -48)
                for _, q in ipairs({ A, B, C, A, C, E }) do l[#l + 1] = q end
              end
            end
          end
          for _, piece in ipairs(L.list) do
            local l = into(dressed(piece.part, i, j))
            for m = 1, #piece, 3 do
              for o = 0, 2 do
                -- (the other way round, its corners go the other way round too)
                local s, q = piece[m + (r[7] == 1 and 2 - o or o)], {}
                for c = 1, #s do q[c] = s[c] end
                q[1] = (r[7] == 1 and 16 - s[1] or s[1]) + i * 16 - 256
                q[2], q[3] = s[2] + y, s[3] + j * 16 - 256
                if piece.runs then q[4], q[5] = s[4] + du, s[5] + dv end
                if r[7] == 1 and q[10] then q[10] = -q[10] end
                l[#l + 1] = q
              end
            end
          end
        elseif k == 5 then
          -- too steep for any of the game's own: a face of plain rock
          local plainest = skin(D, x0 + i, z0 + j) == 1 and S.grass or S.rock
          local s, l = plainest[1][1], into(dressed(plainest[1].part, i, j))
          local function p(a, b)
            local q = {}
            for c = 1, #s do q[c] = s[c] end
            q[1], q[2], q[3] = (i + a) * 16 - 256, level(D, x0 + i + a, z0 + j + b) * 16, (j + b) * 16 - 256
            q[4], q[5] = (i + a) / 2, (j + b) / 2
            return q
          end
          local A, B, C, E = p(0, 0), p(0, 1), p(1, 1), p(1, 0)
          for _, q in ipairs({ A, B, C, A, C, E }) do l[#l + 1] = q end
        end
      end
    end
  end
  -- the trees: rows of them, two tiles to a tree, one card to a row
  local single, crown = { S.single.mesh:getVertex(1) }, { S.crown.mesh:getVertex(1) }
  local function kinds(worn)
    local m = S.maples[worn]
    if m and m.single and m.crown then return m.single, m.crown end
    if worn == 1 then return S.cold(S.single), S.cold(S.crown) end
    return S.single, S.crown
  end
  local function card(part, like, a, b, y, z, u0, u1)
    local l = into(part)
    local function p(x, top)
      local q = {}
      for c = 1, #like do q[c] = like[c] end
      q[1], q[2], q[3] = x, y + (top and 49.34375 or 0), z + (top and -40.765625 or 0)
      q[4], q[5] = x == a and u0 or u1, top and 0 or 1
      return q
    end
    local A, B, C, E = p(a, true), p(a), p(b), p(b, true)
    for _, q in ipairs({ A, B, C, A, C, E }) do l[#l + 1] = q end
  end
  for j = 0, 30, 2 do
    local i = 0
    while i < 32 do
      if look(D, x0 + i, z0 + j) == 4 then
        local y, n, worn = level(D, x0 + i, z0 + j), 1, skin(D, x0 + i, z0 + j)
        local one, many = kinds(worn)
        while i + n * 2 < 32 and look(D, x0 + i + n * 2, z0 + j) == 4 and level(D, x0 + i + n * 2, z0 + j) == y and skin(D, x0 + i + n * 2, z0 + j) == worn do n = n + 1 end
        local a, b, z = i * 16 - 256, (i + n * 2) * 16 - 256, j * 16 - 256 + 25
        card(one, single, a - 16, a + 48, y * 16, z + 1, 0, 1)
        if n > 1 then
          local x = a + 32
          while x < b - 24 do
            local to = min(x + 64, b - 24)
            card(many, crown, x, to, y * 16, z, 0.5, 0.5 + (to - x) / 64)
            x = to
          end
          card(one, single, b - 24, b + 8, y * 16, z, 0.375, 0.875)
        end
        i = i + n * 2
      else i = i + 2 end
    end
  end
  local land = { parts = {}, props = {}, used = scene.frame, area = cell.area, stock = S }
  if cell.lift then
    local moved = {}
    for _, l in pairs(lists) do
      for _, q in ipairs(l) do if not moved[q] then moved[q] = true q[2] = q[2] - cell.lift end end
    end
  end
  for _, part in ipairs(order) do
    if rest then rest() end
    local own = {}
    for k, v in pairs(part) do own[k] = v end
    own.soup = nil
    -- (the game slides the pictures of water along, by their number in the list of the
    -- place one is at. A copy has its own number, looked up every frame: M.slide)
    if part.material then own.material = S.materials[part.material] or setmetatable({ index = -1 }, { __index = part.material }) S.materials[part.material] = own.material end
    own.mesh = love.graphics.newMesh(part.mesh:getVertexFormat(), lists[part], "triangles", "static")
    if part.image then own.mesh:setTexture(part.image) end
    own.vertices = nil
    land.parts[#land.parts + 1] = own
  end
  return land
end

-- The clip that moves the water here, and which of its tracks each picture has
function M.slide(scene, S)
  if S.slid == scene.frame then return end
  S.slid = scene.frame
  local p = scene.world.player
  local row = p and M.maps[p.map]
  local cell = row and row.matrix == 0 and scene.world:renderCell(p.map, p.x, p.z)
  local area = cell and scene.areas[cell.area]
  local id = area and area.uvAnimation
  local clip = id and scene.textures and scene.textures.clips and scene.textures.clips[id]
  for _, m in pairs(S.materials) do
    m.index = -1
    if clip then
      for i, name in pairs(clip.textureNames) do if name == m.texture or name == m.name then m.index = i end end
    end
  end
end

-- The Magnet Train's track, in any square it runs through: that square's own land, and the track
local laid = setmetatable({}, { __mode = "k" })
function M.railed(scene, cell, land)
  if not (M.hidden == 0 and M.on() and land and cell.cx and Track.at(cell.cx, cell.cz)) then return land end
  local from = donor(scene, Track.FROM[1], Track.FROM[2])
  from.used = scene.frame
  local kept = laid[land]
  if kept and kept.from == from then return kept.land end
  if scene.railStock ~= from or not M.rail then
    local list = {}
    for _, part in ipairs(from.parts) do
      if Track.PARTS[texture(part)] then
        local v = {}
        for k = 1, part.mesh:getVertexCount() do v[k] = { part.mesh:getVertex(k) } end
        list[#list + 1] = { name = texture(part), vertices = v, of = part }
      end
    end
    M.rail, scene.railStock = Track.pattern(list), from
  end
  local lists, order = {}, {}
  Track.lay(M.rail, cell.cx, cell.cz, (cell.altitude or 0) * 8, false, function(part, a, b, c)
    local l = lists[part]
    if not l then l = {} lists[part] = l order[#order + 1] = part end
    l[#l + 1], l[#l + 2], l[#l + 3] = a, b, c
  end)
  local parts = {}
  for _, p in ipairs(land.parts) do parts[#parts + 1] = p end
  for _, part in ipairs(order) do
    local own = {}
    for k, v in pairs(part) do own[k] = v end
    own.soup, own.vertices = nil, nil
    own.mesh = love.graphics.newMesh(part.mesh:getVertexFormat(), lists[part], "triangles", "static")
    if part.image then own.mesh:setTexture(part.image) end
    parts[#parts + 1] = own
  end
  local all = setmetatable({ parts = parts }, { __index = land })
  laid[land] = { from = from, land = all }
  return all
end

function M.land(before)
  M.land0 = before
  return function(scene, cell)
    return M.railed(scene, cell, M.plainLand(before, scene, cell))
  end
end

-- A strip of bare rock at the back of Lavender Town's square lies out over the next one, where
-- the game has ground over it and this mod the sea: each of its triangles out there is folded up.
M.SPILL = { cliff01gs = true }
M.OUT = 264               -- units from a square's middle: past its edge (256)
function M.trim(land)
  if land.freeRoamTrim or type(land.parts) ~= "table" then return land end
  land.freeRoamTrim = true
  for _, part in ipairs(land.parts) do
    local mesh = part.mesh
    if mesh and M.SPILL[texture(part) or ""] then
      for i = 1, mesh:getVertexCount() - 2, 3 do
        local a, b, c = { mesh:getVertex(i) }, { mesh:getVertex(i + 1) }, { mesh:getVertex(i + 2) }
        local x0, x1 = math.min(a[1], b[1], c[1]), math.max(a[1], b[1], c[1])
        local z0, z1 = math.min(a[3], b[3], c[3]), math.max(a[3], b[3], c[3])
        if x1 > M.OUT and x0 >= 255 or x0 < -M.OUT and x1 <= -255 or z1 > M.OUT and z0 >= 255 or z0 < -M.OUT and z1 <= -255 then
          mesh:setVertex(i + 1, unpack(a))
          mesh:setVertex(i + 2, unpack(a))
        end
      end
    end
  end
  return land
end

local grown = setmetatable({}, { __mode = "k" })
function M.covered(scene, cell, land)
  if not cell.freeRoamCover then return land end
  local S = stock(scene)
  for _, l in pairs(S.lands) do l.used = scene.frame end
  M.slide(scene, S)
  local kept = grown[land]
  if kept and kept.stock == S then return kept.land end
  local own = build(scene, { cx = cell.cx, cz = cell.cz, area = cell.area, lift = (cell.altitude or 0) * 8 })
  local parts = {}
  for _, p in ipairs(land.parts) do parts[#parts + 1] = p end
  for _, p in ipairs(own.parts) do parts[#parts + 1] = p end
  local all = setmetatable({ parts = parts }, { __index = land })
  grown[land] = { stock = S, land = all }
  return all
end

function M.plainLand(before, scene, cell)
    if not cell.open then
      local land = before(scene, cell)
      if land and M.on() then
        V.try("openland.trim", M.trim, land)
        land = V.try("openland.covered", M.covered, scene, cell, land) or land
      end
      return land
    end
    local key = cell.model .. "/" .. cell.area
    local kept = scene.lands[key]
    local S = stock(scene)
    for _, l in pairs(S.lands) do l.used = scene.frame end
    scene:area(cell.area)
    M.slide(scene, S)
    if kept and kept.stock == S then kept.used = scene.frame return kept end
    local ok, land = pcall(build, scene, cell)
    M.ahead = nil
    if not ok then
      V.warnOnce("openland.land", land)
      land = { parts = {}, props = {}, used = scene.frame, area = cell.area, stock = S }
    end
    scene.lands[key] = land
    return land
end

-- The squares around the player, one after the other and a little every frame, so that
-- none has to be made all at once when it comes into view
M.BUDGET = 0.002          -- seconds of a frame it may take
local clock = love.timer and love.timer.getTime or os.clock
function M.prepare(game)
  M.game = game
  local scene, world, p = game.scene, game.world, game.player
  if not (scene and world and p and M.on() and M.maps) then return end
  local row = M.maps[p.map]
  if not row or row.matrix ~= 0 then return end
  local work = M.ahead
  if work and (work.scene ~= scene or scene.openStock ~= work.stock) then work, M.ahead = nil, nil end
  if not work then
    local cx, cz, best, far = (p.x - 15.5) / 32, (p.z - 15.5) / 32, nil, nil
    for j = floor(cz + 0.5) - 1, floor(cz + 0.5) + 1 do
      for i = floor(cx + 0.5) - 1, floor(cx + 0.5) + 1 do
        local cell = world:renderCell(p.map, i * 32, j * 32)
        if cell and cell.open then
          local kept, d = scene.lands[cell.model .. "/" .. cell.area], max(abs(i - cx), abs(j - cz))
          if kept and kept.stock == scene.openStock then kept.used = scene.frame
          elseif not far or d < far then best, far = cell, d end
        end
      end
    end
    if not best then return end
    local S = stock(scene)
    for _, l in pairs(S.lands) do l.used = scene.frame end
    scene:area(best.area)
    work = { scene = scene, stock = S, cell = best }
    work.co = coroutine.create(function() return build(scene, best, function() if clock() > work.till then coroutine.yield() end end) end)
    M.ahead = work
  end
  work.till = clock() + M.BUDGET
  local ok, land = coroutine.resume(work.co)
  if coroutine.status(work.co) == "dead" then
    M.ahead = nil
    if ok and land then
      land.used = scene.frame
      scene.lands[work.cell.model .. "/" .. work.cell.area] = land
    elseif not ok then error(land, 0) end
  end
end

return M