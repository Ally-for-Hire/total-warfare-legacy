-- The player's vehicle as a threat brief (sv_brief.lua): what each side buys to answer it.
return function(check, root)
	local saved, savedServer = TW.Brief, SERVER
	SERVER = true
	TW.Brief = nil
	dofile(root .. "lua/tw/sv_brief.lua")
	local brief = TW.Brief
	local heavy = { front_mm = 400, side_mm = 80 }
	local through, flanker, useless = brief.Score(500, 0, heavy, 0), brief.Score(120, 0, heavy, 0), brief.Score(30, 0, heavy, 0)
	check(through > flanker and flanker > useless, "brief: a gun through the front beats a flanker, which beats one that cannot hurt it")
	check(brief.Score(500, 0, heavy, 3) > through and brief.Score(30, 0, heavy, 3) < useless,
		"brief: the more of a side the player has killed, the harder it leans on what works")
	check(brief.Score(nil, 0, heavy, 3) == 1, "brief: an unmeasured gun is left as it was")
	check(brief.Score(nil, 2, heavy, 0) > 1, "brief: missiles are an answer before their penetration is known")
	check(brief.Score(500, 0, nil, 3) == 1, "brief: with no player vehicle known nothing changes")
	check(brief.Level(0) == 0 and brief.Level(4) > brief.Level(1) and brief.Level(1000) == brief.LEVEL_MAX, "brief: the level rises with kills and is bounded")
	TW.Brief, SERVER = saved, savedServer
end
