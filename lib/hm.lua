-- FREE ROAM / hm: may a field move be used without its Badge? (1.9.9)
--
-- Out of the box, never: the games' own rule stands, and everything here that
-- asks for a Badge (FLIGHT, landing on water to surf, the Story-progress block)
-- asks the engine's own check. But a mod may lift that rule, and then all of
-- Free Roam goes along with it. Two ways to say so, both read each time:
--
--   the mod's own exports, if it is QoL Comp:
--     mod.exports.hmBadges = false                      no Badge is needed
--     mod.exports.hmBadges = function(move) return ... end    false: not for that one
--   or, for any other mod:
--     mod.find("Free-Roam").exports.hmBadges.rule("my_mod", function(move) return ... end)
--
-- move is its name: "FLY", "SURF", "CUT", "STRENGTH", "ROCK_SMASH", "WATERFALL",
-- "WHIRLPOOL", "ROCK_CLIMB". A mod that changes the engine's own Badge check
-- needs neither.

local V = ...

local H = {}
H.ASK = { "qol_comp", "QoL-Comp" }
H.rules = {}

function H.rule(id, fn)
  H.rules[tostring(id)] = type(fn) == "function" and fn or nil
end

local function says(answer, move)
  if type(answer) == "function" then
    local ok, value = pcall(answer, move)
    return ok and value == false
  end
  return answer == false
end

-- true: some mod says that this move needs no Badge
function H.free(move)
  for _, fn in pairs(H.rules) do if says(fn, move) then return true end end
  local find = V.mod and V.mod.find
  if type(find) == "function" then
    for _, id in ipairs(H.ASK) do
      local ok, found = pcall(find, id)
      if ok and type(found) == "table" and type(found.exports) == "table" and says(found.exports.hmBadges, move) then return true end
    end
  end
  return false
end

function H.badge(move, own) return own == true or H.free(move) end

return H
