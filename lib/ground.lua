-- FREE ROAM / ground: what is under a roof stays under it (1.6.2).
--
-- On a roof, a rock or a clifftop (lib/flight's perch) the player's cell is
-- still a cell of the map, and the game knows nothing of heights: it reads the
-- tile there and does to the player what that tile does. In Papermon's 3D a
-- roof covers its building's front row, the door's cell too, and Gold, Silver
-- and Crystal walk you down off a door every frame: over it you could only
-- shuffle on the spot, facing down, until you flew off. Ice, currents,
-- spinners, warp mats, ledges, map edges and step scripts are all the same
-- mistake waiting for another roof.
--
-- Two things keep it from happening, in every game there is an arm for:
--
--   1. THE RULES. Each arm names the engine's own functions by which a tile
--      acts on whoever stands on it, or lets them through somewhere, and the
--      answer each gives where there is no such tile (M.rules). While the
--      player is perched that is the answer; the rest of the time the engine's
--      function runs untouched.
--   2. THE WAY OUT (M.tick). It knows no engine and no tile: a direction is
--      held, the roof goes on that way, and the player hasn't moved for
--      M.HELD frames. Whatever holds them, the body walks on by itself, by the
--      same Arm.write a flight moves it with. (A tile that carries them a step
--      back each time they come to it is stepped over.) A rule an arm forgot, a tile a
--      new game or a mod brings, costs a quarter of a second, never the roof.
--
-- A new arm (another game) needs: F.ground(owner, rules) for its engine, and
-- F.perchTick(input) called where it calls F.tick in the air -- once the game
-- has nothing else going on. Without either, the log says so (M.frame).
-- (1.6.3) And Arm.entrance(cx, cy), its doors and caves' mouths outdoors, with
-- F.behindEntrance asked in its free walk and its grid step: none is walked
-- into from behind. Clifftops need nothing of an arm (lib/depth: D.raised);
-- one that has walls on a tile's side says so in Arm.stepOpen.

local V = ...
local C = V.require("core")

local floor, abs = math.floor, math.abs
local M = {}

M.HELD = 16        -- frames held in place before the body walks on by itself
M.PACE = 1         -- px a frame it does so at (the walk's own)
M.LOOP = 64        -- frames walked one way without getting anywhere: carried back

local function perched()
  local F = V.flight
  return F ~= nil and F.state.phase == "idle" and F.state.perch ~= nil
end
M.perched = perched

-- ------- 1. the rules -----------------------------------------------------------

local list = {}
local done = setmetatable({}, { __mode = "k" })   -- table -> { name = true }

local function put(t, name, value)
  if type(t) ~= "table" or type(t[name]) ~= "function" then return end
  local mine = done[t]
  if not mine then mine = {}; done[t] = mine end
  if mine[name] then return end
  mine[name] = true
  local inner = t[name]
  t[name] = function(...)
    if perched() then
      if type(value) == "function" then return value(t, ...) end
      return value
    end
    return inner(...)
  end
end

local function apply()
  for i = 1, #list do
    local r = list[i]
    local t = r.owner
    if type(t) == "string" then t = (not r.when or r.when()) and V.loaded and V.loaded(t) or nil end
    if t then put(t, r.name, r.value) end
  end
end

-- `owner`: a table of the engine's, or the name of its module (found when a
-- perch begins, so none is loaded before its time; `when` says if this game
-- has it at all). `spec`: { no = { names answered false }, none = { names
-- answered nil }, as = { name = answer, or a function of (owner, ...) that
-- gives it }, when = function }
function M.rules(owner, spec)
  if owner == nil or type(spec) ~= "table" then return end
  local function add(name, value) list[#list + 1] = { owner = owner, name = name, value = value, when = spec.when } end
  for _, name in ipairs(spec.no or {}) do add(name, false) end
  for _, name in ipairs(spec.none or {}) do add(name, nil) end
  for name, value in pairs(spec.as or {}) do add(name, value) end
  if type(owner) == "table" then apply() end
end
M.list = list

-- ------- 2. the way out ------------------------------------------------------------

local held = { n = 0, x = nil, z = nil }
local headingOpts = {}
local function heading(input)
  if type(input) ~= "table" and type(input) ~= "userdata" then return nil end
  headingOpts.analog = V.option("analog", true) ~= false
  headingOpts.diagonals = V.option("diagonals", true) ~= false
  headingOpts.facing = nil
  return C.heading(input, headingOpts)
end

-- the whole body on cells it may walk to from here?
local function open(cx, cy, x, z)
  local F, r = V.flight, C.RADIUS
  for dx = -1, 1, 2 do
    for dz = -1, 1, 2 do
      local ax, az = floor((x + dx * r) / 16), floor((z + dz * r) / 16)
      if (ax ~= cx or az ~= cy) and F.perchAllows(ax, az) ~= true then return false end
    end
  end
  return true
end

-- Carried back, again and again: held one way for M.LOOP frames, less than half
-- a cell nearer. The tile ahead is stepped over, onto the roof beyond it.
local DELTA = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local loop = { since = 0, dir = nil, x = 0, z = 0 }
local clock = 0             -- frames perched, steps under way included
local function stepOver(A, hx, hz)
  local dir = C.cardinal(hx, hz)
  local x, z = A.center()
  local d = DELTA[dir]
  if not (x and d) then return false end
  if loop.dir ~= dir or abs((x - loop.x) * d[1] + (z - loop.z) * d[2]) >= 8 and
     (x - loop.x) * d[1] + (z - loop.z) * d[2] > 0 then
    loop.dir, loop.x, loop.z, loop.since = dir, x, z, clock
    return false
  end
  if clock - loop.since < M.LOOP then return false end
  loop.since = clock
  local F = V.flight
  local cx, cy = A.cell()
  if F.perchAllows(cx + d[1], cy + d[2]) == true and F.perchAllows(cx + 2 * d[1], cy + 2 * d[2]) == true then
    A.write((cx + 2 * d[1]) * 16 + 8, (cy + 2 * d[2]) * 16 + 8, dir)
    loop.dir = nil
    return true
  end
  return false
end

function M.tick(input)
  if not perched() then held.n, held.x, loop.dir = 0, nil, nil return end
  M.ticked = true
  local A = V.flightArm
  local hx, hz = heading(input)
  if not (A and A.center and A.cell and A.write) or not hx then
    held.n, held.x, loop.dir = 0, nil, nil
    return
  end
  local okB, busy = pcall(A.busyStep)
  if okB and busy then held.n, held.x = 0, nil return end      -- a step is under way
  local x, z = A.center()
  if not x then return end
  if stepOver(A, hx, hz) then held.n, held.x = 0, nil return end
  if held.x and abs(x - held.x) < 0.05 and abs(z - held.z) < 0.05 then held.n = held.n + 1
  else held.n = 0 end
  held.x, held.z = x, z
  if held.n < M.HELD then return end
  local cx, cy = A.cell()
  local dx, dz = hx * M.PACE, hz * M.PACE
  if not open(cx, cy, x + dx, z + dz) then
    -- (along an edge: the part of the push that runs along it)
    if dx ~= 0 and open(cx, cy, x + dx, z) then dz = 0
    elseif dz ~= 0 and open(cx, cy, x, z + dz) then dx = 0
    else return end                                            -- the edge itself
  end
  local okF, face = pcall(A.facing)
  A.write(x + dx, z + dz, C.quantise(hx, hz, okF and face or nil, C.TIE))
  held.x, held.z = A.center()
end

-- every frame of the arm's, perched (lib/flight)
local waited = 0
function M.frame(input)
  clock = clock + 1
  apply()
  if M.ticked or not heading(input) then return end
  waited = waited + 1
  if waited == 600 then
    V.warnOnce("ground.arm", "this game's arm never calls F.perchTick: a tile under a roof could hold the player there")
  end
  if waited == 1 and #list == 0 then
    V.warnOnce("ground.rules", "this game's arm has no F.ground rules: tiles under a roof act on the player")
  end
end

return M
