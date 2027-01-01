-- FREE ROAM / fieldmoves_ds: field moves from the Bag in HeartGold and
-- SoulSilver, by the rule every other game has (lib/fieldmoves).
--
-- A Pokemon may use a field move it doesn't know when the TM or HM that teaches
-- it is in the Bag and it could learn the move, by that machine or by level. In
-- its party menu the move shows only where it would work right now, by the
-- game's own check, its Badge with it. The question at the water's edge, a tree
-- or a rock finds that Pokemon too.
--
-- How big it is has no say here: the game's own FLY and SURF are for whoever can use
-- them. TRUE SPECIES is about FLIGHT, the surf ride and Ride only (lib/gen4).

local V = ...

local FM = {}

local Machines = require("src.core.game4.Machines")
local Inventory = require("src.core.game4.Inventory")
local Forms = require("src.core.game4.Forms")
local Rules = require("src.core.game4.battle.Rules")
local MenuMoves = require("src.core.game4.field.MenuMoves")

-- the field moves a machine teaches, by number, and the Badge of each
FM.NUMBER = { CUT = 15, FLY = 19, SURF = 57, STRENGTH = 70, ROCK_SMASH = 249, WHIRLPOOL = 250, WATERFALL = 127,
  ROCK_CLIMB = 431, FLASH = 148, DIG = 91 }
FM.BADGE = { ROCK_SMASH = "0", CUT = "1", STRENGTH = "2", SURF = "3", FLY = "4", WHIRLPOOL = "6", WATERFALL = "7", ROCK_CLIMB = "15" }
FM.ROWS = 4               -- what the party menu has room for

local item = {}
for i, move in ipairs(Machines) do item[move] = 327 + i end

function FM.knows(mon, move)
  for _, m in ipairs(not mon.egg and mon.moves or {}) do if m == move then return true end end
  return false
end

function FM.canLearn(game, mon, move)
  if mon.egg or not item[move] then return false end
  local ok, yes = pcall(Inventory.canTeach, game.cart, item[move], mon)
  if ok and yes == true then return true end
  local okL, list = pcall(Rules.learnset, game.cart, Forms.index(mon.species, mon.form), 100, 0)
  for _, id in ipairs(okL and list or {}) do if id == move then return true end end
  return false
end

-- may it use the move, by knowing it or from the Bag?
function FM.can(game, mon, move)
  if FM.knows(mon, move) then return true end
  local id = item[move]
  if not id then return false end
  local ok, n = pcall(Inventory.count, game.player, id)
  return ok and (n or 0) > 0 and FM.canLearn(game, mon, move)
end

function FM.badge(game, name)
  local need = FM.BADGE[name]
  local set = game.player.badgeSet
  return V.require("hm").badge(name, not need or set ~= nil and set[need] == true)
end

-- the first in the party that can, and its place; one that knows it before one
-- that has it from the Bag
function FM.user(game, move)
  for pass = 1, 2 do
    for slot, mon in ipairs(game.player.party or {}) do
      if (pass == 1 and FM.knows(mon, move) or pass == 2 and FM.can(game, mon, move)) then return mon, slot end
    end
  end
end

-- ...if the Badge is there as well: what the Story-progress block goes by
function FM.usable(game, name) return FM.badge(game, name) and FM.user(game, FM.NUMBER[name]) ~= nil end

-- The rows of its party menu. up: in the air or on a roof, where only what has
-- nothing to do with the ground is left
function FM.rows(game, mon, own, up)
  local rows, had = {}, {}
  for _, field in ipairs(own) do
    if field.move == 19 or field.heals or not up then rows[#rows + 1] = field end
    had[field.move] = true
  end
  local more = {}
  for _, name in ipairs({ "FLY", "SURF", "CUT", "STRENGTH", "ROCK_SMASH", "WATERFALL", "WHIRLPOOL", "ROCK_CLIMB", "FLASH", "DIG" }) do
    local move = FM.NUMBER[name]
    local field = not had[move] and (move == 19 or not up) and MenuMoves.field(move)
    if field and FM.can(game, mon, move) and not MenuMoves.refusal(game, field) then more[#more + 1] = field end
  end
  -- (no room for all: the ones it knows that are no use here give way)
  for i = #rows, 1, -1 do
    if #rows + #more <= FM.ROWS then break end
    if not rows[i].heals and MenuMoves.refusal(game, rows[i]) then table.remove(rows, i) end
  end
  for _, field in ipairs(more) do if #rows < FM.ROWS then rows[#rows + 1] = field end end
  return rows
end

return FM
