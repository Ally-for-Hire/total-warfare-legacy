-- Guerrilla orders (sv_sectors.lua frontier, sv_infantry.lua Inf.Guerrilla): spare rifle squads raid the best weakly
-- held cell along the frontier, one cell each, never a strong point; anti-tank squads wait in our frontier cells where
-- enemy ground touches ours; every third rifle squad stays with the general's push. Orders hold until their cell changes.
return function(check, root)
	local sectors, inf = TW.Sectors, TW.Infantry
	check(sectors and sectors.PickRaid and inf and inf.Guerrilla, "guerrilla: the frontier pickers and Inf.Guerrilla exist")
	if not (sectors and sectors.PickRaid and inf and inf.Guerrilla) then return end
	-- A 5 x 5 block of 1500 u cells: A holds column 0, B column 4.
	local block = {}
	for gx = 0, 4 do
		for gy = 0, 4 do
			block[#block + 1] = Vector(gx * 1500 + 700, gy * 1500 + 700, 0)
			block[#block + 1] = Vector(gx * 1500 + 800, gy * 1500 + 800, 0)
		end
	end
	sectors.Build(block)
	local a, b = { TWState = {} }, { TWState = {} }
	local realHostile = TW.BasesHostile
	TW.BasesHostile = function(x, y) return x ~= y end
	local function Cell(gx, gy) return sectors.At(gx * 1500 + 750, gy * 1500 + 750) end
	for gy = 0, 4 do sectors.Owner[Cell(0, gy)], sectors.Owner[Cell(4, gy)] = a, b end
	check(sectors.Frontier(Cell(0, 2), a) and not sectors.Frontier(Cell(2, 2), a), "guerrilla: our cells next to other ground are the frontier")
	local from = Vector(750, 750, 0)
	check(sectors.PickRaid(a, from, {}) == Cell(1, 0), "guerrilla: a raid takes the nearest cell along our ground")
	check(sectors.PickRaid(a, from, { [Cell(1, 0)] = true }) == Cell(1, 1), "guerrilla: a cell another squad raids is left to it")
	TW.Fort = TW.Fort or {}
	local oldGuarded = TW.Fort.Guarded
	TW.Fort.Guarded = function(i, side) return (i == Cell(1, 0) and side == a) and 1 or 0 end -- a finished enemy fort stands there
	check(sectors.PickRaid(a, from, {}) == Cell(1, 1), "guerrilla: raiders go round a cell an enemy fort holds")
	TW.Fort.Guarded = oldGuarded
	sectors.SeenSide[Cell(1, 1)], sectors.SeenW[Cell(1, 1)], sectors.SeenMixed[Cell(1, 1)] = b, 6, false
	local pick = sectors.PickRaid(a, from, {})
	check(pick ~= Cell(1, 0) and pick ~= Cell(1, 1) and pick ~= Cell(1, 2), "guerrilla: raiders leave a strong point and the cells around it alone")
	sectors.SeenSide[Cell(1, 1)], sectors.SeenW[Cell(1, 1)] = nil, nil
	sectors.Owner[Cell(1, 4)] = b
	local patrol = sectors.PickPatrol(a, from, {})
	check(patrol == Cell(0, 3) or patrol == Cell(0, 4), "guerrilla: a patrol waits where enemy ground touches ours")
	-- what the ground tells (sv_senses.lua): gunfire at a quiet end of the frontier brings the patrol there instead
	local realSignal, noisy = TW.Signal, Cell(0, 0)
	TW.Signal = { Value = function(term, pos) return term == "Call" and sectors.At(pos.x, pos.y) == noisy and 4 or 0 end }
	check(sectors.PickPatrol(a, from, {}) == noisy, "guerrilla: a patrol marches to the sound of guns")
	TW.Signal = { Value = function() return 0 end }
	check(sectors.PickPatrol(a, from, {}) == patrol, "guerrilla: on quiet ground it waits where it did")
	TW.Signal = realSignal
	local spots = sectors.FrontierSpots(a)
	check(spots and #spots == 5, "guerrilla: the general sees each of our frontier cells' ground")
	-- Fortifying (sv_fort.lua): our frontier cells with no enemy in them, the most exposed first; cover faces out.
	local fort = sectors.FortCells(a, 2)
	check(#fort == 2 and (fort[1] == Cell(0, 3) or fort[1] == Cell(0, 4)), "fort cells: the frontier cell touching enemy ground first")
	check(math.abs(sectors.OutwardYaw(Cell(0, 2), a)) < 1e-6, "fort cells: cover faces the ground we do not hold")
	sectors.SeenSide[Cell(0, 3)], sectors.SeenW[Cell(0, 3)], sectors.SeenMixed[Cell(0, 3)] = b, 1, false
	local under = false
	for _, i in ipairs(sectors.FortCells(a, 5)) do if i == Cell(0, 3) then under = true end end
	check(not under, "fort cells: nobody digs in where the enemy stands")
	sectors.SeenSide[Cell(0, 3)], sectors.SeenW[Cell(0, 3)] = nil, nil

	-- Squads: the first and second rifle squads raid, the third joins the push; an anti-tank squad patrols.
	local function Squad(role) return { Base = a, Pos = Vector(750, 750, 0), Role = role, Members = {} } end
	local s1, s2, s3, at = Squad(), Squad(), Squad(), Squad("at")
	local claimed = {}
	check(inf.Guerrilla(s1, claimed) and s1.Order.Type == "raid" and s1.Order.Sector == Cell(1, 0), "guerrilla: a rifle squad raids")
	check(inf.Guerrilla(s2, claimed) and s2.Order.Sector ~= s1.Order.Sector, "guerrilla: the next raids another cell")
	check(inf.Guerrilla(s3, claimed) == false and s3.Order == nil, "guerrilla: every third rifle squad stays with the general's push")
	check(inf.Guerrilla(at, claimed) and at.Order.Type == "patrol", "guerrilla: an anti-tank squad lies in wait on the frontier")
	local order = s1.Order
	check(inf.Guerrilla(s1, {}) and s1.Order == order, "guerrilla: an order holds while its cell is unchanged")
	sectors.Owner[Cell(1, 0)] = a
	check(inf.Guerrilla(s1, {}) and s1.Order ~= order and s1.Order.Sector ~= Cell(1, 0), "guerrilla: a taken cell sends the raiders on")
	sectors.Build(block)
	check(inf.Guerrilla(at, {}) == false, "guerrilla: no frontier (all of it nobody's after a rebuild): no patrol")

	-- Rounds: a squad with nothing pressing goes where its side has not looked for longest, and on once it has been seen.
	local now = CurTime() -- the squads read the suite's own clock: time passes here by making a look older
	local oldWalk, walkable = inf.Walkable, true -- the graph other tests left is of another ground
	inf.Walkable = function() return walkable end
	for i = 1, sectors.N do sectors.Look(i, a, now - 10) end
	sectors.Looked[a][Cell(4, 4)] = now - 500
	local walker = Squad()
	check(inf.Round(walker, {}) and walker.Order.Sector == Cell(4, 4), "rounds: the ground unseen for longest comes first, however far")
	local round = walker.Order
	check(inf.Round(walker, {}) and walker.Order == round, "rounds: he keeps to it on the way")
	sectors.Look(Cell(3, 3), a, now)
	check(inf.Round(walker, {}) and walker.Order ~= round and walker.Order.Sector ~= Cell(4, 4), "rounds: seen from the next cell, he goes on to another")
	round = walker.Order
	round.Round = now - inf.ROUND_S - 1
	sectors.Looked[a][round.Sector] = round.Round - 1
	local before = round.Sector
	check(inf.Round(walker, {}) and walker.Order ~= round and walker.Order.Sector ~= before, "rounds: ground he cannot reach is given up")
	check(sectors.LookedAt(Cell(4, 4), b) == -math.huge, "rounds: what one side has seen the other has not")
	sectors.SeenSide[walker.Order.Sector], sectors.SeenW[walker.Order.Sector] = b, 6
	before = walker.Order.Sector
	check(inf.Round(walker, {}) and walker.Order.Sector ~= before, "rounds: a strong point is left alone")
	sectors.SeenSide[before], sectors.SeenW[before] = nil, nil
	local oldHostile = TW.BasesHostile
	TW.BasesHostile = function() return false end
	sectors.SeenSide[Cell(1, 2)], sectors.SeenW[Cell(1, 2)] = b, 6
	check(sectors.EnemyAround(Cell(1, 2), a) == 0, "guerrilla: an ally standing there is no enemy presence")
	TW.BasesHostile = oldHostile
	sectors.SeenSide[Cell(1, 2)], sectors.SeenW[Cell(1, 2)] = nil, nil
	local oldExpand, oldGarrison = TW.Expand, TW.Garrison
	TW.Garrison = nil
	TW.Expand = { GarrisonFor = function() return { Cell = Cell(0, 2), Pos = Vector(750, 3750, 0) } end }
	local guard, horde = Squad(), Squad()
	horde.Swarm = true
	inf.AssignSpare(guard, nil, nil, {})
	inf.AssignSpare(horde, nil, nil, {})
	check(guard.Order.Type == "garrison", "rounds: men have work at their post and hold it")
	check(horde.Order.Round ~= nil, "rounds: creatures hold theirs by roaming")
	TW.Expand, TW.Garrison = oldExpand, oldGarrison
	-- allies share what they have seen and draw apart
	local oldKey, oldSquads = TW.SideKey, inf.Squads
	TW.SideKey = function(side) return side.Pact end
	local function Ally() return { Pact = "a1", GetAlliance = function() return 1 end, TWState = {} } end
	local north, south = Ally(), Ally()
	sectors.Look(Cell(2, 2), north, now - 1)
	check(sectors.LookedAt(Cell(2, 2), south) == now - 1, "rounds: allies share what they have seen")
	sectors.Looked = {}
	local one, two = Squad(), Squad()
	one.Base, two.Base = north, south
	inf.Squads = { one, two }
	check(inf.Round(one, {}) and inf.Round(two, {}), "rounds: two allied squads set out")
	local apart = one.Order.Pos:Distance(two.Order.Pos)
	check(apart > 3000, "rounds: and not to the same ground (" .. math.floor(apart) .. " u apart)")
	inf.Squads, TW.SideKey = oldSquads, oldKey
	walkable = false
	check(not inf.Round(Squad(), {}), "rounds: ground no path joins is not set out for")
	-- a horde attacks with every other squad and keeps the rest roaming, unless it has to defend
	local oldEvents = TW.Events
	walkable = true
	local first, second, third, man = Squad(), Squad(), Squad(), Squad()
	first.Swarm, second.Swarm, third.Swarm = true, true, true
	first.Base, second.Base, third.Base, man.Base = a, a, a, a
	inf.Squads = { first, man, second, third }
	TW.Events = { Live = { [a] = { Kind = "offensive" } }, Directive = function() return Vector(4000, 4000, 0), "offensive" end }
	check(not inf.Roams(first) and inf.Roams(second) and not inf.Roams(third), "roams: every second creature squad stays out of the attack")
	check(not inf.Roams(man), "roams: soldiers all follow it")
	inf.AssignSpare(first, nil, nil, {})
	inf.AssignSpare(second, nil, nil, {})
	check(first.Order.Type == "offensive" and second.Order.Round ~= nil, "roams: one attacks, the other walks its rounds")
	TW.Events.Live[a] = nil
	check(inf.Roams(first) and inf.Roams(second) and not inf.Roams(man), "roams: with no attack under way every creature squad roams")
	TW.Events.Live[a] = { Kind = "last_stand" }
	check(not inf.Roams(second), "roams: all of them defend")
	TW.Events, inf.Squads = oldEvents, oldSquads
	-- a walker cut off from most of the ground says nothing about it to its side, and goes where it can
	sectors.Looked = {}
	local shut, open = Squad(), nil
	inf.Walkable = function(_, spot) return spot == sectors.Spot[Cell(2, 2)] end
	for _ = 1, 10 do open = inf.Round(shut, {}) if open then break end end
	check(open and shut.Order.Sector == Cell(2, 2), "rounds: a walker tries on until it finds ground it can walk to")
	local told = 0
	for i = 1, sectors.N do if sectors.LookedAt(i, shut.Base) > -math.huge then told = told + 1 end end
	check(told == 0, "rounds: ground it cannot walk to is still unseen to its side (" .. told .. " cells marked)")
	check(shut.TW_Shut.Till[Cell(2, 2)] == nil and next(shut.TW_Shut.Till) ~= nil, "rounds: it remembers its own dead ends")
	inf.Walkable = oldWalk
	local src = io.open(root .. "lua/tw/sv_general_think.lua", "rb") local text = src:read("*a") src:close()
	check(text:find("w.Frontier", 1, true) ~= nil, "guerrilla: the general's reserve waits on the frontier when there is one")
	TW.BasesHostile = realHostile
	sectors.Build({})
end
