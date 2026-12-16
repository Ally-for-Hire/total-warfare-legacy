-- Whoever attacks a side is known to all of it at once, live position and all, for HOLD seconds (owner: "when you attack
-- something it should get basically perfect information on you"). The target scans (sv_unit_sense.lua, tw_soldier.lua)
-- read this: a known attacker is a candidate past fog and view range, ahead of other targets, seen or not. Shooting it
-- still takes a clear line. An attacker is a TW vehicle (the unit), a TW soldier or a player.

local A = TW.Alarm or {}
TW.Alarm = A
A.HOLD = 20
A.Sides = A.Sides or {} -- side key -> { [attacker] = known until }

function A.Raise(base, who, now)
	if not (IsValid(base) and who) then return end
	local key = TW.SideKey(base)
	local side = A.Sides[key]
	if not side then side = setmetatable({}, { __mode = "k" }) A.Sides[key] = side end
	side[who] = now + A.HOLD
end

--- The side's known attackers { [attacker] = until }, or nil; expired ones are still listed until asked about.
function A.Of(base) return IsValid(base) and A.Sides[TW.SideKey(base)] or nil end

function A.Knows(base, who, now)
	local side = who and A.Of(base)
	local untilAt = side and side[who]
	if not untilAt then return false end
	if now >= untilAt then side[who] = nil return false end
	return true
end

-- Whom a hit on one of our things counts against, or nil: an enemy vehicle or soldier, or a player.
local function Attacker(base, attacker, inflictor)
	local unit = IsValid(inflictor) and inflictor.TW_Unit or IsValid(attacker) and attacker.TW_Unit
	if unit then return TW.BasesHostile(unit.Base, base) and unit or nil end
	local man = IsValid(attacker) and attacker.TW_Squad and attacker
	if not man and IsValid(inflictor) then
		local owner = inflictor.Owner or inflictor.GetOwner and inflictor:GetOwner()
		man = IsValid(owner) and owner.TW_Squad and owner
	end
	if man then return TW.BasesHostile(man.TW_Squad.Base, base) and man or nil end
	return TW.DamageCredit and TW.DamageCredit(attacker, inflictor) or nil
end

local function Hit(ent, attacker, inflictor)
	local base = IsValid(ent) and TW.TWOwner and TW.TWOwner(ent)
	if not IsValid(base) or ent.TW_Unit and ent.TW_Unit.InSafe then return end
	local who = Attacker(base, attacker, inflictor)
	if who then A.Raise(base, who, CurTime()) end
end

hook.Add("ACF_OnDamageEntity", "TW_Alarm", function(ent, _, dmgInfo)
	if dmgInfo and dmgInfo.GetInflictor then Hit(ent, dmgInfo.GetAttacker and dmgInfo:GetAttacker(), dmgInfo:GetInflictor()) end
end)
hook.Add("EntityTakeDamage", "TW_Alarm", function(ent, dmg)
	if ent.TW_Unit or ent.TW_Squad then Hit(ent, dmg:GetAttacker(), dmg:GetInflictor()) end
end)

return A
