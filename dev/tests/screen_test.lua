-- Infantry screening (sv_infantry_brain.lua): in close terrain a squad escorting an advancing vehicle out of contact
-- walks ahead of it; in the open, or in contact, it keeps the wedge behind the hull. Close terrain is a fact of the spot
-- (map brushes never move): at most 4 traces per map cell, shared by every vehicle, never repeated.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	local inf = TW.Infantry
	local savedSpacing, savedSched, savedTL = inf.SlotSpacing, timer.Create, util.TraceLine
	inf.SlotSpacing = inf.SlotSpacing or 80
	timer.Create = function() end
	dofile(root .. "lua/tw/sv_infantry_brain.lua")
	timer.Create = savedSched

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
	local src = io.open(root .. "lua/tw/sv_infantry_brain.lua"):read("*a")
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
	local part = { Valid = true, TW_Unit = unit }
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
	-- Men who route themselves go straight for the order: a flank point moving with the squad walked it in circles for
	-- minutes (no contact for 260 to 400 s).
	local savedBrain, savedWays, savedNav = TW.Brain, TW.Ways, TW.Nav
	TW.Nav = nil -- the suite may leave a ready one behind
	TW.Brain = { New = function() return { Begin = function() return { Key = "flank_left", Step = function() return "running" end, Abort = function() end, Hold = function() end } end } end }
	local goal = Vector(4000, 0, 0)
	local squad = { Pos = Vector(0, 0, 0), Members = { { loco = {} } } }
	TW.Ways = { Routes = function() return true end }
	local reach, run = inf.SquadReach(squad, goal, 1, false)
	check(reach == goal and run == true, "reach: routed men run straight for the order")
	TW.Ways = nil
	local other = inf.SquadReach({ Pos = Vector(0, 0, 0), Members = { {} } }, goal, 1, false)
	check(other ~= goal, "reach: without routes the squad still tries another way round")
	TW.Nav = { Ready = true, Source = "grid" } -- the squad follows its own path round walls (Waypoint)
	check(inf.SquadReach({ Pos = Vector(0, 0, 0), Members = { {} } }, goal, 1, false) == goal, "reach: a squad with its own path marches it")
	TW.Nav = savedNav
	TW.Brain, TW.Ways = savedBrain, savedWays

	-- A squad told to clear a friendly launcher's blast walks out, in contact or not; an ordinary retreat stays a fight.
	local saved = { timer.Create, inf.Squads, TW.CV, TW.Ripple, inf.Dry, IsValid }
	local think
	timer.Create = function(name, _, _, fn) if name == "TW_InfantryThink" then think = fn end end
	dofile(root .. "lua/tw/sv_infantry_brain.lua")
	timer.Create = saved[1]
	TW.CV, TW.Ripple, inf.Dry = { Enabled = { GetBool = function() return true end } }, nil, nil
	IsValid = function(e) return e ~= nil and e.Valid == true end
	local function Fighter(at)
		local enemy = { Valid = true, GetPos = function() return at end }
		return { Valid = true, GetPos = function() return at end, GetEnemy = function() return enemy end, IsNPC = function() return false end,
			IsCurrentSchedule = function() return false end, SetSchedule = function() end, SetLastPosition = function(self, p) self.Sent = p end }
	end
	local out, now = Vector(2000, 0, 0), CurTime()
	local man = Fighter(Vector(0, 0, 0))
	inf.Squads = { { Id = 1, NextThink = 0, Members = { man }, Order = { Type = "retreat", Pos = out, Clear = now + 30 } } }
	if think then think() end
	check(man.Sent ~= nil and man.Sent.x == 2000, "clear: a squad in contact still walks out of a friendly launcher's blast")
	inf.Squads[1].NextThink, inf.Squads[1].Order.Clear, man.Sent = 0, now - 1, nil
	if think then pcall(think) end
	check(man.Sent == nil, "clear: once it runs out, the squad fights again")
	inf.Squads, TW.CV, TW.Ripple, inf.Dry, IsValid = saved[2], saved[3], saved[4], saved[5], saved[6]
	util.TraceLine, inf.SlotSpacing = savedTL, savedSpacing
end
