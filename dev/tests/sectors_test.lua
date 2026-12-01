-- Territory (sv_sectors.lua): cells over the nav graph, taken by presence with no enemy there, held while nobody
-- contests them.
return function(check, root)
	local saved = { AB = PB.ActiveBases, Inf = PB.Infantry, All = PB.Units.All, PlayerBase = PB.PlayerBase, Net = net }
	net = nil
	dofile(root .. "lua/pb/sv_sectors.lua")
	local sectors = PB.Sectors
	local positions = {}
	for x = -15000, 15000, 500 do for y = -15000, 15000, 500 do positions[#positions + 1] = Vector(x, y, 0) end end
	sectors.Build(positions)
	-- 13 x 13 cells; the far corner one holds a single node, under MIN_NODES.
	check(sectors.Size == 2500 and sectors.N == 13 * 13 - 1, "sectors: a 30k u map gets 2500 u cells, about 12 across (" .. sectors.Size .. " u, " .. sectors.N .. " cells)")
	check(sectors.At(-15000, -15000) == 1 and sectors.At(-20000, 0) == nil, "sectors: a point finds its cell; off the map, none")

	local function MkBase(idx, pos)
		return { Valid = true, GetBaseActive = function(b) return b.Valid end, GetPos = function() return pos end,
			SetNW2Int = function() end, EntIndex = function() return idx end }
	end
	local a, b = MkBase(1, Vector(-12500, -12500, 0)), MkBase(2, Vector(12500, 12500, 0))
	PB.ActiveBases = function() return { a, b } end
	local squads, units = {}, {}
	PB.Infantry = { Squads = squads }
	PB.Units.All = function() return units end
	PB.PlayerBase = nil
	local function Squad(side, x, y)
		local members = {}
		for k = 1, 4 do members[k] = { GetPos = function() return Vector(x, y, 0) end } end
		return { Base = side, Members = members }
	end
	local function Until(cell, owner, steps)
		for k = 1, steps do
			sectors.Step(2)
			if sectors.Owner[cell] == owner then return k end
		end
	end

	sectors.Step(2)
	check(sectors.Held(a) == 4 and sectors.Held(b) == 4, "sectors: each base starts with the cells around it (home ground)")
	local mid = sectors.At(0, 0)
	check(sectors.Owner[mid] == false, "sectors: the rest of the map is nobody's")
	squads[1] = Squad(b, 0, 0)
	local took = Until(mid, b, 30)
	check(took and took >= 9 and took <= 11, "sectors: a squad alone takes an empty cell in about 20 s (" .. tostring(took) .. " steps)")
	squads[1] = nil
	for _ = 1, 10 do sectors.Step(2) end
	check(sectors.Owner[mid] == b, "sectors: a cell nobody stands in keeps its holder")
	squads[1] = Squad(a, 0, 0)
	units[1] = { Alive = true, Pos = Vector(100, 100, 0), Base = b }
	for _ = 1, 30 do sectors.Step(2) end
	check(sectors.Owner[mid] == b, "sectors: a contested cell changes nobody's hands")
	units[1] = nil
	local neutral = Until(mid, false, 30)
	local mine = neutral and Until(mid, a, 30)
	check(neutral and mine, "sectors: an enemy's cell goes neutral first, then to the side standing in it")
	squads[1] = Squad(b, 0, 0)
	for _ = 1, 5 do sectors.Step(2) end
	local half = sectors.Prog[mid]
	squads[1] = Squad(a, 0, 0)
	sectors.Step(2)
	check(half > 0 and sectors.Prog[mid] < half and sectors.Owner[mid] == a, "sectors: the holder standing in its cell wears the attacker's progress down")
	squads[1] = nil
	check(sectors.HeldAll() == sectors.Held(a) + sectors.Held(b), "sectors: HeldAll sums every side's cells")
	a.Valid = false
	sectors.Step(2)
	check(sectors.Held(a) == 0, "sectors: a base that is gone holds nothing")

	PB.ActiveBases, PB.Infantry, PB.Units.All, PB.PlayerBase, net = saved.AB, saved.Inf, saved.All, saved.PlayerBase, saved.Net
end
