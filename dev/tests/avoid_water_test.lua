-- Steering off water ahead picks the dry side; with water on both sides it stops steering into it (ws86 gm_construct:
-- 10 of 23 water entries at one shore strip while the water probe's +40 bias was set: both sides read wet and the
-- default side was taken). Getting round a wall or a unit never picks a side that ends in water when the other is dry.
return function(check, root)
	local units = TW.Units
	check(type(units.DrySide) == "function", "avoid water: Units.DrySide exists")
	if type(units.DrySide) ~= "function" then return end
	local saved = units.Wet
	units.Wet = function(x, y) return y > 50 end -- water to the left (+y) of a vehicle heading +x
	local side, dry = units.DrySide(0, 0, 0, 0, 300)
	check(side == -40 and dry, "avoid water: water on the left: steer right (" .. tostring(side) .. ")")
	units.Wet = function(x, y) return y < -50 end
	side, dry = units.DrySide(0, 0, 0, 0, 300)
	check(side == 40 and dry, "avoid water: water on the right: steer left")
	-- Water between the vehicle and the side's end (ws88: the 4 entries left all had the bias set): halfway counts too.
	units.Wet = function(x, y) return y > 60 and y < 140 end -- a strip on the left, 100-200 u out at 40 degrees
	side, dry = units.DrySide(0, 0, 0, 0, 300)
	check(side == -40 and dry, "avoid water: water halfway out on the left: steer right (" .. tostring(side) .. ")")
	units.Wet = function() return true end
	side, dry = units.DrySide(0, 0, 0, 0, 300)
	check(not dry, "avoid water: water both sides: no dry side")
	units.Wet = saved
	local f = io.open(root .. "lua/tw/sv_unit.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("if not anyDry then", 1, true) ~= nil, "avoid water: water both sides brakes and replans instead of steering")
	check(s:find("WALL_WET_PENALTY", 1, true) ~= nil, "avoid water: the wall/unit side choice weighs water")
end
