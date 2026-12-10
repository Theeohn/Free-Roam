-- The ground ride's seat (lib/flight, 1.3.2): F.rideSeat on made-up
-- silhouettes, F.seatOverFrames, F.mergeSeats, F.scaleSeat, F.bodyRows, and
-- the retry while the art is still loading. Needs no engine.
--   luajit tests/seat.lua <mod dir>
local dir = assert(arg[1])
package.path = "./?.lua;./?/init.lua;" .. dir .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local check = H.check
local opts = { flight = true }
local V = H.newV(dir, H.newMod("Free-Roam", opts, {}), opts, 3)
local F = V.require("flight")
local SINK = V.require("mount").SINK

-- a silhouette: rows[y] = { [x] = true } for each opaque px of the boxes
local function shape(boxes)
  local rows, y0, y1 = {}, nil, nil
  for _, b in ipairs(boxes) do
    for y = b[2], b[4] do
      rows[y] = rows[y] or {}
      for x = b[1], b[3] do rows[y][x] = true end
      y0 = (y0 and math.min(y0, y)) or y
      y1 = (y1 and math.max(y1, y)) or y
    end
  end
  return rows, y0, y1
end
local FEET, CX = 100, 50
-- the rider's lower edge (the first row of it that shows) and its columns
local function edge(seat) return FEET - seat.lift - SINK end
local function cols(seat)
  local r0 = math.floor(CX + seat.dx - F.RIDER_W / 2)
  return r0, r0 + F.RIDER_W - 1
end
local function covered(rows, seat)
  local y = edge(seat)
  local r0, r1 = cols(seat)
  local n = 0
  for x = r0, r1 do if rows[y] and rows[y][x] then n = n + 1 end end
  return n
end

-- a Haunter: a round floating head, hovering 6 px off the ground, a speck
-- (a sparkle) under it
do
  local rows, y0, y1 = shape({ { 40, 70, 60, 93 }, { 44, 66, 56, 69 }, { 30, 97, 31, 98 } })
  for _, facing in ipairs({ "left", "right", "up" }) do
    local s = F.rideSeat(rows, y0, y1, facing, FEET, CX)
    check(s and not s.behind, "a floater, " .. facing .. ": seated on it, drawn over it")
    check(covered(rows, s) >= F.RIDER_W * 0.5, "...its lower edge inside the body: touching", covered(rows, s))
    check(edge(s) > 70 + F.RIDE_SINK_MIN - 1, "...sunk into it, not perched on its top", edge(s))
    check(math.abs(s.dx) <= 3, "...over the middle of a round one, not off its back edge", s.dx)
  end
  local l = F.rideSeat(rows, y0, y1, "left", FEET, CX)
  local r = F.rideSeat(rows, y0, y1, "right", FEET, CX)
  check(l.lift == r.lift and l.dx == -r.dx, "the same seat both ways on a symmetric body", l.dx .. " / " .. r.dx)
  local d = F.rideSeat(rows, y0, y1, "down", FEET, CX)
  check(d.behind and covered(rows, d) == F.RIDER_W, "coming toward you: behind it, its edge hidden all across")
  check(FEET - d.lift - F.RIDER_H[3] <= 66 - F.RIDER_PEEK_MIN, "...its head over the Pokemon's", d.lift)
end

-- an upright one facing left: a head up front (x 40-49, rows 70-79), its body
-- below and behind (x 40-61, rows 80-99)
do
  local rows, y0, y1 = shape({ { 40, 70, 49, 79 }, { 40, 80, 61, 99 } })
  local s = F.rideSeat(rows, y0, y1, "left", FEET, CX)
  check(s.dx > 0 and s.dx <= F.RIDE_SHIFT_PX, "an upright one side on: shifted toward its tail, a little", s.dx)
  check(edge(s) > 80 and covered(rows, s) >= 5, "...on its back, sunk in", edge(s))
  local r = F.rideSeat(rows, y0, y1, "right", FEET, CX)
  check(r.dx <= 0, "facing right, the shift goes the other way", r.dx)
end

-- a long four-legged one facing left: never off its rear edge, at most
-- RIDE_SHIFT_PX back
do
  local rows, y0, y1 = shape({ { 20, 72, 29, 81 }, { 20, 82, 79, 91 }, { 22, 92, 25, 99 }, { 74, 92, 77, 99 } })
  local s = F.rideSeat(rows, y0, y1, "left", FEET, CX)
  check(s.dx > 0 and s.dx <= F.RIDE_SHIFT_PX, "a long one: back from its head, within RIDE_SHIFT_PX", s.dx)
  check(edge(s) >= 82 and edge(s) <= 91, "...its lower edge in its body, on its back line", edge(s))
  -- a short round one: a big shift would hang the rider off its back
  rows, y0, y1 = shape({ { 44, 80, 57, 99 } })
  s = F.rideSeat(rows, y0, y1, "left", FEET, CX)
  local r0, r1 = cols(s)
  local on = 0
  for x = r0, r1 do if x >= 44 and x <= 57 then on = on + 1 end end
  check(on >= F.RIDER_W * F.RIDE_COVER, "a short one: most of the rider over its body", on)
end

-- coming toward you, an outline with a dip (two ears, a low head between):
-- the edge goes under the dip too, or the rider sits on it in front
do
  local rows, y0, y1 = shape({ { 40, 60, 44, 99 }, { 56, 60, 60, 99 }, { 45, 80, 55, 99 } })
  local d = F.rideSeat(rows, y0, y1, "down", FEET, CX)
  check((d.behind and covered(rows, d) == F.RIDER_W) or (not d.behind and covered(rows, d) >= 5),
    "a dip in its outline: no rider edge in the air", tostring(d.behind) .. " " .. covered(rows, d))
  -- narrower than the rider: never behind it (its legs would show beside it)
  rows, y0, y1 = shape({ { 47, 60, 53, 99 } })
  d = F.rideSeat(rows, y0, y1, "down", FEET, CX)
  check(not d.behind, "narrower than the rider: seated on it, not hidden behind it")
end

check(F.rideSeat({}, nil, nil, "left", FEET, CX) == nil, "nothing drawn: nothing measured")

-- specks apart from the body don't count
do
  local rows, y0, y1 = shape({ { 40, 70, 60, 90 }, { 10, 95, 11, 96 } })
  local b, b0, b1 = F.bodyRows(rows, y0, y1)
  check(b1 == 90 and b[95] == nil and b0 == 70, "a speck apart from the body is left out", b1)
  local one, o0, o1 = F.bodyRows(shape({ { 40, 70, 60, 90 } }))
  check(o0 == 70 and o1 == 90 and one[80][50], "one piece: kept whole")
end

-- several frames: seated on what every frame has (a bobbing walk)
do
  local a = { shape({ { 40, 70, 60, 92 } }) }
  local b = { shape({ { 40, 73, 60, 95 } }) }
  local s = F.seatOverFrames({ a, b }, "left", FEET, CX)
  check(s and edge(s) >= 73 and edge(s) <= 92, "a bob: seated on the body both frames have", edge(s))
  local m = F.mergeSeats({ { lift = 10, seatH = 15, dx = 2, topC = 30, behind = true },
    { lift = 6, seatH = 11, dx = 2, topC = 30, behind = true },
    { lift = 8, seatH = 13, dx = 2, topC = 30, behind = true } })
  check(m.behind and m.lift == 6, "behind on every frame: the lowest, hidden on all of them", m.lift)
  m = F.mergeSeats({ { lift = 10, dx = 0, topC = 30, behind = true }, { lift = 12, dx = 0, topC = 30, behind = false },
    { lift = 14, dx = 0, topC = 30, behind = true } })
  check(not m.behind and m.lift == 12, "not behind on every frame: seated on it", m.lift)
end

-- gen3-hd-sprites' species size: the seat grown with the art
do
  local s = F.scaleSeat({ lift = 10, seatH = 15, dx = -4, topC = 30, behind = false }, 1.32)
  check(s.lift == 13 and s.dx == -5 and s.seatH == 20 and s.k == 1.32, "grown 1.32x about the feet", s.lift)
  check(F.scaleSeat({ lift = 10 }, 1).lift == 10, "1x: as measured")
  check(F.artScale({ hdScale = function() return 1.3249 end }) == 1.32, "the art's size, to two decimals")
  check(F.artScale({}) == 1 and F.artScale({ hdScale = function() error("x") end }) == 1, "no size: 1")
end

-- unmeasured art: every heading sits on it (none behind)
do
  for _, f in ipairs({ "down", "up", "left", "right" }) do
    local s = F.rideSeatOf(32, f)
    check(s.lift >= 0 and not s.behind, "unmeasured art, " .. f .. ": seated on it by its height")
  end
end

-- the seat measured again while the art isn't drawn yet, then kept
do
  local tries = 0
  local realMeasure = F.measureRideSeat
  F.measureRideSeat = function()
    tries = tries + 1
    if tries < 3 then return nil end
    return { lift = 9, seatH = 14, dx = 1, topC = 28, behind = false }
  end
  local geo = { k = 1, rideTries = 0, rideAt = -1000 }
  for _ = 1, 3 * F.RIDE_RETRY + 2 do
    F.surfFrame()                -- (the frame counter, every frame)
    F.remeasureSeat(geo, {}, "left", 0)
  end
  check(geo.ride and geo.ride.lift == 9 and tries == 3,
    "an empty measurement is tried again every RIDE_RETRY frames, and a seat found kept", tries)
  local before = tries
  for _ = 1, 3 * F.RIDE_RETRY do F.surfFrame(); F.remeasureSeat(geo, {}, "left", 0) end
  check(tries == before, "...and not measured again once found")
  F.measureRideSeat = realMeasure
end

-- (1.3.2) beat art: the rider stays on the body every walk frame shares,
-- each walk frame lined up by the body's own shift on it
do
  local stand = { shape({ { 40, 70, 60, 92 } }) }
  local walk = { shape({ { 40, 72, 60, 94 } }) }        -- the body 2 px lower
  local s = F.seatOverBeats({ stand, walk }, { 2 }, "left", FEET, CX)
  check(s and edge(s) >= 72 and edge(s) <= 92, "beat art: seated on the body, the walk frame lined up", edge(s))
  -- a walk frame whose legs swing under where a seat on the stand alone would go
  local legs = { shape({ { 40, 70, 60, 80 }, { 40, 81, 44, 99 }, { 56, 81, 60, 99 } }) }
  local legs2 = { shape({ { 40, 70, 60, 80 }, { 46, 81, 50, 99 }, { 50, 81, 54, 99 } }) }
  s = F.seatOverBeats({ legs, legs2 }, { 0 }, "left", FEET, CX)
  check(s and edge(s) <= 80, "...never seated on legs that move from frame to frame", edge(s))
end

-- (1.3.2) art that animates itself: the body's move per frame, followed
do
  local a = shape({ { 40, 70, 60, 90 } })
  local b = shape({ { 43, 66, 63, 86 } })                -- 3 px right, 4 px up
  local dx, dy = F.bodyShift2D(a, b)
  check(dx == 3 and dy == -4, "the body's move from frame to frame, both ways", dx .. "," .. dy)
  dx, dy = F.bodyShift2D(a, a)
  check(dx == 0 and dy == 0, "...none when it holds still")
  -- a bounding walk (Furret's): the seat rides the bound
  local f1 = { shape({ { 30, 90, 70, 96 } }) }
  local f2 = { shape({ { 30, 84, 70, 90 } }) }           -- 6 px up
  local s = F.seatOverColumns({ f1, f2 }, "left", FEET, CX)
  check(s and s.cols and s.cols[1].dy == -6 and s.cols[0].dy == 0, "a bounding walk: the bound kept per frame")
  local lift2 = s.lift - s.cols[1].dy
  local y2 = FEET - lift2 - SINK
  check(y2 >= 84 and y2 <= 90 and edge(s) >= 90 and edge(s) <= 96,
    "...the rider on its body on both frames", edge(s) .. " / " .. y2)
  -- behind it only where its edge is hidden on every frame
  local d1 = { shape({ { 40, 60, 60, 99 } }) }
  local d2 = { shape({ { 40, 60, 60, 99 } }) }
  local d = F.seatOverColumns({ d1, d2 }, "down", FEET, CX)
  check(d.behind and F.seatScore({ d1, d2 }, d, FEET, CX) == F.RIDER_W, "coming toward you: hidden on every frame")
end

-- (1.3.2) too little body in common: the seat that fits every frame best
do
  local a = { shape({ { 40, 60, 60, 70 } }) }
  local b = { shape({ { 40, 85, 60, 95 } }) }
  local s = F.bestSeat({ a, b }, "left", FEET, CX)
  check(s and not s.behind, "nothing in common: a seat on one of them, not a guess between")
end

-- (1.3.2) the rider as drawn (a player-sprite mod's look, or the game's):
-- its height, its hips where the seat cuts it, the rows under its feet
do
  -- a 32-wide look: head and hair rows 4-14, a ponytail swinging out at
  -- rows 20-22, hips 12-19 down to row 29, feet on row 31 (two empty rows)
  local rows = shape({ { 8, 4, 23, 14 }, { 11, 15, 20, 19 }, { 24, 20, 28, 22 }, { 12, 20, 19, 29 } })
  local m = F.riderMetrics(rows, 4, 29, 32, 16)
  check(m and m.h == 26 and m.pad == 2, "its own height and the rows under its feet", m and (m.h .. "/" .. m.pad))
  check(m.x0 == -4 and m.x1 == 3, "its lower edge: the hips through its middle, not a ponytail at its side",
    m.x0 .. ".." .. m.x1)
  -- a wide look seated on a narrow body: what the seat needs is its hips
  local spec = F.riderSpec(m)
  check(spec == m, "a measured rider is used as it is")
  local d = F.riderSpec(nil)
  check(d.h == F.RIDER_H[3] and d.x1 - d.x0 + 1 == 10, "no measurement: the usual player")
  local g = F.riderSpec(16)
  check(g.h == 16, "a number: a height")
  -- the seat follows the rider's own size: a taller one sits as low, its
  -- head higher over the Pokemon
  local body, b0, b1 = shape({ { 40, 60, 60, 99 } })
  local short = F.rideSeat(body, b0, b1, "down", FEET, CX, { h = 19, x0 = -5, x1 = 4, pad = 0 })
  local tall = F.rideSeat(body, b0, b1, "down", FEET, CX, { h = 30, x0 = -5, x1 = 4, pad = 0 })
  check(short.behind and tall.behind and FEET - short.lift - 19 <= 60 - F.RIDER_PEEK_MIN
    and FEET - tall.lift - 30 <= 60 - F.RIDER_PEEK_MIN, "seated behind: the head shows whatever its height")
  -- wider hips need more body under them
  local narrow, n0, n1 = shape({ { 45, 70, 55, 99 } })
  local wide = F.rideSeat(narrow, n0, n1, "down", FEET, CX, { h = 24, x0 = -9, x1 = 7, pad = 0 })
  check(not wide.behind, "hips wider than its body coming toward you: on it, not hidden behind it")
end

-- (1.3.2) the rider's shape, read through the arm, kept per look
do
  local saved = V.flightArm
  local reads, key = 0, "lookA"
  V.flightArm = {
    riderKey = function() return key end,
    riderFrame = function()
      reads = reads + 1
      local rows, y0, y1 = shape({ { 4, 8, 11, 31 } })
      return { rows = rows, y0 = y0, y1 = y1, feet = 32, cx = 8 }
    end,
  }
  F._riderForget()
  local r1 = F.riderShape("down")
  local r2 = F.riderShape("down")
  check(r1 and r1.h == 24 and r2 == r1 and reads == 1, "read once per look and heading", reads)
  key = "lookB"
  for _ = 1, F.RIDER_RECHECK + 1 do F.surfFrame() end
  local r3 = F.riderShape("down")
  check(r3 and r3 ~= r1 and reads == 2, "a new look (another mod's, or its option changed): read again", reads)
  V.flightArm = {}
  F._riderForget()
  check(F.riderShape("down") == nil, "an arm that can't say: the usual player")
  V.flightArm = saved
  F._riderForget()
end

-- (1.3.2) the rider as really drawn: the ride watches the player's draw,
-- keeps the biggest image drawn, reads its pixels and maps them back onto
-- the ride's tile -- whoever supplied the art (the game, Emerald Lens's Game
-- Boy or NDS-sized looks, another mod). A stand-in love.graphics that
-- really moves pixels: a translate and scale stack, images with pixels,
-- canvases a draw copies into.
do
  local savedLove = love
  local function newImage(w, h, px)
    return { _w = w, _h = h, _px = px,
      typeOf = function(_, t) return t == "Texture" end,
      getDimensions = function(self) return self._w, self._h end }
  end
  local stack, cur, target = {}, { tx = 0, ty = 0, s = 1 }, nil
  local G = {}
  G.transformPoint = function(x, y) return x * cur.s + cur.tx, y * cur.s + cur.ty end
  G.push = function() stack[#stack + 1] = { tx = cur.tx, ty = cur.ty, s = cur.s, target = target } end
  G.pop = function() local t = table.remove(stack); cur = { tx = t.tx, ty = t.ty, s = t.s }; target = t.target end
  G.origin = function() cur = { tx = 0, ty = 0, s = 1 } end
  G.translate = function(x, y) cur.tx, cur.ty = cur.tx + x * cur.s, cur.ty + y * cur.s end
  G.scale = function(k) cur.s = cur.s * k end
  G.setCanvas = function(c) target = c end
  G.setScissor, G.setShader, G.setBlendMode, G.setColor = function() end, function() end, function() end, function() end
  G.clear = function() if target then target._px = {} end end
  G.newQuad = function(x, y, w, h)
    return { typeOf = function(_, t) return t == "Quad" end, getViewport = function() return x, y, w, h end }
  end
  G.newCanvas = function(w, h)
    local c = { _w = w, _h = h, _px = {} }
    c.getWidth = function(self) return self._w end
    c.getHeight = function(self) return self._h end
    c.newImageData = function(self)
      local px = self._px
      return { getDimensions = function() return w, h end,
        getPixel = function(_, x, y) return 0, 0, 0, (px[y] and px[y][x]) and 1 or 0 end }
    end
    return c
  end
  local drawn = {}
  G.draw = function(img, quad, x, y)
    local qx, qy, qw, qh = quad:getViewport()
    if target then
      for v = 0, qh - 1 do
        for u = 0, qw - 1 do
          if img._px[qy + v] and img._px[qy + v][qx + u] then
            local Y = math.floor(y + v)
            target._px[Y] = target._px[Y] or {}
            target._px[Y][math.floor(x + u)] = true
          end
        end
      end
    else
      drawn[#drawn + 1] = img
    end
  end
  love = { graphics = G }

  -- an NDS-sized look: a 32x32 frame, its art 12 wide (x 10-21) and 22 tall
  -- (rows 6-27), four empty rows under its feet; and a little 8x8 shadow
  -- drawn first
  local px = {}
  for y = 6, 27 do px[y] = {} for x = 10, 21 do px[y][x] = true end end
  local look = newImage(32, 32, px)
  local spx = {}
  for y = 0, 7 do spx[y] = {} for x = 0, 7 do spx[y][x] = true end end
  local shadow = newImage(8, 8, spx)
  local fq, sq = G.newQuad(0, 0, 32, 32), G.newQuad(0, 0, 8, 8)
  -- the screen: the field drawn at 2x, the ride tile at (40, 60) in it
  G.origin(); G.translate(10, 20); G.scale(2)
  local tileX, tileY = 40, 60                  -- its top-left; bottom centre (48, 76)
  local function rider(dx, dy)
    -- as the game draws the player: centred, feet on the frame's bottom,
    -- the whole frame 4 px over the tile (a Game Boy player's way)
    G.draw(shadow, sq, tileX + 4 + dx, tileY + 12 + dy)
    G.draw(look, fq, tileX + 8 - 16 + dx, tileY + 16 - 32 - 4 + dy)
  end
  F._riderForget()
  local watched = F.watchRider(rider, "down", tileX + 8, tileY + 16)
  check(watched ~= rider, "a heading not seen yet: the rider's draw is watched")
  watched(3, -9)                               -- (the ride's own shift, taken back off)
  check(G.draw ~= nil and #drawn == 2, "...and drawn as always")
  local r = F.riderShape("down")
  if os.getenv("SEAT_DEBUG") then
    local c = F._captured()
    print("DEBUG", c.key, tostring(c.shapes.down), r and r.h)
  end
  check(r and r.h == 22 and r.pad == 8, "the art as drawn: its own height, and the space under its feet",
    r and (r.h .. " / " .. r.pad))
  check(r and r.x0 == -6 and r.x1 == 5, "...its hips, from the tile's centre", r and (r.x0 .. ".." .. r.x1))
  check(F.watchRider(rider, "down", tileX + 8, tileY + 16) == rider, "seen: not watched again for a while")
  love = savedLove
  F._riderForget()
end

H.report("seat")
