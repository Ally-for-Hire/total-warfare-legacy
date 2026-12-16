-- The player as a very powerful friend (tw_player_friend): nobody targets them, and up to two nearby squads of one side
-- work around them without being asked. One keeps close on the right, one covers wide on the left, both stay out of the
-- line of aim, shoot back at whoever shoots the player or whoever the player shoots, and the side's general leans toward
-- the ground the player is pushing into. Joined players back their own side; others, the side nearest them.
local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = TW.Infantry

local JOIN, KEEP, SLOTS = 4000, 7000, 2
local CLOSE_SIDE, COVER_SIDE, AHEAD, BEHIND, COVER_BACK, MOVING = 260, 620, 220, 200, 220, 120
local MARK_FOR, PING_EVERY, PING_AHEAD, EVERY = 8, 20, 1500, 1
local EYE = Vector(0, 0, 60)

--- Is Ply someone squads rally to? Not while watching or flying about in noclip.
function Inf.Friend(ply)
	local cv = TW.CV.PlayerFriend
	if not (cv and cv:GetBool() and IsValid(ply) and ply:Alive()) then return false end
	if ply:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return false end
	return ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_NOCLIP
end

local function Speed(ply)
	local seat = ply:InVehicle() and ply:GetVehicle()
	local vel = IsValid(seat) and seat:GetVelocity() or ply:GetVelocity()
	return vel:Length2D()
end

--- Where support squad Slot (1 close, 2 covering) goes: beside the player, ahead when they move, behind when they stop.
function Inf.SupportGoal(ply, slot)
	local face = Angle(0, ply:EyeAngles().y, 0)
	local lead = Speed(ply) > MOVING and AHEAD or -BEHIND
	if slot == 2 then lead = lead - COVER_BACK end
	local side = slot == 1 and CLOSE_SIDE or -COVER_SIDE
	return ply:GetPos() + face:Forward() * lead + face:Right() * side
end

-- A squad's place: its own, else (new, no order yet) where its first man stands.
local function At(squad)
	local man = squad.Members[1]
	return squad.Pos or IsValid(man) and man:GetPos() or nil
end
local function Free(squad)
	return not (squad.Swarm or squad.EscortPly or squad.Bailed or squad.Captive or squad.Riding)
		and IsValid(squad.Base) and #squad.Members > 0 and At(squad) ~= nil
end

-- The side the player is backing: their own, else the one already with them, else the nearest free squad's.
local function SideFor(ply, here, held)
	local mine = TW.PlayerBase(ply)
	if IsValid(mine) then return mine end
	if held[1] then return held[1].Base end
	if held[2] then return held[2].Base end
	local best, near = nil, JOIN * JOIN
	for _, squad in ipairs(Inf.Squads) do
		if Free(squad) then
			local d = At(squad):DistToSqr(here)
			if d < near then best, near = squad.Base, d end
		end
	end
	return best
end

-- Whoever hurt the player, or the player hurt, is fair game for every support rifle that can see them.
local function CoverFire(ply, squad, now)
	local mark = ply.TW_Foe
	if not (IsValid(mark) and now - (ply.TW_FoeAt or -1e9) < MARK_FOR) then return end
	local theirs = mark.TW_Squad and mark.TW_Squad.Base or mark.TW_Unit and mark.TW_Unit.Base
	if not (theirs and TW.BasesHostile(squad.Base, theirs)) then return end
	for _, man in ipairs(squad.Members) do
		if IsValid(man) and not IsValid(man:GetEnemy()) and Inf.ATVisible and Inf.ATVisible(man:GetPos() + EYE, mark:WorldSpaceCenter()) then
			man:SetEnemy(mark)
		end
	end
end

-- The general follows the push: the region ahead of an advancing or firing player is worth more for a while.
local function Lean(ply, side, now)
	if now < (ply.TW_LeanAt or 0) or not (TW.Intel and TW.Intel.Ping and TW.Regions) then return end
	if Speed(ply) <= MOVING and now - (ply.TW_Flash or -1e9) > MARK_FOR then return end
	ply.TW_LeanAt = now + PING_EVERY
	local at = ply:GetPos() + Angle(0, ply:EyeAngles().y, 0):Forward() * PING_AHEAD
	local zone = TW.Regions.At(at.x, at.y)
	if zone then TW.Intel.Ping(side, zone, now) end
end

--- Keeps a player's support squads: lets go of what no longer fits, takes the nearest free ones for empty slots.
function Inf.Support(ply, now)
	local held, on = {}, Inf.Friend(ply)
	local here = ply:GetPos()
	local mine = on and TW.PlayerBase(ply)
	for _, squad in ipairs(Inf.Squads) do
		if squad.EscortPly == ply and squad.Volunteer then
			local keep = on and #squad.Members > 0 and At(squad) and At(squad):DistToSqr(here) < KEEP * KEEP
				and not (IsValid(mine) and TW.BasesHostile(mine, squad.Base))
			if keep then held[squad.Volunteer] = squad else TW.Escort.Release(squad) end
		end
	end
	if not on then return end
	local side = SideFor(ply, here, held)
	if not IsValid(side) then return end
	for slot = 1, SLOTS do
		if not held[slot] then
			local best, near = nil, JOIN * JOIN
			for _, squad in ipairs(Inf.Squads) do
				if Free(squad) and not TW.BasesHostile(side, squad.Base) then
					local d = At(squad):DistToSqr(here)
					if d < near then best, near = squad, d end
				end
			end
			if best then
				if Inf.Attach then Inf.Attach(best, nil) end
				best.EscortPly, best.Volunteer, best.HuntAnchor = ply, slot, nil
				Inf.SetOrder(best, { Type = "escort_player", Pos = Inf.SupportGoal(ply, slot) })
				held[slot] = best
			end
		end
	end
	for slot = 1, SLOTS do
		if held[slot] then CoverFire(ply, held[slot], now) end
	end
	if held[1] then Lean(ply, side, now) end
end

-- The menu's "You in the war" dial (sh_broad.lua): neutral is a friend; fair game and hunted are not.
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_player_role", function(_, _, value)
		RunConsoleCommand("tw_player_friend", (tonumber(value) or 0) < 0.5 and "1" or "0")
	end, "TW_Friend")
end

timer.Create("TW_InfantrySupport", EVERY, 0, function()
	if not (TW.CV.Enabled:GetBool() and TW.Escort) then return end
	for _, ply in ipairs(player.GetHumans()) do Inf.Support(ply, CurTime()) end
end)

-- Who is trading fire with the player. Reads only.
hook.Add("EntityTakeDamage", "TW_SupportMark", function(ent, dmg)
	local by = dmg:GetAttacker()
	if ent:IsPlayer() then
		if IsValid(by) and (by.TW_Squad or by.TW_Unit) then ent.TW_Foe, ent.TW_FoeAt = by, CurTime() end
	elseif ent.TW_Squad and IsValid(by) and by:IsPlayer() then
		by.TW_Foe, by.TW_FoeAt = ent, CurTime()
	end
end)
