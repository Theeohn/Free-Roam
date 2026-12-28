-- FREE ROAM / depth: FLIGHT, roofs, clifftops and rocks in a 3D field (1.6.0).
--
-- Papermon (Nexhas28/papermon) draws FireRed and LeafGreen's field in 3D (and,
-- 1.6.1, Crystal's: lib/depth_gb, which measures and climbs with what is here) and
-- stands every character on the ground of its cell. That is right for anyone
-- walking, and wrong for a player on a roof (street level, inside the house)
-- or in the air (and the Pokemon carrying them wasn't drawn at all: Papermon
-- takes the player's frame straight off its sheet). Here:
--
--   * the 3D surface is measured. Papermon tells no other mod how tall a
--     building is, so the meshes it has just drawn are drawn once more, from
--     straight above, onto a small canvas that holds height in place of
--     colour. What comes back is the surface as it is really drawn: pitched
--     roofs, steps, clifftops and rocks included, whatever version of
--     Papermon drew it and whatever building it is. Nothing of Papermon's is
--     copied or changed.
--   * on a roof, a clifftop or a rock the player and the follower beside them
--     stand on that surface, and walk up and down its slope.
--   * in the air the ride climbs over what is ahead of it (a building, a
--     tree, a cliff) and settles again behind it, and comes down onto the
--     surface it lands on. The camera follows it up.
--   * the Pokemon you ride (FLIGHT, the surf ride, the ground ride) is drawn
--     under you, by the same drawing as in the flat field (F.drawRide).
--
-- All of it runs only inside Papermon's own drawing of a frame, and only while
-- there is something to lift or to draw. With Papermon switched off (F7) or not
-- installed, nothing here does anything. Any failure leaves Papermon's own
-- picture as it was.

local V = ...

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

local D = {}
D.PIPELINE = "papermon:hd"
D.CLEAR = 0.75            -- cells of air kept over a roof or a treetop
D.AHEAD = 3.5             -- cells looked at ahead of the flight
D.SIDE = 0.75             -- ...and to either side of it
D.UP, D.DOWN = 0.26, 0.10 -- cells a 60th of a second the cruise climbs / settles at most
D.STEP = 0.12             -- ...and a walk over a roof's edge or step
D.SPAN = 32               -- cells the measurement covers, square
D.FINE = 4                -- samples to a cell
D.MOVED = 5               -- cells from its middle before it is made again
D.EVERY = 150             -- ...or this many drawn frames (sooner on a map just come to: its models are still arriving)
D.SOON = 8
D.BOX_W, D.BOX_H, D.FOOT = 176, 160, 8   -- the ride's picture, px, and the rows under its feet
D.PITCH = 0.879           -- cells north the view moves per cell of height (its tilt, 48.68 degrees)
D.NEARER = 1.137          -- cells of ground as near to the lens as a cell of height is
D.NONE = -30              -- no surface measured there
D.QUAD_PX = 0.0947        -- cells to a sprite pixel's height, until read off a real sprite

local S = {
  inside = false, packed = false, patched = false, capturing = false, armed = false,
  y = nil,         -- the height the player's feet are drawn at (cells), nil: untouched
  rel = nil,       -- ...with nothing measured yet: this far above the ground they're over
  cruise = nil, land = nil, view = 0, followerY = nil,
  look = 2,        -- (D.LOOKS) times to measure on foot yet
  ahead = 0, landAhead = 0, slide = 0,   -- cells south of their own (a rock's top is a little north)
  probe = nil, dx = 0, dz = 0, frames = 0, at = nil, liveAt = -1,
}
D.state = S

local Player, Effects, Sprites, Pipelines

local function flight() return V.flight end
local function clock()
  return love and love.timer and love.timer.getTime() or 0
end

local function mapKey()
  local A = V.flightArm
  local ok, k = pcall(function() return A and A.mapKey() end)
  return ok and k or nil
end

-- ------- the measured surface ------------------------------------------------

local MEASURE = [[
varying highp float height;
#ifdef VERTEX
attribute vec4 Surface;
attribute vec4 Placement;
attribute vec3 Dimensions;
extern bool placed;
extern bool leaves;
extern highp vec2 origin;
extern highp float fine;
vec4 position(mat4 tp, vec4 vertex) {
    highp vec3 p = vertex.xyz;
    if (placed) p = p * Dimensions + Placement.xyz;
    height = p.y;
    float k = Surface.w;
    // characters, their shadows and effects, falling water: nothing to stand on
    bool skip = k == 4. || k == 26. || k == 7. || k == 30. || k == 8. || k == 9. || k == 13. || k == 17.
        || k == 18. || k == 23. || k == 24. || (k >= 31. && k <= 33.) || k >= 38.;
    // grass, leaves and flowers: flown over, never stood on
    if (!leaves && (k == 1. || k == 3. || k == 11. || k == 12.)) skip = true;
    if (skip) return vec4(2., 2., 2., 1.);
    vec4 at = tp * vec4((p.xz - origin) * fine, 0., 1.);
    at.z = (.5 - p.y / 128.) * at.w;
    return at;
}
#endif
#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    highp float q = clamp((height + 32.) / 96., 0., .9999) * 255.;
    return vec4(floor(q) / 255., fract(q), 0., 1.);
}
#endif
]]
D.MEASURE = MEASURE

local shader, canvas = nil, nil

local function read(data, i, j, n)
  if i < 0 or j < 0 or i >= n or j >= n then return D.NONE end
  local r, g = data:getPixel(i, j)
  return (floor(r * 255 + 0.5) + g) / 255 * 96 - 32
end

-- the height drawn at (x, z), in cells of the player's own map; `leaves` with
-- the trees. nil where nothing is known.
function D.heightAt(x, z, leaves)
  local p = S.probe
  if not p then return nil end
  local i, j = floor((x - p.x) * D.FINE), floor((z - p.z) * D.FINE)
  local h = read(leaves and p.all or p.solid, i, j, p.n)
  if h <= D.NONE then return nil end
  return h
end

-- between the samples, so a walk up a slope has no steps in it
function D.smoothAt(x, z)
  local f = D.FINE
  local gx, gz = x * f - 0.5, z * f - 0.5
  local i, j = floor(gx), floor(gz)
  local u, v = gx - i, gz - j
  local function at(a, b) return D.heightAt((a + 0.5) / f, (b + 0.5) / f) end
  local a, b, c, d = at(i, j), at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)
  if not (a and b and c and d) then return D.heightAt(x, z) end
  -- (across an edge there is no slope to blend)
  if max(a, b, c, d) - min(a, b, c, d) > 1 then return D.heightAt(x, z) end
  return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v
end

-- Where feet at (x, z) rest: the surface under them. On a perch (`kind`), never
-- the street past the front of a roof the feet hang a little over: the roof's
-- own height is found a step back. A small round rock carries you on its top:
-- the second value is how far back (cells, never more than half) that top is.
function D.standAt(x, z, kind)
  local here = D.smoothAt(x, z)
  if not kind then return here, 0 end
  local cx, cz = floor(x), floor(z)
  local list = {}
  for b = 0, D.FINE - 1 do
    for a = 0, D.FINE - 1 do
      local h = D.heightAt(cx + (a + 0.5) / D.FINE, cz + (b + 0.5) / D.FINE)
      if h then list[#list + 1] = h end
    end
  end
  if #list == 0 then return here, 0 end
  table.sort(list)
  if kind == "rock" then
    local best, back = here or list[1], 0
    for b = 0, D.FINE do
      local dz = b * 0.5 / D.FINE
      local h = D.smoothAt(x, z - dz)
      if h and h > best + 0.02 then best, back = h, dz end
    end
    return best, back
  end
  -- (most of the cell, not its highest speck: a chimney or a sign)
  local most = list[ceil(#list * 0.75)]
  for b = 0, 2 do
    local h = D.smoothAt(x, z - b * 0.25)
    if h and h >= most - 1 and h <= most + 1 then return h, 0 end
  end
  return most, 0
end

-- What can be landed on, in the 3D field, is what stands there. A building's
-- roof covers every cell the building does (the flat map draws its lower rows
-- as wall), so each of those cells is roof: found from the cells the flat rule
-- calls roof, on through the solid cells joined to them that are as high off
-- the ground, a step at a time. A flat roof cell with open ground there in 3D
-- is no roof. A building the 3D field leaves flat keeps the flat rule.
D.OFF_GROUND = 0.9        -- cells: lower than this is a fence, a sign, a flower bed
D.CLIMB = 1.05            -- ...and a step up or down on one is no higher (a parapet)
D.HOUSE = 14              -- cells: no building is wider or deeper
D.JOIN = 0.8              -- ...and joined roof cells differ by less than this
-- (1.6.1, Crystal: D.FEET) of the cell's nearer half alone, where feet stand:
-- a building's back wall there comes down through the middle of a cell
D.FEET, D.MOST = 0, 0.6
D.TALL = 1.3              -- cells: two cells side by side this high, drawn as a building, are one
D.TREE = 3.4              -- ...and nothing that isn't built stands higher than this
local function cellTop(cx, cz)
  local list = {}
  for b = D.FEET, D.FINE - 1 do
    for a = 0, D.FINE - 1 do
      local h = D.heightAt(cx + (a + 0.5) / D.FINE, cz + (b + 0.5) / D.FINE)
      if h then list[#list + 1] = h end
    end
  end
  if #list == 0 then return nil end
  table.sort(list)
  return list[ceil(#list * D.MOST)]
end
D.cellTop = cellTop

local function key(cx, cz) return cz * 4096 + cx end
-- the roofs in reach of the last measurement: cell -> its height, and the flat
-- roof cells of buildings that do stand up in 3D (so the flat rule is off there)
local function roofsOf(p)
  if p.roofs then return p.roofs, p.raised end
  local A = V.flightArm
  local roofs, raised = {}, {}
  p.roofs, p.raised = roofs, raised
  if not (A and A.flatPerch and A.solidCell) then return roofs, raised end
  local seeds, tops, solid, house = {}, {}, {}, {}
  local base = {}
  for cz = p.z, p.z + D.SPAN - 1 do
    for cx = p.x, p.x + D.SPAN - 1 do
      local k = key(cx, cz)
      local okI, inside = pcall(A.inBounds, cx, cz)
      if okI and inside then
        tops[k] = cellTop(cx, cz)
        local okS, yes = pcall(A.solidCell, cx, cz)
        solid[k] = okS and yes == true
        -- (1.6.1) what can be part of a building, where an arm tells it from
        -- the rest that stands there (a tree as tall as the roof beside it)
        house[k] = solid[k]
        if A.buildingCell then
          local okH, part = false, false
          if solid[k] then okH, part = pcall(A.buildingCell, cx, cz) end
          -- (a tower's foot can stand over cells the game would let you walk)
          house[k] = okH and part == true or (tops[k] or 0) >= D.TREE
        end
        local okF, kind = pcall(A.flatPerch, cx, cz)
        if okF and kind == "roof" then seeds[#seeds + 1] = { cx, cz } end
        if not solid[k] and tops[k] then base[#base + 1] = tops[k] end
      end
    end
  end
  table.sort(base)
  local low = base[ceil(#base * 0.25)] or 0
  -- the ground right beside a building, where there is some: a terrace's houses
  -- stand on the terrace
  local function groundBy(cx, cz)
    local best = nil
    for n = 1, 12 do
      local k = key(cx, cz + n)
      if tops[k] and not solid[k] then best = tops[k] break end
    end
    return best or low
  end
  -- a flood from one lot of cells, over the solid cells beside them that stand
  -- as high; `kept` takes what it reaches
  local function flood(queue, kept)
    local head = 1
    while queue[head] do
      local c = queue[head]
      head = head + 1
      local h = kept[key(c[1], c[2])]
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local x, z = c[1] + d[1], c[2] + d[2]
        local k = key(x, z)
        local t = tops[k]
        if house[k] and t and not kept[k] and not roofs[k] and t >= c[3] + D.OFF_GROUND and abs(t - h) <= D.JOIN then
          kept[k] = t
          queue[#queue + 1] = { x, z, c[3] }
        end
      end
    end
    return queue
  end
  local queue = {}
  for _, c in ipairs(seeds) do
    -- up its own column's building: the first row down that stands up
    local cx, cz = c[1], c[2]
    local ground = groundBy(cx, cz)
    for n = 0, 12 do
      local k = key(cx, cz + n)
      if not house[k] then break end
      if tops[k] and tops[k] >= ground + D.OFF_GROUND then
        if not roofs[k] then
          roofs[k] = tops[k]
          queue[#queue + 1] = { cx, cz + n, ground }
        end
        raised[key(cx, cz)] = true
        break
      end
    end
  end
  flood(queue, roofs)
  -- A building the flat rule has no roof for (Pokemon Tower's face, the burned
  -- Mansion's) may well have one here: what stands over a door, a storey at a
  -- time. Too big to be a building, it is a mountain with a cave in it.
  if A.doorCell then
    for cz = p.z, p.z + D.SPAN - 1 do
      for cx = p.x, p.x + D.SPAN - 1 do
        local okD, door = false, false
        if tops[key(cx, cz)] and not roofs[key(cx, cz)] then okD, door = pcall(A.doorCell, cx, cz) end
        if okD and door then
          local ground = groundBy(cx, cz)
          local kept, q = {}, {}
          for n = 0, 14 do
            local k = key(cx, cz - n)
            if n > 0 and not house[k] or roofs[k] then break end
            if tops[k] and tops[k] >= ground + D.OFF_GROUND and not kept[k] then
              kept[k] = tops[k]
              q[#q + 1] = { cx, cz - n, ground }
            end
          end
          if #q > 0 then
            flood(q, kept)
            local x0, x1, z0, z1 = cx, cx, cz, cz
            for _, c in ipairs(q) do
              x0, x1, z0, z1 = min(x0, c[1]), max(x1, c[1]), min(z0, c[2]), max(z1, c[2])
            end
            if x1 - x0 < D.HOUSE and z1 - z0 < D.HOUSE and x0 > p.x and x1 < p.x + D.SPAN - 1 then
              for k, h in pairs(kept) do roofs[k] = h end
            end
          end
        end
      end
    end
  end
  -- (1.6.1) An arm that tells a building's cells from the rest needs neither a
  -- flat roof nor a door to start from (a tower's lower wing, a house cut by
  -- the map's edge). And there a flat roof cell with nothing standing on it is
  -- the street behind the house, whatever its column holds.
  if A.buildingCell then
    local function tall(cx, cz, ground)
      local k = key(cx, cz)
      return house[k] and tops[k] and tops[k] >= ground + D.TALL
    end
    for cz = p.z, p.z + D.SPAN - 1 do
      for cx = p.x, p.x + D.SPAN - 1 do
        local k = key(cx, cz)
        if house[k] and tops[k] and not roofs[k] then
          local ground = groundBy(cx, cz)
          if tall(cx, cz, ground) and (tall(cx - 1, cz, ground) and abs(tops[key(cx - 1, cz)] - tops[k]) <= D.JOIN
              or tall(cx + 1, cz, ground) and abs(tops[key(cx + 1, cz)] - tops[k]) <= D.JOIN) then
            roofs[k] = tops[k]
            flood({ { cx, cz, ground } }, roofs)
          end
        end
      end
    end
    for _, c in ipairs(seeds) do
      local k = key(c[1], c[2])
      if tops[k] and tops[k] < groundBy(c[1], c[2]) + D.OFF_GROUND then raised[k] = true end
    end
  end
  return roofs, raised
end

-- is Papermon's 3D field the one on screen? (its level, F7: not only this
-- very frame, so a menu or a battle over the field changes nothing)
function D.on()
  if not (Pipelines and type(Pipelines.level) == "function") then return false end
  local ok, level = pcall(Pipelines.level, D.PIPELINE)
  return ok and (tonumber(level) or 0) > 0 and S.drawn == true
end

-- what (cx, cz) is to land on, given what the flat rule says of it
function D.kindAt(cx, cz, flat)
  if flat == "rock" or flat == "top" or not D.on() then return flat end
  local p = S.probe
  if not p or p.key ~= mapKey() or cx < p.x or cz < p.z or cx >= p.x + D.SPAN or cz >= p.z + D.SPAN then
    -- (not measured yet: where you already stand still holds you)
    local P = flight().state.perch
    if P and P.kind == "roof" and floor(Player.px / 16 + 0.5) == cx and floor(Player.py / 16 + 0.5) == cz then
      return "roof"
    end
    return flat
  end
  local roofs, raised = roofsOf(p)
  local k = key(cx, cz)
  if roofs[k] then return "roof" end
  if flat == "roof" and raised[k] then return nil end
  return flat
end

-- (1.6.1) a cell you could walk on, with a building's roof over it here
function D.covered(cx, cz)
  local p = S.probe
  if not (D.on() and p and p.key == mapKey()) or cx < p.x or cz < p.z or cx >= p.x + D.SPAN or cz >= p.z + D.SPAN then
    return false
  end
  return roofsOf(p)[key(cx, cz)] ~= nil
end

-- ------- ground drawn higher than people are stood on it (1.6.3) -------------------
--
-- A clifftop can be open ground to the game although no path leads up there.
-- Papermon raises the rock, and stands whoever is there at the height of the
-- paths below: landed on such a top, you sank into it to your cap. No list of
-- places, tiles or games tells them here: ground is "raised" where the surface
-- measured is higher than where the field stands a person (D.base). It is held
-- like a roof then (lib/flight: a "top"), at the height it is drawn at.
D.HIGH = 0.5              -- cells: raised by this much or more (a kerb, a ledge are 0.3 at most; clifftops 0.6 up)
D.EDGE = 0.45             -- ...and ground this much higher or lower is another level
D.LOOKS = 2               -- times it is measured on foot, on coming into the 3D field

local function inProbe(cx, cz)
  local p = S.probe
  return p ~= nil and p.key == mapKey() and cx >= p.x and cz >= p.z and cx < p.x + D.SPAN and cz < p.z + D.SPAN
end

-- how high (cx, cz) is drawn, or nil where it isn't measured
function D.topAt(cx, cz)
  if not (D.on() and inProbe(cx, cz)) then return nil end
  local p = S.probe
  p.tops = p.tops or {}
  local k = key(cx, cz)
  local h = p.tops[k]
  if h == nil then
    h = cellTop(cx, cz) or false
    p.tops[k] = h
  end
  return h or nil
end

-- How high the field stands a person on (cx, cz). Crystal's: always the street
-- (S.street). FireRed's says it of the player's own cell, drawing them (D.patch);
-- a cell they have not been over yet goes by the last one.
function D.base(cx, cz)
  if S.street then return 0 end
  local known = S.bases and S.basesKey == mapKey() and S.bases[key(cx, cz)]
  return known or S.support or 0
end

local function open(cx, cz)
  local A = V.flightArm
  local okB, inside = pcall(A.inBounds, cx, cz)
  if not (okB and inside) then return false end
  local okL, yes = pcall(A.landable, cx, cz)
  return okL and yes == true
end

-- A top, or only something over a path: an arch, an awning, a sign, tall
-- grass? A top ends at rock, or at a rim the game has walled; from under the
-- others you walk straight out onto the lower ground beside them. Decided for
-- the whole of it at once.
local WAYS = { { 1, 0, "right" }, { -1, 0, "left" }, { 0, 1, "down" }, { 0, -1, "up" } }
local function across(cx, cz, dir)
  local A = V.flightArm
  if not A.stepOpen then return true end
  local ok, yes = pcall(A.stepOpen, cx, cz, dir)
  return not ok or yes ~= false
end
D.ISLAND = 400            -- cells looked over before it is a top whatever is round it
local function island(cx, cz)
  local p = S.probe
  p.isles = p.isles or {}
  local k0 = key(cx, cz)
  if p.isles[k0] ~= nil then return p.isles[k0] end
  local cells, queue, head, low = { [k0] = true }, { { cx, cz } }, 1, 0
  while queue[head] and head <= D.ISLAND do
    local c = queue[head]
    head = head + 1
    local h = D.topAt(c[1], c[2])
    for _, d in ipairs(WAYS) do
      local x, z = c[1] + d[1], c[2] + d[2]
      local k = key(x, z)
      local t = not cells[k] and D.topAt(x, z)
      if t and open(x, z) then
        if abs(t - h) <= D.EDGE then
          cells[k] = true
          queue[#queue + 1] = { x, z }
        elseif t < h and across(c[1], c[2], d[3]) then low = low + 1 end
      end
    end
  end
  local top = low <= #queue * D.SHORE
  p.alone = p.alone or {}
  for k in pairs(cells) do p.isles[k], p.alone[k] = top, top and low == 0 end
  p.isleInfo = { n = #queue, low = low }
  return top
end
D.SHORE = 0.5             -- open cells right below it, to each of its own, for it still to be a top

-- is the ground at (cx, cz) a top people sink into? (Asked only of cells the
-- game lets you stand on, or any with WALL WALK.)
function D.raised(cx, cz)
  if not D.on() then return false end
  local h = D.topAt(cx, cz)
  if not h then
    -- (not measured yet: where you already stand on one still holds you)
    local P = flight().state.perch
    return P ~= nil and P.raised == true and P.kind == "top"
      and floor(Player.px / 16 + 0.5) == cx and floor(Player.py / 16 + 0.5) == cz
  end
  return h - D.base(cx, cz) >= D.HIGH and island(cx, cz)
end

-- The lane behind a house can lie under the back of its roof: seen from the air
-- it is roof, as high as the rest of it, and set down there you stood hidden
-- underneath. From above such a cell is part of that roof (lib/flight asks in
-- the air and on a roof only: whoever walks the lane goes on walking it).
function D.eave(cx, cz)
  if not D.on() then return false end
  if not inProbe(cx, cz) then
    local P = flight().state.perch
    return P ~= nil and P.kind == "roof"
      and floor(Player.px / 16 + 0.5) == cx and floor(Player.py / 16 + 0.5) == cz
  end
  local p = S.probe
  if not p.eaves then
    p.eaves = {}
    local queue, head = {}, 1
    for k, h in pairs((roofsOf(p))) do queue[#queue + 1] = { k % 4096, floor(k / 4096), h } end
    while queue[head] do
      local c = queue[head]
      head = head + 1
      for _, d in ipairs(WAYS) do
        local x, z = c[1] + d[1], c[2] + d[2]
        local k = key(x, z)
        local t = not p.eaves[k] and not p.roofs[k] and D.topAt(x, z)
        if t and abs(t - c[3]) <= D.JOIN and t - D.base(x, z) >= D.OFF_GROUND and open(x, z) and not island(x, z) then
          p.eaves[k] = t
          queue[#queue + 1] = { x, z, t }
        end
      end
    end
  end
  return p.eaves[key(cx, cz)] ~= nil
end

-- from (fx, fz) to (tx, tz): the same level? nil where the field is flat, or
-- not measured there
function D.sameLevel(fx, fz, tx, tz)
  local a, b = D.topAt(fx, fz), D.topAt(tx, tz)
  if not (a and b) then return nil end
  return abs(a - b) <= D.EDGE
end

-- Come into the 3D field on foot (a save made up there, Papermon switched on):
-- the ground is measured a time or two, and never again while you walk.
function D.lookAgain() S.look, S.waited = D.LOOKS, 0 end
function D.looking() return (S.look or 0) > 0 end
local function looked()
  -- (its map not all there yet: a little longer)
  if not inProbe(floor(Player.px / 16 + 0.5), floor(Player.py / 16 + 0.5)) then
    S.waited = (S.waited or 0) + 1
    if S.waited < 60 then return end
  end
  S.look = S.look - 1
  S.looked = true
end
D.looked = looked
-- (lib/flight, every frame on foot) true once, where the player stands on a top
function D.stoodOnTop(cx, cz)
  -- (switched off, F7: on again, it looks what you stand on)
  if S.look < D.LOOKS and Pipelines and type(Pipelines.level) == "function" then
    local ok, level = pcall(Pipelines.level, D.PIPELINE)
    if ok and (tonumber(level) or 0) == 0 then S.look, S.looked = D.LOOKS, false end
  end
  if not S.looked then return false end
  S.looked = false
  -- (only where no path leads down off it at all: the lane behind a house is
  -- under its eaves here, and whoever walked in there stays in the lane)
  return S.probe ~= nil and D.raised(cx, cz) and S.probe.alone ~= nil and S.probe.alone[key(cx, cz)] == true
end

-- on foot up there: a step onto the next roof is a step, not a climb
function D.stepAllowed(fx, fz, tx, tz)
  local p = S.probe
  if not (D.on() and p and p.roofs) then return true end
  local a, b = p.roofs[key(fx, fz)] or p.eaves and p.eaves[key(fx, fz)], p.roofs[key(tx, tz)] or p.eaves and p.eaves[key(tx, tz)]
  return not (a and b) or abs(a - b) <= D.CLIMB
end

-- The view was changed under a player on a roof (F7), and their cell is no
-- roof in the other one: the nearest cell of the same building that is.
function D.resettle(cx, cz)
  local F = flight()
  local now = D.on()
  if S.stoodIn == nil or S.stoodIn == now then return nil end
  -- (1.6.1: up or down through the building itself first, so a house close by
  -- isn't taken for it)
  local A = V.flightArm
  if A and A.solidCell then
    for _, way in ipairs({ now and 1 or -1, now and -1 or 1 }) do
      for r = 1, 12 do
        local z = cz + r * way
        if F.perchKind(cx, z) == "roof" then return cx, z end
        local okS, solid = pcall(A.solidCell, cx, z)
        if not (okS and solid) then break end
      end
    end
  end
  for r = 1, 12 do
    for _, z in ipairs({ cz - r, cz + r }) do
      if F.perchKind(cx, z) == "roof" then return cx, z end
    end
  end
  return nil
end

local HEADING = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 },
  upleft = { -0.7, -0.7 }, upright = { 0.7, -0.7 }, downleft = { -0.7, 0.7 }, downright = { 0.7, 0.7 } }

-- the highest thing at (x, z) or ahead of it, trees included
function D.highest(x, z, facing)
  local d = HEADING[facing] or HEADING.down
  local top = nil
  local function look(a, b)
    local h = D.heightAt(a, b, true)
    if h and (top == nil or h > top) then top = h end
  end
  for n = -1, D.AHEAD * 2 do
    for m = -2, 2 do
      local along, side = n * 0.5, m * 0.5 * D.SIDE
      look(x + d[1] * along - d[2] * side, z + d[2] * along + d[1] * side)
    end
  end
  -- (a turn takes no warning: what is right beside you counts as well)
  for b = -1, 1 do for a = -1, 1 do look(x + a * 0.75, z + b * 0.75) end end
  return top
end

-- the ground you'd be flying over here: the open cells round (x, z), never a
-- roof (over a roof as wide as Silph Co.'s there is nothing but roof near).
-- nil where there is none in reach.
function D.groundRound(x, z)
  local A = V.flightArm
  local cx, cz = floor(x), floor(z)
  for r = 1, 8 do
    local sum, n = 0, 0
    for b = -r, r do
      for a = -r, r do
        if max(abs(a), abs(b)) == r or r == 1 then
          local okS, solid = pcall(A.solidCell or A.landable, cx + a, cz + b)
          if okS and not (A.solidCell and solid) then
            local h = D.heightAt(cx + a + 0.5, cz + b + 0.5)
            if h then sum, n = sum + h, n + 1 end
          end
        end
      end
    end
    if n >= 3 then return sum / n end
  end
  return nil
end

-- ------- measuring it ----------------------------------------------------------

local meshes, placed, seen = {}, {}, {}

local function supported(G)
  if D._instancing == nil then
    local ok, s = pcall(G.getSupported)
    D._instancing = type(G.drawInstanced) == "function" and not (ok and type(s) == "table" and s.instancing == false)
  end
  return D._instancing
end

-- `list` (1.6.1): the meshes to measure, each { mesh, x, z } where a map drawn
-- beside the player's own lies; without it, the ones this frame drew
function D.measure(cx, cz, list)
  local G = love.graphics
  local n = D.SPAN * D.FINE
  shader = shader or G.newShader(MEASURE)
  canvas = canvas or G.newCanvas(n, n, { dpiscale = 1 })
  local x0, z0 = floor(cx) - D.SPAN / 2, floor(cz) - D.SPAN / 2
  local given = list ~= nil
  list = list or meshes
  if not given and not supported(G) then
    -- (old graphics drivers: Papermon places each model by hand, with nothing
    -- here to say where; the field's own mesh is the largest one)
    local big, count = nil, -1
    for _, m in ipairs(meshes) do
      local c = m:getVertexCount()
      if c > count then big, count = m, c end
    end
    list = { big }
  end
  local out = {}
  G.push("all")
  local ok, err = pcall(function()
    for pass = 1, 2 do
      G.setCanvas({ canvas, depth = true })
      G.origin()
      G.setScissor()
      G.setColorMask(true, true, true, true)
      G.setColor(1, 1, 1, 1)
      G.clear(0, 0, 0, 1, 0, 1)
      G.setDepthMode("less", true)
      G.setMeshCullMode("none")
      G.setBlendMode("replace", "premultiplied")
      G.setShader(shader)
      shader:send("leaves", pass == 2)
      shader:send("origin", { x0 + S.dx, z0 + S.dz })
      shader:send("fine", D.FINE)
      shader:send("placed", false)
      for _, m in ipairs(list) do
        if given then
          shader:send("origin", { x0 + S.dx - m[2], z0 + S.dz - m[3] })
          m = m[1]
        end
        local a, b = m:getDrawRange()
        m:setDrawRange()
        G.draw(m)
        if a then m:setDrawRange(a, b) end
      end
      if not given and #placed > 0 and supported(G) then
        shader:send("placed", true)
        for _, p in ipairs(placed) do G.drawInstanced(p[1], p[2]) end
      end
      G.setCanvas()
      out[pass] = canvas:newImageData()
    end
  end)
  G.pop()
  if not ok then error(err, 0) end
  local ids = seen
  if given then
    ids = {}
    for _, m in ipairs(list) do ids[m[1]] = true end
  end
  S.probe = { x = x0, z = z0, n = n, solid = out[1], all = out[2], cx = cx, cz = cz, dx = S.dx, dz = S.dz,
    key = mapKey(), ids = ids, at = S.frames }
  return S.probe
end

-- is the last measurement still of what's drawn, where the player is?
local function stale(x, z, list)
  local p = S.probe
  if not p then return true end
  if list then
    -- (1.6.1: each map one mesh or two, whole from the first frame: made
    -- again only when one of them is a new one)
    if abs(x - p.cx) > D.MOVED or abs(z - p.cz) > D.MOVED then return true end
    for _, m in ipairs(list) do if not p.ids[m[1]] then return true end end
    return false
  end
  local since = p.at - (S.mapAt or 0)
  local every = max(D.SOON, min(D.EVERY, floor(since / 2)))
  if p.dx ~= S.dx or p.dz ~= S.dz or S.frames - p.at >= every then return true end
  if abs(x - p.cx) > D.MOVED or abs(z - p.cz) > D.MOVED then return true end
  -- (its models come and go with the view; the field's own mesh doesn't)
  for _, m in ipairs(meshes) do if not p.ids[m] then return true end end
  return false
end

D.stale = stale

-- ------- the height the player is at --------------------------------------------

local function ease(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end
local function toward(a, b, up, down)
  return a + max(-down, min(up, b - a))
end

-- once a drawn frame, before Papermon draws it
function D.update()
  local F = flight()
  local FS = F.state
  local now = clock()
  local k = S.at and max(0.25, min(4, (now - S.at) * 60)) or 1
  S.at = now
  S.frames = S.frames + 1
  -- (over a map's edge the engine counts cells from somewhere else: what was
  -- measured no longer fits, and is made again at the end of this frame)
  local here = mapKey()
  if S.mapNow ~= here then S.mapNow, S.mapAt = here, S.frames end
  if S.probe and S.probe.key ~= here then S.probe = nil end
  local x, z = Player.px / 16 + 0.5, Player.py / 16 + 0.78
  local cruise = F.CRUISE * (S.quadPx or D.QUAD_PX)
  if FS.phase ~= "idle" then
    local t = FS.phase == "air" and 1 or ease(FS.t)
    local tg = FS.phase == "descend" and FS.target or nil
    local dip = F.dipDepth and F.dipDepth() * (S.quadPx or D.QUAD_PX) or 0
    if S.probe then
      local ground = D.groundRound(x, z) or S.ground or 0
      -- (street to terrace: eased, not a jump)
      S.ground = S.ground and toward(S.ground, ground, 0.1 * k, 0.1 * k) or ground
      ground = S.ground
      local top = D.highest(x, z, FS.facing) or ground
      local want = max(ground + cruise, top + D.CLEAR)
      local kind
      if tg then kind = tg.perch else kind = F.perchKind(floor(x), floor(Player.py / 16 + 0.5)) end
      local h, back = D.standAt(x, z, kind)
      S.land = h or S.land
      S.landAhead = -back
      if not S.cruise then S.cruise = want end
      local gap = want - S.cruise
      S.cruise = S.cruise + max(-D.DOWN * k, min(D.UP * k, gap * min(1, 0.14 * k)))
    end
    if S.land and S.cruise then
      S.y, S.rel = S.land + (S.cruise - S.land) * t - dip, nil
      S.ahead = (S.landAhead or 0) * (1 - t)
    else
      S.y, S.rel = nil, cruise * t - dip
    end
  elseif FS.perch then
    S.cruise = nil
    S.stoodIn = true
    if S.probe then
      local h, back = D.standAt(x, z, FS.perch.kind)
      if h then
        S.y = S.y and toward(S.y, h, D.STEP * k, D.STEP * k) or h
        S.land, S.ahead = h, -back
      end
    end
    -- (nothing measured yet: as it was)
    S.rel = nil
  else
    S.y, S.rel, S.cruise, S.land, S.followerY, S.ground = nil, nil, nil, nil, nil, nil
    S.ahead, S.landAhead = 0, 0
  end
  -- the camera goes up with them, and back down after
  local want = S.y or S.rel or 0
  if not F.aloft() then want = 0 end
  S.view = S.view + (want - S.view) * min(1, 0.16 * k)
  if abs(S.view) < 0.004 and want == 0 then S.view = 0 end
  local slide = F.aloft() and S.ahead or 0
  S.slide = S.slide + (slide - S.slide) * min(1, 0.35 * k)
  if abs(S.slide) < 0.004 and slide == 0 then S.slide = 0 end
end

-- FLIGHT's climb and touchdown take longer where they are longer (lib/flight)
function D.climbScale()
  if clock() - S.liveAt > 0.25 or not (S.cruise and S.land) then return 1 end
  local F = flight()
  local usual = F.CRUISE * (S.quadPx or D.QUAD_PX)
  return max(1, min(2.5, (S.cruise - S.land) / usual))
end

-- ------- the sprites, stood where they belong -------------------------------------
--
-- Papermon hands its characters to the graphics card as one mesh of upright
-- quads, four vertices each: the player's first. A quad says how high the
-- ground it was stood on is (its surface's first number), so it is moved by
-- the difference, once a frame, before it is first drawn.

local POSITION, SURFACE, SAMPLE = 1, 3, 5

local function quadAt(m, i)
  local x1, y1, z1, _, _, support, _, _, kind = m:getVertex(i)
  local x3, y3 = m:getVertex(i + 2)
  if not (x3 and kind) then return nil end
  return { i = i, x = (x1 + x3) / 2, z = z1, top = y1, bottom = y3, support = support, kind = kind }
end

local function raise(m, q, height, ahead)
  local by = height - q.support
  for v = q.i, q.i + 3 do
    local x, y, z = m:getVertexAttribute(v, POSITION)
    m:setVertexAttribute(v, POSITION, x, y + by, z + (ahead or 0))
    local _, b, c, d = m:getVertexAttribute(v, SURFACE)
    m:setVertexAttribute(v, SURFACE, height, b, c, d)
    local p, r, s, t = m:getVertexAttribute(v, SAMPLE)
    m:setVertexAttribute(v, SAMPLE, p, r, s + by, t)
  end
end

local function isPose(q) return q ~= nil and (q.kind == 4 or q.kind == 26) end

-- the characters' mesh of this frame: true when it was
function D.patch(m)
  local _, used = m:getDrawRange()
  local quads = floor((used or m:getVertexCount()) / 6)
  if quads < 1 or m:getVertexCount() < quads * 4 then return false end
  local me = quadAt(m, 1)
  if not isPose(me) then return false end
  local ex, ez = Player.px / 16 + 0.5, S.realPy / 16 + 0.78
  local dx, dz = floor(me.x - ex + 0.5), floor(me.z - ez + 0.5)
  if abs(me.x - ex - dx) > 0.3 or abs(me.z - ez - dz) > 0.3 then return false end
  S.dx, S.dz = dx, dz
  -- (1.6.3) the height Papermon itself stands them at here (D.base)
  local here = mapKey()
  if S.basesKey ~= here then S.bases, S.basesKey = {}, here end
  S.support = me.support
  S.bases[key(floor(Player.px / 16 + 0.5), floor(S.realPy / 16 + 0.5))] = me.support
  if S.rode then S.quadPx = (me.top - me.bottom) / D.BOX_H end
  if S.y then raise(m, me, S.y, S.ahead) elseif S.rel then raise(m, me, me.support + S.rel) end
  if S.marker and quads > 1 then
    -- (1.6.0: found by where it stands, on the player's own spot: a mod that
    -- adds characters of its own after it no longer leaves it upright)
    for n = quads - 1, 1, -1 do
      local q = quadAt(m, n * 4 + 1)
      if isPose(q) and abs(q.x - me.x) < 0.02 and abs(q.z - me.z) < 0.02 then
        if S.land then D.layShadow(m, q) end
        break
      end
    end
  end
  local a = S.follower
  if a and S.y and flight().perched() then
    local fx, fz = a.x / 16 + 0.5, a.y / 16 + 0.78
    for n = 1, quads - 1 do
      local q = quadAt(m, n * 4 + 1)
      if isPose(q) and abs(q.x - fx - dx) < 0.02 and abs(q.z - fz - dz) < 0.02 then
        local cx, cy = floor(fx), floor(a.y / 16 + 0.5)
        local kind = flight().perchKind(cx, cy)
        local h, back = D.standAt(fx, fz, kind)
        h = h or S.y
        -- (beside you, never down in the street or up on the next storey)
        if abs(h - S.y) > 1.5 then h = S.y end
        S.followerY = S.followerY and toward(S.followerY, h, D.STEP, D.STEP) or h
        raise(m, q, S.followerY, -(back or 0))
        break
      end
    end
  else
    S.followerY = nil
  end
  return true
end

-- ------- the shadow on the ground you'd land on ------------------------------------
--
-- A round shadow lying on the surface under the ride, where B would put you:
-- drawn as one of Papermon's characters, and its quad then laid down flat, each
-- corner on the surface below it (so it lies along a pitched roof). Drawn as a
-- mark on the ground, it never stands in the way of the light.

D.SHADOW = 0.62           -- cells from its middle to its edge
D.DECAL = 8               -- Papermon's material for a mark on the ground

local shadow = {}
function shadow:draw(x, y, cx, cy)
  local G = love.graphics
  local r, g, b, a = G.getColor()
  G.setColor(0.03, 0.04, 0.08, 0.62)
  G.circle("fill", x - cx + 8, y - cy - 8, 23, 40)
  G.setColor(r, g, b, a)
end

function D.layShadow(m, q)
  local x, z = Player.px / 16 + 0.5, S.realPy / 16 + 0.78 + S.landAhead
  local w = D.SHADOW * max(0.55, min(1, 1.15 - (S.y - S.land) * 0.06))
  -- far edge, far edge, near edge, near edge: the quad's own order
  local at = { { -w, -w }, { w, -w }, { w, w }, { -w, w } }
  -- (depth is squeezed by the same tilt that squeezes a tile, so it is round)
  local l0, t0, r0, b0
  for n = 1, 4 do
    local _, _, _, s, t = m:getVertex(q.i + n - 1)
    l0, r0 = min(l0 or s, s), max(r0 or s, s)
    t0, b0 = min(t0 or t, t), max(b0 or t, t)
  end
  for n = 1, 4 do
    local v = q.i + n - 1
    local px, pz = x + at[n][1], z + at[n][2] * 0.9
    local h = D.smoothAt(px, pz) or S.land
    -- (past an eave there is no roof to lie on: it keeps to the roof's plane)
    if abs(h - S.land) > 0.45 then h = S.land end
    m:setVertexAttribute(v, POSITION, px + S.dx, h + 0.045, pz + S.dz)
    m:setVertexAttribute(v, SURFACE, 0, 1, 0, D.DECAL)
    m:setVertexAttribute(v, SAMPLE, l0, t0, r0, b0)
  end
end

-- ------- Papermon's frame ----------------------------------------------------------

local function isMesh(m)
  return type(m) == "userdata" and type(m.type) == "function" and m:type() == "Mesh"
end
-- Papermon's sheet of live poses
local function posesOf(m)
  local t = m:getTexture()
  if not t or t:type() ~= "Canvas" then return false end
  local w, h = t:getDimensions()
  return w == 512 and h >= 512
end
local function isField(m)
  local f = m:getVertexFormat()
  -- (newer LOVE builds name the fields)
  local function named(i, name) return f[i] ~= nil and (f[i][1] == name or f[i].name == name) end
  return named(SURFACE, "Surface") and named(SAMPLE, "SampleRect")
end

local function watchDraw(real)
  return function(m, ...)
    if S.inside and not seen[m] and isMesh(m) then
      if posesOf(m) then
        if S.packed and not S.patched then S.patched = V.try("depth.patch", D.patch, m) == true end
      elseif isField(m) then
        seen[m] = true
        meshes[#meshes + 1] = m
      end
    end
    return real(m, ...)
  end
end
local function watchInstanced(real)
  return function(m, count, ...)
    if S.inside and not seen[m] and isMesh(m) and (tonumber(count) or 0) > 0 and isField(m) then
      seen[m] = true
      placed[#placed + 1] = { m, count }
    end
    return real(m, count, ...)
  end
end

local function wanted()
  local F = flight()
  return F ~= nil and (F.aloft() or F.visible() or S.view ~= 0 or S.slide ~= 0 or D.looking())
end

local function frame(inner, id, ctx)
  local F, G = flight(), love.graphics
  D.update()
  S.liveAt = clock()
  meshes, placed, seen = {}, {}, {}
  S.packed, S.patched, S.armed, S.rode, S.marker, S.follower = false, false, false, false, false, nil
  S.realPy, S.cloaked = Player.py, false
  local cam = ctx.cam
  local camY = cam and cam.y
  if cam and (S.view ~= 0 or S.slide ~= 0) then cam.y = camY - (S.view * D.PITCH - S.slide) * 16 end
  local draw, instanced = G.draw, G.drawInstanced
  S.inside = true
  G.draw = watchDraw(draw)
  if instanced then G.drawInstanced = watchInstanced(instanced) end
  local ok, out = pcall(inner, id, ctx)
  G.draw, G.drawInstanced = draw, instanced
  S.inside, S.capturing = false, false
  D.disarm()
  if S.cloaked then Player.py = S.realPy end
  S.cloaked = false
  if cam then cam.y = camY end
  if not ok then error(out, 0) end
  if out and S.patched then S.drawn = true elseif not out then S.drawn = false end
  if out and S.patched and (F.aloft() or D.looking()) then
    local x, z = Player.px / 16 + 0.5, Player.py / 16 + 0.78
    if stale(x, z) then V.try("depth.measure", D.measure, x, z) end
    if D.looking() and not F.aloft() then D.looked() end
  end
  -- (nothing of Papermon's is held on to between frames)
  meshes, placed = {}, {}
  return out
end

function D.disarm()
  if S.opts then S.opts.alpha = S.alpha end
  S.opts, S.alpha, S.armed = nil, nil, false
end

-- ------- install (lib/gen3) ---------------------------------------------------------

-- (1.6.1) for lib/depth_gb: the player and the engine's pipelines, read here
function D.use(player, pipelines)
  Player, Pipelines = player, pipelines
end

function D.install(player)
  local function module(name)
    local ok, m = pcall(require, name)
    return ok and type(m) == "table" and m or nil
  end
  Player = player
  Pipelines, Effects = module("src.render.Pipelines"), module("src.core.game3.field_effects")
  Sprites = module("src.core.game3.ow_sprites")
  if not (Pipelines and type(Pipelines.drawWorld) == "function" and Effects and Sprites
          and type(Effects.collectActors) == "function" and type(Effects.playerReflectionPose) == "function"
          and type(Sprites.getDraw) == "function" and type(Sprites.draw) == "function") then
    return false
  end
  if Pipelines.freeRoamDepthHook then return true end

  local drawWorld = Pipelines.drawWorld
  Pipelines.drawWorld = function(id, ctx, ...)
    if id ~= D.PIPELINE or type(ctx) ~= "table" or not Player.px or not wanted() then
      if id == D.PIPELINE then
        if not S.looked then S.probe = nil end
        S.y, S.rel = nil, nil
      else
        D.lookAgain()
      end
      return drawWorld(id, ctx, ...)
    end
    return frame(drawWorld, id, ctx)
  end

  -- Papermon falling back to the game's own flat field for a frame
  local View = module("src.core.game3.field_view")
  if View and type(View.draw) == "function" then
    local flat = View.draw
    View.draw = function(...)
      if not S.inside then return flat(...) end
      S.inside = false
      D.disarm()
      if S.cloaked then Player.py, S.cloaked = S.realPy, false end
      return flat(...)
    end
  end

  -- The player's picture, as Papermon asks for it: the pose, then its sheet,
  -- then (for a pose it can't take off the sheet: any that isn't quite
  -- opaque) the game's own sprite draw into a box of the sheet's size. While
  -- riding, that box is the whole ride's.
  local pose = Effects.playerReflectionPose
  Effects.playerReflectionPose = function(...)
    local o, dx, dy = pose(...)
    local F = flight()
    if S.inside and not S.packed and not S.armed and F and F.visible() and type(o) == "table" then
      S.armed, S.opts, S.alpha = true, o, o.alpha
      o.alpha = 0.999
      dx, dy = 0, 0
      if F.state.phase == "idle" and Player.surfing and not Player.dismounting then
        -- (Papermon seats a surfer on the game's own surf sprite; this
        -- ride's water line is on the water)
        dy = 0.45 / (S.quadPx or D.QUAD_PX) + F.SURF_WATERLINE
      end
    end
    return o, dx, dy
  end

  local getDraw = Sprites.getDraw
  Sprites.getDraw = function(gid, ...)
    local sheet = getDraw(gid, ...)
    if S.armed and S.inside and not S.capturing and type(sheet) == "table" then
      return setmetatable({ width = D.BOX_W, height = D.BOX_H, drawOffX = 0, drawOffY = D.FOOT, quads = {},
        inanimate = false }, { __index = sheet })
    end
    return sheet
  end

  local spriteDraw = Sprites.draw
  Sprites.draw = function(gid, px, py, camX, camY, ...)
    if not (S.armed and S.inside) or S.capturing then return spriteDraw(gid, px, py, camX, camY, ...) end
    D.disarm()
    local F, G = flight(), love.graphics
    local args = { n = select("#", ...), ... }
    local sx, sy, sw, sh = G.getScissor()
    G.setScissor(px + 8 - D.BOX_W / 2, py + 16 + D.FOOT - D.BOX_H, D.BOX_W, D.BOX_H)
    S.capturing, S.rode = true, true
    -- (WoobleView's sheets drawn here and now, at the size it draws them)
    local ok, err = pcall(F.asDrawn, function()
      spriteDraw(gid, px, py, camX, camY, unpack(args, 1, args.n))
    end)
    S.capturing = false
    if sx then G.setScissor(sx, sy, sw, sh) else G.setScissor() end
    if not ok then
      V.warnOnce("depth.ride", err)
      return spriteDraw(gid, px, py, camX, camY, unpack(args, 1, args.n))
    end
    return true
  end

  -- the last thing Papermon asks for as it gathers a frame's characters
  local collect = Effects.collectActors
  Effects.collectActors = function(actors, ...)
    local r = collect(actors, ...)
    local F = flight()
    if S.inside and not S.packed and type(actors) == "table" then
      D.disarm()
      S.packed = true
      if F.airborne() and S.y and S.land and S.y - S.land > 0.12 then
        actors[#actors + 1] = { kind = "free_roam_shadow", renderer = shadow, x = Player.px, y = S.realPy,
          facing = "down", hideReflection = true }
        S.marker = true
      end
      -- the lens is focused on where the player is drawn, not on the street
      -- below them (put back when the frame is done)
      local up = S.y or S.rel
      if F.aloft() and up then
        -- the lens is sharp at a distance: that of whatever it's told to look
        -- at, on the ground. Up there you are nearer to it by your height, so
        -- it looks at the ground that much nearer (D.NEARER: see the camera's
        -- tilt; the camera itself has gone up by S.view already)
        Player.py = S.realPy + (up * D.NEARER + S.ahead) * 16
        S.cloaked = true
      end
    end
    return r
  end

  -- Papermon opens a window through whatever stands in front of the player's
  -- cell. Up on a roof that would be the roof itself.
  if type(Player.isVisible) == "function" then
    local visible = Player.isVisible
    Player.isVisible = function(...)
      if S.inside and S.packed and S.cloaked then return false end
      return visible(...)
    end
  end

  -- the game's own surf sprite gives way to the ride's, as in the flat field
  if type(Effects.drawSurfBlob) == "function" then
    local blob = Effects.drawSurfBlob
    Effects.drawSurfBlob = function(...)
      if S.inside and flight() and flight().surfRiding() then return false end
      return blob(...)
    end
  end

  -- where the follower beside the player is drawn
  local Follower = module("src.world.game3.Follower")
  if Follower and type(Follower.actor) == "function" then
    local actor = Follower.actor
    Follower.actor = function(...)
      local a = actor(...)
      if S.inside then S.follower = type(a) == "table" and a.x and a.y and a or nil end
      return a
    end
  end

  Pipelines.freeRoamDepthHook = true
  return true
end

return D
