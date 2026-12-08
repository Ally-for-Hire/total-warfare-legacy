-- Battlefield memory (client): what the war left behind, shown only where you look or stand. Aimed at a hulk: white
-- oriented-box brackets and two lines of its story. Entering a named place: one toast. Nothing otherwise. The place names
-- and the chronicle arrive as one snapshot (sh_memory.lua) and their text is built once, on receipt, never per frame.
TW.Memory = TW.Memory or {}
local M = TW.Memory
M.Places = M.Places or {} -- grid name -> { Text, Story }
M.View = M.View or {} -- chronicle lines, oldest first: { Day, Text }

local UI = TW.UI
local Px = UI.Px
local AMBER, FILL, WHITE = Color(255, 208, 64), Color(10, 8, 4), Color(255, 255, 255, 255)
local AIM_RANGE, SNAP_S, ARM = 1500, 0.22, 0.28
local TOAST_S, TOAST_IN, TOAST_OUT = 4, 0.4, 0.8
local PAD = 8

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
	M.SetScars(snap.Scars)
end)

-- Scars: drawn here, not engine decals (the engine keeps 2048 decals and drops the oldest, so in a busy war every old
-- scorch went: FOUNDATIONS "Level 6 built"). Each kept place is one of the engine's scorch images on a flat patch lying
-- on the ground, lit like the spot, drawn within SCAR_RANGE. Its ground, turn and size are found once, on receipt.
local SCAR_RANGE2, SCAR_LIFT = 3000 * 3000, 2 -- lifted 2 u: at 0.6 bumpy ground cut a straight edge into it (view h11)
M.ScarList = M.ScarList or {}
M.ScarsOff = false -- true holds the drawing off (a check)
-- The engine's two scorch images (each its own 128x128 texture; the Scorch decal's own material is a patch of the
-- shared decal sheet, which drawn whole showed every decal: level 6, view h9). A scar takes one by its place.
local ScarMats = {}
local function ScarMaterial(i)
	if ScarMats[i] then return ScarMats[i] end
	ScarMats[i] = CreateMaterial("tw_scar_" .. i, "UnlitGeneric", { ["$basetexture"] = "decals/scorch" .. i,
		["$translucent"] = 1, ["$vertexcolor"] = 1, ["$vertexalpha"] = 1, ["$nocull"] = 1 })
	M.ScarTexture = "decals/scorch" .. i
	return ScarMats[i]
end
function M.SetScars(list)
	local known, out = {}, {}
	for _, s in ipairs(M.ScarList) do known[s.Key] = s end
	for _, sc in ipairs(list or {}) do
		local key = sc.x .. " " .. sc.y .. " " .. sc.z .. " " .. SCAR_LIFT .. " 2" -- a new lift or shape places them again
		local s = known[key]
		if not s then
			local at = Vector(sc.x, sc.y, sc.z)
			local tr = util.TraceLine({ start = at + Vector(0, 0, 48), endpos = at - Vector(0, 0, 64), mask = MASK_SOLID_BRUSHONLY })
			local h = (sc.x * 73856093 + sc.y * 19349663) % 997 -- the same turn and size on every machine
			s = { Key = key, Pos = (tr.Hit and tr.HitPos or at) + (tr.Hit and tr.HitNormal or Vector(0, 0, 1)) * SCAR_LIFT,
				Normal = tr.Hit and tr.HitNormal or Vector(0, 0, 1), Turn = h % 360, Size = 56 + h % 33, Image = 1 + h % 2 }
			local ang = s.Normal:Angle()
			ang:RotateAroundAxis(s.Normal, s.Turn)
			s.R, s.U = ang:Right() * (s.Size / 2), ang:Up() * (s.Size / 2) -- the patch's two half-sides, lying on the ground
		end
		out[#out + 1] = s
	end
	M.ScarList = out
end
-- Drawn after the translucent renderables: some maps draw their ground after the opaque ones (rp_salla's snow), and it
-- covered every scar drawn before it, even lifted 30 u. A reload takes the drawing off the older step.
hook.Remove("PostDrawOpaqueRenderables", "TW_MemoryScars")
hook.Add("PostDrawTranslucentRenderables", "TW_MemoryScars", function(depth, sky)
	if M.ScarsOff or depth or sky or #M.ScarList == 0 or not TW.CV.Memory:GetBool() then return end
	local eye = EyePos()
	for _, s in ipairs(M.ScarList) do
		if s.Pos:DistToSqr(eye) < SCAR_RANGE2 then
			render.SetMaterial(ScarMaterial(s.Image or 1))
			if not s.Light then
				local l = render.ComputeLighting(s.Pos + s.Normal * 4, s.Normal)
				s.Light = math.Clamp(math.max(l.x, l.y, l.z) * 255, 40, 255)
			end
			-- Texture coordinates kept 2 % inside the edges: the image repeats, and its full edge drew a straight line
			-- from the far side (view h15).
			local p, r, u, l = s.Pos, s.R, s.U, s.Light
			mesh.Begin(MATERIAL_QUADS, 1)
			mesh.Position(p - r + u) mesh.TexCoord(0, 0.02, 0.02) mesh.Color(l, l, l, 255) mesh.AdvanceVertex()
			mesh.Position(p + r + u) mesh.TexCoord(0, 0.98, 0.02) mesh.Color(l, l, l, 255) mesh.AdvanceVertex()
			mesh.Position(p + r - u) mesh.TexCoord(0, 0.98, 0.98) mesh.Color(l, l, l, 255) mesh.AdvanceVertex()
			mesh.Position(p - r - u) mesh.TexCoord(0, 0.02, 0.98) mesh.Color(l, l, l, 255) mesh.AdvanceVertex()
			mesh.End()
			M.ScarsDrawn = (M.ScarsDrawn or 0) + 1
		end
	end
end)

local function Active() return TW.CV.Memory:GetBool() and TW.ClientCV.Hud:GetBool() end

-- Hulks: found every few seconds (their strings arrive with the entity), their boxes cached once ---------------------

local Hulks = setmetatable({}, { __mode = "k" }) -- ent -> { Cx, Cy, Cz (8 corners), Mx, My, Mz, Title, Detail, Wt, Wd, Scale }
local Aimed, AimSince, Tracked = nil, 0, 0
local MARK_RANGE2, Marks = 900 * 900, {} -- markers (a named place's grave or pole) found with the hulks: ent -> grid name
local CORNER_BITS, FLIPS = { 0, 1, 2, 3, 4, 5, 6, 7 }, { 1, 2, 4 }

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

-- The place name above a nearby marker, in world space.
hook.Add("HUDPaint", "TW_MemoryMarks", function()
	local ply = LocalPlayer()
	if not (IsValid(ply) and next(Marks) and Active()) then return end
	local eye = ply:EyePos()
	for ent, region in pairs(Marks) do
		local text = IsValid(ent) and Placed(region)
		if text and ent:GetPos():DistToSqr(eye) < MARK_RANGE2 then
			local screen = (ent:GetPos() + Vector(0, 0, ent:OBBMaxs().z + 12)):ToScreen()
			if screen.visible then UI.Text(text, "TWUI.Small", screen.x, screen.y, AMBER, TEXT_ALIGN_CENTER) end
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

local PointA, PointB = Vector(), Vector()

hook.Add("PostDrawTranslucentRenderables", "TW_Memory", function(depth, sky)
	if depth or sky or not IsValid(Aimed) then return end
	local box = Hulks[Aimed]
	if not box then return end
	local age = (CurTime() - AimSince) / SNAP_S
	if age > 1 then age = 1 end
	local ease = 1 - (1 - age) * (1 - age)
	local scale = 1.35 - 0.35 * ease -- snaps in from a larger box
	WHITE.a = 255 * ease
	render.SetColorMaterial()
	local mx, my, mz = box.Mx, box.My, box.Mz
	local cx, cy, cz = box.Cx, box.Cy, box.Cz
	for i = 1, 8 do
		local ax, ay, az = mx + (cx[i] - mx) * scale, my + (cy[i] - my) * scale, mz + (cz[i] - mz) * scale
		PointA:SetUnpacked(ax, ay, az)
		for _, flip in ipairs(FLIPS) do
			local j = bit.bxor(i - 1, flip) + 1
			PointB:SetUnpacked(ax + (cx[j] - cx[i]) * ARM * scale, ay + (cy[j] - cy[i]) * ARM * scale, az + (cz[j] - cz[i]) * ARM * scale)
			render.DrawLine(PointA, PointB, WHITE, false)
		end
	end
end)

-- Plates: a black box with a thin amber outline, as the other TW HUD elements ------------------------------------------

local function Plate(x, y, w, h, alpha)
	draw.RoundedBox(6, x, y, w, h, FILL)
	surface.SetDrawColor(AMBER.r, AMBER.g, AMBER.b, alpha)
	surface.DrawOutlinedRect(x, y, w, h)
end

local Toast, LastRegion
local function Measure(font, text) surface.SetFont(font) return (surface.GetTextSize(text)) end

hook.Add("HUDPaint", "TW_Memory", function()
	if Toast then
		local age = CurTime() - Toast.Start
		if age >= TOAST_S then Toast = nil else
			local alpha = 255 * math.min(1, age / TOAST_IN, (TOAST_S - age) / TOAST_OUT)
			if Toast.Scale ~= UI.S then
				Toast.Scale = UI.S
				Toast.W = math.max(Measure("TWUI.Big", Toast.Name), Measure("TWUI.Small", Toast.Story)) + Px(PAD * 4)
			end
			local x, y, h = (ScrW() - Toast.W) / 2, Px(96), Px(58)
			Plate(x, y, Toast.W, h, alpha)
			AMBER.a = alpha
			UI.Text(Toast.Name, "TWUI.Big", ScrW() / 2, y + Px(PAD), AMBER, TEXT_ALIGN_CENTER)
			WHITE.a = alpha
			UI.Text(Toast.Story, "TWUI.Small", ScrW() / 2, y + Px(PAD + 26), WHITE, TEXT_ALIGN_CENTER)
			AMBER.a = 255
		end
	end
	local box = IsValid(Aimed) and Hulks[Aimed]
	if not box then return end
	local age = math.min(1, (CurTime() - AimSince) / SNAP_S)
	if box.Scale ~= UI.S then
		box.Scale = UI.S
		box.Wt, box.Wd = Measure("TWUI.Caps", box.Title), Measure("TWUI.Small", box.Detail)
	end
	local w, h = math.max(box.Wt, box.Wd) + Px(PAD * 4), Px(48)
	local x, y = (ScrW() - w) / 2, ScrH() / 2 + Px(80)
	local alpha = 255 * age
	Plate(x, y, w, h, alpha)
	AMBER.a = alpha
	UI.Text(box.Title, "TWUI.Caps", ScrW() / 2, y + Px(PAD), AMBER, TEXT_ALIGN_CENTER)
	WHITE.a = alpha
	UI.Text(box.Detail, "TWUI.Small", ScrW() / 2, y + Px(PAD + 18), WHITE, TEXT_ALIGN_CENTER)
	AMBER.a = 255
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
	surface.PlaySound("common/wpn_select.wav")
end)
