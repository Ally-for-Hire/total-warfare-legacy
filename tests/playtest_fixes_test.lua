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
end
