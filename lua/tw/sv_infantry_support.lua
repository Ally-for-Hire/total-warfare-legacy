-- Squads around a player: where they keep (Inf.SupportGoal), whom they shoot for the player (Inf.CoverFire), and the side's
-- general leaning toward the ground the player pushes into. For the squads the player leads (sv_escort.lua) and, with
-- tw_player_friend, for up to two nearby squads of one side that work around the player without being asked. Joined
-- players back their own side; others, the side nearest them.
local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = TW.Infantry

local JOIN, KEEP, SLOTS = 4000, 7000, 2
local CLOSE_SIDE, COVER_SIDE, WIDER, AHEAD, COVER_BACK, MOVING = 260, 620, 400, 220, 220, 120
local MARK_FOR, PING_EVERY, PING_AHEAD, EVERY = 8, 20, 1500, 1
local EYE, DROP = Vector(0, 0, 60), Vector(0, 0, 200)

--- Is Ply someone to follow? Not while watching or flying about in noclip.
function Inf.Afoot(ply)
	return IsValid(ply) and ply:Alive() and ply:GetObserverMode() == (OBS_MODE_NONE or 0) and (ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_NOCLIP)
end

--- Is Ply someone squads rally to unasked?
function Inf.Friend(ply)
	local cv = TW.CV.PlayerFriend
	return cv ~= nil and cv:GetBool() and Inf.Afoot(ply)
end

--- How fast Ply moves over the ground, or the seat they are in.
function Inf.Pace(ply)
	local seat = ply:InVehicle() and ply:GetVehicle()
	local vel = IsValid(seat) and seat:GetVelocity() or ply:GetVelocity()
	return vel:Length2D()
end

local Look = { mask = MASK_SOLID_BRUSHONLY, output = {} }
--- Where the Slot-th squad with Ply goes, out of the line of aim: the first ahead on the right, the second wide on the
--- left, each further one wider and further back. Short of a wall; on the player when there is no floor there.
function Inf.SupportGoal(ply, slot)
	local at, face, rank = ply:GetPos(), Angle(0, ply:EyeAngles().y, 0), math.floor((slot - 1) / 2)
	local side = slot % 2 == 1 and CLOSE_SIDE + rank * WIDER or -COVER_SIDE - rank * WIDER
	local goal = at + face:Forward() * (AHEAD - (slot - 1) * COVER_BACK) + face:Right() * side
	Look.start, Look.endpos = at + EYE, goal + EYE
	util.TraceLine(Look)
	if Look.output.Hit then goal = at + (goal - at) * math.max(0, Look.output.Fraction - 0.15) end
	Look.start, Look.endpos = goal + EYE, goal - DROP
	util.TraceLine(Look)
	return Look.output.Hit and Look.output.HitPos * 1 or at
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
	local squad = TW.Least(Inf.Squads, function(squad) return Free(squad) and At(squad):DistToSqr(here) end, JOIN * JOIN)
	return squad and squad.Base
end

--- Whoever hurt the player, or the player hurt, is fair game for every rifle of Squad that can see them.
function Inf.CoverFire(ply, squad, now)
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
	if Inf.Pace(ply) <= MOVING and now - (ply.TW_Flash or -1e9) > MARK_FOR then return end
	ply.TW_LeanAt = now + PING_EVERY
	local at = ply:GetPos() + Angle(0, ply:EyeAngles().y, 0):Forward() * PING_AHEAD
	local zone = TW.Regions.At(at.x, at.y)
	if zone then TW.Intel.Ping(side, zone, now) end
end

--- One pass for Ply: their general leans with them, and squads that help unasked (tw_player_friend) are let go when
--- they no longer fit, and the nearest free ones taken for empty slots.
function Inf.Support(ply, now)
	local held, on = {}, Inf.Friend(ply)
	local here, mine = ply:GetPos(), TW.PlayerBase(ply)
	if IsValid(mine) and Inf.Afoot(ply) and TW.Escort.Led(ply)[1] then Lean(ply, mine, now) end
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
			local best = TW.Least(Inf.Squads, function(squad)
				return Free(squad) and not TW.BasesHostile(side, squad.Base) and At(squad):DistToSqr(here)
			end, JOIN * JOIN)
			if best then
				TW.Escort.Lead(ply, best)
				best.Volunteer, held[slot] = slot, best
			end
		end
	end
	if held[1] then Lean(ply, side, now) end
end

-- The menu's "You in the war" dial (sh_broad.lua): neutral is a friend; fair game and hunted are not.
if cvars and cvars.AddChangeCallback then
	cvars.AddChangeCallback("tw_player_role", function(_, _, value)
		RunConsoleCommand("tw_player_friend", (tonumber(value) or 0) < 0.5 and "1" or "0")
	end, "TW_Friend")
end

TW.Every("TW_InfantrySupport", EVERY, function(now)
	if not TW.Escort then return end
	for _, ply in ipairs(player.GetHumans()) do Inf.Support(ply, now) end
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
