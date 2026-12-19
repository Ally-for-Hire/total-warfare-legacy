-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Plates (VEHICLE_GEN.md G8, step 1): a design's shape (Style.Shape) as closed bodies of flat, outward-facing faces.
-- Each face is one future armour plate. Frame as sv_style.lua: x across, y up, z forward.
-- Bodies: hull, turret, each wedge, each separate volume. Each is closed on its own; bodies may overlap.
TW = TW or {}
local Plates = {}
TW.Plates = Plates

local abs, floor, max, min, sqrt = math.abs, math.floor, math.max, math.min, math.sqrt

local SAME_POINT = 1e-4 -- closer than this on every axis is the same point
local MAX_BEND = 0.25 -- a quad bent more than this out of flat becomes two triangles
local MIN_AREA = 1e-3
local FRONT_LEAN = 0.25 -- a face leaning this far forward counts as front armour (glacis, turret cheek)
Plates.MAX_BEND = MAX_BEND

local function Point(x, y, z) return { x = x, y = y, z = z } end

local function SamePoint(a, b)
	return abs(a.x - b.x) < SAME_POINT and abs(a.y - b.y) < SAME_POINT and abs(a.z - b.z) < SAME_POINT
end

-- The polygon's area vector (Newell's method): length is twice the area, direction is the facing.
local function AreaVector(corners)
	local nx, ny, nz = 0, 0, 0
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		nx = nx + (a.y - b.y) * (a.z + b.z)
		ny = ny + (a.z - b.z) * (a.x + b.x)
		nz = nz + (a.x - b.x) * (a.y + b.y)
	end
	return nx, ny, nz
end

local function Centre(corners)
	local c = Point(0, 0, 0)
	for _, p in ipairs(corners) do c.x, c.y, c.z = c.x + p.x, c.y + p.y, c.z + p.z end
	return Point(c.x / #corners, c.y / #corners, c.z / #corners)
end

--- How far a face's corners stray from its flat plane.
function Plates.Bend(corners, normal)
	local c, bend = Centre(corners), 0
	for _, p in ipairs(corners) do
		bend = max(bend, abs((p.x - c.x) * normal.x + (p.y - c.y) * normal.y + (p.z - c.z) * normal.z))
	end
	return bend
end

--- The armour a face takes from its outward normal: front, rear, roof, belly or side.
function Plates.Role(normal)
	if normal.z > FRONT_LEAN then return "front" end
	local ax, ay, az = abs(normal.x), abs(normal.y), abs(normal.z)
	if az >= ax and az >= ay then return "rear" end
	if ay >= ax then return normal.y > 0 and "roof" or "belly" end
	return "side"
end

local function DropRepeats(corners)
	local kept = {}
	for _, p in ipairs(corners) do
		if not (kept[#kept] and SamePoint(kept[#kept], p)) then kept[#kept + 1] = p end
	end
	while #kept > 1 and SamePoint(kept[1], kept[#kept]) do kept[#kept] = nil end
	return kept
end

local function AddFace(faces, corners)
	corners = DropRepeats(corners)
	if #corners < 3 then return end
	local nx, ny, nz = AreaVector(corners)
	local len = sqrt(nx * nx + ny * ny + nz * nz)
	if len / 2 < MIN_AREA then return end
	local normal = Point(nx / len, ny / len, nz / len)
	if #corners == 4 and Plates.Bend(corners, normal) > MAX_BEND then
		AddFace(faces, { corners[1], corners[2], corners[3] })
		AddFace(faces, { corners[1], corners[3], corners[4] })
		return
	end
	faces[#faces + 1] = { corners = corners, normal = normal, area = len / 2, role = Plates.Role(normal) }
end

-- A ring is one cross-section: { z, outline = { {x, y}, ... } }, anticlockwise seen from the front. All rings of a body
-- have the same number of outline points. Each cap is a convex piece of the end outline, as outline indices.
local function Corner(ring, i) return Point(ring.outline[i][1], ring.outline[i][2], ring.z) end

local function BuildBody(name, rings, caps)
	local faces = {}
	for r = 1, #rings - 1 do
		local back, front = rings[r], rings[r + 1]
		local count = #back.outline
		for i = 1, count do
			local j = i % count + 1
			AddFace(faces, { Corner(back, i), Corner(back, j), Corner(front, j), Corner(front, i) })
		end
	end
	local rearRing, frontRing = rings[1], rings[#rings]
	for _, cap in ipairs(caps) do
		local frontCap, rearCap = {}, {}
		for n, i in ipairs(cap) do
			frontCap[n] = Corner(frontRing, i)
			rearCap[#cap - n + 1] = Corner(rearRing, i) -- reversed so it faces backward
		end
		AddFace(faces, frontCap)
		AddFace(faces, rearCap)
	end
	return { name = name, faces = faces }
end

-- Hull cross-section: the lower hull up to the track guard, then guard to roof (as Style.HullHalf). Where a dropped nose
-- brings the roof below the guard, the upper hull narrows to the lower hull's width.
local FENDER_MIN = 4 -- the least height of hull above the track guard, thicker than the plates that line it
local HULL_CAPS = { { 1, 2, 3, 8 }, { 8, 3, 4, 5, 6, 7 } }
local function HullRing(section, lowWidth, guardY)
	local z, belly, roof, guardWidth, roofWidth = unpack(section)
	roof = max(roof, belly)
	if roof > guardY and roof < guardY + FENDER_MIN then roof = guardY + FENDER_MIN end -- no sliver of fender over the guard
	local guard = max(belly, min(guardY, roof))
	if roof <= guardY then guardWidth, roofWidth = lowWidth, lowWidth end
	guardWidth, roofWidth = max(guardWidth, lowWidth), max(roofWidth, lowWidth)
	return { z = z, outline = {
		{ -lowWidth, belly }, { lowWidth, belly }, { lowWidth, guard }, { guardWidth, guard },
		{ roofWidth, roof }, { -roofWidth, roof }, { -guardWidth, guard }, { -lowWidth, guard },
	} }
end

-- A turret section with a shoulder (fields 6 and 7: its half-width and height) is rounded: six corners, not four.
local function TurretRing(section)
	local z, lowWidth, highWidth, low, high, shoulderWidth, shoulderY = unpack(section)
	if shoulderWidth then
		return { z = z, outline = { { -lowWidth, low }, { lowWidth, low }, { shoulderWidth, shoulderY }, { highWidth, high },
			{ -highWidth, high }, { -shoulderWidth, shoulderY } } }
	end
	return { z = z, outline = { { -lowWidth, low }, { lowWidth, low }, { highWidth, high }, { -highWidth, high } } }
end
local ROUNDED_CAPS = { { 1, 2, 3, 4, 5, 6 } }

local BOX_CAPS = { { 1, 2, 3, 4 } }
local function BoxRings(left, right, bottom, top, back, front)
	local outline = { { left, bottom }, { right, bottom }, { right, top }, { left, top } }
	return { { z = back, outline = outline }, { z = front, outline = outline } }
end

--- Every body of a shape as cross-sections: a list of { name, rings, caps }.
function Plates.Rings(shape)
	local hull, turret = {}, {}
	for i, section in ipairs(shape.hull) do hull[i] = HullRing(section, shape.lowW, shape.guard) end
	for i, section in ipairs(shape.tur) do turret[i] = TurretRing(section) end
	local turretCaps = shape.tur[1][6] and ROUNDED_CAPS or BOX_CAPS
	local bodies = { { name = "hull", rings = hull, caps = HULL_CAPS }, { name = "turret", rings = turret, caps = turretCaps } }
	for n, wedge in ipairs(shape.wedges) do
		local rings = {}
		for i, section in ipairs(wedge) do rings[i] = { z = section.z, outline = section.pts } end
		bodies[#bodies + 1] = { name = "wedge" .. n, rings = rings, caps = BOX_CAPS }
	end
	for _, v in ipairs(shape.vols) do
		if v.xIn == 0 then
			bodies[#bodies + 1] = { name = v.name, rings = BoxRings(-v.xOut, v.xOut, v.y0, v.y1, v.z0, v.z1), caps = BOX_CAPS }
		else -- a mirrored pair
			bodies[#bodies + 1] = { name = v.name .. "R", rings = BoxRings(v.xIn, v.xOut, v.y0, v.y1, v.z0, v.z1), caps = BOX_CAPS }
			bodies[#bodies + 1] = { name = v.name .. "L", rings = BoxRings(-v.xOut, -v.xIn, v.y0, v.y1, v.z0, v.z1), caps = BOX_CAPS }
		end
	end
	return bodies
end

local function PointKey(p)
	return floor(p.x * 1000 + 0.5) .. "," .. floor(p.y * 1000 + 0.5) .. "," .. floor(p.z * 1000 + 0.5)
end

-- Bodies cut from planes. A plane { n, d } (n a unit outward normal) keeps the points p with n . p <= d; a convex body is
-- what a box keeps after every plane has cut it, and its faces are where the planes meet. The cut on a shared edge is
-- worked from the edge's ends in one fixed order, so both faces of the edge get the same corner and the body stays sealed.
local ON_PLANE = 1e-6

--- The plane through point with outward normal (any length).
function Plates.Plane(normal, point)
	local len = sqrt(normal.x * normal.x + normal.y * normal.y + normal.z * normal.z)
	local n = Point(normal.x / len, normal.y / len, normal.z / len)
	return { n = n, d = n.x * point.x + n.y * point.y + n.z * point.z }
end

local function Ahead(plane, p) return plane.n.x * p.x + plane.n.y * p.y + plane.n.z * p.z - plane.d end

local function Cut(plane, a, b)
	if PointKey(a) > PointKey(b) then a, b = b, a end
	local da, db = Ahead(plane, a), Ahead(plane, b)
	local t = da / (da - db)
	return Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
end

-- The part of a polygon the plane keeps, and the points where its outline crosses the plane.
local function ClipPolygon(corners, plane)
	local kept, crossings = {}, {}
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		local da, db = Ahead(plane, a), Ahead(plane, b)
		if da <= ON_PLANE then kept[#kept + 1] = a end
		if abs(da) <= ON_PLANE then crossings[#crossings + 1] = a end
		if (da < -ON_PLANE and db > ON_PLANE) or (da > ON_PLANE and db < -ON_PLANE) then
			local p = Cut(plane, a, b)
			kept[#kept + 1], crossings[#crossings + 1] = p, p
		end
	end
	return kept, crossings
end

-- The cut's own face: the crossing points in order round the plane's normal, anticlockwise seen from outside.
local function CapFace(points, n)
	local unique = {}
	for _, p in ipairs(points) do
		local seen = false
		for _, q in ipairs(unique) do if PointKey(p) == PointKey(q) then seen = true end end
		if not seen then unique[#unique + 1] = p end
	end
	if #unique < 3 then return nil end
	local c = Centre(unique)
	local helper = abs(n.x) < 0.9 and Point(1, 0, 0) or Point(0, 1, 0)
	local u = Point(n.y * helper.z - n.z * helper.y, n.z * helper.x - n.x * helper.z, n.x * helper.y - n.y * helper.x)
	local v = Point(n.y * u.z - n.z * u.y, n.z * u.x - n.x * u.z, n.x * u.y - n.y * u.x)
	local angle = {}
	for _, p in ipairs(unique) do
		local dx, dy, dz = p.x - c.x, p.y - c.y, p.z - c.z
		angle[p] = math.atan2(dx * v.x + dy * v.y + dz * v.z, dx * u.x + dy * u.y + dz * u.z)
	end
	table.sort(unique, function(a, b) return angle[a] < angle[b] end)
	return unique
end

-- The polygons a plane leaves of a body, its cut sealed by the cut's own face; the same polygons when nothing lies beyond
-- the plane.
local function ClipBy(polygons, plane)
	local cuts = false
	for _, polygon in ipairs(polygons) do
		for _, p in ipairs(polygon) do if Ahead(plane, p) > ON_PLANE then cuts = true end end
	end
	if not cuts then return polygons end
	local kept, crossings = {}, {}
	for _, polygon in ipairs(polygons) do
		local part, points = ClipPolygon(polygon, plane)
		if #part >= 3 then kept[#kept + 1] = part end
		for _, p in ipairs(points) do crossings[#crossings + 1] = p end
	end
	local cap = CapFace(crossings, plane.n)
	if cap then kept[#kept + 1] = cap end
	return kept
end

--- A closed body { name, faces } cut by planes from the box { x0, x1, y0, y1, z0, z1 }; nil when nothing is left.
function Plates.Convex(name, planes, box)
	local x0, x1, y0, y1, z0, z1 = box.x0, box.x1, box.y0, box.y1, box.z0, box.z1
	local polygons = {
		{ Point(x0, y0, z0), Point(x0, y0, z1), Point(x0, y1, z1), Point(x0, y1, z0) }, -- left
		{ Point(x1, y0, z0), Point(x1, y1, z0), Point(x1, y1, z1), Point(x1, y0, z1) }, -- right
		{ Point(x0, y0, z0), Point(x1, y0, z0), Point(x1, y0, z1), Point(x0, y0, z1) }, -- bottom
		{ Point(x0, y1, z0), Point(x0, y1, z1), Point(x1, y1, z1), Point(x1, y1, z0) }, -- top
		{ Point(x0, y0, z0), Point(x0, y1, z0), Point(x1, y1, z0), Point(x1, y0, z0) }, -- back
		{ Point(x0, y0, z1), Point(x1, y0, z1), Point(x1, y1, z1), Point(x0, y1, z1) }, -- front
	}
	for _, plane in ipairs(planes) do
		polygons = ClipBy(polygons, plane)
		if #polygons < 4 then return nil end
	end
	local faces = {}
	for _, polygon in ipairs(polygons) do AddFace(faces, polygon) end
	return #faces >= 4 and { name = name, faces = faces } or nil
end

-- The planes of a convex outline drawn in one view, each edge pushed straight through the third axis.
-- outline: { { a, b }, ... } on the axes named a and b, either winding.
local function OutlinePlanes(outline, a, b, planes)
	local area = 0
	for i, p in ipairs(outline) do
		local q = outline[i % #outline + 1]
		area = area + p[1] * q[2] - q[1] * p[2]
	end
	local outward = area > 0 and 1 or -1
	for i, p in ipairs(outline) do
		local q = outline[i % #outline + 1]
		local alongA, alongB = q[1] - p[1], q[2] - p[2]
		if alongA * alongA + alongB * alongB > ON_PLANE then
			local normal, point = Point(0, 0, 0), Point(0, 0, 0)
			normal[a], normal[b] = alongB * outward, -alongA * outward
			point[a], point[b] = p[1], p[2]
			planes[#planes + 1] = Plates.Plane(normal, point)
		end
	end
end

local function Span(outline, index)
	local low, high = math.huge, -math.huge
	for _, p in ipairs(outline) do low, high = min(low, p[index]), max(high, p[index]) end
	return low, high
end

--- A body drawn in views and cut, as a blueprint is: the side outline { { z, y }, ... } pushed across, the plan outline
--- { { x, z }, ... } pushed up and the optional front outline { { x, y }, ... } pushed along, then each extra plane in
--- cuts. Each outline must be convex. nil when nothing is left.
function Plates.Outlined(name, views, cuts)
	local planes = {}
	OutlinePlanes(views.side, "z", "y", planes)
	OutlinePlanes(views.plan, "x", "z", planes)
	if views.front then OutlinePlanes(views.front, "x", "y", planes) end
	for _, plane in ipairs(cuts or {}) do planes[#planes + 1] = plane end
	local x0, x1 = Span(views.plan, 1)
	local y0, y1 = Span(views.side, 2)
	local z0, z1 = Span(views.side, 1)
	return Plates.Convex(name, planes, { x0 = x0 - 1, x1 = x1 + 1, y0 = y0 - 1, y1 = y1 + 1, z0 = z0 - 1, z1 = z1 + 1 })
end

--- True when the outline turns the same way at every corner.
function Plates.IsConvex(outline)
	local turn = 0
	for i, p in ipairs(outline) do
		local q, r = outline[i % #outline + 1], outline[(i + 1) % #outline + 1]
		local cross = (q[1] - p[1]) * (r[2] - q[2]) - (q[2] - p[2]) * (r[1] - q[1])
		if cross * turn < -ON_PLANE then return false end
		if abs(cross) > ON_PLANE then turn = cross end
	end
	return true
end

--- The side outline { { z, y }, ... } of a block cut the tank way. The length z0..z1 splits into back, middle and front
--- by backShare and frontShare. The front section is its points { { along, down }, ... }: a chain from the roof at the
--- section's start, through each point in turn, to the floor at its start (along 1 is the nose, down 1 the floor).
--- The back section's points run the same way from its floor to its roof (along 1 is the tail). No points: square ends.
function Plates.Profile(block)
	local height = block.y1 - block.y0
	local frontLength = (block.z1 - block.z0) * block.frontShare
	local backLength = (block.z1 - block.z0) * block.backShare
	local frontStart, backEnd = block.z1 - frontLength, block.z0 + backLength
	local back = block.back and #block.back > 0 and block.back or { { 1, 1 }, { 1, 0 } }
	local front = block.front and #block.front > 0 and block.front or { { 1, 0 }, { 1, 1 } }
	local outline = { { backEnd, block.y0 } }
	for _, p in ipairs(back) do outline[#outline + 1] = { backEnd - p[1] * backLength, block.y1 - p[2] * height } end
	outline[#outline + 1] = { backEnd, block.y1 }
	outline[#outline + 1] = { frontStart, block.y1 }
	for _, p in ipairs(front) do outline[#outline + 1] = { frontStart + p[1] * frontLength, block.y1 - p[2] * height } end
	outline[#outline + 1] = { frontStart, block.y0 }
	return outline
end

--- The planes of a body's faces, coplanar faces as one: a convex body is the solid inside all of them.
function Plates.FacePlanes(body)
	local planes, seen = {}, {}
	for _, face in ipairs(body.faces) do
		local plane = Plates.Plane(face.normal, Centre(face.corners))
		local key = string.format("%.3f,%.3f,%.3f,%.2f", plane.n.x, plane.n.y, plane.n.z, plane.d)
		if not seen[key] then seen[key], planes[#planes + 1] = true, plane end
	end
	return planes
end

-- A box around a body, margin wider on every side.
local function Bounds(body, margin)
	local box = { x0 = math.huge, x1 = -math.huge, y0 = math.huge, y1 = -math.huge, z0 = math.huge, z1 = -math.huge }
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			box.x0, box.x1 = min(box.x0, p.x - margin), max(box.x1, p.x + margin)
			box.y0, box.y1 = min(box.y0, p.y - margin), max(box.y1, p.y + margin)
			box.z0, box.z1 = min(box.z0, p.z - margin), max(box.z1, p.z + margin)
		end
	end
	return box
end

local SAME_VOLUME = 0.005 -- a plane body within this share of the loft's volume is the loft

-- The turret as planes: the planes of its lofted faces, which give a convex loft back with each flat run as one plate.
-- A loft that is not convex keeps its own faces (the planes would fill its hollows).
local function TurretFromPlanes(loft)
	local body = Plates.Convex(loft.name, Plates.FacePlanes(loft), Bounds(loft, 1))
	local loftVolume = Plates.Volume(loft)
	if not body or abs(Plates.Volume(body) - loftVolume) > SAME_VOLUME * abs(loftVolume) then return loft end
	return body
end

--- A shape's plates: a list of bodies { name, faces = { { corners, normal, area, role }, ... } }.
function Plates.Mesh(shape)
	local bodies = {}
	for i, b in ipairs(Plates.Rings(shape)) do
		local body = BuildBody(b.name, b.rings, b.caps)
		bodies[i] = b.name == "turret" and TurretFromPlanes(body) or body
	end
	-- The gun's opening is a weak spot: a thin mantlet's front plates, and the turret face behind them (faces centred across
	-- the opening), take the mantlet's
	-- armour (Slabs.ARMOUR_MM.mantlet) and the cheek blocks either side carry the turret's. A cast dome keeps its front: it
	-- has no cheeks and its cast front is the armour round the gun. A heavy mantlet keeps the front armour everywhere.
	if shape.gunFirst then -- the crew capsule: the hull's front plates take its armour (Style.GunFirst)
		for _, body in ipairs(bodies) do
			if body.name == "hull" then
				for _, face in ipairs(body.faces) do if face.role == "front" then face.role = "capsule" end end
			end
		end
	end
	if shape.mantlet == "thin" then
		local opening = shape.mant / 2 + 2 -- the mantlet's half-width and its seam (Style.Shape)
		for _, body in ipairs(bodies) do
			local turret = body.name == "turret" and not shape.T.dome
			if body.name == "mantlet" or turret then
				for _, face in ipairs(body.faces) do
					local x = 0
					for _, p in ipairs(face.corners) do x = x + p.x / #face.corners end
					if face.role == "front" and (not turret or abs(x) <= opening) then face.role = "mantlet" end
				end
			end
		end
	end
	return bodies
end

--- The volume a body encloses; positive when its faces point outward.
function Plates.Volume(body)
	local volume = 0
	for _, face in ipairs(body.faces) do
		local a = face.corners[1]
		for i = 2, #face.corners - 1 do
			local b, c = face.corners[i], face.corners[i + 1]
			volume = volume + (a.x * (b.y * c.z - b.z * c.y) + a.y * (b.z * c.x - b.x * c.z) + a.z * (b.x * c.y - b.y * c.x)) / 6
		end
	end
	return volume
end

--- Edges with no matching reversed edge on a neighbouring face; 0 means the body is sealed.
function Plates.OpenEdges(body)
	local edges = {}
	for _, face in ipairs(body.faces) do
		local corners = face.corners
		for i, p in ipairs(corners) do
			local key = PointKey(p) .. ">" .. PointKey(corners[i % #corners + 1])
			edges[key] = (edges[key] or 0) + 1
		end
	end
	local open = 0
	for key, uses in pairs(edges) do
		local from, to = key:match("^(.-)>(.*)$")
		if uses ~= 1 or edges[to .. ">" .. from] ~= 1 then open = open + 1 end
	end
	return open
end
