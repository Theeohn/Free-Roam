-- The ground ride's seat (lib/flight F.rideSeat, 1.3.2) on real art: reads
-- the silhouettes tools/seat_audit.py exports (run-length rows of the 128 px
-- probe canvas, several frames per heading) and prints one seat each.
--   S <style> <key> <facing> <lift> <seatH> <dx> <topC> <behind>
-- Beat art (style "hgss:*": stand, walkA, walkB) is seated as the ride does
-- it: on its standing frame, the rider following the body's own shift on
-- the walk frames (F.frameShift), and the ride's bob where the body holds
-- still; one line per frame:
--   B <style> <key> <facing> <beat> <lift> <bob>
-- Art that animates itself (PMD) is seated over every frame of its walk,
-- the rider following the body's move on each (F.seatOverColumns):
--   C <style> <key> <facing> <frame> <lift> <dx>
--   luajit tests/seat_audit.lua <mod dir> <probes.txt> [generation]
local dir, file, gen = assert(arg[1]), assert(arg[2]), tonumber(arg[3]) or 3
package.path = "./?.lua;./?/init.lua;" .. dir .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local opts = { flight = true }
local V = H.newV(dir, H.newMod("Free-Roam", opts, {}), opts, gen)
local F = V.require("flight")

-- an ImageData stand-in over a silhouette (what F.frameShift reads)
local function data(rows)
  return {
    getDimensions = function() return 128, 128 end,
    getPixel = function(_, x, y) local r = rows[y] return 0, 0, 0, (r and r[x]) and 1 or 0 end,
  }
end

-- the rider (R lines: a player sheet's standing frame per heading), its
-- shape measured as the ride measures it (F.riderMetrics)
local riders, riderRows, riderInfo = {}, nil, nil
local function closeRider()
  if riderInfo and riderRows then
    local y0, y1
    for y in pairs(riderRows) do
      if not y0 or y < y0 then y0 = y end
      if not y1 or y > y1 then y1 = y end
    end
    local m = F.riderMetrics(riderRows, y0, y1, riderInfo.fh, riderInfo.w / 2)
    if m then
      riders[riderInfo.facing] = m
      print(string.format("M %s %d %d %d %d", riderInfo.facing, m.h, m.x0, m.x1, m.pad))
    end
  end
  riderRows, riderInfo = nil, nil
end

local cur, frames, rows, y0, y1 = nil, nil, nil, nil, nil
local function closeFrame()
  if rows then frames[#frames + 1] = { rows, y0, y1 } end
  rows, y0, y1 = nil, nil, nil
end
local function closeProbe()
  closeFrame()
  if not cur then return end
  local style, key, facing, g = cur[1], cur[2], cur[3], cur[4]
  V.generation = g
  -- (a rider given: that look, on every game -- Emerald Lens offers its
  -- NDS-sized looks on Red to Crystal too; else each game's usual player)
  local riderH = riders[facing] or F.riderSpec(F.RIDER_H[g] or 16)
  local beatArt = style:match("^hgss") ~= nil
  local s
  local shifts, moves = {}, false
  if beatArt then
    for b = 2, #frames do
      local d = F.frameShift(data(frames[1][1]), data(frames[b][1])) or 0
      shifts[b - 1] = d
      if d ~= 0 then moves = true end
    end
    s = F.seatOverBeats(frames, shifts, facing, 112, 64, riderH)
  else
    s = F.seatOverColumns(frames, facing, 112, 64, riderH)
  end
  if s then
    print(string.format("S %s %s %s %d %.2f %d %.2f %s", style, key, facing, s.lift, s.seatH, s.dx, s.topC,
      tostring(s.behind == true)))
    if s.cols then
      for c = 0, #frames - 1 do
        local m = s.cols[c] or { dx = 0, dy = 0 }
        print(string.format("C %s %s %s %d %d %d", style, key, facing, c, s.lift - m.dy, s.dx + m.dx))
      end
    end
    if beatArt then
      for b = 0, #frames - 1 do
        local bob = (b ~= 0 and not moves) and F.BOB or 0
        local lift = math.max(0, bob + s.lift - (shifts[b] or 0))
        print(string.format("B %s %s %s %d %d %d", style, key, facing, b, lift, bob))
      end
    end
  end
  cur = nil
end
for line in io.lines(file) do
  local a, b, c, _, g = line:match("^P (%S+) (%S+) (%S+) (%d+) (%d+)")
  local rf, rw, rh = line:match("^R (%S+) (%d+) (%d+)")
  if rf then
    closeRider()
    riderInfo, riderRows = { facing = rf, w = tonumber(rw), fh = tonumber(rh) }, {}
  elseif a then
    closeRider()
    closeProbe()
    cur, frames = { a, b, c, tonumber(g) }, {}
  elseif line == "F" then
    closeFrame()
    rows = {}
  else
    local y, rest = line:match("^(%d+) (.*)$")
    y = tonumber(y)
    if y and riderRows then
      local r = {}
      for x0, x1 in rest:gmatch("(%d+)%-(%d+)") do
        for x = tonumber(x0), tonumber(x1) do r[x] = true end
      end
      riderRows[y] = r
    elseif y then
      local r = {}
      for x0, x1 in rest:gmatch("(%d+)%-(%d+)") do
        for x = tonumber(x0), tonumber(x1) do r[x] = true end
      end
      rows[y] = r
      y0 = y0 or y
      y1 = y
    end
  end
end
closeRider()
closeProbe()
