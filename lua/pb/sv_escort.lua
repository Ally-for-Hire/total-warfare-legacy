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
	s.EscortPly = nil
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
	local here, best, bestD = ply:GetPos(), nil, REACH2
	for _, s in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		if not s.EscortPly and IsValid(s.Base) and not PB.BasesHostile(s.Base, mine) and s.Pos and #s.Members > 0 then
			local d = s.Pos:DistToSqr(here)
			if d < bestD then best, bestD = s, d end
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
	s.Order.Pos = ply:GetPos()
	return true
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

if concommand then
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
	concommand.Add("pb_request_escort", function(ply)
		local ok, r = E.Request(ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(ply, ok and "A squad is on its way to escort you. Ask again to dismiss it." or r, ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call the nearest friendly infantry squad to escort you (again to dismiss).")
end
if hook then
	hook.Add("PlayerDisconnected", "PB_EscortRelease", function(ply) E.Release(E.Of(ply)) end)
end
