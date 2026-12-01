-- TW Command: the TW menu. An instrument-panel frame (cl_style.lua) with a navigation rail of six areas:
--   Command      the war on one screen: start or join with one button, alerts with a fix each, the sides
--   Forces       bases: identity, doctrine, production, roster
--   Garage       the vehicle library
--   Battlefield  the war map: the war from above, territory and regions on it (cl_warmap.lua)
--   Tuning       every setting, in labelled cards (server rules, performance shortcuts, your HUD and sound)
--   Systems      health and cost read-outs
-- Opened from the context menu (hold C: the TW Command icon; right-click a TW base to open it there), the
-- console (tw_menu [area]) or Spawnmenu > Utilities > TW. Nothing behind the Command area is ever required.

TW.MenuState = TW.MenuState or {}
-- Every visible menu string goes through LT (translated by its English text; the helpers below do it for their labels).
local function LT(text, ...) return TW.LT and TW.LT(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end

--- Sends a command. Payloads over the server's limit are refused here rather than sent to be dropped.
function TW.Cmd(name, args)
	local data = util.Compress(util.TableToJSON(args or {}))
	if not data or #data > 8000 or #name > 24 then return false end
	net.Start(TW.Net.Cmd)
	net.WriteString(name)
	net.WriteUInt(#data, 16)
	net.WriteData(data, #data)
	net.SendToServer()
	return true
end

local Menu -- the open frame, if any

--- The server sends only the sections that changed (Live, Bases, Regions, Vehicles, Mine). Merge them into one state and
--- lift the fields of Live and Mine to the top so panels read S.CanEdit, S.Nav, S.Problems directly.
local function Merge(sections)
	local state = TW.MenuState
	for key, value in pairs(sections) do state[key] = value end
	for _, section in ipairs({ "Live", "Mine" }) do
		if sections[section] and istable(sections[section]) then
			for key, value in pairs(sections[section]) do state[key] = value end
		end
	end
	state.Nav, state.Perf = state.Nav or {}, state.Perf or {}
	return state
end

net.Receive(TW.Net.State, function()
	local kind = net.ReadString()
	local size = net.ReadUInt(32)
	if size == 0 or size > 60000 then return end
	local json = util.Decompress(net.ReadData(size) or "")
	local payload = json and util.JSONToTable(json)
	if not istable(payload) then return end
	if kind == "state" then
		local state = Merge(payload)
		if IsValid(Menu) then Menu:OnState(state) end
	elseif kind == "files" and IsValid(Menu) then
		Menu:OnFiles(payload)
	end
end)

-- Building blocks ------------------------------------------------------------------------------------------------

local UI = TW.UI
local C, Px = UI.C, UI.Px

local function Btn(parent, text, onClick, kind)
	local button = parent:Add("TWUI_Button")
	button:SetText(UI.Upper(LT(text)))
	button:SetKind(kind or "ghost")
	button.DoClick = onClick
	return button
end

--- Buttons side by side in one row, sharing its width. Defs: { { text, fn, kind }, ... }. Returns the row and buttons.
local function ButtonRow(parent, defs)
	local row = parent:Add("DPanel")
	row:Dock(TOP)
	row:SetTall(Px(36))
	row:DockMargin(0, Px(4), 0, Px(4))
	row:SetPaintBackground(false)
	local buttons = {}
	for i, def in ipairs(defs) do
		local button = Btn(row, def[1], def[2], def[3])
		button:Dock(LEFT)
		button:DockMargin(i > 1 and Px(8) or 0, 0, 0, 0)
		buttons[i] = button
	end
	row.PerformLayout = function(_, width)
		local count = 0
		for _, button in ipairs(buttons) do if button:IsVisible() then count = count + 1 end end
		if count == 0 then return end
		local eachWidth = math.floor((width - Px(8) * (count - 1)) / count)
		for _, button in ipairs(buttons) do button:SetWide(eachWidth) end
	end
	return row, buttons
end

local function Card(parent, title, note, accent)
	local card = parent:Add("TWUI_Card")
	card:SetTitle(LT(title), note and LT(note) or nil)
	if accent then card:SetAccent(accent) end
	return card
end

local function Slider(min, max, decimals)
	local slider = vgui.Create("DNumSlider")
	slider:SetMinMax(min, max)
	slider:SetDecimals(decimals or 0)
	slider:SetTall(Px(30))
	slider.Label:SetVisible(false)
	slider.TextArea:SetFont("TWUI.Body")
	slider.TextArea:SetWide(Px(64))
	return slider
end

local SENT_HOLD = 1 -- s a control keeps the player's own value after a change, while it travels to the server and back
--- Shows a setting's current value (Cv) on its control (Bound = { Ctl, Slider, Until }) unless the player is dragging it
--- or changed it before Until; a refresh never sends the value back (TW_Sync tells the slider's OnValueChanged).
function TW.MenuSync(bound, convar, now)
	if not convar or now < (bound.Until or 0) then return end
	local control = bound.Ctl
	if bound.Slider then
		if control:IsEditing() == true then return end
		local current, target = tonumber(control:GetValue()), convar:GetFloat()
		if current and target and math.abs(current - target) > 1e-4 then
			control.TW_Sync = true
			control:SetValue(target)
			control.TW_Sync = nil
		end
	elseif control:GetChecked() ~= convar:GetBool() then
		control:SetChecked(convar:GetBool())
	end
end

local function Entry()
	local entry = vgui.Create("DTextEntry")
	entry:SetFont("TWUI.Body")
	entry:SetTall(Px(30))
	return entry
end

local function Combo()
	local combo = vgui.Create("DComboBox")
	combo:SetFont("TWUI.Body")
	combo:SetTall(Px(30))
	return combo
end

local function Note(parent, text, textColor)
	local label = parent:Add("DLabel")
	label:SetFont("TWUI.Small")
	label:SetTextColor(textColor or C.Dim)
	label:SetText(text)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)
	label:Dock(TOP)
	label:DockMargin(Px(8), Px(2), Px(8), Px(8))
	return label
end

local function List(parent, cols)
	local listView = parent:Add("DListView")
	listView:SetMultiSelect(false)
	listView:SetHeaderHeight(Px(28))
	listView:SetDataHeight(Px(26))
	for _, spec in ipairs(cols) do
		local column = listView:AddColumn(UI.Upper(LT(spec[1])))
		column.Header:SetFont("TWUI.Caps")
		if spec[2] then column:SetFixedWidth(Px(spec[2])) end
	end
	return listView
end

local function Selected(items)
	local _, line = items:GetSelectedLine()
	return line and line.TW_Key
end

-- Fills a DListView in TW's fonts, keeping the selected key selected. A state tick whose keys and cells are the same
-- as the last fill rebuilds nothing (no rows swapped under the cursor): each line only gets its fresh row.
local function Refill(items, rows, keyOf, cols)
	local cells, sig = {}, {}
	for i, row in ipairs(rows) do
		local rowCells = cols(row)
		cells[i] = rowCells
		local sigBase = #sig
		sig[sigBase + 1] = tostring(keyOf(row))
		for j = 1, #rowCells do sig[sigBase + 1 + j] = tostring(rowCells[j]) end
		sig[#sig + 1] = "\n"
	end
	sig = table.concat(sig, "\t")
	local lines = items.TW_Lines
	if items.TW_Sig == sig and lines then
		for i, row in ipairs(rows) do lines[i].TW_Row = row end
		return
	end
	lines = {}
	items.TW_Sig, items.TW_Lines = sig, lines
	local keepKey = Selected(items)
	local scroll = items.VBar and items.VBar:GetScroll() or 0
	items:Clear()
	for i, row in ipairs(rows) do
		local line = items:AddLine(unpack(cells[i]))
		for _, label in pairs(line.Columns or {}) do label:SetFont("TWUI.Small") end
		line.TW_Key = keyOf(row)
		line.TW_Row = row
		lines[i] = line
		if line.TW_Key == keepKey then line:SetSelected(true) end
	end
	if items.VBar then items.VBar:SetScroll(scroll) end
end
TW.MenuRefill = Refill

--- Selects the line whose key is Key; true when found.
local function SelectKey(items, key)
	for _, line in ipairs(items:GetLines() or {}) do
		if line.TW_Key == key then items:SelectItem(line) return true end
	end
	return false
end

local function FindRow(rows, field, key)
	for _, row in ipairs(rows or {}) do if row[field] == key then return row end end
end

--- Server colours arrive as { x, y, z } in 0..1 (JSON has no Vector type).
local function ColorFromVec(vec)
	if istable(vec) or isvector(vec) then
		local red, green, blue = tonumber(vec.x), tonumber(vec.y), tonumber(vec.z)
		if red and green and blue then return Color(math.Clamp(red, 0, 1) * 255, math.Clamp(green, 0, 1) * 255, math.Clamp(blue, 0, 1) * 255) end
	end
	return Color(255, 255, 255)
end

local function Say(text, chatColor)
	chat.AddText(chatColor or C.Accent, "[TW] ", color_white, text)
end

--- "Red Lions", "Red Lions vs Blue Wolves", "A, B and C" for the headline.
local function NameList(bases)
	local names = {}
	for _, base in ipairs(bases) do names[#names + 1] = base.Name or "?" end
	if #names <= 2 then return table.concat(names, " vs ") end
	return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

local function SevColor(severity) return (severity or 1) >= 3 and C.Bad or ((severity or 1) == 2 and C.Warn or C.Accent) end

-- Two columns: a fixed-width side (Wide, docked Side) and the rest. Returns fill, side.
local function Split(parent, side, wide)
	local sidePanel = parent:Add("DPanel")
	sidePanel:Dock(side)
	sidePanel:SetWide(Px(wide))
	sidePanel:DockMargin(side == RIGHT and Px(18) or 0, 0, side == LEFT and Px(18) or 0, 0)
	sidePanel:SetPaintBackground(false)
	local fillPanel = parent:Add("DPanel")
	fillPanel:Dock(FILL)
	fillPanel:SetPaintBackground(false)
	return fillPanel, sidePanel
end

-- Command ----------------------------------------------------------------------------------------------------------

local function BuildCommand(page, panels)
	local head = page:Add("TWUI_Head")
	head:Set(LT("Command"), LT("Checking on the war..."), "")

	-- The one big button. What it does depends on the state; the player never chooses between buttons.
	local goButton = Btn(page, "", function(button) if button.Action then button.Action() end end, "primary")
	goButton:Dock(TOP)
	goButton:SetTall(Px(58))
	goButton:SetFont("TWUI.H1")
	goButton:DockMargin(0, 0, 0, Px(16))

	local fill, side = Split(page, RIGHT, 390)
	local sides = Card(UI.Scroll(fill), "Sides")

	local alerts = Card(side, "Alerts")
	local controls = Card(side, "War controls")
	ButtonRow(controls, {
		{ "Start a battle", function() TW.Cmd("war_start", { sides = 2, battle = true }) end },
	})
	local _, warBtns = ButtonRow(controls, {
		{ "Add another side", function() TW.Cmd("war_start", { add = true }) end },
		{ "End the war", function()
			Derma_Query(LT("End the war? The armies it placed and all their vehicles are removed; bases you placed yourself stay."), "TW", LT("End the war"), function() TW.Cmd("war_end", {}) end, LT("Keep it"))
		end, "danger" },
	})
	local hud = vgui.Create("TWUI_Toggle")
	hud:SetConVar("tw_hud")
	UI.Row(controls, LT("War HUD"), LT("Regions, vehicles, scores and the radio on screen"), hud)
	-- The war across maps (sv_campaign.lua): the day and every side's record and rank, best first.
	local camp = Card(side, "Campaign")
	local campText = camp:Add("DLabel")
	campText:Dock(TOP)
	campText:SetFont("TWUI.Body")
	campText:SetTextColor(C.Dim)
	campText:SetWrap(true)
	campText:SetAutoStretchVertical(true)

	local probSig, sideSig, sideRows = nil, nil, {}

	local function RebuildAlerts(items)
		local sig = {}
		for _, problem in ipairs(items) do sig[#sig + 1] = tostring(problem.Id) .. "|" .. tostring(problem.Text) .. "|" .. tostring(problem.Sev) .. "|" .. tostring(problem.FixLabel) end
		sig = table.concat(sig, "\n")
		if sig == probSig then return end
		probSig = sig
		for _, child in ipairs(alerts:GetChildren()) do child:Remove() end
		alerts:SetTitle(LT("Alerts"), #items > 0 and tostring(#items) or nil)
		if #items == 0 then
			local clearRow = alerts:Add("DPanel")
			clearRow:Dock(TOP)
			clearRow:SetTall(Px(44))
			clearRow.Paint = function(_, width, height)
				UI.Glow(0, 0, width, height, C.Good, 30)
				UI.Rect(0, 0, Px(4), height, C.Good)
				UI.Text(UI.Upper(LT("All clear")), "TWUI.Big", Px(16), height / 2, C.Good, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				return true
			end
		end
		for i, problem in ipairs(items) do
			if i > 6 then break end
			local sevColor = SevColor(problem.Sev)
			-- Server-built text is translated by the row's id ("tw.problem.<id>", "tw.fix.<fix>", "tw.link.<id>"), else
			-- shown as the server sent it (rows with live numbers in their id keep the English).
			local text = tostring(problem.Text or "")
			if problem.Id and TW.L then
				local base = problem.AskAdmin and text:gsub(" Ask an admin to fix it%.$", "") or text
				local translated = TW.L("problem." .. tostring(problem.Id), base)
				if translated ~= base then text = translated .. (problem.AskAdmin and (" " .. LT("Ask an admin to fix it.")) or "") end
			end
			local row = alerts:Add("DPanel")
			row:Dock(TOP)
			row:DockMargin(0, 0, 0, Px(6))
			row:DockPadding(Px(14), Px(8), Px(10), Px(8))
			row.Paint = function(_, width, height)
				UI.Rect(0, 0, width, height, C.Raised)
				UI.Glow(0, 0, width * 0.6, height, sevColor, 26)
				UI.Rect(0, 0, Px(4), height, sevColor)
				return true
			end
			-- A fix button, or a link to copy when the fix is installing something. Informational rows have neither.
			local actionButton
			if problem.Fix and problem.Id then
				actionButton = Btn(row, TW.L and TW.L("fix." .. tostring(problem.Fix), problem.FixLabel or "Fix it") or (problem.FixLabel or "Fix it"), function() TW.Cmd("fix", { id = problem.Id }) end, "primary")
			elseif isstring(problem.Link) then
				actionButton = Btn(row, TW.L and TW.L("link." .. tostring(problem.Id), problem.LinkLabel or LT("Copy link")) or (problem.LinkLabel or "Copy link"), function()
					SetClipboardText(problem.Link)
					Say(LT("Link copied. Paste it into your web browser."))
				end)
			end
			local label = row:Add("DLabel")
			label:SetFont("TWUI.Small")
			label:SetTextColor(C.Text)
			label:SetText(text)
			label:SetWrap(true)
			label:SetAutoStretchVertical(true)
			label:Dock(TOP)
			label:SetTooltip(text)
			if actionButton then
				actionButton:Dock(TOP)
				actionButton:SetTall(Px(28))
				actionButton:DockMargin(0, Px(6), 0, 0)
			end
			row.PerformLayout = function(panel)
				local _, top, _, bottom = panel:GetDockPadding()
				local need = top + bottom + label:GetTall() + (actionButton and actionButton:GetTall() + Px(6) or 0)
				if panel:GetTall() ~= need then panel:SetTall(need) end
			end
		end
		alerts:InvalidateLayout()
	end

	local function RebuildSides(bases, mine)
		local sig = {}
		for _, base in ipairs(bases) do sig[#sig + 1] = tostring(base.ID) end
		sig = table.concat(sig, ",") .. "|" .. tostring(mine)
		if sig ~= sideSig then
			sideSig = sig
			for _, child in ipairs(sides:GetChildren()) do child:Remove() end
			sideRows = {}
			if #bases == 0 then Note(sides, LT("No sides yet. The big button above sets up a war for you.")) end
			for _, base in ipairs(bases) do
				local row = sides:Add("DPanel")
				row:Dock(TOP)
				row:SetTall(Px(78))
				row:DockMargin(0, 0, 0, Px(8))
				local rowData = { Name = "", Col = C.Accent, Stats = "", Frac = 0, Anim = 0, Mine = mine == base.ID }
				row.D = rowData
				row.Paint = function(panel, width, height)
					local hot = panel:IsHovered() or panel:IsChildHovered()
					UI.Rect(0, 0, width, height, C.Raised)
					UI.Glow(0, 0, width * 0.55, height, rowData.Col, hot and 60 or 32)
					UI.Rect(0, 0, Px(6), height, rowData.Col)
					local titleWidth = UI.Text(rowData.Name, "TWUI.Big", Px(22), Px(12), C.Bright)
					if rowData.Mine then UI.Text(rowData.MineText, "TWUI.Caps", Px(32) + titleWidth, Px(17), C.Accent) end
					UI.Text(rowData.Stats, "TWUI.Small", Px(22), Px(40), C.Dim)
					rowData.Anim = UI.Ease(rowData.Anim, rowData.Frac, 6)
					UI.Rect(Px(22), height - Px(13), Px(240), Px(3), C.Line)
					UI.Rect(Px(22), height - Px(13), Px(240) * rowData.Anim, Px(3), rowData.Col)
					return true
				end
				local id = base.ID
				local join = Btn(row, rowData.Mine and "Leave this side" or "Fight for this side", function() TW.Cmd("base_join", { id = rowData.Mine and "" or id }) end, rowData.Mine and "ghost" or "primary")
				join:Dock(RIGHT)
				join:SetWide(Px(200))
				join:DockMargin(0, Px(21), Px(16), Px(21))
				sideRows[id] = rowData
			end
			sides:InvalidateLayout()
		end
		for _, base in ipairs(bases) do
			local rowData = sideRows[base.ID]
			if rowData then
				rowData.Col = ColorFromVec(base.Color)
				rowData.Name = UI.Upper(base.Name or "?")
				rowData.MineText = UI.Upper(LT("Your side"))
				local units, capacity = base.Units or 0, base.CapNow or base.Units or 0
				rowData.Frac = capacity > 0 and units / capacity or 0
				rowData.Stats = LT("%d of %d vehicles   ·   supply %d   ·   %d regions   ·   %d kills, %d lost", units, capacity, base.Points or 0, base.RegionsHeld or 0,
					base.Stats and base.Stats.Kills or 0, base.Stats and base.Stats.Lost or 0) .. (base.DiffNote and ("   ·   " .. base.DiffNote) or "") .. (base.Arsenal and ("   ·   " .. base.Arsenal) or "")
			end
		end
	end

	panels.Command = function(state)
		local bases, edit = state.Bases or {}, state.CanEdit == true
		local mine = state.MyFaction
		if mine == "" then mine = nil end
		local myBase = mine and FindRow(bases, "ID", mine)
		if mine and not myBase then mine = nil end

		-- Headline and sub line: say what is happening in a sentence, and what happens to me.
		local title, sub
		if #bases == 0 then
			title = LT("No war yet")
			sub = edit and LT("Press the button and TW picks the ground, the names and the colours for you.") or LT("An admin needs to start the war. You can watch from here as soon as one is running.")
		elseif #bases == 1 then
			title = LT("%s has no enemy", NameList(bases))
			sub = edit and LT("Add another side and the fighting starts.") or LT("An admin needs to add an enemy.")
		else
			title = NameList(bases)
			if myBase then
				sub = LT("You are fighting for %s. Its units will not shoot you.", myBase.Name)
			else
				sub = LT("You are on nobody's side. Join a side to fight, or just watch.")
			end
		end
		head:Set(LT("Command"), title, sub)

		if #bases < 2 then
			goButton:SetText(UI.Upper(edit and LT("Start war") or LT("Waiting for an admin to start the war")))
			goButton:SetEnabled(edit)
			goButton.Action = edit and function() TW.Cmd("war_start", { sides = 2 }) end or nil
		elseif myBase then
			goButton:SetText(UI.Upper(LT("Leave %s", myBase.Name)))
			goButton:SetEnabled(true)
			goButton.Action = function() TW.Cmd("base_join", { id = "" }) end
		else
			goButton:SetText(UI.Upper(LT("Fight for the side that needs help")))
			goButton:SetEnabled(true)
			goButton.Action = function() TW.Cmd("base_join", { id = "auto" }) end
		end

		RebuildAlerts(state.Problems or {})
		RebuildSides(bases, mine)
		local campaign = state.Campaign
		local lines = { LT("Day %d. Armies come back map after map; winners field aces.", (campaign and campaign.Day or 0) + 1) }
		for _, sideRecord in ipairs(campaign and campaign.Sides or {}) do lines[#lines + 1] = LT("%s: %d won, %d lost, %s, %d%% of the map", sideRecord.Name, sideRecord.Wins, sideRecord.Losses, LT(sideRecord.Rank), sideRecord.Share or 0) end
		for i, playerStat in ipairs(campaign and campaign.Players or {}) do
			if i == 1 then lines[#lines + 1] = LT("Best soldiers:") end
			lines[#lines + 1] = LT("%s %s: %d vehicles, %d soldiers", LT(playerStat.Title), playerStat.Name, playerStat.VK, playerStat.SK)
		end
		for i, contract in ipairs(campaign and campaign.Contracts or {}) do
			if i == 1 then lines[#lines + 1] = LT("Recent contracts:") end
			lines[#lines + 1] = LT("Day %d: %s took out a %s for %s (+%d)", contract.Day, contract.By, contract.Target, contract.Side, contract.Reward)
		end
		campText:SetText(table.concat(lines, "\n"))
		warBtns[1]:SetVisible(edit and #bases >= 1 and #bases < 8)
		warBtns[2]:SetVisible(edit and #bases >= 1)
		controls:InvalidateLayout()
	end
end

-- Forces (bases) ---------------------------------------------------------------------------------------------------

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
	local autoDiff = vgui.Create("TWUI_Toggle")
	UI.Row(docCard, LT("Adaptive difficulty"), LT("Adjusts itself to keep the war close (recommended)"), autoDiff)
	local diff = Slider(limits.Difficulty[1], limits.Difficulty[2])
	UI.Row(docCard, LT("Difficulty"), LT("1 Recruit .. 4 Ace; used while adaptive difficulty is off"), diff, Px(300))
	autoDiff.OnChange = function(_, enabled) diff:SetEnabled(not enabled) end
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
			Alliance = math.Round(alliance:GetValue()), Difficulty = math.Round(diff:GetValue()),
			MaxUnits = math.Round(maxUnits:GetValue()), Exclusion = exclusion:GetValue(), Income = income:GetValue(),
			Active = active:GetChecked(), Persistent = persist:GetChecked(), Roster = selectedKeys, AutoDiff = autoDiff:GetChecked(),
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
		diff:SetValue(base.Difficulty or 3)
		autoDiff:SetChecked(base.AutoDiff ~= false)
		diff:SetEnabled(base.AutoDiff == false and state.CanEdit == true)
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
		for _, control in ipairs({ name, mixer, alliance, autoDiff, infBox, maxUnits, exclusion, income, active, persist, actRow, danger, roster, packBox, packRow }) do control:SetEnabled(edit) end
		diff:SetEnabled(edit and not autoDiff:GetChecked())
		spawn:SetEnabled(edit)
	end
end

-- Factions (the faction builder) ------------------------------------------------------------------------------------
-- A faction is a design every base of it fields: who it is, how it fights, what it may send. Changes go to the server's
-- faction files (sv_net.lua faction_*), which check and save them; vehicles are given from the Garage.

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

-- Garage (vehicle library) -----------------------------------------------------------------------------------------

local function BuildGarage(page, panels)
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

	Menu.OnFiles = function(_, files)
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

-- Battlefield (regions) --------------------------------------------------------------------------------------------

local function BuildBattlefield(page, panels)
	page:Add("TWUI_Head"):Set(LT("War map"), LT("The whole war from above"), LT("Bases, territory and every unit, live. Click a region to select it; scroll to zoom, drag to pan."))
	local fill, side = Split(page, RIGHT, 360)
	local map = fill:Add("TWUI_WarMap")
	map:Dock(FILL)

	local scroll = UI.Scroll(side)
	local selCard = Card(scroll, "Selected region")
	local selInfo = selCard:Add("DLabel")
	selInfo:Dock(TOP)
	selInfo:SetFont("TWUI.Body")
	selInfo:SetTextColor(C.Dim)
	selInfo:SetWrap(true)
	selInfo:SetAutoStretchVertical(true)
	selInfo:DockMargin(0, 0, 0, Px(8))
	local pingRow = ButtonRow(selCard, { { "Push here", function() if map.Sel then RunConsoleCommand("tw_ping", tostring(map.Sel)) end end, "primary" },
		{ "Ignore it", function() if map.Sel then RunConsoleCommand("tw_ping", tostring(map.Sel), "ignore") end end } })

	-- Regions come from the territory itself (sv_regions.lua): nothing to place or remove, only to push for or leave.
	local last
	local function describeRegion()
		local region = map.Sel and last and FindRow(last.Regions or {}, "Id", map.Sel)
		selCard:SetTitle(LT("Selected region"), region and region.Name or LT("none"))
		selInfo:SetText(region and (LT("Held by %s.", region.Owner or "?") .. (region.Contested and (" " .. LT("Fought over right now.")) or ""))
			or LT("Click a region on the map."))
		pingRow:SetEnabled(region ~= nil and last.MyFaction ~= nil and last.MyFaction ~= "")
	end
	map.OnSelect = function() describeRegion() end
	page.Focus = function(ent) map:Select(tonumber(ent)) end

	panels.Battlefield = function(state)
		last = state
		if map.Sel and not FindRow(state.Regions or {}, "Id", map.Sel) then map.Sel = nil end
		describeRegion()
	end
end

-- Tuning (settings) ------------------------------------------------------------------------------------------------

local function BuildTuning(page, panels)
	page:Add("TWUI_Head"):Set(LT("Tuning"), LT("Settings"), LT("Server rules apply to everyone (admins). Your HUD and sound are just for you."))
	local scroll = UI.Scroll(page)
	local admin, shown, bound = {}, {}, {} -- bound: every control that shows a setting (TW.MenuSync, each state tick)

	-- A server setting: a slider over its own bounds (sh_config.lua TW.CVInfo, else the convar's; Dec decimals) or, for a
	-- 0..1 setting, a toggle. The registry is the one range, so the menu never clamps a value set from the console.
	local function Server(card, name, title, hint, decimals)
		shown[name] = true
		local convar = GetConVar("tw_" .. name)
		local info = TW.CVInfo and TW.CVInfo[name]
		local bounded = convar and convar.GetMin -- a convar the client does not know yet has no bounds: shown as a toggle
		local min, max = info and info.Min or bounded and convar:GetMin(), info and info.Max or bounded and convar:GetMax()
		local control
		local binding = { Name = "tw_" .. name }
		if min and max and not (min == 0 and max == 1) then
			control = Slider(min, max, decimals)
			control:SetValue(convar and convar:GetFloat() or min)
			control.OnValueChanged = function(self, value)
				if self.TW_Sync then return end
				binding.Until = CurTime() + 0.4 + SENT_HOLD
				timer.Create("TW_CV_" .. name, 0.4, 1, function() TW.Cmd("cvar", { name = name, value = math.Round(value, decimals or 0) }) end)
			end
			UI.Row(card, LT(title), hint and LT(hint) or nil, control, Px(320))
			binding.Slider = true
		else
			control = vgui.Create("TWUI_Toggle")
			control:SetChecked(convar ~= nil and convar:GetBool())
			control.OnChange = function(_, value)
				binding.Until = CurTime() + SENT_HOLD
				TW.Cmd("cvar", { name = name, value = value and 1 or 0 })
			end
			UI.Row(card, LT(title), hint and LT(hint) or nil, control)
		end
		binding.Ctl = control
		bound[#bound + 1] = binding
		admin[#admin + 1] = control
	end
	-- A client setting (just this player): a toggle bound to the convar.
	local function clientSetting(card, cvar, title, hint)
		local toggle = vgui.Create("TWUI_Toggle")
		toggle:SetConVar(cvar)
		local binding, sendChange = { Ctl = toggle, Name = cvar }, toggle.OnChange
		toggle.OnChange = function(self, checked) binding.Until = CurTime() + SENT_HOLD sendChange(self, checked) end
		bound[#bound + 1] = binding
		UI.Row(card, LT(title), hint and LT(hint) or nil, toggle)
	end

	local rules = Card(scroll, "War rules", "admins")
	Server(rules, "enabled", "TW enabled", "Master switch: off pauses every TW army")
	Server(rules, "safe_zone", "Base safe zones", "No damage and no firing inside a side's own base")
	Server(rules, "bypass_player_check", "Vehicles fire without a seated player", "ACF crew rules still apply")
	Server(rules, "map_scale", "War size follows map size", "Fewer units on small maps; up to 3x the infantry and 6 vehicles on big ones")
	Server(rules, "battle_mass", "Battle size (x the usual infantry)")
	Server(rules, "engage_range", "Engagement range (units)")

	local production = Card(scroll, "Production", "admins")
	Server(production, "max_units", "Vehicles on the map at once", "Shared fairly between the sides")
	Server(production, "spawn_interval", "Seconds between vehicle spawns")
	Server(production, "min_players", "Players needed before bases produce")
	Server(production, "spawn_exclusion", "Default base safe radius")
	Server(production, "wreck_time", "Wreck cleanup (s)")
	Server(production, "vehicle_livery", "Vehicles wear their side's colour", "Bundled and generated vehicles; your own dupes keep their look")

	-- The ground the territory lies on (sv_sectors.lua): the surface, or the height the admin stands at.
	local layer = Card(scroll, "Territory layer", "admins")
	local layerInfo = layer:Add("DLabel")
	layerInfo:Dock(TOP)
	layerInfo:SetFont("TWUI.Body")
	layerInfo:SetTextColor(C.Dim)
	layerInfo:SetWrap(true)
	layerInfo:SetAutoStretchVertical(true)
	layerInfo:DockMargin(0, 0, 0, Px(8))
	admin[#admin + 1] = ButtonRow(layer, { { "Use my height", function() TW.Cmd("layer", { mode = "here" }) end, "primary" },
		{ "Back to the surface", function() TW.Cmd("layer", { mode = "surface" }) end } })

	local depot = Card(scroll, "Supply depots", "admins")
	Server(depot, "resupply", "Bases repair, rearm and refuel", "Park by a friendly base; not while under fire")
	Server(depot, "resupply_radius", "Depot radius (units)")

	local infantry = Card(scroll, "Infantry", "admins")
	Server(infantry, "infantry", "Bases field infantry squads")
	Server(infantry, "squads_per_base", "Squads per base")
	Server(infantry, "squad_size", "Soldiers per squad")
	Server(infantry, "max_npcs", "Infantry on the map at once")

	local performance = Card(scroll, "Performance", "shortcuts are opt-in")
	Server(performance, "render_trim", "Hide props under visual meshes", "Faster; a badly built dupe can lose visible parts")

	local hudCard = Card(scroll, "HUD and sound", "just for you")
	clientSetting(hudCard, "tw_hud", "War HUD", "Regions, vehicles, scores and the radio")
	clientSetting(hudCard, "tw_hud_units", "Vehicle markers")
	clientSetting(hudCard, "tw_hud_tactics", "Tactic labels", "Overwatch, hull-down, staging...")
	clientSetting(hudCard, "tw_hud_colorblind", "Colour-blind safe colours")
	local scale = Slider(0.75, 2, 2)
	scale:SetConVar("tw_hud_scale")
	UI.Row(hudCard, LT("HUD size"), nil, scale, Px(320))
	clientSetting(hudCard, "tw_hud_scores", "Scoreboard")
	clientSetting(hudCard, "tw_hud_feed", "Kill feed")
	clientSetting(hudCard, "tw_hud_intel", "Faction intel", "Generals' banter")
	clientSetting(hudCard, "tw_hud_zones", "Region markers", "Letter, owner and distance over each region")
	clientSetting(hudCard, "tw_hud_rings", "Region rings on the ground")
	clientSetting(hudCard, "tw_ambience", "Distant battles", "Hear and see fighting far away")
	clientSetting(hudCard, "tw_battlecam_dead", "Battle cam while dead", "Watch the hottest fight until you respawn")
	clientSetting(hudCard, "tw_chat_titles", "Career titles in chat", "Replaces the chat line; leave off with other chat addons")
	clientSetting(hudCard, "tw_stingers", "Region stingers", "A radio sting when your side takes or loses a region")
	clientSetting(hudCard, "tw_radio", "Side radio", "Contact, unit down, displacing")

	local vehicleCard = Card(scroll, "Your vehicle")
	ButtonRow(vehicleCard, { { "Give the vehicle I aim at to my side's AI", function() RunConsoleCommand("tw_ai_insert") end },
		{ "Take my vehicles back", function() RunConsoleCommand("tw_ai_recall") end },
		{ "Enlist my design (bases build copies)", function() RunConsoleCommand("tw_enlist") end } })
	ButtonRow(vehicleCard, { { "Call or dismiss an infantry escort", function() RunConsoleCommand("tw_request_escort") end },
		{ "Ping the region I aim at", function() RunConsoleCommand("tw_ping") end },
		{ "Bury a mine where I aim", function() RunConsoleCommand("tw_mine") end },
		{ "Plant a charge on the enemy vehicle I touch", function() RunConsoleCommand("tw_satchel") end } })

	-- Every other server setting (TW.Convars), so nothing customizable needs the console: a toggle for 0..1, a slider for a
	-- bounded value, a text field (applied on Enter) otherwise. Debug-only settings stay with Maintenance.
	shown.debug_draw = true
	local remaining = {}
	for name in pairs(TW.Convars or {}) do if not shown[name] then remaining[#remaining + 1] = name end end
	table.sort(remaining)
	if #remaining > 0 then
		local allCard = Card(scroll, "All settings", "admins")
		for _, name in ipairs(remaining) do
			local convar = TW.Convars[name]
			local low, high = convar:GetMin(), convar:GetMax()
			local title, hint = (name:gsub("_", " ")), convar:GetHelpText()
			if low == 0 and high == 1 then
				Server(allCard, name, title, hint)
			elseif low and high then
				Server(allCard, name, title, hint, high - low <= 10 and 2 or 0)
			else
				local entry = Entry()
				entry:SetValue(convar:GetString())
				entry.OnEnter = function(self) TW.Cmd("cvar", { name = name, value = tonumber(self:GetValue()) or self:GetValue() }) end
				UI.Row(allCard, title, hint, entry, Px(220))
				admin[#admin + 1] = entry
			end
		end
	end

	local maintenance = Card(scroll, "Maintenance", "admins", C.Warn)
	Server(maintenance, "debug_draw", "Debug overlay", "Paths and aim lines")
	local mapRow = ButtonRow(maintenance, { { "Save this map's layout", function() TW.Cmd("save", {}) end }, { "Rebuild navigation", function() TW.Cmd("nav_rebuild", {}) end } })
	local despawnRow = ButtonRow(maintenance, { { "Despawn every TW vehicle", function() RunConsoleCommand("tw_clear_units") end, "danger" } })
	admin[#admin + 1] = mapRow
	admin[#admin + 1] = despawnRow

	panels.Tuning = function(state)
		for _, control in ipairs(admin) do control:SetEnabled(state.CanEdit == true) end
		local ground = state.Layer
		if ground then
			layerInfo:SetText(ground.Mode == "fixed" and LT("The territory lies on the ground within 400 units of height %d (%d of %d navigation points).", ground.Z, ground.Kept, ground.Nodes)
				or ground.Mode == "surface" and LT("The territory lies on the surface, the ground under open sky, connected across the map (%d of %d navigation points).", ground.Kept, ground.Nodes)
				or LT("The territory uses all the connected ground (this map has no open sky)."))
		end
		local now = CurTime()
		for _, binding in ipairs(bound) do TW.MenuSync(binding, GetConVar(binding.Name), now) end
	end
end

-- Systems (status) -------------------------------------------------------------------------------------------------

local function BuildSystems(page, panels)
	page:Add("TWUI_Head"):Set(LT("Systems"), LT("Telemetry"), LT("What TW costs and what it depends on, live."))

	-- A row of equal tiles.
	local function makeTiles(labels)
		local row = page:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(92))
		row:DockMargin(0, 0, 0, Px(12))
		row:SetPaintBackground(false)
		local tiles = {}
		for i, label in ipairs(labels) do
			local tile = row:Add("TWUI_Stat")
			tile:SetLabel(LT(label))
			tile:Dock(LEFT)
			tile:DockMargin(i > 1 and Px(12) or 0, 0, 0, 0)
			tiles[i] = tile
		end
		row.PerformLayout = function(_, width)
			local each = math.floor((width - Px(12) * (#tiles - 1)) / #tiles)
			for _, tile in ipairs(tiles) do tile:SetWide(each) end
		end
		return tiles
	end
	local cost = makeTiles({ "Server tick", "Peak tick", "Vehicles", "Infantry", "Spawn queue" })
	local world = makeTiles({ "Navigation", "Bases", "Regions", "Library" })

	local scroll = UI.Scroll(page)
	local deps = Card(scroll, "Dependencies")
	local depRows = {}
	for i, label in ipairs({ "ACF-3", "Advanced Duplicator 2", "ACF weapon pack" }) do
		local row = deps:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(34))
		local dep = { Label = LT(label), Ok = false, Text = "" }
		depRows[i] = dep
		row.Paint = function(_, width, height)
			local statusColor = dep.Ok and C.Good or (i == 1 and C.Bad or C.Warn) -- only ACF-3 is required
			draw.RoundedBox(Px(5), Px(8), height / 2 - Px(5), Px(10), Px(10), statusColor)
			UI.Text(dep.Label, "TWUI.Body", Px(30), height / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			UI.Text(dep.Text, "TWUI.Small", width - Px(8), height / 2, statusColor, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			return true
		end
	end
	local notices = Card(scroll, "Notices")
	local noticeText = Note(notices, "", C.Dim)

	panels.Systems = function(state)
		local avg, peak = state.Perf.Avg or 0, state.Perf.Peak or 0
		local interval = engine.TickInterval() * 1000 -- a tick on time takes this long
		local function gradeOf(value) return value < interval * 1.1 and C.Good or (value < interval * 1.5 and C.Warn or C.Bad) end
		cost[1]:Set(string.format("%.1f", avg), "ms / tick", avg / (interval * 2), gradeOf(avg))
		cost[2]:Set(string.format("%.1f", peak), "ms", peak / (interval * 4), gradeOf(peak))
		cost[3]:Set(state.UnitCount or 0, LT("live"))
		cost[4]:Set(state.NPCs or 0, LT("in %d squads", state.Squads or 0))
		cost[5]:Set(state.Perf.Queue or 0, LT("waiting"))
		world[1]:Set(state.Nav.Count or 0, (state.Nav.Source or "?") .. (state.Nav.Ready and "" or (" · " .. LT("building"))), state.Nav.Ready and 1 or 0.4, state.Nav.Ready and C.Good or C.Warn)
		world[2]:Set(#(state.Bases or {}), LT("bases"))
		world[3]:Set(#(state.Regions or {}), LT("regions"))
		world[4]:Set(#(state.Vehicles or {}), LT("vehicles"))
		depRows[1].Ok, depRows[1].Text = state.HasVehicleMod == true, state.HasVehicleMod and LT("ready") or LT("missing")
		depRows[2].Ok, depRows[2].Text = state.HasAD2 == true, state.HasAD2 and LT("ready") or LT("optional: only for enlisting your own designs")
		if state.SwepsUnused then depRows[3].Ok, depRows[3].Text = true, LT("not used by NextBot soldiers")
		else depRows[3].Ok, depRows[3].Text = state.HasSweps == true, state.HasSweps and LT("ready") or LT("HL2 RPG fallback") end
		local lines = {}
		if not state.CanEdit then lines[#lines + 1] = LT("You are viewing read-only: an admin can change settings.") end
		noticeText:SetText(#lines > 0 and table.concat(lines, "\n") or LT("Nothing to report."))
	end
end

-- Frame ------------------------------------------------------------------------------------------------------------

local AREAS = {
	{ "command", "Command", BuildCommand }, { "forces", "Forces", BuildForces }, { "factions", "Factions", BuildFactions }, { "garage", "Garage", BuildGarage },
	{ "battlefield", "War map", BuildBattlefield }, { "tuning", "Tuning", BuildTuning }, { "systems", "Systems", BuildSystems },
}

local function Open(area, focus)
	if IsValid(Menu) then
		Menu:MakePopup()
		if area then Menu:Show(area, focus) end
		return
	end

	Menu = vgui.Create("DFrame")
	Menu:SetSkin("TWLux")
	Menu:SetTitle("")
	Menu:ShowCloseButton(false)
	Menu:SetSizable(true)
	Menu:SetSize(math.min(ScrW() - Px(60), Px(1280)), math.min(ScrH() - Px(60), Px(780)))
	Menu:SetMinWidth(Px(940))
	Menu:SetMinHeight(Px(580))
	Menu:DockPadding(0, 0, 0, 0)
	Menu:Center()
	Menu:MakePopup()
	Menu:SetAlpha(0)
	Menu:AlphaTo(255, 0.18, 0)
	local info = { Alerts = 0, Edit = false, SideName = nil, SideCol = C.Faint, Chips = {} }
	Menu.Info = info

	Menu.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Void)
		UI.Carbon(width, height)
		UI.Brackets(0, 0, width, height, Px(18), C.Accent)
		return true
	end

	-- Header: brand, map, live telemetry chips and the close button. Mouse passes through, so the frame drags by it.
	local header = Menu:Add("DPanel")
	header:Dock(TOP)
	header:SetTall(Px(66))
	header:SetMouseInputEnabled(false)
	local mapName = UI.Upper(game and game.GetMap and game.GetMap() or "")
	header.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Panel)
		UI.Glow(0, height - 2, width * 0.7, 2, C.Accent, 255)
		local titleWidth = UI.Text("TW", "TWUI.Title", Px(26), height / 2, C.Accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Rect(Px(34) + titleWidth, Px(18), 1, height - Px(36), C.Line)
		UI.Text(UI.Upper(LT("Command")), "TWUI.H1", Px(44) + titleWidth, height / 2 - Px(8), C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Text(mapName, "TWUI.Caps", Px(45) + titleWidth, height / 2 + Px(12), C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		local chipX = width - Px(70)
		for i = #info.Chips, 1, -1 do
			local chip = info.Chips[i]
			local valueWidth = UI.Text(chip[2], "TWUI.Big", chipX, height / 2 + Px(8), chip[3] or C.Bright, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			UI.Text(chip[1], "TWUI.Caps", chipX, height / 2 - Px(12), C.Faint, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			chipX = chipX - math.max(valueWidth, Px(70)) - Px(28)
		end
		return true
	end
	local close = Menu:Add("DButton")
	close:SetText("")
	close:SetSize(Px(44), Px(44))
	close.Paint = function(panel, width, height)
		local tint = panel.Hovered and C.Red or C.Dim
		if panel.Hovered then UI.RectA(0, 0, width, height, C.Red, 30) end
		surface.SetDrawColor(tint.r, tint.g, tint.b, 255)
		local center, arm = width / 2, Px(7)
		surface.DrawLine(center - arm, center - arm, center + arm, center + arm)
		surface.DrawLine(center + arm, center - arm, center - arm, center + arm)
		return true
	end
	close.DoClick = function() Menu:Close() end

	-- Footer: alerts or all clear on the left, access on the right.
	local footer = Menu:Add("DPanel")
	footer:Dock(BOTTOM)
	footer:SetTall(Px(30))
	footer:SetMouseInputEnabled(false)
	footer.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Panel)
		UI.Rect(0, 0, width, 1, C.Line)
		local alertColor = info.Alerts > 0 and C.Warn or C.Good
		draw.RoundedBox(Px(4), Px(18), height / 2 - Px(4), Px(8), Px(8), alertColor)
		UI.Text(info.AlertText or "", "TWUI.Caps", Px(34), height / 2, alertColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Text(info.AccessText or "", "TWUI.Caps", width - Px(18), height / 2, info.Edit and C.Faint or C.Warn, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		return true
	end

	-- Navigation rail, with the player's side at its foot.
	local rail = Menu:Add("DPanel")
	rail:Dock(LEFT)
	rail:SetWide(Px(230))
	rail:DockPadding(0, Px(18), 0, 0)
	rail.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Panel)
		UI.Rect(width - 1, 0, 1, height, C.Line)
		return true
	end
	local sideBox = rail:Add("DPanel")
	sideBox:Dock(BOTTOM)
	sideBox:SetTall(Px(78))
	sideBox:SetMouseInputEnabled(false)
	sideBox.Paint = function(_, width, height)
		UI.Rect(Px(16), 0, width - Px(32), 1, C.Line)
		UI.Text(UI.Upper(LT("Your side")), "TWUI.Caps", Px(18), Px(18), C.Faint)
		UI.Rect(Px(18), Px(40), Px(4), Px(22), info.SideCol)
		UI.Text(info.SideName or UI.Upper(LT("Unaligned")), "TWUI.Big", Px(30), Px(51), info.SideName and C.Bright or C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		return true
	end

	local content = Menu:Add("DPanel")
	content:Dock(FILL)
	content:DockPadding(Px(28), Px(22), Px(28), Px(18))
	content:SetPaintBackground(false)

	-- updates[key]: the area's own state handler. Only the area on screen follows the state stream (Update); an area
	-- is brought up to date when it is shown.
	local updates, pages, navs = {}, {}, {}
	local function updateArea(key, state)
		local handler = updates[key]
		if not (handler and next(state)) then return end
		local succeeded, err = pcall(handler, state) -- one broken area must not blank the rest of the menu
		if not succeeded then ErrorNoHalt("[TW] menu area " .. key .. ": " .. tostring(err) .. "\n") end
	end
	for i, entry in ipairs(AREAS) do
		local key = entry[1]
		local page = content:Add("DPanel")
		page:Dock(FILL)
		page:SetPaintBackground(false)
		page:SetVisible(false)
		pages[key] = page
		local own = {}
		entry[3](page, own)
		updates[key] = select(2, next(own))
		local nav = rail:Add("TWUI_Nav")
		nav:Setup(string.format("%02d", i), LT(entry[2]))
		nav:Dock(TOP)
		nav.DoClick = function() Menu:Show(key) end
		navs[key] = nav
	end

	function Menu:Show(key, focus)
		local page = pages[key] or pages.command
		for areaKey, areaPage in pairs(pages) do
			local isShown = areaPage == page
			if isShown and not areaPage:IsVisible() then
				areaPage:SetAlpha(0)
				areaPage:AlphaTo(255, 0.14, 0)
			end
			areaPage:SetVisible(isShown)
			navs[areaKey].Sel = isShown
		end
		self.Area = pages[key] and key or "command"
		updateArea(self.Area, TW.MenuState)
		if focus ~= nil and page.Focus then page.Focus(focus) end
	end

	function Menu:PerformLayout(width)
		close:SetPos(width - Px(56), Px(11))
	end

	function Menu:OnState(state)
		updateArea(self.Area, state)
		local alertCount = #(state.Problems or {})
		info.Alerts, info.Edit = alertCount, state.CanEdit == true
		info.AlertText = alertCount > 0 and UI.Upper(LT("%d alerts on the Command screen", alertCount)) or UI.Upper(LT("All systems go"))
		info.AccessText = UI.Upper(info.Edit and LT("Admin access") or LT("Read-only: admin required to edit"))
		local myBase = state.MyFaction and state.MyFaction ~= "" and FindRow(state.Bases, "ID", state.MyFaction)
		info.SideName = myBase and UI.Upper(myBase.Name or "?") or nil
		info.SideCol = myBase and ColorFromVec(myBase.Color) or C.Faint
		local avg = state.Perf.Avg or 0
		local interval = engine.TickInterval() * 1000 -- a tick on time takes this long
		local function gradeOf(value) return value < interval * 1.1 and C.Good or (value < interval * 1.5 and C.Warn or C.Bad) end
		info.Chips = {
			{ UI.Upper(LT("Server tick")), string.format("%.1f ms", avg), gradeOf(avg) },
			{ UI.Upper(LT("Vehicles")), tostring(state.UnitCount or 0) },
			{ UI.Upper(LT("Infantry")), tostring(state.NPCs or 0) },
			{ UI.Upper(LT("Regions")), tostring(#(state.Regions or {})) },
		}
		navs.command.Badge = alertCount
	end

	-- Keep the server snapshot stream alive while the menu is open.
	TW.Cmd("sub", { on = true })
	timer.Create("TW_MenuSub", 3, 0, function()
		if IsValid(Menu) then TW.Cmd("sub", { on = true }) else timer.Remove("TW_MenuSub") end
	end)
	Menu.OnClose = function()
		TW.Cmd("sub", { on = false })
		timer.Remove("TW_MenuSub")
	end
	Menu:Show(area or "command", focus)
	if next(TW.MenuState) then Menu:OnState(TW.MenuState) end
end
TW.OpenMenu = Open

concommand.Add("tw_menu", function(_, _, args) Open(args and args[1]) end, nil,
	"Open TW Command (optional area: command, forces, garage, battlefield, tuning, systems).")

-- Escape closes the TW menu (players expect it) instead of opening the game's pause menu under it, where the frame lost
-- its mouse focus and stayed on screen (live playtest).
hook.Add("OnPauseMenuShow", "TW_MenuEscape", function()
	if IsValid(Menu) and Menu:IsVisible() then Menu:Close() return false end
end)

-- TW lives in the context menu now; the old "!pb" chat command is retired (also on a Lua refresh of this file).
hook.Remove("OnPlayerChat", "TW_MenuChat")

list.Set("DesktopWindows", "TWMenu", {
	title = "TW Command",
	icon = "tw/menu.png",
	init = function(_, window)
		window:Remove()
		Open()
	end,
})

-- Right-click (context menu) on a TW base opens its area with it selected.
if properties and properties.Add then
	properties.Add("tw_command", {
		MenuLabel = "TW Command",
		MenuIcon = "tw/menu.png",
		Order = 1600,
		Filter = function(_, ent)
			if not IsValid(ent) then return false end
			local className = ent:GetClass()
			return className == "tw_base"
		end,
		Action = function(_, ent)
			Open("forces", ent:GetPersistID())
		end,
	})
end

hook.Add("PopulateToolMenu", "TW_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "TW NPC Bases", "TW_Menu", "TW Command", "", "", function(panel)
		panel:Help("TW Command: hold C and click the TW Command icon, or right-click a TW base.")
		panel:Button("Open TW Command", "tw_menu")
		panel:CheckBox("War HUD", "tw_hud")
	end)
end)
