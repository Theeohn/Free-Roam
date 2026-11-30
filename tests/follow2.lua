-- the engine's real Gen 2 follower behind the real Gen 2 free walk, on an open
-- stub map. Reports, per heading: idle runs longer than the one tick follower
-- mods allow, the spread of its per-frame movement, and halved catch-up steps.
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, truePace = assert(arg[1]), arg[2] == "on"
-- a stand-in sprite renderer: the follower's stepping never draws, and the
-- real one needs ROM art
package.loaded["src.render.SpriteRenderer"] = setmetatable({ new = function() return setmetatable({}, { __index = function() return function() end end }) end },
  { __index = function() return function() end end })
local World = { pollInput = function() end, draw = function() end }
function World:stepBody()   -- the native body's updatePeople
  for _, npc in ipairs(self.npcs) do npc:update(self.map, self.entities) end
end
package.loaded["src.world.gen2.World"] = World
local opts = { enabled = true, analog = true, diagonals = true, truePace = truePace }
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function(l, e) print("WARN", l, e) end, warn = function(l, e) print("WARN", l, e) end }
V.try = function(l, fn, ...) local ok, a = pcall(fn, ...); if not ok then print("WARN", l, a) end; return a end
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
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
local headings = {
  { "straight", function() return 1, 0 end },
  { "45 deg", function() return 1, 1 end },
}
for _, a in ipairs({ 8, 15, 22, 30, 38, 52, 60, 70, 80 }) do
  headings[#headings + 1] = { a .. " deg", function() return math.cos(math.rad(a)), math.sin(math.rad(a)) end }
end
headings[#headings + 1] = { "curve", function(f) local a = math.rad(f * 0.6) return math.cos(a), math.sin(a) end }
headings[#headings + 1] = { "wiggle", function(f) local a = math.rad(25 + 20 * math.sin(f / 40)) return math.cos(a), math.sin(a) end }
for _, h in ipairs(headings) do
  local p = { cellX = 20, cellY = 20, px = 320, py = 320, facing = "right", spriteDef = { id = "SPRITE_CHRIS" } }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game, playerState = FieldMoves.PLAYER_NORMAL,
    npcs = {}, entities = { p }, sprites = {}, busy = function() return false end }, { __index = World })
  game.world = w
  local input = { stickAxis = { x = 0, y = 0 }, isDown = function() return false end }
  Follower.onMapEntered(game, w)
  local npc
  local tracePrev = nil
  local idleRun, longIdles, halved, steps = 0, 0, 0, 0
  local moves, lastX, lastY = {}, nil, nil
  local NF = tonumber(os.getenv("FRAMES") or 900)
  local gaps = {}
  for f = 1, NF do
    local x, y = h[2](f)
    input.stickAxis.x, input.stickAxis.y = x, y
    w:pollInput(input); w:stepBody()
    do local n0 = w.npcs[1]; if n0 and not n0.moving and n0.goalX then n0._frFar = math.abs(n0.cellX - n0.goalX) + math.abs(n0.cellY - n0.goalY) end end
    Follower.update(game, w)
    npc = w.npcs[1]
    if os.getenv("TRACE") == h[1] and f > 200 and f < 320 then
      print(("f%d dpx %.2f player %d,%d  fol %d,%d goal %s,%s mv %s sf %s pr %s far %d"):format(f, tracePrev and math.sqrt((npc.px-tracePrev[1])^2+(npc.py-tracePrev[2])^2) or 0, p.cellX, p.cellY, npc.cellX, npc.cellY,
        tostring(npc.goalX), tostring(npc.goalY), tostring(npc.moving), tostring(npc.stepFrames), tostring(npc.progress),
        math.abs(npc.cellX - p.cellX) + math.abs(npc.cellY - p.cellY)))
    end
    if npc then tracePrev = { npc.px, npc.py } end
    if npc then
      if npc.moving and npc.progress == 1 then
        steps = steps + 1
        if (npc._frFar or 0) > 1 then halved = halved + 1 end
      end
      if f > 120 then
        if npc.moving then
          if idleRun > 1 then longIdles = longIdles + 1 end
          idleRun = 0
        else idleRun = idleRun + 1 end
        gaps[#gaps + 1] = math.sqrt((npc.px - p.px) ^ 2 + (npc.py - p.py) ^ 2)
        if lastX then moves[#moves + 1] = math.sqrt((npc.px - lastX) ^ 2 + (npc.py - lastY) ^ 2) end
      end
      lastX, lastY = npc.px, npc.py
    end
  end
  -- movement evenness: the share of frames whose movement is more than one
  -- pixel off the follower's average speed (a stall or a burst)
  local sum = 0
  for _, m in ipairs(moves) do sum = sum + m end
  local avg = sum / math.max(1, #moves)
  local jerks = 0
  for _, m in ipairs(moves) do if math.abs(m - avg) > 1.01 then jerks = jerks + 1 end end
  local stalls = 0
  for _, m in ipairs(moves) do if m < 1e-9 then stalls = stalls + 1 end end
  -- speed wobble: the 8-frame average speed's spread, as a share of the mean
  local win, wv = {}, 0
  for i = 8, #moves do
    local t = 0
    for j = i - 7, i do t = t + moves[j] end
    win[#win + 1] = t / 8
  end
  local wm = 0
  for _, v in ipairs(win) do wm = wm + v end
  wm = wm / math.max(1, #win)
  for _, v in ipairs(win) do wv = wv + (v - wm) ^ 2 end
  local var = (math.sqrt(wv / math.max(1, #win)) / math.max(1e-9, wm)) ^ 2
  local gmax, gsum = 0, 0
  for _, g in ipairs(gaps) do gsum = gsum + g; if g > gmax then gmax = g end end
  if os.getenv("GAPS") then print(("GAP %s %s mean %.1f px  max %.1f px"):format(h[1], truePace and "on" or "off", gsum / math.max(1, #gaps), gmax)) end
  print(("RES %s %s %d %d %d %.4f"):format(h[1]:gsub(" ", "_"), truePace and "on" or "off", longIdles, jerks, halved, math.sqrt(var)))
end
