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
--                                        frame shows; art.beats > 2 for more
--                                        frames, 0 always the rest frame) when
--                                        its frames follow the shared beat --
--                                        the ride bobs on it, so mount and
--                                        rider move as one; nil for art that
--                                        animates itself (PMD)
--   art:height(facing)                   px its art reaches above its feet
--   art:seat(facing)                     exact rider seat (x from the tile's
--                                        left, y from its top), or nil
--   art:draw(tileX, tileY, camX, camY, facing)
--                                        draw it standing on tile (tileX, tileY)
--                                        exactly like a follower on that tile
-- HeartGold and SoulSilver have a list of their own (lib/mount_ds).
--
-- Every source is pcall-guarded: a source that fails is skipped, and a draw
-- that throws drops the mount to the next source for the rest of the flight.

local V = ...

local M = {}

local floor, max, min = math.floor, math.max, math.min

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
  if V.generation == 4 then
    local arm = V.flightArm
    L = arm and arm.state and arm.state.game and arm.state.game.mods or nil
  end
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

-- a mod the loader actually runs (enabled, loaded), by id
function M.modLoaded(id)
  local L = loader()
  for _, rec in ipairs(L and type(L.loaded) == "table" and L.loaded or {}) do
    local man = type(rec) == "table" and rec.manifest or nil
    if type(man) == "table" and man.id == id then return true end
  end
  return false
end

-- Emerald Lens's SURF row for this game's family ("gb1" Red / Blue /
-- Yellow, "gb2" Gold / Silver / Crystal, "frlg", "rse"): the ridden
-- Pokemon kit picked there, or nil when it's OFF (the look's blob or the
-- game's surf sprite) or Emerald Lens isn't running. A kit counts only
-- where Emerald Lens itself would use it: its folder has art for that
-- family (assets/surfmons/<kit>/<art>/surfBlob.png), as its own list reads.
local LENS = "emerald_lens"
local LENS_SUFFIX = { gb1 = "Gb1", gb2 = "Gb2", frlg = "Frlg", rse = "Rse" }
local LENS_ART = { gb1 = { "frlg", "rse" }, gb2 = { "rse", "frlg" }, frlg = { "frlg" }, rse = { "rse" } }
function M.lensSurfKit(family)
  local suffix = LENS_SUFFIX[family]
  if not suffix or not M.modLoaded(LENS) then return nil end
  local kit = M.otherOption(LENS, "surf" .. suffix, nil)
  if type(kit) ~= "string" or kit == "" or kit == "__off" or kit == "_" or kit:find("[/\\]") or kit:find("%.%.") then
    return nil
  end
  local base = M.otherPath(LENS)
  local fs = love and love.filesystem
  if not (base and fs and type(fs.getInfo) == "function") then return kit end
  for _, art in ipairs(LENS_ART[family]) do
    local ok, info = pcall(fs.getInfo, base .. "/assets/surfmons/" .. kit .. "/" .. art .. "/surfBlob.png")
    if ok and info then return kit end
  end
  return nil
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

local function defGb(game, species)
  local data = game and game.data
  return data and type(data.pokemon) == "table" and data.pokemon[species] or nil
end

local function nationalGb(game, species)
  local n = tonumber(species)
  if n then return n end
  local def = defGb(game, species)
  -- (National Dex's alternate forms carry a number of their own, 20000+:
  -- the Pokemon is its base species)
  return def and tonumber(def.baseDex or def.dex) or nil
end

local function gen3Pokemon() return engineModule("src.core.game3.pokemon") end

local function speciesGen3(mon)
  if V.generation == 4 then return tonumber(mon and mon.species) end   -- (HeartGold and SoulSilver: lib/mount_ds)
  local P = gen3Pokemon()
  if P and type(P.speciesOf) == "function" then
    local ok, s = pcall(P.speciesOf, mon)
    if ok and tonumber(s) then return tonumber(s) end
  end
  return tonumber(mon and mon.species)
end

-- ------- which sheet a Pokemon draws ----------------------------------------

-- The follower mods name a sheet by the national dex number, and an alternate
-- form's (National Dex: Alolan, Galarian, Rotom-Heat ...) by "%03d-<form>".
-- They fall back to the base species' sheet themselves where a form has none.
local function formKey(base, form)
  base = tonumber(base)
  if not (base and type(form) == "string" and form ~= "") then return nil end
  return string.format("%03d-%s", base, form:lower())
end

local function formRowGen3(slot)
  local found = M.find("national_dex_gen3")
  local api = found and found.exports
  if not (api and type(api.idOfSlot) == "function" and type(api.listForms) == "function") then return nil end
  local okI, id = pcall(api.idOfSlot, slot)
  if not (okI and id) then return nil end
  local okL, list = pcall(api.listForms)
  if not (okL and type(list) == "table") then return nil end
  for _, row in ipairs(list) do
    if type(row) == "table" and row.id == id then return row end
  end
  return nil
end

--- The sheet key for `mon`: a form key for an alternate form, else its
--- national dex number. `EP` (optional, a follower mod's engine patch) names
--- an Unown's letter on the Game Boy games.
function M.artKey(gen, game, mon, EP)
  if type(mon) ~= "table" then return nil end
  if gen == 3 then
    local s = speciesGen3(mon)
    if not s then return nil end
    local row = formRowGen3(s)
    return (row and formKey(row.baseDex or row.dex, row.form)) or M.national(gen, game, mon)
  end
  local def = defGb(game, mon.species)
  local key = def and formKey(def.baseDex, def.form)
  if key then return key end
  local n = nationalGb(game, mon.species)
  if n == 201 and EP and type(EP.unownLetter) == "function" then
    local ok, letter = pcall(EP.unownLetter, mon.species, mon.dvs)
    if ok and tonumber(letter) and letter >= 2 and letter <= 26 then
      return formKey(201, string.char(96 + letter))
    end
  end
  return n
end

-- ------- the walker-pose helper shared by sheet sources ---------------------

-- a wing beat: 0 or 1, alternating every FLAP_TICKS frames (10.5: beats of
-- 10 and 11 frames in turn, 5% slower than 10 on average)
local function beat(clock) return floor((clock or 0) / M.FLAP_TICKS) % 2 end

-- The walk cycle the follower mods walk their Pokemon with (Vivid Worlds
-- OG's and Wilds of Hoenn's lib/follower_adapter, the engine's own walker
-- step on Gen 1 / 2): one foot's walk frame, stand, the other foot's, stand,
-- each held a FLAP_TICKS -- so the bob (every frame but the stand) keeps its
-- pace. Two frames only (walkA, walkB) never reach the stand, and on a GBC
-- sheet facing up or down walkB is walkA mirrored: a flier's wings stood
-- still. Beats: the stand 0, each foot its own (1, 2), so each is measured.
local WALK_CYCLE = { "walkA", "stand", "walkB", "stand" }
local WALK_BEAT = { 1, 0, 2, 0 }
local function walkStep(clock)
  local i = floor((clock or 0) / M.FLAP_TICKS) % 4 + 1
  return WALK_CYCLE[i], WALK_BEAT[i]
end
M.walkStep = walkStep

-- The art a follower mod has for the air or the water. An HG/SS or GBC
-- renderer (Vivid Worlds OG's, Wilds of Hoenn's, any renderer with a
-- `presentation` and an `imagePath`) is asked for each presentation in turn,
-- and counts only when the sheet it resolves to really is that one (these
-- renderers fall back to the land sheet when a species has no other): its
-- own art, by what is installed, never by a list of species -- so a dex
-- mod's new Pokemon, or another sprite pack, carries through.
-- (an HG/SS or GBC "levitates" sheet is NOT flight art: it is the follower
-- hovering over WATER, cut at the waterline -- so a flight never asks for it;
-- only PMD art has true flight frames, its "fly" animation)
M.FLY_ART = {}
M.SURF_ART = { "swimming", "levitates" }   -- on water: its swim sheet, else its hovering one
local function presentationArt(rr, wants)
  if type(rr) ~= "table" or type(rr.imagePath) ~= "function" then return nil end
  for _, pres in ipairs(wants) do
    rr.presentation = pres
    local ok, path = pcall(rr.imagePath, rr)
    if ok and type(path) == "string" and path:find("/" .. pres .. "/", 1, true) then return pres end
  end
  rr.presentation = "land"
  return nil
end
M._presentationArt = presentationArt

-- (1.3.2) the size gen3-hd-sprites draws a follower mod's renderer at,
-- against its sheet (its Species Sizes factor; 1 without it): PMD art says
-- so itself (hdScale), HG/SS art by its drawn width over its frame's
local function rendererScale(rr)
  if type(rr) ~= "table" then return 1 end
  if type(rr.hdScale) == "function" then
    local ok, k = pcall(rr.hdScale, rr)
    if ok and tonumber(k) and k > 0 then return r2(k) end
  end
  if type(rr.visualWidth) == "function" and type(rr.frameWidth) == "function" then
    local okV, vw = pcall(rr.visualWidth, rr)
    local okF, fw = pcall(rr.frameWidth, rr)
    if okV and okF and tonumber(vw) and tonumber(fw) and fw > 0 then return r2(vw / fw) end
  end
  return 1
end
M.rendererScale = rendererScale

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
  local theirs = mon
  if V.generation == 4 then
    -- (HeartGold and SoulSilver: that mod reads a Pokemon through a stand-in of its own)
    local _, _, standIn = V.require("wilds_ds").record(mon)
    theirs = standIn or mon
  end
  local mine = cls.new(flyMount.mod, {
    knows = function() return true end,
    partyMons = function() return { theirs } end,
  })
  mine.chosen = theirs
  -- (...and there every Pokemon is asked for as itself at once, no Pidgeot for a Doduo)
  local cannot = cls.cannotFly
  if V.generation == 4 then cls.cannotFly = function() return false end end
  local ok, r = pcall(mine._renderer, mine)
  cls.cannotFly = cannot
  if not ok or type(r) ~= "table" or type(r.draw) ~= "function" then return nil end
  -- Wilds of Hoenn's own Fly hands a Pokemon with no flying art (its
  -- Config.FLY_MOUNT.noFlight list: Doduo, Delibird ...) to a stand-in
  -- Pidgeot. Here the Pokemon walks the air on its own walk art, so any
  -- Pokemon that knows FLY -- a cheat's Mewtwo, a Doduo -- is drawn as
  -- itself: its renderer made by Wilds of Hoenn's own renderer factory, the
  -- one its wild Pokemon are drawn with (SpawnManager:refreshSpriteStyle,
  -- run on a one-entity stand-in so nothing of the mod's own changes)
  if V.generation == 4 and not r.isPmd and type(r.imagePath) == "function" then
    -- (no sheet for it at all: the game's own stand-in, not nobody)
    local okP, path = pcall(r.imagePath, r)
    if not (okP and path) then return nil end
  end
  local species = speciesGen3(mon)
  if V.generation ~= 4 and tonumber(mine.key) == 18 and species ~= 18 then
    r = nil
    local EP = found.exports.enginePatch
    local sm = found.exports.spawnManager
    local smCls = type(sm) == "table" and getmetatable(sm) or nil
    smCls = type(smCls) == "table" and (type(smCls.__index) == "table" and smCls.__index or smCls) or nil
    local okK, key = false, nil
    if type(EP) == "table" and type(EP.nationalFor) == "function" then okK, key = pcall(EP.nationalFor, species) end
    if okK and key then key = M.artKey(3, game, mon) or key end
    if okK and key and smCls and type(smCls.refreshSpriteStyle) == "function" then
      local shiny = false
      if V.generation == 4 then
        local arm = V.flightArm
        shiny = arm ~= nil and arm.shiny ~= nil and arm.shiny(mon) or false
      elseif type(EP.isShiny) == "function" and mon.personality ~= nil then
        local okS, sh = pcall(EP.isShiny, mon.personality, tonumber(mon.otId), tonumber(mon.otSecretId))
        shiny = okS and sh == true
      end
      local one = { renderer = {}, dex = key, shiny = shiny, terrain = "land" }
      local standIn = setmetatable({ mod = flyMount.mod, entities = { one }, underwater = false },
        { __index = smCls })
      local okF = pcall(smCls.refreshSpriteStyle, standIn)
      local fresh = okF and one.renderer or nil
      if type(fresh) == "table" and type(fresh.draw) == "function" then
        -- art installed for it? (an HG/SS sheet path, or PMD sheet info)
        local has = fresh.isPmd and fresh.info ~= nil
        if not fresh.isPmd and type(fresh.imagePath) == "function" then
          local okP, path = pcall(fresh.imagePath, fresh)
          has = okP and path ~= nil
        end
        if has then
          fresh.clock = 0
          r = fresh
          mine.renderer, mine.key = fresh, key
        end
      end
    end
    -- no art of its own at all: the next source draws THIS Pokemon instead
    if not r then return nil end
  end

  local art = { source = "wilds_of_hoenn", style = r.isPmd and "pmd" or "hgss", r = r, fm = mine,
    beats = 3, presentation = "land", pmdAnim = "walk", pmdSwim = false, water = false }
  local POSE_A = "walkA"

  -- (1.6.0) In Papermon's 3D field Wilds of Hoenn draws its art at its own
  -- size and hands the Species Sizes factor over beside it (drawSize), but
  -- only while something asks: asked nothing, it goes back to a capped size
  -- of another kind. In the air nothing but this ride may be asking, so it
  -- asks every time, and grows itself by the answer, about its feet: the
  -- same size as the mod's own followers there. 1 anywhere else.
  local function panel(facing)
    local D, rr = V.depth, r
    if V.generation == 4 then
      -- (the size its Species Sizes gives the partner there: 1 with High Res Models off)
      local okP, by = pcall(rr.panelFactor, rr)
      return okP and tonumber(by) or 1
    end
    if not (D and D.state.capturing and type(rr.drawSize) == "function") then return 1 end
    local okD, _, h, k = pcall(rr.drawSize, rr, facing)
    k = okD and tonumber(k) or 1
    if k > 1 and tonumber(h) then k = max(1, min(k, M.PANEL_TOP / h)) end
    return k
  end

  -- what it rides as: "fly" its flying art where it has one (PMD its "fly"
  -- animation; HG/SS its hovering sheet), else its walk; "surf" its own
  -- water art (PMD cut at its waterline, as its followers swim; HG/SS its
  -- swimming sheet, else its hovering one), else its walk
  function art:mode(m)
    local rr = self.r
    self.water = false
    if rr.isPmd then
      local info = type(rr.info) == "table" and rr.info or {}
      self.pmdAnim = (m == "fly" and info.fly) and "fly" or "walk"
      local okC, can = false, false
      if m == "surf" and type(rr.canSwim) == "function" then okC, can = pcall(rr.canSwim, rr) end
      self.pmdSwim = okC and can == true
      self.water = self.pmdSwim
    else
      local got = nil
      if m == "fly" then got = presentationArt(rr, M.FLY_ART)
      elseif m == "surf" then got = presentationArt(rr, M.SURF_ART) end
      self.presentation = got or "land"
      self.water = m == "surf" and got ~= nil
    end
  end

  -- its followers' own walk: HG/SS on the walk cycle above, PMD its walk
  -- (or fly) animation (PMD art animates itself and does not bob)
  function art:tick(clock)
    local rr = self.r
    if rr.isPmd then
      rr.swimming = self.pmdSwim
      if type(rr.advanceAs) == "function" then rr:advanceAs(self.pmdAnim, 1, "walk") end
      self.beat = nil
    else
      rr.presentation = self.presentation
      self.pose, self.beat = walkStep(clock)
    end
  end

  function art:height(facing)
    local rr = self.r
    local k = panel(facing or "down")
    local okH, h
    if rr.isPmd then
      okH, h = pcall(rr.headLift, rr, { self.pmdAnim, "walk" })
    elseif type(rr.headLift) == "function" then
      okH, h = pcall(rr.headLift, rr)
    end
    h = okH and tonumber(h) or nil
    return h and max(8, h * k) or CELL
  end

  -- its own seat data: HG/SS art facing left (mirrored for right)
  function art:seat(facing)
    local rr = self.r
    if rr.isPmd or type(self.fm.seatOffset) ~= "function" then return nil end
    if facing ~= "left" and facing ~= "right" then return nil end
    -- the seat of the first wing frame, every frame: the beat moves mount
    -- and rider together, never one against the other
    self.fm.pose = POSE_A
    local k = panel(facing)
    local okS, sx, sy = pcall(self.fm.seatOffset, self.fm, rr, 1, "left")
    if not (okS and tonumber(sx) and tonumber(sy)) then return nil end
    if facing == "right" then sx = CELL - sx end
    if k ~= 1 then sx, sy = CELL / 2 + (sx - CELL / 2) * k, CELL + (sy - CELL) * k end
    return sx, sy
  end

  -- (1.6.0) facing right it is its left side in a mirror, whatever the art
  -- (PMD sheets draw their right side apart, in another beat or shape): the
  -- same Pokemon, and you on the same spot of it, both ways
  function art:draw(tileX, tileY, camX, camY, facing)
    local rr = self.r
    local k = panel(facing)
    local flip = rr.isPmd and facing == "right"
    if flip then facing = "left" end
    local D = V.depth and V.depth.state
    -- (grown here by the Species Sizes factor: F.asDrawn must not again)
    local sized = D and D.capturing and type(rr.drawSize) == "function"
    if k == 1 and not flip and not sized then
      return rr:draw(tileX, tileY, camX, camY, facing, self.pose or "stand")
    end
    local G = love.graphics
    local fx, fy = tileX - camX + CELL / 2, tileY - camY + CELL
    G.push()
    G.translate(fx, fy)
    G.scale(flip and -k or k, k)
    G.translate(-fx, -fy)
    local was = D and D.sized
    if sized then D.sized = true end
    local ok, err = pcall(rr.draw, rr, tileX, tileY, camX, camY, facing, self.pose or "stand")
    if sized then D.sized = was end
    G.pop()
    if not ok then error(err, 0) end
  end
  function art:hdScale() return rendererScale(self.r) end
  function art:size() return panel("down") end

  -- (1.3.2) PMD art animates itself: how many frames its walk (or fly) has
  -- and which one shows now (0-based), so the rider can follow each; and a
  -- way to show any one of them for measuring, its clock put back after
  local function pmdEntry(self)
    local rr = self.r
    if not rr.isPmd or type(rr.info) ~= "table" then return nil end
    local anim = (rr.info[self.pmdAnim] and self.pmdAnim) or (rr.info.walk and "walk") or rr.anim
    local entry = rr.info[anim]
    if type(entry) ~= "table" or type(entry.durations) ~= "table" or #entry.durations == 0 then return nil end
    return entry, anim
  end
  function art:frameInfo()
    local entry = pmdEntry(self)
    if not entry then return nil end
    local rr = self.r
    local at = type(rr.frameAt) == "function" and rr.frameAt(entry.durations, rr.clock) or 0
    return #entry.durations, at
  end
  function art:showFrame(c)
    local rr = self.r
    local entry = pmdEntry(self)
    if not entry then error("no PMD frames", 0) end
    local t = 0
    for i = 1, c do t = t + (tonumber(entry.durations[i]) or 0) end
    -- (its next tick, advanceAs, adds one)
    -- (the very animation its tick plays: advanceAs restarts any other)
    rr.anim = (rr.info[self.pmdAnim] and self.pmdAnim) or (rr.info.walk and "walk") or rr.anim
    rr.clock = t - 1
  end
  function art:clockState() return { self.r.anim, self.r.clock } end
  function art:restoreClock(st)
    if type(st) == "table" then self.r.anim, self.r.clock = st[1], st[2] end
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

  -- its follower's own walk: its "go" animation (sAnimTable_Following:
  -- stand, walk, walk, stand, read from its own tables), timed so each half
  -- lasts a FLAP_TICKS -- the bob rides its walk frame
  local Fo = E.Follower
  local goAnims = type(Fo) == "table" and type(Fo.ANIMS) == "table" and type(Fo.animFrame) == "function"
    and Fo.ANIMS[asym] and Fo.ANIMS[asym].go or nil
  if type(goAnims) ~= "table" or type(goAnims.down) ~= "table" then goAnims = nil end
  art.t = 0
  function art:tick(clock)
    if goAnims then
      self.t = floor((clock or 0) * 12 / M.FLAP_TICKS)
      local f = Fo.animFrame(goAnims.down, self.t)
      self.beat = (f == goAnims.down[1]) and 0 or 1
    else
      self.beat = beat(clock)
    end
    self.flap = self.beat
  end
  function art:height() return max(8, self.fh - 2) end
  function art:seat() return nil end

  function art:draw(tileX, tileY, camX, camY, facing)
    local f, flip
    local anim = goAnims and goAnims[facing]
    if anim then
      f, flip = Fo.animFrame(anim, self.t)
    else
      f, flip = UA_FACE[facing] or 0, false
      if facing == "right" then
        if self.asym then f = 6 else flip = true end
      end
      -- the walk frame on the walk beat: its legs (or wings) move in the air
      f = f + self.flap
    end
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
  local okN, nat = pcall(EP.nationalFor, mon.species)
  if not okN or not nat then return nil end
  local key = M.artKey(V.generation or 1, game, mon, EP) or nat
  local style = M.otherOption("vivid_worlds_og", "sprite_style", "pokemmo")
  local okR, r = pcall(make, key, isShinyGb(mon), style)
  if not okR or type(r) ~= "table" or type(r.draw) ~= "function" then return nil end
  -- no sheet installed for this species: the next source
  local sheet = nil
  if type(r.imagePath) == "function" then
    local okP, path = pcall(r.imagePath, r)
    if not okP or not path then return nil end
    sheet = path
  end
  -- (its GBC style takes the HG/SS sheet for a species it has no GBC art of:
  -- what is drawn is what is seated)
  local gbc = style == "followers"
  if gbc and type(sheet) == "string" then gbc = sheet:find("/gsc/", 1, true) ~= nil end

  -- its followers' own walk cycle (lib/follower_adapter), see walkStep
  local art = { source = "vivid_worlds_og", style = gbc and "gbc" or "hgss", r = r,
    beats = 3, presentation = "land", water = false }
  -- "fly": its hovering sheet where it has one; "surf": its swimming sheet,
  -- else its hovering one (as its followers on water); else its walk
  function art:mode(m)
    local got = nil
    if m == "fly" then got = presentationArt(self.r, M.FLY_ART)
    elseif m == "surf" then got = presentationArt(self.r, M.SURF_ART) end
    self.presentation = got or "land"
    self.water = m == "surf" and got ~= nil
  end
  function art:tick(clock)
    self.r.presentation = self.presentation
    self.pose, self.beat = walkStep(clock)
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
    return self.r:draw(tileX, tileY, camX, camY, facing, self.pose or "stand")
  end
  function art:hdScale() return rendererScale(self.r) end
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
  return M._tohjoArt(sheet)
end

-- the art handle on one built Untamed Tohjo sheet (split out for tests)
function M._tohjoArt(sheet)
  -- the engine's own walker step, as its follower walks (SpriteRenderer
  -- pose): walk, stand, the walk frame mirrored facing up or down (the
  -- other foot), stand -- on the walk cycle above
  local art = { source = "overworldmons", style = "gbc", sheet = sheet, beats = 3 }
  function art:tick(clock) self.pose, self.beat = walkStep(clock) end
  function art:height() return 14 end
  function art:seat() return nil end
  function art:draw(tileX, tileY, camX, camY, facing)
    local walking = (self.beat or 0) ~= 0
    local f = (WALK_FRAME[facing] or 0) + (walking and 3 or 0)
    local q = self.sheet.quads[f]
    local x, y = floor(tileX - camX), floor(tileY - camY)
    love.graphics.setColor(1, 1, 1, 1)
    local mirror = facing == "right"
      or ((facing == "down" or facing == "up") and self.beat == 2)
    if mirror then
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

-- the National Dex number of `mon` on generation `gen`, or nil
function M.national(gen, game, mon)
  if type(mon) ~= "table" then return nil end
  if V.generation == 4 then
    local arm = V.flightArm
    return arm and arm.national and arm.national(mon) or tonumber(mon.species)
  end
  if gen ~= 3 then return nationalGb(game, mon.species) end
  local P, s = gen3Pokemon(), speciesGen3(mon)
  if P and type(P.national) == "function" and s then
    local ok, n = pcall(P.national, s)
    if ok and tonumber(n) then return tonumber(n) end
  end
  return s
end

-- ------- resolution -----------------------------------------------------------

-- (1.4.0) only a follower mod's art carries you: riding, FLIGHT and the surf
-- ride need one of the four installed. The party icons (iconGen1..3, kept
-- for reference and tests) no longer stand in.
M.ORDER = {
  [1] = { vividWorldsOg, untamedTohjo },
  [2] = { vividWorldsOg, untamedTohjo },
  [3] = { wildsOfHoenn, untamedAdvanced },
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
      art.dex = art.dex or M.national(gen, game, mon)
      return art, i
    elseif not ok then
      V.warnOnce("mount.source." .. i, art)
    end
  end
  return nil
end

-- ------- shared geometry ----------------------------------------------------

M.PANEL_TOP = 118        -- px: the tallest a ride is drawn in a 3D field (lib/depth's picture of it)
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
