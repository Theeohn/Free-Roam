-- Roofs on Gold / Silver / Crystal, on real maps: the real Free Roam arm's
-- roof reading (lib/gen2 Arm.perchKind) run on pokecrystal's own Route 34,
-- Goldenrod, Violet, Ecruteak and Celadon (tests/roofs_gen2_data.lua: each
-- cell's collision byte and tile palettes, from the pret disassembly).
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
local function mapOf(name)
  local d = DATA[name]
  local W, H2 = d.W, d.H
  local coll, walk = {}, {}
  for i = 0, W * H2 - 1 do
    local rec = d.cells:sub(i * 7 + 1, i * 7 + 7)
    coll[i] = tonumber(rec:sub(1, 2), 16)
    walk[i] = rec:sub(3, 3) == "1"
    for q = 0, 3 do slots[(i * 4 + q) + 100000 * #name] = tonumber(rec:sub(4 + q, 4 + q)) end
  end
  local m = { id = name, widthCells = W, heightCells = H2, tileset = {} }
  function m:inBounds(cx, cy) return cx >= 0 and cy >= 0 and cx < W and cy < H2 end
  function m:cellCollision(cx, cy) return coll[cy * W + cx] end
  function m:isWalkable(cx, cy) return walk[cy * W + cx] == true end
  function m:tileAt(tx, ty)
    local cx, cy = math.floor(tx / 2), math.floor(ty / 2)
    return (cy * W + cx) * 4 + (ty % 2) * 2 + (tx % 2) + 100000 * #name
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
-- Goldenrod: the Pokemon Center's roof, never its pink facade
local gold, WG = roofsOn("GoldenrodCity")
check(has(gold, WG, 15, 24) and has(gold, WG, 16, 25), "Goldenrod: the Pokemon Center's roof")
check(not has(gold, WG, 15, 26) and not has(gold, WG, 16, 27), "its facade (painted in the ROOF palette) is not")
check(has(gold, WG, 24, 4) and has(gold, WG, 25, 5) and not has(gold, WG, 24, 6), "the Gym's roof, not its wall")
roofsOn("VioletCity")
roofsOn("EcruteakCity")
-- Celadon (Kanto): roofs in a palette of their own
local cel, WC = roofsOn("CeladonCity")
check(has(cel, WC, 4, 2) and has(cel, WC, 15, 4) and has(cel, WC, 21, 6), "Celadon: its buildings' roofs")
check(not has(cel, WC, 15, 7) and not has(cel, WC, 16, 9), "their windows and doors are not")

H.report("roofs_gen2")
