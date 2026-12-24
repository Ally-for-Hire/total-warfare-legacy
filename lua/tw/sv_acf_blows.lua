-- Ordinary damage on ACF vehicles. ACF hears only its own rounds and blasts, so a bullet, a claw or a rocket of the base game
-- did nothing to any part of an ACF vehicle. Here such a hit becomes one short ACF round (ACF's own getBulletDamage and
-- dealDamage): it spends its penetration on the plates in its way and wounds what is behind them. Armour stays armour.
-- Only the war's own hits count: on a war vehicle by anyone but its own side, or from a war soldier. What players do to each other's builds is ACF's.
-- Creatures pick a vehicle for prey only when their blow gets through to one of its crew (B.Bites).
TW = TW or {}
TW.Blows = TW.Blows or {}
local B = TW.Blows

-- ACF hurts a body for 15 points per cm2 of the round (doSquishyDamage), so a hit of so many points is a round of that area.
B.AREA = 1 / 15
B.MM = 1        -- mm of steel a point of damage goes through; a guess, near ACF's machine gun rounds
B.PELLETS = 7   -- the engine adds a shotgun's pellets into one hit: each goes through on its own (HL2's shotgun fires 7)
B.MOST = 1000   -- points of one hit that count
B.LAYERS = 8    -- parts one hit may pass
B.DEEP = 200    -- u it goes on behind the first
B.SOFT_EVERY = 5

-- Hits that strike a point. Not falls, crushing, fire, drowning or poison: a vehicle touching the ground is not shot.
local KINDS = bit.bor(DMG_BULLET, DMG_BUCKSHOT, DMG_SLASH, DMG_CLUB, DMG_BLAST, DMG_AIRBOAT, DMG_SNIPER, DMG_ENERGYBEAM, DMG_DISSOLVE)

local function Contraption(ent)
	local con = ent.CFW_GetContraption and ent:CFW_GetContraption()
	return con and con.ACF_IsACFContraption and con:ACF_IsACFContraption() and con or nil
end

-- Only parts of the vehicle count: a wall or a man in between must not end the line, or its armour would read as none.
local Of, Passed
local Trace = {}
local Line = { mask = MASK_SOLID, output = Trace, ignoreworld = true, filter = function(ent)
	return not Passed[ent] and ent.CFW_GetContraption ~= nil and ent:CFW_GetContraption() == Of
end }
--- The next part of Con on the line after From that is not in Done, or nil.
local function Next(from, to, con, done)
	Of, Passed, Line.start, Line.endpos = con, done, from, to
	util.TraceLine(Line)
	local ent = Trace.Entity
	if Trace.Hit and IsValid(ent) then return ent, Trace.HitPos end
end

local Busy
local function Carry(ent, dmg)
	local amount = math.min(dmg:GetDamage(), B.MOST)
	local con = amount > 0 and dmg:IsDamageType(KINDS) and Contraption(ent)
	if not con then return end
	local damage = ACF.Damage
	-- an ACF that can carry such a hit does it better (it knows the warheads of single weapons), even with its server setting off
	if damage and type(damage.applySourceDamage) == "function" then return damage.applySourceDamage(ent, dmg) end
	if not (damage and damage.getBulletDamage and damage.dealDamage) then return end
	local attacker, inflictor = dmg:GetAttacker(), dmg:GetInflictor()
	local pos, dir = dmg:GetDamagePosition(), dmg:GetDamageForce()
	if pos:IsZero() then pos = ent:WorldSpaceCenter() end
	if dir:IsZero() and IsValid(attacker) then dir = pos - attacker:WorldSpaceCenter() end
	if dir:IsZero() then return end
	dir:Normalize()
	local blast = dmg:IsDamageType(DMG_BLAST)
	local left, area = amount * B.MM / (dmg:IsDamageType(DMG_BUCKSHOT) and B.PELLETS or 1), amount * B.AREA
	local round = { Flight = dir, Pos = pos, Owner = IsValid(attacker) and attacker or game.GetWorld(), Gun = IsValid(inflictor) and inflictor or game.GetWorld(),
		AmmoType = "AP", ProjArea = area, Diameter = 2 * math.sqrt(area / math.pi), GetPenetration = function() return left end }
	local at, stop, passed = pos, pos + dir * B.DEEP, {}
	-- the engine hits every part a blast reaches by itself: only what strikes one point goes on to the next part
	for _ = 1, blast and 1 or B.LAYERS do
		local result, info = damage.getBulletDamage(round, { Entity = ent, HitPos = at, StartPos = at - dir, Normal = dir, HitNormal = -dir, HitGroup = 0 })
		local thick = result:GetThickness() or 0
		passed[ent] = true
		if blast then info:SetType(DMG_BLAST) end
		if damage.dealDamage(ent, result, info).Kill and IsValid(ent) then ACF.APKill(ent, dir, amount, info) end
		left = left - thick
		if left <= 0 then return end
		ent, at = Next(at, stop, con, passed)
		if not ent then return end
	end
end

-- Creatures and vehicles ---------------------------------------------------------------------------------------------------

local function Side(unit, i)
	local plate = unit.Baseplate
	local dir = i <= 2 and plate:GetForward() or plate:GetRight()
	return i % 2 == 0 and -dir or dir, (i <= 2 and unit.Footprint or unit.HalfW or 150) + 30
end

--- Where a vehicle is softest: { Need = steel in mm on the way to a crewman, Side = front, back, right or left, Crew = him },
--- or nil when it has no living crew. Measured again every SOFT_EVERY s: plates break.
function B.Soft(unit, now)
	local soft = unit.TW_Soft
	if soft and now < soft.Until then return soft.Need and soft or nil end
	soft = { Until = now + B.SOFT_EVERY }
	unit.TW_Soft = soft
	local driver, plate, crews = TW.Matter and TW.Matter.Source, unit.Baseplate, unit.CombatParts and unit.CombatParts.Crews
	local con = IsValid(plate) and Contraption(plate)
	if not (con and crews and driver) then return end
	local reach = (unit.Footprint or 150) * 1.5
	for i = 1, 4 do
		local side, looked = Side(unit, i), 0
		for _, crew in ipairs(crews) do
			if IsValid(crew) and crew.IsAlive ~= false and looked < 3 then
				looked = looked + 1
				local him, passed, need, through = crew:WorldSpaceCenter(), {}, 0, false
				local from = him + side * reach
				for _ = 1, B.LAYERS do
					local ent, at = Next(from, him, con, passed)
					if not ent or ent == crew then through = true break end -- nothing more before him
					need, passed[ent] = need + (driver.LineArmour(ent, at, -side, at:Distance(him)) or 0), true
				end
				if through and (not soft.Need or need < soft.Need) then soft.Need, soft.Side, soft.Crew = need, i, crew end
			end
		end
	end
	return soft.Need and soft or nil
end

--- Whether a blow of Dmg points gets through to somebody inside Unit.
function B.Bites(unit, dmg, now)
	local soft = B.Soft(unit, now)
	return soft ~= nil and soft.Need < dmg * B.MM
end

--- Where a creature goes to bite Unit: outside the soft side, at the vehicle's edge.
function B.Spot(unit)
	local soft, plate = unit.TW_Soft, unit.Baseplate
	if not (soft and soft.Need) then return plate:GetPos() end
	local dir, edge = Side(unit, soft.Side)
	return plate:GetPos() + dir * edge
end

--- A blow (a DamageInfo) lands on Unit's soft side, on the first part in its way.
function B.Land(unit, info)
	local soft = unit.TW_Soft
	local crew = soft and soft.Crew
	local con = IsValid(crew) and Contraption(crew)
	if not (con and IsValid(unit.Baseplate)) then return end
	local him, dir = crew:WorldSpaceCenter(), Side(unit, soft.Side)
	local ent, at = Next(him + dir * (unit.Footprint or 150) * 1.5, him, con, {})
	if not ent then return end
	info:SetDamagePosition(at)
	info:SetDamageForce(dir * -info:GetDamage() * 30)
	ent:TakeDamageInfo(info)
end

if not (hook and hook.Add) then return end
hook.Add("EntityTakeDamage", "TW_ACFBlows", function(ent, dmg)
	-- with its setting AllowSourceDamage on, ACF hears every hit itself: a second one here would count it twice
	if Busy or not ACF or ACF.AllowSourceDamage then return end
	local attacker = dmg:GetAttacker()
	local unit, by = ent.TW_Unit, TW.TWOwner(attacker)
	if unit and by and not TW.BasesHostile(by, unit.Base) then return end -- a stray round of its own side
	if not (unit or by) or ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() then return end
	Busy = true
	local ok, why = pcall(Carry, ent, dmg)
	Busy = nil
	if not ok then ErrorNoHaltWithStack("[TW] a hit on an ACF vehicle: " .. tostring(why) .. "\n") end
end)
