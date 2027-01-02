-- FREE ROAM / castelia_bw: Castelia City from above (1.9.91).
--
-- The game never shows the city from above, and most of its towers are two walls with
-- nothing on top and nothing behind. Here they get a roof in the building's own color, the
-- two walls that are missing, and a second row of taller buildings behind them: the black is
-- gone, and where a flight can't go on there is a front with windows, not an invisible wall.
--
-- Read off the game's own models while it runs: every tower is found by its walls.

local V = ...
local M = {}
local floor, abs, max, min, sqrt, huge = math.floor, math.abs, math.max, math.min, math.sqrt, math.huge

M.HIGH = 96               -- units: what is lower has a roof already, or is a shop's sign
M.WIDE = 24               -- ...and what is narrower is a lamp
M.LARGE = 320             -- ...and wider the sky
M.RIM = 6                 -- how broad the edge of a roof is

local STREETS = { [31] = true, [32] = true, [33] = true, [34] = true, [35] = true }
M.ZONES = { [28] = true, [30] = true, [31] = true, [32] = true, [33] = true, [34] = true, [35] = true }

local FORMAT = { { "VertexPosition", "float", 3 }, { "VertexTexCoord", "float", 2 }, { "VertexColor", "byte", 4 }, { "VertexNormal", "float", 4 } }

-- ------- pictures ---------------------------------------------------------------------------

-- the middle color of a wall's picture
local colors = setmetatable({}, { __mode = "k" })
local function color(image)
  if not image then return { 0.6, 0.6, 0.62 } end
  local c = colors[image]
  if c then return c end
  c = { 0.6, 0.6, 0.62 }
  pcall(function()
    local G = love.graphics
    local w, h = image:getDimensions()
    local canvas = G.newCanvas(w, h, { dpiscale = 1 })
    G.push("all") G.reset() G.setCanvas(canvas) G.clear(0, 0, 0, 0) G.draw(image) G.pop()
    local data = canvas:newImageData()
    canvas:release()
    local r, g, b, n = 0, 0, 0, 0
    data:mapPixel(function(_, _, x, y, z, a) if a > 0.5 then r, g, b, n = r + x, g + y, b + z, n + 1 end return x, y, z, a end)
    data:release()
    if n > 0 then c = { r / n, g / n, b / n } end
  end)
  colors[image] = c
  return c
end

-- paving of a roof in that color: slabs with a joint, and the rim a bit lighter
local paved = {}
local function paving(c, light)
  local key = floor(c[1] * 24) .. "/" .. floor(c[2] * 24) .. "/" .. floor(c[3] * 24) .. (light and "+" or "")
  if not paved[key] then
    local grey = (c[1] + c[2] + c[3]) / 3
    -- (a dark tower has no black roof: one has to see somebody stand on it)
    local k = max(0.42, min(0.7, grey * 1.1)) / max(0.05, grey)
    local r, g, b = (c[1] * 0.7 + grey * 0.3) * k, (c[2] * 0.7 + grey * 0.3) * k, (c[3] * 0.7 + grey * 0.3) * k
    local data = love.image.newImageData(16, 16)
    data:mapPixel(function(x, y)
      local v = 1 + ((x * 7 + y * 13) % 5 - 2) * 0.012
      if light then v = y < 2 and 1.28 or 1.16 elseif x == 0 or y == 0 then v = 0.86 elseif x == 1 or y == 1 then v = 1.06 end
      return min(1, r * v), min(1, g * v), min(1, b * v), 1
    end)
    local image = love.graphics.newImage(data)
    data:release()
    image:setFilter("nearest", "nearest")
    image:setWrap("repeat", "repeat")
    paved[key] = image
  end
  return paved[key]
end

local function part(like, image, vertices)
  if #vertices < 3 then return nil end
  local mesh = love.graphics.newMesh(FORMAT, vertices, "triangles", "static")
  mesh:setTexture(image)
  local out = {}
  for k, v in pairs(like) do out[k] = v end
  out.mesh, out.cull, out.joint, out.environment, out.mapped, out.blended, out.mixed, out.alpha, out.uv, out.scroll = mesh, "none", nil, nil, nil, false, false, 1, nil, nil
  out.material = "free_top"
  return out
end

-- ------- shapes -------------------------------------------------------------------------------

local function hull(points)
  table.sort(points, function(a, b) return a[1] < b[1] or a[1] == b[1] and a[2] < b[2] end)
  local out = {}
  local function turn(a, b, c) return (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]) end
  for pass = 1, 2 do
    local from = #out
    for i = pass == 1 and 1 or #points, pass == 1 and #points or 1, pass == 1 and 1 or -1 do
      while #out >= from + 2 and turn(out[#out - 1], out[#out], points[i]) <= 0.01 do out[#out] = nil end
      out[#out + 1] = points[i]
    end
    out[#out] = nil
  end
  return out
end
local function area(poly)
  local s = 0
  for i, a in ipairs(poly) do local b = poly[i % #poly + 1] s = s + a[1] * b[2] - b[1] * a[2] end
  return abs(s) / 2
end
local function middle(poly)
  local x, y = 0, 0
  for _, a in ipairs(poly) do x, y = x + a[1], y + a[2] end
  return x / #poly, y / #poly
end
local function within(poly, x, y)
  local sign
  for i, a in ipairs(poly) do
    local b = poly[i % #poly + 1]
    local s = (b[1] - a[1]) * (y - a[2]) - (b[2] - a[2]) * (x - a[1])
    if abs(s) > 1e-6 then
      if sign == nil then sign = s > 0 elseif sign ~= (s > 0) then return false end
    end
  end
  return true
end
-- the same outline, so much further in
local function inset(poly, by)
  local out, n = {}, #poly
  local cx, cy = middle(poly)
  local lines = {}
  for i = 1, n do
    local a, b = poly[i], poly[i % n + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l = sqrt(dx * dx + dy * dy)
    local nx, ny = -dy / l, dx / l
    if (cx - a[1]) * nx + (cy - a[2]) * ny < 0 then nx, ny = -nx, -ny end
    lines[i] = { a[1] + nx * by, a[2] + ny * by, dx / l, dy / l }
  end
  for i = 1, n do
    local p, q = lines[(i - 2) % n + 1], lines[i]
    local det = p[3] * q[4] - p[4] * q[3]
    if abs(det) < 1e-4 then out[i] = { q[1], q[2] }
    else
      local t = ((q[1] - p[1]) * q[4] - (q[2] - p[2]) * q[3]) / det
      out[i] = { p[1] + p[3] * t, p[2] + p[4] * t }
    end
  end
  return out
end

-- ------- reading the towers ----------------------------------------------------------------------

local function key(x, y, z) return floor(x + 0.5) .. "," .. floor(y + 0.5) .. "," .. floor(z + 0.5) end

local function towers(parts)
  local parent = {}
  local function find(k)
    while parent[k] ~= k do parent[k] = parent[parent[k]] k = parent[k] end
    return k
  end
  local walls, flats = {}, {}
  for _, p in ipairs(parts) do
    if not p.blended or p.mixed then
      local mesh = p.mesh
      for i = 1, mesh:getVertexCount() - 2, 3 do
        local a, b, c = { mesh:getVertex(i) }, { mesh:getVertex(i + 1) }, { mesh:getVertex(i + 2) }
        if max(a[2], b[2], c[2]) >= M.HIGH then
          local ux, uy, uz, wx, wy, wz = b[1] - a[1], b[2] - a[2], b[3] - a[3], c[1] - a[1], c[2] - a[2], c[3] - a[3]
          local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
          local l = sqrt(nx * nx + ny * ny + nz * nz)
          if l > 1e-6 then
            if abs(ny) / l < 0.35 then
              local t = { p = p, a, b, c, area = l / 2 }
              t.k = { key(a[1], a[2], a[3]), key(b[1], b[2], b[3]), key(c[1], c[2], c[3]) }
              for e = 1, 3 do parent[t.k[e]] = parent[t.k[e]] or t.k[e] end
              parent[find(t.k[1])] = find(t.k[2])
              parent[find(t.k[2])] = find(t.k[3])
              walls[#walls + 1] = t
            elseif abs(ny) / l > 0.7 then flats[#flats + 1] = { a, b, c } end
          end
        end
      end
    end
  end
  local groups, list = {}, {}
  for _, t in ipairs(walls) do
    local r = find(t.k[1])
    local g = groups[r]
    if not g then g = { top = -huge, low = huge } groups[r] = g list[#list + 1] = g end
    g[#g + 1] = t
    for e = 1, 3 do g.top, g.low = max(g.top, t[e][2]), min(g.low, t[e][2]) end
  end
  table.sort(list, function(a, b) return a.top > b.top end)
  return list, flats
end

-- the outline of a tower's top: what its walls show of it, and the corner that closes it
local function outline(g)
  local points, seen, edges, degree = {}, {}, {}, {}
  for _, t in ipairs(g) do
    for e = 1, 3 do
      local p, q = t[e], t[e % 3 + 1]
      if p[2] >= g.top - 3 then
        local k = key(p[1], 0, p[3])
        if not seen[k] then seen[k] = { p[1], p[3], k = k } points[#points + 1] = seen[k] end
        if q[2] >= g.top - 3 then
          local m = key(q[1], 0, q[3])
          if m ~= k then
            local one = k < m and k .. "|" .. m or m .. "|" .. k
            if not edges[one] then
              edges[one] = { k, m }
              degree[k], degree[m] = (degree[k] or 0) + 1, (degree[m] or 0) + 1
            end
          end
        end
      end
    end
  end
  local x0, x1, z0, z1 = huge, -huge, huge, -huge
  for _, p in ipairs(points) do x0, x1, z0, z1 = min(x0, p[1]), max(x1, p[1]), min(z0, p[2]), max(z1, p[2]) end
  if #points < 3 or x1 - x0 > M.LARGE or z1 - z0 > M.LARGE then return nil end
  local ends = {}
  for k, n in pairs(degree) do if n == 1 and seen[k] then ends[#ends + 1] = k end end
  local closing
  if #ends == 2 then
    local function line(k)
      for _, e in pairs(edges) do
        if e[1] == k or e[2] == k then
          local a, b = seen[k], seen[e[1] == k and e[2] or e[1]]
          if not b then return nil end
          local dx, dz = b[1] - a[1], b[2] - a[2]
          local l = sqrt(dx * dx + dz * dz)
          return a, dx / l, dz / l
        end
      end
    end
    local a, ax, az = line(ends[1])
    local b, bx, bz = line(ends[2])
    if a and b then
      local det = ax * bz - az * bx
      if abs(det) < 0.3 then return nil end
      local t = ((b[1] - a[1]) * bz - (b[2] - a[2]) * bx) / det
      local kx, kz = a[1] + ax * t, a[2] + az * t
      closing = { a[1] + b[1] - kx, a[2] + b[2] - kz }
      points[#points + 1] = closing
    end
  end
  local poly = hull(points)
  if #poly < 3 or area(poly) < M.WIDE * M.WIDE then return nil end
  return poly, closing, ends[1] and seen[ends[1]], ends[2] and seen[ends[2]]
end

local function triangle(list, a, b, c, nx, ny, nz)
  for _, p in ipairs({ a, b, c }) do list[#list + 1] = { p[1], p[2], p[3], p[4], p[5], 1, 1, 1, 1, nx, ny, nz, 1 } end
end

-- how large a wall's picture is laid: across and down a unit
local function laid(g)
  local best
  for _, t in ipairs(g) do if not best or t.area > best.area then best = t end end
  local a, b, c = best[1], best[2], best[3]
  local hx, hz = 0, 0
  for _, q in ipairs({ { a, b }, { b, c }, { a, c } }) do
    local dx, dz = q[2][1] - q[1][1], q[2][3] - q[1][3]
    if dx * dx + dz * dz > hx * hx + hz * hz then hx, hz = dx, dz end
  end
  local l = sqrt(hx * hx + hz * hz)
  hx, hz = hx / max(l, 1e-6), hz / max(l, 1e-6)
  local function across(p) return p[1] * hx + p[3] * hz end
  local s1, t1, s2, t2 = across(b) - across(a), b[2] - a[2], across(c) - across(a), c[2] - a[2]
  local det = s1 * t2 - s2 * t1
  if abs(det) < 1e-6 then return best, 1 / 32, 0, 0, 1 / 32 end
  local function solve(i)
    local d1, d2 = b[i] - a[i], c[i] - a[i]
    return (d1 * t2 - d2 * t1) / det, (s1 * d2 - s2 * d1) / det
  end
  local us, ut = solve(4)
  local vs, vt = solve(5)
  return best, us, ut, vs, vt
end

local function wall(list, x0, z0, x1, z1, low, high, us, ut, vs, vt)
  local dx, dz = x1 - x0, z1 - z0
  local l = sqrt(dx * dx + dz * dz)
  if l < 1 then return end
  local nx, nz = -dz / l, dx / l
  -- (in pieces: a picture is laid over and over, and the numbers stay small)
  local function at(s, y)
    return { x0 + dx * s / l, y, z0 + dz * s / l, s * us + (y - low) * ut, s * vs + (y - low) * vt }
  end
  triangle(list, at(0, low), at(l, low), at(l, high), nx, 0, nz)
  triangle(list, at(0, low), at(l, high), at(0, high), nx, 0, nz)
end

-- ------- roofs ---------------------------------------------------------------------------------------

local ROOF = { low = 60, steep = 30 }

local function roofs(parts)
  local out = {}
  local list, flats = towers(parts)
  local done = {}
  for _, g in ipairs(list) do
    local poly, closing, a, b = outline(g)
    local cx, cz
    if poly then cx, cz = middle(poly) end
    local there = poly == nil
    for _, d in ipairs(done) do if not there and g.top < d.top + 2 and within(d.poly, cx, cz) then there = true end end
    for _, t in ipairs(flats) do
      if not there and abs((t[1][2] + t[2][2] + t[3][2]) / 3 - g.top) <= 48
        and within({ { t[1][1], t[1][3] }, { t[2][1], t[2][3] }, { t[3][1], t[3][3] } }, cx, cz) then there = true end
    end
    if not there then
      done[#done + 1] = { poly = poly, top = g.top }
      local best, us, ut, vs, vt = laid(g)
      local tint = color(best.p.mesh:getTexture())
      local plates, rims, walls = {}, {}, {}
      local y = g.top - 3
      local inner = inset(poly, M.RIM)
      for i = 2, #inner - 1 do
        local function at(p) return { p[1], y, p[2], p[1] / 16, p[2] / 16 } end
        triangle(plates, at(inner[1]), at(inner[i]), at(inner[i + 1]), 0, 0.998, 0)
      end
      for i = 1, #poly do
        local j = i % #poly + 1
        local p, q, r, s = poly[i], poly[j], inner[j], inner[i]
        local long = sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) / 16
        local high = g.top + 1
        local A, B, C, D = { p[1], high, p[2], 0, 0 }, { q[1], high, q[2], long, 0 }, { r[1], high, r[2], long, 0.4 }, { s[1], high, s[2], 0, 0.4 }
        triangle(rims, A, B, C, 0, 0.998, 0) triangle(rims, A, C, D, 0, 0.998, 0)
        local E, F = { r[1], y, r[2], long, 0.8 }, { s[1], y, s[2], 0, 0.8 }
        triangle(rims, D, C, E, 0, 0.5, 0.86) triangle(rims, D, E, F, 0, 0.5, 0.86)
      end
      -- a box or two on the larger ones, as on other flat roofs of these games
      local size = area(inner) / 256
      local seed = floor(abs(cx) * 7 + abs(cz) * 3 + g.top)
      for n = 1, size > 40 and 2 or size > 18 and 1 or 0 do
        local t = 0.28 + 0.1 * (seed % 3)
        local c = inner[(seed + n * 2) % #inner + 1]
        local bx, bz = cx + (c[1] - cx) * t, cz + (c[2] - cz) * t
        local w, d, h = 12 + seed % 3 * 3, 10 + seed % 2 * 4, 12
        local x0, x1, z0, z1 = bx - w, bx + w, bz - d, bz + d
        local function at(px, py, pz, u, v) return { px, py, pz, u, v } end
        triangle(rims, at(x0, y + h, z0, 0, 0.3), at(x1, y + h, z0, 1, 0.3), at(x1, y + h, z1, 1, 1), 0, 0.998, 0)
        triangle(rims, at(x0, y + h, z0, 0, 0.3), at(x1, y + h, z1, 1, 1), at(x0, y + h, z1, 0, 1), 0, 0.998, 0)
        for _, s in ipairs({ { x0, z1, x1, z1, 0, 1 }, { x0, z0, x0, z1, -1, 0 }, { x1, z0, x1, z1, 1, 0 } }) do
          triangle(plates, at(s[1], y, s[2], 0, 0), at(s[3], y, s[4], 1, 0), at(s[3], y + h, s[4], 1, 0.6), s[5], 0.3, s[6])
          triangle(plates, at(s[1], y, s[2], 0, 0), at(s[3], y + h, s[4], 1, 0.6), at(s[1], y + h, s[2], 0, 0.6), s[5], 0.3, s[6])
        end
      end
      if closing and a and b then
        wall(walls, a[1], a[2], closing[1], closing[2], g.low, g.top, us, ut, vs, vt)
        wall(walls, closing[1], closing[2], b[1], b[2], g.low, g.top, us, ut, vs, vt)
      end
      local made = {}
      made[#made + 1] = part(best.p, paving(tint), plates)
      made[#made + 1] = part(best.p, paving(tint, true), rims)
      made[#made + 1] = part(best.p, best.p.mesh:getTexture(), walls)
      if #made > 0 then out[#out + 1] = { parts = made, x = 0, y = 0, z = 0, angle = 0, freeRoam = ROOF } end
    end
  end
  return out
end

-- ------- the second row ----------------------------------------------------------------------------------

-- a few kinds of window wall of the place itself
local function fronts(parts)
  local list = towers(parts)
  local out = {}
  for _, g in ipairs(list) do
    if g.top - g.low > 90 then
      local best, us, ut, vs, vt = laid(g)
      local image = best.p.mesh:getTexture()
      local new = image ~= nil
      for _, o in ipairs(out) do if o.image == image then new = false end end
      if new then out[#out + 1] = { like = best.p, image = image, us = us, ut = ut, vs = vs, vt = vt } end
      if #out >= 5 then break end
    end
  end
  return out
end

-- a block of a house, by its four corners in units, as high as it says
local function house(sheets, kind, corners, high)
  local s = sheets[kind]
  if not s then s = {} sheets[kind] = s end
  local cx, cz = middle(corners)
  for i, a in ipairs(corners) do
    local b = corners[i % #corners + 1]
    wall(s, a[1], a[2], b[1], b[2], -8, high, kind.us, kind.ut, kind.vs, kind.vt)
  end
  local top = sheets[kind.image] or {}
  sheets[kind.image] = top
  for i = 2, #corners - 1 do
    local function at(p) return { p[1], high, p[2], p[1] / 16, p[2] / 16 } end
    triangle(top, at(corners[1]), at(corners[i]), at(corners[i + 1]), 0, 0.998, 0)
  end
end
local function finish(sheets, flag)
  local parts = {}
  for kind, vertices in pairs(sheets) do
    if type(kind) == "table" then
      parts[#parts + 1] = part(kind.like, kind.image, vertices)
      if sheets[kind.image] then parts[#parts + 1] = part(kind.like, paving(color(kind.image)), sheets[kind.image]) end
    end
  end
  if sheets.ground then parts[#parts + 1] = part(sheets.like, paving({ 0.45, 0.45, 0.48 }), sheets.ground) end
  if #parts == 0 then return nil end
  local e = { parts = parts, x = 0, y = 0, z = 0, angle = 0, freeRoam = true, front = true }
  if flag then e[flag] = true end
  return e
end

local function row(zone, cy, kinds)
  local out = {}
  if #kinds == 0 then return out end
  local function size(n, k) return ((n * 73 + k * 151 + zone * 37) % 101) / 101 end
  local groups = { inside = {}, both = {} }
  for side = 0, 1 do
    local z, n = cy == 0 and -44 or 32, 0
    local to = cy == 0 and 32 or 108
    while z < to do
      n = n + 1
      local long = 9 + floor(size(n, side + 1) * 7)
      local high = (31 + size(n, side + 3) * 11) * 16
      local back = 9 + floor(size(n, side + 5) * 5)
      local step = size(n, side + 7) * 1.2
      local x0, x1
      if side == 0 then x1 = -6.2 - step x0 = x1 - back else x0 = 38.2 + step x1 = x0 + back end
      local inside = zone == 32 and z < 26 or zone ~= 32
      local function u(t) return (t - 15.5) * 16 end
      local function w(t) return (t - 15.5 - cy * 32) * 16 end
      house(inside and groups.inside or groups.both, kinds[(n + side * 2) % #kinds + 1], { { u(x0), w(z) }, { u(x1), w(z) }, { u(x1), w(z + long - 0.4) }, { u(x0), w(z + long - 0.4) } }, high)
      z = z + long
    end
  end
  -- the ground between the rows
  local ground = {}
  for _, s in ipairs({ { -22, -0.5 }, { 31.5, 54 } }) do
    local x0, x1, z0, z1 = (s[1] - 15.5) * 16, (s[2] - 15.5) * 16, cy == 0 and -700 or -256, cy == 0 and 256 or 900
    local function at(x, z) return { x, -1.5, z, x / 32, z / 32 } end
    triangle(ground, at(x0, z0), at(x1, z0), at(x1, z1), 0, 0.998, 0) triangle(ground, at(x0, z0), at(x1, z1), at(x0, z1), 0, 0.998, 0)
  end
  groups.inside.ground, groups.inside.like = ground, kinds[1].like
  out[#out + 1] = finish(groups.inside, "inside")
  out[#out + 1] = finish(groups.both)
  return out
end

-- around a middle: from angle to angle, as seen from inside or from outside
local function circle(kinds, mx, mz, near, deep, from, to, low, more, zone, flag)
  local groups, n = {}, 0
  if #kinds == 0 then return nil end
  local function size(k) return ((n * 73 + k * 151 + zone * 37) % 101) / 101 end
  local a = from
  while a < to do
    n = n + 1
    local wide = (9 + size(1) * 6) / near
    local b = min(to, a + wide)
    local r0, r1 = near + size(2) * 2, near + deep
    local function at(r, t) return { (mx + math.cos(t) * r - 15.5) * 16, (mz + math.sin(t) * r - 15.5) * 16 } end
    house(groups, kinds[n % #kinds + 1], { at(r0, a), at(r0, b - 0.3 / near), at(r1, b - 0.3 / near), at(r1, a) }, (low + size(3) * more) * 16)
    a = b
  end
  return finish(groups, flag)
end

-- ------- asked for ------------------------------------------------------------------------------------------

local kept = {}
function M.forget() kept = {} end

-- What a block of the city gets besides its own models. cell: which one of the map's it is
function M.extras(zone, cx, cy, block, season)
  local k = zone .. "/" .. cx .. "/" .. cy .. "/" .. tostring(season)
  if kept[k] then return kept[k] end
  local out = {}
  local land = block[1] and block[1].parts
  if land then
    local ok, list = pcall(roofs, land)
    if ok then for _, e in ipairs(list) do out[#out + 1] = e end else V.warnOnce("castelia.roofs", list) end
    local okay, err = pcall(function()
      if STREETS[zone] then for _, e in ipairs(row(zone, cy, fronts(land))) do out[#out + 1] = e end
      elseif zone == 30 then
        local kinds = fronts(land)
        out[#out + 1] = circle(kinds, 15.5, 12.5, 37, 12, math.rad(150), math.rad(390), 28, 10, 30, "inside")
        out[#out + 1] = circle(kinds, 15.5, 12.5, 30, 12, math.rad(-12), math.rad(192), 26, 10, 31, "outside")
      elseif zone == 28 and cx == 0 and cy == 0 then
        out[#out + 1] = circle(fronts(land), 47.8, 47, 9, 5, 0, math.rad(360), 32, 8, 28, "inside")
      end
    end)
    if not okay then V.warnOnce("castelia.row", err) end
  end
  kept[k] = out
  return out
end

-- ------- how far a flight goes ---------------------------------------------------------------------------------

function M.wall(S, p, zone, x, y)
  if STREETS[zone] then
    if x < -4.6 or x > 35.6 then return "front" end
    if y < -12 or y > 75 then return "edge" end
  elseif zone == 30 then
    if (x - 15.5) ^ 2 + (y - 12.5) ^ 2 > 31 * 31 then return "front" end
  elseif zone == 28 then
    local r = (x - 47.8) ^ 2 + (y - 47) ^ 2
    if r < 17 * 17 then return "front" end
    if y < 26 then return "edge" end
    local plan = S.surface:plan(p)
    local near = false
    for _, s in pairs(plan and plan.spots or {}) do
      local at = s.at
      if not at then
        local wx, wy = M.worldOf(S.field:railData(p.map), s.rail, s.x, s.y)
        at = { wx or 1e6, wy or 1e6 }
        s.at = at
      end
      if (at[1] - x) ^ 2 + (at[2] - y) ^ 2 < 196 then near = true break end
    end
    if not near then return "edge" end
  elseif zone >= 36 and zone <= 40 then
    if x < -4 or y < -4 or x > 35 or y > 35 then return "edge" end
  end
end

return M
