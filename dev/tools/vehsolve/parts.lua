-- The few solids everything is built from, each a list of planes (see geom.lua).
local Parts = {}
local Geom = dofile("dev/tools/vehsolve/geom.lua")

local abs, cos, pi, sin, sqrt = math.abs, math.cos, math.pi, math.sin, math.sqrt

local function P(nx, ny, nz, h) return { n = { nx, ny, nz }, h = h } end
local function Unit(v)
	local long = sqrt(Geom.Dot(v, v))
	return { v[1] / long, v[2] / long, v[3] / long }
end
local function Cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function Along(n, at, off) return P(n[1], n[2], n[3], Geom.Dot(n, at) + off) end
Parts.P, Parts.Unit, Parts.Cross, Parts.Along = P, Unit, Cross, Along

function Parts.Box(x0, x1, y0, y1, z0, z1)
	return { P(1, 0, 0, x1), P(-1, 0, 0, -x0), P(0, 1, 0, y1), P(0, -1, 0, -y0), P(0, 0, 1, z1), P(0, 0, -1, -z0) }
end

--- A round bar from point a to point b.
function Parts.Bar(a, b, r, sides)
	local d = Unit({ b[1] - a[1], b[2] - a[2], b[3] - a[3] })
	local u = Unit(Cross(d, abs(d[2]) < 0.9 and { 0, 1, 0 } or { 1, 0, 0 }))
	local v = Cross(d, u)
	local planes = { Along(d, b, 0), Along({ -d[1], -d[2], -d[3] }, a, 0) }
	for i = 0, sides - 1 do
		local t = 2 * pi * (i + 0.5) / sides
		planes[#planes + 1] = Along({ u[1] * cos(t) + v[1] * sin(t), u[2] * cos(t) + v[2] * sin(t), u[3] * cos(t) + v[3] * sin(t) }, a, r)
	end
	return planes
end

--- A side outline { z, y }, going round either way and convex, carried across from x0 to x1.
function Parts.Prism(outline, x0, x1)
	local planes = { P(1, 0, 0, x1), P(-1, 0, 0, -x0) }
	local cz, cy = 0, 0
	for _, p in ipairs(outline) do cz, cy = cz + p[1] / #outline, cy + p[2] / #outline end
	for i, a in ipairs(outline) do
		local b = outline[i % #outline + 1]
		local nz, ny = b[2] - a[2], a[1] - b[1]
		local long = sqrt(nz * nz + ny * ny)
		if long > 1e-6 then
			nz, ny = nz / long, ny / long
			if nz * (cz - a[1]) + ny * (cy - a[2]) > 0 then nz, ny = -nz, -ny end
			planes[#planes + 1] = P(0, ny, nz, ny * a[2] + nz * a[1])
		end
	end
	return planes
end

return Parts
