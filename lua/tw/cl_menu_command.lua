-- TW Command area, Command: the war on one screen: start or join with one button, alerts with a fix each, the sides, and your own vehicle's orders. Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Btn, ButtonRow, Card, Note, FindRow, ColorFromVec, Say, NameList, SevColor, Split = K.LT, K.UI, K.C, K.Px, K.Btn, K.ButtonRow, K.Card, K.Note, K.FindRow, K.ColorFromVec, K.Say, K.NameList, K.SevColor, K.Split

local function BuildCommand(page, panels)
	-- Headline strip: what is happening in a sentence, and beside it the one big button. What the button does depends
	-- on the state; the player never chooses between buttons.
	local top = page:Add("DPanel")
	top:Dock(TOP)
	top:SetTall(Px(86))
	top:DockMargin(0, 0, 0, Px(16))
	top:SetPaintBackground(false)
	local goButton = Btn(top, "", function(button) if button.Action then button.Action() end end, "primary")
	goButton:Dock(RIGHT)
	goButton:SetWide(Px(340))
	goButton:SetFont("TWUI.H1")
	goButton:DockMargin(Px(24), Px(16), 0, Px(14))
	local head = top:Add("TWUI_Head")
	head:Dock(FILL)
	head:DockMargin(0, 0, 0, 0)
	head:Set(LT("Command"), LT("Checking on the war..."), "")

	-- Three columns: the sides as tiles, the live war map in the middle, and alerts, controls and records.
	local centre, leftCol = Split(page, LEFT, 290)
	local fill, rightCol = Split(centre, RIGHT, 300)
	local map = fill:Add("TWUI_WarMap")
	map:Dock(FILL)
	local sides = Card(UI.Scroll(leftCol), "Sides")
	sides:DockPadding(0, Px(40), 0, 0)
	sides.Paint = function(panel, width)
		UI.Text(panel.Title, "TWUI.Caps", 0, Px(10), C.Dim)
		UI.Rect(0, Px(30), width, 1, C.Line)
		return true
	end
	local side = UI.Scroll(rightCol)
	-- What a player does with their own vehicle and their side: each is a console command anyone can bind.
	local orders = Card(side, "Your vehicle")
	for _, order in ipairs({ { "Give the vehicle I aim at to my side's AI", "tw_ai_insert" }, { "Take my vehicles back", "tw_ai_recall" },
		{ "Enlist my design (bases build copies)", "tw_enlist" }, { "Call or dismiss an infantry escort", "tw_request_escort" },
		{ "Ping the region I aim at", "tw_ping" }, { "Bury a mine where I aim", "tw_mine" }, { "Plant a charge on the enemy vehicle I touch", "tw_satchel" } }) do
		local button = Btn(orders, order[1], function() RunConsoleCommand(order[2]) end)
		button:Dock(TOP)
		button:DockMargin(0, 0, 0, Px(4))
		button:SetContentAlignment(4)
		button:SetTextInset(Px(12), 0)
	end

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
	Note(controls, LT("War speed: the same war, sooner. It lowers itself if the machine cannot keep up."))
	local speedRow = {}
	for speed = 1, TW.SPEED_MAX do speedRow[#speedRow + 1] = { speed .. "x", function() TW.Cmd("speed", { x = speed }) end } end
	ButtonRow(controls, speedRow)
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

	alerts:SetZPos(1) controls:SetZPos(2) orders:SetZPos(3) camp:SetZPos(4)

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
				row:SetTall(Px(164))
				row:DockMargin(0, 0, 0, Px(12))
				local rowData = { Name = "", Col = C.Accent, Cells = {}, Frac = 0, Anim = 0, Mine = mine == base.ID }
				row.D = rowData
				-- A tile: colour band, name, strength bar (vehicles out of what it may field), four numbers, the join button.
				row.Paint = function(panel, width, height)
					local hot = panel:IsHovered() or panel:IsChildHovered()
					local col = rowData.Col
					UI.Rect(0, 0, width, height, hot and C.Hover or C.Raised)
					UI.Glow(0, 0, width * 0.7, Px(64), col, hot and 40 or 24)
					UI.Rect(0, 0, width, Px(4), col)
					local titleWidth = UI.Text(rowData.Name, "TWUI.H1", Px(16), Px(14), C.Bright)
					if rowData.Mine then UI.Text(rowData.MineText, "TWUI.Caps", Px(28) + titleWidth, Px(22), C.Accent) end
					rowData.Anim = UI.Ease(rowData.Anim, rowData.Frac, 6)
					UI.Rect(Px(16), Px(50), width - Px(32), Px(4), C.Line)
					UI.Rect(Px(16), Px(50), (width - Px(32)) * rowData.Anim, Px(4), col)
					local cellW = (width - Px(32)) / 4
					for c, cell in ipairs(rowData.Cells) do
						local cx = Px(16) + (c - 1) * cellW
						UI.Text(cell[1], "TWUI.Caps", cx, Px(64), C.Faint)
						UI.Text(cell[2], "TWUI.Big", cx, Px(80), C.Text)
					end
					return true
				end
				local id = base.ID
				local join = Btn(row, rowData.Mine and "Leave this side" or "Fight for this side", function() TW.Cmd("base_join", { id = rowData.Mine and "" or id }) end, "ghost")
				join:Dock(BOTTOM)
				join:SetTall(Px(32))
				join:DockMargin(Px(16), 0, Px(16), Px(14))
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
				rowData.Cells = { { UI.Upper(LT("Vehicles")), units .. " / " .. capacity }, { UI.Upper(LT("Supply")), tostring(math.floor(tonumber(base.Points) or 0)) },
					{ UI.Upper(LT("Regions")), tostring(base.RegionsHeld or 0) }, { "K / L", (base.Stats and base.Stats.Kills or 0) .. " / " .. (base.Stats and base.Stats.Lost or 0) } }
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

K.Area(7, "command", "War", BuildCommand, "Admin")
