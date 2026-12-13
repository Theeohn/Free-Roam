-- (1.4.0) FIELD MOVES, Free Roam's own: a TM/HM in the bag lets a Pokemon
-- that could learn the move use it where it works; another mod's rows for the
-- same move (QoL Comp) are replaced, never doubled; the menu keeps 8 rows
local root = arg[1] or "."
package.path = "./?.lua;./?/init.lua;" .. root .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. what) end end
local opts = { enabled = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(root, mod, opts, 1)
local FM = V.require("fieldmoves")
check(FM.install() == true, "installs")
local sub, elig = mod.hookFns["ui.party.submenu"], mod.hookFns["fieldmove.eligibility"]
check(type(sub) == "function" and type(elig) == "function", "wraps the submenu and the eligibility hooks")

local cutOk = true
local game = {
  data = {
    pokemon = { BULBASAUR = { tmhm = { "CUT" }, learnset = {} }, PIDGEY = { tmhm = { "FLY" }, learnset = {} } },
    items = { HM01 = { machine = { move = "CUT" } }, HM02 = { machine = { move = "FLY" } } },
    moves = { CUT = { name = "CUT" }, FLY = { name = "FLY" } },
  },
  save = { inventory = { HM01 = 1, CASCADEBADGE = 1 } },
  overworld = {
    map = { def = { tileset = "OVERWORLD" }, id = "ROUTE_2" }, player = {},
    useCutFieldMove = function() return cutOk and "ok" or "no" end,
    useSurfFieldMove = function() return "no" end,
  },
}
local bulba = { species = "BULBASAUR", moves = { { id = "TACKLE" } }, hp = 10 }
local pidgey = { species = "PIDGEY", moves = {}, hp = 10 }
local function base()
  return { { label = "STATS", action = "stats" }, { label = "SWITCH", action = "switch" },
           { label = "CANCEL", action = "cancel" } }
end
local function ids(list)
  local out = {}
  for _, r in ipairs(list) do out[#out + 1] = r.move or r.action or r.label end
  return table.concat(out, ",")
end
local function vanilla(g, items) return items end

local out = sub(vanilla, game, base(), bulba, {})
check(ids(out) == "CUT,stats,switch,cancel", "CUT with HM01 in the bag, facing a tree: " .. ids(out))
check(out[1].freeRoamField == true, "the row is Free Roam's")

-- QoL Comp (inside) already put its CUT row in: still one CUT, Free Roam's
local function qol(g, items) table.insert(items, 1, { label = "CUT", move = "CUT", qolCompPhantom = true }); return items end
out = sub(qol, game, base(), bulba, {})
local n = 0
for _, r in ipairs(out) do if r.move == "CUT" then n = n + 1 end end
check(n == 1 and out[1].freeRoamField == true, "another mod's CUT row replaced, not doubled: " .. ids(out))

cutOk = false
out = sub(qol, game, base(), bulba, {})
check(ids(out) == "stats,switch,cancel", "not facing a tree: no CUT, another mod's taken out too: " .. ids(out))
cutOk = true

game.save.inventory.HM01 = 0
out = sub(vanilla, game, base(), bulba, {})
check(ids(out) == "stats,switch,cancel", "no HM01 in the bag: no CUT")
game.save.inventory.HM01 = 1

game.save.inventory.CASCADEBADGE = 0
out = sub(vanilla, game, base(), bulba, {})
check(ids(out) == "stats,switch,cancel", "no Cascade Badge: no CUT")
game.save.inventory.CASCADEBADGE = 1

out = sub(vanilla, game, base(), pidgey, {})
check(ids(out) == "stats,switch,cancel", "a Pokemon that can't learn CUT: no CUT")

local knows = { species = "BULBASAUR", moves = { { id = "CUT" } }, hp = 10 }
out = sub(function(g, items) table.insert(items, 1, { label = "CUT", action = "cut" }); return items end, game, base(), knows, {})
check(ids(out) == "cut,stats,switch,cancel", "a Pokemon that knows CUT keeps the game's own row: " .. ids(out))

out = sub(vanilla, game, base(), bulba, { battle = true })
check(ids(out) == "stats,switch,cancel", "not in battle")

-- eight rows at most: CANCEL goes first
local full = {}
for i = 1, 7 do full[i] = { label = "X" .. i, action = "x" .. i } end
full[8] = { label = "CANCEL", action = "cancel" }
out = sub(vanilla, game, full, bulba, {})
check(#out == 8 and out[8].action ~= "cancel" and out[1].move == "CUT", "eight rows, CANCEL gives way: " .. ids(out))

-- using it: a party member that can, when none knows it
local who = elig(function() return nil end, "CUT", { save = game.save, data = game.data, party = { pidgey, bulba } })
check(who == bulba, "CUT from the overworld: the Pokemon that can learn it")
game.save.inventory.HM01 = 0
who = elig(function() return nil end, "CUT", { save = game.save, data = game.data, party = { pidgey, bulba } })
check(who == nil, "no HM01: no one")
check(elig(function() return knows end, "CUT", { party = { knows } }) == knows, "one that knows it wins")

print(("fieldmoves: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
