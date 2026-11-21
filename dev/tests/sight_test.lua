-- Vehicles must not see through walls (sv_unit.lua sight). A trace that stops at a wall in front of the target is
-- blocked however far away it is (it counted as clear within the last 3 % of the distance: 300 u at 10 000 u), and a
-- target out of sight keeps the point where it was last seen instead of being tracked live through the building.
return function(check)
	local units = PB.Units
	check(units.Unblocked(1, 10000) and units.Unblocked(0.998, 10000), "sight: a trace that reaches the aim point (within 40 u) is clear")
	check(not units.Unblocked(0.975, 10000), "sight: a wall 250 u in front of a target 10 000 u away blocks the view")
	check(not units.Unblocked(0.5, 400), "sight: a wall halfway blocks the view")

	local seenAt = Vector(100, 0, 0)
	local cur = { Visible = true, Point = seenAt, LastSeen = 5 }
	units.Refresh(cur, { Visible = false, Point = Vector(900, 0, 0), D = 1 }, 8)
	check(cur.Point == seenAt and cur.LastSeen == 5 and cur.Visible == false, "sight: a target behind a wall is aimed at where it was last seen, not tracked live")
	local now = Vector(950, 0, 0)
	units.Refresh(cur, { Visible = true, Point = now, D = 1 }, 9)
	check(cur.Point == now and cur.LastSeen == 9, "sight: seen again, its point is current")

	local me = { LastAttacker = nil, LastHit = 0 }
	local hidden = { Unit = {} }
	check(not units.MayAcquire(me, hidden, false, 10), "sight: an enemy nobody sees is not picked as a new target")
	me.LastAttacker, me.LastHit = hidden.Unit, 7
	check(units.MayAcquire(me, hidden, false, 10), "sight: the enemy that just hit it is (heard, not seen)")
	check(units.MayAcquire(me, { Unit = {} }, true, 10), "sight: a visible enemy always may be")
end
