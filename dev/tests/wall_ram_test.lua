-- Owner: pathing first points the tank straight through a wall (a straight try, or the stand-in path until the route
-- arrives), then the tank really rams the wall for a few seconds. The probe's answer to a wall was a 40 degree
-- sidestep for 1.2 s with the throttle on, after which it turned back into the same wall. When the leg to the waypoint
-- itself goes through the wall (Unit:WallAhead), a straight or stand-in leg is dropped for a real route at once and the
-- vehicle brakes until it arrives; a planned leg through a wall is marked bad and planned again.
return function(check)
	local meta = PB.Units.Meta
	local repaths, marked = 0, 0
	local savedMark = PB.Nav.MarkBad
	PB.Nav.MarkBad = function() marked = marked + 1 end
	local function U(why, fallback)
		local u = setmetatable({ Pos = Vector(0, 0, 0), Path = { Vector(3000, 0, 0) }, PathIdx = 1, PathWhy = why, PathFallback = fallback,
			Footprint = 150, RouteTried = {}, T = { Filter = {} }, Id = 1 }, { __index = meta })
		u.Repath = function(self) repaths = repaths + 1 self.PathPending = true end
		u.ReportRoute = function() end
		return u
	end
	TestWall = function(t) return t.endpos.x > 400 and 0.15 or 1 end -- a wall 450 u ahead
	local d = U("direct")
	check(d:WallAhead(10) and repaths == 1 and d.RouteTried.direct, "wall ram: a straight try into a wall is dropped for a planned route at once")
	check(d.WallHoldUntil and d.WallHoldUntil > 10, "wall ram: the vehicle holds (brakes) while the route is planned, instead of ramming")
	check(not d:WallAhead(11) and repaths == 1, "wall ram: not re-planned every probe while the new route is pending")

	local f = U("lane", true)
	check(f:WallAhead(10) and repaths == 2, "wall ram: the stand-in path after a failed search is the same: re-planned, held")
	local p = U("lane", false)
	check(p:WallAhead(10) and marked == 1 and repaths == 3, "wall ram: a planned leg through a wall is marked bad and planned again")

	TestWall = function(t) return 1 end -- the leg to the waypoint is clear: only the hull's corner touched something
	local c = U("lane", false)
	check(not c:WallAhead(10), "wall ram: a clear leg keeps the plain sidestep")
	TestWall = nil
	PB.Nav.MarkBad = savedMark
end
