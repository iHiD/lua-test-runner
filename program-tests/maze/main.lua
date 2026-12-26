require("maze")

move()
if can_move() then
  turn_left()
else
  turn_right()
end

print("finished")
os.exit(3)
