-- FREE ROAM / entralink_bw: the water about the Entralink can be surfed on (1.9.91).
--
-- The game draws it and never lets anybody near: to the game every tile of it is a wall. Here
-- those tiles say "water" as the sea off Undella Town does, and the game's own Surf, and a
-- flight that comes down, do the rest. No wild Pokemon live in it. Nothing of this is saved,
-- and nothing on the island is touched.

local V = ...
local E = {}
E.ZONE = 279
E.SEA, E.FLAGS = 63, 18        -- the sea's ground; 2: water, 16: as the sea has it

-- the island, row by row: the first and the last tile that isn't water. (Rows 29 to 34: the
-- bridges; above 10 and below 53 there is nothing but water.)
local FIRST = 10
local LAND = {
  { 21, 41 }, { 20, 42 }, { 19, 43 }, { 19, 44 }, { 18, 44 }, { 16, 47 }, { 16, 47 }, { 14, 49 }, { 14, 49 }, { 14, 49 },
  { 14, 49 }, { 12, 51 }, { 12, 51 }, { 12, 51 }, { 12, 51 }, { 12, 51 }, { 11, 51 }, { 11, 51 }, { 11, 51 },
  { 0, 63 }, { 0, 63 }, { 0, 63 }, { 0, 63 }, { 0, 63 }, { 0, 63 },
  { 11, 51 }, { 11, 51 }, { 12, 51 }, { 12, 51 }, { 12, 51 }, { 12, 51 }, { 12, 51 },
  { 14, 49 }, { 14, 49 }, { 14, 49 }, { 14, 49 }, { 16, 47 }, { 16, 47 }, { 18, 44 }, { 18, 44 }, { 20, 42 }, { 20, 42 }, { 24, 39 }, { 24, 39 },
}
E.LAND, E.FIRST = LAND, FIRST

function E.sea(x, y)
  if x < 0 or y < 0 or x > 63 or y > 63 then return false end
  local row = LAND[y - FIRST + 1]
  return row == nil or x < row[1] or x > row[2]
end

-- One of its four pieces (32 by 32 tiles), cx and cy to the right and down: read through this
-- from now on. False if it isn't what it should be: then it is left alone.
function E.open(block, cx, cy)
  if block.freeRoamSea then return true end
  local r, first = block.r, block.grid
  if not (r and first and block.width == 32 and block.height == 32) then return false end
  local was, last = r.u16, first + 32 * 32 * 8
  local function u16(at)
    local v = was(at)
    if at >= first and at < last then
      local n = at - first
      local part = n % 8
      if part >= 4 then
        local i = (n - part) / 8
        if E.sea(cx * 32 + i % 32, cy * 32 + math.floor(i / 32)) and was(at - part + 6) % 2 == 1 then
          if part == 4 then return E.SEA elseif part == 6 then return E.FLAGS end
        end
      end
    end
    return v
  end
  block.freeRoamSea = r
  block.r = setmetatable({ u16 = u16 }, { __index = r })
  return true
end
-- as it was
function E.close(block)
  if block and block.freeRoamSea then block.r, block.freeRoamSea = block.freeRoamSea, nil end
end

return E
