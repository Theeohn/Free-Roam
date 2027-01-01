-- Free Roam / fieldmoves (1.4.0): field moves from the bag, on every game.
--
-- A Pokemon in your party may use a field move it does not know when you
-- hold the TM or HM that teaches it and it could learn that move (by that
-- machine or by level). The move shows in its party menu only where it would
-- work right now -- SURF facing water, CUT facing a tree, FLY outdoors, and so
-- on -- by each game's own check, with the HM's badge as normal. A move no
-- TM/HM teaches (TELEPORT, SOFTBOILED, MILK DRINK) stays with a Pokemon that
-- knows it. Always on: part of Free Roam's core, no option.
--
-- The rule and each game's checks are QoL Comp's FIELD MOVES (Theeohn/
-- QoL-Comp lib/common.lua and lib/gen1-3.lua, MIT, same author), brought
-- in here so it no longer needs that toggle. Where another mod also adds
-- field-move rows (QoL Comp with FIELD MOVES on), Free Roam's wrap runs
-- outside its (FM.PRIORITY), takes its rows out and puts in its own, so a move is never
-- listed twice. QoL Comp can also see `exports.fieldMoves` and stand back.

local V = ...

local FM = {}
FM.MAX_ROWS = 8
-- on the hook chains (higher runs first): outside QoL Comp's links (0), so
-- its rows are seen and replaced, and inside Free Roam's FLIGHT ones (100),
-- so FLIGHT is asked for on the FLY rows put in here, too
FM.PRIORITY = 50

local function data(game) return (game and game.data) or (FM.game and FM.game.data) end

local function req(name)
  local ok, m = pcall(require, name)
  if ok and type(m) == "table" then return m end
  return nil
end

local function Strings(s)
  local S = req("src.core.Strings")
  if S then
    local ok, out = pcall(S, s)
    if ok and out then return out end
  end
  return s
end

local function speciesDef(game, mon)
  local d = data(game)
  return mon and d and d.pokemon and d.pokemon[mon.species]
end

local function knowsById(mon, id)
  for _, mv in ipairs(mon.moves or {}) do
    if (type(mv) == "table" and mv.id or mv) == id then return true end
  end
  return false
end

local function norm(id)
  return (tostring(id or ""):upper():gsub("^MOVE_", ""):gsub(" ", "_"))
end

-- ------------------------------------------------------------ Gen 1

local function gen1()
  local A = {}
  local LIST = { "CUT", "FLY", "SURF", "STRENGTH", "FLASH", "DIG", "TELEPORT", "SOFTBOILED" }
  local ACTIONS = { cut = true, fly = true, surf = true, strength = true,
                    flash = true, softboiled = true, escape = true, dig = true, teleport = true }
  function A.list() return LIST end
  A.knows = knowsById
  function A.canLearnLevel(game, mon, id)
    local def = speciesDef(game, mon)
    if not def then return false end
    for _, m in ipairs(def.level1Moves or {}) do if m == id then return true end end
    for _, e in ipairs(def.learnset or {}) do if e.move == id then return true end end
    return false
  end
  function A.canLearnMachine(game, mon, id)
    local def = speciesDef(game, mon)
    for _, m in ipairs(def and def.tmhm or {}) do if m == id then return true end end
    return false
  end
  local machineFor
  function A.holds(game, id)
    if not machineFor then
      local found, any = {}, false
      for itemId, def in pairs((data(game) or {}).items or {}) do
        if type(def) == "table" and type(def.machine) == "table" and def.machine.move then
          found[def.machine.move] = itemId; any = true
        end
      end
      if not any then return false end
      machineFor = found
    end
    local item = machineFor[id]
    local inv = game and game.save and game.save.inventory
    return item ~= nil and inv ~= nil and (tonumber(inv[item]) or 0) > 0
  end
  function A.isEgg() return false end
  function A.isCancel(row) return type(row) == "table" and row.action == "cancel" end
  function A.rowMove(row)
    if type(row) ~= "table" then return nil end
    if row.move ~= nil and row.onSelect == nil then return norm(row.move) end
    if ACTIONS[row.action] then return norm(row.action) end
    return nil
  end
  function A.badgeOk(game, id)
    local FieldDefaults = req("src.world.FieldDefaults")
    if not FieldDefaults then return true end
    local gates = FieldDefaults.constant(data(game), "hmBadges") or {}
    local badge = gates[id] and gates[id].badge
    if not badge then return true end
    local inv = game and game.save and game.save.inventory or {}
    return V.require("hm").badge(id, (tonumber(inv[badge]) or (inv[badge] and 1) or 0) > 0)
  end
  local DIG_TILESETS = { FOREST = true, CEMETERY = true, CAVERN = true, FACILITY = true, INTERIOR = true }
  function A.usable(game, mon, id)
    local ow = game and game.overworld
    if not (ow and ow.map and ow.map.def and ow.player) then return false end
    if id == "CUT" then
      return ow:useCutFieldMove() == "ok"
    elseif id == "SURF" then
      local r = ow:useSurfFieldMove()
      return r == "ok" or r == "dismount"
    elseif id == "FLASH" then
      return ow.dark == true
    elseif id == "FLY" or id == "TELEPORT" then
      local Map, FieldDefaults = req("src.world.Map"), req("src.world.FieldDefaults")
      return Map ~= nil and FieldDefaults ~= nil
        and Map.isOutside(ow.map.def, FieldDefaults.field(data(game), "outsideTilesets")) == true
    elseif id == "DIG" then
      return DIG_TILESETS[ow.map.def.tileset] == true and ow.map.id ~= "AGATHAS_ROOM"
    elseif id == "STRENGTH" then
      if ow.strengthActive then return false end
      local fx, fy = ow.player:facingCell()
      return ow.pushableAtCell ~= nil and ow:pushableAtCell(fx, fy) ~= nil
    elseif id == "SOFTBOILED" then
      local maxHp = mon.stats and mon.stats.hp or mon.maxHp or 0
      return (mon.hp or 0) > math.floor(maxHp / 5)
    end
    return false
  end
  function A.row(game, id)
    local d = data(game)
    local mdef = d and d.moves and d.moves[id]
    return { label = (mdef and mdef.name) or Strings(id), move = id }
  end
  return A
end

-- ------------------------------------------------------------ Gen 2

local function gen2()
  local A = {}
  local list
  function A.list()
    if not list then
      local PartyMenu = req("src.ui.gen2.PartyMenu")
      list = (PartyMenu and PartyMenu.FIELD_MOVES) or { "CUT", "FLY", "SURF", "STRENGTH",
        "FLASH", "WATERFALL", "WHIRLPOOL", "DIG", "TELEPORT", "SOFTBOILED",
        "HEADBUTT", "ROCK_SMASH", "MILK_DRINK", "SWEET_SCENT" }
    end
    return list
  end
  A.knows = knowsById
  function A.canLearnLevel(game, mon, id)
    local def = speciesDef(game, mon)
    for _, e in ipairs(def and def.levelMoves or {}) do if e.move == id then return true end end
    return false
  end
  function A.canLearnMachine(game, mon, id)
    local def = speciesDef(game, mon)
    for _, m in ipairs(def and def.tmhm or {}) do if m == id then return true end end
    return false
  end
  local machineFor
  function A.holds(game, id)
    if not machineFor then
      local found, any = {}, false
      for itemId, def in pairs((data(game) or {}).items or {}) do
        if type(def) == "table" and def.teaches then found[def.teaches] = itemId; any = true end
      end
      if not any then return false end
      machineFor = found
    end
    local item = machineFor[id]
    local inv = game and game.save and game.save.inventory
    return item ~= nil and inv ~= nil and (tonumber(inv[item]) or 0) > 0
  end
  function A.isEgg(mon) return mon.isEgg == true or mon.egg == true or mon.species == "EGG" end
  function A.isCancel(row) return type(row) == "table" and row.id == "CANCEL" end
  function A.rowMove(row)
    if type(row) ~= "table" then return nil end
    if row.move ~= nil and (row.fieldMove == true or row.onSelect == nil) then return norm(row.move) end
    if row.fieldMove == true then return norm(row.id) end
    return nil
  end
  local BOULDER = 0x19   -- SPRITEMOVEDATA_STRENGTH_BOULDER
  function A.usable(game, mon, id)
    local world = game and game.world
    if not (world and world.map and world.player and world.fieldContext) then return false end
    local M = req("src.world.gen2.FieldMoves")
    if not M then return false end
    local ctx = world:fieldContext(mon)
    -- (FLASH's Aerodactyl-chamber check SETS the wall flag; never from here)
    ctx.openAerodactylWall = nil
    if id == "STRENGTH" then
      if ctx.strengthActive then return false end
      local def = ctx.facingObject and ctx.facingObject.def
      if not (def and def.movement == BOULDER) then return false end
    elseif id == "SWEET_SCENT" then
      if not M.canEncounterWildMon(ctx.environment, ctx.playerColl) then return false end
    end
    local res = M.fromMenu(id, ctx)
    return type(res) == "table" and res.ok == true
  end
  function A.row(game, id)
    local d = data(game)
    local mdef = d and d.moves and d.moves[id]
    return { label = (mdef and mdef.name) or Strings(id), move = id }
  end
  return A
end

-- ------------------------------------------------------------ Gen 3

local function gen3()
  local A = {}
  local function Moves() return req("src.core.game3.field_moves") end
  local function Pokemon() return req("src.core.game3.pokemon") end
  local function session()
    local R = req("src.core.game3.runtime")
    return R and R.getSession and R.getSession() or nil
  end
  local function isRse()
    local GV = req("src.core.GameVersion")
    local ok, id = pcall(function() return GV.get() end)
    id = ok and tostring(id or ""):lower() or ""
    return id == "ruby" or id == "sapphire" or id == "emerald"
  end
  local LIST = { "CUT", "FLY", "SURF", "STRENGTH", "FLASH", "ROCK_SMASH",
    "WATERFALL", "DIVE", "DIG", "TELEPORT", "SOFTBOILED", "MILK_DRINK",
    "SWEET_SCENT", "SECRET_POWER" }
  function A.list()
    local out = {}
    for _, name in ipairs(LIST) do
      -- (DIVE and SECRET POWER are only on Hoenn's field menu)
      if (name ~= "DIVE" and name ~= "SECRET_POWER") or isRse() then out[#out + 1] = name end
    end
    return out
  end
  local function moveNum(name)
    local M = Moves()
    if type(name) == "number" then return name end
    return M and M.MOVES and M.MOVES[norm(name)] or nil
  end
  local function speciesOf(mon)
    local P = Pokemon()
    if P and P.speciesOf then
      local ok, sp = pcall(P.speciesOf, mon)
      if ok and sp then return tonumber(sp) end
    end
    return tonumber(mon.species)
  end
  function A.knows(mon, name)
    local P, id = Pokemon(), moveNum(name)
    return P ~= nil and id ~= nil and P.knowsMove(mon, id) == true
  end
  function A.canLearnLevel(_, mon, name)
    local P, id = Pokemon(), moveNum(name)
    if not (P and id) then return false end
    for _, e in ipairs(P.learnset(speciesOf(mon)) or {}) do
      if tonumber(e[2] or e.move) == id then return true end
    end
    return false
  end
  local tmByMove
  local function machine(name)
    local P, id = Pokemon(), moveNum(name)
    if not (P and id) then return nil end
    if not tmByMove then
      local found, any = {}, false
      for i = 0, 57 do
        local ok, move = pcall(P.moveFromTmItem, 289 + i)
        if ok and move then found[move] = { 289 + i, i }; any = true end
      end
      if not any then return nil end   -- (data not loaded yet: ask again later)
      tmByMove = found
    end
    local hit = tmByMove[id]
    if hit then return hit[1], hit[2] end
    return nil
  end
  function A.reset() tmByMove = nil end
  function A.canLearnMachine(_, mon, name)
    local P = Pokemon()
    local item, index = machine(name)
    return P ~= nil and item ~= nil and P.canLearnTmIndex(speciesOf(mon), index) == true
  end
  function A.holds(_, name)
    local item = machine(name)
    local Bag = req("src.core.game3.bag")
    local s = session()
    local bag = s and (s.bag or s.inventory)
    if not (item and Bag and bag) then return false end
    local ok, has = pcall(Bag.has, bag, item, 1)
    return ok and has == true
  end
  function A.isEgg(mon)
    local P = Pokemon()
    return P ~= nil and P.isEgg(mon) == true
  end
  function A.isCancel(row)
    return type(row) == "table" and (row.action == "CANCEL" or row.action == "CANCEL2")
  end
  local NON_FIELD = { SUMMARY = true, SWITCH = true, CANCEL = true, ITEM = true,
    GIVE = true, TAKE = true, MAIL = true, TAKE_MAIL = true, READ = true,
    CANCEL2 = true, SHIFT = true, ["SEND OUT"] = true, ENTER = true,
    ["NO ENTRY"] = true, STORE = true }
  function A.rowMove(row)
    if type(row) ~= "table" then return nil end
    if row.move ~= nil and row.onSelect == nil then
      return type(row.move) == "number" and A.name(row.move) or norm(row.move)
    end
    if type(row.action) == "string" and not NON_FIELD[row.action] and row.onSelect == nil then
      return norm(row.action)
    end
    return nil
  end
  function A.name(id)
    local M = Moves()
    return M and M.MOVE_NAME_BY_ID and M.MOVE_NAME_BY_ID[id] or tostring(id)
  end
  local function flag(def, key) return def ~= nil and (tonumber(def[key]) or 0) ~= 0 end
  function A.usable(_, mon, name)
    local M = Moves()
    local P = req("src.core.game3.player")
    local Collision = req("src.core.game3.collision")
    local Objects = req("src.core.game3.objects")
    local Map = req("src.core.game3.map")
    local Space = req("src.core.game3.scripting.space")
    local PartyMenu = req("src.ui.game3.party_menu")
    if not (M and P and Collision and Map and P.cellX) then return false end
    if name == "SOFTBOILED" or name == "MILK_DRINK" then
      local maxHp = mon.maxHp or (mon.stats and mon.stats.hp) or 0
      local cost = math.floor(maxHp / 5)
      return cost > 0 and (mon.hp or 0) > cost
    end
    local DELTA = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
    local d = DELTA[P.facing or "down"] or DELTA.down
    local fx, fy = P.cellX + d[1], P.cellY + d[2]
    local s = (PartyMenu and PartyMenu._session) or session()
    local mapDef = Map.currentDef and Map.currentDef()
    if name == "DIVE" then
      if not M.hasBadge({ store = Space and Space.store, session = s }, "DIVE") then return false end
      local Dive = req("src.core.game3.dive")
      if not (Dive and Collision.behavior) then return false end
      local beh = Collision.behavior(P.cellX, P.cellY)
      if Dive.isUnderwaterMap(mapDef) then return not Dive.isUnableToEmerge(beh) end
      return Dive.isDiveable(beh) == true
    elseif name == "SECRET_POWER" then
      local SB = req("src.core.game3.rse.secret_base")
      if not (SB and Collision.behavior) then return false end
      if SB.playerHasBase and SB.playerHasBase(s) then return false end
      if P.facing ~= "up" then return false end
      local beh = Collision.behavior(fx, fy)
      return (SB.isCave(beh) or SB.isTree(beh) or SB.isShrub(beh)) == true
    end
    local function grass3x3()
      if not Collision.isGrass then return false end
      local elev = P.elevation
      for y = P.cellY - 1, P.cellY + 1 do
        for x = P.cellX - 1, P.cellX + 1 do
          local e = Collision.elevationAt and Collision.elevationAt(x, y)
          if (elev == nil or e == elev) and Collision.isGrass(x, y) then return true end
        end
      end
      return false
    end
    local beh = Collision.behavior and Collision.behavior(fx, fy)
    local ctx = {
      party = (PartyMenu and PartyMenu._party) or (s and s.party),
      mon = mon,
      store = Space and Space.store,
      session = s,
      facingObject = Objects and Objects.at and Objects.at(fx, fy) or nil,
      isFacingWater = Collision.isWater and Collision.isWater(fx, fy),
      isFacingWaterfall = M.isWaterfallBehavior(beh),
      facing = P.facing,
      isSurfing = P.surfing == true,
      hasCuttableGrass = grass3x3(),
      mapType = mapDef and mapDef.mapType,
      isCave = flag(mapDef, "cave"),
      canEscapeRope = flag(mapDef, "allowEscaping"),
      escapeWarp = s and s.escapeWarp,
    }
    local res = M.fromMenu(name, ctx)
    return type(res) == "table" and res.ok == true
  end
  function A.row(_, name) return { move = name } end   -- (the cart labels it)
  return A
end

-- ------------------------------------------------------------ the rule

local arm
function FM.arm()
  if arm == nil then
    local g = V.generation or 1
    arm = (g == 3 and gen3 or g == 2 and gen2 or gen1)()
  end
  return arm
end

local function isEgg(A, mon)
  return type(mon) ~= "table" or mon.isEgg or mon.egg or (A.isEgg and A.isEgg(mon))
end

-- a move it doesn't know: you hold its TM/HM (and the HM's badge, where the
-- game checks it with the party), and it could learn that move
function FM.canUseUnknown(A, game, mon, id)
  if not A.holds(game, id) then return false end
  if A.badgeOk and not A.badgeOk(game, id) then return false end
  return A.canLearnMachine(game, mon, id) or A.canLearnLevel(game, mon, id)
end

-- ...and the game's own "would it work here, now?"
function FM.usableHere(A, game, mon, id)
  local ok, usable = pcall(A.usable, game, mon, id)
  if not ok then
    V.warnOnce("fieldmoves.usable." .. tostring(id), usable)
    return false
  end
  return usable == true
end

function FM.learnable(A, game, mon)
  local out = {}
  if isEgg(A, mon) then return out end
  for _, id in ipairs(A.list(game)) do
    if not A.knows(mon, id) and FM.canUseUnknown(A, game, mon, id) and FM.usableHere(A, game, mon, id) then
      out[#out + 1] = id
    end
  end
  return out
end

-- the party member that may run `id` out of battle: one that knows it, else
-- one that may use it under the rule
function FM.eligibleMon(A, game, party, id)
  -- (Red, Blue and Yellow ask for the Badge and the move in one go, so a no
  -- can mean the Badge: knowing the move is not enough then either)
  if A.badgeOk and not A.badgeOk(game, id) then return nil end
  for _, mon in ipairs(party or {}) do
    if not isEgg(A, mon) and A.knows(mon, id) then return mon end
  end
  for _, mon in ipairs(party or {}) do
    if not isEgg(A, mon) and FM.canUseUnknown(A, game, mon, id) then return mon end
  end
  return nil
end

-- the party menu's submenu, after the rest of the chain: another mod's rows
-- for moves this Pokemon doesn't know come out, ours go in where its own
-- field moves are, at most MAX_ROWS rows (CANCEL first to go: B still backs
-- out; then our rows from the end)
function FM.submenu(A, game, list, mon)
  if type(list) ~= "table" or isEgg(A, mon) then return list end
  local field = {}
  for _, id in ipairs(A.list(game)) do field[id] = true end
  for i = #list, 1, -1 do
    local id = A.rowMove(list[i])
    if id and field[id] and not A.knows(mon, id) then table.remove(list, i) end
  end
  local have, at = {}, 0
  for i, row in ipairs(list) do
    local id = A.rowMove(row)
    if id then have[id] = true; at = i end
  end
  at = at + 1
  local added = {}
  for _, id in ipairs(FM.learnable(A, game, mon)) do
    if not have[id] then
      local row = A.row(game, id)
      if row then
        row.freeRoamField = true
        table.insert(list, at, row)
        added[row] = true
        at = at + 1
      end
    end
  end
  if next(added) == nil then return list end
  if #list > FM.MAX_ROWS then
    for i = #list, 1, -1 do
      if A.isCancel(list[i]) then table.remove(list, i) break end
    end
  end
  for i = #list, 1, -1 do
    if #list <= FM.MAX_ROWS then break end
    if added[list[i]] then table.remove(list, i) end
  end
  return list
end

function FM.install()
  local hooks = V.mod and V.mod.hooks
  if not (hooks and hooks.wrap) then return false end
  hooks:wrap("ui.party.submenu", function(nextFn, game, items, mon, ctx)
    local list = nextFn(game, items, mon, ctx)
    if type(list) ~= "table" or (type(ctx) == "table" and ctx.battle) then return list end
    if type(game) == "table" then FM.game = game end
    local ok, out = pcall(FM.submenu, FM.arm(), game or FM.game, list, mon)
    if ok and type(out) == "table" then return out end
    if not ok then V.warnOnce("fieldmoves.submenu", out) end
    return list
  end, FM.PRIORITY)
  hooks:wrap("fieldmove.eligibility", function(nextFn, moveId, ctx)
    local mon = nextFn(moveId, ctx)
    if mon or type(ctx) ~= "table" then return mon end
    local A = FM.arm()
    local id = A.name and type(moveId) == "number" and A.name(moveId) or norm(moveId)
    local game = ctx.game or (ctx.save and { save = ctx.save, data = ctx.data or data(FM.game) }) or FM.game
    local ok, found = pcall(FM.eligibleMon, A, game, ctx.party, id)
    if ok then return found end
    V.warnOnce("fieldmoves.eligibility", found)
    return mon
  end, FM.PRIORITY)
  -- (Gen 3: the TM table is read again for each new session)
  local events = V.mod and V.mod.events
  if events and events.on then
    pcall(events.on, events, "game.ready", function(ev)
      if ev and ev.game then FM.game = ev.game end
      local A = FM.arm()
      if A.reset then A.reset() end
    end)
  end
  return true
end

return FM
