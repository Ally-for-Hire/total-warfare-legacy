-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Mount validator (dev/docs/VEHICLE_GEN.md, task G2): a fitting is placed where a ray meets the armour, aligned to the surface
-- normal, and must pass every check before it is kept. Pure Lua with no engine calls, so dev/tests/run_tests.lua covers it.
-- Surfaces and parts are axis-aligned boxes here: the prototype's checks run on meshes, and the game port gets the same
-- checks from the plates (VEHICLE_GEN.md G8). Parts are built in their own frame (origin on the surface, +Y out of it).

TW = TW or {}
TW.Mount = TW.Mount or {}
local Mount = TW.Mount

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
local function RayBox(origin, dir, box)
	local enterDist, exitDist, normal = -huge, huge, nil
	for _, axis in ipairs(AXES) do
		local dirAxis = dir[axis]
		if abs(dirAxis) < 1e-12 then
			if origin[axis] < box.min[axis] or origin[axis] > box.max[axis] then return nil end
		else
			local minDist, maxDist = (box.min[axis] - origin[axis]) / dirAxis, (box.max[axis] - origin[axis]) / dirAxis
			local enters, exits = minDist, maxDist
			if minDist > maxDist then enters, exits = maxDist, minDist end
			if enters > enterDist then
				enterDist = enters
				normal = V(0, 0, 0)
				normal[axis] = dirAxis > 0 and -1 or 1 -- moving +axis, the ray enters through the min face (outward -axis)
			end
			if exits < exitDist then exitDist = exits end
			if enterDist > exitDist then return nil end
		end
	end
	if not normal or enterDist < 0 then return nil end
	return enterDist, normal
end

--- The nearest hit of a ray on any box: distance and the face normal, or nil.
local function RayBoxes(origin, dir, boxes)
	local nearest, nearestNormal
	for _, box in ipairs(boxes) do
		local dist, normal = RayBox(origin, dir, box)
		if dist and (not nearest or dist < nearest) then nearest, nearestNormal = dist, normal end
	end
	return nearest, nearestNormal
end

local function Overlap(boxA, boxB)
	for _, axis in ipairs(AXES) do
		if boxA.min[axis] > boxB.max[axis] or boxB.min[axis] > boxA.max[axis] then return false end
	end
	return true
end

--- The part's box in the world: its local box (x across, y out of the surface, z along) placed on hit with the basis X, n, Z.
local function WorldBox(hit, across, normal, along, part)
	local low, high = V(huge, huge, huge), V(-huge, -huge, -huge)
	for _, x in ipairs({ -part.w / 2, part.w / 2 }) do
		for _, y in ipairs({ 0, part.h }) do
			for _, z in ipairs({ -part.d / 2, part.d / 2 }) do
				local corner = Add(Add(Add(hit, across, x), normal, y), along, z)
				for _, axis in ipairs(AXES) do
					low[axis] = min(low[axis], corner[axis])
					high[axis] = max(high[axis], corner[axis])
				end
			end
		end
	end
	for _, axis in ipairs(AXES) do
		low[axis] = low[axis] + SHRINK
		high[axis] = high[axis] - SHRINK
	end
	return { min = low, max = high }
end

--- Try to mount one part from one ray origin. ctx: surfaces (boxes the part may sit on), placed (parts kept so far, each
--- {name, bb}; appended to on success), keep (boxes the gun's path needs clear), hull ({zc, Hy, gy, swR, reach} for the turret
--- sweep, reach being how far from the turret's centre the muzzle gets; optional). part: {name, w, h, d, fx, fz, minY (optional), hull (true for a hull part, optional)}.
--- Returns nil when the part is mounted, else the reason it was refused.
local function TryOne(ctx, part, from, dir)
	local unitDir = Norm(dir)
	local dist, normal, surface = ctx.cast(from, unitDir)
	if not dist then return "no surface" end
	local hit = Add(from, unitDir, dist)
	if Dot(normal, unitDir) > GRAZING then return "grazing" end
	if part.minY and hit.y < part.minY then return "wrong surface" end

	-- the part's frame: normal points out of the surface, across and along lie in it
	local reference = abs(normal.y) > 0.9 and V(0, 0, 1) or V(0, 1, 0)
	local along = Norm(Add(reference, normal, -Dot(reference, normal)))
	local across = Cross(normal, along)

	local supported = 0
	for _, spot in ipairs(FOOT) do
		local footOrigin = Add(Add(Add(hit, across, spot[1] * part.fx), along, spot[2] * part.fz), normal, SUPPORT_REACH)
		local footDist = ctx.cast(footOrigin, Norm(Add(V(0, 0, 0), normal, -1)))
		if footDist and abs(footDist - SUPPORT_REACH) < SUPPORT_TOL then supported = supported + 1 end
	end
	if supported < SUPPORT_NEEDED then return "not fully supported" end

	local box = WorldBox(hit, across, normal, along, part)
	for _, spot in ipairs(ctx.placed) do
		if Overlap(box, spot.bb) then return "overlaps " .. spot.name end
	end
	for _, keepBox in ipairs(ctx.keep or {}) do
		if Overlap(box, keepBox) then return "in the gun's way" end
	end
	local sweep = ctx.hull
	if part.hull and sweep then
		local nearX = max(box.min.x, min(0, box.max.x))
		local nearZ = max(box.min.z, min(sweep.zc, box.max.z))
		local dist = sqrt(nearX * nearX + (nearZ - sweep.zc) ^ 2)
		local limit = dist < sweep.swR and sweep.Hy + SWEEP_CLEAR or sweep.gy - SWEEP_BELOW
		if dist < (sweep.reach or huge) and box.max.y > limit then return "turret or gun would sweep it" end
	end

	-- where it landed, for the look (sv_kit.lua): the hit point, its frame and what the cast says it hit
	ctx.placed[#ctx.placed + 1] = { name = part.name, bb = box, at = hit, across = across, normal = normal, along = along,
		surface = surface }
	return nil
end

--- Mount a part from the first origin (of froms, tried in order) that passes every check. Returns nil on success, else
--- the reason from the last origin tried.
function Mount.Place(ctx, part, froms, dir)
	local reason = "no origin"
	for _, from in ipairs(froms) do
		reason = TryOne(ctx, part, from, dir)
		if not reason then return nil end
	end
	return reason
end

--- A fresh context: the surfaces to mount on, and optional gun keep-clear boxes and turret sweep numbers. cast (optional)
--- replaces the boxes: cast(origin, unitDir) returns the distance, the outward normal and what was hit, or nil.
function Mount.Context(surfaces, keep, hull, cast)
	cast = cast or function(origin, dir) return RayBoxes(origin, dir, surfaces) end
	return { surfaces = surfaces, placed = {}, keep = keep, hull = hull, cast = cast }
end
