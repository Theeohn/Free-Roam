-- FREE ROAM / fieldmoves_bw: field moves from the Bag in Black and White (1.9.91), by the rule
-- every other game has (lib/fieldmoves).
--
-- A Pokemon may use a field move it doesn't know when the TM or HM that teaches it is in
-- the Bag and it could learn the move from it. In its menu the move shows only where it would
-- work right now. (These two games ask for no Badge.)

local V = ...
local FM = {}

local Services = require("src.core.game5.Services")
local Inventory = require("src.core.game5.Inventory")
local Member = require("src.core.game5.menu.Member")
local FieldMoves = require("src.core.game5.field.Moves")

FM.NUMBER = { CUT = 15, FLY = 19, SURF = 57, STRENGTH = 70, WATERFALL = 127, DIVE = 291, FLASH = 148, DIG = 91 }
FM.ITEM = { [15] = 420, [19] = 421, [57] = 422, [70] = 423, [127] = 424, [291] = 425, [148] = 397, [91] = 355 }
FM.ROWS = 4

function FM.knows(mon, move)
  for _, m in ipairs(mon and not mon.egg and mon.moves or {}) do if m.id == move then return true end end
  return false
end
local taught = {}
function FM.canLearn(game, mon, move)
  local item = FM.ITEM[move]
  if not mon or mon.egg or not item then return false end
  local key = mon.id .. "/" .. (mon.form or 0) .. "/" .. move
  if taught[key] == nil then
    local ok, yes = pcall(Inventory.learns, game.cart, mon.id, item)
    taught[key] = ok and yes == true
  end
  return taught[key]
end
function FM.can(game, mon, move)
  if FM.knows(mon, move) then return true end
  local item = FM.ITEM[move]
  if not item or not mon or mon.egg then return false end
  local ok, n = pcall(Inventory.count, game.player, item)
  return ok and (n or 0) > 0 and FM.canLearn(game, mon, move)
end
function FM.user(game, move)
  for pass = 1, 2 do
    for slot, mon in ipairs(game.player.party or {}) do
      if pass == 1 and FM.knows(mon, move) or pass == 2 and FM.can(game, mon, move) then return mon, slot end
    end
  end
end
-- what the Story-progress block goes by
function FM.all(game)
  local out = {}
  for name, move in pairs(FM.NUMBER) do out[name] = FM.user(game, move) ~= nil end
  return out
end

-- would it do anything right here?
local function useful(game, move, mon)
  local p = game.player
  local z = game.field:zone(p.map)
  if not z then return false end
  if move == 19 then return z.fly == true or FM.arm ~= nil and FM.arm.OPEN[p.map] == true and FM.arm.refusal(game) == nil
    and V.option("flight", true) ~= false and FM.arm.canFly(mon, game) and true or false end
  if move == 148 then
    local Dark = require("src.core.game5.field.Dark")
    return Dark.uses(game.field, p) and not Dark.lit(p)
  end
  if move == 91 then return Services.exit(game) ~= nil end
  return Services.faces(game) == move
end

function FM.install(wrap, arm)
  FM.arm = arm
  wrap(Services, "user", function(user)
    return function(p, move)
      local mon = user(p, move)
      if mon then return mon end
      local S = arm.state
      local game = S and S.game
      if not game or game.player ~= p or not FM.ITEM[move] then return nil end
      return (FM.user(game, move))
    end
  end)
  wrap(Member, "rows", function(rows)
    return function(game, mon)
      local out = rows(game, mon)
      if not game.field or game.background ~= "field" or type(mon) ~= "table" or mon.egg then return out end
      local S = arm.state
      local up = S ~= nil and (S.fly ~= nil or S.perch ~= nil)
      local known, had, last = 0, {}, 0
      for i, row in ipairs(out) do if type(row) == "table" and row.move then known, had[row.move], last = known + 1, true, i end end
      for _, name in ipairs({ "FLY", "SURF", "CUT", "STRENGTH", "WATERFALL", "DIVE", "FLASH", "DIG" }) do
        local move = FM.NUMBER[name]
        if not had[move] and known < FM.ROWS and (move == 19 or not up) and FM.can(game, mon, move) then
          local ok, yes = pcall(useful, game, move, mon)
          if ok and yes then
            last, known = last + 1, known + 1
            table.insert(out, last, { label = game.battle:move(move).name, move = move, place = last })
          end
        end
      end
      return out
    end
  end)
end

return FM
