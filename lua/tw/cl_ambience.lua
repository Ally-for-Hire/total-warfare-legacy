-- Distant war, client side (dev/docs/AMBIENCE.md; events from sv_ambience.lua). A gun firing, a vehicle dying or a squad
-- firefight beyond earshot is heard after the real sound delay (distance / 343 m/s) as a directional rumble: further and
-- bigger is deeper and quieter. Sound only: what is seen is what is really there. Only HL2 sounds every client has.
-- Cost: per event one table and one sound; per frame, with nothing pending, one length check.

TW = TW or {}
local ambienceVar = TW.ClientCV.Ambience

local SOUND_SPEED = 13504 -- u/s (343 m/s at 1 u = 1 in)
local CUE_DIST = 500      -- the sound is placed this far toward the event: directional, never attenuated away
local FADE_DIST = 40000   -- quiet and deep by here
local MAX_PENDING, RIFLE_GAP = 32, 2.5

local GUN = {}
for i = 1, 9 do GUN[i] = "ambient/explosions/explode_" .. i .. ".wav" end
local DEATH = { "weapons/mortar/mortar_explode1.wav", "weapons/mortar/mortar_explode2.wav", "weapons/mortar/mortar_explode3.wav",
	"ambient/explosions/explode_4.wav", "ambient/explosions/explode_7.wav" }
local RUBBLE = {}
for i = 1, 5 do RUBBLE[i] = "ambient/levels/streetwar/building_rubble" .. i .. ".wav" end
local RIFLES = {}
for i = 1, 19 do RIFLES[i] = "ambient/levels/streetwar/city_battle" .. i .. ".wav" end

local Pending = {}
local LastRifles = -99
local CuePos = Vector()
local random, floor, Clamp, sqrt = math.random, math.floor, math.Clamp, math.sqrt

local function Play(event)
	local eye = EyePos()
	local dx, dy, dz = event.X - eye.x, event.Y - eye.y, event.Z - eye.z
	local dist = sqrt(dx * dx + dy * dy + dz * dz)
	if dist < 1 then return end
	local far = Clamp(dist / FADE_DIST, 0, 1)
	local snd, vol, pitch
	if event.K == 1 then
		snd, vol, pitch = DEATH[random(#DEATH)], 1 - 0.6 * far, 85 - far * 25
	elseif event.K == 2 then
		local now = RealTime()
		if now - LastRifles < RIFLE_GAP then return end -- one distant firefight bed at a time
		LastRifles = now
		snd, vol, pitch = RIFLES[random(#RIFLES)], 0.55 - 0.35 * far, 100 - far * 10
	else
		snd, vol, pitch = GUN[random(#GUN)], (0.4 + event.S * 0.15) * (1 - 0.7 * far), 100 - event.S * 8 - far * 30
	end
	CuePos:SetUnpacked(eye.x + dx / dist * CUE_DIST, eye.y + dy / dist * CUE_DIST, eye.z + dz / dist * CUE_DIST)
	sound.Play(snd, CuePos, 75, Clamp(floor(pitch), 50, 120), Clamp(vol, 0.05, 1))
	if event.K == 1 and dist < FADE_DIST * 0.5 then
		local rub = { X = event.X, Y = event.Y, Z = event.Z, K = 3, At = CurTime() + 0.6 + random() * 0.6 }
		if #Pending < MAX_PENDING then Pending[#Pending + 1] = rub end
	end
end

local function PlayRubble(event)
	local eye = EyePos()
	local dx, dy, dz = event.X - eye.x, event.Y - eye.y, event.Z - eye.z
	local dist = math.max(sqrt(dx * dx + dy * dy + dz * dz), 1)
	CuePos:SetUnpacked(eye.x + dx / dist * CUE_DIST, eye.y + dy / dist * CUE_DIST, eye.z + dz / dist * CUE_DIST)
	sound.Play(RUBBLE[random(#RUBBLE)], CuePos, 70, 90, Clamp(0.4 * (1 - dist / FADE_DIST), 0.05, 0.4))
end

-- Radio barks from the player's own side (sv_ambience.lua A.Bark): a squelch, an HL2 radio line, a squelch.
local RadioVar = TW.ClientCV.Radio
local BARK = {
	[1] = { "npc/combine_soldier/vo/contact.wav", "npc/combine_soldier/vo/contactconfim.wav", "npc/combine_soldier/vo/engaging.wav", "npc/combine_soldier/vo/targetmyradial.wav" },
	[2] = { "npc/combine_soldier/vo/onedown.wav", "npc/combine_soldier/vo/heavyresistance.wav", "npc/combine_soldier/vo/overwatchrequestreinforcement.wav" },
	[3] = { "npc/combine_soldier/vo/displace.wav", "npc/combine_soldier/vo/displace2.wav" },
}
net.Receive(TW.Net.Bark, function()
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

net.Receive(TW.Net.Amb, function()
	local count = net.ReadUInt(3)
	local on = ambienceVar:GetBool()
	local eye, now = EyePos(), CurTime() -- sound travels in the war's time
	for _ = 1, count do
		local x, y, z = net.ReadInt(16) * 2, net.ReadInt(16) * 2, net.ReadInt(16) * 2
		local kind, style = net.ReadUInt(2), net.ReadUInt(2)
		if on then
			local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
			local dist = sqrt(dx * dx + dy * dy + dz * dz)
			if #Pending < MAX_PENDING then Pending[#Pending + 1] = { X = x, Y = y, Z = z, K = kind, S = style, At = now + dist / SOUND_SPEED } end
		end
	end
end)

hook.Add("Think", "TW_Ambience", function()
	local count = #Pending
	if count == 0 then return end
	local now = CurTime()
	for i = count, 1, -1 do
		local event = Pending[i]
		if now >= event.At then
			table.remove(Pending, i)
			if event.K == 3 then PlayRubble(event) else Play(event) end
		end
	end
end)

-- A hot reload from the version that drew far flashes, tracers and smoke columns.
hook.Remove("PostDrawTranslucentRenderables", "TW_AmbienceFlash")
