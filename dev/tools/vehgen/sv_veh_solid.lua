-- A part drawn in slices: up to three convex outlines, side { z, y }, front { x, y } and top { x, z }. The solid is what
-- satisfies all of them (the outlines pushed through one another). A view left out does not constrain it. Pure Lua.
TW = TW or {}
local Solid = TW.VehSolid or {}
TW.VehSolid = Solid

local abs, atan2, max, min, sqrt = math.abs, math.atan2, math.max, math.min, math.sqrt
local EPS = 1e-6
-- which of x, y, z (1, 2, 3) each view's two numbers are
local AXES = { side = { 3, 2 }, front = { 1, 2 }, top = { 1, 3 } }
Solid.AXES = AXES

local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function Sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function Cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end

local function Planes(views)
	local planes = {}
	for view, axes in pairs(AXES) do
		local poly = views[view]
		if poly then
			local cu, cv = 0, 0
			for _, p in ipairs(poly) do cu, cv = cu + p[1] / #poly, cv + p[2] / #poly end
			for i = 1, #poly do
				local a, b = poly[i], poly[i % #poly + 1]
				local nu, nv = b[2] - a[2], a[1] - b[1]
				local len = sqrt(nu * nu + nv * nv)
				if len > 1e-7 then
					nu, nv = nu / len, nv / len
					if nu * (a[1] - cu) + nv * (a[2] - cv) < 0 then nu, nv = -nu, -nv end
					local n = { 0, 0, 0 }
					n[axes[1]], n[axes[2]] = nu, nv
					planes[#planes + 1] = { n = n, d = nu * a[1] + nv * a[2] }
				end
			end
		end
	end
	return planes
end

--- The solid of views: { v = vertices { x, y, z }, faces = { { n, loop of vertex indices } } }, or nil if they never meet.
function Solid.Build(views)
	local planes = Planes(views)
	local verts, n = {}, #planes
	local function Inside(p)
		for k = 1, n do
			if Dot(planes[k].n, p) > planes[k].d + 1e-5 then return false end
		end
		return true
	end
	for i = 1, n do
		for j = i + 1, n do
			local a, b = planes[i], planes[j]
			local ab = Cross(a.n, b.n)
			if Dot(ab, ab) > 1e-8 then
				for k = j + 1, n do
					local c = planes[k]
					local det = Dot(ab, c.n)
					if abs(det) > 1e-6 then
						local bc, ca = Cross(b.n, c.n), Cross(c.n, a.n)
						local p = { (a.d * bc[1] + b.d * ca[1] + c.d * ab[1]) / det, (a.d * bc[2] + b.d * ca[2] + c.d * ab[2]) / det,
							(a.d * bc[3] + b.d * ca[3] + c.d * ab[3]) / det }
						if Inside(p) then
							local known = false
							for _, q in ipairs(verts) do
								if abs(q[1] - p[1]) + abs(q[2] - p[2]) + abs(q[3] - p[3]) < 1e-4 then known = true break end
							end
							if not known then verts[#verts + 1] = p end
						end
					end
				end
			end
		end
	end
	if #verts < 4 then return nil end
	local faces, used = {}, {}
	for _, plane in ipairs(planes) do
		local loop = {}
		for i, p in ipairs(verts) do
			if abs(Dot(plane.n, p) - plane.d) < 2e-5 then loop[#loop + 1] = i end
		end
		local key = table.concat(loop, ",")
		if #loop >= 3 and not used[key] then
			used[key] = true
			local c = { 0, 0, 0 }
			for _, i in ipairs(loop) do for a = 1, 3 do c[a] = c[a] + verts[i][a] / #loop end end
			local u = Sub(verts[loop[1]], c)
			local w = Cross(plane.n, u)
			table.sort(loop, function(i, j)
				local p, q = Sub(verts[i], c), Sub(verts[j], c)
				return atan2(Dot(p, w), Dot(p, u)) < atan2(Dot(q, w), Dot(q, u))
			end)
			faces[#faces + 1] = { n = plane.n, loop = loop }
		end
	end
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, p in ipairs(verts) do for a = 1, 3 do lo[a], hi[a] = min(lo[a], p[a]), max(hi[a], p[a]) end end
	return { v = verts, faces = faces, lo = lo, hi = hi }
end

--- The convex solid around a handful of points { x, y, z }: what is bolted onto a surface starts from its corners.
function Solid.Hull(points)
	local faces, used, n = {}, {}, #points
	for i = 1, n do
		for j = i + 1, n do
			for k = j + 1, n do
				local normal = Cross(Sub(points[j], points[i]), Sub(points[k], points[i]))
				local len = sqrt(Dot(normal, normal))
				if len > 1e-6 then
					normal = { normal[1] / len, normal[2] / len, normal[3] / len }
					local d, loop, above, below = Dot(normal, points[i]), {}, false, false
					for m = 1, n do
						local s = Dot(normal, points[m]) - d
						if s > 2e-5 then above = true elseif s < -2e-5 then below = true else loop[#loop + 1] = m end
					end
					local key = table.concat(loop, ",")
					if not (above and below) and not used[key] then
						used[key] = true
						if above then normal = { -normal[1], -normal[2], -normal[3] } end
						local c = { 0, 0, 0 }
						for _, m in ipairs(loop) do for a = 1, 3 do c[a] = c[a] + points[m][a] / #loop end end
						local u = Sub(points[loop[1]], c)
						local w = Cross(normal, u)
						table.sort(loop, function(a, b)
							local p, q = Sub(points[a], c), Sub(points[b], c)
							return atan2(Dot(p, w), Dot(p, u)) < atan2(Dot(q, w), Dot(q, u))
						end)
						faces[#faces + 1] = { n = normal, loop = loop }
					end
				end
			end
		end
	end
	if #faces < 4 then return nil end
	local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
	for _, p in ipairs(points) do for a = 1, 3 do lo[a], hi[a] = min(lo[a], p[a]), max(hi[a], p[a]) end end
	return { v = points, faces = faces, lo = lo, hi = hi }
end

--- Is the point inside the solid?
function Solid.Contains(solid, p)
	for _, f in ipairs(solid.faces) do
		if Dot(f.n, Sub(p, solid.v[f.loop[1]])) > 1e-4 then return false end
	end
	return true
end

--- Does every view get what it drew? False when another view cuts one of its outline's corners off.
function Solid.Agrees(solid, views, tol)
	for view, axes in pairs(AXES) do
		for _, p in ipairs(views[view] or {}) do
			local near = math.huge
			for _, q in ipairs(solid.v) do
				local du, dv = q[axes[1]] - p[1], q[axes[2]] - p[2]
				near = min(near, du * du + dv * dv)
			end
			if near > tol * tol then return false, view end
		end
	end
	return true
end

local function Edges(solid)
	if solid.edges then return solid.edges end
	local out, seen = {}, {}
	for _, f in ipairs(solid.faces) do
		for i = 1, #f.loop do
			local e = Sub(solid.v[f.loop[i % #f.loop + 1]], solid.v[f.loop[i]])
			local len = sqrt(Dot(e, e))
			if len > 1e-5 then
				e = { e[1] / len, e[2] / len, e[3] / len }
				local s = (e[1] > 1e-3 or (abs(e[1]) <= 1e-3 and (e[2] > 1e-3 or (abs(e[2]) <= 1e-3 and e[3] > 0)))) and 1 or -1
				e = { e[1] * s, e[2] * s, e[3] * s }
				local key = string.format("%.2f,%.2f,%.2f", e[1], e[2], e[3])
				if not seen[key] then seen[key] = true out[#out + 1] = e end
			end
		end
	end
	solid.edges = out
	return out
end

--- How deep two solids sit in each other, in metres; negative is the gap between them.
function Solid.Depth(a, b, stopAt)
	local best = math.huge
	for axis = 1, 3 do
		local d = min(a.hi[axis], b.hi[axis]) - max(a.lo[axis], b.lo[axis])
		if d < best then best = d end
	end
	if best <= stopAt then return best end
	local function Try(n)
		local len = sqrt(Dot(n, n))
		if len < 1e-5 then return end
		local a0, a1, b0, b1 = math.huge, -math.huge, math.huge, -math.huge
		for _, p in ipairs(a.v) do local s = Dot(p, n) / len a0, a1 = min(a0, s), max(a1, s) end
		for _, p in ipairs(b.v) do local s = Dot(p, n) / len b0, b1 = min(b0, s), max(b1, s) end
		best = min(best, min(a1, b1) - max(a0, b0))
	end
	for _, f in ipairs(a.faces) do Try(f.n) if best <= stopAt then return best end end
	for _, f in ipairs(b.faces) do Try(f.n) if best <= stopAt then return best end end
	for _, e in ipairs(Edges(a)) do
		for _, g in ipairs(Edges(b)) do Try(Cross(e, g)) if best <= stopAt then return best end end
	end
	return best
end
