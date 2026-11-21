-- Soldier visuals (lua/entities/pb_soldier.lua): animated while a human could see it (near, or far but in their view
-- cone), and the weapon aims at the enemy through the model's aim pose parameters.
return function(check, root)
	local saved = { ENT = ENT, CLIENT = CLIENT, ACS = AddCSLuaFile, Pre = util.PrecacheModel, GH = player.GetHumans, TL = util.TraceLine }
	local wall = false
	util.TraceLine = function(d) d.output.Hit = wall return d.output end
	ENT, CLIENT, AddCSLuaFile = {}, false, function() end
	util.PrecacheModel = function() end
	dofile(root .. "lua/entities/pb_soldier.lua")
	local e = ENT
	local function Human(pos, aim)
		return { Alive = function() return true end, EyePos = function() return pos end, GetAimVector = function() return aim end }
	end
	local humans = { Human(Vector(0, 0, 0), Vector(1, 0, 0)) }
	player.GetHumans = function() return humans end
	local w = PB.SoldierWatched
	check(w(Vector(3000, 0, 0)) and w(Vector(0, 4000, 0)), "soldier anim: animated near a human, whichever way they look")
	check(w(Vector(20000, 2000, 0)) == true, "soldier anim: animated far away while in front of a human")
	check(w(Vector(-20000, 0, 0)) == false and w(Vector(0, 20000, 0)) == false, "soldier anim: not animated far away behind or beside every human")
	check(w(Vector(40000, 0, 0)) == false, "soldier anim: not animated past the view distance")
	wall = true
	check(w(Vector(20000, 2000, 0)) == false and w(Vector(0, 4000, 0)) == false, "soldier lod: a building between the human and the soldier hides it")
	check(w(Vector(2000, 0, 0)) == true, "soldier lod: a soldier right next to a human is always watched")
	wall = false

	-- Faked walk: an unwatched soldier steps along its path at its speed, faces along it and stops at the end.
	local placed, faced
	local path = { GetCursorPosition = function() return 0 end, GetLength = function() return 1000 end,
		GetPositionOnPath = function(_, d) return Vector(d, 0, 0) end }
	local walker = setmetatable({ GoalRun = false, SetPos = function(_, p) placed = p end, SetAngles = function(_, a) faced = a end,
		loco = { SetVelocity = function() end } }, { __index = e })
	local stopped = 0
	walker.FakeStop = function() stopped = stopped + 1 end
	walker:FakeWalk(10, path)
	walker:FakeWalk(10.5, path)
	check(placed and math.abs(placed.x - 55) < 1 and faced and math.abs(faced.y) < 0.01, "soldier lod: a faked walk moves 110 u/s along the path, facing along it")
	walker.GoalRun = true
	for t = 12, 20 do walker:FakeWalk(t, path) end
	check(stopped == 1 and placed.x == 1000, "soldier lod: a faked walk ends at the path's end")

	local poses = {}
	local bot = setmetatable({ AimYaw = 1, AimPitch = 2, AimYawMin = -60, AimYawMax = 60, AimPitchMin = -45, AimPitchMax = 45,
		GetPos = function() return Vector(0, 0, 0) end, GetAngles = function() return Angle(0, 0, 0) end,
		SetPoseParameter = function(_, k, v) poses[k] = v end }, { __index = e })
	bot.Enemy = { Valid = true, WorldSpaceCenter = function() return Vector(0, 1000, 60) end }
	bot:AimPose()
	check(math.abs(poses.aim_yaw - 60) < 0.01 and math.abs(poses.aim_pitch) < 0.01, "soldier aim: yaw turns toward an enemy to the side (clamped to the model's range)")
	bot.Enemy = { Valid = true, WorldSpaceCenter = function() return Vector(1000, 0, 1060) end }
	bot:AimPose()
	check(math.abs(poses.aim_yaw) < 0.01 and math.abs(poses.aim_pitch + 45) < 0.01, "soldier aim: pitch raises the gun toward an enemy above")
	bot.Enemy = nil
	bot:AimPose()
	check(poses.aim_yaw == 0 and poses.aim_pitch == 0 and bot.Aiming == false, "soldier aim: back to neutral once the enemy is gone")

	ENT, CLIENT, AddCSLuaFile, util.PrecacheModel, player.GetHumans = saved.ENT, saved.CLIENT, saved.ACS, saved.Pre, saved.GH
	util.TraceLine = saved.TL
end
