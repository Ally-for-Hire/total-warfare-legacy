-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Convex solids for the vehicle generator (sv_vehgen.lua): faces { n, h, loop }, inside where n . p <= h. Metres;
-- x across (right +), y up, z along (nose 0, tail negative).
local abs, cos, min, sin, sqrt = math.abs, math.cos, math.min, math.sin, math.sqrt
local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function Cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function Unit(v) local l = sqrt(Dot(v, v)) return { v[1] / l, v[2] / l, v[3] / l } end

local function Cuboid(lo, hi)
	local solid = {}
	for k = 1, 3 do
		local a, b = k % 3 + 1, (k + 1) % 3 + 1
		for _, s in ipairs({ 1, -1 }) do
			local loop = {}
			for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do
				local p = {}
				p[k], p[a], p[b] = s > 0 and hi[k] or lo[k], c[1] == 1 and hi[a] or lo[a], c[2] == 1 and hi[b] or lo[b]
				loop[#loop + 1] = p
			end
			local n = { 0, 0, 0 }
			n[k] = s
			solid[#solid + 1] = { n = n, h = s > 0 and hi[k] or -lo[k], loop = loop }
		end
	end
	return solid
end

local function Clip(solid, n, h)
	-- a plane with nothing beyond it cuts nothing (one lying on a face would otherwise add that face twice)
	local beyond = false
	for _, f in ipairs(solid) do for _, p in ipairs(f.loop) do if Dot(n, p) - h > 1e-7 then beyond = true end end end
	if not beyond then return solid end
	local out, rim = {}, {}
	for _, f in ipairs(solid) do
		local loop = {}
		for i = 1, #f.loop do
			local a, b = f.loop[i], f.loop[i % #f.loop + 1]
			local da, db = Dot(n, a) - h, Dot(n, b) - h
			if da <= 1e-7 then loop[#loop + 1] = a end
			if abs(da) <= 1e-7 then rim[#rim + 1] = a end
			if (da < -1e-7 and db > 1e-7) or (da > 1e-7 and db < -1e-7) then
				local t = da / (da - db)
				local p = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
				loop[#loop + 1], rim[#rim + 1] = p, p
			end
		end
		if #loop >= 3 then out[#out + 1] = { n = f.n, h = f.h, t = f.t, loop = loop } end
	end
	if #rim >= 3 then
		local c = { 0, 0, 0 }
		for _, p in ipairs(rim) do for k = 1, 3 do c[k] = c[k] + p[k] / #rim end end
		local u = Unit({ rim[1][1] - c[1] + 1e-9, rim[1][2] - c[2], rim[1][3] - c[3] })
		local w, at = Cross(n, u), {}
		for _, p in ipairs(rim) do
			local d = { p[1] - c[1], p[2] - c[2], p[3] - c[3] }
			at[p] = math.atan2(Dot(d, w), Dot(d, u))
		end
		table.sort(rim, function(a, b) return at[a] < at[b] end)
		local loop = {}
		for _, p in ipairs(rim) do
			local q = loop[#loop]
			if not q or abs(p[1] - q[1]) + abs(p[2] - q[2]) + abs(p[3] - q[3]) > 1e-5 then loop[#loop + 1] = p end
		end
		if #loop >= 3 then out[#out + 1] = { n = n, h = h, loop = loop } end
	end
	return out
end

local function Body(planes)
	local s = Cuboid({ -40, -40, -40 }, { 40, 40, 40 })
	for _, p in ipairs(planes) do
		s = Clip(s, p.n, p.h)
		if #s < 4 then return nil end
	end
	for _, f in ipairs(s) do for _, p in ipairs(planes) do if p.n == f.n then f.t = p.t end end end
	return s
end

local function Area(loop)
	local x, y, z, a = 0, 0, 0, loop[1]
	for i = 2, #loop - 1 do
		local u, v = { loop[i][1] - a[1], loop[i][2] - a[2], loop[i][3] - a[3] }, { loop[i + 1][1] - a[1], loop[i + 1][2] - a[2], loop[i + 1][3] - a[3] }
		local c = Cross(u, v)
		x, y, z = x + c[1], y + c[2], z + c[3]
	end
	return sqrt(x * x + y * y + z * z) / 2
end

local function Box(x0, x1, y0, y1, z0, z1)
	return { { n = { 1, 0, 0 }, h = x1 }, { n = { -1, 0, 0 }, h = -x0 }, { n = { 0, 1, 0 }, h = y1 }, { n = { 0, -1, 0 }, h = -y0 }, { n = { 0, 0, 1 }, h = z1 }, { n = { 0, 0, -1 }, h = -z0 } }
end

local function Bar(a, b, r, sides)
	local d = Unit({ b[1] - a[1], b[2] - a[2], b[3] - a[3] })
	local u = Unit(Cross(d, abs(d[2]) < 0.9 and { 0, 1, 0 } or { 1, 0, 0 }))
	local v = Cross(d, u)
	local planes = { { n = d, h = Dot(d, b) }, { n = { -d[1], -d[2], -d[3] }, h = -Dot(d, a) } }
	for i = 0, sides - 1 do
		local t = 2 * math.pi * (i + 0.5) / sides
		local n = { u[1] * cos(t) + v[1] * sin(t), u[2] * cos(t) + v[2] * sin(t), u[3] * cos(t) + v[3] * sin(t) }
		planes[#planes + 1] = { n = n, h = Dot(n, a) + r }
	end
	return planes
end

-- where a surface's top stands over (x, z), or nil off its footprint
local function TopOf(planes, x, z)
	local y = 1e9
	for _, p in ipairs(planes) do
		local rest = p.h - p.n[1] * x - p.n[3] * z
		if p.n[2] > 0.05 then y = min(y, rest / p.n[2]) elseif abs(p.n[2]) <= 0.05 and rest < 0 then return nil end
	end
	return y < 1e8 and y or nil
end

-- the volume a convex solid holds: each face's area times its distance from the origin, over three
local function Volume(solid) local v = 0 for _, f in ipairs(solid or {}) do v = v + Area(f.loop) * f.h / 3 end return v end

local Geom = { Dot = Dot, Cross = Cross, Unit = Unit, Cuboid = Cuboid, Clip = Clip, Body = Body, Area = Area, Box = Box, Bar = Bar, TopOf = TopOf, Volume = Volume }
if TW then TW.VehGeom = Geom end
return Geom
