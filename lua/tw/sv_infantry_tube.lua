-- Against ACF vehicles an anti-armour soldier carries the ACF SWEP pack's SMAW and fires that weapon's own ACF missile.
-- A TW soldier cannot hold a SWEP, so the pack's world model goes in his hands and TW launches the missile for him with
-- the weapon's own numbers. Without the pack or ACF, and against simfphys or LVS, sv_infantry_missile.lua's rocket flies.
TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local CurTime, IsValid, Vector, Angle, math, pcall = CurTime, IsValid, Vector, Angle, math, pcall

Inf.TUBE = "weapon_acf3r_smaw" -- its model hangs off the right hand, which every soldier model has
Inf.TUBE_REACH = 9000 -- u an unguided rocket is fired from
local MUZZLE, CLEAR, ERROR_DEG = 62, 160, 0.6
local UP = Vector(0, 0, 1)
local Tube, Broken -- the weapon's numbers and missile spec, built once; a launch ACF refused

local function Build()
	if Tube ~= nil then return Tube end
	local swep = weapons.Get(Inf.TUBE)
	local missiles = ACF and ACF.Missiles
	if not (swep and swep.Missile and missiles and missiles.CreateSpec and missiles.Create and missiles.Launch) then return nil end
	local ok, spec = pcall(missiles.CreateSpec, { Missile = swep.Missile, AmmoType = swep.MissileAmmo, Ammo = swep.MissileAmmoData,
		Guidance = { Type = swep.MissileGuidance }, Fuze = swep.MissileFuze })
	if not (ok and istable(spec)) then Tube = false return Tube end
	Tube = { Spec = spec, Model = swep.WorldModel, Sound = swep.ShotSound, Speed = (tonumber(swep.ACFMuzzleVel) or 208) * 39.37,
		Launch = (tonumber(swep.MissileLaunchVel) or 0) * 39.37 }
	return Tube
end

local function Soft(ent)
	if not IsValid(ent) then return false end
	local class = ent:GetClass()
	return class:find("fphysics", 1, true) ~= nil or class:find("^lvs_") ~= nil
end

--- The SMAW's numbers when Npc is to use it on Target, else nil (the TW rocket).
function Inf.TubeFor(npc, target)
	if Broken or not npc.NameWeapon or Soft(Inf.ATEnt(target)) then return nil end
	return Build() or nil
end

--- Puts the launcher in an anti-armour soldier's hands.
function Inf.TubeArm(npc)
	local tube = npc.NameWeapon and Build()
	if tube then npc:NameWeapon(tube.Model) end
end

local Muzzle = { mask = MASK_SOLID_BRUSHONLY }
--- Fires Tube's missile from Npc at Target. Returns the outcome record, or nil when he has no shot from here.
function Inf.FireTube(npc, tube, target, ctx, rangeKey)
	local start = npc:GetPos() + UP * MUZZLE
	if start:DistToSqr(target.P) > Inf.TUBE_REACH * Inf.TUBE_REACH then return end
	local gravity = GetConVar("sv_gravity")
	local aim = Inf.SwepAim(start, target.P, target.V or vector_origin, tube.Speed, gravity and gravity:GetFloat() or 600)
	aim = Angle(aim.p + math.Rand(-ERROR_DEG, ERROR_DEG), aim.y + math.Rand(-ERROR_DEG, ERROR_DEG), 0)
	local dir = aim:Forward()
	Muzzle.start, Muzzle.endpos = start, start + dir * CLEAR
	if util.TraceLine(Muzzle).Hit then return end -- his own cover is in front of the tube
	Inf.TubeArm(npc)
	Inf.ShimOwner(npc)
	npc:SetAngles(Angle(0, aim.y, 0))
	local filter = { npc }
	local launcher = { GetEntity = function() return npc end, GetMissileFilter = function() return filter end }
	local ok, rocket = pcall(ACF.Missiles.Create, tube.Spec, { Owner = npc, Pos = start + dir * 30, Ang = aim, Launcher = launcher, Filter = filter })
	if ok and rocket then
		ok = pcall(ACF.Missiles.Launch, rocket, { Velocity = dir * tube.Launch + npc:GetVelocity(), Direction = dir })
	end
	if not (ok and IsValid(rocket)) then
		Broken = true
		ErrorNoHalt("[TW] the ACF launcher's missile could not be fired: " .. tostring(rocket) .. "\n")
		return
	end
	rocket:NextThink(CurTime()) -- else it hangs at the muzzle until its first think
	local emit = TW.Emit or npc.EmitSound
	emit(npc, tube.Sound)
	local record = { Owner = npc, Squad = npc.TW_Squad, Target = target, Born = CurTime(), Ctx = ctx, RangeKey = rangeKey,
		Weapon = "swep", Launcher = Inf.TUBE, Dmg = 0, Value = target.Value or 100, Ent = rocket }
	rocket.TW_ATM = record
	npc.TW_SwepM = record
	hook.Run("TW_ATLaunched", npc, target.Unit or target, "swep")
	return record
end

-- Men already carrying the HL2 launcher when this loads take up the SMAW.
if Inf.EachMember then Inf.EachMember(function(npc) if IsValid(npc) and npc.TW_AT then Inf.TubeArm(npc) end end) end
