-- One threat belief for every calm/contact decision (turret rest, drive detail, overwatch, screening, sleep, ghost,
-- upgrade): a hit places a threat (Units.ThreatAt), the belief fades THREAT_FADE s after that evidence, and it ends at
-- once when the threat is no longer where it was. No caller keeps a clock of its own.
return function(check, root)
	local units = PB.Units
	check(units.Threatened ~= nil and units.K.THREAT_FADE ~= nil, "threat fade: Units.Threatened and Units.K.THREAT_FADE exist")
	if not units.Threatened then return end
	local fade = units.K.THREAT_FADE
	local shooter = { Alive = true, Pos = Vector(1000, 0, 0) }
	local u = { Pos = Vector(0, 0, 0), ThreatTime = 100, ThreatPt = Vector(1000, 0, 0), ThreatBy = shooter }
	check(units.Threatened(u, 100 + fade * 0.5) == true, "threat fade: a fresh hit from a shooter still there is a threat")
	check(units.Threatened(u, 100 + fade + 0.1) == false, "threat fade: the belief fades without fresh evidence")
	shooter.Pos = Vector(3000, 0, 0)
	check(units.Threatened(u, 100.5) == false, "threat fade: a shooter that has moved away is no threat, however fresh")
	shooter.Pos, shooter.Alive = Vector(1000, 0, 0), false
	check(units.Threatened(u, 100.5) == false, "threat fade: a dead shooter is no threat")
	local v = { Pos = Vector(0, 0, 0), ThreatTime = 100, ThreatPt = Vector(500, 0, 0), ThreatSpot = Vector(0, 0, 0), ThreatBy = false }
	check(units.Threatened(v, 101) == true, "threat fade: an unseen shooter's hit is a threat while the unit stays put")
	v.Pos = Vector(5000, 0, 0)
	check(units.Threatened(v, 101) == false, "threat fade: leaving the spot it was hit at ends an unseen threat")
	check(units.Threatened({ Pos = Vector(0, 0, 0) }, 100) == false, "threat fade: never hit, never threatened")
	for _, f in ipairs({ "sv_unit.lua", "sv_unit_sense.lua", "sv_unit_dormancy.lua", "sv_infantry_brain.lua", "sv_quota.lua" }) do
		local src = io.open(root .. "lua/pb/" .. f):read("*a")
		check(not src:find("(self.ThreatTime or", 1, true) and not src:find("(u.ThreatTime or", 1, true),
			"threat fade: " .. f .. " keeps no threat clock of its own")
	end
	local dorm = io.open(root .. "lua/pb/sv_unit_dormancy.lua"):read("*a")
	check(not dorm:find("SLEEP_CALM", 1, true), "threat fade: sleep has no calm timer")
end
