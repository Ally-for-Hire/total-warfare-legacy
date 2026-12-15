-- Health: when a vehicle is out of the fight (Unit:OutOfFight, its combat parts listed once), crew G-force guard, and
-- the damage hooks (who shot it, parts lost, engine damage). Unit methods on Units.Meta (sv_unit.lua); loaded right
-- after sv_unit.lua.

local CurTime, IsValid = CurTime, IsValid
local Units = TW.Units
local Unit = Units.Meta
local SPOT2 = Units.K.RELOCATE_DIST * Units.K.RELOCATE_DIST

--- Do held zones and depots resupply (tw_resupply, sv_resupply.lua)? Then running dry is not death.
function Units.DepotsOn() local convar = TW.CV.Resupply return convar ~= nil and convar:GetBool() end
local Depots = Units.DepotsOn

-- Combat death: a vehicle that can no longer fight is a wreck, not a unit that keeps driving, aiming and holding its
-- base's cap. Out of ammo (every crate empty or gone) is death at once. Heavily damaged (HEAVY_DAMAGE of the settled
-- mass left), crewed by fewer than CREW_LEFT of its crew or by no living driver or no living gunner, without a working
-- engine, or without a working gun is death after its grace (ACF's legality checks disable parts for a few seconds).
-- Parts are listed once after the paste settles, so a check walks only those few parts.
local HEAVY_DAMAGE, CREW_LEFT = 0.5, 0.5
local function Working(list)
	local count = 0
	for i = 1, #list do
		local part = list[i]
		if IsValid(part) and not part.Disabled then count = count + 1 end
	end
	return count
end
local function Listed(ent, name, out)
	local links = TW.ACFLink(ent, name)
	if type(links) ~= "table" then return out end
	for key, val in pairs(links) do
		local part = (type(key) ~= "number" and IsValid(key)) and key or (IsValid(val) and val) or nil
		if part then out[#out + 1] = part end
	end
	return out
end

-- ACF crew take G-force damage from frame-to-frame position (acf_crew EnforceGForces: 5 G hurts, 9 G kills) and ACF
-- destroys the whole contraption at 4 dead crew. TW moves vehicles by position (fake drive, the unseen hand-off, unstick
-- lifts), which reads as huge G: vehicles drove off fine and then blew up. A TW crew gets its own crew type without G
-- damage (shells, fire and spall still kill it); the shared ACF crew type is never touched.
local NO_G = { Damages = false }
function Units.GuardCrew(crews)
	for i = 1, #crews do
		local crew = crews[i]
		local real = IsValid(crew) and crew.CrewType
		if real and not real.TW_Guard then
			local guardInfo = setmetatable({ Damages = false }, { __index = real.GForceInfo or NO_G })
			crew.TW_RealCrewType = real
			crew.CrewType = setmetatable({ TW_Guard = true, GForceInfo = guardInfo }, { __index = real })
		end
	end
end

function Units.UnguardCrew(crews)
	for i = 1, #crews do
		local crew = crews[i]
		if IsValid(crew) and crew.TW_RealCrewType then crew.CrewType, crew.TW_RealCrewType = crew.TW_RealCrewType, nil end
	end
end

function Unit:ListCombatParts()
	local crews, crates = {}, {}
	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) then
			local className = ent:GetClass()
			if className == "acf_crew" then crews[#crews + 1] = ent elseif className == "acf_ammo" then crates[#crates + 1] = ent end
		end
	end
	local ctrlTable = IsValid(self.Ctrl) and self.Ctrl:GetTable() or {}
	self.CombatParts = { Crews = crews, Crates = crates, Engines = Listed(ctrlTable, "Engines", {}), Weapons = Listed(ctrlTable, "Weapons", {}) }
end

--- The reason this vehicle can no longer fight, or nil. Returns the reason and whether it counts at once.
function Unit:OutOfFight()
	local parts = self.CombatParts
	if not parts then return end
	if #parts.Crates > 0 then
		local rounds = 0
		for i = 1, #parts.Crates do
			local crate = parts.Crates[i]
			if IsValid(crate) then
				-- A crate that reports no count (another ACF version) is never read as empty.
				rounds = rounds + (tonumber(crate.Amount) or math.huge)
			end
		end
		-- With supply depots an empty vehicle drives home and rearms (the retreat in Unit:Slow); without, it is done.
		if rounds <= 0 and not Depots() then return "no_ammo", true end
	end
	if self.Health < HEAVY_DAMAGE then return "heavy_damage", true end
	if #parts.Crews > 0 then
		local alive, driver, gunner, hasDriver, hasGunner = 0, false, false, false, false
		for i = 1, #parts.Crews do
			local crew = parts.Crews[i]
			local role = crew.TW_Role
			if role == nil and IsValid(crew) then role = tostring(crew.CrewTypeID or "") crew.TW_Role = role end
			if role == "Driver" then hasDriver = true elseif role == "Gunner" then hasGunner = true end
			if IsValid(crew) and crew.IsAlive ~= false then
				alive = alive + 1
				if role == "Driver" then driver = true elseif role == "Gunner" then gunner = true end
			end
		end
		if alive < #parts.Crews * CREW_LEFT or (hasDriver and not driver) or (hasGunner and not gunner) then return "crew" end
	end
	local engines, weapons = #parts.Engines > 0 and Working(parts.Engines), #parts.Weapons > 0 and Working(parts.Weapons)
	if engines == 0 and weapons == 0 then return "knocked_out" end
	if engines == 0 then return "immobile" end
	if weapons == 0 then return "disarmed" end
end

--- A hit from something it cannot see, counted per spot: the count starts again once the unit is RELOCATE_DIST from
--- where it began, so standing where it keeps being hit is what BreakContact answers. One shell damages many parts:
--- hits closer than 0.5 s are one.
function Units.UnseenHit(unit, now)
	if now - (unit.UnseenLast or -99) <= 0.5 then return end
	local from = unit.UnseenFrom
	if not from or not unit.Pos or unit.Pos:DistToSqr(from) > SPOT2 then unit.UnseenHits, unit.UnseenFrom = 0, unit.Pos end
	unit.UnseenHits, unit.UnseenLast = (unit.UnseenHits or 0) + 1, now
end

-- Damage attribution: who shot us (lets units react to unseen attackers, and is the hitter every credit names).
hook.Add("ACF_OnDamageEntity", "TW_Attribution", function(ent, _, dmgInfo)
	-- A shell of a TW vehicle damaged something: the shooter's miss counter reads this (Unit:ScoreShots).
	local shooter = dmgInfo and dmgInfo.GetInflictor and dmgInfo:GetInflictor()
	shooter = IsValid(shooter) and shooter.TW_Unit
	if shooter and Units.NoteLanded then Units.NoteLanded(shooter, CurTime()) end
	local victim = ent.TW_Unit
	if not victim or not victim.Alive or not dmgInfo or not dmgInfo.GetInflictor then return end
	local inflictor = dmgInfo:GetInflictor()
	local attacker = IsValid(inflictor) and inflictor.TW_Unit
	victim.LastHit = CurTime()
	-- LastBy is the last hitter, the one key the toll, the kill credit and the provoke on death all read: a TW vehicle,
	-- a squad (its soldier's gun, rocket or missile; ACF names the soldier as attacker), or a player as TW.DamageCredit
	-- counts them. A hitter none of those is credits no one; the unit's own ammo or fuel leaves the credit where it was.
	local squadOf = TW.Infantry and TW.Infantry.SquadOf
	local byEnt = dmgInfo.GetAttacker and dmgInfo:GetAttacker()
	local squad = squadOf and not attacker and (IsValid(inflictor) and squadOf(inflictor) or squadOf(byEnt))
	if squad then
		if squad.Base ~= victim.Base then victim.LastSquad, victim.LastBy, victim.LastByBase = squad, "s" .. tostring(squad.Id), squad.Base end
	elseif not attacker then
		local credit = TW.DamageCredit
		local ply = credit and credit(byEnt, inflictor)
		victim.LastPly, victim.LastBy, victim.LastByBase = ply or victim.LastPly, ply and "p" .. ply:UserID() or nil, nil
		if ply and TW.Provoke then TW.Provoke(ply, victim.Base, false) end
	end
	if not (victim.Target and victim.Target.Visible) then Units.UnseenHit(victim, CurTime()) end
	victim.LastDmg = { Type = dmgInfo.GetDamageType and dmgInfo:GetDamageType() or 0, Class = IsValid(inflictor) and inflictor:GetClass() or "none", Amount = dmgInfo.GetDamage and dmgInfo:GetDamage() or 0, At = CurTime() }
	if attacker and attacker ~= victim then
		victim.LastAttacker, victim.LastBy, victim.LastByBase, victim.HitFrom = attacker, attacker.Id, attacker.Base, attacker.Pos
		if attacker.Pos and victim.Pos then
			victim.ThreatDir = (attacker.Pos - victim.Pos):GetNormalized()
			victim.ThreatTime, victim.ThreatPt, victim.ThreatSpot, victim.ThreatBy = CurTime(), attacker.Pos, victim.Pos, attacker
		end
	elseif dmgInfo.Origin and victim.Pos then
		victim.ThreatDir = (dmgInfo.Origin - victim.Pos):GetNormalized()
		victim.ThreatTime, victim.ThreatPt, victim.ThreatSpot, victim.ThreatBy = CurTime(), Vector(dmgInfo.Origin), victim.Pos, false
	end
end)

-- A destroyed or removed part takes its mass off its unit's health at once (dev/docs/MODEL.md G2).
hook.Add("EntityRemoved", "TW_UnitMass", function(ent)
	local unit = ent.TW_Unit
	local mass = unit and ent.TW_Mass
	if mass and unit.Alive and unit.MassNow then
		unit.MassNow = unit.MassNow - mass
		ent.TW_Mass = nil
	end
end)

-- Engine damage (fall, crush, world, blast) never passes the ACF hook; keep the biggest recent hit per type for diagnosis.
hook.Add("EntityTakeDamage", "TW_EngineDamage", function(ent, dmgInfo)
	local unit = ent.TW_Unit
	if not unit or not unit.Alive then return end
	local byType = unit.EngineDmg or {}
	unit.EngineDmg = byType
	local typeValue = dmgInfo:GetDamageType()
	byType[typeValue] = (byType[typeValue] or 0) + dmgInfo:GetDamage()
end)
