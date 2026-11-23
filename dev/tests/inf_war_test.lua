-- Infantry war: a base that can field no vehicle on this map (every type struck or immobile, or pb_max_units 0) turns
-- each vehicle slot it cannot fill into rifle squads, and the soldier cap grows to match. A map where tanks cannot
-- drive is still a war.
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	dofile(root .. "lua/pb/sv_infantry.lua")
	local inf = PB.Infantry
	local savedCV, savedSpawn, savedArmor, savedActive, savedGov = PB.CV, inf.SpawnSquad, inf.ArmorKnown, PB.ActiveBases, PB.Gov
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	local perBase = 2
	PB.CV = setmetatable({ ATSquads = Num(0), SquadsPerBase = { GetInt = function() return perBase end }, ATSquadPrice = Num(100),
		SquadSize = Num(3), MaxNPCs = Num(12) }, { __index = savedCV })
	check(inf.RifleCap and inf.NPCCap and inf.WarSlots, "inf war: Inf.RifleCap, Inf.NPCCap and Inf.WarSlots exist")
	if not (inf.RifleCap and inf.NPCCap and inf.WarSlots) then PB.CV = savedCV return end

	local a, b = { PBState = {} }, { PBState = {} }
	check(inf.RifleCap(a) == 2, "inf war: a base that fields vehicles keeps pb_squads_per_base")
	a.PBState.FreeSlots = 2
	check(inf.RifleCap(a) == 6, "inf war: two unfillable vehicle slots are four more rifle squads")
	a.PBState.FreeSlots = 9
	check(inf.RifleCap(a) == inf.WAR_MAX_SQUADS, "inf war: never past the war squad ceiling")
	a.PBState.FreeSlots, a.PBState.EmptyCarriers = 0, 1
	check(inf.RifleCap(a) == 3, "carriers: an empty transport or IFV is one more rifle squad to ride it")
	local apc, ifv, tank = { Alive = true, Activated = true, Role = "Transport" }, { Alive = true, Activated = true, Role = "IFV", Squad = {} }, { Alive = true, Activated = true, Role = "MBT" }
	check(inf.EmptyCarriers({ apc, ifv, tank }) == 1, "carriers: counts only carriers with no squad")
	perBase = 0
	check(inf.RifleCap(a) == 0, "inf war: pb_squads_per_base 0 still means no rifle squads")
	perBase = 2
	a.PBState.EmptyCarriers = nil

	a.PBState.FreeSlots, b.PBState.FreeSlots = 2, 2
	PB.ActiveBases = function() return { a, b } end
	PB.Gov = { MaxNPCs = function() return 12 end, Scale = 1 }
	check(inf.NPCCap() == 36, "inf war: the soldier cap grows by the extra squads of every base")
	PB.Gov.Scale = 0.5
	check(inf.NPCCap() == 24, "inf war: the extra soldiers scale with the load governor")
	PB.Gov.Scale = 1

	-- Unfillable slots: the base's fair share (or its own lower cap) minus what it fields; none while it can buy one.
	check(inf.WarSlots(false, 0, 4, 2, 8) == 0, "inf war: a base with a usable roster gets no war slots")
	check(inf.WarSlots(true, 0, 4, 2, 8) == 2, "inf war: a vehicle-less base turns its whole share into squads")
	check(inf.WarSlots(true, 1, 4, 2, 8) == 1, "inf war: a vehicle it still fields keeps its slot")
	check(inf.WarSlots(true, 0, 4, 2, 1) == 1, "inf war: the base's own lower cap bounds the share")
	check(inf.WarSlots(true, 0, 0, 2, 8) == 2, "inf war: pb_max_units 0 is an infantry war on the default share")

	local points = 1000
	local base = { PBState = { FreeSlots = 1 }, GetPoints = function() return points end, SetPoints = function(_, p) points = p end }
	inf.SpawnSquad = function(_, _, role) return { Role = role } end
	inf.ArmorKnown = function() return false end
	local squads = { { Role = "rifle" }, { Role = "rifle" } }
	inf.Produce(base, squads, 10)
	check(#squads == 3, "inf war: production buys past pb_squads_per_base into the war slots")

	local cmd = io.open(root .. "lua/pb/sv_commander.lua"):read("*a")
	check(cmd:find("FreeSlots", 1, true) ~= nil, "inf war: the commander sets each base's war slots")
	PB.CV, inf.SpawnSquad, inf.ArmorKnown, PB.ActiveBases, PB.Gov = savedCV, savedSpawn, savedArmor, savedActive, savedGov
end
