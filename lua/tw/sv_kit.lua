-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Kit: how far a gun can dip and turn before its barrel meets the vehicle's own plates. Pure Lua, in the generator's frame
-- (x right, y up, z forward).
TW = TW or {}
local Kit = {}
TW.Kit = Kit

local sin, cos, abs, floor = math.sin, math.cos, math.abs, math.floor

-- the gun's depression: at most this, checked all round in steps, the barrel's radius below
-- its axis, and how far ahead of the pivot the barrel starts
local DEPRESSION_MAX, DEPRESSION_STEP, BARREL_CLEARANCE, BARREL_ROOT = 10, 5, 3, 4
local RAISE_MOST = -30 -- degrees up: the most a blocked gun is asked to lift before the design is hopeless
local INSIDE_TOLERANCE = 1e-4

local function V(x, y, z) return { x = x, y = y, z = z } end
local function Sub(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end
local function Add(a, b, s) return V(a.x + b.x * s, a.y + b.y * s, a.z + b.z * s) end
local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Cross(a, b) return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end

-- The plates as a ray target ----------------------------------------------------------------

local function InsideFace(face, p)
	local corners, sign = face.corners, 0
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		local side = Dot(Cross(Sub(b, a), Sub(p, a)), face.normal)
		if abs(side) > INSIDE_TOLERANCE then
			local s = side > 0 and 1 or -1
			if sign ~= 0 and s ~= sign then return false end
			sign = s
		end
	end
	return true
end

-- cast(origin, unitDir): the nearest plate facing the ray: distance, outward normal and the part it belongs to.
local function PlateCaster(bodies)
	local faces = {}
	for _, body in ipairs(bodies) do
		local part = TW.Slabs.PartOf(body.name)
		for _, face in ipairs(body.faces) do faces[#faces + 1] = { corners = face.corners, normal = face.normal, part = part } end
	end
	return function(origin, dir)
		local nearest, normal, part
		for _, face in ipairs(faces) do
			local facing = Dot(face.normal, dir)
			if facing < -1e-9 then
				local dist = Dot(face.normal, Sub(face.corners[1], origin)) / facing
				if dist >= 0 and (not nearest or dist < nearest) and InsideFace(face, Add(origin, dir, dist)) then
					nearest, normal, part = dist, face.normal, face.part
				end
			end
		end
		return nearest, normal, part
	end
end
Kit.PlateCaster = PlateCaster

-- Fittings -------------------------------------------------------------------------------------------------------------

-- A test of one bearing and dip: whether the barrel clears the hull. Only plates the barrel can reach are kept: nothing
-- wholly under the muzzle's lowest point.
local function BarrelTest(s, plates)
	local pivot, turret = TW.Style.GunPivot(s), s.T
	local floorY = pivot.y - BARREL_CLEARANCE - (s.barrel + BARREL_ROOT) * sin(math.rad(DEPRESSION_MAX)) - 1
	local hull = {}
	for _, body in ipairs(plates) do
		if TW.Slabs.PartOf(body.name) == "hull" then -- the turret's plates turn with the gun
			local faces = {}
			for _, face in ipairs(body.faces) do
				for _, corner in ipairs(face.corners) do
					if corner.y >= floorY then faces[#faces + 1] = face break end
				end
			end
			if #faces > 0 then hull[#hull + 1] = { name = body.name, faces = faces } end
		end
	end
	local cast, back, gunX = PlateCaster(hull), pivot.z - turret.zc, s.gunX or 0
	return function(bearing, dip)
		local traverse, down = math.rad(bearing), math.rad(dip)
		local st, ct, sd, cd = sin(traverse), cos(traverse), sin(down), cos(down)
		local dir = V(st * cd, -sd, ct * cd)
		local from = V(gunX * ct + back * st, pivot.y - BARREL_CLEARANCE, -gunX * st + back * ct + turret.zc)
		local hit = cast(from, dir)
		return not hit or hit > s.barrel + BARREL_ROOT
	end
end

--- The gun's depression limit in degrees, negative: the deepest the barrel dips on every bearing within `arc` either side
--- (180: all round) without meeting the hull (a low turret over a long glacis or a high engine deck dips less, as on the
--- eastern tanks). ACF's drive has one limit for every bearing, so the worst sets it. Positive: it cannot even lie level.
function Kit.Depression(s, plates, arc)
	local clear = BarrelTest(s, plates)
	local worst = DEPRESSION_MAX
	arc = arc or 180
	for bearing = -arc, arc, DEPRESSION_STEP do
		if TW.Yield and bearing % 30 == 0 then TW.Yield() end -- inside a build job: slices stay short
		-- only a bearing that is worse than the worst so far needs its own limit
		if not clear(bearing, worst) then
			local low, high = RAISE_MOST, worst
			for _ = 1, 9 do
				local mid = (low + high) / 2
				if clear(bearing, mid) then low = mid else high = mid end
			end
			worst = low
		end
	end
	return -floor(worst * 2) / 2
end

--- The widest traverse either side of the front, in degrees, over which the gun still dips `dip` degrees clear of the
--- hull: what a ring is limited to when something tall stands behind the gun (a supply carrier's cargo box). 180: all round.
function Kit.Traverse(s, plates, dip)
	local clear = BarrelTest(s, plates)
	if not clear(0, dip) then return 0 end
	for bearing = DEPRESSION_STEP, 180, DEPRESSION_STEP do
		if not (clear(bearing, dip) and clear(-bearing, dip)) then return bearing - DEPRESSION_STEP end
	end
	return 180
end

