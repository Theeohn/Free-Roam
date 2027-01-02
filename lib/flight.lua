-- FREE ROAM / flight: FLIGHT, free flying off the grid (1.0.0).
--
-- With the FLIGHT option on, choosing FLY from the party menu asks FLIGHT or
-- MAP. MAP is the game's own FLY (the town map). FLIGHT: the player climbs
-- onto the Pokemon it was chosen for and flies over the overworld in any
-- direction -- a full 360 on a stick, true
-- 45-degree diagonals on the d-pad, keys and WASD, under the same STICK 360 /
-- KEY DIAGONALS / TOUCHPAD options the walk uses. Choosing FLY again while
-- airborne opens the game's own town map, so fast travel is never lost.
--
--   B            land: straight down, where the ground below can be walked
--                on, or onto a roof or a rock in the water (a perch);
--                anywhere else the ride dips and rises again
--   (1.5.0: A held no longer speeds you up; there is no burst)
--   START        the menu, as on foot (saving waits until you land)
--
-- What can be landed on is what can be walked on, judged by the tile's own
-- properties (its collision / behaviour data, never a list of places), so a
-- mod's new map works with no extra support: no water, wall, tree, ledge,
-- door, warp tile or person, no ice, current or whirlpool. With GameShark's
-- WALL WALK cheat on, anywhere on the map.
--
-- Perches: a whole roof cell, or a whole cell of rock standing in the water,
-- can be landed on too (each arm's perchKind says which cells are; never a
-- part-cell). On a perch the player walks only onto cells of the same kind,
-- so a roof's edges hold them; FLY takes off again. Nothing on the ground
-- reaches a perched player (as in the air), the follower waits hidden, and
-- a save made there goes on in that very place (see F.restand).
--
-- Nothing else about the world moves: the grid is still the game. While
-- airborne no step lands (no grass, warp, door, script, trainer or wild
-- battle -- the engine's, or a follower mod's touch battles), map edges are
-- crossed through the engine's own connection code, the camera and the view
-- are the engine's, and the moment anything else takes the player (the
-- game's own Fly, a warp, a blackout) the flight simply ends.
--
-- This module is generation-neutral. Each arm (lib/gen1, lib/gen2, lib/gen3)
-- hands it an adapter -- V.flightArm -- for the things only that engine
-- knows: the live player, its map's bounds and cells, crossing an edge,
-- closing its menus and drawing. Every entry point is pcall-guarded; a
-- failure ends the flight on the spot and leaves the walk untouched.

local V = ...
local C = V.core or V.require("core")
local Mount = V.require("mount")

local F = {}
F.Mount = Mount

local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local CELL = 16
F.CRUISE = 28             -- px the mount flies above the ground (a tile higher than 12)
F.RISE_FRAMES = 20        -- takeoff and touchdown, frames
F.PACE = C.FLY_TILES * 16 / 60   -- px per frame: 7 tiles a second (the bicycle's is 7.5)
-- (TRUE PACE slows a flight as it slows a run)
function F.pace() return F.PACE * C.mountFactor(V.option("truePace", false) == true) end
F.BOB = 1                 -- px the ride rises on the wing beat (art whose body holds still)
F.SHIFT_MAX = 3           -- px: a body shift between wing frames larger than this is a wing, not the body
F.DIP_FRAMES = 18         -- B where no landing is allowed: down and back up
F.DIP_DEPTH = 6           -- px of that dip
F.SHADOW_RISE = 7         -- px above the tile's bottom the shadow sits: on the cell you would land on

local r2 = Mount.r2

-- ------- state --------------------------------------------------------------

local S = {
  phase = "idle",   -- idle | rise | air | descend
  surf = nil,       -- the surf ride (below)
  perch = nil,      -- on a roof / rock / clifftop: { kind = "roof" | "rock" | "top", mapKey }
  t = 0,            -- 0 on the ground .. 1 at cruise
  clock = 0,
  mon = nil, species = nil, art = nil, artIndex = nil,
  x = nil, z = nil, -- the body: the player's centre, world px of this map
  facing = "down",
  target = nil,     -- { x, z, cx, cy } the spot a descent glides to
  mapKey = nil,
  game = nil,
}
F.state = S

-- The surf ride: surfing, the Pokemon you surf on is drawn under you, part
-- of it in the water, you seated on its back -- the same art as a flight.
local SR = { on = false, mon = nil, art = nil, geo = nil, clock = 0, pending = nil, failed = false }
S.surf = SR
F.SURF_SINK = 0.4         -- of the art's height at most, under the water line
F.SURF_SINK_MIN = 2       -- px
F.SURF_SINK_MAX = 12      -- px
F.SURF_WATERLINE = 3      -- px above the tile's bottom edge the water cuts the art
F.SURF_MENU_FRAMES = 600  -- a party-menu SURF pick counts as the surfer this long
local dropSurf                   -- (below, with the surf ride)

-- The ground ride (1.2.1, lib/ride): riding the Pokemon that follows you, on
-- foot -- drawn under you as the surf ride is, at ground level. lib/ride
-- owns it (when it starts and ends, the pace); this module draws it.
local RD = { on = false, mon = nil, art = nil, geo = {}, clock = 0 }
F.groundRide = RD
local frameNo = 0                -- frames F.frame has seen
function F.stepFrame() frameNo = frameNo + 1 end     -- (lib/mount_ds: F.frame isn't run there)

function F.enabled() return V.option("flight", true) == true end
function F.airborne() return S.phase ~= "idle" end
function F.perched() return S.perch ~= nil end
-- in the air or on a perch: out of the ground's reach either way
function F.aloft() return S.phase ~= "idle" or S.perch ~= nil end
-- (1.4.0) is a follower on the cell the player faces? (on a perch it came
-- up with you, and can be talked to: its menu's Ride and Fly)
function F.facingFollower()
  local A = V.flightArm
  if not (A and A.cell and A.facing and A.followers) then return false end
  local okC, cx, cy = pcall(A.cell)
  local okF, f = pcall(A.facing)
  local okL, list = pcall(A.followers)
  if not (okC and cx and okF and okL and type(list) == "table") then return false end
  local d = ({ up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } })[f]
  if not d then return false end
  for _, npc in ipairs(list) do
    if type(npc) == "table" and npc.cellX == cx + d[1] and npc.cellY == cy + d[2] then return true end
  end
  return false
end
-- (1.5.0) The A press is wrapped by every mod that answers it, and the
-- outermost wrapper answers first: a follower mod (Vivid Worlds OG, Wilds of
-- Hoenn) that wrapped it after Free Roam asked the follower's menu before
-- the flight's "nobody is talked to from the sky" ever ran, and at a map
-- seam, where the follower is made anew, you could turn round in the air
-- and talk to it. Each arm registers its A press here; Free Roam puts its
-- own check back outermost whenever something has wrapped over it.
local talkGuards = {}
function F.guardTalk(owner, key, blocked)
  if type(owner) ~= "table" or type(owner[key]) ~= "function" then return end
  local g = { owner = owner, key = key, blocked = blocked, wraps = 0 }
  local function install()
    local inner = owner[key]
    g.fn = function(...)
      if F.talkBlocked() then return g.blocked end
      return inner(...)
    end
    owner[key] = g.fn
    g.wraps = g.wraps + 1
  end
  g.install = install
  install()
  talkGuards[#talkGuards + 1] = g
end
-- every frame: still outermost? (a few times at most, so two mods that both
-- insist on the top can't fight each other forever)
function F.keepTalkGuarded()
  for i = 1, #talkGuards do
    local g = talkGuards[i]
    if g.owner[g.key] ~= g.fn and g.wraps < 6 and type(g.owner[g.key]) == "function" then
      g.install()
    end
  end
end
-- (1.4.0) may the player talk to what's in front of them? Never from the
-- air; from a roof, a rock or a clifftop only to the follower beside them
function F.talkBlocked()
  if S.phase ~= "idle" then return true end
  if S.perch == nil then return false end
  return not F.facingFollower()
end
-- the follower is out of sight: in the air, or surfing on that very Pokemon
-- (lib/flight's surf ride: one Haunter, not one under you and one behind),
-- or under you on the ground ride. (1.3.2: on a roof, a rock or a clifftop
-- it's back out with you, as after any landing; 1.3.1 kept it in its ball
-- until you came down.)
-- (1.3.4) on or under the water, whatever draws the surfing (the ride, the
-- game's own sprite, a player-sprite mod). A follower comes with you there
-- only if it knows SURF or can be taught it, and it isn't the Pokemon you
-- are surfing on (surfFrame decides: S.waterAway)
function F.swimming()
  local A = V.flightArm
  if not (A and A.surfing) or V.option("enabled", true) == false then return false end
  local ok, yes = pcall(A.surfing)
  return ok and yes == true
end
function F.waterHides() return F.swimming() and S.waterAway ~= false end
function F.followersAway()
  return S.phase ~= "idle" or RD.on or F.waterHides()
end
function F.visible() return S.phase ~= "idle" or S.surf.on or (RD.on and RD.art ~= nil) end
-- the player sits on a Pokemon's back on the ground (the surf ride or the
-- ground ride): the arms draw the on-foot sprite, standing
function F.groundRiding() return RD.on and RD.art ~= nil and S.phase == "idle" end
function F.seated() return S.surf.on or F.groundRiding() end
function F.phase() return S.phase end

V.airborne = F.airborne
V.aloft = F.aloft
V.followersAway = F.followersAway

local function arm() return V.flightArm end

local function emit(name, payload)
  local mod = V.mod
  local ev = mod and mod.events
  if type(ev) == "table" and type(ev.emit) == "function" then
    pcall(ev.emit, ev, "mod." .. tostring(mod.id or "Free-Roam") .. "." .. name, payload)
  end
  -- (Free Roam's own achievements, lib/achievements: told directly, so they
  -- never depend on the event bus's order)
  local ach = V.ach
  if ach and ach.on then V.try("ach." .. name, ach.on, name, payload) end
end

-- ------- the altitude, the bob and the mount's grow -------------------------

local function ease(t)
  t = max(0, min(1, t))
  return t * t * (3 - 2 * t)
end

-- The art's own body shift between its two wing frames, for the heading
-- being flown: px its body sits LOWER on the current frame than on its
-- first (beat 0) frame (most overworld art draws a walk frame a pixel or two
-- down), measured from the art itself (drawRide), or nil when not measured.
-- Art may show more than two frames (Vivid Worlds OG's walk: walkA, stand,
-- walkB, stand -- beats 1, 0, 2, 0); each beat is measured against beat 0.
local function headingGeo() return S.geo and S.geo[S.facing] end
local function bodyShift(beat)
  local geo = headingGeo()
  if not geo or not beat or beat == 0 then return nil end
  if geo.shifts then return geo.shifts[beat] end
  if beat == 1 then return geo.shift end
  return nil
end
-- whether the art moves its own body on any frame of this heading
local function artMoves()
  local geo = headingGeo()
  if not geo then return false end
  if geo.shifts then
    for _, d in pairs(geo.shifts) do if d ~= 0 then return true end end
    return false
  end
  return geo.shift ~= nil and geo.shift ~= 0
end

-- the ride's own bob this frame: every frame but the first lifts the whole
-- ride a pixel -- unless the art already moves its body between its frames,
-- in which case that movement IS the bob (the rider rides it, see
-- F.riderShift)
function F.bob()
  local art = S.art
  if S.phase ~= "air" or not art or (art.beat or 0) == 0 then return 0 end
  if artMoves() then return 0 end
  return F.BOB
end

-- px the rider is moved down this frame to stay on the mount's body: the
-- art's own body shift on this frame (climbing and landing too: the wings
-- beat all the way)
function F.riderShift()
  local art = S.art
  if S.phase == "idle" or not art then return 0 end
  return bodyShift(art.beat) or 0
end

-- px above the ground the mount's feet are drawn, this frame: whole pixels,
-- the same number the rider rides on (lib/flight drawRide), so the two
-- always move together. The bob is the wing beat itself (F.bob; art that
-- animates itself, PMD, does not bob), and the ride dips when B is pressed
-- where no landing is allowed.
-- px B's dip takes off the altitude this frame
function F.dipDepth()
  if S.phase ~= "air" or not S.dip or S.dip <= 0 then return 0 end
  local k = (F.DIP_FRAMES - S.dip) / F.DIP_FRAMES
  return F.DIP_DEPTH * math.sin(math.pi * k)
end
-- (1.6.0) being drawn for a 3D field (lib/depth)? The ride is then a picture
-- on its own ground line, and the field stands it at its height
local function inDepth()
  local D = V.depth
  return D ~= nil and D.state.capturing == true
end
function F.altitude()
  if S.phase == "idle" then return 0 end
  if inDepth() then return F.bob() end
  local a = floor(F.CRUISE * ease(S.t) + 0.5)
  if S.phase == "air" then
    a = a + F.bob()
    a = a - floor(F.dipDepth() + 0.5)
  end
  return a
end

-- the mount's size during takeoff and touchdown (it grows out from under the
-- rider and shrinks back), two-decimal
function F.growth()
  if S.phase == "idle" then return 0 end
  return r2(0.35 + 0.65 * ease(min(1, S.t * 1.6)))
end

-- ------- the landing rules --------------------------------------------------

-- GameShark's WALL WALK cheat: on, anything on the map can be landed on
function F.wallWalk()
  local found = Mount.find("GameShark")
  local list = found and found.exports.list
  if type(list) ~= "function" then return false end
  local ok, rows = pcall(list, S.game)
  if not ok or type(rows) ~= "table" then return false end
  for _, row in ipairs(rows) do
    if type(row) == "table" and row.effect == "walk" then return row.enabled == true end
  end
  return false
end

-- (1.6.3) ground the 3D field on screen draws higher than it stands people on
-- (lib/depth): a clifftop no path leads up to. Any game, any map.
local function raised(cx, cy)
  local D = V.depth
  if not (D and D.raised) then return false end
  local ok, yes = pcall(D.raised, cx, cy)
  if not ok then V.warnOnce("flight.raised", yes) end
  return ok and yes == true
end

-- ...and a cell under the back of a building's roof, come to from above
local function eave(cx, cy)
  local D = V.depth
  if not (D and D.eave) or S.phase == "idle" and not (S.perch and S.perch.kind == "roof") then return false end
  local ok, yes = pcall(D.eave, cx, cy)
  if not ok then V.warnOnce("flight.eave", yes) end
  return ok and yes == true
end

function F.landable(cx, cy)
  local A = arm()
  if not A then return false end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return false end
  if raised(cx, cy) or eave(cx, cy) then return false end   -- (1.6.3) a top or a roof: F.perchKind's
  if F.wallWalk() then return true end
  local ok, yes = pcall(A.landable, cx, cy)
  return ok and yes == true
end

-- A perch at (cx, cy): "roof" (a whole roof cell), "rock" (a rock you can
-- stand on) or "top" (a clifftop: a mountain's flat rock top that can't be
-- walked onto), else nil. The arm reads its tile data (lib/gen*).
function F.perchKind(cx, cy)
  local A = arm()
  if not (A and A.perchKind) then return nil end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return nil end
  local ok, kind = pcall(A.perchKind, cx, cy)
  if not ok then
    V.warnOnce("flight.perch_kind", kind)
    return nil
  end
  if kind == "roof" or kind == "rock" or kind == "top" then return kind end
  if eave(cx, cy) then return "roof" end
  -- (1.6.3) open ground up on a clifftop, where the 3D field has it raised
  if raised(cx, cy) then
    if F.wallWalk() then return "top" end
    local okL, yes = pcall(A.landable, cx, cy)
    if okL and yes == true then return "top" end
    if S.perch and S.perch.kind == "top" then
      -- (somebody stepping onto your cell doesn't drop you through it)
      local okC, px, py = pcall(A.cell)
      if okC and px == cx and py == cy then return "top" end
    end
  end
  return nil
end

-- (1.6.3) Is (tx, ty) a way in -- a door, a cave's mouth -- come to from
-- behind? They open to the south, and what stands north of one is the building
-- or the rock it leads into: from there you'd be on its roof or its clifftop,
-- never at its door. No walk goes in that way, whatever the view (and with
-- WALL WALK on). Over a doorway a 3D field's roof covers, you walk on.
-- The arm says what a way in is (Arm.entrance); each asks this for its steps.
function F.behindEntrance(fx, fy, tx, ty)
  if not (fy and ty) or ty <= fy then return false end
  local A = arm()
  if not A then return false end
  if not A.entrance then
    V.warnOnce("flight.entrance", "this game's arm has no Arm.entrance: its doors can be walked into from above")
    return false
  end
  local ok, yes = pcall(A.entrance, tx, ty)
  if not (ok and yes == true) then return false end
  return not (S.perch and F.perchKind(tx, ty) == S.perch.kind)
end

-- A water cell the body may touch down on and begin surfing at once: the
-- arm's own tile check, true only with a party mon that can surf -- taught
-- it, or a mod's own way in (the same fieldmove.eligibility chain the
-- party menu's own SURF row already asks, so QoL Comp and the like just
-- work here too). Never a rock or a roof (F.perchKind already claims those)
-- and never where F.landable already says yes.
function F.surfLandable(cx, cy)
  local A = arm()
  if not (A and A.surfLandable) then return false end
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) then return false end
  local ok, yes = pcall(A.surfLandable, cx, cy)
  return ok and yes == true
end

-- Perched: may the player step onto (cx, cy)? Only onto a cell of the same
-- kind (a roof's edges hold them; a rock is a cell to stand on), or anywhere
-- with GameShark's WALL WALK on. nil when not perched.
-- From a clifftop the player may also walk on onto the same top where it
-- can be walked on (the arm's topGround: never down a cliff or a ledge),
-- which ends the perch there.
function F.perchAllows(cx, cy)
  local P = S.perch
  if not P then return nil end
  local A0 = arm()
  local okC, fx, fy = false, nil, nil
  if A0 and A0.cell then okC, fx, fy = pcall(A0.cell) end
  if okC and fx and F.behindEntrance(fx, fy, cx, cy) then return false end
  if F.wallWalk() then return true end
  -- (1.6.3) a clifftop in 3D: never a step down off it, or up onto the next
  local level = nil
  if P.kind == "top" and okC and fx and V.depth and V.depth.sameLevel then
    level = V.depth.sameLevel(fx, fy, cx, cy)
    if level == false then return false end
  end
  -- an arm may keep two perches of one kind apart (Gen 2: a radio tower's
  -- top and the roof of the building beside it)
  if A0 and A0.perchStep then
    if okC and fx then
      local okS, yes = pcall(A0.perchStep, fx, fy, cx, cy)
      if okS and yes == false then return false end
    end
  end
  if F.perchKind(cx, cy) == P.kind then return true end
  if P.kind == "top" then
    local A = arm()
    if A and A.topGround then
      local ok, yes = pcall(A.topGround, cx, cy)
      if ok and yes == true then return F.topGo(cx, cy) end
    end
    -- (1.6.3: ground on that level the 3D field does stand people on)
    if P.raised and level and F.landable(cx, cy) then return F.topGo(cx, cy) end
  end
  return false
end

-- The nearest cell to (x, z) that can be landed on, at most `radius` cells
-- away, nearest first (ties: the one the body leans toward). Pure apart from
-- the `can` verdict. Returns cx, cy or nil.
function F.nearestLanding(x, z, radius, can)
  local cx0, cy0 = floor(x / CELL), floor(z / CELL)
  if can(cx0, cy0) then return cx0, cy0 end
  for r = 1, radius do
    local best, bestD = nil, math.huge
    for dy = -r, r do
      for dx = -r, r do
        if max(abs(dx), abs(dy)) == r then
          local cx, cy = cx0 + dx, cy0 + dy
          local ex, ez = cx * CELL + 8 - x, cy * CELL + 8 - z
          local d = ex * ex + ez * ez
          if d < bestD and can(cx, cy) then best, bestD = { cx, cy }, d end
        end
      end
    end
    if best then return best[1], best[2] end
  end
  return nil
end

-- ------- saving -------------------------------------------------------

F.SAVE_RADIUS = 24        -- cells searched for ground beside a roof that can't be stood on any more

-- real ground: a cell the game itself lets a player stand on
local function realGround(cx, cy)
  local A = arm()
  local okB, inside = pcall(A.inBounds, cx, cy)
  if not (okB and inside) or raised(cx, cy) then return false end
  local ok, yes = pcall(A.landable, cx, cy)
  return ok and yes == true
end

-- Where the player is up on something, for the save: { map, x, y, facing, kind }
function F._upNow()
  local A = arm()
  if not A or S.phase ~= "idle" then return nil end
  local stray = A.stray and A.stray()
  local aside = not S.perch and not stray and F._asideNow()
  if not (S.perch or stray or aside) then return nil end
  local cx, cy = A.cell()
  return { map = A.mapKey(), x = cx, y = cy, facing = A.facing(), kind = S.perch and S.perch.kind or nil,
    stray = stray or nil, aside = aside or nil }
end
-- ...with the cell the save itself says
function F._keepUp(up)
  local save = V.mod and V.mod.save
  if not (save and type(save.set) == "function") then return end
  local A = arm()
  if up and A then
    up.gmap = A.mapKey()
    up.gx, up.gy = A.cell()
  end
  pcall(save.set, save, "up", up or false)
end
-- A game loaded: standing where it was saved again, up on the roof or the rock. Only from the
-- very cell the save has, and only if one can still stand up there.
F.RESTAND_FRAMES = 180    -- (a 3D field's roofs take a moment to be there)
function F.restand()
  local ok, up = pcall(function() return V.mod.save:get("up") end)
  S.restand = ok and type(up) == "table" and { up = up, left = F.RESTAND_FRAMES } or nil
  F._restandTry()
end
function F._restandTry()
  local r, A = S.restand, arm()
  if not (r and A) then return end
  r.left = r.left - 1
  local up = r.up
  local okC, cx, cy = pcall(A.cell)
  if r.left <= 0 or not (okC and cx) then
    if r.left <= 0 then
      S.restand = nil
      -- (there, but what it stood on can't be stood on now: beside it)
      if r.there and okC and cx and A.mapKey() == up.map then
        local x, y = F.nearestLanding(up.x * CELL + 8, up.y * CELL + 8, F.SAVE_RADIUS, realGround)
        if x then V.try("flight.land", A.land, x, y, up.facing) end
      end
    end
    return
  end
  if S.phase ~= "idle" or S.perch then S.restand = nil return end
  if not r.there then
    -- (a map only this mod has, and the game went on somewhere else)
    if up.stray and A.mapKey() ~= up.map then
      S.restand = nil
      if A.goStray then V.try("flight.go_stray", A.goStray, up.x, up.y, up.facing) end
      V.try("flight.followers_place", A.placeFollowers)
      return
    end
    if A.mapKey() ~= up.gmap or cx ~= up.gx or cy ~= up.gy then S.restand = nil return end
    r.there = true
    if up.stray and not up.kind then S.restand = nil return end
  end
  if A.mapKey() ~= up.map then S.restand = nil return end
  if up.aside then
    S.restand = nil
    V.try("flight.land", A.land, up.x, up.y, up.facing)
    F._setAside(up.map)
    V.try("flight.followers_place", A.placeFollowers)
    return
  end
  local kind = F.perchKind(up.x, up.y)
  if kind == nil or kind ~= up.kind then return end
  S.restand = nil
  V.try("flight.prepare", A.prepare)
  S.target = { perch = kind }
  V.try("flight.land", A.land, up.x, up.y, up.facing)
  F._perchHere(kind)
end

-- ------- perches: the walk's edges ------------------------------------------------

-- On a perch the player steps only onto cells of the same kind. The engine's
-- own grid step and the free walk both ask the movement.collision chain (Gen
-- 1 and Gen 2; Gen 3's arm wraps its Collision.canEnter instead); this link
-- joins it only while the player is perched, so the walk costs nothing more
-- the rest of the time.
local function notPlayer() return false end
local function perchLink(nxt, allowed, ctx, ...)
  local r = nxt(allowed, ctx, ...)
  if S.perch and type(ctx) == "table" then
    local A = arm()
    local okP, mine = pcall(A and A.isPlayer or notPlayer, ctx.mover)
    if okP and mine and tonumber(ctx.toX) and tonumber(ctx.toY) then
      local ok = F.perchAllows(ctx.toX, ctx.toY) == true
      if not ok then ctx.reason = "perch" end
      return ok
    end
  -- (on foot on a range nobody walks to: F.footStep)
  elseif r and S.high and type(ctx) == "table" then
    local A = arm()
    local okP, mine = pcall(A and A.isPlayer or notPlayer, ctx.mover)
    if okP and mine and tonumber(ctx.toX) and tonumber(ctx.toY) and not F.footStep(ctx.toX, ctx.toY) then
      ctx.reason = "story"
      return false
    end
  end
  return r
end
local unhookPerch = nil     -- the chain's remover while the link is in
local function hookPerch()
  if unhookPerch ~= nil then return end
  local mod = V.mod
  local hooks = mod and mod.hooks
  if not (hooks and type(hooks.wrap) == "function") then return end
  local ok, remover = pcall(hooks.wrap, hooks, "movement.collision", perchLink, 100)
  if not ok then V.warnOnce("flight.perch_hook", remover) end
  unhookPerch = (ok and type(remover) == "function") and remover or false
end
local function unhookPerchLink()
  local remover = unhookPerch
  unhookPerch = nil
  if type(remover) == "function" then V.try("flight.perch_unhook", remover) end
end
F._perchLink = perchLink
-- (1.6.2) and what lies under the roof can't reach whoever stands on it
-- (lib/ground): each arm's rules, and the way out where a rule is missing
F._ground = V.require("ground")
F.ground = F._ground.rules
F.perchTick = F._ground.tick

-- ------- takeoff --------------------------------------------------------------

local function resolveArt()
  local art, i = Mount.resolve(V.generation or 1, S.game, S.mon, nil)
  -- its flying art where its mod has one, else its walk
  if art and art.mode then V.try("flight.art_mode", art.mode, art, "fly") end
  S.art, S.artIndex = art, i
  S.geo = {}
end

-- (1.9.9) The Story-progress block (lib/story): over no seam to a map that can't
-- be got to yet, past no roadblock inside a map, and down on no ground that
-- can't be. The places stood on before are kept in the save, so that nowhere
-- you've been is closed. It has no switch: nothing of the story can be skipped.
F.STORY = "Story-progress block"
local function beenList()
  local save = V.mod and V.mod.save
  local ok, list = pcall(function() return save:get("been") end)
  if not ok or type(list) ~= "table" then
    S.been = S.been or {}
    list = S.been
  end
  return list
end
-- Landed where nobody ever walks to (Gold, Silver and Crystal's ranges are ground
-- like any other)? Kept in the save: a look from up there would take the maps that
-- the range runs on into for open.
-- (the map it is on: anywhere else that is over)
function F._asideMap()
  local ok, key = pcall(function() return V.mod.save:get("aside") end)
  return ok and key or false
end
function F._setAside(key)
  if F._asideMap() ~= key then pcall(function() V.mod.save:set("aside", key) end) end
end
function F._asideNow()
  local key, A = F._asideMap(), arm()
  return key ~= false and A ~= nil and A.mapKey() == key
end
-- on the ground, once a map: where the player stands on it
function F._stand()
  local A = arm()
  if not (A and A.story) then return end
  local key = A.mapKey()
  -- (up on a range one's steps are looked at: S.high)
  local high = F._asideNow() or A.stray and A.stray() or false
  if high ~= (S.high or false) then
    S.high = high
    if high then hookPerch() elseif not S.perch then unhookPerchLink() end
  end
  if type(key) ~= "string" or key == S.stoodOn then return end
  local okC, cx, cy = pcall(A.cell)
  if not (okC and cx and A.inBounds(cx, cy)) then return end
  S.stoodOn = key
  -- (up on a range nobody walks to is no way into the map below, and the clifftop
  -- between Johto and Kanto no map of the game's)
  if F._asideNow() or A.stray and A.stray() then return end
  F._setAside(false)
  S.lastGround = key
  local list = beenList()
  list[key] = { cx, cy, (pcall(A.surfing) and A.surfing()) == true }
  pcall(function() V.mod.save:set("been", list) end)
end
-- high: from up on something, or a range nobody walks to. That is no place to look
-- from (what lies beside it is not open for that), so the ones stood on before are
local function storyBegin(A, high)
  S.story, S.storyHeld, S.landWait = nil, nil, nil
  -- (GameShark's WALL WALK walks past everything as it is)
  if not A.story or F.wallWalk() then return end
  local Story = V.require("story")
  local world = V.try("flight.story", A.story, high == true)
  local okC, cx, cy = pcall(A.cell)
  -- (a game it can't read: nothing is open but the place it took off from)
  S.story = world and Story.new(world, beenList()) or Story.closed(S.mapKey, okC and cx, okC and cy)
  if not world then V.warnOnce("flight.story_none", "no look at what the story has opened") end
end
local function storyTick(budget)
  if not S.story then return end
  local ok, err = pcall(S.story.update, S.story, budget)
  -- (what is known by now stays open, and the rest stays closed)
  if not ok then V.warnOnce("flight.story_look", err) S.story:stop() end
end
-- may the flight go to a map / come down on a cell of this one?
local function storyMap(map)
  if not S.story or map == nil then return true end
  local ok, why = S.story:map(map)
  if not ok and why == "wait" then
    storyTick(F.STORY_HURRY)
    ok, why = S.story:map(map)
  end
  return ok, why
end
local function storyCell(cx, cy)
  if not S.story or F.wallWalk() then return true end
  local ok, why = S.story:cell(S.mapKey, cx, cy)
  if not ok and why == "wait" then
    storyTick(F.STORY_HURRY)
    ok, why = S.story:cell(S.mapKey, cx, cy)
  end
  return ok, why
end
-- past a roadblock inside a map? (once past one, however that came about, the
-- way back is free)
local function storyPast(map, cx, cy, fromX, fromY)
  if not S.story or map == nil or not cx then return true end
  if S.story:held(map, cx, cy) == "wait" then
    storyTick(F.STORY_HURRY)
  end
  local held = S.story:held(map, cx, cy)
  if not held then return true end
  if fromX and S.story:held(map, fromX, fromY) == true then return true end
  return false, held == "wait" and "wait" or "story"
end
-- What the story has opened, for somebody on foot up there. All of it at once: a
-- tenth of a second, the first time after a load; a flight has it already.
function F._footLook(A, key)
  if not S.upStory then
    if S.perch and S.story then S.upStory = S.story
    else
      S.mapKey = key
      storyBegin(A, true)
      S.upStory = S.story
    end
  end
  local look = S.upStory
  if not look then return nil end
  local ok, err = pcall(look.update, look, 5)
  if not ok then V.warnOnce("flight.story_look", err) look:stop() end
  return look
end
F.TELL_AGAIN = 10         -- seconds, or a few steps elsewhere
local function footTell(A, key, dir, cx, cy)
  local told, now = S.footTold, os.clock()
  local t = love and love.timer and love.timer.getTime
  if t then now = t() end
  if told and told[1] == key and (told[2] == dir and max(abs(told[3] - cx), abs(told[4] - cy)) <= 2 or now - told[5] < F.TELL_AGAIN) then return end
  S.footTold = { key, dir, cx, cy, now }
  if A.fieldText then V.try("flight.story_text", A.fieldText, F.STORY) end
end
-- On foot up on a range nobody walks to: one step. Held before whatever the story
-- hasn't opened (somebody's spot, a cave's mouth, the foot of a ledge), so that all of
-- the range can be landed on and walked about. True where it's none of this.
function F.footStep(cx, cy)
  local A = arm()
  if not (A and A.story) or S.phase ~= "idle" or S.perch or F.wallWalk() then return true end
  local stray = A.stray and A.stray() or false
  if not stray and not F._asideNow() then return true end
  local key = A.mapKey()
  local look = F._footLook(A, key)
  if not look then return true end
  local x, y = A.cell()
  -- (down from there after all, by a cheat or a script)
  if not stray and look:cost(key, x, y) == 0 then
    F._setAside(false)
    S.upStory = nil
    return true
  end
  if look:step(key, cx, cy) then return true end
  footTell(A, key, "step", cx, cy)
  return false
end
-- From a clifftop on onto ground at its height (F.perchAllows): not where that leads
-- down into what the story hasn't opened.
function F.topGo(cx, cy)
  local A = arm()
  if not (A and A.story) or F.wallWalk() then return true end
  local key = A.mapKey()
  local look = F._footLook(A, key)
  if not look or look:step(key, cx, cy) then return true end
  footTell(A, key, "top", cx, cy)
  return false
end

-- On foot, over the edge from here to that map? Not from a place nobody walks to
-- into a map the story hasn't opened: the edge holds, and says so once.
function F.footGo(dir, to)
  local A = arm()
  if not (A and A.story) or S.phase ~= "idle" or F.wallWalk() then return true end
  local stray = A.stray and A.stray() or false
  -- (off a route into the land between them: open where its route is)
  local wild = A.wild and A.wild(to) ~= nil
  if not stray and not wild and not F._asideNow() then return true end
  local key = A.mapKey()
  local cx, cy = A.cell()
  if wild and A.wild(to) == key then return true end
  local look = F._footLook(A, key)
  if not look then return true end
  if wild then
    if look:map(to) then return true end
    footTell(A, key, dir, cx, cy)
    return false
  end
  -- (down from there after all, by a cheat or a script)
  if not stray and look:cost(key, cx, cy) == 0 then
    F._setAside(false)
    S.upStory = nil
    return true
  end
  if look:map(to) then
    local name, lx, ly
    if A.ahead then name, lx, ly = A.ahead(dir) end
    if not (lx and name == to) or look:step(to, lx, ly) then return true, true end
  end
  footTell(A, key, dir, cx, cy)
  return false
end
-- (gone over it, still up there)
function F.footWent(to) F._setAside(to) end
F.STORY_HURRY = 0.008     -- seconds a frame while something waits for its answer
-- said once, and again only after going another way
local function storyTell(A)
  if S.storyHeld then return end
  S.storyHeld = true
  if A.fieldText then V.try("flight.story_text", A.fieldText, F.STORY) end
end

-- the flight begins (menus closed by the caller): the body is where the
-- player stands now
function F.begin(game, mon)
  local A = arm()
  if not A then return false end
  -- (1.4.0: never a flight with nothing drawn carrying you)
  if not F.hasMount(mon, game) then return false end
  S.game, S.mon, S.lastMon = game, mon, mon
  S.species = type(mon) == "table" and mon.species or nil
  local px, pz = A.center()
  if not px then return false end
  S.x, S.z = px, pz
  local high = S.perch ~= nil or F._asideNow()
  if S.perch then
    S.perch = nil   -- (taking off from a roof or a rock)
    unhookPerchLink()
  end
  S.phase, S.t, S.clock = "rise", 0, 0
  S.target = nil
  S.facing = A.facing() or "down"
  S.mapKey = A.mapKey()
  S.upStory = nil
  storyBegin(A, high)
  resolveArt()
  -- (a follower mod's touch battles wait from the very first frame)
  V.try("flight.veto", F.vetoTouchBattles, true)
  V.try("flight.prepare", A.prepare)
  V.try("flight.followers_hide", F.hideFollowers)
  V.try("flight.sound_takeoff", A.takeoffSound, S.mon)
  emit("flight_takeoff", { species = S.species, level = type(mon) == "table" and mon.level or nil,
    art = S.art and S.art.source or nil })
  return true
end

-- ------- ending ----------------------------------------------------------------

local function finish(reason, landed, perch)
  local A = arm()
  local wasAir = S.phase ~= "idle"
  S.phase, S.t, S.target = "idle", 0, nil
  if perch then
    -- on a roof or a rock: the arm's draw for the air (Gen 3: over roofs)
    -- stays until it ends; the follower comes out beside you up there, as
    -- after any landing (the arm draws it over the roof too)
    S.perch = { kind = perch, mapKey = A and A.mapKey() or S.mapKey }
    if perch == "top" and A then
      local okC, cx, cy = pcall(A.cell)
      S.perch.raised = okC and cx ~= nil and raised(cx, cy) or nil
    end
    hookPerch()
    if A and landed then V.try("flight.followers_place", A.placeFollowers) end
    V.try("flight.followers_show", F.showFollowers)
  else
    -- (1.6.3: cut short over a clifftop, it is seen to like a save made there)
    if V.depth and V.depth.lookAgain then V.depth.lookAgain() end
    if A then V.try("flight.restore", A.restore, landed) end
    if A and landed then V.try("flight.followers_place", A.placeFollowers) end
    V.try("flight.followers_show", F.showFollowers)
  end
  if wasAir then
    local cx, cy
    if A then
      local okC, a, b = pcall(A.cell)
      if okC then cx, cy = a, b end
    end
    emit("flight_landed", { reason = reason, x = cx, y = cy, species = S.species, perch = perch })
  end
  S.mon, S.art, S.artIndex = nil, nil, nil
end

-- up on a perch without a flight there: a game loaded (F.restand)
function F._perchHere(kind) finish("loaded", true, kind) end

-- (1.6.3) On foot on a clifftop the 3D field raises, not by a landing: a save
-- made up there, or Papermon switched on underfoot. Held there from now on.
function F._stoodOnTop()
  local D = V.depth
  if not (D and D.stoodOnTop) then return end
  local A = arm()
  if not A then return end
  local okC, cx, cy = pcall(A.cell)
  if not (okC and cx) or not D.stoodOnTop(cx, cy) then return end
  if F.perchKind(cx, cy) ~= "top" then return end
  S.perch = { kind = "top", mapKey = A.mapKey(), raised = true }
  hookPerch()
end

-- Off the perch: walked off it (WALL WALK), carried off it (the game's own
-- Fly, a warp, a script), or a game loaded. The follower comes back; it is
-- set down beside the player only where they now stand on the same map.
function F.endPerch(reason)
  if not S.perch then return end
  local A = arm()
  local sameMap = A ~= nil and A.mapKey() == S.perch.mapKey
  if sameMap and V.depth and V.depth.lookAgain then V.depth.lookAgain() end
  S.perch = nil
  unhookPerchLink()
  if A then V.try("flight.restore", A.restore, true) end
  if A and sameMap and reason == "walked" then
    -- (onto a range nobody walks to: still up there, for the edges of its map)
    local look, okC, cx, cy = S.upStory, pcall(A.cell)
    if look and okC and cx and look:apart(A.mapKey(), cx, cy) then F._setAside(A.mapKey()) else S.upStory = nil end
    V.try("flight.followers_place", A.placeFollowers)
  end
  V.try("flight.followers_show", F.showFollowers)
  emit("flight_perch_left", { reason = reason })
end

-- ------- the quick FLIGHT (1.6.0: lib/gear, exports.flight.quick) -------------
--
-- One press, no menu and no question: on the ground, a roof or the water it
-- takes off on the first Pokemon in the party that can fly you; in the air it
-- is B. The press may come from anywhere in the frame (Kanto Gear's touch
-- screen), so it is only noted here, and done on the field's next idle frame.

F.QUICK_WAIT = 0.75       -- seconds a press waits for the field
F.NOBODY = "Nobody in your\nparty can fly you!"

local function now()
  return love and love.timer and love.timer.getTime() or 0
end
local function pressed(input, key)
  return input and type(input.wasPressed) == "function" and input:wasPressed(key) == true
end

-- the first Pokemon in the party that can carry the player, or nil
function F.firstFlier()
  local A = arm()
  local ok, party = pcall(function() return A and A.party and A.party() end)
  if not ok or type(party) ~= "table" then return nil end
  for _, mon in ipairs(party) do
    if type(mon) == "table" and F.canCarryFly(mon) then return mon end
  end
  return nil
end

-- the press. True when it was taken.
function F.quick()
  if not arm() then return false end
  if S.phase == "idle" then
    if not F.enabled() then return false end
    S.quickAt, S.landAt = now(), nil
  elseif S.phase == "air" then
    S.landAt, S.quickAt = now(), nil
  end
  return true
end

-- a press is waiting for the field: Cycling Road lets go of the bicycle, or on
-- its hill the field would never be idle
function F.quickWaiting()
  return S.quickAt ~= nil and S.phase == "idle" and now() - S.quickAt <= F.QUICK_WAIT
end

-- in the air: is there a press to land?
function F.takeLandAsk()
  local at = S.landAt
  S.landAt = nil
  return at ~= nil and now() - at <= F.QUICK_WAIT
end

-- every frame of the field
local function quickFrame()
  local at = S.quickAt
  if not at then return end
  if S.phase ~= "idle" or now() - at > F.QUICK_WAIT then S.quickAt = nil return end
  local A = arm()
  local okI, idle = pcall(A.fieldIdle)
  if not (okI and idle) then return end
  S.quickAt = nil
  local game = nil
  if A.game then
    local okG, g = pcall(A.game)
    if okG then game = g end
  end
  local mon = nil
  if S.quickMon and F.canCarryFly(S.quickMon) then
    local okP, party = pcall(function() return A.party and A.party() end)
    for _, m in ipairs(okP and type(party) == "table" and party or {}) do
      if m == S.quickMon then mon = m end
    end
  end
  S.quickMon = nil
  mon = mon or F.firstFlier()
  if not mon then
    if A.fieldText then V.try("flight.quick_nobody", A.fieldText, F.NOBODY) end
    return
  end
  -- off a ground ride first, but only where the takeoff will be allowed
  if RD.on and V.ride then
    local okA, allowed, _, special = pcall(A.gate, game, mon)
    if okA and allowed and not special then V.ride.stop("fly") end
  end
  F.flyFrom(game, mon)
end
F._quickFrame = quickFrame

-- (1.9.9) A on a roof or a rock: off again, on the Pokemon that
-- brought you up there. Only where the press would do nothing else: not at the
-- follower beside you (that is a talk), and not the press that closed a menu or
-- a text on this very frame (the field has to have been idle before it).
-- A clifftop is ground like any other: no A to take off there (FLY from the
-- party menu, the follower or Kanto Gear, as on the ground).
local restless = true
local function perchPress(input)
  local A = arm()
  local okI, idle = pcall(A.fieldIdle)
  idle = okI and idle and true or false
  local was = not restless
  restless = not idle
  if not (was and idle and F.enabled() and pressed(input, "a")) or F.facingFollower()
    or S.perch and S.perch.kind == "top" then return end
  S.quickAt, S.landAt, S.quickMon = now(), nil, S.lastMon
end
F._perchPress = perchPress

-- the flight ends where it is, at once (the game's own Fly, a warp, a
-- blackout, a failure, the option switched off)
function F.abort(reason)
  if S.phase == "idle" then return end
  finish(reason or "ended", false)
end

-- touchdown on the cell the body stands in (a perch: on its roof or rock;
-- open water: straight into surfing, a party mon able)
local function touchdown()
  local A = arm()
  local cx, cy = floor(S.x / CELL), floor(S.z / CELL)
  local perch = S.target and S.target.perch or nil
  local surf = S.target and S.target.surf or false
  if surf and A and A.landOntoSurf then
    -- the surf ride's Pokemon: the first in the party that can SURF (the
    -- game's own surfer: the move, or a mod's way in) -- the one that let
    -- the landing happen
    dropSurf()
    if A.surfMon then
      local okM, m = pcall(A.surfMon)
      if okM and type(m) == "table" then SR.pending, SR.pendingAt = m, frameNo end
    end
    V.try("flight.land_surf", A.landOntoSurf, cx, cy, S.facing)
  elseif A then
    V.try("flight.land", A.land, cx, cy, S.facing)
  end
  local aside = not perch and not surf and S.story ~= nil and S.story:apart(S.mapKey, cx, cy)
  F._setAside(aside and S.mapKey or false)
  S.upStory, S.footTold = aside and S.story or nil, nil
  if perch then
    finish("perched", true, perch)
  elseif surf then
    finish("surfed", true)
    -- (1.3.2) the surf ride takes over on this very frame: 1.3.1 waited for
    -- the next one, and the game's own surf sprite showed in between
    if F.surfFrame then V.try("flight.surf", F.surfFrame) end
  else
    finish("landed", true)
  end
end

-- ------- movement ---------------------------------------------------------------

local headingOpts = {}
local function heading(input)
  headingOpts.analog = V.option("analog", true) ~= false
  headingOpts.diagonals = V.option("diagonals", true) ~= false
  headingOpts.facing = S.facing
  return C.heading(input, headingOpts)
end

-- one axis of motion: stays on the map, or crosses its edge through the
-- engine. Returns "crossed" when the engine moved the player to a new map.
-- (a map the story hasn't opened is held at like the edge of the world)
local function mayGo(A, map, cx, cy)
  local ok, why = storyMap(map)
  if ok then ok, why = storyPast(map, cx, cy) end
  if not ok and why == "story" then storyTell(A) end
  return ok
end
local function axis(A, horizontal, v)
  if v == 0 then return nil end
  local x, z = S.x, S.z
  local nx, nz = x, z
  if horizontal then nx = x + v else nz = z + v end
  local cx, cy = floor(nx / CELL), floor(nz / CELL)
  local inside = A.inBounds(cx, cy)
  if inside then
    -- (1.6.0) a city whose edge is short of its map's (FireRed and LeafGreen's
    -- Saffron): over that edge is the next route
    local out = false
    if A.innerEdge and (cx ~= floor(x / CELL) or cy ~= floor(z / CELL)) then
      local okE, went = pcall(A.innerEdge, floor(x / CELL), floor(z / CELL), cx, cy,
        function(map, mx, my) return mayGo(A, map, mx, my) end)
      if not okE then V.warnOnce("flight.inner_edge", went) end
      if okE and went == "held" then return nil end
      out = okE and went == true
    end
    if not out then
      local fromX, fromY = floor(x / CELL), floor(z / CELL)
      if S.story and (cx ~= fromX or cy ~= fromY) then
        local ok, why = storyPast(S.mapKey, cx, cy, fromX, fromY)
        if not ok then
          if why == "story" then storyTell(A) end
          return nil
        end
      end
      S.x, S.z = nx, nz
      return nil
    end
  end
  local ccx0, ccy0 = floor(x / CELL), floor(z / CELL)
  local parked = false
  local dir
  if horizontal then dir = v > 0 and "right" or "left" else dir = v > 0 and "down" or "up" end
  if not inside and not A.inBounds(ccx0, ccy0) then
    -- parked just past an edge by a crossing (Gen 2 / Gen 3 park the player
    -- one cell outside the new map): free within that cell, and on into the
    -- map. Straight back out the side it came in by is the way it came, so
    -- that crosses back at once; never out through another edge of the NEW
    -- map (a turn at a corner takes no other connection)
    if cx == ccx0 and cy == ccy0 then S.x, S.z = nx, nz; return nil end
    local back = (dir == "left" and A.inBounds(ccx0 + 1, ccy0))
      or (dir == "right" and A.inBounds(ccx0 - 1, ccy0))
      or (dir == "up" and A.inBounds(ccx0, ccy0 + 1))
      or (dir == "down" and A.inBounds(ccx0, ccy0 - 1))
    if not back then return nil end
    parked = true
  end
  -- the offset within the current cell rides across the seam
  local ox = x - (floor(x / CELL) * CELL + 8)
  local oz = z - (floor(z / CELL) * CELL + 8)
  local okX, crossed
  if inside then
    okX, crossed = true, true
  elseif S.story and A.ahead and not parked and not mayGo(A, A.ahead(dir)) then
    okX, crossed = true, false
  else
    okX, crossed = pcall(A.cross, dir)
  end
  if okX and crossed then
    local bx, bz = A.center()
    if bx then
      local ccx, ccy = floor(bx / CELL), floor(bz / CELL)
      if parked then
        -- crossed back from the parked cell: that cell was the old map's
        -- edge cell all along, so the body is ON the landing cell, not
        -- parked a cell short of it (no jump back a cell)
        if dir == "left" then ccx = ccx - 1 elseif dir == "right" then ccx = ccx + 1
        elseif dir == "up" then ccy = ccy - 1 else ccy = ccy + 1 end
      end
      S.x, S.z = ccx * CELL + 8 + ox, ccy * CELL + 8 + oz
    end
    S.mapKey = A.mapKey()
    V.seamSerial = (V.seamSerial or 0) + 1
    -- (the new map's setup may have put the player on the water below)
    if A.keepDry then V.try("flight.keep_dry", A.keepDry) end
    -- the follower the new map makes is hidden before the next draw
    V.try("flight.followers_hide", F.hideFollowers)
    return "crossed"
  end
  if not okX then V.warnOnce("flight.cross", crossed) end
  -- no connection that way: the map's edge holds the body
  if horizontal then
    local ccx = floor(x / CELL)
    S.x = v > 0 and ((ccx + 1) * CELL - C.EPS) or (ccx * CELL + C.EPS)
  else
    local ccy = floor(z / CELL)
    S.z = v > 0 and ((ccy + 1) * CELL - C.EPS) or (ccy * CELL + C.EPS)
  end
  return nil
end

local function moveBody(A, hx, hz, pace)
  if axis(A, true, hx * pace) == "crossed" then return end
  axis(A, false, hz * pace)
end

-- B: straight down onto the cell below, if a player could stand there, it
-- is a perch (a whole roof or rock cell), or it is open water a party mon
-- can surf on; otherwise the ride dips and comes back up, and the flight
-- goes on
local function startDescent()
  local cx, cy = floor(S.x / CELL), floor(S.z / CELL)
  local perch, surf = nil, false
  S.landWait = nil
  if F.landable(cx, cy) or not F.perchKind(cx, cy) and F.surfLandable(cx, cy) then
    -- (1.9.9) ground the story hasn't opened is no place to come down
    local ok, why = storyCell(cx, cy)
    if not ok then
      if why == "wait" then S.landWait = true return false end
      if not (S.dip and S.dip > 0) then S.dip = F.DIP_FRAMES end
      S.storyHeld = nil
      storyTell(arm())
      S.storyHeld = nil
      return false
    end
  end
  if not F.landable(cx, cy) then
    perch = F.perchKind(cx, cy)
    if not perch then
      if F.surfLandable(cx, cy) then
        surf = true
      else
        if not (S.dip and S.dip > 0) then S.dip = F.DIP_FRAMES end
        return false
      end
    end
  end
  S.target = { x = cx * CELL + 8, z = cy * CELL + 8, cx = cx, cy = cy, perch = perch, surf = surf }
  S.phase, S.dip = "descend", nil
  return true
end

-- frames a climb or a touchdown takes (1.6.0: longer where a 3D field's tall
-- building makes it a longer way: lib/depth)
local function riseFrames()
  local D = V.depth
  return F.RISE_FRAMES * (D and D.climbScale() or 1)
end

-- one airborne frame, with the world idle (the arm calls this only then)
function F.tick(input)
  local A = arm()
  if not A or S.phase == "idle" then return end
  S.clock = S.clock + 1
  if S.art then V.try("flight.art_tick", S.art.tick, S.art, S.clock) end

  -- something else took the player: the game's own Fly, a warp
  if A.departing() then F.abort("fly"); return end
  if A.mapKey() ~= S.mapKey then F.abort("warp"); return end
  -- in the air the player never surfs: a map's setup reading the water
  -- under a seam landing (Gold's CheckOnWater), or anything else, undone
  if A.keepDry then V.try("flight.keep_dry", A.keepDry) end
  -- an engine seam step still running (Gen 1): the engine owns the player
  if A.busyStep() then S.wasBusy = true; return end

  -- adopt the position something else wrote: where a seam step landed, or
  -- a script's nudge
  local bx, bz = A.center()
  if bx and (S.wasBusy or abs(bx - S.x) > CELL * 3 or abs(bz - S.z) > CELL * 3) then
    S.x, S.z = bx, bz
  end
  S.wasBusy = false
  storyTick(S.phase == "rise" and F.STORY_HURRY or nil)
  -- one airborne frame with the world idle (lib/achievements)
  if V.ach and V.ach.airTick then V.try("ach.air", V.ach.airTick) end

  if pressed(input, "start") and A.openMenu then
    V.try("flight.menu", A.openMenu)
    return
  end

  if S.dip and S.dip > 0 then S.dip = S.dip - 1 end
  if S.phase == "rise" then
    S.t = min(1, S.t + 1 / riseFrames())
    if S.t >= 1 then S.phase = "air" end
  elseif S.phase == "air" then
    if pressed(input, "b") or F.takeLandAsk() or S.landWait then
      startDescent()
    else
      local hx, hz = heading(input)
      if not (hx and (hx ~= 0 or hz ~= 0)) then S.storyHeld = nil end
      if hx and (hx ~= 0 or hz ~= 0) then
        S.facing = C.quantise(hx, hz, S.facing, C.TIE)
        local pace = F.pace()
        moveBody(A, hx, hz, r2(pace))
      end
    end
  end

  if S.phase == "descend" then
    local tg = S.target
    local dx, dz = tg.x - S.x, tg.z - S.z
    local d = sqrt(dx * dx + dz * dz)
    local pace = F.pace()
    if d > pace then
      -- (it settles over the middle of the tile facing the way it flew: turned
      -- to that middle, it spun right round whenever it had just passed it)
      S.x, S.z = S.x + dx / d * pace, S.z + dz / d * pace
    else
      S.x, S.z = tg.x, tg.z
      S.t = max(0, S.t - 1 / riseFrames())
    end
    -- a change of heart: a direction pressed before touchdown lifts off again
    local hx = heading(input)
    if hx and S.t > 0.5 and d <= pace then
      S.phase, S.t, S.target = "air", 1, nil
    end
  end

  -- a crossing this frame handed the player to an engine seam step
  if A.busyStep() then S.wasBusy = true; return end
  A.write(S.x, S.z, S.facing)
  if S.phase == "descend" and S.t <= 0 then
    -- the spot may have changed on the way down (someone walked onto it):
    -- checked again at touchdown, and if it can't be landed on any more the
    -- ride climbs back up instead
    local tg = S.target
    local still
    if tg.surf then
      still = F.surfLandable(tg.cx, tg.cy)
    else
      still = F.landable(tg.cx, tg.cy)
      local kind = nil
      if not still then kind = F.perchKind(tg.cx, tg.cy) end
      -- (1.6.3: over the spot itself the 3D field has said by now how high it
      -- stands a person there: ground after all, or a top)
      if still then
        if tg.perch == "top" then tg.perch = nil end
      elseif kind and (kind == tg.perch or kind == "top") then
        still, tg.perch = true, kind
      end
    end
    if still then
      touchdown()
    else
      S.phase, S.target = "rise", nil
    end
  end
end

-- ------- the ride: shadow, mount, rider ---------------------------------------

-- The art failed mid-draw: the next source carries on for the rest of the flight.
local function artFailed(err)
  V.warnOnce("flight.art." .. tostring(S.art and S.art.source), err)
  local art, i = Mount.resolve(V.generation or 1, S.game, S.mon, S.artIndex)
  -- (the next source flies on its flying art too, where it has one)
  if art and art.mode then V.try("flight.art_mode", art.mode, art, "fly") end
  S.art, S.artIndex = art, i
  S.geo = {}
end

local function drawShadow(lx, ly, width)
  local G = love.graphics
  local r, g, b, a = G.getColor()
  G.setColor(0, 0, 0, 0.28)
  G.ellipse("fill", lx + CELL / 2, ly + CELL - F.SHADOW_RISE, max(4, floor(width / 2 + 0.5)), 3)
  G.setColor(r, g, b, a)
end

-- ------- WoobleView (gen3-hd-sprites) -------------------------------------------
--
-- (1.4.0) WoobleView draws the follower mods' tagged sheets at window
-- resolution, each grown by its Species Sizes factor about its feet. Two
-- things it does differently from a plain draw, both of which cost the rider
-- his seat before 1.4.0:
--   * Gold / Silver / Crystal draw the field straight to the window, so
--     WoobleView grows a tagged sheet wherever it is drawn -- the off-screen
--     canvas the seat is measured on too. The seat was measured on the grown
--     art and then grown again (F.scaleSeat): you sat above a Pokemon drawn
--     bigger than its sheet (Haunter) and sank into a smaller one.
--   * Red / Blue / Yellow and the GBA games record a tagged draw and replay it
--     later at window resolution without the scissor that was on: what of
--     the mount is nearer than you (its head walking down, the tail walking
--     up) was redrawn whole, over you, and the water line didn't cut it.
-- So the art is measured as it is drawn (F.asDrawn), and a part of the art is drawn through a quad of just that part,
-- told to WoobleView (spec.quadPivots) so it grows about the same feet.
local function hdApi()
  local found = Mount.find("gen3-hd-sprites")
  local ex = found and found.exports
  if not (type(ex) == "table" and type(ex.tagOf) == "function" and type(ex.tag) == "function"
          and type(ex.untag) == "function") then return nil end
  return ex
end
F.hdApi = hdApi
-- (1.6.0) the art being drawn already carries its Species Sizes factor
-- (Papermon's captures, lib/mount art:draw): grown here too it was sized twice
local function sized()
  return V.depth ~= nil and V.depth.state ~= nil and V.depth.state.sized == true
end
-- is it drawing the field at window resolution now?
local function hdOn(ex)
  if not ex then return false end
  if type(ex.isActive) == "function" then
    local ok, on = pcall(ex.isActive)
    if not (ok and on) then return false end
  end
  if type(ex.enabled) == "function" then
    local ok, on = pcall(ex.enabled, "field")
    if ok and on == false then return false end
  end
  return true
end

-- `fn`'s draws as they land on the screen: a tagged image grown by its
-- WoobleView size about its own pivot, here, on whatever canvas is drawn to
-- (in Gold / Silver / Crystal WoobleView would grow it again: it's untagged
-- for that one draw). So what is measured off screen is what is seen.
local function isQuad(v)
  return (type(v) == "userdata" or type(v) == "table") and type(v.getViewport) == "function"
end
local hdPivot
function F.asDrawn(fn, ...)
  local G = love and love.graphics
  local ex = G and G.draw and hdApi()
  if not ex then return fn(...) end
  local grown = hdOn(ex)
  local real = G.draw
  G.draw = function(img, a, ...)
    local okT, spec = pcall(ex.tagOf, img)
    if not (okT and spec) then return real(img, a, ...) end
    local quad, x, y, r, sx, sy, ox, oy
    if isQuad(a) then quad = a; x, y, r, sx, sy, ox, oy = ...
    else x, y, r, sx, sy, ox, oy = a, ... end
    local args = nil
    if grown and not sized() and type(img.getDimensions) == "function" and (x == nil or type(x) == "number") then
      x, y, r, sx, ox, oy = x or 0, y or 0, r or 0, sx or 1, ox or 0, oy or 0
      sy = sy or sx
      local qx, qy, qw, qh
      if quad then qx, qy, qw, qh = quad:getViewport() else qx, qy = 0, 0; qw, qh = img:getDimensions() end
      local k, pu, pv = hdPivot(spec, quad, qx, qy, qw, qh)
      local dx, dy = (pu - ox) * sx, (pv - oy) * sy
      local cs, sn = math.cos(r), math.sin(r)
      args = { x + dx * cs - dy * sn, y + dx * sn + dy * cs, r, sx * k, sy * k, pu, pv }
    end
    ex.untag(img)
    local ok, ra, rb
    if args and quad then ok, ra, rb = pcall(real, img, quad, unpack(args))
    elseif args then ok, ra, rb = pcall(real, img, unpack(args))
    else ok, ra, rb = pcall(real, img, a, ...) end
    ex.tag(img, spec)
    if not ok then error(ra, 0) end
    return ra, rb
  end
  local ok, a, b = pcall(fn, ...)
  G.draw = real
  if not ok then error(a, 0) end
  return a, b
end
F.plainDraws = F.asDrawn

-- quads of parts of sheets, kept (WoobleView holds them weakly)
local partQuads = setmetatable({}, { __mode = "k" })
local function partQuad(G, img, x, y, w, h)
  local byImg = partQuads[img]
  if not byImg then byImg = { n = 0 } partQuads[img] = byImg end
  local key = x .. ":" .. y .. ":" .. w .. ":" .. h
  local q = byImg[key]
  if not q then
    if byImg.n > 512 then byImg = { n = 0 } partQuads[img] = byImg end
    local iw, ih = img:getDimensions()
    q = G.newQuad(x, y, w, h, iw, ih)
    byImg[key] = q
    byImg.n = byImg.n + 1
  end
  return q
end

-- where WoobleView grows a draw through `quad` (viewport qx, qy, qw, qh) of a
-- tagged image about, in the quad's own pixels, and by how much; 1 untagged
function hdPivot(spec, quad, qx, qy, qw, qh)
  if not spec then return 1, 0, 0 end
  local k = tonumber(spec.scale) or 1
  local qp = spec.quadPivots and quad and spec.quadPivots[quad]
  if qp then return tonumber(qp[3]) or k, qp[1], qp[2] end
  if spec.anchor == "feet" and quad then
    local fr = spec.frame
    local fw, fh = fr and tonumber(fr[1]), fr and tonumber(fr[2])
    if fw and fh and fw > 0 and fh > 0 then
      return k, fw / 2 - qx % fw, (floor(qy / fh) + 1) * fh - qy
    end
    return k, qw / 2, qh
  end
  local lp = spec.lowPivot
  return k, lp and lp[1] or 32, lp and lp[2] or 32
end

-- `fn` draws, only what lands in the screen box (sx0, sy0)-(sx1, sy1): each
-- image drawn through a quad of the part of it that lands there (at its size
-- on the screen, WoobleView's included), and a scissor for anything else
function F.drawPart(sx0, sy0, sx1, sy1, fn, ...)
  local G = love and love.graphics
  if not (G and G.draw and G.getScissor and G.setScissor) then return fn(...) end
  local parts = G.newQuad and G.inverseTransformPoint and true or false
  local ex = parts and hdApi() or nil
  local grown = hdOn(ex)
  local real = G.draw
  if parts then G.draw = function(img, a, ...)
    if not (type(img) == "userdata" or type(img) == "table") or type(img.getDimensions) ~= "function" then
      return real(img, a, ...)
    end
    local quad, x, y, r, sx, sy, ox, oy
    if isQuad(a) then quad = a; x, y, r, sx, sy, ox, oy = ...
    else x, y, r, sx, sy, ox, oy = a, ... end
    if (tonumber(r) or 0) ~= 0 or (x ~= nil and type(x) ~= "number") then return real(img, a, ...) end
    x, y, sx, ox, oy = x or 0, y or 0, sx or 1, ox or 0, oy or 0
    sy = sy or sx
    local qx, qy, qw, qh
    if quad then qx, qy, qw, qh = quad:getViewport() else qx, qy = 0, 0; qw, qh = img:getDimensions() end
    local spec = nil
    if grown and not sized() then
      local okT, t = pcall(ex.tagOf, img)
      spec = okT and t or nil
    end
    local k, pu, pv = hdPivot(spec, quad, qx, qy, qw, qh)
    if sx == 0 or sy == 0 or k == 0 then return end
    local ux0, uy0 = G.inverseTransformPoint(sx0, sy0)
    local ux1, uy1 = G.inverseTransformPoint(sx1, sy1)
    -- the quad's pixel that lands at X: X = x + (pu - ox) sx + (u - pu) sx k
    local function U(X) return pu + (X - x - (pu - ox) * sx) / (sx * k) end
    local function W(Y) return pv + (Y - y - (pv - oy) * sy) / (sy * k) end
    local u0, u1 = U(ux0), U(ux1)
    local v0, v1 = W(uy0), W(uy1)
    if u0 > u1 then u0, u1 = u1, u0 end
    if v0 > v1 then v0, v1 = v1, v0 end
    u0, u1 = max(0, floor(u0 + 0.5)), min(qw, floor(u1 + 0.5))
    v0, v1 = max(0, floor(v0 + 0.5)), min(qh, floor(v1 + 0.5))
    if u1 <= u0 or v1 <= v0 then return end
    if u0 == 0 and v0 == 0 and u1 == qw and v1 == qh then return real(img, a, ...) end
    local part = partQuad(G, img, qx + u0, qy + v0, u1 - u0, v1 - v0)
    if spec then
      spec.quadPivots = spec.quadPivots or setmetatable({}, { __mode = "k" })
      spec.quadPivots[part] = { pu - u0, pv - v0, k }
    end
    return real(img, part, x, y, 0, sx, sy, ox - u0, oy - v0)
  end end
  local kx, ky, kw, kh = G.getScissor()
  if G.intersectScissor then
    G.intersectScissor(floor(sx0 + 0.5), floor(sy0 + 0.5), max(0, floor(sx1 - sx0 + 0.5)), max(0, floor(sy1 - sy0 + 0.5)))
  end
  local ok, ra, rb = pcall(fn, ...)
  if kx then G.setScissor(kx, ky, kw, kh) else G.setScissor() end
  G.draw = real
  if not ok then error(ra, 0) end
  return ra, rb
end

-- everything below local row `clipY` is cut from what `fn` draws
local function withClip(clipY, fn, ...)
  local G = love.graphics
  if not (G.transformPoint and G.getScissor and G.intersectScissor) then return fn(...) end
  local _, sy = G.transformPoint(0, clipY)
  return F.drawPart(-32768, -32768, 32768, sy, fn, ...)
end

-- ------- the art's own body shift between its wing frames ----------------------
--
-- Some overworld art draws its second walk / wing frame with the whole body
-- a pixel or two lower (a hop in its walk). Lifting the ride on that frame
-- while the body inside the art drops would move the rider against the
-- mount -- a jitter. So the art is measured once per heading: both wing
-- frames are drawn into a small canvas, and the vertical shift that best
-- lays the first frame over the second (the most opaque pixels in common:
-- the body is most of the art, so flapping wings barely count) is the
-- body's shift. The rider follows that shift exactly, and the ride adds its
-- own pixel of bob only for art whose body holds still. Art that can't be
-- measured (no canvas) keeps the plain bob, mount and rider together.

-- opaque pixels of an ImageData-like `data` (getDimensions, getPixel) as a
-- set of row strings, and the opaque box: rows[y] = { [x] = true }
local function rowsAbove(data, byteMin, floatMin)
  local w, h = data:getDimensions()
  local rows, y0, y1 = {}, nil, nil
  -- the raw RGBA8 bytes when the data hands them over (one string read, not
  -- a call per pixel); getPixel otherwise
  local bytes = nil
  if type(data.getString) == "function" and (type(data.getFormat) ~= "function" or data:getFormat() == "rgba8") then
    local okS, str = pcall(data.getString, data)
    if okS and type(str) == "string" and #str >= w * h * 4 then bytes = str end
  end
  local byte = string.byte
  for y = 0, h - 1 do
    local row = nil
    for x = 0, w - 1 do
      local a
      if bytes then
        a = byte(bytes, (y * w + x) * 4 + 4)
      else
        a = select(4, data:getPixel(x, y))
      end
      if a >= (bytes and byteMin or floatMin) then
        row = row or {}
        row[x] = true
      end
    end
    if row then
      rows[y] = row
      y0 = y0 or y
      y1 = y
    end
  end
  return rows, y0, y1
end

-- (1.3.5) the solid sprite: a soft glow round it (Kyurem, Zygarde, Hoopa) is
-- see-through and nothing to sit on; art that's see-through all over keeps
-- every pixel it has
local function opaqueRows(data)
  local rows, y0, y1 = rowsAbove(data, 148, 0.58)
  if y0 then return rows, y0, y1 end
  return rowsAbove(data, 1, 1 / 255)
end

-- the body's shift from frame `a` to frame `b` (ImageData-like, same size):
-- the vertical offset in -SHIFT_MAX..SHIFT_MAX laying the most of a's
-- opaque pixels on b's (positive: b's body is lower). Ties, and any gain of
-- under 4% over no shift at all, count as no shift. nil when either is empty.
function F.frameShift(a, b)
  local ra, a0, a1 = opaqueRows(a)
  local rb = opaqueRows(b)
  if not a0 or not next(rb) then return nil end
  local scores = {}
  for dy = -F.SHIFT_MAX, F.SHIFT_MAX do
    local n = 0
    for y = a0, a1 do
      local rowA, rowB = ra[y], rb[y + dy]
      if rowA and rowB then
        for x in pairs(rowA) do if rowB[x] then n = n + 1 end end
      end
    end
    scores[dy] = n
  end
  local best, bestN = 0, scores[0]
  for d = 1, F.SHIFT_MAX do
    for _, dy in ipairs({ d, -d }) do
      if scores[dy] > bestN then best, bestN = dy, scores[dy] end
    end
  end
  if bestN <= scores[0] * 1.04 then return 0 end
  return best
end

local shiftCanvas = nil
local SHIFT_W, SHIFT_H = 128, 128

-- the clock that shows beat `want` of `art` (its first, searching a few
-- whole cycles), or nil
local function clockFor(art, want, beats)
  local span = math.ceil(Mount.FLAP_TICKS) * (beats + 1) * 2
  for c = 0, span do
    local ok = pcall(art.tick, art, c)
    if not ok then return nil end
    if art.beat == want then return c end
  end
  return nil
end

-- one frame of `art` facing `facing` at `clock`, drawn off screen: its
-- ImageData, or nil
local function frameAt(G, art, facing, clock)
  -- (1.9.91: whoever measures first makes the canvas. The seats alone never did, so the first
  -- mount of a session could go unmeasured)
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H, { dpiscale = 1 })
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  V.try("flight.shift_tick", art.tick, art, clock)
  G.push("all")
  local okD = pcall(function()
    G.setCanvas(shiftCanvas)
    G.origin()
    -- a clean slate: whatever the draw around it had on (a scissor, a
    -- stencil test, a shader, a blend) is put back by the pop below
    if G.setScissor then G.setScissor() end
    if G.setStencilTest then G.setStencilTest() end
    if G.setShader then G.setShader() end
    if G.setBlendMode then G.setBlendMode("alpha") end
    G.clear(0, 0, 0, 0)
    G.setColor(1, 1, 1, 1)
    -- the art's tile, low and centred: room above for tall art (as it is
    -- drawn on screen, WoobleView's size included: F.asDrawn)
    F.asDrawn(art.draw, art, SHIFT_W / 2 - CELL / 2, SHIFT_H - CELL * 2, 0, 0, facing)
  end)
  G.setCanvas()
  G.pop()
  if not okD then return nil end
  local okI, data = pcall(shiftCanvas.newImageData, shiftCanvas)
  if not okI then return nil end
  return data
end

-- every frame of `art` facing `facing`, drawn off screen: the body's drop
-- on each beat against beat 0, in whole px ({ [beat] = px }), or nil when
-- it can't be measured. The art is put back on the flight's own clock.
function F.measureShifts(art, facing, clock)
  local G = love and love.graphics
  if not (art and art.beat ~= nil and G and G.newCanvas and G.setCanvas and G.push and G.pop
          and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H, { dpiscale = 1 })
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  local beats = max(2, floor(tonumber(art.beats) or 2))
  local frames = {}
  local okAll = true
  for b = 0, beats - 1 do
    local c = clockFor(art, b, beats)
    if c == nil then
      if b == 0 then okAll = false end
      break
    end
    local data = frameAt(G, art, facing, c)
    if not data then okAll = false break end
    frames[b] = data
  end
  V.try("flight.shift_tick", art.tick, art, clock or S.clock)
  local shifts = nil
  if okAll and frames[0] then
    shifts = {}
    for b = 1, beats - 1 do
      if frames[b] then
        local okS, d = pcall(F.frameShift, frames[0], frames[b])
        if okS and d then shifts[b] = d end
      end
    end
    if next(shifts) == nil then shifts = nil end
  end
  for _, data in pairs(frames) do
    if type(data.release) == "function" then pcall(data.release, data) end
  end
  return shifts
end

-- the body's drop on the second frame (beat 1) against the first, or nil
function F.measureShift(art, facing)
  local shifts = F.measureShifts(art, facing)
  return shifts and shifts[1] or nil
end

-- the mount, grown by `s` about its feet (fx, fy), A px above its tile
local function drawMount(G, art, px, py, camX, camY, fx, fy, A, s, facing)
  G.translate(fx, fy)
  G.scale(s, s)
  G.translate(-fx, -fy)
  local r, g, b, a = G.getColor()
  G.setColor(1, 1, 1, 1)
  art:draw(px, py - A, camX, camY, facing)
  G.setColor(r, g, b, a)
end

-- (1.3.5) Three layers, by where each part is. Walking down: its tail, you,
-- its head. Walking up: its head, you, its tail. The mount is drawn, then
-- you, then again only what is nearer than you: from the seat's `line` (px
-- above the mount's feet) down -- the whole head coming toward you, the
-- tail's strip behind your middle going away. Sideways you're over it all.
-- the art placed by its own head and tail: the HG/SS and PMD sprites of
-- Wilds of Hoenn and Vivid Worlds OG. Everything else (GBC style, party
-- icons, other mods') just carries you directly on top of it
function F.layered(art)
  if not art then return false end
  if art.source == "hgss" then return true end        -- (HeartGold and SoulSilver's own)
  if art.source == "wilds_of_hoenn" then return art.style == "hgss" or art.style == "pmd" end
  return art.source == "vivid_worlds_og" and art.style == "hgss"
end

function F.drawNearer(G, art, seat, mon, facing, px, py, camX, camY, fx, fy, A, s, water, drop)
  local line = seat and seat.line
  if not (line and F.layered(art) and G.intersectScissor and G.getScissor and G.transformPoint) then return end
  local tail = facing == "up"
  if tail then
    local n = art.source == "hgss" and art.dex or Mount.national(V.generation or 1, S.game, mon)
    if not (n and F.TAILS[n]) then return end
  elseif facing ~= "down" then
    return
  end
  if seat.cols and art.frameInfo then
    local okC, _, col = pcall(art.frameInfo, art)
    local m = okC and col and seat.cols[col]
    if m then line = line - m.dy end
  end
  local top = floor(fy + (drop or 0) - line * s + 0.5)   -- (rows from here down)
  local x0, x1 = fx - 200, fx + 200
  if tail then x0, x1 = fx - floor(F.TAIL_HALF * s + 0.5), fx + floor(F.TAIL_HALF * s + 0.5) end
  local ax, ay = G.transformPoint(x0, top)
  local bx, by = G.transformPoint(x1, water or (fy + 200))
  G.push()
  local ok, err = pcall(F.drawPart, ax, ay, bx, by, drawMount, G, art, px, py, camX, camY, fx, fy, A, s, facing)
  G.pop()
  if not ok then V.warnOnce("flight.nearer_draw", err) end
end

-- (1.3.4) A mount with nothing to draw must never cost the rider: the seat
-- cuts the player's sprite where the mount's back covers it, so a mount that
-- draws nothing (Wilds of Hoenn's PMD style for a species whose sheets were
-- never built from the player's ROM, or a sheet still loading) left half a
-- trainer. Each new art is drawn once unseen; while it has nothing to show,
-- the next source (another follower mod, else the party icon) carries you.
local mountDraws, mountPrevDraw = 0, nil
local function countDraw(...)
  mountDraws = mountDraws + 1
  return mountPrevDraw(...)
end

-- does `art` put anything on screen? (nothing is painted: the colour mask is off)
function F.artShows(art, px, py, camX, camY, facing, clock)
  if art.shown then return true end
  local G = love and love.graphics
  if not (G and G.draw and G.setColorMask and G.getColorMask and G.push and G.pop) then return true end
  if art.tick then pcall(art.tick, art, clock or 0) end
  local r, g, b, a = G.getColorMask()
  G.setColorMask(false, false, false, false)
  G.push()
  mountDraws, mountPrevDraw = 0, G.draw
  G.draw = countDraw
  local ok = pcall(F.asDrawn, art.draw, art, px, py, camX, camY, facing)
  G.draw = mountPrevDraw
  G.pop()
  G.setColorMask(r, g, b, a)
  if ok and mountDraws > 0 then art.shown = true end
  return art.shown == true
end

-- `holder` is a ride's state ({ art, geo }). Its own art, else whoever stands
-- in for it until it can be drawn
function F.standIn(holder, mon, mode, px, py, camX, camY, facing, clock)
  local want = holder.want
  if want and holder.art ~= holder.standing then
    want, holder.want, holder.standing = nil, nil, nil  -- (resolved afresh)
  end
  local first = want or holder.art
  if not first then return end
  if F.artShows(first, px, py, camX, camY, facing, clock) then
    if want then
      holder.art, holder.geo, holder.want, holder.standing = first, {}, nil, nil
    end
    return
  end
  if want then return end
  local index = first.index
  while index do
    local art, i = Mount.resolve(V.generation or 1, S.game, mon, index)
    if not art then break end
    if art.mode and mode then V.try("flight.stand_in_mode", art.mode, art, mode) end
    if F.artShows(art, px, py, camX, camY, facing, clock) then
      holder.art, holder.geo, holder.want, holder.standing = art, {}, first, art
      return
    end
    index = i
  end
end

-- (1.3.4) how far the game is drawing the player above (negative) their tile
-- right now: a ledge hop's arc. Gen 3 moves the drawn position itself, so
-- its arm has nothing to say
function F.hop()
  local A = arm()
  if not (A and A.hop) then return 0 end
  local ok, v = pcall(A.hop)
  return ok and floor(tonumber(v) or 0) or 0
end

-- (1.5.0) Angler's Cove's Fishing 2.0 throws its own lure (cast with A held),
-- so in the air Free Roam draws only the rod from your seat: no line and
-- bobber waiting on the water under you. Where that lure leaves from is
-- published (F.castOrigin / the `flight.castOrigin` export): the rod's tip
-- in the air, not the shadow on the ground.
local AC_ID = "aquarium_prototype"
local acAt, acOn = -1000, false
function F.anglersCove()
  if frameNo - acAt >= 120 or acAt > frameNo then
    acAt = frameNo
    local ok, yes = pcall(Mount.modLoaded, AC_ID)
    acOn = ok and yes == true
  end
  return acOn
end
-- the rod tip as last drawn in the air while fishing, in world px (the same
-- space as the player's px / py), and how far the rider is above the ground
local castTip = nil
function F.castOrigin()
  if S.phase == "idle" or not castTip or frameNo - castTip.at > 3 then return nil end
  return castTip.x, castTip.y, castTip.lift
end

local function castLine(c, rx, ry, wx, wy, camX, camY, lift)
  local own = F.anglersCove()
  if own then
    local tx, ty = F.castTipOf(c)
    if tx then
      castTip = { x = rx + tx + (camX or 0), y = ry + ty + (camY or 0), lift = lift or 0, at = frameNo }
    end
  end
  local ok, err = pcall(F.drawCast, c, rx, ry, wx, wy, own)
  if not ok then V.warnOnce("flight.cast_line", err) end
end

-- The ride, drawn where the player is drawn. `px, py` is the player's ground
-- tile (its whole-pixel top-left, world px); `camX, camY` what the sprite
-- draw subtracts to reach the current coordinates; `drawRider(dx, dy)` draws
-- the player's own sprite (the engine's, or any player mod's) moved by
-- (dx, dy). Returns what drawRider returned.
-- (1.3.5) the tallest fliers would carry you off the top of the screen: they
-- fly that much lower, so all of you stays in view. `A` the altitude wanted,
-- `seatH` your seat above the mount's feet, `riderH` your height, `feet` the
-- ground line under you (in the units being drawn in).
function F.underCeiling(G, A, seatH, riderH, feet, cruising)
  if not (G.transformPoint and A > 0) then return A end
  local ok0, _, y0 = pcall(G.transformPoint, 0, feet)
  local ok1, _, y1 = pcall(G.transformPoint, 0, feet + 1)
  if not (ok0 and ok1 and tonumber(y0) and tonumber(y1) and y1 > y0) then return A end
  -- how far over the top you'd be at cruising height (a px of air above you)
  local over = F.CRUISE + F.BOB + floor(seatH + 0.5) + riderH + 1 - floor(y0 / (y1 - y0))
  if over <= 0 then return A end
  -- (the wing beat's bob and the dip stay, so you still ride as one)
  if cruising then return max(0, max(0, F.CRUISE - over) + (A - F.CRUISE)) end
  return max(0, min(A, F.CRUISE - over))
end

function F.drawRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  -- (1.3.2) the rider's own art, seen as it's drawn (F.watchRider)
  -- (1.3.4) a cast isn't the seated pose: the seat keeps its standing shape
  local Ac = arm()
  local c = nil
  if Ac and Ac.cast then
    local okC, v = pcall(Ac.cast)
    c = okC and v or nil
  end
  if G then
    local holder = (S.phase ~= "idle" and S) or (SR.on and SR) or (RD.on and RD) or nil
    if holder and holder.art then
      local facing = S.facing or "down"
      if holder ~= S then
        local A0 = arm()
        if A0 and A0.facing then
          local okF, f = pcall(A0.facing)
          if okF and f then facing = f end
        end
      end
      local mode = (holder == S and "fly") or (holder == SR and "surf") or nil
      F.standIn(holder, holder.mon, mode, px, py, camX, camY, facing, holder.clock)
      if holder == S and S.art then S.artIndex = S.art.index end
    end
  end
  if G and not c and (S.phase ~= "idle" or SR.on or (RD.on and RD.art)) then
    local facing = S.facing or "down"
    if S.phase == "idle" then
      local A0 = arm()
      if A0 and A0.facing then
        local okF, f = pcall(A0.facing)
        if okF and f then facing = f end
      end
    end
    drawRider = F.watchRider(drawRider, facing, floor(px - camX) + CELL / 2, floor(py - camY) + CELL + F.hop())
  end
  if G and S.phase == "idle" and SR.on then return F.drawSurfRide(px, py, camX, camY, drawRider) end
  if G and S.phase == "idle" and RD.on and RD.art then return F.drawGroundRide(px, py, camX, camY, drawRider) end
  if not G or S.phase == "idle" then return drawRider(0, 0) end
  local lx, ly = floor(px - camX), floor(py - camY)
  local A = F.altitude()
  local s = F.growth()
  local facing = S.facing
  local art = S.art
  local h, seatX, seatY = CELL, nil, nil
  if art then
    -- measured once per heading: a seat that never moves against the mount
    S.geo = S.geo or {}
    local geo = S.geo[facing]
    if not geo then
      geo = { h = CELL }
      local okH, hh = pcall(art.height, art, facing)
      if okH and tonumber(hh) then geo.h = hh end
      local okS, sx, sy = pcall(art.seat, art, facing)
      if okS and tonumber(sx) and tonumber(sy) then geo.seatX, geo.seatY = sx, sy end
      S.geo[facing] = geo
    end
    -- (1.3.2) the body's shift on the wing beat, measured again while its
    -- art isn't drawn yet (F.remeasureGeo)
    if geo.shifts == nil and art.beat ~= nil and F._due(geo, "shift") then
      local okM, d = pcall(F.measureShifts, art, facing)
      if okM then
        -- (measured as drawn, WoobleView's size included: F.asDrawn)
        local k = 1
        if d and k ~= 1 then for b, v in pairs(d) do d[b] = floor(v * k + 0.5) end end
        geo.shifts = d
        geo.shift = d and d[1] or nil
      else
        V.warnOnce("flight.shift", d)
        geo.shiftTries = F.RIDE_TRIES
      end
    end
    h, seatX, seatY = geo.h, geo.seatX, geo.seatY
    -- (1.3.5) and the seat on its own body, as the ground ride measures it
    geo.k = 1   -- (1.4.0: measured as drawn, F.asDrawn)
    F.remeasureSeat(geo, art, facing, S.clock)
  end
  local flat = not inDepth()
  if flat then drawShadow(lx, ly, min(28, max(10, h * 0.8)) * max(0.5, s)) end
  -- the rider: seated on its back, its lowest rows sunk into it
  local shiftX, seatH = Mount.seatOf(h, seatX, seatY, s)
  if art then shiftX, seatH = F.onBody(S.geo[facing], art, shiftX, seatH, s, facing) end
  -- (1.3.5) never carried off the top of the screen
  if G and flat then
    local Rc = F.riderShape(facing)
    A = F.underCeiling(G, A, seatH, Rc and Rc.h or CELL, ly + CELL + F.hop(), S.phase == "air")
  end
  -- (nothing under you to sink into: the whole of you shows)
  local sink = art and floor(Mount.SINK * s + 0.5) or 0
  -- A whole, plus a whole seat offset: every pixel the mount moves, the
  -- rider moves too -- and with the body inside the art when its second
  -- wing frame sits lower (F.riderShift)
  local lift = max(0, A + floor(seatH + 0.5) - sink - F.riderShift())
  -- (1.3.5) you're drawn whole: your feet rest on the seat line, where the
  -- sprite used to be trimmed, so none of you is cut off
  local up = lift + sink
  local Rs = F.riderShape(facing)
  local pad = Rs and floor(Rs.pad * s + 0.5) or 0
  -- (1.3.4) casting from the air: the line runs from the rider down to the
  -- water cell the game fishes, behind the mount when you face away
  local wx, wy = nil, nil
  if c and c.cx and flat then
    wx, wy = lx + c.cx * CELL + CELL / 2 - floor(px), ly + c.cy * CELL + CELL / 2 - floor(py)
  elseif c and c.cx and V.depth.state.castDrop then
    -- (1.6.1) in Papermon's Crystal: the water that far below, on its tilt
    local D = V.depth.state
    wx = lx + c.cx * CELL + CELL / 2 - floor(px)
    wy = ly + CELL + (c.cy * CELL - CELL / 2 - floor(py)) * D.castSouth + D.castDrop
  end
  local away = wx ~= nil and c.facing == "up"
  local above = up + (not flat and V.depth.state.castDrop or 0)
  if away then castLine(c, lx + shiftX, ly + pad - up, wx, wy, camX, camY, above) end
  if art then
    -- the mount on its tile A px up, grown about its feet
    G.push()
    local ok, err = pcall(drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, s, facing)
    G.pop()
    if not ok then artFailed(err) end
  end
  local ra, rb = drawRider(shiftX, pad - up)
  if art then
    F.drawNearer(G, art, S.geo[facing] and S.geo[facing].ride, S.mon, facing, px, py, camX, camY, lx + CELL / 2,
      ly + CELL - A, A, s, nil, F.riderShift())
  end
  if wx and not away then castLine(c, lx + shiftX, ly + pad - up, wx, wy, camX, camY, above) end
  return ra, rb
end

-- ------- the surf ride --------------------------------------------------------------
--
-- With SURF RIDE on, surfing draws the Pokemon you surf on in place of the
-- game's own surf sprite (Gen 1 / 2) or surf blob (Gen 3): its art from the
-- same sources as a flight (Wilds of Hoenn, Untamed Advanced, Vivid Worlds
-- OG, Untamed Tohjo, else its party icon), walking its followers' own walk
-- cycle, sunk into the water to under half its height, you seated on its
-- back. Which Pokemon: the one picked from the party menu (its SURF row),
-- else the one the game itself surfs with (its own SURF check, mods'
-- fieldmove.eligibility included); landing on the water from a flight, the
-- first Pokemon in the party. Art that can't be drawn: the game's own sprite.

function F.surfOn() return V.option("surf", true) ~= false end
function F.surfRiding() return SR.on end

local menuMon, menuAt = nil, -1e9

local function isEgg(m) return type(m) ~= "table" or m.isEgg == true or m.egg == true end

-- (1.3.0) how big a Pokemon is (lib/size), loaded on first use
local SizeMod = nil
function F.size()
  if SizeMod == nil then
    local ok, Z = pcall(V.require, "size")
    SizeMod = ok and Z or false
    if not ok then V.warnOnce("flight.size", Z) end
  end
  return SizeMod or nil
end
-- big enough to carry the player for `kind` (lib/size); with no size module
-- at all, yes (as before 1.3.0)
function F.bigEnough(mon, kind)
  local Z = F.size()
  if not Z then return true end
  return (Z.carries(mon, kind))
end

-- Can `mon` carry the player in FLIGHT? The same rule as the party menu's
-- FLY: it knows FLY, or the game grants it FLY without the move (a mod's
-- HM-without-teaching, through fieldmove.eligibility -- `granted` when the
-- party menu already shows it a FLY row) and its species can learn FLY;
-- and it's 2'06" or taller. (The badge and outdoors: the takeoff's own
-- checks, as ever.) true, or false and why ("move" | "learn" | "small" |
-- "unknown").
function F.canCarryFly(mon, granted)
  local A = arm()
  if isEgg(mon) or not A then return false, "move" end
  local how = false
  if A.canFly then
    local ok, r = pcall(A.canFly, mon)
    if ok then how = r end
  end
  if how ~= true then
    if not (how == "mod" or granted) then return false, "move" end
    local learns = nil
    if A.learns then
      local ok, r = pcall(A.learns, mon.species, "FLY")
      if ok then learns = r end
    end
    if learns ~= true then return false, "learn" end
  end
  local Z = F.size()
  if Z then
    local ok, why = Z.carries(mon, "fly")
    if not ok then return false, why end
  end
  -- (1.4.0) and only with a follower mod to draw it carrying you
  if not F.hasMount(mon) then return false, "art" end
  return true
end

-- (1.4.0) is there a follower mod's art for `mon` (Vivid Worlds OG, Untamed
-- Tohjo, Wilds of Hoenn, Untamed Advanced)? Without one, FLIGHT isn't offered
-- (the game's own FLY stays), the surf ride stands aside, and you can't ride.
function F.hasMount(mon, game)
  if type(mon) ~= "table" then return false end
  local A = arm()
  if not game and A and A.game then
    local okG, g = pcall(A.game)
    if okG then game = g end
  end
  local ok, art = pcall(Mount.resolve, V.generation or 1, game or S.game, mon, nil)
  return ok and type(art) == "table"
end


-- does `mon` know SURF (move 57 in every generation, or by name)?
local function knowsSurf(mon)
  if type(mon) ~= "table" or type(mon.moves) ~= "table" then return false end
  for _, m in ipairs(mon.moves) do
    local id = m
    if type(m) == "table" then id = m.id or m.move or m.name end
    if tonumber(id) == 57 then return true end
    if type(id) == "string" and id:upper():gsub("^MOVE_", ""):gsub("%s+", "_") == "SURF" then return true end
  end
  return false
end
F.knowsSurf = knowsSurf

-- the party's lead: the first Pokemon that is no egg and can still stand
local function leadMon(A)
  if not A.party then return nil end
  local ok, party = pcall(A.party)
  if not ok or type(party) ~= "table" then return nil end
  -- (1.3.4) Untamed Tohjo's chosen follower, where one was picked
  for _, m in ipairs(party) do
    if type(m) == "table" and m._owmFollow and (tonumber(m.hp) or 1) > 0 then return m end
  end
  for _, m in ipairs(party) do
    if not isEgg(m) and (tonumber(m.hp) or 1) > 0 then return m end
  end
  return nil
end

-- the Pokemon walking behind the player: a follower mod's own word where it
-- says (Vivid Worlds OG's and Wilds of Hoenn's followerAdapter.mon), else
-- the party's lead (the engine's followers, Untamed Tohjo / Advanced)
local FOLLOWER_MODS = { "vivid_worlds_og", "wilds_of_hoenn" }
local function followerMon(A)
  for _, id in ipairs(FOLLOWER_MODS) do
    local found = Mount.find(id)
    local fa = found and type(found.exports) == "table" and found.exports.followerAdapter
    if type(fa) == "table" and type(rawget(fa, "mon")) == "table" then return fa.mon end
  end
  return leadMon(A)
end

local function sameMon(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  if rawequal(a, b) then return true end
  if a.species ~= b.species then return false end
  if a.personality ~= nil or b.personality ~= nil then return a.personality == b.personality end
  -- Gen 1 / 2: no personality value; the trainer, level and stats say it
  return a.level == b.level and (a.otId or a.ot) == (b.otId or b.ot) and a.exp == b.exp
end
F._sameMon = sameMon

-- back from the water with the follower hidden under the player: it comes
-- out beside them, as after a landing
function F.surfFollowerBack()
  local A = arm()
  if A and A.placeFollowers and not F.aloft() then V.try("flight.followers_place", A.placeFollowers) end
  if not F.aloft() then V.try("flight.followers_show", F.showFollowers) end
end

local pickSurfMonRaw
-- (1.3.0) under 2 feet, no Pokemon is drawn under the player: the game's own
-- surf sprite, as for a Pokemon with no art
local function pickSurfMon(A)
  local m = pickSurfMonRaw(A)
  if m ~= nil and not F.bigEnough(m, "surf") then return nil end
  return m
end
function pickSurfMonRaw(A)
  local p = SR.pending
  SR.pending = nil
  if p ~= nil and not isEgg(p) and frameNo - (SR.pendingAt or -1e9) <= 30 then return p end
  local okG, gameMon = false, nil
  if A.surfMon then okG, gameMon = pcall(A.surfMon) end
  if not okG then gameMon = nil end
  local m = menuMon
  menuMon = nil                   -- (one surf per pick)
  if m ~= nil and frameNo - menuAt <= F.SURF_MENU_FRAMES and not isEgg(m)
     and (knowsSurf(m) or rawequal(m, gameMon)) then
    return m
  end
  if type(gameMon) == "table" then return gameMon end
  -- no Pokemon the game would surf with: no ride (the game's own sprite),
  -- never just whoever leads the party
  return nil
end

function dropSurf()
  SR.on, SR.mon, SR.art, SR.geo, SR.failed, SR.noMon = false, nil, nil, nil, false, false
end
F.dropSurf = dropSurf

-- each frame: is the player surfing (and the ride on)? who carries them?
-- Emerald Lens's own ridden Pokemon (its SURF row set to a kit for this
-- game) draws the surfing player: the surf ride stands aside for it. With
-- its SURF row OFF (the look's blob or the game's), the surf ride draws.
-- Read again once a second (the option can change from its menu).
local lensKit = { at = -1000, on = false }
function F.lensSurfs()
  if frameNo - lensKit.at < 60 and lensKit.at >= 0 then return lensKit.on end
  lensKit.at = frameNo
  lensKit.on = false
  local A = arm()
  if A and A.lensFamily and Mount.lensSurfKit then
    local okF, fam = pcall(A.lensFamily)
    if okF and fam then
      local okK, kit = pcall(Mount.lensSurfKit, fam)
      lensKit.on = okK and kit ~= nil
    end
  end
  return lensKit.on
end
function F._lensRecheck() lensKit.at = -1000 end

-- (1.3.2) coming down onto open water: the Pokemon you'll surf on, its art
-- resolved and drawn once off screen on the way down, so its sheets are
-- loaded (Wilds of Hoenn loads one a frame) and it's under you the moment
-- you touch the water -- never the game's own surf sprite first
local surfWarm = nil
local function warmSurf(A)
  if not (A and A.surfMon and F.surfOn()) or F.lensSurfs() then return end
  if surfWarm and frameNo - surfWarm.at < 30 then return end
  local okM, m = pcall(A.surfMon)
  if not (okM and type(m) == "table") then return end
  if surfWarm and surfWarm.art and sameMon(surfWarm.mon, m) then surfWarm.at = frameNo return end
  local game = nil
  if A.game then
    local okG, g = pcall(A.game)
    if okG then game = g end
  end
  local okR, art = pcall(Mount.resolve, V.generation or 1, game or S.game, m, nil)
  if not (okR and type(art) == "table") then surfWarm = { mon = m, at = frameNo } return end
  if art.mode then V.try("flight.surf_mode", art.mode, art, "surf") end
  local G = love and love.graphics
  if G and G.newCanvas and G.setCanvas and G.push and G.pop and G.origin and G.clear then
    if not shiftCanvas then
      local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H, { dpiscale = 1 })
      if okC then shiftCanvas = c end
    end
    if shiftCanvas then
      local data = frameAt(G, art, S.facing or "down", 0)
      if data and type(data.release) == "function" then pcall(data.release, data) end
    end
  end
  surfWarm = { mon = m, art = art, at = frameNo }
end
function F._surfWarm() return surfWarm end

-- HM03: the Gen 3 games' 0-based machine index for it
local SURF_MACHINE = 52

-- knows SURF, or its species can be taught it
function F.canSurfMon(m)
  if type(m) ~= "table" or isEgg(m) then return false end
  if knowsSurf(m) then return true end
  local species = m.species or m.speciesId
  if species == nil then return false end
  if (V.generation or 1) == 3 then
    local P = V.loaded("src.core.game3.pokemon")
    if not (P and type(P.canLearnTmIndex) == "function") then return false end
    local ok, yes = pcall(P.canLearnTmIndex, species, SURF_MACHINE)
    return ok and yes == true
  end
  local A = arm()
  local ok, game = pcall(function() return A and A.game and A.game() end)
  game = ok and game or S.game
  local data = game and game.data
  local def = data and data.pokemon and data.pokemon[species]
  for _, move in ipairs(def and def.tmhm or {}) do
    if move == "SURF" then return true end
  end
  return false
end

-- who is carrying the player on the water: the surf ride's Pokemon, else the
-- one the game surfs with (its own sprite, a sprite mod's, or diving)
local carrier = nil
local function waterAway(A)
  if SR.mon ~= nil then
    carrier = SR.mon
  elseif carrier == nil then
    local m = menuMon
    if m ~= nil and frameNo - menuAt <= F.SURF_MENU_FRAMES and knowsSurf(m) then
      carrier = m
    elseif A.surfMon then
      local ok, got = pcall(A.surfMon)
      carrier = ok and type(got) == "table" and got or nil
    end
  end
  local f = followerMon(A)
  return not F.canSurfMon(f) or sameMon(f, carrier)
end

local hidOnWater = false
-- followers on the water: away unless they can swim along; back beside you
-- once they may be out again (a flight or a ground ride brings its own back)
local function waterFollowers(A)
  local away = false
  if F.swimming() then
    S.waterAway = waterAway(A)
    away = S.waterAway
  else
    S.waterAway, carrier = nil, nil
  end
  if away then
    F.keepHidden()
  elseif hidOnWater and S.phase == "idle" and not RD.on then
    F.surfFollowerBack()
  end
  hidOnWater = away
end

local surfRide
local function surfFrame()
  surfRide()
  local A = arm()
  if A then V.try("flight.water_followers", waterFollowers, A) end
  local okF, Follow = pcall(V.require, "follow")
  if okF and type(Follow) == "table" and Follow.keepReach then V.try("follow.reach", Follow.keepReach) end
end

function surfRide()
  frameNo = frameNo + 1
  local A = arm()
  if S.phase ~= "idle" and S.target and S.target.surf then V.try("flight.surf_warm", warmSurf, A) end
  local riding = false
  if A and A.surfRiding and F.surfOn() and S.phase == "idle" and S.perch == nil and not F.lensSurfs() then
    local ok, r = pcall(A.surfRiding)
    riding = ok and r == true
  end
  if not riding then
    -- (a surf no Pokemon could be found for ends too: the next one looks again)
    if SR.mon ~= nil or SR.on or SR.noMon then dropSurf() end
    return
  end
  if SR.mon == nil and not SR.noMon then
    SR.mon = pickSurfMon(A)
    SR.noMon = SR.mon == nil
    SR.art, SR.failed, SR.clock, SR.geo = nil, false, 0, {}
    -- (its art made ready on the way down)
    if surfWarm and surfWarm.art and SR.mon ~= nil and sameMon(surfWarm.mon, SR.mon) then
      SR.art = surfWarm.art
    end
    surfWarm = nil
  end
  if not SR.art and not SR.failed and SR.mon ~= nil then
    local game = nil
    if A.game then
      local okG, g = pcall(A.game)
      if okG then game = g end
    end
    local okR, art = pcall(Mount.resolve, V.generation or 1, game or S.game, SR.mon, nil)
    if okR and type(art) == "table" then SR.art = art else SR.failed = true end
    -- its own water art where its mod has one (it then sits in the water as
    -- that mod's followers do), else its walk, sunk to its measured depth
    if SR.art and SR.art.mode then V.try("flight.surf_mode", SR.art.mode, SR.art, "surf") end
    if not okR then V.warnOnce("flight.surf_art", art) end
    SR.geo = {}
  end
  SR.on = SR.art ~= nil
  if SR.on then
    SR.clock = SR.clock + 1
    local ok, err = pcall(SR.art.tick, SR.art, SR.clock)
    if not ok then
      V.warnOnce("flight.surf_tick", err)
      SR.art, SR.on, SR.failed = nil, false, true
    end
  end
end
F.surfFrame = surfFrame

-- the shape of `art` facing `facing`, measured once (height, seat, shifts)
local function geoFor(store, art, facing, clock)
  local geo = store[facing]
  if geo then return geo end
  geo = { h = CELL }
  local okH, hh = pcall(art.height, art, facing)
  if okH and tonumber(hh) then geo.h = hh end
  local okS, sx, sy = pcall(art.seat, art, facing)
  if okS and tonumber(sx) and tonumber(sy) then geo.seatX, geo.seatY = sx, sy end
  geo.k = 1   -- (1.4.0: measured as drawn, F.asDrawn: nothing to grow)
  -- (1.3.5: the seat on its own body is measured on the water too)
  geo.forRide, geo.forSurf = true, store == SR.geo and not art.water
  store[facing] = geo
  F.remeasureGeo(geo, art, facing, clock)
  return geo
end

-- (1.3.2) what is read off the art's own pixels -- the body's shift on its
-- wing beat, its depth in the water, the ground ride's seat -- measured
-- again while its art isn't drawn yet. Wilds of Hoenn loads one sheet a
-- frame and builds imported PMD art in the background, so a first try can
-- find nothing; 1.3.1 kept that empty measurement for the whole ride or
-- surf (no shift: the rider jittered on the beat; no depth: sunk by its
-- height alone; no seat: sat by its height alone, over its head). Each is
-- kept once found; tried every F.RIDE_RETRY frames, F.RIDE_TRIES times.
local function due(geo, key)
  local tries = geo[key .. "Tries"] or 0
  if tries >= F.RIDE_TRIES then return false end
  if frameNo - (geo[key .. "At"] or -1000) < F.RIDE_RETRY then return false end
  geo[key .. "At"], geo[key .. "Tries"] = frameNo, tries + 1
  return true
end
F._due = due

function F.remeasureGeo(geo, art, facing, clock)
  if geo.shifts == nil and art.beat ~= nil and due(geo, "shift") then
    local okM, d = pcall(F.measureShifts, art, facing, clock)
    if not okM then
      V.warnOnce("flight.shift", d)
      geo.shiftTries = F.RIDE_TRIES
    elseif d then
      -- (measured at the sheet's size: as drawn)
      if geo.k ~= 1 then for b, v in pairs(d) do d[b] = floor(v * geo.k + 0.5) end end
      geo.shifts, geo.shift = d, d[1]
    end
  end
  if geo.forSurf and geo.sink == nil and due(geo, "sink") then
    local okK, k = pcall(F.measureSink, art, facing, clock)
    if not okK then geo.sinkTries = F.RIDE_TRIES
    elseif k then geo.sink = floor(k * geo.k + 0.5) end
  end
  if geo.forRide then F.remeasureSeat(geo, art, facing, clock) end
end

-- (1.3.2) the ground ride's seat, measured again while its art isn't drawn
-- yet: Wilds of Hoenn loads one sheet a frame, and builds imported PMD art
-- in the background, so the first try can find nothing. 1.3.1 kept that
-- empty measurement for the whole ride (the rider then sat by its height
-- alone, over its head). A seat found is kept.
function F.remeasureSeat(geo, art, facing, clock)
  -- (seated for the rider as drawn: a new look, a new seat)
  local R = F.riderShape(facing)
  local rkey = R and R.key or false
  if geo.riderKey ~= rkey then
    geo.riderKey, geo.ride, geo.rideTries, geo.rideAt = rkey, nil, 0, -1000
  end
  if geo.ride or not due(geo, "ride") then return end
  local okR, seat = pcall(F.measureRideSeat, art, facing, clock, R)
  if not okR then
    V.warnOnce("flight.ride_seat", seat)
    geo.rideTries = F.RIDE_TRIES
  elseif seat then
    geo.ride = F.scaleSeat(seat, geo.k)
  end
end

-- (1.3.5) In the air and on the water the seat was a fixed way up the art's
-- height. Art with empty room in its frame, or a low or sloping back, left
-- you sitting on nothing above it. That seat stays where it rests on the
-- Pokemon; where it is over the seat measured on its body (F.rideSeat, the
-- ground ride's), you're lowered onto that one. `shiftX, seatH` the height
-- seat at mount scale `s`; returns the seat to use. Never raises you.
F.SEAT_SLACK = 1
function F.onBody(geo, art, shiftX, seatH, s, facing)
  local seat = geo and geo.ride
  if not seat or not seat.seatH then return shiftX, seatH end
  local on, dx = seat.seatH, seat.dx or 0
  if seat.cols and art.frameInfo then
    local okC, _, col = pcall(art.frameInfo, art)
    local m = okC and col and seat.cols[col]
    if m then on, dx = on - m.dy, dx + m.dx end
  end
  on = on * s
  -- (1.4.0: the seat measured on its body, every way you face: on its
  -- middle, your feet on it, never sunk in by its height alone)
  return floor(dx * s + 0.5), on
end

-- px the surfing mount sits under the water line, for art `h` px tall
-- (when its shape can't be measured)
function F.surfSink(h)
  return max(F.SURF_SINK_MIN, min(F.SURF_SINK_MAX, floor((tonumber(h) or CELL) * F.SURF_SINK + 0.5)))
end

-- How deep land art sits in the water, from its own shape (`rows`, as
-- opaqueRows reads a frame): a body floats with the water at its widest --
-- a Lapras's shell, a Wailmer's belly -- so the water line goes just under
-- the widest row of its lower body, never deeper than F.SURF_SINK of its
-- height (a slim one) and never shallower than F.SURF_SINK_MIN. Pure.
function F.bodySink(rows, y0, y1)
  if not (y0 and y1) or y1 < y0 then return nil end
  local h = y1 - y0 + 1
  local deepest = max(F.SURF_SINK_MIN, floor(h * F.SURF_SINK + 0.5))
  local top = y1 - deepest
  local wide, widest = nil, -1
  for y = y1, max(y0, top), -1 do
    local n = 0
    local row = rows[y]
    if row then for _ in pairs(row) do n = n + 1 end end
    if n > widest then wide, widest = y, n end
  end
  if not wide then return nil end
  return max(F.SURF_SINK_MIN, min(deepest, F.SURF_SINK_MAX, y1 - wide))
end

-- its rest frame drawn off screen, its depth in the water measured
function F.measureSink(art, facing, clock)
  local G = love and love.graphics
  if not (art and G and G.newCanvas and G.setCanvas and G.push and G.pop and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H, { dpiscale = 1 })
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  local c0 = 0
  if art.beat ~= nil then c0 = clockFor(art, 0, max(2, floor(tonumber(art.beats) or 2))) or 0 end
  local data = frameAt(G, art, facing, c0)
  V.try("flight.sink_tick", art.tick, art, clock or 0)
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not okR then return nil end
  return F.bodySink(rows, y0, y1)
end

-- ------- the ground ride's seat (1.3.2) --------------------------------------------
--
-- On foot the rider sits ON the Pokemon, on its own art as it's drawn
-- walking: its silhouette (a few frames of its walk, drawn off screen once
-- per heading) is read for
--   left / right  its back: the rider shifted toward its tail (the body's
--                 rear 35-80% from the head) by at most a quarter of its body
--                 or F.RIDE_SHIFT_PX, and only while most of the rider still
--                 has body under it -- never off its rear edge
--   up            (going away) centred over its back
--   down          (coming toward you) behind it, head and shoulders over its
--                 head, the rider's lower edge hidden behind its body ALL the
--                 way across (no gap where its outline dips: a round head, a
--                 Haunter's spikes); when its outline is too uneven for that,
--                 seated on it as going away
-- and in every heading the rider's lower edge is sunk well into the body
-- under it (F.RIDE_SINK_IN of the body's height there, at least
-- F.RIDE_SINK_MIN px): touching it, whatever its shape, a floater's hover
-- included. 1.3.1 seated side on by the highest back line and walked the
-- seat back off its head for up to half its length, which left a rider
-- perched on the rear edge of a round one (Haunter, Gengar, Snorlax), and
-- seated coming toward you by the one highest point over the middle, so the
-- rider floated wherever the outline dipped. Stray specks of art apart from
-- the body (a sparkle, a detached hand) don't count.
F.RIDE_BACK_FROM, F.RIDE_BACK_TO = 0.35, 0.80   -- of its length, from the head
F.RIDE_SHIFT_MAX = 0.25                         -- the seat's sideways shift, at most this of its length
F.RIDE_SHIFT_PX = 8                             -- ...and never more than this, px
F.RIDE_COVER = 0.6                              -- the rider's columns with body under them, at least
F.RIDE_ON = 0.7                                 -- ...and touching it on the row its edge rests on
F.RIDE_SINK_IN = 0.34                           -- the rider sunk this much of the body's height under it
F.RIDE_SINK_DOWN = 0.24                         -- ...coming toward you: its face is down there
F.RIDE_SINK_MIN = 3                             -- ...at least this many px
F.HEAD_HIDE = 0.34                              -- coming toward you: of you behind its head
F.TAIL_HIDE = 0.3                               -- going away: of you behind a raised tail
F.TAIL_HALF = 6                                 -- ...this far either side of your middle, px
-- the Pokemon (National Dex) with a tail that stands up behind them
F.TAILS = {}
for _, n in ipairs({
  4, 5, 6, 7, 8, 9, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 37,
  38, 52, 53, 58, 59, 63, 64, 77, 78, 86, 87, 104, 105, 111, 112, 115, 116, 117, 128, 130, 133, 134,
  135, 136, 142, 144, 145, 146, 147, 148, 149, 150, 151, 155, 156, 157, 158, 159, 160, 161, 162,
  172, 179, 180, 181, 190, 196, 197, 203, 206, 207, 215, 227, 228, 229, 230, 235, 243, 244, 245,
  248, 249, 250, 252, 253, 254, 255, 256, 257, 258, 259, 260, 261, 262, 263, 264, 278, 279, 300,
  301, 303, 306, 309, 310, 321, 322, 323, 329, 330, 335, 336, 349, 350, 352, 359, 371, 372, 373,
  380, 381, 383, 384, 389, 390, 391, 392, 399, 400, 403, 404, 405, 408, 409, 417, 418, 419, 424,
  427, 428, 431, 432, 434, 435, 441, 443, 444, 445, 447, 448, 451, 452, 464, 466, 467, 470, 471,
  472, 483, 484, 485, 487, 495, 496, 497, 498, 499, 500, 501, 502, 503, 504, 505, 506, 507, 508,
  509, 510, 511, 512, 513, 514, 515, 516, 522, 523, 543, 544, 545, 551, 552, 553, 559, 560, 566,
  567, 570, 571, 572, 573, 610, 611, 612, 619, 620, 621, 626, 627, 628, 629, 630, 633, 634, 635,
  636, 638, 639, 640, 643, 644, 646, 647, 653, 654, 655, 659, 660, 661, 662, 663, 667, 668, 672,
  673, 676, 677, 678, 694, 695, 696, 697, 698, 699, 700, 701, 702, 716, 717, 725, 726, 727, 731,
  732, 733, 734, 735, 744, 745, 749, 750, 757, 758, 766, 772, 773, 782, 783, 784, 791, 800, 807,
  813, 814, 815, 817, 818, 819, 820, 821, 822, 823, 827, 828, 835, 836, 848, 849, 870, 871, 878,
  879, 880, 881, 882, 883, 885, 886, 887, 888, 889, 890, 896, 897, 899, 900, 903, 906, 907, 908,
  909, 910, 911, 912, 913, 914, 915, 916, 921, 922, 923, 926, 927, 931, 940, 941, 942, 943, 967,
  973, 978, 980, 987, 997, 998, 1002, 1003, 1005, 1007, 1008, 1009, 1010, 1014, 1016, 1020, 1022,
  1023, 1028, 1029, 1030, 1031 }) do
  F.TAILS[n] = true
end
-- (1.4.0) Giratina and Kyurem (every form): nothing of theirs is raised
-- behind you going away -- their tails trail low -- so you're drawn whole
-- in front of them
F.TAILS[487], F.TAILS[646] = nil, nil
-- coming toward you: the tails that stand up above the head, read off Wilds of
-- Hoenn's HG/SS and PMD sheets (Vivid Worlds OG's HG/SS are the same art):
-- [art key] = { rows from the sprite's top to the head, the sprite's height }
F.TAIL_UP = {
  -- (1.4.0) Raikou's and Entei's manes stand above the head too: you sit in
  -- front of them, behind the head
  -- (a head as big as the rider: only your feet behind it, never cut off)
  [243] = { 7, 20, hide = 0.12 }, [244] = { 3, 10 },
  [19] = { 8, 19 }, [20] = { 6, 21 }, [38] = { 10, 23 }, [52] = { 9, 23 }, [53] = { 10, 26 },
  [58] = { 9, 20 }, [59] = { 10, 28 }, [128] = { 11, 27 }, [134] = { 10, 26 }, [144] = { 9, 25 },
  [151] = { 7, 24 }, [162] = { 15, 26 }, [190] = { 7, 21 }, [196] = { 9, 26 }, [262] = { 9, 26 },
  [264] = { 8, 22 }, [300] = { 5, 17 }, [301] = { 6, 24 }, [403] = { 8, 19 }, [404] = { 12, 25 },
  [405] = { 12, 29 }, [417] = { 4, 18 }, [418] = { 7, 22 }, [431] = { 9, 21 }, [432] = { 3, 22 },
  [434] = { 9, 19 }, [435] = { 10, 23 }, [508] = { 6, 25 }, [509] = { 7, 21 }, [510] = { 11, 27 },
  [725] = { 4, 21 }, [726] = { 6, 23 }, [1002] = { 8, 29 }, ["019-alola"] = { 8, 19 },
  ["020-alola"] = { 6, 21 }, ["038-alola"] = { 9, 25 }, ["052-alola"] = { 10, 23 },
  ["053-alola"] = { 10, 26 }, ["059-hisui"] = { 10, 29 }, ["128-paldea_combat_breed"] = { 10, 27 },
  ["128-paldea_aqua_breed"] = { 10, 27 }, ["128-paldea_blaze_breed"] = { 10, 28 },
  ["144-galar"] = { 8, 25 },
  -- (a crest is no tail, but stands above the head the same way)
  [983] = { 18, 42 },
  -- the big fliers whose tail stands over their head
  [249] = { 12, 34 }, [250] = { 20, 35 }, [643] = { 12, 44 }, [644] = { 14, 44 },
  [717] = { 11, 35 }, ["641-therian"] = { 16, 36 },
  -- (1.6.0) read off every sheet of Vivid Worlds 2.4.4: Moltres, Mantine,
  -- Wailord, Flygon, Yanmega, Pyroar, Tyrantrum, Passimian, Drampa, Zacian and
  -- Zamazenta, Basculegion, Cetitan, Dondozo
  [146] = { 11, 37 }, ["146-galar"] = { 13, 39 }, [226] = { 17, 47 }, [321] = { 11, 56 }, [330] = { 15, 36 },
  [469] = { 11, 32 }, [668] = { 9, 26 }, [697] = { 10, 46 }, [766] = { 14, 35 }, [780] = { 15, 37 },
  [888] = { 11, 57 }, ["888-crowned"] = { 12, 57 }, [889] = { 15, 51 }, ["889-crowned"] = { 15, 54 },
  [902] = { 15, 45 }, ["902-female"] = { 15, 46 }, [975] = { 18, 65 }, [977] = { 12, 54 },
}
-- (1.3.5) and where the floating (levitating) water sheet differs
F.TAIL_UP_FLOAT = { [249] = { 13, 27 } }
-- (1.3.5) the same, read off the HG/SS swimming sheets (first frame of each)
F.TAIL_UP_SWIM = {
  [79] = { 6, 15 }, [128] = { 9, 20 }, [134] = { 8, 19 }, [151] = { 6, 19 }, [162] = { 12, 19 },
  [264] = { 9, 16 }, [319] = { 7, 19 }, [367] = { 9, 20 }, [368] = { 9, 20 }, [369] = { 11, 19 },
  [400] = { 8, 19 }, [418] = { 8, 17 }, [507] = { 6, 17 }, [508] = { 6, 19 }, [550] = { 5, 13 },
}
-- (1.6.0) and the tails the swimming and floating sheets keep in the air
-- (only Pokemon that can learn SURF)
for k, v in pairs({ [226] = { 16, 42 }, [321] = { 9, 41 }, [780] = { 13, 25 }, [902] = { 10, 33 }, [977] = { 11, 38 } }) do
  F.TAIL_UP_SWIM[k], F.TAIL_UP_FLOAT[k] = v, v
end
F.TAIL_UP_PMD = {
  ["019-alola"] = { 8, 23 }, [504] = { 11, 24 }, [507] = { 9, 27 }, [510] = { 8, 29 },
  ["645-therian"] = { 9, 36 }, [757] = { 10, 28 }, [916] = { 7, 29 },
  -- (1.6.0) long bodies coming at you, and tails held high
  [780] = { 14, 36 }, [851] = { 26, 48 }, [902] = { 14, 40 }, ["902-female"] = { 14, 40 }, [960] = { 13, 28 },
  [968] = { 28, 50 }, [975] = { 13, 40 }, [976] = { 12, 37 }, [977] = { 22, 58 }, [982] = { 18, 48 },
}
-- (and cut at the water, as PMD swims)
F.TAIL_UP_PMD_SWIM = { [780] = { 11, 23 }, [902] = { 11, 30 }, ["902-female"] = { 11, 30 }, [960] = { 9, 20 },
  [976] = { 9, 24 }, [977] = { 19, 41 } }
F.TAIL_UP[870], F.TAIL_UP[890] = { 12, 36 }, { 26, 48 }
F.RIDE_SEAT_UP = 0.45                           -- (unmeasured) seat, of its height, going away
F.RIDE_SEAT_DOWN = 0.50                         -- (unmeasured) coming toward you
F.RIDE_SHIFT_DEFAULT = 3                        -- (unmeasured) px toward the tail
F.RIDE_SPECK = 0.15                             -- art apart from the body under this share of it: a speck
-- the rider's own height (px above its feet: the player's sprite) and how
-- much of it shows over the Pokemon's head when it sits behind
F.RIDER_H = { 16, 16, 22 }
-- (1.3.2: every art style is seated on its own silhouette -- GBC, GBA and
-- party icons too; kept for mods that read it)
F.RIDE_SEAT_STYLES = setmetatable({}, { __index = function() return true end })
F.RIDER_PEEK = 0.36
F.RIDER_PEEK_MIN = 4                            -- px of the rider over its head, at least, seated behind
F.RIDER_W = 10                                  -- the rider's body, px across
F.RIDE_SAMPLES = 4                              -- walk frames measured per heading
F.RIDE_RETRY = 12                               -- frames between tries while its art isn't loaded yet
F.RIDE_TRIES = 30                               -- ...this many, then its height decides

-- the body of a silhouette `rows` (opaqueRows' sets): rows with every speck
-- apart from it (a piece under F.RIDE_SPECK of the largest) left out. Pure.
function F.bodyRows(rows, y0, y1)
  if not (y0 and y1) then return rows, y0, y1 end
  local id, sizes, n = {}, {}, 0
  local function key(x, y) return y * 4096 + x end
  for y = y0, y1 do
    local row = rows[y]
    if row then
      for x in pairs(row) do
        local k = key(x, y)
        if not id[k] then
          n = n + 1
          local stack, size = { x, y }, 0
          id[k] = n
          while #stack > 0 do
            local cy = table.remove(stack)
            local cx = table.remove(stack)
            size = size + 1
            for dy = -1, 1 do
              local r = rows[cy + dy]
              if r then
                for dx = -1, 1 do
                  local nx = cx + dx
                  if r[nx] then
                    local nk = key(nx, cy + dy)
                    if not id[nk] then id[nk] = n; stack[#stack + 1] = nx; stack[#stack + 1] = cy + dy end
                  end
                end
              end
            end
          end
          sizes[n] = size
        end
      end
    end
  end
  if n <= 1 then return rows, y0, y1 end
  local big = 0
  for i = 1, n do if sizes[i] > big then big = sizes[i] end end
  local out, b0, b1 = {}, nil, nil
  for y = y0, y1 do
    local row = rows[y]
    if row then
      for x in pairs(row) do
        if sizes[id[key(x, y)]] >= big * F.RIDE_SPECK then
          out[y] = out[y] or {}
          out[y][x] = true
          b0 = b0 or y
          b1 = y
        end
      end
    end
  end
  if not b0 then return rows, y0, y1 end
  return out, b0, b1
end

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  return list[floor((#list + 1) / 2)]
end

-- The seat on a silhouette `rows` (opaqueRows' sets, y0..y1) whose tile
-- bottom is row `feet` and centre column `cx`, for a rider `riderH` px tall
-- (default this generation's): { lift (px the rider's feet are raised above
-- the tile bottom), seatH (its lower edge, after the sink, above the tile
-- bottom), dx (px, + right), topC (its top over the centre), behind (the
-- rider drawn behind it) }, or nil. Pure.
-- (1.3.2) the rider as drawn: { h (px its art reaches above its feet), x0,
-- x1 (the columns of its lower edge, where the seat cuts it, from the tile's
-- centre), pad (empty rows between its art and its feet) }. Read off the
-- player's own sprite (F.riderShape: the game's, or any player-sprite mod's
-- -- Emerald Lens's looks run 19 to 30 px tall and up to 28 across); a number
-- is a height alone, nil this generation's usual player.
F.RIDER_COLS = { { -7, 6 }, { -7, 6 }, { -5, 4 } }   -- (the usual player's lower edge, by generation)
function F.riderSpec(R)
  if type(R) == "table" and tonumber(R.h) then return R end
  local g = V.generation or 1
  local c = F.RIDER_COLS[g] or F.RIDER_COLS[3]
  return { h = tonumber(R) or F.RIDER_H[g] or CELL, x0 = c[1], x1 = c[2], pad = 0 }
end
-- the rider's shape off a silhouette of its own standing frame (`rows`,
-- y0..y1, its feet on row `feet`, its tile's centre column `cx`). Pure.
function F.riderMetrics(rows, y0, y1, feet, cx)
  if not (y0 and y1) or y1 < y0 then return nil end
  local pad = max(0, feet - (y1 + 1))
  local c = floor(cx)
  -- its lower edge: its hips and legs just above where the seat cuts it --
  -- the solid run through its middle on the row over the cut, not hair or
  -- a hand hanging at its side (a ponytail swinging out behind)
  local cut = feet - pad - Mount.SINK
  local lo, hi = nil, nil
  for y = cut - 1, max(y0, cut - 4), -1 do
    local row = rows[y]
    if row then
      -- the run through the middle, else the nearest one to it
      local best, bestD = nil, nil
      local xs = {}
      for k in pairs(row) do xs[#xs + 1] = k end
      table.sort(xs)
      local i = 1
      while i <= #xs do
        local j = i
        while j < #xs and xs[j + 1] == xs[j] + 1 do j = j + 1 end
        local a0, a1 = xs[i], xs[j]
        local d = (c >= a0 and c <= a1) and 0 or min(abs(c - a0), abs(c - a1))
        if not bestD or d < bestD or (d == bestD and a1 - a0 > best[2] - best[1]) then
          best, bestD = { a0, a1 }, d
        end
        i = j + 1
      end
      if best then lo, hi = best[1], best[2] break end
    end
  end
  if not lo then
    for y = y0, y1 do
      local row = rows[y]
      if row then
        for xx in pairs(row) do
          if not lo or xx < lo then lo = xx end
          if not hi or xx > hi then hi = xx end
        end
      end
    end
  end
  if not lo then return nil end
  if hi - lo < 3 then lo, hi = c - 2, c + 1 end
  -- (h: the art's own height; it's drawn lowered by `pad`, its feet on the seat)
  return { h = max(4, feet - pad - y0), x0 = lo - c, x1 = hi - c, pad = pad }
end

-- The player's own sprite as it's drawn on a Pokemon's back (standing, on
-- foot), facing `facing`: the arm reads it off the game's sprite record --
-- the game's own look or whatever a player-sprite mod (Emerald Lens, a
-- PRISM import) put there; nothing needs to be installed. Measured once per
-- look and heading, the look asked after every F.RIDER_RECHECK frames; nil
-- (the usual player's size) where the arm can't say.
-- (1.3.2) what the ride really drew as the rider: while the ride draws the
-- player, the biggest image drawn is recorded (the player's sprite, from
-- whoever supplied it: the game, Emerald Lens -- its Game Boy or its
-- NDS-sized looks, in all three generations -- or another mod), then its
-- pixels are read off screen once and mapped back onto the ride's tile, so
-- the seat is fitted to the art actually on screen. Nothing is drawn
-- differently; love.graphics.draw is only watched for that one call.
local capture = { on = false, best = nil, area = 0 }
local capPrevDraw = nil
local function capDraw(img, a, ...)
  if capture.on and (type(img) == "userdata" or type(img) == "table") and img.typeOf then
    local okT, isTex = pcall(img.typeOf, img, "Texture")
    if okT and isTex then
      local quad, x, y, r, sx, sy, ox, oy
      local okQ, isQuad = false, false
      if (type(a) == "userdata" or type(a) == "table") and a.typeOf then okQ, isQuad = pcall(a.typeOf, a, "Quad") end
      if okQ and isQuad then
        quad = a
        x, y, r, sx, sy, ox, oy = ...
      else
        x, y, r, sx, sy, ox, oy = a, ...
      end
      local qx, qy, qw, qh
      if quad then qx, qy, qw, qh = quad:getViewport() else qx, qy = 0, 0; qw, qh = img:getDimensions() end
      sx = tonumber(sx) or 1
      sy = tonumber(sy) or sx
      local area = abs(qw * qh * sx * sy)
      if (tonumber(r) or 0) == 0 and area > capture.area then
        local G = love.graphics
        x, y, ox, oy = tonumber(x) or 0, tonumber(y) or 0, tonumber(ox) or 0, tonumber(oy) or 0
        local x0, y0 = G.transformPoint(x - ox * sx, y - oy * sy)
        local x1, y1 = G.transformPoint(x + (1 - ox) * sx, y - oy * sy)
        local x2, y2 = G.transformPoint(x - ox * sx, y + (1 - oy) * sy)
        capture.area = area
        capture.best = { img = img, qx = qx, qy = qy, qw = qw, qh = qh,
          ox = x0, oy = y0, ux = x1 - x0, uy = y1 - y0, vx = x2 - x0, vy = y2 - y0 }
      end
    end
  end
  return capPrevDraw(img, a, ...)
end

-- the captured draw's pixels, read off screen, in px from the ride tile's
-- bottom centre (`tile`: its screen point and one px's screen step, taken
-- where the ride drew), less the shift the ride gave the rider (dx, dy)
local capCanvas = nil
local function capturedRows(best, tile, dx, dy)
  local G = love.graphics
  if not (G.newCanvas and G.newQuad) then return nil end
  local W, H = floor(best.qw), floor(best.qh)
  if W < 1 or H < 1 or W > 256 or H > 256 then return nil end
  if not capCanvas or capCanvas:getWidth() < W or capCanvas:getHeight() < H then
    local okC, c = pcall(G.newCanvas, 256, 256, { dpiscale = 1 })
    if not okC then return nil end
    capCanvas = c
  end
  local iw, ih = best.img:getDimensions()
  local quad = G.newQuad(best.qx, best.qy, W, H, iw, ih)
  G.push("all")
  local okD = pcall(function()
    G.setCanvas(capCanvas)
    G.origin()
    if G.setScissor then G.setScissor() end
    if G.setShader then G.setShader() end
    if G.setBlendMode then G.setBlendMode("alpha") end
    G.clear(0, 0, 0, 0)
    G.setColor(1, 1, 1, 1)
    G.draw(best.img, quad, 0, 0)
  end)
  G.setCanvas()
  G.pop()
  if not okD then return nil end
  local okI, data = pcall(capCanvas.newImageData, capCanvas)
  if not okI then return nil end
  local okR, src = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not okR then return nil end
  local det = tile.sx * tile.sy
  if det == 0 then return nil end
  local rows, y0, y1 = {}, nil, nil
  for v, row in pairs(src) do
    if v < H then
      for u in pairs(row) do
        if u < W then
          local X = best.ox + best.ux * (u + 0.5) + best.vx * (v + 0.5)
          local Y = best.oy + best.uy * (u + 0.5) + best.vy * (v + 0.5)
          local rx = floor((X - tile.x) / tile.sx - dx)
          local ry = floor((Y - tile.y) / tile.sy - dy)
          rows[ry] = rows[ry] or {}
          rows[ry][rx] = true
          if not y0 or ry < y0 then y0 = ry end
          if not y1 or ry > y1 then y1 = ry end
        end
      end
    end
  end
  return rows, y0, y1
end

-- ------- casting a line -------------------------------------------------------
--
-- (1.3.4) A player-sprite mod's cast art can be bigger than the game's 16 px
-- (Emerald Lens: the Gen 3 frames), with the trainer set back inside the
-- frame to make room for the rod. Gen 3 shifts such frames back itself; Gold
-- and Red don't, so the trainer jumps back as the line is cast. The arm hands
-- every draw of a fishing player here: the standing draw and the cast draw
-- are measured against each other (nothing is shown), and F.shift is the
-- nudge that puts the body back where it stood.

F.shift = { x = 0, y = 0 }
local cast = { me = nil, key = nil, big = false, img = nil, qx = 0, qy = 0, qw = 0, qh = 0, quad = nil }

-- the biggest image `draw` would put up, with nothing really drawn
local function probe(draw)
  local G = love.graphics
  local real = G.draw
  capPrevDraw = function() end
  capture.on, capture.best, capture.area = true, nil, 0
  G.draw = capDraw
  local ok = pcall(draw)
  G.draw = real
  capture.on = false
  local best = capture.best
  capture.best = nil
  return ok and best or nil
end

-- the middle of a draw's solid body (rods and lines, a px or two thick, are
-- left out), in game px
local function bodyMiddle(best)
  local s = abs(best.ux)          -- (one sheet pixel on screen)
  if s == 0 then return nil end
  local rows = capturedRows(best, { x = 0, y = 0, sx = s, sy = s }, 0, 0)
  if not rows then return nil end
  local xs, ys = {}, {}
  for y, row in pairs(rows) do
    local up, down = rows[y - 1], rows[y + 1]
    if up and down then
      for x in pairs(row) do
        if row[x - 1] and row[x + 1] and up[x - 1] and up[x] and up[x + 1]
           and down[x - 1] and down[x] and down[x + 1] then
          xs[#xs + 1], ys[#ys + 1] = x, y
        end
      end
    end
  end
  if #xs == 0 then return nil end
  table.sort(xs)
  table.sort(ys)
  local i = floor((#xs + 1) / 2)
  return xs[i], ys[i]
end

local function measureCast(me, inner)
  local G = love.graphics
  if not (G.newCanvas and G.newQuad and G.transformPoint) then return end
  local was = me.fishing
  me.fishing = nil
  local stand = probe(inner)
  me.fishing = was
  local thrown = probe(inner)
  if not (stand and thrown) then return end
  -- the game's own cast (and any 16 px art) is left exactly as it is
  if thrown.qw <= CELL and thrown.qh <= CELL - 8 then return end
  -- the game draws the frame without its bottom 8 px row (that row is the
  -- Game Boy's rod hands); bigger art needs the whole frame
  -- (a top part of a frame: it starts on a frame line of a sheet of frames
  -- 8 px taller. Cast frames can be wider than the walking ones)
  local qh = thrown.qh
  local ih = select(2, thrown.img:getDimensions())
  local half = thrown.qy % (qh + 8) == 0 and ih % (qh + 8) == 0
  if half then thrown.qh = qh + 8 end
  if thrown.qh <= CELL then return end
  local sx, sy = bodyMiddle(stand)
  local tx, ty = bodyMiddle(thrown)
  if not (sx and tx) then return end
  local dx, dy = sx - tx, sy - ty
  if abs(dx) < 3 then dx = 0 end
  if abs(dy) < 3 then dy = 0 end
  F.shift.x, F.shift.y = max(-12, min(12, dx)), max(-12, min(12, dy))
  cast.big = true
  if half then
    cast.img, cast.qx, cast.qy, cast.qw, cast.qh = thrown.img, thrown.qx, thrown.qy, thrown.qw, qh
    local iw, ih = thrown.img:getDimensions()
    cast.quad = G.newQuad(thrown.qx, thrown.qy, thrown.qw, qh + 8, iw, ih)
  end
end

-- `inner` draws the player as the game (and any sprite mod) would, `draw` as
-- the arm does (the ride and all); the arm adds F.shift to the player's spot
function F.castDraw(me, inner, draw)
  local G = love and love.graphics
  if not (G and G.draw and me.fishing) or V.option("enabled", true) == false then
    cast.me, cast.big, cast.img, F.shift.x, F.shift.y = nil, false, nil, 0, 0
    return draw()
  end
  local key = tostring(me.facing) .. ":" .. tostring(me.fishingState or "")
  if cast.me ~= me or cast.key ~= key then
    cast.me, cast.key, cast.big, cast.img, F.shift.x, F.shift.y = me, key, false, nil, 0, 0
    local ok, err = pcall(measureCast, me, inner)
    if not ok then V.warnOnce("flight.cast_measure", err) end
  end
  if not cast.img then return draw() end
  local real = G.draw
  local function whole(img, a, ...)
    if img == cast.img and type(a) ~= "number" and a and a.getViewport then
      local x, y, w, h = a:getViewport()
      if x == cast.qx and y == cast.qy and w == cast.qw and h == cast.qh then a = cast.quad end
    end
    return real(img, a, ...)
  end
  G.draw = whole
  local ok, a, b = pcall(draw)
  G.draw = real
  if not ok then error(a, 0) end
  return a, b
end

-- the cast from the air: thrown from where you sit, the lure landing on the
-- water the game is really fishing, under you
local CAST_DIR = { down = { 0, 1 }, up = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }
local ROD_HAND = { down = { 8, 8 }, up = { 6, 0 }, left = { 2, 6 }, right = { 14, 6 } }
local ROD_TIP = { down = { 11, 15 }, up = { 0, -12 }, left = { -7, 2 }, right = { 23, 2 } }
local ART_TIP = { down = { 8, 12 }, up = { 8, -18 }, left = { -14, 1 }, right = { 30, 1 } }
F.CAST_FRAMES = 16

-- (1.5.0) where the rod's tip is, from the rider's tile (the arm's cast `c`)
function F.castTipOf(c)
  local facing = CAST_DIR[c.facing] and c.facing or "down"
  local big = cast.big or c.art == true
  local tip = (big and ART_TIP or ROD_TIP)[facing]
  if not tip then return nil end
  return tip[1], tip[2]
end

-- a 1 px line, pixel by pixel (no line width or smoothing to inherit)
local function pixels(G, x0, y0, x1, y1)
  local n = max(abs(x1 - x0), abs(y1 - y0), 1)
  for i = 0, n do
    G.rectangle("fill", floor(x0 + (x1 - x0) * i / n + 0.5), floor(y0 + (y1 - y0) * i / n + 0.5), 1, 1)
  end
end

-- `c`: the arm's cast (A.cast); rx, ry: the rider's tile as drawn; wx, wy:
-- the middle of the water cell fished
function F.drawCast(c, rx, ry, wx, wy, rodOnly)
  local G = love and love.graphics
  local facing = CAST_DIR[c.facing] and c.facing or "down"
  if not (G and G.rectangle) then return end
  local big = cast.big or c.art == true
  local tip = (big and ART_TIP or ROD_TIP)[facing]
  local x0, y0 = rx + tip[1], ry + tip[2]
  local r, g, b, a = G.getColor()
  -- the rod, where the mount hides the game's own or the arm took it off
  if not big and (c.rod or facing ~= "up") then
    local hand = ROD_HAND[facing]
    G.setColor(0.36, 0.22, 0.10, 1)
    pixels(G, rx + hand[1], ry + hand[2], x0, y0)
  end
  -- (1.5.0) Angler's Cove casts its own lure: the rod only, no line or bobber
  if rodOnly then
    G.setColor(r, g, b, a)
    return
  end
  local k = min(1, (S.castFrames or F.CAST_FRAMES) / F.CAST_FRAMES)
  local mx, my = (x0 + wx) / 2, min(y0, wy) - 12
  local px, py = x0, y0
  G.setColor(0.12, 0.12, 0.16, 0.85)
  for i = 1, 12 do
    local t = k * i / 12
    local u = 1 - t
    local x = floor(u * u * x0 + 2 * u * t * mx + t * t * wx + 0.5)
    local y = floor(u * u * y0 + 2 * u * t * my + t * t * wy + 0.5)
    pixels(G, px, py, x, y)
    px, py = x, y
  end
  local dip = (k >= 1 and c.bite) and 1 or 0
  if k >= 1 then
    G.setColor(1, 1, 1, 0.55)
    G.rectangle("fill", px - 4, py + 2 + dip, 3, 1)
    G.rectangle("fill", px + 2, py + 2 + dip, 3, 1)
  end
  G.setColor(0.90, 0.16, 0.12, 1)
  G.rectangle("fill", px - 1, py - 1 + dip, 3, 2)
  G.setColor(1, 1, 1, 1)
  G.rectangle("fill", px - 1, py + 1 + dip, 3, 1)
  G.setColor(r, g, b, a)
end

-- captured shapes, by heading, for the art last seen (its key)
local captured = { key = nil, shapes = {}, at = {} }
-- the ride's call into the player's draw, watched (once in a while, and
-- whenever a heading hasn't been seen with this art)
local capRealRider, capTile, capFacing = nil, { x = 0, y = 0, sx = 1, sy = 1 }, "down"
local function capRider(dx, dy)
  local G = love.graphics
  capPrevDraw = G.draw
  capture.on, capture.best, capture.area = true, nil, 0
  G.draw = capDraw
  local ok, a, b = pcall(capRealRider, dx, dy)
  if G.draw == capDraw then G.draw = capPrevDraw end
  capture.on = false
  local best = capture.best
  capture.best = nil
  if best then
    local key = tostring(best.img) .. ":" .. best.qw .. "x" .. best.qh
    if key ~= captured.key then captured.key, captured.shapes, captured.at, captured.prov = key, {}, {}, nil end
    if captured.shapes[capFacing] == nil then
      local okR, rows, y0, y1 = pcall(capturedRows, best, capTile, dx, dy)
      local m = okR and rows and F.riderMetrics(rows, y0, y1, 0, 0) or nil
      if m then m.key = "seen:" .. key .. "/" .. capFacing end
      captured.shapes[capFacing] = m or false
    end
    captured.at[capFacing] = frameNo
  end
  if not ok then error(a, 0) end
  return a, b
end

-- drawRider, watched when the rider's shape for `facing` wants a look;
-- `tileX, tileY` the ride tile's bottom centre where the ride draws
function F.watchRider(drawRider, facing, tileX, tileY)
  local G = love and love.graphics
  if not (G and G.transformPoint and G.draw) or capture.on then return drawRider end
  local seen = captured.at[facing]
  if seen and frameNo - seen < F.RIDER_RECHECK and captured.shapes[facing] ~= nil then return drawRider end
  local x0, y0 = G.transformPoint(tileX, tileY)
  local x1 = G.transformPoint(tileX + 1, tileY)
  local _, y2 = G.transformPoint(tileX, tileY + 1)
  capTile.x, capTile.y, capTile.sx, capTile.sy = x0, y0, x1 - x0, y2 - y0
  capRealRider, capFacing = drawRider, facing
  return capRider
end
function F._captured() return captured end

F.RIDER_RECHECK = 30
local riderSeen = { at = -1000, key = nil, shapes = {} }
-- (1.5.0) A heading the rider hasn't been seen in yet (Gold / Silver /
-- Crystal and Red / Blue / Yellow only learn a rider's shape from a frame
-- really drawn) borrows the shape of one that has: the same look stands on
-- the same feet line in every heading, so the seat is already where it will
-- be when the heading is first drawn. Before, the first turn to each new
-- heading sat the rider at the default height for a frame and then jumped
-- (Emerald Lens, whose frames are taller than the game's). Left and right
-- are mirrors, so each lends to the other first.
local OTHER_HEADINGS = {
  left = { "right", "down", "up" }, right = { "left", "down", "up" },
  down = { "up", "left", "right" }, up = { "down", "left", "right" },
}
function F.siblingShape(facing)
  local order = OTHER_HEADINGS[facing]
  if not order then return nil end
  captured.prov = captured.prov or {}
  for _, other in ipairs(order) do
    local m = captured.shapes[other]
    if m and not m.provisional then
      local p = captured.prov[facing]
      if p and p.of == m then return p end
      p = { h = m.h, x0 = m.x0, x1 = m.x1, pad = m.pad, provisional = true, of = m,
        key = "prov:" .. tostring(m.key) .. ">" .. facing }
      captured.prov[facing] = p
      return p
    end
  end
  return nil
end

function F.riderShape(facing)
  -- what was really drawn, when it has been seen
  local seen = captured.shapes[facing]
  if seen then return seen end
  local A = arm()
  if not (A and A.riderKey and A.riderFrame) then return F.siblingShape(facing) end
  if frameNo - riderSeen.at >= F.RIDER_RECHECK or riderSeen.at < 0 then
    riderSeen.at = frameNo
    local okK, key = pcall(A.riderKey)
    key = okK and key or nil
    if key ~= riderSeen.key then riderSeen.key, riderSeen.shapes = key, {} end
  end
  if riderSeen.key == nil then return F.siblingShape(facing) end
  local shape = riderSeen.shapes[facing]
  if shape == nil then
    shape = false
    local okF, fr = pcall(A.riderFrame, facing)
    if okF and type(fr) == "table" then
      local okM, m = pcall(F.riderMetrics, fr.rows, fr.y0, fr.y1, fr.feet, fr.cx)
      if okM and m then
        m.key = tostring(riderSeen.key) .. "/" .. facing
        shape = m
      end
    elseif not okF then
      V.warnOnce("flight.rider_shape", fr)
    end
    riderSeen.shapes[facing] = shape
  end
  return shape or F.siblingShape(facing)
end
function F._riderForget()
  riderSeen.at, riderSeen.key, riderSeen.shapes = -1000, nil, {}
  captured.key, captured.shapes, captured.at, captured.prov = nil, {}, {}, nil
end

local function riderCols(cx, dx, R)
  local c = floor(cx + (dx or 0))
  return c + R.x0, c + R.x1, R.x1 - R.x0 + 1
end
F.riderCols = riderCols

function F.rideSeat(rows, y0, y1, facing, feet, cx, R)
  if not (y0 and y1) or y1 < y0 then return nil end
  rows, y0, y1 = F.bodyRows(rows, y0, y1)
  local colTop, colBot, xmin, xmax = {}, {}, nil, nil
  for y = y0, y1 do
    local row = rows[y]
    if row then
      for x in pairs(row) do
        if not colTop[x] then colTop[x] = y end
        colBot[x] = y
        if not xmin or x < xmin then xmin = x end
        if not xmax or x > xmax then xmax = x end
      end
    end
  end
  if not xmin then return nil end
  -- (1.3.5) a flat one a few px tall (an Arrokuda) is still sat on; (1.4.0)
  -- and one drawn wholly under its tile's line (a small swimmer low in the
  -- water): F.touch puts you down onto it
  R = F.riderSpec(R)
  local riderH, RW = R.h, R.x1 - R.x0 + 1
  local sink = Mount.SINK
  local W = xmax - xmin + 1
  local cx0 = floor(cx)
  local topCY = nil
  for x = cx0 - 3, cx0 + 3 do
    local t = colTop[x]
    if t and (not topCY or t < topCY) then topCY = t end
  end
  local out = { topC = feet - (topCY or y0), dx = 0, behind = false }

  -- the rider's columns at shift dx: how many have body, the median top and
  -- bottom of the body there, and its highest and lowest top
  local function under(dx)
    local r0, r1 = riderCols(cx, dx, R)
    local tops, bots, hi, lo = {}, {}, nil, nil
    for x = r0, r1 do
      local t = colTop[x]
      if t then
        tops[#tops + 1], bots[#bots + 1] = t, colBot[x]
        if not hi or t < hi then hi = t end
        if not lo or t > lo then lo = t end
      end
    end
    local n = #tops
    return n, median(tops), median(bots), hi, lo
  end

  -- how many of the rider's columns at shift dx have body on row y
  local function cover(dx, y)
    local row = rows[y]
    if not row then return 0 end
    local r0, r1 = riderCols(cx, dx, R)
    local n = 0
    for x = r0, r1 do if row[x] then n = n + 1 end end
    return n
  end

  -- seated ON it at shift dx: the rider's lower edge sunk into its body --
  -- on the row nearest F.RIDE_SINK_IN down its body where most of the
  -- rider's columns have body (a coiled or winged one has gaps)
  local function onIt(dx)
    local n, top, bot = under(dx)
    if n == 0 then top, bot = y0, y1 end
    local bodyH = bot - top + 1
    local into = max(F.RIDE_SINK_MIN, floor(bodyH * (facing == "down" and F.RIDE_SINK_DOWN or F.RIDE_SINK_IN) + 0.5))
    into = min(into, max(1, bodyH - 1))
    local want = top + into
    local seatY, best, bestN = nil, want, -1
    for d = 0, bodyH do
      for _, y in ipairs(d == 0 and { want } or { want + d, want - d }) do
        if not seatY and y >= top + 1 and y <= bot then
          local c = cover(dx, y)
          if c >= max(1, n) * F.RIDE_ON then seatY = y end
          if c > bestN then best, bestN = y, c end
        end
      end
      if seatY then break end
    end
    seatY = seatY or best
    out.dx = dx
    out.seatH = max(1, feet - seatY)
    out.lift = max(0, out.seatH - sink)
    out.behind = false
    return out
  end

  if facing == "left" or facing == "right" then
    local sumX, nX = 0, 0
    for x = xmin, xmax do
      local f = facing == "left" and (x - xmin) / W or (xmax - x) / W
      if colTop[x] and f >= F.RIDE_BACK_FROM and f <= F.RIDE_BACK_TO then
        sumX, nX = sumX + x, nX + 1
      end
    end
    local dx = 0
    if nX > 0 then
      local lim = min(W * F.RIDE_SHIFT_MAX, F.RIDE_SHIFT_PX)
      dx = floor(max(-lim, min(lim, sumX / nX - cx)) + 0.5)
    end
    -- never off its body: back toward the middle until most of the rider has
    -- body under it
    local need = RW * F.RIDE_COVER
    while dx ~= 0 and (under(dx)) < need do
      dx = dx > 0 and dx - 1 or dx + 1
    end
    return onIt(dx)
  elseif facing == "up" then
    -- (a raised tail is nearer than you are: drawn over your lower part)
    local o = onIt(0)
    if not R.layered then return o end
    o.line = o.seatH - Mount.SINK + max(2, floor(riderH * F.TAIL_HIDE + 0.5))
    return o
  end
  -- coming toward you: its head is nearer than you are and is drawn over
  -- you from the head's top down (F.drawNearer); whatever stands higher (a
  -- tail, a flame) stays behind you. You sit with your lower F.HEAD_HIDE
  -- behind the head
  if not R.layered then return onIt(0) end
  local hide = max(2, floor(riderH * ((type(R.tailUp) == "table" and R.tailUp.hide) or R.downHide or F.HEAD_HIDE) + 0.5))
  local line = feet - F.headTop(rows, y0, y1, cx, R.tailUp)
  out.dx, out.behind, out.line = 0, false, line
  -- (1.4.0: however low its head: a small swimmer's is under its tile's line)
  out.seatH = line - hide
  out.lift = out.seatH - sink
  return out
end

-- Where the head starts, coming toward you (art rows): the top of the body
-- through the middle (ears off to the sides don't count) -- except where a
-- tail stands up above the head (F.TAIL_UP): there `up` = { rows of tail,
-- the sprite's height they were read on } moves the line down to the head, so
-- the rider sits in front of the tail and still behind the head. Pure.
function F.headTop(rows, y0, y1, cx, up)
  local tops = {}
  for x = floor(cx) - 3, floor(cx) + 2 do
    for y = y0, y1 do
      if rows[y] and rows[y][x] then tops[#tops + 1] = y break end
    end
  end
  table.sort(tops)
  local top = tops[floor((#tops + 1) / 2)] or y0
  if not up then return top end
  return max(top, y0 + floor(up[1] / up[2] * (y1 - y0 + 1) + 0.5))
end

-- the F.TAIL_UP entry for this art, or nil: by the follower mod's own art key,
-- so a regional form never borrows its base species' tail. A swimming sheet
-- has its own shapes, so its own list.
function F.tailUp(art)
  if not art then return nil end
  local tbl = art.style == "pmd" and F.TAIL_UP_PMD or F.TAIL_UP
  if art.water and art.presentation == "swimming" then tbl = F.TAIL_UP_SWIM
  elseif art.water and art.style == "pmd" then tbl = F.TAIL_UP_PMD_SWIM end
  local key = art.r and art.r.dex
  if not (type(key) == "string" and not tonumber(key)) then key = tonumber(key) or art.dex or false end
  if art.water and art.presentation == "levitates" and F.TAIL_UP_FLOAT[key] then return F.TAIL_UP_FLOAT[key] end
  return tbl[key]
end

-- (unmeasured art) the same poses from its height `h` alone
function F.rideSeatOf(h, facing)
  h = tonumber(h) or CELL
  local seat
  if facing == "left" or facing == "right" then
    local dx = facing == "left" and F.RIDE_SHIFT_DEFAULT or -F.RIDE_SHIFT_DEFAULT
    seat = { seatH = h * 0.5, dx = dx, topC = h, behind = false }
  elseif facing == "up" then
    seat = { seatH = h * F.RIDE_SEAT_UP, dx = 0, topC = h, behind = false }
  else
    seat = { seatH = h * F.RIDE_SEAT_DOWN, dx = 0, topC = h, behind = false }
  end
  seat.lift = max(0, floor(seat.seatH + 0.5) - Mount.SINK)
  return seat
end

-- several seats (one per walk frame) as one: the median of each, the rider
-- behind when most of them say so. Pure.
function F.mergeSeats(list)
  local seats = {}
  for _, s in ipairs(list or {}) do if type(s) == "table" then seats[#seats + 1] = s end end
  if #seats == 0 then return nil end
  if #seats == 1 then return seats[1] end
  local behind = 0
  for _, s in ipairs(seats) do if s.behind then behind = behind + 1 end end
  -- (behind only when every frame says so: one that doesn't would show the
  -- rider's edge on that frame)
  local isBehind = behind == #seats
  local pick = {}
  for _, s in ipairs(seats) do if (s.behind == true) == isBehind then pick[#pick + 1] = s end end
  local function med(k)
    local l = {}
    for _, s in ipairs(pick) do l[#l + 1] = tonumber(s[k]) or 0 end
    return median(l)
  end
  local lift = med("lift")
  if isBehind then
    -- behind it, the lowest of them: its edge hidden on every frame
    for _, s in ipairs(pick) do lift = min(lift, tonumber(s.lift) or lift) end
  end
  return { lift = lift, seatH = lift + Mount.SINK, dx = med("dx"), topC = med("topC"), behind = isBehind,
    line = pick[1].line and med("line") or nil }
end

-- the seat over several frames of its walk ({ rows, y0, y1 } each): on the
-- body every frame has (art that animates itself bobs and sways: the rider
-- stays on what's always there), else each frame's seat merged. Pure.
function F.seatOverFrames(frames, facing, feet, cx, R)
  if #frames == 0 then return nil end
  if #frames == 1 then return F.rideSeat(frames[1][1], frames[1][2], frames[1][3], facing, feet, cx, R) end
  local first = frames[1]
  local both, b0, b1, nAll, nFirst = {}, nil, nil, 0, 0
  for y = first[2], first[3] do
    local row = first[1][y]
    if row then
      for x in pairs(row) do
        nFirst = nFirst + 1
        local all = true
        for i = 2, #frames do
          local r = frames[i][1][y]
          if not (r and r[x]) then all = false break end
        end
        if all then
          both[y] = both[y] or {}
          both[y][x] = true
          b0 = b0 or y
          b1 = y
          nAll = nAll + 1
        end
      end
    end
  end
  if b0 and nAll >= nFirst * 0.5 then
    local seat = F.rideSeat(both, b0, b1, facing, feet, cx, R)
    if seat then return seat end
  end
  -- too little body in common (a big bob or sway): each frame's own seat,
  -- tried on every frame, the one that stays on the body best kept
  return F.bestSeat(frames, facing, feet, cx, R)
end

-- how well `seat` sits on every one of `frames`: the fewest of the rider's
-- columns with body at its lower edge (behind it: on that very row, all of
-- them needed; on it: within a row of it). Pure.
function F.seatScore(frames, seat, feet, cx, R)
  R = F.riderSpec(R)
  local y = feet - seat.lift - Mount.SINK
  local r0, r1 = riderCols(cx, seat.dx, R)
  local worst = nil
  for _, f in ipairs(frames) do
    local rows, n = f[1], 0
    for x = r0, r1 do
      local hit
      if seat.behind then
        hit = rows[y] and rows[y][x]
      else
        hit = (rows[y - 1] and rows[y - 1][x]) or (rows[y] and rows[y][x]) or (rows[y + 1] and rows[y + 1][x])
      end
      if hit then n = n + 1 end
    end
    if not worst or n < worst then worst = n end
  end
  return worst or 0
end

-- of each frame's own seat (and, coming toward you, each frame's seat on
-- it), the one that sits best on all of them: behind it only where its edge
-- is hidden on every frame. Pure.
function F.bestSeat(frames, facing, feet, cx, R)
  local cands = {}
  for _, f in ipairs(frames) do
    local s = F.rideSeat(f[1], f[2], f[3], facing, feet, cx, R)
    if s then cands[#cands + 1] = s end
  end
  local best, bestScore = nil, -1
  for _, s in ipairs(cands) do
    local sc = F.seatScore(frames, s, feet, cx, R)
    if s.behind and sc < F.riderSpec(R).x1 - F.riderSpec(R).x0 + 1 then sc = -1 end
    if sc > bestScore then best, bestScore = s, sc end
  end
  if best and bestScore < 0 then
    -- (no seat behind hides its edge on every frame: seated on it)
    best = nil
    for _, s in ipairs(cands) do
      if not s.behind then
        local sc = F.seatScore(frames, s, feet, cx, R)
        if sc > bestScore then best, bestScore = s, sc end
      end
    end
  end
  return best or F.mergeSeats(cands)
end

-- the seat for beat art (a walk on the shared beat: HG/SS, GBC, GBA, icons)
-- over its frames ({ rows, y0, y1 } per beat, beat 0 first), each walk frame
-- lined up with the first by the body's own shift on it (`shifts[b]`, + its
-- body lower: what the rider follows, F.measureShifts): the rider then
-- stays on the body on every step of its walk, not just the standing one.
-- Pure.
function F.seatOverBeats(frames, shifts, facing, feet, cx, R)
  local lined = {}
  for i, f in ipairs(frames) do
    local d = (i > 1 and shifts and tonumber(shifts[i - 1])) or 0
    if d == 0 then
      lined[i] = f
    else
      local rows = {}
      for y, row in pairs(f[1]) do rows[y - d] = row end
      lined[i] = { rows, f[2] - d, f[3] - d }
    end
  end
  local seat = F.seatOverFrames(lined, facing, feet, cx, R)
  if seat and seat.behind then
    seat = F.keepPeek(lined, seat, feet, cx, R) or F.seatOverFrames(lined, "up", feet, cx, R) or seat
  end
  return seat
end

-- (1.3.2) seated behind it over several lined-up frames: its head must show
-- over the body on every one of them (a body that stretches up on some frame
-- would hide the rider there), raised as far as its edge stays hidden on all
-- of them; else seated on it. Pure.
function F.keepPeek(lined, seat, feet, cx, R)
  if not (seat and seat.behind) then return seat end
  R = F.riderSpec(R)
  local riderH = R.h
  local r0, r1 = riderCols(cx, seat.dx, R)
  local need = seat.lift
  for _, f in ipairs(lined) do
    -- (its outline's middle top under the rider: a spike or a crest standing
    -- up doesn't count)
    local tops = {}
    for x = r0, r1 do
      for y = f[2], f[3] do
        local row = f[1][y]
        if row and row[x] then tops[#tops + 1] = y break end
      end
    end
    local hi = median(tops)
    if hi then need = max(need, feet - hi + F.RIDER_PEEK_MIN - riderH) end
  end
  if need == seat.lift then return seat end
  local raised = {}
  for k, v in pairs(seat) do raised[k] = v end
  raised.lift, raised.seatH = need, need + Mount.SINK
  if F.seatScore(lined, raised, feet, cx, R) >= r1 - r0 + 1 then return raised end
  return nil
end

-- (1.3.2) the body's move from frame `a` to frame `b` (silhouettes as
-- opaqueRows reads them): the (dx, dy) within F.SHIFT2D px laying the most
-- of a's pixels on b's (+dy: b's body lower). Ties, and a gain of under 4%
-- over no move, count as none. Pure.
F.SHIFT2D = 6
function F.bodyShift2D(ra, rb)
  local n0, best, bx, by = 0, -1, 0, 0
  for dy = -F.SHIFT2D, F.SHIFT2D do
    for dx = -F.SHIFT2D, F.SHIFT2D do
      local n = 0
      for y, row in pairs(ra) do
        local other = rb[y + dy]
        if other then for x in pairs(row) do if other[x + dx] then n = n + 1 end end end
      end
      if dx == 0 and dy == 0 then n0 = n end
      local near = abs(dx) + abs(dy)
      if n > best or (n == best and near < abs(bx) + abs(by)) then best, bx, by = n, dx, dy end
    end
  end
  if best <= n0 * 1.04 then return 0, 0 end
  return bx, by
end

-- The seat on art that animates itself (PMD), over every frame of its walk
-- ({ rows, y0, y1 } per frame, in order): each frame's body move from the
-- first measured (F.bodyShift2D), the frames lined up by it, the seat put on
-- the body they all share (F.seatOverFrames), and the move kept per frame
-- (`seat.cols[frame - 1] = { dx, dy }`) for the rider to follow, as it
-- follows beat art's shift: on a bounding walk (a Furret's) the rider rides
-- the bound instead of floating over its dips. Pure.
function F.seatOverColumns(frames, facing, feet, cx, R)
  if #frames == 0 then return nil end
  local cols, lined = { [0] = { dx = 0, dy = 0 } }, { frames[1] }
  for i = 2, #frames do
    local dx, dy = F.bodyShift2D(frames[1][1], frames[i][1])
    cols[i - 1] = { dx = dx, dy = dy }
    if dx == 0 and dy == 0 then
      lined[i] = frames[i]
    else
      local rows = {}
      for y, row in pairs(frames[i][1]) do
        local r = {}
        for x in pairs(row) do r[x - dx] = true end
        rows[y - dy] = r
      end
      lined[i] = { rows, frames[i][2] - dy, frames[i][3] - dy }
    end
  end
  local seat = F.seatOverFrames(lined, facing, feet, cx, R)
  if not seat then return nil end
  -- (behind it only where its edge is hidden and its head shows on every
  -- frame: else on it)
  if seat.behind and (F.seatScore(lined, seat, feet, cx, R) < F.riderSpec(R).x1 - F.riderSpec(R).x0 + 1
      or not F.keepPeek(lined, seat, feet, cx, R)) then
    seat = F.seatOverFrames(lined, "up", feet, cx, R) or seat
  elseif seat.behind then
    seat = F.keepPeek(lined, seat, feet, cx, R)
  end
  -- (all of your seat on its body, frames lined up)
  if not (facing == "down" and type(R) == "table" and R.layered) then
    seat = F.settle(lined, nil, seat, facing, feet, cx, R)
  end
  seat = F.centre(lined, seat, facing, cx, R)
  -- (1.4.0) a hand-placed seat coming toward you (F.BACKS_PMD's `down`: how
  -- far down its height, top to bottom), kept centred
  if facing == "down" and type(R) == "table" and type(R.back) == "table" and R.back.down then
    local _, y0, y1 = F.bodyRows(lined[1][1], lined[1][2], lined[1][3])
    if y0 and y1 then
      local out = {}
      for k, v in pairs(seat) do out[k] = v end
      out.seatH = feet - floor(y0 + R.back.down * (y1 - y0) + 0.5) - 1
      out.lift = max(0, out.seatH - Mount.SINK)
      -- (in front of what stands behind you, a tree; its front over your legs)
      out.line = out.seatH
      seat = out
    end
  end
  seat = F.touch(lined, nil, seat, feet, cx, R)
  -- (1.4.0) and on each frame as it's drawn: where its body's move between
  -- frames isn't one shift (a small one's bounce, a turn of the head), your
  -- feet still find it on that frame
  for i = 2, #frames do
    local c = cols[i - 1]
    local one = { seatH = seat.seatH - c.dy, dx = (seat.dx or 0) + c.dx }
    local t = F.touch({ frames[i] }, nil, one, feet, cx, R)
    if t ~= one then c.dy = seat.seatH - t.seatH end
  end
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  out.cols = cols
  return out
end

-- a measured seat grown by `k` about the tile's bottom centre (gen3-hd-sprites
-- draws the follower mods' art k times its sheet's size), in whole px. Pure.
function F.scaleSeat(seat, k)
  k = tonumber(k) or 1
  if not seat or math.abs(k - 1) < 0.01 then return seat end
  local cols = nil
  if seat.cols then
    cols = {}
    for c, m in pairs(seat.cols) do cols[c] = { dx = floor(m.dx * k + 0.5), dy = floor(m.dy * k + 0.5) } end
  end
  return { lift = floor((seat.lift or 0) * k + 0.5), seatH = floor((seat.seatH or 0) * k + 0.5),
    line = seat.line and floor(seat.line * k + 0.5) or nil,
    dx = floor((seat.dx or 0) * k + 0.5), topC = floor((seat.topC or 0) * k + 0.5), behind = seat.behind,
    k = r2(k), cols = cols }
end

-- the size the art is drawn at in the field against its sheet (1 without
-- gen3-hd-sprites), rounded to two decimals
function F.artScale(art)
  if not (art and type(art.hdScale) == "function") then return 1 end
  local ok, k = pcall(art.hdScale, art)
  k = ok and tonumber(k) or nil
  if not k or k <= 0 then return 1 end
  return r2(max(0.2, min(2, k)))
end

-- a few frames of its walk drawn off screen, its seat measured on each
-- (F.rideSeat) and merged: nil when nothing was drawn (its sheet not loaded
-- yet: asked again later)
-- (1.3.5) ON its back: your feet a little over the top of it, the rest of you
-- above. Sunk a third into the body from the middle of its outline, your back
-- hung in the air over a low or hollow one (a Reshiram, a bird's tail), or you
-- were buried in a small one. The back is the top of the body through its
-- middle: in each column, the top of the solid run that crosses the body's
-- centre of mass, so whatever stands over it with air between (a raised tail,
-- a curl, a flame) isn't it. You sit over the centre of mass, a little to the
-- rear, your lower edge SEAT_ON px into that back, both halves of you on it on
-- every frame of its walk (`frames` = { rows, y0, y1 }, `shifts[i-1]` px its
-- body sits lower on frame i). Side on, always; in the other views only where
-- you weren't resting. Pure.
F.SETTLE_RISE_UP = 4
F.SEAT_ON = 2              -- px of your lower edge over the top of the back (less one)
F.SEAT_REST = 0.8          -- of each half's columns, on the body
F.SEAT_REACH = 6           -- px you may slide along it
F.SEAT_REAR = 2            -- px behind the centre of mass you'd sit
F.SEAT_DIP = 3             -- ...and how much lower than the back's top, to touch
F.SEAT_TOUCH = 0.5         -- of each half's columns at your edge: touching
F.SEAT_HEAD = 4            -- px from the highest point: that's its head
F.SEAT_NECK = 5            -- ...and a back this much lower behind it is where to sit
F.SEAT_DROP_MAX = 0.5      -- ...but no further down than this share of its height
F.SEAT_GOOD = 0.35         -- a seat resting this much less than the best one is still good

-- (1.3.5) and where wings or a neck stand so that the shape alone can't tell
-- which part is the back: placed by eye on the side view (facing left; facing
-- right mirrors it). { across the sprite, down it } of where your feet go.
F.BACKS = {
  [487] = { 0.55, 0.68 }, [644] = { 0.55, 0.50 }, ["646-white"] = { 0.46, 0.53 },
  [1005] = { 0.45, 0.55 },   -- Roaring Moon: on its back, not on top of its wing
  ["646-black"] = { 0.45, 0.5 },   -- Black Kyurem: on its back, not on its raised wing
  [243] = { 0.68, 0.45 },   -- Raikou: on its back, behind its mane, not on top of it
  [244] = { 0.5, 0.25 },    -- Entei: on the middle of its back
  -- (1.6.0) on the back, not on what stands over it: necks and heads (Doduo,
  -- Dodrio, Serperior, Aurorus, Mudsdale, Cyclizar, Farigiraf, Ting-Lu,
  -- Miraidon, Raging Bolt), antlers (Stantler, Sawsbuck in every season,
  -- Xerneas), a mane (Crowned Zacian), a wing (Bushawk)
  [84] = { 0.62, 0.50 }, [85] = { 0.62, 0.55 }, [497] = { 0.55, 0.50 }, [699] = { 0.60, 0.62 },
  [750] = { 0.65, 0.48 }, [967] = { 0.65, 0.55 }, [981] = { 0.70, 0.66 }, [1003] = { 0.70, 0.56 },
  [1008] = { 0.45, 0.50 }, [1021] = { 0.68, 0.68 }, [234] = { 0.65, 0.58 }, [716] = { 0.62, 0.66 },
  [586] = { 0.70, 0.62 }, ["586-summer"] = { 0.70, 0.58 }, ["586-autumn"] = { 0.70, 0.58 },
  ["586-winter"] = { 0.70, 0.62 }, ["888-crowned"] = { 0.55, 0.42 }, [1028] = { 0.62, 0.36 },
  -- (1.6.0) side on you sit between the head, its spikes and mane, and the
  -- tail: never on top of a wing, or of what grows on the back
  [3] = { 0.30, 0.62 }, [389] = { 0.30, 0.42 },                        -- before the flower, the tree
  [59] = { 0.53, 0.42 }, [157] = { 0.72, 0.50 }, ["157-hisui"] = { 0.72, 0.50 }, [245] = { 0.60, 0.48 },
  [310] = { 0.62, 0.50 }, [668] = { 0.60, 0.45 }, [697] = { 0.68, 0.50 }, [772] = { 0.60, 0.55 },
  [791] = { 0.62, 0.42 }, [849] = { 0.60, 0.35 }, [896] = { 0.60, 0.48 }, [897] = { 0.62, 0.42 },
  [899] = { 0.65, 0.55 }, [911] = { 0.62, 0.50 }, [1009] = { 0.60, 0.42 },  -- behind the mane
  [230] = { 0.70, 0.42 }, [295] = { 0.60, 0.45 }, [472] = { 0.55, 0.35 }, [887] = { 0.55, 0.50 },
  [12] = { 0.45, 0.30 }, [49] = { 0.38, 0.32 }, [123] = { 0.55, 0.40 }, [144] = { 0.50, 0.42 },
  [145] = { 0.55, 0.42 }, [267] = { 0.45, 0.35 }, [269] = { 0.42, 0.30 }, [373] = { 0.55, 0.55 },
  ["628-hisui"] = { 0.50, 0.30 }, [635] = { 0.55, 0.35 }, [637] = { 0.45, 0.25 }, [738] = { 0.50, 0.25 },
  [792] = { 0.50, 0.25 }, ["800-dawn"] = { 0.45, 0.20 }, [873] = { 0.50, 0.25 },   -- before the wings
}
-- Silvally, whatever its memory
F.BACKS[773] = { 0.62, 0.50 }
for _, t in ipairs({ "fighting", "flying", "poison", "ground", "rock", "bug", "ghost", "steel", "fire", "water",
  "grass", "electric", "psychic", "ice", "dragon", "dark", "fairy" }) do
  F.BACKS["773-" .. t] = F.BACKS[773]
end
-- (1.6.0) where a swimming sheet, cut at the water, needs its own
F.BACKS[31], F.BACKS[34], F.BACKS[95] = { 0.72, 0.42 }, { 0.72, 0.40 }, { 0.74, 0.30 }
F.BACKS[365], F.BACKS[405] = { 0.64, 0.42 }, { 0.66, 0.50 }
F.BACKS[484], F.BACKS[503] = { 0.55, 0.30 }, { 0.66, 0.42 }
F.BACKS[463], F.BACKS[464] = { 0.70, 0.42 }, { 0.70, 0.30 }
F.BACKS[646], F.BACKS["647-resolute"], F.BACKS["080-galar"] = { 0.50, 0.45 }, { 0.58, 0.50 }, { 0.62, 0.42 }
F.BACKS_SWIM = { [226] = { 0.62, 0.42 }, [445] = { 0.55, 0.35 } }
F.BACKS[226] = { 0.60, 0.38 }   -- Mantine: behind the wing it lifts
-- (1.9.9) and on the HG/SS sprites, by eye: behind the head of whoever has one up front,
-- behind Yanma's raised wings, on a small turtle's back and not over its head, on the hump
-- of a Mamoswine
F.BACKS_HGSS = { [422] = { 0.74, 0.62 }, [423] = { 0.66, 0.50 }, [218] = { 0.68, 0.58 }, [89] = { 0.66, 0.40 },
  [208] = { 0.62, 0.40 }, [193] = { 0.62, 0.60 }, [473] = { 0.66, 0.30 },
  [776] = { 0.68, 0.45 }, [493] = { 0.62, 0.50 }, [152] = { 0.68, 0.58 },
  [7] = { 0.68, 0.46 }, [8] = { 0.68, 0.53 }, [387] = { 0.70, 0.50 }, [388] = { 0.68, 0.46 } }
-- the F.BACKS entry for this art, or nil (not PMD: other shapes)
-- (1.4.0) and on Wilds of Hoenn's PMD art, which draws them its own way
F.BACKS_PMD = { ["646-black"] = { 0.51, 0.64 }, [487] = { 0.55, 0.45 },
  -- Torterra: on the shell in front of its tree, by its head
  [389] = { 0.3, 0.5, down = 0.6 },
  -- (1.6.0) behind the mane, before the wings; behind the antlers
  ["888-crowned"] = { 0.46, 0.46 }, [586] = { 0.62, 0.62 }, ["586-summer"] = { 0.72, 0.64 },
  ["586-autumn"] = { 0.62, 0.62 }, ["586-winter"] = { 0.60, 0.62 }, ["889-crowned"] = { 0.62, 0.42 },
  -- behind the neck, before the shell or the tail
  ["706-hisui"] = { 0.38, 0.27 }, [699] = { 0.56, 0.56 }, [716] = { 0.50, 0.64 },
  -- (1.9.9) on Solgaleo's back behind the mane, not off the end of it
  [791] = { 0.60, 0.50 }, [34] = { 0.70, 0.50 },
  -- (a trunk or tusks on the ground are no front legs; flames, a ring and big heads are no back)
  [473] = { 0.66, 0.24 }, [878] = { 0.60, 0.20 }, [879] = { 0.56, 0.13 }, [493] = { 0.58, 0.50 },
  [78] = { 0.58, 0.42 }, [152] = { 0.68, 0.60 }, [506] = { 0.70, 0.58 }, [744] = { 0.70, 0.58 },
  [698] = { 0.88, 0.64 }, [483] = { 0.60, 0.40 },
  -- (1.9.91) on the back behind the head, not on it or on a wing
  [6] = { 0.62, 0.42 }, [149] = { 0.68, 0.42 }, [249] = { 0.56, 0.52 }, [250] = { 0.52, 0.40 }, [381] = { 0.56, 0.50 } }
-- (1.6.0) coming and going, px from the tile's middle to its own, where a
-- tail curled to one side pulls the measured one off (Dragapult)
F.MIDDLE_PMD = { [887] = { down = 0, up = 0 } }
function F.middleOf(art)
  if not art or art.style ~= "pmd" then return nil end
  local key = art.r and art.r.dex
  if not (type(key) == "string" and not tonumber(key)) then key = tonumber(key) or art.dex or false end
  return F.MIDDLE_PMD[key]
end
-- (1.4.0) coming toward you, how much of you sits behind what's in front
-- (F.HEAD_HIDE) where a mane stands up behind the head: Raikou's cloud
F.DOWN_HIDE = { [243] = 0.55 }
function F.downHideOf(art)
  if not art or art.style == "pmd" then return nil end
  local key = art.r and art.r.dex
  if not (type(key) == "string" and not tonumber(key)) then key = tonumber(key) or art.dex or false end
  return F.DOWN_HIDE[key]
end
function F.backOf(art)
  if not art then return nil end
  if art.style == "pmd" then
    local key = art.r and art.r.dex
    if not (type(key) == "string" and not tonumber(key)) then key = tonumber(key) or art.dex or false end
    return F.BACKS_PMD[key]
  end
  local key = art.r and art.r.dex
  if not (type(key) == "string" and not tonumber(key)) then key = tonumber(key) or art.dex or false end
  if F.hgss(art) and F.BACKS_HGSS[key] then return F.BACKS_HGSS[key] end
  return art.water and F.BACKS_SWIM[key] or F.BACKS[key]
end

-- the body's back: each column's top of the run crossing row `yc` (else of
-- its longest run)
function F.backLine(rows, y0, y1, yc)
  local cols = {}
  for y = y0, y1 do
    for x in pairs(rows[y] or {}) do cols[x] = cols[x] or {}; cols[x][#cols[x] + 1] = y end
  end
  local top = {}
  for x, ys in pairs(cols) do
    local best, bestLen, a = nil, -1, 1
    for i = 1, #ys do
      if i == #ys or ys[i + 1] ~= ys[i] + 1 then
        local len = (ys[a] <= yc and ys[i] >= yc) and 100000 or (ys[i] - ys[a] + 1)
        if len > bestLen then best, bestLen = ys[a], len end
        a = i + 1
      end
    end
    top[x] = best
  end
  return top
end

-- (1.4.0) the body without its thin parts: only runs at least `w` px wide
-- along each row, so a vine, a tail, a leg or an antenna isn't a back to sit
-- on. nil where nothing is that wide (a thin one is all thin parts). Pure.
F.SEAT_THICK = 4
function F.thick(rows, y0, y1, w)
  local out, a, b = {}, nil, nil
  for y = y0 or 1, y1 or 0 do
    local row = rows[y]
    if row then
      local xs = {}
      for x in pairs(row) do xs[#xs + 1] = x end
      table.sort(xs)
      local i = 1
      while i <= #xs do
        local j = i
        while j < #xs and xs[j + 1] == xs[j] + 1 do j = j + 1 end
        if xs[j] - xs[i] + 1 >= w then
          out[y] = out[y] or {}
          for k = i, j do out[y][xs[k]] = true end
          if not a then a = y end
          b = y
        end
        i = j + 1
      end
    end
  end
  if not a then return nil end
  return out, a, b
end

function F.settle(frames, shifts, seat, facing, feet, cx, R)
  if not (seat and seat.seatH and #frames > 0) then return seat end
  R = F.riderSpec(R)
  -- (facing right is facing left in a mirror: seated as one, so both match)
  if facing == "right" then
    local mirror = floor(cx) * 2 - 1
    local flipped = {}
    for i, fr in ipairs(frames) do
      local rows = {}
      for y, row in pairs(fr[1]) do
        rows[y] = {}
        for x in pairs(row) do rows[y][mirror - x] = true end
      end
      flipped[i] = { rows, fr[2], fr[3] }
    end
    local spec, start = {}, {}
    for k, v in pairs(R) do spec[k] = v end
    for k, v in pairs(seat) do start[k] = v end
    spec.x0, spec.x1 = -R.x1 - 1, -R.x0 - 1
    start.dx = -(seat.dx or 0)
    local out = F.settle(flipped, shifts, start, "left", feet, cx, spec)
    if out == start then return seat end
    out.dx = -out.dx
    return out
  end
  local bodies, low, xc, yc = {}, nil, nil, nil
  for i, fr in ipairs(frames) do
    local rows, y0, y1 = F.bodyRows(fr[1], fr[2], fr[3])
    -- (1.4.0: side on, its thick body only; a thin one as it is)
    if facing == "left" then
      local tr, ta, tb = F.thick(rows, y0, y1, F.SEAT_THICK)
      if tr then rows, y0, y1 = tr, ta, tb end
    end
    local down = (shifts and shifts[i - 1]) or 0
    if not yc then
      local sx, sy, n = 0, 0, 0
      for y = y0, y1 do
        for x in pairs(rows[y] or {}) do sx, sy, n = sx + x, sy + y, n + 1 end
      end
      if n == 0 then return seat end
      xc, yc = floor(sx / n + 0.5), floor(sy / n + 0.5)
    end
    local top = F.backLine(rows, y0, y1, yc + down)
    for x, y in pairs(top) do top[x] = y - down end
    bodies[i] = { top = top, rows = rows, down = down }
    local b = y1 - down
    if not low or b < low then low = b end
  end
  local dx0, h0 = seat.dx or 0, floor(seat.seatH + 0.5)
  local function cols(dx)
    local c0, c1 = riderCols(cx, dx, R)
    if c1 - c0 >= 6 then c0, c1 = c0 + 1, c1 - 1 end
    return c0, c1, (c0 + c1) / 2
  end
  -- already on it: the worse half's share of columns with body at your edge
  local function rested(dx, h)
    local c0, c1, mid = cols(dx)
    local worst = 1
    for _, body in ipairs(bodies) do
      local edge = feet - h - 1 + body.down
      local n, on = { 0, 0 }, { 0, 0 }
      for x = c0, c1 do
        local side = x <= mid and 1 or 2
        n[side] = n[side] + 1
        for y = edge - 1, edge + 1 do
          if body.rows[y] and body.rows[y][x] then on[side] = on[side] + 1 break end
        end
      end
      for side = 1, 2 do
        if n[side] > 0 then worst = min(worst, on[side] / n[side]) end
      end
    end
    return worst
  end
  local side = facing == "left" or facing == "right"
  if facing == "left" and R.shell and not R.back then
    -- (1.4.0) on the shell: past the neck, toward the tail, feet on its top
    local rows, y0, y1 = F.bodyRows(frames[1][1], frames[1][2], frames[1][3])
    local xmin, xmax = nil, nil
    for y = y0 or 1, y1 or 0 do
      for x in pairs(rows[y] or {}) do
        if not xmin or x < xmin then xmin = x end
        if not xmax or x > xmax then xmax = x end
      end
    end
    if xmin then
      local c0, c1 = riderCols(cx, 0, R)
      local dx = floor(xmin + (R.shellAt or F.SHELL_X) * (xmax - xmin) - (c0 + c1) / 2 + 0.5)
      local a, b = riderCols(cx, dx, R)
      if b - a >= 6 then a, b = a + 2, b - 2 end
      local tops = {}
      for x = a, b do
        for y = y0, y1 do
          if rows[y] and rows[y][x] then tops[#tops + 1] = y break end
        end
      end
      if #tops > 0 then
        table.sort(tops)
        local out = {}
        for k, v in pairs(seat) do out[k] = v end
        out.dx = dx
        out.seatH = feet - (tops[math.ceil(#tops / 2)] + F.SEAT_ON) - 1
        out.settled, out.lift = true, max(0, out.seatH - Mount.SINK)
        return out
      end
    end
  end
  if facing == "left" and R.back then
    local rows, y0, y1 = F.bodyRows(frames[1][1], frames[1][2], frames[1][3])
    local xmin, xmax = nil, nil
    for y = y0, y1 do
      for x in pairs(rows[y] or {}) do
        if not xmin or x < xmin then xmin = x end
        if not xmax or x > xmax then xmax = x end
      end
    end
    local c0, c1 = riderCols(cx, 0, R)
    local out = {}
    for k, v in pairs(seat) do out[k] = v end
    out.dx = floor(xmin + R.back[1] * (xmax - xmin) - (c0 + c1) / 2 + 0.5)
    out.seatH = feet - floor(y0 + R.back[2] * (y1 - y0) + 0.5) - 1
    out.settled, out.lift = true, max(0, out.seatH - Mount.SINK)
    return out
  end
  if not side and rested(dx0, h0) >= F.SEAT_REST then return seat end
  -- the row your lower edge goes on at shift dx, and the share of the worse
  -- half that has a back under it at all
  local function seatAt(dx)
    local c0, c1, mid = cols(dx)
    local edge, share = nil, 1
    for _, body in ipairs(bodies) do
      local all, n, on = {}, { 0, 0 }, { 0, 0 }
      for x = c0, c1 do
        local half = x <= mid and 1 or 2
        n[half] = n[half] + 1
        if body.top[x] then
          all[#all + 1] = body.top[x]
          on[half] = on[half] + 1
        end
      end
      for half = 1, 2 do
        if n[half] > 0 then share = min(share, on[half] / n[half]) end
      end
      if #all > 0 then
        -- the middle height of the back under you: the ends past a narrow one
        -- hang over, they don't drag you down its sides
        table.sort(all)
        local t = all[max(1, math.ceil(#all * F.SEAT_TOUCH))] + F.SEAT_ON
        if not edge or t > edge then edge = t end
      end
    end
    return edge and min(edge, low), share
  end
  -- over its centre of mass, a little to the rear of it
  local c0, c1 = riderCols(cx, 0, R)
  local want = xc - floor((c0 + c1) / 2 + 0.5)
  if facing == "left" then want = want + F.SEAT_REAR elseif facing == "right" then want = want - F.SEAT_REAR end
  if not side then want = dx0 end
  local cands, top = {}, -1
  for dx = want - F.SEAT_REACH, want + F.SEAT_REACH do
    local edge, share = seatAt(dx)
    if edge then
      -- (and really touching: a little lower where the back under it dips)
      -- (a flat one's back can be lower than its tile's bottom edge)
      local h = feet - edge - 1
      for low1 = 0, F.SEAT_DIP do
        local hh = h - low1
        -- (half of each side touching is resting: no deeper for more)
        local score = min(rested(dx, hh), F.SEAT_TOUCH) + min(share, F.SEAT_REST)
        -- near there, and on top rather than down its side
        local cost = abs(dx - want) + edge * 0.15 + low1
        cands[#cands + 1] = { dx, hh, score, cost }
        if score > top then top = score end
      end
    end
  end
  -- (1.4.0) the nearest good seat to its middle, not the best-resting one
  -- anywhere in reach: a back with gaps in it (coils, spines) still beats a
  -- solid head at the front
  local best, bestCost = nil, nil
  for _, c in ipairs(cands) do
    if c[3] >= top - F.SEAT_GOOD and (not bestCost or c[4] < bestCost) then best, bestCost = { c[1], c[2] }, c[4] end
  end
  if not best then return seat end
  -- (never on its head: side on (seen facing left), sat on the highest point
  -- at the front with a lower back behind the neck, you go back onto that)
  if facing == "left" then
    local top = bodies[1].top
    local xmin, xmax, peak = nil, nil, nil
    for x, y in pairs(top) do
      if not xmin or x < xmin then xmin = x end
      if not xmax or x > xmax then xmax = x end
      if not peak or y < peak then peak = y end
    end
    local W = xmax and (xmax - xmin + 1) or 0
    local lowest = peak
    for _, y in pairs(top) do if y > lowest then lowest = y end end
    for y in pairs(bodies[1].rows) do if y > lowest then lowest = y end end
    local function along(dx)
      local c0, c1 = cols(dx)
      return ((c0 + c1) / 2 - xmin) / max(1, W)
    end
    local edge = seatAt(best[1])
    if edge and edge - F.SEAT_ON <= peak + F.SEAT_HEAD and along(best[1]) <= 0.55 then
      local found, extra = nil, 0
      for dx = best[1] + 1, best[1] + floor(W / 2) do
        if along(dx) > F.RIDE_BACK_TO then break end
        local e, share = seatAt(dx)
        -- (1.4.0: a back, not a tail far down its body: no lower than the
        -- upper part of it)
        if e and share >= F.SEAT_REST and e >= edge + F.SEAT_NECK and e <= peak + F.SEAT_DROP_MAX * (lowest - peak)
            and rested(dx, feet - e - 1) >= F.SEAT_TOUCH then
          found, extra = { dx, feet - e - 1 }, extra + 1
          if extra >= 3 then break end      -- (clear of the neck)
        elseif found then break end
      end
      best = found or best
    end
  end
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  out.dx, out.seatH, out.settled = best[1], best[2], true
  out.lift = max(0, out.seatH - Mount.SINK)
  return out
end

-- (the layered view coming toward you sits you behind its head instead)
-- (1.4.0) Your feet ON it, whatever placed you: on every frame of its walk
-- (`frames`, frame i its body `shifts[i-1]` px lower, or lined up already),
-- at least half of your lower edge has its body right under it or behind
-- it. Where it doesn't (a small Pokemon, one drawn small by WoobleView, a
-- swimmer low in the water, a back that slopes away), you're lowered until
-- it does -- never raised, and never further than you must. Pure.
F.TOUCH_SHARE = 0.5
F.TOUCH_DROP = 48
function F.touch(frames, shifts, seat, feet, cx, R)
  if not (seat and seat.seatH and frames and #frames > 0) then return seat end
  R = F.riderSpec(R)
  local c0, c1 = riderCols(cx, seat.dx or 0, R)
  if c1 - c0 >= 6 then c0, c1 = c0 + 1, c1 - 1 end
  -- (of your columns over it at all: a neck narrower than you is still under
  -- you, and you aren't lowered past it to its widest part)
  local over = {}
  for i, fr in ipairs(frames) do
    local cols = {}
    for y = fr[2], fr[3] do
      local row = fr[1][y]
      if row then for x = c0, c1 do if row[x] then cols[x] = true end end end
    end
    over[i] = cols
  end
  local function share(h)
    local worst = 1
    for i, fr in ipairs(frames) do
      local rows = fr[1]
      local edge = feet - h - 1 + ((shifts and tonumber(shifts[i - 1])) or 0)
      local a, b = rows[edge], rows[edge + 1]
      local n, on = 0, 0
      for x = c0, c1 do
        if over[i][x] then
          n = n + 1
          if (a and a[x]) or (b and b[x]) then on = on + 1 end
        end
      end
      worst = min(worst, n > 0 and on / n or 0)
    end
    return worst
  end
  local h0 = floor(seat.seatH + 0.5)
  if share(h0) >= F.TOUCH_SHARE then return seat end
  -- (a body narrower than you: as much of you on it as it has room for)
  local most = 0
  for d = 1, F.TOUCH_DROP do most = max(most, share(h0 - d)) end
  if most <= 0 then return seat end
  local want = min(F.TOUCH_SHARE, most)
  for d = 1, F.TOUCH_DROP do
    if share(h0 - d) >= want then
      local out = {}
      for k, v in pairs(seat) do out[k] = v end
      out.seatH = h0 - d
      out.lift = out.seatH - Mount.SINK
      out.touched = d
      return out
    end
  end
  return seat
end

-- (1.4.0) Art that just carries you on top (GBC, party icons, the Untamed
-- mods: no head or tail drawn in front of you), coming toward you or going
-- away: your feet on its top, a pixel or two over it, not sunk into it --
-- where its top is under your middle on every frame. Pure.
function F.onTop(frames, shifts, seat, facing, feet, cx, R)
  if not (seat and seat.seatH and frames and #frames > 0 and (facing == "up" or facing == "down")) then return seat end
  if type(R) == "table" and R.layered then return seat end
  R = F.riderSpec(R)
  local c0, c1 = riderCols(cx, seat.dx or 0, R)
  if c1 - c0 >= 6 then c0, c1 = c0 + 1, c1 - 1 end
  local edge = nil
  for i, fr in ipairs(frames) do
    local rows, y0, y1 = F.bodyRows(fr[1], fr[2], fr[3])
    local down = (shifts and tonumber(shifts[i - 1])) or 0
    local tops = {}
    for x = c0, c1 do
      for y = y0 or 1, y1 or 0 do
        if rows[y] and rows[y][x] then tops[#tops + 1] = y - down break end
      end
    end
    if #tops > 0 then
      table.sort(tops)
      local t = tops[math.ceil(#tops / 2)] + F.SEAT_ON
      if not edge or t > edge then edge = t end
    end
  end
  if not edge then return seat end
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  out.seatH = feet - edge - 1
  out.lift = out.seatH - Mount.SINK
  return out
end

-- (1.4.0) A Pokemon with a shell on its back (Lapras, the turtles): you
-- ride on the shell, every way you go. Coming toward you or going away the
-- top of what's drawn is its head and neck, so the seat there is taken from
-- the side view, which sees the shell: the same height over the ground,
-- kept centred (F.measureRideSeat).
F.SHELLS = {
  [7] = true, [8] = true, [9] = true,          -- Squirtle, Wartortle, Blastoise
  [131] = true,                                -- Lapras
  [324] = true,                                -- Torkoal
  [387] = true, [388] = true, [389] = true,    -- Turtwig, Grotle, Torterra
  [564] = true, [565] = true,                  -- Tirtouga, Carracosta
  [776] = true,                                -- Turtonator
  [833] = true, [834] = true,                  -- Chewtle, Drednaw
}
F.SHELL_X = 0.7
F.SHELL_AT = { [131] = 0.8 }                   -- (1.9.91) Lapras: behind its neck, on the back of the shell
function F.shellOf(art)
  if not art then return false end
  local key = art.dex or (art.r and art.r.dex)
  return F.SHELLS[tonumber(key) or -1] == true
end

-- (1.4.0) Coming toward you or going away, you sit on its middle: over the
-- line its body is mirrored about, not its tile's middle (a sheet's art can
-- stand a few px off it: a Lapras, and anything WoobleView grows). That line
-- is the median of each row's middle, so a tail or a wing out to one side
-- doesn't pull you after it. Pure.
function F.centre(frames, seat, facing, cx, R)
  if not (seat and frames and frames[1] and (facing == "up" or facing == "down")) then return seat end
  R = F.riderSpec(R)
  -- (each frame's line, then their mean: a walk that sways sideways keeps
  -- you on its middle on average)
  local sum, n = 0, 0
  for _, fr in ipairs(frames) do
    local rows, y0, y1 = F.bodyRows(fr[1], fr[2], fr[3])
    local mids = {}
    for y = y0 or 1, y1 or 0 do
      local row = rows[y]
      if row then
        local a, b = nil, nil
        for x in pairs(row) do
          if not a or x < a then a = x end
          if not b or x > b then b = x end
        end
        if a then mids[#mids + 1] = (a + b + 1) / 2 end
      end
    end
    if #mids > 0 then
      table.sort(mids)
      sum, n = sum + mids[math.ceil(#mids / 2)], n + 1
    end
  end
  if n == 0 then return seat end
  local axis = sum / n
  if type(R.middle) == "table" and R.middle[facing] then axis = floor(cx) + R.middle[facing] end
  -- (your own middle, as you're drawn: your lower edge's)
  local mine = floor(cx) + (R.x0 + R.x1 + 1) / 2
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  out.dx = floor(axis - mine + 0.5)
  return out
end

local function settles(facing, R)
  return not (facing == "down" and type(R) == "table" and R.layered)
end

-- (1.4.0) where the body stands in `frames`: the mean over its frames of the
-- line it is mirrored about (each row's middle, their median) and its
-- highest row on its first frame. Pure.
function F.bodyAxis(frames)
  local sum, n, top = 0, 0, nil
  for i, fr in ipairs(frames) do
    local rows, y0, y1 = F.bodyRows(fr[1], fr[2], fr[3])
    local mids = {}
    for y = y0 or 1, y1 or 0 do
      local row = rows[y]
      if row then
        local a, b = nil, nil
        for x in pairs(row) do
          if not a or x < a then a = x end
          if not b or x > b then b = x end
        end
        if a then
          mids[#mids + 1] = (a + b + 1) / 2
          if i == 1 and (not top or y < top) then top = y end
        end
      end
    end
    if #mids > 0 then
      table.sort(mids)
      sum, n = sum + mids[math.ceil(#mids / 2)], n + 1
    end
  end
  if n == 0 then return nil end
  return sum / n, top
end

local function withAxis(seat, frames, first)
  if not seat then return seat end
  -- (art whose every frame moves you with its body: on the frame they're
  -- measured against, its first)
  local okA, axis, top = pcall(F.bodyAxis, first and { frames[1] } or frames)
  if okA and axis then seat.axis, seat.bodyTop = axis, top end
  return seat
end

-- (1.6.0) A Pokemon that stands upright (Dragapult, Golurk) has no back to
-- sit on top of from the side: the top of it is its head. Going away you hang
-- on its back, below the head; side on you're at that same height, against
-- the edge of its back. Where the seat measured side on is as low, it stands.
F.UP_SHARE = 0.45          -- (HG/SS sprites) how far up it you sit going away: F.measureRideSeat
F.UPRIGHT_RISE = 3         -- px higher side on than going away: on its head
F.UPRIGHT_WIDE = 1.05      -- of its height, how wide it may be to be upright
F.UPRIGHT_HOLD = 3         -- px of your middle inside the edge of its back
-- (round all over, or a cap, a flower: the top of it is its back)
F.ROUND = { [45] = true, [47] = true, [70] = true, [76] = true, [92] = true, [100] = true, [101] = true, [113] = true,
  [165] = true, [205] = true, [320] = true, [332] = true, [337] = true, [344] = true, [352] = true, [592] = true,
  [593] = true, [786] = true, [838] = true }
-- (1.9.9) The HG/SS sprites -- the game's own in HeartGold and SoulSilver, Wilds of
-- Hoenn's and Vivid Worlds OG's in every other game -- are the same drawings, so they are
-- sat on the same way everywhere: on the back, never on the head.
function F.hgss(art) return art ~= nil and art.style == "hgss" end
local function numbers(list)
  local out = {}
  for n in list:gmatch("%d+") do out[tonumber(n)] = true end
  return out
end
-- What carries you on its very top, because that is no head: a mushroom, balls, a shell, a
-- whale, a rock, a jellyfish's cap, a clam, a table's top. From 494 on by the same kinds of
-- body, told by the shapes in Wilds of Hoenn's list of species.
F.TOP_HGSS = numbers("47 73 76 91 92 100 101 102 109 110 205 221 222 320 321 337 338 344 362 372 376 436 437 462 "
  .. "525 526 544 583 584 592 593 598 615 770 793 805 838 874 947 948 949 969 970")
-- Fliers ("wings" in that list) and two balloons: on the back between or before the wings,
-- side on as well, not hanging behind them. Not those that stand like a person: Gligar,
-- Decidueye, Reshiram, Sirfetch'd.
F.FLIERS_HGSS = numbers("41 42 83 163 164 166 169 178 198 225 381 396 425 426 441 "
  .. "521 528 561 567 581 628 630 662 663 715 717 723 733 792 804 822 823 845 941 962 973 987 1016 1028")
-- Side on, a seat this high up it and this far forward is over its head: then it's the back
-- behind the head instead, F.BEHIND across it, on the line of the back there
F.HEAD_HIGH, F.HEAD_FORWARD = 0.6, 0.655   -- of its height; of its length, from the front
F.BEHIND = 0.68
F.BEHIND_SINK, F.BEHIND_MIN, F.BEHIND_MAX = 0.16, 0.44, 0.62   -- where your feet go, down it
-- (1.9.9) The same on PMD art for whoever stands like a person there: on the back behind
-- the head, side on and going away. By eye, all 998 species that art has.
F.STAND_PMD = numbers("67 107 115 122 124 127 195 199 217 235 237 257 281 282 308 386 428 454 461 475 478 503 "
  .. "531 534 539 549 555 560 576 614 619 620 645 648 654 655 693 701 720 724 727 740 763 787 795 802 815 861 892 "
  .. "898 903 905 913 936 937 998 1006")
-- (1.9.9) What goes on all fours: you sit in the saddle, over the middle of its legs, on the
-- line of its back there, its neck and head in front of you -- as anybody sits a horse.
-- ("quadruped" in Wilds of Hoenn's size lists, less the ones that stand up, and a few of the
-- other shapes that go on fours or like it.)
F.FOURS = numbers("1 2 3 19 20 29 30 32 33 37 38 53 58 59 77 78 79 111 128 133 134 135 136 152 153 154 156 162 179 "
  .. "196 197 203 220 221 228 229 231 232 234 243 244 245 261 262 263 264 300 301 304 305 309 310 322 323 324 359 "
  .. "372 387 388 399 400 403 404 405 410 411 431 432 434 435 443 449 450 470 471 473 483 485 492 493 498 503 506 "
  .. "507 508 509 510 522 523 551 564 585 586 626 633 634 638 639 640 646 647 653 667 668 672 673 676 696 698 699 700 712 "
  .. "713 716 721 725 726 734 744 745 749 750 757 758 772 773 782 791 819 820 827 828 831 832 833 834 835 836 878 "
  .. "879 888 889 896 897 899 901 906 909 911 915 916 926 927 942 943 967 971 972 978 980 981 984 986 990 1002 1003 "
  .. "1009 1010 1020 1021 1022 1023 1029 1030 1031")
F.SADDLE = 0.56            -- from its front legs to its hind ones, where your middle is
F.SADDLE_SINK = 2          -- px of you under the line of its back there
F.SADDLE_NECK, F.SADDLE_CLEAR = 4, 9   -- px over its back is its neck; your middle, px behind that
F.SADDLE_LAST = 0.9        -- ...and no further back than here
local function numberOf(art) return tonumber(art.r and art.r.dex) or tonumber(art.dex) or false end
local function backBehindHead(art, clock, seat, always)
  local G = love.graphics
  -- (its first frame, whichever one it's at)
  local still, keep = art.beat == nil and type(art.showFrame) == "function", nil
  if still then
    local okK, k = pcall(art.clockState, art)
    keep = okK and k or nil
    pcall(art.showFrame, art, 0)
  end
  local data = frameAt(G, art, "left", art.beat ~= nil and clockFor(art, 0, 2) or nil)
  if still and keep then V.try("flight.seat_clock", art.restoreClock, art, keep) end
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not still then V.try("flight.seat_tick", art.tick, art, clock or 0) end
  if not (okR and y0) then return nil end
  rows, y0, y1 = F.bodyRows(rows, y0, y1)
  local lo, hi, top = nil, nil, {}
  for y = y0, y1 do
    for x in pairs(rows[y] or {}) do
      lo, hi = min(lo or x, x), max(hi or x, x)
      top[x] = min(top[x] or y, y)
    end
  end
  if not lo then return nil end
  local w, h = hi - lo + 1, y1 - y0 + 1
  if not always then
    local high = (seat.seatH - (SHIFT_H - CELL - 1 - y1)) / h
    local across = (SHIFT_W / 2 + (seat.dx or 0) - lo) / w
    if high < F.HEAD_HIGH or across >= F.HEAD_FORWARD then return nil end
  end
  local tops, at = {}, floor(lo + F.BEHIND * w)
  for x = at - 3, at + 3 do if top[x] then tops[#tops + 1] = top[x] end end
  table.sort(tops)
  local line = ((tops[math.ceil(#tops / 2)] or y0) - y0) / h
  return { F.BEHIND, max(F.BEHIND_MIN, min(F.BEHIND_MAX, line + F.BEHIND_SINK)) }
end
-- { across it, down it } of its saddle, from its side view: as F.BACKS has them by hand
local function saddleOf(art, clock)
  local G = love.graphics
  local still, keep = art.beat == nil and type(art.showFrame) == "function", nil
  if still then
    local okK, k = pcall(art.clockState, art)
    keep = okK and k or nil
    pcall(art.showFrame, art, 0)
  end
  local data = frameAt(G, art, "left", art.beat ~= nil and clockFor(art, 0, 2) or nil)
  if still and keep then V.try("flight.seat_clock", art.restoreClock, art, keep) end
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not still then V.try("flight.seat_tick", art.tick, art, clock or 0) end
  if not (okR and y0) then return nil end
  rows, y0, y1 = F.bodyRows(rows, y0, y1)
  local lo, hi, top = nil, nil, {}
  for y = y0, y1 do
    for x in pairs(rows[y] or {}) do
      lo, hi = min(lo or x, x), max(hi or x, x)
      top[x] = min(top[x] or y, y)
    end
  end
  if not lo then return nil end
  local w, h = hi - lo + 1, y1 - y0 + 1
  -- (a neck or a tail curled over it, with air between: the back is what's under that)
  local heart = floor(y0 + 0.62 * h)
  for x in pairs(top) do
    if rows[heart] and rows[heart][x] then
      local y = heart
      while y > y0 and rows[y - 1] and rows[y - 1][x] do y = y - 1 end
      top[x] = y
    end
  end
  -- its legs: what's on the lowest rows
  local a, b = nil, nil
  for y = y1 - max(1, floor(h * 0.14)), y1 do
    for x in pairs(rows[y] or {}) do a, b = min(a or x, x), max(b or x, x) end
  end
  if not a or b - a < w * 0.3 then a, b = lo + floor(w * 0.15), hi - floor(w * 0.15) end
  local function lineAt(at)
    local tops = {}
    for x = at - 4, at + 5 do if top[x] then tops[#tops + 1] = top[x] end end
    if #tops == 0 then return nil end
    table.sort(tops)
    -- (the lower half of what's there: a mane, a wing or a tail over the back isn't the back)
    return tops[math.ceil(#tops * 0.7)]
  end
  local at = floor(a + F.SADDLE * (b - a) + 0.5)
  local line = lineAt(at)
  if not line then return nil end
  -- (what rises before it is its neck and head: you're behind those, as far back as its hind
  -- legs let you -- a small one's are as long as all of you)
  local neck = nil
  for x = lo, floor(lo + 0.6 * w) do if top[x] and top[x] <= line - F.SADDLE_NECK then neck = x end end
  local back = floor(a + F.SADDLE_LAST * (b - a) + 0.5)
  if neck and at < neck + F.SADDLE_CLEAR and back > at then
    at = min(back, neck + F.SADDLE_CLEAR)
    line = lineAt(at) or line
  end
  return { (at - lo) / w, (line + F.SADDLE_SINK - y0) / h }
end
-- (1.9.91) Side on you sit on its back, clear of its neck and head: not where your hat and
-- your chest cover them. What of it stands in front of you over the line of its back is
-- counted; while that is more than a little you go further back, as far as there is a back
-- to sit on. { across it, down it }, as F.BACKS has them, or nil where you are clear already.
F.CLEAR_HALF = 0.42        -- half of your width, of your height
F.CLEAR_PART = 0.08        -- of what is in front of you: so much may be covered
F.CLEAR_LAST, F.CLEAR_DOWN = 0.84, 0.74   -- no further back, no further down it
F.CLEAR_FAR = 0.25         -- of its length, and two px, at most
F.CLEAR_CORE, F.CLEAR_OVER = 0.45, 0.74   -- its trunk: where it is this much of its thickest; over that you are, no further along
F.CLEAR_HOLD = 0.75        -- of your lower edge over its back, at least
local function sideRows(art, clock)
  local G = love.graphics
  local still, keep = art.beat == nil and type(art.showFrame) == "function", nil
  if still then
    local okK, k = pcall(art.clockState, art)
    keep = okK and k or nil
    pcall(art.showFrame, art, 0)
  end
  local data = frameAt(G, art, "left", art.beat ~= nil and clockFor(art, 0, 2) or nil)
  if still and keep then V.try("flight.seat_clock", art.restoreClock, art, keep) end
  if not data then return nil end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not still then V.try("flight.seat_tick", art.tick, art, clock or 0) end
  if not (okR and y0) then return nil end
  return F.bodyRows(rows, y0, y1)
end
function F.clearOfNeck(rows, y0, y1, at0, row0, tall, shell)
  local lo, hi, top = nil, nil, {}
  for y = y0, y1 do
    for x in pairs(rows[y] or {}) do
      lo, hi = min(lo or x, x), max(hi or x, x)
      top[x] = min(top[x] or y, y)
    end
  end
  if not lo then return nil end
  local w, h = hi - lo + 1, y1 - y0 + 1
  -- (a neck or a tail curled over it, with air between: the back is what's under that)
  local heart = floor(y0 + 0.62 * h)
  for x in pairs(top) do
    if rows[heart] and rows[heart][x] then
      local y = heart
      while y > y0 and rows[y - 1] and rows[y - 1][x] do y = y - 1 end
      top[x] = y
    end
  end
  local half = max(5, floor(tall * F.CLEAR_HALF + 0.5))
  local reach = max(6, tall - 4)
  local function covers(at, row)
    local front, behind = 0, 0
    for y = row - reach, row - 2 do
      local line = rows[y]
      if line then
        for x = at - half, at - 1 do if line[x] then front = front + 1 end end
        for x = at, at + half - 1 do if line[x] then behind = behind + 1 end end
      end
    end
    return (front + behind * 0.4) / (half * (reach - 1))
  end
  local function back(at)
    local tops, on = {}, 0
    for x = at - 4, at + 3 do if top[x] then tops[#tops + 1], on = top[x], on + 1 end end
    if on < 8 * F.CLEAR_HOLD then return nil end
    table.sort(tops)
    return tops[math.ceil(#tops * 0.6)]
  end
  local was = covers(at0, row0)
  -- (a shell is there to be sat on: on the middle of it, and clear of all else)
  local part = shell and F.CLEAR_PART / 2 or F.CLEAR_PART
  if was <= part then return nil end
  -- its trunk, without a tail or a beak
  local thick, most, a, b = {}, 0, nil, nil
  for y = y0, y1 do for x in pairs(rows[y] or {}) do thick[x] = (thick[x] or 0) + 1 most = max(most, thick[x]) end end
  for x, n in pairs(thick) do if n >= most * F.CLEAR_CORE then a, b = min(a or x, x), max(b or x, x) end end
  local last = a and not shell and floor(a + F.CLEAR_OVER * (b - a) + 0.5) or hi
  local best, least, row = nil, was * 0.8, nil
  for at = at0 + 1, min(floor(lo + F.CLEAR_LAST * w), at0 + floor(F.CLEAR_FAR * w) + 2, last) do
    local line = back(at)
    if line and line - y0 <= F.CLEAR_DOWN * h then
      local now = covers(at, line + F.SADDLE_SINK)
      if now < least then best, least, row = at, now, line end
      if now <= part then break end
    end
  end
  if not best then return nil end
  return { (best - 0.5 - lo) / max(1, hi - lo), (row + F.SADDLE_SINK - y0) / max(1, y1 - y0) }
end
local function clearSeat(art, clock, seat, R, facing)
  local rows, y0, y1 = sideRows(art, clock)
  if not rows then return nil end
  local Rr = F.riderSpec(R)
  local off = (seat.dx or 0) + (Rr.x0 + Rr.x1 + 1) / 2
  return F.clearOfNeck(rows, y0, y1, floor(SHIFT_W / 2 + (facing == "right" and -off or off) + 0.5),
    SHIFT_H - CELL - 1 - floor(seat.seatH + 0.5), Rr.h, F.shellOf(art))
end

-- its seat is on the back behind the head, not where its outline is highest
function F.behindHead(art)
  if F.hgss(art) then return true end
  if not art or art.style ~= "pmd" then return false end
  local n = numberOf(art)
  -- (1.9.91: everybody but those with no head to sit on, and the fliers)
  return F.STAND_PMD[n] == true or not (F.ROUND[n] or F.TOP_HGSS[n] or F.FLIERS_HGSS[n])
end
function F.onUprightBack(seat, art, facing, clock, R)
  if not (seat and seat.seatH and (facing == "left" or facing == "right") and F.layered(art)) then return seat end
  if F.backOf(art) or F.shellOf(art) then return seat end
  local key = art.r and art.r.dex
  if F.hgss(art) then
    local n = numberOf(art)
    if F.TOP_HGSS[n] or F.FLIERS_HGSS[n] then return seat end
  elseif F.ROUND[tonumber(key) or art.dex or false] then
    return seat
  end
  local G = love.graphics
  -- (its first frame, the one its seat is measured on)
  local still, keep = art.beat == nil and type(art.showFrame) == "function", nil
  if still then
    local okK, k = pcall(art.clockState, art)
    keep = okK and k or nil
    pcall(art.showFrame, art, 0)
  end
  local data = frameAt(G, art, facing, art.beat ~= nil and clockFor(art, 0, 2) or nil)
  if still and keep then V.try("flight.seat_clock", art.restoreClock, art, keep) end
  if not data then return seat end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not still then V.try("flight.seat_tick", art.tick, art, clock or 0) end
  if not (okR and y0) then return seat end
  rows, y0, y1 = F.bodyRows(rows, y0, y1)
  local lo, hi
  for y = y0 or 1, y1 or 0 do
    for x in pairs(rows[y] or {}) do lo, hi = min(lo or x, x), max(hi or x, x) end
  end
  if not lo or (hi - lo + 1) > F.UPRIGHT_WIDE * (y1 - y0 + 1) then return seat end
  local away = F.measureSeatFacing(art, "up", clock, R)
  -- (1.9.9: as high as you sit going away on HG/SS sprites, F.UP_SHARE)
  if away and away.seatH and F.hgss(art) then
    away.seatH = min(away.seatH, floor((away.topC or away.seatH) * F.UP_SHARE + 0.5))
  end
  if not (away and away.seatH) or seat.seatH - away.seatH < F.UPRIGHT_RISE then return seat end
  -- its back's edge, over the height you sit at
  local feet = SHIFT_H - CELL
  local at, n, sum = feet - away.seatH, 0, 0
  for y = at - 6, at do
    local a, b
    for x in pairs(rows[y] or {}) do a, b = min(a or x, x), max(b or x, x) end
    if a then n = n + 1; sum = sum + (facing == "left" and b + 1 or a) end
  end
  if n == 0 then return seat end
  local Rr = F.riderSpec(R)
  local c = floor(SHIFT_W / 2)
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  out.seatH = away.seatH
  out.lift = max(0, away.seatH - Mount.SINK)
  if facing == "left" then
    out.dx = floor(sum / n - F.UPRIGHT_HOLD - c - (Rr.x0 + Rr.x1 + 1) / 2 + 0.5)
  else
    out.dx = -floor(-(sum / n + F.UPRIGHT_HOLD - c - (Rr.x0 + Rr.x1 + 1) / 2) + 0.5)
  end
  out.upright = true
  return out
end

-- (1.4.0) Facing right is facing left in a mirror, whatever the art: some
-- draw their right-facing frames apart (PMD, Crobat's wings in another beat),
-- not as the left ones mirrored. So you're seated facing left, and facing
-- right you sit as far the other way from the line its body is mirrored
-- about, as high over its top -- the same spot on the Pokemon.
-- (1.9.9) HG/SS sprites, in every game: going away from you, you are between the camera and
-- the Pokemon, on its back. The top of what's drawn is its head, further off: on that you
-- would stand. So you sit F.UP_SHARE of the way up it, over the back of its head, and
-- never higher than its back is side on (Lapras' shell, a Rapidash behind its mane).
-- (1.9.9) One spot on its body, whichever way it goes. Where you sit side on is the seat:
-- so high over the ground, so far behind or before its middle. Going away from you that is
-- as high up, its neck and head beyond you; coming toward you as well, its head before you.
-- Measured on the outline those two came out at the top of it, which is its head: you rode a
-- horse's neck there. (What lies further off is higher up the picture: F.DEPTH of it.)
F.DEPTH, F.DEPTH_MAX = 0.5, 5
F.DOWN_SHOW = 0.45         -- coming toward you: of your head to be seen past its neck and head, at least
F.DOWN_HEAD = 0.56         -- (your head and hat, of your height)
-- the lowest you can sit behind its front and still be seen: a horse's head hides your legs,
-- a giraffe's neck is narrow enough to look past
local function seenFrom(art, seat, clock, R, from, to)
  local G = love.graphics
  local still, keep = art.beat == nil and type(art.showFrame) == "function", nil
  if still then
    local okK, k = pcall(art.clockState, art)
    keep = okK and k or nil
    pcall(art.showFrame, art, 0)
  end
  local data = frameAt(G, art, "down", art.beat ~= nil and clockFor(art, 0, 2) or nil)
  if still and keep then V.try("flight.seat_clock", art.restoreClock, art, keep) end
  if not data then return to end
  local okR, rows, y0, y1 = pcall(opaqueRows, data)
  if type(data.release) == "function" then pcall(data.release, data) end
  if not still then V.try("flight.seat_tick", art.tick, art, clock or 0) end
  if not (okR and y0 and y1) then return to end
  local Rr = F.riderSpec(R)
  local c = floor(SHIFT_W / 2 + (seat.dx or 0))
  local feet, tall = SHIFT_H - CELL, max(6, floor(Rr.h * F.DOWN_HEAD + 0.5))
  for h = floor(from + 0.5), floor(to) do
    local all, free = 0, 0
    for up = h - Mount.SINK + Rr.h - tall, h - Mount.SINK + Rr.h - 1 do
      local row = rows[feet - 1 - up]
      for x = c + Rr.x0 - 3, c + Rr.x1 + 3 do   -- (your head is wider than your hips)
        all = all + 1
        -- (what stands behind you hides nothing)
        if not (row and row[x]) or (seat.line and up > seat.line) then free = free + 1 end
      end
    end
    if free >= all * F.DOWN_SHOW then return h end
  end
  return to
end
local function oneSpot(art, facing, seat, clock, R)
  if not (seat and seat.seatH) then return seat end
  -- (with your own outline side on, as there: the two are the same seat then)
  local okS, side = pcall(F.riderShape, "left")
  local okL, left = pcall(F.measureSideSeat, art, "left", clock, okS and side or R)
  if not (okL and left and left.seatH) then return seat end
  -- (less on a low one: it isn't that long, and you'd be in the ground or the water)
  local most = min(F.DEPTH_MAX, left.seatH * 0.2)
  local fwd = max(-most, min(most, -(left.dx or 0) * F.DEPTH))
  local h = left.seatH + (facing == "up" and fwd or -fwd)
  if facing == "down" then
    if type(F.backOf(art)) == "table" and F.backOf(art).down then return seat end
    if seat.seatH <= h then return seat end
    h = seenFrom(art, seat, clock, R, h, seat.seatH)
  end
  h = floor(h + 0.5)
  if h == seat.seatH and facing == "down" then return seat end
  local out = {}
  for k, v in pairs(seat) do out[k] = v end
  -- (going away, what of its tail is over you comes along with you; coming, its head stays)
  if out.line and facing == "up" then
    out.line = out.line - (out.seatH - h)
    -- (in the saddle it's the neck that stands over your seat there, and that's beyond you:
    -- only a tail held high is between you and the camera)
    if F.FOURS[numberOf(art)] and not F.tailUp(art) then out.line = nil end
  end
  out.seatH, out.lift = h, max(0, h - Mount.SINK)
  return out
end

function F.measureRideSeat(art, facing, clock, R)
  if (facing == "up" or facing == "down") and F.shellOf(art) then
    local seat = F.measureSideSeat(art, facing, clock, R)
    if not seat then return nil end
    local okL, left = pcall(F.measureSideSeat, art, "left", clock, R)
    if not (okL and left and left.seatH) then return seat end
    local out = {}
    for k, v in pairs(seat) do out[k] = v end
    -- (1.9.9: on its shell, as high as side on, whichever way it goes)
    if F.layered(art) and facing == "up" then
      local okO, one = pcall(oneSpot, art, facing, seat, clock, R)
      if okO and one then one.shell = true return one end
    end
    out.seatH = max(seat.seatH or left.seatH, left.seatH)
    out.lift = out.seatH - Mount.SINK
    out.shell = true
    return out
  end
  local seat = F.measureSideSeat(art, facing, clock, R)
  if (facing == "up" or facing == "down") and F.layered(art) then
    local okO, one = pcall(oneSpot, art, facing, seat, clock, R)
    if okO then return one end
    V.warnOnce("flight.one_spot", one)
  end
  return seat
end

-- (1.9.9) Your own outline isn't quite the same in a mirror, and now and then that
-- was the one pixel between its back and its head, so you sat higher one way than the other.
-- Where the two are apart, the lower is the seat both ways.
local function mirrorOf(R)
  local Rr = F.riderSpec(R)
  local out = {}
  for k, v in pairs(Rr) do out[k] = v end
  out.x0, out.x1 = -Rr.x1 - 1, -Rr.x0 - 1
  out.key = tostring(Rr.key) .. ":mirror"
  return out, Rr
end
F.EVEN = 2   -- px they may be apart
function F.measureSideSeat(art, facing, clock, R)
  if facing ~= "left" or not art or not F.layered(art) then return F.measureOneSide(art, facing, clock, R) end
  local seat = F.measureOneSide(art, facing, clock, R)
  local Rl, Rr = mirrorOf(R)
  local other = seat and F.measureOneSide(art, facing, clock, Rl)
  if not (other and other.seatH and seat.seatH) or seat.seatH - other.seatH <= F.EVEN then return seat end
  local shift = -(Rr.x0 + Rr.x1 + 1)
  other.dx = (other.dx or 0) + shift
  if other.cols then
    for c, m in pairs(other.cols) do other.cols[c] = { dx = (m.dx or 0) + shift, dy = m.dy } end
  end
  return other
end

-- on all fours, and no seat put by hand for it
function F.onFours(art)
  return F.layered(art) and F.FOURS[numberOf(art)] == true and not F.backOf(art) and not F.shellOf(art)
end

local oneSide
function F.measureOneSide(art, facing, clock, R)
  local seat = oneSide(art, facing, clock, R)
  if not (seat and seat.seatH) or art.style == "icon" or F.backOf(art) then return seat end
  -- (a flier on the HG/SS sprites sits before or between its wings already, and Tropius' leaves are no back)
  if F.hgss(art) and (F.FLIERS_HGSS[numberOf(art)] or numberOf(art) == 18 or numberOf(art) == 357) then return seat end
  -- (layered art facing right is its left side in a mirror already)
  if facing ~= "left" and (facing ~= "right" or F.layered(art)) then return seat end
  local okC, back = pcall(clearSeat, art, clock, seat, R, facing)
  if not okC then V.warnOnce("flight.clear", back) return seat end
  if not back then return seat end
  local spec = {}
  for k, v in pairs(F.riderSpec(R)) do spec[k] = v end
  spec.behind = back
  return F.measureSeatFacing(art, facing, clock, spec) or seat
end
function oneSide(art, facing, clock, R)
  if facing == "left" and F.onFours(art) then
    local okS, back = pcall(saddleOf, art, clock)
    if not okS then V.warnOnce("flight.saddle", back) end
    if okS and back then
      local spec = {}
      for k, v in pairs(F.riderSpec(R)) do spec[k] = v end
      spec.behind = back
      local seat = F.measureSeatFacing(art, facing, clock, spec)
      if seat then return seat end
    end
  end
  -- (GBC art and icons are seated as their mirror by F.settle)
  if facing ~= "right" or not F.layered(art) then
    local seat = F.measureSeatFacing(art, facing, clock, R)
    local okU, u = pcall(F.onUprightBack, seat, art, facing, clock, R)
    if not okU then V.warnOnce("flight.upright", u) return seat end
    -- (1.9.9) over its head? then on the back behind it
    if facing == "left" and u and u.seatH and not u.upright and F.behindHead(art) and F.layered(art)
        and not F.backOf(art) and not F.shellOf(art) and not F.TOP_HGSS[numberOf(art)] then
      local okB, back = pcall(backBehindHead, art, clock, u, F.FLIERS_HGSS[numberOf(art)])
      if not okB then V.warnOnce("flight.behind_head", back) return u end
      if back then
        local spec = {}
        for k, v in pairs(F.riderSpec(R)) do spec[k] = v end
        spec.behind = back
        return F.measureSeatFacing(art, facing, clock, spec) or u
      end
    end
    return u
  end
  -- (1.6.0) facing right, HG/SS and PMD art is its left side in a mirror (PMD
  -- made so by lib/mount art:draw): seated on its left side, then turned
  -- about the middle of the tile, exactly
  local Rl = mirrorOf(R)
  local left = F.measureSideSeat(art, "left", clock, Rl)
  if not left then return nil end
  local out = {}
  for k, v in pairs(left) do out[k] = v end
  out.dx = -(left.dx or 0)
  if left.cols then
    out.cols = {}
    for c, m in pairs(left.cols) do out.cols[c] = { dx = -m.dx, dy = m.dy } end
  end
  out.mirrored = true
  return out
end

function F.measureSeatFacing(art, facing, clock, R)
  local G = love and love.graphics
  if not (art and G and G.newCanvas and G.setCanvas and G.push and G.pop and G.origin and G.clear) then
    return nil
  end
  if not shiftCanvas then
    local okC, c = pcall(G.newCanvas, SHIFT_W, SHIFT_H, { dpiscale = 1 })
    if not okC or not c then return nil end
    shiftCanvas = c
  end
  if not F.layered(art) and (F.shellOf(art) and art.style ~= "pmd" or type(R) == "table" and R.behind) then
    local spec = {}
    for k, v in pairs(F.riderSpec(R)) do spec[k] = v end
    spec.shell = F.shellOf(art) or nil
    spec.shellAt = spec.shell and F.SHELL_AT[tonumber(art.dex or art.r and art.r.dex) or -1]
    spec.back = spec.behind
    R = spec
  end
  if F.layered(art) then
    local spec = {}
    for k, v in pairs(F.riderSpec(R)) do spec[k] = v end
    spec.layered = true
    spec.tailUp = F.tailUp(art)
    spec.back = F.backOf(art) or spec.behind
    spec.middle = F.middleOf(art)
    spec.downHide = F.downHideOf(art)
    spec.shell = art.style ~= "pmd" and F.shellOf(art) or nil
    spec.shellAt = spec.shell and F.SHELL_AT[tonumber(art.dex or art.r and art.r.dex) or -1]
    R = spec
  end
  local frames, datas, shifts = {}, {}, {}
  local beats = max(2, floor(tonumber(art.beats) or 2))
  local beatArt = art.beat ~= nil
  -- (1.3.2) art that animates itself and can show any frame of its walk
  -- (PMD): every frame, the rider to follow each one
  if not beatArt and type(art.frameInfo) == "function" and type(art.showFrame) == "function" then
    local okI, n = pcall(art.frameInfo, art)
    n = okI and tonumber(n) or nil
    if n and n >= 1 then
      local okK, keep = pcall(art.clockState, art)
      for c = 0, min(n, 24) - 1 do
        if pcall(art.showFrame, art, c) then
          local data = frameAt(G, art, facing, nil)
          if data then
            local okR, rows, y0, y1 = pcall(opaqueRows, data)
            if type(data.release) == "function" then pcall(data.release, data) end
            if okR and y0 then frames[#frames + 1] = { rows, y0, y1 } end
          end
        end
      end
      if okK then V.try("flight.seat_clock", art.restoreClock, art, keep) end
      if #frames == 0 then return nil end
      local okS, seat = pcall(F.seatOverColumns, frames, facing, SHIFT_H - CELL, SHIFT_W / 2, R)
      if not okS then V.warnOnce("flight.seat_frames", seat) return nil end
      return withAxis(seat, frames, true)
    end
  end
  local samples = beatArt and beats or F.RIDE_SAMPLES
  for i = 0, samples - 1 do
    -- beat art: each beat of its walk (the stand first); art that animates
    -- itself (PMD): its walk a few ticks on
    local c = beatArt and clockFor(art, i, beats) or (not beatArt and i * 7) or nil
    if c ~= nil then
      local data = frameAt(G, art, facing, c)
      if data then
        local okR, rows, y0, y1 = pcall(opaqueRows, data)
        if okR and y0 then
          if beatArt and #datas > 0 then
            local okD, d = pcall(F.frameShift, datas[1], data)
            shifts[#frames] = okD and d or 0
          end
          frames[#frames + 1] = { rows, y0, y1 }
          datas[#datas + 1] = data
        elseif type(data.release) == "function" then
          pcall(data.release, data)
        end
      end
    elseif beatArt and i == 0 then
      break
    end
  end
  for _, data in ipairs(datas) do
    if type(data.release) == "function" then pcall(data.release, data) end
  end
  V.try("flight.seat_tick", art.tick, art, clock or 0)
  local okS, seat
  if beatArt then
    okS, seat = pcall(F.seatOverBeats, frames, shifts, facing, SHIFT_H - CELL, SHIFT_W / 2, R)
  else
    okS, seat = pcall(F.seatOverFrames, frames, facing, SHIFT_H - CELL, SHIFT_W / 2, R)
  end
  if not okS then V.warnOnce("flight.seat_frames", seat) return nil end
  if settles(facing, R) then
    local okT, t = pcall(F.settle, frames, beatArt and shifts or nil, seat, facing, SHIFT_H - CELL, SHIFT_W / 2, R)
    -- (1.4.0) going away on HG/SS art, never lifted up onto a crest or a
    -- wing beyond the back it measured (Ho-Oh)
    if okT and facing == "up" and type(R) == "table" and R.layered and seat and seat.seatH
        and t and t.seatH and t.seatH > seat.seatH + F.SETTLE_RISE_UP then
      okT, t = true, seat
    end
    if okT then seat = t else V.warnOnce("flight.settle", t) end
  end
  -- (a party icon looks the same whichever way you go: on its top middle)
  local as = art.style == "icon" and "down" or facing
  local okC, c = pcall(F.centre, frames, seat, as, SHIFT_W / 2, R)
  if okC then seat = c else V.warnOnce("flight.centre", c) end
  local okO, o = pcall(F.onTop, frames, beatArt and shifts or nil, seat, as, SHIFT_H - CELL, SHIFT_W / 2, R)
  if okO then seat = o else V.warnOnce("flight.on_top", o) end

  -- (coming toward you with something standing above its head -- a tail,
  -- a mane: you're seated against its head, measured, and stay there)
  if not (facing == "down" and type(R) == "table" and R.layered and R.tailUp) then
    local okU, u = pcall(F.touch, frames, beatArt and shifts or nil, seat, SHIFT_H - CELL, SHIFT_W / 2, R)
    if okU then seat = u else V.warnOnce("flight.touch", u) end
  end
  return withAxis(seat, frames)
end

-- The surf ride, drawn where the player is drawn (as F.drawRide): the
-- mount on the water, cut at the water line, the player seated on its back.
function F.drawSurfRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  local art = SR.art
  if not (G and art) then return drawRider(0, 0) end
  local A0 = arm()
  local facing = "down"
  if A0 and A0.facing then
    local okF, f = pcall(A0.facing)
    if okF and f then facing = f end
  end
  local geo = geoFor(SR.geo, art, facing, SR.clock)
  F.remeasureGeo(geo, art, facing, SR.clock)
  local h = geo.h
  local beat = art.beat or 0
  local moves = false
  if geo.shifts then for _, d in pairs(geo.shifts) do if d ~= 0 then moves = true end end end
  local bob = (beat ~= 0 and not moves) and F.BOB or 0
  local shift = (beat ~= 0 and geo.shifts and geo.shifts[beat]) or 0
  local lx, ly = floor(px - camX), floor(py - camY)
  local A, ok, err
  G.push()
  if art.water then
    -- its mod's own water art: drawn on its tile as that mod's followers
    -- swim (the art carries its own waterline / hover)
    A = bob
    ok, err = pcall(drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, 1, facing)
  else
    -- land art: lowered so `sink` rows of it are under the water line, cut there
    local sink = geo.sink or F.surfSink(h)
    A = bob + F.SURF_WATERLINE - sink
    local water = ly + CELL - F.SURF_WATERLINE
    ok, err = pcall(withClip, water, drawMount, G, art, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, 1,
      facing)
  end
  G.pop()
  if not ok then
    V.warnOnce("flight.surf_draw", err)
    SR.art, SR.on, SR.failed = nil, false, true
    return drawRider(0, 0)
  end
  local shiftX, seatH = Mount.seatOf(h, geo.seatX, geo.seatY, 1)
  shiftX, seatH = F.onBody(geo, art, shiftX, seatH, 1, facing)
  -- (your feet no lower than the water line: a mount sunk deep still carries you)
  local lift = A + floor(seatH + 0.5) - Mount.SINK - shift
  -- (1.3.5) water art floats where it floats (a flat fish lies below the
  -- line): the seat on it stands; only art you were put on by height is held up
  -- (1.4.0: on any of its seats measured on its body; a small swimmer, or one
  -- WoobleView draws small, keeps you on its back, not over it)
  if not (art.water and geo.ride) then lift = max(F.SURF_WATERLINE - Mount.SINK, lift) end
  local Rs = F.riderShape(facing)
  local pad = Rs and Rs.pad or 0
  -- (1.3.5) drawn whole, your feet on the seat line: nothing of you is cut
  local ra, rb = drawRider(shiftX, pad - (lift + Mount.SINK))
  F.drawNearer(G, art, geo.ride, SR.mon, facing, px, py, camX, camY, lx + CELL / 2, ly + CELL - A, A, 1,
    not art.water and (ly + CELL - F.SURF_WATERLINE) or nil, shift)
  return ra, rb
end

-- The ground ride, drawn where the player is drawn (as F.drawSurfRide, on
-- dry land): the mount on its tile, walking its own walk while the player
-- moves, the player seated on its back -- the same seat, the same rider
-- draw (whatever sprite a mod gives the player) as in the air and on the
-- water.
function F.drawGroundRide(px, py, camX, camY, drawRider)
  local G = love and love.graphics
  local art = RD.art
  if not (G and art) then return drawRider(0, 0) end
  local A0 = arm()
  local facing = "down"
  if A0 and A0.facing then
    local okF, f = pcall(A0.facing)
    if okF and f then facing = f end
  end
  local geo = geoFor(RD.geo, art, facing, RD.clock)
  local h = geo.h
  local beat = art.beat or 0
  local moves = false
  if geo.shifts then for _, d in pairs(geo.shifts) do if d ~= 0 then moves = true end end end
  local bob = (beat ~= 0 and not moves) and F.BOB or 0
  local shift = (beat ~= 0 and geo.shifts and geo.shifts[beat]) or 0
  local lx, ly = floor(px - camX), floor(py - camY)
  -- (1.3.2) every art style: the seat on its own body, by heading
  -- (F.rideSeat), asked again while its art is still loading; until then
  -- (or art that can't be measured) the same poses from its height
  F.remeasureGeo(geo, art, facing, RD.clock)
  local seat = geo.ride
  if not seat then
    if geo.seatX and geo.seatY then
      local sx, sh = Mount.seatOf(h, geo.seatX, geo.seatY, 1)
      seat = { seatH = sh, dx = sx, topC = h, behind = false, lift = max(0, floor(sh + 0.5) - Mount.SINK) }
    else
      seat = F.rideSeatOf(h, facing)
    end
  end
  local lift = max(0, bob + floor((seat.lift or (seat.seatH - Mount.SINK)) + 0.5) - shift)
  -- (1.3.2) art that animates itself: the rider follows the body's move on
  -- the frame it shows (F.seatOverColumns)
  local seatDx = seat.dx or 0
  if seat.cols and art.frameInfo then
    local okC, _, col = pcall(art.frameInfo, art)
    local m = okC and col and seat.cols[col]
    if m then
      seatDx = seatDx + m.dx
      lift = lift - m.dy      -- (even below its tile: it moves with the body)
    end
  end
  -- (1.3.4) hopping a ledge: the mount arcs with the rider (whose own draw
  -- already does); the hop's shadow stays on the ground
  local hop = F.hop()
  -- (1.3.4) on the ground you're drawn whole, never trimmed at the seat
  -- line (art with empty rows under its feet is lowered by them: its own
  -- lower edge sits on the seat); what of the mount is nearer than you is
  -- drawn over you (F.drawNearer)
  local Rs = F.riderShape(facing)
  local pad = Rs and Rs.pad or 0
  -- (your feet rest where the seat's trim line was, so the mount shows
  -- beneath you as much as it did)
  local up = lift + Mount.SINK
  G.push()
  local okM, errM = pcall(drawMount, G, art, px, py + hop, camX, camY, lx + CELL / 2, ly + CELL - bob + hop, bob, 1,
    facing)
  G.pop()
  if not okM then
    V.warnOnce("flight.ground_ride_draw", errM)
    RD.art = nil
    return drawRider(0, 0)
  end
  local ra, rb = drawRider(seatDx, pad - up)
  F.drawNearer(G, art, geo.ride, RD.mon, facing, px, py + hop, camX, camY, lx + CELL / 2, ly + CELL - bob + hop,
    bob, 1, nil, shift)
  return ra, rb
end

-- ------- followers: out of sight while airborne --------------------------------

local hiddenNpcs = setmetatable({}, { __mode = "k" })

-- an npc's draw, skipped while airborne (wrapped once per instance)
function F.hideNpc(npc)
  if type(npc) ~= "table" then return end
  local base = npc.draw
  -- (1.3.4: wrapped again if a follower mod has since put its own draw on it)
  if type(base) ~= "function" or base == rawget(npc, "_frFlightHide") then return end
  local function hidden(self, ...)
    if F.followersAway() and hiddenNpcs[self] then return end
    return base(self, ...)
  end
  rawset(npc, "draw", hidden)
  rawset(npc, "_frFlightHide", hidden)
end

-- is `npc` a follower the water has put away? (not to be talked to)
function F.swimHidden(npc)
  if type(npc) ~= "table" or not F.waterHides() then return false end
  if hiddenNpcs[npc] then return true end
  local ok, Follow = pcall(V.require, "follow")
  return ok and type(Follow) == "table" and Follow.isFollowerNpc ~= nil and Follow.isFollowerNpc(npc) == true
end

-- wraps `owner[key]` (a lookup of who stands on a cell) to pass them over
function F.unTalkable(owner, key)
  if type(owner) ~= "table" or type(owner[key]) ~= "function" then return end
  owner._frUnTalkable = owner._frUnTalkable or {}
  if owner._frUnTalkable[key] then return end
  owner._frUnTalkable[key] = true
  local inner = owner[key]
  owner[key] = function(...)
    local npc = inner(...)
    if npc ~= nil and F.swimHidden(npc) then return nil end
    return npc
  end
end

function F.hideFollowers()
  local A = arm()
  if not (A and A.followers) then return end
  local okF, Follow = pcall(V.require, "follow")
  for _, npc in ipairs(A.followers() or {}) do
    hiddenNpcs[npc] = true
    F.hideNpc(npc)
    -- out of sight and waiting where it stood: never a wall the player
    -- bumps into there (its own update, paused, would leave it as it was)
    if okF and type(Follow) == "table" and Follow.passesPlayer
       and Follow.passesPlayer(npc, nil) then
      npc.passable = true
    end
  end
end

-- the same, every frame: a follower the engine (or a follower mod) makes
-- anew -- at a map seam, a fade-in -- is hidden before it is ever drawn.
-- The arms also stop any follower npc's class draw while aloft
-- (F.isFollowerHidden), so not even the frame it is made on shows it.
function F.keepHidden()
  if not F.followersAway() then return end
  V.try("flight.followers_hide", F.hideFollowers)
end

-- is `npc` a follower the flight is keeping out of sight right now?
function F.isFollowerHidden(npc)
  if not F.followersAway() then return false end
  return type(npc) == "table" and hiddenNpcs[npc] == true
end

function F.showFollowers()
  for npc in pairs(hiddenNpcs) do hiddenNpcs[npc] = nil end
end

-- ------- the party menu ----------------------------------------------------------

-- FLY's row (the game's own, or one a mod added without the move) taken over
-- while FLIGHT is on and the player is not in the air. Field moves are set
-- aside where they make no sense:
--   in the air, or on a roof or a rock: every field move but FLY (in the
--     air, the game's own town map) and the game's own SOFTBOILED / MILK
--     DRINK -- no SURF, CUT or STRENGTH from the sky, and none a mod added
--   surfing or diving: only the game's own field-move rows (what the
--     Pokemon really knows, which the game itself judges), FLY, and SWEET
--     SCENT (wild Pokemon live in the water too) however it was added; any
--     other row a mod adds for a move the Pokemon doesn't know (QoL Comp's)
--     is set aside
-- This runs whether or not FLIGHT is on (the water rule is the walk's own).
local HEAL = { SOFTBOILED = true, MILK_DRINK = true }
local ON_WATER = { SWEET_SCENT = true }   -- kept on the water from any source

local function onWater(A)
  if not A.onWater then return false end
  local ok, yes = pcall(A.onWater)
  return ok and yes == true
end

local function vanillaRow(A, row)
  if not A.rowIsVanilla then return false end
  local ok, yes = pcall(A.rowIsVanilla, row)
  return ok and yes == true
end

function F.submenu(game, list, mon, ctx)
  local A = arm()
  if type(list) ~= "table" or not A or (ctx and ctx.battle) then return list end
  -- (1.9.9: TRUE SPECIES has no say here. The game's own FLY, to a town on the map, and its
  -- own SURF are for whoever knows them; only FLIGHT, below, asks for the size)
  -- the Pokemon whose menu this is: if its SURF row is picked, it carries
  -- the surf ride (a menu with no SURF row forgets any earlier pick)
  local hasSurf = false
  for _, row in ipairs(list) do
    if type(row) == "table" then
      local okM, mv = pcall(A.rowMove, row)
      if okM and mv == "SURF" then hasSurf = true break end
    end
  end
  if hasSurf and type(mon) == "table" then menuMon, menuAt = mon, frameNo else menuMon = nil end
  local aloft = F.aloft()
  local flight = F.enabled() or aloft
  local water = not aloft and onWater(A)
  if not (flight or water) then return list end
  local out = {}
  for _, row in ipairs(list) do
    local move = type(row) == "table" and A.rowMove(row) or nil
    if move == nil then
      out[#out + 1] = row
    elseif move == "FLY" then
      -- FLIGHT only for a Pokemon that can carry the player (F.canCarryFly:
      -- the party menu's own rule, plus 2'06" or taller); any other keeps
      -- the game's own FLY (the town map)
      if flight and not F.airborne() and (aloft or F.canCarryFly(mon, true)) then
        out[#out + 1] = A.flyRow(row, function(m, g) return F.select(g or game, m or mon) end)
      else
        -- (in the air, FLY stays the game's own: the town map, fast travel)
        out[#out + 1] = row
      end
    elseif aloft then
      if HEAL[move] and vanillaRow(A, row) then out[#out + 1] = row end
    elseif water then
      if vanillaRow(A, row) or ON_WATER[move] then out[#out + 1] = row end
    else
      out[#out + 1] = row
    end
  end
  return out
end

-- the two answers to FLY's prompt (and the line over them, where the game
-- asks with a message: the GBA party menu)
F.PROMPT = { "FLIGHT", "MAP" }
F.PROMPT_TEXT = "Fly freely, or fly to a town on the MAP?"
-- where only a yes / no can be asked (another mod's party screen: WoobOS's
-- modern menus), the same choice as two questions: YES to the first is
-- FLIGHT, YES to the second the MAP, NO (or B) to both goes back
F.ASK_FLIGHT = "Take off in\nfree FLIGHT?"
F.ASK_MAP = "Or fly to a town\non the MAP?"
function F.askTwice(ask, onChoose)
  ask(F.ASK_FLIGHT, function(yes)
    if yes then return onChoose(1) end
    ask(F.ASK_MAP, function(yes2)
      if yes2 then return onChoose(2) end
      onChoose(nil)
    end)
  end)
end

-- (1.9.9) in a forest there is only the free flight to ask for: the town map
-- is no way out of one (Viridian Forest in Red / Blue / Yellow, Ilex Forest)
local function inForest(A)
  if not (A and A.forest) then return false end
  local ok, yes = pcall(A.forest)
  return ok and yes == true
end

local function takeOff(game, mon)
  local A = arm()
  V.try("flight.close_menus", A.closeMenus, game)
  local okB, err = pcall(F.begin, game, mon)
  if not okB then
    V.warn("flight.begin", err)
    F.abort("failed")
  elseif err == false and inForest(A) then
    -- (nothing drawn to fly on, and the town map is no way out of here)
    if A.fieldText then V.try("flight.refuse_forest", A.fieldText, F.CANT_FLY_HERE) end
  elseif err == false then
    -- (no follower mod to draw it: the game's own FLY, the town map)
    V.try("flight.map", A.mapFly, game, mon)
  end
end

local function townMap(game, mon)
  local A = arm()
  V.try("flight.map", A.mapFly, game, mon)
end

-- FLY chosen on the ground: the game's own checks, then the question --
-- FLIGHT (fly freely) or MAP (the game's own FLY: the town map, and the
-- Pokemon sweeping the player away). Where the player can't take off
-- (diving) the game's own FLY runs straight away. Surfing, they take off
-- from the back of the Pokemon they surf on.
-- the Pokemon walking behind the player (lib/ride asks)
function F.followerMon()
  local A = arm()
  if not A then return nil end
  return followerMon(A)
end

-- FLY chosen from the follower (lib/ride): the game's own checks (its badge,
-- outdoors), then straight into the free flight -- no FLIGHT / MAP question,
-- the player asked to fly on it. Refused, the game's own reason is said.
F.CANT_FLY_HERE = "You can't fly\nhere!"
-- the Safari Zone's own game, its steps and its balls: no FLIGHT while it lasts
F.SAFARI = "FREE FLIGHT waits until\nthe SAFARI GAME is over."
local function inSafari(A)
  if not (A and A.safari and A.safari()) then return false end
  if A.fieldText then V.try("flight.refuse_safari", A.fieldText, F.SAFARI) end
  return true
end

function F.flyFrom(game, mon)
  local A = arm()
  if not (A and F.enabled()) then return false end
  if inSafari(A) then return false end
  if not F.canCarryFly(mon) then return false end
  local ok, allowed, text, special = pcall(A.gate, game, mon)
  if not ok then
    V.warn("flight.gate", allowed)
    return false
  end
  local okC, can = pcall(A.canTakeOff)
  if special or not allowed or (okC and can == false) then
    local line = type(text) == "string" and text or (type(text) == "table" and type(text.text) == "string"
      and text.text) or F.CANT_FLY_HERE
    if A.fieldText then V.try("flight.refuse_field", A.fieldText, line) end
    return false
  end
  takeOff(game, mon)
  return true
end

function F.select(game, mon)
  local A = arm()
  if not A then return end
  if A.safari and A.safari() then
    V.try("flight.refuse", A.refuse, game, F.SAFARI)
    return
  end
  local ok, allowed, text, special = pcall(A.gate, game, mon)
  if not ok then
    V.warn("flight.gate", allowed)
    return
  end
  if special then
    -- the game's own FLY has something to do here (Ruby / Sapphire's
    -- braille puzzle): it runs instead
    V.try("flight.special", special)
    return
  end
  if not allowed then
    V.try("flight.refuse", A.refuse, game, text)
    return
  end
  local okC, can = pcall(A.canTakeOff)
  if okC and can == false then
    townMap(game, mon)
    return
  end
  if inForest(A) then
    takeOff(game, mon)
    return
  end
  local okP, err = pcall(A.prompt, game, F.PROMPT, function(choice)
    if choice == 1 then
      takeOff(game, mon)
    elseif choice == 2 then
      townMap(game, mon)
    end
    -- (B: back where the question was asked)
  end)
  if not okP then
    -- no prompt could open: the free flight, as FLIGHT asks
    V.warn("flight.prompt", err)
    takeOff(game, mon)
  end
end

-- ------- no saving in the air ------------------------------------------------------

-- is `row` the START menu's SAVE row? (Gold's and the GBA games' rows say
-- `id = "save"`; Red / Blue / Yellow's is its label, as the game writes it)
local function saveLabel()
  local ok, Strings = pcall(require, "src.core.Strings")
  if ok and (type(Strings) == "function" or (type(Strings) == "table" and getmetatable(Strings))) then
    local okS, label = pcall(Strings, "SAVE")
    if okS and type(label) == "string" then return label end
  end
  return "SAVE"
end
function F.isSaveRow(row)
  if type(row) ~= "table" then return false end
  local id = row.id
  if type(id) == "string" and id:lower() == "save" then return true end
  if id ~= nil then return false end
  local label = row.label
  return type(label) == "string" and (label == "SAVE" or label == saveLabel())
end

F.LAND_FIRST = "Land first to\nsave the game!"

-- a copy of the START menu's rows whose SAVE only says to land first (the
-- arm shows it the way its game shows a message)
function F.landFirstSave(list, game)
  local A = arm()
  local out = {}
  for i, row in ipairs(list) do
    if F.isSaveRow(row) then
      local copy = {}
      for k, v in pairs(row) do copy[k] = v end
      copy.value = nil
      copy.onSelect = function(g)
        local gm = (type(g) == "table" and g) or game
        if A and A.landFirst then V.try("flight.land_first", A.landFirst, gm, F.LAND_FIRST) end
      end
      out[i] = copy
    else
      out[i] = row
    end
  end
  return out
end

-- ------- install ---------------------------------------------------------------

function F.install()
  local mod = V.mod
  -- above QoL Comp and every other row-adding mod (they run inside this
  -- wrap), so FLY rows they add without the move are seen too
  mod.hooks:wrap("ui.party.submenu", function(nxt, game, items, mon, ctx)
    local list = nxt(game, items, mon, ctx)
    local ok, out = pcall(F.submenu, game, list, mon, ctx)
    if ok and type(out) == "table" then return out end
    if not ok then V.warnOnce("flight.submenu", out) end
    return list
  end, 100)

  -- No saving in the air: the START menu's SAVE says "Land first to save
  -- the game!" while flying (every generation's menu runs this hook as it
  -- opens), and any other save (a mod's autosave) is refused until the
  -- player lands. Anywhere else, a roof, a rock and the open land included, a
  -- save has the very place, and a loaded game goes on there (F.restand).
  mod.hooks:wrap("ui.start_menu.items", function(nxt, game, items, ...)
    local list = nxt(game, items, ...)
    if not F.airborne() or type(list) ~= "table" then return list end
    local ok, out = pcall(F.landFirstSave, list, game)
    if ok and type(out) == "table" then return out end
    if not ok then V.warnOnce("flight.start_menu", out) end
    return list
  end, 100)
  mod.hooks:wrap("save.write", function(nxt, ...)
    if F.airborne() then return false end
    F._keepUp(V.try("flight.save_up", F._upNow))
    return nxt(...)
  end, 100)

  -- no wild battle from the sky (or a roof)
  mod.hooks:wrap("encounter.roll", function(nxt, ...)
    if F.aloft() then return nil end
    return nxt(...)
  end, 100)

  -- (on a perch, the movement.collision link: see hookPerch. Installed again
  -- by a reload of the mods while perched, the old loader's link is gone:
  -- made again on this one)
  if S.perch ~= nil then
    unhookPerch = nil
    hookPerch()
  end

  -- the flight ends with anything that takes the player away
  local events = mod.events
  if type(events) == "table" and type(events.on) == "function" then
    -- (a perch ends with them too, but for a battle: that one is fought
    -- standing where the player is)
    -- (a new game is the save.created event -- save.new_game is a hook, never
    -- emitted -- reported as "save.new_game", the reason named since 1.0)
    for _, name in ipairs({ "world.blacked_out", "battle.started", "save.loaded", "save.created" }) do
      local reason = name == "save.created" and "save.new_game" or name
      pcall(events.on, events, name, function()
        F.abort(reason)
        if name ~= "battle.started" then
          if V.depth and V.depth.lookAgain then V.depth.lookAgain() end
          F.endPerch(reason)
          dropSurf()
          SR.pending = nil
          S.upStory, S.story, S.footTold, S.restand, S.stoodOn, S.high = nil, nil, nil, nil, nil, nil
        end
        if name == "save.loaded" then V.try("flight.restand", F.restand) end
      end)
    end
  end
end

-- Follower mods' touch battles wait until the player lands: Vivid Worlds OG
-- and Wilds of Hoenn (battleTrigger), Untamed Advanced (Owe.trigger). Checked
-- each frame until each is found (mods finish loading after this one).
local vetoed = {}
local function veto(obj, name)
  local base = type(obj) == "table" and obj[name]
  if type(base) ~= "function" or rawget(obj, "_frFlight_" .. name) then return end
  obj[name] = function(...)
    if S.phase ~= "idle" or S.perch ~= nil then return nil end
    return base(...)
  end
  rawset(obj, "_frFlight_" .. name, true)
end

local lookAgain = 0
function F.vetoTouchBattles(now)
  if now then lookAgain = 0 end
  lookAgain = lookAgain - 1
  if lookAgain > 0 then return end
  lookAgain = 120
  -- (by the object, not the mod: a reload of the mods makes new ones)
  for _, id in ipairs({ "vivid_worlds_og", "wilds_of_hoenn" }) do
    local found = Mount.find(id)
    local bt = found and type(found.exports) == "table" and found.exports.battleTrigger
    if type(bt) == "table" and vetoed[id] ~= bt then
      for _, m in ipairs({ "checkContact", "onPlayerStepped", "onChaserContact", "onPlayerBumped" }) do
        veto(bt, m)
      end
      vetoed[id] = bt
    end
  end
  local found = Mount.find("untamed_advanced")
  local E = found and type(found.exports) == "table" and found.exports.engine
  if type(E) == "table" and type(E.Owe) == "table" and vetoed.untamed_advanced ~= E.Owe then
    veto(E.Owe, "trigger")
    vetoed.untamed_advanced = E.Owe
  end
end

-- every frame from the arms' seams, airborne or not
-- perched: still on a perch cell of the same map? (anything that moved the
-- player off it -- a warp, the game's own Fly, a script, WALL WALK -- ends it)
local function perchFrame()
  local A = arm()
  if not A then return end
  local okM, key = pcall(A.mapKey)
  if okM and key ~= nil and key ~= S.perch.mapKey then F.endPerch("warp") return end
  local okD, dep = pcall(A.departing)
  if okD and dep then return end
  local okB, busy = pcall(A.busyStep)
  if okB and busy then return end
  local okC, cx, cy = pcall(A.cell)
  if okC and cx and not F.perchKind(cx, cy) then
    -- (1.6.0) Papermon switched on or off underfoot: the same building's roof
    -- is drawn over other cells there
    local nx, ny = nil, nil
    if V.depth and S.perch.kind == "roof" then nx, ny = V.depth.resettle(cx, cy) end
    if not nx then F.endPerch("walked") return end
    local okF, face = pcall(A.facing)
    A.write(nx * CELL + 8, ny * CELL + 8, okF and face or "down")
  end
  if V.depth then V.depth.state.stoodIn = V.depth.on() end
  F.keepHidden()
end

function F.frame(input)
  V.try("flight.talk_guard", F.keepTalkGuarded)
  -- (1.3.4) how far into the throw a cast from the air is
  local A1 = arm()
  local okC, casting = false, nil
  if A1 and A1.cast and S.phase ~= "idle" then okC, casting = pcall(A1.cast) end
  S.castFrames = (okC and casting) and (S.castFrames or 0) + 1 or nil
  V.try("flight.surf", surfFrame)
  if V.ach and V.ach.frame then V.try("ach.frame", V.ach.frame, input) end
  if V.ride and V.ride.frame then V.try("ride.frame", V.ride.frame, input) end
  V.try("flight.veto", F.vetoTouchBattles)
  if S.restand then V.try("flight.restand", F._restandTry) end
  if S.phase == "idle" and not S.perch then
    V.try("flight.stood_on_top", F._stoodOnTop)
    V.try("flight.stand", F._stand)
  end
  if S.perch and S.phase == "idle" then
    V.try("flight.ground", F._ground.frame, input)
    V.try("flight.perch", perchFrame)
    if S.perch then V.try("flight.perch_press", F._perchPress, input) end
  else restless = true end
  V.try("flight.quick", F._quickFrame)
  -- (switching FLIGHT off mid-air never drops the player: it only stops the
  -- next takeoff)
  if S.phase == "idle" then return end
  -- the game's own Fly departing, or a warp / map load we did not make: the
  -- flight ends on the spot, every frame (menus and scripts included)
  local A = arm()
  if A then
    local okD, dep = pcall(A.departing)
    if okD and dep then F.abort("fly") return end
    local okM, key = pcall(A.mapKey)
    if okM and key ~= nil and S.mapKey ~= nil and key ~= S.mapKey then F.abort("warp") return end
  end
  F.keepHidden()
end

return F
