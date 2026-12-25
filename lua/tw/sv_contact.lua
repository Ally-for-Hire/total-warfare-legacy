-- Hull contact between vehicles. A vehicle's armour is parented to its baseplate (as players build it) and parented
-- parts have no physics collision, so two hulls passed through each other down to their floor plates. ACF answers this
-- for crewed baseplates only (acf_baseplate/modules/repulsion.lua, spheres); this is the same answer for TW's: each
-- vehicle's hull as an oriented box, and an inelastic rigid-body impulse where two boxes overlap, shared by mass.
local TW = TW
TW.Contact = TW.Contact or {}
local C = TW.Contact

local PUSH_RATE, PUSH_MAX = 6, 120 -- overlap closes at depth x rate per second, never faster than this (u/s)
local REFRESH, HALF_MAX = 10, 400 -- seconds between hull re-measures; no hull is wider or longer than twice this
local HULL_CLASS = { starfall_prop = true, prop_physics = true, primitive_shape = true }
local abs, min, max, sqrt = math.abs, math.min, math.max, math.sqrt

-- A body: { x, y, z = box centre, fx, fy = unit forward on the ground, hl, hw, hz = half length, width, height,
-- vx, vy = velocity, w = yaw rate (rad/s), im = 1/mass, ii = 1/yaw inertia }. im = ii = 0: immovable.

local function Reach(body, nx, ny) -- half extent of the box along a ground direction
	return body.hl * abs(body.fx * nx + body.fy * ny) + body.hw * abs(body.fx * ny - body.fy * nx)
end

local function Corners(body, other, sum) -- adds body's corners that lie inside other
	local fx, fy = body.fx, body.fy
	for l = -1, 1, 2 do
		for s = -1, 1, 2 do
			local x = body.x + fx * body.hl * l - fy * body.hw * s
			local y = body.y + fy * body.hl * l + fx * body.hw * s
			local dx, dy = x - other.x, y - other.y
			if abs(dx * other.fx + dy * other.fy) <= other.hl and abs(dy * other.fx - dx * other.fy) <= other.hw then
				sum.x, sum.y, sum.n = sum.x + x, sum.y + y, sum.n + 1
			end
		end
	end
end

--- nil when the hulls are apart, else nx, ny (from a to b), depth, contact x, y.
function C.Overlap(a, b)
	if abs(a.z - b.z) >= a.hz + b.hz then return end
	local dx, dy = b.x - a.x, b.y - a.y
	local depth, nx, ny
	for i = 1, 4 do -- separating axis test over both boxes' axes
		local body = i <= 2 and a or b
		local ax, ay = body.fx, body.fy
		if i % 2 == 0 then ax, ay = -ay, ax end
		local along = dx * ax + dy * ay
		local gap = Reach(a, ax, ay) + Reach(b, ax, ay) - abs(along)
		if gap <= 0 then return end
		if not depth or gap < depth then
			depth, nx, ny = gap, ax, ay
			if along < 0 then nx, ny = -ax, -ay end
		end
	end
	local sum = { x = 0, y = 0, n = 0 }
	Corners(a, b, sum)
	Corners(b, a, sum)
	if sum.n == 0 then return nx, ny, depth, (a.x + b.x) / 2, (a.y + b.y) / 2 end -- crossed like a plus sign
	return nx, ny, depth, sum.x / sum.n, sum.y / sum.n
end

--- The velocity and yaw-rate change of each body: dvax, dvay, dwa, dvbx, dvby, dwb; nil when nothing is to be done.
function C.Solve(a, b)
	if a.im == 0 and b.im == 0 then return end
	local nx, ny, depth, px, py = C.Overlap(a, b)
	if not nx then return end
	local rax, ray, rbx, rby = px - a.x, py - a.y, px - b.x, py - b.y
	local closing = (b.vx - b.w * rby - a.vx + a.w * ray) * nx + (b.vy + b.w * rbx - a.vy - a.w * rax) * ny
	local need = min(depth * PUSH_RATE, PUSH_MAX) - closing -- the normal speed apart still missing
	if need <= 0 then return end
	local ta, tb = rax * ny - ray * nx, rbx * ny - rby * nx
	local j = need / (a.im + b.im + ta * ta * a.ii + tb * tb * b.ii)
	return -j * nx * a.im, -j * ny * a.im, -j * ta * a.ii, j * nx * b.im, j * ny * b.im, j * tb * b.ii
end

-- The hull's box in the baseplate's frame: the plate and the armour parented to it. Turret and gun parts are left out
-- (they swing), as are meshes with no real bounds.
local function Measure(plate)
	local lo, hi = plate:OBBMins(), plate:OBBMaxs()
	local x0, y0, z0, x1, y1, z1 = lo.x, lo.y, lo.z, hi.x, hi.y, hi.z
	local queue, i = { plate }, 1
	while queue[i] and i <= 600 do
		for _, child in pairs(queue[i]:GetChildren()) do -- keys need not start at 1
			local class = child:GetClass()
			if class ~= "acf_turret" then
				queue[#queue + 1] = child
				if HULL_CLASS[class] then
					local a, b = child:OBBMins(), child:OBBMaxs()
					for corner = 0, 7 do
						local p = plate:WorldToLocal(child:LocalToWorld(Vector(corner % 2 == 0 and a.x or b.x,
							math.floor(corner / 2) % 2 == 0 and a.y or b.y, corner < 4 and a.z or b.z)))
						x0, y0, z0, x1, y1, z1 = min(x0, p.x), min(y0, p.y), min(z0, p.z), max(x1, p.x), max(y1, p.y), max(z1, p.z)
					end
				end
			end
		end
		i = i + 1
	end
	return { mid = Vector((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), hl = min((x1 - x0) / 2, HALF_MAX),
		hw = min((y1 - y0) / 2, HALF_MAX), hz = min((z1 - z0) / 2, HALF_MAX) }
end

C.Measure = Measure -- tests

local Hulls = setmetatable({}, { __mode = "k" }) -- [baseplate] = measured box, wheels (unparented bodies), when

local function Hull(plate, now)
	local hull = Hulls[plate]
	if hull and now < hull.at then return hull end
	hull = Measure(plate)
	hull.at, hull.bodies = now + REFRESH, {}
	for ent in pairs(constraint.GetAllConstrainedEntities(plate) or {}) do
		if IsValid(ent) and ent ~= plate and not IsValid(ent:GetParent()) then hull.bodies[#hull.bodies + 1] = ent end
	end
	Hulls[plate] = hull
	return hull
end

local function Body(plate, phys, hull)
	local forward = plate:GetForward()
	local flat = sqrt(forward.x * forward.x + forward.y * forward.y)
	if flat < 0.3 then return end -- standing on its nose or tail
	local mid, v = plate:LocalToWorld(hull.mid), phys:GetVelocity()
	local body = { x = mid.x, y = mid.y, z = mid.z, fx = forward.x / flat, fy = forward.y / flat, hl = hull.hl, hw = hull.hw,
		hz = hull.hz, vx = v.x, vy = v.y, w = math.rad(phys:LocalToWorldVector(phys:GetAngleVelocity()).z), im = 0, ii = 0 }
	if phys:IsMotionEnabled() and not plate:IsPlayerHolding() then
		local contraption = plate.CFW_GetContraption and plate:CFW_GetContraption()
		local mass = max(contraption and tonumber(contraption.totalMass) or 0, phys:GetMass(), 1)
		body.im, body.ii = 1 / mass, 12 / (mass * 4 * (hull.hl * hull.hl + hull.hw * hull.hw + 1))
	end
	return body
end

-- One push never changes a body by more than this: a NaN (a body with a broken pose) or a runaway value handed to the
-- physics solver faults vphysics.dll, so it is dropped or bounded here.
local DV_MAX, DW_MAX, HUGE = 1500, 12, math.huge -- u/s, rad/s
C.DV_MAX, C.DW_MAX = DV_MAX, DW_MAX

--- dvx, dvy, dw bounded to DV_MAX (as a vector, keeping its direction) and DW_MAX; nil when any is not a finite number.
function C.Bounded(dvx, dvy, dw)
	for _, n in ipairs({ dvx, dvy, dw }) do
		if type(n) ~= "number" or n ~= n or n == HUGE or n == -HUGE then return nil end
	end
	local speed = sqrt(dvx * dvx + dvy * dvy)
	if speed > DV_MAX then dvx, dvy = dvx * DV_MAX / speed, dvy * DV_MAX / speed end
	return dvx, dvy, min(max(dw, -DW_MAX), DW_MAX)
end

local function Push(ent, body, dvx, dvy, dw)
	local phys = ent:GetPhysicsObject()
	if not (IsValid(phys) and phys:IsMotionEnabled()) then return end
	dvx, dvy, dw = C.Bounded(dvx, dvy, dw)
	if not dvx then return end
	local pos = phys:GetPos()
	phys:AddVelocity(Vector(dvx - dw * (pos.y - body.y), dvy + dw * (pos.x - body.x), 0)) -- the whole vehicle, as one
	phys:AddAngleVelocity(phys:WorldToLocalVector(Vector(0, 0, math.deg(dw))))
	phys:Wake()
end

local function Move(plate, body, hull, dvx, dvy, dw, now)
	if body.im == 0 then return end
	Push(plate, body, dvx, dvy, dw)
	body.vx, body.vy, body.w = body.vx + dvx, body.vy + dvy, body.w + dw -- a second contact this tick sees it
	for _, ent in ipairs(hull.bodies) do if IsValid(ent) then Push(ent, body, dvx, dvy, dw) end end
	if now >= (hull.clang or 0) and dvx * dvx + dvy * dvy > 900 then
		hull.clang = now + 0.75
		plate:EmitSound("MetalVehicle.ImpactSoft", 90)
	end
end

local function Crewed(plate)
	local contraption = plate.CFW_GetContraption and plate:CFW_GetContraption()
	return contraption and contraption.ACF_TrackPlayers and next(contraption.ACF_TrackPlayers) ~= nil
end

--- One pass over every baseplate pair with a TW vehicle in it; pairs ACF already handles (both crewed) are ACF's.
function C.Tick(now)
	local list = ACF and ACF.ActiveBaseplatesArray
	if not istable(list) or #list < 2 then return end
	local near, n = {}, 0
	for _, plate in ipairs(list) do
		local phys = IsValid(plate) and plate:GetPhysicsObject()
		if phys and IsValid(phys) then
			local hull = Hull(plate, now)
			hull.ours = hull.ours or plate.TW_Unit ~= nil -- a wreck stays TW's after its unit is gone
			n = n + 1
			near[n] = { plate = plate, phys = phys, hull = hull, pos = plate:GetPos(), reach = hull.hl + hull.hw + hull.mid:Length() }
		end
	end
	for i = 1, n do
		for j = i + 1, n do
			local p, q = near[i], near[j]
			local reach = p.reach + q.reach
			if (p.hull.ours or q.hull.ours) and p.pos:DistToSqr(q.pos) < reach * reach then
				p.body = p.body or Body(p.plate, p.phys, p.hull)
				q.body = q.body or Body(q.plate, q.phys, q.hull)
				local a, b = p.body, q.body
				if a and b and not (Crewed(p.plate) and Crewed(q.plate)) then
					local ax, ay, aw, bx, by, bw = C.Solve(a, b)
					if ax then
						Move(p.plate, a, p.hull, ax, ay, aw, now)
						Move(q.plate, b, q.hull, bx, by, bw, now)
					end
				end
			end
		end
	end
end

hook.Add("Tick", "TW_HullContact", function() if not TW.Asleep then C.Tick(CurTime()) end end)
