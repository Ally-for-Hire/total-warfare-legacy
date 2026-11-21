-- Minimal-input driving (sv_unit.lua Unit:Drive). The owner's rule: reach the goal with as few different presses as
-- possible; holding W or S is good, pressing A or D is bad. The real Drive runs on a simple hull model (tracked with
-- neutral steer, tracked without, wheeled) over a route with two corners and a shallow dog-leg, and every change of
-- the turn and throttle commands is counted.
return function(check)
	local meta = PB.Units.Meta
	local dt = 1 / 15
	local function Run(kind)
		local neutral, wheeled = kind == "pivot", kind == "wheels"
		local path = { Vector(3000, 0, 0), Vector(3000, 3000, 0), Vector(4500, 3150, 0), Vector(7500, 3150, 0) }
		local u = setmetatable({
			Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(1, 0, 0), YawRate = 0,
			Path = path, PathIdx = 1, Footprint = 300, CanNeutral = neutral, Wheeled = wheeled, NoReverse = true,
			RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0, AvoidUntil = 0, DriveNoted = true, Traits = {}, Diff = {},
			Keys = {}, ReportRoute = function() end,
		}, { __index = meta })
		u.Act = function(self, name, on) self.Keys[name] = on end
		local yaw, v, yawRate = 0, 0, 0
		local turns, throttles, lastTurn, lastThr = 0, 0, 0, 0
		local t = 0
		while t < 120 and not u.Arrived do
			t = t + dt
			u:Drive(t)
			local k = u.Keys
			local turn = k.TurnLeft and 1 or (k.TurnRight and -1 or 0)
			local thr = k.MoveForward and 1 or (k.MoveBack and -1 or 0)
			if turn ~= lastTurn then if turn ~= 0 then turns = turns + 1 end lastTurn = turn end
			if thr ~= lastThr then throttles = throttles + 1 lastThr = thr end
			-- Hull: 450 u/s top speed; throttle 150 u/s2, coasting -60, brake -500.
			if k.Brake then v = math.max(0, v - 500 * dt) elseif thr == 1 then v = math.min(450, v + 150 * dt) else v = math.max(0, v - 60 * dt) end
			local rate = 0
			if turn ~= 0 then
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
		end
		return u.Arrived, turns, throttles, t
	end
	-- Budgets: three corners need three turns; before this the same route took 17-19 A/D presses and 11-66 W/S changes
	-- (taps every second on straight road, and the throttle pulsing on the turn-speed cap through every corner).
	local budget = { pivot = { 6, 9, 35 }, tracks = { 6, 9, 35 }, wheels = { 4, 13, 40 } }
	for _, kind in ipairs({ "pivot", "tracks", "wheels" }) do
		local ok, turns, throttles, t = Run(kind)
		local b = budget[kind]
		local info = string.format("%s: %d A/D presses, %d W/S changes, %.0f s", kind, turns, throttles, t)
		check(ok and turns <= b[1] and throttles <= b[2] and t <= b[3], "presses: " .. info .. " (budget " .. b[1] .. " / " .. b[2] .. " / " .. b[3] .. " s)")
	end
end
