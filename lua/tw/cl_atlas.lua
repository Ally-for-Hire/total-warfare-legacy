-- The atlas on screen (tw_atlas): asks the server for this map's sheet, paints it with cl_atlas_draw.lua and lets the
-- reader walk its years. Hovering a place tells that place's story; the timeline is dragged or played; arrows step.
local A = TW.Atlas
local UI = TW.UI

local PLAY_EVERY = 2.6
local Frame, View, Off

local floor, max, min = math.floor, math.max, math.min

local FONTS = { title = { 30, 700 }, head = { 20, 700 }, place = { 17, 700 }, body = { 16, 500 }, small = { 14, 500 } }
local function Fonts()
	local s = UI.S or 1
	for name, f in pairs(FONTS) do
		local size = floor(f[1] * s + 0.5)
		A.LINE[name] = size
		surface.CreateFont("TWAtlas." .. name, { font = "Times New Roman", size = size, weight = f[2], antialias = true, extended = true })
	end
end

local Canvas = {}
-- Edges are floored on both sides, so neighbouring cells neither gap nor blend twice.
function Canvas.Rect(x, y, w, h, r, g, b, a)
	local x0, y0 = floor(x), floor(y)
	surface.SetDrawColor(r, g, b, a)
	surface.DrawRect(x0, y0, floor(x + w) - x0, floor(y + h) - y0)
end
function Canvas.Line(x1, y1, x2, y2, r, g, b, a)
	surface.SetDrawColor(r, g, b, a)
	surface.DrawLine(floor(x1), floor(y1), floor(x2), floor(y2))
end
function Canvas.Width(text, font)
	surface.SetFont("TWAtlas." .. font)
	return (surface.GetTextSize(text))
end
local Ink = Color(0, 0, 0)
function Canvas.Text(text, x, y, font, r, g, b, a, align)
	Ink.r, Ink.g, Ink.b, Ink.a = r, g, b, a
	draw.SimpleText(text, "TWAtlas." .. font, floor(x), floor(y), Ink, align == 1 and TEXT_ALIGN_CENTER or align == 2 and TEXT_ALIGN_RIGHT or TEXT_ALIGN_LEFT)
end

local function Words()
	return {
		arrival = TW.L("atlas.arrival", "The arrival"), now = TW.L("atlas.now", "Today"), nowShort = TW.L("atlas.now_short", "now"),
		year = TW.L("atlas.year", "Year %d"), more = TW.L("atlas.more", "and %d more"), quiet = TW.L("atlas.quiet", "A quiet year."),
		before = TW.L("atlas.before", "Before this"),
	}
end

local function SetYear(year)
	if not View then return end
	View.Year = max(0, min(View.LastYear, year))
end

local function Open()
	if IsValid(Frame) then Frame:Remove() end
	Fonts()
	Frame = vgui.Create("EditablePanel")
	Frame:SetSize(floor(ScrW() * 0.96), floor(ScrH() * 0.94))
	Frame:Center()
	Frame:MakePopup()
	Frame:SetKeyboardInputEnabled(true)
	local at, dragging
	local nextStep = RealTime() + PLAY_EVERY
	Frame.Paint = function(self, w, h)
		if not View then
			surface.SetDrawColor(38, 30, 24, 250)
			surface.DrawRect(0, 0, w, h)
			draw.SimpleText(Off and TW.L("atlas.off", "The atlas is turned off (tw_atlas 0).") or TW.L("atlas.surveying", "The surveyors are still out."), "TWAtlas.title", w / 2, h / 2, color_white, TEXT_ALIGN_CENTER)
			return
		end
		local mx, my = self:CursorPos()
		if at then
			View.Hover = A.PlaceUnder(View, at, mx, my)
			if dragging then SetYear(A.YearAt(View, at, mx)) end
		end
		if View.Playing and RealTime() >= nextStep then
			nextStep = RealTime() + PLAY_EVERY
			if View.Year >= View.LastYear then View.Playing = false else SetYear(View.Year + 1) end
		end
		local me = LocalPlayer()
		if IsValid(me) then
			local g = View.Grid
			View.You = { (me:GetPos().x - g.MinX) / g.Cell, (me:GetPos().y - g.MinY) / g.Cell }
		end
		at = A.Paint(Canvas, View, w, h)
	end
	local function Inside(box, x, y) return x >= box[1] and y >= box[2] and x <= box[1] + box[3] and y <= box[2] + box[4] end
	Frame.OnMousePressed = function(self, code)
		if code ~= MOUSE_LEFT or not at or not View then return end
		local x, y = self:CursorPos()
		if Inside(at.Play, x, y) then
			View.Playing = not View.Playing
			if View.Playing then
				nextStep = RealTime() + PLAY_EVERY
				if View.Year >= View.LastYear then SetYear(0) end
			end
		elseif Inside(at.Time, x, y) then
			dragging, View.Playing = true, false
			self:MouseCapture(true)
		end
	end
	Frame.OnMouseReleased = function(self) dragging = false self:MouseCapture(false) end
	Frame.OnMouseWheeled = function(_, delta) if View then View.Playing = false SetYear(View.Year - delta) end end
	Frame.OnKeyCodePressed = function(self, key)
		if key == KEY_LEFT then SetYear(View and View.Year - 1 or 0)
		elseif key == KEY_RIGHT then SetYear(View and View.Year + 1 or 0)
		elseif key == KEY_SPACE and View then View.Playing, nextStep = not View.Playing, RealTime() + PLAY_EVERY end
	end
	local close = vgui.Create("DButton", Frame)
	close:SetText("X")
	close:SetSize(UI.Px(28), UI.Px(28))
	close:SetPos(UI.Px(10), UI.Px(10))
	close.DoClick = function() Frame:Remove() end
end

local function Ask()
	net.Start(A.ASK)
	net.SendToServer()
end

net.Receive(A.NET, function()
	if not net.ReadBool() then -- turned off, or still being surveyed: then ask again while the sheet is open
		Off = net.ReadBool()
		if Off then View = nil return end
		timer.Simple(2.5, function() if IsValid(Frame) and not View then Ask() end end)
		return
	end
	Off = false
	local a = net.ReadData(net.ReadUInt(16))
	local b = net.ReadData(net.ReadUInt(16))
	local head = util.JSONToTable(util.Decompress(a, 1048576) or "")
	local view = A.Unpack(head, util.Decompress(b, 65536) or "")
	if not view then return end
	view.Sheet = A.Sheet(view.Grid)
	view.Title = TW.L("atlas.title", "The Atlas of %s", game.GetMap())
	view.L = Words()
	-- the sheet opens at the arrival and plays itself forward; a sheet already open keeps its place
	view.Year = View and View.Year or 0
	view.Playing = not View
	View = view
	if not IsValid(Frame) then Open() end
end)

concommand.Add("tw_atlas", function()
	View, Off = nil, nil
	Open()
	Ask()
end, nil, "Open the atlas: this map's places and the war it has had.")

hook.Add("PostCleanupMap", "TW_Atlas", function() View = nil end)
