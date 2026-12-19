-- Battlefield memory (client): what the war left behind, shown only where you look or stand, in the world (cl_holo.lua's
-- projected look). Aimed at a hulk: a plate over it with two lines of its story. A
-- marker carries its place's name. Entering a named place: one toast, flat on the screen only with tw_hud_screen_text 1. The place names
-- and the chronicle arrive as one snapshot (sh_memory.lua) and their text is built once, on receipt, never per frame.
TW.Memory = TW.Memory or {}
local M = TW.Memory
M.Places = M.Places or {} -- grid name -> { Text, Story }
M.View = M.View or {} -- chronicle lines, oldest first: { Day, Text }

local UI = TW.UI
local Px = UI.Px
local AIM_RANGE, SNAP_S = 1500, 0.22
local TOAST_S, TOAST_IN, TOAST_OUT = 4, 0.4, 0.8

local function Placed(name) local place = M.Places[name] return place and place.Text or nil end

local STORY = {
	wreck = function() return TW.L("memory.story.wreck", "Much armour was lost here.") end,
	cookoff = function() return TW.L("memory.story.cookoff", "Ammunition cooked off here.") end,
	region = function() return TW.L("memory.story.region", "This ground has changed hands again and again.") end,
	post = function() return TW.L("memory.story.post", "A forward post fell here.") end,
	assault = function() return TW.L("memory.story.assault", "An assault came through here.") end,
}

net.Receive(TW.Net.Memory, function()
	local snap = M.ReadSnapshot(net)
	if not snap then return end
	M.Places = {}
	for _, p in ipairs(snap.Places) do
		local text = M.PlaceText({ Kind = p.Kind, Idx = p.Idx, Side = p.Side })
		if text then M.Places[p.R] = { Text = text, Story = STORY[p.Kind](), X = p.X, Y = p.Y } end
	end
	M.View = {}
	for i, entry in ipairs(snap.Lines) do M.View[i] = { Day = entry.Day, Text = M.Line(entry, Placed) } end
	if M.SetScars then M.SetScars(snap.Scars) end -- drawn by cl_scars.lua
end)

local function Active() return TW.CV.Memory:GetBool() and TW.ClientCV.Hud:GetBool() end

-- Hulks: found every few seconds (their strings arrive with the entity), their boxes cached once ---------------------

local Hulks = setmetatable({}, { __mode = "k" }) -- ent -> { Cx, Cy, Cz (8 corners), Mx, My, Mz, Title, Detail }
local Aimed, AimSince, Tracked = nil, 0, 0
local MARK_RANGE, Marks = 900, {} -- markers (a named place's grave or pole) found with the hulks: ent -> grid name
local CORNER_BITS = { 0, 1, 2, 3, 4, 5, 6, 7 }

local function Track(ent, caption)
	local title, detail = M.CaptionLines(caption)
	if not title then return nil end
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local box = { Cx = {}, Cy = {}, Cz = {}, Title = title, Detail = detail }
	local mx, my, mz = 0, 0, 0
	for i, bits in ipairs(CORNER_BITS) do
		local world = ent:LocalToWorld(Vector(bit.band(bits, 1) == 0 and mins.x or maxs.x, bit.band(bits, 2) == 0 and mins.y or maxs.y, bit.band(bits, 4) == 0 and mins.z or maxs.z))
		box.Cx[i], box.Cy[i], box.Cz[i] = world.x, world.y, world.z
		mx, my, mz = mx + world.x / 8, my + world.y / 8, mz + world.z / 8
	end
	box.Mx, box.My, box.Mz = mx, my, mz
	return box
end

timer.Create("TW_MemoryHulks", 3, 0, function()
	Tracked, Marks = 0, {}
	if not Active() then return end
	for _, ent in ipairs(ents.FindByClass("prop_physics")) do
		local mark = ent:GetNW2String("TW_Mark", "")
		if mark ~= "" then Marks[ent] = mark end
		local caption = ent:GetNW2String("TW_Hulk", "")
		if caption ~= "" then
			local box = Hulks[ent]
			if not box or box.Caption ~= caption then
				box = Track(ent, caption)
				if box then box.Caption = caption end
				Hulks[ent] = box
			end
			if box then Tracked = Tracked + 1 end
		end
	end
end)

-- The place name projected above a nearby marker, hidden by walls.
local MarkAt = Vector()
hook.Remove("HUDPaint", "TW_MemoryMarks")
hook.Add("PostDrawTranslucentRenderables", "TW_MemoryMarks", function(depth, sky)
	local hValue = TW.Holo
	if depth or sky or not (hValue and hValue.Begin3D and next(Marks) and Active() and TW.ClientCV.WorldMarkers:GetBool()) then return end -- tw_world_markers
	local eye, t = EyePos(), CurTime()
	local light = hValue.LIGHT
	for ent, region in pairs(Marks) do
		local text = IsValid(ent) and Placed(region)
		local pos = text and ent:GetPos()
		local shown = pos and hValue.Handover(pos:Distance(eye), MARK_RANGE) or 0 -- fades out before the limit
		if shown > 0 then
			MarkAt:SetUnpacked(pos.x, pos.y, pos.z + ent:OBBMaxs().z + 16)
			local a = 230 * shown * hValue.Flicker(ent:EntIndex() * 2.3, t, hValue.Calm()) * hValue.Seen(ent, ent, MarkAt)
			if a >= 1 then
				hValue.Begin3D(MarkAt, hValue.PanelScale(MarkAt:Distance(eye), 0.08, 400), true)
					hValue.Text(string.upper(text), "TW_HoloSmall", 0, 0, light[1], light[2], light[3], a, 1)
				hValue.End3D()
			end
		end
	end
end)

-- The hulk under the crosshair, tested ten times a second against its oriented box.
timer.Create("TW_MemoryAim", 0.1, 0, function()
	local ply = LocalPlayer()
	local found
	if Tracked > 0 and IsValid(ply) and Active() then
		local origin, reach = ply:EyePos(), ply:EyeAngles():Forward() * AIM_RANGE
		local best = 2
		for ent, box in pairs(Hulks) do
			if box and IsValid(ent) then
				local _, _, fraction = util.IntersectRayWithOBB(origin, reach, ent:GetPos(), ent:GetAngles(), ent:OBBMins(), ent:OBBMaxs())
				if fraction and fraction < best then found, best = ent, fraction end
			end
		end
		if found then -- a wall in between hides it
			local tr = util.TraceLine({ start = origin, endpos = origin + reach * best, mask = MASK_SOLID_BRUSHONLY })
			if tr.Fraction < 0.98 then found = nil end
		end
	end
	if found == Aimed then return end
	Aimed, AimSince = found, CurTime()
	if found then surface.PlaySound("common/wpn_moveselect.wav") end
end)

local CardAt = Vector()

-- The hulk's story on a small projected plate over its highest corner.
local function Card(box, alpha)
	local hValue = TW.Holo
	if not (hValue and hValue.Begin3D) then return end
	local top = box.Cz[1]
	for i = 2, 8 do if box.Cz[i] > top then top = box.Cz[i] end end
	CardAt:SetUnpacked(box.Mx, box.My, top + 50)
	local t = CurTime()
	local a = alpha * hValue.Flicker(box.Mx * 0.01, t, hValue.Calm())
	local light = hValue.LIGHT
	surface.SetFont("TW_HoloMid")
	local wt = surface.GetTextSize(box.Title)
	surface.SetFont("TW_HoloSmall")
	local w, h = math.max(wt, (surface.GetTextSize(box.Detail))) + 48, 96
	hValue.Begin3D(CardAt, hValue.PanelScale(CardAt:Distance(EyePos()), 0.1, 500), true)
		hValue.Plate(w, h, light[1], light[2], light[3], a * 0.8, t)
		hValue.Text(box.Title, "TW_HoloMid", 0, -h / 2 + 12, light[1], light[2], light[3], a, 1)
		hValue.Text(box.Detail, "TW_HoloSmall", 0, -h / 2 + 54, 225, 240, 250, a * 0.9, 1)
	hValue.End3D()
end

hook.Add("PostDrawTranslucentRenderables", "TW_Memory", function(depth, sky)
	if depth or sky or not IsValid(Aimed) then return end
	local box = Hulks[Aimed]
	if not box then return end
	local age = (CurTime() - AimSince) / SNAP_S
	if age > 1 then age = 1 end
	Card(box, 255 * (1 - (1 - age) * (1 - age))) -- the plate alone: nothing is outlined around a wreck
end)

local Toast, LastRegion

hook.Add("HUDPaint", "TW_Memory", function()
	if not Toast then return end
	local age = CurTime() - Toast.Start
	if age >= TOAST_S then Toast = nil return end
	local hValue = TW.Holo
	if not (hValue and hValue.Text2D and TW.ClientCV.HudScreen and TW.ClientCV.HudScreen:GetBool()) then return end
	local alpha = 255 * math.min(1, age / TOAST_IN, (TOAST_S - age) / TOAST_OUT)
	local light, mid, y = hValue.LIGHT, ScrW() / 2, Px(96)
	local _, h = hValue.Text2D(string.upper(Toast.Name), "TW_SleekCaps", mid, y, light[1], light[2], light[3], alpha, 1)
	hValue.Text2D(Toast.Story, "TW_SleekSmall", mid, y + h + 4, 235, 242, 248, alpha, 1)
end)

-- Entering a named place: one toast, when the region you stand in changes ----------------------------------------------

timer.Create("TW_MemoryPlace", 0.5, 0, function()
	local ply = LocalPlayer()
	if not (IsValid(ply) and TW.Territory and TW.Territory.At and Active()) then return end
	local pos = ply:GetPos()
	local region = TW.Territory.At(pos.x, pos.y)
	local name = region and region.Name or nil
	if name == LastRegion then return end
	LastRegion = name
	local place = name and M.Places[name]
	if not place then return end
	Toast = { Name = place.Text, Story = place.Story, Start = CurTime() }
end)
