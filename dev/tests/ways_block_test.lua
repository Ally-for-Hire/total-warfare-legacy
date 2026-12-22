-- Ways blocks (lua/tw/sv_ways.lua W.Block): a structure's footprint takes the floors under it out of every route, and
-- giving it back restores them. Blocks are counted (two structures on one floor), survive a new graph, ignore floors
-- outside their height, turn with their yaw, drop cached routes, and refuse hostile input.
return function(check, root)
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	ents = ents or { FindByClass = function() return {} end }
	game = game or { GetMap = function() return "test" end }
	dofile(root .. "lua/tw/sv_ways.lua")
	dofile(root .. "lua/tw/sv_ways_block.lua")
	dofile(root .. "lua/tw/sv_ways_far.lua")
	dofile(root .. "lua/tw/sv_ways_path.lua")
	local w = TW.Ways

	-- A flat floor 2000 x 800 with nothing on it.
	local world = {}
	function world.Ground(x, y, top, bottom)
		if x >= -1000 and x < 1000 and y >= -400 and y < 400 and top >= 0 and bottom <= 0 then return Vector(x, y, 0) end
	end
	function world.Stand() return true end
	function world.Walk() return true end
	function world.Clear() return true end
	function world.Ladder() return false end
	local g = w.Flood(world, { Vector(-900, 0, 0) }, 40)
	w.Adopt(g, "test")
	local from, to = w.Nearest(Vector(-900, 0, 0)), w.Nearest(Vector(900, 0, 0))

	local function Inside(steps, x0, x1, y0, y1)
		for _, s in ipairs(steps) do if s.x >= x0 and s.x <= x1 and s.y >= y0 and s.y <= y1 then return true end end
		return false
	end
	local function Route() return w.Find(from, to) end
	local hut = { X = 0, Y = 0, HX = 100, HY = 300, Yaw = 0, Z0 = 0, Z1 = 120 }

	local open = Route()
	check(open and Inside(open, -100, 100, -300, 300), "ways block: with nothing built the route runs straight through the middle")
	check((w.Block("hut", hut) or 0) > 0, "ways block: a footprint on the floor blocks floors")
	local round = Route()
	check(round ~= nil and not Inside(round, -100, 100, -300, 300), "ways block: the route goes round a blocked footprint")
	local near = w.Nearest(Vector(0, 0, 0))
	check(near == nil or math.abs(w.Pos[near].x) > 100 or math.abs(w.Pos[near].y) > 300, "ways block: no blocked floor is the nearest")
	check(w.Nearest(Vector(0, 0, 0), w.LOOSE_REACH, true) ~= nil, "ways block: a loose search finds a floor beside it")

	-- Counted: a second structure on the same floors keeps them blocked when the first goes.
	w.Block("hut2", hut)
	w.Unblock("hut")
	check(not Inside(Route(), -100, 100, -300, 300), "ways block: floors stay blocked while another structure holds them")
	w.Unblock("hut2")
	check(Inside(Route(), -100, 100, -300, 300), "ways block: giving the last one back opens the way again")
	check(w.Unblock("nothing") == false, "ways block: giving back an unknown block is refused quietly")

	-- A wall across the floor cuts it; taking the wall down rejoins it.
	w.Block("wall", { X = 500, Y = 0, HX = 40, HY = 1000, Yaw = 0, Z0 = 0, Z1 = 200 })
	check(Route() == nil, "ways block: a wall across the floor leaves no route")
	w.Unblock("wall")
	check(Route() ~= nil, "ways block: the wall gone, the route is back")

	-- Height: a footprint high above the floor blocks nothing.
	check(w.Block("sky", { X = 0, Y = 0, HX = 100, HY = 100, Yaw = 0, Z0 = 500, Z1 = 600 }) == 0, "ways block: a footprint far above the floor blocks none")
	w.Unblock("sky")

	-- Yaw: a long thin footprint turned a quarter covers a floor beside the middle that the unturned one does not.
	local side = w.Nearest(Vector(0, 200, 0))
	w.Block("bar", { X = 0, Y = 0, HX = 300, HY = 40, Yaw = 0, Z0 = 0, Z1 = 100 })
	local flat = w.Blocked[side]
	w.Unblock("bar")
	w.Block("bar", { X = 0, Y = 0, HX = 300, HY = 40, Yaw = 90, Z0 = 0, Z1 = 100 })
	check(not flat and w.Blocked[side], "ways block: the footprint's yaw turns what it covers")
	w.Unblock("bar")

	-- A new graph (other floors, other numbers) keeps the blocks; blocking drops cached routes.
	w.Block("hut", hut)
	local fine = w.Flood(world, { Vector(-900, 0, 0) }, 24)
	check(fine.Count ~= g.Count, "ways block: the second graph numbers its floors differently")
	w.Adopt(fine, "test")
	from, to = w.Nearest(Vector(-900, 0, 0)), w.Nearest(Vector(900, 0, 0))
	check(not Inside(Route(), -100, 100, -300, 300), "ways block: a graph adopted again keeps its blocks")
	w.Adopt(g, "test")
	from, to = w.Nearest(Vector(-900, 0, 0)), w.Nearest(Vector(900, 0, 0))
	w.Cache, w.CacheN = { [1] = { Steps = open, Until = math.huge } }, 1
	w.Unblock("hut")
	check(w.CacheN == 0 and next(w.Cache) == nil, "ways block: a change drops every cached route")

	-- Hostile input.
	check(w.Block("bad", { X = 0 / 0, Y = 0, HX = 10, HY = 10, Yaw = 0, Z0 = 0, Z1 = 10 }) == nil, "ways block: a position that is not a number is refused")
	check(w.Block(nil, hut) == nil and w.Block("bad", nil) == nil, "ways block: no key or no footprint is refused")
	local huge = w.Block("huge", { X = 0, Y = 0, HX = 1e9, HY = 1e9, Yaw = 0, Z0 = 0, Z1 = 10 })
	check(huge ~= nil and w.Blocks.huge.HX == w.BLOCK_HALF and w.Blocks.huge.HY == w.BLOCK_HALF, "ways block: a giant footprint is bounded")
	w.Unblock("huge")
	check(Route() ~= nil, "ways block: everything given back, the floor is whole")

	-- A soldier's route planned before a structure went up: closed if the structure stands across what is left of it,
	-- open (and brought up to date) if it stands elsewhere or on steps already walked.
	local straight = Route()
	local st = { Steps = straight, I = 1, BlockGen = w.BlockGen }
	w.Block("aside", { X = 0, Y = 350, HX = 40, HY = 40, Yaw = 0, Z0 = 0, Z1 = 100 })
	check(w.StillOpen(st) and st.BlockGen == w.BlockGen, "ways block: a structure off the route leaves it open")
	w.Block("across", hut)
	check(not w.StillOpen(st), "ways block: a structure across the rest of the route closes it")
	local walked = { Steps = straight, I = #straight, BlockGen = st.BlockGen }
	check(w.StillOpen(walked), "ways block: a structure on steps already walked leaves the route open")
	check(w.StillOpen({ BlockGen = 0 }), "ways block: a route still being searched is not closed")
	local old = { Steps = straight, I = 1, BlockGen = w.BlockGen - w.BLOCK_LOG - 1 }
	w.Unblock("across")
	check(w.Crosses(straight, 1, old.BlockGen), "ways block: past the log's reach a route is assumed closed")
	w.Unblock("aside")

	-- A search asked before its end was built over returns at once; unblocking is exact (counts back to zero).
	local under = w.Nearest(Vector(0, 0, 0))
	w.Block("on", hut)
	check(w.Find(from, under) == nil and w.Find(under, to) == nil, "ways block: a search to or from a blocked floor finds nothing")
	w.Block("on2", hut)
	w.Unblock("on") w.Unblock("on2")
	check(next(w.Blocked) == nil and w.BlockN == 0, "ways block: every count given back")
end
