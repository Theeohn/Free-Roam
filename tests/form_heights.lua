-- (1.5.0) forms with a Pokedex height of their own count by it in TRUE
-- SPECIES (lib/size), not by their species'. Standalone:
--   lua tests/form_heights.lua            (from the mod's folder)
local function chunk(path, ...) return assert(loadfile(path))(...) end
local Data = chunk("lib/ride_data.lua")
local V = {
  require = function(name) if name == "ride_data" then return Data end end,
  option = function(_, d) return d end,
  flightArm = nil,
}
local Z = chunk("lib/size.lua", V)
local function check(ok, what) if not ok then error("FAIL: " .. what, 0) end end

-- base species by number (the arm's national) and forms by sprite id / slot
V.flightArm = { national = function(m) return m.dex end }
check(Z.heightIn({ species = "RAICHU", dex = 26 }) == 31, "Raichu 2'07\"")
check(Z.heightIn({ species = "RAICHU_ALOLA", dex = 26 }) == 28, "Alolan Raichu 2'04\"")
check(Z.carries({ species = "RAICHU", dex = 26 }, "fly") == true, "Raichu carries in the air")
check(Z.carries({ species = "RAICHU_ALOLA", dex = 26 }, "fly") == false, "Alolan Raichu is too small to fly")
check(Z.heightIn({ species = "WISHIWASHI_SCHOOL", dex = 746 }) == 323, "Wishiwashi School 8.2 m")
check(Z.heightIn({ species = 1177, dex = 26 }) == 28, "Alolan Raichu by engine slot")
-- Generation X still counted
check(Z.heightIn({ species = "BROWT", dex = 1026 }) == 12, "Browt 0.3 m")
check(Z.heightIn({ species = "SHENGONG", dex = 1034 }) == 59, "Shengong 1.5 m")
-- every base species 1-1034 has a height
for n = 1, 1034 do check(Data.heightDm[n] and Data.heightDm[n] > 0, "height for #" .. n) end
print("form_heights: ok")
