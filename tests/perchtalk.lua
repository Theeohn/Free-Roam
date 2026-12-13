-- (1.4.0) on a roof, a rock or a clifftop the follower that came up with you
-- can be talked to (its menu: Ride, Fly); nobody else can, and from the air
-- no one
local root = arg[1] or "."
package.path = "./?.lua;./?/init.lua;" .. root .. "/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local H = require("flight_common")
local passed, failed = 0, 0
local function check(ok, what) if ok then passed = passed + 1 else failed = failed + 1; print("  FAIL " .. what) end end
local opts = { enabled = true, flight = true }
local mod = H.newMod("Free-Roam", opts, {})
local V = H.newV(root, mod, opts, 2)
local F = V.require("flight")
local S = F.state
local facing, followers = "up", { { cellX = 5, cellY = 4 } }
V.flightArm = {
  cell = function() return 5, 5 end,
  facing = function() return facing end,
  followers = function() return followers end,
}
S.phase, S.perch = "idle", nil
check(F.talkBlocked() == false, "on the ground: anyone can be talked to")
S.perch = { kind = "roof" }
check(F.talkBlocked() == false, "on a roof, facing the follower: it can be talked to")
facing = "left"
check(F.talkBlocked() == true, "on a roof, facing anything else: no one")
S.perch, S.phase, facing = nil, "air", "up"
check(F.talkBlocked() == true, "in the air: no one, the follower included")
print(("perchtalk: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
