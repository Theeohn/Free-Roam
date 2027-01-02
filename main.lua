-- Free Roam: omni-directional movement on the ordinary 2D overhead map, for
-- Generation 1, 2 and 3 of the recomp, and (1.9.9) for HeartGold and SoulSilver,
-- whose arm is lib/gen4 with files of its own (see the end of the options).
--
-- The engine walks a grid -- a fixed number of frames per cell, four
-- directions, input locked mid-step. This mod replaces that WALK and nothing
-- else. The player moves at any angle and slides along whatever they graze.
-- Nothing about the CAMERA changes: no free look, no pitch, no 3D. The view
-- stays the flat overhead one the engine always drew, following the player the
-- way it always did. (That is the whole point of writing this fresh rather
-- than lifting it out of the voxel mod, whose free walk only exists WHILE its
-- first/third-person camera is driving -- see README.)
--
-- Input shape:
--   keys / d-pad   the eight compass directions; down+left is a true 45-degree
--                  walk, not a stair-step; opposite keys cancel.
--   left stick     a full 360, read off the raw analog axes.
--   speed          CONSTANT whatever the deflection: the stick chooses a
--                  heading, never a velocity. Pace is taken from the engine's
--                  OWN step length, so the bicycle, Gen 3's running shoes, the
--                  Mach/Acro bikes and any movement.speed hook all carry
--                  through on their own rather than being restated here.
--
-- THE GRID IS STILL THE GAME. Every fact the world cares about is a fact about
-- cells -- what blocks, what warps, what rustles, what bites. This mod keeps
-- the player's logical cell synced to wherever the free walk stands and reuses
-- the engine's OWN per-generation machinery for every one of those questions.
-- It does that by patching, per generation, the real native module that owns
-- movement -- never the Gen-1-shaped compat facade, which has no pre-step seam
-- on Gold or FireRed. One arm per generation, because the three engines do not
-- share a movement shape:
--
--   Gen 1   src.world.OverworldController IS the live overworld; its
--           handleInput is the single choke point the grid walk reads the pad
--           through, so the arm wraps it and runs a pixel-continuous body.
--   Gen 2   src.world.gen2.World's stepBody runs once a frame; the arm moves
--           the body continuously inside it (the same model the Gen 1 arm
--           uses), keeps the cell honest through the engine's own landing
--           events, and leaves scripts, surf, ice and Cycling Road native.
--   Gen 3   src.core.game3.player's Player.update reads the pad and
--           Player.tryMove(dir, game, run, input) is the authentic single
--           step; the arm neuters the native direction read, lets update run
--           all its gates, and fires tryMove once per cell crossed.
--
-- A party follower walks free as well (0.6.0, lib/trail + lib/follow): it
-- follows the player's real path, one cell behind, on every generation and
-- for the follower mods that ride the engine's follower or bring their own.
--
-- Nothing here writes save state, rolls encounters or decides what a warp
-- does. It moves a point, keeps the cell honest, and lets the engine be the
-- engine. Turn the option off, or let any native assumption fall through, and
-- the grid walk is back on the next frame.

local mod = ...

-- ------- which generation are we on?
--
-- GameVersion is generation-neutral (it is what the loader itself reads to
-- pick a compat arm), so requiring it is safe on every boot. Absent / failing
-- reads as Gen 1, the engine's own default.
local function generation()
  -- the loader stamps the boot's generation on the mod object (the same
  -- value it built itself from GameVersion); GameVersion is the fallback
  -- for engines that predate the field
  local stamped = tonumber(mod.generation)
  if stamped and stamped >= 1 and stamped <= 5 then return stamped end
  local ok, GameVersion = pcall(require, "src.core.GameVersion")
  if ok and GameVersion and type(GameVersion.generation) == "function" then
    local n = GameVersion.generation()
    if n == 2 or n == 3 or n == 4 or n == 5 then return n end
  end
  return 1
end
local GENERATION = generation()

-- ------- one mod for every generation (1.9.9)
--
-- The DS games only load mods made for the third version of the mod API. On the
-- games before them that version hands every hook and event over in a form of
-- its own; what this mod's arms were written and tested on is the form the
-- engine itself passes round. So there they get the engine's own two buses,
-- under this mod's name, and nothing else about them changes.
if GENERATION < 4 and (tonumber(mod.api) or 3) >= 3 then
  local okR, Runtime = pcall(require, "src.mods.Runtime")
  if okR and type(Runtime) == "table" and Runtime.hooks and Runtime.events then
    local id = mod.id or "Free-Roam"
    local own = "mod." .. id .. "."
    local inner = mod
    mod = setmetatable({
      hooks = {
        wrap = function(_, name, fn, priority) return Runtime.hooks:wrap(name, fn, priority, id) end,
      },
      events = {
        on = function(_, name, fn, priority) return Runtime.events:on(name, fn, priority, id) end,
        once = function(_, name, fn, priority) return Runtime.events:once(name, fn, priority, id) end,
        emit = function(_, name, payload)
          assert(type(name) == "string" and name:sub(1, #own) == own, "a mod's event is named after it")
          return Runtime.events:emit(name, payload)
        end,
      },
    }, { __index = inner, __newindex = inner })
  end
end

-- ------- the mod namespace
--
-- lib/ modules are loaded with mod:read + load, the sandbox-approved way: a
-- mod directory is not on package.path and may live inside a mounted archive
-- plain require cannot reach. Each module is loaded once, handed V as its
-- vararg (`local V = ...`).
local V = { mod = mod }

local modules = {}
function V.require(name)
  local hit = modules[name]
  if hit ~= nil then return hit end
  local source = mod:read("lib/" .. name .. ".lua")
  if not source then
    error("free_roam: lib/" .. name .. ".lua is missing -- reinstall the mod", 0)
  end
  local chunk, err = load(source, "=free_roam/lib/" .. name)
  if not chunk then
    error("free_roam: lib/" .. name .. " did not compile: " .. tostring(err), 0)
  end
  local value = chunk(V)
  modules[name] = value
  return value
end

-- ------- options (the same on every game)
local rows = {
  { key = "enabled",   label = "FREE ROAM",     type = "toggle", default = true },
  { key = "analog",    label = "STICK 360",     type = "toggle", default = true },
  { key = "diagonals", label = "KEY DIAGONALS", type = "toggle", default = true },
  { key = "touchpad",  label = "TOUCHPAD",      type = "choice", default = "360",
    choices = { { "DEFAULT", "default" }, { "DIAGONAL", "diagonal" }, { "360", "360" } } },
  { key = "truePace",  label = "TRUE PACE",     type = "toggle", default = false },
  -- FLY from the party menu asks FLIGHT (fly over the overworld, off the
  -- grid: lib/flight) or MAP (the game's own FLY); OFF keeps the game's FLY
  { key = "flight",    label = "FLIGHT",        type = "toggle", default = true },
  -- surfing, the Pokemon you surf on is drawn under you (lib/flight's surf
  -- ride); OFF keeps the game's own surf sprite
  { key = "surf",      label = "SURF RIDE",     type = "toggle", default = true },
  -- (1.3.0) the Pokedex heights count: a Pokemon under 3'00" can't be
  -- ridden, under 2'06" can't fly you (FLIGHT, or the game's own FLY), under
  -- 2'00" can't surf you (lib/size); OFF: any size carries you
  { key = "trueSpecies", label = "TRUE SPECIES", type = "toggle", default = true },
}
-- (HeartGold and SoulSilver) the land between the routes: lib/openland_ds
local KANTO = false
if GENERATION == 3 then
  pcall(function() KANTO = mod.content.maps:get("FR_ROUTE_1") ~= nil end)
end
if GENERATION == 1 or GENERATION == 2 or GENERATION == 4 or KANTO then rows[#rows + 1] = { key = "openLand", label = "OPEN LAND", type = "toggle", default = true } end
mod.options:define(rows)

-- ------- logging
--
-- The loader's mod.log is a table of methods (info / warn / error), not a
-- function. Up to 0.5.21 the install failure handlers below called it as
-- mod.log("..."), which itself raised "attempt to call a table value", so a
-- failed install took the whole mod down with the wrong error instead of
-- standing down with the right one.
local warned = {}
V.warnings = {}

-- a module of the running game's (1.6.0: a mod's own package.loaded is empty,
-- so it is asked for by name; another generation's is never loaded for it)
function V.loaded(name)
  local gen = V.generation or 1
  if (name:find("game3", 1, true) or name:find("Game3", 1, true)) and gen ~= 3 then return nil end
  if (name:find("gen2", 1, true) or name:find("Game2", 1, true)) and gen ~= 2 then return nil end
  local list = type(package) == "table" and package.loaded
  local got = type(list) == "table" and list[name] or nil
  if got == nil then
    local ok, mod = pcall(require, name)
    got = ok and mod or nil
  end
  return type(got) == "table" and got or nil
end

function V.warn(label, err)
  local line = tostring(label) .. ": " .. tostring(err)
  V.warnings[#V.warnings + 1] = line
  local log = mod.log
  if type(log) == "table" and type(log.warn) == "function" then
    log:warn("%s", line)
  elseif type(log) == "function" then
    log("free_roam " .. line)
  end
end

-- once per label: for anything that can fail every frame
function V.warnOnce(label, err)
  if warned[label] then return end
  warned[label] = true
  V.warn(label, err)
end

-- pcall that logs the failure once per label instead of dropping it
function V.try(label, fn, ...)
  local ok, a, b, c = pcall(fn, ...)
  if not ok then V.warnOnce(label, a); return nil end
  return a, b, c
end

function V.option(key, default)
  -- a failed read falls back to the default (the normal walk), and says so
  local ok, value = pcall(mod.options.get, mod.options, key)
  if not ok then V.warnOnce("option." .. tostring(key), value); return default end
  if value == nil then return default end
  return value
end

V.core = V.require("core")
V.generation = GENERATION

-- ------- HeartGold and SoulSilver (1.9.9), Black and White (1.9.91)
--
-- Their field is a 3D one with a camera, a motion and heights of its own, and
-- hands all of that to one arm: nothing of the older games' FLIGHT, seats or
-- smooth scroll is loaded.
if V.generation >= 4 then
  local DS = V.generation
  local arm = V.require(DS == 5 and "gen5" or "gen4")
  local ok, err = pcall(arm.install)
  if not ok then
    pcall(arm.remove)
    V.warn("install", err)
  end
  -- (the engine's own functions are put back when the game is left)
  mod.events:on("session.ending", function() arm.remove() end)
  mod.exports.version = "1.9.99"
  mod.exports.generation = DS
  mod.exports.hmBadges = { rule = V.require("hm").rule, needed = function(move) return not V.require("hm").free(move) end }
  mod.exports.takeoff = arm.takeoff
  mod.exports.fieldMoves = true
  -- the same questions every other game's mod can ask (see below)
  local S = function() return arm.state or {} end
  mod.exports.active = function()
    return S().game ~= nil and S().game.player ~= nil and arm.free(S().game) and true or false
  end
  mod.exports.position = function()
    local s = S()
    local at = s.fly or s.perch or s.body
    if at then return at.x * 16 + 8, (at.z or at.y) * 16 + 8 end
  end
  mod.exports.follower = function()
    local m = S().mate
    if m then return m.x * 16 + 8, (m.z or m.y) * 16 + 8, m.dir end
  end
  local airborne = function() return S().fly ~= nil end
  mod.exports.flight = {
    enabled = function() return V.option("flight", true) ~= false end,
    airborne = airborne,
    phase = function()
      local f = S().fly
      return f and (f.phase == "land" and "descend" or f.phase) or "idle"
    end,
    mount = function()
      local f = S().fly
      if not f then return nil end
      if DS == 5 then return { species = f.mon.id, art = "wilds_of_hoenn" } end
      return { species = f.mon.species, art = "game", style = "HG/SS" }
    end,
    altitude = function() local f = S().fly return f and math.max(0, (f.h or f.y) - (f.below or 0)) or 0 end,
    quick = arm.quick,
    perch = function() local at = S().perch return at and at.kind or nil end,
  }
  mod.exports.isFlying = airborne
  mod.exports.ride = {
    riding = function() return S().ride ~= nil end,
    rideable = function(mon) return arm.carries(mon, "ride") end,
    start = function(mon)
      local game = S().game
      for slot, own in ipairs(game and game.player and game.player.party or {}) do
        if own == mon then return arm.ride(game, slot) end
      end
      return false
    end,
    stop = function() if S().game then arm.dismount(S().game) end end,
    carries = function(mon, kind) return arm.carries(mon, kind) end,
    canCarryFly = function(mon) return arm.canFly(mon) end,
  }
  -- the phone's d-pad as an 8-way / 360 heading (TOUCHPAD)
  V.try("touch install", function() V.require("touch").install() end)
  -- Kanto Gear's Flight app. (All it wants of FLIGHT is these three)
  V.flight = { enabled = mod.exports.flight.enabled, quick = arm.quick, Mount = { find = function(id)
    local okF, found = pcall(mod.find, id)
    return okF and type(found) == "table" and type(found.exports) == "table" and found or nil
  end } }
  V.flightArm = arm
  -- (1.9.91) its achievements, when Recomp Achievements is there
  local okAch, ach = pcall(V.require, "achievements")
  if okAch then
    V.ach = ach
    V.try("achievements install", function()
      V.require("ach_ds").start(ach, arm)
      ach.connect()
    end)
  else V.warn("achievements load", ach) end
  V.try("gear install", function() V.require("gear").install() end)
  mod.exports._internal = { core = V.core, generation = DS, arm = arm, warnings = V.warnings }
  do return end
end

-- FireRed and LeafGreen: the land between the routes, and the sea with the Sevii Islands. Maps
-- like any other, so they are given to the engine now (OPEN LAND counts from the next start)
if KANTO and V.option("openLand", true) ~= false then
  V.openland = V.try("openland load", V.require, "openland_frlg") or nil
  if V.openland and not V.try("openland register", V.openland.register, mod.content) then V.openland = nil end
end

-- Gold, Silver and Crystal: Johto and Kanto with the land between their routes (lib/openland_gsc),
-- and Red, Blue and Yellow: Kanto (lib/openland_gen1).
-- It goes into the game's tables as soon as they are there
if (GENERATION == 1 or GENERATION == 2) and V.option("openLand", true) ~= false then
  V.openland = V.try("openland load", V.require, GENERATION == 1 and "openland_gen1" or "openland_gsc") or nil
  if V.openland and mod.events and mod.events.on then
    pcall(mod.events.on, mod.events, "game.ready", function()
      local game = mod.game
      if game then V.try("openland add", V.openland.add, game) end
    end)
  end
end

-- FLIGHT (1.0.0): generation-neutral, handed an adapter by the arm below.
-- Loaded first so each arm can wire its seams to it; a failure here leaves
-- Free Roam exactly as it was, without FLIGHT.
local okFlight, flightOrErr = pcall(V.require, "flight")
if okFlight then
  V.flight = flightOrErr
else
  V.warn("flight load", flightOrErr)
end

-- the sub-pixel remainder the Gen 1 pixel walk drops when it writes a
-- whole-pixel player position; the smooth-scroll wrap rides it onto the world
-- blit so the camera scrolls between game-pixels. Zero on every other arm.
V.subpixel = { x = 0, y = 0 }

-- ------- dispatch: one arm, requiring only its own generation's natives
--
-- The require of each arm is lazy and branch-local, so a Gen 2 boot never
-- names src.world.OverworldController (a Gen-1-only module the loader would
-- otherwise reroute to the facade) and a Gen 1 boot never names a gen2/game3
-- tree. A failed install leaves the grid walk untouched rather than a
-- half-patched engine.
local arm
if V.generation == 2 then
  arm = V.require("gen2")
elseif V.generation == 3 then
  arm = V.require("gen3")
else
  arm = V.require("gen1")
end

-- A reload of the mods in the same run (the dev build's F5 hot reload) finds
-- this arm's hooks already in the engine: they were made with the V of the
-- load before, and installing again would leave the new load with no walk
-- and no FLIGHT (Gen 2 / 3) or half a set of hooks (Gen 1). That V is kept on
-- the engine module the hooks hang on; it is handed this load's mod, options
-- and log, and FLIGHT's mod hooks (dropped with the old loader) are made
-- again on the new one.
local anchor = nil
do
  local okA, a = pcall(function() return arm.anchor and arm.anchor() end)
  if okA and type(a) == "table" then anchor = a end
end
local live = anchor and rawget(anchor, "freeRoamLive")
if type(live) == "table" and live.generation == V.generation and live.armModule then
  live.mod = mod
  live.warn, live.warnOnce, live.try, live.option = V.warn, V.warnOnce, V.try, V.option
  live.warnings = V.warnings
  V = live
  arm = live.armModule
  if V.flight then
    local okF, errF = pcall(V.flight.install)
    if not okF then V.warn("flight install", errF) end
  end
  -- RIDE's hooks and events are made again on this load's mod
  if V.ride then V.try("ride install", V.ride.install) end
  -- (the achievements' framework was reloaded too: connect to the new one)
  if V.ach then
    V.ach._use(nil, nil)
    V.try("achievements install", V.ach.install)
  end
else
  local ok, err = pcall(arm.install, V)
  if not ok then
    -- Never leave movement broken: report and stand down.
    V.warn("install", err)
  end

  -- FLIGHT's hooks (the party menu's FLY row, no save mid-air, no wild roll
  -- from the sky), once the arm has handed over its adapter
  if V.flight and V.flightArm then
    local okF, errF = pcall(V.flight.install)
    if not okF then V.warn("flight install", errF) end
  elseif V.flight then
    V.warn("flight install", "this generation's arm did not install; FLIGHT is off")
    V.flight = nil
  end

  -- RIDE (1.2.1): riding the follower, offered in the follower mods' own
  -- talk (lib/ride; nothing at all without a follower to ride)
  if V.flight then
    local okRide, rideOrErr = pcall(V.require, "ride")
    if okRide then
      V.ride = rideOrErr
      V.try("ride install", V.ride.install)
    else
      V.warn("ride load", rideOrErr)
    end
  end

  -- Free Roam's own achievements (1.2.0), when Recomp Achievements is
  -- installed (lib/achievements; nothing at all without it)
  local okAch, achOrErr = pcall(V.require, "achievements")
  if okAch then
    V.ach = achOrErr
    V.try("achievements install", V.ach.install)
  else
    V.warn("achievements load", achOrErr)
  end

  -- the phone d-pad as an 8-way / 360 heading (TOUCHPAD option)
  local okTouch, errTouch = pcall(function() return V.require("touch").install() end)
  if not okTouch then V.warn("touch install", errTouch) end

  -- sub-pixel smooth scroll (Gen 1 only in effect; a no-op where no remainder is
  -- reported). Guarded: a render-wrap failure must never break movement.
  local okScroll, errScroll = pcall(function() return V.require("smoothscroll").install() end)
  if not okScroll then V.warn("smoothscroll install", errScroll) end

  if ok and anchor then
    V.armModule = arm
    anchor.freeRoamLive = V
  end
end

-- ------- FIELD MOVES (1.4.0): a field move from a TM/HM in the bag, on every
-- game, always on (lib/fieldmoves; QoL Comp's FIELD MOVES, now part of Free
-- Roam's core)
do
  local okFM, fmOrErr = pcall(V.require, "fieldmoves")
  if okFM then
    V.fieldMoves = fmOrErr
    V.try("fieldmoves install", fmOrErr.install)
  else
    V.warn("fieldmoves load", fmOrErr)
  end
end

-- ------- Kanto Gear (1.6.0): the Flight app for its home screen (lib/gear)
if V.flight then
  local okGear, gearOrErr = pcall(V.require, "gear")
  if okGear then
    V.try("gear install", gearOrErr.install)
  else
    V.warn("gear load", gearOrErr)
  end
end

-- ------- exports (uniform across arms)
mod.exports.version = "1.9.99"
-- (Free Roam adds field-move rows itself: another mod that does the same can
-- stand back while this is true)
mod.exports.fieldMoves = V.fieldMoves ~= nil
mod.exports.generation = V.generation
-- (1.9.9) a mod that lets field moves be used without their Badge says so here,
-- and FLIGHT, landing to surf and the Story-progress block go by it (lib/hm)
mod.exports.hmBadges = { rule = V.require("hm").rule, needed = function(move) return not V.require("hm").free(move) end }
mod.exports.active = function()
  return V.option("enabled", true) ~= false and arm.active ~= nil and arm.active()
end
mod.exports.position = function()
  if not arm.position then return nil end
  return arm.position()
end
-- the free follower's spot (world px, its centre) and facing, or nil
mod.exports.follower = function()
  for _, rec in ipairs(arm.followers or {}) do
    local t = rec.active and rec.trail
    if t and t.fx then return t.fx, t.fz, t.facing end
  end
  return nil
end
-- FLIGHT: whether the player is in the air, the phase (idle | rise | air |
-- descend), the mount's species and the art source drawing it. Events:
-- mod.Free-Roam.flight_takeoff { species, level, art } and
-- mod.Free-Roam.flight_landed { reason, x, y, species, perch }, reason one of
-- landed | perched | fly | warp | failed | world.blacked_out |
-- battle.started | save.loaded | save.new_game (perch: "roof" | "rock" | "top" when
-- set down on one), and mod.Free-Roam.flight_perch_left { reason } (walked |
-- warp | world.blacked_out | save.loaded | save.new_game).
mod.exports.flight = {
  enabled = function() return V.flight ~= nil and V.flight.enabled() end,
  airborne = function() return V.flight ~= nil and V.flight.airborne() end,
  phase = function() return V.flight and V.flight.phase() or "idle" end,
  mount = function()
    local S = V.flight and V.flight.state
    if not (S and S.phase ~= "idle") then return nil end
    return { species = S.species, art = S.art and S.art.source or nil,
      style = S.art and S.art.style or nil }
  end,
  altitude = function() return V.flight and V.flight.altitude() or 0 end,
  -- (1.5.0) while casting from the air: the rod tip's x, y in world px (the
  -- space of the player's px / py) and how many px the rider is above the
  -- ground; nil when not flying and fishing. For a fishing mod that throws
  -- its own lure (Angler's Cove): throw it from here, not from the shadow
  castOrigin = function()
    if not (V.flight and V.flight.castOrigin) then return nil end
    return V.flight.castOrigin()
  end,
  -- (1.6.0) one press: takes off on the first Pokemon in the party that can
  -- fly the player, with no menu or question; in the air, lands (as B). True
  -- when the press was taken
  quick = function() return V.flight ~= nil and V.flight.quick() end,
  -- on a roof, a rock or a clifftop: "roof" | "rock" | "top", else nil
  perch = function()
    local S = V.flight and V.flight.state
    return S and S.perch and S.perch.kind or nil
  end,
}
-- RIDE (1.2.1): on the follower's back, and whether a Pokemon can carry the
-- player at all (3 feet or taller: lib/ride)
mod.exports.ride = {
  riding = function() return V.ride ~= nil and V.ride.riding() end,
  rideable = function(mon) if not V.ride then return false end return V.ride.rideable(mon) end,
  start = function(mon) if not V.ride then return false end return V.ride.start(mon) end,
  stop = function() if V.ride then V.ride.stop("dismount") end end,
  -- (1.3.0) big enough to carry the player: kind "ride" (3'00"), "fly"
  -- (2'06") or "surf" (2'00"); and FLIGHT's whole rule (FLY, and the size)
  carries = function(mon, kind)
    if not V.flight then return false end
    local Z = V.flight.size()
    if not Z then return true end
    return Z.carries(mon, kind)
  end,
  canCarryFly = function(mon) if not V.flight then return false end return V.flight.canCarryFly(mon) end,
}
-- (the Free Fly family's name for the same question, for mods that ask it)
mod.exports.isFlying = mod.exports.flight.airborne

-- named for the suite: the pure core and the active arm's internals, so each
-- generation's walk can be driven headlessly
mod.exports._internal = { openland = V.openland,
  core = V.core,
  generation = V.generation,
  arm = arm,
  subpixel = V.subpixel,
  warnings = V.warnings,
  followers = arm.followers,
  flight = V.flight,
  achievements = V.ach,
  ride = V.ride,
}
