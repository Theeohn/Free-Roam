-- (1.3.5) alternate forms draw their own sheet, and count as their base species
local root = arg[1] or "."
local V = { generation = 1 }
local exportsBy = {}
V.mod = { find = function(id) return exportsBy[id] and { id = id, exports = exportsBy[id] } or nil end }
local M = assert(loadfile(root .. "/lib/mount.lua"))(V)

local passed, failed = 0, 0
local function check(ok, what, got)
  if ok then passed = passed + 1
  else failed = failed + 1; print("  FAIL " .. what .. " got " .. tostring(got)) end
end

local game = { data = { pokemon = {
  NINETALES = { dex = 38 },
  NINETALES_ALOLA = { dex = 20007, baseDex = 38, form = "ALOLA" },
  UNOWN = { dex = 201 },
} } }
for _, gen in ipairs({ 1, 2 }) do
  local form, base = { species = "NINETALES_ALOLA" }, { species = "NINETALES" }
  check(M.artKey(gen, game, form) == "038-alola", "a form's own sheet", M.artKey(gen, game, form))
  check(M.national(gen, game, form) == 38, "a form is its base species", M.national(gen, game, form))
  check(M.artKey(gen, game, base) == 38, "a base species by number", M.artKey(gen, game, base))
end
local EP = { unownLetter = function() return 3 end }
check(M.artKey(2, game, { species = "UNOWN", dvs = {} }, EP) == "201-c", "an Unown's letter")

-- Gen 3: the form is the species slot National Dex registered
exportsBy.national_dex_gen3 = {
  idOfSlot = function(slot) return slot == 1090 and "DARUMAKA_GALAR" or "OTHER" end,
  listForms = function() return { { id = "DARUMAKA_GALAR", baseDex = 554, form = "GALAR" } } end,
}
check(M.artKey(3, game, { species = 1090 }) == "554-galar", "a Gen 3 form slot", M.artKey(3, game, { species = 1090 }))
check(M.artKey(3, game, { species = 25 }) == 25, "a Gen 3 base slot", M.artKey(3, game, { species = 25 }))

print(("forms: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
