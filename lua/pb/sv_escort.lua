-- Player escort (PLAN Phase 5 "request escort"): a player who has joined a side asks for infantry, and the nearest free
-- squad of that side (within REACH) comes to them and follows. The squad's order goal is the player's position, refreshed
-- every squad think (sv_infantry_brain.lua); the commander leaves the squad alone while it escorts (sv_infantry.lua).
-- One squad per player. It ends when the player asks again (toggle), dies, leaves the side or disconnects.
--   pb_request_escort   ask for (or dismiss) an infantry escort

PB = PB or {}
PB.Escort = PB.Escort or {}
local E = PB.Escort
local REACH2 = 8000 * 8000

--- The squad escorting Ply, if any.
function E.Of(ply)
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do if s.EscortPly == ply then return s end end
end

--- Ends an escort; the commander gives the squad a job again on its next pass.
function E.Release(s, why)
	if not s then return end
	local ply = s.EscortPly
	s.EscortPly, s.HoldPos = nil, nil
	s.Order = nil
	if IsValid(ply) and PB.NotifyPlayer and why then PB.NotifyPlayer(ply, "Your escort is leaving (" .. why .. ").") end
end

--- Asks for an escort (or dismisses the current one). Returns true and the squad, or false and why.
function E.Request(ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false, "Players only." end
	local cur = E.Of(ply)
	if cur then E.Release(cur, "dismissed") return false, "Escort dismissed." end
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, PB Command), then call for an escort." end
	local here, best, bestD = ply:GetPos(), nil, math.huge
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do -- the best squad in reach: each veterancy tier counts as half the way
		if not (s.EscortPly or s.Bailed) and IsValid(s.Base) and not PB.BasesHostile(s.Base, mine) and s.Pos and #s.Members > 0 then
			local d = s.Pos:DistToSqr(here)
			local score = d / (1 + (s.Vet or 0)) ^ 2
			if d < REACH2 and score < bestD then best, bestD = s, score end
		end
	end
	if not best then return false, "No friendly squad is near enough to come." end
	if PB.Infantry.Attach then PB.Infantry.Attach(best, nil) end
	best.EscortPly, best.HuntAnchor = ply, nil
	PB.Infantry.SetOrder(best, { Type = "escort_player", Pos = here })
	return true, best
end

--- Squad think hook: keeps an escort's goal on its player, or ends it. Returns true while it escorts.
function E.Think(s)
	local ply = s.EscortPly
	if not ply then return false end
	if not (IsValid(ply) and ply:Alive()) then E.Release(s, "you fell") return false end
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(mine) or PB.BasesHostile(s.Base, mine) then E.Release(s, "you left the side") return false end
	if not (s.Order and s.Order.Type == "escort_player") then s.Order = { Type = "escort_player" } end
	s.Order.Pos = E.AttackGoal(s, CurTime()) or s.HoldPos or ply:GetPos() -- a target its player spotted, a spot it holds, else the player
	E.Ride(s, ply)
	return true
end

-- Riding with the player: the escort climbs onto the player's vehicle (the tank riders of sv_infantry_ride.lua, through
-- a stand-in unit for the vehicle's root entity) once it drives off faster than RIDE_ON, and gets down when it slows
-- under RIDE_OFF, the player gets out, the squad holds a spot, or a soldier fights.
E.RIDE_ON, E.RIDE_OFF = 150, 20
function E.RideWant(inVehicle, speed, fighting, riding)
	if not inVehicle or fighting then return false end
	return speed > (riding and E.RIDE_OFF or E.RIDE_ON)
end

function E.Ride(s, ply)
	local inf = PB.Infantry
	local veh = ply.InVehicle and ply:InVehicle() and ply:GetVehicle()
	local rootEnt = IsValid(veh) and veh
	while rootEnt and IsValid(rootEnt:GetParent()) do rootEnt = rootEnt:GetParent() end
	if not (rootEnt or s.Riding) then return end
	local fighting = false
	for _, n in ipairs(s.Members) do if IsValid(n) and n.GetEnemy and IsValid(n:GetEnemy()) then fighting = true break end end
	local carrier = s.Carrier
	if rootEnt and E.RideWant(true, rootEnt:GetVelocity():Length(), fighting or s.HoldPos ~= nil, s.Riding) then
		if not (carrier and carrier.Baseplate == rootEnt) then carrier = { Alive = true, Baseplate = rootEnt } s.Carrier = carrier end
		carrier.Pos = rootEnt:GetPos()
		inf.Mount(s, carrier)
	elseif s.Riding then
		if carrier then carrier.Pos, carrier.Alive = IsValid(carrier.Baseplate) and carrier.Baseplate:GetPos() or carrier.Pos, IsValid(carrier.Baseplate) end
		inf.Dismount(s, carrier)
		s.Carrier = nil
	end
end

--- Marks the zone nearest Ply's crosshair (or Zone) for Ply's side (Intel.Ping): Kind "push" (default) makes its
--- general value it more for a while, "ignore" writes it off.
local PING_REACH2 = 3000 * 3000
function E.Ping(ply, zone, kind)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, PB Command), then ping an objective." end
	-- A zone named outright (the war map's click) needs no aim.
	local v = kind == "ignore" and PB.Intel.IGNORE_VALUE or nil
	if IsValid(zone) and zone.PB_IsZone then PB.Intel.Ping(mine, zone, CurTime(), v) return true, zone end
	local tr = ply:GetEyeTrace()
	local at = tr and tr.Hit and tr.HitPos or ply:GetPos()
	local best, bestD = nil, PING_REACH2
	for _, z in ipairs(PB.Zones and PB.Zones.All() or {}) do
		local d = z:GetPos():DistToSqr(at)
		if d < bestD then best, bestD = z, d end
	end
	if not best then return false, "Aim at (or near) a capture zone to ping it." end
	PB.Intel.Ping(mine, best, CurTime(), v)
	return true, best
end

-- Wingman (pb_request_armor): the nearest free friendly vehicle (activated, not retreating) within REACH follows the
-- player as u.WingPly, a goal behind and beside them refreshed every 3 s; the general counts it busy (sv_intel.lua) and
-- the commander leaves it alone. It ends when asked again, when the player dies or leaves the side, or when it
-- pulls back hurt or dies.
E.WING_BACK, E.WING_SIDE, E.WING_SLACK2, E.ATTACK_LIFE = 350, 250, 400 * 400, 30

--- A player's escort (wingman F or squad F) goes for the enemy its player last spotted (F.SpotTarget, a unit or squad)
--- for ATTACK_LIFE s while it lives: its position, or nil (and the target forgotten) when that is over.
function E.AttackGoal(f, now)
	local t = f.SpotTarget
	if not t then return nil end
	local live = t.Members and #t.Members > 0 or t.Alive
	if not live or not t.Pos or now >= (f.SpotTargetUntil or 0) then f.SpotTarget = nil return nil end
	return t.Pos
end

--- The nearest vehicle in Units free to fly wing for a player of Base at Here, or nil.
function E.WingPick(here, units, base, hostile)
	local best, bestD = nil, REACH2
	for _, u in ipairs(units) do
		if u.Alive and u.Activated and u.Pos and not u.WingPly and not u.Errand and not (u.Order and u.Order.Type == "retreat")
			and IsValid(u.Base) and not hostile(u.Base, base) then
			local d = u.Pos:DistToSqr(here)
			if d < bestD then best, bestD = u, d end
		end
	end
	return best
end

--- Where a wingman keeps station: behind and to the right of a player at P facing Fwd.
function E.WingGoal(p, fwd)
	local fx, fy = fwd.x, fwd.y
	local l = math.sqrt(fx * fx + fy * fy)
	if l < 1e-3 then fx, fy, l = 1, 0, 1 end
	fx, fy = fx / l, fy / l
	return p.x - fx * E.WING_BACK + fy * E.WING_SIDE, p.y - fy * E.WING_BACK - fx * E.WING_SIDE, p.z
end

local function WingOf(ply) for _, u in ipairs(PB.Units.All()) do if u.WingPly == ply then return u end end end
local function WingRelease(u, why)
	local ply = u.WingPly
	u.WingPly, u.HoldPos = nil, nil
	if u.Alive and u.Order and u.Order.Type == "escort_player" then u:SetOrder(nil) end
	if IsValid(ply) and why and PB.NotifyPlayer then PB.NotifyPlayer(ply, "Your wingman is leaving (" .. why .. ").") end
end

--- Asks for a wingman vehicle (or dismisses the current one). Returns true and the unit, or false and why.
function E.Wing(ply)
	if not (IsValid(ply) and ply:IsPlayer() and ply:Alive()) then return false, "Players only." end
	local cur = WingOf(ply)
	if cur then WingRelease(cur, nil) return false, "Wingman dismissed." end
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, PB Command), then call for armour." end
	local u = E.WingPick(ply:GetPos(), PB.Units.All(), mine, PB.BasesHostile)
	if not u then return false, "No free friendly vehicle is near enough to come." end
	u.WingPly = ply
	return true, u
end

local WingGoalV = Vector(0, 0, 0)
local function WingThink(now)
	for _, u in ipairs(PB.Units.All()) do
		local ply = u.WingPly
		if ply then
			local mine = IsValid(ply) and ply:Alive() and PB.PlayerBase(ply)
			if not u.Alive then u.WingPly = nil if IsValid(ply) and PB.NotifyPlayer then PB.NotifyPlayer(ply, "Your wingman is down.") end
			elseif not IsValid(mine) or PB.BasesHostile(u.Base, mine) then WingRelease(u, IsValid(ply) and ply:Alive() and "you left the side" or "you fell")
			elseif u.Order and u.Order.Type == "retreat" then WingRelease(u, "it is pulling back hurt")
			else
				local at, kind = E.AttackGoal(u, now or CurTime()), "attack"
				at = at or u.HoldPos
				if at then WingGoalV:SetUnpacked(at.x, at.y, at.z)
				else WingGoalV:SetUnpacked(E.WingGoal(ply:GetPos(), ply:GetAimVector())) kind = "escort_player" end
				local o = u.Order
				if not (o and o.Type == kind and o.Pos and o.Pos:DistToSqr(WingGoalV) < E.WING_SLACK2) then
					u:SetOrder({ Type = kind, Pos = Vector(WingGoalV.x, WingGoalV.y, WingGoalV.z) })
				end
			end
		end
	end
end
if PB.Sched and PB.Sched.Every then PB.Sched.Every("wing_follow", 3, WingThink) end

-- Spotting (pb_spot, or the player's pb_spot_key, middle mouse by default): the enemy vehicle or squad closest to a player's crosshair within SPOT_COS and SPOT_RANGE, in terrain line
-- of sight, is tagged on every HUD for SPOT_LIFE s (unit feed Spot) and reported to the player's side: its general
-- learns of it and its players hear where it is.
E.SPOT_RANGE, E.SPOT_COS, E.SPOT_LIFE, E.SPOT_COOLDOWN = 12000, 0.985, 15, 3

--- The live unit or squad (no Alive field) hostile to Base nearest the line from Eye along Dir (unit vector), or nil.
function E.SpotPick(eye, dir, units, base, hostile)
	local best, bestCos, r2 = nil, E.SPOT_COS, E.SPOT_RANGE * E.SPOT_RANGE
	for _, u in ipairs(units) do
		if u.Alive ~= false and u.Pos and u.Base ~= base and hostile(base, u.Base) then
			local dx, dy, dz = u.Pos.x - eye.x, u.Pos.y - eye.y, u.Pos.z - eye.z
			local d2 = dx * dx + dy * dy + dz * dz
			if d2 > 1 and d2 < r2 then
				local c = (dx * dir.x + dy * dir.y + dz * dir.z) / math.sqrt(d2)
				if c > bestCos then best, bestCos = u, c end
			end
		end
	end
	return best
end

local spotAt = setmetatable({}, { __mode = "k" })
local Candidates = {}
local function Gather()
	local n = 0
	for _, u in ipairs(PB.Units.All()) do n = n + 1 Candidates[n] = u end
	for _, sq in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do n = n + 1 Candidates[n] = sq end
	for i = n + 1, #Candidates do Candidates[i] = nil end
	return Candidates
end
--- Tags U (a unit or squad) on every HUD for Life s and tells Mine's general. Returns what it is, for the radio.
local function Reveal(u, mine, ply, now, life)
	u.SpotUntil, u.SpotBy = now + life, ply
	if u.Members then
		PB.Intel.For(mine):See("s" .. u.Id, "inf", (PB.Infantry.Price and PB.Infantry.Price() or 45) * #u.Members / math.max(PB.CV.SquadSize:GetInt(), 1), u.Pos, now)
		return "infantry squad"
	end
	PB.Intel.For(mine):See(u.Id, PB.General.ThreatClass(u.Role, u.Price), u.Price or 100, u.Pos, now)
	return u.Role or "vehicle"
end

-- Captured orders: a player who kills an enemy officer takes his orders: every live vehicle and squad of the officer's
-- side within ORDERS_R of him is tagged for the player's side for ORDERS_LIFE s.
E.ORDERS_R, E.ORDERS_LIFE = 4000, 45
--- Units and squads of Base within ORDERS_R of Pos (alive, squads with soldiers).
function E.OrdersReveal(list, base, pos)
	local out, r2 = {}, E.ORDERS_R * E.ORDERS_R
	for _, u in ipairs(list) do
		if u.Base == base and u.Alive ~= false and u.Pos and not (u.Members and #u.Members == 0) and u.Pos:DistToSqr(pos) <= r2 then out[#out + 1] = u end
	end
	return out
end
--- Ply spots what they aim at. Returns true and the unit, or false and why (nil: still on cooldown, say nothing).
function E.Spot(ply, now)
	local mine = PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(mine) then return false, "Join a side first (hold C, PB Command)." end
	if not ply:Alive() then return false, "You cannot spot while you are down." end
	if now < (spotAt[ply] or 0) then return false, nil end
	spotAt[ply] = now + E.SPOT_COOLDOWN
	local eye = ply:GetShootPos()
	local u = E.SpotPick(eye, ply:GetAimVector(), Gather(), mine, PB.BasesHostile)
	if u and util.TraceLine({ start = eye, endpos = u.Pos + Vector(0, 0, 60), mask = MASK_SOLID_BRUSHONLY }).Hit then u = nil end
	if not u then
		-- Nothing to spot: at open ground the player's escort holds there; at their feet it falls back in (E.HoldOrder).
		local tr = util.TraceLine({ start = eye, endpos = eye + ply:GetAimVector() * E.SPOT_RANGE, filter = ply, mask = MASK_SOLID_BRUSHONLY })
		local r = tr.Hit and E.HoldOrder({ WingOf(ply) or false, E.Of(ply) or false }, tr.HitPos, ply:GetPos())
		if r == "hold" then return false, "Your escort moves up and holds where you pointed." end
		if r == "follow" then return false, "Your escort falls back in on you." end
		return false, "No enemy in your sights."
	end
	local what = Reveal(u, mine, ply, now, E.SPOT_LIFE)
	local m = math.floor(eye:Distance(u.Pos) * 0.01905)
	PB.NotifySide(mine, ply:Nick() .. " spotted an enemy " .. what .. " " .. m .. " m away.", Color(255, 150, 60))
	local wing, squad, sent = WingOf(ply), E.Of(ply), nil
	for _, f in ipairs({ wing or false, squad or false }) do
		if f then f.SpotTarget, f.SpotTargetUntil, sent = u, now + E.ATTACK_LIFE, true end
	end
	if sent and PB.NotifyPlayer then PB.NotifyPlayer(ply, "Your escort engages it.", Color(130, 230, 140)) end
	return true, u
end

--- Hold orders for a player's escort Fs (wingman, squad; false skipped): pointing at At farther than HOLD_NEAR from
--- the player's Here makes them hold there ("hold"); nearer calls them back to follow ("follow"); no escort: nil.
E.HOLD_NEAR = 400
function E.HoldOrder(fs, at, here)
	local follow, any = at:DistToSqr(here) < E.HOLD_NEAR * E.HOLD_NEAR, false
	for _, f in ipairs(fs) do
		if f then f.HoldPos, any = not follow and Vector(at.x, at.y, at.z) or nil, true end
	end
	return any and (follow and "follow" or "hold") or nil
end

if concommand then
	concommand.Add("pb_spot", function(ply)
		if not IsValid(ply) then return end
		local ok, why = E.Spot(ply, CurTime())
		if not ok and why and PB.NotifyPlayer then PB.NotifyPlayer(ply, why) end
	end, nil, "Spot the enemy under your crosshair for your side; at open ground your escort holds there, at your feet it follows again (bind a key to it).")
	concommand.Add("pb_ping", function(ply, _, args)
		local idx = tonumber(args and args[1])
		local ignore = args and args[2] == "ignore"
		local ok, r = E.Ping(ply, idx and Entity(idx) or nil, ignore and "ignore" or nil)
		if PB.NotifyPlayer then
			local name = ok and (r.GetZoneName and r:GetZoneName() or "that zone")
			PB.NotifyPlayer(ply, ok and (ignore and ("Your side will leave " .. name .. " alone for 2 minutes.")
				or ("Your side will push for " .. name .. " for 2 minutes, when it can win it.")) or r,
				ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Mark the capture zone you are aiming at (or zone index [push|ignore]) for your side for 2 minutes.")
	concommand.Add("pb_request_armor", function(ply)
		local ok, r = E.Wing(ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(ply, ok and ("A " .. (r.Role or "vehicle") .. " is coming to fly wing for you. Ask again to dismiss it.") or r, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call the nearest free friendly vehicle to follow and fight beside you (again to dismiss).")
	concommand.Add("pb_request_escort", function(ply)
		local ok, r = E.Request(ply)
		if PB.NotifyPlayer then
			local vet = ok and ({ "veteran ", "elite " })[r.Vet or 0] or ""
			PB.NotifyPlayer(ply, ok and ("A " .. vet .. "squad is on its way to escort you. Ask again to dismiss it.") or r, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call your side's best nearby infantry squad to escort you (again to dismiss).")
end
if hook then
	hook.Add("PlayerDisconnected", "PB_EscortRelease", function(ply) E.Release(E.Of(ply)) end)
	hook.Add("PB_NPCKilled", "PB_Orders", function(npc, attacker)
		local sq = npc.PB_Officer and npc.PB_Squad
		if not (sq and IsValid(attacker) and attacker:IsPlayer() and IsValid(sq.Base)) then return end
		local mine = PB.PlayerBase and PB.PlayerBase(attacker)
		if not (IsValid(mine) and PB.BasesHostile(mine, sq.Base)) then return end
		local list, now = E.OrdersReveal(Gather(), sq.Base, npc:GetPos()), CurTime()
		for _, u in ipairs(list) do Reveal(u, mine, attacker, now, E.ORDERS_LIFE) end
		if #list > 0 and PB.NotifySide then
			PB.NotifySide(mine, attacker:Nick() .. " took orders off a dead " .. sq.Base:GetFactionName() .. " officer: " .. #list .. " enemy positions marked.", Color(255, 150, 60))
		end
	end)
	hook.Add("PlayerButtonDown", "PB_Spot", function(ply, button)
		if button ~= ply:GetInfoNum("pb_spot_key", MOUSE_MIDDLE or 109) then return end
		local ok, why = E.Spot(ply, CurTime())
		if not ok and why and PB.NotifyPlayer and IsValid(PB.PlayerBase(ply)) then PB.NotifyPlayer(ply, why) end
	end)
end
