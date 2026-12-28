-- FREE ROAM / depth_gb: FLIGHT and roofs in Papermon's 3D Crystal (1.6.1).
--
-- Papermon 1.13.0 draws Crystal in 3D too, another way than FireRed and
-- LeafGreen (lib/depth): each map is one mesh or two, and people are drawn
-- flat over them, back to front, each at its feet on the street. A building
-- there stands over the whole of its cells, so its roof lies a couple of
-- tiles further south than the flat map draws it: B over the roof you saw
-- found a wall, and the roof the flat map knows was the street behind the
-- house. In the air you were drawn at street level, behind whatever stood
-- south of you, with a shadow of Papermon's own under you besides Free Roam's.
--
-- Measuring the surface, telling its roofs, the climb over what is ahead and
-- the touchdown are lib/depth's. Here is what Crystal's field does its own way:
--   * which meshes to measure, and where the maps beside this one lie
--   * the player (and a follower up on the roof with you) drawn at their
--     height, behind what really is nearer than they are and nothing else
--   * one shadow under a flight: on the surface below it, where B puts you
--
-- Papermon is no dependency: without it, or with it off (F7), nothing here
-- runs. Nothing of its own is changed; any failure leaves its own picture.

local V = ...
local D = V.require("depth")
local S = D.state

local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt

local M = {}

-- its view, until read off a frame of its own: a cell of ground south, and a
-- cell of height, as parts of a cell on the screen
M.SOUTH, M.RISE = 0.7511, 0.6602
M.LIT, M.PLAIN = 0.018, 0.025   -- how its two shaders write depth, per cell
M.STAND = 0.3                   -- cells nearer than their feet a figure on a roof is drawn
M.FLY = 1                       -- ...and a flight (a mount's art hangs under its feet line)
M.GONE = 30                     -- frames without its picture before its roofs are forgotten
M.SHADE = { 0.12, 0.06, 0.10, 0.36 }   -- (Papermon's own shadow colour under people)

local Pipelines
local function flight() return V.flight end

-- ------- which meshes, and where ----------------------------------------------

-- this frame's field meshes in the order they're drawn: { mesh, its picture }
local drawn, seen, count = {}, {}, 0
local ground = 0              -- how many of them came before the people

local function isField(m)
  local f = m:getVertexFormat()
  return f[3] ~= nil and (f[3][1] == "Surface" or f[3].name == "Surface")
end

local lit = setmetatable({}, { __mode = "k" })
local function watch(real)
  return function(m, ...)
    if S.inside and type(m) == "userdata" and type(m.type) == "function" and m:type() == "Mesh" and isField(m) then
      count = count + 1
      local e = drawn[count]
      if not e then e = {}; drawn[count] = e end
      e[1], e[2] = m, m:getTexture()
      local sh = love.graphics.getShader()
      if sh then
        if lit[sh] == nil then lit[sh] = sh:hasUniform("resolution") end
        S.depthUnit = lit[sh] and M.LIT or M.PLAIN
      end
    end
    return real(m, ...)
  end
end

-- Every mesh of a map carries that map's picture. The ground is drawn last
-- map first, so going back from the last of it: the player's own map, then
-- the ones beside it in the world's own order (the void round them carries a
-- picture of its own, no map's size).
local function meshesOf(world)
  local at, list = {}, {}
  local own = world.mapImage
  if not own then return list end
  local W, H = own:getDimensions()
  local nb, n = world.neighbors or {}, 0
  local last = ground > 0 and ground or count
  for i = last, 1, -1 do
    local pic = drawn[i][2]
    if pic and not at[pic] then
      local w, h = pic:getDimensions()
      if next(at) == nil then
        if w ~= W or h ~= H then return list end
        at[pic] = { 0, 0 }
      else
        for j = n + 1, #nb do
          local image = nb[j].image
          if image then
            local iw, ih = image:getDimensions()
            if (pic == image) or (iw == w and ih == h) then
              at[pic], n = { nb[j].ox / 16, nb[j].oy / 16 }, j
              break
            end
          end
        end
        -- (none left it can be: the void, or an earlier pass)
      end
    end
  end
  for i = 1, count do
    local m, o = drawn[i][1], at[drawn[i][2]]
    if o and not seen[m] then
      seen[m] = true
      list[#list + 1] = { m, o[1], o[2] }
    end
  end
  return list
end

-- ------- drawing at a depth ------------------------------------------------------
--
-- What is drawn flat lies at depth 0 of the drawing's own transform. Moved
-- along it, it is hidden by what is nearer and by nothing else, whatever
-- shader it is drawn with. Tried once on a few pixels: a driver that has it
-- otherwise draws you over everything instead (`false`).
local reach = nil
local function depthReach()
  if reach ~= nil then return reach end
  reach = false
  local G = love.graphics
  local ok, err = pcall(function()
    local c = G.newCanvas(8, 8, { dpiscale = 1 })
    local raw = G.newShader("vec4 position(mat4 tp, vec4 v) { vec4 p = tp * v; p.z = -.3 * p.w; return p; }")
    G.push("all")
    local okD, e = pcall(function()
      for _, z in ipairs({ 10, -10 }) do
        G.setCanvas({ c, depth = true })
        G.origin()
        G.setScissor()
        G.setBlendMode("replace", "premultiplied")
        G.clear(0, 0, 0, 1, 0, 1)
        G.setColor(1, 0, 0, 1)
        G.setShader(raw)
        G.setDepthMode("less", true)
        G.rectangle("fill", 0, 0, 8, 8)
        G.setShader()
        G.setDepthMode("lequal", false)
        G.setColor(0, 1, 0, 1)
        for i, near in ipairs({ 0.2, 0.4 }) do
          G.push()
          G.applyTransform(love.math.newTransform():setMatrix(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, near * z, 0, 0, 0, 1))
          G.rectangle("fill", (i - 1) * 4, 0, 4, 8)
          G.pop()
        end
        G.setCanvas()
        local data = c:newImageData()
        local r1 = data:getPixel(1, 4)
        local r2 = data:getPixel(6, 4)
        if r1 > 0.5 and r2 < 0.5 then reach = z break end
      end
    end)
    G.pop()
    c:release()
    raw:release()
    if not okD then error(e, 0) end
  end)
  if not ok then V.warnOnce("depth_gb.reach", err) end
  return reach
end

local matrix = nil
-- upright (or `flat` on the ground) art whose own (0, 0) stands at depth `d`
local function setDepth(d, k, slope)
  local z = depthReach()
  local G = love.graphics
  if not z then G.setDepthMode() return end
  matrix = matrix or love.math.newTransform()
  local q = z * (S.depthUnit or M.LIT) / k
  matrix:setMatrix(1, 0, 0, 0, 0, 1, 0, 0, 0, q * slope, 1, q * d, 0, 0, 0, 1)
  G.applyTransform(matrix)
  G.setDepthMode("lequal", false)
end

-- ------- the view ----------------------------------------------------------------

-- read off two spots of ground Papermon itself placed: the middle of its
-- view, and six cells south of it
local view = { x = 0, z = 0, sx = 0, sy = 0, unit = 16, south = M.SOUTH, rise = M.RISE, inverse = 0 }
M.view = view

local function readView(fx, fz, ax, ay, au, by, bu)
  view.x, view.z, view.sx, view.sy, view.unit = fx, fz, ax, ay, au * 16
  local south, rise, inverse = M.SOUTH, M.RISE, 0
  if bu > 0 and au > 0 then
    local s = (by - ay) / (bu * 96)
    if s > 0.3 and s < 0.98 then south, rise = s, sqrt(1 - s * s) end
    inverse = max(0, (1 - au / bu) / 6 / rise)
  end
  view.south, view.rise, view.inverse = south, rise, inverse
end

-- cells -> the screen: x, y, px to a cell there, its depth, and the lens
local function project(x, y, z)
  local dz = z - view.z
  local d = dz * view.rise + y * view.south
  local k = max(0.25, 1 - d * view.inverse)
  local u = view.unit / k
  return view.sx + (x - view.x) * u, view.sy + (dz * view.south - y * view.rise) * u, u, d, k
end
M.project = project

-- `body` draws in game px with its feet at (rx, ry): stood at (x, y, z)
local function stand(rx, ry, x, y, z, nearer, body)
  local G = love.graphics
  local sx, sy, u, d, k = project(x, y, z)
  G.push("all")
  G.origin()
  G.setColor(1, 1, 1, 1)
  G.translate(sx, sy)
  G.scale(u / 16, u / 16)
  -- (going up the art is going up the figure: nearer to the lens)
  setDepth(d + nearer, k, -view.south / view.rise / 16)
  G.translate(-rx, -ry)
  local ok, err = pcall(body)
  G.pop()
  if not ok then error(err, 0) end
end

-- a round shadow lying on the surface at (x, z), along its slope
local points = {}
local function shade(x, y, z, r, alpha)
  local G = love.graphics
  local n = 28
  for i = 0, n - 1 do
    local a = i / n * math.pi * 2
    local px, pz = x + math.cos(a) * r, z + math.sin(a) * r * 0.6
    local h = S.probe and D.smoothAt(px, pz) or y
    -- (past an eave there is no roof to lie on: it keeps to the roof's plane)
    if abs(h - y) > 0.45 then h = y end
    points[i * 2 + 1], points[i * 2 + 2] = project(px, h, pz)
  end
  for i = #points, n * 2 + 1, -1 do points[i] = nil end
  local sx, sy, u, d, k = project(x, y, z)
  G.push("all")
  G.origin()
  G.setShader()
  G.translate(sx, sy)
  for i = 1, n * 2, 2 do points[i], points[i + 1] = points[i] - sx, points[i + 1] - sy end
  setDepth(d + 0.2, k, view.rise / view.south / u)
  local c = M.SHADE
  G.setColor(c[1], c[2], c[3], alpha or c[4])
  G.polygon("fill", points)
  G.pop()
end

-- ------- the people -----------------------------------------------------------------

local later, laterN = {}, 0
local function none() end

local function followerOf(entity)
  local A = V.flightArm
  local okL, list = pcall(A.followers)
  if okL and type(list) == "table" then
    for _, npc in ipairs(list) do if npc == entity then return true end end
  end
  return false
end

-- the height a follower up there with the player stands at (lib/depth's rule)
local function followerHeight(x, z, npc)
  local kind = flight().perchKind(floor(x), floor(npc.py / 16 + 0.5))
  local h, back = D.standAt(x, z, kind)
  h = h or S.y
  -- (beside you, never down in the street or up on the next storey)
  if abs(h - S.y) > 1.5 then h = S.y end
  S.followerY = S.followerY and S.followerY + max(-D.STEP, min(D.STEP, h - S.followerY)) or h
  return S.followerY, -(back or 0)
end

-- all of the field is drawn by now, and everyone on the street
local function drawLater(world)
  local F = flight()
  local FS, p = F.state, world.player
  local up = S.y or S.rel or 0
  local land = S.land or 0
  local x, z = p.px / 16 + 0.5, p.py / 16 + 1
  -- one shadow: on what's below, as wide as a figure's own once you're down
  local high = max(0, up - land)
  if not (world.playerHidden or world.playerMasked) then
    local r = 0.375 + 0.2 * min(1, high)
    if high > 1 then r = max(0.36, r - (high - 1) * 0.03) end
    local ahead = FS.phase == "idle" and S.ahead or S.landAhead or 0
    local h = S.probe and D.smoothAt(x, z - 0.25 + ahead) or land
    if abs(h - land) > 0.45 then h = land end
    shade(x, h, z - 0.25 + ahead, r)
  end
  for i = 1, laterN do
    local e = later[i]
    local ent = e.entity
    local entry = e.entry
    local fx, fz, h, ahead, rx, ry, nearer
    if ent == p then
      fx, fz, h, ahead = x, z, up, S.ahead or 0
      rx, ry = e.x, e.y
      if V.smoothing then
        -- (lib/gen2's smooth draw rounds the sprite to a whole px of the
        -- field, where this is drawn bigger: its own spot, so it holds still)
        local cam = world.camera
        rx, ry = floor(p.px - cam.x + 0.5) + 8, floor(p.py - cam.y + 0.5) + 16
      end
      nearer = FS.phase == "idle" and M.STAND or M.STAND + (M.FLY - M.STAND) * min(1, high)
      -- a line cast from up here falls to the water below (lib/flight)
      S.castDrop, S.castSouth = up * 16 * view.rise, view.south
    else
      fx, fz = ent.px / 16 + 0.5, ent.py / 16 + 1
      h, ahead = followerHeight(fx, fz - 0.22, ent)
      rx, ry, nearer = e.x, e.y, M.STAND
      if entry then shade(fx, h, fz - 0.25 + ahead, 0.375) end
    end
    if entry then entry.entity = ent end
    S.capturing = ent == p
    local ok, err = pcall(stand, rx, ry, fx, h, fz + ahead, nearer, e.body)
    S.capturing, S.castDrop = false, nil
    if entry then entry.entity = nil end
    e.entity, e.entry, e.body = nil, nil, nil
    if not ok then V.warnOnce("depth_gb.stand", err) end
  end
  laterN = 0
end

-- World:drawPeople as Papermon calls it: each person handed to `billboard`
-- with their feet on the street. Those who are up are kept back until the
-- whole field stands, then drawn at their height.
local function people(inner, self, s, billboard)
  local F = flight()
  local p = self.player
  p.py, self.playerHidden = S.realPy, S.wasHidden
  S.cloaked = false
  if ground == 0 then ground = count end
  laterN = 0
  local perched = F.perched() and S.y ~= nil
  local function isUp(entity)
    return entity == p or perched and entity ~= nil and followerOf(entity)
  end
  local res = inner(self, s, function(fx, fy, body)
    local entity, entry = nil, nil
    for _, e in ipairs(self._peopleList or {}) do
      if e.body == body then entity, entry = e.entity, e break end
    end
    -- (the bubble over somebody's head is up there with them)
    if not entry and self.emote and type(self.emote.entity) == "table"
       and abs(fx - ((self.emote.entity.px or 0) - self.camera.x) - 8) < 1.5
       and abs(fy - ((self.emote.entity.py or 0) - self.camera.y) - 16) < 1.5 then
      entity = self.emote.entity
    end
    if entity == nil or not isUp(entity) then return billboard(fx, fy, body) end
    laterN = laterN + 1
    local e = later[laterN]
    if not e then e = {}; later[laterN] = e end
    e.entity, e.entry, e.body, e.x, e.y = entity, entry, body, fx, fy
  end)
  local cam = self.camera
  local ox, oy = floor(-cam.x), floor(-cam.y)
  local mx, mz = cam.x + S.vw / 2, cam.y + S.vh / 2
  -- (whatever of the field is still to come, first)
  billboard(ox + mx, oy + 1e6, none)
  local G = love.graphics
  local ax, ay, au
  billboard(ox + mx, oy + mz, function()
    ax, ay = G.transformPoint(ox + mx, oy + mz)
    au = G.transformPoint(ox + mx + 1, oy + mz) - ax
  end)
  billboard(ox + mx, oy + mz + 96, function()
    local bx, by = G.transformPoint(ox + mx, oy + mz + 96)
    local bu = G.transformPoint(ox + mx + 1, oy + mz + 96) - bx
    readView(mx / 16, mz / 16, ax, ay, au, by, bu)
    drawLater(self)
  end)
  return res
end

-- ------- Papermon's frame ---------------------------------------------------------

-- a follower out of sight casts no shadow (Papermon puts one under everyone
-- it finds): in the air, on the water, or under you
local hidden = {}
local function hideAway()
  if not flight().followersAway() then return end
  local okL, list = pcall(V.flightArm.followers)
  if not (okL and type(list) == "table") then return end
  for _, npc in ipairs(list) do
    if type(npc) == "table" and not npc.hiddenByMovement then
      hidden[#hidden + 1] = npc
      npc.hiddenByMovement = true
    end
  end
end
local function showAgain()
  for i = #hidden, 1, -1 do hidden[i].hiddenByMovement, hidden[i] = nil, nil end
end

local function wanted()
  local F = flight()
  return F ~= nil and (F.aloft() or S.view ~= 0 or S.slide ~= 0 or D.looking())
end

local function frame(inner, id, ctx)
  local F, G = flight(), love.graphics
  local world, cam = ctx.state, ctx.cam
  local p = world.player
  D.use(p, Pipelines)
  D.update()
  S.liveAt = love.timer.getTime()
  S.dx, S.dz = 0, 0
  count, ground = 0, 0
  for m in pairs(seen) do seen[m] = nil end
  S.realPy, S.wasHidden, S.cloaked, S.met = p.py, world.playerHidden, false, false
  S.vw, S.vh = ctx.vw, ctx.vh
  local camY = cam.y
  if S.view ~= 0 or S.slide ~= 0 then cam.y = camY - (S.view * D.PITCH - S.slide) * 16 end
  local up = S.y or S.rel
  if F.aloft() then
    -- the lens is sharp along the row of the screen it's told to look at:
    -- yours, so at the ground behind you. The one shadow under you is Free
    -- Roam's
    if up then p.py = S.realPy - (up * D.PITCH - (S.ahead or 0)) * 16 end
    world.playerHidden = true
    S.cloaked = true
  end
  local draw = G.draw
  S.inside = true
  G.draw = watch(draw)
  local ok, out = pcall(inner, id, ctx)
  G.draw = draw
  S.inside, S.capturing = false, false
  if S.cloaked then p.py, world.playerHidden = S.realPy, S.wasHidden end
  S.cloaked = false
  cam.y = camY
  if not ok then error(out, 0) end
  if out then
    S.drawn, S.missed = true, 0
    if F.aloft() or D.looking() then
      local x, z = p.px / 16 + 0.5, p.py / 16 + 0.78
      V.try("depth_gb.measure", function()
        local list = meshesOf(world)
        if #list > 0 and D.stale(x, z, list) then D.measure(x, z, list) end
      end)
      if D.looking() and not F.aloft() then D.looked() end
    end
  else
    -- (a fade, a menu closing, a frame it could not draw: the same roofs)
    S.missed = (S.missed or 0) + 1
    if S.missed > M.GONE then S.drawn = false end
  end
  -- (nothing of Papermon's is held on to between frames)
  for i = 1, count do drawn[i][1], drawn[i][2] = nil, nil end
  return out
end

-- ------- install (lib/gen2) ----------------------------------------------------------

function M.install(World)
  local ok, P = pcall(require, "src.render.Pipelines")
  Pipelines = ok and type(P) == "table" and P or nil
  if not (Pipelines and type(Pipelines.drawWorld) == "function" and type(Pipelines.level) == "function"
          and type(World.drawPeople) == "function") then
    return false
  end
  if Pipelines.freeRoamDepthHook then return true end
  D.use({ px = 0, py = 0 }, Pipelines)
  D.FEET, D.MOST = D.FINE / 2, 0.5
  S.street = true   -- (its people always stand at height 0)

  local drawWorld = Pipelines.drawWorld
  Pipelines.drawWorld = function(id, ctx, ...)
    if id ~= D.PIPELINE or type(ctx) ~= "table" then
      D.lookAgain()   -- (switched on again, it looks what you stand on)
      return drawWorld(id, ctx, ...)
    end
    local world = ctx.state
    if type(world) ~= "table" or not (world.player and tonumber(world.player.px) and world.map and ctx.cam)
       or not flight() then
      return drawWorld(id, ctx, ...)
    end
    V.try("depth_gb.hide", hideAway)
    local okD, out
    if wanted() then
      okD, out = pcall(frame, drawWorld, id, ctx)
    else
      if not S.looked then S.probe = nil end
      S.y, S.rel = nil, nil
      okD, out = pcall(drawWorld, id, ctx, ...)
    end
    showAgain()
    if not okD then error(out, 0) end
    return out
  end

  local drawPeople = World.drawPeople
  World.drawPeople = function(self, s, billboard, ...)
    if S.inside and billboard and ground == 0 then ground = count end   -- (what's drawn so far is the ground)
    -- (on a dense screen it calls itself again at the window's own px)
    if not (S.inside and S.cloaked and billboard)
       or not self.pixelDrawing and require("src.render.Playfield").ratio() ~= 1 then
      return drawPeople(self, s, billboard, ...)
    end
    return people(drawPeople, self, s, billboard)
  end

  Pipelines.freeRoamDepthHook = true
  return true
end

return M
