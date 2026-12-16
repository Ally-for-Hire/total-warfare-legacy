-- Battlefield memory, the ACF vehicle provider's half: an ammo crate that cooks off scorches the ground and is
-- remembered; a destroyed vehicle is told in the chronicle (the vehicle itself stays as ACF leaves it).
-- ACF facts used (ACF-3 source): hook ACF_PreExplodeAmmo(crate) in entities/acf_ammo/modules/damage.lua (its return value
-- decides whether the crate explodes, so this file never returns one); Contraption.ACF_LastDamageInflictor in
-- acf/combat/kill_tracking_sv.lua (the last entity that damaged a contraption: a gun carries its display name in .Name).
-- Hulks: hook ACF_OnDamageEntity(entity, damageResult, damageInfo) in acf/damage/damage_sv.lua runs before the damage is
-- applied. A plain prop never gets Kill from ACF (doPropDamage sets HitRes.Kill = false) and ACF does not remove it: the
-- damage only drains the prop's volumetric mesh, and no destroyed hook fires for it, so the hulk's own hit points (sv_memory.lua)
-- are the only ones that count. damageResult:Compute() is the damage ACF is about to apply (before its blast coefficient).

TW.Memory = TW.Memory or {}
local M = TW.Memory

-- Deaths that are housekeeping, not combat: nothing to remember.
local NOT_COMBAT = { removed = true, flipped = true, errors = true }

local HULK_BLAST_COEF = 0.1 -- a blast reaches a solid part at this share of its area-based damage (as ACF's prop damage does)

local function Name(unit) return unit.Entry and type(unit.Entry.Name) == "string" and unit.Entry.Name or "" end

--- The mod entity under a TW vehicle's crate: its unit, or nil.
local function UnitOf(ent)
	local unit = ent and IsValid(ent) and ent.TW_Unit or nil
	return type(unit) == "table" and unit.Entry and unit or nil
end

hook.Add("ACF_PreExplodeAmmo", "TW_Memory", function(crate) -- no return value: ACF's own answer stands
	local inf = TW.Infantry
	if inf and inf.Scatter and IsValid(crate) and not crate.TW_Scattered then -- soldiers run from any cook-off
		crate.TW_Scattered = true
		pcall(inf.Scatter, crate:GetPos(), inf.SCATTER_R, inf.SCATTER_RUN, inf.SCATTER_S)
	end
	pcall(function()
		local unit = M.Enabled() and UnitOf(crate)
		if not unit or crate.TW_CookedOff then return end
		crate.TW_CookedOff, unit.TW_CookedOff = true, true
		local pos = crate:GetPos()
		M.Record("cookoff", pos, { Side = M.SideName(unit.Base), Unit = Name(unit) })
		M.Scar(pos, "crater", 7)
	end)
end)

--- Who killed the vehicle, as a short phrase: the killing vehicle's side and name, a squad's side, or a player's name.
local function FoeOf(unit, killer)
	if type(killer) == "table" and killer.Entry then
		return M.WithSide(M.SideName(killer.Base), Name(killer))
	end
	local squad = unit.LastSquad
	if type(squad) == "table" and IsValid(squad.Base) then return M.SideName(squad.Base) .. " " .. TW.L("memory.foe_infantry", "infantry") end
	local ply = unit.LastPly
	return IsValid(ply) and ply:IsPlayer() and ply:Nick() or ""
end

--- The gun that last damaged the vehicle, by the name ACF gives it, or "".
local function GunOf(unit)
	local part = IsValid(unit.Baseplate) and unit.Baseplate or nil
	if not part then
		for _, ent in ipairs(unit.Ents or {}) do if IsValid(ent) then part = ent break end end
	end
	local contraption = part and part.CFW_GetContraption and part:CFW_GetContraption()
	local gun = type(contraption) == "table" and contraption.ACF_LastDamageInflictor or nil
	return gun and IsValid(gun) and type(gun.Name) == "string" and gun.Name or ""
end

hook.Add("TW_UnitDied", "TW_Memory", M.Safe(function(unit, killer)
	if not (M.Enabled() and unit and unit.Entry and not NOT_COMBAT[unit.DeathWhy]) then return end
	local pos = unit.Pos or (IsValid(unit.Baseplate) and unit.Baseplate:GetPos())
	if not pos then return end
	local facts = { Side = M.SideName(unit.Base), Unit = Name(unit), Foe = FoeOf(unit, killer), Gun = GunOf(unit) }
	M.Record("wreck", pos, facts)
end))

-- ACF damage to a hulk: the damage ACF computes for the hit is taken off the hulk's hit points. The hook's return value
-- decides whether ACF damages the entity, so this listener never returns one.
hook.Add("ACF_OnDamageEntity", "TW_Memory", M.Safe(function(ent, result, info)
	if not (IsValid(ent) and ent.TW_Hulk and result and result.Compute) then return end
	local damage = result:Compute().Damage
	if info and info.GetType and info:GetType() == DMG_BLAST then damage = damage * HULK_BLAST_COEF end
	M.DamageHulk(ent, damage, info and info.GetAttacker and info:GetAttacker() or nil)
end))

-- TW lays no wreck of its own: a dead vehicle stays as ACF leaves it. A reload drops what an older load had hooked.
hook.Remove("TW_UnitDied", "TW_Wreck")
timer.Remove("TW_WreckAge")
