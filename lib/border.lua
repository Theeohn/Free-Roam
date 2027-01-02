-- FREE ROAM / border: where the land this mod opens ends, a bank of fog. It lies over the last
-- two tiles all round and over all that is seen past them, and nothing clears it.
--
-- It is the fog of Hazy Memory (Theeohn's own mod), its colour, its drift and its way of
-- finding the tile a pixel of HeartGold's field stands on; that mod isn't needed for it.

local V = ...
local M = {}

M.DEEP = 2.0              -- tiles from the edge in to where it begins
M.SOFT = 1.5              -- of them, how many it takes to close
M.NEAR = 80               -- no edge within so many tiles of the player: nothing to draw
local FOG = { 0.66, 0.71, 0.78 }

local NOISE = [[
float hash(highp vec2 p) {
  highp vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float noise(highp vec2 p) {
  highp vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float drifting(highp vec2 cell, highp float t) {
  highp vec2 p = cell + 256.0;
  return noise(p * 0.22 + vec2(t, t * 0.4)) * 0.65 + noise(p * 0.55 - vec2(t * 0.7, t * 0.2)) * 0.35;
}
// how thick it is on a tile: solid past the edge, and its inner rim never quite still
float bank(highp vec2 at, highp vec4 edge, highp vec2 rim, highp float t) {
  highp float inside = min(min(at.x - edge.x, edge.z - at.x), min(at.y - edge.y, edge.w - at.y));
  inside += (drifting(at * 1.7 + 40.0, t * 1.6) - 0.5) * 0.9;
  return 1.0 - smoothstep(rim.x - rim.y, rim.x, inside);
}
]]

local HEAD = [[
varying highp vec2 spread;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  spread = VertexTexCoord.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
#if defined(GL_ES) && defined(GL_FRAGMENT_PRECISION_HIGH)
precision highp float;
#endif
extern highp vec4 edge;   // the land's edges, in tiles
extern highp vec2 rim;
extern highp float drift;
extern vec3 fog;
]] .. NOISE

-- flat: the picture of FireRed's field
local FLAT = HEAD .. [[
extern highp vec4 view;   // its top left corner and its size, in tiles
mediump vec4 effect(mediump vec4 color, Image tex, mediump vec2 tc, mediump vec2 sc) {
  highp vec2 at = view.xy + (floor(spread * view.zw * 16.0) + 0.5) / 16.0;
  float a = bank(at, edge, rim, drift);
  if (a <= 0.0) return vec4(0.0);
  return vec4(fog * (0.90 + 0.20 * drifting(at, drift)), a) * color;
}
#endif
]]

-- shades: Red's field before it has its colours, four shades and nothing between them. There the
-- fog is the lightest one with wisps of the third in it, and it closes dot by dot
local SHADES = HEAD .. [[
extern highp vec4 view;
float dots(highp vec2 p) {
  highp vec2 a = mod(p, 2.0), b = mod(floor(p / 2.0), 2.0);
  return (4.0 * mod(2.0 * a.x + 3.0 * a.y, 4.0) + mod(2.0 * b.x + 3.0 * b.y, 4.0) + 0.5) / 16.0;
}
mediump vec4 effect(mediump vec4 color, Image tex, mediump vec2 tc, mediump vec2 sc) {
  highp vec2 pixel = floor(view.xy * 16.0 + 0.5) + floor(spread * view.zw * 16.0);
  highp vec2 at = (pixel + 0.5) / 16.0;
  float d = dots(pixel);
  if (bank(at, edge, rim, drift) <= d) return vec4(0.0);
  float wisp = smoothstep(0.50, 0.78, drifting(at, drift)) * 0.5;
  return vec4(vec3(wisp > d ? 1.0 / 3.0 : 1.0), 1.0);
}
#endif
]]

-- HeartGold's: a picture with a depth, each pixel traced back to where it stands
local DEEP = HEAD .. [[
extern Image depths;
extern bool deep;
extern highp vec4 cam;
extern highp vec2 planes;
extern highp vec4 frame;
extern highp vec2 eye;
extern highp vec2 turn;
extern highp vec2 grain;
highp vec2 tile(highp vec2 at) {
  return eye + vec2(at.x * turn.y + at.y * turn.x, at.y * turn.y - at.x * turn.x) / 16.0;
}
highp vec2 level(highp vec2 s) {
  highp float over = max(0.06, cam.x + s.y * cam.z * cam.y);
  highp float z = (s.y - s.y * cam.z * cam.w * cam.x + cam.w * cam.y) / over;
  return tile(vec2(s.x * (1.0 - (z * cam.y + cam.w * cam.x) * cam.z), z));
}
highp vec2 place(highp vec2 uv) {
  highp vec2 s = (uv - 0.5) * frame.xy;
  if (deep) {
    vec4 c = Texel(depths, uv);
    if (c.a > 0.5) {
      highp float z = (floor(c.g * 255.0 + 0.5) * 256.0 + floor(c.b * 255.0 + 0.5) + 0.5) / 65535.0 * 2.0 - 1.0;
      highp float q = 1.0, d = -z * 1024.0;
      if (cam.z > 0.0) {
        highp float n = planes.x, f = planes.y;
        q = 2.0 * f * n * cam.z / max(0.000001, (f + n) - z * (f - n));
        d = (1.0 - q) / cam.z;
      }
      s *= q;
      return tile(vec2(s.x, s.y * cam.x + d * cam.y));
    }
  }
  return level(s);
}
float covered(highp vec2 uv) { return bank(place(uv), edge, rim, drift); }
mediump vec4 effect(mediump vec4 color, Image under, mediump vec2 tc, mediump vec2 sc) {
  highp vec2 uv = spread;
  // whoever is in sight is in front of it: one in the air is drawn far from the tile below
  if (deep) { vec4 who = Texel(depths, uv); if (who.a > 0.5 && who.r < 0.002) return vec4(0.0); }
  float a = covered(uv) * 0.4
    + 0.15 * (covered(uv + vec2(grain.x, 0.0)) + covered(uv - vec2(grain.x, 0.0))
            + covered(uv + vec2(0.0, grain.y)) + covered(uv - vec2(0.0, grain.y)));
  if (a <= 0.0) return vec4(0.0);
  return vec4(fog * (0.90 + 0.20 * drifting(level((uv - 0.5) * frame.xy), drift)), a);
}
#endif
]]

local made = {}
local function program(name, source)
  if made[name] == nil then
    local G = love.graphics
    local newer = G.getRendererInfo() == "OpenGL ES" and G.getSupported().glsl3
    local ok, sh = pcall(G.newShader, (newer and "#pragma language glsl3\n" or "") .. source)
    if not ok and newer then ok, sh = pcall(G.newShader, source) end
    if not ok then V.warnOnce("border." .. name, sh) end
    made[name] = ok and sh or false
  end
  return made[name] or nil
end

local function near(edge, x, y)
  return math.min(x - edge[1], edge[3] - x, y - edge[2], edge[4] - y) < M.NEAR
end
local function common(sh, edge)
  sh:send("edge", edge)
  sh:send("rim", { M.DEEP + 0.2, M.SOFT })
  if sh:hasUniform("fog") then sh:send("fog", FOG) end
  sh:send("drift", (love.timer.getTime() * 0.06) % 512)
end

-- Over a flat picture of w by h map pixels whose top left corner is the tile (x, y) of the land
local dot
function M.flat(edge, x, y, w, h, shades)
  if not near(edge, x + w / 32, y + h / 32) then return end
  if x >= edge[1] + M.DEEP + 1 and y >= edge[2] + M.DEEP + 1 and x + w / 16 <= edge[3] - M.DEEP - 1 and y + h / 16 <= edge[4] - M.DEEP - 1 then return end
  local sh = shades and program("shades", SHADES) or program("flat", FLAT)
  if not sh then return end
  local G = love.graphics
  if not dot then
    dot = G.newImage(love.image.newImageData(1, 1))
  end
  G.push("all")
  G.setShader(sh)
  common(sh, edge)
  sh:send("view", { x, y, w / 16, h / 16 })
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "alphamultiply")
  G.draw(dot, 0, 0, 0, w, h)
  G.pop()
end

-- ------- HeartGold and SoulSilver

-- the far plane the game is about to draw with (src/core/game4/Scene.lua works it out and
-- tells nobody): set as well, so that what is traced back with is what was drawn with
local function farOf(scene, map, lens, Maps)
  local v = scene.view
  local base = Maps.cameras[scene.world:camera(map)] or {}
  local camera = scene.passage and scene.passage:camera(base) or base
  local back = camera.far or 1200
  if not lens or v.inv <= 0 then return back end
  if lens.angle > 0 or lens.inv < lens.own * 0.999 then back = math.max(back, 1 / v.inv + lens.ahead * v.cos + 256) end
  if scene.world:surroundings(map) then
    local zoom, down = scene.zoom or 1, (scene.spanY or 384) / 384
    local north = math.max(9 * math.max(1, 1 / zoom) * (base.reach or 1) * down, lens.ahead / 16)
    local deeper = math.min(96, (v.y + 52) / 16 * (v.cos + north * 16 * v.inv) / v.sin)
    back = math.max(back, 1 / v.inv + (north + deeper) * 16 * v.cos + 256)
  end
  return back
end

local now
local function cover(scene)
  local v, sh = scene.view, program("deep", DEEP)
  if not (sh and v) then return end
  local G, w, h = love.graphics, scene.spanX or 512, scene.spanY or 384
  local ids = now.finished and scene.targets and scene.targets[2]
  local picture = ids or scene.targets and scene.targets[1]
  if not picture then return end
  G.push("all")
  G.setShader(sh)
  G.setDepthMode()
  common(sh, now.edge)
  sh:send("depths", picture)
  sh:send("deep", ids ~= nil and now.far ~= nil)
  sh:send("cam", { v.sin, v.cos, v.inv, v.ground - v.y })
  sh:send("planes", { v.near, now.far or 1200 })
  sh:send("frame", { w / v.scale, h / (v.scale * v.tall), 0, 0 })
  sh:send("eye", { v.x / 16, v.z / 16 })
  sh:send("turn", { -v.rz, v.rx })
  sh:send("grain", { 2 / w, 2 / h })
  G.setColor(1, 1, 1, 1)
  G.setBlendMode("alpha", "alphamultiply")
  G.draw(picture, (512 - w) / 2, (384 - h) / 2, 0, w / picture:getWidth(), h / picture:getHeight())
  G.pop()
end

-- wrap(owner, name, make): the arm's own. edgeOf(map): the edges, where there are any
function M.install(wrap, edgeOf)
  local Scene, Maps = require("src.core.game4.Scene"), require("src.core.game4.Maps")
  local Shading, Tilt = require("src.core.game4.field.Shading"), require("src.core.ds.Tilt")
  wrap(Scene, "draw", function(draw)
    return function(scene, map, x, z, ...)
      local edge = type(x) == "number" and type(z) == "number" and edgeOf(map)
      now = edge and near(edge, x, z) and { scene = scene, map = map, edge = edge } or nil
      local ok, err = pcall(draw, scene, map, x, z, ...)
      now = nil
      if not ok then error(err, 0) end
    end
  end)
  wrap(Tilt, "lens", function(lens)
    return function(sin, cos, inv, scale, angle, ...)
      local s, c, close, ahead, before, beside = lens(sin, cos, inv, scale, angle, ...)
      if now and not now.lens then now.lens = { own = inv, angle = angle, inv = close, ahead = ahead } end
      return s, c, close, ahead, before, beside
    end
  end)
  wrap(Shading, "bind", function(bind)
    return function(shading, ...)
      if now and not now.far and now.scene.view then
        local far = V.try("border.depth", farOf, now.scene, now.map, now.lens, Maps)
        if far then shading:send("farClip", far) now.far = far end
      end
      return bind(shading, ...)
    end
  end)
  wrap(Shading, "finish", function(finish)
    return function(...)
      finish(...)
      if now then now.finished = true end
    end
  end)
  wrap(Scene, "overlay", function(overlay)
    return function(scene, ...)
      if now and now.scene == scene then V.try("border.draw", cover, scene) end
      return overlay(scene, ...)
    end
  end)
end

return M
