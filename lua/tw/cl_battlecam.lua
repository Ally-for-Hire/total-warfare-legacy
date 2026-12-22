-- The battle cam on screen: tw_battlecam (and, with tw_battlecam_dead 1, while you are dead) puts you on a small drone
-- over the war. It takes off from your eyes and flies from fight to fight without ever cutting; the director
-- (sh_battlecam.lua) picks among the stories the server sends, cl_battlecam_fly.lua flies. The mouse is yours: look
-- anywhere, wheel in and out; left alone a while, the view comes back to the fight. W A S D, Space or Escape leave. It
-- changes nothing about the player, so leaving is just not drawing it. What is drawn over it and how it holds your body:
-- cl_battlecam_screen.lua. Per frame: a few short traces and sums; a blocked shot tries up to 32 more, 4 times a second.
TW = TW or {}
local Cam = TW.Cam
local K = Cam.KIND

local KEEPALIVE, DEATH_DELAY = 2, 2.5
local MINE = 12 -- seconds a view you turned stays yours before it drifts back to the fight
-- Only these leave (and Escape): tabbing away, the Windows key and everything else leave the show running.
local EXIT = { KEY_W, KEY_A, KEY_S, KEY_D, KEY_SPACE, KEY_ESCAPE }
local Fly = Cam.Fly
local Running, RunningAsked = Cam.Watching and Cam.Watching(), Cam.Asked and Cam.Asked() -- this file loaded again mid-show

local On, Dismissed, LiveUntil, ExitAt, DiedAt = false, false, 0, -9, nil
local Stories, Plates, History = {}, {}, { Seen = {}, Count = 0, Barren = {} }
local Drama = { Arcs = {} } -- the storylines being followed
local Shot, Drone, Last, SentAt, DecideAt, ScanAt = nil, nil, 0, 0, 0, 0
local EMPTY_S, BARREN_S, LOOK_R = 2.5, 25, 1500 -- seconds of nothing alive before a place is dropped, and for how long; the look
local Probe = Vector()
local Held, FogEnd = {}, nil
local Eye, Share, Proven = nil, nil, false -- the occlusion query on the subject, its last answer, and whether it ever saw one
local View, Origin, Angles = {}, Vector(), Angle(0, 0, 0)
Cam.Stats = { Frames = 0, Seconds = 0, Worst = 0, Flights = 0 }

-- The viewer's turn (radians, added to the drone's own view) and zoom (a share of its distance).
Cam.User = { Yaw = 0, Pitch = 0, Zoom = 1, At = -99 }
function Cam.Mouse(dx, dy)
	if dx == 0 and dy == 0 then return end
	local user = Cam.User
	user.Yaw, user.Pitch = (user.Yaw - dx * 0.003) % (math.pi * 2), math.Clamp(user.Pitch + dy * 0.003, -1.5, 1.5)
	user.At = RealTime()
end
function Cam.Wheel(step)
	local user = Cam.User
	user.Zoom = math.Clamp(user.Zoom * (step > 0 and 0.85 or 1.18), 0.4, 2.2)
end

--- True while the show has the screen (other HUD code, 2D or world-space, should draw nothing).
function Cam.Live() return RealTime() < LiveUntil end
function Cam.Watching() return On end
local Asked = false
--- True when the viewer started the show themselves (it also starts by itself after a death).
function Cam.Asked() return Asked end
--- What the drone is on ({ Story, At, Arc, Aim, Lens }), or nil.
function Cam.Current() return Shot end
--- The latest headline and when it broke.
function Cam.Flash() return Drama.Flash, Drama.FlashAt end

local function Report()
	if not util.NetworkStringToID or util.NetworkStringToID(Cam.NET_WATCH) == 0 then return end
	net.Start(Cam.NET_WATCH)
	net.WriteBool(On)
	if On then -- the second place stays open too, so what the drone is leaving does not vanish behind it
		net.WriteUInt(Shot and Shot.Story.Id or 0, 16)
		net.WriteUInt(Last, 16)
	end
	net.SendToServer()
	SentAt = CurTime()
end

local function HoldDown() for _, key in ipairs(EXIT) do Held[key] = input.IsButtonDown(key) or nil end end

local function Start(asked)
	Asked = asked == true
	On, Dismissed, Shot, Drone, Last, LiveUntil = true, false, nil, nil, 0, RealTime() + 2 -- hidden from the first moment
	Stories, History.Seen, History.Barren = {}, {}, {}
	Drama = { Arcs = {} }
	Cam.User.Yaw, Cam.User.Pitch, Cam.User.Zoom = 0, 0, 1
	HoldDown() -- whatever is down now does not end it
	Report()
end

local function Leave()
	if not On then return end
	On, Dismissed, Shot, Drone, LiveUntil, ExitAt = false, true, nil, nil, 0, RealTime()
	Report()
end
Cam.Leave = Leave

concommand.Add("tw_battlecam", function()
	if On then Leave() elseif RealTime() - ExitAt > 0.3 then Start(true) end -- the key that left must not start it again
end, nil, "Watch the war from a drone that finds the fighting itself. Mouse looks, wheel zooms; W A S D, Space or Escape leaves.")

net.Receive(Cam.NET_LIST, function()
	local list, plates = {}, {}
	for i = 1, net.ReadUInt(5) do
		list[i] = { Id = net.ReadUInt(16), Kind = net.ReadUInt(4), Score = net.ReadUInt(8), Pos = net.ReadVector(),
			Ent = net.ReadUInt(16), Other = net.ReadUInt(16), Cover = net.ReadUInt(8), Title = net.ReadString(), Sub = net.ReadString(),
			Color = Color(net.ReadUInt(8), net.ReadUInt(8), net.ReadUInt(8)) }
	end
	for i = 1, net.ReadUInt(6) do plates[i] = net.ReadUInt(16) end
	Stories, Plates = list, plates
end)

-- Aircraft fly on the client (cl_air.lua), so their stories are made here, with ids the server never uses.
local AirIds, AirNext = setmetatable({}, { __mode = "k" }), 0
local function AllStories()
	local list = {}
	for i, story in ipairs(Stories) do list[i] = story end
	for _, flight in ipairs(TW.AirFlights or {}) do
		if IsValid(flight.Ent) and flight.Run and flight.Run > 600 and flight.Length - flight.Run > 3000 then
			local id = AirIds[flight]
			if not id then
				AirNext = (AirNext + 1) % 5000
				id = 60000 + AirNext
				AirIds[flight] = id
			end
			list[#list + 1] = { Id = id, Kind = K.Air, Score = 72, Pos = flight.Ent:GetPos(), Air = flight,
				Title = flight.Kind == 0 and "Dropship inbound" or "Gunship on station", Sub = "Overhead", Color = Color(110, 210, 255) }
		end
	end
	return list
end

-- Fills Frame with where the subject is now; an entity out of sight or gone leaves its last known place.
local function Locate(shot)
	local story, f = shot.Story, shot.Frame
	local ent = story.Air and IsValid(story.Air.Ent) and story.Air.Ent or Fly.Visible(story.Ent)
	if ent then
		local center = ent:WorldSpaceCenter()
		local radius = story.Air and 200 or Fly.SizeOf(ent)
		f.X, f.Y, f.Z, f.Radius = center.x, center.y, center.z + (radius > 90 and radius * 0.2 or 0), radius
	else -- a place with nobody to follow: framed wide
		local pos = story.Pos
		f.X, f.Y, f.Z, f.Radius = pos.x, pos.y, pos.z + 36, 220
	end
	shot.Ent, f.Air = ent, story.Air ~= nil
	-- travel, from how far the subject moved: a client gets no usable velocity for a NextBot or a driven hull
	local now = RealTime()
	if shot.Was ~= (ent or false) then
		shot.Was, shot.WasAt, shot.WX, shot.WY, f.VX, f.VY = ent or false, now, f.X, f.Y, 0, 0
	elseif now - shot.WasAt >= 0.25 then
		local span = now - shot.WasAt
		f.VX, f.VY = (f.X - shot.WX) / span, (f.Y - shot.WY) / span
		shot.WasAt, shot.WX, shot.WY = now, f.X, f.Y
	end
	local other = Fly.Visible(story.Other)
	f.OX = nil
	if other and other ~= ent then
		local center = other:WorldSpaceCenter()
		f.OX, f.OY, f.OZ = center.x, center.y, center.z
	end
	f.SX, f.SY, f.SZ = f.X, f.Y, f.Z -- the subject itself: sight lines start here, whatever the camera aims at
	if not story.Air then
		local x, y, z, spread = Cam.Focus(f.X, f.Y, f.Z, shot.Arc, f.OX, f.OY, f.OZ)
		if ent then -- following somebody: look a little past them, at what they face or head for, never off them
			local lead = math.Clamp(f.Radius * 1.2, 90, 300)
			if f.OX then x, y, z = f.OX, f.OY, f.OZ elseif f.VX * f.VX + f.VY * f.VY > 3600 then x, y, z = f.SX + f.VX, f.SY + f.VY, f.SZ end
			local dx, dy = x - f.SX, y - f.SY
			local k = math.min(1, lead / math.max(math.sqrt(dx * dx + dy * dy), 1))
			x, y, z = f.SX + dx * k, f.SY + dy * k, f.SZ + math.Clamp(z - f.SZ, -lead, lead) * k
		end
		f.X, f.Y, f.Z, f.Spread = x, y, z, spread
	end
	f.Cover = (story.Cover or 0) > 0 and story.Pos.z + story.Cover or nil
	f.Reach = math.Clamp((FogEnd or 4000) * 0.55, 900, 2000) -- inside the fog, or the view is a grey wall
end

-- The director's new subject: nothing moves here, the drone only gets somewhere new to be.
local function Switch(story, now)
	History.Count = History.Count + 1
	if Shot then History.LastKind, Last = Shot.Story.Kind, Shot.Story.Id end
	History.Seen[story.Id] = now
	local arc = Drama.Main
	Shot = { Story = story, At = now, Arc = arc and arc.Ids[story.Id] and arc or nil, Frame = Shot and Shot.Frame or {},
		Aim = Shot and Shot.Aim or Vector(), Lens = 68 }
	Shot.Frame.OX, Shot.Frame.Spread = nil, 0
	Locate(Shot)
	if Drone then -- come at it from the side the drone is already on: the short way there
		Drone.Orbit = math.atan2(Drone.Y - Shot.Frame.Y, Drone.X - Shot.Frame.X)
		Drone.Spin, Drone.Climb, Drone.Room, Drone.LookAt = History.Count % 2 == 0 and 1 or -1, 0, 1, 0
		Drone.Shuns = nil
	end
	Share = nil
	Cam.Stats.Flights = Cam.Stats.Flights + 1
	Report()
end

-- Whether anything alive stands near what the drone films: men, or vehicles (ragdolls do not count).
local function Crowded(shot)
	local f = shot.Frame
	Probe:SetUnpacked(f.SX, f.SY, f.SZ)
	for _, ent in ipairs(ents.FindInSphere(Probe, LOOK_R)) do
		if (ent:IsNPC() or ent:IsNextBot()) and not ent:IsDormant() and ent:Health() > 0 then return true end
	end
	for _, index in ipairs(Plates) do
		local plate = Fly.Visible(index)
		if plate and plate:GetPos():DistToSqr(Probe) < LOOK_R * LOOK_R then return true end
	end
	return false
end

-- How much of the subject the last frames really showed, or nil when that cannot be told: nobody to follow, still on
-- the way there, the viewer is looking elsewhere, or this machine has never answered the query.
local function Seen(shot)
	if not (shot.Ent and Drone and Proven) or shot.Story.Air then return nil end
	local f, user = shot.Frame, Cam.User
	if user.Yaw ~= 0 or user.Pitch ~= 0 then return nil end
	local far = math.max(f.Radius * 8, 900) * math.max(user.Zoom, 1)
	if (Drone.X - f.SX) ^ 2 + (Drone.Y - f.SY) ^ 2 + (Drone.Z - f.SZ) ^ 2 > far * far then return nil end
	return Share
end

local function Direct(now)
	if Shot and Drone and Fly.Judge(Shot, Drone, Seen(Shot), now) then History.Barren[Shot.Story.Id] = now + BARREN_S end
	if Shot and not Shot.Story.Air and now >= ScanAt then -- a place with nothing alive near it for a while is dropped
		ScanAt = now + 0.4
		if Crowded(Shot) then
			Shot.EmptyAt = nil
		else
			Shot.EmptyAt = Shot.EmptyAt or now
			if now - Shot.EmptyAt > EMPTY_S then History.Barren[Shot.Story.Id] = now + BARREN_S end
		end
	end
	local stories = {}
	for _, story in ipairs(AllStories()) do
		if (History.Barren[story.Id] or 0) <= now then stories[#stories + 1] = story end
	end
	local current = Shot and Shot.Story
	if current then
		for _, story in ipairs(stories) do
			if story.Id == current.Id then -- fresh words, same subject while it is still there
				if Fly.Visible(current.Ent) then story.Ent = current.Ent end
				Shot.Story, current = story, story
				break
			end
		end
	end
	local pick = Cam.Next(Drama, stories, current, Shot and now - Shot.At or 0, History, now)
	if not pick then return end
	if current and pick.Id == current.Id then Shot.At, History.Seen[pick.Id] = now, now return end
	Switch(pick, now)
end

-- A movement key or Escape ends it. Polled from the keyboard itself, so binds, menus and gamemodes cannot keep it open.
local function Pressed()
	if gui.IsConsoleVisible() or gui.IsGameUIVisible() or not system.HasFocus() or LocalPlayer():IsTyping() then
		HoldDown()
		return false
	end
	for _, key in ipairs(EXIT) do
		if not input.IsButtonDown(key) then Held[key] = nil
		elseif not Held[key] then return true end
	end
	return false
end

hook.Remove("Think", "TW_BattleCamExit")
hook.Add("Think", "TW_BattleCam", function()
	local ply = LocalPlayer()
	if not IsValid(ply) then return end
	local now = RealTime()
	if ply:Alive() then
		if DiedAt then Leave() DiedAt, Dismissed = nil, false end -- a respawn comes back to your own eyes
	elseif not DiedAt then
		DiedAt, Dismissed = now, false
	elseif not On and not Dismissed and now - DiedAt > DEATH_DELAY and TW.ClientCV.BattleCamDead:GetBool() then
		Start()
	end
	if not On then return end
	if Pressed() then Leave() return end
	if now >= DecideAt then
		DecideAt = now + 0.2
		Direct(now)
	end
	-- the server's lease on a watcher is in game seconds (sv_battlecam.lua LEASE), so the keepalive is too
	if CurTime() - SentAt > KEEPALIVE then Report() end
end)

-- The drone starts where your eyes are, looking where you were.
local function TakeOff(origin, angles, f)
	local x, y, z = f.X - 900, f.Y, f.Z + 500
	if origin then x, y, z = origin.x, origin.y, origin.z end
	local yaw, pitch = angles and angles.y or 0, angles and angles.p or 20
	Drone = { X = x, Y = y, Z = z, VX = 0, VY = 0, VZ = 0, Yaw = yaw, Pitch = pitch, Roll = 0, Held = 0, Climb = 0, Room = 1,
		Orbit = math.atan2(y - f.Y, x - f.X), Spin = 1, LookAt = 0, LX = f.X, LY = f.Y, LZ = f.Z }
end

local function Film(now, origin, angles)
	local shot, f = Shot, Shot.Frame
	Locate(shot)
	if not Drone then TakeOff(origin, angles, f) end
	local d, user = Drone, Cam.User
	local dt = math.min(RealFrameTime(), 0.05)
	if now - user.At > MINE and (user.Yaw ~= 0 or user.Pitch ~= 0) then
		local back = 1 - math.exp(-0.8 * dt)
		user.Yaw = (user.Yaw - ((user.Yaw + math.pi) % (math.pi * 2) - math.pi) * back) % (math.pi * 2)
		user.Pitch = user.Pitch * (1 - back)
	end
	local heat = shot.Arc and math.min(shot.Arc.Heat / 100, 1) or 0
	local turned = math.abs((user.Yaw + math.pi) % (math.pi * 2) - math.pi)
	-- the drone flies in game time, so it keeps up with what it films at any war speed; the viewer's own turning and the
	-- cuts stay in real time
	Fly.Pilot(d, f, shot.Ent, Plates, now, dt * game.GetTimeScale(), heat, user.Zoom, math.min(turned / (math.pi / 2), 1) * 0.5)
	local calm = TW.Holo and TW.Holo.Calm()
	local pitch, yaw = 0, 0
	if not calm then pitch, yaw = Cam.Sway(now) end
	local heading = math.rad(d.Yaw)
	local sideways = d.VX * math.sin(heading) - d.VY * math.cos(heading)
	d.Roll = d.Roll + (math.Clamp(sideways * 0.012, -9, 9) - d.Roll) * math.min(dt * 4, 1)
	Origin:SetUnpacked(d.X, d.Y, d.Z)
	shot.Aim:SetUnpacked(d.LX, d.LY, d.LZ)
	Angles.p = math.Clamp(d.Pitch + math.deg(user.Pitch) + pitch, -89, 89)
	Angles.y = d.Yaw + math.deg(user.Yaw) + yaw
	Angles.r = calm and 0 or d.Roll
	View.origin, View.angles, View.fov, View.drawviewer = Origin, Angles, shot.Lens, true
	return View
end

hook.Add("CalcView", "TW_BattleCam", function(_, origin, angles)
	if not On then return end
	if not Shot then LiveUntil = RealTime() + 2 return end
	local t0 = SysTime()
	local view = Film(RealTime(), origin, angles)
	LiveUntil = RealTime() + 2 -- set only after a good frame: a broken one gives the HUD and controls back by itself
	local stats, cost = Cam.Stats, SysTime() - t0
	stats.Frames, stats.Seconds, stats.Worst = stats.Frames + 1, stats.Seconds + cost, math.max(stats.Worst, cost)
	return view
end)

hook.Add("PostDrawTranslucentRenderables", "TW_BattleCamFog", function(_, skybox, skybox3D)
	if skybox or skybox3D or not On then return end
	if render.GetFogMode() == MATERIAL_FOG_NONE then FogEnd = nil return end
	local _, fogEnd = render.GetFogDistances()
	FogEnd = fogEnd and fogEnd > 0 and fogEnd or nil
end)

-- Asks the graphics card how much of a small patch just in front of the subject is hidden by what is drawn before it.
local Patch = Vector()
hook.Add("PostDrawTranslucentRenderables", "TW_BattleCamSees", function(_, skybox, skybox3D)
	if skybox or skybox3D or not (On and Shot and Shot.Ent and Drone) then return end
	if EyePos():DistToSqr(Origin) > 1 then return end -- a mirror's or a monitor's view, not the drone's
	local f = Shot.Frame
	local dx, dy, dz = Drone.X - f.SX, Drone.Y - f.SY, Drone.Z - f.SZ
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	local out = math.min(f.Radius * 1.1, dist * 0.5) / math.max(dist, 1)
	Patch:SetUnpacked(f.SX + dx * out, f.SY + dy * out, f.SZ + dz * out)
	Eye = Eye or util.GetPixelVisibleHandle()
	Share = util.PixelVisible(Patch, math.Clamp(f.Radius * 0.4, 12, 80), Eye)
	Proven = Proven or (Share or 0) > 0.5
end)

if Running then Start(RunningAsked) end
