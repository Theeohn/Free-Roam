-- FREE ROAM / openland_gen1: the land between the routes of Red, Blue and Yellow, all of Kanto on
-- one piece of ground, and the sea round it.
--
-- It is the Kanto this mod made for FireRed and LeafGreen, town by town at the size these games
-- have it. All of it is maps like any other, joined to the game's own along their edges, with the
-- wild Pokemon and the music of the route they lie by: so walking, surfing and battles work there
-- as anywhere.
--
--   lib/kanto_gen1   which piece lies where, which map joins which
--
-- It is drawn with the overworld's own small tiles, so colors, water, flowers and grass are the
-- game's. Two by two the pieces make blocks, put after the 128 the overworld's block set has.
--
-- The Safari Zone north of Fuchsia City is the game's own: its four areas, block for block, read
-- from the player's game, set out as the game's map of it has them, with walkways between their
-- openings. Those maps are of the Safari Zone's own set of blocks (FOREST). No balls, no step
-- count: that is behind the gate, as ever.
--
-- These games go by one small tile of a step for what it is. The top of a mountain is a wall to
-- them: here it can be walked on, so for such a step they are told another tile (Map.cellTile).
--
-- The game joins a map to one other on each side. Here there can be several along one edge: it is
-- the one the player stands before that counts.

local V = ...
local M = {}

M.PREFIX = "FR_OPEN_"
M.SET = "OVERWORLD"
M.SAFARI_SET = "FOREST"          -- the set the game's Safari Zone is made of
M.OWN = 128                    -- blocks the game itself has in it
M.NUMBER = 400                 -- (past the game's own 248 maps, and no town to FLY to)

local floor = math.floor
local data
local function load_()
  if data == nil then
    local ok, it = pcall(function()
      local file = V.require("kanto_gen1")
      file.grid = love.data.decompress("string", "zlib", love.data.decode("string", "base64", file.grid))
      assert(#file.grid == file.W * file.H, "the land is not whole")
      return file
    end)
    if not ok then V.warnOnce("openland_gen1.data", it) end
    data = ok and it or false
  end
  return data or nil
end

function M.is(name) return type(name) == "string" and name:sub(1, #M.PREFIX) == M.PREFIX end
local function numbered(name) return tonumber(tostring(name):match("^" .. M.PREFIX .. "(%d+)") or nil) end
-- FR_OPEN_12, and what kind of country it is: WoobleSpawns goes by the name of a place for what
-- lives there (FR_OPEN_12_MT_MOON, FR_OPEN_40_FOREST)
local function called(D, n) return M.PREFIX .. n .. (D.maps[n][6] ~= "" and "_" .. D.maps[n][6] or "") end
local function named(D, key)
  local n = tonumber(key:match("^O(%d+)$") or nil)
  return n and called(D, n) or key
end
-- the route or town whose land it is, or nil
function M.owner(name)
  if not M.on or not M.is(name) then return nil end
  local r = load_() and data.maps[numbered(name) or 0]
  return r and r[5] or nil
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

-- the nearest of the game's maps that `has` something, in blocks
local function nearest(D, r, has)
  local ax, ay, best, far = r[1] + r[3] / 2, r[2] + r[4] / 2, nil, math.huge
  for id, q in pairs(D.places) do
    local dx, dy = math.max(q[1] - ax, 0, ax - q[1] - q[3]), math.max(q[2] - ay, 0, ay - q[2] - q[4])
    local d = dx * dx + dy * dy
    if (d < far or d == far and id < best) and has(id) then best, far = id, d end
  end
  return best
end

-- Puts it all into the running game's tables. True if it is there (again).
local WHOLE = { PALLET_TOWN = { 10, 9 }, ROUTE_17 = { 10, 72 }, CELADON_CITY = { 25, 18 } }
function M.add(game)
  local all = game and (game.data or game)
  local maps, set = all and all.maps, all and all.tilesets and all.tilesets[M.SET]
  if type(maps) ~= "table" or not (set and set.blocks) then return false end
  local D = load_()
  if not D then return false end
  if maps[called(D, 1)] and set.freeRoamGround then return true end
  for id, size in pairs(WHOLE) do
    local def = maps[id]
    if not def or def.width ~= size[1] or def.height ~= size[2] then return false end   -- another world
  end
  for id in pairs(D.places) do if not maps[id] then return false end end
  local S = D.safari
  for _, a in ipairs(S.areas) do
    local def = maps[a[1]]
    if not (def and def.blocks and def.tileset == M.SAFARI_SET) then return false end
  end
  -- the block of the Safari Zone's set that stands at (bx, by) of all of it
  local function safari(bx, by)
    for _, a in ipairs(S.areas) do
      local def = maps[a[1]]
      local x, y = bx - a[2], by - a[3]
      if x >= 0 and y >= 0 and x < def.width and y < def.height then return def.blocks[y * def.width + x + 1] end
    end
    for _, w in ipairs(S.ways) do
      if bx >= w[1] and by >= w[2] and bx < w[1] + w[3] and by < w[2] + w[4] then return S.ground end
    end
    return S.tree
  end
  -- the blocks
  local ground, known, P = {}, {}, D.pieces
  local function block(a, b, c, d)
    local key = a + b * 256 + c * 65536 + d * 16777216
    local id = known[key]
    if not id then
      local A, B, C, E = P[a], P[b], P[c], P[d]
      id = #set.blocks
      set.blocks[id + 1] = { A[1], A[2], B[1], B[2], A[3], A[4], B[3], B[4], C[1], C[2], E[1], E[2], C[3], C[4], E[3], E[4] }
      if A[5] or B[5] or C[5] or E[5] then ground[id] = { [0] = A[5], B[5], C[5], E[5] } end
      known[key] = id
    end
    return id
  end
  local field, enc = all.field or {}, all.encounters or {}
  local palettes = field.palettes or {}
  local function alive(kind) return function(id) local e = enc[id] and enc[id][kind] return e ~= nil and (tonumber(e.rate) or 0) > 0 and next(e.slots or {}) ~= nil end end
  local rods = type(field.superRod) == "table" and field.superRod or {}
  local songs = all.audio and all.audio.mapSongs
  local spots = field.townMap and field.townMap.locations
  local grid, W = D.grid, D.W
  for n, r in ipairs(D.maps) do
    local own, id, list = maps[r[5]], called(D, n), {}
    local own_set = r[8] == true and maps[r[7]] or nil      -- a piece of the Safari Zone
    for by = r[2], r[2] + r[4] - 1 do
      for bx = r[1], r[1] + r[3] - 1 do
        if own_set then
          list[#list + 1] = safari(bx, by)
        else
        local i = by * 2 * W + bx * 2 + 1
        local a, b = grid:byte(i, i + 1)
        local c, d = grid:byte(i + W, i + W + 1)
        list[#list + 1] = block(a, b, c, d)
        end
      end
    end
    -- the signs of the area stand where they stood, and say what they said
    local signs, label = {}, own.label
    if own_set then
      for _, a in ipairs(S.areas) do
        local area = maps[a[1]]
        if a[1] == r[7] then
          for _, sign in ipairs(area.signs or {}) do
            local x, y = (a[2] - r[1]) * 2 + sign.x, (a[3] - r[2]) * 2 + sign.y
            if x >= 0 and y >= 0 and x < r[3] * 2 and y < r[4] * 2 then
              local o = copy(sign)
              o.x, o.y = x, y
              signs[#signs + 1] = o
            end
          end
          if #signs > 0 then label = area.label end
        end
      end
    end
    maps[id] = { id = id, label = label, index = M.NUMBER + n, width = r[3], height = r[4], blocks = list, borderBlock = list[1],
      tileset = own_set and M.SAFARI_SET or M.SET, outdoor = true,
      palette = own_set and palettes[r[7]] or palettes.default or "ROUTE",
      warps = {}, signs = signs, objects = {}, connections = {}, source = "free-roam" }
    local grass, water = nearest(D, r, alive("grass")), nearest(D, r, alive("water"))
    if r[7] ~= "" and alive("grass")(r[7]) then grass = r[7] end       -- (the Safari Zone's area, as it lives behind the gate)
    enc[id] = { source = "free-roam", grass = grass and copy(enc[grass].grass) or nil, water = water and copy(enc[water].water) or nil }
    local rod = nearest(D, r, function(k) return rods[k] ~= nil end)
    if rod then rods[id] = rods[rod] end
    if type(songs) == "table" and songs[id] == nil then songs[id] = songs[r[5]] end
    if type(spots) == "table" and spots[id] == nil then spots[id] = spots[r[5]] end
  end
  set.freeRoamGround = ground
  M.joints = {}
  for key, list in pairs(D.joints) do
    local sides = {}
    for _, c in ipairs(list) do
      sides[c[1]] = sides[c[1]] or {}
      table.insert(sides[c[1]], { map = named(D, c[2]), offset = c[3] })
    end
    M.joints[named(D, key)] = sides
  end
  M.edge = { 0, 0, D.W, D.H }
  M.on = true
  return true
end

-- where a map lies on all of it, in blocks, or nil
function M.place(name)
  local D = M.on and load_()
  return D and (D.maps[numbered(name) or 0] or D.places[name]) or nil
end

-- Where a step of a map lies on all of it, and the edges of that: { west, north, east, south }
function M.at(name, x, y)
  local r = M.place(name)
  if r then return r[1] * 2 + x, r[2] * 2 + y, M.edge end
end

-- ------- in the running game

local function strip(maps, c, dir, at)
  local dest = maps[c.map]
  if not dest then return false end
  local from = (c.offset or 0) * 2
  return at >= from and at < from + ((dir == "north" or dir == "south") and dest.width or dest.height) * 2
end

-- owNow(): the overworld, or nil
function M.wire(Overworld, Map, gameOf, owNow)
  if Overworld.freeRoamOpenLand or type(Map.connection) ~= "function" then return end
  Overworld.freeRoamOpenLand = true
  local function told(def, ts, x, y)
    local ground = ts and ts.freeRoamGround
    if not (ground and M.is(def.id)) then return nil end
    local bx, by = floor(x / 2), floor(y / 2)
    if bx < 0 or by < 0 or bx >= def.width or by >= def.height then return nil end
    local four = ground[def.blocks[by * def.width + bx + 1]]
    return four and four[y % 2 * 2 + x % 2] or nil
  end
  local innerTile, innerDef = Map.cellTile, Map.defCellTile
  Map.cellTile = function(self, x, y) return told(self.def, self.tileset, x, y) or innerTile(self, x, y) end
  Map.defCellTile = function(def, ts, x, y) return def and told(def, ts, x, y) or innerDef(def, ts, x, y) end

  local innerConn = Map.connection
  Map.connection = function(self, dir, ...)
    local own = innerConn(self, dir, ...)
    local ow = M.on and owNow()
    local sides = ow and self == ow.map and M.joints[self.id]
    if not (sides and sides[dir] and ow.player) then return own end
    local at = (dir == "north" or dir == "south") and ow.player.cellX or ow.player.cellY
    local maps = gameOf().data.maps
    if own and strip(maps, own, dir, at) then return own end
    for _, c in ipairs(sides[dir]) do
      if strip(maps, c, dir, at) then return c end
    end
    return own
  end
  -- what is seen past the map's edges
  local innerNear = Overworld.computeNeighbors
  if type(innerNear) == "function" then
    Overworld.computeNeighbors = function(maps, root, hops, w, h, ...)
      local out = innerNear(maps, root, hops, w, h, ...)
      local at = M.on and M.place(root)
      if not (at and maps[root]) then return out end
      local there = { [root] = true }
      for _, n in ipairs(out) do there[n.id] = true end
      local D, rx, ry = load_(), (w or 224) + 32, (h or 200) + 32
      local function look(id, r)
        if there[id] or not maps[id] then return end
        local x, y = (r[1] - at[1]) * 32, (r[2] - at[2]) * 32
        if x < at[3] * 32 + rx and y < at[4] * 32 + ry and x + r[3] * 32 > -rx and y + r[4] * 32 > -ry then out[#out + 1] = { id = id, ox = x, oy = y } end
      end
      for n, r in ipairs(D.maps) do look(called(D, n), r) end
      for id, r in pairs(D.places) do look(id, r) end
      return out
    end
  end
  if type(Overworld.setMap) == "function" then
    local inner = Overworld.setMap
    Overworld.setMap = function(self, id, ...)
      V.try("openland_gen1.add", M.add, gameOf())
      return inner(self, id, ...)
    end
  end
  if type(Overworld.drawWorld) == "function" then
    local inner = Overworld.drawWorld
    Overworld.drawWorld = function(self, ...)
      local a, b = inner(self, ...)
      if M.on and self.map and self.camera then
        V.try("openland_gen1.fog", function()
          local x, y, edge = M.at(self.map.id, 0, 0)
          if not x then return end
          local w, h = gameOf().renderer:worldViewSize()
          V.require("border").flat(edge, x + self.camera.x / 16, y + self.camera.y / 16, w, h, not self:bakedWorldColors())
        end)
      end
      return a, b
    end
  end
end

return M
