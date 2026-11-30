-- War size: how many vehicles, soldiers and squads a war fields, from the settings, the map's size (PB.MapScale,
-- sv_netcheck.lua NC.WarScale) and an event battle's mass. Read by the vehicle cap (sv_quota.lua), infantry and pastes.

PB = PB or {}
PB.Gov = PB.Gov or {}
local Gov = PB.Gov

--- The map's size factor (PB.MapScale; 1 until the map is measured or with pb_map_scale 0).
function Gov.MapScale()
	local convar = PB.CV.MapScale
	return (not convar or convar:GetBool()) and PB.MapScale or 1
end
--- An event battle (PB.Battle: pb_war_start battle, the menu's Start a battle) fields pb_battle_mass times the usual
--- soldiers and squads, and as many times faster; 1 in an ordinary war.
function Gov.Mass()
	local convar = PB.CV.BattleMass
	return PB.Battle and convar and math.max(1, convar:GetFloat()) or 1
end
-- What the war's scaling may reach: the biggest map's factor (sv_netcheck.lua NC.WarScale), which a battle does not exceed.
Gov.SCALE_MAX = 3
--- The war's size factor: the map's, times a battle's mass.
function Gov.WarScale() return math.min(Gov.MapScale() * Gov.Mass(), Gov.SCALE_MAX) end
--- Vehicles: pb_max_units is the most there will ever be. A small war fields fewer, never under one a side (none on a map
--- too small to drive on); a big map or a battle shows in its infantry and zones, not in more vehicles.
function Gov.CeilingUnits()
	local cap = PB.CV.MaxUnits:GetInt()
	if cap <= 0 then return 0 end
	if PB.MapVehicles == false and Gov.MapScale() ~= 1 then return 0 end -- measured too small to drive on
	local scale = Gov.WarScale()
	if scale < 1 then cap = math.max(math.min(cap, 2), math.floor(cap * scale + 0.5)) end
	return cap
end
Gov.MaxUnits = Gov.CeilingUnits
--- Soldiers: pb_max_npcs under the war's size, never under one squad.
function Gov.MaxNPCs()
	local size = PB.CV.SquadSize:GetInt()
	local cap = PB.CV.MaxNPCs:GetInt()
	return math.max(math.min(cap, size), math.floor(cap * Gov.WarScale() + 0.5))
end
--- Rifle squads a base keeps (pb_squads_per_base) under the map's size: at least one, 0 stays 0.
function Gov.SquadsPerBase()
	local cap = PB.CV.SquadsPerBase:GetInt()
	if cap <= 0 then return 0 end
	return math.max(1, math.floor(cap * Gov.WarScale() + 0.5))
end
function Gov.SpawnInterval() return PB.CV.SpawnInterval:GetFloat() / Gov.Mass() end
