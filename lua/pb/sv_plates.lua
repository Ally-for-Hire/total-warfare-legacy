-- Plates (VEHICLE_GEN.md G8, step 1): a design's shape (Style.Shape) as closed bodies of flat, outward-facing faces.
-- Each face is one future armour plate. Frame as sv_style.lua: x across, y up, z forward.
-- Bodies: hull, turret, each wedge, each separate volume. Each is closed on its own; bodies may overlap.
PB = PB or {}
local Plates = {}
PB.Plates = Plates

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
local HULL_CAPS = { { 1, 2, 3, 8 }, { 8, 3, 4, 5, 6, 7 } }
local function HullRing(section, lowWidth, guardY)
	local z, belly, roof, guardWidth, roofWidth = unpack(section)
	roof = max(roof, belly)
	local guard = max(belly, min(guardY, roof))
	if roof <= guardY then guardWidth, roofWidth = lowWidth, lowWidth end
	guardWidth, roofWidth = max(guardWidth, lowWidth), max(roofWidth, lowWidth)
	return { z = z, outline = {
		{ -lowWidth, belly }, { lowWidth, belly }, { lowWidth, guard }, { guardWidth, guard },
		{ roofWidth, roof }, { -roofWidth, roof }, { -guardWidth, guard }, { -lowWidth, guard },
	} }
end

local function TurretRing(section)
	local z, lowWidth, highWidth, low, high = unpack(section)
	return { z = z, outline = { { -lowWidth, low }, { lowWidth, low }, { highWidth, high }, { -highWidth, high } } }
end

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
	local bodies = { { name = "hull", rings = hull, caps = HULL_CAPS }, { name = "turret", rings = turret, caps = BOX_CAPS } }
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

--- A shape's plates: a list of bodies { name, faces = { { corners, normal, area, role }, ... } }.
function Plates.Mesh(shape)
	local bodies = {}
	for i, b in ipairs(Plates.Rings(shape)) do bodies[i] = BuildBody(b.name, b.rings, b.caps) end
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

local function PointKey(p)
	return floor(p.x * 1000 + 0.5) .. "," .. floor(p.y * 1000 + 0.5) .. "," .. floor(p.z * 1000 + 0.5)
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
