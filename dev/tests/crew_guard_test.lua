-- ACF crew take G-force damage from frame-to-frame position (acf_crew EnforceGForces); PB moves its vehicles by position
-- (fake drive, unseen hand-off, unstick lifts), and 4 dead crew make ACF destroy the whole contraption. PB crews get a
-- per-entity crew type without G damage; everything else about the crew type is unchanged, and release restores it.
return function(check)
	local units = PB.Units
	local shared = { ID = "Gunner", GForceInfo = { Efficiencies = { Min = 1, Max = 3 }, Damages = { Min = 5, Max = 9 } } }
	local crew = { CrewType = shared }
	crew.IsValid = function() return true end

	units.GuardCrew({ crew })
	local t = crew.CrewType
	check(t ~= shared and t.GForceInfo.Damages == false, "crew guard: a PB crew takes no G-force damage")
	check(t.ID == "Gunner" and t.GForceInfo.Efficiencies.Max == 3, "crew guard: the rest of the crew type (role, G efficiency) is unchanged")
	check(shared.GForceInfo.Damages.Min == 5, "crew guard: the shared ACF crew type is never modified (players' crews still feel G)")
	units.GuardCrew({ crew })
	check(crew.CrewType == t, "crew guard: guarding twice keeps one wrapper")
	units.UnguardCrew({ crew })
	check(crew.CrewType == shared, "crew guard: releasing the vehicle restores the real crew type")

	-- Out of ammo with supply depots on: not a death (it was killed on the spot); the retreat takes it home to rearm.
	local savedCV = PB.CV
	local depots = true
	PB.CV = setmetatable({ Resupply = { GetBool = function() return depots end } }, { __index = savedCV })
	local empty = setmetatable({ Health = 1, CombatParts = { Crates = { { IsValid = function() return true end, Amount = 0 } }, Crews = {}, Engines = {}, Weapons = {} } }, { __index = units.Meta })
	check(empty:OutOfFight() == nil, "out of ammo: with depots a vehicle goes home to rearm instead of dying")
	depots = false
	check(empty:OutOfFight() == "no_ammo", "out of ammo: without depots it is out of the fight as before")
	PB.CV = savedCV
end
