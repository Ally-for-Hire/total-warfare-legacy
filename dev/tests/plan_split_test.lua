-- The infantry plan in three parts (owner STATE 155, review P1-7): Inf.Produce buys one squad (an anti-tank team first
-- while the base knows of enemy vehicles and can pay twice its price), Inf.EscortNeeds ranks the vehicles that want an
-- escort (MBTs first, then by power), and Inf.AssignSpare sends a squad with no other job to the general's focus zone (its objective, else its
-- rally zone; review P1-5: one strategy layer, the commander no longer ranks zones of its own).
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	dofile(root .. "lua/pb/sv_infantry.lua")
	local inf = PB.Infantry
	local savedCV, savedSpawn, savedArmor, savedSet = PB.CV, inf.SpawnSquad, inf.ArmorKnown, inf.SetOrder
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	PB.CV = setmetatable({ ATSquads = Num(1), SquadsPerBase = Num(2), ATSquadPrice = Num(100) }, { __index = savedCV })
	local points = 1000
	local base = { PBState = {}, GetPoints = function() return points end, SetPoints = function(_, p) points = p end }
	local spawned = {}
	inf.SpawnSquad = function(_, _, role) local s = { Role = role } spawned[#spawned + 1] = s return s end
	inf.ArmorKnown = function() return true end
	local squads = {}
	check(inf.Produce, "plan: Inf.Produce exists")
	if not inf.Produce then PB.CV, inf.SpawnSquad, inf.ArmorKnown = savedCV, savedSpawn, savedArmor return end
	inf.Produce(base, squads, 10)
	check(#squads == 1 and squads[1].Role == "at" and points == 900, "plan: an anti-tank team first while enemy vehicles are known")
	inf.Produce(base, squads, 12)
	check(#squads == 1, "plan: one squad at a time (8 s apart)")
	inf.Produce(base, squads, 19)
	check(#squads == 2 and squads[2].Role == "rifle", "plan: then rifle squads once the team cap is met")
	-- Prisoners take their captor's base (Inf.Surrender) but are no squad of it: a captured anti-tank team blocks no slot.
	local held = { { Role = "at", Captive = true }, { Role = "rifle", Captive = true }, { Role = "rifle", Captive = true } }
	local captor = { PBState = {}, GetPoints = function() return points end, SetPoints = function(_, p) points = p end }
	inf.Produce(captor, held, 30)
	check(#held == 4 and held[4].Role == "at", "plan: prisoners held by a side take none of its squad slots")

	local mbt = { Activated = true, Alive = true, Role = "MBT", Power = 1 }
	local strong = { Activated = true, Alive = true, Role = "IFV", Power = 5 }
	local weak = { Activated = true, Alive = true, Role = "IFV", Power = 2 }
	local home = { Activated = true, Alive = true, Role = "MBT", Order = { Type = "retreat" } }
	local needy = inf.EscortNeeds({ weak, home, strong, mbt })
	check(#needy == 3 and needy[1] == mbt and needy[2] == strong and needy[3] == weak, "plan: escorts go to MBTs first, then by power; a retreating vehicle wants none")

	local orders = {}
	inf.SetOrder = function(s, o) orders[#orders + 1] = o s.Order = o end
	local zone = { GetPos = function() return Vector(5, 0, 0) end }
	local s = {}
	inf.AssignSpare(s, zone)
	inf.AssignSpare(s, zone)
	check(#orders == 1 and orders[1].Zone == zone and orders[1].Type == "capture", "plan: a spare squad goes to the general's focus zone, once")
	inf.AssignSpare({}, nil)
	check(#orders == 1, "plan: no focus (the general holds), no new order")
	-- A hunt objective has a position and no zone entity (live ws69 emp_insurrection_rc4: an AT team had no order in 80
	-- of 194 samples, all while its general hunted infantry): spare squads sweep to the hunt instead of standing.
	local h = {}
	inf.AssignSpare(h, nil, { x = 100, y = 0, z = 0 })
	check(#orders == 2 and orders[2].Type == "sweep" and orders[2].Pos.x == 100, "plan: no focus zone but a hunt: a spare squad sweeps to it")
	inf.AssignSpare(h, nil, { x = 300, y = 0, z = 0 })
	check(#orders == 2, "plan: a hunt that moved a little keeps the sweep order")
	inf.AssignSpare(h, nil, { x = 1500, y = 0, z = 0 })
	check(#orders == 3 and orders[3].Pos.x == 1500, "plan: a hunt that moved far re-aims the sweep")
	local cmd0 = io.open(root .. "lua/pb/sv_commander.lua"):read("*a")
	check(cmd0:find("PB.Infantry.Plan(base, mine, focus, huntAt)", 1, true) ~= nil, "plan: the commander hands squads the hunt position")
	local cmd = io.open(root .. "lua/pb/sv_commander.lua"):read("*a")
	check(not cmd:find("function Assess", 1, true) and not cmd:find("WantedRole", 1, true) and not cmd:find("EnemyHeaviness", 1, true),
		"plan: one strategy layer: the commander keeps no zone assessment or role picker of its own")
	PB.CV, inf.SpawnSquad, inf.ArmorKnown, inf.SetOrder = savedCV, savedSpawn, savedArmor, savedSet
end
