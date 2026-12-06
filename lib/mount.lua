-- FREE ROAM / mount: the art of the Pokemon the player rides in FLIGHT (1.0.0).
--
-- The mount is ALWAYS the Pokemon picked from the party menu. Its art comes
-- from the first source that has it, tried in this order:
--
--   Gen 3 (Ruby / Sapphire / Emerald / FireRed / LeafGreen)
--     1. Wilds of Hoenn (wilds_of_hoenn)        HG/SS or PMD art, in the Sprite
--        Style chosen in that mod, through a private copy of its own FlyMount
--        (the same renderer and rider seats it uses for the game's Fly)
--     2. Untamed Advanced (untamed_advanced)    its GBA follower sheets, drawn
--        through its own palette shader (exports.engine.Gfx)
--   Gen 1 / Gen 2 (Red / Blue / Yellow / Gold / Silver / Crystal)
--     1. Vivid Worlds OG (vivid_worlds_og)      HG/SS (PokeMMO) or GBC
--        (Poke Followers) art, in the Sprite Style chosen in that mod
--     2. Untamed Tohjo (overworldmons)          its GBC follower atlas, coloured
--        with its own per-species palettes
--   Every game, last
--     3. the species' own party icon, through the engine's icon path (so the
--        icons.* registry, the pokemon.icon hook and sprite packs that replace
--        icons -- g9 battle sprites, national dex mods -- all carry through)
--
-- So GBC, HG/SS and PMD overworld art are all covered, and a species a dex mod
-- adds is covered as long as any of the sources above draws it.
--
-- An art handle answers four things for the flight core (lib/flight):
--   art:tick(clock)                      advance its own animation one frame,
--                                        setting art.beat (0 / 1: which wing
--                                        frame shows) when its frames follow
--                                        the shared beat -- the ride bobs on
--                                        it, so mount and rider move as one;
--                                        nil for art that animates itself (PMD)
--   art:height(facing)                   px its art reaches above its feet
--   art:seat(facing)                     exact rider seat (x from the tile's
--                                        left, y from its top), or nil
--   art:draw(tileX, tileY, camX, camY, facing)
--                                        draw it standing on tile (tileX, tileY)
--                                        exactly like a follower on that tile
-- Every source is pcall-guarded: a source that fails is skipped, and a draw
-- that throws drops the mount to the next source for the rest of the flight.

local V = ...

local M = {}

local floor, max = math.floor, math.max

local CELL = 16
M.FLAP_TICKS = 10.5       -- frames per wing beat (5% slower than 10); the ride's bob rides the same beat
M.ICON_SCALE = 2          -- Game Boy party icons are 16 px: ridden at 2x

-- two-decimal rounding for scales and multipliers (ruleset: visual precision)
local function r2(v) return floor(v * 100 + 0.5) / 100 end
M.r2 = r2

local function engineModule(name)
  local ok, mod = pcall(require, name)
  if ok and type(mod) == "table" then return mod end
  return nil
end

-- ------- other mods --------------------------------------------------------

-- another installed, enabled mod's public handle ({ id, version, exports })
function M.find(id)
  local mod = V.mod
  if not (mod and type(mod.find) == "function") then return nil end
  local ok, found = pcall(mod.find, id)
  if ok and type(found) == "table" and type(found.exports) == "table" then return found end
  return nil
end

-- the loader the engine runs mods through (read-only use: options, paths)
local function loader()
  local Game = engineModule("src.core.Game")
  local L = Game and Game.mods
  if type(L) == "table" then return L end
  return nil
end

-- another mod's option, exactly as that mod would read it: the stored value,
-- else the default its schema declares
function M.otherOption(id, key, default)
  local L = loader()
  if not L then return default end
  local stored = type(L.modOptions) == "table" and L.modOptions[id] or nil
  if type(stored) == "table" and stored[key] ~= nil then return stored[key] end
  local schema = type(L.optionSchemas) == "table" and L.optionSchemas[id] or nil
  for _, row in ipairs(schema or {}) do
    if type(row) == "table" and row.key == key and row.default ~= nil then return row.default end
  end
  return default
end

-- another mod's folder, as love.filesystem sees it
function M.otherPath(id)
  local L = loader()
  local rec = L and type(L.mods) == "table" and L.mods[id] or nil
  local path = type(rec) == "table" and rec.path or nil
  if type(path) == "string" and path ~= "" then return path end
  return nil
end

-- ------- species facts ------------------------------------------------------

local function isShinyGb(mon)
  local Stats = engineModule("src.pokemon.Stats")
  if not (Stats and type(Stats.isShiny) == "function" and type(mon) == "table") then return false end
  local ok, shiny = pcall(Stats.isShiny, mon.dvs)
  return ok and shiny == true
end

local function nationalGb(game, species)
  local n = tonumber(species)
  if n then return n end
  local data = game and game.data
  local def = data and type(data.pokemon) == "table" and data.pokemon[species] or nil
  return def and tonumber(def.dex) or nil
end

local function gen3Pokemon() return engineModule("src.core.game3.pokemon") end

local function speciesGen3(mon)
  local P = gen3Pokemon()
  if P and type(P.speciesOf) == "function" then
    local ok, s = pcall(P.speciesOf, mon)
    if ok and tonumber(s) then return tonumber(s) end
  end
  return tonumber(mon and mon.species)
end

-- ------- the walker-pose helper shared by sheet sources ---------------------

-- a wing beat: 0 or 1, alternating every FLAP_TICKS frames (10.5: beats of
-- 10 and 11 frames in turn, 5% slower than 10 on average)
local function beat(clock) return floor((clock or 0) / M.FLAP_TICKS) % 2 end

-- ========================================================================
-- Source: Wilds of Hoenn (Gen 3) -- HG/SS or PMD, its own FlyMount
-- ========================================================================

local function wildsOfHoenn(game, mon)
  local found = M.find("wilds_of_hoenn")
  local flyMount = found and found.exports.flyMount
  if type(flyMount) ~= "table" then return nil end
  local cls = getmetatable(flyMount)
  if type(cls) ~= "table" or type(cls.new) ~= "function" or type(cls._renderer) ~= "function" then
    return nil
  end
  -- a private FlyMount: the chosen Pokemon always carries (a mod may have
  -- unlocked FLY without the move), and nothing here touches the one the
  -- game's own Fly cutscene uses
  local mine = cls.new(flyMount.mod, {
    knows = function() return true end,
    partyMons = function() return { mon } end,
  })
  mine.chosen = mon
  local ok, r = pcall(mine._renderer, mine)
  if not ok or type(r) ~= "table" or type(r.draw) ~= "function" then return nil end
  -- Wilds of Hoenn hands a species with no flying art to its stand-in
  -- Pidgeot; the player picked THIS Pokemon, so its own art is looked for
  -- in the next source instead
  local species = speciesGen3(mon)
  if tonumber(mine.key) == 18 and species ~= 18 then return nil end

  local art = { source = "wilds_of_hoenn", style = r.isPmd and "pmd" or "hgss", r = r, fm = mine }
  local POSE_A, POSE_B = "walkA", "walkB"

  function art:tick(clock)
    local rr = self.r
    if rr.isPmd then
      rr.swimming = false
      if type(rr.advanceAs) == "function" then rr:advanceAs("fly", 1, "walk") end
      self.beat = nil
    else
      rr.presentation = "land"
      self.beat = beat(clock)
      self.pose = self.beat == 0 and POSE_A or POSE_B
    end
  end

  function art:height()
    local rr = self.r
    local okH, h
    if rr.isPmd then
      okH, h = pcall(rr.headLift, rr, { "fly", "walk" })
    elseif type(rr.headLift) == "function" then
      okH, h = pcall(rr.headLift, rr)
    end
    h = okH and tonumber(h) or nil
    return h and max(8, h) or CELL
  end

  -- its own seat data: HG/SS art facing left (mirrored for right)
  function art:seat(facing)
    local rr = self.r
    if rr.isPmd or type(self.fm.seatOffset) ~= "function" then return nil end
    if facing ~= "left" and facing ~= "right" then return nil end
    -- the seat of the first wing frame, every frame: the beat moves mount
    -- and rider together, never one against the other
    self.fm.pose = POSE_A
    local okS, sx, sy = pcall(self.fm.seatOffset, self.fm, rr, 1, "left")
    if not (okS and tonumber(sx) and tonumber(sy)) then return nil end
    if facing == "right" then sx = CELL - sx end
    return sx, sy
  end

  function art:draw(tileX, tileY, camX, camY, facing)
    local rr = self.r
    return rr:draw(tileX, tileY, camX, camY, facing, self.pose or POSE_A)
  end

  return art
end

-- ========================================================================
-- Source: Untamed Advanced (Gen 3) -- its GBA follower sheets
-- ========================================================================

local UA_FACE = { down = 0, up = 2, left = 4, right = 4 }

local function untamedAdvanced(game, mon)
  local found = M.find("untamed_advanced")
  local E = found and found.exports.engine
  if type(E) ~= "table" or type(E.Gfx) ~= "table" or type(E.monInfo) ~= "function"
     or type(E.Gfx.sheetFor) ~= "function" or type(E.Gfx.draw) ~= "function" then
    return nil
  end
  local okI, nat, shiny, female = pcall(E.monInfo, mon)
  if not okI or not nat then return nil end
  local okS, sheet, row = pcall(E.Gfx.sheetFor, nat, female, shiny)
  if not okS or not sheet then return nil end
  local A = E.Data and E.Data.ATLAS
  local sheets = A and A.sheets
  if type(sheets) ~= "table" then return nil end
  local b = (sheet - 1) * 6
  local fh = tonumber(sheets[b + 4]) or 32
  local asym = type(A.asym) == "table" and A.asym[nat] == 1

  local art = { source = "untamed_advanced", style = "gba", E = E, sheet = sheet, row = row,
    fh = fh, asym = asym, flap = 0 }

  function art:tick(clock) self.flap = beat(clock); self.beat = self.flap end
  function art:height() return max(8, self.fh - 2) end
  function art:seat() return nil end

  function art:draw(tileX, tileY, camX, camY, facing)
    local f = UA_FACE[facing] or 0
    local flip = false
    if facing == "right" then
      if self.asym then f = 6 else flip = true end
    end
    -- the walk frame on the down beat: its legs (or wings) move in the air
    f = f + self.flap
    return self.E.Gfx.draw(self.sheet, f, flip, self.row, floor(tileX - camX), floor(tileY - camY))
  end

  return art
end

-- ========================================================================
-- Source: Vivid Worlds OG (Gen 1 / 2) -- HG/SS or GBC, its own renderer
-- ========================================================================

local function vividWorldsOg(game, mon)
  local found = M.find("vivid_worlds_og")
  local EP = found and found.exports.enginePatch
  if type(EP) ~= "table" or type(EP.nationalFor) ~= "function" then return nil end
  local sheets = EP.voxelSheets
  local deps = type(sheets) == "table" and sheets.deps or nil
  local make = type(deps) == "table" and deps.makeRenderer or nil
  if type(make) ~= "function" then return nil end
  local okN, key = pcall(EP.nationalFor, mon.species)
  if not okN or not key then return nil end
  local style = M.otherOption("vivid_worlds_og", "sprite_style", "pokemmo")
  local okR, r = pcall(make, key, isShinyGb(mon), style)
  if not okR or type(r) ~= "table" or type(r.draw) ~= "function" then return nil end
  -- no sheet installed for this species: the next source
  if type(r.imagePath) == "function" then
    local okP, path = pcall(r.imagePath, r)
    if not okP or not path then return nil end
  end

  local art = { source = "vivid_worlds_og", style = style == "followers" and "gbc" or "hgss", r = r }
  function art:tick(clock)
    self.beat = beat(clock)
    self.pose = self.beat == 0 and "walkA" or "walkB"
  end
  function art:height()
    local rr = self.r
    if type(rr.headLift) == "function" then
      local okH, h = pcall(rr.headLift, rr)
      if okH and tonumber(h) then return max(8, h) end
    end
    return CELL
  end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    return self.r:draw(tileX, tileY, camX, camY, facing, self.pose or "walkA")
  end
  return art
end

-- ========================================================================
-- Source: Untamed Tohjo (Gen 1 / 2) -- its GBC atlas, read from its folder
-- ========================================================================

-- one parse of that mod's atlas.json (a flat { "<dex>": { frame, normal,
-- shiny } } object) and one decode of its atlas.png, kept for the session
local tohjo = { tried = false }

local function parseTohjoAtlas(raw)
  local out = {}
  local body = raw:match("^%s*{(.*)}%s*$")
  if not body then return out end
  for key, entry in body:gmatch('"([%w_%-]+)"%s*:%s*(%b{})') do
    local fx, fy = entry:match('"frame"%s*:%s*%[%s*(%d+)%s*,%s*(%d+)')
    if fx then
      local rec = { x = tonumber(fx), y = tonumber(fy), normal = {}, shiny = {} }
      for _, which in ipairs({ "normal", "shiny" }) do
        local list = entry:match('"' .. which .. '"%s*:%s*%[([^%]]*)%]')
        for hex in (list or ""):gmatch('"(#%x%x%x%x%x%x)"') do
          rec[which][#rec[which] + 1] = hex
        end
      end
      out[key] = rec
    end
  end
  return out
end
M._parseTohjoAtlas = parseTohjoAtlas

local function tohjoAtlas()
  if tohjo.tried then return tohjo.atlas, tohjo.image end
  tohjo.tried = true
  local path = M.otherPath("overworldmons")
  if not (path and love and love.filesystem and love.image) then return nil end
  local okR, raw = pcall(love.filesystem.read, path .. "/assets/mon/atlas.json")
  if not okR or type(raw) ~= "string" then return nil end
  local okI, img = pcall(love.image.newImageData, path .. "/assets/mon/atlas.png")
  if not okI or not img then return nil end
  tohjo.atlas, tohjo.image = parseTohjoAtlas(raw), img
  return tohjo.atlas, tohjo.image
end

local function hexUnit(h)
  return tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255,
    tonumber(h:sub(6, 7), 16) / 255
end

-- that mod's own colouring rule: Gold/Silver/Crystal always in colour, Red/
-- Blue/Yellow in colour only in the ADVANCED (redpp) palette mode, otherwise
-- the plain DMG shades the game tints like every other sprite
local function tohjoRecolor()
  if (V.generation or 1) ~= 1 then return true end
  local PaletteFX = engineModule("src.render.PaletteFX")
  return PaletteFX ~= nil and PaletteFX.mode == "redpp"
end

local SHADES = { 0, 85, 170 }
local function nearestShade(v)
  local best, bestD = SHADES[1], math.huge
  for _, s in ipairs(SHADES) do
    local d = math.abs(s - v)
    if d < bestD then best, bestD = s, d end
  end
  return best
end

local tohjoSheets = {}

local function tohjoSheet(dex, shiny)
  local recolor = tohjoRecolor()
  local key = tostring(dex) .. (shiny and "_S" or "") .. (recolor and "" or "_gray")
  local hit = tohjoSheets[key]
  if hit ~= nil then return hit or nil end
  tohjoSheets[key] = false
  local atlas, img = tohjoAtlas()
  local rec = atlas and atlas[tostring(dex)]
  if not (rec and img and love and love.graphics) then return nil end
  local colors = (shiny and #rec.shiny > 0) and rec.shiny or rec.normal
  local lut = nil
  if recolor then
    lut = { [0] = { 0, 0, 0 } }
    if colors[1] then lut[85] = { hexUnit(colors[1]) } end
    if colors[2] then lut[170] = { hexUnit(colors[2]) } end
  end
  local out = love.image.newImageData(CELL, CELL * 6)
  for y = 0, CELL * 6 - 1 do
    for x = 0, CELL - 1 do
      local r, _, _, a = img:getPixel(rec.x + x, rec.y + y)
      if a > 0 then
        local shade = nearestShade(floor(r * 255 + 0.5))
        local c = lut and lut[shade]
        if c then
          out:setPixel(x, y, c[1], c[2], c[3], a)
        else
          local v = shade / 255
          out:setPixel(x, y, v, v, v, a)
        end
      end
    end
  end
  local image = love.graphics.newImage(out)
  if image.setFilter then image:setFilter("nearest", "nearest") end
  local quads = {}
  for f = 0, 5 do quads[f] = love.graphics.newQuad(0, f * CELL, CELL, CELL, CELL, CELL * 6) end
  local sheet = { image = image, quads = quads }
  tohjoSheets[key] = sheet
  return sheet
end

-- the engine's six-frame walker order: down, up, left standing; then walking
local WALK_FRAME = { down = 0, up = 1, left = 2, right = 2 }

local function untamedTohjo(game, mon)
  if not M.find("overworldmons") and not M.otherPath("overworldmons") then return nil end
  local dex = nationalGb(game, mon.species)
  if not dex then return nil end
  local okS, sheet = pcall(tohjoSheet, dex, isShinyGb(mon))
  if not okS or not sheet then return nil end
  local art = { source = "overworldmons", style = "gbc", sheet = sheet, flap = 0 }
  function art:tick(clock) self.flap = beat(clock); self.beat = self.flap end
  function art:height() return 14 end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local f = (WALK_FRAME[facing] or 0) + self.flap * 3
    local q = self.sheet.quads[f]
    local x, y = floor(tileX - camX), floor(tileY - camY)
    love.graphics.setColor(1, 1, 1, 1)
    if facing == "right" then
      love.graphics.draw(self.sheet.image, q, x + CELL, y, 0, -1, 1)
    else
      love.graphics.draw(self.sheet.image, q, x, y)
    end
  end
  return art
end

-- ========================================================================
-- Source: the engine's own party icon (every game; sprite packs carry)
-- ========================================================================

-- a detached, data-only stand-in for the party record the icon path reads:
-- the HP band only paces the icon's hop, so it is pinned to "healthy"
local function iconMon(mon)
  local maxHp = tonumber(mon.maxHp) or tonumber(mon.stats and mon.stats.hp) or 1
  return { species = mon.species, hp = max(1, maxHp), maxHp = max(1, maxHp),
    stats = { hp = max(1, maxHp) }, dvs = mon.dvs, isEgg = false, item = nil,
    personality = mon.personality, otId = mon.otId }
end

local function iconGen1(game, mon)
  local PartyMenu = engineModule("src.ui.PartyMenu")
  if not (PartyMenu and type(PartyMenu.drawIcon) == "function") then return nil end
  local stand = iconMon(mon)
  local art = { source = "icon", style = "icon", beat = 0 }
  function art:tick(clock) self.beat = beat(clock) end
  function art:height() return CELL * M.ICON_SCALE - 4 end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local s = M.ICON_SCALE
    local G = love.graphics
    local x, y = floor(tileX - camX), floor(tileY - camY)
    -- grown about the feet: the icon's bottom centre on the tile's
    G.push()
    G.translate(x + CELL / 2, y + CELL)
    if facing == "right" then G.scale(-s, s) else G.scale(s, s) end
    G.translate(-CELL / 2, -CELL)
    -- its two frames on the shared beat (not the party menu's own hop clock)
    PartyMenu.drawIcon(game, stand, 0, 0, false, 0, self.beat == 1)
    G.pop()
  end
  return art
end

local function iconGen2(game, mon)
  local PartyMenu = engineModule("src.ui.gen2.PartyMenu")
  if not (PartyMenu and type(PartyMenu.drawIcon) == "function") then return nil end
  local data = game and game.data or {}
  if not data.gen2Icons then return nil end
  -- a light stand-in instance: only what PartyMenu:drawIcon reads
  local stub = setmetatable({ game = game, icons = data.gen2Icons, palettes = data.gen2Palettes,
    iconCache = {}, clock = 0 }, { __index = PartyMenu })
  local stand = iconMon(mon)
  local steps = 1
  if type(PartyMenu.iconFrameSteps) == "function" then
    local okF, n = pcall(PartyMenu.iconFrameSteps, stand)
    if okF and tonumber(n) and n > 0 then steps = n end
  end
  local art = { source = "icon", style = "icon", stub = stub, beat = 0 }
  -- its two frames on the shared beat (PartyMenu:iconFrame is
  -- floor(clock / steps) % 2, so the clock is set to land on the beat's frame)
  function art:tick(clock)
    self.beat = beat(clock)
    self.stub.clock = self.beat * steps
  end
  function art:height() return CELL * M.ICON_SCALE - 4 end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local s = M.ICON_SCALE
    local G = love.graphics
    G.push()
    G.translate(floor(tileX - (camX or 0)) + CELL / 2, floor(tileY - (camY or 0)) + CELL)
    if facing == "right" then G.scale(-s, s) else G.scale(s, s) end
    G.translate(-CELL / 2, -CELL)
    self.stub:drawIcon(stand, 0, 0)
    G.pop()
  end
  return art
end

local function iconGen3(game, mon)
  local P = gen3Pokemon()
  if not (P and type(P.icon) == "function") then return nil end
  local species = speciesGen3(mon)
  if not species then return nil end
  local ok, entry = pcall(P.icon, species)
  if not ok or type(entry) ~= "table" or not entry.image then return nil end
  local w = tonumber(entry.w) or 32
  local h = tonumber(entry.h) or 32
  local art = { source = "icon", style = "icon", entry = entry, w = w, h = h, flap = 0 }
  function art:tick(clock) self.flap = beat(clock); self.beat = self.flap end
  function art:height() return max(8, self.h - 6) end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local e = self.entry
    local q = type(e.quads) == "table" and (e.quads[self.flap] or e.quads[0]) or nil
    local x = floor(tileX - camX) + CELL / 2 - self.w / 2
    local y = floor(tileY - camY) + CELL - self.h
    local G = love.graphics
    G.setColor(1, 1, 1, 1)
    local sx, ox = 1, 0
    if facing == "right" then sx, ox = -1, self.w end
    if q then G.draw(e.image, q, x + ox, y, 0, sx, 1) else G.draw(e.image, x + ox, y, 0, sx, 1) end
  end
  return art
end

-- ------- resolution -----------------------------------------------------------

M.ORDER = {
  [1] = { vividWorldsOg, untamedTohjo, iconGen1 },
  [2] = { vividWorldsOg, untamedTohjo, iconGen2 },
  [3] = { wildsOfHoenn, untamedAdvanced, iconGen3 },
}
M.SOURCES = { wildsOfHoenn = wildsOfHoenn, untamedAdvanced = untamedAdvanced,
  vividWorldsOg = vividWorldsOg, untamedTohjo = untamedTohjo,
  iconGen1 = iconGen1, iconGen2 = iconGen2, iconGen3 = iconGen3 }

-- The art for `mon` on this generation, starting after source `skip` (the
-- index of a source that failed mid-flight), or nil when nothing draws it.
-- Returns art, index.
function M.resolve(gen, game, mon, skip)
  if type(mon) ~= "table" then return nil end
  local list = M.ORDER[gen] or M.ORDER[1]
  for i = (skip or 0) + 1, #list do
    local ok, art = pcall(list[i], game, mon)
    if ok and type(art) == "table" then
      art.index = i
      return art, i
    elseif not ok then
      V.warnOnce("mount.source." .. i, art)
    end
  end
  return nil
end

-- ------- shared geometry ----------------------------------------------------

M.SEAT_FRACTION = 0.65   -- a seat this far up the art from its feet (no seat data)
M.SINK = 5               -- rows of the rider sunk into the mount's back

-- How the rider sits on art at mount scale `s` (0..1, the takeoff grow):
-- returns the rider's horizontal shift from the tile and how far the seat is
-- above the mount's feet (px). Pure.
function M.seatOf(height, seatX, seatY, s)
  s = s or 1
  if seatX and seatY then
    return floor((seatX - CELL / 2) * s + 0.5), (CELL - seatY) * s
  end
  return 0, height * M.SEAT_FRACTION * s
end

return M
