-- FREE ROAM / spawns_ds: who lives in the snow between Blackthorn City and Indigo Plateau.
--
-- All the new land has the wild Pokemon of the route it lies by, as the game itself looks them
-- up. In the snow about every other one is an Ice type instead, at the level of that route:
--   * with WoobleSpawns (modern_spawns) those of its own list, of the generations it is set to
--     (with WoobleDex that is up to the newest)
--   * without it those of the Ice Path and Mt. Silver in this game
-- It is done where the game rolls a wild Pokemon, so Vivid Worlds' visible ones have them too.

local floor, max, min = math.floor, math.max, math.min
local V = ...
local Open = V.require("openland_ds")
local M = {}

M.SHARE = 0.55
M.ICE = 15                                -- the type's number in these games
M.PLACES = { 120, 237, 238, 459, 465, 463, 464 }   -- the Ice Path and Mt. Silver
M.ODDS = { 20, 20, 10, 10, 10, 10, 5, 5, 4, 4, 1, 1 }
M.RARE = { c = 6, common = 6, u = 3, uncommon = 3, r = 1, rare = 1 }

-- How much of what is around the player is snow, 0 to 1
function M.cold(world, map, x, z)
  local n, all = 0, 0
  for j = -4, 4, 4 do
    for i = -4, 4, 4 do
      all = all + 1
      if Open.snow(world, map, x + i, z + j) then n = n + 1 end
    end
  end
  return n / all
end

-- { { species, weight }, ... } of this game's own
local function native(Wild, cart, hour)
  M.own = M.own or {}
  local period = (hour < 4 or hour >= 20) and 2 or hour < 10 and 0 or 1
  if M.own[period] then return M.own[period] end
  local Maps, list, seen = require("src.core.game4.Maps"), {}, {}
  for _, id in ipairs(M.PLACES) do
    local bank = Maps.all[id] and Maps.all[id].land
    if bank then
      local t = Wild.table(cart, bank)
      for slot = 0, 11 do
        local sp = t.u16(20 + period * 24 + slot * 2)
        if sp > 0 and M.icy(cart, sp) then
          if not seen[sp] then seen[sp] = { sp, 0 } list[#list + 1] = seen[sp] end
          seen[sp][2] = seen[sp][2] + M.ODDS[slot + 1]
        end
      end
    end
  end
  M.own[period] = list
  return list
end

function M.icy(cart, species)
  local ok, yes = pcall(function()
    local data = cart:member("a/0/0/2", species)
    return data:byte(7) == M.ICE or data:byte(8) == M.ICE
  end)
  return ok and yes
end

-- WoobleSpawns' Ice types for this level, or nil
local function modern(game, level)
  local other = V.mod and V.mod:find("modern_spawns")
  local api = other and other.exports
  if not (api and type(api.candidates) == "function" and api.isActive and api.isActive()) then return nil end
  local key = table.concat(api.generations and api.generations() or {}, ",") .. "/" .. floor(level / 5)
  M.pool = M.pool or {}
  if M.pool[key] then return M.pool[key] end
  local Ids = require("src.mods.gen4.Ids").of(game.cart or game.world.cart)
  local list = {}
  for _, c in ipairs(api.candidates({ terrain = "grass", generations = api.generations and api.generations() or nil }) or {}) do
    local ice, cold = false, false
    for _, t in ipairs(c.types or {}) do if t == "ICE" then ice = true end end
    for _, h in ipairs(c.habitats or {}) do if h == "snow" then cold = true end end
    if ice and not c.special and (c.minLevel or 1) <= level + 4 and (c.maxLevel or 100) >= level - 15 then
      local number = Ids:id("species", c.id)
      if number then list[#list + 1] = { number, (M.RARE[c.rarity] or 2) * (cold and 2 or 1) } end
    end
  end
  M.pool[key] = list
  return list
end

function M.pick(game, Wild, level, hour)
  local ok, list = pcall(modern, game, level)
  if not ok then V.warnOnce("spawns.modern", list) list = nil end
  if not list or #list < 2 then list = native(Wild, game.world.cart, hour) end
  local sum = 0
  for _, e in ipairs(list) do sum = sum + e[2] end
  if sum <= 0 then return nil end
  local at = love.math.random() * sum
  for _, e in ipairs(list) do
    at = at - e[2]
    if at <= 0 then return e[1] end
  end
  return list[#list][1]
end

function M.install(current)
  local Wild = require("src.core.game4.battle.Wild")
  local before = Wild.roll
  Wild.roll = function(cart, rows, random, hour, context)
    local r = { before(cart, rows, random, hour, context) }
    local game = current()
    local p = game and game.player
    if r[1] and not r[3] and p and game.world and not (context and (context.contest or context.safari or context.surf)) then
      local ok, other = pcall(function()
        if love.math.random() < M.SHARE * M.cold(game.world, p.map, p.x, p.z) then return M.pick(game, Wild, r[2], hour or 12) end
      end)
      if not ok then V.warnOnce("spawns", other) elseif other then r[1] = other end
    end
    return unpack(r, 1, 8)
  end
end

return M
