-- The menu's Settings area (cl_menu_spec.lua, cl_menu_settings.lua) is built from the settings registry (sh_config.lua):
-- every server setting (TW.CVInfo) and every player setting (TW.ClientCVInfo) has exactly one row, on the page of its
-- group, in registry order, with a control that fits its value. A setting nobody labelled fails here, not in game.
return function(check, root)
	-- The real registry, loaded with convars mocked (as cv_registry_test does), stands in for the game's for this test.
	local savedTW, savedCreate = TW, CreateConVar
	CreateConVar = function() return { GetBool = function() return true end } end
	TW = {}
	dofile(root .. "lua/tw/sh_config.lua")
	local registry, clientRegistry = TW.CVInfo, TW.ClientCVInfo
	TW, CreateConVar = savedTW, savedCreate
	local saved = { Spec = TW.MenuSpec, Info = TW.CVInfo, Client = TW.ClientCVInfo }
	local function Restore() TW.MenuSpec, TW.CVInfo, TW.ClientCVInfo = saved.Spec, saved.Info, saved.Client end
	TW.MenuSpec, TW.CVInfo, TW.ClientCVInfo = nil, registry, clientRegistry
	local ok, err = pcall(dofile, root .. "lua/tw/cl_menu_spec.lua")
	local spec = TW.MenuSpec
	check(ok and spec and spec.Rows and spec.Missing, "menu spec: cl_menu_spec.lua loads headlessly (" .. tostring(err) .. ")")
	if not (ok and spec and spec.Rows and spec.Missing) then Restore() return end

	local missing = spec.Missing()
	check(#missing == 0, "menu spec: every registered setting has a label and a page (" .. table.concat(missing, " ") .. ")")
	local seen, twice, server, client = {}, {}, 0, 0
	for _, page in ipairs(spec.Pages) do
		local rows = spec.Rows(page.Id)
		check(#rows > 0, "menu spec: page " .. page.Id .. " has rows")
		local last = 0
		for _, row in ipairs(rows) do
			local key = row.Realm .. ":" .. row.Name
			if seen[key] then twice[#twice + 1] = key end
			seen[key] = true
			local rank = page.Id == "main" and spec.Order[row.Name] or row.Info.Order
			if rank < last then check(false, "menu spec: " .. page.Id .. " lists its rows in its order") end
			last = rank
		end
	end
	local main = {}
	for _, row in ipairs(spec.Rows("main")) do main[#main + 1] = row.Name end
	check(table.concat(main, " ") == "performance max_npcs max_units pace lethality player_role enabled war_rounds",
		"menu spec: the first page holds Performance, then the limits and the dials (" .. table.concat(main, " ") .. ")")
	for name in pairs(TW.CVInfo) do if seen["server:" .. name] then server = server + 1 end end
	for name in pairs(TW.ClientCVInfo) do if seen["client:" .. name] then client = client + 1 end end
	local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
	check(server == Count(TW.CVInfo) and client == Count(TW.ClientCVInfo) and #twice == 0,
		string.format("menu spec: every setting has one row (server %d of %d, client %d of %d, twice: %s)", server, Count(TW.CVInfo), client, Count(TW.ClientCVInfo), table.concat(twice, " ")))
	check(seen["client:radio"] and seen["server:foreign"] and seen["server:factions"], "menu spec: tw_radio, tw_foreign and tw_factions are in the menu")

	local function Row(name)
		for _, page in ipairs(spec.Pages) do for _, row in ipairs(spec.Rows(page.Id)) do if row.Name == name then return row end end end
	end
	local units, nav, factions, key, hud, scale = Row("max_units"), Row("nav_source"), Row("factions"), Row("spot_key"), Row("hud"), Row("hud_scale")
	check(Row("enabled").Kind == "toggle" and hud.Kind == "toggle", "menu spec: an on/off setting is a toggle")
	check(units.Kind == "slider" and units.Min == 0 and units.Max == 128 and units.Dec == 0, "menu spec: a bounded number is a slider over the registry's own bounds")
	check(scale.Kind == "slider" and scale.Dec == 2, "menu spec: a fractional slider keeps its decimals")
	check(nav.Kind == "choice" and #nav.Choices == 4, "menu spec: tw_nav_source offers its four sources")
	check(factions.Kind == "text", "menu spec: tw_factions is a text row (the server checks it)")
	check(key.Kind == "key", "menu spec: tw_spot_key is a key binder")
	check(units.Realm == "server" and hud.Realm == "client" and units.Title ~= "" and units.Help == TW.CVInfo.max_units.Help,
		"menu spec: a row knows its realm, its title and the registry's help")

	local hits = spec.Search("radio")
	check(#hits >= 1 and hits[1].Name == "radio", "menu spec: search finds a setting by its console name, ahead of ones that only mention it")
	local anti = spec.Search("tw_at_")
	check(#anti >= 10, "menu spec: search finds settings by their console name")
	check(#spec.Search("zzqqxx") == 0 and #spec.Search("") == 0, "menu spec: a search with no match, or nothing typed, finds nothing")

	TW.CVInfo.tw_test_unlabelled = { Group = "war", Order = 999, Default = 0 }
	local caught = spec.Missing()
	TW.CVInfo.tw_test_unlabelled = nil
	check(#caught == 1 and caught[1]:find("tw_test_unlabelled", 1, true), "menu spec: a new setting with no label is caught")

	local src = io.open(root .. "lua/tw/cl_menu_settings.lua", "rb")
	local text = src and src:read("*a") or ""
	if src then src:close() end
	local named = {}
	for _, info in ipairs({ registry, clientRegistry }) do
		for name in pairs(info) do
			if text:find('"tw_' .. name .. '"', 1, true) or text:find('"' .. name .. '"', 1, true) then named[#named + 1] = name end
		end
	end
	check(text:find("Spec = TW.MenuSpec", 1, true) and text:find("Spec.Rows(", 1, true) and text:find("Spec.Search(", 1, true) and #named == 0,
		"menu spec: the Settings area draws its rows from the spec and names no setting by hand (" .. table.concat(named, " ") .. ")")

	-- Settings that once lived outside the registry (their own CreateConVar) are rows now, with the kind their bounds give.
	local function Kind(name) local row = Row(name) return row and row.Kind end
	check(Kind("builder") == "toggle" and Kind("haul") == "toggle" and Kind("rival") == "toggle" and Kind("infantry_command") == "toggle",
		"menu spec: tw_builder, tw_haul, tw_rival and tw_infantry_command are on/off rows")
	check(Kind("vehicle_gen") == "slider" and Kind("arrive") == "slider" and Kind("reason") == "slider" and Kind("preload") == "toggle",
		"menu spec: tw_vehicle_gen, tw_arrive and tw_reason are number rows, tw_preload a toggle")
	check(Row("builder").Realm == "server" and Row("builder").Info.Apply == "new" and Row("haul").Info.Apply == "new",
		"menu spec: tw_builder and tw_haul say they apply to what is made next")
	check(seen["client:atlas_banner"] and seen["client:reason_tags"] and seen["client:rival_readout"], "menu spec: the player's own atlas, tag and Rival readout settings are rows")

	-- No shipped file creates a tw_ convar of its own: the registry does, so the menu and the server's setting check see it.
	-- Held out: tw_atlas shares its name with the client command that opens the atlas; tw_nemesis is switched by the Commanders area's own buttons; tw_frame_ms and tw_warmap_open are internal client values.
	local own = { tw_atlas = true, tw_nemesis = true, tw_frame_ms = true, tw_warmap_open = true }
	local stray = {}
	local loader = io.open(root .. "lua/autorun/tw_total_warfare.lua", "rb")
	local loaderText = loader:read("*a")
	loader:close()
	for name in loaderText:gmatch('[SCl][a-z]+%("([%w_]+%.lua)"%)') do
		local fh = io.open(root .. "lua/tw/" .. name, "rb")
		local body = fh and fh:read("*a") or ""
		if fh then fh:close() end
		if name ~= "sh_config.lua" then
			for convar in body:gmatch('Create%a*ConVar%(%s*"(tw_[%w_]+)"') do
				if not own[convar] then stray[#stray + 1] = name .. ":" .. convar end
			end
		end
	end
	check(#stray == 0, "menu spec: every tw_ setting is created by the registry (" .. table.concat(stray, " ") .. ")")

	-- Every player action the server takes through the menu channel has a button that sends it.
	local net = io.open(root .. "lua/tw/sv_net.lua", "rb")
	local netText = net:read("*a")
	net:close()
	local menuText = dofile(root .. "dev/tests/menu_source.lua")(root)
	local unreached = {}
	for name in netText:gmatch("\nCommands%.([%w_]+)%s*=") do
		if name ~= "cvar" and not menuText:find('TW.Cmd("' .. name .. '"', 1, true) then unreached[#unreached + 1] = name end
	end
	check(#unreached == 0, "menu spec: every server command has a menu control (" .. table.concat(unreached, " ") .. ")")
	Restore()
end
