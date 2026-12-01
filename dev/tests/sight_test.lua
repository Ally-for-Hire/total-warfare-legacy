-- Vehicles must not see through walls (sv_unit.lua sight). A trace that stops at a wall in front of the target is
-- blocked however far away it is (it counted as clear within the last 3 % of the distance: 300 u at 10 000 u), and a
-- target out of sight keeps the point where it was last seen instead of being tracked live through the building.
return function(check, root)
	local units = TW.Units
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
	hidden.Unit.Pos = Vector(3000, 0, 0)
	me.LastAttacker, me.LastHit, me.HitFrom = hidden.Unit, 7, Vector(3000, 0, 0)
	check(units.MayAcquire(me, hidden, false, 10), "sight: the enemy that hit it is (heard, not seen)")
	check(units.MayAcquire(me, hidden, false, 1000), "sight: still heard long after, while it stays where it fired from")
	hidden.Unit.Pos = Vector(3000, 2000, 0)
	check(not units.MayAcquire(me, hidden, false, 10), "sight: once it moves off from where it fired, it is no longer heard")
	check(units.Heard ~= nil, "sight: Units.Heard is the one rule")
	local src = io.open(root .. "lua/tw/sv_unit_drive.lua"):read("*a")
	check(not src:find("HIT_MEMORY", 1, true), "sight: turning to fight uses no hit-memory timer")
	check(units.MayAcquire(me, { Unit = {} }, true, 10), "sight: a visible enemy always may be")

	-- Where the threat is: the point a hit came from, while that knowledge holds. A known shooter until it moves off;
	-- an unknown one (a hidden gun) until this unit moves off the spot where it was hit. No clock.
	-- Losing a target: kept while it is still near the point it was last seen at (where the guns aim), dropped once it
	-- has moved off; no clock.
	check(units.Lost ~= nil, "sight: Units.Lost exists")
	if units.Lost then
		local foe = { Pos = Vector(5000, 0, 0) }
		local t = { Unit = foe, Point = Vector(5000, 0, 0), LastSeen = -1e6 }
		check(units.Lost(t) == false, "sight: an unseen target still where it was seen long ago is kept")
		foe.Pos = Vector(5000, 900, 0)
		check(units.Lost(t) == true, "sight: one that has moved off its last-seen point is lost")
	end
	local sensesrc = io.open(root .. "lua/tw/sv_unit_sense.lua"):read("*a")
	check(not sensesrc:find("now - (cur.LastSeen or 0) > 5", 1, true) and sensesrc:find("not cur.Visible and Units.Lost(cur)", 1, true) ~= nil,
		"sight: no 5 s target-drop clock; an unseen target is dropped once it is lost")
	check(units.ThreatAt ~= nil, "threat: Units.ThreatAt exists")
	if units.ThreatAt then
		local shooter = { Pos = Vector(4000, 0, 0), Alive = true }
		local v = { Pos = Vector(0, 0, 0), ThreatPt = Vector(4000, 0, 0), ThreatSpot = Vector(0, 0, 0), ThreatBy = shooter }
		check(units.ThreatAt(v) == v.ThreatPt, "threat: a known shooter still where it fired is the threat point")
		v.Pos = Vector(3000, 3000, 0)
		check(units.ThreatAt(v) == v.ThreatPt, "threat: the point holds while this unit moves (aim is recomputed from where it is)")
		shooter.Pos = Vector(4000, 1500, 0)
		check(units.ThreatAt(v) == nil, "threat: once the shooter moves off, the point is stale")
		shooter.Pos, shooter.Alive = Vector(4000, 0, 0), false
		check(units.ThreatAt(v) == nil, "threat: a dead shooter is no threat point")
		v.ThreatBy, v.Pos = false, Vector(100, 0, 0)
		check(units.ThreatAt(v) == v.ThreatPt, "threat: an unknown gun's point holds while the unit stays on the spot it was hit")
		v.Pos = Vector(1500, 0, 0)
		check(units.ThreatAt(v) == nil, "threat: once the unit moves off that spot, an unknown gun's point is stale")
	end
	for _, f in ipairs({ "sv_unit_drive.lua", "sv_unit_sense.lua", "sv_unit_tactics.lua", "sv_infantry_brain.lua" }) do
		local src = io.open(root .. "lua/tw/" .. f):read("*a")
		check(not src:find("ThreatDir and now - (self.ThreatTime", 1, true) and not src:find("ThreatDir and CurTime() - (unit.ThreatTime", 1, true)
			and not src:find("dir and now - (self.ThreatTime", 1, true), "threat: " .. f .. " reads the threat point, not a timed direction")
	end
end
