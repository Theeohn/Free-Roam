-- The GBA roof lists (lib/perch_gba.lua): roofs, never a building's face.
-- Checked against FireRed's Celadon and Saffron, and Emerald's Mauville and
-- Fortree (the disassemblies' metatiles):
--   luajit perch_gba.lua <mod dir>
local dir = assert(arg[1])
local P = dofile(dir .. "/lib/perch_gba.lua")
local pass, fail = 0, 0
local function check(ok, what)
  if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. what) end
end
local function has(list, id)
  for _, v in ipairs(list or {}) do if v == id then return true end end
  return false
end
local cel = P.frlg.celadoncity
check(type(cel) == "table" and #cel > 0, "FireRed / LeafGreen: Celadon's tileset is listed")
-- the condominiums' roof: its top, middle and eave rows
check(has(cel, 0x2e0) and has(cel, 0x2e1) and has(cel, 0x2e8), "Celadon: a building's roof, down to its eave")
-- its face: the rows of windows under the eave, walled in at both ends
check(not has(cel, 0x308) and not has(cel, 0x309) and not has(cel, 0x2f2) and not has(cel, 0x30a),
  "Celadon: the rows of windows down its face are not roof")
check(not has(cel, 0x298) and not has(cel, 0x2a0), "Celadon: a column of windows is not roof")
-- the Pokemon Center: its whole roof (the General tileset's)
check(has(P.frlg.general, 0x048) and has(P.frlg.general, 0x051), "the Pokemon Center: both rows of its roof")
-- Saffron's houses (FireRed): their roofs, not their windows
check(has(P.frlg.saffroncity, 0x29d) and has(P.frlg.saffroncity, 0x2a5) and not has(P.frlg.saffroncity, 0x298),
  "Saffron: the houses' roofs, never their windows")
-- Mauville's pink houses (Emerald), their whole roof, edges too
check(has(P.emerald.mauville, 0x28b) and has(P.emerald.mauville, 0x28c) and has(P.emerald.mauville, 0x28d),
  "Mauville: the pink houses' whole roofs")
-- Fortree's lone palms: their 3 x 2 crowns, on every Hoenn game
for _, fam in ipairs({ "rs", "emerald" }) do
  local ft = P[fam].fortree
  check(has(ft, 0x248) and has(ft, 0x249) and has(ft, 0x24a) and has(ft, 0x250) and has(ft, 0x251)
    and has(ft, 0x252), fam .. ": Fortree's lone trees' crowns")
  check(not has(ft, 0x241), fam .. ": not their trunks")
end
-- every list is ids, sorted, no duplicates
for _, fam in ipairs({ "rs", "emerald", "frlg" }) do
  for name, ids in pairs(P[fam]) do
    local ok = true
    for i = 2, #ids do if ids[i] <= ids[i - 1] then ok = false end end
    check(ok, fam .. "." .. name .. ": sorted, no duplicates")
  end
end
print(("perch_gba: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
