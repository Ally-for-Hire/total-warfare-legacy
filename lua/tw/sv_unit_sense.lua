-- Targeting: Unit methods (Units.Meta, sv_unit.lua) for sight, target choice (Sense), ballistics, watching,
-- bounding overwatch and the tactic label. Loaded right after sv_unit.lua.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_abs, math_min, math_max, math_rad, math_deg, math_cos, math_exp, math_sqrt, math_random =
	math.abs, math.min, math.max, math.rad, math.deg, math.cos, math.exp, math.sqrt, math.random
local util_TraceLine = util.TraceLine
local Units = TW.Units
local Unit = Units.Meta
local UP = Vector(0, 0, 1)

local TrOut = {}
local TrData = { output = TrOut, mask = MASK_SHOT }

local function TargetHostile(unit, ply)
	return TW.PlayerHostileTo(ply, unit.Base)
end

--- Muzzle position, computed once per tick (aim, line of sight and fire checks all ask; dev/docs/MODEL.md G6). Callers
--- must not modify the returned Vector.
function Unit:Muzzle()
	local now = CurTime()
	if self.MuzzleAt == now and self.MuzzlePos then return self.MuzzlePos end
	local gun = self.Gun1
	local muzzle = IsValid(gun) and gun:LocalToWorld(gun.Muzzle or vector_origin) or self.Pos + UP * 70
	self.MuzzleAt, self.MuzzlePos = now, muzzle
	return muzzle
end

--- Line of sight from the muzzle to Point; returns visible, hitEntity; a hit entity counts as seen when TargetCheck(Hit, Arg) says it is the target.
-- Sight is blocked by anything more than SIGHT_SLACK u short of the aim point (a share of the distance let a wall 300 u in
-- front of a target 10 000 u away count as clear: vehicles saw through buildings).
local SIGHT_SLACK = 40
function Units.Unblocked(fraction, dist) return (1 - fraction) * dist <= SIGHT_SLACK end

--- The current target after a look: a visible look refreshes where it is; an unseen one keeps where it was last seen.
function Units.Refresh(cur, look, now)
	cur.Visible, cur.D = look.Visible, look.D
	if look.Visible then cur.Point, cur.LastSeen = look.Point, now end
end

--- Heard: the vehicle that last hit this one, while it is still within HEARD_R of where that shot came from (HitFrom).
--- Moving off is what makes the knowledge stale, so a gun that keeps firing from one spot stays answerable.
local HEARD_R2 = 600 * 600
function Units.Heard(listener, unit)
	local from = listener.HitFrom
	return unit ~= nil and unit == listener.LastAttacker and from ~= nil and unit.Pos ~= nil and unit.Pos:DistToSqr(from) < HEARD_R2
end

--- Where the threat is (a Vector) or nil: the point the last hit came from (ThreatPt), while that knowledge holds. A
--- known shooter (ThreatBy) while it is alive and within HEARD_R of that point; an unknown one while this unit is still
--- within RELOCATE_DIST of the spot where it was hit (ThreatSpot). Callers aim from where the unit is now.
local SPOT2 = Units.K.RELOCATE_DIST * Units.K.RELOCATE_DIST
function Units.ThreatAt(unit)
	local threatPt, shooter = unit.ThreatPt, unit.ThreatBy
	if not threatPt then return nil end
	if shooter then return (shooter.Alive ~= false and shooter.Pos ~= nil and shooter.Pos:DistToSqr(threatPt) < HEARD_R2) and threatPt or nil end
	local spot = unit.ThreatSpot
	return (spot ~= nil and unit.Pos ~= nil and unit.Pos:DistToSqr(spot) < SPOT2) and threatPt or nil
end
local THREAT_FADE = Units.K.THREAT_FADE
--- Does a threat stand against U: a hit placed one (ThreatTime) under THREAT_FADE s ago, and it is still where it was
--- (Units.ThreatAt). Every calm or contact decision asks this, so none keeps a clock of its own.
function Units.Threatened(unit, now)
	local threatTime = unit.ThreatTime
	return threatTime ~= nil and now - threatTime < THREAT_FADE and Units.ThreatAt(unit) ~= nil
end

--- Whether target record T is lost: gone, or more than HEARD_R from the point it was last seen at (where the guns aim),
--- so that point no longer finds it.
function Units.Lost(target)
	local unit, entity = target.Unit, target.Npc or target.Ply or target.Ent
	local pos = unit and unit.Pos or (not unit and IsValid(entity) and entity:GetPos()) or nil
	return not (pos and target.Point and pos:DistToSqr(target.Point) < HEARD_R2)
end

--- Whether a candidate may become a new target: one in sight, or one it hears.
--- A seated player's threat on the units' Power scale (price / 100): the armed vehicle he drives, by its weight
--- (PlayerTargets' Value, on the same price scale), at least SEATED_POWER (an unarmed car or a seat) and at most the
--- dearest unit's. Pure over the player targets list.
local SEATED_POWER, POWER_MAX = 1.5, 6
function Units.SeatedPower(ply, playerTargets)
	for _, target in ipairs(playerTargets or {}) do
		if target.Ply == ply and target.Manned and target.Armed then return math.Clamp(target.Value / 100, SEATED_POWER, POWER_MAX) end
	end
	return SEATED_POWER
end

function Units.MayAcquire(listener, cand, visible)
	if visible or Units.Heard(listener, cand.Unit) then return true end
	local ply, from = cand.Ply, listener.ThreatPt
	return ply ~= nil and ply == listener.LastPly and from ~= nil and listener.ThreatTime ~= nil
		and CurTime() - listener.ThreatTime < Units.K.THREAT_FADE and ply:GetPos():DistToSqr(from) < HEARD_R2
end

function Unit:CanSee(point, targetCheck, checkArg)
	local from = self:Muzzle()
	if TW.Strike and TW.Strike.Blocks(from, point) then return false, nil end -- nobody sees through a smoke screen
	TrData.start = from
	TrData.endpos = point
	TrData.filter = self.T.Filter
	util_TraceLine(TrData)
	if Units.Unblocked(TrOut.Fraction, from:Distance(point)) then return true, nil end
	local hit = TrOut.Entity
	if IsValid(hit) and targetCheck(hit, checkArg) then return true, hit end
	return false, hit
end

local SOFT_AIM_Z = 30 -- u above a soldier's feet: the hips, just under centre mass so a high shot still hits
-- The entity a parented part hangs from (a seat in a tank: the hull).
local function RootOf(ent)
	for _ = 1, 8 do
		local parent = ent:GetParent()
		if not IsValid(parent) then return ent end
		ent = parent
	end
	return ent
end
Units.RootOf = RootOf
-- A vehicle is knocked out when its crew are dead (ACF), so a veteran aims at a crewman, a random one so shots spread
-- over the crew; ammunition (a crate cooking off kills them too) where no crew is listed.
local KEY_CLASSES = { "acf_crew", "acf_ammo" }
local KeyPick = {}
local function KeyPartOf(ent)
	local con = TW.Infantry and TW.Infantry.ConOf(ent)
	local byClass = con and istable(con.entsbyclass) and con.entsbyclass
	if not byClass then return nil end
	for _, class in ipairs(KEY_CLASSES) do
		local count = 0
		for part in pairs(byClass[class] or {}) do
			if IsValid(part) then count = count + 1 KeyPick[count] = part end
		end
		if count > 0 then
			local part = KeyPick[math_random(count)]
			for i = 1, count do KeyPick[i] = nil end
			return part
		end
	end
end
local function AimPointFor(aimer, tgt)
	if tgt.Unit then
		local targetUnit = tgt.Unit
		if aimer.Diff.Weakspot and #targetUnit.KeyParts > 0 then
			-- Keep a chosen part for a while; switch if it dies.
			local part = tgt.Part
			if not IsValid(part) then
				part = targetUnit.KeyParts[math_random(#targetUnit.KeyParts)]
				tgt.Part = IsValid(part) and part or nil
			end
			if IsValid(part) then return part:WorldSpaceCenter() end
		end
		if not IsValid(targetUnit.Baseplate) then return targetUnit.Pos end
		local center = targetUnit.Baseplate:WorldSpaceCenter() -- a new Vector per call: callers may keep it as a seen point
		center.z = center.z + 30
		return center
	end
	if tgt.Npc then
		-- A soldier is aimed at near the knees: a shot a little high still hits the body, a low one bursts at his feet.
		-- Aimed at the chest, every high miss cleared his head and landed far behind him (owner: infantry overshot).
		if not IsValid(tgt.Npc) then return vector_origin end
		local aimPos = tgt.Npc:GetPos() -- a new Vector per call, as WorldSpaceCenter was: callers may keep it as a seen point
		aimPos.z = aimPos.z + SOFT_AIM_Z
		return aimPos
	end
	if tgt.Con then
		if not IsValid(tgt.Ent) then return vector_origin end
		local part = tgt.Part
		if not IsValid(part) and aimer.Diff.Weakspot then part = KeyPartOf(tgt.Ent) tgt.Part = part end
		return IsValid(part) and part:WorldSpaceCenter() or tgt.Ent:WorldSpaceCenter()
	end
	local p = tgt.Ply
	local veh = p:GetVehicle()
	if IsValid(veh) then
		local part = tgt.Part
		if not IsValid(part) and aimer.Diff.Weakspot then part = KeyPartOf(veh) tgt.Part = part end
		return IsValid(part) and part:WorldSpaceCenter() or RootOf(veh):WorldSpaceCenter()
	end
	local feet = p:GetPos() -- on foot: the hips, as a soldier
	feet.z = feet.z + SOFT_AIM_Z
	return feet
end

-- Guns above SMALL_CALIBER mm fire on soldiers when those carry anti-armour weapons (TW_AT) or the loaded round kills by
-- blast (HE), the latter never closer than BLAST_MIN u, where the burst reaches the hull.
local SMALL_CALIBER, BLAST_MIN = 30, 400
local function SmallGun(gun) return IsValid(gun) and (tonumber(gun.Caliber) or 0) <= SMALL_CALIBER end
local function BlastGun(gun)
	local round = IsValid(gun) and gun.BulletData
	return round and type(round.AmmoType) == "string" and round.AmmoType:sub(-2) == "HE" or false
end
Units.BlastGun = BlastGun
local function GunMayHit(gun, tgt, dist)
	if not tgt.Npc or tgt.Npc.TW_AT or SmallGun(gun) then return true end
	return BlastGun(gun) and (not dist or dist >= BLAST_MIN)
end
--- A soldier's weight as a target (a vehicle's is about price / 100): an anti-armour man can kill us, one within CLOSE u
--- is a swarm at the hull, and each man beside him (crowd) makes the burst or the beaten zone worth more.
local CLOSE2, CROWD_CELL = 900 * 900, 400
function Units.SoldierPower(npc, distSq, crowd)
	local own = npc.TW_AT and 1.5 or distSq < CLOSE2 and 1.2 or 0.2
	return own + 0.15 * math_min((crowd or 1) - 1, 6)
end
--- The muzzle velocity to aim with, u/s: the coax's own at a soldier the main gun will not fire on, else the main gun's.
function Units.LayVelocity(unit, tgt)
	local coax = unit.Gun2
	if tgt.Npc and not GunMayHit(unit.Gun1, tgt) and IsValid(coax) then
		local mv = coax.BulletData and coax.BulletData.MuzzleVel or 0
		if mv > 0 then return mv * 39.3701 end
	end
	local main = unit.Gun1 and unit.Gun1.BulletData -- the round in the breech: HE flies slower than solid shot
	local mv = main and main.MuzzleVel or 0
	return mv > 0 and mv * 39.3701 or unit.MuzzleVel
end
Units.TestGunMayHit = GunMayHit
Units.AimPointFor = AimPointFor -- tests

-- Any weapon but a machine gun or a smoke launcher lets a vehicle engage anything it can see on the map; machine-gun
-- vehicles keep tw_engage_range.
local MG_CLASSES = { MG = true, HMG = true, SL = true }
local function RealGun(gun) return IsValid(gun) and not MG_CLASSES[gun.Class] end
local MapReach
local function MapSize()
	if not MapReach then
		local ok, mins, maxs = pcall(function() return game.GetWorld():GetModelBounds() end)
		local diagonal = ok and mins and maxs and mins:Distance(maxs) or 0
		MapReach = diagonal > 20000 and diagonal or 60000
	end
	return MapReach
end
-- Either way no farther than anyone can see on this map now (TW.Truth.Sight: fog and far clip).
--- Big: against a vehicle, whose bulk is made out where a figure is already lost in the fog.
function Unit:EngageRange(big)
	local truth = TW.Truth
	local look = truth and (big and truth.SightBig or truth.Sight)
	local sight = look and look() or math.huge
	if RealGun(self.Gun1) or RealGun(self.Gun2) or RealGun(self.Gun3) then return math_min(MapSize(), sight) end
	return math_min(TW.CV.EngageRange:GetFloat(), TW.Grid.MaxRange(), sight)
end

-- Sense works on pooled candidate records (no tables or closures per call); a new target gets its own copy.
local SPool, SCands, SN = {}, {}, 0
local function AddCand(unit, npc, ply, distSq, power, con, ent)
	SN = SN + 1
	local cand = SPool[SN]
	if not cand then cand = {} SPool[SN] = cand end
	cand.Unit, cand.Npc, cand.Ply, cand.D, cand.Power, cand.Part, cand.Visible, cand.Point = unit, npc, ply, distSq, power, nil, nil, nil
	cand.Con, cand.Ent, cand.Cell, cand.Alarmed = con, ent, nil, nil
	SCands[SN] = cand
end
local function ByD(a, b) return a.D < b.D end

--- What killing candidate C is worth beyond its power: 1 + what it has killed of this side (its toll in the side's
--- Intel, fading) over this vehicle's own price. The keys are the ones deaths are booked under (sv_intel.lua).
function Units.TollMult(self, cand, now)
	local key
	if cand.Unit then key = cand.Unit.Id
	else
		local sq = cand.Npc and cand.Npc.TW_Squad
		if sq then sq.TollKey = sq.TollKey or "s" .. tostring(sq.Id) key = sq.TollKey
		elseif cand.Ply then cand.Ply.TW_TollKey = cand.Ply.TW_TollKey or "p" .. cand.Ply:UserID() key = cand.Ply.TW_TollKey end
	end
	if key == nil or not (TW.Intel and self.Base) then return 1 end
	return 1 + TW.Intel.For(self.Base):TollOf(key, now) / math_max(self.Price or 100, 1)
end
-- Miss feedback: one main-gun shot at a vehicle or contraption target is judged SHOT_JUDGE s later, a hit when any of this
-- unit's shells damaged something since (Units.NoteLanded). MISS_RESET misses in a row make the crew lay the gun again (a
-- new dispersion roll and a MISS_RELAY s pause); MISS_DROP misses give that target up for MISS_COOLDOWN s (Unit:ScoreShots).
local SHOT_JUDGE, MISS_RESET, MISS_DROP, MISS_RELAY, MISS_COOLDOWN = 2.5, 3, 5, 1.5, 25
Units.MISS_RESET, Units.MISS_DROP, Units.SHOT_JUDGE = MISS_RESET, MISS_DROP, SHOT_JUDGE

--- Records that a shell of Unit damaged something at Now (called from the damage hook).
function Units.NoteLanded(unit, now)
	unit.LandedAt = now
end

--- Whether target candidate Cand was given up after misses and is still on cooldown at Now.
local function GivenUp(self, cand, now)
	local skip = self.MissSkip
	local key = cand.Unit or cand.Con
	local untilAt = skip and key and skip[key]
	if not untilAt then return false end
	if now >= untilAt then skip[key] = nil return false end
	return true
end

local function SameTarget(a, b)
	return (a.Unit and b.Unit == a.Unit) or (a.Ply and b.Ply == a.Ply) or (a.Npc and b.Npc == a.Npc) or (a.Con and b.Con == a.Con)
end
local function IsTarget(hit, cand)
	if cand.Unit then return hit.TW_Unit == cand.Unit end
	if cand.Npc then return hit == cand.Npc end
	if cand.Con then return hit.CFW_GetContraption ~= nil and TW.Infantry.ConOf(hit) == cand.Con end
	local veh = cand.Ply:GetVehicle()
	if hit == cand.Ply or hit == veh then return true end
	if not (hit.CFW_GetContraption and IsValid(veh) and veh.CFW_GetContraption) then return false end
	local con = veh:CFW_GetContraption()
	return con ~= nil and hit:CFW_GetContraption() == con
end

-- Adds the side's known attackers (sv_alarm.lua) to the candidates at any range, and marks those already there.
local function AddKnown(self, now, riflemen, safe)
	local known = TW.Alarm and TW.Alarm.Of(self.Base)
	if not known then return end
	local myPos = self.Pos
	for who, untilAt in pairs(known) do
		if now >= untilAt then known[who] = nil
		else
			local found
			for i = 1, SN do
				local c = SCands[i]
				if c.Unit == who or c.Npc == who or c.Ply == who then found = c break end
			end
			if not found then
				if who.KeyParts then -- a vehicle (a soldier entity has a Base too: its parent class)
					if who.Alive and who.Pos and not who.InSafe and TW.BasesHostile(who.Base, self.Base) then
						AddCand(who, nil, nil, who.Pos:DistToSqr(myPos), who.Power) found = SCands[SN]
					end
				elseif IsValid(who) and who.TW_Squad then
					if (riflemen or who.TW_AT) and not who.Burrowed and who:Health() > 0 and not (safe and TW.SoldierShielded(who, who.TW_Squad.Base, who:GetPos())) then
						AddCand(nil, who, nil, who:GetPos():DistToSqr(myPos), 0.2) found = SCands[SN]
					end
				elseif IsValid(who) and who:Alive() and TargetHostile(self, who) and not TW.InAnySafeZone(who:GetPos()) then
					AddCand(nil, nil, who, who:GetPos():DistToSqr(myPos), Units.SeatedPower(who, TW.Infantry and TW.Infantry.PlayerTargets(now))) found = SCands[SN]
				end
			end
			if found then found.Alarmed = true end
		end
	end
end

local SNear, SPos, SCrowd = {}, Vector(), {}
function Unit:Sense(now)
	local range = self:EngageRange()
	local range2 = range * range
	local big = math.max(range, self:EngageRange(true))
	local big2 = big * big
	local myPos = self.Pos
	for i = SN, 1, -1 do SCands[i] = nil end
	SN = 0

	-- Only what the grid finds near us is examined (dev/docs/MODEL.md G3: a superset of everything in range; the exact
	-- tests below are the same as scanning every vehicle, soldier and player).
	local grid = TW.Grid
	grid.Build(now)
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	local myBase = self.Base
	local safe = TW.CV.SafeZone:GetBool()
	local riflemen = SmallGun(self.Gun1) or SmallGun(self.Gun2) or BlastGun(self.Gun1)
		or (self.HasBlast ~= nil and self:HasBlast(now))
	for i = 1, grid.Near(myPos.x, myPos.y, big, SNear) do
		local slot = SNear[i]
		local kindId, entry = kind[slot], ref[slot]
		if kindId == 1 then
			local other = entry
			-- No spawn camping: a unit still at home is fair game only while it fights (has a visible target).
			if other ~= self and other.Alive and other.Activated and other.Pos and TW.BasesHostile(other.Base, myBase) and not other.InSafe
				and not (safe and other.AtHome and not (other.Target and other.Target.Visible)) then
				local distSq = other.Pos:DistToSqr(myPos)
				if distSq < big2 then AddCand(other, nil, nil, distSq, other.Power) end
			end
		elseif kindId == 2 then
			local npc, squad = entry, aux[slot]
			-- Soldiers by their grid position (at most a grid period old; no engine call per soldier). Soldiers inside
			-- their spawn protection are immune: shooting them only wastes ammo.
			if (riflemen or npc.TW_AT) and not npc.Burrowed and TW.BasesHostile(squad.Base, myBase) then -- a burrowed creature is under the ground
				local dx, dy, dz = grid.X[slot] - myPos.x, grid.Y[slot] - myPos.y, grid.Z[slot] - myPos.z
				local distSq = dx * dx + dy * dy + dz * dz
				if distSq < range2 then
					SPos:SetUnpacked(grid.X[slot], grid.Y[slot], grid.Z[slot])
					if not (safe and (TW.SoldierShielded(npc, squad.Base, SPos) or (not npc.Enemy and TW.InSafeZone(squad.Base, SPos)))) and IsValid(npc) then
						AddCand(nil, npc, nil, distSq, 0.2) -- a soldier at home is a target only while it fights (no spawn camping)
						local cell = math.floor(SPos.x / CROWD_CELL) * 65536 + math.floor(SPos.y / CROWD_CELL)
						SCands[SN].Cell, SCrowd[cell] = cell, (SCrowd[cell] or 0) + 1
					end
				end
			end
		elseif kindId == 4 then
			-- A hostile NPC or NextBot that is not TW's (sv_foreign.lua): a rifleman's target, like a soldier.
			if riflemen and IsValid(entry) and TW.Foreign.Hostile[entry] then
				self.KinKind = self.KinKind or (TW.Infantry and TW.Infantry.KindFor(self.Base)) or false
			end
			if riflemen and IsValid(entry) and TW.Foreign.HostileTo(entry, self.KinKind or nil) then -- never its side's own kin
				local distSq = entry:GetPos():DistToSqr(myPos)
				if distSq < range2 then AddCand(nil, entry, nil, distSq, 0.2) end
			end
		elseif kindId == 3 then
			local ply = entry
			if IsValid(ply) and ply:Alive() and (ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_NOCLIP) and TargetHostile(self, ply) and not TW.InAnySafeZone(ply:GetPos()) then
				local distSq = ply:GetPos():DistToSqr(myPos)
				local veh = ply:GetVehicle()
				if distSq < (IsValid(veh) and big2 or range2) then
					AddCand(nil, nil, ply, distSq, IsValid(veh) and Units.SeatedPower(ply, TW.Infantry and TW.Infantry.PlayerTargets(now)) or 0.4)
				end
			end
		end
	end
	-- Armed player contraptions (sv_infantry_targets.lua). One a hostile player sits in is already their candidate.
	local infantry = TW.Infantry
	if infantry and infantry.PlayerTargets then
		for _, playerTarget in ipairs(infantry.PlayerTargets(now)) do
			local ent = playerTarget.Ent
			if playerTarget.Armed and IsValid(ent) and not (playerTarget.Manned and TargetHostile(self, playerTarget.Ply)) and infantry.ConHostileTo(playerTarget, myBase) then
				local pos = ent:GetPos()
				local distSq = pos:DistToSqr(myPos)
				if distSq < big2 and not TW.InAnySafeZone(pos) then AddCand(nil, nil, nil, distSq, playerTarget.Role == "MBT" and 1.5 or 1, playerTarget.Con, ent) end
			end
		end
	end
	AddKnown(self, now, riflemen, safe)
	local cands = SCands
	for i = 1, SN do
		local c = cands[i]
		if c.Npc then c.Power = Units.SoldierPower(c.Npc, c.D, c.Cell and SCrowd[c.Cell]) end
	end
	for cell in pairs(SCrowd) do SCrowd[cell] = nil end
	table.sort(cands, ByD)

	local cur = self.Target
	local best, bestScore = nil, 0
	local pinning = TW.Infantry and TW.Infantry.Pinning
	-- Score = Pre * (visible and 3 or 0.25), where Pre (power over distance, current target, attacker, pinning our
	-- infantry, on our objective) is known before the line-of-sight trace. Candidates are checked in descending Pre and
	-- the search stops once the best score so far reaches 3 * Pre of the next: no later candidate could win even if
	-- visible. Same choice as scoring all of them (ties aside), with fewer traces and aim-point calls.
	local zone = self.Order and self.Order.Zone
	local zPos, zoneReachSq
	if zone and IsValid(zone) then
		local zoneReach = zone:GetRadius() * 1.5
		zPos, zoneReachSq = zone:GetPos(), zoneReach * zoneReach
	end
	for i = 1, #cands do
		local c = cands[i]
		local pre = (0.5 + c.Power) / (1 + math_sqrt(c.D) / 2500)
		if cur and SameTarget(c, cur) then pre = pre * 1.4 end
		if pinning and pinning(myBase, c.Unit or c.Npc or c.Ply, now) then pre = pre * 2 end -- it is fighting our infantry
		pre = pre * Units.TollMult(self, c, now) -- it has been killing our side
		local foe = TW.Matchup and (c.Unit or c.Ply and TW.Matchup.PlayerFoe(c.Ply, now))
		if foe then pre = pre * TW.Matchup.Weight(self, foe, now) end -- can I hurt it, can it hurt me
		if c.Alarmed then pre = pre * 3 end -- it is shooting at us
		if zPos then
			local tgtPos = c.Unit and c.Unit.Pos or (c.Npc or c.Ply or c.Ent):GetPos()
			if tgtPos:DistToSqr(zPos) < zoneReachSq then pre = pre * 1.5 end
		end
		c.Pre = pre
	end
	for i = 2, #cands do -- insertion sort by Pre, highest first (a few dozen at most)
		local c, j = cands[i], i - 1
		while j >= 1 and cands[j].Pre < c.Pre do cands[j + 1] = cands[j] j = j - 1 end
		cands[j + 1] = c
	end
	local examined = math_min(#cands, 6) -- line-of-sight traces only for the best six
	for i = 1, examined do
		local c = cands[i]
		if bestScore >= c.Pre * 3 then break end
		local point = AimPointFor(self, c)
		local vis = self:CanSee(point, IsTarget, c)
		local score = c.Pre * (vis and 3 or 0.25)
		if not (c.Alarmed or cur and SameTarget(c, cur)) and not Units.MayAcquire(self, c, vis) then score = 0 end
		if score > 0 and not c.Alarmed and GivenUp(self, c, now) then score = 0 end
		if score > bestScore then
			best, bestScore = c, score
			best.Visible, best.Point = vis, point
		end
	end

	if best then
		local same = cur and SameTarget(best, cur)
		if same then
			Units.Refresh(cur, best, now)
			if best.Alarmed then cur.Point = best.Point end -- known to the side: its live position, seen or not
			if not cur.Visible and Units.Lost(cur) then self.Target = nil end -- unseen and moved off where the guns aim
		else
			-- A new target: its own record (the candidate is a pooled one, reused by the next Sense).
			if not cur and best.Visible and TW.Amb and TW.Amb.Bark then TW.Amb.Bark(self.Base, 1) end -- "contact" on our radio
			self.Target = { Unit = best.Unit, Npc = best.Npc, Ply = best.Ply, Con = best.Con, Ent = best.Ent, D = best.D, Power = best.Power, Visible = best.Visible,
				Point = best.Point, Acquired = now, LastSeen = best.Visible and now or 0 }
		end
	elseif cur then
		self.Target = nil -- no longer a candidate: out of reach, in a safe zone, or no longer hostile
	end

	-- Drop dead / invalid targets.
	local tgtRec = self.Target
	if tgtRec and ((tgtRec.Unit and not tgtRec.Unit.Alive) or (tgtRec.Ply and (not IsValid(tgtRec.Ply) or not tgtRec.Ply:Alive()))
		or (tgtRec.Npc and (not IsValid(tgtRec.Npc) or tgtRec.Npc:Health() <= 0)) or (tgtRec.Con and not IsValid(tgtRec.Ent))) then self.Target = nil end
	-- A player who stopped being hostile (aggro expired) is no longer a target.
	if self.Target and self.Target.Ply and not TargetHostile(self, self.Target.Ply) then self.Target = nil end
	-- A contraption out of ammo is scrap metal, not a threat: dropped once its crates run dry (rechecked every 2 s).
	tgtRec = self.Target
	if tgtRec and tgtRec.Con and now >= (tgtRec.ArmedAt or 0) then
		tgtRec.ArmedAt = now + 2
		if not (TW.Infantry.ConArmed(tgtRec.Con) or tgtRec.Ply and TargetHostile(self, tgtRec.Ply)) then self.Target = nil end
	end
	-- A fire mission (TW.Strike.Call): with no live target of its own the vehicle shells the marked point; its guns fire
	-- only where the muzzle sees it (UpdateFire's line and splash vetoes), and a real enemy always comes first.
	local mission = self.Mission
	if mission then
		if now >= mission.Until then
			self.Mission = nil
			if self.Target and self.Target.Mission then self.Target = nil end
		elseif not Units.MissionLive(self.Base, mission, now) then
			if self.Target and self.Target.Mission then self.Target = nil end
		elseif not self.Target then
			self.Target = { Mission = true, Point = mission.Point, Visible = true, Acquired = now, LastSeen = now, Power = 0, D = self.Pos and self.Pos:Distance(mission.Point) or 0 }
		end
	end
end

-- The crew's wobble, u: AimError degrees at first sight, down to SETTLED of it as they settle (Settle s). Fights run at
-- 10 000 u and over, where the old floor of a third never fell inside a tank.
local SETTLED = 0.12
function Units.AimSpread(diff, settle, dist)
	return math.tan(math_rad(diff.AimError * (SETTLED + (1 - SETTLED) * math_exp(-settle / diff.Settle)))) * dist
end

-- Ballistics: lead, drop and own-motion compensation (skipped where the AIO's FCS already does it).
function Unit:ComputeAim(now)
	local tgt = self.Target
	local muzzle = self:Muzzle()

	if not tgt then
		self.AimValid = false
		local threatPt = Units.ThreatAt(self)
		local watchPt = not threatPt and self:WatchPoint(now)
		if watchPt then return watchPt end
		local rest = self.RestAimV
		if not rest then rest = Vector() self.RestAimV = rest end -- one Vector per unit, rewritten each call
		if threatPt then rest:SetUnpacked(threatPt.x, threatPt.y, threatPt.z + 60) return rest end
		local selfPos, fwd = self.Pos, self.Baseplate:GetForward()
		rest:SetUnpacked(selfPos.x + fwd.x * 3000, selfPos.y + fwd.y * 3000, selfPos.z + fwd.z * 3000 + 60)
		return rest
	end

	local point = tgt.Point or AimPointFor(self, tgt)
	if tgt.Unit then
		point = (tgt.Unit.Activated and tgt.Visible) and AimPointFor(self, tgt) or point
	elseif (IsValid(tgt.Ply) or IsValid(tgt.Npc) or IsValid(tgt.Ent)) and tgt.Visible then
		point = AimPointFor(self, tgt)
	end

	local tVel = not tgt.Visible and vector_origin or tgt.Unit and tgt.Unit.Vel or (IsValid(tgt.Npc) and tgt.Npc:GetVelocity()) or (IsValid(tgt.Ent) and tgt.Ent:GetVelocity()) or (IsValid(tgt.Ply) and (IsValid(tgt.Ply:GetVehicle()) and RootOf(tgt.Ply:GetVehicle()):GetVelocity() or tgt.Ply:GetVelocity())) or vector_origin
	local myVel = self.Vel or vector_origin
	local muzzleVel = Units.LayVelocity(self, tgt)
	local lead = self.Diff.Lead

	-- Lead, own-motion and drop in plain numbers (this ran ~15 Vector temporaries a call at 10 Hz per engaged vehicle).
	local mx, my, mz = muzzle.x, muzzle.y, muzzle.z
	local px, py, pz = point.x, point.y, point.z
	local tx, ty, tz = tVel.x, tVel.y, tVel.z
	local vx, vy, vz = myVel.x, myVel.y, myVel.z
	local own = not self.UsesFCS
	local dx, dy, dz = px - mx, py - my, pz - mz
	local flight = math_sqrt(dx * dx + dy * dy + dz * dz) / muzzleVel
	local qx, qy, qz = px, py, pz
	for _ = 1, 2 do
		local leadDist = flight * lead
		qx, qy, qz = px + tx * leadDist, py + ty * leadDist, pz + tz * leadDist
		if own then qx, qy, qz = qx - vx * flight, qy - vy * flight, qz - vz * flight end
		dx, dy, dz = qx - mx, qy - my, qz - mz
		flight = math_sqrt(dx * dx + dy * dy + dz * dz) / muzzleVel
	end
	if own then
		local gravity = ACF and ACF.Gravity and -ACF.Gravity.z or 600
		qz = qz + 0.5 * gravity * flight * flight * (1 + flight * 0.12) -- small drag allowance
	end

	-- Human-like dispersion that shrinks as the crew settles on the target (a uniform draw in the unit cube, as VectorRand).
	local aimOff, aimOffGoal = self.AimOffset, self.AimOffsetTarget
	if now >= self.NextAimRoll then
		self.NextAimRoll = now + 1.2
		local ex, ey, ez = qx - mx, qy - my, qz - mz
		local spread = Units.AimSpread(self.Diff, now - (tgt.Acquired or now), math_sqrt(ex * ex + ey * ey + ez * ez))
		local ez2 = (math_random() * 2 - 1) * spread * 0.5 -- a man and a hull are both shorter than they are wide or long
		aimOffGoal:SetUnpacked((math_random() * 2 - 1) * spread, (math_random() * 2 - 1) * spread, ez2)
	end
	aimOff:SetUnpacked(aimOff.x + (aimOffGoal.x - aimOff.x) * 0.25, aimOff.y + (aimOffGoal.y - aimOff.y) * 0.25, aimOff.z + (aimOffGoal.z - aimOff.z) * 0.25)

	self.AimValid = tgt.Visible
	local aimPt = self.AimPointV
	if not aimPt then aimPt = Vector() self.AimPointV = aimPt end -- one Vector per unit, rewritten each call
	aimPt:SetUnpacked(qx + aimOff.x, qy + aimOff.y, qz + aimOff.z)
	self.AimPoint = aimPt
	return aimPt
end

-- A guided missile is flown the whole way by this vehicle's laser computer, which turns only 15 degrees off the turret:
-- with a missile in the air the crew stays on the contact it fired at, or the turret takes the dot (and the missile) to
-- whatever it looks at next. True while one is being flown.
function Unit:GuideHold()
	local rack = self.Gun3
	local air = IsValid(rack) and rack.InAirMissiles
	if not air then return false end
	if next(air) and self.Guided then self.Target = self.Guided return true end
	self.Guided = self.Target
	return false
end

-- Where the missile's dot belongs: the body of the contact fired at, not the gun's lay (lead, shell drop and aim spread
-- are for shells and walk a dot off the hull). A contact lost from sight or destroyed keeps the last dot; nil if none.
function Unit:GuideDot()
	local tgt = self.Guided
	if tgt and tgt.Visible and (tgt.Unit or tgt.Npc or tgt.Con or tgt.Ply) then
		local p = AimPointFor(self, tgt)
		if p ~= vector_origin then
			self.Dot = self.Dot or Vector()
			self.Dot:SetUnpacked(p.x, p.y, p.z)
		end
	end
	return self.Dot
end

-- Watching: with no target of its own, a vehicle lays its turret on the nearest enemy vehicle or squad its side saw in
-- the last WATCH_FRESH s within engage range (the general's contact memory, sv_intel.lua), so it faces where the enemy is
-- known to be before it appears. AI contacts only: players are known to generals exactly, and a turret tracking a player
-- through a wall would be a cheat. Refreshed every WATCH_DT s; nil when there is nothing to watch.
local WATCH_FRESH, WATCH_DT = 30, 2
function Unit:WatchPoint(now)
	if now < (self.DeckUntil or 0) then return nil end -- men on the deck (sv_infantry_board.lua): the turret stays forward
	if now < (self.WatchAt or 0) then return self.Watch end
	self.WatchAt = now + WATCH_DT
	self.Watch = nil
	local intel = TW.Intel and TW.Intel.For and IsValid(self.Base) and TW.Intel.For(self.Base)
	if not (intel and intel.Mem and self.Pos) then return nil end
	local engageRange = TW.CV.EngageRange:GetFloat()
	local best, bestDistSq = nil, engageRange * engageRange
	local px, py = self.Pos.x, self.Pos.y
	for _, memo in pairs(intel.Mem) do
		if not memo.Player and now - (memo.Seen or -99) < WATCH_FRESH then
			local dx, dy = memo.x - px, memo.y - py
			local distSq = dx * dx + dy * dy
			if distSq < bestDistSq then best, bestDistSq = memo, distSq end
		end
	end
	if not best then return nil end
	local watchV = self.WatchV
	if not watchV then watchV = Vector() self.WatchV = watchV end
	watchV:SetUnpacked(best.x, best.y, (best.z or self.Pos.z) + 60)
	self.Watch = watchV
	return watchV
end

-- Platoons: vehicles of one side on the same objective move as one. Once a second each counts its friends on that
-- objective within BOUND_NEAR2 (PlatFriends): the one nearest the goal (BoundFd) and the rearmost that is closing (a
-- friend's own last two counts, PlatPrevD - PlatD; wedged, crawling or parked friends are never waited for).
-- In contact (a visible target, a standing threat or a watched contact): bounding overwatch. The vehicle a bound
-- (BOUND_LEN) ahead of every friend halts, hull to the threat (Unit:Drive's hold branch), and covers them while they
-- close; it moves on once one draws level, and the friend that gets a bound ahead covers next.
-- Out of contact: a vehicle more than COLUMN_LEN ahead of the rearmost closing friend closes up (Closing: Unit:Drive caps
-- its speed) until it is within COLUMN_LEN * 0.6, so the platoon travels and arrives together. Alone, never slowed.
local BOUND_LEN, BOUND_CLOSE, BOUND_NEAR2, COLUMN_LEN = 750, 32, 2500 * 2500, 1500
local ADVANCE = { capture = true, attack = true }
function Unit:Platoon(now)
	local order = self.Order
	if not (order and ADVANCE[order.Type] and order.Pos and not self.Arrived and not self.InHold and self.Pos) then
		self.Overwatch, self.BoundHalt, self.BoundFd, self.Closing, self.PlatFriends, self.PlatD, self.PlatPrevD = false, false, nil, false, 0, nil, nil
		return false
	end
	if now >= (self.BoundAt or 0) then
		self.BoundAt = now + 1
		local goal = order.Pos
		local myD = self.Pos:Distance(goal)
		self.PlatPrevD, self.PlatD = self.PlatD, myD
		local friends, frontDist, rearDist = 0, math.huge, nil
		for _, friend in ipairs(Units.List) do
			if friend ~= self and friend.Alive and friend.Pos and friend.Base == self.Base and friend.Order and friend.Order.Zone == order.Zone and friend.Pos:DistToSqr(self.Pos) < BOUND_NEAR2 then
				friends = friends + 1
				local friendDist = friend.Pos:Distance(goal)
				if friendDist < frontDist then frontDist = friendDist end
				if friend.PlatPrevD and friend.PlatD and friend.PlatPrevD - friend.PlatD >= BOUND_CLOSE and (not rearDist or friendDist > rearDist) then rearDist = friendDist end
			end
		end
		local contact = (self.Target and self.Target.Visible) or Units.Threatened(self, now) or self.Watch ~= nil
		local lead, closing = frontDist - myD, self.BoundFd ~= nil and self.BoundFd - frontDist >= BOUND_CLOSE
		self.PlatFriends, self.BoundFriends, self.BoundFd = friends, contact and friends or 0, friends > 0 and frontDist or nil
		self.BoundHalt = contact and closing and lead >= (self.BoundHalt and 0 or BOUND_LEN)
		self.Closing = not contact and rearDist ~= nil and rearDist - myD > (self.Closing and COLUMN_LEN * 0.6 or COLUMN_LEN)
	end
	self.Overwatch = self.BoundHalt == true
	return self.Overwatch
end

-- Tactic label (the HUD's tw_hud_tactics mode and the debugging view of the Phase 4 tactics): what this vehicle is
-- doing right now, most specific first. An index into TW.Tactics; reads state only, no traces.
local TASK_TACTIC = { assault = "assault", stage = "staging", pressure = "pressure", defend = "defending", reserve = "reserve", evade = "evading", support = "fire support", scout = "scouting" }
local STUCK_WHY = { flipped = true, nopath = true, blocked_unit = true, blocked_world = true, nodrive = true, stuck_driving = true }
function Unit:Tactic(now)
	local tactics = TW.TacticIdx
	local order = self.Order
	if self.Target and self.Target.Visible then return tactics["engaging"] end
	if order and order.Relocated and not self.Arrived then return tactics["breaking contact"] end
	if self.Overwatch then return tactics["overwatch"] end
	if (self.BoundFriends or 0) > 0 and now - (self.BoundAt or -99) < 2 then return tactics["bounding"] end
	if self.PathWhy == "hulldown" and not self.Arrived then return tactics["to hull-down"] end
	if self.InHold and self.HullDownSpot then return tactics["hull-down"] end
	if STUCK_WHY[self.Why] then return tactics["stuck"] end
	if (self.PlatFriends or 0) > 0 and not self.InHold and not self.Arrived and now - (self.BoundAt or -99) < 2 then return tactics["column"] end
	local task = order and TASK_TACTIC[order.Task]
	if task then return tactics[task] end
	if self.InHold or self.Arrived then return tactics["holding"] end
	if self.Moving then return tactics["moving"] end
	return 0
end

--- Is gun G pointing at Aim within its tolerance? From is where the line to Aim starts (the cached muzzle for the main
--- gun: it lies on the gun's own axis, so the direction is the same; other guns use their position). In numbers: the only
--- engine objects are the gun's forward (and position when no From is given).
--- Radius is how far off the aim point a shot may pass and still hit (Units.AimRadius); minDeg is the gun's own floor.
local function Aligned(gun, minDeg, aim, dist, from, radius)
	if not IsValid(gun) then return false end
	local origin = from or gun:GetPos()
	local dx, dy, dz = aim.x - origin.x, aim.y - origin.y, aim.z - origin.z
	local length = math_sqrt(dx * dx + dy * dy + dz * dz)
	if length < 1e-6 then return true end
	local fwd = gun:GetForward()
	radius = radius or 70
	local tol = math_deg(math.atan(radius / math_max(dist, 1)))
	if radius >= 70 then tol = math_max(minDeg, tol) end -- a soldier-sized target is not given the gun's floor
	return (fwd.x * dx + fwd.y * dy + fwd.z * dz) / length > math_cos(math_rad(tol))
end

Units.Aligned = Aligned -- tests
Units.MAIN_GATE = 0.2 -- degrees: the main gun's floor (0.6 let a shell leave 136 u off at 13 000 u)

--- The point the turret is really laid on for Aim: a turret computer (or the controller's own FCS) adds drop and takes
--- off the vehicle's drift (ACF-3 acf_controller/modules/fire_control.lua ProcessTurrets).
function Unit:LaidPoint(aim)
	if not self.UsesFCS then return aim end
	local ctrl = self.Ctrl
	local t = ctrl.GetTable and ctrl:GetTable() or {}
	local drop, travel = tonumber(t.Drop), tonumber(t.TravelTime)
	if not drop and ctrl.GetEnableFCS and ctrl:GetEnableFCS() then
		travel = self.Pos:Distance(aim) / (self.MuzzleVel or 31496)
		drop = 300 * travel * travel
	end
	local vel = self.Vel or vector_origin
	travel = travel or 0
	return Vector(aim.x - vel.x * travel, aim.y - vel.y * travel, aim.z + (drop or 0) - vel.z * travel)
end

--- How far off its aim point a shot may pass and still hit this target: a vehicle 70 u, a soldier or a player on foot
--- 24 u (the main gun waited only for 70 u, and every soldier hit was luck: shells went over them).
function Units.AimRadius(tgt)
	if tgt.Npc or (tgt.Ply and not (IsValid(tgt.Ply) and IsValid(tgt.Ply:GetVehicle()))) then return 24 end
	return 70
end

local FF_SPLASH_SQR = 350 * 350
local SHIELD_MAX = 4
--- True when a non-hostile vehicle or soldier (not the target) is within splash range of Point.
local FNear = {}
function Unit:FriendNear(point, tgt, menExpendable)
	local grid = TW.Grid
	grid.Build(CurTime())
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	for i = 1, grid.Near(point.x, point.y, 350, FNear) do -- 350 = FF_SPLASH: only entries that can be that close
		local slot = FNear[i]
		local kindId, entry = kind[slot], ref[slot]
		if kindId == 1 then
			local other = entry
			if other ~= self and other.Alive and other ~= tgt.Unit and other.Pos and not TW.BasesHostile(other.Base, self.Base)
				and other.Pos:DistToSqr(point) < FF_SPLASH_SQR then return true end
		elseif kindId == 2 and not menExpendable then
			local npc = entry
			if npc ~= tgt.Npc and IsValid(npc) and not TW.BasesHostile(aux[slot].Base, self.Base) and npc:GetPos():DistToSqr(point) < FF_SPLASH_SQR then return true end
		end
	end
	return false
end

-- The guns fire once laid within a tolerance of the aim point (the MG within 3 degrees), so rounds leave on a cone, not
-- the muzzle-to-aim line: the line check is joined by hulls swept along it in LINE_SEGMENTS pieces, each as wide as the
-- cone at its far end (LINE_SLOPE ~ tan 3 degrees) and never taller than LINE_TALL, so a low muzzle does not stop on the
-- ground in front of it.
local LINE_SEGMENTS, LINE_MIN, LINE_MAX, LINE_TALL, LINE_SLOPE = 3, 16, 64, 24, 0.053
local LineOut = {}
local LineHull = { output = LineOut, mask = MASK_SHOT, mins = Vector(), maxs = Vector() }
--- True when a non-hostile soldier, vehicle or player (not part of the target) stands where a round from From toward To
--- can pass.
function Unit:AllyInLine(from, to, tgt, menExpendable)
	local len = from:Distance(to)
	if len < 1 then return false end
	local dir = to - from
	LineHull.filter = self.T.Filter
	for k = 1, LINE_SEGMENTS do
		local near, far = (k - 1) / LINE_SEGMENTS, k / LINE_SEGMENTS
		local half = math_min(LINE_MIN + len * far * LINE_SLOPE, LINE_MAX)
		local tall = math_min(half, LINE_TALL)
		LineHull.mins:SetUnpacked(-half, -half, -tall)
		LineHull.maxs:SetUnpacked(half, half, tall)
		LineHull.start, LineHull.endpos = from + dir * near, from + dir * far
		util.TraceHull(LineHull)
		local hit = LineOut.Entity
		if IsValid(hit) and not (hit.TW_Unit and hit.TW_Unit == tgt.Unit) and hit ~= tgt.Npc and hit ~= tgt.Ply and TW.Friendly(hit, self.Base)
			and not (menExpendable and not hit.TW_Unit and not hit:IsPlayer()) then
			return true
		end
	end
	return false
end

--- Peeking: a holding vehicle whose muzzle is blocked by cover its eye sees past creeps forward (PeekFrom: where the
--- creep began) until the gun clears. A creep of one hull length (Footprint) that did not clear it ends the peek, and no
--- new peek starts within a hull length of that spot (PeekFailed); a clear line or no target ends it at once.
function Unit:PeekStep(blocked)
	local pos, from = self.Pos, self.PeekFrom
	if not (blocked and self.InHold and pos) then self.PeekFrom = nil return end
	local radiusSq = (self.Footprint or 150) ^ 2
	if from then
		if pos:DistToSqr(from) > radiusSq then self.PeekFailed, self.PeekFrom = from, nil end
		return
	end
	local failed = self.PeekFailed
	if not (failed and pos:DistToSqr(failed) < radiusSq) then self.PeekFrom = Vector(pos.x, pos.y, pos.z) end
end

-- ACF reloads an empty gun only when it is fired or told to (its weapon_not_loading hint): a gun emptied in one fight
-- sat empty while the vehicle drove on, and met the next enemy with a whole reload to wait out. Once a second each
-- Empty gun is told to load (never a Loaded one: Reload unloads that first).
local RELOAD_EVERY = 1
function Unit:KeepLoaded(now)
	if now < (self.ReloadAt or 0) then return end
	self.ReloadAt = now + RELOAD_EVERY
	local gun1, gun2 = self.Gun1, self.Gun2
	if IsValid(gun1) and gun1.State == "Empty" and gun1.TriggerInput then gun1:TriggerInput("Reload", 1) end
	if IsValid(gun2) and gun2.State == "Empty" and gun2.TriggerInput then gun2:TriggerInput("Reload", 1) end
end

--- Counts main-gun shots at Tgt and their outcome; Shooting is true on a frame the gun fires. See SHOT_JUDGE above.
function Unit:ScoreShots(now, tgt, shooting)
	if self.MissTgt ~= tgt then self.MissTgt, self.Misses, self.ShotAt = tgt, 0, nil end
	if not tgt or not (tgt.Unit or tgt.Con) then return end
	local shotAt = self.ShotAt
	if not shotAt then
		if shooting then self.ShotAt = now end
		return
	end
	if now - shotAt < SHOT_JUDGE then return end
	self.ShotAt = nil
	if (self.LandedAt or -1) >= shotAt then self.Misses = 0 return end
	local misses = (self.Misses or 0) + 1
	self.Misses = misses
	if misses >= MISS_DROP then
		local skip = self.MissSkip
		if not skip then skip = setmetatable({}, { __mode = "k" }) self.MissSkip = skip end
		skip[tgt.Unit or tgt.Con] = now + MISS_COOLDOWN
		self.Target, self.MissTgt, self.Misses = nil, nil, 0
	elseif misses >= MISS_RESET then
		self.NextAimRoll, self.RelayUntil = 0, now + MISS_RELAY
		self.AimOffset:SetUnpacked(0, 0, 0)
		self.AimOffsetTarget:SetUnpacked(0, 0, 0)
	end
end

-- A round stopped this far short of the aim point is wasted (a share of the distance let a lift 500 u short pass).
local SHOT_SLACK = 200
function Units.Wasted(fraction, dist) return (1 - fraction) * dist > SHOT_SLACK end

--- A door, lift or wall brush of the map stops a round as the world does (gm_genesis: 22 shells into one lift).
function Units.MapSolid(ent)
	return IsValid(ent) and ent.CreatedByMap ~= nil and ent:CreatedByMap() or false
end

--- Whether a target record's thing is gone: wrecked, dead or removed.
function Units.Dead(tgt)
	if tgt.Unit then return not tgt.Unit.Alive end
	if tgt.Ply then return not IsValid(tgt.Ply) or not tgt.Ply:Alive() end
	if tgt.Npc then return not IsValid(tgt.Npc) or (tgt.Npc.Health ~= nil and tgt.Npc:Health() <= 0) end
	return tgt.Con ~= nil and not IsValid(tgt.Ent)
end

--- Whether the crew has settled enough to spend a main-gun round: the wobble is within SHOT_SPREAD u, or about as good as
--- it gets at this range (live: rounds fired on first sight at 10 000 u landed hundreds of units wide, at nothing).
local SHOT_SPREAD = 200
function Units.Settled(diff, settle, dist)
	if not (diff and diff.AimError and diff.Settle) then return true end
	return Units.AimSpread(diff, settle, dist) <= math_max(SHOT_SPREAD, 1.5 * Units.AimSpread(diff, 1e9, dist))
end

--- Whether an area fire mission still has something to shell: a player's own call, or an enemy the side saw within
--- SEEN_S s close to the mark.
local SEEN_S, SEEN_R2 = 20, 700 * 700
function Units.MissionLive(base, mission, now)
	if mission.Player then return true end
	local intel = TW.Intel and TW.Intel.For and base and TW.Intel.For(base)
	if not (intel and intel.Mem) then return true end
	for _, memo in pairs(intel.Mem) do
		if now - (memo.Seen or -99) < SEEN_S and (memo.x - mission.Point.x) ^ 2 + (memo.y - mission.Point.y) ^ 2 < SEEN_R2 then return true end
	end
	return false
end

function Unit:UpdateFire(now)
	self:KeepLoaded(now)
	local tgt = self.Target
	if tgt and Units.Dead(tgt) then self.Target, tgt = nil, nil end -- killed since the last look: never shoot the spot
	if tgt and tgt.Visible and self.ChooseRound then self:ChooseRound(tgt, now) end
	local can = tgt and tgt.Visible and self.AimValid and not (self.InSafe and TW.CV.SafeZone:GetBool())
		and now - (tgt.Acquired or now) >= self.Diff.Reaction

	-- Friendly-fire veto: the last LOS trace hit a non-hostile TW vehicle, soldier or player.
	local shield, blocked = false, false
	if can then
		TrData.start = self:Muzzle()
		TrData.endpos = self.AimPoint
		TrData.filter = self.T.Filter
		util_TraceLine(TrData)
		local hit = TrOut.Entity
		-- The eye can see over or around cover the muzzle cannot: a world hit well short of the aim point wastes the shot.
		if (TrOut.HitWorld or Units.MapSolid(hit)) and Units.Wasted(TrOut.Fraction, TrData.start:Distance(self.AimPoint)) then
			can = false
			self.MuzzleBlocked = (self.MuzzleBlocked or 0) + 1
			blocked = true
		end
		if IsValid(hit) and not (hit.TW_Unit and hit.TW_Unit == tgt.Unit) and hit ~= tgt.Npc and hit ~= tgt.Ply and TW.Friendly(hit, self.Base) then
			can = false
			shield = hit:IsPlayer()
		end
		-- Splash veto: the line can be clear while an ally stands next to the target (escorts, a brawl at a zone); HE
		-- and near misses kill them. Only on frames we would fire; a few vehicles and squads to scan.
		-- Patience (s, set by whoever wants the kill enough; nil = endless): how long its own foot soldiers can hold a shot.
		-- Friendly vehicles and players always do.
		if can and self.AimPoint then
			local spend = self.Patience ~= nil and self.HeldSince ~= nil and now - self.HeldSince >= self.Patience
			if self:FriendNear(self.AimPoint, tgt, spend) or self:AllyInLine(TrData.start, self.AimPoint, tgt, spend) then
				can = false
				self.FFHeld = (self.FFHeld or 0) + 1
				self.HeldSince = self.HeldSince or now
			elseif not spend then
				self.HeldSince = nil
			end
		end
	end
	self:PeekStep(blocked)

	-- Body-shielding: a friendly player in the line of fire delays the shot, never forever. After SHIELD_MAX s of
	-- continuous blocking the vehicle sidesteps for a new angle (it never shoots through the friendly).
	if shield then
		self.ShieldSince = self.ShieldSince or now
		if now - self.ShieldSince >= SHIELD_MAX and self.AimPoint then
			self:Sidestep(self.AimPoint.x - self.Pos.x, self.AimPoint.y - self.Pos.y, now)
			self.ShieldSince = nil -- tried: another SHIELD_MAX of blocking before the next try
		end
	else
		self.ShieldSince = nil
	end

	local fire1, fire2, fire3 = false, false, false
	if can then
		local aim = self.AimPoint
		local dist = self:Muzzle():Distance(aim)
		fire1 = GunMayHit(self.Gun1, tgt, dist) and Units.Settled(self.Diff, now - (tgt.Acquired or now), dist) and Aligned(self.Gun1, Units.MAIN_GATE, self:LaidPoint(aim), dist, self:Muzzle(), Units.AimRadius(tgt))
		if now < (self.RelayUntil or 0) then fire1 = false end -- laying the gun again after repeated misses
		if not fire1 then self:DepressionCheck(now, aim, self:Muzzle()) else self.LowSince = nil end -- gun at its lowest: back off
		fire2 = GunMayHit(self.Gun2, tgt, dist) and Aligned(self.Gun2, 3, aim, dist) and (dist < 4500 or tgt.Ply ~= nil or tgt.Npc ~= nil)
		if Aligned(self.Gun3, 5, aim, dist) and now >= self.NextMissile and (tgt.Power or 0) >= 1 and not tgt.Npc then
			fire3 = true
			self.NextMissile = now + 5
			self.HeldSince = nil -- the next missile waits its turn again
		end
		if fire1 and self.Traits.StopToShoot and IsValid(self.Gun1) and self.Gun1.State == "Loaded" and self.Diff.Angling then
			self.HaltUntil = now + 0.5 -- brief stop for an accurate shot
		end
		-- Standoff types (SPG) hold position and keep firing once the target is far enough away.
		local standoff = self.Traits.Standoff
		if standoff > 0 and dist > standoff and not (self.Order and self.Order.Type == "retreat") then
			self.HaltUntil = math_max(self.HaltUntil, now + 1.0)
		end
	end

	self:ScoreShots(now, tgt, fire1 and IsValid(self.Gun1) and self.Gun1.State == "Loaded")
	self:Act("Fire1", fire1)
	self:Act("Fire2", fire2)
	self:Act("Fire3", fire3)
	self:Act("FireSmoke", now < self.SmokeUntil)

	-- Turret computers need a lase to compute superelevation.
	if can and IsValid(TW.ACFLink(self.T, "TurretComputer")) and IsValid(self.Gun1) and now >= self.NextLase then
		self.NextLase = now + 1.5
		self.T.HitPos = self.AimPoint
		self.Ctrl:LaseTarget(self.T)
	end
end
