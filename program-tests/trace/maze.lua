local Interop = require("interop")

function move()
  Interop.exec("move")
end

function turn_left()
  Interop.exec("turn_left")
end

function turn_right()
  Interop.exec("turn_right")
end

function can_move()
  local reply = Interop.exec("can_move")
  return reply == "true"
end
