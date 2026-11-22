-- The unstick manoeuvre backs off unless water lies behind and dry ground ahead: a vehicle sliding back down a shore
-- bank then arcs forward up it instead of reversing into the lake. A wet nose still backs out.
return function(check, root)
	local units = PB.Units
	check(type(units.RecoverForward) == "function", "recover dir: Units.RecoverForward exists")
	if type(units.RecoverForward) ~= "function" then return end
	local saved = units.Wet
	units.Wet = function(x) return x < -100 end -- a lake behind a vehicle heading +x
	check(units.RecoverForward(0, 0, 0, 0, 300) == true, "recover dir: water behind, dry ahead: arc forward")
	units.Wet = function(x) return x > 100 end
	check(units.RecoverForward(0, 0, 0, 0, 300) == false, "recover dir: water ahead: back out")
	units.Wet = function() return true end
	check(units.RecoverForward(0, 0, 0, 0, 300) == false, "recover dir: water all round: the usual reverse")
	units.Wet = function() return false end
	check(units.RecoverForward(0, 0, 0, 0, 300) == false, "recover dir: dry all round: the usual reverse")
	units.Wet = saved
	local f = io.open(root .. "lua/pb/sv_unit_stall.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Units.RecoverForward(", 1, true) ~= nil, "recover dir: Unit:Unstick asks which way is dry")
end
