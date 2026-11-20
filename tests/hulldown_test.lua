-- Hull-down (sv_unit.lua Unit:HullDown): a holding vehicle with a known threat finds a spot near its hold point where the
-- gun clears a crest and the hull does not, spread over slow ticks, and drives there; never searches without a threat,
-- below the difficulty that allows it, or again for the same threat bearing.
-- World: flat ground at z = 0 and a berm at x = 500, 45 u high, across every y. Threat at (3000, 0, 100).
return function(Check, Root)
	local SavedTL, SavedTH, SavedPC, SavedCT = util.TraceLine, util.TraceHull, util.PointContents, CurTime
	local Berm = 45
	local Traces = 0
	util.TraceLine = function(T)
		Traces = Traces + 1
		local O = T.output or {}
		local S, E = T.start, T.endpos
		O.Hit, O.Fraction, O.StartSolid = false, 1, false
		if S.x == E.x and S.y == E.y then -- straight down: the ground
			O.Hit, O.HitPos, O.Fraction = true, Vector(S.x, S.y, 0), 0.5
		elseif Berm and (S.x - 500) * (E.x - 500) < 0 then -- the line crosses the berm: blocked when it passes below its top
			local F = (500 - S.x) / (E.x - S.x)
			if S.z + (E.z - S.z) * F < Berm then O.Hit, O.Fraction = true, F end
		end
		return O
	end
	util.TraceHull = function(T) local O = T.output or {} O.Hit, O.StartSolid, O.Fraction = false, false, 1 return O end
	util.PointContents = function() return 0 end
	local Now = 100
	CurTime = function() return Now end

	local function Make(Diff)
		return setmetatable({ Alive = true, Pos = Vector(0, 0, 20), InHold = true, Arrived = true, Diff = Diff or { HullDown = true },
			Order = { Type = "defend", Pos = Vector(0, 0, 0) }, Target = { Visible = true, Point = Vector(3000, 0, 100) }, Ents = {} }, PB.Units.Meta)
	end

	local U = Make()
	local Calls, MaxPer = 0, 0
	repeat
		Traces = 0
		U:HullDown(Now)
		Calls, MaxPer = Calls + 1, math.max(MaxPer, Traces)
		Now = Now + 0.5
	until not U.HdI or Calls > 20
	Check(Calls == 7, "hull-down: a 13-spot search is spread over 7 slow ticks (got " .. Calls .. ")")
	Check(MaxPer <= 6, "hull-down: at most 6 traces in one tick (got " .. MaxPer .. ")")
	local P = U.Path and U.Path[1]
	Check(U.PathWhy == "hulldown" and P and math.abs(P.x - 440) < 1 and math.abs(P.y) < 1,
		"hull-down: picks the spot just behind the berm toward the threat (gun clears it, hull does not)")
	Check(U.InHold == false and U.Arrived == false and U.HullDownSpot == true, "hull-down: leaves hold to drive the short move there")

	-- Arrived there and holding again: the same threat bearing starts no new search.
	U.Pos, U.InHold, U.Arrived, U.Path = Vector(440, 0, 20), true, true, nil
	Now = Now + 20
	Traces = 0
	U:HullDown(Now)
	Check(Traces == 0 and not U.HdI and U.Path == nil, "hull-down: same threat bearing, no new search")

	-- The threat moves far round: a fresh search.
	U.Target.Point = Vector(0, 3000, 100)
	Now = Now + 20
	U:HullDown(Now)
	Check(U.HdI ~= nil, "hull-down: the threat bearing turned, a new search starts")

	-- No berm: every spot is exposed; nothing to move to.
	Berm = nil
	local E = Make()
	for _ = 1, 8 do E:HullDown(Now) Now = Now + 0.5 end
	Check(E.Path == nil and E.HullDownSpot == false and E.InHold == true, "hull-down: no crest anywhere, it stays where it is")
	Berm = 45

	-- Recruits never do it; nothing runs without a threat.
	local R = Make({ HullDown = false })
	Traces = 0
	R:HullDown(Now)
	Check(Traces == 0 and R.Path == nil, "hull-down: below Regular difficulty it never searches")
	local N = Make()
	N.Target = nil
	Traces = 0
	N:HullDown(Now)
	Check(Traces == 0 and N.Path == nil, "hull-down: no threat, no traces")

	-- A new order forgets the search.
	U:SetOrder(nil)
	Check(U.HdI == nil and U.HdYaw == nil and U.HullDownSpot == nil, "hull-down: a new order clears the search")

	-- Tactic labels (pb_hud_tactics): the most specific state wins; the vocabulary fits its 4-bit wire field.
	Check(#PB.Tactics <= 31, "tactics: the vocabulary fits its 5-bit field")
	local function Tac(F) return PB.Tactics[setmetatable(F, PB.Units.Meta):Tactic(100)] end
	Check(Tac({ Target = { Visible = true }, Overwatch = true }) == "engaging", "tactics: a visible target beats everything")
	Check(Tac({ Order = { Relocated = true } }) == "breaking contact", "tactics: a relocation under way is breaking contact")
	Check(Tac({ Overwatch = true, Order = { Task = "assault" } }) == "overwatch", "tactics: halted covering is overwatch")
	Check(Tac({ BoundFriends = 1, BoundAt = 99.5, Order = { Task = "assault" } }) == "bounding", "tactics: the moving half is bounding")
	Check(Tac({ BoundFriends = 1, BoundAt = 90, Order = { Task = "assault" } }) == "assault", "tactics: a stale bound count is not bounding")
	Check(Tac({ PathWhy = "hulldown" }) == "to hull-down" and Tac({ InHold = true, HullDownSpot = true }) == "hull-down", "tactics: hull-down move and spot")
	Check(Tac({ Why = "blocked_world", Order = { Task = "stage" } }) == "stuck", "tactics: a stall shows as stuck")
	Check(Tac({ Order = { Task = "stage" }, InHold = true }) == "staging" and Tac({ Order = { Task = "evade" } }) == "evading", "tactics: the general's task names the rest")
	Check(Tac({ InHold = true }) == "holding" and Tac({ Moving = true }) == "moving" and Tac({}) == nil, "tactics: plain hold, move, nothing")
	Check(Tac({ Order = { Task = "scout" }, InHold = true }) == "scouting", "tactics: the light tank watching the objective is scouting")
	Check(Tac({ Order = { Task = "support" } }) == "fire support", "tactics: artillery held back is fire support")
	util.TraceLine, util.TraceHull, util.PointContents, CurTime = SavedTL, SavedTH, SavedPC, SavedCT

	-- Drive level of detail: far from every player and on course, the drive lane steps at 5 Hz; a real turn or being near
	-- brings it back to 15 Hz.
	Check(math.abs(PB.Units.DriveDt({ DriveFar = true, DriveErr = 3 }) - 1 / 5) < 1e-9, "drive LOD: far and on course, 5 Hz")
	Check(math.abs(PB.Units.DriveDt({ DriveFar = true, DriveErr = 40 }) - 1 / 15) < 1e-9 and math.abs(PB.Units.DriveDt({ DriveFar = false, DriveErr = 3 }) - 1 / 15) < 1e-9
		and math.abs(PB.Units.DriveDt({ DriveFar = true }) - 1 / 15) < 1e-9, "drive LOD: turning, near a player, or no heading yet: 15 Hz")
	Check(math.abs(PB.Units.DriveDt({ DriveIdle = true, DriveErr = 2 }) - 1 / 5) < 1e-9 and math.abs(PB.Units.DriveDt({ DriveIdle = true, DriveErr = 30 }) - 1 / 15) < 1e-9,
		"drive LOD: parked in a hold and lined up, 5 Hz; turning to a new threat, 15 Hz")
	Check(PB.Units.FastDt({ DriveFar = true }) == 0.4 and PB.Units.FastDt({}) == 0.1, "fast LOD: a far, calm vehicle runs the fast lane at 2.5 Hz, otherwise 10 Hz")

	-- Holding is never a stall: a vehicle holding and turning to face its threat ends the drive step without the wish to
	-- move (the live stall log had why=hold / hulldown / overwatch / arrived and recycled parked vehicles).
	do
		local H = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(1, 0, 0), InHold = true,
			WantsMove = true, Casemate = false, HaltUntil = 0, YieldUntil = 0, RecoverUntil = 0, AvoidUntil = 0, Actions = {}, Diff = { Angling = false },
			Traits = { Angle = 0 }, Target = { Visible = true, Point = Vector(0, 3000, 0) }, Order = { Type = "defend", Pos = Vector(0, 0, 0) },
			Baseplate = { GetForward = function() return Vector(1, 0, 0) end } }, PB.Units.Meta)
		local Ok, Err = pcall(H.Drive, H, 50)
		Check(Ok and H.WantsMove == false, "hold: turning to face a threat while holding is not a wish to move (" .. tostring(Err) .. ")")
	end

	-- Body-shielding (Unit:UpdateFire): a friendly player in the line of fire stops the shot, and after 4 s of it the
	-- vehicle sidesteps for a new angle instead of waiting forever; it never fires through the friendly.
	do
		local SavedPHT, SavedSZ, SavedCT2 = PB.PlayerHostileTo, PB.CV.SafeZone, CurTime
		local Friend = { Valid = true, IsPlayer = function() return true end }
		PB.PlayerHostileTo = function() return false end
		PB.CV.SafeZone = PB.CV.SafeZone or { GetBool = function() return true end }
		TestTrace = function(T, O) O.Hit, O.HitWorld, O.Fraction, O.Entity, O.HitPos, O.StartSolid = true, false, 0.5, Friend, T.endpos, false return O end
		local T0 = 300
		CurTime = function() return T0 end
		local S = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), AimValid = true, AimPoint = Vector(3000, 0, 0), Diff = { Reaction = 0 },
			Traits = {}, T = { Filter = {} }, Actions = {}, NextMissile = 0, HaltUntil = 0, SmokeUntil = 0, Order = { Type = "defend", Pos = Vector(0, 0, 0) },
			Target = { Visible = true, Acquired = 0, Unit = { Alive = true } }, Ents = {} }, PB.Units.Meta)
		local Moved = false
		S.Sidestep = function(U, Dx, Dy, Now) Moved = Dx > 0 and math.abs(Dy) < 1e-6 return true end
		local Ok, Err = pcall(S.UpdateFire, S, T0)
		Check(Ok and not Moved and S.ShieldSince == T0, "shield: a friendly player in the line of fire stops the shot (" .. tostring(Err) .. ")")
		T0 = 303.9 pcall(S.UpdateFire, S, T0)
		Check(not Moved, "shield: under 4 s it waits")
		T0 = 304.1 pcall(S.UpdateFire, S, T0)
		Check(Moved and S.ShieldSince == nil, "shield: after 4 s of being body-blocked it sidesteps across its line of fire")
		TestTrace = nil
		PB.PlayerHostileTo, PB.CV.SafeZone, CurTime = SavedPHT, SavedSZ, SavedCT2
	end
end
