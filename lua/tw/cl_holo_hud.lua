-- The projected HUD (tw_hud_holo 1), drawn with cl_holo.lua's look. In the world: a plate over each base, beamed up
-- from a projector on the base (whose faint breathing light stays at every distance), and a card over the vehicle you
-- aim at. Resource zones get none: their rigs are built in the world. Each plate's last row carries what the screen
-- used to: its base's alarm, the newest notice (nearest plate only) or the round clock. Flat on the screen only with
-- tw_hud_screen_text 1: the clock, the alarm and the notices. cl_hud.lua keeps the scoreboard and kill feed.
local H = TW.Holo
local CCV = TW.ClientCV
local floor, sqrt, max = math.floor, math.sqrt, math.max
local LIGHT, WARN = H.LIGHT, H.WARN

local NEAR = 3500 -- u: a base this close shows its plate over its projector's light, fading out towards NEAR
local PLATE_UP, PLATE_W, PLATE_H, PLATE_SCALE, PLATE_NEAR = 260, 560, 240, 0.2, 700
local AIM_COS, AIM_RANGE = math.cos(math.rad(4)), 9000
local Corner, Emit, Centre = Vector(), Vector(), Vector()
local Depot = GetConVar("tw_resupply") -- the depot beside each base (sv_resupply.lua)

function H.On() return CCV.Hud:GetBool() and CCV.HudHolo and CCV.HudHolo:GetBool() end
local function Data() return TW.HudData end
local function Tint(col, share) -- a faction colour seen through the projector's light
	return LIGHT[1] + (col.r - LIGHT[1]) * share, LIGHT[2] + (col.g - LIGHT[2]) * share, LIGHT[3] + (col.b - LIGHT[3]) * share
end

-- A panel's beam: from the emitter to the panel's two lower corners, and the emitter's glow unless it has its own.
local function Projector(emitAt, centre, w, h, scale, r, g, b, a, lit)
	local right = EyeAngles():Right()
	right.z = 0
	right:Normalize()
	local halfW, halfH = w / 2 * scale, h / 2 * scale
	for side = -1, 1, 2 do
		Corner:SetUnpacked(centre.x + right.x * halfW * side, centre.y + right.y * halfW * side, centre.z - halfH)
		H.Beam(emitAt, Corner, r, g, b, a * 0.35)
	end
	if not lit then H.Emitter(emitAt, r, g, b, a * 0.8, 24) end
end

-- The projector sits on top of the base itself; its plate hangs PLATE_UP above it.
local function ProjectorAt(ent)
	local pos = ent:GetPos()
	Emit:SetUnpacked(pos.x, pos.y, pos.z + ent:OBBMaxs().z + 4)
	return Emit
end

-- The round clock ("RED LIONS TAKES THE DAY", "3:21"), refreshed four times a second; nil without a running round.
local RoundLabel, RoundAt, RoundSide = "", 0, nil
local function Round(t)
	local roundEnd = GetGlobal2Float("TW_RoundAt", 0)
	local side = GetGlobal2Entity("TW_RoundSide", NULL)
	if roundEnd <= 0 or not IsValid(side) then return end
	if t >= RoundAt or side ~= RoundSide then
		RoundAt, RoundSide = t + 0.25, side
		local left = max(0, roundEnd - t)
		RoundLabel = string.format("%d:%02d", floor(left / 60), floor(left % 60))
	end
	return side, RoundLabel
end
local function SideName(side) return string.upper(TW.L("hud.round_holo", "%s takes the day", side.GetFactionName and side:GetFactionName() or "?")) end

-- This base is the one whose alarm the player hears (sv_strike.lua: TW_Alarm until, TW_AlarmBase which).
local function Alarmed(ent, t)
	local lp = LocalPlayer()
	return IsValid(lp) and t < lp:GetNW2Float("TW_Alarm", 0) and lp:GetNW2Entity("TW_AlarmBase", NULL) == ent
end

-- The plate's last row: the alarm, else the notice it carries, else the clock.
local function Status(ent, notice, t, x, y, a)
	if Alarmed(ent, t) then
		local beat = H.Calm() and 1 or (0.6 + 0.4 * math.abs(math.sin(t * 2.2)))
		H.Text(TW.L("hud.alarm", "BASE UNDER ATTACK"), "TW_HoloMid", x, y, WARN[1], WARN[2], WARN[3], a * beat)
		return
	end
	if notice then
		local seen = H.NoticeAlpha(notice, t)
		H.Text(string.upper(notice.Title) .. ":  " .. notice.Text, "TW_HoloSmall", x, y, LIGHT[1], LIGHT[2], LIGHT[3], a * seen)
		if notice.Share then H.Bar(x, y + 30, PLATE_W - 52, notice.Share, LIGHT[1], LIGHT[2], LIGHT[3], a * seen) end
		return
	end
	local side, label = Round(t)
	if side then H.Text(SideName(side) .. "   " .. label, "TW_HoloSmall", x, y, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.75) end
end

local function BasePlate(bs, i, ent, dist, t, share, notice)
	local seed = i * 7.1
	local a = 255 * H.Flicker(seed, t, H.Calm()) * share
	local r, g, b = Tint(bs.Col[i], 0.45)
	local scale = H.PanelScale(dist, PLATE_SCALE, PLATE_NEAR)
	local emit = ProjectorAt(ent)
	Centre:SetUnpacked(emit.x, emit.y, emit.z + PLATE_UP + PLATE_H / 2 * scale)
	a = a * H.Seen(ent, ent, Centre)
	if a < 1 then return end
	Projector(emit, Centre, PLATE_W, PLATE_H, scale, r, g, b, a, true)
	local shift, band = H.Tear(seed, t, H.Calm())
	local cells = bs.Cells[i]
	H.Begin3D(Centre, scale, true)
		H.Plate(PLATE_W, PLATE_H, r, g, b, a, t)
		local top = -PLATE_H / 2 + 14
		local x = -PLATE_W / 2 + 26 + (band < 0.5 and shift or 0)
		H.Text(bs.Name[i] or "?", "TW_HoloBig", x, top, r, g, b, a)
		if bs.Force[i] and bs.Force[i] ~= "" then H.Text(string.upper(bs.Force[i]), "TW_HoloSmall", PLATE_W / 2 - 26, top + 10, r, g, b, a * 0.8, 2) end
		if cells then
			local line = TW.L("hud.base_line", "SUPPLY %s   VEHICLES %s   MAP %s", cells[1], cells[3], cells[4])
			H.Text(line, "TW_HoloMid", x + (band >= 0.5 and shift or 0), top + 70, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.85)
		end
		if Depot and Depot:GetBool() then
			H.Text(TW.L("hud.depot_holo", "DEPOT: park here to repair, rearm and refuel"), "TW_HoloSmall", x, top + 108, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.6)
		end
		Status(ent, notice, t, x, top + 150, a)
		H.Text(TW.L("hud.dist_m", "%d m", floor(dist * 0.0254)), "TW_HoloSmall", PLATE_W / 2 - 26, PLATE_H / 2 - 38, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.6, 2)
	H.End3D()
end

-- Every base's projector: one faint light breathing on top of the base, always on, the same at every distance (its
-- size grows with distance so it stays a point you can find). Near, the plate is drawn from it; far, it is all there
-- is. Nothing pops: only the plate fades.
local function ProjectorLight(bs, i, ent, dist, t)
	local r, g, b = Tint(bs.Col[i], 0.55)
	local a = 110 * H.Pulse(i * 7.1, t, H.Calm())
	if Alarmed(ent, t) then -- the alarm reads from any distance: the light turns warning-amber and beats
		r, g, b = WARN[1], WARN[2], WARN[3]
		a = 170 * (H.Calm() and 1 or (0.55 + 0.45 * math.abs(math.sin(t * 2.2))))
	end
	H.Emitter(ProjectorAt(ent), r, g, b, a, max(24, dist * 0.014))
end

-- The vehicle nearest the line of sight within AIM_COS: its marker index and distance.
local function Aimed(us, eye, aim)
	local best, bestDot, bestDist = nil, AIM_COS, 0
	for i = 1, us.N do
		local ent = us.E[i]
		local x, y, z = us.X[i], us.Y[i], us.Z[i]
		if ent and IsValid(ent) and not ent:IsDormant() then x, y, z = ent:GetPos():Unpack() end
		local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
		local dist = sqrt(dx * dx + dy * dy + dz * dz)
		if dist > 1 and dist < AIM_RANGE then
			local dot = (dx * aim.x + dy * aim.y + dz * aim.z) / dist
			if dot > bestDot then best, bestDot, bestDist = i, dot, dist end
		end
	end
	return best, bestDist
end

local CARD_W, CARD_H = 520, 200
local function AimCard(data, i, dist, t)
	local us, bs = data.Us, data.Bs
	local ent = us.E[i]
	local x, y, z = us.X[i], us.Y[i], us.Z[i]
	if ent and IsValid(ent) and not ent:IsDormant() then x, y, z = ent:GetPos():Unpack() end
	local col = bs.Col[us.B[i]] or color_white
	local r, g, b = Tint(col, 0.5)
	local a = 240 * H.Flicker(i * 3.3 + 50, t, H.Calm())
	local scale = H.PanelScale(dist, 0.16, 1400)
	Emit:SetUnpacked(x, y, z + 60)
	Centre:SetUnpacked(x, y, z + 120 + CARD_H / 2 * scale)
	local live = ent and IsValid(ent) and ent or nil -- a card over a vehicle the client has: drawn whole, hidden by walls
	if live then
		a = a * H.Seen(live, live, Centre)
		if a < 1 then return end
	end
	Projector(Emit, Centre, CARD_W, CARD_H, scale, r, g, b, a)
	H.Begin3D(Centre, scale, live ~= nil)
		H.Plate(CARD_W, CARD_H, r, g, b, a, t)
		local left, top = -CARD_W / 2 + 24, -CARD_H / 2 + 12
		H.Text(string.upper(bs.Name[us.B[i]] or "?"), "TW_HoloMid", left, top, r, g, b, a)
		H.Text(us.Label[i] or "", "TW_HoloBig", left, top + 36, LIGHT[1], LIGHT[2], LIGHT[3], a)
		local hp = us.HP[i] or 0
		local hr, hg, hb = hp > 0.5 and r or WARN[1], hp > 0.5 and g or WARN[2], hp > 0.5 and b or WARN[3]
		H.Bar(left, top + 116, CARD_W - 48, hp, hr, hg, hb, a)
		local state = us.Eng[i] and TW.L("hud.card_engaging", "engaging") or TW.L("hud.card_calm", "no contact")
		H.Text(string.upper(state), "TW_HoloSmall", left, top + 136, us.Eng[i] and WARN[1] or LIGHT[1], us.Eng[i] and WARN[2] or LIGHT[2], us.Eng[i] and WARN[3] or LIGHT[3], a * 0.85)
		H.Text(TW.L("hud.dist_m", "%d m", floor(dist * 0.0254)), "TW_HoloSmall", CARD_W / 2 - 24, top + 136, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.7, 2)
	H.End3D()
end

hook.Add("PostDrawTranslucentRenderables", "TW_HoloWorld", function(_, skybox, skybox3D)
	if skybox or skybox3D or not H.On() then return end
	if TW.Cam and TW.Cam.Live and TW.Cam.Live() then return end -- nothing of the HUD in the show
	local data = Data()
	if not data then return end
	local eye, t = EyePos(), CurTime()
	local bs = data.Bs
	local fog = render.GetFogMode()
	render.FogMode(MATERIAL_FOG_NONE) -- the projection is light: the marsh's fog does not grey it out
	local nearest, nearestDist = nil, NEAR -- the plate that carries the newest notice
	for i = 1, bs and bs.N or 0 do
		local ent = Entity(bs.Ent[i])
		if IsValid(ent) and bs.Col[i] then
			local dist = ent:GetPos():Distance(eye)
			if dist < nearestDist then nearest, nearestDist = i, dist end
		end
	end
	local notice = H.NoticeLatest and H.NoticeLatest(t)
	for i = 1, bs and bs.N or 0 do
		local ent = Entity(bs.Ent[i])
		if IsValid(ent) and bs.Col[i] then
			local dist = ent:GetPos():Distance(eye)
			local plate = H.Handover(dist, NEAR)
			if plate > 0 then BasePlate(bs, i, ent, dist, t, plate, i == nearest and notice or nil) end
			ProjectorLight(bs, i, ent, dist, t)
		end
	end
	if data.Us and data.Us.N > 0 then
		local pick, dist = Aimed(data.Us, eye, EyeVector())
		if pick then AimCard(data, pick, dist, t) end
	end
	render.FogMode(fog)
end)

-- Screen (tw_hud_screen_text 1 only) -------------------------------------------------------------------------------

local function Clock(t)
	local mid, y = ScrW() / 2, 18
	local side, label = Round(t)
	if side then
		local r, g, b = Tint(TW.HudFactionColor and TW.HudFactionColor(side) or color_white, 0.6)
		local a = 235 * H.Flicker(91, t, H.Calm())
		H.Text2D(SideName(side), "TW_SleekCaps", mid, y, r, g, b, a, 1)
		local _, h = H.Text2D(label, "TW_SleekBig", mid, y + 14, LIGHT[1], LIGHT[2], LIGHT[3], a, 1)
		surface.SetDrawColor(r, g, b, a * 0.6)
		surface.DrawRect(mid - 90, y + 16 + h, 180, 1)
		y = y + 30 + h
	end
	local lp = LocalPlayer()
	if IsValid(lp) and t < lp:GetNW2Float("TW_Alarm", 0) then
		local a = 255 * (H.Calm() and 1 or (0.6 + 0.4 * math.abs(math.sin(t * 2.2))))
		H.Text2D(TW.L("hud.alarm", "BASE UNDER ATTACK"), "TW_SleekSmall", mid, y + 4, WARN[1], WARN[2], WARN[3], a, 1)
	end
end

hook.Add("HUDPaint", "TW_HoloScreen", function()
	if not H.On() then return end
	local t = CurTime()
	if H.NoticeTick then H.NoticeTick(t) end
	local screen = CCV.HudScreen and CCV.HudScreen:GetBool()
	if screen then Clock(t) end
	if H.Notices then H.Notices(t, not screen) end -- background jobs pop up either way (tw_task_popups)
end)
