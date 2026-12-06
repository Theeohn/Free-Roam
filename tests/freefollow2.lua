-- The free follower (0.6.0) on Gen 2: the engine's real gen2 Follower and
-- Npc behind the real Gen 2 free walk, on an open stub map, through the
-- real draw path (Npc:draw with a stand-in sprite). Per path it reports
-- the follower's speed wobble, its gap to the player, its largest single
-- step, facing changes, and any frame where a field the engine or a mod
-- reads is out of shape (facing, whole cells and pixels, a moving step
-- with no target). Also crosses a map seam and a warp.
--   luajit freefollow2.lua <mod dir> [on]   (on = TRUE PACE)
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, truePace = assert(arg[1]), arg[2] == "on"
local drawn = 0
local function stubSprite()
  return setmetatable({ draw = function() drawn = drawn + 1 end },
    { __index = function() return function() end end })
end
package.loaded["src.render.SpriteRenderer"] = setmetatable({ new = stubSprite },
  { __index = function() return function() end end })
local World = { pollInput = function() end, draw = function() end }
function World:stepBody()
  for _, npc in ipairs(self.npcs) do npc:update(self.map, self.entities) end
end
function World:tryConnection() return false end
function World:draw()
  for _, npc in ipairs(self.npcs) do npc:draw(-self.camX * 3, -self.camY * 3, 3) end
end
package.loaded["src.world.gen2.World"] = World
local opts = { enabled = true, analog = true, diagonals = true, truePace = truePace, follower = "free" }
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
local Follower = require("src.world.gen2.Follower")
local M = assert(loadstring(assert(io.open(dir .. "/lib/gen2.lua")):read("*a")))(V)
M.install()
Follower.setShouldSpawn(function() return true end)
local FieldMoves = require("src.world.gen2.FieldMoves")
local map = { id = 1 }
function map:inBounds() return true end
function map:isWalkable() return true end
function map:isWalkableCell() return true end
function map:cellCollision() return 0 end

local DIRS = { up = true, down = true, left = true, right = true }
local function isInt(v) return type(v) == "number" and v == math.floor(v) end

local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", function() return 1, 0 end },
  { "45 deg", function() return dirAt(45) end },
}
for _, a in ipairs({ 8, 15, 22, 30, 38, 52, 60, 70, 80, 135, 200, 290 }) do
  paths[#paths + 1] = { a .. " deg", function() return dirAt(a) end }
end
paths[#paths + 1] = { "circle", function(f) return dirAt(f * 0.9) end }
paths[#paths + 1] = { "tight circle", function(f) return dirAt(f * 4) end }
paths[#paths + 1] = { "wiggle", function(f) return dirAt(25 + 40 * math.sin(f / 25)) end }
paths[#paths + 1] = { "rev every 40", function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end }
paths[#paths + 1] = { "rev every 12", function(f) return (math.floor(f / 12) % 2 == 0) and 1 or -1, 0 end }
paths[#paths + 1] = { "diag rev 30", function(f) if math.floor(f / 30) % 2 == 0 then return dirAt(45) end return dirAt(225) end }
paths[#paths + 1] = { "stop and go", function(f) if math.floor(f / 50) % 2 == 0 then return dirAt(30) end return nil end }
paths[#paths + 1] = { "spin stick", function(f) return dirAt(f * 23) end }

local total = 0
for _, path in ipairs(paths) do
  local p = { cellX = 20, cellY = 20, px = 320, py = 320, facing = "right", spriteDef = { id = "SPRITE_CHRIS" } }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game, playerState = FieldMoves.PLAYER_NORMAL,
    npcs = {}, entities = { p }, sprites = {}, busy = function() return false end, camX = 0, camY = 0 }, { __index = World })
  game.world = w
  local input = { stickAxis = { x = 0, y = 0 }, isDown = function() return false end }
  Follower.onMapEntered(game, w)
  local bad, badWhy = 0, nil
  local moves, gaps = {}, {}
  local maxStep, flips, lastFacing = 0, 0, nil
  local lastX, lastY
  for f = 1, 900 do
    local x, y = path[2](f)
    input.stickAxis.x, input.stickAxis.y = x or 0, y or 0
    w:pollInput(input); w:stepBody()
    Follower.update(game, w)
    w.camX, w.camY = p.px - 72, p.py - 64
    w:draw()
    local npc = Follower.current(w)
    if npc then
      local why
      if not DIRS[npc.facing] then why = "facing " .. tostring(npc.facing) end
      if not (isInt(npc.px) and isInt(npc.py)) then why = "px not whole" end
      if not (isInt(npc.cellX) and isInt(npc.cellY)) then why = "cell not whole" end
      if npc.cellX ~= math.floor((npc.px + 8) / 16) or npc.cellY ~= math.floor((npc.py + 8) / 16) then why = "cell off its pixels" end
      if npc.moving and not (isInt(npc.targetX) and isInt(npc.targetY)) then why = "moving with no target" end
      if npc.moving and (math.abs(npc.targetX - npc.cellX) > 1 or math.abs(npc.targetY - npc.cellY) > 1) then why = "target not a neighbour" end
      if why then bad = bad + 1; badWhy = badWhy or ("f" .. f .. " " .. why) end
      if f > 120 then
        local fx, fz = M.followers[1].trail.fx, M.followers[1].trail.fz
        if lastX then
          local m = math.sqrt((fx - lastX) ^ 2 + (fz - lastY) ^ 2)
          moves[#moves + 1] = m
          if m > maxStep then maxStep = m end
        end
        lastX, lastY = fx, fz
        gaps[#gaps + 1] = math.sqrt((npc.px - p.px) ^ 2 + (npc.py - p.py) ^ 2)
        if lastFacing and npc.facing ~= lastFacing then flips = flips + 1 end
        lastFacing = npc.facing
      end
    else
      bad = bad + 1; badWhy = badWhy or "no follower"
    end
  end
  -- wobble: spread of the frames it moves, as a share of its mean move
  local n, sum = 0, 0
  for _, m in ipairs(moves) do if m > 1e-6 then n = n + 1; sum = sum + m end end
  local mean = sum / math.max(1, n)
  local var = 0
  for _, m in ipairs(moves) do if m > 1e-6 then var = var + (m - mean) ^ 2 end end
  local wob = math.sqrt(var / math.max(1, n)) / math.max(1e-9, mean)
  local gs, gmax, gmin = 0, 0, 1e9
  for _, g in ipairs(gaps) do gs = gs + g; if g > gmax then gmax = g end; if g < gmin then gmin = g end end
  total = total + bad
  print(("RES %-13s %s wobble %.4f speed %.3f maxStep %.2f gap %.1f [%.1f..%.1f] turns %3d bad %d %s"):format(
    path[1], truePace and "pace" or "    ", wob, mean, maxStep, gs / math.max(1, #gaps), gmin, gmax, flips, bad, badWhy or ""))
end

-- a map seam: the engine re-expresses the player and rebases the follower
-- by whole cells; the free follower must carry its trail and not jump
do
  local p = { cellX = 20, cellY = 20, px = 320, py = 320, facing = "right", spriteDef = { id = "SPRITE_CHRIS" } }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game, playerState = FieldMoves.PLAYER_NORMAL,
    npcs = {}, entities = { p }, sprites = {}, busy = function() return false end, camX = 0, camY = 0 }, { __index = World })
  game.world = w
  local input = { stickAxis = { x = 1, y = 0.3 }, isDown = function() return false end }
  Follower.onMapEntered(game, w)
  local before, after
  for f = 1, 300 do
    if f == 200 then
      -- what crossConnection does: the next map's frame is 30 cells over
      w:tryConnection()
      V.seamSerial = (V.seamSerial or 0) + 1
      local dx = -30
      p.cellX, p.px = p.cellX + dx, p.px + dx * 16
      w._frX = w._frX and (w._frX + dx * 16)
      w._frTrueX = w._frTrueX and (w._frTrueX + dx * 16)
      w._frPx = p.px
      Follower.rebase(w, dx, 0)
      before = { M.followers[1].trail.fx + dx * 16, M.followers[1].trail.fz }
    end
    w:pollInput(input); w:stepBody(); Follower.update(game, w)
    if f == 200 then after = { M.followers[1].trail.fx, M.followers[1].trail.fz } end
  end
  local jump = math.sqrt((after[1] - before[1]) ^ 2 + (after[2] - before[2]) ^ 2)
  print(("SEAM carried: follower moved %.2f px across it (a walk step, not a jump)"):format(jump))
  if jump > 2 then total = total + 1 end
end
-- stop on top of it: it steps round to the player's back (behind the way
-- they face), never out in front of them -- for each way of facing
for _, case in ipairs({ { "down", 0, -1 }, { "up", 0, 1 }, { "left", 1, 0 }, { "right", -1, 0 } }) do
  local name, bx, by = case[1], case[2], case[3]
  local p = { cellX = 20, cellY = 20, px = 320, py = 320, facing = "right", spriteDef = { id = "SPRITE_CHRIS" } }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game, playerState = FieldMoves.PLAYER_NORMAL,
    npcs = {}, entities = { p }, sprites = {}, busy = function() return false end, camX = 0, camY = 0 }, { __index = World })
  game.world = w
  local input = { stickAxis = { x = 0, y = 0 }, isDown = function() return false end }
  Follower.onMapEntered(game, w)
  local function frame(hx, hy)
    input.stickAxis.x, input.stickAxis.y = hx, hy
    w:pollInput(input); w:stepBody(); Follower.update(game, w)
  end
  -- walk away from where it will end up, then back onto it, and stop
  for _ = 1, 80 do frame(-bx, -by) end
  local npc = Follower.current(w)
  for _ = 1, 200 do
    if math.abs(npc.px - p.px) + math.abs(npc.py - p.py) < 3 then break end
    frame(bx, by)
  end
  for _ = 1, 150 do frame(0, 0) end
  local rx, ry = npc.px - p.px, npc.py - p.py
  -- behind the way the player faces now
  local BEHIND = { up = { 0, 1 }, down = { 0, -1 }, left = { 1, 0 }, right = { -1, 0 } }
  local b = BEHIND[p.facing]
  local ok = b ~= nil and rx * b[1] + ry * b[2] >= 12 and math.abs(rx * b[2] - ry * b[1]) <= 2
  print(("BACK (walked %-5s then back) facing %-5s follower %3d,%3d from the player: %s"):format(
    name, p.facing, rx, ry, ok and "at their back" or "NOT at their back"))
  if not ok then total = total + 1 end
end
print(("TOTAL bad frames %d, warnings %d, sprite draws %d"):format(total, warns, drawn))
