-- Backing along the route to keep the front to a visible enemy (Unit:ReverseFacing) must still reach the waypoint
-- (ws87 gm_construct: vehicles spawned with the enemy in view across the lake, crept backwards at the 14 km/h reverse
-- cap and drifted away from their waypoint into the water). A car's yaw rate follows its signed speed.
return function(check)
	local meta = PB.Units.Meta
	local dt = 1 / 15
	local function Run(wheeled, wpx, wpy)
		local u = setmetatable({
			Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(0, 1, 0), YawRate = 0,
			Path = { Vector(wpx, wpy, 0) }, PathIdx = 1, Footprint = 300, CanNeutral = not wheeled, Wheeled = wheeled,
			RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0, AvoidUntil = 0, DriveNoted = true, Traits = {}, Diff = {},
			Keys = {}, ReportRoute = function() end, Casemate = false,
			Target = { Visible = true, Point = Vector(0, 2000, 0) }, -- the enemy straight ahead (+y)
		}, { __index = meta })
		u.Act = function(self, name, on) self.Keys[name] = on end
		local yaw, v, yawRate, best, revSeen = 90, 0, 0, math.huge, false
		for i = 1, 900 do
			local t = i * dt
			u:Drive(t)
			local k = u.Keys
			local turn = k.TurnLeft and 1 or (k.TurnRight and -1 or 0)
			local thr = k.MoveForward and 1 or (k.MoveBack and -1 or 0)
			if thr == -1 then revSeen = true end
			if k.Brake then v = v > 0 and math.max(0, v - 500 * dt) or math.min(0, v + 500 * dt)
			elseif thr ~= 0 then v = math.max(-200, math.min(450, v + thr * 150 * dt)) else v = v * (1 - 0.5 * dt) end
			local rate = 0
			if turn ~= 0 and not k.Brake then
				if wheeled then rate = math.max(-35, math.min(35, v / 12)) else rate = 40 end
			end
			yawRate = yawRate + (turn * rate - yawRate) * math.min(1, dt / 0.4)
			yaw = yaw + yawRate * dt
			u.YawRate = yawRate
			local r = math.rad(yaw)
			u.Fwd = Vector(math.cos(r), math.sin(r), 0)
			u.Pos = u.Pos + u.Fwd * (v * dt)
			u.Vel = u.Fwd * v
			local dx, dy = u.Pos.x - wpx, u.Pos.y - wpy
			best = math.min(best, math.sqrt(dx * dx + dy * dy))
			if best < 250 then break end
		end
		return best, revSeen
	end
	for _, c in ipairs({ { true, 0, -1500, "car, waypoint behind" }, { true, 900, -900, "car, waypoint behind right" }, { false, -900, -900, "tank, waypoint behind left" } }) do
		local best, rev = Run(c[1], c[2], c[3])
		check(rev and best < 300, string.format("reverse facing: %s is reached backwards (closest %.0f u, reversed %s)", c[4], best, tostring(rev)))
	end
end
