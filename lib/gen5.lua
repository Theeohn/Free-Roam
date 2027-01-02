-- FREE ROAM / gen5: the arm for Black and White (1.9.91).
--
-- The same idea as lib/gen4: the game keeps thinking in steps, this keeps a body that
-- stands anywhere, and each time the body comes to another tile the game takes its own
-- step there, at once. Its walls, doors, grass, people, trainers and scenes are what they
-- always were.
--
-- Two kinds of places. Most are tiles, as anywhere. Castelia City, Skyarrow Bridge, Village
-- Bridge and Victory Road are walked along lines ("rails") that curve: there the game
-- counts how far along which line somebody is, and which lane. The body still is a point of
-- the world, and the line, distance and lane nearest to it are what the game is told.
--
--   S.body   x, y in tiles (a whole number the middle of one), on foot, the Bicycle, water
--   S.fly    in the air: x, y, and h in units (16 to a tile)
--   S.perch  on a roof, a clifftop, a rock: x, y, h. p (the game's own record) stays on the
--            nearest ordinary ground all the while, so that a save is a good one
--
-- What can be stood on is lib/surface_bw, how one may come down lib/landing_bw, what the
-- story has opened lib/story_bw, the land and the cities this mod adds lib/scenery_bw.

local V = ...
local A = {}

local Game5 = require("src.core.Game5")
local Input = require("src.core.Input")
local Field = require("src.core.game5.Field")
local Scene = require("src.core.game5.field.Scene")
local Rails = require("src.core.game5.field.Rails")
local RailData = require("src.core.game5.field.RailData")
local RailCamera = require("src.core.game5.field.RailCamera")
local Forest = require("src.core.game5.field.Forest")
local FieldMoves = require("src.core.game5.field.Moves")
local Fishing = require("src.core.game5.field.Fishing")
local GameRide = require("src.core.game5.field.Ride")
local Winter = require("src.core.game5.field.Winter")
local Story5 = require("src.core.game5.Story")
local Services = require("src.core.game5.Services")
local Lifecycle = require("src.core.game5.Lifecycle")
local Species = require("src.core.game5.Species")
local hasScreens, Screens = pcall(require, "src.mods.DSScreens")

local Core = V.require("core")
local Surface = V.require("surface_bw")
local Landing = V.require("landing_bw")
local Size = V.require("size")
V.flightArm = A
local Ride = V.require("mount_ds")
local Fields = V.require("fieldmoves_bw")
local Places = V.require("places")
local Wilds = V.require("wilds_ds")
local Story = V.require("story_bw")
local Scenery = V.require("scenery_bw")
local Spawns = V.require("spawns_bw")

local floor, abs, min, max, sqrt, huge = math.floor, math.abs, math.min, math.max, math.sqrt, math.huge
local steps = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

A.CRUISE = 80             -- units above the ground a flight keeps where nothing is in the way
A.RISE = 20               -- 60ths of a second to take off, straight up
A.PERCH_PACE = 1
A.QUICK_WAIT = 0.75
A.DIP = 16
A.BANK = 70               -- units: a bank no higher than this is stepped off, into water or out
A.LEDGE = 64              -- units: a ledge of this mod's own land that is stepped up or down on foot
A.FLY, A.SURF = 19, 57
A.native = {}
A.state = nil

local function idle(game) return { game = game } end
local function state(game)
  if not A.state or A.state.game ~= game then
    A.state = idle(game)
    -- (the save is read on the title screen already, before there is a state)
    if A.waking then A.state.waking, A.waking = 6, nil end
  end
  local S = A.state
  if game.field and S.field ~= game.field then
    S.field = game.field
    S.surface = Surface.new(game.field)
    S.landing = Landing.new(game.field, S.surface)
    S.body, S.fly, S.perch, S.ride, S.steps, S.mate = nil, nil, nil, nil, nil, nil
  end
  return S
end
A.of = state

local function roaming(game)
  return game.background == "field" and game.mode == "field" and not game.script and not game.battleStart
    and game.player ~= nil and game.player.royal == nil and not (game.menu and game.menu.recomp) and not game.cruise and not game.castleDemo
end
A.roaming = roaming

local function zone(game, map) return game.field:zone(map or game.player.map) end
-- under the open sky: wherever the game has nobody indoors
local function outdoors(game, map)
  local z = zone(game, map)
  return z ~= nil and not z.indoor
end
A.outdoors = outdoors

local function say(game, text) game:notice(text) end

-- ------- Pokemon ----------------------------------------------------------------------------

-- The rest of this mod reads a Pokemon as the older games have it
local stands = setmetatable({}, { __mode = "k" })
function A.stand(mon)
  if type(mon) ~= "table" then return nil end
  if mon.freeRoamOf then return mon end
  local s = stands[mon]
  if not s then
    s = setmetatable({ freeRoamOf = mon }, { __index = function(_, k) if k == "species" then return mon.id end return mon[k] end })
    stands[mon] = s
  end
  return s
end
function A.record(mon) return type(mon) == "table" and mon.freeRoamOf or mon end
function A.carries(mon, kind)
  mon = A.record(mon)
  if not mon or mon.egg or (mon.hp or 0) <= 0 then return false end
  return (Size.carries(A.stand(mon), kind))
end
function A.national(mon)
  local id = A.record(mon).id
  local ok, n = pcall(Species.national, id)
  return ok and tonumber(n) or id
end
function A.speciesId(mon) return "#" .. tostring(A.record(mon).id) end
function A.shiny(mon)
  mon = A.record(mon)
  local game = A.state and A.state.game
  if mon.shiny ~= nil then return mon.shiny == true end
  local ok, yes = pcall(function()
    local p = game.player
    return require("src.core.game5.Identity").sparkles((mon.otSecret or p.secretId or 0) * 65536 + (mon.otId or p.trainerId or 0), mon.pid)
  end)
  return ok and yes == true
end
Ride.answers(A)

function A.canFly(mon, game)
  game = game or A.state and A.state.game
  mon = A.record(mon)
  return A.carries(mon, "fly") and game ~= nil and Fields.can(game, mon, A.FLY) and A.art(game, mon) or false
end
-- Is there a picture of it from every side? (Black and White have none of their own: that
-- takes Wilds of Hoenn, as in the older games)
local drawn = setmetatable({}, { __mode = "k" })
function A.art(game, mon)
  local key = tostring(mon.id) .. "/" .. tostring(mon.form or 0) .. "/" .. tostring(Wilds.active())
  local known = drawn[mon]
  if known and known.key == key and (known.yes or game.time < known.till) then return known.yes end
  local ok, art = pcall(V.require("mount").resolve, 5, game, A.stand(mon), nil)
  known = { key = key, yes = ok and art ~= nil, till = game.time + 2 }
  drawn[mon] = known
  return known.yes
end
local function surfer(game) return Fields.user(game, A.SURF) end
local cross, storyLook      -- (further down)

-- ------- places walked along lines ------------------------------------------------------------

local function railed(S, p) return S.surface:plan(p) end

-- A point of a line in the world: x, y in tiles, height in units
local function worldOf(data, rail, d, l)
  local x, h, z = RailData.point(data, rail, d, l)
  if x then return x - 0.5, z - 0.5, h * 16 end
end
-- ...and the other way: the distance and lane on a line nearest to (x, y), beginning at d, l
local function onLine(data, rail, d, l, x, y)
  local line = data.lines[rail]
  local half = floor(line.width / 2)
  for _ = 1, 5 do
    local px, py = worldOf(data, rail, d, l)
    if not px then return nil end
    local ex, ey = x - px, y - py
    if ex * ex + ey * ey < 1e-6 then break end
    local s = d + 0.25 <= line.length and 0.25 or -0.25
    local r = l + 0.25 <= half and 0.25 or -0.25
    local ax, ay = worldOf(data, rail, d + s, l)
    local bx, by = worldOf(data, rail, d, l + r)
    if not (ax and bx) then return nil end
    ax, ay, bx, by = (ax - px) / s, (ay - py) / s, (bx - px) / r, (by - py) / r
    local det = ax * by - bx * ay
    if abs(det) < 1e-6 then return nil end
    d = max(0, min(line.length, d + (ex * by - bx * ey) / det))
    l = max(-half, min(half, l + (ax * ey - ex * ay) / det))
  end
  return d, l
end
A.onLine, A.worldOf = onLine, worldOf

-- The place of a line nearest to (x, y), at about height h: rail, distance, lane, height
function A.lineAt(S, p, x, y, h)
  local plan = railed(S, p)
  local data = plan and S.field:railData(p.map)
  if not data then return nil end
  local best, far
  local function try(rail, d, l)
    local line = rail and data.lines[rail]
    if not line then return end
    local nd, nl = onLine(data, rail, d, l, x, y)
    if not nd then return end
    local wx, wy, wh = worldOf(data, rail, nd, nl)
    local off = (wx - x) ^ 2 + (wy - y) ^ 2 + (h and ((wh - h) / 16) ^ 2 * 0.25 or 0)
    if not far or off < far - 1e-4 then far, best = off, { rail = rail, d = nd, l = nl, x = wx, y = wy, h = wh } end
  end
  if p.rail then try(p.rail, p.x, p.y) end
  for j = -1, 1 do
    for i = -1, 1 do
      local s = plan.spots[floor(x + 0.5) + i .. ":" .. floor(y + 0.5) + j]
      if s then try(s.rail, s.x, s.y) end
    end
  end
  return best, far
end

-- where the game has the player, in the world
function A.place(S, p)
  if p.rail ~= nil then
    local data = S.field:railData(p.map)
    local ok, x, y, h = pcall(worldOf, data, p.rail, p.x, p.y)
    if ok and x then return x, y, h end
  end
  local h = S.surface:floor(p, p.x, p.y, p.upper)
  return p.x, p.y, h
end

-- Which way the screen's right is in the world. (Only where lines curve does the camera turn)
local function axes(S, p)
  local view = S.field.scene and S.field.scene.view
  if not view or not (RailCamera.uses(p) or S.swing) then return 1, 0 end
  return view.rx or 1, view.rz or 0
end

A.axes = axes

-- Two maps don't always have the same north: Tubeline Bridge runs up and down in its own, and
-- across the land. The picture goes on as it was and comes round while one flies.
A.SWING = 50              -- 60ths of a second
local function swung(S, rx, rz)
  local w = S and S.swing
  if not w then return rx, rz end
  local now = math.atan2(rz, rx)
  w.by = w.by or (math.atan2(w[2], w[1]) - now + math.pi) % (2 * math.pi) - math.pi
  local t = min(1, w.time / A.SWING)
  local a = now + w.by * (1 - t * t * (3 - 2 * t))
  return math.cos(a), math.sin(a)
end

-- ------- drawing ---------------------------------------------------------------------------------

local clear
local function nothing()
  if not clear then
    clear = { image = love.graphics.newImage(love.image.newImageData(8, 8)), width = 8, height = 8, feet = 8 }
  end
  return clear
end

-- The player sitting, as the game has them on the water: a picture of each side, with its
-- pixels, as lib/mount_ds wants them
local seated = {}
local order = { up = 0, down = 1, left = 2, right = 3 }
function A.seated(game, facing)
  local scene, girl = game.field.scene, game.player.gender == "girl"
  if not scene then return nil end
  local key = (girl and "g" or "b") .. facing
  local s = seated[key]
  if s and s.scene == scene then return s end
  local ok, made = pcall(function()
    local img, flip = scene:sprite(girl and 11 or 8, facing, 0, order[facing])
    local w, h = img:getDimensions()
    local G = love.graphics
    local canvas = G.newCanvas(w, h, { dpiscale = 1 })
    G.push("all") G.reset() G.setCanvas(canvas) G.clear(0, 0, 0, 0)
    G.setBlendMode("replace", "premultiplied")
    G.draw(img, flip and w or 0, 0, 0, flip and -1 or 1, 1)
    G.pop()
    local data = canvas:newImageData()
    local pose = { scene = scene, rgba = data:getString(), width = w, height = h, feet = floor(h * 29 / 32 + 0.5) }
    pose.image = G.newImage(data)
    pose.image:setFilter("nearest", "nearest")
    data:release() canvas:release()
    return pose
  end)
  if not ok then V.warnOnce("gen5.seated", made) return nil end
  seated[key] = made
  return made
end

local poses = {}
local function carried(game, S, mon, mode, dir, clock, alone)
  local r = S.carrier
  if not r or r.mon ~= mon or r.mode ~= mode or r.species ~= mon.id or r.game ~= game then
    r = Ride.new(game, A.stand(mon), mode) or { failed = true }
    r.mon, r.mode, r.species, r.game = mon, mode, mon.id, game
    S.carrier = r
  end
  if r.failed then return nil end
  r.game = game
  local pose = Ride.picture(r, dir, clock, game.player.gender or "boy", function(facing)
    return not alone and A.seated(game, facing) or nil
  end)
  if not pose then r.failed = true return nil end
  -- (the scene stands a picture up by its width and height, however fine it is)
  local out = poses[mode] or {}
  poses[mode] = out
  local k = pose.scale or 1
  out.image, out.width, out.height, out.feet = pose.image, pose.width * k, pose.height * k, pose.feet * k
  return out, r
end

local function gait(way) return floor(way % 1 * 2) == 0 and 1 + floor(way) % 2 or 0 end

-- What carries the player this frame, as one picture, or nil
function A.mounted(game, S)
  local p = game.player
  if S.fly then return carried(game, S, S.fly.mon, "fly", S.fly.dir, floor(game.time * 60)) end
  if S.perch and S.perch.kind == "sea" then return A.swimming(game, S, true) end
  if S.ride and not p.cycling then
    local clock = S.moving and floor((S.way or 0) * 13.3) or Ride.STAND
    return carried(game, S, S.ride.mon, "ride", p.dir, clock)
  end
  if not S.perch and GameRide.floating(p) and p.services.surf == p.map then return A.swimming(game, S) end
end
function A.swimming(game, S, ours)
  -- (on water of this mod's own there is nothing else to show: the game knows of no water there)
  if not ours and V.option("surf", true) == false then return nil end
  local p, mon = game.player, S.swimmer
  local there = false
  for _, own in ipairs(p.party or {}) do if own == mon then there = true end end
  if not there or not Fields.can(game, mon, A.SURF) then mon = surfer(game) S.swimmer = mon end
  if not mon or not A.carries(mon, "surf") or not A.art(game, mon) then return nil end
  return carried(game, S, mon, "surf", p.dir, floor(game.time * 30))
end

-- somebody of the party carries the player over the water (then nobody swims behind)
function A.swims(game, S)
  local p = game.player
  if S.perch or not GameRide.floating(p) or p.services.surf ~= p.map or p.services.dive then return false end
  return A.swimming(game, S) ~= nil
end

-- Where the hero is drawn this frame: x, y, and the height if it is ours to say
local function spot(S)
  local f = S.fly
  if f then return f.x, f.y, f.h - (f.dip and 6 * math.sin(math.pi * f.dip / A.DIP) or 0) end
  if S.perch then return S.perch.x, S.perch.y, S.perch.h end
  if S.body then return S.body.x, S.body.y end
end

-- How steeply the camera has to look down to see over what stands before the player. As in
-- the older games' 3D view: it only rises while something is in the way
local function look(game, S, x, y, h)
  local want = 0
  local p = game.player
  -- (as far as the camera is away: what is between it and the player)
  local view = S.field.scene and S.field.scene.view
  local far = view and view.inv and view.inv > 0 and 1 / view.inv / 16 or 24
  local rx, rz = axes(S, p)
  for n = 2, floor(min(48, far) * 2) do
    local d = n * 0.5
    local mx, my = x - rz * d, y + rx * d
    local top = S.surface:heightAt(p, mx, my)
    -- (a little to both sides of it as well, and over the feet)
    for side = -0.7, 0.7, 1.4 do
      local beside = n > 4 and S.surface:heightAt(p, mx + rx * side, my + rz * side)
      if beside and (not top or beside > top) then top = beside end
    end
    if top and n > 4 and top > h + 40 then top = top + 16 end
    if top and top > h + 6 then
      -- (over its top, or with the camera on this side of it)
      local a = math.atan((top - h) / (d * 16))
      a = min(a, d < far and math.acos(d / far) or 0)
      if a > want then want = a end
    end
  end
  return min(want, math.rad(78))
end

local framing = nil       -- while the scene is being drawn with the player where we have them
local FALL = { freeRoam = true }

function A.frameScene(draw)
  return function(scene, p, time, ox, oy, duration, motion)
    local S = A.state
    local game = S and S.game
    if not (game and game.player == p and game.field == scene.field) or scene.pass == "none" then
      return draw(scene, p, time, ox, oy, duration, motion)
    end
    local field = scene.field
    V.try("scenery.frame", Scenery.frame, S, p)
    local x, y, h = spot(S)
    if not x or motion and motion ~= S.quick and motion ~= S.hold then
      return draw(scene, p, time, ox, oy, duration, motion)
    end
    local was = { frame = p.frame, extent = field.extent, fall = field.fall, gate = field.gateCamera }
    if S.swing and not RailCamera.uses(p) then
      field.gateCamera = { map = p.map, axis = function() local rx, rz = swung(S, 1, 0) return rx, rz, 0 end,
        project = function(self, cx, cy)
          field.gateCamera = nil
          local ok, a, b, scale, s, c, inv, ground = pcall(field.camera, field, p, cx, cy)
          field.gateCamera = self
          if not ok then error(a, 0) end
          local rx, rz = swung(S, 1, 0)
          local shift = b - cy
          return a - rz * shift, cy + rx * shift, scale, s, c, inv, ground
        end }
    end
    framing = { S = S, x = x, y = y, h = h, extent = field.extent, pitch = nil, moving = S.moving }
    local onFoot = not p.cycling and not GameRide.floating(p)
    framing.pose = V.try("gen5.pose", A.mounted, game, S)
    if h or onFoot then p.frame = S.moving and not S.fly and gait(S.way or 0) + (S.fast and 12 or 0) or 0 end
    if h then
      local lens = field:preset(p)
      if RailCamera.uses(p) then
        -- (its own camera turns as the line does)
      else field.fall = FALL end
      -- (from high up more of the land is in sight)
      local base = S.surface:under(p, x, y) or 0
      local up = max(0, h - base)
      local e = field.extent or { x = 1, y = 1 }
      local k = 1 + up / (lens.ground * lens.sine) * 1.15
      if k > 1.02 then field.extent = { x = e.x * k, y = e.y * (k + up * lens.cosine / (lens.sine * 96 / (lens.scale * lens.sine))) } end
      local want = look(game, S, x, y, h)
      S.pitch = (S.pitch or 0) + (want - (S.pitch or 0)) * (want > (S.pitch or 0) and 0.18 or 0.08)
    else S.pitch = S.pitch and S.pitch > 0.01 and S.pitch * 0.85 or nil end
    framing.pitch = S.pitch
    local ok, err = pcall(draw, scene, p, time, h and 0 or p.rail == nil and x - p.x or 0, h and 0 or p.rail == nil and y - p.y or 0, duration or 0.27, nil)
    p.frame, field.extent, field.fall, field.gateCamera = was.frame, was.extent, was.fall, was.gate
    framing = nil
    if not ok then error(err, 0) end
  end
end

-- the camera's own pitch, no flatter than what has to be seen over
local function steeper(s, c, pitch)
  if not pitch then return s, c end
  local own = math.atan2(s, c)
  if pitch <= own then return s, c end
  return math.sin(pitch), math.cos(pitch)
end

-- ------- the walk ------------------------------------------------------------------------------------

-- Places whose floor is a puzzle of whole tiles: the Gyms of ice and dragons, the cannons, the
-- sand of the castle, the roller coaster's hall, lifts
local puzzle = { ["zone:114"] = true, ["zone:121"] = true, ["zone:108"] = true, ["zone:63"] = true, ["zone:97"] = true, ["zone:98"] = true,
  ["zone:137"] = true, ["zone:209"] = true, ["zone:211"] = true }

function A.free(game)
  if V.option("enabled", true) == false then return false end
  local p = game.player
  if not p or p.royal or puzzle[p.map] or p.upper or p.services and p.services.dive then return false end
  if game.unionRoom or game.field.sand then return false end
  local z = game.field:zone(p.map)
  return z ~= nil and not (z.id >= 158 and z.id <= 176 and z.indoor and game.field.sand) and not (z.id >= 338 and z.id <= 341)
end

local options = {}
local function heading(dir)
  options.analog, options.diagonals, options.facing = V.option("analog", true), V.option("diagonals", true), dir
  return Core.heading(Input, options)
end

-- What the game says of a tile next to the player's: nil (open), "wall", or the way in which
-- it has a step of its own there
local function barrier(game, S)
  local p, field, known = game.player, game.field, {}
  local function ask(from, x, y)
    local kind, _, upper = field:tile(from, x, y)
    if upper then return "own" end
    if kind == "floor" or kind == "grass" then return nil, kind end
    if type(kind) == "table" then return not kind.seamless and "own" or nil, kind end
    if kind == "end" then return "own" end
    if kind == "wall" and field:ledge(from, x, y) then return "own" end
    if kind == "stone" then return "own" end
    return "wall"
  end
  local from = setmetatable({}, { __index = p })
  return function(cx, cy)
    local dx, dy = cx - p.x, cy - p.y
    if dx == 0 and dy == 0 then return nil end
    local k = dx * 8 + dy
    if known[k] ~= nil then return known[k] or nil end
    local why = false
    if dx == 0 or dy == 0 then
      local dir = dx > 0 and "right" or dx < 0 and "left" or dy > 0 and "down" or "up"
      local is = ask(p, cx, cy)
      why = is == "own" and dir or is or false
    elseif abs(dx) == 1 and abs(dy) == 1 then
      local a, akind = ask(p, cx, p.y)
      local b, bkind = ask(p, p.x, cy)
      if a or b or type(akind) == "table" or type(bkind) == "table" then why = "wall"
      else
        from.x, from.y = cx, p.y
        local c, ckind = ask(from, cx, cy)
        if c or type(ckind) == "table" then why = "wall" end
      end
    else why = "wall" end
    known[k] = why
    return why or nil
  end
end

-- the game's own step, at once: it lands on the next tick, and everything a landing does is done
local function take(game, S, dir)
  local p = game.player
  local facing = p.dir
  S.own = true
  local ok, err = pcall(A.native.walk, game, dir)
  S.own = nil
  if not ok then error(err, 0) end
  local m = game.motion
  if not m then return game.script == nil and p.dir == dir end
  if m.ledge or m.victory or not m.x then S.body = nil return false end
  S.pace = m.duration
  m.x, m.y, m.from, m.elapsed = 0, 0, nil, m.duration
  S.quick = m
  p.dir = facing
  return true
end

local function runs(p) return not p.cycling and Input:isDown("b") end
local function mounted() return Core.mountFactor(V.option("truePace", false) == true) end
local function slower(frames, onFoot) return Core.footFactor(V.option("truePace", false) == true, onFoot, frames) end

-- seconds a tile takes, by how the player goes
local function paceOf(game, S)
  local p = game.player
  if S.ride and not p.cycling then return 1 / (Core.RIDE_TILES * mounted()) end
  if GameRide.floating(p) then return 1 / (Core.SURF_TILES * mounted()) end
  local frames = p.cycling and 4 or runs(p) and 8 or 16
  return frames / 60 / slower(p.cycling and 8 or frames, not p.cycling)
end

local function remember(S, x, y, h)
  local list = S.steps or {}
  local last = list[#list]
  if last and (last[1] - x) ^ 2 + (last[2] - y) ^ 2 > 4 then list = {} end
  if not last or (last[1] - x) ^ 2 + (last[2] - y) ^ 2 > 0.0004 then list[#list + 1] = { x, y, h } end
  if #list > 90 then table.remove(list, 1) end
  S.steps = list
end

-- May the player walk up onto something from here? (Stairs outside a house, a slide, the slopes of
-- Victory Road and the truck road of Skyarrow Bridge.)
function A.climb(game, S, x, y, nx, ny, h)
  local p = game.player
  local kind, to, it, o = S.surface:standAt(p, nx, ny)
  if not kind or abs(to - h) > Surface.JOIN then return false end
  -- (onto this mod's own land on foot, and onto its water while surfing)
  local own = Scenery.tile(p, S.field, nx, ny)
  if own == "land" or own == "water" then
    local floats = GameRide.floating(p)
    if (kind == "sea") ~= floats or p.cycling then return false end
    return A.onto(game, S, kind, nx, ny, to)
  end
  if kind == "sea" then return false end
  local z = zone(game)
  local rule = Surface.PLACES[z.id]
  local way = it and it.stairs
  if way then
    local wx, wy = (nx + 0.5) * 16, (ny + 0.5) * 16
    way = A.onStairs(S, p, it, o, nx, ny)
  end
  if not way and not (rule and rule.top) then return false end
  S.perch = { kind = way and "stairs" or kind, x = nx, y = ny, h = to, climbed = true, ground = A.here(p) }
  S.body, S.steps = nil, nil
  return true
end
function A.onStairs(S, p, it, o, x, y)
  if not (it and it.stairs and o) then return false end
  local n = Surface.CHUNK * 16
  local wx, wy = (x + 0.5) * 16, (y + 0.5) * 16
  local dx, dz = (wx - floor(wx / n) * n - o.x) / 16, (wy - floor(wy / n) * n - o.z) / 16
  if o.cos ~= 1 then dx, dz = dx * o.cos - dz * o.sin, dx * o.sin + dz * o.cos end
  local b = it.stairs
  return dx >= b[1] - 0.1 and dx <= b[2] + 0.1 and dz >= b[3] - 0.1 and dz <= b[4] + 0.1, dx, dz
end
-- The playground slide: on its smooth side one goes down, and nowhere else
function A.slides(S, p, x, y)
  local _, _, _, _, it, _, _, _, _, o = S.surface:look(p, x, y)
  if not (it and it.slide) then return false end
  local on, dx = A.onStairs(S, p, it, o, x, y)
  if on and dx >= it.slide[1] and dx <= it.slide[2] then return true, -o.cos, o.sin end
  return false
end
function A.here(p) return { map = p.map, x = p.x, y = p.y, rail = p.rail, dir = p.dir } end

-- Down again onto the game's own ground, where that is no more than a step away
function A.stepOff(game, S, x, y)
  local p, at = game.player, S.perch
  local how, h, where = S.landing:ground(p, x, y, at.h)
  if how ~= "foot" or abs(h - at.h) > Surface.JOIN then return false end
  local own = Scenery.tile(p, S.field, at.x, at.y) ~= nil
  if at.kind == "sea" or not (own or at.climbed or at.kind == "stairs") then return false end
  return A.into(game, S, x, y, where, false)
end

-- From this mod's own land or water back into the game's: where, as lib/landing_bw has it
function A.into(game, S, x, y, where, water)
  local p = game.player
  if where.map and where.map ~= p.map then
    if not S.story then storyLook(game, S, S.perch.ground) end
    if not S.story:tile(where.map, where.x, where.y, where.rail) then return false end
    cross(game, S, where.map, where.x, where.y, where.rail)
  end
  p.x, p.y, p.rail, p.upper = where.x, where.y, where.rail, nil
  S.perch, S.mate, S.body, S.map = nil, nil, { x = x, y = y }, p.map
  if water then
    p.services.surf = p.map
    S.swimmer = S.swimmer or surfer(game)
    GameRide.tune(game)
  end
  return true
end

-- Onto a place of this mod's own, from the ground or the water: kind as lib/surface_bw says it
function A.onto(game, S, kind, x, y, h)
  local p = game.player
  local water = kind == "sea"
  if water and not S.perch and not GameRide.floating(p) then
    S.swimmer = surfer(game)
    if not S.swimmer then return false end
  end
  local g = S.perch and S.perch.ground
  if not g then
    -- (afloat, a save needs dry ground to go back to)
    g = GameRide.floating(p) and A.ground(game, S, p.x, p.y) or A.here(p)
  end
  if GameRide.floating(p) then
    p.services.surf = nil
    p.x, p.y, p.rail = g.x, g.y, g.rail
    GameRide.tune(game)
  end
  if water then S.ride, S.swimmer = nil, S.swimmer or surfer(game) end
  S.perch = { kind = kind, x = x, y = y, h = h, climbed = true, ground = g }
  S.body, S.steps, S.mate = nil, nil, nil
  if game.audio then game.audio:effect(1657) end
  if not water then A.company(game, S) end
  return true
end

-- Over a bank: from (x, y) at height h the first water (or, not wet, the first dry ground) a
-- little way on, no further up or down than a bank: x, y, h, and where if it is the game's
function A.across(game, S, x, y, h, wx, wy, wet, bank)
  local p = game.player
  for n = 2, 20 do
    local a, b = x + wx * n * 0.2, y + wy * n * 0.2
    local own = Scenery.tile(p, S.field, a, b)
    if own == "trees" then return nil end
    if own == (wet and "water" or "land") then
      local kind, to = S.surface:standAt(p, a, b)
      if kind and (kind == "sea") == wet and abs(to - h) <= (bank or A.BANK) then return a, b, to end
    elseif not own then
      local how, to, where = S.landing:ground(p, a, b)
      if how == (wet and "surf" or "foot") and abs(to - h) <= (bank or A.BANK) then return a, b, to, where end
    end
  end
end

-- A at a shore: out onto this mod's own water
function A.dive(game, S)
  local p, at = game.player, S.perch or S.body
  local d = steps[p.dir]
  if not (at and d) or p.cycling or GameRide.floating(p) or not surfer(game) then return false end
  local h = at.h or S.surface:floor(p, at.x, at.y)
  local x, y, to, where = A.across(game, S, at.x, at.y, h, d[1], d[2], true)
  -- (the game's own water is the game's to offer)
  if not x or where then return false end
  return A.onto(game, S, "sea", x, y, to)
end

local function stopBike() end

function A.walk(game, S, dt)
  local p = game.player
  local px, py, ph = A.place(S, p)
  local b = S.body
  if not b or S.map ~= p.map and not (b.seam == p.map) and not outdoors(game) or (b.x - px) ^ 2 + (b.y - py) ^ 2 > 1.9 then
    b = { x = px, y = py }
    S.body, S.steps = b, nil
  end
  S.map = p.map
  local hx, hy = heading(p.dir)
  local slides, sx, sy = A.slides(S, p, b.x, b.y)
  if slides and not game.motion then hx, hy = sx, sy end
  if not hx then
    S.moving, S.push = false, nil
    return
  end
  if game.turned and game.time < game.turned then return end
  local pace = slides and 0.2 or paceOf(game, S)
  S.stride, S.fast = pace, runs(p) and not S.ride
  local way = dt / pace
  local facing = Core.quantise(hx, hy, p.dir)
  if facing ~= p.dir then p.dir = facing game.blocked = nil end
  if railed(S, p) and p.rail ~= nil then return A.walkLine(game, S, b, hx, hy, way, facing, dt) end
  -- (uphill the game is slower as well)
  local blocked = barrier(game, S)
  local x, y = b.x * 16 + 8, b.y * 16 + 8
  local go = way * 16
  local nx, hitX = Core.slideX(x, y, hx * go, nil, blocked)
  local ny, hitY = Core.slideZ(nx, y, hy * go, nil, blocked)
  if hitX == "wall" and hy == 0 and not blocked(p.x + (hx > 0 and 1 or -1), p.y) then
    ny = ny + max(-go, min(go, p.y * 16 + 8 - ny))
  elseif hitY == "wall" and hx == 0 and not blocked(p.x, p.y + (hy > 0 and 1 or -1)) then
    nx = nx + max(-go, min(go, p.x * 16 + 8 - nx))
  end
  local moved = sqrt((nx - x) ^ 2 + (ny - y) ^ 2) / 16
  b.x, b.y = (nx - 8) / 16, (ny - 8) / 16
  S.moving = moved > 0.002
  S.way = (S.way or 0) + moved
  remember(S, b.x, b.y)
  local hit = (facing == "left" or facing == "right") and hitX or (facing == "up" or facing == "down") and hitY
  if hit == "wall" and not p.cycling and (not GameRide.floating(p) or Scenery.tile(p, S.field, b.x + hx * 0.55, b.y + hy * 0.55) == "water")
    and A.climb(game, S, b.x, b.y, b.x + hx * 0.55, b.y + hy * 0.55, S.surface:floor(p, b.x, b.y)) then return end
  if hit and (hit == facing or not S.moving) then
    S.push = (S.push or 0) + dt
    if (hit == facing or S.push > 0.1) and not game.motion then
      if game.blocked ~= facing then take(game, S, facing) end
      return
    end
  else S.push = nil end
  -- on to another tile, one way at a time
  for _ = 1, 2 do
    if game.motion then break end
    local tx, ty = floor(b.x + 0.5), floor(b.y + 0.5)
    local dir = tx > p.x and "right" or tx < p.x and "left" or ty > p.y and "down" or ty < p.y and "up" or nil
    if not dir then break end
    local map, ox, oy = p.map, p.x, p.y
    local went = take(game, S, dir)
    if game.player ~= p then return end
    if p.map ~= map then b.seam = p.map end
    if p.rail ~= nil then break end
    if not went or p.x == ox and p.y == oy then
      if S.body == b then
        b.x = max(p.x - 0.49, min(p.x + 0.49, b.x))
        b.y = max(p.y - 0.49, min(p.y + 0.49, b.y))
      end
      break
    end
    if game.script or game.mode ~= "field" then break end
  end
  if game.player == p and not game.script then p.dir = facing end
end

-- Along a line that curves. The way on the screen is turned into one in the world.
function A.walkLine(game, S, b, hx, hy, way, facing, dt)
  local p = game.player
  local rx, rz = axes(S, p)
  local wx, wy = hx * rx - hy * rz, hx * rz + hy * rx
  local data = S.field:railData(p.map)
  local function spotAt(x, y)
    local at, far = A.lineAt(S, p, x, y, b.h)
    if not at or far > 0.02 then return nil end
    local line = data.lines[at.rail]
    local d = max(0, min(line.length - 1, floor(at.d + 0.5)))
    local half = floor(line.width / 2)
    return at, d, max(-half, min(half, floor(at.l + 0.5)))
  end
  -- the step of the game that leads to a place of the lines, if it is one it allows
  local function open(at, d, l)
    if at.rail == p.rail and d == p.x and l == p.y then return "here" end
    for _, dir in ipairs({ facing, "up", "down", "left", "right" }) do
      local kind, x, y, rail = S.field:step(p, dir)
      if (kind == "floor" or kind == "grass") and x == d and y == l and rail == at.rail then return dir end
    end
    -- (around a corner: one way, then the other)
    for _, dir in ipairs({ "up", "down", "left", "right" }) do
      local kind, x, y, rail = S.field:step(p, dir)
      if (kind == "floor" or kind == "grass") and rail then
        local q = setmetatable({ x = x, y = y, rail = rail }, { __index = p })
        for _, two in ipairs({ "up", "down", "left", "right" }) do
          local k2, x2, y2, r2 = S.field:step(q, two)
          if k2 == "floor" and x2 == d and y2 == l and r2 == at.rail then return dir end
        end
      end
    end
  end
  local tries = { { wx, wy } }
  local here = A.lineAt(S, p, b.x, b.y, b.h)
  if here then
    -- along the line or across it, if the whole way isn't free
    local ax, ay = worldOf(data, here.rail, min(here.d + 0.1, data.lines[here.rail].length), here.l)
    if ax and (ax ~= here.x or ay ~= here.y) then
      local len = sqrt((ax - here.x) ^ 2 + (ay - here.y) ^ 2)
      local tx, ty = (ax - here.x) / len, (ay - here.y) / len
      local along, across = wx * tx + wy * ty, -wx * ty + wy * tx
      tries[2], tries[3] = { tx * along, ty * along }, { -ty * across, tx * across }
      if abs(across) > abs(along) then tries[2], tries[3] = tries[3], tries[2] end
    end
  end
  local moved = 0
  for _, t in ipairs(tries) do
    local nx, ny = b.x + t[1] * way, b.y + t[2] * way
    local at, d, l = spotAt(nx, ny)
    local dir = at and open(at, d, l)
    if dir then
      if dir == "here" or not game.motion and take(game, S, dir) then
        moved = sqrt((at.x - b.x) ^ 2 + (at.y - b.y) ^ 2)
        if S.body == b then b.x, b.y, b.h = at.x, at.y, at.h end
        break
      end
      if game.script or game.mode ~= "field" or S.body ~= b then return end
    elseif t == tries[1] and not game.motion and A.climb(game, S, b.x, b.y, b.x + wx * 0.55, b.y + wy * 0.55, b.h or 0) then return end
  end
  S.moving = moved > 0.002
  S.way = (S.way or 0) + moved
  if S.body == b then remember(S, b.x, b.y, b.h) end
  if not S.moving then
    S.push = (S.push or 0) + dt
    -- against a door, a person, the edge: the game's own step, or its bump
    if S.push > 0.1 and not game.motion and game.blocked ~= facing then
      S.body = nil
      local before = { p.map, p.rail, p.x, p.y }
      take(game, S, facing)
      if game.player == p and p.map == before[1] and p.rail == before[2] and p.x == before[3] and p.y == before[4] then S.body = b end
    end
  else S.push = nil end
  if game.player == p and not game.script then p.dir = facing end
end

-- ------- in the air ---------------------------------------------------------------------------------------

-- Nobody else may move the player: a motion of the game's kind that never ends
local function hold(game, S)
  S.hold = S.hold or { x = 0, y = 0, elapsed = 0, duration = huge, freeRoam = true }
  S.hold.elapsed = 0
  game.motion = S.hold
end

-- On to another zone of the same land, as a step over its edge
function cross(game, S, map, x, y, rail)
  local p = game.player
  game.motion = nil
  local ok, err = pcall(game.event, game, Story5.warp, { map = map, x = x, y = y, rail = rail, dir = p.dir, seamless = true })
  if not ok then V.warnOnce("gen5.cross", err) end
  if S.fly then
    if game.script or game.mode ~= "field" then return end
    hold(game, S)
  end
  V.emit("map", map)
end
A.cross = cross

-- the spot of a place walked along lines that is nearest to (x, y)
function A.nearSpot(data, plan, x, y)
  local best, far
  for _, s in pairs(plan.spots) do
    local at = s.at
    if not at then
      local wx, wy = worldOf(data, s.rail, s.x, s.y)
      at = { wx or 1e6, wy or 1e6 }
      s.at = at
    end
    local d = (at[1] - x) ^ 2 + (at[2] - y) ^ 2
    if not far or d < far then far, best = d, s end
  end
  return best, far
end

-- Over a place like that, not on it: the place on a line the camera goes by. It stays with a line
-- as long as no other is clearly nearer, and so doesn't jump about
function A.above(S, p, x, y)
  local data, plan = S.field:railData(p.map), railed(S, p)
  if not (data and plan) then return nil end
  local near, far = A.nearSpot(data, plan, x, y)
  if not near then return nil end
  local own = S.lineOf
  local function on(s)
    local d, l = onLine(data, s.rail, s.x, s.y, x, y)
    if not d then return nil end
    local wx, wy, wh = worldOf(data, s.rail, d, l)
    return { rail = s.rail, d = d, l = l, x = wx, y = wy, h = wh }, (wx - x) ^ 2 + (wy - y) ^ 2
  end
  local at, off = on(near)
  if own and own.map == p.map and own.rail ~= near.rail then
    local kept, by = on({ rail = own.rail, x = own.d, y = own.l })
    if kept and at and sqrt(by) < sqrt(off) + 1 and kept.d > 0 and kept.d < data.lines[own.rail].length then at = kept end
  end
  if at then S.lineOf = { map = p.map, rail = at.rail, d = at.d, l = at.l } end
  return at
end

-- In the air, from one map to another that lies beside it: the same spot of the same land
function A.pass(game, S, map, x, y, h, turned)
  local f = S.fly
  if S.story then
    local ok, why = S.story:map(map)
    if not ok then
      if why == "wait" then S.story:update(0.008) else A.tell(game, S, why) end
      return false
    end
  end
  local p = game.player
  local tx, ty, rail = max(0, floor(x + 0.5)), max(0, floor(y + 0.5)), nil
  local plan = S.surface:plan(setmetatable({ map = map, rail = false }, { __index = p }))
  S.surface.planned = nil
  if plan then
    local best = A.nearSpot(S.field:railData(map), plan, x, y)
    if best and not (S.surface.mixed and not plan.spots[tx .. ":" .. ty]) then tx, ty, rail = best.x, best.y, best.rail end
  end
  -- which way is right on the screen, in the other map's own directions
  local r0
  if turned then
    local rx, rz = axes(S, p)
    local e, t = turned[1], turned[2]
    local sx, sy = e.nx * rx + e.ny * rz, e.ny * rx - e.nx * rz
    local dx, dy = -t.nx, -t.ny
    r0 = { dx * sx + dy * sy, dy * sx - dx * sy, time = 0 }
  end
  cross(game, S, map, tx, ty, rail)
  if S.fly ~= f or p.map ~= map then return false end
  S.swing, S.keep = r0, r0 and { r0[1], r0[2] } or nil
  f.x, f.y, f.h, f.glide = x, y, h, nil
  return true
end

local function zoneAt(game, x, y)
  local p = game.player
  local field = game.field
  local z = field:zone(p.map)
  local span = Surface.span(z)
  local index, owner = Scenery.cell(field, p, floor((x + 0.5) / span), floor((y + 0.5) / span))
  if Scenery.made(index) then return nil, Scenery.mine(p, field, x, y) end
  if not index then return nil end
  return field:mapName(owner), false
end
A.zoneAt = zoneAt

-- the game's own tile, wherever the flight is. (Over land of our own it stays on the last one)
local function follow(game, S, x, y)
  local p = game.player
  local plan = railed(S, p)
  if plan then
    -- (the camera turns with the line that is nearest)
    if not S.spotAt or (S.spotAt[1] - x) ^ 2 + (S.spotAt[2] - y) ^ 2 > 0.25 or S.spotAt.map ~= p.map then
      S.spotAt = { x, y, map = p.map }
      local s = A.nearSpot(S.field:railData(p.map), plan, x, y)
      if s and (p.rail ~= nil or not S.surface.mixed) then p.rail, p.x, p.y = s.rail, s.x, s.y end
    end
    return
  end
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  if tx == p.x and ty == p.y or tx < 0 or ty < 0 then return end
  local map = zoneAt(game, tx, ty)
  if not map then return end
  if map ~= p.map then cross(game, S, map, tx, ty) else p.x, p.y = tx, ty end
  p.rail, p.upper = nil, nil
end

-- The Story-progress block on this mod's own land: a piece of it opens with the route it lies by.
-- (Somebody who is on a closed one already may leave it any way)
local function shut(game, S, x, y)
  local p, at = game.player, S.fly or S.perch or S.body
  if not S.story then return false end
  local map = Scenery.home(S.field, p, x, y)
  if not map then return false end
  local ok, why = S.story:map(map)
  if ok then return false end
  if at and Scenery.mine(p, S.field, at.x, at.y) then
    local here = Scenery.home(S.field, p, at.x, at.y)
    if here == map or here and not S.story:map(here) then return false end
  end
  return true, why
end

-- May a flight go to (x, y)?
local function open(game, S, x, y)
  local p = game.player
  if Scenery.fenced(p, S.field) then
    local stop = Scenery.wall(S, p, x, y, S.fly and S.fly.h)
    return not stop, stop
  end
  local map, ours = zoneAt(game, x, y)
  if railed(S, p) then
    if not map then return false, "edge" end
    return true
  end
  if not map and not ours then return false, "edge" end
  local stop = Scenery.wall(S, p, x, y, S.fly and S.fly.h)
  if stop then return false, stop end
  if ours then
    local no, why = shut(game, S, x, y)
    return not no, no and why or nil
  end
  if not S.story then return true end
  if map ~= p.map then
    local ok, why = S.story:map(map)
    if not ok then return false, why end
  end
  local held = S.story:held(map, floor(x + 0.5), floor(y + 0.5))
  if held and S.story:held(p.map, p.x, p.y) ~= true then return false, held == true and "story" or "wait" end
  return true
end

local told = {
  edge = "You can't fly any farther this way.",
  story = "Story-progress block",
  surf = "There is no one to Surf on here.",
}
local function tell(game, S, why)
  if not told[why] then return end
  if S.told == why and game.time < (S.toldAt or 0) + 3 then return end
  S.told, S.toldAt = why, game.time
  say(game, told[why])
end
A.tell = tell

function A.flight(game, S, dt)
  local f, p, k = S.fly, game.player, dt * 60
  S.hold.elapsed = 0
  if S.story then S.story:update((f.phase == "rise" or f.asked) and 0.008 or nil) end
  if f.asked then f.asked = nil A.land(game) end
  local ground = S.surface:under(p, f.x, f.y) or 0
  if f.phase == "rise" then
    f.time = f.time + k
    if f.time >= A.RISE then f.phase = "air" end
  end
  if f.dip then
    f.dip = f.dip + k
    if f.dip >= A.DIP then f.dip = nil end
  end
  local hx, hy
  if f.phase == "air" or f.phase == "land" then hx, hy = heading(f.dir) end
  if not hx then S.keep = nil end
  if f.phase == "land" then
    if hx then f.phase, f.to, f.how, f.perch, f.where = "air", nil, nil, nil, nil
    else
      if f.toX then
        local t = min(1, 2.6 * k / max(2.6 * k, f.h - f.to) + 0.1)
        f.x, f.y = f.x + (f.toX - f.x) * t, f.y + (f.toY - f.y) * t
      end
      f.h = max(f.to, f.h - 2.6 * k)
      if f.toX and f.h <= f.to then f.x, f.y = f.toX, f.toY end
      if f.h <= f.to then return A.touch(game, S, f) end
      f.below = S.surface:heightAt(p, f.x, f.y) or f.to
      if f.below > f.h then f.below = f.to end
      return
    end
  end
  S.moving = hx ~= nil
  if S.swing then
    S.swing.time = S.swing.time + k
    if S.swing.time >= A.SWING then S.swing = nil end
  end
  local wx, wy = 0, 0
  if hx then
    local rx, rz = axes(S, p)
    -- (a key held down since the other map goes on meaning what it did)
    local keep = S.keep
    if keep then
      if keep.x == nil then keep.x, keep.y = hx, hy end
      if (keep.x - hx) ^ 2 + (keep.y - hy) ^ 2 < 0.02 then
        wx, wy = hx * keep[1] - hy * keep[2], hx * keep[2] + hy * keep[1]
        hx, hy = wx * rx + wy * rz, wy * rx - wx * rz
      else S.keep = nil end
    end
    f.dir = Core.quantise(hx, hy, f.dir)
    wx, wy = hx * rx - hy * rz, hx * rz + hy * rx
    local way = Surface.PACE * k * mounted()
    local x, y = f.x + wx * way, f.y + wy * way
    if Scenery.portal(game, S, x, y, wx, wy) then return end
    local ok, why = open(game, S, x, y)
    if not ok then
      if why ~= "wait" then tell(game, S, why) else S.story:update(0.008) end
      if open(game, S, x, f.y) then y = f.y elseif open(game, S, f.x, y) then x = f.x else x, y = f.x, f.y end
    end
    f.x, f.y = x, y
    p.dir = f.dir
    follow(game, S, x, y)
    if S.fly ~= f or game.script then return end
  end
  local state = f.glide or {}
  f.glide = state
  state.y = f.h
  f.h = S.surface:fly(state, p, f.x, f.y, wx, wy, ground, A.CRUISE, k)
  f.below = S.surface:heightAt(p, f.x, f.y) or ground
end

-- Why there is no free flight now, or nil. The game says for every place whether one may Fly
-- from it, and that goes for this as well, but for places under the open sky that it only keeps
-- off the town map: Tubeline Bridge, the Badge gates, the Entralink and the Entree Forest. (Its
-- own Fly stays shut there.)
A.OPEN = { ["zone:254"] = true }
for id = 356, 364 do A.OPEN["zone:" .. id] = true end
for id = 279, 288 do A.OPEN["zone:" .. id] = true end
function A.refusal(game)
  local p = game.player
  local z = zone(game)
  if not z or not (z.fly or A.OPEN[p.map]) or z.indoor or p.royal or p.services and p.services.dive then return "You can't fly from here." end
  if p.stage and p.stage < 5 then return "You can't fly from here." end
  local why = Story.closed(game)
  if why then return why end
end

function storyLook(game, S, from)
  local can = Fields.all(game)
  local mark = Story.mark(game, can)
  local last = S.known
  if last and last.mark == mark and last.game == game and from and last:tile(from.map, from.x, from.y) == true then S.story = last
  else
    S.story = Story.new(game, A.been(), { can = function(name) return can[name] end })
    S.story.from, S.story.mark, S.known = from, mark, S.story
  end
end
A.storyLook = storyLook

function A.been()
  local save = V.mod.save
  local list = save and save.get and save:get("been")
  if type(list) ~= "table" then list = V.stood or {} V.stood = list end
  return list
end
local function stand(game, S)
  local p = game.player
  if S.stoodOn == p.map or not outdoors(game) then return end
  S.stoodOn = p.map
  local list = A.been()
  list[p.map] = { p.x, p.y, p.rail or false, p.services and p.services.surf == p.map or false }
  local save = V.mod.save
  if save and save.set then save:set("been", list) end
end

function A.takeoff(game, slot)
  local S = state(game)
  local p = game.player
  local mon = p.party[slot]
  if S.fly or not mon or not A.canFly(mon, game) or A.refusal(game) then return false end
  if game.motion and game.motion ~= S.quick or game.script then return false end
  local x, y, h
  if S.perch then x, y, h = S.perch.x, S.perch.y, S.perch.h
  else
    x, y, h = A.place(S, p)
    local b = S.body
    if b and (b.x - x) ^ 2 + (b.y - y) ^ 2 < 1 then
      x, y = b.x, b.y
      h = b.h or p.rail == nil and S.surface:floor(p, x, y, p.upper) or h
    end
  end
  local from = S.perch and S.perch.ground or A.here(p)
  if not S.story or not S.perch then storyLook(game, S, from) end
  if p.cycling or p.services and p.services.surf == p.map then
    p.cycling = nil
    if p.services then p.services.surf = nil end
    GameRide.tune(game)
  end
  S.perch, S.mate, S.ride, S.body, S.steps, S.quick = nil, nil, nil, nil, nil, nil
  S.from = from
  S.fly = { phase = "rise", time = 0, x = x, y = y, h = h, dir = p.dir, mon = mon, slot = slot, below = h }
  hold(game, S)
  game.route, game.pending, game.pendingTap = nil, nil, nil
  pcall(function() game.audio:cry(mon.id) end)
  V.emit("takeoff", { species = mon.id, level = mon.level, mon = mon })
  return true
end

function A.land(game)
  local S = state(game)
  local f, p = S.fly, game.player
  if not f or f.phase ~= "air" then return false end
  local can = { surf = surfer(game) ~= nil }
  local how, h, perch, where = S.landing:at(p, f.x, f.y, f.h, can)
  local why = not how and h
  f.toX, f.toY = nil, nil
  -- (a small thing just beside: a post, a boulder's tip, the roof next to its steep side)
  if not how and why ~= "surf" then
    for n = 1, 24 do
      local far, way = (1 + floor((n - 1) / 8)) * 0.2, n % 8 * math.pi / 4
      local x, y = f.x + math.cos(way) * far, f.y + math.sin(way) * far
      local a, b, c = S.landing:at(p, x, y, f.h, can)
      if a and c and b <= f.h + 1 then how, h, perch, where, why, f.toX, f.toY = a, b, c, nil, nil, x, y break end
    end
  end
  if how and not perch and S.story then
    local ok, reason = S.story:tile(where.map or p.map, where.x, where.y, where.rail)
    if not ok then how, why = nil, reason end
  end
  if how and h > f.h + 1 then how, why = nil, "wall" end
  if not how then
    if why == "wait" then f.asked = true return false end
    game.audio:effect(1370)
    f.dip = f.dip or 0
    tell(game, S, why)
    return false
  end
  f.phase, f.to, f.how, f.perch, f.where = "land", h, how, perch, where
  return true
end

function A.off(game)
  local S = state(game)
  local at = S.perch
  if not at or at.kind == "top" or at.kind == "sea" or at.kind == "stairs" or V.option("flight", true) == false then return false end
  if at.slot and A.takeoff(game, at.slot) then return true end
  for slot, mon in ipairs(game.player.party) do
    if A.canFly(mon, game) and A.takeoff(game, slot) then return true end
  end
  return false
end

-- The nearest ordinary ground: where a game saved up here goes on
function A.ground(game, S, x, y)
  local p = game.player
  -- (far out on this mod's own land there is none: then by the last of the game's own that was
  -- crossed, and if that has none either, where the flight began)
  local other
  for _, near in ipairs({ { x, y }, p.rail == nil and { p.x, p.y } or nil }) do
  local tx, ty = floor(near[1] + 0.5), floor(near[2] + 0.5)
  for r = near[1] == x and 1 or 0, 30 do
    for j = -r, r do
      for i = -r, r do
        if max(abs(i), abs(j)) == r then
          local how, h, where = S.landing:ground(p, tx + i, ty + j)
          if how == "foot" and (where.map == p.map or not other) and (not S.story or S.story:tile(where.map or p.map, where.x, where.y, where.rail)) then
            local g = { map = where.map or p.map, x = where.x, y = where.y, rail = where.rail, h = h }
            if g.map == p.map then return g end
            -- (a tile of the map next to it: only if its own has none)
            other = g
          end
        end
      end
    end
  end
  end
  if other then return other end
  local from = S.from
  return from and from.map == p.map and from or A.here(p)
end

function A.touch(game, S, f)
  local p = game.player
  S.fly, game.motion = nil, nil
  S.pitch = S.pitch
  p.dir = f.dir
  if f.perch then
    local g = A.ground(game, S, f.x, f.y)
    if g.map ~= p.map then cross(game, S, g.map, g.x, g.y, g.rail) end
    S.perch = { kind = f.perch, x = f.x, y = f.y, h = f.to, mon = f.mon, slot = f.slot, ground = g }
    p.x, p.y, p.rail, p.upper = g.x, g.y, g.rail, nil
    if f.perch == "sea" then
      S.swimmer = surfer(game)
      if game.audio then game.audio:effect(1657) end
    else A.company(game, S) end
  else
    p.x, p.y, p.rail, p.upper = f.where.x, f.where.y, f.where.rail, nil
    S.body = { x = f.x, y = f.y, h = f.where.rail and f.to or nil }
    S.map, S.story = p.map, nil
    if f.how == "surf" then
      p.services.surf = p.map
      S.swimmer = surfer(game)
      GameRide.tune(game)
    end
    if game.audio then game.audio:effect(1657) end
  end
  -- (water is water, whoever drew it)
  local up = f.perch ~= "sea" and f.perch or nil
  V.emit("landed", { reason = up and "perched" or "landed", x = p.x, y = p.y, species = f.mon.id, perch = up, mon = f.mon, where = f.where, how = f.how })
end

-- ------- up on a roof --------------------------------------------------------------------------------------

function A.stroll(game, S, dt)
  local p, at = game.player, S.perch
  local hx, hy = heading(p.dir)
  S.moving = false
  local slides, sx, sy = A.slides(S, p, at.x, at.y)
  if slides then hx, hy = sx, sy end
  if not hx then return end
  p.dir = Core.quantise(hx, hy, p.dir)
  local fast = runs(p)
  S.fast = fast and not S.ride and not slides
  local way = dt * (slides and 5 or S.ride and Core.RIDE_TILES * mounted()
    or 3.75 * (fast and 2 or A.PERCH_PACE) * slower(fast and 8 or 16, true))
  local rx, rz = axes(S, p)
  local wx, wy = hx * rx - hy * rz, hx * rz + hy * rx
  local x, y = at.x, at.y
  local sea = at.kind == "sea"
  if sea then way = dt * Core.SURF_TILES * mounted() end
  local function go(a, b)
    local map, ours = zoneAt(game, a, b)
    if not map and not ours and not railed(S, p) then return nil end
    if ours then
      if not S.story then storyLook(game, S, at.ground) end
      S.story:update(0.02)
      local no, why = shut(game, S, a, b)
      if no then
        if why ~= "wait" then tell(game, S, why) end
        return nil
      end
    end
    if map and map ~= p.map and not railed(S, p) then
      if not S.story then storyLook(game, S, at.ground) end
      S.story:update(0.02)
      local ok, why = S.story:map(map)
      if not ok then
        if why ~= "wait" then tell(game, S, why) end
        return nil
      end
    end
    local h, kind, thing, where = S.surface:step(p, at.x, at.y, at.h, a, b)
    -- (water and dry ground are left over their bank, not walked across the line)
    if h and (kind == "sea") ~= sea then return nil end
    if h then
      at.x, at.y, at.h = a, b, h
      if kind ~= "stairs" and not (thing and thing.stairs and A.onStairs(S, p, thing, where, a, b)) then
        if at.kind == "stairs" then at.kind = kind end
      else at.kind, at.climbed = "stairs", true end
      if map and map ~= p.map and not railed(S, p) then A.regroup(game, S, map) end
      return true
    end
    if sea then
      -- out onto the game's own water
      local how, to, into = S.landing:ground(p, a, b)
      if how == "surf" and abs(to - at.h) <= Surface.JOIN then return A.into(game, S, a, b, into, true) end
      return nil
    end
    return A.stepOff(game, S, a, b)
  end
  if not go(x + wx * way, y + wy * way) then
    local on = wx ~= 0 and go(x + wx * way, y)
    if S.perch and wy ~= 0 then on = go(at.x, y + wy * way) or on end
    -- (along something narrow that bends: an arch, a cable)
    for _, turn in ipairs(on and {} or { 0.35, -0.35, 0.7, -0.7, 1.05, -1.05 }) do
      if not S.perch then break end
      local c, n = math.cos(turn), math.sin(turn)
      if go(x + (wx * c - wy * n) * way, y + (wy * c + wx * n) * way) then break end
    end
  end
  -- against a low ledge of this mod's own land: up it, or down
  if S.perch == at and not sea and at.x == x and at.y == y and (wx == 0 or wy == 0) and Scenery.tile(p, S.field, x, y) == "land" then
    S.shove = (S.shove or 0) + dt
    if S.shove > 0.15 then
      local a, b, to, into = A.across(game, S, x, y, at.h, wx, wy, false, A.LEDGE)
      if a and not into and Scenery.tile(p, S.field, a, b) == "land" then
        at.x, at.y, at.h, S.steps, S.shove = a, b, to, nil, nil
        if game.audio then game.audio:effect(1657) end
        A.company(game, S)
        return
      end
    end
  else S.shove = nil end
  -- against a bank: ashore
  if S.perch == at and sea and at.x == x and at.y == y then
    local a, b, to, into = A.across(game, S, x, y, at.h, wx, wy, false)
    if a then
      if into then
        if A.into(game, S, a, b, into, false) then if game.audio then game.audio:effect(1657) end end
      else
        at.kind, at.x, at.y, at.h = "top", a, b, to
        S.steps = nil
        if game.audio then game.audio:effect(1657) end
        A.company(game, S)
      end
    end
  end
  if not S.perch then S.moving = true return end
  local moved = sqrt((at.x - x) ^ 2 + (at.y - y) ^ 2)
  S.moving, S.way = moved > 0.002, (S.way or 0) + moved
  if S.moving then remember(S, at.x, at.y, at.h) S.walked = (S.walked or 0) + moved end
  if S.moving then Spawns.step(game, S, at) end
end

-- A range runs on into the next map: the ground to go back to is over there now
function A.regroup(game, S, map)
  local p, at = game.player, S.perch
  local tx, ty = floor(at.x + 0.5), floor(at.y + 0.5)
  cross(game, S, map, tx, ty)
  if S.perch ~= at then return end
  local g = A.ground(game, S, at.x, at.y)
  if g.map ~= p.map then cross(game, S, g.map, g.x, g.y, g.rail) end
  at.ground = g
  p.x, p.y, p.rail = g.x, g.y, g.rail
end

-- ------- the partner (Wilds of Hoenn's) ---------------------------------------------------------------------------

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
-- where it walks: a tile behind, the way the player came: x, y, which way it looks
function A.partnerAt(game, S)
  if S.perch or S.fly or not S.body or game.motion and game.motion ~= S.quick then return nil end
  local x, y, h, dx, dy = behind(S.steps, 1)
  if not x then return nil end
  local rx, rz = axes(S, game.player)
  S.trailDir = Core.quantise(dx * rx + dy * rz, dy * rx - dx * rz, S.trailDir or "down")
  return x, y, S.trailDir, h
end
function A.company(game, S)
  local p, at = game.player, S.perch
  S.mate, S.steps = nil, nil
  if not at or at.kind == "pool" or at.kind == "sea" or at.kind == "stairs" or S.ride or not Wilds.partner() then return end
  -- (on a cable there is no room for two)
  if p.map == "zone:249" then return end
  -- (on a whole tile it would be taken for somebody on the ground below, and drawn down there)
  if at.x % 1 == 0 then at.x = at.x + 0.07 end
  local d = steps[p.dir] or steps.down
  for _, to in ipairs({ { -d[1], -d[2] }, { d[2], d[1] }, { -d[2], -d[1] }, d }) do
    local h = S.surface:step(p, at.x, at.y, at.h, at.x + to[1], at.y + to[2])
    if h then
      S.mate = { x = at.x + to[1], y = at.y + to[2], h = h, dir = Core.quantise(-to[1], -to[2], p.dir) }
      S.steps = { { at.x + to[1], at.y + to[2], h }, { at.x, at.y, at.h } }
      return
    end
  end
end
function A.trailMate(game, S)
  local m = S.mate
  local x, y, h, dx, dy = behind(S.steps, 1)
  if m and x and h then
    m.x, m.y, m.h = x, y, h
    if S.moving then m.dir = Core.quantise(dx, dy, m.dir) end
  end
  return m
end
function A.facesMate(game, S)
  local m, at, d = S.mate, S.perch, steps[game.player.dir]
  if not (m and at and d) or S.ride then return false end
  local x, y = m.x - at.x, m.y - at.y
  local far = sqrt(x * x + y * y)
  return far <= 1.5 and (far < 0.3 or (x * d[1] + y * d[2]) / far > 0.7)
end

-- ------- riding ------------------------------------------------------------------------------------------------------

function A.rideable(game)
  local z = zone(game)
  if not z then return false end
  return not z.indoor or z.encounter ~= nil or z.cycling or V.require("places").unova(z.id) ~= nil
end
function A.ride(game, slot)
  local S = state(game)
  local p = game.player
  local mon = p.party[slot]
  if S.fly or S.perch and S.perch.kind == "sea" or p.cycling or GameRide.floating(p) or not A.carries(mon, "ride") or not A.art(game, mon) or not A.rideable(game) then return false end
  S.ride, S.mate = { mon = mon, slot = slot }, nil
  pcall(function() game.audio:cry(mon.id) end)
  V.emit("ride", { mon = mon })
  return true
end
function A.dismount(game)
  local S = state(game)
  if not S.ride then return end
  S.ride = nil
  if S.perch then A.company(game, S) end
end

-- what one of the party offers: { name, what it does }
function A.offersOf(game, mon, slot)
  local S = state(game)
  local p = game.player
  local rows = {}
  if S.fly or p.cycling or GameRide.floating(p) then return rows end
  if V.option("flight", true) ~= false and A.canFly(mon, game) and not A.refusal(game) then
    rows[#rows + 1] = { "FLY", function() A.takeoff(game, slot) end }
  end
  if not S.ride and not (S.perch and S.perch.kind == "sea") and A.carries(mon, "ride") and A.art(game, mon) and A.rideable(game) then
    rows[#rows + 1] = { "RIDE", function() A.ride(game, slot) end }
  end
  return rows
end

-- ------- one press to take off or land ----------------------------------------------------------------------------------

function A.firstFlier(game)
  for slot, mon in ipairs(game.player and game.player.party or {}) do if A.canFly(mon, game) then return mon, slot end end
end
function A.quick()
  local S = A.state
  if not (S and S.game and S.game.player and S.game.field) then return false end
  if S.fly then
    if S.fly.phase ~= "air" then return false end
  elseif V.option("flight", true) == false then return false end
  S.asked = S.game.time
  return true
end
local function quickFrame(game, S)
  local at = S.asked
  if not at then return end
  if game.time - at > A.QUICK_WAIT or game.time < at then S.asked = nil return end
  if not roaming(game) then return end
  if S.fly then S.asked = nil A.land(game) return end
  if game.motion and game.motion ~= S.quick then return end
  S.asked = nil
  local _, slot = A.firstFlier(game)
  if not slot then return say(game, "Nobody in your party can fly you!") end
  local why = A.refusal(game)
  if why then return say(game, why) end
  A.takeoff(game, slot)
end

-- ------- in place of the game's own --------------------------------------------------------------------------------------------

local Entralink = V.require("entralink_bw")
local seas = {}
local function wrap(owner, name, make)
  local before = owner and owner[name]
  if type(before) ~= "function" then V.warnOnce("gen5.wrap." .. name, "not there") return end
  if A.native[name] == nil then A.native[name] = before end
  local own = rawget(owner, name)
  owner[name] = make(before)
  A.undo[#A.undo + 1] = function() owner[name] = own end
end

local function screenUp(game)
  return hasScreens and type(Screens) == "table" and type(Screens.isOpen) == "function" and Screens.isOpen(game) or false
end
local function ready(game) return game.player ~= nil and game.field ~= nil and game.background == "field" end

-- what other parts of this mod listen for (lib/achievements)
A.listeners = {}
function V.emit(what, info)
  for _, fn in ipairs(A.listeners) do V.try("listener." .. what, fn, what, info) end
  local name = what == "takeoff" and "flight_takeoff" or what == "landed" and "flight_landed" or nil
  if name and V.mod.events and V.mod.events.emit then
    pcall(V.mod.events.emit, V.mod.events, "mod.Free-Roam." .. name, { reason = info.reason, x = info.x, y = info.y, species = info.species, level = info.level, perch = info.perch })
  end
end

function A.restand(game)
  local S, p, save = state(game), game.player, V.mod.save
  local up = save and save.get and save:get("up")
  local g = type(up) == "table" and up.ground
  if not (g and p and p.map == g.map and p.x == g.x and p.y == g.y and (p.rail or false) == (g.rail or false)) or S.fly or S.perch then return false end
  if not game.field.scene then return nil end
  local kind, h = S.surface:standAt(p, up.x, up.y)
  if not kind then return false end
  p.dir = up.dir or p.dir
  S.perch = { kind = kind, x = up.x, y = up.y, h = h, ground = { map = g.map, x = g.x, y = g.y, rail = g.rail or nil } }
  S.body = nil
  A.company(game, S)
  return true
end

function A.install()
  local left = rawget(Game5, "freeRoamUndo")
  if type(left) == "function" then left() end
  A.undo = {}
  Wilds.start(A)
  Scenery.start(A, wrap)
  rawset(Game5, "freeRoamUndo", A.remove)

  wrap(Game5, "steer", function(steer)
    return function(game, dir)
      local S = ready(game) and state(game)
      if S and not S.own and (S.perch or S.fly or A.free(game) and not screenUp(game)) then
        if not (S.perch or S.fly) then game.player.dir = dir end
        return
      end
      return steer(game, dir)
    end
  end)
  wrap(Game5, "walk", function(walk)
    return function(game, dir, ...)
      local S = ready(game) and state(game)
      if S and not S.own and (S.perch or S.fly) then return end
      -- (a route tapped on the screen is the game's own walk from tile to tile)
      if S and not S.own then S.body = nil end
      return walk(game, dir, ...)
    end
  end)
  wrap(Game5, "step", function(step)
    return function(game, dt)
      if not ready(game) or screenUp(game) then
        if A.state then A.state.moving = false end
        return step(game, dt)
      end
      local S = state(game)
      if S.fly and not game.motion and roaming(game) then hold(game, S) end
      step(game, dt)
      if game.done or not ready(game) then return end
      S = state(game)
      if screenUp(game) then S.moving = false return end
      if S.waking then
        local done = V.try("restand", A.restand, game)
        if done ~= nil or (S.waking - dt) < 0 then S.waking = nil else S.waking = S.waking - dt end
      end
      V.try("wilds.frame", Wilds.frame, game)
      quickFrame(game, S)
      if S.after and roaming(game) and (not game.motion or game.motion == S.quick) then
        local fn = S.after
        S.after = nil
        V.try("gen5.after", fn)
      end
      V.emit("frame", dt)
      if S.fly then
        if roaming(game) and game.motion == S.hold then A.flight(game, S, dt) end
        return
      end
      if game.motion ~= S.quick then S.quick = nil end
      local p = game.player
      if S.ride and (p.cycling or GameRide.floating(p) or not A.carries(S.ride.mon, "ride") or not A.rideable(game)) then A.dismount(game) end
      if not roaming(game) or game.motion and game.motion ~= S.quick then S.moving = false return end
      if not S.perch then stand(game, S) end
      if S.perch then A.stroll(game, S, dt)
      elseif A.free(game) and not game.route then A.walk(game, S, dt)
      else
        S.moving = false
        if V.option("enabled", true) == false then S.body, S.steps = nil, nil end
      end
      if S.perch then A.trailMate(game, S) end
    end
  end)
  wrap(Game5, "press", function(press)
    return function(game, key)
      local S = ready(game) and state(game)
      if not S or screenUp(game) then return press(game, key) end
      if S.fly and game.motion == S.hold then
        if key == "b" then A.land(game)
        elseif key == "start" and S.fly.phase == "air" then
          game.motion = nil
          return press(game, key)
        end
        return
      end
      if roaming(game) then
        if S.perch and key == "a" then
          if A.facesMate(game, S) and Wilds.talk(game) then return end
          if S.perch.kind ~= "sea" and A.dive(game, S) then return end
          return A.off(game)
        end
        if key == "a" and S.body and A.dive(game, S) then return end
        if S.ride and key == "b" and not S.moving then return A.dismount(game) end
        if S.perch and steps[key] then return end
      end
      return press(game, key)
    end
  end)
  -- a door, a blackout, a loaded game: the player is wherever the game put them
  wrap(Game5, "place", function(place)
    return function(game, target, ...)
      local S = ready(game) and state(game)
      if S and not (target and target.seamless) then
        S.fly, S.perch, S.mate, S.body, S.steps, S.story, S.quick = nil, nil, nil, nil, nil, nil, nil
        if game.motion == S.hold then game.motion = nil end
      end
      return place(game, target, ...)
    end
  end)
  if V.mod.events and V.mod.events.on then
    pcall(V.mod.events.on, V.mod.events, "save.loaded", function()
      local S = A.state
      if S then
        S.fly, S.perch, S.mate, S.body, S.steps, S.story, S.ride = nil, nil, nil, nil, nil, nil, nil
        S.stoodOn, S.waking = nil, 6
      else A.waking = true end
    end)
  end
  wrap(Lifecycle, "write", function(write)
    return function(game, ...)
      local S = ready(game) and state(game)
      if not S then return write(game, ...) end
      if S.fly then
        say(game, "You can't save in the air.")
        return false, "cancelled"
      end
      local at, save = S.perch, V.mod.save
      if save and save.set then
        save:set("up", at and { map = game.player.map, x = at.x, y = at.y, dir = game.player.dir,
          ground = { map = at.ground.map, x = at.ground.x, y = at.ground.y, rail = at.ground.rail or false } } or false)
      end
      local ok, why = write(game, ...)
      if ok and at and at.kind ~= "sea" then V.emit("savedUp", at) end
      return ok, why
    end
  end)

  -- drawing
  wrap(Scene, "draw", A.frameScene)
  wrap(FieldMoves, "position", function(position)
    return function(f, time)
      if f == FALL and framing then return framing.x, framing.y, framing.h end
      return position(f, time)
    end
  end)
  wrap(Forest, "cameraHeight", function(cameraHeight)
    return function(field, p, motion)
      if framing and not framing.h and p.rail == nil then return Forest.height(field, p, framing.x, framing.y, p.upper) end
      return cameraHeight(field, p, motion)
    end
  end)
  local function shadow(height)
    return function(field, p, x, y, upper)
      local f = framing
      if f and f.shadow and x == f.shadow.x and y == f.shadow.y then return f.shadow.h end
      -- (the partner up on a roof: whoever stands on the street below is on a whole tile)
      local m = A.state and A.state.perch and A.state.mate
      if m and (x % 1 ~= 0 or y % 1 ~= 0) and abs(x - m.x) <= 0.7 and abs(y - m.y) <= 0.7 then return m.h end
      return height(field, p, x, y, upper)
    end
  end
  wrap(Forest, "height", shadow)
  wrap(Winter, "height", shadow)
  -- (the water about the Entralink: lib/entralink_bw)
  wrap(Field, "cell", function(cell)
    return function(self, p, cx, cy)
      local index, owner = cell(self, p, cx, cy)
      if owner == Entralink.ZONE and index and cx >= 0 and cx < 2 and cy >= 0 and cy < 2 then
        local block = self:block(index)
        if block and not block.freeRoamSea then
          Entralink.open(block, cx, cy)
          seas[#seas + 1] = block
        end
      end
      return index, owner
    end
  end)
  A.undo[#A.undo + 1] = function() for _, block in ipairs(seas) do Entralink.close(block) end seas = {} end
  wrap(Field, "camera", function(camera)
    return function(field, p, x, y)
      local f = framing
      if not f then return camera(field, p, x, y) end
      local wide = field.extent
      field.extent = f.extent
      local z = field:zone(p.map)
      -- (the camera of a small place stops at its edge: not for somebody over it)
      local reach = z and z.reach
      if f.h and z then z.reach = false end
      local cx, cy, scale, s, c, inv, ground = camera(field, p, x, y)
      if f.h and z then z.reach = reach end
      field.extent = wide
      s, c = steeper(s, c, f.pitch)
      return cx, cy, scale, s, c, inv, ground
    end
  end)
  wrap(Field, "surroundings", function(surroundings)
    return function(field, ...)
      if framing and framing.h and field.extent ~= framing.extent and not (framing.extent or (field.zoom or 1) < 1 or (field.tilt or 0) > 0) then return nil end
      return surroundings(field, ...)
    end
  end)
  wrap(RailCamera, "frame", function(frame)
    return function(field, p, motion, player, time)
      local f = framing
      if not f or p.map == "zone:121" or p.map == "zone:137" then return frame(field, p, motion, player, time) end
      local S = f.S
      local q = setmetatable({ x = p.x, y = p.y, rail = p.rail }, { __index = p })
      local at = p.rail ~= nil and (f.h and A.above(S, p, f.x, f.y) or A.lineAt(S, p, f.x, f.y, f.h or S.body and S.body.h))
      if at then q.rail, q.x, q.y = at.rail, at.d, at.l
      elseif p.rail == nil then q.x, q.y = f.x, f.y end
      local cam = frame(field, q, nil, q, time)
      if not cam then return nil end
      if f.h then
        local dx = f.x + 0.5 - (cam.x + (cam.heroX or 0) / 16)
        local dz = f.y + 0.5 - (cam.z + (cam.heroZ or 0) / 16)
        local dy = f.h / 16 - (cam.y + (cam.heroY or 0) / 16)
        cam.x, cam.y, cam.z = cam.x + dx, cam.y + dy, cam.z + dz
      end
      if S.swing then cam.rx, cam.rz = swung(S, cam.rx or 1, cam.rz or 0) end
      cam.s, cam.c = steeper(cam.s, cam.c, f.pitch)
      return cam
    end
  end)
  wrap(RailCamera, "offset", function(offset)
    return function(cam, rail, x, y, upper)
      local f = framing
      if f and f.shadow and x == f.shadow.x and y == f.shadow.y then
        return (x + 0.5 - cam.x) * 16, f.shadow.h - cam.y * 16, (y + 0.5 - cam.z) * 16
      end
      -- the partner up on a tower or a cable, as high as it stands there
      local m = f and f.S.perch and f.S.mate
      if m and (x % 1 ~= 0 or y % 1 ~= 0) then
        local wx, wy = x, y
        if rail ~= nil then wx, wy = worldOf(f.S.field:railData(f.S.game.player.map), rail, x, y) end
        if wx and abs(wx - m.x) <= 1 and abs(wy - m.y) <= 1 then
          return (m.x + 0.5 - cam.x) * 16, m.h - cam.y * 16, (m.y + 0.5 - cam.z) * 16
        end
      end
      return offset(cam, rail, x, y, upper)
    end
  end)
  -- what the player is drawn as: the picture of whoever carries them, in the place where the game
  -- asks for one with a rod
  wrap(Fishing, "sprite", function(sprite)
    return function(scene, p, time)
      local own, f = sprite(scene, p, time)
      if own or not (framing and framing.pose) then return own, f end
      local pose = framing.pose
      framing.hero = framing.hero or { id = "player", alpha = 1, picture = function() return pose end }
      return framing.hero
    end
  end)
  wrap(GameRide, "sprite", function(sprite)
    return function(field, p, dir, time, moving, frame)
      if framing then moving, frame = framing.moving, framing.moving and gait(framing.S.way or 0) or 0 end
      return sprite(field, p, dir, time, moving, frame)
    end
  end)
  -- (the one that looks the same whoever it is gives way to the one that swims)
  wrap(GameRide, "draw", function(draw)
    return function(scene, p, ...)
      if framing and framing.pose and GameRide.floating(p) then return end
      return draw(scene, p, ...)
    end
  end)
  wrap(Field, "cast", function(cast)
    return function(field, p, time)
      local list = cast(field, p, time)
      local f = framing
      if not f or not f.S.fly then return list end
      -- the shadow lies on whatever is right below: a street, a roof, the sea
      local out = {}
      for i, one in ipairs(list) do out[i] = one end
      f.shadow = { x = f.x + 1e-7, y = f.y + 1e-7, h = (f.S.fly.below or 0) + 0.5 }
      out[#out + 1] = { id = "free_roam_shadow", kind = "local", texture = 1, dir = "down", frame = 0, x = f.shadow.x, y = f.shadow.y, lift = 0,
        picture = nothing }
      return out
    end
  end)

  -- FLY of the party menu: over the land, or the game's own way
  wrap(FieldMoves, "use", function(use)
    return function(g, id, mon, switchPage)
      local S = state(g)
      if id ~= 19 then
        if (S.fly or S.perch) and (id == 91 or id == 57 or id == 15 or id == 70 or id == 127 or id == 230 or id == 291) then
          return g:say("It wouldn't reach the ground from up here.")
        end
        if id == 57 then S.swimmer = mon end
        return use(g, id, mon, switchPage)
      end
      local slot
      for i, own in ipairs(g.player.party) do if own == mon then slot = i end end
      if V.option("flight", true) == false or not slot or S.fly or not A.canFly(mon, g) or A.refusal(g) then
        return use(g, id, mon, switchPage)
      end
      -- (nowhere to go by the town map from here)
      if not (zone(g) or {}).fly then S.after = function() A.takeoff(g, slot) end return true end
      local Menus = require("src.core.game5.menu.Services")
      local pick = Menus.ask(g, "Fly how?", { "FLIGHT", "MAP", "CANCEL" }, 1)
      if pick == 1 then S.after = function() A.takeoff(g, slot) end return true end
      if pick == 2 then return use(g, id, mon, switchPage) end
      return false
    end
  end)
  -- who answers at the water or a tree: one that has the move from the Bag as well
  Fields.install(wrap, A)
  wrap(Services, "fly", function(fly)
    return function(g, ...)
      local S = state(g)
      local done = fly(g, ...)
      if done then
        S.fly, S.perch, S.mate, S.ride, S.body, S.steps = nil, nil, nil, nil, nil, nil
        V.emit("fly", { map = (...) })
      end
      return done
    end
  end)
end

function A.remove()
  Wilds.release()
  Scenery.stop()
  for i = #(A.undo or {}), 1, -1 do A.undo[i]() end
  A.undo, A.state = {}, nil
  if rawget(Game5, "freeRoamUndo") == A.remove then rawset(Game5, "freeRoamUndo", nil) end
end

return A
