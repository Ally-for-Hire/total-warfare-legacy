-- The broad dials (sh_broad.lua): each dial at 50 (player_role 1) gives back every shipped default, so moving nothing
-- changes nothing; the ends stay inside each detailed setting's registered range; a name that is not a dial gives nil.
return function(check, root)
	local savedTW, savedCreate = TW, CreateConVar
	CreateConVar = function() return { GetBool = function() return true end } end
	TW = {}
	dofile(root .. "lua/tw/sh_config.lua")
	local registry = TW.CVInfo
	local b = dofile(root .. "lua/tw/sh_broad.lua")
	TW, CreateConVar = savedTW, savedCreate

	for _, name in ipairs(b.Names) do
		local owned = name == "living_world" or name == "spectacle" -- set by the Performance level, tuned on the Performance page
		check(registry[name] and registry[name].Group == (owned and "perf" or "main"), "broad: tw_" .. name .. " is a registered setting on its page")
	end
	local mid = {}
	for _, name in ipairs(b.Names) do
		for key, v in pairs(b.Derive(name, registry[name] and tonumber(registry[name].Default) or 50)) do
			check(mid[key] == nil, "broad: tw_" .. key .. " belongs to one dial only")
			mid[key] = v
		end
	end
	local off = {}
	for key, v in pairs(mid) do
		check(registry[key] ~= nil, "broad: dial target tw_" .. key .. " is registered")
		if registry[key] and tonumber(registry[key].Default) ~= v then off[#off + 1] = key .. "=" .. tostring(v) end
	end
	table.sort(off)
	check(#off == 0, "broad: every dial at its default gives the shipped defaults (" .. table.concat(off, " ") .. ")")

	local bad = {}
	for _, name in ipairs(b.Names) do
		for _, value in ipairs({ -1e9, 0, 100, 1e9, "junk" }) do
			for key, v in pairs(b.Derive(name, value)) do
				local info = registry[key]
				if not (type(v) == "number" and v == v and v >= info.Min and v <= info.Max) then bad[#bad + 1] = name .. ":" .. key end
			end
		end
	end
	check(#bad == 0, "broad: hostile dial values stay inside each setting's range (" .. table.concat(bad, " ") .. ")")
	local lo, hi = b.Derive("lethality", 0), b.Derive("lethality", 100)
	check(lo.infantry_damage < hi.infantry_damage and lo.at_aim_error > hi.at_aim_error, "broad: more lethality is deadlier and aims truer")
	local calm, rush = b.Derive("pace", 0), b.Derive("pace", 100)
	check(calm.spawn_interval > rush.spawn_interval and calm.battle_mass < rush.battle_mass, "broad: more pace brings vehicles sooner and battles bigger")
	check(b.Derive("player_role", 0).hunt_players == 0 and b.Derive("player_role", 2).safe_zone_time < 20, "broad: neutral is never hunted; hunted has little spawn protection")
	check(b.Derive("living_world", 0).director == 0 and b.Derive("spectacle", 0).render_trim == 0, "broad: a bare world has no director; no slider position hides vehicle parts on screen")
	-- The Performance level: the one smoothness setting, first on the main page; Medium is the shipped defaults.
	check(registry.performance and registry.performance.Group == "main" and registry.performance.Default == 2
		and registry.performance.Min == 1 and registry.performance.Max == 3, "broad: tw_performance is a 1-3 setting on the first page, Medium by default")
	local low, medium, high = b.Level(1), b.Level(2), b.Level(3)
	check(medium.living_world == registry.living_world.Default and medium.spectacle == registry.spectacle.Default,
		"broad: Medium moves nothing from the shipped defaults")
	check(low.living_world == 0 and medium.living_world == 0 and high.living_world == 0 and low.spectacle < medium.spectacle
		and medium.spectacle < high.spectacle, "broad: no level turns the living world on (it is opt-in); each level up shows more")
	local bare, full = b.Derive("living_world", low.living_world), b.Derive("living_world", high.living_world)
	local whole = b.Derive("living_world", 100)
	check(bare.memory == 0 and bare.director == 0 and bare.banter == 0 and bare.colony == 0 and full.colony == 0
		and whole.memory == 1 and whole.director == 1 and whole.banter == 1 and whole.colony == 1,
		"broad: the levels keep the world bare; the Living world dial at 100 turns all of it on")
	check(b.Level("junk").living_world == medium.living_world and b.Level(-4).living_world == low.living_world
		and b.Level(99).living_world == high.living_world and b.Level(nil).spectacle == medium.spectacle, "broad: a bad level is held to Low..High")
	-- Every limit is the bare minimum for the level's guaranteed streams.
	local prevNpcs, prevUnits = 0, 0
	for n = 1, 3 do
		local lv = b.Level(n)
		local least, most = b.STREAMS[n][1], b.STREAMS[n][2]
		local ok = lv.max_npcs == least * b.MEN_PER_STREAM and lv.squad_size * lv.squads_per_base * 2 >= lv.max_npcs
			and lv.squad_size * lv.squads_per_base * 2 < lv.max_npcs + 2 * lv.squad_size * 2 and lv.max_units == most
			and lv.max_npcs > prevNpcs and lv.max_units > prevUnits
		prevNpcs, prevUnits = lv.max_npcs, lv.max_units
		check(ok, "broad: level " .. n .. " holds exactly its guaranteed streams' soldiers (npcs " .. lv.max_npcs .. ", squads " .. lv.squads_per_base .. " x " .. lv.squad_size .. ", units " .. lv.max_units .. ")")
		for key, v in pairs(lv) do
			local info = registry[key]
			check(info and v >= info.Min and v <= info.Max, "broad: level " .. n .. " " .. key .. " stays in its registered range")
		end
	end
	check(b.STREAMS[1][2] == 2 and b.STREAMS[2][1] == 2 and b.STREAMS[2][2] == 4 and b.STREAMS[3][1] == 4 and b.STREAMS[3][2] == 6,
		"broad: the streams are 1-2, 2-4 and 4-6")
	check(b.Derive("max_npcs", 50) == nil and b.Derive(nil, 50) == nil, "broad: a name that is not a dial gives nothing")
end
