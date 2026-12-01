-- Base supply crates: every PB base is a depot. A vehicle parked within resupply_radius of a base it is not at war with
-- comes back to full health, ammo and fuel, free and without limit, through ACF's own repair path (the one
-- weapons/acf_torch uses: direct heal, then ACF_OnRepaired and ACF.RefreshCondition, never fake negative damage).
-- Never while it is under fire. A PB unit that went home for ammo is rearmed there and rejoins the fight. A region held
-- uncontested (sv_regions.lua) is a forward depot of its holder around its heart (DEPOT_FRAC of its radius), for its units
-- and players not hostile to it.
-- Field repair: an infantry squad (not a bailed crew) is a small depot of its side within FIELD_R, at most once per
-- FIELD_EVERY s per vehicle: the men patch it up and pass up ammo where it stands. Medics: a player on foot at any
-- depot of a friendly side (a squad included) is patched up MEDIC_HP per tick once quiet for QUIET_S s and handed a
-- magazine for the gun in hand once per FIELD_EVERY s. PB squads at a depot (never their own) are patched up the same
-- way once quiet (no loss for QUIET_S s), and a soldier whose launcher ran dry gets missiles back (R.Squad).
PB = PB or {}
local R = PB.Resupply or {}
PB.Resupply = R

local REJOIN = 0.9   -- a returned PB unit with at least this share of its part mass rejoins instead of being recycled
local QUIET_S = 8    -- seconds after the last hit before a contraption may be resupplied
local EVERY_S = 10   -- one contraption is resupplied at most once per this many seconds
local TICK_S = 2
R.FIELD_R, R.FIELD_EVERY, R.MEDIC_HP = 300, 60, 10

local Buf = {} -- reused list of a contraption's entities

local function On()
	local cv = PB.CV and PB.CV.Resupply
	return not cv or cv:GetBool()
end

--- Repairs and refills every ACF part of a list of entities. Returns how many parts needed work (0 = already full).
function R.Contraption(list)
	local acf = ACF
	if not (acf and acf.Check) then return 0 end
	local damage, refresh = acf.Damage, acf.RefreshCondition
	local fixed = 0
	for i = 1, #list do
		local ent = list[i]
		if IsValid(ent) and acf.Check(ent) then
			local acfData = ent.ACF
			local old = acfData.Health
			local healed = false
			if ent.IsACFEntity then
				if (acfData.Health or 0) < (acfData.MaxHealth or 0) then acfData.Health, healed = acfData.MaxHealth, true end
			else
				local mesh = ent.ACF_Volumetric_Mesh
				if mesh and damage then
					for id, convex in ipairs(mesh.Convexes) do
						if convex.Health < convex.MaxHealth then
							convex.Health, healed = convex.MaxHealth, true
							damage.NetworkConvex(ent, id)
						end
					end
				end
			end
			if healed and ent.ACF_OnRepaired then ent:ACF_OnRepaired(nil, old, nil, acfData.Health) end
			local cap = ent.Capacity
			local filled = ent.SetAmount and cap and (ent.Amount or 0) < cap
			if filled then ent:SetAmount(cap) end -- ammo crates and fuel tanks (acf_container)
			if healed or filled then
				fixed = fixed + 1
				if refresh then refresh(ent) end
			end
		end
	end
	return fixed
end

--- A PB unit home from a retreat: rearms and repairs it when it is still mostly whole. True = it rejoins the fight; false =
--- recycle it as before (parts already destroyed cannot be brought back).
function R.CanRejoin(unit)
	local retreat = unit.Diff and unit.Diff.Retreat or 0
	return (unit.Health or 0) >= math.max(REJOIN, retreat + 0.2)
end
function R.Unit(unit)
	if not On() or not R.CanRejoin(unit) then return false end
	R.Contraption(unit.Ents)
	unit.SupplyAt = CurTime() + EVERY_S
	return true
end

local function Gather(set)
	local n = 0
	for ent in pairs(set) do n = n + 1 Buf[n] = ent end
	for i = n + 1, #Buf do Buf[i] = nil end
	return Buf
end

R.DEPOT_FRAC = 0.5
local function Regions() return PB.Regions and PB.Regions.All() or {} end
--- The depot at Pos for a side: a base's HQ within R2 (squared resupply radius), or a region held uncontested by a base,
--- around its heart (a forward depot). Hostile(base) = true refuses that base's depots. Returns base, region.
function R.DepotFor(pos, hostile, radiusSqr, skip)
	for base in pairs(PB.Bases) do
		if IsValid(base) and pos:DistToSqr(base:GetPos()) <= radiusSqr and not hostile(base) then return base end
	end
	for _, zone in ipairs(Regions()) do
		if IsValid(zone) and not zone:GetContested() then
			local owner, rad = zone:GetOwnerBase(), zone:GetRadius() * R.DEPOT_FRAC
			if IsValid(owner) and pos:DistToSqr(zone:GetPos()) <= rad * rad and not hostile(owner) then return owner, zone end
		end
	end
	local fr2 = R.FIELD_R * R.FIELD_R
	for _, squad in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		if squad ~= skip and squad.Pos and not squad.Bailed and IsValid(squad.Base) and pos:DistToSqr(squad.Pos) <= fr2 and not hostile(squad.Base) then return squad.Base, nil, squad end
	end
end
--- Where a retreating unit goes: a unit that can rejoin (only out of ammo) to its side's nearest depot, its HQ or a region
--- its base holds uncontested; any other to the HQ, where lost parts are recycled. Returns pos, region (nil = the HQ).
function R.RetreatTarget(unit)
	local base = unit.Base
	local home = base:GetPos()
	if not (On() and unit.Pos and R.CanRejoin(unit)) then return home, nil end
	local best, bestD = nil, unit.Pos:DistToSqr(home)
	for _, zone in ipairs(Regions()) do
		if IsValid(zone) and zone:GetOwnerBase() == base and not zone:GetContested() then
			local distSqr = unit.Pos:DistToSqr(zone:GetPos())
			if distSqr < bestD then best, bestD = zone, distSqr end
		end
	end
	if best then return best:GetPos(), best end
	return home, nil
end
--- A retreated unit was rearmed and rejoins: counted; a rearm at a held region marks it for every enemy that saw it
--- (sv_intel.lua Intel.MarkDepot) and is told on the radio, answered only by a rival that saw it.
function R.Rearmed(unit, zone)
	local units = PB.Units
	if units then
		units.Rearmed = (units.Rearmed or 0) + 1
		if zone then units.RearmedForward = (units.RearmedForward or 0) + 1 end
	end
	if not (zone and IsValid(zone)) then return end
	local heard = PB.Intel and PB.Intel.MarkDepot and PB.ActiveBases and PB.Intel.MarkDepot(unit, zone, CurTime(), PB.ActiveBases()) or {}
	if PB.Banter and PB.Banter.Intent then PB.Banter.Intent(unit.Base, "rearm", zone:GetName(), function(rival) return heard[rival] == true end) end
end
--- Arrived at a region's depot: around its heart.
function R.AtDepot(unit, zone)
	local reach = zone:GetRadius() * R.DEPOT_FRAC
	return unit.Pos ~= nil and unit.Pos:DistToSqr(zone:GetPos()) <= reach * reach
end
--- Patches up a player on foot at a depot at time Now. Returns HP healed, rounds handed over.
function R.Medic(ply, now)
	if now - (ply.PB_HurtAt or -99) < QUIET_S then return 0, 0 end
	local hp, max = ply:Health(), ply:GetMaxHealth()
	local healed = math.max(0, math.min(R.MEDIC_HP, max - hp))
	if healed > 0 then ply:SetHealth(hp + healed) end
	local weapon, rounds = ply:GetActiveWeapon(), 0
	if now >= (ply.PB_MagAt or 0) and IsValid(weapon) and weapon.GetPrimaryAmmoType then
		local kind, clip = weapon:GetPrimaryAmmoType(), weapon:GetMaxClip1()
		if kind and kind >= 0 and clip and clip > 0 then
			ply:GiveAmmo(clip, kind, true)
			rounds, ply.PB_MagAt = clip, now + R.FIELD_EVERY
		end
	end
	return healed, rounds
end
--- Whether Squad, quiet at Now, has a man hurt or a dry launcher (checked before any depot search).
function R.SquadNeeds(squad, now)
	if now - (squad.LastLoss or -99) < QUIET_S then return false end
	for _, man in ipairs(squad.Members) do
		if IsValid(man) and (man:Health() < man:GetMaxHealth() or man.PB_WasAT and not man.PB_AT) then return true end
	end
	return false
end
--- Patches up Squad's men at a depot at Now and refills dry launchers. Returns how many men it helped.
function R.Squad(squad, now)
	if now - (squad.LastLoss or -99) < QUIET_S then return 0 end
	local n = 0
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then
			local hp, max = man:Health(), man:GetMaxHealth()
			local helped = hp < max
			if helped then man:SetHealth(math.min(max, hp + R.MEDIC_HP)) end
			if man.PB_WasAT and not man.PB_AT then
				man.PB_WasAT = nil
				PB.Infantry.ArmAT(man)
				helped = true
			end
			if helped then n = n + 1 end
		end
	end
	return n
end
local Asker -- the player whose depot is being found (Hostile reads it: no closure per call)
local function PlayerHostile(base) return PB.PlayerHostileTo(Asker, base) end
local AskUnit
local function UnitHostile(base) return base ~= AskUnit.Base and PB.BasesHostile(AskUnit.Base, base) end

--- Players' vehicles and PB units parked at a depot, quiet for QUIET_S s, each at most once per EVERY_S s.
function R.Step()
	if not On() or not next(PB.Bases) then return end
	local now = CurTime()
	local radius = PB.CV.ResupplyRadius:GetFloat()
	local radiusSqr = radius * radius
	for _, ply in ipairs(player.GetHumans()) do
		local veh = ply:InVehicle() and ply:GetVehicle()
		local con = IsValid(veh) and veh.CFW_GetContraption and veh:CFW_GetContraption()
		if not IsValid(veh) and ply:Alive() then
			Asker = ply
			local base = R.DepotFor(ply:GetPos(), PlayerHostile, radiusSqr)
			Asker = nil
			if base then
				local healed, rounds = R.Medic(ply, now)
				if (healed > 0 or rounds > 0) and now >= (ply.PB_MedicNote or 0) then
					ply.PB_MedicNote = now + R.FIELD_EVERY
					PB.NotifyPlayer(ply, PB.L("note.medic", "%s medics are patching you up.", base:GetFactionName()), Color(0, 208, 255))
				end
			end
		elseif con and con.ents and now >= (con.PB_SupplyAt or 0) and now - (con.PB_HitAt or -99) >= QUIET_S then
			Asker = ply
			local base, zone, field = R.DepotFor(veh:GetPos(), PlayerHostile, radiusSqr)
			Asker = nil
			if base then
				con.PB_SupplyAt = now + (field and R.FIELD_EVERY or EVERY_S)
				local n = R.Contraption(Gather(con.ents))
				for i = #Buf, 1, -1 do Buf[i] = nil end -- drop the references until the next use
				if n > 0 then
					R.Served = (R.Served or 0) + 1
					local where = field and PB.L("note.field_repair", "%s infantry", base:GetFactionName()) or zone and (base:GetFactionName() .. " " .. zone:GetName()) or base:GetFactionName()
					PB.NotifyPlayer(ply, PB.L("note.resupplied", "%s depot: %d parts repaired, rearmed and refuelled.", where, n), Color(0, 208, 255))
				end
			end
		end
	end
	for _, squad in ipairs(PB.Infantry and PB.Infantry.Squads or {}) do
		if squad.Pos and not squad.Captive and IsValid(squad.Base) and R.SquadNeeds(squad, now) then
			AskUnit = squad
			local depot = R.DepotFor(squad.Pos, UnitHostile, radiusSqr, squad)
			AskUnit = nil
			if depot then R.Squad(squad, now) end
		end
	end
	local units = PB.Units and PB.Units.List
	if not units then return end
	for _, unit in ipairs(units) do
		if unit.Alive and IsValid(unit.Base) and unit.Pos and now >= (unit.SupplyAt or 0) and now - (unit.LastHit or -99) >= QUIET_S then
			AskUnit = unit
			local depot, _, field = R.DepotFor(unit.Pos, UnitHostile, radiusSqr)
			AskUnit = nil
			unit.SupplyAt = now + (field and R.FIELD_EVERY or depot and EVERY_S or TICK_S * 2)
			if depot then R.Contraption(unit.Ents) end
		end
	end
end

-- Being hit pauses the depot for that contraption (no repairing a tank mid-duel at the gate).
hook.Add("ACF_OnDamageEntity", "PB_ResupplyHit", function(ent)
	local con = IsValid(ent) and ent.CFW_GetContraption and ent:CFW_GetContraption()
	if con then con.PB_HitAt = CurTime() end
end)

hook.Add("EntityTakeDamage", "PB_MedicHurt", function(ent) if IsValid(ent) and ent:IsPlayer() then ent.PB_HurtAt = CurTime() end end)

if timer and timer.Create then timer.Create("PB_Resupply", TICK_S, 0, R.Step) end
