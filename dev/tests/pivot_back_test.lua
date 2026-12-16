-- A brake-steer tank (one gearbox for both tracks: no neutral steer) pivots by driving one track round the other, braked:
-- forward with W, which pushes its nose into a wall it faces (live, gm_construct: a carrier ground a wall at heading 0 with
-- its waypoint at 177). Blocked ahead it must pivot backwards (S with the turn keys mirrored) and line up.
-- The model: with W the turn key's own way, with S the other (ACF brake steer); a hull whose nose is on the wall and
-- whose pivot rolls it forward does not turn.
return function(check)
	local meta = TW.Units.Meta
	local dt = 1 / 15
	local WALL_Y = 30 -- the wall across the hull's front
	local function Run(neutral)
		local u = setmetatable({
			Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(0, 1, 0), YawRate = 0,
			Path = { Vector(150, -1500, 0) }, PathIdx = 1, Footprint = 300, CanNeutral = neutral, Wheeled = false,
			RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0, AvoidUntil = 0, DriveNoted = true, Traits = {}, Diff = {},
			Keys = {}, ReportRoute = function() end, Casemate = false,
		}, { __index = meta })
		u.Act = function(self, name, on) self.Keys[name] = on end
		local yaw, yawRate, lined, pushed = 90, 0, nil, 0
		for i = 1, 300 do
			local t = i * dt
			u:Drive(t)
			local k = u.Keys
			local turn = k.TurnLeft and 1 or (k.TurnRight and -1 or 0)
			local thr = k.MoveForward and 1 or (k.MoveBack and -1 or 0)
			local rate, ahead = 0, 0
			if turn ~= 0 and not k.Brake then
				if neutral then rate = turn * 30 elseif thr ~= 0 then rate, ahead = turn * thr * 15, thr * 40 end
			elseif turn == 0 and thr < 0 and not k.Brake then ahead = -100 -- backing straight it rolls (measured)
			end
			-- the nose on the wall: a pivot rolling forward is held there, and the probe sees the block
			if u.Pos.y + 20 >= WALL_Y and ahead > 0 and u.Fwd.y > 0 then
				rate, ahead = 0, 0
				u.BlockT, pushed = t, pushed + 1
			end
			yawRate = yawRate + (rate - yawRate) * math.min(1, dt / 0.3)
			yaw = yaw + yawRate * dt
			u.YawRate = yawRate
			local r = math.rad(yaw)
			u.Fwd = Vector(math.cos(r), math.sin(r), 0)
			u.Pos = u.Pos + u.Fwd * (ahead * dt)
			u.Vel = u.Fwd * ahead
			local want = math.deg(math.atan2(-1500 - u.Pos.y, 150 - u.Pos.x))
			if math.abs(math.NormalizeAngle(want - yaw)) < 40 then lined = t break end
		end
		return lined, pushed
	end
	local lined, pushed = Run(false)
	check(lined and lined < 15, string.format("pivot back: a brake-steer tank facing a wall turns round backwards to its waypoint behind (lined up at %s s, %d ticks on the wall)", tostring(lined and math.floor(lined)), pushed))
	local nLined = Run(true)
	check(nLined and nLined < 10, "pivot back: a neutral-steer tank still turns in place (lined up at " .. tostring(nLined and math.floor(nLined)) .. " s)")
end
