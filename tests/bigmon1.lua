-- BIG FOLLOWERS on Gen 1 (1.1.5): bigmon.lua's measure through the real Gen 1 arm, the real
-- PikachuFollower and NPC draw, with Vivid Worlds OG's sprite proxy and its exact easing of a
-- large sprite's spacing (lib/follower_adapter.lua, HG/SS style), drawn through lib/follow's
-- world-draw window: the spacing placed in the follower's own draw. Fails on any step back
-- while settling, any jump, or more than a pixel back on a path.
--   luajit bigmon1.lua <mod dir> [walk|run|pacewalk|pacerun]
-- real PikachuFollower and NPC (stand-in sprite), behind a player moving
-- freely at any angle. Untamed Tohjo's own follower NPC is out at the same
-- time (as in Yellow), with a stand-in of its tick that starts grid steps
-- after ours the way that mod does; Vivid Worlds OG's sprite proxy with a
-- spacing to turn. Reports wobble, gap, malformed frames, what each draw
-- showed against the trail, and a scripted walk handing Pikachu back.
--   luajit freefollow1.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
local SPEEDS = { walk = 1, run = 2, pacewalk = 16 / 27, pacerun = 4 / 3 }
local NATIVE = { walk = 1, run = 2, pacewalk = 1, pacerun = 2 }
local speed = SPEEDS[arg[2] or "walk"] or 1
local drawCalls = {}
local function stubSprite()
  return setmetatable({ draw = function(_, px, py, _, _, facing, phase, flip)
    drawCalls[#drawCalls + 1] = { px = px, py = py, facing = facing, phase = phase, flip = flip }
  end, getScreenOrigin = function() return 0, 0 end }, { __index = function() return function() end end })
end
package.loaded["src.render.SpriteRenderer"] = setmetatable({ new = stubSprite },
  { __index = function() return function() end end })

local opts = { enabled = true, analog = true, diagonals = true, follower = "free" }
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
local GameVersion = require("src.core.GameVersion")
GameVersion.isYellow = function() return true end
local arm = assert(loadstring(assert(io.open(dir .. "/lib/gen1.lua")):read("*a")))(V)
arm.install()
local PF = require("src.world.PikachuFollower")
PF.setShouldSpawn(function() return true end)
local NPC = require("src.world.NPC")

local data = { sprites = { SPRITE_PIKACHU = { id = "SPRITE_PIKACHU" }, OWM_FOLLOWER_SLOT = { id = "OWM" } },
  field = { ledges = {} } }
local map = { id = "ROUTE_1", def = { tileset = "OVERWORLD" } }
function map:inBounds() return true end
function map:isWalkableCell() return true end
function map:cellTile() return 0 end

local x, z
V.playerCenter = function() return x, z end
local DIRS = { up = true, down = true, left = true, right = true }
local function isInt(v) return type(v) == "number" and v == math.floor(v) end
local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", function() return 1, 0 end },
  { "45 deg", function() return dirAt(45) end },
  { "120 deg", function() return dirAt(120) end },
  { "circle", function(f) return dirAt(f * 0.8) end },
  { "slow curve", function(f) return dirAt(f * 0.25) end },
  { "stop and go", function(f) if math.floor(f / 90) % 2 == 0 then return dirAt(20) end return nil end },
  { "stop diag", function(f) if math.floor(f / 90) % 2 == 0 then return dirAt(45) end return nil end },
}
local PUSH = { down = 0, up = 40, left = 30, right = 30 }
local function approach(cur, target, step)
  if cur == nil then return target end
  local d = target - cur
  if d > step then return cur + step elseif d < -step then return cur - step end
  return target
end
local recP = arm.followers[1]
local fails = 0
for _, path in ipairs(paths) do
  local p = { cellX = 30, cellY = 30, px = 480, py = 480, facing = "right", moving = false }
  local game = { data = data, save = { flags = {} }, input = { isDown = function() return false end } }
  local ow = { map = map, player = p, npcs = {}, entities = { p }, scriptMoves = {} }
  x, z = 30 * 16 + 8, 30 * 16 + 8
  PF.onMapEntered(game, ow)
  local pika = PF.current(ow)
  local vr = { pushX = nil, pushY = nil, largePushback = 0 }
  local base = pika.sprite
  local proxy = setmetatable({ _wilds = true, renderer = vr }, { __index = base })
  local artX, artY
  rawset(proxy, "draw", function(_, px, py, ...)
    artX, artY = px + (vr.pushX or 0), py + (vr.pushY or 0)
    if recP.pushSaved and math.floor(vr.pushX or 0) ~= (vr.pushX or 0) then
      fails = fails + 1; print("FAIL gen 1: spacing not whole", vr.pushX)
    end
    return base.draw(base, px, py, ...)
  end)
  pika.sprite = proxy
  local lastX, lastY, lvx, lvy, rev, jumps, settle, stopped = nil, nil, nil, nil, 0, 0, 0, 0
  for f = 1, 1100 do
    local hx, hy = 1, 0
    if f > 60 then hx, hy = path[2](f - 60) end
    if hx then
      local l = math.sqrt(hx * hx + hy * hy)
      x, z = x + hx / l * speed, z + hy / l * speed
      V.followPace, V.followNative = speed, NATIVE[arg[2] or "walk"] or 1
      stopped = 0
      p.facing = math.abs(hx) >= math.abs(hy) and (hx > 0 and "right" or "left") or (hy > 0 and "down" or "up")
    else
      V.followPace = nil
      stopped = stopped + 1
    end
    p.px, p.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
    PF.update(game, ow)
    -- Vivid Worlds OG's tick: the spacing eased toward its facing's
    local npc = PF.current(ow)
    local push = PUSH[npc.facing] or 0
    local tx = npc.facing == "left" and push or npc.facing == "right" and -push or 0
    local ty = npc.facing == "up" and push or npc.facing == "down" and -push or 0
    local travel = math.max(push, math.abs(vr.pushX or 0), math.abs(vr.pushY or 0))
    if travel == 0 then vr.pushX, vr.pushY = nil, nil else
      vr.pushX = approach(vr.pushX, tx, travel * 2 / 16)
      vr.pushY = approach(vr.pushY, ty, travel * 2 / 16)
    end
    vr.largePushback = push
    local window = modules.follow.drawWindow({ recP }, function()
      for _, e in ipairs(ow.entities) do if e ~= p and e.draw then e:draw(p.px - 72, p.py - 64) end end
    end)
    window(ow)
    if f > 200 and artX then
      if lastX then
        local vx, vy = artX - lastX, artY - lastY
        if math.abs(vx) < 1e-6 then vx = 0 end
        if math.abs(vy) < 1e-6 then vy = 0 end
        if lvx and (vx ~= 0 or vy ~= 0) and vx * lvx + vy * lvy < 0 then
          rev = rev + 1
          if os.getenv("TRACE") == path[1] then
            print(("  f%d v %d,%d last %d,%d held %s sub %.2f,%.2f m %.1f ux %.2f,%.2f saved %s"):format(f, vx, vy, lvx, lvy,
              tostring(modules.follow.willHold and modules.follow.willHold()), V.subpixel.x, V.subpixel.y, recP.pushM or -1,
              recP.ux, recP.uz, tostring(recP.pushSaved)))
          end
          if stopped > 0 then settle = settle + 1 end
        end
        if (vx ~= 0 or vy ~= 0) then lvx, lvy = vx, vy end
        if stopped == 0 and math.sqrt(vx * vx + vy * vy) > math.max(2.9, speed * 2 + 0.9) then jumps = jumps + 1 end
      end
      lastX, lastY = artX, artY
    end
  end
  local bad = settle > 0 or jumps > 0 or rev > 1
  if bad then fails = fails + 1 end
  print(("BIG1 %-12s reversals %3d settling %d jumps %d %s"):format(path[1], rev, settle, jumps, bad and "FAIL" or ""))
end
print(("bigmon1 %s: %s"):format(arg[2] or "walk", fails == 0 and "PASS" or (fails .. " FAILED")))
if fails > 0 then os.exit(1) end
