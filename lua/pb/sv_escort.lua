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
function E.Of(Ply)
	for _, S in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do if S.EscortPly == Ply then return S end end
end

--- Ends an escort; the commander gives the squad a job again on its next pass.
function E.Release(S, Why)
	if not S then return end
	local Ply = S.EscortPly
	S.EscortPly = nil
	S.Order = nil
	if IsValid(Ply) and PB.NotifyPlayer and Why then PB.NotifyPlayer(Ply, "Your escort is leaving (" .. Why .. ").") end
end

--- Asks for an escort (or dismisses the current one). Returns true and the squad, or false and why.
function E.Request(Ply)
	if not (IsValid(Ply) and Ply:IsPlayer() and Ply:Alive()) then return false, "Players only." end
	local Cur = E.Of(Ply)
	if Cur then E.Release(Cur, "dismissed") return false, "Escort dismissed." end
	local Mine = PB.PlayerBase and PB.PlayerBase(Ply)
	if not IsValid(Mine) then return false, "Join a side first (PB menu), then call for an escort." end
	local Here, Best, BestD = Ply:GetPos(), nil, REACH2
	for _, S in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		if not S.EscortPly and IsValid(S.Base) and not PB.BasesHostile(S.Base, Mine) and S.Pos and #S.Members > 0 then
			local D = S.Pos:DistToSqr(Here)
			if D < BestD then Best, BestD = S, D end
		end
	end
	if not Best then return false, "No friendly squad is near enough to come." end
	if PB.Infantry.Attach then PB.Infantry.Attach(Best, nil) end
	Best.EscortPly, Best.HuntAnchor = Ply, nil
	PB.Infantry.SetOrder(Best, { Type = "escort_player", Pos = Here })
	return true, Best
end

--- Squad think hook: keeps an escort's goal on its player, or ends it. Returns true while it escorts.
function E.Think(S)
	local Ply = S.EscortPly
	if not Ply then return false end
	if not (IsValid(Ply) and Ply:Alive()) then E.Release(S, "you fell") return false end
	local Mine = PB.PlayerBase and PB.PlayerBase(Ply)
	if not IsValid(Mine) or PB.BasesHostile(S.Base, Mine) then E.Release(S, "you left the side") return false end
	if not (S.Order and S.Order.Type == "escort_player") then S.Order = { Type = "escort_player" } end
	S.Order.Pos = Ply:GetPos()
	return true
end

--- Pings the zone nearest Ply's crosshair for Ply's side (Intel.Ping): its general values it more for a while.
local PING_REACH2 = 3000 * 3000
function E.Ping(Ply)
	if not (IsValid(Ply) and Ply:IsPlayer()) then return false, "Players only." end
	local Mine = PB.PlayerBase and PB.PlayerBase(Ply)
	if not IsValid(Mine) then return false, "Join a side first (PB menu), then ping an objective." end
	local Tr = Ply:GetEyeTrace()
	local At = Tr and Tr.Hit and Tr.HitPos or Ply:GetPos()
	local Best, BestD = nil, PING_REACH2
	for _, Z in ipairs(PB.Zones and PB.Zones.All() or {}) do
		local D = Z:GetPos():DistToSqr(At)
		if D < BestD then Best, BestD = Z, D end
	end
	if not Best then return false, "Aim at (or near) a capture zone to ping it." end
	PB.Intel.Ping(Mine, Best, CurTime())
	return true, Best
end

if concommand then
	concommand.Add("pb_ping", function(Ply)
		local Ok, R = E.Ping(Ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(Ply, Ok and ("Your side will push for " .. (R.GetZoneName and R:GetZoneName() or "that zone") .. " for 2 minutes, when it can win it.") or R,
				Ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Mark the capture zone you are aiming at as your side's objective for 2 minutes.")
	concommand.Add("pb_request_escort", function(Ply)
		local Ok, R = E.Request(Ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(Ply, Ok and "A squad is on its way to escort you. Ask again to dismiss it." or R, Ok and Color(130, 230, 140) or nil)
		end
	end, nil, "Call the nearest friendly infantry squad to escort you (again to dismiss).")
end
if hook then
	hook.Add("PlayerDisconnected", "PB_EscortRelease", function(Ply) E.Release(E.Of(Ply)) end)
end
