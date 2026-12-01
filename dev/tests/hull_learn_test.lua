-- One record of how each dupe drives (Units.Hull, owner STATE 194: features feed each other). What a vehicle measures on
-- real physics (braking, turning circle; Unit:LearnDrive) is kept per dupe: the next vehicle of that dupe plans its
-- corners with it from the first one.
return function(check, root)
	local units, meta = TW.Units, TW.Units.Meta
	local entry = { ID = "hull-test" }
	units.Hull[entry.ID] = nil
	local u = setmetatable({ Entry = entry, Vel = Vector(400, 0, 0), Wheeled = true, CmdThr = 1, CmdTurn = 0 }, { __index = meta })
	for t = 1, 20 do u:LearnDrive(t * 0.1) end -- cruising flat out
	u.CmdTurn, u.CmdTurnT, u.YawRate = 1, 2, 30
	for t = 21, 40 do u:LearnDrive(t * 0.1) end -- a long turn: radius = speed / yaw rate
	local h = units.Hull[entry.ID]
	check(h and h.TurnRadius and math.abs(h.TurnRadius - 400 / math.rad(30)) < 120, "hull: a dupe's turning circle is kept from real driving")

	local fresh = units.Create and units.SeedHull and setmetatable({ Entry = entry }, { __index = meta })
	units.SeedHull(fresh)
	check(fresh.TurnRadius == h.TurnRadius, "hull: the next vehicle of that dupe starts with it (corner planning from the first corner)")

	-- Kept with the map's learned data (sv_persist SaveAdapt / LoadAdapt): a new session starts where the last one ended.
	local saved = units.ExportHull and units.ExportHull()
	check(saved and saved["hull-test"] and saved["hull-test"].TurnRadius == h.TurnRadius, "hull: exported with the map's learned data")
	units.Hull["hull-test"] = nil
	units.ImportHull(saved)
	check(units.Hull["hull-test"] and units.Hull["hull-test"].TurnRadius == h.TurnRadius, "hull: a new session reads it back")
	units.ImportHull({ bad = { TurnRadius = 0 / 0, BrakeDecel = 1e9, TipKmh = 40, Vmax = 500 } })
	local bad = units.Hull.bad
	check(bad and bad.TurnRadius == nil and bad.BrakeDecel == nil and bad.Vmax == nil and bad.TipKmh == 40, "hull: a corrupt or old file keeps only sane, known numbers")
	units.Hull.bad = nil
end
