-- FREE ROAM / achievements: Free Roam's own achievements (1.2.0), through
-- Recomp Achievements' provider API (github.com/ElvieBlooms/recomp_achievements,
-- docs/PROVIDER_API.md).
--
-- Recomp Achievements is optional: without it this module does nothing at
-- all. With it, Free Roam connects as a provider (its own tab, FREE ROAM),
-- registers its list on every boot and reports what happens in the overworld:
-- landings (lib/flight tells this module directly, as it emits its events),
-- each airborne frame with the world idle (airTick), and every overworld
-- frame (frame, from each arm's seam, with the pad). Everything it needs to
-- remember between sessions -- the roofs landed on, the towns flown to -- is
-- kept in Free Roam's own save bucket (mod.save), so it rewinds and travels
-- with the save; unlocks and progress are kept by Recomp Achievements.
--
-- Map names are compared generation-neutrally (V.ach.norm): upper case, the
-- MAP_ and two-letter version prefixes dropped, letters and digits only --
-- SAFFRON_CITY, GoldenrodCity, MAP_RUSTBORO_CITY and FR_PALLET_TOWN all
-- read the same way on every arm.

local V = ...

local M = {}
local floor, abs = math.floor, math.abs
local CELL = 16

local function arm() return V.flightArm end
local function F() return V.flight end

-- ------- names -------------------------------------------------------------

local PREFIX = { FR = true, LG = true, RS = true, EM = true, RU = true, SA = true }
local normCache = {}
-- (asked every frame with the same few map ids: worked out once per id, so
-- no string is built on a frame)
function M.norm(id)
  if id == nil then return nil end
  local hit = normCache[id]
  if hit then return hit end
  local s = tostring(id):upper()
  s = s:gsub("^MAP_", "")
  local p, rest = s:match("^(%u%u)_(.+)$")
  if p and PREFIX[p] then s = rest end
  s = s:gsub("[^%w]", "")
  normCache[id] = s
  return s
end

-- the running version ("red" .. "leafgreen"), and its family:
-- gen1 (Red / Blue / Yellow), gen2 (Gold / Silver / Crystal),
-- frlg (FireRed / LeafGreen), rse (Ruby / Sapphire / Emerald), hgss
-- (HeartGold / SoulSilver) or bw (Black / White)
function M.version()
  local ok, GV = pcall(require, "src.core.GameVersion")
  if ok and type(GV) == "table" and type(GV.get) == "function" then
    local okG, id = pcall(GV.get)
    if okG and type(id) == "string" then return id:lower() end
  end
  return nil
end
local familyCache = nil
function M.family()
  if M.familyOverride then return M.familyOverride end
  if familyCache then return familyCache end
  local g = V.generation
  local fam
  if g == 1 then fam = "gen1"
  elseif g == 2 then fam = "gen2"
  elseif g == 4 then fam = "hgss"
  elseif g == 5 then fam = "bw"
  else
    local v = M.version()
    -- (no version read yet: asked again next time, never cached as a guess)
    if v == nil then return "rse" end
    fam = (v == "firered" or v == "leafgreen") and "frlg" or "rse"
  end
  familyCache = fam
  return fam
end

-- ------- per-game data -------------------------------------------------------

-- Absolute Peak: the cells that count (map cells, x0..x1 by y0..y1)
M.PEAK = {
  gen1 = { map = "SAFFRONCITY", x0 = 16, x1 = 23, y0 = 10, y1 = 11, name = "Silph Co. Tower" },
  gen2 = { map = "GOLDENRODCITY", x0 = 4, x1 = 5, y0 = 4, y1 = 4, name = "Goldenrod Radio Tower" },
  -- (row 16 over the dome is walkable street, drawn behind the building)
  frlg = { map = "SAFFRONCITY", x0 = 32, x1 = 34, y0 = 17, y1 = 20, name = "Silph Co. Tower" },
  rse = { map = "RUSTBOROCITY", x0 = 10, x1 = 13, y0 = 7, y1 = 9, name = "Devon Corp Tower" },
}

-- the towns of each region (Town Map Tourist: every one; Sightseer: every
-- one of a region, the first region's count shown as progress)
M.REGIONS = {
  gen1 = {
    { id = "kanto", towns = { "PALLETTOWN", "VIRIDIANCITY", "PEWTERCITY", "CERULEANCITY", "LAVENDERTOWN",
      "VERMILIONCITY", "CELADONCITY", "FUCHSIACITY", "CINNABARISLAND", "SAFFRONCITY", "INDIGOPLATEAU" } },
  },
  gen2 = {
    { id = "johto", towns = { "NEWBARKTOWN", "CHERRYGROVECITY", "VIOLETCITY", "AZALEATOWN", "GOLDENRODCITY",
      "ECRUTEAKCITY", "OLIVINECITY", "CIANWOODCITY", "MAHOGANYTOWN", "BLACKTHORNCITY" } },
    { id = "kanto", towns = { "PALLETTOWN", "VIRIDIANCITY", "PEWTERCITY", "CERULEANCITY", "VERMILIONCITY",
      "LAVENDERTOWN", "CELADONCITY", "SAFFRONCITY", "FUCHSIACITY", "CINNABARISLAND" } },
  },
  frlg = {
    { id = "kanto", towns = { "PALLETTOWN", "VIRIDIANCITY", "PEWTERCITY", "CERULEANCITY", "LAVENDERTOWN",
      "VERMILIONCITY", "CELADONCITY", "FUCHSIACITY", "CINNABARISLAND", "SAFFRONCITY", "INDIGOPLATEAUEXTERIOR" } },
    { id = "sevii", towns = { "ONEISLAND", "TWOISLAND", "THREEISLAND", "FOURISLAND", "FIVEISLAND",
      "SIXISLAND", "SEVENISLAND" } },
  },
  -- (1.9.91: lib/ach_ds has the numbers of these maps)
  bw = {
    { id = "unova", towns = { "NUVEMATOWN", "ACCUMULATOWN", "STRIATONCITY", "NACRENECITY", "CASTELIACITY", "NIMBASACITY",
      "DRIFTVEILCITY", "MISTRALTONCITY", "ICIRRUSCITY", "OPELUCIDCITY", "LACUNOSATOWN", "UNDELLATOWN", "BLACKORWHITE" } },
  },
  rse = {
    { id = "hoenn", towns = { "LITTLEROOTTOWN", "OLDALETOWN", "PETALBURGCITY", "RUSTBOROCITY", "DEWFORDTOWN",
      "SLATEPORTCITY", "MAUVILLECITY", "VERDANTURFTOWN", "FALLARBORTOWN", "LAVARIDGETOWN", "FORTREECITY",
      "LILYCOVECITY", "MOSSDEEPCITY", "SOOTOPOLISCITY", "PACIFIDLOGTOWN", "EVERGRANDECITY" } },
  },
}

M.REGIONS.hgss = M.REGIONS.gen2

-- every town of a family's game: a set, and its size (built once a family)
local townsCache = {}
function M.allTowns(fam)
  local hit = townsCache[fam]
  if hit then return hit.set, hit.n end
  local out, n = {}, 0
  for _, r in ipairs(M.REGIONS[fam] or {}) do
    for _, t in ipairs(r.towns) do
      if not out[t] then out[t] = true; n = n + 1 end
    end
  end
  townsCache[fam] = { set = out, n = n }
  return out, n
end

-- a Safari Zone area you can fly over (not its rest houses); once per map id
local safariCache = {}
function M.isSafari(key)
  if key == nil then return false end
  local hit = safariCache[key]
  if hit ~= nil then return hit end
  local k = M.norm(key) or ""
  hit = k:sub(1, 10) == "SAFARIZONE" and not k:find("HOUSE", 1, true)
    and not k:find("ENTRANCE", 1, true) and not k:find("OFFICE", 1, true) and not k:find("GATE", 1, true)
  safariCache[key] = hit
  return hit
end

M.PROVIDER = "free-roam"             -- our id with Recomp Achievements (never change it)
M.VERSION = "1.9.99"
M.NICE_VIEW_FRAMES = 5 * 60 * 60     -- five minutes of flight
M.SAFARI_CELLS = 60                   -- cells flown over the Safari Zone, one flight
M.AROUND_FRAMES = 5 * 60              -- "around": five seconds aloft / afloat
M.BALANCE_CELLS = 10                  -- buoy cells walked along in one stay
M.ROOF_FILL = 800                     -- cells a roof's flood fill reads at most
M.ROOF_KEEP = 60                      -- distinct roofs remembered at most

local GSC = { "gold", "silver", "crystal" }
local GBA = { "ruby", "sapphire", "emerald", "firered", "leafgreen" }
local RSE = { "ruby", "sapphire", "emerald" }

-- the list, for the running game
function M.definitions(fam)
  fam = fam or M.family()
  local peak = M.PEAK[fam] or M.PEAK.gen1
  local _, nTowns = M.allTowns(fam)
  local main = (M.REGIONS[fam] or {})[1]
  local nMain = main and #main.towns or 1
  if fam == "hgss" or fam == "bw" then return V.require("ach_ds").definitions(fam, nTowns, nMain) end
  local auraGames = {}
  for _, g in ipairs(GSC) do auraGames[#auraGames + 1] = g end
  for _, g in ipairs(RSE) do auraGames[#auraGames + 1] = g end
  local list = {
    { id = "absolute_peak", title = "Absolute Peak", points = 25,
      description = "Land on the " .. peak.name .. "." },
    { id = "get_down", title = "Get Down From There!", points = 5,
      description = "Land on a building's rooftop." },
    { id = "rooftop_regular", title = "Rooftop Regular", points = 10, goal = 25, unit = "ROOFS",
      description = "Land on 25 different roofs in one game." },
    { id = "masked_menace", title = "Masked Menace", points = 25, goal = 50, unit = "ROOFS",
      description = "Land on 50 different roofs in one game." },
    { id = "stay_up_there", title = "Fine, Stay Up There", points = 5,
      description = "Save on a roof, rock or other overworld geometry." },
    { id = "splashdown", title = "Splashdown", points = 10,
      description = "Land on open water from a flight and surf on your Pokémon's back." },
    { id = "nice_view", title = "Nice View Up Here", points = 15,
      description = "Fly for 5 minutes without landing once." },
    { id = "tourist_trap", title = "Tourist Trap", points = 10, games = GBA,
      description = "Fly over the Safari Zone without landing." },
    { id = "town_map_tourist", title = "Town Map Tourist", points = 25, goal = nTowns, unit = "TOWNS",
      description = "Fly to every town using the MAP flight." },
    { id = "sightseer", title = "Sightseer", points = 25, goal = nMain, unit = "TOWNS",
      description = "Fly around in every town in one region." },
    { id = "they_can_fly", title = "They Can Fly Now?", points = 10,
      description = "Fly around with a Pokémon that can't normally learn Fly. (FLIGHT mode)" },
    { id = "they_can_swim", title = "They Can Swim Now?", points = 10,
      description = "Surf around using a Pokémon that can't normally learn it." },
    { id = "slow_and_steady", title = "Slow and Steady", points = 10, goal = 10, unit = "MIN",
      description = "Play for 10 minutes with True Pace enabled." },
    { id = "perfect_balance", title = "Perfect Balance", points = 10, games = GSC,
      description = "Walk along the four stone paths in the water." },
    { id = "aura_farming", title = "Aura Farming", points = 10, games = auraGames,
      description = "Land on top of a single rock out at sea." },
    { id = "forbidden_zone", title = "The Forbidden Zone", points = 15,
      description = "Fly and surf within a typically out-of-bounds area." },
    { id = "time_traveler", title = "Time Traveler?", points = 10, games = GSC,
      description = "Land on the shrine in Ilex Forest." },
    { id = "a_whole_new_world", title = "A Whole New World", points = 10, games = GSC,
      description = "Fly between Johto and Kanto over the mountains that part them." },
  }
  -- (1.3.0) the riding achievements (lib/ach_ride)
  local RA = M.ride()
  if RA then
    for _, d in ipairs(RA.definitions(fam)) do list[#list + 1] = d end
  end
  return list
end

-- the riding achievements' module, loaded on first use
local rideMod = nil
function M.ride()
  if rideMod == nil then
    local ok, RA = pcall(V.require, "ach_ride")
    rideMod = ok and RA or false
    if ok then RA.bind(M) else V.warnOnce("ach.ride", RA) end
  end
  return rideMod or nil
end

-- ------- the framework -------------------------------------------------------

local H = nil            -- our provider handle
local api = nil          -- Recomp Achievements' exports
local lookAgain = 0

local function find()
  local mod = V.mod
  if not (mod and type(mod.find) == "function") then return nil end
  local ok, found = pcall(mod.find, "recomp_achievements")
  if not (ok and type(found) == "table" and type(found.exports) == "table") then
    ok, found = pcall(mod.find, mod, "recomp_achievements")
  end
  if ok and type(found) == "table" and type(found.exports) == "table" then return found.exports end
  return nil
end

function M.connect()
  if H then return H end
  local ach = find()
  if not ach then return nil end
  local major = tonumber(tostring(ach.apiVersion or ""):match("^(%d+)"))
  if major ~= 1 or type(ach.connect) ~= "function" then
    V.warnOnce("ach.api", "Recomp Achievements API " .. tostring(ach.apiVersion) .. " not supported")
    return nil
  end
  -- (a provider id is lower case: Free Roam's mod id, "Free-Roam", lowered;
  -- its records are kept as mod:free-roam:<id>)
  local info = { name = "Free Roam", version = M.VERSION, tab = "FREE ROAM" }
  local ok, handle, code = pcall(ach.connect, M.PROVIDER, info)
  if not (ok and type(handle) == "table") then
    V.warnOnce("ach.connect", ok and code or handle)
    return nil
  end
  local okR, n, errors = pcall(handle.registerMany, handle, M.definitions())
  if not okR then V.warnOnce("ach.register", n) end
  for i, e in pairs(type(errors) == "table" and errors or {}) do
    V.warnOnce("ach.register." .. tostring(i), tostring(e[1]) .. " " .. tostring(e[2]))
  end
  H, api = handle, ach
  if api.events and api.events.ready and V.mod.events then
    pcall(V.mod.events.on, V.mod.events, api.events.ready, function() V.try("ach.ready", M.sync) end)
  end
  -- (connected late, a save already loaded: its progress at once)
  V.try("ach.sync", M.sync)
  return H
end

-- (a test hands its own handle)
function M._use(handle, exports)
  H, api = handle, exports
end

local unlocked
local function unlock(id)
  -- (1.9.91: asked first. It takes so many calls a second, and some of this is said every frame)
  if not H or unlocked(id) then return end
  local ok, r, code = pcall(H.unlock, H, id)
  if ok and r == nil and code ~= "already_unlocked" and code ~= "no_save" and code ~= "wrong_game" and code ~= "rate_limited" then
    V.warnOnce("ach.unlock." .. id, code)
  end
end
local function setProgress(id, n)
  if H then pcall(H.setProgress, H, id, n) end
end
local function addProgress(id, n)
  if H then pcall(H.addProgress, H, id, n) end
end
function unlocked(id)
  if not H then return false end
  local ok, yes = pcall(H.isUnlocked, H, id)
  return ok and yes == true
end
M.unlocked = unlocked
M.unlock = function(id) unlock(id) end
M.setProgress = function(id, n) setProgress(id, n) end
M.addProgress = function(id, n) addProgress(id, n) end
function M.connected() return H ~= nil end
-- connected, or now and then another try
function M.look()
  if H then return true end
  lookAgain = lookAgain - 1
  if lookAgain <= 0 then
    lookAgain = 120
    V.try("ach.connect", M.connect)
  end
  return H ~= nil
end

-- ------- what we keep in the save -------------------------------------------

function M.store()
  local save = V.mod and V.mod.save
  local t
  if not (save and type(save.get) == "function") then
    M._mem = M._mem or {}
    t = M._mem
  else
    t = save:get("achievements", nil)
    if type(t) ~= "table" then
      t = {}
      save:set("achievements", t)
    end
  end
  t.roofs = t.roofs or {}
  t.towns = t.towns or {}
  t.sight = t.sight or {}
  return t
end
local function keep(t)
  local save = V.mod and V.mod.save
  if save and type(save.set) == "function" then save:set("achievements", t) end
end
M.keep = keep

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- everything progress-shaped, again from the save (a save loaded, or our
-- handle new)
function M.sync()
  local t = M.store()
  local fam = M.family()
  local roofs = count(t.roofs)
  setProgress("rooftop_regular", math.min(roofs, 25))
  setProgress("masked_menace", math.min(roofs, 50))
  local all, nAll = M.allTowns(fam)
  local got = 0
  for k in pairs(t.towns) do if all[k] then got = got + 1 end end
  setProgress("town_map_tourist", got)
  if got >= nAll then unlock("town_map_tourist") end
  M.checkSightseer(t)
  if t.oobFly and t.oobSurf then unlock("forbidden_zone") end
  if t.border then unlock("a_whole_new_world") end
  local RA = M.ride()
  if RA then RA.sync(t) end
  if fam == "hgss" or fam == "bw" then V.require("ach_ds").sync(t) end
end
M.synced = function() if H then M.sync() end end

-- ------- roofs -----------------------------------------------------------------

-- the roof a landing cell belongs to: the perch cells of kind "roof"
-- connected to it (never across a gap an arm keeps apart), named by the map
-- and its first cell, so a roof is one roof however often it's landed on
-- (cells packed as y * 4096 + x; the four neighbours as offsets)
local DX = { 1, -1, 0, 0 }
local DY = { 0, 0, 1, -1 }
-- (1.6.0) In Papermon's 3D field a roof lies over its building's lower rows
-- too. A building is one building in either view, so there a cell stands for
-- the roof cell the flat map draws above it.
local function flatCell(cx, cy)
  local A = arm()
  if not (A and A.flatPerch and A.solidCell) then return cx, cy end
  for n = 0, 16 do
    local okF, kind = pcall(A.flatPerch, cx, cy - n)
    if okF and kind == "roof" then return cx, cy - n end
    local okS, solid = pcall(A.solidCell, cx, cy - n)
    if not (okS and solid) then break end
  end
  return cx, cy
end
M._flatCell = flatCell

function M.roofId(key, cx, cy)
  local Fl, A = F(), arm()
  if not (Fl and A) then return nil end
  cx, cy = flatCell(cx, cy)
  local isRoof = A.flatPerch or Fl.perchKind
  local start = cy * 4096 + cx
  local seen, queue, head, tail = { [start] = true }, { start }, 1, 1
  local best = start
  local step = A.flatStep or not A.flatPerch and A.perchStep or nil
  while head <= tail and head <= M.ROOF_FILL do
    local c = queue[head]
    head = head + 1
    local x, y = c % 4096, floor(c / 4096)
    for i = 1, 4 do
      local nx, ny = x + DX[i], y + DY[i]
      local k = ny * 4096 + nx
      if nx >= 0 and ny >= 0 and not seen[k] then
        seen[k] = true
        local apart = false
        if step then
          local ok, yes = pcall(step, x, y, nx, ny)
          apart = ok and yes == false
        end
        if not apart and isRoof(nx, ny) == "roof" then
          tail = tail + 1
          queue[tail] = k
          if k < best then best = k end
        end
      end
    end
  end
  return tostring(M.norm(key)) .. ":" .. (best % 4096) .. "," .. floor(best / 4096)
end

-- is (cx, cy) on this game's Absolute Peak, on map `key`?
function M.onPeak(key, cx, cy)
  local peak = M.PEAK[M.family()]
  return peak ~= nil and cx ~= nil and M.norm(key) == peak.map and cx >= peak.x0 and cx <= peak.x1
    and cy >= peak.y0 and cy <= peak.y1
end

local function roofLanded(cx, cy)
  local A = arm()
  -- (Ilex Forest's shrine: no building)
  if M.norm(A and A.mapKey and A.mapKey()) == "ILEXFOREST" then return unlock("time_traveler") end
  -- (a palm tree's crown is a perch, not a building)
  if A and A.treeTop then
    local okT, tree = pcall(A.treeTop, cx, cy)
    if okT and tree then return end
  end
  unlock("get_down")
  local key = A and A.mapKey and A.mapKey()
  if M.onPeak(key, flatCell(cx, cy)) then unlock("absolute_peak") end
  -- different roofs, in this game
  local id = M.roofId(key, cx, cy)
  if not id then return end
  local t = M.store()
  if not t.roofs[id] and count(t.roofs) < M.ROOF_KEEP then
    t.roofs[id] = true
    keep(t)
  end
  local n = count(t.roofs)
  setProgress("rooftop_regular", math.min(n, 25))
  setProgress("masked_menace", math.min(n, 50))
end

-- ------- rocks -----------------------------------------------------------------

-- one rock (a GBA small round rock, a Johto boulder: `size` cells square from
-- bx, by) with nothing but water all round it
function M.loneAtSea(A, bx, by, size)
  if not (A and A.isWater) then return false end
  for y = by - 1, by + size do
    for x = bx - 1, bx + size do
      local inside = x >= bx and x < bx + size and y >= by and y < by + size
      if not inside then
        local ok, wet = pcall(A.isWater, x, y)
        if not (ok and wet) then return false end
      end
    end
  end
  return true
end

local balance = nil      -- the buoy cells walked on in this stay
local function rockLanded(cx, cy)
  local A = arm()
  if not (A and A.rockKind) then return end
  local ok, kind, bx, by, size = pcall(A.rockKind, cx, cy)
  if not ok then return end
  if (kind == "single" or kind == "boulder") and bx and M.loneAtSea(A, bx, by, size or 1) then
    unlock("aura_farming")
  end
  if kind == "buoy" then balance = { n = 0, cells = {} } end
end

local function balanceFrame()
  local Fl, A = F(), arm()
  local P = Fl and Fl.state and Fl.state.perch
  if not (P and P.kind == "rock" and A and A.rockKind and A.cell) then
    balance = nil
    return
  end
  local okC, cx, cy = pcall(A.cell)
  if not (okC and cx) then return end
  local okK, kind = pcall(A.rockKind, cx, cy)
  if not (okK and kind == "buoy") then return end
  balance = balance or { n = 0, cells = {} }
  local k = cy * 4096 + cx
  if not balance.cells[k] then
    balance.cells[k] = true
    balance.n = balance.n + 1
    if balance.n >= M.BALANCE_CELLS then unlock("perfect_balance") end
  end
end

-- ------- towns -----------------------------------------------------------------

function M.checkSightseer(t)
  t = t or M.store()
  local regions = M.REGIONS[M.family()] or {}
  for i, r in ipairs(regions) do
    local got = 0
    for _, town in ipairs(r.towns) do if t.sight[town] then got = got + 1 end end
    if i == 1 then setProgress("sightseer", got) end
    if got >= #r.towns then unlock("sightseer") end
  end
end

local function sightseen(key)
  local k = M.norm(key)
  local all = M.allTowns(M.family())
  if not (k and all[k]) then return end
  local t = M.store()
  if t.sight[k] then return end
  t.sight[k] = true
  keep(t)
  M.checkSightseer(t)
end

local function flownTo(key)
  local k = M.norm(key)
  local all, nAll = M.allTowns(M.family())
  if not (k and all[k]) then return end
  local t = M.store()
  if not t.towns[k] then
    t.towns[k] = true
    keep(t)
  end
  local got = 0
  for town in pairs(t.towns) do if all[town] then got = got + 1 end end
  setProgress("town_map_tourist", got)
  if got >= nAll then unlock("town_map_tourist") end
end
M._flownTo = flownTo

-- ------- out of bounds ---------------------------------------------------------
--
-- Out of bounds is inside the map, but outside the play area: ground nobody can
-- ever walk to and water nobody can ever swim to, a plateau or the sea behind a
-- line of rocks. Not what is only closed for now, and never what is past the
-- edge of a map.
--
-- (1.9.9) It goes by the whole world and no longer by one map: from every town,
-- over every edge and through every door, past everybody and with every field
-- move (lib/story). What that never comes to is out of bounds. Up to 1.6.3 a
-- map's whole edge counted as a way in, and with it whatever was cut off there.
-- It is worked out once a session, a millisecond a frame.
M.OOB_BUDGET = 0.001
local bounds = nil       -- { look = , wait = }
function M.boundsTick()
  if bounds == nil then
    bounds = {}
    local A = arm()
    local world = A and A.story and V.try("ach.bounds", A.story)
    if world and world.towns then
      bounds.look = V.require("story").new(setmetatable({ start = world.towns }, { __index = world }), {})
    elseif not world then bounds = nil end
  end
  local look = bounds and bounds.look
  if look and look.phase < 3 then
    local ok, err = pcall(look.update, look, M.OOB_BUDGET)
    if not ok then V.warnOnce("ach.bounds_look", err) bounds.look = nil end
  end
end
function M._bounds() return bounds end

-- the class ("land" / "water") of an out-of-bounds cell, else nil
local classes = { key = nil }
function M.outOfBounds(cx, cy)
  local A = arm()
  local look = bounds and bounds.look
  if not (look and look.phase >= 3 and A and A.mapKey and A.reach) then return nil end
  local okK, key = pcall(A.mapKey)
  local cells = okK and key ~= nil and look.seen[key]
  -- (a map nobody comes to that way says nothing about its ground)
  if not cells or cells[cy * V.require("story").WIDE + cx] then return nil end
  if classes.key ~= key then
    local okR, R = pcall(A.reach)
    classes = { key = key, cls = okR and type(R) == "table" and R.cls or nil }
  end
  if not classes.cls then return nil end
  local ok, c = pcall(classes.cls, cx, cy)
  if ok and c then return c end
  -- a flat clifftop the game walls off: up there is out of bounds as well
  local Fl = F()
  if Fl and Fl.perchKind and Fl.perchKind(cx, cy) == "top" then return "land" end
  return nil
end

local function zone(kind)
  local t = M.store()
  if kind == "fly" and not t.oobFly then t.oobFly = true; keep(t) end
  if kind == "surf" and not t.oobSurf then t.oobSurf = true; keep(t) end
  if t.oobFly and t.oobSurf then unlock("forbidden_zone") end
end

-- ------- learnability ------------------------------------------------------------

-- false only when the game says this species can't learn `move` ("FLY" /
-- "SURF") by TM / HM or level; nil when it can't say
function M.cantLearn(mon, move)
  local A = arm()
  if not (A and A.learns and type(mon) == "table" and mon.species ~= nil) then return false end
  local ok, yes = pcall(A.learns, mon.species, move)
  return ok and yes == false
end

-- ------- the flight's events -----------------------------------------------------

local flight = nil       -- this flight: { air, cantFly, safari, lx, lz, key }

function M.on(name, payload)
  payload = type(payload) == "table" and payload or {}
  if name == "flight_takeoff" then
    local Fl = F()
    local mon = Fl and Fl.state and Fl.state.mon
    flight = { air = 0, safari = 0, cantFly = M.cantLearn(mon, "FLY") }
  elseif name == "flight_landed" then
    flight = nil
    local cx, cy = tonumber(payload.x), tonumber(payload.y)
    if payload.reason == "surfed" then unlock("splashdown") end
    if cx and cy then
      if payload.perch == "roof" then roofLanded(cx, cy)
      elseif payload.perch == "rock" then rockLanded(cx, cy) end
    end
  elseif name == "flight_perch_left" then
    balance = nil
  end
end

-- one airborne frame, the world idle
-- A Whole New World: onto the clifftop between Johto and Kanto (lib/clifftop_gsc)
-- from one side and off it on the other, in one flight. (HeartGold and SoulSilver
-- note it in the save as well, lib/gen4: Recomp Achievements isn't there yet)
M.CLIFFTOP = "FREEROAMCLIFFTOP"
M.SIDE = { ROUTE26 = "johto", ROUTE28 = "johto", ROUTE22 = "kanto" }
local function border(key)
  local was, now = M.norm(flight.key), M.norm(key)
  if now == M.CLIFFTOP and was ~= now then flight.from = M.SIDE[was]
  elseif was == M.CLIFFTOP and now ~= was then
    local to = M.SIDE[now]
    if to and flight.from and to ~= flight.from then
      local t = M.store()
      if not t.border then t.border = true; keep(t) end
      unlock("a_whole_new_world")
    end
    flight.from = nil
  end
end

function M.airTick()
  local Fl, A = F(), arm()
  if not (Fl and A and Fl.airborne()) then return end
  flight = flight or { air = 0, safari = 0, cantFly = false }
  flight.air = flight.air + 1
  if flight.air >= M.NICE_VIEW_FRAMES then unlock("nice_view") end
  if flight.cantFly and flight.air >= M.AROUND_FRAMES then unlock("they_can_fly") end
  local S = Fl.state
  local okK, key = pcall(A.mapKey)
  if not okK then return end
  if key ~= flight.key then border(key) end
  -- the Safari Zone, flown over
  if S.x and S.z then
    if flight.key == key and flight.lx then
      local d = math.sqrt((S.x - flight.lx) ^ 2 + (S.z - flight.lz) ^ 2)
      if d < CELL and M.isSafari(key) then
        flight.safari = flight.safari + d
        if flight.safari >= M.SAFARI_CELLS * CELL then unlock("tourist_trap") end
      end
    end
    flight.key, flight.lx, flight.lz = key, S.x, S.z
    -- out of bounds, from the air
    if S.phase == "air" and M.outOfBounds(floor(S.x / CELL), floor(S.z / CELL)) then zone("fly") end
  end
  -- the towns, seen from the air
  sightseen(key)
end

-- ------- every overworld frame ---------------------------------------------------

local clock = nil
local function dt()
  local t = love and love.timer and type(love.timer.getTime) == "function" and love.timer.getTime() or nil
  if not t then return 1 / 60 end
  local d = clock and (t - clock) or 0
  clock = t
  if d < 0 or d > 0.1 then d = 0.1 end
  return d
end
M._dt = dt

-- the game's own FLY: from its departure to the town it lands in
local fly = nil
-- Slow and Steady: counting only once the player has moved since the last
-- START press
local steady = { armed = false, x = nil, z = nil }
-- surfing: on whom, for how long
local surf = nil

local function pressed(input, key)
  return type(input) == "table" and type(input.wasPressed) == "function" and input:wasPressed(key) == true
end

function M.frame(input)
  if not H then
    lookAgain = lookAgain - 1
    if lookAgain <= 0 then
      lookAgain = 120
      V.try("ach.connect", M.connect)
    end
  end
  local d = M.frameDt or dt()
  local Fl, A = F(), arm()
  if not (Fl and A) then return end

  if H then M.boundsTick() end

  -- Slow and Steady: the player moves by their own hand (a direction held,
  -- and the player moved) -- never a warp, a script or a map's setup
  if pressed(input, "start") then steady.armed = false end
  local okC, x, z = pcall(A.center)
  if okC and x then
    if steady.x and (abs(x - steady.x) > 0.25 or abs(z - steady.z) > 0.25) and M.steering(input) then
      steady.armed = true
    end
    steady.x, steady.z = x, z
  end
  if steady.armed and V.option("truePace", false) == true then
    local t = M.store()
    t.steady = (tonumber(t.steady) or 0) + d
    if t.steady >= 60 then
      t.steady = t.steady - 60
      addProgress("slow_and_steady", 1)
    end
  end

  -- on the water: who carries the player, and where
  local riding = false
  if not Fl.aloft() and A.surfRiding then
    local okR, r = pcall(A.surfRiding)
    riding = okR and r == true
  end
  if riding then
    if not surf then
      local mon = Fl.state and Fl.state.surf and Fl.state.surf.mon or nil
      if mon == nil and A.surfMon then
        local okM, m = pcall(A.surfMon)
        if okM then mon = m end
      end
      surf = { t = 0, cant = M.cantLearn(mon, "SURF") }
    end
    surf.t = surf.t + d
    if surf.cant and surf.t >= M.AROUND_FRAMES / 60 then unlock("they_can_swim") end
    local okP, cx, cy = pcall(A.cell)
    if okP and cx and M.outOfBounds(cx, cy) == "water" then zone("surf") end
  else
    surf = nil
  end

  -- Absolute Peak, walked onto along a roof (Silph Co.'s side onto its
  -- dome, Devon Corp's onto its centre)
  local P = Fl.state and Fl.state.perch
  if P and P.kind == "roof" and A.cell then
    local okP, cx, cy = pcall(A.cell)
    local okK, key = pcall(A.mapKey)
    if okP and okK and M.onPeak(key, flatCell(cx, cy)) then unlock("absolute_peak") end
  end

  -- Perfect Balance
  balanceFrame()

  -- (1.3.0) the riding achievements
  local RA = M.ride()
  if RA then V.try("ach.ride", RA.frame) end
end

-- the game's own FLY setting off (each arm's flyTo hook): the next map
-- entered, within half a minute, is where it went
local function now()
  return love and love.timer and type(love.timer.getTime) == "function" and love.timer.getTime() or nil
end
function M.flyStarted()
  fly = { at = now() }
end

-- map.entered: the landing of the game's own FLY
function M.mapEntered(ev)
  local id = type(ev) == "table" and ev.mapId or nil
  local f = fly
  if not f or id == nil then return end
  fly = nil
  local t = now()
  if f.at and t and t - f.at > 30 then return end
  flownTo(id)
end

-- a direction held on the pad, keys, stick or touch d-pad
local headingOpts = {}
function M.steering(input)
  if type(input) ~= "table" then return false end
  local C = V.core
  if C and type(C.heading) == "function" then
    headingOpts.analog = V.option("analog", true) ~= false
    headingOpts.diagonals = V.option("diagonals", true) ~= false
    local ok, hx, hz = pcall(C.heading, input, headingOpts)
    if ok and hx and (hx ~= 0 or hz ~= 0) then return true end
  end
  if type(input.isDown) == "function" then
    for _, k in ipairs({ "up", "down", "left", "right" }) do
      local ok, yes = pcall(input.isDown, input, k)
      if ok and yes == true then return true end
    end
  end
  return false
end

-- save.writing: a save made up on something: a roof, a rock, a clifftop, a tree
-- (Gold, Silver and Crystal let one walk on their clifftops: there it goes by
-- where nobody else gets to)
function M.saveWriting()
  local Fl, A = F(), arm()
  if Fl and Fl.state and Fl.state.perch then return unlock("stay_up_there") end
  local okC, cx, cy = pcall(function() return A.cell() end)
  if okC and cx and M.outOfBounds(cx, cy) == "land" then unlock("stay_up_there") end
end

function M.install()
  local events = V.mod and V.mod.events
  if type(events) == "table" and type(events.on) == "function" then
    pcall(events.on, events, "map.entered", function(ev) V.try("ach.map", M.mapEntered, ev) end)
    pcall(events.on, events, "save.writing", function() V.try("ach.save", M.saveWriting) end)
    for _, name in ipairs({ "save.loaded", "save.created" }) do
      pcall(events.on, events, name, function()
        flight, fly, surf, balance = nil, nil, nil, nil
        steady.armed = false
        if rideMod then rideMod.reset() end
      end)
    end
  end
  V.try("ach.connect", M.connect)
end

-- (tests: the module's live state)
function M._state() return { flight = flight, fly = fly, steady = steady, surf = surf, balance = balance } end
function M._reset()
  flight, fly, surf, balance, clock = nil, nil, nil, nil, nil
  steady.armed, steady.x, steady.z = false, nil, nil
  bounds, classes = nil, { key = nil }
  M._mem = nil
  familyCache = nil
  if rideMod then rideMod.reset() end
end

return M
