-- Distant war, client side (dev/docs/AMBIENCE.md; events from sv_ambience.lua). A gun firing, a vehicle dying or a squad
-- firefight beyond earshot shows as a brief flash where it happened (light arrives at once) and is heard after the real
-- sound delay (distance / 343 m/s) as a directional rumble: further and bigger is deeper and quieter. Only HL2 sounds
-- every client has. Cost: per event one table and one sound; per frame, with nothing pending, two length checks.

PB = PB or {}
local Var = PB.ClientCV.Ambience

local SOUND_SPEED = 13504 -- u/s (343 m/s at 1 u = 1 in)
local CUE_DIST = 500      -- the sound is placed this far toward the event: directional, never attenuated away
local FADE_DIST = 40000   -- quiet and deep by here
local MAX_PENDING, MAX_FLASH, RIFLE_GAP = 32, 8, 2.5

local GUN = {}
for I = 1, 9 do GUN[I] = "ambient/explosions/explode_" .. I .. ".wav" end
local DEATH = { "weapons/mortar/mortar_explode1.wav", "weapons/mortar/mortar_explode2.wav", "weapons/mortar/mortar_explode3.wav",
	"ambient/explosions/explode_4.wav", "ambient/explosions/explode_7.wav" }
local RUBBLE = {}
for I = 1, 5 do RUBBLE[I] = "ambient/levels/streetwar/building_rubble" .. I .. ".wav" end
local RIFLES = {}
for I = 1, 19 do RIFLES[I] = "ambient/levels/streetwar/city_battle" .. I .. ".wav" end

local Pending, Flashes = {}, {}
local LastRifles = -99
local GLOW = Material("sprites/light_glow02_add")
local FPos, CuePos = Vector(), Vector()
local FCol = Color(255, 210, 150, 255)
local random, floor, Clamp, sqrt = math.random, math.floor, math.Clamp, math.sqrt

local function Play(e)
	local eye = EyePos()
	local dx, dy, dz = e.X - eye.x, e.Y - eye.y, e.Z - eye.z
	local d = sqrt(dx * dx + dy * dy + dz * dz)
	if d < 1 then return end
	local far = Clamp(d / FADE_DIST, 0, 1)
	local snd, vol, pitch
	if e.K == 1 then
		snd, vol, pitch = DEATH[random(#DEATH)], 1 - 0.6 * far, 85 - far * 25
	elseif e.K == 2 then
		local now = RealTime()
		if now - LastRifles < RIFLE_GAP then return end -- one distant firefight bed at a time
		LastRifles = now
		snd, vol, pitch = RIFLES[random(#RIFLES)], 0.55 - 0.35 * far, 100 - far * 10
	else
		snd, vol, pitch = GUN[random(#GUN)], (0.4 + e.S * 0.15) * (1 - 0.7 * far), 100 - e.S * 8 - far * 30
	end
	CuePos:SetUnpacked(eye.x + dx / d * CUE_DIST, eye.y + dy / d * CUE_DIST, eye.z + dz / d * CUE_DIST)
	sound.Play(snd, CuePos, 75, Clamp(floor(pitch), 50, 120), Clamp(vol, 0.05, 1))
	if e.K == 1 and d < FADE_DIST * 0.5 then
		local rub = { X = e.X, Y = e.Y, Z = e.Z, K = 3, At = RealTime() + 0.6 + random() * 0.6 }
		if #Pending < MAX_PENDING then Pending[#Pending + 1] = rub end
	end
end

local function PlayRubble(e)
	local eye = EyePos()
	local dx, dy, dz = e.X - eye.x, e.Y - eye.y, e.Z - eye.z
	local d = math.max(sqrt(dx * dx + dy * dy + dz * dz), 1)
	CuePos:SetUnpacked(eye.x + dx / d * CUE_DIST, eye.y + dy / d * CUE_DIST, eye.z + dz / d * CUE_DIST)
	sound.Play(RUBBLE[random(#RUBBLE)], CuePos, 70, 90, Clamp(0.4 * (1 - d / FADE_DIST), 0.05, 0.4))
end

-- Capture stingers (sv_ambience.lua Sting): a radio click around a tone. 1 your side took a zone, 2 your side lost one,
-- 3 a zone near you changed hands. HL2 sounds only.
local StingVar = PB.ClientCV.Stingers
local STING = {
	[1] = { "npc/combine_soldier/vo/on1.wav", "buttons/blip1.wav", 115, 0.55, "npc/combine_soldier/vo/off1.wav" },
	[2] = { "npc/combine_soldier/vo/on2.wav", "ambient/alarms/warningbell1.wav", 100, 0.35, "npc/combine_soldier/vo/off2.wav" },
	[3] = { nil, "buttons/blip1.wav", 90, 0.25, nil },
}
net.Receive(PB.Net.Zone, function()
	local s = STING[net.ReadUInt(2)]
	if not s or not StingVar:GetBool() then return end
	if s[1] then surface.PlaySound(s[1]) end
	timer.Simple(s[1] and 0.18 or 0, function()
		local ply = LocalPlayer()
		if IsValid(ply) then ply:EmitSound(s[2], 75, s[3], s[4], CHAN_STATIC) end
	end)
	if s[5] then timer.Simple(0.9, function() surface.PlaySound(s[5]) end) end
end)

-- Radio barks from the player's own side (sv_ambience.lua A.Bark): a squelch, an HL2 radio line, a squelch.
local RadioVar = PB.ClientCV.Radio
local BARK = {
	[1] = { "npc/combine_soldier/vo/contact.wav", "npc/combine_soldier/vo/contactconfim.wav", "npc/combine_soldier/vo/engaging.wav", "npc/combine_soldier/vo/targetmyradial.wav" },
	[2] = { "npc/combine_soldier/vo/onedown.wav", "npc/combine_soldier/vo/heavyresistance.wav", "npc/combine_soldier/vo/overwatchrequestreinforcement.wav" },
	[3] = { "npc/combine_soldier/vo/displace.wav", "npc/combine_soldier/vo/displace2.wav" },
}
net.Receive(PB.Net.Bark, function()
	local lines = BARK[net.ReadUInt(2)]
	if not lines or not RadioVar:GetBool() then return end
	surface.PlaySound("npc/combine_soldier/vo/on" .. math.random(1, 2) .. ".wav")
	local line = lines[math.random(#lines)]
	timer.Simple(0.2, function()
		local ply = LocalPlayer()
		if IsValid(ply) then ply:EmitSound(line, 75, 100, 0.6, CHAN_STATIC) end
	end)
	timer.Simple(2.2, function() surface.PlaySound("npc/combine_soldier/vo/off" .. math.random(1, 3) .. ".wav") end)
end)

net.Receive(PB.Net.Amb, function()
	local n = net.ReadUInt(3)
	local on = Var:GetBool()
	local eye, now = EyePos(), RealTime()
	for _ = 1, n do
		local x, y, z = net.ReadInt(16) * 2, net.ReadInt(16) * 2, net.ReadInt(16) * 2
		local k, s = net.ReadUInt(2), net.ReadUInt(2)
		if on then
			local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
			local d = sqrt(dx * dx + dy * dy + dz * dz)
			if #Pending < MAX_PENDING then Pending[#Pending + 1] = { X = x, Y = y, Z = z, K = k, S = s, At = now + d / SOUND_SPEED } end
			if k ~= 2 and #Flashes < MAX_FLASH then Flashes[#Flashes + 1] = { X = x, Y = y, Z = z, S = s, Death = k == 1, T = now } end
		end
	end
end)

hook.Add("Think", "PB_Ambience", function()
	local n = #Pending
	if n == 0 then return end
	local now = RealTime()
	for i = n, 1, -1 do
		local e = Pending[i]
		if now >= e.At then
			table.remove(Pending, i)
			if e.K == 3 then PlayRubble(e) else Play(e) end
		end
	end
end)

hook.Add("PostDrawTranslucentRenderables", "PB_AmbienceFlash", function(_, skybox, skybox3D)
	if skybox or skybox3D or #Flashes == 0 then return end
	local now = RealTime()
	render.SetMaterial(GLOW)
	for i = #Flashes, 1, -1 do
		local f = Flashes[i]
		local life = f.Death and 0.4 or 0.12
		local age = now - f.T
		if age > life then
			table.remove(Flashes, i)
		else
			local k = 1 - age / life
			local size = (f.Death and 1100 or 260 + f.S * 180) * (0.6 + 0.4 * k)
			FPos:SetUnpacked(f.X, f.Y, f.Z + (f.Death and 80 or 40))
			FCol.a = 255 * k
			render.DrawSprite(FPos, size, size, FCol)
		end
	end
end)

-- Battle cam (sv_ambience.lua ActionTick, Global2 PB_Action / PB_ActionWhat): pb_battlecam toggles a slow orbit around
-- the war's action, and while dead (pb_battlecam_dead 1) it shows the fight until respawn. Walls pull the camera in;
-- it eases between targets. Reused vectors: nothing is allocated per frame but the view angle.
local CAM_DIST, CAM_UP, CAM_SPIN, CAM_EASE = 900, 320, 6, 2.5
local CamOn, CamLive = false, false
local CamPos, CamAim, CamWant, CamDir, CamFrom = Vector(), Vector(), Vector(), Vector(), Vector()
local CamTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local CamView, CAM_GOLD = {}, Color(255, 220, 90)
concommand.Add("pb_battlecam", function() CamOn = not CamOn end, nil, "Toggle the battle cam: a camera that follows the war's hottest fight.")

local function Ease(v, x, y, z, k) v:SetUnpacked(v.x + (x - v.x) * k, v.y + (y - v.y) * k, v.z + (z - v.z) * k) end

hook.Add("CalcView", "PB_BattleCam", function(lp, _, _, fov)
	local t = (CamOn or (not lp:Alive() and PB.ClientCV.BattleCamDead:GetBool())) and GetGlobal2Entity("PB_Action", NULL)
	if not (t and IsValid(t)) then CamLive = false return end
	local c = t:WorldSpaceCenter()
	local yaw = math.rad(RealTime() * CAM_SPIN)
	CamWant:SetUnpacked(c.x + math.cos(yaw) * CAM_DIST, c.y + math.sin(yaw) * CAM_DIST, c.z + CAM_UP)
	CamFrom:SetUnpacked(c.x, c.y, c.z + 60)
	CamTr.start, CamTr.endpos = CamFrom, CamWant
	util.TraceLine(CamTr)
	local o = CamTr.output
	if o.Hit then CamWant:SetUnpacked(o.HitPos.x + o.HitNormal.x * 24, o.HitPos.y + o.HitNormal.y * 24, o.HitPos.z + o.HitNormal.z * 24) end
	if not CamLive then
		CamLive = true
		CamPos:SetUnpacked(CamWant.x, CamWant.y, CamWant.z)
		CamAim:SetUnpacked(c.x, c.y, c.z)
	else
		local k = math.min(FrameTime() * CAM_EASE, 1)
		Ease(CamPos, CamWant.x, CamWant.y, CamWant.z, k)
		Ease(CamAim, c.x, c.y, c.z, math.min(k * 2, 1))
	end
	CamDir:SetUnpacked(CamAim.x - CamPos.x, CamAim.y - CamPos.y, CamAim.z - CamPos.z)
	CamView.origin, CamView.angles, CamView.fov, CamView.drawviewer = CamPos, CamDir:Angle(), fov, true
	return CamView
end)

hook.Add("HUDPaint", "PB_BattleCamLabel", function()
	if not CamLive then return end
	local what = GetGlobal2String("PB_ActionWhat", "")
	draw.SimpleTextOutlined(PB.L("hud.battlecam", "BATTLE CAM  %s", what), "DermaLarge", ScrW() / 2, ScrH() - 120, CAM_GOLD, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 2, color_black)
	if CamOn then draw.SimpleText(PB.L("hud.battlecam_exit", "pb_battlecam to leave"), "DermaDefault", ScrW() / 2, ScrH() - 92, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER) end
end)
