-- Base supply crates: every TW base is a depot. A vehicle parked within resupply_radius of a base it is not at war with
-- comes back to full health, ammo and fuel, free and without limit, through its provider's own repair path (Providers.Repair).
-- Never while it is under fire. A TW unit that went home for ammo is rearmed there and rejoins the fight. A region held
-- uncontested (sv_regions.lua) is a forward depot of its holder around its heart (DEPOT_FRAC of its radius), for its units
-- and players not hostile to it.
-- Field repair: an infantry squad (not a bailed crew) is a small depot of its side within FIELD_R, at most once per
-- FIELD_EVERY s per vehicle: the men patch it up and pass up ammo where it stands. Medics: a player on foot at any
-- depot of a friendly side (a squad included) is patched up MEDIC_HP per tick once quiet for QUIET_S s and handed a
-- magazine for the gun in hand once per FIELD_EVERY s. TW squads at a depot (never their own) are patched up the same
-- way once quiet (no loss for QUIET_S s), and a soldier whose launcher ran dry gets missiles back (R.Squad).
-- Forward posts (sv_expand.lua) are depots of their side around the post (DEPOT_FRAC of its fort ring) while their
-- cell is not contested, but each vehicle served spends POST_COST of the post's stock (sv_supply.lua): no stock, no
-- rearm. Out-of-ammo units retreat to the nearest stocked post of their side before the HQ.
TW = TW or {}
local R = TW.Resupply or {}
TW.Resupply = R

local REJOIN = 0.9   -- a returned TW unit with at least this share of its part mass rejoins instead of being recycled
local QUIET_S = 8    -- seconds after the last hit before a contraption may be resupplied
local EVERY_S = 10   -- one contraption is resupplied at most once per this many seconds
local TICK_S = 2
R.FIELD_R, R.FIELD_EVERY, R.MEDIC_HP = 300, 60, 10

local Buf = {} -- reused list of a contraption's entities

local function On()
	local cv = TW.CV and TW.CV.Resupply
	return not cv or cv:GetBool()
end

--- Repairs and refills every part of a list of entities, through whichever providers know them. Returns how many parts needed
--- work (0 = already full).
function R.Contraption(list)
	return TW.Providers.Sum("Repair", list)
end

--- A TW unit home from a retreat: rearms and repairs it when it is still mostly whole. True = it rejoins the fight; false =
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
R.POST_COST = 30
--- True for a forward post (a table with a cell), not a region entity.
function R.IsPost(depot) return istable(depot) and depot.Cell ~= nil end
--- A post serves while its cell is quiet and it holds POST_COST of stock.
function R.PostServes(post) return (post.Stock or 0) >= R.POST_COST and not post:GetContested() end
--- A post handed out one vehicle's worth.
function R.Charge(depot) if R.IsPost(depot) then depot.Stock = math.max(0, (depot.Stock or 0) - R.POST_COST) end end
local function Posts() return TW.Expand and TW.Expand.Posts or {} end
local function Regions() return TW.Regions and TW.Regions.All() or {} end
--- The depot at Pos for a side: a base's HQ within R2 (squared resupply radius), or a region held uncontested by a base,
--- around its heart (a forward depot). Hostile(base) = true refuses that base's depots. Returns base, region.
function R.DepotFor(pos, hostile, radiusSqr, skip)
	for base in pairs(TW.Bases) do
		if IsValid(base) and pos:DistToSqr(base:GetPos()) <= radiusSqr and not hostile(base) then return base end
	end
	for _, zone in ipairs(Regions()) do
		if IsValid(zone) and not zone:GetContested() then
			local owner, rad = zone:GetOwnerBase(), zone:GetRadius() * R.DEPOT_FRAC
			if IsValid(owner) and pos:DistToSqr(zone:GetPos()) <= rad * rad and not hostile(owner) then return owner, zone end
		end
	end
	for _, post in ipairs(Posts()) do
		local owner, rad = post.Owner, post:GetRadius() * R.DEPOT_FRAC
		if IsValid(owner) and pos:DistToSqr(post.Pos) <= rad * rad and R.PostServes(post) and not hostile(owner) then return owner, post end
	end
	local fr2 = R.FIELD_R * R.FIELD_R
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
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
	for _, post in ipairs(Posts()) do
		if post.Owner == base and R.PostServes(post) then
			local distSqr = unit.Pos:DistToSqr(post.Pos)
			if distSqr < bestD then best, bestD = post, distSqr end
		end
	end
	if best then return best:GetPos(), best end
	return home, nil
end
--- A retreated unit was rearmed and rejoins: counted; a rearm at a held region marks it for every enemy that saw it
--- (sv_intel.lua Intel.MarkDepot) and is told on the radio, answered only by a rival that saw it.
function R.Rearmed(unit, zone)
	local units = TW.Units
	if units then
		units.Rearmed = (units.Rearmed or 0) + 1
		if zone then units.RearmedForward = (units.RearmedForward or 0) + 1 end
	end
	if not (zone and IsValid(zone)) then return end
	R.Charge(zone)
	local heard = TW.Intel and TW.Intel.MarkDepot and TW.ActiveBases and TW.Intel.MarkDepot(unit, zone, CurTime(), TW.ActiveBases()) or {}
	if TW.Banter and TW.Banter.Intent then TW.Banter.Intent(unit.Base, "rearm", zone:GetName(), function(rival) return heard[rival] == true end) end
end
--- Arrived at a region's depot: around its heart.
function R.AtDepot(unit, zone)
	local reach = zone:GetRadius() * R.DEPOT_FRAC
	return unit.Pos ~= nil and unit.Pos:DistToSqr(zone:GetPos()) <= reach * reach
end
--- Patches up a player on foot at a depot at time Now. Returns HP healed, rounds handed over.
function R.Medic(ply, now)
	if now - (ply.TW_HurtAt or -99) < QUIET_S then return 0, 0 end
	local hp, max = ply:Health(), ply:GetMaxHealth()
	local healed = math.max(0, math.min(R.MEDIC_HP, max - hp))
	if healed > 0 then ply:SetHealth(hp + healed) end
	local weapon, rounds = ply:GetActiveWeapon(), 0
	if now >= (ply.TW_MagAt or 0) and IsValid(weapon) and weapon.GetPrimaryAmmoType then
		local kind, clip = weapon:GetPrimaryAmmoType(), weapon:GetMaxClip1()
		if kind and kind >= 0 and clip and clip > 0 then
			ply:GiveAmmo(clip, kind, true)
			rounds, ply.TW_MagAt = clip, now + R.FIELD_EVERY
		end
	end
	return healed, rounds
end
--- Whether Squad, quiet at Now, has a man hurt or a dry launcher (checked before any depot search).
function R.SquadNeeds(squad, now)
	if now - (squad.LastLoss or -99) < QUIET_S then return false end
	for _, man in ipairs(squad.Members) do
		if IsValid(man) and (man:Health() < man:GetMaxHealth() or man.TW_WasAT and not man.TW_AT) then return true end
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
			if man.TW_WasAT and not man.TW_AT then
				man.TW_WasAT = nil
				TW.Infantry.ArmAT(man)
				helped = true
			end
			if helped then n = n + 1 end
		end
	end
	return n
end
local Asker -- the player whose depot is being found (Hostile reads it: no closure per call)
local function PlayerHostile(base) return TW.PlayerHostileTo(Asker, base) end
local AskUnit
local function UnitHostile(base) return base ~= AskUnit.Base and TW.BasesHostile(AskUnit.Base, base) end

--- Players' vehicles and TW units parked at a depot, quiet for QUIET_S s, each at most once per EVERY_S s.
function R.Step()
	if not On() or not next(TW.Bases) then return end
	local now = CurTime()
	local radius = TW.CV.ResupplyRadius:GetFloat()
	local radiusSqr = radius * radius
	for _, ply in ipairs(player.GetHumans()) do
		local veh = ply:InVehicle() and ply:GetVehicle()
		local con, parts = nil, nil
		if IsValid(veh) then con, parts = TW.Providers.First("Contraption", veh) end
		if not IsValid(veh) and ply:Alive() then
			Asker = ply
			local base = R.DepotFor(ply:GetPos(), PlayerHostile, radiusSqr)
			Asker = nil
			if base then
				local healed, rounds = R.Medic(ply, now)
				if (healed > 0 or rounds > 0) and now >= (ply.TW_MedicNote or 0) then
					ply.TW_MedicNote = now + R.FIELD_EVERY
					TW.NotifyPlayer(ply, TW.L("note.medic", "%s medics are patching you up.", base:GetFactionName()), Color(0, 208, 255))
				end
			end
		elseif con and parts and now >= (con.TW_SupplyAt or 0) and now - (con.TW_HitAt or -99) >= QUIET_S then
			Asker = ply
			local base, zone, field = R.DepotFor(veh:GetPos(), PlayerHostile, radiusSqr)
			Asker = nil
			if base then
				con.TW_SupplyAt = now + (field and R.FIELD_EVERY or EVERY_S)
				local n = R.Contraption(Gather(parts))
				for i = #Buf, 1, -1 do Buf[i] = nil end -- drop the references until the next use
				if n > 0 then
					R.Charge(zone)
					R.Served = (R.Served or 0) + 1
					local where = field and TW.L("note.field_repair", "%s infantry", base:GetFactionName()) or zone and (base:GetFactionName() .. " " .. zone:GetName()) or base:GetFactionName()
					TW.NotifyPlayer(ply, TW.L("note.resupplied", "%s depot: %d parts repaired, rearmed and refuelled.", where, n), Color(0, 208, 255))
				end
			end
		end
	end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.Pos and not squad.Captive and IsValid(squad.Base) and R.SquadNeeds(squad, now) then
			AskUnit = squad
			local depot = R.DepotFor(squad.Pos, UnitHostile, radiusSqr, squad)
			AskUnit = nil
			if depot then R.Squad(squad, now) end
		end
	end
	local units = TW.Units and TW.Units.List
	if not units then return end
	for _, unit in ipairs(units) do
		if unit.Alive and IsValid(unit.Base) and unit.Pos and now >= (unit.SupplyAt or 0) and now - (unit.LastHit or -99) >= QUIET_S then
			AskUnit = unit
			local depot, zone, field = R.DepotFor(unit.Pos, UnitHostile, radiusSqr)
			AskUnit = nil
			unit.SupplyAt = now + (field and R.FIELD_EVERY or depot and EVERY_S or TICK_S * 2)
			if depot and R.Contraption(unit.Ents) > 0 then R.Charge(zone) end
		end
	end
end

hook.Add("EntityTakeDamage", "TW_MedicHurt", function(ent) if IsValid(ent) and ent:IsPlayer() then ent.TW_HurtAt = CurTime() end end)

if timer and timer.Create then timer.Create("TW_Resupply", TICK_S, 0, R.Step) end
