-- AT soldiers fire the ACF SWEP pack's own launchers (SMAW, panzerschreck, bazooka) at vehicles, steered by PB.
--
-- Why PB pulls the trigger (dev/docs/SWEPS.md "Why the bazooka did no vehicle damage"): the pack has no NPCShoot_Primary,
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
-- The pack's shoulder launchers, fastest rocket first: SMAW 83 mm 208 m/s, panzerschreck 88 mm 110 m/s, bazooka 60 mm
-- 82 m/s (pack 3f90fc5). AT soldiers carry every one that is installed; PB picks one per shot by target speed.
Inf.AT_LAUNCHERS = { "weapon_acf3r_smaw", "weapon_acf_panzerschreck", "weapon_acf_bazooka" }
local IsLauncher = {}
for _, C in ipairs(Inf.AT_LAUNCHERS) do IsLauncher[C] = true end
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

local function PBResolveAim(self)
	local a = self.PB_AimAng
	if a then return a end
	return self.PB_OrigResolveAim(self)
end

local function Steerable(w)
	if not (IsValid(w) and IsLauncher[w:GetClass()] and isfunction(w.PrimaryAttack) and isfunction(w.ResolveAim)) then return end
	if w.ResolveAim ~= PBResolveAim then
		w.PB_OrigResolveAim, w.ResolveAim = w.ResolveAim, PBResolveAim
	end
	return w
end

--- The soldier's pack launcher of Class (any held one when Class is nil, the active one first), or nil when he holds
--- none PB can steer.
function Inf.SwepOf(npc, class)
	if not IsValid(npc) then return end
	local a = npc:GetActiveWeapon()
	if IsValid(a) and (not class or a:GetClass() == class) and Steerable(a) then return a end
	local ok, items = pcall(npc.GetWeapons, npc)
	if not (ok and istable(items)) then return end
	for _, w in ipairs(items) do
		if IsValid(w) and (not class or w:GetClass() == class) and Steerable(w) then return w end
	end
end

--- Classes of the pack launchers the soldier holds (Out is reused).
function Inf.HeldLaunchers(npc, out)
	for i = #out, 1, -1 do out[i] = nil end
	local ok, items = pcall(npc.GetWeapons, npc)
	if ok and istable(items) then
		for _, w in ipairs(items) do if IsValid(w) and IsLauncher[w:GetClass()] then out[#out + 1] = w:GetClass() end end
	end
	return out
end

--- Aim angle for a dumb rocket of Speed (u/s) from Start: intercept lead plus the drop over the flight time.
function Inf.SwepAim(start, tp, tv, speed, g)
	local lead, t = Aim.LeadPoint(start, tp, tv, speed, 3)
	t = t or start:Distance(lead) / speed
	return (lead + UP * (0.5 * g * t * t) - start):Angle()
end

local function TagMissile(pos, npc, m)
	for _, e in ipairs(ents.FindInSphere(pos, 160)) do
		if e:GetClass() == "acf_missile" and e.Owner == npc and not e.PB_ATM then e.PB_ATM = m return e end
	end
end

--- Fires the soldier's ACF launcher at target T (sv_infantry_targets.lua target record). Returns the outcome record or nil.
function Inf.FireSwep(npc, t, tp, tv, ctx, rangeKey, class)
	local w = Inf.SwepOf(npc, class)
	if not w then return end
	if npc:GetActiveWeapon() ~= w then pcall(npc.SelectWeapon, npc, w:GetClass()) end -- PB fires it either way; this is the look
	local okPos, start = pcall(npc.GetShootPos, npc)
	if not (okPos and isvector(start)) then start = npc:GetPos() + UP * 60 end
	local speed = (tonumber(w.ACFMuzzleVel) or 82) * 39.37
	local ang = Inf.SwepAim(start, tp, tv, speed, Gravity and Gravity:GetFloat() or 600)
	npc:SetAngles(Angle(0, ang.y, 0)) -- face the shot so the launch reads right
	local clip = w:Clip1()
	if clip < 1 then w:SetClip1(1) clip = 1 end
	if isfunction(w.CancelReload) then pcall(w.CancelReload, w) end
	w.PB_AimAng = ang
	local ok, err = pcall(w.PrimaryAttack, w)
	w.PB_AimAng = nil
	if not ok then
		if not Inf.SwepErrSaid then Inf.SwepErrSaid = true ErrorNoHalt("[PB] ACF launcher failed for an NPC: " .. tostring(err) .. "\n") end
		return
	end
	if w:Clip1() >= clip then return end -- the SWEP refused the shot (ACF_FireShell hook, reload, ...)
	local m = { Owner = npc, Squad = npc.PB_Squad, Target = t, Born = CurTime(), Ctx = ctx, RangeKey = rangeKey,
		Weapon = "swep", Launcher = w:GetClass(), Dmg = 0, Value = t.Value or 100 }
	m.Ent = TagMissile(start, npc, m)
	npc.PB_SwepM = m
	hook.Run("PB_ATLaunched", npc, t.Unit or t, "swep")
	return m
end
