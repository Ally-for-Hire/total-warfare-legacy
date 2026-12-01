-- War size: how many vehicles, soldiers and squads a war fields, from the settings, the map's size (TW.MapScale,
-- sv_netcheck.lua NC.WarScale) and an event battle's mass. Read by the vehicle cap (sv_quota.lua), infantry and pastes.

TW = TW or {}
TW.Gov = TW.Gov or {}
local Gov = TW.Gov

--- The map's size factor (TW.MapScale; 1 until the map is measured or with tw_map_scale 0).
function Gov.MapScale()
	local convar = TW.CV.MapScale
	return (not convar or convar:GetBool()) and TW.MapScale or 1
end
--- An event battle (TW.Battle: tw_war_start battle, the menu's Start a battle) fields tw_battle_mass times the usual
--- soldiers and squads, and as many times faster; 1 in an ordinary war.
function Gov.Mass()
	local convar = TW.CV.BattleMass
	return TW.Battle and convar and math.max(1, convar:GetFloat()) or 1
end
-- What the war's scaling may reach: the biggest map's factor (sv_netcheck.lua NC.WarScale), which a battle does not exceed.
Gov.SCALE_MAX = 3
--- The war's size factor: the map's, times a battle's mass.
function Gov.WarScale() return math.min(Gov.MapScale() * Gov.Mass(), Gov.SCALE_MAX) end
--- Vehicles: tw_max_units is the most there will ever be. A small war fields fewer, never under one a side (none on a map
--- too small to drive on); a big map or a battle shows in its infantry and zones, not in more vehicles.
function Gov.CeilingUnits()
	local cap = TW.CV.MaxUnits:GetInt()
	if cap <= 0 then return 0 end
	if TW.MapVehicles == false and Gov.MapScale() ~= 1 then return 0 end -- measured too small to drive on
	local scale = Gov.WarScale()
	if scale < 1 then cap = math.max(math.min(cap, 2), math.floor(cap * scale + 0.5)) end
	return cap
end
Gov.MaxUnits = Gov.CeilingUnits
--- Soldiers: tw_max_npcs under the war's size, never under one squad.
function Gov.MaxNPCs()
	local size = TW.CV.SquadSize:GetInt()
	local cap = TW.CV.MaxNPCs:GetInt()
	return math.max(math.min(cap, size), math.floor(cap * Gov.WarScale() + 0.5))
end
--- Rifle squads a base keeps (tw_squads_per_base) under the map's size: at least one, 0 stays 0.
function Gov.SquadsPerBase()
	local cap = TW.CV.SquadsPerBase:GetInt()
	if cap <= 0 then return 0 end
	return math.max(1, math.floor(cap * Gov.WarScale() + 0.5))
end
function Gov.SpawnInterval() return TW.CV.SpawnInterval:GetFloat() / Gov.Mass() end
