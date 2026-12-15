-- TW Command area, Settings: every setting TW has, the server's rules and the player's own, drawn from the registry
-- (sh_config.lua) by the plan in cl_menu_spec.lua: a page per group, a search over all of them, and the control each value
-- fits. No setting is named here: one registered and labelled appears on its own. Server rows go through TW.Cmd("cvar"),
-- which the server checks and clamps (sv_netcheck.lua), and are read-only without edit rights; a player's own rows set
-- their convars directly.
local K = TW.MenuKit
local LT, UI, C, Px, SENT_HOLD = K.LT, K.UI, K.C, K.Px, K.SENT_HOLD
local ButtonRow, Card, Slider, Entry, Combo, Note, Split = K.ButtonRow, K.Card, K.Slider, K.Entry, K.Combo, K.Note, K.Split
local Spec = TW.MenuSpec

local function ApplyNote(apply)
	if apply == "new" then return LT("Applies to what is made next") end
	if apply == "rebuild" then return LT("Applies after a rebuild") end
end

-- A server setting's control: slider, toggle, list of choices or text, each sent to the server and kept in step.
local function ServerControl(row, binding)
	local convar = GetConVar("tw_" .. row.Name)
	local control
	if row.Kind == "slider" then
		control = Slider(row.Min, row.Max, row.Dec)
		control:SetValue(convar and convar:GetFloat() or row.Min)
		control.OnValueChanged = function(self, value)
			if self.TW_Sync then return end
			binding.Until = CurTime() + 0.4 + SENT_HOLD
			timer.Create("TW_CV_" .. row.Name, 0.4, 1, function() TW.Cmd("cvar", { name = row.Name, value = math.Round(value, row.Dec) }) end)
		end
		binding.Slider = true
	elseif row.Kind == "toggle" then
		control = vgui.Create("TWUI_Toggle")
		control:SetChecked(convar ~= nil and convar:GetBool())
		control.OnChange = function(_, value)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = value and 1 or 0 })
		end
	elseif row.Kind == "choice" then
		control = Combo()
		for _, choice in ipairs(row.Choices) do control:AddChoice(choice, choice) end
		control:SetValue(convar and convar:GetString() or "")
		control.OnSelect = function(_, _, _, data)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = data })
		end
		binding.Text = true
	else
		control = Entry()
		control:SetValue(convar and convar:GetString() or "")
		control.OnEnter = function(self)
			binding.Until = CurTime() + SENT_HOLD
			TW.Cmd("cvar", { name = row.Name, value = self:GetText() })
		end
		binding.Text = true
	end
	return control
end

-- The player's own setting: a toggle, slider or key binder on their convar.
local function ClientControl(row, binding)
	local name = "tw_" .. row.Name
	local control
	if row.Kind == "slider" then
		control = Slider(row.Min, row.Max, row.Dec)
		control:SetConVar(name)
	elseif row.Kind == "key" then
		control = vgui.Create("DBinder")
		control:SetTall(Px(30))
		control:SetConVar(name)
	else
		control = vgui.Create("TWUI_Toggle")
		control:SetConVar(name)
		local send = control.OnChange
		control.OnChange = function(self, checked) binding.Until = CurTime() + SENT_HOLD send(self, checked) end
		return control, true
	end
	return control, false
end

--- Adds a card of Rows (TW.MenuSpec rows) to Parent. Ctx collects what a state update refreshes: Ctx.Bound (bindings
--- for TW.MenuSync) and Ctx.Admin (server controls, enabled only with edit rights). WithPage puts each row's page name
--- in its hint (search results).
function K.SettingRows(parent, title, note, rows, ctx, withPage)
	local card = Card(parent, title, note)
	local pageLabel = {}
	for _, page in ipairs(Spec.Pages) do pageLabel[page.Id] = page.Label end
	for _, row in ipairs(rows) do
		local binding = { Name = "tw_" .. row.Name }
		local control, sync
		if row.Realm == "server" then
			control, sync = ServerControl(row, binding), true
			ctx.Admin[#ctx.Admin + 1] = control
		else
			control, sync = ClientControl(row, binding)
		end
		local parts = {}
		if withPage then parts[#parts + 1] = LT(pageLabel[row.Info.Group] or "") end
		if row.Hint then parts[#parts + 1] = LT(row.Hint) end
		parts[#parts + 1] = ApplyNote(row.Info.Apply)
		control:SetTooltip("tw_" .. row.Name .. "\n" .. row.Help)
		local wide = (row.Kind == "slider" and Px(320)) or ((row.Kind == "text" or row.Kind == "choice") and Px(240)) or (row.Kind == "key" and Px(140)) or nil
		UI.Row(card, LT(row.Title), #parts > 0 and table.concat(parts, "  ·  ") or nil, control, wide)
		if sync then binding.Ctl = control ctx.Bound[#ctx.Bound + 1] = binding end
	end
	return card
end

--- Brings Ctx (K.SettingRows) up to State: edit rights and every control's current value.
function K.SettingSync(ctx, state)
	for _, control in ipairs(ctx.Admin) do control:SetEnabled(state.CanEdit == true) end
	local now = CurTime()
	for _, binding in ipairs(ctx.Bound) do TW.MenuSync(binding, GetConVar(binding.Name), now) end
end

-- Actions that belong with a page's settings, below its rows.
local Extras = {}
function Extras.territory(scroll, ctx)
	local card = Card(scroll, "Territory layer", "admins")
	local layerInfo = Note(card, "", C.Dim)
	ctx.Admin[#ctx.Admin + 1] = ButtonRow(card, { { "Use my height", function() TW.Cmd("layer", { mode = "here" }) end, "primary" },
		{ "Back to the surface", function() TW.Cmd("layer", { mode = "surface" }) end } })
	ctx.Live[#ctx.Live + 1] = function(state)
		local ground = state.Layer
		if not ground then return end
		layerInfo:SetText(ground.Mode == "fixed" and LT("The territory lies on the ground within 400 units of height %d (%d of %d navigation points).", ground.Z, ground.Kept, ground.Nodes)
			or ground.Mode == "surface" and LT("The territory lies on the surface, the ground under open sky, connected across the map (%d of %d navigation points).", ground.Kept, ground.Nodes)
			or LT("The territory uses all the connected ground (this map has no open sky)."))
	end
end
function Extras.maintenance(scroll, ctx)
	local card = Card(scroll, "Maintenance", "admins", C.Warn)
	ctx.Admin[#ctx.Admin + 1] = ButtonRow(card, { { "Save this map's layout", function() TW.Cmd("save", {}) end },
		{ "Rebuild navigation", function() TW.Cmd("nav_rebuild", {}) end } })
	ctx.Admin[#ctx.Admin + 1] = ButtonRow(card, { { "Despawn every TW vehicle", function() RunConsoleCommand("tw_clear_units") end, "danger" } })
end

local function BuildSettings(page, panels)
	page:Add("TWUI_Head"):Set(LT("Settings"), LT("Every setting"),
		LT("Server rules apply to everyone and need edit rights. Your HUD, sound and view are just for you. Hover a control for its console name."))
	local fill, left = Split(page, LEFT, 240)
	local search = Entry()
	search:SetParent(left)
	search:Dock(TOP)
	search:DockMargin(0, 0, 0, Px(10))
	search:SetPlaceholderText(LT("Search every setting"))
	local scroll = UI.Scroll(fill)
	local navs, ctx, lastState, shownId = {}, nil, nil, nil

	local function Refresh(state)
		if not (ctx and state) then return end
		K.SettingSync(ctx, state)
		for _, live in ipairs(ctx.Live) do live(state) end
	end
	local function Show(id, query)
		scroll:Clear()
		ctx = { Bound = {}, Admin = {}, Live = {} }
		local hits = query and Spec.Search(query) or {}
		if query and query ~= "" then
			if #hits == 0 then Note(scroll, LT("No setting matches."), C.Faint)
			else K.SettingRows(scroll, "Search", LT("%d settings", #hits), hits, ctx, true) end
		else
			shownId = id or shownId or Spec.Pages[1].Id
			for _, p in ipairs(Spec.Pages) do
				if p.Id == shownId then
					K.SettingRows(scroll, p.Label, p.Note, Spec.Rows(p.Id), ctx)
					if Extras[p.Id] then Extras[p.Id](scroll, ctx) end
				end
			end
		end
		for pageId, nav in pairs(navs) do nav.Sel = (not query or query == "") and pageId == shownId end
		Refresh(lastState or TW.MenuState)
	end

	local section
	local heading = { main = "The game", server = "Advanced and debug", client = "Yours" }
	for i, p in ipairs(Spec.Pages) do
		if (p.Section or p.Realm) ~= section then
			section = p.Section or p.Realm
			local label = left:Add("DLabel")
			label:Dock(TOP)
			label:SetFont("TWUI.Caps")
			label:SetTextColor(C.Faint)
			label:SetText(UI.Upper(LT(heading[section])))
			label:DockMargin(Px(4), Px(i > 1 and 10 or 0), 0, Px(4))
		end
		local nav = left:Add("TWUI_Nav")
		nav:Setup(string.format("%02d", i), LT(p.Label))
		nav:Dock(TOP)
		nav.DoClick = function() search:SetValue("") Show(p.Id) end
		navs[p.Id] = nav
	end
	search.OnChange = function(self) Show(nil, self:GetText()) end
	page.Focus = function(id) search:SetValue("") Show(id) end
	Show(nil)

	panels.Settings = function(state)
		lastState = state
		Refresh(state)
	end
end

K.Area(10, "settings", "Settings", BuildSettings, "Admin")
