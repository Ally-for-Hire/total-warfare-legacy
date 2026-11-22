-- Spawn spots on a ledge (STATE 233): live ws29 emp_fuel_a3_2013, LT-85 spawned on a spot 150 u above its base, fell
-- 460 u and was removed 18 s later, never hit. A spot's exit only traced for walls, so a spot facing off a ledge
-- (open air) scored a full exit. V.ExitGroundFrac ends the exit at the first ground sample that is missing or a step
-- more than EXIT_DROP below the sample before it.
return function(check, root)
	local v = PB.Vehicles
	check(type(v.ExitGroundFrac) == "function", "spawn ledge: Vehicles.ExitGroundFrac exists")
	if type(v.ExitGroundFrac) ~= "function" then return end
	check(v.ExitGroundFrac(0, { 0, -10, -20, -30 }) == 1, "spawn ledge: a gentle slope is a full exit")
	check(v.ExitGroundFrac(0, { 0, -400, -400, -400 }) == 0.25, "spawn ledge: a cliff after the first sample ends the exit there")
	check(v.ExitGroundFrac(0, { -300, 0, 0, 0 }) == 0, "spawn ledge: a cliff at once is no exit")
	check(v.ExitGroundFrac(0, { 0, 0, nil, 0 }) == 0.5, "spawn ledge: no ground ends the exit")
	check(v.ExitGroundFrac(0, { -100, -200, -300, -400 }) == 1, "spawn ledge: steady downhill steps under EXIT_DROP pass")
	check(v.ExitGroundFrac(0, { 0, 200, 0, 0 }) == 0.5, "spawn ledge: the far side of a 200 u step is a drop")
	local f = io.open(root .. "lua/pb/sv_vehicles.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("V.ExitGroundFrac(", 1, true) ~= nil and s:find("math.min(wall, ", 1, true) ~= nil, "spawn ledge: ExitFrac takes the ground into account")
end
