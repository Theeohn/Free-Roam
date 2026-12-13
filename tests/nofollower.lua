-- (1.4.0) riding, FLIGHT and the surf ride need a follower mod's art: with
-- none installed nothing resolves, and the party icons never stand in
local root = arg[1] or "."
package.path = "./?.lua;./?/init.lua;" .. root .. "/tests/?.lua;" .. package.path
local H = require("flight_common")
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. what) end end
local mod = { find = function() return nil end, log = { warn = function() end, info = function() end, error = function() end } }
for gen = 1, 3 do
  local V = H.newV(root, mod, { realMounts = true }, gen)
  local M = V.require("mount")
  for _, src in ipairs(M.ORDER[gen]) do
    check(src ~= M.SOURCES.iconGen1 and src ~= M.SOURCES.iconGen2 and src ~= M.SOURCES.iconGen3,
      "gen" .. gen .. ": no party icon in the art order")
  end
  check(M.resolve(gen, { data = {} }, { species = 6, hp = 1, maxHp = 1, dvs = {} }) == nil,
    "gen" .. gen .. ": no follower mod, no art")
end
print(("nofollower: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
