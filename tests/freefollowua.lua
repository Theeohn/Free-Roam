-- The free follower (0.6.0) with Untamed Advanced: that mod's REAL
-- follower.lua state machine (its walk steps, ledge jumps, anims, bobbing)
-- on a minimal stand-in of its engine table, ticked from a wrap of the field
-- update exactly as its main.lua does, behind a player crossing cells the
-- way lib/gen3.lua's foot body does (one primed step per crossing). Free
-- Roam finds it through mod:find and wraps outside it. Reports wobble, gap,
-- malformed frames, the anim's facing against the trail's, and the draw.
--   luajit freefollowua.lua <mod dir> <Untamed-Advanced dir> [walk|run]
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir, uaDir, mode = assert(arg[1]), assert(arg[2]), arg[3] or "walk"
local speed = (mode == "run") and 2 or 1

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

-- ---- a minimal stand-in of Untamed Advanced's engine table (main.lua) ----
local Pl = { cellX = 40, cellY = 40, px = 640, py = 640, moving = false, facing = "right",
  currentElevation = 3, running = mode == "run", prevCellX = 40, prevCellY = 40 }
local actor = { uadv = true, slot = 1, active = false, visible = true, hidden = false, invisible = false,
  cellX = 0, cellY = 0, px = 0, py = 0, targetX = 0, targetY = 0, moving = false, animClock = 0,
  stepFrames = 16, stepFlip = false, facing = "down", elevation = 3, currentElevation = 3, localId = -101 }
local D = assert(loadstring(assert(io.open(uaDir .. "/data.lua")):read("*a")))()
D.ATLAS = { asym = {}, sheets = { 0, 0, 32, 32, 8, 0 }, balls = { POKE = 1 }, EMOTES = 1, w = 1, h = 1 }
local drawn = {}
local E = {
  C = { OW_FOLLOWERS_ENABLED = true, OW_FOLLOWERS_BOBBING = true },
  Data = D,
  V = { flags = {}, vars = {}, abilities = {}, maps = {}, mb = {}, songs = {} },
  Player = Pl,
  Collision = { ledgeLanding = function() return nil end, nextElevation = function(_, cur) return cur end, _mapDef = {} },
  FOLLOWER = actor,
  Gfx = { sheetFor = function() return 1, 0 end,
    draw = function(_, frame, flip, _, sx, sy) drawn.frame, drawn.flip, drawn.sx, drawn.sy = frame, flip, sx, sy; return true end },
  Pokemon = { speciesOf = function(m) return m.species end, isEgg = function() return false end },
}
function E.controlsLocked() return false end
function E.party() return { { species = 25, hp = 10 } } end
function E.monInfo(m) return m and m.species, false, false end
function E.mapIndoor() return false end
function E.flagGet() return false end
function E.varGet() return 0 end
function E.weather() return 0 end
function E.random() return 1 end
function E.release() end
function E.canMove() return true end
function E.drawShadow() end
function E.drawGrass() end
function E.queueOverlay() end
function E.followerVisible() return true end
function E.typeId() return false end
function E.behaviorAt() return 0 end
function E.playerCur()
  if Pl.moving then return Pl.targetX, Pl.targetY end
  return Pl.cellX, Pl.cellY
end
function E.playerPrev()
  if Pl.moving then return Pl.prevCellX, Pl.prevCellY end
  return Pl.cellX, Pl.cellY
end
local Fol = assert(loadstring(assert(io.open(uaDir .. "/follower.lua")):read("*a")))()
E.Follower = Fol
Fol.init(E)
local x, z = 40 * 16 + 8, 40 * 16 + 8
local heading = { 1, 0 }
-- the field update: the player (Free Roam's foot body crossing cells),
-- then Untamed Advanced's tick from its wrap, exactly as main.lua wraps it
local function rawFieldUpdate()
  if Pl.moving then Pl.cellX, Pl.cellY, Pl.moving = Pl.targetX, Pl.targetY, false end
  if heading then
    x, z = x + heading[1] * speed, z + heading[2] * speed
    V.followPace, V.followNative = speed, speed
  else
    V.followPace = nil
  end
  local cx, cy = math.floor(x / 16), math.floor(z / 16)
  if cx ~= Pl.cellX or cy ~= Pl.cellY then
    Pl.prevCellX, Pl.prevCellY = Pl.cellX, Pl.cellY
    Pl.targetX, Pl.targetY, Pl.moving = cx, cy, true
  end
  Pl.px, Pl.py = math.floor(x - 8 + 0.5), math.floor(z - 8 + 0.5)
end
E.Field = { update = function(dt)
  rawFieldUpdate(dt)
  Fol.tick()
end }
V.mod = { find = function(_, id) if id == "untamed_advanced" then return { exports = { engine = E } } end end }
V.playerCenter = function() return x, z end
local Follow = V.require("follow")
local finder, rec = Follow.untamedAdvanced()

local DIRS = { up = true, down = true, left = true, right = true }
local function isInt(v) return type(v) == "number" and v == math.floor(v) end
local function dirAt(a) return math.cos(math.rad(a)), math.sin(math.rad(a)) end
local paths = {
  { "straight", function() return 1, 0 end },
  { "45 deg", function() return dirAt(45) end },
  { "30 deg", function() return dirAt(30) end },
  { "160 deg", function() return dirAt(160) end },
  { "circle", function(f) return dirAt(f * 0.8) end },
  { "rev every 40", function(f) return (math.floor(f / 40) % 2 == 0) and 1 or -1, 0 end },
  { "stop and go", function(f) if math.floor(f / 50) % 2 == 0 then return dirAt(20) end return nil end },
}
local total = 0
-- Free Roam's per-frame finder (the Gen 3 arm calls it from Player.update)
for _ = 1, 3 do finder(); E.Field.update(1 / 60) end
for _, path in ipairs(paths) do
  local bad, badWhy, animOff = 0, nil, 0
  local moves, gaps, lastX, lastY, owned = {}, {}, nil, nil, 0
  local rev = {}
  for _, set in pairs(Fol.ANIMS) do for kind, dirs in pairs(set) do for d, a in pairs(dirs) do rev[a] = { kind, d } end end end
  for f = 1, 700 do
    finder()
    local hx, hy = path[2](f)
    if hx then
      local l = math.sqrt(hx * hx + hy * hy)
      heading = { hx / l, hy / l }
    else
      heading = nil
    end
    E.Field.update(1 / 60)
    -- the draw: OwSprites hands the actor its screen spot
    actor.draw(actor, actor.px - 100, actor.py - 70)
    if rec.active then
      owned = owned + 1
      local why
      if not DIRS[actor.facing] then why = "facing " .. tostring(actor.facing) end
      if not (isInt(actor.px) and isInt(actor.py) and isInt(actor.cellX) and isInt(actor.cellY)) then why = "not whole" end
      if not (isInt(actor.targetX) and isInt(actor.targetY)) then why = "no target" end
      if why then bad = bad + 1; badWhy = badWhy or ("f" .. f .. " " .. why) end
      local r = actor.anim and rev[actor.anim]
      local dirName = r and r[2]
      -- (left / right share frames in their tables)
      if r and dirName ~= actor.facing then animOff = animOff + 1 end
      if f > 120 then
        local t = rec.trail
        if lastX then moves[#moves + 1] = math.sqrt((t.fx - lastX) ^ 2 + (t.fz - lastY) ^ 2) end
        lastX, lastY = t.fx, t.fz
        gaps[#gaps + 1] = math.sqrt((t.fx - x) ^ 2 + (t.fz - z) ^ 2)
      end
    end
  end
  local n, sum = 0, 0
  for _, m in ipairs(moves) do if m > 1e-6 then n = n + 1; sum = sum + m end end
  local mean = sum / math.max(1, n)
  local var = 0
  for _, m in ipairs(moves) do if m > 1e-6 then var = var + (m - mean) ^ 2 end end
  local gs = 0
  for _, g in ipairs(gaps) do gs = gs + g end
  total = total + bad + animOff
  print(("RES %-13s %s owned %d wobble %.4f speed %.3f gap %.1f bad %d anim-facing-off %d %s"):format(path[1], mode,
    owned, math.sqrt(var / math.max(1, n)) / math.max(1e-9, mean), mean, gs / math.max(1, #gaps), bad, animOff, badWhy or ""))
end
-- its ball: entering it hands the actor back to that mod
Fol.enterBall(true)
for _ = 1, 3 do finder(); E.Field.update(1 / 60) end
print(("BALL hands it back: ours %s"):format(tostring(rec.active)))
if rec.active then total = total + 1 end
print(("TOTAL bad %d, warnings %d, last draw at %s,%s"):format(total, warns, tostring(drawn.sx), tostring(drawn.sy)))
