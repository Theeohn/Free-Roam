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
-- rocks: the small round ones only (not the pointed boulders, not quarter rocks)
for _, fam in ipairs({ "rs", "emerald" }) do
  local g = P.rocks[fam].general
  check(has(g, 0xe0) and has(g, 0xe2) and has(g, 404), fam .. ": the small round rocks are rocks")
  check(not has(g, 0x17d) and not has(g, 0x150), fam .. ": the pointed boulders and quarter rocks are not")
  check(has(P.rocks[fam].fallarbor, 0x219), fam .. ": Route 113's ash-grey rock")
end
check(has(P.rocks.frlg.general, 0x9f) and has(P.rocks.frlg.general, 0xaf), "FireRed: the small round rocks")
check(not has(P.rocks.frlg.general, 0xa8) and not has(P.rocks.frlg.general, 0x98), "FireRed: the pointed boulders are not")
check(has(P.rocks.frlg.seviiislands45, 0x309), "Five Island's grey rocks")
check(P.rocks.frlg.seviiislands67 == nil, "Six / Seven Island list none (their ids there are cliffs)")
for _, fam in ipairs({ "rs", "emerald", "frlg" }) do
  for name, ids in pairs(P.rocks[fam]) do
    local ok = true
    for i = 2, #ids do if ids[i] <= ids[i - 1] then ok = false end end
    check(ok, "rocks." .. fam .. "." .. name .. ": sorted, no duplicates")
  end
end
-- clifftops: the flat tops, never the faces
for _, fam in ipairs({ "rs", "emerald" }) do
  check(has(P.tops[fam].general, 0x71), fam .. ": the pink mountain top")
  check(not has(P.tops[fam].general, 0x75) and not has(P.tops[fam].general, 0x73), fam .. ": not the cliff faces")
  check(has(P.tops[fam].fallarbor, 0x241) and has(P.tops[fam].sootopolis, 0x2d9), fam .. ": the olive and white tops")
end
local ft = P.tops.frlg.general
check(has(ft, 0x71) and has(ft, 0x6c) and has(ft, 0x7c), "FireRed: a mesa's inner top")
check(not has(ft, 0x69) and not has(ft, 0x79) and not has(ft, 0x70), "FireRed: not its outer slopes")
check(has(ft, 0x215) and not has(ft, 0x214), "FireRed: the wide rock's flat top, not a pointed one's")
check(has(P.tops.frlg.seviiislands123, 0x351), "Mt. Ember's grey terraces")
for _, fam in ipairs({ "rs", "emerald", "frlg" }) do
  for name, ids in pairs(P.tops[fam]) do
    local all = true
    for _, id in ipairs(ids) do if not has(P.walktops[fam][name] or {}, id) then all = false end end
    check(all, fam .. "." .. name .. ": every top is walkable top too (a walkable one rules the run out)")
  end
end
for _, fam in ipairs({ "rs", "emerald", "frlg" }) do
  for name, ids in pairs(P.tops[fam]) do
    local ok = true
    for i = 2, #ids do if ids[i] <= ids[i - 1] then ok = false end end
    check(ok, "tops." .. fam .. "." .. name .. ": sorted, no duplicates")
  end
end
-- building faces are never roof: the logo rows of the Pokemon Center and Mart
for _, fam in ipairs({ "rs", "emerald", "frlg" }) do
  local g = P[fam].general
  check(not has(g, 0x58) and not has(g, 0x59) and not has(g, 0x5a) and not has(g, 0x5b), fam .. ": the Pokemon Center's logo row is not roof")
  check(not has(g, 0x38) and not has(g, 0x3a), fam .. ": the Mart's logo row is not roof")
end
check(has(P.emerald.general, 0x51) and has(P.emerald.general, 0x31), "Emerald: the Center's and Mart's roofs above the logo are")
-- Lilycove's department store: its roof deck, not the walled-off box in the middle
check(has(P.emerald.lilycove, 0x201) and has(P.emerald.lilycove, 0x205) and has(P.emerald.lilycove, 0x21e),
  "Lilycove's store: the open roof deck")
check(not has(P.emerald.lilycove, 0x269) and not has(P.emerald.lilycove, 0x271), "Lilycove's store: not the fenced box")
-- steep roofs: Sootopolis' cone roofs are not roof
check(not has(P.emerald.sootopolis, 0x20a) and not has(P.emerald.sootopolis, 0x239), "Sootopolis: the cone roofs are too steep")
-- the Sevii harbours' roofs
check(has(P.frlg.seviiislands45, 0x2cc) and has(P.frlg.seviiislands123, 0x2f9) and has(P.frlg.seviiislands67, 0x2f1),
  "the Sevii harbours' roofs")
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
