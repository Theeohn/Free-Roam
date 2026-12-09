-- boot Free Roam on each generation through the engine's modkit loader:
-- load errors, install warnings, the FLIGHT seams patched, the option and hooks
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local Sdk = require("tests.modkit.sdk")
local MOD = arg[1] or "mods/Free-Roam"
local fail = 0
for gen = 1, 3 do
  local opts = { generation = gen }
  if gen == 3 then opts.data = Sdk.gen3Data() end
  local r = Sdk.loadMod(MOD, opts)
  for _, e in ipairs(r.errors or {}) do print("LOAD ERROR", gen, e); fail = fail + 1 end
  local ex = r.loader.exports["Free-Roam"]
  local I = ex and ex._internal
  for _, w in ipairs((I and I.warnings) or {}) do print("  WARN", gen, w); fail = fail + 1 end
  local probes = {
    [1] = { { "src.world.OverworldController", "freeRoamFlightHook" }, { "src.world.Player", "freeRoamRideHook" },
            { "src.world.PikachuFollower", "freeRoamFlightHook" } },
    [2] = { { "src.world.gen2.World", "freeRoamFlightHook" }, { "src.world.gen2.Player", "freeRoamRideHook" },
            { "src.world.gen2.Follower", "freeRoamFlightHook" } },
    [3] = { { "src.core.game3.trainer_sight", "freeRoamFlightHook" }, { "src.core.game3.field", "freeRoamFlightHook" },
            { "src.core.game3.ow_sprites", "freeRoamRideHook" }, { "src.render.SpriteRenderer", "freeRoamRideHook" },
            { "src.world.game3.Follower", "freeRoamFlightHook" }, { "src.core.game3.field_effects", "freeRoamSurfRideHook" } },
  }
  local on, off = {}, {}
  for _, p in ipairs(probes[gen]) do
    local m = package.loaded[p[1]]
    local name = p[1]:match("[^.]+$") .. "." .. p[2]
    if type(m) == "table" and m[p[2]] then on[#on + 1] = name else off[#off + 1] = name end
  end
  local schema = r.loader.optionSchemas["Free-Roam"] or {}
  local flightRow
  local surfRow
  for _, row in ipairs(schema) do
    if row.key == "flight" then flightRow = row end
    if row.key == "surf" then surfRow = row end
  end
  -- FLIGHT and SURF RIDE both start ON
  if not (flightRow and flightRow.default == true and surfRow and surfRow.default == true
          and surfRow.label == "SURF RIDE") then
    print("  options: FLIGHT / SURF RIDE not both ON by default")
    fail = fail + 1
  end
  local chain = r.loader.hooks.chains["ui.party.submenu"]
  local saveChain = r.loader.hooks.chains["save.write"]
  print(("gen%d version=%s flight=%s arm=%s option=%s default=%s submenuHook=%s saveHook=%s")
    :format(gen, ex and ex.version, tostring(I and I.flight ~= nil), tostring(ex and ex.flight ~= nil),
      tostring(flightRow and flightRow.label), tostring(flightRow and flightRow.default),
      tostring(chain ~= nil and #chain > 0), tostring(saveChain ~= nil and #saveChain > 0)))
  print("  flight seams on:  " .. table.concat(on, " "))
  if #off > 0 then print("  flight seams OFF: " .. table.concat(off, " ")); fail = fail + #off end
  r.release()
end
print(fail == 0 and "BOOT OK" or ("BOOT PROBLEMS: " .. fail))
