-- The engine's real Gen 2 follower behind the real Gen 2 free walk, on an open
-- stub map, through straight, angled and back-and-forth paths at walking,
-- TRUE PACE and bicycle (fast) speeds. Per path it reports: the largest
-- distance the follower moves in one frame, frames it moves more than twice
-- the player's speed, times it passes through the player against the way
-- they are going, and stops longer than the one tick follower mods allow.
--   luajit turns2.lua <mod dir> <walk|pace|fast>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, mode = assert(arg[1]), arg[2] or "pace"
package.loaded["src.render.SpriteRenderer"] = setmetatable({ new = function() return setmetatable({}, { __index = function() return function() end end }) end },
  { __index = function() return function() end end })
local World = { pollInput = function() end, draw = function() end }
function World:stepBody()   -- the native body's updatePeople
  for _, npc in ipairs(self.npcs) do npc:update(self.map, self.entities) end
end
package.loaded["src.world.gen2.World"] = World
local opts = { enabled = true, analog = true, diagonals = true, truePace = mode == "pace" }
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
  warnOnce = function(l, e) print("WARN", l, e) end, warn = function(l, e) print("WARN", l, e) end }
V.try = function(l, fn, ...) local ok, a = pcall(fn, ...); if not ok then print("WARN", l, a) end; return a end
V.core = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
local Follower = require("src.world.gen2.Follower")
local lastHint = {}
do
  local set = V.core.setFollowHint
  V.core.setFollowHint = function(h, x, z, dx, dz) set(h, x, z, dx, dz); lastHint = h end
end
local M = assert(loadstring(assert(io.open(dir .. "/lib/gen2.lua")):read("*a")))(V)
M.install()
Follower.setShouldSpawn(function() return true end)
local FieldMoves = require("src.world.gen2.FieldMoves")
local map = { id = 1 }
function map:inBounds() return true end
function map:isWalkable() return true end
function map:isWalkableCell() return true end
function map:cellCollision() return 0 end

local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", axis = {1,0}, fn = function() return 1, 0 end },
  { "45 deg", axis = {1,1}, fn = function() return dirAt(45) end },
  { "30 deg", axis = {1,0}, fn = function() return dirAt(30) end },
  { "curve", axis = {1,0}, fn = function(f) return dirAt(f * 0.6) end },
  -- turning back and forth: right for N frames, then left, over and over
  { "rev every 40", axis = {1,0}, fn = function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end },
  { "rev every 24", axis = {1,0}, fn = function(f) return (math.floor(f / 24) % 2 == 0) and 1 or -1, 0 end },
  { "rev every 12", axis = {1,0}, fn = function(f) return (math.floor(f / 12) % 2 == 0) and 1 or -1, 0 end },
  { "zigzag 90", axis = {1,1}, fn = function(f) if math.floor(f / 30) % 2 == 0 then return 1, 0 end return 0, 1 end },
  { "diag rev 30", axis = {1,1}, fn = function(f) if math.floor(f / 30) % 2 == 0 then return dirAt(45) end return dirAt(225) end },
}
for _, path in ipairs(paths) do
  local p = { cellX = 40, cellY = 40, px = 640, py = 640, facing = "right", spriteDef = { id = "SPRITE_CHRIS" } }
  local game = { stack = { top = function() return nil end } }
  local w = setmetatable({ map = map, player = p, game = game,
    playerState = mode == "fast" and FieldMoves.PLAYER_BIKE or FieldMoves.PLAYER_NORMAL,
    npcs = {}, entities = { p }, sprites = {}, busy = function() return false end }, { __index = World })
  game.world = w
  local input = { stickAxis = { x = 0, y = 0 }, isDown = function() return false end }
  -- warm up walking straight so the follower is trailing normally
  Follower.onMapEntered(game, w)
  local maxJump, bursts, through, longStops, idle = 0, 0, 0, 0, 0
  local passedOver = 0
  local lastX, lastY, lastPX, lastPY, lastRel
  for f = 1, 1200 do
    local hx, hy = 1, 0
    if f > 120 then hx, hy = path.fn(f - 120) end
    input.stickAxis.x, input.stickAxis.y = hx, hy
    w:pollInput(input); w:stepBody(); Follower.update(game, w)
    local npc = w.npcs[1]
    local jumpNow = npc and lastX and math.sqrt((npc.px - lastX) ^ 2 + (npc.py - lastY) ^ 2) or 0
    if os.getenv("TRACE") == path[1] and ((os.getenv("JUMPS") and jumpNow > 4.5) or (not os.getenv("JUMPS") and f > 300 and f < 360)) then
      print(("f%d fresh %s next %s | p %d,%d (%.1f,%.1f) fol %d,%d (%.1f,%.1f) goal %s,%s mv %s sf %s pr %s"):format(f, tostring(lastHint.fresh), tostring(lastHint.nextFrames), p.cellX, p.cellY, p.px, p.py,
        npc.cellX, npc.cellY, npc.px, npc.py, tostring(npc.goalX), tostring(npc.goalY), tostring(npc.moving), tostring(npc.stepFrames), tostring(npc.progress)))
    end
    if npc and f > 140 then
      local d = lastX and math.sqrt((npc.px - lastX) ^ 2 + (npc.py - lastY) ^ 2) or 0
      local pd = lastPX and math.sqrt((p.px - lastPX) ^ 2 + (p.py - lastPY) ^ 2) or 0
      if d > maxJump then maxJump = d end
      if d > math.max(2 * pd, pd + 1.01) and d > 1.01 then bursts = bursts + 1 end
      -- through: the follower's side of the player, along a FIXED axis (the
      -- path's own), flips because the follower moved across the player
      -- (it was the one moving that way): an active crossing. A flip made by
      -- the player walking over a follower that holds still is counted apart.
      local ax, ay = path.axis[1], path.axis[2]
      local rel = (npc.px - p.px) * ax + (npc.py - p.py) * ay
      if lastRel and lastX and ((rel > 0.5 and lastRel <= 0.5) or (rel < -0.5 and lastRel >= -0.5)) then
        local mv = (npc.px - lastX) * ax + (npc.py - lastY) * ay
        local pmv = (p.px - lastPX) * ax + (p.py - lastPY) * ay
        -- the follower's own move goes the way the side flipped, faster than the player's
        if (rel - lastRel) * mv > 0 and math.abs(mv) > math.abs(pmv) then through = through + 1
        else passedOver = passedOver + 1 end
      end
      lastRel = rel
      if npc.moving then
        if idle > 1 then longStops = longStops + 1 end
        idle = 0
      else idle = idle + 1 end
    end
    if npc then lastX, lastY = npc.px, npc.py end
    lastPX, lastPY = p.px, p.py
  end
  print(("RES %s %s %.2f %d %d %d %d"):format(path[1]:gsub(" ", "_"), mode, maxJump, bursts, through, longStops, passedOver))
end
