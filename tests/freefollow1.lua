-- The free follower (0.6.0) on Gen 1: the real Gen 1 arm and the engine's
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
  { "33 deg", function() return dirAt(33) end },
  { "120 deg", function() return dirAt(120) end },
  { "circle", function(f) return dirAt(f * 0.8) end },
  { "rev every 40", function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end },
  { "diag rev 30", function(f) if math.floor(f / 30) % 2 == 0 then return dirAt(45) end return dirAt(225) end },
  { "stop and go", function(f) if math.floor(f / 50) % 2 == 0 then return dirAt(20) end return nil end },
}
local recP, recU = arm.followers[1], arm.followers[2]
local total = 0
for _, path in ipairs(paths) do
  local p = { cellX = 30, cellY = 30, px = 480, py = 480, facing = "right", moving = false }
  local game = { data = data, save = { flags = {} }, input = { isDown = function() return false end } }
  local ow = { map = map, player = p, npcs = {}, entities = { p }, scriptMoves = {} }
  x, z = 30 * 16 + 8, 30 * 16 + 8
  PF.onMapEntered(game, ow)
  -- Untamed Tohjo's follower: an ordinary map NPC wearing its slot sprite
  local un = NPC.new(data, map.id, { index = 7, sprite = "OWM_FOLLOWER_SLOT", movement = 6, x = 29, y = 30 })
  un.passable = true
  ow.npcs[#ow.npcs + 1] = un
  ow.entities[#ow.entities + 1] = un
  -- Vivid Worlds OG's sprite proxy on Pikachu, with a spacing to turn
  local pika = PF.current(ow)
  local vr = { pushX = 0, pushY = 0, largePushback = 6 }
  local base = pika.sprite
  pika.sprite = setmetatable({ _wilds = true, renderer = vr }, { __index = base })
  local bad, badWhy = 0, nil
  local moves, gapsP, gapsU, lastX, lastY = {}, {}, {}, nil, nil
  local drawOff, drawFacing = 0, 0
  for f = 1, 700 do
    local hx, hy = 1, 0
    if f > 60 then hx, hy = path[2](f - 60) end
    if hx then
      local l = math.sqrt(hx * hx + hy * hy)
      x, z = x + hx / l, z + hy / l
      V.followPace, V.followNative = 1, 1
    else
      V.followPace = nil
    end
    p.px, p.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
    -- the overworld's frame: the NPC loop, then the follower
    for _, npc in ipairs(ow.npcs) do npc:update(map, ow.entities) end
    PF.update(game, ow)
    -- Untamed Tohjo's tick after the frame: it starts a grid step when it
    -- thinks its follower is idle (scriptStep's Gen 1 spelling)
    if not un.moving then
      un.facing = "up"; un.targetX, un.targetY = un.cellX, un.cellY - 1
      un.moving, un.progress = true, 0
    end
    -- the world draw: every entity draws itself
    for i = #drawCalls, 1, -1 do drawCalls[i] = nil end
    local function drawAll()
      for _, e in ipairs(ow.entities) do if e ~= p and e.draw then e:draw(p.px - 72, p.py - 64) end end
    end
    local window = modules.follow.drawWindow({ recP, recU }, drawAll)
    window(ow)
    local pk = PF.current(ow)
    for _, npc in ipairs({ pk, un }) do
      local why
      if not DIRS[npc.facing] then why = "facing " .. tostring(npc.facing) end
      if not (isInt(npc.px) and isInt(npc.py)) then why = "px not whole" end
      if not (isInt(npc.cellX) and isInt(npc.cellY)) then why = "cell not whole" end
      if npc == pk and npc.moving and not (isInt(npc.targetX) and isInt(npc.targetY)) then why = "moving with no target" end
      if why then bad = bad + 1; badWhy = badWhy or ("f" .. f .. " " .. why) end
    end
    -- what was drawn for each: the trail's facing, and its own spot
    for _, c in ipairs(drawCalls) do
      if not DIRS[c.facing] then drawFacing = drawFacing + 1 end
    end
    local dU = drawCalls[2]
    if dU and (dU.facing ~= recU.trail.facing) then drawFacing = drawFacing + 1 end
    if dU and math.abs(dU.px - (recU.trail.fx - 8)) > 0.51 then drawOff = drawOff + 1 end
    if f > 120 then
      local t = recP.trail
      if lastX then moves[#moves + 1] = math.sqrt((t.fx - lastX) ^ 2 + (t.fz - lastY) ^ 2) end
      lastX, lastY = t.fx, t.fz
      gapsP[#gapsP + 1] = math.sqrt((t.fx - x) ^ 2 + (t.fz - z) ^ 2)
      gapsU[#gapsU + 1] = math.sqrt((recU.trail.fx - x) ^ 2 + (recU.trail.fz - z) ^ 2)
    end
  end
  local n, sum = 0, 0
  for _, m in ipairs(moves) do if m > 1e-6 then n = n + 1; sum = sum + m end end
  local mean = sum / math.max(1, n)
  local var = 0
  for _, m in ipairs(moves) do if m > 1e-6 then var = var + (m - mean) ^ 2 end end
  local gp, gu = 0, 0
  for _, g in ipairs(gapsP) do gp = gp + g end
  for _, g in ipairs(gapsU) do gu = gu + g end
  total = total + bad + drawFacing + drawOff
  print(("RES %-13s wobble %.4f speed %.3f gap Pikachu %.1f Untamed %.1f bad %d drawn-facing %d drawn-off %d %s"):format(path[1],
    math.sqrt(var / math.max(1, n)) / math.max(1e-9, mean), mean, gp / math.max(1, #gapsP), gu / math.max(1, #gapsU),
    bad, drawFacing, drawOff, badWhy or ""))
  if vr.pushX ~= 0 or vr.pushY ~= 0 then
    print("   spacing left rotated after the draw: " .. tostring(vr.pushX) .. "," .. tostring(vr.pushY))
    total = total + 1
  end
end

-- a scripted walk (Bill's House, the Fan Club) takes Pikachu back
do
  local p = { cellX = 30, cellY = 30, px = 480, py = 480, facing = "right", moving = false }
  local game = { data = data, save = { flags = {} }, input = { isDown = function() return false end } }
  local ow = { map = map, player = p, npcs = {}, entities = { p }, scriptMoves = {} }
  x, z = 30 * 16 + 8, 30 * 16 + 8
  PF.onMapEntered(game, ow)
  for _ = 1, 60 do
    x = x + 0.7; z = z + 0.7
    p.px, p.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
    p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
    PF.update(game, ow)
  end
  local pk = PF.current(ow)
  ow.scriptMoves[1] = { entity = pk, dir = "up", remaining = 1 }
  PF.update(game, ow)
  print(("SCRIPT hands it back: ours %s, on its cell origin %s"):format(tostring(recP.active),
    tostring(pk.px == pk.cellX * 16 and pk.py == pk.cellY * 16)))
  if recP.active then total = total + 1 end
  -- and its own step runs again (the instance update passes through)
  pk.targetX, pk.targetY, pk.moving, pk.progress, pk.stepFrames = pk.cellX, pk.cellY - 1, true, 0, 16
  pk.facing = "up"
  local y0 = pk.py
  pk:update(map, ow.entities)
  print(("SCRIPT its own NPC step moves it again: %s"):format(tostring(pk.py ~= y0)))
  if pk.py == y0 then total = total + 1 end
end
-- stop on top of Pikachu: it steps round to the player's back
do
  local BEHIND = { up = { 0, 1 }, down = { 0, -1 }, left = { 1, 0 }, right = { -1, 0 } }
  for _, f in ipairs({ "up", "down", "left", "right" }) do
    local b = BEHIND[f]
    local p = { cellX = 30, cellY = 30, px = 480, py = 480, facing = f, moving = false }
    local game = { data = data, save = { flags = {} }, input = { isDown = function() return false end } }
    local ow = { map = map, player = p, npcs = {}, entities = { p }, scriptMoves = {} }
    x, z = 30 * 16 + 8, 30 * 16 + 8
    PF.onMapEntered(game, ow)
    local function frame(dx, dz)
      x, z = x + dx, z + dz
      p.px, p.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
      p.cellX, p.cellY = math.floor(x / 16), math.floor(z / 16)
      V.followPace = (dx ~= 0 or dz ~= 0) and 1 or nil
      PF.update(game, ow)
    end
    -- walk with the follower trailing on the side we then turn and face
    p.facing = BEHIND[f] and ((b[2] == 1 and "up") or (b[2] == -1 and "down") or (b[1] == 1 and "left") or "right")
    for _ = 1, 60 do frame(-b[1], -b[2]) end
    local pk = PF.current(ow)
    p.facing = f
    for _ = 1, 200 do
      if math.abs(pk.px - p.px) + math.abs(pk.py - p.py) < 3 then break end
      frame(b[1], b[2])
    end
    p.facing = f
    for _ = 1, 150 do frame(0, 0) end
    local rx, ry = pk.px - p.px, pk.py - p.py
    local ok = rx * b[1] + ry * b[2] >= 12 and math.abs(rx * b[2] - ry * b[1]) <= 2
    print(("BACK facing %-5s Pikachu %3d,%3d from the player: %s"):format(f, rx, ry,
      ok and "at their back" or "NOT at their back"))
    if not ok then total = total + 1 end
  end
end
print(("TOTAL bad %d, warnings %d"):format(total, warns))
