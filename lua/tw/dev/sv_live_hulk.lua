-- Live probe "hulkparts" (a wreck must look like the vehicle it was, never a hidden cube or a tiny part): lists what each live TW vehicle is drawn from, so the hulk can copy what is really there. Per unit: its
-- part count by class, and its 12 largest drawn parts with model, material, submaterials, model scale, size and which
-- its wreck would keep or copy (TW.Wreck.Split). Written to data/tw_live/hulkparts.json.
local Live = TW.Live
if not (Live and Live.Probes) then return end

Live.Probes.hulkparts = function()
	local out = {}
	for _, unit in ipairs(TW.Units and TW.Units.All and TW.Units.All() or {}) do
		if unit.Alive and unit.Ents then
			local classes, parts = {}, {}
			local wreck = {}
			if TW.Wreck then
				for _, list in ipairs({ TW.Wreck.Split(unit.Ents) }) do for _, ent in ipairs(list) do wreck[ent] = true end end
			end
			for _, ent in ipairs(unit.Ents) do
				if IsValid(ent) then
					local class = ent:GetClass()
					classes[class] = (classes[class] or 0) + 1
					local size = ent:OBBMaxs() - ent:OBBMins()
					local subs = {}
					for i, _ in ipairs(ent:GetMaterials() or {}) do
						local sub = ent:GetSubMaterial(i - 1)
						if sub and sub ~= "" then subs[#subs + 1] = (i - 1) .. "=" .. sub end
					end
					parts[#parts + 1] = { Class = class, Model = ent:GetModel(), Mat = ent:GetMaterial(), Subs = subs,
						Scale = ent:GetModelScale(), Size = math.floor(size.x) .. "x" .. math.floor(size.y) .. "x" .. math.floor(size.z),
						Vol = size.x * size.y * size.z, NoDraw = ent:GetNoDraw(), Alpha = ent:GetColor().a, InWreck = wreck[ent],
						Parent = IsValid(ent:GetParent()) or nil, Matrix = ent.TW_DressScale or ent.ScaleMatrix and true or nil }
				end
			end
			table.sort(parts, function(a, b) return a.Vol > b.Vol end)
			for i = #parts, 13, -1 do parts[i] = nil end
			local plate = IsValid(unit.Baseplate) and unit.Baseplate
			out[#out + 1] = { Name = unit.Entry and unit.Entry.Name, Id = unit.Entry and unit.Entry.Id, N = #unit.Ents, Classes = classes, Parts = parts,
				Pos = plate and { math.floor(plate:GetPos().x), math.floor(plate:GetPos().y), math.floor(plate:GetPos().z) } or nil,
				Yaw = plate and math.floor(plate:GetAngles().y) or nil, Bundled = unit.Entry and unit.Entry.Bundled or nil,
				}
		end
	end
	file.Write("tw_live/hulkparts.json", util.TableToJSON(out, true))
	MsgN("[TW-live] hulkparts: " .. #out .. " units written to data/tw_live/hulkparts.json")
end
