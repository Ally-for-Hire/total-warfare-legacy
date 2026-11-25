-- PB Command: the PB menu. An instrument-panel frame (cl_style.lua) with a navigation rail of six areas:
--   Command      the war on one screen: start or join with one button, alerts with a fix each, the sides
--   Forces       bases: identity, doctrine, production, roster
--   Garage       the vehicle library
--   Battlefield  the war map: the war from above, capture zones on it (cl_warmap.lua)
--   Tuning       every setting, in labelled cards (server rules, performance shortcuts, your HUD and sound)
--   Systems      health and cost read-outs
-- Opened from the context menu (hold C: the PB Command icon; right-click a PB base or zone to open it there), the
-- console (pb_menu [area]) or Spawnmenu > Utilities > PB. Nothing behind the Command area is ever required.

PB.MenuState = PB.MenuState or {}
-- Every visible menu string goes through LT (translated by its English text; the helpers below do it for their labels).
local function LT(text, ...) return PB.LT and PB.LT(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end

--- Sends a command. Payloads over the server's limit are refused here rather than sent to be dropped.
function PB.Cmd(name, args)
	local data = util.Compress(util.TableToJSON(args or {}))
	if not data or #data > 8000 or #name > 24 then return false end
	net.Start(PB.Net.Cmd)
	net.WriteString(name)
	net.WriteUInt(#data, 16)
	net.WriteData(data, #data)
	net.SendToServer()
	return true
end

local Menu -- the open frame, if any

--- The server sends only the sections that changed (Live, Bases, Zones, Vehicles, Mine). Merge them into one state and
--- lift the fields of Live and Mine to the top so panels read S.CanEdit, S.Nav, S.Problems directly.
local function Merge(tbl)
	local s = PB.MenuState
	for key, val in pairs(tbl) do s[key] = val end
	for _, sec in ipairs({ "Live", "Mine" }) do
		if tbl[sec] and istable(tbl[sec]) then
			for key, val in pairs(tbl[sec]) do s[key] = val end
		end
	end
	s.Nav, s.Perf = s.Nav or {}, s.Perf or {}
	return s
end

net.Receive(PB.Net.State, function()
	local kind = net.ReadString()
	local size = net.ReadUInt(32)
	if size == 0 or size > 60000 then return end
	local json = util.Decompress(net.ReadData(size) or "")
	local tbl = json and util.JSONToTable(json)
	if not istable(tbl) then return end
	if kind == "state" then
		local s = Merge(tbl)
		if IsValid(Menu) then Menu:OnState(s) end
	elseif kind == "files" and IsValid(Menu) then
		Menu:OnFiles(tbl)
	end
end)

-- Building blocks ------------------------------------------------------------------------------------------------

local UI = PB.UI
local C, Px = UI.C, UI.Px

local function Btn(parent, text, fn, kind)
	local b = parent:Add("PBUI_Button")
	b:SetText(UI.Upper(LT(text)))
	b:SetKind(kind or "ghost")
	b.DoClick = fn
	return b
end

--- Buttons side by side in one row, sharing its width. Defs: { { text, fn, kind }, ... }. Returns the row and buttons.
local function ButtonRow(parent, defs)
	local row = parent:Add("DPanel")
	row:Dock(TOP)
	row:SetTall(Px(36))
	row:DockMargin(0, Px(4), 0, Px(4))
	row:SetPaintBackground(false)
	local made = {}
	for i, d in ipairs(defs) do
		local b = Btn(row, d[1], d[2], d[3])
		b:Dock(LEFT)
		b:DockMargin(i > 1 and Px(8) or 0, 0, 0, 0)
		made[i] = b
	end
	row.PerformLayout = function(_, w)
		local n = 0
		for _, b in ipairs(made) do if b:IsVisible() then n = n + 1 end end
		if n == 0 then return end
		local each = math.floor((w - Px(8) * (n - 1)) / n)
		for _, b in ipairs(made) do b:SetWide(each) end
	end
	return row, made
end

local function Card(parent, title, note, accent)
	local c = parent:Add("PBUI_Card")
	c:SetTitle(LT(title), note and LT(note) or nil)
	if accent then c:SetAccent(accent) end
	return c
end

local function Slider(min, max, dec)
	local s = vgui.Create("DNumSlider")
	s:SetMinMax(min, max)
	s:SetDecimals(dec or 0)
	s:SetTall(Px(30))
	s.Label:SetVisible(false)
	s.TextArea:SetFont("PBUI.Body")
	s.TextArea:SetWide(Px(64))
	return s
end

local SENT_HOLD = 1 -- s a control keeps the player's own value after a change, while it travels to the server and back
--- Shows a setting's current value (Cv) on its control (Bound = { Ctl, Slider, Until }) unless the player is dragging it
--- or changed it before Until; a refresh never sends the value back (PB_Sync tells the slider's OnValueChanged).
function PB.MenuSync(bound, cv, now)
	if not cv or now < (bound.Until or 0) then return end
	local c = bound.Ctl
	if bound.Slider then
		if c:IsEditing() == true then return end
		local have, v = tonumber(c:GetValue()), cv:GetFloat()
		if have and v and math.abs(have - v) > 1e-4 then
			c.PB_Sync = true
			c:SetValue(v)
			c.PB_Sync = nil
		end
	elseif c:GetChecked() ~= cv:GetBool() then
		c:SetChecked(cv:GetBool())
	end
end

local function Entry()
	local e = vgui.Create("DTextEntry")
	e:SetFont("PBUI.Body")
	e:SetTall(Px(30))
	return e
end

local function Combo()
	local c = vgui.Create("DComboBox")
	c:SetFont("PBUI.Body")
	c:SetTall(Px(30))
	return c
end

local function Note(parent, text, col)
	local l = parent:Add("DLabel")
	l:SetFont("PBUI.Small")
	l:SetTextColor(col or C.Dim)
	l:SetText(text)
	l:SetWrap(true)
	l:SetAutoStretchVertical(true)
	l:Dock(TOP)
	l:DockMargin(Px(8), Px(2), Px(8), Px(8))
	return l
end

local function List(parent, cols)
	local l = parent:Add("DListView")
	l:SetMultiSelect(false)
	l:SetHeaderHeight(Px(28))
	l:SetDataHeight(Px(26))
	for _, c in ipairs(cols) do
		local col = l:AddColumn(UI.Upper(LT(c[1])))
		col.Header:SetFont("PBUI.Caps")
		if c[2] then col:SetFixedWidth(Px(c[2])) end
	end
	return l
end

local function Selected(items)
	local _, line = items:GetSelectedLine()
	return line and line.PB_Key
end

-- Fills a DListView in PB's fonts, keeping the selected key selected. A state tick whose keys and cells are the same
-- as the last fill rebuilds nothing (no rows swapped under the cursor): each line only gets its fresh row.
local function Refill(items, rows, keyOf, cols)
	local cells, sig = {}, {}
	for i, r in ipairs(rows) do
		local c = cols(r)
		cells[i] = c
		local n = #sig
		sig[n + 1] = tostring(keyOf(r))
		for j = 1, #c do sig[n + 1 + j] = tostring(c[j]) end
		sig[#sig + 1] = "\n"
	end
	sig = table.concat(sig, "\t")
	local lines = items.PB_Lines
	if items.PB_Sig == sig and lines then
		for i, r in ipairs(rows) do lines[i].PB_Row = r end
		return
	end
	lines = {}
	items.PB_Sig, items.PB_Lines = sig, lines
	local keep = Selected(items)
	local scroll = items.VBar and items.VBar:GetScroll() or 0
	items:Clear()
	for i, r in ipairs(rows) do
		local line = items:AddLine(unpack(cells[i]))
		for _, lab in pairs(line.Columns or {}) do lab:SetFont("PBUI.Small") end
		line.PB_Key = keyOf(r)
		line.PB_Row = r
		lines[i] = line
		if line.PB_Key == keep then line:SetSelected(true) end
	end
	if items.VBar then items.VBar:SetScroll(scroll) end
end
PB.MenuRefill = Refill

--- Selects the line whose key is Key; true when found.
local function SelectKey(items, key)
	for _, line in ipairs(items:GetLines() or {}) do
		if line.PB_Key == key then items:SelectItem(line) return true end
	end
	return false
end

local function FindRow(rows, field, key)
	for _, r in ipairs(rows or {}) do if r[field] == key then return r end end
end

--- Server colours arrive as { x, y, z } in 0..1 (JSON has no Vector type).
local function ColorFromVec(v)
	if istable(v) or isvector(v) then
		local r, g, b = tonumber(v.x), tonumber(v.y), tonumber(v.z)
		if r and g and b then return Color(math.Clamp(r, 0, 1) * 255, math.Clamp(g, 0, 1) * 255, math.Clamp(b, 0, 1) * 255) end
	end
	return Color(255, 255, 255)
end

local function Say(text, col)
	chat.AddText(col or C.Accent, "[PB] ", color_white, text)
end

--- "Red Lions", "Red Lions vs Blue Wolves", "A, B and C" for the headline.
local function NameList(bases)
	local n = {}
	for _, b in ipairs(bases) do n[#n + 1] = b.Name or "?" end
	if #n <= 2 then return table.concat(n, " vs ") end
	return table.concat(n, ", ", 1, #n - 1) .. " and " .. n[#n]
end

local function SevColor(sev) return (sev or 1) >= 3 and C.Bad or ((sev or 1) == 2 and C.Warn or C.Accent) end

-- Two columns: a fixed-width side (Wide, docked Side) and the rest. Returns fill, side.
local function Split(parent, side, wide)
	local s = parent:Add("DPanel")
	s:Dock(side)
	s:SetWide(Px(wide))
	s:DockMargin(side == RIGHT and Px(18) or 0, 0, side == LEFT and Px(18) or 0, 0)
	s:SetPaintBackground(false)
	local f = parent:Add("DPanel")
	f:Dock(FILL)
	f:SetPaintBackground(false)
	return f, s
end

-- Command ----------------------------------------------------------------------------------------------------------

local function BuildCommand(page, panels)
	local head = page:Add("PBUI_Head")
	head:Set(LT("Command"), LT("Checking on the war..."), "")

	-- The one big button. What it does depends on the state; the player never chooses between buttons.
	local go = Btn(page, "", function(me) if me.Action then me.Action() end end, "primary")
	go:Dock(TOP)
	go:SetTall(Px(58))
	go:SetFont("PBUI.H1")
	go:DockMargin(0, 0, 0, Px(16))

	local fill, side = Split(page, RIGHT, 390)
	local sides = Card(UI.Scroll(fill), "Sides")

	local alerts = Card(side, "Alerts")
	local controls = Card(side, "War controls")
	ButtonRow(controls, {
		{ "Start a battle", function() PB.Cmd("war_start", { sides = 2, battle = true }) end },
	})
	local _, warBtns = ButtonRow(controls, {
		{ "Add another side", function() PB.Cmd("war_start", { add = true }) end },
		{ "End the war", function()
			Derma_Query(LT("End the war? The armies it placed and all their vehicles are removed; bases you placed yourself stay."), "PB", LT("End the war"), function() PB.Cmd("war_end", {}) end, LT("Keep it"))
		end, "danger" },
	})
	local hud = vgui.Create("PBUI_Toggle")
	hud:SetConVar("pb_hud")
	UI.Row(controls, LT("War HUD"), LT("Zones, vehicles, scores and the radio on screen"), hud)
	-- The war across maps (sv_campaign.lua): the day and every side's record and rank, best first.
	local camp = Card(side, "Campaign")
	local campText = camp:Add("DLabel")
	campText:Dock(TOP)
	campText:SetFont("PBUI.Body")
	campText:SetTextColor(C.Dim)
	campText:SetWrap(true)
	campText:SetAutoStretchVertical(true)

	local probSig, sideSig, sideRows = nil, nil, {}

	local function RebuildAlerts(items)
		local sig = {}
		for _, p in ipairs(items) do sig[#sig + 1] = tostring(p.Id) .. "|" .. tostring(p.Text) .. "|" .. tostring(p.Sev) .. "|" .. tostring(p.FixLabel) end
		sig = table.concat(sig, "\n")
		if sig == probSig then return end
		probSig = sig
		for _, c in ipairs(alerts:GetChildren()) do c:Remove() end
		alerts:SetTitle(LT("Alerts"), #items > 0 and tostring(#items) or nil)
		if #items == 0 then
			local ok = alerts:Add("DPanel")
			ok:Dock(TOP)
			ok:SetTall(Px(44))
			ok.Paint = function(_, w, h)
				UI.Glow(0, 0, w, h, C.Good, 30)
				UI.Rect(0, 0, Px(4), h, C.Good)
				UI.Text(UI.Upper(LT("All clear")), "PBUI.Big", Px(16), h / 2, C.Good, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
				return true
			end
		end
		for i, p in ipairs(items) do
			if i > 6 then break end
			local col = SevColor(p.Sev)
			-- Server-built text is translated by the row's id ("pb.problem.<id>", "pb.fix.<fix>", "pb.link.<id>"), else
			-- shown as the server sent it (rows with live numbers in their id keep the English).
			local text = tostring(p.Text or "")
			if p.Id and PB.L then
				local base = p.AskAdmin and text:gsub(" Ask an admin to fix it%.$", "") or text
				local tr = PB.L("problem." .. tostring(p.Id), base)
				if tr ~= base then text = tr .. (p.AskAdmin and (" " .. LT("Ask an admin to fix it.")) or "") end
			end
			local row = alerts:Add("DPanel")
			row:Dock(TOP)
			row:DockMargin(0, 0, 0, Px(6))
			row:DockPadding(Px(14), Px(8), Px(10), Px(8))
			row.Paint = function(_, w, h)
				UI.Rect(0, 0, w, h, C.Raised)
				UI.Glow(0, 0, w * 0.6, h, col, 26)
				UI.Rect(0, 0, Px(4), h, col)
				return true
			end
			-- A fix button, or a link to copy when the fix is installing something. Informational rows have neither.
			local act
			if p.Fix and p.Id then
				act = Btn(row, PB.L and PB.L("fix." .. tostring(p.Fix), p.FixLabel or "Fix it") or (p.FixLabel or "Fix it"), function() PB.Cmd("fix", { id = p.Id }) end, "primary")
			elseif isstring(p.Link) then
				act = Btn(row, PB.L and PB.L("link." .. tostring(p.Id), p.LinkLabel or LT("Copy link")) or (p.LinkLabel or "Copy link"), function()
					SetClipboardText(p.Link)
					Say(LT("Link copied. Paste it into your web browser."))
				end)
			end
			local t = row:Add("DLabel")
			t:SetFont("PBUI.Small")
			t:SetTextColor(C.Text)
			t:SetText(text)
			t:SetWrap(true)
			t:SetAutoStretchVertical(true)
			t:Dock(TOP)
			t:SetTooltip(text)
			if act then
				act:Dock(TOP)
				act:SetTall(Px(28))
				act:DockMargin(0, Px(6), 0, 0)
			end
			row.PerformLayout = function(me)
				local _, top, _, bottom = me:GetDockPadding()
				local need = top + bottom + t:GetTall() + (act and act:GetTall() + Px(6) or 0)
				if me:GetTall() ~= need then me:SetTall(need) end
			end
		end
		alerts:InvalidateLayout()
	end

	local function RebuildSides(bases, mine)
		local sig = {}
		for _, b in ipairs(bases) do sig[#sig + 1] = tostring(b.ID) end
		sig = table.concat(sig, ",") .. "|" .. tostring(mine)
		if sig ~= sideSig then
			sideSig = sig
			for _, c in ipairs(sides:GetChildren()) do c:Remove() end
			sideRows = {}
			if #bases == 0 then Note(sides, LT("No sides yet. The big button above sets up a war for you.")) end
			for _, b in ipairs(bases) do
				local row = sides:Add("DPanel")
				row:Dock(TOP)
				row:SetTall(Px(78))
				row:DockMargin(0, 0, 0, Px(8))
				local d = { Name = "", Col = C.Accent, Stats = "", Frac = 0, Anim = 0, Mine = mine == b.ID }
				row.D = d
				row.Paint = function(me, w, h)
					local hot = me:IsHovered() or me:IsChildHovered()
					UI.Rect(0, 0, w, h, C.Raised)
					UI.Glow(0, 0, w * 0.55, h, d.Col, hot and 60 or 32)
					UI.Rect(0, 0, Px(6), h, d.Col)
					local tw = UI.Text(d.Name, "PBUI.Big", Px(22), Px(12), C.Bright)
					if d.Mine then UI.Text(d.MineText, "PBUI.Caps", Px(32) + tw, Px(17), C.Accent) end
					UI.Text(d.Stats, "PBUI.Small", Px(22), Px(40), C.Dim)
					d.Anim = UI.Ease(d.Anim, d.Frac, 6)
					UI.Rect(Px(22), h - Px(13), Px(240), Px(3), C.Line)
					UI.Rect(Px(22), h - Px(13), Px(240) * d.Anim, Px(3), d.Col)
					return true
				end
				local id = b.ID
				local join = Btn(row, d.Mine and "Leave this side" or "Fight for this side", function() PB.Cmd("base_join", { id = d.Mine and "" or id }) end, d.Mine and "ghost" or "primary")
				join:Dock(RIGHT)
				join:SetWide(Px(200))
				join:DockMargin(0, Px(21), Px(16), Px(21))
				sideRows[id] = d
			end
			sides:InvalidateLayout()
		end
		for _, b in ipairs(bases) do
			local d = sideRows[b.ID]
			if d then
				d.Col = ColorFromVec(b.Color)
				d.Name = UI.Upper(b.Name or "?")
				d.MineText = UI.Upper(LT("Your side"))
				local nu, cap = b.Units or 0, b.CapNow or b.Units or 0
				d.Frac = cap > 0 and nu / cap or 0
				d.Stats = LT("%d of %d vehicles   ·   supply %d   ·   %d zones   ·   %d kills, %d lost", nu, cap, b.Points or 0, b.ZonesHeld or 0,
					b.Stats and b.Stats.Kills or 0, b.Stats and b.Stats.Lost or 0) .. (b.DiffNote and ("   ·   " .. b.DiffNote) or "")
			end
		end
	end

	panels.Command = function(s)
		local bases, edit = s.Bases or {}, s.CanEdit == true
		local mine = s.MyFaction
		if mine == "" then mine = nil end
		local myBase = mine and FindRow(bases, "ID", mine)
		if mine and not myBase then mine = nil end

		-- Headline and sub line: say what is happening in a sentence, and what happens to me.
		local title, sub
		if #bases == 0 then
			title = LT("No war yet")
			sub = edit and LT("Press the button and PB picks the ground, the names and the colours for you.") or LT("An admin needs to start the war. You can watch from here as soon as one is running.")
		elseif #bases == 1 then
			title = LT("%s has no enemy", NameList(bases))
			sub = edit and LT("Add another side and the fighting starts.") or LT("An admin needs to add an enemy.")
		else
			title = NameList(bases)
			if myBase then
				sub = LT("You are fighting for %s. Its units will not shoot you.", myBase.Name)
			elseif #(s.MyAggro or {}) > 0 and GetConVar("pb_hud_intel"):GetBool() then
				sub = LT("%s treats you as an enemy for %d more seconds. Join a side and it stops.", s.MyAggro[1].Name, s.MyAggro[1].Left)
			else
				-- the server's two rules for a player with no side (replicated settings; sv_netcheck.lua NC.NeutralStance)
				local everyone, armed = GetConVar("pb_players_hostile"), GetConVar("pb_armed_hostile")
				if everyone and everyone:GetBool() then
					sub = LT("You are on nobody's side: every army treats you as an enemy. Join a side to fight.")
				elseif armed and armed:GetBool() then
					sub = LT("You are on nobody's side: nobody shoots you on foot unless you attack, but an armed ACF vehicle of yours is a target. Join a side to fight, or just watch.")
				else
					sub = LT("You are on nobody's side: nobody shoots you unless you attack. Join a side to fight, or just watch.")
				end
			end
		end
		head:Set(LT("Command"), title, sub)

		if #bases < 2 then
			go:SetText(UI.Upper(edit and LT("Start war") or LT("Waiting for an admin to start the war")))
			go:SetEnabled(edit)
			go.Action = edit and function() PB.Cmd("war_start", { sides = 2 }) end or nil
		elseif myBase then
			go:SetText(UI.Upper(LT("Leave %s", myBase.Name)))
			go:SetEnabled(true)
			go.Action = function() PB.Cmd("base_join", { id = "" }) end
		else
			go:SetText(UI.Upper(LT("Fight for the side that needs help")))
			go:SetEnabled(true)
			go.Action = function() PB.Cmd("base_join", { id = "auto" }) end
		end

		RebuildAlerts(s.Problems or {})
		RebuildSides(bases, mine)
		local cv = s.Campaign
		local lines = { LT("Day %d. Armies come back map after map; winners field aces.", (cv and cv.Day or 0) + 1) }
		for _, c in ipairs(cv and cv.Sides or {}) do lines[#lines + 1] = LT("%s: %d won, %d lost, %s, %d%% of the map", c.Name, c.Wins, c.Losses, LT(c.Rank), c.Share or 0) end
		for i, p in ipairs(cv and cv.Players or {}) do
			if i == 1 then lines[#lines + 1] = LT("Best soldiers:") end
			lines[#lines + 1] = LT("%s %s: %d vehicles, %d soldiers", LT(p.Title), p.Name, p.VK, p.SK)
		end
		for i, e in ipairs(cv and cv.Contracts or {}) do
			if i == 1 then lines[#lines + 1] = LT("Recent contracts:") end
			lines[#lines + 1] = LT("Day %d: %s took out a %s for %s (+%d)", e.Day, e.By, e.Target, e.Side, e.Reward)
		end
		campText:SetText(table.concat(lines, "\n"))
		warBtns[1]:SetVisible(edit and #bases >= 1 and #bases < 8)
		warBtns[2]:SetVisible(edit and #bases >= 1)
		controls:InvalidateLayout()
	end
end

-- Forces (bases) ---------------------------------------------------------------------------------------------------

local function BuildForces(page, panels)
	page:Add("PBUI_Head"):Set(LT("Forces"), LT("Bases"), LT("Each base is a faction: its name, colour, doctrine, production and the vehicles it may field."))
	local fill, left = Split(page, LEFT, 360)

	local listCard = Card(left, "Factions")
	listCard.AutoTall = false
	listCard:Dock(FILL)
	local spawn = Btn(listCard, "Spawn a base where I'm aiming", function() PB.Cmd("base_spawn", {}) end, "primary")
	spawn:Dock(BOTTOM)
	spawn:DockMargin(0, Px(10), 0, 0)
	local items = List(listCard, { { "Faction" }, { "Units", 56 }, { "Zones", 52 }, { "K/L", 56 } })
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
	local bl = PB.BaseLimits -- the server's clamp (sv_netcheck.lua NC.CleanConfig)
	local alliance = Slider(bl.Alliance[1], bl.Alliance[2])
	UI.Row(docCard, LT("Alliance"), LT("0 fights everyone; bases with the same number are allies"), alliance, Px(300))
	local autoDiff = vgui.Create("PBUI_Toggle")
	UI.Row(docCard, LT("Adaptive difficulty"), LT("Adjusts itself to keep the war close (recommended)"), autoDiff)
	local diff = Slider(bl.Difficulty[1], bl.Difficulty[2])
	UI.Row(docCard, LT("Difficulty"), LT("1 Recruit .. 4 Ace; used while adaptive difficulty is off"), diff, Px(300))
	autoDiff.OnChange = function(_, on) diff:SetEnabled(not on) end
	local infBox = Combo()
	infBox:AddChoice(LT("Automatic (by base order)"), "")
	local kindIndex = { [""] = 1 } -- option id of each kind (sh_config.lua PB.InfantryKinds)
	for i, k in ipairs(PB.InfantryKinds or {}) do
		infBox:AddChoice(LT(k.Label), k.Id)
		kindIndex[k.Id] = i + 1
	end
	UI.Row(docCard, LT("Infantry"), LT("Who fights on foot for this base"), infBox, Px(300))

	local prodCard = Card(right, "Production")
	local maxU = Slider(bl.MaxUnits[1], bl.MaxUnits[2])
	UI.Row(prodCard, LT("Max vehicles alive"), nil, maxU, Px(300))
	local excl = Slider(bl.Exclusion[1], bl.Exclusion[2])
	UI.Row(prodCard, LT("Safe radius"), LT("No fighting inside it; enemies are kept out"), excl, Px(300))
	local income = Slider(bl.Income[1], bl.Income[2], 2)
	UI.Row(prodCard, LT("Income multiplier"), nil, income, Px(300))
	local active = vgui.Create("PBUI_Toggle")
	UI.Row(prodCard, LT("Active"), LT("Produces and commands vehicles"), active)
	local persist = vgui.Create("PBUI_Toggle")
	UI.Row(prodCard, LT("Persistent"), LT("Comes back after a map restart or cleanup"), persist)

	local rosterCard = Card(right, "Roster", "none ticked = every enabled vehicle")
	local roster = List(rosterCard, { { "Vehicle" }, { "Type", 80 }, { "Price", 60 } })
	roster:Dock(TOP)
	roster:SetTall(Px(170))
	roster:SetMultiSelect(true)
	local errorL = Note(rosterCard, "", C.Bad)

	local function Cfg()
		local c = mixer:GetColor()
		local r = {}
		for _, line in ipairs(roster:GetSelected()) do r[#r + 1] = line.PB_Key end
		return {
			Name = name:GetValue(), Color = { x = c.r / 255, y = c.g / 255, z = c.b / 255 },
			Alliance = math.Round(alliance:GetValue()), Difficulty = math.Round(diff:GetValue()),
			MaxUnits = math.Round(maxU:GetValue()), Exclusion = excl:GetValue(), Income = income:GetValue(),
			Active = active:GetChecked(), Persistent = persist:GetChecked(), Roster = r, AutoDiff = autoDiff:GetChecked(),
			Infantry = select(2, infBox:GetSelected()) or "",
		}
	end

	local actCard = Card(right, "Orders")
	local actRow = ButtonRow(actCard, {
		{ "Apply changes", function() local id = Selected(items) if id then PB.Cmd("base_update", { id = id, cfg = Cfg() }) end end, "primary" },
		{ "Fight for it", function() local id = Selected(items) if id then PB.Cmd("base_join", { id = id }) end end },
	})
	ButtonRow(actCard, {
		{ "Leave my side", function() PB.Cmd("base_join", { id = "" }) end },
		{ "Teleport there", function() local id = Selected(items) if id then PB.Cmd("base_goto", { id = id }) end end },
	})
	local dangerCard = Card(right, "Danger zone", nil, C.Bad)
	local danger = ButtonRow(dangerCard, {
		{ "Despawn its vehicles", function() local id = Selected(items) if id then PB.Cmd("base_clear_units", { id = id }) end end, "danger" },
		{ "Delete base", function()
			local id = Selected(items)
			if id then Derma_Query(LT("Delete this base and its vehicles?"), "PB", LT("Delete"), function() PB.Cmd("base_remove", { id = id }) end, LT("Cancel")) end
		end, "danger" },
	})

	local shown
	local function Fill(b, s)
		shown = b.ID
		name:SetValue(b.Name or "")
		mixer:SetColor(ColorFromVec(b.Color))
		alliance:SetValue(b.Alliance or 0)
		diff:SetValue(b.Difficulty or 3)
		autoDiff:SetChecked(b.AutoDiff ~= false)
		diff:SetEnabled(b.AutoDiff == false and s.CanEdit == true)
		maxU:SetValue(b.MaxUnits or 6)
		excl:SetValue(b.Exclusion or 2500)
		income:SetValue(b.Income or 1)
		active:SetChecked(b.Active == true)
		persist:SetChecked(b.Persistent == true)
		infBox:ChooseOptionID(kindIndex[b.Infantry or ""] or 1)
		local allowed = {}
		for _, id in ipairs(b.Roster or {}) do allowed[id] = true end
		roster:Clear()
		for _, veh in ipairs(s.Vehicles or {}) do
			local line = roster:AddLine(veh.Name, veh.Type or "?", veh.Price)
			for _, lab in pairs(line.Columns or {}) do lab:SetFont("PBUI.Small") end
			line.PB_Key = veh.ID
			if allowed[veh.ID] then line:SetSelected(true) end
		end
		errorL:SetText(b.LastError and LT("Last spawn error: %s", b.LastError) or "")
		idCard:SetTitle(LT("Identity"), b.Name)
	end
	items.OnRowSelected = function(_, _, line) if PB.MenuState then Fill(line.PB_Row, PB.MenuState) end end

	page.Focus = function(id) page.Pending = id if SelectKey(items, id) then page.Pending = nil end end

	panels.Forces = function(s)
		Refill(items, s.Bases or {}, function(b) return b.ID end, function(b)
			local mark = (s.MyFaction == b.ID) and ("  · " .. LT("you")) or ""
			return { (b.Name or "?") .. mark, (b.Units or 0) .. "/" .. (b.MaxUnits or 0), b.ZonesHeld or 0,
				(b.Stats and b.Stats.Kills or 0) .. "/" .. (b.Stats and b.Stats.Lost or 0) }
		end)
		if page.Pending and SelectKey(items, page.Pending) then
			page.Pending = nil
		elseif not shown and s.Bases and s.Bases[1] then
			items:SelectFirstItem()
		elseif shown and not FindRow(s.Bases, "ID", shown) then
			shown = nil
		end
		local edit = s.CanEdit == true
		for _, c in ipairs({ name, mixer, alliance, autoDiff, infBox, maxU, excl, income, active, persist, actRow, danger, roster }) do c:SetEnabled(edit) end
		diff:SetEnabled(edit and not autoDiff:GetChecked())
		spawn:SetEnabled(edit)
	end
end

-- Garage (vehicle library) -----------------------------------------------------------------------------------------

local function BuildGarage(page, panels)
	page:Add("PBUI_Head"):Set(LT("Garage"), LT("Vehicle library"), LT("ACF-3's bundled public vehicles, typed by ACF's own metadata. Test spawn measures live cost, mass, gun and power."))

	local bar = Card(page, "Workshop")
	bar:Dock(BOTTOM)
	bar:DockMargin(0, Px(12), 0, 0)
	local listCard = Card(page, "Library")
	listCard.AutoTall = false
	listCard:Dock(FILL)
	local items = List(listCard, { { "Name" }, { "Type", 90 }, { "Mobility", 70 }, { "Pack / author", 170 }, { "Price", 56 }, { "ACF cost", 70 },
		{ "Mass t", 62 }, { "Gun mm", 62 }, { "kW/t", 52 }, { "Crew", 48 }, { "Status", 190 } })
	items:Dock(FILL)

	local function Sel() return Selected(items) end
	ButtonRow(bar, {
		{ "Test spawn + profile", function() local id = Sel() if id then PB.Cmd("veh_test", { id = id }) end end, "primary" },
		{ "Enable / disable", function()
			local id = Sel()
			local row = id and FindRow(PB.MenuState.Vehicles, "ID", id)
			if row then PB.Cmd("veh_update", { id = id, enabled = not row.Enabled }) end
		end },
		{ "Retry (clear error)", function() local id = Sel() if id then PB.Cmd("veh_update", { id = id, clearError = true }) end end },
		{ "Rename...", function()
			local id = Sel()
			if id then Derma_StringRequest("PB", LT("New name"), "", function(t) PB.Cmd("veh_update", { id = id, name = t }) end) end
		end },
	})
	local tools = bar:Add("DPanel")
	tools:Dock(TOP)
	tools:SetTall(Px(36))
	tools:DockMargin(0, Px(4), 0, Px(4))
	tools:SetPaintBackground(false)
	local roleBox = tools:Add("DComboBox")
	roleBox:SetFont("PBUI.Body")
	roleBox:Dock(LEFT)
	roleBox:SetWide(Px(230))
	roleBox:SetValue(LT("Override type..."))
	roleBox:AddChoice(LT("ACF metadata type (default)"), "auto")
	for _, t in ipairs(PB.TypeOrder or {}) do roleBox:AddChoice(t .. " - " .. PB.Types[t].Label, t) end
	roleBox.OnSelect = function(_, _, _, role) local id = Sel() if id then PB.Cmd("veh_update", { id = id, role = role }) end end
	local cost = tools:Add("DNumberWang")
	cost:SetFont("PBUI.Body")
	cost:Dock(LEFT)
	cost:SetWide(Px(80))
	cost:SetMinMax(0, 5000)
	cost:DockMargin(Px(8), 0, 0, 0)
	local setPrice = Btn(tools, "Set price (0 = auto)", function() local id = Sel() if id then PB.Cmd("veh_update", { id = id, cost = cost:GetValue() }) end end)
	setPrice:Dock(LEFT)
	setPrice:SetWide(Px(190))
	setPrice:DockMargin(Px(8), 0, 0, 0)
	local remove = Btn(tools, "Remove", function() local id = Sel() if id then PB.Cmd("veh_remove", { id = id }) end end, "danger")
	remove:Dock(RIGHT)
	remove:SetWide(Px(120))
	local addFile = Btn(tools, "Add dupe file...", function() PB.Cmd("veh_files", {}) end)
	addFile:Dock(RIGHT)
	addFile:SetWide(Px(170))
	addFile:DockMargin(0, 0, Px(8), 0)
	local reseed = Btn(tools, "Reload ACF vehicles", function() PB.Cmd("veh_reseed", {}) end)
	reseed:Dock(RIGHT)
	reseed:SetWide(Px(190))
	reseed:DockMargin(0, 0, Px(8), 0)

	panels.Garage = function(s)
		Refill(items, s.Vehicles or {}, function(v) return v.ID end, function(v)
			local typeValue = (v.Type or "?") .. ((v.Role and v.Role ~= "auto") and (" (" .. LT("override") .. ")") or "")
			local status = v.Error and v.Error or (v.Enabled and (v.Profiled and LT("ready") or LT("ready - not profiled yet")) or LT("disabled"))
			local pack = v.Bundled and ((v.Pack or "?") .. (v.Author and (" / " .. v.Author) or "")) or v.EnlistedBy and LT("enlisted by %s", v.EnlistedBy) or LT("custom file")
			if v.Kills or v.Losses then status = status .. "  " .. LT("%d kills, %d lost", v.Kills or 0, v.Losses or 0) end
			return { v.Name or v.ID, typeValue, v.Mobility or "-", pack, v.Price or "", v.Cost and math.Round(v.Cost) or "-", v.Mass and math.Round(v.Mass / 1000, 1) or "-",
				v.Caliber and math.Round(v.Caliber) or "-", v.PW and math.Round(v.PW, 1) or "-", v.Crew or "-", status }
		end)
		listCard:SetTitle(LT("Library"), LT("%d vehicles", #(s.Vehicles or {})))
		bar:SetEnabled(s.CanEdit == true)
	end

	Menu.OnFiles = function(_, files)
		local f = vgui.Create("DFrame")
		f:SetSkin("PBLux")
		f:SetTitle(LT("Add vehicle - server dupe files"))
		f:SetSize(Px(560), Px(480))
		f:Center()
		f:MakePopup()
		local search = f:Add("DTextEntry")
		search:SetFont("PBUI.Body")
		search:Dock(TOP)
		search:SetTall(Px(30))
		search:SetPlaceholderText(LT("Filter..."))
		local fl = f:Add("DListView")
		fl:Dock(FILL)
		fl:DockMargin(0, Px(6), 0, Px(6))
		fl:AddColumn(UI.Upper(LT("File")))
		local function Fill()
			fl:Clear()
			local q = string.lower(search:GetValue())
			for _, path in ipairs(files) do
				if q == "" or string.find(string.lower(path), q, 1, true) then fl:AddLine(path) end
			end
		end
		search.OnChange = Fill
		Fill()
		local add = Btn(f, "Add selected to library", function()
			local _, line = fl:GetSelectedLine()
			if line then PB.Cmd("veh_add", { path = line:GetColumnText(1) }) f:Close() end
		end, "primary")
		add:Dock(BOTTOM)
		fl.DoDoubleClick = function(_, _, line) PB.Cmd("veh_add", { path = line:GetColumnText(1) }) f:Close() end
	end
end

-- Battlefield (zones) ----------------------------------------------------------------------------------------------

local function BuildBattlefield(page, panels)
	page:Add("PBUI_Head"):Set(LT("War map"), LT("The whole war from above"), LT("Bases, capture zones and every unit, live. Click a zone to select it; scroll to zoom, drag to pan."))
	local fill, side = Split(page, RIGHT, 360)
	local map = fill:Add("PBUI_WarMap")
	map:Dock(FILL)

	local scroll = UI.Scroll(side)
	local selCard = Card(scroll, "Selected zone")
	local selInfo = selCard:Add("DLabel")
	selInfo:Dock(TOP)
	selInfo:SetFont("PBUI.Body")
	selInfo:SetTextColor(C.Dim)
	selInfo:SetWrap(true)
	selInfo:SetAutoStretchVertical(true)
	selInfo:DockMargin(0, 0, 0, Px(8))
	local pingRow = ButtonRow(selCard, { { "Push here", function() if map.Sel then RunConsoleCommand("pb_ping", tostring(map.Sel)) end end, "primary" },
		{ "Ignore it", function() if map.Sel then RunConsoleCommand("pb_ping", tostring(map.Sel), "ignore") end end } })
	local radius = Slider(150, 4000)
	radius:SetValue(GetConVar("pb_zone_radius") and GetConVar("pb_zone_radius"):GetFloat() or 650)
	UI.Row(selCard, LT("Radius"), nil, radius, Px(190))
	local selRow1 = ButtonRow(selCard, { { "Apply radius", function() if map.Sel then PB.Cmd("zone_update", { ent = map.Sel, radius = radius:GetValue() }) end end },
		{ "Keep (manual)", function() if map.Sel then PB.Cmd("zone_update", { ent = map.Sel, manual = true }) end end } })
	local selRow2 = ButtonRow(selCard, { { "Remove zone", function() if map.Sel then PB.Cmd("zone_remove", { ent = map.Sel }) end end, "danger" } })

	local newCard = Card(scroll, "New zone")
	local zName = Entry()
	zName:SetPlaceholderText(LT("blank = automatic name"))
	UI.Row(newCard, LT("Name"), nil, zName, Px(190))
	local addRow = ButtonRow(newCard, { { "Add zone where I'm aiming", function() PB.Cmd("zone_add", { name = zName:GetValue(), radius = radius:GetValue() }) end, "primary" } })

	local autoCard = Card(scroll, "Auto zones")
	local autoRow = ButtonRow(autoCard, { { "Regenerate", function() PB.Cmd("zone_regen", {}) end }, { "Clear", function() PB.Cmd("zone_clear_auto", {}) end, "danger" } })

	local last
	local function Describe()
		local z = map.Sel and last and FindRow(last.Zones, "Ent", map.Sel)
		selCard:SetTitle(LT("Selected zone"), z and z.Name or LT("none"))
		selInfo:SetText(z and LT("Held by %s. Capture %d%%. Radius %d, %s.", z.Owner or "?", math.Round((z.Progress or 0) * 100), math.Round(z.Radius or 0),
			z.Manual and LT("manual") or LT("auto")) or LT("Click a zone on the map."))
		local edit = last and last.CanEdit == true
		pingRow:SetEnabled(z ~= nil and last.MyFaction ~= nil and last.MyFaction ~= "")
		for _, c in ipairs({ selRow1, selRow2 }) do c:SetEnabled(edit and z ~= nil) end
		for _, c in ipairs({ zName, radius, addRow, autoRow }) do c:SetEnabled(edit) end
	end
	map.OnSelect = function() Describe() end
	page.Focus = function(ent) map:Select(tonumber(ent)) end

	panels.Battlefield = function(s)
		last = s
		if map.Sel and not FindRow(s.Zones or {}, "Ent", map.Sel) then map.Sel = nil end
		Describe()
	end
end

-- Tuning (settings) ------------------------------------------------------------------------------------------------

local function BuildTuning(page, panels)
	page:Add("PBUI_Head"):Set(LT("Tuning"), LT("Settings"), LT("Server rules apply to everyone (admins). Your HUD and sound are just for you."))
	local scroll = UI.Scroll(page)
	local admin, shown, bound = {}, {}, {} -- bound: every control that shows a setting (PB.MenuSync, each state tick)

	-- A server setting: a slider over its own bounds (sh_config.lua PB.CVInfo, else the convar's; Dec decimals) or, for a
	-- 0..1 setting, a toggle. The registry is the one range, so the menu never clamps a value set from the console.
	local function Server(card, name, title, hint, dec)
		shown[name] = true
		local cv = GetConVar("pb_" .. name)
		local info = PB.CVInfo and PB.CVInfo[name]
		local bounded = cv and cv.GetMin -- a convar the client does not know yet has no bounds: shown as a toggle
		local min, max = info and info.Min or bounded and cv:GetMin(), info and info.Max or bounded and cv:GetMax()
		local ctl
		local b = { Name = "pb_" .. name }
		if min and max and not (min == 0 and max == 1) then
			ctl = Slider(min, max, dec)
			ctl:SetValue(cv and cv:GetFloat() or min)
			ctl.OnValueChanged = function(self, val)
				if self.PB_Sync then return end
				b.Until = CurTime() + 0.4 + SENT_HOLD
				timer.Create("PB_CV_" .. name, 0.4, 1, function() PB.Cmd("cvar", { name = name, value = math.Round(val, dec or 0) }) end)
			end
			UI.Row(card, LT(title), hint and LT(hint) or nil, ctl, Px(320))
			b.Slider = true
		else
			ctl = vgui.Create("PBUI_Toggle")
			ctl:SetChecked(cv ~= nil and cv:GetBool())
			ctl.OnChange = function(_, val)
				b.Until = CurTime() + SENT_HOLD
				PB.Cmd("cvar", { name = name, value = val and 1 or 0 })
			end
			UI.Row(card, LT(title), hint and LT(hint) or nil, ctl)
		end
		b.Ctl = ctl
		bound[#bound + 1] = b
		admin[#admin + 1] = ctl
	end
	-- A client setting (just this player): a toggle bound to the convar.
	local function Mine(card, cvar, title, hint)
		local t = vgui.Create("PBUI_Toggle")
		t:SetConVar(cvar)
		local b, send = { Ctl = t, Name = cvar }, t.OnChange
		t.OnChange = function(self, v) b.Until = CurTime() + SENT_HOLD send(self, v) end
		bound[#bound + 1] = b
		UI.Row(card, LT(title), hint and LT(hint) or nil, t)
	end

	local rules = Card(scroll, "War rules", "admins")
	Server(rules, "enabled", "PB enabled", "Master switch: off pauses every PB army")
	Server(rules, "players_hostile", "Players are always targets", "Off: players without a side are left alone until they attack")
	Server(rules, "aggro_minutes_per_kill", "Provoked: minutes per kill")
	Server(rules, "aggro_max_minutes", "Provoked: longest grudge (minutes)")
	Server(rules, "safe_zone", "Base safe zones", "No damage and no firing inside a side's own base")
	Server(rules, "bypass_player_check", "Vehicles fire without a seated player", "ACF crew rules still apply")
	Server(rules, "map_scale", "War size follows map size", "Fewer units on small maps; up to 3x the infantry and 6 vehicles on big ones")
	Server(rules, "battle_mass", "Battle size (x the usual infantry)")
	Server(rules, "capture_time", "Capture time (s, one vehicle)")
	Server(rules, "engage_range", "Engagement range (units)")

	local prod = Card(scroll, "Production", "admins")
	Server(prod, "max_units", "Vehicles on the map at once", "Shared fairly between the sides")
	Server(prod, "spawn_interval", "Seconds between vehicle spawns")
	Server(prod, "min_players", "Players needed before bases produce")
	Server(prod, "spawn_exclusion", "Default base safe radius")
	Server(prod, "wreck_time", "Wreck cleanup (s)")

	local field = Card(scroll, "Battlefield", "admins")
	Server(field, "zone_count", "Auto zone count")
	Server(field, "zone_radius", "Default zone radius")

	local depot = Card(scroll, "Supply depots", "admins")
	Server(depot, "resupply", "Bases repair, rearm and refuel", "Park by a friendly base; not while under fire")
	Server(depot, "resupply_radius", "Depot radius (units)")

	local inf = Card(scroll, "Infantry", "admins")
	Server(inf, "infantry", "Bases field infantry squads")
	Server(inf, "squads_per_base", "Squads per base")
	Server(inf, "squad_size", "Soldiers per squad")
	Server(inf, "max_npcs", "Infantry on the map at once")

	local perf = Card(scroll, "Performance", "shortcuts are opt-in")
	Server(perf, "budget_ms", "AI budget per tick (ms)", "PB never thinks longer than this in one tick", 2)
	Server(perf, "fake_drive_unseen", "Skip physics for unseen vehicles", "Vehicles nobody can see are moved by PB; seen ones always use physics")
	Server(perf, "fake_drive", "PB drives every vehicle", "Experimental: no physics for any PB vehicle")
	Server(perf, "render_trim", "Hide props under visual meshes", "Faster; a badly built dupe can lose visible parts")
	Server(perf, "detail_lod", "Far vehicles skip small parts", "Faster; treads and small parts vanish at range")

	local hud = Card(scroll, "HUD and sound", "just for you")
	Mine(hud, "pb_hud", "War HUD", "Zones, vehicles, scores and the radio")
	Mine(hud, "pb_hud_units", "Vehicle markers")
	Mine(hud, "pb_hud_tactics", "Tactic labels", "Overwatch, hull-down, staging...")
	Mine(hud, "pb_hud_colorblind", "Colour-blind safe colours")
	local scale = Slider(0.75, 2, 2)
	scale:SetConVar("pb_hud_scale")
	UI.Row(hud, LT("HUD size"), nil, scale, Px(320))
	Mine(hud, "pb_hud_scores", "Scoreboard")
	Mine(hud, "pb_hud_feed", "Kill feed")
	Mine(hud, "pb_hud_intel", "Faction intel", "Generals' banter and who treats you as an enemy")
	Mine(hud, "pb_hud_rings", "Zone rings on the ground")
	Mine(hud, "pb_ambience", "Distant battles", "Hear and see fighting far away")
	Mine(hud, "pb_battlecam_dead", "Battle cam while dead", "Watch the hottest fight until you respawn")
	Mine(hud, "pb_chat_titles", "Career titles in chat", "Replaces the chat line; leave off with other chat addons")
	Mine(hud, "pb_stingers", "Zone stingers", "A radio sting when your side takes or loses a zone")
	Mine(hud, "pb_radio", "Side radio", "Contact, unit down, displacing")

	local veh = Card(scroll, "Your vehicle")
	ButtonRow(veh, { { "Give the vehicle I aim at to my side's AI", function() RunConsoleCommand("pb_ai_insert") end },
		{ "Take my vehicles back", function() RunConsoleCommand("pb_ai_recall") end },
		{ "Enlist my design (bases build copies)", function() RunConsoleCommand("pb_enlist") end } })
	ButtonRow(veh, { { "Call or dismiss an infantry escort", function() RunConsoleCommand("pb_request_escort") end },
		{ "Ping the zone I aim at", function() RunConsoleCommand("pb_ping") end },
		{ "Bury a mine where I aim", function() RunConsoleCommand("pb_mine") end },
		{ "Plant a charge on the enemy vehicle I touch", function() RunConsoleCommand("pb_satchel") end } })

	-- Every other server setting (PB.Convars), so nothing customizable needs the console: a toggle for 0..1, a slider for a
	-- bounded value, a text field (applied on Enter) otherwise. Debug-only settings stay with Maintenance.
	shown.debug_draw = true
	local rest = {}
	for name in pairs(PB.Convars or {}) do if not shown[name] then rest[#rest + 1] = name end end
	table.sort(rest)
	if #rest > 0 then
		local all = Card(scroll, "All settings", "admins")
		for _, name in ipairs(rest) do
			local cv = PB.Convars[name]
			local lo, hi = cv:GetMin(), cv:GetMax()
			local title, hint = (name:gsub("_", " ")), cv:GetHelpText()
			if lo == 0 and hi == 1 then
				Server(all, name, title, hint)
			elseif lo and hi then
				Server(all, name, title, hint, hi - lo <= 10 and 2 or 0)
			else
				local e = Entry()
				e:SetValue(cv:GetString())
				e.OnEnter = function(self) PB.Cmd("cvar", { name = name, value = tonumber(self:GetValue()) or self:GetValue() }) end
				UI.Row(all, title, hint, e, Px(220))
				admin[#admin + 1] = e
			end
		end
	end

	local maint = Card(scroll, "Maintenance", "admins", C.Warn)
	Server(maint, "debug_draw", "Debug overlay", "Paths and aim lines")
	local m1 = ButtonRow(maint, { { "Save this map's layout", function() PB.Cmd("save", {}) end }, { "Rebuild navigation", function() PB.Cmd("nav_rebuild", {}) end } })
	local m2 = ButtonRow(maint, { { "Despawn every PB vehicle", function() RunConsoleCommand("pb_clear_units") end, "danger" } })
	admin[#admin + 1] = m1
	admin[#admin + 1] = m2

	panels.Tuning = function(s)
		for _, c in ipairs(admin) do c:SetEnabled(s.CanEdit == true) end
		local now = CurTime()
		for _, b in ipairs(bound) do PB.MenuSync(b, GetConVar(b.Name), now) end
	end
end

-- Systems (status) -------------------------------------------------------------------------------------------------

local function BuildSystems(page, panels)
	page:Add("PBUI_Head"):Set(LT("Systems"), LT("Telemetry"), LT("What PB costs and what it depends on, live."))

	-- A row of equal tiles.
	local function Tiles(labels)
		local row = page:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(92))
		row:DockMargin(0, 0, 0, Px(12))
		row:SetPaintBackground(false)
		local out = {}
		for i, l in ipairs(labels) do
			local t = row:Add("PBUI_Stat")
			t:SetLabel(LT(l))
			t:Dock(LEFT)
			t:DockMargin(i > 1 and Px(12) or 0, 0, 0, 0)
			out[i] = t
		end
		row.PerformLayout = function(_, w)
			local each = math.floor((w - Px(12) * (#out - 1)) / #out)
			for _, t in ipairs(out) do t:SetWide(each) end
		end
		return out
	end
	local cost = Tiles({ "AI cost", "Peak tick", "Vehicles", "Infantry", "Spawn queue" })
	local world = Tiles({ "Navigation", "Bases", "Zones", "Library" })

	local scroll = UI.Scroll(page)
	local deps = Card(scroll, "Dependencies")
	local depRows = {}
	for i, label in ipairs({ "ACF-3", "Advanced Duplicator 2", "ACF weapon pack" }) do
		local row = deps:Add("DPanel")
		row:Dock(TOP)
		row:SetTall(Px(34))
		local d = { Label = LT(label), Ok = false, Text = "" }
		depRows[i] = d
		row.Paint = function(_, w, h)
			local c = d.Ok and C.Good or (i == 1 and C.Bad or C.Warn) -- only ACF-3 is required
			draw.RoundedBox(Px(5), Px(8), h / 2 - Px(5), Px(10), Px(10), c)
			UI.Text(d.Label, "PBUI.Body", Px(30), h / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			UI.Text(d.Text, "PBUI.Small", w - Px(8), h / 2, c, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			return true
		end
	end
	local notices = Card(scroll, "Notices")
	local noticeText = Note(notices, "", C.Dim)

	panels.Systems = function(s)
		local budget = GetConVar("pb_budget_ms") and GetConVar("pb_budget_ms"):GetFloat() or 2
		local avg, peak = s.Perf.Avg or 0, s.Perf.Peak or 0
		local function Grade(v) return v < budget * 0.25 and C.Good or (v < budget * 0.6 and C.Warn or C.Bad) end
		cost[1]:Set(string.format("%.2f", avg), "ms / tick", avg / budget, Grade(avg))
		cost[2]:Set(string.format("%.2f", peak), "ms", peak / budget, Grade(peak))
		cost[3]:Set(s.UnitCount or 0, LT("live"))
		cost[4]:Set(s.NPCs or 0, LT("in %d squads", s.Squads or 0))
		cost[5]:Set(s.Perf.Queue or 0, LT("waiting"))
		world[1]:Set(s.Nav.Count or 0, (s.Nav.Source or "?") .. (s.Nav.Ready and "" or (" · " .. LT("building"))), s.Nav.Ready and 1 or 0.4, s.Nav.Ready and C.Good or C.Warn)
		world[2]:Set(#(s.Bases or {}), LT("bases"))
		world[3]:Set(#(s.Zones or {}), LT("zones"))
		world[4]:Set(#(s.Vehicles or {}), LT("vehicles"))
		depRows[1].Ok, depRows[1].Text = s.HasACF == true, s.HasACF and LT("ready") or LT("missing")
		depRows[2].Ok, depRows[2].Text = s.HasAD2 == true, s.HasAD2 and LT("ready") or LT("optional: only for enlisting your own designs")
		depRows[3].Ok, depRows[3].Text = s.HasSweps == true, s.HasSweps and LT("ready") or LT("HL2 RPG fallback")
		local lines = {}
		if GetConVar("pb_hud_intel"):GetBool() then
			for _, a in ipairs(s.MyAggro or {}) do lines[#lines + 1] = LT("%s treats you as an enemy for %ds more.", a.Name, a.Left) end
		end
		if not s.CanEdit then lines[#lines + 1] = LT("You are viewing read-only: an admin can change settings.") end
		noticeText:SetText(#lines > 0 and table.concat(lines, "\n") or LT("Nothing to report."))
	end
end

-- Frame ------------------------------------------------------------------------------------------------------------

local AREAS = {
	{ "command", "Command", BuildCommand }, { "forces", "Forces", BuildForces }, { "garage", "Garage", BuildGarage },
	{ "battlefield", "War map", BuildBattlefield }, { "tuning", "Tuning", BuildTuning }, { "systems", "Systems", BuildSystems },
}

local function Open(area, focus)
	if IsValid(Menu) then
		Menu:MakePopup()
		if area then Menu:Show(area, focus) end
		return
	end

	Menu = vgui.Create("DFrame")
	Menu:SetSkin("PBLux")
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

	Menu.Paint = function(_, w, h)
		UI.Rect(0, 0, w, h, C.Void)
		UI.Carbon(w, h)
		UI.Brackets(0, 0, w, h, Px(18), C.Accent)
		return true
	end

	-- Header: brand, map, live telemetry chips and the close button. Mouse passes through, so the frame drags by it.
	local header = Menu:Add("DPanel")
	header:Dock(TOP)
	header:SetTall(Px(66))
	header:SetMouseInputEnabled(false)
	local mapName = UI.Upper(game and game.GetMap and game.GetMap() or "")
	header.Paint = function(_, w, h)
		UI.Rect(0, 0, w, h, C.Panel)
		UI.Glow(0, h - 2, w * 0.7, 2, C.Accent, 255)
		local tw = UI.Text("PB", "PBUI.Title", Px(26), h / 2, C.Accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Rect(Px(34) + tw, Px(18), 1, h - Px(36), C.Line)
		UI.Text(UI.Upper(LT("Command")), "PBUI.H1", Px(44) + tw, h / 2 - Px(8), C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Text(mapName, "PBUI.Caps", Px(45) + tw, h / 2 + Px(12), C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		local x = w - Px(70)
		for i = #info.Chips, 1, -1 do
			local c = info.Chips[i]
			local vw = UI.Text(c[2], "PBUI.Big", x, h / 2 + Px(8), c[3] or C.Bright, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			UI.Text(c[1], "PBUI.Caps", x, h / 2 - Px(12), C.Faint, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			x = x - math.max(vw, Px(70)) - Px(28)
		end
		return true
	end
	local close = Menu:Add("DButton")
	close:SetText("")
	close:SetSize(Px(44), Px(44))
	close.Paint = function(me, w, h)
		local c = me.Hovered and C.Red or C.Dim
		if me.Hovered then UI.RectA(0, 0, w, h, C.Red, 30) end
		surface.SetDrawColor(c.r, c.g, c.b, 255)
		local m, r = w / 2, Px(7)
		surface.DrawLine(m - r, m - r, m + r, m + r)
		surface.DrawLine(m + r, m - r, m - r, m + r)
		return true
	end
	close.DoClick = function() Menu:Close() end

	-- Footer: alerts or all clear on the left, access on the right.
	local footer = Menu:Add("DPanel")
	footer:Dock(BOTTOM)
	footer:SetTall(Px(30))
	footer:SetMouseInputEnabled(false)
	footer.Paint = function(_, w, h)
		UI.Rect(0, 0, w, h, C.Panel)
		UI.Rect(0, 0, w, 1, C.Line)
		local c = info.Alerts > 0 and C.Warn or C.Good
		draw.RoundedBox(Px(4), Px(18), h / 2 - Px(4), Px(8), Px(8), c)
		UI.Text(info.AlertText or "", "PBUI.Caps", Px(34), h / 2, c, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Text(info.AccessText or "", "PBUI.Caps", w - Px(18), h / 2, info.Edit and C.Faint or C.Warn, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		return true
	end

	-- Navigation rail, with the player's side at its foot.
	local rail = Menu:Add("DPanel")
	rail:Dock(LEFT)
	rail:SetWide(Px(230))
	rail:DockPadding(0, Px(18), 0, 0)
	rail.Paint = function(_, w, h)
		UI.Rect(0, 0, w, h, C.Panel)
		UI.Rect(w - 1, 0, 1, h, C.Line)
		return true
	end
	local sideBox = rail:Add("DPanel")
	sideBox:Dock(BOTTOM)
	sideBox:SetTall(Px(78))
	sideBox:SetMouseInputEnabled(false)
	sideBox.Paint = function(_, w, h)
		UI.Rect(Px(16), 0, w - Px(32), 1, C.Line)
		UI.Text(UI.Upper(LT("Your side")), "PBUI.Caps", Px(18), Px(18), C.Faint)
		UI.Rect(Px(18), Px(40), Px(4), Px(22), info.SideCol)
		UI.Text(info.SideName or UI.Upper(LT("Unaligned")), "PBUI.Big", Px(30), Px(51), info.SideName and C.Bright or C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		return true
	end

	local content = Menu:Add("DPanel")
	content:Dock(FILL)
	content:DockPadding(Px(28), Px(22), Px(28), Px(18))
	content:SetPaintBackground(false)

	-- updates[key]: the area's own state handler. Only the area on screen follows the state stream (Update); an area
	-- is brought up to date when it is shown.
	local updates, pages, navs = {}, {}, {}
	local function Update(key, s)
		local fn = updates[key]
		if not (fn and next(s)) then return end
		local ok, err = pcall(fn, s) -- one broken area must not blank the rest of the menu
		if not ok then ErrorNoHalt("[PB] menu area " .. key .. ": " .. tostring(err) .. "\n") end
	end
	for i, a in ipairs(AREAS) do
		local key = a[1]
		local page = content:Add("DPanel")
		page:Dock(FILL)
		page:SetPaintBackground(false)
		page:SetVisible(false)
		pages[key] = page
		local own = {}
		a[3](page, own)
		updates[key] = select(2, next(own))
		local nav = rail:Add("PBUI_Nav")
		nav:Setup(string.format("%02d", i), LT(a[2]))
		nav:Dock(TOP)
		nav.DoClick = function() Menu:Show(key) end
		navs[key] = nav
	end

	function Menu:Show(key, focus)
		local page = pages[key] or pages.command
		for k, p in pairs(pages) do
			local on = p == page
			if on and not p:IsVisible() then
				p:SetAlpha(0)
				p:AlphaTo(255, 0.14, 0)
			end
			p:SetVisible(on)
			navs[k].Sel = on
		end
		self.Area = pages[key] and key or "command"
		Update(self.Area, PB.MenuState)
		if focus ~= nil and page.Focus then page.Focus(focus) end
	end

	function Menu:PerformLayout(w)
		close:SetPos(w - Px(56), Px(11))
	end

	function Menu:OnState(s)
		Update(self.Area, s)
		local n = #(s.Problems or {})
		info.Alerts, info.Edit = n, s.CanEdit == true
		info.AlertText = n > 0 and UI.Upper(LT("%d alerts on the Command screen", n)) or UI.Upper(LT("All systems go"))
		info.AccessText = UI.Upper(info.Edit and LT("Admin access") or LT("Read-only: admin required to edit"))
		local myBase = s.MyFaction and s.MyFaction ~= "" and FindRow(s.Bases, "ID", s.MyFaction)
		info.SideName = myBase and UI.Upper(myBase.Name or "?") or nil
		info.SideCol = myBase and ColorFromVec(myBase.Color) or C.Faint
		local budget = GetConVar("pb_budget_ms") and GetConVar("pb_budget_ms"):GetFloat() or 2
		local avg = s.Perf.Avg or 0
		info.Chips = {
			{ UI.Upper(LT("AI cost")), string.format("%.2f ms", avg), avg < budget * 0.25 and C.Good or (avg < budget * 0.6 and C.Warn or C.Bad) },
			{ UI.Upper(LT("Vehicles")), tostring(s.UnitCount or 0) },
			{ UI.Upper(LT("Infantry")), tostring(s.NPCs or 0) },
			{ UI.Upper(LT("Zones")), tostring(#(s.Zones or {})) },
		}
		navs.command.Badge = n
	end

	-- Keep the server snapshot stream alive while the menu is open.
	PB.Cmd("sub", { on = true })
	timer.Create("PB_MenuSub", 3, 0, function()
		if IsValid(Menu) then PB.Cmd("sub", { on = true }) else timer.Remove("PB_MenuSub") end
	end)
	Menu.OnClose = function()
		PB.Cmd("sub", { on = false })
		timer.Remove("PB_MenuSub")
	end
	Menu:Show(area or "command", focus)
	if next(PB.MenuState) then Menu:OnState(PB.MenuState) end
end
PB.OpenMenu = Open

concommand.Add("pb_menu", function(_, _, args) Open(args and args[1]) end, nil,
	"Open PB Command (optional area: command, forces, garage, battlefield, tuning, systems).")

-- Escape closes the PB menu (players expect it) instead of opening the game's pause menu under it, where the frame lost
-- its mouse focus and stayed on screen (live playtest).
hook.Add("OnPauseMenuShow", "PB_MenuEscape", function()
	if IsValid(Menu) and Menu:IsVisible() then Menu:Close() return false end
end)

-- PB lives in the context menu now; the old "!pb" chat command is retired (also on a Lua refresh of this file).
hook.Remove("OnPlayerChat", "PB_MenuChat")

list.Set("DesktopWindows", "PBMenu", {
	title = "PB Command",
	icon = "pb/menu.png",
	init = function(_, window)
		window:Remove()
		Open()
	end,
})

-- Right-click (context menu) on a PB base or zone opens its area with it selected.
if properties and properties.Add then
	properties.Add("pb_command", {
		MenuLabel = "PB Command",
		MenuIcon = "pb/menu.png",
		Order = 1600,
		Filter = function(_, ent)
			if not IsValid(ent) then return false end
			local cls = ent:GetClass()
			return cls == "pb_base" or cls == "pb_zone"
		end,
		Action = function(_, ent)
			if ent:GetClass() == "pb_base" then Open("forces", ent:GetPersistID()) else Open("battlefield", ent:EntIndex()) end
		end,
	})
end

hook.Add("PopulateToolMenu", "PB_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "PB NPC Bases", "PB_Menu", "PB Command", "", "", function(pnl)
		pnl:Help("PB Command: hold C and click the PB Command icon, or right-click a PB base or zone.")
		pnl:Button("Open PB Command", "pb_menu")
		pnl:CheckBox("War HUD", "pb_hud")
	end)
end)
