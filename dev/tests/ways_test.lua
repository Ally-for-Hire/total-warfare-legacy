-- Ways (lua/tw/sv_ways.lua, sv_ways_path.lua): the soldiers' own map of every floor, built from the world's geometry,
-- checked on a world made of boxes: ground, a crate to mantle, a tower reached by ladder, a roof across a gap, and a
-- house whose upper storey floats over its ground floor.
return function(check, root)
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	ents = ents or { FindByClass = function() return {} end }
	game = game or { GetMap = function() return "test" end }
	dofile(root .. "lua/tw/sv_ways.lua")
	dofile(root .. "lua/tw/sv_ways_block.lua")
	dofile(root .. "lua/tw/sv_graph.lua")
	dofile(root .. "lua/tw/sv_ways_far.lua")
	dofile(root .. "lua/tw/sv_ways_path.lua")
	local wValue = TW.Ways

	local function Box(x0, x1, z0, z1) return { x0 = x0, x1 = x1, y0 = -400, y1 = 400, z0 = z0, z1 = z1 } end
	local function World(boxes, ladder)
		local w = {}
		local function Overlaps(x0, x1, y0, y1, z0, z1)
			for _, b in ipairs(boxes) do
				if x0 < b.x1 and x1 > b.x0 and y0 < b.y1 and y1 > b.y0 and z0 < b.z1 and z1 > b.z0 then return true end
			end
			return false
		end
		local function Free(a, b)
			local d = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (b.z - a.z) ^ 2)
			for i = 0, math.max(1, math.ceil(d / 8)) do
				local t = i / math.max(1, math.ceil(d / 8))
				local x, y, z = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t
				if Overlaps(x - 12, x + 12, y - 12, y + 12, z, z + 40) then return false end
			end
			return true
		end
		function w.Ground(x, y, top, bottom)
			local best
			for _, b in ipairs(boxes) do
				local inside = top > b.z0 and top < b.z1
				if x >= b.x0 and x < b.x1 and y >= b.y0 and y < b.y1 and not inside and b.z1 <= top and b.z1 >= bottom then
					if not best or b.z1 > best then best = b.z1 end
				end
			end
			return best and Vector(x, y, best) or nil
		end
		function w.Stand(p) return not Overlaps(p.x - 13, p.x + 13, p.y - 13, p.y + 13, p.z + 2, p.z + 64) end
		function w.Walk(a, b) return Free(a + Vector(0, 0, 22), b + Vector(0, 0, 22)) and w.Ground((a.x + b.x) / 2, (a.y + b.y) / 2, math.max(a.z, b.z) + 24, math.min(a.z, b.z) - 40) ~= nil end
		function w.Clear(a, b) local top = Vector(a.x, a.y, b.z + 4) return Free(a + Vector(0, 0, 4), top) and Free(top, b + Vector(0, 0, 4)) end
		function w.Ladder(a, b) return ladder and ladder(a, b) or false end
		return w
	end
	local boxes = {
		Box(-1000, 1200, -16, 0),   -- ground
		Box(200, 320, 0, 64),       -- crate: mantled from the ground
		Box(320, 520, 0, 200),      -- tower: climbed by ladder from the crate
		Box(600, 800, 0, 200),      -- roof across an 80 u gap from the tower
		Box(-800, -500, 120, 128),  -- a house's upper floor over its ground floor
		Box(-500, -460, 0, 64),     -- a stoop beside it: up the stoop, then over onto the upper floor
	}
	local function Ladder(a, b) return a.x >= 270 and a.x < 320 and b.x >= 320 end
	local world = World(boxes, Ladder)

	local house = wValue.Floors(world, -640, 0, 1000, -100)
	check(#house == 2 and house[1].z == 128 and house[2].z == 0, "ways: a column under a floor has both storeys (" .. #house .. ")")
	local crate = wValue.Floors(world, 240, 0, 1000, -100)
	check(#crate == 1 and crate[1].z == 64, "ways: a crate's column is its top only (nobody stands inside it)")

	local m, back = wValue.Classify(world, Vector(160, 0, 0), Vector(200, 0, 64), 40)
	check(m == wValue.MANTLE and back == wValue.DROP, "ways: a chest-high crate is mantled up and dropped off")
	local l = wValue.Classify(world, Vector(280, 0, 64), Vector(320, 0, 200), 40)
	check(l == wValue.LADDER, "ways: a wall with a ladder is climbed")
	local none = wValue.Classify(World(boxes), Vector(280, 0, 64), Vector(320, 0, 200), 40)
	check(none == nil, "ways: the same wall without a ladder is not")

	local g = wValue.Flood(world, { Vector(-900, 0, 0) }, 40)
	wValue.Adopt(g, "test")
	local k = g.Kinds
	check(g.Count > 50 and k[wValue.WALK] > 0 and k[wValue.DROP] > 0 and k[wValue.MANTLE] > 0 and k[wValue.GAP] > 0 and k[wValue.LADDER] > 0,
		string.format("ways: the flood finds every move (nodes %d; walk %d drop %d mantle %d gap %d ladder %d)", g.Count, k[1], k[2], k[3], k[4], k[5]))
	local up = wValue.Find(wValue.Nearest(Vector(-900, 0, 0)), wValue.Nearest(Vector(700, 0, 200)))
	local seen = {}
	for _, s in ipairs(up or {}) do seen[s.kind] = true end
	check(up ~= nil and seen[wValue.MANTLE] and seen[wValue.LADDER] and seen[wValue.GAP] and up[#up].z == 200,
		"ways: from the street to the far roof by crate, ladder and a jump")
	local down = wValue.Find(wValue.Nearest(Vector(700, 0, 200)), wValue.Nearest(Vector(-900, 0, 0)))
	check(down ~= nil and down[#down].z == 0, "ways: and back down")
	local upstairs = wValue.Nearest(Vector(-640, 0, 128))
	check(upstairs and wValue.Pos[upstairs].z == 128, "ways: the house's upper floor is on the map")

	local flat = wValue.Flood(World(boxes), { Vector(-900, 0, 0) }, 40)
	wValue.Adopt(flat, "test")
	check(wValue.Find(wValue.Nearest(Vector(-900, 0, 0)), wValue.Nearest(Vector(700, 0, 200))) == nil, "ways: no ladder, no way onto the roofs")

	local text = wValue.Encode(g, "123")
	local back2 = wValue.Decode(text, "123")
	check(back2 and back2.Count == g.Count and back2.Kinds[wValue.GAP] == g.Kinds[wValue.GAP], "ways: the disk copy round-trips")
	check(wValue.Decode(text, "999") == nil, "ways: a changed map refuses the old copy")
	check(wValue.Decode("TWWAYS 1 123 40 1\n0 0 0", "123") == nil, "ways: a copy made before ladders were read is built again")
	check(wValue.Decode("TWWAYS " .. wValue.VERSION .. " 123 40 2\n0 0 0 9 1\n1 1 1", "123") == nil, "ways: a link to a node that is not there is refused")
	check(wValue.Decode("TWWAYS " .. wValue.VERSION .. " 123 40 1\n0 0 99999999", "123") == nil, "ways: an absurd position is refused")
	check(wValue.Decode("TWWAYS " .. wValue.VERSION .. " 123 40 999999", "123") == nil and wValue.Decode(42, "123") == nil, "ways: a bad header or a non-string is refused")
	local stats, answers = { Misses = {} }, {}
	wValue.Stats = stats
	wValue.Request(Vector(50000, 0, 0), Vector(-900, 0, 0), function(steps) answers[1] = steps == nil end)
	wValue.Request(Vector(-900, 0, 0), Vector(-900, 0, 5000), function(steps) answers[2] = steps == nil end)
	check(stats.NoFrom == 1 and stats.Misses[1].why == "NoFrom" and stats.Misses[1].from[1] == 50000,
		"ways: a request from off the map counts as NoFrom, with where it was")
	check(stats.NoTo == 1 and stats.Misses[2].to[3] == 5000, "ways: a goal far above every floor counts as NoTo")
	check(answers[1] and answers[2], "ways: a request with no route still answers nil")
	local islands = wValue.Flood(World({ Box(-400, -200, -10, 0), Box(200, 400, -10, 0) }), { Vector(-300, 0, 0), Vector(300, 0, 0) }, 40)
	wValue.Adopt(islands, "test")
	local here, there = wValue.Nearest(Vector(-300, 0, 0)), wValue.Nearest(Vector(300, 0, 0))
	check(here and there and wValue.Piece[here] ~= wValue.Piece[there], "ways: two slabs too far apart to jump are separate pieces")
	local realRunning, realQueue = TW.JobRunning, wValue.Queue
	local realReach = wValue.APART_REACH
	TW.JobRunning, wValue.Queue, wValue.APART_REACH = function() return true end, {}, 12
	wValue.Request(Vector(-300, 0, 0), Vector(220, 0, 0), function() end)
	local asked = wValue.Queue[1]
	check(stats.Nearer == 1 and asked and wValue.Piece[asked.B] == wValue.Piece[here] and wValue.Pos[asked.B].x < -150,
		"ways: a goal on the other slab becomes the nearest floor he can reach")
	wValue.APART_REACH = -1
	wValue.Request(Vector(-300, 0, 0), Vector(380, 0, 0), function(steps) answers[3] = steps == nil end)
	check(stats.Apart == 1 and answers[3] and #wValue.Queue == 1, "ways: with none of his floors near, it fails at once as Apart")
	TW.JobRunning, wValue.Queue, wValue.APART_REACH = realRunning, realQueue, realReach
	-- A gap with nothing solid across it joins the pieces (Graph.Bridges, the planners' rule); a wall in it does not.
	local traceLine, blocked = util.TraceLine, false
	util.TraceLine = function(t) t.output.Hit = blocked return t.output end
	local function Slabs(x, z) return wValue.Flood(World({ Box(-400, -200, -10, 0), Box(x, x + 200, z - 10, z) }), { Vector(-300, 0, 0), Vector(x + 100, 0, z) }, 40) end
	local function Kinds(x, z)
		local cut = Slabs(x, z)
		wValue.Bridge(cut)
		wValue.Adopt(cut, "test")
		local a, b = wValue.Nearest(Vector(-300, 0, 0)), wValue.Nearest(Vector(x + 100, 0, z))
		local there, back, out = wValue.Find(a, b), wValue.Find(b, a), {}
		for _, s in ipairs(there or {}) do out[s.kind] = true end
		for _, s in ipairs(back or {}) do out[-s.kind] = true end
		return there ~= nil and back ~= nil and wValue.Piece[a] == wValue.Piece[b], out
	end
	local joined, kinds = Kinds(50, 0)
	check(joined and not kinds[wValue.MANTLE], "ways: a level gap 250 u wide with nothing across it is walked, both ways")
	joined, kinds = Kinds(50, 50)
	check(joined and kinds[wValue.MANTLE] and kinds[-wValue.DROP], "ways: a far side higher than a step is climbed onto, and dropped from")
	check(not Kinds(300, 0), "ways: a gap wider than the rule's reach stays a gap")
	check(not Kinds(50, 90), "ways: a far side higher than the rule's reach stays apart")
	blocked = true
	check(not Kinds(50, 0), "ways: a wall across the gap keeps the pieces apart")
	util.TraceLine = traceLine
	wValue.Adopt(flat, "test")
	wValue.Stats = nil

	-- Long routes (sv_ways_far.lua): on random ground of holes, pits and one-way drops, a route is found exactly when a plain
	-- walk over the links reaches the goal, over real links only, and not much longer than the shortest.
	local function Ground(seed, side)
		local rand = seed
		local function Rand() rand = (rand * 16807) % 2147483647 return rand / 2147483647 end
		local grid, at = wValue.NewGraph(64), {}
		for x = 0, side - 1 do
			for y = 0, side - 1 do
				if Rand() > 0.3 then at[x * 1000 + y] = wValue.AddNode(grid, x, y, Vector(x * 64, y * 64, Rand() < 0.12 and -150 or 0)) end
			end
		end
		for x = 0, side - 1 do
			for y = 0, side - 1 do
				local n = at[x * 1000 + y]
				for _, m in pairs({ at[(x + 1) * 1000 + y], at[(x - 1) * 1000 + y], at[x * 1000 + y + 1], at[x * 1000 + y - 1] }) do
					if n then
						local dz = grid.Pos[m].z - grid.Pos[n].z
						if dz <= 0 then wValue.Link(grid, n, m, dz < 0 and wValue.DROP or wValue.WALK) end
					end
				end
			end
		end
		return grid
	end
	local function Shortest(grid, a) -- the cost to every floor from A, by relaxing until nothing improves
		local cost, queue, head = { [a] = 0 }, { a }, 1
		while queue[head] do
			local n = queue[head]
			head = head + 1
			for i = 1, #grid.Adj[n], 2 do
				local m, kind = grid.Adj[n][i], grid.Adj[n][i + 1]
				local dz = math.abs(grid.Pos[m].z - grid.Pos[n].z)
				local c = cost[n] + grid.Pos[n]:Distance(grid.Pos[m]) + wValue.COST[kind] + dz * wValue.RISE_COST[kind]
				if c < (cost[m] or math.huge) - 1e-6 then cost[m], queue[#queue + 1] = c, m end
			end
		end
		return cost
	end
	local agree, linked, refused, sum, best = true, true, 0, 0, 0
	for seed = 1, 4 do
		local grid = Ground(seed * 7919, 40)
		wValue.Adopt(grid, "test")
		for a = 1, grid.Count, 97 do
			local cost = Shortest(grid, a)
			for b = 5, grid.Count, 61 do
				local steps = wValue.Find(a, b)
				if (steps ~= nil) ~= (cost[b] ~= nil) then agree = false end
				if not steps then refused = refused + 1 end
				local n = a
				for i = 2, #(steps or {}) do
					local s, m = steps[i], nil
					for k = 1, #grid.Adj[n], 2 do
						local q = grid.Pos[grid.Adj[n][k]]
						if q.x == s.x and q.y == s.y and q.z == s.z and grid.Adj[n][k + 1] == s.kind then m = grid.Adj[n][k] end
					end
					if not m then linked = false break end
					sum = sum + grid.Pos[n]:Distance(grid.Pos[m]) + wValue.COST[s.kind] + math.abs(grid.Pos[m].z - grid.Pos[n].z) * wValue.RISE_COST[s.kind]
					n = m
				end
				best = best + (steps and cost[b] or 0)
			end
		end
	end
	local function LinkAll(grid) -- every floor to its eight neighbours
		for n = 1, grid.Count do
			local p = grid.Pos[n]
			for dx = -1, 1 do for dy = -1, 1 do
				local m = (dx ~= 0 or dy ~= 0) and wValue.NodeAt(grid, p.x / 64 + dx, p.y / 64 + dy, 0)
				if m then wValue.Link(grid, n, m, wValue.WALK) end
			end end
		end
	end
	do -- the search over every floor (no regions): each is searched at most once
		local rough = wValue.NewGraph(64)
		for x = 0, 59 do for y = 0, 59 do if (x * 7919 + y * 104729 + x * y * 31) % 100 >= 30 then wValue.AddNode(rough, x, y, Vector(x * 64, y * 64, 0)) end end end
		LinkAll(rough)
		wValue.Adopt(rough, "test")
		local real, regions, twice = wValue.Adj, wValue.Region, false
		local reads
		wValue.Region = nil
		wValue.Adj = setmetatable({}, { __index = function(_, n)
			reads[n] = (reads[n] or 0) + 1
			if reads[n] > 1 then twice = true end
			return real[n]
		end })
		for b = 5, #real, 61 do
			reads = {}
			wValue.Find(1, b)
		end
		wValue.Adj, wValue.Region = real, regions
		check(not twice, "ways: a search never goes back over a floor it has finished")
	end
	check(agree and refused > 20, "ways: a long route is found exactly when the goal can be reached, one-way drops counted (" .. refused .. " refused)")
	check(linked, "ways: a long route only takes moves the map has")
	check(sum <= best * 1.15, string.format("ways: long routes stay near the shortest (x%.3f)", sum / best))

	-- A search spends each floor once: on open ground with a wall round the goal it used to go back over them until it gave up.
	local open = Ground(1, 1)
	for x = 0, 159 do for y = 0, 159 do if x + y > 0 and not (x == 120 and y > 8) then wValue.AddNode(open, x, y, Vector(x * 64, y * 64, 0)) end end end
	LinkAll(open)
	wValue.Adopt(open, "test")
	local from, to = wValue.Nearest(Vector(0, 150 * 64, 0)), wValue.Nearest(Vector(150 * 64, 150 * 64, 0))
	local rests = 0
	local round = wValue.Find(from, to, function() rests = rests + 1 end)
	check(round ~= nil and rests * 256 < open.Count / 2, "ways: round a long wall, searching under half of the floors (" .. rests * 256 .. " of " .. open.Count .. ")")
	check(wValue.Region.Count < open.Count / 30, "ways: open ground makes a few large regions (" .. wValue.Region.Count .. " of " .. open.Count .. " floors)")
	-- A structure across the only planned way: every floor is searched instead.
	local allow = wValue.Corridor(wValue.Region, wValue.Region.Of[from], wValue.Region.Of[to])
	for n = 1, open.Count do
		if allow[wValue.Region.Of[n]] and open.Pos[n].x == 60 * 64 then wValue.Blocked[n] = 1 end
	end
	check(wValue.Find(from, to) ~= nil, "ways: with the planned way built over, another is found")
	wValue.Blocked = {}
	wValue.Adopt(flat, "test")

	-- A disk copy from the version before serves, and asks for a new one.
	local realFile, realJob, realRunningNow, realMsgN, realRails = file, TW.Job, TW.JobRunning, TW.MsgN, wValue.MapRails
	local copy = string.gsub(text, "^TWWAYS %d+", "TWWAYS " .. wValue.VERSION_USED)
	wValue.MapRails = function() return {} end
	file = { Exists = function() return true end, Read = function() return copy end, Size = function() return 123 end }
	TW.Job, TW.JobRunning, TW.MsgN = function(name, fn) if name == "ways_build" then fn() end end, function() return false end, function() end
	wValue.Build()
	local old, count = wValue.Old, wValue.Count
	copy = text
	wValue.Build()
	check(old and count == g.Count and not wValue.Old, "ways: an older disk copy is used and asks for a rebuild, a new one does not")
	file, TW.Job, TW.JobRunning, TW.MsgN, wValue.MapRails = realFile, realJob, realRunningNow, realMsgN, realRails
	wValue.Old = nil

	-- The engine's world: a body stands on a hillside. The hull test is a plane rising along x at 35 degrees.
	local realHull, tan = util.TraceHull, math.tan(math.rad(35))
	util.TraceHull = function(t)
		local uphill = (t.start.x + t.maxs.x) * tan
		local low, high = t.start.z + t.mins.z, t.start.z + t.maxs.z
		t.output.Hit, t.output.StartSolid = low < uphill or high > 100 + 64, low < uphill
		return t.output
	end
	local engine = wValue.EngineWorld()
	check(engine.Stand(Vector(0, 0, 0)), "ways: a man stands on a 35 degree slope")
	check(engine.Stand(Vector(0, 0, 100)) and not engine.Stand(Vector(0, 0, 102)), "ways: a floor still needs its headroom")
	util.TraceHull = realHull
	wValue.Adopt(flat, "test")

	check(wValue.Nearest(Vector(-950, 0, 230)) == nil and wValue.Nearest(Vector(-950, 0, 230), wValue.LOOSE_REACH, true) ~= nil,
		"ways: a goal on something the map does not hold is tied to the floor under it")
	check(wValue.Nearest(Vector(-950, 0, 5000), wValue.LOOSE_REACH, true) == nil, "ways: but not to a floor far below")

	dofile(root .. "lua/tw/sv_ways_follow.lua")
	local requests, realRequest = 0, wValue.Request
	wValue.Request = function(_, _, cb)
		requests = requests + 1
		cb({ { x = -900, y = 0, z = 0, kind = wValue.WALK }, { x = -860, y = 0, z = 0, kind = wValue.WALK }, { x = -820, y = 0, z = 0, kind = wValue.WALK } })
	end
	util = util or {}
	local realTrace = util.TraceLine
	util.TraceLine = function(t) t.output.Hit = false end
	local loco = { Approach = function() end, FaceTowards = function() end, IsStuck = function() return false end,
		IsOnGround = function() return true end, SetVelocity = function() end, ClearStuck = function() end }
	local me = { loco = loco }
	function me:GetPos() return Vector(-900, 0, 0) end
	function me:GetForward() return Vector(1, 0, 0) end
	wValue.Follow(me, 0, Vector(-860, 0, 0), true)
	wValue.Follow(me, 0.1, Vector(-760, 0, 0), false)
	check(requests == 1 and me.TW_Way.Goal.x == -760, "ways: a goal that shifts near the route's end keeps the route")
	wValue.Follow(me, 0.2, Vector(-400, 0, 0), false)
	check(requests == 2 and wValue.Stats.Abandoned == 1, "ways: a goal that moves away routes again and counts the old route abandoned")

	-- A far goal may drift in proportion to how far off the route's end still is; near the end it is routed afresh.
	local long, pendingCb = {}, nil
	for x = -900, 1500, 40 do long[#long + 1] = { x = x, y = 0, z = 0, kind = wValue.WALK } end
	wValue.Request = function(_, _, cb) requests = requests + 1 cb(long) end
	me.TW_Way, requests = nil, 0
	wValue.Follow(me, 1, Vector(1500, 0, 0), true)
	local kept = wValue.Stats.Kept
	wValue.Follow(me, 1.1, Vector(1500, 400, 0), false)
	check(requests == 1 and me.TW_Way.Goal.y == 400 and wValue.Stats.Kept == kept + 1,
		"ways: a goal 2400 u off that shifts 400 u keeps the route (" .. requests .. " requests)")
	wValue.Follow(me, 1.2, Vector(1500, 1100, 0), false)
	check(requests == 2 and wValue.Stats.Abandoned == 2, "ways: a shift past a quarter of the way there routes again")
	me.SetPos = function() end
	me.TW_Way.Climb = { From = Vector(-900, 0, 0), To = Vector(-860, 0, 80), T0 = 1.2, Up = 10, Over = 0.35 }
	wValue.Follow(me, 1.3, Vector(-3000, 0, 0), false)
	check(requests == 2 and me.TW_Way.Climb and me.TW_Way.Goal.y == 1100, "ways: a climb under way finishes before a new goal is routed")
	me.TW_Way.Climb = nil
	local aimed
	loco.Approach = function(_, at) aimed = at end
	wValue.Request = function(_, _, cb) requests = requests + 1 pendingCb = cb end
	me.TW_Way.I = 3
	check(wValue.Follow(me, 1.4, Vector(-3000, 0, 0), false) == true and me.TW_Way.Pending and aimed and aimed.x == -820,
		"ways: while the new route is found he keeps walking the old one")
	pendingCb({ { x = -900, y = 0, z = 0, kind = wValue.WALK } })
	check(not me.TW_Way.Pending and me.TW_Way.Old == nil, "ways: the new route replaces the old one")
	me.TW_Way.Asked = Vector(-900, 0, 0)
	me.TW_Way.Goal = Vector(-600, 0, 0)
	local before, abandoned = requests, wValue.Stats.Abandoned
	wValue.Follow(me, 1.5, Vector(-600, 0, 0), false)
	check(requests == before + 1 and wValue.Stats.Abandoned == abandoned,
		"ways: at the route's end a goal that drifted on is routed afresh, not counted abandoned")
	pendingCb({ { x = -900, y = 0, z = 0, kind = wValue.WALK } })
	me.TW_Way.Asked = Vector(-600, 0, 0)
	before = requests
	wValue.Follow(me, 1.6, Vector(-600, 0, 0), false)
	check(requests == before, "ways: a route that ends short of a goal it was asked for is not asked again (off-map goals)")
	loco.Approach = function() end
	check(wValue.Routes(me, 2) and not wValue.Routes({}, 2), "ways: a NextBot soldier is routed by Ways, an engine NPC is not")
	me.TW_WayRest = 5
	check(not wValue.Routes(me, 2) and wValue.Routes(me, 6), "ways: a resting soldier is left to his own steering until the rest ends")
	me.TW_WayRest = nil

	-- A bend he can see across: he walks straight to the far side of it, and the route goes on from there.
	do
		local bend = {}
		for _, p in ipairs({ { -900, 0 }, { -800, 100 }, { -700, 100 }, { -600, 0 }, { -500, 0 }, { -400, 0 }, { -300, 0 } }) do
			bend[#bend + 1] = { x = p[1], y = p[2], z = 0, kind = wValue.WALK }
		end
		local walker, at, sees = { loco = {}, GetForward = me.GetForward }, Vector(-900, 0, 0), wValue.Sees
		for k, v in pairs(loco) do walker.loco[k] = v end
		walker.loco.Approach = function(_, to)
			local d = to - at
			local len = d:Length()
			at = len <= 20 and Vector(to.x, to.y, to.z) or at + d * (20 / len)
		end
		function walker:GetPos() return at end
		wValue.Sees = function() return true end
		wValue.Request = function(_, _, cb) cb(bend) end
		local done
		for i = 1, 80 do
			if wValue.Follow(walker, 10 + i * 0.1, Vector(-300, 0, 0), i == 1) == "done" then done = i break end
		end
		check(done, "ways: a soldier who cuts a corner of his route goes on from there (stopped at " .. math.floor(at.x) .. ")")
		wValue.Sees = sees
	end

	-- A route answered late is joined where he stands, not at its start; steering cuts only past steps in clear sight.
	local line = {}
	for x = -900, -100, 100 do line[#line + 1] = { x = x, y = 0, z = 0, kind = wValue.WALK } end
	check(wValue.Join(line, Vector(-480, 10, 0)) == 6, "ways: a late route is joined after the step nearest him (" .. wValue.Join(line, Vector(-480, 10, 0)) .. ")")
	check(wValue.Join(line, Vector(-2000, 0, 0)) == 2, "ways: a route from where he stands starts at its second step")
	local storeys = { { x = 0, y = 0, z = 0, kind = wValue.WALK }, { x = 100, y = 0, z = 0, kind = wValue.WALK },
		{ x = 100, y = 0, z = 300, kind = wValue.LADDER }, { x = 0, y = 0, z = 300, kind = wValue.WALK } }
	check(wValue.Join(storeys, Vector(10, 0, 0)) == 2, "ways: a step on the storey above does not count as near")
	local seesFn, sweeps = wValue.Sees, 0
	wValue.Sees = function(_, s) sweeps = sweeps + 1 return s.x < -700 end
	wValue.Request = function(_, _, cb) cb(line) end
	loco.Approach = function(_, at) aimed = at end
	me.TW_Way = nil
	wValue.Follow(me, 3, Vector(-100, 0, 0), true)
	check(aimed and aimed.x == -800, "ways: steering stops short of a step a wall hides (aimed " .. tostring(aimed and aimed.x) .. ")")
	local swept = sweeps
	wValue.Follow(me, 3.1, Vector(-100, 0, 0), false)
	check(sweeps == swept, "ways: the sight check is not repeated every tick")
	wValue.Follow(me, 3.7, Vector(-100, 0, 0), false)
	check(sweeps > swept, "ways: the sight check is redone after AIM_EVERY")
	-- Held by a body in a clear way: he steps aside instead of counting a failed move; a wall still counts.
	local clearAll = true
	wValue.Sees = function() return clearAll end
	local a = wValue.Sidestep(Vector(0, 0, 0), Vector(100, 0, 0), 0)
	local b = wValue.Sidestep(Vector(0, 0, 0), Vector(100, 0, 0), 1)
	check(a and b and a.y * b.y < 0 and math.abs(math.abs(a.y) - wValue.SIDESTEP_U) < 1 and a.x > 0,
		"ways: a sidestep goes aside and a little ahead, alternating sides")
	-- A prop of real size in the way is walked round by its shape (back out, then the nearer end toward the goal).
	local realRound = TW.SoldierRoundPiece
	TW.SoldierRoundPiece = TW.SoldierRoundPiece or function(pos, center, axis, half, depth, goal) return { Vector(pos.x, pos.y, pos.z), Vector(center.x + axis.x * (half + 50), center.y + axis.y * (half + 50), pos.z) } end
	local function Prop(class, sx, sy) return { Valid = true, GetClass = function() return class end, OBBMins = function() return Vector(-sx / 2, -sy / 2, 0) end,
		OBBMaxs = function() return Vector(sx / 2, sy / 2, 60) end, GetForward = function() return Vector(1, 0, 0) end, GetRight = function() return Vector(0, -1, 0) end,
		WorldSpaceCenter = function() return Vector(100, 0, 30) end } end
	local car = wValue.RoundPoints(Prop("prop_physics", 200, 80), Vector(0, 0, 0), Vector(400, 0, 0))
	check(car and #car == 2 and math.abs(car[2].x - 100) > 100, "ways: a car-sized prop is walked round, past one of its ends")
	check(wValue.RoundPoints(Prop("prop_physics", 20, 20), Vector(0, 0, 0), Vector(400, 0, 0)) == nil and wValue.RoundPoints(Prop("tw_soldier", 200, 200), Vector(0, 0, 0), Vector(400, 0, 0)) == nil,
		"ways: a small prop or a soldier is not walked round")
	TW.SoldierRoundPiece = realRound
	me.TW_Way = nil
	wValue.Follow(me, 4, Vector(-100, 0, 0), true)
	local st = me.TW_Way
	local fails, stuck = st.Fails or 0, wValue.Stats.Stuck
	wValue.Stuck(me, st, 4)
	check(st.Side and (st.Fails or 0) == fails and wValue.Stats.Sidesteps >= 1 and wValue.Stats.StuckBody >= 1 and wValue.Stats.Stuck == stuck + 1,
		"ways: held in a clear way, he sidesteps and no failure is counted")
	aimed = nil
	wValue.Follow(me, 4.2, Vector(-100, 0, 0), false)
	check(aimed and st.Side and aimed.y == st.Side.y, "ways: he walks the sidestep before the route")
	clearAll = false
	st.Side = nil
	wValue.Stuck(me, st, 5)
	check(not st.Side and (st.Fails or 0) == fails + 1 and wValue.Stats.StuckWall >= 1, "ways: held by a wall, the move counts as failed")
	wValue.Sees, loco.Approach = seesFn, function() end
	wValue.Request, util.TraceLine, wValue.Stats = realRequest, realTrace, nil
	wValue.Ready = false

	-- A build waits for the squads' nav (its nodes seed the flood) up to W.NAV_WAITS times, then floods without it.
	local job, running, cv, fileLib, nav, seedsFn = TW.Job, TW.JobRunning, TW.CV, file, TW.Nav, wValue.Seeds
	local seeded = 0
	TW.Job, TW.JobRunning, TW.CV = function(_, fn) fn() end, function() return false end, nil
	file = { Exists = function() return false end, Size = function() return 1 end }
	wValue.Seeds = function() seeded = seeded + 1 return {} end
	TW.Nav, wValue.NavWaits = { Ready = false }, nil
	for _ = 1, wValue.NAV_WAITS do wValue.Build() end
	check(seeded == 0, "ways: a build waits while the squads' nav is not ready")
	wValue.Build()
	check(seeded == 1, "ways: after its waits a build floods without the nav")
	TW.Nav.Ready, wValue.NavWaits, seeded = true, nil, 0
	wValue.Build()
	check(seeded == 1, "ways: with the nav ready a build floods at once")
	TW.Job, TW.JobRunning, TW.CV, file, TW.Nav, wValue.Seeds, wValue.NavWaits = job, running, cv, fileLib, nav, seedsFn, nil

	-- A rebuild for a base off the graph leaves the soldiers routing on the old graph until the new one is adopted.
	do
		local running, cv, bases, build, nearest, yield = TW.JobRunning, TW.CV, TW.ActiveBases, wValue.Build, wValue.Nearest, TW.Yield
		local forced
		TW.JobRunning, TW.CV = function() return false end, { Ways = { GetBool = function() return true end } }
		TW.ActiveBases = function() return { { GetPos = function() return Vector(9e4, 9e4, 0) end } } end
		wValue.Build, wValue.Nearest, wValue.Ready = function(force) forced = force end, function() return nil end, true
		TestTimers.TW_WaysCover.Fn()
		check(forced == true and wValue.Ready, "ways: a rebuild for a base off the graph keeps routing meanwhile")
		-- A search that was running when the new graph arrived is answered, but not filed in the new graph's cache.
		local find, queue, gen, pos, cache, count = wValue.Find, wValue.Queue, wValue.Gen, wValue.Pos, wValue.Cache, wValue.CacheN
		local answered = false
		TW.Yield, wValue.Gen, wValue.Cache, wValue.CacheN = function() end, 1, {}, 0
		wValue.Find = function() wValue.Gen, wValue.Pos = 2, {} return nil end
		wValue.Queue = { { A = 1, B = 2, Key = 7, Gen = 1, Cb = function() answered = true end } }
		local ok = pcall(wValue.Drain)
		check(ok and answered and wValue.Cache[7] == nil, "ways: a search overtaken by a new graph is not cached")
		TW.JobRunning, TW.CV, TW.ActiveBases, wValue.Build, wValue.Nearest, TW.Yield = running, cv, bases, build, nearest, yield
		wValue.Find, wValue.Queue, wValue.Gen, wValue.Pos, wValue.Cache, wValue.CacheN, wValue.Ready = find, queue, gen, pos, cache, count, false
	end

	-- A search works from plain numbers: in the game every read of a node's Vector goes through the engine, and one search
	-- makes hundreds of thousands (measured on a 73k-floor graph: 60 ms a search, 14 ms from numbers).
	do
		local plain = wValue.Flood(world, { Vector(-900, 0, 0) }, 40)
		local reads = 0
		for n = 1, plain.Count do
			local p = plain.Pos[n]
			plain.Pos[n] = setmetatable({}, { __index = function(_, k) reads = reads + 1 return p[k] end })
		end
		wValue.Adopt(plain, "test")
		local a, b = 1, plain.Count
		reads = 0
		local steps = wValue.Find(a, b)
		check(steps and reads == 0, "ways: a search reads no node Vector (" .. reads .. " reads)")
		wValue.Ready = false
	end

end
