-- The atlas on screen (tw_atlas): asks the server for this map's sheet, paints it with cl_atlas_draw.lua and lets the
-- reader walk its years. Hovering a place tells that place's story; the timeline is dragged or played; arrows step.
-- Walking into a place projects its name into the world ahead of you (cl_holo.lua).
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

-- The name of the ground you have just walked onto, and what it is remembered for: a survey marker projected into the
-- world ahead of the walker, never laid over the screen. It stands where it was thrown until it is left behind, then
-- comes round in front again. tw_atlas_banner 0 hides it.
local Banner = CreateClientConVar("tw_atlas_banner", "1", true, false, "1 = a place's name and history are projected ahead of you as you walk into it.", 0, 1)
local HOLD, FADE = 7, 0.8
local AHEAD, RISE, FAR, SCALE = 260, 34, 460, 0.16
local Here

local Out = {}
local Tr = { output = Out, mask = MASK_SOLID_BRUSHONLY }
local function Trace(from, to)
	Tr.start, Tr.endpos = from, to
	util.TraceLine(Tr)
	return Out
end

-- AHEAD along the way you face, short of any wall (and drawn smaller there, so it reads the same size).
local function Aim(h)
	local eye, way = EyePos(), Angle(0, EyeAngles().y, 0):Forward()
	local out = max(48, AHEAD * Trace(eye, eye + way * AHEAD).Fraction - 16)
	h.To, h.Out = eye + way * out + Vector(0, 0, RISE * out / AHEAD), out
	h.Foot = Trace(h.To, h.To - Vector(0, 0, 600)).HitPos
end

local function Stale(h)
	local to, way = h.Pos - EyePos(), Angle(0, EyeAngles().y, 0):Forward()
	local far = to:Length2D()
	return far > FAR or far < h.Out * 0.45 or to:GetNormalized():Dot(way) < 0.3
end

local Measure = { Width = function(text, font) surface.SetFont(font) return (surface.GetTextSize(text)) end }
local function Tall(font) surface.SetFont(font) return (select(2, surface.GetTextSize("A"))) end

local function Layout(h)
	h.Big, h.Mid, h.Small = Tall("TW_HoloBig"), Tall("TW_HoloMid"), Tall("TW_HoloSmall")
	h.W = max(Measure.Width(h.Name, "TW_HoloBig"), Measure.Width(h.Sub, "TW_HoloMid"), 520) + 80
	h.Lines = h.Line ~= "" and A.Wrap(Measure, h.Line, "TW_HoloSmall", h.W - 60) or {}
	h.Height = h.Big + h.Mid + #h.Lines * h.Small + 52
end

local function Project(depth, sky)
	if depth or sky then return end
	local h, holo = Here, TW.Holo
	local now = RealTime()
	local age = now - h.At
	if age > HOLD then
		hook.Remove("PostDrawTranslucentRenderables", "TW_AtlasHere")
		Here = nil
		return
	end
	if not h.W then Layout(h) end
	if not h.Pos then Aim(h) h.Pos = h.To end
	local seen = holo.Seen(h, nil, h.Pos)
	if Stale(h) or age > FADE and seen == 0 then Aim(h) end
	h.Pos = LerpVector(min(1, FrameTime() * 5), h.Pos, h.To)
	local fade = min(1, age / FADE, (HOLD - age) / FADE)
	local a = floor(255 * fade * holo.Flicker(h.Seed, now, holo.Calm()))
	local r, g, b = h.R, h.G, h.B
	local scale = SCALE * h.Out / AHEAD
	holo.Beam(h.Foot, h.Pos - Vector(0, 0, h.Height * scale / 2), r, g, b, a * 0.5)
	holo.Emitter(h.Foot, r, g, b, a, 20)
	holo.Begin3D(h.Pos, scale, true)
	holo.Plate(h.W, h.Height, r, g, b, a, now)
	local y = 14 - h.Height / 2
	holo.Text(h.Name, "TW_HoloBig", 0, y, 244, 236, 214, a, 1)
	y = y + h.Big + 4
	holo.Bar(24 - h.W / 2, y, h.W - 48, min(1, age / FADE), r, g, b, a)
	y = y + 8
	holo.Text(h.Sub, "TW_HoloMid", 0, y, 232, 222, 196, a, 1)
	y = y + h.Mid + 6
	local late = floor(a * math.Clamp((age - FADE) / FADE, 0, 1))
	for _, line in ipairs(h.Lines) do
		holo.Text(line, "TW_HoloSmall", 0, y, 205, 192, 164, late, 1)
		y = y + h.Small
	end
	holo.End3D()
end

net.Receive(A.HERE, function()
	local name, fights, holder, color, line = net.ReadString(), net.ReadUInt(8), net.ReadString(), net.ReadColor(), net.ReadString()
	if not Banner:GetBool() or IsValid(Frame) then return end
	local sub = fights == 0 and TW.L("atlas.unfought", "Never fought over") or TW.L("atlas.fights", "Fought over %d times", fights)
	if holder ~= "" then sub = sub .. "  -  " .. TW.L("atlas.held_by", "held by %s", holder) end
	local light = TW.Holo.LIGHT
	local held = holder ~= ""
	Here = { At = RealTime(), Name = string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2), Sub = sub, Line = line,
		Seed = #name, R = held and color.r or light[1], G = held and color.g or light[2], B = held and color.b or light[3] }
	hook.Add("PostDrawTranslucentRenderables", "TW_AtlasHere", Project)
end)

concommand.Add("tw_atlas", function()
	View, Off = nil, nil
	Open()
	Ask()
end, nil, "Open the atlas: this map's places and the war it has had.")

hook.Add("PostCleanupMap", "TW_Atlas", function() View = nil end)
