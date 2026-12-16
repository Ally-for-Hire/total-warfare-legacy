-- Infantry war: a base that can field no vehicle on this map (every type struck or immobile, or tw_max_units 0) turns
-- each vehicle slot it cannot fill into rifle squads, and the soldier cap grows to match. A map where tanks cannot
-- drive is still a war.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local inf = TW.Infantry
	local savedCV, savedSpawn, savedArmor, savedActive, savedGov = TW.CV, inf.SpawnSquad, inf.ArmorKnown, TW.ActiveBases, TW.Gov
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	local perBase = 2
	TW.CV = setmetatable({ ATSquads = Num(0), SquadsPerBase = { GetInt = function() return perBase end }, ATSquadPrice = Num(100),
		SquadSize = Num(3), MaxNPCs = Num(12) }, { __index = savedCV })
	check(inf.RifleCap and inf.NPCCap and inf.WarSlots, "inf war: Inf.RifleCap, Inf.NPCCap and Inf.WarSlots exist")
	if not (inf.RifleCap and inf.NPCCap and inf.WarSlots) then TW.CV = savedCV return end

	local a, b = { TWState = {} }, { TWState = {} }
	check(inf.RifleCap(a) == 2, "inf war: a base that fields vehicles keeps tw_squads_per_base")
	a.TWState.FreeSlots = 2
	check(inf.RifleCap(a) == 6, "inf war: two unfillable vehicle slots are four more rifle squads")
	a.TWState.FreeSlots = 9
	check(inf.RifleCap(a) == inf.WAR_MAX_SQUADS, "inf war: never past the war squad ceiling")
	a.TWState.FreeSlots, a.TWState.EmptyCarriers = 0, 1
	check(inf.RifleCap(a) == 3, "carriers: an empty transport or IFV is one more rifle squad to ride it")
	local apc, ifv, tank = { Alive = true, Activated = true, Role = "Transport" }, { Alive = true, Activated = true, Role = "IFV", Squad = {} }, { Alive = true, Activated = true, Role = "MBT" }
	check(inf.EmptyCarriers({ apc, ifv, tank }) == 1, "carriers: counts only carriers with no squad")
	perBase = 0
	check(inf.RifleCap(a) == 0, "inf war: tw_squads_per_base 0 still means no rifle squads")
	perBase = 2
	a.TWState.EmptyCarriers = nil

	a.TWState.FreeSlots, b.TWState.FreeSlots = 2, 2
	TW.ActiveBases = function() return { a, b } end
	TW.Gov = { MaxNPCs = function() return 12 end, Scale = 1 }
	check(inf.NPCCap() == 12, "inf war: war squads fill the soldier cap but never pass tw_max_npcs")
	TW.Gov = { MaxNPCs = function() return 40 end, Scale = 1 }
	check(inf.NPCCap() == 40, "inf war: under a higher cap the war squads add to the body cap, up to it")

	-- Unfillable slots: the base's fair share (or its own lower cap) minus what it fields; none while it can buy one.
	check(inf.WarSlots(false, 0, 4, 2, 8) == 0, "inf war: a base with a usable roster gets no war slots")
	check(inf.WarSlots(true, 0, 4, 2, 8) == 2, "inf war: a vehicle-less base turns its whole share into squads")
	check(inf.WarSlots(true, 1, 4, 2, 8) == 1, "inf war: a vehicle it still fields keeps its slot")
	check(inf.WarSlots(true, 0, 4, 2, 1) == 1, "inf war: the base's own lower cap bounds the share")
	check(inf.WarSlots(true, 0, 0, 2, 8) == 2, "inf war: tw_max_units 0 is an infantry war on the default share")

	local points = 1000
	local base = { TWState = { FreeSlots = 1 }, GetPoints = function() return points end, SetPoints = function(_, p) points = p end }
	inf.SpawnSquad = function(_, _, role) return { Role = role } end
	inf.ArmorKnown = function() return false end
	local squads = { { Role = "rifle" }, { Role = "rifle" } }
	inf.Produce(base, squads, 10)
	check(#squads == 3, "inf war: production buys past tw_squads_per_base into the war slots")

	-- Saving for the first vehicle never leaves a side with nobody on the field (seen as no soldiers for 80 to
	-- 140 s of a war, the first shot at 200 s).
	local savedQuota = TW.Quota
	TW.Quota = { Held = function() return 90 end }
	local poor, field = { TWState = { VehicleReserve = 90 }, GetPoints = function() return 60 end, SetPoints = function() end }, {}
	inf.Produce(poor, field, 10)
	check(#field == 1, "inf war: the first squad is bought while the first vehicle is saved for")
	poor.TWState.NextSquad = nil
	inf.Produce(poor, field, 30)
	check(#field == 1, "inf war: further squads wait for the first vehicle")
	TW.Quota = savedQuota

	-- The opening army: a side that has never stood up its standing army deploys it without paying, unless a player
	-- would see it arrive; once it has had it, every squad is bought.
	local humans, watched, purse = player, TW.SoldierWatched, 0
	player = { GetHumans = function() return { {} } end }
	TW.SoldierWatched = function() return false end
	local newBase = { TWState = {}, GetPoints = function() return purse end, SetPoints = function(_, p) purse = p end,
		GetPos = function() return Vector(0, 0, 0) end, GetForward = function() return Vector(1, 0, 0) end }
	local marched = {}
	inf.Produce(newBase, marched, 10)
	inf.Produce(newBase, marched, 10 + inf.DEPLOY_S)
	check(#marched == 2 and purse == 0, "opening: the standing army deploys with an empty purse (" .. #marched .. ")")
	inf.Produce(newBase, marched, 100)
	check(#marched == 2, "opening: past the standing army a squad costs points")
	table.remove(marched)
	inf.Produce(newBase, marched, 200)
	check(#marched == 1, "opening: a squad lost afterwards is bought, not given")
	local seenBase = { TWState = {}, GetPoints = newBase.GetPoints, SetPoints = newBase.SetPoints, GetPos = newBase.GetPos, GetForward = newBase.GetForward }
	TW.SoldierWatched = function() return true end
	local unseen = {}
	inf.Produce(seenBase, unseen, 10)
	check(#unseen == 0, "opening: nothing arrives for free where a player can see it")
	player, TW.SoldierWatched = humans, watched

	local cmd = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(cmd:find("FreeSlots", 1, true) ~= nil, "inf war: the commander sets each base's war slots")
	TW.CV, inf.SpawnSquad, inf.ArmorKnown, TW.ActiveBases, TW.Gov = savedCV, savedSpawn, savedArmor, savedActive, savedGov
end
