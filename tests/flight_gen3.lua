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
Collision.scriptConnection = function(_, fx, fy, d)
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
OwSprites.draw = function(_, px, py) riderDraws[#riderDraws + 1] = { px, py, H.scissorNow() }; return true end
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
local function pmdRenderer(dex)
  return { isPmd = true, dex = dex, clock = 0,
    advanceAs = function(self, anim) self.anim = anim; self.clock = self.clock + 1 end,
    headLift = function() return 30 end,
    draw = function(self, x, y, camX, camY, facing)
      wohDraws[#wohDraws + 1] = { x = x, y = y, camX = camX, facing = facing, anim = self.anim }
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
  self.key = (tonumber(mon.species) == 383) and 18 or tonumber(mon.species)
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
-- answer the GBA multichoice box: 1 FLIGHT, 2 MAP, nil = B
local function answer(i)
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
check(#executed == 1 and executed[1].action == "fly" and not Choice.isOpen() and F.phase() == "idle",
  "diving: the game's own FLY, no prompt")
Player.underwater = false
-- surfing: the question, and FLIGHT takes off from the Pokemon's back
Player.surfing = true
rows[1].onSelect(mon, game)
check(Choice.isOpen(), "surfing: FLY still asks FLIGHT or MAP")
answer(1)
check(F.phase() == "rise" and Player.surfing == false, "surfing: FLIGHT takes off, the surf blob gone")
F.abort("test")
-- the prompt: the field's own multichoice box, FLIGHT / MAP
rows[1].onSelect(mon, game)
check(Choice.isOpen() and Choice.options and Choice.options[1] == "FLIGHT" and Choice.options[2] == "MAP"
  and #Choice.options == 2, "FLY asks FLIGHT or MAP")
check(Choice.cursor == 1, "FLIGHT first")
answer(nil)
check(not Choice.isOpen() and F.phase() == "idle" and #executed == 1, "B: nothing happens")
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

-- ---- the ride's draw -------------------------------------------------------------------------------
H.recordGraphics()
riderDraws = {}
local okD, errD = pcall(OwSprites.draw, 5, Player.px, Player.py, Player.px - 112, Player.py - 72, "right", 0, false)
check(okD, "ride draws", errD)
check(#wohDraws > 0 and wohDraws[#wohDraws].anim == "fly", "PMD mount in its fly animation",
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
  local realWalk = Collision.isWalkable
  Collision.isWalkable = function(cx, cy) return not blocked[cx .. "," .. cy] and realWalk(cx, cy) end
  Collision._widthCells, Collision._heightCells = 20, 20
  local layout = { _revision = 0, midAt = function(_, x, y) return mids[x .. "," .. y] or 1 end }
  Collision._mapDef = { pair = "General__Petalburg", midLayout = layout }
  check(V.flightArm.perchKind(5, 5) == "roof", "Emerald: a General house-roof metatile is a roof perch")
  check(V.flightArm.perchKind(15, 3) == "rock", "a whole rock in one cell is a rock perch")
  check(V.flightArm.perchKind(16, 3) == nil, "a quarter of a big rock is not")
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

H.report("flight_gen3")
