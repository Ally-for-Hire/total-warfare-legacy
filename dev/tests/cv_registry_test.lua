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
	for _, f in ipairs({ "sv_governor", "sv_vnav", "sv_banter", "sv_debug", "sv_insert" }) do
		local src = io.open(root .. "lua/pb/" .. f .. ".lua"):read("*a")
		check(not src:find("CreateConVar(", 1, true), "registry: " .. f .. ".lua creates no convar of its own")
	end
end
