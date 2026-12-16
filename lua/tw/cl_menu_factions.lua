-- TW Command area, Factions (the faction builder)
-- A faction is a design every base of it fields: who it is, how it fights, what it may send. Changes go to the server's
-- faction files (sv_net.lua faction_*), which check and save them; vehicles are given from the Garage.
local K = TW.MenuKit
local LT, UI, Px, Btn, ButtonRow, Card, Entry, Combo, List, Selected, Refill, SelectKey, FindRow, Split = K.LT, K.UI, K.Px, K.Btn, K.ButtonRow, K.Card, K.Entry, K.Combo, K.List, K.Selected, K.Refill, K.SelectKey, K.FindRow, K.Split

local ROLES = { "line", "assault", "heavy", "armor", "support", "scout", "air", "static" }

local function BuildFactions(page, panels)
	page:Add("TWUI_Head"):Set(LT("Factions"), LT("Faction builder"), LT("Design a faction from any soldiers, creatures or spawn-menu NPCs: its look, doctrine, colour and roster. Bases of it field what it lists."))
	local fill, left = Split(page, LEFT, 320)

	local listCard = Card(left, "Factions")
	listCard.AutoTall = false
	listCard:Dock(FILL)
	local newRow = listCard:Add("DPanel")
	newRow:Dock(BOTTOM)
	newRow:SetTall(Px(30))
	newRow:DockMargin(0, Px(10), 0, 0)
	newRow:SetPaintBackground(false)
	local newId = Entry()
	newId:SetParent(newRow)
	newId:Dock(FILL)
	newId:SetPlaceholderText(LT("new faction id"))
	local make = Btn(newRow, "Make", function()
		local kind = TW.InfantryKinds and TW.InfantryKinds[1]
		TW.Cmd("faction_make", { id = newId:GetValue(), name = newId:GetValue(), look = kind and kind.Id or "" })
		page.Pending = (newId:GetValue():lower():gsub("[^a-z0-9_]", ""))
		newId:SetValue("")
	end, "primary")
	make:Dock(RIGHT)
	make:SetWide(Px(80))
	make:DockMargin(Px(8), 0, 0, 0)
	local items = List(listCard, { { "Faction" }, { "Doctrine", 80 }, { "Rows", 44 } })
	items:Dock(FILL)

	local right = UI.Scroll(fill)
	local idCard = Card(right, "Identity")
	local name = Entry()
	UI.Row(idCard, LT("Name"), nil, name, Px(300))
	local lookBox = Combo()
	for _, kind in ipairs(TW.InfantryKinds or {}) do lookBox:AddChoice(LT(kind.Label), kind.Id) end
	UI.Row(idCard, LT("Look"), LT("The soldiers or creatures its bases are"), lookBox, Px(300))
	local doctrineBox = Combo()
	for _, name in ipairs(TW.Doctrine and TW.Doctrine.List or {}) do doctrineBox:AddChoice(LT(TW.Doctrine.Profiles[name].Label), name) end -- sh_doctrine.lua
	doctrineBox:AddChoice(LT("Arsenal: read from the vehicles it fields"), "arsenal")
	UI.Row(idCard, LT("Doctrine"), LT("How its general fights"), doctrineBox, Px(300))
	local mixer = idCard:Add("DColorMixer")
	mixer:Dock(TOP)
	mixer:SetTall(Px(120))
	mixer:DockMargin(Px(8), Px(4), Px(8), Px(4))
	mixer:SetAlphaBar(false)
	mixer:SetPalette(false)
	local saveRow = ButtonRow(idCard, { { "Save faction", function()
		local id = Selected(items)
		if not id then return end
		local col = mixer:GetColor()
		TW.Cmd("faction_update", { id = id, name = name:GetValue(), look = select(2, lookBox:GetSelected()), doctrine = select(2, doctrineBox:GetSelected()),
			color = { r = col.r, g = col.g, b = col.b } })
	end, "primary" } })

	local rosterCard = Card(right, "Roster", "vehicles: Garage > Give to faction")
	local roster = List(rosterCard, { { "Unit" }, { "From", 90 }, { "Role", 70 } })
	roster:Dock(TOP)
	roster:SetTall(Px(170))
	local unitBox = Combo()
	UI.Row(rosterCard, LT("Unit"), LT("A soldier kind or any NPC in the spawn menu"), unitBox, Px(300))
	local roleBox = Combo()
	for _, role in ipairs(ROLES) do roleBox:AddChoice(LT(role), role) end
	roleBox:ChooseOptionID(1)
	UI.Row(rosterCard, LT("Role"), LT("What its general uses it for"), roleBox, Px(300))
	local openUnits = unitBox.OpenMenu
	unitBox.OpenMenu = function(box, ...) -- NPC packs can register after the menu is built: refill on every open
		box:Clear()
		for _, kind in ipairs(TW.InfantryKinds or {}) do box:AddChoice(LT(kind.Label), { "soldier", kind.Id }) end
		local npcs = list and list.Get and list.Get("NPC") or {}
		local keys = table.GetKeys(npcs)
		table.sort(keys)
		for _, key in ipairs(keys) do box:AddChoice((npcs[key].Name or key) .. "  (" .. (npcs[key].Category or "NPC") .. ")", { "spawnmenu", key }) end
		return openUnits(box, ...)
	end
	unitBox:SetValue(LT("Pick a unit..."))
	local rowButtons = ButtonRow(rosterCard, {
		{ "Add unit", function()
			local id, pick = Selected(items), select(2, unitBox:GetSelected())
			if id and pick then TW.Cmd("faction_row", { id = id, provider = pick[1], entry = pick[2], role = select(2, roleBox:GetSelected()) }) end
		end, "primary" },
		{ "Take out selected", function()
			local _, line = roster:GetSelectedLine()
			local id, row = Selected(items), line and line.TW_Row
			if id and row then TW.Cmd("faction_row", { id = id, provider = row.Provider, entry = row.Entry, remove = true }) end
		end },
	})

	local shown
	local function ChooseData(box, value)
		for i = 1, #box.Data do if box.Data[i] == value then box:ChooseOptionID(i) return end end
	end
	local function fillForm(faction)
		local fresh = shown ~= faction.Id
		shown = faction.Id
		idCard:SetTitle(LT("Identity"), faction.Name)
		if fresh then -- a state tick refreshes the roster, never what is being typed
			name:SetValue(faction.Name or "")
			ChooseData(lookBox, faction.Look)
			ChooseData(doctrineBox, faction.Doctrine)
			local col = faction.Color or {}
			mixer:SetColor(Color(col.r or 200, col.g or 200, col.b or 200))
		end
		Refill(roster, faction.Roster or {}, function(row) return row.Provider .. "	" .. row.Entry end, function(row) return { row.Entry, row.Provider, row.Role or "line" } end)
	end
	items.OnRowSelected = function(_, _, line) shown = nil fillForm(line.TW_Row) end

	panels.Factions = function(state)
		local factions = state.Factions or {}
		Refill(items, factions, function(faction) return faction.Id end, function(faction) return { faction.Name, faction.Doctrine or "standard", #(faction.Roster or {}) } end)
		if page.Pending and SelectKey(items, page.Pending) then page.Pending = nil end
		local current = shown and FindRow(factions, "Id", shown)
		if current then fillForm(current) elseif not shown and factions[1] then items:SelectFirstItem() end
		local edit = state.CanEdit == true
		for _, control in ipairs({ newId, make, name, lookBox, doctrineBox, mixer, saveRow, unitBox, roleBox, rowButtons }) do control:SetEnabled(edit) end
	end
end

K.Area(9, "factions", "Factions", BuildFactions, "Admin")
