-- FREE ROAM / surface_bw: how high things stand in Black and White (1.9.91).
--
-- What lib/surface_ds does for HeartGold and SoulSilver, on Unova's models. Two things
-- differ. The engine's model reader is out of a mod's reach here, so the height is read
-- from the meshes the scene has made of the models. And places like Castelia City and
-- Skyarrow Bridge have no tiles: there only the model says where anything is.
--
-- Coordinates: x and y in tiles, a whole number the middle of a tile; y goes south.
-- Heights are the field's units, 16 to a tile.
--
-- What can be stood on (agreed piece by piece for these games):
--   roof   a building wherever it falls M.STEEP degrees or less and both feet have room
--          (M.FOOT, M.ROOM). Nothing as small as a window sill, no porch far below the
--          roof, unless M.RULES says so
--   top    level land the game doesn't let you walk on: clifftops, rock islands, ground
--          behind a fence. Ground like any other: A doesn't take off from it
--   tip    the very point of a boulder or a sea rock
--   pool   the water of a fountain: waded in, not swum
-- Everything else (treetops, hedges, signs, fences) is only flown over.

local V = ...
local M = {}
M.__index = M

local floor, ceil, abs, max, min, sqrt, huge = math.floor, math.ceil, math.abs, math.max, math.min, math.sqrt, math.huge
local tan, rad = math.tan, math.rad

M.STEEP = 50              -- degrees: a steeper part is a wall
M.LEVEL = 5               -- a clifftop is no steeper
M.FOOT_W, M.FOOT_D = 12, 8  -- units the feet take up
M.ROOM = 0.75             -- square tiles: a smaller piece is no roof
M.LOW = 20                -- units: lower than this is a step or a flower bed
M.JOIN = 12.8             -- units: a step up there is no higher
M.CLIMB = 5               -- ...between two samples of the same piece
M.PORCH = 0.55            -- a piece lower than this much of its building is a porch
M.STEP = 2                -- units between samples of an object
M.LAND = 4                -- ...and of the land
M.CHUNK = 32              -- tiles of land read in one go
M.CLEAR = 52              -- units of air over what is flown over
M.AHEAD, M.FAR = 3.5, 24  -- tiles looked at ahead, in full and at all
M.UP, M.DOWN = 4.16, 1.6  -- units a 60th of a second
M.PACE = V.require("core").FLY_TILES / 60
M.OFF = 1                 -- tiles: as near a bank as one surfs
M.WADE = 4                -- units the feet go into a fountain's water

-- ------- what of each object -----------------------------------------------------------
--
-- By the number of its model (the same in every bank). Boxes are { x0, x1, y0, y1, low,
-- high } in tiles of the model. Of a roof:
--   steep  its own limit      porch  low pieces count as well     small  so do tiny ones
--   only   nothing outside    cut    not these                    add    these however small
-- low: from this height on. kind: "roof" unless it says something else.
local R = {}
M.RULES = R
for id in ("1 2 3 5 7 14 15 17 18 39 40 41 42 51 52 57 58 61 62 63 64 65 67 90 94 109 112 113 114 116 117 121 126 130 139 141 146 148 161 162 168 169 170 171 172 173 174 178 180 204 210 240 243 245 246 256 118 133 248 249 250 251 252 253 254")
  :gmatch("%d+") do R[tonumber(id)] = {} end
R[0] = { only = { { -9, 9, -9, 9, 3.2 } } }                     -- Pokemon Center: not its wings, nor the hood
R[6] = { steep = 57 }                                           -- Juniper's lab
R[8] = { cut = { { -2, -0.4, -2, -0.9, 5.7 }, { 1.4, 3, -2, -0.9, 5.7 }, { -2, 3, 1.2, 2, 5.7 } } }   -- Striaton's flats: not the vents
R[10] = { cut = { { -2.5, -0.9, -2, -0.9, 5.7 }, { 0.8, 2.4, -2, -0.9, 5.7 }, { -2.5, 2.4, 1.3, 2.1, 5.7 } } }
R[11] = { cut = { { -9, -2.4, -9, 9 }, { 2.4, 9, -9, 9 } } }    -- its Gym: not the strips down both sides
R[13] = { add = { { 1.45, 2.85, -2.1, 1.35, 0.3, 2.3 } }, stairs = { 1.45, 2.85, -2.1, 1.5 } }     -- a warehouse in Nacrene, stairs and all
R[16] = { cut = { { -3, 3, 1.3, 3, 0, 3.45 } } }                -- the museum: not its porch
R[32] = { cut = { { -9, 9, -9, -1.7 } } }                       -- the Dreamyard's ruin: not the beams
R[33] = { porch = true, add = { { -3.2, 3.2, -3.2, 3.2, 0.9, 9 } } }   -- a house being built: the scaffold and its floor
R[34] = { porch = true }
R[38] = { small = true }                                        -- a ruin in the desert, loose stones too
R[44] = { small = true }                                        -- houses of Driftveil: also on the posts
R[49] = { small = true }
R[122] = { small = true }
R[46] = { small = true }                                        -- its chimney is a solid one
R[47] = { only = { { -0.8, 0.8, -0.7, 0.9, 4.9, 7 } } }         -- Driftveil's lighthouse: not the beam of light
R[95] = { cut = { { -9, 9, -9, 9, 5.42, 9 }, { -9, 9, -9, 9, 3.5, 4.2 } } }   -- flats: not the parapet
R[100] = { only = { { -9, 9, -9, 9, 6.2 }, { -2, 2, 2.3, 4.2, 2.5, 3 } }, porch = true }          -- Shopping Mall Nine
R[102] = { steep = 50, porch = true, small = true, low = 8 }    -- the gatehouse of Driftveil Drawbridge
R[108] = { steep = 57 }                                         -- Gear Station
R[110] = { cut = { { -9, -3.75, -9, 9, 2.6 }, { 3.85, 9, -9, 9, 2.6 } } }    -- Small Court: not its wings
R[111] = { only = { { -3.2, 3.7, -3.4, 3.4, 9.5, 12 }, { -6.9, -3, -0.2, 3.8, 7.7, 8.9 } } }      -- the theater: two domes
R[119] = { cut = { { -9, 9, -9, 9, 3.06, 3.5 }, { -9, 9, -9, 9, 3.98, 9 } } }    -- Undella's houses: not the rims
R[120] = {}                                                     -- Cynthia's villa
R[135] = { steep = 57 }                                         -- Opelucid's domes
R[137] = { only = { { -9, 9, -9, 9, 6.5 } } }                   -- its hall: the topmost roof
R[143] = { only = { { -0.8, 1.8, 2.5, 4.2, 2.3, 3.1 } } }       -- its Gym: over the door
R[144] = { cut = { { -9, 9, -9, 9, 0, 5 } } }                   -- its flats: not the strip below
R[157] = { porch = true }                                       -- Mistralton's Gym, the low roofs too
R[160] = { only = { { -9, 9, -9, 9, 5 }, { 2.2, 9, 0, 9, 4, 5 } } }   -- Poke Transfer Lab: not the strip over its door
R[175] = { porch = true, cut = { { -9, 9, -9, -6.55, 3.5, 4.5 } } }          -- the last Badge gate: pillars, not the ledge behind
R[177] = { cut = { { -9, 9, -9, -0.86, 3.95, 9 }, { -9, 9, 0.62, 9, 3.95, 9 } } }   -- a shrine: not the crossed beams
R[241] = { cut = { { -9, 9, -9, -2, 0, 3 } }, reach = 9 }       -- Unity Tower
-- objects
R[134] = { low = 12, only = { { -1.5, 1.5, -1.6, 0, 1.1, 1.5 }, { -1.5, 1.5, -0.2, 1.3, 1.95, 3 } } }   -- a truck: its bed and the cab
R[68] = { only = { { -9, 9, -9, 9, 3 } } }                      -- a bulldozer
R[43] = { low = 14 }                                            -- a cargo ship
R[50] = { low = 5, small = true, steep = 20 }                   -- a ferry
R[205] = { low = 10 }
for id = 206, 209 do R[id] = { low = 6, porch = true, add = { { -99, 99, -99, 99, -0.1, 0.1 } } } end    -- motor yachts, the back of them too
R[53] = { only = { { -99, 99, -99, 99, 6.05 } } }               -- a harbor crane
R[129] = { only = { { -3, 3, -4, 4, 2.2, 3 } } }                -- the Ferris Wheel: its platform
R[147] = { small = true, low = 64, steep = 60 }                 -- an arch of lights: the lamps
R[131] = { low = 8, small = true }                              -- a flower bed
R[290] = { add = { { -1.3, -0.7, 0.4, 1.1, 2.9, 3.4 }, { 0.7, 1.3, 0.4, 1.1, 2.9, 3.4 } }, only = { { 0, 0, 0, 0 } } }   -- a bell: its posts
R[105], R[12] = { small = true }, {}                            -- the vine arch, the old gateway
R[22] = { low = 8 }                                             -- a fallen tree
R[23] = { low = 8, cut = { { 1.2, 9, -9, 9 } } }                -- a leaning one: not into its broken end
R[19] = { low = 8, only = { { -9, 9, -9, 9, 0.9 } } }           -- a stump
R[28] = { low = 8, tiny = true }                                -- an oil drum
R[27] = { low = 8, tiny = true, only = { { -1, 1, -1, 1, 0.6 } } }           -- a table
R[26] = { low = 8, steep = 45, only = { { -9, 9, -9, 9, 1.72 } } }           -- parasols
R[291] = { low = 8, steep = 60, only = { { -9, 9, -9, 9, 1.55 } } }
R[91] = { low = 2, add = { { -2.1, 2.9, -1, 0, 0.1, 2.5 } }, stairs = { -2.6, 3, -1, 0 }, slide = { -1.95, 0.05 } }   -- a slide: up the steps, and down
R[37] = { low = 2, small = true }                               -- the pit in the desert
R[132] = { low = 4 }                                            -- a turntable
R[21], R[258] = { kind = "tip", tip = { 0, -0.34, 0.3 } }, { kind = "tip", tip = { 0, -0.3, 0.32 } }
R[54], R[55] = { kind = "tip", tip = { 0, -0.2, 0.36 } }, { kind = "tip", tip = { 0, -0.1, 0.36 } }
R[104] = { kind = "pool", low = 1, steep = 12, add = { { -9, 9, -9, 9, 0.5, 0.66 } }, only = { { 0, 0, 0, 0 } } }
R[197] = { kind = "pool", low = 1, steep = 12, add = { { -9, 9, -9, 9, 1.25, 1.41 } }, only = { { 0, 0, 0, 0 } } }

-- nothing to fly over: clouds, sparkles, the air about a gate
M.AIR = { [35] = true, [36] = true, [193] = true, [239] = true, [289] = true, [292] = true, [192] = true, [285] = true, [295] = true, [296] = true }

-- Level land that is ground to stand on once the game's walls are out of the way, by the
-- name of its material. (Water, treetops, fences and flowers are not.)
M.GROUND = { "gake_futa", "gake_michi", "ga_s_futa", "ga_s_michi", "grass", "ue_grass", "michi", "yuka", "sabaku", "suna", "c0", "c8_michi",
  "shore", "sea_jimen", "jimen", "tuti", "road", "iwa_futa", "kisetu_yuki", "yuki", "free_top" }
M.NOT = { "gake1", "gake0", "sea_gake", "yamagake" }
-- ...and what nobody stands on, however level: leaves, water, clouds
M.NEVER = { "ki00", "ki01", "ki02", "ki03", "sea_mizu", "sea_nagare", "sea_simi", "sea_zanami", "kawa", "mizu", "ike", "kusa_ec", "plant", "mori" }

-- Places whose own land is built: towers, bridges, terraces. There what is level enough
-- of the model counts as a roof does, by rules like those above (tiles of the place, as
-- the player's are; low in units)
local P = {}
local Scenery = V.require("scenery_bw")
M.PLACES = P
P[418] = { low = 86 }                                           -- Anville's shed
P[342] = { low = 20 }                                           -- the top of Celestial Tower
P[136] = { low = 140 }                                          -- the Pokemon League
P[139] = { low = 90 }                                           -- N's Castle
P[0] = { low = 40 }                                             -- Black City
for id = 28, 40 do P[id] = { low = 90 } end                     -- Castelia City
P[214] = { low = -9999, top = true }                            -- Victory Road, slopes and all
P[249] = { low = 380, small = true, steep = 62, only = { { 101, 127, 4, 312 }, { 88, 152, 255, 312 } },
  cut = { { 101, 103.1, 56, 92, 28, 29.15 } } }                 -- Skyarrow Bridge, not the hills far off, nor the rim a tower stands in front of
P[263] = { low = 70, small = true }                             -- Marvelous Bridge: its arches and lifts
-- Driftveil Drawbridge: the red edge, the eight sloped beams and the four round tops. (Not the ropes)
P[253] = { low = 6, small = true, steep = 76, only = { { 34, 222, 41.5, 43, 0, 2.5 }, { 34, 222, 50.8, 52.3, 0, 2.5 } } }
for _, x in ipairs({ { 46, 64.2 }, { 70.8, 85.4 } }) do
  for _, y in ipairs({ { x[1] == 46 and 39.1 or 40.1, 41.2 }, { x[1] == 46 and 55.1 or 53.1, x[1] == 46 and 57 or 55.1 } }) do
    P[253].only[#P[253].only + 1] = { x[1], x[2], y[1], y[2], 2.8, 16 }
    P[253].only[#P[253].only + 1] = { 255 - x[2], 255 - x[1], y[1], y[2], 2.8, 16 }
  end
end
for _, x in ipairs({ { 64, 71.1 }, { 183.9, 191 } }) do
  for _, y in ipairs({ { 38.8, 41.5 }, { 53.6, 56.6 } }) do P[253].only[#P[253].only + 1] = { x[1], x[2], y[1], y[2], 11.5, 18 } end
end
P[254] = { low = 6, only = { { 4, 7, -999, 999, 0, 3.5 }, { 24, 27, -999, 999, 0, 3.5 } }, sky = 330 }    -- Tubeline Bridge: the big pipes beside the deck
-- Village Bridge: the roofs of its twelve houses, and the top of the tower in the middle
P[255] = { low = 30, only = { { 45.7, 47.1, 31, 36.6, 17 } } }
for _, h in ipairs({ { 10.3, 4.8 }, { 17.3, 6.8 }, { 24.3, 8.8 }, { 65.3, 8.8 }, { 72.3, 6.8 }, { 79.3, 4.8 } }) do
  for _, y in ipairs({ 22.4, 36.5 }) do P[255].only[#P[255].only + 1] = { h[1], h[1] + 5.3, y, y + 4, h[2], h[2] + 1.6 } end
end

-- ------- reading --------------------------------------------------------------------------

function M.new(field)
  return setmetatable({ field = field, chunks = {}, models = setmetatable({}, { __mode = "k" }), pixels = setmetatable({}, { __mode = "k" }), lists = {} }, M)
end

-- A picture's see-through places. (The reader is out of reach: the picture itself is not.)
local function alpha(self, image)
  if not image then return nil end
  local a = self.pixels[image]
  if a ~= nil then return a or nil end
  a = false
  local G = love.graphics
  local ok, err = pcall(function()
    local w, h = image:getDimensions()
    local canvas = G.newCanvas(w, h, { dpiscale = 1 })
    G.push("all") G.reset() G.setCanvas(canvas) G.clear(0, 0, 0, 0)
    G.setBlendMode("replace", "premultiplied")
    G.draw(image, 0, 0)
    G.pop()
    local data = canvas:newImageData()
    canvas:release()
    local s, holes = data:getString(), false
    for i = 4, #s, 4 do if s:byte(i) <= 100 then holes = true break end end
    data:release()
    if holes then a = { s = s, w = w, h = h } end
  end)
  if not ok then V.warnOnce("surface_bw.alpha", err) end
  self.pixels[image] = a
  return a or nil
end

local function class(name)
  name = tostring(name or "")
  for _, no in ipairs(M.NEVER) do if name:sub(1, #no) == no then return nil end end
  for _, no in ipairs(M.NOT) do if name:sub(1, #no) == no then return false end end
  for _, yes in ipairs(M.GROUND) do if name:sub(1, #yes) == yes then return true end end
  return false
end

-- clouds are flown through
local function cloudy(name)
  name = tostring(name or "")
  return name:find("kumo", 1, true) ~= nil or name:sub(1, 5) == "cloud"
end

-- Draws the parts of one model, turned and moved, into a grid of heights seen from above.
-- grid: { x0, z0, nx, nz, step }
local function above(self, grid, parts, dx, dy, dz, cos, sin)
  local H, fall, what, T = grid.H, grid.fall, grid.what, grid.tall
  local x0, z0, nx, nz, step = grid.x0, grid.z0, grid.nx, grid.nz, grid.step
  for _, p in ipairs(parts) do
    local see = p.alpha or 1
    if (see < 0.02 or see > 0.9) and not p.smoke and not p.fog and not cloudy(p.material) then
      local mesh = p.mesh
      local hole = alpha(self, mesh:getTexture())
      local n = mesh:getVertexCount()
      local kind = class(p.material)
      local ground = kind == nil and 0 or kind and 1 or -1
      local one, two = p.cull == "back", p.cull == "front"
      for i = 1, n - 2, 3 do
        local ax, ay, az, au, av = mesh:getVertex(i)
        local bx, by, bz, bu, bv = mesh:getVertex(i + 1)
        local cx, cy, cz, cu, cv = mesh:getVertex(i + 2)
        if cos ~= 1 then
          ax, az = ax * cos + az * sin, az * cos - ax * sin
          bx, bz = bx * cos + bz * sin, bz * cos - bx * sin
          cx, cz = cx * cos + cz * sin, cz * cos - cx * sin
        end
        ax, bx, cx, az, bz, cz = ax + dx, bx + dx, cx + dx, az + dz, bz + dz, cz + dz
        ay, by, cy = ay + dy, by + dy, cy + dy
        local lx, hx, lz, hz = min(ax, bx, cx), max(ax, bx, cx), min(az, bz, cz), max(az, bz, cz)
        if hx >= x0 and lx <= x0 + nx * step and hz >= z0 and lz <= z0 + nz * step then
          local ux, uy, uz, wx, wy, wz = bx - ax, by - ay, bz - az, cx - ax, cy - ay, cz - az
          local n1, n2, n3 = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
          local len = sqrt(n1 * n1 + n2 * n2 + n3 * n3)
          local up = abs(n2)
          if len > 1e-6 and up / len >= 0.1 then
            if not (n2 < 0 and one) and not (n2 > 0 and two) then
              local area, slope = ux * wz - wx * uz, sqrt(n1 * n1 + n3 * n3) / up
              local i0, i1 = max(0, ceil((lx - x0) / step - 0.5)), min(nx - 1, floor((hx - x0) / step - 0.5))
              local j0, j1 = max(0, ceil((lz - z0) / step - 0.5)), min(nz - 1, floor((hz - z0) / step - 0.5))
              for j = j0, j1 do
                local ez = z0 + (j + 0.5) * step - az
                for k = i0, i1 do
                  local ex = x0 + (k + 0.5) * step - ax
                  local s, t = (ex * wz - wx * ez) / area, (ux * ez - ex * uz) / area
                  if s >= -1e-6 and t >= -1e-6 and s + t <= 1 + 1e-6 then
                    local y, at = ay + s * uy + t * wy, j * nx + k
                    local solid = H[at] == nil or y > H[at]
                    if solid and hole then
                      local u, w = au + s * (bu - au) + t * (cu - au), av + s * (bv - av) + t * (cv - av)
                      solid = hole.s:byte((floor(w * hole.h) % hole.h * hole.w + floor(u * hole.w) % hole.w) * 4 + 4) > 100
                    end
                    if solid then H[at], fall[at], what[at] = y, slope, ground end
                  end
                end
              end
            end
          elseif T and len > 1e-6 then
            -- (walls and masts have no top to be seen from above, but a flight has to clear them)
            for e = 1, 3 do
              local px, py, pz, qx, qy, qz
              if e == 1 then px, py, pz, qx, qy, qz = ax, ay, az, bx, by, bz
              elseif e == 2 then px, py, pz, qx, qy, qz = bx, by, bz, cx, cy, cz
              else px, py, pz, qx, qy, qz = cx, cy, cz, ax, ay, az end
              local n = ceil(max(abs(qx - px), abs(qz - pz)) / step)
              for k = 0, n do
                local t = n > 0 and k / n or 0
                local a, b = floor((px + t * (qx - px) - x0) / step), floor((pz + t * (qz - pz) - z0) / step)
                if a >= 0 and b >= 0 and a < nx and b < nz then
                  local at, y = b * nx + a, n > 0 and py + t * (qy - py) or max(py, qy)
                  if y > (T[at] or -huge) then T[at] = y end
                end
              end
            end
          end
        end
      end
    end
  end
end

-- Pieces of ok whose neighbours are no more than M.CLIMB apart
local function pieces(ok, H, nx, nz)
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
          if to and ok[to] and not seen[to] and abs(H[to] - H[here]) <= M.CLIMB then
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

-- room for both feet anywhere on the piece?
local function room(piece, nx, step)
  local w, d, on = M.FOOT_W / step, M.FOOT_D / step, {}
  for _, at in ipairs(piece) do on[at] = true end
  for _, at in ipairs(piece) do
    local fits = at % nx + w <= nx
    for z = 0, d - 1 do
      if not fits then break end
      for x = 0, w - 1 do if not on[at + z * nx + x] then fits = false break end end
    end
    if fits then return true end
  end
  return false
end

local function within(boxes, x, z, h)
  for _, b in ipairs(boxes) do
    if x >= b[1] and x <= b[2] and z >= b[3] and z <= b[4] and h >= (b[5] or -huge) and h <= (b[6] or huge) then return true end
  end
  return false
end

-- Which samples of a grid can be stood on, by a rule. ox, oz: what to add to a sample's
-- place for the numbers of the rule; free(x, z, h): the place is somebody else's
local function choose(g, rule, ox, oz, free)
  local H, fall, nx, nz, step = g.H, g.fall, g.nx, g.nz, g.step
  local limit, low = tan(rad(rule.steep or M.STEEP)), rule.low or M.LOW
  local ok, all, highest = {}, {}, -huge
  for at, h in pairs(H) do
    local x, z = ((at % nx + 0.5) * step + g.x0) / 16 + ox, ((floor(at / nx) + 0.5) * step + g.z0) / 16 + oz
    if not rule.reach or abs(x) < rule.reach and abs(z) < rule.reach then highest = max(highest, h) end
    if fall[at] <= limit and h > low and not (free and g.what[at] == 0) and not (rule.cut and within(rule.cut, x, z, h / 16))
      and not (rule.only and not within(rule.only, x, z, h / 16)) and not (free and free(x, z, h)) then ok[at] = true end
  end
  local list, big = {}, 0
  for _, piece in ipairs(pieces(ok, H, nx, nz)) do
    local top, edge = -huge, false
    for _, at in ipairs(piece) do
      top = max(top, H[at])
      local x, z = at % nx, floor(at / nx)
      edge = edge or x == 0 or z == 0 or x == nx - 1 or z == nz - 1
    end
    list[#list + 1] = { piece = piece, top = top, area = #piece * step * step / 256, edge = edge }
    big = max(big, list[#list].area)
  end
  for _, l in ipairs(list) do
    local wide = l.area >= M.ROOM and room(l.piece, nx, step)
    local porch = not (rule.porch or free) and l.area < big and l.top < M.PORCH * highest and l.area < 0.35 * big
    if wide and not porch or rule.small and l.area >= 0.1 or rule.tiny or free and l.edge and l.area > 0.05 then
      for _, at in ipairs(l.piece) do all[at] = true end
    end
  end
  if rule.add then
    for at, h in pairs(H) do
      local x, z = ((at % nx + 0.5) * step + g.x0) / 16 + ox, ((floor(at / nx) + 0.5) * step + g.z0) / 16 + oz
      if fall[at] <= limit and within(rule.add, x, z, h / 16) then all[at] = true end
    end
  end
  return next(all) and all or nil
end

local function grid(x0, z0, nx, nz, step, tall)
  return { x0 = x0, z0 = z0, nx = nx, nz = nz, step = step, H = {}, fall = {}, what = {}, tall = tall and {} or nil }
end

local function outline(parts)
  local x0, z0, x1, z1, y0, y1 = huge, huge, -huge, -huge, huge, -huge
  for _, p in ipairs(parts) do
    local mesh = p.mesh
    for i = 1, mesh:getVertexCount() do
      local x, y, z = mesh:getVertex(i)
      x0, x1, z0, z1, y0, y1 = min(x0, x), max(x1, x), min(z0, z), max(z1, z), min(y0, y), max(y1, y)
    end
  end
  return x0, z0, x1, z1, y0, y1
end

-- An object, measured once: heights on its own grid, and what of it can be stood on
local function measured(self, parts, id, own)
  local m = self.models[parts]
  if m ~= nil then return m or nil end
  m = false
  if not M.AIR[id] then
    local x0, z0, x1, z1 = outline(parts)
    if x0 < x1 and z0 < z1 and x1 - x0 < 4096 and z1 - z0 < 4096 then
      local rule = own or R[id]
      local s = (x1 - x0) * (z1 - z0) > 600000 and 4 or M.STEP
      if rule and rule.reach then
        local far = rule.reach * 16
        x0, z0, x1, z1 = max(x0, -far), max(z0, -far), min(x1, far), min(z1, far)
      end
      local gx, gz = floor(x0 / 16) * 16, floor(z0 / 16) * 16
      m = grid(gx, gz, ceil((x1 - gx) / s) + 1, ceil((z1 - gz) / s) + 1, s, true)
      above(self, m, parts, 0, 0, 0, 1, 0)
      m.id, m.kind = id, rule and rule.kind or "roof"
      m.reach = sqrt(max(x0 * x0, x1 * x1) + max(z0 * z0, z1 * z1))
      if rule and rule.tip then
        m.stand = {}
        for at in pairs(m.H) do
          local x, z = ((at % m.nx + 0.5) * s + gx) / 16, ((floor(at / m.nx) + 0.5) * s + gz) / 16
          if abs(x - rule.tip[1]) <= rule.tip[3] and abs(z - rule.tip[2]) <= rule.tip[3] then m.stand[at] = true end
        end
      elseif rule then m.stand = choose(m, rule, 0, 0) end
      m.stairs, m.slide = rule and rule.stairs, rule and rule.slide
    end
  end
  self.models[parts] = m
  return m or nil
end

-- ------- a place ------------------------------------------------------------------------

M.WHOLE = { [28] = true, [249] = true, [30] = true, [31] = true, [32] = true, [33] = true, [34] = true, [35] = true }
-- How a zone's blocks lie: tiles from one to the next
function M.span(z) return z.id == 249 and 128 or 32 end

-- What a place shows or not as its story goes: a train in Anville Town, the castle at the League
local function shown(p, id)
  if id ~= 294 and id ~= 114 then return true end
  local ok, frame = pcall(require("src.core.game5.field.Effects").propFrame, p, nil, id, 2, 0)
  return ok and frame ~= nil
end
local function state(p, z)
  if z.id == 418 then return tostring(require("src.core.game5.script.Trains").parked(p, 117)) end
  if z.id == 136 or z.id == 137 then return tostring(shown(p, 294)) .. tostring(shown(p, 114)) end
  return ""
end

-- The models of one cell of the map: a list of { parts, x, y, z, angle, id }, in units
-- about the middle of the cell, the land itself first
local function cell(self, p, cx, cy)
  local field = self.field
  local z = field:zone(p.map)
  local index, owner = Scenery.cell(field, p, cx, cy)
  if not index then return nil end
  local area = field:zone(field:mapName(owner)) or z
  local scene = field:view()
  scene.season = scene.season or p.season or 1
  local key = tostring(z.matrix) .. "/" .. cx .. "/" .. cy .. "/" .. index .. "/" .. (area.indoor and 0 or scene.season)
  key = key .. "/" .. state(p, area)
  local trains = area.id == 418 and require("src.core.game5.script.Trains")
  local list = self.lists[key]
  if list then return list, index, area, key end
  local models = scene:block(index, area, p)
  local source = field:block(index)
  local ids = {}
  if source then
    local r, at = source.r, source.props
    for i = 1, r.u32(at) do
      local q = at + 4 + (i - 1) * 16
      local id = r.u8(q + 14) * 256 + r.u8(q + 15)
      if trains then id = trains.parked(p, id) end
      if id then ids[#ids + 1] = { r.s32(q) / 4096, r.s32(q + 4) / 4096, -r.s32(q + 8) / 4096, id } end
    end
  end
  list = {}
  for i, m in ipairs(models) do
    local id = nil
    if i > 1 and not m.freeRoam then
      -- (two at the very same spot come in the order they are listed in)
      for k, d in ipairs(ids) do if d[1] == m.x and d[2] == m.y and d[3] == m.z then id = d[4] table.remove(ids, k) break end end
    end
    -- (a door is part of its building, and moves)
    if (i == 1 or id or m.freeRoam) and not m.front and not m.smoke and (not m.scripted or R[id] or shown(p, m.scripted)) then
      list[#list + 1] = { parts = m.parts, x = m.x, y = m.y, z = m.z, angle = m.angle, id = id or m.id, own = type(m.freeRoam) == "table" and m.freeRoam or nil,
        land = m.land or i == 1 and not m.freeRoam, far = m.freeRoam and m.land }
    end
  end
  self.lists[key] = list
  return list, index, area, key
end

-- One chunk of land with everything that stands on it or reaches into it
local function chunk(self, p, kx, ky)
  local field, n = self.field, M.CHUNK
  local z = field:zone(p.map)
  if not z then return nil end
  local span = M.span(z)
  local cx, cy = floor(kx * n / span), floor(ky * n / span)
  local _, index, area = cell(self, p, cx, cy)
  local key = tostring(z.matrix) .. "/" .. kx .. "/" .. ky .. "/" .. tostring(index) .. "/" .. (p.season or 0) .. "/" .. (self.version or 0) .. "/" .. (area and state(p, area) or "")
  local c = self.chunks[key]
  if c ~= nil then return c or nil end
  -- (the middle of a cell is at tile (c + 0.5) * span - 0.5)
  local size = n * 16 / M.LAND
  local g = grid(0, 0, size, size, M.LAND, false)
  c = { land = g, props = {}, key = key, zone = area or z }
  -- (the harbor of Castelia City and Skyarrow Bridge are built of pieces far larger than their cells)
  local whole = M.WHOLE[z.id]
  for by = whole and 0 or cy - 1, whole and z.matrix.height - 1 or cy + 1 do
    for bx = whole and 0 or cx - 1, whole and z.matrix.width - 1 or cx + 1 do
      local list = cell(self, p, bx, by)
      if list then
        local ox, oz = ((bx + 0.5) * span - kx * n) * 16, ((by + 0.5) * span - ky * n) * 16
        for _, m in ipairs(list) do
          local cos, sin = math.cos(m.angle), math.sin(m.angle)
          if abs(cos) > 0.9999 then cos, sin = cos > 0 and 1 or -1, 0 end
          if m.land then
            if whole or m.far or bx == cx and by == cy then above(self, g, m.parts, ox + m.x, m.y, oz + m.z, cos, sin) end
          else
            local it = measured(self, m.parts, m.id, m.own)
            if it then
              local px, pz = ox + m.x, oz + m.z
              if px + it.reach >= 0 and px - it.reach <= n * 16 and pz + it.reach >= 0 and pz - it.reach <= n * 16 then
                c.props[#c.props + 1] = { it = it, x = px, y = m.y, z = pz, cos = cos, sin = sin }
              end
            end
          end
        end
      end
    end
  end
  local rule = c.zone and P[c.zone.id]
  if rule and next(g.H) then
    c.built, c.top = choose(g, rule, kx * n - 0.5, ky * n - 0.5, function(x, y, h) return self:walked(p, x, y, h) end), rule.top
  end
  self.chunks[key] = c
  return c
end

-- Ground the game itself lets you walk on, at about this height
function M:walked(p, x, y, h)
  local field = self.field
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  local plan = self:plan(p)
  if plan then
    local spot = plan.spots[tx .. ":" .. ty]
    if spot and spot.h and abs(spot.h - h) <= 14 then return true end
    if not self.mixed then return false end
  end
  local index = field:gridCell(p, tx, ty)
  local block = index and field:block(index)
  if not (block and block.grid) then return false end
  local at = (tx % block.width + ty % block.height * block.width) * 8
  local r = block.r
  local attr, flags = r.u16(block.grid + at + 4), r.u16(block.grid + at + 6)
  if flags % 2 == 1 or attr >= 61 and attr <= 68 then
    if not block.upper then return false end
    return r.u16(block.upper + at + 6) % 2 == 0 and abs(self:floor(p, x, y, true) - h) <= 10
  end
  return abs(self:floor(p, x, y) - h) <= 10 or block.upper ~= nil and abs(self:floor(p, x, y, true) - h) <= 10
end

-- the game's own floor there
function M:floor(p, x, y, upper)
  local E = self.Elevation
  if not E then E = require("src.core.game5.field.Forest") self.Elevation = E end
  local q = self.probe
  if not q then q = {} self.probe = q end
  q.map, q.season, q.services, q.vars, q.flags, q.rail, q.upper = p.map, p.season, p.services, p.vars, p.flags, nil, upper
  local ok, h = pcall(E.height, self.field, q, x, y, upper)
  return ok and h or 0
end

-- The spots of a place that is walked along lines (Castelia City, Skyarrow Bridge):
-- the engine's own list, with the height of each. nil anywhere else.
function M:plan(p)
  if self.planned == p.map then return self.spots end
  self.planned, self.spots, self.mixed = p.map, nil, false
  local field = self.field
  if p.map == "zone:121" or p.map == "zone:137" or not field:supportsRail(p.map) then return nil end
  local Rails = require("src.core.game5.field.Rails")
  local ok, plan = pcall(Rails.plan, field, { map = p.map })
  if not ok or not plan then return nil end
  for _, s in pairs(plan.spots) do
    if not s.h then
      local wx, h = Rails.world(field, { map = p.map, rail = s.rail }, s.x, s.y, s.rail)
      s.h = wx and h * 16 or 0
    end
  end
  self.spots, self.mixed = plan, Rails.isMixed(p.map)
  return plan
end

function M:forget()
  self.chunks, self.lists, self.planned = {}, {}, nil
  self.version = (self.version or 0) + 1
end

-- ------- asking -----------------------------------------------------------------------------

-- Everything over one point
local function look(self, p, x, y)
  local wx, wy = (x + 0.5) * 16, (y + 0.5) * 16
  local n = M.CHUNK * 16
  local kx, ky = floor(wx / n), floor(wy / n)
  local c = chunk(self, p, kx, ky)
  if not c then return nil end
  wx, wy = wx - kx * n, wy - ky * n
  local g = c.land
  local at = floor(wy / g.step) * g.nx + floor(wx / g.step)
  local ground, slope, what = g.H[at], g.fall[at], g.what[at]
  local high, it, where, tall, off
  local baseX, baseZ = kx * n, ky * n
  for _, o in ipairs(c.props) do
    local dx, dz = wx - o.x, wy - o.z
    if o.cos ~= 1 then dx, dz = dx * o.cos - dz * o.sin, dx * o.sin + dz * o.cos end
    local m = o.it
    local i, j = floor((dx - m.x0) / m.step), floor((dz - m.z0) / m.step)
    if i >= 0 and j >= 0 and i < m.nx and j < m.nz then
      local k = j * m.nx + i
      local h, t = m.H[k], m.tall[k]
      if t and t + o.y > (tall or -huge) then tall = t + o.y end
      if h and h + o.y > (high or -huge) then high, it, where, off = h + o.y, m, k, o end
    end
  end
  return ground, slope, what, high, it, where, tall, c, at, off, baseX, baseZ
end
M.look = look

-- The topmost thing there, trees, walls and masts included, or nil: what a flight clears
function M:heightAt(p, x, y)
  local ground, _, _, high, _, _, tall = look(self, p, x, y)
  local top = ground
  if high and (not top or high > top) then top = high end
  if tall and (not top or tall > top) then top = tall end
  return top
end

-- what one could fall onto: no walls and masts
function M:under(p, x, y)
  local ground, _, what, high, it = look(self, p, x, y)
  return ground, high, it, what
end

local function level(self, p, x, y)
  local ground, slope, what, high = look(self, p, x, y)
  if not ground or not what or what <= 0 or slope > tan(rad(M.LEVEL)) or high and high > ground + 2 then return nil end
  return ground
end

-- Where feet at (x, y) rest up there: "roof", "top", "tip" or "pool", the height, and the
-- object if it is one. Ground the game lets you walk on is the game's own, and nil here.
function M:standAt(p, x, y)
  local ground, slope, what, high, it, where, _, c, at, o = look(self, p, x, y)
  if high and (not ground or high > ground) then
    if it.stand and it.stand[where] then return it.kind, it.kind == "pool" and high - M.WADE or high, it, o end
    return nil
  end
  -- (this mod's own lakes and sea: surfed on)
  local own, level0 = Scenery.tile(p, self.field, x, y)
  -- (between its trees there is no room)
  if own == "trees" then return nil end
  if own == "water" then
    -- (a bank reaches out into the water at its foot: not on top of that)
    for j = -1, 1 do
      for i = -1, 1 do
        local next = Scenery.tile(p, self.field, x + i * M.OFF, y + j * M.OFF)
        if next and next ~= "water" then return nil end
      end
    end
    return "sea", level0
  end
  -- (its own flat ground: right up to where the tile ends)
  if own == "land" and ground and abs(ground - level0) <= 4 then return "top", ground end
  if not ground then return nil end
  if c.built and c.built[at] then
    if self:walked(p, x, y, ground) then return nil end
    return c.top and "top" or "roof", ground
  end
  if P[c.zone.id] and self:plan(p) then return nil end
  if what <= 0 or slope > tan(rad(M.LEVEL)) then return nil end
  if self:walked(p, x, y, ground) then return nil end
  -- (the sea's floor and a river's are level ground too, under water)
  if self:wet(p, x, y) then return nil end
  local a, b = (M.FOOT_W / 2 - 1) / 16, (M.FOOT_D / 2 - 1) / 16
  for j = -1, 1 do
    for i = -1, 1 do
      if i ~= 0 or j ~= 0 then
        local beside = level(self, p, x + i * a, y + j * b)
        if not beside or abs(beside - ground) > 4 then return nil end
      end
    end
  end
  return "top", ground
end

-- What one stands on there (lib/ach_ds): the number of an object and where its middle is, or
-- the land of a place that is built, or nothing
function M:on(p, x, y)
  local ground, _, _, high, it, _, _, c, at, o, bx, bz = look(self, p, x, y)
  if high and it and (not ground or high > ground) then
    -- (a tower of Castelia has no place of its own: its middle is where it stands)
    local mx, mz = it.x0 + it.nx * it.step / 2, it.z0 + it.nz * it.step / 2
    return { id = it.id or "own", x = floor((bx + o.x + mx * o.cos + mz * o.sin) / 16), z = floor((bz + o.z - mx * o.sin + mz * o.cos) / 16), h = high }
  end
  return { built = c and c.built and c.built[at] and true or nil, h = ground }
end

-- water the game swims on
function M:wet(p, x, y)
  local field = self.field
  local tx, ty = floor(x + 0.5), floor(y + 0.5)
  local index = field:gridCell(p, tx, ty)
  local block = index and field:block(index)
  if not (block and block.grid) then return false end
  local at = block.grid + (tx % block.width + ty % block.height * block.width) * 8
  return block.r.u16(at + 6) % 4 >= 2
end

-- A walk up there from one place to another close by: the new height and kind, or nil
-- where the edge holds you
function M:step(p, x, y, h, tx, ty)
  local kind, to, it, o = self:standAt(p, tx, ty)
  if kind and abs(to - h) <= M.JOIN then return to, kind, it, o end
end

-- ------- flying -----------------------------------------------------------------------------

function M:highest(p, x, y, dx, dy)
  local top
  local function see(a, b, less)
    local h = self:heightAt(p, a, b)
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
      see(x + dx * along - dy * s, y + dy * along + dx * s, max(0, along - M.AHEAD) * climb)
    end
  end
  for b = -1, 1 do for a = -1, 1 do see(x + a * 0.75, y + b * 0.75) end end
  return top
end

-- One frame of cruising, as in lib/surface_ds
function M:fly(state, p, x, y, dx, dy, ground, cruise, frames)
  local k = max(0.25, min(4, frames or 1))
  local top = self:highest(p, x, y, dx, dy) or ground
  local z = self.field:zone(p.map)
  local want = max(ground + cruise, top + M.CLEAR, z and P[z.id] and P[z.id].sky or -huge)
  state.y = state.y or want
  local gap = want - state.y
  if gap > 0 then state.y = state.y + min(M.UP * k, max(gap * min(1, 0.14 * k), min(gap, 1)))
  else state.y = state.y + max(-M.DOWN * k, gap * min(1, 0.14 * k)) end
  local under = self:heightAt(p, x, y)
  if under and state.y < under + 2 then state.y = under + 2 end
  return state.y
end

return M
