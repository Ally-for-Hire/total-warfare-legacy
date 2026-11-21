-- One record of how each dupe drives (Units.Hull, owner STATE 194: features feed each other). What a vehicle measures on
-- real physics (top speed, pivot rate, braking, turning circle; Unit:LearnDrive) is kept per dupe: the next vehicle of
-- that dupe plans its corners with it from the first one, and fake drive (FD.Learned, the same table: it was read but
-- never written) moves it like the real thing. Nothing is learned while faked: the model would teach itself.
return function(check, root)
	local units, meta = PB.Units, PB.Units.Meta
	local entry = { ID = "hull-test" }
	units.Hull[entry.ID] = nil
	local u = setmetatable({ Entry = entry, Vel = Vector(400, 0, 0), Wheeled = true, CmdThr = 1, CmdTurn = 0 }, { __index = meta })
	for t = 1, 20 do u:LearnDrive(t * 0.1) end -- cruising flat out
	u.CmdTurn, u.CmdTurnT, u.YawRate = 1, 2, 30
	for t = 21, 40 do u:LearnDrive(t * 0.1) end -- a long turn: radius = speed / yaw rate
	local h = units.Hull[entry.ID]
	check(h and h.Vmax and h.Vmax >= 390, "hull: a dupe's top speed is kept from real driving")
	check(h and h.TurnRadius and math.abs(h.TurnRadius - 400 / math.rad(30)) < 120, "hull: and its turning circle")

	local fresh = units.Create and units.SeedHull and setmetatable({ Entry = entry }, { __index = meta })
	units.SeedHull(fresh)
	check(fresh.TurnRadius == h.TurnRadius, "hull: the next vehicle of that dupe starts with it (corner planning from the first corner)")

	local fake = setmetatable({ Entry = { ID = "hull-fake" }, Vel = Vector(900, 0, 0), Wheeled = true, CmdThr = 1, CmdTurn = 0, Fake = true }, { __index = meta })
	units.Hull["hull-fake"] = nil
	for t = 1, 20 do fake:LearnDrive(t * 0.1) end
	check(units.Hull["hull-fake"] == nil or units.Hull["hull-fake"].Vmax == nil, "hull: nothing is learned while PB fakes the drive")

	-- Acceleration and climb from the vehicle itself (owner STATE 159): speed gained at full throttle on the straight from
	-- low speed, and the steepest grade it held speed on (a smoothed pitch, so a bump is not a hill).
	local acc = setmetatable({ Entry = { ID = "hull-acc" }, Vel = Vector(40, 0, 0), Wheeled = true, CmdThr = 1, CmdTurn = 0,
		Fwd = Vector(1, 0, 0) }, { __index = meta })
	units.Hull["hull-acc"] = { Vmax = 600 }
	for t = 1, 20 do acc.Vel = Vector(40 + t * 15, 0, 0) acc:LearnDrive(t * 0.1) end -- 150 u/s2
	local ha = units.Hull["hull-acc"]
	check(ha.Accel and math.abs(ha.Accel - 150) < 20, "hull: low-speed acceleration is measured (" .. tostring(ha.Accel) .. ")")
	local f = Vector(1, 0, math.tan(math.rad(25))) f:Normalize()
	acc.Fwd, acc.Vel = f, Vector(200, 0, 0)
	for t = 21, 60 do acc:LearnDrive(t * 0.1) end
	check(ha.Climb and ha.Climb > 20 and ha.Climb <= 26, "hull: a held 25 degree climb is kept (" .. tostring(ha.Climb) .. ")")
	acc.Fwd = Vector(0.5, 0, 0.866)
	acc:LearnDrive(6.1)
	acc.Fwd = Vector(1, 0, 0)
	for t = 62, 64 do acc:LearnDrive(t * 0.1) end
	check(ha.Climb <= 30, "hull: one jolt to 60 degrees is not a climb")

	-- Kept with the map's learned data (sv_persist SaveAdapt / LoadAdapt): a new session starts where the last one ended.
	local saved = units.ExportHull and units.ExportHull()
	check(saved and saved["hull-test"] and saved["hull-test"].TurnRadius == h.TurnRadius, "hull: exported with the map's learned data")
	units.Hull["hull-test"] = nil
	units.ImportHull(saved)
	check(units.Hull["hull-test"] and units.Hull["hull-test"].Vmax == h.Vmax, "hull: a new session reads it back")
	units.ImportHull({ bad = { Vmax = 0 / 0, TurnRadius = "x", BrakeDecel = 1e9, Yaw = 40 } })
	local bad = units.Hull.bad
	check(bad and bad.Vmax == nil and bad.TurnRadius == nil and bad.BrakeDecel == nil and bad.Yaw == 40, "hull: a corrupt file keeps only sane numbers")
	units.Hull.bad = nil

	dofile(root .. "lua/pb/sv_fakedrive.lua")
	local fd = PB.FakeDrive
	check(fd.Learned == units.Hull, "hull: fake drive reads the same record")
	local plain = fd.Model(400, 12000, false, 150, 80)
	local learned = fd.Model(400, 12000, false, 150, 80, { TurnRadius = 1200 })
	check(learned.TurnRadius > plain.TurnRadius + 300, "hull: a faked car turns on its measured circle")
	local ref = plain.Vmax * 0.2
	local strong = fd.Model(400, 12000, false, 150, 80, { Accel = fd.Accel(plain, ref, 0) * 2 })
	check(math.abs(fd.Accel(strong, ref, 0) - fd.Accel(plain, ref, 0) * 2) < 15, "hull: a faked vehicle accelerates as measured")
	local goat = fd.Model(400, 12000, false, 150, 80, { Climb = plain.ClimbDeg + 10 })
	check(goat.ClimbDeg >= plain.ClimbDeg + 9, "hull: and climbs what it was seen to climb")
end
