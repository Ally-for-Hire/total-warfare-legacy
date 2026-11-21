-- Liveness watchdog (Unit:NoProgress): a vehicle driving its route is never "stuck", even when the route first leads
-- away from the goal (out of a walled spawn, round a block); a wedged one still times out, and a repath is no progress.
return function(check)
	local meta = PB.Units.Meta
	local function P(x, y) return Vector(x, y, 0) end
	local path = { P(0, -2000), P(2000, -2000), P(4000, -2000), P(6000, -2000), P(8000, 0) }
	local u = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 1 }, { __index = meta })
	local now, stuck = 0, false
	-- 100 s driving away from the goal along the route: a waypoint every 20 s, never closer in a straight line.
	for t = 1, 100 do
		now = t
		u.Pos = P(t * 80, -2000)
		u.PathIdx = math.min(#path, 1 + math.floor(t / 20))
		stuck = stuck or u:NoProgress(now)
	end
	check(not stuck, "stuck watchdog: a vehicle following a route that leads away from its goal is not stuck")

	-- Straight at its goal on a one-waypoint route, slowly (100 u/s, up a hill), checked every slow step (0.5 s): each step
	-- is only 50 u closer than the last, but it is 300 u closer than at its last progress every 3 s. Not stuck.
	local c = setmetatable({ WantsMove = true, Order = { Pos = P(0, 9000) }, Pos = P(0, 0), Path = { P(0, 9000) }, PathIdx = 1 }, { __index = meta })
	local slow = false
	for k = 1, 160 do
		c.Pos = P(0, k * 50)
		slow = slow or c:NoProgress(k * 0.5)
	end
	check(not slow and c.EverMoved, "stuck watchdog: a slow vehicle driving straight at its goal is not stuck")

	-- Wedged: same spot, same waypoint; the route is replaced every 10 s (repaths) and that is not progress.
	local w = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 2 }, { __index = meta })
	local at
	for t = 1, 120 do
		if t % 10 == 0 then w.Path, w.PathIdx = { P(0, -2000), P(2000, -2000) }, 1 end
		if not at and w:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 35, "stuck watchdog: a vehicle that never moves still times out despite repaths (at " .. tostring(at) .. " s)")

	-- Wedged after driving once: every new route starts at its feet, so it "reaches" waypoint 1 seconds after each repath
	-- (a failed reach tool repaths every 18-55 s) while it rocks in place within 150 u. Reaching that waypoint is no progress.
	local r = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 1, EverMoved = true }, { __index = meta })
	at = nil
	for t = 1, 200 do
		local k = t % 25
		if k == 0 then r.Path, r.PathIdx = { P(0, 0), P(0, 2000) }, 1 elseif k == 3 then r.PathIdx = 2 end
		r.Pos = P(150 * math.sin(t * 0.3), 0)
		if not at and r:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 70, "stuck watchdog: a wedged vehicle reaching each new route's first waypoint still times out (at " .. tostring(at) .. " s)")

	-- Recycled for no progress: a type that drove and then wedged twice on this map is not bought here again (PB.Units.Struck).
	local v = PB.Units
	local entry = { Name = "wedger", ID = "wedger" }
	local function Wedge(moved)
		local x = setmetatable({ Id = 9, Entry = entry, EverMoved = moved, StuckTotal = 5, Why = "stuck_driving" }, { __index = meta })
		x.NoProgress = function() return true end
		x.Rescue = function() return false end
		x.ReportRoute, x.ReportSpot, x.Recycle = function() end, function() end, function() end
		return x:SlowWatchdog(100)
	end
	check(Wedge(true) == true and not v.Struck(entry), "stuck watchdog: one wedge is bad luck, the type is still bought")
	Wedge(true)
	check(v.Struck(entry), "stuck watchdog: a type wedged twice on this map is not bought again")
	check(not v.Struck({ Name = "fine" }) and v.Struck({ NeverMoved = 2 }), "stuck watchdog: never moved twice is struck too")
end
