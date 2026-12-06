-- Differential dump: loads one Free Roam version's lib/ files with a stub
-- namespace and prints the result of a large, deterministic sweep through
-- every pure piece of the movement. Run it on two versions and diff.
--   luajit dump.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1], "mod dir")
local opts = { enabled = true, analog = true, diagonals = true, touchpad = "default", truePace = false }
local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
            warnOnce = function() end, warn = function() end }
V.try = function(_, fn, ...) local ok, a, b, c = pcall(fn, ...); if ok then return a, b, c end end
local function load(name)
  local f = assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a")
  return assert(loadstring(f, name))(V)
end
local C = load("core"); V.core = C
local out = {}
local function emit(...)
  local t = { ... }
  for i = 1, select("#", ...) do t[i] = type(t[i]) == "number" and ("%.12g"):format(t[i]) or tostring(t[i]) end
  out[#out + 1] = table.concat(t, " ")
end

-- headings from keys, every combination, diagonals on/off, each facing
local keys = { "up", "down", "left", "right" }
for mask = 0, 15 do
  local held = {}
  for i = 1, 4 do if bit.band(mask, bit.lshift(1, i - 1)) ~= 0 then held[keys[i]] = true end end
  local input = { isDown = function(_, k) return held[k] == true end }
  for _, diag in ipairs({ true, false }) do
    for _, f in ipairs({ "up", "down", "left", "right" }) do
      emit("key", mask, diag, f, C.keyHeading(input, diag, f))
      emit("head", mask, diag, f, C.heading(input, { analog = true, diagonals = diag, facing = f }))
    end
  end
end
-- the stick, a full sweep of angles and deflections
for a = 0, 359, 3 do
  for _, m in ipairs({ 0.1, 0.3, 0.7, 1 }) do
    local r = math.rad(a)
    local input = { stickAxis = { x = math.cos(r) * m, y = math.sin(r) * m },
                    isDown = function() return false end }
    emit("stick", a, m, C.stickHeading(input))
    emit("headS", a, m, C.heading(input, { analog = true }))
    emit("headSoff", a, m, C.heading(input, { analog = false }))
    local hx, hy = math.cos(r), math.sin(r)
    for _, cur in ipairs({ "up", "down", "left", "right" }) do
      emit("quant", a, cur, C.quantise(hx, hy, cur))
    end
    emit("card", a, C.cardinal(hx, hy))
    emit("anim", a, C.animRate(hx, hy))
  end
end
-- slides against a checkerboard of walls, both axes, many starts and speeds
local function blocked(cx, cz) return ((cx + cz) % 3 == 0) and "tile" or nil end
for x = 20, 60, 1.7 do
  for z = 20, 60, 2.3 do
    for _, d in ipairs({ -2, -1, -0.71, -0.33, 0, 0.33, 0.71, 1, 2 }) do
      emit("sx", x, z, d, C.slideX(x, z, d, C.RADIUS, blocked))
      emit("sz", x, z, d, C.slideZ(x, z, d, C.RADIUS, blocked))
    end
  end
end
for _, f in ipairs({ nil, 0, 1, 4, 8, 9, 12, 16, 24, "x" }) do
  emit("pace", tostring(f), C.pace(f), C.slowFrames(f))
end
for _, on in ipairs({ true, false }) do for _, foot in ipairs({ true, false }) do
  for _, fr in ipairs({ 4, 8, 9, 12, 16, 24, "x" }) do
    emit("foot", on, foot, fr, C.footFactor(on, foot, tonumber(fr))) end end end
-- TRUE PACE accumulation over many frames stays on whole pixels
local acc = 40
for i = 1, 300 do acc = C.tidy(acc + C.TRUE_PACE); emit("tidy", i, acc) end
-- the stepper over long runs of several headings
for _, a in ipairs({ 0, 10, 26.57, 30, 45, 60, 63.43, 100, 135, 200, 315 }) do
  local st = C.newStepper()
  local r = math.rad(a)
  local seq = {}
  for _ = 1, 64 do seq[#seq + 1] = st.choose(math.cos(r), math.sin(r)) or "-" end
  emit("step", a, table.concat(seq, ","))
end
if C.newLegThinner and C.slowFrames then
-- leg thinner
local thin = C.newLegThinner()
local npc = { animClock = 0 }
thin(npc, true)
for i = 1, 60 do npc.animClock = npc.animClock + 1; thin(npc, i % 7 ~= 0); emit("legs", i, npc.animClock) end
-- the follower's step length during its own update, and after
local p = { stepFramesCur = 8, stepFrames = 16 }
local seen
local wrapped = C.paceFollowerUpdate(function(a, b)
  seen = p.stepFramesCur .. "/" .. p.stepFrames
  if a == "boom" then error("boom") end
  return a, b, nil, "x"
end, { "stepFramesCur", "stepFrames" }, function(_, a) return a ~= "off" end,
  function() return p end)
for _, a in ipairs({ "on", "off", "on" }) do
  local r = { wrapped(a, 7) }
  emit("follow", a, seen, p.stepFramesCur, p.stepFrames, r[1], r[2], r[4])
end
local okB, errB = pcall(wrapped, "boom")
emit("followErr", okB, tostring(errB):match("boom") ~= nil, p.stepFramesCur, p.stepFrames)
end

-- the follower's step length (0.5.24+), over positions, headings and speeds
if C.followerFrames and C.paceFollowerUpdate then
  for _, sp in ipairs({ 4 / 7, 8 / 7, 1, 2 }) do
    for a = 0, 355, 5 do
      local dx, dz = math.cos(math.rad(a)) * sp, math.sin(math.rad(a)) * sp
      for x = 3, 29, 6.5 do emit("ff", sp, a, x, C.followerFrames(x, x * 0.7 + 2, dx, dz)) end
    end
  end
  emit("ffstill", C.followerFrames(8, 8, 0, 0))
  local hint = C.newFollowHint()
  local p = { stepFramesCur = 16, stepFrames = 16 }
  local seen
  local wrapped = C.paceFollowerUpdate(function(a) seen = p.stepFramesCur .. "/" .. p.stepFrames
    if a == "boom" then error("boom") end return a, nil, "c" end, { "stepFramesCur", "stepFrames" }, hint,
    function() return p end)
  C.setFollowHint(hint, 8, 8, 4 / 7, 0)
  local r = { wrapped("x") }
  emit("fw", seen, p.stepFramesCur, p.stepFrames, r[1], r[3], hint.fresh)
  seen = nil; wrapped("y"); emit("fwstale", tostring(seen), p.stepFrames)
  C.setFollowHint(hint, 8, 8, 4 / 7, 0)
  local okB = pcall(wrapped, "boom"); emit("fwerr", okB, p.stepFramesCur, p.stepFrames)
end

-- the governor's step timing (0.5.24 rebuilt): every heading, speed, travel
if C.followerStepFrames then
  for _, sp in ipairs({ 16 / 27, 2 / 3 * 2, 1, 2 }) do
    for a = 0, 355, 15 do
      local h = C.newFollowHint()
      C.setFollowHint(h, 23.4, 41.7, math.cos(math.rad(a)) * sp, math.sin(math.rad(a)) * sp)
      for _, tr in ipairs({ { 16, 1, false }, { 16, 2, false }, { 22.6, 1, true }, { 32, 1, true } }) do
        emit("gsf", sp, a, tr[1], tr[2], tostring(tr[3]), C.followerStepFrames(h, tr[1], tr[2], tr[3], true),
          C.followerStepFrames(h, tr[1], tr[2], tr[3], false))
      end
    end
  end
end

-- touch: every mode over a sweep of finger positions
local T = load("touch")
for _, mode in ipairs({ "default", "diagonal", "360" }) do
  opts.touchpad = mode
  for a = 0, 359, 5 do
    for _, rr in ipairs({ 5, 20, 60 }) do
      T._set(math.cos(math.rad(a)) * rr, math.sin(math.rad(a)) * rr, 100)
      emit("touch", mode, a, rr, T.heading())
    end
  end
  T._set(nil)
  emit("touchNone", mode, T.heading())
end

for _, l in ipairs(out) do print(l) end
