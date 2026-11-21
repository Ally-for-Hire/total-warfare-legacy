-- One settings registry (review P2-1, owner STATE 156): every server setting is a Var in sh_config.lua, with its
-- metadata in PB.CVInfo (default, help, bounds, Group, Apply = live|new|rebuild). FCVAR_NOTIFY (the chat line every
-- player sees on a change) only for settings that change the game; perf and debug switches change quietly.
return function(check, root)
	local savedPB, savedCreate = PB, CreateConVar
	local flagsOf = {}
	CreateConVar = function(name, def, flags)
		flagsOf[name] = flags
		local v = tonumber(def) or 0
		return { GetFloat = function() return v end, GetInt = function() return v end, GetBool = function() return v ~= 0 end, GetName = function() return name end }
	end
	PB = {}
	dofile(root .. "lua/pb/sh_config.lua")
	local info, cv, savedInfo = PB.CVInfo, PB.CV, PB.ClientCVInfo
	PB, CreateConVar = savedPB, savedCreate
	check(info and info.max_units and info.max_units.Default == 4 and info.max_units.Max == 128, "registry: each Var records its default and bounds")
	local moved = { governor = "Governor", vnav = "VNav", banter = "Banter", banter_gap = "BanterGap", debug_record = "DebugRecord", ai_insert_max = "InsertMax" }
	for name, key in pairs(moved) do
		check(info and info[name] and cv[key], "registry: pb_" .. name .. " is a Var in sh_config.lua (PB.CV." .. key .. ")")
	end
	-- Every setting sits in one menu group (review P2-3's Rules tabs), and how a change applies is known.
	local groups = { war = true, zones = true, players = true, infantry = true, perf = true, debug = true, maintenance = true }
	local apply = { live = true, new = true, rebuild = true }
	local bad = {}
	for name, i in pairs(info or {}) do
		if not groups[i.Group] or not apply[i.Apply] then bad[#bad + 1] = name end
		local quiet = i.Group == "perf" or i.Group == "debug" or i.Group == "maintenance"
		if flagsOf["pb_" .. name] and (bit.band(flagsOf["pb_" .. name], 4) == 0) ~= quiet then bad[#bad + 1] = name .. "(notify)" end
	end
	table.sort(bad)
	check(#bad == 0, "registry: every setting has a group and an apply mode; perf, debug and maintenance change quietly (" .. table.concat(bad, " ") .. ")")
	check(info and info.nav_source.Apply == "rebuild" and info.squad_size.Apply == "new" and info.spawn_exclusion.Apply == "new",
		"registry: a setting that needs a rebuild or applies to what is made next says so")
	local notify = 4 -- the harness's FCVAR_NOTIFY
	check(flagsOf.pb_max_units and bit.band(flagsOf.pb_max_units, notify) ~= 0, "registry: a gameplay setting announces its change")
	check(flagsOf.pb_governor and bit.band(flagsOf.pb_governor, notify) == 0 and bit.band(flagsOf.pb_debug_record, notify) == 0,
		"registry: perf and debug switches change quietly")
	-- Client settings (each player's own HUD and sound): ClientVar in sh_config.lua, metadata on both realms (the
	-- server's menu spec can list them), the convar itself only on the client (PB.ClientCV).
	local cinfo = savedInfo
	for _, name in ipairs({ "hud", "hud_units", "hud_tactics", "hud_scores", "hud_feed", "hud_intel", "hud_rings", "hud_scale", "hud_colorblind",
		"ambience", "stingers", "radio" }) do
		check(cinfo and cinfo[name], "registry: pb_" .. name .. " is a ClientVar in sh_config.lua")
	end
	for _, f in ipairs({ "cl_hud", "cl_ambience" }) do
		local src = io.open(root .. "lua/pb/" .. f .. ".lua"):read("*a")
		local n = 0
		for _ in src:gmatch("CreateClientConVar%(") do n = n + 1 end
		check(n <= (f == "cl_hud" and 1 or 0), "registry: " .. f .. ".lua creates no setting of its own (" .. n .. "; pb_live_focus is internal state)")
	end
	-- pb_nav_source is checked: a typo used to match no source and silently forced the grid (the weakest graph).
	local nav, savedSrc, savedPrint, printed = PB.Nav, rawget(PB.CV, "NavSource"), print, 0
	local src = "navmeh"
	PB.CV.NavSource = { GetString = function() return src end }
	print = function() printed = printed + 1 end
	local a, b = nav.SourceSetting and nav.SourceSetting(), nav.SourceSetting and nav.SourceSetting()
	src = "ain"
	local c = nav.SourceSetting and nav.SourceSetting()
	print, PB.CV.NavSource = savedPrint, savedSrc
	check(a == "auto" and b == "auto" and printed == 1 and c == "ain", "registry: an unknown pb_nav_source warns once and builds as auto; a known one is kept")
	-- Help text tells the truth (review P2-4): the ranges it states are the code's own limits.
	dofile(root .. "lua/pb/sv_infantry_aim.lua")
	local aim, fmt = PB.ATAim, string.format
	local lo, hi = aim.Cooldown(1, "quick", 1e9) * 0.85, aim.Cooldown(1, "patient", 1) * 1.15
	local cdHelp = PB.CVInfo.at_cooldown.Help
	check(cdHelp:find(fmt("%.1f-%.1fx", lo, hi), 1, true) ~= nil, fmt("registry: pb_at_cooldown help states the real cadence range %.1f-%.1fx", lo, hi))
	local atSrc = io.open(root .. "lua/pb/sv_infantry_at.lua"):read("*a")
	local nearF = tonumber(atSrc:match('Key = "near",[^}]-F = ([%d.]+)'))
	local rHelp = PB.CVInfo.at_range.Help
	check(nearF and rHelp:find(nearF .. "-1x", 1, true) and rHelp:find(aim.LIGHT_REACH .. "x", 1, true), "registry: pb_at_range help states the adaptive range and the light reach")
	local ex, baseSrc = PB.CVInfo.spawn_exclusion, io.open(root .. "lua/entities/pb_base/init.lua"):read("*a")
	local cMin, cMax = baseSrc:match("math%.Clamp%(cfg%.Exclusion, (%d+), (%d+)%)")
	check(tonumber(cMin) == ex.Min and tonumber(cMax) == ex.Max, "registry: a base config's exclusion is clamped to pb_spawn_exclusion's own range")
	for _, f in ipairs({ "sv_governor", "sv_vnav", "sv_banter", "sv_debug", "sv_insert" }) do
		local src = io.open(root .. "lua/pb/" .. f .. ".lua"):read("*a")
		check(not src:find("CreateConVar(", 1, true), "registry: " .. f .. ".lua creates no convar of its own")
	end
end
