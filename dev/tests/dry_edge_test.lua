-- Past the edge (STATE 245): live ws59 emp_insurrection_rc4, an AA-35 got wet 16 times at one puddle: backing out, it
-- read dry at the waterline, so its last dry spot crept to the edge and each escape stopped there. An escape aimed at
-- a wet or near spot goes ESCAPE_PAST further out along the backing line when that point is dry.
return function(check, root)
	local units = PB.Units
	local m = units and units.Meta
	if not (m and m.DryFirst) then check(false, "dry edge: Unit:DryFirst exists") return end
	local wet, legWet = units.Wet, units.LegWet
	units.LegWet = function() return false end
	local function U(dx) return setmetatable({ Pos = Vector(0, 0, 0), LastDry = Vector(dx, 0, 0), Path = { Vector(-2000, 0, 0) }, PathIdx = 1,
		Repath = function() end }, m) end
	units.Wet = function(x) return x < 100 end
	local u = U(30)
	check(u:DryFirst() == true and u.Path[1].x > 300, "dry edge: an escape to the waterline goes on past it")
	u = U(600)
	check(u:DryFirst() == true and math.abs(u.Path[1].x - 600) < 1, "dry edge: a dry spot well clear stays the target")
	units.Wet = function() return true end
	u = U(30)
	check(u:DryFirst() == true and math.abs(u.Path[1].x - 30) < 1, "dry edge: a wet point past the edge keeps the last dry spot")
	units.Wet, units.LegWet = wet, legWet
end
