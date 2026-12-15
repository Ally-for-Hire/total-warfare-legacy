-- Grows an armoured shell around points. No shape or angle is written anywhere: every face is the one that saves the
-- most armour weight while still holding the contents. x across, y up, z forward, metres.
local Skin = {}

local abs, cos, max, min, rad, sin, sqrt = math.abs, math.cos, math.max, math.min, math.rad, math.sin, math.sqrt

-- every direction a plate may face, one side of the vehicle; the other side is its mirror
local DIRS = {}
for el = -60, 90, 10 do
	local seen = {}
	for az = 0, 180, 15 do
		local n = { sin(rad(az)) * cos(rad(el)), sin(rad(el)), cos(rad(az)) * cos(rad(el)) }
		local key = string.format("%.2f %.2f %.2f", n[1], n[2], n[3])
		if not seen[key] then seen[key] = true DIRS[#DIRS + 1] = n end
	end
end

local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end

--- A convex solid is a list of faces { n, h, loop }. Cuts away what lies beyond n . p = h.
local function Clip(solid, n, h)
	local out, rim = {}, {}
	for _, f in ipairs(solid) do
		local loop = {}
		for i = 1, #f.loop do
			local a, b = f.loop[i], f.loop[i % #f.loop + 1]
			local da, db = Dot(n, a) - h, Dot(n, b) - h
			if da <= 1e-7 then loop[#loop + 1] = a end
			if (da < -1e-7 and db > 1e-7) or (da > 1e-7 and db < -1e-7) then
				local t = da / (da - db)
				local p = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
				loop[#loop + 1], rim[#rim + 1] = p, p
			elseif abs(da) <= 1e-7 then
				rim[#rim + 1] = a
			end
		end
		if #loop >= 3 then out[#out + 1] = { n = f.n, h = f.h, loop = loop } end
	end
	if #rim >= 3 then
		local c = { 0, 0, 0 }
		for _, p in ipairs(rim) do for k = 1, 3 do c[k] = c[k] + p[k] / #rim end end
		local u = { rim[1][1] - c[1], rim[1][2] - c[2], rim[1][3] - c[3] }
		local w = { n[2] * u[3] - n[3] * u[2], n[3] * u[1] - n[1] * u[3], n[1] * u[2] - n[2] * u[1] }
		local at = {}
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

local function Area(loop)
	local x, y, z, a = 0, 0, 0, loop[1]
	for i = 2, #loop - 1 do
		local b, c = loop[i], loop[i + 1]
		local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
		x, y, z = x + uy * vz - uz * vy, y + uz * vx - ux * vz, z + ux * vy - uy * vx
	end
	return sqrt(x * x + y * y + z * z) / 2
end

local function Support(points, n)
	local best = -1e9
	for _, p in ipairs(points) do best = max(best, Dot(n, p)) end
	return best
end

--- How thick a plate facing n must be: each threat direction d needs `r` metres along its own line of sight, and a
--- plate met very obliquely throws long rods off, which is the only reason slope itself is ever worth anything.
function Skin.Thickness(threat, n)
	local t = threat.least
	if n[2] < -0.5 then t = max(t, threat.belly) end
	for _, d in ipairs(threat.from) do
		local c = Dot(n, d)
		if c > 0 then t = max(t, d.r * c * (c < 0.4 and 1 - 0.5 * threat.rod or 1)) end
	end
	return t
end

--- The directions the enemy shoots from. front: metres needed head on; arc: degrees it must hold; above: 0..1.
function Skin.Threat(front, arc, above, side, rod, people)
	local from = {}
	for az = -arc / 2, arc / 2, 15 do
		for _, el in ipairs({ 0, above * 20 }) do
			from[#from + 1] = { sin(rad(az)) * cos(rad(el)), sin(rad(el)), cos(rad(az)) * cos(rad(el)), r = front }
		end
	end
	for az = 0, 345, 15 do from[#from + 1] = { sin(rad(az)), 0, cos(rad(az)), r = side } end
	from[#from + 1] = { 0, 1, 0, r = side * (0.5 + above * 0.5) }
	return { from = from, least = side * 0.5, belly = side * (0.5 + people), rod = rod }
end

--- points: everything that must be inside. make: { plate = tonnes one more face costs, faces = most faces,
--- density = t/m3 }. floor: lowest the shell may go. Returns faces { n, h, t } of the INNER surface, and its mass.
function Skin.Grow(points, threat, make, floor)
	local lo, hi = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
	for _, p in ipairs(points) do
		for k = 1, 3 do lo[k], hi[k] = min(lo[k], p[k]), max(hi[k], p[k]) end
	end
	hi[1] = max(hi[1], -lo[1])
	lo[1], lo[2] = -hi[1], floor or lo[2]
	local solid = {}
	for k = 1, 3 do
		local a, b = k % 3 + 1, (k + 1) % 3 + 1
		for _, s in ipairs({ 1, -1 }) do
			local loop = {}
			for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do
				local p = {}
				p[k] = s > 0 and hi[k] or lo[k]
				p[a], p[b] = c[1] == 1 and hi[a] or lo[a], c[2] == 1 and hi[b] or lo[b]
				loop[#loop + 1] = p
			end
			local n = { 0, 0, 0 }
			n[k] = s
			solid[#solid + 1] = { n = n, h = s > 0 and hi[k] or -lo[k], loop = loop }
		end
	end
	local thick = {}
	local function Weigh(s)
		local m = 0
		for _, f in ipairs(s) do
			local t = thick[f.n]
			if not t then t = Skin.Thickness(threat, f.n) thick[f.n] = t end
			m = m + Area(f.loop) * t * make.density
		end
		return m
	end
	local cuts = {}
	for _, n in ipairs(DIRS) do
		local h = Support(points, n)
		local pair = { { n, h } }
		if n[1] > 1e-6 then
			local m = { -n[1], n[2], n[3] }
			pair[2] = { m, Support(points, m) }
			local both = max(h, pair[2][2])
			pair[1][2], pair[2][2] = both, both
		end
		cuts[#cuts + 1] = pair
	end
	local mass = Weigh(solid)
	while #solid < make.faces do
		local best, gain, found, weight = nil, 0, nil, nil
		for _, pair in ipairs(cuts) do
			local s = solid
			for _, cut in ipairs(pair) do s = Clip(s, cut[1], cut[2]) end
			local m = Weigh(s)
			local g = mass - m - make.plate * #pair
			if g > gain then best, gain, found, weight = pair, g, s, m end
		end
		if not best then break end
		solid, mass = found, weight
	end
	local faces = {}
	for _, f in ipairs(solid) do faces[#faces + 1] = { n = f.n, h = f.h, t = Skin.Thickness(threat, f.n), loop = f.loop } end
	return faces, mass
end

return Skin
