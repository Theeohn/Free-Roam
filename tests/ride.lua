-- RIDE (lib/ride, 1.2.1): who can be ridden (3 feet or taller), the rows the
-- follower's talk gains (Fly above Ride), the question after a talk with no
-- menu of its own, the ride's start, pace and end -- on a stand-in arm; then
-- the real follower menus of Wilds of Hoenn and Vivid Worlds OG, their own
-- lib/follower_interaction.lua driven as a player drives it, with the rows
-- added and picked.
--   luajit ride.lua <mod dir> [<folder holding wilds-of-hoenn and vivid-worlds-og>]
-- (with "list" as a third argument: prints the species that can't be ridden)
local dir = assert(arg[1])
package.path = "./?.lua;./?/init.lua;" .. dir .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local check = H.check

local opts = { flight = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 3)

-- ---- a stand-in flight and arm ---------------------------------------------------
local S = { phase = "idle", perch = nil, surf = {} }
local hidden, shown, placed, flew = 0, 0, 0, nil
local Fl = {
  state = S, groundRide = { on = false, geo = {}, clock = 0 },
  enabled = function() return opts.flight == true end,
  aloft = function() return S.phase ~= "idle" or S.perch ~= nil end,
  airborne = function() return S.phase ~= "idle" end,
  hideFollowers = function() hidden = hidden + 1 end,
  showFollowers = function() shown = shown + 1 end,
  keepHidden = function() end,
  followerMon = function() return nil end,
  flyFrom = function(_, mon) flew = mon; S.phase = "rise"; return true end,
  size = function() return V.require("size") end,
  Mount = { resolve = function() return { tick = function(a, c) a.beat = c % 2 end, beat = 0 } end,
    find = function() return nil end },
}
V.flight = Fl
local W = { key = "ROUTE_1", class = 3, center = { 56, 56 }, idle = true, surfing = false, biking = false,
  heights = {}, nats = {}, fly = {}, choice = nil, texts = {}, followers = {} }
local A = {
  mapKey = function() return W.key end,
  mapClass = function() return W.class end,
  center = function() return W.center[1], W.center[2] end,
  fieldIdle = function() return W.idle end,
  surfing = function() return W.surfing end,
  biking = function() return W.biking end,
  dexHeightIn = function(mon) return W.heights[mon.species] end,
  national = function(mon) return W.nats[mon.species] end,
  canFly = function(mon) return W.fly[mon.species] == true end,
  fieldChoice = function(labels, cb) W.choice = { labels = labels, cb = cb }; return true end,
  fieldText = function(text) W.texts[#W.texts + 1] = text end,
  placeFollowers = function() placed = placed + 1 end,
  followers = function() return W.followers end,
  game = function() return {} end,
}
V.flightArm = A
-- (the real rule, lib/flight F.canCarryFly, is checked on the real arms in
-- flight_gen1/2/3; here: knows FLY, and 2'06" or taller)
Fl.canCarryFly = function(mon)
  return W.fly[mon.species] == true and V.require("size").carries(mon, "fly")
end

local R = V.require("ride")
V.ride = R
R.install()
local function fresh()
  R._reset()
  S.phase, S.perch = "idle", nil
  hidden, shown, placed, flew = 0, 0, 0, nil
  W.key, W.idle, W.surfing, W.biking, W.choice, W.texts = "ROUTE_1", true, false, false, nil, {}
  W.class = 3
  opts.flight = true
end
local function frames(n, input) for _ = 1, n do R.frame(input) end end

-- ---- who can be ridden ----------------------------------------------------------
local function mon(species, extra)
  local m = { species = species, hp = 30 }
  for k, v in pairs(extra or {}) do m[k] = v end
  return m
end
-- the game's own Pokedex first
W.heights.ONIX = 344            -- 28'08"
W.heights.ABRA = 35             -- 2'11"
W.heights.KADABRA = 51          -- 4'03"
check(R.rideable(mon("ONIX")) == true, "Onix (28'08\"): rideable")
check(R.rideable(mon("KADABRA")) == true, "Kadabra (4'03\"): rideable")
local ok, why = R.rideable(mon("ABRA"))
check(ok == false and why == "small", "Abra (2'11\"): too small", why)
-- no Pokedex entry the arm can read: the national dex's heights
W.nats.BULBASAUR, W.nats.IVYSAUR, W.nats.PIKACHU, W.nats.SNORLAX = 1, 2, 25, 143
check(R.rideable(mon("BULBASAUR")) == false, "Bulbasaur (0.7 m, from the table): too small")
check(R.rideable(mon("IVYSAUR")) == true, "Ivysaur (1.0 m): rideable")
check(R.rideable(mon("PIKACHU")) == false and R.rideable(mon("SNORLAX")) == true, "Pikachu no, Snorlax yes")
-- past 386 (a dex mod's species, no height read): its true-to-size overworld art
W.nats.LUCARIO, W.nats.CHINGLING = 448, 433
check(R.rideable(mon("LUCARIO")) == true, "Lucario (#448, 1.2 m from the table): rideable")
check(R.rideable(mon("CHINGLING")) == false, "Chingling (#433, 0.2 m): too small")
W.nats.KORAIDON, W.nats.GIMMIGHOUL = 1007, 999
check(R.rideable(mon("KORAIDON")) == true and R.rideable(mon("GIMMIGHOUL")) == false,
  "Gen 9 too: Koraidon yes, Gimmighoul no")
ok, why = R.rideable(mon("MISSINGNO"))
check(ok == true, "nothing says how big (a made-up species): it carries you", why)
check(R.rideable(mon("ONIX", { hp = 0 })) == false and R.rideable(mon("ONIX", { isEgg = true })) == false,
  "never a fainted Pokemon, never an egg")
-- the Pokedex beats the table
W.heights.IVYSAUR = 20
check(R.rideable(mon("IVYSAUR")) == false, "a game whose Pokedex says otherwise is believed")
W.heights.IVYSAUR = nil

-- ---- the rows: Fly above Ride --------------------------------------------------
fresh()
W.fly.CHARIZARD, W.heights.CHARIZARD = true, 67
W.fly.PIDGEY, W.heights.PIDGEY = true, 12
local function labels(rows) local t = {} for i, r in ipairs(rows) do t[i] = r[1] end return table.concat(t, ",") end
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Fly,Ride", "Charizard: Fly, then Ride")
check(labels(R.rowsFor(mon("PIDGEY"))) == "", "Pidgey (1'00\"): neither (too small to fly on, or ride)")
W.fly.FARFETCHD, W.heights.FARFETCHD = true, 31
check(labels(R.rowsFor(mon("FARFETCHD"))) == "Fly", "Farfetch'd (2'07\"): Fly, not Ride")
-- the sizes, as the Pokedex prints them
local Z = V.require("size")
W.nats.CHARMANDER, W.nats.SQUIRTLE, W.nats.ZUBAT, W.nats.HOOTHOOT = 4, 7, 41, 163
check(Z.carries(mon("CHARMANDER"), "surf") == true, "Charmander (0.6 m, 2'00\"): can carry on the water")
check(Z.carries(mon("SQUIRTLE"), "surf") == false, "Squirtle (0.5 m, 1'08\"): can't")
check(Z.carries(mon("ZUBAT"), "fly") == true and Z.carries(mon("HOOTHOOT"), "fly") == false,
  "in the air: Zubat (0.8 m, 2'07\") yes, Hoothoot (0.7 m, 2'04\") no")
check(labels(R.rowsFor(mon("ONIX"))) == "Ride", "Onix: Ride only")
check(labels(R.rowsFor(mon("ABRA"))) == "", "Abra: nothing")
opts.flight = false
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Ride", "FLIGHT off: no Fly")
opts.flight = true
W.surfing = true
check(labels(R.rowsFor(mon("CHARIZARD"))) == "", "on the water: nothing")
W.surfing, W.biking = false, true
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Fly", "on the bicycle: Fly, no Ride")
W.biking = false
-- (1.4.0) on a roof (a perch): its follower menu still has Fly and Ride
S.perch = { kind = "roof" }
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Fly,Ride", "on a roof: Fly, then Ride")
S.perch = nil
S.phase = "air"
check(labels(R.rowsFor(mon("CHARIZARD"))) == "", "in the air: nothing")
S.phase = "idle"

-- ---- the ride: start, pace, the speed hook, off again ---------------------------
fresh()
R.request(mon("ONIX"), "ride")
W.idle = false
frames(3)
check(not R.riding(), "a choice waits for the field to be the player's")
W.idle = true
frames(1)
check(R.riding() and hidden == 1 and Fl.groundRide.art ~= nil, "on Onix's back: the follower out of sight")
check(math.abs(R.pace(13, 1) * 16 / 13 - 1.2) < 1e-9, "the free walk on its back: 1.2 px a frame (1.2x the walk)")
check(math.abs(R.pace(8, 1) * 16 / 8 - 1.2) < 1e-9, "running shoes or not, the same")
local hook = mod.hookFns["movement.speed"]
check(hook and hook(function(f) return f end, 16, { onBike = false }) == 13, "the grid's own step: 13 frames")
check(hook(function(f) return f end, 8, { onBike = true }) == 8, "never the bicycle's")
check(hook(function(f) return f end, 16, { surfing = true }) == 16, "never the water's")
-- walking: its walk ticks; standing: its stand
local art = Fl.groundRide.art
W.center = { 60, 56 }; frames(1)
W.center = { 61, 56 }; frames(1)
check(Fl.groundRide.clock == 2, "its walk moves with the player", Fl.groundRide.clock)
frames(3)
check(Fl.groundRide.clock == 2 and art.beat == 0, "standing, it stands")
-- B, standing still: off
local inp = { pressed = {} }
function inp:wasPressed(k) return self.pressed[k] == true end
inp.pressed.b = true
W.center = { 62, 56 }
frames(1, inp)
check(R.riding(), "B while moving: still on")
frames(1, inp)
inp.pressed.b = nil
check(not R.riding() and placed == 1 and shown == 1, "B standing still: off, the follower back beside the player")
check(hook(function(f) return f end, 16, {}) == 16, "off its back, the walk is the walk")
-- what else ends it
fresh()
R.start(mon("ONIX"))
W.surfing = true
frames(1)
check(not R.riding(), "Surf ends it")
fresh()
R.start(mon("ONIX"))
W.biking = true
frames(1)
check(not R.riding(), "the bicycle ends it")
W.biking = false
fresh()
R.start(mon("ONIX"))
-- doors: a cave, a friendly building, then a house
local function into(key, class) W.key, W.class = key, class; frames(1) end
into("MAP_GRANITE_CAVE_1F", 4)
check(R.riding(), "into a cave: still on")
into("MAP_RUSTBORO_CITY_POKEMON_CENTER_1F", 8)
check(R.riding(), "into a Pokemon Center: still on")
into("MAP_RUSTBORO_CITY_MART", 8)
check(R.riding(), "a Mart: still on")
into("MAP_RUSTBORO_CITY", 2)
into("MAP_RUSTBORO_CITY_HOUSE1", 8)
check(not R.riding() and placed == 0 and shown == 1, "into a house: off, the follower comes back (its mod puts it down)")
check(R.start(mon("ONIX")) == false and labels(R.rowsFor(mon("CHARIZARD"))) == "",
  "inside a house: no Ride, no Fly")
into("MAP_RUSTBORO_CITY_POKEMON_CENTER_1F", 8)
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Ride", "inside a Pokemon Center: Ride, never Fly")
into("MAP_GRANITE_CAVE_1F", 4)
check(labels(R.rowsFor(mon("CHARIZARD"))) == "Ride", "in a cave: Ride (Fly is for under the sky)")
W.key, W.class = "ROUTE_1", 3
fresh()
R.start(mon("ONIX"))
mod.eventFns["save.loaded"]({})
check(not R.riding(), "a game loaded: off")
check(R.start(mon("ABRA")) == false and not R.riding(), "too small: no ride, whoever asks")
-- Fly from the follower: off its back, straight into FLIGHT
fresh()
R.start(mon("CHARIZARD"))
R.request(mon("CHARIZARD"), "fly")
frames(1)
check(flew and flew.species == "CHARIZARD" and not R.riding(), "Fly: FLIGHT on it (off its back first)")

-- ---- the question after a talk with no menu of its own -----------------------------
fresh()
local follower = mon("ONIX")
Fl.followerMon = function() return follower end
W.followers = { { cellX = 4, cellY = 5 } }
mod.eventFns["world.interacted"]({ x = 9, y = 9 })
check(R.ask == nil, "talking to someone else: no question")
mod.eventFns["world.interacted"]({ x = 4, y = 5 })
check(R.ask ~= nil, "talking to the follower: a question to come")
W.idle = false
frames(5)                   -- its own text is up
check(W.choice == nil, "not over its own text")
W.idle = true
frames(1)
check(W.choice and W.choice.labels[1] == "Ride" and W.choice.labels[2] == "Cancel", "then: Ride / Cancel",
  W.choice and table.concat(W.choice.labels, ","))
W.choice.cb(1)
frames(1)
check(R.riding(), "Ride picked: on its back")
-- no text at all: asked after a moment
fresh()
mod.eventFns["world.interacted"]({ x = 4, y = 5 })
frames(R.ASK_WAIT - 1)
check(W.choice == nil, "a moment first")
frames(2)
check(W.choice ~= nil, "then asked")
W.choice.cb(nil)
frames(2)
check(not R.riding(), "B: nothing")
-- a Pokemon that can do neither: never asked
fresh()
follower = mon("ABRA")
mod.eventFns["world.interacted"]({ x = 4, y = 5 })
frames(R.ASK_WAIT + 5)
check(W.choice == nil, "Abra: never asked")
-- Untamed Advanced: its Follower.talk, the question once the talk is over
fresh()
follower = mon("CHARIZARD")
local talking = false
local E = { Follower = { talk = function() talking = true; return true end, talking = function() return talking end } }
check(R.wrapUntamedAdvanced(E) and not R.wrapUntamedAdvanced(E), "Untamed Advanced's talk wrapped, once")
E.Follower.talk()
frames(60)
check(W.choice == nil, "not while its talk runs")
talking = false
frames(1)
check(W.choice and W.choice.labels[1] == "Fly" and W.choice.labels[2] == "Ride", "after it: Fly / Ride / Cancel")

-- ---- the real follower menus: Wilds of Hoenn and Vivid Worlds OG -----------------
local MODS = arg[2]
if MODS then
  for _, which in ipairs({ "wilds-of-hoenn", "vivid-worlds-og" }) do
    local root = MODS .. "/" .. which
    local Eng = { startable = true, follower = { cellX = 1 }, closedStay = 0 }
    Eng.canStartInteraction = function() return Eng.startable end
    Eng.followerInFacingCell = function() return Eng.follower end
    Eng.followerFacePlayer = function() return "up" end
    Eng.leadPartyMon = function() return Eng.lead end
    Eng.displayName = function(m) return m.nickname or "MON" end
    Eng.isMessageOpen = function() return Eng.messageOpen end
    Eng.messageOnLastPage = function() return Eng.lastPage end
    Eng.closeStayMessage = function() Eng.closedStay = Eng.closedStay + 1; Eng.messageOpen = false; return true end
    Eng.showChoice = function(o, d, cb) Eng.choice = { options = o, cb = cb }; return true end
    Eng.choiceActive = function() return Eng.choice ~= nil end
    Eng.friendshipOf = function(m) return m.friendship or 0 end
    Eng.setFriendship = function(m, v) m.friendship = v; return v end
    Eng.clearStatus = function() return false end
    local Por = { say = function() Eng.messageOpen = true; return true end, clear = function() end }
    local modules = {}
    local tmod = { id = which, options = { get = function(_, k) if k == "follower" then return true end end } }
    local TV = { path = root, mod = tmod }
    function TV.require(name)
      if modules[name] ~= nil then return modules[name] end
      if name == "engine_patch" then modules[name] = Eng return Eng end
      local value = assert(loadfile(root .. "/lib/" .. name .. ".lua"))(TV)
      modules[name] = value
      return value
    end
    local okL, FI = pcall(TV.require, "follower_interaction")
    check(okL, which .. ": its follower_interaction.lua loads", FI)
    if okL then
      local function open(fi, lead)
        Eng.lead, Eng.choice, Eng.messageOpen, Eng.lastPage = lead, nil, false, false
        fi:tryStart({})
        fi:tick({})
        Eng.lastPage = true
        fi:tick({})
      end
      fresh()
      local fi = FI.new(tmod, Por, { clock = function() return 10000 end, rng = function() return 0 end })
      check(R.wrapMenu(fi) and not R.wrapMenu(fi), which .. ": its menu wrapped, once")
      local zard = { species = "CHARIZARD", nickname = "ZARD", hp = 50, maxHp = 50, friendship = 100 }
      open(fi, zard)
      local o = Eng.choice and Eng.choice.options or {}
      check(o[1] == "Fly" and o[2] == "Ride" and tostring(o[3]):find("^Interact"), which .. ": its main menu: Fly, Ride, Interact...",
        table.concat(o, ","))
      Eng.choice.cb(1)                  -- Ride
      check(fi.state == nil and Eng.closedStay >= 1, which .. ": Ride closes its menu and message")
      frames(1)
      check(R.riding(), which .. ": and the player is on its back")
      R.stop("dismount")
      -- a small one: its menu as it always was
      local tiny = { species = "ABRA", nickname = "ABRA", hp = 20, maxHp = 20, friendship = 100 }
      open(fi, tiny)
      o = Eng.choice and Eng.choice.options or {}
      check(tostring(o[1]):find("^Interact") ~= nil, which .. ": a small Pokemon: its menu unchanged", table.concat(o, ","))
      -- its own rows still do what they did: Recall (index 2 of 4)
      Eng.choice.cb(3)                  -- Cancel
      check(fi.state == nil and not R.riding() and R.pending == nil, which .. ": Cancel is still Cancel")
      -- Fly from its menu
      open(fi, zard)
      Eng.choice.cb(0)
      frames(1)
      check(flew == zard, which .. ": Fly from its menu: FLIGHT on it")
    end
  end
else
  print("  (the follower mods' folder not given: their real menus not checked)")
end

-- ---- the species too small for each (national dex 1-1025) ------------------------
do
  local Data = V.require("ride_data")
  local names = {}
  for n in Data.NAMES:gmatch("[^,]+") do names[#names + 1] = n end
  local saveDex = A.dexHeightIn
  A.dexHeightIn = function() return nil end
  local small = { ride = {}, fly = {}, surf = {} }
  for i = 1, 1025 do
    W.nats["N" .. i] = i
    local m = { species = "N" .. i, hp = 1 }
    for kind, t in pairs(small) do
      if not Z.carries(m, kind) then t[#t + 1] = i end
    end
  end
  A.dexHeightIn = saveDex
  local r386 = 0
  for _, i in ipairs(small.ride) do if i <= 386 then r386 = r386 + 1 end end
  check(r386 == 177, "177 of the first 386 species are under 3 feet (as in 1.2.1)", r386)
  check(#small.ride > #small.fly and #small.fly > #small.surf and #small.surf > 0, "ride > fly > surf, smallest last",
    ("%d / %d / %d"):format(#small.ride, #small.fly, #small.surf))
  if arg[3] == "list" then
    for _, kind in ipairs({ "ride", "fly", "surf" }) do
      for _, i in ipairs(small[kind]) do
        print(("%s %04d %s %.1f"):format(kind, i, names[i], Data.heightDm[i] / 10))
      end
    end
  end
end

H.report("ride")
