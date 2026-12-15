-- Menu ranges from the registry (review P2-2, owner STATE 156): a settings slider spans its setting's own bounds
-- (sh_config.lua TW.CVInfo), so no slider is narrower than its setting (max_units was 0-64 for a 0-128 setting: a value
-- set from the console above 64 snapped back on the next drag) and none names a setting that does not exist. The
-- Settings area builds every row from the spec (cl_menu_spec.lua), so the bounds are checked there, row by row.
return function(check, root)
	local savedTW, savedCreate = TW, CreateConVar
	CreateConVar = function() return { GetBool = function() return true end } end
	TW = {}
	dofile(root .. "lua/tw/sh_config.lua")
	dofile(root .. "lua/tw/cl_menu_spec.lua")
	local spec, info, clientInfo = TW.MenuSpec, TW.CVInfo, TW.ClientCVInfo
	local n, own = 0, {}
	for _, page in ipairs(spec.Pages) do
		for _, row in ipairs(spec.Rows(page.Id)) do
			if row.Kind == "slider" then
				n = n + 1
				local real = (row.Realm == "server" and info or clientInfo)[row.Name]
				if not real or row.Min ~= real.Min or row.Max ~= real.Max then own[#own + 1] = row.Name end
			end
		end
	end
	TW, CreateConVar = savedTW, savedCreate
	check(n >= 30, "menu: the settings sliders were found (" .. n .. ")")
	check(#own == 0, "menu: no slider sets its own range; the registry's bounds apply (" .. table.concat(own, " ") .. ")")
	local fh = io.open(root .. "lua/tw/cl_menu_settings.lua", "rb")
	local src = fh:read("*a")
	fh:close()
	local calls, fromRow = 0, 0
	for args in src:gmatch("Slider%(([^)]*)%)") do
		calls = calls + 1
		if args == "row.Min, row.Max, row.Dec" then fromRow = fromRow + 1 end
	end
	check(calls >= 2 and calls == fromRow, "menu: every settings slider takes the row's own bounds (" .. fromRow .. " of " .. calls .. ")")
end
