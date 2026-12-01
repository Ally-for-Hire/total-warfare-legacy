-- A forward depot is worth taking out (owner STATE 194: features feed each other). When a unit rearms at a zone its side
-- holds (sv_resupply.lua R.Rearmed), every enemy side that has it in sight (fresh in that side's intel) marks the zone:
-- its general values it more for a while (Intel.DepotValue, on top of a player's ping), and only a rival that saw it
-- answers on the radio (the reply "{zone} just went on the target list" is then true).
return function(check)
	local intel = TW.Intel
	local savedHostile = TW.BasesHostile
	local blue, red, green = { Name = "blue" }, { Name = "red" }, { Name = "green" }
	TW.BasesHostile = function(a, b) return a ~= b and not (a == blue and b == green or a == green and b == blue) end
	local zone = { IsValid = function() return true end }
	local u = { Id = 4242, Base = blue }
	intel.ByBase[red], intel.ByBase[green] = nil, nil
	intel.For(red):See(4242, "MBT", 200, Vector(0, 0, 0), 100)
	local heard = intel.MarkDepot(u, zone, 105, { blue, red, green })
	check(heard[red] and not heard[green] and not heard[blue], "depot intel: an enemy that sees the unit learns of the depot; an ally and the owner do not")
	check(intel.DepotValue(red, zone, 106) > 1, "depot intel: that enemy's general values the zone more")
	check(intel.DepotValue(red, zone, 106 + intel.DEPOT_FOR) == 1, "depot intel: for a while, then the mark fades")
	check(intel.DepotValue(green, zone, 106) == 1, "depot intel: a side that saw nothing does not")
	local stale = intel.MarkDepot(u, zone, 100 + intel.DEPOT_SEEN_S + 1, { red })
	check(not stale[red], "depot intel: an old sighting is not seeing the rearm")
	TW.BasesHostile = savedHostile
end
