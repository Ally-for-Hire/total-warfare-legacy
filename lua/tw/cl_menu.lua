-- The Total Warfare tool, built in the spawn menu's tool panel: Spawnmenu > Tools > Construction > Total Warfare.
-- Stock Derma controls only, so it looks like any other tool panel: your side, Watch Battle (while a war runs), alerts,
-- the sides, the next war, the presets (sh_presets.lua), AI skill, settings. "Show debug settings" adds the server's
-- read-outs, maintenance, director events and every setting, generated from the registry by cl_menu_spec.lua. tw_menu
-- and a TW base's Use key open the spawn menu on this tool.
-- Server state arrives in sections (sv_net.lua SendState) while the panel is on screen; commands go back through TW.Cmd.
TW.MenuState = TW.MenuState or {}
local Spec = TW.MenuSpec
local TOOL = "total_warfare" -- the tool (lua/weapons/gmod_tool/stools/total_warfare.lua), whose panel this is

-- Every visible string goes through LT (translated by its English text).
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

local SENT_HOLD = 1 -- s a control keeps the player's own value after a change, while it travels to the server and back
--- Shows a setting's current value (Convar) on its control (Bound = { Ctl, Slider or Text, Until }) unless the player is
--- dragging it or changed it before Until; a refresh never sends the value back (TW_Sync tells the slider's
--- OnValueChanged).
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
	elseif bound.Text then -- a text entry or a list of choices: left alone while the player types or picks
		if (control.IsEditing and control:IsEditing()) or (control.IsMenuOpen and control:IsMenuOpen()) then return end
		local target = convar:GetString()
		if control:GetText() ~= target then control:SetValue(target) end
	elseif control:GetChecked() ~= convar:GetBool() then
		control:SetChecked(convar:GetBool())
	end
end

local Update -- set by Build: brings the panel up to a state

--- The server sends only the sections that changed (Live, Bases, Regions, Vehicles, Mine). Merge them into one state and
--- lift the fields of Live and Mine to the top so the panel reads S.CanEdit, S.Nav, S.Problems directly.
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
	if not (istable(payload) and kind == "state") then return end
	local state = Merge(payload)
	if Update then Update(state) end
end)

-- Pieces ----------------------------------------------------------------------------------------------------------------

local function FindRow(rows, field, key)
	for _, row in ipairs(rows or {}) do if row[field] == key then return row end end
end

local ERROR, OK = Color(200, 40, 40), Color(40, 120, 40) -- readable on the default skin's light panel

--- A collapsible section, as every GMod tool panel has them.
local function Section(parent, title)
	local form = vgui.Create("DForm")
	form:SetName(LT(title))
	parent:AddItem(form)
	return form
end

-- Shows or hides a section with the holder its parent wrapped it in, so a hidden one leaves no gap.
local function Visible(form, on)
	form:SetVisible(on)
	form:GetParent():SetVisible(on)
end

local function Button(form, text, onClick)
	local button = form:Button(LT(text))
	button.DoClick = onClick
	return button
end

--- Buttons side by side in equal widths, one row: Defs = { { text, onClick }, ... }. Returns the row and buttons.
local function ButtonRow(form, defs)
	local bar = vgui.Create("DPanel")
	bar:SetPaintBackground(false)
	bar:SetTall(22)
	local buttons = {}
	for i, def in ipairs(defs) do
		local button = bar:Add("DButton")
		button:SetText(LT(def[1]))
		button.DoClick = def[2]
		buttons[i] = button
	end
	bar.PerformLayout = function(_, width, height)
		local each = math.floor((width - 4 * (#buttons - 1)) / #buttons)
		for i, button in ipairs(buttons) do
			button:SetPos((i - 1) * (each + 4), 0)
			button:SetSize(i == #buttons and width - (i - 1) * (each + 4) or each, height)
		end
	end
	bar.SetEnabled = function(_, on) for _, button in ipairs(buttons) do button:SetEnabled(on) end end
	form:AddItem(bar)
	return bar, buttons
end

local function Note(form, text, color)
	local label = form:Help(text)
	if color then label:SetTextColor(color) end
	return label
end

--- A list of N words bound to server setting Name (1..N). Admins change it through the cvar command; others see it.
local function Choice(form, name, title, hint, words, ctx)
	local combo, label = form:ComboBox(LT(title))
	combo:SetSortItems(false)
	for i, word in ipairs(words) do combo:AddChoice(word, i) end
	combo:SetTooltip(hint)
	label:SetTooltip(hint)
	combo.OnSelect = function(_, _, _, value) TW.Cmd("cvar", { name = name, value = value }) end
	ctx.Words[#ctx.Words + 1] = { Combo = combo, Name = "tw_" .. name, List = words }
end

-- Every setting (debug) --------------------------------------------------------------------------------------------------

-- A server setting's control: slider, checkbox, list of choices or text, each sent to the server and kept in step.
local function ServerControl(form, row, binding)
	local convar = GetConVar("tw_" .. row.Name)
	local control, label
	if row.Kind == "slider" then
		control = form:NumSlider(LT(row.Title), nil, row.Min, row.Max, row.Dec or 0)
		control:SetValue(convar and convar:GetFloat() or row.Min)
		control.OnValueChanged = function(self, value)
			if self.TW_Sync then return end
			binding.Until = CurTime() + 0.4 + SENT_HOLD
			timer.Create("TW_CV_" .. row.Name, 0.4, 1, function() TW.Cmd("cvar", { name = row.Name, value = math.Round(value, row.Dec) }) end)
		end
		binding.Slider = true
	elseif row.Kind == "toggle" then
		control = form:CheckBox(LT(row.Title))
		control:SetChecked(convar ~= nil and convar:GetBool())
		control.OnChange = function(_, value)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = value and 1 or 0 })
		end
	elseif row.Kind == "choice" then
		control, label = form:ComboBox(LT(row.Title))
		for _, choice in ipairs(row.Choices) do control:AddChoice(choice, choice) end
		control:SetValue(convar and convar:GetString() or "")
		control.OnSelect = function(_, _, _, data)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = data })
		end
		binding.Text = true
	else
		control, label = form:TextEntry(LT(row.Title))
		control:SetValue(convar and convar:GetString() or "")
		control.OnEnter = function(self)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = self:GetText() })
		end
		binding.Text = true
	end
	return control, label
end

-- The player's own setting, bound to their convar.
local function ClientControl(form, row)
	local name = "tw_" .. row.Name
	if row.Kind == "slider" then return form:NumSlider(LT(row.Title), name, row.Min, row.Max, row.Dec or 0) end
	if row.Kind == "key" then
		local binder = vgui.Create("DBinder")
		binder:SetConVar(name)
		local label = vgui.Create("DLabel")
		label:SetText(LT(row.Title))
		label:SetDark(true)
		form:AddItem(label, binder)
		return binder, label
	end
	return form:CheckBox(LT(row.Title), name)
end

local function ApplyNote(apply)
	if apply == "new" then return LT("Applies to what is made next") end
	if apply == "rebuild" then return LT("Applies after a rebuild") end
end

--- One setting. Its hint, console name and help are the tooltip. Ctx.Bound collects what TW.MenuSync refreshes,
--- Ctx.Admin what needs edit rights.
local function SettingRow(form, row, ctx)
	local binding = { Name = "tw_" .. row.Name }
	local control, label
	if row.Realm == "server" then
		control, label = ServerControl(form, row, binding)
		ctx.Admin[#ctx.Admin + 1] = control
		binding.Ctl = control
		ctx.Bound[#ctx.Bound + 1] = binding
	else
		control, label = ClientControl(form, row)
	end
	local tip = { LT(row.Title) }
	if row.Hint then tip[#tip + 1] = LT(row.Hint) end
	tip[#tip + 1] = ApplyNote(row.Info.Apply)
	tip[#tip + 1] = "tw_" .. row.Name .. ": " .. row.Help
	local tooltip = table.concat(tip, "\n")
	control:SetTooltip(tooltip)
	if label then label:SetTooltip(tooltip) end
end

-- The panel ----------------------------------------------------------------------------------------------------------------

local function SideNames(preset)
	local names, factions = {}, TW.FactionData and TW.FactionData.ById or {}
	for i, side in ipairs(preset.Sides) do
		local faction = factions[side.Faction]
		names[i] = side.Name or (faction and faction.Name) or side.Faction
	end
	return table.concat(names, " vs ")
end

-- What a side's line says after its name: fallen, a hidden camp, your side, its base's hold, its escalation.
local function SideStatus(cfg, isMine)
	if cfg.Fallen then return LT("Base destroyed: withdrawing") end
	if cfg.Hidden and not isMine then return LT("Camp location unknown") end
	local parts = {}
	if isMine then parts[#parts + 1] = LT("Your side") end
	if cfg.Hold and cfg.Hold < 100 then parts[#parts + 1] = LT("Base health %d%%", cfg.Hold) end
	if cfg.Men then parts[#parts + 1] = LT("%d men", cfg.Men) end
	if (cfg.Escalation or 0) > 0 then parts[#parts + 1] = LT("Escalation %d of 3", cfg.Escalation) end
	return table.concat(parts, " | ")
end

local function CloseSpawnMenu() if IsValid(g_SpawnMenu) then g_SpawnMenu:Close() end end

--- Fills control panel Panel with the menu.
local function Build(panel)
	local info = { On = false, CanEdit = false }
	local ctx = { Words = {}, Bound = {}, Admin = {} }

	local head = Note(panel, LT("On no side"))
	local access = Note(panel, LT("Read-only: an admin changes the war and its settings."), ERROR)

	-- What a click brings in (the tool's own settings): a side, the parts it is made of (sv_draw.lua) and how long it lasts.
	local bring = Section(panel, "Throw in")
	local list = vgui.Create("DListView")
	list:SetMultiSelect(false)
	list:SetTall(150)
	list:AddColumn(LT("Side"))
	list:AddColumn(LT("Usually"))
	bring:AddItem(list)
	local COME = { { "march", LT("Marches in") }, { "raid", LT("Comes in on the flank") }, { "canister", LT("Falls in canisters") },
		{ "burrow", LT("Digs out of the ground") }, { "woodwork", LT("Steps out of the woodwork") } }
	local HOW = {}
	for _, row in ipairs(COME) do HOW[row[1]] = row[2] end
	list.OnRowSelected = function(_, _, row) RunConsoleCommand("total_warfare_side", row.TW_Id) end
	local listSig
	local function RebuildSidesList(factions)
		local sig = {}
		for _, faction in ipairs(factions) do if faction.Ready then sig[#sig + 1] = faction.Id end end
		sig = table.concat(sig, "|")
		if sig == listSig then return end
		listSig = sig
		list:Clear()
		local chosen = GetConVar("total_warfare_side")
		for _, faction in ipairs(factions) do
			if faction.Ready then
				local row = list:AddLine(faction.Name, HOW[faction.Arrive] or HOW.march)
				row.TW_Id = faction.Id
				if chosen and chosen:GetString() == faction.Id then row:SetSelected(true) end
			end
		end
	end
	local function Part(name, title, rows, any)
		local combo = bring:ComboBox(title, "total_warfare_" .. name)
		combo:SetSortItems(false)
		if any then combo:AddChoice(LT("Surprise me"), "any") end
		for _, row in ipairs(rows) do combo:AddChoice(row[2], row[1]) end
	end
	Part("come", LT("How it comes"), COME, true)
	Part("men", LT("More men from"), { { "brought", LT("Nowhere: it brings more") }, { "dead", LT("The dead around it") }, { "wide", LT("Being spread thin and wide") },
		{ "ground", LT("The ground it holds") } }, true)
	Part("nature", LT("What it is like"), { { "thieves", LT("Steals vehicles") }, { "splits", LT("Splits when losing") }, { "stubborn", LT("Never falls back") },
		{ "hoards", LT("Hoards, then strikes at once") } }, true)
	Part("length", LT("How long"), { { "quick", LT("Quick: until its men run out") }, { "long", LT("Long: as long as men keep coming") },
		{ "endless", LT("Endless: if it falls, another moves in") } })
	bring:CheckBox(LT("As a splinter group of the nearest side"), "total_warfare_splinter")
	bring:CheckBox(LT("Dressed like you"), "total_warfare_dress")
		:SetTooltip(LT("Its men wear the player model you have on (hold C > Player Model). Creatures stay what they are."))

	-- Watch Battle and End war: only while a war runs.
	local watch = Section(panel, "Battle")
	Visible(watch, false)
	Button(watch, "Watch Battle", function() CloseSpawnMenu() RunConsoleCommand("tw_battlecam") end)
		:SetTooltip(LT("Mouse looks, wheel zooms. W A S D, Space or Esc leaves."))
	local endBtn = Button(watch, "End war", function()
		Derma_Query(LT("End the war? The armies it placed and all their vehicles are removed."), "Total Warfare", LT("End the war"), function() TW.Cmd("war_end", {}) end, LT("Keep it"))
	end)

	-- Problems that stop a war, each with its fix (the server's problem list, sv_netcheck.lua).
	local alerts = Section(panel, "Alerts")
	Visible(alerts, false)
	local alertSig
	local function RebuildAlerts(items)
		local sig = {}
		for _, problem in ipairs(items) do sig[#sig + 1] = tostring(problem.Id) .. "|" .. tostring(problem.Text) .. "|" .. tostring(problem.Fix) end
		sig = table.concat(sig, "\n")
		if sig == alertSig then return end
		alertSig = sig
		alerts:Clear()
		Visible(alerts, #items > 0)
		for i, problem in ipairs(items) do
			if i > 4 then break end
			Note(alerts, tostring(problem.Text or ""), (problem.Sev or 1) >= 3 and ERROR or nil)
			if problem.Fix and problem.Id then Button(alerts, problem.FixLabel or "Fix it", function() TW.Cmd("fix", { id = problem.Id }) end) end
		end
	end

	-- Sides: who is fighting, how each base holds, and a place for you among them. Only while a war runs.
	local sides = Section(panel, "Sides")
	Visible(sides, false)
	local sideSig
	local function RebuildSides(bases, mine)
		local sig = {}
		for _, cfg in ipairs(bases) do
			sig[#sig + 1] = tostring(cfg.ID) .. "|" .. tostring(cfg.Name) .. "|" .. tostring(cfg.Hidden) .. "|" .. SideStatus(cfg, cfg.ID == mine)
		end
		sig = table.concat(sig, "\n")
		if sig == sideSig then return end
		sideSig = sig
		sides:Clear()
		for _, cfg in ipairs(bases) do
			local isMine, status = cfg.ID == mine, SideStatus(cfg, cfg.ID == mine)
			Note(sides, tostring(cfg.Name or "?") .. (status ~= "" and (" - " .. status) or ""), isMine and OK or nil)
			local _, buttons = ButtonRow(sides, {
				{ isMine and "Leave" or "Join", function() TW.Cmd("base_join", { id = isMine and "" or cfg.ID }) end },
				{ "Go there", function() TW.Cmd("base_goto", { id = cfg.ID }) end },
			})
			buttons[2]:SetEnabled(not (cfg.Hidden and not isMine))
		end
		Button(sides, "Fight for the side that needs help", function() TW.Cmd("base_join", { id = "auto" }) end)
	end

	-- The war that follows a won one (sv_siege.lua: the preset's Next for the winner). Only while no war runs.
	local nextCard = Section(panel, "The war is won")
	Visible(nextCard, false)
	local nextId
	local nextBtn = Button(nextCard, "", function() if nextId then TW.Cmd("preset", { id = nextId }) end end)
	local function RebuildNext(on)
		local id = not on and GetGlobal2String and GetGlobal2String("TW_NextWar", "") or ""
		local preset = id ~= "" and TW.Presets and TW.Presets.Find(id) or nil
		nextId = preset and preset.Id or nil
		Visible(nextCard, preset ~= nil)
		if preset then
			nextBtn:SetText(LT("Next: %s", LT(preset.Name)))
			nextBtn:SetTooltip(LT(preset.Text))
		end
	end

	-- Presets: one button each; hover for what the war is.
	local presets = Section(panel, "Presets")
	for _, preset in ipairs(TW.Presets and TW.Presets.List or {}) do
		local button = Button(presets, preset.Name, function()
			local start = function() TW.Cmd("preset", { id = preset.Id }) end
			if info.On then
				Derma_Query(LT("Start %s? The war running now ends first.", LT(preset.Name)), "Total Warfare", LT("Start it"), start, LT("Keep this war"))
			else
				start()
			end
		end)
		button:SetTooltip(LT(preset.Tag) .. "\n" .. SideNames(preset) .. "\n" .. LT(preset.Text))
	end

	-- AI skill: the same for every side.
	local skill = Section(panel, "AI skill")
	Choice(skill, "skill_aim", "Aim", LT("How wide gunners, riflemen and missile teams miss"), { LT("Recruit"), LT("Trained"), LT("Veteran"), LT("Elite") }, ctx)
	Choice(skill, "skill_detect", "Detection speed", LT("How long a crew takes from seeing you to opening fire"), { LT("Slow"), LT("Alert"), LT("Sharp"), LT("Instant") }, ctx)
	Choice(skill, "skill_rival", "Rival speed", LT("How fast the enemy studies your vehicle and builds its counter"), { LT("Patient"), LT("Steady"), LT("Quick"), LT("Relentless") }, ctx)

	-- Settings.
	local settings = Section(panel, "Settings")
	Choice(settings, "performance", "Performance", LT("How many fights run at once: same actions, same speed at every level"), { LT("Low"), LT("Medium"), LT("High") }, ctx)
	settings:CheckBox(LT("Show debug settings"), "tw_menu_debug")

	-- Debug: built the first time it is shown.
	local debugCards, systems, layerInfo
	local function BuildDebug()
		local sys = Section(panel, "Systems")
		systems = Note(sys, "")
		local upkeep = Section(panel, "Maintenance")
		Note(upkeep, LT("Rebuild what TW learned about this map after it changes, or start the campaign over."))
		local function AdminRow(form, defs)
			local bar = ButtonRow(form, defs)
			ctx.Admin[#ctx.Admin + 1] = bar
		end
		AdminRow(upkeep, { { "Rebuild navigation", function() TW.Cmd("nav_rebuild", {}) end }, { "Save map layout", function() TW.Cmd("save", {}) end } })
		AdminRow(upkeep, { { "Driving paths", function() RunConsoleCommand("tw_vnav_rebuild") end }, { "Roads", function() RunConsoleCommand("tw_ways_rebuild") end } })
		AdminRow(upkeep, { { "Territory at my height", function() TW.Cmd("layer", { mode = "here" }) end }, { "On the surface", function() TW.Cmd("layer", { mode = "surface" }) end } })
		layerInfo = Note(upkeep, "")
		AdminRow(upkeep, { { "Despawn every TW vehicle", function() RunConsoleCommand("tw_clear_units") end } })
		AdminRow(upkeep, { { "Start the campaign over", function()
			Derma_Query(LT("Forget the campaign? Sides, records and the day count start over."), "Total Warfare", LT("Start over"), function() RunConsoleCommand("tw_campaign_reset") end, LT("Keep it"))
		end } })
		local events = Section(panel, "Director events")
		AdminRow(events, { { "Radio", function() RunConsoleCommand("tw_director_force", "radio") end }, { "Windfall", function() RunConsoleCommand("tw_director_force", "windfall") end }, { "Reckoning", function() RunConsoleCommand("tw_director_force", "reckoning") end } })
		AdminRow(events, { { "Deserters", function() RunConsoleCommand("tw_director_force", "deserters") end }, { "Convoy", function() RunConsoleCommand("tw_director_force", "convoy") end } })

		-- Every setting: one registry page at a time, or a search over all of them.
		local every = Section(panel, "Every setting")
		local pick = every:ComboBox(LT("Page"))
		for _, page in ipairs(Spec.Pages) do pick:AddChoice(LT(page.Label), page.Id) end
		local search = every:TextEntry(LT("Search"))
		local rows = vgui.Create("DForm")
		rows:SetName(LT("Settings"))
		every:AddItem(rows)
		local fixedAdmin = ctx.Admin -- the buttons above stay; a page's rows come and go
		local function Show(id, query)
			rows:Clear()
			ctx.Bound, ctx.Admin = {}, {}
			for _, control in ipairs(fixedAdmin) do ctx.Admin[#ctx.Admin + 1] = control end
			local list = (query and query ~= "") and Spec.Search(query) or Spec.Rows(id)
			if #list == 0 then Note(rows, LT("No setting matches.")) end
			for _, row in ipairs(list) do SettingRow(rows, row, ctx) end
			if Update then Update(TW.MenuState) end
		end
		pick.OnSelect = function(_, _, _, id) search:SetValue("") Show(id) end
		search.OnChange = function(self) Show(nil, self:GetText()) end
		debugCards = { sys, upkeep, events, every }
		pick:ChooseOptionID(1)
	end
	local function ShowDebug(on)
		if on and not debugCards then BuildDebug() end
		for _, card in ipairs(debugCards or {}) do Visible(card, on) end
		panel:InvalidateLayout()
	end

	-- A hidden-until-needed item that runs the panel: the subscription to the server's state lasts while it is on screen.
	local tick = vgui.Create("DPanel")
	tick:SetPaintBackground(false)
	tick:SetTall(1)
	panel:AddItem(tick)
	local nextSub, shownDebug = 0, false
	tick.Think = function()
		local now = CurTime()
		if now >= nextSub then
			nextSub = now + 3
			TW.Cmd("sub", { on = true })
		end
		local cv = GetConVar("tw_menu_debug")
		local wantDebug = cv ~= nil and cv:GetBool()
		if wantDebug ~= shownDebug then
			shownDebug = wantDebug
			ShowDebug(wantDebug)
		end
		for _, entry in ipairs(ctx.Words) do
			local convar = GetConVar(entry.Name)
			local word = convar and entry.List[convar:GetInt()]
			if word and not entry.Combo:IsMenuOpen() and entry.Combo:GetText() ~= word then entry.Combo:SetValue(word) end
		end
	end

	Update = function(state)
		if not IsValid(tick) then Update = nil return end
		info.On = istable(state.Bases) and #state.Bases > 0
		info.CanEdit = state.CanEdit == true
		local myBase = state.MyFaction and state.MyFaction ~= "" and FindRow(state.Bases, "ID", state.MyFaction)
		head:SetText(myBase and LT("Fighting for %s. Supply %d.", myBase.Name or "?", math.floor(tonumber(myBase.Points) or 0)) or LT("On no side"))
		access:SetVisible(not info.CanEdit)
		RebuildSidesList(istable(state.Factions) and state.Factions or {})
		Visible(watch, info.On)
		endBtn:SetEnabled(info.CanEdit)
		RebuildAlerts(istable(state.Problems) and state.Problems or {})
		Visible(sides, info.On)
		if info.On then RebuildSides(state.Bases, state.MyFaction) end
		RebuildNext(info.On)
		if debugCards then
			local perf, nav = state.Perf or {}, state.Nav or {}
			local lines = {
				LT("Server tick %.1f ms, peak %.1f ms", perf.Avg or 0, perf.Peak or 0),
				LT("%d vehicles, %d soldiers in %d squads, %d waiting to spawn", state.UnitCount or 0, state.NPCs or 0, state.Squads or 0, perf.Queue or 0),
				LT("Navigation: %d points (%s)", nav.Count or 0, (nav.Source or "?") .. (nav.Ready and "" or (", " .. LT("building")))),
				LT("ACF-3: %s", state.HasVehicleMod and LT("ready") or LT("optional: armour and guns use GMod's own")),
				LT("Advanced Duplicator 2: %s", state.HasAD2 and LT("ready") or LT("optional: only for enlisting your own designs")),
				LT("ACF weapon pack: %s", state.SwepsUnused and LT("not used by NextBot soldiers") or (state.HasSweps and LT("ready") or LT("HL2 RPG fallback"))),
			}
			systems:SetText(table.concat(lines, "\n"))
			local ground = state.Layer
			if ground then
				layerInfo:SetText(ground.Mode == "fixed" and LT("The territory lies on the ground within 400 units of height %d (%d of %d navigation points).", ground.Z, ground.Kept, ground.Nodes)
					or ground.Mode == "surface" and LT("The territory lies on the surface, the ground under open sky, connected across the map (%d of %d navigation points).", ground.Kept, ground.Nodes)
					or LT("The territory uses all the connected ground (this map has no open sky)."))
			end
			for _, control in ipairs(ctx.Admin) do control:SetEnabled(info.CanEdit) end
			local now = CurTime()
			for _, binding in ipairs(ctx.Bound) do TW.MenuSync(binding, GetConVar(binding.Name), now) end
		end
		panel:InvalidateLayout()
	end
	if next(TW.MenuState) then Update(TW.MenuState) end
end

TW.BuildMenu = Build

-- A reload of this file rebuilds a panel already made, so its controls run the new code.
if IsValid(g_SpawnMenu) and controlpanel and controlpanel.Get then
	local made = controlpanel.Get(TOOL)
	if IsValid(made) and made:GetInitialized() then
		made:Clear()
		Build(made)
	end
end

--- Opens the spawn menu on the Total Warfare tool.
local function Open()
	if not (IsValid(g_SpawnMenu) and spawnmenu.ActivateTool) then return end
	g_SpawnMenu:Open()
	spawnmenu.ActivateTool(TOOL, true)
end
TW.OpenMenu = Open

concommand.Add("tw_menu", function() Open() end, nil, "Open the Total Warfare tool (Spawnmenu > Tools > Construction).")
