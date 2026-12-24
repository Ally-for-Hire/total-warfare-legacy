-- Vehicle lanes (lua/tw/sv_vnav.lua) on a synthetic lattice: routing by hull class, trust, smoothing, and floors.
--   y=2  road (z 0): class-3 edges with one class-1 gap at x=5 -> x=6 (only a narrow hull fits)
--   y=4  a detour row of class-3 edges, joined to row 2 at x=1 and x=9 by class-3 columns
--   x=7  a bridge deck (z 300) from y=0 to y=5 over the road at (7, 2) and the detour at (7, 4)
return function(check, root)
	dofile(root .. "lua/tw/sv_vnav.lua")
	local vn = TW.VNav
	local w, h, step = 11, 6, 100
	local dXs = { 1, 1, 0, -1, -1, -1, 0, 1 }
	local dYs = { 0, 1, 1, 1, 0, -1, -1, -1 }

	-- Builder: floors per column, then node ids (columns in order, floors lowest first) and symmetric edges.
	local floors = {}
	local function Col(x, y) return y * w + x + 1 end
	local function Open(x, y, z)
		local f = floors[Col(x, y)] or {}
		floors[Col(x, y)] = f
		f[#f + 1] = z or 0
	end
	local links = {}
	local function Link(ax, ay, bx, by, k, z) links[#links + 1] = { ax, ay, bx, by, k, z or 0 } end
	for x = 1, 9 do Open(x, 2) Open(x, 4) end
	Open(1, 3) Open(9, 3)
	for y = 0, 5 do Open(7, y, 300) end
	for x = 1, 8 do Link(x, 2, x + 1, 2, x == 5 and 1 or 3) Link(x, 4, x + 1, 4, 3) end
	Link(1, 2, 1, 3, 3) Link(1, 3, 1, 4, 3) Link(9, 2, 9, 3, 3) Link(9, 3, 9, 4, 3)
	for y = 0, 4 do Link(7, y, 7, y + 1, 3, 300) end

	local start, z, cl = {}, {}, {}
	local n = 0
	for c = 1, w * h do
		start[c] = n + 1
		local f = floors[c]
		if f then
			table.sort(f)
			for _, fz in ipairs(f) do n = n + 1 z[n], cl[n] = fz, 4 end
		end
	end
	start[w * h + 1] = n + 1
	local function Node(x, y, fz)
		local c = Col(x, y)
		for i = start[c], start[c + 1] - 1 do if z[i] == (fz or 0) then return i end end
	end
	local e, l = {}, {}
	for i = 1, n * 8 do e[i], l[i] = 0, 0 end
	for _, k in ipairs(links) do
		local a, b = Node(k[1], k[2], k[6]), Node(k[3], k[4], k[6])
		for d = 1, 8 do
			if k[1] + dXs[d] == k[3] and k[2] + dYs[d] == k[4] then
				local o = (d + 3) % 8 + 1
				e[(a - 1) * 8 + d], l[(a - 1) * 8 + d] = k[5], b - start[Col(k[3], k[4])] + 1
				e[(b - 1) * 8 + o], l[(b - 1) * 8 + o] = k[5], a - start[Col(k[1], k[2])] + 1
			end
		end
	end
	local eB, lB, clB = {}, {}, {}
	for i = 1, n * 8 do eB[i], lB[i] = string.char(e[i]), string.char(l[i]) end
	for i = 1, n do clB[i] = string.char(cl[i]) end
	local t = { Step = step, X0 = 0, Y0 = 0, W = w, H = h, Start = start, Z = z, Cl = table.concat(clB), E = table.concat(eB), L = table.concat(lB) }
	check(vn.ValidLayout(t), "vnav: a well-formed layered lattice passes the cache check")
	vn.Trust = {}
	vn.FromArrays(t)

	local s, g = Node(2, 2), Node(8, 2)
	local narrow = vn.Search(s, g, 1)
	check(narrow and #narrow == 7, "vnav: a narrow hull drives straight through the gap (" .. tostring(narrow and #narrow) .. " nodes)")
	local wide = vn.Search(s, g, 2)
	local through, row4 = false, false
	for _, c in ipairs(wide or {}) do
		if c == Node(5, 2) or c == Node(6, 2) then through = true end
		if c == Node(5, 4) then row4 = true end
	end
	check(wide and not through and row4, "vnav: a wide hull takes the detour instead of the gap it cannot pass")
	check(vn.Search(s, g, 4) == nil, "vnav: no lane at all for a hull wider than every edge")

	-- Ground this side pays for sends the same hull the long way round.
	TW.Field.Reset()
	TW.Field.Deposit("loss:1", 550, 250, 20, 0, CurTime())
	local paid, free = vn.Search(s, g, 1, nil, nil, "loss:1"), vn.Search(s, g, 1, nil, nil, "loss:2")
	local round = false
	for _, c in ipairs(paid or {}) do if c == Node(5, 4) then round = true end end
	check(round and #free == #narrow, "vnav: a side's losses on the road send its vehicle round, and no other side's")
	TW.Field.Reset()

	-- A search pauses between slices; another one run meanwhile must not touch its working tables (live: a shared path
	-- chain looped until "table overflow" and froze the game 50 s). The other search runs from inside the first here.
	local ran = false
	local trap = setmetatable({}, { __index = function()
		if not ran then ran = true vn.Search(g, s, 1) end
		return -1e6
	end })
	local mid = vn.Search(s, g, 1, { { trap, 1, 0 } })
	local same = mid ~= nil and #mid == #narrow
	for i = 1, same and #narrow or 0 do same = same and mid[i] == narrow[i] end
	check(ran and same, "vnav: a search interrupted by another still returns its own route (" .. tostring(mid and #mid) .. " nodes)")

	-- Floors: the road under the bridge and the deck over it are separate nodes; neither route changes floor.
	check(Node(7, 2) ~= Node(7, 2, 300), "vnav: the road and the bridge deck in one column are two nodes")
	local function OneFloor(path, fz)
		for _, i in ipairs(path or {}) do if vn.Z[i] ~= fz then return false end end
		return path ~= nil
	end
	check(OneFloor(narrow, 0), "vnav: the road route passes under the bridge on the road")
	local deck = vn.Search(Node(7, 0, 300), Node(7, 5, 300), 1)
	check(deck and #deck == 6 and OneFloor(deck, 300), "vnav: the deck route crosses over the road on the deck")
	check(vn.Search(Node(7, 0, 300), Node(2, 2), 1) == nil, "vnav: no route drops from the deck to the road where nothing links them")
	check(vn.NodeAt(750, 250, 40) == Node(7, 2) and vn.NodeAt(750, 250, 340) == Node(7, 2, 300),
		"vnav: a position maps to the floor under it, not the deck overhead")
	check(vn.NodeAt(750, 250, -30) == Node(7, 2), "vnav: a position a little under a floor still maps to it")

	-- Trust: a failed gap edge reroutes even the narrow hull; drop threshold removes it.
	local k = vn.EdgeKey(Node(5, 2), 1)
	vn.Trust[k] = -3
	local rerouted = vn.Search(s, g, 1)
	local usedGap = false
	for i = 1, #(rerouted or {}) - 1 do if rerouted[i] == Node(5, 2) and rerouted[i + 1] == Node(6, 2) then usedGap = true end end
	check(rerouted and not usedGap, "vnav: an edge that failed three times is dropped from routing")
	check(vn.EdgeKey(Node(6, 2), 5) == k, "vnav: both directions of an edge share one trust key")
	-- gm_genesis: 166 links dropped by old jams cut the whole lowest floor off the lanes. A failed link is a last resort,
	-- never a hole in the map.
	for i = 1, vn.N do for d = 1, 8 do local key = vn.EdgeKey(i, d) if key then vn.Trust[key] = -6 end end end
	check(vn.Search(s, g, 1) ~= nil, "vnav: when every way has failed before, the lanes still give one")
	vn.Trust = {}
	vn.Drove(Vector(550, 250, 0), Vector(650, 250, 0))
	check(vn.Trust[k] == 1, "vnav: driving across a column boundary proves that edge")
	vn.Drove(Vector(750, 50, 320), Vector(750, 150, 320))
	check(vn.Trust[vn.EdgeKey(Node(7, 0, 300), 3)] == 1, "vnav: driving on the deck proves the deck edge")
	vn.Wedged(Vector(550, 250, 0), Vector(1, 0, 0))
	check(vn.Trust[k] == -1, "vnav: a wedge facing an edge counts against it")
	vn.Trust = {}

	-- Smoothing: the straight row collapses to one leg; the detour keeps its corners; legs keep their floor's height.
	local legs = vn.Smooth(narrow, 1)
	check(#legs == 1 and legs[1].z == 8, "vnav: a straight lane becomes one leg at road height (" .. #legs .. ")")
	local dLegs = vn.Smooth(wide, 2)
	check(#dLegs >= 3 and #dLegs < #wide, "vnav: the detour keeps its corners but drops straight runs (" .. #dLegs .. " legs from " .. #wide .. " nodes)")
	local dk = vn.Smooth(deck, 1)
	check(#dk == 1 and dk[1].z == 308, "vnav: the deck lane is one leg at deck height")
	check(vn.NeedClass(100) == 3 and vn.NeedClass(78) == 2 and vn.NeedClass(500) == nil, "vnav: hull half-width picks the clearance class")

	-- Regions: the deck (z 300) joins nothing at road level, as a far bank across a river. A goal on it is out of reach from
	-- the road: the vehicle is sent to the road node nearest the goal, its own bank. Unknown regions (job not run) say nil.
	local savedJob, savedRunning = TW.Job, TW.JobRunning
	local queued
	TW.Job, TW.JobRunning = function(_, fn) queued = fn end, function() return false end
	check(vn.NearestReachable(Vector(150, 250, 0), Vector(750, 50, 300), 3) == nil, "vnav regions: nothing is known before the job runs")
	local co = coroutine.create(queued)
	while coroutine.status(co) ~= "dead" do assert(coroutine.resume(co)) end
	local bank = vn.NearestReachable(Vector(150, 250, 0), Vector(750, 50, 300), 3)
	check(bank and bank.x == 750 and bank.y == 250 and bank.z == 8, "vnav regions: a goal across a gap no lane crosses becomes the near bank ("
		.. tostring(bank and (bank.x .. "," .. bank.y .. "," .. bank.z)) .. ")")
	check(vn.NearestReachable(Vector(150, 250, 0), Vector(850, 450, 0), 3) == nil, "vnav regions: a goal the lanes reach (by the detour) stays as it is")
	TW.Job, TW.JobRunning = savedJob, savedRunning

	-- Edges cross no water deeper than a ford (STATE 853): a channel 40 wide between two dry banks at z 0, its surface at
	-- -10 and its bed `bed` deep.
	local savedPC, savedLine, savedWater, savedNavWater = util.PointContents, util.TraceLine, CONTENTS_WATER, TW.Nav.HasWater
	CONTENTS_WATER, TW.Nav.HasWater = 32, true
	local bed = -90
	local function InChannel(x) return x > 100 and x < 140 end
	util.PointContents = function(p) return (InChannel(p.x) and p.z < -10 and p.z > bed) and 32 or 0 end
	util.TraceLine = function(tr) return { Hit = true, StartSolid = false, HitPos = Vector(tr.start.x, tr.start.y, InChannel(tr.start.x) and bed or 0) } end
	check(not vn.EdgeDry(0, 0, 160, 0, 0), "vnav water: an edge over a channel 80 deep just under its banks is not a lane")
	check(vn.EdgeDry(0, 0, 80, 0, 0), "vnav water: an edge on the dry bank is a lane")
	check(not vn.RingDry(60, 0, 0, 72), "vnav water: a node whose ring reaches the deep channel is not dry")
	bed = -10 - TW.FORD_DEPTH + 10
	check(vn.EdgeDry(0, 0, 160, 0, 0), "vnav water: an edge through water shallower than TW.FORD_DEPTH is a ford, so a lane")
	util.PointContents, util.TraceLine, CONTENTS_WATER, TW.Nav.HasWater = savedPC, savedLine, savedWater, savedNavWater

	-- Cache check: inconsistent layouts are refused.
	local bad = { Step = step, X0 = 0, Y0 = 0, W = w, H = h, Start = start, Z = z, Cl = t.Cl, E = t.E:sub(2), L = t.L }
	check(not vn.ValidLayout(bad), "vnav: a cache whose edge string is short is refused")
	local s2 = {}
	for c = 1, #start do s2[c] = start[c] end
	s2[3], s2[4] = s2[4], s2[3] - 1
	check(not vn.ValidLayout({ Step = step, X0 = 0, Y0 = 0, W = w, H = h, Start = s2, Z = z, Cl = t.Cl, E = t.E, L = t.L }),
		"vnav: a cache whose column starts run backwards is refused")
	vn.Ready = false
end
