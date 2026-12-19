-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Dress (VEHICLE_GEN_2.md 5.6): the drawn shell a version 2 vehicle shows, built around its armour. Each armour shell
-- (Form.Shell's outer body) is drawn STANDOFF further out, every hard edge carries one chamfer plane whose normal lies
-- halfway between its two faces, and no chamfer reaches the armour: its plane passes CLEAR outside the armour's own
-- edge. Faces are named by paint group (low hull, roof, edge, camouflage) for Look.Parts; the barrel is an octagonal
-- tube with a muzzle block. Pure Lua: bodies are { name, faces = { { corners, normal, area, role } } } in the
-- generator's frame (x across, y up, z forward, inches), as sv_plates.lua builds them.
TW = TW or {}
local Dress = {}
TW.Dress = Dress

local abs, cos, floor, max, min, rad, sin, sqrt = math.abs, math.cos, math.floor, math.max, math.min, math.rad, math.sin, math.sqrt

Dress.STANDOFF = 1.5 -- how far the drawn shell stands outside the armour shell
Dress.CLEAR = 0.1 -- how far a chamfer plane passes outside the armour's edge
Dress.MIN_ANGLE = 15 -- degrees between two faces' normals below which their edge is left sharp
Dress.LOW_SHARE = 0.35 -- the hull's lower share of its height, painted as the lower hull
Dress.ROOF_LEAN = 0.7 -- a turret face whose normal's up component is at least this is roof
Dress.EDGE_LIGHTEN = 0.18 -- the edge paint: the base colour this share of the way to white
local CAMO_SHARE = { camo2 = 0.25, camo3 = 0.25 } -- of the camouflaged faces, as Look.PaintPlates
local SAME_NORMAL = 0.9999 -- a face whose normal is this close to a chamfer plane's is that chamfer's face

local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Key(p) return string.format("%.3f %.3f %.3f", p.x, p.y, p.z) end

local function Centre(corners)
	local c = { x = 0, y = 0, z = 0 }
	for _, p in ipairs(corners) do c.x, c.y, c.z = c.x + p.x / #corners, c.y + p.y / #corners, c.z + p.z / #corners end
	return c
end

-- A box around a body, margin wider on every side, in Plates.Convex's form.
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

--- The chamfer planes of a convex body's hard edges: for each edge two faces share whose normals differ by more than
--- MIN_ANGLE, the plane with the normalised sum of their normals through the edge, pushed out by clear. Returns the
--- planes ({ n, d } as Plates.Plane) and how many edges were hard.
function Dress.ChamferPlanes(body, clear)
	local byEdge, edges = {}, {} -- edges in the order first met: the planes' order shapes the mesh, so it must not vary
	for _, face in ipairs(body.faces) do
		local corners = face.corners
		for i, a in ipairs(corners) do
			local b = corners[i % #corners + 1]
			local ka, kb = Key(a), Key(b)
			local key = ka < kb and ka .. "|" .. kb or kb .. "|" .. ka
			local entry = byEdge[key]
			if not entry then
				entry = { a = a, b = b, faces = {} }
				byEdge[key] = entry
				edges[#edges + 1] = entry
			end
			entry.faces[#entry.faces + 1] = face
		end
	end
	local planes, seen, limit = {}, {}, cos(rad(Dress.MIN_ANGLE))
	for _, entry in ipairs(edges) do
		local f1, f2 = entry.faces[1], entry.faces[2]
		if f1 and f2 and Dot(f1.normal, f2.normal) < limit then
			local mid = { x = (entry.a.x + entry.b.x) / 2, y = (entry.a.y + entry.b.y) / 2, z = (entry.a.z + entry.b.z) / 2 }
			local plane = TW.Plates.Plane({ x = f1.normal.x + f2.normal.x, y = f1.normal.y + f2.normal.y, z = f1.normal.z + f2.normal.z }, mid)
			plane.d = plane.d + clear
			local key = string.format("%.4f,%.4f,%.4f,%.3f", plane.n.x, plane.n.y, plane.n.z, plane.d)
			if not seen[key] then seen[key], planes[#planes + 1] = true, plane end
		end
	end
	return planes, #planes
end

--- The drawn shell of an armour shell: its face planes moved out by STANDOFF and cut by its chamfer planes. Faces on a
--- chamfer carry chamfer = true. Returns the body, or nil when nothing is left.
function Dress.Shell(shell, name)
	local planes = TW.Plates.FacePlanes(shell)
	for _, plane in ipairs(planes) do plane.d = plane.d + Dress.STANDOFF end
	local chamfers = Dress.ChamferPlanes(shell, Dress.CLEAR)
	for _, plane in ipairs(chamfers) do planes[#planes + 1] = plane end
	local body = TW.Plates.Convex(name or shell.name, planes, Bounds(shell, Dress.STANDOFF + 1))
	if not body then return nil end
	for _, face in ipairs(body.faces) do
		for _, plane in ipairs(chamfers) do
			if Dot(face.normal, plane.n) > SAME_NORMAL then face.chamfer = true break end
		end
	end
	return body
end

-- A stable number in [0, 1) for a point and a seed (as Look's), so a face keeps its camouflage colour across pastes.
local function Hash(p, seed)
	local x = sin(p.x * 12.9898 + p.y * 78.233 + p.z * 37.719 + seed * 0.618) * 43758.5453
	return x - floor(x)
end

--- Names each face's paint group (face.paint), in place: chamfers "edge"; the hull's faces in its lower LOW_SHARE of
--- height "low"; a turret's faces leaning up past ROOF_LEAN "roof"; the rest camouflage ("paint", "camo2" or "camo3" by a
--- hash of the face's centre and seed; all "paint" at tier 1 and below).
function Dress.Paint(bodies, tier, seed)
	for _, body in ipairs(bodies) do
		local part = body.part or TW.Slabs.PartOf(body.name)
		local low, high = math.huge, -math.huge
		for _, face in ipairs(body.faces) do
			for _, p in ipairs(face.corners) do low, high = min(low, p.y), max(high, p.y) end
		end
		local lowLine = low + Dress.LOW_SHARE * (high - low)
		for _, face in ipairs(body.faces) do
			local centre = Centre(face.corners)
			local pick = tier <= 1 and 1 or Hash(centre, seed)
			if face.chamfer then face.paint = "edge"
			elseif part == "hull" and centre.y < lowLine then face.paint = "low"
			elseif part == "turret" and face.normal.y >= Dress.ROOF_LEAN then face.paint = "roof"
			elseif pick < CAMO_SHARE.camo2 then face.paint = "camo2"
			elseif pick < CAMO_SHARE.camo2 + CAMO_SHARE.camo3 then face.paint = "camo3"
			else face.paint = "paint" end
		end
	end
	return bodies
end

--- A vehicle's paints (Look.Paints) with the edge group added: the base colour lightened by EDGE_LIGHTEN, on the
--- base's surface.
function Dress.Paints(paints)
	local base = paints.paint
	local c = base.colour
	local function Up(v) return floor(v + (255 - v) * Dress.EDGE_LIGHTEN + 0.5) end
	paints.edge = { colour = { r = Up(c.r), g = Up(c.g), b = Up(c.b), a = c.a or 255 }, material = base.material }
	return paints
end

--- The barrel's bodies (part "gun"): an octagonal tube of apothem `half` from `at` out `reach` along z (sign 1 forward,
--- -1 back), and a muzzle block MUZZLE times as wide over its last MUZZLE_LENGTH calibres, painted "dark".
local MUZZLE, MUZZLE_LENGTH = 1.5, 3
function Dress.Barrel(at, sign, reach, half)
	local function Octagon(name, r, z0, z1)
		local planes = {}
		for i = 0, 3 do
			local a = rad(45 + 90 * i)
			planes[#planes + 1] = TW.Plates.Plane({ x = cos(a), y = sin(a), z = 0 }, { x = at.x + cos(a) * r, y = at.y + sin(a) * r, z = at.z })
		end
		return TW.Plates.Convex(name, planes, { x0 = at.x - r, x1 = at.x + r, y0 = at.y - r, y1 = at.y + r, z0 = min(z0, z1), z1 = max(z0, z1) })
	end
	local tip = at.z + sign * reach
	local muzzleLength = MUZZLE_LENGTH * 2 * half
	local tube = Octagon("barrel", half, at.z, tip - sign * muzzleLength)
	local muzzle = Octagon("muzzle", half * MUZZLE, tip - sign * muzzleLength, tip)
	local bodies = {}
	if tube then tube.part, bodies[#bodies + 1] = "gun", tube end
	if muzzle then muzzle.part, muzzle.paint, bodies[#bodies + 1] = "gun", "dark", muzzle end
	return bodies
end

-- The lowest and highest corner of bodies' faces: { x, y, z } each.
local function CornerBounds(bodies)
	local lo, hi = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
	for _, body in ipairs(bodies) do
		for _, face in ipairs(body.faces) do
			for _, p in ipairs(face.corners) do
				lo.x, lo.y, lo.z = min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)
				hi.x, hi.y, hi.z = max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)
			end
		end
	end
	return lo, hi
end

-- The widest half-width of a body's corners within `band` of a z plane, or nil when none is there.
local function HalfWidthNear(body, z, band)
	local w
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			if abs(p.z - z) <= band then w = max(w or 0, abs(p.x)) end
		end
	end
	return w
end

local GUN_PER_TURRET = 0.8
local KIT_GUN_MIN = 20 -- the least barrel length the kit's gun is drawn for, past the mantlet
-- the fender line (the skirts' top edge) above the physics wheels' tops: the track's upper run over its return rollers
-- reaches 2.5 above them, so the fender plate and everything over the track clears it by half an inch
local GUARD_ABOVE_WHEEL = 4
local SIDE_GAP = 0.75 -- the drawn lower hull's side inside the track belt's inner edge: clear of it with a raised panel on
local ROOF_BAND = 0.5 -- a hull corner this close under the roof is on the roof

local FENDER_THICK = 1 -- a track fender's plate

--- The fender line's height and the lower hull's greatest half-width between the tracks, from the road wheels' top y and
--- the track's outer half-width.
function Dress.TrackClearance(wheelTop, trackOut)
	local width = TW.Chassis and TW.Chassis.TRACK_WIDTH or 18 -- the chassis's, or its value when the dress is read alone
	return wheelTop + GUARD_ABOVE_WHEEL, trackOut - width - SIDE_GAP
end

--- The track fenders a hull between its tracks carries: one flat plate a side from the drawn hull's side out to the
--- track's outer edge, its top at the skirts' top edge (Dress.KitShape's guard), as long as the hull. Part "hull".
function Dress.Fenders(shape)
	local bodies = {}
	for _, side in ipairs({ -1, 1 }) do
		local inner, outer = side * (shape.W - 1), side * (shape.skirtW + 0.7)
		local body = TW.Plates.Convex(side > 0 and "right fender" or "left fender", {}, { x0 = min(inner, outer), x1 = max(inner, outer),
			y0 = shape.guard - FENDER_THICK, y1 = shape.guard, z0 = shape.z0, z1 = shape.z1 })
		if body then body.part, bodies[#bodies + 1] = "hull", body end
	end
	return bodies
end

--- What the kit mounts fittings on: the drawn hull and turret and the fenders (Dress.Fenders), so the fender kit
--- (headlights, pioneer tools, rear bins; shape.fenderX) has a deck outside a hull that sits between its tracks.
function Dress.KitSurfaces(shape, drawnHull, drawnTurret)
	local surfaces = { drawnHull, drawnTurret }
	for _, fender in ipairs(Dress.Fenders(shape)) do surfaces[#surfaces + 1] = fender end
	return surfaces
end

-- The z of a convex face where the line along z through (x, y) meets it, or nil when the line passes it by.
local function FaceZ(corners, x, y)
	local nx, ny, nz = 0, 0, 0
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		nx, ny, nz = nx + (a.y - b.y) * (a.z + b.z), ny + (a.z - b.z) * (a.x + b.x), nz + (a.x - b.x) * (a.y + b.y)
	end
	if math.abs(nz) <= 0.1 * math.sqrt(nx * nx + ny * ny + nz * nz) then return nil end -- near edge on to the line: not the front face
	local side
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		local cross = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
		if math.abs(cross) > 1e-6 then
			if side and (cross > 0) ~= side then return nil end
			side = cross > 0
		end
	end
	local o = corners[1]
	local z, lo, hi = o.z - (nx * (x - o.x) + ny * (y - o.y)) / nz, o.z, o.z
	for _, p in ipairs(corners) do lo, hi = math.min(lo, p.z), math.max(hi, p.z) end
	if z < lo - 0.5 or z > hi + 0.5 then return nil end -- a twisted or unordered face: its plane leaves its own corners
	return z
end

-- The turret's front face over the gun's block (halfW, halfH about height y): { near, deep } are the foremost and hindmost
-- front surface z over it, so a block from deep to past near touches the face everywhere. nil when nothing is there.
local function GunFace(body, y, halfW, halfH)
	local near, deep, mid
	for _, x in ipairs({ -halfW, 0, halfW }) do
		for _, up in ipairs({ -halfH, 0, halfH }) do
			local front
			for _, face in ipairs(body.faces) do
				local z = FaceZ(face.corners, x, y + up)
				if z and (not front or z > front) then front = z end
			end
			if front then near, deep = math.max(near or front, front), math.min(deep or front, front) end
			if front and x == 0 and up == 0 then mid = front end
		end
	end
	return near and { near = near, deep = deep, mid = mid or deep } or nil
end

--- The kit's view of a version 2 vehicle: a shape and a design table in the form Kit.Bodies reads (Style.Shape's and
--- Foundry.Design's fields), derived from the drawn shells, so the fittings are placed on and checked against what is
--- drawn. v: { hull = armour hull, drawnHull, drawnTurret (moved frame), at = gun origin, sign, reach, ringZ, ringSize,
--- class, trackOut = the track's outer half-width (the skirts hang outside it), wheelTop = the road wheels' top y,
--- driver = the driver's seat (optional; the periscopes stand ahead of it), ammoPlan = the choice's ammunition plan (a
--- "bustle" magazine gets blow-off panels), skirtPlates = the armour has lower-side plates over the track (heavy front
--- skirt plates are drawn on them from tier 2), era = the armour carries ERA (the bricks show it at any tier), remote = the gun
--- is a weapon station's (any length) }. Returns shape, design, or nil and
--- why when the gun points back or is too short to draw past the mantlet.
function Dress.KitShape(v)
	if v.sign < 0 then return nil, "the gun faces the rear" end
	local hullLo, hullHi = CornerBounds({ v.drawnHull })
	local turLo, turHi = CornerBounds({ v.drawnTurret })
	local zf, zr, h = turHi.z, turLo.z, turHi.y - turLo.y
	local frontW = HalfWidthNear(v.drawnTurret, zf, 2) or turHi.x
	local rearW = HalfWidthNear(v.drawnTurret, zr, 2) or turHi.x
	local barrel = v.at.z + v.reach - (zf + 7)
	-- the drawn face stands forward of the armour's, which must not leave a stub: a given design length holds, and past a
	-- turret the gun reaches GUN_PER_TURRET of the turret's length
	if v.barrel then barrel = max(barrel, v.barrel, v.remote and 0 or GUN_PER_TURRET * (zf - zr)) end
	if barrel < KIT_GUN_MIN and not v.remote then return nil, "the gun is too short to draw past the mantlet" end -- a weapon station's is short
	local roofZ = hullLo.z
	for _, face in ipairs(v.drawnHull.faces) do
		for _, p in ipairs(face.corners) do
			if p.y >= hullHi.y - ROOF_BAND then roofZ = max(roofZ, p.z) end
		end
	end
	local guard, trackIn = Dress.TrackClearance(v.wheelTop, v.trackOut)
	local wValue = max(-hullLo.x, hullHi.x)
	local halfTurret = max(-turLo.x, turHi.x)
	local shape = {
		hull = { { hullLo.z, hullLo.y, hullHi.y, wValue, wValue }, { hullHi.z, hullLo.y, hullHi.y, wValue, wValue } }, skirtW = v.trackOut,
		tur = { { zr, rearW, rearW, turLo.y, turHi.y }, { zf, frontW, frontW, turLo.y, turHi.y } },
		T = { h = h, zf = zf, zr = zr, zc = v.ringZ, rw = min(halfTurret, v.ringSize / 2), rearW = rearW, dome = false, smk = 0 },
		Hy = hullHi.y, W = wValue, z0 = hullLo.z, z1 = hullHi.z, lowW = wValue, guard = guard, TurY = turLo.y,
		vols = {}, wedges = {}, barrel = barrel, gunX = 0, noseY = (hullLo.y + min(hullHi.y, guard)) / 2,
		mant = max(12, min(22, frontW * 2 - 5)), mantlet = nil, roofZ = roofZ, bigWheels = false,
		pivot = { x = 0, y = v.at.y, z = zf + 3 },
		face = GunFace(v.drawnTurret, v.at.y, max(12, min(22, frontW * 2 - 5)) / 2, h * 0.31),
		fenderX = (wValue - 1 + v.trackOut + 0.7) / 2, -- the fenders' centre line (Dress.Fenders' inner and outer edges)
		trackIn = trackIn,
		driverAt = v.driver and { x = v.driver.x, z = v.driver.z },
	}
	local design = { class = v.class or "tank", kit = "west", deckFront = false, unmanned = false, tF = zf - v.ringZ,
		addon = v.era and "era" or "none", eraTier = 0, skirt = v.skirtPlates and "heavyfront" or "panels", skirtUp = "heavyfront", slat = false,
		bustle = v.ammoPlan == "bustle" }
	return shape, design
end

Dress.Hash, Dress.CornerBounds = Hash, CornerBounds
if include then
	include("tw/sv_dress_skin.lua") -- panels and camouflage (in game; headless callers load these themselves)
	include("tw/sv_dress_form.lua") -- the outer form drawn round the armour
	include("tw/sv_dress_wear.lua") -- the form, kit, panels and camouflage worn by every class
end

return Dress
