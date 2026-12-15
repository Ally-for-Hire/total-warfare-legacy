-- `tw_live_report vguns`: every TW vehicle, read only: its roster entry, where it is, its ACF guns (calibre, drawn or
-- not, rounds linked) and the visual meshes it wears. -> data/tw_live/vguns.json
local out = {}
local function Descendants(ent, list)
	for _, child in ipairs(ent:GetChildren()) do list[#list + 1] = child Descendants(child, list) end
	return list
end
for _, unit in ipairs(TW.Units.All()) do
	local plate = unit.Baseplate
	if IsValid(plate) then
		local parts, guns, looks, seen = Descendants(plate, { plate }), {}, 0, {}
		for _, ent in ipairs(constraint and constraint.GetAllConstrainedEntities and table.ClearKeys(constraint.GetAllConstrainedEntities(plate)) or {}) do
			parts[#parts + 1] = ent
		end
		for _, ent in ipairs(parts) do
			if IsValid(ent) and not seen[ent] then
				seen[ent] = true
				local class = ent:GetClass()
				if class == "acf_gun" or class == "acf_rack" then
					guns[#guns + 1] = { Class = class, Cal = ent.Caliber, Name = ent.Name, NoDraw = ent:GetNoDraw(), Alpha = ent:GetColor().a,
						State = ent.State, Crates = ent.Crates and table.Count(ent.Crates), Parented = IsValid(ent:GetParent()),
						Local = tostring(plate:WorldToLocal(ent:GetPos())) }
				elseif class == "sent_prop2mesh" then
					looks = looks + 1
				end
			end
		end
		local entry, p = unit.Entry or {}, plate:GetPos()
		out[#out + 1] = { Id = unit.Id, Name = entry.Name, Entry = entry.ID, Generated = entry.Generated, Guns = guns, Looks = looks,
			Gun1 = IsValid(unit.Gun1) and unit.Gun1:GetClass() or false, Pos = { math.floor(p.x), math.floor(p.y), math.floor(p.z) },
			Yaw = math.floor(plate:GetAngles().y), Age = unit.Spawned and math.floor(CurTime() - unit.Spawned) }
	end
end
file.Write("tw_live/vguns.json", util.TableToJSON(out, true))
MsgN("[TW-live] vguns: " .. #out .. " vehicles written")
local bases = {}
for _, base in ipairs(ents.FindByClass("tw_base")) do
	local state = base.TWState or {}
	local faction = TW.FactionData.OfBase(base)
	local named = {}
	for id in pairs(state.Roster or {}) do named[#named + 1] = id end
	local live = faction and TW.Providers.Roster(faction)
	local theirs, mine = 0, {}
	for _, unit in ipairs(TW.Units.All()) do if unit.Base == base then mine[#mine + 1] = unit.Id end end
	for id in pairs(live or {}) do local entry = TW.Vehicles.Library[id] if entry and entry.Generated then theirs = theirs + 1 end end
	bases[#bases + 1] = { Name = base:GetFactionName(), Faction = faction and faction.Id or false, Works = faction and faction.Works,
		OwnRoster = named, FactionRoster = live and table.Count(live) or false, Generated = theirs, Units = mine,
		Doctrine = state.General and state.General.Doctrine }
end
file.Write("tw_live/vbases.json", util.TableToJSON(bases, true))
