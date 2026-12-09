package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local Sdk = require("tests.modkit.sdk")
local list = {}
for p in (arg[1]):gmatch("[^,]+") do list[#list + 1] = p end
for gen = 1, 3 do
  local opts = { generation = gen }
  if gen == 3 then opts.data = Sdk.gen3Data() end
  local ok, r = pcall(Sdk.loadMods, list, opts)
  if not ok then print("gen" .. gen .. " BOOT FAILED", r) else
    for _, e in ipairs(r.errors or {}) do print("gen" .. gen .. " ERR", (tostring(e):gsub("0x%x+", "@"))) end
    local fr = r.loader.exports["Free-Roam"]
    print(("gen%d free-roam gen=%s active=%s warnings=%s"):format(gen, fr and tostring(fr.generation),
      fr and tostring(fr.active()), fr and fr._internal.warnings and #fr._internal.warnings or "n/a"))
    for id, m in pairs(r.loader.mods) do
      print(("gen%d   mod %-24s %s"):format(gen, id, tostring(m.state or m.status or (r.loader.exports[id] and "exports") or "-")))
    end
    r.release()
  end
end
