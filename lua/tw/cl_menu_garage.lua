-- TW Command area, Garage: the vehicle library. Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, Px, Btn, ButtonRow, Card, List, Selected, Refill, FindRow = K.LT, K.UI, K.Px, K.Btn, K.ButtonRow, K.Card, K.List, K.Selected, K.Refill, K.FindRow

local function BuildGarage(page, panels, frame)
	page:Add("TWUI_Head"):Set(LT("Garage"), LT("Vehicle library"), LT("ACF-3's bundled public vehicles, typed by ACF's own metadata. Test spawn measures live cost, mass, gun and power."))

	local bar = Card(page, "Workshop")
	bar:Dock(BOTTOM)
	bar:DockMargin(0, Px(12), 0, 0)
	local listCard = Card(page, "Library")
	listCard.AutoTall = false
	listCard:Dock(FILL)
	local items = List(listCard, { { "Name" }, { "Type", 90 }, { "Mobility", 70 }, { "Pack / author", 170 }, { "Price", 56 }, { "ACF cost", 70 },
		{ "Mass t", 62 }, { "Gun mm", 62 }, { "kW/t", 52 }, { "Crew", 48 }, { "Status", 190 } })
	items:Dock(FILL)

	local function selectedId() return Selected(items) end
	ButtonRow(bar, {
		{ "Test spawn + profile", function() local id = selectedId() if id then TW.Cmd("veh_test", { id = id }) end end, "primary" },
		{ "Enable / disable", function()
			local id = selectedId()
			local vehicleRow = id and FindRow(TW.MenuState.Vehicles, "ID", id)
			if vehicleRow then TW.Cmd("veh_update", { id = id, enabled = not vehicleRow.Enabled }) end
		end },
		{ "Retry (clear error)", function() local id = selectedId() if id then TW.Cmd("veh_update", { id = id, clearError = true }) end end },
		{ "Rename...", function()
			local id = selectedId()
			if id then Derma_StringRequest("TW", LT("New name"), "", function(typeName) TW.Cmd("veh_update", { id = id, name = typeName }) end) end
		end },
	})
	local tools = bar:Add("DPanel")
	tools:Dock(TOP)
	tools:SetTall(Px(36))
	tools:DockMargin(0, Px(4), 0, Px(4))
	tools:SetPaintBackground(false)
	local roleBox = tools:Add("DComboBox")
	roleBox:SetFont("TWUI.Body")
	roleBox:Dock(LEFT)
	roleBox:SetWide(Px(230))
	roleBox:SetValue(LT("Override type..."))
	roleBox:AddChoice(LT("ACF metadata type (default)"), "auto")
	for _, typeName in ipairs(TW.TypeOrder or {}) do roleBox:AddChoice(typeName .. " - " .. TW.Types[typeName].Label, typeName) end
	roleBox.OnSelect = function(_, _, _, role) local id = selectedId() if id then TW.Cmd("veh_update", { id = id, role = role }) end end
	-- Give the selected vehicle to a faction (or take it back): the faction then buys it even when it is switched off here.
	local factionBox = tools:Add("DComboBox")
	factionBox:SetFont("TWUI.Body")
	factionBox:Dock(LEFT)
	factionBox:SetWide(Px(200))
	factionBox:DockMargin(Px(8), 0, 0, 0)
	factionBox:SetValue(LT("Give to faction..."))
	local openFactions = factionBox.OpenMenu
	factionBox.OpenMenu = function(box, ...) -- the faction list can change (faction files): refill on every open
		box:Clear()
		for _, faction in ipairs(TW.MenuState.Factions or {}) do box:AddChoice(faction.Name, faction.Id) end
		box:SetValue(LT("Give to faction..."))
		return openFactions(box, ...)
	end
	factionBox.OnSelect = function(box, _, _, factionId)
		local id = selectedId()
		if id then TW.Cmd("veh_faction", { id = id, faction = factionId }) end
		box:SetValue(LT("Give to faction..."))
	end
	local cost = tools:Add("DNumberWang")
	cost:SetFont("TWUI.Body")
	cost:Dock(LEFT)
	cost:SetWide(Px(80))
	cost:SetMinMax(0, 5000)
	cost:DockMargin(Px(8), 0, 0, 0)
	local setPrice = Btn(tools, "Set price (0 = auto)", function() local id = selectedId() if id then TW.Cmd("veh_update", { id = id, cost = cost:GetValue() }) end end)
	setPrice:Dock(LEFT)
	setPrice:SetWide(Px(190))
	setPrice:DockMargin(Px(8), 0, 0, 0)
	local remove = Btn(tools, "Remove", function() local id = selectedId() if id then TW.Cmd("veh_remove", { id = id }) end end, "danger")
	remove:Dock(RIGHT)
	remove:SetWide(Px(120))
	local addFile = Btn(tools, "Add dupe file...", function() TW.Cmd("veh_files", {}) end)
	addFile:Dock(RIGHT)
	addFile:SetWide(Px(170))
	addFile:DockMargin(0, 0, Px(8), 0)
	local reseed = Btn(tools, "Reload ACF vehicles", function() TW.Cmd("veh_reseed", {}) end)
	reseed:Dock(RIGHT)
	reseed:SetWide(Px(190))
	reseed:DockMargin(0, 0, Px(8), 0)

	panels.Garage = function(state)
		Refill(items, state.Vehicles or {}, function(vehicle) return vehicle.ID end, function(vehicle)
			local typeValue = (vehicle.Type or "?") .. ((vehicle.Role and vehicle.Role ~= "auto") and (" (" .. LT("override") .. ")") or "")
			local status = vehicle.Error and vehicle.Error or (vehicle.Enabled and (vehicle.Profiled and LT("ready") or LT("ready - not profiled yet")) or LT("disabled"))
			local pack = vehicle.Bundled and ((vehicle.Pack or "?") .. (vehicle.Author and (" / " .. vehicle.Author) or "")) or vehicle.EnlistedBy and LT("enlisted by %s", vehicle.EnlistedBy) or LT("custom file")
			if vehicle.Kills or vehicle.Losses then status = status .. "  " .. LT("%d kills, %d lost", vehicle.Kills or 0, vehicle.Losses or 0) end
			if vehicle.Factions then status = status .. "  " .. LT("fielded by %s", vehicle.Factions) end
			return { vehicle.Name or vehicle.ID, typeValue, vehicle.Mobility or "-", pack, vehicle.Price or "", vehicle.Cost and math.Round(vehicle.Cost) or "-", vehicle.Mass and math.Round(vehicle.Mass / 1000, 1) or "-",
				vehicle.Caliber and math.Round(vehicle.Caliber) or "-", vehicle.PW and math.Round(vehicle.PW, 1) or "-", vehicle.Crew or "-", status }
		end)
		listCard:SetTitle(LT("Library"), LT("%d vehicles", #(state.Vehicles or {})))
		bar:SetEnabled(state.CanEdit == true)
	end

	frame.OnFiles = function(_, files)
		local frame = vgui.Create("DFrame")
		frame:SetSkin("TWLux")
		frame:SetTitle(LT("Add vehicle - server dupe files"))
		frame:SetSize(Px(560), Px(480))
		frame:Center()
		frame:MakePopup()
		local search = frame:Add("DTextEntry")
		search:SetFont("TWUI.Body")
		search:Dock(TOP)
		search:SetTall(Px(30))
		search:SetPlaceholderText(LT("Filter..."))
		local fileList = frame:Add("DListView")
		fileList:Dock(FILL)
		fileList:DockMargin(0, Px(6), 0, Px(6))
		fileList:AddColumn(UI.Upper(LT("File")))
		local function fillList()
			fileList:Clear()
			local query = string.lower(search:GetValue())
			for _, path in ipairs(files) do
				if query == "" or string.find(string.lower(path), query, 1, true) then fileList:AddLine(path) end
			end
		end
		search.OnChange = fillList
		fillList()
		local addButton = Btn(frame, "Add selected to library", function()
			local _, line = fileList:GetSelectedLine()
			if line then TW.Cmd("veh_add", { path = line:GetColumnText(1) }) frame:Close() end
		end, "primary")
		addButton:Dock(BOTTOM)
		fileList.DoDoubleClick = function(_, _, line) TW.Cmd("veh_add", { path = line:GetColumnText(1) }) frame:Close() end
	end
end

K.Area(4, "garage", "Armory", BuildGarage, "Play")
