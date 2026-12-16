-- Air traffic, client side (flights from sv_air.lua). Each flight is a client model on a fixed path: it climbs from its
-- base to cruise height over the first CLIMB units, flies straight over the zone and on for BEYOND units, then is gone.
-- Its engine loop is heard from far away, and its engine glow and blinking beacon are drawn without fog so it is
-- spotted through a hazy map's murk before the hull resolves; both sit on the model's own attachments (thrusters,
-- rotor), read once at spawn as offsets and placed from the hull each frame (a hull fogged out or off screen stops
-- updating its bones, and lights read from them were left behind). Past LIGHT_PROXY a light is drawn nearer on the same
-- line, so a map's far clip never cuts it off; far beyond it fades. At most MAX_FLIGHTS at once.
TW = TW or {}

local KINDS = {
	[0] = { Model = "models/combine_dropship.mdl", Sound = "npc/combine_gunship/dropship_engine_distant_loop1.wav", Speed = 850, Alt = 900, Pitch = 2,
		Glow = { "FootThruster_L", "FootThruster_R" }, Beacon = "RearThruster_L" },
	[1] = { Model = "models/gunship.mdl", Sound = "npc/combine_gunship/engine_rotor_loop1.wav", Speed = 1050, Alt = 1100, Pitch = 10,
		Glow = { "exhaustl", "exhaustr" }, Beacon = "rotor" },
}
local CLIMB, BEYOND, MAX_FLIGHTS, SOUND_LEVEL = 3000, 9000, 6, 150
local Flights = {}
TW.AirFlights = Flights -- the battle cam films them (cl_battlecam.lua)
local GLOW = Material("sprites/light_glow02_add")
local ENGINE, BEACON = Color(110, 210, 255, 200), Color(255, 50, 30, 255)
local BLINK, BLINK_ON = 1.2, 0.18
local FPos, FAng, LPos = Vector(), Angle(), Vector()
local LIGHT_MOST, LIGHT_FADE_FROM, LIGHT_FADE_TO = 4000, 14000, 24000
local LIGHT_PROXY = LIGHT_MOST -- kept inside the fog's end each frame (a thick fog's far clip comes sooner)
local EngineDraw, BeaconDraw = Color(110, 210, 255, 200), Color(255, 50, 30, 255)

--- Where to draw a light of Size at X, Y, Z seen from Eye: x, y, z, size and strength (0..1). Past LIGHT_PROXY it sits at
--- LIGHT_PROXY on the same line of sight, scaled to the same size on screen; it fades out from FADE_FROM to FADE_TO.
function TW.AirLight(eye, x, y, z, size)
	local dx, dy, dz = x - eye.x, y - eye.y, z - eye.z
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	local k = dist > LIGHT_PROXY and LIGHT_PROXY / dist or 1
	local strength = math.max(0, math.min(1, 1 - (dist - LIGHT_FADE_FROM) / (LIGHT_FADE_TO - LIGHT_FADE_FROM)))
	return eye.x + dx * k, eye.y + dy * k, eye.z + dz * k, size * k, strength
end

local function Smooth(x) x = math.Clamp(x, 0, 1) return x * x * (3 - 2 * x) end

local function Start(flight)
	local kind = KINDS[flight.Kind]
	local ent = ClientsideModel(kind.Model, RENDERGROUP_OPAQUE)
	if not IsValid(ent) then return false end
	local seq = ent:LookupSequence("idle")
	if seq and seq >= 0 then ent:ResetSequence(seq) end
	ent:SetRenderBounds(Vector(-1000, -1000, -400), Vector(1000, 1000, 400))
	flight.Ent = ent
	-- Each light's offset in the model's own space, read once with the model at the origin; a missing one is skipped.
	ent:SetPos(vector_origin)
	ent:SetAngles(angle_zero)
	ent:InvalidateBoneCache()
	ent:SetupBones()
	local function Offset(name)
		local found = ent:LookupAttachment(name)
		local at = found and found > 0 and ent:GetAttachment(found)
		return at and Vector(at.Pos.x, at.Pos.y, at.Pos.z) or nil
	end
	flight.Glow = {}
	for _, name in ipairs(kind.Glow) do flight.Glow[#flight.Glow + 1] = Offset(name) end
	flight.Beacon = Offset(kind.Beacon)
	flight.Snd = CreateSound(ent, kind.Sound)
	if flight.Snd then
		flight.Snd:SetSoundLevel(SOUND_LEVEL)
		flight.Snd:PlayEx(1, 100)
	end
	return true
end

local function Stop(flight)
	if flight.Snd then flight.Snd:Stop() end
	if IsValid(flight.Ent) then flight.Ent:Remove() end
end

net.Receive(TW.Net.Air, function()
	local kind, from, over, delay = net.ReadUInt(2), net.ReadVector(), net.ReadVector(), net.ReadFloat()
	local def = KINDS[kind]
	if not def or #Flights >= MAX_FLIGHTS then return end
	local dx, dy = over.x - from.x, over.y - from.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then dx, dy, len = 1, 0, 1 end
	dx, dy = dx / len, dy / len
	Flights[#Flights + 1] = { Kind = kind, X = from.x, Y = from.y, Z = from.z + 100, DX = dx, DY = dy,
		Height = math.max(from.z, over.z) + def.Alt, Length = len + BEYOND, T0 = RealTime() + math.Clamp(delay, 0, 30),
		Yaw = math.deg(math.atan2(dy, dx)) }
end)

hook.Add("Think", "TW_Air", function()
	local count = #Flights
	if count == 0 then return end
	local now = RealTime()
	for i = count, 1, -1 do
		local flight = Flights[i]
		local def = KINDS[flight.Kind]
		local run = (now - flight.T0) * def.Speed
		if run >= flight.Length then
			Stop(flight)
			table.remove(Flights, i)
		elseif run >= 0 and (flight.Ent or Start(flight)) then
			local climb = Smooth(run / CLIMB)
			FPos:SetUnpacked(flight.X + flight.DX * run, flight.Y + flight.DY * run, flight.Z + (flight.Height - flight.Z) * climb)
			FAng:SetUnpacked(def.Pitch * climb, flight.Yaw, 0)
			flight.Ent:SetPos(FPos)
			flight.Ent:SetAngles(FAng)
			flight.Ent:FrameAdvance()
			flight.Run = run
		end
	end
end)

hook.Add("PostDrawTranslucentRenderables", "TW_Air", function(_, skybox, skybox3D)
	if skybox or skybox3D or #Flights == 0 then return end
	local now, eye = RealTime(), EyePos()
	local fog = render.GetFogMode()
	local _, fogEnd = render.GetFogDistances()
	LIGHT_PROXY = fog == MATERIAL_FOG_NONE and LIGHT_MOST or math.Clamp((tonumber(fogEnd) or LIGHT_MOST) * 0.9, 1000, LIGHT_MOST)
	render.FogMode(MATERIAL_FOG_NONE)
	render.SetMaterial(GLOW)
	local function Light(ent, offset, size, base, draw)
		local at = ent:LocalToWorld(offset)
		local x, y, z, s, strength = TW.AirLight(eye, at.x, at.y, at.z, size)
		if strength <= 0 then return end
		LPos:SetUnpacked(x, y, z)
		draw.a = base.a * strength
		render.DrawSprite(LPos, s, s, draw)
	end
	for i = 1, #Flights do
		local flight = Flights[i]
		local ent = flight.Ent
		if IsValid(ent) and flight.Run and flight.Run >= 0 then
			for _, offset in ipairs(flight.Glow) do Light(ent, offset, 220, ENGINE, EngineDraw) end
			if flight.Beacon and (now + i * 0.37) % BLINK < BLINK_ON then Light(ent, flight.Beacon, 320, BEACON, BeaconDraw) end
		end
	end
	render.FogMode(fog)
end)
