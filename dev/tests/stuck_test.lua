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

	-- Wedged: same spot, same waypoint; the route is replaced every 10 s (repaths) and that is not progress.
	local w = setmetatable({ WantsMove = true, Order = { Pos = P(0, 3000) }, Pos = P(0, 0), Path = path, PathIdx = 2 }, { __index = meta })
	local at
	for t = 1, 120 do
		if t % 10 == 0 then w.Path, w.PathIdx = { P(0, -2000), P(2000, -2000) }, 1 end
		if not at and w:NoProgress(t) then at = t end
	end
	check(at ~= nil and at <= 35, "stuck watchdog: a vehicle that never moves still times out despite repaths (at " .. tostring(at) .. " s)")
end
