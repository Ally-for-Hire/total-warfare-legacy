-- The general's think in phases (review P1-5, owner STATE 154): G:Think (sv_general_think.lua) runs one method per
-- phase, in this order, on one per-think table. The behaviour is the sims' (general_sim.lua); this pins the shape.
return function(check, root)
	local gValue = PB.General.Meta
	local order = { "PhaseCount", "PhaseHunts", "PhaseSync", "PhaseLocalDefence", "PhaseReserve", "PhaseObjective", "PhasePressure",
		"PhaseMain", "PhaseOrders", "PhasePurchase", "PhasePlan" }
	local seen, saved = {}, {}
	for _, k in ipairs(order) do
		saved[k] = gValue[k]
		gValue[k] = function(self, t) seen[#seen + 1] = k return saved[k](self, t) end
	end
	local g = PB.General.New({ Name = "phases" })
	local r = g:Think({ Now = 1, Home = { x = 0, y = 0, z = 0 }, Zones = {}, Units = {}, Threats = {}, Roles = { "MBT" } })
	for _, k in ipairs(order) do gValue[k] = saved[k] end
	check(table.concat(seen, " ") == table.concat(order, " "), "phases: G:Think runs every phase once, in order (" .. table.concat(seen, " ") .. ")")
	check(r and r.Plan == "hold" and r.Orders and #r.Orders == 0, "phases: an empty world plans hold with no orders")
end
