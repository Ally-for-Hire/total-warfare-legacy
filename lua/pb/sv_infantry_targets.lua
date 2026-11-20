-- Infantry anti-armour targets beyond PB's own vehicles, and damage attribution for infantry weapons.
-- Players' contraptions come from CFW (an ACF-3 requirement) with every call guarded: the vehicle or aircraft a player
-- sits in, plus big ACF contraptions players own. Hostility is decided per squad by PB.PlayerHostileTo (sv_factions.lua).

local CurTime, IsValid = CurTime, IsValid
local Inf = PB.Infantry

local function Root(E)
	for _ = 1, 8 do
		local P = E:GetParent()
		if not IsValid(P) then break end
		E = P
	end
	return E
end

-- Players' contraptions: the one a player sits in, plus big ACF contraptions they own (CFW data; optional, pcall).
local PlayerTargets, NextPlayerScan = {}, 0
function Inf.ConOf(E) local Ok, Con = pcall(E.CFW_GetContraption, E) return Ok and Con or nil end
--- Hostile-able player contraptions, rescanned every 2 s: { Key = contraption, Ent, Ply, Con, Role, Value, Escorts }.
function Inf.PlayerTargets(Now)
	if Now < NextPlayerScan then return PlayerTargets end
	NextPlayerScan = Now + 2
	PlayerTargets = {}
	local Seen = {}
	local function Add(Con, Ent, Ply, Manned)
		if Seen[Con] or Ent.PB_Unit then return end
		Seen[Con] = true
		local Mass = tonumber(Con.totalMass) or 0
		PlayerTargets[#PlayerTargets + 1] = { Key = Con, Ent = Root(Ent), Ply = Ply, Con = Con, Role = Mass >= 20000 and "MBT" or "LT",
			Value = math.Clamp(Mass / 100, 40, 500) * (Manned and 1.5 or 1), Escorts = 0 }
	end
	for _, P in ipairs(player.GetAll()) do
		local Veh = P:Alive() and P:InVehicle() and P:GetVehicle()
		local Con = IsValid(Veh) and Inf.ConOf(Veh)
		if Con then Add(Con, Veh, P, true) end
	end
	if CFW and istable(CFW.Contraptions) then
		local N = 0
		for Con in pairs(CFW.Contraptions) do
			N = N + 1
			if N > 256 then break end
			local E = istable(Con.ents) and next(Con.ents)
			local Owner = IsValid(E) and E.CPPIGetOwner and E:CPPIGetOwner()
			if IsValid(Owner) and Owner:IsPlayer() and (tonumber(Con.totalMass) or 0) >= 3000 and istable(Con.entsbyclass)
				and (Con.entsbyclass.acf_engine or Con.entsbyclass.acf_gun or Con.entsbyclass.acf_turret) then
				Add(Con, E, Owner, false)
			end
		end
	end
	return PlayerTargets
end

-- Attribution: which infantry weapon hurt a PB unit (guided missile or ACF SWEP), so kills can be credited ------------
local function InfantryKind(Infl, Att)
	if IsValid(Infl) and Infl.PB_ATMissile then return "missile", Infl.PB_ATM end
	local Own = IsValid(Infl) and (Infl.Owner or Infl:GetOwner())
	local Squad = IsValid(Own) and Own.PB_Squad or IsValid(Att) and Att.PB_Squad
	if not Squad then return end
	local Class = IsValid(Infl) and Infl:GetClass() or ""
	-- ACF SWEP rounds name the weapon or the pack's acf_missile (gone already when its HEAT jet lands, so a launch in
	-- the last 8 s counts too); anything else a soldier does is HL2 small arms.
	local Shooter = IsValid(Own) and Own or Att
	local SM = IsValid(Infl) and Infl.PB_ATM or IsValid(Shooter) and Shooter.PB_SwepM
	if SM and CurTime() - SM.Born > 8 then SM = nil end
	if Class == "acf_missile" or string.sub(Class, 1, 10) == "weapon_acf" or (Class == "" and SM) then return "swep", SM end
	return "smallarms"
end

local function Amount(Result)
	if not (istable(Result) and Result.Compute) then return 0 end
	local Ok, R = pcall(Result.Compute, Result)
	return Ok and istable(R) and tonumber(R.Damage) or 0
end

hook.Add("ACF_OnDamageEntity", "PB_InfantryAT", function(Ent, Result, DmgInfo)
	local U = Ent.PB_Unit
	if not (U and U.Alive and DmgInfo and DmgInfo.GetInflictor) then return end
	local Kind, M = InfantryKind(DmgInfo:GetInflictor(), DmgInfo.GetAttacker and DmgInfo:GetAttacker())
	if not Kind then return end
	local Dmg = Amount(Result)
	if Kind ~= "smallarms" then U.InfHit, U.InfHitT, U.InfHitM = Kind, CurTime(), M end
	if M then
		M.Dmg = M.Dmg + Dmg
		if M.Squad then M.Squad.ATDmg = (M.Squad.ATDmg or 0) + Dmg end -- squad composition score (Inf.ComposeAT)
	end
	hook.Run("PB_ATDamage", U, Kind, Dmg)
end)

hook.Add("PB_UnitDied", "PB_InfantryAT", function(U)
	if not (U.InfHit and CurTime() - (U.InfHitT or 0) < 20) then return end
	local M = U.InfHitM
	if M then
		M.Killed = true
		if M.Squad then M.Squad.ATKills = (M.Squad.ATKills or 0) + 1 end
	end
	hook.Run("PB_ATKill", U, U.InfHit)
end)

-- Hunting: squads go after lone hostile vehicles on purpose (owner: little units deliberately kill solo big units) ------
--- Gives a squad a standoff order against the best lone hostile vehicle within Radius. Returns true when it hunts.
--- Lone = at most one friendly vehicle near it; value and loneliness decide, the goal is half the launch range away.
--- Leash: a hunt is anchored where it began; a target farther than Radius + HUNT_LEASH from that anchor is let go (a
--- vehicle that keeps backing off cannot drag the squad across the map one re-centred hunt at a time), and the squad
--- returns to its escort or capture duty. The first search is unchanged (the anchor is where the squad stands).
local HUNT_LEASH = 1500
Inf.HUNT_LEASH = HUNT_LEASH
function Inf.Hunt(Squad, Now, Radius)
	local Lead = Squad.Members and Squad.Members[1]
	local From = Squad.Pos or IsValid(Lead) and Lead:GetPos()
	if not (From and Inf.ATTargets) then return false end
	local Anchor = Squad.HuntAnchor or From
	local Leash2 = (Radius + HUNT_LEASH) ^ 2
	local Best, BestS
	for _, T in ipairs(Inf.ATTargets(Now)) do
		local Esc = T.Escorts or 0
		if Esc <= 1 and T.P and T.P:DistToSqr(Anchor) < Leash2 and Inf.ATHostile(Squad, T) then
			local D = T.P:Distance(From)
			local S = D < Radius and (T.Value or 100) / (1 + Esc) * (1 - 0.5 * D / Radius)
			if S and (not BestS or S > BestS) then Best, BestS = T, S end
		end
	end
	if not Best then Squad.HuntAnchor = nil return false end
	Squad.HuntAnchor = Anchor
	local Away = Vector(From.x - Best.P.x, From.y - Best.P.y, 0)
	local L = Away:Length()
	local Stand = math.min(PB.ATAim.Standoff(PB.CV.ATRange:GetFloat(), Best.Role), L)
	local Goal = L > 1 and Best.P + Away * (Stand / L) or From
	local V = Best.V
	local Spd = V and math.sqrt(V.x * V.x + V.y * V.y) or 0
	if Spd > 150 then -- ambush: wait beside its predicted path (on the squad's side) instead of chasing it
		local Fut = Best.P + Vector(V.x, V.y, 0) * math.min(6, L / Spd)
		local Side = Vector(-V.y / Spd, V.x / Spd, 0)
		if Side:Dot(From - Fut) < 0 then Side = -Side end
		Goal = Fut + Side * PB.ATAim.Standoff(PB.CV.ATRange:GetFloat(), Best.Role)
	end
	if not (Squad.Order and Squad.Order.Type == "hunt" and Squad.Order.Target == Best and Squad.Order.Pos:DistToSqr(Goal) < 250 * 250) then
		Inf.SetOrder(Squad, { Type = "hunt", Pos = Goal, Target = Best })
	end
	return true
end
