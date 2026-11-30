-- boot Free Roam on each generation through the engine's modkit loader and
-- report load errors, install warnings and which seams were patched
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local Sdk = require("tests.modkit.sdk")
local MOD = arg[1] or "mods/Free-Roam"
for gen = 1, 3 do
  local opts = { generation = gen }
  if gen == 3 then opts.data = Sdk.gen3Data() end
  local r = Sdk.loadMod(MOD, opts)
  for _, e in ipairs(r.errors or {}) do print("LOAD ERROR", gen, e) end
  local ex = r.loader.exports["Free-Roam"]
  print(("gen%d exports=%s version=%s gen=%s active=%s"):format(gen, tostring(ex ~= nil),
    ex and tostring(ex.version), ex and tostring(ex.generation),
    ex and tostring(ex.active and ex.active())))
  local probes = {
    { "src.world.OverworldController", "freeRoamHook" }, { "src.world.Player", "freeRoamDrawHook" },
    { "src.world.PikachuFollower", "freeRoamPaceHook" }, { "src.world.gen2.World", "freeRoamHook" }, { "src.world.game3.Follower", "freeRoamPaceHook" },
    { "src.world.gen2.Follower", "freeRoamPaceHook" }, { "src.core.game3.player", "freeRoamHook" },
    { "src.core.game3.ow_sprites", "freeRoamDrawHook" }, { "src.render.Renderer", "freeRoamSmoothHook" },
    { "src.core.TouchControls", "freeRoamTouchHook" },
  }
  local on = {}
  for _, p in ipairs(probes) do
    local m = package.loaded[p[1]]
    if type(m) == "table" and m[p[2]] then on[#on + 1] = p[1]:match("[^.]+$") .. (p[2] == "freeRoamPaceHook" and "(pace)" or "") end
  end
  print("  hooks: " .. table.concat(on, " "))
  r.release()
end
