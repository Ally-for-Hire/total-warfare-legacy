-- Field tips (sv_war.lua): a player on a side gets one tip at a time, in order, each once; every command a tip names
-- exists (a renamed command fails here, not in a player's chat).
return function(check, root)
	local war = PB.War
	check(type(war.TIPS) == "table" and #war.TIPS >= 6, "tips: a handful of field tips")
	check(war.Tip(1) == war.TIPS[1] and war.Tip(#war.TIPS + 1) == nil, "tips: one at a time, then none")
	local src = ""
	for _, f in ipairs({ "sv_insert.lua", "sv_fort.lua", "sv_escort.lua", "sv_strike.lua", "sv_infantry_cover.lua", "cl_ambience.lua" }) do
		local h = io.open(root .. "lua/pb/" .. f, "rb") src = src .. h:read("*a") h:close()
	end
	local ok, missing = true, nil
	for _, t in ipairs(war.TIPS) do
		for cmd in t:gmatch("(pb_[a-z_]+)") do
			if not src:find('"' .. cmd .. '"', 1, true) then ok, missing = false, cmd end
		end
	end
	check(ok, "tips: every command a tip names exists (" .. tostring(missing) .. ")")
end
