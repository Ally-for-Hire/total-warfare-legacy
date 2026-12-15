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
				Designed = unit.Entry and unit.Entry.Designed or nil, Livery = unit.Livery }
		end
	end
	file.Write("tw_live/hulkparts.json", util.TableToJSON(out, true))
	MsgN("[TW-live] hulkparts: " .. #out .. " units written to data/tw_live/hulkparts.json")
end

-- Live probe "vehlook" (dev only): tries a surface on every live generated vehicle's visual mesh, so looks can be judged
-- in the map's own light. `tw_live_report vehlook <material> [r g b]` sets each controller's material (and, given a
-- colour, the paint controllers' colour); `tw_live_report vehlook kit <material>` sets the flat kit controllers' instead
-- (tiled like the paint); `tw_live_report vehlook reset` puts back what each controller had.
-- Writes data/tw_live/vehlook.json: per unit, each controller's material and colour before and after.
Live.Probes.vehlook = function(_, args)
	local kit = args[2] == "kit"
	local mat, r, g, b = kit and args[3] or args[2], tonumber(args[3]), tonumber(args[4]), tonumber(args[5])
	local out = {}
	for _, unit in ipairs(TW.Units and TW.Units.All and TW.Units.All() or {}) do
		if unit.Alive and unit.Entry and unit.Entry.Generated then
			local row = { Name = unit.Entry.Name, Controllers = {} }
			for _, ent in ipairs(unit.Ents or {}) do
				if IsValid(ent) and ent:GetClass() == "sent_prop2mesh" and ent.SetControllerMat then
					ent.TW_LookFrom = ent.TW_LookFrom or {}
					for index, info in ipairs(ent.prop2mesh_controllers or {}) do
						local c = info.col
						ent.TW_LookFrom[index] = ent.TW_LookFrom[index] or { mat = info.mat, uvs = info.uvs, col = { r = c.r, g = c.g, b = c.b, a = c.a } }
						local from = ent.TW_LookFrom[index]
						if mat == "reset" then
							ent:SetControllerMat(index, from.mat)
							ent:SetControllerCol(index, from.col)
							ent:SetControllerUVS(index, from.uvs or 0)
						elseif kit and isstring(mat) and from.mat == "models/debug/debugwhite" then
							ent:SetControllerMat(index, mat)
							ent:SetControllerUVS(index, 64)
						elseif not kit and isstring(mat) and mat ~= "" and from.mat ~= "models/debug/debugwhite" then
							ent:SetControllerMat(index, mat)
							if r and g and b then ent:SetControllerCol(index, { r = r, g = g, b = b, a = from.col.a }) end
						end
						row.Controllers[#row.Controllers + 1] = { From = from.mat, Mat = info.mat, Col = { c.r, c.g, c.b } }
					end
				end
			end
			out[#out + 1] = row
		end
	end
	file.Write("tw_live/vehlook.json", util.TableToJSON(out, true))
	MsgN("[TW-live] vehlook: " .. #out .. " units")
end

-- Live probe "genlist" (dev only): the generated library entries, id and name (data/tw_live/genlist.json).
Live.Probes.genlist = function()
	local out = {}
	for id, entry in pairs(TW.Vehicles and TW.Vehicles.Library or {}) do
		if istable(entry) and (entry.Generated or tostring(id):find("^gen:")) then out[#out + 1] = { Id = id, Name = entry.Name, Enabled = entry.Enabled, Gen = entry.Generated ~= nil } end
	end
	table.sort(out, function(a, b) return a.Id < b.Id end)
	file.Write("tw_live/genlist.json", util.TableToJSON(out, true))
	MsgN("[TW-live] genlist: world valid " .. tostring(IsValid(game.GetWorld())) .. ", " .. #out .. " of " .. table.Count(TW.Vehicles and TW.Vehicles.Library or {}) .. " library entries")
end

-- Live probe "reseed" (dev only): the menu's "reload the bundled vehicles" fix (TW.Vehicles.SeedBundled), which also
-- publishes the foundry's generated vehicles and the arsenal's designs again. Then lists them (genlist).
Live.Probes.reseed = function()
	if TW.Vehicles and TW.Vehicles.SeedBundled then TW.Vehicles.SeedBundled() end
	Live.Probes.genlist()
end
