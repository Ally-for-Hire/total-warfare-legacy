-- War size (sv_governor.lua): the vehicle, soldier and squad caps follow the settings, the map's size and a battle.
return function(check, root)
	dofile(root .. "lua/tw/sv_governor.lua")
	local g = TW.Gov
	local savedCV = TW.CV
	TW.CV = { MaxUnits = { GetInt = function() return 4 end }, MaxNPCs = { GetInt = function() return 12 end },
		SquadSize = { GetInt = function() return 3 end }, SpawnInterval = { GetFloat = function() return 20 end } }
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 12 and g.SpawnInterval() == 20, "war size: the configured caps")
	TW.CV.MaxUnits = { GetInt = function() return 0 end }
	check(g.MaxUnits() == 0, "war size: tw_max_units 0 means no vehicles")
	-- Map size (TW.MapScale, TW.MapVehicles; measured once navigation is ready): the caps follow it, tw_map_scale 0
	-- turns that off.
	local auto = true
	TW.CV.MaxUnits, TW.CV.MapScale = { GetInt = function() return 4 end }, { GetBool = function() return auto end }
	TW.CV.SquadsPerBase = { GetInt = function() return 2 end }
	local savedScale, savedVeh = TW.MapScale, TW.MapVehicles
	TW.MapScale, TW.MapVehicles = 3, true
	-- Every max setting is the most there will ever be: a big map fields the war as set, never more.
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 12 and g.SquadsPerBase() == 2, "war size: a big map fields the caps as set, never past them (" .. g.MaxNPCs() .. ")")
	TW.CV.MaxUnits = { GetInt = function() return 2 end }
	check(g.MaxUnits() == 2, "war size: a cap of 2 on a big map is 2")
	TW.CV.MaxUnits = { GetInt = function() return 10 end }
	check(g.MaxUnits() == 10, "war size: a high cap is used as set")
	TW.CV.MaxUnits = { GetInt = function() return 4 end }
	TW.MapScale = 0.25
	check(g.MaxUnits() == 2 and g.SquadsPerBase() == 1 and g.MaxNPCs() == 3, "war size: a small map fields a small war: one vehicle a side, one squad a base")
	TW.MapVehicles = false
	check(g.MaxUnits() == 0 and g.SquadsPerBase() == 1, "war size: a map too small to drive on fields infantry only")
	auto = false
	check(g.MaxUnits() == 4 and g.SquadsPerBase() == 2 and g.MaxNPCs() == 12, "war size: tw_map_scale 0 uses the caps exactly as set")
	-- An event battle (TW.Battle, tw_war_start battle): both armies in mass, fielded quickly. tw_battle_mass times the
	-- soldiers and squads. Vehicle builds are never hurried: one build costs frames.
	TW.CV.BattleMass = { GetFloat = function() return 3 end }
	TW.CV.SpawnInterval = { GetFloat = function() return 20 end }
	check(g.Mass() == 1 and math.abs(g.SpawnInterval() - 20) < 1e-6, "battle: an ordinary war is not massed")
	TW.Battle = true
	check(g.Mass() == 3 and g.MaxUnits() == 4 and g.MaxNPCs() == 12 and g.SquadsPerBase() == 2 and math.abs(g.SpawnInterval() - 20) < 1e-6,
		"battle: up to the caps as set, vehicle builds no faster (" .. g.MaxNPCs() .. ")")
	TW.CV.SpawnInterval = { GetFloat = function() return 6 end }
	check(g.SpawnInterval() == g.SPAWN_GAP_MIN and g.SPAWN_GAP_MIN >= 10, "vehicle builds are at least SPAWN_GAP_MIN apart")
	TW.CV.SpawnInterval = { GetFloat = function() return 20 end }
	auto, TW.MapScale, TW.MapVehicles = true, 3, true
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 12 and g.SquadsPerBase() == 2, "battle: never more than the caps as set (" .. g.MaxNPCs() .. ")")
	TW.MapScale = 0.5
	check(g.MaxUnits() == 4 and g.MaxNPCs() == 12, "battle: a small map's battle fills the caps, never over them (" .. g.MaxUnits() .. ", " .. g.MaxNPCs() .. ")")
	TW.MapScale = 3
	TW.MapVehicles = false
	check(g.MaxUnits() == 0, "battle: a map too small to drive on stays infantry only")
	TW.Battle, auto = nil, false
	TW.MapScale, TW.MapVehicles = savedScale, savedVeh
	TW.CV = savedCV
end
