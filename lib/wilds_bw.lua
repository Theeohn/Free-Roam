-- FREE ROAM / wilds_bw: Wilds of Hoenn in Black and White (1.9.91).
--
-- As lib/wilds_ds for HeartGold and SoulSilver, on this game's own fields. These two games
-- have no Pokemon walking behind the player: the partner is all that mod's. It is told
-- where the player and the partner really are, FLY and RIDE lead the partner's menu, and no
-- wild Pokemon below starts a battle with somebody in the air or on a roof.

local V = ...

local M = {}
local floor, abs = math.floor, math.abs
local PREFIX = "free_roam:"
M.LOOK_EVERY = 60         -- frames between two looks for it
M.CONTACTS = { "checkContact", "onPlayerStepped", "onChaserContact", "onPlayerBumped", "meet" }

local arm, found, left
local wait = 0

local function exports()
  local mod = V.mod
  if not (mod and type(mod.find) == "function") then return nil end
  local ok, it = pcall(mod.find, "wilds_of_hoenn")
  local ex = ok and type(it) == "table" and it.exports
  return type(ex) == "table" and type(ex.enginePatch) == "table" and ex.enginePatch.isBw and ex or nil
end

-- the running game's state, or nil
local function state()
  local S = arm and arm.state
  return S and S.game and S.game.player and S.field and S or nil
end
local function aloft(S) return S ~= nil and (S.fly ~= nil or S.perch ~= nil) end

-- the party's own record behind the stand-in it hands around, and its place
function M.record(mon)
  local S = state()
  local EP = found and found.enginePatch
  if not (S and EP and type(EP.partyMons) == "function") then return nil end
  local ok, list = pcall(EP.partyMons)
  if not ok or type(list) ~= "table" then return nil end
  local plain = arm.record(mon)
  for slot, own in ipairs(S.game.player.party) do
    if list[slot] == mon or own == plain then return own, slot, list[slot] end
  end
end

-- Who is out: the one that mod has chosen. nil: that is for the game to say
function M.partner()
  local fi = found and found.followerInteraction
  if type(fi) ~= "table" or type(fi.companionMon) ~= "function" then return nil end
  local ok, mon = pcall(fi.companionMon, fi)
  if ok and mon then return M.record(mon) end
end

local function wrap(t, name, make)
  local before = type(t) == "table" and t[name]
  if type(before) ~= "function" then return end
  local own = rawget(t, name)
  local mine = make(before)
  t[name] = mine
  left[#left + 1] = function() if rawget(t, name) == mine then t[name] = own end end
end

-- the partner on a roof, as the partner on the ground is told
local up
local function mate(S)
  local m, p = S.mate, S.game.player
  if not up or up.of ~= m then up = { of = m, elevation = 0, hidden = false } end
  up._map, up.cellX, up.cellY = p.map, floor(m.x + 0.5), floor(m.y + 0.5)
  up.targetX, up.targetY = up.cellX, up.cellY
  -- (as with the one on the ground, by the way the camera looks, and at its own height)
  local rx, rz = arm.axes(S, p)
  local b = S.perch or m
  local dx, dy = m.x - b.x, m.y - b.y
  up.px, up.py, up.facing, up.h = (b.x + dx * rx + dy * rz) * 16, (b.y + dy * rx - dx * rz) * 16, m.dir, m.h
  up._at, up._to = { x = up.cellX, y = up.cellY }, { x = up.cellX, y = up.cellY }
  return up
end
local function walk(S, n)
  n.moving = S.moving and true or false
  n.stepFrames = math.max(4, floor((S.stride or 0.27) * 60 + 0.5))
  n.progress = n.moving and floor((S.way or 0) % 1 * n.stepFrames) or 0
  return n
end

-- ...and the one on the ground: that mod's own record stays as it is, this stands before it
local beside
local function shown(n)
  if not beside then beside = setmetatable({}, { __index = function(t, k) local of = rawget(t, "_of") return of and of[k] end }) end
  rawset(beside, "_of", n)
  return beside
end

-- ------- its wild Pokemon on the land this mod adds -----------------------------------------------------------
-- That mod reads the ground of the game's maps, and out here there is none. While the player stands on
-- land or water of ours it is told of a square of it around him instead: where the grass and the water
-- are, how high, and the Pokemon of the route it lies by (as for the game's own encounters, lib/spawns_bw).
local Scenery, Spawns = V.require("scenery_bw"), V.require("spawns_bw")
local OWN = "free_roam_land"
local HALF, DRIFT = 48, 28   -- tiles: half the square, and how far from its middle before it follows
local area                   -- { x, y = its middle, was = the map that mod had before, list = who lives here }

-- the player's tile, when he stands on land or water of ours
local function here(S)
  local at = S and not S.fly and S.perch
  if not at then return nil end
  local x, y = floor(at.x + 0.5), floor(at.y + 0.5)
  if Scenery.ground(S.game.player, S.field, x, y) then return x, y end
end
local function tileOf(x, y)
  local S = state()
  if S then return Scenery.ground(S.game.player, S.field, x, y) end
end

-- whose Pokemon are at a tile: the zone's own name for that mod, and the season they are of
local function zoneAt(game, field, x, y, method)
  local map, season = Spawns.where(game, x, y, method)
  local z = map and field:zone(map)
  return z and "ZONE_" .. z.id, season, map
end
local function during(game, season, fn, ...)
  local was = rawget(game, "season")
  if season then game.season = season end
  local ok, a, b = pcall(fn, ...)
  game.season = was
  if not ok then V.warnOnce("wilds_bw.land", a) return nil end
  return a, b
end

local function lives(EP, game, field, x, y)
  local out = {}
  for _, e in ipairs({ { Spawns.LAND, "land" }, { Spawns.WATER, "water" } }) do
    local id, season = zoneAt(game, field, x, y, e[1])
    local t = id and during(game, season, EP.tableFor, id)
    if type(t) == "table" then
      out[e[2]] = t[e[2]]
      if e[2] == "water" then out.superRod = t.superRod end
    end
  end
  return next(out) and out or nil
end

-- a battle with one of them is fought as on the route it came from
local function there(before)
  return function(...)
    local S = state()
    local x, y = here(S)
    if not (area and x) then return before(...) end
    local p = S.game.player
    local _, season, map = zoneAt(S.game, S.field, x, y, tileOf(x, y) == "water" and Spawns.WATER or Spawns.LAND)
    if not map then return before(...) end
    local own, px, py, was = p.map, p.x, p.y, rawget(S.game, "season")
    p.map, p.x, p.y = map, x, y
    if season then S.game.season = season end
    local ok, a, b = pcall(before, ...)
    p.map, p.x, p.y, S.game.season = own, px, py, was
    if not ok then error(a, 0) end
    return a, b
  end
end

local function landOver(EP)
  local function over(name, make) wrap(EP, name, function(before) return make(before) end) end
  over("playerCell", function(before)
    return function(...)
      local S = state()
      local x, y = here(S)
      if not (area and x) then return before(...) end
      return { x = x, y = y, targetX = x, targetY = y, facing = S.game.player.dir, moving = S.moving and true or false }
    end
  end)
  over("mapBounds", function(before) return function(...) if area then return 2 * HALF, 2 * HALF end return before(...) end end)
  over("mapOrigin", function(before) return function(...) if area then return area.x - HALF, area.y - HALF end return before(...) end end)
  over("mapType", function(before) return function(id) if area and (id == nil or id == OWN) then return 3 end return before(id) end end)
  over("tableFor", function(before) return function(id) if area and (id == nil or id == OWN) then return area.list end return before(id) end end)
  over("neighbourMapIds", function(before) return function(...) if area then return {} end return before(...) end end)
  over("reachStart", function(before) return function(...) if area then return nil end return before(...) end end)
  over("reachFingerprint", function(before) return function(...) if area then return 1 end return before(...) end end)
  over("terrainAt", function(before)
    return function(x, y)
      if not area then return before(x, y) end
      local k, _, grass = tileOf(x, y)
      if k == "water" then return "water" end
      return k == "land" and grass and "land" or nil
    end
  end)
  over("isGrass", function(before)
    return function(x, y)
      if area then local k, _, grass = tileOf(x, y) if k then return k == "land" and grass end end
      return before(x, y)
    end
  end)
  for name, want in pairs({ isWater = "water", waterFree = "water", cellFree = "land" }) do
    over(name, function(before)
      return function(x, y)
        if area then local k = tileOf(x, y) if k then return k == want end end
        return before(x, y)
      end
    end)
  end
  over("isWall", function(before)
    return function(x, y)
      if area then local k = tileOf(x, y) if k then return k ~= "land" and k ~= "water" end end
      return before(x, y)
    end
  end)
  -- one step of a wild Pokemon of ours: over its own level, on the grass side or the water side
  over("canEnter", function(before)
    return function(g, tx, ty, opts)
      if not area then return before(g, tx, ty, opts) end
      if not (opts and opts.fromX) then return false end
      local k, h = tileOf(tx, ty)
      local from, level = tileOf(opts.fromX, opts.fromY)
      if not ((k == "land" or k == "water") and k == from and h == level) then return false end
      local x, y = here(state())
      if x == tx and y == ty then return false end
      if EP._blocks then
        local ok, hit = pcall(EP._blocks, tx, ty, nil)
        if ok and hit then return false end
      end
      return true
    end
  end)
  over("rollSweetScent", function(before)
    return function(id, terrain, cell)
      local S = state()
      if not (area and S and cell) then return before(id, terrain, cell) end
      local zone, season = zoneAt(S.game, S.field, cell.x, cell.y, terrain == "water" and Spawns.WATER or Spawns.LAND)
      if not zone then return nil end
      return during(S.game, season, before, zone, terrain, cell)
    end
  end)
  -- they stand at the height of our land (the game knows of none out there, and would put them under it)
  for _, name in ipairs({ "Forest", "Winter" }) do
    local ok, ground = pcall(require, "src.core.game5.field." .. name)
    if ok then
      wrap(ground, "height", function(before)
        return function(field, p, x, y, upper)
          if area then
            local k, h = tileOf(x, y)
            if k and h then return h end
          end
          return before(field, p, x, y, upper)
        end
      end)
    end
  end
  over("startWild", there)
  over("startWildHerd", there)
end

-- keeps that mod's square about the player while he is out on ours, and gives it its map back after
local function wander(game)
  local sm = found and found.spawnManager
  local S = state()
  if not (sm and S) then return end
  local x, y = here(S)
  local EP = found.enginePatch
  if x then
    local new = not area or sm.mapId ~= OWN
    if new or abs(x - area.x) > DRIFT or abs(y - area.y) > DRIFT then
      local before = area and area.was
      if sm.mapId ~= OWN then before = sm.mapId end
      area = nil
      local list = lives(EP, game, S.field, x, y)
      area = { x = x, y = y, was = before, list = list }
      if new then
        sm:onMapEntered(OWN, game)
      else
        -- (the square moves on: those far behind are let go, the others stay where they are)
        local far = {}
        for id, e in pairs(sm.entities) do if abs(e.cellX - x) > HALF - 8 or abs(e.cellY - y) > HALF - 8 then far[#far + 1] = id end end
        for _, id in ipairs(far) do sm:despawn(id) end
        sm.source:loadMap(OWN)
      end
    end
  elseif area and not S.fly then
    local was = area.was
    area = nil
    if sm.mapId == OWN then sm:onMapEntered(was, game) end
  end
end

local function takeOver(ex)
  local EP = ex.enginePatch
  wrap(EP, "followerCurrent", function(before)
    return function(...)
      local S = state()
      if S and S.perch and not S.fly then
        if S.mate and not S.ride then return walk(S, mate(S)) end
        return nil
      end
      local n = before(...)
      if S and (S.fly or S.ride or arm.swims(S.game, S)) then return nil end
      if not n then beside = nil end
      if not (n and S) then return n end
      local x, y, dir, h = arm.partnerAt(S.game, S)
      if x then
        n = shown(n)
        -- (where the camera turns with the way, that mod lays its pixels out as the camera sees them)
        local rx, rz = arm.axes(S, S.game.player)
        local b = S.body
        local dx, dy = x - b.x, y - b.y
        n.px, n.py, n.facing = (b.x + dx * rx + dy * rz) * 16, (b.y + dy * rx - dx * rz) * 16, dir or n.facing
        if h then n.h = h end
        walk(S, n)
      end
      return n
    end
  end)
  wrap(EP, "playerPixel", function(before)
    return function(...)
      local S = state()
      local at = S and (S.fly or S.perch or (not S.game.motion or S.game.motion == S.quick) and S.body) or nil
      if at then return at.x * 16, at.y * 16 end
      return before(...)
    end
  end)
  wrap(EP, "followerInFacingCell", function(before)
    return function(...)
      local S = state()
      if aloft(S) then return not S.fly and arm.facesMate(S.game, S) and mate(S) or nil end
      return before(...)
    end
  end)
  for _, name in ipairs(M.CONTACTS) do
    wrap(ex.battleTrigger, name, function(before)
      return function(...)
        -- (on land of ours one stands on the ground, wherever the game's record of him is)
        if aloft(state()) and not here(state()) then return nil end
        return before(...)
      end
    end)
  end
  V.try("wilds_bw.land", landOver, EP)
  local fi = ex.followerInteraction
  wrap(fi, "rowsFor", function(before)
    return function(self, name)
      local rows = before(self, name)
      if name ~= "main" or type(rows) ~= "table" then return rows end
      local own, slot = M.record(self.mon)
      local S = state()
      if not (own and S) then return rows end
      local out = {}
      for _, row in ipairs(arm.offersOf(S.game, own, slot)) do
        out[#out + 1] = { row[1]:sub(1, 1) .. row[1]:sub(2):lower(), PREFIX .. row[1] }
      end
      for _, row in ipairs(rows) do out[#out + 1] = row end
      return out
    end
  end)
  wrap(fi, "onChoice", function(before)
    return function(self, index)
      local row = self.state == "menu" and self.menuRows and self.menuRows[(tonumber(index) or -1) + 1]
      local what = row and type(row[2]) == "string" and row[2]:match("^" .. PREFIX .. "(.+)$")
      if not what then return before(self, index) end
      local own = M.record(self.mon)
      pcall(self.abort, self)
      -- (the menu is still closing: on the next free frame)
      M.pending = { what = what, mon = own }
    end
  end)
end

-- Its talk, up on a roof: true when that mod has the partner, whatever it says
function M.talk(game)
  local fi = found and found.followerInteraction
  if type(fi) ~= "table" or type(fi.tryStart) ~= "function" then return false end
  local ok, err = pcall(fi.tryStart, fi, game)
  if not ok then V.warnOnce("wilds_ds.talk", err) return false end
  return true
end

function M.active() return found ~= nil end

-- every step of the game
function M.frame(game)
  wait = wait - 1
  if wait <= 0 then
    wait = M.LOOK_EVERY
    local ex = exports()
    if ex ~= found then
      M.release()
      found, left = ex, {}
      if ex then V.try("wilds_ds", takeOver, ex) end
    end
  end
  if found then V.try("wilds_bw.wander", wander, game) end
  local todo = M.pending
  if todo and arm.roaming(game) and (not game.motion or game.motion == arm.of(game).quick) then
    M.pending = nil
    for slot, own in ipairs(game.player.party) do
      if own == todo.mon then
        for _, row in ipairs(arm.offersOf(game, own, slot)) do
          if row[1] == todo.what then row[2]() return end
        end
      end
    end
  end
end

function M.release()
  for i = #(left or {}), 1, -1 do left[i]() end
  found, left, up, beside, M.pending, wait, area = nil, {}, nil, nil, nil, 0, nil
end

function M.start(a) arm = a end

return M
