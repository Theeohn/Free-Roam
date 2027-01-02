-- FREE ROAM / openland_gsc: the land between the routes of Gold, Silver and Crystal, Johto and
-- Kanto on one piece of ground, and the sea round it.
--
-- It is the Johto this mod made for HeartGold and SoulSilver and the Kanto it made for FireRed
-- and LeafGreen, town by town at the size these games have them. All of it is maps like any
-- other, joined to the game's own along their edges, with the wild Pokemon, the music and the
-- colours of the route they lie by: so walking, surfing and battles work there as anywhere.
--
--   lib/johto_kanto_gsc   which piece lies where, which map joins which
--
-- A piece is one step of ground, 16 by 16: four of the small tiles the game's own blocks are
-- made of, and what the game has such a piece do. Two by two they make the blocks of a block set
-- of this mod's own (FREE_ROAM_LAND). Its picture is put together from the player's own game
-- while it runs, the Johto set's tiles first, in their own places, so water and flowers move.
--
-- The game joins a map to one other on each side. Here there can be several along one edge: it is
-- the one the player stands before that counts.

local V = ...
local M = {}

M.PREFIX = "FR_OPEN_"
M.SET = "FREE_ROAM_LAND"
M.FROM = { "TILESET_JOHTO", "TILESET_KANTO", "TILESET_JOHTO_MODERN" }   -- (Goldenrod City's, for the track)
M.NUMBER = 100                 -- no map of the game's has a number so high in its group
M.WATER_PALETTE = 4            -- (the one that is never changed: water stays blue in the snow)
-- where the land is snow about half of what lives there is this, at that route's own levels
M.ICE = { [2] = { MORN = "SWINUB", DAY = "SWINUB", NITE = "SWINUB" }, [4] = { MORN = "DELIBIRD", DAY = "DELIBIRD", NITE = "SNEASEL" },
  [5] = { MORN = "JYNX", DAY = "JYNX", NITE = "JYNX" }, [7] = { MORN = "PILOSWINE", DAY = "PILOSWINE", NITE = "PILOSWINE" } }
-- the Safari Zone's, as Kanto had them before the Warden went away
M.SAFARI = {
  { { "NIDORAN_M", 22 }, { "EXEGGCUTE", 24 }, { "NIDORAN_F", 22 }, { "RHYHORN", 25 }, { "NIDORINO", 30 }, { "TAUROS", 28 }, { "CHANSEY", 26 } },
  { { "NIDORAN_F", 24 }, { "DODUO", 26 }, { "PARAS", 22 }, { "EXEGGCUTE", 27 }, { "NIDORINA", 31 }, { "PINSIR", 28 }, { "KANGASKHAN", 28 } },
  { { "VENONAT", 22 }, { "EXEGGCUTE", 25 }, { "NIDORAN_M", 24 }, { "PARASECT", 31 }, { "RHYHORN", 27 }, { "SCYTHER", 28 }, { "TAUROS", 30 } },
}
M.SAFARI_WATER = { { "PSYDUCK", 22 }, { "SLOWPOKE", 22 }, { "GOLDEEN", 25 } }
M.SAFARI_RATE, M.SAFARI_WATER_RATE = 25, 15

local data
local function load_()
  if data == nil then
    local ok, it = pcall(function()
      local file = V.require("johto_kanto_gsc")
      file.grid = love.data.decompress("string", "zlib", love.data.decode("string", "base64", file.grid))
      assert(#file.grid == file.W * file.H, "the land is not whole")
      return file
    end)
    if not ok then V.warnOnce("openland_gsc.data", it) end
    data = ok and it or false
  end
  return data or nil
end

function M.is(name) return type(name) == "string" and name:sub(1, #M.PREFIX) == M.PREFIX end
local function numbered(name) return tonumber(tostring(name):match("^" .. M.PREFIX .. "(%d+)") or nil) end
-- FR_OPEN_12, and what kind of country it is: WoobleSpawns goes by the name of a place for
-- what lives there (FR_OPEN_12_MT_MOON, FR_OPEN_40_FOREST)
local function called(D, n) return M.PREFIX .. n .. (D.maps[n][8] ~= "" and "_" .. D.maps[n][8] or "") end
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

-- ------- the block set

local TileAttrs
local function crystal(set) return type(set.tileAttrs) == "table" end

-- Every small tile the land is made of gets a number in the new set: a tile of the Johto set as
-- it is keeps its own, one of Kanto's or one in another colour comes after the 256.
local function build(sets, D)
  local from = { sets[M.FROM[1]], sets[M.FROM[2]], sets[M.FROM[3]] }
  if not (from[1] and from[2] and from[3] and from[1].blocks and from[2].blocks and from[3].blocks and from[1].collision) then return nil end
  TileAttrs = TileAttrs or select(2, pcall(require, "src.world.gen2.TileAttrs"))
  local set = {}
  for k, v in pairs(from[1]) do set[k] = v end
  set.id, set.source = M.SET, "free-roam"
  set.blocks, set.collision, set.tilePalettes = { from[1].blocks[1] }, { { 7, 7, 7, 7 } }, {}
  for i, p in ipairs(from[1].tilePalettes or {}) do set.tilePalettes[i] = p end
  if crystal(from[1]) then
    set.tileAttrs = {}
    for k, v in pairs(from[1].tileAttrs) do set.tileAttrs[k] = v end
  end
  local extra, known = {}, {}
  local function tile(ref, palette)
    local turn = math.floor(ref / 65536)
    ref = ref % 65536
    local s = math.floor(ref / 4096) + 1
    local block = from[s].blocks[math.floor(ref % 4096 / 16) + 1]
    local raw = block and block[ref % 16 + 1] or 0
    local attr = crystal(from[s]) and TileAttrs.forTile(from[s], raw) or nil
    local own = attr and attr.palette or from[s].tilePalettes and from[s].tilePalettes[raw + 1] or 1
    local pal = palette > 0 and own ~= M.WATER_PALETTE and palette or own
    if s == 1 and pal == own then return raw end
    local key = (turn * 4 + s) * 65536 + raw * 16 + pal
    if not known[key] then
      local n = 256 + #extra
      extra[#extra + 1] = { set = s, turn = turn, sheet = attr and TileAttrs.sheetTileId(raw, attr) or raw }
      known[key] = n
      for i = #set.tilePalettes + 1, n do set.tilePalettes[i] = 1 end
      set.tilePalettes[n + 1] = pal
      if attr then
        set.tileAttrs[n + 1] = { palette = pal, vramBank = 1, priority = attr.priority, xFlip = attr.xFlip, yFlip = attr.yFlip }
      end
    end
    return known[key]
  end
  M.cells = {}
  for i, p in ipairs(D.pieces) do
    M.cells[i] = { p[1], tile(p[3], p[2]), tile(p[4], p[2]), tile(p[5], p[2]), tile(p[6], p[2]) }
  end
  set.imageHeight = 128 + math.ceil(#extra / 16) * 8
  M.extra, M.set = extra, set
  return set
end

-- a block of four pieces: its number in the set
local blocks = {}
local function block(a, b, c, d)
  local key = a + b * 256 + c * 65536 + d * 16777216
  local id = blocks[key]
  if not id then
    local P, set = M.cells, M.set
    local A, B, C, E = P[a], P[b], P[c], P[d]
    id = #set.blocks
    set.blocks[id + 1] = { A[2], A[3], B[2], B[3], A[4], A[5], B[4], B[5], C[2], C[3], E[2], E[3], C[4], C[5], E[4], E[5] }
    set.collision[id + 1] = { A[1], B[1], C[1], E[1] }
    blocks[key] = id
  end
  return id
end

-- A tile turned, for where the track runs north (1, 2: on its one or its other side) and where
-- two such lengths meet (3 to 5): which of the tile's own points shows at x, y
M.TURNS = {
  function(x, y) return y, x end,
  function(x, y) return y, 7 - x end,
  function(x, y) if x < y then return x, y end return y, x end,
  function(x, y) if x < y then return y, x end return x, y end,
  function(x, y) if x + y < 7 then return x, y end return y, 7 - x end,
}

-- its picture, out of the player's own game
local function picture(world)
  if M.sheet then return M.sheet end
  local Assets = require("src.render.Assets")
  local from = {}
  for i = 1, #M.FROM do from[i] = Assets.image(world.tilesets[M.FROM[i]].image) end
  local G = love.graphics
  local canvas = G.newCanvas(128, M.set.imageHeight, { dpiscale = 1 })
  G.push("all")
  G.reset()
  G.setCanvas(canvas)
  G.clear(0, 0, 0, 0)
  G.setBlendMode("replace", "premultiplied")
  G.draw(from[1], 0, 0)
  for i, e in ipairs(M.extra) do
    local img = from[e.set]
    local sx, sy = e.sheet % 16 * 8, math.floor(e.sheet / 16) * 8
    local dx, dy = (i - 1) % 16 * 8, 128 + math.floor((i - 1) / 16) * 8
    local turned = M.TURNS[e.turn]
    local q = G.newQuad(sx, sy, 8, 8, img:getDimensions())
    if turned then
      for y = 0, 7 do
        for x = 0, 7 do
          local u, v = turned(x, y)
          q:setViewport(sx + u, sy + v, 1, 1)
          G.draw(img, q, dx + x, dy + y)
        end
      end
    else
      G.draw(img, q, dx, dy)
    end
  end
  G.pop()
  canvas:setFilter("nearest", "nearest")
  M.sheet = canvas
  return canvas
end

-- ------- the maps

local COPIED = { "environment", "environmentId", "fishGroup", "generation", "group", "landmark", "music",
  "palette", "phoneService" }

local function wild(enc, known, id, r, n)
  if type(enc) ~= "table" then return end
  local function row(kind, from)
    local own = enc[kind] and enc[kind][from]
    if type(own) ~= "table" then return nil end
    own = copy(own)
    own.map = id
    return own
  end
  local grass, water = row("grass", r[6]), row("water", r[7])
  if r[8] == "ICE_PATH" and grass and grass.slots then
    for time, list in pairs(grass.slots) do
      for i, who in pairs(M.ICE) do
        local name = who[time] or who.DAY
        if list[i] and known(name) then list[i].species = name end
      end
    end
  elseif r[8] == "SAFARI_ZONE" and grass and grass.slots then
    local turn = 0
    for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
      local list = grass.slots[time]
      for i, one in ipairs(M.SAFARI[(n + turn) % #M.SAFARI + 1]) do
        if list and list[i] and known(one[1]) then list[i].species, list[i].level = one[1], one[2] end
      end
      turn = turn + 1
      if grass.rates and grass.rates[time] then grass.rates[time] = M.SAFARI_RATE end
    end
    if water and water.slots then
      for i, one in ipairs(M.SAFARI_WATER) do
        if water.slots[i] and known(one[1]) then water.slots[i].species, water.slots[i].level = one[1], one[2] end
      end
      water.rate = M.SAFARI_WATER_RATE
    end
  end
  if enc.grass and grass then enc.grass[id] = grass end
  if enc.water and water then enc.water[id] = water end
  if enc.trees and enc.trees[r[5]] then enc.trees[id] = enc.trees[r[5]] end
end

-- ------- the Ruins of Alph's two gatehouses
--
-- The Ruins and the routes beside them each draw their own face of the same two gatehouses. On
-- one piece of ground that is each gatehouse twice, so the Ruins' copies are taken away and the
-- route's one building is gone into from either side: by its door from the Ruins, by its mat
-- from Route 36; by the Ruins' mat or by Route 32's for the other. Inside is as the game has it.
-- Nothing is changed unless every block and door is where this expects it.
local FLOOR, TREES, MAT = 0x01, 0x05, 0x0e
M.GATES = {
  blocks = {                                  -- the Ruins', 10 wide: { across, down, as it is, as it becomes }
    { 3, 0, 0x0c, FLOOR }, { 4, 0, 0x0d, FLOOR }, { 3, 1, 0x08, FLOOR }, { 4, 1, 0x09, FLOOR },   -- the north one
    { 3, 2, 0x16, FLOOR }, { 4, 2, 0x1e, FLOOR },
    { 7, 9, 0x08, TREES }, { 8, 9, 0x09, TREES }, { 7, 10, 0x10, FLOOR }, { 8, 10, 0x11, FLOOR },  -- the east one
    { 6, 10, MAT, FLOOR }, { 9, 10, 0x0b, MAT },
  },
  moved = { { 9, 7, 5, 7, 0 }, { 10, 13, 20, 19, 20 }, { 11, 13, 21, 19, 21 } },  -- { door, from x, y, to x, y }
  -- (Route 36's own door on its south face, which led nowhere)
  door = { x = 47, y = 17, destMap = "ROUTE_36_RUINS_OF_ALPH_GATE", destWarp = 3 },
}
function M.gates(maps)
  local ruins, north = maps.RUINS_OF_ALPH_OUTSIDE, maps.ROUTE_36
  if not (ruins and north and ruins.width == 10 and ruins.blocks and ruins.warps and north.warps and maps[M.GATES.door.destMap]) then return false end
  for _, b in ipairs(M.GATES.blocks) do
    if ruins.blocks[b[2] * 10 + b[1] + 1] ~= b[3] then return false end
  end
  for _, d in ipairs(M.GATES.moved) do
    local warp = ruins.warps[d[1]]
    if not (warp and warp.x == d[2] and warp.y == d[3]) then return false end
  end
  for _, warp in ipairs(north.warps) do
    if warp.x == M.GATES.door.x and warp.y == M.GATES.door.y then return false end
  end
  for _, b in ipairs(M.GATES.blocks) do ruins.blocks[b[2] * 10 + b[1] + 1] = b[4] end
  for _, d in ipairs(M.GATES.moved) do
    local warp = ruins.warps[d[1]]
    warp.x, warp.y = d[4], d[5]
  end
  north.warps[#north.warps + 1] = copy(M.GATES.door)
  return true
end

-- Puts it all into the running game's tables. True if it is there (again).
local WHOLE = { NEW_BARK_TOWN = { 10, 9 }, ROUTE_26 = { 10, 54 }, VIRIDIAN_CITY = { 20, 18 } }
function M.add(game)
  local all = game and (game.data or game)
  local maps, sets = all and all.gen2Maps, all and all.gen2Tilesets
  if type(maps) ~= "table" or type(sets) ~= "table" then return false end
  local D = load_()
  if not D then return false end
  if maps[called(D, 1)] and sets[M.SET] then return true end
  for id, size in pairs(WHOLE) do
    local def = maps[id]
    if not def or def.width ~= size[1] or def.height ~= size[2] then return false end   -- another world
  end
  for key in pairs(D.joints) do
    if not key:match("^O%d+$") and key ~= "FREE_ROAM_CLIFFTOP" and not maps[key] then return false end
  end
  if not M.set and not build(sets, D) then return false end
  local species = all.pokemon or {}
  local function known(name) return species[name] ~= nil end
  local grid, W = D.grid, D.W
  local like = maps.ROUTE_29
  for n, r in ipairs(D.maps) do
    local own = maps[r[5]] or like
    local id, list = called(D, n), {}
    for by = r[2], r[2] + r[4] - 1 do
      for bx = r[1], r[1] + r[3] - 1 do
        local i = by * 2 * W + bx * 2 + 1
        local a, b = grid:byte(i, i + 1)
        local c, d = grid:byte(i + W, i + W + 1)
        list[#list + 1] = block(a, b, c, d)
      end
    end
    local def = { id = id, width = r[3], height = r[4], blocks = list, borderBlock = list[1], tileset = M.SET, tilesetId = own.tilesetId,
      warps = {}, objects = {}, bgEvents = {}, coordEvents = {}, callbacks = {}, sceneScripts = {}, connections = {}, scripts = {}, events = {},
      map = M.NUMBER + n, source = "free-roam" }
    for _, key in ipairs(COPIED) do def[key] = own[key] end
    def.environment, def.environmentId, def.palette = like.environment, like.environmentId, like.palette
    maps[id] = def
    wild(all.gen2Encounters, known, id, r, n)
    local songs = all.audio and all.audio.mapSongs
    if type(songs) == "table" and songs[id] == nil then songs[id] = songs[r[5]] end
  end
  sets[M.SET] = M.set
  if not M.gates(maps) then V.warnOnce("openland_gsc.gates", "the Ruins of Alph's gatehouses are not as expected: left as they are") end
  -- the joints, by the side they are on
  M.joints = {}
  for key, list in pairs(D.joints) do
    local sides = {}
    for _, c in ipairs(list) do
      local to = named(D, c[2])
      sides[c[1]] = sides[c[1]] or {}
      table.insert(sides[c[1]], { map = to, mapId = to, offset = c[3] })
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

-- ------- Goldenrod City's own rails
--
-- The track of this land goes on from them. They are ground too, for whoever comes down on them
-- or along the track; from the street they stay as shut as the game has them. The street crosses
-- them once: somebody on the track walks on over it, and is off the track where they leave it.

M.RAIL = { map = "GOLDENROD_CITY", track = 0x7e, crossing = 0x7f }

-- "track", "crossing", or nil
function M.rail(map, cx, cy)
  if not (M.on and map and map.id == M.RAIL.map and map:inBounds(cx, cy)) then return nil end
  local id = map:blockId(math.floor(cx / 2), math.floor(cy / 2))
  return id == M.RAIL.track and "track" or id == M.RAIL.crossing and "crossing" or nil
end
local function aboard(w)
  if M.railsOpen or V.flight and V.flight.airborne() then return true end
  local p, map = w and w.player, w and w.map
  if not (p and map) then return false end
  if map.id ~= M.RAIL.map then M.walked = M.is(map.id) return M.walked end
  local at = M.rail(map, p.cellX, p.cellY)
  if at ~= "crossing" then M.walked = at == "track" end
  return M.walked or false
end

-- ------- under the ground
--
-- Where the track goes under a route, whoever walks or rides up to the rock is on its other side
-- a moment later: the screen goes dark and comes back. Nothing of it for a flight, over it or
-- landing beside it: then it takes a step towards the rock.

M.DOOR = 0xf5                                -- (MapSetupScript_Door: out of sight, the other place, back)
local ends
local function endsOf(D)
  if ends then return ends end
  ends = {}
  for n, t in ipairs(D.tunnels or {}) do
    local dx, dy = t[3] > t[1] and 1 or t[3] < t[1] and -1 or 0, t[4] > t[2] and 1 or t[4] < t[2] and -1 or 0
    local pair = math.ceil(n / 2)            -- (two rows of the track go through each)
    ends[t[2] * D.W + t[1]] = { x = t[3], y = t[4], dx = dx, dy = dy, mouth = pair * 2 }
    ends[t[4] * D.W + t[3]] = { x = t[1], y = t[2], dx = -dx, dy = -dy, mouth = pair * 2 + 1 }
  end
  return ends
end
-- the map of this land at a step of all of it
local function mapAt(D, X, Y)
  for n, r in ipairs(D.maps) do
    if X >= r[1] * 2 and Y >= r[2] * 2 and X < (r[1] + r[3]) * 2 and Y < (r[2] + r[4]) * 2 then
      return called(D, n), X - r[1] * 2, Y - r[2] * 2
    end
  end
end

-- Each step on foot: w (the World), the way it goes ({ x, y } or nil), go(dir, map): has the
-- story opened that? through(load): the game's own way in the dark. True when it goes under.
function M.under(w, heading, go, through)
  local D = M.on and w.map and M.is(w.map.id) and load_()
  local p = w.player
  if not (D and p) then M.stoodAt, M.cameBy = nil, nil return false end
  local X, Y = M.at(w.map.id, p.cellX, p.cellY)
  local key = Y * D.W + X
  local e, before = endsOf(D)[key], M.stoodAt
  M.stoodAt = key
  if not e then M.cameBy = nil return false end
  local stepped = before ~= nil and before ~= key and M.cameBy ~= e.mouth
  local pushed = heading ~= nil and heading[1] * e.dx + heading[2] * e.dy > 0.5
  if not (pushed or stepped) then M.cameBy = e.mouth return false end
  if p.moving then M.stoodAt = before return false end
  local id, x, y = mapAt(D, e.x, e.y)
  local dir = e.dx > 0 and "right" or e.dx < 0 and "left" or e.dy > 0 and "down" or "up"
  if not (id and w.maps[id]) then return false end
  if go(dir, id) == false then M.cameBy = e.mouth return false end
  local other = endsOf(D)[e.y * D.W + e.x]
  M.cameBy, M.stoodAt = other and other.mouth, e.y * D.W + e.x
  through(id, x, y, dir)
  return true
end

-- ------- in the running game

local function strip(maps, c, dir, at)
  local dest = maps[c.mapId or c.map]
  if not dest then return false end
  local from = (c.offset or 0) * 2
  return at >= from and at < from + ((dir == "north" or dir == "south") and dest.width or dest.height) * 2
end

-- worldNow(): the game's World, or nil
function M.wire(World, Map, worldNow)
  if World.freeRoamOpenLand or type(Map.connection) ~= "function" then return end
  World.freeRoamOpenLand = true
  local spot                                                    -- (the step that is asked about, if not the player's)
  local innerConn = Map.connection
  Map.connection = function(self, dir, ...)
    local own = innerConn(self, dir, ...)
    local w = M.on and worldNow()
    local sides = w and self == w.map and M.joints[self.id]
    if not (sides and sides[dir] and w.player) then return own end
    local at = (dir == "north" or dir == "south") and (spot and spot[1] or w.player.cellX) or (spot and spot[2] or w.player.cellY)
    if own and strip(w.maps, own, dir, at) then return own end
    for _, c in ipairs(sides[dir]) do
      if strip(w.maps, c, dir, at) then return c end
    end
    return nil
  end
  local innerCell = Map.cellCollision
  Map.cellCollision = function(self, cx, cy, ...)
    if self.id == M.RAIL.map then
      local open = aboard(worldNow())                            -- (asked for at every step there: it is how one's leaving is noticed)
      if open and M.rail(self, cx, cy) == "track" then return 0 end   -- COLL_FLOOR
    end
    return innerCell(self, cx, cy, ...)
  end
  if type(World.cellCollisionAcross) == "function" then
    local inner = World.cellCollisionAcross
    World.cellCollisionAcross = function(self, map, x, y, ...)
      local before = spot
      spot = { x, y }
      local ok, r = pcall(inner, self, map, x, y, ...)
      spot = before
      if not ok then error(r, 0) end
      return r
    end
  end
  -- under the ground it gets dark, not white
  if type(World.updateMapSetup) == "function" then
    local inner = World.updateMapSetup
    World.updateMapSetup = function(self, ...)
      local dark = self.mapSetup and self.mapSetup.freeRoamDark
      local r = inner(self, ...)
      if dark and self.fade == "white" then self.fade, self.fadeWhiten = "black", nil end
      return r
    end
  end
  -- what is seen past the map's edges
  if type(World.computeNeighbors) == "function" then
    local inner = World.computeNeighbors
    World.computeNeighbors = function(maps, root, hops, w, h, ...)
      local out = inner(maps, root, hops, w, h, ...)
      local at = M.on and M.place(root)
      if not (at and maps[root]) then return out end
      local there = { [root] = true }
      for _, n in ipairs(out) do there[n.id] = true end
      local D, far = load_(), 96
      local right, down = at[3] * 32 + (w or 0) + far, at[4] * 32 + (h or 0) + far
      local left, up = -(w or 0) - far, -(h or 0) - far
      local function look(id, r)
        if there[id] or not maps[id] then return end
        local x, y = (r[1] - at[1]) * 32, (r[2] - at[2]) * 32
        if x < right and y < down and x + r[3] * 32 > left and y + r[4] * 32 > up then out[#out + 1] = { id = id, ox = x, oy = y } end
      end
      for n, r in ipairs(D.maps) do look(called(D, n), r) end
      for id, r in pairs(D.places) do look(id, r) end
      return out
    end
  end
  if type(World.connectionIds) == "function" then
    local inner = World.connectionIds
    World.connectionIds = function(self, def, ...)
      local ids = inner(self, def, ...)
      local sides = M.on and def and M.joints[def.id]
      if sides then
        local there = {}
        for _, id in ipairs(ids) do there[id] = true end
        for _, list in pairs(sides) do
          for _, c in ipairs(list) do
            if not there[c.map] and self.maps[c.map] then there[c.map] = true ids[#ids + 1] = c.map end
          end
        end
      end
      return ids
    end
  end
  if type(World.atlasFor) == "function" then
    local inner = World.atlasFor
    World.atlasFor = function(self, def, ...)
      if M.on and def and def.tileset == M.SET and self.tilesets[M.SET] then
        local ok, img = pcall(picture, self)
        if ok then return img, self.tilesets[M.SET] end
        V.warnOnce("openland_gsc.picture", img)
      end
      return inner(self, def, ...)
    end
  end
  -- the same picture with its lightest color left out: the grass drawn over whoever stands in it
  if type(World.grassAtlasFor) == "function" then
    local inner = World.grassAtlasFor
    World.grassAtlasFor = function(self, def, ...)
      if not (M.on and def and def.tileset == M.SET and self.tilesets[M.SET]) then return inner(self, def, ...) end
      if M.blades == nil then
        local ok, img = pcall(function()
          local pixels = picture(self):newImageData()
          pixels:mapPixel(function(_, _, r, g, b, a) return r, g, b, r > 0.83 and 0 or a end)
          local made = love.graphics.newImage(pixels)
          made:setFilter("nearest", "nearest")
          return made
        end)
        if not ok then V.warnOnce("openland_gsc.grass", img) end
        M.blades = ok and img or false
      end
      return M.blades or nil, self.tilesets[M.SET]
    end
  end
  -- Crystal looks a tile up once more for that, by a number of 128: those after the 256 are not in there
  local okG, Grid = pcall(require, "src.world.gen2.MapAttrGrid")
  if okG and type(Grid) == "table" and type(Grid.normalizeTile) == "function" then
    local inner = Grid.normalizeTile
    Grid.normalizeTile = function(raw, set, ...)
      local attr = set and set == M.set and raw and raw >= 256 and set.tileAttrs and set.tileAttrs[raw + 1]
      if attr then return raw, attr end
      return inner(raw, set, ...)
    end
  end
  -- a bank of fog where all that ends
  if type(World.drawWorldBody) == "function" then
    local inner = World.drawWorldBody
    World.drawWorldBody = function(self, scale, ...)
      local a, b = inner(self, scale, ...)
      if M.on and self.map and self.camera then
        V.try("openland_gsc.fog", function()
          local x, y, edge = M.at(self.map.id, 0, 0)
          if not x then return end
          love.graphics.push()
          love.graphics.scale(scale, scale)
          V.require("border").flat(edge, x + self.camera.x / 16, y + self.camera.y / 16, self.viewW or 160, self.viewH or 144)
          love.graphics.pop()
        end)
      end
      return a, b
    end
  end
end

return M
