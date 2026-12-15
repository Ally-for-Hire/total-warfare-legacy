-- Views: a body drawn the way a three-view plan is. Side view: the roof line and belly line. Top view: the half width.
-- Front view: the cross section, as width shares up the height. Each line is the tightest one round the components that
-- the allowed angles permit, then straightened; the body is lofted between them. It may be concave: a deck steps down
-- behind a turret, a canopy stands over a pilot, a bustle undercuts, sponsons overhang tracks.
-- Pure Lua, no engine calls. Frame as sv_form.lua: x across, y up, z forward, inches.
TW = TW or {}
local Views = TW.Views or {}
TW.Views = Views

local abs, floor, huge, max, min, rad, tan = math.abs, math.floor, math.huge, math.max, math.min, math.rad, math.tan

local STEP = 3 -- inches between the stations a line is first drawn at
local BLUNT = 82 -- an end angle past this is the flat end itself
local MIN_SHARE = 0.2 -- the narrowest a section may be where a part still has to fit

local function Fall(angle) return angle >= BLUNT and 1e5 or tan(rad(angle)) end

local function Clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end

-- The section's knots at one station: { y, f } from the belly up. A knot is at a height (y) or a share (v) of what
-- stands above view.base.
local function Knots(front, base, yb, yt)
	local out, from, last = {}, Clamp(base or yb, yb, yt), yb
	for i, knot in ipairs(front) do
		local y = knot.y and Clamp(knot.y, yb, yt) or from + (yt - from) * knot.v
		if i == 1 then y = yb elseif i == #front then y = yt end
		last = max(last, y)
		out[i] = { y = last, f = knot.f }
	end
	return out
end

-- The section's width share at height y.
local function ShareAt(knots, y)
	if y <= knots[1].y then return knots[1].f end
	for i = 2, #knots do
		local a, b = knots[i - 1], knots[i]
		if y <= b.y then
			if b.y - a.y < 1e-6 then return b.f end
			return a.f + (b.f - a.f) * (y - a.y) / (b.y - a.y)
		end
	end
	return knots[#knots].f
end

-- The narrowest share over a height range: what a part as wide as the range needs.
local function LeastShare(knots, y0, y1)
	local least = min(ShareAt(knots, y0), ShareAt(knots, y1))
	for _, knot in ipairs(knots) do
		if knot.y > y0 and knot.y < y1 then least = min(least, knot.f) end
	end
	return max(MIN_SHARE, least)
end

local function Dist(box, z) return max(0, box.min.z - z - 0.1, z - box.max.z - 0.1) end -- samples snap this near

-- The envelope at z of value(box), falling away from each box at the end's angle (ahead of it ends.front, behind
-- ends.back). sign 1 takes the highest (a roof), -1 the lowest (a belly). Between z0 and z1, where the parts are, a gap
-- is bridged at no steeper than 45 degrees: a flat end is only flat at the end.
local function Envelope(boxes, z, ends, sign, value, z0, z1)
	local best = -huge
	for _, box in ipairs(boxes) do
		local fall = Fall(z > box.max.z and ends.front or ends.back)
		if z >= z0 and z <= z1 then fall = min(fall, 1) end
		best = max(best, sign * value(box) - fall * Dist(box, z))
	end
	return sign * best
end

-- A fair line: the samples pulled taut from end to end (their upper hull for sign 1, lower for -1), so an aircraft or a
-- boat has no hollows between its parts.
local function Taut(zs, values, sign)
	local hull = {}
	for i = 1, #zs do
		while #hull >= 2 do
			local a, b = hull[#hull - 1], hull[#hull]
			if sign * ((zs[b] - zs[a]) * (values[i] - values[a]) - (values[b] - values[a]) * (zs[i] - zs[a])) < 0 then break end
			hull[#hull] = nil
		end
		hull[#hull + 1] = i
	end
	local keep = {}
	for _, i in ipairs(hull) do keep[i] = true end
	local out = {}
	for i = 1, #zs do out[i] = keep[i] and values[i] or nil end
	local last = 1
	for _, j in ipairs(hull) do
		for i = last + 1, j - 1 do out[i] = values[last] + (values[j] - values[last]) * (zs[i] - zs[last]) / (zs[j] - zs[last]) end
		last = j
	end
	return out
end

-- Which samples a straightened line keeps: as few as it can while never cutting inside the samples (sign 1: the line is
-- on or above them, -1: on or below) and never standing more than tol off them.
local function Straighten(zs, values, sign, tol)
	local keep, i = { [1] = true }, 1
	while i < #zs do
		local far = i + 1
		for j = i + 2, #zs do
			local good = true
			for k = i + 1, j - 1 do
				local line = values[i] + (values[j] - values[i]) * (zs[k] - zs[i]) / (zs[j] - zs[i])
				local off = sign * (line - values[k])
				if off < -0.01 or off > tol then good = false break end
			end
			if good then far = j end
		end
		keep[far], i = true, far
	end
	return keep
end

local function Along(zs, values, keep, z)
	local last
	for i = 1, #zs do
		if keep[i] then
			if zs[i] >= z then
				if not last or zs[i] - zs[last] < 1e-9 then return values[i] end
				return values[last] + (values[i] - values[last]) * (z - zs[last]) / (zs[i] - zs[last])
			end
			last = i
		end
	end
	return values[last]
end

-- Samples, then straight lines: the stations { z, yb, yt, half } of the body round the boxes.
local function Stations(boxes, view)
	local z0, z1, y0, y1, x = huge, -huge, huge, -huge, 0
	for _, b in ipairs(boxes) do
		z0, z1, y0, y1 = min(z0, b.min.z), max(z1, b.max.z), min(y0, b.min.y), max(y1, b.max.y)
		x = max(x, abs(b.min.x), abs(b.max.x))
	end
	local reach = 4 * max(y1 - y0, 2 * x)
	local tipHigh, tipWide = min(view.tip or 8, y1 - y0), view.tipWide or 3
	-- room over and under the parts, for sections that narrow there (an oval, a V bottom)
	local over, under = (view.over or 0) * (y1 - y0), (view.under or 0) * (y1 - y0)
	local function Top(z) return Envelope(boxes, z, view.top, 1, function(b) return b.max.y + over end, z0, z1) end
	local function Bottom(z) return Envelope(boxes, z, view.bottom, -1, function(b) return b.min.y - under end, z0, z1) end
	local function Height(z) return Top(z) - Bottom(z) end
	-- an end runs on while the body is still taller than its tip
	local from, to = z0, z1
	while from - 1 > z0 - reach and Height(from - 1) >= tipHigh and Height(from - 1) < Height(from) + 0.5 do from = from - 1 end
	while to + 1 < z1 + reach and Height(to + 1) >= tipHigh and Height(to + 1) < Height(to) + 0.5 do to = to + 1 end
	local seen, zs = {}, {}
	local function Add(z)
		local key = floor(z * 100 + 0.5)
		if z >= from - 0.01 and z <= to + 0.01 and not seen[key] then seen[key], zs[#zs + 1] = true, z end
	end
	local steps = max(1, floor((to - from) / STEP + 0.5))
	for i = 0, steps do Add(from + (to - from) * i / steps) end
	for _, b in ipairs(boxes) do Add(b.min.z) Add(b.max.z) end
	table.sort(zs)
	-- samples a hair apart would give a line a near-vertical run and let it skip what lies between
	local apart = { zs[1] }
	for i = 2, #zs do
		if zs[i] - apart[#apart] > 0.05 then apart[#apart + 1] = zs[i] end
	end
	zs = apart
	local tops, bottoms, halves = {}, {}, {}
	for i, z in ipairs(zs) do
		tops[i], bottoms[i] = Top(z), Bottom(z)
		if tops[i] - bottoms[i] < 1 then tops[i] = bottoms[i] + 1 end
	end
	local tol = view.tol or 3
	if view.fair then tops, bottoms = Taut(zs, tops, 1), Taut(zs, bottoms, -1) end
	local keepTop, keepBottom = Straighten(zs, tops, 1, tol), Straighten(zs, bottoms, -1, tol)
	for i, z in ipairs(zs) do tops[i], bottoms[i] = Along(zs, tops, keepTop, z), Along(zs, bottoms, keepBottom, z) end
	-- the top view needs the section where each part is, so the side view is settled first
	local needs = {}
	for i, z in ipairs(zs) do
		local knots
		for _, b in ipairs(boxes) do
			if z >= b.min.z - 0.1 and z <= b.max.z + 0.1 then
				knots = knots or Knots(view.front, view.base, bottoms[i], tops[i])
				needs[b] = max(needs[b] or 0, max(abs(b.min.x), abs(b.max.x)) / LeastShare(knots, b.min.y, b.max.y))
			end
		end
	end
	for i, z in ipairs(zs) do
		halves[i] = max(tipWide, Envelope(boxes, z, view.plan, 1, function(b) return needs[b] or max(abs(b.min.x), abs(b.max.x)) end, z0, z1))
	end
	if view.fair or view.fairPlan then halves = Taut(zs, halves, 1) end
	local keepHalf = Straighten(zs, halves, 1, tol)
	local out = {}
	for i, z in ipairs(zs) do
		if i == 1 or i == #zs or keepTop[i] or keepBottom[i] or keepHalf[i] then
			out[#out + 1] = { z = z, yb = bottoms[i], yt = tops[i], half = Along(zs, halves, keepHalf, z) }
		end
	end
	return out
end

local function Same(a, b) return abs(a.x - b.x) + abs(a.y - b.y) + abs(a.z - b.z) < 0.01 end

-- A face from its corners with doubled points dropped; a bent quad becomes two triangles.
local function Face(faces, ...)
	local corners = {}
	for _, p in ipairs({ ... }) do
		if #corners == 0 or not Same(corners[#corners], p) then corners[#corners + 1] = p end
	end
	if #corners > 1 and Same(corners[1], corners[#corners]) then corners[#corners] = nil end
	if #corners < 3 then return end
	if #corners == 4 then
		local a, b, c, d = corners[1], corners[2], corners[3], corners[4]
		local ux, uy, uz, vx, vy, vz = b.x - a.x, b.y - a.y, b.z - a.z, c.x - a.x, c.y - a.y, c.z - a.z
		local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
		local len = math.sqrt(nx * nx + ny * ny + nz * nz)
		if len < 1e-6 or abs(nx * (d.x - a.x) + ny * (d.y - a.y) + nz * (d.z - a.z)) / len > 0.05 then
			Face(faces, a, b, c)
			Face(faces, a, c, d)
			return
		end
	end
	local a, b, c = corners[1], corners[2], corners[3]
	local ux, uy, uz, vx, vy, vz = b.x - a.x, b.y - a.y, b.z - a.z, c.x - a.x, c.y - a.y, c.z - a.z
	local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
	if nx * nx + ny * ny + nz * nz < 1e-4 then return end -- a sliver
	faces[#faces + 1] = { corners = corners }
end

local function Loft(name, stations, view)
	local rings = {}
	for i, s in ipairs(stations) do
		local knots, ring = Knots(view.front, view.base, s.yb, s.yt), {}
		for k, knot in ipairs(knots) do ring[k] = { x = s.half * knot.f, y = knot.y, z = s.z } end
		for k = #knots, 1, -1 do ring[#ring + 1] = { x = -s.half * knots[k].f, y = knots[k].y, z = s.z } end
		rings[i] = ring
	end
	local faces = {}
	local points, half = #rings[1], #rings[1] / 2
	for i = 1, #rings - 1 do
		local a, b = rings[i], rings[i + 1]
		for k = 1, points do
			local j = k % points + 1
			Face(faces, a[k], a[j], b[j], b[k])
		end
	end
	-- the end caps in horizontal strips, each convex though the whole section need not be
	local first, last = rings[1], rings[#rings]
	for k = 1, half - 1 do
		local l, m = points - k + 1, points - k
		Face(faces, last[k], last[k + 1], last[m], last[l])
		Face(faces, first[l], first[m], first[k + 1], first[k])
	end
	return TW.Loft.Finish({ name = name, faces = faces }, view.need or { front = 0, rear = 0, side = 0, top = 0, belly = 0 })
end

local function Contains(stations, view, x, y, z)
	if z < stations[1].z - 0.05 or z > stations[#stations].z + 0.05 then return false end
	for i = 2, #stations do
		local a, b = stations[i - 1], stations[i]
		if z <= b.z + 0.05 then
			local t = b.z - a.z < 1e-9 and 0 or Clamp((z - a.z) / (b.z - a.z), 0, 1)
			local yb, yt, half = a.yb + (b.yb - a.yb) * t, a.yt + (b.yt - a.yt) * t, a.half + (b.half - a.half) * t
			if y < yb - 0.05 or y > yt + 0.05 then return false end
			return abs(x) <= half * ShareAt(Knots(view.front, view.base, yb, yt), y) + 0.1
		end
	end
	return false
end

--- The body round boxes (clearances already added). view = { front = { { y | v, f } ... } belly to roof, base,
--- over / under = room above and below the parts as a share of the height,
--- top / bottom / plan = { front, back } (degrees a line may make with the long axis at each end; 90 is a flat end),
--- tip = smallest height an end closes to, tipWide, tol = how far a line may be straightened off the parts,
--- need = armour in mm, fair = lines pulled taut (no hollows), fairPlan = only the top view taut }. Returns inner, outer (outer is the inner lines moved out by the armour), or nil and why.
--- A body carries contains(x, y, z) and its stations { z, yb, yt, half }.
function Views.Body(name, boxes, view)
	if type(boxes) ~= "table" or #boxes == 0 then return nil, "no boxes" end
	if type(view) ~= "table" or not (view.front and view.top and view.bottom and view.plan) then return nil, "no views" end
	local stations = Stations(boxes, view)
	if #stations < 2 then return nil, "the views leave nothing" end
	local inner = Loft(name, stations, view)
	inner.stations = stations
	inner.contains = function(x, y, z) return Contains(stations, view, x, y, z) end
	local need = view.need
	if not need then return inner, inner end
	local grown = {}
	for i, s in ipairs(stations) do
		local z = s.z + (i == 1 and -need.rear / 25.4 or i == #stations and need.front / 25.4 or 0)
		grown[i] = { z = z, yb = s.yb - need.belly / 25.4, yt = s.yt + need.top / 25.4, half = s.half + need.side / 25.4 }
	end
	local outer = Loft(name, grown, view)
	outer.stations, outer.view = grown, view
	return inner, outer
end

--- The roof height, belly height and half width of a body's top view at z, and its section's share at height y.
function Views.At(body, z)
	local s = body.stations
	local a, b = s[1], s[1]
	for i = 2, #s do
		a, b = s[i - 1], s[i]
		if z <= b.z then break end
	end
	local t = b.z - a.z < 1e-9 and 0 or Clamp((z - a.z) / (b.z - a.z), 0, 1)
	return a.yt + (b.yt - a.yt) * t, a.yb + (b.yb - a.yb) * t, a.half + (b.half - a.half) * t
end

--- The half width of a body's surface at height y and station z.
function Views.Side(body, y, z)
	local yt, yb, half = Views.At(body, z)
	return half * ShareAt(Knots(body.view.front, body.view.base, yb, yt), y)
end
