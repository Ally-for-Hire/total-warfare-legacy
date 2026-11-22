-- Infantry screening (sv_infantry_brain.lua): in close terrain a squad escorting an advancing vehicle out of contact
-- walks ahead of it; in the open, or in contact, it keeps the wedge behind the hull. Close terrain is a fact of the spot
-- (map brushes never move): at most 4 traces per map cell, shared by every vehicle, never repeated.
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	local inf = PB.Infantry
	local savedSpacing, savedSched, savedTL = inf.SlotSpacing, PB.Sched, util.TraceLine
	inf.SlotSpacing = inf.SlotSpacing or 80
	PB.Sched = setmetatable({ Every = function() end }, { __index = savedSched })
	dofile(root .. "lua/pb/sv_infantry_brain.lua")
	PB.Sched = savedSched

	local walls, traces = 4, 0
	util.TraceLine = function(t)
		traces = traces + 1
		local o = t.output or {}
		-- Walls on the first Walls diagonals (in CLOSE_DIRS order), each 500 u out.
		local i = (t.endpos.x > t.start.x and 1 or 3) + (t.endpos.y < t.start.y and 1 or 0)
		o.Hit = i <= walls
		return o
	end
	local fwd = Vector(1, 0, 0)
	local function U(x) return { Pos = Vector(x or 0, 0, 0), Footprint = 150, Baseplate = { GetForward = function() return fwd end } } end

	if inf.CloseReset then inf.CloseReset() end
	local a = U()
	traces = 0
	check(inf.CloseTerrain(a, 10) == true and traces == 3, "screen: walls on every side is close terrain, decided after 3 hits")
	traces = 0
	inf.CloseTerrain(a, 11)
	inf.CloseTerrain(a, 1e6)
	inf.CloseTerrain(U(), 12)
	check(traces == 0, "screen: the spot's answer is kept for good and shared by every vehicle there")
	walls = 1
	local b = U(5000)
	traces = 0
	check(inf.CloseTerrain(b, 10) == false and traces == 3, "screen: open ground is not close terrain, decided early")
	walls = 4
	local src = io.open(root .. "lua/pb/sv_infantry_brain.lua"):read("*a")
	check(not src:find("CloseAt", 1, true), "screen: no per-vehicle re-trace timer")

	local c = U()
	check(inf.Screening(c, 100, true) == true, "screen: advancing in close terrain out of contact, the squad screens")
	check(not inf.Screening(c, 100, false), "screen: a halted vehicle keeps its squad behind")
	c.Target = { Point = Vector(2000, 0, 0) }
	check(not inf.Screening(c, 100, true), "screen: in contact the squad drops back behind the hull")
	c.Target, c.ThreatTime, c.ThreatPt, c.ThreatSpot, c.ThreatBy = nil, 95, Vector(800, 0, 0), Vector(0, 0, 0), false
	check(not inf.Screening(c, 100, true), "screen: hit in the last 10 s, no screening")

	c.ThreatTime = nil
	local ahead = inf.EscortSlots(c, 4, {}, true)
	local behind = inf.EscortSlots(c, 4, {}, false)
	local allAhead, allBehind = true, true
	for i = 1, 4 do
		if ahead[i].x <= 150 then allAhead = false end
		if behind[i].x >= -150 then allBehind = false end
	end
	check(allAhead and allBehind, "screen: screening slots lead the vehicle; otherwise they trail it")

	-- Pinners: what our infantry fights is a priority for our vehicles, for 5 s; a vehicle part maps to its unit.
	local base, other = {}, {}
	local unit = { Alive = true }
	local part = { Valid = true, PB_Unit = unit }
	local npc = { Valid = true }
	inf.MarkPinner(base, part, 200)
	check(inf.Pinning(base, unit, 202) and not inf.Pinning(base, part, 202), "pin: a vehicle part our soldiers fight marks its unit")
	check(not inf.Pinning(other, unit, 202), "pin: only our own side's infantry counts")
	check(not inf.Pinning(base, unit, 206), "pin: stale after 5 s")
	inf.MarkPinner(base, npc, 210)
	local n = 0 for _ in pairs(inf.Pinners[base]) do n = n + 1 end
	check(n == 1 and inf.Pinning(base, npc, 211), "pin: marking again drops stale entries (bounded table)")
	inf.MarkPinner(base, nil, 212)
	check(not inf.Pinning(base, nil, 212), "pin: nothing engaged, nothing marked")
	util.TraceLine, inf.SlotSpacing = savedTL, savedSpacing
end
