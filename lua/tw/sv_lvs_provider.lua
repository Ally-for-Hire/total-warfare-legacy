-- The LVS provider: vehicles of the LVS Framework. A unit is an LVS vehicle in the spawn menu's entity list (a scripted
-- entity based on lvs_base, which sets ENT.LVS). It is spawned with LVS's own AI switched on and put on an LVS AI team
-- from its base's side, so LVS's own driving, targeting and gunnery do the fighting; TW adds nothing to how it drives.
-- LVS knows two AI teams to take (1 and 2), 3 is hostile to everyone and 0 to nobody. Hostile bases take different
-- teams, allied bases share one; a base hostile to both teams that are taken falls back to 3.
TW = TW or {}

local TEAMS = { 1, 2 }
local AIR = { "lvs_base_fighterplane", "lvs_base_helicopter", "lvs_base_starfighter" }

local function Installed() return istable(LVS) and isfunction(LVS.GetVehicles) end

--- The spawn-menu row and entity definition of an LVS vehicle entry, or nil.
local function Row(entry)
	if not Installed() or type(entry) ~= "string" then return end
	local row = list.Get("SpawnableEntities")[entry]
	local def = row and scripted_ents.Get(entry)
	if def and def.LVS == true then return row, def end
end

local function Roles(entry)
	for _, base in ipairs(AIR) do
		if scripted_ents.IsBasedOn(entry, base) then return { "air" } end
	end
	return { "line" }
end

--- The AI team a base's vehicles take (cached on the base).
local function TeamOf(base)
	if base.TW_LvsTeam then return base.TW_LvsTeam end
	local taken, mate = {}, nil
	for _, other in ipairs(TW.ActiveBases()) do
		local team = other ~= base and other.TW_LvsTeam
		if team then
			if TW.BasesHostile(base, other) then taken[team] = true elseif team ~= 3 then mate = mate or team end
		end
	end
	local team = 3
	if mate and not taken[mate] then
		team = mate
	else
		for _, free in ipairs(TEAMS) do
			if not taken[free] then team = free break end
		end
	end
	base.TW_LvsTeam = team
	return team
end

--- Creates the vehicle for an entry at a position with its AI on, or nil.
local function Spawn(entry, pos)
	if not Row(entry) then return end
	local ent = ents.Create(entry)
	if not IsValid(ent) then return end
	ent:SetPos(pos + Vector(0, 0, ent.SpawnNormalOffset or 15))
	ent:Spawn()
	ent:Activate()
	if not IsValid(ent) then return end
	ent.TW_Provider = "lvs"
	ent:SetAI(true)
	return ent
end

TW.Providers.Register("lvs", {
	Available = Installed,
	Has = function(entry) return Row(entry) ~= nil end,
	Catalog = function()
		local out = {}
		if not Installed() then return out end
		for class, row in pairs(list.Get("SpawnableEntities")) do
			if Row(class) then out[#out + 1] = { Id = class, Label = row.PrintName or class, Category = row.Category, Roles = Roles(class) } end
		end
		table.sort(out, function(a, b) return a.Id < b.Id end)
		return out
	end,
	Spawn = Spawn,
	--- LVS's AI drives, aims and fires itself, whatever the base class; hostility is its team setting (Side).
	Caps = function() return { Moves = true, Hostile = true } end,
	--- Puts a vehicle on its base's LVS AI team and lets LVS refresh what its NPCs think of it.
	Side = function(ent, base)
		if not (IsValid(ent) and IsValid(base) and ent.SetAITEAM) then return end
		ent:SetAITEAM(TeamOf(base))
		hook.Run("LVS.UpdateRelationship", ent)
	end,
	--- The movement target LVS's wheeled vehicles offer to their AI (lvs_base_wheeldrive). Other vehicle types have no way to
	--- be given a place and roam on their own AI; they are not ordered.
	MoveTo = function(ent, pos)
		if not (IsValid(ent) and isfunction(ent.AISetMovementTarget)) then return false end
		ent:AISetMovementTarget(pos, 500)
		return true
	end,
})
