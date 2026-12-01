-- Minimal-input driving (sv_unit_drive.lua Unit:Drive). The owner's rule: the most control from the fewest inputs. Pressing
-- A or D is bad; W and S should be pressed, and kept held, as few times as possible; braking is free. The real Drive
-- runs on a simple hull model (tracked with neutral steer, tracked without, wheeled) over a route with two corners and
-- a shallow dog-leg. Counted: A/D presses, W/S presses (released -> pressed), and the widest the hull strays from the
-- route line (a road is about two hull widths: straying far is driving into the walls beside it). As in ACF's
-- controller, a held brake overrides everything: nothing turns while braking.
return function(check)
	local meta = TW.Units.Meta
	local dt = 1 / 15
	local function Run(kind, tip)
		local neutral, wheeled = kind == "pivot", kind == "wheels"
		local entry = tip and { ID = "presses-tip" } or nil
		if tip then TW.Units.Hull["presses-tip"] = { TipKmh = tip } end
		local path = { Vector(3000, 0, 0), Vector(3000, 3000, 0), Vector(4500, 3150, 0), Vector(7500, 3150, 0) }
		local u = setmetatable({
			Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(1, 0, 0), YawRate = 0,
			Path = path, PathIdx = 1, Footprint = 300, CanNeutral = neutral, Wheeled = wheeled, NoReverse = true,
			RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0, AvoidUntil = 0, DriveNoted = true, Traits = {}, Diff = {},
			Keys = {}, ReportRoute = function() end, Entry = entry,
		}, { __index = meta })
		u.Act = function(self, name, on) self.Keys[name] = on end
		local yaw, v, yawRate = 0, 0, 0
		local turns, throttles, lastTurn, lastThr, stray, turnKmh = 0, 0, 0, 0, 0, 0
		local line = { Vector(0, 0, 0), path[1], path[2], path[3], path[4] }
		local t = 0
		while t < 120 and not u.Arrived do
			t = t + dt
			u:Drive(t)
			local k = u.Keys
			local turn = k.TurnLeft and 1 or (k.TurnRight and -1 or 0)
			local thr = k.MoveForward and 1 or (k.MoveBack and -1 or 0)
			if turn ~= lastTurn then if turn ~= 0 then turns = turns + 1 end lastTurn = turn end
			if thr ~= lastThr then if thr ~= 0 then throttles = throttles + 1 end lastThr = thr end
			-- Hull: 450 u/s top speed; throttle 150 u/s2, coasting -60, brake -500.
			if k.Brake then v = math.max(0, v - 500 * dt) elseif thr == 1 then v = math.min(450, v + 150 * dt) else v = math.max(0, v - 60 * dt) end
			local rate = 0
			if turn ~= 0 and not k.Brake then
				if neutral then rate = 40 elseif wheeled then rate = math.min(35, v / 12) else rate = math.min(40, 10 + v / 8) end
				if not neutral then v = v * (1 - 0.15 * dt) end -- skid / scrub
			end
			-- Yaw has momentum: the rate follows the command with the time constant the steering anticipates.
			local tau = wheeled and 0.48 or 0.3
			yawRate = yawRate + (turn * rate - yawRate) * math.min(1, dt / tau)
			yaw = yaw + yawRate * dt
			u.YawRate = yawRate
			local r = math.rad(yaw)
			u.Fwd = Vector(math.cos(r), math.sin(r), 0)
			u.Pos = u.Pos + u.Fwd * (v * dt)
			u.Vel = u.Fwd * v
			local near = math.huge
			for i = 1, #line - 1 do
				local a, b = line[i], line[i + 1]
				local bx, by = b.x - a.x, b.y - a.y
				local f = math.max(0, math.min(1, ((u.Pos.x - a.x) * bx + (u.Pos.y - a.y) * by) / (bx * bx + by * by)))
				local dx, dy = u.Pos.x - a.x - bx * f, u.Pos.y - a.y - by * f
				near = math.min(near, math.sqrt(dx * dx + dy * dy))
			end
			stray = math.max(stray, near)
			turnKmh = math.max(turnKmh, v * math.rad(math.abs(yawRate))) -- lateral acceleration, u/s2: what rolls a car
		end
		if tip then TW.Units.Hull["presses-tip"] = nil end
		return u.Arrived, turns, throttles, t, stray, turnKmh
	end
	-- Budgets { A/D presses, W/S presses, s to the goal, u strayed }. Before STATE 193 the same route took 3-4 A/D and
	-- 6-41 W/S presses (W lifted on every speed limit), up to 50 s, and strayed 330-1170 u: corners were driven at
	-- cruise speed and turned at the corner point, overshooting by the turn radius. A car cannot do better than about
	-- 0.41 of its 700 u turn radius on a right angle.
	local budget = { pivot = { 5, 4, 35, 180 }, tracks = { 4, 2, 35, 180 }, wheels = { 4, 2, 32, 300 } }
	for _, kind in ipairs({ "pivot", "tracks", "wheels" }) do
		local ok, turns, throttles, t, stray = Run(kind)
		local b = budget[kind]
		local info = string.format("%s: %d A/D presses, %d W/S presses, %.0f s, strays %.0f u", kind, turns, throttles, t, stray)
		check(ok and turns <= b[1] and throttles <= b[2] and t <= b[3] and stray <= b[4], "presses: " .. info .. " (budget " .. table.concat(b, " / ") .. ")")
	end
	-- A car that rolled over (Unit:LearnTip, tip 14 km/h) still gets there, with well under the plain car's sideways pull.
	local _, _, _, _, _, plainLat = Run("wheels")
	local ok, _, _, t, _, tipLat = Run("wheels", 14)
	check(ok and t <= 60 and tipLat < plainLat * 0.6, string.format("presses: a tipped car turns with %.0f u/s2 sideways (plain %.0f), arrives in %.0f s", tipLat, plainLat, t))
end
