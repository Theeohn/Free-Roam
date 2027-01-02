-- FREE ROAM / mount_ds: the Pokemon that carries the player in HeartGold and
-- SoulSilver, with the player on its back (1.9.9).
--
-- Who sits where is what lib/flight has worked out for every other game: the
-- seat measured on the art itself, the places put by hand (backs behind a neck, a
-- mane or a shell), the head in front of the player coming toward you and the tail
-- behind them going away. It asks an art for a few things only (lib/mount), so the
-- sprites of these two games are handed to it as one more art.
--
-- lib/flight paints Pokemon and player into one picture off screen, one pixel of it
-- a pixel of the DS, and the game's own 3D field stands that picture up where the
-- player is.
--
-- The art, first come first served:
--   1. Wilds of Hoenn (wilds_of_hoenn): asked just as in Ruby, Sapphire, Emerald, FireRed
--      and LeafGreen, in the style and at the size it draws the partner with
--   2. the game's own walking Pokemon -- or whatever a mod has put in their place
--      (the overworld_sprites registry). One that a dex mod adds looks like the
--      species it is based on, as the game has it walk behind the player

local V = ...

local Mount = V.require("mount")
local F = V.require("flight")
-- (Black and White have no walking Pokemon of their own, and nothing of HeartGold's)
local HGSS = V.generation ~= 5
local function hgss(name) return HGSS and require(name) or nil end
local Actors = hgss("src.core.game4.Actors")
local Species = hgss("src.core.game4.Species")
local DSSprites = require("src.mods.DSSprites")
local Shiny = hgss("src.core.game4.battle.Shiny")

local M = {}
local floor = math.floor
local CELL = 16
M.WIDTH, M.HEIGHT = 160, 144   -- of the picture: room for the largest
M.BELOW = 16                   -- rows of it under the ground line, for art that reaches there
M.STAND = 11                   -- the clock of a mount that stands still (lib/mount's walk cycle)

-- ------- the game's own walking Pokemon ------------------------------------------------

local function own(game, mon)
  local base = Species.base(mon.species)
  local sprite = Actors.follower(mon.species, mon.form, mon.gender)
  if not sprite or not game.scene then return nil end
  local shiny = Shiny.of(game.player, mon)
  -- (the two that never stop gliding: src/core/game4/Scene.lua)
  local glides = sprite == 425 or sprite == 426
  local art = { source = "hgss", style = "hgss", dex = base, beats = 2, beat = 0, clock = 0 }
  local function pose(facing)
    local tick = glides and floor(art.clock / 2) or nil
    return DSSprites.picture(sprite, facing, art.beat, nil)
      or game.scene.actors:image(sprite, facing, art.beat, tick, shiny)
  end
  if not pose("down") then return nil end
  function art:tick(clock)
    local _, beat = Mount.walkStep(clock)
    self.clock, self.beat = clock or 0, beat ~= 0 and 1 or 0
  end
  function art:height(facing)
    local p = pose(facing)
    return p and math.max(8, (p.feet or p.height) * 0.75) or CELL
  end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local p = pose(facing)
    if not p or not p.image then return end
    love.graphics.draw(p.image, floor(tileX - camX) + CELL / 2 - floor(p.width / 2), floor(tileY - camY) + CELL - (p.feet or p.height))
  end
  return art
end
M.own = own

Mount.ORDER[4] = { Mount.SOURCES.wildsOfHoenn, own }
Mount.ORDER[5] = { Mount.SOURCES.wildsOfHoenn }

-- ------- what lib/flight asks about the player ------------------------------------------

local rider = { pose = nil, key = nil, facing = "down" }    -- the player's sprite, as it is drawn now
local function rows(pose)
  local out, y0, y1 = {}, nil, nil
  local bytes, w = pose.rgba, pose.width
  if type(bytes) ~= "string" then return nil end
  for y = 0, pose.height - 1 do
    local row
    for x = 0, w - 1 do
      if bytes:byte((y * w + x) * 4 + 4) > 0 then row = row or {} row[x] = true end
    end
    if row then out[y], y0, y1 = row, y0 or y, y end
  end
  return y0 and { rows = out, y0 = y0, y1 = y1, feet = pose.feet or pose.height, cx = w / 2 } or nil
end

-- the arm's answers, put on lib/gen4's own table
function M.answers(arm)
  arm.facing = function() return rider.facing end
  arm.riderKey = function() return rider.key end
  arm.riderFrame = function(facing)
    local pose = rider.look and rider.look(facing)
    return pose and rows(pose) or nil
  end
end

-- ------- the picture ---------------------------------------------------------------------

-- Who carries the player now, what they are drawn with and where they sit; one for as
-- long as the ride lasts. mode: "fly", "ride" or "surf"
function M.new(game, mon, mode)
  local ok, art = pcall(Mount.resolve, V.generation, game, mon, nil)
  if not ok then V.warnOnce("mount_ds.art", art) end
  if not (ok and art) then return nil end
  if art.mode then V.try("mount_ds.mode", art.mode, art, mode == "ride" and "walk" or mode) end
  return { game = game, mon = mon, mode = mode, art = art, geo = {} }
end

-- (art that isn't shown at its own size needs finer pixels than the DS's: the picture is
-- painted twice as big then, and stood up at half)
local function canvasOf(self, fine)
  if not self.canvas or self.fine ~= fine then
    self.canvas = love.graphics.newCanvas(M.WIDTH * fine, M.HEIGHT * fine, { dpiscale = 1 })
    self.canvas:setFilter("nearest", "nearest")
    self.fine = fine
  end
  return self.canvas
end

-- how much of its height something upright keeps, as the field's camera looks down on it
local function game_view(game)
  local scene = game.scene or game.field and game.field.scene
  local v = type(scene) == "table" and scene.view
  local cos = v and tonumber(v.cos) or 1
  return cos >= 0.2 and cos or 1
end

-- (Black and White draw a shadow on the ground, and some art stands a few pixels over its tile's edge
-- to make room for one: there it hung in the air.) How far its feet are over that line in `facing`,
-- over a whole walk; asked once for each way it looks.
M.STEPS = { 0, 4, 8, 12, 16, 20 }
local function hangs(self, facing, key, look)
  local low
  self.probing = true
  for _, clock in ipairs(M.STEPS) do
    local pose = M.picture(self, facing, clock, key, look)
    local ok, data = pcall(function() return pose.image:newImageData() end)
    if ok and data then
      local w, h = data:getDimensions()
      for y = h - 1, 0, -1 do
        local any = false
        for x = 0, w - 1 do
          local _, _, _, a = data:getPixel(x, y)
          if a > 0.5 then any = true break end
        end
        if any then low = math.max(low or 0, (y + 1) * pose.scale) break end
      end
      data:release()
    end
  end
  self.probing = nil
  return low and math.max(0, math.min(M.BELOW, M.HEIGHT - M.BELOW - low)) or 0
end

-- The picture for this frame, as the 3D field takes one: { image, width, height, feet }.
-- facing, clock: which way it goes and how far its walk is. look(facing): the player's
-- own sprite. Returns nil when it can't be painted.
function M.picture(self, facing, clock, key, look)
  local G = love.graphics
  local size = type(self.art.size) == "function" and self.art:size() or 1
  local fine = math.abs(size - 1) > 0.01 and 2 or 1
  if self.size ~= size then self.size, self.geo = size, {} end    -- (seats are of that size)
  local canvas = canvasOf(self, fine)
  rider.facing, rider.key, rider.look = facing, key, look
  F.stepFrame()
  local art = self.art
  local surf, ground = F.state.surf, F.groundRide
  local wet = self.mode == "surf"
  -- (where the water cuts the Pokemon is the surface itself)
  local below = art.source == "hgss" and 0 or M.BELOW
  local line = M.HEIGHT - below
  local tileX, tileY = M.WIDTH / 2 - CELL / 2, line - CELL + (wet and F.SURF_WATERLINE or 0)
  local function player(dx, dy)
    local pose = look(facing)
    if pose and pose.image then
      G.draw(pose.image, tileX + CELL / 2 - floor(pose.width / 2) + floor((dx or 0) + 0.5),
        tileY + CELL - (pose.feet or pose.height) + floor((dy or 0) + 0.5))
    end
  end
  local okT, err = pcall(art.tick, art, clock)
  G.push("all")
  local ok, why = pcall(function()
    if not okT then error(err, 0) end
    G.setCanvas(canvas)
    G.origin()
    G.setScissor() G.setStencilTest() G.setShader() G.setDepthMode()
    G.setBlendMode("alpha")
    G.clear(0, 0, 0, 0)
    G.setColor(1, 1, 1, 1)
    G.scale(fine, fine)
    local on = wet and surf or ground
    on.on, on.art, on.mon, on.geo, on.clock, on.failed = true, art, self.mon, self.geo, clock, false
    F.asDrawn(wet and F.drawSurfRide or F.drawGroundRide, tileX, tileY, 0, 0, player)
    if on.art ~= art then error("it could not be drawn", 0) end
  end)
  G.pop()
  surf.on, surf.art, surf.mon, surf.geo = false, nil, nil, nil
  ground.on, ground.art, ground.mon, ground.geo = false, nil, nil, {}
  if not ok then
    V.warnOnce("mount_ds.picture", why)
    return nil
  end
  self.pose = self.pose or {}
  local pose = self.pose
  pose.image, pose.width, pose.height, pose.scale = canvas, M.WIDTH * fine, M.HEIGHT * fine, 1 / fine
  -- (the field lowers a picture by what is under its feet in the world's own measure, seen
  -- from above: lib/hg_pictures of Wilds of Hoenn has the same)
  -- (Black and White stand a picture up as it is)
  local view = HGSS and game_view(self.game) or 1
  pose.feet = pose.height - below * (HGSS and 1 or fine) / view
  if not HGSS and self.mode == "ride" and not self.probing then
    self.hang = self.hang or {}
    local up = self.hang[facing]
    if not up then
      up = V.try("mount_ds.hang", hangs, self, facing, key, look) or 0
      self.hang[facing] = up
      -- (the picture is the last one looked at now: this one again)
      return M.picture(self, facing, clock, key, look)
    end
    pose.feet = pose.height - (below + up) * fine
  end
  return self.pose
end

-- where the player sits on it: px up from its feet and across, for what is drawn beside
-- the picture (a fishing rod out)
function M.seat(self, facing)
  local seat = self.geo[facing] and self.geo[facing].ride
  return seat and seat.seatH or self.art:height(facing) * 0.6, seat and seat.dx or 0
end

return M
