-- frames per cell and the whole-pixel step pattern of a straight walk/run
local dir = assert(arg[1])
local V = { option = function(_, d) return d end }
local C = assert(loadstring(assert(io.open(dir .. "/lib/core.lua")):read("*a")))(V)
local function run(engineFrames, label)
  local foot = C.footFactor(true, true, engineFrames)
  local pace = C.pace(engineFrames) * foot
  local x, lastCell, lastFrame, lastPx = 8, 0, 0, 0
  local perCell, steps = {}, {}
  for f = 1, 49 * 8 do
    x = C.tidy(x + pace)
    local px = math.floor(x - 8 + 0.5)
    if f <= 25 then steps[#steps + 1] = px - lastPx end
    lastPx = px
    local cell = math.floor(x / 16)
    if cell ~= lastCell then perCell[#perCell + 1] = f - lastFrame; lastFrame, lastCell = f, cell end
  end
  print(("%-8s engine %2d f/cell  factor %.5f  -> %.4f f/cell   cells: %s"):format(label, engineFrames, foot,
    16 / pace, table.concat(perCell, ",", 1, math.min(#perCell, 16))))
  print("          first 25 frames, whole-pixel steps: " .. table.concat(steps, ""))
end
run(16, "walk")
run(8, "run")
run(9, "run(9)")    -- a run-button mod's 9-frame step (QoL Comp's B TO RUN)
