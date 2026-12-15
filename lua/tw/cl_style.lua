-- TW style kit (client). One look for every TW screen: the palette (TW.UI.C), the fonts (TWUI.*), a Derma skin
-- ("TWLux") that repaints the stock controls TW uses, and TW's own widgets: section card, setting row, toggle switch,
-- telemetry readout, accent button, navigation tab and page heading. Invariants: drawing uses surface/draw primitives,
-- the cached fonts and the one gradient material loaded here, never per-frame tables or materials; TW.UI.C colours
-- are never mutated.
TW.UI = TW.UI or {}
local UI = TW.UI

-- Projected palette (the HUD's, cl_holo.lua): dark glass panels, cold white text, the projector's light as the one
-- accent for the thing to act on, amber for warning, red only for loss and danger. Fills are opaque (a translucent spawn
-- menu behind would wash them grey).
local C = {
	Void = Color(7, 12, 16, 246), Panel = Color(10, 17, 22, 255), Raised = Color(15, 25, 32, 255), Hover = Color(22, 38, 48, 255),
	Line = Color(40, 72, 88, 255), Text = Color(205, 228, 240, 255), Bright = Color(235, 248, 255, 255), Dim = Color(130, 165, 182, 255),
	Faint = Color(112, 144, 160, 255), Accent = Color(110, 205, 245, 255), Red = Color(230, 80, 70, 255), Good = Color(110, 215, 160, 255),
	Warn = Color(255, 176, 72, 255), Bad = Color(236, 88, 76, 255), Ink = Color(6, 12, 16, 255),
}
UI.C = C

local LEFT_A, CENTER_A = TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER

UI.S = 1
local function Px(value) return math.floor(value * UI.S + 0.5) end
UI.Px = Px

-- Roboto and Roboto Condensed ship with GMod (garrysmod/resource/fonts), so every platform draws the same face.
local FONTS = { -- name, face, size at 1080p, weight
	{ "Title", "Roboto Condensed", 36, 300 }, { "H1", "Roboto Condensed", 24, 400 }, { "Big", "Roboto Condensed", 20, 400 },
	{ "Body", "Roboto", 16, 400 }, { "Small", "Roboto", 14, 400 }, { "Caps", "Roboto Condensed", 14, 600 },
	{ "Num", "Roboto Condensed", 30, 300 }, { "Button", "Roboto Condensed", 16, 600 },
}
--- Creates the TWUI.* fonts for the current screen height (scale 0.85 .. 1.6 of 1080p).
function UI.Fonts()
	local scale = ScrH() / 1080
	UI.S = scale < 0.85 and 0.85 or (scale > 1.6 and 1.6 or scale)
	for _, font in ipairs(FONTS) do
		surface.CreateFont("TWUI." .. font[1], { font = font[2], size = Px(font[3]), weight = font[4], antialias = true, extended = true })
	end
end
UI.Fonts()
hook.Add("OnScreenSizeChanged", "TW_UIFonts", UI.Fonts)

-- Drawing ------------------------------------------------------------------------------------------------------------

local GRAD = Material("vgui/gradient-l") -- opaque on the left, clear on the right

function UI.Rect(x, y, w, h, color) surface.SetDrawColor(color.r, color.g, color.b, color.a) surface.DrawRect(x, y, w, h) end
function UI.RectA(x, y, w, h, color, alpha) surface.SetDrawColor(color.r, color.g, color.b, alpha) surface.DrawRect(x, y, w, h) end
function UI.Outline(x, y, w, h, color) surface.SetDrawColor(color.r, color.g, color.b, color.a) surface.DrawOutlinedRect(x, y, w, h) end

--- The four corners of a box, arms L long: the instrument-frame look.
function UI.Brackets(x, y, w, h, arm, color)
	surface.SetDrawColor(color.r, color.g, color.b, color.a)
	surface.DrawRect(x, y, arm, 1) surface.DrawRect(x, y, 1, arm)
	surface.DrawRect(x + w - arm, y, arm, 1) surface.DrawRect(x + w - 1, y, 1, arm)
	surface.DrawRect(x, y + h - 1, arm, 1) surface.DrawRect(x, y + h - arm, 1, arm)
	surface.DrawRect(x + w - arm, y + h - 1, arm, 1) surface.DrawRect(x + w - 1, y + h - arm, 1, arm)
end

--- Colour C at alpha A, fading out to the right.
function UI.Glow(x, y, w, h, color, alpha)
	surface.SetMaterial(GRAD)
	surface.SetDrawColor(color.r, color.g, color.b, alpha)
	surface.DrawTexturedRect(x, y, w, h)
end

--- Faint diagonal weave over a backdrop.
function UI.Carbon(w, h, alpha)
	surface.SetDrawColor(255, 255, 255, alpha or 3)
	for i = -h, w, Px(7) do surface.DrawLine(i, h, i + h, 0) end
end

-- The projected finish: faint scanlines over a backdrop and a soft fall of light from its top edge, so a panel reads as
-- projected glass. Light ticks: a short line of projector light at each corner of a frame.
local SHADE = Material("vgui/gradient-d")
function UI.Grime(w, h)
	surface.SetDrawColor(C.Accent.r, C.Accent.g, C.Accent.b, 5)
	for line = 0, h, Px(3) do surface.DrawRect(0, line, w, 1) end
	surface.SetMaterial(SHADE)
	surface.SetDrawColor(C.Accent.r, C.Accent.g, C.Accent.b, 10)
	surface.DrawTexturedRect(0, 0, w, h * 0.35)
end

--- A tick of projector light inset INSET from each corner of a W x H frame.
function UI.Rivets(w, h, inset)
	local arm = Px(8)
	surface.SetDrawColor(C.Accent.r, C.Accent.g, C.Accent.b, 160)
	for _, x in ipairs({ inset, w - inset - arm }) do
		for _, y in ipairs({ inset, h - inset - 1 }) do surface.DrawRect(x, y, arm, 1) end
	end
end

function UI.Text(text, font, x, y, color, alignX, alignY) return draw.SimpleText(text, font, x, y, color, alignX or LEFT_A, alignY or TEXT_ALIGN_TOP) end

--- Moves Cur toward Target at Speed per second (frame-rate independent enough for UI motion).
function UI.Ease(cur, target, speed)
	local step = FrameTime() * (speed or 12)
	return cur + (target - cur) * (step > 1 and 1 or step)
end

--- Text cut to fit MaxW pixels in Font, with an ellipsis when cut (a stat line never runs under a button).
function UI.Fit(text, font, maxW)
	text = tostring(text or "")
	surface.SetFont(font)
	if surface.GetTextSize(text) <= maxW then return text end
	local lo, hi = 0, #text
	while lo < hi do
		local mid = math.ceil((lo + hi) / 2)
		if surface.GetTextSize(text:sub(1, mid) .. "...") <= maxW then lo = mid else hi = mid - 1 end
	end
	return text:sub(1, lo) .. "..."
end

function UI.Upper(text) return string.upper(tostring(text or "")) end

-- Skin: the stock controls in TW's look ------------------------------------------------------------------------------

local base = derma.GetDefaultSkin and derma.GetDefaultSkin() or {}
local baseCol = base.Colours or {}
local SKIN = setmetatable({ PrintName = "TW Lux", Author = "TW", DermaVersion = 1 }, { __index = base })
local function Group(name, overrides) return setmetatable(overrides, { __index = baseCol[name] }) end
SKIN.Colours = setmetatable({
	Button = Group("Button", { Normal = C.Text, Hover = C.Bright, Down = C.Accent, Disabled = C.Faint }),
	Label = Group("Label", { Default = C.Text, Bright = C.Bright, Dark = C.Text, Highlight = C.Accent }),
	Window = Group("Window", { TitleActive = C.Text, TitleInactive = C.Dim }),
	TooltipText = C.Text,
}, { __index = baseCol })
SKIN.colTextEntryText, SKIN.colTextEntryTextHighlight = C.Text, Color(110, 205, 245, 90)
SKIN.colTextEntryTextCursor, SKIN.colTextEntryTextPlaceholder = C.Accent, C.Faint
SKIN.colNumSliderNotch = C.Line

function SKIN:PaintFrame(panel, w, h)
	UI.Rect(0, 0, w, h, C.Void)
	UI.Outline(0, 0, w, h, C.Line)
	UI.Rect(0, 0, w, Px(2), C.Accent)
end
function SKIN:PaintWindowCloseButton(panel, w, h)
	local color = panel.Hovered and C.Red or C.Dim
	surface.SetDrawColor(color.r, color.g, color.b, 255)
	surface.DrawLine(w / 2 - 5, h / 2 - 5, w / 2 + 5, h / 2 + 5)
	surface.DrawLine(w / 2 + 5, h / 2 - 5, w / 2 - 5, h / 2 + 5)
end
function SKIN:PaintWindowMaximizeButton() end
function SKIN:PaintWindowMinimizeButton() end

function SKIN:PaintButton(panel, w, h)
	if not panel.m_bBackground then return end
	local on = panel.Depressed or panel:IsSelected() or panel:GetToggle()
	UI.Rect(0, 0, w, h, (on or panel.Hovered) and C.Hover or C.Raised)
	UI.Outline(0, 0, w, h, (on or panel.Hovered) and C.Accent or C.Line)
end
-- A skin's PaintTextEntry draws the typed text, selection and cursor too (DrawTextEntryText), and the placeholder while
-- the box is empty; drawing only the box leaves typing invisible.
function SKIN:PaintTextEntry(panel, w, h)
	if panel.m_bBackground then
		UI.Rect(0, 0, w, h, C.Void)
		UI.Outline(0, 0, w, h, panel:HasFocus() and C.Accent or C.Line)
	end
	local placeholder = panel.GetPlaceholderText and panel:GetPlaceholderText()
	if placeholder and placeholder ~= "" and panel:GetText() == "" and not panel:HasFocus() then
		local old = panel:GetText()
		panel:SetText(placeholder:sub(1, 1) == "#" and language.GetPhrase(placeholder:sub(2)) or placeholder)
		panel:DrawTextEntryText(C.Faint, C.Accent, C.Text)
		panel:SetText(old)
		return
	end
	panel:DrawTextEntryText(C.Text, C.Accent, C.Bright)
end
function SKIN:PaintComboBox(panel, w, h)
	UI.Rect(0, 0, w, h, panel.Hovered and C.Hover or C.Raised)
	UI.Outline(0, 0, w, h, (panel.Hovered or panel:IsMenuOpen()) and C.Accent or C.Line)
end
function SKIN:PaintComboDownArrow(panel, w, h)
	local color, midY = panel.ComboBox and panel.ComboBox.Hovered and C.Accent or C.Dim, h / 2
	surface.SetDrawColor(color.r, color.g, color.b, 255)
	surface.DrawLine(w / 2 - 4, midY - 2, w / 2, midY + 2)
	surface.DrawLine(w / 2, midY + 2, w / 2 + 4, midY - 2)
end
function SKIN:PaintCheckBox(panel, w, h)
	UI.Rect(0, 0, w, h, C.Void)
	UI.Outline(0, 0, w, h, panel:GetChecked() and C.Accent or C.Line)
	if panel:GetChecked() then UI.Rect(3, 3, w - 6, h - 6, panel:IsEnabled() and C.Accent or C.Faint) end
end
function SKIN:PaintListView(panel, w, h)
	if not panel.m_bBackground then return end
	UI.Rect(0, 0, w, h, C.Void)
	UI.Outline(0, 0, w, h, C.Line)
end
function SKIN:PaintListViewLine(panel, w, h)
	if panel:IsSelected() then
		UI.Glow(0, 0, w, h, C.Accent, 60)
		UI.Rect(0, 0, Px(3), h, C.Accent)
	elseif panel.Hovered then
		UI.Rect(0, 0, w, h, C.Hover)
	elseif panel.m_bAlt then
		UI.RectA(0, 0, w, h, C.Raised, 120)
	end
end
function SKIN:PaintVScrollBar(panel, w, h) UI.Rect(0, 0, w, h, C.Void) end
function SKIN:PaintScrollBarGrip(panel, w, h) UI.Rect(Px(2), 0, w - Px(4), h, (panel.Depressed or panel.Hovered) and C.Accent or C.Line) end
function SKIN:PaintButtonUp() end
function SKIN:PaintButtonDown() end
function SKIN:PaintNumSlider(panel, w, h)
	local x0, midY = Px(8), math.floor(h / 2)
	local len = w - Px(16)
	UI.Rect(x0, midY - 1, len, 2, C.Line)
	UI.Rect(x0, midY - 1, len * (panel:GetSlideX() or 0), 2, panel:IsEnabled() and C.Accent or C.Faint)
end
function SKIN:PaintSliderKnob(panel, w, h)
	local color = not panel:IsEnabled() and C.Faint or ((panel.Hovered or panel.Depressed) and C.Bright or C.Accent)
	UI.Rect(w / 2 - Px(3), 1, Px(6), h - 2, color)
end
function SKIN:PaintMenu(panel, w, h)
	UI.Rect(0, 0, w, h, C.Panel)
	UI.Outline(0, 0, w, h, C.Line)
end
function SKIN:PaintMenuOption(panel, w, h)
	if panel.m_bBackground and (panel.Hovered or panel.Highlight) then
		UI.Rect(0, 0, w, h, C.Hover)
		UI.Rect(0, 0, Px(3), h, C.Accent)
	end
end
function SKIN:PaintTooltip(panel, w, h)
	UI.Rect(0, 0, w, h, C.Panel)
	UI.Outline(0, 0, w, h, C.Accent)
end
derma.DefineSkin("TWLux", "TW's menus", SKIN)

-- Widgets ------------------------------------------------------------------------------------------------------------

--- Accent button. Kind: "primary" (filled, the one action that matters), "ghost" (default) or "danger".
local BTN = {}
function BTN:Init()
	self:SetFont("TWUI.Button")
	self:SetTall(Px(34))
	self.Kind, self.Glow = "ghost", 0
end
function BTN:SetKind(kind) self.Kind = kind return self end
function BTN:UpdateColours()
	if not self:IsEnabled() then return self:SetTextStyleColor(C.Faint) end
	if self.Kind == "primary" then return self:SetTextStyleColor(C.Ink) end
	if self.Kind == "danger" then return self:SetTextStyleColor(self.Hovered and C.Bright or C.Bad) end
	return self:SetTextStyleColor(self.Hovered and C.Bright or C.Text)
end
function BTN:Paint(w, h)
	local on = self:IsEnabled()
	self.Glow = UI.Ease(self.Glow, (on and self.Hovered) and 1 or 0, 14)
	local glow = self.Glow
	if self.Kind == "primary" then
		UI.Rect(0, 0, w, h, on and C.Accent or C.Line)
		UI.RectA(0, 0, w, h, C.Bright, 45 * glow)
	elseif self.Kind == "danger" then
		UI.RectA(0, 0, w, h, C.Bad, 18 + 50 * glow)
		UI.Outline(0, 0, w, h, on and C.Bad or C.Line)
	else
		UI.Rect(0, 0, w, h, C.Raised)
		UI.RectA(0, 0, w, h, C.Accent, 26 * glow)
		UI.Outline(0, 0, w, h, C.Line)
		UI.Rect(0, h - 2, w * glow, 2, C.Accent)
	end
	if self.Depressed then UI.RectA(0, 0, w, h, C.Ink, 70) end
end
vgui.Register("TWUI_Button", BTN, "DButton")

--- Toggle switch. SetChecked/GetChecked; OnChange(self, value) on a click; SetConVar(name) binds a client convar.
local TOG = {}
function TOG:Init()
	self:SetText("")
	self:SetSize(Px(48), Px(24))
	self.Value, self.Anim = false, 0
end
function TOG:SetChecked(value) self.Value = value == true self.Anim = self.Value and 1 or 0 end
function TOG:GetChecked() return self.Value end
function TOG:SetConVar(name)
	local convar = GetConVar(name)
	self:SetChecked(convar ~= nil and convar:GetBool())
	self.OnChange = function(_, value) RunConsoleCommand(name, value and "1" or "0") end
end
function TOG:DoClick()
	self.Value = not self.Value
	if self.OnChange then self:OnChange(self.Value) end
end
function TOG:Paint(w, h)
	self.Anim = UI.Ease(self.Anim, self.Value and 1 or 0, 16)
	local anim, on = self.Anim, self:IsEnabled()
	UI.Rect(0, 0, w, h, C.Void)
	UI.RectA(0, 0, w, h, on and C.Accent or C.Faint, 210 * anim)
	UI.Outline(0, 0, w, h, (anim > 0.5 and on) and C.Accent or C.Line)
	local knobSize = h - Px(8)
	UI.Rect(Px(4) + (w - knobSize - Px(8)) * anim, Px(4), knobSize, knobSize, anim > 0.5 and C.Ink or (on and C.Dim or C.Faint))
	return true
end
vgui.Register("TWUI_Toggle", TOG, "DButton")

--- Section card: caps title with an accent tick, an optional note on the right, and a body that grows to fit its
--- children (docked TOP). Set AutoTall = false for a card whose body is one FILL child.
local CARD = {}
function CARD:Init()
	self:DockPadding(Px(16), Px(42), Px(16), Px(14))
	self:Dock(TOP)
	self:DockMargin(0, 0, 0, Px(12))
	self.Title = ""
end
function CARD:SetTitle(title, note) self.Title, self.Note = UI.Upper(title), note return self end
function CARD:SetAccent(color) self.Accent = color return self end
function CARD:Paint(w, h)
	local accent = self.Accent or C.Accent
	UI.Rect(0, 0, w, h, C.Panel)
	UI.Outline(0, 0, w, h, C.Line)
	UI.Rect(0, Px(10), Px(3), Px(18), accent)
	UI.Text(self.Title, "TWUI.Caps", Px(16), Px(13), accent)
	if self.Note then UI.Text(self.Note, "TWUI.Small", w - Px(16), Px(12), C.Faint, TEXT_ALIGN_RIGHT) end
	UI.Rect(Px(16), Px(32), w - Px(32), 1, C.Line)
	return true
end
function CARD:PerformLayout(_, h)
	if self.AutoTall == false then return end
	local _, top, _, bottom = self:GetDockPadding()
	local need = top + bottom
	for _, child in ipairs(self:GetChildren()) do
		if child:IsVisible() then
			local _, marginTop, _, marginBottom = child:GetDockMargin()
			need = need + child:GetTall() + marginTop + marginBottom
		end
	end
	if h ~= need then self:SetTall(need) end
end
vgui.Register("TWUI_Card", CARD, "DPanel")

--- A labelled row in a card: Title (and a one-line Hint) on the left, Control docked right, Wide pixels wide.
function UI.Row(parent, title, hint, control, wide)
	local row = parent:Add("DPanel")
	local tall = Px(hint and 48 or 36)
	row:Dock(TOP)
	row:SetTall(tall)
	row:DockMargin(0, 0, 0, Px(2))
	row.Paint = function(me, w, h)
		if me:IsHovered() or me:IsChildHovered() then UI.Glow(0, 0, w, h, C.Accent, 14) end
		if hint then
			UI.Text(title, "TWUI.Body", Px(8), Px(6), C.Text)
			UI.Text(hint, "TWUI.Small", Px(8), Px(26), C.Faint)
		else
			UI.Text(title, "TWUI.Body", Px(8), h / 2, C.Text, LEFT_A, TEXT_ALIGN_CENTER)
		end
		return true
	end
	if control then
		control:SetParent(row)
		control:Dock(RIGHT)
		control:SetWide(wide or control:GetWide())
		local pad = math.max(0, math.floor((tall - (tonumber(control:GetTall()) or tall)) / 2))
		control:DockMargin(Px(10), pad, Px(6), pad)
	end
	return row
end

--- Telemetry readout: caps label, big value with a unit, and an optional bar (Frac 0..1) in colour Col.
local STAT = {}
function STAT:Init() self.Label, self.Value, self.Unit, self.Anim, self.Col = "", "-", "", 0, C.Accent end
function STAT:SetLabel(label) self.Label = UI.Upper(label) return self end
function STAT:Set(value, unit, frac, col) self.Value, self.Unit, self.Frac, self.Col = tostring(value), unit or "", frac, col or C.Accent end
function STAT:Paint(w, h)
	UI.Rect(0, 0, w, h, C.Panel)
	UI.Outline(0, 0, w, h, C.Line)
	UI.Text(self.Label, "TWUI.Caps", Px(12), Px(10), C.Dim)
	local valueWidth = UI.Text(self.Value, "TWUI.Num", Px(12), Px(24), C.Text)
	UI.Text(self.Unit, "TWUI.Small", Px(18) + valueWidth, Px(40), C.Faint)
	if self.Frac then
		local fraction = self.Frac < 0 and 0 or (self.Frac > 1 and 1 or self.Frac)
		self.Anim = UI.Ease(self.Anim, fraction, 8)
		UI.Rect(Px(12), h - Px(12), w - Px(24), Px(3), C.Line)
		UI.Rect(Px(12), h - Px(12), (w - Px(24)) * self.Anim, Px(3), self.Col)
	end
	return true
end
vgui.Register("TWUI_Stat", STAT, "DPanel")

--- Navigation tab: index number, caps name, selected bar and glow; Badge > 0 shows a red count.
local NAV = {}
function NAV:Init()
	self:SetText("")
	self:SetTall(Px(50))
	self.Idx, self.Name, self.Sel, self.A, self.Badge = "", "", false, 0, 0
end
function NAV:Setup(idx, name) self.Idx, self.Name = idx, UI.Upper(name) return self end
function NAV:Paint(w, h)
	self.A = UI.Ease(self.A, self.Sel and 1 or (self.Hovered and 0.4 or 0), 14)
	if self.A > 0.01 then UI.Glow(0, 0, w, h, C.Accent, 50 * self.A) end
	UI.Rect(0, Px(10), Px(3), h - Px(20), self.Sel and C.Accent or C.Line)
	UI.Text(self.Idx, "TWUI.Caps", Px(18), h / 2, self.Sel and C.Accent or C.Faint, LEFT_A, TEXT_ALIGN_CENTER)
	UI.Text(self.Name, "TWUI.Big", Px(46), h / 2, self.Sel and C.Bright or C.Dim, LEFT_A, TEXT_ALIGN_CENTER)
	if self.Badge > 0 then
		local radius = Px(10)
		draw.RoundedBox(radius, w - Px(16) - radius * 2, h / 2 - radius, radius * 2, radius * 2, C.Red)
		UI.Text(tostring(self.Badge), "TWUI.Caps", w - Px(16) - radius, h / 2, C.Bright, CENTER_A, TEXT_ALIGN_CENTER)
	end
	return true
end
vgui.Register("TWUI_Nav", NAV, "DButton")

--- Navigation item: the area's name, a brass bar and a fading wash when selected; Badge > 0 shows a red count.
local ITEM = {}
function ITEM:Init()
	self:SetText("")
	self:SetTall(Px(40))
	self.Name, self.Sel, self.A, self.Badge = "", false, 0, 0
end
function ITEM:Setup(name) self.Name = name return self end
function ITEM:Paint(w, h)
	self.A = UI.Ease(self.A, self.Sel and 1 or (self.Hovered and 0.35 or 0), 14)
	if self.A > 0.01 then UI.Glow(0, 0, w, h, C.Accent, 46 * self.A) end
	if self.Sel then UI.Rect(0, 0, Px(3), h, C.Accent) end
	UI.Text(self.Name, "TWUI.Big", Px(24), h / 2, self.Sel and C.Bright or (self.Hovered and C.Text or C.Dim), LEFT_A, TEXT_ALIGN_CENTER)
	if self.Badge > 0 then
		local radius = Px(9)
		draw.RoundedBox(radius, w - Px(18) - radius * 2, h / 2 - radius, radius * 2, radius * 2, C.Red)
		UI.Text(tostring(self.Badge), "TWUI.Caps", w - Px(18) - radius, h / 2, C.Bright, CENTER_A, TEXT_ALIGN_CENTER)
	end
	return true
end
vgui.Register("TWUI_NavItem", ITEM, "DButton")

--- Top tab: caps name, a brass underline that grows in when selected; Badge > 0 shows a red count beside the name.
local TAB = {}
function TAB:Init()
	self:SetText("")
	self.Name, self.Sel, self.A, self.Badge = "", false, 0, 0
end
function TAB:Setup(name)
	self.Name = UI.Upper(name)
	surface.SetFont("TWUI.Big")
	self:SetWide(surface.GetTextSize(self.Name) + Px(40))
	return self
end
function TAB:Paint(w, h)
	self.A = UI.Ease(self.A, self.Sel and 1 or (self.Hovered and 0.35 or 0), 14)
	local color = self.Sel and C.Bright or (self.Hovered and C.Text or C.Dim)
	local textW = UI.Text(self.Name, "TWUI.Big", w / 2, h / 2, color, CENTER_A, TEXT_ALIGN_CENTER)
	if self.A > 0.01 then
		local lineW = (w - Px(28)) * self.A
		UI.Rect((w - lineW) / 2, h - Px(3), lineW, Px(3), C.Accent)
	end
	if self.Badge > 0 then
		local radius = Px(8)
		draw.RoundedBox(radius, w / 2 + textW / 2 + Px(4), h / 2 - radius * 2, radius * 2, radius * 2, C.Red)
		UI.Text(tostring(self.Badge), "TWUI.Caps", w / 2 + textW / 2 + Px(4) + radius, h / 2 - radius, C.Bright, CENTER_A, TEXT_ALIGN_CENTER)
	end
	return true
end
vgui.Register("TWUI_Tab", TAB, "DButton")

--- Page heading: kicker (small caps, accent), title (large) and one line of explanation.
local HEAD = {}
function HEAD:Init()
	self:Dock(TOP)
	self:SetTall(Px(86))
	self:DockMargin(0, 0, 0, Px(10))
	self.Kicker, self.Title, self.Sub = "", "", ""
end
function HEAD:Set(kicker, title, sub) self.Kicker, self.Title, self.Sub = UI.Upper(kicker), UI.Upper(title), sub or "" return self end
function HEAD:Paint(w, h)
	UI.Text(self.Kicker, "TWUI.Caps", 0, Px(4), C.Accent)
	UI.Text(self.Title, "TWUI.Title", 0, Px(18), C.Bright)
	UI.Text(self.Sub, "TWUI.Small", 0, Px(62), C.Dim)
	return true
end
vgui.Register("TWUI_Head", HEAD, "DPanel")

--- A scroll panel with TW's thin scrollbar.
function UI.Scroll(parent)
	local scroll = parent:Add("DScrollPanel")
	scroll:Dock(FILL)
	local bar = scroll:GetVBar()
	bar:SetHideButtons(true)
	bar:SetWide(Px(8))
	return scroll
end
