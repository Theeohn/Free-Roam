-- FREE ROAM / story_ds: the Story-progress block in HeartGold and SoulSilver.
-- How it goes about it is lib/story's; this is the world it walks in, by the
-- engine's own World:step, with its people, scenes, heights and doors.
--
-- The open maps lie side by side on one big grid. A place is still named by its
-- map and its tile on that grid.

local V = ...
local Maps = require("src.core.game4.Maps")
local Spawns = require("src.core.game4.field.Spawns")
local Core = V.require("story")
local Open = V.require("openland_ds")

local St = {}
St.__index = St

St.BUDGET = 0.003         -- seconds of a frame it may take
local dirs = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

-- What stands in the way until a field move takes it out of the way
local OBSTACLE = { [84] = "STRENGTH", [85] = "ROCK_SMASH", [86] = "CUT" }
local FIELD = { [17] = "WHIRLPOOL", [19] = "WATERFALL", [75] = "ROCK_CLIMB", [76] = "ROCK_CLIMB" }
-- (what lies about to be picked up is in nobody's way)
local BALL = 87

local function outdoor(map)
  local row = Maps.all[map]
  return row and (row.kind == 1 or row.kind == 2)
end
St.outdoor = outdoor

-- o: can(move), bicycle
function St.new(game, been, o)
  local self = setmetatable({ game = game, o = o, scenes = {}, can = {} }, St)
  for _, move in ipairs({ "STRENGTH", "ROCK_SMASH", "CUT", "WHIRLPOOL", "WATERFALL", "ROCK_CLIMB", "SURF" }) do
    self.can[move] = o.can(move) == true
  end
  self.core = Core.new({
    key = tonumber,
    start = function(push) self:start(push) end,
    inner = function(map) local row = Maps.all[map] return not (row and row.fly) end,
    look = function(node, push) self:look(node, push) end,
    ground = function(map, x, z)
      local tile = game.world:tile(map, x, z)
      return tile ~= nil and (tile < 0x8000 or FIELD[tile % 256] ~= nil)
    end,
    stood = function(map, at, push) push(map, at[1], at[2], at[4] == true, at[3]) end,
    inside = function(map, x, z)
      local cell = game.world:cell(map, x, z)
      return cell ~= nil and cell.map == map
    end,
    harbour = function(map) return map == 330 or map == 387 end,   -- Olivine's, Vermilion's
  }, been)
  return self
end

local function var(p, id) return p.vars and p.vars[tostring(id)] or 0 end

-- Spots of a map where a scene is waiting for the player
function St:waiting(map)
  local spots = self.scenes[map]
  if spots then return spots end
  spots = {}
  self.scenes[map] = spots
  local ok, data = pcall(function() return self.game.events:mapData(map) end)
  for _, ev in ipairs(ok and data and data.tiles or {}) do
    -- (the guards of Cycling Road only ask for a Bicycle)
    if not (self.o.bicycle and (ev.var == 0x4129 or ev.var == 0x412A)) and var(self.game.player, ev.var) == ev.value then
      for z = ev.z, ev.z2 - 1 do for x = ev.x, ev.x2 - 1 do spots[x * 8192 + z] = true end end
    end
  end
  return spots
end

function St:start(push)
  local p, world = self.game.player, self.game.world
  local at = self.from or p
  local swim = p.travel == "surf" or world.water[(world:tile(at.map, at.x, at.z) or 0) % 256] or false
  push(at.map, at.x, at.z, swim, at.y)
  -- ...and from the towns the game would FLY to
  for _, row in pairs(type(Spawns) == "table" and Spawns or {}) do
    if type(row) == "table" and row.fly and row.land and p.flags[tostring(row.flag)] and Maps.all[row.land.map] then
      push(row.land.map, row.land.x, row.land.z, false)
    end
  end
end

-- (a node's fifth place is its height)
function St:look(node, push)
  local world, p = self.game.world, self.game.player
  local map, x, z, swim, y = node[1], node[2], node[3], node[4], node[5]
  if not Maps.all[map] then return end
  y = y or map ~= 135 and world:height(map, x, z) or nil
  local state = { y = y, travel = swim and "surf" or nil }
  local function go(to, tx, tz, swims, ty, cost)
    if cost < 1 and self:waiting(to)[tx * 8192 + tz] then cost = 1 end
    push(to, tx, tz, swims, ty, nil, cost)
  end
  for dir, d in pairs(dirs) do
    local dest, reason, other = world:step(map, x, z, dir, p.starter, p.liftUp, state)
    if dest and dest.x and dest.z then
      if Maps.all[dest.map] then go(dest.map, dest.x, dest.z, swim and not dest.land and not dest.warp, dest.y, 0) end
    else
      local tx, tz = x + d[1], z + d[2]
      local cell = world:cell(map, tx, tz)
      local tile = cell and world:tile(map, tx, tz)
      local kind = tile and tile % 256
      -- (the game's maps have a waterfall, a whirlpool and a wall to climb as solid)
      if tile and (tile < 0x8000 or FIELD[kind]) and Maps.all[cell.map] then
        if reason == "object" and type(other) == "table" then
          -- someone who walks about is no roadblock, and trees and rocks go
          -- away with the right move
          local move, home = OBSTACLE[other.sprite], other.home
          local strolls = home and (home.rangeX ~= 0 or home.rangeZ ~= 0) and not (other.movement >= 14 and other.movement <= 17)
          local cost = 1
          if move then cost = self.can[move] and 0 or 2 elseif strolls or other.sprite == BALL then cost = 0 end
          go(cell.map, tx, tz, swim, y and world:height(cell.map, tx, tz, y), cost)
        elseif FIELD[kind] then
          go(cell.map, tx, tz, world.water[kind] and true or false, y and world:height(cell.map, tx, tz, y),
            self.can[FIELD[kind]] and 0 or 2)
        elseif not swim then
          local sea = world:canSurf(map, x, z, dir, y)
          if sea and Maps.all[sea.map] then go(sea.map, sea.x, sea.z, true, sea.y, self.can.SURF and 0 or 2) end
        end
      end
    end
  end
  -- (a field move's own tiles lead on in every direction)
  local here = (world:tile(map, x, z) or 0) % 256
  if FIELD[here] then
    for _, d in pairs(dirs) do
      local cell = world:cell(map, x + d[1], z + d[2])
      local tile = cell and world:tile(map, x + d[1], z + d[2])
      if tile and (tile < 0x8000 or FIELD[tile % 256]) and Maps.all[cell.map] then
        go(cell.map, x + d[1], z + d[2], world.water[tile % 256] and true or false, world:height(cell.map, x + d[1], z + d[2], y), 0)
      end
    end
  end
end

-- A number that is another one as soon as anything has happened that could open
-- a way: what was found out holds until then, for one flight after the other
function St.mark(game, can)
  local p, sum = game.player, 0
  local function add(name, value)
    local h = 5381
    for i = 1, #name do h = (h * 33 + name:byte(i)) % 1000003 end
    sum = (sum + h * (value % 65521 + 1)) % 9007199254
  end
  for k, v in pairs(p.flags or {}) do if v then add("f" .. tostring(k), 1) end end
  for k, v in pairs(p.vars or {}) do if type(v) == "number" and v ~= 0 and (tonumber(k) or 0) > 0x401F then add("v" .. tostring(k), v) end end
  for name in pairs(can) do add("c" .. name, can[name] and 1 or 0) end
  return sum
end

-- Some more of it. True once all of it is known.
-- (never over the land this mod adds, or it would be a way round every roadblock)
function St:update(budget) return Open.without(self.core.update, self.core, budget or St.BUDGET) end

-- A scene that plays as soon as the player comes to a map. It counts on them
-- walking in, so one doesn't fly in on it.
function St:scene(map)
  local ok, data = pcall(function() return self.game.events:mapData(map) end)
  local p = self.game.player
  local function value(id) return id >= 0x4000 and id < 0x8000 and var(p, id) or id end
  for _, v in ipairs(ok and data and data.conditions or {}) do
    -- (variables up to 0x401F belong to a visit, and are empty before it)
    if type(v[1]) == "number" and type(v[2]) == "number"
      and not (v[1] >= 0x4000 and v[1] <= 0x401F) and value(v[1]) == value(v[2]) then return true end
  end
  return false
end

-- May a flight go to a map? true, or false and why: "story" (it can't be got to
-- yet, or something is about to happen there) or "wait" (not known yet)
function St:map(map)
  local ok, why = Open.without(self.core.map, self.core, map)
  if ok and map ~= self.game.player.map and self:scene(map) then return false, "story" end
  return ok, why
end

-- ...past that tile, inside a map? true, false, "wait"
function St:held(map, x, z)
  if Open.here(self.game.world, map, x, z) then return false end
  return Open.without(self.core.held, self.core, map, x, z)
end

-- ...and come down on it?
-- (the new land is open with the route it belongs to)
function St:tile(map, x, z)
  local own = Open.here(self.game.world, map, x, z)
  if own then return self:map(own.map) end
  return Open.without(self.core.cell, self.core, map, x, z)
end

return St
