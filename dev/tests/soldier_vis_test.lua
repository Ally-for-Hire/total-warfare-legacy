-- Soldier visuals (lua/entities/tw_soldier.lua): animated while it is a Body by the Players rule (sv_rules.lua), and
-- the weapon aims at the enemy through the model's aim pose parameters.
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
	-- Animated while the soldier is a Body by the Players rule (sv_rules.lua R.IsBody, level 4): his cell is in some
	-- human's sight now (Now) or soon (Soon), or he stands off the cells. Cells here: x < 5000 is cell 1 (seen now),
	-- 5000-15000 cell 2 (soon), beyond cell 3 (nobody), y = -1 no cell.
	local savedRules, savedKnow = TW.Rules, TW.Know
	TW.Rules = nil
	local rules = dofile(root .. "lua/tw/sv_rules.lua")
	TW.Know = { CellAt = function(x, y) if y == -1 then return nil end return x < 5000 and 1 or x < 15000 and 2 or 3 end }
	local w = TW.SoldierWatched
	-- A path search that cannot arrive walks the whole navmesh: not run twice, and not all in one tick.
	local search, runs, me = TW.SoldierSearch, 0, { GetPos = function() return Vector(0, 0, 0) end }
	local lost = { Compute = function() runs = runs + 1 return false end }
	check(search and search(me, lost, Vector(9000, 0, 0), 100) == "ok" and search(me, lost, Vector(9010, 0, 0), 105) == "dead" and runs == 1,
		"soldier path: a search that failed is not run again from the same ground to the same place")
	check(search and search(me, lost, Vector(9000, 0, 0), 130) == "ok" and runs == 2, "soldier path: it is tried again later")
	local slow = { Compute = function() local t = SysTime() while SysTime() - t < 0.006 do end return true end }
	check(search and search(me, slow, Vector(100, 0, 0), 200) == "ok" and search(me, slow, Vector(700, 0, 0), 200.05) == "wait"
		and search(me, slow, Vector(700, 0, 0), 200.2) == "ok", "soldier path: after a slow search the others wait their turn")
	-- The engine searches the whole mesh and fails when the goal is not a place it can stand, so the search is aimed at
	-- the mesh under the goal, and past a blocked area to an open one beside it.
	do
		local mesh = navmesh
		local function Area(x, blocked, near)
			return { IsValid = function() return true end, IsBlocked = function() return blocked end,
				GetClosestPointOnArea = function() return Vector(x, 0, 0) end, GetAdjacentAreas = function() return near or {} end }
		end
		local at, aimed
		navmesh = { GetNearestNavArea = function() return at end }
		local to = { Compute = function(_, _, goal) aimed = goal return true end }
		at = Area(500, false)
		check(search(me, to, Vector(520, 40, 0), 300) == "ok" and aimed.x == 500 and aimed.y == 0, "soldier path: a goal off the mesh is set onto it")
		at, aimed = Area(1000, true, { Area(1300, true), Area(1100, false), Area(1600, false) }), nil
		check(search(me, to, Vector(1000, 0, 0), 301) == "ok" and aimed.x == 1100, "soldier path: a blocked goal gives way to the open area beside it")
		at, aimed = Area(2000, true, {}), nil
		check(search(me, to, Vector(2000, 0, 0), 302) == "dead" and aimed == nil, "soldier path: with nowhere open near the goal nothing is searched")
		at, aimed = nil, nil
		check(search(me, to, Vector(3000, 7, 0), 303) == "ok" and aimed.y == 7, "soldier path: with no mesh near, the goal is searched as given")
		navmesh = mesh
	end
	-- A navmesh with no visibility data (every cell sees only itself) can't say anyone is unseen.
	check(rules.Blind and rules.Blind({ Ready = true, N = 3, Vis = { { 1 }, { 2 }, { 4 } } }) == true
		and rules.Blind({ Ready = true, N = 3, Vis = { { 7 }, { 7 }, { 4 } } }) == false, "soldier lod: a map with no visibility data hides nobody")
	rules.Viewers = nil
	check(w(Vector(40000, 0, 0)) == true, "soldier anim: before the first decision every soldier is animated (nobody's sight is known)")
	rules.Viewers = { { Now = { 1 }, Soon = { 3 } } } -- words: Now holds cell 1, Soon cells 1 and 2
	check(w(Vector(3000, 0, 0)) and w(Vector(-3000, 0, 0)), "soldier anim: animated in a cell a human sees now, whichever way they look")
	check(w(Vector(9000, 0, 0)) == true, "soldier anim: animated in a cell a human could see soon")
	check(w(Vector(20000, 0, 0)) == false and w(Vector(40000, 0, 0)) == false, "soldier anim: not animated where no human sees or soon could")
	check(w(Vector(40000, -1, 0)) == true, "soldier anim: off the cells, animated (nobody can say he is unseen)")
	TW.WatchAll = true
	check(w(Vector(40000, 0, 0)) == true, "soldier anim: a test run that watches everything (TW.WatchAll) animates every soldier")
	TW.WatchAll = nil
	TW.Rules, TW.Know = savedRules, savedKnow
	local src = io.open(root .. "lua/entities/tw_soldier.lua", "rb") local s = src:read("*a") src:close()
	-- Soldiers use the Players rule; vehicles keep TW.HumanSees until they are rows too (dev/STATE.md, open).
	check(s:find("rules.IsBody(", 1, true) and not s:find("TW.HumanSees(", 1, true) and not s:find("util.TraceLine(WatchData)", 1, true),
		"soldier lod: a soldier's sight test is the Players rule, not a second guess")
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
		-- Watching in the battle cam: what is by the story on screen counts as seen, wherever the body stands.
		local savedCam = TW.Cam
		TW.Cam = { Watchers = { [human] = { Cur = 1, Next = 1 } }, Where = { [1] = Vector(30000, 0, 0) } }
		local onCam = TW.HumanSees(31000, 0, 48, 100, 100, 0.5, 100)
		local offCam = TW.HumanSees(40000, 0, 48, 100, 100, 0.5, 100)
		TW.Cam = savedCam
		check(onCam and not offCam, "soldier lod: the battle cam's view counts as seen")
		player.GetHumans, util.TraceLine = savedHumans, savedTrace
		check(sees and not onFoot, "soldier lod: from a vehicle the driver sees over the hull through his camera, every way round")
	end
	-- The body follows what the legs do: a soldier with a goal that stands still (blocked, arrived, waiting on its path)
	-- plays its stance, not a run on the spot (selftest --watch-all: soldiers treadmilled up to 35 s).
	local acts = {}
	local walker = setmetatable({ GoalRun = true, Wep = { Act = "smg" }, SelectWeightedSequence = function() return 1 end, GetSequence = function() return 1 end,
		StartActivity = function(_, a) acts[#acts + 1] = a end }, { __index = e })
	walker:MotionAnim(0, 200 * 200)
	check(walker.TW_Moving == true, "soldier motion: moving plays the run")
	walker:MotionAnim(1, 0)
	check(walker.TW_Moving == true, "soldier motion: a moment's stop (turning, a bump) keeps the run")
	walker:MotionAnim(1.5, 0)
	check(walker.TW_Moving == false and walker.CurAct == walker.AnimSet.idle, "soldier motion: standing still 0.4 s with a goal plays the stance")
	walker:MotionAnim(1.7, 200 * 200)
	check(walker.TW_Moving == true and walker.CurAct == walker.AnimSet.run, "soldier motion: moving again plays the run again")
	walker:MotionAnim(1.8, 0) walker:MotionAnim(2.3, 0)
	walker:MotionAnim(2.4, 30 * 30)
	check(walker.TW_Moving == false, "soldier motion: a creep just after stopping does not flick him back into a run")
	-- A jump or landing replaces the stance while he has a goal: it is put back.
	local seq = walker.GetSequence
	walker.GetSequence = function() return 7 end
	local before = #acts
	walker:MotionAnim(2.45, 0) walker:MotionAnim(2.9, 0)
	check(#acts > before and acts[#acts] == walker.AnimSet.idle, "soldier motion: a stance replaced by a jump is put back while standing with a goal")
	walker.GetSequence, walker.TW_ActSeq, walker.StillSince = seq, 1, nil
	-- Re-ordered every second while it cannot move (on a cliff face, no path), it keeps standing; 4 s stuck, it is nudged.
	walker:MotionAnim(2, 0) walker:MotionAnim(2.5, 0)
	walker:NewGoalAnim(2.6)
	check(walker.TW_Moving == false, "soldier motion: a new order while standing still does not start a run on the spot")
	local nudged = 0
	walker.HandleStuck = function() nudged = nudged + 1 end
	walker:MotionAnim(6.1, 0)
	check(nudged == 1 and math.abs(walker.StillSince - (6.1 - 0.4)) < 1e-9 and walker.GoalChanged == true, "soldier motion: standing still 4 s with a goal is stuck: nudged once, routed afresh next tick, the clock starts again")
	-- A zombie's idle is sequence 0, and the engine's StartActivity left its walk playing (seen on gm_marsh).
		local playing = 3
		local shambler = setmetatable({ Wep = { Act = "smg" }, SelectWeightedSequence = function() return 0 end, GetSequence = function() return playing end,
			GetSequenceGroundSpeed = function(_, s) return s == 0 and 0 or 80 end, ResetSequence = function(_, s) playing = s end,
			SetPlaybackRate = function() end, StartActivity = function() end }, { __index = e })
		shambler:MotionAnim(0, 200 * 200) shambler:MotionAnim(1, 0) shambler:MotionAnim(1.5, 0)
		check(playing == 0, "soldier motion: standing still never leaves a walking sequence playing")
		walker:NewGoalAnim(6.2)
	check(walker.TW_Moving == false, "soldier motion: the fresh route after a stuck does not start a run on the spot")
	walker.SteerAt = 3
	walker:MotionAnim(20, 0) walker:MotionAnim(24.5, 0)
	check(walker.SteerAt == 3, "soldier motion: the nudge leaves SteerAt to BehaveUpdate (it does arithmetic on it later in the same call)")
	walker.HandleStuck = nil
	local idleOne = setmetatable({ GoalRun = true, Wep = { Act = "smg" }, SelectWeightedSequence = function() return 1 end, GetSequence = function() return 1 end, StartActivity = function() end }, { __index = e })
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
	-- A machine-gun nest's gunner stood empty handed (live: "some combine dont have guns").
	armed:Man("tw_hmg")
	check(nw.TWWep == "models/weapons/w_irifle.mdl", "soldier weapon: a man on a mounted gun still carries his own")
	armed:Man(nil)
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
	-- The NW2 name set at spawn never reached clients for soldiers born out of their sight: they stood empty handed.
	local made, savedModel = nil, ClientsideModel
	ClientsideModel = function(model) made = model end
	ENT.Draw({ DrawModel = function() end, GetNW2String = function(_, _, default) return default end,
		GetTWWepModel = function() return "models/weapons/w_smg1.mdl" end })
	ClientsideModel = savedModel
	check(made == "models/weapons/w_smg1.mdl", "soldier weapon: the gun draws from the soldier's own state when the NW2 name never arrived")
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
	-- A wall in the line of fire: no shot into it, however thin; world right at the target (its footing) is no wall. An
	-- ally the thin line misses but a hull along it touches (arms, weapon) also holds the shot.
	local savedHull, savedFriendly = util.TraceHull, TW.Friendly
	local vecMeta = getmetatable(Vector(0, 0, 0))
	local vecIndex = type(vecMeta.__index) == "table" and vecMeta.__index or vecMeta
	local addedNorm = vecIndex.GetNormalized == nil
	if addedNorm then vecIndex.GetNormalized = function(v) local l = v:Length() return l > 0 and v * (1 / l) or v end end
	do
		local fired, hitFrac, hullHit = 0, 1, nil
		util.TraceLine = function(d)
			local o = d.output
			o.Entity, o.HitWorld, o.Fraction, o.Hit = nil, hitFrac < 1, hitFrac, hitFrac < 1
			return o
		end
		util.TraceHull = function(d) d.output.Entity = hullHit return d.output end
		local ally = { Valid = true }
		TW.Friendly = function(ent) return ent == ally end
		local enemy = { Valid = true, IsPlayer = function() return false end, WorldSpaceCenter = function() return Vector(1000, 0, 64) end }
		local function Shooter()
			return setmetatable({ Enemy = enemy, Wep = { Num = 1, Dmg = 5, Spread = 0.01, Gap = 0.1, Burst = 3, Act = "ar2" }, NextShot = 0,
				SpreadMul = 1, BurstLeft = 3, TW_Ride = true, AnimSet = {}, TW_AmbAt = math.huge,
				GetPos = function() return Vector(0, 0, 0) end, FireBullets = function() fired = fired + 1 end,
				EmitSound = function() end, RestartGesture = function() end }, { __index = e })
		end
		hitFrac = 0.5
		local s1 = Shooter() s1:Shoot(10)
		check(fired == 0 and s1.NextShot > 10, "soldier fire: a wall halfway along the line holds the shot")
		hitFrac = 0.995
		Shooter():Shoot(10)
		check(fired == 1, "soldier fire: world a few units short of the target is its footing, and the shot goes")
		hitFrac = 1
		Shooter():Shoot(10)
		check(fired == 2, "soldier fire: a clear line fires")
		hullHit = ally
		Shooter():Shoot(10)
		check(fired == 2, "soldier fire: an ally the line misses but whose arms reach into it holds the shot")
		-- The cone: the stub reports the ally when its point lies inside a swept box (the line runs along +x at z 60).
		hullHit = nil
		local allyAt
		util.TraceHull = function(d)
			local lo, hi = math.min(d.start.x, d.endpos.x) + d.mins.x, math.max(d.start.x, d.endpos.x) + d.maxs.x
			local inside = allyAt and allyAt.x >= lo and allyAt.x <= hi and math.abs(allyAt.y) <= d.maxs.y
			d.output.Entity = inside and ally or nil
			return d.output
		end
		local function Spread(spread) local s = Shooter() s.Wep.Spread = spread return s end
		allyAt = Vector(900, 20, 64)
		Spread(0.035):Shoot(10)
		check(fired == 2, "soldier fire: an ally 20 u off the line near the target, inside the AR2's spread, holds the shot")
		allyAt = Vector(30, 30, 64)
		Spread(0.035):Shoot(10)
		check(fired == 3, "soldier fire: a squadmate 30 u beside the shooter is outside the cone there, and the shot goes")
		allyAt = Vector(1100, 40, 64)
		Spread(0.035):Shoot(10)
		check(fired == 3, "soldier fire: an ally just behind the target, where a miss flies on, holds the shot")
		allyAt = nil
		local drawn, effects = {}, {}
		local savedFx, savedData = util.Effect, EffectData
		util.Effect = function(name) effects[#effects + 1] = name end
		EffectData = function() return { SetOrigin = function() end, SetNormal = function() end } end
		local function Fire(class)
			local s = Shooter()
			s.NameWeapon = function() end
			s:SelectWeapon(class)
			s.BurstLeft, s.AnimSet = 3, {}
			s.FireBullets = function(_, b) drawn[class] = { b.TracerName, b.Tracer, b.Callback } end
			s:Shoot(10)
			return s
		end
		local ar2, smg = Fire("weapon_ar2"), Fire("weapon_smg1")
		Fire("weapon_crossbow")
		local hit = { Hit = true, HitPos = Vector(0, 0, 0), HitNormal = Vector(0, 0, 1) }
		local dmg = { GetDamage = function() return 1 end }
		drawn.weapon_ar2[3](ar2, hit, dmg)
		drawn.weapon_smg1[3](smg, hit, dmg)
		check(drawn.weapon_ar2[1] == "AR2Tracer" and effects[1] == "AR2Impact" and #effects == 1, "soldier fire: the AR2 draws HL2's pulse tracer and impact")
		check(drawn.weapon_smg1[1] == "tw_tracer" and drawn.weapon_smg1[2] > 0, "soldier fire: the SMG keeps TW's streak")
		check(drawn.weapon_crossbow[2] == 0, "soldier fire: a crossbow bolt draws no tracer")
		util.Effect, EffectData = savedFx, savedData
	end
	util.TraceHull, TW.Friendly = savedHull, savedFriendly
	if addedNorm then vecIndex.GetNormalized = nil end
	for _, n in ipairs(madeActs) do _G[n] = nil end

	ENT, CLIENT, AddCSLuaFile, util.PrecacheModel, player.GetHumans = saved.ENT, saved.CLIENT, saved.ACS, saved.Pre, saved.GH
	util.TraceLine = saved.TL
end
