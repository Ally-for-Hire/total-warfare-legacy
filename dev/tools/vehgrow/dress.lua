-- Turns grown shells into solids and puts each fitting where the thing it serves is.
local Geom = dofile("dev/tools/vehsolve/geom.lua")
local Parts = dofile("dev/tools/vehsolve/parts.lua")
local Inside = dofile("dev/tools/vehgrow/inside.lua")

local abs, floor, max, min, sqrt = math.abs, math.floor, math.max, math.min, math.sqrt
local P, Box, Bar = Parts.P, Parts.Box, Parts.Bar

local PAINT = { hull = "122,130,92", add = "108,116,84", dark = "42,44,40", glass = "90,130,160", rubber = "34,34,32" }

-- planes of a grown shell moved out by its armour, at most `cap` of it
local function Out(faces, cap)
	local planes = {}
	for i, f in ipairs(faces) do planes[i] = { n = f.n, h = f.h + min(f.t, cap or 9), t = f.t } end
	return planes
end

local function With(planes, ...)
	local out = {}
	for i, p in ipairs(planes) do out[i] = p end
	for _, p in ipairs({ ... }) do out[#out + 1] = p end
	return out
end

-- how high the surface stands over (x, z), or nil off its footprint
local function Top(planes, x, z)
	local hi, lo = 1e9, -1e9
	for _, p in ipairs(planes) do
		local rest = p.h - p.n[1] * x - p.n[3] * z
		if p.n[2] > 0.05 then hi = min(hi, rest / p.n[2])
		elseif p.n[2] < -0.05 then lo = max(lo, rest / p.n[2])
		elseif rest < 0 then return nil end
	end
	return hi > lo and hi or nil
end

-- how far forward (dir 1) or back (-1) the surface reaches at (x, y)
local function Face(planes, x, y, dir)
	local best = 1e9
	for _, p in ipairs(planes) do
		local nz = p.n[3] * dir
		if nz > 0.05 then best = min(best, (p.h - p.n[1] * x - p.n[2] * y) / nz) end
	end
	return best * dir
end

-- reactive tiles laid over one face in its own flat coordinates
local function Tiles(add, face, size)
	local n = face.plane.n
	local u = Parts.Unit(Parts.Cross(n, abs(n[2]) < 0.9 and { 0, 1, 0 } or { 0, 0, 1 }))
	local v = Parts.Cross(n, u)
	local poly, u0, u1, v0, v1 = {}, 1e9, -1e9, 1e9, -1e9
	for i, p in ipairs(face.loop) do
		local a, b = Geom.Dot(p, u), Geom.Dot(p, v)
		poly[i] = { a, b }
		u0, u1, v0, v1 = min(u0, a), max(u1, a), min(v0, b), max(v1, b)
	end
	local function Within(a, b)
		local sign
		for i, p in ipairs(poly) do
			local q = poly[i % #poly + 1]
			local cr = (q[1] - p[1]) * (b - p[2]) - (q[2] - p[2]) * (a - p[1])
			if abs(cr) > 1e-9 then
				if sign ~= nil and (cr > 0) ~= sign then return false end
				sign = cr > 0
			end
		end
		return true
	end
	for a = u0 + 0.03, u1 - size, size do
		for b = v0 + 0.03, v1 - size, size do
			local e = size - 0.025
			if Within(a, b) and Within(a + e, b) and Within(a, b + e) and Within(a + e, b + e) then
				add("reactive tile", "add", { P(n[1], n[2], n[3], face.plane.h + 0.07), P(-n[1], -n[2], -n[3], -face.plane.h + 0.01),
					P(u[1], u[2], u[3], a + e), P(-u[1], -u[2], -u[3], -a), P(v[1], v[2], v[3], b + e), P(-v[1], -v[2], -v[3], -b) })
			end
		end
	end
end

-- a shell, its bolt-on blocks where the factory could not make it thick enough, and tiles where rockets are met
local function Shell(add, brief, name, faces, cap, tiled, ...)
	local base = With(Out(faces, cap), ...)
	add(name, "hull", base)
	for _, f in ipairs(faces) do
		if f.t > cap + 0.04 then
			add("bolt-on armour block", "add", With(With(Out(faces), P(-f.n[1], -f.n[2], -f.n[3], -(f.h + cap))), ...))
		end
	end
	if tiled then
		local body = Geom.Body(With(Out(faces), ...))
		for _, face in ipairs(body and body.faces or {}) do
			local p = face.plane
			if p.t and p.t > brief.skin * 2 and p.n[2] > -0.1 then Tiles(add, face, 0.3) end
		end
	end
	return base
end

local function Disc(add, name, paint, x, y, z, r, high) add(name, paint, Bar({ x, y - 0.05, z }, { x, y + high, z }, r, 12)) end

local function Hatch(add, planes, at, name)
	local y = Top(planes, at[1], at[3])
	if not y then return end
	Disc(add, name .. " hatch", "add", at[1], y, at[3], 0.26, 0.05)
	local front = Top(planes, at[1], at[3] + 0.36)
	if front then add(name .. " sight", "glass", Box(at[1] - 0.12, at[1] + 0.12, front - 0.05, front + 0.09, at[3] + 0.3, at[3] + 0.4)) end
	return y
end

local function Gun(add, brief, one, planes)
	local gun, pv = Inside.GUN[brief.gun], one.inner.pivot
	local wide = gun.half * 1.6
	local face = max(Face(planes, wide, pv[2], 1), pv[3] + 0.2)
	add("mantlet", "add", Box(-wide, wide, pv[2] - 0.2, pv[2] + 0.2, pv[3], face + 0.1))
	local tip = pv[3] + gun.long
	add("gun barrel", "hull", Bar({ 0, pv[2], face + 0.05 }, { 0, pv[2], tip }, gun.tube, 10))
	add("barrel sleeve", "add", Bar({ 0, pv[2], face + 0.1 }, { 0, pv[2], face + (tip - face) * 0.35 }, gun.tube * 1.35, 10))
	if brief.gun > 100 then add("fume extractor", "hull", Bar({ 0, pv[2], face + (tip - face) * 0.55 }, { 0, pv[2], face + (tip - face) * 0.68 }, gun.tube * 1.6, 10)) end
end

local function Running(add, brief, one, hull)
	local d, at = one.d, one.at
	local r, w = d.wheel / 2, brief.roads and 0.42 or one.track
	local outer = d.half - 0.02
	local length = at.length
	local z0, z1 = -length / 2 + r * 0.7, length / 2 - r * 0.9
	local n = brief.roads and 4 or max(4, floor((z1 - z0) / (d.wheel * 1.08)))
	for _, s in ipairs({ -1, 1 }) do
		local circles = {}
		for i = 0, n - 1 do
			local z = z0 + (z1 - z0) * i / (n - 1)
			add(brief.roads and "tyre" or "road wheel", brief.roads and "rubber" or "dark",
				Bar({ s * (outer - w * 0.85), r, z }, { s * outer, r, z }, brief.roads and r * 1.1 or r * 0.92, 14))
			add("wheel hub", "add", Bar({ s * outer, r, z }, { s * (outer + 0.03), r, z }, r * 0.35, 10))
			add("axle arm", "dark", Bar({ s * (at.tub - 0.05), at.belly, z }, { s * (outer - w * 0.6), r, z }, 0.07, 6))
			circles[#circles + 1] = { z, r, r }
		end
		if not brief.roads then
			circles[#circles + 1] = { z1 + d.wheel * 0.75, at.top - r * 0.75, r * 0.65 }
			circles[#circles + 1] = { z0 - d.wheel * 0.55, at.top - r * 0.8, r * 0.7 }
			local belt = { P(s, 0, 0, outer - 0.05), P(-s, 0, 0, -(outer - w)) }
			for deg = 0, 345, 15 do
				local ny, nz, h = math.sin(math.rad(deg)), math.cos(math.rad(deg)), -1e9
				for _, c in ipairs(circles) do h = max(h, nz * c[1] + ny * c[2] + c[3] + 0.04) end
				belt[#belt + 1] = P(0, ny, nz, h)
			end
			add("track", "rubber", belt)
		end
	end
	if not brief.roads and brief.heat >= 0.4 then
		local panel = length / 6
		for _, s in ipairs({ -1, 1 }) do
			for i = 0, 5 do
				-- the skirt is cut off by the hull's own nose and tail, so it ends the way the hull ends
				local plates = { P(s, 0, 0, outer + 0.1), P(-s, 0, 0, -(outer + 0.03)), P(0, 1, 0, at.top + 0.12), P(0, -1, 0, -r * 1.15),
					P(0, 0, 1, -length / 2 + panel * (i + 1) - 0.015), P(0, 0, -1, length / 2 - panel * i - 0.015) }
				for _, p in ipairs(hull) do if abs(p.n[3]) > 0.3 and p.n[2] < 0.9 then plates[#plates + 1] = P(0, p.n[2], p.n[3], p.h + (p.n[2] < 0 and 0.1 or 0)) end end
				add("skirt plate", "add", plates)
			end
		end
	end
end

--- one: what design.lua chose. add(name, paint, planes)
return function(add, brief, one)
	local at, d, make = one.at, one.d, one.make
	local tiled = brief.heat >= 0.6 and not brief.escort and brief.people < 0.8
	local hull = Out(one.hull, make.cap)
	Shell(add, brief, "hull tub", one.hull, make.cap, false, P(1, 0, 0, at.tub + brief.skin), P(-1, 0, 0, at.tub + brief.skin), P(0, 1, 0, at.top + 0.05))
	Shell(add, brief, "hull over the tracks", one.hull, make.cap, tiled, P(0, -1, 0, -at.top - 0.04))
	hull = Out(one.hull)
	Running(add, brief, one, hull)
	Hatch(add, hull, at.driver, "driver")
	local e = at.engine
	for i = 0, floor(e[4] / 0.22) - 1 do
		local z = e[3] - e[4] / 2 + 0.11 + i * 0.22
		local y = Top(hull, e[1], z)
		if y then add("cooling louvre", "dark", Box(e[1] - e[5] * 0.35, e[1] + e[5] * 0.35, y - 0.04, y + 0.03, z - 0.05, z + 0.05)) end
	end
	if at.troops then
		for i = 0, floor(at.troops[4] / 0.58) - 1 do
			for _, x in ipairs({ -0.55, 0.55 }) do
				local z = at.troops[3] - 0.3 - i * 0.58
				local y = Top(hull, x, z)
				if y then add("troop periscope", "glass", Box(x - 0.1, x + 0.1, y - 0.05, y + 0.07, z - 0.05, z + 0.05)) end
			end
		end
		local mid = at.floor + 0.6
		local back = Face(hull, 0, mid, -1)
		add("rear ramp", "add", Box(-at.tub * 0.7, at.tub * 0.7, at.floor, mid + 0.55, back - 0.06, back + 0.15))
	end
	local ly = at.top + 0.2
	for _, x in ipairs({ -d.half * 0.75, d.half * 0.75 }) do
		local z = Face(hull, x, ly, 1)
		add("headlamp", "dark", Box(x - 0.13, x + 0.13, ly - 0.08, ly + 0.08, z - 0.1, z + 0.07))
		add("headlamp glass", "glass", Box(x - 0.08, x + 0.08, ly - 0.05, ly + 0.05, z + 0.06, z + 0.09))
	end
	local roof, crew = hull, at.commander
	if one.turret then
		roof = Out(one.turret)
		Shell(add, brief, "turret", one.turret, make.cap, tiled)
		add("turret ring", "dark", Bar({ 0, at.roof - 0.1, at.ring[3] }, { 0, at.roof + 0.08, at.ring[3] }, d.ring * 0.85, 20))
		Gun(add, brief, one, roof)
		local inner = one.inner
		crew = inner.commander
		if inner.gunner then Hatch(add, roof, inner.gunner, "gunner") end
		if inner.loader then Hatch(add, roof, inner.loader, "loader") end
		local b = inner.bustle
		if b and brief.people >= 0.7 then
			local y = Top(roof, 0, b[3])
			if y then add("blow-off panel", "dark", Box(-0.5, 0.5, y - 0.08, y + 0.025, b[3] - 0.3, b[3] + 0.3)) end
		end
		local z = (inner.rear + at.ring[3]) / 2
		for _, s in ipairs({ -1, 1 }) do
			local y = inner.pivot[2] - 0.05
			local x = 0
			while Top(roof, s * (x + 0.05), z) and Top(roof, s * (x + 0.05), z) > y and x < 3 do x = x + 0.05 end
			for i = 0, 3 do
				add("smoke launcher", "dark", Bar({ s * (x - 0.08), y - 0.12, z - i * 0.14 }, { s * (x + 0.18), y + 0.08, z - i * 0.14 + 0.1 }, 0.045, 8))
			end
			if brief.missiles and s > 0 then add("missile box", "add", Box(x - 0.06, x + 0.36, y - 0.1, y + 0.3, z + 0.15, z + 1.15)) end
		end
		local az = inner.rear
		local ay = Top(roof, 0.5, az)
		if ay then
			add("antenna base", "dark", Bar({ 0.5, ay - 0.08, az }, { 0.5, ay + 0.08, az }, 0.05, 8))
			add("antenna", "dark", Bar({ 0.5, ay + 0.08, az }, { 0.5, ay + 1.2, az }, 0.012, 6))
		end
	end
	if crew then
		local y = Hatch(add, roof, crew, "commander")
		if y and (brief.mg or brief.rws or not one.turret) then
			local x, z = crew[1], crew[3]
			add("gun mounting", "dark", Bar({ x, y, z }, { x, y + 0.3, z }, 0.05, 8))
			add("roof machine gun", "dark", Box(x - 0.08, x + 0.08, y + 0.26, y + 0.4, z - 0.2, z + 0.35))
			add("roof gun barrel", "dark", Bar({ x, y + 0.33, z + 0.3 }, { x, y + 0.33, z + 1.1 }, 0.022, 6))
		end
	end
end
