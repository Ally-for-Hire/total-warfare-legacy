-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The builder, step 3: the armour is the cheapest convex wrap of the parts. Seen from the side the wrap is the convex hull
-- of every box's corners, so a slope appears where the parts under it are lower; each edge becomes a plate as thick as the
-- threat needs at that angle (a plate at angle a from upright shows 1/cos a of itself to a level shot, so it needs cos a of
-- the thickness); the two sides close it. Every plate is a convex prism, so plates meet and never overlap. Pure Lua.
TW = TW or {}
local B = TW.Builder or {}
TW.Builder = B

local max, min, abs, sqrt = math.max, math.min, math.abs, math.sqrt
local KG_PER_INCH3 = 7.84 * 0.016387 -- RHA (ACF's density, g/cm3)
local SNAP, CLEAR = 1, 0.5

local function Cross(o, a, b) return (a.z - o.z) * (b.y - o.y) - (a.y - o.y) * (b.z - o.z) end

--- The convex hull of side-view points { z, y }, anticlockwise (z right, y up), no two closer than SNAP.
function B.Wrap(points)
	table.sort(points, function(a, b)
		if a.z ~= b.z then return a.z < b.z end
		return a.y < b.y
	end)
	local out = {}
	local function Half(from, to, step)
		local start = #out + 1
		for i = from, to, step do
			local p = points[i]
			while #out > start and Cross(out[#out - 1], out[#out], p) <= 1e-6 do out[#out] = nil end
			out[#out + 1] = p
		end
		out[#out] = nil
	end
	Half(1, #points, 1)
	Half(#points, 1, -1)
	local kept = {}
	for _, p in ipairs(out) do
		local last = kept[#kept]
		if not last or (p.z - last.z) ^ 2 + (p.y - last.y) ^ 2 >= SNAP * SNAP then kept[#kept + 1] = p end
	end
	return kept
end

-- Each edge's outward normal and its plate's thickness in units.
local function Edges(poly, mm, noBelly)
	local edges, floor = {}, math.huge
	for _, p in ipairs(poly) do floor = min(floor, p.y) end
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		local dz, dy = b.z - a.z, b.y - a.y
		local length = sqrt(dz * dz + dy * dy)
		local nz, ny = dy / length, -dz / length
		local t = max(mm.front * max(nz, 0), mm.rear * max(-nz, 0), mm.roof * max(ny, 0), mm.belly * max(-ny, 0), B.MIN_MM)
		-- the turret's floor is open over the ring; an overhang's underside, however slight its slope, is not the floor
		if noBelly and ny < -0.99 and a.y < floor + 0.1 and b.y < floor + 0.1 then t = 0 end
		edges[i] = { a = a, b = b, nz = nz, ny = ny, t = t / B.MM }
	end
	return edges
end

-- The polygon with every edge moved out by its plate: vertex i joins edge i-1 and edge i.
local function Grow(edges)
	local out = {}
	for i, e in ipairs(edges) do
		local p = edges[(i - 2) % #edges + 1]
		local det = p.nz * e.ny - p.ny * e.nz
		local c1 = p.nz * e.a.z + p.ny * e.a.y + p.t
		local c2 = e.nz * e.a.z + e.ny * e.a.y + e.t
		if abs(det) < 0.05 then
			out[i] = { z = e.a.z + e.nz * e.t, y = e.a.y + e.ny * e.t }
		else
			out[i] = { z = (c1 * e.ny - c2 * p.ny) / det, y = (p.nz * c2 - e.nz * c1) / det }
		end
	end
	return out
end

-- The part of a convex polygon between z = lo and z = hi.
local function Clip(poly, lo, hi)
	for _, cut in ipairs({ { lo, 1 }, { hi, -1 } }) do
		local at, sign, out = cut[1], cut[2], {}
		for i = 1, #poly do
			local a, b = poly[i], poly[i % #poly + 1]
			local da, db = (a.z - at) * sign, (b.z - at) * sign
			if da >= 0 then out[#out + 1] = a end
			if da * db < 0 then
				local s = da / (da - db)
				out[#out + 1] = { z = a.z + (b.z - a.z) * s, y = a.y + (b.y - a.y) * s }
			end
		end
		poly = out
		if #poly < 3 then return nil end
	end
	return poly
end

local function Area(poly)
	local sum = 0
	for i = 1, #poly do
		local a, b = poly[i], poly[i % #poly + 1]
		sum = sum + a.z * b.y - b.z * a.y
	end
	return abs(sum) / 2
end

-- Corners nearer than this become one: starfall_prop refuses a whole prop, without a word, over two vertices within 0.2.
local WELD = 0.3

local function Weld(poly)
	local out = {}
	for _, p in ipairs(poly) do
		local clear = true
		for _, q in ipairs(out) do
			if (p.z - q.z) ^ 2 + (p.y - q.y) ^ 2 < WELD * WELD then clear = false break end
		end
		if clear then out[#out + 1] = p end
	end
	return out
end

-- One prism: a side-view polygon from x0 to x1.
local function Prism(shell, part, poly, x0, x1)
	if not poly or x1 - x0 < max(CLEAR, WELD) then return end
	poly = Weld(poly)
	if #poly < 3 or Area(poly) < 1 then return end
	local points = {}
	for _, x in ipairs({ x0, x1 }) do
		for _, p in ipairs(poly) do points[#points + 1] = { x = x, y = p.y, z = p.z } end
	end
	shell.slabs[#shell.slabs + 1] = { prop = part, points = points }
	shell.mass = shell.mass + Area(poly) * (x1 - x0) * KG_PER_INCH3
end

--- One body's armour into shell { slabs, mass }. spec: { part, points (side view), half (inner half width), mm (B.Armour),
--- thick = { z0, z1 } (the crew bay, where the sides hold the arc),
--- open = no belly }. Returns the outer outline and the outer half width.
function B.Armoured(shell, spec)
	local inner = B.Wrap(spec.points)
	local edges = Edges(inner, spec.mm, spec.open)
	local outer = Grow(edges)
	local half, mm = spec.half, spec.mm
	for i, e in ipairs(edges) do
		if e.t > 0 then
			local j = i % #edges + 1
			local quad = { e.a, e.b, outer[j], outer[i] }
			Prism(shell, spec.part, quad, -half, half)
		end
	end
	local thick, side, thin = spec.thick, mm.side / B.MM, B.MIN_MM / B.MM
	for _, run in ipairs({ { -math.huge, thick.z0, thin }, { thick.z0, thick.z1, side }, { thick.z1, math.huge, thin } }) do
		local poly = Clip(outer, run[1], run[2])
		Prism(shell, spec.part, poly, half, half + run[3])
		Prism(shell, spec.part, poly, -half - run[3], -half)
	end
	return outer, half + side
end

--- The side-view corners of boxes, lifted by lift, none below floor.
function B.Corners(parts, lift, floor)
	local points = {}
	for _, p in ipairs(parts) do
		local y0, y1 = max(p.y0 + lift, floor), max(p.y1 + lift, floor)
		for _, z in ipairs({ p.z0, p.z1 }) do
			points[#points + 1] = { z = z, y = y0 }
			points[#points + 1] = { z = z, y = y1 }
		end
	end
	return points
end

return B
