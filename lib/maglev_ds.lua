-- FREE ROAM / maglev_ds: the Magnet Train's track in HeartGold and SoulSilver, all the way from
-- Goldenrod City to Saffron City. The games only have its two ends: a stretch in Goldenrod and
-- one over Route 32.
--
-- It is made of that one: a length of track and a pillar, copied from Route 32 and laid along
-- the line in lib/maglev_line. It can be landed on and walked along like the game's own
-- (lib/surface_ds). Its pillars stand in woods, on cliffs and in water, never where one walks.

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
local V = ...
local M = {}

M.FROM = { 14, 11 }                       -- the square of Route 32 it is copied from
M.LENGTH, M.X, M.Z, M.Y = 128, -128, 80, 149   -- one length of it there: where it starts, its middle, its height
M.PILLAR = { 144, 80 }
M.PARTS = { senro_out = true, overpass = true, ko_foot = true }

-- The game's own track over Route 32 reaches half a length past that square, both ways. It is
-- drawn with it, but to be stood on it counts with the squares it is over
M.OVERHANG = { { way = { 7040, 5968, 7168, 5968 }, height = { 0, 149, 128, 149 } },
  { way = { 7680, 5968, 7808, 5968 }, height = { 0, 149, 128, 149 } } }

local line
local function data()
  if line == nil then
    local ok, it = pcall(function()
      local file = V.require("maglev_line")
      file.all = {}
      for _, leg in ipairs(file.legs) do file.all[#file.all + 1] = leg end
      for _, leg in ipairs(M.OVERHANG) do file.all[#file.all + 1] = leg end
      for _, leg in ipairs(file.all) do
        local w, at = leg.way, { 0 }
        for i = 3, #w, 2 do at[#at + 1] = at[#at] + sqrt((w[i] - w[i - 2]) ^ 2 + (w[i + 1] - w[i - 1]) ^ 2) end
        leg.at, leg.long = at, at[#at]
        leg.n = max(1, floor(leg.long / M.LENGTH + 0.5))
        leg.size = leg.long / (leg.n * M.LENGTH)
      end
      local solid = {}
      for _, tile in ipairs(file.solid) do solid[tile] = true end
      file.solid = solid
      return file
    end)
    if not ok then V.warnOnce("maglev.data", it) end
    line = ok and it or false
  end
  return line or nil
end

-- Is a tile of the new land under it closed, by a pillar or for want of headroom?
function M.closed(tile) local D = data() return D and D.solid[tile] or false end

local function spot(leg, s)
  local w, at = leg.way, leg.at
  local i = 1
  while i < #at - 1 and at[i + 1] < s do i = i + 1 end
  local t = (s - at[i]) / (at[i + 1] - at[i])
  return w[i * 2 - 1] + (w[i * 2 + 1] - w[i * 2 - 1]) * t, w[i * 2] + (w[i * 2 + 2] - w[i * 2]) * t
end
local function height(leg, s)
  local h = leg.height
  local i = 1
  while i < #h - 3 and h[i + 2] < s do i = i + 2 end
  return h[i + 1] + (h[i + 3] - h[i + 1]) * (s - h[i]) / (h[i + 2] - h[i])
end
-- where a place beside the line is: s along it, o across it
local function place(leg, s, o)
  local x, z = spot(leg, s)
  local ax, az = spot(leg, max(0, s - 6))
  local bx, bz = spot(leg, min(leg.long, s + 6))
  local dx, dz = bx - ax, bz - az
  local d = sqrt(dx * dx + dz * dz)
  return x - dz / d * o, z + dx / d * o
end

-- a triangle cut into strips no longer than `step`, so that it can follow a bend
local function strips(tri, step, put)
  local lo, hi = min(tri[1][1], tri[2][1], tri[3][1]), max(tri[1][1], tri[2][1], tri[3][1])
  if hi - lo <= step + 0.1 then return put(tri) end
  local function side(poly, at, above)
    local out, n = {}, #poly
    for i = 1, n do
      local a, b = poly[i], poly[i % n + 1]
      local da, db = a[1] - at, b[1] - at
      if not above then da, db = -da, -db end
      if da >= -1e-6 then out[#out + 1] = a end
      if da > 1e-6 and db < -1e-6 or da < -1e-6 and db > 1e-6 then
        local t, v = da / (da - db), {}
        for k = 1, #a do v[k] = a[k] + (b[k] - a[k]) * t end
        out[#out + 1] = v
      end
    end
    return out
  end
  for at = floor(lo / step) * step, hi, step do
    local poly = side(side(tri, at, true), at + step, false)
    for m = 2, #poly - 1 do put({ poly[1], poly[m], poly[m + 1] }) end
  end
end

-- What one length and one pillar are made of. source: { { name, vertices, of }, ... }
function M.pattern(source)
  local track, pillar = {}, {}
  for _, p in ipairs(source) do
    if M.PARTS[p.name] then
      local a, b = { of = p.of }, { of = p.of }
      for i = 1, #p.vertices - 2, 3 do
        local t = { p.vertices[i], p.vertices[i + 1], p.vertices[i + 2] }
        local x = (t[1][1] + t[2][1] + t[3][1]) / 3
        local low = min(t[1][2], t[2][2], t[3][2])
        if p.name == "ko_foot" then
          if abs(x - M.PILLAR[1]) < 16 and low > 14 then
            for _, v in ipairs(t) do
              local q = {}
              for k = 1, #v do q[k] = v[k] end
              q[1], q[3] = v[1] - M.PILLAR[1], v[3] - M.PILLAR[2]
              b[#b + 1] = q
            end
          end
        elseif x > M.X and x < M.X + M.LENGTH and low > 130 then
          for _, v in ipairs(t) do
            local q = {}
            for k = 1, #v do q[k] = v[k] end
            q[1], q[2], q[3] = v[1] - M.X, v[2] - M.Y, v[3] - M.Z
            a[#a + 1] = q
          end
        end
      end
      if #a > 0 then track[#track + 1] = a end
      if #b > 0 then pillar[#pillar + 1] = b end
    end
  end
  return { track = track, pillar = pillar }
end

-- Is there any of it in a square of the grid?
local has
function M.at(cx, cz)
  local D = data()
  if not D then return false end
  if not has then
    has = {}
    for _, leg in ipairs(D.legs) do
      for s = 0, leg.long, 16 do
        for o = -40, 40, 40 do
          local x, z = place(leg, s, o)
          has[floor(x / 512) + floor(z / 512) * 1000] = true
        end
      end
    end
  end
  return has[cx + cz * 1000] or false
end

-- All of it that belongs to a square: put(of, corner, corner, corner), from the square's middle.
-- over: also what reaches in from the squares beside it
function M.lay(pattern, cx, cz, base, over, put)
  local D = data()
  if not D then return end
  local x0, z0 = cx * 512 + 256, cz * 512 + 256
  local reach = 256 + (over and 40 or 0)
  local function mine(x, z) return x - x0 >= -reach and x - x0 < reach and z - z0 >= -reach and z - z0 < reach end
  for _, leg in ipairs(over and D.all or D.legs) do
    for n = 0, leg.n - 1 do
      local mx, mz = spot(leg, (n + 0.5) * M.LENGTH * leg.size)
      if abs(mx - x0) < 400 and abs(mz - z0) < 400 then
        local ax, az = spot(leg, n * M.LENGTH * leg.size)
        local bx, bz = spot(leg, min(leg.long, (n + 1) * M.LENGTH * leg.size))
        local straight = abs(ax - bx) < 0.01 or abs(az - bz) < 0.01
        for _, part in ipairs(pattern.track) do
          for i = 1, #part, 3 do
            strips({ part[i], part[i + 1], part[i + 2] }, straight and 1000 or 16, function(t)
              local out, mid, mid2 = {}, 0, 0
              for k = 1, 3 do
                local v, q = t[k], {}
                for c = 1, #v do q[c] = v[c] end
                local s = (n * M.LENGTH + v[1]) * leg.size
                local x, z = place(leg, s, v[3])
                q[1], q[2], q[3] = x - x0, height(leg, s) + v[2] - base, z - z0
                out[k], mid, mid2 = q, mid + x / 3, mid2 + z / 3
              end
              if mine(mid, mid2) then put(part.of, out[1], out[2], out[3]) end
            end)
          end
        end
      end
    end
  end
  for _, p in ipairs(D.pillars) do
    if mine(p[1], p[2]) then
      local foot, top = p[4] - 2, p[5] - 9
      for _, part in ipairs(pattern.pillar) do
        local t = {}
        for i, v in ipairs(part) do
          local q = {}
          for c = 1, #v do q[c] = v[c] end
          local y = v[2]
          if top - foot < 66 then y = foot + (y - 14.5) / 125.5 * (top - foot)
          elseif y <= 45 then y = foot + y - 14.5
          else y = top + y - 140 end
          local o = p[6] + (v[3] + 32) / 64 * (p[7] - p[6])
          if p[3] == 1 then q[1], q[3] = p[1] - x0 + o, p[2] - z0 - v[1]
          else q[1], q[3] = p[1] - x0 + v[1], p[2] - z0 + o end
          q[2] = y - base
          t[#t + 1] = q
          if i % 3 == 0 then put(part.of, t[1], t[2], t[3]) t = {} end
        end
      end
    end
  end
end

return M
