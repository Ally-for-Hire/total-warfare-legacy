-- TW Command area, Bases: put an army of any faction anywhere. Pick a faction, press Place, and the window closes into
-- placing: a ring in the faction's colour follows your aim, left click places the base there (base_spawn with the
-- faction's Id), right click cancels. The bases on the map are listed beside, with join, adjust (cl_menu_adjust.lua:
-- strength, supply, vehicle limit, allies, pause), go to and remove.
-- Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, Btn, Card, Note, ColorFromVec = K.LT, K.UI, K.C, K.Px, K.Btn, K.Card, K.Note, K.ColorFromVec

local Placing -- { Id, Name, Col } while the player is choosing the spot

local function Col(c) return istable(c) and Color(tonumber(c.r) or 200, tonumber(c.g) or 200, tonumber(c.b) or 200) or C.Faint end

hook.Add("PlayerBindPress", "TW_PlaceBase", function(_, bind, pressed)
	if not (Placing and pressed) then return end
	if bind:find("+attack2", 1, true) then Placing = nil return true end
	if bind:find("+attack", 1, true) then
		TW.Cmd("base_spawn", { faction = Placing.Id })
		Placing = nil
		return true
	end
end)

hook.Add("PostDrawTranslucentRenderables", "TW_PlaceBase", function(_, skybox, skybox3D)
	if not Placing or skybox or skybox3D then return end
	local lp = LocalPlayer()
	if not IsValid(lp) then return end
	local tr = lp:GetEyeTrace()
	if not tr.Hit then return end
	local c = Placing.Col
	cam.Start3D2D(tr.HitPos + tr.HitNormal * 2, tr.HitNormal:Angle() + Angle(90, 0, 0), 1)
		surface.DrawCircle(0, 0, 160, c.r, c.g, c.b, 255)
		surface.DrawCircle(0, 0, 156, c.r, c.g, c.b, 160)
		surface.DrawCircle(0, 0, 40, 255, 255, 255, 200)
	cam.End3D2D()
	render.SetColorMaterial()
	render.DrawBeam(tr.HitPos, tr.HitPos + Vector(0, 0, 400), 6, 0, 1, Color(c.r, c.g, c.b, 120))
end)

hook.Add("HUDPaint", "TW_PlaceBase", function()
	if not Placing then return end
	local text = LT("Left click: place a %s base here      Right click: cancel", Placing.Name)
	surface.SetFont("TWUI.Big")
	local w = surface.GetTextSize(text)
	local x, y = (ScrW() - w) / 2, ScrH() * 0.72
	UI.RectA(x - Px(18), y - Px(10), w + Px(36), Px(44), C.Void, 225)
	UI.Rect(x - Px(18), y - Px(10), Px(4), Px(44), Placing.Col)
	UI.Text(text, "TWUI.Big", x, y + Px(12), C.Bright, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
end)

-- One faction to pick: colour band, name, look and doctrine, how many kinds of unit it fields.
local function FactionCard(parent, row, pick)
	local card = parent:Add("DButton")
	card:SetText("")
	card:SetSize(Px(232), Px(92))
	card.Row = row
	card.Paint = function(panel, w, h)
		local r = panel.Row
		local col, on = Col(r.Color), panel.Sel
		local ready = r.Ready ~= false
		UI.Rect(0, 0, w, h, (on or panel.Hovered) and C.Hover or C.Raised)
		UI.Glow(0, 0, w * 0.6, h, col, ready and (on and 46 or 22) or 8)
		UI.Rect(0, 0, Px(4), h, col)
		UI.Outline(0, 0, w, h, on and C.Accent or C.Line)
		UI.Text(UI.Fit(r.Name or "?", "TWUI.Big", w - Px(28)), "TWUI.Big", Px(16), Px(12), ready and C.Bright or C.Faint)
		UI.Text(UI.Upper((r.Look or "") .. "  ·  " .. (r.Doctrine or "standard")), "TWUI.Caps", Px(16), Px(42), C.Dim)
		UI.Text(ready and (#(r.Roster or {}) == 1 and LT("1 kind of unit") or LT("%d kinds of unit", #(r.Roster or {}))) or LT("Needs %s", tostring(r.Requires or "an addon")), "TWUI.Small", Px(16), Px(62), ready and C.Faint or C.Warn)
		return true
	end
	card.DoClick = function() if card.Row.Ready ~= false then pick(card) end end
	return card
end

local function BuildBases(page, panels, frame)
	page:Add("TWUI_Head"):Set(LT("Bases"), LT("Put an army anywhere"), LT("Pick a faction, press Place, then click the ground where its base goes."))
	local fill, side = K.Split(page, RIGHT, 340)

	local placeBar = fill:Add("DPanel")
	placeBar:Dock(BOTTOM)
	placeBar:SetTall(Px(56))
	placeBar:DockMargin(0, Px(12), 0, 0)
	placeBar:SetPaintBackground(false)
	local chosen
	local place = Btn(placeBar, "Pick a faction first", function()
		if not chosen then return end
		local r = chosen.Row
		Placing = { Id = r.Id, Name = r.Name or "?", Col = Col(r.Color) }
		if IsValid(frame) then frame:Close() end
	end, "primary")
	place:Dock(FILL)
	place:SetFont("TWUI.H1")
	place:SetEnabled(false)

	local scroll = UI.Scroll(fill)
	local grid = scroll:Add("DIconLayout")
	grid:Dock(TOP)
	grid:SetSpaceX(Px(10))
	grid:SetSpaceY(Px(10))

	local adjust
	adjust = K.BaseAdjust(fill, function()
		adjust:SetVisible(false)
		scroll:SetVisible(true)
		placeBar:SetVisible(true)
	end)
	local function Adjust(id)
		scroll:SetVisible(false)
		placeBar:SetVisible(false)
		adjust:Open(id)
		if TW.MenuState then adjust:Refresh(TW.MenuState) end
	end

	local list = UI.Scroll(side)
	local onMap = Card(list, "On the map")

	local factionSig, baseSig, cards = nil, nil, {}
	local function Pick(card)
		for _, other in ipairs(cards) do other.Sel = other == card end
		chosen = card
		place:SetText(UI.Upper(LT("Place a %s base", card.Row.Name or "?")))
		place:SetEnabled(true)
	end

	panels.Bases = function(state)
		local factions, bases, edit = state.Factions or {}, state.Bases or {}, state.CanEdit == true
		if adjust:IsVisible() then adjust:Refresh(state) end
		local sig = {}
		for _, f in ipairs(factions) do sig[#sig + 1] = tostring(f.Id) .. tostring(f.Ready) .. #(f.Roster or {}) end
		sig = table.concat(sig, ",")
		if sig ~= factionSig then
			factionSig = sig
			for _, card in ipairs(cards) do card:Remove() end
			cards = {}
			for _, f in ipairs(factions) do
				local card = FactionCard(grid, f, Pick)
				cards[#cards + 1] = card
				if chosen and chosen.Row.Id == f.Id then Pick(card) end
			end
			grid:Layout()
		end
		place:SetVisible(edit)
		if not edit and adjust:IsVisible() then adjust:SetVisible(false) scroll:SetVisible(true) placeBar:SetVisible(true) end

		sig = {}
		for _, b in ipairs(bases) do sig[#sig + 1] = tostring(b.ID) .. tostring(b.Name) end
		sig = table.concat(sig, ",") .. tostring(state.MyFaction) .. tostring(edit)
		if sig == baseSig then return end
		baseSig = sig
		for _, child in ipairs(onMap:GetChildren()) do child:Remove() end
		if #bases == 0 then Note(onMap, LT("No bases yet. Pick a faction and place one.")) end
		for _, b in ipairs(bases) do
			local row = onMap:Add("DPanel")
			row:Dock(TOP)
			row:SetTall(Px(74))
			row:DockMargin(0, 0, 0, Px(8))
			local col, mine = ColorFromVec(b.Color), state.MyFaction == b.ID
			row.Paint = function(_, w, h)
				UI.Rect(0, 0, w, h, C.Raised)
				UI.Rect(0, 0, Px(4), h, col)
				UI.Text(b.Name or "?", "TWUI.Big", Px(14), Px(8), C.Bright)
				if mine then UI.Text(UI.Upper(LT("Your side")), "TWUI.Caps", w - Px(10), Px(12), C.Accent, TEXT_ALIGN_RIGHT) end
				return true
			end
			local buttons = row:Add("DPanel")
			buttons:Dock(BOTTOM)
			buttons:SetTall(Px(28))
			buttons:DockMargin(Px(14), 0, Px(10), Px(8))
			buttons:SetPaintBackground(false)
			local defs = { { mine and "Leave" or "Join", function() TW.Cmd("base_join", { id = mine and "" or b.ID }) end } }
			if edit then
				defs[#defs + 1] = { "Adjust", function() Adjust(b.ID) end, "primary" }
				defs[#defs + 1] = { "Go to", function() TW.Cmd("base_goto", { id = b.ID }) end }
				defs[#defs + 1] = { "Remove", function()
					Derma_Query(LT("Remove %s and its army?", b.Name or "?"), "TW", LT("Remove"), function() TW.Cmd("base_remove", { id = b.ID }) end, LT("Keep it"))
				end, "danger" }
			end
			local made = {}
			for i, def in ipairs(defs) do
				local button = Btn(buttons, def[1], def[2], def[3])
				button:Dock(LEFT)
				button:DockMargin(i > 1 and Px(6) or 0, 0, 0, 0)
				made[i] = button
			end
			buttons.PerformLayout = function(_, width)
				local each = math.floor((width - Px(6) * (#made - 1)) / #made)
				for _, button in ipairs(made) do button:SetWide(each) end
			end
		end
		onMap:InvalidateLayout()
	end
end

K.Area(2, "bases", "Bases", BuildBases, "Play")
