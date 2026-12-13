-- Shared harness for the FLIGHT suites: a V shim loading the real Free Roam
-- libs, a mod handle that records hooks/events, a recording love.graphics,
-- and a tiny assertion counter.
local H = {}

H.passed, H.failed = 0, 0
function H.check(cond, label, extra)
  if cond then
    H.passed = H.passed + 1
  else
    H.failed = H.failed + 1
    print("  FAIL " .. label .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  end
end
function H.near(a, b, eps) return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6) end
function H.report(name)
  print(("%s: %d passed, %d failed"):format(name, H.passed, H.failed))
  if H.failed > 0 then os.exit(1) end
end

-- recording graphics layered on the engine's love stub
function H.recordGraphics()
  local G = love.graphics
  local log = {}
  H.glog = log
  local tx, ty, sx, sy = 0, 0, 1, 1
  local stack = {}
  local scissor = nil
  local origPush, origPop = G.push, G.pop
  G.push = function(...) stack[#stack + 1] = { tx, ty, sx, sy }; if origPush then pcall(origPush, ...) end end
  G.pop = function(...)
    local t = table.remove(stack)
    if t then tx, ty, sx, sy = t[1], t[2], t[3], t[4] end
    if origPop then pcall(origPop, ...) end
  end
  G.translate = function(x, y) tx, ty = tx + x * sx, ty + y * sy end
  G.scale = function(a, b) sx, sy = sx * a, sy * (b or a) end
  G.origin = function() tx, ty, sx, sy = 0, 0, 1, 1 end
  G.transformPoint = function(x, y) return tx + x * sx, ty + y * sy end
  G.getScissor = function() if scissor then return scissor[1], scissor[2], scissor[3], scissor[4] end end
  G.setScissor = function(x, y, w, h)
    if x == nil then scissor = nil else scissor = { x, y, w, h } end
    log[#log + 1] = { op = "setScissor", rect = scissor }
  end
  G.intersectScissor = function(x, y, w, h)
    scissor = { x, y, w, h }
    log[#log + 1] = { op = "intersectScissor", rect = scissor }
  end
  G.ellipse = function(_, x, y, rx, ry) log[#log + 1] = { op = "ellipse", x = tx + x * sx, y = ty + y * sy, rx = rx, ry = ry } end
  G.getColor = function() return 1, 1, 1, 1 end
  G.setColor = function() end
  G.draw = function(_, a, b, c)
    local x, y = a, b
    if type(a) == "table" or type(a) == "userdata" then x, y = b, c end
    log[#log + 1] = { op = "draw", x = tx + (x or 0) * sx, y = ty + (y or 0) * sy, sx = sx }
  end
  H.scissorNow = function() return scissor end
  H.depth = function() return #stack end
  return log
end

-- a mod handle: options, find, hooks, events -- recorded
function H.newMod(id, opts, others)
  local mod = { id = id or "Free-Roam", exports = {}, hookFns = {}, eventFns = {}, emitted = {} }
  mod.options = { get = function(_, k) return opts[k] end }
  mod.find = function(a, b)
    local other = b == nil and a or b
    return others and others[other] or nil
  end
  -- (wrap hands back the remover, as the engine's Hooks:wrap does)
  mod.hooks = { wrap = function(_, name, fn)
    mod.hookFns[name] = fn
    return function() if mod.hookFns[name] == fn then mod.hookFns[name] = nil end end
  end }
  mod.events = {
    on = function(_, name, fn) mod.eventFns[name] = fn end,
    emit = function(_, name, payload) mod.emitted[#mod.emitted + 1] = { name = name, payload = payload } end,
  }
  mod.log = { warn = function() end, info = function() end, error = function() end }
  return mod
end

-- a Recomp Achievements provider handle that records what it is told
-- (lib/achievements, 1.2.0)
function H.achHandle()
  local h = { unlocks = {}, progress = {}, order = {} }
  function h:unlock(id)
    if self.unlocks[id] then return nil, "already_unlocked" end
    self.unlocks[id] = true
    self.order[#self.order + 1] = id
    return true
  end
  function h:setProgress(id, n) self.progress[id] = n; return true end
  function h:addProgress(id, n) self.progress[id] = (self.progress[id] or 0) + (n or 1); return true end
  function h:isUnlocked(id) return self.unlocks[id] == true end
  return h
end

function H.newV(dir, mod, opts, gen)
  local warns = {}
  local V = { mod = mod, generation = gen }
  V.option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end
  V.warn = function(l, e) warns[#warns + 1] = tostring(l) .. ": " .. tostring(e); print("  WARN", l, e) end
  V.warnOnce = V.warn
  V.try = function(l, fn, ...)
    local ok, a, b, c = pcall(fn, ...)
    if not ok then V.warn(l, a); return nil end
    return a, b, c
  end
  local modules = {}
  V.require = function(name)
    if modules[name] then return modules[name] end
    local m = assert(loadstring(assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a"), "=" .. name))(V)
    -- (1.4.0: only a follower mod's art carries you; these tests have none
    -- installed, so the party icons stand in for one, as they did before)
    if name == "mount" and not opts.realMounts and m.ORDER and m.SOURCES then
      for g, list in pairs(m.ORDER) do
        list[#list + 1] = m.SOURCES["iconGen" .. g]
      end
    end
    modules[name] = m
    return m
  end
  V.warnings = warns
  V.core = V.require("core")
  V.subpixel = { x = 0, y = 0 }
  return V
end

-- an input whose held keys and presses the test sets
function H.newInput()
  local inp = { held = {}, pressedNow = {} }
  function inp:isDown(k) return self.held[k] == true end
  function inp:wasPressed(k) return self.pressedNow[k] == true end
  function inp:clearPresses() self.pressedNow = {} end
  return inp
end

return H
