-- FLIGHT beside the real mods it is built to work with, booted together
-- through the engine's modkit loader on each generation: load errors, Free
-- Roam's install warnings, the party-menu hook order against QoL Comp, and
-- the mount art resolved through each follower mod's REAL exports.
--   luajit mods/Free-Roam/tests/flight_compat.lua
-- Run from the engine repo root with Free Roam at mods/Free-Roam and the
-- companions linked (or copied) under mods/ as: wilds_of_hoenn,
-- vivid_worlds_og, overworldmons (Untamed Tohjo), qol_comp, emerald_lens,
-- GameShark.
package.path = "./?.lua;./?/init.lua;mods/Free-Roam/tests/?.lua;" .. package.path
love = love or require("tests.love_stub")
local Sdk = require("tests.modkit.sdk")
local H = require("flight_common")
local check = H.check
-- the version the manifest says (main.lua's exports.version must match it)
local MANIFEST_VERSION = (function()
  local f = io.open("mods/Free-Roam/manifest.json", "r")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  return text:match('"version"%s*:%s*"([^"]+)"') or "?"
end)()

local SETS = {
  [1] = { "mods/Free-Roam", "mods/vivid_worlds_og", "mods/qol_comp", "mods/emerald_lens", "mods/GameShark" },
  [2] = { "mods/Free-Roam", "mods/overworldmons", "mods/qol_comp", "mods/emerald_lens", "mods/GameShark" },
  [3] = { "mods/Free-Roam", "mods/wilds_of_hoenn", "mods/qol_comp", "mods/emerald_lens", "mods/GameShark" },
}

for gen = 1, 3 do
  local opts = { generation = gen }
  local GameVersion = require("src.core.GameVersion")
  if gen == 3 then
    opts.data = Sdk.gen3Data()
    pcall(GameVersion.set, "firered")    -- a real Gen 3 layout, as Wilds of Hoenn requires
  end
  local ok, r = pcall(Sdk.loadMods, SETS[gen], opts)
  check(ok, "gen" .. gen .. " boots with its companions", not ok and r or nil)
  if ok then
    local L = r.loader
    local loaded = {}
    for id in pairs(L.mods) do loaded[#loaded + 1] = id end
    table.sort(loaded)
    print(("gen%d loaded: %s"):format(gen, table.concat(loaded, " ")))
    for _, e in ipairs(r.errors or {}) do print("  load note:", e) end
    local ex = L.exports["Free-Roam"]
    check(ex ~= nil and ex.version == MANIFEST_VERSION, "gen" .. gen .. " Free Roam " .. MANIFEST_VERSION .. " up",
      ex and ex.version)
    local I = ex and ex._internal
    for _, w in ipairs((I and I.warnings) or {}) do print("  FREE ROAM WARN", w) end
    check(I and #I.warnings == 0, "gen" .. gen .. " no Free Roam install warnings", I and #I.warnings)
    check(I and I.flight ~= nil, "gen" .. gen .. " FLIGHT installed")

    -- the submenu chain: ours wraps QoL Comp's (so its phantom FLY rows are seen)
    local chain = L.hooks.chains["ui.party.submenu"] or {}
    local mine, qol
    for i, e in ipairs(chain) do
      if e.owner == "Free-Roam" then mine = i end
      if e.owner == "qol_comp" then qol = qol or i end
    end
    check(mine and (not qol or mine < qol), "gen" .. gen .. " FLY row hook runs outside QoL Comp's",
      tostring(mine) .. " vs " .. tostring(qol))
    -- the full chain, run the way the party menu runs it
    if I and I.flight then
      local Runtime = require("src.mods.Runtime")
      local fly = gen == 3 and { label = "FLY", action = "FLY" } or (gen == 2 and { id = "FLY", label = "FLY", fieldMove = true }
        or { label = "FLY", action = "fly" })
      local stats = gen == 3 and { label = "SUMMARY", action = "SUMMARY" } or { label = "STATS", action = "stats", id = "STATS" }
      L.modOptions["Free-Roam"] = L.modOptions["Free-Roam"] or {}
      L.modOptions["Free-Roam"].flight = true
      local okC, rows = pcall(L.hooks.call, L.hooks, "ui.party.submenu", function(_, items) return items end,
        { data = r.data, save = { party = {}, inventory = {} } }, { fly, stats },
        { species = gen == 3 and 18 or "PIDGEOT", moves = {} }, { battle = false })
      check(okC and type(rows) == "table" and rows[1] and rows[1].onSelect ~= nil,
        "gen" .. gen .. " FLY row taken over through the whole hook chain", okC and "" or rows)
      L.modOptions["Free-Roam"].flight = nil
      _ = Runtime
    end

    -- the mount art, through the real follower mod's exports
    local Game = require("src.core.Game")
    local saved = Game.mods
    Game.mods = L
    local Mount = I and I.flight and (function()
      -- the live mount module of this boot (lib/mount, loaded by lib/flight)
      local okM, M = pcall(function() return ex._internal.flight and nil end)
      _ = okM
      return M
    end)()
    _ = Mount
    local find = function(id) return L.exports[id] end
    if gen == 1 then
      local v = find("vivid_worlds_og")
      check(v and v.enginePatch and type(v.enginePatch.nationalFor) == "function", "VWOG exports enginePatch.nationalFor")
      local deps = v and v.enginePatch and v.enginePatch.voxelSheets and v.enginePatch.voxelSheets.deps
      check(deps and type(deps.makeRenderer) == "function", "VWOG exports its renderer factory")
      if deps and deps.makeRenderer then
        local okR, rr = pcall(deps.makeRenderer, 18, false, "pokemmo")
        check(okR and type(rr) == "table" and type(rr.draw) == "function" and type(rr.headLift) == "function"
          and type(rr.imagePath) == "function", "VWOG renderer: draw / headLift / imagePath", okR and "" or rr)
      end
      local schema = L.optionSchemas.vivid_worlds_og or {}
      local has = false
      for _, row in ipairs(schema) do if row.key == "sprite_style" then has = true end end
      check(has, "VWOG's sprite_style option is where FLIGHT reads it")
    elseif gen == 2 then
      local path = L.mods.overworldmons and L.mods.overworldmons.path
      check(type(path) == "string", "Untamed Tohjo's folder found by id", path)
      if path then
        local raw = love.filesystem and love.filesystem.read and love.filesystem.read(path .. "/assets/mon/atlas.json")
        local fh = raw == nil and io.open(path .. "/assets/mon/atlas.json") or nil
        if fh then raw = fh:read("*a"); fh:close() end
        check(type(raw) == "string" and #raw > 1000, "Untamed Tohjo's atlas readable at <path>/assets/mon/atlas.json")
      end
    else
      local woh = find("wilds_of_hoenn")
      local fm = woh and woh.flyMount
      check(type(fm) == "table", "WoH exports flyMount")
      local cls = fm and getmetatable(fm)
      check(cls and type(cls.new) == "function" and type(cls._renderer) == "function"
        and type(cls.seatOffset) == "function", "WoH FlyMount class: new / _renderer / seatOffset")
      if cls and cls.new then
        local mon = { species = 18, personality = 1, otId = 2, otSecretId = 3, isEgg = false }
        local mine = cls.new(fm.mod, { knows = function() return true end, partyMons = function() return { mon } end })
        mine.chosen = mon
        local okR, rr = pcall(mine._renderer, mine)
        print("  WoH real renderer:", okR, type(rr), okR and type(rr) == "table" and (rr.isPmd and "pmd" or "hgss") or rr,
          "key", tostring(mine.key))
        check(okR, "WoH real _renderer runs for the chosen Pokemon", not okR and rr or nil)
        if okR and type(rr) == "table" then
          check(type(rr.draw) == "function", "WoH renderer draws")
          local okH, h = pcall(rr.headLift, rr)
          check(okH, "WoH renderer headLift", h)
        end
      end
    end
    -- Flight's own resolver and a draw, against the real exports
    local Mount = I and I.flight and I.flight.Mount
    if Mount and gen ~= 2 then
      H.recordGraphics()
      local mon = gen == 3 and { species = 18, personality = 1, otId = 2, otSecretId = 3 }
        or { species = "PIDGEOT", dvs = { atk = 1, def = 1, spd = 1, spc = 1 } }
      local art = Mount.resolve(gen, { data = r.data }, mon)
      local want = gen == 3 and "wilds_of_hoenn" or "vivid_worlds_og"
      if gen == 1 then
        -- this checkout of Vivid Worlds OG carries no species sheets (they
        -- install separately): with no art for the species, the icon carries
        local v = find("vivid_worlds_og")
        local rr = v.enginePatch.voxelSheets.deps.makeRenderer(18, false, "pokemmo")
        if rr:imagePath() == nil then want = "icon" end
      end
      check(art and art.source == want, "gen" .. gen .. " mount art from " .. want, art and art.source)
      if art then
        local okT, eT = pcall(art.tick, art, 7)
        check(okT, "gen" .. gen .. " art ticks", eT)
        local okH, h = pcall(art.height, art, "left")
        check(okH and type(h) == "number" and h >= 8, "gen" .. gen .. " art height", tostring(h))
        local okS, sx, sy = pcall(art.seat, art, "left")
        check(okS, "gen" .. gen .. " art seat", sx)
        print("  " .. want .. " seat (left):", tostring(sx), tostring(sy), "height", tostring(h), "style", art.style)
        local okD, eD = pcall(art.draw, art, 160, 160, 100, 100, "left")
        check(okD, "gen" .. gen .. " art draws", eD)
      end
      if gen == 3 then
        -- any Pokemon that knows FLY flies as itself: a cheat's Mewtwo, and
        -- the ones Wilds of Hoenn's own Fly hands to its stand-in Pidgeot
        -- (its noFlight list: Doduo ...), on its own walk art
        for _, sp in ipairs({ 150, 84 }) do
          local a = Mount.resolve(3, { data = r.data }, { species = sp, personality = 1, otId = 2, otSecretId = 3 })
          -- (this checkout of Wilds of Hoenn may carry no sheet for it: then
          -- never its stand-in Pidgeot, the next source draws it)
          check(a == nil or a.source ~= "wilds_of_hoenn" or (a.fm and tonumber(a.fm.key) == sp),
            "gen3 #" .. sp .. " (FLY by a cheat) flies as itself, never a stand-in",
            a and (a.source .. " key " .. tostring(a.fm and a.fm.key)))
        end
        local woh = find("wilds_of_hoenn")
        local cls = getmetatable(woh.flyMount)
        local cfg
        for i = 1, 64 do
          local name, value = debug.getupvalue(cls._renderer, i)
          if not name then break end
          if name == "Config" then cfg = value end
        end
        check(cfg and cfg.FLY_MOUNT and type(cfg.FLY_MOUNT.noFlight) == "table" and cfg.FLY_MOUNT.noFlight[84] == true,
          "gen3 Wilds of Hoenn's own Fly keeps its list untouched")
        -- its followers' walk cycle in the air (HG/SS): walkA, stand, walkB, stand
        local a = Mount.resolve(3, { data = r.data }, { species = 150, personality = 1, otId = 2, otSecretId = 3 })
        if a and a.style == "hgss" then
          local seq, prev = {}, nil
          for c = 0, math.ceil(Mount.FLAP_TICKS * 4) do
            a:tick(c)
            if a.pose ~= prev then seq[#seq + 1] = a.pose; prev = a.pose end
          end
          check(table.concat(seq, ",") == "walkA,stand,walkB,stand,walkA", "gen3 HG/SS mount walks its followers' cycle",
            table.concat(seq, ","))
        elseif a then
          local okT = pcall(a.tick, a, 1)
          check(okT and a.r.anim == "walk", "gen3 PMD mount in its followers' walk animation", a.r.anim)
        end
      end
    end
    Game.mods = saved
    r.release()
  end
end

H.report("flight_compat")
