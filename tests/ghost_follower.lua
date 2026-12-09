-- The party follower never blocks the player (1.1.4): Gen 1 and Gen 2 arms'
-- own cell checks (free walk, landing, landing on the water), with the
-- engine's real Collision, PikachuFollower and NPC. Covers the follower out
-- of sight (a flight, a perch, a surf ride, Vivid Worlds OG's recall), the
-- Yellow turn counter (wPikachuCollisionCounter) holding Pikachu solid,
-- Untamed Tohjo's npc remade by a map reload without its passable flag, and
-- Yellow's own scenes, where Pikachu stays solid as on the cart.
--   luajit ghost_follower.lua <mod dir>
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local dir = assert(arg[1])
package.loaded["src.render.SpriteRenderer"] = setmetatable({ new = function()
  return setmetatable({}, { __index = function() return function() end end })
end }, { __index = function() return function() end end })

local pass, fail = 0, 0
local function check(cond, msg)
  if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. msg) end
end

local opts = { enabled = true, analog = true, diagonals = true, follower = "free" }
local function newV()
  local V = { option = function(k, d) local v = opts[k]; if v == nil then return d end; return v end,
    warnOnce = function(l, e) print("WARN", l, e) end, warn = function(l, e) print("WARN", l, e) end }
  V.try = function(l, fn, ...)
    local ok, a, b, c = pcall(fn, ...)
    if not ok then print("WARN", l, a); return nil end
    return a, b, c
  end
  local modules = {}
  V.require = function(name)
    if modules[name] then return modules[name] end
    local m = assert(loadstring(assert(io.open(dir .. "/lib/" .. name .. ".lua")):read("*a"), name))(V)
    modules[name] = m
    return m
  end
  V.core = V.require("core")
  V.subpixel = { x = 0, y = 0 }
  return V
end

-- ------- lib/follow on its own ----------------------------------------------
do
  local V = newV()
  local Follow = V.require("follow")
  local pika = { pikachuFollower = true }
  local un = { def = { sprite = "OWM_FOLLOWER_SLOT" } }
  local man = { def = { sprite = "SPRITE_YOUNGSTER" } }
  check(Follow.passesPlayer(pika, {}), "the engine's follower lets the player through")
  check(Follow.passesPlayer(un, {}), "Untamed Tohjo's follower lets the player through")
  check(not Follow.passesPlayer(man, {}), "an ordinary npc does not")
  check(not Follow.passesPlayer({}, {}), "a bare table does not")
  local PF = require("src.world.PikachuFollower")
  check(not Follow.passesPlayer(pika, { pikachuBillsScene = true }), "Bill's House: Pikachu is solid")
  check(not Follow.passesPlayer(pika, { pikachuFanClubScene = true }), "the Fan Club: Pikachu is solid")
  check(not Follow.passesPlayer(pika, { pikachuPewterSleepScene = true }), "Pewter's nap: Pikachu is solid")
  check(PF ~= nil, "PikachuFollower loaded")
  -- blocker: Collision.occupied's shape, less the follower
  local p = { cellX = 5, cellY = 5 }
  local list = { p, { pikachuFollower = true, cellX = 4, cellY = 5 },
    { def = { sprite = "X" }, cellX = 6, cellY = 5, passable = true },
    { def = { sprite = "X" }, cellX = 5, cellY = 4 },
    { def = { sprite = "X" }, cellX = 9, cellY = 9, moving = false, targetX = 5, targetY = 6 } }
  check(Follow.blocker(list, 4, 5, p, {}) == nil, "blocker: the follower's cell is open")
  check(Follow.blocker(list, 6, 5, p, {}) == nil, "blocker: a passable npc's cell is open")
  check(Follow.blocker(list, 5, 4, p, {}) == list[4], "blocker: an npc's cell is shut")
  check(Follow.blocker(list, 5, 6, p, {}) == list[5], "blocker: a target cell is shut (Gen 1's rule)")
  check(Follow.blocker(list, 5, 6, p, {}, true) == nil, "blocker: a still npc's stale target is open (Gen 2's rule)")
end

-- ------- Untamed Advanced made anew (a reload of the mods) ---------------------
do
  local V = newV()
  local Follow = V.require("follow")
  local field = { calls = 0 }
  field.update = function() field.calls = field.calls + 1 end
  local function newUA()
    local actor = { active = true, cellX = 3, cellY = 3, px = 48, py = 48, draw = function() end }
    return { FOLLOWER = actor, Field = field, Follower = { ANIMS = {} } }
  end
  local ua = newUA()
  V.mod = { find = function(_, id) if id == "untamed_advanced" then return { exports = { engine = ua } } end end }
  local tick = Follow.untamedAdvanced()
  tick()
  local wrapped1 = field.update
  check(wrapped1 ~= nil and field.update ~= nil, "UA: the field's update wrapped")
  -- the mods reloaded: Untamed Advanced wraps the field's update around ours
  local ua2 = newUA()
  ua = ua2
  local inner2 = field.update
  field.update = function(...) return inner2(...) end
  for _ = 1, 121 do tick() end
  check(field.update ~= wrapped1, "UA reloaded: ours made again, outside it")
  local before = field.calls
  field.update()
  check(field.calls == before + 1, "UA reloaded: the game's update runs once a frame")
end

-- ------- Gen 1: the real arm, Collision, PikachuFollower and NPC --------------
do
  local V = newV()
  local GameVersion = require("src.core.GameVersion")
  GameVersion.isYellow = function() return true end
  local arm = assert(loadstring(assert(io.open(dir .. "/lib/gen1.lua")):read("*a")))(V)
  arm.install()
  local I = arm._internal
  local PF = require("src.world.PikachuFollower")
  PF.setShouldSpawn(function() return true end)
  local NPC = require("src.world.NPC")
  local data = { sprites = { SPRITE_PIKACHU = { id = "SPRITE_PIKACHU" }, OWM_FOLLOWER_SLOT = { id = "OWM" },
    SPRITE_YOUNGSTER = { id = "Y" } }, field = { ledges = {} } }
  local map = { id = "ROUTE_1", def = { tileset = "OVERWORLD" } }
  function map:inBounds() return true end
  function map:isWalkableCell() return true end
  function map:isWaterCell() return false end
  function map:cellTile() return 0 end
  local held = {}
  local p = { cellX = 30, cellY = 30, px = 480, py = 480, facing = "right", moving = false }
  local game = { data = data, save = { flags = {} }, input = { isDown = function(_, k) return held[k] == true end } }
  local ow = { map = map, player = p, npcs = {}, entities = { p }, scriptMoves = {} }
  PF.onMapEntered(game, ow)
  require("src.core.Game").overworld = ow
  local pika = PF.current(ow)
  check(pika ~= nil, "gen1: Pikachu made")
  pika.cellX, pika.cellY, pika.px, pika.py = 29, 30, 464, 480
  -- Untamed Tohjo's follower, as a map reload remakes it: no passable flag
  local un = NPC.new(data, map.id, { index = 7, sprite = "OWM_FOLLOWER_SLOT", movement = 6, x = 31, y = 30 })
  un.passable = nil
  ow.npcs[#ow.npcs + 1] = un; ow.entities[#ow.entities + 1] = un
  -- an ordinary person, who still blocks
  local kid = NPC.new(data, map.id, { index = 8, sprite = "SPRITE_YOUNGSTER", movement = "STAY", x = 30, y = 29 })
  ow.npcs[#ow.npcs + 1] = kid; ow.entities[#ow.entities + 1] = kid

  -- the turn counter holds Pikachu solid (pressing left from a stand)
  pika.passable = false
  check(I.blockedCell(ow, p, 29, 30) == nil, "gen1: a solid Pikachu does not block the free walk")
  check(I.blockedCell(ow, p, 31, 30) == nil, "gen1: Tohjo's remade follower does not block")
  check(I.blockedCell(ow, p, 30, 29) == "entity", "gen1: a person still blocks")
  check(V.flightArm.landable(29, 30), "gen1: a flight may land on Pikachu's cell")
  check(V.flightArm.landable(31, 30), "gen1: a flight may land on Tohjo's follower's cell")
  check(not V.flightArm.landable(30, 29), "gen1: a flight may not land on a person")
  -- Yellow's own scene: Pikachu stands still and solid, as on the cart
  ow.pikachuBillsScene = true
  check(I.blockedCell(ow, p, 29, 30) == "entity", "gen1: Bill's House Pikachu blocks")
  ow.pikachuBillsScene = nil

  -- the engine's own counter, run through the arm's wrapped update: while
  -- ours (FREE), Pikachu is left passable, so a grid step passes too
  ow.pikachuCollisionCounter = 8
  held.left = true
  PF.update(game, ow)
  local npc = PF.current(ow)
  check(npc and npc.passable == true, "gen1: the free follower is passable after the engine's update")
  check(un.passable == true, "gen1: Tohjo's follower made passable again")
  held.left = nil

  -- hidden by the flight: made passable while it waits
  npc.passable = false
  local F = V.require("flight")
  F.hideFollowers()
  check(npc.passable == true, "gen1: a follower the flight hides is passable")
  F.showFollowers()
end

-- ------- Gen 2: the real arm, with a stub world ------------------------------
do
  local World = { pollInput = function() end, stepBody = function() end, draw = function() end }
  package.loaded["src.world.gen2.World"] = World
  local V = newV()
  local arm = assert(loadstring(assert(io.open(dir .. "/lib/gen2.lua")):read("*a")))(V)
  arm.install()
  local I = arm._internal
  local map = { id = 1 }
  function map:inBounds() return true end
  function map:isWalkable() return true end
  function map:cellCollision() return 0 end
  local p = { cellX = 4, cellY = 4, px = 64, py = 64, facing = "down" }
  local fol = { pikachuFollower = true, follower = true, cellX = 3, cellY = 4, passable = false }
  local un = { def = { sprite = "OWM_FOLLOWER_SLOT" }, cellX = 5, cellY = 4 }
  local kid = { def = { sprite = "SPRITE_YOUNGSTER" }, cellX = 4, cellY = 3 }
  local npcs = { fol, un, kid }
  local w = setmetatable({ map = map, player = p, npcs = npcs, entities = { p, fol, un, kid },
    busy = function() return false end }, { __index = World })
  function w:npcAt(cx, cy)
    for _, n in ipairs(self.npcs) do if n.cellX == cx and n.cellY == cy then return n end end
    return nil
  end
  check(I.blockedCell(w, p, 3, 4) == nil, "gen2: a solid follower does not block the free walk")
  check(I.blockedCell(w, p, 5, 4) == nil, "gen2: Tohjo's remade follower does not block")
  check(I.blockedCell(w, p, 4, 3) == "entity", "gen2: a person still blocks")
end

print(("ghost_follower: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
