-- A goal vehicles gave up on is remembered for every vehicle, not only the one that failed (ws80 fuel: Azure sent
-- SPG-152 and then AA-35 to "hunt inf" at the same unreachable spot; each burned every route mode and was recycled).
return function(check, root)
	local units = PB.Units
	check(type(units.GoalFailed) == "function" and type(units.GoalFailedNear) == "function", "goal fail: Units.GoalFailed and GoalFailedNear exist")
	if type(units.GoalFailed) ~= "function" then return end
	units.GoalFails = {}
	units.GoalFailed(Vector(-3000, -12400, 0), 100)
	check(units.GoalFailedNear(Vector(-3300, -12000, 0), 150), "goal fail: a goal 500 u from a failed one is failed too")
	check(not units.GoalFailedNear(Vector(-1000, -12400, 0), 150), "goal fail: 2000 u away is not")
	check(not units.GoalFailedNear(Vector(-3000, -12400, 0), 100 + 91), "goal fail: forgotten after 90 s")
	for i = 1, 40 do units.GoalFailed(Vector(i * 5000, 0, 0), 200) end
	check(#units.GoalFails <= 16, "goal fail: the memory is bounded (" .. #units.GoalFails .. ")")

	-- The general does not hunt where vehicles just failed (the infantry still fight what they meet there).
	units.GoalFails = {}
	units.GoalFailed(Vector(-3000, -12400, 0), 100)
	local g = PB.General.New({ Name = "goal-fail" })
	local function Hunts(pos)
		local w = { Now = 110, Home = { x = 0, y = 0, z = 0 }, Zones = {}, Units = {}, Roles = { "MBT" },
			Threats = { { Key = "p1", Cls = "inf", Pos = pos, Cost = 40, Age = 0, Player = true, Toll = 400 } } }
		local t = { W = w, Cfg = g.Cfg, ZById = {} }
		g:PhaseHunts(t)
		return #t.Hunts
	end
	check(Hunts(Vector(-3000, -12400, 0)) == 0, "goal fail: no hunt at a spot vehicles just failed to reach")
	check(Hunts(Vector(3000, 12400, 0)) == 1, "goal fail: a hunt elsewhere still goes ahead")
	units.GoalFails = {}
end
