-- Anti-armour and anti-air infantry fallback: when the ACF SWEP pack is missing, soldiers marked PB_AT launch a guided
-- missile (an HL2 rpg_missile that PB steers) at the nearest hostile PB vehicle in range and line of sight. It detonates
-- with an ACF explosion sized by pb_at_filler, so one hit hurts armour badly. Aircraft count the same as ground
-- vehicles: any hostile unit is a target.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = PB.Infantry

Inf.Missiles = Inf.Missiles or {}

local SPEED, TURN, FUSE, LIFE = 1700, 0.35, 160, 12 -- units/s, steering blend per step, proximity fuse radius, seconds
local Trace, TraceOut = { mask = MASK_SOLID_BRUSHONLY, output = {} }, nil
TraceOut = Trace.output

local function Hostile(Squad, Unit)
	return Unit.Alive and Unit.Pos and IsValid(Squad.Base) and PB.BasesHostile(Squad.Base, Unit.Base)
end

local function Aim(Unit)
	local Lead = (Unit.Vel or vector_origin) * 0.15
	return Unit.Pos + Lead + Vector(0, 0, 50)
end

local function Visible(From, To)
	Trace.start, Trace.endpos = From, To
	util.TraceLine(Trace)
	return not TraceOut.Hit
end

local function Detonate(M, Pos, Why)
	local Filler = PB.CV.ATFiller:GetFloat()
	local Owner = IsValid(M.Owner) and M.Owner or game.GetWorld()
	local Ok = false
	if ACF and ACF.Damage and ACF.Damage.createExplosion and ACF.Damage.Objects and ACF.Damage.Objects.DamageInfo then
		Ok = pcall(function()
			local Info = ACF.Damage.Objects.DamageInfo(Owner, IsValid(M.Ent) and M.Ent or Owner)
			ACF.Damage.createExplosion(Pos, Filler, Filler * 1.2, {}, Info)
			if ACF.Damage.explosionEffect then ACF.Damage.explosionEffect(Pos, nil, Filler) end
		end)
	end
	if not Ok then util.BlastDamage(IsValid(M.Ent) and M.Ent or Owner, Owner, Pos, 400, 400) end -- ACF missing: plain blast
	local Fx = EffectData()
	Fx:SetOrigin(Pos)
	util.Effect("Explosion", Fx, true, true)
	hook.Run("PB_ATDetonated", M, Pos, Why)
end

--- Launches a guided missile from a soldier at a PB unit. Returns true when it left the tube.
function Inf.LaunchMissile(NPC, Unit)
	if not (IsValid(NPC) and Unit and Unit.Alive) then return false end
	local Start = NPC:GetPos() + Vector(0, 0, 60) + NPC:GetForward() * 20
	local Ent = ents.Create("rpg_missile")
	if not IsValid(Ent) then return false end
	Ent:SetPos(Start)
	local Dir = (Aim(Unit) - Start):GetNormalized()
	Ent:SetAngles(Dir:Angle())
	Ent:SetOwner(NPC)
	Ent.PB_ATMissile = true
	Ent:Spawn()
	Ent:SetLocalVelocity(Dir * SPEED)
	NPC:EmitSound("Weapon_RPG.NPC_Single")
	Inf.Missiles[#Inf.Missiles + 1] = { Ent = Ent, Owner = NPC, Squad = NPC.PB_Squad, Target = Unit, Born = CurTime() }
	hook.Run("PB_ATLaunched", NPC, Unit)
	return true
end

-- Soldiers choose and fire ---------------------------------------------------------------------------------------
PB.Sched.Every("infantry_at", 1, function(Now)
	if Inf.HasSweps() then return end -- real launchers do the work
	local Range2 = PB.CV.ATRange:GetFloat() ^ 2
	local Cool = PB.CV.ATCooldown:GetFloat()
	Inf.EachMember(function(NPC, Squad)
		if not (NPC.PB_AT and IsValid(NPC)) or Now < (NPC.PB_NextMissile or 0) then return end
		local Eye = NPC:GetPos() + Vector(0, 0, 60)
		local Best, BestD = nil, Range2
		for _, U in ipairs(PB.Units.All()) do
			if Hostile(Squad, U) then
				local D = U.Pos:DistToSqr(Eye)
				if D < BestD and Visible(Eye, Aim(U)) then Best, BestD = U, D end
			end
		end
		if Best then
			NPC.PB_NextMissile = Now + Cool * math.Rand(0.8, 1.2)
			Inf.LaunchMissile(NPC, Best)
		end
	end)
end)

-- Guidance: steer every missile toward its target, detonate on proximity or impact ---------------------------------------
PB.Sched.Every("infantry_missiles", 0.1, function(Now)
	local List = Inf.Missiles
	for I = #List, 1, -1 do
		local M = List[I]
		local Ent = M.Ent
		if not IsValid(Ent) then
			hook.Run("PB_ATEnded", M, "vanished") -- the engine exploded or removed it (touch, damage)
			table.remove(List, I)
		else
			local Pos = Ent:GetPos()
			local T = M.Target
			if not (T and T.Alive and T.Pos) then
				M.Target = nil
				for _, U in ipairs(PB.Units.All()) do -- retarget to the nearest hostile unit within 2500 u
					if M.Squad and Hostile(M.Squad, U) and U.Pos:DistToSqr(Pos) < 2500 * 2500 then M.Target = U break end
				end
				T = M.Target
			end
			if T and Pos:DistToSqr(Aim(T)) < FUSE * FUSE then
				Detonate(M, Pos, "fuse")
				Ent:Remove()
				table.remove(List, I)
			elseif Now - M.Born > LIFE or not T then
				Detonate(M, Pos, T and "life" or "lost") -- out of fuel or nothing left to chase
				Ent:Remove()
				table.remove(List, I)
			else
				local Want = (Aim(T) - Pos):GetNormalized()
				local Cur = Ent:GetVelocity():GetNormalized()
				if Cur:LengthSqr() < 0.5 then Cur = Ent:GetForward() end
				local Dir = (Cur * (1 - TURN) + Want * TURN):GetNormalized()
				Ent:SetAngles(Dir:Angle())
				Ent:SetLocalVelocity(Dir * SPEED)
			end
		end
	end
end)

-- Attribution: which infantry weapon hurt a PB unit (guided missile or ACF SWEP), so kills can be credited ------------
local function InfantryKind(Inf, Att)
	if IsValid(Inf) and Inf.PB_ATMissile then return "missile" end
	local Own = IsValid(Inf) and (Inf.Owner or Inf:GetOwner())
	if IsValid(Own) and Own.PB_Squad then return "swep" end
	if IsValid(Att) and Att.PB_Squad then return "swep" end
end

hook.Add("ACF_OnDamageEntity", "PB_InfantryAT", function(Ent, _, DmgInfo)
	local U = Ent.PB_Unit
	if not (U and U.Alive and DmgInfo and DmgInfo.GetInflictor) then return end
	local Kind = InfantryKind(DmgInfo:GetInflictor(), DmgInfo.GetAttacker and DmgInfo:GetAttacker())
	if not Kind then return end
	U.InfHit, U.InfHitT = Kind, CurTime()
	hook.Run("PB_ATDamage", U, Kind, DmgInfo.GetDamage and DmgInfo:GetDamage() or 0)
end)

hook.Add("PB_UnitDied", "PB_InfantryAT", function(U)
	if U.InfHit and CurTime() - (U.InfHitT or 0) < 20 then hook.Run("PB_ATKill", U, U.InfHit) end
end)
