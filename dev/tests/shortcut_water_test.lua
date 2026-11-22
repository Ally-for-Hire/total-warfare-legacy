-- Shortcut over water (STATE 238): live ws39 emp_insurrection_rc4, every water entry had its waypoint index far ahead
-- of the vehicle (up to 3700 u): the line-of-sight shortcut sampled water at only three points, so a chain of skips
-- drove a straight line across the river. Units.LegWet samples the leg every 64 u (at most 16).
return function(check, root)
	local units = PB.Units
	check(type(units.LegWet) == "function", "shortcut water: Units.LegWet exists")
	if type(units.LegWet) ~= "function" then return end
	local wet, nav = units.Wet, PB.Nav
	local hw = nav and nav.HasWater
	if nav then nav.HasWater = true end
	units.Wet = function(x) return x > 400 and x < 500 end
	check(units.LegWet(Vector(0, 0, 0), Vector(1000, 0, 0)) == true, "shortcut water: a 100 u strip across the leg is wet")
	check(units.LegWet(Vector(0, 0, 0), Vector(350, 0, 0)) == false, "shortcut water: a leg short of it is dry")
	check(units.LegWet(Vector(0, 0, 0), Vector(30, 0, 0)) == false, "shortcut water: a tiny leg still runs")
	if nav then nav.HasWater = false end
	check(units.LegWet(Vector(0, 0, 0), Vector(1000, 0, 0)) == false, "shortcut water: a dry map skips the samples")
	units.Wet = wet
	if nav then nav.HasWater = hw end
	local f = io.open(root .. "lua/pb/sv_unit.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("not Units.LegWet(self.Pos, nx)", 1, true) ~= nil, "shortcut water: the shortcut uses Units.LegWet")
end
