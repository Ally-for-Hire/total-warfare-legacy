-- The spawnmenu provider: anything in the spawn menu's NPC list (list.Get("NPC")). NPC packs register themselves there so
-- players can spawn them, so one provider covers most packs with no per-mod code. An entry is the list key. Probe spawns
-- one, reads its capabilities (sv_caps.lua), removes it and reports what a war can ask of it.
TW = TW or {}

local function List() return list and list.Get and list.Get("NPC") or {} end

--- Creates the unit for an entry at a position, or nil. The list row names the class, keyvalues and weapons.
local function Spawn(entry, pos)
	local row = List()[entry]
	if not row or type(row.Class) ~= "string" then return end
	local ent = ents.Create(row.Class)
	if not IsValid(ent) then return end
	ent:SetPos(pos)
	for key, value in pairs(row.KeyValues or {}) do ent:SetKeyValue(key, tostring(value)) end
	if row.SpawnFlags then ent:SetKeyValue("spawnflags", tostring(row.SpawnFlags)) end
	local weapons = row.Weapons
	if type(weapons) == "table" and #weapons > 0 then ent:SetKeyValue("additionalequipment", weapons[math.random(#weapons)]) end
	ent:Spawn()
	ent:Activate()
	if not IsValid(ent) then return end
	if row.Model and ent.SetModel then ent:SetModel(row.Model) end
	return ent
end

TW.Providers.Register("spawnmenu", {
	Available = function() return next(List()) ~= nil end,
	Has = function(entry) return List()[entry] ~= nil end,
	Catalog = function()
		local out = {}
		for key, row in pairs(List()) do
			if type(row.Class) == "string" then out[#out + 1] = { Id = key, Label = row.Name or key, Category = row.Category, Roles = { "line" } } end
		end
		table.sort(out, function(a, b) return a.Id < b.Id end)
		return out
	end,
	Spawn = Spawn,
	--- Spawns an entry at a point, reads what it can do, removes it. Returns caps (and the report text) or nil when it will not spawn.
	Probe = function(entry, pos)
		local ent = Spawn(entry, pos)
		if not ent then return nil end
		local caps = TW.Caps.Of(ent)
		ent:Remove()
		return caps, TW.Caps.Report(caps)
	end,
})

-- tw_compat <entry>: an admin probes one spawn-menu entry in front of them and reads what a war can ask of it. Without an
-- entry it counts what the list holds.
if concommand and concommand.Add then
	concommand.Add("tw_compat", function(ply, _, args)
		local function say(text) if IsValid(ply) then ply:ChatPrint("[TW] " .. text) else print("[TW] " .. text) end end
		if IsValid(ply) and not ply:IsAdmin() then return say("Admins only.") end
		local provider = TW.Providers.Get("spawnmenu")
		local entry = args and args[1]
		if not entry then return say(#provider.Catalog() .. " spawn-menu NPCs. Use tw_compat <entry> to test one.") end
		if not provider.Has(entry) then return say("No spawn-menu NPC called " .. entry .. ".") end
		local pos = IsValid(ply) and (ply:GetPos() + ply:GetForward() * 120) or Vector(0, 0, 64)
		local caps, text = provider.Probe(entry, pos)
		say(entry .. ": " .. (text or "does not spawn") .. (caps and ("; fields as " .. TW.Caps.Rung(caps)) or ""))
	end, nil, "Dev: probe a spawn-menu NPC: what a war can ask of it.")
end
