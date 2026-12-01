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
		return { Valid = true, Alliance = 0, GetBaseActive = function(b) return b.Valid end, GetPos = function() return pos end,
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

	-- Worth: objectives, buildings and high ground. A 5 x 5 block of 1000 u cells (MIN_NODES 2 each), the middle one raised.
	local block = {}
	for gx = 0, 4 do
		for gy = 0, 4 do
			local z = (gx == 2 and gy == 2) and 400 or 0
			block[#block + 1] = Vector(gx * 1500 + 100, gy * 1500 + 100, z)
			block[#block + 1] = Vector(gx * 1500 + 200, gy * 1500 + 200, z)
		end
	end
	sectors.Build(block, {
		{ X = 200, Y = 200, Kind = "objective" }, { X = 300, Y = 300, Kind = "objective" }, { X = 400, Y = 400, Kind = "objective" },
		{ X = 1700, Y = 200, Kind = "building" }, { X = 1800, Y = 300, Kind = "building" },
	})
	local function ValueAt(x, y) return sectors.Value[sectors.At(x, y)] end
	check(ValueAt(200, 200) == 3, "sectors: each map objective adds 1, at most 2 (" .. tostring(ValueAt(200, 200)) .. ")")
	check(ValueAt(1700, 200) == 1.5, "sectors: a building (map door) adds 0.5, once")
	check(ValueAt(3100, 3100) == 1.5 and ValueAt(4600, 4600) == 1, "sectors: a cell 300 u over the cells around it is high ground (+0.5)")
	check(sectors.Total == 25 + 2 + 0.5 + 0.5, "sectors: the map's worth sums every cell's")
	check(sectors.FeatureKind("trigger_capture_area") == "objective" and sectors.FeatureKind("func_bomb_target") == "objective"
		and sectors.FeatureKind("prop_door_rotating") == "building" and sectors.FeatureKind("prop_physics") == nil,
		"sectors: objectives and doors are found by class")
	local x = MkBase(3, Vector(0, 0, 0))
	PB.ActiveBases = function() return { x } end
	sectors.Owner[sectors.At(200, 200)] = x
	sectors.Publish()
	check(math.abs(sectors.Share(x) - 3 / 28) < 1e-9, "sectors: a side's share is the worth it holds over the map's")

	-- One layer: the surface (open sky) by default, a fixed height on request, everything when there is no sky; presence
	-- counts only at a cell's own height.
	local nodes = {}
	for x = 0, 4000, 500 do for y = 0, 4000, 500 do nodes[#nodes + 1] = Vector(x, y, 0) nodes[#nodes + 1] = Vector(x, y, -1500) end end -- a tunnel under it
	local surface, rule = sectors.LayerNodes(nodes, function(p) return p.z == 0 end)
	check(rule == "surface" and #surface == #nodes / 2 and surface[1].z == 0, "layers: the surface is the nodes under open sky")
	local fixed, rule2 = sectors.LayerNodes(nodes, nil, -1500)
	check(rule2 == "fixed" and #fixed == #nodes / 2 and fixed[1].z == -1500, "layers: a fixed height keeps the ground around it")
	local all, rule3 = sectors.LayerNodes(nodes, function() return false end)
	check(rule3 == "all" and #all == #nodes, "layers: no open sky anywhere keeps every node")
	local none, rule4 = sectors.LayerNodes(nodes, nil, 9000)
	check(rule4 == "all" and #none == #nodes, "layers: a height with no ground falls back to every node")
	sectors.Build(surface)
	local cell = sectors.At(500, 500)
	local side = MkBase(5, Vector(-12500, -12500, 0))
	PB.ActiveBases = function() return { side } end
	check(cell and sectors.Spot[cell].z == 0 and sectors.ZLo[cell] == 0 and sectors.ZHi[cell] == 0, "layers: a cell's ground and spot are the layer's")
	local function SquadAt(side, x, y, z)
		local members = {}
		for k = 1, 4 do members[k] = { GetPos = function() return Vector(x, y, z) end } end
		return { Base = side, Members = members }
	end
	squads[1] = SquadAt(side, 500, 500, -1500)
	for _ = 1, 20 do sectors.Step(2) end
	check(sectors.Owner[cell] == false, "layers: a squad in the tunnel under a cell takes nothing")
	squads[1] = SquadAt(side, 500, 500, 100)
	for _ = 1, 20 do sectors.Step(2) end
	check(sectors.Owner[cell] == side, "layers: the same squad on the surface takes it")
	squads[1] = nil

	-- The piece: the one a base stands on, else the one with the most open sky, else the largest (gm_genesis: the biggest piece
	-- is under the map).
	local savedNav = PB.Nav
	local pos, comp = {}, {}
	for n = 1, 300 do pos[n], comp[n] = Vector(n * 10, 0, -15000), 1 end    -- the largest piece, under the map, no sky
	for n = 301, 340 do pos[n], comp[n] = Vector(n * 10, 0, 14000), 2 end   -- a smaller piece with open sky
	PB.Nav = { Ready = true, Count = 340, Pos = pos, Comp = comp, Outdoors = function(p) return p.z > 0 end,
		Nearest = function(p) return p.z > 0 and 320 or 10 end }
	PB.ActiveBases = function() return {} end
	local piece, why = sectors.PickPiece(PB.Nav)
	check(piece == 2 and why == "sky", "layers: with no base the piece with open sky wins over the largest (" .. tostring(why) .. ")")
	PB.Nav.Outdoors = function() return false end
	piece, why = sectors.PickPiece(PB.Nav)
	check(piece == 1 and why == "largest", "layers: an indoor map takes its largest piece")
	local standing = MkBase(7, Vector(0, 0, 14000))
	PB.ActiveBases = function() return { standing } end
	piece, why = sectors.PickPiece(PB.Nav)
	check(piece == 2 and why == "base", "layers: the piece a base stands on wins")
	local rebuilt = 0
	local laid = sectors.Rebuild
	sectors.Rebuild = function() rebuilt = rebuilt + 1 end
	sectors.Build(surface)
	sectors.Step(2)
	sectors.Step(2)
	check(rebuilt == 1, "layers: a base standing off the cells lays them again once (" .. rebuilt .. ")")
	sectors.Rebuild, PB.Nav = laid, savedNav

	PB.ActiveBases, PB.Infantry, PB.Units.All, PB.PlayerBase, net = saved.AB, saved.Inf, saved.All, saved.PlayerBase, saved.Net
end
