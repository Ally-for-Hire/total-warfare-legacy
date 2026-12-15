-- TW Command area, Orders: everything a player can do in the war, one card each, each running the same console command
-- a player could bind. Fire support closes the window into aiming: a ring follows the aim, left click calls it there
-- (tw_strike <kind> x y z), right click cancels. Beside: your career and your side's record.
-- Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Card, FindRow, ColorFromVec = K.LT, K.UI, K.C, K.Px, K.Card, K.FindRow, K.ColorFromVec

local Aiming -- { Kind, Name, Radius } while the player picks where a strike lands

hook.Add("PlayerBindPress", "TW_AimStrike", function(_, bind, pressed)
	if not (Aiming and pressed) then return end
	if bind:find("+attack2", 1, true) then Aiming = nil return true end
	if bind:find("+attack", 1, true) then
		local tr = LocalPlayer():GetEyeTrace()
		if tr.Hit then RunConsoleCommand("tw_strike", Aiming.Kind, tostring(math.floor(tr.HitPos.x)), tostring(math.floor(tr.HitPos.y)), tostring(math.floor(tr.HitPos.z))) end
		Aiming = nil
		return true
	end
end)

hook.Add("PostDrawTranslucentRenderables", "TW_AimStrike", function(_, skybox, skybox3D)
	if not Aiming or skybox or skybox3D then return end
	local tr = LocalPlayer():GetEyeTrace()
	if not tr.Hit then return end
	cam.Start3D2D(tr.HitPos + Vector(0, 0, 4), Angle(0, 0, 0), 1)
		surface.DrawCircle(0, 0, Aiming.Radius, 220, 80, 60, 255)
		surface.DrawCircle(0, 0, Aiming.Radius * 0.5, 220, 80, 60, 120)
		surface.DrawCircle(0, 0, 24, 255, 255, 255, 220)
	cam.End3D2D()
end)

hook.Add("HUDPaint", "TW_AimStrike", function()
	if not Aiming then return end
	local text = LT("Left click: call the %s here      Right click: cancel", Aiming.Name)
	surface.SetFont("TWUI.Big")
	local w = surface.GetTextSize(text)
	local x, y = (ScrW() - w) / 2, ScrH() * 0.72
	UI.RectA(x - Px(18), y - Px(10), w + Px(36), Px(44), C.Void, 225)
	UI.Rect(x - Px(18), y - Px(10), Px(4), Px(44), C.Red)
	UI.Text(text, "TWUI.Big", x, y + Px(12), C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end)

-- The orders, in groups. Run: a console command (with no arguments) or a function. Cost: supply, shown in brass.
local GROUPS = {
	{ "Fire support", "Paid from your side's supply, fired by your side's own guns", {
		{ "Artillery barrage", "Up to 4 gun vehicles shell the spot you click.", Aim = { Kind = "he", Name = "barrage", Radius = 600 }, Cost = 120 },
		{ "Smoke screen", "Smoke launchers blind every sight line through it for 35 s.", Aim = { Kind = "smoke", Name = "smoke screen", Radius = 700 }, Cost = 40 },
	} },
	{ "Call for help", nil, {
		{ "Armour wingman", "A vehicle of your side drives with you. Again to dismiss.", Run = "tw_request_armor" },
		{ "Infantry escort", "The nearest free squad follows you and rides your vehicle.", Run = "tw_request_escort" },
		{ "Spot target", "Mark what you look at; its kill by anyone pays you an assist.", Run = "tw_spot" },
	} },
	{ "In the field", nil, {
		{ "Push a region", "Your general weighs the regions players ping.", Run = "tw_ping" },
		{ "Lay a mine", "Buried where you aim.", Run = "tw_mine" },
		{ "Satchel charge", "On the enemy vehicle you touch.", Run = "tw_satchel" },
	} },
	{ "Your vehicles", nil, {
		{ "Hand vehicle to AI", "Your side's AI drives and fights the vehicle you aim at.", Run = "tw_ai_insert" },
		{ "Take vehicles back", "Recall everything you handed over.", Run = "tw_ai_recall" },
		{ "Enlist my design", "Your side's bases build copies of your vehicle.", Run = "tw_enlist" },
	} },
}

local function OrderCard(parent, order, frame, ctx)
	local card = parent:Add("DButton")
	card:SetText("")
	card:SetSize(Px(250), Px(96))
	card.Paint = function(panel, w, h)
		local on = ctx.OnSide
		UI.Rect(0, 0, w, h, (panel.Hovered and on) and C.Hover or C.Raised)
		UI.Outline(0, 0, w, h, (panel.Hovered and on) and C.Accent or C.Line)
		UI.Text(LT(order[1]), "TWUI.Big", Px(14), Px(10), on and C.Bright or C.Faint)
		if order.Cost then UI.Text(tostring(order.Cost), "TWUI.Big", w - Px(12), Px(10), on and C.Accent or C.Faint, TEXT_ALIGN_RIGHT) end
		local words, line, y = string.Explode(" ", LT(order[2])), "", Px(40)
		surface.SetFont("TWUI.Small")
		for _, word in ipairs(words) do -- two lines of wrapped description
			local try = line == "" and word or (line .. " " .. word)
			if surface.GetTextSize(try) > w - Px(28) and line ~= "" then
				UI.Text(line, "TWUI.Small", Px(14), y, C.Dim)
				line, y = word, y + Px(18)
			else
				line = try
			end
		end
		UI.Text(line, "TWUI.Small", Px(14), y, C.Dim)
		return true
	end
	card.DoClick = function()
		if not ctx.OnSide then return end
		if order.Aim then
			Aiming = order.Aim
			if IsValid(frame) then frame:Close() end
		elseif order.Run then
			RunConsoleCommand(order.Run)
		end
	end
	return card
end

local function BuildOrders(page, panels, frame)
	local head = page:Add("TWUI_Head")
	head:Set(LT("Orders"), LT("What you can do"), "")
	local fill, side = K.Split(page, RIGHT, 300)
	local scroll = UI.Scroll(fill)
	local ctx = { OnSide = false }
	for _, group in ipairs(GROUPS) do
		local label = scroll:Add("DPanel")
		label:Dock(TOP)
		label:SetTall(Px(30))
		label:DockMargin(0, Px(6), 0, 0)
		label.Paint = function(_, w, h)
			UI.Text(UI.Upper(LT(group[1])), "TWUI.Caps", 0, h - Px(8), C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_BOTTOM)
			if group[2] then UI.Text(LT(group[2]), "TWUI.Small", w, h - Px(8), C.Faint, TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM) end
			return true
		end
		local grid = scroll:Add("DIconLayout")
		grid:Dock(TOP)
		grid:SetSpaceX(Px(10))
		grid:SetSpaceY(Px(10))
		grid:DockMargin(0, Px(6), 0, Px(8))
		for _, order in ipairs(group[3]) do OrderCard(grid, order, frame, ctx) end
	end

	local right = UI.Scroll(side)
	local sideCard = Card(right, "Your side")
	local sideText = sideCard:Add("DLabel")
	sideText:Dock(TOP)
	sideText:SetFont("TWUI.Body")
	sideText:SetTextColor(C.Dim)
	sideText:SetWrap(true)
	sideText:SetAutoStretchVertical(true)
	local join = K.Btn(sideCard, "", function(button) if button.Action then button.Action() end end, "primary")
	join:Dock(TOP)
	join:DockMargin(0, Px(10), 0, 0)
	local record = Card(right, "Best soldiers and contracts")
	local recordText = record:Add("DLabel")
	recordText:Dock(TOP)
	recordText:SetFont("TWUI.Small")
	recordText:SetTextColor(C.Dim)
	recordText:SetWrap(true)
	recordText:SetAutoStretchVertical(true)

	panels.Orders = function(state)
		local mine = state.MyFaction ~= "" and state.MyFaction or nil
		local myBase = mine and FindRow(state.Bases or {}, "ID", mine)
		ctx.OnSide = myBase ~= nil
		head:Set(LT("Orders"), myBase and LT("Orders for %s", myBase.Name or "?") or LT("Join a side to give orders"),
			myBase and LT("Supply %d. Fire support is paid from it; everything else is free.", math.floor(tonumber(myBase.Points) or 0))
				or LT("Every order below works once you fight for a side."))
		sideCard:SetAccent(myBase and ColorFromVec(myBase.Color) or nil)
		if myBase then
			sideText:SetText(LT("%s: %d vehicles of %d, %d regions held, %d kills, %d lost.", myBase.Name or "?", myBase.Units or 0, myBase.CapNow or 0,
				myBase.RegionsHeld or 0, myBase.Stats and myBase.Stats.Kills or 0, myBase.Stats and myBase.Stats.Lost or 0))
			join:SetText(UI.Upper(LT("Leave %s", myBase.Name or "?")))
			join.Action = function() TW.Cmd("base_join", { id = "" }) end
		else
			sideText:SetText(LT("You are watching. Join the side that needs help, or pick one on the Bases page."))
			join:SetText(UI.Upper(LT("Fight for the side that needs help")))
			join.Action = function() TW.Cmd("base_join", { id = "auto" }) end
		end
		local campaign, lines = state.Campaign, {}
		for _, p in ipairs(campaign and campaign.Players or {}) do lines[#lines + 1] = LT("%s %s: %d vehicles, %d soldiers", LT(p.Title), p.Name, p.VK, p.SK) end
		for _, c in ipairs(campaign and campaign.Contracts or {}) do lines[#lines + 1] = LT("Day %d: %s took out a %s for %s (+%d)", c.Day, c.By, c.Target, c.Side, c.Reward) end
		recordText:SetText(#lines > 0 and table.concat(lines, "\n") or LT("Nobody has a record yet this campaign."))
	end
end

K.Area(1, "orders", "Orders", BuildOrders, "Play")
