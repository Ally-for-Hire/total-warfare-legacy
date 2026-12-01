-- Plate debris: a generated vehicle's armour is custom props (starfall_prop, sv_slabs.lua) with no model of their own,
-- so when ACF killed one it threw the error model as debris. ACF already throws a primitive's real shape (its client
-- debris reads Ent.primitive.result.tris and Ent.primitive.renderMesh.Material when the entity is removed); each
-- starfall_prop gets the same table here, its triangles read from its own physics convexes only when ACF asks, so the
-- debris is the plate itself, in burnt metal. Nothing runs until a plate is removed.
TW = TW or {}
local PD = TW.PlateDebris or {}
TW.PlateDebris = PD
PD.UV_SCALE = 64 -- units per texture repeat
PD.MATERIAL = "phoenix_storms/metalset_1-2"

--- Triangles for Mesh:BuildFromTriangles from physics convexes (each a list of { pos } in threes): every corner with
--- its face normal and a planar uv on the face's main axis. Pure.
function PD.Tris(convexes, uvScale)
	local tris = {}
	for _, convex in ipairs(convexes) do
		for i = 1, #convex - 2, 3 do
			local a, b, c = convex[i].pos, convex[i + 1].pos, convex[i + 2].pos
			local normal = (b - a):Cross(c - a)
			local len = normal:Length()
			if len > 1e-6 then
				normal = normal / len
				local ax, ay, az = math.abs(normal.x), math.abs(normal.y), math.abs(normal.z)
				for _, p in ipairs({ a, b, c }) do
					local u, v
					if az >= ax and az >= ay then u, v = p.x, p.y elseif ax >= ay then u, v = p.y, p.z else u, v = p.x, p.z end
					tris[#tris + 1] = { pos = p, normal = normal, u = u / uvScale, v = v / uvScale }
				end
			end
		end
	end
	return tris
end

if not CLIENT then return end

local plateMaterial
local Lazy = { __index = function(primitive, key)
	local ent = rawget(primitive, "Ent")
	if key == "result" then
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		local convexes = IsValid(phys) and phys:GetMeshConvexes()
		local result = { tris = convexes and PD.Tris(convexes, PD.UV_SCALE) or {} }
		rawset(primitive, "result", result)
		return result
	end
	if key == "renderMesh" then
		plateMaterial = plateMaterial or Material(PD.MATERIAL)
		return { Material = plateMaterial }
	end
end }

hook.Add("NetworkEntityCreated", "TW_PlateDebris", function(ent)
	if ent:GetClass() == "starfall_prop" and ent.primitive == nil then ent.primitive = setmetatable({ Ent = ent }, Lazy) end
end)
