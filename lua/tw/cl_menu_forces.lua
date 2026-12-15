-- TW Command area, Forces: bases: identity, doctrine, production, roster. Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Btn, ButtonRow, Card, Slider, Entry, Combo, Note, List, Selected, Refill, SelectKey, FindRow, ColorFromVec, Split = K.LT, K.UI, K.C, K.Px, K.Btn, K.ButtonRow, K.Card, K.Slider, K.Entry, K.Combo, K.Note, K.List, K.Selected, K.Refill, K.SelectKey, K.FindRow, K.ColorFromVec, K.Split

local function BuildForces(page, panels)
	page:Add("TWUI_Head"):Set(LT("Forces"), LT("Bases"), LT("Each base is a faction: its name, colour, doctrine, production and the vehicles it may field."))
	local fill, left = Split(page, LEFT, 360)

	local listCard = Card(left, "Factions")
	listCard.AutoTall = false
	listCard:Dock(FILL)
	local spawn = Btn(listCard, "Spawn a base where I'm aiming", function() TW.Cmd("base_spawn", {}) end, "primary")
	spawn:Dock(BOTTOM)
	spawn:DockMargin(0, Px(10), 0, 0)
	local items = List(listCard, { { "Faction" }, { "Units", 56 }, { "Regions", 60 }, { "K/L", 56 } })
	items:Dock(FILL)

	local right = UI.Scroll(fill)
	local idCard = Card(right, "Identity")
	local name = Entry()
	UI.Row(idCard, LT("Name"), nil, name, Px(300))
	local mixer = idCard:Add("DColorMixer")
	mixer:Dock(TOP)
	mixer:SetTall(Px(120))
	mixer:DockMargin(Px(8), Px(4), Px(8), Px(4))
	mixer:SetAlphaBar(false)
	mixer:SetPalette(false)

	local docCard = Card(right, "Doctrine")
	local limits = TW.BaseLimits -- the server's clamp (sv_netcheck.lua NC.CleanConfig)
	local alliance = Slider(limits.Alliance[1], limits.Alliance[2])
	UI.Row(docCard, LT("Alliance"), LT("0 fights everyone; bases with the same number are allies"), alliance, Px(300))
	local infBox = Combo()
	infBox:AddChoice(LT("Automatic (by base order)"), "")
	local kindIndex = { [""] = 1 } -- option id of each kind (sh_config.lua TW.InfantryKinds)
	for i, kind in ipairs(TW.InfantryKinds or {}) do
		infBox:AddChoice(LT(kind.Label), kind.Id)
		kindIndex[kind.Id] = i + 1
	end
	UI.Row(docCard, LT("Infantry"), LT("Who fights on foot for this base"), infBox, Px(300))

	local prodCard = Card(right, "Production")
	local maxUnits = Slider(limits.MaxUnits[1], limits.MaxUnits[2])
	UI.Row(prodCard, LT("Max vehicles alive"), nil, maxUnits, Px(300))
	local exclusion = Slider(limits.Exclusion[1], limits.Exclusion[2])
	UI.Row(prodCard, LT("Safe radius"), LT("No fighting inside it; enemies are kept out"), exclusion, Px(300))
	local income = Slider(limits.Income[1], limits.Income[2], 2)
	UI.Row(prodCard, LT("Income multiplier"), nil, income, Px(300))
	local active = vgui.Create("TWUI_Toggle")
	UI.Row(prodCard, LT("Active"), LT("Produces and commands vehicles"), active)
	local persist = vgui.Create("TWUI_Toggle")
	UI.Row(prodCard, LT("Persistent"), LT("Comes back after a map restart or cleanup"), persist)

	local rosterCard = Card(right, "Roster", "none ticked = every enabled vehicle")
	local roster = List(rosterCard, { { "Vehicle" }, { "Type", 80 }, { "Price", 60 } })
	roster:Dock(TOP)
	roster:SetTall(Px(170))
	roster:SetMultiSelect(true)
	-- Enable by pack: tick every vehicle of one ACF pack (or the custom files), alone or added to the ticks already
	-- there, so chosen packs can fight each other. Saved with Apply changes like any roster choice.
	local packBox = Combo()
	UI.Row(rosterCard, LT("Pack"), LT("Pick a pack, tick it, then Apply changes"), packBox, Px(300))
	local function TickPack(only)
		local _, pack = packBox:GetSelected()
		if not pack then return end
		if only then roster:ClearSelection() end
		for _, line in ipairs(roster:GetLines()) do
			if line.TW_Pack == pack then line:SetSelected(true) end
		end
	end
	local packRow = ButtonRow(rosterCard, {
		{ "Only this pack", function() TickPack(true) end },
		{ "Add this pack", function() TickPack(false) end },
		{ "Clear ticks", function() roster:ClearSelection() end },
	})
	local errorLabel = Note(rosterCard, "", C.Bad)

	local function readConfig()
		local pickedColor = mixer:GetColor()
		local selectedKeys = {}
		for _, line in ipairs(roster:GetSelected()) do selectedKeys[#selectedKeys + 1] = line.TW_Key end
		return {
			Name = name:GetValue(), Color = { x = pickedColor.r / 255, y = pickedColor.g / 255, z = pickedColor.b / 255 },
			Alliance = math.Round(alliance:GetValue()),
			MaxUnits = math.Round(maxUnits:GetValue()), Exclusion = exclusion:GetValue(), Income = income:GetValue(),
			Active = active:GetChecked(), Persistent = persist:GetChecked(), Roster = selectedKeys,
			Infantry = select(2, infBox:GetSelected()) or "",
		}
	end

	local actCard = Card(right, "Orders")
	local actRow = ButtonRow(actCard, {
		{ "Apply changes", function() local id = Selected(items) if id then TW.Cmd("base_update", { id = id, cfg = readConfig() }) end end, "primary" },
		{ "Fight for it", function() local id = Selected(items) if id then TW.Cmd("base_join", { id = id }) end end },
	})
	ButtonRow(actCard, {
		{ "Leave my side", function() TW.Cmd("base_join", { id = "" }) end },
		{ "Teleport there", function() local id = Selected(items) if id then TW.Cmd("base_goto", { id = id }) end end },
	})
	local dangerCard = Card(right, "Danger zone", nil, C.Bad)
	local danger = ButtonRow(dangerCard, {
		{ "Despawn its vehicles", function() local id = Selected(items) if id then TW.Cmd("base_clear_units", { id = id }) end end, "danger" },
		{ "Delete base", function()
			local id = Selected(items)
			if id then Derma_Query(LT("Delete this base and its vehicles?"), "TW", LT("Delete"), function() TW.Cmd("base_remove", { id = id }) end, LT("Cancel")) end
		end, "danger" },
	})

	local shown
	local function fillForm(base, state)
		shown = base.ID
		name:SetValue(base.Name or "")
		mixer:SetColor(ColorFromVec(base.Color))
		alliance:SetValue(base.Alliance or 0)
		maxUnits:SetValue(base.MaxUnits or 6)
		exclusion:SetValue(base.Exclusion or 2500)
		income:SetValue(base.Income or 1)
		active:SetChecked(base.Active == true)
		persist:SetChecked(base.Persistent == true)
		infBox:ChooseOptionID(kindIndex[base.Infantry or ""] or 1)
		local allowed = {}
		for _, id in ipairs(base.Roster or {}) do allowed[id] = true end
		roster:Clear()
		local packCounts = {}
		for _, vehicle in ipairs(state.Vehicles or {}) do
			local line = roster:AddLine(vehicle.Name, vehicle.Type or "?", vehicle.Price)
			for _, label in pairs(line.Columns or {}) do label:SetFont("TWUI.Small") end
			line.TW_Key = vehicle.ID
			line.TW_Pack = vehicle.Bundled and (vehicle.Pack or "?") or LT("Custom files")
			packCounts[line.TW_Pack] = (packCounts[line.TW_Pack] or 0) + 1
			if allowed[vehicle.ID] then line:SetSelected(true) end
		end
		local packNames = table.GetKeys(packCounts)
		table.sort(packNames)
		packBox:Clear()
		for _, pack in ipairs(packNames) do packBox:AddChoice(pack .. " (" .. packCounts[pack] .. ")", pack) end
		if packNames[1] then packBox:ChooseOptionID(1) end
		errorLabel:SetText(base.LastError and LT("Last spawn error: %s", base.LastError) or "")
		idCard:SetTitle(LT("Identity"), base.Name)
	end
	items.OnRowSelected = function(_, _, line) if TW.MenuState then fillForm(line.TW_Row, TW.MenuState) end end

	page.Focus = function(id) page.Pending = id if SelectKey(items, id) then page.Pending = nil end end

	panels.Forces = function(state)
		Refill(items, state.Bases or {}, function(base) return base.ID end, function(base)
			local mark = (state.MyFaction == base.ID) and ("  · " .. LT("you")) or ""
			return { (base.Name or "?") .. mark, (base.Units or 0) .. "/" .. (base.MaxUnits or 0), base.RegionsHeld or 0,
				(base.Stats and base.Stats.Kills or 0) .. "/" .. (base.Stats and base.Stats.Lost or 0) }
		end)
		if page.Pending and SelectKey(items, page.Pending) then
			page.Pending = nil
		elseif not shown and state.Bases and state.Bases[1] then
			items:SelectFirstItem()
		elseif shown and not FindRow(state.Bases, "ID", shown) then
			shown = nil
		end
		local edit = state.CanEdit == true
		for _, control in ipairs({ name, mixer, alliance, infBox, maxUnits, exclusion, income, active, persist, actRow, danger, roster, packBox, packRow }) do control:SetEnabled(edit) end
		spawn:SetEnabled(edit)
	end
end

K.Area(8, "forces", "Armies", BuildForces, "Admin")
