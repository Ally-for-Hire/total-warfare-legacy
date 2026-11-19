-- AT soldiers fire the ACF SWEP pack's own launcher (weapon_acf_bazooka) at vehicles, steered by PB.
--
-- Why PB pulls the trigger (docs/SWEPS.md "Why the bazooka did no vehicle damage"): the pack has no NPCShoot_Primary,
-- so the engine fires an NPC's SWEP only at its GetEnemy(), and an ACF contraption is never an NPC enemy. The SWEP
-- itself works for NPCs (identity shim, Inf.ShimOwner): PrimaryAttack spawns the pack's real ACF missile (M6A3 HEAT)
-- from Owner:GetShootPos() along SWEP:ResolveAim(), which for an NPC is its GetAimVector (where its enemy is). So PB
-- gives the weapon a per-instance ResolveAim that returns PB's lead angle while PB fires, and the engine's own aim
-- otherwise. The addon is not edited; nothing global changes; every SWEP call is pcalled.
--
-- Cost: one launch per AT soldier per cooldown; one small sphere query per launch to tag the missile.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = PB.Infantry, PB.ATAim

Inf.AT_SWEP = "weapon_acf_bazooka"
local UP = Vector(0, 0, 1)
local Gravity = GetConVar("sv_gravity")

local function PBResolveAim(self)
	local A = self.PB_AimAng
	if A then return A end
	return self.PB_OrigResolveAim(self)
end

--- The soldier's pack launcher, or nil when he does not hold one PB can steer.
function Inf.SwepOf(NPC)
	local W = IsValid(NPC) and NPC:GetActiveWeapon()
	if not (IsValid(W) and W:GetClass() == Inf.AT_SWEP and isfunction(W.PrimaryAttack) and isfunction(W.ResolveAim)) then return end
	if W.ResolveAim ~= PBResolveAim then
		W.PB_OrigResolveAim, W.ResolveAim = W.ResolveAim, PBResolveAim
	end
	return W
end

--- Aim angle for a dumb rocket of Speed (u/s) from Start: intercept lead plus the drop over the flight time.
function Inf.SwepAim(Start, TP, TV, Speed, G)
	local Lead, T = Aim.LeadPoint(Start, TP, TV, Speed, 3)
	T = T or Start:Distance(Lead) / Speed
	return (Lead + UP * (0.5 * G * T * T) - Start):Angle()
end

local function TagMissile(Pos, NPC, M)
	for _, E in ipairs(ents.FindInSphere(Pos, 160)) do
		if E:GetClass() == "acf_missile" and E.Owner == NPC and not E.PB_ATM then E.PB_ATM = M return E end
	end
end

--- Fires the soldier's ACF launcher at target T (sv_infantry_at.lua target record). Returns the outcome record or nil.
function Inf.FireSwep(NPC, T, TP, TV, Ctx, RangeKey)
	local W = Inf.SwepOf(NPC)
	if not W then return end
	local OkPos, Start = pcall(NPC.GetShootPos, NPC)
	if not (OkPos and isvector(Start)) then Start = NPC:GetPos() + UP * 60 end
	local Speed = (tonumber(W.ACFMuzzleVel) or 82) * 39.37
	local Ang = Inf.SwepAim(Start, TP, TV, Speed, Gravity and Gravity:GetFloat() or 600)
	NPC:SetAngles(Angle(0, Ang.y, 0)) -- face the shot so the launch reads right
	local Clip = W:Clip1()
	if Clip < 1 then W:SetClip1(1) Clip = 1 end
	if isfunction(W.CancelReload) then pcall(W.CancelReload, W) end
	W.PB_AimAng = Ang
	local Ok, Err = pcall(W.PrimaryAttack, W)
	W.PB_AimAng = nil
	if not Ok then
		if not Inf.SwepErrSaid then Inf.SwepErrSaid = true ErrorNoHalt("[PB] ACF launcher failed for an NPC: " .. tostring(Err) .. "\n") end
		return
	end
	if W:Clip1() >= Clip then return end -- the SWEP refused the shot (ACF_FireShell hook, reload, ...)
	local M = { Owner = NPC, Squad = NPC.PB_Squad, Target = T, Born = CurTime(), Ctx = Ctx, RangeKey = RangeKey,
		Weapon = "swep", Dmg = 0, Value = T.Value or 100 }
	M.Ent = TagMissile(Start, NPC, M)
	NPC.PB_SwepM = M
	hook.Run("PB_ATLaunched", NPC, T.Unit or T, "swep")
	return M
end
