-- FREE ROAM / ach_ride: the riding achievements (1.3.0), part of
-- lib/achievements (which registers them and calls RA.frame each overworld
-- frame). Species are told by national dex number (lib/size), so a dex
-- mod's Pokemon count wherever they turn up.

local V = ...

local RA = {}
local abs = math.abs
local CELL = 16

local function F() return V.flight end
local function arm() return V.flightArm end

local GEN1 = { "red", "blue", "yellow" }
local GSC = { "gold", "silver", "crystal" }
local FRLG = { "firered", "leafgreen" }
local RSE = { "ruby", "sapphire", "emerald" }
local function join(...)
  local out = {}
  for _, t in ipairs({ ... }) do for _, v in ipairs(t) do out[#out + 1] = v end end
  return out
end

RA.STILL_FRAMES = 45          -- Rhyhorn Racing: this long standing still is a stop
RA.RACE_MIN_FRAMES = 120      -- (a route crossed in less is no route)
RA.VICTORY_TILES = 10
RA.MASSIVE_INCHES = 240       -- "massive": taller than 20 feet
RA.OH_NO_GOAL = 5
RA.BIG_ENOUGH_INCHES = 42     -- shorter than 3'06"

-- the species, by national dex number
local N = {
  TAUROS = 128, MILTANK = 241, BOUFFALANT = 626, SNORLAX = 143, ONIX = 95, STEELIX = 208,
  ARCANINE = 59, HO_OH = 250, LUGIA = 249, RAYQUAZA = 384, WAILORD = 321, MACHAMP = 68,
  LAPRAS = 131, SHARPEDO = 319, CHARIZARD = 6, RHYHORN = 111, CAMERUPT = 323, MUDSDALE = 750,
}
RA.N = N

-- Who's Blocking Now?: the sleeping Snorlax's cells (pret's map objects)
RA.SNORLAX = {
  gen1 = { { map = "ROUTE12", x0 = 10, x1 = 10, y0 = 62, y1 = 62 },
    { map = "ROUTE16", x0 = 26, x1 = 26, y0 = 10, y1 = 10 } },
  gen2 = { { map = "VERMILIONCITY", x0 = 34, x1 = 35, y0 = 8, y1 = 9 } },
  frlg = { { map = "ROUTE12", x0 = 14, x1 = 14, y0 = 70, y1 = 70 },
    { map = "ROUTE16", x0 = 31, x1 = 31, y0 = 13, y1 = 13 } },
}
-- Where It Belongs: who, over which map
RA.HOME = {
  gen2 = { { mon = N.HO_OH, map = "ECRUTEAKCITY" }, { mon = N.LUGIA, map = "ROUTE41" } },
  rse = { { mon = N.RAYQUAZA, map = "ROUTE131" }, { mon = N.RAYQUAZA, map = "SKYPILLAROUTSIDE" } },
}
-- Victory Lap: the Champion's room and the Hall of Fame
RA.LEAGUE = {
  gen1 = { champion = "CHAMPIONSROOM", hall = "HALLOFFAME" },
  gen2 = { champion = "LANCESROOM", hall = "HALLOFFAME" },
  frlg = { champion = "POKEMONLEAGUECHAMPIONSROOM", hall = "POKEMONLEAGUEHALLOFFAME" },
  rse = { champion = "EVERGRANDECITYCHAMPIONSROOM", hall = "EVERGRANDECITYHALLOFFAME" },
}
-- Rock and Roll: the caves, by name
RA.ROCK_CAVES = { gen1 = { "ROCKTUNNEL" }, gen2 = { "ROCKTUNNEL", "UNIONCAVE" }, frlg = { "ROCKTUNNEL" },
  rse = { "GRANITECAVE" } }
local ROCK_NAMES = { gen1 = "Rock Tunnel", gen2 = "Rock Tunnel or Union Cave", frlg = "Rock Tunnel",
  rse = "Granite Cave" }

-- the list (lib/achievements adds it to its own)
function RA.definitions(fam)
  local home = fam == "rse" and "Fly on Rayquaza over Sky Pillar."
    or "Fly on Ho-Oh over Ecruteak City, or on Lugia over the Whirl Islands."
  return {
    { id = "bull_china_shop", title = "Bull in a China Shop", points = 10,
      description = "Ride a Tauros, Miltank or Bouffalant inside a Poké Mart or department store." },
    { id = "whos_blocking", title = "Who's Blocking Now?", points = 10, games = join(GEN1, GSC, FRLG),
      description = "Ride a Snorlax over the spot where the sleeping Snorlax blocked the way." },
    { id = "rock_and_roll", title = "Rock and Roll", points = 10,
      description = "Ride an Onix or Steelix through " .. (ROCK_NAMES[fam] or "Rock Tunnel") .. "." },
    { id = "no_pets_allowed", title = "No Pets Allowed", points = 10,
      description = "Ride an Arcanine inside a Pokémon Center." },
    { id = "where_it_belongs", title = "Where It Belongs", points = 25, games = join(GSC, RSE),
      description = home },
    { id = "whale_watching", title = "Whale Watching", points = 10,
      description = "Surf on a Wailord." },
    { id = "ride_pager", title = "Ride Pager", points = 25, goal = 3, unit = "RIDES",
      description = "Ride a Tauros or Machamp, surf on a Lapras or Sharpedo, and fly on a Charizard." },
    { id = "big_enough", title = "Big Enough", points = 5,
      description = "Ride a Pokémon shorter than 3'6\"." },
    { id = "victory_lap", title = "Victory Lap", points = 25,
      description = "Ride your Pokémon 10 tiles from the Champion's room into the Hall of Fame." },
    { id = "heavy_hooves", title = "Heavy Hooves", points = 10, games = RSE,
      description = "Ride a Camerupt or Mudsdale on Mt. Chimney's summit." },
    { id = "rhyhorn_racing", title = "Rhyhorn Racing", points = 15,
      description = "Ride a Rhyhorn the full length of a route without stopping." },
    { id = "oh_no_not_again", title = "Oh No, Not Again...", points = 15, goal = RA.OH_NO_GOAL, unit = "TIMES",
      description = "Ride into a Pokémon Center with a massive follower 5 times." },
  }
end

-- ------- reading the world -------------------------------------------------------

local M = nil            -- lib/achievements (unlock, progress, the store)
function RA.bind(ach) M = ach end

local function Z()
  local Fl = F()
  return Fl and Fl.size and Fl.size() or nil
end
local function natOf(mon)
  local z = Z()
  return z and type(mon) == "table" and z.national(mon) or nil
end
local function heightOf(mon)
  local z = Z()
  return z and type(mon) == "table" and z.heightIn(mon) or nil
end
local function places() return V.ride and V.ride.places and V.ride.places() or nil end

local function has(k, list)
  for _, w in ipairs(list or {}) do if k:find(w, 1, true) then return true end end
  return false
end

-- this frame's state, and the last
local st = { key = nil, kind = nil, x = nil, z = nil, hx = 0, hz = 0 }
local race = nil         -- Rhyhorn Racing: { key, dir, t, still, ok }
local lap = 0            -- Victory Lap: pixels ridden through the League's last rooms

local function dirOf(hx, hz)
  if abs(hx) >= abs(hz) then
    if hx > 0 then return "E" elseif hx < 0 then return "W" end
    return nil
  end
  return hz > 0 and "S" or "N"
end

-- ------- every frame ---------------------------------------------------------------

function RA.frame()
  if not M then return end
  local Fl, A, R = F(), arm(), V.ride
  if not (Fl and A and R) then return end
  local fam = M.family()
  local P = places()
  local kind, rawKey = R.place()
  local key = M.norm(rawKey) or ""

  -- where the player is, and how far they moved (a map change is no move)
  local okC, x, z = pcall(A.center)
  if not okC then x, z = nil, nil end
  local changed = key ~= st.key
  local d, dx, dz = 0, 0, 0
  if not changed and x and st.x then
    dx, dz = x - st.x, z - st.z
    d = math.sqrt(dx * dx + dz * dz)
    if d > CELL then d, dx, dz = 0, 0, 0 end            -- (a jump: a warp's or a script's)
  end
  if d > 0.01 then st.hx, st.hz = dx, dz end
  local moved = d > 0.01

  local riding = R.riding()
  local mon = riding and Fl.groundRide and Fl.groundRide.mon or nil
  local nat = natOf(mon)

  -- ---- a new map ----
  if changed then
    local oldKey, oldKind = st.key, st.kind
    -- Oh No, Not Again...: into a Pokemon Center on something massive
    if riding and P and P.isCenter(key) and not (oldKey and P.isCenter(oldKey)) then
      local h = heightOf(mon)
      if h and h > RA.MASSIVE_INCHES then
        local t = M.store()
        t.ohNo = (tonumber(t.ohNo) or 0) + 1
        M.keep(t)
        M.setProgress("oh_no_not_again", math.min(t.ohNo, RA.OH_NO_GOAL))
        if t.ohNo >= RA.OH_NO_GOAL then M.unlock("oh_no_not_again") end
      end
    end
    -- Rhyhorn Racing: out the far end of the route it came into
    local dir = dirOf(st.hx, st.hz)
    if race and race.key == oldKey and race.ok and kind == "outdoor" and riding and nat == N.RHYHORN
       and race.t >= RA.RACE_MIN_FRAMES and dir == race.dir then
      M.unlock("rhyhorn_racing")
    end
    race = nil
    if riding and nat == N.RHYHORN and kind == "outdoor" and oldKind == "outdoor" and key:find("ROUTE", 1, true)
       and dir then
      race = { key = key, dir = dir, t = 0, still = 0, ok = true }
    end
    st.key, st.kind = key, kind
  end
  st.x, st.z = x, z

  -- ---- surfing and flying ----
  local surfMon = Fl.state and Fl.state.surf and Fl.state.surf.on and Fl.state.surf.mon or nil
  local sNat = natOf(surfMon)
  if sNat == N.WAILORD then M.unlock("whale_watching") end
  if sNat == N.LAPRAS or sNat == N.SHARPEDO then RA.pager("surf") end
  if Fl.airborne() then
    local fNat = natOf(Fl.state and Fl.state.mon)
    if fNat == N.CHARIZARD then RA.pager("fly") end
    for _, h in ipairs(RA.HOME[fam] or {}) do
      if fNat == h.mon and key == h.map then M.unlock("where_it_belongs") end
    end
  end

  -- ---- on its back ----
  if not riding then
    race, lap = nil, 0
    return
  end
  if race then
    race.t = race.t + 1
    if moved then race.still = 0 else race.still = race.still + 1 end
    if race.still > RA.STILL_FRAMES then race.ok = false end
  end
  -- Victory Lap: the Champion's room and the Hall of Fame, ridden through
  local L = RA.LEAGUE[fam]
  if L and (key == L.champion or key == L.hall) then
    lap = lap + d
    if key == L.hall and lap >= RA.VICTORY_TILES * CELL then M.unlock("victory_lap") end
  else
    lap = 0
  end
  if not moved then return end
  if nat == N.TAUROS or nat == N.MACHAMP then RA.pager("ride") end
  if (nat == N.TAUROS or nat == N.MILTANK or nat == N.BOUFFALANT) and P and P.isMart(key) then
    M.unlock("bull_china_shop")
  end
  if nat == N.ARCANINE and P and P.isCenter(key) then M.unlock("no_pets_allowed") end
  if (nat == N.ONIX or nat == N.STEELIX) and has(key, RA.ROCK_CAVES[fam]) and not (P and P.isCenter(key)) then
    M.unlock("rock_and_roll")
  end
  if fam == "rse" and (nat == N.CAMERUPT or nat == N.MUDSDALE) and key == "MTCHIMNEY" then
    M.unlock("heavy_hooves")
  end
  local h = heightOf(mon)
  if h and h < RA.BIG_ENOUGH_INCHES then M.unlock("big_enough") end
  if nat == N.SNORLAX and A.cell then
    local okP, cx, cy = pcall(A.cell)
    if okP and cx then
      for _, s in ipairs(RA.SNORLAX[fam] or {}) do
        if key == s.map and cx >= s.x0 and cx <= s.x1 and cy >= s.y0 and cy <= s.y1 then
          M.unlock("whos_blocking")
        end
      end
    end
  end
end

-- Ride Pager: one of each, kept in the save
function RA.pager(what)
  local t = M.store()
  t.pager = type(t.pager) == "table" and t.pager or {}
  if t.pager[what] then return end
  t.pager[what] = true
  M.keep(t)
  RA.syncPager(t)
end
function RA.syncPager(t)
  local p = type(t.pager) == "table" and t.pager or {}
  local n = (p.ride and 1 or 0) + (p.surf and 1 or 0) + (p.fly and 1 or 0)
  M.setProgress("ride_pager", n)
  if n >= 3 then M.unlock("ride_pager") end
end
function RA.sync(t)
  RA.syncPager(t)
  local n = tonumber(t.ohNo) or 0
  M.setProgress("oh_no_not_again", math.min(n, RA.OH_NO_GOAL))
  if n >= RA.OH_NO_GOAL then M.unlock("oh_no_not_again") end
end

function RA.reset()
  st = { key = nil, kind = nil, x = nil, z = nil, hx = 0, hz = 0 }
  race, lap = nil, 0
end
function RA._state() return { st = st, race = race, lap = lap } end

return RA
