-- FREE ROAM / ride: RIDE, riding the Pokemon that follows you (1.2.1).
--
-- Talk to your follower (face it, press A) and, with a follower mod
-- installed, its menu gains a "Ride" row -- and "Fly" above it, when that
-- Pokemon can use FLY. Nothing here needs any of those mods: each is found
-- by its public exports, if it's there, and the rows are added to what it
-- already does.
--
--   Vivid Worlds OG (Gen 1 / 2), Wilds of Hoenn (Gen 3): their own follower
--     menu (Interact / Role / Recall / Cancel) gains the rows at its top.
--   Untamed Advanced (Gen 3): after its own talk, a small menu asks.
--   Untamed Tohjo, and any other follower: after its own text, the same.
--
-- Ride: the player climbs onto its back and walks on it -- the walk itself,
-- every rule the grid has (walls, grass, ledges, trainers), at 5.3 tiles a second,
-- whatever the running shoes say. Drawn as the surf ride is
-- (lib/flight F.drawGroundRide): the Pokemon under the player, walking its
-- own walk, the player seated on its back as drawn by whatever draws the
-- player (Emerald Lens and other player-sprite mods ride along). The
-- follower is out of sight meanwhile: it's under you. B (standing still)
-- gets off; so does a door into a building, the bicycle, Surf, a flight,
-- a blackout or a game loaded. (1.3.0) Caves and Pokemon-friendly buildings
-- (Pokemon Centers, Marts, gatehouses, the Leagues, ...: lib/places) keep
-- you on, through their doors and inside; any other building gets you off
-- at its door, and offers no Ride inside.
--
-- Fly: FLIGHT on that Pokemon (lib/flight), straight away, after the
-- game's own checks (its badge, outdoors).
--
-- Who can be ridden: a Pokemon 3 feet tall or more (lib/size: the game's
-- own Pokedex height, else the national dex's, 1-1034). Fly: the party
-- menu's own FLY rule, 2'06" or taller (lib/flight F.canCarryFly).

local V = ...

local R = {}

R.STEP_FRAMES = 11        -- the grid's step while riding: 60 / 5.3, whole (FREE ROAM off)
R.ASK_WAIT = 40           -- frames after a follower's talk before asking, when no text came
R.ASK_EXPIRE = 900        -- a talk's question waits at most this long (frames)
R.LOOK_EVERY = 120        -- frames between looks for the follower mods' menus

local abs = math.abs

local function F() return V.flight end
-- in the air (a roof, a rock or a clifftop is not: you ride and fly from there)
local function airborne(Fl)
  if type(Fl.airborne) == "function" then return Fl.airborne() end
  return Fl.aloft() == true
end
local function arm() return V.flightArm end

-- ------- who can be ridden ------------------------------------------------------

local function Z() return F() and F().size and F().size() or nil end

-- where the player stands (lib/places): "outdoor" | "cave" | "friendly" |
-- "building"
local Places = nil
function R.place()
  if Places == nil then
    local ok, P = pcall(V.require, "places")
    Places = ok and P or false
    if not ok then V.warnOnce("ride.places", P) end
  end
  if not Places then return "outdoor", nil end
  return Places.here()
end
function R.places() R.place() return Places or nil end

-- its height in whole inches, and where it was read; nil when nothing says
function R.heightIn(mon)
  local z = Z()
  if not z then return nil end
  return z.heightIn(mon)
end

local function isEgg(m) return type(m) ~= "table" or m.isEgg == true or m.egg == true end

-- may the player ride it? true, or false and why ("egg" | "fainted" |
-- "small" | "unknown")
function R.rideable(mon)
  if isEgg(mon) then return false, "egg" end
  if tonumber(mon.hp) and mon.hp <= 0 then return false, "fainted" end
  local z = Z()
  if not z then return false, "unknown" end
  return z.carries(mon, "ride")
end

-- can it carry the player in FLIGHT? FLIGHT on, and the party menu's own
-- FLY rule (lib/flight F.canCarryFly: knows FLY, or a mod grants it and it
-- can learn FLY; 2'06" or taller)
function R.flyable(mon)
  local Fl = F()
  if isEgg(mon) or not (Fl and Fl.enabled() and Fl.canCarryFly) then return false end
  local ok, yes = pcall(Fl.canCarryFly, mon)
  return ok and yes == true
end

-- the rows to offer for `mon`: { label, action }, Fly above Ride
function R.rowsFor(mon)
  local out = {}
  local Fl, A = F(), arm()
  -- (1.4.0: on a roof, a rock or a clifftop too -- not in the air)
  if not (Fl and A) or airborne(Fl) then return out end
  local surfing = A.surfing and select(2, pcall(A.surfing)) == true
  if surfing then return out end
  -- Fly only under the sky; Ride anywhere but a building's inside (a
  -- Pokemon-friendly building's included: lib/places)
  local kind = R.place()
  if kind == "outdoor" and R.flyable(mon) then out[#out + 1] = { "Fly", "fly" } end
  local biking = A.biking and select(2, pcall(A.biking)) == true
  if kind ~= "building" and not biking and not R.riding() and R.rideable(mon) then
    out[#out + 1] = { "Ride", "ride" }
  end
  return out
end

-- ------- the ride ------------------------------------------------------------------

local function RD() return F() and F().groundRide end

function R.riding()
  local rd = RD()
  return rd ~= nil and rd.on == true
end

local function gameOf()
  local A = arm()
  if A and A.game then
    local ok, g = pcall(A.game)
    if ok then return g end
  end
  return nil
end

function R.start(mon)
  local Fl, A, rd = F(), arm(), RD()
  if not (Fl and A and rd) or rd.on then return false end
  local ok, why = R.rideable(mon)
  if not ok then return false, why end
  if R.place() == "building" then return false, "building" end
  local okR, art = pcall(Fl.Mount.resolve, V.generation or 1, gameOf(), mon, nil)
  if not (okR and type(art) == "table") then
    V.warnOnce("ride.art", okR and "no art for the ride" or art)
    return false, "art"
  end
  rd.on, rd.mon, rd.art, rd.geo, rd.clock = true, mon, art, {}, 0
  local okK, key = pcall(A.mapKey)
  rd.mapKey = okK and key or nil
  R.lastX, R.lastZ = nil, nil
  V.try("ride.followers_hide", Fl.hideFollowers)
  if A.takeoffSound then V.try("ride.cry", A.takeoffSound, mon) end
  return true
end

-- off its back: the follower comes back beside the player, where it can
function R.stop(reason)
  local Fl, A, rd = F(), arm(), RD()
  if not (rd and rd.on) then return end
  local sameMap = false
  if A then
    local okK, key = pcall(A.mapKey)
    sameMap = okK and key == rd.mapKey
  end
  rd.on, rd.mon, rd.art, rd.geo = false, nil, nil, {}
  if Fl and not airborne(Fl) then
    if A and A.placeFollowers and sameMap and reason ~= "warp" then
      V.try("ride.followers_place", A.placeFollowers)
    end
    V.try("ride.followers_show", Fl.showFollowers)
  end
end

-- the free walk's pace on its back: 5.3 tiles a second, whatever the run or a
-- speed mod says; `frames` is the step the engine gave (11 while riding)
function R.pace(frames, foot)
  if not R.riding() then return foot end
  local f = tonumber(frames) or 16
  local C = V.require("core")
  return C.RIDE_TILES * f / 60 * C.mountFactor(V.option("truePace", false) == true)
end

-- ------- asking -----------------------------------------------------------------

R.pending = nil           -- a choice made: { mon, action } (done on an idle frame)
R.ask = nil               -- a talk to follow with the question: { mon, t, busy, wait }

function R.request(mon, action)
  R.pending = { mon = mon, action = action }
end

-- the question, as the game's own menu over the field
function R.openAsk(mon)
  local A = arm()
  local rows = R.rowsFor(mon)
  if #rows == 0 or not (A and A.fieldChoice) then return false end
  local labels = {}
  for i, row in ipairs(rows) do labels[i] = row[1] end
  labels[#labels + 1] = "Cancel"
  local ok, opened = pcall(A.fieldChoice, labels, function(i)
    local row = i and rows[i]
    if row then R.request(mon, row[2]) end
  end)
  return ok and opened == true
end

-- after a follower's own talk (Untamed Advanced's, Untamed Tohjo's, any
-- other's): ask once the field is the player's again -- after the talk's
-- text, or after a moment when there was none
function R.afterTalk(mon, wait)
  if type(mon) ~= "table" then return end
  if #R.rowsFor(mon) == 0 then return end
  R.ask = { mon = mon, t = 0, busy = false, wait = wait }
end

local function askFrame()
  local a = R.ask
  if not a then return end
  a.t = a.t + 1
  if a.t > R.ASK_EXPIRE then R.ask = nil return end
  if a.wait then
    local ok, waiting = pcall(a.wait)
    if ok and waiting then a.busy = true return end
  end
  local A = arm()
  local okI, idle = pcall(A.fieldIdle)
  if not (okI and idle) then a.busy = true return end
  if a.busy or a.t > R.ASK_WAIT then
    R.ask = nil
    R.openAsk(a.mon)
  end
end

-- ------- the follower mods ------------------------------------------------------

-- Vivid Worlds OG / Wilds of Hoenn: their follower menu (an instance they
-- export) gains the rows at the top of its main menu; picking one closes
-- their menu and does it
R.MENU_MODS = { "vivid_worlds_og", "wilds_of_hoenn" }
local PREFIX = "free_roam_ride:"
local PAGE = "free_roam_page:"

-- (1.5.0) How many rows the follower menu can show at once. Gold / Silver /
-- Crystal's choice box has no scrolling and grows up from the dialogue box:
-- five rows fill the screen to its top, so FLY and RIDE over the mod's four
-- (Interact, Role, Recall, Cancel) drew the top row above the display.
-- Red / Blue / Yellow's list scrolls itself, and the GBA games' box has room.
R.MENU_CAP = { [2] = 5, [3] = 7 }

-- `rows` split into pages of at most `cap` rows: FLY and RIDE lead the first
-- page; a page that has more after it ends on "MORE" (the font's own
-- more-below arrow), one that has more before it starts on "BACK". Page
-- `n` (0-based) is clamped. Returns the rows to show and the page used.
function R.pageRows(rows, cap, n)
  if not cap or #rows <= cap then return rows, 0 end
  local pages, i = {}, 1
  while i <= #rows do
    local first = (#pages == 0)
    local room = cap - (first and 0 or 1)           -- (a BACK row on every page after the first)
    if #rows - i + 1 > room then room = room - 1 end -- (a MORE row where more follows)
    local page = {}
    for k = i, math.min(#rows, i + room - 1) do page[#page + 1] = rows[k] end
    pages[#pages + 1] = page
    i = i + room
  end
  n = math.max(0, math.min(#pages - 1, tonumber(n) or 0))
  local out = {}
  if n > 0 then out[#out + 1] = { "BACK", PAGE .. "prev" } end
  for _, row in ipairs(pages[n + 1]) do out[#out + 1] = row end
  if n < #pages - 1 then out[#out + 1] = { "\226\150\188 MORE", PAGE .. "next" } end   -- (the font's down arrow)
  return out, n
end

function R.wrapMenu(fi)
  if type(fi) ~= "table" or rawget(fi, "_frRide") then return false end
  local baseRows, baseChoice = fi.rowsFor, fi.onChoice
  if type(baseRows) ~= "function" or type(baseChoice) ~= "function" then return false end
  rawset(fi, "rowsFor", function(self, name)
    local rows = baseRows(self, name)
    if name ~= "main" or type(rows) ~= "table" then return rows end
    local okE, extra = pcall(R.rowsFor, self.mon)
    if not okE or #extra == 0 then return rows end
    local out = {}
    for _, row in ipairs(extra) do out[#out + 1] = { row[1], PREFIX .. row[2] } end
    for _, row in ipairs(rows) do out[#out + 1] = row end
    -- a fresh talk starts on the first page; coming back from a sub menu
    -- (or turning a page) keeps the one it was on
    if self.menuRows == nil then self._frPage = 0 end
    local paged, page = R.pageRows(out, R.MENU_CAP[V.generation or 1], self._frPage)
    self._frPage = page
    return paged
  end)
  rawset(fi, "onChoice", function(self, index)
    local row = self.state == "menu" and self.menuRows and self.menuRows[(tonumber(index) or -1) + 1]
    local action = row and row[2]
    if type(action) == "string" and action:sub(1, #PAGE) == PAGE then
      -- turn the page: the same menu again, from the next tick (as Back does)
      local step = action:sub(#PAGE + 1) == "next" and 1 or -1
      self._frPage = math.max(0, (self._frPage or 0) + step)
      self.pendingMenu = "main"
      return
    end
    if type(action) == "string" and action:sub(1, #PREFIX) == PREFIX then
      local mon = self.mon
      pcall(self.abort, self)
      R.request(mon, action:sub(#PREFIX + 1))
      return
    end
    return baseChoice(self, index)
  end)
  rawset(fi, "_frRide", true)
  return true
end

-- Untamed Advanced: its A press on the follower runs Follower.talk(); once
-- the talk is over, the question
function R.wrapUntamedAdvanced(E)
  local Fo = type(E) == "table" and E.Follower
  if type(Fo) ~= "table" or type(Fo.talk) ~= "function" or rawget(Fo, "_frRide") then return false end
  local base = Fo.talk
  Fo.talk = function(...)
    local r = base(...)
    if r ~= false then
      local Fl = F()
      local mon = Fl and Fl.followerMon and Fl.followerMon() or nil
      local talking = type(Fo.talking) == "function" and Fo.talking or nil
      V.try("ride.ask_ua", R.afterTalk, mon, talking)
    end
    return r
  end
  rawset(Fo, "_frRide", true)
  return true
end

local found = { menu = false, ua = false }
local lookAgain = 0
function R.lookForMods()
  lookAgain = lookAgain - 1
  if lookAgain > 0 then return end
  lookAgain = R.LOOK_EVERY
  local Mount = F() and F().Mount
  if not Mount then return end
  for _, id in ipairs(R.MENU_MODS) do
    local m = Mount.find(id)
    local fi = m and m.exports.followerInteraction
    if type(fi) == "table" then
      if rawget(fi, "_frRide") or R.wrapMenu(fi) then found.menu = true end
    end
  end
  local ua = Mount.find("untamed_advanced")
  local E = ua and ua.exports.engine
  if type(E) == "table" and type(E.Follower) == "table" then
    if rawget(E.Follower, "_frRide") or R.wrapUntamedAdvanced(E) then found.ua = true end
  end
end

-- world.interacted on a follower's cell (Untamed Tohjo's, any follower mod's
-- without a menu of its own): the question after its own text
function R.interacted(ev)
  if type(ev) ~= "table" or found.menu or found.ua then return end
  local A, Fl = arm(), F()
  if not (A and Fl and A.followers) then return end
  local x, y = tonumber(ev.x), tonumber(ev.y)
  if not (x and y) then return end
  local okF, list = pcall(A.followers)
  if not okF or type(list) ~= "table" then return end
  for _, npc in ipairs(list) do
    if type(npc) == "table" and npc.cellX == x and npc.cellY == y then
      R.afterTalk(Fl.followerMon(), nil)
      return
    end
  end
end

-- ------- every frame ----------------------------------------------------------

local function pressed(input, key)
  return type(input) == "table" and type(input.wasPressed) == "function" and input:wasPressed(key) == true
end

function R.frame(input)
  local Fl, A = F(), arm()
  if not (Fl and A) then return end
  V.try("ride.look", R.lookForMods)
  askFrame()

  -- a choice to carry out, on the first idle frame (never from inside the
  -- menu's own input handling)
  local p = R.pending
  if p then
    local okI, idle = pcall(A.fieldIdle)
    if okI and idle then
      R.pending = nil
      if p.action == "ride" then
        V.try("ride.start", R.start, p.mon)
      elseif p.action == "fly" then
        R.stop("fly")
        V.try("ride.fly", Fl.flyFrom, gameOf(), p.mon)
      end
    end
  end

  if not R.riding() then R.mapNow = nil return end
  -- off its back: taking off, the water, the bicycle, the game's own FLY
  if airborne(Fl) then R.stop("fly") return end
  if A.flyDeparting and select(2, pcall(A.flyDeparting)) == true then R.stop("fly") return end
  -- a new map: through a door into a building (not a Pokemon-friendly one)
  -- gets you off; caves, the outdoors and friendly buildings keep you on
  local kind, key = R.place()
  if key ~= R.mapNow then
    R.mapNow = key
    if kind == "building" then R.stop("warp") return end
  end
  if A.surfing and select(2, pcall(A.surfing)) == true then R.stop("surf") return end
  if A.biking and select(2, pcall(A.biking)) == true then R.stop("bike") return end
  -- its walk while the player moves
  local rd = RD()
  local okC, x, z = pcall(A.center)
  local moved = false
  if okC and x then
    moved = R.lastX ~= nil and (abs(x - R.lastX) > 0.01 or abs(z - R.lastZ) > 0.01)
    R.lastX, R.lastZ = x, z
  end
  if moved then rd.clock = rd.clock + 1 end
  if rd.art and rd.art.tick then
    local ok, err = pcall(rd.art.tick, rd.art, moved and rd.clock or 0)
    if not ok then V.warnOnce("ride.tick", err); rd.art = nil end
  end
  Fl.keepHidden()
  -- B, standing still: off its back
  if pressed(input, "b") and not moved then
    local okI, idle = pcall(A.fieldIdle)
    if okI and idle then R.stop("dismount") end
  end
end

-- ------- install ------------------------------------------------------------------

function R.install()
  local mod = V.mod
  V.ridePace = R.pace
  V.riding = R.riding
  -- the grid's own step, while riding (FREE ROAM off, or a step the engine
  -- takes itself): 11 frames, the bicycle and the water excepted
  if mod and mod.hooks and type(mod.hooks.wrap) == "function" then
    pcall(mod.hooks.wrap, mod.hooks, "movement.speed", function(nxt, frames, ctx, ...)
      local f = nxt(frames, ctx, ...)
      if R.riding() and not (type(ctx) == "table" and (ctx.onBike or ctx.surfing or ctx.underwater)) then
        return R.STEP_FRAMES
      end
      return f
    end, 100)
  end
  local events = mod and mod.events
  if type(events) == "table" and type(events.on) == "function" then
    pcall(events.on, events, "world.interacted", function(ev) V.try("ride.interacted", R.interacted, ev) end)
    for _, name in ipairs({ "world.blacked_out", "save.loaded", "save.created" }) do
      pcall(events.on, events, name, function()
        R.pending, R.ask = nil, nil
        R.stop("warp")
      end)
    end
  end
end

-- (tests)
function R._reset()
  R.pending, R.ask, R.lastX, R.lastZ = nil, nil, nil, nil
  found.menu, found.ua, lookAgain = false, false, 0
  local rd = RD()
  if rd then rd.on, rd.mon, rd.art, rd.geo, rd.clock = false, nil, nil, {}, 0 end
end
R._found = found

return R
