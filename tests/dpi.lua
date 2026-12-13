-- (1.4.1) every canvas Free Roam draws into to measure (the Pokemon's seat,
-- its wing beat, the rider's own sprite) is made at the game's own pixels,
-- whatever the screen's DPI: a high-DPI screen's default canvas has more
-- pixels than units, and the Pokemon measured bigger than drawn sat you
-- above it
local root = arg[1] or "."
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. what) end end
for _, name in ipairs({ "flight", "ride", "mount", "follow", "gen1", "gen2", "gen3", "smoothscroll", "trail", "touch" }) do
  local f = io.open(root .. "/lib/" .. name .. ".lua")
  if f then
    local src = f:read("*a"); f:close()
    local n = 0
    for line in src:gmatch("[^\n]+") do
      if not line:match("^%s*%-%-") and line:find("newCanvas%s*[,(]") and not line:find("G.newCanvas and") then
        n = n + 1
        check(line:find("dpiscale%s*=%s*1") ~= nil, name .. ": a canvas at the screen's DPI: " .. line)
      end
    end
  end
end
check(passed > 0, "found the canvases")
print(("dpi: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
