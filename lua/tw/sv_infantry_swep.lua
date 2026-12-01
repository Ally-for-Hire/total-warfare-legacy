-- AT soldiers fire the ACF SWEP pack's own launchers (SMAW, panzerschreck, bazooka) at vehicles, steered by TW.
--
-- Why TW pulls the trigger (dev/docs/SWEPS.md "Why the bazooka did no vehicle damage"): the pack has no NPCShoot_Primary,
-- so the engine fires an NPC's SWEP only at its GetEnemy(), and an ACF contraption is never an NPC enemy. The SWEP
-- itself works for NPCs (identity shim, Inf.ShimOwner): PrimaryAttack spawns the pack's real ACF missile (M6A3 HEAT)
-- from Owner:GetShootPos() along SWEP:ResolveAim(), which for an NPC is its GetAimVector (where its enemy is). So TW
-- gives the weapon a per-instance ResolveAim that returns TW's lead angle while TW fires, and the engine's own aim
-- otherwise. The addon is not edited; nothing global changes; every SWEP call is pcalled.
--
-- Cost: one launch per AT soldier per cooldown; one small sphere query per launch to tag the missile.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf, Aim = TW.Infantry, TW.ATAim

-- The pack's shoulder launchers, fastest rocket first: SMAW 83 mm 208 m/s, panzerschreck 88 mm 110 m/s, bazooka 60 mm
-- 82 m/s (pack 3f90fc5). AT soldiers carry every one that is installed; TW picks one per shot by target speed.
Inf.AT_LAUNCHERS = { "weapon_acf3r_smaw", "weapon_acf_panzerschreck", "weapon_acf_bazooka" }
local IsLauncher = {}
for _, cls in ipairs(Inf.AT_LAUNCHERS) do IsLauncher[cls] = true end
local Installed
--- Installed pack launchers, in Inf.AT_LAUNCHERS order (cached; empty without the pack).
function Inf.Launchers()
	if Installed then return Installed end
	Installed = {}
	for _, c in ipairs(Inf.AT_LAUNCHERS) do if weapons.Get(c) then Installed[#Installed + 1] = c end end
	return Installed
end
local UP = Vector(0, 0, 1)
local Gravity = GetConVar("sv_gravity")

local function TWResolveAim(self)
	local aim = self.TW_AimAng
	if aim then return aim end
	return self.TW_OrigResolveAim(self)
end

local function Steerable(weapon)
	if not (IsValid(weapon) and IsLauncher[weapon:GetClass()] and isfunction(weapon.PrimaryAttack) and isfunction(weapon.ResolveAim)) then return end
	if weapon.ResolveAim ~= TWResolveAim then
		weapon.TW_OrigResolveAim, weapon.ResolveAim = weapon.ResolveAim, TWResolveAim
	end
	return weapon
end

--- The soldier's pack launcher of Class (any held one when Class is nil, the active one first), or nil when he holds
--- none TW can steer.
function Inf.SwepOf(npc, class)
	if not IsValid(npc) then return end
	local active = npc:GetActiveWeapon()
	if IsValid(active) and (not class or active:GetClass() == class) and Steerable(active) then return active end
	local ok, items = pcall(npc.GetWeapons, npc)
	if not (ok and istable(items)) then return end
	for _, weapon in ipairs(items) do
		if IsValid(weapon) and (not class or weapon:GetClass() == class) and Steerable(weapon) then return weapon end
	end
end

--- Classes of the pack launchers the soldier holds (Out is reused).
function Inf.HeldLaunchers(npc, out)
	for i = #out, 1, -1 do out[i] = nil end
	local ok, items = pcall(npc.GetWeapons, npc)
	if ok and istable(items) then
		for _, weapon in ipairs(items) do if IsValid(weapon) and IsLauncher[weapon:GetClass()] then out[#out + 1] = weapon:GetClass() end end
	end
	return out
end

--- Aim angle for a dumb rocket of Speed (u/s) from Start: intercept lead plus the drop over the flight time.
function Inf.SwepAim(start, targetPos, targetVel, speed, gravity)
	local lead, flightTime = Aim.LeadPoint(start, targetPos, targetVel, speed, 3)
	flightTime = flightTime or start:Distance(lead) / speed
	return (lead + UP * (0.5 * gravity * flightTime * flightTime) - start):Angle()
end

local function TagMissile(pos, npc, missile)
	for _, ent in ipairs(ents.FindInSphere(pos, 160)) do
		if ent:GetClass() == "acf_missile" and ent.Owner == npc and not ent.TW_ATM then ent.TW_ATM = missile return ent end
	end
end

--- Fires the soldier's ACF launcher at target T (sv_infantry_targets.lua target record). Returns the outcome record or nil.
function Inf.FireSwep(npc, target, targetPos, targetVel, ctx, rangeKey, class)
	local weapon = Inf.SwepOf(npc, class)
	if not weapon then return end
	if npc:GetActiveWeapon() ~= weapon then pcall(npc.SelectWeapon, npc, weapon:GetClass()) end -- TW fires it either way; this is the look
	local okPos, start = pcall(npc.GetShootPos, npc)
	if not (okPos and isvector(start)) then start = npc:GetPos() + UP * 60 end
	local speed = (tonumber(weapon.ACFMuzzleVel) or 82) * 39.37
	local ang = Inf.SwepAim(start, targetPos, targetVel, speed, Gravity and Gravity:GetFloat() or 600)
	npc:SetAngles(Angle(0, ang.y, 0)) -- face the shot so the launch reads right
	local clip = weapon:Clip1()
	if clip < 1 then weapon:SetClip1(1) clip = 1 end
	if isfunction(weapon.CancelReload) then pcall(weapon.CancelReload, weapon) end
	weapon.TW_AimAng = ang
	local ok, err = pcall(weapon.PrimaryAttack, weapon)
	weapon.TW_AimAng = nil
	if not ok then
		if not Inf.SwepErrSaid then Inf.SwepErrSaid = true ErrorNoHalt("[TW] ACF launcher failed for an NPC: " .. tostring(err) .. "\n") end
		return
	end
	if weapon:Clip1() >= clip then return end -- the SWEP refused the shot (ACF_FireShell hook, reload, ...)
	local missile = { Owner = npc, Squad = npc.TW_Squad, Target = target, Born = CurTime(), Ctx = ctx, RangeKey = rangeKey,
		Weapon = "swep", Launcher = weapon:GetClass(), Dmg = 0, Value = target.Value or 100 }
	missile.Ent = TagMissile(start, npc, missile)
	npc.TW_SwepM = missile
	hook.Run("TW_ATLaunched", npc, target.Unit or target, "swep")
	return missile
end
