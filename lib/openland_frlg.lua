-- FREE ROAM / openland_frlg: the land between the routes of FireRed and LeafGreen, and the sea
-- with the Sevii Islands in it, at their true size, south of Cinnabar Island.
--
-- All of it is maps like any other, given to the engine before the game starts: joined to the
-- game's own along their edges, made of the game's own blocks, with the wild Pokemon, the music
-- and the weather of the route they lie by. So walking, surfing, battles, and other mods that
-- change a route's Pokemon, work there as anywhere.
--
--   lib/kanto_sevii   which block lies where, which map joins which
--
-- The Safari Zone is there as open land as well: its four areas, as the player's own game has
-- them, without the game that is played in them. That one is behind its gate as ever, with its
-- own maps, steps and balls (and no FLIGHT while it lasts: Arm.safari).
--
-- West of it all lie the mountains before Johto. They go on past the edge, and nobody gets over.

local V = ...
local M = {}

M.PREFIX = "FR_OPEN_"
M.LIKE = "FR_ROUTE_1"          -- the map whose set of blocks it is made of
M.SEA, M.ROCK = 473, 113       -- past the outer edge: the deep sea, the mountains, or woods
M.TREES = { 28, 29, 20, 21 }
M.SAFARI = "SAFARI_ZONE_"
M.GROUP = 200              -- no map group of the game's

local data
local function load_()
  if data == nil then
    local ok, it = pcall(function()
      local file = V.require("kanto_sevii")
      file.grid = love.data.decompress("string", "zlib", love.data.decode("string", "base64", file.grid))
      assert(#file.grid == file.W * file.H, "the land is not whole")
      return file
    end)
    if not ok then V.warnOnce("openland_frlg.data", it) end
    data = ok and it or false
  end
  return data or nil
end

function M.is(name) return type(name) == "string" and name:sub(1, #M.PREFIX) == M.PREFIX end
local function real(name) return name:find(M.PREFIX .. M.SAFARI, 1, true) == 1 and "FR_" .. name:sub(#M.PREFIX + 1) or nil end
-- FR_OPEN_12, and what kind of country it is: WoobleSpawns goes by the name of a place for
-- what lives there (FR_OPEN_12_MT_MOON, FR_OPEN_40_WOODS)
local function numbered(name) return tonumber(tostring(name):match("^" .. M.PREFIX .. "(%d+)") or nil) end
local function called(D, n) return M.PREFIX .. n .. (D.maps[n][6] ~= "" and "_" .. D.maps[n][6] or "") end
local function named(D, key)
  local n = tonumber(key:match("^O(%d+)$") or nil)
  return n and called(D, n) or key
end
-- the route or town whose land it is, or nil
function M.owner(name)
  if not M.is(name) then return nil end
  local D = load_()
  local r = D and D.maps[numbered(name) or 0]
  return r and r[5] or "FR_FUCHSIA_CITY"
end

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end
-- (what the engine shows of its own tables beside the Pokemon is not to be handed back)
local function plain(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do if k ~= "native" then o[k] = plain(v) end end
  return o
end

-- a map's joints: the game's own first, as they are, then those to the new land
local function joints(D, key, own)
  local list = {}
  for _, c in ipairs(own or {}) do list[#list + 1] = copy(c) end
  for dir, c in pairs(own or {}) do
    if type(dir) == "string" and type(c) == "table" then
      list[#list + 1] = { dir = dir, map = c.map or c.mapId, offset = tonumber(c.offset) or 0 }
    end
  end
  for _, c in ipairs(D.joints[key] or {}) do list[#list + 1] = { dir = c[1], map = named(D, c[2]), offset = c[3] } end
  return list
end

local function border(kind)
  if kind == 1 then return { M.ROCK }, 1, 1 end
  if kind < 2 then return { M.SEA }, 1, 1 end
  local dy, dx, T = math.floor((kind - 2) / 2), (kind - 2) % 2, M.TREES
  local function at(y, x) return T[((y + dy) % 2) * 2 + (x + dx) % 2 + 1] end
  return { at(0, 0), at(0, 1), at(1, 0), at(1, 1) }, 2, 2
end

-- While the mods are read: every map of it, and the joints of the game's own maps.
function M.register(content)
  local maps, wild = content.maps, content.encounters
  local like = maps:get(M.LIKE)
  if not (like and like.pair) then return false end
  local D = load_()
  if not D then return false end
  local function pokemon(id, from, number)
    local own = wild:get(from)
    if not own then return end
    own = plain(own)
    -- (a number of its own, or WoobleSpawns takes it for the same place)
    own.id, own.mapGroup, own.mapNum = nil, M.GROUP, number
    local ok, why = wild:register(id, own)
    if ok == nil then V.warnOnce("openland_frlg.wild " .. from, why) end
  end
  local common = { mapType = 3, showMapName = 0, allowRunning = 1,
    allowEscaping = 0, bikingAllowed = 1, battleType = 0, cave = 0, floorNum = 0 }
  for n, r in ipairs(D.maps) do
    local from = maps:get(r[5]) or like
    local blocks, x0, y0, w, h = {}, r[1], r[2], r[3], r[4]
    for y = y0, y0 + h - 1 do
      for x = x0, x0 + w - 1 do blocks[#blocks + 1] = D.words[D.grid:byte(y * D.W + x + 1)] or M.SEA end
    end
    local id, def = called(D, n), copy(common)
    def.id, def.name, def.width, def.height, def.blocks = id, id, w, h, blocks
    local look = r[8] and maps:get(r[8]) or like      -- (Mt. Ember's own slopes)
    def.pair, def.tileset = look.pair, look.tileset
    def.border, def.borderWidth, def.borderHeight = border(r[7] or 0)
    def.connections, def.objects, def.warps = joints(D, "O" .. n), {}, {}
    def.music, def.weather, def.regionMapSectionId = from.music, from.weather, from.regionMapSectionId
    local ok, why = maps:register(id, def)
    if ok == nil then error(tostring(why), 0) end
    pokemon(id, r[5], n)
  end
  local zones = 0
  for key in pairs(D.joints) do
    local zone = real(key)
    local was = not key:match("^O%d+$") and maps:get(zone or key)
    if was and zone then
      -- (its blocks are the real one's: M.layouts)
      local def = copy(common)
      local crop = D.crops and D.crops[key]
      def.id, def.name, def.width, def.height = key, key, crop and crop[3] or was.width, crop and crop[4] or was.height
      def.pair, def.tileset, def.music, def.weather, def.regionMapSectionId = was.pair, was.tileset, was.music, was.weather, was.regionMapSectionId
      def.connections, def.objects, def.warps = joints(D, key), {}, {}
      local ok, why = maps:register(key, def)
      if ok == nil then error(tostring(why), 0) end
      zones = zones + 1
      pokemon(key, zone, #D.maps + zones)
    elseif was then
      maps:patch(key, { connections = joints(D, key, was.connections) })
    end
  end
  M.on = true
  return true
end

-- Where a tile of a map lies on all of it, and the edges of that: { west, north, east, south }
function M.at(name, x, y)
  local D = M.on and load_()
  if not D then return nil end
  local r = D.maps[numbered(name) or 0] or D.places[name]
  if r then return r[1] + x, r[2] + y, D.edge end
end

-- a Safari area without the trees round its outside (D.crops)
local function cropped(whole, id)
  local D = load_()
  local c = whole and whole.cells and D and D.crops and D.crops[id]
  if not c then return whole end
  local cells = {}
  for y = c[2], c[2] + c[4] - 1 do
    for x = c[1], c[1] + c[3] - 1 do cells[#cells + 1] = whole.cells[y * whole.width + x + 1] end
  end
  return require("src.core.game3.layout_native").fromDecoded({ width = c[3], height = c[4], cells = cells,
    borderWidth = whole.borderWidth, borderHeight = whole.borderHeight, borderMids = whole.borderMids }, id, whole.pair)
end

-- In the running game: the open Safari areas lie on the real ones' blocks, and with several
-- maps along one edge it is the one the player stands before that counts.
function M.wire(Map, Connections)
  if not M.on then return end
  if Map and type(Map.ensureMidLayout) == "function" and not Map.freeRoamOpenLand then
    local inner = Map.ensureMidLayout
    Map.ensureMidLayout = function(game, id, def, ...)
      local zone = type(id) == "string" and real(id)
      if not zone then return inner(game, id, def, ...) end
      local maps = game and game.data and game.data.maps
      def = def or maps and maps[id]
      if not def then return nil end
      if not def.midLayout and maps and maps[zone] then def.midLayout = cropped(inner(game, zone, maps[zone], ...), id) end
      return def.midLayout
    end
    Map.freeRoamOpenLand = true
  end
  if Connections and type(Connections.incoming) == "function" and not Connections.freeRoamOpenLand then
    local inner = Connections.incoming
    Connections.incoming = function(def, dir, x, y, destOf, ...)
      local compass = Connections.cardinal(dir)
      local at = (compass == "north" or compass == "south") and x or y
      for _, c in ipairs(Connections.each(def)) do
        if c.dir == compass then
          local dest = destOf(c.map)
          if dest then
            local w, h = Connections.sizeOf(dest)
            local span = (compass == "north" or compass == "south") and w or h
            if at >= c.offset and at < c.offset + span then return c, dest end
          end
        end
      end
      return inner(def, dir, x, y, destOf, ...)
    end
    Connections.freeRoamOpenLand = true
  end
end

-- what the Story-progress block sees of the world: without the new land
function M.without(Connections)
  return setmetatable({ each = function(def)
    local list = {}
    for _, c in ipairs(Connections.each(def)) do if not M.is(c.map) then list[#list + 1] = c end end
    return list
  end }, { __index = Connections })
end

return M
