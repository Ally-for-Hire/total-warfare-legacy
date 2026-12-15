-- TW Command area, Bases: the adjust panel for one base on the map. Buff or nerf a side, give it supply, set how many
-- vehicles it fields, make it an ally of another base, or pause it. Every control is one base_update (a partial config:
-- ApplyConfig in tw_base/init.lua skips the fields left out) or one base_supply; the server clamps both (sv_netcheck.lua).
-- Alliances are numbers: bases sharing a nonzero number are allies (sv_factions.lua TW.BasesHostile).
local K = TW.MenuKit
local LT, UI, C, Px, Btn, ColorFromVec = K.LT, K.UI, K.C, K.Px, K.Btn, K.ColorFromVec

local RATES = { 0.5, 1, 1.5, 2, 3 }
local GRANTS = { { "Take 500", -500 }, { "Give 500", 500 }, { "Give 1000", 1000 }, { "Fill it up", 2500 } }
local LIMITS = { 0, 2, 4, 6, 8, 12, 16 }

local function Update(id, cfg) TW.Cmd("base_update", { id = id, cfg = cfg }) end

-- One labelled line of buttons; Refresh marks the one that matches the base's value.
local function Segments(parent, label, note, defs)
	local line = parent:Add("DPanel")
	line:Dock(TOP)
	line:SetTall(Px(note and 78 or 66))
	line:DockMargin(0, 0, 0, Px(10))
	line.Paint = function(_, w)
		UI.Text(UI.Upper(LT(label)), "TWUI.Caps", 0, 0, C.Dim)
		if note then UI.Text(LT(note), "TWUI.Small", w, 0, C.Faint, TEXT_ALIGN_RIGHT) end
		return true
	end
	local row = line:Add("DPanel")
	row:Dock(BOTTOM)
	row:SetTall(Px(38))
	row:SetPaintBackground(false)
	local buttons = {}
	for i, def in ipairs(defs) do
		local button = Btn(row, def[1], def[2])
		button:Dock(LEFT)
		button:DockMargin(i > 1 and Px(6) or 0, 0, 0, 0)
		button.Value = def[3]
		buttons[i] = button
	end
	row.PerformLayout = function(_, width)
		local each = math.floor((width - Px(6) * (#buttons - 1)) / #buttons)
		for _, button in ipairs(buttons) do button:SetWide(each) end
	end
	line.Buttons = buttons
	line.Mark = function(_, value) for _, button in ipairs(buttons) do button:SetKind(button.Value == value and "primary" or "ghost") end end
	return line
end

--- Builds the panel inside Parent (hidden). Returns it; panel:Open(id) shows one base, panel:Refresh(state) keeps it live.
function K.BaseAdjust(parent, onBack)
	local panel = parent:Add("DPanel")
	panel:Dock(FILL)
	panel:SetPaintBackground(false)
	panel:SetVisible(false)
	local base, bases = nil, {}

	local head = panel:Add("DPanel")
	head:Dock(TOP)
	head:SetTall(Px(84))
	head:DockMargin(0, 0, 0, Px(12))
	head.Paint = function(_, w, h)
		if not base then return true end
		local col = ColorFromVec(base.Color)
		UI.Rect(0, 0, w, h, C.Raised)
		UI.Glow(0, 0, w * 0.4, h, col, 30)
		UI.Rect(0, 0, Px(4), h, col)
		UI.Text(base.Name or "?", "TWUI.H1", Px(18), Px(12), C.Bright)
		local stats = base.Stats or {}
		UI.Text(UI.Upper(LT("Supply %d   ·   vehicles %d / %d   ·   regions %d   ·   kills %d, lost %d", base.Points or 0, base.Units or 0,
			base.CapNow or base.MaxUnits or 0, base.RegionsHeld or 0, stats.Kills or 0, stats.Lost or 0)), "TWUI.Caps", Px(18), Px(50), C.Dim)
		if base.Active == false then UI.Text(UI.Upper(LT("Paused")), "TWUI.Big", w - Px(150), Px(28), C.Warn, TEXT_ALIGN_RIGHT) end
		return true
	end
	local back = Btn(head, "Back", onBack)
	back:SetSize(Px(120), Px(34))
	head.PerformLayout = function(_, w, h) back:SetPos(w - back:GetWide() - Px(14), (h - back:GetTall()) / 2) end

	local scroll = UI.Scroll(panel)
	local function Id() return base and base.ID end

	local rateDefs = {}
	for _, r in ipairs(RATES) do rateDefs[#rateDefs + 1] = { "x" .. r, function() Update(Id(), { Income = r }) end, r } end
	local rate = Segments(scroll, "Supply rate", "how fast it earns what it spends on vehicles and squads", rateDefs)

	local grantDefs = {}
	for _, g in ipairs(GRANTS) do grantDefs[#grantDefs + 1] = { g[1], function() TW.Cmd("base_supply", { id = Id(), amount = g[2] }) end } end
	Segments(scroll, "Supply now", "give or take supply at once", grantDefs)

	local limitDefs = {}
	for _, n in ipairs(LIMITS) do limitDefs[#limitDefs + 1] = { tostring(n), function() Update(Id(), { MaxUnits = n }) end, n } end
	local limit = Segments(scroll, "Vehicle limit", "most vehicles it fields at once", limitDefs)

	local army = Segments(scroll, "Army", nil, {
		{ "Fighting", function() Update(Id(), { Active = true }) end, true },
		{ "Paused", function() Update(Id(), { Active = false }) end, false },
		{ "Despawn its vehicles", function() TW.Cmd("base_clear_units", { id = Id() }) end, "none" },
	})

	local allyCard = K.Card(scroll, "Allies", "allies never fight; an alliance is shared, so leaving one leaves all its members")
	local allySig

	local function FillAllies()
		local sig = {}
		for _, b in ipairs(bases) do sig[#sig + 1] = tostring(b.ID) .. ":" .. tostring(b.Alliance) end
		sig = tostring(Id()) .. table.concat(sig, ",")
		if sig == allySig then return end
		allySig = sig
		for _, child in ipairs(allyCard:GetChildren()) do if child.TW_Ally then child:Remove() end end
		local mine = base.Alliance or 0
		local used = {}
		for _, b in ipairs(bases) do used[b.Alliance or 0] = true end
		for _, other in ipairs(bases) do
			if other.ID ~= base.ID then
				local allied = mine > 0 and other.Alliance == mine
				local row = allyCard:Add("DPanel")
				row.TW_Ally = true
				row:Dock(TOP)
				row:SetTall(Px(40))
				row:DockMargin(0, 0, 0, Px(6))
				local col = ColorFromVec(other.Color)
				row.Paint = function(_, w, h)
					UI.Rect(0, 0, w, h, C.Panel)
					UI.Rect(0, 0, Px(4), h, col)
					UI.Text(other.Name or "?", "TWUI.Big", Px(14), h / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
					UI.Text(UI.Upper(LT(allied and "Allied" or "Hostile")), "TWUI.Caps", w - Px(190), h / 2, allied and C.Good or C.Bad, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
					return true
				end
				local toggle = Btn(row, allied and "Break alliance" or "Make allies", function()
					if allied then Update(base.ID, { Alliance = 0 }) return end
					local n = (other.Alliance or 0) > 0 and other.Alliance or (mine > 0 and mine) or nil
					if not n then for i = 1, 99 do if not used[i] then n = i break end end end
					if not n then return end
					if mine ~= n then Update(base.ID, { Alliance = n }) end
					if other.Alliance ~= n then Update(other.ID, { Alliance = n }) end
				end, allied and "danger" or nil)
				toggle:Dock(RIGHT)
				toggle:SetWide(Px(170))
				toggle:DockMargin(0, Px(4), Px(4), Px(4))
			end
		end
		allyCard:InvalidateLayout()
	end

	function panel:Open(id) self.Want = id allySig = nil self:SetVisible(true) end

	function panel:Refresh(state)
		bases = state.Bases or {}
		base = nil
		for _, b in ipairs(bases) do if b.ID == self.Want then base = b end end
		if not base then if self:IsVisible() then onBack() end return end
		rate:Mark(base.Income)
		limit:Mark(base.MaxUnits)
		army:Mark(base.Active ~= false)
		FillAllies()
	end

	return panel
end
