-- FREE ROAM / landing_bw: how a flight may come down in Black and White (1.9.91).
--
-- lib/surface_bw knows how high things are. This knows what the place asks of whoever comes
-- down on it: on foot, on the water, or not at all. It changes nothing.

local V = ...
local L = {}
L.__index = L
local floor, abs = math.floor, math.abs

function L.new(field, surface) return setmetatable({ field = field, surface = surface }, L) end

-- The game's own ground at (x, y), as somebody on foot would stand on it: "foot", the height
-- and where that is to the game ({ x, y, rail }); or "surf"; or nil and why not.
-- h: about this high, where more than one floor is there
function L:ground(p, x, y, h)
  local field, surface = self.field, self.surface
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  if tx < 0 or ty < 0 then return nil, "wall" end
  local plan = surface:plan(p)
  if plan then
    local spot = plan.spots[tx .. ":" .. ty]
    if spot then
      if h and abs(spot.h - h) > 24 then return nil, "wall" end
      local Rails = require("src.core.game5.field.Rails")
      local q = setmetatable({ rail = spot.rail, x = spot.x, y = spot.y, upper = false }, { __index = p })
      q.upper = nil
      if Rails.tile(field, setmetatable({ map = p.map, rail = spot.rail, x = spot.x, y = spot.y, vars = p.vars, flags = p.flags, services = p.services }, nil),
        spot.x, spot.y, spot.rail) ~= "floor" then return nil, "someone" end
      return "foot", spot.h, { map = p.map, x = spot.x, y = spot.y, rail = spot.rail }
    end
    if not surface.mixed then return nil, "wall" end
  end
  local q = { map = p.map, x = tx, y = ty, stage = p.stage, season = p.season, flags = p.flags, vars = p.vars, services = p.services,
    postgame = p.postgame, townMap = p.townMap, party = p.party, badges = p.badges }
  local index, owner = field:gridCell(q, tx, ty)
  if not index then return nil, "wall" end
  local map = field:mapName(owner)
  q.map = map or p.map
  if field:water(q, tx, ty) then return "surf", surface:floor(q, x, y), { map = q.map, x = tx, y = ty } end
  local kind = field:tile(q, tx, ty)
  if type(kind) == "table" or kind == "end" then return nil, "door" end
  if kind ~= "floor" and kind ~= "grass" then return nil, kind == "wall" and "wall" or "someone" end
  return "foot", surface:floor(q, x, y), { map = q.map, x = tx, y = ty }
end

-- May the player come down at (x, y) from height h? can.surf: someone can use Surf.
--   "foot" or "surf", the height, what kind of perch if it is one, and where that is to the game
--   nil and why: "wall", "door", "someone", "surf"
function L:at(p, x, y, h, can)
  local kind, up = self.surface:standAt(p, x, y)
  if kind == "sea" then
    if not can.surf then return nil, "surf" end
    return "surf", up, "sea"
  end
  if kind then return "foot", up, kind end
  local how, y0, where = self:ground(p, x, y)
  if not how then return nil, y0 end
  -- a part of a building that can't be stood on is over it: eaves, a steep side
  local land, high, it = self.surface:under(p, x, y)
  if high and high > y0 + 20 and not (it and it.reach < 24) then return nil, "wall" end
  -- nor inside of anything
  if land and land > y0 + 24 and self:solid(p, x, y, land) then return nil, "wall" end
  if how == "surf" and not can.surf then return nil, "surf" end
  return how, y0, nil, where
end

-- Is what the land has over that spot something to stand under? (Branches are not: one comes
-- down past them)
function L:solid(p, x, y)
  -- (where the land itself is built, beams and roofs of it are as good as a wall)
  local z = self.field:zone(p.map)
  if z and self.surface.PLACES[z.id] then return true end
  local _, _, _, what = self.surface:under(p, x, y)
  return what ~= nil and what > 0
end

return L
