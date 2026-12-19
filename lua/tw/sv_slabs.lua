-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Slabs (VEHICLE_GEN.md G8, step 2): each plate (a sv_plates.lua face) thickened inward into one convex slab, then packed
-- into custom props of at most MAX_CONVEXES slabs (the duplicator path's limit for starfall_prop). ACF armours a custom
-- prop by the volume of its convexes, so a slab's real thickness and slope are its armour.
-- Corners are mitred: a body corner's inner point is where its faces' planes meet once each moves in by its own thickness.
-- Every slab at that corner uses the same inner point, so neighbouring slabs meet with no gap and no overlap.
TW = TW or {}
local Slabs = {}
TW.Slabs = Slabs

local max, min = math.max, math.min

local MAX_CONVEXES = 10
local MIN_SPACING = 0.2 -- starfall_prop refuses two points of a convex closer than this
local MM_PER_UNIT = 25.4
local MAX_THICKNESS_SHARE = 0.4 -- of a body's smallest extent, so a small box keeps a hollow inside
local PULL = 1e-3 -- a weak pull toward the outer corner keeps the corner solve stable where faces are nearly parallel
Slabs.MAX_CONVEXES = MAX_CONVEXES
Slabs.MIN_SPACING = MIN_SPACING
Slabs.ARMOUR_MM = { front = 100, side = 45, rear = 30, roof = 25, belly = 20, mantlet = 40, capsule = 140 }
-- mantlet: a thin gun mantlet; capsule: a gun-first tank's hull front, round its crew (Plates.Mesh)

-- The turret's parts turn with it, so they go in the turret's props.
local TURRET_BODIES = { turret = true, mantlet = true, gunPodsL = true, gunPodsR = true, cheeksL = true, cheeksR = true, bustle = true, radar = true, radarMast = true }
local function PropOf(bodyName)
	if TURRET_BODIES[bodyName] or bodyName:find("^wedge") then return "turret" end
	return "hull"
end
--- The moving part a body belongs to: "turret" or "hull" (the look groups its meshes the same way).
Slabs.PartOf = PropOf

local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Cross(a, b) return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x } end

local function PointKey(p)
	return math.floor(p.x * 1000 + 0.5) .. "," .. math.floor(p.y * 1000 + 0.5) .. "," .. math.floor(p.z * 1000 + 0.5)
end

local function SmallestExtent(body)
	local low, high = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			for axis in pairs(low) do low[axis], high[axis] = min(low[axis], p[axis]), max(high[axis], p[axis]) end
		end
	end
	return min(high.x - low.x, high.y - low.y, high.z - low.z)
end

--- A face's plate thickness in units: its role's armour, capped so the body stays hollow.
function Slabs.Thickness(role, smallestExtent)
	return min(Slabs.ARMOUR_MM[role] / MM_PER_UNIT, MAX_THICKNESS_SHARE * smallestExtent)
end

-- The point nearest to every face plane moved in by its thickness (least squares; exact where three faces meet).
-- Normal equations: sum(n n^T) p = sum(n (n.corner - thickness)), with the weak pull toward the corner added.
local function InnerPoint(corner, faces)
	local rows = { { x = PULL, y = 0, z = 0 }, { x = 0, y = PULL, z = 0 }, { x = 0, y = 0, z = PULL } }
	local rhs = { PULL * corner.x, PULL * corner.y, PULL * corner.z }
	for _, face in ipairs(faces) do
		local n = face.normal
		local target = Dot(n, corner) - face.thickness
		for i, axis in ipairs({ "x", "y", "z" }) do
			local row = rows[i]
			row.x, row.y, row.z = row.x + n[axis] * n.x, row.y + n[axis] * n.y, row.z + n[axis] * n.z
			rhs[i] = rhs[i] + n[axis] * target
		end
	end
	-- inverse of a matrix by its rows: columns are the cross products of row pairs, over the determinant
	local col1, col2, col3 = Cross(rows[2], rows[3]), Cross(rows[3], rows[1]), Cross(rows[1], rows[2])
	local det = Dot(rows[1], col1)
	return {
		x = (rhs[1] * col1.x + rhs[2] * col2.x + rhs[3] * col3.x) / det,
		y = (rhs[1] * col1.y + rhs[2] * col2.y + rhs[3] * col3.y) / det,
		z = (rhs[1] * col1.z + rhs[2] * col2.z + rhs[3] * col3.z) / det,
	}
end

local function DropClosePoints(points)
	local kept = {}
	for _, p in ipairs(points) do
		local close = false
		for _, q in ipairs(kept) do
			local dx, dy, dz = p.x - q.x, p.y - q.y, p.z - q.z
			if dx * dx + dy * dy + dz * dz < MIN_SPACING * MIN_SPACING then close = true break end
		end
		if not close then kept[#kept + 1] = p end
	end
	return kept
end

--- One body's slabs: { body, prop, role, thickness, outer = corners, inner = their inner points, points }.
--- A face that carries its own `need` (a thickness in units) keeps it, uncapped; the others take their role's armour.
function Slabs.ForBody(body)
	local smallest = SmallestExtent(body)
	local corners = {} -- key -> { point, faces }
	for _, face in ipairs(body.faces) do
		face.thickness = face.need or Slabs.Thickness(face.role, smallest)
		for _, p in ipairs(face.corners) do
			local key = PointKey(p)
			corners[key] = corners[key] or { point = p, faces = {} }
			table.insert(corners[key].faces, face)
		end
	end
	for _, entry in pairs(corners) do entry.inner = InnerPoint(entry.point, entry.faces) end

	local slabs = {}
	for _, face in ipairs(body.faces) do
		local inner, points = {}, {}
		for i, p in ipairs(face.corners) do
			inner[i] = corners[PointKey(p)].inner
			points[#points + 1] = p
		end
		for _, p in ipairs(inner) do points[#points + 1] = p end
		points = DropClosePoints(points)
		if #points >= 4 then
			slabs[#slabs + 1] = { body = body.name, prop = PropOf(body.name), role = face.role, thickness = face.thickness,
				normal = face.normal, outer = face.corners, inner = inner, points = points }
		end
	end
	return slabs
end

--- Every slab of a mesh (Plates.Mesh), in body order.
function Slabs.Build(bodies)
	local all = {}
	for _, body in ipairs(bodies) do
		for _, slab in ipairs(Slabs.ForBody(body)) do all[#all + 1] = slab end
	end
	return all
end

--- Slabs packed into props: { { part = "hull" or "turret", slabs = { up to MAX_CONVEXES } }, ... }.
function Slabs.Pack(slabs)
	local props, open = {}, {}
	for _, slab in ipairs(slabs) do
		local prop = open[slab.prop]
		if not prop or #prop.slabs == MAX_CONVEXES then
			prop = { part = slab.prop, slabs = {} }
			props[#props + 1], open[slab.prop] = prop, prop
		end
		prop.slabs[#prop.slabs + 1] = slab
	end
	return props
end

--- The generator's frame (x right, y up, z forward) in the dupe's: facing north as ACF's Baseplate/Orientation paste
--- test wants, so x right, y forward, z up. The generator's frame is left-handed, so this swap of handedness keeps the
--- vehicle as it is, not mirrored.
function Slabs.ToDupe(p) return { x = p.x, y = p.z, z = p.y } end
local ToDupe = Slabs.ToDupe

--- Packed props as plain data for a dupe, in the dupe's frame: { part, origin, convexes = { { {x, y, z}, ... } },
--- materials = { "RHA", ... } }. Each prop's points are relative to its origin (the centre of its points).
function Slabs.PropSpecs(props)
	local specs = {}
	for _, prop in ipairs(props) do
		local sum, count = { x = 0, y = 0, z = 0 }, 0
		for _, slab in ipairs(prop.slabs) do
			for _, point in ipairs(slab.points) do
				local placed = ToDupe(point)
				sum.x, sum.y, sum.z, count = sum.x + placed.x, sum.y + placed.y, sum.z + placed.z, count + 1
			end
		end
		local origin = { x = sum.x / count, y = sum.y / count, z = sum.z / count }
		local convexes, materials = {}, {}
		for i, slab in ipairs(prop.slabs) do
			local convex = {}
			for j, point in ipairs(slab.points) do
				local placed = ToDupe(point)
				convex[j] = { placed.x - origin.x, placed.y - origin.y, placed.z - origin.z }
			end
			convexes[i], materials[i] = convex, "RHA"
		end
		specs[#specs + 1] = { part = prop.part, origin = origin, convexes = convexes, materials = materials }
	end
	return specs
end

--- A spec as a dupe entity for the paster (game only: builds Vectors), parented to dupe entity parentId. Shown plain:
--- the armour is what is seen (tw_bare, sh_bare.lua); the armour materials ride on ACF's own ACF_ArmorMesh modifier,
--- applied per convex in mesh order.
function Slabs.DupeEntity(spec, parentId)
	local mesh = {}
	for i, convex in ipairs(spec.convexes) do
		local points = {}
		for j, p in ipairs(convex) do points[j] = Vector(p[1], p[2], p[3]) end
		mesh[i] = points
	end
	local pos = Vector(spec.origin.x, spec.origin.y, spec.origin.z)
	return {
		Class = "starfall_prop",
		PhysicsObjects = { [0] = { Pos = pos, Angle = Angle(0, 0, 0) } },
		sfmeshdata = mesh, -- starfall_prop's factory takes the convex table as well as its compressed string
		EntityMods = {
			ACF_ArmorMesh = { Materials = spec.materials },
			tw_bare = { true },
		},
		BuildDupeInfo = { DupeParentID = parentId },
		TW_Part = spec.part,
	}
end

--- How far a slab's inner corners sit behind its outer plane, worst against its intended thickness (1 = exact).
function Slabs.DepthRatio(slab)
	local origin, worst = slab.outer[1], 1
	for _, p in ipairs(slab.inner) do
		local depth = Dot(slab.normal, { x = origin.x - p.x, y = origin.y - p.y, z = origin.z - p.z })
		local ratio = depth / slab.thickness
		if math.abs(ratio - 1) > math.abs(worst - 1) then worst = ratio end
	end
	return worst
end
