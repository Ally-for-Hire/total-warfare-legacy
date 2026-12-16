-- TW Command's kit (client): the helpers every menu area builds with (buttons, cards, sliders, lists, splits), the
-- command channel to the server (TW.Cmd), the binding that keeps a control in step with its setting (TW.MenuSync), and
-- the area registry: each cl_menu_<area>.lua file calls K.Area once and the frame (cl_menu.lua) shows them in order.
local K = {}
TW.MenuKit = K
TW.MenuAreas = TW.MenuAreas or {} -- [key] = { Order, Key, Label, Build(page, panels, frame), Group }

TW.MenuState = TW.MenuState or {}
-- Every visible menu string goes through LT (translated by its English text; the helpers below do it for their labels).
local function LT(text, ...) return TW.LT and TW.LT(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end

--- Sends a command. Payloads over the server's limit are refused here rather than sent to be dropped.
function TW.Cmd(name, args)
	local data = util.Compress(util.TableToJSON(args or {}))
	if not data or #data > 8000 or #name > 24 then return false end
	net.Start(TW.Net.Cmd)
	net.WriteString(name)
	net.WriteUInt(#data, 16)
	net.WriteData(data, #data)
	net.SendToServer()
	return true
end

local UI = TW.UI
local C, Px = UI.C, UI.Px

local function Btn(parent, text, onClick, kind)
	local button = parent:Add("TWUI_Button")
	button:SetText(UI.Upper(LT(text)))
	button:SetKind(kind or "ghost")
	button.DoClick = onClick
	return button
end

--- Buttons side by side in one row, sharing its width. Defs: { { text, fn, kind }, ... }. Returns the row and buttons.
local function ButtonRow(parent, defs)
	local row = parent:Add("DPanel")
	row:Dock(TOP)
	row:SetTall(Px(36))
	row:DockMargin(0, Px(4), 0, Px(4))
	row:SetPaintBackground(false)
	local buttons = {}
	for i, def in ipairs(defs) do
		local button = Btn(row, def[1], def[2], def[3])
		button:Dock(LEFT)
		button:DockMargin(i > 1 and Px(8) or 0, 0, 0, 0)
		buttons[i] = button
	end
	row.PerformLayout = function(_, width)
		local count = 0
		for _, button in ipairs(buttons) do if button:IsVisible() then count = count + 1 end end
		if count == 0 then return end
		local eachWidth = math.floor((width - Px(8) * (count - 1)) / count)
		for _, button in ipairs(buttons) do button:SetWide(eachWidth) end
	end
	return row, buttons
end

local function Card(parent, title, note, accent)
	local card = parent:Add("TWUI_Card")
	card:SetTitle(LT(title), note and LT(note) or nil)
	if accent then card:SetAccent(accent) end
	return card
end

local function Slider(min, max, decimals)
	local slider = vgui.Create("DNumSlider")
	slider:SetMinMax(min, max)
	slider:SetDecimals(decimals or 0)
	slider:SetTall(Px(30))
	slider.Label:SetVisible(false)
	slider.TextArea:SetFont("TWUI.Body")
	slider.TextArea:SetWide(Px(64))
	return slider
end

local SENT_HOLD = 1 -- s a control keeps the player's own value after a change, while it travels to the server and back
--- Shows a setting's current value (Cv) on its control (Bound = { Ctl, Slider or Text, Until }) unless the player is dragging it
--- or changed it before Until; a refresh never sends the value back (TW_Sync tells the slider's OnValueChanged).
function TW.MenuSync(bound, convar, now)
	if not convar or now < (bound.Until or 0) then return end
	local control = bound.Ctl
	if bound.Slider then
		if control:IsEditing() == true then return end
		local current, target = tonumber(control:GetValue()), convar:GetFloat()
		if current and target and math.abs(current - target) > 1e-4 then
			control.TW_Sync = true
			control:SetValue(target)
			control.TW_Sync = nil
		end
	elseif bound.Text then -- a text entry or a list of choices: left alone while the player types or picks
		if (control.IsEditing and control:IsEditing()) or (control.IsMenuOpen and control:IsMenuOpen()) then return end
		local target = convar:GetString()
		if control:GetText() ~= target then control:SetValue(target) end
	elseif control:GetChecked() ~= convar:GetBool() then
		control:SetChecked(convar:GetBool())
	end
end

local function Entry()
	local entry = vgui.Create("DTextEntry")
	entry:SetFont("TWUI.Body")
	entry:SetTall(Px(30))
	return entry
end

local function Combo()
	local combo = vgui.Create("DComboBox")
	combo:SetFont("TWUI.Body")
	combo:SetTall(Px(30))
	return combo
end

local function Note(parent, text, textColor)
	local label = parent:Add("DLabel")
	label:SetFont("TWUI.Small")
	label:SetTextColor(textColor or C.Dim)
	label:SetText(text)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)
	label:Dock(TOP)
	label:DockMargin(Px(8), Px(2), Px(8), Px(8))
	return label
end

local function List(parent, cols)
	local listView = parent:Add("DListView")
	listView:SetMultiSelect(false)
	listView:SetHeaderHeight(Px(28))
	listView:SetDataHeight(Px(26))
	for _, spec in ipairs(cols) do
		local column = listView:AddColumn(UI.Upper(LT(spec[1])))
		column.Header:SetFont("TWUI.Caps")
		if spec[2] then column:SetFixedWidth(Px(spec[2])) end
	end
	return listView
end

local function Selected(items)
	local _, line = items:GetSelectedLine()
	return line and line.TW_Key
end

-- Fills a DListView in TW's fonts, keeping the selected key selected. A state tick whose keys and cells are the same
-- as the last fill rebuilds nothing (no rows swapped under the cursor): each line only gets its fresh row.
local function Refill(items, rows, keyOf, cols)
	local cells, sig = {}, {}
	for i, row in ipairs(rows) do
		local rowCells = cols(row)
		cells[i] = rowCells
		local sigBase = #sig
		sig[sigBase + 1] = tostring(keyOf(row))
		for j = 1, #rowCells do sig[sigBase + 1 + j] = tostring(rowCells[j]) end
		sig[#sig + 1] = "\n"
	end
	sig = table.concat(sig, "\t")
	local lines = items.TW_Lines
	if items.TW_Sig == sig and lines then
		for i, row in ipairs(rows) do lines[i].TW_Row = row end
		return
	end
	lines = {}
	items.TW_Sig, items.TW_Lines = sig, lines
	local keepKey = Selected(items)
	local scroll = items.VBar and items.VBar:GetScroll() or 0
	items:Clear()
	for i, row in ipairs(rows) do
		local line = items:AddLine(unpack(cells[i]))
		for _, label in pairs(line.Columns or {}) do label:SetFont("TWUI.Small") end
		line.TW_Key = keyOf(row)
		line.TW_Row = row
		lines[i] = line
		if line.TW_Key == keepKey then line:SetSelected(true) end
	end
	if items.VBar then items.VBar:SetScroll(scroll) end
end
TW.MenuRefill = Refill

--- Selects the line whose key is Key; true when found.
local function SelectKey(items, key)
	for _, line in ipairs(items:GetLines() or {}) do
		if line.TW_Key == key then items:SelectItem(line) return true end
	end
	return false
end

local function FindRow(rows, field, key)
	for _, row in ipairs(rows or {}) do if row[field] == key then return row end end
end

--- Server colours arrive as { x, y, z } in 0..1 (JSON has no Vector type).
local function ColorFromVec(vec)
	if istable(vec) or isvector(vec) then
		local red, green, blue = tonumber(vec.x), tonumber(vec.y), tonumber(vec.z)
		if red and green and blue then return Color(math.Clamp(red, 0, 1) * 255, math.Clamp(green, 0, 1) * 255, math.Clamp(blue, 0, 1) * 255) end
	end
	return Color(255, 255, 255)
end

local function Say(text, chatColor)
	chat.AddText(chatColor or C.Accent, "[TW] ", color_white, text)
end

--- "Red Lions", "Red Lions vs Blue Wolves", "A, B and C" for the headline.
local function NameList(bases)
	local names = {}
	for _, base in ipairs(bases) do names[#names + 1] = base.Name or "?" end
	if #names <= 2 then return table.concat(names, " vs ") end
	return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

local function SevColor(severity) return (severity or 1) >= 3 and C.Bad or ((severity or 1) == 2 and C.Warn or C.Accent) end

-- Two columns: a fixed-width side (Wide, docked Side) and the rest. Returns fill, side.
local function Split(parent, side, wide)
	local sidePanel = parent:Add("DPanel")
	sidePanel:Dock(side)
	sidePanel:SetWide(Px(wide))
	sidePanel:DockMargin(side == RIGHT and Px(18) or 0, 0, side == LEFT and Px(18) or 0, 0)
	sidePanel:SetPaintBackground(false)
	local fillPanel = parent:Add("DPanel")
	fillPanel:Dock(FILL)
	fillPanel:SetPaintBackground(false)
	return fillPanel, sidePanel
end

--- Registers an area: Order places it on the navigation rail, Label is its English name, Build(page, panels, frame) fills
--- its page and sets one panels[...] handler that takes each state update while the area is shown.
--- Group: the heading it sits under on the navigation ("Play", "Watch" or "Admin").
function K.Area(order, key, label, build, group) TW.MenuAreas[key] = { Order = order, Key = key, Label = label, Build = build, Group = group or "Admin" } end

K.LT, K.UI, K.C, K.Px, K.SENT_HOLD = LT, UI, C, Px, SENT_HOLD
K.Btn, K.ButtonRow, K.Card, K.Slider, K.Entry, K.Combo, K.Note, K.List = Btn, ButtonRow, Card, Slider, Entry, Combo, Note, List
K.Selected, K.Refill, K.SelectKey, K.FindRow, K.ColorFromVec, K.Say, K.NameList = Selected, Refill, SelectKey, FindRow, ColorFromVec, Say, NameList
K.SevColor, K.Split = SevColor, Split
