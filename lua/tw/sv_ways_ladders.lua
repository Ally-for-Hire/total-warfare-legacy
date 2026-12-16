-- The map's own ladders. The flood (sv_ways.lua) finds a ladder only between neighbouring columns, so a ladder leaning up
-- a bunker or a tall tower never joined its roof to the ground (gm_marsh: soldiers could drop off, never climb up). The
-- map file names every ladder (info_ladder: a box; func_useableladder: two points). Each gives a foot floor, a head floor
-- and the rail a man's body follows between them. The map text is read once per graph, never in a frame path.

TW = TW or {}
TW.Ways = TW.Ways or {}
local W = TW.Ways
local Vector, math, tonumber, ipairs = Vector, math, tonumber, ipairs

W.RAILS_MAX = 64
local OUT, STANDOFF, NEAR_Z, HUNG = 24, 20, 48, 96 -- HUNG: a ladder may start this far over its ground; -- floors looked for beyond a face; how far off the rungs a body climbs

local function Num(v) v = tonumber(v) if v and v == v and v > -65536 and v < 65536 then return v end end
local function Point(text)
	local x, y, z = string.match(text or "", "^%s*(%S+)%s+(%S+)%s+(%S+)")
	x, y, z = Num(x), Num(y), Num(z)
	if x and y and z then return { x, y, z } end
end

--- The ladders of a map's entity text: { { Min = {x,y,z}, Max = {x,y,z} } or { P0, P1 } }, at most RAILS_MAX.
function W.ParseLadders(text)
	local out = {}
	for block in string.gmatch(text or "", "{(.-)}") do
		if #out >= W.RAILS_MAX then break end
		local keys = {}
		for k, v in string.gmatch(block, '"([^"]*)"%s*"([^"]*)"') do keys[k] = v end
		if keys.classname == "info_ladder" then
			local min = { Num(keys["mins.x"]), Num(keys["mins.y"]), Num(keys["mins.z"]) }
			local max = { Num(keys["maxs.x"]), Num(keys["maxs.y"]), Num(keys["maxs.z"]) }
			if min[1] and min[2] and min[3] and max[1] and max[2] and max[3] and max[3] - min[3] >= 48 then out[#out + 1] = { Min = min, Max = max } end
		elseif keys.classname == "func_useableladder" then
			local a, b = Point(keys.point0), Point(keys.point1)
			if a and b and math.abs(a[3] - b[3]) >= 48 then
				if a[3] > b[3] then a, b = b, a end
				out[#out + 1] = { P0 = a, P1 = b }
			end
		end
	end
	return out
end

-- The floor at (x, y) within NEAR_Z of z (Down: further below).
local function Floor(ground, x, y, z, down) return ground(x, y, z + NEAR_Z, z - (down or NEAR_Z)) end

--- Where a ladder starts and ends. Ground(x, y, top, bottom) -> a point or nil (Nav.GridGround). Returns { Foot, Head (floors), Low, High (the
--- rail's ends, a body's width off the rungs) } or nil when no floor meets it.
function W.LadderRail(ladder, ground)
	local foot, head, low, high
	if ladder.P0 then
		local a, b = ladder.P0, ladder.P1
		local dx, dy = a[1] - b[1], a[2] - b[2]
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 1 then dx, dy, len = 1, 0, 1 end
		local ox, oy = dx / len, dy / len
		foot = Floor(ground, a[1] + ox * OUT, a[2] + oy * OUT, a[3], HUNG) or Floor(ground, a[1], a[2], a[3], HUNG)
		head = Floor(ground, b[1] - ox * OUT, b[2] - oy * OUT, b[3]) or Floor(ground, b[1], b[2], b[3])
		if not (foot and head) then return nil end
		low, high = Vector(a[1], a[2], foot.z + 4), Vector(b[1], b[2], head.z + 4)
	else
		local min, max = ladder.Min, ladder.Max
		local cx, cy = (min[1] + max[1]) * 0.5, (min[2] + max[2]) * 0.5
		-- Faces along the longer side first: a leaning ladder runs that way, foot at one end and head at the other.
		local x = { { 1, 0, max[1], cy }, { -1, 0, min[1], cy } }
		local y = { { 0, 1, cx, max[2] }, { 0, -1, cx, min[2] } }
		local first, second = x, y
		if max[2] - min[2] > max[1] - min[1] then first, second = y, x end
		for _, pair in ipairs({ first, second }) do
			for i = 1, 2 do
				local top, bottom = pair[i], pair[3 - i]
				local h = Floor(ground, top[3] + top[1] * OUT, top[4] + top[2] * OUT, max[3])
				-- the foot is on the far end; a straight ladder up a wall can have it on the same side
				local f = h and Floor(ground, bottom[3] + bottom[1] * OUT, bottom[4] + bottom[2] * OUT, min[3], HUNG)
				local face = bottom
				if h and not f then f, face = Floor(ground, top[3] - top[1] * OUT, top[4] - top[2] * OUT, min[3], HUNG), top end
				if h and f then
					local ox, oy = bottom[1], bottom[2]
					foot, head = f, h
					low = Vector(face[3] + ox * STANDOFF, face[4] + oy * STANDOFF, f.z + 4)
					high = Vector(top[3] + ox * STANDOFF, top[4] + oy * STANDOFF, h.z + 4)
					break
				end
			end
			if foot then break end
		end
		if not foot then return nil end
	end
	if head.z - foot.z < 48 then return nil end
	return { Foot = foot, Head = head, Low = low, High = high }
end

W.BUILT_MAX = 128 -- rails the works of a war may hold at once
W.Built = W.Built or {} -- [owner] = its rails: ladders built into the world (a structure's ladder piece), alongside the map's

-- Every rail laid by the works, in no order.
local function BuiltRails()
	local out = {}
	for _, list in pairs(W.Built) do for _, rail in ipairs(list) do out[#out + 1] = rail end end
	return out
end

--- Every rail of this map (cached until the map changes) and every rail built into it.
function W.MapRails()
	local mapRails = W.MapOnlyRails()
	local built = BuiltRails()
	if #built == 0 then return mapRails end
	local all = {}
	for _, rail in ipairs(mapRails) do all[#all + 1] = rail end
	for _, rail in ipairs(built) do all[#all + 1] = rail end
	return all
end

--- The map file's own rails (cached until the map changes).
function W.MapOnlyRails()
	if W.Rails and W.RailsMap == game.GetMap() then return W.Rails end
	local text = TW.Lifts and TW.Lifts.EntityText and TW.Lifts.EntityText()
	local rails = {}
	for _, ladder in ipairs(W.ParseLadders(text)) do
		local rail = W.LadderRail(ladder, TW.Nav.GridGround)
		if rail then rails[#rails + 1] = rail end
	end
	W.Rails, W.RailsMap = rails, game.GetMap()
	return rails
end

-- The open floor of graph G nearest P: within a column and a step of its height.
local function NodeNear(g, p)
	local s = g.Spacing
	local gx, gy = math.floor(p.x / s + 0.5), math.floor(p.y / s + 0.5)
	local best, bestD
	for dx = -1, 1 do
		for dy = -1, 1 do
			for _, n in ipairs(g.Cols[W.ColKey(gx + dx, gy + dy)] or {}) do
				local q = g.Pos[n]
				if math.abs(q.z - p.z) <= 40 then
					local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2
					if (not bestD or d < bestD) and not (W.SpareG == g.Pos and W.Spare[n]) and not (W.PointBlocked and W.PointBlocked(q)) then best, bestD = n, d end
				end
			end
		end
	end
	return best
end

-- A new floor of graph G at P: a floor left by a taken-away work (the set W.Spare) moved here, else a fresh one. Nil at the node cap.
local function NewNode(g, p)
	local s = g.Spacing
	local gx, gy = math.floor(p.x / s + 0.5), math.floor(p.y / s + 0.5)
	local spare = W.Spare
	while W.SpareG == g.Pos and next(spare) do
		local n = next(spare)
		spare[n] = nil
		if g.Adj[n] and #g.Adj[n] == 0 then
			local old = g.Cols[g.Col[n]]
			for i = #old, 1, -1 do if old[i] == n then table.remove(old, i) end end
			local key = W.ColKey(gx, gy)
			g.Pos[n], g.Col[n] = p, key
			g.Cols[key] = g.Cols[key] or {}
			table.insert(g.Cols[key], n)
			return n
		end
	end
	if g.Count >= (W.NODES_MAX or 30000) or not W.AddNode then return nil end
	return W.AddNode(g, gx, gy, p)
end

-- Remembers floor N of the live graph as free to use again (it has no links).
local function Spare(n)
	if W.SpareG ~= W.Pos then W.Spare, W.SpareG = {}, W.Pos end
	W.Spare[n] = true
end

-- Takes every link A -> B of Kind out of the live graph.
local function Drop(a, b, kind)
	local adj = W.Adj[a]
	for i = #adj - 1, 1, -2 do
		if adj[i] == b and adj[i + 1] == kind then
			table.remove(adj, i + 1)
			table.remove(adj, i)
			W.Kinds[kind] = math.max(0, W.Kinds[kind] - 1)
		end
	end
end

-- The floor of a joined door (W.JoinDoors) of graph G nearest P within DOOR_NEAR and a step's height, with a clear way to it.
local DOOR_NEAR = 72
local function DoorNear(g, p)
	local best, bestD
	for _, list in pairs(W.BuiltLinks or {}) do
		for _, link in ipairs(list) do
			for _, pair in ipairs({ { link.OutN, link.Out }, { link.InN, link.In } }) do
				local n, q = pair[1], pair[2]
				if n and g.Pos[n] == q and math.abs(q.z - p.z) <= 40 then
					local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2
					if d <= DOOR_NEAR * DOOR_NEAR and (not bestD or d < bestD) and not (W.SegmentBlocked and W.SegmentBlocked(p, q)) then best, bestD = n, d end
				end
			end
		end
	end
	return best
end

--- Joins the floors at each rail's ends of graph G, up and down. Returns how many rails joined and how many found no
--- floor of G at one end.
function W.JoinLadders(g, rails)
	local joined, missed = 0, 0
	local order = {}
	for i = 1, #rails do order[i] = rails[i] end
	table.sort(order, function(p, q) return p.Foot.z < q.Foot.z end) -- a tower's stages from the ground up
	for _, rail in ipairs(order) do
		local a, b = NodeNear(g, rail.Foot) or DoorNear(g, rail.Foot), NodeNear(g, rail.Head)
		rail.HeadAdded, rail.G = nil, g.Pos
		if a and not b then
			b = NewNode(g, rail.Head)
			rail.HeadAdded = b ~= nil
		end
		if a and b and a ~= b then
			if not W.Linked(g, a, b) then W.Link(g, a, b, W.LADDER) end
			if not W.Linked(g, b, a) then W.Link(g, b, a, W.LADDER) end
			rail.FootNode, rail.HeadNode, rail.FootN, rail.HeadN = g.Pos[a], g.Pos[b], a, b
			joined = joined + 1
		else
			rail.FootNode, rail.HeadNode, rail.FootN, rail.HeadN = nil, nil, nil, nil
			missed = missed + 1
		end
	end
	return joined, missed
end

--- The rail a route's ladder step to To climbs, for a man at Pos: the rail, and true when he goes up it.
function W.RailFor(to, pos)
	local all = {}
	for _, rail in ipairs(W.Rails or {}) do all[#all + 1] = rail end
	for _, rail in ipairs(BuiltRails()) do all[#all + 1] = rail end
	for _, rail in ipairs(all) do
		local f, h = rail.FootNode, rail.HeadNode
		if f then
			if (h.x - to.x) ^ 2 + (h.y - to.y) ^ 2 + (h.z - to.z) ^ 2 < 64 and pos.z < to.z - 40 then return rail, true end
			if (f.x - to.x) ^ 2 + (f.y - to.y) ^ 2 + (f.z - to.z) ^ 2 < 64 and pos.z > to.z + 40 then return rail, false end
		end
	end
end

--- The climb of a rail from Pos to the floor at To: a path walked at Speed u/s, as { Path, Lens, Total, T0, Speed }.
function W.RailClimb(rail, up, pos, to, now, speed)
	local first, second = rail.Low, rail.High
	if not up then first, second = rail.High, rail.Low end
	local path = { pos, first, second, Vector(to.x, to.y, to.z + 4) }
	local lens, total = {}, 0
	for i = 1, #path - 1 do
		lens[i] = math.max(1, path[i]:Distance(path[i + 1]))
		total = total + lens[i]
	end
	return { Path = path, Lens = lens, Total = total, T0 = now, Speed = speed, To = path[4] }
end

--- Where the body is on a rail climb at Now, and true when it has arrived.
function W.RailAt(c, now)
	local gone = (now - c.T0) * c.Speed
	for i = 1, #c.Lens do
		if gone < c.Lens[i] then
			local a, b, f = c.Path[i], c.Path[i + 1], gone / c.Lens[i]
			return Vector(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f), false
		end
		gone = gone - c.Lens[i]
	end
	return c.To, true
end

-- Built rails: a ladder a work carries (TW.Structure.Rails) is a rail like the map's. SetBuilt lays or takes away one
-- owner's rails; a laid rail is joined to the live floors by a job (W.DrainBuilt), and a graph built later takes it in
-- through MapRails. A taken-away rail loses its links at once.
W.BuiltQueue = W.BuiltQueue or {}

local function Finite(v) return type(v) == "number" and v == v and v > -65536 and v < 65536 end
local function Point(p) return p ~= nil and Finite(p.x) and Finite(p.y) and Finite(p.z) end

--- Takes Owner's rails away (Rails nil) or sets them (a list of { Foot, Head, Low, High } Vectors, at most BUILT_MAX in all).
--- Returns how many rails Owner now holds.
function W.SetBuilt(owner, rails)
	if owner == nil then return 0 end
	local old = W.Built[owner] or {}
	W.Built[owner] = nil
	for _, rail in ipairs(old) do W.Unjoin(rail) end
	local held = 0
	for _, list in pairs(W.Built) do held = held + #list end
	local kept = {}
	for _, rail in ipairs(type(rails) == "table" and rails or {}) do
		if held + #kept < W.BUILT_MAX and type(rail) == "table" and Point(rail.Foot) and Point(rail.Head) and Point(rail.Low) and Point(rail.High)
			and rail.Head.z - rail.Foot.z >= 48 then
			kept[#kept + 1] = rail
		end
	end
	if #kept == 0 then return 0 end
	W.Built[owner] = kept
	if W.Ready and TW.Job then
		for _, rail in ipairs(kept) do W.BuiltQueue[#W.BuiltQueue + 1] = rail end
		if not (TW.JobRunning and TW.JobRunning("ways_built")) then TW.Job("ways_built", W.DrainBuilt) end
	end
	return #kept
end

--- Gives a rail's floors back their links (and forgets its nodes). Safe on a rail that never joined.
function W.Unjoin(rail)
	local a, b, added, same = rail.FootN, rail.HeadN, rail.HeadAdded, rail.G == W.Pos
	rail.FootN, rail.HeadN, rail.FootNode, rail.HeadNode, rail.HeadAdded, rail.G = nil, nil, nil, nil, nil, nil
	if not (a and b and W.Adj) then return end
	for _, other in ipairs(BuiltRails()) do -- links another rail over the same two floors still needs stay
		if (other.FootN == a and other.HeadN == b) or (other.FootN == b and other.HeadN == a) then return end
	end
	Drop(a, b, W.LADDER)
	Drop(b, a, W.LADDER)
	if added and same and #W.Adj[b] == 0 then Spare(b) end -- a head floor the rail made is free again
	W.Cache, W.CacheN = {}, 0
end

-- Door links: the two floors of a door gap of a finished structure (TW.Structure.DoorLinks), { Out, In } points. Each is a
-- floor of its own, joined to the other and to the open floors near it, so a route can run through the gap; the walls round
-- it keep blocking (sv_ways_block.lua). Laid and taken away like rails: queued while the graph is ready, joined by one job.
W.BUILT_LINKS_MAX = 32
W.BuiltLinks, W.Spare = W.BuiltLinks or {}, W.Spare or {}

--- Takes Owner's door links away (Links nil) or sets them (a list of { Out, In } Vectors, at most BUILT_LINKS_MAX in all).
--- Returns how many links Owner now holds.
function W.SetBuiltLinks(owner, links)
	if owner == nil then return 0 end
	for _, link in ipairs(W.BuiltLinks[owner] or {}) do W.UnjoinLink(link) end
	W.BuiltLinks[owner] = nil
	local held = 0
	for _, list in pairs(W.BuiltLinks) do held = held + #list end
	local kept = {}
	for _, link in ipairs(type(links) == "table" and links or {}) do
		if held + #kept < W.BUILT_LINKS_MAX and type(link) == "table" and Point(link.Out) and Point(link.In) then
			kept[#kept + 1] = { Out = link.Out, In = link.In, Link = true }
		end
	end
	if #kept == 0 then return 0 end
	W.BuiltLinks[owner] = kept
	if W.Ready and TW.Job then
		for _, link in ipairs(kept) do W.BuiltQueue[#W.BuiltQueue + 1] = link end
		if not (TW.JobRunning and TW.JobRunning("ways_built")) then TW.Job("ways_built", W.DrainBuilt) end
	end
	return #kept
end

--- Takes a door link's floors out of the routes: its links go and its floors are free to use again.
function W.UnjoinLink(link)
	local joins, same = link.Joins, link.G == W.Pos
	local out, into = link.OutN, link.InN
	link.OutN, link.InN, link.Joins, link.G = nil, nil, nil, nil
	if not (joins and same and W.Adj) then return end
	for _, pair in ipairs(joins) do
		Drop(pair[1], pair[2], W.WALK)
		Drop(pair[2], pair[1], W.WALK)
	end
	for _, n in ipairs({ out, into }) do if #W.Adj[n] == 0 then Spare(n) end end
	W.Cache, W.CacheN = {}, 0
end

local NEIGHBOURS = 3
-- The open floors of graph G nearest P (not door floors) that a man can walk to from it: level enough, not in a block, not
-- through one.
local function OpenNear(g, p, isDoor)
	local s = g.Spacing
	local reach, found = math.max(64, s * 1.5), {}
	local cols = math.ceil(reach / s)
	local gx, gy = math.floor(p.x / s + 0.5), math.floor(p.y / s + 0.5)
	for dx = -cols, cols do
		for dy = -cols, cols do
			for _, n in ipairs(g.Cols[W.ColKey(gx + dx, gy + dy)] or {}) do
				local q = g.Pos[n]
				local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2
				if not isDoor[n] and not (W.SpareG == g.Pos and W.Spare[n]) and math.abs(q.z - p.z) <= 40 and d <= reach * reach and not (W.PointBlocked and W.PointBlocked(q))
					and not (W.SegmentBlocked and W.SegmentBlocked(p, q)) then
					found[#found + 1] = { n, d }
				end
			end
		end
	end
	table.sort(found, function(x, y) return x[2] < y[2] end)
	return found
end

--- Joins every door link not yet in graph G: its two floors, each other, and up to three open floors beside each. Returns
--- how many links joined.
function W.JoinDoors(g)
	local isDoor, todo, joined = {}, {}, 0
	for _, list in pairs(W.BuiltLinks) do
		for _, link in ipairs(list) do
			if link.OutN and g.Pos[link.OutN] == link.Out then isDoor[link.OutN], isDoor[link.InN] = true, true else todo[#todo + 1] = link end
		end
	end
	for _, link in ipairs(todo) do
		link.OutN, link.InN, link.Joins, link.G = nil, nil, nil, nil
		local out, into = NewNode(g, link.Out), nil
		if out then into = NewNode(g, link.In) end
		if out and not into then Spare(out) end
		if out and into then
			isDoor[out], isDoor[into] = true, true
			local joins = { { out, into } }
			local outside = OpenNear(g, link.Out, isDoor)
			for i = 1, math.min(NEIGHBOURS, #outside) do joins[#joins + 1] = { out, outside[i][1] } end
			for i, near in ipairs(OpenNear(g, link.In, isDoor)) do
				if i <= NEIGHBOURS then joins[#joins + 1] = { into, near[1] } end
			end
			if #outside > 0 then
				for _, pair in ipairs(joins) do
					W.Link(g, pair[1], pair[2], W.WALK)
					W.Link(g, pair[2], pair[1], W.WALK)
				end
				link.OutN, link.InN, link.Joins, link.G = out, into, joins, g.Pos
				joined = joined + 1
			else
				isDoor[out], isDoor[into] = nil, nil
				Spare(out)
				Spare(into)
			end
		end
	end
	return joined
end

--- After the live graph is replaced (W.Reblock): the works laid before it are joined to it again, by a job.
function W.GraphReplaced()
	if W.BuiltGen == W.Gen or not (W.Ready and TW.Job) then return end
	local queue = W.BuiltQueue
	for _, list in pairs(W.BuiltLinks) do
		for _, link in ipairs(list) do if link.G ~= W.Pos then queue[#queue + 1] = link end end
	end
	for _, rail in ipairs(BuiltRails()) do if not rail.FootNode then queue[#queue + 1] = rail end end
	if #queue > 0 and not (TW.JobRunning and TW.JobRunning("ways_built")) then TW.Job("ways_built", W.DrainBuilt) end
end

--- The job that joins the queued built rails and door links to the live floors, then adopts the graph again so the routes
--- see the links.
function W.DrainBuilt()
	while #W.BuiltQueue > 0 and W.Ready do
		local queue, rails = W.BuiltQueue, {}
		W.BuiltQueue = {}
		for _, item in ipairs(queue) do if not item.Link then rails[#rails + 1] = item end end
		local live = { Pos = W.Pos, Adj = W.Adj, Col = W.Col, Cols = W.Cols, Count = W.Count, Spacing = W.Spacing, Kinds = W.Kinds }
		local doors = W.JoinDoors(live) -- first: a ladder foot in a room joins the room's door floor
		local joined = W.JoinLadders(live, rails)
		if joined + doors > 0 then
			W.BuiltGen = (W.Gen or 0) + 1
			W.Adopt(live, W.Source)
		end
	end
end
