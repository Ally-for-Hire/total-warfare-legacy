-- Loft: the general shape and armour solver. Any set of component boxes in, a closed convex body out. The requirements do
-- not pick a template, they pick which surface angles are allowed: armour asks for a few steep slopes (a glacis), air for
-- many shallow ones (an ogive nose and a thin tail), water for a V bottom, a truck for none. Every surface is a plane
-- pushed against the farthest component, so the body is the tightest one those angles allow. Armour then grows outward
-- from it face by face (Form.Shell). Lifting surfaces (wings, fins, rotor blades) are Loft.Surface.
-- Pure Lua, no engine calls. Frame as sv_form.lua: x across, y up, z forward, inches.
TW = TW or {}
local Loft = TW.Loft or {}
TW.Loft = Loft

local abs, atan2, cos, huge, max, min, rad, sin, sqrt, tan = math.abs, math.atan2, math.cos, math.huge, math.max, math.min, math.rad, math.sin, math.sqrt, math.tan

local BLUNT = 82 -- a surface steeper than this to the axis is the flat end itself
local END_STEPS = 24 -- bisections that find where a nose or tail has closed to its tip

-- The angle a surface may make with the long axis, for the direction `theta` round it (0 right, 90 up, 270 down):
-- ends = { top, bottom, side } in degrees, blended round the section.
local function AngleAt(ends, theta)
	local c, s = cos(rad(theta)), sin(rad(theta))
	local vertical = s >= 0 and ends.top or ends.bottom
	return c * c * ends.side + s * s * vertical
end

local function Corners(boxes)
	local out, b = {}, { x0 = huge, x1 = -huge, y0 = huge, y1 = -huge, z0 = huge, z1 = -huge }
	for _, box in ipairs(boxes) do
		for _, x in ipairs({ box.min.x, box.max.x }) do
			-- mirrored: the body is symmetric about x = 0
			for _, mx in ipairs({ x, -x }) do
				for _, y in ipairs({ box.min.y, box.max.y }) do
					for _, z in ipairs({ box.min.z, box.max.z }) do out[#out + 1] = { x = mx, y = y, z = z } end
				end
			end
			b.x0, b.x1 = min(b.x0, x, -x), max(b.x1, x, -x)
		end
		b.y0, b.y1 = min(b.y0, box.min.y), max(b.y1, box.max.y)
		b.z0, b.z1 = min(b.z0, box.min.z), max(b.z1, box.max.z)
	end
	return out, b
end

local function Against(x, y, z, corners)
	local len = sqrt(x * x + y * y + z * z)
	local n = { x = x / len, y = y / len, z = z / len }
	local d = -huge
	for _, p in ipairs(corners) do d = max(d, n.x * p.x + n.y * p.y + n.z * p.z) end
	return { n = n, d = d }
end

-- The planes the requirements allow: straight sides at every section angle, and at each end `rings` slopes up to the
-- allowed angle (one ring: a flat glacis; several: a rounded nose).
local function Planes(spec, corners)
	local planes = {}
	local step = 360 / spec.sides
	local thetas = {}
	for index = 0, spec.sides - 1 do thetas[#thetas + 1] = index * step end
	if spec.lean then thetas[#thetas + 1], thetas[#thetas + 2] = spec.lean, 180 - spec.lean end -- sloped side plates
	for _, theta in ipairs(thetas) do
		local c, s = cos(rad(theta)), sin(rad(theta))
		if abs(c) < 1e-9 then c = 0 end
		if abs(s) < 1e-9 then s = 0 end
		planes[#planes + 1] = Against(c, s, 0, corners)
		for _, finish in ipairs({ { ends = spec.nose, sign = 1 }, { ends = spec.tail, sign = -1 } }) do
			local angle = AngleAt(finish.ends, theta)
			-- corners = false: ends are only top, bottom and sides, so a glacis stays one full-width plate
			if angle < BLUNT and (spec.corners ~= false or theta % 90 == 0) then
				for ring = 1, spec.rings do
					local slope = tan(rad(angle * ring / spec.rings))
					planes[#planes + 1] = Against(c, s, finish.sign * slope, corners)
				end
			end
		end
	end
	return planes
end

-- The body's height at station z on the centreline, from the planes (negative past where it has closed).
local function HeightAt(planes, z)
	local top, bottom = huge, -huge
	for _, p in ipairs(planes) do
		local n = p.n
		if n.y > 1e-9 and n.x == 0 then top = min(top, (p.d - n.z * z) / n.y) end
		if n.y < -1e-9 and n.x == 0 then bottom = max(bottom, (p.d - n.z * z) / n.y) end
	end
	return top - bottom
end

-- How far past the last component (z = from, going sign) the body runs before its section closes to `tip`.
local function Run(planes, from, sign, tip, most)
	local far = HeightAt(planes, from + sign * most)
	if far > HeightAt(planes, from) - 0.5 then return 0 end -- a flat end: nothing slopes, so nothing runs on
	if far >= tip then return most end
	local low, high = 0, most
	for _ = 1, END_STEPS do
		local mid = (low + high) / 2
		if HeightAt(planes, from + sign * mid) >= tip then low = mid else high = mid end
	end
	return low
end

local function Finish(body, need)
	for _, face in ipairs(body.faces) do
		local normal, area = face.normal, face.area
		if not normal or not area then
			local x, y, z, a = 0, 0, 0, face.corners[1]
			for i = 2, #face.corners - 1 do
				local b, c = face.corners[i], face.corners[i + 1]
				local ux, uy, uz, vx, vy, vz = b.x - a.x, b.y - a.y, b.z - a.z, c.x - a.x, c.y - a.y, c.z - a.z
				x, y, z = x + uy * vz - uz * vy, y + uz * vx - ux * vz, z + ux * vy - uy * vx
			end
			local len = sqrt(x * x + y * y + z * z)
			normal, area = { x = x / len, y = y / len, z = z / len }, len / 2
			face.normal, face.area = normal, area
		end
		face.role = TW.Form.Role(normal)
		face.need = TW.Form.Need(normal, need)
	end
	return body
end

Loft.Finish = Finish

--- The measures of a body a requirement can be checked against: length, width, height, frontal area and wetted area
--- (square inches), volume (cubic inches).
function Loft.Measure(body)
	local x0, x1, y0, y1, z0, z1 = huge, -huge, huge, -huge, huge, -huge
	local wetted, frontal = 0, 0
	for _, face in ipairs(body.faces) do
		wetted = wetted + face.area
		if face.normal.z > 0 then frontal = frontal + face.area * face.normal.z end
		for _, p in ipairs(face.corners) do
			x0, x1, y0, y1, z0, z1 = min(x0, p.x), max(x1, p.x), min(y0, p.y), max(y1, p.y), min(z0, p.z), max(z1, p.z)
		end
	end
	return { x0 = x0, x1 = x1, y0 = y0, y1 = y1, z0 = z0, z1 = z1, width = x1 - x0, height = y1 - y0, length = z1 - z0,
		frontal = frontal, wetted = wetted, volume = TW.Plates.Volume(body) }
end

--- The body round boxes (clearances already added) under spec = { sides = section angles (8 faceted, 12 or 16 round),
--- rings = slopes per end, nose = { top, bottom, side }, tail = the same (degrees a surface may make with the axis; 90 is a
--- flat end), corners = false for no end planes between those, lean = degrees the side plates tip inward,
--- tip = smallest section height an end closes to, need = armour (Form.Need), optional: no armour grown }.
--- Returns inner, outer (outer is inner when spec.need is nil), or nil and why.
function Loft.Body(name, boxes, spec)
	if type(boxes) ~= "table" or #boxes == 0 then return nil, "no boxes" end
	if type(spec) ~= "table" or not (spec.nose and spec.tail and spec.sides and spec.rings) then return nil, "no shape spec" end
	local corners, b = Corners(boxes)
	local planes = Planes(spec, corners)
	local height = max(b.y1 - b.y0, 1)
	local tip = min(spec.tip or height * 0.3, height)
	local most = 4 * max(height, b.x1 - b.x0)
	local nose, tail = Run(planes, b.z1, 1, tip, most), Run(planes, b.z0, -1, tip, most)
	local box = { x0 = b.x0, x1 = b.x1, y0 = b.y0, y1 = b.y1, z0 = b.z0 - tail, z1 = b.z1 + nose }
	local inner = TW.Plates.Convex(name, planes, box)
	if not inner then return nil, "the planes leave nothing" end
	local need = spec.need or { front = 0, rear = 0, side = 0, top = 0, belly = 0 }
	Finish(inner, need)
	if not spec.need then return inner, inner end
	local outer, why = TW.Form.Shell(inner, spec.need)
	if not outer then return nil, why end
	return inner, Finish(outer, need)
end

--- A lifting or control surface as a closed body: spec = { root = chord, tip = chord, span (one panel, root to tip),
--- sweep = degrees the leading edge sweeps back, dihedral = degrees it rises, thickness = share of the chord,
--- at = { x, y, z } the root's leading edge, side = 1 right, -1 left, upright = true for a fin (span goes up) }.
function Loft.Surface(name, spec)
	local side = spec.side or 1
	local back = spec.span * tan(rad(spec.sweep or 0))
	local rise = spec.span * tan(rad(spec.dihedral or 0))
	local function Section(chord, along, lead)
		local half = chord * (spec.thickness or 0.1) / 2
		local points = {}
		-- a six-point aerofoil: leading edge, thickest at 30 %, two thirds back, trailing edge, and the underside
		for _, p in ipairs({ { 0, 0 }, { 0.3, 1 }, { 0.65, 0.7 }, { 1, 0 }, { 0.65, -0.7 }, { 0.3, -1 } }) do
			local z, t = lead - p[1] * chord, p[2] * half
			local x, y
			if spec.upright then x, y = spec.at.x + side * (t + along * tan(rad(spec.cant or 0))), spec.at.y + along
			else x, y = spec.at.x + side * along, spec.at.y + rise * along / spec.span + t end
			points[#points + 1] = { x = x, y = y, z = z }
		end
		return points
	end
	local a, b = Section(spec.root, 0, spec.at.z), Section(spec.tip, spec.span, spec.at.z - back)
	local faces, centre = {}, { x = 0, y = 0, z = 0 }
	for _, ring in ipairs({ a, b }) do
		for _, p in ipairs(ring) do centre.x, centre.y, centre.z = centre.x + p.x / 12, centre.y + p.y / 12, centre.z + p.z / 12 end
	end
	local function Face(corners_)
		local p, q, r = corners_[1], corners_[2], corners_[3]
		local nx = (q.y - p.y) * (r.z - p.z) - (q.z - p.z) * (r.y - p.y)
		local ny = (q.z - p.z) * (r.x - p.x) - (q.x - p.x) * (r.z - p.z)
		local nz = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
		if nx * (p.x - centre.x) + ny * (p.y - centre.y) + nz * (p.z - centre.z) < 0 then
			local flipped = {}
			for i = #corners_, 1, -1 do flipped[#flipped + 1] = corners_[i] end
			corners_ = flipped
		end
		faces[#faces + 1] = { corners = corners_ }
	end
	for i = 1, #a do
		local j = i % #a + 1
		Face({ a[i], a[j], b[j], b[i] })
	end
	Face(a)
	Face(b)
	return Finish({ name = name, faces = faces }, { front = 0, rear = 0, side = 0, top = 0, belly = 0 })
end
