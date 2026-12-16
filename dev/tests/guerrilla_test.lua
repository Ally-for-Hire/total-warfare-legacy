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
	local src = io.open(root .. "lua/tw/sv_general_think.lua", "rb") local text = src:read("*a") src:close()
	check(text:find("w.Frontier", 1, true) ~= nil, "guerrilla: the general's reserve waits on the frontier when there is one")
	sectors.Build({})
end
