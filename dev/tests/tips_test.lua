-- Field tips (sv_war.lua): a player on a side gets one tip at a time, in order, each once; every command a tip names
-- exists (a renamed command fails here, not in a player's chat).
return function(check, root)
	local war = TW.War
	check(type(war.TIPS) == "table" and #war.TIPS >= 6, "tips: a handful of field tips")
	check(war.Tip(1) == war.TIPS[1] and war.Tip(#war.TIPS + 1) == nil, "tips: one at a time, then none")
	local src, files = "", 0
	local list = io.popen('dir /b "' .. (root .. "lua/tw"):gsub("/", "\\") .. '\\*.lua" 2>nul')
	for f in list:lines() do
		local h = io.open(root .. "lua/tw/" .. f, "rb")
		if h then src, files = src .. h:read("*a"), files + 1 h:close() end
	end
	list:close()
	check(files > 20, "tips: every TW source is searched for the commands")
	local ok, missing = true, nil
	for _, t in ipairs(war.TIPS) do
		for cmd in t:gmatch("(tw_[a-z_]+)") do
			if not src:find('"' .. cmd .. '"', 1, true) then ok, missing = false, cmd end
		end
	end
	check(ok, "tips: every command a tip names exists (" .. tostring(missing) .. ")")
end
