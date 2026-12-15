-- The Rival's intel, as the player sees it (sv_rival.lua sends it): what the enemy has learned hangs on the vehicle itself,
-- each face's armour where that face is, the weak one marked, and a panel above with what is being done about it. That
-- is for walking round it. In the seat the view is for driving and aiming: one small card when something changes, and
-- nothing from inside the hull.
TW = TW or {}
local H = TW.Holo
local floor, max, min = math.floor, math.max, math.min
local Intel, At = nil, 0
local STALE = 6 -- s without word: the readout goes
local CARD_S = 6 -- s the seated card stays after a change
local Changed, ChangedAt = nil, -CARD_S
local Readout = CreateClientConVar("tw_rival_readout", "1", true, false,
	"The enemy's readout on your vehicle: 0 never, 1 in full on foot and a short card in the seat, 2 always in full", 0, 2)

net.Receive("TW_Rival", function()
	local msg = util.JSONToTable(net.ReadString() or "")
	Intel, At = istable(msg) and msg.Phase and msg or nil, CurTime()
	local news = Intel and string.format("%s %s %s", tostring(Intel.Level), tostring(Intel.Weak), tostring(Intel.Phase))
	if news and news ~= Changed then ChangedAt = At end
	Changed = news
end)

local UNKNOWN = { 150, 170, 185 }
local FACES = { "front", "side", "rear" }

local function Plate(pos, title, value, colour, alpha, heat)
	local ang = Angle(0, EyeAngles().y - 90, 90)
	local scale = H.PanelScale(EyePos():Distance(pos), 0.14, 500)
	cam.Start3D2D(pos, ang, scale)
		surface.SetDrawColor(8, 16, 24, 170 * alpha)
		surface.DrawRect(-90, -44, 180, 88)
		surface.SetDrawColor(colour[1], colour[2], colour[3], 255 * alpha)
		surface.DrawOutlinedRect(-90, -44, 180, 88, 2)
		draw.SimpleText(title, "TW_HoloSmall", 0, -26, Color(colour[1], colour[2], colour[3], 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		draw.SimpleText(value, "TW_HoloBig", 0, heat and 6 or 12, Color(255, 255, 255, 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		if heat then draw.SimpleText(heat, "TW_HoloSmall", 0, 32, Color(colour[1], colour[2], colour[3], 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
	cam.End3D2D()
end

--- The seated card: the level, and the weak face with its figure, low on the hull's side.
local function Card(pos, intel, alpha)
	local warn = H.WARN
	local weak = intel.Weak
	local mm = weak and intel.Faces and intel.Faces[weak]
	cam.Start3D2D(pos, Angle(0, EyeAngles().y - 90, 90), H.PanelScale(EyePos():Distance(pos), 0.1, 500))
		surface.SetDrawColor(8, 16, 24, 150 * alpha)
		surface.DrawRect(-170, -30, 340, 60)
		surface.SetDrawColor(warn[1], warn[2], warn[3], 255 * alpha)
		surface.DrawRect(-170, -30, 340, 3)
		draw.SimpleText(string.format("THE ENEMY IS STUDYING YOU   level %d", intel.Level or 1), "TW_HoloSmall", 0, -12,
			Color(warn[1], warn[2], warn[3], 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		draw.SimpleText(mm and string.format("weak %s, %.0f mm", weak, mm) or tostring(intel.Status or ""), "TW_HoloSmall", 0, 14,
			Color(255, 255, 255, 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
	cam.End3D2D()
end

local function Panel(pos, intel, alpha)
	local light, warn = H.LIGHT, H.WARN
	local lines = {}
	local kit = intel.Kit
	if kit then
		lines[#lines + 1] = string.format("Your gun: %s    %.0f t    %.0f hp/t    crew %d",
			kit.Pen and string.format("%.0f mm through", kit.Pen) or "none seen", kit.Tonnes or 0, kit.HpT or 0, kit.Crew or 0)
	end
	for _, why in ipairs(intel.Why or {}) do lines[#lines + 1] = tostring(why) end
	local w, h = 720, 120 + #lines * 34
	cam.Start3D2D(pos, Angle(0, EyeAngles().y - 90, 90), H.PanelScale(EyePos():Distance(pos), 0.14, 500))
		surface.SetDrawColor(8, 16, 24, 185 * alpha)
		surface.DrawRect(-w / 2, -h, w, h)
		surface.SetDrawColor(warn[1], warn[2], warn[3], 255 * alpha)
		surface.DrawRect(-w / 2, -h, w, 4)
		draw.SimpleText(string.format("ENEMY INTEL ON YOU   level %d", intel.Level or 1), "TW_HoloSmall", 0, -h + 24,
			Color(warn[1], warn[2], warn[3], 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		draw.SimpleText(tostring(intel.Status or ""), "TW_HoloMid", 0, -h + 68, Color(255, 255, 255, 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		for i, line in ipairs(lines) do
			draw.SimpleText(line, "TW_HoloSmall", 0, -h + 78 + i * 34, Color(light[1], light[2], light[3], 255 * alpha), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
		end
	cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables", "TW_Rival", function(depth, skybox, skybox3D)
	if skybox or skybox3D or not (H and Intel and Intel.Root and Intel.Size) or CurTime() - At > STALE then return end
	if TW.Cam and TW.Cam.Live and TW.Cam.Live() then return end -- nothing of ours in the battle cam's picture
	if GetConVar("tw_hud") and not GetConVar("tw_hud"):GetBool() then return end
	local mode = Readout:GetInt()
	if mode < 1 then return end
	local seated = mode < 2 and LocalPlayer():InVehicle()
	if seated and CurTime() - ChangedAt > CARD_S then return end
	local root = Entity(Intel.Root)
	if not IsValid(root) then return end
	local size = Intel.Size
	local calm = H.Calm and H.Calm()
	local alpha = H.Flicker(7, CurTime(), calm)
	local centre = root:LocalToWorld(Vector(size.x, size.y, size.z))
	local fwd = root:LocalToWorld(Vector(size.Fx, size.Fy, 0)) - root:GetPos()
	fwd.z = 0
	fwd:Normalize()
	local right = Vector(fwd.y, -fwd.x, 0)
	local side = right:Dot(EyePos() - centre) >= 0 and right or -right -- the side plate hangs on the side being looked at
	if seated then
		local at = EyePos() - centre
		local inside = math.abs(fwd:Dot(at)) < size.Along and math.abs(right:Dot(at)) < size.Across and math.abs(at.z) < size.Height / 2 + 30
		if inside then return end
		cam.IgnoreZ(true)
		Card(centre + side * (size.Across + 30), Intel, alpha)
		cam.IgnoreZ(false)
		return
	end
	local out = { front = fwd * (size.Along + 40), side = side * (size.Across + 40), rear = -fwd * (size.Along + 40) }
	cam.IgnoreZ(true)
	for _, face in ipairs(FACES) do
		local pos = centre + out[face]
		local mm = Intel.Faces and Intel.Faces[face]
		local weak = Intel.Weak == face
		local colour = not mm and UNKNOWN or weak and { 255, 70, 60 } or H.LIGHT
		local pulse = weak and not calm and 0.75 + 0.25 * math.sin(CurTime() * 6) or 1
		if mm then
			render.DrawLine(centre, pos, Color(colour[1], colour[2], colour[3], 120 * alpha), false)
		end
		local heat = mm and Intel.Heat and Intel.Heat[face]
		heat = heat and heat > mm * 1.15 and string.format("HEAT %.0f", heat) or nil -- said only where it tells him more
		Plate(pos, weak and (face:upper() .. "  WEAK") or face:upper(), mm and string.format("%.0f mm", mm) or "?", colour, alpha * pulse, heat)
	end
	Panel(centre + Vector(0, 0, size.Height / 2 + 50), Intel, min(1, max(0, alpha)))
	cam.IgnoreZ(false)
end)
