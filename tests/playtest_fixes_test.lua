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
	local F = setmetatable({ Baseplate = FP, Ctrl = FC, T = {}, Actions = {}, NextShift = math.huge }, PB.Units.Meta)
	F.ComputeAim = function() return Vector(1, 0, 0) end
	F.UpdateFire = function(U) U.Actions.Fire1 = U.Shooting or false end
	local SavedDebug = PB.CV.Debug
	PB.CV.Debug = { GetBool = function() return false end }
	for I = 0, 9 do F:Fast(200 + I * 0.1) end
	Check(Aims == 2 and Guns == 0, "fast: a calm vehicle rests its turrets at 2 Hz and never runs the gun handler")
	Aims = 0
	F.Target = {}
	for I = 0, 9 do F:Fast(201 + I * 0.1) end
	Check(Aims == 10, "fast: with a target the turrets aim every Fast")
	F.Shooting = true
	F:Fast(202) F:Fast(202.1)
	F.Shooting = false
	F:Fast(202.2) F:Fast(202.3)
	Check(Guns == 3, "fast: guns are processed while firing and once after the release")
	PB.CV.Debug = SavedDebug
end
