-- TW vehicle lanes: a vehicle-only navigation lattice. The NPC navmesh is sized for people, so wide
-- hulls were routed into gaps they could not pass. Lanes are built by sweeping vehicle-sized hulls, cached per map,
-- and corrected by experience: edges vehicles drove cleanly become proven, wedges count against an edge until it is
-- dropped. Routing prefers proven, roomy ground and pays for exposure to known enemies.
--
-- Layout (compact, no per-node tables): columns of Step units from (X0, Y0), W x H, column c = Y * W + X + 1. A column
-- holds up to MAX_LAYERS floors (a road, the bridge deck above it, the levels of a ramp), each one node:
--   Start  [c] = first node of column c; its nodes are Start[c] .. Start[c + 1] - 1, lowest floor first
--   Col    [i] = column of node i (derived from Start)
--   Z      [i] = ground height of node i
--   Cl     string, byte i = clearance class 1..5 of node i (largest RADII hull that fits there)
--   E      string, byte (i - 1) * 8 + d = class of the edge from node i in direction d (0 = no edge)
--   L      string, byte (i - 1) * 8 + d = which floor (1-based) of the neighbouring column that edge reaches
--   Trust  [edge key] = proven (+) / failed (-) count; key = node * 8 + direction, from the node whose direction is 1..4
-- Edges are symmetric: the node an edge reaches has the reverse edge back to it.

TW.VNav = TW.VNav or { Ready = false, Trust = {}, Stats = { Searches = 0, Fails = 0, Fallbacks = 0, Iter = 0 } }
local VN = TW.VNav
if not TW.Graph then include("tw/sv_graph.lua") end -- a Lua refresh can load this before the graph helpers
local math_floor, math_abs, math_max, math_min, math_sqrt = math.floor, math.abs, math.max, math.min, math.sqrt
local string_byte, SysTime, Vector = string.byte, SysTime, Vector

local VERSION = 12 -- 12: no lane up a face steeper than LANE_SLOPE; 11: ramps are lanes for wide hulls (Rest), no 3D skybox floors; 10: water up to TW.FORD_DEPTH is a ford; 9: edges cross no water (STATE 853); 8: a 90 u class between 72 and 120 (STATE 852); 2: water cells are not drivable; 3: floors per column; 4: grid seeds under a void roof (STATE 230); 5: dry hull rings (STATE 232); 6: rings sample below the floor too (STATE 235); 7: ... at the ring point's own ground (STATE 237)
local BASE_STEP, MAX_CELLS, MAX_LAYERS, MAX_NODES = 160, 90000, 6, 150000
local SAME_FLOOR, NEAR_FLOOR = 48, 60 -- grounds this close are one floor; a hint this close to a floor is not traced
-- The steepest lane (rise per run, about 29 degrees) and the matching ground normal: steeper, tracks slide back.
local LANE_SLOPE, LANE_NZ = 0.55, 0.876
-- Clearance classes: hull half-size in units. 90 is for the common 75-89 u hulls (carriers, IFVs, flak tanks): with
-- only 72 and 120 they needed a 240 u gap and rp_salla's forest split that class into 594 islands (STATE 852).
VN.RADII = { 72, 90, 120, 168, 216 }
local RADII = VN.RADII
local DX = { 1, 1, 0, -1, -1, -1, 0, 1 }
local DY = { 0, 1, 1, 1, 0, -1, -1, -1 }
local DLEN = { 1, 1.4142, 1, 1.4142, 1, 1.4142, 1, 1.4142 }
local function Opp(d) return (d + 3) % 8 + 1 end
local UNKNOWN_K, TIGHT_K, FAIL_K, STEEP_K, DROP_AT = 0.35, 0.25, 1.5, 2, -3
local DROPPED_K = 40 -- an edge that failed DROP_AT times: only when there is no other way (dropping it cut maps in two)
local TRUST_MAX, TRUST_MIN = 10, -6

local Yield = function() TW.Yield() end
-- Names the step a long slice was in (sv_tick.lua prints it), after letting the tick go if its budget is spent.
local function Stage(name)
	if TW.Yield then TW.Yield() end
	if TW.JobNote then TW.JobNote("vnav " .. name) end
end

--- Clearance class a vehicle of half-width HalfW needs (1..5); nil when it is wider than every class.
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
VN.EdgeKey, VN.Neighbor, VN.EdgeClass, VN.NodeAt, VN.Center = EdgeKey, Neighbor, EdgeClass, NodeAt, Center

--- Lift links by node (sv_lifts.lua), and the one from node A to node B.
local function Portals() return TW.Lifts and TW.Lifts.Portals and TW.Lifts.Portals() end
local function PortalStep(portals, a, b)
	for _, port in ipairs(portals and portals[a] or {}) do if port.To == b then return port end end
end

--- Installs a lattice (from a build, the cache, or a test): Step, X0, Y0, W, H, Start, Z, Cl, E, L.
function VN.FromArrays(arrays)
	local col = {}
	for column = 1, arrays.W * arrays.H do
		for i = arrays.Start[column], arrays.Start[column + 1] - 1 do col[i] = column end
		if column % 2048 == 0 and TW.Yield then TW.Yield() end
	end
	VN.Step, VN.X0, VN.Y0, VN.W, VN.H = arrays.Step, arrays.X0, arrays.Y0, arrays.W, arrays.H
	VN.Start, VN.Z, VN.Cl, VN.E, VN.L = arrays.Start, arrays.Z, arrays.Cl, arrays.E, arrays.L
	VN.Col, VN.N, VN.RoomyCache = col, #arrays.Z, nil
	VN.Off = {}
	for d = 1, 8 do VN.Off[d] = DX[d] + DY[d] * arrays.W end
	VN.Built, VN.Layout = arrays.Built, VERSION
	VN.Gen = (VN.Gen or 0) + 1
	VN.Ready = true
end

--- Regions for class Need: node -> region id, where a region is the nodes joined by edges of that class. A vehicle cannot
--- drive between two (rp_salla: a river 20-34 m wide and 4-11 m deep splits the map in two). Filled by a job once per
--- class per lattice; nil until that job has run.
function VN.Regions(need)
	local portals = TW.Lifts and TW.Lifts.Portals and TW.Lifts.Portals()
	local cache = VN.RegionCache
	if not cache or cache.Gen ~= VN.Gen or cache.Portals ~= portals then cache = { Gen = VN.Gen, Portals = portals } VN.RegionCache = cache end
	if cache[need] then return cache[need] end
	if TW.Job and not TW.JobRunning("vnav_regions") then
		local gen = VN.Gen
		TW.Job("vnav_regions", function()
			local region, nextId, stack, clBytes = {}, 0, {}, VN.Cl
			for s = 1, VN.N do
				if not region[s] and (string_byte(clBytes, s) or 0) >= need then
					nextId = nextId + 1
					region[s], stack[1] = nextId, s
					local top = 1
					while top > 0 do
						local i = stack[top]
						top = top - 1
						for d = 1, 8 do
							local nb = EdgeClass(i, d) >= need and Neighbor(i, d)
							if nb and not region[nb] then region[nb], top = nextId, top + 1 stack[top] = nb end
						end
						for _, port in ipairs(portals and portals[i] or {}) do
							local nb = port.Cls >= need and port.To
							if nb and not region[nb] then region[nb], top = nextId, top + 1 stack[top] = nb end
						end
						Yield()
					end
				end
				if s % 512 == 0 then Yield() end
				if VN.Gen ~= gen then return end -- rebuilt meanwhile: the next call starts over
			end
			cache[need] = region
		end)
	end
	return nil
end

--- Where a vehicle of class Need at Pos can drive toward Goal: nil when Goal is in its own region (or the regions are
--- not known yet), else the node of its region nearest Goal, as a position: its own bank of the river between.
function VN.NearestReachable(pos, goal, need)
	if not (VN.Ready and pos and goal and need) then return nil end
	local regions = VN.Regions(need)
	local from = regions and VN.Nearest(pos, need)
	if not from then return nil end
	local own, to = regions[from], VN.Nearest(goal, need, 6)
	if to and regions[to] == own then return nil end
	VN.BankCache = VN.BankCache and VN.BankCache.Of == regions and VN.BankCache or { Of = regions }
	local key = string.format("%d:%d:%d:%d", need, own, math_floor(goal.x / 512), math_floor(goal.y / 512))
	if VN.BankCache[key] then return VN.BankCache[key] end
	local best, bestD
	for i = 1, VN.N do
		if regions[i] == own then
			local x, y = Center(i)
			local d = (x - goal.x) ^ 2 + (y - goal.y) ^ 2
			if not bestD or d < bestD then best, bestD = i, d end
		end
	end
	local x, y = Center(best)
	VN.BankCache[key] = Vector(x, y, VN.Z[best] + 8)
	return VN.BankCache[key]
end

--- Nearest drivable node to Pos for class Need: in Pos's own column, else the closest within Rings, at a height near
--- Pos (the floor under Pos first when a column has several).
function VN.Nearest(pos, need, rings)
	if not VN.Ready or not TW.Nav.InWorld(pos) then return nil end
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
	return out.HitPos.z, out.HitNormal
end

-- A clearance class also needs dry ground under its hull: a lane cell beside a lake let a wide hull hang over the water.
local RingP = Vector()
-- Two heights, as Nav.Shore: at the top of a flooded ramp the water surface lies below the floor (gm_construct: two
-- vehicles slid ~500 u down one). Water 72 u down is confirmed at the ring point's own ground + 24: water brushes reach
-- under displacement banks (emp_insurrection_rc4: the fixed sample cost the lanes a third of their floors).
local RingTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local RingA, RingB = Vector(), Vector()
local function WaterAt(p) return bit.band(util.PointContents(p) or 0, CONTENTS_WATER) ~= 0 end
-- Water is looked for this far under the ground's height too: a channel's surface lies just under its banks (gm_marsh:
-- tanks drowned in channels 40 u below the bank), a lake's further down.
local PROBE_DOWN = { 24, 72 }
--- True when (X, Y) is dry for a hull on ground near Z, or a ford (water no deeper than TW.FORD_DEPTH): no water at
--- Z + FORD, and none at that point's own ground + FORD when water lies PROBE_DOWN under Z.
local function DryAt(x, y, z)
	local ford = TW.FORD_DEPTH
	RingP:SetUnpacked(x, y, z + ford)
	if WaterAt(RingP) then return false end
	for _, down in ipairs(PROBE_DOWN) do
		RingP:SetUnpacked(x, y, z - down)
		if WaterAt(RingP) then
			RingA:SetUnpacked(x, y, z + ford)
			RingB:SetUnpacked(x, y, z - 240)
			RingTr.start, RingTr.endpos = RingA, RingB
			local out = util.TraceLine(RingTr) or RingTr.output
			local gz = (out.Hit and not out.StartSolid) and out.HitPos.z or (z - down)
			RingP:SetUnpacked(x, y, gz + ford)
			return not WaterAt(RingP)
		end
	end
	return true
end
--- True when the ground R out from (X, Y) in 4 directions is dry for a hull (DryAt; always on a map with no water near
--- the graph).
function VN.RingDry(x, y, z, radius)
	if TW.Nav and TW.Nav.HasWater == false then return true end
	for d = 0, 3 do
		local angle = d * math.pi / 2
		if not DryAt(x + math.cos(angle) * radius, y + math.sin(angle) * radius, z) then return false end
	end
	return true
end
--- True when the drive from (AX, AY) to (BX, BY), on ground near Z, is dry at its quarter, half and three-quarter
--- points: two dry columns with a channel between them are not linked (gm_marsh, STATE 853).
function VN.EdgeDry(ax, ay, bx, by, z)
	if TW.Nav and TW.Nav.HasWater == false then return true end
	for f = 0.25, 0.75, 0.25 do
		if not DryAt(ax + (bx - ax) * f, ay + (by - ay) * f, z) then return false end
	end
	return true
end

-- A level box 28 u up hits the ramp under its own uphill edge, so a vehicle on a slope is tested where it would rest.
-- RAMP_MAX: the steepest slope (rise per run) lifted for. CREST_NZ: a surface this level under a box is a ledge's or a
-- wall's top, not a ramp: no lift.
local RAMP_MAX, CREST_NZ = 0.6, 0.985
local LiftMaxs = Vector()
local function Hull(ax, ay, az, bx, by, bz, k, lift)
	TA:SetUnpacked(ax, ay, az + 28 + lift)
	TB:SetUnpacked(bx, by, bz + 28 + lift)
	local maxs = Maxs[k]
	if lift > 0 then
		LiftMaxs:SetUnpacked(RADII[k], RADII[k], math_max(36, 64 - lift))
		maxs = LiftMaxs
	end
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TB, Mins[k], maxs
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

--- How far above its usual 28 u a class K box at (X, Y) on ground Z (surface Normal) stands clear: 0 on open flat
--- ground, the slope's rise under its uphill edge on a ramp, nil when something other than a ramp is in the way.
local function Rest(x, y, z, k, normal)
	if Hull(x, y, z, x, y, z, k, 0) then return 0 end
	local radius = RADII[k]
	if normal and normal.z < CREST_NZ then -- on the ramp: the box's uphill corner rises by its slope
		local lift = math_min((math_abs(normal.x) + math_abs(normal.y)) / normal.z, RAMP_MAX) * radius
		if lift > 0 and Hull(x, y, z, x, y, z, k, lift) then return lift end
	end
	-- At a ramp's foot the ground here is level: drop the box and accept it only if it lands on a slope.
	local top = radius * RAMP_MAX
	TA:SetUnpacked(x, y, z + 28 + top)
	TB:SetUnpacked(x, y, z + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TB, Mins[k], Maxs[k]
	util.TraceHull(HTr)
	Counted()
	local out = HTr.output
	local n = out.Hit and not out.StartSolid and out.HitNormal
	if n and n.z >= 0.72 and n.z < CREST_NZ then return out.HitPos.z - z - 28 + 1 end
	return nil
end

--- True when a class K hull drives from node A to node B (positions and ground heights): level sweep first, else lifted
--- by what the slope at either end needs.
local function Sweeps(ax, ay, az, bx, by, bz, k)
	if Hull(ax, ay, az, bx, by, bz, k, 0) then return true end
	local ga, na = Ground(ax, ay, az, 40)
	local gb, nb = Ground(bx, by, bz, 40)
	local liftA = ga and Rest(ax, ay, az, k, na)
	local liftB = liftA and gb and Rest(bx, by, bz, k, nb)
	local lift = liftB and math_max(liftA, liftB) or 0
	return lift > 0 and Hull(ax, ay, az, bx, by, bz, k, lift)
end

local function Near(list, z, within)
	for n = 1, #list do if math_abs(list[n] - z) < within then return true end end
	return false
end

-- The build in stages, each one pass over the previous one's arrays (Yield between them: a TW job).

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
			local g, normal = Ground(x, y, hintZ, up)
			-- Water deeper than a ford (TW.FORD_DEPTH) drowns engines and floats tanks off their tracks: not a lane.
			if g then TA:SetUnpacked(x, y, g + TW.FORD_DEPTH) if bit.band(util.PointContents(TA), CONTENTS_WATER) ~= 0 then g = nil end end
			local k = 0
			-- The 3D skybox room is a miniature, not ground: its floors were half of gm_genesis's lattice.
			if g and nav.InSkyRoom and nav.InSkyRoom(x, y, g + 32) then g = nil end
			if g and not (floorZs and Near(floorZs, g, SAME_FLOOR)) then
				while k < #RADII and Rest(x, y, g, k + 1, normal) and VN.RingDry(x, y, g, RADII[k + 1]) do k = k + 1 end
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
		if column % 128 == 0 then Yield() end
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
	for i = 1, n * 8 do
		edgeCls[i], edgeFloor[i] = 0, 0
		if i % 4096 == 0 then Yield() end
	end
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
					if math_abs(nodeZ[j] - zFrom) <= len * LANE_SLOPE then cands[#cands + 1] = j end
				end
				table.sort(cands, function(a, b) return math_abs(nodeZ[a] - zFrom) < math_abs(nodeZ[b] - zFrom) end)
				for _, j in ipairs(cands) do
					local zTo, dz = nodeZ[j], math_abs(nodeZ[j] - zFrom)
					local back = (j - 1) * 8 + Opp(d)
					if edgeCls[back] == 0 or slotDz[back] > dz then
						local ground, normal = Ground((ax + bx) * 0.5, (ay + by) * 0.5, (zFrom + zTo) * 0.5)
						local k = 0
						if ground and normal.z >= LANE_NZ and math_abs(ground - (zFrom + zTo) * 0.5) < SAME_FLOOR and VN.EdgeDry(ax, ay, bx, by, (zFrom + zTo) * 0.5) then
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
	for i = 1, n * 8 do
		eB[i], lB[i] = string.char(edgeCls[i]), string.char(edgeFloor[i])
		if i % 4096 == 0 then Stage("pack") end
	end
	for i = 1, n do clB[i] = string.char(nodeClass[i]) end
	local layered = 0
	for c = 1, ncol do if start[c + 1] - start[c] > 1 then layered = layered + 1 end end
	return { V = VERSION, Map = game.GetMap(), MapSize = file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME"), Step = step,
		X0 = x0, Y0 = y0, W = w, H = h, Start = start, Z = nodeZ, Cl = table.concat(clB), E = table.concat(eB), L = table.concat(lB),
		Built = os.time() }, layered
end

--- Builds the lattice over the area the NPC graph covers (stages above). Runs inside a TW job.
function VN.Build()
	local nav = TW.Nav
	if not nav.Ready or nav.Count == 0 then return end
	local t0 = SysTime()
	local step, x0, y0, w, h, ncol, up = Bounds(nav)
	Stage("floods")
	local floors, classes = FloodFloors(nav, step, x0, y0, w, h, up)
	Stage("order")
	local start, nodeZ, nodeClass, nodeCol, n = OrderNodes(floors, classes, ncol)
	floors, classes = nil, nil
	Stage("link")
	local edgeCls, edgeFloor, edges = LinkEdges(start, nodeZ, nodeClass, nodeCol, n, step, x0, y0, w, h)
	Stage("pack")
	local lattice, layered = Pack(start, nodeZ, nodeClass, edgeCls, edgeFloor, n, step, x0, y0, w, h, ncol)
	VN.Trust = {}
	Stage("arrays")
	VN.FromArrays(lattice)
	VN.Save(lattice)
	VN.Stats.BuildS, VN.Stats.Cells, VN.Stats.Edges, VN.Stats.Layered = SysTime() - t0, n, edges, layered
	TW.Print(string.format("[TW] vehicle lanes: %dx%d columns of %d u, %d floors (%d columns with more than one), %d edges, built in %.1f s (cached)",
		w, h, step, n, layered, edges, SysTime() - t0))
end

-- Cache --------------------------------------------------------------------------------------------------------------

local function CachePath() return "tw/vnav/" .. game.GetMap() .. ".dat" end
local function TrustPath() return "tw/vnav/" .. game.GetMap() .. "_trust.txt" end

-- The file: a magic line, then its text compressed a piece at a time, each piece as its compressed length, a newline and
-- its bytes, so that no tick has to pack or read all of it. The text: a line of JSON (the numbers that say how long the
-- rest is), then Start and Z at INT bytes a number, then Cl, E and L as they are.
VN.PACK_MAGIC, VN.PIECE = "TWZ2\n", 131072
local INT, BIAS = 3, 2 ^ 23

local function Ints(list)
	local out = {}
	for i = 1, #list do
		local v = math_floor(list[i] + 0.5) + BIAS
		out[i] = string.char(math_floor(v / 65536) % 256, math_floor(v / 256) % 256, v % 256)
		if i % 4096 == 0 then Stage("encode") end
	end
	return table.concat(out)
end

local function ReadInts(text, at, count)
	local out = {}
	for i = 1, count do
		local a, b, c = string_byte(text, at, at + 2)
		out[i], at = a * 65536 + b * 256 + c - BIAS, at + INT
		if i % 4096 == 0 then Stage("decode") end
	end
	return out, at
end

function VN.Encode(lattice)
	local head = util.TableToJSON({ V = lattice.V, Map = lattice.Map, MapSize = lattice.MapSize, NavSource = TW.Nav.Source, NavCount = TW.Nav.Count,
		Step = lattice.Step, X0 = lattice.X0, Y0 = lattice.Y0, W = lattice.W, H = lattice.H, N = #lattice.Z, Built = lattice.Built })
	return head .. "\n" .. Ints(lattice.Start) .. Ints(lattice.Z) .. lattice.Cl .. lattice.E .. lattice.L
end

--- The lattice a cache's text holds, or nil. Fits(head) may refuse it by its first line, before the long part is read.
function VN.Decode(text, fits)
	local stop = text:find("\n", 1, true)
	local cache = stop and util.JSONToTable(text:sub(1, stop - 1))
	if type(cache) ~= "table" or fits and not fits(cache) then return nil end
	local n = cache.N
	for _, v in ipairs({ cache.W or false, cache.H or false, n or false }) do
		if type(v) ~= "number" or v < 0 or v % 1 ~= 0 or v > MAX_CELLS * 4 then return nil end
	end
	local columns = cache.W * cache.H + 1
	if #text ~= stop + (columns + n) * INT + n * 17 then return nil end
	local at = stop + 1
	cache.Start, at = ReadInts(text, at, columns)
	cache.Z, at = ReadInts(text, at, n)
	cache.Cl, cache.E, cache.L = text:sub(at, at + n - 1), text:sub(at + n, at + n * 9 - 1), text:sub(at + n * 9)
	return VN.ValidLayout(cache) and cache or nil
end

function VN.Save(lattice)
	file.CreateDir("tw/vnav")
	Stage("encode")
	local packed = VN.Pack(VN.Encode(lattice))
	Stage("write")
	file.Write(CachePath(), packed)
end

function VN.Pack(text)
	local out = { VN.PACK_MAGIC }
	for at = 1, #text, VN.PIECE do
		Stage("compress")
		local piece = util.Compress(text:sub(at, at + VN.PIECE - 1))
		out[#out + 1] = #piece .. "\n" .. piece
	end
	return table.concat(out)
end

--- The text of a cache file, or "" when it is damaged or of an older kind (the map's lanes are then built anew, once).
function VN.Unpack(raw)
	if raw:sub(1, #VN.PACK_MAGIC) ~= VN.PACK_MAGIC then return "" end
	local at, out = #VN.PACK_MAGIC + 1, {}
	while at <= #raw and #out < 512 do
		Stage("unpack")
		local _, stop, digits = raw:find("^(%d+)\n", at)
		local size = digits and tonumber(digits)
		if not size or stop + size > #raw then return "" end
		local text = util.Decompress(raw:sub(stop + 1, stop + size), VN.PIECE)
		if not text then return "" end
		out[#out + 1], at = text, stop + size + 1
	end
	return table.concat(out)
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
		if column % 2048 == 0 then Stage("check") end
		local firstIdx, endIdx = cache.Start[column], cache.Start[column + 1]
		if not (N(firstIdx) and N(endIdx) and endIdx >= firstIdx and endIdx - firstIdx <= MAX_LAYERS) then return false end
	end
	for i = 1, n do
		if i % 4096 == 0 then Stage("check") end
		if not N(cache.Z[i]) then return false end
	end
	return true
end

function VN.Load()
	local raw = file.Read(CachePath(), "DATA")
	-- Lanes are seeded from the general graph: a new navmesh (or other source) on this map means a better seed, so build
	-- once more (a few seconds, sliced) and cache that.
	local cache = raw and VN.Decode(VN.Unpack(raw), function(head)
		return head.V == VERSION and head.MapSize == file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME")
			and head.NavSource == TW.Nav.Source and type(head.NavCount) == "number" and math_abs(head.NavCount - TW.Nav.Count) <= TW.Nav.Count * 0.2
	end)
	if not cache then return false end
	VN.FromArrays(cache)
	-- Trust is keyed by node: it belongs to the build it was learned on.
	local trustFile = TW.LoadFile(TrustPath(), 8e6) or {}
	VN.Trust = {}
	if trustFile.Built == cache.Built and type(trustFile.T) == "table" then
		for k, v in pairs(trustFile.T) do
			local key, val = tonumber(k), tonumber(v)
			if key and val then VN.Trust[key] = math.Clamp(val, TRUST_MIN, TRUST_MAX) end
		end
	end
	TW.Print(string.format("[TW] vehicle lanes: loaded %dx%d columns of %d u, %d floors, from cache", cache.W, cache.H, cache.Step, VN.N))
	return true
end

function VN.SaveTrust()
	if not VN.TrustDirty then return end
	VN.TrustDirty = false
	TW.SaveFile(TrustPath(), { Built = VN.Built, T = VN.Trust })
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

--- Share of lane nodes a tank-sized hull (clearance class 4+, RADII[4]) fits: the map's room for armour, 0..1, or nil
--- before the lanes exist. Counted once per lane set (RoomyCache is cleared when lanes are built or loaded).
function VN.RoomyFrac()
	if VN.RoomyCache then return VN.RoomyCache end
	local clsBytes, n = VN.Cl, VN.N
	if not (clsBytes and n and n > 0) then return nil end
	local roomy = 0
	for i = 1, n do if string_byte(clsBytes, i) >= 4 then roomy = roomy + 1 end end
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

-- A search pauses between slices, so each one in progress has working tables of its own (shared ones let a second
-- search tear up the first one's path chain: "table overflow", the game frozen 50 s).
local Free, SGen = {}, 0

local function Scratch()
	local s = table.remove(Free)
	if s then return s end
	local push, pop = TW.Graph.Heap()
	return { Stamp = {}, GS = {}, Came = {}, Done = {}, Push = push, Pop = pop }
end

-- The avoid circles of one search as a function of a point: their centres copied to numbers once (reading a Vector's x
-- is an engine call) and sorted into squares as the search reaches them, so a step tests only the circles over it.
local AVOID_CELL = 640
function VN.AvoidScorer(avoid)
	local n, ax, ay, ar, aw, squares = #avoid, {}, {}, {}, {}, {}
	for i = 1, n do
		local entry = avoid[i]
		ax[i], ay[i], ar[i], aw[i] = entry[1].x, entry[1].y, entry[2], entry[3]
	end
	return function(x, y)
		local cx, cy = math_floor(x / AVOID_CELL), math_floor(y / AVOID_CELL)
		local key = cx * 65536 + cy
		local list = squares[key]
		if not list then
			list = {}
			local x0, y0 = cx * AVOID_CELL, cy * AVOID_CELL
			for i = 1, n do
				local dx, dy = math_max(x0 - ax[i], 0, ax[i] - x0 - AVOID_CELL), math_max(y0 - ay[i], 0, ay[i] - y0 - AVOID_CELL)
				if dx * dx + dy * dy < ar[i] then list[#list + 1] = i end -- in list order: the same sum as testing all
			end
			squares[key] = list
		end
		local penalty = 0
		for k = 1, #list do
			local i = list[k]
			local d2 = (x - ax[i]) ^ 2 + (y - ay[i]) ^ 2
			if d2 < ar[i] then penalty = penalty + aw[i] * (1 - d2 / ar[i]) end
		end
		return penalty
	end
end

local function Run(scratch, startNode, goalNode, need, avoid, maxIter, loss)
	local stamp, gs, came, done, pushValue, popValue = scratch.Stamp, scratch.GS, scratch.Came, scratch.Done, scratch.Push, scratch.Pop
	SGen = SGen + 1
	local gen, genAtStart = SGen, VN.Gen
	-- Pinned for this search: the lattice can be rebuilt while a search is paused between slices.
	local width, step, heights, trust, edgeCls, edgeFloors, nodeCol, start, off = VN.W, VN.Step, VN.Z, VN.Trust, VN.E, VN.L, VN.Col, VN.Start, VN.Off
	local now = CurTime()
	local tolls, tollAt = TW.Field.Tolls(loss, now), TW.Field.Toll
	local portals = Portals()
	local penalty = avoid and #avoid > 0 and VN.AvoidScorer(avoid)
	local gc = nodeCol[goalNode]
	local gx, gy = (gc - 1) % width, math_floor((gc - 1) / width)
	-- The block graph's driving distance (sv_vnav_coarse.lua) leads to the ramp or lift; it also knows at once that no
	-- lane leads there at all, which used to cost a whole flood.
	local guide = VN.Guide and VN.Guide(goalNode, need)
	if guide and guide(startNode) == math.huge then VN.LastIter = 0 return nil end
	local function H(i)
		local column = nodeCol[i]
		local dXc, dYc = math_abs((column - 1) % width - gx), math_abs(math_floor((column - 1) / width) - gy)
		local near = (math_max(dXc, dYc) + 0.4142 * math_min(dXc, dYc)) * step + math_abs(heights[i] - heights[goalNode])
		return guide and math_max(near, guide(i) * (1 + UNKNOWN_K + TIGHT_K)) or near -- what undriven, snug road costs: head along it
	end
	stamp[startNode], gs[startNode], came[startNode] = gen, 0, nil
	local size = pushValue(0, startNode, H(startNode))
	local iter = 0
	while size > 0 do
		local cur
		cur, size = popValue(size)
		if cur == goalNode then
			local out, n = {}, goalNode
			-- bounded: a corrupted chain once ran until the table overflowed and froze the game for 50 s
			while n and #out <= #heights do out[#out + 1] = n n = came[n] end
			for i = 1, math_floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
			VN.LastIter = iter
			return out
		end
		local fresh = done[cur] ~= gen -- a node queued again at a better cost is expanded once
		done[cur] = gen
		iter = iter + 1
		if iter > (maxIter or 60000) then break end
		if iter % 256 == 0 then
			Yield()
			if VN.Gen ~= genAtStart then return nil end
		end
		local gCost, curZ, curCol = gs[cur], heights[cur], nodeCol[cur]
		local base = (cur - 1) * 8
		for d = 1, fresh and 8 or 0 do
			local cls = string_byte(edgeCls, base + d) or 0
			local floorNo = cls >= need and (string_byte(edgeFloors, base + d) or 0) or 0
			local nbStart = floorNo > 0 and start[curCol + off[d]]
			local nb = nbStart and nbStart + floorNo - 1
			if nb and heights[nb] and done[nb] ~= gen then
				local trustVal = trust[d <= 4 and cur * 8 + d or nb * 8 + Opp(d)]
				do
					local len = step * DLEN[d]
					local mul = 1 + (trustVal == nil and UNKNOWN_K or (trustVal < 0 and -trustVal * FAIL_K or 0)) + (cls == need and TIGHT_K or 0)
					if trustVal and trustVal <= DROP_AT then mul = mul + DROPPED_K end
					mul = mul + math_abs(heights[nb] - curZ) / len * STEEP_K
					-- the field reads cost the most: only for a step that could still be the best (they only add)
					if (penalty or tolls[1]) and (stamp[nb] ~= gen or gCost + len * mul < gs[nb]) then
						local x, y = Center(nb)
						if penalty then mul = mul + penalty(x, y) end
						mul = mul + tollAt(tolls, x, y, now)
					end
					local newG = gCost + len * mul
					if stamp[nb] ~= gen or newG < gs[nb] then
						stamp[nb], gs[nb], came[nb] = gen, newG, cur
						size = pushValue(size, nb, newG + H(nb))
					end
				end
			end
		end
		for _, port in ipairs(fresh and portals and portals[cur] or {}) do
			local nb, newG = port.To, gCost + port.Cost
			if port.Cls >= need and heights[nb] and (stamp[nb] ~= gen or newG < gs[nb]) and (port.Lift.FailedUntil or 0) <= now then
				stamp[nb], gs[nb], came[nb] = gen, newG, cur
				size = pushValue(size, nb, newG + H(nb))
			end
		end
	end
	VN.LastIter = iter
	return nil
end

--- A* over the lattice for class Need, node S to node G. Returns the node list from start to goal, or nil.
function VN.Search(startNode, goalNode, need, avoid, maxIter, loss)
	local scratch = Scratch()
	local out = Run(scratch, startNode, goalNode, need, avoid, maxIter, loss)
	Free[#Free + 1] = scratch
	return out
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

--- True when the straight leg A-B crosses a solid thing a route goes round: an avoid circle marked flat (its 4th field:
--- wrecks, forts, base consoles, known mines). Danger areas only weigh the search.
function VN.Crosses(ax, ay, bx, by, avoid)
	local dx, dy = bx - ax, by - ay
	local len2 = math_max(dx * dx + dy * dy, 1)
	for i = 1, #avoid do
		local entry = avoid[i]
		if entry[4] then
			local t = math_max(0, math_min(1, ((entry[1].x - ax) * dx + (entry[1].y - ay) * dy) / len2))
			if (ax + dx * t - entry[1].x) ^ 2 + (ay + dy * t - entry[1].y) ^ 2 < entry[2] then return true end
		end
	end
	return false
end

--- Node list -> few long legs: each leg is as long as the lattice allows a straight drive (at most 24 nodes). From: where
--- the hull really is; the first leg is driven from there, not from the first node.
function VN.Smooth(cells, need, to, avoid, from)
	local out, legStart, i = {}, 1, 1
	local portals = Portals()
	while legStart < #cells do
		local far = legStart + 1
		for k = math_min(#cells, legStart + 24), legStart + 2, -1 do
			if VN.Straight(cells[legStart], cells[k], need) then
				local ax, ay = Center(cells[legStart])
				if legStart == 1 and from then ax, ay = from.x, from.y end
				local bx, by = Center(cells[k])
				if not (avoid and VN.Crosses(ax, ay, bx, by, avoid)) then far = k break end
			end
		end
		local port = far == legStart + 1 and PortalStep(portals, cells[legStart], cells[far])
		if port then TW.Lifts.Route(out, port) end
		local x, y = Center(cells[far])
		out[#out + 1] = Vector(x, y, VN.Z[cells[far]] + 8)
		legStart = far
		i = i + 1
		if i % 8 == 0 then Yield() end
	end
	if to then out[math_max(#out, 1)] = to end
	return out
end

-- Requests (same contract as TW.Nav.Request; falls back to it when the lattice cannot answer) -------------------------

VN.Queue = VN.Queue or {}

function VN.Request(requester, from, to, avoid, callback, opts)
	local need = opts and opts.Need
	if not (VN.Ready and need) then return TW.Nav.Request(requester, from, to, avoid, callback, opts) end
	-- A newer ask keeps the older one's place: sent to the back, a vehicle re-planning often was never answered.
	local at = #VN.Queue + 1
	for i = 1, #VN.Queue do if VN.Queue[i].Requester == requester then at = i break end end
	VN.Queue[at] = { Requester = requester, From = from, To = to, Avoid = avoid, Callback = callback, Opts = opts }
	if not TW.JobRunning("vnav_solve") then TW.Job("vnav_solve", VN.Drain) end
end

function VN.Drain()
	local stats = VN.Stats
	while #VN.Queue > 0 do
		local req = table.remove(VN.Queue, 1)
		local need = req.Opts.Need
		while coroutine.running() and VN.Coarse and not VN.Coarse(need) and TW.JobRunning("vnav_coarse" .. need) do coroutine.yield() end
		-- a vehicle knocked off the lanes (a verge, a steep bank) starts from the nearest one further out
		TW.JobNote("lane ends")
		local startNode, goalNode = VN.Nearest(req.From, need) or VN.Nearest(req.From, need, 6), VN.Nearest(req.To, need, 6)
		Yield()
		TW.JobNote("lane search")
		local cells = startNode and goalNode and (startNode == goalNode and { startNode } or VN.Search(startNode, goalNode, need, req.Avoid, nil, req.Opts.Loss))
		stats.Searches, stats.Iter = stats.Searches + 1, stats.Iter + (VN.LastIter or 0)
		Yield()
		if cells then
			TW.JobNote("lane smooth")
			local path = VN.Smooth(cells, need, req.To, req.Avoid, req.From)
			TW.JobNote("lane callback")
			req.Callback(path, "lane")
		else
			-- Off the lattice or no lane for this hull: the general graph still gives a route rather than none.
			stats.Fails, stats.Fallbacks = stats.Fails + 1, stats.Fallbacks + 1
			local why = not startNode and "NoStart" or (not goalNode and "NoGoal" or "NoRoute")
			stats[why] = (stats[why] or 0) + 1
			stats["Need" .. tostring(need)] = (stats["Need" .. tostring(need)] or 0) + 1
			TW.Nav.Request(req.Requester, req.From, req.To, req.Avoid, req.Callback, req.Opts)
		end
		Yield()
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------

local VNavCV = TW.CV.VNav

local function Lanes() TW.Job("vnav_build", function() if not VN.Load() then VN.Build() end end) end

hook.Add("TW_NavReady", "TW_VNav", function()
	if not VNavCV:GetBool() then return end
	VN.Ready = false
	Lanes()
end)

-- A reload over a lattice of an older build (installed before this file changed): load or build this one. The old lanes
-- keep serving until the new build is installed (the arrays have the same shape).
if VN.Ready and VN.Layout ~= VERSION then
	if TW.Nav and TW.Nav.Ready and VNavCV:GetBool() then Lanes() end
end

-- tw_vnav applies at once: off, routing leaves the lanes at the next request (sv_route.lua); on, load or build them.
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_vnav", function(_, _, new)
		if tonumber(new) ~= 0 and not VN.Ready and TW.Nav and TW.Nav.Ready and not TW.JobRunning("vnav_build") then
			Lanes()
		end
	end, "TW_VNav")
end

timer.Create("TW_VNavTrust", 60, 0, function() if VN.Ready then VN.SaveTrust() end end)

-- Debug: draw the lanes near the caller for 15 s, every floor (colour = clearance class; red = failed, green = proven).
concommand.Add("tw_vnav_draw", function(ply)
	if not TW.Allowed(ply, "debug") then return end
	if not VN.Ready then TW.MsgN("[TW] vehicle lanes not ready") return end
	local origin = IsValid(ply) and ply:GetPos() or Vector()
	local cx, cy = CellXY(origin.x, origin.y)
	local cols = { Color(120, 120, 120), Color(80, 200, 200), Color(80, 140, 255), Color(255, 220, 60), Color(255, 255, 255) }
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
	TW.MsgN(string.format("[TW] vehicle lanes drawn around you (step %d u, %d searches, %d fallbacks)", VN.Step, VN.Stats.Searches, VN.Stats.Fallbacks))
end, nil, "Dev: draw the vehicle lanes around you for a while (debug overlay, listen/singleplayer).")

concommand.Add("tw_vnav_rebuild", function(ply)
	if not TW.Allowed(ply, "destructive") then return end
	VN.Ready = false
	TW.Job("vnav_build", VN.Build)
end, nil, "Rebuild the vehicle lanes for this map (cached afterwards).")
