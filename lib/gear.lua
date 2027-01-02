-- FREE ROAM / gear: the Flight app for Kanto Gear (1.6.0).
--
-- Kanto Gear (AverageConsumer/kanto-gear) lets another mod put an app of its
-- own in its Silph Store. Free Roam's is one button, "Flight": no page, no
-- menu, no question. On the ground (or on a roof, a rock, the water) it takes
-- off on the first Pokemon in the party that can fly you; in the air it is the
-- B button, and lands where B would. Every rule is FLIGHT's own (lib/flight's
-- F.quick): the badge, outdoors, the size, a follower mod to draw it.
--
-- It is offered while FLIGHT is on and a follower mod that can carry you is
-- installed (HeartGold and SoulSilver need none). Nothing at all without Kanto Gear, or with one too old to take
-- apps (it has no `modules`).

local V = ...

local M = {}

M.ID = "free_roam_flight"

-- a feather (drawn for Free Roam): 24 x 24, "o" the Gear's own outline
M.ICON = {
  pal = { a = "f4fbff", b = "a9d4f5", c = "5f9fdc", q = "d99a3c" },
  rows = {
    "........................",
    "..............oooooo....",
    "............oobbbbbbo...",
    "..........oobbbbaaabo...",
    ".........obbbaaaaabco...",
    "........oobbaaaaqqcco...",
    ".......obooaaaaqbbco....",
    "......obbboaaaqbbcco....",
    ".....obbbaaaqqbbccco....",
    ".....obbaaaqqbbccco.....",
    "....obbaaaaqbbccco......",
    "....obaaaaqbbcccco......",
    "...obbaaaqbbcccco.......",
    "...obbaaqbboccco........",
    "...obaaqbbcoooo.........",
    "....oaqqbccco...........",
    "....oqqbccco............",
    "....oqoocoo.............",
    "...oqqo.o...............",
    "...oqo..................",
    "..oqo...................",
    "..oqo...................",
    "...o....................",
    "........................",
  },
}

-- the follower mods whose Pokemon can carry you, by generation (lib/mount)
M.CARRIERS = {
  [1] = { "vivid_worlds_og", "overworldmons" },
  [2] = { "vivid_worlds_og", "overworldmons" },
  [3] = { "wilds_of_hoenn", "untamed_advanced" },
  [5] = { "wilds_of_hoenn" },
}

function M.available()
  local F = V.flight
  if not (F and F.enabled() and V.flightArm) then return false end
  if V.generation == 4 then return true end   -- (the game has the art itself)
  for _, id in ipairs(M.CARRIERS[V.generation or 1] or {}) do
    if F.Mount.find(id) then return true end
  end
  return false
end

function M.spec()
  return {
    id = M.ID,
    label = "Flight",
    category = "TRAVEL",
    description = {
      "TAKE OFF ON YOUR POKEMON.",
      "PRESS AGAIN TO LAND.",
    },
    icon = M.ICON,
    accent = "blue",
    available = function() return M.available() end,
    open = function()
      local F = V.flight
      return F ~= nil and F.quick() == true
    end,
    -- (every language Kanto Gear has: it shows the one it's set to)
    translations = {
      ja = { ["Flight"] = "とぶ", ["TRAVEL"] = "いどう",
        ["TAKE OFF ON YOUR POKEMON."] = "ポケモンに のって そらを とびます。",
        ["PRESS AGAIN TO LAND."] = "もういちど おすと おります。" },
      de = { ["Flight"] = "Fliegen", ["TRAVEL"] = "REISE",
        ["TAKE OFF ON YOUR POKEMON."] = "HEBE AUF DEINEM POKÉMON AB.",
        ["PRESS AGAIN TO LAND."] = "NOCHMAL DRÜCKEN: LANDEN." },
      es = { ["Flight"] = "Volar", ["TRAVEL"] = "VIAJE",
        ["TAKE OFF ON YOUR POKEMON."] = "DESPEGA EN TU POKÉMON.",
        ["PRESS AGAIN TO LAND."] = "PULSA OTRA VEZ: ATERRIZAR." },
      fr = { ["Flight"] = "Vol", ["TRAVEL"] = "VOYAGE",
        ["TAKE OFF ON YOUR POKEMON."] = "DÉCOLLE SUR TON POKÉMON.",
        ["PRESS AGAIN TO LAND."] = "RAPPUIE POUR ATTERRIR." },
      it = { ["Flight"] = "Volo", ["TRAVEL"] = "VIAGGIO",
        ["TAKE OFF ON YOUR POKEMON."] = "DECOLLA SUL TUO POKÉMON.",
        ["PRESS AGAIN TO LAND."] = "PREMI ANCORA: ATTERRI." },
      ["pt-BR"] = { ["Flight"] = "Voar", ["TRAVEL"] = "VIAGEM",
        ["TAKE OFF ON YOUR POKEMON."] = "DECOLE NO SEU POKÉMON.",
        ["PRESS AGAIN TO LAND."] = "APERTE DE NOVO: POUSAR." },
    },
  }
end

local taken = nil     -- the registry that has it (a reload of the mods makes a new one)

function M.register()
  local F = V.flight
  local gear = F and F.Mount.find("kanto_gear")
  local modules = gear and gear.exports.modules
  if type(modules) ~= "table" or modules.api ~= 1 or type(modules.register) ~= "function" then return false end
  if taken == modules then return true end
  local ok, why = modules.register(M.spec())
  if ok == true then
    taken = modules
    return true
  end
  V.warnOnce("gear.register", why)
  return false
end

function M.install()
  if M.register() then return end
  -- (loaded before Kanto Gear after all: once the game is up)
  local events = V.mod and V.mod.events
  if type(events) == "table" and type(events.on) == "function" then
    pcall(events.on, events, "game.ready", function() V.try("gear.register_late", M.register) end)
  end
end

return M
