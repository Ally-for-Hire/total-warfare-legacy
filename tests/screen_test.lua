-- Infantry screening (sv_infantry_brain.lua): in close terrain a squad escorting an advancing vehicle out of contact
-- walks ahead of it; in the open, or in contact, it keeps the wedge behind the hull. Close terrain costs at most 4
-- traces per vehicle per 2 s.
return function(Check, Root)
	PB.Infantry = PB.Infantry or {}
	local Inf = PB.Infantry
	local SavedSpacing, SavedSched, SavedTL = Inf.SlotSpacing, PB.Sched, util.TraceLine
	Inf.SlotSpacing = Inf.SlotSpacing or 80
	PB.Sched = setmetatable({ Every = function() end }, { __index = SavedSched })
	dofile(Root .. "lua/pb/sv_infantry_brain.lua")
	PB.Sched = SavedSched

	local Walls, Traces = 4, 0
	util.TraceLine = function(T)
		Traces = Traces + 1
		local O = T.output or {}
		-- Walls on the first Walls diagonals (in CLOSE_DIRS order), each 500 u out.
		local I = (T.endpos.x > T.start.x and 1 or 3) + (T.endpos.y < T.start.y and 1 or 0)
		O.Hit = I <= Walls
		return O
	end
	local Fwd = Vector(1, 0, 0)
	local function U() return { Pos = Vector(0, 0, 0), Footprint = 150, Baseplate = { GetForward = function() return Fwd end } } end

	local A = U()
	Traces = 0
	Check(Inf.CloseTerrain(A, 10) == true and Traces == 3, "screen: walls on every side is close terrain, decided after 3 hits")
	Traces = 0
	Inf.CloseTerrain(A, 11)
	Check(Traces == 0, "screen: the answer is cached for 2 s")
	Walls = 1
	local B = U()
	Traces = 0
	Check(Inf.CloseTerrain(B, 10) == false and Traces == 3, "screen: open ground is not close terrain, decided early")
	Walls = 4

	local C = U()
	Check(Inf.Screening(C, 100, true) == true, "screen: advancing in close terrain out of contact, the squad screens")
	Check(not Inf.Screening(C, 100, false), "screen: a halted vehicle keeps its squad behind")
	C.Target = { Point = Vector(2000, 0, 0) }
	Check(not Inf.Screening(C, 100, true), "screen: in contact the squad drops back behind the hull")
	C.Target, C.ThreatTime = nil, 95
	Check(not Inf.Screening(C, 100, true), "screen: hit in the last 10 s, no screening")

	C.ThreatTime = nil
	local Ahead = Inf.EscortSlots(C, 4, {}, true)
	local Behind = Inf.EscortSlots(C, 4, {}, false)
	local AllAhead, AllBehind = true, true
	for I = 1, 4 do
		if Ahead[I].x <= 150 then AllAhead = false end
		if Behind[I].x >= -150 then AllBehind = false end
	end
	Check(AllAhead and AllBehind, "screen: screening slots lead the vehicle; otherwise they trail it")

	-- Pinners: what our infantry fights is a priority for our vehicles, for 5 s; a vehicle part maps to its unit.
	local Base, Other = {}, {}
	local Unit = { Alive = true }
	local Part = { Valid = true, PB_Unit = Unit }
	local Npc = { Valid = true }
	Inf.MarkPinner(Base, Part, 200)
	Check(Inf.Pinning(Base, Unit, 202) and not Inf.Pinning(Base, Part, 202), "pin: a vehicle part our soldiers fight marks its unit")
	Check(not Inf.Pinning(Other, Unit, 202), "pin: only our own side's infantry counts")
	Check(not Inf.Pinning(Base, Unit, 206), "pin: stale after 5 s")
	Inf.MarkPinner(Base, Npc, 210)
	local N = 0 for _ in pairs(Inf.Pinners[Base]) do N = N + 1 end
	Check(N == 1 and Inf.Pinning(Base, Npc, 211), "pin: marking again drops stale entries (bounded table)")
	Inf.MarkPinner(Base, nil, 212)
	Check(not Inf.Pinning(Base, nil, 212), "pin: nothing engaged, nothing marked")
	util.TraceLine, Inf.SlotSpacing = SavedTL, SavedSpacing
end
