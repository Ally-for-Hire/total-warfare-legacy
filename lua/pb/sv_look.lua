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
PB = PB or {}
local Look = {}
PB.Look = Look

Look.MATERIAL = "phoenix_storms/concrete0" -- as the public dupes' meshes
Look.COLOUR = { r = 96, g = 104, b = 78, a = 255 } -- until the faction livery (FACTIONS.md) chooses one
-- The look's paints (the prototype's materials): each is one prop2mesh controller. The plates are "paint"; the kit
-- (sv_kit.lua) names the rest.
local FLAT = "models/debug/debugwhite"
Look.PAINTS = {
	paint = { colour = Look.COLOUR, material = Look.MATERIAL },
	low = { colour = { r = 84, g = 92, b = 68, a = 255 }, material = Look.MATERIAL },
	era = { colour = { r = 74, g = 84, b = 52, a = 255 }, material = Look.MATERIAL },
	dark = { colour = { r = 35, g = 38, b = 31, a = 255 }, material = FLAT },
	steel = { colour = { r = 85, g = 88, b = 90, a = 255 }, material = FLAT },
	rubber = { colour = { r = 28, g = 28, b = 26, a = 255 }, material = FLAT },
	glass = { colour = { r = 24, g = 34, b = 42, a = 255 }, material = FLAT },
	wood = { colour = { r = 107, g = 74, b = 44, a = 255 }, material = FLAT },
	canvas = { colour = { r = 107, g = 106, b = 78, a = 255 }, material = FLAT },
	jerry = { colour = { r = 61, g = 74, b = 40, a = 255 }, material = FLAT },
	net = { colour = { r = 76, g = 79, b = 50, a = 255 }, material = FLAT },
	light = { colour = { r = 243, g = 236, b = 192, a = 255 }, material = FLAT },
	tail = { colour = { r = 160, g = 31, b = 24, a = 255 }, material = FLAT },
	panel = { colour = { r = 232, g = 116, b = 42, a = 255 }, material = FLAT },
	accent = { colour = { r = 201, g = 195, b = 160, a = 255 }, material = FLAT },
	mark = { colour = { r = 242, g = 240, b = 228, a = 255 }, material = FLAT },
}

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
	local toDupe = PB.Slabs.ToDupe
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
--- (Slabs.PartOf), its paint its own or "paint". Each part's origin is the centre of its corners' box; each mesh's normals
--- are its faces' outward normals in the dupe's frame, in OBJ order.
function Look.Parts(...)
	local byPart, order = {}, {}
	for _, bodies in ipairs({ ... }) do
		for _, body in ipairs(bodies) do
			local partName, paint = body.part or PB.Slabs.PartOf(body.name), body.paint or "paint"
			local part = byPart[partName]
			if not part then
				part = { part = partName, byPaint = {}, meshes = {} }
				byPart[partName] = part
				order[#order + 1] = part
			end
			local mesh = part.byPaint[paint]
			if not mesh then
				mesh = { paint = paint, faces = {}, normals = {} }
				part.byPaint[paint] = mesh
				part.meshes[#part.meshes + 1] = mesh
			end
			for _, face in ipairs(body.faces) do
				mesh.faces[#mesh.faces + 1] = DrawnCorners(face)
				mesh.normals[#mesh.normals + 1] = PB.Slabs.ToDupe(face.normal)
			end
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
local function Controller(mesh)
	local uid = util.CRC(mesh.obj) -- prop2mesh keys custom OBJ text by the CRC of the text
	local partlist = { { objd = tonumber(uid), pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), vsmooth = 0 }, custom = { [uid] = mesh.obj } }
	local data = util.Compress(util.TableToJSON(partlist))
	local crc = util.CRC(data)
	local paint = Look.PAINTS[mesh.paint] or Look.PAINTS.paint
	local c = paint.colour
	return { col = Color(c.r, c.g, c.b, c.a), mat = paint.material, uvs = 0, bump = false, scale = Vector(1, 1, 1), clips = {},
		crc = crc }, crc, data
end

--- One part as a sent_prop2mesh dupe entity parented to dupe entity parentId, one controller per paint (game only:
--- Vectors and util).
function Look.DupeEntity(part, parentId)
	local controllers, store = {}, {}
	for i, mesh in ipairs(part.meshes) do
		local controller, crc, data = Controller(mesh)
		controllers[i], store[crc] = controller, data
	end
	local pos = Vector(part.origin.x, part.origin.y, part.origin.z)
	return {
		Class = "sent_prop2mesh",
		Model = "models/p2m/cube.mdl",
		PhysicsObjects = { [0] = { Pos = pos, Angle = Angle(0, 0, 0) } },
		CollisionGroup = COLLISION_GROUP_WORLD,
		EntityMods = { prop2mesh = { controllers, store } },
		BuildDupeInfo = { DupeParentID = parentId },
		PB_Part = part.part,
	}
end
