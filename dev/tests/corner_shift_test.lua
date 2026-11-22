-- Corner shifts at drops (STATE 242): live ws51 emp_fuel_a3_2013, three vehicles fell off one causeway corner into water
-- 300 u below within 35 s of spawn. Simplify centres a corner between the walls each side; an open drop reads as no
-- wall, so the corner moved toward the drop. Nav.ShiftOk needs ground at the corner's height under the new spot and
-- under the hull's outer edge beyond it, and no water there.
return function(check, root)
	local nav = PB.Nav
	check(type(nav.ShiftOk) == "function", "corner shift: Nav.ShiftOk exists")
	if type(nav.ShiftOk) ~= "function" then return end
	local stl, spc, hw = util.TraceLine, util.PointContents, nav.HasWater
	nav.HasWater = true
	util.PointContents = function() return 0 end
	util.TraceLine = function(t) -- a deck at z 0 east of x -100; west of it the ground is 300 u down
		local o = t.output or {}
		local gz = t.start.x > -100 and 0 or -300
		o.Hit, o.StartSolid, o.HitPos = t.endpos.z <= gz, false, Vector(t.start.x, t.start.y, gz)
		return o
	end
	local p = Vector(0, 0, 0)
	check(nav.ShiftOk(p, Vector(60, 0, 0), 80) == true, "corner shift: away from the drop is fine")
	check(nav.ShiftOk(p, Vector(-60, 0, 0), 80) == false, "corner shift: a hull edge over the drop is refused")
	check(nav.ShiftOk(p, Vector(-160, 0, 0), 80) == false, "corner shift: a spot over the drop is refused")
	util.PointContents = function(q) return q.x > 30 and 32 or 0 end
	local scw = CONTENTS_WATER
	CONTENTS_WATER = 32
	check(nav.ShiftOk(p, Vector(60, 0, 0), 80) == false, "corner shift: a wet spot is refused")
	CONTENTS_WATER = scw
	util.TraceLine, util.PointContents, nav.HasWater = stl, spc, hw
	local f = io.open(root .. "lua/pb/sv_nav.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("Nav.ShiftOk(out[i], out[i] + side * shift, half)", 1, true) ~= nil, "corner shift: Simplify asks Nav.ShiftOk")
end
