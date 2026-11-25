-- Fixes for problems found by playing on a real server: prop protection that rejects owner-less parts, goals a hull
-- cannot reach, casemates, and splash near allies. Runs after sv_unit.lua and sv_acf_guards.lua are loaded.
return function(check, root)
	-- Prop protection owner guard (sv_acf_guards.lua): a nil owner must not delete the part; real owners pass through.
	local meta = {}
	local savedFind, savedValid, savedMsg = FindMetaTable, IsValid, MsgN
	FindMetaTable = function(n) if n == "Entity" then return meta end end
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	MsgN = function() end
	local calls = {}
	function meta.CPPISetOwner(ent, ply)
		calls[#calls + 1] = ply
		if ply == nil then error("attempt to index local 'ply' (a nil value)") end
		return true
	end
	local g = PB.ACFGuards
	g.CPPIGuarded, g.CPPISwallowed = nil, 0
	check(g.InstallCPPI() == true, "cppi guard: installs over a prop protection CPPISetOwner")
	local first = meta.CPPISetOwner
	check(g.InstallCPPI() == true and meta.CPPISetOwner == first, "cppi guard: installing twice does not wrap twice")
	check(meta.CPPISetOwner({}, nil) == true and g.CPPISwallowed == 1, "cppi guard: an owner-less part is kept (error swallowed, counted)")
	local ply = { Valid = true }
	check(meta.CPPISetOwner({}, ply) == true and calls[#calls] == ply, "cppi guard: a real player's call passes straight through")
	local raised = pcall(function()
		meta.CPPISetOwner = nil g.CPPIGuarded = nil
		function meta.CPPISetOwner(_, p) if p ~= nil then error("addon bug") end end
		g.InstallCPPI()
		meta.CPPISetOwner({}, ply)
	end)
	check(raised == false, "cppi guard: errors for real players are not hidden")
	-- Nadmod-like: nil errors, the world entity means "belongs to world".
	local world = { World = true }
	local savedGame = game
	game = { GetWorld = function() return world end }
	meta.CPPISetOwner, g.CPPIGuarded, g.CPPISwallowed, g.CPPIWorld = nil, nil, 0, 0
	local owner
	function meta.CPPISetOwner(_, p) if p == nil then error("nil ply") end owner = p return true end
	g.InstallCPPI()
	check(meta.CPPISetOwner({}, nil) == true and owner == world and g.CPPIWorld == 1 and g.CPPISwallowed == 0,
		"cppi guard: an owner-less part is offered to the world entity when nil is refused")
	game = savedGame
	FindMetaTable, IsValid, MsgN = savedFind, savedValid, savedMsg

	-- Clip modifiers under prop protection (sv_paste.lua ApplyMod): CanTool refuses a player-less paste; clips still apply.
	local savedMods, savedRun = duplicator.EntityModifiers, hook.Run
	local applied, said = 0, 0
	duplicator.EntityModifiers = { proper_clipping = function(ply, ent, data)
		if not hook.Run("CanTool", ply, { Entity = ent }, "proper_clipping") then ply:ChatPrint("no") said = said + 1 return end
		applied = applied + #data
	end }
	hook.Run = function(name) if name == "CanTool" then return false end end -- prop protection: no player, no tool
	PB.Paste.ApplyMod({}, {}, "proper_clipping", { 1, 2 })
	check(applied == 2 and said == 0, "paste: clip modifiers apply on a player-less paste even when prop protection refuses tools")
	check(hook.Run("CanTool") == false, "paste: the tool answer is restored after the clip modifier")
	-- Later hooks from other clip addons get the stand-in as "the player": it must survive player-method calls.
	local seen
	duplicator.EntityModifiers = { proper_clipping = function(ply) seen = ply end }
	PB.Paste.ApplyMod({}, {}, "proper_clipping", {})
	local ok = pcall(function() return seen:IsValid(), seen:IsAdmin(), seen:SteamID(), seen:SomethingElse() end)
	check(ok and seen:IsValid() == false and seen:IsPlayer() == false, "paste: the clip stand-in player answers player methods without erroring")
	-- An ACF part whose ACF mass is not worked out yet: ACF would pass nil to SetMass, so the mass modifier is skipped;
	-- once ACF knows the mass (or the part is user-weighable, or not ACF) the modifier runs as before.
	local massCalls = 0
	duplicator.EntityModifiers = { mass = function() massCalls = massCalls + 1 end }
	PB.Paste.ApplyMod({}, { IsACFEntity = true, ACF = {} }, "mass", { Mass = 50 })
	check(massCalls == 0, "paste: an ACF part without its ACF mass yet skips the mass modifier (ACF would pass nil on)")
	PB.Paste.ApplyMod({}, { IsACFEntity = true, ACF = { Mass = 80 } }, "mass", { Mass = 50 })
	PB.Paste.ApplyMod({}, { IsACFEntity = true, ACF_UserWeighable = true, ACF = {} }, "mass", { Mass = 50 })
	PB.Paste.ApplyMod({}, {}, "mass", { Mass = 50 })
	PB.Paste.ApplyMod({}, { IsACFEntity = true }, "mass", { Mass = 50 }) -- no ACF table: ACF does not replace the mass
	check(massCalls == 4, "paste: the mass modifier runs for ACF parts with a mass or no ACF table, user-weighable parts and props")
	-- Wheels made spherical by ACF's suspension tool store MakeSphericalCollisions; without the Make Spherical addon no one
	-- registers it, and a PB paste left the wheels flat plates (owner test beds: 63 t crawling at 2 u/s).
	duplicator.EntityModifiers = {}
	local phys = { M = 23, Mass = 23, GetMass = function(o) return o.M end, SetMass = function(o, m) o.M = m end, GetMaterial = function() return "rubber" end,
		IsMoveable = function() return true end, EnableMotion = function() end, Wake = function() end, IsValid = function() return true end }
	local wheel = { GetPhysicsObject = function() return phys end, PhysicsInitSphere = function(o, r, mat) o.R, o.Mat = r, mat end,
		SetCollisionBounds = function(o, a) o.Min = a end }
	PB.Paste.ApplyMod({}, wheel, "MakeSphericalCollisions", { radius = 18, mass = 40, enabled = true, noradius = 18 })
	check(wheel.R == 18 and wheel.Mat == "rubber" and phys.M == 40, "paste: spherical wheels stay spherical without the Make Spherical addon")
	local flat = { GetPhysicsObject = function() return phys end, PhysicsInitSphere = function(o) o.R = 1 end, SetCollisionBounds = function() end }
	PB.Paste.ApplyMod({}, flat, "MakeSphericalCollisions", { radius = 18, enabled = false })
	check(flat.R == nil, "paste: a disabled MakeSphericalCollisions leaves the part as it is")
	duplicator.EntityModifiers, hook.Run = savedMods, savedRun

	-- Reach attempts (sv_unit.lua + sv_brain.lua): a stalled attempt switches tool; a replaced order aborts without a lesson.
	local savedNav2 = PB.Nav
	PB.Nav = PB.Nav or {}
	PB.Nav.Request = function() end
	local savedVN = PB.VNav
	PB.VNav = { Ready = false, NeedClass = function() return 2 end }
	local u = setmetatable({ Id = 3, Entry = { Name = "T" }, StuckCount = 0, StuckTotal = 0, RouteTried = {}, Pos = Vector(0, 0, 0),
		Footprint = 150, HalfW = 90, Diff = {}, Id = 3 }, PB.Units.Meta)
	if not (PB.Brain and PB.Brain.New) then dofile(root .. "lua/pb/sv_brain.lua") end
	u.Brain = PB.Brain.New("unit:T", PB.Units.MOVE_TOOLS)
	u:SetOrder({ Type = "attack", Pos = Vector(5000, 0, 0) })
	local first = u.Reach and u.Reach.Key
	check(first ~= nil and u.RouteKey == first, "reach: an order starts an attempt and its tool picks the route")
	u.Reach:Finish("stalled", CurTime())
	u.ReachExclude[first] = true
	u:BeginReach(CurTime())
	check(u.Reach.Key ~= first, "reach: after a stall the next attempt uses another tool")
	local old = u.Reach
	u:SetOrder({ Type = "attack", Pos = Vector(-5000, 0, 0) })
	check(old.Result == "aborted" and u.Brain.Rec.reach[old.Key] == nil, "reach: a replaced order aborts the attempt without recording it")
	u.Reach.Key, u.RouteKey = "direct", "direct"
	u:Repath()
	check(#u.Path == 1 and u.PathWhy == "direct", "reach: the direct tool drives straight at the goal")
	PB.Nav, PB.VNav = savedNav2, savedVN

	-- ACF link accessors: dev keeps links in ACF_LiveData (arrays), master on the entity (sets).
	local sv = IsValid
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	local gBx, t1, t2 = { Valid = true }, { Valid = true }, { Valid = true }
	local dev = { ACF_LiveData = { Gearbox = gBx, Turrets = { t1, t2 } } }
	local master = { Gearbox = gBx, Turrets = { [t1] = true, [t2] = true } }
	local nDev, nMaster = 0, 0
	PB.ACFEach(dev, "Turrets", function() nDev = nDev + 1 end)
	PB.ACFEach(master, "Turrets", function() nMaster = nMaster + 1 end)
	check(PB.ACFLink(dev, "Gearbox") == gBx and PB.ACFLink(master, "Gearbox") == gBx and nDev == 2 and nMaster == 2,
		"acf links: controller links read the same on ACF dev (ACF_LiveData arrays) and master (entity sets)")
	IsValid = sv

	-- Predictive steering: turning momentum is anticipated, so the nose does not overshoot the heading.
	local st = PB.Units.Steer
	local l, r = st({}, 20, 3)
	check(l == true and r == false, "steer: 20 deg to the left from rest turns left")
	l, r = st({ YawRate = 100 }, 20, 3)
	check(l == false and r == true, "steer: already swinging left fast enough to overshoot, it counter-steers")
	l, r = st({ YawRate = 60 }, 20, 3)
	check(l == false and r == false, "steer: momentum alone will reach the heading, it releases the turn")

	-- Casemate detection: the main gun on no turret.
	local turret = { GetClass = function() return "acf_turret" end, GetParent = function() return nil end }
	local hull = { GetClass = function() return "acf_baseplate" end, GetParent = function() return nil end }
	local savedValid2 = IsValid
	IsValid = function(x) return x ~= nil and x ~= NULL end
	local c1 = setmetatable({ Gun1 = { GetParent = function() return hull end } }, PB.Units.Meta)
	local c2 = setmetatable({ Gun1 = { GetParent = function() return turret end } }, PB.Units.Meta)
	check(c1:IsCasemate() == true and c2:IsCasemate() == false, "casemate: a gun parented to the hull is fixed, one on a turret is not")
	-- Turn to fight: a casemate with a visible target in range stops its route; nobody does while retreating.
	c1.Target, c1.Pos, c1.Order = { Visible = true, Point = Vector(3000, 0, 0) }, Vector(0, 0, 0), { Type = "attack" }
	check(c1:TurnToFight(10) == true, "turn to fight: a casemate faces a visible target in range")
	c1.Order.Type = "retreat"
	check(c1:TurnToFight(10) == false, "turn to fight: never while retreating")
	c2.Target, c2.Pos, c2.Order = { Visible = true, Point = Vector(3000, 0, 0), Unit = { Id = 1 } }, Vector(0, 0, 0), { Type = "attack" }
	check(c2:TurnToFight(10) == false, "turn to fight: a turreted unit not under fire keeps driving")
	c2.Target.Unit.Pos = Vector(3000, 0, 0)
	c2.LastHit, c2.LastAttacker, c2.HitFrom = 8, c2.Target.Unit, Vector(3000, 0, 0)
	check(c2:TurnToFight(10) == true, "turn to fight: a turreted unit hit by the target it sees stops to fight")

	-- Face the enemy: back along a route that leads away from a close visible enemy; not when it cannot reverse.
	local savedNA = math.NormalizeAngle
	math.NormalizeAngle = math.NormalizeAngle or function(a) return (a + 180) % 360 - 180 end
	local vm = getmetatable(Vector(0, 0, 0))
	local savedAngle = vm.Angle
	vm.Angle = vm.Angle or function(v) return { y = math.deg(math.atan2(v.y, v.x)), p = 0, r = 0 } end
	local r1 = setmetatable({ Pos = Vector(0, 0, 0), Target = { Visible = true, Point = Vector(-2000, 0, 0) } }, PB.Units.Meta)
	check(r1:ReverseFacing(0, 800) == true, "face enemy: route east, enemy west and close -> back along the route")
	check(r1:ReverseFacing(180, 800) == false, "face enemy: route toward the enemy -> drive forward")
	r1.NoReverse = true
	check(r1:ReverseFacing(0, 800) == false, "face enemy: a vehicle that cannot reverse turns around instead")
	r1.NoReverse, r1.Target.Point = nil, Vector(-9000, 0, 0)
	check(r1:ReverseFacing(0, 800) == false, "face enemy: a far enemy does not make it reverse")
	vm.Angle, math.NormalizeAngle = savedAngle, savedNA

	-- Splash veto: an ally near the aim point holds fire; the target itself and enemies do not.
	local savedHostile, savedList, savedInf = PB.BasesHostile, PB.Units.List, PB.Infantry
	PB.BasesHostile = function(a, b) return a ~= b end
	local me, ally, enemy = setmetatable({ Base = "a", Alive = true }, PB.Units.Meta), { Base = "a", Alive = true, Pos = Vector(1200, 0, 0) }, { Base = "b", Alive = true, Pos = Vector(1000, 0, 0) }
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	PB.Units.List[1], PB.Units.List[2], PB.Units.List[3] = me, ally, enemy
	PB.Infantry = { Squads = {} }
	check(me:FriendNear(Vector(1000, 0, 0), { Unit = enemy }) == true, "splash veto: an ally 200 u from the aim point holds fire")
	ally.Pos = Vector(2000, 0, 0)
	check(me:FriendNear(Vector(1000, 0, 0), { Unit = enemy }) == false, "splash veto: no ally near the aim point, fire")
	PB.BasesHostile, PB.Infantry, IsValid = savedHostile, savedInf, savedValid2
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	for i, x in ipairs(savedList and {} or {}) do PB.Units.List[i] = x end

	-- Dormancy (Unit:Sleep): a calm parked vehicle freezes its free parts, stops engines and turrets, skips its lanes;
	-- an order, a hit or being moved wakes it and restores exactly what sleeping changed.
	local savedSleepCV, savedCurTime = PB.CV.UnitSleep, CurTime
	local on = true
	PB.CV.UnitSleep = { GetBool = function() return on end }
	local clock = 100
	CurTime = function() return clock end
	local function Part(motion, parent)
		local ph = { Motion = motion, Valid = true }
		function ph:IsMotionEnabled() return self.Motion end
		function ph:EnableMotion(b) self.Motion = b end
		function ph:Wake() self.Woke = true end
		return { Valid = true, Ph = ph, GetPhysicsObject = function(e) return e.Ph end, GetParent = function() return parent end }
	end
	local plate = Part(true)
	plate.GetPos = function() return plate.At end
	plate.At = Vector(0, 0, 0)
	plate.WaterLevel = function() return 0 end
	local wheel, welded, child = Part(true), Part(false), Part(true, plate)
	local inputs = {}
	local function Dev(name) return { Valid = true, TriggerInput = function(_, k, v) inputs[name .. k] = v end } end
	local eng, tur = Dev("eng"), Dev("tur")
	local ctl = { Valid = true, ProcessDrivetrain = function() inputs.drive = (inputs.drive or 0) + 1 end, ProcessGuns = function() end,
		CFW_GetContraption = function() return nil end }
	local s = setmetatable({ Id = 9, Entry = { Name = "S" }, Activated = true, Alive = true, Baseplate = plate, Ctrl = ctl,
		T = { Engines = { [eng] = true }, ACF_LiveData = { Turrets = { tur } } }, Ents = { plate, wheel, welded, child }, Actions = {},
		Pos = Vector(0, 0, 0), InHold = true, Order = { Type = "defend", Pos = Vector(0, 0, 0) }, RecoverUntil = 0, HaltUntil = 0,
		YieldUntil = 0, FlipTime = 0, LastHit = 0, ThreatTime = nil, NextSlow = 0, NextFast = 0, NextDrive = 0 }, PB.Units.Meta)
	check(s:CanSleep(clock) == true, "sleep: a calm holding vehicle may go dormant")
	s.Target = {}
	check(s:CanSleep(clock) == false, "sleep: never with a target")
	s.Target, s.ThreatTime, s.ThreatPt, s.ThreatSpot, s.ThreatBy = nil, clock - 5, Vector(500, 0, 0), Vector(0, 0, 0), false
	check(s:CanSleep(clock) == false, "sleep: never right after being hit")
	s.ThreatTime = nil
	on = false
	check(s:CanSleep(clock) == false, "sleep: pb_unit_sleep 0 keeps it awake")
	on = true
	s:Sleep(clock)
	check(s.Dormant == true and plate.Ph.Motion == false and wheel.Ph.Motion == false, "sleep: free moving parts are frozen")
	local moved = 0
	for _, r in ipairs(s.Frozen) do if r.Moved then moved = moved + 1 end end
	check(welded.Ph.Motion == false and moved == 2 and child.Ph.Motion == true, "sleep: parts already frozen and parented parts are left alone")
	check(inputs.engActive == false and inputs.turActive == false and s.Actions.Brake == true, "sleep: engines and turrets off, brakes on")
	-- Asleep, the pump runs no lanes: only DormantSlow once a second.
	local lanes = 0
	s.Fast, s.DriveStep = function() lanes = lanes + 1 end, function() lanes = lanes + 1 end
	s.Sense = function() end
	s.NextSlow = clock
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	PB.Units.List[1] = s
	PB.Sched.UnitPump(clock)
	check(lanes == 0 and s.NextSlow == clock + 1 and s.Dormant, "sleep: the pump skips aim and drive while dormant")
	s:SetOrder(nil)
	check(s.Dormant == false and plate.Ph.Motion == true and wheel.Ph.Motion == true and welded.Ph.Motion == false,
		"wake: a new order unfreezes exactly the parts sleep froze")
	check(inputs.engActive == true and inputs.turActive == true and PB.Units.Wakes.order >= 1, "wake: engines and turrets back on, counted by reason")
	s.Order, s.InHold = { Type = "defend", Pos = Vector(0, 0, 0) }, true
	s:Sleep(clock)
	plate.At = Vector(200, 0, 0)
	s:DormantSlow(clock + 1)
	check(s.Dormant == false, "wake: a dormant vehicle that was moved (pushed, physgunned) wakes")
	s.Sense = function(u) u.Target = {} end
	s.Pos, plate.At = Vector(0, 0, 0), Vector(0, 0, 0)
	s.Target = nil
	s:Sleep(clock)
	s:DormantSlow(clock + 1)
	check(s.Dormant == false, "wake: a dormant vehicle that sees a target wakes")
	PB.CV.UnitSleep, CurTime = savedSleepCV, savedCurTime
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end

	-- Fast lane gating: calm turrets rest at 2 Hz, guns are processed only while a trigger is held (and once after).
	local aims, guns = 0, 0
	local fc = { Valid = true, ProcessTurrets = function() aims = aims + 1 end, ProcessGuns = function() guns = guns + 1 end,
		GetShiftTime = function() return 500 end, ProcessDrivetrainLowFreq = function() end }
	local fp = { Valid = true, GetPos = function() return Vector(0, 0, 0) end, GetVelocity = function() return Vector(0, 0, 0) end }
	local fTur = { Valid = true, TriggerInput = function(t, k, v) if k == "Active" then t.On = v end end }
	local f = setmetatable({ Baseplate = fp, Ctrl = fc, T = { ACF_LiveData = { Turrets = { fTur } } }, Actions = {}, NextShift = math.huge, TurretsOn = true }, PB.Units.Meta)
	f.ComputeAim = function() return Vector(1, 0, 0) end
	f.UpdateFire = function(u) u.Actions.Fire1 = u.Shooting or false end
	local savedDebug = PB.CV.Debug
	PB.CV.Debug = { GetBool = function() return false end }
	for i = 0, 9 do f:Fast(200 + i * 0.1) end
	check(aims == 2 and guns == 0, "fast: a calm vehicle rests its turrets at 2 Hz and never runs the gun handler")
	aims = 0
	f.RestAt = nil
	for i = 0, 24 do f:Fast(210 + i * 0.1) end -- a fresh calm spell: 2 s of rest aiming, then the turrets go off
	check(f.TurretsOn == false and fTur.On == false and aims <= 5, "fast: calm for 2 s, the turrets are switched off (no ACF slew)")
	aims = 0
	for i = 0, 9 do f:Fast(213 + i * 0.1) end
	check(aims == 0, "fast: switched-off turrets are not aimed")
	f.Target = {}
	f:Fast(215)
	check(f.TurretsOn == true and fTur.On == true, "fast: a target switches the turrets on at once")
	aims = 0
	for i = 0, 9 do f:Fast(201 + i * 0.1) end
	check(aims == 10, "fast: with a target the turrets aim every Fast")
	f.Shooting = true
	f:Fast(202) f:Fast(202.1)
	f.Shooting = false
	f:Fast(202.2) f:Fast(202.3)
	check(guns == 3, "fast: guns are processed while firing and once after the release")
	PB.CV.Debug = savedDebug

	-- Impact type guard: owner-less PB parts are props to ACF ballistics (they were "World": no damage at all).
	local savedACF = ACF
	ACF = { Ballistics = { GetImpactType = function(tr, e) return tr.HitWorld and "World" or (e.Owner and "Prop" or "World") end } }
	check(PB.ACFGuards.InstallImpact() == true, "impact guard: installs over ACF's GetImpactType")
	local imp = ACF.Ballistics.GetImpactType
	check(imp({}, { PB_Unit = {}, Valid = true }) == "Prop", "impact guard: a hit on an owner-less PB vehicle part is a prop impact")
	check(imp({}, { Valid = true }) == "World" and imp({}, { Owner = 1, Valid = true }) == "Prop", "impact guard: other entities keep ACF's answer")
	check(imp({ HitWorld = true }, { PB_Unit = {}, Valid = true }) == "World", "impact guard: a world hit stays a world hit")
	check(PB.ACFGuards.InstallImpact() == true and ACF.Ballistics.GetImpactType == imp, "impact guard: installing twice does not wrap twice")
	ACF = savedACF

	-- ComputeAim in numbers gives the old vector formula's point (lead x2, own motion, drop; dispersion off).
	do
		local savedACF = ACF
		ACF = { Gravity = Vector(0, 0, -600) }
		local a = setmetatable({ Pos = Vector(0, 0, 0), Vel = Vector(100, 0, 0), MuzzleVel = 30000, UsesFCS = false, NextAimRoll = math.huge,
			AimOffset = Vector(), AimOffsetTarget = Vector(), Diff = { Lead = 0.8, AimError = 0, Settle = 1 },
			Target = { Point = Vector(9000, 3000, 100), Visible = true, Unit = { Activated = false, Vel = Vector(-200, 300, 0) } } }, PB.Units.Meta)
		local got = a:ComputeAim(5)
		local m, p, tv, mv = Vector(0, 0, 70), Vector(9000, 3000, 100), Vector(-200, 300, 0), Vector(100, 0, 0)
		local t = m:Distance(p) / 30000
		local pred = p
		for _ = 1, 2 do pred = p + tv * (t * 0.8) pred = pred - mv * t t = m:Distance(pred) / 30000 end
		pred = pred + Vector(0, 0, 1) * (0.5 * 600 * t * t * (1 + t * 0.12))
		check(math.abs(got.x - pred.x) < 1e-6 and math.abs(got.y - pred.y) < 1e-6 and math.abs(got.z - pred.z) < 1e-6,
			"aim: the allocation-free ComputeAim gives the vector formula's point")
		check(a:ComputeAim(6) == got, "aim: the aim point is one Vector per unit, rewritten each call")
		-- With no target the turret rests on the threat point, or forward; either is one Vector per unit, rewritten.
		local bp = { Valid = true, IsValid = function() return true end, GetForward = function() return Vector(0, 1, 0) end,
			WorldSpaceCenter = function() return Vector(5, 6, 7) end }
		local r = setmetatable({ Pos = Vector(10, 20, 30), Baseplate = bp, WatchAt = math.huge }, PB.Units.Meta)
		local fwd = r:ComputeAim(5)
		check(fwd.x == 10 and fwd.y == 3020 and fwd.z == 90, "aim: with nothing to aim at the turret rests 3000 u forward, 60 u up")
		r.ThreatPt, r.ThreatSpot = Vector(500, 0, 0), Vector(10, 20, 30)
		local thr = r:ComputeAim(6)
		check(thr.x == 500 and thr.z == 60 and r.ThreatPt.z == 0, "aim: a standing threat is aimed 60 u above its point, the point untouched")
		check(thr == fwd, "aim: the resting aim is one Vector per unit, rewritten each call")
		local c = PB.Units.AimPointFor({ Diff = {} }, { Unit = { KeyParts = {}, Baseplate = bp } })
		check(c.x == 5 and c.y == 6 and c.z == 37, "aim: a vehicle is aimed 30 u above its hull centre")
		ACF = savedACF
	end

	-- Watching: the turret faces the nearest fresh AI contact its side knows of; never a player, never a stale contact.
	do
		local savedIntel, savedER = PB.Intel, PB.CV.EngageRange
		local mem = {
			a = { x = 3000, y = 0, z = 0, Seen = 95 },             -- AI contact, fresh
			p = { x = 500, y = 0, z = 0, Seen = 100, Player = true }, -- a player: nearer, but never watched
			o = { x = 1000, y = 0, z = 0, Seen = 10 },             -- stale
		}
		PB.Intel = { For = function() return { Mem = mem } end }
		PB.CV.EngageRange = { GetFloat = function() return 9000 end }
		local wu = setmetatable({ Base = { Valid = true }, Pos = Vector(0, 0, 0) }, PB.Units.Meta)
		local w = wu:WatchPoint(100)
		check(w and w.x == 3000 and w.z == 60, "watch: the nearest fresh AI contact, not a nearer player or a stale one")
		mem.a = nil
		wu.WatchAt = 0
		check(wu:WatchPoint(101) == nil, "watch: nothing fresh in range, nothing to watch (turrets rest and switch off)")
		PB.Intel, PB.CV.EngageRange = savedIntel, savedER
	end

	-- Bounding overwatch: a vehicle a bound ahead of its advancing friends on its objective near contact halts to cover; it
	-- covers while they close and moves on once one passes it, so the turn passes by position, not by a clock. A friend that
	-- stops closing (wedged) frees it. Alone or far from contact, never.
	do
		local zn = {}
		local goal = Vector(10000, 0, 0)
		local function V(id, x) return setmetatable({ Id = id, Alive = true, Base = "a", Pos = Vector(x, 0, 0), ThreatTime = 95,
			ThreatPt = Vector(x + 3000, 0, 0), ThreatSpot = Vector(x, 0, 0), ThreatBy = false,
			Order = { Type = "capture", Zone = zn, Pos = goal } }, PB.Units.Meta) end
		local function Step(t, ...) for _, u in ipairs({ ... }) do u.ThreatTime, u.ThreatSpot = t - 1, u.Pos u:Platoon(t) end end
		local a, b = V(1, 0), V(2, -300)
		for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
		PB.Units.List[1], PB.Units.List[2] = a, b
		Step(100, a, b)
		check(not a.Overwatch and not b.Overwatch, "overwatch: friends within a bound of each other both advance")
		a.Pos, b.Pos = Vector(1000, 0, 0), Vector(-200, 0, 0)
		Step(101, a, b)
		check(a.Overwatch and not b.Overwatch, "overwatch: a bound ahead of its friend, the leader halts to cover; the friend moves up")
		b.Pos = Vector(200, 0, 0)
		Step(102, a, b)
		check(a.Overwatch, "overwatch: the leader covers while its friend closes")
		Step(103, a, b)
		check(not a.Overwatch, "overwatch: a friend that stopped closing (wedged) frees the leader")
		Step(104, a, b)
		check(not a.Overwatch, "overwatch: a friend that is not advancing never makes the leader halt again")
		b.Pos = Vector(700, 0, 0) Step(105, a, b)
		a.Pos, b.Pos = Vector(1100, 0, 0), Vector(1900, 0, 0) Step(106, a, b)
		check(b.Overwatch and not a.Overwatch, "overwatch: once the friend is a bound ahead the turn passes: it covers, the old leader moves")
		a.ThreatTime, a.Watch, a.Target = -99, nil, nil
		a.Pos = Vector(5000, 0, 0)
		check(a:Platoon(120) == false and a:Platoon(122) == false, "overwatch: no contact, no halting")
		PB.Units.List[2] = nil
		b.BoundAt = 0
		Step(130, b) Step(132, b)
		check(not b.Overwatch, "overwatch: a vehicle alone never halts")
		b.Order.Type = "defend"
		check(b:Platoon(140) == false, "overwatch: only while advancing on a capture")
		PB.Units.List[1] = nil
		-- Out of contact the platoon keeps together: one far ahead of its rearmost closing friend closes up (slows), a friend
		-- that is not closing is never waited for, and a vehicle alone is never slowed.
		local c, d = V(3, 3000), V(4, 1000)
		c.ThreatPt, d.ThreatPt = nil, nil
		PB.Units.List[1], PB.Units.List[2] = c, d
		local function Calm(t, ...) for _, u in ipairs({ ... }) do u.ThreatTime = nil u:Platoon(t) end end
		Calm(200, c, d) d.Pos = Vector(1100, 0, 0) Calm(201, c, d) Calm(202, c, d)
		check(c.Closing and not c.Overwatch and not d.Closing, "platoon: 2000 u ahead of a closing friend, the leader closes up without halting")
		check(PB.Units.Meta.Tactic(c, 202) == PB.TacticIdx["column"], "platoon: travelling with friends shows as column")
		d.Pos = Vector(2300, 0, 0) Calm(203, c, d) Calm(204, c, d)
		check(not c.Closing, "platoon: once the friend is near, the leader drives on")
		d.Pos = Vector(-2000, 0, 0) Calm(205, c, d) Calm(206, c, d) Calm(207, c, d)
		check(not c.Closing, "platoon: a friend that is not closing is never waited for")
		PB.Units.List[2] = nil
		Calm(210, c) Calm(212, c)
		check(not c.Closing and (c.PlatFriends or 0) == 0, "platoon: alone, never slowed")
		PB.Units.List[1] = nil
		local dsrc = io.open(root .. "lua/pb/sv_unit_drive.lua"):read("*a")
		check(dsrc:find("self.Closing", 1, true) ~= nil, "platoon: the drive caps a closing-up vehicle's speed")
		local src = io.open(root .. "lua/pb/sv_unit_sense.lua"):read("*a")
		check(not src:find("BOUND_DT", 1, true) and not src:find("math.floor(now /", 1, true), "overwatch: turns pass by position, no bound clock")
	end

	-- Health by events (dev/docs/MODEL.md G2): a removed part takes its recorded mass off its unit once.
	local MU = { Alive = true, MassNow = 1000 }
	local mp = { PB_Unit = MU, PB_Mass = 200 }
	hook.Run("EntityRemoved", mp)
	hook.Run("EntityRemoved", mp)
	check(MU.MassNow == 800 and mp.PB_Mass == nil, "health: a removed part subtracts its mass exactly once")

	-- Ghost travel (pb_ghost_travel): unseen and calm, a vehicle on a real route is carried along it frozen at its ride
	-- height; a human coming near settles it on clear ground and makes it real again.
	local savedGhostCV, savedSleepCV2, savedCT2, savedTL, savedHumans = PB.CV.GhostTravel, PB.CV.UnitSleep, CurTime, util.TraceLine, player.GetHumans
	local ghostOn = true
	PB.CV.GhostTravel = { GetBool = function() return ghostOn end }
	PB.CV.UnitSleep = { GetBool = function() return true end }
	local savedRescueCV, rescueOn = PB.CV.UnseenRescue, false
	PB.CV.UnseenRescue = { GetBool = function() return rescueOn end }
	local gClock = 500
	CurTime = function() return gClock end
	util.TraceLine = function(t) -- flat ground at z = 0 everywhere
		local o = t.output or {}
		o.Hit, o.HitPos, o.HitNormal = true, Vector(t.start.x, t.start.y, 0), Vector(0, 0, 1)
		return o
	end
	local humans = {}
	player.GetHumans = function() return humans end
	local function GPart(x, y, z, yaw, parent)
		local e = { Valid = true, P = Vector(x, y, z), A = { p = 0, y = yaw or 0, r = 0 } }
		local ph = { Motion = true, Valid = true }
		function ph:IsMotionEnabled() return self.Motion end
		function ph:EnableMotion(b) self.Motion = b end
		function ph:Wake() end
		e.Ph = ph
		function e:GetPhysicsObject() return self.Ph end
		function e:GetParent() return parent end
		function e:GetPos() return Vector(self.P.x, self.P.y, self.P.z) end
		function e:SetPos(v) self.P = Vector(v.x, v.y, v.z) end
		function e:GetAngles() return { p = self.A.p, y = self.A.y, r = self.A.r } end
		function e:SetAngles(a) self.A = { p = a.p, y = a.y, r = a.r } end
		function e:GetForward() local y = self.A.y return { Angle = function() return { y = y } end } end
		function e:WaterLevel() return 0 end
		return e
	end
	local gp = GPart(0, 0, 50, 0)
	local gw = GPart(0, 60, 20, 0)
	local gt = GPart(0, 0, 90, 0, gp) -- turret, parented: follows the plate by itself
	local gCtl = { Valid = true, ProcessDrivetrain = function() end, ProcessGuns = function() end, CFW_GetContraption = function() return nil end }
	local g = setmetatable({ Id = 11, Entry = { Name = "G" }, Activated = true, Alive = true, Baseplate = gp, Ctrl = gCtl,
		T = { Engines = {}, ACF_LiveData = { Turrets = {} } }, Ents = { gp, gw, gt }, Actions = {}, HalfW = 80,
		Pos = Vector(0, 0, 50), WantsMove = true, Order = { Type = "capture", Pos = Vector(1000, 1000, 0) }, PathWhy = "lane",
		Path = { Vector(1000, 0, 8), Vector(1000, 1000, 8) }, PathIdx = 1, RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0,
		FlipTime = 0, LastHit = 0, NextSlow = 0 }, PB.Units.Meta)
	g.Sense = function() end
	ghostOn = false
	check(g:CanGhost(gClock) == false, "ghost: off by default (pb_ghost_travel 0)")
	ghostOn = true
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(3000, 0, 0) end }
	check(g:CanGhost(gClock) == false, "ghost: never with a player within 7000 u")
	humans[1] = nil
	check(g:CanGhost(gClock) == true, "ghost: calm, on a lane route, nobody near")
	g.PathFallback = true
	check(g:CanGhost(gClock) == false, "ghost: never on a straight-line guess (no route)")
	g.PathFallback = false
	g:StartGhost(gClock)
	check(g.Ghost and g.Dormant and gp.Ph.Motion == false and g.RideH == 50 and #g.GhostSet == 2, "ghost: frozen, ride height measured, free parts carried")
	gClock = gClock + 1
	g:GhostStep(gClock)
	check(math.abs(gp.P.x - 250) < 1e-6 and gp.P.z == 50 and math.abs(gw.P.x - 250) < 1e-6 and gw.P.y == 60 and gw.P.z == 20,
		"ghost: one second carries the whole vehicle 250 u along the route, layout kept, at ride height")
	check(gt.P.x == 0, "ghost: parented parts are left to follow their parent")
	for _ = 1, 3 do gClock = gClock + 1 g:GhostStep(gClock) end
	check(g.PathIdx == 2 and math.abs(gp.P.x - 1000) < 1e-6, "ghost: reaches a waypoint and moves on to the next")
	gClock = gClock + 1
	g:GhostStep(gClock)
	check(math.abs(gp.A.y - 45) < 1e-6 and math.abs(gw.A.y - 45) < 1e-6, "ghost: turns toward the next leg at a tank's turn rate, every part with it")
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(1000, 2000, 0) end }
	g:DormantSlow(gClock + 1)
	check(g.Dormant == false and g.Ghost == false and gp.Ph.Motion == true and gw.Ph.Motion == true and math.abs(gp.P.z - 56) < 1e-6,
		"ghost: a player coming near settles it on the ground (ride height + 6) and makes it real")
	check(PB.Units.Wakes.near >= 1, "ghost: the wake is counted as near")
	-- Arrival as a ghost: arrives, holds, real again.
	humans[1] = nil
	g.WantsMove, g.Path, g.PathIdx, g.Arrived, g.InHold = true, { Vector(gp.P.x, gp.P.y + 100, 8) }, 1, false, false
	g.Pos = gp:GetPos()
	g:StartGhost(gClock)
	gClock = gClock + 1
	g:GhostStep(gClock)
	check(g.Arrived == true and g.InHold == true and g.Dormant == false, "ghost: arriving holds the goal and turns real")
	-- A road the ground trace passes through (a prop road over a void on gm_bigcity): the hit far below the route is not
	-- ground. Stepping from its own height, a ghost walked down floor by floor and out of the world.
	gp.P, gw.P = Vector(0, 0, 50), Vector(0, 60, 20)
	g.Pos, g.Path, g.PathIdx, g.Arrived, g.InHold, g.WantsMove = Vector(0, 0, 50), { Vector(1000, 0, 8), Vector(2000, 0, 8) }, 1, false, false, true
	g:StartGhost(gClock)
	local flat = util.TraceLine
	util.TraceLine = function(t) local o = t.output or {} o.Hit, o.HitPos = true, Vector(t.start.x, t.start.y, -1700) return o end
	for _ = 1, 3 do gClock = gClock + 1 g:GhostStep(gClock) end
	util.TraceLine = flat
	check(math.abs(gp.P.z - 58) < 1e-6 and g.Ghost, "ghost: a ground hit far below the route is ignored (rides at the route's height)")
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(gp.P.x, 2000, 0) end }
	util.TraceLine = function(t) local o = t.output or {} o.Hit, o.HitPos = true, Vector(t.start.x, t.start.y, -1700) return o end
	g:DormantSlow(gClock + 1)
	util.TraceLine = flat
	humans[1] = nil
	check(g.Ghost == false and math.abs(gp.P.z - 64) < 1e-6, "ghost: settling over a road the trace passes through stays at the route's height (+ 6)")
	-- No clear spot in the world anywhere near (inside a building block): back where it started ghosting, not set down blind.
	gp.P, gw.P = Vector(0, 0, 50), Vector(0, 60, 20)
	g.Pos, g.Path, g.PathIdx, g.Arrived, g.InHold, g.WantsMove = Vector(0, 0, 50), { Vector(1000, 0, 8), Vector(2000, 0, 8) }, 1, false, false, true
	g:StartGhost(gClock)
	for _ = 1, 2 do gClock = gClock + 1 g:GhostStep(gClock) end
	local savedIW = util.IsInWorld
	util.IsInWorld = function(p) return p.x < 100 end -- only the start is inside the world
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(gp.P.x, 2000, 0) end }
	g:DormantSlow(gClock + 1)
	humans[1], util.IsInWorld = nil, savedIW
	check(g.Ghost == false and math.abs(gp.P.x) < 1e-6 and math.abs(gp.P.z - 56) < 1e-6, "ghost: with no clear spot in the world it settles back where it started ghosting")
	-- Steep ground everywhere ahead (a mountainside): a ghost keeps the pitch and roll it had, so set down there it tipped
	-- over and rocked in place; it goes back where it started ghosting instead.
	gp.P, gw.P = Vector(0, 0, 50), Vector(0, 60, 20)
	g.Pos, g.Path, g.PathIdx, g.Arrived, g.InHold, g.WantsMove = Vector(0, 0, 50), { Vector(1000, 0, 8), Vector(2000, 0, 8) }, 1, false, false, true
	g:StartGhost(gClock)
	for _ = 1, 2 do gClock = gClock + 1 g:GhostStep(gClock) end
	util.TraceLine = function(t) local o = t.output or {} o.Hit, o.HitPos, o.HitNormal = true, Vector(t.start.x, t.start.y, 0), Vector(0, 0, t.start.x > 100 and 0.5 or 1) return o end
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(gp.P.x, 2000, 0) end }
	g:DormantSlow(gClock + 1)
	humans[1], util.TraceLine = nil, flat
	check(g.Ghost == false and math.abs(gp.P.x) < 1e-6, "ghost: with only steep ground near it settles back where it started ghosting")
	-- Rescue: a stuck vehicle nobody can see is carried to the next clear waypoint on its route instead of re-pasted.
	humans[1] = nil
	gp.P, gp.A, gw.P, gw.A = Vector(0, 0, 50), { p = 0, y = 0, r = 0 }, Vector(0, 60, 20), { p = 0, y = 0, r = 0 }
	g.Pos, g.Path, g.PathIdx, g.EverMoved, g.FlipTime, g.Rescues, g.Dormant, g.Ghost = Vector(0, 0, 50), { Vector(100, 0, 8), Vector(0, 2000, 8), Vector(0, 4000, 8) }, 1, true, 0, 0, false, false
	g.HalfW = 80
	gp.Ph.Motion, gw.Ph.Motion = true, true
	humans[1] = { Alive = function() return true end, GetPos = function() return Vector(1000, 0, 0) end }
	check(g:Rescue(gClock) == false, "rescue: never with a player in sight")
	humans[1] = nil
	g.EverMoved = false
	check(g:Rescue(gClock) == false, "rescue: a vehicle that never moved is recycled (a broken dupe), not carried")
	g.EverMoved, g.FlipTime = true, 2
	check(g:Rescue(gClock) == false, "rescue: not a flipped vehicle")
	g.FlipTime = 0
	check(g:Rescue(gClock) == false, "rescue: off by default (pb_unseen_rescue 0: a teleport is opt-in)")
	rescueOn = true
	check(g:Rescue(gClock) == true, "rescue: an unseen stuck vehicle that has driven is carried on")
	check(math.abs(gp.P.y - 2000) < 1e-6 and math.abs(gp.P.z - 56) < 1e-6 and g.PathIdx == 2 and g.Dormant == false and gp.Ph.Motion == true,
		"rescue: set down at the next clear waypoint 300+ u ahead, on the ground, unfrozen, route index moved on")
	check(math.abs(gp.A.y - 90) < 1e-6 and math.abs(gw.P.x - (-60)) < 1e-6 and math.abs(gw.P.y - 2000) < 1e-6,
		"rescue: faces along the route, parts keep their layout")
	g.Rescues = 2
	check(g:Rescue(gClock) == false, "rescue: at most twice per vehicle, then the normal recycle")
	-- Break contact: three unseen hits -> smoke and a sideways move out of the hidden gun's lane.
	g.Pos, g.Target, g.ThreatDir, g.NextRelocate, g.NextSmoke, g.SmokeUntil = Vector(0, 0, 50), nil, Vector(1, 0, 0), 0, 0, 0
	g.Order, g.UnseenHits, g.UnseenLast = { Type = "defend", Pos = Vector(0, 0, 0) }, 3, gClock
	g.Diff, g.Traits, g.RouteTried, g.Footprint, g.StuckTotal, g.StuckCount = { Flank = false }, { Flank = 1 }, {}, 150, 0, 0
	check(g:BreakContact(gClock) == true and g.SmokeUntil > gClock, "break contact: three unseen hits pop smoke and relocate")
	local np = g.Order.Pos
	check(math.abs(math.abs(np.y) - 700) < 1e-6 and math.abs(np.x + 200) < 1e-6 and g.Order.Relocated, "break contact: sideways to the threat, a little back, as the new hold point")
	check(g:BreakContact(gClock + 1) == false, "break contact: the new spot starts with no unseen hits")
	g.UnseenHits = 3
	check(g:BreakContact(gClock + 1) == true, "break contact: hit three times at the new spot, it moves again at once (no cooldown)")
	check(PB.Units.UnseenHit ~= nil, "break contact: Units.UnseenHit counts hits per spot")
	if PB.Units.UnseenHit then
		local h = { Pos = Vector(0, 0, 0) }
		PB.Units.UnseenHit(h, 10) PB.Units.UnseenHit(h, 10.2) PB.Units.UnseenHit(h, 11) PB.Units.UnseenHit(h, 200)
		check(h.UnseenHits == 3, "break contact: hits at one spot add up however far apart in time; one shell (0.5 s) is one hit")
		h.Pos = Vector(800, 0, 0)
		PB.Units.UnseenHit(h, 201)
		check(h.UnseenHits == 1, "break contact: once it has moved off, the count starts again at the new spot")
	end
	local tsrc = io.open(root .. "lua/pb/sv_unit_tactics.lua"):read("*a")
	check( not tsrc:find("COOLDOWN", 1, true) and not tsrc:find("UNSEEN_WINDOW", 1, true), "break contact: no window, no cooldown")
	g.NextRelocate, g.Target = 0, { Visible = true }
	check(g:BreakContact(gClock + 2) == false, "break contact: never while it can see the target")
	g.Target = nil
	PB.CV.GhostTravel, PB.CV.UnitSleep, CurTime, util.TraceLine, player.GetHumans = savedGhostCV, savedSleepCV2, savedCT2, savedTL, savedHumans
	PB.CV.UnseenRescue = savedRescueCV

	-- Sense (pooled candidates): picks the best visible enemy, keeps its own target record across calls, drops a lost one.
	local sv = {
		Range = PB.CV.EngageRange, Safe = PB.CV.SafeZone, Hostile = PB.BasesHostile, InSafe = PB.InSafeZone,
		InAny = PB.InAnySafeZone, Shielded = PB.SoldierShielded, Inf = PB.Infantry, TL = util.TraceLine, GetAll = player.GetAll,
	}
	PB.CV.EngageRange = { GetFloat = function() return 9000 end }
	PB.CV.SafeZone = { GetBool = function() return true end }
	PB.BasesHostile = function(a, b) return a ~= b end
	local safeAt = nil
	PB.InSafeZone = function(_, p) return safeAt ~= nil and p.x == safeAt end
	PB.InAnySafeZone = function() return false end
	PB.SoldierShielded = function(_, _, p) return safeAt ~= nil and p.x == safeAt end
	player.GetAll = function() return {} end
	util.TraceLine = function(t) local o = t.output or {} o.Fraction, o.Hit, o.Entity = 1, false, nil return o end
	local function Plate(x) return { Valid = true, WorldSpaceCenter = function() return Vector(x, 0, 0) end } end
	local near = { Base = "b", Alive = true, Activated = true, Pos = Vector(2000, 0, 0), Power = 1, Baseplate = Plate(2000), KeyParts = {} }
	local far = { Base = "b", Alive = true, Activated = true, Pos = Vector(8000, 0, 0), Power = 1, Baseplate = Plate(8000), KeyParts = {} }
	local soldier = { Valid = true, GetPos = function() return Vector(1500, 0, 0) end, WorldSpaceCenter = function() return Vector(1500, 0, 40) end, Health = function() return 50 end }
	PB.Infantry = { Squads = { { Base = "b", Members = { soldier } } } }
	local me = setmetatable({ Id = 20, Base = "a", Alive = true, Pos = Vector(0, 0, 0), Diff = { Weakspot = false }, T = { Filter = {} } }, PB.Units.Meta)
	me.Muzzle = function() return Vector(0, 0, 60) end
	me.Gun2 = { Valid = true, Caliber = 7.62, Class = "MG" } -- a coax machine gun: riflemen are worth its fire
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end
	PB.Units.List[1], PB.Units.List[2], PB.Units.List[3] = me, near, far
	safeAt = 1500 -- the soldier is in its own safe zone: never a candidate
	me:Sense(10)
	local t1 = me.Target
	check(t1 ~= nil and t1.Unit == near and t1.Acquired == 10 and t1.Visible == true, "sense: the nearer visible enemy vehicle is the target")
	me:Sense(11)
	check(me.Target == t1 and t1.Acquired == 10 and t1.LastSeen == 11, "sense: the same target keeps its record and acquisition time")
	-- No spawn camping: an enemy vehicle still at home is skipped while it does not fight, taken once it does.
	near.AtHome, me.Target = true, nil
	me:Sense(11.2)
	check(me.Target ~= nil and me.Target.Unit == far, "spawn camp: an idle enemy at its own base is no target; the next enemy is")
	near.Target, me.Target = { Visible = true }, nil
	me:Sense(11.4)
	check(me.Target ~= nil and me.Target.Unit == near, "spawn camp: an enemy at its own base that is fighting is a target")
	near.AtHome, near.Target, me.Target = nil, nil, t1
	safeAt = nil
	near.Pos, near.Baseplate = Vector(9500, 0, 0), Plate(9500)
	me:Sense(12)
	check(me.Target ~= t1 and me.Target.Npc == soldier, "sense: out of range, the next best enemy (a soldier outside its safe zone) is taken")
	check(me.Target.Part == nil and me.Target ~= t1, "sense: a new target is a fresh record, not a pooled candidate")
	soldier.Valid, far.Alive = false, false
	PB.Infantry = { Squads = {} }
	me:Sense(20)
	check(me.Target == nil, "sense: nothing left in range for over 5 s: no target")

	-- Guns above 30 mm are kept for anti-armour soldiers: a vehicle with only a 120 mm gun leaves riflemen alone.
	-- A 120 mm gun also means unlimited range: the far vehicle is a target again, so it is taken out of the picture.
	near.Alive = false
	check(me:EngageRange() == 9000, "range: a machine gun alone keeps pb_engage_range")
	soldier.Valid, me.Gun1, me.Gun2 = true, { Valid = true, Caliber = 120 }, nil
	check(me:EngageRange() > 9000, "range: any gun but a machine gun reaches across the map")
	PB.Infantry = { Squads = { { Base = "b", Members = { soldier } } } }
	me:Sense(30)
	check(me.Target == nil, "sense: a 120 mm gun only: a rifleman is no target")
	soldier.PB_AT = true
	me:Sense(31)
	check(me.Target ~= nil and me.Target.Npc == soldier, "sense: a 120 mm gun only: an anti-armour soldier is a target")
	local gunCan = PB.Units.TestGunMayHit
	check(gunCan(me.Gun1, me.Target) == true and gunCan(me.Gun1, { Npc = { PB_AT = false } }) == false
		and gunCan({ Valid = true, Caliber = 12.7 }, { Npc = {} }) == true and gunCan(me.Gun1, { Unit = near }) == true,
		"fire: a gun above 30 mm fires on anti-armour soldiers and vehicles, not on riflemen; a 12.7 mm gun fires on anyone")
	soldier.PB_AT, soldier.Valid, me.Target = nil, false, nil

	-- Armed player contraptions are targets; one whose ammo runs out is dropped.
	local con = { Ammo = 40 }
	local hull = { Valid = true, Con = con, GetPos = function() return Vector(3000, 0, 0) end,
		WorldSpaceCenter = function() return Vector(3000, 0, 40) end, GetVelocity = function() return Vector(0, 0, 0) end }
	local entry = { Ent = hull, Con = con, Armed = true, Role = "LT" }
	PB.Infantry = { Squads = {}, PlayerTargets = function() return { entry } end, ConHostileTo = function(t) return t.Armed end,
		ConArmed = function(c) return c.Ammo > 0 end, ConOf = function(e) return e.Con end }
	me:Sense(40)
	check(me.Target ~= nil and me.Target.Con == con and me.Target.Ent == hull and me.Target.Visible == true, "sense: an armed player contraption is a target")
	con.Ammo, entry.Armed = 0, false
	me:Sense(43)
	check(me.Target == nil, "sense: a contraption out of ammo is dropped")
	PB.CV.EngageRange, PB.CV.SafeZone, PB.BasesHostile, PB.InSafeZone = sv.Range, sv.Safe, sv.Hostile, sv.InSafe
	PB.InAnySafeZone, PB.Infantry, util.TraceLine, player.GetAll = sv.InAny, sv.Inf, sv.TL, sv.GetAll
	PB.SoldierShielded = sv.Shielded
	for i = #PB.Units.List, 1, -1 do PB.Units.List[i] = nil end

	-- Combat death (Unit:OutOfFight): a vehicle that can no longer fight is a wreck. With depots off (pb_resupply 0):
	-- with them on, running dry is not death (Units.DepotsOn).
	local savedIV, savedResupply = IsValid, rawget(PB.CV, "Resupply")
	PB.CV.Resupply = { GetBool = function() return false end }
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	local function Part(t) t.Valid = true return t end
	local function Fighter(over)
		local p = { Crates = { Part({ Amount = 30 }) }, Engines = { Part({}) }, Weapons = { Part({}) },
			Crews = { Part({ CrewTypeID = "Driver", IsAlive = true }), Part({ CrewTypeID = "Gunner", IsAlive = true }),
				Part({ CrewTypeID = "Commander", IsAlive = true }), Part({ CrewTypeID = "Loader", IsAlive = true }) } }
		for k, v in pairs(over or {}) do p[k] = v end
		return setmetatable({ Health = 1, CombatParts = p }, PB.Units.Meta)
	end
	check(Fighter():OutOfFight() == nil, "combat death: a whole vehicle fights on")
	local why, atOnce = Fighter({ Crates = { Part({ Amount = 0 }), Part({ Amount = 0 }) } }):OutOfFight()
	check(why == "no_ammo" and atOnce == true, "combat death: every crate empty is death at once")
	check(Fighter({ Crates = { Part({}) } }):OutOfFight() == nil, "combat death: a crate reporting no count is never read as empty")
	local f = Fighter()
	f.Health = 0.45
	check(select(1, f:OutOfFight()) == "heavy_damage", "combat death: half the mass gone is death")
	local lone = Fighter()
	for i = 1, 4 do if lone.CombatParts.Crews[i].CrewTypeID ~= "Commander" then lone.CombatParts.Crews[i].IsAlive = false end end
	check(lone:OutOfFight() == "crew", "combat death: a lone commander left is crew loss")
	local noDriver = Fighter()
	noDriver.CombatParts.Crews[1].IsAlive = false
	check(noDriver:OutOfFight() == "crew", "combat death: no living driver is crew loss")
	check(Fighter({ Engines = { Part({ Disabled = true }) } }):OutOfFight() == "immobile", "combat death: a disabled engine is immobile")
	check(Fighter({ Engines = { { Valid = false } }, Weapons = { { Valid = false } } }):OutOfFight() == "knocked_out", "combat death: no engine and no gun is knocked out")
	IsValid = savedIV
	PB.CV.Resupply = savedResupply

	-- Shortcut ground (Units.GroundAlong): ground at z 0 everywhere except a canyon between x 900 and 1300.
	local ga = PB.Units.GroundAlong
	TestTrace = function(t, o)
		local x = t.start.x
		o.StartSolid = false
		o.Hit = not (x > 900 and x < 1300) and t.endpos.z <= 0 and t.start.z >= 0
		return o
	end
	check(ga(Vector(0, 0, 60), Vector(800, 0, 8)) == true, "shortcut: flat ground all the way is a drive")
	check(ga(Vector(0, 0, 60), Vector(2200, 0, 8)) == false, "shortcut: a clear line over a canyon is not a drive")
	check(ga(Vector(0, 0, 400), Vector(400, 0, 8)) == false, "shortcut: a line steeper than a ramp (off a deck) is not a drive")
	-- Steering round a vehicle on a bridge (Units.SideDrop): a deck 300 u wide along x at z 0 over a river 290 u down.
	-- The side probe saw open air past the edge as the clearest way (gm_hinamizawa: three vehicles in the river beside
	-- the bridge, 120-260 u off its line); a side that falls away now counts like a wet one.
	TestTrace = function(t, o)
		o.StartSolid = false
		o.Hit = math.abs(t.start.y) <= 150 and t.endpos.z <= 0 and t.start.z >= 0
		return o
	end
	local sd = PB.Units.SideDrop
	check(type(sd) == "function" and sd(0, 0, 8, 40, 300) == true and sd(0, 0, 8, 40, 150) == false and sd(0, 0, 8, 0, 400) == false,
		"avoid: a side past a bridge edge falls away; along the deck it does not")
	TestTrace = nil

	-- Minimal-input steering (Units.Steer): press only when straight would miss, hold one way until just past the line, release,
	-- never flip straight to the other side.
	local st = PB.Units.Steer
	local u = { YawRate = 0 }
	local function S(err, rate, dist) u.YawRate = rate or 0 local l, r = st(u, err, 5, dist) return l and "L" or (r and "R" or "-") end
	check(S(3) == "-", "steer: a heading error inside the deadband is driven straight")
	check(S(12) == "L", "steer: a heading error beyond it presses the turn")
	check(S(4, 0) == "L", "steer: the turn is held inside the deadband until the nose reaches the line (no early release)")
	check(S(4, 20) == "L" and S(4, 30) == "-", "steer: released once the turning momentum will carry the nose half a deadband past the line")
	check(S(-3, -5) == "-", "steer: a small overshoot is driven straight through, not counter-steered")
	check(S(-9) == "-" and S(-12) == "R", "steer: right after a release the other way needs twice the error (no left-right limit cycle); a real one presses")
	u.SteerSide = 0
	check(S(8, 0, 300) == "-" and S(8, 0, 3000) == "L", "steer: near the waypoint a small error misses by little and is tolerated; far off it is not")
	local presses, last = 0, "-"
	u.SteerSide, u.YawRate = 0, 0
	for k = 1, 40 do
		local e = 10 * math.cos(k * 0.6) -- a noisy heading error around the line
		local c = S(e, 0, 300)
		if c ~= last and c ~= "-" then presses = presses + 1 end
		last = c
	end
	check(presses == 0, "steer: heading noise within the tolerated miss presses nothing (" .. presses .. ")")

	-- Classify only names the cause; the no-drive recycle is its own step and reports that the unit is gone.
	do
		local recycled = 0
		local savedV = PB.Vehicles
		PB.Vehicles = setmetatable({ DriveReport = function() end }, { __index = savedV })
		local u = setmetatable({ Baseplate = { GetUp = function() return { z = 1 } end }, Order = {}, HaltUntil = 0, YieldUntil = 0,
			RecoverUntil = 0, WantsMove = true, StuckTotal = 0, T = { Wheels = {} }, Id = 9, DriveOk = function() return false end,
			Recycle = function() recycled = recycled + 1 end }, PB.Units.Meta)
		u:Classify(100)
		check(u.Why == "nodrive" and recycled == 0, "classify: names nodrive without recycling the unit")
		check(u:RecycleIfNoDrive(100) == false and u:RecycleIfNoDrive(109) == true and recycled == 1,
			"classify: a unit with no drive is recycled after 8 s, and the step says it is gone")
		PB.Vehicles = savedV
	end

	-- Overwatch is computed once per slow step, not inside a short-circuited drive condition: a held unit's flag is fresh.
	do
		local u = setmetatable({ Order = { Type = "capture" }, InHold = true, Pos = Vector(0, 0, 0), Overwatch = true }, PB.Units.Meta)
		check(u:Platoon(5) == false and u.Overwatch == false, "overwatch: a holding unit's overwatch flag is cleared when computed")
	end
end
