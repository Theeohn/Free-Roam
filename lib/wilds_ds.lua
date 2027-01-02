-- FREE ROAM / wilds_ds: Wilds of Hoenn in HeartGold and SoulSilver (1.9.9).
--
-- From 2.5.0 on it runs in these two games itself: it draws the partner and the wild
-- Pokemon, and has the partner's own talk. It reads the field tile by tile, as the game
-- has it. Free Roam keeps the player and the partner off the tiles, so it is told where
-- they really are, through the functions it hands out (exports.enginePatch):
--
--   followerCurrent   the partner's place and whether it walks (or it slides along, its
--                     legs still), on a roof as well, where the game has no partner
--   playerPixel       the player's place
--   followerInFacingCell   who is looked at on a roof
--
-- FLY and RIDE lead the partner's menu, and no wild Pokemon below starts a battle with
-- somebody in the air or on a roof. Without that mod nothing here does anything.

local V = ...
if V.generation == 5 then return V.require("wilds_bw") end

local M = {}
local floor = math.floor
local PREFIX = "free_roam:"
M.LOOK_EVERY = 60         -- frames between two looks for it
M.CONTACTS = { "checkContact", "onPlayerStepped", "onChaserContact", "onPlayerBumped", "meet" }

local arm, found, left
local wait = 0

local function exports()
  local mod = V.mod
  if not (mod and type(mod.find) == "function") then return nil end
  local ok, it = pcall(mod.find, "wilds_of_hoenn")
  local ex = ok and type(it) == "table" and it.exports
  return type(ex) == "table" and type(ex.enginePatch) == "table" and ex.enginePatch.isHg and ex or nil
end

-- the running game's state, or nil
local function state()
  local S = arm and arm.state
  return S and S.game and S.game.player and S.world and S or nil
end
local function aloft(S) return S ~= nil and (S.fly ~= nil or S.perch ~= nil) end

-- the party's own record behind the stand-in it hands around, and its place
function M.record(mon)
  local S = state()
  local EP = found and found.enginePatch
  if not (S and EP and type(EP.partyMons) == "function") then return nil end
  local ok, list = pcall(EP.partyMons)
  if not ok or type(list) ~= "table" then return nil end
  local n = 0
  for slot, own in ipairs(S.game.player.party) do
    if own.species then
      n = n + 1
      if list[n] == mon or own == mon then return own, slot, list[n] end
    end
  end
end

-- Who is out: the one that mod has chosen. nil: that is for the game to say
function M.partner()
  local fi = found and found.followerInteraction
  if type(fi) ~= "table" or type(fi.companionMon) ~= "function" then return nil end
  local ok, mon = pcall(fi.companionMon, fi)
  if ok and mon then return M.record(mon) end
end

local function wrap(t, name, make)
  local before = type(t) == "table" and t[name]
  if type(before) ~= "function" then return end
  local own = rawget(t, name)
  local mine = make(before)
  t[name] = mine
  left[#left + 1] = function() if rawget(t, name) == mine then t[name] = own end end
end

-- the partner on a roof, as the partner on the ground is told
local up
local function mate(S)
  local m, p = S.mate, S.game.player
  if not up or up.of ~= m then up = { of = m, elevation = 0, hidden = false } end
  up._map, up.cellX, up.cellY = p.map, floor(m.x + 0.5), floor(m.z + 0.5)
  up.targetX, up.targetY = up.cellX, up.cellY
  up.px, up.py, up.facing = m.x * 16, m.z * 16, m.dir
  return up
end
local function walk(S, n)
  n.moving = S.moving and true or false
  n.stepFrames = math.max(4, floor((S.stride or 0.27) * 60 + 0.5))
  n.progress = n.moving and floor((S.way or 0) % 1 * n.stepFrames) or 0
  return n
end

local function takeOver(ex)
  local EP = ex.enginePatch
  wrap(EP, "followerCurrent", function(before)
    return function(...)
      local S = state()
      if S and S.perch and not S.fly then
        if S.mate and not S.ride then return walk(S, mate(S)) end
        return nil
      end
      local n = before(...)
      if not (n and S) or S.game.motion then return n end
      local x, z, dir = arm.partnerAt(S.game, S)
      if x then
        n.px, n.py, n.facing = x * 16, z * 16, dir or n.facing
        walk(S, n)
      end
      return n
    end
  end)
  wrap(EP, "playerPixel", function(before)
    return function(...)
      local S = state()
      local at = S and (S.fly or S.perch or not S.game.motion and S.body) or nil
      local p = at and S.game.player
      if at and math.abs(at.x - p.x) <= 1 and math.abs(at.z - p.z) <= 1 then return at.x * 16, at.z * 16 end
      return before(...)
    end
  end)
  wrap(EP, "followerInFacingCell", function(before)
    return function(...)
      local S = state()
      if aloft(S) then return not S.fly and arm.facesMate(S.game, S) and mate(S) or nil end
      return before(...)
    end
  end)
  for _, name in ipairs(M.CONTACTS) do
    wrap(ex.battleTrigger, name, function(before)
      return function(...)
        if aloft(state()) then return nil end
        return before(...)
      end
    end)
  end
  local fi = ex.followerInteraction
  wrap(fi, "rowsFor", function(before)
    return function(self, name)
      local rows = before(self, name)
      if name ~= "main" or type(rows) ~= "table" then return rows end
      local own, slot = M.record(self.mon)
      local S = state()
      if not (own and S) then return rows end
      local out = {}
      for _, row in ipairs(arm.offersOf(S.game, own, slot)) do
        out[#out + 1] = { row[1]:sub(1, 1) .. row[1]:sub(2):lower(), PREFIX .. row[1] }
      end
      for _, row in ipairs(rows) do out[#out + 1] = row end
      return out
    end
  end)
  wrap(fi, "onChoice", function(before)
    return function(self, index)
      local row = self.state == "menu" and self.menuRows and self.menuRows[(tonumber(index) or -1) + 1]
      local what = row and type(row[2]) == "string" and row[2]:match("^" .. PREFIX .. "(.+)$")
      if not what then return before(self, index) end
      local own = M.record(self.mon)
      pcall(self.abort, self)
      -- (the menu is still closing: on the next free frame)
      M.pending = { what = what, mon = own }
    end
  end)
end

-- Its talk, up on a roof: true when that mod has the partner, whatever it says
function M.talk(game)
  local fi = found and found.followerInteraction
  if type(fi) ~= "table" or type(fi.tryStart) ~= "function" then return false end
  local ok, err = pcall(fi.tryStart, fi, game)
  if not ok then V.warnOnce("wilds_ds.talk", err) return false end
  return true
end

function M.active() return found ~= nil end

-- every step of the game
function M.frame(game)
  wait = wait - 1
  if wait <= 0 then
    wait = M.LOOK_EVERY
    local ex = exports()
    if ex ~= found then
      M.release()
      found, left = ex, {}
      if ex then V.try("wilds_ds", takeOver, ex) end
    end
  end
  local todo = M.pending
  if todo and game:roaming() and not game.motion then
    M.pending = nil
    for slot, own in ipairs(game.player.party) do
      if own == todo.mon then
        for _, row in ipairs(arm.offersOf(game, own, slot)) do
          if row[1] == todo.what then row[2]() return end
        end
      end
    end
  end
end

function M.release()
  for i = #(left or {}), 1, -1 do left[i]() end
  found, left, up, M.pending, wait = nil, {}, nil, nil, 0
end

function M.start(a) arm = a end

return M
