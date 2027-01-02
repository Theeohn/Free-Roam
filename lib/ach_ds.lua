-- FREE ROAM / ach_ds: the achievements of HeartGold and SoulSilver, and of Black and White
-- (1.9.91). Recomp Achievements 3.0.0 came to those four games.
--
-- The list, the save and the talk with Recomp Achievements are lib/achievements', as in
-- every other game. What is different is how one is earned: nothing of lib/flight runs here, so
-- this listens to the arm of the running game (A.listeners): "takeoff", "landed", "frame",
-- "savedUp" and "fly" (its own Fly has set off).
--
-- Nothing is counted while Recomp Achievements isn't there, nor afterward for what was done before.

local V = ...
local Maps = nil           -- (HeartGold: the engine's list of maps)

local D = {}
local floor, abs, min, max, sqrt = math.floor, math.abs, math.min, math.max, math.sqrt

D.VIEW = 5 * 60           -- seconds in the air, one flight
D.AROUND = 5              -- "around": seconds on its back
D.STILL = 0.75            -- Rhyhorn Racing: standing this long is a stop
D.LOOK = 0.2              -- seconds between two looks at the ground below
D.BALANCE = 3             -- wave-breakers one after the other (each is just a point to stand on)
D.WALK = 600              -- tiles one roof is looked over for

-- species, by number of the National Pokedex
local N = { CHARIZARD = 6, MACHAMP = 68, ONIX = 95, RHYHORN = 111, TAUROS = 128, LAPRAS = 131, SNORLAX = 143, STEELIX = 208,
  MILTANK = 241, LUGIA = 249, HO_OH = 250, SHARPEDO = 319, WAILORD = 321, BOUFFALANT = 626, RESHIRAM = 643, ZEKROM = 644 }

-- ------- HeartGold and SoulSilver ----------------------------------------------------------------

local function set(list)
  local out = {}
  for n in list:gmatch("%d+") do out[tonumber(n)] = true end
  return out
end

local HG = { move = { FLY = 19, SURF = 57 } }
HG.towns = { [60] = "NEWBARKTOWN", [67] = "CHERRYGROVECITY", [73] = "VIOLETCITY", [74] = "AZALEATOWN", [76] = "GOLDENRODCITY",
  [78] = "ECRUTEAKCITY", [77] = "OLIVINECITY", [330] = "OLIVINECITY", [75] = "CIANWOODCITY", [87] = "MAHOGANYTOWN", [89] = "BLACKTHORNCITY",
  [49] = "PALLETTOWN", [50] = "VIRIDIANCITY", [51] = "PEWTERCITY", [52] = "CERULEANCITY", [54] = "VERMILIONCITY", [387] = "VERMILIONCITY",
  [53] = "LAVENDERTOWN", [55] = "CELADONCITY", [59] = "SAFFRONCITY", [56] = "FUCHSIACITY", [57] = "CINNABARISLAND" }
HG.shops = set("68 79 157 165 191 192 193 194 195 196 227 292 360 370 371 372 373 374 409 426 433 474 478 500 530")
HG.caves = set("99 153 154 108 452")                            -- Union Cave, Rock Tunnel
HG.champion, HG.hall = { [305] = true }, { [306] = true }
HG.routes = function(map) return map >= 9 and map <= 29 or map >= 30 and map <= 48 or map >= 91 and map <= 95 or map == 151 or map == 152
  or map == 388 or map == 414 or map == 422 end

-- ------- Black and White -----------------------------------------------------------------------------

local BW = { move = { FLY = 19, SURF = 57 } }
BW.towns = { [389] = "NUVEMATOWN", [397] = "ACCUMULATOWN", [6] = "STRIATONCITY", [16] = "NACRENECITY", [62] = "NIMBASACITY",
  [96] = "DRIFTVEILCITY", [107] = "MISTRALTONCITY", [113] = "ICIRRUSCITY", [120] = "OPELUCIDCITY", [406] = "LACUNOSATOWN",
  [412] = "UNDELLATOWN", [0] = "BLACKORWHITE", [424] = "BLACKORWHITE" }
BW.castelia = set("28 30 31 32 33 34 35 36 37 38 39 40")
for id in pairs(BW.castelia) do BW.towns[id] = "CASTELIACITY" end
BW.shops = set("350 351")                                       -- Shopping Mall Nine
BW.caves = set("200 201 202 203 204")                           -- Twist Mountain
BW.champion, BW.hall = { [144] = true }, { [145] = true }
BW.routes = function(map) return map >= 317 and map <= 388 end
BW.bridges = { [249] = "skyarrow", [253] = "driftveil", [254] = "tubeline", [263] = "marvelous", [255] = "village" }
BW.PEAK = 1180            -- units: over this there is only the beam across the towers of Skyarrow Bridge
-- what is no building of all that can be landed on: trees, rocks, trucks, trains, ships, planes, gates, bridges
BW.things = set("12 19 21 22 23 26 27 28 37 41 42 43 50 53 54 55 61 68 91 104 105 117 118 129 131 132 134 147 161 162 168 169 170 171 172 "
  .. "173 174 175 197 205 206 207 208 209 256 258 290 291")
BW.PLANE, BW.ROYAL, BW.TOWER = 61, 205, 121
BW.searocks = set("21 54 55 258")

-- ------- the lists -------------------------------------------------------------------------------------

local function common(nTowns, nMain, region)
  return {
    { id = "get_down", title = "Get Down From There!", points = 5, description = "Land on a building's rooftop." },
    { id = "rooftop_regular", title = "Rooftop Regular", points = 10, goal = 25, unit = "ROOFS", description = "Land on 25 different roofs in one game." },
    { id = "masked_menace", title = "Masked Menace", points = 25, goal = 50, unit = "ROOFS", description = "Land on 50 different roofs in one game." },
    { id = "stay_up_there", title = "Fine, Stay Up There", points = 5, description = "Save on a roof, rock or other overworld geometry." },
    { id = "splashdown", title = "Splashdown", points = 10, description = "Land on open water from a flight and surf on your Pokémon's back." },
    { id = "nice_view", title = "Nice View Up Here", points = 15, description = "Fly for 5 minutes without landing once." },
    { id = "town_map_tourist", title = "Town Map Tourist", points = 25, goal = nTowns, unit = "TOWNS", description = "Fly to every town using the MAP flight." },
    { id = "sightseer", title = "Sightseer", points = 25, goal = nMain, unit = "TOWNS", description = region },
    { id = "they_can_fly", title = "They Can Fly Now?", points = 10, description = "Fly around with a Pokémon that can't normally learn Fly. (FLIGHT mode)" },
    { id = "they_can_swim", title = "They Can Swim Now?", points = 10, description = "Surf around using a Pokémon that can't normally learn it." },
    { id = "slow_and_steady", title = "Slow and Steady", points = 10, goal = 10, unit = "MIN", description = "Play for 10 minutes with True Pace enabled." },
    { id = "aura_farming", title = "Aura Farming", points = 10, description = "Land on top of a single rock out at sea." },
    { id = "forbidden_zone", title = "The Forbidden Zone", points = 15, description = "Fly and surf within a typically out-of-bounds area." },
  }
end
local function riding(shop, cave)
  return {
    { id = "bull_china_shop", title = "Bull in a China Shop", points = 10, description = "Ride a Tauros, Miltank or Bouffalant inside " .. shop .. "." },
    { id = "rock_and_roll", title = "Rock and Roll", points = 10, description = "Ride an Onix or Steelix through " .. cave .. "." },
    { id = "whale_watching", title = "Whale Watching", points = 10, description = "Surf on a Wailord." },
    { id = "ride_pager", title = "Ride Pager", points = 25, goal = 3, unit = "RIDES", description = "Ride a Tauros or Machamp, surf on a Lapras or Sharpedo, and fly on a Charizard." },
    { id = "big_enough", title = "Big Enough", points = 5, description = "Ride a Pokémon shorter than 3'6\"." },
    { id = "victory_lap", title = "Victory Lap", points = 25, description = "Ride your Pokémon 10 tiles from the Champion's room into the Hall of Fame." },
    { id = "rhyhorn_racing", title = "Rhyhorn Racing", points = 15, description = "Ride a Rhyhorn the full length of a route without stopping." },
    { id = "oh_no_not_again", title = "Oh No, Not Again...", points = 15, goal = 5, unit = "TIMES", description = "Ride into a Pokémon Center with a massive follower 5 times." },
  }
end

function D.definitions(fam, nTowns, nMain)
  local list, more
  if fam == "hgss" then
    list = common(nTowns, nMain, "Fly around in every town in one region.")
    more = {
      { id = "absolute_peak", title = "Absolute Peak", points = 25, description = "Land on the Goldenrod Radio Tower." },
      { id = "perfect_balance", title = "Perfect Balance", points = 10, description = "Land on 3 wave-breakers at Goldenrod's shore in a row, without touching the ground." },
      { id = "time_traveler", title = "Time Traveler?", points = 10, description = "Land on the shrine in Ilex Forest." },
      { id = "hole_in_one", title = "Hole in One", points = 10, description = "Land in the pit on Cinnabar Island." },
      { id = "a_whole_new_world", title = "A Whole New World", points = 10, description = "Fly between Johto and Kanto over the mountains that part them." },
      { id = "whos_blocking", title = "Who's Blocking Now?", points = 10, description = "Ride a Snorlax over the spot where the sleeping Snorlax blocked the way." },
      { id = "where_it_belongs", title = "Where It Belongs", points = 25, description = "Fly on Ho-Oh over Ecruteak City, or on Lugia over the Whirl Islands." },
    }
    for _, d in ipairs(riding("a Poké Mart or department store", "Rock Tunnel or Union Cave")) do more[#more + 1] = d end
  else
    list = common(nTowns, nMain, "Fly around in every town in Unova.")
    more = {
      { id = "absolute_peak", title = "Absolute Peak", points = 25, description = "Land on the beam across the towers of Skyarrow Bridge." },
      { id = "concrete_jungle", title = "Concrete Jungle", points = 15, goal = 10, unit = "TOWERS", description = "Land on 10 different towers in Castelia City." },
      { id = "bridge_inspector", title = "Bridge Inspector", points = 20, goal = 5, unit = "BRIDGES", description = "Land on Skyarrow, Driftveil, Tubeline, Marvelous and Village Bridge." },
      { id = "truth_and_ideals", title = "Truth and Ideals", points = 25, description = "Fly on Reshiram or Zekrom." },
      { id = "cleared_for_takeoff", title = "Cleared for Takeoff", points = 10, description = "Land on a plane at Mistralton's runway, then take off again." },
      { id = "bell_tolls", title = "For Whom the Bell Tolls", points = 10, description = "Land at the top of Celestial Tower." },
      { id = "stowaway", title = "Stowaway", points = 10, description = "Land on the Royal Unova while it's at the pier." },
    }
    for _, d in ipairs(riding("Shopping Mall Nine", "Twist Mountain")) do more[#more + 1] = d end
  end
  for _, d in ipairs(more) do list[#list + 1] = d end
  return list
end

-- ------- reading the running game -------------------------------------------------------------------------

local M, arm, G             -- lib/achievements, the running game's arm, and HG or BW
local five = false
local function game() local S = arm.state return S and S.game end

local function place(S)
  local p = S.game.player
  if not five then return p.map end
  local z = S.field and S.field:zone(p.map)
  return z and z.id
end
-- the grid it lies on: a roof by the edge of two maps is one roof
local function grid(S, map)
  if five then
    local z = S.field and S.field:zone(S.game.player.map)
    return "G" .. tostring(z and (z.matrix.id or z.matrix.owners and 0) or "z" .. map)
  end
  local row = Maps.all[map]
  return "G" .. tostring(row and row.matrix or map)
end
-- where the player is: x and the other one, in tiles
local function at(S)
  local b = S.fly or S.perch or S.body or S.game.player
  return b.x, five and b.y or b.z
end
local function national(mon)
  if not mon then return nil end
  local ok, n = pcall(arm.national, mon)
  return ok and tonumber(n) or nil
end
local function inches(mon)
  local ok, h = pcall(function() return V.require("size").heightIn(arm.stand and arm.stand(mon) or mon) end)
  return ok and h or nil
end
-- can't it learn that, as the game has it?
local function cant(mon, move)
  if not mon then return false end
  if arm.record then mon = arm.record(mon) end
  -- (without the moves it has: nobody is taught what they know)
  mon = setmetatable({ moves = {} }, { __index = mon })
  local ok, yes = pcall(V.require(five and "fieldmoves_bw" or "fieldmoves_ds").canLearn, game(), mon, G.move[move])
  return ok and yes == false
end
local function surfing(S)
  local p = S.game.player
  if five then return S.perch ~= nil and S.perch.kind == "sea" or p.services ~= nil and p.services.surf ~= nil and p.services.surf == p.map end
  return p.travel == "surf"
end
local function swimmer(S)
  if S.swimmer then return S.swimmer end
  local ok, mon = pcall(V.require(five and "fieldmoves_bw" or "fieldmoves_ds").user, S.game, G.move.SURF)
  return ok and mon or nil
end
local function wet(S, x, y)
  local p = S.game.player
  if five then
    local ok, yes = pcall(S.surface.wet, S.surface, p, x, y)
    return ok and yes == true
  end
  local ok, yes = pcall(function()
    local tile = S.game.world:tile(p.map, floor(x + 0.5), floor(y + 0.5))
    return tile ~= nil and S.game.world.water[tile % 256] ~= nil and S.game.world.water[tile % 256] ~= false
  end)
  return ok and yes == true
end
local function standAt(S, x, y)
  local p = S.game.player
  if five then return S.surface:standAt(p, x, y) end
  return S.surface:standAt(p.map, x, y)
end
local function on(S, x, y)
  local p = S.game.player
  local ok, it = pcall(function() if five then return S.surface:on(p, x, y) end return S.surface:on(p.map, x, y) end)
  return ok and type(it) == "table" and it or {}
end

-- ------- what the save keeps --------------------------------------------------------------------------------

local function count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

-- progress again from the save, beside what lib/achievements does itself
function D.sync(t)
  if not G then return end
  if five then
    M.setProgress("concrete_jungle", min(10, count(t.city)))
    M.setProgress("bridge_inspector", count(t.bridges))
  end
  if t.runs then M.setProgress("oh_no_not_again", min(5, t.runs)) end
end

local function roof(key)
  local t = M.store()
  if not t.roofs[key] and count(t.roofs) < M.ROOF_KEEP then
    t.roofs[key] = true
    M.keep(t)
  end
  local n = count(t.roofs)
  M.setProgress("rooftop_regular", min(n, 25))
  M.setProgress("masked_menace", min(n, 50))
end

-- A roof that is no object of its own but part of the land: named by the first of its tiles
local function piece(S, x, y, h)
  local x0, y0 = floor(x + 0.5), floor(y + 0.5)
  local seen, list, head = { [x0 .. "," .. y0] = true }, { { x0, y0, h } }, 1
  local bx, by = x0, y0
  while list[head] and head <= D.WALK do
    local q = list[head]
    head = head + 1
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local a, b = q[1] + d[1], q[2] + d[2]
      local key = a .. "," .. b
      if not seen[key] then
        seen[key] = true
        local kind, to = standAt(S, a, b)
        if kind and to and abs(to - q[3]) <= 12.8 then
          list[#list + 1] = { a, b, to }
          if b < by or b == by and a < bx then bx, by = a, b end
        end
      end
    end
  end
  return bx .. "," .. by
end

-- ------- landings ---------------------------------------------------------------------------------------------

-- a rock with nothing but water about it (or one more like it, at most)
local function alone(S, x, y)
  local dry = 0
  for r = 2, 3 do
    for i = 0, 7 do
      local a = i * math.pi / 4
      if not wet(S, x + math.cos(a) * r, y + math.sin(a) * r) then dry = dry + 1 end
    end
  end
  return dry <= 2
end

local flight, runway, hops, lap, race = nil, nil, nil, 0, nil

local function upOn(S, map, x, y, h, kind)
  local it = on(S, x, y)
  if five then
    if map == 249 and (h or 0) >= G.PEAK then M.unlock("absolute_peak") end
    if it.id == G.PLANE then runway = true end
    if it.id == G.ROYAL then M.unlock("stowaway") end
    if it.id == G.TOWER then M.unlock("bell_tolls") end
    if G.searocks[it.id or -1] and alone(S, x, y) then M.unlock("aura_farming") end
    local house = it.id ~= nil and not G.things[it.id] or it.id == nil and it.built and (G.castelia[map] or map == 255 or map == 0 or map == 424 or map == 418)
    if kind ~= "roof" or not house then return end
    M.unlock("get_down")
    local key = grid(S, map) .. ":" .. (it.id and it.id .. ":" .. it.x .. "," .. it.z or piece(S, x, y, h))
    roof(key)
    if G.castelia[map] then
      local t = M.store()
      t.city = t.city or {}
      if not t.city[key] and count(t.city) < 10 then t.city[key] = true M.keep(t) end
      M.setProgress("concrete_jungle", min(10, count(t.city)))
    end
    return
  end
  -- Perfect Balance
  if it.solid then
    hops = hops or {}
    local new = true
    for _, q in ipairs(hops) do if abs(q[1] - x) < 1 and abs(q[2] - y) < 1 then new = false end end
    if new then hops[#hops + 1] = { x, y } end
    if #hops >= D.BALANCE then M.unlock("perfect_balance") end
  else hops = nil end
  if kind == "pit" then return M.unlock("hole_in_one") end
  -- (the gates at both ends of Ilex Forest have roofs like any other)
  if map == 117 and kind == "roof" and x > 13 and x < 19 and y > 50 and y < 58 then return M.unlock("time_traveler") end
  if map == 76 and it.id == 86 then M.unlock("absolute_peak") end
  if kind == "tip" and not it.solid and alone(S, x, y) then M.unlock("aura_farming") end
  if kind ~= "roof" or it.id ~= nil and not V.require("surface_ds").ROOFS[it.id] then return end
  M.unlock("get_down")
  roof(grid(S, map) .. ":" .. (it.id and it.id .. ":" .. it.x .. "," .. it.z or piece(S, x, y, h)))
end

-- ------- beyond where anybody gets ------------------------------------------------------------------------------
--
-- Out of bounds is no place beyond the map, but one that normal play never comes to: a plateau, water behind a
-- line of rocks, the land between the towns. The flight has looked where the story, the field moves and every
-- door lead (lib/story): what none of that comes to is out of bounds.
local function beyond(S, x, y)
  local p = S.game.player
  local look = S.story or S.known
  local core = look and look.core
  if five then
    local Scenery = V.require("scenery_bw")
    if (S.fly or S.perch and S.perch.kind == "sea") and Scenery.mine(p, S.field, x, y) then
      local index = Scenery.cell(S.field, p, floor((x + 0.5) / 32), floor((y + 0.5) / 32))
      if Scenery.made(index) then return true end
    end
  end
  if not (core and core.phase >= 3 and core.seen[p.map]) then return false end
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  if not core:apart(p.map, tx, ty) then return false end
  if surfing(S) then return true end
  local how, _, kind
  if five then how, _, kind = S.landing:at(p, x, y, S.fly and S.fly.h, { surf = true })
  else how, _, kind = S.landing:at(p.map, x, y, { surf = true, bike = true }) end
  return how ~= nil and (kind == nil or kind == "top")
end
D.beyond = beyond

local function zone(what)
  local t = M.store()
  local key = what == "fly" and "oobFly" or "oobSurf"
  if not t[key] then t[key] = true M.keep(t) end
  if t.oobFly and t.oobSurf then M.unlock("forbidden_zone") end
end

-- ------- towns --------------------------------------------------------------------------------------------------

local own = nil             -- the game's own Fly, on its way
local function flownTo(map)
  local town = G.towns[map]
  if not town then return end
  local t = M.store()
  if not t.towns[town] then t.towns[town] = true M.keep(t) end
  local _, all = M.allTowns(M.family())
  local n = count(t.towns)
  M.setProgress("town_map_tourist", min(n, all))
  if n >= all then M.unlock("town_map_tourist") end
end
local function over(map)
  local town = G.towns[map]
  local t = town and M.store()
  if not t or t.sight[town] then return end
  t.sight[town] = true
  M.keep(t)
  M.checkSightseer(t)
end

-- ------- every frame ------------------------------------------------------------------------------------------------

local last = { map = nil, x = nil, y = nil, dx = 0, dy = 0 }
local since = 0
local slow = 0

local function center(map)
  if five then return V.require("places").unova(map) == "center" end
  local row = Maps and Maps.all[map]
  return V.require("places").isCenter((tostring(row and row.name):gsub("é", "e")))
end

-- a house, a gate or a cave?
local function indoor(S, map)
  if map == nil then return true end
  if five then
    local ok, z = pcall(S.field.zone, S.field, S.field:mapName(map))
    return not (ok and z) or z.indoor == true
  end
  local ok, out = pcall(V.require("story_ds").outdoor, map)
  return not ok or not out
end

local function newMap(S, map, was)
  local mon = S.ride and S.ride.mon
  local nat = national(mon)
  if own and G.towns[map] then flownTo(map) own = nil end
  -- Oh No, Not Again...: into a Pokemon Center on something massive
  if mon and center(map) and was ~= nil and not center(was) and (inches(mon) or 0) > 240 then
    local t = M.store()
    t.runs = (tonumber(t.runs) or 0) + 1
    t.ohNo = t.runs
    M.keep(t)
    M.setProgress("oh_no_not_again", min(5, t.runs))
    if t.runs >= 5 then M.unlock("oh_no_not_again") end
  end
  -- Rhyhorn Racing: in at one end of a route, out at the other
  local dir = abs(last.dx) >= abs(last.dy) and (last.dx > 0 and "E" or "W") or (last.dy > 0 and "S" or "N")
  -- (many of Unova's bend: out to another place than the one it came from will do)
  local outdoors = not indoor(S, map)
  if race and race.map == was and race.ok and race.time >= 2 and nat == N.RHYHORN
    and (race.dir == dir or outdoors and race.from and race.from ~= map) then M.unlock("rhyhorn_racing") end
  race = nil
  if nat == N.RHYHORN and G.routes(map) then race = { map = map, dir = dir, time = 0, still = 0, ok = true, from = not indoor(S, was) and was or nil } end
end

function D.frame(dt)
  local S = arm.state
  if not (S and S.game and S.game.player and S.surface) then return end
  local p = S.game.player
  local map = place(S)
  local x, y = at(S)
  if not x then return end
  if map ~= last.map then
    newMap(S, map, last.map)
    last.map, last.x, last.y = map, nil, nil
  end
  local moved = 0
  if last.x then
    local dx, dy = x - last.x, y - last.y
    moved = sqrt(dx * dx + dy * dy)
    if moved > 2 then moved = 0 elseif moved > 0.001 then last.dx, last.dy = dx, dy end
  end
  last.x, last.y = x, y

  -- Slow and Steady: ten minutes of play with TRUE PACE on (standing still for long is no play)
  slow = moved > 0.001 and 20 or max(0, slow - dt)
  if slow > 0 and V.option("truePace", false) == true then
    local t = M.store()
    t.steady = (tonumber(t.steady) or 0) + dt
    if t.steady >= 60 then
      t.steady = t.steady - 60
      M.addProgress("slow_and_steady", 1)
    end
  end

  since = since + dt
  local look = since >= D.LOOK
  if look then since = 0 end

  local f = S.fly
  if f then
    flight = flight or { time = 0, cant = cant(f.mon, "FLY"), nat = national(f.mon) }
    flight.time = flight.time + dt
    if flight.time >= D.VIEW then M.unlock("nice_view") end
    if flight.cant and flight.time >= D.AROUND then M.unlock("they_can_fly") end
    if flight.nat == N.CHARIZARD then D.pager("fly") end
    if five then
      if flight.nat == N.RESHIRAM or flight.nat == N.ZEKROM then M.unlock("truth_and_ideals") end
    elseif flight.nat == N.HO_OH and map == 78 or flight.nat == N.LUGIA and map == 95 then M.unlock("where_it_belongs") end
    over(map)
    if look and f.phase == "air" and not M.store().oobFly and beyond(S, x, y) then zone("fly") end
    if S.crossed then S.crossed = nil M.unlock("a_whole_new_world") end
    return
  end

  if surfing(S) then
    local mon = swimmer(S)
    if not S.sailed or S.sailed.mon ~= mon then S.sailed = { mon = mon, time = 0, cant = cant(mon, "SURF"), nat = national(mon) } end
    local s = S.sailed
    s.time = s.time + dt
    if s.cant and s.time >= D.AROUND then M.unlock("they_can_swim") end
    if s.nat == N.WAILORD then M.unlock("whale_watching") end
    if s.nat == N.LAPRAS or s.nat == N.SHARPEDO then D.pager("surf") end
    if look and not M.store().oobSurf and beyond(S, x, y) then zone("surf") end
  else S.sailed = nil end

  if five and S.perch and map == 249 and look and (S.perch.h or 0) >= G.PEAK then M.unlock("absolute_peak") end

  local ride = S.ride
  if not ride then lap, race = 0, nil return end
  if G.champion[map] or G.hall[map] then
    lap = lap + moved
    if G.hall[map] and lap >= 10 then M.unlock("victory_lap") end
  else lap = 0 end
  if race then
    race.time = race.time + dt
    if moved > 0.001 then race.still = 0 else race.still = race.still + dt end
    if race.still > D.STILL then race.ok = false end
  end
  if moved <= 0.001 then return end
  if ride.nat == nil then ride.nat, ride.tall = national(ride.mon) or false, inches(ride.mon) or 999 end
  local nat = ride.nat
  if nat == N.TAUROS or nat == N.MACHAMP then D.pager("ride") end
  if (nat == N.TAUROS or nat == N.MILTANK or nat == N.BOUFFALANT) and G.shops[map] then M.unlock("bull_china_shop") end
  if (nat == N.ONIX or nat == N.STEELIX) and G.caves[map] then M.unlock("rock_and_roll") end
  if ride.tall < 42 then M.unlock("big_enough") end
  if not five and nat == N.SNORLAX and map == 19 and x >= 1353.5 and x <= 1355.5 and y >= 302.5 and y <= 304.5 then M.unlock("whos_blocking") end
end

function D.pager(what)
  local RA = M.ride()
  if RA then RA.pager(what) end
end

-- ------- what the arm tells ------------------------------------------------------------------------------------------

function D.on(what, info)
  if what == "frame" then
    if M.look() then V.try("ach.frame", D.frame, tonumber(info) or 1 / 60) end
    return
  end
  if not M.connected() then return end
  local S = arm.state
  if what == "takeoff" then
    flight = nil
    if runway then runway = nil M.unlock("cleared_for_takeoff") end
  elseif what == "landed" then
    flight, runway = nil, nil
    local map = place(S)
    local x, y = at(S)
    if five and G.bridges[map] and info.how ~= "surf" and info.perch ~= "tip" then
      local t = M.store()
      t.bridges = t.bridges or {}
      if not t.bridges[G.bridges[map]] then t.bridges[G.bridges[map]] = true M.keep(t) end
      M.setProgress("bridge_inspector", count(t.bridges))
    end
    if five and map == 342 then M.unlock("bell_tolls") end
    if info.how == "surf" then M.unlock("splashdown") end
    if not info.perch then hops = nil end
    if info.perch and S.perch then upOn(S, map, x, y, five and S.perch.h or S.perch.y, S.perch.kind) end
  elseif what == "savedUp" then M.unlock("stay_up_there")
  elseif what == "fly" then
    own = true
    -- (to the town one is in already: no new map)
    if info and info.map ~= nil then flownTo(info.map) own = nil end
  end
end

function D.forget()
  flight, runway, hops, lap, race, own = nil, nil, nil, 0, nil, nil
  last.map, last.x, last.y = nil, nil, nil
  since, slow = 0, 0
end
function D._state() return { flight = flight, runway = runway, hops = hops, lap = lap, race = race, last = last } end

function D.start(ach, theArm)
  M, arm, five = ach, theArm, V.generation == 5
  G = five and BW or HG
  if not five then Maps = require("src.core.game4.Maps") end
  arm.listeners[#arm.listeners + 1] = D.on
  local events = V.mod and V.mod.events
  if events and events.on then pcall(events.on, events, "save.loaded", function() V.try("ach.loaded", function() D.forget() M.synced() end) end) end
end
D.HG, D.BW = HG, BW

return D
