-- FLIGHT on Gen 3 (Ruby / Sapphire / Emerald / FireRed / LeafGreen): the
-- real Free Roam arm around the real game3 Player.update, the real FLY gate
-- (field_moves.lua), the real Follower; collision and the map stubbed.
-- Mount art through Wilds of Hoenn's, Untamed Advanced's and the engine
-- icon's real shapes.
--   luajit flight_gen3.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check

-- ---- the map: 20 x 20 with a lake; ROUTE_2 joined on the east -------------------
local lake = {}
for y = 8, 12 do for x = 8, 14 do lake[x .. "," .. y] = true end end
local MapMod = require("src.core.game3.map")
MapMod.current = "ROUTE_1"
local FM = require("src.core.game3.field_moves")
local mapType = FM.MAP_TYPES.ROUTE
MapMod.currentDef = function() return { mapType = mapType } end
local Collision = require("src.core.game3.collision")
Collision.inBounds = function(cx, cy) return cx >= 0 and cy >= 0 and cx < 20 and cy < 20 end
Collision.isWalkable = function(cx, cy) return not lake[cx .. "," .. cy] end
Collision.isWater = function(cx, cy) return lake[cx .. "," .. cy] == true end
local behaviours = {}      -- metatile behaviour per cell (0 = plain ground)
Collision.behavior = function(cx, cy) return behaviours[cx .. "," .. cy] or 0 end
Collision.canEnter = function() return true end
local conns = {}
local backWest = false      -- ROUTE_2's west connection back to ROUTE_1
Collision.scriptConnection = function(_, fx, fy, d)
  if backWest and MapMod.current == "ROUTE_2" and d == "left" then
    conns[#conns + 1] = { fx, fy, d }
    MapMod.current = "ROUTE_1"
    local P = require("src.core.game3.player")
    P.cellX, P.cellY = 20, fy
    P.px, P.py = P.cellX * 16, P.cellY * 16
    P.targetX, P.targetY = P.cellX, P.cellY
    return 19, fy
  end
  if MapMod.current == "ROUTE_2" and d == "down" then
    -- ROUTE_2's own south connection: taking it from the parked cell is the bug
    conns[#conns + 1] = { fx, fy, d }
    MapMod.current = "ROUTE_3"
    return fx, 0
  end
  if MapMod.current ~= "ROUTE_1" or d ~= "right" or fx ~= 19 then return nil end
  conns[#conns + 1] = { fx, fy, d }
  MapMod.current = "ROUTE_2"
  local P = require("src.core.game3.player")
  P.cellX, P.cellY = -1, fy
  P.px, P.py = P.cellX * 16, P.cellY * 16
  P.targetX, P.targetY = P.cellX, P.cellY
  return 0, fy
end

-- ROM text (no ROM in a headless run): the key itself
local RT3 = require("src.core.game3.rom_text")
RT3.ascii = function(k) return "TXT_" .. tostring(k) end
RT3.plain = function(k) return "TXT_" .. tostring(k) end

-- ---- the player's draw: recorded ----------------------------------------------
local OwSprites = require("src.core.game3.ow_sprites")
local riderDraws = {}
OwSprites.ready = function() return true end
OwSprites.draw = function(id, px, py, _, _, _, phase, flip)
  riderDraws[#riderDraws + 1] = { px, py, H.scissorNow(), id = id, phase = phase, flip = flip }
  return true
end
local FieldEffects = require("src.core.game3.field_effects")
local flyActive = false
FieldEffects.flyActive = function() return flyActive end

-- ---- party menu stand-ins ------------------------------------------------------------
local PartyMenu = require("src.ui.game3.party_menu")
local menu = { closed = 0, messages = {} }
PartyMenu.close = function() menu.closed = menu.closed + 1 end
PartyMenu.isOpen = function() return true end
PartyMenu.showMessage = function(t) menu.messages[#menu.messages + 1] = "badge:" .. tostring(t) end
PartyMenu.showStdMessage = function(t) menu.messages[#menu.messages + 1] = "std:" .. tostring(t) end
local badges = {}
PartyMenu._session = { flags = badges, party = {} }
local Audio = require("src.core.game3.audio")
local cries = {}
Audio.playCry = function(s) cries[#cries + 1] = s end
Audio.playSe = function() end

-- ---- follower mods by their real export shapes ------------------------------------------
local wohDraws, wohMade = {}, 0
-- its PMD renderer: a "fly" sheet for Pidgeot (18) and Lapras-likes that
-- can swim (canSwim: the walk sheet has a waterline), as its bake gives them
local pmdFly = { [18] = true }
local pmdSwims = { [131] = true }
local function pmdRenderer(dex)
  return { isPmd = true, dex = dex, clock = 0, info = { walk = {}, fly = pmdFly[dex] and {} or nil },
    canSwim = function() return pmdSwims[dex] == true end,
    advanceAs = function(self, anim, _, fallback)
      if not self.info[anim] then anim = fallback end
      self.anim = anim; self.clock = self.clock + 1
    end,
    headLift = function() return 30 end,
    draw = function(self, x, y, camX, camY, facing)
      wohDraws[#wohDraws + 1] = { x = x, y = y, camX = camX, facing = facing, anim = self.anim,
        swimming = self.swimming, scissor = H.scissorNow() }
    end }
end
local FlyMountCls = {}
FlyMountCls.__index = FlyMountCls
function FlyMountCls.new(m, deps) return setmetatable({ mod = m, deps = deps or {} }, FlyMountCls) end
function FlyMountCls:_renderer()
  wohMade = wohMade + 1
  local party = self.deps.partyMons and self.deps.partyMons() or {}
  local mon = self.chosen
  check(self.deps.knows and self.deps.knows(mon) == true, "WoH: the chosen Pokemon always carries")
  check(party[1] == mon, "WoH: its own party list is just the chosen Pokemon")
  -- WoH's stand-in for art with no flight: Pidgeot (18)
  local sp = tonumber(mon.species)
  self.key = (sp == 383 or sp == 384) and 18 or sp
  self.renderer = pmdRenderer(self.key)
  return self.renderer
end
function FlyMountCls:seatOffset() return nil end
local others = { wilds_of_hoenn = { exports = { flyMount = FlyMountCls.new("woh", {}) } } }

local uaDraws = {}
local uaActor = { active = true, cellX = 1, cellY = 1, px = 16, py = 16,
  draw = function() uaDraws[#uaDraws + 1] = "follower" end }
local uaEngine = {
  FOLLOWER = uaActor,
  monInfo = function(mon) return tonumber(mon.species), false, false end,
  Gfx = { sheetFor = function(nat) return nat + 1, 7 end,
    draw = function(sheet, frame, flip, row, sx, sy) uaDraws[#uaDraws + 1] = { sheet, frame, flip, row, sx, sy } end },
  Data = { ATLAS = { sheets = setmetatable({}, { __index = function(_, i) return (i % 6 == 4) and 32 or 0 end }),
    asym = {} } },
  Owe = { trigger = function() uaDraws[#uaDraws + 1] = "battle" end },
}

-- the running game (a stand-in): its SELECT item handler
local selects = 0
package.loaded["src.core.Game3"] = { _handleRegisteredItem = function() selects = selects + 1 end }

-- ---- the mod --------------------------------------------------------------------------------
local opts = { enabled = true, analog = true, diagonals = true, follower = "free", flight = true }
local mod = H.newMod("Free-Roam", opts, others)
local V = H.newV(dir, mod, opts, 3)
V.flight = V.require("flight")
local arm = V.require("gen3")
arm.install(V)
V.flight.install()
local F = V.flight
check(V.flightArm ~= nil, "gen3 adapter handed over")
local Player = require("src.core.game3.player")
local GenFollower = require("src.world.game3.Follower")
local TrainerSight = require("src.core.game3.trainer_sight")
local Field = require("src.core.game3.field")

Player.cellX, Player.cellY, Player.px, Player.py = 3, 3, 48, 48
Player.facing, Player.moving, Player.turnTimer = "down", false, 0
Player.oamPriority, Player.fixedPriority, Player.subpriority = 2, false, 0
local inp = H.newInput()
local game = { input = inp, data = {} }
-- the real field gates, all open
Field.locked = false
local function frame() Player.update(game, inp); inp:clearPresses() end
local function hold(keys) inp.held = {}; for _, k in ipairs(keys) do inp.held[k] = true end end
local function teleport(x, z) F.state.x, F.state.z = x, z; V.flightArm.write(x, z, F.state.facing) end
frame()

local mon = { species = 18, level = 36, moves = { { id = 19 } }, hp = 99, maxHp = 99 }
local submenu = mod.hookFns["ui.party.submenu"]
local vanilla = { { label = "FLY", action = "FLY" }, { label = "SURF", action = "SURF" },
  { label = "SUMMARY", action = "SUMMARY" }, { label = "CANCEL", action = "CANCEL" } }
local rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
check(rows[1].onSelect and rows[1].action == nil and rows[1].label == "FLY", "FLY row taken over (a callback row)")
check(rows[3].action == "SUMMARY" and rows[2].action == "SURF", "other rows untouched")
local qol = submenu(function(_, items) return items end, game, { { move = "FLY" } }, mon, { battle = false })
check(qol[1].onSelect and qol[1].label == "FLY", "QoL Comp's { move = FLY } row taken over")

-- the game's own FLY (MAP): recorded
local executed = {}
Field.executeFieldMove = function(res) executed[#executed + 1] = res end
local Choice = require("src.ui.game3.choice")
-- the party menu's own input, one key at a time
local function press(k)
  PartyMenu._party = PartyMenu._party or { mon }   -- the menu's own party (one mon at least)
  PartyMenu.handleInput({ wasPressed = function(_, key) return key == k end, isDown = function() return false end })
end
local function asking() return PartyMenu.mode == "yesno" end
-- answer the prompt over the party menu (its yes / no window, rows FLIGHT
-- and MAP): 1 FLIGHT, 2 MAP, nil = B; the field's multichoice box if no
-- party menu was open
local function answer(i)
  if asking() then
    if i == nil then press("b") else
      if i == 2 then press("down") end
      press("a")
    end
    return
  end
  if i then Choice.autoPick(i - 1) else Choice.cancel() end
end
local function fly(r) r[1].onSelect(mon, game); answer(1) end

-- ---- the gate: Thunder / Feather badge, then outdoors -------------------------------------------
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and menu.messages[#menu.messages] and menu.messages[#menu.messages]:find("^badge:"),
  "no badge: the game's badge message", menu.messages[#menu.messages])
badges[FM.BADGE_FLAGS.FLY] = true
mapType = FM.MAP_TYPES.INDOOR or 8
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and menu.messages[#menu.messages]:find("^std:"), "indoors: can't use here")
mapType = FM.MAP_TYPES.ROUTE
-- diving: the game's own FLY straight away, no prompt
Player.underwater = true
rows[1].onSelect(mon, game)
check(#executed == 1 and executed[1].action == "fly" and not asking() and F.phase() == "idle",
  "diving: the game's own FLY, no prompt")
Player.underwater = false
-- surfing: the question, and FLIGHT takes off from the Pokemon's back
Player.surfing = true
rows[1].onSelect(mon, game)
check(asking(), "surfing: FLY still asks FLIGHT or MAP")
answer(1)
check(F.phase() == "rise" and Player.surfing == false, "surfing: FLIGHT takes off, the surf blob gone")
F.abort("test")
-- the prompt: over the party menu, in its own two-row window (FLIGHT / MAP)
local closedBefore = menu.closed
rows[1].onSelect(mon, game)
check(asking() and not Choice.isOpen() and menu.closed == closedBefore,
  "FLY asks FLIGHT or MAP over the party menu (it stays open; no field box)")
check(PartyMenu._yesNoCursor == 1 and PartyMenu._yesNoPrompt == F.PROMPT_TEXT, "FLIGHT first, the question above")
do
  -- its two rows read FLIGHT and MAP while it asks, and the game's YES / NO after
  local RomText = require("src.core.game3.rom_text")
  local plain = RomText.plain
  local seen = {}
  local FrlgFont = require("src.ui.game3.frlg_font")
  local fdraw, wasOpen = FrlgFont.draw, PartyMenu.open
  local drawn = {}
  FrlgFont.draw = function(t, ...) drawn[#drawn + 1] = tostring(t); return fdraw(t, ...) end
  local party = PartyMenu._party
  PartyMenu.open, PartyMenu._party = true, {}     -- (no slots: no ROM to name them)
  local okD, errD = pcall(PartyMenu.draw)
  PartyMenu.open, PartyMenu._party = wasOpen, party
  FrlgFont.draw = fdraw
  local text = table.concat(drawn, "|")
  check(text:find("FLIGHT", 1, true) and text:find("MAP", 1, true), "its rows read FLIGHT and MAP",
    (okD and "" or tostring(errD) .. " ") .. text)
  check(RomText.plain == plain and #seen == 0, "the ROM's own labels put back after the draw")
end
answer(nil)
check(not asking() and PartyMenu.mode == "list" and F.phase() == "idle" and #executed == 1,
  "B: back to the party list, nothing happens")
do
  -- the question left up when something else takes the window: the party
  -- menu's own next yes / no keeps its own labels
  rows[1].onSelect(mon, game)
  local theirs = false
  PartyMenu.showYesNo("Forget a move?", function() theirs = true end)
  local FrlgFont = require("src.ui.game3.frlg_font")
  local fdraw, wasOpen, party = FrlgFont.draw, PartyMenu.open, PartyMenu._party
  local drawn = {}
  FrlgFont.draw = function(t, ...) drawn[#drawn + 1] = tostring(t); return fdraw(t, ...) end
  PartyMenu.open, PartyMenu._party = true, {}
  pcall(PartyMenu.draw)
  PartyMenu.open, PartyMenu._party = wasOpen, party
  FrlgFont.draw = fdraw
  local text = table.concat(drawn, "|")
  check(not text:find("FLIGHT", 1, true), "another yes / no in the party menu keeps its own labels", text)
  press("b")
  check(theirs and F.phase() == "idle", "and its own answer goes to it")
  PartyMenu.mode = "list"
end
rows[1].onSelect(mon, game)
answer(2)
check(#executed == 2 and executed[2].action == "fly" and F.phase() == "idle", "MAP: the game's own FLY (region map)")
Player.biking = true
menu.closed = 0
rows[1].onSelect(mon, game)
answer(1)
check(F.phase() == "rise", "FLIGHT: takeoff", F.phase())
check(menu.closed >= 1, "party menu closed")
check(Player.biking == false, "off the bicycle")
check(Player.oamPriority == 1 and Player.fixedPriority == true and Player.subpriority == 1,
  "drawn over roofs and trees while flying")
check(cries[#cries] == 18, "the mount cries")
check(F.state.art and F.state.art.source == "wilds_of_hoenn" and F.state.art.style == "pmd",
  "Wilds of Hoenn's PMD art carries", F.state.art and F.state.art.source)
for _ = 1, F.RISE_FRAMES do frame() end
check(F.phase() == "air", "airborne", F.phase())

-- ---- motion: the stick's 360 ----------------------------------------------------------------------
inp.stickAxis = { x = math.cos(math.rad(300)), y = math.sin(math.rad(300)) }
local x0, z0 = V.flightArm.center()
for _ = 1, 20 do frame() end
local x1, z1 = V.flightArm.center()
local ang = math.deg(math.atan2(z1 - z0, x1 - x0)) % 360
check(H.near(ang, 300, 0.5), "stick flies at 300 degrees", ang)
inp.stickAxis = nil
check(TrainerSight.check(game) == false, "trainer sight blind to the sky")
check(Field.interact(game) == nil, "nobody talked to from the sky")
check(GenFollower.actor() == nil, "the follower out of the field's draw")
package.loaded["src.core.Game3"]._handleRegisteredItem({})
check(selects == 0, "the SELECT item (bicycle) waits while airborne")

-- ---- no saving in the air: no SAVE row on the START menu, any other save refused ---------------
teleport(10 * 16 + 8, 10 * 16 + 8)       -- over the lake
local ax, ay = Player.cellX, Player.cellY
local wrote = false
check(mod.hookFns["save.write"](function() wrote = true; return true end) == false and not wrote,
  "a save mid-air is refused (it waits until you land)")
check(Player.cellX == ax and Player.cellY == ay and F.airborne(), "and the flight carries on")
local startRows = { { id = "pokemon", label = "POKéMON" }, { id = "save", label = "SAVE" }, { id = "option", label = "OPTION" } }
local shown = mod.hookFns["ui.start_menu.items"](function(_, items) return items end, game, startRows)
local said
local Msg = require("src.ui.game3.message")
local realShow = Msg.show
Msg.show = function(t) said = t end
shown[2].onSelect()
Msg.show = realShow
check(#shown == 3 and shown[2].id == "save" and said == F.LAND_FIRST, "SAVE in the air: \"Land first\"", said)

-- ---- across the lake and the east edge (CameraMove, stepless) -----------------------------------
teleport(6 * 16 + 8, 10 * 16 + 8)
hold({ "right" })
for _ = 1, 40 do frame() end
check(Player.cellX > 8 and lake[Player.cellX .. "," .. Player.cellY], "over the lake", Player.cellX)
teleport(18 * 16 + 8, 4 * 16 + 8)
for _ = 1, 30 do frame() end
check(#conns == 1 and MapMod.current == "ROUTE_2", "crossed east into ROUTE_2 by the engine's CameraMove", #conns)
check(F.airborne() and Player.cellX >= 0, "flying on in ROUTE_2", Player.cellX)
check(not Player.moving, "no step: nothing lands at the seam")
Player.surfing = true     -- (a map load over water, a mod: anything marking the player surfing mid-air)
frame()
check(Player.surfing == false and F.airborne(), "in the air the player is never surfing (undone the next frame)")
-- stop at the seam and turn down: never through ROUTE_2's own south edge
MapMod.current = "ROUTE_1"
F.state.mapKey = "ROUTE_1"               -- (a test's map swap, not a warp)
conns = {}
teleport(19 * 16 + 14, 4 * 16 + 8)
hold({ "right" })
for _ = 1, 8 do frame(); if MapMod.current == "ROUTE_2" then break end end
hold({ "down" })
for _ = 1, 10 do frame() end
check(MapMod.current == "ROUTE_2" and #conns == 1, "parked past the seam, turning down stays in ROUTE_2",
  MapMod.current)
hold({ "right" })
for _ = 1, 4 do frame() end

-- straight back the way it came, from the parked cell or a few cells in:
-- back into ROUTE_1 at once, on its edge cell (no going deeper first)
backWest = true
for _, depth in ipairs({ -1, 1, 4 }) do      -- (-1: still in the cell it was parked in)
  MapMod.current = "ROUTE_1"
  F.state.mapKey = "ROUTE_1"
  teleport(19 * 16 + 8, 4 * 16 + 8)
  hold({ "right" })
  local n = 0
  while MapMod.current ~= "ROUTE_2" and n < 30 do frame(); n = n + 1 end
  n = 0
  while depth >= 0 and Player.cellX < depth and n < 200 do frame(); n = n + 1 end
  check(depth >= 0 or Player.cellX == -1, "(parked)", Player.cellX)
  hold({ "left" })
  n = 0
  while MapMod.current == "ROUTE_2" and n < 120 do frame(); n = n + 1 end
  check(MapMod.current == "ROUTE_1" and n <= math.ceil((math.max(depth, 0) + 2) * 16 / F.PACE) + 2,
    "turned round " .. depth .. " cell(s) into ROUTE_2: straight back into ROUTE_1", MapMod.current .. " " .. n)
  if depth < 0 then
    -- the parked cell was ROUTE_1's edge cell all along: the body is on it
    check(Player.cellX == 19, "from the parked cell: on ROUTE_1's edge cell (no jump a cell east)", Player.cellX)
  else
    check(Player.cellX == 20, "from inside: parked past ROUTE_1's edge, as any crossing", Player.cellX)
  end
end
backWest = false
hold({ "right" })
frame()
hold({})

-- ---- the ride's draw -------------------------------------------------------------------------------
H.recordGraphics()
riderDraws = {}
local okD, errD = pcall(OwSprites.draw, 5, Player.px, Player.py, Player.px - 112, Player.py - 72, "right", 0, false)
check(okD, "ride draws", errD)
check(#wohDraws > 0 and wohDraws[#wohDraws].anim == "fly", "PMD mount with a fly sheet: its fly animation",
  wohDraws[#wohDraws] and wohDraws[#wohDraws].anim)
check(wohDraws[#wohDraws] and wohDraws[#wohDraws].facing == "right", "mount faces the heading")
local rd = riderDraws[#riderDraws]
check(rd and rd[2] < Player.py - F.altitude() and rd[3] ~= nil, "rider lifted and seated (clipped)")
check(H.scissorNow() == nil and H.depth() == 0, "draw state restored")
-- an NPC's sprite draw elsewhere is left alone
local before = #riderDraws
OwSprites.draw(9, Player.px + 64, Player.py, 0, 0, "down", 0, false)
check(#riderDraws == before + 1 and riderDraws[#riderDraws][3] == nil, "other sprites drawn as usual")

-- ---- B where no one could stand: the ride dips; doors, ice, water by their behaviour -------------
check(F.CRUISE == 28, "a tile higher")
for _, spot in ipairs({ { 2, 2, "door", 105 }, { 3, 2, "cave mouth", 96 }, { 4, 2, "ice", 35 } }) do
  behaviours[spot[1] .. "," .. spot[2]] = spot[4]
  teleport(spot[1] * 16 + 8, spot[2] * 16 + 8)
  hold({}); frame()
  local before = F.altitude()
  inp.pressedNow = { b = true }; frame()
  local low = F.altitude()
  for _ = 1, F.DIP_FRAMES do frame(); low = math.min(low, F.altitude()) end
  for _ = 1, 4 do frame() end
  check(F.phase() == "air" and low < before - 3 and Player.cellX == spot[1], "no landing on a " .. spot[3] .. ": a dip",
    F.phase() .. " " .. before .. "->" .. low)
end
behaviours = {}

-- ---- open water: a dip with no surfer; straight onto its back with one --------------------------------
do
  local OCEAN = 0x15   -- MB_OCEAN_WATER
  check(Collision.isSurfable(OCEAN), "ocean water is surfable")
  for y = 8, 12 do for x = 8, 14 do behaviours[x .. "," .. y] = OCEAN end end
  teleport(10 * 16 + 8, 10 * 16 + 8)
  hold({}); frame()
  local before = F.altitude()
  inp.pressedNow = { b = true }; frame()
  local low = F.altitude()
  for _ = 1, F.DIP_FRAMES do frame(); low = math.min(low, F.altitude()) end
  for _ = 1, 4 do frame() end
  check(F.phase() == "air" and low < before - 3, "no surfer: water is a dip")
  local surfer = { species = 131, isEgg = false, moves = { FM.MOVES.SURF } }
  PartyMenu._session.party = { surfer }
  check(V.flightArm.surfLandable(10, 10) == false, "a surfer but no badge: no water landing")
  badges[FM.badgeFlag("SURF")] = true
  check(V.flightArm.surfLandable(10, 10) == true, "a surfer and the badge: may land on the water")
  -- a waterfall: never
  behaviours["11,10"] = 0x13
  check(V.flightArm.surfLandable(11, 10) == false, "never onto a waterfall")
  behaviours["11,10"] = OCEAN
  Player.biking = false
  inp.pressedNow = { b = true }; frame()
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and not F.perched() and Player.surfing == true and not Player.surfHopping
    and Player.cellX == 10 and Player.cellY == 10, "landed on the water, surfing",
    tostring(Player.surfing) .. " " .. Player.cellX .. "," .. Player.cellY)
  -- a mod's way in (QoL Comp's fieldmove.eligibility)
  PartyMenu._session.party = { { species = 18, moves = { FM.MOVES.FLY } } }
  check(V.flightArm.surfLandable(11, 10) == false, "no surfer, no mod: no water landing")
  local Runtime = require("src.mods.Runtime")
  local wh, call = Runtime.wantsHook, Runtime.call
  Runtime.wantsHook = function(name) return name == "fieldmove.eligibility" or wh(name) end
  Runtime.call = function(name, vanilla, moveId, ctx)
    if name == "fieldmove.eligibility" and moveId == FM.normalizeMoveId("SURF") then return ctx.party[1] end
    return call(name, vanilla, moveId, ctx)
  end
  check(V.flightArm.surfLandable(11, 10) == true, "a mod's SURF (fieldmove.eligibility): may land")
  Runtime.wantsHook, Runtime.call = wh, call
  PartyMenu._session.party = {}
  badges[FM.badgeFlag("SURF")] = nil
  -- back up off the water (FLY from the Pokemon's back), for the rest
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  check(F.phase() == "air" and Player.surfing == false, "took off from the water", F.phase())
  for k in pairs(behaviours) do behaviours[k] = nil end
end
teleport(2 * 16 + 8, 2 * 16 + 8)

-- ---- landing, straight down ---------------------------------------------------------------------------
hold({})
inp.pressedNow = { b = true }; frame()
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "landed", F.phase())
check(Player.cellX == 2 and Player.cellY == 2, "straight down onto the cell below", Player.cellX .. "," .. Player.cellY)
check(Player.px == Player.cellX * 16 and Player.targetX == Player.cellX and not Player.moving, "set down on its cell")
check(Player.oamPriority == 2 and Player.fixedPriority == false and Player.subpriority == 0, "draw priority restored")
check(GenFollower.actor ~= nil, "follower module intact")
package.loaded["src.core.Game3"]._handleRegisteredItem({})
check(selects == 1, "the SELECT item works again on the ground")

-- ---- Untamed Advanced: its art, its follower hidden and set down, its touch battles wait ----------
others.wilds_of_hoenn = nil
others.untamed_advanced = { exports = { engine = uaEngine } }
MapMod.current = "ROUTE_1"
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
check(F.state.art and F.state.art.source == "untamed_advanced", "Untamed Advanced's art carries",
  F.state.art and F.state.art.source)
frame()
check(type(uaActor.draw) == "function", "UA follower draw wrapped")
uaDraws = {}
uaActor.draw(uaActor, 0, 0)
check(#uaDraws == 0, "UA follower hidden while airborne")
uaEngine.Owe.trigger({})
check(#uaDraws == 0, "UA touch battle waits until landing")
H.recordGraphics()
F.state.facing = "left"
OwSprites.draw(5, Player.px, Player.py, 0, 0, "left", 0, false)
local uaMount
for _, d in ipairs(uaDraws) do if type(d) == "table" then uaMount = d end end
check(uaMount and uaMount[1] == 19 and uaMount[4] == 7 and (uaMount[2] == 4 or uaMount[2] == 5),
  "UA sheet for the species, its palette row, the side-facing frames", uaMount and (tostring(uaMount[1]) .. "/" .. tostring(uaMount[2]) .. "/" .. tostring(uaMount[4])))
for _ = 1, F.RISE_FRAMES do frame() end
inp.pressedNow = { b = true }; frame()
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "landed (UA)")
check(uaActor.cellX == Player.cellX and uaActor.px == Player.px, "UA follower set down beside the player")
uaDraws = {}
uaActor.draw(uaActor, 0, 0)
check(#uaDraws == 1, "UA follower shown again")
uaEngine.Owe.trigger({})
check(uaDraws[#uaDraws] == "battle", "UA touch battles back on the ground")

-- ---- Wilds of Hoenn's Pidgeot stand-in is skipped: the chosen species' own art -------------------
others.untamed_advanced = nil
others.wilds_of_hoenn = { exports = { flyMount = FlyMountCls.new("woh", {}) } }
local P3 = require("src.core.game3.pokemon")
local iconEntry = { image = {}, quads = { [0] = {}, [1] = {} }, w = 32, h = 32 }
P3.icon = function(s) if s == 383 then return iconEntry end end
local groudon = { species = 383, level = 50, moves = {}, hp = 1, maxHp = 1 }
local Mount = V.require("mount")
local art = Mount.resolve(3, game, groudon)
check(art and art.source == "icon", "no flying art in WoH: the species' own icon, not a Pidgeot", art and art.source)
-- with Wilds of Hoenn's renderer factory reachable (its exported spawnManager
-- and enginePatch): the species' own walk art from Wilds of Hoenn itself,
-- whether or not it could ever learn FLY (a cheat's FLY)
do
  local SM = {}
  SM.__index = SM
  local styleCalls = 0
  function SM:refreshSpriteStyle()
    styleCalls = styleCalls + 1
    for _, e in pairs(self.entities) do
      local r = pmdRenderer(e.dex)
      r.info = (e.dex ~= 384) and { walk = true } or nil   -- 384: no art installed
      e.renderer = r
    end
  end
  local realSm = setmetatable({ entities = { "untouched" } }, SM)
  others.wilds_of_hoenn = { exports = { flyMount = FlyMountCls.new("woh", {}), spawnManager = realSm,
    enginePatch = { nationalFor = function(s) return tonumber(s) end, isShiny = function() return false end } } }
  local a = Mount.resolve(3, game, groudon)
  check(a and a.source == "wilds_of_hoenn" and a.r.dex == 383 and a.fm.key == 383,
    "Groudon (FLY by a cheat): its own Wilds of Hoenn art, not the stand-in Pidgeot",
    a and (a.source .. " " .. tostring(a.r and a.r.dex)))
  check(realSm.entities[1] == "untouched" and styleCalls == 1, "Wilds of Hoenn's own spawn manager untouched")
  if a then a:tick(1) end
  check(a and a.r.anim == "walk", "and in its walk animation", a and a.r.anim)
  local none = Mount.resolve(3, game, { species = 384, level = 50, moves = {}, hp = 1, maxHp = 1 })
  check(none == nil or none.source ~= "wilds_of_hoenn", "no art of its own installed: never the stand-in Pidgeot")
  others.wilds_of_hoenn = { exports = { flyMount = FlyMountCls.new("woh", {}) } }
end

-- ---- the game's own Fly while airborne ends the flight ---------------------------------------------
fly(rows)
frame()
flyActive = true
frame()
check(F.phase() == "idle", "the game's Fly ends the flight")
flyActive = false

-- ---- perches: roof metatiles (lib/perch_gba), single-cell rocks, the shape rule ---------------
do
  F.abort("test")
  -- (taken off before the game is Emerald: the stand-in's badges are FireRed's)
  fly(rows)
  local GV = require("src.core.GameVersion")
  local realGet = GV.get
  GV.get = function() return "emerald" end
  local mids, blocked = {}, {}
  -- Emerald's General house roof (9) at (5,5) and (6,5); its single rock (404) at (15,3)
  mids["5,5"], mids["6,5"], mids["15,3"] = 9, 9, 404
  blocked["5,5"], blocked["6,5"], blocked["15,3"] = true, true, true
  -- part of a big rock (General 336, a quarter of a 2x2 rock): not a perch
  mids["16,3"], blocked["16,3"] = 336, true
  -- a small round rock on grass (General 0xe0); a peaked sea boulder's base
  -- (General 0x17d): too pointy to stand on
  mids["17,3"], blocked["17,3"] = 0xe0, true
  mids["18,3"], blocked["18,3"] = 0x17d, true
  local realWalk = Collision.isWalkable
  Collision.isWalkable = function(cx, cy) return not blocked[cx .. "," .. cy] and realWalk(cx, cy) end
  Collision._widthCells, Collision._heightCells = 20, 20
  local layout = { _revision = 0, midAt = function(_, x, y) return mids[x .. "," .. y] or 1 end }
  Collision._mapDef = { pair = "General__Petalburg", midLayout = layout }
  check(V.flightArm.perchKind(5, 5) == "roof", "Emerald: a General house-roof metatile is a roof perch")
  check(V.flightArm.perchKind(15, 3) == "rock", "a whole rock in one cell is a rock perch")
  check(V.flightArm.perchKind(16, 3) == nil, "a quarter of a big rock is not")
  check(V.flightArm.perchKind(17, 3) == "rock", "a small round rock on land is a rock perch")
  check(V.flightArm.perchKind(18, 3) == nil, "a pointed boulder is not")
  -- a mountain's flat top (General 0x71), blocked: a clifftop; a cliff's face (0x75) is not
  mids["17,6"], blocked["17,6"] = 0x71, true
  mids["18,6"], blocked["18,6"] = 0x75, true
  check(V.flightArm.perchKind(17, 6) == "top", "a mountain's flat top is a clifftop perch")
  check(V.flightArm.perchKind(18, 6) == nil, "a cliff's face is not")
  -- a blocked stretch of a top you can walk on (0x71 blocked at (17,8), walkable at (17,9)):
  -- a clifftop too, and the walkable top beside it is ground to walk on onto
  mids["17,8"], blocked["17,8"] = 0x71, true
  mids["17,9"] = 0x71
  layout._revision = layout._revision + 1
  check(V.flightArm.perchKind(17, 8) == "top", "the blocked part of a walkable top is a clifftop")
  check(V.flightArm.topGround(17, 9) == true, "the walkable top beside it is clifftop ground")
  check(V.flightArm.topGround(3, 3) == false, "plain ground is not")
  -- Hoenn's sandy and bumpy slopes (0xD0, 0xD1): walkable, but no landing there
  behaviours["2,2"] = 0xD0
  check(V.flightArm.landable(2, 2) == false, "a sandy slope is not landable")
  behaviours["2,2"] = nil
  check(V.flightArm.landable(2, 2) == true, "plain ground beside it is")
  -- from a clifftop the player walks on onto the walkable top (and nowhere else)
  F.state.perch = { kind = "top", mapKey = "x" }
  check(F.perchAllows(17, 9) == true, "from a clifftop: on onto the walkable top")
  check(F.perchAllows(3, 3) == false, "from a clifftop: not onto plain ground")
  F.state.perch = nil
  -- a secondary tileset's own small rock (Route 113's ash-grey one, Fallarbor 0x219)
  do
    mids["19,3"], blocked["19,3"] = 0x219, true
    Collision._mapDef = { pair = "General__Fallarbor", midLayout = layout }
    check(V.flightArm.perchKind(19, 3) == "rock", "a secondary tileset's small rock is a rock perch")
    Collision._mapDef = { pair = "General__Petalburg", midLayout = layout }
    check(V.flightArm.perchKind(19, 3) ~= "rock", "the same id in another tileset is not")
    mids["19,3"], blocked["19,3"] = nil, nil
  end
  check(V.flightArm.perchKind(3, 3) == nil, "plain ground is not")
  for _ = 1, F.RISE_FRAMES do frame() end
  teleport(5 * 16 + 8, 5 * 16 + 8)
  hold({}); inp.pressedNow = { b = true }; frame(); inp:clearPresses()
  for _ = 1, 60 do frame() end
  check(F.perched() and F.state.perch.kind == "roof" and Player.cellX == 5 and Player.cellY == 5, "landed on the roof",
    Player.cellX .. "," .. Player.cellY)
  check(Player.oamPriority == 1, "drawn over the roof while on it")
  check(GenFollower.actor() == nil and TrainerSight.check(game) == false, "follower waits, no trainer sees")
  hold({ "right" })
  for _ = 1, 80 do frame() end
  hold({}); for _ = 1, 10 do frame() end
  check(Player.cellX == 6 and Player.cellY == 5 and F.perched(), "walks the roof to its edge and stops",
    Player.cellX .. "," .. Player.cellY)
  local seenS
  mod.hookFns["save.write"](function() seenS = { Player.cellX, Player.cellY }; return true end)
  check(seenS and not blocked[seenS[1] .. "," .. seenS[2]], "a save on the roof records the ground")
  mod.eventFns["save.writing"]()
  check(Player.cellX == 6 and F.perched(), "back on the roof after the save")
  -- carried off it (a warp): the perch ends, the draw priority comes back
  MapMod.current = "ROUTE_9"
  frame()
  check(not F.perched() and Player.oamPriority == 2, "a warp ends the perch; the draw is the game's again")
  MapMod.current = "ROUTE_1"
  -- a tileset the lists do not know (a mod's): the shape rule
  local mm = {}
  for x = 11, 13 do for y = 4, 7 do mm[x .. "," .. y] = 600; blocked[x .. "," .. y] = true end end
  mids = setmetatable(mm, { __index = mids })
  behaviours["12,7"] = 0x69               -- the door
  Collision._mapDef = { pair = "General__MyModTown", midLayout = layout }
  check(V.flightArm.perchKind(12, 4) == "roof" and V.flightArm.perchKind(11, 5) == "roof",
    "a mod's tileset: its building above the door and wall row is roof")
  check(V.flightArm.perchKind(12, 6) == nil, "the wall row over the door is not")
  behaviours["12,7"] = nil
  Collision.isWalkable = realWalk
  Collision._mapDef = nil
  GV.get = realGet
end

-- ---- a PMD flier with a "fly" sheet flies on it ---------------------------------------------------------
do
  local Mount = V.require("mount")
  local a = Mount.resolve(3, game, { species = 18, personality = 1, moves = {}, hp = 1, maxHp = 1 })
  check(a and a.source == "wilds_of_hoenn" and a.mode, "Pidgeot on Wilds of Hoenn's PMD art")
  a:mode("fly"); a:tick(1)
  check(a.r.anim == "fly", "with a fly sheet: its fly animation, not its walk", a.r.anim)
  a:mode("surf"); a:tick(2)
  check(a.r.anim == "walk" and a.r.swimming == false and not a.water, "surfing, no swim cut: its walk, sunk by us")
end

-- ---- Untamed Advanced's mount walks its follower's own "go" animation ----------------------
do
  -- its sAnimTable_Following shape (follower.lua buildAnims): stand, walk, walk, stand
  local function go(f, fl) local a = { f, 6, fl, f + 1, 6, fl, f + 1, 6, fl, f, 6, fl }; a.total = 24; return a end
  local ANIMS = { [false] = { go = { down = go(0, 0), up = go(2, 0), left = go(4, 0), right = go(4, 1) } } }
  local function animFrame(anim, t)
    t = t % anim.total
    for i = 1, #anim, 3 do
      t = t - anim[i + 1]
      if t < 0 then return anim[i], anim[i + 2] == 1 end
    end
    return anim[1], anim[3] == 1
  end
  uaEngine.Follower = { ANIMS = ANIMS, animFrame = animFrame }
  local saveWoh = others.wilds_of_hoenn
  others.wilds_of_hoenn = nil
  others.untamed_advanced = { exports = { engine = uaEngine } }
  local Mount = V.require("mount")
  local a = Mount.resolve(3, game, { species = 150, level = 70, moves = {}, hp = 1, maxHp = 1 })
  check(a and a.source == "untamed_advanced", "Mewtwo (FLY by a cheat): Untamed Advanced's art", a and a.source)
  local seq, flips, beatsOk = {}, {}, true
  for c = 0, math.ceil(Mount.FLAP_TICKS * 4) - 1 do
    a:tick(c)
    uaDraws = {}
    a:draw(0, 0, 0, 0, "down")
    local f = uaDraws[1][2]
    if seq[#seq] ~= f then seq[#seq + 1] = f end
    if (f == 1) ~= (a.beat == 1) then beatsOk = false end
    uaDraws = {}
    a:draw(0, 0, 0, 0, "right")
    flips[uaDraws[1][3] == true] = true
  end
  check(table.concat(seq, ",") == "0,1,0,1,0", "its follower's walk: stand and walk frames in turn",
    table.concat(seq, ","))
  check(beatsOk, "the bob rides its walk frame")
  check(flips[true] and not flips[false], "facing right: its own mirrored frames")
  uaEngine.Follower = nil
  others.untamed_advanced = nil
  others.wilds_of_hoenn = saveWoh
end

-- ---- the surf ride: the Pokemon you surf on, the game's surf blob gives way --------------------
do
  F.abort("test")
  F.state.perch = nil
  local FE = require("src.core.game3.field_effects")
  local lapras = { species = 131, moves = { FM.MOVES.SURF }, hp = 1, maxHp = 1 }
  PartyMenu._session.party = { mon, lapras }
  badges[FM.badgeFlag("SURF")] = true
  Player.cellX, Player.cellY, Player.px, Player.py = 10, 10, 160, 160
  Player.surfing, Player.surfHopping, Player.dismounting, Player.underwater = true, false, false, false
  frame()
  check(F.surfRiding() and F.state.surf.mon == lapras, "surfing: the game's own surfer carries (LAPRAS)",
    F.state.surf.mon and F.state.surf.mon.species)
  check(F.state.surf.art and F.state.surf.art.source == "wilds_of_hoenn", "its art from Wilds of Hoenn",
    F.state.surf.art and F.state.surf.art.source)
  do
    -- in the field's own draw the blob gives way; anywhere else (FireRed's
    -- quest-log replay) it is the game's
    local ours, rec = FE.drawSurfBlob, {}
    FE.drawSurfBlob = function(...) local r = ours(...); rec[#rec + 1] = r; return r end
    local realPos = FE.surfBlobWorldPos
    FE.surfBlobWorldPos = function() return 152, 152 end
    pcall(FE.drawBehind, 0, 0)
    FE.surfBlobWorldPos = realPos
    FE.drawSurfBlob = ours
    check(rec[1] == true, "the game's surf blob gives way in the field's draw", tostring(rec[1]))
    check(FE.drawSurfBlob(0, 0, "down", 0) ~= true, "outside it (the quest-log replay) the blob is the game's")
  end
  H.recordGraphics()
  wohDraws, riderDraws = {}, {}
  -- the player's avatar as the game (and a player-sprite mod: Emerald Lens)
  -- picks it: the surfing one while surfing, the on-foot one otherwise
  local realGid = OwSprites.playerGraphicsId
  local askedSurfing
  OwSprites.playerGraphicsId = function(_, pl) askedSurfing = pl.surfing return pl.surfing and 2 or 77 end
  OwSprites.draw(2, Player.px, Player.py, Player.px - 112, Player.py - 72, "down", 3, true)
  OwSprites.playerGraphicsId = realGid
  do
    local r = riderDraws[#riderDraws]
    check(r and r.id == 77 and r.phase == 0 and r.flip == false and askedSurfing == false,
      "the rider on the surf ride: the on-foot avatar (Emerald Lens dresses it), standing",
      r and (tostring(r.id) .. " " .. tostring(r.phase)))
    check(Player.surfing == true, "the game's own surfing state untouched")
  end
  local wd = wohDraws[#wohDraws]
  check(wd and wd.anim == "walk" and wd.swimming == true and wd.scissor == nil and wd.y <= Player.py,
    "LAPRAS: Wilds of Hoenn's own PMD swim (cut at its waterline), on its tile as its follower swims",
    wd and (tostring(wd.anim) .. " " .. tostring(wd.swimming) .. " " .. (wd.y - Player.py)))
  local rd = riderDraws[#riderDraws]
  check(rd and rd[2] < Player.py and rd[3] ~= nil, "the player (the game's seated surfing pose) on its back")
  check(H.depth() == 0 and H.scissorNow() == nil, "graphics stack and scissor restored")
  -- hopping on or off: the game's own blob
  Player.surfHopping = true
  frame()
  check(not F.surfRiding(), "hopping on: the game's own blob")
  Player.surfHopping = false
  -- SURF RIDE off
  opts.surf = false
  frame()
  check(not F.surfRiding(), "SURF RIDE off: no ride")
  wohDraws, riderDraws = {}, {}
  OwSprites.draw(2, Player.px, Player.py, Player.px - 112, Player.py - 72, "down", 0, false)
  check(#wohDraws == 0 and #riderDraws == 1, "SURF RIDE off: the game's own sprites, untouched")
  opts.surf = nil
  Player.surfing = false
  frame()
  check(not F.surfRiding() and F.state.surf.mon == nil, "ashore: no ride")
  PartyMenu._session.party = {}
  badges[FM.badgeFlag("SURF")] = nil
end

-- ---- WoobOS's modern party menu in the game's place: its yes / no, asked twice ----------------
do
  F.abort("test")
  Player.surfing = false
  local asked = {}
  local realYN, realW = PartyMenu.showYesNo, rawget(PartyMenu, "__woobOs")
  PartyMenu.__woobOs = { impl = { isOpen = function() return true end } }
  PartyMenu.showYesNo = function(text, cb) asked[#asked + 1] = { text = text, cb = cb } end
  local function reply(yes) table.remove(asked).cb(yes) end
  local n0 = #executed
  rows[1].onSelect(mon, game)
  check(#asked == 1 and asked[1].text == (F.ASK_FLIGHT:gsub("\n", " ")) and not asking(),
    "WoobOS: FLIGHT asked through the party menu's yes / no (its window), no FLIGHT / MAP labels forced")
  reply(false)
  check(#asked == 1 and asked[1].text == (F.ASK_MAP:gsub("\n", " ")), "WoobOS: NO, then the MAP asked")
  reply(false)
  check(F.phase() == "idle" and #executed == n0, "WoobOS: NO twice (B): nothing happens")
  rows[1].onSelect(mon, game)
  reply(false)
  reply(true)
  check(#executed == n0 + 1 and executed[#executed].action == "fly" and F.phase() == "idle",
    "WoobOS: MAP: the game's own FLY (its region map: WoobOS's 3D map takes it)")
  local fr = PartyMenu._flyReturn
  check(type(fr) == "table" and type(fr.party) == "table" and fr.party[fr.slot] == mon,
    "MAP: B on the fly map goes back to the party menu, on the Pokemon (as the game's own FLY)")
  PartyMenu._flyReturn = nil
  rows[1].onSelect(mon, game)
  reply(true)
  check(F.phase() == "rise", "WoobOS: FLIGHT takes off")
  F.abort("test")
  PartyMenu.showYesNo, PartyMenu.__woobOs = realYN, realW
end

-- ---- a mod's own tileset: roofs read from its art (tests/roofs_gba_data.lua) ----------------
-- Real towns' cells, under tileset names no list knows (as a mod's new
-- region would be): the art rule reads each metatile's 8x8 pieces from the
-- native atlas, and finds the roofs a reading of the art finds, no more,
-- no less.
do
  F.abort("test")
  local DATA = dofile(dir .. "/tests/roofs_gba_data.lua")
  local GV = require("src.core.GameVersion")
  local realGet = GV.get
  local saved = { Collision.isWalkable, Collision.isWater, Collision.behavior, Collision.isWarpDoor,
    Collision.inBounds, Collision._widthCells, Collision._heightCells, Collision._mapDef }
  local realNT = package.loaded["src.core.game3.tileset_native"]
  for _, name in ipairs({ "SaffronCity", "MauvilleCity", "FortreeCity", "PetalburgCity" }) do
    local d = DATA[name]
    GV.get = function() return d.key == "F" and "firered" or "emerald" end
    local W, Hh = d.W, d.H
    local mid, flag = {}, {}
    for i = 0, W * Hh - 1 do
      local rec = d.cells:sub(i * 5 + 1, i * 5 + 5)
      mid[i], flag[i] = tonumber(rec:sub(1, 4), 16), tonumber(rec:sub(5, 5), 16)
    end
    -- the atlas: one 16x16 slot a metatile, each 8x8 piece drawn from its tile id
    local order, slotOf = {}, {}
    for m in pairs(d.mids) do order[#order + 1] = m end
    table.sort(order)
    for i, m in ipairs(order) do slotOf[m] = i - 1 end
    local function blobFor(layer)
      local parts = { string.rep("\0", 6), string.char(#order % 256, math.floor(#order / 256)),
        string.rep("\0", 4), string.rep("\0", #order * 2) }
      for _, m in ipairs(order) do
        local ts = d.mids[m]
        local px = {}
        for i = 1, 256 do px[i] = 0 end
        for q = 0, 3 do
          local t = tonumber(ts:sub((layer * 4 + q) * 3 + 1, (layer * 4 + q) * 3 + 3), 16)
          if not (layer == 1 and t == 0) then
            local qx, qy = (q % 2) * 8, math.floor(q / 2) * 8
            px[qy * 16 + qx + 1] = t % 255 + 1
            px[qy * 16 + qx + 2] = math.floor(t / 255) + 1
          end
        end
        local chars = {}
        for i = 1, 256 do chars[i] = string.char(px[i]) end
        parts[#parts + 1] = table.concat(chars)
      end
      return table.concat(parts)
    end
    local atlas = { midToSlot = slotOf, idxBlob = blobFor(0), overBlob = blobFor(1) }
    package.loaded["src.core.game3.tileset_native"] = { get = function() return atlas end }
    local function idx(cx, cy) return cy * W + cx end
    Collision.inBounds = function(cx, cy) return cx >= 0 and cy >= 0 and cx < W and cy < Hh end
    Collision.isWalkable = function(cx, cy) return flag[idx(cx, cy)] % 2 == 1 end
    Collision.isWater = function(cx, cy) return math.floor(flag[idx(cx, cy)] / 2) % 2 == 1 end
    Collision.behavior = function(cx, cy) return math.floor(flag[idx(cx, cy)] / 4) % 2 == 1 and 0x69 or 0 end
    Collision.isWarpDoor = function(b) return b == 0x69 end
    Collision._widthCells, Collision._heightCells = W, Hh
    local layout = { _revision = name, midAt = function(_, x, y) return mid[idx(x, y)] end }
    Collision._mapDef = { pair = "ModRegionPri__ModRegion" .. name, midLayout = layout }
    local want = {}
    for _, k in ipairs(d.roofs) do want[k] = true end
    local extra, missing = {}, {}
    for cy = 0, Hh - 1 do
      for cx = 0, W - 1 do
        local r = V.flightArm.perchKind(cx, cy) == "roof"
        if r and not want[idx(cx, cy)] then extra[#extra + 1] = cx .. "," .. cy end
        if not r and want[idx(cx, cy)] then missing[#missing + 1] = cx .. "," .. cy end
      end
    end
    check(#extra == 0 and #missing == 0 and #d.roofs > 20,
      name .. " under a mod's tileset names: the roofs its art shows, no more, no less",
      "extra " .. table.concat(extra, " ") .. " missing " .. table.concat(missing, " "))
  end
  Collision.isWalkable, Collision.isWater, Collision.behavior, Collision.isWarpDoor,
    Collision.inBounds, Collision._widthCells, Collision._heightCells, Collision._mapDef = table.unpack and
    table.unpack(saved, 1, 8) or unpack(saved, 1, 8)
  package.loaded["src.core.game3.tileset_native"] = realNT
  GV.get = realGet
end

-- ---- GameShark's WALL WALK on the free walk's diagonals --------------------------------
-- its canEnter wrap frees a step only from the player's own cell; a diagonal's
-- second leg is asked from the cell beside the player, and is asked again from
-- the player's cell, where the cheat's yes counts (and the game's plain yes
-- never cuts a corner it refuses)
do
  local I = arm._internal
  local savedEnter, savedWalk, savedIn = Collision.canEnter, Collision.isWalkable, Collision.inBounds
  Collision.inBounds = function(cx, cy) return cx >= 0 and cy >= 0 and cx < 20 and cy < 20 end
  Collision.isWalkable = function() return true end
  local wall, cheat = {}, false
  local function engine(_, tx, ty)
    if not Collision.inBounds(tx, ty) then return false, "bounds" end
    if wall[tx .. "," .. ty] then return false, "tile" end
    return true, nil
  end
  Collision.canEnter = function(g, tx, ty, o)
    local a, r = engine(g, tx, ty, o)
    if a or not cheat then return a, r end
    o = o or {}
    if not (tonumber(o.fromX) == tonumber(Player.cellX) and tonumber(o.fromY) == tonumber(Player.cellY)) then return a, r end
    if r == "bounds" then return false, r end
    return true, "gameshark_walk"
  end
  Player.cellX, Player.cellY, Player.moving = 3, 3, false
  wall["4,3"], wall["4,4"] = true, true
  check(I.blockedCell(game, 4, 3) ~= nil and I.blockedCell(game, 4, 4) ~= nil, "WALL WALK off: the wall and the diagonal into it are shut")
  cheat = true
  check(I.blockedCell(game, 4, 3) == nil, "WALL WALK on: straight into the wall")
  check(I.blockedCell(game, 4, 4) == nil, "WALL WALK on: diagonally into the wall too")
  -- someone on the diagonal: never asked again from the player's cell (a
  -- mod counts that ask as the player touching them)
  local asked = 0
  local cheatEnter = Collision.canEnter
  Collision.canEnter = function(g, tx, ty, o)
    if tx == 4 and ty == 4 then
      if o and o.fromX == Player.cellX and o.fromY == Player.cellY then asked = asked + 1 end
      return false, "entity"
    end
    return cheatEnter(g, tx, ty, o)
  end
  check(I.blockedCell(game, 4, 4) == "entity" and asked == 0, "someone on the diagonal: not asked from the player's cell", asked)
  Collision.canEnter = cheatEnter
  cheat = false
  wall = { ["4,3"] = true, ["3,4"] = true }
  check(I.blockedCell(game, 4, 4) ~= nil, "a corner between two walls stays shut (the game's own yes never cuts it)")
  -- the game's own step refuses a cell the cheat opened: GameShark's tryMove
  -- wrap (outside ours) takes it, its forced step an ordinary one
  cheat = true
  wall = { ["4,3"] = true }
  Player.cellX, Player.cellY, Player.px, Player.py, Player.moving = 3, 3, 48, 48, false
  local ours = Player.tryMove
  local forced = 0
  Player.tryMove = function(dir, g, run, inp)
    if cheat and not Player.moving and dir == "right" then
      forced = forced + 1
      Player.moving, Player.targetX, Player.targetY = true, Player.cellX + 1, Player.cellY
      return "step", "gameshark_full_noclip"
    end
    return ours(dir, g, run, inp)
  end
  local realEngineEnter = Collision.canEnter
  local savedBeh = Collision.behavior
  Collision.behavior = function() return 0 end
  Collision.canEnter = function(g, tx, ty, o)   -- the game's own step: refused
    if tx == 4 and ty == 3 then return false, "tile" end
    return realEngineEnter(g, tx, ty, o)
  end
  local okA, kind = pcall(I.attempt, game, "right", false, inp)
  check(okA and kind == "ordinary" and forced == 1, "a step the game refuses, a mod's tryMove wrap takes",
    tostring(kind) .. " forced " .. forced)
  Player.moving, Player.targetX, Player.targetY = false, nil, nil
  -- nobody wrapped outside: refused as before, asked once
  Player.tryMove = ours
  local calls = 0
  Collision.canEnter = function(g, tx, ty, o)
    if tx == 4 and ty == 3 then calls = calls + 1; return false, "tile" end
    return realEngineEnter(g, tx, ty, o)
  end
  okA, kind = pcall(I.attempt, game, "right", false, inp)
  check(okA and kind == nil, "no wrap outside ours: refused", tostring(kind))
  Collision.behavior = savedBeh
  Collision.canEnter, Collision.isWalkable, Collision.inBounds = savedEnter, savedWalk, savedIn
  Player.cellX, Player.cellY, Player.px, Player.py, Player.moving = 3, 3, 48, 48, false
end

-- ---- 1.2.0: Absolute Peak -- Devon Corp.'s centre (Rustboro) and Silph Co.'s
-- glass dome (FireRed / LeafGreen's Saffron), the real maps under their own
-- tilesets: roofs from lib/perch_gba's lists; only those cells are the peak,
-- the buildings' sides are roofs and nothing more
do
  F.abort("test")
  local PD = dofile(dir .. "/tests/peak_data.lua")
  local GD = dofile(dir .. "/tests/roofs_gba_data.lua")
  local GV = require("src.core.GameVersion")
  local realGet = GV.get
  local saved = { Collision.isWalkable, Collision.isWater, Collision.inBounds, Collision._widthCells,
    Collision._heightCells, Collision._mapDef }
  local realCurrent = MapMod.current
  local Ach = V.require("achievements")
  V.ach = Ach
  local function onMap(d, pair, mapId, version)
    GV.get = function() return version end
    local W, Hh = d.W, d.H
    local mid, flag = {}, {}
    for i = 0, W * Hh - 1 do
      local rec = d.cells:sub(i * 5 + 1, i * 5 + 5)
      mid[i], flag[i] = tonumber(rec:sub(1, 4), 16), tonumber(rec:sub(5, 5), 16)
    end
    Collision.inBounds = function(cx, cy) return cx >= 0 and cy >= 0 and cx < W and cy < Hh end
    Collision.isWalkable = function(cx, cy) return flag[cy * W + cx] % 2 == 1 end
    Collision.isWater = function(cx, cy) return math.floor(flag[cy * W + cx] / 2) % 2 == 1 end
    Collision._widthCells, Collision._heightCells = W, Hh
    local layout = { _revision = mapId .. version, midAt = function(_, x, y) return mid[y * W + x] end }
    Collision._mapDef = { pair = pair, midLayout = layout }
    MapMod.current = mapId
  end
  local function cells(x0, x1, y0, y1)
    local out = {}
    for y = y0, y1 do for x = x0, x1 do out[#out + 1] = { x, y } end end
    return out
  end
  local function allRoof(list)
    for _, c in ipairs(list) do
      if V.flightArm.perchKind(c[1], c[2]) ~= "roof" then return false, c[1] .. "," .. c[2] end
    end
    return true
  end
  local function landed(x, y)
    Ach.on("flight_landed", { reason = "perched", x = x, y = y, perch = "roof" })
  end
  -- Devon Corp., on each Hoenn game
  for _, g in ipairs({ { PD.Rustboro_E, "emerald" }, { PD.Rustboro_RS, "ruby" }, { PD.Rustboro_RS, "sapphire" } }) do
    onMap(g[1], "General__Rustboro", "MAP_RUSTBORO_CITY", g[2])
    local h = H.achHandle()
    Ach._use(h, {})
    Ach._reset()
    check(Ach.family() == "rse", g[2] .. ": the family is Ruby / Sapphire / Emerald")
    local ok, bad = allRoof(cells(10, 13, 7, 9))
    check(ok, g[2] .. ": Devon Corp.'s raised centre (10-13 x 7-9) is all roof", bad)
    ok, bad = allRoof(cells(7, 9, 7, 8))
    local ok2, bad2 = allRoof(cells(14, 16, 7, 8))
    check(ok and ok2, g[2] .. ": its sides are roofs too", bad or bad2)
    check(V.flightArm.perchKind(8, 10) == nil and V.flightArm.perchKind(11, 11) == nil, g[2] .. ": its face is not")
    landed(7, 7)
    check(h.unlocks.get_down and not h.unlocks.absolute_peak, g[2] .. ": a side of Devon Corp.: a rooftop, not the peak")
    landed(11, 8)
    check(h.unlocks.absolute_peak, g[2] .. ": its raised centre: Absolute Peak")
    for _, c in ipairs({ { 10, 7 }, { 13, 9 } }) do
      h.unlocks.absolute_peak = nil
      landed(c[1], c[2])
      check(h.unlocks.absolute_peak, g[2] .. ": the centre's corner " .. c[1] .. "," .. c[2] .. " counts")
    end
    for _, c in ipairs({ { 9, 8 }, { 14, 7 }, { 16, 8 } }) do
      h.unlocks.absolute_peak = nil
      landed(c[1], c[2])
      check(not h.unlocks.absolute_peak, g[2] .. ": the side cell " .. c[1] .. "," .. c[2] .. " doesn't")
    end
  end
  -- Silph Co., FireRed / LeafGreen
  for _, version in ipairs({ "firered", "leafgreen" }) do
    onMap(GD.SaffronCity, "General__SaffronCity", "FR_SAFFRON_CITY", version)
    local h = H.achHandle()
    Ach._use(h, {})
    Ach._reset()
    check(Ach.family() == "frlg", version .. ": the family is FireRed / LeafGreen")
    local ok, bad = allRoof(cells(32, 34, 17, 20))
    check(ok, version .. ": Silph Co.'s glass dome (32-34 x 17-20) is all roof", bad)
    check(V.flightArm.perchKind(33, 16) == nil and V.flightArm.landable(33, 16) == true,
      version .. ": the row over the dome is the street behind it: ground, not roof")
    ok, bad = allRoof(cells(29, 31, 17, 20))
    local ok2, bad2 = allRoof(cells(35, 37, 17, 20))
    check(ok and ok2, version .. ": its purple sides are roofs too", bad or bad2)
    check(V.flightArm.perchKind(33, 22) == nil, version .. ": its face of windows is not")
    landed(30, 18)
    check(h.unlocks.get_down and not h.unlocks.absolute_peak, version .. ": a purple side: a rooftop, not the peak")
    landed(33, 18)
    check(h.unlocks.absolute_peak, version .. ": the glass dome: Absolute Peak")
    h.unlocks.absolute_peak = nil
    landed(33, 17)
    check(h.unlocks.absolute_peak, version .. ": the dome's top row counts")
    h.unlocks.absolute_peak = nil
    landed(35, 17)
    check(not h.unlocks.absolute_peak, version .. ": beside the dome doesn't")
  end
  local texts = {}
  for _, fam in ipairs({ "rse", "frlg" }) do
    for _, d in ipairs(Ach.definitions(fam)) do if d.id == "absolute_peak" then texts[fam] = d.description end end
  end
  check(texts.rse == "Land on the Devon Corp Tower." and texts.frlg == "Land on the Silph Co. Tower.",
    "its text on the GBA games", tostring(texts.rse) .. " / " .. tostring(texts.frlg))
  Collision.isWalkable, Collision.isWater, Collision.inBounds, Collision._widthCells, Collision._heightCells,
    Collision._mapDef = saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
  MapMod.current = realCurrent
  GV.get = realGet
  V.ach = nil
end

-- ---- 1.2.0: FLY's hook, and ledges in the out-of-bounds walk ---------------------
do
  F.abort("test")
  local Ach = V.require("achievements")
  V.ach = Ach
  local h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  local GV = require("src.core.GameVersion")
  local realGet = GV.get
  GV.get = function() return "emerald" end
  check(rawget(Field, "freeRoamAchFly") == true, "Gen 3: Field.flyTo is wrapped (once)")
  pcall(Field.flyTo, "MAPSEC_OLDALE_TOWN")
  Ach.mapEntered({ mapId = "MAP_OLDALE_TOWN", via = "warp" })
  check(h.progress.town_map_tourist == 1, "Gen 3: FLY to Oldale Town counts for Town Map Tourist",
    h.progress.town_map_tourist)
  -- a strip of ground (row 2) reached only by jumping down a ledge (row 1)
  -- from the warp's ground (row 0): in bounds
  local saved = { Collision.isWalkable, Collision.isWater, Collision.inBounds, Collision.cell,
    Collision._widthCells, Collision._heightCells, Collision._warps, MapMod.current }
  Collision._widthCells, Collision._heightCells = 6, 4
  Collision.inBounds = function(x, y) return x >= 0 and y >= 0 and x < 6 and y < 4 end
  Collision.isWater = function() return false end
  Collision.isWalkable = function(_, y) return y == 0 or y == 2 end
  Collision.cell = function(_, y) return y == 1 and 0xa0 or (y == 3 and 0x07 or 0) end
  Collision._warps = { [0 * 1024 + 2] = { x = 2, y = 0 } }
  MapMod.current = "MAP_ROUTE_LEDGES"
  check(Ach.outOfBounds(3, 2) == nil, "Gen 3: ground below a ledge is in bounds")
  Collision.cell = function(_, y) return (y == 1 or y == 3) and 0x07 or 0 end
  MapMod.current = "MAP_ROUTE_WALLED"
  check(Ach.outOfBounds(3, 2) == "land", "the same strip behind a wall is out of bounds")
  Collision.isWalkable, Collision.isWater, Collision.inBounds, Collision.cell,
    Collision._widthCells, Collision._heightCells, Collision._warps, MapMod.current =
    saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7], saved[8]
  -- Fortree City (Emerald's real map): a palm's crown is a perch, but no
  -- rooftop; a house's roof is
  do
    local d = dofile(dir .. "/tests/roofs_gba_data.lua").FortreeCity
    local W, Hh = d.W, d.H
    local mid, flag = {}, {}
    for i = 0, W * Hh - 1 do
      local rec = d.cells:sub(i * 5 + 1, i * 5 + 5)
      mid[i], flag[i] = tonumber(rec:sub(1, 4), 16), tonumber(rec:sub(5, 5), 16)
    end
    Collision.inBounds = function(x, y) return x >= 0 and y >= 0 and x < W and y < Hh end
    Collision.isWalkable = function(x, y) return flag[y * W + x] % 2 == 1 end
    Collision.isWater = function(x, y) return math.floor(flag[y * W + x] / 2) % 2 == 1 end
    Collision._widthCells, Collision._heightCells = W, Hh
    local layout = { _revision = "fortree-ach", midAt = function(_, x, y) return mid[y * W + x] end }
    Collision._mapDef = { pair = "General__Fortree", midLayout = layout }
    MapMod.current = "MAP_FORTREE_CITY"
    local palm, house
    for y = 0, Hh - 1 do
      for x = 0, W - 1 do
        local m = mid[y * W + x]
        if not palm and m == 585 and V.flightArm.perchKind(x, y) == "roof" then palm = { x, y } end
        if not house and m == 612 and V.flightArm.perchKind(x, y) == "roof" then house = { x, y } end
      end
    end
    check(palm and house, "Fortree: a palm's crown and a house's roof found", tostring(palm) .. " " .. tostring(house))
    if palm and house then
      check(V.flightArm.treeTop(palm[1], palm[2]) and not V.flightArm.treeTop(house[1], house[2]),
        "Fortree: the palm is a tree, the house is not")
      Ach._reset()
      h = H.achHandle()
      Ach._use(h, {})
      Ach.on("flight_landed", { reason = "perched", x = palm[1], y = palm[2], perch = "roof" })
      check(not h.unlocks.get_down and (h.progress.rooftop_regular or 0) == 0,
        "landing on a palm: no rooftop, no roof counted")
      Ach.on("flight_landed", { reason = "perched", x = house[1], y = house[2], perch = "roof" })
      check(h.unlocks.get_down and h.progress.rooftop_regular == 1, "landing on a house: Get Down From There!")
    end
    Collision.isWalkable, Collision.isWater, Collision.inBounds, Collision._widthCells,
      Collision._heightCells, MapMod.current = saved[1], saved[2], saved[3], saved[5], saved[6], saved[8]
    Collision._mapDef = nil
  end
  GV.get = realGet
  V.ach = nil
end

-- ---- RIDE's arm (1.2.1) -----------------------------------------------------------
do
  local A = V.flightArm
  local realDex = package.loaded["src.core.game3.pokedex_data"]
  package.loaded["src.core.game3.pokedex_data"] = { getEntry = function(sp)
    return ({ [95] = { heightDm = 88 }, [63] = { heightDm = 9 } })[sp] or { heightDm = 0 } end }
  check(math.abs(A.dexHeightIn({ species = 95 }) - 346.5) < 0.5, "gen3: Onix's Pokedex height (by species id)")
  check(math.abs(A.dexHeightIn({ species = 63 }) - 35.4) < 0.1, "gen3: Abra's")
  check(A.dexHeightIn({ species = 7 }) == nil, "gen3: no entry: nothing")
  package.loaded["src.core.game3.pokedex_data"] = realDex
  check(A.canFly({ species = 18, moves = { { id = "MOVE_FLY" } } }) == true, "gen3: FLY known")
  check(type(A.fieldIdle()) == "boolean", "gen3: field idle answers")
  local Choice = require("src.ui.game3.choice")
  local got = "none"
  local okC, opened = pcall(A.fieldChoice, { "Fly", "Ride", "Cancel" }, function(i) got = i end)
  check(okC and opened == true and Choice.active and #Choice.options == 3, "gen3: the game's own choice opens")
  Choice.cursor = 2
  Choice.confirm()
  check(got == 2, "gen3: its second row is Ride (1-based)", got)
  pcall(A.fieldChoice, { "Ride", "Cancel" }, function(i) got = i end)
  Choice.cancel()
  check(got == nil, "gen3: B is nothing", got)
  check(type(A.biking()) == "boolean" and type(A.surfing()) == "boolean", "gen3: bike / surf answer")
end

-- ---- RIDE on the real free walk: 1.2x the walk's pace ----------------------------
do
  local R = V.require("ride")
  V.ride = R
  R.install()
  local Col = require("src.core.game3.collision")
  local saved = { Col.canEnter, Col.isWalkable, Col.inBounds, Col.behavior }
  Col.inBounds = function(cx, cy) return cx >= 0 and cy >= 0 and cx < 60 and cy < 20 end
  Col.isWalkable = function() return true end
  Col.canEnter = function() return true, nil end
  Col.behavior = Col.behavior or function() return 0 end
  local function paceNow()
    hold({})
    for _ = 1, 30 do frame() end
    Player.cellX, Player.cellY, Player.px, Player.py, Player.moving = 30, 5, 480, 80, false
    hold({ "left" })
    V.followPace = nil
    for _ = 1, 3 do frame() end
    local p = V.followPace
    hold({})
    for _ = 1, 30 do frame() end
    return p
  end
  local okW, walk = pcall(paceNow)
  F.groundRide.on, F.groundRide.art = true, {}
  local okR, ride = pcall(paceNow)
  F.groundRide.on, F.groundRide.art = false, nil
  Col.canEnter, Col.isWalkable, Col.inBounds, Col.behavior = saved[1], saved[2], saved[3], saved[4]
  check(okW and okR and walk and ride and math.abs(ride / walk - 1.2) < 1e-6,
    "Gen 3: on its back the free walk's pace is 1.2x the walk's", tostring(walk) .. " / " .. tostring(ride))
end

-- ---- 1.3.1: the ground ride's seat, on the Pokemon's own silhouette --------------
do
  -- a silhouette: rows[y] = { [x] = true } for each opaque px of the boxes
  local function shape(boxes)
    local rows, y0, y1 = {}, nil, nil
    for _, b in ipairs(boxes) do
      for y = b[2], b[4] do
        rows[y] = rows[y] or {}
        for x = b[1], b[3] do rows[y][x] = true end
        y0 = (y0 and math.min(y0, y)) or y
        y1 = (y1 and math.max(y1, y)) or y
      end
    end
    return rows, y0, y1
  end
  -- feet on row 100, centre column 50
  -- an upright Pokemon facing left: a head up front (x 40-49, rows 70-79),
  -- its body below and behind (x 40-61, rows 80-99)
  local rows, y0, y1 = shape({ { 40, 70, 49, 79 }, { 40, 80, 61, 99 } })
  local side = F.rideSeat(rows, y0, y1, "left", 100, 50)
  check(side and side.seatH < 30 * 0.7 and side.seatH >= 30 * F.RIDE_SEAT_MIN,
    "an upright one, side on: the seat is its back, not its head", side and side.seatH)
  check(side.dx > 0 and not side.behind, "...shifted toward the tail (facing left: to the right), drawn over it", side.dx)
  local right = F.rideSeat(rows, y0, y1, "right", 100, 50)
  check(right.dx <= 0 or right.dx < side.dx, "facing right, the seat shifts the other way")
  local down = F.rideSeat(rows, y0, y1, "down", 100, 50)
  check(down.behind and down.topC == 30, "coming toward you: the rider behind it, its top known")
  local up = F.rideSeat(rows, y0, y1, "up", 100, 50)
  check(not up.behind and up.seatH < down.seatH, "going away: over its back, lower than coming toward you")
  -- a four-legged one facing left: a head up front, a long flat back
  rows, y0, y1 = shape({ { 20, 72, 29, 81 }, { 20, 82, 79, 91 }, { 22, 92, 25, 99 }, { 74, 92, 77, 99 } })
  local quad = F.rideSeat(rows, y0, y1, "left", 100, 50)
  check(quad.seatH >= 16 and quad.seatH <= 19, "a four-legged one: the seat on its back line", quad.seatH)
  check(F.rideSeat({}, nil, nil, "left", 100, 50) == nil, "nothing drawn: nothing measured")
  -- a narrow upright one, side on: no back clear of its head, so the rider
  -- sits behind it, its head in front
  rows, y0, y1 = shape({ { 46, 66, 53, 75 }, { 46, 76, 53, 99 } })
  local narrow = F.rideSeat(rows, y0, y1, "left", 100, 50)
  local r0 = math.floor(50 + narrow.dx - F.RIDER_W / 2)
  local over = math.min(r0 + F.RIDER_W - 1, 49) - math.max(r0, 46) + 1
  check(narrow.behind == true or over < F.RIDE_HEAD_OVER,
    "a narrow upright one side on: never over its head (seated back off it, or behind it)", narrow.dx)
  -- a long one: the seat moves back off its head while there's body under it
  rows, y0, y1 = shape({ { 30, 70, 41, 81 }, { 30, 82, 79, 99 } })
  local long = F.rideSeat(rows, y0, y1, "left", 100, 50)
  check(not long.behind and long.dx > 0 and 50 + long.dx - F.RIDER_W / 2 > 41,
    "a long one: seated clear of its head, on its back", long.dx)
  check(F.RIDE_SEAT_STYLES.hgss and F.RIDE_SEAT_STYLES.pmd and not F.RIDE_SEAT_STYLES.gbc
    and not F.RIDE_SEAT_STYLES.gba and not F.RIDE_SEAT_STYLES.icon,
    "HG/SS and PMD art seated on its back; GBC / GBA sprites and icons as in 1.3.0")
  local fb = F.rideSeatOf(32, "down")
  check(fb.behind and F.rideSeatOf(32, "left").dx > 0, "unmeasured art: the same poses from its height")
end

H.report("flight_gen3")
