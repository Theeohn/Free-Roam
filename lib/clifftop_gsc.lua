-- FREE ROAM / clifftop_gsc: the mountains between Johto and Kanto (1.9.9), in
-- Gold, Silver and Crystal. (HeartGold and SoulSilver: lib/clifftop_ds.)
--
-- Route 28, Route 22, Route 26 and the Indigo Plateau's Route 23 lie round a
-- square that is no map: only the Victory Road gate leads from one to another,
-- and in the air each of them ends there. This puts a map in the square, of
-- nothing but the clifftop that all four of them end in, joined to each.
--
-- It is Route 26's in everything else (its name, music and colours), its tile
-- too, so there is no picture in here. Nobody gets up there on foot.

local M = {}

M.ID = "FREE_ROAM_CLIFFTOP"
M.LIKE = "ROUTE_26"
-- where a game saved up there goes on: outside the gate. The map is this mod's,
-- and a save has to load without it
M.GROUND = { map = "ROUTE_26", x = 7, y = 6, facing = "down" }

local SIDES = { south = "ROUTE_26", west = "ROUTE_28", east = "ROUTE_22", north = "ROUTE_23" }
local BACK = { south = "north", north = "south", west = "east", east = "west" }
local COPIED = { "environment", "environmentId", "fishGroup", "generation", "group", "landmark", "music",
  "palette", "phoneService", "tileset", "tilesetId" }

-- Joins it to the four maps. False (and nothing changed) where they aren't as the
-- game has them: a mod that puts something else there comes first.
function M.add(maps, songs)
  if type(maps) ~= "table" then return false end
  if maps[M.ID] then return true end
  for side, id in pairs(SIDES) do
    local def = maps[id]
    if type(def) ~= "table" or type(def.blocks) ~= "table" or def.connections and def.connections[BACK[side]] then return false end
  end
  local south, west = maps.ROUTE_26, maps.ROUTE_28
  if south.width ~= maps.ROUTE_23.width or west.height ~= maps.ROUTE_22.height then return false end
  -- the clifftop: what Route 26 has all along its northern edge
  local top = south.blocks[1]
  for i = 2, south.width do if south.blocks[i] ~= top then return false end end
  local def = { id = M.ID, width = south.width, height = west.height, borderBlock = top, blocks = {}, warps = {}, objects = {},
    bgEvents = {}, coordEvents = {}, callbacks = {}, sceneScripts = {}, connections = {}, source = "free-roam" }
  for _, key in ipairs(COPIED) do def[key] = south[key] end
  for i = 1, def.width * def.height do def.blocks[i] = top end
  local last = 0
  for _, other in pairs(maps) do
    if type(other) == "table" and other.group == def.group and (tonumber(other.map) or 0) > last then last = other.map end
  end
  def.map = last + 1
  for side, id in pairs(SIDES) do
    def.connections[side] = { map = id, mapId = id, offset = 0 }
    maps[id].connections = maps[id].connections or {}
    maps[id].connections[BACK[side]] = { map = M.ID, mapId = M.ID, offset = 0 }
  end
  maps[M.ID] = def
  if type(songs) == "table" and songs[M.ID] == nil then songs[M.ID] = songs[M.LIKE] end
  return true
end

return M
