-- FLIGHT on Gen 1 (Red / Blue / Yellow): the real Free Roam arm, the real
-- OverworldController seams, the real Player step and the real
-- PikachuFollower, flown on a stub map.
--   luajit flight_gen1.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check

-- ---- engine stand-ins for what needs ROM data ------------------------------
local sounds = {}
local Sound = require("src.core.Sound")
Sound.play = function(_, name) sounds[#sounds + 1] = "sfx:" .. tostring(name) end
Sound.playCry = function(_, species) sounds[#sounds + 1] = "cry:" .. tostring(species) end
local pushedText = {}
package.loaded["src.core.RomText"] = setmetatable({}, { __call = function(_, _, key) return "TEXT:" .. key end })
local TextBox = require("src.render.TextBox")
TextBox.new = function(_, text) pushedText[#pushedText + 1] = text; return { isText = true } end
local FieldDefaults = require("src.world.FieldDefaults")
FieldDefaults.constant = function(_, key) if key == "hmBadges" then return { FLY = { badge = "THUNDERBADGE" } } end end
FieldDefaults.field = function() return {} end
local MapMod = require("src.world.Map")
local outside = true
MapMod.isOutside = function() return outside end
local iconDraws = {}
local PartyMenu = require("src.ui.PartyMenu")
PartyMenu.drawIcon = function(_, mon, x, y) iconDraws[#iconDraws + 1] = { species = mon.species, x = x, y = y } end

-- ---- the mod ------------------------------------------------------------------
local opts = { enabled = true, analog = true, diagonals = true, follower = "free", flight = true }
local others = {}
local mod = H.newMod("Free-Roam", opts, others)
local V = H.newV(dir, mod, opts, 1)
V.flight = V.require("flight")
local arm = V.require("gen1")
arm.install(V)
V.flight.install()
local F = V.flight
check(V.flightArm ~= nil, "gen1 adapter handed over")

local OverworldState = require("src.world.OverworldController")
local PlayerCls = require("src.world.Player")
local PF = require("src.world.PikachuFollower")

-- spies on what must never run airborne
local landedSteps = 0
local Game = require("src.core.Game")

-- ---- a 20 x 20 stub map with a lake; ROUTE_2 joined on the east ------------------
local lake = {}
for y = 8, 12 do for x = 8, 14 do lake[x .. "," .. y] = true end end
local function newMap(id)
  local m = { id = id, def = { tileset = "OVERWORLD" } }
  function m:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < 20 and cy < 20 end
  function m:isWalkableCell(cx, cy) return not lake[cx .. "," .. cy] end
  function m:isWaterCell(cx, cy) return lake[cx .. "," .. cy] == true end
  function m:cellTile() return 0 end
  function m:connection(c) if c == "east" and id == "ROUTE_1" then return { map = "ROUTE_2" } end end
  return m
end

local inp = H.newInput()
Game.input = inp
local p = setmetatable({ cellX = 3, cellY = 3, px = 48, py = 48, facing = "down", moving = false,
  turnTimer = 0, animClock = 0, progress = 0 }, { __index = PlayerCls })
local stackStates = {}
local ow
local stack = {
  top = function() return stackStates[#stackStates] end,
  push = function(_, s) stackStates[#stackStates + 1] = s end,
  pop = function() table.remove(stackStates) end,
}
ow = setmetatable({ map = newMap("ROUTE_1"), player = p, npcs = {}, entities = { p }, scriptMoves = {},
  runner = { isRunning = function() return false end } }, { __index = OverworldState })
-- the engine's connection crossing, as it behaves: the next map, the player
-- parked one cell before its landing cell, mid-step
local crossSawPassable = nil
ow.crossConnection = function(self, d, conn)
  crossSawPassable = require("src.world.Map").defPassable()
  self.map = newMap(conn.map)
  p.cellX, p.cellY = -1, p.cellY
  p.px, p.py = p.cellX * 16, p.cellY * 16
  p.facing, p.targetX, p.targetY = d, 0, p.cellY
  p.moving, p.progress, p.animClock = true, 0, 0
  return true
end
local innerOnStep = OverworldState.onStepComplete
ow.onStepComplete = nil
local game = { overworld = ow, stack = stack, data = { pokemon = { PIDGEOT = { name = "PIDGEOT", dex = 18 } } },
  save = { inventory = {}, party = {} }, input = inp }
Game.overworld, Game.stack, Game.data, Game.save = ow, stack, game.data, game.save
stackStates = { ow }
local mon = { species = "PIDGEOT", level = 30, moves = { { id = "FLY" } }, hp = 90, stats = { hp = 90 } }

local function frame() OverworldState.handleInput(ow); PlayerCls.update(p) end
-- put the flyer somewhere (the body and the player together)
local function teleport(x, z) F.state.x, F.state.z = x, z; V.flightArm.write(x, z, F.state.facing) end
local function hold(keys) inp.held = {}; for _, k in ipairs(keys) do inp.held[k] = true end end

-- ---- 1. the party menu --------------------------------------------------------------
local submenu = mod.hookFns["ui.party.submenu"]
-- the town map the game's own FLY opens (recorded)
local screensPushed = {}
require("src.ui.Screens").push = function(_, name, o) screensPushed[#screensPushed + 1] = { name = name, opts = o } end
-- answer the FLIGHT / MAP prompt on top of the stack (it pops itself, as
-- src/ui/Menu does): 1 FLIGHT, 2 MAP, nil = B
local function answer(i)
  local m = stackStates[#stackStates]
  table.remove(stackStates)
  if i then m.items[i].onSelect() elseif m.onCancel then m.onCancel() end
end
local flyRows
local function fly(r) (r or flyRows)[1].onSelect(mon, game); answer(1) end
local vanilla = { { label = "FLY", action = "fly" }, { label = "SURF", action = "surf" },
  { label = "STATS", action = "stats" }, { label = "CANCEL", action = "cancel" } }
local rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
check(rows[1].onSelect ~= nil and rows[1].action == nil and rows[1].label == "FLY", "FLY row taken over")
check(rows[2].action == "surf" and #rows == 4, "other rows untouched on the ground")
-- QoL Comp's phantom row (a move the Pokemon does not know)
local qol = submenu(function(_, items) return items end, game, { { label = "FLY", move = "FLY" },
  { label = "STATS", action = "stats" } }, mon, { battle = false })
check(qol[1].onSelect ~= nil and qol[1].move == nil, "QoL Comp's phantom FLY row taken over")
-- the option off: the game's own FLY
opts.flight = false
local off = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
check(off[1].action == "fly", "FLIGHT off keeps the game's FLY")
opts.flight = true
-- battle lists untouched
local battle = submenu(function(_, items) return items end, game, { { label = "SWITCH", action = "battle_switch" } },
  mon, { battle = true })
check(battle[1].action == "battle_switch", "battle submenu untouched")

-- surfing: the game's own field-move rows and FLY only; a mod's row for a
-- move the Pokemon doesn't know (QoL Comp's) is set aside -- FLIGHT on or off
do
  local list = { { label = "FLY", move = "FLY" }, { label = "CUT", action = "cut" },
    { label = "STRENGTH", move = "STRENGTH" }, { label = "SWEET SCENT", move = "SWEET_SCENT" },
    { label = "STATS", action = "stats" } }
  local function names(rs)
    local t = {}
    for _, r in ipairs(rs) do t[#t + 1] = (r.onSelect and "FLIGHT:" or "") .. tostring(r.label) end
    return table.concat(t, ",")
  end
  p.surfing = true
  local wet = submenu(function(_, items) return items end, game, list, mon, { battle = false })
  check(names(wet) == "FLIGHT:FLY,CUT,SWEET SCENT,STATS",
    "surfing: the game's own CUT, FLY and a mod's SWEET SCENT stay, a mod's STRENGTH row goes",
    names(wet))
  opts.flight = false
  wet = submenu(function(_, items) return items end, game, list, mon, { battle = false })
  check(names(wet) == "FLY,CUT,SWEET SCENT,STATS", "surfing with FLIGHT off: the same rule, FLY the game's own", names(wet))
  opts.flight = true
  p.surfing = false
  local dry = submenu(function(_, items) return items end, game, list, mon, { battle = false })
  check(#dry == 5, "on land: every row stays")
end

-- ---- 2. the gate -----------------------------------------------------------------------
stackStates = { ow, { start = true }, { party = true } }
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and pushedText[#pushedText] == "TEXT:_NewBadgeRequiredText", "no THUNDERBADGE: refused")
game.save.inventory.THUNDERBADGE = 1
outside = false
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and pushedText[#pushedText] == "TEXT:_CannotFlyHereText", "indoors: refused")
outside = true
stackStates = { ow, { start = true }, { party = true } }    -- (the refusal text boxes closed)
p.surfing = true
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and #stackStates == 4 and stackStates[4].items
  and stackStates[4].items[1].label == "FLIGHT", "surfing: FLY still asks FLIGHT or MAP", #stackStates)
answer(nil)
p.surfing = false

-- ---- 2b. the prompt: FLIGHT or MAP -------------------------------------------------------------
flyRows = rows
rows[1].onSelect(mon, game)
local prompt = stackStates[#stackStates]
check(prompt and prompt.items and prompt.items[1].label == "FLIGHT" and prompt.items[2].label == "MAP"
  and #prompt.items == 2, "FLY asks FLIGHT or MAP")
check(F.phase() == "idle", "nothing happens until it's answered")
answer(nil)
check(F.phase() == "idle" and #stackStates == 3, "B: back to the party menu", #stackStates)
-- MAP: the game's own FLY
local flewTo
ow.flyTo = function(_, id) flewTo = id end
local nScreens = #screensPushed
rows[1].onSelect(mon, game)
answer(2)
local tm = screensPushed[#screensPushed]
check(#screensPushed == nScreens + 1 and tm.name == "TownMap" and tm.opts.fly == true, "MAP: the town map opens")
check(F.phase() == "idle", "MAP: no free flight")
tm.opts.onFly("PEWTER_CITY")
check(flewTo == "PEWTER_CITY" and #stackStates == 2, "MAP: party menu closed, the game's Fly departs", #stackStates)
ow.flyTo = nil
stackStates = { ow, { start = true }, { party = true } }

-- ---- 3. takeoff ---------------------------------------------------------------------------
game.save.onBike = true
p.surfing = true
fly()
check(F.phase() == "rise", "FLIGHT: takeoff begins", F.phase())
check(p.surfing == false, "surfing: off the Pokemon's back")
check(#stackStates == 1 and stackStates[1] == ow, "menus closed to the field", #stackStates)
check(game.save.onBike == false, "off the bicycle")
check(sounds[#sounds] == "cry:PIDGEOT", "the mount cries", sounds[#sounds])
check(F.state.art and F.state.art.source == "icon", "no follower mod: the party icon carries", F.state.art and F.state.art.source)
check(mod.emitted[#mod.emitted].name == "mod.Free-Roam.flight_takeoff", "takeoff event")
for _ = 1, F.RISE_FRAMES do frame() end
check(F.phase() == "air", "airborne after the climb", F.phase())

-- ---- 4. 8-way keys: a true 45 ----------------------------------------------------------
local x0, z0 = V.playerCenter()
hold({ "right", "down" })
for _ = 1, 30 do frame() end
local x1, z1 = V.playerCenter()
check(H.near(x1 - x0, z1 - z0, 0.01), "d-pad diagonal is a true 45", (x1 - x0) .. "," .. (z1 - z0))
check(H.near(math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2), 30 * F.PACE, 0.05), "constant flying pace", x1 - x0)
check(p.px == math.floor(x1 - 8 + 0.5) and p.cellX == math.floor(x1 / 16), "whole pixels and the cell kept honest")
check(math.abs(V.subpixel.x) <= 0.5, "sub-pixel handed to the smooth scroll")

-- ---- 5. the stick: a full 360 -----------------------------------------------------------
hold({})
inp.stickAxis = { x = math.cos(math.rad(200)), y = math.sin(math.rad(200)) }
x0, z0 = V.playerCenter()
for _ = 1, 20 do frame() end
x1, z1 = V.playerCenter()
local ang = math.deg(math.atan2(z1 - z0, x1 - x0)) % 360
check(H.near(ang, 200, 0.5), "stick flies at 200 degrees", ang)
inp.stickAxis = nil
-- KEY DIAGONALS off: the keys keep four ways
opts.diagonals = false
hold({ "left", "up" })
x0, z0 = V.playerCenter()
for _ = 1, 5 do frame() end
x1, z1 = V.playerCenter()
check((x1 == x0) ~= (z1 == z0), "KEY DIAGONALS off: one axis only")
opts.diagonals = true

-- ---- 6. over the lake: water and walls never stop a flyer -------------------------------
teleport(6 * 16 + 8, 10 * 16 + 8)
hold({ "right" })
for _ = 1, 96 do frame() end
check(p.cellX == math.floor((6 * 16 + 8 + 96 * F.PACE) / 16) and p.cellX > 14,
  "flies straight across the lake", p.cellX)
check(landedSteps == 0, "no step lands")

-- ---- 7. nothing reaches the flyer ----------------------------------------------------------
check(ow:checkTrainerSight() == nil, "trainer sight blind to the sky")
local okStep = pcall(ow.onStepComplete, ow)
check(okStep, "a step's arrival is skipped airborne")
-- no saving in the air: the START menu's SAVE row is taken out, and any
-- other save is refused until the player lands
local airX, airY = p.cellX, p.cellY
local wrote = false
check(mod.hookFns["save.write"](function() wrote = true; return true end) == false and not wrote,
  "a save mid-air is refused (it waits until you land)")
check(p.cellX == airX and p.cellY == airY and F.airborne(), "and the flight carries on")
local Strings = require("src.core.Strings")
local startRows = { { label = Strings("POKéMON") }, { label = Strings("ITEM") }, { label = Strings("SAVE") },
  { label = Strings("OPTION") } }
local shown = mod.hookFns["ui.start_menu.items"](function(_, items) return items end, game, startRows)
check(#shown == 4 and shown[3].label == Strings("SAVE") and shown[3] ~= startRows[3],
  "in the air the START menu keeps SAVE (its own row untouched)", #shown)
local nText = #pushedText
shown[3].onSelect(game)
check(#pushedText == nText + 1 and pushedText[#pushedText] == F.LAND_FIRST, "SAVE in the air: \"Land first\"",
  pushedText[#pushedText])
table.remove(stackStates)
check(mod.hookFns["encounter.roll"](function() return "WILD" end) == nil, "no wild roll mid-air")

-- ---- 8. the map's edge: the engine's own connection -------------------------------------
teleport(18 * 16 + 8, 4 * 16 + 8)
hold({ "right" })
local crossed = false
for _ = 1, 60 do
  frame()
  if ow.map.id == "ROUTE_2" then crossed = true end
end
check(crossed, "crossed east into ROUTE_2")
check(crossSawPassable == true, "the landing cell's tile never refuses a flyer")
check(F.airborne(), "still airborne across the seam", F.phase())
p.surfing = true          -- (a map load over water, a mod: anything marking the player surfing mid-air)
frame()
check(p.surfing == false and F.airborne(), "in the air the player is never surfing (undone the next frame)")
check(not p.moving and p.cellX >= 0, "the seam step landed and flight carried on", p.cellX)
local cx, cy = p.cellX, p.cellY
check(V.playerCenter() >= 0, "body adopted on the new map")

-- ---- 9. landing: straight down onto walkable ground ------------------------------------------
hold({})
inp.pressedNow = { b = true }
frame()
inp:clearPresses()
check(F.phase() == "descend", "B: descending", F.phase())
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "landed", F.phase())
check(p.px == p.cellX * 16 and p.py == p.cellY * 16, "set down on the grid of its cell")
check(mod.emitted[#mod.emitted].name == "mod.Free-Roam.flight_landed"
  and mod.emitted[#mod.emitted].payload.reason == "landed", "landed event")
check(math.abs(p.cellX - cx) <= 1 and math.abs(p.cellY - cy) <= 1, "landed where it was")

-- ---- 10. B where no one could stand: a dip, no landing ---------------------------------------
ow.map = newMap("ROUTE_1")
stackStates = { ow }
fly(rows)
for _ = 1, F.RISE_FRAMES do frame() end
check(F.altitude() >= F.CRUISE and F.CRUISE == 28, "cruising a tile higher (28 px)", F.altitude())
teleport(9 * 16 + 8, 10 * 16 + 8)                    -- over the lake, by its west shore
frame()
local cruise = F.altitude()
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
check(F.phase() == "air", "over water: no landing", F.phase())
local lowest = F.altitude()
for _ = 1, F.DIP_FRAMES do frame(); lowest = math.min(lowest, F.altitude()) end
check(lowest <= cruise - F.DIP_DEPTH + 1, "the ride dips to say no", cruise .. " -> " .. lowest)
for _ = 1, 4 do frame() end
check(F.phase() == "air" and F.altitude() >= cruise - F.BOB and p.cellX == 9 and p.cellY == 10,
  "and rises back, still where it was", F.altitude())
-- no glide to a shore, ever
for _ = 1, 60 do frame() end
check(F.phase() == "air" and p.cellX == 9, "never glides off to land somewhere else")

-- open water with a party mon that can surf: straight down onto its back
do
  local Runtime = require("src.mods.Runtime")
  local surfer = { species = "LAPRAS", level = 30, moves = { { id = "SURF" } }, hp = 90, stats = { hp = 90 } }
  game.save.party = { surfer }
  Game.save = game.save
  OverworldState._setGameForTest(Game)
  check(V.flightArm.surfLandable(9, 10) == true, "open water with a SURF mon: may land")
  check(V.flightArm.surfLandable(3, 3) == false, "plain ground is not a surf landing")
  inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  check(F.phase() == "descend", "B over water with a surfer: going down", F.phase())
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and not F.perched() and p.surfing == true and p.cellX == 9 and p.cellY == 10,
    "landed on the water, surfing", tostring(p.surfing) .. " " .. p.cellX .. "," .. p.cellY)
  check(mod.emitted[#mod.emitted].payload and mod.emitted[#mod.emitted].payload.reason == "surfed",
    "landed event says surfed")
  check(Game.save.onBike == false, "off the bike")
  -- and off the water again: FLY from the Pokemon's back
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  check(F.phase() == "air" and p.surfing == false, "took off from the water")
  -- a mod's way in (QoL Comp's fieldmove.eligibility): no SURF known, still lands
  game.save.party = {}
  Game.save = game.save
  check(V.flightArm.surfLandable(9, 10) == false, "no surfer, no mod: no water landing")
  local wh, call = Runtime.wantsHook, Runtime.call
  Runtime.wantsHook = function(name) return name == "fieldmove.eligibility" or wh(name) end
  Runtime.call = function(name, vanilla, moveId, ctx)
    if name == "fieldmove.eligibility" and moveId == "SURF" then return mon end
    return call(name, vanilla, moveId, ctx)
  end
  check(V.flightArm.surfLandable(9, 10) == true, "a mod's SURF (fieldmove.eligibility): may land")
  inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and p.surfing == true, "landed surfing through the mod's eligibility")
  Runtime.wantsHook, Runtime.call = wh, call
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  check(F.phase() == "air" and p.surfing == false, "and up again")
  teleport(9 * 16 + 8, 10 * 16 + 8)
  frame()
end

-- the tile decides, not the map: a door tile, a warp tile, a ledge tile
local special = {}
local baseMap = ow.map
baseMap.isDoorTileCell = function(_, x, y) return special[x .. "," .. y] == "door" end
baseMap.isWarpTileCell = function(_, x, y) return special[x .. "," .. y] == "warp" end
baseMap.cellTile = function(_, x, y) return special[x .. "," .. y] == "ledge" and 0x37 or 0 end
baseMap.def.tileset = "OVERWORLD"
game.data.field = { ledges = { { tileset = "OVERWORLD", ledgeTile = 0x37, standingTile = 0x2C, facing = "down", input = "down" } } }
for _, kind in ipairs({ "door", "warp", "ledge" }) do
  special = { ["3,3"] = kind }
  teleport(3 * 16 + 8, 3 * 16 + 8)
  frame()
  inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  check(F.phase() == "air", "no landing on a " .. kind .. " tile", F.phase())
  for _ = 1, F.DIP_FRAMES + 2 do frame() end
end
special = {}
-- the same cell, now plain ground: lands straight down on it
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
for _ = 1, 60 do frame() end
check(F.phase() == "idle" and p.cellX == 3 and p.cellY == 3, "plain ground: straight down", p.cellX .. "," .. p.cellY)
check(#mod.hookFns["ui.start_menu.items"](function(_, items) return items end, game,
  { { label = "ITEM" }, { label = require("src.core.Strings")("SAVE") } }) == 2, "on the ground SAVE is back")

-- a whole lake of a map: no landing anywhere, and no save either
for y = 0, 19 do for x = 0, 19 do lake[x .. "," .. y] = true end end
fly(rows)
for _ = 1, F.RISE_FRAMES do frame() end
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
check(F.phase() == "air" and #sounds >= 0, "nowhere to land: still flying")
for _ = 1, F.DIP_FRAMES + 2 do frame() end

check(mod.hookFns["save.write"](function() return true end) == false, "over a whole lake: still no save in the air")

-- GameShark's WALL WALK: anywhere on the map
others.GameShark = { exports = { list = function() return { { effect = "walk", enabled = true } } end } }
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "GameShark WALL WALK: landed on water", F.phase())
others.GameShark = nil
lake = {}

-- ---- 11. airborne menus: fast travel kept, ground moves set aside --------------------------
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
local air = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
check(air[1].action == "fly", "airborne: FLY is the town map again")
local hasSurf = false
for _, r in ipairs(air) do if r.action == "surf" then hasSurf = true end end
check(not hasSurf, "airborne: SURF set aside")
local healRows = submenu(function(_, items) return items end, game, { { label = "SOFTBOILED", action = "softboiled" },
  { label = "SOFTBOILED", move = "SOFTBOILED" }, { label = "CUT", move = "CUT" } }, mon, { battle = false })
check(#healRows == 1 and healRows[1].action == "softboiled",
  "airborne: the game's own SOFTBOILED stays; rows a mod added (QoL Comp's) go", #healRows)
-- the game's own Fly ends the flight on the spot
ow.flyTo = nil
local okFly = pcall(OverworldState.flyTo, ow, "PALLET_TOWN")
check(F.phase() == "idle", "the game's Fly ends the flight", tostring(okFly))

-- ---- 12. a warp we did not make ends it too ---------------------------------------------------
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
for _ = 1, 5 do frame() end
ow.map = newMap("VIRIDIAN_CITY")
frame()
check(F.phase() == "idle", "a warp ends the flight")

-- ---- 13. the follower waits, then is set down beside the player -----------------------------
ow.map = newMap("ROUTE_1")
local pfUpdates = 0
local npcPika = { cellX = 2, cellY = 3, px = 32, py = 48, facing = "down", draw = function() pfUpdates = pfUpdates end }
local realCurrent = PF.current
PF.current = function() return npcPika end
fly(rows)
local drawn = 0
npcPika.draw = npcPika.draw
F.hideFollowers()
local hiddenDraw = npcPika.draw
local okH = pcall(hiddenDraw, npcPika)
check(okH, "follower draw wrapped")
for _ = 1, F.RISE_FRAMES + 10 do frame() end
PF.update(game, ow)
check(npcPika.cellX == 2, "follower paused while airborne")
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "landed again")
check(npcPika.cellX == p.cellX and npcPika.cellY == p.cellY and npcPika.px == p.px, "follower set down beside the player")
PF.current = realCurrent
_ = drawn
-- a follower made anew while airborne (a map seam re-makes it): never drawn,
-- not even on the frame it appears, whatever draws it (the class draw)
do
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  local NPC = require("src.world.NPC")
  local spriteDraws = 0
  local fresh = setmetatable({ pikachuFollower = true, cellX = 1, cellY = 1, px = 16, py = 16, facing = "down",
    sprite = { draw = function() spriteDraws = spriteDraws + 1 end } }, { __index = NPC })
  pcall(NPC.draw, fresh, 0, 0)
  check(spriteDraws == 0, "a follower made mid-flight is not drawn, even before the flight hides it")
  local untamed = setmetatable({ def = { sprite = "OWM_FOLLOWER_SLOT" }, cellX = 1, cellY = 1, px = 16, py = 16,
    sprite = { draw = function() spriteDraws = spriteDraws + 1 end } }, { __index = NPC })
  pcall(NPC.draw, untamed, 0, 0)
  check(spriteDraws == 0, "Untamed Tohjo's follower made mid-flight: not drawn either")
  F.abort("test")
  pcall(NPC.draw, fresh, 0, 0)
  check(spriteDraws == 1, "on the ground the same follower draws as ever (the check above is real)", spriteDraws)
end

-- ---- 14. the ride's draw: shadow, mount, rider seated and sunk ------------------------------
local log = H.recordGraphics()
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
for _ = 1, F.RISE_FRAMES + 2 do frame() end
local riderAt
p.sprite = nil
local realPose = PlayerCls.pose
local fakeSprite = { draw = function() end }
PlayerCls.pose = function(self)
  riderAt = { self.px, self.py, scissor = H.scissorNow() }
  return fakeSprite, self.px, self.py, "down", 0, false, false
end
-- the base draw reads pose(); stub it all the way down
local realDraw = PlayerCls.draw
local camX, camY = p.px - 72, p.py - 64
local okD, errD = pcall(PlayerCls.draw, p, camX, camY)
PlayerCls.pose = realPose
local ops = {}
for _, e in ipairs(log) do ops[#ops + 1] = e.op end
check(okD or tostring(errD):find("nil") ~= nil, "ride draws", errD)
local firstEllipse, firstDraw
for i, e in ipairs(log) do
  if e.op == "ellipse" and not firstEllipse then firstEllipse = i end
  if e.op == "draw" and not firstDraw then firstDraw = i end
end
check(firstEllipse and (not firstDraw or firstEllipse < firstDraw), "the shadow first (under the mount)",
  table.concat(ops, ","))
do
  -- the shadow sits up the landing cell, where the player's feet come down
  local e = firstEllipse and log[firstEllipse]
  local feet = p.py - camY + 16
  check(e and F.SHADOW_RISE >= 5 and math.abs(e.y - (feet - F.SHADOW_RISE)) < 1.01,
    "the shadow raised up the cell, where the player lands", e and (e.y .. " feet " .. feet))
end
check(#iconDraws > 0, "the mount drawn (party icon)")
check(riderAt ~= nil, "the rider drawn through the player's own draw")
if riderAt then
  local A = F.altitude()
  check(riderAt[2] < p.py - A, "the rider lifted above the mount's feet", riderAt[2] - p.py)
  check(riderAt.scissor ~= nil, "the rider clipped (sunk into its back)")
  if riderAt.scissor then
    local clipBottom = riderAt.scissor[2] + riderAt.scissor[4]
    local riderFeet = (riderAt[2] - camY) + 16
    check(clipBottom < riderFeet and riderFeet - clipBottom == 5, "rider's lowest 5 rows hidden", riderFeet - clipBottom)
  end
end
check(H.scissorNow() == nil, "scissor restored after the ride")
-- the bob: mount and rider rise and fall together, beat for beat
local samples = {}
for k = 1, 4 * 10 do
  frame()
  riderAt = nil
  PlayerCls.pose = function(self)
    riderAt = { self.px, self.py }
    return fakeSprite, self.px, self.py, "down", 0, false, false
  end
  pcall(PlayerCls.draw, p, camX, camY)
  PlayerCls.pose = realPose
  if riderAt then samples[#samples + 1] = { a = F.altitude(), ry = riderAt[2] - p.py, beat = F.state.art.beat } end
end
local gap, sameGap, sawBob = nil, true, false
for _, smp in ipairs(samples) do
  local g = smp.ry + smp.a
  if gap == nil then gap = g elseif g ~= gap then sameGap = false end
  if smp.beat == 1 then sawBob = true end
end
check(#samples > 20 and sameGap, "rider rides the mount pixel for pixel (no drift between them)")
check(sawBob, "the bob happens on the wing beat")
local beatAlt = {}
for _, smp in ipairs(samples) do beatAlt[smp.beat] = smp.a end
check(beatAlt[1] and beatAlt[0] and beatAlt[1] - beatAlt[0] == F.BOB, "one pixel up on the second wing frame")
check(p.px == math.floor(V.playerCenter() - 8 + 0.5), "player position restored after the draw")
_ = realDraw

-- ---- 15. perches: a whole roof cell, its edges, a save, taking off again -------------------
-- the engine's movement.collision chain, wired to the hooks the mod made
local Runtime = require("src.mods.Runtime")
local realWants, realCall = Runtime.wantsHook, Runtime.call
Runtime.wantsHook = function(name) return mod.hookFns[name] ~= nil end
Runtime.call = function(name, base, ...)
  local f = mod.hookFns[name]
  if f then return f(base, ...) end
  return base(...)
end
F.abort("test")
ow.onStepComplete = function() end   -- (the engine's arrival needs ROM data)
ow.checkTrainerSight = nil
-- roof cells: (5,5) and (6,5) whole (all four tiles in the ROOF group);
-- (7,5) has one roof tile only (part of a cell: never a perch)
local ROOF_TILE, PLAIN = 0x06, 0x00
local roofs = { ["5,5"] = "whole", ["6,5"] = "whole", ["7,5"] = "part" }
baseMap = newMap("ROUTE_1")
baseMap.isWalkableCell = function(_, x, y) return roofs[x .. "," .. y] == nil and not lake[x .. "," .. y] end
baseMap.tileAt = function(_, tx, ty)
  local kind = roofs[math.floor(tx / 2) .. "," .. math.floor(ty / 2)]
  if kind == "whole" then return ROOF_TILE end
  if kind == "part" then return (tx % 2 == 0 and ty % 2 == 0) and ROOF_TILE or PLAIN end
  return PLAIN
end
ow.map = baseMap
game.data.tilesets = {}
check(V.flightArm.perchKind(5, 5) == "roof", "a whole roof cell is a perch (the ROOF palette group)")
check(V.flightArm.perchKind(7, 5) == nil, "part of a roof in a cell is not")
check(V.flightArm.perchKind(3, 3) == nil, "plain ground is not a perch (it is just landable)")
-- the Pokemon League's roof (Indigo Plateau): drawn in ground colours, named
do
  local league = newMap("INDIGO_PLATEAU")
  league.def.tileset = "PLATEAU"
  league.isWalkableCell = function(_, x, y) return y > 1 end
  league.tileAt = function(_, tx, ty)
    if ty < 2 then return 0x03 end
    if ty < 4 then return tx < 4 and 0x0d or 0x0f end
    return 0x23
  end
  ow.map = league
  check(V.flightArm.perchKind(5, 0) == "roof", "the League's striped roof is a perch")
  check(V.flightArm.perchKind(3, 1) == nil, "its wall is not (walkable here, and not the roof's tiles)")
  local rock = newMap("ROUTE_23")
  rock.def.tileset = "PLATEAU"
  rock.isWalkableCell = function() return false end
  rock.tileAt = function() return 0x03 end
  ow.map = rock
  check(V.flightArm.perchKind(5, 0) == "top", "the same tile on Route 23 is its terrace top: a clifftop, no roof")
  -- the overworld's mesas (Route 9): the mountain texture and its rim are a
  -- clifftop; a lone post cap of the plateau is not
  local mesa = newMap("ROUTE_9")
  mesa.def.tileset = "OVERWORLD"
  mesa.isWalkableCell = function(_, x, y) return not (x >= 2 and x <= 4 and y >= 2 and y <= 4) end
  mesa.tileAt = function(_, tx, ty)
    local cx, cy = math.floor(tx / 2), math.floor(ty / 2)
    if cx >= 2 and cx <= 4 and cy >= 2 and cy <= 4 then
      if cx == 2 then return 0x27 end
      if cx == 4 then return 0x24 end
      return 0x11
    end
    return 0x2c
  end
  ow.map = mesa
  check(V.flightArm.perchKind(3, 3) == "top" and V.flightArm.perchKind(2, 2) == "top", "a mesa's top and rim are a clifftop")
  check(V.flightArm.perchKind(6, 3) == nil, "the ground beside it is not")
  local posts = newMap("INDIGO_PLATEAU")
  posts.def.tileset = "PLATEAU"
  posts.isWalkableCell = function(_, x, y) return not (x == 8 and y == 8) end
  posts.tileAt = function(_, tx, ty)
    if math.floor(tx / 2) == 8 and math.floor(ty / 2) == 8 then return ty % 2 == 0 and 0x20 or 0x2e end
    return 0x1b
  end
  ow.map = posts
  check(V.flightArm.perchKind(8, 8) == nil, "a lone post's cap is no clifftop")
  ow.map = baseMap
end
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
for _ = 1, F.RISE_FRAMES do frame() end
teleport(7 * 16 + 8, 5 * 16 + 8)
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
check(F.phase() == "air", "no landing on part of a roof")
for _ = 1, F.DIP_FRAMES + 2 do frame() end
teleport(5 * 16 + 8, 5 * 16 + 8)
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
for _ = 1, 60 do frame() end
check(mod.hookFns["movement.collision"] ~= nil, "on the roof: the edge rule joins the collision chain")
check(F.phase() == "idle" and F.perched() and F.state.perch.kind == "roof" and p.cellX == 5 and p.cellY == 5,
  "landed on the roof", p.cellX .. "," .. p.cellY)
check(mod.emitted[#mod.emitted].payload and mod.emitted[#mod.emitted].payload.perch == "roof", "landed event says roof")
check(OverworldState.checkTrainerSight(ow) == nil, "no trainer sees a perched player")
check(OverworldState.interact(ow) == nil, "nobody talked to from a roof")
-- walk east: onto the other whole roof cell, never off the edge
hold({ "right" })
for _ = 1, 120 do frame() end
hold({})
for _ = 1, 20 do frame() end
check(p.cellX == 6 and p.cellY == 5 and F.perched(), "walks the roof to its edge and stops there", p.cellX .. "," .. p.cellY)
hold({ "down" })
for _ = 1, 60 do frame() end
hold({})
for _ = 1, 20 do frame() end
check(p.cellY == 5 and F.perched(), "the roof's front edge holds too", p.cellX .. "," .. p.cellY)
-- a save on the roof records the nearest ground (loadable without this mod)
local seenS
local savedS = mod.hookFns["save.write"](function() seenS = { p.cellX, p.cellY }; return true end)
check(savedS == true and seenS and roofs[seenS[1] .. "," .. seenS[2]] == nil,
  "a save on a roof records the nearest ground", seenS and (seenS[1] .. "," .. seenS[2]))
mod.eventFns["save.writing"]()
check(p.cellX == 6 and p.cellY == 5 and F.perched(), "and the player is back on the roof after it")
-- ground moves set aside on the roof; FLY takes off again
local onRoof = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
local surfRow = false
for _, r in ipairs(onRoof) do if r.action == "surf" then surfRow = true end end
check(not surfRow and onRoof[1].onSelect ~= nil, "on a roof: SURF set aside, FLY asks again")
fly(onRoof)
check(F.phase() == "rise" and not F.perched(), "takes off from the roof")
check(mod.hookFns["movement.collision"] == nil, "the edge rule leaves the walk's collision chain off the roof")
for _ = 1, F.RISE_FRAMES do frame() end
-- WALL WALK: walked off the roof, the perch ends
teleport(6 * 16 + 8, 5 * 16 + 8)
inp.pressedNow = { b = true }; frame(); inp:clearPresses()
for _ = 1, 60 do frame() end
check(F.perched(), "back on the roof")
others.GameShark = { exports = { list = function() return { { effect = "walk", enabled = true } } end } }
hold({ "down" })
for _ = 1, 60 do frame() end
hold({})
for _ = 1, 20 do frame() end
check(p.cellY > 5 and not F.perched(), "WALL WALK: off the roof, the perch over", p.cellX .. "," .. p.cellY)
others.GameShark = nil
Runtime.wantsHook, Runtime.call = realWants, realCall

-- ---- 16. the surf ride: the Pokemon you surf on, under you, part in the water ----------------
do
  F.abort("test")
  F.state.perch = nil
  lake = {}
  for y = 8, 12 do for x = 8, 14 do lake[x .. "," .. y] = true end end
  ow.map = newMap("ROUTE_1")
  stackStates = { ow }
  local lapras = { species = "LAPRAS", level = 30, moves = { { id = "SURF" } }, hp = 90, stats = { hp = 90 } }
  local seel = { species = "SEEL", level = 30, moves = { { id = "SURF" } }, hp = 90, stats = { hp = 90 } }
  game.save.party = { mon, lapras, seel }
  Game.save = game.save
  OverworldState._setGameForTest(Game)
  p.cellX, p.cellY, p.px, p.py, p.moving = 10, 10, 160, 160, false
  p.surfing, p.hopFrames, p.fishing = true, nil, nil
  frame()
  check(F.surfRiding() and F.state.surf.mon == lapras, "surfing: the ride is the game's own surfer (LAPRAS)",
    F.state.surf.mon and F.state.surf.mon.species)
  check(F.state.surf.art ~= nil, "its art resolved (the same sources as a flight)")
  -- (1.3.4) on the water a follower comes along only if it knows SURF or
  -- can be taught it, and isn't the one under you
  check(F.followersAway(), "surfing: a follower that can't learn SURF is put away")
  game.save.party = { seel, lapras, mon }     -- LAPRAS picked for the ride
  p.surfing = false
  frame()
  Game.save.party = { seel, lapras, mon }
  F.submenu(game, { { label = "SURF", action = "surf", move = "SURF" } }, lapras, {})
  p.surfing = true
  frame()
  if F.state.surf.mon == lapras then
    check(not F.followersAway(), "surfing on LAPRAS, SEEL leading: SEEL knows SURF and follows")
  end
  local pidgeyDef = game.data.pokemon and game.data.pokemon[mon.species]
  if pidgeyDef then
    local keep = pidgeyDef.tmhm
    pidgeyDef.tmhm = { "SURF" }
    check(F.canSurfMon(mon), "a species that can be taught SURF counts")
    pidgeyDef.tmhm = { "FLY" }
    check(not F.canSurfMon(mon), "one that can't be doesn't")
    pidgeyDef.tmhm = keep
  end
  check(F.canSurfMon(seel) and not F.canSurfMon({ species = "SEEL", egg = true }), "knowing SURF counts, an egg never")
  -- surfing on the follower's own Pokemon (the lead, no follower mod): it is
  -- under the player, so it doesn't follow too
  game.save.party = { lapras, seel }
  p.surfing = false
  frame()
  p.surfing = true
  frame()
  check(F.surfRiding() and F.state.surf.mon == lapras and F.followersAway(),
    "surfing on the follower's own Pokemon: the follower out of sight")
  do
    local NPC = require("src.world.NPC")
    local n = 0
    local fol = setmetatable({ pikachuFollower = true, cellX = 9, cellY = 10, px = 144, py = 160, facing = "down",
      sprite = { draw = function() n = n + 1 end } }, { __index = NPC })
    pcall(NPC.draw, fol, 0, 0)
    check(n == 0, "the follower isn't drawn while it is the one surfed on")
    p.surfing = false
    frame()
    check(not F.followersAway(), "ashore: the follower is back")
  end
  game.save.party = { mon, lapras, seel }
  p.surfing = true
  frame()
  -- picked from the party menu: SEEL's SURF row
  p.surfing = false
  frame()
  check(not F.surfRiding() and F.state.surf.mon == nil, "off the water: no ride")
  submenu(function(_, items) return items end, game, vanilla, seel, { battle = false })
  p.surfing = true
  frame()
  check(F.surfRiding() and F.state.surf.mon == seel, "SURF picked on SEEL's menu: SEEL carries",
    F.state.surf.mon and F.state.surf.mon.species)
  -- SEEL's menu opened, then another with no SURF row: the pick is forgotten
  p.surfing = false
  frame()
  submenu(function(_, items) return items end, game, vanilla, seel, { battle = false })
  submenu(function(_, items) return items end, game, { { label = "STATS", action = "stats" } }, mon,
    { battle = false })
  p.surfing = true
  frame()
  check(F.state.surf.mon == lapras, "a later menu with no SURF row forgets the pick: the game's own surfer",
    F.state.surf.mon and F.state.surf.mon.species)
  -- and a pick is used once
  p.surfing = false
  frame()
  submenu(function(_, items) return items end, game, vanilla, seel, { battle = false })
  p.surfing = true
  frame()
  p.surfing = false
  frame()
  p.surfing = true
  frame()
  check(F.state.surf.mon == lapras, "one surf per pick: the next is the game's own surfer again")
  p.surfing = false
  frame()
  -- a surf with no Pokemon to draw (none in the party knows SURF): the game's
  -- sprite; the next surf with one looks again
  game.save.party = { mon }
  p.surfing = true
  frame()
  check(not F.surfRiding() and F.state.surf.mon == nil, "no surfer in the party: the game's own sprite")
  p.surfing = false
  frame()
  game.save.party = { mon, lapras, seel }
  p.surfing = true
  frame()
  check(F.surfRiding() and F.state.surf.mon == lapras, "the next surf, with a surfer, rides again",
    F.state.surf.mon and F.state.surf.mon.species)
  p.surfing = false
  frame()
  submenu(function(_, items) return items end, game, vanilla, seel, { battle = false })
  p.surfing = true
  frame()
  -- the draw: the mount (its icon here) cut at the water line, the player on
  -- foot and standing on its back, clipped into it
  local icons, poses = {}, {}
  local drawIcon = PartyMenu.drawIcon
  PartyMenu.drawIcon = function(_, m, x, y) icons[#icons + 1] = { species = m.species, scissor = H.scissorNow() } end
  local realPose = PlayerCls.pose
  local fake = { draw = function() end }
  PlayerCls.pose = function(self)
    poses[#poses + 1] = { surfing = self.surfing, phase = self:walkPhase(), py = self.py, scissor = H.scissorNow() }
    return fake, self.px, self.py, "down", 0, false, false
  end
  local camX, camY = p.px - 72, p.py - 64
  pcall(PlayerCls.draw, p, camX, camY)
  PlayerCls.pose = realPose
  PartyMenu.drawIcon = drawIcon
  check(#icons > 0 and icons[#icons].species == "SEEL" and icons[#icons].scissor ~= nil,
    "the mount drawn, cut at the water line")
  if icons[1] and icons[1].scissor then
    local cut = icons[1].scissor[2] + icons[1].scissor[4]
    check(cut == (p.py - camY) + 16 - F.SURF_WATERLINE, "the water line a few px above the tile's bottom", cut)
  end
  local r = poses[#poses]
  check(r and r.surfing == false and r.phase == 0, "the player drawn on foot, standing (not the surf sprite)")
  check(r and r.py < p.py and r.scissor ~= nil, "seated on its back, clipped into it", r and (r.py - p.py))
  check(p.surfing == true and rawget(p, "walkPhase") == nil, "the surf state put back after the draw")
  -- SURF RIDE off: the game's own surf sprite
  opts.surf = false
  frame()
  check(not F.surfRiding(), "SURF RIDE off: no ride")
  poses = {}
  PlayerCls.pose = function(self)
    poses[#poses + 1] = { surfing = self.surfing }
    return fake, self.px, self.py, "down", 0, false, false
  end
  pcall(PlayerCls.draw, p, camX, camY)
  PlayerCls.pose = realPose
  check(poses[1] and poses[1].surfing == true and #poses == 1, "SURF RIDE off: the game's surf sprite, as ever")
  opts.surf = nil
  -- landing on the water from a flight: the game's own surfer (the first
  -- that knows SURF), never a party lead that can't (HAUNTER)
  p.surfing = false
  frame()
  local haunter = { species = "HAUNTER", level = 30, moves = { { id = "LICK" } }, hp = 90, stats = { hp = 90 } }
  game.save.party = { haunter, seel, lapras }
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  teleport(11 * 16 + 8, 10 * 16 + 8)
  frame()
  inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and p.surfing == true, "landed on the water, surfing")
  check(F.surfRiding() and F.state.surf.mon == seel, "from a flight: the game's surfer carries (SEEL, not HAUNTER)",
    F.state.surf.mon and F.state.surf.mon.species)
  -- FLIGHT off: no flight, no water landing from one
  opts.flight = false
  local off = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  check(off[1].action == "fly", "FLIGHT off: FLY is the game's own")
  opts.flight = true
  p.surfing = false
  frame()
end

-- ---- WoobOS's modern party menu: the question in its window, never on black ----------------
do
  F.abort("test")
  p.surfing = false
  local realTB = package.loaded["src.render.TextBox"]
  package.loaded["src.render.TextBox"] = { new = function(_, text, onDone, o)
    return { woobGhost = true, text = text, onDone = onDone, choice = o and o.choice }
  end }
  local carrier = { isOpaque = true, woobOsMenu = true }
  local host = setmetatable({ woobOs = 2, isOpaque = true }, { __index = function(_, k) return carrier[k] end })
  local function woobUp() stackStates = { ow, { start = true }, carrier, host } end
  local function reply(yes) table.remove(stackStates).choice(yes) end
  woobUp()
  flyRows[1].onSelect(mon, game)
  local q = stackStates[#stackStates]
  check(q and q.woobGhost and q.text == F.ASK_FLIGHT and #stackStates == 5,
    "WoobOS: FLIGHT asked through the game's text box (its window takes it), no menu over black")
  reply(false)
  check(stackStates[#stackStates].text == F.ASK_MAP, "WoobOS: NO, then the MAP asked")
  reply(false)
  check(F.phase() == "idle" and stackStates[#stackStates] == host, "WoobOS: NO twice: back to its party menu")
  -- MAP: its menus closed, then the town map over the field
  local flewTo
  ow.flyTo = function(_, id) flewTo = id end
  local n = #screensPushed
  flyRows[1].onSelect(mon, game)
  reply(false)
  reply(true)
  local tm = screensPushed[#screensPushed]
  check(#screensPushed == n + 1 and tm.name == "TownMap" and #stackStates == 1 and stackStates[1] == ow,
    "WoobOS: MAP: its menus closed, the town map opens", #stackStates)
  stackStates[#stackStates + 1] = { fly = true }
  tm.opts.onFly("VIRIDIAN_CITY")
  check(flewTo == "VIRIDIAN_CITY" and #stackStates == 1 and stackStates[1] == ow,
    "WoobOS: the town map closed, the field kept, the game's Fly departs")
  ow.flyTo = nil
  -- FLIGHT
  woobUp()
  flyRows[1].onSelect(mon, game)
  reply(true)
  check(F.phase() == "rise" and #stackStates == 1 and stackStates[1] == ow, "WoobOS: FLIGHT takes off, menus closed")
  F.abort("test")
  package.loaded["src.render.TextBox"] = realTB
  stackStates = { ow }
end

-- ---- 1.2.0: Absolute Peak -- Silph Co.'s roof on the real Saffron City ---------------------
-- (tests/peak_data.lua: Red / Blue / Yellow's own tiles; the roof is found by
-- the engine's own ROOF palette group, nothing named)
do
  F.abort("test")
  local D = dofile(dir .. "/tests/peak_data.lua").SaffronCity_RB
  local saf = { id = "SAFFRON_CITY", def = { tileset = "OVERWORLD" } }
  function saf:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < D.W and cy < D.H end
  function saf:isWalkableCell(cx, cy) return D.walk:sub(cy * D.W + cx + 1, cy * D.W + cx + 1) == "1" end
  function saf:isWaterCell() return false end
  function saf:tileAt(tx, ty)
    local i = ty * D.W * 2 + tx
    return tonumber(D.tiles:sub(i * 2 + 1, i * 2 + 2), 16)
  end
  function saf:cellTile(cx, cy) return self:tileAt(cx * 2, cy * 2 + 1) end
  local before = ow.map
  ow.map = saf
  local all = true
  for y = 10, 11 do
    for x = 16, 23 do
      if V.flightArm.perchKind(x, y) ~= "roof" then all = false end
    end
  end
  check(all, "Red / Blue / Yellow: all 16 cells of Silph Co.'s roof are roof perches")
  check(V.flightArm.perchKind(16, 12) == nil and V.flightArm.perchKind(20, 15) == nil,
    "its face of windows is not")
  local Ach = V.require("achievements")
  V.ach = Ach
  local h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  check(Ach.family() == "gen1", "the family is Gen 1")
  Ach.on("flight_landed", { reason = "perched", x = 20, y = 10, perch = "roof" })
  check(h.unlocks.absolute_peak and h.unlocks.get_down, "landing on Silph Co.'s roof: Absolute Peak (and a rooftop)")
  check(h.progress.rooftop_regular == 1, "one roof", h.progress.rooftop_regular)
  Ach.on("flight_landed", { reason = "perched", x = 16, y = 11, perch = "roof" })
  check(h.progress.rooftop_regular == 1, "the same roof, landed on again, is still one roof")
  -- the Mart's roof beside it (24-25 x 8-9): another roof, no peak
  check(V.flightArm.perchKind(24, 8) == "roof", "the Mart's roof is a roof perch")
  h.unlocks.absolute_peak = nil
  Ach.on("flight_landed", { reason = "perched", x = 24, y = 8, perch = "roof" })
  check(not h.unlocks.absolute_peak and h.progress.rooftop_regular == 2, "the Mart: a second roof, not the peak")
  local defs = Ach.definitions("gen1")
  local peakDef
  for _, d in ipairs(defs) do if d.id == "absolute_peak" then peakDef = d end end
  check(peakDef and peakDef.description == "Land on the Silph Co. Tower.", "its text on Gen 1", peakDef and peakDef.description)
  -- the whole way, through the real flight: FLY, FLIGHT, over Silph Co., B
  h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  stackStates = { ow }
  F.abort("test")
  teleport(20 * 16 + 8, 14 * 16 + 8)
  local r2 = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(r2)
  for _ = 1, F.RISE_FRAMES do frame() end
  check(F.phase() == "air", "Saffron: in the air")
  teleport(20 * 16 + 8, 10 * 16 + 8)
  inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  for _ = 1, 60 do frame() end
  check(F.perched() and F.state.perch.kind == "roof" and p.cellX == 20 and p.cellY == 10,
    "landed on Silph Co.'s roof", p.cellX .. "," .. p.cellY)
  check(h.unlocks.absolute_peak and h.unlocks.get_down, "the flight's own landing told the achievements: Absolute Peak")
  F.endPerch("test")
  -- the game's own FLY (the MAP choice, or FLY in the air): the arm's
  -- OverworldState:flyTo wrapper tells the achievements as it sets off,
  -- since no seam runs while FLY's fade and bird play
  h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  local realInner = rawget(OverworldState, "flyTo")
  pcall(OverworldState.flyTo, ow, "CERULEAN_CITY")
  Ach.mapEntered({ mapId = "CERULEAN_CITY", via = "fly" })
  check(h.progress.town_map_tourist == 1, "Gen 1: FLY to Cerulean City counts for Town Map Tourist",
    h.progress.town_map_tourist)
  Ach.mapEntered({ mapId = "PEWTER_CITY", via = "warp" })
  check(h.progress.town_map_tourist == 1, "Gen 1: a town walked into after it doesn't")
  ow.map = before
  V.ach = nil
end

-- ---- RIDE's arm (1.2.1): the Pokedex height, FLY, the field's own menu ------------
do
  local A = V.flightArm
  game.data.pokemon.ONIX = { name = "ONIX", dex = 95, dexEntry = { heightFt = 28, heightIn = 10 } }
  game.data.pokemon.ABRA = { name = "ABRA", dex = 63, dexEntry = { heightFt = 2, heightIn = 11 } }
  check(A.dexHeightIn({ species = "ONIX" }) == 346 and A.national({ species = "ONIX" }) == 95, "gen1: Onix's Pokedex height and number")
  check(A.dexHeightIn({ species = "ABRA" }) == 35, "gen1: Abra's, 2'11\"")
  check(A.dexHeightIn({ species = "PIDGEOT" }) == nil, "gen1: no entry: nothing")
  check(A.canFly(mon) == true and A.canFly({ species = "ONIX", moves = {} }) == false, "gen1: FLY known, or not")
  check(type(A.fieldIdle()) == "boolean", "gen1: field idle answers")
  local okC, opened = pcall(A.fieldChoice, { "Fly", "Ride", "Cancel" }, function() end)
  check(okC and opened == true, "gen1: the game's own list menu opens", opened)
  check(type(A.biking()) == "boolean" and type(A.surfing()) == "boolean", "gen1: bike / surf answer")
end

-- ---- 1.3.0: who can carry the player in FLIGHT (the party menu's rule) and on the water
do
  local A = V.flightArm
  local Runtime = require("src.mods.Runtime")
  local realWants, realCall = Runtime.wantsHook, Runtime.call
  local grant = false
  Runtime.wantsHook = function(name) if name == "fieldmove.eligibility" then return grant end return realWants(name) end
  Runtime.call = function(name, vanilla, ...)
    if name == "fieldmove.eligibility" then
      local _, ctx = ...
      return ctx.party[1]          -- a mod's HM-without-teaching: anyone it's asked about
    end
    return realCall(name, vanilla, ...)
  end
  game.data.pokemon.FEAROW = { name = "FEAROW", dex = 22, tmhm = { "FLY" } }
  game.data.pokemon.RATTATA = { name = "RATTATA", dex = 19, tmhm = {} }
  game.data.pokemon.PIDGEY = { name = "PIDGEY", dex = 16, tmhm = { "FLY" } }
  local fearow = { species = "FEAROW", moves = {}, hp = 50 }
  local rattata = { species = "RATTATA", moves = {}, hp = 50 }
  local pidgey = { species = "PIDGEY", moves = { { id = "FLY" } }, hp = 30 }
  check(F.canCarryFly(mon) == true, "knows FLY, 4'11\": carries")
  local ok, why = F.canCarryFly(fearow)
  check(not ok and why == "move", "no FLY and no mod granting it: no", why)
  grant = true
  check(A.canFly(fearow) == "mod" and F.canCarryFly(fearow) == true, "a mod grants FLY, and Fearow can learn it: carries")
  ok, why = F.canCarryFly(rattata)
  check(not ok and why == "learn", "a mod grants FLY, but Rattata can't learn it: no", why)
  grant = false
  ok, why = F.canCarryFly(pidgey)
  check(not ok and why == "small", "Pidgey knows FLY but is 1'00\": no", why)
  check(F.canCarryFly(rattata, true) == false, "a FLY row shown for a non-learner (a mod's menu): still no")
  -- its party menu row: FLIGHT for the carrier, the game's own FLY for Pidgey
  local submenu = mod.hookFns["ui.party.submenu"]
  local function flyRowOf(m)
    local rows = submenu(function(_, items) return items end, game, { { id = "FLY", label = "FLY", move = "FLY" } }, m, { battle = false })
    return rows[1]
  end
  local carrier, small = flyRowOf(mon), flyRowOf(pidgey)
  check(carrier ~= nil and carrier.onSelect ~= nil and small == nil,
    "the party menu: FLIGHT for Pidgeot; TRUE SPECIES: no FLY row at all for Pidgey")
  opts.trueSpecies = false
  local small2 = flyRowOf(pidgey)
  check(small2 ~= nil and small2.onSelect ~= nil and F.canCarryFly(pidgey) == true,
    "TRUE SPECIES off: Pidgey's FLY is back, and carries the player in FLIGHT")
  opts.trueSpecies = nil
  -- the game's own FLY / SURF users (fieldmove.eligibility): never a small one
  local fearow2 = { species = "FEAROW", moves = { { id = "FLY" } }, hp = 50 }
  check(F.eligible(pidgey, "FLY", { party = { pidgey, fearow2 } }) == fearow2,
    "the game's FLY user: Pidgey passed over for Fearow, who knows FLY too")
  check(F.eligible(pidgey, "FLY", { party = { pidgey } }) == nil, "...and nobody, when only Pidgey knows it")
  check(F.eligible(mon, "FLY", { party = { mon } }) == mon, "Pidgeot: itself")
  -- on the water: under 2 feet, the game's own surf sprite
  check(F.bigEnough({ species = "PIDGEOT" }, "surf") == true, "Pidgeot can carry on the water")
  game.data.pokemon.HORSEA = { name = "HORSEA", dex = 116 }
  check(F.bigEnough({ species = "HORSEA" }, "surf") == false, "Horsea (1'04\") can't")
  check(F.bigEnough({ species = "NOBODY" }, "surf") == true, "nothing known of it: as before (it carries)")
  Runtime.wantsHook, Runtime.call = realWants, realCall
end

H.report("flight_gen1")
