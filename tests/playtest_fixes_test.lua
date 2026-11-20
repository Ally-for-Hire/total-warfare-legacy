-- Fixes for problems found by playing on a real server: prop protection that rejects owner-less parts, goals a hull
-- cannot reach, casemates, and splash near allies. Runs after sv_unit.lua and sv_acf_guards.lua are loaded.
return function(Check, Root)
	-- Prop protection owner guard (sv_acf_guards.lua): a nil owner must not delete the part; real owners pass through.
	local Meta = {}
	local SavedFind, SavedValid, SavedMsg = FindMetaTable, IsValid, MsgN
	FindMetaTable = function(N) if N == "Entity" then return Meta end end
	IsValid = function(X) return type(X) == "table" and X.Valid == true end
	MsgN = function() end
	local Calls = {}
	function Meta.CPPISetOwner(Ent, Ply)
		Calls[#Calls + 1] = Ply
		if Ply == nil then error("attempt to index local 'ply' (a nil value)") end
		return true
	end
	local G = PB.ACFGuards
	G.CPPIGuarded, G.CPPISwallowed = nil, 0
	Check(G.InstallCPPI() == true, "cppi guard: installs over a prop protection CPPISetOwner")
	local First = Meta.CPPISetOwner
	Check(G.InstallCPPI() == true and Meta.CPPISetOwner == First, "cppi guard: installing twice does not wrap twice")
	Check(Meta.CPPISetOwner({}, nil) == true and G.CPPISwallowed == 1, "cppi guard: an owner-less part is kept (error swallowed, counted)")
	local Ply = { Valid = true }
	Check(Meta.CPPISetOwner({}, Ply) == true and Calls[#Calls] == Ply, "cppi guard: a real player's call passes straight through")
	local Raised = pcall(function()
		Meta.CPPISetOwner = nil G.CPPIGuarded = nil
		function Meta.CPPISetOwner(_, P) if P ~= nil then error("addon bug") end end
		G.InstallCPPI()
		Meta.CPPISetOwner({}, Ply)
	end)
	Check(Raised == false, "cppi guard: errors for real players are not hidden")
	-- Nadmod-like: nil errors, the world entity means "belongs to world".
	local World = { World = true }
	local SavedGame = game
	game = { GetWorld = function() return World end }
	Meta.CPPISetOwner, G.CPPIGuarded, G.CPPISwallowed, G.CPPIWorld = nil, nil, 0, 0
	local Owner
	function Meta.CPPISetOwner(_, P) if P == nil then error("nil ply") end Owner = P return true end
	G.InstallCPPI()
	Check(Meta.CPPISetOwner({}, nil) == true and Owner == World and G.CPPIWorld == 1 and G.CPPISwallowed == 0,
		"cppi guard: an owner-less part is offered to the world entity when nil is refused")
	game = SavedGame
	FindMetaTable, IsValid, MsgN = SavedFind, SavedValid, SavedMsg

	-- Clip modifiers under prop protection (sv_paste.lua ApplyMod): CanTool refuses a player-less paste; clips still apply.
	local SavedMods, SavedRun = duplicator.EntityModifiers, hook.Run
	local Applied, Said = 0, 0
	duplicator.EntityModifiers = { proper_clipping = function(Ply, Ent, Data)
		if not hook.Run("CanTool", Ply, { Entity = Ent }, "proper_clipping") then Ply:ChatPrint("no") Said = Said + 1 return end
		Applied = Applied + #Data
	end }
	hook.Run = function(Name) if Name == "CanTool" then return false end end -- prop protection: no player, no tool
	PB.Paste.ApplyMod({}, {}, "proper_clipping", { 1, 2 })
	Check(Applied == 2 and Said == 0, "paste: clip modifiers apply on a player-less paste even when prop protection refuses tools")
	Check(hook.Run("CanTool") == false, "paste: the tool answer is restored after the clip modifier")
	-- Later hooks from other clip addons get the stand-in as "the player": it must survive player-method calls.
	local Seen
	duplicator.EntityModifiers = { proper_clipping = function(Ply) Seen = Ply end }
	PB.Paste.ApplyMod({}, {}, "proper_clipping", {})
	local Ok = pcall(function() return Seen:IsValid(), Seen:IsAdmin(), Seen:SteamID(), Seen:SomethingElse() end)
	Check(Ok and Seen:IsValid() == false and Seen:IsPlayer() == false, "paste: the clip stand-in player answers player methods without erroring")
	duplicator.EntityModifiers, hook.Run = SavedMods, SavedRun

	-- Reach attempts (sv_unit.lua + sv_brain.lua): a stalled attempt switches tool; a replaced order aborts without a lesson.
	local SavedNav2 = PB.Nav
	PB.Nav = PB.Nav or {}
	PB.Nav.Request = function() end
	local SavedVN = PB.VNav
	PB.VNav = { Ready = false, NeedClass = function() return 2 end }
	local U = setmetatable({ Id = 3, Entry = { Name = "T" }, StuckCount = 0, StuckTotal = 0, RouteTried = {}, Pos = Vector(0, 0, 0),
		Footprint = 150, HalfW = 90, Diff = {}, Id = 3 }, PB.Units.Meta)
	if not (PB.Brain and PB.Brain.New) then dofile(Root .. "lua/pb/sv_brain.lua") end
	U.Brain = PB.Brain.New("unit:T", PB.Units.MOVE_TOOLS)
	U:SetOrder({ Type = "attack", Pos = Vector(5000, 0, 0) })
	local First = U.Reach and U.Reach.Key
	Check(First ~= nil and U.RouteKey == First, "reach: an order starts an attempt and its tool picks the route")
	U.Reach:Finish("stalled", CurTime())
	U.ReachExclude[First] = true
	U:BeginReach(CurTime())
	Check(U.Reach.Key ~= First, "reach: after a stall the next attempt uses another tool")
	local Old = U.Reach
	U:SetOrder({ Type = "attack", Pos = Vector(-5000, 0, 0) })
	Check(Old.Result == "aborted" and U.Brain.Rec.reach[Old.Key] == nil, "reach: a replaced order aborts the attempt without recording it")
	U.Reach.Key, U.RouteKey = "direct", "direct"
	U:Repath()
	Check(#U.Path == 1 and U.PathWhy == "direct", "reach: the direct tool drives straight at the goal")
	PB.Nav, PB.VNav = SavedNav2, SavedVN

	-- ACF link accessors: dev keeps links in ACF_LiveData (arrays), master on the entity (sets).
	local SV = IsValid
	IsValid = function(X) return type(X) == "table" and X.Valid == true end
	local GBx, T1, T2 = { Valid = true }, { Valid = true }, { Valid = true }
	local Dev = { ACF_LiveData = { Gearbox = GBx, Turrets = { T1, T2 } } }
	local Master = { Gearbox = GBx, Turrets = { [T1] = true, [T2] = true } }
	local NDev, NMaster = 0, 0
	PB.ACFEach(Dev, "Turrets", function() NDev = NDev + 1 end)
	PB.ACFEach(Master, "Turrets", function() NMaster = NMaster + 1 end)
	Check(PB.ACFLink(Dev, "Gearbox") == GBx and PB.ACFLink(Master, "Gearbox") == GBx and NDev == 2 and NMaster == 2,
		"acf links: controller links read the same on ACF dev (ACF_LiveData arrays) and master (entity sets)")
	IsValid = SV

	-- Predictive steering: turning momentum is anticipated, so the nose does not overshoot the heading.
	local St = PB.Units.Steer
	local L, R = St({}, 20, 3)
	Check(L == true and R == false, "steer: 20 deg to the left from rest turns left")
	L, R = St({ YawRate = 100 }, 20, 3)
	Check(L == false and R == true, "steer: already swinging left fast enough to overshoot, it counter-steers")
	L, R = St({ YawRate = 60 }, 20, 3)
	Check(L == false and R == false, "steer: momentum alone will reach the heading, it releases the turn")

	-- Casemate detection: the main gun on no turret.
	local Turret = { GetClass = function() return "acf_turret" end, GetParent = function() return nil end }
	local Hull = { GetClass = function() return "acf_baseplate" end, GetParent = function() return nil end }
	local SavedValid2 = IsValid
	IsValid = function(X) return X ~= nil and X ~= NULL end
	local C1 = setmetatable({ Gun1 = { GetParent = function() return Hull end } }, PB.Units.Meta)
	local C2 = setmetatable({ Gun1 = { GetParent = function() return Turret end } }, PB.Units.Meta)
	Check(C1:IsCasemate() == true and C2:IsCasemate() == false, "casemate: a gun parented to the hull is fixed, one on a turret is not")
	-- Turn to fight: a casemate with a visible target in range stops its route; nobody does while retreating.
	C1.Target, C1.Pos, C1.Order = { Visible = true, Point = Vector(3000, 0, 0) }, Vector(0, 0, 0), { Type = "attack" }
	Check(C1:TurnToFight(10) == true, "turn to fight: a casemate faces a visible target in range")
	C1.Order.Type = "retreat"
	Check(C1:TurnToFight(10) == false, "turn to fight: never while retreating")
	C2.Target, C2.Pos, C2.Order = { Visible = true, Point = Vector(3000, 0, 0), Unit = { Id = 1 } }, Vector(0, 0, 0), { Type = "attack" }
	Check(C2:TurnToFight(10) == false, "turn to fight: a turreted unit not under fire keeps driving")
	C2.LastHit, C2.LastAttacker = 8, C2.Target.Unit
	Check(C2:TurnToFight(10) == true, "turn to fight: a turreted unit hit by the target it sees stops to fight")

	-- Face the enemy: back along a route that leads away from a close visible enemy; not when it cannot reverse.
	local SavedNA = math.NormalizeAngle
	math.NormalizeAngle = math.NormalizeAngle or function(A) return (A + 180) % 360 - 180 end
	local VM = getmetatable(Vector(0, 0, 0))
	local SavedAngle = VM.Angle
	VM.Angle = VM.Angle or function(V) return { y = math.deg(math.atan2(V.y, V.x)), p = 0, r = 0 } end
	local R1 = setmetatable({ Pos = Vector(0, 0, 0), Target = { Visible = true, Point = Vector(-2000, 0, 0) } }, PB.Units.Meta)
	Check(R1:ReverseFacing(0, 800) == true, "face enemy: route east, enemy west and close -> back along the route")
	Check(R1:ReverseFacing(180, 800) == false, "face enemy: route toward the enemy -> drive forward")
	R1.NoReverse = true
	Check(R1:ReverseFacing(0, 800) == false, "face enemy: a vehicle that cannot reverse turns around instead")
	R1.NoReverse, R1.Target.Point = nil, Vector(-9000, 0, 0)
	Check(R1:ReverseFacing(0, 800) == false, "face enemy: a far enemy does not make it reverse")
	VM.Angle, math.NormalizeAngle = SavedAngle, SavedNA

	-- Splash veto: an ally near the aim point holds fire; the target itself and enemies do not.
	local SavedHostile, SavedList, SavedInf = PB.BasesHostile, PB.Units.List, PB.Infantry
	PB.BasesHostile = function(A, B) return A ~= B end
	local Me, Ally, Enemy = setmetatable({ Base = "a", Alive = true }, PB.Units.Meta), { Base = "a", Alive = true, Pos = Vector(1200, 0, 0) }, { Base = "b", Alive = true, Pos = Vector(1000, 0, 0) }
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	PB.Units.List[1], PB.Units.List[2], PB.Units.List[3] = Me, Ally, Enemy
	PB.Infantry = { Squads = {} }
	Check(Me:FriendNear(Vector(1000, 0, 0), { Unit = Enemy }) == true, "splash veto: an ally 200 u from the aim point holds fire")
	Ally.Pos = Vector(2000, 0, 0)
	Check(Me:FriendNear(Vector(1000, 0, 0), { Unit = Enemy }) == false, "splash veto: no ally near the aim point, fire")
	PB.BasesHostile, PB.Infantry, IsValid = SavedHostile, SavedInf, SavedValid2
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	for I, X in ipairs(SavedList and {} or {}) do PB.Units.List[I] = X end

	-- Dormancy (Unit:Sleep): a calm parked vehicle freezes its free parts, stops engines and turrets, skips its lanes;
	-- an order, a hit or being moved wakes it and restores exactly what sleeping changed.
	local SavedSleepCV, SavedCurTime = PB.CV.UnitSleep, CurTime
	local On = true
	PB.CV.UnitSleep = { GetBool = function() return On end }
	local Clock = 100
	CurTime = function() return Clock end
	local function Part(Motion, Parent)
		local Ph = { Motion = Motion, Valid = true }
		function Ph:IsMotionEnabled() return self.Motion end
		function Ph:EnableMotion(B) self.Motion = B end
		function Ph:Wake() self.Woke = true end
		return { Valid = true, Ph = Ph, GetPhysicsObject = function(E) return E.Ph end, GetParent = function() return Parent end }
	end
	local Plate = Part(true)
	Plate.GetPos = function() return Plate.At end
	Plate.At = Vector(0, 0, 0)
	Plate.WaterLevel = function() return 0 end
	local Wheel, Welded, Child = Part(true), Part(false), Part(true, Plate)
	local Inputs = {}
	local function Dev(Name) return { Valid = true, TriggerInput = function(_, K, V) Inputs[Name .. K] = V end } end
	local Eng, Tur = Dev("eng"), Dev("tur")
	local Ctl = { Valid = true, ProcessDrivetrain = function() Inputs.drive = (Inputs.drive or 0) + 1 end, ProcessGuns = function() end,
		CFW_GetContraption = function() return nil end }
	local S = setmetatable({ Id = 9, Entry = { Name = "S" }, Activated = true, Alive = true, Baseplate = Plate, Ctrl = Ctl,
		T = { Engines = { [Eng] = true }, ACF_LiveData = { Turrets = { Tur } } }, Ents = { Plate, Wheel, Welded, Child }, Actions = {},
		Pos = Vector(0, 0, 0), InHold = true, Order = { Type = "defend", Pos = Vector(0, 0, 0) }, RecoverUntil = 0, HaltUntil = 0,
		YieldUntil = 0, FlipTime = 0, LastHit = 0, ThreatTime = nil, NextSlow = 0, NextFast = 0, NextDrive = 0 }, PB.Units.Meta)
	Check(S:CanSleep(Clock) == true, "sleep: a calm holding vehicle may go dormant")
	S.Target = {}
	Check(S:CanSleep(Clock) == false, "sleep: never with a target")
	S.Target, S.LastHit = nil, Clock - 5
	Check(S:CanSleep(Clock) == false, "sleep: never right after being hit")
	S.LastHit = 0
	On = false
	Check(S:CanSleep(Clock) == false, "sleep: pb_unit_sleep 0 keeps it awake")
	On = true
	S:Sleep(Clock)
	Check(S.Dormant == true and Plate.Ph.Motion == false and Wheel.Ph.Motion == false, "sleep: free moving parts are frozen")
	Check(Welded.Ph.Motion == false and #S.Frozen == 2 and Child.Ph.Motion == true, "sleep: parts already frozen and parented parts are left alone")
	Check(Inputs.engActive == false and Inputs.turActive == false and S.Actions.Brake == true, "sleep: engines and turrets off, brakes on")
	-- Asleep, the pump runs no lanes: only DormantSlow once a second.
	local Lanes = 0
	S.Fast, S.DriveStep = function() Lanes = Lanes + 1 end, function() Lanes = Lanes + 1 end
	S.Sense = function() end
	S.NextSlow = Clock
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	PB.Units.List[1] = S
	PB.Sched.UnitPump(Clock)
	Check(Lanes == 0 and S.NextSlow == Clock + 1 and S.Dormant, "sleep: the pump skips aim and drive while dormant")
	S:SetOrder(nil)
	Check(S.Dormant == false and Plate.Ph.Motion == true and Wheel.Ph.Motion == true and Welded.Ph.Motion == false,
		"wake: a new order unfreezes exactly the parts sleep froze")
	Check(Inputs.engActive == true and Inputs.turActive == true and PB.Units.Wakes.order >= 1, "wake: engines and turrets back on, counted by reason")
	S.Order, S.InHold = { Type = "defend", Pos = Vector(0, 0, 0) }, true
	S:Sleep(Clock)
	Plate.At = Vector(200, 0, 0)
	S:DormantSlow(Clock + 1)
	Check(S.Dormant == false, "wake: a dormant vehicle that was moved (pushed, physgunned) wakes")
	S.Sense = function(U) U.Target = {} end
	S.Pos, Plate.At = Vector(0, 0, 0), Vector(0, 0, 0)
	S.Target = nil
	S:Sleep(Clock)
	S:DormantSlow(Clock + 1)
	Check(S.Dormant == false, "wake: a dormant vehicle that sees a target wakes")
	PB.CV.UnitSleep, CurTime = SavedSleepCV, SavedCurTime
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end

	-- Fast lane gating: calm turrets rest at 2 Hz, guns are processed only while a trigger is held (and once after).
	local Aims, Guns = 0, 0
	local FC = { Valid = true, ProcessTurrets = function() Aims = Aims + 1 end, ProcessGuns = function() Guns = Guns + 1 end,
		GetShiftTime = function() return 500 end, ProcessDrivetrainLowFreq = function() end }
	local FP = { Valid = true, GetPos = function() return Vector(0, 0, 0) end, GetVelocity = function() return Vector(0, 0, 0) end }
	local FTur = { Valid = true, TriggerInput = function(T, K, V) if K == "Active" then T.On = V end end }
	local F = setmetatable({ Baseplate = FP, Ctrl = FC, T = { ACF_LiveData = { Turrets = { FTur } } }, Actions = {}, NextShift = math.huge, TurretsOn = true }, PB.Units.Meta)
	F.ComputeAim = function() return Vector(1, 0, 0) end
	F.UpdateFire = function(U) U.Actions.Fire1 = U.Shooting or false end
	local SavedDebug = PB.CV.Debug
	PB.CV.Debug = { GetBool = function() return false end }
	for I = 0, 9 do F:Fast(200 + I * 0.1) end
	Check(Aims == 2 and Guns == 0, "fast: a calm vehicle rests its turrets at 2 Hz and never runs the gun handler")
	Aims = 0
	F.RestAt = nil
	for I = 0, 24 do F:Fast(210 + I * 0.1) end -- a fresh calm spell: 2 s of rest aiming, then the turrets go off
	Check(F.TurretsOn == false and FTur.On == false and Aims <= 5, "fast: calm for 2 s, the turrets are switched off (no ACF slew)")
	Aims = 0
	for I = 0, 9 do F:Fast(213 + I * 0.1) end
	Check(Aims == 0, "fast: switched-off turrets are not aimed")
	F.Target = {}
	F:Fast(215)
	Check(F.TurretsOn == true and FTur.On == true, "fast: a target switches the turrets on at once")
	Aims = 0
	for I = 0, 9 do F:Fast(201 + I * 0.1) end
	Check(Aims == 10, "fast: with a target the turrets aim every Fast")
	F.Shooting = true
	F:Fast(202) F:Fast(202.1)
	F.Shooting = false
	F:Fast(202.2) F:Fast(202.3)
	Check(Guns == 3, "fast: guns are processed while firing and once after the release")
	PB.CV.Debug = SavedDebug

	-- Impact type guard: owner-less PB parts are props to ACF ballistics (they were "World": no damage at all).
	local SavedACF = ACF
	ACF = { Ballistics = { GetImpactType = function(Tr, E) return Tr.HitWorld and "World" or (E.Owner and "Prop" or "World") end } }
	Check(PB.ACFGuards.InstallImpact() == true, "impact guard: installs over ACF's GetImpactType")
	local Imp = ACF.Ballistics.GetImpactType
	Check(Imp({}, { PB_Unit = {}, Valid = true }) == "Prop", "impact guard: a hit on an owner-less PB vehicle part is a prop impact")
	Check(Imp({}, { Valid = true }) == "World" and Imp({}, { Owner = 1, Valid = true }) == "Prop", "impact guard: other entities keep ACF's answer")
	Check(Imp({ HitWorld = true }, { PB_Unit = {}, Valid = true }) == "World", "impact guard: a world hit stays a world hit")
	Check(PB.ACFGuards.InstallImpact() == true and ACF.Ballistics.GetImpactType == Imp, "impact guard: installing twice does not wrap twice")
	ACF = SavedACF

	-- ComputeAim in numbers gives the old vector formula's point (lead x2, own motion, drop; dispersion off).
	do
		local SavedACF = ACF
		ACF = { Gravity = Vector(0, 0, -600) }
		local A = setmetatable({ Pos = Vector(0, 0, 0), Vel = Vector(100, 0, 0), MuzzleVel = 30000, UsesFCS = false, NextAimRoll = math.huge,
			AimOffset = Vector(), AimOffsetTarget = Vector(), Diff = { Lead = 0.8, AimError = 0, Settle = 1 },
			Target = { Point = Vector(9000, 3000, 100), Visible = true, Unit = { Activated = false, Vel = Vector(-200, 300, 0) } } }, PB.Units.Meta)
		local Got = A:ComputeAim(5)
		local M, P, TV, MV = Vector(0, 0, 70), Vector(9000, 3000, 100), Vector(-200, 300, 0), Vector(100, 0, 0)
		local T = M:Distance(P) / 30000
		local Pred = P
		for _ = 1, 2 do Pred = P + TV * (T * 0.8) Pred = Pred - MV * T T = M:Distance(Pred) / 30000 end
		Pred = Pred + Vector(0, 0, 1) * (0.5 * 600 * T * T * (1 + T * 0.12))
		Check(math.abs(Got.x - Pred.x) < 1e-6 and math.abs(Got.y - Pred.y) < 1e-6 and math.abs(Got.z - Pred.z) < 1e-6,
			"aim: the allocation-free ComputeAim gives the vector formula's point")
		Check(A:ComputeAim(6) == Got, "aim: the aim point is one Vector per unit, rewritten each call")
		ACF = SavedACF
	end

	-- Watching: the turret faces the nearest fresh AI contact its side knows of; never a player, never a stale contact.
	do
		local SavedIntel, SavedER = PB.Intel, PB.CV.EngageRange
		local Mem = {
			a = { x = 3000, y = 0, z = 0, Seen = 95 },             -- AI contact, fresh
			p = { x = 500, y = 0, z = 0, Seen = 100, Player = true }, -- a player: nearer, but never watched
			o = { x = 1000, y = 0, z = 0, Seen = 10 },             -- stale
		}
		PB.Intel = { For = function() return { Mem = Mem } end }
		PB.CV.EngageRange = { GetFloat = function() return 9000 end }
		local Wu = setmetatable({ Base = { Valid = true }, Pos = Vector(0, 0, 0) }, PB.Units.Meta)
		local W = Wu:WatchPoint(100)
		Check(W and W.x == 3000 and W.z == 60, "watch: the nearest fresh AI contact, not a nearer player or a stale one")
		Mem.a = nil
		Wu.WatchAt = 0
		Check(Wu:WatchPoint(101) == nil, "watch: nothing fresh in range, nothing to watch (turrets rest and switch off)")
		PB.Intel, PB.CV.EngageRange = SavedIntel, SavedER
	end

	-- Bounding overwatch: two vehicles on one objective near contact take turns halting; alone or far from contact, never.
	do
		local Zn = {}
		local function V(Id) return setmetatable({ Id = Id, Alive = true, Base = "a", Pos = Vector(Id * 100, 0, 0), ThreatTime = 95,
			Order = { Type = "capture", Zone = Zn } }, PB.Units.Meta) end
		local A, B = V(1), V(2)
		for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
		PB.Units.List[1], PB.Units.List[2] = A, B
		local H1, H2 = A:Overwatching(100), B:Overwatching(100)
		Check(H1 ~= H2, "overwatch: of two vehicles advancing on one objective near contact, one halts while the other moves")
		A.ThreatTime, B.ThreatTime = 105, 105 -- still in contact
		Check(A:Overwatching(109) == H2 and B:Overwatching(109) == H1, "overwatch: they swap every 9 s")
		A.ThreatTime, A.Watch, A.Target = -99, nil, nil
		Check(A:Overwatching(120) == false and A:Overwatching(129) == false, "overwatch: no contact, no halting (plain travel is never slowed)")
		PB.Units.List[2] = nil
		B.BoundAt = 0
		Check(B:Overwatching(130) == false and B:Overwatching(139) == false, "overwatch: a vehicle alone never halts")
		B.Order.Type = "defend"
		Check(B:Overwatching(140) == false, "overwatch: only while advancing on a capture")
		PB.Units.List[1] = nil
	end

	-- Health by events (docs/MODEL.md G2): a removed part takes its recorded mass off its unit once.
	local MU = { Alive = true, MassNow = 1000 }
	local MP = { PB_Unit = MU, PB_Mass = 200 }
	hook.Run("EntityRemoved", MP)
	hook.Run("EntityRemoved", MP)
	Check(MU.MassNow == 800 and MP.PB_Mass == nil, "health: a removed part subtracts its mass exactly once")

	-- Ghost travel (pb_ghost_travel): unseen and calm, a vehicle on a real route is carried along it frozen at its ride
	-- height; a human coming near settles it on clear ground and makes it real again.
	local SavedGhostCV, SavedSleepCV2, SavedCT2, SavedTL, SavedHumans = PB.CV.GhostTravel, PB.CV.UnitSleep, CurTime, util.TraceLine, player.GetHumans
	local GhostOn = true
	PB.CV.GhostTravel = { GetBool = function() return GhostOn end }
	PB.CV.UnitSleep = { GetBool = function() return true end }
	local GClock = 500
	CurTime = function() return GClock end
	util.TraceLine = function(T) -- flat ground at z = 0 everywhere
		local O = T.output or {}
		O.Hit, O.HitPos = true, Vector(T.start.x, T.start.y, 0)
		return O
	end
	local Humans = {}
	player.GetHumans = function() return Humans end
	local function GPart(X, Y, Z, Yaw, Parent)
		local E = { Valid = true, P = Vector(X, Y, Z), A = { p = 0, y = Yaw or 0, r = 0 } }
		local Ph = { Motion = true, Valid = true }
		function Ph:IsMotionEnabled() return self.Motion end
		function Ph:EnableMotion(B) self.Motion = B end
		function Ph:Wake() end
		E.Ph = Ph
		function E:GetPhysicsObject() return self.Ph end
		function E:GetParent() return Parent end
		function E:GetPos() return Vector(self.P.x, self.P.y, self.P.z) end
		function E:SetPos(V) self.P = Vector(V.x, V.y, V.z) end
		function E:GetAngles() return { p = self.A.p, y = self.A.y, r = self.A.r } end
		function E:SetAngles(A) self.A = { p = A.p, y = A.y, r = A.r } end
		function E:GetForward() local Y = self.A.y return { Angle = function() return { y = Y } end } end
		function E:WaterLevel() return 0 end
		return E
	end
	local GP = GPart(0, 0, 50, 0)
	local GW = GPart(0, 60, 20, 0)
	local GT = GPart(0, 0, 90, 0, GP) -- turret, parented: follows the plate by itself
	local GCtl = { Valid = true, ProcessDrivetrain = function() end, ProcessGuns = function() end, CFW_GetContraption = function() return nil end }
	local G = setmetatable({ Id = 11, Entry = { Name = "G" }, Activated = true, Alive = true, Baseplate = GP, Ctrl = GCtl,
		T = { Engines = {}, ACF_LiveData = { Turrets = {} } }, Ents = { GP, GW, GT }, Actions = {}, HalfW = 80,
		Pos = Vector(0, 0, 50), WantsMove = true, Order = { Type = "capture", Pos = Vector(1000, 1000, 0) }, PathWhy = "lane",
		Path = { Vector(1000, 0, 8), Vector(1000, 1000, 8) }, PathIdx = 1, RecoverUntil = 0, HaltUntil = 0, YieldUntil = 0,
		FlipTime = 0, LastHit = 0, NextSlow = 0 }, PB.Units.Meta)
	G.Sense = function() end
	GhostOn = false
	Check(G:CanGhost(GClock) == false, "ghost: off by default (pb_ghost_travel 0)")
	GhostOn = true
	Humans[1] = { Alive = function() return true end, GetPos = function() return Vector(3000, 0, 0) end }
	Check(G:CanGhost(GClock) == false, "ghost: never with a player within 7000 u")
	Humans[1] = nil
	Check(G:CanGhost(GClock) == true, "ghost: calm, on a lane route, nobody near")
	G.PathFallback = true
	Check(G:CanGhost(GClock) == false, "ghost: never on a straight-line guess (no route)")
	G.PathFallback = false
	G:StartGhost(GClock)
	Check(G.Ghost and G.Dormant and GP.Ph.Motion == false and G.RideH == 50 and #G.GhostSet == 2, "ghost: frozen, ride height measured, free parts carried")
	GClock = GClock + 1
	G:GhostStep(GClock)
	Check(math.abs(GP.P.x - 250) < 1e-6 and GP.P.z == 50 and math.abs(GW.P.x - 250) < 1e-6 and GW.P.y == 60 and GW.P.z == 20,
		"ghost: one second carries the whole vehicle 250 u along the route, layout kept, at ride height")
	Check(GT.P.x == 0, "ghost: parented parts are left to follow their parent")
	for _ = 1, 3 do GClock = GClock + 1 G:GhostStep(GClock) end
	Check(G.PathIdx == 2 and math.abs(GP.P.x - 1000) < 1e-6, "ghost: reaches a waypoint and moves on to the next")
	GClock = GClock + 1
	G:GhostStep(GClock)
	Check(math.abs(GP.A.y - 45) < 1e-6 and math.abs(GW.A.y - 45) < 1e-6, "ghost: turns toward the next leg at a tank's turn rate, every part with it")
	Humans[1] = { Alive = function() return true end, GetPos = function() return Vector(1000, 2000, 0) end }
	G:DormantSlow(GClock + 1)
	Check(G.Dormant == false and G.Ghost == false and GP.Ph.Motion == true and GW.Ph.Motion == true and math.abs(GP.P.z - 56) < 1e-6,
		"ghost: a player coming near settles it on the ground (ride height + 6) and makes it real")
	Check(PB.Units.Wakes.near >= 1, "ghost: the wake is counted as near")
	-- Arrival as a ghost: arrives, holds, real again.
	Humans[1] = nil
	G.WantsMove, G.Path, G.PathIdx, G.Arrived, G.InHold = true, { Vector(GP.P.x, GP.P.y + 100, 8) }, 1, false, false
	G.Pos = GP:GetPos()
	G:StartGhost(GClock)
	GClock = GClock + 1
	G:GhostStep(GClock)
	Check(G.Arrived == true and G.InHold == true and G.Dormant == false, "ghost: arriving holds the goal and turns real")
	-- Rescue: a stuck vehicle nobody can see is carried to the next clear waypoint on its route instead of re-pasted.
	Humans[1] = nil
	GP.P, GP.A, GW.P, GW.A = Vector(0, 0, 50), { p = 0, y = 0, r = 0 }, Vector(0, 60, 20), { p = 0, y = 0, r = 0 }
	G.Pos, G.Path, G.PathIdx, G.EverMoved, G.FlipTime, G.Rescues, G.Dormant, G.Ghost = Vector(0, 0, 50), { Vector(100, 0, 8), Vector(0, 2000, 8), Vector(0, 4000, 8) }, 1, true, 0, 0, false, false
	G.HalfW = 80
	GP.Ph.Motion, GW.Ph.Motion = true, true
	Humans[1] = { Alive = function() return true end, GetPos = function() return Vector(1000, 0, 0) end }
	Check(G:Rescue(GClock) == false, "rescue: never with a player in sight")
	Humans[1] = nil
	G.EverMoved = false
	Check(G:Rescue(GClock) == false, "rescue: a vehicle that never moved is recycled (a broken dupe), not carried")
	G.EverMoved, G.FlipTime = true, 2
	Check(G:Rescue(GClock) == false, "rescue: not a flipped vehicle")
	G.FlipTime = 0
	Check(G:Rescue(GClock) == true, "rescue: an unseen stuck vehicle that has driven is carried on")
	Check(math.abs(GP.P.y - 2000) < 1e-6 and math.abs(GP.P.z - 56) < 1e-6 and G.PathIdx == 2 and G.Dormant == false and GP.Ph.Motion == true,
		"rescue: set down at the next clear waypoint 300+ u ahead, on the ground, unfrozen, route index moved on")
	Check(math.abs(GP.A.y - 90) < 1e-6 and math.abs(GW.P.x - (-60)) < 1e-6 and math.abs(GW.P.y - 2000) < 1e-6,
		"rescue: faces along the route, parts keep their layout")
	G.Rescues = 2
	Check(G:Rescue(GClock) == false, "rescue: at most twice per vehicle, then the normal recycle")
	-- Break contact: three unseen hits -> smoke and a sideways move out of the hidden gun's lane.
	G.Pos, G.Target, G.ThreatDir, G.NextRelocate, G.NextSmoke, G.SmokeUntil = Vector(0, 0, 50), nil, Vector(1, 0, 0), 0, 0, 0
	G.Order, G.UnseenHits, G.UnseenLast = { Type = "defend", Pos = Vector(0, 0, 0) }, 3, GClock
	G.Diff, G.Traits, G.RouteTried, G.Footprint, G.StuckTotal, G.StuckCount = { Flank = false }, { Flank = 1 }, {}, 150, 0, 0
	Check(G:BreakContact(GClock) == true and G.SmokeUntil > GClock, "break contact: three unseen hits pop smoke and relocate")
	local NP = G.Order.Pos
	Check(math.abs(math.abs(NP.y) - 700) < 1e-6 and math.abs(NP.x + 200) < 1e-6 and G.Order.Relocated, "break contact: sideways to the threat, a little back, as the new hold point")
	G.UnseenHits, G.UnseenLast = 3, GClock + 1
	Check(G:BreakContact(GClock + 1) == false, "break contact: not again inside the cooldown")
	G.NextRelocate, G.Target = 0, { Visible = true }
	Check(G:BreakContact(GClock + 2) == false, "break contact: never while it can see the target")
	G.Target = nil
	PB.CV.GhostTravel, PB.CV.UnitSleep, CurTime, util.TraceLine, player.GetHumans = SavedGhostCV, SavedSleepCV2, SavedCT2, SavedTL, SavedHumans

	-- Sense (pooled candidates): picks the best visible enemy, keeps its own target record across calls, drops a lost one.
	local SV = {
		Range = PB.CV.EngageRange, Safe = PB.CV.SafeZone, Hostile = PB.BasesHostile, InSafe = PB.InSafeZone,
		InAny = PB.InAnySafeZone, Inf = PB.Infantry, TL = util.TraceLine, GetAll = player.GetAll,
	}
	PB.CV.EngageRange = { GetFloat = function() return 9000 end }
	PB.CV.SafeZone = { GetBool = function() return true end }
	PB.BasesHostile = function(A, B) return A ~= B end
	local SafeAt = nil
	PB.InSafeZone = function(_, P) return SafeAt ~= nil and P.x == SafeAt end
	PB.InAnySafeZone = function() return false end
	player.GetAll = function() return {} end
	util.TraceLine = function(T) local O = T.output or {} O.Fraction, O.Hit, O.Entity = 1, false, nil return O end
	local function Plate(X) return { Valid = true, WorldSpaceCenter = function() return Vector(X, 0, 0) end } end
	local Near = { Base = "b", Alive = true, Activated = true, Pos = Vector(2000, 0, 0), Power = 1, Baseplate = Plate(2000), KeyParts = {} }
	local Far = { Base = "b", Alive = true, Activated = true, Pos = Vector(8000, 0, 0), Power = 1, Baseplate = Plate(8000), KeyParts = {} }
	local Soldier = { Valid = true, GetPos = function() return Vector(1500, 0, 0) end, WorldSpaceCenter = function() return Vector(1500, 0, 40) end, Health = function() return 50 end }
	PB.Infantry = { Squads = { { Base = "b", Members = { Soldier } } } }
	local Me = setmetatable({ Id = 20, Base = "a", Alive = true, Pos = Vector(0, 0, 0), Diff = { Weakspot = false }, T = { Filter = {} } }, PB.Units.Meta)
	Me.Muzzle = function() return Vector(0, 0, 60) end
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
	PB.Units.List[1], PB.Units.List[2], PB.Units.List[3] = Me, Near, Far
	SafeAt = 1500 -- the soldier is in its own safe zone: never a candidate
	Me:Sense(10)
	local T1 = Me.Target
	Check(T1 ~= nil and T1.Unit == Near and T1.Acquired == 10 and T1.Visible == true, "sense: the nearer visible enemy vehicle is the target")
	Me:Sense(11)
	Check(Me.Target == T1 and T1.Acquired == 10 and T1.LastSeen == 11, "sense: the same target keeps its record and acquisition time")
	SafeAt = nil
	Near.Pos, Near.Baseplate = Vector(9500, 0, 0), Plate(9500)
	Me:Sense(12)
	Check(Me.Target ~= T1 and Me.Target.Npc == Soldier, "sense: out of range, the next best enemy (a soldier outside its safe zone) is taken")
	Check(Me.Target.Part == nil and Me.Target ~= T1, "sense: a new target is a fresh record, not a pooled candidate")
	Soldier.Valid, Far.Alive = false, false
	PB.Infantry = { Squads = {} }
	Me:Sense(20)
	Check(Me.Target == nil, "sense: nothing left in range for over 5 s: no target")
	PB.CV.EngageRange, PB.CV.SafeZone, PB.BasesHostile, PB.InSafeZone = SV.Range, SV.Safe, SV.Hostile, SV.InSafe
	PB.InAnySafeZone, PB.Infantry, util.TraceLine, player.GetAll = SV.InAny, SV.Inf, SV.TL, SV.GetAll
	for I = #PB.Units.List, 1, -1 do PB.Units.List[I] = nil end
end
