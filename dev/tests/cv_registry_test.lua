-- One settings registry (review P2-1, owner STATE 156): every server setting is a Var in sh_config.lua, with its
-- metadata in TW.CVInfo (default, help, bounds, Group, Apply = live|new|rebuild). FCVAR_NOTIFY (the chat line every
-- player sees on a change) only for settings that change the game; perf and debug switches change quietly.
return function(check, root)
	local savedPB, savedCreate = TW, CreateConVar
	local flagsOf = {}
	CreateConVar = function(name, def, flags)
		flagsOf[name] = flags
		local v = tonumber(def) or 0
		return { GetFloat = function() return v end, GetInt = function() return v end, GetBool = function() return v ~= 0 end, GetName = function() return name end }
	end
	TW = {}
	dofile(root .. "lua/tw/sh_config.lua")
	local info, cv, savedInfo = TW.CVInfo, TW.CV, TW.ClientCVInfo
	TW, CreateConVar = savedPB, savedCreate
	check(info and info.max_units and info.max_units.Default == 4 and info.max_units.Max == 128, "registry: each Var records its default and bounds")
	local moved = { vnav = "VNav", banter = "Banter", banter_gap = "BanterGap", debug_record = "DebugRecord", ai_insert_max = "InsertMax" }
	for name, key in pairs(moved) do
		check(info and info[name] and cv[key], "registry: tw_" .. name .. " is a Var in sh_config.lua (TW.CV." .. key .. ")")
	end
	-- Every setting sits in one menu group (review P2-3's Rules tabs), and how a change applies is known.
	local groups = { main = true, war = true, territory = true, access = true, infantry = true, at = true, world = true, perf = true, debug = true, maintenance = true }
	local apply = { live = true, new = true, rebuild = true }
	local bad = {}
	for name, i in pairs(info or {}) do
		if not groups[i.Group] or not apply[i.Apply] then bad[#bad + 1] = name end
		local quiet = i.Group == "perf" or i.Group == "debug" or i.Group == "maintenance"
		if flagsOf["tw_" .. name] and (bit.band(flagsOf["tw_" .. name], 4) == 0) ~= quiet then bad[#bad + 1] = name .. "(notify)" end
	end
	table.sort(bad)
	check(#bad == 0, "registry: every setting has a group and an apply mode; perf, debug and maintenance change quietly (" .. table.concat(bad, " ") .. ")")
	check(info and info.nav_source.Apply == "rebuild" and info.squad_size.Apply == "new" and info.spawn_exclusion.Apply == "new",
		"registry: a setting that needs a rebuild or applies to what is made next says so")
	local notify = 4 -- the harness's FCVAR_NOTIFY
	check(flagsOf.tw_max_units and bit.band(flagsOf.tw_max_units, notify) ~= 0, "registry: a gameplay setting announces its change")
	check(bit.band(flagsOf.tw_debug_record, notify) == 0,
		"registry: perf and debug switches change quietly")
	-- Client settings (each player's own HUD and sound): ClientVar in sh_config.lua, metadata on both realms (the
	-- server's menu spec can list them), the convar itself only on the client (TW.ClientCV).
	local cinfo = savedInfo
	for _, name in ipairs({ "hud", "hud_units", "hud_tactics", "hud_scores", "hud_feed", "hud_intel", "hud_scale", "hud_colorblind",
		"ambience", "radio", "chat_news" }) do
		check(cinfo and cinfo[name], "registry: tw_" .. name .. " is a ClientVar in sh_config.lua")
	end
	for _, f in ipairs({ "cl_hud", "cl_ambience" }) do
		local src = io.open(root .. "lua/tw/" .. f .. ".lua"):read("*a")
		local n = 0
		for _ in src:gmatch("CreateClientConVar%(") do n = n + 1 end
		check(n <= (f == "cl_hud" and 1 or 0), "registry: " .. f .. ".lua creates no setting of its own (" .. n .. "; tw_live_focus is internal state)")
	end
	-- tw_nav_source is checked: a typo used to match no source and silently forced the grid (the weakest graph).
	local nav, savedSrc, savedPrint, printed = TW.Nav, rawget(TW.CV, "NavSource"), print, 0
	local src = "navmeh"
	TW.CV.NavSource = { GetString = function() return src end }
	local savedLoud = rawget(TW.CV, "DebugPrint")
	TW.CV.DebugPrint = { GetBool = function() return true end }
	print = function() printed = printed + 1 end
	local a, b = nav.SourceSetting and nav.SourceSetting(), nav.SourceSetting and nav.SourceSetting()
	src = "ain"
	local c = nav.SourceSetting and nav.SourceSetting()
	print, TW.CV.NavSource, TW.CV.DebugPrint = savedPrint, savedSrc, savedLoud
	check(a == "auto" and b == "auto" and printed == 1 and c == "ain", "registry: an unknown tw_nav_source warns once and builds as auto; a known one is kept")
	-- Help text tells the truth (review P2-4): the ranges it states are the code's own limits.
	dofile(root .. "lua/tw/sv_infantry_aim.lua")
	local aim, fmt = TW.ATAim, string.format
	local lo, hi = aim.Cooldown(1, "quick", 1e9) * 0.85, aim.Cooldown(1, "patient", 1) * 1.15
	local cdHelp = TW.CVInfo.at_cooldown.Help
	check(cdHelp:find(fmt("%.1f-%.1fx", lo, hi), 1, true) ~= nil, fmt("registry: tw_at_cooldown help states the real cadence range %.1f-%.1fx", lo, hi))
	local atSrc = io.open(root .. "lua/tw/sv_infantry_at.lua"):read("*a")
	local nearF = tonumber(atSrc:match('Key = "near",[^}]-F = ([%d.]+)'))
	local rHelp = TW.CVInfo.at_range.Help
	check(nearF and rHelp:find(nearF .. "-1x", 1, true) and rHelp:find(aim.LIGHT_REACH .. "x", 1, true), "registry: tw_at_range help states the adaptive range and the light reach")
	local ex, baseSrc = TW.CVInfo.spawn_exclusion, io.open(root .. "lua/entities/tw_base/init.lua"):read("*a")
	local cMin, cMax = baseSrc:match("math%.Clamp%(cfg%.Exclusion, (%d+), (%d+)%)")
	check(tonumber(cMin) == ex.Min and tonumber(cMax) == ex.Max, "registry: a base config's exclusion is clamped to tw_spawn_exclusion's own range")
	for _, f in ipairs({ "sv_vnav", "sv_banter", "sv_debug", "sv_insert", "sv_foreign", "sh_factions" }) do
		local src = io.open(root .. "lua/tw/" .. f .. ".lua"):read("*a")
		check(not src:find("CreateConVar(", 1, true), "registry: " .. f .. ".lua creates no convar of its own")
	end
end
