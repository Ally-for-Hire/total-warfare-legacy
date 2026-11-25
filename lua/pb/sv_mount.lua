-- Mount validator (dev/docs/VEHICLE_GEN.md, task G2): a fitting is placed where a ray meets the armour, aligned to the surface
-- normal, and must pass every check before it is kept. Pure Lua with no engine calls, so dev/tests/run_tests.lua covers it.
-- Surfaces and parts are axis-aligned boxes here: the prototype's checks run on meshes, and the game port gets the same
-- checks from the plates (VEHICLE_GEN.md G8). Parts are built in their own frame (origin on the surface, +Y out of it).

PB = PB or {}
PB.Mount = PB.Mount or {}
local Mount = PB.Mount

local huge, abs, sqrt, max, min = math.huge, math.abs, math.sqrt, math.max, math.min

local SHRINK = 0.4           -- overlap and the sweep use the part's box shrunk by this, so touching faces are not overlap
local SUPPORT_REACH = 3      -- footprint rays start this far off the surface and look back at it
local SUPPORT_TOL = 1.2      -- a footprint ray must find the surface within this of SUPPORT_REACH
local SUPPORT_NEEDED = 4     -- of the five footprint rays
local GRAZING = -0.3         -- the ray must come at the surface more square than this (dot of normal and ray direction)
local SWEEP_CLEAR = 2.6      -- near the turret, hull parts may rise this far above the roof
local SWEEP_BELOW = 5        -- far from the turret, hull parts stay this far under the gun pivot
local FOOT = { { 0, 0 }, { 0.8, 0.8 }, { -0.8, 0.8 }, { 0.8, -0.8 }, { -0.8, -0.8 } }
local AXES = { "x", "y", "z" }

local function V(x, y, z) return { x = x, y = y, z = z } end
local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Add(a, b, s) s = s or 1 return V(a.x + b.x * s, a.y + b.y * s, a.z + b.z * s) end
local function Norm(a)
	local l = sqrt(Dot(a, a))
	return V(a.x / l, a.y / l, a.z / l)
end
local function Cross(a, b) return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end

--- Where a ray (origin o, unit direction d) first meets box b (min/max corners, a face counts): distance and the outward
--- normal of the face it enters through. A ray that starts inside a box, or points away from it, meets nothing.
local function RayBox(o, d, b)
	local tmin, tmax, normal = -huge, huge, nil
	for _, a in ipairs(AXES) do
		local da = d[a]
		if abs(da) < 1e-12 then
			if o[a] < b.min[a] or o[a] > b.max[a] then return nil end
		else
			local t1, t2 = (b.min[a] - o[a]) / da, (b.max[a] - o[a]) / da
			local enter, exit = t1, t2
			if t1 > t2 then enter, exit = t2, t1 end
			if enter > tmin then
				tmin = enter
				normal = V(0, 0, 0)
				normal[a] = da > 0 and -1 or 1 -- moving +axis, the ray enters through the min face (outward -axis)
			end
			if exit < tmax then tmax = exit end
			if tmin > tmax then return nil end
		end
	end
	if not normal or tmin < 0 then return nil end
	return tmin, normal
end

--- The nearest hit of a ray on any box: distance and the face normal, or nil.
local function RayBoxes(o, d, boxes)
	local best, bestN
	for _, b in ipairs(boxes) do
		local t, n = RayBox(o, d, b)
		if t and (not best or t < best) then best, bestN = t, n end
	end
	return best, bestN
end

local function Overlap(a, b)
	for _, ax in ipairs(AXES) do
		if a.min[ax] > b.max[ax] or b.min[ax] > a.max[ax] then return false end
	end
	return true
end

--- The part's box in the world: its local box (x across, y out of the surface, z along) placed on hit with the basis X, n, Z.
local function WorldBox(hit, xValue, n, zValue, part)
	local lo, hi = V(huge, huge, huge), V(-huge, -huge, -huge)
	for _, lx in ipairs({ -part.w / 2, part.w / 2 }) do
		for _, ly in ipairs({ 0, part.h }) do
			for _, lz in ipairs({ -part.d / 2, part.d / 2 }) do
				local c = Add(Add(Add(hit, xValue, lx), n, ly), zValue, lz)
				for _, ax in ipairs(AXES) do
					lo[ax] = min(lo[ax], c[ax])
					hi[ax] = max(hi[ax], c[ax])
				end
			end
		end
	end
	for _, ax in ipairs(AXES) do
		lo[ax] = lo[ax] + SHRINK
		hi[ax] = hi[ax] - SHRINK
	end
	return { min = lo, max = hi }
end

--- Try to mount one part from one ray origin. ctx: surfaces (boxes the part may sit on), placed (parts kept so far, each
--- {name, bb}; appended to on success), keep (boxes the gun's path needs clear), hull ({zc, Hy, gy, swR} for the turret
--- sweep; optional). part: {name, w, h, d, fx, fz, minY (optional), hull (true for a hull part, optional)}.
--- Returns nil when the part is mounted, else the reason it was refused.
local function TryOne(ctx, part, from, dir)
	local d = Norm(dir)
	local t, n = RayBoxes(from, d, ctx.surfaces)
	if not t then return "no surface" end
	local hit = Add(from, d, t)
	if Dot(n, d) > GRAZING then return "grazing" end
	if part.minY and hit.y < part.minY then return "wrong surface" end

	-- the frame: n is out of the surface, X and Z lie in it
	local ref = abs(n.y) > 0.9 and V(0, 0, 1) or V(0, 1, 0)
	local zValue = Norm(Add(ref, n, -Dot(ref, n)))
	local xValue = Cross(n, zValue)

	local hits = 0
	for _, p in ipairs(FOOT) do
		local o = Add(Add(Add(hit, xValue, p[1] * part.fx), zValue, p[2] * part.fz), n, SUPPORT_REACH)
		local q = RayBoxes(o, Norm(Add(V(0, 0, 0), n, -1)), ctx.surfaces)
		if q and abs(q - SUPPORT_REACH) < SUPPORT_TOL then hits = hits + 1 end
	end
	if hits < SUPPORT_NEEDED then return "not fully supported" end

	local bb = WorldBox(hit, xValue, n, zValue, part)
	for _, p in ipairs(ctx.placed) do
		if Overlap(bb, p.bb) then return "overlaps " .. p.name end
	end
	for _, k in ipairs(ctx.keep or {}) do
		if Overlap(bb, k) then return "in the gun's way" end
	end
	local h = ctx.hull
	if part.hull and h then
		local cx = max(bb.min.x, min(0, bb.max.x))
		local cz = max(bb.min.z, min(h.zc, bb.max.z))
		local near = sqrt(cx * cx + (cz - h.zc) ^ 2) < h.swR
		local limit = near and h.Hy + SWEEP_CLEAR or h.gy - SWEEP_BELOW
		if bb.max.y > limit then return "turret or gun would sweep it" end
	end

	ctx.placed[#ctx.placed + 1] = { name = part.name, bb = bb }
	return nil
end

--- Mount a part from the first origin (of froms, tried in order) that passes every check. Returns nil on success, else
--- the reason from the last origin tried.
function Mount.Place(ctx, part, froms, dir)
	local why = "no origin"
	for _, from in ipairs(froms) do
		why = TryOne(ctx, part, from, dir)
		if not why then return nil end
	end
	return why
end

--- A fresh context: the surfaces to mount on, and optional gun keep-clear boxes and turret sweep numbers.
function Mount.Context(surfaces, keep, hull)
	return { surfaces = surfaces, placed = {}, keep = keep, hull = hull }
end
