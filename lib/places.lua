-- FREE ROAM / places: what kind of place a map is, for RIDE (1.3.0).
--
--   "outdoor"   towns, routes, the sea, and the few islands a game files as
--               indoors (Birth Island, Navel Rock, Faraway Island)
--   "cave"      caves, forests and the like: the wilderness
--   "friendly"  a building where Pokemon are welcome: you may ride in, out
--               and around (never fly) -- Pokemon Centers, Poke Marts and
--               department stores, gatehouses, Day Cares, Moomoo Farm's barn,
--               Olivine Lighthouse, the Power Plant, the Pokemon Leagues,
--               Gyms and the Fighting Dojo, battle facilities and link
--               rooms, Fan Clubs, the Safari Zone's houses, contest halls,
--               labs, Pokemon schools, Pokemon Tower and the volunteer
--               house, the Underground Paths, villains' hideouts, Johto's
--               towers and the Ruins of Alph, Mt. Pyre, Secret Bases, the
--               Pokemon Mansion, the Dragon Shrine, the Trainer House
--   "building"  any other building (homes, shops, ships, stations, ...):
--               going in gets you off, and Ride isn't offered inside
--
-- The game's own tag decides outdoors / cave / building (Gen 1: the map's
-- tileset; Gen 2: its environment; Gen 3: its map type: each arm's
-- mapClass); a building's name decides whether it's friendly. Names are
-- compared as lib/achievements' norm reads them (upper case, letters and
-- digits), so a mod's new map named like these counts too.

local V = ...

local P = {}

local function norm(id)
  if V.ach and V.ach.norm then return V.ach.norm(id) end
  local s = tostring(id or ""):upper():gsub("^MAP_", "")
  return (s:gsub("[^%w]", ""))
end
P.norm = norm

-- ------- the game's own tags ---------------------------------------------------

-- Gen 1 tilesets
P.GEN1_OUTDOOR = { OVERWORLD = true, PLATEAU = true, FOREST = true }
P.GEN1_CAVE = { CAVERN = true }
-- Gen 2 environments
P.GEN2_OUTDOOR = { TOWN = true, ROUTE = true }
P.GEN2_CAVE = { CAVE = true }
-- (DUNGEON: Johto's towers, the Ruins of Alph, the Lighthouse, Team Rocket's
-- base, Goldenrod's underground -- all friendly; GATE: gatehouses)
P.GEN2_FRIENDLY = { DUNGEON = true, GATE = true }
-- Gen 3 map types: 1 town, 2 city, 3 route, 4 underground, 5 underwater,
-- 6 ocean route, 7 unknown, 8 indoor, 9 secret base
P.GEN3_OUTDOOR = { [1] = true, [2] = true, [3] = true, [5] = true, [6] = true }
P.GEN3_CAVE = { [4] = true }
P.GEN3_FRIENDLY = { [9] = true }

-- filed as indoors, but out under the sky
P.OUTDOOR_NAMES = { "BIRTHISLANDEXTERIOR", "NAVELROCKEXTERIOR", "FARAWAYISLANDENTRANCE",
  "FARAWAYISLANDINTERIOR" }

-- ------- friendly buildings, by name ------------------------------------------------

-- (any of these in the name: friendly, unless an exception below says not)
P.FRIENDLY = {
  -- Pokemon Centers, Marts, department stores
  "POKECENTER", "POKEMONCENTER", "POKECOMCENTER", "MART", "DEPTSTORE", "DEPARTMENTSTORE",
  -- gatehouses (and FireRed / LeafGreen's "entrances"), Day Cares, the barn
  "GATE", "ENTRANCE", "ROUTE2EASTBUILDING", "DAYCARE", "ROUTE39BARN",
  -- the Lighthouse, the Power Plant
  "LIGHTHOUSE", "POWERPLANT",
  -- the Pokemon Leagues
  "INDIGOPLATEAU", "POKEMONLEAGUE", "HALLOFFAME", "CHAMPIONSROOM", "LANCESROOM", "LORELEISROOM",
  "BRUNOSROOM", "AGATHASROOM", "WILLSROOM", "KOGASROOM", "KARENSROOM", "SIDNEYSROOM", "PHOEBESROOM",
  "GLACIASROOM", "DRAKESROOM", "EVERGRANDECITYHALL",
  -- Gyms, the Fighting Dojo
  "GYM", "DOJO",
  -- battle facilities and link rooms
  "BATTLETOWER", "BATTLEFRONTIER", "BATTLETENT", "BATTLEPYRAMID", "TRAINERTOWER", "TRAINERHILL",
  "TRADECENTER", "COLOSSEUM", "UNIONROOM", "RECORDCORNER", "TIMECAPSULE", "MOBILEBATTLEROOM",
  "MOBILETRADEROOM",
  -- places for Pokemon
  "FANCLUB", "SAFARIZONE", "CONTESTHALL", "CONTESTLOBBY", "OAKSLAB", "ELMSLAB", "BIRCHSLAB",
  "CINNABARLAB", "POKEMONLAB", "SCHOOL", "POKEMONACADEMY", "POKEMONTOWER", "VOLUNTEERPOKEMONHOUSE",
  "MRFUJISHOUSE",
  -- tunnels and hideouts
  "UNDERGROUNDPATH", "GOLDENRODUNDERGROUND", "PORTPASSAGE", "ROCKETHIDEOUT", "TEAMROCKETBASE",
  "AQUAHIDEOUT", "MAGMAHIDEOUT", "ROCKETWAREHOUSE",
  -- towers and ruins
  "SPROUTTOWER", "TINTOWER", "BURNEDTOWER", "RUINSOFALPH", "MTPYRE",
  -- Secret Bases
  "SECRETBASE",
  -- (asked, 1.3.0) the Pokemon Mansion, Dragon's Den's shrine, Viridian's
  -- Trainer House
  "POKEMONMANSION", "DRAGONSHRINE", "TRAINERHOUSE",
}
-- (never friendly, whatever else the name says)
P.NOT_FRIENDLY = {
  -- ships and stations
  "SSANNE", "FASTSHIP", "SSTIDAL", "HARBOR", "DOCK", "TRAINSTATION", "CABLECARSTATION",
  -- homes that only share a word
  "WARDENS", "SCOTTSHOUSE", "BATTLEFRONTIERLOUNGE", "FARMHOUSE", "SPEECHHOUSE",
  -- (asked, 1.3.0) not friendly: the Trick House (its entrance included)
  "TRICKHOUSE",
}

local function any(k, list)
  for _, w in ipairs(list) do
    if k:find(w, 1, true) then return true end
  end
  return false
end

-- (1.9.91) Black and White: the same buildings, by the number of their zone. "center", "mart" or
-- "friendly", or nil. The gates; the Gyms (Striaton's restaurant and Nacrene's museum are theirs)
-- and the League; Battle Subway, the Musical Theater, the two courts and stadiums; schools, labs,
-- the Day Care and the Fan Club; the Poke Transfer Lab; Liberty Garden's lighthouse; N's Castle
local UNOVA = {}
local function unova(what, list) for n in list:gmatch("%d+") do UNOVA[tonumber(n)] = what end end
unova("center", "1 8 20 41 65 99 109 115 122 146 398 407 413 425")
unova("mart", "350 351")
unova("friendly", "27 51 90 91 92 131 132 133 159 251 252 318 320 347 349 366 369 372 375 379 380 384 "
  .. "7 17 18 19 29 63 97 108 114 121 140 141 142 143 144 145 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 "
  .. "15 322 14 332 396 239 323 119 381 229 236 237 264 265 266 267 268 269 270 271 272 273 274 275 276 277 278")
function P.unova(zone) return UNOVA[zone] end

local friendlyCache = {}
-- is a building, by its name, one where Pokemon are welcome?
function P.friendlyName(key)
  local k = norm(key)
  local hit = friendlyCache[k]
  if hit ~= nil then return hit end
  hit = not any(k, P.NOT_FRIENDLY) and any(k, P.FRIENDLY)
  friendlyCache[k] = hit
  return hit
end

-- the kind of place: generation, map id, and the arm's raw tag (Gen 1
-- tileset, Gen 2 environment, Gen 3 map type); with no tag, outdoors
local kindCache = {}
function P.kind(gen, key, tag)
  if key == nil then return "outdoor" end
  local ck = tostring(gen) .. "|" .. tostring(key) .. "|" .. tostring(tag)
  local hit = kindCache[ck]
  if hit then return hit end
  local k = norm(key)
  local kind
  if any(k, P.OUTDOOR_NAMES) then
    kind = "outdoor"
  elseif gen == 1 then
    if tag == nil or P.GEN1_OUTDOOR[tag] then kind = "outdoor"
    elseif P.GEN1_CAVE[tag] then kind = "cave" end
  elseif gen == 2 then
    if tag == nil or P.GEN2_OUTDOOR[tag] then kind = "outdoor"
    elseif P.GEN2_CAVE[tag] then kind = "cave"
    elseif P.GEN2_FRIENDLY[tag] and not any(k, P.NOT_FRIENDLY) then kind = "friendly" end
  else
    local t = tonumber(tag)
    if t == nil or P.GEN3_OUTDOOR[t] then kind = "outdoor"
    elseif P.GEN3_CAVE[t] then kind = "cave"
    elseif P.GEN3_FRIENDLY[t] then kind = "friendly" end
  end
  if kind == nil then kind = P.friendlyName(key) and "friendly" or "building" end
  kindCache[ck] = kind
  return kind
end

-- the place the player is in now (asked every frame: the last map's answer
-- kept, so a frame builds no string)
local last = { key = nil, tag = nil, kind = "outdoor" }
function P.here()
  local A = V.flightArm
  if not (A and A.mapKey) then return "outdoor", nil end
  local okK, key = pcall(A.mapKey)
  if not okK then return "outdoor", nil end
  local tag = nil
  if A.mapClass then
    local okT, t = pcall(A.mapClass)
    if okT then tag = t end
  end
  if key ~= last.key or tag ~= last.tag then
    last.key, last.tag, last.kind = key, tag, P.kind(V.generation or 1, key, tag)
  end
  return last.kind, key
end

-- may the player ride here (outdoors, a cave, a friendly building)?
function P.rideable(kind) return kind ~= "building" end

-- shops for Bull in a China Shop; Pokemon Centers
function P.isMart(key)
  local k = norm(key)
  return (k:find("MART", 1, true) ~= nil and not k:find("SMART", 1, true))
    or k:find("DEPTSTORE", 1, true) ~= nil or k:find("DEPARTMENTSTORE", 1, true) ~= nil
end
function P.isCenter(key)
  local k = norm(key)
  return k:find("POKECENTER", 1, true) ~= nil or k:find("POKEMONCENTER", 1, true) ~= nil
end

function P._reset()
  friendlyCache, kindCache = {}, {}
  last.key, last.tag, last.kind = nil, nil, "outdoor"
end

return P
