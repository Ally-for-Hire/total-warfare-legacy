-- The War page: the whole menu for playing. Watch the battle while a war runs, pick a preset (sh_presets.lua), set how
-- well the AI fights and how hard the machine works. Every other setting is behind "Show debug settings".
-- Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Btn, Card = K.LT, K.UI, K.C, K.Px, K.Btn, K.Card

local function WarOn(state) return istable(state.Bases) and #state.Bases > 0 end

--- A row of N choices bound to server setting Name (1..N). Admins change it through the cvar command; others see it.
local function Segments(name, labels)
	local bar = vgui.Create("DPanel")
	bar:SetPaintBackground(false)
	bar:SetTall(Px(32))
	local buttons = {}
	for i, label in ipairs(labels) do
		local button = bar:Add("DButton")
		button:SetText("")
		button.Paint = function(panel, width, height)
			local convar = GetConVar("tw_" .. name)
			local on = convar ~= nil and convar:GetInt() == i
			UI.Rect(0, 0, width, height, on and C.Accent or (panel.Hovered and C.Hover or C.Void))
			UI.Outline(0, 0, width, height, on and C.Accent or C.Line)
			UI.Text(UI.Upper(LT(label)), "TWUI.Caps", width / 2, height / 2, on and C.Ink or C.Bright, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			return true
		end
		button.DoClick = function() TW.Cmd("cvar", { name = name, value = i }) end
		buttons[i] = button
	end
	bar.PerformLayout = function(_, width, height)
		local gap = Px(4)
		local each = math.floor((width - gap * (#buttons - 1)) / #buttons)
		for i, button in ipairs(buttons) do button:SetPos((i - 1) * (each + gap), 0) button:SetSize(each, height) end
	end
	return bar
end

-- The colours of a preset's sides, in order: the side's own colour, else its faction's.
local function SideColors(preset)
	local colors, factions = {}, TW.FactionData and TW.FactionData.ById or {}
	for i, side in ipairs(preset.Sides) do
		local col = side.Color
		if istable(col) and col[1] then colors[i] = Color(col[1], col[2], col[3])
		else
			local faction = factions[side.Faction]
			colors[i] = faction and faction.Color or C.Faint
		end
	end
	return colors
end

local function SideNames(preset)
	local names, factions = {}, TW.FactionData and TW.FactionData.ById or {}
	for i, side in ipairs(preset.Sides) do
		local faction = factions[side.Faction]
		names[i] = side.Name or (faction and faction.Name) or side.Faction
	end
	return table.concat(names, "  vs  ")
end

--- One preset as a tile: name, its line and the sides as colour bars.
local function PresetTile(parent, preset, warOn)
	local tile = parent:Add("DButton")
	tile:SetText("")
	tile:SetTooltip(LT(preset.Text))
	tile.Glow = 0
	local colors, names = SideColors(preset), SideNames(preset)
	tile.Paint = function(panel, width, height)
		panel.Glow = UI.Ease(panel.Glow, panel.Hovered and 1 or 0, 14)
		UI.Rect(0, 0, width, height, C.Raised)
		UI.RectA(0, 0, width, height, C.Accent, 22 * panel.Glow)
		UI.Outline(0, 0, width, height, panel.Hovered and C.Accent or C.Line)
		local barW = math.floor((width - Px(2)) / #colors)
		for i, col in ipairs(colors) do UI.Rect(Px(1) + (i - 1) * barW, Px(1), barW, Px(4), col) end
		local x = Px(16)
		UI.Text(UI.Upper(LT(preset.Name)), "TWUI.H1", x, Px(16), C.Bright)
		UI.Text(UI.Fit(LT(preset.Tag), "TWUI.Body", width - Px(32)), "TWUI.Body", x, Px(48), C.Text)
		UI.Text(UI.Fit(UI.Upper(names), "TWUI.Caps", width - Px(32)), "TWUI.Caps", x, Px(74), C.Dim)
		UI.Rect(0, height - Px(3), width * panel.Glow, Px(3), C.Accent)
		return true
	end
	tile.DoClick = function()
		local start = function() TW.Cmd("preset", { id = preset.Id }) end
		if warOn() then
			Derma_Query(LT("Start %s? The war running now ends first.", LT(preset.Name)), "Total Warfare", LT("Start it"), start, LT("Keep this war"))
		else
			start()
		end
	end
	return tile
end

local function BuildWar(page, panels, frame)
	local scroll = UI.Scroll(page)
	scroll:Add("TWUI_Head"):Set(LT("Total Warfare"), LT("War"), LT("Pick a war and step into it. Hover a preset to read what it is."))

	local state = { On = false }
	local function warOn() return state.On end

	-- Watching: only while a war runs.
	local watch = scroll:Add("DPanel")
	watch:Dock(TOP)
	watch:SetTall(Px(56))
	watch:DockMargin(0, 0, 0, Px(14))
	watch:SetPaintBackground(false)
	watch:SetVisible(false)
	local endBtn = Btn(watch, "End war", function()
		Derma_Query(LT("End the war? The armies it placed and all their vehicles are removed."), "Total Warfare", LT("End the war"), function() TW.Cmd("war_end", {}) end, LT("Keep it"))
	end, "danger")
	endBtn:Dock(RIGHT)
	endBtn:SetWide(Px(160))
	endBtn:DockMargin(Px(10), 0, 0, 0)
	local watchBtn = Btn(watch, "Watch Battle", function()
		RunConsoleCommand("tw_battlecam")
		if IsValid(frame) then frame:Close() end
	end, "primary")
	watchBtn:Dock(FILL)
	watchBtn:SetFont("TWUI.H1")

	-- Problems that stop a war, each with its fix (the server's problem list, sv_problems.lua).
	local alerts = Card(scroll, "Alerts")
	alerts:SetAccent(C.Warn)
	alerts:SetVisible(false)
	local alertSig
	local function RebuildAlerts(items)
		local sig = {}
		for _, problem in ipairs(items) do sig[#sig + 1] = tostring(problem.Id) .. "|" .. tostring(problem.Text) .. "|" .. tostring(problem.Fix) end
		sig = table.concat(sig, "\n")
		if sig == alertSig then return end
		alertSig = sig
		for _, child in ipairs(alerts:GetChildren()) do child:Remove() end
		alerts:SetVisible(#items > 0)
		for i, problem in ipairs(items) do
			if i > 4 then break end
			local row = alerts:Add("DPanel")
			row:Dock(TOP)
			row:SetTall(Px(40))
			row:DockMargin(0, 0, 0, Px(4))
			local text = tostring(problem.Text or "")
			row.Paint = function(_, width, height)
				UI.Rect(0, 0, width, height, C.Raised)
				UI.Rect(0, 0, Px(4), height, K.SevColor(problem.Sev))
				UI.Text(UI.Fit(text, "TWUI.Body", width - Px(200)), "TWUI.Body", Px(14), height / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				return true
			end
			if problem.Fix and problem.Id then
				local fix = Btn(row, problem.FixLabel or "Fix it", function() TW.Cmd("fix", { id = problem.Id }) end, "primary")
				fix:Dock(RIGHT)
				fix:SetWide(Px(170))
				fix:DockMargin(0, Px(4), Px(4), Px(4))
			end
		end
		alerts:InvalidateLayout()
	end

	-- Sides: who is fighting, how its base holds, and a place for you among them. Only while a war runs.
	local sides = Card(scroll, "Sides")
	sides:SetVisible(false)
	local sideSig
	local live = {} -- [side id] = its latest state: the rows paint from it between rebuilds
	-- What a side's row says on its right: fallen, a hidden camp, its base's hold, its escalation.
	local function SideStatus(cfg, isMine)
		if cfg.Fallen then return LT("Base fallen: withdrawing"), C.Bad end
		if cfg.Hidden and not isMine then return LT("Camp location unknown"), C.Warn end
		local parts = {}
		if isMine then parts[#parts + 1] = LT("Your side") end
		if cfg.Hold and cfg.Hold < 100 then parts[#parts + 1] = LT("Base %d%% held", cfg.Hold) end
		if (cfg.Escalation or 0) > 0 then parts[#parts + 1] = LT("Escalation %d of 3", cfg.Escalation) end
		return table.concat(parts, "  |  "), (cfg.Hold or 100) < 50 and C.Warn or (isMine and C.Good or C.Dim)
	end
	local function RebuildSides(bases, mine)
		local sig = {}
		for _, cfg in ipairs(bases) do
			live[cfg.ID] = cfg
			sig[#sig + 1] = tostring(cfg.ID) .. "|" .. tostring(cfg.Name) .. "|" .. tostring(cfg.Hidden) .. "|" .. tostring(cfg.Fallen)
		end
		sig = table.concat(sig, "\n") .. "#" .. tostring(mine)
		if sig == sideSig then return end
		sideSig = sig
		for _, child in ipairs(sides:GetChildren()) do child:Remove() end
		for _, cfg in ipairs(bases) do
			local row = sides:Add("DPanel")
			row:Dock(TOP)
			row:SetTall(Px(44))
			row:DockMargin(0, 0, 0, Px(4))
			local id, col, name, isMine = cfg.ID, K.ColorFromVec(cfg.Color), tostring(cfg.Name or "?"), cfg.ID == mine
			row.Paint = function(_, width, height)
				local now = live[id] or cfg
				UI.Rect(0, 0, width, height, C.Raised)
				UI.Rect(0, 0, Px(6), height, col)
				local hold = math.Clamp((now.Hold or 100) / 100, 0, 1)
				UI.Rect(Px(6), height - Px(3), (width - Px(6)) * hold, Px(3), hold < 0.5 and C.Warn or col) -- the base's hold
				UI.Text(UI.Upper(name), "TWUI.Big", Px(18), height / 2, C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				local status, tone = SideStatus(now, isMine)
				if status ~= "" then UI.Text(UI.Upper(status), "TWUI.Caps", width - Px(250), height / 2, tone, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER) end
				return true
			end
			local go = Btn(row, "Go there", function() TW.Cmd("base_goto", { id = cfg.ID }) end)
			go:Dock(RIGHT)
			go:SetWide(Px(110))
			go:DockMargin(Px(6), Px(5), Px(5), Px(5))
			go:SetEnabled(not (cfg.Hidden and not isMine))
			local join = Btn(row, isMine and "Leave" or "Join", function() TW.Cmd("base_join", { id = isMine and "" or cfg.ID }) end, isMine and "ghost" or "primary")
			join:Dock(RIGHT)
			join:SetWide(Px(110))
			join:DockMargin(0, Px(5), 0, Px(5))
		end
		local help = Btn(sides, "Fight for the side that needs help", function() TW.Cmd("base_join", { id = "auto" }) end)
		help:Dock(TOP)
		help:DockMargin(0, Px(4), 0, 0)
		sides:InvalidateLayout()
	end

	-- The war that follows a won one (sv_siege.lua: the preset's Next for the winner). Only while no war runs.
	local nextCard = Card(scroll, "The war is won")
	nextCard:SetAccent(C.Good)
	nextCard:SetVisible(false)
	local nextId
	local nextBtn = Btn(nextCard, "", function() if nextId then TW.Cmd("preset", { id = nextId }) end end, "primary")
	nextBtn:Dock(TOP)
	nextBtn:SetTall(Px(48))
	nextBtn:SetFont("TWUI.H1")
	local function RebuildNext(on)
		local id = not on and GetGlobal2String and GetGlobal2String("TW_NextWar", "") or ""
		local preset = id ~= "" and TW.Presets and TW.Presets.Find(id) or nil
		nextId = preset and preset.Id or nil
		if nextCard:IsVisible() ~= (preset ~= nil) then nextCard:SetVisible(preset ~= nil) scroll:InvalidateLayout() end
		if preset then
			nextBtn:SetText(LT("Next: %s", LT(preset.Name)))
			nextBtn:SetTooltip(LT(preset.Text))
		end
	end

	-- Presets: two tiles a row.
	local presetList = TW.Presets and TW.Presets.List or {}
	local presets = Card(scroll, "Presets", LT("%d wars", #presetList))
	local grid = presets:Add("DPanel")
	grid:Dock(TOP)
	grid:SetPaintBackground(false)
	local tiles = {}
	for _, preset in ipairs(presetList) do tiles[#tiles + 1] = PresetTile(grid, preset, warOn) end
	local TILE_H, GAP = Px(112), Px(10)
	grid.PerformLayout = function(panel, width)
		local each = math.floor((width - GAP) / 2)
		for i, tile in ipairs(tiles) do
			local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
			tile:SetPos(col * (each + GAP), row * (TILE_H + GAP))
			tile:SetSize(each, TILE_H)
		end
		local tall = math.ceil(#tiles / 2) * (TILE_H + GAP) - GAP
		if panel:GetTall() ~= tall then panel:SetTall(tall) presets:InvalidateLayout() end
	end

	-- AI skill: the same for every side.
	local skill = Card(scroll, "AI skill", LT("every side alike"))
	local SEG_W = Px(420)
	UI.Row(skill, LT("Aim"), LT("How wide gunners, riflemen and missile teams miss"), Segments("skill_aim", { "Recruit", "Trained", "Veteran", "Elite" }), SEG_W)
	UI.Row(skill, LT("Detection speed"), LT("How long a crew takes from seeing you to opening fire"), Segments("skill_detect", { "Slow", "Alert", "Sharp", "Instant" }), SEG_W)
	UI.Row(skill, LT("Rival speed"), LT("How fast the enemy studies your vehicle and builds its counter"), Segments("skill_rival", { "Patient", "Steady", "Quick", "Relentless" }), SEG_W)

	-- Settings.
	local settings = Card(scroll, "Settings")
	UI.Row(settings, LT("Performance"), LT("How many fights run at once: same actions, same speed at every level"), Segments("performance", { "Low", "Medium", "High" }), SEG_W)
	local debugToggle = vgui.Create("TWUI_Toggle")
	debugToggle:SetConVar("tw_menu_debug")
	local setDebug = debugToggle.OnChange
	debugToggle.OnChange = function(toggle, value)
		setDebug(toggle, value)
		timer.Simple(0.1, function() -- the frame lists its pages when it opens: reopen it to show or hide the debug pages
			if IsValid(frame) then frame:Close() end
			if TW.OpenMenu then TW.OpenMenu("war") end
		end)
	end
	UI.Row(settings, LT("Show debug settings"), LT("Every setting and the Systems read-outs, as extra pages"), debugToggle)

	panels.war = function(s)
		state.On = WarOn(s)
		if watch:IsVisible() ~= state.On then
			watch:SetVisible(state.On)
			scroll:InvalidateLayout()
		end
		endBtn:SetEnabled(s.CanEdit == true)
		RebuildAlerts(istable(s.Problems) and s.Problems or {})
		if sides:IsVisible() ~= state.On then sides:SetVisible(state.On) scroll:InvalidateLayout() end
		if state.On then RebuildSides(s.Bases, s.MyFaction) end
		RebuildNext(state.On)
	end
end

K.Area(1, "war", "War", BuildWar, "Play")
