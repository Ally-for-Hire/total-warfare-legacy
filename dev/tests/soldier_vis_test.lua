-- Soldier visuals (lua/entities/tw_soldier.lua): animated while a human could see it (near, or far but in their view
-- cone), and the weapon aims at the enemy through the model's aim pose parameters.
return function(check, root)
	local saved = { ENT = ENT, CLIENT = CLIENT, ACS = AddCSLuaFile, Pre = util.PrecacheModel, GH = player.GetHumans, TL = util.TraceLine }
	local wall = false
	util.TraceLine = function(d) d.output.Hit = wall return d.output end
	ENT, CLIENT, AddCSLuaFile = {}, false, function() end
	util.PrecacheModel = function() end
	-- Activity ids are engine constants: give the ones the soldier names distinct numbers for the headless run.
	local actNames, madeActs = { "ACT_IDLE", "ACT_RUN", "ACT_WALK", "ACT_IDLE_SMG1", "ACT_IDLE_RIFLE", "ACT_IDLE_ANGRY", "ACT_IDLE_ANGRY_SMG1",
		"ACT_RUN_RIFLE", "ACT_RUN_AIM_RIFLE", "ACT_WALK_RIFLE", "ACT_WALK_AIM_RIFLE", "ACT_GESTURE_RANGE_ATTACK_SMG1", "ACT_GESTURE_RANGE_ATTACK_AR2",
		"ACT_GESTURE_RANGE_ATTACK_SHOTGUN", "ACT_IDLE_ANGRY_SHOTGUN", "ACT_IDLE_SHOTGUN_AGITATED", "ACT_RUN_AIM_SHOTGUN", "ACT_WALK_AIM_SHOTGUN",
		"ACT_RUN_PISTOL", "ACT_WALK_PISTOL", "ACT_IDLE_PISTOL", "ACT_RUN_AIM_PISTOL", "ACT_WALK_AIM_PISTOL", "ACT_IDLE_ANGRY_PISTOL",
		"ACT_GESTURE_RANGE_ATTACK_PISTOL", "ACT_RUN_RPG", "ACT_WALK_RPG", "ACT_IDLE_RPG", "ACT_IDLE_ANGRY_RPG" }, {}
	for i, n in ipairs(actNames) do if _G[n] == nil then _G[n] = 5000 + i madeActs[#madeActs + 1] = n end end
	dofile(root .. "lua/entities/tw_soldier.lua")
	local e = ENT
	local function Human(pos, aim)
		return { Alive = function() return true end, EyePos = function() return pos end, InVehicle = function() return false end, GetAimVector = function() return aim end }
	end
	local humans = { Human(Vector(0, 0, 0), Vector(1, 0, 0)) }
	player.GetHumans = function() return humans end
	local w = TW.SoldierWatched
	check(w(Vector(3000, 0, 0)) and w(Vector(0, 4000, 0)), "soldier anim: animated near a human, whichever way they look")
	check(w(Vector(20000, 2000, 0)) == true, "soldier anim: animated far away while in front of a human")
	check(w(Vector(-20000, 0, 0)) == false and w(Vector(0, 20000, 0)) == false, "soldier anim: not animated far away behind or beside every human")
	check(w(Vector(40000, 0, 0)) == false, "soldier anim: not animated past the view distance")
	wall = true
	check(w(Vector(20000, 2000, 0)) == false and w(Vector(0, 4000, 0)) == false, "soldier lod: a building between the human and the soldier hides it")
	check(w(Vector(2000, 0, 0)) == true, "soldier lod: a soldier right next to a human is always watched")
	wall = false
	TW.WatchAll = true
	check(w(Vector(-20000, 0, 0)) == true, "soldier anim: a test run that watches everything (TW.WatchAll) animates every soldier")
	TW.WatchAll = nil
	local src = io.open(root .. "lua/entities/tw_soldier.lua", "rb") local s = src:read("*a") src:close()
	check(s:find("TW.HumanSees(", 1, true) and not s:find("util.TraceLine(WatchData)", 1, true), "soldier lod: one human-sight test shared with the vehicle LOD")
	if TW.HumanSees then
		-- A driver: seat eye at z 40 behind a crest 100 high at x 1500, looking the other way; a soldier 3000 u ahead
		local savedHumans, savedTrace = player.GetHumans, util.TraceLine
		local seated = true
		local human = { Alive = function() return true end, EyePos = function() return Vector(0, 0, 40) end,
			InVehicle = function() return seated end, GetAimVector = function() return Vector(-1, 0, 0) end }
		player.GetHumans = function() return { human } end
		util.TraceLine = function(t) -- the crest: blocks any line that crosses x 1500 below z 100
			local a, b = t.start, t.endpos
			local f = (1500 - a.x) / (b.x - a.x)
			local z = a.z + (b.z - a.z) * f
			return { Hit = f > 0 and f < 1 and z < 100 }
		end
		local sees = TW.HumanSees(3000, 0, 48, 2500 * 2500, 25000 * 25000, 0.5, 5000 * 5000)
		seated = false
		local onFoot = TW.HumanSees(3000, 0, 48, 2500 * 2500, 25000 * 25000, 0.5, 5000 * 5000)
		player.GetHumans, util.TraceLine = savedHumans, savedTrace
		check(sees and not onFoot, "soldier lod: from a vehicle the driver sees over the hull through his camera, every way round")
	end
	-- The body follows what the legs do: a soldier with a goal that stands still (blocked, arrived, waiting on its path)
	-- plays its stance, not a run on the spot (selftest --watch-all: soldiers treadmilled up to 35 s).
	local acts = {}
	local walker = setmetatable({ GoalRun = true, Wep = { Act = "smg" }, SelectWeightedSequence = function() return 1 end,
		StartActivity = function(_, a) acts[#acts + 1] = a end }, { __index = e })
	walker:MotionAnim(0, 200 * 200)
	check(walker.TW_Moving == true, "soldier motion: moving plays the run")
	walker:MotionAnim(1, 0)
	check(walker.TW_Moving == true, "soldier motion: a moment's stop (turning, a bump) keeps the run")
	walker:MotionAnim(1.5, 0)
	check(walker.TW_Moving == false and walker.CurAct == walker.AnimSet.idle, "soldier motion: standing still 0.4 s with a goal plays the stance")
	walker:MotionAnim(1.7, 200 * 200)
	check(walker.TW_Moving == true and walker.CurAct == walker.AnimSet.run, "soldier motion: moving again plays the run again")
	-- Re-ordered every second while it cannot move (on a cliff face, no path), it keeps standing; 4 s stuck, it is nudged.
	walker:MotionAnim(2, 0) walker:MotionAnim(2.5, 0)
	walker:NewGoalAnim(2.6)
	check(walker.TW_Moving == false, "soldier motion: a new order while standing still does not start a run on the spot")
	local nudged = 0
	walker.HandleStuck = function() nudged = nudged + 1 end
	walker:MotionAnim(6.1, 0)
	check(nudged == 1 and walker.StillSince == nil and walker.GoalChanged == true, "soldier motion: standing still 4 s with a goal is stuck: nudged once, routed afresh next tick, the clock starts again")
	walker.SteerAt = 3
	walker:MotionAnim(20, 0) walker:MotionAnim(24.5, 0)
	check(walker.SteerAt == 3, "soldier motion: the nudge leaves SteerAt to BehaveUpdate (it does arithmetic on it later in the same call)")
	walker.HandleStuck = nil
	local idleOne = setmetatable({ GoalRun = true, Wep = { Act = "smg" }, SelectWeightedSequence = function() return 1 end, StartActivity = function() end }, { __index = e })
	idleOne:NewGoalAnim(10)
	check(idleOne.TW_Moving == true, "soldier motion: a new order to a soldier that was not standing stuck starts its run")
	-- A new soldier stands in its stance from its first frame (it showed the reference T-pose until its first think).
	local started
	local function Any() return function() return -1 end end
	local loco = setmetatable({}, { __index = function() return function() end end })
	local fresh = setmetatable({ loco = loco, AnimSet = false, Wep = false, SelectWeightedSequence = function() return 1 end, StartActivity = function(_, a) started = a end,
		SelectWeapon = function() end, LookupPoseParameter = function() return -1 end }, { __index = function(_, k) return e[k] or Any() end })
	fresh:Initialize()
	check(started ~= nil and fresh.CurAct == started, "soldier spawn: the idle stance starts in Initialize, no T-pose frame")

	-- The weapon is drawn by the client (bonemerged clientside model): the server only names its model, no server prop
	-- (that one floated at the soldier's origin with zero angles on clients).
	local nw, created = {}, 0
	local savedCreate = ents.Create
	ents.Create = function() created = created + 1 return nil end
	local armed = setmetatable({ SetNW2String = function(_, k, v) nw[k] = v end }, { __index = e })
	armed:SelectWeapon("weapon_ar2")
	ents.Create = savedCreate
	check(nw.TWWep == "models/weapons/w_irifle.mdl" and created == 0, "soldier weapon: the server names the model for the client and makes no prop")
	-- One weapon-range table (owner STATE 155, review P1-7): a TW soldier sees as far as the infantry code says
	-- (Inf.WeaponRange, then SetMaxLookDistance on arming or running dry), not a copy of its own.
	if not (TW.Infantry and TW.Infantry.WeaponRange) then TW.Infantry = TW.Infantry or {} dofile(root .. "lua/tw/sv_infantry.lua") end
	check(armed.ViewRange and armed:ViewRange() == TW.Infantry.WeaponRange("weapon_ar2"), "soldier range: by Inf.WeaponRange for its weapon")
	armed:SetMaxLookDistance(1234)
	check(armed:ViewRange() == 1234, "soldier range: what the infantry code set (an AT soldier armed or out of missiles)")
	check(TW.Infantry.WeaponRange("weapon_rpg") == TW.Infantry.WeaponRange("at"), "soldier range: the launcher prop sees as far as an AT soldier")
	local savedEnt = ENT
	ENT, CLIENT = {}, true
	dofile(root .. "lua/entities/tw_soldier.lua")
	check(type(ENT.Draw) == "function", "soldier weapon: the client draws the weapon itself")
	ENT, CLIENT = savedEnt, false

	-- Steering between path updates: the aim point is far ahead on a straight path, but short around a bend, so the
	-- straight line to it does not cut the corner (soldiers ran into corners). An L: 0..100 along x, then along y.
	local l = { GetPositionOnPath = function(_, d) return d <= 100 and Vector(d, 0, 0) or Vector(100, d - 100, 0) end }
	local straight = { GetPositionOnPath = function(_, d) return Vector(d, 0, 0) end }
	check(TW.SoldierAim(straight, 0, Vector(0, 0, 0)).x == 150, "soldier steer: on a straight path it aims well ahead")
	-- Unsticking like a person: soldiers must not sit walking into short walls
	check(TW.SoldierUnstick(function(h) return h <= 20 end) == "nudge", "soldier unstick: nothing at the knee: not a wall, the safe nudge")
	check(TW.SoldierUnstick(function(h) return h <= 44 end) == "hop", "soldier unstick: a chest-high wall is hopped")
	check(TW.SoldierUnstick(function() return true end) == "detour", "soldier unstick: a tall wall is walked round")
	local side = TW.SoldierDetour(Vector(0, 0, 0), Vector(-1, 0, 0), Vector(500, 300, 0), 140)
	check(side and side.y > 100 and side.x < 0, "soldier unstick: it walks along the wall toward the goal's side, off the face")
	local other = TW.SoldierDetour(Vector(0, 0, 0), Vector(-1, 0, 0), Vector(500, -300, 0), 140)
	check(other and other.y < -100, "soldier unstick: the other side when the goal lies that way")
	-- A fort piece along Y at x = 0, 140 long, 40 deep; the soldier on its -x side, in the pocket near its +y end
	local round = TW.SoldierRoundPiece(Vector(-25, 40, 0), Vector(0, 0, 0), Vector(0, 1, 0), 70, 40, Vector(600, 900, 0))
	check(round[1].x <= -75 and math.abs(round[1].y - 40) < 1, "soldier round piece: it first steps straight back out to its own side")
	check(round[2].y >= 120 and round[2].x <= -75, "soldier round piece: then to the corner past the nearer end on the goal's way")
	local far = TW.SoldierRoundPiece(Vector(-25, 40, 0), Vector(0, 0, 0), Vector(0, 1, 0), 70, 40, Vector(600, -900, 0))
	check(far[2].y <= -120, "soldier round piece: the other end when the goal lies that way")
	local aim = TW.SoldierAim(l, 60, Vector(60, 0, 0))
	check(aim.y <= 50, "soldier steer: before a corner it aims short, not across it (aim " .. aim.x .. "," .. aim.y .. ")")

	check(e.FakeWalk == nil, "soldier lod: unseen soldiers walk on the engine (no faked walk: it floated or sank them)")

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

	-- Weapon poses (live probe: combine and citizen models have shotgun aim/angry poses and an AR2 fire gesture).
	local has = {}
	for _, n in ipairs(actNames) do has[_G[n]] = true end
	local function Soldier(act) return { Wep = { Act = act }, SelectWeightedSequence = function(_, a) return has[a] and 1 or -1 end } end
	local sg = e.PickAnims(Soldier("shotgun"))
	check(sg.angry == ACT_IDLE_ANGRY_SHOTGUN and sg.runAim == ACT_RUN_AIM_SHOTGUN and sg.walkAim == ACT_WALK_AIM_SHOTGUN
		and sg.fire == ACT_GESTURE_RANGE_ATTACK_SHOTGUN, "soldier pose: a shotgun is aimed, held and fired as a shotgun")
	check(sg.run == ACT_RUN_RIFLE and sg.walk == ACT_WALK_RIFLE, "soldier pose: a shotgun is carried like a rifle (HL2's own table)")
	check(e.PickAnims(Soldier("ar2")).fire == ACT_GESTURE_RANGE_ATTACK_AR2, "soldier pose: an AR2 fires with the AR2 gesture")
	check(e.PickAnims(Soldier("smg")).fire == ACT_GESTURE_RANGE_ATTACK_SMG1, "soldier pose: an SMG keeps the SMG gesture")
	has[ACT_IDLE_ANGRY_SHOTGUN], has[ACT_GESTURE_RANGE_ATTACK_SHOTGUN] = nil, nil
	sg = e.PickAnims(Soldier("shotgun"))
	check(sg.angry == ACT_IDLE_SHOTGUN_AGITATED and sg.fire == ACT_GESTURE_RANGE_ATTACK_SMG1, "soldier pose: a model without them falls back to the next best")
	for _, n in ipairs(madeActs) do _G[n] = nil end

	ENT, CLIENT, AddCSLuaFile, util.PrecacheModel, player.GetHumans = saved.ENT, saved.CLIENT, saved.ACS, saved.Pre, saved.GH
	util.TraceLine = saved.TL
end
