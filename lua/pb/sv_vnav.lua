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
	local c = VN.Col[i]
	local cx, cy = (c - 1) % VN.W, math_floor((c - 1) / VN.W)
	return (cx + VN.X0 + 0.5) * VN.Step, (cy + VN.Y0 + 0.5) * VN.Step
end
local function EdgeClass(i, d) return string_byte(VN.E, (i - 1) * 8 + d) or 0 end
local function Neighbor(i, d)
	local l = string_byte(VN.L, (i - 1) * 8 + d) or 0
	if l == 0 then return nil end
	local st = VN.Start[VN.Col[i] + VN.Off[d]]
	return st and st + l - 1
end
local function EdgeKey(i, d)
	if d <= 4 then return i * 8 + d end
	local j = Neighbor(i, d)
	return j and j * 8 + Opp(d)
end
--- The floor of column C under height Z: the highest floor at or a little above Z, else the lowest one over it.
local function Floor(c, z)
	local st = VN.Start
	local best, bestS
	for i = st[c], st[c + 1] - 1 do
		local dz = z - VN.Z[i]
		local s = dz >= -64 and dz or 1000 - dz
		if not bestS or s < bestS then best, bestS = i, s end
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
function VN.FromArrays(t)
	VN.Step, VN.X0, VN.Y0, VN.W, VN.H = t.Step, t.X0, t.Y0, t.W, t.H
	VN.Start, VN.Z, VN.Cl, VN.E, VN.L = t.Start, t.Z, t.Cl, t.E, t.L
	local col = {}
	for c = 1, t.W * t.H do
		for i = t.Start[c], t.Start[c + 1] - 1 do col[i] = c end
	end
	VN.Col, VN.N, VN.RoomyCache = col, #t.Z, nil
	VN.Off = {}
	for d = 1, 8 do VN.Off[d] = DX[d] + DY[d] * t.W end
	VN.Built, VN.Layout = t.Built, VERSION
	VN.Gen = (VN.Gen or 0) + 1
	VN.Ready = true
end

--- Nearest drivable node to Pos for class Need: in Pos's own column, else the closest within Rings, at a height near
--- Pos (the floor under Pos first when a column has several).
function VN.Nearest(pos, need, rings)
	if not VN.Ready or not PB.Nav.InWorld(pos) then return nil end
	local cx, cy = CellXY(pos.x, pos.y)
	local st, z = VN.Start, VN.Z
	local best, bestD
	for r = 0, rings or 3 do
		for ox = -r, r do
			for oy = -r, r do
				if math_max(math_abs(ox), math_abs(oy)) == r then
					local c = ColIndex(cx + ox, cy + oy)
					if c then
						for i = st[c], st[c + 1] - 1 do
							local dz = pos.z - z[i]
							if math_abs(dz) < 220 and (string_byte(VN.Cl, i) or 0) >= need then
								local d = (ox * ox + oy * oy) * 1000 + (dz >= -64 and dz or 1000 - dz)
								if not bestD or d < bestD then best, bestD = i, d end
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
for K, R in ipairs(RADII) do Mins[K], Maxs[K] = Vector(-R, -R, 0), Vector(R, R, 64) end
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
	local o = GTr.output
	if o.StartSolid and (up or 110) > 60 then
		TA:SetUnpacked(x, y, zHint + 60)
		util.TraceLine(GTr)
		Counted()
	end
	if not o.Hit or o.StartSolid or o.HitNormal.z < 0.72 then return nil end
	return o.HitPos.z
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
function VN.RingDry(x, y, z, r)
	if PB.Nav and PB.Nav.HasWater == false then return true end
	for d = 0, 3 do
		local a = d * math.pi / 2
		local rx, ry = x + math.cos(a) * r, y + math.sin(a) * r
		RingP:SetUnpacked(rx, ry, z + 24)
		if WaterAt(RingP) then return false end
		RingP:SetUnpacked(rx, ry, z - 72)
		if WaterAt(RingP) then
			RingA:SetUnpacked(rx, ry, z + 24)
			RingB:SetUnpacked(rx, ry, z - 240)
			RingTr.start, RingTr.endpos = RingA, RingB
			local o = util.TraceLine(RingTr) or RingTr.output
			local gz = (o.Hit and not o.StartSolid) and o.HitPos.z or (z - 72)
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
		local p = nav.Pos[n]
		if nav.InWorld(p) then
			minX, minY, maxX, maxY = math_min(minX, p.x), math_min(minY, p.y), math_max(maxX, p.x), math_max(maxY, p.y)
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
	local qc, qz, qh, qt = {}, {}, 1, 0
	local nodes = 0
	local function Offer(c, z)
		local f = floors[c]
		if f and (#f >= MAX_LAYERS or Near(f, z, NEAR_FLOOR)) then return end
		if misses[c] and Near(misses[c], z, 40) then return end
		qt = qt + 1
		qc[qt], qz[qt] = c, z
	end
	for node = 1, nav.Count do
		local p = nav.Pos[node]
		if nav.InWorld(p) then
			local cx, cy = math_floor(p.x / step) - x0, math_floor(p.y / step) - y0
			Offer(cy * w + cx + 1, p.z)
		end
	end
	Yield()
	while qh <= qt and nodes < MAX_NODES do
		local c, zh = qc[qh], qz[qh]
		qc[qh], qz[qh] = nil, nil
		qh = qh + 1
		local f = floors[c]
		if not (f and (#f >= MAX_LAYERS or Near(f, zh, SAME_FLOOR))) then
			local cx, cy = (c - 1) % w, math_floor((c - 1) / w)
			local x, y = (cx + x0 + 0.5) * step, (cy + y0 + 0.5) * step
			local g = Ground(x, y, zh, up)
			-- Water deeper than a hull's belly drowns engines and floats tanks off their tracks: not a lane.
			if g then TA:SetUnpacked(x, y, g + 24) if bit.band(util.PointContents(TA), CONTENTS_WATER) ~= 0 then g = nil end end
			local k = 0
			if g and not (f and Near(f, g, SAME_FLOOR)) then
				while k < #RADII and Fits(x, y, g, k + 1) and VN.RingDry(x, y, g, RADII[k + 1]) do k = k + 1 end
			end
			if k > 0 then
				f = f or {}
				floors[c], classes[c] = f, classes[c] or {}
				f[#f + 1], classes[c][#f + 1] = g, k
				nodes = nodes + 1
				for d = 1, 8 do
					local nx, ny = cx + DX[d], cy + DY[d]
					if nx >= 0 and ny >= 0 and nx < w and ny < h then Offer(ny * w + nx + 1, g) end
				end
			elseif not (g and f and Near(f, g, SAME_FLOOR)) then
				local m = misses[c] or {}
				misses[c] = m
				if #m < 8 then m[#m + 1] = zh end
			end
		end
	end
	return floors, classes

end

--- Node ids: columns in order, floors lowest first. Start[c] = the column's first id (Start[ncol + 1] closes the list).
local function OrderNodes(floors, classes, ncol)
	-- Nodes: columns in order, floors lowest first.
	local start, z, cl, col = {}, {}, {}, {}
	local n = 0
	for c = 1, ncol do
		start[c] = n + 1
		local f = floors[c]
		if f then
			local order = {}
			for m = 1, #f do order[m] = m end
			table.sort(order, function(a, b) return f[a] < f[b] end)
			for _, m in ipairs(order) do
				n = n + 1
				z[n], cl[n], col[n] = f[m], classes[c][m], c
			end
		end
	end
	start[ncol + 1] = n + 1
	return start, z, cl, col, n

end

--- Edges: from each node in directions 1..4 to the neighbouring column's floor nearest in height that the hull sweeps
--- to; the reverse edge is written too. A floor whose reverse slot is taken by a closer-height floor stays unlinked.
local function LinkEdges(start, z, cl, col, n, step, x0, y0, w, h)
	local e, l, slotDz = {}, {}, {}
	for i = 1, n * 8 do e[i], l[i] = 0, 0 end
	local edges = 0
	for i = 1, n do
		local za, c = z[i], col[i]
		local cx, cy = (c - 1) % w, math_floor((c - 1) / w)
		local ax, ay = (cx + x0 + 0.5) * step, (cy + y0 + 0.5) * step
		for d = 1, 4 do
			local nx, ny = cx + DX[d], cy + DY[d]
			if nx >= 0 and ny >= 0 and nx < w and ny < h then
				local nc = ny * w + nx + 1
				local len = step * DLEN[d]
				local bx, by = (nx + x0 + 0.5) * step, (ny + y0 + 0.5) * step
				local cands = {}
				for j = start[nc], start[nc + 1] - 1 do
					if math_abs(z[j] - za) <= len * 0.6 then cands[#cands + 1] = j end
				end
				table.sort(cands, function(a, b) return math_abs(z[a] - za) < math_abs(z[b] - za) end)
				for _, j in ipairs(cands) do
					local zb, dz = z[j], math_abs(z[j] - za)
					local back = (j - 1) * 8 + Opp(d)
					if e[back] == 0 or slotDz[back] > dz then
						local g = Ground((ax + bx) * 0.5, (ay + by) * 0.5, (za + zb) * 0.5)
						local k = 0
						if g and math_abs(g - (za + zb) * 0.5) < SAME_FLOOR then
							for kk = math_min(cl[i], cl[j]), 1, -1 do
								if Sweeps(ax, ay, za, bx, by, zb, kk) then k = kk break end
							end
						end
						if k > 0 then
							if e[back] ~= 0 then -- unlink the farther floor that held this slot
								local old = start[c] + l[back] - 1
								e[(old - 1) * 8 + d], l[(old - 1) * 8 + d] = 0, 0
								edges = edges - 1
							end
							e[(i - 1) * 8 + d], l[(i - 1) * 8 + d] = k, j - start[nc] + 1
							e[back], l[back], slotDz[back] = k, i - start[c] + 1, dz
							edges = edges + 1
							break
						end
					end
				end
			end
		end
	end
	return e, l, edges
end

--- The lattice as the cache stores it (byte strings for classes and edges) and the number of columns with more than
--- one floor.
local function Pack(start, z, cl, e, l, n, step, x0, y0, w, h, ncol)
	local eB, lB, clB = {}, {}, {}
	for i = 1, n * 8 do eB[i], lB[i] = string.char(e[i]), string.char(l[i]) end
	for i = 1, n do clB[i] = string.char(cl[i]) end
	local layered = 0
	for c = 1, ncol do if start[c + 1] - start[c] > 1 then layered = layered + 1 end end
	return { V = VERSION, Map = game.GetMap(), MapSize = file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME"), Step = step,
		X0 = x0, Y0 = y0, W = w, H = h, Start = start, Z = z, Cl = table.concat(clB), E = table.concat(eB), L = table.concat(lB),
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
	local start, z, cl, col, n = OrderNodes(floors, classes, ncol)
	floors, classes = nil, nil
	Yield()
	local e, l, edges = LinkEdges(start, z, cl, col, n, step, x0, y0, w, h)
	local t, layered = Pack(start, z, cl, e, l, n, step, x0, y0, w, h, ncol)
	VN.Trust = {}
	VN.FromArrays(t)
	VN.Save(t)
	VN.Stats.BuildS, VN.Stats.Cells, VN.Stats.Edges, VN.Stats.Layered = SysTime() - t0, n, edges, layered
	print(string.format("[PB] vehicle lanes: %dx%d columns of %d u, %d floors (%d columns with more than one), %d edges, built in %.1f s (cached)",
		w, h, step, n, layered, edges, SysTime() - t0))
end

-- Cache --------------------------------------------------------------------------------------------------------------

local function CachePath() return "pb/vnav/" .. game.GetMap() .. ".dat" end
local function TrustPath() return "pb/vnav/" .. game.GetMap() .. "_trust.txt" end

function VN.Save(t)
	file.CreateDir("pb/vnav")
	local z = {}
	for i = 1, #t.Z do z[i] = math_floor(t.Z[i] + 0.5) end
	local out = { V = t.V, Map = t.Map, MapSize = t.MapSize, NavSource = PB.Nav.Source, NavCount = PB.Nav.Count, Step = t.Step, X0 = t.X0, Y0 = t.Y0, W = t.W, H = t.H,
		Start = t.Start, Z = z, Built = t.Built,
		Cl = util.Base64Encode(t.Cl, true), E = util.Base64Encode(t.E, true), L = util.Base64Encode(t.L, true) }
	file.Write(CachePath(), util.Compress(util.TableToJSON(out)))
end

--- True when a decoded cache has a sane, self-consistent layout (an untrusted file must not drive a huge loop or index
--- outside the lattice).
function VN.ValidLayout(t)
	local function N(x) return type(x) == "number" and x == x and x > -1e7 and x < 1e7 end
	if not (N(t.W) and N(t.H) and N(t.Step) and N(t.X0) and N(t.Y0) and t.W >= 1 and t.H >= 1 and t.Step > 0
		and t.W * t.H <= MAX_CELLS * 4 and type(t.Start) == "table" and type(t.Z) == "table"
		and type(t.Cl) == "string" and type(t.E) == "string" and type(t.L) == "string") then return false end
	local ncol, n = t.W * t.H, #t.Z
	if n > MAX_NODES or #t.Cl ~= n or #t.E ~= n * 8 or #t.L ~= n * 8 or t.Start[1] ~= 1 or t.Start[ncol + 1] ~= n + 1 then return false end
	for c = 1, ncol do
		local a, b = t.Start[c], t.Start[c + 1]
		if not (N(a) and N(b) and b >= a and b - a <= MAX_LAYERS) then return false end
	end
	for i = 1, n do if not N(t.Z[i]) then return false end end
	return true
end

function VN.Load()
	local raw = file.Read(CachePath(), "DATA")
	local t = raw and util.JSONToTable(util.Decompress(raw) or "")
	if not t or t.V ~= VERSION or t.MapSize ~= file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME") then return false end
	-- Lanes are seeded from the general graph: a new navmesh (or other source) on this map means a better seed, so build
	-- once more (a few seconds, sliced) and cache that.
	if t.NavSource and (t.NavSource ~= PB.Nav.Source or math.abs((t.NavCount or 0) - PB.Nav.Count) > PB.Nav.Count * 0.2) then return false end
	if type(t.Cl) ~= "string" or type(t.E) ~= "string" or type(t.L) ~= "string" then return false end
	t.Cl, t.E, t.L = util.Base64Decode(t.Cl), util.Base64Decode(t.E), util.Base64Decode(t.L)
	if not (t.Cl and t.E and t.L and VN.ValidLayout(t)) then return false end
	VN.FromArrays(t)
	-- Trust is keyed by node: it belongs to the build it was learned on.
	local tr = util.JSONToTable(file.Read(TrustPath(), "DATA") or "") or {}
	VN.Trust = {}
	if type(tr) == "table" and tr.Built == t.Built and type(tr.T) == "table" then
		for k, v in pairs(tr.T) do
			local key, val = tonumber(k), tonumber(v)
			if key and val then VN.Trust[key] = math.Clamp(val, TRUST_MIN, TRUST_MAX) end
		end
	end
	print(string.format("[PB] vehicle lanes: loaded %dx%d columns of %d u, %d floors, from cache", t.W, t.H, t.Step, VN.N))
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
function VN.Drove(pa, pb_)
	if not VN.Ready then return end
	local i, j = NodeAt(pa.x, pa.y, pa.z), NodeAt(pb_.x, pb_.y, pb_.z)
	if not (i and j) or i == j then return end
	local d = DirBetween(i, j)
	if not d or EdgeClass(i, d) == 0 then return end
	local k = EdgeKey(i, d)
	VN.Trust[k] = math_min((VN.Trust[k] or 0) + 1, TRUST_MAX)
	VN.TrustDirty = true
end

--- A vehicle wedged at Pos facing Fwd: the edge it was trying counts against itself.
--- Share of lane nodes a tank-sized hull (clearance class 3+, RADII[3]) fits: the map's room for armour, 0..1, or nil
--- before the lanes exist. Counted once per lane set (RoomyCache is cleared when lanes are built or loaded).
function VN.RoomyFrac()
	if VN.RoomyCache then return VN.RoomyCache end
	local cl, n = VN.Cl, VN.N
	if not (cl and n and n > 0) then return nil end
	local roomy = 0
	for i = 1, n do if string_byte(cl, i) >= 3 then roomy = roomy + 1 end end
	VN.RoomyCache = roomy / n
	return VN.RoomyCache
end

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
	local p = 0
	for i = 1, #avoid do
		local a = avoid[i]
		local d2 = (x - a[1].x) ^ 2 + (y - a[1].y) ^ 2
		if d2 < a[2] then p = p + a[3] * (1 - d2 / a[2]) end
	end
	return p
end

--- A* over the lattice for class Need, node S to node G. Returns the node list from start to goal, or nil.
function VN.Search(s, g, need, avoid, maxIter, loss)
	SGen = SGen + 1
	local gen, gen0 = SGen, VN.Gen
	-- Pinned for this search: the lattice can be rebuilt while a search is paused between slices.
	local w, step, z, trust, e, lB, col, start, off = VN.W, VN.Step, VN.Z, VN.Trust, VN.E, VN.L, VN.Col, VN.Start, VN.Off
	local fValue, now = PB.Field, CurTime()
	local stuck, lossC, fRead, lossK = fValue.Ch.stuck, loss and fValue.Ch[loss], fValue.Read, fValue.LOSS_K
	local trap = fValue.Ch.trap
	local gc = col[g]
	local gx, gy = (gc - 1) % w, math_floor((gc - 1) / w)
	local function H(i)
		local c = col[i]
		local dXc, dYc = math_abs((c - 1) % w - gx), math_abs(math_floor((c - 1) / w) - gy)
		return (math_max(dXc, dYc) + 0.4142 * math_min(dXc, dYc)) * step + math_abs(z[i] - z[g])
	end
	Stamp[s], GS[s], Came[s] = gen, 0, nil
	local size = Push(0, s, H(s))
	local iter = 0
	while size > 0 do
		local cur
		cur, size = Pop(size)
		if cur == g then
			local out, n = {}, g
			while n do out[#out + 1] = n n = Came[n] end
			for i = 1, math_floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
			VN.LastIter = iter
			return out
		end
		iter = iter + 1
		if iter > (maxIter or 60000) then break end
		if iter % 256 == 0 then
			Yield()
			if VN.Gen ~= gen0 then return nil end
		end
		local cg, zc, cc = GS[cur], z[cur], col[cur]
		local base = (cur - 1) * 8
		for d = 1, 8 do
			local k = string_byte(e, base + d) or 0
			local lay = k >= need and (string_byte(lB, base + d) or 0) or 0
			local st = lay > 0 and start[cc + off[d]]
			local nb = st and st + lay - 1
			if nb and z[nb] then
				local t = trust[d <= 4 and cur * 8 + d or nb * 8 + Opp(d)]
				if not (t and t <= DROP_AT) then
					local len = step * DLEN[d]
					local mul = 1 + (t == nil and UNKNOWN_K or (t < 0 and -t * FAIL_K or 0)) + (k == need and TIGHT_K or 0)
					mul = mul + math_abs(z[nb] - zc) / len * STEEP_K
					if (avoid and #avoid > 0) or stuck or trap or lossC then
						local x, y = Center(nb)
						if avoid then mul = mul + AvoidPenalty(x, y, avoid) end
						if stuck then mul = mul + fRead(stuck, x, y, now) end
						if trap then mul = mul + fRead(trap, x, y, now) end
						if lossC then mul = mul + lossK * fRead(lossC, x, y, now) end
					end
					local tg = cg + len * mul
					if Stamp[nb] ~= gen or tg < GS[nb] then
						Stamp[nb], GS[nb], Came[nb] = gen, tg, cur
						size = Push(size, nb, tg + H(nb))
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
	local l = math_sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local steps = math.ceil(l / (VN.Step * 0.5))
	local w = VN.W
	local prev = a
	for s = 1, steps do
		local f = s / steps
		local cx, cy = CellXY(ax + (bx - ax) * f, ay + (by - ay) * f)
		local c = ColIndex(cx, cy)
		if not c then return false end
		local pc = VN.Col[prev]
		if c ~= pc then
			local dx, dy = cx - (pc - 1) % w, cy - math_floor((pc - 1) / w)
			local d
			for k = 1, 8 do if DX[k] == dx and DY[k] == dy then d = k break end end
			if not d or EdgeClass(prev, d) < need then return false end
			local key = EdgeKey(prev, d)
			local t = key and VN.Trust[key]
			if t and t < 0 then return false end
			prev = Neighbor(prev, d)
			if not prev then return false end
		end
	end
	return prev == b
end

--- Node list -> few long legs: each leg is as long as the lattice allows a straight drive (at most 24 nodes).
function VN.Smooth(cells, need, to)
	local out, a, i = {}, 1, 1
	while a < #cells do
		local far = a + 1
		for k = math_min(#cells, a + 24), a + 2, -1 do
			if VN.Straight(cells[a], cells[k], need) then far = k break end
		end
		local x, y = Center(cells[far])
		out[#out + 1] = Vector(x, y, VN.Z[cells[far]] + 8)
		a = far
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
	local st = VN.Stats
	while #VN.Queue > 0 do
		local req = table.remove(VN.Queue, 1)
		local need = req.Opts.Need
		local s, g = VN.Nearest(req.From, need), VN.Nearest(req.To, need, 6)
		local cells = s and g and (s == g and { s } or VN.Search(s, g, need, req.Avoid, nil, req.Opts.Loss))
		st.Searches, st.Iter = st.Searches + 1, st.Iter + (VN.LastIter or 0)
		if cells then
			req.Callback(VN.Smooth(cells, need, req.To), "lane")
		else
			-- Off the lattice or no lane for this hull: the general graph still gives a route rather than none.
			st.Fails, st.Fallbacks = st.Fails + 1, st.Fallbacks + 1
			local why = not s and "NoStart" or (not g and "NoGoal" or "NoRoute")
			st[why] = (st[why] or 0) + 1
			st["Need" .. tostring(need)] = (st["Need" .. tostring(need)] or 0) + 1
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
	local p = IsValid(ply) and ply:GetPos() or Vector()
	local cx, cy = CellXY(p.x, p.y)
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
						local t = VN.Trust[EdgeKey(i, d)]
						local c = t and (t < 0 and Color(255, 40, 40) or Color(40, 255, 80)) or cols[k]
						debugoverlay.Line(Vector(ax, ay, VN.Z[i] + 12), Vector(bx, by, VN.Z[j] + 12), 15, c, true)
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
