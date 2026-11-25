-- PB vehicle lanes (dev/docs/VNAV.md): a vehicle-only navigation lattice. The NPC navmesh is sized for people, so wide
-- hulls were routed into gaps they could not pass. Lanes are built by sweeping vehicle-sized hulls, cached per map,
-- and corrected by experience: edges vehicles drove cleanly become proven, wedges count against an edge until it is
-- dropped. Routing prefers proven, roomy ground and pays for exposure to known enemies.
--
-- Layout (compact, no per-node tables): columns of Step units from (X0, Y0), W x H, column c = Y * W + X + 1. A column
-- holds up to MAX_LAYERS floors (a road, the bridge deck above it, the levels of a ramp), each one node:
--   Start  [c] = first node of column c; its nodes are Start[c] .. Start[c + 1] - 1, lowest floor first
--   Col    [i] = column of node i (derived from Start)
--   Z      [i] = ground height of node i
--   Cl     string, byte i = clearance class 1..4 of node i (largest RADII hull that fits there)
--   E      string, byte (i - 1) * 8 + d = class of the edge from node i in direction d (0 = no edge)
--   L      string, byte (i - 1) * 8 + d = which floor (1-based) of the neighbouring column that edge reaches
--   Trust  [edge key] = proven (+) / failed (-) count; key = node * 8 + direction, from the node whose direction is 1..4
-- Edges are symmetric: the node an edge reaches has the reverse edge back to it.

PB.VNav = PB.VNav or { Ready = false, Trust = {}, Stats = { Searches = 0, Fails = 0, Fallbacks = 0, Iter = 0 } }
local VN = PB.VNav
if not PB.Graph then include("pb/sv_graph.lua") end -- a Lua refresh can load this before the graph helpers
local math_floor, math_abs, math_max, math_min, math_sqrt = math.floor, math.abs, math.max, math.min, math.sqrt
local string_byte, SysTime, Vector = string.byte, SysTime, Vector

local VERSION = 7 -- 2: water cells are not drivable; 3: floors per column; 4: grid seeds under a void roof (STATE 230); 5: dry hull rings (STATE 232); 6: rings sample below the floor too (STATE 235); 7: ... at the ring point's own ground (STATE 237)
local BASE_STEP, MAX_CELLS, MAX_LAYERS, MAX_NODES = 160, 90000, 6, 150000
local SAME_FLOOR, NEAR_FLOOR = 48, 60 -- grounds this close are one floor; a hint this close to a floor is not traced
VN.RADII = { 72, 120, 168, 216 }      -- clearance classes: hull half-size in units
local RADII = VN.RADII
local DX = { 1, 1, 0, -1, -1, -1, 0, 1 }
local DY = { 0, 1, 1, 1, 0, -1, -1, -1 }
local DLEN = { 1, 1.4142, 1, 1.4142, 1, 1.4142, 1, 1.4142 }
local function Opp(d) return (d + 3) % 8 + 1 end
local UNKNOWN_K, TIGHT_K, FAIL_K, STEEP_K, DROP_AT = 0.35, 0.25, 1.5, 2, -3
local TRUST_MAX, TRUST_MIN = 10, -6

local Yield = function() PB.Sched.Yield() end

--- Clearance class a vehicle of half-width HalfW needs (1..4); nil when it is wider than every class.
function VN.NeedClass(halfW)
	for k, r in ipairs(RADII) do if r >= halfW then return k end end
	return nil
end

-- Node helpers -------------------------------------------------------------------------------------------------------

local function CellXY(x, y) return math_floor(x / VN.Step) - VN.X0, math_floor(y / VN.Step) - VN.Y0 end
local function ColIndex(cx, cy)
	if cx < 0 or cy < 0 or cx >= VN.W or cy >= VN.H then return nil end
	return cy * VN.W + cx + 1
end
local function Center(i)
	local column = VN.Col[i]
	local cx, cy = (column - 1) % VN.W, math_floor((column - 1) / VN.W)
	return (cx + VN.X0 + 0.5) * VN.Step, (cy + VN.Y0 + 0.5) * VN.Step
end
local function EdgeClass(i, d) return string_byte(VN.E, (i - 1) * 8 + d) or 0 end
local function Neighbor(i, d)
	local floorNo = string_byte(VN.L, (i - 1) * 8 + d) or 0
	if floorNo == 0 then return nil end
	local firstNode = VN.Start[VN.Col[i] + VN.Off[d]]
	return firstNode and firstNode + floorNo - 1
end
local function EdgeKey(i, d)
	if d <= 4 then return i * 8 + d end
	local j = Neighbor(i, d)
	return j and j * 8 + Opp(d)
end
--- The floor of column C under height Z: the highest floor at or a little above Z, else the lowest one over it.
local function Floor(c, height)
	local starts = VN.Start
	local best, bestS
	for i = starts[c], starts[c + 1] - 1 do
		local dz = height - VN.Z[i]
		local score = dz >= -64 and dz or 1000 - dz
		if not bestS or score < bestS then best, bestS = i, score end
	end
	return best
end
--- The node under a position (its column's floor under Z), or nil off the lattice.
local function NodeAt(x, y, z)
	local cx, cy = CellXY(x, y)
	local c = ColIndex(cx, cy)
	return c and Floor(c, z)
end
VN.EdgeKey, VN.Neighbor, VN.EdgeClass, VN.NodeAt = EdgeKey, Neighbor, EdgeClass, NodeAt

--- Installs a lattice (from a build, the cache, or a test): Step, X0, Y0, W, H, Start, Z, Cl, E, L.
function VN.FromArrays(arrays)
	VN.Step, VN.X0, VN.Y0, VN.W, VN.H = arrays.Step, arrays.X0, arrays.Y0, arrays.W, arrays.H
	VN.Start, VN.Z, VN.Cl, VN.E, VN.L = arrays.Start, arrays.Z, arrays.Cl, arrays.E, arrays.L
	local col = {}
	for column = 1, arrays.W * arrays.H do
		for i = arrays.Start[column], arrays.Start[column + 1] - 1 do col[i] = column end
	end
	VN.Col, VN.N, VN.RoomyCache = col, #arrays.Z, nil
	VN.Off = {}
	for d = 1, 8 do VN.Off[d] = DX[d] + DY[d] * arrays.W end
	VN.Built, VN.Layout = arrays.Built, VERSION
	VN.Gen = (VN.Gen or 0) + 1
	VN.Ready = true
end

--- Nearest drivable node to Pos for class Need: in Pos's own column, else the closest within Rings, at a height near
--- Pos (the floor under Pos first when a column has several).
function VN.Nearest(pos, need, rings)
	if not VN.Ready or not PB.Nav.InWorld(pos) then return nil end
	local cx, cy = CellXY(pos.x, pos.y)
	local starts, heights = VN.Start, VN.Z
	local best, bestScore
	for ring = 0, rings or 3 do
		for ox = -ring, ring do
			for oy = -ring, ring do
				if math_max(math_abs(ox), math_abs(oy)) == ring then
					local column = ColIndex(cx + ox, cy + oy)
					if column then
						for i = starts[column], starts[column + 1] - 1 do
							local dz = pos.z - heights[i]
							if math_abs(dz) < 220 and (string_byte(VN.Cl, i) or 0) >= need then
								local score = (ox * ox + oy * oy) * 1000 + (dz >= -64 and dz or 1000 - dz)
								if not bestScore or score < bestScore then best, bestScore = i, score end
							end
						end
					end
				end
			end
		end
		if best then return best end
	end
end

-- Building (time-sliced job) -----------------------------------------------------------------------------------------

local GTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Mins, Maxs = {}, {}
for K, radius in ipairs(RADII) do Mins[K], Maxs[K] = Vector(-radius, -radius, 0), Vector(radius, radius, 64) end
local TA, TB = Vector(), Vector()
local Traces = 0
local function Counted() Traces = Traces + 1 if Traces % 8 == 0 then Yield() end end

-- Ground under (X, Y) from Up above the hint down to 260 below it; from 60 above when the first start is inside a
-- ceiling (a low tunnel or deck right over the hint).
local function Ground(x, y, zHint, up)
	TB:SetUnpacked(x, y, zHint - 260)
	GTr.start, GTr.endpos = TA, TB
	TA:SetUnpacked(x, y, zHint + (up or 110))
	util.TraceLine(GTr)
	Counted()
	local out = GTr.output
	if out.StartSolid and (up or 110) > 60 then
		TA:SetUnpacked(x, y, zHint + 60)
		util.TraceLine(GTr)
		Counted()
	end
	if not out.Hit or out.StartSolid or out.HitNormal.z < 0.72 then return nil end
	return out.HitPos.z
end

-- A clearance class also needs dry ground under its hull: a lane cell beside a lake let a wide hull hang over the water.
local RingP = Vector()
-- Two heights, as Nav.Shore: at the top of a flooded ramp the water surface lies below the floor (gm_construct: two
-- vehicles slid ~500 u down one). Water 72 u down is confirmed at the ring point's own ground + 24: water brushes reach
-- under displacement banks (emp_insurrection_rc4: the fixed sample cost the lanes a third of their floors).
local RingTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local RingA, RingB = Vector(), Vector()
local function WaterAt(p) return bit.band(util.PointContents(p) or 0, CONTENTS_WATER) ~= 0 end
--- True when the ground R out from (X, Y) in 4 directions is dry for a hull: no water at Z + 24, and none at that
--- point's own ground + 24 when water lies 72 u down (always on a map with no water near the graph).
function VN.RingDry(x, y, z, radius)
	if PB.Nav and PB.Nav.HasWater == false then return true end
	for d = 0, 3 do
		local angle = d * math.pi / 2
		local rx, ry = x + math.cos(angle) * radius, y + math.sin(angle) * radius
		RingP:SetUnpacked(rx, ry, z + 24)
		if WaterAt(RingP) then return false end
		RingP:SetUnpacked(rx, ry, z - 72)
		if WaterAt(RingP) then
			RingA:SetUnpacked(rx, ry, z + 24)
			RingB:SetUnpacked(rx, ry, z - 240)
			RingTr.start, RingTr.endpos = RingA, RingB
			local out = util.TraceLine(RingTr) or RingTr.output
			local gz = (out.Hit and not out.StartSolid) and out.HitPos.z or (z - 72)
			RingP:SetUnpacked(rx, ry, gz + 24)
			if WaterAt(RingP) then return false end
		end
	end
	return true
end

local function Fits(x, y, z, k)
	TA:SetUnpacked(x, y, z + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TA, Mins[k], Maxs[k]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

local function Sweeps(ax, ay, az, bx, by, bz, k)
	TA:SetUnpacked(ax, ay, az + 28) TB:SetUnpacked(bx, by, bz + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TB, Mins[k], Maxs[k]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

local function Near(list, z, within)
	for n = 1, #list do if math_abs(list[n] - z) < within then return true end end
	return false
end

-- The build in stages, each one pass over the previous one's arrays (Yield between them: a PB job).

--- Lattice bounds over the NPC graph's in-world nodes: column size Step (at least BASE_STEP, at most MAX_CELLS
--- columns), origin column (X0, Y0), W x H columns, and how far a ramp may rise over one column.
local function Bounds(nav)
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for n = 1, nav.Count do
		local pos = nav.Pos[n]
		if nav.InWorld(pos) then
			minX, minY, maxX, maxY = math_min(minX, pos.x), math_min(minY, pos.y), math_max(maxX, pos.x), math_max(maxY, pos.y)
		end
	end
	local step = math_max(BASE_STEP, math.ceil(math_sqrt((maxX - minX) * (maxY - minY) / MAX_CELLS)))
	local x0, y0 = math_floor(minX / step) - 2, math_floor(minY / step) - 2
	local w, h = math_floor(maxX / step) + 3 - x0, math_floor(maxY / step) + 3 - y0
	local ncol = w * h
	local up = math_max(110, step * 0.65) -- a ramp may rise this much over one column
	return step, x0, y0, w, h, ncol, up

end

--- Floors per column, flood-filled from the graph's nodes: each floor found offers its height to the 8 neighbouring
--- columns, so a bridge deck, the road under it and every level of a ramp each become their own floor. Returns
--- floors[c] = heights and classes[c] = the widest hull class that fits on each.
local function FloodFloors(nav, step, x0, y0, w, h, up)
	local floors, classes, misses = {}, {}, {} -- per column: floor heights, their classes, hint heights that found none
	local queueCol, queueZ, queueHead, queueTail = {}, {}, 1, 0
	local nodes = 0
	local function Offer(c, height)
		local floorZs = floors[c]
		if floorZs and (#floorZs >= MAX_LAYERS or Near(floorZs, height, NEAR_FLOOR)) then return end
		if misses[c] and Near(misses[c], height, 40) then return end
		queueTail = queueTail + 1
		queueCol[queueTail], queueZ[queueTail] = c, height
	end
	for node = 1, nav.Count do
		local pos = nav.Pos[node]
		if nav.InWorld(pos) then
			local cx, cy = math_floor(pos.x / step) - x0, math_floor(pos.y / step) - y0
			Offer(cy * w + cx + 1, pos.z)
		end
	end
	Yield()
	while queueHead <= queueTail and nodes < MAX_NODES do
		local column, hintZ = queueCol[queueHead], queueZ[queueHead]
		queueCol[queueHead], queueZ[queueHead] = nil, nil
		queueHead = queueHead + 1
		local floorZs = floors[column]
		if not (floorZs and (#floorZs >= MAX_LAYERS or Near(floorZs, hintZ, SAME_FLOOR))) then
			local cx, cy = (column - 1) % w, math_floor((column - 1) / w)
			local x, y = (cx + x0 + 0.5) * step, (cy + y0 + 0.5) * step
			local g = Ground(x, y, hintZ, up)
			-- Water deeper than a hull's belly drowns engines and floats tanks off their tracks: not a lane.
			if g then TA:SetUnpacked(x, y, g + 24) if bit.band(util.PointContents(TA), CONTENTS_WATER) ~= 0 then g = nil end end
			local k = 0
			if g and not (floorZs and Near(floorZs, g, SAME_FLOOR)) then
				while k < #RADII and Fits(x, y, g, k + 1) and VN.RingDry(x, y, g, RADII[k + 1]) do k = k + 1 end
			end
			if k > 0 then
				floorZs = floorZs or {}
				floors[column], classes[column] = floorZs, classes[column] or {}
				floorZs[#floorZs + 1], classes[column][#floorZs + 1] = g, k
				nodes = nodes + 1
				for d = 1, 8 do
					local nx, ny = cx + DX[d], cy + DY[d]
					if nx >= 0 and ny >= 0 and nx < w and ny < h then Offer(ny * w + nx + 1, g) end
				end
			elseif not (g and floorZs and Near(floorZs, g, SAME_FLOOR)) then
				local missList = misses[column] or {}
				misses[column] = missList
				if #missList < 8 then missList[#missList + 1] = hintZ end
			end
		end
	end
	return floors, classes

end

--- Node ids: columns in order, floors lowest first. Start[c] = the column's first id (Start[ncol + 1] closes the list).
local function OrderNodes(floors, classes, ncol)
	-- Nodes: columns in order, floors lowest first.
	local start, nodeZ, nodeClass, nodeCol = {}, {}, {}, {}
	local n = 0
	for column = 1, ncol do
		start[column] = n + 1
		local floorZs = floors[column]
		if floorZs then
			local order = {}
			for floorIdx = 1, #floorZs do order[floorIdx] = floorIdx end
			table.sort(order, function(a, b) return floorZs[a] < floorZs[b] end)
			for _, floorIdx in ipairs(order) do
				n = n + 1
				nodeZ[n], nodeClass[n], nodeCol[n] = floorZs[floorIdx], classes[column][floorIdx], column
			end
		end
	end
	start[ncol + 1] = n + 1
	return start, nodeZ, nodeClass, nodeCol, n

end

--- Edges: from each node in directions 1..4 to the neighbouring column's floor nearest in height that the hull sweeps
--- to; the reverse edge is written too. A floor whose reverse slot is taken by a closer-height floor stays unlinked.
local function LinkEdges(start, nodeZ, nodeClass, nodeCol, n, step, x0, y0, w, h)
	local edgeCls, edgeFloor, slotDz = {}, {}, {}
	for i = 1, n * 8 do edgeCls[i], edgeFloor[i] = 0, 0 end
	local edges = 0
	for i = 1, n do
		local zFrom, column = nodeZ[i], nodeCol[i]
		local cx, cy = (column - 1) % w, math_floor((column - 1) / w)
		local ax, ay = (cx + x0 + 0.5) * step, (cy + y0 + 0.5) * step
		for d = 1, 4 do
			local nx, ny = cx + DX[d], cy + DY[d]
			if nx >= 0 and ny >= 0 and nx < w and ny < h then
				local nc = ny * w + nx + 1
				local len = step * DLEN[d]
				local bx, by = (nx + x0 + 0.5) * step, (ny + y0 + 0.5) * step
				local cands = {}
				for j = start[nc], start[nc + 1] - 1 do
					if math_abs(nodeZ[j] - zFrom) <= len * 0.6 then cands[#cands + 1] = j end
				end
				table.sort(cands, function(a, b) return math_abs(nodeZ[a] - zFrom) < math_abs(nodeZ[b] - zFrom) end)
				for _, j in ipairs(cands) do
					local zTo, dz = nodeZ[j], math_abs(nodeZ[j] - zFrom)
					local back = (j - 1) * 8 + Opp(d)
					if edgeCls[back] == 0 or slotDz[back] > dz then
						local ground = Ground((ax + bx) * 0.5, (ay + by) * 0.5, (zFrom + zTo) * 0.5)
						local k = 0
						if ground and math_abs(ground - (zFrom + zTo) * 0.5) < SAME_FLOOR then
							for kk = math_min(nodeClass[i], nodeClass[j]), 1, -1 do
								if Sweeps(ax, ay, zFrom, bx, by, zTo, kk) then k = kk break end
							end
						end
						if k > 0 then
							if edgeCls[back] ~= 0 then -- unlink the farther floor that held this slot
								local old = start[column] + edgeFloor[back] - 1
								edgeCls[(old - 1) * 8 + d], edgeFloor[(old - 1) * 8 + d] = 0, 0
								edges = edges - 1
							end
							edgeCls[(i - 1) * 8 + d], edgeFloor[(i - 1) * 8 + d] = k, j - start[nc] + 1
							edgeCls[back], edgeFloor[back], slotDz[back] = k, i - start[column] + 1, dz
							edges = edges + 1
							break
						end
					end
				end
			end
		end
	end
	return edgeCls, edgeFloor, edges
end

--- The lattice as the cache stores it (byte strings for classes and edges) and the number of columns with more than
--- one floor.
local function Pack(start, nodeZ, nodeClass, edgeCls, edgeFloor, n, step, x0, y0, w, h, ncol)
	local eB, lB, clB = {}, {}, {}
	for i = 1, n * 8 do eB[i], lB[i] = string.char(edgeCls[i]), string.char(edgeFloor[i]) end
	for i = 1, n do clB[i] = string.char(nodeClass[i]) end
	local layered = 0
	for c = 1, ncol do if start[c + 1] - start[c] > 1 then layered = layered + 1 end end
	return { V = VERSION, Map = game.GetMap(), MapSize = file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME"), Step = step,
		X0 = x0, Y0 = y0, W = w, H = h, Start = start, Z = nodeZ, Cl = table.concat(clB), E = table.concat(eB), L = table.concat(lB),
		Built = os.time() }, layered
end

--- Builds the lattice over the area the NPC graph covers (stages above). Runs inside a PB job.
function VN.Build()
	local nav = PB.Nav
	if not nav.Ready or nav.Count == 0 then return end
	local t0 = SysTime()
	local step, x0, y0, w, h, ncol, up = Bounds(nav)
	local floors, classes = FloodFloors(nav, step, x0, y0, w, h, up)
	Yield()
	local start, nodeZ, nodeClass, nodeCol, n = OrderNodes(floors, classes, ncol)
	floors, classes = nil, nil
	Yield()
	local edgeCls, edgeFloor, edges = LinkEdges(start, nodeZ, nodeClass, nodeCol, n, step, x0, y0, w, h)
	local lattice, layered = Pack(start, nodeZ, nodeClass, edgeCls, edgeFloor, n, step, x0, y0, w, h, ncol)
	VN.Trust = {}
	VN.FromArrays(lattice)
	VN.Save(lattice)
	VN.Stats.BuildS, VN.Stats.Cells, VN.Stats.Edges, VN.Stats.Layered = SysTime() - t0, n, edges, layered
	print(string.format("[PB] vehicle lanes: %dx%d columns of %d u, %d floors (%d columns with more than one), %d edges, built in %.1f s (cached)",
		w, h, step, n, layered, edges, SysTime() - t0))
end

-- Cache --------------------------------------------------------------------------------------------------------------

local function CachePath() return "pb/vnav/" .. game.GetMap() .. ".dat" end
local function TrustPath() return "pb/vnav/" .. game.GetMap() .. "_trust.txt" end

function VN.Save(lattice)
	file.CreateDir("pb/vnav")
	local rounded = {}
	for i = 1, #lattice.Z do rounded[i] = math_floor(lattice.Z[i] + 0.5) end
	local out = { V = lattice.V, Map = lattice.Map, MapSize = lattice.MapSize, NavSource = PB.Nav.Source, NavCount = PB.Nav.Count, Step = lattice.Step, X0 = lattice.X0, Y0 = lattice.Y0, W = lattice.W, H = lattice.H,
		Start = lattice.Start, Z = rounded, Built = lattice.Built,
		Cl = util.Base64Encode(lattice.Cl, true), E = util.Base64Encode(lattice.E, true), L = util.Base64Encode(lattice.L, true) }
	file.Write(CachePath(), util.Compress(util.TableToJSON(out)))
end

--- True when a decoded cache has a sane, self-consistent layout (an untrusted file must not drive a huge loop or index
--- outside the lattice).
function VN.ValidLayout(cache)
	local function N(x) return type(x) == "number" and x == x and x > -1e7 and x < 1e7 end
	if not (N(cache.W) and N(cache.H) and N(cache.Step) and N(cache.X0) and N(cache.Y0) and cache.W >= 1 and cache.H >= 1 and cache.Step > 0
		and cache.W * cache.H <= MAX_CELLS * 4 and type(cache.Start) == "table" and type(cache.Z) == "table"
		and type(cache.Cl) == "string" and type(cache.E) == "string" and type(cache.L) == "string") then return false end
	local ncol, n = cache.W * cache.H, #cache.Z
	if n > MAX_NODES or #cache.Cl ~= n or #cache.E ~= n * 8 or #cache.L ~= n * 8 or cache.Start[1] ~= 1 or cache.Start[ncol + 1] ~= n + 1 then return false end
	for column = 1, ncol do
		local firstIdx, endIdx = cache.Start[column], cache.Start[column + 1]
		if not (N(firstIdx) and N(endIdx) and endIdx >= firstIdx and endIdx - firstIdx <= MAX_LAYERS) then return false end
	end
	for i = 1, n do if not N(cache.Z[i]) then return false end end
	return true
end

function VN.Load()
	local raw = file.Read(CachePath(), "DATA")
	local cache = raw and util.JSONToTable(util.Decompress(raw) or "")
	if not cache or cache.V ~= VERSION or cache.MapSize ~= file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME") then return false end
	-- Lanes are seeded from the general graph: a new navmesh (or other source) on this map means a better seed, so build
	-- once more (a few seconds, sliced) and cache that.
	if cache.NavSource and (cache.NavSource ~= PB.Nav.Source or math.abs((cache.NavCount or 0) - PB.Nav.Count) > PB.Nav.Count * 0.2) then return false end
	if type(cache.Cl) ~= "string" or type(cache.E) ~= "string" or type(cache.L) ~= "string" then return false end
	cache.Cl, cache.E, cache.L = util.Base64Decode(cache.Cl), util.Base64Decode(cache.E), util.Base64Decode(cache.L)
	if not (cache.Cl and cache.E and cache.L and VN.ValidLayout(cache)) then return false end
	VN.FromArrays(cache)
	-- Trust is keyed by node: it belongs to the build it was learned on.
	local trustFile = util.JSONToTable(file.Read(TrustPath(), "DATA") or "") or {}
	VN.Trust = {}
	if type(trustFile) == "table" and trustFile.Built == cache.Built and type(trustFile.T) == "table" then
		for k, v in pairs(trustFile.T) do
			local key, val = tonumber(k), tonumber(v)
			if key and val then VN.Trust[key] = math.Clamp(val, TRUST_MIN, TRUST_MAX) end
		end
	end
	print(string.format("[PB] vehicle lanes: loaded %dx%d columns of %d u, %d floors, from cache", cache.W, cache.H, cache.Step, VN.N))
	return true
end

function VN.SaveTrust()
	if not VN.TrustDirty then return end
	VN.TrustDirty = false
	file.CreateDir("pb/vnav")
	file.Write(TrustPath(), util.TableToJSON({ Built = VN.Built, T = VN.Trust }))
end

-- Experience ---------------------------------------------------------------------------------------------------------

local function DirBetween(i, j)
	for d = 1, 8 do if Neighbor(i, d) == j then return d end end
end

--- A vehicle moved from position A to position B, one node to a neighbouring one along an edge: one more proof that
--- edge drives.
function VN.Drove(fromPos, toPos)
	if not VN.Ready then return end
	local i, j = NodeAt(fromPos.x, fromPos.y, fromPos.z), NodeAt(toPos.x, toPos.y, toPos.z)
	if not (i and j) or i == j then return end
	local d = DirBetween(i, j)
	if not d or EdgeClass(i, d) == 0 then return end
	local k = EdgeKey(i, d)
	VN.Trust[k] = math_min((VN.Trust[k] or 0) + 1, TRUST_MAX)
	VN.TrustDirty = true
end

--- Share of lane nodes a tank-sized hull (clearance class 3+, RADII[3]) fits: the map's room for armour, 0..1, or nil
--- before the lanes exist. Counted once per lane set (RoomyCache is cleared when lanes are built or loaded).
function VN.RoomyFrac()
	if VN.RoomyCache then return VN.RoomyCache end
	local clsBytes, n = VN.Cl, VN.N
	if not (clsBytes and n and n > 0) then return nil end
	local roomy = 0
	for i = 1, n do if string_byte(clsBytes, i) >= 3 then roomy = roomy + 1 end end
	VN.RoomyCache = roomy / n
	return VN.RoomyCache
end

--- A vehicle wedged at Pos facing Fwd: the edge it was trying counts against itself.
function VN.Wedged(pos, fwd)
	if not VN.Ready then return end
	local i = NodeAt(pos.x, pos.y, pos.z)
	if not i then return end
	local best, bestDot
	for d = 1, 8 do
		local dot = (DX[d] * fwd.x + DY[d] * fwd.y) / DLEN[d]
		if EdgeClass(i, d) > 0 and (not bestDot or dot > bestDot) then best, bestDot = d, dot end
	end
	if not best or bestDot < 0.5 then return end
	local k = EdgeKey(i, best)
	if not k then return end
	VN.Trust[k] = math_max(math_min(VN.Trust[k] or 0, 0) - 1, TRUST_MIN)
	VN.TrustDirty = true
end

-- Search -------------------------------------------------------------------------------------------------------------

local Stamp, GS, Came = {}, {}, {}
local SGen = 0

local Push, Pop = PB.Graph.Heap()

local function AvoidPenalty(x, y, avoid)
	local penalty = 0
	for i = 1, #avoid do
		local avoidEntry = avoid[i]
		local d2 = (x - avoidEntry[1].x) ^ 2 + (y - avoidEntry[1].y) ^ 2
		if d2 < avoidEntry[2] then penalty = penalty + avoidEntry[3] * (1 - d2 / avoidEntry[2]) end
	end
	return penalty
end

--- A* over the lattice for class Need, node S to node G. Returns the node list from start to goal, or nil.
function VN.Search(startNode, goalNode, need, avoid, maxIter, loss)
	SGen = SGen + 1
	local gen, genAtStart = SGen, VN.Gen
	-- Pinned for this search: the lattice can be rebuilt while a search is paused between slices.
	local width, step, heights, trust, edgeCls, edgeFloors, nodeCol, start, off = VN.W, VN.Step, VN.Z, VN.Trust, VN.E, VN.L, VN.Col, VN.Start, VN.Off
	local fValue, now = PB.Field, CurTime()
	local stuck, lossC, fRead, lossK = fValue.Ch.stuck, loss and fValue.Ch[loss], fValue.Read, fValue.LOSS_K
	local trap = fValue.Ch.trap
	local gc = nodeCol[goalNode]
	local gx, gy = (gc - 1) % width, math_floor((gc - 1) / width)
	local function H(i)
		local column = nodeCol[i]
		local dXc, dYc = math_abs((column - 1) % width - gx), math_abs(math_floor((column - 1) / width) - gy)
		return (math_max(dXc, dYc) + 0.4142 * math_min(dXc, dYc)) * step + math_abs(heights[i] - heights[goalNode])
	end
	Stamp[startNode], GS[startNode], Came[startNode] = gen, 0, nil
	local size = Push(0, startNode, H(startNode))
	local iter = 0
	while size > 0 do
		local cur
		cur, size = Pop(size)
		if cur == goalNode then
			local out, n = {}, goalNode
			while n do out[#out + 1] = n n = Came[n] end
			for i = 1, math_floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
			VN.LastIter = iter
			return out
		end
		iter = iter + 1
		if iter > (maxIter or 60000) then break end
		if iter % 256 == 0 then
			Yield()
			if VN.Gen ~= genAtStart then return nil end
		end
		local gCost, curZ, curCol = GS[cur], heights[cur], nodeCol[cur]
		local base = (cur - 1) * 8
		for d = 1, 8 do
			local cls = string_byte(edgeCls, base + d) or 0
			local floorNo = cls >= need and (string_byte(edgeFloors, base + d) or 0) or 0
			local nbStart = floorNo > 0 and start[curCol + off[d]]
			local nb = nbStart and nbStart + floorNo - 1
			if nb and heights[nb] then
				local trustVal = trust[d <= 4 and cur * 8 + d or nb * 8 + Opp(d)]
				if not (trustVal and trustVal <= DROP_AT) then
					local len = step * DLEN[d]
					local mul = 1 + (trustVal == nil and UNKNOWN_K or (trustVal < 0 and -trustVal * FAIL_K or 0)) + (cls == need and TIGHT_K or 0)
					mul = mul + math_abs(heights[nb] - curZ) / len * STEEP_K
					if (avoid and #avoid > 0) or stuck or trap or lossC then
						local x, y = Center(nb)
						if avoid then mul = mul + AvoidPenalty(x, y, avoid) end
						if stuck then mul = mul + fRead(stuck, x, y, now) end
						if trap then mul = mul + fRead(trap, x, y, now) end
						if lossC then mul = mul + lossK * fRead(lossC, x, y, now) end
					end
					local newG = gCost + len * mul
					if Stamp[nb] ~= gen or newG < GS[nb] then
						Stamp[nb], GS[nb], Came[nb] = gen, newG, cur
						size = Push(size, nb, newG + H(nb))
					end
				end
			end
		end
	end
	VN.LastIter = iter
	return nil
end

--- True when a straight drive from node A to node B stays on edges of class Need, floor to linked floor (samples every
--- half column).
function VN.Straight(a, b, need)
	local ax, ay = Center(a)
	local bx, by = Center(b)
	local dist = math_sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local steps = math.ceil(dist / (VN.Step * 0.5))
	local width = VN.W
	local prev = a
	for sample = 1, steps do
		local frac = sample / steps
		local cx, cy = CellXY(ax + (bx - ax) * frac, ay + (by - ay) * frac)
		local column = ColIndex(cx, cy)
		if not column then return false end
		local prevCol = VN.Col[prev]
		if column ~= prevCol then
			local dx, dy = cx - (prevCol - 1) % width, cy - math_floor((prevCol - 1) / width)
			local dir
			for k = 1, 8 do if DX[k] == dx and DY[k] == dy then dir = k break end end
			if not dir or EdgeClass(prev, dir) < need then return false end
			local key = EdgeKey(prev, dir)
			local trustVal = key and VN.Trust[key]
			if trustVal and trustVal < 0 then return false end
			prev = Neighbor(prev, dir)
			if not prev then return false end
		end
	end
	return prev == b
end

--- Node list -> few long legs: each leg is as long as the lattice allows a straight drive (at most 24 nodes).
function VN.Smooth(cells, need, to)
	local out, legStart, i = {}, 1, 1
	while legStart < #cells do
		local far = legStart + 1
		for k = math_min(#cells, legStart + 24), legStart + 2, -1 do
			if VN.Straight(cells[legStart], cells[k], need) then far = k break end
		end
		local x, y = Center(cells[far])
		out[#out + 1] = Vector(x, y, VN.Z[cells[far]] + 8)
		legStart = far
		i = i + 1
		if i % 8 == 0 then Yield() end
	end
	if to then out[math_max(#out, 1)] = to end
	return out
end

-- Requests (same contract as PB.Nav.Request; falls back to it when the lattice cannot answer) -------------------------

VN.Queue = VN.Queue or {}

function VN.Request(requester, from, to, avoid, callback, opts)
	local need = opts and opts.Need
	if not (VN.Ready and need) then return PB.Nav.Request(requester, from, to, avoid, callback, opts) end
	for i = #VN.Queue, 1, -1 do if VN.Queue[i].Requester == requester then table.remove(VN.Queue, i) end end
	VN.Queue[#VN.Queue + 1] = { Requester = requester, From = from, To = to, Avoid = avoid, Callback = callback, Opts = opts }
	if not PB.Sched.JobRunning("vnav_solve") then PB.Sched.Job("vnav_solve", VN.Drain) end
end

function VN.Drain()
	local stats = VN.Stats
	while #VN.Queue > 0 do
		local req = table.remove(VN.Queue, 1)
		local need = req.Opts.Need
		local startNode, goalNode = VN.Nearest(req.From, need), VN.Nearest(req.To, need, 6)
		local cells = startNode and goalNode and (startNode == goalNode and { startNode } or VN.Search(startNode, goalNode, need, req.Avoid, nil, req.Opts.Loss))
		stats.Searches, stats.Iter = stats.Searches + 1, stats.Iter + (VN.LastIter or 0)
		if cells then
			req.Callback(VN.Smooth(cells, need, req.To), "lane")
		else
			-- Off the lattice or no lane for this hull: the general graph still gives a route rather than none.
			stats.Fails, stats.Fallbacks = stats.Fails + 1, stats.Fallbacks + 1
			local why = not startNode and "NoStart" or (not goalNode and "NoGoal" or "NoRoute")
			stats[why] = (stats[why] or 0) + 1
			stats["Need" .. tostring(need)] = (stats["Need" .. tostring(need)] or 0) + 1
			PB.Nav.Request(req.Requester, req.From, req.To, req.Avoid, req.Callback, req.Opts)
		end
		Yield()
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------

local VNavCV = PB.CV.VNav

hook.Add("PB_NavReady", "PB_VNav", function()
	if not VNavCV:GetBool() then return end
	VN.Ready = false
	if VN.Load() then return end
	PB.Sched.Job("vnav_build", VN.Build)
end)

-- A reload over a lattice of an older layout (installed before this file changed): load or build this layout.
if VN.Ready and VN.Layout ~= VERSION then
	VN.Ready = false
	if PB.Nav and PB.Nav.Ready and VNavCV:GetBool() and not VN.Load() then PB.Sched.Job("vnav_build", VN.Build) end
end

-- pb_vnav applies at once: off, routing leaves the lanes at the next request (sv_route.lua); on, load or build them.
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("pb_vnav", function(_, _, new)
		if tonumber(new) ~= 0 and not VN.Ready and PB.Nav and PB.Nav.Ready and not PB.Sched.JobRunning("vnav_build") and not VN.Load() then
			PB.Sched.Job("vnav_build", VN.Build)
		end
	end, "PB_VNav")
end

timer.Create("PB_VNavTrust", 60, 0, function() if VN.Ready then VN.SaveTrust() end end)

-- Debug: draw the lanes near the caller for 15 s, every floor (colour = clearance class; red = failed, green = proven).
concommand.Add("pb_vnav_draw", function(ply)
	if not PB.Allowed(ply, "debug") then return end
	if not VN.Ready then MsgN("[PB] vehicle lanes not ready") return end
	local origin = IsValid(ply) and ply:GetPos() or Vector()
	local cx, cy = CellXY(origin.x, origin.y)
	local cols = { Color(120, 120, 120), Color(80, 140, 255), Color(255, 220, 60), Color(255, 255, 255) }
	for ox = -25, 25 do
		for oy = -25, 25 do
			local col = ColIndex(cx + ox, cy + oy)
			for i = col and VN.Start[col] or 1, col and VN.Start[col + 1] - 1 or 0 do
				local ax, ay = Center(i)
				for d = 1, 4 do
					local k = EdgeClass(i, d)
					local j = k > 0 and Neighbor(i, d)
					if j then
						local bx, by = Center(j)
						local trustVal = VN.Trust[EdgeKey(i, d)]
						local colour = trustVal and (trustVal < 0 and Color(255, 40, 40) or Color(40, 255, 80)) or cols[k]
						debugoverlay.Line(Vector(ax, ay, VN.Z[i] + 12), Vector(bx, by, VN.Z[j] + 12), 15, colour, true)
					end
				end
			end
		end
	end
	MsgN(string.format("[PB] vehicle lanes drawn around you (step %d u, %d searches, %d fallbacks)", VN.Step, VN.Stats.Searches, VN.Stats.Fallbacks))
end, nil, "Draw the vehicle lanes around you for a while (debug overlay, listen/singleplayer).")

concommand.Add("pb_vnav_rebuild", function(ply)
	if not PB.Allowed(ply, "destructive") then return end
	VN.Ready = false
	PB.Sched.Job("vnav_build", VN.Build)
end, nil, "Rebuild the vehicle lanes for this map (cached afterwards).")
