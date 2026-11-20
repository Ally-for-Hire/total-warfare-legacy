-- Distant war, client side (docs/AMBIENCE.md; events from sv_ambience.lua). A gun firing, a vehicle dying or a squad
-- firefight beyond earshot shows as a brief flash where it happened (light arrives at once) and is heard after the real
-- sound delay (distance / 343 m/s) as a directional rumble: further and bigger is deeper and quieter. Only HL2 sounds
-- every client has. Cost: per event one table and one sound; per frame, with nothing pending, two length checks.

PB = PB or {}
local Var = CreateClientConVar("pb_ambience", "1", true, true, "Hear and see distant PB battles (directional, delayed by the speed of sound).")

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

local function Play(E)
	local Eye = EyePos()
	local Dx, Dy, Dz = E.X - Eye.x, E.Y - Eye.y, E.Z - Eye.z
	local D = sqrt(Dx * Dx + Dy * Dy + Dz * Dz)
	if D < 1 then return end
	local Far = Clamp(D / FADE_DIST, 0, 1)
	local Snd, Vol, Pitch
	if E.K == 1 then
		Snd, Vol, Pitch = DEATH[random(#DEATH)], 1 - 0.6 * Far, 85 - Far * 25
	elseif E.K == 2 then
		local Now = RealTime()
		if Now - LastRifles < RIFLE_GAP then return end -- one distant firefight bed at a time
		LastRifles = Now
		Snd, Vol, Pitch = RIFLES[random(#RIFLES)], 0.55 - 0.35 * Far, 100 - Far * 10
	else
		Snd, Vol, Pitch = GUN[random(#GUN)], (0.4 + E.S * 0.15) * (1 - 0.7 * Far), 100 - E.S * 8 - Far * 30
	end
	CuePos:SetUnpacked(Eye.x + Dx / D * CUE_DIST, Eye.y + Dy / D * CUE_DIST, Eye.z + Dz / D * CUE_DIST)
	sound.Play(Snd, CuePos, 75, Clamp(floor(Pitch), 50, 120), Clamp(Vol, 0.05, 1))
	if E.K == 1 and D < FADE_DIST * 0.5 then
		local Rub = { X = E.X, Y = E.Y, Z = E.Z, K = 3, At = RealTime() + 0.6 + random() * 0.6 }
		if #Pending < MAX_PENDING then Pending[#Pending + 1] = Rub end
	end
end

local function PlayRubble(E)
	local Eye = EyePos()
	local Dx, Dy, Dz = E.X - Eye.x, E.Y - Eye.y, E.Z - Eye.z
	local D = math.max(sqrt(Dx * Dx + Dy * Dy + Dz * Dz), 1)
	CuePos:SetUnpacked(Eye.x + Dx / D * CUE_DIST, Eye.y + Dy / D * CUE_DIST, Eye.z + Dz / D * CUE_DIST)
	sound.Play(RUBBLE[random(#RUBBLE)], CuePos, 70, 90, Clamp(0.4 * (1 - D / FADE_DIST), 0.05, 0.4))
end

-- Capture stingers (sv_ambience.lua Sting): a radio click around a tone. 1 your side took a zone, 2 your side lost one,
-- 3 a zone near you changed hands. HL2 sounds only.
local StingVar = CreateClientConVar("pb_stingers", "1", true, true, "Radio stinger when your side takes or loses a zone.")
local STING = {
	[1] = { "npc/combine_soldier/vo/on1.wav", "buttons/blip1.wav", 115, 0.55, "npc/combine_soldier/vo/off1.wav" },
	[2] = { "npc/combine_soldier/vo/on2.wav", "ambient/alarms/warningbell1.wav", 100, 0.35, "npc/combine_soldier/vo/off2.wav" },
	[3] = { nil, "buttons/blip1.wav", 90, 0.25, nil },
}
net.Receive(PB.Net.Zone, function()
	local S = STING[net.ReadUInt(2)]
	if not S or not StingVar:GetBool() then return end
	if S[1] then surface.PlaySound(S[1]) end
	timer.Simple(S[1] and 0.18 or 0, function()
		local Ply = LocalPlayer()
		if IsValid(Ply) then Ply:EmitSound(S[2], 75, S[3], S[4], CHAN_STATIC) end
	end)
	if S[5] then timer.Simple(0.9, function() surface.PlaySound(S[5]) end) end
end)

-- Radio barks from the player's own side (sv_ambience.lua A.Bark): a squelch, an HL2 radio line, a squelch.
local RadioVar = CreateClientConVar("pb_radio", "1", true, true, "Hear your side's radio (contact, unit down, displacing).")
local BARK = {
	[1] = { "npc/combine_soldier/vo/contact.wav", "npc/combine_soldier/vo/contactconfim.wav", "npc/combine_soldier/vo/engaging.wav", "npc/combine_soldier/vo/targetmyradial.wav" },
	[2] = { "npc/combine_soldier/vo/onedown.wav", "npc/combine_soldier/vo/heavyresistance.wav", "npc/combine_soldier/vo/overwatchrequestreinforcement.wav" },
	[3] = { "npc/combine_soldier/vo/displace.wav", "npc/combine_soldier/vo/displace2.wav" },
}
net.Receive(PB.Net.Bark, function()
	local Lines = BARK[net.ReadUInt(2)]
	if not Lines or not RadioVar:GetBool() then return end
	surface.PlaySound("npc/combine_soldier/vo/on" .. math.random(1, 2) .. ".wav")
	local Line = Lines[math.random(#Lines)]
	timer.Simple(0.2, function()
		local Ply = LocalPlayer()
		if IsValid(Ply) then Ply:EmitSound(Line, 75, 100, 0.6, CHAN_STATIC) end
	end)
	timer.Simple(2.2, function() surface.PlaySound("npc/combine_soldier/vo/off" .. math.random(1, 3) .. ".wav") end)
end)

net.Receive(PB.Net.Amb, function()
	local N = net.ReadUInt(3)
	local On = Var:GetBool()
	local Eye, Now = EyePos(), RealTime()
	for _ = 1, N do
		local X, Y, Z = net.ReadInt(16) * 2, net.ReadInt(16) * 2, net.ReadInt(16) * 2
		local K, S = net.ReadUInt(2), net.ReadUInt(2)
		if On then
			local Dx, Dy, Dz = X - Eye.x, Y - Eye.y, Z - Eye.z
			local D = sqrt(Dx * Dx + Dy * Dy + Dz * Dz)
			if #Pending < MAX_PENDING then Pending[#Pending + 1] = { X = X, Y = Y, Z = Z, K = K, S = S, At = Now + D / SOUND_SPEED } end
			if K ~= 2 and #Flashes < MAX_FLASH then Flashes[#Flashes + 1] = { X = X, Y = Y, Z = Z, S = S, Death = K == 1, T = Now } end
		end
	end
end)

hook.Add("Think", "PB_Ambience", function()
	local N = #Pending
	if N == 0 then return end
	local Now = RealTime()
	for I = N, 1, -1 do
		local E = Pending[I]
		if Now >= E.At then
			table.remove(Pending, I)
			if E.K == 3 then PlayRubble(E) else Play(E) end
		end
	end
end)

hook.Add("PostDrawTranslucentRenderables", "PB_AmbienceFlash", function(_, Skybox, Skybox3D)
	if Skybox or Skybox3D or #Flashes == 0 then return end
	local Now = RealTime()
	render.SetMaterial(GLOW)
	for I = #Flashes, 1, -1 do
		local F = Flashes[I]
		local Life = F.Death and 0.4 or 0.12
		local Age = Now - F.T
		if Age > Life then
			table.remove(Flashes, I)
		else
			local K = 1 - Age / Life
			local Size = (F.Death and 1100 or 260 + F.S * 180) * (0.6 + 0.4 * K)
			FPos:SetUnpacked(F.X, F.Y, F.Z + (F.Death and 80 or 40))
			FCol.a = 255 * K
			render.DrawSprite(FPos, Size, Size, FCol)
		end
	end
end)
