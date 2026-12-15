-- Reversing (sv_unit_drive.lua Unit:ReverseInputs, sv_unit.lua Unit:CheckReverse). Measured on a test server:
-- ACF applies no brake while reversing, so a vehicle at 400 u/s was still rolling forward 6 s after S,
-- and was marked "cannot reverse"; one braked track from a standstill left the engine at idle.
return function(check)
	local u = TW.Units.Meta
	local east = Vector(1, 0, 0)
	local function Make(along, wheeled) return setmetatable({ Vel = Vector(along, 0, 0), Wheeled = wheeled or false }, { __index = u }) end

	local back, left, right, brake = Make(400):ReverseInputs(east, true, true, false, false)
	check(back == false and brake == true and left == false, "reverse: rolling forward, brake first instead of pressing S")
	back, left, right, brake = Make(0):ReverseInputs(east, true, true, false, false)
	check(back == true and left == false and right == false and brake == false, "reverse: from a standstill, straight back (no braked track)")
	back, left = Make(-200):ReverseInputs(east, true, true, false, false)
	check(back == true and left == true, "reverse: once rolling back, turn")
	local hull = Make(-200)
	hull:ReverseInputs(east, true, true, false, false)
	hull.Vel = Vector(-40, 0, 0)
	back, left = hull:ReverseInputs(east, true, true, false, false)
	check(left == true, "reverse: the turn slows the hull, and it keeps turning while it still rolls")
	hull.Vel = Vector(-5, 0, 0)
	back, left = hull:ReverseInputs(east, true, true, false, false)
	check(back == true and left == false, "reverse: bogged to a stop, straight back again")
	back, left = Make(0, true):ReverseInputs(east, true, true, false, false)
	check(back == true and left == true, "reverse: a wheeled vehicle steers from a standstill")
	back, left, right, brake = Make(400):ReverseInputs(east, false, true, false, false)
	check(back == false and left == true and brake == false, "reverse: driving forward is untouched")

	local unit = Make(400)
	unit.CmdThr = -1
	for step = 0, 40 do unit:CheckReverse(step * 0.2, east) end
	check(not unit.NoReverse, "reverse: coasting forward is not a missing reverse gear")
	unit = Make(0)
	unit.CmdThr = -1
	for step = 0, 40 do unit:CheckReverse(step * 0.2, east) end
	check(unit.NoReverse == true, "reverse: at rest, commanded back and not moving, it cannot reverse")
	unit.Vel = Vector(-200, 0, 0)
	unit:CheckReverse(9, east)
	check(unit.NoReverse == false, "reverse: a mark is cleared once it backs")
end
