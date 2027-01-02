-- FREE ROAM / story_bw: the Story-progress block in Black and White (1.9.91).
-- How it goes about it is lib/story's; this is the world it walks in, by the engine's own
-- steps, with its people, scenes, ledges and doors.
--
-- A place on a line (Castelia City, Skyarrow Bridge, Victory Road) is written as a tile far
-- off to the right: M.RAIL + line * 256 + distance, and its lane + 64.

local V = ...
local Core = V.require("story")
local St = {}
St.__index = St

St.BUDGET = 0.004
St.RAIL = 16384
local dirs = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local floor = math.floor

local function pack(x, y, rail)
  if rail == nil or rail == false then return x, y end
  return St.RAIL + rail * 256 + x, y + 64
end
local function unpackAt(x, y)
  if x < St.RAIL then return x, y, nil end
  return (x - St.RAIL) % 256, y - 64, floor((x - St.RAIL) / 256)
end
St.pack = pack

-- what a field move clears out of the way (Services.faces), and a boulder a puzzle needs
local function obstacle(o)
  if o.script == 10004 and o.model == 108 then return "CUT" end
  if o.script == 10000 and (o.model == 8195 or o.model == 8197) then return "STRENGTH" end
end

function St.new(game, been, o)
  local self = setmetatable({ game = game, o = o, can = {}, scenes = {} }, St)
  for _, move in ipairs({ "CUT", "SURF", "STRENGTH", "WATERFALL" }) do self.can[move] = o.can(move) == true end
  local p, field = game.player, game.field
  -- somebody else at the place that is asked about, with this game's story
  self.probe = { stage = p.stage, season = p.season, flags = p.flags, vars = p.vars, postgame = p.postgame, townMap = p.townMap,
    party = p.party, badges = p.badges, gender = p.gender, defeatedTrainers = p.defeatedTrainers }
  self.services = setmetatable({}, { __index = function(_, k) if k == "surf" or k == "dive" then return nil end return p.services and p.services[k] end })
  self.probe.services = self.services
  self.core = Core.new({
    key = tostring,
    start = function(push) self:start(push) end,
    inner = function(map) local z = field:zone(map) return z == nil or z.indoor end,
    look = function(node, push) self:look(node, push) end,
    ground = function(map, x, y)
      if x >= St.RAIL then return true end
      local q = self:at(map, x, y)
      local attr, flags = field:surface(q, x, y)
      return flags ~= nil and (flags % 2 == 0 or flags % 4 == 2)
    end,
    stood = function(map, at, push)
      if field.ids[map] then
        local x, y = pack(at[1], at[2], at[3])
        push(map, x, y, at[4] == true)
      end
    end,
    inside = function(map, x, y)
      if x >= St.RAIL then return true end
      local index, owner = field:gridCell(self:at(map, x, y), x, y)
      return index ~= nil and field:mapName(owner) == map
    end,
    scene = function(map) return self:scene(map) end,
  }, been)
  return self
end

function St:at(map, x, y, rail, surf, upper)
  local q = self.probe
  q.map, q.x, q.y, q.rail, q.upper, q.dir = map, x, y, rail, upper and true or nil, "down"
  rawset(self.services, "surf", surf and map or nil)
  return q
end

function St:start(push)
  local game = self.game
  local p = game.player
  local at = self.from or p
  local x, y = pack(at.x, at.y, at.rail)
  push(at.map, x, y, p.services ~= nil and p.services.surf == at.map)
  local ok, list = pcall(function()
    local TownMap = require("src.core.game5.menu.TownMap")
    local Services = require("src.core.game5.Services")
    return Services.destinations(game), TownMap
  end)
  for _, place in ipairs(ok and list or {}) do
    local map = game.field:mapName(place.zone)
    local z = map and game.field:zone(map)
    -- (where that Fly comes down is a door of the town's own)
    for i = 0, z and z.warpCount - 1 or -1 do
      local w = z.warps[i]
      if w and w.dir then
        local d = dirs[w.dir]
        if w.rail then push(map, pack(w.x + floor(w.width / 2), w.y + floor(w.height / 2), w.rail))
        else push(map, w.x + floor(w.width / 2) + (d[1] > 0 and w.width or d[1]), w.y + floor(w.height / 2) + (d[2] > 0 and w.height or d[2]), false) end
        break
      end
    end
  end
end

-- A scene waits for the player on that spot?
function St:waits(q, x, y, rail)
  local field = self.game.field
  local was = q.rail
  q.rail = rail
  local ok, hit = pcall(field.triggerAt, field, q, x, y)
  q.rail = was
  return ok and hit ~= nil
end

function St:look(node, push)
  local field = self.game.field
  -- (on top of a fallen tree, or on the ground below it)
  local map, swim, above = node[1], node[4], node[6] == 1
  local x, y, rail = unpackAt(node[2], node[3])
  if not field:zone(map) then return end
  local z = field:zone(map)
  local function go(to, tx, ty, r, swims, cost, upper)
    local zz = field:zone(to)
    if not zz then return end
    if cost < 1 then
      local q = self:at(to, tx, ty, r, swims)
      if self:waits(q, tx, ty, r) then cost = 1 end
    end
    local a, b = pack(tx, ty, r)
    push(to, a, b, swims, nil, upper and 1 or nil, cost)
  end
  for dir, d in pairs(dirs) do
    local q = self:at(map, x, y, rail, swim, above)
    q.dir = dir
    local ok, kind, tx, ty, r, _, upper = pcall(field.step, field, q, dir)
    if ok then
      if kind == "floor" or kind == "grass" or kind == "end" then
        local wet = rail == nil and r == nil and field:water(self:at(map, tx, ty, nil, swim), tx, ty)
        go(map, tx, ty, r, wet and true or false, 0, upper)
      elseif type(kind) == "table" then
        go(kind.map, kind.x, kind.y, kind.rail, kind.surf and true or false, 0)
      elseif kind == "wall" or kind == nil then
        if rail == nil then
          local nx, ny = x + d[1], y + d[2]
          local p = self:at(map, x, y, nil, swim)
          local lands, lx, ly = field:ledge(p, nx, ny)
          -- (the edge of a bank is stepped over, onto the water and off it)
          local edge = field:attribute(p, nx, ny)
          if not lands and (edge == 65 or edge == 68) then
            nx, ny = nx + d[1], ny + d[2]
            local far = swim and field:tile(self:at(map, x, y, nil, swim), nx, ny)
            if far == "floor" or far == "grass" then go(map, nx, ny, nil, false, 0) end
            p = self:at(map, x, y, nil, swim)
          end
          if lands then go(map, lx, ly, nil, false, 0)
          elseif field:water(p, nx, ny) and not field:objectAt(p, nx, ny) then go(map, nx, ny, nil, true, self.can.SURF and 0 or 2)
          elseif field:attribute(p, nx, ny) == 64 then
            go(map, nx + d[1], ny + d[2], nil, true, self.can.WATERFALL and self.can.SURF and 0 or 2)
          end
        end
      elseif tx == nil or ty == nil then
      elseif kind ~= "sign" then
        -- somebody or something stands there
        local o = field:objectAt(self:at(map, x, y, rail, swim), tx, ty, r)
        local cost = 1
        if o then
          local move = obstacle(o)
          if move then cost = self.can[move] and 0 or 2
          -- (one who walks about is no roadblock, and a ball on the ground is picked up)
          elseif (o.movement or 0) >= 1 and (o.movement or 0) <= 13 or o.stone then cost = 0
          elseif o.kind == "gift" or o.model == 133 or o.script and o.script >= 7000 and o.script < 8000 then cost = 0 end
        end
        go(map, tx, ty, r, false, cost)
      end
    end
  end
end

-- A number that is another one as soon as anything has happened that could open a way
function St.mark(game, can)
  local p, sum = game.player, 0
  local function add(name, value)
    local h = 5381
    for i = 1, #name do h = (h * 33 + name:byte(i)) % 1000003 end
    sum = (sum + h * (value % 65521 + 1)) % 9007199254
  end
  for k, v in pairs(p.flags or {}) do if v then add("f" .. tostring(k), 1) end end
  for k, v in pairs(p.vars or {}) do if type(v) == "number" and v ~= 0 and (tonumber(k) or 0) > 0x402F then add("v" .. tostring(k), v) end end
  for name in pairs(can) do add("c" .. name, can[name] and 1 or 0) end
  return sum + (p.stage or 0) * 131 + (p.season or 0) * 17 + (p.postgame and 1 or 0)
end

function St:update(budget) return self.core:update(budget or St.BUDGET) end

-- A scene that plays as soon as the player comes to a place. It counts on them walking in, so
-- one doesn't fly in on it. (The first list of a zone's own script: variable, value, scene)
function St:scene(map)
  local game = self.game
  local z = game.field:zone(map)
  if not z or not z.init then return false end
  local ok, waits = pcall(function()
    local bytes = game.field.cart:member("a/0/5/7", z.init)
    local function u16(at) local a, b = bytes:byte(at + 1, at + 2) return a + b * 256 end
    for at = 0, 96, 6 do
      local kind = u16(at)
      if kind == 0 then return false end
      if kind == 1 then
        local row = at + 6 + u16(at + 2) + u16(at + 4) * 65536
        for _ = 1, 40 do
          local var, value = u16(row), u16(row + 2)
          if var == 0 then return false end
          local p = game.player
          if (p.vars and p.vars[var] or 0) == value and not (var >= 0x4000 and var <= 0x402F) then return true end
          row = row + 6
        end
      end
    end
    return false
  end)
  return ok and waits == true
end

function St:map(map) return self.core:map(map) end
function St:held(map, x, y) return self.core:held(map, x, y) end
function St:tile(map, x, y, rail)
  local a, b = pack(x, y, rail)
  return self.core:cell(map, a, b)
end

-- The places where the story ends, until it has
local LAST = { [136] = true, [137] = true, [138] = true, [139] = true }
function St.closed(game)
  local p = game.player
  local z = game.field:zone(p.map)
  if z and LAST[z.id] and not p.postgame then return "You can't fly here just now." end
end

return St
