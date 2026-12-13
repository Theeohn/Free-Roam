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
  flyTo = function(self, spawn) self._flewTo = spawn end,
  pollInput = function() end,
  stepBody = function(self)
    calls.stepBody = (calls.stepBody or 0) + 1
    -- the native per-frame trainer check, as the real stepBody makes it
    if self:checkTrainerBattle() then calls.battle = (calls.battle or 0) + 1 end
    -- .CheckTile, as the real stepBody runs it: a door underfoot forces DOWN
    local pl = self.player
    if pl and not pl.moving then
      local Perm = require("src.world.gen2.Permissions")
      if Perm.doorForcedDirection(self:playerCollision()) then
        calls.doorForced = (calls.doorForced or 0) + 1
      end
    end
  end,
  playerCollision = function(self)
    return self.map:cellCollision(self.player.cellX, self.player.cellY)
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
  -- its sheets by presentation, as SpriteSource resolves them: NOCTOWL (164)
  -- has a hovering sheet, LAPRAS (131) a swimming one; anything else falls
  -- back to its land sheet
  return { presentation = "land",
    imagePath = function(self)
      local pres = self.presentation
      -- (its GBC style's sheets live under gsc/, HG/SS's under true_size18/)
      local root = style == "followers" and "assets/gsc/" or "assets/true_size18/"
      if pres == "levitates" and key == 164 then return root .. "levitates/164-normal.png" end
      if pres == "swimming" and key == 131 then return root .. "swimming/131-normal.png" end
      return root .. (style == "followers" and "" or "hgss/") .. key .. "-normal.png"
    end,
    headLift = function() return 28 end,
    draw = function(self, x, y, camX, camY, facing, pose)
      vwogDraws[#vwogDraws + 1] = { x = x, y = y, camX = camX, camY = camY, facing = facing, pose = pose,
        presentation = self.presentation, scissor = H.scissorNow() }
    end }
end
local others = { vivid_worlds_og = { exports = { enginePatch = {
  nationalFor = function(species)
    return (species == "NOCTOWL" and 164) or (species == "LAPRAS" and 131) or (species == "SLOWPOKE" and 79) or nil
  end,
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
local backWest = false      -- ROUTE_30's west connection back to ROUTE_29
for y = 8, 12 do for x = 8, 14 do lake[x .. "," .. y] = true end end
local function newMap(id)
  local m = { id = id, widthCells = 20, heightCells = 20 }
  function m:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < 20 and cy < 20 end
  function m:isWalkable(cx, cy) return not lake[cx .. "," .. cy] end
  -- Gold's own collision bytes: water 0x21, a warp 0x70 (walkable!), ice
  -- 0x23, plain land 0x00
  function m:cellCollision(cx, cy)
    if lake[cx .. "," .. cy] then return 0x21 end
    return tileCodes[cx .. "," .. cy] or 0x00
  end
  function m:connection(c)
    if c == "west" and id == "ROUTE_30" and backWest then return { mapId = "ROUTE_29", offset = 0 } end
    if c == "east" and id == "ROUTE_29" then return { mapId = "ROUTE_30", offset = 0 } end
    if c == "east" and id == "ROUTE_30" then return { mapId = "ROUTE_31", offset = 0 } end
    if c == "south" and id == "ROUTE_30" then return { mapId = "ROUTE_32", offset = 0 } end
  end
  return m
end

local inp = H.newInput()
local fakeSprite = { draws = {} }
function fakeSprite:draw(px, py, ...)
  local oamRow = select(9, ...)
  self.draws[#self.draws + 1] = { px, py, H.scissorNow(), oamRow }
end
local p = setmetatable({ cellX = 3, cellY = 3, px = 48, py = 48, facing = "down", moving = false,
  animClock = 0, turnTimer = 0, sprite = fakeSprite }, { __index = PlayerG2 })
local texts = {}
local stackStates = {}
local usedFieldMove
-- Gold's party menu, by its real shape: the submenu FLY was picked from
-- (src/ui/gen2/PartyMenu.lua: self.submenu, updateSubmenu, closeSubmenu)
local partyMenu = { party = {}, index = 1,
  updateSubmenu = function() end,
  closeSubmenu = function(self) self.submenu = nil end,
  exitToField = function() stackStates = {} end,
  useFieldMove = function(_, id) usedFieldMove = id end }
local game = { stack = { top = function() return stackStates[#stackStates] end,
  push = function(_, st) stackStates[#stackStates + 1] = st end,
  pop = function() table.remove(stackStates) end,
  clear = function() stackStates = {} end },
  input = inp, data = { pokemon = { NOCTOWL = { name = "NOCTOWL", dex = 164 } } } }
local w = setmetatable({ map = newMap("ROUTE_29"), player = p, game = game, entities = { p }, npcs = {},
  playerState = FieldMoves.PLAYER_NORMAL, maps = { ROUTE_29 = { width = 10, height = 10 },
    ROUTE_30 = { width = 10, height = 10 },
    ROUTE_31 = { width = 10, height = 10 }, ROUTE_32 = { width = 10, height = 10 } },
  busy = function() return false end,
  fieldContext = function(_, m)
    return { save = { player = { badges = game.badges or {} } }, environment = game.env or "ROUTE", mon = m }
  end,
  romLine = function(_, t) return "LINE:" .. tostring(t) end,
  showText = function(_, t) texts[#texts + 1] = t end,
  bumpSound = function() sounds[#sounds + 1] = "bump" end,
  setMap = function(self, id, cx, cy)
    self.map = newMap(id); calls.setMap = { id, cx, cy }
    -- (map_setup.asm's CheckUpdatePlayerSprite: CheckOnWater on the landing cell)
    if self.landOnWater then
      self.playerState = require("src.world.gen2.Bike").mapSetupState(self.playerState, "TOWN", false, true)
    end
  end,
  applyPlayerState = function(self, st) self.playerState = st end,
  grassAt = function() return nil end,
  npcAt = function() return nil end,
}, { __index = World })
game.world = w
local mon = { species = "NOCTOWL", level = 20, moves = { { id = "FLY" } }, hp = 50, maxHp = 50 }
partyMenu.party = { mon }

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
  if m and m.submenu then
    -- Gold's submenu: A closes it and runs the row; B only closes it
    local sm = m.submenu
    m:closeSubmenu()
    if i then sm.items[i].onSelect(sm.mon, game) end
    return
  end
  table.remove(stackStates)
  if i then m.items[i].onSelect() elseif m.onCancel then m.onCancel() end
end
-- the prompt's two rows, wherever they are shown
local function promptItems()
  local m = stackStates[#stackStates]
  if m and m.submenu then return m.submenu.items end
  return m and m.items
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
check(usedFieldMove == nil and #stackStates == 1 and promptItems()
  and promptItems()[1].label == "FLIGHT" and F.phase() == "idle", "surfing: FLY still asks FLIGHT or MAP")
answer(1)
check(F.phase() == "rise" and w.playerState == FieldMoves.PLAYER_NORMAL, "surfing: FLIGHT takes off, off the surf")
F.abort("test")
stackStates = { partyMenu }
-- the prompt
w.playerState = FieldMoves.PLAYER_BIKE
rows[1].onSelect(mon, game)
local prompt = promptItems()
check(prompt and prompt[1].label == "FLIGHT" and prompt[2].label == "MAP" and #prompt == 2,
  "FLY asks FLIGHT or MAP")
check(stackStates[#stackStates] == partyMenu and partyMenu.submenu and partyMenu.submenu.mon == mon,
  "asked in Gold's own submenu box, over the party menu (nothing pushed over it)")
answer(nil)
check(F.phase() == "idle" and stackStates[#stackStates] == partyMenu and partyMenu.submenu == nil,
  "B: back to the party menu")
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
w.landOnWater = true      -- (the seam lands over water: Goldenrod west, onto Route 34's pond)
local stateBefore = w.playerState
for _ = 1, 30 do frame(); if w.map.id == "ROUTE_30" then crossed = true end end
w.landOnWater = nil
check(w.playerState == stateBefore and not FieldMoves.isSurfing(w.playerState),
  "a seam landing over water in the air: never surfing (no surf sprite, no surf music)", w.playerState)
w.playerState = FieldMoves.PLAYER_SURF
frame()
check(w.playerState == FieldMoves.PLAYER_NORMAL, "surfing set by anything else mid-air: undone the next frame",
  w.playerState)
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

-- straight back the way it came: across the seam into ROUTE_30, a cell or
-- two in, then turn round -- back into ROUTE_29 at once (no going deeper first)
do
  backWest = true
  for _, depth in ipairs({ 1, 3, 8 }) do
    w.map = newMap("ROUTE_29")
    F.state.mapKey = "ROUTE_29"
    teleport(19 * 16 + 8, 4 * 16 + 8)
    hold({ "right" })
    local n = 0
    while w.map.id ~= "ROUTE_30" and n < 30 do frame(); n = n + 1 end
    n = 0
    while (p.cellX < depth - 1 or w.map.id ~= "ROUTE_30") and n < 200 do frame(); n = n + 1 end
    local inside = p.cellX
    hold({ "left" })
    n = 0
    while w.map.id == "ROUTE_30" and n < 120 do frame(); n = n + 1 end
    check(w.map.id == "ROUTE_29" and n <= math.ceil((inside + 2) * 16 / F.PACE) + 2,
      "turned round " .. inside .. " cell(s) into ROUTE_30: straight back into ROUTE_29",
      w.map.id .. " after " .. n .. " frames")
    -- and back again the other way
    hold({ "right" })
    n = 0
    while w.map.id == "ROUTE_29" and n < 60 do frame(); n = n + 1 end
    check(w.map.id == "ROUTE_30", "and straight back into ROUTE_30 again", w.map.id)
    -- crossed back from the cell it was parked in: on ROUTE_30's edge cell,
    -- where that cell really is (no jump back a cell)
    check(p.cellX == 0, "on the landing cell, not a cell short of it", p.cellX)
  end
  backWest = false
  hold({})
end

-- ---- the ride's draw -------------------------------------------------------------------------
H.recordGraphics()
fakeSprite.draws = {}
local okD, errD = pcall(p.draw, p, 100, 50, 3)
check(okD, "ride draws", errD)
check(#vwogDraws > 0 and vwogDraws[#vwogDraws].camX == 0, "mount drawn in Gold's own player space")
local last = vwogDraws[#vwogDraws]
check(last and (last.pose == "walkA" or last.pose == "walkB" or last.pose == "stand"), "walk-cycle pose",
  last and last.pose)
check(last and last.facing == "right", "mount faces the heading", last and last.facing)
check(last and last.presentation ~= "levitates", "a hovering sheet (water art, cut at the waterline) never flies",
  last and last.presentation)
local r = fakeSprite.draws[#fakeSprite.draws]
check(r ~= nil, "rider drawn by the player's own draw")
if r then
  check(r[2] < p.py - F.altitude(), "rider lifted onto its back", r[2] - p.py)
  check(r[3] == nil, "rider drawn whole: nothing cut off")
end
check(H.depth() == 0, "graphics stack balanced", H.depth())
check(H.scissorNow() == nil, "scissor restored")

-- (1.3.5) Crystal over tall grass draws you in two passes, "bottom" then
-- "top": the ride draws once, mount and whole rider, not a mount over your
-- first half and then the top of your head
do
  local riders, mounts = #fakeSprite.draws, #vwogDraws
  pcall(p.draw, p, 100, 50, 3, "bottom")
  check(#fakeSprite.draws == riders and #vwogDraws == mounts, "the bottom pass draws nothing of the ride")
  pcall(p.draw, p, 100, 50, 3, "top")
  check(#fakeSprite.draws == riders + 1, "the top pass draws the rider once", #fakeSprite.draws - riders)
  check(fakeSprite.draws[#fakeSprite.draws][4] == nil, "...whole, not as a top half",
    fakeSprite.draws[#fakeSprite.draws][4])
end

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
-- Vivid Worlds OG's own walk cycle in the air: walkA, stand, walkB, stand
do
  local seq, prev = {}, nil
  for _ = 1, 60 do
    frame()
    pcall(p.draw, p, 100, 50, 3)
    local pose = vwogDraws[#vwogDraws].pose
    if pose ~= prev then seq[#seq + 1] = pose; prev = pose end
  end
  local cycle = table.concat(seq, ",")
  check(cycle:find("walkA,stand,walkB,stand", 1, true) or cycle:find("walkB,stand,walkA,stand", 1, true),
    "Vivid Worlds OG's walk cycle while flying (walkA, stand, walkB, stand)", cycle)
  check(bobbed[2] == bobbed[1], "both feet's frames bob alike")
end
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

-- flying over a door: the native loop never reads it (no forced step DOWN)
do
  tileCodes["5,5"] = 0x71   -- COLL_DOOR
  calls.doorForced = 0
  teleport(5 * 16 + 8, 5 * 16 + 8)
  for _ = 1, 10 do frame() end
  check(calls.doorForced == 0 and F.phase() == "air" and p.cellX == 5 and p.cellY == 5 and not p.moving,
    "over a door: no forced step down", tostring(calls.doorForced))
  -- flying across it holds the heading
  hold({ "up" })
  local y0 = F.state.z
  for _ = 1, 20 do frame() end
  check(F.state.z < y0 and calls.doorForced == 0, "flies on across the door", F.state.z - y0)
  hold({})
  check(w:playerCollision() == 0x00 or p.cellY ~= 5, "the World's own read is back after the frame")
  tileCodes = {}
end

-- open water with a SURF mon (and the FOGBADGE): straight down onto its back
do
  local surfer = { species = "LAPRAS", level = 30, moves = { { id = "SURF" } }, hp = 90, maxHp = 90 }
  game.save = { party = { surfer }, player = { badges = {} } }
  check(V.flightArm.surfLandable(10, 10) == false, "no FOGBADGE: no water landing")
  local hadBadges = game.badges
  game.badges = { FOG = true }
  for k, v in pairs(hadBadges or {}) do game.badges[k] = v end
  check(V.flightArm.surfLandable(10, 10) == true, "a SURF mon and the FOGBADGE: may land on the water")
  check(V.flightArm.surfLandable(2, 2) == false, "plain ground is no surf landing")
  teleport(10 * 16 + 8, 10 * 16 + 8)
  hold({}); frame()
  inp.pressedNow = { b = true }; frame()
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and not F.perched() and w.playerState == FieldMoves.PLAYER_SURF
    and p.cellX == 10 and p.cellY == 10, "landed on the water, surfing", tostring(w.playerState))
  -- a PIKACHU surfer rides the surfing Pikachu, as the game's SURF picks
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  check(F.phase() == "air" and w.playerState == FieldMoves.PLAYER_NORMAL, "took off from the water")
  game.save.party = { { species = "PIKACHU", level = 30, moves = { { id = "SURF" } }, hp = 90, maxHp = 90 } }
  inp.pressedNow = { b = true }; frame()
  for _ = 1, 60 do frame() end
  check(F.phase() == "idle" and w.playerState == FieldMoves.PLAYER_SURF_PIKA, "PIKACHU: the surfing Pikachu")
  -- a mod's way in (QoL Comp's fieldmove.eligibility): no SURF known, still lands
  rows = submenu(function(_, items) return items end, game, vanilla, mon, { battle = false })
  fly(rows)
  for _ = 1, F.RISE_FRAMES do frame() end
  game.save.party = { mon }
  check(V.flightArm.surfLandable(10, 10) == false, "no surfer, no mod: no water landing")
  local Runtime = require("src.mods.Runtime")
  local wh, call = Runtime.wantsHook, Runtime.call
  Runtime.wantsHook = function(name) return name == "fieldmove.eligibility" or wh(name) end
  Runtime.call = function(name, vanilla, moveId, ctx)
    if name == "fieldmove.eligibility" and moveId == "SURF" then return mon end
    return call(name, vanilla, moveId, ctx)
  end
  check(V.flightArm.surfLandable(10, 10) == true, "a mod's SURF (fieldmove.eligibility): may land")
  Runtime.wantsHook, Runtime.call = wh, call
  game.save, game.badges = nil, hadBadges
end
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
  -- a round boulder (one block drawn as one rock) at cells (10..11, 8..9), and
  -- the same pebbly tiles as a cliff's corner at (14, 8) (one cell, not the
  -- whole pattern)
  do
    local SIG = { 0x2b, 0x2c, 0x2c, 0x2d, 0x3b, 0x3c, 0x3c, 0x3d, 0x3b, 0x3c, 0x3c, 0x3d, 0x4b, 0x4c, 0x4c, 0x4d }
    local walk0, tile0 = m.isWalkable, m.tileAt
    m.isWalkable = function(self, x, y)
      if (x == 10 or x == 11 or x == 14) and (y == 8 or y == 9) then return false end
      return walk0(self, x, y)
    end
    m.tileAt = function(self, tx, ty)
      if tx >= 20 and tx < 24 and ty >= 16 and ty < 20 then return SIG[(ty - 16) * 4 + (tx - 20) + 1] end
      if tx >= 28 and tx < 30 and ty >= 16 and ty < 18 then return 0x2b end
      return tile0(self, tx, ty)
    end
    check(V.flightArm.perchKind(10, 8) == "rock" and V.flightArm.perchKind(11, 9) == "rock",
      "a round boulder's four cells are rock perches")
    check(V.flightArm.perchKind(14, 8) == nil, "a cliff's pebbly corner is not")
    check(V.flightArm.perchKind(12, 8) == nil, "beside the boulder is not")
    m.isWalkable, m.tileAt = walk0, tile0
  end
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

-- Untamed Tohjo's mount walks as the engine walks its follower: walk, stand,
-- the walk frame mirrored (up / down: the other foot), stand
do
  local drawsT = {}
  local realDraw = love.graphics.draw
  love.graphics.draw = function(img, q, x, y, r, sx) drawsT[#drawsT + 1] = { q = q, sx = sx or 1 } end
  local quads = {}
  for f = 0, 5 do quads[f] = { frame = f } end
  local art = Mount._tohjoArt({ image = {}, quads = quads })
  local seq = {}
  for c = 0, math.ceil(Mount.FLAP_TICKS * 4) - 1, 1 do
    art:tick(c)
    drawsT = {}
    art:draw(0, 0, 0, 0, "down")
    local d = drawsT[1]
    local key = d.q.frame .. (d.sx < 0 and "m" or "")
    if seq[#seq] ~= key then seq[#seq + 1] = key end
  end
  love.graphics.draw = realDraw
  check(table.concat(seq, ",") == "3,0,3m,0", "Untamed Tohjo mount: walk, stand, walk mirrored, stand (facing down)",
    table.concat(seq, ","))
  check(art.beats == 3, "each foot's frame measured for the body shift")
end

-- ---- the surf ride: the Pokemon you surf on, under you, part in the water ----------------
do
  F.abort("test")
  F.state.perch = nil
  hold({})
  w.map = newMap("ROUTE_29")
  stackStates = {}
  local lapras = { species = "LAPRAS", level = 30, moves = { { id = "SURF" } }, hp = 90, maxHp = 90 }
  game.save = { party = { mon, lapras }, player = { badges = {} } }
  game.badges = { FOG = true, STORM = true }
  p.cellX, p.cellY, p.px, p.py, p.moving = 10, 10, 160, 160, false
  w.playerState = FieldMoves.PLAYER_SURF
  local realSet = PlayerG2.setSprite
  local normalDraws = 0
  local normal = { draw = function() normalDraws = normalDraws + 1 end }
  PlayerG2.setSprite = function(self, def) self.sprite, self.spriteDef = normal, def end
  w.sprites = { SPRITE_CHRIS = { name = "SPRITE_CHRIS" } }
  local paletted = 0
  w.applySpritePalette = function(_, e) if e.sprite == normal then paletted = paletted + 1 end end
  w.daytime = "day"
  frame()
  check(F.surfRiding() and F.state.surf.mon == lapras, "surfing: the ride is the game's own surfer (LAPRAS)")
  check(F.state.surf.art and F.state.surf.art.source == "vivid_worlds_og", "its art from Vivid Worlds OG",
    F.state.surf.art and F.state.surf.art.source)
  H.recordGraphics()
  vwogDraws, fakeSprite.draws = {}, {}
  local walkBefore = rawget(p, "walkPhase")
  pcall(p.draw, p, 100, 50, 3)
  local ld = vwogDraws[#vwogDraws]
  check(ld and ld.presentation == "swimming" and ld.scissor == nil and ld.y <= p.py and ld.y >= p.py - F.BOB,
    "LAPRAS: its own swimming sheet, on its tile as its follower swims (no cut)",
    ld and (tostring(ld.presentation) .. " " .. (ld.y - p.py)))
  check(normalDraws == 1 and #fakeSprite.draws == 0, "the player on foot (Gold's normal sprite), not the surf sprite")
  check(paletted == 1, "with the player's own palette")
  check(p.sprite == fakeSprite and rawget(p, "walkPhase") == walkBefore, "the surf sprite put back after the draw")
  check(H.depth() == 0 and H.scissorNow() == nil, "graphics stack and scissor restored")
  do
    -- a player-sprite mod wrapping Player.draw after this one (Emerald Lens:
    -- it dresses the player by the sprite id it is handed) -- the ride wraps
    -- over it again, so it is handed the on-foot sprite and its look rides
    w.sprites.SPRITE_CHRIS.id = "SPRITE_CHRIS"
    local keepDef = p.spriteDef
    p.spriteDef = { id = "SPRITE_SURF" }
    local lensWalk, lensSurf = 0, 0
    local walkSheet = { draw = function() lensWalk = lensWalk + 1 end }
    local surfSheet = { draw = function() lensSurf = lensSurf + 1 end }
    local under = PlayerG2.draw
    PlayerG2.draw = function(self, ...)
      local id = type(self.spriteDef) == "table" and self.spriteDef.id
      local r = (id == "SPRITE_CHRIS" and walkSheet) or (id == "SPRITE_SURF" and surfSheet) or nil
      if not r then return under(self, ...) end
      local before = self.sprite
      self.sprite = r
      local ok, err = pcall(under, self, ...)
      self.sprite = before
      if not ok then error(err, 0) end
    end
    local lens = PlayerG2.draw
    pcall(World.draw, setmetatable({}, { __index = World }))   -- (a frame's draw: the ride back on top)
    check(PlayerG2.draw ~= lens, "the ride wraps over a player-sprite mod that wrapped after it")
    vwogDraws, normalDraws = {}, 0
    pcall(p.draw, p, 100, 50, 3)
    check(lensWalk == 1 and lensSurf == 0 and normalDraws == 0 and #vwogDraws > 0,
      "Emerald Lens wrapped after: its on-foot look rides the surfing Pokemon, not its surf sheet",
      lensWalk .. "/" .. lensSurf .. "/" .. normalDraws)
    check(p.sprite == fakeSprite and p.spriteDef.id == "SPRITE_SURF", "the game's surf sprite put back")
    PlayerG2.draw = under
    p.spriteDef = keepDef
  end
  -- no water art (SLOWPOKE): its walk, lowered into the water and cut at the water line
  local slowpoke = { species = "SLOWPOKE", level = 30, moves = { { id = "SURF" } }, hp = 90, maxHp = 90 }
  game.save.party = { slowpoke }
  w.playerState = FieldMoves.PLAYER_NORMAL
  frame()
  w.playerState = FieldMoves.PLAYER_SURF
  frame()
  check(F.state.surf.mon == slowpoke and F.state.surf.art and not F.state.surf.art.water,
    "SLOWPOKE: no water art of its own")
  vwogDraws, fakeSprite.draws = {}, {}
  pcall(p.draw, p, 100, 50, 3)
  local d = vwogDraws[#vwogDraws]
  local g = F.state.surf.geo and F.state.surf.geo[p.facing]
  local sink = g and (g.sink or F.surfSink(g.h))
  check(d and d.presentation == "land" and d.scissor ~= nil and sink and d.y >= p.py + (sink - F.SURF_WATERLINE) - F.BOB,
    "its walk art lowered into the water (its measured depth) and cut at the water line",
    d and ((d.y - p.py) .. " sink " .. tostring(sink)))
  check(H.depth() == 0 and H.scissorNow() == nil, "graphics stack and scissor restored (sunk)")
  game.save.party = { mon, lapras }
  -- SURF RIDE off: Gold's own surf sprite
  opts.surf = false
  frame()
  vwogDraws, fakeSprite.draws, normalDraws = {}, {}, 0
  pcall(p.draw, p, 100, 50, 3)
  check(not F.surfRiding() and #vwogDraws == 0 and normalDraws == 0 and #fakeSprite.draws == 1,
    "SURF RIDE off: the game's own surf sprite")
  opts.surf = nil
  -- Emerald Lens with its SURF row on a ridden-Pokemon kit for Gold /
  -- Silver / Crystal: its kit draws the surfing player, the ride stands aside
  do
    local realGame = package.loaded["src.core.Game"]
    local fsInfo = love.filesystem.getInfo
    local lensOpts = { surfGb2 = "lapras" }
    package.loaded["src.core.Game"] = { mods = {
      loaded = { { manifest = { id = "emerald_lens" } } },
      modOptions = { emerald_lens = lensOpts },
      mods = { emerald_lens = { path = "mods/emerald_lens" } } } }
    love.filesystem.getInfo = function(path)
      if path == "mods/emerald_lens/assets/surfmons/lapras/rse/surfBlob.png" then return { type = "file" } end
      return fsInfo and fsInfo(path) or nil
    end
    F._lensRecheck()
    frame()
    vwogDraws, fakeSprite.draws, normalDraws = {}, {}, 0
    pcall(p.draw, p, 100, 50, 3)
    check(F.lensSurfs() and not F.surfRiding() and #vwogDraws == 0 and #fakeSprite.draws == 1,
      "Emerald Lens's own ridden Pokemon on: the surf ride stands aside for it")
    -- its SURF row OFF ("__off": the look's blob or the game's): the ride draws
    lensOpts.surfGb2 = "__off"
    F._lensRecheck()
    frame()
    check(not F.lensSurfs() and F.surfRiding(), "Emerald Lens's SURF OFF: the surf ride draws")
    -- a kit with no art for this game's family isn't one Emerald Lens uses
    lensOpts.surfGb2 = "pelipper_rse_only"
    F._lensRecheck()
    frame()
    check(not F.lensSurfs() and F.surfRiding(), "a kit without art for the game: the surf ride draws")
    -- Emerald Lens not running: its stored option means nothing
    lensOpts.surfGb2 = "lapras"
    package.loaded["src.core.Game"].mods.loaded = {}
    F._lensRecheck()
    frame()
    check(not F.lensSurfs() and F.surfRiding(), "Emerald Lens not running: the surf ride draws")
    package.loaded["src.core.Game"] = realGame
    love.filesystem.getInfo = fsInfo
    F._lensRecheck()
  end
  -- fishing from the water: the game's own sprite
  p.fishing = true
  frame()
  check(not F.surfRiding(), "fishing: the game's own pose")
  p.fishing = nil
  w.playerState = FieldMoves.PLAYER_NORMAL
  frame()
  check(not F.surfRiding() and F.state.surf.mon == nil, "ashore: no ride")
  PlayerG2.setSprite = realSet
  game.save, game.badges = nil, nil
end

-- ---- WoobOS's modern party menu: the question in its window, never on black ----------------
do
  F.abort("test")
  w.playerState = FieldMoves.PLAYER_NORMAL
  game.badges = { STORM = true }
  local realTB = package.loaded["src.render.TextBox"]
  package.loaded["src.render.TextBox"] = { new = function(_, text, onDone, o)
    return { woobGhost = true, text = text, onDone = onDone, choice = o and o.choice }
  end }
  -- (its carrier, opaque and black, and its host state on top: woobOs, keys forwarded)
  local carrier = { isOpaque = true, woobOsMenu = true }
  local exited = 0
  local host = setmetatable({ woobOs = 2, isOpaque = true, exit = function() exited = exited + 1 end },
    { __index = function(_, k) return carrier[k] end })
  local function woobUp() stackStates = { carrier, host } end
  local function reply(yes)
    local top = table.remove(stackStates)
    top.choice(yes)
  end
  woobUp()
  rows[1].onSelect(mon, game)
  local q = stackStates[#stackStates]
  check(q and q.woobGhost and q.text == F.ASK_FLIGHT and q.choice and #stackStates == 3,
    "WoobOS: FLIGHT asked through the game's text box (its own window takes it), nothing drawn over black")
  reply(false)
  q = stackStates[#stackStates]
  check(q and q.woobGhost and q.text == F.ASK_MAP, "WoobOS: NO, then the MAP asked")
  reply(false)
  check(F.phase() == "idle" and stackStates[#stackStates] == host and #stackStates == 2,
    "WoobOS: NO twice: back to its party menu")
  -- FLIGHT: its state popped like any of the game's (its window closes on that)
  rows[1].onSelect(mon, game)
  reply(true)
  check(F.phase() == "rise" and #stackStates == 0, "WoobOS: FLIGHT takes off, its menus closed")
  F.abort("test")
  w.playerState = FieldMoves.PLAYER_NORMAL
  -- MAP: Gold's own FLY as its party menu runs it, after the menus close
  local flyOpts, used
  rawset(w, "useFieldMove", function(_, id) used = id return { ok = true, action = "fly" } end)
  rawset(w, "openFlyMap", function(_, m, o) flyOpts = { mon = m, o = o, depth = #stackStates } return true end)
  woobUp()
  usedFieldMove = nil
  rows[1].onSelect(mon, game)
  reply(false)
  reply(true)
  check(used == "FLY" and flyOpts and flyOpts.mon == mon and flyOpts.depth == 0 and F.phase() == "idle",
    "WoobOS: MAP opens Gold's fly map over the field (its menus closed first)")
  flyOpts.o.onChosen(7)
  check(w.queuedFieldMove and w.queuedFieldMove.flySpawn == 7 and w.queuedFieldMove.action == "fly",
    "WoobOS: a town chosen: Gold's own fly-out queued")
  rawset(w, "useFieldMove", nil)
  rawset(w, "openFlyMap", nil)
  w.queuedFieldMove = nil
  package.loaded["src.render.TextBox"] = realTB
  stackStates = {}
  game.badges = nil
end

-- ---- FREE ROAM switched off between cells: back on the grid at once ----------------
do
  F.abort("test")
  F.state.perch = nil
  stackStates = {}
  w.map = newMap("ROUTE_29")
  w.playerState = FieldMoves.PLAYER_NORMAL
  p.cellX, p.cellY, p.px, p.py, p.moving = 4, 4, 64, 64, false
  w._frX = nil
  hold({ "right", "down" })
  for _ = 1, 5 do frame() end
  hold({})
  frame()
  local off = (p.px % 16 ~= 0) or (p.py % 16 ~= 0)
  check(off, "a diagonal walk stopped between cells", p.px .. "," .. p.py)
  opts.enabled = false
  frame()
  check(p.px == p.cellX * 16 and p.py == p.cellY * 16, "FREE ROAM off: on the grid at once", p.px .. "," .. p.py)
  opts.enabled = true
end

-- ---- 1.2.0: the game's own FLY tells the achievements as it sets off ------------
do
  local Ach = V.require("achievements")
  V.ach = Ach
  local h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  check(rawget(World, "freeRoamAchFly") == true, "Gen 2: World:flyTo is wrapped (once)")
  World.flyTo(w, "SPAWN_CHERRYGROVE")
  check(w._flewTo == "SPAWN_CHERRYGROVE", "the game's own FLY still runs")
  Ach.mapEntered({ mapId = "CherrygroveCity", via = "warp" })
  check(h.progress.town_map_tourist == 1, "Gen 2: FLY to Cherrygrove City counts for Town Map Tourist",
    h.progress.town_map_tourist)
  V.ach = nil
end

-- ---- RIDE's arm (1.2.1) -----------------------------------------------------------
do
  local A = V.flightArm
  game.data = game.data or {}
  game.data.gen2Pokedex = { entries = { ONIX = { dex = 95, height = 2810 }, NATU = { dex = 177, height = 8 },
    MAREEP = { dex = 179, heightM = 0.6 } } }
  check(A.dexHeightIn({ species = "ONIX" }) == 346 and A.national({ species = "ONIX" }) == 95, "gen2: Onix's Pokedex height and number")
  check(A.dexHeightIn({ species = "NATU" }) == 8, "gen2: Natu's, 0'08\"")
  check(math.abs(A.dexHeightIn({ species = "MAREEP" }) - 23.6) < 0.1, "gen2: a metric Pokedex too")
  check(A.canFly(mon) == true and A.canFly({ species = "ONIX", moves = {} }) == false, "gen2: FLY known, or not")
  check(type(A.fieldIdle()) == "boolean", "gen2: field idle answers")
  local okC, opened = pcall(A.fieldChoice, { "Fly", "Ride", "Cancel" }, function() end)
  check(okC and opened == true, "gen2: the game's own script menu opens", opened)
  check(type(A.biking()) == "boolean" and type(A.surfing()) == "boolean", "gen2: bike / surf answer")
end

-- ---- 1.3.0: FLIGHT's carrier, the party menu's own rule -----------------------------
do
  local A = V.flightArm
  local FM = require("src.world.gen2.FieldMoves")
  local real = FM.partyMoveUser
  local grant = true
  FM.partyMoveUser = function(party, move) if grant and move == "FLY" then return party[1] end return real(party, move) end
  game.data.pokemon = game.data.pokemon or {}
  game.data.gen2Pokedex = game.data.gen2Pokedex or { entries = {} }
  game.data.pokemon.FEAROW = { dex = 22, tmhm = { "FLY" } }
  game.data.pokemon.TEDDIURSA = { dex = 216, tmhm = { "SURF" } }
  game.data.gen2Pokedex.entries.FEAROW = { dex = 22, height = 311 }
  game.data.gen2Pokedex.entries.TEDDIURSA = { dex = 216, height = 200 }
  -- (1.4.0: a follower mod draws it -- there's no icon data for it here)
  local hasMount = F.hasMount
  F.hasMount = function() return true end
  check(A.canFly({ species = "FEAROW", moves = {} }) == "mod" and F.canCarryFly({ species = "FEAROW", moves = {} }) == true,
    "gen2: a mod grants FLY to Fearow (it can learn it): carries")
  F.hasMount = hasMount
  local ok, why = F.canCarryFly({ species = "TEDDIURSA", moves = {} })
  check(not ok and why == "learn", "gen2: granted to Teddiursa, which can't learn FLY: no", why)
  grant = false
  check(A.canFly({ species = "FEAROW", moves = {} }) == false, "gen2: nothing granting it: no")
  FM.partyMoveUser = real
end

-- ---- 1.3.4: Johto's bridges, ledge hops, the cast -------------------------------------------
do
  local A = V.flightArm
  local keepMap, keepNpcs = w.map, w.npcs
  w.map, w.npcs = newMap("ROUTE_29"), {}
  local warpHere = nil
  w.map.warpAt = function(_, cx, cy) return (warpHere == cx .. "," .. cy) and {} or nil end
  tileCodes["5,5"] = 0x72
  check(A.landable(5, 5) == true, "1.3.4: Route 32's bridge (COLL_LADDER, no warp) is landable")
  warpHere = "5,5"
  check(A.landable(5, 5) == false, "1.3.4: a real ladder is not")
  warpHere = nil
  tileCodes["5,5"] = 0x71
  check(A.landable(5, 5) == false, "1.3.4: a door that walks you down is not")
  tileCodes["5,5"] = nil
  local kj, ky, kf = p.jumping, p.spriteYOffset, p.fishing
  p.jumping, p.spriteYOffset = true, -12
  check(F.hop() == -12, "1.3.4: a ledge hop lifts the mount with the rider")
  p.jumping, p.spriteYOffset = nil, 1
  check(F.hop() == 0, "1.3.4: the fishing bite's bob is no hop")
  p.fishing, p.facing = true, "left"
  local c = A.cast()
  check(c and c.facing == "left" and c.cx == p.cellX - 1 and c.cy == p.cellY, "1.3.4: the cast is at the cell faced")
  p.jumping, p.spriteYOffset, p.fishing = kj, ky, kf
  check(A.cast() == nil or p.fishing, "1.3.4: no cast while not fishing")
  w.map, w.npcs = keepMap, keepNpcs
end


-- ---- 1.3.4: mounted in tall grass, the grass isn't laid over you --------------------------
do
  local writes, store = {}, { inGrass = true }
  local me = setmetatable({}, { __index = store, __newindex = function(_, k, v)
    if k == "inGrass" then writes[#writes + 1] = v end
    store[k] = v end })
  local world = setmetatable({ player = me }, { __index = World })
  world:drawPersonEntry({ entity = me })
  check(#writes == 0, "on foot, tall grass covers your feet")
  local keep = { F.groundRide.on, F.groundRide.art, F.state.phase }
  F.groundRide.on, F.groundRide.art, F.state.phase = true, {}, "idle"
  world:drawPersonEntry({ entity = me })
  check(writes[1] == false and store.inGrass == true, "mounted, it doesn't; the game still has you in grass")
  F.groundRide.on, F.groundRide.art, F.state.phase = keep[1], keep[2], keep[3]
end

-- ---- 1.3.4: a mount with nothing to draw is stood in for ----------------------------------
do
  local G, had = love.graphics, {}
  for _, k in ipairs({ "draw", "push", "pop", "setColorMask", "getColorMask" }) do had[k] = G[k] end
  G.draw, G.push, G.pop = function() end, function() end, function() end
  G.setColorMask, G.getColorMask = function() end, function() return true, true, true, true end
  local ready = false
  local own = { index = 1, draw = function() if ready then love.graphics.draw() end end }
  local icon = { index = 2, draw = function() love.graphics.draw() end }
  local resolve = F.Mount.resolve
  F.Mount.resolve = function(_, _, _, skip) if skip == 1 then return icon, 2 end end
  local holder = { art = own, geo = {} }
  F.standIn(holder, {}, "fly", 0, 0, 0, 0, "down", 0)
  check(holder.art == icon and holder.want == own, "nothing to draw yet: the next source carries you")
  ready = true
  F.standIn(holder, {}, "fly", 0, 0, 0, 0, "down", 1)
  check(holder.art == own and holder.want == nil, "and hands over once the mount's own art is there")
  F.Mount.resolve = resolve
  for k, v in pairs(had) do G[k] = v end
end

H.report("flight_gen2")
