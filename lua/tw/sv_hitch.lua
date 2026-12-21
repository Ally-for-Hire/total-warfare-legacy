-- Riders: now and then a squad of the player's side climbs on their vehicle uninvited and points the way.
-- Hitching: every EVERY s a joined player sitting in a vehicle that stands (slower than STILL_SPEED) with no escort of
-- their own gets, with chance CHANCE, the nearest free squad of their side within REACH as riders: it becomes their
-- escort (sv_escort.lua) and rides whenever they drive (Escort.Ride). It gets down and goes back to its general after
-- LIFE s, or once the player has been out of a vehicle for OUT_S s; asking for an escort (tw_request_escort) dismisses
-- it. After riders leave, that player gets none for COOLDOWN s. A seat on its own (a chair) carries nobody.
-- Pointing: while any escort squad rides with its player, its leader points (an ACT_SIGNAL_* gesture) toward the enemy
-- the player spotted, else the nearest enemy vehicle or squad within POINT_R, every POINT_EVERY s, and calls out
-- which way it is from where the player looks and how far. The same call is not repeated within REPEAT_S s.

TW = TW or {}
TW.Hitch = TW.Hitch or {}
local H = TW.Hitch

H.EVERY, H.CHANCE, H.REACH, H.STILL_SPEED = 5, 0.35, 900, 40
H.LIFE, H.OUT_S, H.COOLDOWN, H.MIN_MEN = 240, 20, 180, 2
H.POINT_EVERY, H.POINT_R, H.REPEAT_S = 10, 5000, 25
H.METERS = 0.01905 -- u to m, as the spot call reads distance (sv_escort.lua)
H.ACTS = {
	ahead = { "ACT_SIGNAL_FORWARD", "ACT_SIGNAL_ADVANCE" }, left = { "ACT_SIGNAL_LEFT", "ACT_SIGNAL_GROUP" },
	right = { "ACT_SIGNAL_RIGHT", "ACT_SIGNAL_GROUP" }, behind = { "ACT_SIGNAL_HALT", "ACT_SIGNAL_TAKECOVER" },
}
H.WORDS = { ahead = "straight ahead", left = "on our left", right = "on our right", behind = "behind us" }

--- Degrees from the aim (AimX, AimY) to the direction (Dx, Dy), -180..180; positive turns left (counter-clockwise).
function H.Rel(aimX, aimY, dx, dy)
	return (math.deg(math.atan2(dy, dx) - math.atan2(aimY, aimX)) + 180) % 360 - 180
end

--- Which way an enemy Rel degrees off the aim lies: "ahead", "left", "right" or "behind".
function H.Way(rel)
	if math.abs(rel) <= 30 then return "ahead" end
	if math.abs(rel) >= 150 then return "behind" end
	return rel > 0 and "left" or "right"
end

--- The rider's call for an enemy (What: "tank", "infantry", ...) Way of the player, Meters away.
function H.Call(way, meters, what)
	return "Rider: enemy " .. what .. " " .. H.WORDS[way] .. ", " .. meters .. " m!"
end

--- The live enemy vehicle or squad of side Mine nearest From within POINT_R, or nil.
function H.Nearest(from, mine, units, squads, hostile)
	local best, bestSqr = nil, H.POINT_R * H.POINT_R
	local function Try(thing)
		if thing.Pos and IsValid(thing.Base) and hostile(mine, thing.Base) then
			local distSqr = thing.Pos:DistToSqr(from)
			if distSqr < bestSqr then best, bestSqr = thing, distSqr end
		end
	end
	for _, unit in ipairs(units) do if unit.Alive then Try(unit) end end
	for _, squad in ipairs(squads) do if #squad.Members > 0 and not squad.Captive then Try(squad) end end
	return best
end

--- Whether Squad can hitch a ride with a player of side Mine at Now.
function H.Free(squad, mine, now, hostile)
	return #squad.Members >= H.MIN_MEN and squad.Pos ~= nil and IsValid(squad.Base) and (squad.Base == mine or not hostile(squad.Base, mine))
		and (squad.Errand or 0) <= now and (squad.BrokenUntil or 0) <= now and (squad.StageUntil or 0) <= now
		and not (squad.Escort or squad.EscortPly or squad.Riding or squad.Captive or squad.Bailed or squad.Swarm or squad.Tech or squad.Garrison)
end

local function Gesture(man, names)
	if not (man.RestartGesture and man.SelectWeightedSequence) then return end
	for _, name in ipairs(names) do
		local act = _G[name]
		if act and (man:SelectWeightedSequence(act) or -1) >= 0 then man:RestartGesture(act) return end
	end
end

-- The thing a player's seat is part of, or nil for a seat on its own that is no drivable vehicle (a chair).
local function Carrier(ply)
	local seat = ply:InVehicle() and ply:GetVehicle()
	if not IsValid(seat) then return nil end
	local root = seat
	while IsValid(root:GetParent()) do root = root:GetParent() end
	if root == seat and seat:GetClass() == "prop_vehicle_prisoner_pod" then return nil end
	return root
end

--- Riders whose time is up, or whose player has walked away, get down and go back to their general.
local function Leave(squad, ply, now)
	squad.Hitch, squad.HitchPly, squad.HitchOut = nil, nil, nil
	TW.Escort.Release(squad, nil)
	if IsValid(ply) then
		ply.TW_HitchNext = now + H.COOLDOWN
		if TW.NotifyPlayer then TW.NotifyPlayer(ply, "Your riders hop off and head back to their unit.") end
	end
end

--- Squad's leader points out the enemy for its player Ply, when there is one to point at and the call is new.
function H.Point(squad, ply, now, units, squads, hostile)
	if now < (squad.PointAt or 0) then return end
	squad.PointAt = now + H.POINT_EVERY
	local leader = IsValid(squad.Officer) and squad.Officer or nil
	for _, member in ipairs(squad.Members) do if leader then break end if IsValid(member) then leader = member end end
	if not leader then return end
	local from = ply:GetPos()
	local target = TW.Escort.AttackGoal and TW.Escort.AttackGoal(squad, now) and squad.SpotTarget or H.Nearest(from, squad.Base, units, squads, hostile)
	if not (target and target.Pos) then return end
	local aim = ply:GetAimVector()
	local dx, dy = target.Pos.x - from.x, target.Pos.y - from.y
	local way = H.Way(H.Rel(aim.x, aim.y, dx, dy))
	local key = tostring(target) .. way
	if squad.PointKey == key and now < (squad.PointUntil or 0) then return end
	squad.PointKey, squad.PointUntil = key, now + H.REPEAT_S
	Gesture(leader, H.ACTS[way])
	local meters = math.max(10, math.floor(math.sqrt(dx * dx + dy * dy) * H.METERS / 10 + 0.5) * 10)
	if TW.NotifyPlayer then TW.NotifyPlayer(ply, H.Call(way, meters, target.Members and "infantry" or tostring(target.Role or "vehicle")), Color(255, 200, 60)) end
end

--- One pass at Now: riders leave, new riders climb on, riding escorts point.
function H.Tick(now)
	local inf, esc = TW.Infantry, TW.Escort
	if not (inf and esc) then return end
	local squads, units, hostile = inf.Squads or {}, TW.Units.All(), TW.BasesHostile
	local escorted = {}
	for _, squad in ipairs(squads) do
		local ply = squad.EscortPly
		if squad.Hitch and ply ~= squad.HitchPly then squad.Hitch, squad.HitchPly, squad.HitchOut = nil, nil, nil end -- its escort ended some other way
		if squad.Hitch and IsValid(ply) then
			if ply:InVehicle() then squad.HitchOut = nil else squad.HitchOut = squad.HitchOut or now end
			if now >= squad.Hitch or now - (squad.HitchOut or now) >= H.OUT_S then Leave(squad, ply, now) ply = nil end
		end
		if IsValid(ply) then
			escorted[ply] = true
			if squad.Riding then H.Point(squad, ply, now, units, squads, hostile) end
		end
	end
	for _, ply in ipairs(player.GetHumans()) do
		local mine = TW.PlayerBase(ply)
		local carrier = IsValid(mine) and ply:Alive() and not escorted[ply] and now >= (ply.TW_HitchNext or 0) and Carrier(ply)
		if carrier and carrier:GetVelocity():Length2D() < H.STILL_SPEED and math.random() < H.CHANCE then
			local here, best, bestSqr = ply:GetPos(), nil, H.REACH * H.REACH
			for _, squad in ipairs(squads) do
				if H.Free(squad, mine, now, hostile) then
					local distSqr = squad.Pos:DistToSqr(here)
					if distSqr < bestSqr then best, bestSqr = squad, distSqr end
				end
			end
			if best then
				inf.Attach(best, nil)
				best.EscortPly, best.Volunteer, best.HuntAnchor = ply, nil, nil
				best.Hitch, best.HitchPly, best.HitchOut = now + H.LIFE, ply, nil
				inf.SetOrder(best, { Type = "escort_player", Pos = Vector(here.x, here.y, here.z) }, now)
				if TW.NotifyPlayer then TW.NotifyPlayer(ply, "A squad is climbing onto your vehicle to ride with you. They will point out what they see.", Color(130, 230, 140)) end
			end
		end
	end
end

if timer and timer.Create then
	timer.Create("TW_Hitch", H.EVERY, 0, function()
		if TW.CV.Enabled:GetBool() then H.Tick(CurTime()) end
	end)
end
