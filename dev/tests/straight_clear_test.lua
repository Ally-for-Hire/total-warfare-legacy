-- Straight drives (sv_unit_route.lua Units.StraightClear): a "direct" route is kept only where the vehicle's hull sweeps
-- from its start to its goal with no map wall between; otherwise it plans a lane route.
return function(check)
	local units, saved = TW.Units, util.TraceHull
	local swept
	util.TraceHull = function(t) swept = t return { Hit = t.endpos.x > 1000 } end -- a wall at x = 1000
	check(units.StraightClear(Vector(0, 0, 0), Vector(800, 0, 0), 80), "straight: an open line keeps the direct drive")
	check(swept.maxs.x == 80 and swept.mins.y == -80 and swept.mask == MASK_SOLID_BRUSHONLY, "straight: swept as wide as the hull, map walls only")
	check(not units.StraightClear(Vector(0, 0, 0), Vector(3000, 0, 0), 80), "straight: a wall between sends it on a lane route")
	util.TraceHull = saved
end
