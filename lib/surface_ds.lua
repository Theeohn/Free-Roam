-- FREE ROAM / surface_ds: how high things stand in HeartGold and SoulSilver.
--
-- lib/depth does this for Papermon by drawing Papermon's meshes once more from
-- above. A DS field IS a 3D model, and the engine still has it, so here the
-- height is read from the model itself: no canvas, no shader, nothing that has
-- to be drawn first. What is done with it is the same as with Papermon:
--
--   * you stand on the surface you see, and walk up and down its slope
--   * a flight climbs over what is ahead and settles behind it
--
-- Coordinates are the engine's: x and z in tiles, a whole number the middle of
-- a tile. Heights are model units, 16 to a tile, as World:height gives them.
--
-- What can be stood on (the rules agreed for these games):
--   roof  a building in M.ROOFS, wherever it falls 50 degrees or less, whichever
--         way it falls, right up to its edges. A steeper part is a wall, and only
--         that part: the rest of the same roof can be landed on. A steep seam
--         lower than M.SLIVER counts as the roof it runs through. Never a
--         pagoda's eaves, nor an awning, nor anything with an opening.
--   top   level rock the game walls off: any piece with room for both feet.
--         Also grass up there, the Magnet Train's track and the bottom of the pit
--         on Cinnabar Island. Ground like any other: A doesn't take off from it
--   tip   the very point of a boulder, a sea rock, a crystal; wave-breakers
--   pool  the water of a fountain: waded in, not swum
-- Of an object that isn't a building only its own top counts (M.THINGS), never
-- the pillars that hold it up. Everything else (treetops, hedges, ledges, signs) is
-- only flown over.

local Nitro = require("src.core.game4.Nitro")
local Model = require("src.core.game4.title.Model")
local V = ...
local Clifftop = V.require("clifftop_ds")
local Open = V.require("openland_ds")
local Track = V.require("maglev_ds")

local floor, ceil, abs, max, min, sqrt = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt
local tan, rad = math.tan, math.rad

-- Little-endian numbers in a string, as the cartridge has them. (The engine's
-- own reader is filed under Black and White, which a mod may not reach into.)
local Binary = {}
function Binary.reader(bytes)
  local r = {}
  function r.u8(at) return bytes:byte(at + 1) end
  function r.u16(at)
    local a, b = bytes:byte(at + 1, at + 2)
    return a + b * 256
  end
  function r.u32(at)
    local a, b, c, d = bytes:byte(at + 1, at + 4)
    return a + b * 256 + c * 65536 + d * 16777216
  end
  function r.s32(at)
    local n = r.u32(at)
    return n < 2147483648 and n or n - 4294967296
  end
  function r.sub(at, size) return bytes:sub(at + 1, at + size) end
  return r
end

local M = {}
M.__index = M

M.STEEP = 50              -- degrees: a steeper part of a roof is a wall
M.SLIVER = 7              -- units: ...unless it is no higher than this. That is only a seam: the ones in
                          -- these games' roofs drop 6 at most, the real steep parts 8 and more
M.LEVEL = 5               -- a clifftop is no steeper
M.FOOT_W, M.FOOT_D = 12, 8  -- units the feet take up
M.JOIN = 12.8             -- units: a step on a roof is no higher (lib/depth D.JOIN)
M.PIECE = 128             -- square units, half a tile: a chimney, a ridge beam. Less isn't a roof
M.CRACK = 8               -- units: no gap this narrow is a gap
M.WIDE = 6                -- units: a ledge that is nowhere this wide can't be walked on
M.LOW = 512               -- ...and down low on its building two tiles, or it is an awning
M.OFF_GROUND = 20         -- units: lower than this is a porch step or a flower bed
M.CLEAR = 52              -- units of air over what is flown over (D.CLEAR, and two tiles more)
M.AHEAD = 3.5             -- tiles looked at ahead, in full (D.AHEAD)
M.FAR = 14                -- ...and as far as this for what is too tall to climb from there
M.UP, M.DOWN = 4.16, 1.6  -- units a 60th of a second (D.UP, D.DOWN)
M.PACE = V.require("core").FLY_TILES / 60   -- tiles a 60th of a second a flight covers
M.ROOF_STEP, M.LAND_STEP = 2, 4   -- units between samples
M.OVER = 32               -- units a block's own model is read beyond its edge

-- a/0/4/0 members that are buildings. The two versions share them.
M.ROOFS = {}
for id in ([[71 1 2 3 4 5 6 7 8 9 10 11 12 20 21 22 35 36 37 38 39 40 41 42 44 45 46 47 53 54 56 58 62 63
  75 76 77 79 80 81 86 87 88 89 101 102 104 105 108 109 110 111 112 113 118 132 134 138 139 146 153
  154 155 156 157 158 159 160 161 162 163 165 167 168 171 179 181 215 216 217 218 219 226 236 237 238 240
  241 242 243 244 245 246 247 249 250 251 252 253 254 255 256 257 258 263 264 265 266 272 275
  276 277 278 279 280 281 282 283 284 290 292 293 294 295 297 298 299 300 308 309 313 314 315 316
  317 318 339]]):gmatch("%d+") do M.ROOFS[tonumber(id)] = true end

-- Up to this height it is eaves (Bell Tower, Sprout Tower) or ledges too narrow
-- to walk on (the Global Terminal's lower three)
M.EAVES = { [9] = 368, [54] = 136, [89] = 176 }

-- Those with a limit of their own instead of M.STEEP: the fortune teller's
-- tent (its front, not the peak), the silo of Moomoo Farm (all of it) and the
-- beach umbrellas (not the lower part)
M.STEEPER = { [87] = 57, [113] = 57, [115] = 65,
  -- roofs a few degrees over the limit, that were cut into strips by it: Pallet
  -- Town, New Bark Town, the two stations, the dance theatre, Ecruteak, Olivine
  [313] = 54, [20] = 54, [256] = 54, [88] = 55, [10] = 54, [11] = 58, [12] = 58, [109] = 58 }

-- ...and how high up that goes, in units. The tent's lower panels end at the same
-- height on every side: above it is the peak, and no part of that is landed on
-- (the wooden crosses along the ridge of the house in Azalea: up to them, no further)
M.CEILING = { [87] = 47, [47] = 62 }

-- Buildings whose highest point can be stood on however small it is: the mast
-- of the Global Terminal, the ridge beams of Ecruteak's houses
M.PEAK = { [89] = true, [11] = true, [12] = true }

-- Places on a model, in its own units: { x0, x1, z0, z1, lowest, highest }

-- What of a building is no roof, whatever its slope
M.CUT = {
  -- anything with an opening: chimneys, chimney pots, smokestacks
  [21] = { { -55, -39, -22, -6, 80 }, { -55, -39, 6, 22, 80 } },
  [53] = { { -33, -16, -16, 1, 60 } },
  [243] = { { -33, -18, -21, -7, 60 } },
  [279] = { { 11, 29, -10, 8, 66 } },
  [292] = { { -26, -8, -17, 1, 61 } },
  [315] = { { -17, -1, -9, 7, 58 } },
  [316] = { { -17, -1, -5, 11, 58 }, { 1, 17, -5, 11, 58 } },
  [317] = { { 3, 19, -21, -4, 71 }, { 23, 39, -21, -4, 71 } },
  -- roof vents, a dormer window, the sign over a shop's door
  [11] = { { -15, -7, 8, 15, 46.5 }, { 6, 14, 8, 15, 46.5 } },
  [12] = { { -15, -7, 8, 15, 46.5 }, { 6, 14, 8, 15, 46.5 } },
  [58] = { { -59, -48, 17, 27, 49 }, { 15, 26, 17, 27, 49 }, { 44, 55, 17, 27, 49 } },
  [38] = { { -27, -9, -15, 11, 56 } },
  [104] = { { -21, 21, 19, 26 } },
  [132] = { { -10, 10, 7, 21, 44 } },
  -- scraps of moulding
  [171] = { { -50, -36, 66, 72 }, { 36, 50, 66, 72 } },
  [281] = { { -36, -28, 12, 18, 220 }, { 28, 36, 12, 18, 220 } },
  -- the sides of a ridge beam are too steep to climb: only its top (M.ADD)
  [56] = { { -8, -2, -30, 30, 67 }, { 2, 8, -30, 30, 67 } },
  [134] = { { -5, -2, -30, 17, 63.5 }, { 2, 5, -30, 17, 63.5 }, { -22, 22, 16, 30 } },
  [77] = { { -40, 40, 15.5, 40, 0, 60 } },                      -- the flower shop's awning
  [110] = { { -40, 40, -40, 40, 100, 178.5 } },                 -- the ring and the deck below the lamp's roof
  [257] = { { -90, -37, -70, 70, 0, 60 }, { 37, 90, -70, 70, 0, 60 }, { -90, 90, -70, 44, 0, 60 } }, -- beside the entrance
  -- the turrets of the Battle Castle and what sticks out of its side
  [263] = { { -106, -58, -90, -42, 165 }, { -106, -58, 11, 59, 165 }, { 25, 66, -106, -70 }, { 25, 66, 42, 76, 165 },
    { 82, 130, -110, 80 }, { -130, 130, 46.5, 80, 0, 165 } },
  [264] = { { 123, 200, -200, 200 }, { -200, 200, -200, 200, 0, 92 } }, -- all but the big top itself
  [283] = { { -61, -35, -27, -5, 58 }, { -29, -3, -27, -5, 58 }, { 3, 29, -27, -5, 58 }, { 35, 61, -27, -5, 58 },
    { -200, -71, -90, 90 }, { 71, 200, -90, 90 } },             -- (and the posts beside the Power Plant)
  [265] = { { -200, 200, -200, 200, 0, 128 } },                 -- the steep skirt of the Battle Arcade
}

-- ...and what is, however small
M.ADD = {
  [56] = { { -2, 2, -26, 26, 73 } },
  [134] = { { -2, 2, -28, 16, 66 } },
  [86] = { { -16, 16, -16, 16, 170 } },                         -- on top of the Radio Towers
  [281] = { { -16, 16, -36, -2, 262 }, { -44, 44, -42, 22, 209 } },
  [168] = { { -34, -14, 12, 40, 30, 36 } },                     -- the gangway of the S.S. Aqua
}

-- Objects that aren't buildings, and what of them can be stood on. Again no
-- part steeper than M.STEEP.
M.THINGS = {
  [119] = { { -40, 40, -40, 40, 7, 20 } },                      -- a yacht's deck, not its mast
  [303] = { { -38, 37, -9, 9, 50, 56 } },                       -- the beam of a sign over Cycling Road
  [147] = { { -33, 49, -9, 9, 59 } },                           -- a stone arch
  [184] = { { 19, 105, -182, 6, 64 } },                         -- the glass walkway's three middle panes
  [115] = { { -40, 40, -40, 40, 38 } },                         -- the top of a beach umbrella (M.SHAPES)
  [173] = { { -42, 42, -20, 20, 30 } }, [174] = { { -42, 42, -20, 20, 30 } },   -- market tents
  [175] = { { -42, 42, -20, 20, 30 } }, [176] = { { -42, 42, -20, 20, 30 } },
  [93] = { { -20, 20, -20, 20, 3 } },                           -- a pile of logs, all of them
  [95] = { { -10, 10, -10, 10, 40 } },                          -- a street lamp
}

-- What can be stood on of something whose edge should be a clean one: shapes seen
-- from above, corner after corner, x and z. The six upper panels of a beach
-- umbrella, by the seam that goes round them; and Johto's Gyms, both ways alike:
-- the domes, the strip between them down to its edges, the canopy over the door.
M.SHAPES = {
  [115] = { { -17.7, -2.7, -8.9, -17.2, 8.9, -17.2, 17.7, -2.7, 8.9, 11.7, -8.9, 11.7 } },
}
M.GYM = {
  { -38, -22, -30, -28, 30, -28, 38, -22, 38, 6, 30, 12, -30, 12, -38, 6 },
  { -13, -34, 13, -34, 13, 18, -13, 18 },
  { -11, 18, 11, 18, 11, 30, -11, 30 },
}
-- ...and of a pointed one, no more than so many units below its highest point
M.POINTED = { [235] = 2, [268] = 6 }
M.TIP = 6

-- Fountains: the picture on their water. The feet go down into it by M.WADE.
M.POOLS = { [78] = "funsui_c", [143] = "d22fun_c" }
M.WADE = 3

-- Roofs that are open at the back, where the camera never looks. What isn't there
-- is the front once more, the other way round: { the line between the two, from z,
-- to z }. (Of the Day Care on Route 34 all of it, whatever is there)
M.HALVES = {
  [165] = { -30, -56, -30, true },
  [46] = { 2, -22, 0 },                                         -- the charcoal burner's house in Azalea
  [87] = { -4, -22, -12 },                                      -- the fortune teller's tents
  [113] = { 0, -26, 0 },                                        -- the silo of Moomoo Farm
  [134] = { -1, -26, -18 },                                     -- the houses of Mahogany
}
for id in ("5 44 45 80 108 111 138 139"):gmatch("%d+") do
  M.SHAPES[tonumber(id)], M.HALVES[tonumber(id)] = M.GYM, { -8, -34, -28 }
end

-- Glass that holds. (Elsewhere a see-through part is a shadow or a light.)
M.GLASS = { [184] = true }

-- skies, backdrops, smoke, and the wind of New Bark Town: nothing to fly over
M.AIR = { [19] = true, [28] = true, [100] = true, [123] = true, [187] = true, [321] = true }

-- the pictures on the level rock of the land
M.ROCK = { cliff01gs = true, cliffkn = true, cliff02gs = true }

-- Buildings that are part of the land's own model, not placed on it: the houses,
-- two high-rises and the Underground's entrances in Goldenrod, the gates and
-- the shops of the Battle Frontier
M.BUILT = { ko_h02 = true, ko_h03 = true, ko_chika_a = true, bf_gate = true, bf_shop1 = true, bf_mini1 = true,
  -- ...a pavilion there, the Magnet Train's track up on its posts, an arch in Goldenrod
  bf_yane = true, senro_out = true, overpass = true, ko_arch = true }
M.RAILS = { senro_out = true, overpass = true }          -- (where it starts to climb it is low)
-- ...and where from left to right, so as not to let in the pillars beside it
M.BETWEEN = { ko_arch = { 356.7, 360.3 } }

-- Also the land's: what is solid all over, a pit one can be in, pointed rock, and grass
M.SOLID = { ko_tetora = true }                           -- (1.9.91: no hedge, in any game)
M.PIT = { a17_gt01 = true }
M.ROCKS = { rock01 = true, sea_rock = true }           -- (the one-tile ones are too small to stand on)
M.GRASS = { grass01gs = true, bf_ngrass = true }
M.FLOOR = { cliff01gs = true, cliffkn = true, cliff02gs = true, grass01gs = true, bf_ngrass = true, road05 = true, road05_r = true }

function M.new(world)
  return setmetatable({ world = world, cart = world.cart, sets = {}, props = {}, lands = {}, areas = {}, lawns = {}, tips = {} }, M)
end

-- ------- a model, seen from above -------------------------------------------------

local function textures(self, path, id)
  local key = path .. id
  local set = self.sets[key]
  if not set then
    local bytes = self.cart:member(path, id)
    set = #bytes > 4 and Nitro.textures(bytes)
      or { textures = {}, palettes = {}, images = {}, textureByIndex = {}, paletteByIndex = {} }
    set.holes = {}
    self.sets[key] = set
  end
  return set
end

-- The picture of a part with see-through places, or nil. A tree is a few
-- upright and leaning cards: without this its square corners would be solid.
local function holes(set, part)
  local tex, pal = set.textures[part.texture or ""], set.palettes[part.palette or ""]
  if not (tex and pal) or not (tex.clear or tex.format == 1 or tex.format == 6) then return nil end
  local key = part.texture .. "/" .. part.palette
  if not set.holes[key] then
    set.holes[key] = { data = Nitro.pixels(set, tex, pal), w = tex.width, h = tex.height }
  end
  return set.holes[key]
end

-- height, steepness and picture of the topmost face at every sample
local function above(parts, set, x0, z0, nx, nz, step, glass)
  local H, fall, what = {}, {}, {}
  for _, p in ipairs(parts) do
    local see = glass and 1 or p.alpha or 1
    if see < 0.02 or see > 0.9 then          -- (a drop shadow is neither)
      local hole, uv, v = holes(set, p), p.ownUV, p.vertices
      for i = 1, #v - 2, 3 do
        local a, b, c = v[i], v[i + 1], v[i + 2]
        local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
        local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
        local n1, n2, n3 = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
        local len = sqrt(n1 * n1 + n2 * n2 + n3 * n3)
        local up = abs(n2)
        -- a face that is upright, or shows only its underside
        if len > 1e-6 and up / len >= 0.1 and not (n2 < 0 and p.faces == 2) and not (n2 > 0 and p.faces == 1) then
          local area = ux * wz - wx * uz
          local slope = sqrt(n1 * n1 + n3 * n3) / up
          local i0 = max(0, ceil((min(a[1], b[1], c[1]) - x0) / step - 0.5))
          local i1 = min(nx - 1, floor((max(a[1], b[1], c[1]) - x0) / step - 0.5))
          local j0 = max(0, ceil((min(a[3], b[3], c[3]) - z0) / step - 0.5))
          local j1 = min(nz - 1, floor((max(a[3], b[3], c[3]) - z0) / step - 0.5))
          for j = j0, j1 do
            local dz = z0 + (j + 0.5) * step - a[3]
            for k = i0, i1 do
              local dx = x0 + (k + 0.5) * step - a[1]
              local s, t = (dx * wz - wx * dz) / area, (ux * dz - dx * uz) / area
              if s >= -1e-6 and t >= -1e-6 and s + t <= 1 + 1e-6 then
                local y, at = a[2] + s * uy + t * wy, j * nx + k
                local solid = H[at] == nil or y > H[at]
                if solid and hole then
                  local u = a[4] + s * (b[4] - a[4]) + t * (c[4] - a[4])
                  local w = a[5] + s * (b[5] - a[5]) + t * (c[5] - a[5])
                  if uv then u, w = u * uv[1] + uv[3], w * uv[2] + uv[4] end
                  local px = floor(u * hole.w) % hole.w + floor(w * hole.h) % hole.h * hole.w
                  solid = hole.data:byte(px * 4 + 4) > 100
                end
                if solid then H[at], fall[at], what[at] = y, slope, p.texture or false end
              end
            end
          end
        end
      end
    end
  end
  return H, fall, what
end

local function parts(bytes, set) return Model.new(bytes, set):skin() end

-- What a flight has to clear besides: walls, masts and spires, which have no
-- top to be seen from above. The Battle Tower has none at all, its walls are
-- open at 13 tiles: what lies between two walls counts as as high as they are.
local function upright(list, H, x0, z0, nx, nz, step)
  local T = {}
  for _, p in ipairs(list) do
    local see = p.alpha or 1
    if see < 0.02 or see > 0.9 then
      local v = p.vertices
      for i = 1, #v - 2, 3 do
        local a, b, c = v[i], v[i + 1], v[i + 2]
        for _, e in ipairs({ { a, b }, { b, c }, { c, a } }) do
          local from, to = e[1], e[2]
          local dx, dy, dz = to[1] - from[1], to[2] - from[2], to[3] - from[3]
          local n = ceil(max(abs(dx), abs(dz)) / step)
          for k = 0, n do
            local t = n > 0 and k / n or dy > 0 and 1 or 0
            local x, z = floor((from[1] + t * dx - x0) / step), floor((from[3] + t * dz - z0) / step)
            x, z = max(0, min(nx - 1, x)), max(0, min(nz - 1, z))
            local at, y = z * nx + x, from[2] + t * dy
            if y > (H[at] or 0) + 16 and y > (T[at] or 0) then T[at] = y end
          end
        end
      end
    end
  end
  for z = 0, nz - 1 do
    local left, right
    for x = 0, nx - 1 do
      if T[z * nx + x] then left, right = left or x, x end
    end
    if left then
      local low = min(T[z * nx + left], T[z * nx + right])
      for x = left, right do
        local at = z * nx + x
        if low > (H[at] or 0) and low > (T[at] or 0) then T[at] = low end
      end
    end
  end
  if not next(T) then return nil end
  -- (a mast is thinner than the steps M:highest looks in: made half a tile wider)
  local wide, reach = {}, 8 / step
  for at, y in pairs(T) do
    local x0, z0 = at % nx, floor(at / nx)
    for z = max(0, z0 - reach), min(nz - 1, z0 + reach) do
      for x = max(0, x0 - reach), min(nx - 1, x0 + reach) do
        local to = z * nx + x
        if y > (wide[to] or 0) then wide[to] = y end
      end
    end
  end
  return wide
end

-- ------- buildings ----------------------------------------------------------------

-- Pieces of `ok` joined by steps of no more than `step`: a list of lists
local function pieces(ok, H, nx, nz, step)
  local seen, list = {}, {}
  for at = 0, nx * nz - 1 do
    if ok[at] and not seen[at] then
      local piece, head = { at }, 1
      seen[at] = true
      while piece[head] do
        local here = piece[head]
        head = head + 1
        local x = here % nx
        for way = 1, 4 do
          local to = way == 1 and x > 0 and here - 1 or way == 2 and x < nx - 1 and here + 1
            or way == 3 and here - nx or way == 4 and here + nx
          if to and ok[to] and not seen[to] and abs(H[to] - H[here]) <= step then
            seen[to] = true
            piece[#piece + 1] = to
          end
        end
      end
      list[#list + 1] = piece
    end
  end
  return list
end

-- How far the steep part at `at` drops, from the roof on one side of it to the
-- roof on the other. Along a band it drops nothing, so the larger of both ways
-- is the one across.
local function drop(H, fall, steep, nx, nz, at)
  local x0, z0, most = at % nx, floor(at / nx), 0
  for way = 0, 1 do
    local low, high, beyond, own = H[at], H[at], 0, fall[at] * M.ROOF_STEP
    for sign = -1, 1, 2 do
      local x, z, last, from = x0, z0, H[at], at
      while true do
        x, z = x + sign * (1 - way), z + sign * way
        local to = z * nx + x
        local h = x >= 0 and x < nx and z >= 0 and z < nz and H[to]
        -- (over the edge there is nothing to drop to, and a jump of more than
        -- the faces themselves fall is a wall)
        if not h or abs(h - last) > max(fall[from], fall[to]) * M.ROOF_STEP + 1 then break end
        low, high, last, from = min(low, h), max(high, h), h, to
        if not steep[to] then
          -- (the last sample is on the roof beside it, half a step too far)
          beyond = beyond + fall[to] * M.ROOF_STEP / 2
          break
        end
        own = own + fall[to] * M.ROOF_STEP
      end
    end
    -- (a wall beside it is no part of it: never more than its own faces drop)
    most = max(most, min(own, high - low - beyond))
  end
  return most
end

-- Is there a place on a piece as wide as it has to be, both ways?
local function wide(piece, nx)
  local n, on = M.WIDE / M.ROOF_STEP, {}
  for _, at in ipairs(piece) do on[at] = true end
  for _, at in ipairs(piece) do
    local room = at % nx + n <= nx
    for z = 0, n - 1 do
      for x = 0, n - 1 do room = room and on[at + z * nx + x] end
    end
    if room then return true end
  end
  return false
end

local function inside(boxes, m, at, h, slope, limit)
  local x, z = m.x0 + (at % m.nx + 0.5) * M.ROOF_STEP, m.z0 + (floor(at / m.nx) + 0.5) * M.ROOF_STEP
  for _, b in ipairs(boxes) do
    if x > b[1] and x < b[2] and z > b[3] and z < b[4] and h >= (b[5] or 0) and h <= (b[6] or math.huge)
      and (not slope or slope <= tan(rad(b[7] or limit))) then return true end
  end
  return false
end

-- What of an object that is no building can be stood on
-- Is (x, z) in one of a model's shapes, or no more than `near` units outside?
local function shaped(id, x, z, near)
  for _, c in ipairs(M.SHAPES[id]) do
    local inner = true
    for n = 1, #c, 2 do
      local x0, z0, x1, z1 = c[n], c[n + 1], c[(n + 1) % #c + 1], c[(n + 2) % #c + 1]
      local dx, dz = x1 - x0, z1 - z0
      if (dx * (z - z0) - dz * (x - x0)) / sqrt(dx * dx + dz * dz) < -near then inner = false break end
    end
    if inner then return true end
  end
  return false
end

local function thing(m, fall, what)
  local id, all, highest = m.id, {}, 0
  local boxes, pool = M.THINGS[id], M.POOLS[id]
  for _, h in pairs(m.H) do highest = max(highest, h) end
  for at, h in pairs(m.H) do
    if boxes and inside(boxes, m, at, h, fall[at], M.STEEPER[id] or M.STEEP) or pool and what[at] == pool
      or M.POINTED[id] and h >= highest - M.POINTED[id] then all[at] = true end
  end
  return next(all) and all
end

-- What of a building is its roof: all of it that is high enough and not too
-- steep. A piece too small to be a roof is dropped, and so is a low one that is
-- not a big one: an awning, a window sill, a porch.
local function roof(m, fall)
  local H, nx, nz, id = m.H, m.nx, m.nz, m.id
  local s, cut, add = M.ROOF_STEP, M.CUT[id] or {}, M.ADD[id] or {}
  local steepest, highest = tan(rad(M.STEEPER[id] or M.STEEP)), 0
  local ok, steep = {}, {}
  for at, h in pairs(H) do
    highest = max(highest, h)
    if h > M.OFF_GROUND and h <= (M.CEILING[id] or math.huge) and not inside(cut, m, at, h) then
      if fall[at] > steepest then steep[at] = true else ok[at] = true end
    end
  end
  -- a seam, unless a good part of it is higher than one
  for _, piece in ipairs(pieces(steep, H, nx, nz, M.JOIN)) do
    local tall = 0
    for _, at in ipairs(piece) do
      if drop(H, fall, steep, nx, nz, at) > M.SLIVER then tall = tall + 1 end
    end
    if tall <= 0.25 * #piece then for _, at in ipairs(piece) do ok[at] = true end end
  end
  local all = {}
  for _, piece in ipairs(pieces(ok, H, nx, nz, M.JOIN)) do
    local top = 0
    for _, at in ipairs(piece) do top = max(top, H[at]) end
    local area = #piece * s * s
    local big = area >= M.PIECE and (top >= 0.65 * highest or area >= M.LOW) and wide(piece, nx)
    if (big or M.PEAK[id] and top == highest) and top > (M.EAVES[id] or 0) then
      for _, at in ipairs(piece) do all[at] = true end
    end
  end
  for at, h in pairs(H) do
    if fall[at] <= steepest and inside(add, m, at, h) then all[at] = true end
  end
  return all
end

local function farSide(m, fall)
  local ridge, back, front, all = unpack(M.HALVES[m.id])
  for j = 0, m.nz - 1 do
    local z = m.z0 + (j + 0.5) * M.ROOF_STEP
    local from = floor((2 * ridge - z - m.z0) / M.ROOF_STEP)
    if z < front and z > back and from < m.nz then
      for i = 0, m.nx - 1 do
        local here, there = j * m.nx + i, from * m.nx + i
        if m.H[there] and (all or not m.H[here]) then m.H[here], fall[here] = m.H[there], fall[there] end
      end
    end
  end
end

-- A crack no wider than M.CRACK between two parts of a roof as high as each
-- other is closed: the DS never shows it, but feet would find it.
local function close(m)
  local all = m.roof
  if not all then return end
  local most = M.CRACK / M.ROOF_STEP
  for way = 1, 2 do
    local step = way == 1 and 1 or m.nx
    local lines, long = way == 1 and m.nz or m.nx, way == 1 and m.nx or m.nz
    for n = 0, lines - 1 do
      local first = way == 1 and n * m.nx or n
      local last
      for k = 0, long - 1 do
        local at = first + k * step
        if all[at] then
          if last and k - last > 1 and k - last - 1 <= most then
            local a, b = first + last * step, at
            if abs(m.H[a] - m.H[b]) <= M.JOIN / 2 then
              for q = last + 1, k - 1 do
                local c = first + q * step
                if not m.H[c] or m.H[c] < min(m.H[a], m.H[b]) - 2 then
                  m.H[c] = m.H[a] + (m.H[b] - m.H[a]) * (q - last) / (k - last)
                  all[c] = true
                end
              end
            end
          end
          last = k
        end
      end
    end
  end
end

local function outline(list)
  local x0, z0, x1, z1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(list) do
    for _, v in ipairs(p.vertices) do
      x0, x1, z0, z1 = min(x0, v[1]), max(x1, v[1]), min(z0, v[3]), max(z1, v[3])
    end
  end
  return x0, z0, x1, z1
end

local function measured(id, list, set)
  local x0, z0, x1, z1 = outline(list)
  if M.HALVES[id] then z0 = min(z0, M.HALVES[id][2]) end
  if not (x0 < x1 and z0 < z1) then return false end
  local s = M.ROOF_STEP
  local m = { x0 = floor(x0 / 16) * 16, z0 = floor(z0 / 16) * 16, id = id }
  m.nx, m.nz = ceil((x1 - m.x0) / 16) * 16 / s, ceil((z1 - m.z0) / 16) * 16 / s
  local fall, what
  m.H, fall, what = above(list, set, m.x0, m.z0, m.nx, m.nz, s, M.GLASS[id])
  m.tall = upright(list, m.H, m.x0, m.z0, m.nx, m.nz, s)
  if M.HALVES[id] then farSide(m, fall) end
  if M.ROOFS[id] then m.roof = roof(m, fall) close(m) else m.roof = thing(m, fall, what) end
  if M.SHAPES[id] then
    m.roof = {}
    for at in pairs(m.H) do
      if shaped(id, m.x0 + (at % m.nx + 0.5) * s, m.z0 + (floor(at / m.nx) + 0.5) * s, s) then m.roof[at] = true end
    end
  end
  m.kind = M.POOLS[id] and "pool" or M.POINTED[id] and "tip" or "roof"
  return m
end

local function prop(self, area, id)
  local key = area.props .. "/" .. id
  local m = self.props[key]
  if m == nil then
    m = false
    if area.outdoor and not M.AIR[id] then
      local set = textures(self, "a/0/7/0", area.props)
      m = measured(id, parts(self.cart:member("a/0/4/0", id), set), set)
    end
    self.props[key] = m
  end
  return m or nil
end

-- ------- the land -------------------------------------------------------------------

local function area(self, id)
  local a = self.areas[id]
  if not a then
    local r = Binary.reader(self.cart:member("a/0/4/2", id))
    a = { props = r.u16(0), land = r.u16(2), outdoor = r.u8(6) ~= 0 }
    self.areas[id] = a
  end
  return a
end

-- What a block is made of: its land's parts, its own objects, and their pictures
local function block(self, cell)
  local own = area(self, cell.area)
  local r = Binary.reader(self.cart:member("a/0/6/5", cell.model))
  local objects = 20 + r.u16(18) + r.u32(0)
  local mesh = objects + r.u32(4)
  local set, list = textures(self, "a/0/4/4", own.land), {}
  for p = objects, mesh - 1, 48 do
    list[#list + 1] = { id = r.u32(p), x = r.s32(p + 4) / 4096, y = r.s32(p + 8) / 4096, z = r.s32(p + 12) / 4096 }
  end
  return parts(r.sub(mesh, r.u32(8)), set), set, list, own
end

-- The clifftop between Johto and Kanto (lib/clifftop_ds) is made of its neighbours
local function between(self, cell, half, n)
  local function there(b) return (block(self, self.world:renderCell(b.map, b.x, b.z))) end
  local function name(p) return p.texture end
  local west, east = there(Clifftop.WEST), there(Clifftop.EAST)
  local set = textures(self, "a/0/4/4", area(self, Clifftop.AREA).land)
  local made = Clifftop.build(cell.clifftop, west, east, name)
  local l = { n = n, props = {} }
  l.H, l.fall, l.what = above(made and { { texture = Clifftop.WALL, vertices = made.wall },
    { texture = Clifftop.TOP, vertices = made.top } } or {}, set, -half, -half, n, n, M.LAND_STEP)
  return l
end

-- The Magnet Train's track where the game has none (lib/maglev_ds), over the land of a square
local function railed(self, cell, l)
  if l.railed then return l end
  l.railed = true
  local world = self.world
  local from = Open.without(world.renderCell, world, Open.ANY, Track.FROM[1] * 32, Track.FROM[2] * 32)
  if not self.rail then
    local list, set = block(self, from)
    local source = {}
    for _, p in ipairs(list) do source[#source + 1] = { name = p.texture, vertices = p.vertices, of = p } end
    self.rail = { pattern = Track.pattern(source), set = set }
  end
  local lists, parts = {}, {}
  Track.lay(self.rail.pattern, cell.cx, cell.cz, (cell.altitude or 0) * 8, true, function(p, a, b, c)
    local own = lists[p]
    if not own then
      own = { texture = p.texture, palette = p.palette, alpha = 1, faces = p.faces, ownUV = p.ownUV, vertices = {} }
      lists[p], parts[#parts + 1] = own, own
    end
    local v = own.vertices
    v[#v + 1], v[#v + 2], v[#v + 3] = a, b, c
  end)
  local half = 256 + M.OVER
  local H, fall, what = above(parts, self.rail.set, -half, -half, l.n, l.n, M.LAND_STEP)
  for at, y in pairs(H) do
    if not l.H[at] or y > l.H[at] then l.H[at], l.fall[at], l.what[at] = y, fall[at], what[at] end
  end
  return l
end

local function land(self, cell)
  local key = cell.model .. "/" .. cell.area
  local l = self.lands[key]
  if not l then
    -- (a house by the edge of a block can reach over it, by two tiles at most)
    local half = 256 + M.OVER
    local n = 2 * half / M.LAND_STEP
    if cell.open then
      l = Open.block(cell, half, n, M.LAND_STEP)
    elseif cell.clifftop then
      l = between(self, cell, half, n)
    else
      local list, set, objects, own = block(self, cell)
      l = { n = n, props = {} }
      l.H, l.fall, l.what = above(list, set, -half, -half, n, n, M.LAND_STEP)
      for _, o in ipairs(objects) do
        local m = prop(self, own, o.id)
        if m then l.props[#l.props + 1] = { model = m, x = o.x, y = o.y, z = o.z } end
      end
    end
    self.lands[key] = l
  end
  if cell.cx and Open.on() and Track.at(cell.cx, cell.cz) then return railed(self, cell, l) end
  return l
end

-- Everything over one point: the land, and the props that reach it. A building
-- on the edge of a block reaches into the next.
local function look(self, map, x, z)
  local wx, wz = x * 16 + 8, z * 16 + 8
  local cx, cz = floor(wx / 512), floor(wz / 512)
  local ground, slope, what, high, model, at, tall, off, who, whoX, whoZ
  for bz = cz - 1, cz + 1 do
    for bx = cx - 1, cx + 1 do
      local cell = self.world:renderCell(map, bx * 32, bz * 32)
      if cell then
        local l, base = land(self, cell), (cell.altitude or 0) * 8
        local px, pz = wx - bx * 512 - 256, wz - bz * 512 - 256
        local gx, gz = floor((px + 256 + M.OVER) / M.LAND_STEP), floor((pz + 256 + M.OVER) / M.LAND_STEP)
        if gx >= 0 and gz >= 0 and gx < l.n and gz < l.n then
          local i = gz * l.n + gx
          if l.H[i] and (not ground or l.H[i] + base > ground) then ground, slope, what = l.H[i] + base, l.fall[i], l.what[i] end
        end
        for _, p in ipairs(l.props) do
          local m = p.model
          local i, j = floor((px - p.x - m.x0) / M.ROOF_STEP), floor((pz - p.z - m.z0) / M.ROOF_STEP)
          if i >= 0 and j >= 0 and i < m.nx and j < m.nz then
            local h, t = m.H[j * m.nx + i], m.tall and m.tall[j * m.nx + i]
            if t and (not tall or t + p.y + base > tall) then tall = t + p.y + base end
            if h and (not high or h + p.y + base > high) then
              high, model, at, who = h + p.y + base, m, j * m.nx + i, p
              whoX, whoZ = bx * 512 + 256 + p.x, bz * 512 + 256 + p.z
              off = M.SHAPES[m.id] and not shaped(m.id, px - p.x, pz - p.z, 0)
            end
          end
        end
      end
    end
  end
  return ground, slope, what, high, model, at, tall, off, whoX, whoZ
end

-- The height of the topmost thing at (x, z), trees, walls and masts included,
-- or nil. For a flight: what one can stand on is M:standAt's.
function M:heightAt(map, x, z)
  local ground, _, _, high, _, _, tall = look(self, map, x, z)
  local top = ground
  if high and (not top or high > top) then top = high end
  if tall and (not top or tall > top) then top = tall end
  return top
end

-- The height of the land itself at (x, z), and of a building over it, if any
function M:under(map, x, z)
  local ground, _, what, high, model = look(self, map, x, z)
  if M.BUILT[what] then return ground, ground, what end
  return ground, model and M.ROOFS[model.id] and high or nil, what
end

-- ------- standing -------------------------------------------------------------------

-- Is there a map at (x, z)? Three buildings reach past the edge of theirs:
-- Sprout Tower, the gate of National Park on Route 35 and one of the Ruins of
-- Alph. Their roofs are whole. Whoever is on such a part has to be kept, for the
-- game, on the nearest tile there is.
function M:onMap(map, x, z)
  return self.world:cell(map, floor(x + 0.5), floor(z + 0.5)) ~= nil
end

local function rock(self, map, x, z)
  local ground, slope, what, high = look(self, map, x, z)
  if not ground or not (M.ROCK[what] or M.FLOOR[what]) or slope > tan(rad(M.LEVEL)) or high and high > ground + 2 then return nil end
  return ground
end

-- Grass the game walls off is up on high ground, like a clifftop, unless
-- someone can walk within two tiles of it at the same height: that is a lawn
-- behind a fence.
local function lawn(self, map, x, z)
  local tx, tz = floor(x + 0.5), floor(z + 0.5)
  local first = map .. "/" .. tx .. "/" .. tz
  if self.lawns[first] == nil then
    local list, high, head = { { tx, tz } }, true, 1
    local seen = { [tx .. "/" .. tz] = true }
    while list[head] do
      local a, b = list[head][1], list[head][2]
      head = head + 1
      local here = look(self, map, a, b)
      for j = -2, 2 do
        for i = -2, 2 do
          local tile = self.world:tile(map, a + i, b + j)
          local h, slope, what = look(self, map, a + i, b + j)
          if tile and h and abs(h - here) <= 8 then
            if tile < 0x8000 and abs(self.world:height(map, a + i, b + j, h) - h) <= 8 then
              high = false
            elseif abs(i) + abs(j) == 1 and M.GRASS[what] and slope <= tan(rad(M.LEVEL)) and not seen[a + i .. "/" .. b + j] then
              seen[a + i .. "/" .. b + j] = true
              list[#list + 1] = { a + i, b + j }
            end
          end
        end
      end
    end
    for _, t in ipairs(list) do self.lawns[map .. "/" .. t[1] .. "/" .. t[2]] = high end
  end
  return self.lawns[first]
end

-- The very point of a boulder: what is no more than M.TIP lower than the
-- highest of the same rock within a tile
local function tip(self, map, x, z, h, what)
  local best = h
  for j = -4, 4 do
    for i = -4, 4 do
      local there, _, name = look(self, map, x + i * 0.25, z + j * 0.25)
      if there and name == what and there > best then best = there end
    end
  end
  return h >= best - M.TIP
end

-- Where feet at (x, z) rest up there: "roof", "top", "tip" or "pool" and the height, or nil.
-- Ground the game lets you walk on is the game's own business, and nil here.
function M:standAt(map, x, z)
  local ground, _, _, high, model, at, _, off = look(self, map, x, z)
  if high and (not ground or high > ground) then
    if model.roof and model.roof[at] and not off then return model.kind, model.kind == "pool" and high - M.WADE or high end
    return nil
  end
  local own, slope, what = look(self, map, x, z)
  if not own then return nil end
  -- (the pit's floor is open ground to the game, only drawn lower down)
  if M.PIT[what] then return "top", own end
  -- (nor is all of a building walled off, if nobody could get to it)
  if M.BUILT[what] then
    -- (up on it, not on a sill or a step by its door)
    -- (of the Magnet Train's track only the track, not the walls along it. The joints in its
    -- floor have the walls' picture: they are as high as the track right beside them)
    if what == "overpass" then
      local floor
      for _, d in ipairs({ { 0.4, 0 }, { -0.4, 0 }, { 0, 0.4 }, { 0, -0.4 } }) do
        local h, _, name = look(self, map, x + d[1], z + d[2])
        if name == "senro_out" and h and abs(h - own) <= 3 then floor = true end
      end
      if not floor then return nil end
    end
    local from = M.BETWEEN[what]
    if slope <= tan(rad(M.STEEP)) and own - self.world:height(map, x, z) > (M.RAILS[what] and 2 or M.OFF_GROUND)
      and not (from and (x < from[1] or x > from[2])) then
      return "roof", own
    end
    return nil
  end
  if M.ROCKS[what] then
    if own - self.world:height(map, x, z, own) > M.TIP and tip(self, map, x, z, own, what) then return "tip", own end
    return nil
  end
  -- Ground the game lets you walk on is not ours. But much of what nobody can
  -- get to is not walled off either, and there the game's idea of the height is
  -- tiles off: that counts as walled off.
  local tile = self.world:tile(map, floor(x + 0.5), floor(z + 0.5))
  if not tile then return nil end
  if tile < 0x8000 and (not M.FLOOR[what] or abs(own - self.world:height(map, x, z, own)) <= 8) then return nil end
  if M.SOLID[what] then
    if slope <= tan(rad(M.STEEP)) then return "tip", own end
    return nil
  end
  if M.GRASS[what] and slope <= tan(rad(M.LEVEL)) then
    if lawn(self, map, x, z) then return "top", own end
    return nil
  end
  local h = rock(self, map, x, z)
  if not h then return nil end
  local a, b = (M.FOOT_W / 2 - 1) / 16, (M.FOOT_D / 2 - 1) / 16
  for j = -1, 1 do
    for i = -1, 1 do
      if i ~= 0 or j ~= 0 then
        local beside = rock(self, map, x + i * a, z + j * b)
        if not beside or abs(beside - h) > 4 then return nil end
      end
    end
  end
  return "top", h
end

-- What one stands on there (lib/ach_ds): the number of an object and where its middle is, or the
-- picture of the land
function M:on(map, x, z)
  local ground, _, what, high, model, _, _, _, wx, wz = look(self, map, x, z)
  if high and model and (not ground or high > ground) then return { id = model.id, x = floor(wx / 16), z = floor(wz / 16) } end
  return { what = what, built = M.BUILT[what] or nil, solid = M.SOLID[what] or nil }
end

-- Is (x, z) in a pit one can walk down into?
function M:pit(map, x, z)
  local ground, _, what = look(self, map, x, z)
  return ground ~= nil and M.PIT[what] == true
end

-- A walk up there from one place to another close by: the new height, or nil
-- where the edge holds you.
function M:step(map, x, z, tx, tz)
  local kind, h = self:standAt(map, x, z)
  local there, to = self:standAt(map, tx, tz)
  if kind and kind == there and abs(to - h) <= M.JOIN then return to end
end

-- ------- flying ----------------------------------------------------------------------

-- The height that has to be cleared on the way (dx, dz), a direction of length
-- one. The first tiles count in full, as with Papermon. Its buildings are low.
-- Here Bell Tower is 28 tiles high, the Global Terminal 21 and a cliff 15, so what is further off
-- counts too, by as much of it as could not be climbed once it is close.
function M:highest(map, x, z, dx, dz)
  local top
  local function see(a, b, less)
    local h = self:heightAt(map, a, b)
    if h then
      h = h - (less or 0)
      if not top or h > top then top = h end
    end
  end
  local climb = 0.75 * M.UP / M.PACE
  for n = -1, M.FAR * 2 do
    local along = n * 0.5
    for m = -1, 1 do
      local s = m * 0.75
      see(x + dx * along - dz * s, z + dz * along + dx * s, max(0, along - M.AHEAD) * climb)
    end
  end
  -- (a turn takes no warning: what is right beside you counts as well)
  for b = -1, 1 do for a = -1, 1 do see(x + a * 0.75, z + b * 0.75) end end
  return top
end

-- One frame of cruising. state.y is the height of the flight. ground is that of
-- the ground here, cruise how far above it a flight usually keeps, frames how
-- many 60ths of a second went by.
function M:fly(state, map, x, z, dx, dz, ground, cruise, frames)
  local k = max(0.25, min(4, frames or 1))
  local top = self:highest(map, x, z, dx, dz) or ground
  local want = max(ground + cruise, top + M.CLEAR)
  state.y = state.y or want
  local gap = want - state.y
  -- (Papermon's easing on the way down. On the way up it would come too late
  -- for a tower, so only the last of a climb is eased.)
  if gap > 0 then state.y = state.y + min(M.UP * k, max(gap * min(1, 0.14 * k), min(gap, 1)))
  else state.y = state.y + max(-M.DOWN * k, gap * min(1, 0.14 * k)) end
  -- never through what is right below
  local under = self:heightAt(map, x, z)
  if under and state.y < under + 2 then state.y = under + 2 end
  return state.y
end

return M
