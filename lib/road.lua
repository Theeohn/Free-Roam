-- FREE ROAM / road: the Cycling Roads (1.6.0)
--
-- A Cycling Road is to the bicycle what water is to SURF: nobody walks there.
-- So a flight treats it the same way: it can be left at any time, rolling or
-- not, and coming down on it puts you back on the bicycle. This is where the
-- road is, asked by each arm (Arm.onRoad) of its own map:
--
--   Kanto's (Red / Blue / Yellow, Gold / Silver / Crystal, FireRed /
--   LeafGreen): the hill, and the ground that leads down to it on the maps
--   that join it, as far as the gates. Beyond a gate, or on the path north of
--   Route 16's, you can walk, and there it isn't the road.
--   Hoenn's Seaside Cycling Road (Ruby / Sapphire / Emerald): the raised way
--   over Route 110, up to the gates at either end; never the path under it.
--
-- Read from the maps' own tiles, never from a list of places.

local R = {}

R.MOST = 6000   -- cells looked at

local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- Can you get from (cx, cy) to where goal(x, y, level) holds? step(x, y, level)
-- gives the level you'd be on having stepped there, nil where you can't.
function R.reaches(cx, cy, level, step, goal)
  local seen, queue, head = {}, { { cx, cy, level } }, 1
  seen[cy * 4096 + cx + level / 32] = true
  while queue[head] and head <= R.MOST do
    local c = queue[head]
    head = head + 1
    if goal(c[1], c[2], c[3]) then return true end
    for i = 1, 4 do
      local x, y = c[1] + STEPS[i][1], c[2] + STEPS[i][2]
      if x >= 0 and y >= 0 then
        local to = step(x, y, c[3])
        local k = to and y * 4096 + x + to / 32
        if to and not seen[k] then
          seen[k] = true
          queue[#queue + 1] = { x, y, to }
        end
      end
    end
  end
  return false
end

return R
