-- Route avoidances: a hostile base's exclusion is avoided hard; a friendly base's solid console gets a small, flat zone.
return function(check)
	local units = TW.Units
	local saved = { AB = TW.ActiveBases, BH = TW.BasesHostile, CA = units.ChokeAvoid }
	local own = { GetPos = function() return Vector(100, 0, 0) end, GetExclusion = function() return 1000 end }
	local foe = { GetPos = function() return Vector(9000, 0, 0) end, GetExclusion = function() return 1000 end }
	TW.ActiveBases = function() return { own, foe } end
	TW.BasesHostile = function(a, b) return a ~= b end
	units.ChokeAvoid = function() end
	local u = { Base = own, Footprint = 200, Diff = {} }
	local a = units.Avoidances(u)
	check("avoid: two zones", #a == 2)
	check("avoid: own base console, small and flat", a[1][1].x == 100 and a[1][2] == (160 + 120) ^ 2 and a[1][3] == 6 and a[1][4] == true)
	check("avoid: hostile base exclusion, large and heavy", a[2][1].x == 9000 and a[2][2] == 1100 ^ 2 and a[2][3] == 25)
	u.Footprint = 400
	check("avoid: a wider hull steers wider", units.Avoidances(u)[1][2] == (160 + 240) ^ 2)

	-- Pushed off a held spot: drives back, no longer arrived (a stale flag mislabelled its stalls).
	local re = 0
	local h = setmetatable({ InHold = true, Arrived = true, Order = { Pos = Vector(0, 0, 0) }, Pos = Vector(1000, 0, 0),
		Repath = function() re = re + 1 end }, units.Meta)
	check("hold: pushed 1000 u off leaves hold and arrival", h:LeaveHoldIfPushed() and not h.InHold and not h.Arrived and re == 1)
	h.InHold, h.Arrived, h.Pos = true, true, Vector(500, 0, 0)
	check("hold: 500 u off is still holding", not h:LeaveHoldIfPushed() and h.InHold and h.Arrived and re == 1)
	TW.ActiveBases, TW.BasesHostile, units.ChokeAvoid = saved.AB, saved.BH, saved.CA
end
