-- Foreign fighters and kin (sv_foreign.lua): a side never fights the map's NPCs of its own kind; others stay enemies.
return function(check, root)
	local savedClasses = { CLASS_ZOMBIE = CLASS_ZOMBIE, CLASS_COMBINE = CLASS_COMBINE, CLASS_ANTLION = CLASS_ANTLION }
	CLASS_ZOMBIE, CLASS_COMBINE, CLASS_ANTLION = savedClasses.CLASS_ZOMBIE or 9001, savedClasses.CLASS_COMBINE or 9002, savedClasses.CLASS_ANTLION or 9003
	local saved = TW.Foreign
	TW.Foreign = nil
	dofile(root .. "lua/tw/sv_foreign.lua")
	local fo = TW.Foreign

	local function Npc(class, classify)
		return { Valid = true, IsValid = function() return true end, IsNPC = function() return true end, IsNextBot = function() return false end,
			Classify = function() return classify end, GetClass = function() return class end }
	end
	local function Bot(class)
		return { Valid = true, IsValid = function() return true end, IsNPC = function() return false end, IsNextBot = function() return true end,
			Classify = function() return 0 end, GetClass = function() return class end }
	end
	local zombie, cop, drg = Npc("npc_zombie", CLASS_ZOMBIE), Npc("npc_metropolice", CLASS_COMBINE), Bot("drg_roach_cs_zombie")
	local antlion, stranger = Npc("npc_antlion", CLASS_ANTLION), Bot("nb_nightmare")

	check(fo.Kin(zombie, "zombies") and fo.Kin(drg, "zombies") and not fo.Kin(zombie, "rebels") and not fo.Kin(stranger, "zombies"),
		"foreign kin: the horde's kin are the map's zombies (by class or by name), no one else's")
	check(fo.Kin(cop, "combine") and fo.Kin(cop, "police") and fo.Kin(antlion, "antlions") and not fo.Kin(cop, "rebels"),
		"foreign kin: Combine and Civil Protection share kin; antlions are the hive's")
	fo.Hostile[zombie], fo.Hostile[stranger] = true, true
	check(not fo.HostileTo(zombie, "zombies") and fo.HostileTo(zombie, "combine") and fo.HostileTo(stranger, "zombies") and not fo.HostileTo(cop, "rebels"),
		"foreign kin: a hostile foreigner is an enemy of every side but its kin; a calm one of none")
	check(not fo.Kin(zombie, nil) and fo.HostileTo(zombie, nil), "foreign kin: a side of unknown kind has no kin")

	TW.Foreign = saved
	CLASS_ZOMBIE, CLASS_COMBINE, CLASS_ANTLION = savedClasses.CLASS_ZOMBIE, savedClasses.CLASS_COMBINE, savedClasses.CLASS_ANTLION
end
