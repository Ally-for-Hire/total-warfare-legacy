-- Markings (FACTIONS.md F8): the client draws the hull numbers and insignia sh_marks.lua found, flat on the plates of
-- every look entity (sent_prop2mesh) that carries a "tw_marks" string. Nothing is spawned and nothing can be hit. Dormant
-- or hidden entities are skipped, a marking too small on screen to see fades out (Marks.Fade), and each is dimmed by the
-- light where it sits.
local Marks = TW.Marks

local REFRESH = 1 -- seconds between looks for marked entities
local PARSED_MAX = 256
local FONT_SIZE = 128
local INSIGNIA_BOX = 256 -- the insignia are drawn in a box this wide, from the prototype's canvases
local LIFT = 0.15 -- off the plate, against z-fighting
local DARK_STROKE = { r = 22, g = 19, b = 15 }

surface.CreateFont("TW_Mark", { font = "Impact", size = FONT_SIZE, weight = 900, antialias = true })
surface.CreateFont("TW_Chalk", { font = "Tahoma", size = FONT_SIZE, weight = 500, italic = true, antialias = true })

local Parsed, ParsedCount = {}, 0
local Marked = {} -- { { ent, marks } }
local NextRefresh = 0

local function ParseOnce(text)
	local parsed = Parsed[text]
	if parsed == nil then
		if ParsedCount >= PARSED_MAX then Parsed, ParsedCount = {}, 0 end
		parsed = Marks.Parse(text) or false
		if parsed then
			for _, mark in ipairs(parsed.list) do
				mark.pos = Vector(mark.pos.x, mark.pos.y, mark.pos.z) + Vector(mark.normal.x, mark.normal.y, mark.normal.z) * LIFT
				mark.normal = Vector(mark.normal.x, mark.normal.y, mark.normal.z)
			end
		end
		Parsed[text], ParsedCount = parsed, ParsedCount + 1
	end
	return parsed or nil
end

local function Refresh()
	Marked = {}
	for _, ent in ipairs(ents.FindByClass("sent_prop2mesh")) do
		local marks = ParseOnce(ent:GetNW2String("tw_marks", ""))
		if marks then Marked[#Marked + 1] = { ent = ent, marks = marks } end
	end
end

-- surface.DrawPoly draws one winding only: draw both, the plate's back is never seen anyway
local function Poly(points)
	surface.DrawPoly(points)
	local reversed = {}
	for i = #points, 1, -1 do reversed[#reversed + 1] = points[i] end
	surface.DrawPoly(reversed)
end

local function Line(x1, y1, x2, y2, width)
	local dx, dy = x2 - x1, y2 - y1
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 1e-6 then return end
	local ox, oy = -dy / length * width / 2, dx / length * width / 2
	Poly({ { x = x1 + ox, y = y1 + oy }, { x = x2 + ox, y = y2 + oy }, { x = x2 - ox, y = y2 - oy }, { x = x1 - ox, y = y1 - oy } })
end

local function SetColour(c, light) surface.SetDrawColor(c.r * light, c.g * light, c.b * light, 255) end

-- The prototype's insignia, centred on 0 in a box INSIGNIA_BOX wide.
local INSIGNIA = {
	diamond = function(marks, light)
		SetColour(marks.mark, light)
		local corners = { { 0, -104 }, { 104, 0 }, { 0, 104 }, { -104, 0 } }
		for i, a in ipairs(corners) do
			local b = corners[i % 4 + 1]
			Line(a[1], a[2], b[1], b[2], 18)
		end
		surface.DrawRect(-58, -16, 116, 32)
	end,
	hex = function(marks, light)
		SetColour(marks.accent, light)
		local points = {}
		for i = 0, 5 do
			local angle = math.pi / 6 + i * math.pi / 3
			points[#points + 1] = { x = math.cos(angle) * 108, y = math.sin(angle) * 108 }
		end
		Poly(points)
		SetColour(DARK_STROKE, light)
		Line(-62, 22, 0, -36, 20)
		Line(0, -36, 62, 22, 20)
	end,
	chevron = function(marks, light)
		SetColour(marks.mark, light)
		for _, y in ipairs({ -58, 2 }) do
			Line(-88, y + 60, 0, y, 26)
			Line(0, y, 88, y + 60, 26)
		end
	end,
	ring = function(marks, light)
		SetColour(marks.mark, light)
		local steps = 24
		for i = 0, steps - 1 do
			local a, b = i / steps * math.pi * 2, (i + 1) / steps * math.pi * 2
			Line(math.cos(a) * 92, math.sin(a) * 92, math.cos(b) * 92, math.sin(b) * 92, 22)
		end
		SetColour(marks.accent, light)
		surface.DrawRect(-100, -16, 200, 32)
	end,
}

local function DrawMark(ent, marks, mark, light)
	local pos = ent:LocalToWorld(mark.pos)
	local normal = Vector(mark.normal.x, mark.normal.y, mark.normal.z)
	normal:Rotate(ent:GetAngles())
	local angle = normal:Angle()
	angle:RotateAroundAxis(angle:Up(), 90)
	angle:RotateAroundAxis(angle:Forward(), 90)
	if mark.kind == "i" then
		local drawInsignia = INSIGNIA[mark.text]
		if not drawInsignia then return end
		cam.Start3D2D(pos, angle, mark.size / INSIGNIA_BOX)
		draw.NoTexture()
		drawInsignia(marks, light)
		cam.End3D2D()
	else
		local chalk = mark.kind == "c"
		local c = chalk and marks.chalk or marks.mark
		cam.Start3D2D(pos, angle, mark.size / FONT_SIZE)
		draw.SimpleText(mark.text, chalk and "TW_Chalk" or "TW_Mark", 0, 0, Color(c.r * light, c.g * light, c.b * light),
			TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		cam.End3D2D()
	end
end

hook.Add("PostDrawOpaqueRenderables", "tw_marks", function(depth, skybox, skybox3d)
	if depth or skybox or skybox3d then return end
	local now = RealTime()
	if now >= NextRefresh then NextRefresh = now + REFRESH Refresh() end
	if #Marked == 0 then return end
	local eye = EyePos()
	local view = render.GetViewSetup and render.GetViewSetup()
	local fov = view and view.fov or 90
	local focal = ScrH() / 1.5 / math.tan(math.rad(fov) / 2) -- the engine's fov is the horizontal one of a 4:3 screen
	for _, entry in ipairs(Marked) do
		local ent = entry.ent
		if IsValid(ent) and not ent:IsDormant() and not ent:GetNoDraw() then
			local dist, light = ent:GetPos():Distance(eye), nil
			for _, mark in ipairs(entry.marks.list) do
				local alpha = Marks.Fade(mark.size, dist, focal)
				if alpha > 0 then
					if not light then
						local lightColour = render.GetLightColor(ent:GetPos())
						light = math.min(1, 0.3 + (lightColour.x + lightColour.y + lightColour.z) / 3 * 1.5)
					end
					surface.SetAlphaMultiplier(alpha)
					DrawMark(ent, entry.marks, mark, light)
					surface.SetAlphaMultiplier(1)
				end
			end
		end
	end
end)
