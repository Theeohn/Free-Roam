-- The riding achievements (lib/ach_ride, 1.3.0), through lib/achievements,
-- lib/ride, lib/places and lib/size, on a stand-in world: where the player
-- is, what they ride, surf on or fly on, and how they move.
--   luajit ach_ride.lua <mod dir>
local dir = assert(arg[1])
package.path = "./?.lua;./?/init.lua;" .. dir .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local check = H.check

local opts = { flight = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 3)

-- ---- the stand-in world ------------------------------------------------------------
local NAT = { TAUROS = 128, ARCANINE = 59, ONIX = 95, CAMERUPT = 323, PONYTA = 77, WAILORD = 321,
  LAPRAS = 131, CHARIZARD = 6, RAYQUAZA = 384, RHYHORN = 111, SNORLAX = 143, MACHAMP = 68, PIDGEY = 16 }
local W = { key = "MAP_ROUTE_101", class = 3, x = 100, z = 100 }
local S = { phase = "idle", surf = {}, mon = nil }
local Fl = {
  state = S, groundRide = { on = false, geo = {}, clock = 0 },
  enabled = function() return true end,
  aloft = function() return S.phase ~= "idle" end,
  airborne = function() return S.phase == "air" end,
  size = function() return V.require("size") end,
  hideFollowers = function() end, showFollowers = function() end, keepHidden = function() end,
}
V.flight = Fl
V.flightArm = {
  mapKey = function() return W.key end,
  mapClass = function() return W.class end,
  center = function() return W.x, W.z end,
  cell = function() return math.floor(W.x / 16), math.floor(W.z / 16) end,
  national = function(m) return NAT[m.species] end,
  fieldIdle = function() return true end,
}
local R = V.require("ride")
V.ride = R
local Ach = V.require("achievements")
V.ach = Ach
local h

local function fresh(fam)
  h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  Ach.familyOverride = fam
  Fl.groundRide.on, Fl.groundRide.mon = false, nil
  S.phase, S.surf, S.mon = "idle", {}, nil
  W.key, W.class, W.x, W.z = "MAP_ROUTE_101", 3, 100, 100
end
local function ride(species) Fl.groundRide.on, Fl.groundRide.mon = true, { species = species, hp = 1 } end
local function frame() Ach.frame({}) end
local function walk(n, dx, dz)
  for _ = 1, n do W.x, W.z = W.x + (dx or 1), W.z + (dz or 0); frame() end
end
local function at(key, class) W.key, W.class = key, class; frame() end

-- ---- the list ---------------------------------------------------------------------
local defs = Ach.definitions("rse")
local byId = {}
for _, d in ipairs(defs) do byId[d.id] = d end
check(#defs == 28 and byId.rhyhorn_racing and byId.oh_no_not_again and not byId.return_to_sender
  and not byId.pony_express, "28 achievements: Rhyhorn Racing and Oh No, Not Again... in; no Return to Sender, no Pony Express")
check(byId.oh_no_not_again.description == "Ride into a Pokémon Center with a massive follower 5 times.",
  "Oh No, Not Again...: its description, nothing in brackets")
check(byId.ride_pager.goal == 3 and byId.big_enough.description:find("3'6", 1, true),
  "Ride Pager: three steps; Big Enough: shorter than 3'6\"")
check(byId.whos_blocking.games and #byId.where_it_belongs.games == 6 and #byId.heavy_hooves.games == 3,
  "game-only ones: Who's Blocking (Kanto games), Where It Belongs (GSC, RSE), Heavy Hooves (RSE)")

-- ---- inside: the Mart, the Center ---------------------------------------------------
fresh("rse")
ride("TAUROS")
at("MAP_PETALBURG_CITY_MART", 8)
frame()
check(not h.unlocks.bull_china_shop, "Bull in a China Shop: standing still isn't riding inside")
walk(3)
check(h.unlocks.bull_china_shop, "Bull in a China Shop: a Tauros ridden inside a Mart")
check(h.progress.ride_pager == 1, "...and Ride Pager's ride (Tauros)")
fresh("frlg")
ride("TAUROS")
at("MAP_CELADON_CITY_DEPARTMENT_STORE_3F", 8)
walk(3)
check(h.unlocks.bull_china_shop, "...and in Celadon's department store")
fresh("rse")
ride("ARCANINE")
at("MAP_RUSTBORO_CITY_POKEMON_CENTER_1F", 8)
walk(3)
check(h.unlocks.no_pets_allowed, "No Pets Allowed: Arcanine in a Pokemon Center")

-- ---- places, sizes ---------------------------------------------------------------------
fresh("rse")
ride("ONIX")
at("MAP_GRANITE_CAVE_1F", 4)
walk(3)
check(h.unlocks.rock_and_roll, "Rock and Roll: Onix through Granite Cave")
fresh("rse")
ride("CAMERUPT")
at("MAP_MT_CHIMNEY", 4)
walk(3)
check(h.unlocks.heavy_hooves, "Heavy Hooves: Camerupt on Mt. Chimney")
fresh("rse")
ride("ONIX")
walk(3)
check(not h.unlocks.big_enough, "Big Enough: not on Onix")
ride("PONYTA")
walk(3)
check(h.unlocks.big_enough, "Big Enough: Ponyta (3'03\")")
fresh("gen1")
ride("SNORLAX")
at("ROUTE_12", "OVERWORLD")
W.x, W.z = 10 * 16 + 4, 61 * 16 + 8
frame()
walk(16, 0, 1)
check(h.unlocks.whos_blocking, "Who's Blocking Now?: Snorlax over Route 12's spot")

-- ---- surfing and flying -------------------------------------------------------------
fresh("rse")
S.surf = { on = true, mon = { species = "WAILORD" } }
frame()
check(h.unlocks.whale_watching, "Whale Watching: surfing on Wailord")
fresh("rse")
S.surf = { on = true, mon = { species = "LAPRAS" } }
frame()
S.surf = {}
S.phase, S.mon = "air", { species = "CHARIZARD" }
frame()
S.phase, S.mon = "idle", nil
check(not h.unlocks.ride_pager and h.progress.ride_pager == 2, "Ride Pager: surf and fly, 2 of 3")
ride("MACHAMP")
walk(2)
check(h.unlocks.ride_pager, "Ride Pager: and a Machamp ridden: done")
fresh("rse")
S.phase, S.mon = "air", { species = "RAYQUAZA" }
at("MAP_ROUTE_131", 6)
check(h.unlocks.where_it_belongs, "Where It Belongs: Rayquaza over Sky Pillar's route")

-- ---- Victory Lap ---------------------------------------------------------------------
fresh("frlg")
ride("PONYTA")
at("MAP_POKEMON_LEAGUE_CHAMPIONS_ROOM", 8)
walk(6 * 16, 0, -1)
at("MAP_POKEMON_LEAGUE_HALL_OF_FAME", 8)
walk(3 * 16, 0, -1)
check(not h.unlocks.victory_lap, "Victory Lap: 9 tiles isn't 10")
walk(16, 0, -1)
check(h.unlocks.victory_lap, "Victory Lap: 10 tiles from the Champion's room into the Hall of Fame")
fresh("frlg")
ride("PONYTA")
at("MAP_POKEMON_LEAGUE_CHAMPIONS_ROOM", 8)
walk(6 * 16, 0, -1)
Fl.groundRide.on = false
frame()
ride("PONYTA")
at("MAP_POKEMON_LEAGUE_HALL_OF_FAME", 8)
walk(5 * 16, 0, -1)
check(not h.unlocks.victory_lap, "...off its back on the way: starts again")

-- ---- Rhyhorn Racing ----------------------------------------------------------------------
local function race(stopFor, exitDz)
  fresh("rse")
  ride("RHYHORN")
  at("MAP_OLDALE_TOWN", 1)
  walk(10, 0, -1)
  at("MAP_ROUTE_103", 3)
  walk(100, 0, -1)
  for _ = 1, stopFor do frame() end
  walk(100, 0, exitDz)
  at("MAP_ROUTE_110", 3)
  return h.unlocks.rhyhorn_racing == true
end
check(race(0, -1), "Rhyhorn Racing: into a route heading north, out its far end still heading north")
check(not race(60, -1), "...a second's stop on the way: no")
check(not race(0, 1), "...out the way it came in: no")

-- ---- Oh No, Not Again... ------------------------------------------------------------
fresh("rse")
ride("ONIX")
for i = 1, 5 do
  at("MAP_ROUTE_101", 3)
  walk(2)
  at("MAP_OLDALE_TOWN_POKEMON_CENTER_1F", 8)
  walk(2)
  at("MAP_OLDALE_TOWN_POKEMON_CENTER_2F", 8)  -- (upstairs is no new entry)
  if i == 4 then check(not h.unlocks.oh_no_not_again and h.progress.oh_no_not_again == 4, "Oh No: 4 of 5") end
end
check(h.unlocks.oh_no_not_again, "Oh No, Not Again...: Onix into a Pokemon Center 5 times")
fresh("rse")
ride("ARCANINE")
for _ = 1, 5 do at("MAP_ROUTE_101", 3); at("MAP_OLDALE_TOWN_POKEMON_CENTER_1F", 8) end
check(not h.unlocks.oh_no_not_again and (h.progress.oh_no_not_again or 0) == 0, "...Arcanine (6'03\") isn't massive")

-- ---- a riding frame builds (next to) nothing ---------------------------------------
do
  local IN = {}
  fresh("rse")
  ride("ONIX")
  at("MAP_ROUTE_101", 3)
  for _ = 1, 50 do W.x = W.x + 1; Ach.frame(IN) end
  collectgarbage(); collectgarbage("stop")
  local before = collectgarbage("count")
  for _ = 1, 600 do W.x = W.x + 1; Ach.frame(IN) end
  local per = (collectgarbage("count") - before) * 1024 / 600
  collectgarbage("restart")
  check(per < 32, ("a riding frame, achievements and all: under 32 bytes (%.1f)"):format(per))
end

H.report("ach_ride")
