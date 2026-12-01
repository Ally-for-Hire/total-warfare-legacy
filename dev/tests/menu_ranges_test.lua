-- Menu ranges from the registry (review P2-2, owner STATE 156): a Tuning slider spans its setting's own bounds
-- (sh_config.lua PB.CVInfo), so no slider is narrower than its setting (max_units was 0-64 for a 0-128 setting: a value
-- set from the console above 64 snapped back on the next drag) and none names a setting that does not exist.
return function(check, root)
	local src = io.open(root .. "lua/pb/cl_menu.lua"):read("*a")
	local info = PB.CVInfo or {}
	local n, own, unknown = 0, {}, {}
	for line in src:gmatch("[^\n]+") do
		local args = line:match("^\tServer%((%w+, \"[%w_]+\".*)%)%s*$")
		if args then
			n = n + 1
			local name = args:match("\"([%w_]+)\"")
			if not info[name] then unknown[#unknown + 1] = name end
			-- after card, name, title and hint: at most the decimals
			local tail = args:match("^%w+, \"[%w_]+\", \"[^\"]*\", [^,]+(.*)$") or ""
			local extra = 0
			for _ in tail:gmatch(",") do extra = extra + 1 end
			if extra > 1 then own[#own + 1] = name end
		end
	end
	check(n >= 15, "menu: the Tuning page's settings were found (" .. n .. ")")
	check(#own == 0, "menu: no slider sets its own range; the registry's bounds apply (" .. table.concat(own, " ") .. ")")
	check(#unknown == 0, "menu: every Tuning control names a real setting (" .. table.concat(unknown, " ") .. ")")
end
