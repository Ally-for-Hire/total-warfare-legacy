-- Look (VEHICLE_GEN.md G8, step 4): what a generated vehicle shows. The plate bodies (sv_plates.lua) become one
-- prop2mesh mesh per moving part (hull, turret), carried as OBJ text inside a sent_prop2mesh controller, so the vehicle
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

--- One part's faces as OBJ text, points relative to origin.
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
	return table.concat(lines, "\n") .. "\n", count
end

--- The visible parts of a plate mesh (Plates.Mesh), in the dupe's frame: { { part, origin, obj, vertices, faces } },
--- the hull first. Each part's origin is the centre of its corners' box.
function Look.Parts(bodies)
	local byPart, order = {}, {}
	for _, body in ipairs(bodies) do
		local partName = PB.Slabs.PartOf(body.name)
		local part = byPart[partName]
		if not part then
			part = { part = partName, faces = {} }
			byPart[partName] = part
			order[#order + 1] = part
		end
		for _, face in ipairs(body.faces) do part.faces[#part.faces + 1] = DrawnCorners(face) end
	end
	table.sort(order, function(a, b) return a.part == "hull" and b.part ~= "hull" end)
	for _, part in ipairs(order) do
		local low, high = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = -math.huge }
		for _, corners in ipairs(part.faces) do
			for _, p in ipairs(corners) do
				for axis in pairs(low) do low[axis], high[axis] = math.min(low[axis], p[axis]), math.max(high[axis], p[axis]) end
			end
		end
		part.origin = { x = (low.x + high.x) / 2, y = (low.y + high.y) / 2, z = (low.z + high.z) / 2 }
		part.obj, part.vertices = Obj(part.faces, part.origin)
	end
	return order
end

--- One part as a sent_prop2mesh dupe entity parented to dupe entity parentId (game only: Vectors and util).
function Look.DupeEntity(part, parentId)
	local uid = util.CRC(part.obj) -- prop2mesh keys custom OBJ text by the CRC of the text
	local partlist = { { objd = tonumber(uid), pos = Vector(0, 0, 0), ang = Angle(0, 0, 0), vsmooth = 0 }, custom = { [uid] = part.obj } }
	local data = util.Compress(util.TableToJSON(partlist))
	local crc = util.CRC(data)
	local colour = Look.COLOUR
	local pos = Vector(part.origin.x, part.origin.y, part.origin.z)
	return {
		Class = "sent_prop2mesh",
		Model = "models/p2m/cube.mdl",
		PhysicsObjects = { [0] = { Pos = pos, Angle = Angle(0, 0, 0) } },
		CollisionGroup = COLLISION_GROUP_WORLD,
		EntityMods = {
			prop2mesh = {
				{ { col = Color(colour.r, colour.g, colour.b, colour.a), mat = Look.MATERIAL, uvs = 0, bump = false,
					scale = Vector(1, 1, 1), clips = {}, crc = crc } },
				{ [crc] = data },
			},
		},
		BuildDupeInfo = { DupeParentID = parentId },
		PB_Part = part.part,
	}
end
