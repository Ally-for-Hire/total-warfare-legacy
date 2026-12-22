-- The seed colony's roads (lua/tw/sv_colony.lua, dev/docs/COLONY.md section 4): a road runs from a point just outside a
-- building's door to the nearest road point (the first building's door front for the first road), around every
-- footprint, thinned and capped; a request with no answer by its deadline is asked again, then counted unconnected.
return function(check, root)
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	ents = ents or { FindByClass = function() return {} end }
	game = game or { GetMap = function() return "test" end }
	dofile(root .. "lua/tw/sv_ways.lua")
	dofile(root .. "lua/tw/sv_ways_block.lua")
	dofile(root .. "lua/tw/sv_ways_far.lua")
	dofile(root .. "lua/tw/sv_ways_path.lua")
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_kits.lua")
	dofile(root .. "lua/tw/sv_colony.lua")
	dofile(root .. "lua/tw/sv_colony_site.lua")
	dofile(root .. "lua/tw/sv_colony_road.lua")
	local w, c, structure, k = TW.Ways, TW.Colony, TW.Structure, TW.Kits
	local spacing = 48

	local world = {}
	function world.Ground(x, y, top, bottom)
		if x >= -1500 and x < 1500 and y >= -1500 and y < 1500 and top >= 0 and bottom <= 0 then return Vector(x, y, 0) end
	end
	function world.Stand() return true end
	function world.Walk() return true end
	function world.Clear() return true end
	function world.Ladder() return false end
	w.Adopt(w.Flood(world, { Vector(0, 0, 0) }, spacing), "test")

	local side = { GetPoints = function() return 0 end, SetPoints = function() end }
	local s = c.New(side, 0, 0, 0)
	local blocks = {}
	-- Sets Kind down at (X, Y) turned Yaw with its foundation standing, blocked in Ways as the entity blocks it.
	local function Build(kind, x, y, yaw)
		local st = structure.New(k.Def(kind, x, y, 0, yaw, side))
		structure.Work(st, st.Cost / 4)
		local cx, cy, hx, hy, sy, z0, z1 = structure.Footprint(st)
		local b = { X = cx, Y = cy, HX = hx + structure.ROUTE_MARGIN, HY = hy + structure.ROUTE_MARGIN, Yaw = sy, Z0 = z0, Z1 = z1 }
		w.Block(st, b)
		blocks[#blocks + 1] = b
		s.Works[#s.Works + 1] = st
		return st
	end
	local function InBlock(p)
		for _, b in ipairs(blocks) do
			local a = math.rad(b.Yaw)
			local u = (p.x - b.X) * math.cos(a) + (p.y - b.Y) * math.sin(a)
			local v = -(p.x - b.X) * math.sin(a) + (p.y - b.Y) * math.cos(a)
			if math.abs(u) < b.HX and math.abs(v) < b.HY then return true end
		end
		return false
	end
	local hq = Build("hq", 0, 0, 0)
	local fx, fy = c.DoorFront(hq, spacing)
	check(fx == 256 + structure.ROUTE_MARGIN + spacing and fy == 0 and not InBlock({ x = fx, y = fy }), "colony road: the door front is outside the building's own block (" .. fx .. ")")
	local house = Build("house", -768, 0, 0)
	local depot = Build("depot", 0, -896, 90)

	-- The first building is the road's root: connected at once, its door front the first road point.
	local asks = c.RoadAsks(s, 0, spacing)
	check(#s.Roads == 1 and s.Roads[1].x == fx and s.Links[hq].Done and #asks == 2, "colony road: the first building connects at once; the others ask (" .. #asks .. ")")
	local routes, bad, thin = 0, 0, true
	for _, ask in ipairs(asks) do
		local steps = w.Find(w.Nearest(Vector(ask.From.x, ask.From.y, 0)), w.Nearest(Vector(ask.Goal.x, ask.Goal.y, 0)))
		if steps then routes = routes + 1 for _, p in ipairs(steps) do if InBlock(p) then bad = bad + 1 end end end
		local first = #s.Roads + 1
		c.RoadAnswer(s, ask.St, ask.Token, steps, 0)
		if steps and #s.Roads - first + 1 >= #steps then thin = false end
		if not s.Roads[first].Break then thin = false end
	end
	check(routes == 2 and bad == 0, "colony road: every route exists and no step lies inside a block (" .. routes .. " routes, " .. bad .. " inside)")
	check(thin and s.Links[house].Done and s.Links[depot].Done and c.Unconnected(s) == 0, "colony road: points are thinned, each road starts with a Break, all connected")
	local goalX, goalY = c.RoadGoal(s, 0, -2000)
	local nearest = math.huge
	for _, r in ipairs(s.Roads) do nearest = math.min(nearest, (r.x) ^ 2 + (r.y + 2000) ^ 2) end
	check((goalX) ^ 2 + (goalY + 2000) ^ 2 == nearest, "colony road: the goal is the nearest road point")

	-- The deadline: no answer by ROAD_WAIT asks again; ROAD_TRIES asks without an answer leave it unconnected.
	local shop = Build("workshop", 768, 768, 180)
	local first = c.RoadAsks(s, 100, spacing)
	check(#first == 1 and first[1].St == shop and #c.RoadAsks(s, 100 + c.ROAD_WAIT - 1, spacing) == 0, "colony road: a request waits for its deadline")
	local again = c.RoadAsks(s, 100 + c.ROAD_WAIT, spacing)
	check(#again == 1 and again[1].Token ~= first[1].Token and c.Unconnected(s) == 1, "colony road: past the deadline it counts unconnected and is asked again")
	c.RoadAnswer(s, shop, first[1].Token, { Vector(0, 0, 0) }, 100 + c.ROAD_WAIT)
	check(not s.Links[shop].Done, "colony road: a stale answer is ignored")
	c.RoadAnswer(s, shop, again[1].Token, nil, 100 + c.ROAD_WAIT)
	check(#c.RoadAsks(s, 100 + c.ROAD_WAIT, spacing) == 0 and c.Unconnected(s) == 1, "colony road: a nil answer waits before asking again (Ways may be busy)")
	local third = c.RoadAsks(s, 100 + 2 * c.ROAD_WAIT, spacing)
	check(#third == 1, "colony road: a nil answer is asked again after the wait")
	check(#c.RoadAsks(s, 1e6, spacing) == 0 and c.Unconnected(s) == 1 and s.Links[shop].Tries == c.ROAD_TRIES, "colony road: after ROAD_TRIES it stays unconnected")

	c.RoadReset(s)
	check(#c.RoadAsks(s, 1e6, spacing) == 1 and s.Links[shop].Tries == 1, "colony road: a new Ways graph gives every waiting building its tries back")

	-- The stored road (thinned chords, not only the raw route) stays clear of every block, and a later building laid
	-- across it is refused by the placer.
	dofile(root .. "lua/tw/sv_placer.lua")
	local flat = function() return 0, false, false end
	local cut = 0
	for _, st in ipairs({ hq, house, depot }) do
		local sc, why = TW.Placer.Score(st, st.X, st.Y, st.Yaw, { Probe = flat, Roads = s.Roads, Want = { Lane = 0 } })
		if sc == 0 and why == "road" then cut = cut + 1 end
	end
	check(cut == 0, "colony road: no stored road chord cuts a building (" .. cut .. ")")
	local a, b = s.Roads[2], s.Roads[3]
	local across = TW.Placer.Score(structure.New(k.Def("house", 0, 0, 0, 0)), (a.x + b.x) / 2, (a.y + b.y) / 2, 0, { Probe = flat, Roads = s.Roads })
	check(not b.Break and across == 0, "colony road: a building laid across a stored road is refused")
	-- A site with something solid in its box (a tree, a map prop, a fortification) is refused; the box asked spans the
	-- building's whole footprint and height above its ground.
	local asked
	local blocked = function(x0, y0, z0, x1, y1, z1) asked = { x0, y0, z0, x1, y1, z1 } return false end
	local inTree, whyTree = TW.Placer.Score(structure.New(k.Def("house", 0, 0, 0, 0)), 5000, 5000, 0, { Probe = flat, Clear = blocked })
	check(inTree == 0 and whyTree == "blocked", "placer: a site with something solid in it is refused (" .. tostring(whyTree) .. ")")
	check(asked and asked[1] < 5000 - 100 and asked[4] > 5000 + 100 and asked[3] > 0 and asked[6] - asked[3] > 100,
		"placer: the clear box spans the footprint and the height")
	local open = TW.Placer.Score(structure.New(k.Def("house", 0, 0, 0, 0)), 5000, 5000, 0, { Probe = flat, Clear = function() return true end })
	check(open > 0, "placer: a clear site still scores")

	-- Only the first building is the root: one being built counts; a later door near a road point still asks a route.
	local young = c.New(side, 0, 0, 0)
	young.Build = structure.New(k.Def("hq", 0, 0, 0, 0, side))
	structure.Work(young.Build, young.Build.Cost / 4)
	check(#c.RoadAsks(young, 0, spacing) == 0 and #young.Roads == 1 and young.Links[young.Build].Done, "colony road: an HQ still being built is the root")
	local later = structure.New(k.Def("house", -192 - spacing - structure.ROUTE_MARGIN + 64, 0, 0, 0, side))
	young.Works[1] = later
	young.Roads = { { x = 0, y = 0, z = 0 } }
	check(#c.RoadAsks(young, 0, spacing) == 1, "colony road: a later building beside a road point still asks for a route")
	c.Remove(young)

	-- A road that cannot be stored (all MAX_ROADS points used) leaves the building unconnected, not falsely done.
	local full = c.New(side, 0, 0, 0)
	for i = 1, c.MAX_ROADS do full.Roads[i] = { x = 5000 + i, y = 5000, z = 0 } end
	local fst = structure.New(k.Def("house", 0, 0, 0, 0, side))
	full.Works[1] = fst
	local fa = c.RoadAsks(full, 0, spacing)
	c.RoadAnswer(full, fst, fa[1].Token, { Vector(0, 0, 0), Vector(500, 0, 0) }, 0)
	check(not full.Links[fst].Done and c.Unconnected(full) == 1 and #c.RoadAsks(full, 1e6, spacing) == 0, "colony road: a road dropped at the cap counts unconnected")
	c.Remove(full)
	check(full.Links[fst].Why == "roads full", "colony road: a road dropped at the cap says roads full")
	-- A route with no usable step is no road, and not "roads full" (2n review).
	local bare = c.New(side, 0, 0, 0)
	local bst = structure.New(k.Def("house", 0, 0, 0, 0, side))
	bare.Works[1], bare.Roads = bst, { { x = 5000, y = 5000, z = 0, Break = true } } -- not the root: it asks
	local ba = c.RoadAsks(bare, 0, spacing)
	c.RoadAnswer(bare, bst, ba[1].Token, { { x = 0 / 0, y = 0, z = 0 }, "step" }, 0)
	check(not bare.Links[bst].Done and bare.Links[bst].Why == "no road points", "colony road: a route with no usable step says so (" .. tostring(bare.Links[bst].Why) .. ")")
	c.Remove(bare)

	local many = {}
	for i = 1, 2000 do many[i] = Vector(i * 200, (i % 2) * 200, 0) end -- a zig-zag: nothing thins
	c.AddRoad(s, many)
	check(#s.Roads == c.MAX_ROADS, "colony road: roads stop at MAX_ROADS points (" .. #s.Roads .. ")")
	c.Remove(s)
	for _, st in ipairs(s.Works) do w.Unblock(st) end
end
