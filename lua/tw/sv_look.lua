-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Look (VEHICLE_GEN.md G8, steps 4 and 5): what a generated vehicle shows. The plate bodies (sv_plates.lua) and the kit
-- (sv_kit.lua: gun, skirts, fittings) become one sent_prop2mesh per moving part (hull, turret) with one controller per
-- paint, each carrying its faces as OBJ text, so the vehicle
-- has no visible prop (ARSENAL.md: "everything seen: prop2mesh"). Look.Parts is pure (dev/tests/run_tests.lua covers
-- it); Look.DupeEntity (game only) packs one part into prop2mesh's dupe modifier.
-- prop2mesh's format, read in its source (workshop 2458909924): EntityMods.prop2mesh = { controllers, data }, a
-- controller { col, mat, uvs, bump, scale, clips, crc } names data[crc] = util.Compress(JSON of its part list), and a part
-- { objd = uid, pos, ang, vsmooth } draws partlist.custom[uid], OBJ text ("v x y z", "f a b c ..."). Its client cuts a
-- face into a fan from its first corner and takes each triangle's normal as cross(v3 - v1, v2 - v1), so faces are written
-- in the order that makes those point outward.
TW = TW or {}
local Look = {}
TW.Look = Look

Look.MATERIAL = "phoenix_storms/concrete0" -- as the public dupes' meshes
Look.COLOUR = { r = 96, g = 104, b = 78, a = 255 } -- the default paint; a vehicle's livery (Look.Paints) replaces it
-- The look's paints (the prototype's materials): each is one prop2mesh controller. The plates are "paint"; the kit
-- (sv_kit.lua) names the rest.
local FLAT = "models/debug/debugwhite"
-- prop2mesh tiles a texture once per this many units on meshes without their own uvs (0 would read one texel of it,
-- so the armour showed as flat colour); the cast, weathered surface of the armour material shows through the paint.
local TEXTURE_TILE = 64
Look.PAINTS = {
	paint = { colour = Look.COLOUR, material = Look.MATERIAL },
	low = { colour = { r = 84, g = 92, b = 68, a = 255 }, material = Look.MATERIAL },
	era = { colour = { r = 74, g = 84, b = 52, a = 255 }, material = Look.MATERIAL },
	-- the bare metal and rubber of the kit wear a worn surface too (flat, they read as black slabs on a dark map)
	dark = { colour = { r = 35, g = 38, b = 31, a = 255 }, material = "phoenix_storms/metal_plate" },
	steel = { colour = { r = 85, g = 88, b = 90, a = 255 }, material = "phoenix_storms/grey_steel" },
	rubber = { colour = { r = 28, g = 28, b = 26, a = 255 }, material = "phoenix_storms/car_tire" },
	glass = { colour = { r = 24, g = 34, b = 42, a = 255 }, material = FLAT },
	wood = { colour = { r = 107, g = 74, b = 44, a = 255 }, material = FLAT },
	canvas = { colour = { r = 107, g = 106, b = 78, a = 255 }, material = "models/props_c17/furniturefabric001a" }, -- woven, as a dust cover
	jerry = { colour = { r = 61, g = 74, b = 40, a = 255 }, material = FLAT },
	net = { colour = { r = 76, g = 79, b = 50, a = 255 }, material = FLAT },
	light = { colour = { r = 243, g = 236, b = 192, a = 255 }, material = FLAT },
	tail = { colour = { r = 160, g = 31, b = 24, a = 255 }, material = FLAT },
	panel = { colour = { r = 232, g = 116, b = 42, a = 255 }, material = FLAT },
	accent = { colour = { r = 201, g = 195, b = 160, a = 255 }, material = FLAT },
	mark = { colour = { r = 242, g = 240, b = 228, a = 255 }, material = FLAT },
	-- the livery's plate paints (Look.Paints sets them from a palette and tier; these are the defaults)
	roof = { colour = { r = 62, g = 74, b = 40, a = 255 }, material = Look.MATERIAL },
	camo2 = { colour = { r = 47, g = 53, b = 36, a = 255 }, material = Look.MATERIAL },
	camo3 = { colour = { r = 122, g = 106, b = 74, a = 255 }, material = Look.MATERIAL },
	gear = { colour = { r = 62, g = 74, b = 40, a = 255 }, material = Look.MATERIAL },
}

-- Liveries (FACTIONS.md F7; palettes from the style prototype): the base colour and a dark shade for the running
-- gear. A side's faction will name one (FACTIONS.md F1).
local function Rgb(hex) return { r = tonumber(hex:sub(1, 2), 16), g = tonumber(hex:sub(3, 4), 16), b = tonumber(hex:sub(5, 6), 16), a = 255 } end
Look.LIVERIES = {
	woodland = { base = Rgb("5b6b3a"), dark = Rgb("3e4a28") },
	steppe = { base = Rgb("8a7a52"), dark = Rgb("5e5238") },
	desert = { base = Rgb("c2a878"), dark = Rgb("8c7650") },
	winter = { base = Rgb("d9dcd6"), dark = Rgb("8d948c") },
	-- Faction liveries carry their own surface (material, a model texture tinted by the colours): what a side fields reads at
	-- a glance. Combine: worn grey steel (the Citadel's own
	-- ribbed metal is so dark the whole tank read as a black hole); Civil Protection: riveted city-issue plate; Resistance: rusted tram plate.
	overwatch = { base = Rgb("9fb4c8"), dark = Rgb("56636f"), material = "phoenix_storms/grey_steel" },
	metro = { base = Rgb("8a98a6"), dark = Rgb("4a545e"), material = "phoenix_storms/metal_plate" },
	scrap = { base = Rgb("e0cfb4"), dark = Rgb("7a6a58"), material = "models/props_wasteland/metal_tram001a" },
}
local PRIMER, BARE_STEEL = Rgb("7a3b2a"), Rgb("6b6f72") -- tier 0: red-oxide primer and bare plate
local floor = math.floor
local DIRT = 0.88 -- the lower hull's shade of the base colour

-- Plate groups Look.Paints gives the hull's own paint: drawn in its mesh, one controller instead of five.
local AS_HULL = { camo2 = "paint", camo3 = "paint", roof = "paint", era = "paint" }

--- The paints of one vehicle: Look.PAINTS with the livery's colours at a research tier. Flat paint, no camouflage:
--- every plate group is the one base colour (primer at tier 0), the lower hull only a shade darker
--- with road dirt, and the running gear dark.
function Look.Paints(liveryName, tier)
	local livery = Look.LIVERIES[liveryName] or Look.LIVERIES.woodland
	local paints = {}
	for name, paint in pairs(Look.PAINTS) do paints[name] = paint end
	local surface = livery.material or Look.MATERIAL -- a faction livery's own surface
	local function Set(name, colour) paints[name] = { colour = colour, material = surface } end
	local base = tier == 0 and PRIMER or livery.base
	for _, name in ipairs({ "paint", "camo2", "camo3", "roof", "era" }) do Set(name, base) end
	Set("low", tier == 0 and BARE_STEEL or { r = floor(base.r * DIRT), g = floor(base.g * DIRT), b = floor(base.b * DIRT), a = 255 })
	Set("gear", tier == 0 and BARE_STEEL or livery.dark)
	return paints
end

local CAMO_SHARE = { camo2 = 0.25, camo3 = 0.25 } -- of the camo plates; the rest stay base

-- A stable number in [0, 1) for a point and a seed, so a plate keeps its camo colour across tiers and pastes.
local function Hash(p, seed)
	local x = math.sin(p.x * 12.9898 + p.y * 78.233 + p.z * 37.719 + seed * 0.618) * 43758.5453
	return x - math.floor(x)
end

--- Name each plate face's paint (face.paint), in place: the hull's faces below the track guard "low", the turret's roof
--- "roof", the rest camo ("paint", "camo2" or "camo3", by a hash of the plate's centre and seed; all "paint" at tier 1,
--- which has one colour). Which colour a name is comes from Look.Paints for the tier.
function Look.PaintPlates(plates, shape, tier, seed)
	for _, body in ipairs(plates) do
		local part = TW.Slabs.PartOf(body.name)
		for _, face in ipairs(body.faces) do
			local centre = { x = 0, y = 0, z = 0 }
			for _, p in ipairs(face.corners) do
				centre.x, centre.y, centre.z = centre.x + p.x / #face.corners, centre.y + p.y / #face.corners, centre.z + p.z / #face.corners
			end
			local pick = tier == 1 and 1 or Hash(centre, seed)
			if body.name == "mantlet" then face.paint = "dark" -- the gun mantlet reads apart from the turret
			elseif part == "hull" and centre.y < shape.guard then face.paint = "low"
			elseif part == "turret" and face.role == "roof" then face.paint = "roof"
			elseif pick < CAMO_SHARE.camo2 then face.paint = "camo2"
			elseif pick < CAMO_SHARE.camo2 + CAMO_SHARE.camo3 then face.paint = "camo3"
			else face.paint = "paint" end
		end
	end
	return plates
end

local function Sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Cross(a, b) return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x } end

--- The normal prop2mesh draws for the triangle a, b, c of a face's fan.
function Look.DrawnNormal(a, b, c) return Cross(Sub(c, a), Sub(b, a)) end

-- A face's whole drawn normal: its fan triangles' normals summed (sound where some corners are in line).
local function FanNormal(corners)
	local sum = { x = 0, y = 0, z = 0 }
	for i = 2, #corners - 1 do
		local n = Look.DrawnNormal(corners[1], corners[i], corners[i + 1])
		sum.x, sum.y, sum.z = sum.x + n.x, sum.y + n.y, sum.z + n.z
	end
	return sum
end

local function PointKey(p) return string.format("%.3f %.3f %.3f", p.x, p.y, p.z) end

-- A face's corners in the dupe's frame, ordered so prop2mesh draws it facing outward.
local function DrawnCorners(face)
	local toDupe = TW.Slabs.ToDupe
	local corners = {}
	for i, p in ipairs(face.corners) do corners[i] = toDupe(p) end
	local outward = toDupe(face.normal)
	if Dot(FanNormal(corners), outward) >= 0 then return corners end
	local reversed = {}
	for i = #corners, 1, -1 do reversed[#reversed + 1] = corners[i] end
	return reversed
end

--- One mesh's faces as OBJ text, points relative to origin.
local function Obj(faces, origin)
	local lines, index, count = {}, {}, 0
	local faceLines = {}
	for _, corners in ipairs(faces) do
		local ids = {}
		for i, p in ipairs(corners) do
			local key = PointKey(Sub(p, origin))
			if not index[key] then
				count = count + 1
				index[key] = count
				lines[#lines + 1] = "v " .. key
			end
			ids[i] = index[key]
		end
		faceLines[#faceLines + 1] = "f " .. table.concat(ids, " ")
	end
	for _, line in ipairs(faceLines) do lines[#lines + 1] = line end
	return table.concat(lines, "\n") .. "\n"
end

local PART_ORDER = { hull = 1, turret = 2, gun = 3 } -- the moving parts, each carried by the one before

--- The visible parts of bodies (Plates.Mesh, Kit.Bodies; any number of lists), in the dupe's frame:
--- { { part, origin, meshes = { { paint, obj, normals } } } }, the hull first. A body's part is its own or the plates'
--- (Slabs.PartOf), a face's paint its own (Look.PaintPlates), its body's or "paint". Each part's origin is the centre of
--- its corners' box; each mesh's normals are its faces' outward normals in the dupe's frame, in OBJ order.
function Look.Parts(...)
	local byPart, order = {}, {}
	for _, bodies in ipairs({ ... }) do
		for _, body in ipairs(bodies) do
			local partName = body.part or TW.Slabs.PartOf(body.name)
			local part = byPart[partName]
			if not part then
				part = { part = partName, byPaint = {}, meshes = {} }
				byPart[partName] = part
				order[#order + 1] = part
			end
			for _, face in ipairs(body.faces) do
				local paint = face.paint or body.paint or "paint"
				paint = AS_HULL[paint] or paint
				local mesh = part.byPaint[paint]
				if not mesh then
					mesh = { paint = paint, faces = {}, normals = {} }
					part.byPaint[paint] = mesh
					part.meshes[#part.meshes + 1] = mesh
				end
				mesh.faces[#mesh.faces + 1] = DrawnCorners(face)
				mesh.normals[#mesh.normals + 1] = TW.Slabs.ToDupe(face.normal)
			end
			if TW.Yield then TW.Yield() end -- inside a build job: a body at a time
		end
	end
	table.sort(order, function(a, b) return (PART_ORDER[a.part] or 9) < (PART_ORDER[b.part] or 9) end)
	for _, part in ipairs(order) do
		local low, high = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
		for _, mesh in ipairs(part.meshes) do
			for _, corners in ipairs(mesh.faces) do
				for _, p in ipairs(corners) do
					for axis in pairs(low) do low[axis], high[axis] = math.min(low[axis], p[axis]), math.max(high[axis], p[axis]) end
				end
			end
		end
		part.origin = { x = (low.x + high.x) / 2, y = (low.y + high.y) / 2, z = (low.z + high.z) / 2 }
		for _, mesh in ipairs(part.meshes) do
			mesh.obj = Obj(mesh.faces, part.origin)
			mesh.faces = nil
		end
		part.byPaint = nil
	end
	return order
end

-- One mesh as a prop2mesh controller and its data: the OBJ text keyed by its CRC in a compressed part list.
local function Controller(mesh, paints)
	local uid = util.CRC(mesh.obj) -- prop2mesh keys custom OBJ text by the CRC of the text
	local partlist = { { objd = tonumber(uid), pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), vsmooth = 0 }, custom = { [uid] = mesh.obj } }
	local data = util.Compress(util.TableToJSON(partlist))
	local crc = util.CRC(data)
	local paint = paints[mesh.paint] or paints.paint
	local c = paint.colour
	return { col = Color(c.r, c.g, c.b, c.a), mat = paint.material, uvs = paint.material == FLAT and 0 or TEXTURE_TILE, bump = false, scale = Vector(1, 1, 1), clips = {},
		crc = crc }, crc, data
end

--- One part as a sent_prop2mesh dupe entity parented to dupe entity parentId, one controller per paint, coloured from
--- paints (Look.Paints; Look.PAINTS when nil). Game only: Vectors and util.
function Look.DupeEntity(part, parentId, paints, marks)
	local controllers, store = {}, {}
	for i, mesh in ipairs(part.meshes) do
		local controller, crc, data = Controller(mesh, paints or Look.PAINTS)
		controllers[i], store[crc] = controller, data
	end
	local pos = Vector(part.origin.x, part.origin.y, part.origin.z)
	local mods = { prop2mesh = { controllers, store } }
	local own = { livery = marks and marks.livery }
	for _, mark in ipairs(marks or {}) do if mark.part == part.part then own[#own + 1] = mark end end
	if #own > 0 then mods.tw_marks = { text = TW.Marks.Encode(own, part.origin) } end
	return {
		Class = "sent_prop2mesh",
		Model = "models/p2m/cube.mdl",
		PhysicsObjects = { [0] = { Pos = pos, Angle = Angle(0, 0, 0) } },
		CollisionGroup = COLLISION_GROUP_WORLD,
		EntityMods = mods,
		BuildDupeInfo = { DupeParentID = parentId },
		TW_Part = part.part,
	}
end
