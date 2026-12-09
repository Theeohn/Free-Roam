-- BIG FOLLOWERS (1.1.5): the spacing Vivid Worlds (Wilds of Hoenn) and Vivid
-- Worlds OG put behind a large Pokemon, by its facing (none down, its height
-- up, its head's reach sideways; Wailord-sized with HD sprites' size), eased
-- exactly as lib/follower_adapter.lua eases it (a full swing in one step,
-- STEP_TICKS 16, capped at PMD_FOLLOWER_TURN_SPEED for the PMD style), on
-- the engine's real game3 Follower behind a free-walking player. Measures
-- the art as drawn: how far it reverses along its own way (push and pull)
-- while walking, and after the player stops, whether it settles without
-- going back and forth. Every engine's follower takes the same lib/follow
-- path (Gen 1 / 2 through Vivid Worlds OG's sprite proxy).
--   luajit bigmon.lua <mod dir> [hgss|pmd] [big|mid|small] [walk|run|pacewalk|pacerun]
-- The free follower (0.6.0) on Gen 3: the engine's real game3 Follower (the
-- one Wilds of Hoenn rides) behind a player moving freely at any angle, its
-- update wrapped the way Wilds of Hoenn wraps it (a tick after ours that
-- eases a pushX / pushY spacing by facing, as lib/follower_adapter.lua does)
-- and its actor drawn the way field_view draws it. Reports wobble, gap,
-- facing turns, malformed frames, whether the mod's tick ever saw our
-- rotated spacing (it must not), and a map seam and a warp.
--   luajit freefollow3.lua <mod dir> [walk|run|pacewalk|pacerun]
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, style, size = assert(arg[1]), arg[2] or "hgss", arg[3] or "big"
local mode = arg[4] or "walk"
local speeds = { walk = 1, run = 2, pacewalk = 16 / 27, pacerun = 4 / 3 }
local natives = { walk = 1, run = 2, pacewalk = 1, pacerun = 2 }
local speed = speeds[mode]

local opts = { enabled = true, follower = "free" }
local warns = 0
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function(l, e) warns = warns + 1; print("WARN", l, e) end,
  warn = function(l, e) warns = warns + 1; print("WARN", l, e) end }
V.try = function(l, fn, ...)
  local ok, a, b, c = pcall(fn, ...)
  if not ok then warns = warns + 1; print("WARN", l, a); return nil end
  return a, b, c
end
local modules = {}
V.require = function(name)
  if modules[name] then return modules[name] end
  local m = assert(loadstring(assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a"), name))(V)
  modules[name] = m
  return m
end
V.core = V.require("core")
V.subpixel = { x = 0, y = 0 }

local P = { cellX = 40, cellY = 40, px = 640, py = 640, moving = false, stepFrames = 16, facing = "right", elevation = 3 }
local session = { map = 1 }
package.loaded["src.core.game3.player"] = P
package.loaded["src.core.game3.field"] = { running = true, getSession = function() return session end }
package.loaded["src.core.game3.map"] = { current = session }
local Follower = require("src.world.game3.Follower")
Follower.setShouldSpawn(function() return true end)
local Follow = V.require("follow")
local rec = Follow.installGen3(Follower, Follower.update)


local SIZES = { big = { down = 0, up = 40, left = 30, right = 30 },      -- px, a very large mon
  mid = { down = 0, up = 14, left = 9, right = 9 }, small = { down = 0, up = 0, left = 0, right = 0 } }
local PUSH = SIZES[size] or SIZES.big
local STEP_TICKS = 16
local renderer = { largePushback = 0, pushX = nil, pushY = nil, frameWidth = 96, isPmd = style == "pmd" or nil }
local drawn = {}
function renderer:draw(x, y)
  drawn.x = x + math.floor((self.pushX or 0) + 0.5)
  drawn.y = y + math.floor((self.pushY or 0) + 0.5)
end
if style == "pmd" then renderer.advance = function() end end
local function approach(cur, target, step)
  if cur == nil then return target end
  local d = target - cur
  if d > step then return cur + step elseif d < -step then return cur - step end
  return target
end
local innerUpdate = Follower.update
Follower.update = function(game)
  innerUpdate(game)
  local npc = Follower.current()
  if not npc then return end
  npc.sprite = renderer
  local push = PUSH[npc.facing] or 0
  local tx = npc.facing == "left" and push or npc.facing == "right" and -push or 0
  local ty = npc.facing == "up" and push or npc.facing == "down" and -push or 0
  local travel = math.max(push, math.abs(renderer.pushX or 0), math.abs(renderer.pushY or 0))
  local step = (travel * 2) / STEP_TICKS
  if style == "pmd" then step = math.min(math.max(step, 0.25), 1) end
  if travel == 0 and style ~= "pmd" then
    renderer.pushX, renderer.pushY = nil, nil
  else
    renderer.pushX = approach(renderer.pushX, tx, step)
    renderer.pushY = approach(renderer.pushY, ty, step)
  end
  renderer.largePushback = push
end

local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", function() return 1, 0 end },
  { "down", function() return 0, 1 end },
  { "45 deg", function() return dirAt(45) end },
  { "30 deg", function() return dirAt(30) end },
  { "60 deg", function() return dirAt(60) end },
  { "135 deg", function() return dirAt(135) end },
  { "circle", function(f) return dirAt(f * 0.8) end },
  { "slow curve", function(f) return dirAt(f * 0.25) end },
  { "zigzag 90", function(f) if math.floor(f / 40) % 2 == 0 then return 1, 0 end return 0, 1 end },
  { "stop and go", function(f) if math.floor(f / 90) % 2 == 0 then return dirAt(20) end return nil end },
  { "stop diag", function(f) if math.floor(f / 90) % 2 == 0 then return dirAt(45) end return nil end },
  { "stop down", function(f) if math.floor(f / 90) % 2 == 0 then return dirAt(80) end return nil end },
}
local x, z
V.playerCenter = function() return x, z end
local function place()
  P.px, P.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
  P.cellX, P.cellY = math.floor(x / 16), math.floor(z / 16)
end
local totRev, totBack, totSettle = 0, 0, 0
local totJerk = 0
local fails = 0
for _, path in ipairs(paths) do
  Follower.reset()
  renderer.pushX, renderer.pushY = nil, nil
  x, z = 40 * 16 + 8, 40 * 16 + 8
  place()
  local lastX, lastY, lastVX, lastVY
  local rev, back, settleRev = 0, 0, 0
  local stoppedFor = 0
  local steps, big2 = {}, 0
  for f = 1, 1200 do
    local hx, hy = 1, 0
    if f > 60 then hx, hy = path[2](f - 60) end
    if hx then
      local l = math.sqrt(hx * hx + hy * hy)
      x, z = x + hx / l * speed, z + hy / l * speed
      V.followPace, V.followNative = speed, natives[mode]
      stoppedFor = 0
    else
      V.followPace = nil
      stoppedFor = stoppedFor + 1
    end
    P.facing = (hx and (math.abs(hx) >= math.abs(hy) and (hx > 0 and "right" or "left") or (hy > 0 and "down" or "up"))) or P.facing
    place()
    Follower.update({})
    local a = Follower.actor()
    if a then
      -- the field's draw, through lib/follow's draw window (the spacing turned)
      local npc = Follower.current()
      if rec.active and npc then Follow.rotatePush(rec, npc) end
      a.renderer:draw(a.x, a.y, 0, 0, a.facing, a.walkPhase)
      Follow.restorePush(rec)
    end
    if f > 180 and drawn.x then
      if lastX then
        local vx, vy = drawn.x - lastX, drawn.y - lastY
        if lastVX and (vx ~= 0 or vy ~= 0) then
          -- a reversal: this frame's motion against the last motion
          if vx * lastVX + vy * lastVY < 0 then
            if os.getenv("TRACE") == path[1] then
              local t = rec.trail
              print(("  f%d (cycle %d) stopped %d v %d,%d last %d,%d fol %.1f,%.1f moved %.2f ux %.2f,%.2f m %.1f facing %s"):format(
                f, (f - 60) % 180, stoppedFor, vx, vy, lastVX, lastVY, t.fx - x, t.fz - z, t.moved, rec.ux, rec.uz, rec.pushM or -1,
                tostring(Follower.current().facing)) .. " learned " .. table.concat((function() local o = {} for k, v in pairs(rec.pushBy or {}) do o[#o+1] = k .. "=" .. v end return o end)(), " "))
            end
            rev = rev + 1
            back = back + math.sqrt(vx * vx + vy * vy)
            if stoppedFor > 0 then settleRev = settleRev + 1 end
          end
        end
        if vx ~= 0 or vy ~= 0 then lastVX, lastVY = vx, vy end
        if stoppedFor == 0 then
          local d = math.sqrt(vx * vx + vy * vy)
          steps[#steps + 1] = d
          if d > math.max(2.9, speed * 2 + 0.9) then big2 = big2 + 1 end
        end
      end
      lastX, lastY = drawn.x, drawn.y
    end
  end
  totRev, totBack, totSettle = totRev + rev, totBack + back, totSettle + settleRev
  local n, sum = #steps, 0
  for _, d in ipairs(steps) do sum = sum + d end
  local mean = sum / math.max(1, n)
  local var = 0
  for _, d in ipairs(steps) do var = var + (d - mean) ^ 2 end
  totJerk = totJerk + big2
  local allowed = path[1] == "zigzag 90" and 4 or 1
  if settleRev > 0 or big2 > 0 or rev > allowed then
    fails = fails + 1
    print("FAIL " .. path[1] .. ": the art went back (or jumped) while it should glide")
  end
  print(("BIG %-4s %-5s %-12s reversals %3d  px back %6.1f  while settling %3d  art step %.2f sd %.2f  jumps %d"):format(
    style, size, path[1], rev, back, settleRev, mean, math.sqrt(var / math.max(1, n)), big2))
end
print(("BIG %s %s TOTAL reversals %d px back %.1f settling %d jumps %d"):format(style, size, totRev, totBack, totSettle, totJerk))

-- Gen 2 draws the follower at its exact spot (scaled to the window): its
-- spacing is handed over exact, not rounded; and the mod gets its own back
do
  local r2 = { pushX = -20, pushY = 0, largePushback = 20, isPmd = true }
  local npc2 = { sprite = r2, facing = "right" }
  local rec2 = Follow.newRecord("engine")
  rec2.gen, rec2.active, rec2.npc = 2, true, npc2
  rec2.ux, rec2.uz = math.cos(0.5), math.sin(0.5)
  rec2.trail.fx, rec2.trail.fz = 100.3, 200.7
  Follow.pushTick(rec2, npc2)
  Follow.rotatePush(rec2, npc2)
  local ex, ey = -math.cos(0.5) * 20, -math.sin(0.5) * 20
  if math.abs(r2.pushX - ex) > 1e-6 or math.abs(r2.pushY - ey) > 1e-6 then
    fails = fails + 1
    print("FAIL gen 2: the spacing is not handed over exact", r2.pushX, r2.pushY)
  end
  Follow.restorePush(rec2)
  if r2.pushX ~= -20 or r2.pushY ~= 0 then
    fails = fails + 1
    print("FAIL gen 2: the mod's own spacing not put back", r2.pushX, r2.pushY)
  end
end
print(("bigmon %s %s %s: %s"):format(style, size, mode, fails == 0 and "PASS" or (fails .. " FAILED")))
if fails > 0 then os.exit(1) end
