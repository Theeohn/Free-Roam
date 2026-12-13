-- Roofs on Gold / Silver / Crystal, on real maps: the real Free Roam arm's
-- roof reading (lib/gen2 Arm.perchKind) run on pokecrystal's own Route 34,
-- Goldenrod, Violet, Ecruteak and Celadon (tests/roofs_gen2_data.lua: each
-- cell's collision byte, tile palettes and tiles, from the pret disassembly).
--   luajit roofs_gen2.lua <mod dir>    (run from the engine repo root)
package.path = "./?.lua;./?/init.lua;" .. (arg[1] or "mods/Free-Roam") .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local dir = assert(arg[1])
local check = H.check

local World = { pollInput = function() end, stepBody = function() end, draw = function() end }
package.loaded["src.world.gen2.World"] = World
local TileAttrs = require("src.world.gen2.TileAttrs")
local slots = {}
TileAttrs.paletteSlot = function(_, t) return slots[t] end

local opts = { enabled = true, flight = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(dir, mod, opts, 2)
V.flight = V.require("flight")
V.require("gen2").install(V)
V.flight.install()
local A = V.flightArm

local DATA = dofile(dir .. "/tests/roofs_gen2_data.lua")
-- (1.2.0) the top of the Radio Tower's tall left section is a roof too:
-- its antenna row, cells (4, 4) and (5, 4) of Goldenrod
do
  local g = DATA.GoldenrodCity
  g.roofs[#g.roofs + 1] = 4 * g.W + 4
  g.roofs[#g.roofs + 1] = 4 * g.W + 5
end
local function mapOf(name)
  local d = DATA[name]
  local W, H2 = d.W, d.H
  local coll, walk = {}, {}
  local tiles = {}
  for i = 0, W * H2 - 1 do
    local rec = d.cells:sub(i * 15 + 1, i * 15 + 15)
    coll[i] = tonumber(rec:sub(1, 2), 16)
    walk[i] = rec:sub(3, 3) == "1"
    for q = 0, 3 do
      local t = tonumber(rec:sub(8 + q * 2, 9 + q * 2), 16)
      tiles[i * 4 + q] = t
      slots[t] = tonumber(rec:sub(4 + q, 4 + q))   -- (a tile's palette is the tileset's: one per tile)
    end
  end
  local m = { id = name, widthCells = W, heightCells = H2, tileset = {} }
  function m:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < W and cy < H2 end
  function m:cellCollision(cx, cy) return coll[cy * W + cx] end
  function m:isWalkable(cx, cy) return walk[cy * W + cx] == true end
  function m:tileAt(tx, ty)
    local cx, cy = math.floor(tx / 2), math.floor(ty / 2)
    return tiles[(cy * W + cx) * 4 + (ty % 2) * 2 + (tx % 2)]
  end
  return m, d
end

local w = setmetatable({ game = { data = {} }, entities = {}, npcs = {} }, { __index = World })
V.flight.state.game = { world = w }

local function roofsOn(name)
  local m, d = mapOf(name)
  w.map = m
  local got, want = {}, {}
  for _, k in ipairs(d.roofs) do want[k] = true end
  local extra, missing = {}, {}
  for cy = 0, d.H - 1 do
    for cx = 0, d.W - 1 do
      local r = A.perchKind(cx, cy) == "roof"
      got[cy * d.W + cx] = r or nil
      if r and not want[cy * d.W + cx] then extra[#extra + 1] = cx .. "," .. cy end
      if not r and want[cy * d.W + cx] then missing[#missing + 1] = cx .. "," .. cy end
    end
  end
  check(#extra == 0 and #missing == 0, name .. ": the roofs a reading of the art finds, no more, no less",
    "extra " .. table.concat(extra, " ") .. " missing " .. table.concat(missing, " "))
  return got, d.W
end

-- Route 34: the Ilex Forest gate's roof (its own palette is the walls',
-- so only the building's shape tells it), and the Day-Care's
local r34, W34 = roofsOn("Route34")
local function has(g, W, x, y) return g[y * W + x] == true end
check(has(r34, W34, 13, 38) and has(r34, W34, 14, 39) and has(r34, W34, 12, 38) and has(r34, W34, 15, 39),
  "Route 34: the Ilex Forest gate's roof")
check(not has(r34, W34, 13, 40) and not has(r34, W34, 14, 41), "its wall and door are not")
check(has(r34, W34, 13, 12) and has(r34, W34, 16, 13), "the Day-Care's roof")
-- Goldenrod: the Pokemon Center's roof, never its pink facade; no boulder
-- over the Radio Tower's top
local gold, WG = roofsOn("GoldenrodCity")
check(has(gold, WG, 15, 24) and has(gold, WG, 16, 25), "Goldenrod: the Pokemon Center's roof")
check(not has(gold, WG, 15, 26) and not has(gold, WG, 16, 27), "its facade (painted in the ROOF palette) is not")
check(has(gold, WG, 24, 4) and has(gold, WG, 25, 5) and not has(gold, WG, 24, 6), "the Gym's roof, not its wall")
check(has(gold, WG, 9, 10) and has(gold, WG, 12, 10) and has(gold, WG, 9, 11) and has(gold, WG, 12, 11),
  "the Magnet Train station: both rows of its roof")
check(not has(gold, WG, 10, 12) and not has(gold, WG, 6, 11), "its wall is not, nor the Radio Tower beside it")
-- the Name Rater's house and the house north of it: two roofs, the north
-- house's wall between them is no bridge
check(has(gold, WG, 14, 4) and has(gold, WG, 14, 5) and has(gold, WG, 12, 2), "the two houses' roofs")
check(not has(gold, WG, 12, 3) and not has(gold, WG, 13, 3) and not has(gold, WG, 14, 6),
  "the wall between them and the Name Rater's wall are not")
check(not has(gold, WG, 4, 2) and not has(gold, WG, 5, 0), "the rocks over the Radio Tower are not roof")
-- (1.2.0) the Radio Tower: the top of its tall left section, never its
-- shaft, never the top of its shorter right section
check(has(gold, WG, 4, 4) and has(gold, WG, 5, 4), "Goldenrod: the Radio Tower's top (its tall left section)")
check(not has(gold, WG, 4, 5) and not has(gold, WG, 5, 9) and not has(gold, WG, 4, 13),
  "its shaft of windows is not")
check(not has(gold, WG, 6, 10) and not has(gold, WG, 7, 10) and not has(gold, WG, 6, 11),
  "the top of its shorter right section is not")
check(A.towerTop(4, 4) and A.towerTop(5, 4) and not A.towerTop(7, 10), "Arm.towerTop names the tall section's top only")
-- the tower's top and the next building's roof are two perches: no step
-- from one onto the other, either way, and the two top cells join
check(A.perchStep(5, 4, 6, 4) == false and A.perchStep(6, 4, 5, 4) == false,
  "no step between the tower's top and the roof beside it")
check(A.perchStep(4, 4, 5, 4) == true and A.perchStep(6, 4, 7, 4) == true,
  "across the tower's top, and across the next roof, as before")
-- Violet: Sprout Tower's top roof, never the tiers' eaves down its sides
-- (nobody steps down off a roof onto a balcony below)
local vio, WV = roofsOn("VioletCity")
check(has(vio, WV, 23, 1) and has(vio, WV, 22, 2) and not has(vio, WV, 22, 3) and not has(vio, WV, 25, 4),
  "Violet: Sprout Tower's roof; not the eaves down its sides")
local ecr, WE = roofsOn("EcruteakCity")
-- Ecruteak: the dark-roofed houses (no ROOF palette, no door of their own on
-- this side), never the Tin Tower's face
check(has(ecr, WE, 4, 15) and has(ecr, WE, 12, 15) and not has(ecr, WE, 36, 3) and not has(ecr, WE, 37, 3),
  "Ecruteak: the dark-roofed houses' roofs; not the tower's face")
-- Celadon (Kanto): roofs in a palette of their own
local cel, WC = roofsOn("CeladonCity")
check(has(cel, WC, 4, 2) and has(cel, WC, 15, 4) and has(cel, WC, 21, 6), "Celadon: its buildings' roofs")
check(not has(cel, WC, 15, 7) and not has(cel, WC, 16, 9), "their windows and doors are not")

-- Saffron: doorless buildings' roofs, never the Gym's sign; (1.4.0) and
-- the roof of the gate to Route 6, its bottom rows under the gate's carpets
do
  local sd = DATA.SaffronCity
  for y = 34, 35 do for x = 14, 19 do sd.roofs[#sd.roofs + 1] = y * sd.W + x end end
end
local saf, WS = roofsOn("SaffronCity")
check(has(saf, WS, 6, 16) and not has(saf, WS, 30, 2) and not has(saf, WS, 33, 2),
  "Saffron: a doorless building's roof; the Fighting Dojo's sign is not")
check(has(saf, WS, 18, 10) and has(saf, WS, 18, 11), "Saffron: both rows of Silph Co.'s roof")
-- Pallet: the upper windows under the eaves are not roof
roofsOn("PalletTown")
-- (1.4.0) Route 46: the roof of its gate to Route 29 (just outside New Bark
-- Town), its bottom rows under the carpets -- the gate's wall is Route 29's
local r46, W46 = roofsOn("Route46")
check(has(r46, W46, 6, 34) and has(r46, W46, 9, 35), "Route 46: the gate's roof at the seam with Route 29")
check(not has(r46, W46, 5, 34) and not has(r46, W46, 10, 35), "not the trees beside it")
-- Lavender: rock ledges and a tall building cut by the map's edge (its top
-- row is wall with windows) are not
-- Route 38: a gatehouse with no door (warp carpets in its sides): its roof
local r38, W38 = roofsOn("Route38")
check(has(r38, W38, 36, 6) and has(r38, W38, 39, 7) and not has(r38, W38, 37, 8), "Route 38: the gatehouse's roof, not its wall")
local lav, WL = roofsOn("LavenderTown")
check(not has(lav, WL, 1, 1) and not has(lav, WL, 13, 0), "Lavender: no rock ledge, no wall cut by the edge")

-- (1.2.0) Absolute Peak on Gold / Silver / Crystal: the Radio Tower's top,
-- and it alone; the roof beside it is another roof
do
  local m = mapOf("GoldenrodCity")
  w.map = m
  local Ach = V.require("achievements")
  V.ach = Ach
  local h = H.achHandle()
  Ach._use(h, {})
  Ach._reset()
  check(Ach.family() == "gen2", "the family is Gen 2")
  Ach.on("flight_landed", { reason = "perched", x = 4, y = 4, perch = "roof" })
  check(h.unlocks.absolute_peak and h.unlocks.get_down, "landing on the Radio Tower's top: Absolute Peak")
  Ach.on("flight_landed", { reason = "perched", x = 5, y = 4, perch = "roof" })
  check(h.progress.rooftop_regular == 1, "both of its cells are one roof", h.progress.rooftop_regular)
  h.unlocks.absolute_peak = nil
  Ach.on("flight_landed", { reason = "perched", x = 6, y = 4, perch = "roof" })
  check(not h.unlocks.absolute_peak and h.progress.rooftop_regular == 2,
    "the roof beside it: another roof, not the peak", h.progress.rooftop_regular)
  local text
  for _, d in ipairs(Ach.definitions("gen2")) do if d.id == "absolute_peak" then text = d.description end end
  check(text == "Land on the Goldenrod Radio Tower.", "its text on Gen 2", text)
  V.ach = nil
end

H.report("roofs_gen2")
