-- The battle cam's drone (director: sh_battlecam.lua; screen: cl_battlecam_screen.lua). There is one drone and it is
-- flown, never placed: it speeds up, brakes and goes over what is in its way. It hangs low and close behind whoever it
-- is on, at a spot found by looking outward from their head, so no wall stands between them and leaves above are out of
-- the shot. Its camera is a gimbal; the viewer's own turn is added on top of it (cl_battlecam.lua).
TW = TW or {}
TW.Cam = TW.Cam or {}
local Cam = TW.Cam
Cam.Fly = Cam.Fly or {}
local Fly = Cam.Fly

local min, max, sqrt, cos, sin, exp, atan2, deg = math.min, math.max, math.sqrt, math.cos, math.sin, math.exp, math.atan2, math.deg
local KEEP_OUT, FARTHEST = 220, 2800 -- room round a vehicle; the farthest from its fight the server counts as seen
local NEAREST, CLOSE_MAX, RISE = 260, 1100, 0.35 -- the shot's distance for a man and for the biggest hull; height per unit out
local HEAD, LOOK_EVERY, ENOUGH = 30, 0.25, 220 -- sight lines start this far over the subject's middle; room that makes a shot
local HOP = 500 -- a move this short goes straight, corner or not: climbing over takes longer than it is worth, and indoors cannot
local TURNS = { 0, 0.7, -0.7, 1.4, -1.4, 2.3, -2.3, math.pi }
local CLIMBS = { 0, 1, 2.5, 6 } -- about 19, 35, 51 and 68 degrees down
local LEAFY = { 0, -0.7, 1, 2.5, 6 } -- and nearly level, under the branches, once leaves have hidden the subject
local SHUN_S, SHUN_TURN, SHUN_CLIMB, SHUNS = 12, 0.6, 0.6, 6 -- a side that showed nothing is avoided: seconds, how wide, how many
local BLIND_S, RETRY_S, LOST_S, SHOWN = 1, 1.5, 7, 0.2 -- unseen this long: try another side, again, give up; share that is seen
local Sizes = setmetatable({}, { __mode = "k" })

-- How far an entity's looks reach from its middle: vehicles are mostly parented props around a small plate.
function Fly.SizeOf(ent)
	local size = Sizes[ent]
	if size and (size.Full or RealTime() < size.Until) then return size.R end
	local center, reach = ent:WorldSpaceCenter(), math.min(ent:BoundingRadius(), 300)
	local seen = 0
	for _, child in pairs(ent:GetChildren()) do -- the table need not start at 1
		seen = seen + 1
		if seen > 150 then break end
		if IsValid(child) then reach = max(reach, child:WorldSpaceCenter():Distance(center) + min(child:BoundingRadius(), 120)) end
	end
	reach = math.Clamp(reach, 40, 380)
	Sizes[ent] = { R = reach, Until = RealTime() + 2, Full = size ~= nil }
	return reach
end

function Fly.Visible(index)
	local ent = index and index > 0 and Entity(index)
	if ent and IsValid(ent) and not ent:IsDormant() then return ent end
end

--- Where the drone would hang with nothing in the way: low and close on a circle round the subject. f: X Y Z (its
--- middle), Radius, Spread, Reach (the fog), Cover (the top of brush over it) and Air (an aircraft, filmed from just
--- below). zoom is the viewer's, climb 0 up.
function Fly.Station(f, orbit, zoom, climb)
	if f.Air then
		local dist = 650 * zoom
		return f.X + cos(orbit) * dist, f.Y + sin(orbit) * dist, f.Z - 110
	end
	local close = min(max(f.Radius * 4.5, min(f.Spread or 0, 450), NEAREST), CLOSE_MAX, f.Reach)
	local dist = min(max(close * zoom, 180), FARTHEST)
	local z = f.Z + dist * RISE * (1 + climb)
	if f.Cover then z = max(z, f.Cover + 20 + dist * 0.5) end -- look down into reeds, never through them
	return f.X + cos(orbit) * dist, f.Y + sin(orbit) * dist, z
end

--- One step of flight toward (x, y, z). d: X Y Z, VX VY VZ, Held (seconds stopped by something). The farther the trip,
--- the faster and higher it cruises. blocked(d, x, y, z), if given, says whether the way to there is solid.
function Fly.Step(d, x, y, z, dt, blocked)
	local dx, dy, dz = x - d.X, y - d.Y, z - d.Z
	dz = dz + min(max(sqrt(dx * dx + dy * dy) - 1200, 0) * 0.2, 700)
	local dist = sqrt(dx * dx + dy * dy + dz * dz)
	local top = min(max(dist / 1.1, 700), 5500) -- a trip across the map takes a few seconds
	local pull = top / 0.9
	local k = dist > 0.01 and min(top, sqrt(2 * pull * dist) * 0.7, dist * 1.5) / dist or 0 -- slows to arrive
	local ax, ay, az = dx * k - d.VX, dy * k - d.VY, dz * k - d.VZ
	local change, limit = sqrt(ax * ax + ay * ay + az * az), max(pull, 900) * dt
	if change > limit then ax, ay, az = ax * limit / change, ay * limit / change, az * limit / change end
	d.VX, d.VY, d.VZ = d.VX + ax, d.VY + ay, d.VZ + az
	if blocked and blocked(d, d.X + d.VX * 0.5, d.Y + d.VY * 0.5, d.Z + d.VZ * 0.5) then
		d.Held = d.Held + dt
		if d.Held < 2.5 then -- stop short and climb; walled in for good (a low sky), it slips through instead
			local keep = 1 - min(dt * 5, 1)
			d.VX, d.VY, d.VZ = d.VX * keep, d.VY * keep, min(d.VZ + 1800 * dt, 900)
		end
	elseif blocked then
		d.Held = max(d.Held - dt, 0)
	end
	d.X, d.Y, d.Z = d.X + d.VX * dt, d.Y + d.VY * dt, d.Z + d.VZ * dt
end

--- Turns the gimbal (d.Yaw, d.Pitch, degrees) toward (x, y, z), no faster than 120 a second.
function Fly.Aim(d, x, y, z, dt)
	local dx, dy, dz = x - d.X, y - d.Y, z - d.Z
	local flat = sqrt(dx * dx + dy * dy)
	local yaw = flat > 150 and deg(atan2(dy, dx)) or d.Yaw -- straight over it there is no bearing
	local ease, limit = 1 - exp(-5 * dt), 120 * dt
	d.Yaw = d.Yaw + math.Clamp(((yaw - d.Yaw + 180) % 360 - 180) * ease, -limit, limit)
	d.Pitch = d.Pitch + math.Clamp((deg(atan2(-dz, flat)) - d.Pitch) * ease, -limit, limit)
end

local Subject
local function Living(ent) return ent:IsNPC() or ent:IsNextBot() or ent:IsPlayer() end
-- What stops the drone and its sight: not a crowd, and not the subject or what is parented to it.
local function Solid(ent) return not (ent == Subject or Living(ent) or (Subject and ent:GetParent() == Subject)) end
local Sight = { mins = Vector(-12, -12, -12), maxs = Vector(12, 12, 12), mask = MASK_SOLID, output = {}, filter = Solid }
local From, To = Vector(), Vector()

local function Line(x1, y1, z1, x2, y2, z2, subject)
	Subject = subject
	From:SetUnpacked(x1, y1, z1)
	To:SetUnpacked(x2, y2, z2)
	Sight.start, Sight.endpos = From, To
	util.TraceHull(Sight)
	return Sight.output
end

function Fly.Blocked(d, x, y, z)
	local out = Line(d.X, d.Y, d.Z, x, y, z)
	return out.Hit == true and not out.StartSolid
end

-- The share of the way from the subject's head to the station at (orbit, climb) that is open, and how far that is.
local function Open(f, orbit, zoom, climb, subject)
	local x, y, z = Fly.Station(f, orbit, zoom, climb)
	local dx, dy, dz = x - f.X, y - f.Y, z - f.Z
	local out = Line(f.SX, f.SY, f.SZ + HEAD, f.SX + dx, f.SY + dy, f.SZ + HEAD + dz, subject)
	if out.StartSolid then return 0, 0 end
	return out.Fraction, out.Fraction * sqrt(dx * dx + dy * dy + dz * dz)
end

-- Whether a side was tried lately and showed nothing.
local function Shunned(d, orbit, climb)
	for _, shun in ipairs(d.Shuns or {}) do
		local gap = math.abs((orbit - shun.Orbit + math.pi) % (math.pi * 2) - math.pi)
		if gap < SHUN_TURN and math.abs(climb - shun.Climb) < SHUN_CLIMB then return true end
	end
	return false
end

--- Leaves, grass and smoke stop no trace, so what the picture really shows has the last word. share is how much of the
--- subject was drawn unhidden (nil: cannot be told now, which counts as seen). A side that hides them is shunned and
--- another is tried; returns true once they have been out of sight too long to stay for.
function Fly.Judge(shot, d, share, now)
	if not share or share >= SHOWN then shot.SeenAt = now return false end
	local unseen = now - (shot.SeenAt or now)
	shot.SeenAt = shot.SeenAt or now
	if unseen > BLIND_S and now >= (shot.RetryAt or 0) then
		shot.RetryAt = now + RETRY_S
		d.Shuns = d.Shuns or {}
		if #d.Shuns >= SHUNS then table.remove(d.Shuns, 1) end
		d.Shuns[#d.Shuns + 1] = { Orbit = d.Orbit, Climb = d.Climb, Until = now + SHUN_S }
		d.LookAt = 0
	end
	return unseen > LOST_S
end

--- Picks the shot: the wanted side if it is open, else the best open one. Sets d.Orbit, d.Climb and d.Room (the share
--- of the way out that is open). want: the side to film from (radians), e.g. behind a marching man.
function Fly.Vantage(f, d, want, zoom, subject)
	local room, far = Open(f, want, zoom, 0, subject)
	local shy = d.Shuns and #d.Shuns > 0
	if (room >= 0.99 or far >= ENOUGH * 2) and not (shy and Shunned(d, want, 0)) then d.Orbit, d.Climb, d.Room = want, 0, room return end
	local best, orbit, climb, share = -1, want, 0, room
	local climbs = shy and LEAFY or CLIMBS
	for c = 1, #climbs do
		for t = 1, #TURNS do
			local open, length = Open(f, want + TURNS[t], zoom, climbs[c], subject)
			local score = min(length / ENOUGH, 1) * 2 + open - math.abs(TURNS[t]) * 0.15 - (c - 1) * 0.25
			if shy and Shunned(d, want + TURNS[t], climbs[c]) then score = score - 2 end
			if score > best then best, orbit, climb, share = score, want + TURNS[t], climbs[c], open end
		end
	end
	d.Orbit, d.Climb, d.Room = orbit, climb, share
end

local function Turn(from, to, most)
	local gap = (to - from + math.pi) % (math.pi * 2) - math.pi
	return from + min(max(gap, -most), most)
end

--- One frame of flight round the subject of f (SX SY SZ, VX VY its travel, OX OY its foe). The side it films from
--- follows the story: behind a mover, so where they are going is ahead; over a fighter's shoulder; else a slow circle.
function Fly.Pilot(d, f, subject, plates, now, dt, heat, zoom, lift)
	local slide = 1 - exp(-3.5 * dt)
	d.LX, d.LY, d.LZ = d.LX + (f.X - d.LX) * slide, d.LY + (f.Y - d.LY) * slide, d.LZ + (f.Z - d.LZ) * slide
	local x, y, z
	if f.Air then
		d.Orbit = d.Orbit + d.Spin * 0.06 * dt
		x, y, z = Fly.Station(f, d.Orbit, zoom, lift)
	else
		local want = d.Orbit + d.Spin * (0.05 + 0.05 * heat) * dt
		local vx, vy = f.VX or 0, f.VY or 0
		while d.Shuns and d.Shuns[1] and d.Shuns[1].Until <= now do table.remove(d.Shuns, 1) end
		if d.Shuns and d.Shuns[1] then want = d.Orbit -- a side that shows them is kept, whichever way they turn
		elseif vx * vx + vy * vy > 60 * 60 then want = Turn(d.Orbit, atan2(-vy, -vx) + 0.45 * d.Spin, 0.9 * dt)
		elseif f.OX then want = Turn(d.Orbit, atan2(f.SY - f.OY, f.SX - f.OX) + 0.5 * d.Spin, 0.5 * dt) end
		if now >= d.LookAt then
			d.LookAt = now + LOOK_EVERY
			Fly.Vantage(f, d, want, zoom, subject)
		elseif d.Climb == 0 and d.Room >= 0.99 then
			d.Orbit = want
		end
		x, y, z = Fly.Station(f, d.Orbit, zoom, d.Climb + lift)
		x, y, z = f.SX + (x - f.X) * d.Room, f.SY + (y - f.Y) * d.Room, f.SZ + HEAD + (z - f.Z) * d.Room
		z = Fly.Clear(x, y, z, plates)
		-- a corner between the drone and its spot, but not between it and the subject: come in toward them instead
		if Fly.Blocked(d, x, y, z) and not Fly.Blocked(d, f.SX, f.SY, f.SZ + HEAD) then
			x, y, z = (x + f.SX) * 0.5, (y + f.SY) * 0.5, (z + f.SZ + HEAD) * 0.5
		end
	end
	local short = (x - d.X) ^ 2 + (y - d.Y) ^ 2 + (z - d.Z) ^ 2 < HOP * HOP
	Fly.Step(d, x, y, z, dt, not short and Fly.Blocked or nil)
	Fly.Aim(d, d.LX, d.LY, d.LZ, dt)
end

--- A wanted height raised clear of water and of every vehicle in plates (parented hulls stop no trace).
function Fly.Clear(x, y, z, plates)
	for _, index in ipairs(plates) do
		local plate = Fly.Visible(index)
		if plate then
			local at, reach = plate:GetPos(), Fly.SizeOf(plate) + KEEP_OUT
			local dx, dy, dz = x - at.x, y - at.y, z - at.z
			if dx * dx + dy * dy + dz * dz < reach * reach then z = at.z + sqrt(reach * reach - dx * dx - dy * dy) end
		end
	end
	To:SetUnpacked(x, y, z - 64)
	if bit.band(util.PointContents(To), CONTENTS_WATER) ~= 0 then z = z + 150 end
	return z
end
