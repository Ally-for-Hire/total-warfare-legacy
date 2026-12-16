-- A paid vehicle is not held by the warm-up (judge, gm_excess_construct_13): models loading cold, veh_warmup was still
-- running at 954 s of a 900 s war, so both sides' first purchases never appeared.
return function(check, root)
	local create, run, saved = timer.Create, nil, TW.Vehicles
	timer.Create = function(name, delay, reps, fn) if name == "TW_VehiclePaste" then run = fn end end
	TW.Vehicles = {}
	local read = file.Read
	file.Read = function() return nil end
	local ok, err = pcall(dofile, root .. "lua/tw/sv_vehicles.lua")
	file.Read, timer.Create = read, create
	local v = TW.Vehicles
	check(ok and run ~= nil, "vehicle queue: the paste timer is there (" .. tostring(err) .. ")")
	if ok and run then
		local running, paste, enabled, now = TW.JobRunning, TW.Paste, TW.CV.Enabled, CurTime
		TW.JobRunning = function(name) return name == "veh_warmup" end
		TW.Paste, TW.CV.Enabled, CurTime = {}, { GetBool = function() return true end }, function() return 1000 end
		local spawned = 0
		v.Decode = function() return {} end
		v.FindSpawnSpot = function() return Vector(0, 0, 0), 0 end
		v.SpawnAsync = function() spawned = spawned + 1 return true end
		v.LastPaste = 0
		v.Enqueue({ Base = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end }, Entry = { ID = "a" }, Yaw = 0 })
		run()
		check(spawned == 1 and #v.Queue == 0, "vehicle queue: a paid vehicle is built while the warm-up is still loading models")
		-- a build nobody may see appear: the nearest clear spot is in view, so the search goes on to one that is not
		local at, refused = nil, 0
		v.FindSpawnSpot = function(_, _, _, _, accept)
			for _, spot in ipairs({ Vector(1, 0, 0), Vector(2, 0, 0) }) do if not accept or accept(spot) then return spot, 0 end end
		end
		v.SpawnAsync = function(_, spot) at = spot return true end
		CurTime = function() return 2000 end
		TW.JobRunning = function() return false end
		TW.Paste, TW.CV.Enabled = {}, { GetBool = function() return true end }
		v.LastPaste = 0
		v.Enqueue({ Base = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end }, Entry = { ID = "b" }, Yaw = 0,
			SpotOK = function(spot) return spot.x == 2 end, OnFail = function() refused = refused + 1 end })
		run()
		check(at ~= nil and at.x == 2 and refused == 0, "vehicle queue: an unseen build takes the next clear spot out of view, not a refusal (" .. refused .. " refused)")
		TW.JobRunning, TW.Paste, TW.CV.Enabled, CurTime = running, paste, enabled, now
	end
	TW.Vehicles = saved
end
