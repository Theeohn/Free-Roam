-- Free Roam's achievements (lib/achievements, 1.2.0): every one of the 16,
-- driven through the module's own entry points (the flight's events, its
-- airborne tick, the overworld frame, map.entered and save.writing) on a
-- stand-in arm, with a recording Recomp Achievements handle. The list itself
-- is checked against Recomp Achievements' own registry when its folder is
-- given. (The real maps: tests/flight_gen1.lua, roofs_gen2.lua and
-- flight_gen3.lua land on each game's Absolute Peak through the real arms.)
--   luajit achievements.lua <mod dir> [<recomp_achievements dir>]
local dir = assert(arg[1])
package.path = "./?.lua;./?/init.lua;" .. dir .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local check = H.check

local opts = { truePace = false }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 1)

-- ---- a stand-in flight and arm ------------------------------------------------
local S = { phase = "idle", perch = nil, surf = {}, x = nil, z = nil, mon = nil }
local perches = {}          -- ["x,y"] = "roof" | "rock" | "top"
local Fl = {
  state = S,
  airborne = function() return S.phase ~= "idle" end,
  aloft = function() return S.phase ~= "idle" or S.perch ~= nil end,
  perchKind = function(cx, cy) return perches[cx .. "," .. cy] end,
}
V.flight = Fl
local W = {                -- the world the arm reads
  key = "ROUTE_1", cell = { 3, 3 }, center = { 56, 56 }, departing = false, surfing = false,
  surfMon = nil, water = {}, rocks = {}, learn = {}, reach = nil,
}
local A = {
  mapKey = function() return W.key end,
  cell = function() return W.cell[1], W.cell[2] end,
  center = function() return W.center[1], W.center[2] end,
  flyDeparting = function() return W.departing end,
  surfRiding = function() return W.surfing end,
  surfMon = function() return W.surfMon end,
  isWater = function(cx, cy) return W.water[cx .. "," .. cy] == true end,
  rockKind = function(cx, cy)
    local r = W.rocks[cx .. "," .. cy]
    if not r then return nil end
    return r[1], r[2], r[3], r[4]
  end,
  reach = function() return W.reach end,
  learns = function(species, move) return W.learn[tostring(species) .. ":" .. move] end,
}
V.flightArm = A

local Ach = V.require("achievements")
V.ach = Ach
local h
local function fresh(fam)
  h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  Ach.familyOverride = fam
  S.phase, S.perch, S.x, S.z, S.mon, S.surf = "idle", nil, nil, nil, nil, {}
  perches = {}
  W.key, W.departing, W.surfing, W.surfMon = "ROUTE_1", false, false, nil
  W.water, W.rocks, W.learn, W.reach = {}, {}, {}, nil
  Ach.frameDt = 1 / 60
end
local function takeoff(mon)
  S.mon = mon
  S.phase = "air"
  Ach.on("flight_takeoff", { species = mon and mon.species })
end
local function land(payload)
  S.phase = "idle"
  if payload.perch then S.perch = { kind = payload.perch } end
  Ach.on("flight_landed", payload)
end
local function air(n) for _ = 1, n do Ach.airTick() end end
local function frames(n, input) for _ = 1, n do Ach.frame(input) end end

-- ---- names ----------------------------------------------------------------------
check(Ach.norm("SAFFRON_CITY") == "SAFFRONCITY" and Ach.norm("GoldenrodCity") == "GOLDENRODCITY"
  and Ach.norm("MAP_RUSTBORO_CITY") == "RUSTBOROCITY" and Ach.norm("FR_PALLET_TOWN") == "PALLETTOWN"
  and Ach.norm("LG_ONE_ISLAND") == "ONEISLAND" and Ach.norm("ROUTE_1") == "ROUTE1"
  and Ach.norm("MAP_INDIGO_PLATEAU_EXTERIOR") == "INDIGOPLATEAUEXTERIOR",
  "map names read the same on every generation")
check(Ach.isSafari("MAP_SAFARI_ZONE_NORTH") and Ach.isSafari("SafariZone_Southwest") and Ach.isSafari("SAFARI_ZONE_EAST"),
  "the Safari Zone's areas")
check(not Ach.isSafari("SafariZone_RestHouse") and not Ach.isSafari("FuchsiaCity_SafariZone_Entrance")
  and not Ach.isSafari("SAFARI_ZONE_GATE") and not Ach.isSafari("Route121_SafariZoneEntrance"),
  "never its rest houses, gates or entrances")

-- ---- the list, per game ------------------------------------------------------------
local IDS = { "absolute_peak", "get_down", "rooftop_regular", "masked_menace", "stay_up_there", "splashdown",
  "nice_view", "tourist_trap", "town_map_tourist", "sightseer", "they_can_fly", "they_can_swim",
  "slow_and_steady", "perfect_balance", "aura_farming", "forbidden_zone" }
local VERSIONS = { red = "gen1", blue = "gen1", yellow = "gen1", gold = "gen2", silver = "gen2", crystal = "gen2",
  ruby = "rse", sapphire = "rse", emerald = "rse", firered = "frlg", leafgreen = "frlg" }
local Registry, util
if arg[2] then
  local okU, U = pcall(dofile, arg[2] .. "/core/util.lua")
  local okR, R = pcall(dofile, arg[2] .. "/core/registry.lua")
  if okU and okR then util, Registry = U, R else print("  (Recomp Achievements' registry not loaded)", U, R) end
end
for _, fam in ipairs({ "gen1", "gen2", "frlg", "rse" }) do
  local defs = Ach.definitions(fam)
  local byId = {}
  for _, d in ipairs(defs) do byId[d.id] = d end
  local all = #defs == 28
  for _, id in ipairs(IDS) do if not byId[id] then all = false end end
  check(all, fam .. ": all 28 achievements (16, and 12 for riding), once each", #defs)
  local tidy = true
  for _, d in ipairs(defs) do
    if #d.title > 32 or #d.description > 160 or d.description:find("[<>]") or d.points < 0 or d.points > 100
       or not d.id:match("^[a-z0-9_%-]+$") or #d.id > 48 then
      tidy = false
      print("  untidy", fam, d.id)
    end
    for _, g in ipairs(d.games or {}) do if not VERSIONS[g] then tidy = false end end
  end
  check(tidy, fam .. ": ids, titles, texts and points within the framework's limits, no <notes> in any text")
  if Registry then
    local reg = Registry.new(util)
    local okAll = true
    for _, d in ipairs(defs) do
      local out, code, msg = reg:add("provider", "Free-Roam", d)
      if not out then okAll = false; print("  registry refused", fam, d.id, code, msg) end
    end
    check(okAll, fam .. ": Recomp Achievements' own registry takes every definition")
  end
end
local function goal(fam, id)
  for _, d in ipairs(Ach.definitions(fam)) do if d.id == id then return d.goal end end
end
check(goal("gen1", "town_map_tourist") == 11 and goal("gen2", "town_map_tourist") == 20
  and goal("frlg", "town_map_tourist") == 18 and goal("rse", "town_map_tourist") == 16,
  "Town Map Tourist: every town of the game (Kanto 11; Johto and Kanto 20; Kanto and the Sevii Islands 18; Hoenn 16)")
check(goal("gen1", "sightseer") == 11 and goal("gen2", "sightseer") == 10 and goal("frlg", "sightseer") == 11
  and goal("rse", "sightseer") == 16, "Sightseer's progress: the first region's towns")
local function gamesOf(id)
  for _, d in ipairs(Ach.definitions("gen1")) do if d.id == id then return d.games end end
end
local function only(list, want)
  if type(list) ~= "table" then return false end
  local s = {}
  for _, g in ipairs(list) do s[g] = true end
  for g in pairs(VERSIONS) do if (s[g] == true) ~= (want[g] == true) then return false end end
  return true
end
check(only(gamesOf("perfect_balance"), { gold = true, silver = true, crystal = true }),
  "Perfect Balance: Gold / Silver / Crystal only (the buoys)")
check(only(gamesOf("aura_farming"), { gold = true, silver = true, crystal = true, ruby = true, sapphire = true,
  emerald = true }), "Aura Farming: Gold / Silver / Crystal and Ruby / Sapphire / Emerald (rocks at sea)")
check(only(gamesOf("tourist_trap"), { ruby = true, sapphire = true, emerald = true, firered = true,
  leafgreen = true }), "Tourist Trap: the GBA games (a Safari Zone you can take off in)")
check(gamesOf("absolute_peak") == nil and gamesOf("forbidden_zone") == nil, "the rest: every game")

-- ---- Get Down From There!, Absolute Peak, Rooftop Regular, Masked Menace -----------
fresh("gen1")
for i = 0, 59 do perches[(i * 3) .. ",40"] = "roof" end   -- sixty one-cell roofs, apart
land({ reason = "perched", x = 0, y = 40, perch = "roof" })
check(h.unlocks.get_down and not h.unlocks.absolute_peak, "a rooftop: Get Down From There!")
check(h.progress.rooftop_regular == 1 and h.progress.masked_menace == 1, "one roof")
land({ reason = "perched", x = 0, y = 40, perch = "roof" })
check(h.progress.rooftop_regular == 1, "the same roof again: still one")
for i = 1, 24 do land({ reason = "perched", x = i * 3, y = 40, perch = "roof" }) end
check(h.progress.rooftop_regular == 25 and h.progress.masked_menace == 25, "25 roofs", h.progress.rooftop_regular)
for i = 25, 59 do land({ reason = "perched", x = i * 3, y = 40, perch = "roof" }) end
check(h.progress.rooftop_regular == 25 and h.progress.masked_menace == 50, "50 roofs (Rooftop Regular held at its 25)")
-- a roof of many cells is one roof, wherever it's landed on
fresh("gen1")
for x = 10, 14 do for y = 2, 3 do perches[x .. "," .. y] = "roof" end end
land({ reason = "perched", x = 10, y = 2, perch = "roof" })
land({ reason = "perched", x = 14, y = 3, perch = "roof" })
check(h.progress.rooftop_regular == 1, "a 5 x 2 roof is one roof")
-- the peak, per game
for fam, P in pairs(Ach.PEAK) do
  fresh(fam)
  W.key = ({ gen1 = "SAFFRON_CITY", gen2 = "GoldenrodCity", frlg = "FR_SAFFRON_CITY", rse = "MAP_RUSTBORO_CITY" })[fam]
  perches[P.x0 .. "," .. P.y0] = "roof"
  perches[(P.x0 - 1) .. "," .. P.y0] = "roof"
  land({ reason = "perched", x = P.x0 - 1, y = P.y0, perch = "roof" })
  check(not h.unlocks.absolute_peak, fam .. ": next to the peak is not the peak")
  land({ reason = "perched", x = P.x1, y = P.y1, perch = "roof" })
  check(h.unlocks.absolute_peak, fam .. ": the peak's far corner is")
  fresh(fam)
  W.key = "ROUTE_1"
  land({ reason = "perched", x = P.x0, y = P.y0, perch = "roof" })
  check(not h.unlocks.absolute_peak, fam .. ": the same cell on another map is not")
end

-- walked onto the peak along a roof (Silph Co.'s side onto its dome)
fresh("frlg")
W.key = "FR_SAFFRON_CITY"
perches["30,18"], perches["31,18"], perches["32,18"] = "roof", "roof", "roof"
land({ reason = "perched", x = 30, y = 18, perch = "roof" })
W.cell = { 30, 18 }; frames(1)
W.cell = { 31, 18 }; frames(1)
check(not h.unlocks.absolute_peak, "on Silph Co.'s side: not yet")
W.cell = { 32, 18 }; frames(1)
check(h.unlocks.absolute_peak, "walked along onto the dome: Absolute Peak")
fresh("frlg")
W.key = "FR_SAFFRON_CITY"
W.cell = { 33, 18 }
frames(1)
check(not h.unlocks.absolute_peak, "standing there without a perch (WALL WALK, a cutscene): no")

-- ---- Fine, Stay Up There ----------------------------------------------------------
fresh("gen1")
S.perch = { kind = "top" }
Ach.saveWriting()
check(not h.unlocks.stay_up_there, "a save on a clifftop: no")
S.perch = nil
Ach.saveWriting()
check(not h.unlocks.stay_up_there, "a save on the ground: no")
S.perch = { kind = "rock" }
Ach.saveWriting()
check(h.unlocks.stay_up_there, "a save on a rock: Fine, Stay Up There")
fresh("gen1")
S.perch = { kind = "roof" }
Ach.saveWriting()
check(h.unlocks.stay_up_there, "a save on a roof too")

-- ---- Splashdown -----------------------------------------------------------------
fresh("gen1")
takeoff({ species = "PIDGEOT" })
land({ reason = "landed", x = 3, y = 3 })
check(not h.unlocks.splashdown, "a landing on the ground: no Splashdown")
takeoff({ species = "PIDGEOT" })
land({ reason = "surfed", x = 3, y = 3 })
check(h.unlocks.splashdown, "landing on the water, surfing: Splashdown")

-- ---- Nice View Up Here ------------------------------------------------------------
fresh("gen1")
takeoff({ species = "PIDGEOT" })
air(Ach.NICE_VIEW_FRAMES - 1)
land({ reason = "landed", x = 3, y = 3 })
takeoff({ species = "PIDGEOT" })
air(10)
check(not h.unlocks.nice_view, "a landing starts the five minutes over")
air(Ach.NICE_VIEW_FRAMES)
check(h.unlocks.nice_view, "five minutes in the air without landing: Nice View Up Here")
fresh("gen1")
takeoff({ species = "PIDGEOT" })
air(Ach.NICE_VIEW_FRAMES - 1)
Ach.on("flight_landed", { reason = "warp" })
S.phase = "air"
air(5)
check(not h.unlocks.nice_view, "a warp ends the run too")

-- ---- They Can Fly Now? ------------------------------------------------------------
fresh("gen1")
W.learn["PIDGEOT:FLY"] = true
W.learn["MEWTWO:FLY"] = false
takeoff({ species = "PIDGEOT" })
air(Ach.AROUND_FRAMES * 2)
check(not h.unlocks.they_can_fly, "a Pokémon that learns FLY: no")
land({ reason = "landed", x = 3, y = 3 })
takeoff({ species = "MISSINGNO" })
air(Ach.AROUND_FRAMES * 2)
check(not h.unlocks.they_can_fly, "one the game can't say about: no")
land({ reason = "landed", x = 3, y = 3 })
takeoff({ species = "MEWTWO" })
air(Ach.AROUND_FRAMES - 1)
check(not h.unlocks.they_can_fly, "not yet (a takeoff alone isn't flying around)")
air(1)
check(h.unlocks.they_can_fly, "a Mewtwo flown around: They Can Fly Now?")
-- the MAP choice never takes off, so never counts (only FLIGHT emits a takeoff)
fresh("gen1")
W.learn["MEWTWO:FLY"] = false
Ach.flyStarted()
Ach.mapEntered({ mapId = "PALLET_TOWN" })
check(not h.unlocks.they_can_fly, "the town map's FLY: no")

-- ---- They Can Swim Now? -----------------------------------------------------------
fresh("gen1")
W.learn["LAPRAS:SURF"] = true
W.learn["PIKACHU:SURF"] = false
W.surfing, W.surfMon = true, { species = "LAPRAS" }
frames(600)
check(not h.unlocks.they_can_swim, "surfing on a Pokémon that learns SURF: no")
W.surfing = false
frames(1)
W.surfing, W.surfMon = true, { species = "PIKACHU" }
frames(Ach.AROUND_FRAMES - 2)
check(not h.unlocks.they_can_swim, "not yet")
frames(3)
check(h.unlocks.they_can_swim, "surfing around on a Pikachu: They Can Swim Now?")
fresh("gen1")
W.learn["LAPRAS:SURF"] = true
W.learn["PIKACHU:SURF"] = false
S.surf = { mon = { species = "PIKACHU" } }          -- the surf ride's own pick wins
W.surfing, W.surfMon = true, { species = "LAPRAS" }
frames(Ach.AROUND_FRAMES + 2)
check(h.unlocks.they_can_swim, "the Pokémon the surf ride carries the player on is the one asked about")

-- ---- Tourist Trap -----------------------------------------------------------------
fresh("frlg")
local function cruise(n)
  for _ = 1, n do
    S.x = S.x + 1.69
    Ach.airTick()
  end
end
W.key = "FR_ROUTE_19"
takeoff({ species = "PIDGEOT" })
S.x, S.z = 100, 100
cruise(1000)
check(not h.unlocks.tourist_trap, "flying over a route: no")
W.key = "FR_SAFARI_ZONE_CENTER"
S.x = 100
cruise(300)
land({ reason = "landed", x = 3, y = 3 })
takeoff({ species = "PIDGEOT" })
S.x = 100
cruise(300)
check(not h.unlocks.tourist_trap, "a landing on the way starts it over")
cruise(300)
check(h.unlocks.tourist_trap, "60 cells over the Safari Zone in one flight: Tourist Trap")

-- ---- Sightseer --------------------------------------------------------------------
fresh("gen2")
takeoff({ species = "PIDGEOT" })
S.x, S.z = 50, 50
local johto = Ach.REGIONS.gen2[1].towns
for i = 1, #johto - 1 do W.key = johto[i]; air(3) end
W.key = "Route29"
air(3)
check(not h.unlocks.sightseer and h.progress.sightseer == #johto - 1, "nine of Johto's ten towns", h.progress.sightseer)
-- walking into the last one doesn't count: only the air does
S.phase = "idle"
W.key = "BlackthornCity"
frames(3)
check(not h.unlocks.sightseer, "walking into Blackthorn City: no")
S.phase = "air"
air(1)
check(h.unlocks.sightseer, "flying over every Johto town: Sightseer")
fresh("gen2")
takeoff({ species = "PIDGEOT" })
S.x, S.z = 50, 50
for _, t in ipairs(Ach.REGIONS.gen2[2].towns) do W.key = t; air(1) end
check(h.unlocks.sightseer, "every Kanto town on Gold / Silver / Crystal: Sightseer too (one region)")
fresh("frlg")
takeoff({ species = "PIDGEOT" })
S.x, S.z = 50, 50
for _, t in ipairs({ "MAP_ONE_ISLAND", "TWO_ISLAND", "FR_THREE_ISLAND", "FourIsland", "FIVE_ISLAND", "SIX_ISLAND" }) do
  W.key = t; air(1)
end
check(not h.unlocks.sightseer, "six of the seven Sevii Islands: no")
W.key = "SEVEN_ISLAND"; air(1)
check(h.unlocks.sightseer, "all seven: Sightseer")

-- ---- Town Map Tourist -------------------------------------------------------------
fresh("gen1")
local kanto = Ach.REGIONS.gen1[1].towns
-- (each arm tells the module when the game's own FLY sets off: no frame
-- runs while its animation plays, on Gen 1 not even the seam)
local function mapFly(to)
  Ach.flyStarted()
  Ach.mapEntered({ mapId = to, via = "fly" })
  W.key = to
  frames(2)
end
for i = 1, #kanto - 1 do mapFly(kanto[i]) end
check(h.progress.town_map_tourist == #kanto - 1 and not h.unlocks.town_map_tourist, "ten of Kanto's eleven towns",
  h.progress.town_map_tourist)
Ach.mapEntered({ mapId = kanto[#kanto], via = "warp" })
frames(5)
check(not h.unlocks.town_map_tourist, "walking (or a warp) into the last town: no")
mapFly("ROUTE_10")
check(not h.unlocks.town_map_tourist, "a FLY to a route's Pokémon Center: not a town")
mapFly(kanto[#kanto])
check(h.unlocks.town_map_tourist and h.progress.town_map_tourist == #kanto, "every town by the MAP's FLY: Town Map Tourist")
-- one FLY is one town: the next map entered after it is no second
fresh("gen1")
Ach.flyStarted()
Ach.mapEntered({ mapId = "PALLET_TOWN" })
Ach.mapEntered({ mapId = "VIRIDIAN_CITY", via = "connection" })
check(h.progress.town_map_tourist == 1, "one FLY, one town")
-- a FLY that never went anywhere goes stale: a town walked into half a
-- minute later doesn't count
do
  local t = 100
  love = { timer = { getTime = function() return t end } }
  fresh("gen1")
  Ach.flyStarted()
  t = 140
  Ach.mapEntered({ mapId = "PEWTER_CITY", via = "warp" })
  check((h.progress.town_map_tourist or 0) == 0, "a stale FLY: nothing")
  Ach.flyStarted()
  t = 150
  Ach.mapEntered({ mapId = "PEWTER_CITY", via = "fly" })
  check(h.progress.town_map_tourist == 1, "a FLY that lands: its town")
  love = nil
end

-- ---- Slow and Steady --------------------------------------------------------------
fresh("gen1")
Ach.frameDt = 1                       -- (a second a frame)
opts.truePace = true
local inp = { pressed = {}, held = {} }
function inp:wasPressed(k) return self.pressed[k] == true end
function inp:isDown(k) return self.held[k] == true end
frames(90, inp)
check((h.progress.slow_and_steady or 0) == 0, "standing still since the game began: nothing counted")
W.center = { 60, 56 }                 -- moved, with no direction held: a warp, a script
frames(1, inp)
frames(120, inp)
check((h.progress.slow_and_steady or 0) == 0, "moved by the game (a warp, a script): nothing counted")
inp.held.right = true
W.center = { 61, 56 }
frames(1, inp)
inp.held.right = nil
frames(60, inp)
check(h.progress.slow_and_steady == 1, "moved, then a minute with TRUE PACE on: one minute", h.progress.slow_and_steady)
inp.pressed.start = true
frames(1, inp)
inp.pressed.start = nil
frames(300, inp)
check(h.progress.slow_and_steady == 1, "after the START menu: nothing until the player moves again")
W.center = { 64, 56 }
frames(1, inp)
check(h.progress.slow_and_steady == 1, "a warp after the menu doesn't start it again")
inp.held.up = true
W.center = { 64, 50 }
frames(1, inp)
inp.held.up = nil
frames(120, inp)
check(h.progress.slow_and_steady == 3, "moving again: it counts again", h.progress.slow_and_steady)
opts.truePace = false
W.center = { 70, 56 }
frames(600, inp)
check(h.progress.slow_and_steady == 3, "TRUE PACE off: nothing")
opts.truePace = true
inp.held.left = true
for i = 1, 7 * 60 do W.center = { 70 + i % 2, 56 }; frames(1, inp) end
inp.held.left = nil
check(h.progress.slow_and_steady == 10, "ten minutes in all", h.progress.slow_and_steady)
opts.truePace = false

-- ---- Perfect Balance --------------------------------------------------------------
fresh("gen2")
for x = 0, 20 do W.rocks[x .. ",5"] = { "buoy" } end
land({ reason = "perched", x = 0, y = 5, perch = "rock" })
for x = 0, 8 do W.cell = { x, 5 }; frames(1) end
check(not h.unlocks.perfect_balance, "nine buoys: not yet")
W.cell = { 7, 5 }; frames(1)
W.cell = { 8, 5 }; frames(1)
check(not h.unlocks.perfect_balance, "back over the same ones: still nine")
Ach.on("flight_perch_left", { reason = "walked" })
S.perch = nil
frames(1)
S.perch = { kind = "rock" }
for x = 9, 17 do W.cell = { x, 5 }; frames(1) end
check(not h.unlocks.perfect_balance, "a new stay starts the count over")
W.cell = { 18, 5 }; frames(1)
check(h.unlocks.perfect_balance, "ten buoys in one stay: Perfect Balance")
fresh("gen2")
W.rocks["3,3"] = { "boulder", 2, 2, 2 }
land({ reason = "perched", x = 3, y = 3, perch = "rock" })
frames(20)
check(not h.unlocks.perfect_balance, "a boulder is not a buoy")

-- ---- Aura Farming -----------------------------------------------------------------
local function sea(x0, x1, y0, y1)
  for y = y0, y1 do for x = x0, x1 do W.water[x .. "," .. y] = true end end
end
fresh("rse")
sea(0, 20, 0, 20)
W.rocks["10,10"] = { "single", 10, 10, 1 }
W.water["10,10"] = nil
W.water["11,11"] = nil                -- land at its corner
land({ reason = "perched", x = 10, y = 10, perch = "rock" })
check(not h.unlocks.aura_farming, "a rock by the shore: no")
W.water["11,11"] = true
land({ reason = "perched", x = 10, y = 10, perch = "rock" })
check(h.unlocks.aura_farming, "a single rock with water all round: Aura Farming")
fresh("gen2")
sea(0, 20, 0, 20)
for _, c in ipairs({ { 4, 4 }, { 5, 4 }, { 4, 5 }, { 5, 5 } }) do
  W.rocks[c[1] .. "," .. c[2]] = { "boulder", 4, 4, 2 }
  W.water[c[1] .. "," .. c[2]] = nil
end
land({ reason = "perched", x = 5, y = 5, perch = "rock" })
check(h.unlocks.aura_farming, "a Johto boulder out at sea: Aura Farming")
fresh("gen2")
sea(0, 20, 0, 20)
W.rocks["4,4"] = { "buoy" }
land({ reason = "perched", x = 4, y = 4, perch = "rock" })
check(not h.unlocks.aura_farming, "a buoy (four small stones) is not a single rock")

-- ---- The Forbidden Zone -----------------------------------------------------------
-- a 20 x 20 map: a walled town (rows 0-9) entered by a warp at (2, 2); a
-- walled-off island (rows 12-13, x 2-4) and a pond (rows 12-13, x 10-12)
-- nobody can reach; the sea (rows 16-19) reached by the east edge's
-- connection; walls everywhere else
local grid = {}
for y = 0, 19 do for x = 0, 19 do grid[x .. "," .. y] = nil end end
for y = 0, 9 do for x = 0, 9 do grid[x .. "," .. y] = "land" end end
for y = 12, 13 do for x = 2, 4 do grid[x .. "," .. y] = "land" end end
for y = 12, 13 do for x = 10, 12 do grid[x .. "," .. y] = "water" end end
for y = 16, 19 do for x = 0, 19 do grid[x .. "," .. y] = "water" end end
local REACH = { W = 20, H = 20, cls = function(x, y) return grid[x .. "," .. y] end,
  seeds = { { 2, 2 }, { edge = "east" } } }
fresh("gen1")
W.reach = REACH
check(Ach.outOfBounds(5, 5) == nil and Ach.outOfBounds(10, 18) == nil, "the town and the sea: in bounds")
check(Ach.outOfBounds(3, 12) == "land" and Ach.outOfBounds(11, 13) == "water", "the island and the pond: out of bounds")
check(Ach.outOfBounds(15, 5) == nil, "a wall is no place at all")
takeoff({ species = "PIDGEOT" })
S.x, S.z = 5 * 16 + 8, 5 * 16 + 8
air(5)
W.surfing = true
W.cell = { 10, 18 }
frames(5)
check(not h.unlocks.forbidden_zone, "flying over the town, surfing the sea: no")
W.surfing = false
frames(1)
S.x, S.z = 3 * 16 + 8, 12 * 16 + 8
air(1)
check(not h.unlocks.forbidden_zone, "over the walled-off island: half of it")
land({ reason = "surfed", x = 11, y = 13 })
W.surfing = true
W.cell = { 11, 13 }
frames(1)
check(h.unlocks.forbidden_zone, "then surfing the pond nobody can reach: The Forbidden Zone")
-- both halves are kept in the save: the second can come any time later
fresh("gen1")
W.reach = REACH
takeoff({ species = "PIDGEOT" })
S.x, S.z = 11 * 16 + 8, 12 * 16 + 8   -- over the pond, from the air: the flying half
air(1)
land({ reason = "landed", x = 5, y = 5 })
check(not h.unlocks.forbidden_zone and Ach.store().oobFly == true, "the flying half, kept")
W.surfing = true
W.cell = { 10, 13 }
frames(1)
check(h.unlocks.forbidden_zone, "and the surfing half later")
-- a map whose entrances can't be read has no out-of-bounds at all -- and
-- is read once, not every frame
fresh("gen1")
local reads = 0
A.reach = function() reads = reads + 1; return W.reach end
W.reach = { W = 20, H = 20, cls = REACH.cls, seeds = {} }
check(Ach.outOfBounds(3, 12) == nil, "no entrances read: nothing is out of bounds")
for _ = 1, 50 do Ach.outOfBounds(3, 12) end
check(reads == 1, "and that map is read once", reads)
W.key = "ROUTE_2"
W.reach = REACH
check(Ach.outOfBounds(3, 12) == "land" and reads == 2, "the next map is read anew")
A.reach = function() return W.reach end

-- ---- a save loaded: what's kept comes back as progress ---------------------------
fresh("gen2")
local t = Ach.store()
t.roofs = { ["A:1,1"] = true, ["A:5,1"] = true, ["B:2,2"] = true }
t.towns = { NEWBARKTOWN = true, VIOLETCITY = true, ROUTE29 = true }
Ach.sync()
check(h.progress.rooftop_regular == 3 and h.progress.masked_menace == 3 and h.progress.town_map_tourist == 2,
  "sync: progress from the save (only towns count)")

-- ---- no Recomp Achievements: nothing at all -----------------------------------------
fresh("gen1")
Ach._use(nil, nil)
takeoff({ species = "MEWTWO" })
air(Ach.NICE_VIEW_FRAMES + 1)
land({ reason = "surfed", x = 1, y = 1 })
check(#h.order == 0, "without Recomp Achievements nothing is reported (and nothing breaks)")
check(#V.warnings == 0, "no warnings", table.concat(V.warnings, " | "))

H.report("achievements")
