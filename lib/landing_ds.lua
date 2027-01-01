-- FREE ROAM / landing_ds: how a flight may come down in HeartGold and SoulSilver.
--
-- lib/surface_ds knows how high things are. This knows what the place asks of
-- whoever comes down on it: on foot, on the water, on the Bicycle, or not at
-- all. It changes nothing. The arm puts the player down the way it says.

local V = ...

local L = {}
L.__index = L

-- Cycling Road: Route 17's road, and what leads to it on the near side of both
-- gates, Route 16's and Route 18's. The other halves of those two routes are
-- ordinary ground. Beyond the gates nobody is asked for a Bicycle, so this goes
-- by the place and not by the map. { map, left, top, right, bottom }
L.ROAD = {
  { 25, 1120, 288, 1151, 415 },
  { 24, 1120, 274, 1151, 287 },
  { 26, 1131, 416, 1140, 428 }, { 26, 1131, 425, 1155, 428 },
}

-- MetatileBehavior numbers, as in the engine's World.lua
local function kinds(...)
  local set = {}
  for _, k in ipairs({ ... }) do set[k] = true end
  return set
end
L.SEA = kinds(16, 21, 42, 124)                -- open water to swim on
L.NEVER = kinds(17, 18, 19, 20, 25,           -- whirlpool, waterfall and its edges, currents
  80, 81, 82, 83, 120,
  32, 34,                                     -- ice, the path behind a waterfall
  56, 57, 58, 59)                             -- ledges
L.DECK = kinds(112, 113, 114, 115)            -- bridges: there may be water or a path below

-- What of the land itself one comes down through: branches, tall grass, shade
local function through(what)
  if not what then return true end
  for _, part in ipairs({ "tree", "momi", "l_grass", "kage", "shadow" }) do
    if what:find(part, 1, true) then return true end
  end
  return false
end

function L.new(world, surface)
  return setmetatable({ world = world, surface = surface }, L)
end

function L.road(map, x, z)
  for _, r in ipairs(L.ROAD) do
    if map == r[1] and x >= r[2] and x <= r[4] and z >= r[3] and z <= r[5] then return true end
  end
  return false
end

-- Plain ground on the game's own map, but in the water as it is drawn: a pier's
-- posts in Olivine City, the rim of the fountain in National Park. As high as the
-- water beside it, and no step leads onto it or off it.
function L:adrift(map, x, z, y)
  local world, wet = self.world, false
  for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
    local tile = world:tile(map, x + d[1], z + d[2])
    if tile and world.water[tile % 256] and math.abs((world:height(map, x + d[1], z + d[2]) or y) - y) < 1 then wet = true end
  end
  if not wet then return false end
  for _, dir in ipairs({ "up", "down", "left", "right" }) do
    if world:step(map, x, z, dir, nil, nil, { y = y }) then return false end
  end
  return true
end

-- May the player come down at (x, z)? can.bike: there is a Bicycle in the Bag.
-- can.surf: someone can use Surf and the Badge is there.
--   "foot", "surf" or "bike", the height, and what kind of perch if it is one
--   ("roof", "top", "tip", "pool"). On a perch the game's own tile below means
--   nothing: no door, no grass, no ledge there may do anything to the player.
--   nil and why: "wall", "ground", "hole", "door", "someone", "surf", "bike"
function L:at(map, x, z, can)
  local kind, h = self.surface:standAt(map, x, z)
  if kind then return "foot", h, kind end
  local world = self.world
  local tx, tz = math.floor(x + 0.5), math.floor(z + 0.5)
  local cell = world:cell(map, tx, tz)
  local tile = cell and world:tile(map, tx, tz)
  if not tile or tile >= 0x8000 then return nil, "wall" end
  local here = tile % 256
  if L.NEVER[here] then return nil, "ground" end
  -- from the air it is the upper floor: a bridge's deck, never what is below it
  local y = world:height(map, x, z, 0x10000)
  -- A part of a building that can't be stood on is over it: eaves, a steep
  -- side. (Branches, lamps and flags are no matter: one comes down past them.)
  local ground, building, what = self.surface:under(map, x, z)
  if building and building > y + 20 then return nil, "wall" end
  -- Nor inside of anything: where nobody was meant to get, the game's own floor
  -- can be well below the ground that is drawn.
  if ground and ground > y + 10 and not through(what) then return nil, "wall" end
  -- And nothing holds you in mid-air, though the game's floor runs on over a
  -- hole. (A pit whose bottom can be stood on, like the one on Cinnabar Island,
  -- was a landing already. A pond's floor is over its water. A footbridge is an
  -- object of its own and holds as it looks.)
  local top = ground and ground < y - 12 and self.surface:heightAt(map, x, z)
  if top and top < y - 12 and not L.SEA[here] and not L.DECK[here] then return nil, "hole" end
  if world:leadsOut(cell.map, tx, tz) then return nil, "door" end
  if not world:canStand(cell.map, tx, tz, nil, { y = y, travel = L.SEA[here] and "surf" or nil }) then
    return nil, "someone"
  end
  if L.SEA[here] then
    if not can.surf then return nil, "surf" end
    return "surf", y
  end
  if here == 0 and self:adrift(cell.map, tx, tz, y) then return nil, "wall" end
  if L.road(cell.map, tx, tz) then
    if not can.bike then return nil, "bike" end
    return "bike", y
  end
  return "foot", y
end

return L
