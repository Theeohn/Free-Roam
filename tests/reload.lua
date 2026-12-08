-- A second load of the mods in the same run (the dev build's F5 hot reload,
-- src/dev/HotReload.lua) on each generation: the walk and FLIGHT stay
-- installed, the hooks already in the engine are the same ones (no second
-- set), FLIGHT's mod hooks are made again on the new loader, and the options
-- read are the new mod's.
--   luajit mods/Free-Roam/tests/reload.lua   (from the engine repo root,
--   with Free Roam at mods/Free-Roam)
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local Sdk = require("tests.modkit.sdk")
local GameVersion = require("src.core.GameVersion")
local pass, fail = 0, 0
local function check(cond, msg, extra)
  if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. msg, extra ~= nil and tostring(extra) or "") end
end

local GAMES = { { "yellow", 1, "src.world.OverworldController" }, { "crystal", 2, "src.world.gen2.World" },
  { "emerald", 3, "src.core.game3.player" } }
for _, g in ipairs(GAMES) do
  local id, gen, anchorName = g[1], g[2], g[3]
  GameVersion.set(id)
  local function boot()
    local opts = { generation = gen }
    if gen == 3 then opts.data = Sdk.gen3Data() end
    local ok, r = pcall(Sdk.loadMods, { "mods/Free-Roam" }, opts)
    check(ok, id .. ": boots", not ok and r or nil)
    return ok and r or nil
  end
  local r1 = boot()
  local ex1 = r1 and r1.loader.exports["Free-Roam"]
  local anchor = require(anchorName)
  local hookAfter1 = anchor.freeRoamHook
  local live1 = rawget(anchor, "freeRoamLive")
  local mod1 = live1 and live1.mod
  check(ex1 and #ex1._internal.warnings == 0, id .. ": first load, no warnings")
  check(ex1 and ex1._internal.flight ~= nil, id .. ": first load, FLIGHT up")
  check(type(live1) == "table", id .. ": the live install is kept on " .. anchorName)
  if r1 then r1.release() end

  local r2 = boot()
  local ex2 = r2 and r2.loader.exports["Free-Roam"]
  if ex2 then
    for _, w in ipairs(ex2._internal.warnings) do print("  WARN", w) end
    check(#ex2._internal.warnings == 0, id .. ": reload, no warnings")
    check(ex2._internal.flight ~= nil and ex2.flight.enabled(), id .. ": reload, FLIGHT up")
    check(ex2._internal.arm == ex1._internal.arm, id .. ": reload keeps the installed arm")
    check(ex2._internal.arm.active ~= nil, id .. ": reload's arm has its live exports")
    check(anchor.freeRoamHook == hookAfter1, id .. ": no second set of engine hooks")
    check(rawget(anchor, "freeRoamLive") == live1, id .. ": the same live install")
    -- FLIGHT's mod hooks now hang on the new loader
    local chain = r2.loader.hooks.chains["ui.party.submenu"] or {}
    local mine = false
    for _, e in ipairs(chain) do if e.owner == "Free-Roam" then mine = true end end
    check(mine, id .. ": FLIGHT's party-menu hook on the new loader")
    -- options are read from the new mod
    local m2 = live1.mod
    check(m2 ~= nil and m2 ~= mod1, id .. ": the live install reads the new mod")
    local okSet = pcall(m2.options.set, m2.options, "flight", false)
    if okSet then
      check(ex2.flight.enabled() == false, id .. ": an option set on the new mod is seen")
      pcall(m2.options.set, m2.options, "flight", true)
    end
    check(ex2.version == ex1.version, id .. ": same version")
    -- perched through a reload: the perch's collision link is on the new loader
    do
      local F0 = ex2._internal.flight
      F0.state.perch = { kind = "roof", mapKey = "X" }
      F0.install()
      local ch = r2.loader.hooks.chains["movement.collision"] or {}
      local n = 0
      for _, e in ipairs(ch) do if e.owner == "Free-Roam" then n = n + 1 end end
      check(n >= 1, id .. ": perched through a reload, the perch link is on the new loader", n)
      F0.endPerch("test")
    end
    -- a new game (the save.created event) and a load end a flight, a perch
    -- and a surf ride, on the new loader's events
    local Runtime = require("src.mods.Runtime")
    local F = ex2._internal.flight
    for _, ev in ipairs({ "save.created", "save.loaded" }) do
      local landed = nil
      local okL = pcall(function()
        r2.loader.events:on("mod.Free-Roam.flight_landed", function(e) landed = e and e.reason end)
      end)
      F.state.phase, F.state.perch = "air", { kind = "roof" }
      F.state.surf.mon, F.state.surf.on = { species = 1 }, true
      Runtime.emit(ev, { save = {} })
      check(F.state.phase == "idle", id .. ": " .. ev .. " ends a flight", F.state.phase)
      check(F.state.perch == nil, id .. ": " .. ev .. " ends a perch")
      check(F.state.surf.mon == nil and not F.state.surf.on, id .. ": " .. ev .. " ends a surf ride")
      if okL and landed ~= nil then
        check(landed == (ev == "save.created" and "save.new_game" or ev), id .. ": reason " .. tostring(landed))
      end
    end
  end
  if r2 then r2.release() end
end
print(("reload: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
