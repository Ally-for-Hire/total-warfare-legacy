-- PB style kit (client). One look for every PB screen: the palette (PB.UI.C), the fonts (PBUI.*), a Derma skin
-- ("PBLux") that repaints the stock controls PB uses, and PB's own widgets: section card, setting row, toggle switch,
-- telemetry readout, accent button, navigation tab and page heading. Invariants: drawing uses surface/draw primitives,
-- the cached fonts and the one gradient material loaded here, never per-frame tables or materials; PB.UI.C colours
-- are never mutated.
PB.UI = PB.UI or {}
local UI = PB.UI

local C = {
	Void = Color(7, 9, 12, 250), Panel = Color(14, 17, 22, 255), Raised = Color(22, 26, 33, 255), Hover = Color(31, 37, 47, 255),
	Line = Color(40, 47, 59, 255), Text = Color(232, 236, 242, 255), Bright = Color(255, 255, 255, 255), Dim = Color(146, 156, 172, 255),
	Faint = Color(86, 95, 110, 255), Accent = Color(0, 208, 255, 255), Red = Color(255, 64, 48, 255), Good = Color(52, 228, 146, 255),
	Warn = Color(255, 178, 48, 255), Bad = Color(255, 78, 66, 255), Ink = Color(3, 12, 18, 255),
}
UI.C = C

local LEFT_A, CENTER_A = TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER

UI.S = 1
local function Px(value) return math.floor(value * UI.S + 0.5) end
UI.Px = Px

local FONTS = { -- name, face, size at 1080p, weight
	{ "Title", "Roboto Condensed", 38, 700 }, { "H1", "Roboto Condensed", 24, 700 }, { "Big", "Roboto Condensed", 21, 700 },
	{ "Body", "Roboto", 16, 500 }, { "Small", "Roboto", 14, 400 }, { "Caps", "Roboto Condensed", 13, 700 },
	{ "Num", "Roboto Condensed", 32, 700 }, { "Button", "Roboto Condensed", 16, 700 },
}
--- Creates the PBUI.* fonts for the current screen height (scale 0.85 .. 1.6 of 1080p).
function UI.Fonts()
	local scale = ScrH() / 1080
	UI.S = scale < 0.85 and 0.85 or (scale > 1.6 and 1.6 or scale)
	for _, font in ipairs(FONTS) do
		surface.CreateFont("PBUI." .. font[1], { font = font[2], size = Px(font[3]), weight = font[4], antialias = true, extended = true })
	end
end
UI.Fonts()
hook.Add("OnScreenSizeChanged", "PB_UIFonts", UI.Fonts)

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

function UI.Text(text, font, x, y, color, alignX, alignY) return draw.SimpleText(text, font, x, y, color, alignX or LEFT_A, alignY or TEXT_ALIGN_TOP) end

--- Moves Cur toward Target at Speed per second (frame-rate independent enough for UI motion).
function UI.Ease(cur, target, speed)
	local step = FrameTime() * (speed or 12)
	return cur + (target - cur) * (step > 1 and 1 or step)
end

function UI.Upper(text) return string.upper(tostring(text or "")) end

-- Skin: the stock controls in PB's look ------------------------------------------------------------------------------

local base = derma.GetDefaultSkin and derma.GetDefaultSkin() or {}
local baseCol = base.Colours or {}
local SKIN = setmetatable({ PrintName = "PB Lux", Author = "PB", DermaVersion = 1 }, { __index = base })
local function Group(name, overrides) return setmetatable(overrides, { __index = baseCol[name] }) end
SKIN.Colours = setmetatable({
	Button = Group("Button", { Normal = C.Text, Hover = C.Bright, Down = C.Accent, Disabled = C.Faint }),
	Label = Group("Label", { Default = C.Text, Bright = C.Bright, Dark = C.Text, Highlight = C.Accent }),
	Window = Group("Window", { TitleActive = C.Text, TitleInactive = C.Dim }),
	TooltipText = C.Text,
}, { __index = baseCol })
SKIN.colTextEntryText, SKIN.colTextEntryTextHighlight = C.Text, Color(0, 208, 255, 90)
SKIN.colTextEntryTextCursor, SKIN.colTextEntryTextPlaceholder = C.Accent, C.Faint
SKIN.colNumSliderNotch = C.Line

function SKIN:PaintFrame(panel, w, h)
	UI.Rect(0, 0, w, h, C.Void)
	UI.Carbon(w, h)
	UI.Brackets(0, 0, w, h, Px(14), C.Accent)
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
function SKIN:PaintTextEntry(panel, w, h)
	if not panel.m_bBackground then return end
	UI.Rect(0, 0, w, h, C.Void)
	UI.Outline(0, 0, w, h, panel:HasFocus() and C.Accent or C.Line)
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
derma.DefineSkin("PBLux", "PB's menus", SKIN)

-- Widgets ------------------------------------------------------------------------------------------------------------

--- Accent button. Kind: "primary" (filled, the one action that matters), "ghost" (default) or "danger".
local BTN = {}
function BTN:Init()
	self:SetFont("PBUI.Button")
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
		UI.RectA(0, 0, w, h, C.Bright, 70 * glow)
		UI.RectA(w - Px(18), 0, Px(4), h, C.Ink, on and 90 or 0)
		UI.RectA(w - Px(10), 0, Px(4), h, C.Ink, on and 90 or 0)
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
vgui.Register("PBUI_Button", BTN, "DButton")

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
vgui.Register("PBUI_Toggle", TOG, "DButton")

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
	UI.Text(self.Title, "PBUI.Caps", Px(16), Px(13), accent)
	if self.Note then UI.Text(self.Note, "PBUI.Small", w - Px(16), Px(12), C.Faint, TEXT_ALIGN_RIGHT) end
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
vgui.Register("PBUI_Card", CARD, "DPanel")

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
			UI.Text(title, "PBUI.Body", Px(8), Px(6), C.Text)
			UI.Text(hint, "PBUI.Small", Px(8), Px(26), C.Faint)
		else
			UI.Text(title, "PBUI.Body", Px(8), h / 2, C.Text, LEFT_A, TEXT_ALIGN_CENTER)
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
	UI.Brackets(0, 0, w, h, Px(8), C.Line)
	UI.Text(self.Label, "PBUI.Caps", Px(12), Px(10), C.Dim)
	local valueWidth = UI.Text(self.Value, "PBUI.Num", Px(12), Px(24), C.Text)
	UI.Text(self.Unit, "PBUI.Small", Px(18) + valueWidth, Px(40), C.Faint)
	if self.Frac then
		local fraction = self.Frac < 0 and 0 or (self.Frac > 1 and 1 or self.Frac)
		self.Anim = UI.Ease(self.Anim, fraction, 8)
		UI.Rect(Px(12), h - Px(12), w - Px(24), Px(3), C.Line)
		UI.Rect(Px(12), h - Px(12), (w - Px(24)) * self.Anim, Px(3), self.Col)
	end
	return true
end
vgui.Register("PBUI_Stat", STAT, "DPanel")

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
	UI.Text(self.Idx, "PBUI.Caps", Px(18), h / 2, self.Sel and C.Accent or C.Faint, LEFT_A, TEXT_ALIGN_CENTER)
	UI.Text(self.Name, "PBUI.Big", Px(46), h / 2, self.Sel and C.Bright or C.Dim, LEFT_A, TEXT_ALIGN_CENTER)
	if self.Badge > 0 then
		local radius = Px(10)
		draw.RoundedBox(radius, w - Px(16) - radius * 2, h / 2 - radius, radius * 2, radius * 2, C.Red)
		UI.Text(tostring(self.Badge), "PBUI.Caps", w - Px(16) - radius, h / 2, C.Bright, CENTER_A, TEXT_ALIGN_CENTER)
	end
	return true
end
vgui.Register("PBUI_Nav", NAV, "DButton")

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
	UI.Text(self.Kicker, "PBUI.Caps", 0, Px(4), C.Accent)
	UI.Text(self.Title, "PBUI.Title", 0, Px(18), C.Bright)
	UI.Text(self.Sub, "PBUI.Small", 0, Px(62), C.Dim)
	return true
end
vgui.Register("PBUI_Head", HEAD, "DPanel")

--- A scroll panel with PB's thin scrollbar.
function UI.Scroll(parent)
	local scroll = parent:Add("DScrollPanel")
	scroll:Dock(FILL)
	local bar = scroll:GetVBar()
	bar:SetHideButtons(true)
	bar:SetWide(Px(8))
	return scroll
end
