-- PB Menu. The first screen is the whole job for most players: one button to start a war (or join one), the problems
-- that stop it with a fix button each, and the sides with a Join button. Everything else (bases, vehicle library, zones,
-- settings, status) lives behind "Advanced options" and is never required.
-- Open with: console `pb_menu`, chat `!pb`, the C-menu desktop icon, or Spawnmenu > Utilities > PB.

PB.MenuState = PB.MenuState or {}
-- Every visible menu string goes through LT (translated by its English text; the helpers below do it for their labels).
local function LT(Text, ...) return PB.LT and PB.LT(Text, ...) or (select("#", ...) > 0 and string.format(Text, ...) or Text) end

--- Sends a command. Payloads over the server's limit are refused here rather than sent to be dropped.
function PB.Cmd(Name, Args)
	local Data = util.Compress(util.TableToJSON(Args or {}))
	if not Data or #Data > 8000 or #Name > 24 then return false end
	net.Start(PB.Net.Cmd)
	net.WriteString(Name)
	net.WriteUInt(#Data, 16)
	net.WriteData(Data, #Data)
	net.SendToServer()
	return true
end

local Menu -- the open frame, if any

--- The server sends only the sections that changed (Live, Bases, Zones, Vehicles, Mine). Merge them into one state and
--- lift the fields of Live and Mine to the top so panels read S.CanEdit, S.Nav, S.Problems directly.
local function Merge(Tbl)
	local S = PB.MenuState
	for Key, Val in pairs(Tbl) do S[Key] = Val end
	for _, Sec in ipairs({ "Live", "Mine" }) do
		if Tbl[Sec] and istable(Tbl[Sec]) then
			for Key, Val in pairs(Tbl[Sec]) do S[Key] = Val end
		end
	end
	S.Nav, S.Perf = S.Nav or {}, S.Perf or {}
	return S
end

net.Receive(PB.Net.State, function()
	local Kind = net.ReadString()
	local Size = net.ReadUInt(32)
	if Size == 0 or Size > 60000 then return end
	local Json = util.Decompress(net.ReadData(Size) or "")
	local Tbl = Json and util.JSONToTable(Json)
	if not istable(Tbl) then return end
	if Kind == "state" then
		local S = Merge(Tbl)
		if IsValid(Menu) then Menu:OnState(S) end
	elseif Kind == "files" and IsValid(Menu) then
		Menu:OnFiles(Tbl)
	end
end)

-- Small UI helpers -----------------------------------------------------------------------------------

local function Btn(Parent, Text, Fn, Dock)
	local B = Parent:Add("DButton")
	B:SetText(LT(Text))
	B:Dock(Dock or TOP)
	B:DockMargin(0, 0, 0, 4)
	B:SetTall(24)
	B.DoClick = Fn
	return B
end

local function Label(Parent, Text)
	local L = Parent:Add("DLabel")
	L:SetText(LT(Text))
	L:SetDark(true)
	L:Dock(TOP)
	L:DockMargin(0, 4, 0, 2)
	return L
end

local function Slider(Parent, Text, Min, Max, Dec)
	local S = Parent:Add("DNumSlider")
	S:SetText(LT(Text))
	S:SetMinMax(Min, Max)
	S:SetDecimals(Dec or 0)
	S:Dock(TOP)
	S:SetDark(true)
	S:SetTall(26)
	return S
end

local function Check(Parent, Text)
	local C = Parent:Add("DCheckBoxLabel")
	C:SetText(LT(Text))
	C:SetDark(true)
	C:Dock(TOP)
	C:DockMargin(0, 4, 0, 4)
	return C
end

local function Selected(List)
	local _, Line = List:GetSelectedLine()
	return Line and Line.PB_Key
end

-- Fills a DListView, keeping the selected key selected.
local function Refill(List, Rows, KeyOf, Cols)
	local Keep = Selected(List)
	local Scroll = List.VBar and List.VBar:GetScroll() or 0
	List:Clear()
	for _, R in ipairs(Rows) do
		local Line = List:AddLine(unpack(Cols(R)))
		Line.PB_Key = KeyOf(R)
		Line.PB_Row = R
		if Line.PB_Key == Keep then Line:SetSelected(true) end
	end
	if List.VBar then List.VBar:SetScroll(Scroll) end
end

local function FindRow(Rows, Field, Key)
	for _, R in ipairs(Rows or {}) do if R[Field] == Key then return R end end
end

--- Server colours arrive as { x, y, z } in 0..1 (JSON has no Vector type).
local function ColorFromVec(V)
	if istable(V) or isvector(V) then
		local R, G, B = tonumber(V.x), tonumber(V.y), tonumber(V.z)
		if R and G and B then return Color(math.Clamp(R, 0, 1) * 255, math.Clamp(G, 0, 1) * 255, math.Clamp(B, 0, 1) * 255) end
	end
	return Color(255, 255, 255)
end

local GREEN, AMBER, RED = Color(130, 230, 140), Color(255, 170, 70), Color(255, 110, 90)

local function Say(Text, Col)
	chat.AddText(Col or GREEN, "[PB] ", color_white, Text)
end

--- "Red Lions", "Red Lions vs Blue Wolves", "A, B and C" for the headline.
local function NameList(Bases)
	local N = {}
	for _, B in ipairs(Bases) do N[#N + 1] = B.Name or "?" end
	if #N <= 2 then return table.concat(N, " vs ") end
	return table.concat(N, ", ", 1, #N - 1) .. " and " .. N[#N]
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

	local Panels = {}

	-- Advanced options (hidden until asked for; nothing in here is ever required) -----------------------------------
	local Adv = Menu:Add("DPanel")
	Adv:Dock(FILL)
	Adv:SetPaintBackground(false)
	Adv:SetVisible(false)

	local Sheet -- created below, inside Adv, after the back button so the button keeps its row

	-- War view: the whole job for most players -----------------------------------------------------------------
	local WarView = Menu:Add("DPanel")
	WarView:Dock(FILL)
	WarView:SetPaintBackground(false)

	local function ShowAdvanced(On)
		Adv:SetVisible(On)
		WarView:SetVisible(not On)
		Menu:SetTitle(On and LT("PB Advanced options") or LT("PB War"))
	end

	do
		local Bottom = WarView:Add("DPanel")
		Bottom:Dock(BOTTOM)
		Bottom:SetTall(30)
		Bottom:DockMargin(0, 6, 0, 0)
		Bottom:SetPaintBackground(false)

		local AdvBtn = Bottom:Add("DButton")
		AdvBtn:SetText(LT("Advanced options..."))
		AdvBtn:Dock(RIGHT)
		AdvBtn:SetWide(150)
		AdvBtn.DoClick = function() ShowAdvanced(true) end

		local AddBtn = Bottom:Add("DButton")
		AddBtn:SetText(LT("Add another side"))
		AddBtn:Dock(LEFT)
		AddBtn:SetWide(140)
		AddBtn:DockMargin(0, 0, 6, 0)
		AddBtn.DoClick = function() PB.Cmd("war_start", { add = true }) end

		local EndBtn = Bottom:Add("DButton")
		EndBtn:SetText(LT("End the war"))
		EndBtn:Dock(LEFT)
		EndBtn:SetWide(110)
		EndBtn:DockMargin(0, 0, 6, 0)
		EndBtn.DoClick = function()
			Derma_Query(LT("End the war? Every army and all their vehicles are removed."), "PB", LT("End the war"), function() PB.Cmd("war_end", {}) end, LT("Keep it"))
		end

		local HudBox = Bottom:Add("DCheckBoxLabel")
		HudBox:SetText(LT("Show war HUD"))
		HudBox:SetDark(true)
		HudBox:SetConVar("pb_hud")
		HudBox:Dock(FILL)
		HudBox:DockMargin(8, 7, 0, 0)

		local Head = WarView:Add("DLabel")
		Head:SetFont("DermaLarge")
		Head:SetDark(true)
		Head:SetWrap(true)
		Head:SetAutoStretchVertical(true)
		Head:Dock(TOP)

		Head:SetText(LT("Checking on the war..."))

		local Sub = WarView:Add("DLabel")
		Sub:SetDark(true)
		Sub:SetWrap(true)
		Sub:SetAutoStretchVertical(true)
		Sub:Dock(TOP)
		Sub:DockMargin(0, 4, 0, 8)

		-- The one big button. What it does depends on the state; the player never chooses between buttons.
		local Go = WarView:Add("DButton")
		Go:SetFont("DermaLarge")
		Go:Dock(TOP)
		Go:SetTall(54)
		Go:DockMargin(0, 0, 0, 8)
		local GoAction

		Go.DoClick = function()
			if GoAction then GoAction() end
		end

		local Scroll = WarView:Add("DScrollPanel")
		Scroll:Dock(FILL)

		local ProbBox = Scroll:Add("DPanel")
		ProbBox:Dock(TOP)
		ProbBox:SetPaintBackground(false)
		local SideBox = Scroll:Add("DPanel")
		SideBox:Dock(TOP)
		SideBox:SetPaintBackground(false)
		SideBox:DockMargin(0, 6, 0, 0)

		local ProbSig = ""
		local SideSig, SideRows = "", {}
		local ROW = 46

		local function RebuildProblems(List)
			local Sig = {}
			for _, P in ipairs(List) do Sig[#Sig + 1] = tostring(P.Id) .. "|" .. tostring(P.Text) .. "|" .. tostring(P.Sev) .. "|" .. tostring(P.FixLabel) end
			Sig = table.concat(Sig, "\n")
			if Sig == ProbSig then return end
			ProbSig = Sig
			ProbBox:Clear()
			local Shown = 0
			for _, P in ipairs(List) do
				if Shown >= 6 then break end
				Shown = Shown + 1
				local Row = ProbBox:Add("DPanel")
				Row:Dock(TOP)
				Row:SetTall(ROW)
				Row:DockMargin(0, 0, 0, 4)
				local Col = (P.Sev or 1) >= 3 and RED or ((P.Sev or 1) == 2 and AMBER or Color(120, 170, 230))
				Row.Paint = function(_, W, H)
					surface.SetDrawColor(235, 235, 235, 255)
					surface.DrawRect(0, 0, W, H)
					surface.SetDrawColor(Col.r, Col.g, Col.b, 255)
					surface.DrawRect(0, 0, 6, H)
				end
				-- Server-built text is translated by the row's id ("pb.problem.<id>", "pb.fix.<fix>", "pb.link.<id>"), else
				-- shown as the server sent it (rows with live numbers in their id keep the English).
				local Text = tostring(P.Text or "")
				if P.Id and PB.L then
					local Base = P.AskAdmin and Text:gsub(" Ask an admin to fix it%.$", "") or Text
					local Tr = PB.L("problem." .. tostring(P.Id), Base)
					if Tr ~= Base then Text = Tr .. (P.AskAdmin and (" " .. LT("Ask an admin to fix it.")) or "") end
				end
				-- A fix button, or a link to copy when the fix is installing something. Informational rows have neither.
				local Act
				if P.Fix and P.Id then
					Act = Row:Add("DButton")
					Act:SetText(PB.L and PB.L("fix." .. tostring(P.Fix), P.FixLabel or "Fix it") or (P.FixLabel or "Fix it"))
					Act.DoClick = function() PB.Cmd("fix", { id = P.Id }) end
				elseif isstring(P.Link) then
					Act = Row:Add("DButton")
					Act:SetText(PB.L and PB.L("link." .. tostring(P.Id), P.LinkLabel or LT("Copy link")) or (P.LinkLabel or "Copy link"))
					Act.DoClick = function() SetClipboardText(P.Link) Say("Link copied. Paste it into your web browser.") end
				end
				if Act then
					Act:Dock(RIGHT)
					Act:SetWide(190)
					Act:DockMargin(4, 6, 6, 6)
				end
				local T = Row:Add("DLabel")
				T:SetText(Text)
				T:SetDark(true)
				T:SetWrap(true)
				T:Dock(FILL)
				T:DockMargin(14, 2, 4, 2)
				T:SetTooltip(Text)
			end
			ProbBox:SetTall(Shown * (ROW + 4))
		end

		local function RebuildSides(Bases, Mine, CanEdit)
			local Sig = {}
			for _, B in ipairs(Bases) do Sig[#Sig + 1] = tostring(B.ID) end
			Sig = table.concat(Sig, ",") .. "|" .. tostring(Mine)
			if Sig ~= SideSig then
				SideSig = Sig
				SideBox:Clear()
				SideRows = {}
				for _, B in ipairs(Bases) do
					local Row = SideBox:Add("DPanel")
					Row:Dock(TOP)
					Row:SetTall(ROW)
					Row:DockMargin(0, 0, 0, 4)
					local R = { Panel = Row }
					Row.Paint = function(_, W, H)
						local C = R.Col or color_white
						surface.SetDrawColor(235, 235, 235, 255)
						surface.DrawRect(0, 0, W, H)
						surface.SetDrawColor(C.r, C.g, C.b, 255)
						surface.DrawRect(0, 0, 10, H)
					end
					R.Join = Row:Add("DButton")
					R.Join:Dock(RIGHT)
					R.Join:SetWide(190)
					R.Join:DockMargin(4, 6, 6, 6)
					local ID = B.ID
					local IsMine = (Mine == ID)
					R.Join:SetText(IsMine and "Leave this side" or "Fight for this side")
					R.Join.DoClick = function() PB.Cmd("base_join", { id = IsMine and "" or ID }) end
					R.Name = Row:Add("DLabel")
					R.Name:SetFont("DermaDefaultBold")
					R.Name:SetDark(true)
					R.Name:Dock(TOP)
					R.Name:DockMargin(18, 5, 4, 0)
					R.Stats = Row:Add("DLabel")
					R.Stats:SetDark(true)
					R.Stats:Dock(FILL)
					R.Stats:DockMargin(18, 0, 4, 0)
					SideRows[ID] = R
				end
				SideBox:SetTall(#Bases * (ROW + 4))
			end
			for _, B in ipairs(Bases) do
				local R = SideRows[B.ID]
				if R then
					R.Col = ColorFromVec(B.Color)
					R.Name:SetText((B.Name or "?") .. ((Mine == B.ID) and "   (your side)" or ""))
					local NU, Cap = B.Units or 0, B.CapNow or B.Units or 0
					R.Stats:SetText(string.format("%d of %d %s   supply %d   %d zones   %d kills, %d lost%s", NU, Cap, Cap == 1 and "vehicle" or "vehicles", B.Points or 0, B.ZonesHeld or 0,
						B.Stats and B.Stats.Kills or 0, B.Stats and B.Stats.Lost or 0, B.DiffNote and ("   (" .. B.DiffNote .. ")") or ""))
				end
			end
		end

		Panels.War = function(S)
			local Bases, Edit = S.Bases or {}, S.CanEdit == true
			local Mine = S.MyFaction
			if Mine == "" then Mine = nil end
			local MyBase = Mine and FindRow(Bases, "ID", Mine)
			if Mine and not MyBase then Mine = nil end

			-- Headline and sub line: say what is happening in a sentence, and what happens to me.
			if #Bases == 0 then
				Head:SetText(LT("No war yet."))
				Sub:SetText(Edit and "Press the button and PB picks the ground, the names and the colours for you." or "An admin needs to start the war. You can watch from here as soon as one is running.")
			elseif #Bases == 1 then
				Head:SetText(NameList(Bases) .. " has no enemy.")
				Sub:SetText(Edit and "Add another side and the fighting starts." or "An admin needs to add an enemy.")
			else
				Head:SetText(NameList(Bases))
				if MyBase then
					Sub:SetText(LT("You are fighting for %s. Its units will not shoot you.", MyBase.Name))
				elseif #(S.MyAggro or {}) > 0 then
					Sub:SetText(S.MyAggro[1].Name .. " is hunting you for " .. S.MyAggro[1].Left .. " more seconds. Join a side and the hunt stops.")
				else
					Sub:SetText(LT("You are on nobody's side: nobody shoots you unless you attack them. Join a side to fight, or just watch."))
				end
			end

			-- The big button.
			if #Bases < 2 then
				if Edit then
					Go:SetText(LT("Start a war here"))
					Go:SetEnabled(true)
					GoAction = function() PB.Cmd("war_start", { sides = 2 }) end
				else
					Go:SetText(LT("Waiting for an admin to start the war"))
					Go:SetEnabled(false)
					GoAction = nil
				end
			elseif MyBase then
				Go:SetText(LT("Leave %s", MyBase.Name))
				Go:SetEnabled(true)
				GoAction = function() PB.Cmd("base_join", { id = "" }) end
			else
				Go:SetText(LT("Fight for the side that needs help"))
				Go:SetEnabled(true)
				GoAction = function() PB.Cmd("base_join", { id = "auto" }) end
			end

			RebuildProblems(S.Problems or {})
			RebuildSides(Bases, Mine, Edit)
			AddBtn:SetVisible(Edit and #Bases >= 1 and #Bases < 8)
			EndBtn:SetVisible(Edit and #Bases >= 1)
		end
	end

	local Back = Adv:Add("DButton")
	Back:SetText(LT("< Back to the war"))
	Back:Dock(TOP)
	Back:SetTall(26)
	Back:DockMargin(0, 0, 0, 4)
	Back.DoClick = function() ShowAdvanced(false) end

	Sheet = Adv:Add("DPropertySheet")
	Sheet:Dock(FILL)

	-- Bases tab -------------------------------------------------------------------------------
	do
		local P = vgui.Create("DPanel", Sheet)
		P:DockPadding(6, 6, 6, 6)
		Sheet:AddSheet("Bases", P, "icon16/house.png")

		local Left = P:Add("DPanel")
		Left:Dock(LEFT)
		Left:SetWide(420)
		Left:SetPaintBackground(false)

		local List = Left:Add("DListView")
		List:Dock(FILL)
		List:SetMultiSelect(false)
		List:AddColumn(LT("Faction"))
		List:AddColumn(LT("Vehicles")):SetFixedWidth(60)
		List:AddColumn(LT("Supply")):SetFixedWidth(55)
		List:AddColumn(LT("Zones")):SetFixedWidth(45)
		List:AddColumn(LT("Difficulty")):SetFixedWidth(70)
		List:AddColumn(LT("K/L")):SetFixedWidth(50)

		local NewRow = Left:Add("DPanel")
		NewRow:Dock(BOTTOM)
		NewRow:SetTall(30)
		NewRow:DockMargin(0, 6, 0, 0)
		NewRow:SetPaintBackground(false)
		local Spawn = Btn(NewRow, "Spawn new base where I'm aiming", function() PB.Cmd("base_spawn", {}) end, FILL)
		Spawn:SetIcon("icon16/add.png")

		local Right = P:Add("DScrollPanel")
		Right:Dock(FILL)
		Right:DockMargin(8, 0, 0, 0)

		local Name = Right:Add("DTextEntry")
		Label(Right, "Faction name"):MoveToBefore(Name)
		Name:Dock(TOP)
		local ColorL = Label(Right, "Faction color")
		local Mixer = Right:Add("DColorMixer")
		Mixer:Dock(TOP)
		Mixer:SetTall(110)
		Mixer:SetAlphaBar(false)
		Mixer:SetPalette(false)
		local Alliance = Slider(Right, "Alliance (0 = fights everyone; same number = allies)", 0, 20)
		local AutoDiff = Check(Right, "Adjust difficulty by itself to keep the war close (recommended)")
		local Diff = Slider(Right, "Difficulty (1 Recruit .. 4 Ace); used only when the box above is off", 1, 4)
		AutoDiff.OnChange = function(_, On) Diff:SetEnabled(not On) end
		local MaxU = Slider(Right, "Max vehicles alive", 0, 32)
		local Excl = Slider(Right, "Safe / exclusion radius", 500, 12000)
		local Income = Slider(Right, "Income multiplier", 0, 5, 2)
		Label(Right, "Infantry")
		local InfBox = Right:Add("DComboBox")
		InfBox:Dock(TOP)
		InfBox:AddChoice(LT("Automatic (by base order)"), "")
		InfBox:AddChoice(LT("Combine soldiers"), "combine")
		InfBox:AddChoice(LT("Rebels"), "rebels")
		InfBox:AddChoice(LT("Metro police"), "police")
		local Active = Check(Right, "Active (produces and commands vehicles)")
		local Persist = Check(Right, "Persistent (respawns after map restart / cleanup)")

		Label(Right, "Roster - allowed vehicles (none ticked = all enabled vehicles)")
		local Roster = Right:Add("DListView")
		Roster:Dock(TOP)
		Roster:SetTall(130)
		Roster:SetMultiSelect(true)
		Roster:AddColumn(LT("Vehicle"))
		Roster:AddColumn(LT("Type")):SetFixedWidth(70)
		Roster:AddColumn(LT("Price")):SetFixedWidth(50)

		local ErrorL = Label(Right, "")
		ErrorL:SetTextColor(Color(170, 40, 30))

		local function Cfg()
			local C = Mixer:GetColor()
			local R = {}
			for _, Line in ipairs(Roster:GetSelected()) do R[#R + 1] = Line.PB_Key end
			return {
				Name = Name:GetValue(), Color = { x = C.r / 255, y = C.g / 255, z = C.b / 255 },
				Alliance = math.Round(Alliance:GetValue()), Difficulty = math.Round(Diff:GetValue()),
				MaxUnits = math.Round(MaxU:GetValue()), Exclusion = Excl:GetValue(), Income = Income:GetValue(),
				Active = Active:GetChecked(), Persistent = Persist:GetChecked(), Roster = R, AutoDiff = AutoDiff:GetChecked(),
				Infantry = select(2, InfBox:GetSelected()) or "",
			}
		end

		local Buttons = Right:Add("DPanel")
		Buttons:Dock(TOP)
		Buttons:SetTall(118)
		Buttons:DockMargin(0, 8, 0, 0)
		Buttons:SetPaintBackground(false)
		Btn(Buttons, "Apply changes", function() local ID = Selected(List) if ID then PB.Cmd("base_update", { id = ID, cfg = Cfg() }) end end):SetIcon("icon16/accept.png")
		Btn(Buttons, "Join this faction (fight alongside it)", function() local ID = Selected(List) if ID then PB.Cmd("base_join", { id = ID }) end end):SetIcon("icon16/group_add.png")
		Btn(Buttons, "Leave my faction", function() PB.Cmd("base_join", { id = "" }) end)
		Btn(Buttons, "Teleport to base", function() local ID = Selected(List) if ID then PB.Cmd("base_goto", { id = ID }) end end)

		local Danger = Right:Add("DPanel")
		Danger:Dock(TOP)
		Danger:SetTall(60)
		Danger:SetPaintBackground(false)
		Btn(Danger, "Despawn this base's vehicles", function() local ID = Selected(List) if ID then PB.Cmd("base_clear_units", { id = ID }) end end)
		Btn(Danger, "Delete base", function()
			local ID = Selected(List)
			if ID then Derma_Query(LT("Delete this base and its vehicles?"), "PB", LT("Delete"), function() PB.Cmd("base_remove", { id = ID }) end, LT("Cancel")) end
		end):SetIcon("icon16/delete.png")

		local Shown
		local function Fill(B, S)
			Shown = B.ID
			Name:SetValue(B.Name or "")
			Mixer:SetColor(ColorFromVec(B.Color))
			Alliance:SetValue(B.Alliance or 0)
			Diff:SetValue(B.Difficulty or 3)
			AutoDiff:SetChecked(B.AutoDiff ~= false)
			Diff:SetEnabled(B.AutoDiff == false)
			MaxU:SetValue(B.MaxUnits or 6)
			Excl:SetValue(B.Exclusion or 2500)
			Income:SetValue(B.Income or 1)
			Active:SetChecked(B.Active)
			Persist:SetChecked(B.Persistent)
			local Kinds = { [""] = 1, combine = 2, rebels = 3, police = 4 }
			InfBox:ChooseOptionID(Kinds[B.Infantry or ""] or 1)
			local Allowed = {}
			for _, ID in ipairs(B.Roster or {}) do Allowed[ID] = true end
			Roster:Clear()
			for _, Veh in ipairs(S.Vehicles or {}) do
				local Line = Roster:AddLine(Veh.Name, Veh.Type or "?", Veh.Price)
				Line.PB_Key = Veh.ID
				if Allowed[Veh.ID] then Line:SetSelected(true) end
			end
			ErrorL:SetText(B.LastError and ("Last spawn error: " .. B.LastError) or "")
		end

		List.OnRowSelected = function(_, _, Line)
			if PB.MenuState then Fill(Line.PB_Row, PB.MenuState) end
		end

		Panels.Bases = function(S)
			Refill(List, S.Bases or {}, function(B) return B.ID end, function(B)
				local Mark = (S.MyFaction == B.ID) and " (you)" or ""
				local Diffs = PB.Difficulty[B.Difficulty or 3]
				return { (B.Name or "?") .. Mark, (B.Units or 0) .. "/" .. (B.MaxUnits or 0), B.Points or 0, B.ZonesHeld or 0,
					Diffs and Diffs.Name or "?", (B.Stats and B.Stats.Kills or 0) .. "/" .. (B.Stats and B.Stats.Lost or 0) }
			end)
			if not Shown and S.Bases and S.Bases[1] then
				List:SelectFirstItem()
			elseif Shown and not FindRow(S.Bases, "ID", Shown) then
				Shown = nil
			end
			for _, C in ipairs({ Name, Mixer, Alliance, AutoDiff, MaxU, Excl, Income, Active, Persist, Buttons, Danger }) do C:SetEnabled(S.CanEdit == true) end
			Diff:SetEnabled(S.CanEdit == true and not AutoDiff:GetChecked())
			Spawn:SetEnabled(S.CanEdit)
			ColorL:SetText(Shown and "Faction color" or "Faction color (select a base)")
		end
	end

	-- Vehicles tab ----------------------------------------------------------------------------
	do
		local P = vgui.Create("DPanel", Sheet)
		P:DockPadding(6, 6, 6, 6)
		Sheet:AddSheet("Vehicles", P, "icon16/car.png")

		local Help = Label(P, "The library is ACF-3's bundled public vehicles (data_static/acf_public_dupes), typed with ACF's own metadata (MBT, LT, IFV, SPG, AA, Transport). Aircraft are listed but disabled. Test Spawn measures live cost, mass, gun and power. You can still add extra AIO dupes from data/.")
		Help:SetWrap(true)
		Help:SetTall(34)

		local List = P:Add("DListView")
		List:Dock(FILL)
		List:SetMultiSelect(false)
		List:AddColumn(LT("Name"))
		List:AddColumn(LT("Type")):SetFixedWidth(80)
		List:AddColumn(LT("Mobility")):SetFixedWidth(60)
		List:AddColumn(LT("Pack / author")):SetFixedWidth(150)
		List:AddColumn(LT("Price")):SetFixedWidth(50)
		List:AddColumn(LT("ACF cost")):SetFixedWidth(60)
		List:AddColumn(LT("Mass t")):SetFixedWidth(55)
		List:AddColumn(LT("Gun mm")):SetFixedWidth(55)
		List:AddColumn(LT("kW/t")):SetFixedWidth(45)
		List:AddColumn(LT("Crew")):SetFixedWidth(40)
		List:AddColumn(LT("Status")):SetFixedWidth(190)

		local Bar = P:Add("DPanel")
		Bar:Dock(BOTTOM)
		Bar:SetTall(60)
		Bar:DockMargin(0, 6, 0, 0)
		Bar:SetPaintBackground(false)

		local Row1 = Bar:Add("DPanel") Row1:Dock(TOP) Row1:SetTall(28) Row1:SetPaintBackground(false)
		local Row2 = Bar:Add("DPanel") Row2:Dock(TOP) Row2:SetTall(28) Row2:DockMargin(0, 4, 0, 0) Row2:SetPaintBackground(false)

		local function RowBtn(Row, Text, Fn, W)
			local B = Row:Add("DButton")
			B:SetText(Text)
			B:Dock(LEFT)
			B:SetWide(W or 130)
			B:DockMargin(0, 0, 4, 0)
			B.DoClick = Fn
			return B
		end

		RowBtn(Row1, "Reload ACF vehicles", function() PB.Cmd("veh_reseed", {}) end):SetIcon("icon16/arrow_refresh.png")
		RowBtn(Row1, "Add extra dupe file...", function() PB.Cmd("veh_files", {}) end):SetIcon("icon16/add.png")
		RowBtn(Row1, "Test spawn + profile", function() local ID = Selected(List) if ID then PB.Cmd("veh_test", { id = ID }) end end):SetIcon("icon16/wrench.png")
		RowBtn(Row1, "Enable / disable", function()
			local ID = Selected(List)
			local Row = ID and FindRow(PB.MenuState.Vehicles, "ID", ID)
			if Row then PB.Cmd("veh_update", { id = ID, enabled = not Row.Enabled }) end
		end)
		RowBtn(Row1, "Retry (clear error)", function() local ID = Selected(List) if ID then PB.Cmd("veh_update", { id = ID, clearError = true }) end end)
		RowBtn(Row1, "Remove / disable", function() local ID = Selected(List) if ID then PB.Cmd("veh_remove", { id = ID }) end end):SetIcon("icon16/delete.png")

		local RoleBox = Row2:Add("DComboBox")
		RoleBox:Dock(LEFT)
		RoleBox:SetWide(170)
		RoleBox:DockMargin(0, 0, 4, 0)
		RoleBox:SetValue("Override type...")
		RoleBox:AddChoice(LT("ACF metadata type (default)"), "auto")
		for _, T in ipairs(PB.TypeOrder) do RoleBox:AddChoice(T .. " - " .. PB.Types[T].Label, T) end
		RoleBox.OnSelect = function(_, _, _, Role)
			local ID = Selected(List)
			if ID then PB.Cmd("veh_update", { id = ID, role = Role }) end
		end

		local Cost = Row2:Add("DNumberWang")
		Cost:Dock(LEFT)
		Cost:SetWide(70)
		Cost:SetMinMax(0, 5000)
		Cost:DockMargin(0, 0, 4, 0)
		RowBtn(Row2, "Set price (0 = auto)", function() local ID = Selected(List) if ID then PB.Cmd("veh_update", { id = ID, cost = Cost:GetValue() }) end end, 140)
		RowBtn(Row2, "Rename...", function()
			local ID = Selected(List)
			if ID then Derma_StringRequest("PB", "New name", "", function(T) PB.Cmd("veh_update", { id = ID, name = T }) end) end
		end, 90)

		Panels.Vehicles = function(S)
			Refill(List, S.Vehicles or {}, function(V) return V.ID end, function(V)
				local Type = (V.Type or "?") .. ((V.Role and V.Role ~= "auto") and " (override)" or "")
				local Status = V.Error and (V.Error) or (V.Enabled and (V.Profiled and "ready" or "ready - not profiled yet") or "disabled")
				local Pack = V.Bundled and ((V.Pack or "?") .. (V.Author and (" / " .. V.Author) or "")) or "custom file"
				return { V.Name or V.ID, Type, V.Mobility or "-", Pack, V.Price or "", V.Cost and math.Round(V.Cost) or "-", V.Mass and math.Round(V.Mass / 1000, 1) or "-",
					V.Caliber and math.Round(V.Caliber) or "-", V.PW and math.Round(V.PW, 1) or "-", V.Crew or "-", Status }
			end)
			Bar:SetEnabled(S.CanEdit)
		end

		Menu.OnFiles = function(_, Files)
			local F = vgui.Create("DFrame")
			F:SetTitle(LT("Add vehicle - server dupe files"))
			F:SetSize(520, 460)
			F:Center()
			F:MakePopup()
			local Search = F:Add("DTextEntry")
			Search:Dock(TOP)
			Search:SetPlaceholderText("Filter...")
			local FL = F:Add("DListView")
			FL:Dock(FILL)
			FL:AddColumn(LT("File"))
			local function Fill()
				FL:Clear()
				local Q = string.lower(Search:GetValue())
				for _, Path in ipairs(Files) do
					if Q == "" or string.find(string.lower(Path), Q, 1, true) then FL:AddLine(Path) end
				end
			end
			Search.OnChange = Fill
			Fill()
			local Add = F:Add("DButton")
			Add:Dock(BOTTOM)
			Add:SetTall(28)
			Add:SetText(LT("Add selected to library"))
			Add.DoClick = function()
				local _, Line = FL:GetSelectedLine()
				if Line then PB.Cmd("veh_add", { path = Line:GetColumnText(1) }) F:Close() end
			end
			FL.DoDoubleClick = function(_, _, Line) PB.Cmd("veh_add", { path = Line:GetColumnText(1) }) F:Close() end
		end
	end

	-- Zones tab -------------------------------------------------------------------------------
	do
		local P = vgui.Create("DPanel", Sheet)
		P:DockPadding(6, 6, 6, 6)
		Sheet:AddSheet("Zones", P, "icon16/flag_blue.png")

		local List = P:Add("DListView")
		List:Dock(FILL)
		List:SetMultiSelect(false)
		List:AddColumn(LT("Zone"))
		List:AddColumn(LT("Owner"))
		List:AddColumn(LT("Progress")):SetFixedWidth(70)
		List:AddColumn(LT("Radius")):SetFixedWidth(60)
		List:AddColumn(LT("Type")):SetFixedWidth(80)

		local Side = P:Add("DPanel")
		Side:Dock(RIGHT)
		Side:SetWide(240)
		Side:DockMargin(8, 0, 0, 0)
		Side:SetPaintBackground(false)

		local ZName = Side:Add("DTextEntry")
		Label(Side, "New zone name (blank = auto)"):MoveToBefore(ZName)
		ZName:Dock(TOP)
		local Radius = Slider(Side, "Radius", 150, 4000)
		Radius:SetValue(GetConVar("pb_zone_radius") and GetConVar("pb_zone_radius"):GetFloat() or 650)
		Btn(Side, "Add zone where I'm aiming", function() PB.Cmd("zone_add", { name = ZName:GetValue(), radius = Radius:GetValue() }) end):SetIcon("icon16/flag_green.png")
		Btn(Side, "Apply radius to selected", function() local E = Selected(List) if E then PB.Cmd("zone_update", { ent = E, radius = Radius:GetValue() }) end end)
		Btn(Side, "Keep selected (make manual/persistent)", function() local E = Selected(List) if E then PB.Cmd("zone_update", { ent = E, manual = true }) end end)
		Btn(Side, "Remove selected", function() local E = Selected(List) if E then PB.Cmd("zone_remove", { ent = E }) end end):SetIcon("icon16/delete.png")
		Btn(Side, "Regenerate auto zones", function() PB.Cmd("zone_regen", {}) end):SetIcon("icon16/arrow_refresh.png")
		Btn(Side, "Clear auto zones", function() PB.Cmd("zone_clear_auto", {}) end)

		Panels.Zones = function(S)
			Refill(List, S.Zones or {}, function(Z) return Z.Ent end, function(Z)
				return { Z.Name, Z.Owner, math.Round((Z.Progress or 0) * 100) .. "%", math.Round(Z.Radius or 0), Z.Manual and "manual" or "auto" }
			end)
			Side:SetEnabled(S.CanEdit)
		end
	end

	-- Settings tab ----------------------------------------------------------------------------
	do
		local P = vgui.Create("DScrollPanel", Sheet)
		P:DockPadding(8, 8, 8, 8)
		Sheet:AddSheet("Settings", P, "icon16/cog.png")

		local Controls = {}
		local function CV(Name, Text, Min, Max, Dec)
			local CVar = GetConVar("pb_" .. Name)
			local S = Slider(P, Text, Min, Max, Dec)
			S:SetValue(CVar and CVar:GetFloat() or Min)
			S.OnValueChanged = function(_, Val)
				timer.Create("PB_CV_" .. Name, 0.4, 1, function() PB.Cmd("cvar", { name = Name, value = math.Round(Val, Dec or 0) }) end)
			end
			Controls[#Controls + 1] = S
		end
		local function CB(Name, Text)
			local CVar = GetConVar("pb_" .. Name)
			local C = Check(P, Text)
			C:SetChecked(CVar and CVar:GetBool())
			C.OnChange = function(_, Val) PB.Cmd("cvar", { name = Name, value = Val and 1 or 0 }) end
			Controls[#Controls + 1] = C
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

		Label(P, "Client")
		local Hud = Check(P, "Show zone & vehicle HUD markers")
		Hud:SetConVar("pb_hud")
		local HudU = Check(P, "Show vehicle markers")
		HudU:SetConVar("pb_hud_units")
		Check(P, "Label each vehicle's tactic (overwatch, hull-down, staging...)"):SetConVar("pb_hud_tactics")
		Check(P, "Colour-blind safe faction colours on the HUD"):SetConVar("pb_hud_colorblind")
		Slider(P, "HUD size (text and markers)", 0.75, 2, 2):SetConVar("pb_hud_scale")
		Check(P, "Show the scoreboard"):SetConVar("pb_hud_scores")
		Check(P, "Show the kill feed"):SetConVar("pb_hud_feed")
		Check(P, "Show zone rings on the ground"):SetConVar("pb_hud_rings")
		Check(P, "Hear and see distant battles"):SetConVar("pb_ambience")
		Check(P, "Radio stinger when your side takes or loses a zone"):SetConVar("pb_stingers")
		Check(P, "Hear your side's radio (contact, unit down, displacing)"):SetConVar("pb_radio")

		Label(P, "Your vehicle")
		Btn(P, "Give the vehicle I'm aiming at to my side's AI", function() RunConsoleCommand("pb_ai_insert") end)
		Btn(P, "Take back my vehicles from the AI", function() RunConsoleCommand("pb_ai_recall") end)
		Btn(P, "Call (or dismiss) an infantry escort", function() RunConsoleCommand("pb_request_escort") end)
		Btn(P, "Ping the zone I'm aiming at as our objective", function() RunConsoleCommand("pb_ping") end)

		Label(P, "Maintenance")
		local M1 = Btn(P, "Save layout for this map now", function() PB.Cmd("save", {}) end)
		local M2 = Btn(P, "Rebuild navigation graph", function() PB.Cmd("nav_rebuild", {}) end)
		local M3 = Btn(P, "Despawn ALL PB vehicles", function() RunConsoleCommand("pb_clear_units") end)
		Controls[#Controls + 1] = M1
		Controls[#Controls + 1] = M2
		Controls[#Controls + 1] = M3

		Panels.Settings = function(S)
			for _, C in ipairs(Controls) do C:SetEnabled(S.CanEdit) end
		end
	end

	-- Status tab ------------------------------------------------------------------------------
	do
		local P = vgui.Create("DPanel", Sheet)
		P:DockPadding(10, 10, 10, 10)
		Sheet:AddSheet("Status", P, "icon16/chart_bar.png")
		local Text = P:Add("RichText")
		Text:Dock(FILL)

		Panels.Status = function(S)
			Text:SetText(LT(""))
			local function Line(Str, Col)
				Text:InsertColorChange(Col and Col.r or 30, Col and Col.g or 30, Col and Col.b or 30, 255)
				Text:AppendText(Str .. "\n")
			end
			Line("Dependencies: ACF " .. (S.HasACF and "OK" or "MISSING") .. ", Advanced Duplicator 2 " .. (S.HasAD2 and "OK" or "MISSING"),
				(S.HasACF and S.HasAD2) and nil or Color(190, 40, 30))
			Line("Infantry weapons: " .. (S.HasSweps and "ACF weapon pack" or "built-in HL2 RPG fallback (the ACF weapon pack is not installed)"))
			Line(string.format("Navigation: %s, %d nodes%s", S.Nav.Source or "?", S.Nav.Count or 0, S.Nav.Ready and "" or " (building...)"))
			Line(string.format("AI cost: %.3f ms/tick average, %.3f ms peak", S.Perf.Avg or 0, S.Perf.Peak or 0))
			Line(string.format("Live vehicles: %d, infantry: %d in %d squads, paste queue: %d", S.UnitCount or 0, S.NPCs or 0, S.Squads or 0, S.Perf.Queue or 0))
			for _, A in ipairs(S.MyAggro or {}) do Line(string.format("%s treats you as an enemy for %ds more", A.Name, A.Left), Color(190, 60, 40)) end
			Line(string.format("Bases: %d, zones: %d, library vehicles: %d", #(S.Bases or {}), #(S.Zones or {}), #(S.Vehicles or {})))
			if not S.CanEdit then Line("You are viewing read-only (admin required to edit).", Color(150, 90, 20)) end
		end
	end

	function Menu:OnState(S)
		-- One broken panel must not blank the rest of the menu.
		for Name, Fn in pairs(Panels) do
			local Ok, Err = pcall(Fn, S)
			if not Ok then ErrorNoHalt("[PB] menu panel " .. Name .. ": " .. tostring(Err) .. "\n") end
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

hook.Add("OnPlayerChat", "PB_MenuChat", function(Ply, Text)
	if Ply == LocalPlayer() and (Text == "!pb" or Text == "/pb") then
		Open()
		return true
	end
end, nil, "Open the PB menu.")

list.Set("DesktopWindows", "PBMenu", {
	title = "PB Menu",
	icon = "icon64/tool.png",
	init = function(Icon, Window)
		Window:Remove()
		Open()
	end,
})

hook.Add("PopulateToolMenu", "PB_Menu", function()
	spawnmenu.AddToolMenuOption("Utilities", "PB NPC Bases", "PB_Menu", "PB Menu", "", "", function(Panel)
		Panel:Help("Persistent ACF NPC bases.")
		Panel:Button("Open PB Menu", "pb_menu")
		Panel:CheckBox("Show HUD markers", "pb_hud")
	end)
end)
