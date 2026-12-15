-- Convex bodies from flat faces. A plane is { n = unit normal pointing out, h = distance }: inside is n . p <= h.
-- Frame: x across, y up, z forward, metres.
local Geom = {}

local abs, atan2, max, min, sqrt = math.abs, math.atan2, math.max, math.min, math.sqrt

local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function Sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function Cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
Geom.Dot = Dot

--- How far the boxes { x0, x1, y0, y1, z0, z1 } reach in direction n: where a face with that normal first touches them.
function Geom.Reach(boxes, n)
	local best = -math.huge
	for _, b in ipairs(boxes) do
		local s = n[1] * (n[1] > 0 and b[2] or b[1]) + n[2] * (n[2] > 0 and b[4] or b[3]) + n[3] * (n[3] > 0 and b[6] or b[5])
		best = max(best, s)
	end
	return best
end

--- The body inside all planes: { v, faces = { { plane, loop, area } } }, or nil if they enclose nothing.
function Geom.Body(planes)
	local verts, count = {}, #planes
	for i = 1, count do
		for j = i + 1, count do
			local a, b = planes[i], planes[j]
			local ab = Cross(a.n, b.n)
			if Dot(ab, ab) > 1e-8 then
				for k = j + 1, count do
					local c = planes[k]
					local det = Dot(ab, c.n)
					if abs(det) > 1e-6 then
						local bc, ca = Cross(b.n, c.n), Cross(c.n, a.n)
						local p = {}
						for x = 1, 3 do p[x] = (a.h * bc[x] + b.h * ca[x] + c.h * ab[x]) / det end
						local ok = true
						for m = 1, count do
							if Dot(planes[m].n, p) > planes[m].h + 1e-5 then ok = false break end
						end
						for _, q in ipairs(ok and verts or {}) do
							if abs(q[1] - p[1]) + abs(q[2] - p[2]) + abs(q[3] - p[3]) < 1e-4 then ok = false break end
						end
						if ok then verts[#verts + 1] = p end
					end
				end
			end
		end
	end
	if #verts < 4 then return nil end
	local faces = {}
	for _, plane in ipairs(planes) do
		local loop = {}
		for _, p in ipairs(verts) do
			if abs(Dot(plane.n, p) - plane.h) < 2e-5 then loop[#loop + 1] = p end
		end
		if #loop >= 3 then
			local c = { 0, 0, 0 }
			for _, p in ipairs(loop) do for x = 1, 3 do c[x] = c[x] + p[x] / #loop end end
			local u = Sub(loop[1], c)
			local w = Cross(plane.n, u)
			table.sort(loop, function(p, q)
				local a, b = Sub(p, c), Sub(q, c)
				return atan2(Dot(a, w), Dot(a, u)) < atan2(Dot(b, w), Dot(b, u))
			end)
			local sum = { 0, 0, 0 }
			for i = 1, #loop do
				local k = Cross(Sub(loop[i], c), Sub(loop[i % #loop + 1], c))
				for x = 1, 3 do sum[x] = sum[x] + k[x] end
			end
			faces[#faces + 1] = { plane = plane, loop = loop, area = sqrt(Dot(sum, sum)) / 2 }
		end
	end
	return { v = verts, faces = faces }
end

--- The outline { x, z } of the body of planes cut level at height y.
function Geom.Level(planes, y)
	local poly = { { -9, -9 }, { 9, -9 }, { 9, 9 }, { -9, 9 } }
	for _, p in ipairs(planes) do
		local nx, nz, h = p.n[1], p.n[3], p.h - p.n[2] * y
		local out = {}
		for i = 1, #poly do
			local a, b = poly[i], poly[i % #poly + 1]
			local da, db = a[1] * nx + a[2] * nz - h, b[1] * nx + b[2] * nz - h
			if da <= 1e-9 then out[#out + 1] = a end
			if (da < -1e-9 and db > 1e-9) or (da > 1e-9 and db < -1e-9) then
				local f = da / (da - db)
				out[#out + 1] = { a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f }
			end
		end
		poly = out
		if #poly < 3 then return {} end
	end
	return poly
end

return Geom
