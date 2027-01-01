-- FREE ROAM / size: is a Pokemon big enough to carry the player? (1.3.0)
--
--   ride  (on foot, lib/ride)        3'00" or taller
--   fly   (FLIGHT, lib/flight)       2'06" or taller
--   surf  (the surf ride's art)      2'00" or taller
--
-- Its height is the game's own Pokedex entry (a dex mod's species
-- included), else WoobleDex's own (when it's installed, so
-- what it adds after this was written counts too), else the national dex's
-- (lib/ride_data, 1-1034). Heights are
-- compared as the Pokedex prints them, in whole inches (0.6 m is 2'00",
-- 0.9 m is 2'11").

local V = ...

local Z = {}
local Data = V.require("ride_data")

Z.MIN_INCHES = { ride = 36, fly = 30, surf = 24 }

local function arm() return V.flightArm end

function Z.national(mon)
  local A = arm()
  if not (A and A.national and type(mon) == "table") then return nil end
  local ok, nat = pcall(A.national, mon)
  return ok and tonumber(nat) or nil
end

-- WoobleDex's own word (exports.artHeightOf: metres), decimetres or nil
function Z.dexModDm(species, nat)
  local found = V.flight and V.flight.Mount and V.flight.Mount.find("national_dex_gen3")
  local ask = found and found.exports.artHeightOf
  if type(ask) ~= "function" then return nil end
  for _, id in ipairs({ type(species) == "string" and species or false, nat or false }) do
    if id then
      local ok, row = pcall(ask, id)
      local m = ok and type(row) == "table" and tonumber(row.pokedex) or nil
      if m and m > 0 then return math.floor(m * 10 + 0.5) end
    end
  end
  return nil
end

-- its height in whole inches, and where it was read ("dex" | "table"); nil
-- when nothing says
function Z.heightIn(mon)
  if type(mon) ~= "table" then return nil end
  local A = arm()
  if A and A.dexHeightIn then
    local ok, h = pcall(A.dexHeightIn, mon)
    h = ok and tonumber(h) or nil
    if h and h > 0 then return math.floor(h + 0.5), "dex" end
  end
  -- (1.5.0) a form with a height of its own (Alolan Raichu, Wishiwashi's
  -- School Form, Hisuian Growlithe ...), by sprite id or engine slot
  local sp = mon.species
  if A and A.speciesId then sp = A.speciesId(mon) or sp end    -- (HeartGold and SoulSilver: a dex mod's own name)
  local fdm = nil
  if type(sp) == "string" then
    local row = Data.FORM_DM and Data.FORM_DM[sp:upper()]
    fdm = row and row[2]
  elseif tonumber(sp) and Data.FORM_DM_BY_SLOT then
    fdm = Data.FORM_DM_BY_SLOT[tonumber(sp)]
  end
  if fdm and fdm > 0 then return math.floor(fdm * 3.937008 + 0.5), "table" end
  local nat = Z.national(mon)
  local dm = nat and Data.heightDm[nat]
  -- (1.6.0) a species newer than the list here: WoobleDex says
  if not dm then dm = Z.dexModDm(sp, nat) end
  if dm and dm > 0 then return math.floor(dm * 3.937008 + 0.5), "table" end
  return nil
end

-- big enough for `kind` ("ride" | "fly" | "surf")? true, or false and
-- "small"
-- TRUE SPECIES (the option, ON to start): the sizes count. OFF: any
-- Pokemon carries the player, whatever its size.
function Z.on() return V.option("trueSpecies", true) ~= false end

-- A Pokemon nothing gives a height for (a made-up species with no Pokedex
-- number) carries the player on foot, in the air and on the water.
function Z.carries(mon, kind)
  if not Z.on() then return true end
  local min = Z.MIN_INCHES[kind] or Z.MIN_INCHES.ride
  local h = Z.heightIn(mon)
  if not h then return true end
  if h >= min then return true end
  return false, "small"
end

-- "2'11\"" for 35
function Z.feet(inches)
  inches = tonumber(inches) or 0
  return ("%d'%02d\""):format(math.floor(inches / 12), inches % 12)
end

return Z
