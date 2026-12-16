-- Prediction: the chance a shot along `dir` hits a body, before it is fired. One rule for player and AI: it reads only
-- the muzzle, the aim line, the item's spread and pellet count, and the body. No state kept and no hooks. Step 1 of
-- dev/docs/BUILD_PLAN.md: it decides nothing; the choice log (tw/dev/sv_choice_log.lua) measures how right it is.
-- Two steps: the boxes a bullet could hit give the part of the spread worth looking at (exact area, so a tiny distant
-- body is still resolved), then engine traces inside that part say how much of it really reaches the body (shape, cover).
-- Not yet counted: armour and penetration, travel time, a believed (unseen) position.
TW.Predict = TW.Predict or {}
local P = TW.Predict
local SAMPLES = 32 -- engine traces a prediction may spend: its CPU budget
local GOLDEN = 0.6180339887 -- spreads the samples evenly without random numbers, so a prediction repeats
local Trace, Result = {}, {}
Trace.output, Trace.mask = Result, MASK_SHOT
local UP = Vector(0, 0, 1)

-- Chance that one spread component falls below v (in units of the spread): the engine averages two uniforms.
local function Below(v)
	if v <= -1 then return 0 end
	if v >= 1 then return 1 end
	if v < 0 then return (1 + v) * (1 + v) * 0.5 end
	return 1 - (1 - v) * (1 - v) * 0.5
end
P.Below = Below

-- The spread offset (in units of the spread) below which a share u of bullets falls: Below, inverted.
local function Offset(u)
	if u < 0.5 then return math.sqrt(2 * u) - 1 end
	return 1 - math.sqrt(2 * (1 - u))
end

-- The two spread axes are independent, so in probability space a box is a rectangle and the chance of hitting any box
-- is the area of their union: overlapping boxes count once.
local Rects, Edges, Spans, Count = {}, {}, {}, 0
local Parts, Made = {}, 0 -- the union cut into pieces that do not overlap: x1, x2, y1, y2, area up to and including it

local function ByLow(a, b) return a[3] < b[3] end

local function Piece(x1, x2, y1, y2, before)
	Made = Made + 1
	local part = Parts[Made] or {}
	Parts[Made] = part
	part[1], part[2], part[3], part[4], part[5] = x1, x2, y1, y2, before + (x2 - x1) * (y2 - y1)
	return part[5]
end

local function Union()
	for i = #Edges, Count * 2 + 1, -1 do Edges[i] = nil end
	for i = 1, Count do Edges[i * 2 - 1], Edges[i * 2] = Rects[i][1], Rects[i][2] end
	table.sort(Edges)
	local area = 0
	Made = 0
	for e = 1, Count * 2 - 1 do
		local a, b = Edges[e], Edges[e + 1]
		if b > a then
			local n = 0
			for i = 1, Count do
				local r = Rects[i]
				if r[1] <= a and r[2] >= b then n = n + 1 Spans[n] = r end
			end
			for i = #Spans, n + 1, -1 do Spans[i] = nil end
			table.sort(Spans, ByLow)
			local low, top = 0, 0
			for i = 1, n do
				local r = Spans[i]
				if r[3] > top then
					if top > low then area = Piece(a, b, low, top, area) end
					low = r[3]
				end
				top = math.max(top, r[4])
			end
			if top > low then area = Piece(a, b, low, top, area) end
		end
	end
	return area
end

-- Add the box centred `rel` from the muzzle, half as wide as w and half as tall as h.
local function Land(rel, dir, right, up, w, h, sx, sy)
	local ahead = rel:Dot(dir)
	if ahead <= 1 then return end
	local x, y = rel:Dot(right) / ahead, rel:Dot(up) / ahead
	w, h = w / ahead, h / ahead
	local x1, x2 = Below((x - w) / sx), Below((x + w) / sx)
	local y1, y2 = Below((y - h) / sy), Below((y + h) / sy)
	if x2 <= x1 or y2 <= y1 then return end
	Count = Count + 1
	local r = Rects[Count] or {}
	Rects[Count] = r
	r[1], r[2], r[3], r[4] = x1, x2, y1, y2
end

-- The model's own hitboxes, as posed now: what a bullet is traced against. false when the model has none.
local function Boxes(src, dir, right, up, sx, sy, target)
	local set = target.GetHitboxSet and target:GetHitboxSet()
	local count = set and target:GetHitBoxCount(set) or 0
	local placed = 0
	for box = 0, count - 1 do
		local bone = target:GetHitBoxBone(box, set)
		local pos, ang
		if bone then pos, ang = target:GetBonePosition(bone) end
		if pos then
			local mins, maxs = target:GetHitBoxBounds(box, set)
			local f, r, u = ang:Forward(), ang:Right(), ang:Up()
			local e = (maxs - mins) * 0.5
			local c = (mins + maxs) * 0.5
			local at = pos + f * c.x - r * c.y + u * c.z -- an angle's right is the bone's -Y
			local w = math.abs(f:Dot(right)) * e.x + math.abs(r:Dot(right)) * e.y + math.abs(u:Dot(right)) * e.z
			local h = math.abs(f:Dot(up)) * e.x + math.abs(r:Dot(up)) * e.y + math.abs(u:Dot(up)) * e.z
			Land(at - src, dir, right, up, w, h, sx, sy)
			placed = placed + 1
		end
	end
	return placed > 0
end

-- The share of the union's area from which a bullet reaches the target: samples spread over it, each traced.
local function Reach(src, dir, right, up, sx, sy, area, far, target, shooter)
	local part, hits = 1, 0
	Trace.start, Trace.filter = src, shooter
	for k = 1, SAMPLES do
		local at = (k - 0.5) / SAMPLES * area
		while part < Made and Parts[part][5] < at do part = part + 1 end
		local q = Parts[part]
		local size = (q[2] - q[1]) * (q[4] - q[3])
		local x = Offset(q[1] + (q[2] - q[1]) * math.max(0, math.min((at - q[5] + size) / size, 1)))
		local y = Offset(q[3] + (q[4] - q[3]) * (k * GOLDEN % 1))
		if x * x + y * y <= 1 then -- the engine never fires outside the unit circle
			Trace.endpos = src + (dir + right * (x * sx) + up * (y * sy)) * far
			util.TraceLine(Trace)
			if Result.Entity == target then hits = hits + 1 end
		end
	end
	return hits / SAMPLES
end

-- p, seen: the chance at least one of `num` bullets hits `target`, and the share of the possible area that reaches it.
-- `dir` is a unit vector; sx, sy the spread as FireBullets takes it.
function P.Hit(src, dir, sx, sy, num, target, shooter)
	local mins, maxs = target:WorldSpaceAABB()
	local right = dir:Cross(UP)
	if right:LengthSqr() < 1e-6 then right = Vector(0, 1, 0) end -- aiming straight up or down
	right:Normalize()
	local up = right:Cross(dir)
	sx, sy = math.max(sx, 1e-4), math.max(sy, 1e-4)
	local centre, size = (mins + maxs) * 0.5, maxs - mins
	Count = 0
	if not Boxes(src, dir, right, up, sx, sy, target) then -- no hitboxes: the bounding box
		local w = size.x * 0.5 * math.abs(right.x) + size.y * 0.5 * math.abs(right.y)
		Land(centre - src, dir, right, up, w, size.z * 0.5 * math.abs(up.z), sx, sy)
	end
	if Count == 0 then return 0, 0 end
	local area = Union()
	if area <= 0 then return 0, 0 end
	local far = (centre - src):Length() + size:Length()
	local seen = Reach(src, dir, right, up, sx, sy, area, far, target, shooter)
	return 1 - (1 - math.min(area * seen, 1)) ^ math.max(num, 1), seen
end
