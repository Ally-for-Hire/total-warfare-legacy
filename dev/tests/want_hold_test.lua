-- The purchase want is drawn once and held WantHold s while the threat it answers (WantCls) stays the same, so a base
-- does not cycle LT, AA, SPG, INF within minutes (live ws90); a new main threat re-draws at once.
return function(check)
	local gen = PB.General
	check(gen.Cfg.WantHold, "want hold: Gen.Cfg.WantHold exists")
	if not gen.Cfg.WantHold then return end
	local function World(now, cls)
		local units = {}
		for i = 1, 4 do units[i] = { Id = i, Cost = 120, Class = "MBT", Pos = Vector(i * 100, 0, 0) } end
		return { Now = now, Home = Vector(0, 0, 0), Units = units, Roles = { "MBT", "IFV", "LT", "SPG", "AA" }, Income = 5, AtCap = false,
			Foes = { Vector(30000, 0, 0) },
			Zones = { { Id = 1, Name = "far", Pos = Vector(20000, 0, 0), Radius = 800, Owner = -1, Value = 1, Contact = 0, Enemy = 0 } },
			Threats = { { Key = "u1", Cls = cls, Cost = 2000, Pos = Vector(15000, 0, 0), Age = 0 } } }
	end
	local g = gen.New({ Name = "want hold" })
	local first = g:Think(World(100, "light")).Want
	local same = true
	for k = 1, 9 do if g:Think(World(100 + k * 4, "light")).Want ~= first then same = false end end
	check(same, "want hold: the want holds across thinks within WantHold (" .. tostring(first) .. ")")
	local r = g:Think(World(140, "air"))
	check(r.WantCls == "air" and g.WantAt == 140, "want hold: a new main threat re-draws at once")
	local seen = {}
	for k = 1, 40 do seen[g:Think(World(140 + k * (gen.Cfg.WantHold + 1), "air")).Want] = true end
	local n = 0
	for _ in pairs(seen) do n = n + 1 end
	check(n >= 2, "want hold: after WantHold it is drawn again (" .. n .. " wants over 40 draws)")
end
