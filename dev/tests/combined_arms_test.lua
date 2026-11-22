-- One force economy: soldiers are priced (squad price / size) and their deaths and kills feed the general's counter
-- table and cost exchange like vehicles do, so "infantry" competes with the vehicle roles on learned cost-efficiency.
-- A general that wants infantry fills its empty vehicle slots with squads (anti-tank teams against armour).
return function(check, root)
	local gen, intel, inf = PB.General, PB.Intel, PB.Infantry
	check(intel.SoldierDied and intel.UnitDied and inf.SquadOf and inf.SoldierCost, "combined arms: the soldier books exist")
	if not (intel.SoldierDied and intel.UnitDied and inf.SquadOf and inf.SoldierCost) then return end
	local learned, savedLearn = {}, gen.Learn
	gen.Learn = function(kr, kc, kcls, vr, vc, vcls) learned[#learned + 1] = { kr, kc, kcls, vr, vc, vcls } end
	local function Base() return { PBState = { General = { Stats = { LostCost = 0, KilledCost = 0 } } }, EntIndex = function() return 1 end } end
	local red, blue = Base(), Base()
	local rs, bs = red.PBState.General.Stats, blue.PBState.General.Stats
	local sq = { Base = red, Price = 45, Size = 3, Role = "rifle", Id = 1 }
	local function Soldier() return { PB_Squad = sq, GetPos = function() return Vector(0, 0, 0) end } end
	check(inf.SoldierCost(sq) == 15, "combined arms: a soldier costs its squad's price over its size")
	check(inf.SquadOf({ PB_Squad = sq }) == sq, "combined arms: a soldier is its squad's")
	check(inf.SquadOf({ GetOwner = function() return { PB_Squad = sq } end }) == sq, "combined arms: a soldier's rocket is its squad's")
	check(inf.SquadOf({}) == nil, "combined arms: anything else belongs to no squad")

	local tank = { Role = "MBT", Price = 300, Base = blue, Id = 7 }
	intel.SoldierDied(Soldier(), { PB_Unit = tank }, nil)
	local l = learned[#learned]
	check(rs.LostCost == 15 and bs.KilledCost == 15, "combined arms: a soldier killed by a tank books 15 lost / killed")
	check(l and l[1] == "MBT" and l[4] == "INF" and l[5] == 15 and l[6] == "inf", "combined arms: the tank learns it beats infantry")
	local foe = { Base = blue, Price = 45, Size = 3, Role = "rifle", Id = 2 }
	intel.SoldierDied(Soldier(), { PB_Squad = foe }, nil)
	l = learned[#learned]
	check(bs.KilledCost == 30 and l[1] == "INF" and l[4] == "INF", "combined arms: soldier against soldier is infantry against infantry")

	local before = rs.KilledCost
	intel.SoldierDied(Soldier(), { PB_Unit = { Role = "IFV", Price = 200, Base = red, Id = 3 } }, nil)
	check(rs.KilledCost == before, "combined arms: friendly fire books no kill")
	local victim = { Role = "MBT", Price = 300, Base = blue, Id = 9, LastSquad = sq, LastSquadAt = CurTime(), LastBy = "s" .. tostring(sq.Id) }
	intel.UnitDied(victim, nil)
	l = learned[#learned]
	check(rs.KilledCost == 300 and bs.LostCost == 300, "combined arms: a tank killed by a squad books its cost to the squad's side")
	check(l and l[1] == "INF" and l[2] == 45 and l[4] == "MBT" and l[6] == "armor", "combined arms: infantry learns it beats that tank")
	gen.Learn = savedLearn

	local savedCV, savedSpawn, savedArmor = PB.CV, inf.SpawnSquad, inf.ArmorKnown
	local function Num(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	PB.CV = setmetatable({ ATSquads = Num(1), SquadsPerBase = Num(2), ATSquadPrice = Num(100), SquadSize = Num(3) }, { __index = savedCV })
	local points = 2000
	local base = { PBState = { FreeSlots = 1, WarAT = true }, GetPoints = function() return points end, SetPoints = function(_, p) points = p end }
	inf.SpawnSquad = function(_, _, role) return { Role = role } end
	inf.ArmorKnown = function() return true end
	local squads = { { Role = "rifle" }, { Role = "rifle" }, { Role = "at" } }
	inf.Produce(base, squads, 100)
	inf.Produce(base, squads, 110)
	inf.Produce(base, squads, 120)
	local at = 0
	for _, s in ipairs(squads) do if s.Role == "at" then at = at + 1 end end
	check(at == 3 and #squads == 5, "combined arms: against armour the war squads are anti-tank teams (" .. at .. " teams, " .. #squads .. " squads)")
	PB.CV, inf.SpawnSquad, inf.ArmorKnown = savedCV, savedSpawn, savedArmor

	local cmd = io.open(root .. "lua/pb/sv_commander.lua"):read("*a")
	check(cmd:find('"INF"', 1, true) ~= nil and cmd:find("WarAT", 1, true) ~= nil, "combined arms: the general may ask for infantry and the commander fills slots with it")
	-- A dug-in objective (a high enemy estimate) leans the purchase toward armour's mass and away from infantry.
	check(gen.DugInMult, "combined arms: Gen.DugInMult exists")
	if gen.DugInMult then
		check(gen.DugInMult("INF", 0) == 1 and gen.DugInMult("MBT", 0) == 1, "combined arms: an open objective changes nothing")
		check(gen.DugInMult("INF", 5000) == 0.5 and gen.DugInMult("MBT", 5000) == 1, "combined arms: a fortress halves infantry's draw, armour keeps its own")
		local half = gen.DugInMult("INF", gen.DUG_IN / 2)
		check(half > 0.5 and half < 1, "combined arms: in between, in between")
	end
	local a = PB.Adapt.New({ Name = "mult test", Rand = function() return 0.3 end, Floor = 0 })
	local pick = a:Choose("c", { { Key = "x", Prior = 0.5, Mult = 1 }, { Key = "y", Prior = 0.5, Mult = 4 } })
	check(pick == "y", "combined arms: an option's Mult weighs its draw (" .. tostring(pick) .. ")")
	local think = io.open(root .. "lua/pb/sv_general_think.lua"):read("*a")
	check(think:find("DugInMult(", 1, true) ~= nil, "combined arms: the purchase weighs the objective's defence")
	local hp = io.open(root .. "lua/pb/sv_unit_health.lua"):read("*a")
	check(hp:find("LastSquad", 1, true) ~= nil, "combined arms: a vehicle remembers the squad that hit it")
end
