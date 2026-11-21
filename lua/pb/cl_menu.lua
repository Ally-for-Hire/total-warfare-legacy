-- PB Menu. The first screen is the whole job for most players: one button to start a war (or join one), the problems
-- that stop it with a fix button each, and the sides with a Join button. Everything else (bases, vehicle library, zones,
-- settings, status) lives behind "Advanced options" and is never required.
-- Open with: console `pb_menu`, chat `!pb`, the C-menu desktop icon, or Spawnmenu > Utilities > PB.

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

-- Small UI helpers -----------------------------------------------------------------------------------

local function Btn(parent, text, fn, dock)
	local b = parent:Add("DButton")
	b:SetText(LT(text))
	b:Dock(dock or TOP)
	b:DockMargin(0, 0, 0, 4)
	b:SetTall(24)
	b.DoClick = fn
	return b
end

local function Label(parent, text)
	local l = parent:Add("DLabel")
	l:SetText(LT(text))
	l:SetDark(true)
	l:Dock(TOP)
	l:DockMargin(0, 4, 0, 2)
	return l
end

local function Slider(parent, text, min, max, dec)
	local s = parent:Add("DNumSlider")
	s:SetText(LT(text))
	s:SetMinMax(min, max)
	s:SetDecimals(dec or 0)
	s:Dock(TOP)
	s:SetDark(true)
	s:SetTall(26)
	return s
end

local function Check(parent, text)
	local c = parent:Add("DCheckBoxLabel")
	c:SetText(LT(text))
	c:SetDark(true)
	c:Dock(TOP)
	c:DockMargin(0, 4, 0, 4)
	return c
end

local function Selected(items)
	local _, line = items:GetSelectedLine()
	return line and line.PB_Key
end

-- Fills a DListView, keeping the selected key selected.
local function Refill(items, rows, keyOf, cols)
	local keep = Selected(items)
	local scroll = items.VBar and items.VBar:GetScroll() or 0
	items:Clear()
	for _, r in ipairs(rows) do
		local line = items:AddLine(unpack(cols(r)))
		line.PB_Key = keyOf(r)
		line.PB_Row = r
		if line.PB_Key == keep then line:SetSelected(true) end
	end
	if items.VBar then items.VBar:SetScroll(scroll) end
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

local GREEN, AMBER, RED = Color(130, 230, 140), Color(255, 170, 70), Color(255, 110, 90)

local function Say(text, col)
	chat.AddText(col or GREEN, "[PB] ", color_white, text)
end

--- "Red Lions", "Red Lions vs Blue Wolves", "A, B and C" for the headline.
local function NameList(bases)
	local n = {}
	for _, b in ipairs(bases) do n[#n + 1] = b.Name or "?" end
	if #n <= 2 then return table.concat(n, " vs ") end
	return table.concat(n, ", ", 1, #n - 1) .. " and " .. n[#n]
end

-- Frame --------------------------------------------------------------------------------------------

local function Open()
	if IsValid(Menu) then Menu:MakePopup() return end

	Menu = vgui.Create("DFrame")
	Menu:SetTitle(LT("PB War"))
	Menu:SetSize(math.min(ScrW() - 40, 980), math.min(ScrH() - 40, 640))
	Menu:SetMinWidth(640)
	Menu:SetMinHeight(420)
	Menu:Center()
	Menu:MakePopup()
	Menu:SetSizable(true)

	local panels = {}

	-- Advanced options (hidden until asked for; nothing in here is ever required) -----------------------------------
	local adv = Menu:Add("DPanel")
	adv:Dock(FILL)
	adv:SetPaintBackground(false)
	adv:SetVisible(false)

	local sheet -- created below, inside Adv, after the back button so the button keeps its row

	-- War view: the whole job for most players -----------------------------------------------------------------
	local warView = Menu:Add("DPanel")
	warView:Dock(FILL)
	warView:SetPaintBackground(false)

	local function ShowAdvanced(on)
		adv:SetVisible(on)
		warView:SetVisible(not on)
		Menu:SetTitle(on and LT("PB Advanced options") or LT("PB War"))
	end

	do
		local bottom = warView:Add("DPanel")
		bottom:Dock(BOTTOM)
		bottom:SetTall(30)
		bottom:DockMargin(0, 6, 0, 0)
		bottom:SetPaintBackground(false)

		local advBtn = bottom:Add("DButton")
		advBtn:SetText(LT("Advanced options..."))
		advBtn:Dock(RIGHT)
		advBtn:SetWide(150)
		advBtn.DoClick = function() ShowAdvanced(true) end

		local addBtn = bottom:Add("DButton")
		addBtn:SetText(LT("Add another side"))
		addBtn:Dock(LEFT)
		addBtn:SetWide(140)
		addBtn:DockMargin(0, 0, 6, 0)
		addBtn.DoClick = function() PB.Cmd("war_start", { add = true }) end

		local endBtn = bottom:Add("DButton")
		endBtn:SetText(LT("End the war"))
		endBtn:Dock(LEFT)
		endBtn:SetWide(110)
		endBtn:DockMargin(0, 0, 6, 0)
		endBtn.DoClick = function()
			Derma_Query(LT("End the war? The armies it placed and all their vehicles are removed; bases you placed yourself stay."), "PB", LT("End the war"), function() PB.Cmd("war_end", {}) end, LT("Keep it"))
		end

		local hudBox = bottom:Add("DCheckBoxLabel")
		hudBox:SetText(LT("Show war HUD"))
		hudBox:SetDark(true)
		hudBox:SetConVar("pb_hud")
		hudBox:Dock(FILL)
		hudBox:DockMargin(8, 7, 0, 0)

		local head = warView:Add("DLabel")
		head:SetFont("DermaLarge")
		head:SetDark(true)
		head:SetWrap(true)
		head:SetAutoStretchVertical(true)
		head:Dock(TOP)

		head:SetText(LT("Checking on the war..."))

		local sub = warView:Add("DLabel")
		sub:SetDark(true)
		sub:SetWrap(true)
		sub:SetAutoStretchVertical(true)
		sub:Dock(TOP)
		sub:DockMargin(0, 4, 0, 8)

		-- The one big button. What it does depends on the state; the player never chooses between buttons.
		local go = warView:Add("DButton")
		go:SetFont("DermaLarge")
		go:Dock(TOP)
		go:SetTall(54)
		go:DockMargin(0, 0, 0, 8)
		local goAction

		go.DoClick = function()
			if goAction then goAction() end
		end

		local scroll = warView:Add("DScrollPanel")
		scroll:Dock(FILL)

		local probBox = scroll:Add("DPanel")
		probBox:Dock(TOP)
		probBox:SetPaintBackground(false)
		local sideBox = scroll:Add("DPanel")
		sideBox:Dock(TOP)
		sideBox:SetPaintBackground(false)
		sideBox:DockMargin(0, 6, 0, 0)

		local probSig = ""
		local sideSig, sideRows = "", {}
		local ROW = 46

		local function RebuildProblems(items)
			local sig = {}
			for _, p in ipairs(items) do sig[#sig + 1] = tostring(p.Id) .. "|" .. tostring(p.Text) .. "|" .. tostring(p.Sev) .. "|" .. tostring(p.FixLabel) end
			sig = table.concat(sig, "\n")
			if sig == probSig then return end
			probSig = sig
			probBox:Clear()
			local shown = 0
			for _, p in ipairs(items) do
				if shown >= 6 then break end
				shown = shown + 1
				local row = probBox:Add("DPanel")
				row:Dock(TOP)
				row:SetTall(ROW)
				row:DockMargin(0, 0, 0, 4)
				local col = (p.Sev or 1) >= 3 and RED or ((p.Sev or 1) == 2 and AMBER or Color(120, 170, 230))
				row.Paint = function(_, w, h)
					surface.SetDrawColor(235, 235, 235, 255)
					surface.DrawRect(0, 0, w, h)
					surface.SetDrawColor(col.r, col.g, col.b, 255)
					surface.DrawRect(0, 0, 6, h)
				end
				-- Server-built text is translated by the row's id ("pb.problem.<id>", "pb.fix.<fix>", "pb.link.<id>"), else
				-- shown as the server sent it (rows with live numbers in their id keep the English).
				local text = tostring(p.Text or "")
				if p.Id and PB.L then
					local base = p.AskAdmin and text:gsub(" Ask an admin to fix it%.$", "") or text
					local tr = PB.L("problem." .. tostring(p.Id), base)
					if tr ~= base then text = tr .. (p.AskAdmin and (" " .. LT("Ask an admin to fix it.")) or "") end
				end
				-- A fix button, or a link to copy when the fix is installing something. Informational rows have neither.
				local act
				if p.Fix and p.Id then
					act = row:Add("DButton")
					act:SetText(PB.L and PB.L("fix." .. tostring(p.Fix), p.FixLabel or "Fix it") or (p.FixLabel or "Fix it"))
					act.DoClick = function() PB.Cmd("fix", { id = p.Id }) end
				elseif isstring(p.Link) then
					act = row:Add("DButton")
					act:SetText(PB.L and PB.L("link." .. tostring(p.Id), p.LinkLabel or LT("Copy link")) or (p.LinkLabel or "Copy link"))
					act.DoClick = function() SetClipboardText(p.Link) Say("Link copied. Paste it into your web browser.") end
				end
				if act then
					act:Dock(RIGHT)
					act:SetWide(190)
					act:DockMargin(4, 6, 6, 6)
				end
				local t = row:Add("DLabel")
				t:SetText(text)
				t:SetDark(true)
				t:SetWrap(true)
				t:Dock(FILL)
				t:DockMargin(14, 2, 4, 2)
				t:SetTooltip(text)
			end
			probBox:SetTall(shown * (ROW + 4))
		end

		local function RebuildSides(bases, mine, canEdit)
			local sig = {}
			for _, b in ipairs(bases) do sig[#sig + 1] = tostring(b.ID) end
			sig = table.concat(sig, ",") .. "|" .. tostring(mine)
			if sig ~= sideSig then
				sideSig = sig
				sideBox:Clear()
				sideRows = {}
				for _, b in ipairs(bases) do
					local row = sideBox:Add("DPanel")
					row:Dock(TOP)
					row:SetTall(ROW)
					row:DockMargin(0, 0, 0, 4)
					local r = { Panel = row }
					row.Paint = function(_, w, h)
						local c = r.Col or color_white
						surface.SetDrawColor(235, 235, 235, 255)
						surface.DrawRect(0, 0, w, h)
						surface.SetDrawColor(c.r, c.g, c.b, 255)
						surface.DrawRect(0, 0, 10, h)
					end
					r.Join = row:Add("DButton")
					r.Join:Dock(RIGHT)
					r.Join:SetWide(190)
					r.Join:DockMargin(4, 6, 6, 6)
					local id = b.ID
					local isMine = (mine == id)
					r.Join:SetText(isMine and "Leave this side" or "Fight for this side")
					r.Join.DoClick = function() PB.Cmd("base_join", { id = isMine and "" or id }) end
					r.Name = row:Add("DLabel")
					r.Name:SetFont("DermaDefaultBold")
					r.Name:SetDark(true)
					r.Name:Dock(TOP)
					r.Name:DockMargin(18, 5, 4, 0)
					r.Stats = row:Add("DLabel")
					r.Stats:SetDark(true)
					r.Stats:Dock(FILL)
					r.Stats:DockMargin(18, 0, 4, 0)
					sideRows[id] = r
				end
				sideBox:SetTall(#bases * (ROW + 4))
			end
			for _, b in ipairs(bases) do
				local r = sideRows[b.ID]
				if r then
					r.Col = ColorFromVec(b.Color)
					r.Name:SetText((b.Name or "?") .. ((mine == b.ID) and "   (your side)" or ""))
					local nu, cap = b.Units or 0, b.CapNow or b.Units or 0
					r.Stats:SetText(string.format("%d of %d %s   supply %d   %d zones   %d kills, %d lost%s", nu, cap, cap == 1 and "vehicle" or "vehicles", b.Points or 0, b.ZonesHeld or 0,
						b.Stats and b.Stats.Kills or 0, b.Stats and b.Stats.Lost or 0, b.DiffNote and ("   (" .. b.DiffNote .. ")") or ""))
				end
			end
		end

		panels.War = function(s)
			local bases, edit = s.Bases or {}, s.CanEdit == true
			local mine = s.MyFaction
			if mine == "" then mine = nil end
			local myBase = mine and FindRow(bases, "ID", mine)
			if mine and not myBase then mine = nil end

			-- Headline and sub line: say what is happening in a sentence, and what happens to me.
			if #bases == 0 then
				head:SetText(LT("No war yet."))
				sub:SetText(edit and "Press the button and PB picks the ground, the names and the colours for you." or "An admin needs to start the war. You can watch from here as soon as one is running.")
			elseif #bases == 1 then
				head:SetText(NameList(bases) .. " has no enemy.")
				sub:SetText(edit and "Add another side and the fighting starts." or "An admin needs to add an enemy.")
			else
				head:SetText(NameList(bases))
				if myBase then
					sub:SetText(LT("You are fighting for %s. Its units will not shoot you.", myBase.Name))
				elseif #(s.MyAggro or {}) > 0 then
					sub:SetText(s.MyAggro[1].Name .. " is hunting you for " .. s.MyAggro[1].Left .. " more seconds. Join a side and the hunt stops.")
				else
					sub:SetText(LT("You are on nobody's side: nobody shoots you unless you attack them. Join a side to fight, or just watch."))
				end
			end

			-- The big button.
			if #bases < 2 then
				if edit then
					go:SetText(LT("Start a war here"))
					go:SetEnabled(true)
					goAction = function() PB.Cmd("war_start", { sides = 2 }) end
				else
					go:SetText(LT("Waiting for an admin to start the war"))
					go:SetEnabled(false)
					goAction = nil
				end
			elseif myBase then
				go:SetText(LT("Leave %s", myBase.Name))
				go:SetEnabled(true)
				goAction = function() PB.Cmd("base_join", { id = "" }) end
			else
				go:SetText(LT("Fight for the side that needs help"))
				go:SetEnabled(true)
				goAction = function() PB.Cmd("base_join", { id = "auto" }) end
			end

			RebuildProblems(s.Problems or {})
			RebuildSides(bases, mine, edit)
			addBtn:SetVisible(edit and #bases >= 1 and #bases < 8)
			endBtn:SetVisible(edit and #bases >= 1)
		end
	end

	local back = adv:Add("DButton")
	back:SetText(LT("< Back to the war"))
	back:Dock(TOP)
	back:SetTall(26)
	back:DockMargin(0, 0, 0, 4)
	back.DoClick = function() ShowAdvanced(false) end

	sheet = adv:Add("DPropertySheet")
	sheet:Dock(FILL)

	-- Bases tab -------------------------------------------------------------------------------
	do
		local p = vgui.Create("DPanel", sheet)
		p:DockPadding(6, 6, 6, 6)
		sheet:AddSheet("Bases", p, "icon16/house.png")

		local left = p:Add("DPanel")
		left:Dock(LEFT)
		left:SetWide(420)
		left:SetPaintBackground(false)

		local items = left:Add("DListView")
		items:Dock(FILL)
		items:SetMultiSelect(false)
		items:AddColumn(LT("Faction"))
		items:AddColumn(LT("Vehicles")):SetFixedWidth(60)
		items:AddColumn(LT("Supply")):SetFixedWidth(55)
		items:AddColumn(LT("Zones")):SetFixedWidth(45)
		items:AddColumn(LT("Difficulty")):SetFixedWidth(70)
		items:AddColumn(LT("K/L")):SetFixedWidth(50)

		local newRow = left:Add("DPanel")
		newRow:Dock(BOTTOM)
		newRow:SetTall(30)
		newRow:DockMargin(0, 6, 0, 0)
		newRow:SetPaintBackground(false)
		local spawn = Btn(newRow, "Spawn new base where I'm aiming", function() PB.Cmd("base_spawn", {}) end, FILL)
		spawn:SetIcon("icon16/add.png")

		local right = p:Add("DScrollPanel")
		right:Dock(FILL)
		right:DockMargin(8, 0, 0, 0)

		local name = right:Add("DTextEntry")
		Label(right, "Faction name"):MoveToBefore(name)
		name:Dock(TOP)
		local colorL = Label(right, "Faction color")
		local mixer = right:Add("DColorMixer")
		mixer:Dock(TOP)
		mixer:SetTall(110)
		mixer:SetAlphaBar(false)
		mixer:SetPalette(false)
		local alliance = Slider(right, "Alliance (0 = fights everyone; same number = allies)", 0, 20)
		local autoDiff = Check(right, "Adjust difficulty by itself to keep the war close (recommended)")
		local diff = Slider(right, "Difficulty (1 Recruit .. 4 Ace); used only when the box above is off", 1, 4)
		autoDiff.OnChange = function(_, on) diff:SetEnabled(not on) end
		local maxU = Slider(right, "Max vehicles alive", 0, 32)
		local excl = Slider(right, "Safe / exclusion radius", 500, 12000)
		local income = Slider(right, "Income multiplier", 0, 5, 2)
		Label(right, "Infantry")
		local infBox = right:Add("DComboBox")
		infBox:Dock(TOP)
		infBox:AddChoice(LT("Automatic (by base order)"), "")
		infBox:AddChoice(LT("Combine soldiers"), "combine")
		infBox:AddChoice(LT("Rebels"), "rebels")
		infBox:AddChoice(LT("Metro police"), "police")
		local active = Check(right, "Active (produces and commands vehicles)")
		local persist = Check(right, "Persistent (respawns after map restart / cleanup)")

		Label(right, "Roster - allowed vehicles (none ticked = all enabled vehicles)")
		local roster = right:Add("DListView")
		roster:Dock(TOP)
		roster:SetTall(130)
		roster:SetMultiSelect(true)
		roster:AddColumn(LT("Vehicle"))
		roster:AddColumn(LT("Type")):SetFixedWidth(70)
		roster:AddColumn(LT("Price")):SetFixedWidth(50)

		local errorL = Label(right, "")
		errorL:SetTextColor(Color(170, 40, 30))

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

		local buttons = right:Add("DPanel")
		buttons:Dock(TOP)
		buttons:SetTall(118)
		buttons:DockMargin(0, 8, 0, 0)
		buttons:SetPaintBackground(false)
		Btn(buttons, "Apply changes", function() local id = Selected(items) if id then PB.Cmd("base_update", { id = id, cfg = Cfg() }) end end):SetIcon("icon16/accept.png")
		Btn(buttons, "Join this faction (fight alongside it)", function() local id = Selected(items) if id then PB.Cmd("base_join", { id = id }) end end):SetIcon("icon16/group_add.png")
		Btn(buttons, "Leave my faction", function() PB.Cmd("base_join", { id = "" }) end)
		Btn(buttons, "Teleport to base", function() local id = Selected(items) if id then PB.Cmd("base_goto", { id = id }) end end)

		local danger = right:Add("DPanel")
		danger:Dock(TOP)
		danger:SetTall(60)
		danger:SetPaintBackground(false)
		Btn(danger, "Despawn this base's vehicles", function() local id = Selected(items) if id then PB.Cmd("base_clear_units", { id = id }) end end)
		Btn(danger, "Delete base", function()
			local id = Selected(items)
			if id then Derma_Query(LT("Delete this base and its vehicles?"), "PB", LT("Delete"), function() PB.Cmd("base_remove", { id = id }) end, LT("Cancel")) end
		end):SetIcon("icon16/delete.png")

		local shown
		local function Fill(b, s)
			shown = b.ID
			name:SetValue(b.Name or "")
			mixer:SetColor(ColorFromVec(b.Color))
			alliance:SetValue(b.Alliance or 0)
			diff:SetValue(b.Difficulty or 3)
			autoDiff:SetChecked(b.AutoDiff ~= false)
			diff:SetEnabled(b.AutoDiff == false)
			maxU:SetValue(b.MaxUnits or 6)
			excl:SetValue(b.Exclusion or 2500)
			income:SetValue(b.Income or 1)
			active:SetChecked(b.Active)
			persist:SetChecked(b.Persistent)
			local kinds = { [""] = 1, combine = 2, rebels = 3, police = 4 }
			infBox:ChooseOptionID(kinds[b.Infantry or ""] or 1)
			local allowed = {}
			for _, id in ipairs(b.Roster or {}) do allowed[id] = true end
			roster:Clear()
			for _, veh in ipairs(s.Vehicles or {}) do
				local line = roster:AddLine(veh.Name, veh.Type or "?", veh.Price)
				line.PB_Key = veh.ID
				if allowed[veh.ID] then line:SetSelected(true) end
			end
			errorL:SetText(b.LastError and ("Last spawn error: " .. b.LastError) or "")
		end

		items.OnRowSelected = function(_, _, line)
			if PB.MenuState then Fill(line.PB_Row, PB.MenuState) end
		end

		panels.Bases = function(s)
			Refill(items, s.Bases or {}, function(b) return b.ID end, function(b)
				local mark = (s.MyFaction == b.ID) and " (you)" or ""
				local diffs = PB.Difficulty[b.Difficulty or 3]
				return { (b.Name or "?") .. mark, (b.Units or 0) .. "/" .. (b.MaxUnits or 0), b.Points or 0, b.ZonesHeld or 0,
					diffs and diffs.Name or "?", (b.Stats and b.Stats.Kills or 0) .. "/" .. (b.Stats and b.Stats.Lost or 0) }
			end)
			if not shown and s.Bases and s.Bases[1] then
				items:SelectFirstItem()
			elseif shown and not FindRow(s.Bases, "ID", shown) then
				shown = nil
			end
			for _, c in ipairs({ name, mixer, alliance, autoDiff, maxU, excl, income, active, persist, buttons, danger }) do c:SetEnabled(s.CanEdit == true) end
			diff:SetEnabled(s.CanEdit == true and not autoDiff:GetChecked())
			spawn:SetEnabled(s.CanEdit)
			colorL:SetText(shown and "Faction color" or "Faction color (select a base)")
		end
	end

	-- Vehicles tab ----------------------------------------------------------------------------
	do
		local p = vgui.Create("DPanel", sheet)
		p:DockPadding(6, 6, 6, 6)
		sheet:AddSheet("Vehicles", p, "icon16/car.png")

		local help = Label(p, "The library is ACF-3's bundled public vehicles (data_static/acf_public_dupes), typed with ACF's own metadata (MBT, LT, IFV, SPG, AA, Transport). Aircraft are listed but disabled. Test Spawn measures live cost, mass, gun and power. You can still add extra AIO dupes from data/.")
		help:SetWrap(true)
		help:SetTall(34)

		local items = p:Add("DListView")
		items:Dock(FILL)
		items:SetMultiSelect(false)
		items:AddColumn(LT("Name"))
		items:AddColumn(LT("Type")):SetFixedWidth(80)
		items:AddColumn(LT("Mobility")):SetFixedWidth(60)
		items:AddColumn(LT("Pack / author")):SetFixedWidth(150)
		items:AddColumn(LT("Price")):SetFixedWidth(50)
		items:AddColumn(LT("ACF cost")):SetFixedWidth(60)
		items:AddColumn(LT("Mass t")):SetFixedWidth(55)
		items:AddColumn(LT("Gun mm")):SetFixedWidth(55)
		items:AddColumn(LT("kW/t")):SetFixedWidth(45)
		items:AddColumn(LT("Crew")):SetFixedWidth(40)
		items:AddColumn(LT("Status")):SetFixedWidth(190)

		local bar = p:Add("DPanel")
		bar:Dock(BOTTOM)
		bar:SetTall(60)
		bar:DockMargin(0, 6, 0, 0)
		bar:SetPaintBackground(false)

		local row1 = bar:Add("DPanel") row1:Dock(TOP) row1:SetTall(28) row1:SetPaintBackground(false)
		local row2 = bar:Add("DPanel") row2:Dock(TOP) row2:SetTall(28) row2:DockMargin(0, 4, 0, 0) row2:SetPaintBackground(false)

		local function RowBtn(row, text, fn, w)
			local b = row:Add("DButton")
			b:SetText(text)
			b:Dock(LEFT)
			b:SetWide(w or 130)
			b:DockMargin(0, 0, 4, 0)
			b.DoClick = fn
			return b
		end

		RowBtn(row1, "Reload ACF vehicles", function() PB.Cmd("veh_reseed", {}) end):SetIcon("icon16/arrow_refresh.png")
		RowBtn(row1, "Add extra dupe file...", function() PB.Cmd("veh_files", {}) end):SetIcon("icon16/add.png")
		RowBtn(row1, "Test spawn + profile", function() local id = Selected(items) if id then PB.Cmd("veh_test", { id = id }) end end):SetIcon("icon16/wrench.png")
		RowBtn(row1, "Enable / disable", function()
			local id = Selected(items)
			local row = id and FindRow(PB.MenuState.Vehicles, "ID", id)
			if row then PB.Cmd("veh_update", { id = id, enabled = not row.Enabled }) end
		end)
		RowBtn(row1, "Retry (clear error)", function() local id = Selected(items) if id then PB.Cmd("veh_update", { id = id, clearError = true }) end end)
		RowBtn(row1, "Remove / disable", function() local id = Selected(items) if id then PB.Cmd("veh_remove", { id = id }) end end):SetIcon("icon16/delete.png")

		local roleBox = row2:Add("DComboBox")
		roleBox:Dock(LEFT)
		roleBox:SetWide(170)
		roleBox:DockMargin(0, 0, 4, 0)
		roleBox:SetValue("Override type...")
		roleBox:AddChoice(LT("ACF metadata type (default)"), "auto")
		for _, t in ipairs(PB.TypeOrder) do roleBox:AddChoice(t .. " - " .. PB.Types[t].Label, t) end
		roleBox.OnSelect = function(_, _, _, role)
			local id = Selected(items)
			if id then PB.Cmd("veh_update", { id = id, role = role }) end
		end

		local cost = row2:Add("DNumberWang")
		cost:Dock(LEFT)
		cost:SetWide(70)
		cost:SetMinMax(0, 5000)
		cost:DockMargin(0, 0, 4, 0)
		RowBtn(row2, "Set price (0 = auto)", function() local id = Selected(items) if id then PB.Cmd("veh_update", { id = id, cost = cost:GetValue() }) end end, 140)
		RowBtn(row2, "Rename...", function()
			local id = Selected(items)
			if id then Derma_StringRequest("PB", "New name", "", function(t) PB.Cmd("veh_update", { id = id, name = t }) end) end
		end, 90)

		panels.Vehicles = function(s)
			Refill(items, s.Vehicles or {}, function(v) return v.ID end, function(v)
				local typeValue = (v.Type or "?") .. ((v.Role and v.Role ~= "auto") and " (override)" or "")
				local status = v.Error and (v.Error) or (v.Enabled and (v.Profiled and "ready" or "ready - not profiled yet") or "disabled")
				local pack = v.Bundled and ((v.Pack or "?") .. (v.Author and (" / " .. v.Author) or "")) or "custom file"
				return { v.Name or v.ID, typeValue, v.Mobility or "-", pack, v.Price or "", v.Cost and math.Round(v.Cost) or "-", v.Mass and math.Round(v.Mass / 1000, 1) or "-",
					v.Caliber and math.Round(v.Caliber) or "-", v.PW and math.Round(v.PW, 1) or "-", v.Crew or "-", status }
			end)
			bar:SetEnabled(s.CanEdit)
		end

		Menu.OnFiles = function(_, files)
			local f = vgui.Create("DFrame")
			f:SetTitle(LT("Add vehicle - server dupe files"))
			f:SetSize(520, 460)
			f:Center()
			f:MakePopup()
			local search = f:Add("DTextEntry")
			search:Dock(TOP)
			search:SetPlaceholderText("Filter...")
			local fl = f:Add("DListView")
			fl:Dock(FILL)
			fl:AddColumn(LT("File"))
			local function Fill()
				fl:Clear()
				local q = string.lower(search:GetValue())
				for _, path in ipairs(files) do
					if q == "" or string.find(string.lower(path), q, 1, true) then fl:AddLine(path) end
				end
			end
			search.OnChange = Fill
			Fill()
			local add = f:Add("DButton")
			add:Dock(BOTTOM)
			add:SetTall(28)
			add:SetText(LT("Add selected to library"))
			add.DoClick = function()
				local _, line = fl:GetSelectedLine()
				if line then PB.Cmd("veh_add", { path = line:GetColumnText(1) }) f:Close() end
			end
			fl.DoDoubleClick = function(_, _, line) PB.Cmd("veh_add", { path = line:GetColumnText(1) }) f:Close() end
		end
	end

	-- Zones tab -------------------------------------------------------------------------------
	do
		local p = vgui.Create("DPanel", sheet)
		p:DockPadding(6, 6, 6, 6)
		sheet:AddSheet("Zones", p, "icon16/flag_blue.png")

		local items = p:Add("DListView")
		items:Dock(FILL)
		items:SetMultiSelect(false)
		items:AddColumn(LT("Zone"))
		items:AddColumn(LT("Owner"))
		items:AddColumn(LT("Progress")):SetFixedWidth(70)
		items:AddColumn(LT("Radius")):SetFixedWidth(60)
		items:AddColumn(LT("Type")):SetFixedWidth(80)

		local side = p:Add("DPanel")
		side:Dock(RIGHT)
		side:SetWide(240)
		side:DockMargin(8, 0, 0, 0)
		side:SetPaintBackground(false)

		local zName = side:Add("DTextEntry")
		Label(side, "New zone name (blank = auto)"):MoveToBefore(zName)
		zName:Dock(TOP)
		local radius = Slider(side, "Radius", 150, 4000)
		radius:SetValue(GetConVar("pb_zone_radius") and GetConVar("pb_zone_radius"):GetFloat() or 650)
		Btn(side, "Add zone where I'm aiming", function() PB.Cmd("zone_add", { name = zName:GetValue(), radius = radius:GetValue() }) end):SetIcon("icon16/flag_green.png")
		Btn(side, "Apply radius to selected", function() local e = Selected(items) if e then PB.Cmd("zone_update", { ent = e, radius = radius:GetValue() }) end end)
		Btn(side, "Keep selected (make manual/persistent)", function() local e = Selected(items) if e then PB.Cmd("zone_update", { ent = e, manual = true }) end end)
		Btn(side, "Remove selected", function() local e = Selected(items) if e then PB.Cmd("zone_remove", { ent = e }) end end):SetIcon("icon16/delete.png")
		Btn(side, "Regenerate auto zones", function() PB.Cmd("zone_regen", {}) end):SetIcon("icon16/arrow_refresh.png")
		Btn(side, "Clear auto zones", function() PB.Cmd("zone_clear_auto", {}) end)

		panels.Zones = function(s)
			Refill(items, s.Zones or {}, function(z) return z.Ent end, function(z)
				return { z.Name, z.Owner, math.Round((z.Progress or 0) * 100) .. "%", math.Round(z.Radius or 0), z.Manual and "manual" or "auto" }
			end)
			side:SetEnabled(s.CanEdit)
		end
	end

	-- Settings tab ----------------------------------------------------------------------------
	do
		local p = vgui.Create("DScrollPanel", sheet)
		p:DockPadding(8, 8, 8, 8)
		sheet:AddSheet("Settings", p, "icon16/cog.png")

		local controls = {}
		local function CV(name, text, min, max, dec)
			local cVar = GetConVar("pb_" .. name)
			local s = Slider(p, text, min, max, dec)
			s:SetValue(cVar and cVar:GetFloat() or min)
			s.OnValueChanged = function(_, val)
				timer.Create("PB_CV_" .. name, 0.4, 1, function() PB.Cmd("cvar", { name = name, value = math.Round(val, dec or 0) }) end)
			end
			controls[#controls + 1] = s
		end
		local function CB(name, text)
			local cVar = GetConVar("pb_" .. name)
			local c = Check(p, text)
			c:SetChecked(cVar and cVar:GetBool())
			c.OnChange = function(_, val) PB.Cmd("cvar", { name = name, value = val and 1 or 0 }) end
			controls[#controls + 1] = c
		end

		CB("enabled", "PB enabled (master switch)")
		CV("max_units", "Global vehicle cap", 0, 64)
		CV("spawn_interval", "Seconds between pastes (any base)", 1, 60)
		CV("min_players", "Players required before bases produce", 0, 16)
		CV("zone_count", "Auto zone count", 0, 26)
		CV("zone_radius", "Default zone radius", 150, 4000)
		CV("capture_time", "Capture time (s, one vehicle)", 3, 180)
		CV("engage_range", "Engagement range (units)", 1000, 40000)
		CV("spawn_exclusion", "Default base safe radius", 500, 12000)
		CV("wreck_time", "Wreck cleanup (s)", 0, 300)
		CV("budget_ms", "AI CPU budget per tick (ms)", 0.25, 10, 2)
		CB("players_hostile", "Players without a faction are ALWAYS targets (off = friendly until provoked)")
		CV("aggro_minutes_per_kill", "Provoked: minutes hostile per kill", 0, 10)
		CV("aggro_max_minutes", "Provoked: max minutes hostile", 0, 30)
		CB("infantry", "Bases field NPC infantry squads")
		CV("squads_per_base", "Squads per base", 0, 8)
		CV("squad_size", "Soldiers per squad", 1, 8)
		CV("max_npcs", "Global infantry cap", 0, 120)
		CB("safe_zone", "Base safe zones (no damage, no firing inside own base)")
		CB("bypass_player_check", "Let NPC vehicles fire without a seated player (crew rules still apply)")
		CB("debug_draw", "Debug overlay (paths, aim lines)")
		CB("render_trim", "Faster (opt-in): hide the physical props under a vehicle's visual mesh")
		CB("detail_lod", "Faster (opt-in): far vehicles skip small parts; treads vanish at range")

		Label(p, "Client")
		local hud = Check(p, "Show zone & vehicle HUD markers")
		hud:SetConVar("pb_hud")
		local hudU = Check(p, "Show vehicle markers")
		hudU:SetConVar("pb_hud_units")
		Check(p, "Label each vehicle's tactic (overwatch, hull-down, staging...)"):SetConVar("pb_hud_tactics")
		Check(p, "Colour-blind safe faction colours on the HUD"):SetConVar("pb_hud_colorblind")
		Slider(p, "HUD size (text and markers)", 0.75, 2, 2):SetConVar("pb_hud_scale")
		Check(p, "Show the scoreboard"):SetConVar("pb_hud_scores")
		Check(p, "Show the kill feed"):SetConVar("pb_hud_feed")
		Check(p, "Show the generals' banter (what each side is planning)"):SetConVar("pb_hud_banter")
		Check(p, "Show zone rings on the ground"):SetConVar("pb_hud_rings")
		Check(p, "Hear and see distant battles"):SetConVar("pb_ambience")
		Check(p, "Radio stinger when your side takes or loses a zone"):SetConVar("pb_stingers")
		Check(p, "Hear your side's radio (contact, unit down, displacing)"):SetConVar("pb_radio")

		Label(p, "Your vehicle")
		Btn(p, "Give the vehicle I'm aiming at to my side's AI", function() RunConsoleCommand("pb_ai_insert") end)
		Btn(p, "Take back my vehicles from the AI", function() RunConsoleCommand("pb_ai_recall") end)
		Btn(p, "Call (or dismiss) an infantry escort", function() RunConsoleCommand("pb_request_escort") end)
		Btn(p, "Ping the zone I'm aiming at as our objective", function() RunConsoleCommand("pb_ping") end)

		Label(p, "Maintenance")
		local m1 = Btn(p, "Save layout for this map now", function() PB.Cmd("save", {}) end)
		local m2 = Btn(p, "Rebuild navigation graph", function() PB.Cmd("nav_rebuild", {}) end)
		local m3 = Btn(p, "Despawn ALL PB vehicles", function() RunConsoleCommand("pb_clear_units") end)
		controls[#controls + 1] = m1
		controls[#controls + 1] = m2
		controls[#controls + 1] = m3

		panels.Settings = function(s)
			for _, c in ipairs(controls) do c:SetEnabled(s.CanEdit) end
		end
	end

	-- Status tab ------------------------------------------------------------------------------
	do
		local p = vgui.Create("DPanel", sheet)
		p:DockPadding(10, 10, 10, 10)
		sheet:AddSheet("Status", p, "icon16/chart_bar.png")
		local text = p:Add("RichText")
		text:Dock(FILL)

		panels.Status = function(s)
			text:SetText(LT(""))
			local function Line(str, col)
				text:InsertColorChange(col and col.r or 30, col and col.g or 30, col and col.b or 30, 255)
				text:AppendText(str .. "\n")
			end
			Line("Dependencies: ACF " .. (s.HasACF and "OK" or "MISSING") .. ", Advanced Duplicator 2 " .. (s.HasAD2 and "OK" or "MISSING"),
				(s.HasACF and s.HasAD2) and nil or Color(190, 40, 30))
			Line("Infantry weapons: " .. (s.HasSweps and "ACF weapon pack" or "built-in HL2 RPG fallback (the ACF weapon pack is not installed)"))
			Line(string.format("Navigation: %s, %d nodes%s", s.Nav.Source or "?", s.Nav.Count or 0, s.Nav.Ready and "" or " (building...)"))
			Line(string.format("AI cost: %.3f ms/tick average, %.3f ms peak", s.Perf.Avg or 0, s.Perf.Peak or 0))
			Line(string.format("Live vehicles: %d, infantry: %d in %d squads, paste queue: %d", s.UnitCount or 0, s.NPCs or 0, s.Squads or 0, s.Perf.Queue or 0))
			for _, a in ipairs(s.MyAggro or {}) do Line(string.format("%s treats you as an enemy for %ds more", a.Name, a.Left), Color(190, 60, 40)) end
			Line(string.format("Bases: %d, zones: %d, library vehicles: %d", #(s.Bases or {}), #(s.Zones or {}), #(s.Vehicles or {})))
			if not s.CanEdit then Line("You are viewing read-only (admin required to edit).", Color(150, 90, 20)) end
		end
	end

	function Menu:OnState(s)
		-- One broken panel must not blank the rest of the menu.
		for name, fn in pairs(panels) do
			local ok, err = pcall(fn, s)
			if not ok then ErrorNoHalt("[PB] menu panel " .. name .. ": " .. tostring(err) .. "\n") end
		end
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
	if next(PB.MenuState) then Menu:OnState(PB.MenuState) end
end

concommand.Add("pb_menu", Open)

-- Escape closes the PB menu (players expect it) instead of opening the game's pause menu under it, where the frame lost
-- its mouse focus and stayed on screen (live playtest).
hook.Add("OnPauseMenuShow", "PB_MenuEscape", function()
	if IsValid(Menu) and Menu:IsVisible() then Menu:Close() return false end
end)

hook.Add("OnPlayerChat", "PB_MenuChat", function(ply, text)
	if ply == LocalPlayer() and (text == "!pb" or text == "/pb") then
		Open()
		return true
	end
end, nil, "Open the PB menu.")

list.Set("DesktopWindows", "PBMenu", {
	title = "PB Menu",
	icon = "icon64/tool.png",
	init = function(icon, window)
		window:Remove()
		Open()
	end,
})

hook.Add("PopulateToolMenu", "PB_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "PB NPC Bases", "PB_Menu", "PB Menu", "", "", function(pnl)
		pnl:Help("Persistent ACF NPC bases.")
		pnl:Button("Open PB Menu", "pb_menu")
		pnl:CheckBox("Show HUD markers", "pb_hud")
	end)
end)
