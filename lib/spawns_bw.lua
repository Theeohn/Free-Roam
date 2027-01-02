-- FREE ROAM / spawns_bw: wild Pokemon on the land this mod adds to Black and White (1.9.99).
--
-- The tall grass, the deep sand and snow and the water of that land have those of the nearest route that
-- has any for it, of the season it is. The game itself rolls for them (its own table, its rate, the
-- Repel, the ability of the first of the party), as if the step had been taken on that route: so
-- whatever changes what lives on a route (Modern Spawns, Vivid Worlds and the like) changes it here.

local V = ...
local M = {}
local floor, max, abs = math.floor, math.max, math.abs
local Scenery = V.require("scenery_bw")

local NOBODY = 4294967295
M.LAND, M.WATER = 1, 4                     -- the game's own numbers for grass and for water

-- the zones of the land with somebody in that kind of place, and a tile in the middle of each cell
local function places(game, method)
  local field = game.field
  local season = game.season or game.player.season or 1
  local key = method * 8 + season
  if M.field ~= field then M.field, M.known, M.near = field, {}, {} end
  local list = M.known[key]
  if list then return list, key end
  list = {}
  local who = { map = field:mapName(370), season = season, vars = game.player.vars, flags = game.player.flags }
  local rated = {}
  local z = field:zone(who.map)
  for cy = 0, z.matrix.height - 1 do
    for cx = 0, z.matrix.width - 1 do
      local index, owner = Scenery.native.cell(field, who, cx, cy)
      if index and owner and owner ~= NOBODY then
        if rated[owner] == nil then
          local map = field:mapName(owner)
          local zone = map and field:zone(map)
          local ok, rate = false, nil
          if zone and zone.encounter and not zone.indoor then ok, rate = pcall(game.battle.rate, game.battle, zone.encounter, method, season) end
          rated[owner] = ok and (tonumber(rate) or 0) > 0 and map or false
        end
        if rated[owner] then list[#list + 1] = { cx * 32 + 16, cy * 32 + 16, rated[owner] } end
      end
    end
  end
  M.known[key] = list
  return list, key
end

-- whose wild Pokemon they are at a tile of ours: the name of a map, or nil
function M.home(game, x, y, method)
  local list, key = places(game, method)
  local at = key * 4096 + floor(x / 8) * 128 + floor(y / 8)
  if M.near[at] ~= nil then return M.near[at] or nil end
  local best, far
  for _, e in ipairs(list) do
    local d = (e[1] - x) ^ 2 + (e[2] - y) ^ 2
    if not far or d < far then far, best = d, e[3] end
  end
  M.near[at] = best or false
  return best
end

-- The two mountain countries have Pokemon of their own, out of the game's own tables: in the snow
-- what lives about in winter (and by the Giant Chasm, in the east), on the sand the Desert Resort's.
local WINTER = 4
local function country(field, x, y, method)
  if method ~= M.LAND then return nil end
  local where, what = Scenery.country(x, y)
  if where == "sand" then return field:mapName(157) end
  if where ~= "snow" then return nil end
  return field:mapName(what == 11 and (x < 512 and 337 or 232) or 205), WINTER
end

-- whose wild Pokemon they are at a tile of ours, and of which season (nil: as it is)
function M.where(game, x, y, method)
  local map, season = country(game.field, x, y, method)
  return map or M.home(game, x, y, method), season
end

-- one step there: what the game would fight with, or nil
function M.roll(game, map, method, season)
  local Wild = require("src.core.game5.field.Wild")
  local field, p = game.field, game.player
  local own, had = p.map, rawget(field, "encounterMethod")
  local was = rawget(game, "season")
  p.map = map
  if season then game.season = season end
  field.encounterMethod = function() return method, false end
  local ok, options = pcall(Wild.step, game)
  p.map = own
  game.season = was
  field.encounterMethod = had
  if not ok then V.warnOnce("spawns_bw", options) return nil end
  return options
end

-- the player has moved on this mod's own land or water
function M.step(game, S, at)
  local p, field = game.player, S.field
  local tx, ty = floor(at.x + 0.5), floor(at.y + 0.5)
  local was = M.at
  if was and was[1] == tx and was[2] == ty then return end
  M.at = { tx, ty }
  local own = Scenery.tile(p, field, tx, ty)
  if not own then return end
  local method = own == "water" and M.WATER or own == "land" and Scenery.grassy(p, field, tx, ty) and M.LAND or nil
  -- (two tiles by foot or so between one and the next, as the game has it)
  game.steps = (game.steps or 0) + 1
  pcall(function() require("src.core.game5.Services").step(game) end)
  if game.player.repelSteps and not game.script and require("src.core.game5.Repel").step(game) then return end
  if not method or game.steps < 3 or game.script or game.mode ~= "field" then return end
  local map, season = country(field, tx, ty, method)
  if not map then map = M.home(game, tx, ty, method) end
  local options = map and M.roll(game, map, method, season)
  if options then
    game.steps = 0
    S.moving = false
    game:event(require("src.core.game5.Story").wild, options)
    return true
  end
end

return M
