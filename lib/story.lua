-- FREE ROAM / story: the Story-progress block (1.9.9), in every game.
-- (HeartGold and SoulSilver ask through lib/story_ds, on the engine's own step.)
--
-- No list of roadblocks: the game is asked. From where the player stands, from
-- every town the game's own FLY goes to and from every map they have stood on,
-- this walks and swims everywhere a step can go right now: past nobody who
-- stands in the way, over no spot where a scene still waits, through every
-- door. What that doesn't get to is closed to a flight as well, and opens by
-- itself as soon as the story moves the person or plays the scene.
--
-- Then it goes on, past the people and the scenes, and last of all past what
-- a field move is missing for. So every place has a price:
--   0  the player can get there now
--   1  someone, or a scene, is in the way: a roadblock of the story
--   2  a field move is (or a roadblock and a field move)
--   -  nobody ever walks there: a mountain's top, the far side of a fence. No
--      roadblock, so it is landed on as it always was -- unless a walk from up
--      there leads into what is closed.
--
-- A flight is held in the air at the edge of a map that isn't open, and inside
-- a map where a roadblock's far side begins (M:held). It comes down on nothing
-- that is closed (M:cell).
--
-- It takes a second or so, spread over the frames of the flight, and starts
-- under the player: well ahead of them. A flight waits at a line it isn't sure
-- of yet.
--
-- The arm gives it the world (Arm.story): see M.gen1, M.gen2 and M.gen3 below.
--   start(push)           where to begin
--   inner(map)            is it a house or a cave? They are looked through later (or nil)
--   ground(map, x, y)     is that cell anything to stand or swim on? (or nil)
--   look(node, push)      the steps from one cell
--   inside(map, x, y)     is there such a cell?
--   harbour(map)          a port: the sea behind the sailors is no way on
-- push(map, x, y, swim, extra, level, cost); a node is { map, x, y, swim, extra,
-- level } (level: under a bridge and over it are two places).

local V = ...

local M = {}
M.__index = M

M.BUDGET = 0.002          -- seconds of a frame it may take
-- What is behind somebody is only a way on if it leads to a map that isn't open:
-- not the yard of a Day Care, or the sea of a port nobody sails from. Through a
-- door that counts from so many cells on: a doorstep with a guard is no way on
M.POCKET = 40
M.NEAR = 12               -- cells around a flight that are looked at while the rest isn't known
local DIRS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local clock = os.clock
local WIDE = 65536        -- (HeartGold's one big map is wider than 4096)
M.WIDE = WIDE

function M.new(world, been)
  return setmetatable({ world = world, been = been or {}, scenes = {}, seen = {}, looked = {}, open = {}, lines = {}, passed = {}, bare = {}, asked = 0,
    list = { [0] = {}, {}, {} }, head = { [0] = 1, 1, 1 }, late = { [0] = {}, {}, {} }, first = { [0] = 1, 1, 1 },
    phase = 0, price = 0, done = false }, M)
end

local function pusher(self)
  return function(map, x, y, swim, extra, level, cost)
    if map == nil or x == nil or y == nil then return end
    cost = math.max(cost or 0, self.price)
    if cost > (self.most or 2) then return end
    local cells, looked = self.seen[map], self.looked[map]
    if not cells then
      cells, looked = {}, {}
      self.seen[map], self.looked[map] = cells, looked
    end
    local c = y * WIDE + x
    local k = c * 32 + (level or 0) * 2 + (swim and 1 or 0)
    if looked[k] and looked[k] <= cost then return end
    looked[k] = cost
    if not cells[c] or cells[c] > cost then cells[c] = cost end
    if cost == 0 then self.open[map] = true end
    -- (a big world: out of doors first, where a flight is on its way)
    local inner = self.world.inner
    local list = (inner and inner(map) and self.late or self.list)[cost]
    list[#list + 1] = { map, x, y, swim and true or false, extra, level, k }
  end
end

-- The steps from one place. One it can't read leads nowhere: closed, not open
local function look(self, node, push)
  local ok, err = pcall(self.world.look, node, push)
  if not ok then V.warnOnce("story.look", err) end
  return ok
end

local function stoodOn(self)
  for map, at in pairs(self.been) do
    if self.world.key then map = self.world.key(map) end
    if map and type(at) == "table" and at[1] and at[2] then pcall(self.world.stood, map, at, self.push) end
  end
end

-- Some more of it, up to a price (all of it, without one). True once that is known.
function M:update(budget, upto)
  upto = upto or 2
  if self.phase > upto then return true end
  if not self.push then
    self.push = pusher(self)
    local ok, err = pcall(self.world.start, self.push)
    if not ok then V.warnOnce("story.start", err) end
    stoodOn(self)
  end
  local stop, n = clock() + (budget or M.BUDGET), 0
  while self.phase <= upto do
    n = n + 1
    if n % 16 == 0 and clock() > stop then return false end
    local p = self.phase
    local list, head = self.list[p], self.head
    local node = list[head[p]]
    -- (one in four is in a house or a cave: a gate leads on, too)
    if not node or self.asked % 4 == 3 and self.late[p][self.first[p]] then
      list, head = self.late[p], self.first
      node = list[head[p]]
    end
    if node then
      list[head[p]] = false
      head[p] = head[p] + 1
      self.asked = self.asked + 1
      if self.looked[node[1]][node[7]] == p then
        self.price = p
        look(self, node, self.push)
      end
    else
      self.list[p], self.late[p] = {}, {}
      self.phase = p + 1
      self.done = true
      if self.phase == 3 then self.looked = {} end
    end
  end
  return true
end

-- No more of it: what isn't known by now is closed
function M:stop()
  self.phase, self.done = 3, true
  self.list, self.head = { [0] = {}, {}, {} }, { [0] = 1, 1, 1 }
  self.late, self.first = { [0] = {}, {}, {} }, { [0] = 1, 1, 1 }
end

-- A game that can't be read at all: open is only the cell a flight began on
-- (and up on a roof or a rock, which is no part of this)
function M.closed(map, x, y)
  local self = M.new({ look = function() end, inside = function() return false end }, {})
  self:stop()
  if map and x and y then
    self.seen[map] = { [y * WIDE + x] = 0 }
    self.open[map] = true
  end
  self.blind = true
  return self
end

-- May a flight go to a map? true, or false and "story" (it can't be got to yet,
-- or a scene begins there as soon as the player walks in: it counts on them
-- walking in) or "wait" (not known yet)
local function opened(self, map)
  -- (a map nobody walks to goes by another one: lib/clifftop_gsc)
  local like = self.world.like
  if self.open[map] then return true end
  local wild = self.world.wild
  local owner = wild and wild(map)
  if owner then return self.open[owner] or false end
  return like ~= nil and like[map] ~= nil and self.open[like[map]] or false
end
-- (FireRed and LeafGreen's land between the routes: open as soon as its route is, all of it)
local function between(self, map) return self.world.wild ~= nil and self.world.wild(map) ~= nil end

function M:map(map)
  if opened(self, map) then
    if self.world.scene then
      if self.scenes[map] == nil then
        local ok, yes = pcall(self.world.scene, map)
        self.scenes[map] = not ok or yes == true
      end
      if self.scenes[map] then return false, "story" end
    end
    return true
  end
  return false, self.done and "story" or "wait"
end

local function price(look, map, k)
  local cells = look.seen[map]
  return cells and cells[k]
end

-- ...and come down on a cell there?
function M:cell(map, x, y)
  if between(self, map) then return self:map(map) end
  local k = y * WIDE + x
  local cost = price(self, map, k)
  if cost == 0 then return true end
  if self.phase == 0 then return false, "wait" end
  if cost or self.blind then return false, "story" end
  if self.phase < 3 then return false, "wait" end
  -- never to be walked to. Where the arm holds one's steps up there, that is all
  if self.world.held then
    if self:step(map, x, y) then return true end
    return false, "story"
  end
  -- ...and else: where does it lead?
  self.aside = self.aside or {}
  for _, region in ipairs(self.aside) do
    if price(region, map, k) then
      if region.leads then return false, "story" end
      return true
    end
  end
  local region = M.new(self.world)
  region.most = 0
  region.push = pusher(region)
  region.push(map, x, y, false, nil, self.world.levelAt and self.world.levelAt(map, x, y))
  local list, head = region.list[0], 1
  while list[head] do
    local node = list[head]
    head = head + 1
    local at, c = node[1], node[3] * WIDE + node[2]
    local there = price(self, at, c)
    if not opened(self, at) or there and there > 0 then region.leads = true break end
    if there ~= 0 and not look(self, node, region.push) then region.leads = true break end
  end
  region.list, region.looked = {}, {}
  self.aside[#self.aside + 1] = region
  if region.leads then return false, "story" end
  return true
end

-- May somebody on foot, up where nobody ever walks, step there? Not onto what the
-- story hasn't opened, over no spot where a scene waits, and through no door or
-- cave's mouth but to where one can walk already.
function M:step(map, x, y)
  if between(self, map) then return opened(self, map) end
  local cost = price(self, map, y * WIDE + x)
  if cost then return cost == 0 end
  local world, k = self.world, map .. ":" .. x .. "," .. y
  self.steps = self.steps or {}
  if self.steps[k] == nil then
    local ok = not (world.waits and world.waits(map, x, y))
    if ok then
      ok = look(self, { map, x, y, false, nil, world.levelAt and world.levelAt(map, x, y) or nil }, function(to, a, b)
        if to ~= map and not (world.joins and world.joins(map, to)) and price(self, to, b * WIDE + a) ~= 0 then self.shut = true end
      end) and not self.shut
      self.shut = nil
    end
    self.steps[k] = ok
  end
  return self.steps[k]
end

-- Nobody ever walks there, not even once everything is open?
function M:apart(map, x, y) return price(self, map, y * WIDE + x) == nil end
-- 0, 1 or 2 (see above), or nil
function M:cost(map, x, y) return price(self, map, y * WIDE + x) end
-- every cell of a map that can be walked to now
function M:ground(map)
  local cells, c, cost = self.seen[map] or {}, nil, nil
  return function()
    repeat c, cost = next(cells, c) until c == nil or cost == 0
    if c then return c % WIDE, math.floor(c / WIDE) end
  end
end

-- The far sides of a map's roadblocks: { [cell] = true }, or false. What nobody
-- walks on (woods, water one can't swim yet) belongs to whatever is nearest.
local function lines(self, map)
  if self.world.harbour and self.world.harbour(map) then return false end
  local cells, world = self.seen[map] or {}, self.world
  local seen, far, any = {}, {}, false
  for c, cost in pairs(cells) do
    if cost == 1 and not seen[c] then
      local list, head, leads, seam = { c }, 1, false, false
      seen[c] = true
      while list[head] do
        local at = list[head]
        head = head + 1
        local x, y = at % WIDE, math.floor(at / WIDE)
        local edge = false
        for _, d in pairs(DIRS) do
          local n = (y + d[2]) * WIDE + x + d[1]
          if cells[n] == 1 then
            if not seen[n] then seen[n] = true list[#list + 1] = n end
          elseif not world.inside(map, x + d[1], y + d[2]) then edge = true end
        end
        -- on from here to a map that isn't open?
        if not seam and (edge or not leads) then
          look(self, { map, x, y, false }, function(to, _, _, _, _, _, cost)
            if to ~= map and not self.open[to] and (cost or 0) <= 1 then
              leads = true
              if edge then seam = true end
            end
          end)
        end
      end
      if seam or leads and #list >= M.POCKET then
        any = true
        for _, at in ipairs(list) do far[at] = true end
      end
    end
  end
  if not any then return false end
  -- outwards from both, a cell at a time; where they meet it is still open
  local whose, list, head = {}, {}, 1
  for c, cost in pairs(cells) do
    if cost == 0 then whose[c] = 0 list[#list + 1] = c end
  end
  for c in pairs(far) do whose[c] = 1 list[#list + 1] = c end
  while list[head] do
    local at = list[head]
    head = head + 1
    local x, y = at % WIDE, math.floor(at / WIDE)
    for _, d in pairs(DIRS) do
      local n = (y + d[2]) * WIDE + x + d[1]
      if whose[n] == nil and world.inside(map, x + d[1], y + d[2]) then whose[n] = whose[at] list[#list + 1] = n end
    end
  end
  local held = {}
  for c, w in pairs(whose) do if w == 1 then held[c] = true end end
  return held
end

-- Somebody stands there: in nobody's way? They are if all that is behind them, as far
-- as is known, can be got to around them, or is a pocket (by the same rule as above).
-- Known for good once it is so; else asked again a little later.
M.AGAIN = 600
local function aside(self, map, x, y)
  local k = map .. ":" .. (y * WIDE + x)
  local known = self.passed[k]
  if known == true or known and self.asked - known < M.AGAIN then return known == true end
  local list, seen, head, free = { { map, x, y, false } }, { [k] = true }, 1, true
  local function push(to, a, b, swim, _, level, cost)
    if (cost or 0) > 1 or not free then return end
    local n = b * WIDE + a
    if price(self, to, n) == 0 then return end
    if to ~= map then
      -- (over the edge of the map. Not through a door: see M.POCKET)
      local world, at = self.world, list[head]
      for _, d in pairs(DIRS) do
        if not self.open[to] and not world.inside(map, at[2] + d[1], at[3] + d[2]) then free = false end
      end
    elseif not seen[to .. ":" .. n] then
      seen[to .. ":" .. n] = true
      list[#list + 1] = { to, a, b, swim and true or false, nil, level }
      if #list > M.POCKET then free = false end
    end
  end
  while free and list[head] do
    if not look(self, list[head], push) then free = false end
    head = head + 1
  end
  self.passed[k] = free or self.asked
  if free then
    for _, at in ipairs(list) do self.passed[at[1] .. ":" .. (at[3] * WIDE + at[2])] = true end
  end
  return free
end

-- Could there be ground there that isn't known yet?
local function unknown(self, map, x, y)
  local world, k = self.world, map .. ":" .. (y * WIDE + x)
  if not world.ground then return true end
  if self.bare[k] == nil then self.bare[k] = not world.ground(map, x, y) end
  -- (a nook in the woods is a pocket as well)
  return not self.bare[k] and not aside(self, map, x, y)
end

-- Is a flight over that cell past a roadblock? true, false, or "wait"
function M:held(map, x, y)
  if between(self, map) then return false end
  local cost = price(self, map, y * WIDE + x)
  if cost == 0 then return false end
  if self.phase < 2 then
    -- not all is known yet. Nothing to wait for where there is open ground
    -- about and, as far as it goes, nobody in the way
    local cells, ground, more = self.seen[map] or {}, false, false
    for j = y - M.NEAR, y + M.NEAR do
      for i = x - M.NEAR, x + M.NEAR do
        local c = cells[j * WIDE + i]
        if c == 1 and not aside(self, map, i, j) then return "wait" elseif c == 0 then ground = true
        elseif not ground and not more then more = unknown(self, map, i, j) end
      end
    end
    return not ground and more and "wait"
  end
  local held = self.lines[map]
  if held == nil then
    held = lines(self, map)
    self.lines[map] = held
  end
  return held and held[y * WIDE + x] == true
end

-- (a list of blocked cells of a map, made once a flight)
local function perMap(make)
  local known = {}
  return function(map, ...)
    local t = known[map]
    if t == nil then
      t = make(map, ...) or false
      known[map] = t
    end
    return t or nil
  end
end
local function key(x, y) return y * 4096 + x end
-- (of what stands on a cell, and of its ground, the dearer)
local function dearer(a, b) return a > b and a or b end
-- where the player has stood on a map of these games
local function stood(map, at, push) push(map, at[1], at[2], at[3] == true) end

-- ------- Red, Blue and Yellow ---------------------------------------------------------

-- The cells somebody stops you on, or a scene waits on, until something has
-- happened (these games keep that in their map scripts, not in the maps):
-- pass(flags, items) says whether it has.
local THIRSTY = function(f) return f.EVENT_GAVE_GUARDS_DRINK end
local BICYCLE = function(_, i) return (tonumber(i.BICYCLE) or 0) > 0 end
local STOPS = {
  VIRIDIAN_CITY = { { pass = function(f) return f.EVENT_GOT_POKEDEX end, { 19, 9 } } },
  PEWTER_CITY = { { pass = function(f) return f.EVENT_BEAT_BROCK end, { 35, 17 }, { 36, 17 }, { 37, 18 }, { 37, 19 } } },
  CERULEAN_CITY = {
    { pass = function(f) return f.EVENT_BEAT_CERULEAN_RIVAL end, { 20, 6 }, { 21, 6 } },
    { pass = function(f) return f.EVENT_BEAT_CERULEAN_ROCKET_THIEF end, { 30, 7 }, { 30, 9 } },
  },
  ROUTE_24 = { { pass = function(f) return f.EVENT_GOT_NUGGET end, { 10, 15 } } },
  ROUTE_22 = { { pass = function(f)
    if f.EVENT_BEAT_GIOVANNI then return f.EVENT_BEAT_ROUTE22_RIVAL_2ND_BATTLE end
    return not f.EVENT_GOT_POKEDEX or f.EVENT_BEAT_BROCK or f.EVENT_BEAT_ROUTE22_RIVAL_1ST_BATTLE
  end, { 29, 4 }, { 29, 5 } } },
  VERMILION_CITY = { { pass = function(f, i)
    return not f.EVENT_SS_ANNE_LEFT and (tonumber(i.S_S_TICKET) or 0) > 0
  end, { 18, 30 } } },
  ROUTE_5_GATE = { { pass = THIRSTY, { 3, 3 }, { 4, 3 } } },
  ROUTE_6_GATE = { { pass = THIRSTY, { 3, 2 }, { 4, 2 } } },
  ROUTE_7_GATE = { { pass = THIRSTY, { 3, 3 }, { 3, 4 } } },
  ROUTE_8_GATE = { { pass = THIRSTY, { 2, 3 }, { 2, 4 } } },
  ROUTE_16_GATE_1F = { { pass = BICYCLE, { 4, 7 }, { 4, 8 }, { 4, 9 }, { 4, 10 } } },
  ROUTE_18_GATE_1F = { { pass = BICYCLE, { 4, 3 }, { 4, 4 }, { 4, 5 }, { 4, 6 } } },
}

-- o: data, save, can(move), here() -> map, x, y, swim, lastOutdoor
function M.gen1(o)
  local Map = require("src.world.Map")
  local Overworld = require("src.world.OverworldController")
  local Defaults = require("src.world.FieldDefaults")
  local data, save = o.data, o.save
  local field = data.field or {}
  local rewrites = Defaults.field(data, "lastMapRewrites")
  local outsides = Defaults.field(data, "outsideTilesets")
  local items, flags = save.inventory or {}, save.flags or {}
  local can = { swim = o.can("SURF"), cut = o.can("CUT"), push = o.can("STRENGTH") }
  local world = { stood = stood, wild = o.wild }

  local map = perMap(function(id)
    local def = data.maps[id]
    local ts = def and data.tilesets[def.tileset]
    return ts and Map.new(def, ts) or nil
  end)
  -- (the water's tile is a floor indoors: the game keeps a list, too)
  local wet = {}
  for _, name in ipairs(field.waterTilesets or { "OVERWORLD", "FOREST", "DOJO", "GYM", "SHIP", "SHIP_PORT", "CAVERN",
    "FACILITY", "PLATEAU" }) do wet[name] = true end
  local function outside(m) return Map.isOutside(m.def, outsides) end
  function world.inside(id, x, y) local m = map(id) return m ~= nil and m:inBounds(x, y) and true or false end
  -- what it costs to get past who stands there: 1, for a boulder a field move
  local people = perMap(function(id, m)
    local list = {}
    for _, obj in ipairs(m.def.objects or {}) do
      if obj.movement ~= "WALK" and not obj.item and Overworld.objectVisible(save, id, obj) then
        list[key(obj.x, obj.y)] = Map.isPushable(obj) and (can.push and 0 or 2) or 1
      end
    end
    return list
  end)
  local function guarded(id, x, y)
    for _, stop in ipairs(STOPS[id] or {}) do
      if not stop.pass(flags, items) then
        for _, c in ipairs(stop) do if c[1] == x and c[2] == y then return true end end
      end
    end
    local gate = field.badgeGates and field.badgeGates[id]
    if not gate then return false end
    for _, c in ipairs(gate.coords or {}) do
      if c.x == x and c.y == y and not items[gate.badge] then return true end
    end
    for _, g in ipairs(gate.guards or {}) do
      if g.y == y and (not g.maxX or x <= g.maxX) and not flags[g.event] and not items[g.badge] then return true end
    end
    return false
  end
  local function tree(m, x, y)
    local ts, t = m.def.tileset, m:cellTile(x, y)
    return ts == "OVERWORLD" and t == 0x3d or ts == "GYM" and t == 0x50
  end
  local function cliff(m, swim, x, y, tx, ty)
    local pairsOf = field.tilePairs and (swim and field.tilePairs.water or field.tilePairs.land)
    if not pairsOf or not pairsOf[1] then return false end
    local a, b, ts = m:cellTile(x, y), m:cellTile(tx, ty), m.def.tileset
    for _, p in ipairs(pairsOf) do
      if p.tileset == ts and (p.a == a and p.b == b or p.a == b and p.b == a) then return true end
    end
    return false
  end
  -- one cell: may it be come to, and how
  local function enter(m, x, y, swim, last, push)
    if not m:inBounds(x, y) then return end
    local cost = people(m.id, m)[key(x, y)] or 0
    if cost == 0 and guarded(m.id, x, y) then cost = 1 end
    if wet[m.def.tileset] and m:isWaterCell(x, y) then
      push(m.id, x, y, true, last, nil, (swim or can.swim) and cost or 2)
    elseif m:isWalkableCell(x, y) or m:warpAtCell(x, y) then
      push(m.id, x, y, false, last, nil, cost)
    elseif tree(m, x, y) then
      push(m.id, x, y, false, last, nil, can.cut and cost or 2)
    end
  end

  world.held = true
  function world.waits(id, x, y) return guarded(id, x, y) end
  function world.joins(from, to)
    local m = map(from)
    for _, c in pairs(m and m.def.connections or {}) do if c.map == to then return true end end
    return false
  end
  -- every town there is, whoever has been where (lib/achievements)
  function world.towns(push)
    for town, at in pairs(field.flyWarps or {}) do if data.maps[town] then push(town, at.x, at.y, false, town) end end
  end
  function world.start(push)
    local id, x, y, swim, last = o.here()
    -- (nil: up where nobody walks, no place to look from)
    if id then push(id, x, y, swim, last) end
    for town in pairs(save.visited or {}) do
      local at = field.flyWarps and field.flyWarps[town]
      if at then push(town, at.x, at.y, false, town) end
    end
  end

  function world.look(node, push)
    local id, x, y, swim, last = node[1], node[2], node[3], node[4], node[5]
    local m = map(id)
    if not m then return end
    if outside(m) then last = id end
    local w = m:warpAtCell(x, y)
    if w and w.def then
      local to, n = w.def.destMap, w.def.destWarp
      if to == "LAST_MAP" then
        to = last
        local rule = rewrites and rewrites[id]
        if rule and Overworld.rewrittenLastMap then to = Overworld.rewrittenLastMap(rule, x, y) or to end
      end
      local dest = to and data.maps[to]
      local at = dest and dest.warps and dest.warps[n]
      if at then push(to, at.x, at.y, false, last) end
    end
    for dir, d in pairs(DIRS) do
      local tx, ty = x + d[1], y + d[2]
      if m:inBounds(tx, ty) then
        if not cliff(m, swim, x, y, tx, ty) then enter(m, tx, ty, swim, last, push) end
        for _, l in ipairs(field.ledges or {}) do
          if (l.tileset or "OVERWORLD") == m.def.tileset and l.facing == dir and l.standingTile == m:cellTile(x, y)
            and l.ledgeTile == m:cellTile(tx, ty) then
            enter(m, tx + d[1], ty + d[2], false, last, push)
          end
        end
      else
        local compass = dir == "up" and "north" or dir == "down" and "south" or dir == "left" and "west" or "east"
        local c = m:connection(compass)
        local n = c and map(c.map)
        if n then
          local off = (c.offset or 0) * 2
          local nx, ny
          if dir == "up" then nx, ny = x - off, n.heightCells - 1
          elseif dir == "down" then nx, ny = x - off, 0
          elseif dir == "left" then nx, ny = n.widthCells - 1, y - off
          else nx, ny = 0, y - off end
          enter(n, nx, ny, swim, last, push)
        end
      end
    end
  end
  return world
end

-- ------- Gold, Silver and Crystal ---------------------------------------------------------

-- Spots that ask for a thing and not for the story
local BIKE_GATES = { ROUTE_16_GATE = true, ROUTE_17_ROUTE_18_GATE = true }

-- o: w (the World), Map, Permissions, FieldMoves, save, can(move), bicycle, here()
function M.gen2(o)
  local w, Map, P, FM, save = o.w, o.Map, o.Permissions, o.FieldMoves, o.save
  local can = { swim = o.can("SURF"), cut = o.can("CUT"), push = o.can("STRENGTH"),
    whirlpool = o.can("WHIRLPOOL"), waterfall = o.can("WATERFALL"), smash = o.can("ROCK_SMASH") }
  local badges = 0
  for _, name in ipairs(FM.JOHTO_BADGES or {}) do if FM.hasBadge(save, name) then badges = badges + 1 end end
  -- constants/map_object_constants.asm: those who walk about, a rock to smash, a boulder
  local STROLLS = { [2] = true, [4] = true, [5] = true, [0x24] = true }
  local SMASH, PUSH, BIG = 0x18, 0x19, 0x15
  local world = { stood = stood, like = o.like, wild = o.wild }

  local map = perMap(function(id)
    local def = w.maps[id]
    local ts = def and w.tilesets[def.tileset]
    return ts and Map.new(def, ts) or nil
  end)
  function world.inside(id, x, y) local m = map(id) return m ~= nil and m:inBounds(x, y) and true or false end
  world.held = true
  function world.joins(from, to)
    local m = map(from)
    for _, c in pairs(m and m.connections or {}) do if (c.mapId or c.map) == to then return true end end
    return false
  end
  function world.harbour(id) return id == "OLIVINE_PORT" or id == "VERMILION_PORT" end
  local people = perMap(function(id, m)
    local list = {}
    for _, obj in ipairs(m.def.objects or {}) do
      -- (what lies about to be picked up is in nobody's way)
      if not STROLLS[obj.movement] and not obj.itemball and w.events:objectVisible(obj.eventFlag)
        and (not w.objectTimeVisible or w:objectTimeVisible(obj)) then
        local size = obj.movement == BIG and 1 or 0
        for j = 0, size do
          for i = 0, size do
            list[key(obj.x + i, obj.y + j)] = obj.movement == PUSH and (can.push and 0 or 2)
              or obj.movement == SMASH and (can.smash and 0 or 2) or 1
          end
        end
      end
    end
    return list
  end)
  local waiting = perMap(function(id, m)
    local list = {}
    if BIKE_GATES[id] and o.bicycle or id == "VICTORY_ROAD_GATE" and badges >= 8 then return list end
    local scene = w.mapScenes and w.mapScenes[id] or 0
    for _, ev in ipairs(m.def.coordEvents or {}) do
      if (ev.sceneId or 0) == scene and ev.scriptKey then list[key(ev.x, ev.y)] = true end
    end
    return list
  end)
  function world.waits(id, x, y)
    local m = map(id)
    return m ~= nil and waiting(id, m)[key(x, y)] == true
  end
  local function is(name, coll)
    local f = P[name]
    return type(f) == "function" and f(coll) and true or false
  end
  local function enter(m, x, y, swim, back, push)
    if not m:inBounds(x, y) then return end
    local k = key(x, y)
    local cost = dearer(people(m.id, m)[k] or 0, waiting(m.id, m)[k] and 1 or 0)
    local coll = m:cellCollision(x, y)
    if is("isWhirlpool", coll) then
      push(m.id, x, y, true, back, nil, can.whirlpool and cost or 2)
    elseif is("isWaterfall", coll) then
      push(m.id, x, y, true, back, nil, can.waterfall and cost or 2)
    elseif P.isWater(coll) then
      push(m.id, x, y, true, back, nil, (swim or can.swim) and cost or 2)
    elseif P.isWalkable(coll) then
      push(m.id, x, y, false, back, nil, cost)
    elseif is("isCutTree", coll) then
      push(m.id, x, y, false, back, nil, can.cut and cost or 2)
    end
  end

  function world.towns(push)
    local spawns = w.landmarks and w.landmarks.spawns or {}
    for _, row in ipairs(FM.FLYPOINTS or {}) do
      local at = spawns[row.spawn]
      if at and at.map and w.maps[at.map] then push(at.map, at.x, at.y, false) end
    end
  end
  function world.start(push)
    local id, x, y, swim = o.here()
    if id then push(id, x, y, swim) end
    local spawns = w.landmarks and w.landmarks.spawns or {}
    for _, row in ipairs(FM.FLYPOINTS or {}) do
      local at = spawns[row.spawn]
      if at and at.map and FM.hasVisitedSpawn(save, row.spawn) then push(at.map, at.x, at.y, false) end
    end
  end

  function world.look(node, push)
    local id, x, y, swim, back = node[1], node[2], node[3], node[4], node[5]
    local m = map(id)
    if not m then return end
    local coll = m:cellCollision(x, y)
    local at = m:warpAt(x, y)
    if at and P.isWarpCollision(coll) then
      local to, n = at.def.destMap, at.def.destWarp
      if n == 0xff and back then to, n = back[1], back[2] end
      local dest = to and w.maps[to]
      local land = dest and dest.warps and dest.warps[n]
      if land then push(to, land.x, land.y, false, { id, at.index }) end
    end
    local hops = P.ledgeFacings and P.ledgeFacings(coll)
    -- (out of a door or a cave there is one way: down)
    local only = at and P.doorForcedDirection and P.doorForcedDirection(coll)
    for dir, d in pairs(DIRS) do
      local tx, ty = x + d[1], y + d[2]
      if only and dir ~= only then
        -- not that way
      elseif m:inBounds(tx, ty) then
        if m:stepPermitted(x, y, dir) ~= false then enter(m, tx, ty, swim, back, push) end
        if hops and hops[dir] then enter(m, tx + d[1], ty + d[2], false, back, push) end
      else
        -- (a Gold extraction names them by the compass or by the way)
        local compass = dir == "up" and "north" or dir == "down" and "south" or dir == "left" and "west" or "east"
        local c = m:connection(compass) or m:connection(dir)
        local n = c and map(c.mapId or c.map)
        if n then
          local nx, ny = Map.connectionLanding(n.def, c, dir, x, y)
          if nx then enter(n, nx, ny, swim, back, push) end
        end
      end
    end
  end
  return world
end

-- ------- Ruby, Sapphire, Emerald, FireRed and LeafGreen ------------------------------------

-- which way each ledge is jumped (the collisions 0xA0 to 0xA7)
local LEDGES = { "right", "left", "up", "down", "down right", "down left", "up right", "up left" }

-- o: game, maps, Collision, Connections, Map, Flags, Space, store, ctx, FieldMoves, can(move), bicycle, goggles, here()
function M.gen3(o)
  local C, Flags, store, ctx = o.Collision, o.Flags, o.store, o.ctx
  local can = { swim = o.can("SURF"), cut = o.can("CUT"), push = o.can("STRENGTH"), smash = o.can("ROCK_SMASH"),
    waterfall = o.can("WATERFALL") }
  local gfx = o.FieldMoves and o.FieldMoves.GFX_IDS or {}
  local function id(name) local ok, v = pcall(function() return gfx[name] end) return ok and v or nil end
  local TREE, ROCK, BOULDER = id("CUT_TREE"), id("ROCK_SMASH_ROCK"), id("PUSHABLE_BOULDER")
  local world = { stood = stood, wild = o.wild }

  local function defOf(name)
    local def = o.maps[name]
    if def and not def.midLayout and o.Map.ensureMidLayout then pcall(o.Map.ensureMidLayout, o.game, name, def) end
    return def and def.midLayout and def or nil
  end
  world.held = true
  function world.joins(from, to)
    local def = defOf(from)
    for _, c in ipairs(def and o.Connections.each(def) or {}) do if c.map == to then return true end end
    return false
  end
  function world.inside(name, x, y)
    local def = defOf(name)
    return def ~= nil and x >= 0 and y >= 0 and x < def.midLayout.width and y < def.midLayout.height
  end
  local function events(name, def)
    local pack = o.Space and o.Space.bundle and o.Space.bundle.events and o.Space.bundle.events[name]
    return pack and (pack.objects or pack.objectEvents) or def.objects or {},
      def.coordEvents or pack and pack.coordEvents or {}
  end
  -- the level one stands on who comes down there (15 is a bridge, 0 any level)
  function world.levelAt(name, x, y)
    local def = defOf(name)
    local own = def and C.elevationOn(def, x, y) or 0
    return own == 15 and 0 or own
  end
  local people = perMap(function(name, def)
    local list = {}
    for _, obj in ipairs((events(name, def))) do
      local kind = tonumber(obj.graphicsId or obj.graphics)
      local move = kind and (kind == TREE and "cut" or kind == ROCK and "smash" or kind == BOULDER and "push") or nil
      local ok, there = pcall(o.Space.objectVisible, obj)
      -- (what lies about to be picked up is in nobody's way)
      if obj.movement ~= "WALK" and kind ~= o.ball and (not ok or there) then
        list[key(obj.x, obj.y)] = not move and 1 or can[move] and 0 or 2
      end
    end
    return list
  end)
  local waiting = perMap(function(name, def)
    local list, _, spots = {}, events(name, def)
    -- (0x4000 to 0x400F are set anew on every map: no story. Three places use
    -- them to ask for a thing you carry)
    local bikes = name:find("ROUTE16_NORTH_ENTRANCE") or name:find("ROUTE18_EAST_ENTRANCE")
      or name:find("ROUTE110_SEASIDE_CYCLING_ROAD")
    local asks = bikes and not o.bicycle or name:find("_ROUTE111$") and not o.goggles
    for _, ev in ipairs(spots) do
      local var, value = tonumber(ev.var), tonumber(ev.value) or 0
      local waits
      if not (ev.scriptKey and var) then waits = false
      elseif var < 0x4010 then waits = asks and value == 0
      else waits = Flags.getVar(store, ctx, var) == value end
      if waits then list[key(ev.x, ev.y)] = true end
    end
    return list
  end)
  function world.waits(name, x, y)
    local def = defOf(name)
    return def ~= nil and waiting(name, def)[key(x, y)] == true
  end
  -- a scene that begins by itself on the map. Two are none of the story's: the
  -- end of the odd weather, and Route 101's own first moment
  local ids = o.vars or {}
  local idle = { [ids.VAR_SHOULD_END_ABNORMAL_WEATHER or 0] = true, [ids.VAR_ROUTE101_STATE or 0] = true }
  function world.scene(name)
    if name == (o.here()) then return false end
    local pack = o.Space and o.Space.bundle and o.Space.bundle.events and o.Space.bundle.events[name]
    local function value(v)
      v = tonumber(v) or 0
      return v >= 0x4000 and v < 0x8000 and Flags.getVar(store, ctx, v) or v
    end
    for _, row in ipairs(pack and pack.mapScripts and pack.mapScripts.onFrame or {}) do
      -- (0x4000 to 0x400F are empty on every new map)
      if row.script and not idle[row.var] and not (row.var >= 0x4000 and row.var < 0x4010)
        and value(row.var) == value(row.value) then return true end
    end
    return false
  end
  local function warpsOf(def)
    local list = {}
    for i, wp in ipairs(def.warps or {}) do list[key(wp.x, wp.y)] = wp end
    return list
  end
  local warps = perMap(function(_, def) return warpsOf(def) end)

  local function enter(name, def, x, y, swim, level, push)
    local L = def.midLayout
    if x < 0 or y < 0 or x >= L.width or y >= L.height then return end
    local k = key(x, y)
    local cost = dearer(people(name, def)[k] or 0, waiting(name, def)[k] and 1 or 0)
    local coll = L:collAt(x, y)
    local own = C.elevationOn(def, x, y) or 0
    if C.isWaterOn(def, x, y, coll) then
      local beh = C.behaviorOn(def, x, y)
      if beh and C.isWaterfall(beh) and not can.waterfall then cost = 2 end
      -- (onto the water, and off it, on the shore's own level)
      if swim or level == 3 or level == 0 then push(name, x, y, true, nil, 0, (swim or can.swim) and cost or 2) end
      return
    end
    if not C.walkableCollision(coll) and not warps(name, def)[k] then return end
    if swim then
      if own ~= 3 and own ~= 15 then return end
    elseif C.elevationMismatchOn(def, level, x, y) then
      return
    end
    -- (15 is a bridge: it keeps the level you came with)
    push(name, x, y, false, nil, own == 15 and (swim and 1 or level) or own, cost)
  end

  local function towns(push, name, all)
    local prefix = tostring(name):match("^(%u+_)") or ""
    for flag, num in pairs(Flags.active(nil).IDS or {}) do
      local town = type(flag) == "string" and (flag:match("^FLAG_WORLD_MAP_(.+)$") or flag:match("^FLAG_VISITED_(.+)$"))
      if town and (all or Flags.getFlag(store, ctx, num)) then
        local def = defOf(prefix .. town)
        for _, wp in ipairs(def and def.warps or {}) do push(prefix .. town, wp.x, wp.y, false, nil, 0) end
      end
    end
  end

  function world.towns(push) towns(push, (o.here()), true) end
  function world.start(push)
    local name, x, y, swim, level, aside = o.here()
    -- (up where nobody walks: no place to look from)
    if not aside then push(name, x, y, swim, nil, level) end
    towns(push, name)
  end

  function world.look(node, push)
    local name, x, y, swim, level = node[1], node[2], node[3], node[4], node[6]
    local def = defOf(name)
    if not def then return end
    local L = def.midLayout
    local wp = warps(name, def)[key(x, y)]
    if wp then
      local ok, to, wx, wy = pcall(C.resolveWarpDestination, o.game, wp)
      if ok and to then push(to, wx, wy, false, nil, 0) end
    end
    for dir, d in pairs(DIRS) do
      local tx, ty = x + d[1], y + d[2]
      if tx >= 0 and ty >= 0 and tx < L.width and ty < L.height then
        if not C.directionallyImpassableOn(def, x, y, tx, ty, dir) then enter(name, def, tx, ty, swim, level, push) end
        local ledge = L:collAt(tx, ty)
        if ledge >= 0xA0 and ledge < 0xA8 and LEDGES[ledge - 0xA0 + 1]:find(dir, 1, true) and not swim then enter(name, def, tx + d[1], ty + d[2], false, 0, push) end
      else
        local compass = dir == "up" and "north" or dir == "down" and "south" or dir == "left" and "west" or "east"
        for _, c in ipairs(o.Connections.each(def)) do
          if c.dir == compass then
            local n = defOf(c.map)
            local nx, ny
            if n then nx, ny = C.connectionLanding(n, c, dir, x, y) end
            if nx then enter(c.map, n, nx, ny, swim, 0, push) end
          end
        end
      end
    end
  end
  return world
end

return M
