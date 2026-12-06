-- FLIGHT on Gen 2 (Gold / Silver / Crystal): the real Free Roam arm on a
-- stand-in World (as tests/gen2walk.lua does), the real FieldMoves FLY gate,
-- the real Map.connectionLanding, the real gen2 Player draw; Vivid Worlds
-- OG's art through its real export shape.
--   luajit flight_gen2.lua <mod dir> [Untamed Tohjo dir]   (from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check

local calls = {}
local function spy(name, ret) return function() calls[name] = (calls[name] or 0) + 1; return ret end end
local World = {
  pollInput = function() end,
  stepBody = function(self)
    calls.stepBody = (calls.stepBody or 0) + 1
    -- the native per-frame trainer check, as the real stepBody makes it
    if self:checkTrainerBattle() then calls.battle = (calls.battle or 0) + 1 end
  end,
  draw = function() end,
  checkTrainerBattle = spy("checkTrainerBattle", true),
  checkWarpOnArrive = spy("checkWarpOnArrive", true),
  tryCoordScript = spy("tryCoordScript", true),
  countStep = spy("countStep", true),
  tryWildEncounter = spy("tryWildEncounter", true),
  interact = spy("interact", true),
  drawPersonEntry = function(_, entry) calls.personDrawn = (calls.personDrawn or 0) + 1; return entry end,
}
package.loaded["src.world.gen2.World"] = World
local sounds = {}
local Sound = require("src.core.Sound")
Sound.playCry = function(_, species) sounds[#sounds + 1] = "cry:" .. tostring(species) end
package.loaded["src.core.FixedStep"] = { discardCatchup = function() end }

-- Vivid Worlds OG, by its real exports: enginePatch.nationalFor and the
-- renderer factory it hands its voxel sheets
local vwogDraws, made = {}, {}
local function vwogRenderer(key, shiny, style)
  made[#made + 1] = { key = key, shiny = shiny, style = style }
  return { imagePath = function() return "hgss/" .. key .. ".png" end,
    headLift = function() return 28 end,
    draw = function(_, x, y, camX, camY, facing, pose)
      vwogDraws[#vwogDraws + 1] = { x = x, y = y, camX = camX, camY = camY, facing = facing, pose = pose }
    end }
end
local others = { vivid_worlds_og = { exports = { enginePatch = {
  nationalFor = function(species) return species == "NOCTOWL" and 164 or nil end,
  voxelSheets = { deps = { makeRenderer = vwogRenderer } } } } } }
local Game = require("src.core.Game")
Game.mods = { modOptions = { vivid_worlds_og = { sprite_style = "followers" } }, optionSchemas = {}, mods = {} }

local selects = 0
package.loaded["src.core.Game2"] = { useSelectItem = function() selects = selects + 1 end }
local opts = { enabled = true, analog = true, diagonals = true, follower = "free", flight = true }
local mod = H.newMod("Free-Roam", opts, others)
local V = H.newV(dir, mod, opts, 2)
V.flight = V.require("flight")
local arm = V.require("gen2")
arm.install(V)
V.flight.install()
local F = V.flight
check(V.flightArm ~= nil, "gen2 adapter handed over")
local FieldMoves = require("src.world.gen2.FieldMoves")
local PlayerG2 = require("src.world.gen2.Player")
local MapG = require("src.world.gen2.Map")

local lake = {}
local tileCodes = {}
for y = 8, 12 do for x = 8, 14 do lake[x .. "," .. y] = true end end
local function newMap(id)
  local m = { id = id }
  function m:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < 20 and cy < 20 end
  function m:isWalkable(cx, cy) return not lake[cx .. "," .. cy] end
  -- Gold's own collision bytes: water 0x21, a warp 0x70 (walkable!), ice
  -- 0x23, plain land 0x00
  function m:cellCollision(cx, cy)
    if lake[cx .. "," .. cy] then return 0x21 end
    return tileCodes[cx .. "," .. cy] or 0x00
  end
  function m:connection(c)
    if c == "east" and id == "ROUTE_29" then return { mapId = "ROUTE_30", offset = 0 } end
    if c == "east" and id == "ROUTE_30" then return { mapId = "ROUTE_31", offset = 0 } end
    if c == "south" and id == "ROUTE_30" then return { mapId = "ROUTE_32", offset = 0 } end
  end
  return m
end

local inp = H.newInput()
local fakeSprite = { draws = {} }
function fakeSprite:draw(px, py) self.draws[#self.draws + 1] = { px, py, H.scissorNow() } end
local p = setmetatable({ cellX = 3, cellY = 3, px = 48, py = 48, facing = "down", moving = false,
  animClock = 0, turnTimer = 0, sprite = fakeSprite }, { __index = PlayerG2 })
local texts = {}
local stackStates = {}
local usedFieldMove
local partyMenu = { party = true,
  exitToField = function() stackStates = {} end,
  useFieldMove = function(_, id) usedFieldMove = id end }
local game = { stack = { top = function() return stackStates[#stackStates] end,
  push = function(_, st) stackStates[#stackStates + 1] = st end,
  pop = function() table.remove(stackStates) end,
  clear = function() stackStates = {} end },
  input = inp, data = { pokemon = { NOCTOWL = { name = "NOCTOWL", dex = 164 } } } }
local w = setmetatable({ map = newMap("ROUTE_29"), player = p, game = game, entities = { p }, npcs = {},
  playerState = FieldMoves.PLAYER_NORMAL, maps = { ROUTE_30 = { width = 10, height = 10 },
    ROUTE_31 = { width = 10, height = 10 }, ROUTE_32 = { width = 10, height = 10 } },
  busy = function() return false end,
  fieldContext = function(_, m)
    return { save = { player = { badges = game.badges or {} } }, environment = game.env or "ROUTE", mon = m }
  end,
  romLine = function(_, t) return "LINE:" .. tostring(t) end,
  showText = function(_, t) texts[#texts + 1] = t end,
  bumpSound = function() sounds[#sounds + 1] = "bump" end,
  setMap = function(self, id, cx, cy) self.map = newMap(id); calls.setMap = { id, cx, cy } end,
  applyPlayerState = function(self, st) self.playerState = st end,
  grassAt = function() return nil end,
  npcAt = function() return nil end,
}, { __index = World })
game.world = w
local mon = { species = "NOCTOWL", level = 20, moves = { { id = "FLY" } }, hp = 50, maxHp = 50 }

local function frame() w:pollInput(inp); w:stepBody(); inp:clearPresses() end
local function hold(keys) inp.held = {}; for _, k in ipairs(keys) do inp.held[k] = true end end
local function teleport(x, z) F.state.x, F.state.z = x, z; V.flightArm.write(x, z, F.state.facing) end
frame()

-- ---- the party menu (Gold's rows: id + fieldMove) -------------------------------------
local submenu = mod.hookFns["ui.party.submenu"]
local vanilla = { { id = "FLY", label = "FLY", fieldMove = true }, { id = "SURF", label = "SURF", fieldMove = true },
  { id = "STATS", label = "STATS" }, { id = "CANCEL", label = "CANCEL" } }
local rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
check(rows[1].onSelect ~= nil and not rows[1].fieldMove and rows[1].id == "FREE_ROAM_FLIGHT", "FLY row taken over")
check(rows[2].id == "SURF", "SURF untouched on the ground")
local qol = submenu(function(_, items) return items end, game, { { label = "FLY", move = "FLY" } }, mon, { battle = false })
check(qol[1].onSelect ~= nil, "QoL Comp's phantom FLY row taken over")

-- answer the FLIGHT / MAP prompt on top of the stack (it pops itself, as
-- src/ui/Menu does): 1 FLIGHT, 2 MAP, nil = B
local function answer(i)
  local m = stackStates[#stackStates]
  table.remove(stackStates)
  if i then m.items[i].onSelect() elseif m.onCancel then m.onCancel() end
end
local function fly(r) stackStates = { partyMenu }; r[1].onSelect(mon, game); answer(1) end

-- ---- the gate: STORMBADGE, then a ROUTE or TOWN ------------------------------------------
stackStates = { partyMenu }
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and texts[#texts] == "LINE:" .. FieldMoves.TEXT.BADGE_REQUIRED, "no STORMBADGE: refused",
  texts[#texts])
game.badges = { STORM = true }
game.env = "INDOOR"
rows[1].onSelect(mon, game)
check(F.phase() == "idle" and texts[#texts] == "LINE:" .. FieldMoves.TEXT.CANT_USE_HERE, "indoors: refused")
game.env = "ROUTE"
-- surfing: the question all the same, and FLIGHT takes off from the
-- Pokemon's back (PLAYER_NORMAL)
w.playerState = FieldMoves.PLAYER_SURF
stackStates = { partyMenu }
rows[1].onSelect(mon, game)
check(usedFieldMove == nil and #stackStates == 2 and stackStates[2].items
  and stackStates[2].items[1].label == "FLIGHT" and F.phase() == "idle", "surfing: FLY still asks FLIGHT or MAP")
answer(1)
check(F.phase() == "rise" and w.playerState == FieldMoves.PLAYER_NORMAL, "surfing: FLIGHT takes off, off the surf")
F.abort("test")
stackStates = { partyMenu }
-- the prompt
w.playerState = FieldMoves.PLAYER_BIKE
rows[1].onSelect(mon, game)
local prompt = stackStates[#stackStates]
check(prompt and prompt.items and prompt.items[1].label == "FLIGHT" and prompt.items[2].label == "MAP",
  "FLY asks FLIGHT or MAP")
answer(nil)
check(F.phase() == "idle" and stackStates[#stackStates] == partyMenu, "B: back to the party menu")
rows[1].onSelect(mon, game)
answer(2)
check(usedFieldMove == "FLY" and F.phase() == "idle", "MAP: Gold's own FLY (its fly map and fly-out)")
rows[1].onSelect(mon, game)
answer(1)
check(F.phase() == "rise", "FLIGHT: takeoff", F.phase())
check(#stackStates == 0, "menus closed")
check(w.playerState == FieldMoves.PLAYER_NORMAL, "off the bicycle")
check(F.state.art and F.state.art.source == "vivid_worlds_og", "Vivid Worlds OG's art carries", F.state.art and F.state.art.source)
check(made[1] and made[1].key == 164 and made[1].style == "followers", "its renderer for #164 in its chosen style (GBC)")
check(F.state.art and F.state.art.style == "gbc", "style recorded as GBC")
calls = {}
for _ = 1, F.RISE_FRAMES do frame() end
check(F.phase() == "air", "airborne")

-- ---- motion ------------------------------------------------------------------------------
local x0, z0 = V.flightArm.center()
hold({ "left", "down" })
for _ = 1, 20 do frame() end
local x1, z1 = V.flightArm.center()
check(H.near(x0 - x1, z1 - z0, 0.01) and H.near(z1 - z0, 20 * F.PACE / math.sqrt(2), 0.05), "diagonal: a true 45")
inp.held = { right = true, a = true }
x0 = V.flightArm.center()
for _ = 1, 10 do frame() end
x1 = V.flightArm.center()
check(H.near(x1 - x0, 10 * F.PACE * F.BOOST, 0.05), "A held: the burst of speed", x1 - x0)
check(not calls.battle, "no trainer battle from the sky")
check(mod.hookFns["save.write"](function() return true end) == false, "a save mid-air is refused")
local startShown = mod.hookFns["ui.start_menu.items"](function(_, items) return items end, game,
  { { id = "pokemon" , label = "POKéMON" }, { id = "save", label = "SAVE" }, { id = "quit", label = "QUIT" } })
local said
game.say = function(_, t) said = t end
startShown[2].onSelect(game)
game.say = nil
check(#startShown == 3 and startShown[2].id == "save" and said == F.LAND_FIRST,
  "SAVE in the air: Gold's own text box says \"Land first\"", said)
check(w:interact() == false, "nobody talked to from the sky")
package.loaded["src.core.Game2"].useSelectItem({})
check(selects == 0, "the SELECT item (bicycle) waits while airborne")

-- ---- over water and across the east edge, stepless ----------------------------------------
teleport(6 * 16 + 8, 10 * 16 + 8)
hold({ "right" })
for _ = 1, 40 do frame() end
check(p.cellX > 8, "over the lake")
teleport(18 * 16 + 8, 4 * 16 + 8)
local crossed = false
for _ = 1, 30 do frame(); if w.map.id == "ROUTE_30" then crossed = true end end
check(crossed and calls.setMap and calls.setMap[1] == "ROUTE_30", "crossed east into ROUTE_30")
check(calls.setMap and calls.setMap[2] == 0 and calls.setMap[3] == 4, "the engine's own landing cell", calls.setMap and
  (calls.setMap[2] .. "," .. calls.setMap[3]))
check(not p.moving, "no step: nothing lands at the seam")
check(not calls.checkWarpOnArrive and not calls.tryWildEncounter and not calls.countStep, "no arrival work")
check(F.airborne() and p.cellX >= 0 and p.cellX < 5, "flying on in ROUTE_30", p.cellX)
check(w.map.id == "ROUTE_30", "parked past the edge, never thrown on through ROUTE_30's own east edge", w.map.id)
-- stop the moment the seam is crossed, then turn: parked one cell outside
-- ROUTE_30, a turn must never take its south (or east) connection
for _, turn in ipairs({ { "down" }, { "up" }, { "down", "left" } }) do
  w.map = newMap("ROUTE_29")
  F.state.mapKey = "ROUTE_29"           -- (a test's map swap, not a warp)
  teleport(19 * 16 + 14, 4 * 16 + 8)
  hold({ "right" })
  for _ = 1, 8 do
    frame()
    if w.map.id == "ROUTE_30" then break end
  end
  hold(turn)
  for _ = 1, 10 do frame() end
  check(w.map.id == "ROUTE_30", "parked past the seam, turning " .. table.concat(turn, "+")
    .. " stays in ROUTE_30", w.map.id)
end

-- every sub-cell offset across the seam: still one crossing, on into the map
for off = 0, 14, 2 do
  w.map = newMap("ROUTE_29")
  F.state.mapKey = "ROUTE_29"           -- (a test's map swap, not a warp)
  teleport(19 * 16 + off, 4 * 16 + 8)
  hold({ "right" })
  for _ = 1, 12 do frame() end
  if w.map.id ~= "ROUTE_30" or p.cellX < 0 or p.cellX > 4 then
    check(false, "crossing from offset " .. off, w.map.id .. " cell " .. p.cellX)
  end
end
check(true, "one clean crossing from every offset in the edge cell")

-- ---- the ride's draw -------------------------------------------------------------------------
H.recordGraphics()
fakeSprite.draws = {}
local okD, errD = pcall(p.draw, p, 100, 50, 3)
check(okD, "ride draws", errD)
check(#vwogDraws > 0 and vwogDraws[#vwogDraws].camX == 0, "mount drawn in Gold's own player space")
local last = vwogDraws[#vwogDraws]
check(last and (last.pose == "walkA" or last.pose == "walkB"), "wing beat pose", last and last.pose)
check(last and last.facing == "right", "mount faces the heading", last and last.facing)
local r = fakeSprite.draws[#fakeSprite.draws]
check(r ~= nil, "rider drawn by the player's own draw")
if r then
  check(r[2] < p.py - F.altitude(), "rider lifted onto its back", r[2] - p.py)
  check(r[3] ~= nil, "rider clipped while seated")
end
check(H.depth() == 0, "graphics stack balanced", H.depth())
check(H.scissorNow() == nil, "scissor restored")

-- the bob: mount and rider move together, pixel for pixel, beat for beat
local gapSeen, gapSame, bobbed = nil, true, {}
for _ = 1, 40 do
  frame()
  fakeSprite.draws = {}
  pcall(p.draw, p, 100, 50, 3)
  local rr, mm = fakeSprite.draws[#fakeSprite.draws], vwogDraws[#vwogDraws]
  if rr and mm then
    local gap = rr[2] - mm.y
    if gapSeen == nil then gapSeen = gap elseif gap ~= gapSeen then gapSame = false end
    bobbed[F.state.art.beat] = F.altitude()
  end
end
check(gapSame, "rider and mount never drift apart (Crystal's jitter)")
-- a follower the map seam makes anew mid-flight (Vivid Worlds OG's on Gold's
-- follower npc): the world never draws it, not even on its first frame
calls.personDrawn = 0
w:drawPersonEntry({ entity = { pikachuFollower = true } })
check(calls.personDrawn == 0, "a follower made mid-flight is not drawn (no pop-in at a map seam)")
w:drawPersonEntry({ entity = { name = "YOUNGSTER" } })
check(calls.personDrawn == 1, "everyone else is drawn as ever")
check(bobbed[0] and bobbed[1] and bobbed[1] - bobbed[0] == F.BOB, "the bob rides the wing beat")

-- B over water: a dip, and the flight goes on; the same over a warp tile
-- and over ice (Gold's collision bytes say so, whatever the map)
for _, spot in ipairs({ { 10, 10, "water" }, { 2, 2, "warp", 0x70 }, { 3, 2, "ice", 0x23 } }) do
  if spot[4] then tileCodes[spot[1] .. "," .. spot[2]] = spot[4] end
  teleport(spot[1] * 16 + 8, spot[2] * 16 + 8)
  hold({}); frame()
  local before = F.altitude()
  inp.pressedNow = { b = true }; frame()
  local low = F.altitude()
  for _ = 1, F.DIP_FRAMES do frame(); low = math.min(low, F.altitude()) end
  for _ = 1, 4 do frame() end
  check(F.phase() == "air" and low < before - 3 and p.cellX == spot[1], "no landing on " .. spot[3] .. ": a dip",
    F.phase() .. " " .. before .. "->" .. low)
end
tileCodes = {}
teleport(2 * 16 + 8, 2 * 16 + 8)

-- ---- landing ------------------------------------------------------------------------------------
hold({})
inp.pressedNow = { b = true }; frame()
for _ = 1, 60 do frame() end
check(F.phase() == "idle", "landed")
check(p.px == p.cellX * 16 and p.py == p.cellY * 16, "on the grid of its cell")
check(p.cellX == 2 and p.cellY == 2, "straight down, onto the cell below", p.cellX .. "," .. p.cellY)
-- the game's Fly picked while airborne (its animation starting) ends the flight
rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
fly(rows)
check(F.phase() == "rise", "takeoff again")
w.flyAnim = { phase = 1 }
frame()
check(F.phase() == "idle", "the game's Fly ends the flight")
w.flyAnim = nil
-- a map loaded by something else (a warp) ends it too
fly(rows)
frame()
w.map = newMap("CHERRYGROVE")
frame()
check(F.phase() == "idle", "a warp ends the flight")

-- Crystal's party icon as the mount (no follower mod): its two frames follow
-- the shared wing beat through Gold's own PartyMenu:iconFrame, not the
-- party menu's fast hop clock (the jitter seen on Crystal)
do
  local MountM = V.require("mount")
  local GenPM = require("src.ui.gen2.PartyMenu")
  local crobat = { species = "CROBAT", hp = 80, maxHp = 80 }
  local art2 = MountM.SOURCES.iconGen2({ data = { gen2Icons = { icons = {} } } }, crobat)
  check(art2 ~= nil, "Crystal icon mount builds")
  if art2 then
    local flips, last, agree = 0, nil, true
    for clock = 0, 59 do
      art2:tick(clock)
      local fr = GenPM.iconFrame(art2.stub, crobat)
      if fr ~= art2.beat then agree = false end
      if last ~= nil and fr ~= last then flips = flips + 1 end
      last = fr
    end
    check(agree, "the icon's frame is the beat the bob rides")
    local want, lastB = 0, nil
    for clock = 0, 59 do
      local b = math.floor(clock / MountM.FLAP_TICKS) % 2
      if lastB ~= nil and b ~= lastB then want = want + 1 end
      lastB = b
    end
    check(flips == want, "a wing beat every " .. MountM.FLAP_TICKS .. " frames", flips)
    check(MountM.FLAP_TICKS == 10.5, "the beat 5% slower than 10 frames")
  end
end

-- ---- perches: whole ROOF-palette cells, the buoy rocks, and their edges ----------------------
do
  local Runtime = require("src.mods.Runtime")
  local realWants, realCall = Runtime.wantsHook, Runtime.call
  Runtime.wantsHook = function(name) return mod.hookFns[name] ~= nil end
  Runtime.call = function(name, base, ...)
    local f = mod.hookFns[name]
    if f then return f(base, ...) end
    return base(...)
  end
  F.abort("test")
  -- (5,5) and (6,5): whole roof cells; (7,5): one ROOF tile of four; (15,3): COLL_BUOY rocks
  local roofs = { ["5,5"] = "whole", ["6,5"] = "whole", ["7,5"] = "part" }
  local m = newMap("ROUTE_29")
  local baseColl = m.cellCollision
  m.isWalkable = function(_, x, y) return roofs[x .. "," .. y] == nil and not lake[x .. "," .. y]
    and not (x == 15 and y == 3) end
  m.cellCollision = function(self, x, y)
    if roofs[x .. "," .. y] then return 0x07 end
    if x == 15 and y == 3 then return 0x27 end
    return baseColl(self, x, y)
  end
  m.tileAt = function(_, tx, ty)
    local kind = roofs[math.floor(tx / 2) .. "," .. math.floor(ty / 2)]
    if kind == "whole" or (kind == "part" and tx % 2 == 0 and ty % 2 == 0) then return 0x10 end
    return 0x01
  end
  local pals = {}
  for i = 1, 256 do pals[i] = 1 end
  pals[0x10 + 1] = 7                      -- the ROOF palette (slot 7)
  m.tileset = { tilePalettes = pals }
  w.map = m
  check(V.flightArm.perchKind(5, 5) == "roof", "a whole ROOF-palette cell is a perch")
  check(V.flightArm.perchKind(7, 5) == nil, "a cell with one roof tile is not")
  check(V.flightArm.perchKind(15, 3) == "rock", "COLL_BUOY (the four small rocks) is a rock perch")
  check(V.flightArm.perchKind(3, 3) == nil, "plain ground is not a perch")
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  teleport(15 * 16 + 8, 3 * 16 + 8)
  hold({}); inp.pressedNow = { b = true }; frame()
  for _ = 1, 60 do frame() end
  check(F.perched() and F.state.perch.kind == "rock" and p.cellX == 15 and p.cellY == 3, "landed on the rocks")
  hold({ "left" })
  for _ = 1, 40 do frame() end
  hold({}); for _ = 1, 10 do frame() end
  check(p.cellX == 15 and p.cellY == 3 and F.perched(), "a rock is one cell: no stepping off into the water")
  check(w:interact() == false and w:checkTrainerBattle() == false, "perched: nobody talked to, no trainer")
  fly(submenu(function(_, items) return items end, game, vanilla, mon, { battle = false }))
  check(F.phase() == "rise" and not F.perched(), "takes off from the rocks")
  for _ = 1, F.RISE_FRAMES do frame() end
  teleport(5 * 16 + 8, 5 * 16 + 8)
  hold({}); inp.pressedNow = { b = true }; frame()
  for _ = 1, 60 do frame() end
  check(F.perched() and F.state.perch.kind == "roof" and p.cellX == 5, "landed on the roof")
  hold({ "right" })
  for _ = 1, 80 do frame() end
  hold({}); for _ = 1, 10 do frame() end
  check(p.cellX == 6 and p.cellY == 5 and F.perched(), "walks the roof to its edge and stops", p.cellX .. "," .. p.cellY)
  local seenS
  mod.hookFns["save.write"](function() seenS = { p.cellX, p.cellY }; return true end)
  check(seenS and roofs[seenS[1] .. "," .. seenS[2]] == nil, "a save on the roof records the ground",
    seenS and (seenS[1] .. "," .. seenS[2]))
  mod.eventFns["save.writing"]()
  check(p.cellX == 6 and F.perched(), "back on the roof after the save")
  mod.eventFns["save.loaded"]()
  check(not F.perched(), "a loaded game ends the perch")
  Runtime.wantsHook, Runtime.call = realWants, realCall
end

-- Untamed Tohjo's real atlas parses (its own repo checkout)
local Mount = V.require("mount")
local fh = arg[2] and io.open(arg[2] .. "/assets/mon/atlas.json")
if fh then
  local atlas = Mount._parseTohjoAtlas(fh:read("*a"))
  fh:close()
  local n = 0
  for _ in pairs(atlas) do n = n + 1 end
  check(n >= 251 and atlas["164"] and atlas["164"].x and #atlas["164"].normal == 2, "Untamed Tohjo atlas: every entry", n)
  check(atlas["25"] and #atlas["25"].shiny == 2, "Untamed Tohjo atlas: shiny palettes")
end

H.report("flight_gen2")
