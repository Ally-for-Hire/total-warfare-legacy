-- Route avoidances: a hostile base's exclusion is avoided hard; a friendly base's solid console gets a small, flat zone.
return function(Check)
	local Units = PB.Units
	local Saved = { AB = PB.ActiveBases, BH = PB.BasesHostile, CA = Units.ChokeAvoid }
	local Own = { GetPos = function() return Vector(100, 0, 0) end, GetExclusion = function() return 1000 end }
	local Foe = { GetPos = function() return Vector(9000, 0, 0) end, GetExclusion = function() return 1000 end }
	PB.ActiveBases = function() return { Own, Foe } end
	PB.BasesHostile = function(A, B) return A ~= B end
	Units.ChokeAvoid = function() end
	local U = { Base = Own, Footprint = 200, Diff = {} }
	local A = Units.Avoidances(U)
	Check("avoid: two zones", #A == 2)
	Check("avoid: own base console, small and flat", A[1][1].x == 100 and A[1][2] == (160 + 120) ^ 2 and A[1][3] == 6 and A[1][4] == true)
	Check("avoid: hostile base exclusion, large and heavy", A[2][1].x == 9000 and A[2][2] == 1100 ^ 2 and A[2][3] == 25)
	U.Footprint = 400
	Check("avoid: a wider hull steers wider", Units.Avoidances(U)[1][2] == (160 + 240) ^ 2)

	-- Pushed off a held spot: drives back, no longer arrived (a stale flag mislabelled its stalls).
	local Re = 0
	local H = setmetatable({ InHold = true, Arrived = true, Order = { Pos = Vector(0, 0, 0) }, Pos = Vector(1000, 0, 0),
		Repath = function() Re = Re + 1 end }, Units.Meta)
	Check("hold: pushed 1000 u off leaves hold and arrival", H:LeaveHoldIfPushed() and not H.InHold and not H.Arrived and Re == 1)
	H.InHold, H.Arrived, H.Pos = true, true, Vector(500, 0, 0)
	Check("hold: 500 u off is still holding", not H:LeaveHoldIfPushed() and H.InHold and H.Arrived and Re == 1)
	PB.ActiveBases, PB.BasesHostile, Units.ChokeAvoid = Saved.AB, Saved.BH, Saved.CA
end
