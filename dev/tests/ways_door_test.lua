-- Men get in (lua/tw/sv_structure.lua RouteRects / DoorLinks, sv_ways_block.lua parts, sv_ways_ladders.lua door links): a
-- finished pillbox blocks the floors under each standing piece (not its whole footprint), and each door gap holds two floors
-- of its own joined through the gap, so a soldier's route runs from outside through the door to the floor inside while the
-- walls still stop it. The lattice here is flat and knows no walls (as a map's graph, built before the structure stood).
return function(check, root)
	local saved = { Vector = Vector, game = game, Job = TW and TW.Job, JobRunning = TW and TW.JobRunning, Color = Color, ents = ents }
	local vm = {}
	vm.__index = vm
	function vm:DistToSqr(b) return (self.x - b.x) ^ 2 + (self.y - b.y) ^ 2 + (self.z - b.z) ^ 2 end
	function vm:Distance(b) return math.sqrt(self:DistToSqr(b)) end
	local function Vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vm) end
	Vector = Vec
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	ents = ents or { FindByClass = function() return {} end }
	game = { GetMap = function() return "ways_door_test" end }
	TW = TW or {}
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_kits.lua")
	dofile(root .. "lua/tw/sv_kits_field.lua")
	dofile(root .. "lua/tw/sv_kits_gen.lua")
	dofile(root .. "lua/tw/sv_ways.lua")
	dofile(root .. "lua/tw/sv_ways_block.lua")
	dofile(root .. "lua/tw/sv_ways_far.lua")
	dofile(root .. "lua/tw/sv_ways_path.lua")
	dofile(root .. "lua/tw/sv_ways_ladders.lua")
	local s, k, w = TW.Structure, TW.Kits, TW.Ways
	TW.Job = function(_, fn) fn() end
	TW.JobRunning = function() return false end

	local function Pill(x, y, yaw)
		local bits = {}
		for _, part in ipairs(k.FIELD_MODULES.pill.Parts) do
			bits[#bits + 1] = { X = part.X, Y = part.Y, Z = (part.Z or 0) + part.Box[3] / 2, HX = part.Box[1] / 2, HY = part.Box[2] / 2, HZ = part.Box[3] / 2,
				Stage = part.Stage, HP = 100, Role = part.Role }
		end
		local st = s.New({ Kind = "pill", Cost = 10, X = x, Y = y, Z = 0, Yaw = yaw, Pieces = bits, Doors = k.FIELD_MODULES.pill.Doors })
		s.Work(st, 1e6)
		return st
	end

	-- A flat floor and the lattice of it; a fresh graph per scenario.
	local world = {}
	function world.Ground(x, y, top, bottom)
		if x >= -700 and x < 700 and y >= -400 and y < 400 and top >= 0 and bottom <= 0 then return Vec(x, y, 0) end
	end
	function world.Stand() return true end
	function world.Walk() return true end
	function world.Clear() return true end
	function world.Ladder() return false end
	local function Fresh(spacing)
		w.Blocks, w.Blocked, w.BlockN, w.BlockLog, w.Built, w.BuiltQueue, w.BuiltLinks, w.Spare, w.SpareG = {}, {}, 0, {}, {}, {}, {}, {}, nil
		w.Rails = {}
		w.RailsMap = game.GetMap()
		w.Adopt(w.Flood(world, { Vec(0, 0, 0) }, spacing), "test")
	end
	local function Node(x, y, z, within)
		local best, bestD
		for n = 1, w.Count do
			local p = w.Pos[n]
			local d = (p.x - x) ^ 2 + (p.y - y) ^ 2 + (p.z - (z or 0)) ^ 2
			if d <= (within or 400) and (not bestD or d < bestD) then best, bestD = n, d end
		end
		return best
	end
	local function Links() local n = 0 for _, v in pairs(w.Kinds) do n = n + v end return n end

	-- What the entity lays for a structure: a rect per standing piece, the door links, the ladder rails.
	local function Lay(owner, st)
		local rects = s.RouteRects(st, w.STEP)
		local placed = #rects > 0 and w.Block(owner, rects) or w.Unblock(owner)
		local links = {}
		for i, l in ipairs(s.DoorLinks(st)) do links[i] = { Out = Vec(l.Out.x, l.Out.y, l.Out.z), In = Vec(l.In.x, l.In.y, l.In.z) } end
		w.SetBuiltLinks(owner, #links > 0 and links or nil)
		local rails = {}
		if s.Done(st) then
			for i, r in ipairs(s.Rails(st)) do
				rails[i] = { Foot = Vec(r.Foot.x, r.Foot.y, r.Foot.z), Head = Vec(r.Head.x, r.Head.y, r.Head.z), Low = Vec(r.Low.x, r.Low.y, r.Low.z), High = Vec(r.High.x, r.High.y, r.High.z) }
			end
		end
		w.SetBuilt(owner, #rails > 0 and rails or nil)
		return placed, rects, links
	end
	local function Lift(owner) w.Unblock(owner) w.SetBuiltLinks(owner, nil) w.SetBuilt(owner, nil) end

	local function Route(a, b) return w.Find(a, b) end
	local function Hits(st, steps)
		for i = 1, #steps - 1 do
			local p, q = steps[i], steps[i + 1]
			local len = math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2)
			for j = 0, math.max(1, math.ceil(len / 4)) do
				local t = j / math.max(1, math.ceil(len / 4))
				if s.PieceAtPoint(st, p.x + (q.x - p.x) * t, p.y + (q.y - p.y) * t, (p.z + (q.z - p.z) * t) + 10, 0) then return true end
			end
		end
		return false
	end
	local function Crosses(steps, x, ylim, mid) -- some step pair crosses the line X = x within ylim of y = mid (default 0)
		mid = mid or 0
		for i = 1, #steps - 1 do
			local p, q = steps[i], steps[i + 1]
			if (p.x - x) * (q.x - x) <= 0 and p.x ~= q.x then
				local y = p.y + (q.y - p.y) * (x - p.x) / (q.x - p.x)
				if math.abs(y - mid) < ylim then return true end
			end
		end
		return false
	end

	-- 1. Before: the whole footprint blocked leaves no way in.
	Fresh(48)
	local st = Pill(0, 0, 0)
	local cx, cy, hx, hy, yaw, z0, z1 = s.Footprint(st)
	w.Block("old", { X = cx, Y = cy, HX = hx + s.ROUTE_MARGIN, HY = hy + s.ROUTE_MARGIN, Yaw = yaw, Z0 = z0, Z1 = math.max(z0, z1 - w.STEP) })
	local outside, centre = Node(200, 0), Node(0, 0)
	check(outside and centre and w.Blocked[centre] and Route(outside, centre) == nil, "men get in: one block over the whole footprint closes the interior to every route")
	w.Unblock("old")

	-- 2. Per standing piece: the interior and the way to it open; a wall's own floors stay closed.
	local base = Links()
	local owner = {}
	local t0 = os.clock()
	local placed, rects, links = Lay(owner, st)
	local cost = os.clock() - t0
	check(#rects == 9 and (placed or 0) > 0, "men get in: a rect per standing piece (" .. #rects .. ")")
	check(#links == 1 and w.BuiltLinks[owner] and #w.BuiltLinks[owner] == 1, "men get in: the pillbox's one door is a link")
	local link = w.BuiltLinks[owner][1]
	local inN, outN = link.InN, link.OutN
	check(inN and outN and w.Linked(w, inN, outN) and w.Linked(w, outN, inN), "men get in: the two door floors are joined both ways")
	check(not w.Blocked[inN] and not w.Blocked[outN] and not w.Blocked[centre], "men get in: the door floors and the middle of the room are open")
	local wallN = Node(-48, 0)
	check(w.Blocked[wallN], "men get in: the floor under the back wall stays closed (" .. tostring(wallN) .. ")")
	local into = Route(outside, centre)
	check(into ~= nil and not Hits(st, into), "men get in: a route runs from outside to the room's middle without touching a piece")
	check(into and Crosses(into, 46, 28), "men get in: that route crosses the door gap")
	local toIn = Route(outside, inN)
	check(toIn ~= nil and toIn[#toIn].x == w.Pos[inN].x, "men get in: a route reaches the floor just inside the door")
	local out = Route(centre, outside)
	check(out ~= nil and Crosses(out, 46, 28), "men get in: and back out the same way")

	-- 3. Opposite: a wall stops a route; going round, or through the door, is the only way.
	local west, east = Node(-200, 0), Node(200, 0)
	local round = Route(west, east)
	check(round ~= nil and not Hits(st, round), "men get in: a route past the pillbox does not run through its walls (" .. (round and #round or 0) .. " steps)")
	check(round and (function() for _, p in ipairs(round) do if math.abs(p.y) > 60 then return true end end end)(), "men get in: it goes round the pillbox, not across it")
	local behind = Node(-96, 0)
	local viaDoor = Route(behind, centre)
	check(viaDoor ~= nil and Crosses(viaDoor, 46, 28) and not Hits(st, viaDoor), "men get in: from behind the back wall the way to the room is round and through the door")
	local thin = Route(Node(-96, 48), Node(-48, 48))
	check(thin == nil or not Hits(st, thin), "men get in: no route steps across a wall between two open floors")


	-- 4. The ladder stands outside the back wall: the foot is reached from outside and the head over the roof.
	local rail = s.Rails(st)[1]
	local head = Node(rail.Head.x, rail.Head.y, rail.Head.z)
	local climb = head and Route(outside, head)
	check(climb ~= nil and climb[#climb].z > 100, "men get in: outside -> ladder -> roof exists")
	local rung = false
	for _, step in ipairs(climb or {}) do if step.kind == w.LADDER then rung = true end end
	check(rung, "men get in: the route to the roof climbs the ladder")

	-- 5. Cost: one state change, no per-tick work.
	local live = { Pos = w.Pos, Adj = w.Adj, Col = w.Col, Cols = w.Cols, Count = w.Count, Spacing = w.Spacing, Kinds = w.Kinds }
	local t1 = os.clock()
	for _ = 1, 20 do w.Adopt(live, "test") end
	print(string.format("  men get in: lay of a pillbox on %d floors: %.2f ms (blocks, door links, rails, two adopts); one adopt of the same graph with this block: %.2f ms",
		w.Count, cost * 1000, (os.clock() - t1) * 50))

	-- 6. A broken piece opens its rect and takes the doors away; the structure going takes everything.
	local broken = Pill(0, 0, 0)
	for i, p in ipairs(broken.Pieces) do if p.Role == "wall" and p.X < 0 then s.Damage(broken, i, 1e9) break end end
	local owner2 = {}
	Lift(owner)
	Lay(owner2, broken)
	local standing = #s.RouteRects(broken, w.STEP)
	check(not s.Done(broken) and standing == 4 and #s.DoorLinks(broken) == 0 and not w.Blocked[wallN], "men get in: a wall broken, only the posts block, no door link, and the wall's floor is open")
	Lift(owner2)
	check(w.BuiltLinks[owner] == nil and next(w.Blocked) == nil, "men get in: given back, nothing blocks and no link is held")
	check(#w.Adj[inN] == 0 and #w.Adj[outN] == 0 and Links() == base, "men get in: the door floors have no links left and every cut link is back (" .. Links() .. " = " .. base .. ")")
	local counted = w.Count
	Lay(owner, st)
	check(w.Count == counted and w.BuiltLinks[owner][1].InN ~= nil, "men get in: laid again, the floors the last one left are used again (" .. w.Count .. " floors, was " .. counted .. ")")
	Lift(owner)
	local straight = Route(west, east)
	local ahead = true
	for i = 2, #(straight or {}) do if straight[i].x < straight[i - 1].x then ahead = false end end
	check(straight ~= nil and ahead and #straight <= 16, "men get in: with the structure gone the way west to east is straight again (" .. #(straight or {}) .. " steps)")

	-- 7. Two structures side by side keep their own floors.
	Fresh(48)
	local near, far = Pill(0, 0, 0), Pill(400, 0, 0)
	local ownA, ownB = {}, {}
	Lay(ownA, near)
	Lay(ownB, far)
	local la, lb = w.BuiltLinks[ownA][1], w.BuiltLinks[ownB][1]
	local inLa, inLb = la.InN, lb.InN
	check(inLa ~= inLb and la.OutN ~= lb.OutN and w.Pos[inLa].x < 100 and w.Pos[inLb].x > 300, "men get in: each structure has its own door floors")
	local inA, inB = Node(0, 0), Node(400, 0)
	check(Route(Node(200, 0), inA) ~= nil and Route(Node(200, 0), inB) ~= nil, "men get in: both rooms are reached")
	Lift(ownA)
	check(Route(Node(200, 0), inB) ~= nil and #w.Adj[inLa] == 0 and #w.Adj[inLb] > 0, "men get in: one structure gone leaves the other's door as it was")
	Lift(ownB)

	-- 8. A coarse lattice has no floor inside: the door's inside floor is the room's floor.
	Fresh(112)
	local lone = Pill(56, 56, 0)
	local ownC = {}
	Lay(ownC, lone)
	local inside = w.BuiltLinks[ownC][1].InN
	local roomFloors = 0
	for n = 1, w.Count do
		local p = w.Pos[n]
		if n ~= inside and n ~= w.BuiltLinks[ownC][1].OutN and math.abs(p.x - 56) < 56 and math.abs(p.y - 56) < 56 and p.z < 50 and not w.Blocked[n] then roomFloors = roomFloors + 1 end
	end
	local far2 = Node(336, 0, 0, 20000)
	check(roomFloors == 0 and inside and far2 and Route(far2, inside) ~= nil and Crosses(Route(far2, inside), 102, 28, 56), "men get in: with no lattice floor in the room the door's inside floor is reachable from outside")
	-- A ladder foot inside the room joins the door's floor.
	local pt = w.Pos[inside]
	local mine = {}
	w.SetBuilt(mine, { { Foot = Vec(pt.x - 20, pt.y + 8, pt.z), Head = Vec(pt.x - 20, pt.y + 8, pt.z + 108), Low = Vec(pt.x - 20, pt.y + 8, pt.z + 4), High = Vec(pt.x - 20, pt.y + 8, pt.z + 112) } })
	local railIn = w.Built[mine][1]
	check(railIn.FootN == inside and w.Linked(w, inside, railIn.HeadN), "men get in: a ladder whose foot is in the room joins the door's inside floor")
	w.SetBuilt(mine, nil)
	Lift(ownC)

	-- 8b. A wall thinner than the lattice: two open floors either side have a link straight through it; it is cut while the
	-- wall stands (and while any other block still holds it), and back when the last goes.
	Fresh(48)
	local left, right = Node(0, 0), Node(48, 0)
	local before = Links()
	check(w.Linked(w, left, right), "men get in: the lattice joins two floors 48 apart")
	w.Block("thin", { X = 24, Y = 0, HX = 6, HY = 40, Yaw = 0, Z0 = 0, Z1 = 100 })
	w.Block("thin2", { X = 24, Y = 0, HX = 8, HY = 30, Yaw = 0, Z0 = 0, Z1 = 100 })
	check(not w.Blocked[left] and not w.Blocked[right] and not w.Linked(w, left, right) and not w.Linked(w, right, left), "men get in: a thin wall between two open floors cuts the link")
	local over = Route(left, right)
	check(over ~= nil and #over > 2, "men get in: the route goes round the thin wall (" .. (over and #over or 0) .. " steps)")
	w.Unblock("thin")
	check(not w.Linked(w, left, right), "men get in: another block over the same link keeps it cut")
	w.Unblock("thin2")
	check(w.Linked(w, left, right) and w.Linked(w, right, left) and Links() == before, "men get in: the last block gone puts the link back (" .. Links() .. " = " .. before .. ")")
	w.Block("thin", { X = 24, Y = 0, HX = 6, HY = 40, Yaw = 0, Z0 = 0, Z1 = 100 })
	w.Adopt(w.Flood(world, { Vec(0, 0, 0) }, 48), "test")
	left, right = Node(0, 0), Node(48, 0)
	check(not w.Linked(w, left, right), "men get in: a graph taken again is cut again")
	w.Adopt(w.Flood(world, { Vec(0, 0, 0) }, 48), "test")
	w.Unblock("thin")
	left, right = Node(0, 0), Node(48, 0)
	check(w.Linked(w, left, right), "men get in: and its cuts are put back on that graph")

	-- 9. Hostile: too many pieces or doors, and numbers that are not numbers, are refused.
	Fresh(48)
	local many = {}
	for i = 1, w.BLOCK_PARTS + 1 do many[i] = { X = i * 10, Y = 0, HX = 2, HY = 2, Yaw = 0, Z0 = 0, Z1 = 10 } end
	check(w.Block("many", many) == nil and w.Blocks.many == nil, "men get in: more rects than the piece cap are refused whole")
	table.remove(many)
	check(w.Block("many", many) ~= nil, "men get in: the cap itself is taken")
	w.Unblock("many")
	local bad = { { X = 0, Y = 0, HX = 2, HY = 2, Yaw = 0, Z0 = 0, Z1 = 10 }, { X = 0 / 0, Y = 0, HX = 2, HY = 2, Yaw = 0, Z0 = 0, Z1 = 10 } }
	check(w.Block("bad", bad) == nil and w.BlockN == 0 and next(w.Blocked) == nil, "men get in: a rect that is not finite refuses the whole list and leaves nothing marked")
	local many2 = {}
	for i = 1, w.BUILT_LINKS_MAX + 5 do many2[i] = { Out = Vec(i, 0, 0), In = Vec(i, 40, 0) } end
	check(w.SetBuiltLinks({}, many2) == w.BUILT_LINKS_MAX, "men get in: no more than " .. w.BUILT_LINKS_MAX .. " door links at once")
	for owner3 in pairs(w.BuiltLinks) do w.SetBuiltLinks(owner3, nil) end
	check(w.SetBuiltLinks({}, { { Out = Vec(0 / 0, 0, 0), In = Vec(0, 0, 0) } }) == 0 and w.SetBuiltLinks({}, { "x" }) == 0 and w.SetBuiltLinks(nil, { { Out = Vec(0, 0, 0), In = Vec(0, 40, 0) } }) == 0,
		"men get in: a link that is not finite points, or has no owner, is refused")
	local greedy = s.New({ Kind = "x", Cost = 1, X = 0, Y = 0, Z = 0, Pieces = { { X = 0, Y = 0, Z = 4, HX = 4, HY = 4, HZ = 4, Stage = 2 } },
		Doors = { { X = 0, Y = 0, W = 56, H = 80 }, { X = 0, Y = 0, W = 56, H = 80 }, { X = 0, Y = 0, W = 56, H = 80 }, { X = 0, Y = 0, W = 56, H = 80 }, { X = 0, Y = 0, W = 56, H = 80 }, { X = 0, Y = 0, W = 56, H = 80 } } })
	s.Work(greedy, 1e9)
	check(#greedy.Doors == s.MAX_DOORS and #s.DoorLinks(greedy) <= s.MAX_DOORS, "men get in: a structure holds at most " .. s.MAX_DOORS .. " doors and so that many links")
	local fat = {}
	for i = 1, s.MAX_PIECES + 20 do fat[i] = { X = i, Y = 0, Z = 4, HX = 2, HY = 2, HZ = 4, Stage = 2 } end
	local heap = s.New({ Kind = "x", Cost = 1, X = 0, Y = 0, Z = 0, Pieces = fat })
	s.Work(heap, 1e9)
	check(#s.RouteRects(heap, 0) <= s.MAX_PIECES and #s.RouteRects(heap, 0) <= w.BLOCK_PARTS, "men get in: a structure's rects never pass the cap the registry takes")

	-- 10. A soldier walks in: the mod's own follower (sv_ways_follow.lua) takes a soldier from outside through the door to
	-- a point inside that is no floor of the lattice, and ends on it (W.GOAL_R, level), not at the nearest floor. The
	-- body is a kinematic stub that cannot cross a piece; the sight sweeps run against the pillbox's pieces.
	local realUtil, realCurTime, realIsValid = util, CurTime, IsValid
	local clock = 0
	CurTime = function() return clock end
	IsValid = function(e) return e ~= nil end
	TW.Yield = TW.Yield or function() end
	vm.__add = function(a, b) return Vec(a.x + b.x, a.y + b.y, a.z + b.z) end
	vm.__mul = function(a, k) return Vec(a.x * k, a.y * k, a.z * k) end
	dofile(root .. "lua/tw/sv_ways_follow.lua")
	Fresh(48)
	local room = Pill(0, 0, 0)
	local ownR = {}
	Lay(ownR, room)
	local function Blocked(a, b) -- a piece within a hull's half width of the line a -> b
		local len = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
		for j = 0, math.max(1, math.ceil(len / 4)) do
			local f = j / math.max(1, math.ceil(len / 4))
			if s.PieceAtPoint(room, a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + 20, 14) then return true end
		end
		return false
	end
	util = { TraceLine = function(t) t.output.Hit = false end,
		TraceHull = function(t) local hit = Blocked(t.start, t.endpos) return { Hit = hit, StartSolid = false } end }
	local function Walker(x, y)
		local me = { pos = Vec(x, y, 0), still = 0, loco = {} }
		function me:GetPos() return self.pos end
		function me:GetForward() return Vec(1, 0, 0) end
		function me:EntIndex() return 1 end
		function me:SelectWeightedSequence() return -1 end
		function me.loco.Approach(_, at)
			local dx, dy = at.x - me.pos.x, at.y - me.pos.y
			local len = math.sqrt(dx * dx + dy * dy)
			if len < 0.01 then return end
			local f = math.min(12, len) / len
			local nxt = Vec(me.pos.x + dx * f, me.pos.y + dy * f, me.pos.z)
			if Blocked(me.pos, nxt) then me.still = me.still + 1 else me.pos, me.still = nxt, 0 end
		end
		function me.loco.IsStuck() return me.still >= 6 end
		function me.loco.ClearStuck() me.still = 0 end
		function me.loco.IsOnGround() return true end
		function me.loco.SetVelocity() end
		function me.loco.FaceTowards() end
		return me
	end
	local function Walk(me, goal, secs)
		local first, result = true, nil
		clock = 0
		while clock < secs do
			clock = clock + 0.1
			result = w.Follow(me, clock, goal, first)
			first = false
			if result == "done" or result == false then break end
		end
		return result
	end
	local function Flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
	local start = Walker(192, 0)
	local inside = Vec(-34, 10, 0)
	local nodeNear = w.Nearest(inside)
	check(nodeNear and Flat(w.Pos[nodeNear], inside) > 30 and w.Routes(start, 0), "men get in: the point inside is no floor of the lattice (" .. tostring(nodeNear and Flat(w.Pos[nodeNear], inside)) .. " u from the nearest)")
	local ended = Walk(start, inside, 60)
	check(ended == "done" and Flat(start.pos, inside) <= 24, "men get in: a soldier from outside walks through the door and ends within 24 u of an inside point that is no floor (" .. tostring(ended) .. ", " .. string.format("%.0f", Flat(start.pos, inside)) .. " u off)")
	check(Flat(start.pos, inside) < Flat(Vec(0, 0, 0), inside), "men get in: and nearer than the floor the route ends on")
	-- Opposite: a point nothing shows a clear way to is not walked at; the soldier is done at the floor the route ends on.
	local sees = w.Sees
	w.Sees = function() return false end
	local hiddenWalk = Walker(192, 0)
	local endedHidden = Walk(hiddenWalk, inside, 60)
	w.Sees = sees
	check(endedHidden == "done" and Flat(hiddenWalk.pos, inside) <= 120 and Flat(hiddenWalk.pos, inside) > 24, "men get in: with no clear way to the point the walk ends on the route's last floor (" .. tostring(endedHidden) .. ", " .. string.format("%.0f", Flat(hiddenWalk.pos, inside)) .. " u off)")
	check(not s.PieceAtPoint(room, start.pos.x, start.pos.y, 20, 0) and not s.PieceAtPoint(room, hiddenWalk.pos.x, hiddenWalk.pos.y, 20, 0), "men get in: neither soldier ends inside a piece")
	util, CurTime, IsValid = realUtil, realCurTime, realIsValid
	Lift(ownR)

	Vector, game, TW.Job, TW.JobRunning, Color, ents = saved.Vector, saved.game, saved.Job, saved.JobRunning, saved.Color, saved.ents
end
