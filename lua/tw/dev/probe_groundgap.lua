-- Dev probe (tw_live_report groundgap): how high each vehicle's parts ride over the ground. For every acf_baseplate: the
-- ground under it (a world-only trace down from above its centre), then the bottom of the plate, of each physical wheel
-- and of the lowest armour prop, each as inches over that ground, with the plate's up vector (a tipped plate skews them).
-- Writes data/tw_live/groundgap.json. A real tank's belly is 16-22 in (0.40-0.55 m) up and its wheels touch the ground.
local out = { Plates = {} }
local down = { mask = MASK_SOLID_BRUSHONLY, output = {} }
for _, plate in ipairs(ents.FindByClass("acf_baseplate")) do
	if IsValid(plate) and #out.Plates < 12 then
		local centre = plate:WorldSpaceCenter()
		down.start, down.endpos = centre + Vector(0, 0, 200), centre - Vector(0, 0, 600)
		util.TraceLine(down)
		local ground = down.output.Hit and down.output.HitPos.z or nil
		local entry = { Idx = plate:EntIndex(), Up = tostring(plate:GetUp()), Ground = ground, Wheels = {}, Lowest = {} }
		if ground then
			local lo = plate:WorldSpaceAABB()
			entry.PlateBottom = lo.z - ground
			local lowest = {}
			for _, ent in pairs(constraint.GetAllConstrainedEntities(plate) or {}) do
				if IsValid(ent) and ent ~= plate then
					local entLo = ent:WorldSpaceAABB()
					local phys = ent:GetPhysicsObject()
					if ent:GetParent() == NULL and IsValid(phys) then
						local at = ent:WorldSpaceCenter()
						local under = util.TraceLine({ start = at, endpos = at - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY })
						local physLo, physHi = phys:GetAABB()
						entry.Wheels[#entry.Wheels + 1] = { Class = ent:GetClass(), Model = ent:GetModel(), Mass = phys:GetMass(),
							CentreOverGround = under.Hit and at.z - under.HitPos.z or nil, PhysHalf = physHi and (physHi.z - physLo.z) / 2 or nil,
							Spherical = ent.EntityMods and ent.EntityMods.MakeSphericalCollisions and true or false, Contacts = phys:GetEnergy() and nil }
					end
				end
			end
			local classes = {}
			for _, ent in ipairs(ents.GetAll()) do
				local root = ent:GetParent()
				while IsValid(root) and IsValid(root:GetParent()) do root = root:GetParent() end
				if root == plate then
					local key = ent:GetClass() .. (ent:GetNoDraw() and " (nodraw)" or "") .. (ent:GetColor().a == 0 and " (alpha 0)" or "")
					classes[key] = (classes[key] or 0) + 1
					local entLo = ent:WorldSpaceAABB()
					lowest[#lowest + 1] = { Class = ent:GetClass(), Model = ent:GetModel(), Bottom = entLo.z - ground }
				end
			end
			table.sort(lowest, function(a, b) return a.Bottom < b.Bottom end)
			for i = 1, math.min(6, #lowest) do entry.Lowest[i] = lowest[i] end
			entry.Children, entry.Classes = #lowest, classes
		end
		out.Plates[#out.Plates + 1] = entry
	end
end
file.Write("tw_live/groundgap.json", util.TableToJSON(out, true))
print("[TW] groundgap: " .. #out.Plates .. " baseplates")
