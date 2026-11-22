-- Health: when a vehicle is out of the fight (Unit:OutOfFight, its combat parts listed once), crew G-force guard, and
-- the damage hooks (who shot it, parts lost, engine damage). Unit methods on Units.Meta (sv_unit.lua); loaded right
-- after sv_unit.lua.

local CurTime, IsValid = CurTime, IsValid
local Units = PB.Units
local Unit = Units.Meta
local SPOT2 = Units.K.RELOCATE_DIST * Units.K.RELOCATE_DIST

--- Do held zones and depots resupply (pb_resupply, sv_resupply.lua)? Then running dry is not death.
function Units.DepotsOn() local cv = PB.CV.Resupply return cv ~= nil and cv:GetBool() end
local Depots = Units.DepotsOn

-- Combat death: a vehicle that can no longer fight is a wreck, not a unit that keeps driving, aiming and holding its
-- base's cap. Out of ammo (every crate empty or gone) is death at once. Heavily damaged (HEAVY_DAMAGE of the settled
-- mass left), crewed by fewer than CREW_LEFT of its crew or by no living driver or no living gunner, without a working
-- engine, or without a working gun is death after its grace (ACF's legality checks disable parts for a few seconds).
-- Parts are listed once after the paste settles, so a check walks only those few parts.
local HEAVY_DAMAGE, CREW_LEFT = 0.5, 0.5
local function Working(list)
	local n = 0
	for i = 1, #list do
		local e = list[i]
		if IsValid(e) and not e.Disabled then n = n + 1 end
	end
	return n
end
local function Listed(t, name, out)
	local v = PB.ACFLink(t, name)
	if type(v) ~= "table" then return out end
	for k, x in pairs(v) do
		local e = (type(k) ~= "number" and IsValid(k)) and k or (IsValid(x) and x) or nil
		if e then out[#out + 1] = e end
	end
	return out
end

-- ACF crew take G-force damage from frame-to-frame position (acf_crew EnforceGForces: 5 G hurts, 9 G kills) and ACF
-- destroys the whole contraption at 4 dead crew. PB moves vehicles by position (fake drive, the unseen hand-off, unstick
-- lifts), which reads as huge G: vehicles drove off fine and then blew up. A PB crew gets its own crew type without G
-- damage (shells, fire and spall still kill it); the shared ACF crew type is never touched.
local NO_G = { Damages = false }
function Units.GuardCrew(crews)
	for i = 1, #crews do
		local c = crews[i]
		local real = IsValid(c) and c.CrewType
		if real and not real.PB_Guard then
			local g = setmetatable({ Damages = false }, { __index = real.GForceInfo or NO_G })
			c.PB_RealCrewType = real
			c.CrewType = setmetatable({ PB_Guard = true, GForceInfo = g }, { __index = real })
		end
	end
end

function Units.UnguardCrew(crews)
	for i = 1, #crews do
		local c = crews[i]
		if IsValid(c) and c.PB_RealCrewType then c.CrewType, c.PB_RealCrewType = c.PB_RealCrewType, nil end
	end
end

function Unit:ListCombatParts()
	local crews, crates = {}, {}
	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) then
			local c = ent:GetClass()
			if c == "acf_crew" then crews[#crews + 1] = ent elseif c == "acf_ammo" then crates[#crates + 1] = ent end
		end
	end
	local t = IsValid(self.Ctrl) and self.Ctrl:GetTable() or {}
	self.CombatParts = { Crews = crews, Crates = crates, Engines = Listed(t, "Engines", {}), Weapons = Listed(t, "Weapons", {}) }
end

--- The reason this vehicle can no longer fight, or nil. Returns the reason and whether it counts at once.
function Unit:OutOfFight()
	local p = self.CombatParts
	if not p then return end
	if #p.Crates > 0 then
		local rounds = 0
		for i = 1, #p.Crates do
			local c = p.Crates[i]
			if IsValid(c) then
				-- A crate that reports no count (another ACF version) is never read as empty.
				rounds = rounds + (tonumber(c.Amount) or math.huge)
			end
		end
		-- With supply depots an empty vehicle drives home and rearms (the retreat in Unit:Slow); without, it is done.
		if rounds <= 0 and not Depots() then return "no_ammo", true end
	end
	if self.Health < HEAVY_DAMAGE then return "heavy_damage", true end
	if #p.Crews > 0 then
		local alive, driver, gunner, hasDriver, hasGunner = 0, false, false, false, false
		for i = 1, #p.Crews do
			local c = p.Crews[i]
			local role = c.PB_Role
			if role == nil and IsValid(c) then role = tostring(c.CrewTypeID or "") c.PB_Role = role end
			if role == "Driver" then hasDriver = true elseif role == "Gunner" then hasGunner = true end
			if IsValid(c) and c.IsAlive ~= false then
				alive = alive + 1
				if role == "Driver" then driver = true elseif role == "Gunner" then gunner = true end
			end
		end
		if alive < #p.Crews * CREW_LEFT or (hasDriver and not driver) or (hasGunner and not gunner) then return "crew" end
	end
	local engines, weapons = #p.Engines > 0 and Working(p.Engines), #p.Weapons > 0 and Working(p.Weapons)
	if engines == 0 and weapons == 0 then return "knocked_out" end
	if engines == 0 then return "immobile" end
	if weapons == 0 then return "disarmed" end
end

--- A hit from something it cannot see, counted per spot: the count starts again once the unit is RELOCATE_DIST from
--- where it began, so standing where it keeps being hit is what BreakContact answers. One shell damages many parts:
--- hits closer than 0.5 s are one.
function Units.UnseenHit(u, now)
	if now - (u.UnseenLast or -99) <= 0.5 then return end
	local from = u.UnseenFrom
	if not from or not u.Pos or u.Pos:DistToSqr(from) > SPOT2 then u.UnseenHits, u.UnseenFrom = 0, u.Pos end
	u.UnseenHits, u.UnseenLast = (u.UnseenHits or 0) + 1, now
end

-- Damage attribution: who shot us (lets units react to unseen attackers, and is the hitter every credit names).
hook.Add("ACF_OnDamageEntity", "PB_Attribution", function(ent, _, dmgInfo)
	local victim = ent.PB_Unit
	if not victim or not victim.Alive or not dmgInfo or not dmgInfo.GetInflictor then return end
	local inf = dmgInfo:GetInflictor()
	local attacker = IsValid(inf) and inf.PB_Unit
	victim.LastHit = CurTime()
	-- LastBy is the last hitter, the one key the toll, the kill credit and the provoke on death all read: a PB vehicle,
	-- a squad (its soldier's gun, rocket or missile; ACF names the soldier as attacker), or a player as PB.DamageCredit
	-- counts them. A hitter none of those is credits no one; the unit's own ammo or fuel leaves the credit where it was.
	local squadOf = PB.Infantry and PB.Infantry.SquadOf
	local by = dmgInfo.GetAttacker and dmgInfo:GetAttacker()
	local squad = squadOf and not attacker and (IsValid(inf) and squadOf(inf) or squadOf(by))
	if squad then
		if squad.Base ~= victim.Base then victim.LastSquad, victim.LastBy, victim.LastByBase = squad, "s" .. tostring(squad.Id), squad.Base end
	elseif not attacker then
		local credit = PB.DamageCredit
		local ply = credit and credit(by, inf)
		victim.LastPly, victim.LastBy, victim.LastByBase = ply or victim.LastPly, ply and "p" .. ply:UserID() or nil, nil
		if ply and PB.Provoke then PB.Provoke(ply, victim.Base, false) end
	end
	if victim.Dormant then victim:WakeUp("hit") end
	if not (victim.Target and victim.Target.Visible) then Units.UnseenHit(victim, CurTime()) end
	victim.LastDmg = { Type = dmgInfo.GetDamageType and dmgInfo:GetDamageType() or 0, Class = IsValid(inf) and inf:GetClass() or "none", Amount = dmgInfo.GetDamage and dmgInfo:GetDamage() or 0, At = CurTime() }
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
hook.Add("EntityRemoved", "PB_UnitMass", function(ent)
	local u = ent.PB_Unit
	local m = u and ent.PB_Mass
	if m and u.Alive and u.MassNow then
		u.MassNow = u.MassNow - m
		ent.PB_Mass = nil
	end
end)

-- Engine damage (fall, crush, world, blast) never passes the ACF hook; keep the biggest recent hit per type for diagnosis.
hook.Add("EntityTakeDamage", "PB_EngineDamage", function(ent, dmgInfo)
	local unit = ent.PB_Unit
	if not unit or not unit.Alive then return end
	local t = unit.EngineDmg or {}
	unit.EngineDmg = t
	local typeValue = dmgInfo:GetDamageType()
	t[typeValue] = (t[typeValue] or 0) + dmgInfo:GetDamage()
end)
