-- Idle life (sv_infantry_idle.lua): a quiet squad does not stand in a row staring one way; anything happening ends it.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	local inf = TW.Infantry
	local saved = { timer = timer, squads = inf.Squads, spot = inf.SpotAt }
	timer = setmetatable({ Create = function() end }, { __index = saved.timer })
	dofile(root .. "lua/tw/sv_infantry_idle.lua")
	inf.SpotAt = nil

	local function Man(x, y)
		local m = { IsValid = function() return true end, Health = function() return 50 end, GetPos = function() return Vector(x, y, 0) end, Gestures = 0 }
		m.LookupSequence = function(_, name) return name == "CrouchIdle" and 7 or -1 end
		m.SelectWeightedSequence = function() return 3 end
		m.RestartGesture = function(s) s.Gestures = s.Gestures + 1 end
		return m
	end
	local men = { Man(100, 0), Man(0, 100), Man(-100, 0), Man(0, -100), Man(60, 60), Man(-60, -60) }
	local squad = { Pos = Vector(0, 0, 0), Members = men }
	inf.Squads = { squad }
	local kinds, ways, rested = {}, {}, 0
	for second = 1, 600 do
		inf.IdleLife(second * 0.5)
		for _, m in ipairs(men) do
			local idle = m.TW_Idle
			if idle then
				kinds[idle.Kind] = true
				if idle.Seq then rested = rested + 1 end
				if m.TW_IdleLook then ways[math.floor((math.deg(math.atan2(m.TW_IdleLook.y - m:GetPos().y, m.TW_IdleLook.x - m:GetPos().x)) % 360) / 45)] = true end
			end
		end
	end
	local n = 0
	for _ in pairs(ways) do n = n + 1 end
	check(kinds.watch and kinds.rest and kinds.chat and kinds.check, "idle: a quiet squad watches, rests, talks and checks its weapons")
	check(n >= 6 and rested > 0, "idle: they look many ways, not all one")
	local one, other = men[1].TW_IdleAt, men[2].TW_IdleAt
	check(one ~= other, "idle: each on his own clock")
	squad.Alarm = { Until = 1000 }
	inf.IdleLife(400)
	local busy = 0
	for _, m in ipairs(men) do if m.TW_Idle or m.TW_IdleLook then busy = busy + 1 end end
	check(busy == 0, "idle: a shot at the squad ends it at once")

	timer, inf.Squads, inf.SpotAt = saved.timer, saved.squads, saved.spot
end
