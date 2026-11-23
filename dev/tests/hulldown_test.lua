-- Hull-down (sv_unit_tactics.lua Unit:HullDown): a holding vehicle with a known threat finds a spot near its hold point where the
-- gun clears a crest and the hull does not, spread over slow ticks, and drives there; never searches without a threat,
-- below the difficulty that allows it, or again for the same threat bearing.
-- World: flat ground at z = 0 and a berm at x = 500, 45 u high, across every y. Threat at (3000, 0, 100).
return function(check, root)
	local savedTL, savedTH, savedPC, savedCT = util.TraceLine, util.TraceHull, util.PointContents, CurTime
	local berm = 45
	local traces = 0
	util.TraceLine = function(t)
		traces = traces + 1
		local o = t.output or {}
		local s, e = t.start, t.endpos
		o.Hit, o.Fraction, o.StartSolid = false, 1, false
		if s.x == e.x and s.y == e.y then -- straight down: the ground
			o.Hit, o.HitPos, o.Fraction = true, Vector(s.x, s.y, 0), 0.5
		elseif berm and (s.x - 500) * (e.x - 500) < 0 then -- the line crosses the berm: blocked when it passes below its top
			local f = (500 - s.x) / (e.x - s.x)
			if s.z + (e.z - s.z) * f < berm then o.Hit, o.Fraction = true, f end
		end
		return o
	end
	util.TraceHull = function(t) local o = t.output or {} o.Hit, o.StartSolid, o.Fraction = false, false, 1 return o end
	util.PointContents = function() return 0 end
	local now = 100
	CurTime = function() return now end

	local function Make(diff)
		return setmetatable({ Alive = true, Pos = Vector(0, 0, 20), InHold = true, Arrived = true, Diff = diff or { HullDown = true },
			Order = { Type = "defend", Pos = Vector(0, 0, 0) }, Target = { Visible = true, Point = Vector(3000, 0, 100) }, Ents = {} }, PB.Units.Meta)
	end

	local u = Make()
	local calls, maxPer = 0, 0
	repeat
		traces = 0
		u:HullDown(now)
		calls, maxPer = calls + 1, math.max(maxPer, traces)
		now = now + 0.5
	until not u.HdI or calls > 20
	check(calls == 7, "hull-down: a 13-spot search is spread over 7 slow ticks (got " .. calls .. ")")
	check(maxPer <= 6, "hull-down: at most 6 traces in one tick (got " .. maxPer .. ")")
	local p = u.Path and u.Path[1]
	check(u.PathWhy == "hulldown" and p and math.abs(p.x - 440) < 1 and math.abs(p.y) < 1,
		"hull-down: picks the spot just behind the berm toward the threat (gun clears it, hull does not)")
	check(u.InHold == false and u.Arrived == false and u.HullDownSpot == true, "hull-down: leaves hold to drive the short move there")

	-- Arrived there and holding again: the same threat bearing starts no new search.
	u.Pos, u.InHold, u.Arrived, u.Path = Vector(440, 0, 20), true, true, nil
	now = now + 20
	traces = 0
	u:HullDown(now)
	check(traces == 0 and not u.HdI and u.Path == nil, "hull-down: same threat bearing, no new search")

	-- The threat moves far round: a fresh search.
	u.Target.Point = Vector(0, 3000, 100)
	now = now + 20
	u:HullDown(now)
	check(u.HdI ~= nil, "hull-down: the threat bearing turned, a new search starts")

	-- No berm: every spot is exposed; nothing to move to.
	berm = nil
	local e = Make()
	for _ = 1, 8 do e:HullDown(now) now = now + 0.5 end
	check(e.Path == nil and e.HullDownSpot == false and e.InHold == true, "hull-down: no crest anywhere, it stays where it is")
	berm = 45

	-- Recruits never do it; nothing runs without a threat.
	local r = Make({ HullDown = false })
	traces = 0
	r:HullDown(now)
	check(traces == 0 and r.Path == nil, "hull-down: below Regular difficulty it never searches")
	local n = Make()
	n.Target = nil
	traces = 0
	n:HullDown(now)
	check(traces == 0 and n.Path == nil, "hull-down: no threat, no traces")

	-- A new order forgets the search.
	u:SetOrder(nil)
	check(u.HdI == nil and u.HdYaw == nil and u.HullDownSpot == nil, "hull-down: a new order clears the search")

	-- Tactic labels (pb_hud_tactics): the most specific state wins; the vocabulary fits its 4-bit wire field.
	check(#PB.Tactics <= 31, "tactics: the vocabulary fits its 5-bit field")
	local function Tac(f) return PB.Tactics[setmetatable(f, PB.Units.Meta):Tactic(100)] end
	check(Tac({ Target = { Visible = true }, Overwatch = true }) == "engaging", "tactics: a visible target beats everything")
	check(Tac({ Order = { Relocated = true } }) == "breaking contact", "tactics: a relocation under way is breaking contact")
	check(Tac({ Overwatch = true, Order = { Task = "assault" } }) == "overwatch", "tactics: halted covering is overwatch")
	check(Tac({ BoundFriends = 1, BoundAt = 99.5, Order = { Task = "assault" } }) == "bounding", "tactics: the moving half is bounding")
	check(Tac({ BoundFriends = 1, BoundAt = 90, Order = { Task = "assault" } }) == "assault", "tactics: a stale bound count is not bounding")
	check(Tac({ PlatFriends = 2, BoundAt = 99.5, Order = { Task = "assault" } }) == "column", "tactics: a platoon travelling together is in column")
	check(Tac({ PathWhy = "hulldown" }) == "to hull-down" and Tac({ InHold = true, HullDownSpot = true }) == "hull-down", "tactics: hull-down move and spot")
	check(Tac({ Why = "blocked_world", Order = { Task = "stage" } }) == "stuck", "tactics: a stall shows as stuck")
	check(Tac({ Order = { Task = "stage" }, InHold = true }) == "staging" and Tac({ Order = { Task = "evade" } }) == "evading", "tactics: the general's task names the rest")
	check(Tac({ InHold = true }) == "holding" and Tac({ Moving = true }) == "moving" and Tac({}) == nil, "tactics: plain hold, move, nothing")
	check(Tac({ Order = { Task = "scout" }, InHold = true }) == "scouting", "tactics: the light tank watching the objective is scouting")
	check(Tac({ Order = { Task = "support" } }) == "fire support", "tactics: artillery held back is fire support")
	util.TraceLine, util.TraceHull, util.PointContents, CurTime = savedTL, savedTH, savedPC, savedCT

	-- Drive level of detail: far from every player and on course, the drive lane steps at 5 Hz; a real turn or being near
	-- brings it back to 15 Hz.
	check(math.abs(PB.Units.DriveDt({ DriveFar = true, DriveErr = 3 }) - 1 / 5) < 1e-9, "drive LOD: far and on course, 5 Hz")
	check(math.abs(PB.Units.DriveDt({ DriveFar = true, DriveErr = 40 }) - 1 / 15) < 1e-9 and math.abs(PB.Units.DriveDt({ DriveFar = false, DriveErr = 3 }) - 1 / 15) < 1e-9
		and math.abs(PB.Units.DriveDt({ DriveFar = true }) - 1 / 15) < 1e-9, "drive LOD: turning, near a player, or no heading yet: 15 Hz")
	check(math.abs(PB.Units.DriveDt({ DriveIdle = true, DriveErr = 2 }) - 1 / 5) < 1e-9 and math.abs(PB.Units.DriveDt({ DriveIdle = true, DriveErr = 30 }) - 1 / 15) < 1e-9,
		"drive LOD: parked in a hold and lined up, 5 Hz; turning to a new threat, 15 Hz")
	check(PB.Units.FastDt({ DriveFar = true }) == 0.4 and PB.Units.FastDt({}) == 0.1, "fast LOD: a far, calm vehicle runs the fast lane at 2.5 Hz, otherwise 10 Hz")

	-- Holding is never a stall: a vehicle holding and turning to face its threat ends the drive step without the wish to
	-- move (the live stall log had why=hold / hulldown / overwatch / arrived and recycled parked vehicles).
	do
		local h = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), Vel = Vector(0, 0, 0), Fwd = Vector(1, 0, 0), InHold = true,
			WantsMove = true, Casemate = false, HaltUntil = 0, YieldUntil = 0, RecoverUntil = 0, AvoidUntil = 0, Actions = {}, Diff = { Angling = false },
			Traits = { Angle = 0 }, Target = { Visible = true, Point = Vector(0, 3000, 0) }, Order = { Type = "defend", Pos = Vector(0, 0, 0) },
			Baseplate = { GetForward = function() return Vector(1, 0, 0) end } }, PB.Units.Meta)
		local ok, err = pcall(h.Drive, h, 50)
		check(ok and h.WantsMove == false, "hold: turning to face a threat while holding is not a wish to move (" .. tostring(err) .. ")")
	end

	-- Body-shielding (Unit:UpdateFire): a friendly player in the line of fire stops the shot, and after 4 s of it the
	-- vehicle sidesteps for a new angle instead of waiting forever; it never fires through the friendly.
	do
		if not PB.Friendly then pcall(dofile, root .. "lua/pb/sv_factions.lua") end -- the fire veto asks PB.Friendly
		local savedPHT, savedSZ, savedCT2 = PB.PlayerHostileTo, PB.CV.SafeZone, CurTime
		local friend = { Valid = true, IsPlayer = function() return true end }
		PB.PlayerHostileTo = function() return false end
		PB.CV.SafeZone = PB.CV.SafeZone or { GetBool = function() return true end }
		TestTrace = function(t, o) o.Hit, o.HitWorld, o.Fraction, o.Entity, o.HitPos, o.StartSolid = true, false, 0.5, friend, t.endpos, false return o end
		local t0 = 300
		CurTime = function() return t0 end
		local s = setmetatable({ Alive = true, Pos = Vector(0, 0, 0), AimValid = true, AimPoint = Vector(3000, 0, 0), Diff = { Reaction = 0 },
			Traits = {}, T = { Filter = {} }, Actions = {}, NextMissile = 0, HaltUntil = 0, SmokeUntil = 0, Order = { Type = "defend", Pos = Vector(0, 0, 0) },
			Target = { Visible = true, Acquired = 0, Unit = { Alive = true } }, Ents = {} }, PB.Units.Meta)
		local moved = false
		s.Sidestep = function(u, dx, dy, now) moved = dx > 0 and math.abs(dy) < 1e-6 return true end
		local ok, err = pcall(s.UpdateFire, s, t0)
		check(ok and not moved and s.ShieldSince == t0, "shield: a friendly player in the line of fire stops the shot (" .. tostring(err) .. ")")
		t0 = 303.9 pcall(s.UpdateFire, s, t0)
		check(not moved, "shield: under 4 s it waits")
		t0 = 304.1 pcall(s.UpdateFire, s, t0)
		check(moved and s.ShieldSince == nil, "shield: after 4 s of being body-blocked it sidesteps across its line of fire")
		TestTrace = nil
		PB.PlayerHostileTo, PB.CV.SafeZone, CurTime = savedPHT, savedSZ, savedCT2
	end
end
