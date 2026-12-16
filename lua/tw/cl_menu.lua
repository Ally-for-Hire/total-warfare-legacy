-- TW Command: the TW menu. An instrument-panel frame (cl_style.lua) with a navigation rail of the areas the
-- cl_menu_<area>.lua files register (cl_menu_kit.lua K.Area), in order:
--   Command      the war on one screen: start or join with one button, alerts with a fix each, the sides, your vehicle
--   Forces       bases: identity, doctrine, production, roster
--   Factions     the faction builder
--   Garage       the vehicle library
--   War map      the war from above, territory and regions on it (cl_warmap.lua)
--   World        the chronicle, the battlefield memory, the director's world and your view of it
--   Settings     every setting, generated from the registry (cl_menu_spec.lua), with a search
--   Systems      health and cost read-outs
-- Opened from the context menu (hold C: the TW Command icon; right-click a TW base to open it there), the
-- console (tw_menu [area]) or Spawnmenu > Utilities > TW. Nothing behind the Command area is ever required.
local K = TW.MenuKit
local LT, UI, C, Px, FindRow, ColorFromVec = K.LT, K.UI, K.C, K.Px, K.FindRow, K.ColorFromVec

local Menu -- the open frame, if any

-- A reload of this file loses the old `Menu` (a new local), so the frame it made could no longer be reached by the X
-- button's twin, the Escape hook or tw_menu: it stayed on screen under the next frame or the pause menu.
-- Every frame an earlier copy of this file made is removed when the file loads.
local function RemoveOldFrames()
	for _, panel in ipairs(vgui.GetWorldPanel():GetChildren()) do
		if panel.Info and panel.Info.Chips and panel.OnState and panel.Show then
			panel:Remove()
		end
	end
end
RemoveOldFrames()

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

-- Frame ------------------------------------------------------------------------------------------------------------

local ALIAS = { tuning = "settings" } -- the area the old name now lives in

-- The areas the cl_menu_<area>.lua files registered (cl_menu_kit.lua K.Area), in rail order.
local function Areas()
	local list = {}
	for _, area in pairs(TW.MenuAreas or {}) do list[#list + 1] = area end
	table.sort(list, function(a, b) return a.Order < b.Order end)
	return list
end

local function Open(area, focus)
	area = ALIAS[area] or area
	if IsValid(Menu) then
		Menu:MakePopup()
		if area then Menu:Show(area, focus) end
		return
	end

	-- A window over the game: header (who you are and how your side stands), the areas grouped on the left, the page.
	Menu = vgui.Create("DFrame")
	Menu:SetSkin("TWLux")
	Menu:SetTitle("")
	Menu:ShowCloseButton(false)
	Menu:SetSizable(false)
	Menu:SetSize(math.min(ScrW() - Px(40), Px(1320)), math.min(ScrH() - Px(40), Px(840)))
	Menu:DockPadding(0, 0, 0, 0)
	Menu:Center()
	Menu:MakePopup()
	Menu:SetAlpha(0)
	Menu:AlphaTo(255, 0.16, 0)
	local info = { Alerts = 0, Edit = false, SideName = nil, SideCol = C.Faint, Chips = {} }
	Menu.Info = info
	local mark = Material("tw/menu.png", "smooth mips")

	Menu.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Panel)
		UI.Grime(width, height)
		UI.Outline(0, 0, width, height, C.Line)
		return true
	end

	-- Header. Mouse passes through, so the window drags by it.
	local header = Menu:Add("DPanel")
	header:Dock(TOP)
	header:SetTall(Px(72))
	header:SetMouseInputEnabled(false)
	header.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Void)
		UI.Grime(width, height)
		UI.Rect(0, height - 1, width, 1, C.Line)
		UI.Rivets(width, height, Px(6))
		local x, mid = Px(20), height / 2
		surface.SetMaterial(mark)
		surface.SetDrawColor(255, 255, 255, 255)
		surface.DrawTexturedRect(x, mid - Px(20), Px(40), Px(40))
		x = x + Px(58)
		UI.Rect(x, mid - Px(18), Px(4), Px(36), info.SideCol)
		UI.Text(UI.Upper(info.SideName and LT("Fighting for") or LT("On no side")), "TWUI.Caps", x + Px(14), mid - Px(11), C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		local nameW = UI.Text(info.SideName or LT("Watching"), "TWUI.H1", x + Px(14), mid + Px(9), C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		x = x + Px(14) + math.max(nameW, Px(110)) + Px(30)
		if info.Career then
			UI.Text(info.Career, "TWUI.Caps", x, mid - Px(9), C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			UI.Rect(x, mid + Px(6), Px(150), Px(4), C.Line)
			UI.Rect(x, mid + Px(6), Px(150) * (info.CareerFill or 0), Px(4), C.Accent)
		end
		local chipX = width - Px(70)
		for i = #info.Chips, 1, -1 do
			local chip = info.Chips[i]
			local valueWidth = UI.Text(chip[2], "TWUI.H1", chipX, mid + Px(9), chip[3] or C.Bright, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			UI.Text(chip[1], "TWUI.Caps", chipX, mid - Px(13), C.Faint, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
			chipX = chipX - math.max(valueWidth, Px(60)) - Px(30)
		end
		return true
	end
	-- Performance: the one smoothness setting, always under the header. Low, Medium or High; what it does is written beside it.
	local levels = { { LT("Low"), LT("1-2 battles at once") }, { LT("Medium"), LT("2-4 battles at once") }, { LT("High"), LT("4-6 battles at once") } }
	local perfBar = Menu:Add("DPanel")
	perfBar:Dock(TOP)
	perfBar:SetTall(Px(46))
	perfBar.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Raised)
		UI.Rect(0, height - 1, width, 1, C.Line)
		UI.Text(UI.Upper(LT("Performance")), "TWUI.Caps", Px(20), height / 2, C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		local cv = GetConVar("tw_performance")
		local now = cv and cv:GetInt() or 2
		local level = levels[math.Clamp(now, 1, 3)]
		UI.Text(level[2] .. LT("  ·  same actions, same speed at every level"), "TWUI.Small", Px(20) + Px(130) + 3 * Px(96) + Px(18), height / 2, C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		return true
	end
	for i, level in ipairs(levels) do
		local button = perfBar:Add("DButton")
		button:SetText("")
		button:SetPos(Px(20) + Px(130) + (i - 1) * Px(96), Px(7))
		button:SetSize(Px(92), Px(32))
		button.Paint = function(panel, width, height)
			local cv = GetConVar("tw_performance")
			local on = (cv and cv:GetInt() or 2) == i
			UI.Rect(0, 0, width, height, on and C.Accent or (panel.Hovered and C.Hover or C.Void))
			UI.Outline(0, 0, width, height, on and C.Accent or C.Line)
			UI.Text(UI.Upper(level[1]), "TWUI.Caps", width / 2, height / 2, on and C.Void or C.Bright, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
			return true
		end
		button.DoClick = function()
			if info.Edit then TW.Cmd("cvar", { name = "performance", value = i }) end
		end
	end

	local close = Menu:Add("DButton")
	close:SetText("")
	close:SetSize(Px(40), Px(40))
	close.Paint = function(panel, width, height)
		local tint = panel.Hovered and C.Red or C.Dim
		if panel.Hovered then UI.RectA(0, 0, width, height, C.Red, 30) end
		surface.SetDrawColor(tint.r, tint.g, tint.b, 255)
		local center, arm = width / 2, Px(7)
		surface.DrawLine(center - arm, center - arm, center + arm, center + arm)
		surface.DrawLine(center + arm, center - arm, center - arm, center + arm)
		return true
	end
	Menu.CloseButton = close
	close.DoClick = function() Menu:Close() end

	-- Footer: alerts or all clear on the left, map and access on the right.
	local footer = Menu:Add("DPanel")
	footer:Dock(BOTTOM)
	footer:SetTall(Px(30))
	footer:SetMouseInputEnabled(false)
	local mapName = UI.Upper(game and game.GetMap and game.GetMap() or "")
	footer.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Void)
		UI.Grime(width, height)
		UI.Rect(0, 0, width, 1, C.Line)
		local alertColor = info.Alerts > 0 and C.Warn or C.Good
		draw.RoundedBox(Px(4), Px(20), height / 2 - Px(4), Px(8), Px(8), alertColor)
		UI.Text(info.AlertText or "", "TWUI.Caps", Px(36), height / 2, alertColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		UI.Text(mapName .. "   ·   " .. (info.AccessText or ""), "TWUI.Caps", width - Px(20), height / 2, info.Edit and C.Faint or C.Warn, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER)
		return true
	end

	-- Navigation: the areas under their group headings.
	local rail = Menu:Add("DPanel")
	rail:Dock(LEFT)
	rail:SetWide(Px(200))
	rail:DockPadding(0, Px(10), 0, 0)
	rail.Paint = function(_, width, height)
		UI.Rect(0, 0, width, height, C.Void)
		UI.Grime(width, height)
		UI.Rect(width - 1, 0, 1, height, C.Line)
		return true
	end

	local content = Menu:Add("DPanel")
	content:Dock(FILL)
	content:DockPadding(Px(24), Px(20), Px(24), Px(16))
	content:SetPaintBackground(false)

	-- updates[key]: the area's own state handler. Only the area on screen follows the state stream (Update); an area
	-- is brought up to date when it is shown.
	local updates, pages, navs, lastGroup = {}, {}, {}, nil
	local function updateArea(key, state)
		local handler = updates[key]
		if not (handler and next(state)) then return end
		local succeeded, err = pcall(handler, state) -- one broken area must not blank the rest of the menu
		if not succeeded then ErrorNoHalt("[TW] menu area " .. key .. ": " .. tostring(err) .. "\n") end
	end
	for i, entry in ipairs(Areas()) do
		local key = entry.Key
		local page = content:Add("DPanel")
		page:Dock(FILL)
		page:SetPaintBackground(false)
		page:SetVisible(false)
		pages[key] = page
		local own = {}
		entry.Build(page, own, Menu)
		updates[key] = select(2, next(own))
		if entry.Group ~= lastGroup then
			lastGroup = entry.Group
			local heading = rail:Add("DPanel")
			heading:Dock(TOP)
			heading:SetTall(Px(34))
			heading.Paint = function(_, _, height) UI.Text(UI.Upper(LT(entry.Group)), "TWUI.Caps", Px(24), height - Px(8), C.Faint, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM) return true end
		end
		local nav = rail:Add("TWUI_NavItem")
		nav:Setup(LT(entry.Label))
		nav:Dock(TOP)
		nav.DoClick = function() Menu:Show(key) end
		navs[key] = nav
	end

	function Menu:Show(key, focus)
		key = ALIAS[key] or key
		local page = pages[key] or pages.orders or pages.command
		for areaKey, areaPage in pairs(pages) do
			local isShown = areaPage == page
			if isShown and not areaPage:IsVisible() then
				areaPage:SetAlpha(0)
				areaPage:AlphaTo(255, 0.14, 0)
			end
			areaPage:SetVisible(isShown)
			navs[areaKey].Sel = isShown
		end
		self.Area = pages[key] and key or (pages.orders and "orders" or "command")
		updateArea(self.Area, TW.MenuState)
		if focus ~= nil and page.Focus then page.Focus(focus) end
	end

	function Menu:PerformLayout(width)
		close:SetPos(width - Px(54), Px(16))
	end

	function Menu:OnState(state)
		updateArea(self.Area, state)
		local alertCount = #(state.Problems or {})
		info.Alerts, info.Edit = alertCount, state.CanEdit == true
		info.AlertText = UI.Upper(alertCount == 1 and LT("1 alert on the War page") or alertCount > 1 and LT("%d alerts on the War page", alertCount) or LT("All systems go"))
		info.AccessText = UI.Upper(info.Edit and LT("Admin access") or LT("Read-only: admin required to edit"))
		local myBase = state.MyFaction and state.MyFaction ~= "" and FindRow(state.Bases, "ID", state.MyFaction)
		info.SideName = myBase and (myBase.Name or "?") or nil
		info.SideCol = myBase and ColorFromVec(myBase.Color) or C.Faint
		-- The player's career (sv_campaign.lua: NW2 TW_Title, TW_Score, TW_NextAt).
		local lp = LocalPlayer()
		local title = IsValid(lp) and lp:GetNW2String("TW_Title", "") or ""
		local score, nextAt = IsValid(lp) and lp:GetNW2Int("TW_Score", 0) or 0, IsValid(lp) and lp:GetNW2Int("TW_NextAt", 0) or 0
		info.Career = title ~= "" and UI.Upper(nextAt > 0 and LT("%s  %d / %d", title, score, nextAt) or title) or nil
		info.CareerFill = nextAt > 0 and score / nextAt or 1
		local assault = TW.Territory and TW.Territory.AssaultName and TW.Territory.AssaultName()
		info.Chips = { -- your side's standing; the server tick lives on the Systems page
			{ UI.Upper(LT("Supply")), myBase and tostring(math.floor(tonumber(myBase.Points) or 0)) or "-" },
			{ UI.Upper(LT("Regions")), myBase and ((myBase.RegionsHeld or 0) .. " / " .. #(state.Regions or {})) or tostring(#(state.Regions or {})) },
			{ UI.Upper(LT("Front")), assault and assault ~= "" and LT("Assault on %s", assault) or LT("Quiet"), assault and assault ~= "" and C.Warn or C.Dim },
		}
		if navs.command then navs.command.Badge = alertCount end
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
	Menu:Show(area or "orders", focus)
	if next(TW.MenuState) then Menu:OnState(TW.MenuState) end
end
TW.OpenMenu = Open

concommand.Add("tw_menu", function(_, _, args) Open(args and args[1]) end, nil,
	"Open TW Command (optional area: command, forces, factions, garage, battlefield, world, settings, systems).")

-- Escape closes the TW menu (players expect it) instead of opening the game's pause menu under it, where the frame lost
-- its mouse focus and stayed on screen (live playtest).
hook.Add("OnPauseMenuShow", "TW_MenuEscape", function()
	if IsValid(Menu) and Menu:IsVisible() then Menu:Close() return false end
end)

-- The game offers no OnPauseMenuShow on this build (the hook never ran on Escape), and the frame's X did
-- not receive the click (the cursor read as over another panel). So the menu is closed from here: Escape (the game UI
-- appearing while the frame is open) and a left click inside the X button's rectangle, both without relying on hover.
local UIWas, ClickWas = false, false
hook.Add("Think", "TW_MenuClose", function()
	local ui = gui.IsGameUIVisible()
	local down = input.IsMouseDown(MOUSE_LEFT)
	if IsValid(Menu) then
		-- Opened from the console, the game takes the mouse back when the console closes (cursor recentred, clicks went to
		-- the weapon): the open frame asks for it again.
		if not vgui.CursorVisible() and not ui then Menu:MakePopup() end
		if ui and not UIWas then
			gui.HideGameUI()
			Menu:Close()
		elseif down and not ClickWas and IsValid(Menu.CloseButton) then
			local button = Menu.CloseButton
			local bx, by = button:LocalToScreen(0, 0)
			local mx, my = gui.MouseX(), gui.MouseY()
			if mx >= bx and mx < bx + button:GetWide() and my >= by and my < by + button:GetTall() then Menu:Close() end
		end
	end
	UIWas, ClickWas = ui, down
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
