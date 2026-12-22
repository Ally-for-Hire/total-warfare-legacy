-- Traces against a map's own collision geometry with no game running: loads what solid.py wrote and answers
-- util.TraceLine, util.TraceHull and util.PointContents as the engine does for brushes and displacements.
-- Not modelled: static props, props, entities other than solid brush ones.
--   local solid = assert(loadfile("dev/tools/bench/solid.lua"))().Load("map.solid")   solid.Install(util)
local ffi = require("ffi")
local floor, abs, min, max = math.floor, math.abs, math.min, math.max
ffi.cdef [[
typedef struct { int32_t First, Num, Contents; float Lo[3], Hi[3]; } tw_brush;
typedef struct { float N[3], D, Sky; } tw_side;
typedef struct { float V[9]; } tw_tri;
typedef struct { float P[3]; } tw_point;
typedef struct { float N[3], D; int32_t Front, Back; } tw_node;
]]
local S = {}
CONTENTS_SOLID, CONTENTS_WATER, CONTENTS_LADDER = 0x1, 0x20, 0x20000000
MASK_SOLID_BRUSHONLY, MASK_NPCSOLID_BRUSHONLY = 0x400b, 0x2400b
local CELL = 256 -- brushes and triangles are filed by the squares they touch

function S.Load(path)
	local fh = assert(io.open(path, "rb"))
	local raw = fh:read("*a")
	fh:close()
	assert(raw:sub(1, 4) == "TWS2", "not a solid.py file")
	local base = ffi.cast("const char*", raw)
	local counts = ffi.cast("const int32_t*", base + 4)
	local nb, ns, nt, np, nn = counts[0], counts[1], counts[2], counts[3], counts[4]
	local at = 24
	local function Take(kind, n)
		local p = ffi.cast("const " .. kind .. "*", base + at)
		at = at + n * ffi.sizeof(kind)
		return p
	end
	local brushes, sides, tris, points = Take("tw_brush", nb), Take("tw_side", ns), Take("tw_tri", nt), Take("tw_point", np)
	local nodes = Take("tw_node", nn)
	local self = { Raw = raw, Spawns = {}, Brushes = nb, Tris = nt }
	for i = 0, np - 1 do self.Spawns[i + 1] = { points[i].P[0], points[i].P[1], points[i].P[2] } end

	-- Cells: ids of brushes (0 .. nb-1) and triangles (nb ...).
	local cells = {}
	local function File(id, x0, y0, x1, y1)
		for cx = floor(max(x0, -33000) / CELL), floor(min(x1, 33000) / CELL) do
			for cy = floor(max(y0, -33000) / CELL), floor(min(y1, 33000) / CELL) do
				local key = cx * 4096 + cy
				local cell = cells[key]
				if not cell then cell = {} cells[key] = cell end
				cell[#cell + 1] = id
			end
		end
	end
	for i = 0, nb - 1 do local b = brushes[i] File(i, b.Lo[0] - 1, b.Lo[1] - 1, b.Hi[0] + 1, b.Hi[1] + 1) end
	for i = 0, nt - 1 do
		local v = tris[i].V
		File(nb + i, min(v[0], v[3], v[6]) - 1, min(v[1], v[4], v[7]) - 1, max(v[0], v[3], v[6]) + 1, max(v[1], v[4], v[7]) + 1)
	end
	local seen, stamp = ffi.new("int32_t[?]", nb + nt), 0

	-- The trace under way: a box of half sizes E moving from its centre P by D.
	local px, py, pz, dx, dy, dz, ex, ey, ez
	local best, bestX, bestY, bestZ, bestSky, startSolid, allSolid, left

	local function Brush(b)
		local enter, leave, nx, ny, nz, sky, inside = -1, 1, 0, 0, 0, 0, true
		local out = false
		for s = b.First, b.First + b.Num - 1 do
			local side = sides[s]
			local ax, ay, az = side.N[0], side.N[1], side.N[2]
			local dist = side.D + abs(ax) * ex + abs(ay) * ey + abs(az) * ez
			local d1 = ax * px + ay * py + az * pz - dist
			local d2 = d1 + ax * dx + ay * dy + az * dz
			if d1 > 0 then
				inside = false
				if d2 >= d1 or d2 > 0 then return end
			end
			if d2 > 0 then out = true end
			if d1 > 0 or d2 > 0 then
				if d1 > d2 then
					local f = max(0, (d1 - 0.03125) / (d1 - d2))
					if f > enter then enter, nx, ny, nz, sky = f, ax, ay, az, side.Sky end
				else
					local f = (d1 + 0.03125) / (d1 - d2)
					if f < leave then leave = f end
				end
			end
		end
		if inside then
			startSolid = true
			if not out then allSolid, best = true, 0 else left = max(left, min(1, leave)) end
			return
		end
		if enter < leave and enter > -1 and enter < best then best, bestX, bestY, bestZ, bestSky = max(0, enter), nx, ny, nz, sky ~= 0 end
	end

	-- The moving box against a triangle: separating axes, each with the times it stops and starts separating them.
	local enterT, leaveT, hitX, hitY, hitZ
	local v
	local function Axis(ax, ay, az)
		local len = ax * ax + ay * ay + az * az
		if len < 1e-8 then return true end
		len = math.sqrt(len)
		ax, ay, az = ax / len, ay / len, az / len
		local a = ax * v[0] + ay * v[1] + az * v[2]
		local b = ax * v[3] + ay * v[4] + az * v[5]
		local c = ax * v[6] + ay * v[7] + az * v[8]
		local r = abs(ax) * ex + abs(ay) * ey + abs(az) * ez + 0.03125
		local lo, hi = min(a, b, c) - r, max(a, b, c) + r
		local p, d = ax * px + ay * py + az * pz, ax * dx + ay * dy + az * dz
		if abs(d) < 1e-9 then return p > lo and p < hi end
		local t0, t1, sign = (lo - p) / d, (hi - p) / d, -1
		if t0 > t1 then t0, t1, sign = t1, t0, 1 end
		if t0 > enterT then enterT, hitX, hitY, hitZ = t0, ax * sign, ay * sign, az * sign end
		if t1 < leaveT then leaveT = t1 end
		return enterT < leaveT
	end
	local function Tri(t)
		v = t.V
		enterT, leaveT = -1e9, 1e9
		local ux, uy, uz, wx, wy, wz = v[3] - v[0], v[4] - v[1], v[5] - v[2], v[6] - v[0], v[7] - v[1], v[8] - v[2]
		if not Axis(uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx) then return end
		if not (Axis(1, 0, 0) and Axis(0, 1, 0) and Axis(0, 0, 1)) then return end
		for e = 1, 3 do
			local a, b = (e - 1) * 3, e % 3 * 3
			local gx, gy, gz = v[b] - v[a], v[b + 1] - v[a + 1], v[b + 2] - v[a + 2]
			if not (Axis(0, -gz, gy) and Axis(gz, 0, -gx) and Axis(-gy, gx, 0)) then return end
		end
		if enterT > 1 or leaveT < 0 then return end
		if enterT < 0 then startSolid = true return end -- begins touching it: a surface has no inside to be stuck in
		if enterT < best then best, bestX, bestY, bestZ, bestSky = enterT, hitX, hitY, hitZ, false end
	end

	local function Run(t, mins, maxs)
		local a, b = t.start, t.endpos
		local ox, oy, oz = 0, 0, 0
		ex, ey, ez = 0, 0, 0
		if mins then
			ox, oy, oz = (mins.x + maxs.x) * 0.5, (mins.y + maxs.y) * 0.5, (mins.z + maxs.z) * 0.5
			ex, ey, ez = (maxs.x - mins.x) * 0.5, (maxs.y - mins.y) * 0.5, (maxs.z - mins.z) * 0.5
		end
		local ax, ay, az = a.x, a.y, a.z
		dx, dy, dz = b.x - ax, b.y - ay, b.z - az
		px, py, pz = ax + ox, ay + oy, az + oz
		best, bestX, bestY, bestZ, bestSky, startSolid, allSolid, left = 1, 0, 0, 0, false, false, false, 0
		local mask = t.mask or 0x400b
		stamp = stamp + 1
		local x0, x1 = min(px, px + dx) - ex, max(px, px + dx) + ex
		local y0, y1 = min(py, py + dy) - ey, max(py, py + dy) + ey
		local z0, z1 = min(pz, pz + dz) - ez, max(pz, pz + dz) + ez
		for cx = floor(x0 / CELL), floor(x1 / CELL) do
			for cy = floor(y0 / CELL), floor(y1 / CELL) do
				local cell = cells[cx * 4096 + cy]
				if cell then
					for i = 1, #cell do
						local id = cell[i]
						if seen[id] ~= stamp then
							seen[id] = stamp
							if id < nb then
								local br = brushes[id]
								if bit.band(br.Contents, mask) ~= 0 and br.Lo[0] <= x1 and br.Hi[0] >= x0 and br.Lo[1] <= y1 and br.Hi[1] >= y0 and br.Lo[2] <= z1 and br.Hi[2] >= z0 then Brush(br) end
							elseif bit.band(mask, 1) ~= 0 then Tri(tris[id - nb]) end
						end
					end
				end
			end
		end
		local o = t.output or {}
		o.Fraction, o.StartSolid, o.AllSolid, o.FractionLeftSolid = best, startSolid, allSolid, left
		o.Hit = best < 1 or allSolid
		o.HitWorld, o.HitSky = o.Hit, o.Hit and bestSky or false
		o.HitPos = Vector(ax + dx * best, ay + dy * best, az + dz * best)
		o.HitNormal = Vector(bestX, bestY, bestZ)
		o.Entity, o.StartPos = NULL, a
		return o
	end
	self.Line = function(t) return Run(t) end
	self.Hull = function(t) return Run(t, t.mins, t.maxs) end
	function self.Contents(p)
		local cell, out = cells[floor(p.x / CELL) * 4096 + floor(p.y / CELL)], 0
		for i = 1, cell and #cell or 0 do
			local id = cell[i]
			if id >= nb then break end
			local b, inside = brushes[id], true
			for s = b.First, b.First + b.Num - 1 do
				local side = sides[s]
				if side.N[0] * p.x + side.N[1] * p.y + side.N[2] * p.z > side.D then inside = false break end
			end
			if inside then out = bit.bor(out, b.Contents) end
		end
		local n = 0 -- the world's tree: outside the map is solid too
		while n >= 0 do
			local node = nodes[n]
			n = node.N[0] * p.x + node.N[1] * p.y + node.N[2] * p.z - node.D >= 0 and node.Front or node.Back
		end
		return n == -1 and bit.bor(out, 1) or out
	end
	function self.Install(util) util.TraceLine, util.TraceHull, util.PointContents = self.Line, self.Hull, self.Contents end
	return self
end

return S
