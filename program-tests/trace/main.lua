require("maze")

local function walk(steps)
  for step = 1, steps do
    move()
  end
  walked = steps * 2
end

local function next_count(n)
  return n + 1
end

local total = next_count(2)
walk(total)
turn_left()
local name = "a\tb"
