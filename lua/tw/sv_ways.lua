-- Ways: the soldiers' own map of the world, built from its geometry instead of a navmesh. Every floor of every column is
-- found (roofs, storeys, balconies and the ground under them), and floors in neighbouring columns are joined by the
-- moves a person makes: walk, drop off a ledge, mantle up a wall, jump a gap between roofs, climb a ladder. Doors and
-- breakable glass are passed at run time (sv_ways_follow.lua). The build is pure over a World table (Ground, Stand,
-- Clear, Ladder) so it runs headless in tests; W.EngineWorld() is the game's version. Paths: sv_ways_path.lua.

TW = TW or {}
TW.Ways = TW.Ways or { Ready = false, Count = 0, Pos = {}, Adj = {}, Cols = {}, Spacing = 64 }
local W = TW.Ways
local math_floor, math_abs, math_max, math_min = math.floor, math.abs, math.max, math.min

W.WALK, W.DROP, W.MANTLE, W.GAP, W.LADDER = 1, 2, 3, 4, 5
W.KIND = { "walk", "drop", "mantle", "gap", "ladder" }
W.STEP = 20          -- a stair or kerb: walked
W.MANTLE_MAX = 84    -- hands on the edge and up: a wall to about chin height
W.DROP_MAX = 260     -- the highest ledge a soldier drops from on purpose
W.GAP_MAX = 170      -- the widest gap jumped between two floors at about one height
W.GAP_RISE = 28      -- how much higher the far side of a gap may be
W.LADDER_MAX = 480   -- the tallest climb a ladder gives
W.HEAD = 64          -- headroom a floor needs (crouched)
W.MERGE = 24         -- floors closer than this in one column are one floor
W.FLOORS_MAX = 8     -- floors looked for in one column
W.NODES_MAX = 200000 -- a guard, not a budget: the largest map measured holds 137,000 floors (about 70 MB)

--- The floors in column (X, Y) from Top down to Bottom, highest first, each a fresh Vector a soldier can stand on.
--- World.Ground(x, y, top, bottom) finds the first walkable surface going down (nil when none); scanning restarts just
--- under each floor found, so the trace passes through the slab into the room below.
function W.Floors(world, x, y, top, bottom)
	local out, z = {}, top
	for _ = 1, W.FLOORS_MAX do
		if z <= bottom then break end
		local p = world.Ground(x, y, z, bottom)
		if not p then break end
		local last = out[#out]
		if (not last or last.z - p.z >= W.MERGE) and world.Stand(p) then out[#out + 1] = p end
		z = p.z - 2
	end
	return out
end

--- The move from A to neighbouring floor B and the move back (W.WALK ... or nil each). Spacing: the lattice step.
--- Gap links are found separately (W.GapFrom): they skip a column.
function W.Classify(world, a, b, spacing)
	local dz = b.z - a.z
	if math_abs(dz) <= math_max(W.STEP, spacing * 0.9) and world.Walk(a, b) then return W.WALK, W.WALK end
	if dz > 0 then
		if dz <= W.MANTLE_MAX and world.Clear(a, b, true) then return W.MANTLE, W.DROP end
		if dz <= W.LADDER_MAX and world.Ladder(a, b) then return W.LADDER, W.LADDER end
		return nil, nil
	end
	if -dz <= W.MANTLE_MAX and world.Clear(b, a, true) then return W.DROP, W.MANTLE end
	if -dz <= W.LADDER_MAX and world.Ladder(b, a) then return W.LADDER, W.LADDER end
	if -dz <= W.DROP_MAX and world.Clear(b, a, true) then return W.DROP, nil end
	return nil, nil
end

-- Lattice bookkeeping: nodes per column, a column's floors scanned once per height band.
local function ColKey(gx, gy) return (gx + 32768) * 65536 + gy + 32768 end
W.ColKey = ColKey

--- A new, empty graph for Spacing.
function W.NewGraph(spacing)
	return { Spacing = spacing, Pos = {}, Adj = {}, Col = {}, Cols = {}, Count = 0, Kinds = { 0, 0, 0, 0, 0 }, Scans = {} }
end

local function NodeAt(g, gx, gy, z)
	local col = g.Cols[ColKey(gx, gy)]
	if not col then return nil end
	for i = 1, #col do if math_abs(g.Pos[col[i]].z - z) < W.MERGE then return col[i] end end
end
W.NodeAt = NodeAt

local function AddNode(g, gx, gy, p)
	local n = g.Count + 1
	g.Count, g.Pos[n], g.Adj[n], g.Col[n] = n, p, {}, ColKey(gx, gy)
	local key = ColKey(gx, gy)
	local col = g.Cols[key]
	if not col then col = {} g.Cols[key] = col end
	col[#col + 1] = n
	return n
end
W.AddNode = AddNode -- a ladder's platform too small for the lattice (sv_ways_ladders.lua)

--- Adds the one-way link A -> B of Kind (no duplicate).
function W.Link(g, a, b, kind)
	local adj = g.Adj[a]
	for i = 1, #adj, 2 do if adj[i] == b then return end end
	adj[#adj + 1], adj[#adj + 2] = b, kind
	g.Kinds[kind] = g.Kinds[kind] + 1
end

local function ColumnFloors(g, world, gx, gy, z)
	local band = math_floor(z / 256)
	local key = ColKey(gx, gy) * 512 + (band % 512)
	local floors = g.Scans[key]
	if floors then return floors end
	local s = g.Spacing
	floors = W.Floors(world, gx * s, gy * s, band * 256 + 256 + W.LADDER_MAX + W.HEAD, band * 256 - W.DROP_MAX - 8)
	g.Scans[key] = floors
	return floors
end

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

--- Gap jumps from node N (lattice GX, GY) in direction D: over one or more columns with no floor near its height, to the
--- first floor within W.GAP_RISE above or a little below it, when the arc is clear.
function W.GapFrom(g, world, n, gx, gy, d, enqueue)
	local p, s = g.Pos[n], g.Spacing
	local near = ColumnFloors(g, world, gx + d[1], gy + d[2], p.z)
	for _, q in ipairs(near) do if q.z > p.z - W.MANTLE_MAX and q.z < p.z + W.MANTLE_MAX then return end end
	local steps = math_floor(W.GAP_MAX / (s * math.sqrt(d[1] * d[1] + d[2] * d[2])))
	for k = 2, steps do
		local cx, cy = gx + d[1] * k, gy + d[2] * k
		for _, q in ipairs(ColumnFloors(g, world, cx, cy, p.z)) do
			local dz = q.z - p.z
			if dz <= W.GAP_RISE and dz >= -W.MANTLE_MAX and world.Clear(p, q, true) then
				local m = NodeAt(g, cx, cy, q.z)
				if not m then
					if g.Count >= W.NODES_MAX then return end
					m = AddNode(g, cx, cy, q)
					enqueue(m, cx, cy)
				end
				W.Link(g, n, m, W.GAP)
				if math_abs(dz) <= W.GAP_RISE then W.Link(g, m, n, W.GAP) end
				return
			end
		end
	end
end

--- Grows the graph from Seeds (positions) over World with lattice Spacing; Yield (optional) runs once per node expanded.
--- Returns the graph.
function W.Flood(world, seeds, spacing, yield)
	local g = W.NewGraph(spacing)
	local qx, qy, head = {}, {}, 1
	local function Enqueue(n, gx, gy) qx[n], qy[n] = gx, gy end
	for _, seed in ipairs(seeds) do
		local gx, gy = math_floor(seed.x / spacing + 0.5), math_floor(seed.y / spacing + 0.5)
		local best
		for _, f in ipairs(ColumnFloors(g, world, gx, gy, seed.z)) do
			if f.z <= seed.z + 48 and (not best or f.z > best.z) then best = f end
		end
		if best and not NodeAt(g, gx, gy, best.z) and g.Count < W.NODES_MAX then Enqueue(AddNode(g, gx, gy, best), gx, gy) end
	end
	while head <= g.Count do
		local n, gx, gy = head, qx[head], qy[head]
		local p = g.Pos[n]
		for _, d in ipairs(DIRS) do
			local nx, ny = gx + d[1], gy + d[2]
			for _, q in ipairs(ColumnFloors(g, world, nx, ny, p.z)) do
				local dz = q.z - p.z
				if dz <= W.LADDER_MAX and dz >= -W.LADDER_MAX then
					local m = NodeAt(g, nx, ny, q.z)
					if not (m and (W.Linked(g, n, m) or W.Linked(g, m, n))) then
						local fwd, back = W.Classify(world, p, q, spacing)
						if fwd or back then
							if not m then
								if g.Count >= W.NODES_MAX then break end
								m = AddNode(g, nx, ny, q)
								Enqueue(m, nx, ny)
							end
							if fwd then W.Link(g, n, m, fwd) end
							if back then W.Link(g, m, n, back) end
						end
					end
				end
			end
			if d[1] == 0 or d[2] == 0 then W.GapFrom(g, world, n, gx, gy, d, Enqueue) end
		end
		head = head + 1
		if yield then yield() end
	end
	g.Scans = nil
	return g
end

--- True when A links to B.
function W.Linked(g, a, b)
	local adj = g.Adj[a]
	for i = 1, #adj, 2 do if adj[i] == b then return true end end
	return false
end

--- Lattice spacing for a map whose ground spans HalfExtent u from its centre: fine on small maps, coarser on huge ones.
function W.SpacingFor(halfExtent)
	return math_max(48, math_min(112, math_floor((halfExtent or 4000) / 90)))
end

-- Blocks (structures taking floors out of the routes) are in sv_ways_block.lua.

-- The game's world ------------------------------------------------------------------------------------------------------

local HULL_MINS, HULL_MAXS = Vector(-13, -13, 0), Vector(13, 13, 40)  -- a soldier's body above his knees
local STAND_MAXS = Vector(13, 13, W.HEAD - W.STEP - 2)
local TrOut = {}
local Tr = { output = TrOut, mins = HULL_MINS, maxs = HULL_MAXS, mask = MASK_NPCSOLID_BRUSHONLY }

--- Brush entities a soldier passes at run time: doors he opens, glass he breaks.
function W.Passable(class)
	local c = string.sub(class, 1, 9)
	return c == "func_door" or c == "prop_door" or c == "func_brea"
end
local function Filter(e) return not W.Passable(e:GetClass()) end

local function Hull(from, to, maxs)
	Tr.start, Tr.endpos, Tr.maxs, Tr.filter = from, to, maxs or HULL_MAXS, Filter
	util.TraceHull(Tr)
	return not TrOut.Hit and not TrOut.StartSolid
end

--- The engine-backed World for W.Flood.
function W.EngineWorld()
	local up = Vector(0, 0, W.STEP + 2)
	local world = {}
	function world.Ground(x, y, top, bottom) return TW.Nav.GridGround(x, y, top, bottom) end
	--- Stand: the body fits over P. It is tested from a step up, as a walk is: lower, its uphill edge is in the ground on
	--- any slope over about 9 degrees, and hillsides were left off the map.
	function world.Stand(p) local s = p + up return Hull(s, s, STAND_MAXS) end
	--- Walk: the stepped body sweeps from A to B, and the ground between has no hole.
	function world.Walk(a, b)
		if not Hull(a + up, b + up) then return false end
		local mid = TW.Nav.GridGround((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, math_max(a.z, b.z) + W.STEP + 4, math_min(a.z, b.z) - W.STEP * 2)
		return mid ~= nil
	end
	--- Clear(low, high): up from the low floor to the high one's level, then across onto it.
	function world.Clear(a, b)
		local top = Vector(a.x, a.y, b.z + 4)
		return Hull(a + Vector(0, 0, 4), top) and Hull(top, b + Vector(0, 0, 4))
	end
	--- Ladder(low, high): a ladder surface stands between the low floor and the column of the high one.
	function world.Ladder(a, b)
		local dir = Vector(b.x - a.x, b.y - a.y, 0)
		dir:Normalize()
		for _, h in ipairs({ 40, 96 }) do
			local s = Vector(a.x, a.y, a.z + h)
			local t = util.TraceLine({ start = s, endpos = s + dir * (W.Spacing + 32), mask = CONTENTS_LADDER })
			if t.Hit then return Hull(Vector(t.HitPos.x - dir.x * 16, t.HitPos.y - dir.y * 16, b.z + 4), b + Vector(0, 0, 4)) end
		end
		return false
	end
	return world
end
