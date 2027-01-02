-- FREE ROAM / gen4: the arm for HeartGold and SoulSilver.
--
-- The game still thinks in tiles. This keeps a body that stands anywhere, and
-- each time it comes to another tile the game takes its own step there, all at
-- once: its walls, doors, grass, people, trainers and scenes are what they
-- always were. Steps that are more than a step (doors, ledges, stairs, ice, on
-- and off the water, a boulder) are left to the game from start to end.
--
--   walk   any direction, on foot, on the Bicycle and on the water
--   fly    a motion of the game's own kind (game.motion with an update), so
--          the game knows that the player is busy: no menu, no scene, no save
--   perch  a roof or a clifftop (lib/surface_ds). The tile below means nothing
--          there: no door, no grass, nobody to talk to
--   ride   the partner, from its own talk
--
-- Where a flight may come down is lib/landing_ds, how far the story lets it go
-- lib/story_ds.

local V = ...

local A = {}

local Game4 = require("src.core.Game4")
local Maps = require("src.core.game4.Maps")
local Actors = require("src.core.game4.Actors")
local Scene = require("src.core.game4.Scene")
local Input = require("src.core.Input")
local Travel = require("src.core.game4.field.Travel")
local Movement = require("src.core.game4.field.Movement")
local MenuMoves = require("src.core.game4.field.MenuMoves")
local Follower = require("src.core.game4.field.Follower")
local Roamer = require("src.core.game4.field.Roamer")
local Roster = require("src.core.game4.battle.Roster")
local Shiny = require("src.core.game4.battle.Shiny")
local DSSprites = require("src.mods.DSSprites")
local Species = require("src.core.game4.Species")
local Inventory = require("src.core.game4.Inventory")
local Sound = require("src.core.game4.field.Sound")

local Core = V.require("core")
local Surface = V.require("surface_ds")
local Clifftop = V.require("clifftop_ds")
local Open = V.require("openland_ds")
local Landing = V.require("landing_ds")
local Story = V.require("story_ds")
local Size = V.require("size")
local Ride = V.require("mount_ds")
local Fields = V.require("fieldmoves_ds")
local Places = V.require("places")
local Wilds = V.require("wilds_ds")
-- (these only have something of theirs wrapped: without one the rest still works)
local function some(name)
  local ok, module = pcall(require, name)
  if ok and type(module) == "table" then return module end
  V.warnOnce("module." .. name, module)
  return {}
end
local SweetScent = some("src.core.game4.field.SweetScent")
local Fly = some("src.core.game4.field.Fly")
local DSWorld = some("src.mods.DSWorld")
local World = some("src.core.game4.World")

local floor, abs, min, max, sqrt = math.floor, math.abs, math.min, math.max, math.sqrt
local steps = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

A.CRUISE = 80             -- units above the ground a flight keeps where nothing is in the way (20 are a tile on the screen)
A.RISE = 20               -- 60ths of a second to take off, straight up
A.PERCH_PACE = 1          -- ...and on a roof
A.QUICK_WAIT = 0.75       -- seconds a press for the quick FLIGHT waits for the field
A.DIP = 16                -- 60ths of a second it dips where it can't come down
A.FLY, A.SURF = 19, 57    -- the moves
A.BICYCLE = 450
-- a floor above this is not a floor but a height: see A.height
local EXACT = 1000000

-- Open to the sky, whatever the game files them under: Ilex and Viridian Forest.
-- (National Park is a place to Fly from in the game as it is.)
A.FORESTS = { [117] = true, [147] = true }

A.state = nil             -- of the running game

local function idle(game) return { game = game } end
local function state(game)
  if not A.state or A.state.game ~= game then A.state = idle(game) end
  local S = A.state
  if game.world and S.world ~= game.world then
    S.world = game.world
    S.surface = Surface.new(game.world)
    S.landing = Landing.new(game.world, S.surface)
    S.body, S.fly, S.perch, S.ride = nil, nil, nil, nil
  end
  return S
end

local function outdoors(map)
  local row = Maps.all[map]
  return row and (row.kind == 1 or row.kind == 2 or row.fly) and true or false
end

local function say(game, text) game:notice(text) end

-- ------- who can carry the player ---------------------------------------------------

function A.carries(mon, kind)
  if not mon or mon.egg or (mon.hp or 0) <= 0 then return false end
  return (Size.carries(mon, kind))
end

-- what lib/size, lib/mount and lib/flight ask: its number in the National Pokedex (a dex
-- mod's as well), and whether it is a shiny one
function A.national(mon)
  local S = A.state
  local ok, n = pcall(Species.national, S and S.game and S.game.cart or {}, mon.species)
  return ok and n or mon.species
end
-- (its name with the mod that adds it: numbers are that mod's own)
function A.speciesId(mon)
  local S = A.state
  if not Species.added(mon.species) then return "#" .. tostring(mon.species) end
  local ok, name = pcall(function() return require("src.mods.gen4.Ids").of(S.game.cart):name("species", mon.species) end)
  return ok and type(name) == "string" and name or "#" .. tostring(mon.species)
end
function A.shiny(mon)
  local S = A.state
  return S ~= nil and S.game ~= nil and S.game.player ~= nil and Shiny.of(S.game.player, mon) and true or false
end
Ride.answers(A)
V.flightArm = A

-- who can fly the player: it knows FLY, or could learn it and the HM is in the Bag
function A.canFly(mon, game)
  game = game or A.state and A.state.game
  return A.carries(mon, "fly") and (game and Fields.can(game, mon, A.FLY) or Fields.knows(mon, A.FLY)) and true or false
end

local function surfer(game)
  if Fields.badge(game, "SURF") then return Fields.user(game, A.SURF) end
end

local function bicycle(game)
  local ok, n = pcall(Inventory.count, game.player, A.BICYCLE)
  return ok and (n or 0) > 0
end

-- ------- drawing --------------------------------------------------------------------

-- The game asks for the height of the floor somebody stands on. A floor of
-- EXACT + h means h itself: a roof has no floor the game knows of.
function A.height(before)
  return function(scene, map, x, z, y)
    if y and y >= EXACT then return y - EXACT end
    -- (what floats about a partner up on a roof, hearts and the like, is asked for the
    -- ground there: the roof)
    local S = A.state
    local m = S and S.perch and S.mate
    if m and y == S.perch.y and abs(x - m.x) <= 1.2 and abs(z - m.z) <= 1.2 then return m.y end
    return before(scene, map, x, z, y)
  end
end

local clear                                 -- nothing to see: the shadow's owner
local function nothing()
  if not clear then
    local image = love.graphics.newImage(love.image.newImageData(8, 8))
    clear = { image = image, width = 8, height = 8, rgba = ("\0"):rep(256) }
  end
  return clear
end

-- The player on the back of a Pokemon is drawn as the game draws them on the water,
-- seated. (Dressed up they stay as they are)
A.SEATED = { [0] = 178, [Actors.female] = 179 }

-- One picture of the Pokemon and the player on it (lib/mount_ds), kept for as long as the
-- same one carries them the same way. alone: without the player, whom the game draws
local function carried(game, S, mon, mode, dir, clock, alone)
  local r = S.carrier
  if not r or r.mon ~= mon or r.mode ~= mode or r.species ~= mon.species or r.game ~= game then
    r = Ride.new(game, mon, mode) or { failed = true }
    r.mon, r.mode, r.species, r.game = mon, mode, mon.species, game
    S.carrier = r
  end
  if r.failed then return nil end
  local p = game.player
  local sprite = A.SEATED[p.sprite] or p.sprite
  local function look(facing)
    if alone then return nil end
    return DSSprites.picture(sprite, facing, 0, nil) or game.scene.actors:image(sprite, facing, 0, nil)
  end
  local pose = Ride.picture(r, dir, clock, sprite, look)
  if not pose then r.failed = true return nil end
  return pose, r
end

-- a stride for whoever walks: two steps, a tile each
local function gait(way)
  local tick = way % 1 * 8
  return Movement.pose(tick, 8, 1 + floor(way) % 2)
end

function A.pose(game, cast)
  local S = state(game)
  local p, hero = game.player, cast[1]
  local f = S.fly
  if f then
    local y = f.y - (f.dip and 6 * math.sin(math.pi * f.dip / A.DIP) or 0)
    local pose, ride = carried(game, S, f.mon, "fly", f.dir, floor(game.time * 60), game.fishing ~= nil)
    hero.x, hero.z, hero.y, hero.dir, hero.jump, hero.surf = f.x, f.z, y, f.dir, nil, nil
    for i = #cast, 2, -1 do cast[i] = nil end
    if pose and game.fishing then
      -- (with a rod out the player is drawn as the game draws it, before the Pokemon's back)
      local up, across = Ride.seat(ride, f.dir)
      hero.y, hero.shiftX = y + up, across
      cast[#cast + 1] = { sprite = p.sprite, picture = function() return pose end, scale = pose.scale, x = f.x, z = f.z - 0.02, y = y, dir = f.dir }
    elseif pose then hero.picture, hero.scale, hero.frame, hero.runTick = function() return pose end, pose.scale, 0, nil
    else hero.sprite, hero.frame, hero.runTick = A.SEATED[p.sprite] or p.sprite, 0, nil end
    -- (the shadow lies on whatever is right below: a street, a roof, the sea)
    cast[#cast + 1] = { sprite = p.sprite, picture = nothing, x = f.x, z = f.z, dir = "down",
      floor = EXACT + (f.below or 0) }
    return
  end
  local b = S.body
  local m = game.motion
  if S.perch then
    hero.x, hero.z, hero.floor = S.perch.x, S.perch.z, EXACT + S.perch.y
    if not game.fishing then hero.frame, hero.runTick = S.moving and gait(S.way or 0) or 0, nil end
    for i = #cast, 2, -1 do cast[i] = nil end
    if S.mate and not S.ride then cast[2] = A.mate(game, S) end
  elseif b then
    -- (what is left of the body's place on its tile goes away over the game's own step)
    local rest = 1
    if m and m.duration and not m.update then rest = 1 - min(1, m.elapsed / m.duration)
    elseif m then rest = 0 end
    local ox, oz = b.x - p.x, b.z - p.z
    if abs(ox) > 1 or abs(oz) > 1 then ox, oz = 0, 0 end
    hero.x, hero.z = hero.x + ox * rest, hero.z + oz * rest
    if not m and S.moving then
      if S.fast then hero.runTick, hero.frame = (S.way or 0) * 4 % 16, 0
      elseif p.travel ~= "surf" then hero.frame = gait(S.way or 0) end
    end
    A.trail(game, S, cast)
  end
  if hero.surf then A.swim(game, S, cast) end
  if S.ride and not p.travel then
    -- (its walk as far as the player has come: 13 frames of it to a tile)
    local clock = (S.moving or m) and floor((S.way or game.time * 5) * 13.3) or Ride.STAND
    local pose = carried(game, S, S.ride.mon, "ride", hero.dir, clock, game.fishing ~= nil)
    if pose and not game.fishing then hero.picture, hero.scale, hero.frame, hero.runTick = function() return pose end, pose.scale, 0, nil end
    for i = #cast, 2, -1 do cast[i] = nil end
  end
end

-- Surfing, the Pokemon that carries the player is drawn, in place of the one that looks
-- the same whoever it is. One too small for that leaves it to the game's own.
function A.swim(game, S, cast)
  if V.option("surf", true) == false or game.world.mount then return end
  local p, hero = game.player, cast[1]
  local mon = S.swimmer
  local there = false
  for _, own in ipairs(p.party or {}) do if own == mon then there = true end end
  if not there or not Fields.can(game, mon, A.SURF) then mon = Fields.user(game, A.SURF) S.swimmer = mon end
  if not mon or game.fishing or not A.carries(mon, "surf") then return end
  local pose = carried(game, S, mon, "surf", hero.dir, floor(game.time * 30))
  if not pose then return end
  -- (up and down with the water, as the game's own does)
  local n = floor(game.time * 30) % 24
  local y = (hero.y or game.scene:height(p.map, hero.x, hero.z, hero.floor)) + min(n, 24 - n) / 4
  hero.surf, hero.y, hero.shiftZ = nil, y, (hero.shiftZ or 0) + 4
  hero.picture, hero.scale, hero.frame, hero.runTick = function() return pose end, pose.scale, 0, nil
end

-- The spot so many tiles back along the way the player came: x, z, height, and
-- which way it goes on from there
local function behind(list, left)
  local n = list and #list or 0
  while n > 1 do
    local a, b = list[n], list[n - 1]
    local long = sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
    if long >= left then
      local t = left / long
      return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] and b[3] and a[3] + (b[3] - a[3]) * t, a[1] - b[1], a[2] - b[2]
    end
    left, n = left - long, n - 1
  end
end

-- The partner walks the way the player walked, a tile behind: x, z and the way it looks,
-- or nil where the game places it
function A.partnerAt(game, S)
  local own = game.follower
  if not own or S.perch or S.fly or not S.body or own.talking or own.hop or own.fresh or own.moving
    or game.motion then return nil end
  local x, z, _, dx, dz = behind(S.steps, 1)
  -- (never far from where the game has it: that is who gets talked to)
  if not x or abs(x - own.x) > 1.3 or abs(z - own.z) > 1.3 then return nil end
  return x, z, own.facing or own.turned and own.dir or Core.quantise(dx, dz, S.trailDir)
end
function A.trail(game, S, cast)
  local f = cast[2]
  if not f then return end
  local x, z, dir = A.partnerAt(game, S)
  if not x then return end
  -- (moved off its tile by a mod already: as far from here)
  local own = game.follower
  f.x, f.z, f.target, f.from, f.followFrom = x + (f.x - own.x), z + (f.z - own.z), nil, nil, nil
  f.dir, S.trailDir = dir, dir
  f.frame = game.follower.frame or S.moving and gait(S.way or 0) or 0
end

-- ...up on a roof as well, where the game knows nothing of it
function A.mate(game, S)
  local p, m, own = game.player, S.mate, game.follower
  local lead = Wilds.partner() or p.party[Roster.first(p) or 1]
  if not lead then return nil end
  local x, z, y, dx, dz = behind(S.steps, 1)
  if x and y then
    m.x, m.z, m.y = x, z, y
    if S.moving then m.dir = Core.quantise(dx, dz, m.dir) end
  end
  local talks = own and own.talking
  if talks then
    m.fromX, m.fromZ = m.fromX or own.x, m.fromZ or own.z
    m.dir = own.facing or own.dir or m.dir
  else m.fromX, m.fromZ = nil, nil end
  return { sprite = Actors.follower(lead.species, lead.form, lead.gender), shiny = Shiny.of(p, lead), dir = m.dir,
    x = m.x + (talks and own.x - m.fromX or 0), z = m.z + (talks and own.z - m.fromZ or 0), floor = EXACT + m.y,
    frame = talks and own.frame or S.moving and gait(S.way or 0) or 0, jump = talks and own.jump or nil,
    emote = talks and own.emote or nil, large = Follower.large(game) }
end

-- It comes out of its Ball beside the player, where there is room for it
function A.company(game, S)
  local p, at = game.player, S.perch
  S.mate, S.steps = nil, nil
  if not at or at.kind == "pit" or at.kind == "pool" or S.ride or not Roster.first(p) or not Follower.allowed(game, p.map) then return end
  local d = steps[p.dir] or steps.down
  for _, to in ipairs({ { -d[1], -d[2] }, { d[2], d[1] }, { -d[2], -d[1] }, d }) do
    local y = S.surface:step(p.map, at.x, at.z, at.x + to[1], at.z + to[2])
    if y then
      S.mate = { x = at.x + to[1], z = at.z + to[2], y = y, dir = Core.quantise(-to[1], -to[2], p.dir) }
      S.steps = { { at.x + to[1], at.z + to[2], y }, { at.x, at.z, at.y } }
      return
    end
  end
end

-- is the player looking at it?
function A.facesMate(game, S)
  local m, at, d = S.mate, S.perch, steps[game.player.dir]
  if not (m and at and d) or S.ride then return false end
  local x, z = m.x - at.x, m.z - at.z
  local far = sqrt(x * x + z * z)
  return far <= 1.5 and (far < 0.3 or (x * d[1] + z * d[2]) / far > 0.7)
end

local function remember(S, x, z, y)
  local list = S.steps or {}
  local last = list[#list]
  if last and (last[1] - x) ^ 2 + (last[2] - z) ^ 2 > 4 then list = {} end
  if not last or (last[1] - x) ^ 2 + (last[2] - z) ^ 2 > 0.0004 then list[#list + 1] = { x, z, y } end
  if #list > 90 then table.remove(list, 1) end
  S.steps = list
end

-- ------- the walk ---------------------------------------------------------------------

-- Places whose floor is a puzzle of whole tiles
local grid = { [135] = true }

function A.free(game)
  if V.option("enabled", true) == false then return false end
  local p = game.player
  if not p or grid[p.map] or game.bikeLocked or game.slide or p.hidden then return false end
  return not (game.world.legend or game.unionRoom)
end

local options = {}
local function heading(p)
  options.analog = V.option("analog", true)
  options.diagonals = V.option("diagonals", true)
  options.facing = p.dir
  return Core.heading(Input, options)
end

local function probe(game, x, z, dir)
  local p = game.player
  return game.world:step(p.map, x, z, dir, p.starter, p.liftUp, { y = p.y, travel = p.travel })
end

-- What is in the way of the body on a tile next to the player's: nil, "wall",
-- or the direction in which the game has a step of its own there
local function barrier(game, S)
  local p, known = game.player, {}
  return function(cx, cz)
    local dx, dz = cx - p.x, cz - p.z
    if dx == 0 and dz == 0 then return nil end
    -- (a pit is walked down into: A.descend)
    if not p.travel and S.surface:pit(p.map, cx, cz) then return nil end
    local k = dx * 8 + dz
    if known[k] ~= nil then return known[k] or nil end
    local why = false
    if dx == 0 or dz == 0 then
      local dir = dx > 0 and "right" or dx < 0 and "left" or dz > 0 and "down" or "up"
      local dest = probe(game, p.x, p.z, dir)
      if not dest then why = "wall"
      elseif dest.warp or dest.jump or dest.land or dest.play or dest.ruled or dest.lift then why = dir end
    elseif abs(dx) == 1 and abs(dz) == 1 then
      -- around a corner only if both ways around it are open
      local a = probe(game, p.x, p.z, dx > 0 and "right" or "left")
      local b = probe(game, p.x, p.z, dz > 0 and "down" or "up")
      local plain = a and b and not (a.warp or a.jump or a.land or a.ruled or b.warp or b.jump or b.land or b.ruled)
      local c = plain and probe(game, cx, p.z, dz > 0 and "down" or "up")
      if not c or c.warp or c.jump or c.land or c.ruled then why = "wall" end
    else why = "wall" end
    known[k] = why
    return why or nil
  end
end

-- the game's own step, at once
local function take(game, S, dir)
  local p = game.player
  p.dir = dir
  S.own = true
  local ok, err = pcall(A.native.walk, game, dir)
  S.own = nil
  if not ok then error(err, 0) end
  local m = game.motion
  if not m then return false end
  if m.update or not m.dest or m.dest.jump or m.dest.land or m.dest.warp then return true end
  S.pace = m.duration
  game:arrive()
  return true
end

local function ticks(game)
  local p = game.player
  if p.travel == "surf" then return 4 end
  if p.travel == "bike" then return 3 end
  return p.shoes and (Input:isDown("b") or p.run) and 4 or 8
end

-- TRUE PACE, on foot: the factor every other game has, by the frames a tile takes
local function mounted() return Core.mountFactor(V.option("truePace", false) == true) end
local function slower(frames, onFoot) return Core.footFactor(V.option("truePace", false) == true, onFoot, frames) end

function A.walk(game, S, dt)
  local p = game.player
  local hx, hz = heading(p)
  local b = S.body
  if not b or abs(b.x - p.x) > 0.75 or abs(b.z - p.z) > 0.75 or S.map ~= p.map and not outdoors(p.map) then
    b = { x = p.x, z = p.z }
    S.body, S.steps = b, nil
  end
  S.map = p.map
  if not hx then
    S.moving, S.push = false, nil
    if p.travel == "bike" then Travel.stop(game) end
    return
  end
  if game.time < (game.turnGrace or 0) then return end
  local run = ticks(game)
  local pace = run / Movement.rate
  if S.pace and S.paceTicks == run then pace = S.pace end
  S.paceTicks = run
  if S.ride and not p.travel then pace = 1 / (Core.RIDE_TILES * mounted())
  elseif p.travel == "surf" then pace = 1 / (Core.SURF_TILES * mounted())
  else pace = pace / slower(run == 4 and 8 or 16, not p.travel) end
  S.stride = pace
  S.fast = run == 4 and not p.travel or p.travel == "bike"
  local way = 16 * dt / pace
  local blocked = barrier(game, S)
  -- (the core counts in sixteenths, with whole numbers at the edges of the tiles)
  local x, z = b.x * 16 + 8, b.z * 16 + 8
  local nx, hitX = Core.slideX(x, z, hx * way, nil, blocked)
  local nz, hitZ = Core.slideZ(nx, z, hz * way, nil, blocked)
  local facing = Core.quantise(hx, hz, p.dir)
  if facing ~= p.dir then
    p.dir = facing
    game.bumpUntil = nil
  end
  -- (only a corner is in the way, and straight on it is open: towards the middle)
  if hitX == "wall" and hz == 0 and not blocked(p.x + (hx > 0 and 1 or -1), p.z) then
    nz = nz + max(-way, min(way, p.z * 16 + 8 - nz))
  elseif hitZ == "wall" and hx == 0 and not blocked(p.x, p.z + (hz > 0 and 1 or -1)) then
    nx = nx + max(-way, min(way, p.x * 16 + 8 - nx))
  end
  local moved = math.sqrt((nx - x) ^ 2 + (nz - z) ^ 2) / 16
  b.x, b.z = (nx - 8) / 16, (nz - 8) / 16
  S.moving = moved > 0.002
  S.way = (S.way or 0) + moved
  remember(S, b.x, b.z)
  -- against something: the game's own step, if there is one, or its bump
  local hit = (facing == "left" or facing == "right") and hitX or (facing == "up" or facing == "down") and hitZ
  if hit and (hit == facing or not S.moving) then
    S.push = (S.push or 0) + dt
    if hit == facing or S.push > 0.1 then
      local bar = S.barred
      if bar and bar.dir == facing and bar.why == "story" and game.time - bar.time < 0.5 then A.tell(game, S, "story") end
      local before = p.travel == "bike" and game.bike
      if before then before.moving = true end
      if take(game, S, facing) and game.motion then S.body = { x = b.x, z = b.z } end
      return
    end
  else S.push = nil end
  if not p.travel and S.surface:pit(p.map, b.x, b.z) then return A.descend(game, S, b.x, b.z) end
  -- on to another tile, one way at a time
  for _ = 1, 2 do
    local tx, tz = floor(b.x + 0.5), floor(b.z + 0.5)
    local dir = tx > p.x and "right" or tx < p.x and "left" or tz > p.z and "down" or tz < p.z and "up" or nil
    if not dir then break end
    local map, px, pz = p.map, p.x, p.z
    if game.bike then game.bike.moving = true end
    local went = take(game, S, dir)
    if not went or game.motion or p.map ~= map and not outdoors(p.map) or p.x == px and p.z == pz then
      b.x = max(p.x - 0.49, min(p.x + 0.49, b.x))
      b.z = max(p.z - 0.49, min(p.z + 0.49, b.z))
      break
    end
    p.dir = facing
    if game.events.thread or game.battle or game.fade then break end
  end
  if game.player == p and not game.events.thread then p.dir = facing end
end

-- Down into a pit and up out of it again, on foot: the way there is is the pit's
-- own side. In it the player is where the ground is drawn, as on a roof.
function A.descend(game, S, x, z)
  local kind, y = S.surface:standAt(game.player.map, x, z)
  if not kind then return end
  local p = game.player
  S.perch = { kind = "pit", x = x, z = z, y = y, ground = { map = p.map, x = p.x, z = p.z, y = p.y } }
  S.body, S.steps = nil, nil
  game.follower = nil
end
function A.climbOut(game, S, x, z)
  local p, world = game.player, game.world
  local tx, tz = floor(x + 0.5), floor(z + 0.5)
  local y = world:height(p.map, tx, tz, S.perch.y)
  if S.surface:pit(p.map, x, z) or abs(y - S.perch.y) > 8 or not world:canStand(p.map, tx, tz, p.liftUp, { y = y }) then
    return false
  end
  p.x, p.z, p.y = tx, tz, y
  S.perch, S.mate, S.body, S.story = nil, nil, { x = x, z = z }, nil
  S.map = p.map
  game.release, game.comeOut = true, p.dir
  return true
end

-- ------- in the air -------------------------------------------------------------------

local Flight = {}
Flight.__index = Flight
function Flight:position(hero) return 0 end

-- The player is on another map now, as after any step over its edge
local function cross(game, map)
  local p = game.player
  p.map = map
  game.areaTimer = 2.4
  Roamer.move(p, map, "step", game.world.random)
  Travel.enter(p)
  Travel.music(game, nil, 60, false)
  Sound.ambient(game)
  game.events:enter("connection")
end

-- Off the road nobody is held on a Bicycle, and Route 16 holds everybody
local function unlock(game)
  local p = game.player
  game.bikeLocked = nil
  p.flags["329"], p.vars["16681"], p.vars["16682"] = nil, 0, 0
end
local function lock(game)
  local p = game.player
  p.flags["329"], p.vars["16681"], p.vars["16682"] = true, 1, 1
  game.bikeLocked = true
end

-- Where the player has stood outdoors: { [map] = { x, z, height, on the water } }.
-- Kept in the save.
function A.been()
  local save = V.mod.save
  local list = save and save.get and save:get("been")
  if type(list) ~= "table" then list = V.stood or {} V.stood = list end
  return list
end
local function stand(game, S)
  local p = game.player
  if S.stoodOn == p.map or not Story.outdoor(p.map) or Open.here(game.world, p.map, p.x, p.z) then return end
  S.stoodOn = p.map
  local list = A.been()
  list[tostring(p.map)] = { p.x, p.z, p.y, p.travel == "surf" }
  local save = V.mod.save
  if save and save.set then save:set("been", list) end
end

-- The last place of the game's own: where a game saved on the new land goes on without
-- this mod, and where the story is asked from
function A.real(game, S)
  local p = game.player
  if not Open.here(game.world, p.map, p.x, p.z) then
    if Story.outdoor(p.map) then S.real = { map = p.map, x = p.x, z = p.z, y = p.y, travel = p.travel } end
    return S.real
  end
  if not S.real then
    for _, map in ipairs({ S.stoodOn or 0, p.map }) do
      local at = A.been()[tostring(map)]
      if at then S.real = { map = map, x = at[1], z = at[2], y = at[3], travel = at[4] and "surf" or nil } break end
    end
    for map, at in pairs(S.real and {} or A.been()) do
      S.real = { map = tonumber(map), x = at[1], z = at[2], y = at[3], travel = at[4] and "surf" or nil } break
    end
  end
  return S.real
end

-- Johto to Kanto, or back, over the mountains between them in one flight (lib/ach_ds)
local SIDE = { [30] = "johto", [32] = "johto", [27] = "kanto" }
local function border(S, f, map, wasOver, over)
  if over and not wasOver then f.from = SIDE[map]
  elseif wasOver and not over then
    local to = SIDE[map]
    if to and f.from and to ~= f.from then S.crossed = true end
    f.from = nil
  end
end

-- what other parts of this mod listen for (lib/ach_ds)
A.listeners = {}
local function emit(what, info)
  for _, fn in ipairs(A.listeners) do V.try("listener." .. what, fn, what, info) end
  local name = what == "takeoff" and "flight_takeoff" or what == "landed" and "flight_landed" or nil
  if name and V.mod.events and V.mod.events.emit then
    pcall(V.mod.events.emit, V.mod.events, "mod.Free-Roam." .. name,
      { reason = info.reason, x = info.x, y = info.y, species = info.species, level = info.level, perch = info.perch })
  end
end

-- the game's tile, wherever the flight is
local function follow(game, S, x, z)
  local p, world = game.player, game.world
  local tx, tz = floor(x + 0.5), floor(z + 0.5)
  if tx == p.x and tz == p.z then return end
  local cell = world:cell(p.map, tx, tz)
  if not cell then return end
  if S.fly then
    local was, now = Clifftop.at(p.x, p.z) ~= nil, Clifftop.at(tx, tz) ~= nil
    if was ~= now then
      border(S, S.fly, was and cell.map or p.map, was, now)
    end
  end
  p.x, p.z = tx, tz
  if cell.map ~= p.map then
    cross(game, cell.map)
    unlock(game)
  end
end

-- May a flight go to (x, z)? The edge of the map is as solid in the air as on
-- the ground, and so is the Story-progress block: a map that the story hasn't
-- opened, or the far side of a roadblock on this one.
local function open(game, S, x, z)
  if Open.beyond(game.player.map, x, z) then return false, "edge" end
  local p = game.player
  local tx, tz = floor(x + 0.5), floor(z + 0.5)
  if tx == p.x and tz == p.z then return true end
  local cell = game.world:cell(p.map, tx, tz)
  if not cell then return false, "edge" end
  if cell.map ~= p.map and not Maps.all[cell.map].fly then return false, "edge" end
  if not S.story then return true end
  if cell.map ~= p.map then
    local ok, why = S.story:map(cell.map)
    if not ok then return false, why end
  end
  local held = S.story:held(cell.map, tx, tz)
  -- (past one already, however that came about: the way back is free)
  if held and S.story:held(p.map, p.x, p.z) ~= true then return false, held == true and "story" or "wait" end
  return true
end

local told = {
  edge = "You can't fly any farther this way.",
  story = "Story-progress block",
  bike = "That's Cycling Road. You can't land there without a Bicycle.",
  surf = "There is no one to Surf on here.",
}

local function tell(game, S, why)
  if not told[why] then return end
  if S.told == why and game.time < (S.toldAt or 0) + 3 then return end
  S.told, S.toldAt = why, game.time
  say(game, told[why])
end

A.tell = tell

function Flight:update(game, dt)
  local S = state(game)
  local f = S.fly
  if f ~= self then game.motion = nil return end
  local p, k = game.player, dt * 60
  game.itemKey, game.route, game.lowerTap, game.buffer = nil, nil, nil, nil
  if S.story then S.story:update((f.phase == "rise" or f.asked) and 0.008 or nil) end
  if f.asked then
    f.asked = nil
    A.land(game)
  end
  local ground = game.world:height(p.map, f.x, f.z)
  local hx, hz
  if f.phase == "air" then hx, hz = heading({ dir = f.dir }) end
  if f.phase == "rise" then
    f.time = f.time + k
    if f.time >= A.RISE then f.phase = "air" end
  end
  if f.dip then
    f.dip = f.dip + k
    if f.dip >= A.DIP then f.dip = nil end
  end
  -- (a direction on the way down: on again after all)
  if f.phase == "land" then
    local mx, mz = heading({ dir = f.dir })
    if mx and (mx ~= 0 or mz ~= 0) then f.phase, f.to, f.how, f.perch = "air", nil, nil, nil end
  end
  if f.phase == "land" then
    f.y = max(f.to, f.y - 2.6 * k)
    if f.y <= f.to then return A.touch(game, S, f) end
    f.below = S.surface:heightAt(p.map, f.x, f.z) or f.to
    if f.below > f.y then f.below = f.to end
    return
  end
  if hx then
    f.dir = Core.quantise(hx, hz, f.dir)
    local way = Surface.PACE * k * Core.mountFactor(V.option("truePace", false) == true)
    local x, z = f.x + hx * way, f.z + hz * way
    local ok, why = open(game, S, x, z)
    if not ok then
      if why ~= "wait" then tell(game, S, why) else S.story:update(0.008) end
      -- along the edge, if one way is still free
      if open(game, S, x, f.z) then z = f.z elseif open(game, S, f.x, z) then x = f.x else x, z = f.x, f.z end
    end
    f.x, f.z = x, z
    follow(game, S, x, z)
    p.dir = f.dir
  end
  S.surface:fly(f, p.map, f.x, f.z, hx or 0, hz or 0, ground, A.CRUISE, k)
  f.below = S.surface:heightAt(p.map, f.x, f.z) or ground
  p.y = ground
end

-- The game's own answer to FLY, but for what it says of the forests, and with
-- the Badge if a mod says that it takes none (lib/hm)
local check
function check(game, inner)
  local p = game.player
  if not (p.badgeSet and p.badgeSet["4"]) and V.require("hm").free("FLY") then
    local set = p.badgeSet
    p.badgeSet = setmetatable({ ["4"] = true }, { __index = set })
    local ok, why = pcall(check, game, inner)
    p.badgeSet = set
    if not ok then error(why, 0) end
    return why
  end
  local row = A.FORESTS[game.player.map] and Maps[game.player.map]
  if not row or row.fly then return inner(game) end
  row.fly = true
  local ok, why = pcall(inner, game)
  row.fly = false
  if not ok then error(why, 0) end
  return why
end

-- Why there is no free flight now, as the party menu says it, or nil
function A.refusal(game)
  return check(game, A.native.check or MenuMoves.field(A.FLY).check)
end

-- What the story has opened, as seen from there
local function storyLook(game, S, from)
  if from and Open.here(game.world, from.map, from.x, from.z) then from = A.real(game, S) end
  -- (what the last flight found out still holds, if nothing has happened since)
  local can = { BICYCLE = bicycle(game) }
  for name in pairs(Fields.NUMBER) do can[name] = Fields.usable(game, name) end
  local mark = Story.mark(game, can)
  local last = S.known
  if last and last.mark == mark and last.game == game and from and last:tile(from.map, from.x, from.z) == true then S.story = last
  else
    S.story = Story.new(game, A.been(), { can = function(name) return can[name] end, bicycle = can.BICYCLE })
    S.story.from, S.story.mark, S.known = from, mark, S.story
  end
end

-- On the new land, and beside it: is the place a step leads to open yet?
function A.border(game, S)
  local p, world = game.player, game.world
  local near = Open.here(world, p.map, p.x, p.z)
  for _, d in pairs(steps) do near = near or Story.outdoor(p.map) and Open.here(world, p.map, p.x + d[1], p.z + d[2]) end
  if not near then S.beside = nil return end
  S.beside = true
  if not S.story then storyLook(game, S, { map = p.map, x = p.x, z = p.z, y = p.y }) end
  S.story:update(0.003)
end
function A.stepped(before)
  return function(world, map, x, z, dir, ...)
    local dest, why, other = before(world, map, x, z, dir, ...)
    local p = world.player
    if not dest or Open.hidden > 0 or not p or map ~= p.map or abs(x - p.x) > 1 or abs(z - p.z) > 1 or dest.warp then return dest, why, other end
    local from, to = Open.here(world, map, x, z), Open.here(world, dest.map, dest.x, dest.z)
    if not from and not to or from and to and from.map == to.map then return dest, why, other end
    local S = A.running and state(A.running)
    if not S or not S.story then return nil end
    local ok, reason = S.story:tile(dest.map, dest.x, dest.z)
    if ok then return dest, why, other end
    S.barred = { dir = dir, why = reason, time = A.running.time }
    return nil
  end
end

function A.takeoff(game, slot)
  local S = state(game)
  local p = game.player
  local mon = p.party[slot]
  if S.fly or not mon or not A.canFly(mon, game) or A.refusal(game) then return false end
  if game.motion or game.events.thread then return false end
  local x, z, y
  if S.perch then x, z, y = S.perch.x, S.perch.z, S.perch.y
  else
    local b = S.body
    if b and abs(b.x - p.x) <= 0.5 and abs(b.z - p.z) <= 0.5 then x, z = b.x, b.z else x, z = p.x, p.z end
    y = p.y or game.world:height(p.map, x, z)
  end
  -- what the story is asked from: the last real ground
  local from = S.perch and S.perch.ground or { map = p.map, x = p.x, z = p.z, y = p.y }
  if S.perch and not S.perch.ground then from = nil end
  if not S.story or S.perch == nil then storyLook(game, S, from) end
  if p.travel then
    p.travel, p.song, game.bike = nil, nil, nil
    Travel.music(game, true, 60)
  end
  unlock(game)
  game.follower, game.release = nil, nil
  Movement.follow(p, nil)
  S.perch, S.mate, S.ride, S.body, S.steps = nil, nil, nil, nil, nil
  S.fly = setmetatable({ phase = "rise", time = 0, x = x, z = z, y = y, dir = p.dir, mon = mon, slot = slot, below = y }, Flight)
  game.motion = S.fly
  Sound.cry(game, mon)
  emit("takeoff", { species = mon.species, level = mon.level, mon = mon })
  return true
end

-- Down, if there is somewhere to come down
function A.land(game)
  local S = state(game)
  local f, p = S.fly, game.player
  if not f or f.phase ~= "air" then return false end
  local how, y, perch = S.landing:at(p.map, f.x, f.z, { bike = bicycle(game), surf = surfer(game) ~= nil })
  local why = not how and y
  if how and not perch and S.story then
    local ok, reason = S.story:tile(p.map, floor(f.x + 0.5), floor(f.z + 0.5))
    if not ok then how, why = nil, reason end
  end
  if not how then
    if why == "wait" then f.asked = true return false end
    game:effect("bump")
    f.dip = f.dip or 0
    tell(game, S, why)
    return false
  end
  f.phase, f.to, f.how, f.perch = "land", y, how, perch
  return true
end

-- A on a roof, on what else stands about and on a rock's tip: off again, on
-- whoever brought the player up, or on the first who can. A clifftop is ground
-- like any other.
function A.off(game)
  local S = state(game)
  local kind = S.perch and S.perch.kind
  if not kind or kind == "pit" or kind == "top" or V.option("flight", true) == false then return false end
  if S.perch.slot and A.takeoff(game, S.perch.slot) then return true end
  for slot, mon in ipairs(game.player.party) do
    if A.canFly(mon, game) and A.takeoff(game, slot) then return true end
  end
  return false
end

-- The nearest ordinary ground: where a game saved up here goes on
function A.ground(game, S, x, z)
  local p = game.player
  local tx, tz = floor(x + 0.5), floor(z + 0.5)
  -- (up on the clifftop between Johto and Kanto: at the foot of it, on its own map)
  if Clifftop.at(tx, tz) then tz = Clifftop.SOUTH.z end
  local can = { bike = false, surf = false }
  for r = 1, 24 do
    for j = -r, r do
      for i = -r, r do
        if max(abs(i), abs(j)) == r then
          local cell = game.world:cell(p.map, tx + i, tz + j)
          if cell and cell.map == p.map and (not S.story or S.story:tile(p.map, tx + i, tz + j)) then
            local how, y, perch = S.landing:at(p.map, tx + i, tz + j, can)
            if how == "foot" and not perch then return { map = p.map, x = tx + i, z = tz + j, y = y } end
          end
        end
      end
    end
  end
end

function A.touch(game, S, f)
  local p = game.player
  S.fly, game.motion = nil, nil
  p.dir = f.dir
  game.matTime = game.time
  if f.perch then
    local kind = S.surface:pit(p.map, f.x, f.z) and "pit" or f.perch
    S.perch = { kind = kind, x = f.x, z = f.z, y = f.to, mon = f.mon, slot = f.slot }
    S.perch.ground = A.ground(game, S, f.x, f.z)
    p.y = f.to
    -- (nothing of the ground below reaches up here)
    game.events.checkFrame = nil
    A.company(game, S)
  else
    p.x, p.z = floor(f.x + 0.5), floor(f.z + 0.5)
    p.y = p.y and game.world:height(p.map, p.x, p.z, f.to) or p.y
    S.body = { x = f.x, z = f.z }
    S.map, S.story = p.map, nil
    if f.how == "bike" then
      p.travel, p.song = "bike", not game.audio.radio and Travel.song or nil
      game.bike = nil
      lock(game)
      Travel.music(game, true, 60)
    elseif f.how == "surf" then
      p.travel, p.song = "surf", nil
      S.swimmer = surfer(game)
      Travel.music(game, true, 60)
    else game.release, game.comeOut = true, p.dir end
    -- (a landing sets nothing off: a scene waits for the player to walk into it)
    game:effect(1606)
  end
  emit("landed", { reason = f.perch and "perched" or "landed", x = p.x, y = p.z, species = f.mon.species, perch = f.perch, mon = f.mon, how = f.how })
end

-- ------- up on a roof -----------------------------------------------------------------

function A.stroll(game, S, dt)
  local p, at = game.player, S.perch
  local hx, hz = heading(p)
  S.moving = false
  if not hx then return end
  p.dir = Core.quantise(hx, hz, p.dir)
  local runs = p.shoes and (Input:isDown("b") or p.run)
  local way = dt * (S.ride and Core.RIDE_TILES * mounted()
    or Movement.rate / 8 * (runs and 2 or A.PERCH_PACE) * slower(runs and 8 or 16, true))
  local x, z = at.x, at.z
  local function go(a, b)
    -- (a range runs on into the next map: not into one that the story hasn't opened)
    local cell = game.world:cell(p.map, floor(a + 0.5), floor(b + 0.5))
    if cell and cell.map ~= p.map then
      if not S.story then storyLook(game, S, at.ground) end
      S.story:update(0.02)
      local ok, why = S.story:map(cell.map)
      if not ok then
        if why ~= "wait" then tell(game, S, why) end
        return nil
      end
    end
    local y = S.surface:step(p.map, at.x, at.z, a, b)
    if y then at.x, at.z, at.y = a, b, y return y end
    return at.kind == "pit" and A.climbOut(game, S, a, b)
  end
  -- straight on, or along the edge
  if not go(x + hx * way, z + hz * way) then
    if hx ~= 0 then go(x + hx * way, z) end
    if hz ~= 0 then go(at.x, z + hz * way) end
  end
  if not S.perch then return end
  local moved = math.sqrt((at.x - x) ^ 2 + (at.z - z) ^ 2)
  S.moving, S.way = moved > 0.002, (S.way or 0) + moved
  if S.moving then
    follow(game, S, at.x, at.z)
    p.y = at.y
    remember(S, at.x, at.z, at.y)
    game.events.checkFrame = nil
  end
end

-- ------- riding the partner --------------------------------------------------------------

function A.ride(game, slot)
  local S = state(game)
  local p = game.player
  local mon = p.party[slot]
  if S.fly or p.travel or not A.carries(mon, "ride") then return false end
  S.ride, S.mate = { mon = mon, slot = slot }, nil
  game.follower = nil
  Sound.cry(game, mon)
  return true
end

function A.dismount(game)
  local S = state(game)
  if not S.ride then return end
  S.ride = nil
  if S.perch then A.company(game, S) else game.release, game.comeOut = true, game.player.dir end
end

-- Where one can ride: under the sky, in caves, and in the buildings that let
-- Pokemon in (lib/places)
function A.rideable(map)
  local row = Maps.all[map]
  if not row then return false end
  return outdoors(map) or row.kind == 3 or Places.friendlyName((tostring(row.name):gsub("é", "e")))
end

-- Talking to it up on a roof, where the game doesn't know of it
function A.chat(game, S)
  local at, m = S.perch, S.mate
  if Wilds.talk(game) then return end
  game.follower = { x = floor(m.x + 0.5), z = floor(m.z + 0.5), y = at.y, dir = m.dir }
  if Follower.talk(game) then return end
  game.follower = nil
  local rows = A.offers(game)
  if rows[1] then A.ask(game, rows) end
end

-- ------- asking ---------------------------------------------------------------------------

local function ask(game, rows, done)
  local items = { buttons = true }
  for i, row in ipairs(rows) do items[i] = { text = row[1], value = i } end
  game.buffer = nil
  game.list = { items = items, cursor = 1, left = 168, top = 96, done = function(value)
    local row = rows[value]
    if row and row[2] then row[2]() end
    if done then done(row) end
  end }
end
A.ask = ask

-- what the partner offers after its own talk
function A.offers(game)
  local slot = Roster.first(game.player)
  local mon = slot and game.player.party[slot]
  local rows = mon and A.offersOf(game, mon, slot) or {}
  if rows[1] then rows[#rows + 1] = { "NOTHING" } end
  return rows
end
function A.offersOf(game, mon, slot)
  local S = state(game)
  local p = game.player
  local rows = {}
  if S.fly or p.travel then return rows end
  if V.option("flight", true) ~= false and A.canFly(mon, game) and not A.refusal(game) then
    rows[#rows + 1] = { "FLY", function() A.takeoff(game, slot) end }
  end
  if not S.ride and A.carries(mon, "ride") and A.rideable(p.map) then
    rows[#rows + 1] = { "RIDE", function() A.ride(game, slot) end }
  end
  return rows
end

-- ------- one press to take off or land -----------------------------------------------------------

-- The first in the party that can fly the player
function A.firstFlier(game)
  for slot, mon in ipairs(game.player and game.player.party or {}) do if A.canFly(mon, game) then return mon, slot end end
end

-- The press (Kanto Gear's app, another mod). It may come at any time of a
-- frame, so the field sees to it next. True when it was taken.
function A.quick()
  local S = A.state
  if not (S and S.game and S.game.player and S.game.world) then return false end
  if S.fly then
    if S.fly.phase ~= "air" or not S.game:roaming() then return false end
  elseif V.option("flight", true) == false then return false end
  S.asked = S.game.time
  return true
end

local function quickFrame(game, S)
  local at = S.asked
  if not at then return end
  if game.time - at > A.QUICK_WAIT or game.time < at then S.asked = nil return end
  if not game:roaming() then return end
  if S.fly then
    S.asked = nil
    A.land(game)
    return
  end
  if game.motion then return end
  S.asked = nil
  local _, slot = A.firstFlier(game)
  if not slot then return say(game, "Nobody in your party can fly you!") end
  local why = A.refusal(game)
  if why then return game:say(game.dialogue:message(300, why, { game.player.name })) end
  A.takeoff(game, slot)
end

-- ------- a menu in the air ------------------------------------------------------------------------

-- The flight hovers while a menu, a message or the rod is out: the game sees
-- nobody busy, and everything of its own works as on the ground.
local function hover(game, S)
  S.frameScene, game.events.checkFrame = game.events.checkFrame, nil
  game.motion = nil
end
local function onAgain(game, S)
  if not S.fly or game.motion or not game:roaming() then return end
  if S.frameScene then game.events.checkFrame, S.frameScene = S.frameScene, nil end
  game.motion = S.fly
end

-- ------- in place of the game's own ----------------------------------------------------------

A.native = {}
local function wrap(owner, name, make)
  local before = owner[name]
  if type(before) ~= "function" then return end
  if A.native[name] == nil then A.native[name] = before end
  owner[name] = make(before)
  A.undo[#A.undo + 1] = function() owner[name] = before end
end

-- Another mod's own screen or message up (the engine's DSScreens; not in the
-- oldest engine that runs this game): the game stands still under it, and so
-- do you
local hasScreens, Screens = pcall(require, "src.mods.DSScreens")
local function screenUp(game)
  return hasScreens and type(Screens) == "table" and type(Screens.isOpen) == "function" and Screens.isOpen(game) or false
end

local function S_ready(game) return game.player ~= nil and game.world ~= nil and game.events ~= nil end

-- The game writes no save for a place that is none of its own ("the save can't be continued
-- at..."): up on something or out on the new land, its own part of the save has the last ground
-- of its own, and this mod's part the very place. A.restand goes on there.
local function own(game)
  local S, p = state(game), game.player
  if Open.here(game.world, p.map, p.x, p.z) then return A.real(game, S) end
  local up = S.perch
  if not up then return nil end
  -- (up on the track, and no ground beside it)
  return up.ground or Open.here(game.world, p.map, up.x, up.z) and A.real(game, S) or nil
end
local function onGround(game, at, fn)
  if not at then return fn() end
  local p = game.player
  local was = { p.map, p.x, p.z, p.y, p.travel, p.song }
  p.map, p.x, p.z, p.travel, p.song = at.map, at.x, at.z, at.travel, nil
  -- (nor is one up on anything there: the game asks whether that place can be stood on)
  local S = state(game)
  local perch = S.perch
  S.perch = nil
  p.y = game.world:height(at.map, at.x, at.z)
  local ok, a, b, c = pcall(fn)
  S.perch = perch
  p.map, p.x, p.z, p.y, p.travel, p.song = was[1], was[2], was[3], was[4], was[5], was[6]
  if not ok then error(a, 0) end
  return a, b, c
end

-- A game loaded that was saved up on something: back up there, if one still can
function A.restand(game)
  local S, p, save = state(game), game.player, V.mod.save
  local up = save and save.get and save:get("up")
  local g = type(up) == "table" and up.ground
  if not (g and p and p.map == g.map and p.x == g.x and p.z == g.z) or S.fly or S.perch then return false end
  -- (the last place of the game's own, for the story)
  if up.open then S.real = { map = g.map, x = g.x, z = g.z, y = p.y, travel = g.travel } end
  if up.open and not up.perch then
    local tile = Open.here(game.world, up.map, up.x, up.z) and game.world:tile(up.map, up.x, up.z)
    if not tile or tile >= 0x8000 then return false end
    p.map, p.x, p.z, p.dir = up.map, up.x, up.z, up.dir or p.dir
    p.y = game.world:height(p.map, p.x, p.z)
    p.travel, p.song = up.travel, nil
    if up.travel == "surf" then S.swimmer = surfer(game) end
    Travel.music(game, true, 60)
    S.map, S.body, S.steps = p.map, nil, nil
    game.events.checkFrame, game.follower = nil, nil
    if not up.travel then game.release, game.comeOut = true, p.dir end
    return true
  end
  local kind, y = S.surface:standAt(up.map, up.x, up.z)
  if not kind then return false end
  p.map, p.x, p.z, p.y, p.dir = up.map, floor(up.x + 0.5), floor(up.z + 0.5), y, up.dir or p.dir
  S.perch = { kind = S.surface:pit(up.map, up.x, up.z) and "pit" or kind, x = up.x, z = up.z, y = y,
    ground = { map = g.map, x = g.x, z = g.z, y = game.world:height(g.map, g.x, g.z) } }
  S.map, S.body, S.stoodOn = p.map, nil, p.map
  game.events.checkFrame = nil
  -- (the ground beside it, as after landing there)
  if up.open then S.perch.ground = A.ground(game, S, up.x, up.z) or S.perch.ground end
  A.company(game, S)
  return true
end

function A.install()
  -- (a second launch in the same run: what the first one left comes off first)
  local left = rawget(Game4, "freeRoamUndo")
  if type(left) == "function" then left() end
  A.undo = {}
  Wilds.start(A)
  rawset(Game4, "freeRoamUndo", A.remove)
  wrap(Game4, "walk", function(walk)
    return function(game, dir, coasting, how)
      local S = state(game)
      if S.own then return walk(game, dir, coasting, how) end
      if S.perch or S.fly then return end
      if A.free(game) and not coasting and not how and not game.route then return end
      return walk(game, dir, coasting, how)
    end
  end)
  wrap(Game4, "step", function(step)
    return function(game, dt)
      if screenUp(game) then
        state(game).moving = false
        return step(game, dt)
      end
      if S_ready(game) then
        local S = state(game)
        -- (something of the game's own has the player: a warp, its own Fly)
        if S.fly and game.motion and game.motion ~= S.fly then S.fly = nil end
        onAgain(game, S)
      end
      step(game, dt)
      if not game.player or not game.world then return end
      local S = state(game)
      if not game.events then return end
      if screenUp(game) then S.moving = false return end
      V.try("wilds_ds.frame", Wilds.frame, game)
      V.try("openland.prepare", Open.prepare, game)
      quickFrame(game, S)
      emit("frame", dt)
      if S.fly then return end
      if S.perch and game.follower and not game.follower.talking then game.follower = nil end
      if S.ride and (game.player.travel or not A.carries(S.ride.mon, "ride")
        or not A.rideable(game.player.map)) then A.dismount(game) end
      if S.ride then game.follower = nil end
      if game.motion or not game:roaming() then S.moving = false return end
      if not S.perch then
        stand(game, S)
        A.real(game, S)
        V.try("openland.border", A.border, game, S)
      end
      if S.perch then A.stroll(game, S, dt)
      elseif A.free(game) and not game.route then A.walk(game, S, dt)
      else
        S.moving = false
        -- (FREE ROAM off: the player and the partner both on their tiles again)
        if V.option("enabled", true) == false then S.body, S.steps = nil, nil end
      end
    end
  end)
  wrap(Game4, "action", function(action)
    return function(game, key)
      local S = state(game)
      if S.fly and game.motion == S.fly then
        -- (B, as in every other game; START, the menu)
        if key == "x" then A.land(game)
        elseif key == "escape" and S.fly.phase == "air" then
          hover(game, S)
          return action(game, key)
        end
        return
      end
      if game.player and game.world and game:roaming() then
        if S.perch and key == "z" then
          if A.facesMate(game, S) then return A.chat(game, S) end
          return A.off(game)
        end
        if S.ride and key == "x" then return A.dismount(game) end
        -- (which way to look is for the walk to say, on a roof as well)
        if S.perch and steps[key] then return end
      end
      return action(game, key)
    end
  end)
  -- a door, a blackout, a loaded game: the player is wherever the game put them
  wrap(Game4, "place", function(place)
    return function(game, ...)
      local S = state(game)
      S.fly, S.perch, S.mate, S.body, S.steps, S.story, S.frameScene = nil, nil, nil, nil, nil, nil, nil
      A.running = game
      return place(game, ...)
    end
  end)
  if V.mod.events and V.mod.events.on then
    pcall(V.mod.events.on, V.mod.events, "save.loaded", function()
      local game = A.running
      if game then V.try("restand", A.restand, game) end
    end)
  end
  wrap(Game4, "cast", function(cast)
    return function(game)
      local list = cast(game)
      if game.world then V.try("pose", A.pose, game, list) end
      return list
    end
  end)
  wrap(Game4, "write", function(write)
    return function(game, ...)
      if state(game).fly then return false, "The player is in the air.", true end
      local list = { ... }
      local at, save, ground = state(game).perch, V.mod.save, own(game)
      if save and save.set then
        local p = game.player
        save:set("up", ground and { open = Open.here(game.world, p.map, at and at.x or p.x, at and at.z or p.z) and true or nil, perch = at and true or nil,
          map = p.map, x = at and at.x or p.x, z = at and at.z or p.z, dir = p.dir,
          travel = not at and p.travel ~= "bike" and p.travel or nil,
          ground = { map = ground.map, x = ground.x, z = ground.z, travel = ground.travel } } or false)
      end
      local ok, why, more = onGround(game, ground, function() return write(game, unpack(list)) end)
      if at and ok ~= false then emit("savedUp", at) end
      return ok, why, more
    end
  end)
  wrap(Scene, "height", A.height)
  -- the clifftop between Johto and Kanto
  wrap(World, "renderCell", function(renderCell) return Clifftop.renderCell(renderCell, Maps.all) end)
  wrap(Scene, "land", Clifftop.land)
  -- ...and all the other land no map uses
  wrap(World, "renderCell", function(renderCell) return Open.renderCell(renderCell, Maps.all) end)
  wrap(Scene, "land", Open.land)
  -- (and a bank of fog where all that ends)
  V.try("border.install", V.require("border").install, wrap, Open.edge)
  V.try("spawns.install", V.require("spawns_ds").install, function() return Open.game end)
  wrap(World, "step", A.stepped)
  -- the partner's talk goes on to what it can do
  wrap(Follower, "talk", function(talk)
    return function(game)
      local started = talk(game)
      local events = game.events
      if started and events.thread and not events.finished then
        events.finished = function()
          local rows = A.offers(game)
          if rows[1] then ask(game, rows) end
        end
      end
      return started
    end
  end)
  -- the field moves of the party menu: from the Bag as well, and up in the air
  -- or on a roof only what has nothing to do with the ground
  wrap(MenuMoves, "of", function(of)
    return function(record)
      local own, game = of(record), A.state and A.state.game
      if not game or not game.player or not game.world or record.egg then return own end
      local S = state(game)
      return V.try("fieldmoves", Fields.rows, game, record, own, (S.fly or S.perch) ~= nil) or own
    end
  end)
  -- who answers at the water, a tree or a rock
  wrap(DSWorld, "moveUser", function(moveUser)
    return function(game, move, vanilla)
      game = game or A.state and A.state.game
      local mon = moveUser(game, move, vanilla)
      if not game or not game.player then return mon end
      if mon then return mon end
      return (Fields.user(game, move))
    end
  end)
  -- the one that swims is the one that was asked
  wrap(Travel, "board", function(board)
    return function(game, slot)
      state(game).swimmer = game.player.party[slot + 1]
      return board(game, slot)
    end
  end)
  -- no Bicycle, no Honey in the air or on a roof
  wrap(Travel, "refusal", function(refusal)
    return function(game)
      local S = state(game)
      if S.fly or S.perch then return 40, 37 end
      return refusal(game)
    end
  end)
  local function groundOnly(owner)
    wrap(owner, "start", function(start)
      return function(game, slot, ...)
        local S = state(game)
        if owner == Fly then
          -- (the game's own Fly takes the player along from wherever they are)
          S.fly, S.perch, S.mate, S.ride, S.body, S.steps = nil, nil, nil, nil, nil, nil
          emit("fly", { map = (...) })
        elseif S.fly or S.perch then
          if not slot then Inventory.add(game.player, 94, 1) end
          return say(game, "It wouldn't reach the ground from up here.")
        end
        return start(game, slot, ...)
      end
    end)
  end
  groundOnly(SweetScent)
  groundOnly(Fly)
  -- FLY in the party menu: over the land, or the game's own way
  local field = MenuMoves.field(A.FLY)
  wrap(field, "check", function(inner)
    return function(game)
      if V.option("flight", true) == false then return inner(game) end
      return check(game, inner)
    end
  end)
  wrap(field, "use", function(use)
    return function(game, slot, menu)
      local forest = A.FORESTS[game.player.map]
      if V.option("flight", true) == false or not A.canFly(game.player.party[slot], game) then
        if forest then game.menu, game.fieldPanel = nil, nil return say(game, "Its wings can't carry you out of here.") end
        return use(game, slot, menu)
      end
      -- (in the air already: the game's own way, over the town map)
      if state(game).fly then
        if forest then game.menu, game.fieldPanel = nil, nil return end
        return use(game, slot, menu)
      end
      game.menu, game.fieldPanel = nil, nil
      -- (the town map is no way out of a forest: there is only one thing to ask for)
      if forest then return A.takeoff(game, slot) end
      ask(game, {
        { "FLIGHT", function() A.takeoff(game, slot) end },
        { "MAP", function() use(game, slot, nil) end },
        { "CANCEL" },
      })
    end
  end)
end

function A.remove()
  Wilds.release()
  for i = #(A.undo or {}), 1, -1 do A.undo[i]() end
  A.undo, A.state = {}, nil
  if rawget(Game4, "freeRoamUndo") == A.remove then rawset(Game4, "freeRoamUndo", nil) end
end

return A
