-- Targeting: Unit methods (Units.Meta, sv_unit.lua) for what a vehicle sees and shoots at: sight, target choice (Sense),
-- ballistics, watching, bounding overwatch and the tactic label. Loaded right after sv_unit.lua.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_abs, math_min, math_max, math_rad, math_deg, math_cos, math_exp, math_sqrt, math_random =
	math.abs, math.min, math.max, math.rad, math.deg, math.cos, math.exp, math.sqrt, math.random
local util_TraceLine = util.TraceLine
local Units = PB.Units
local Unit = Units.Meta
local UP = Vector(0, 0, 1)

local TrOut = {}
local TrData = { output = TrOut, mask = MASK_SHOT }

local function TargetHostile(u, ply)
	return PB.PlayerHostileTo(ply, u.Base)
end

--- Muzzle position, computed once per tick (aim, line of sight and fire checks all ask; dev/docs/MODEL.md G6). Callers
--- must not modify the returned Vector.
function Unit:Muzzle()
	local now = CurTime()
	if self.MuzzleAt == now and self.MuzzlePos then return self.MuzzlePos end
	local g = self.Gun1
	local p = IsValid(g) and g:LocalToWorld(g.Muzzle or vector_origin) or self.Pos + UP * 70
	self.MuzzleAt, self.MuzzlePos = now, p
	return p
end

--- Line of sight from our muzzle to Point; returns visible, hitEntity.
--- Line of sight from the muzzle to Point; a hit entity counts as seen when TargetCheck(Hit, Arg) says it is the target.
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
function Units.Heard(u, unit)
	local from = u.HitFrom
	return unit ~= nil and unit == u.LastAttacker and from ~= nil and unit.Pos ~= nil and unit.Pos:DistToSqr(from) < HEARD_R2
end

--- Where the threat is (a Vector) or nil: the point the last hit came from (ThreatPt), while that knowledge holds. A
--- known shooter (ThreatBy) while it is alive and within HEARD_R of that point; an unknown one while this unit is still
--- within RELOCATE_DIST of the spot where it was hit (ThreatSpot). Callers aim from where the unit is now.
local SPOT2 = Units.K.RELOCATE_DIST * Units.K.RELOCATE_DIST
function Units.ThreatAt(u)
	local p, by = u.ThreatPt, u.ThreatBy
	if not p then return nil end
	if by then return (by.Alive ~= false and by.Pos ~= nil and by.Pos:DistToSqr(p) < HEARD_R2) and p or nil end
	local s = u.ThreatSpot
	return (s ~= nil and u.Pos ~= nil and u.Pos:DistToSqr(s) < SPOT2) and p or nil
end
local THREAT_FADE = Units.K.THREAT_FADE
--- Does a threat stand against U: a hit placed one (ThreatTime) under THREAT_FADE s ago, and it is still where it was
--- (Units.ThreatAt). Every calm or contact decision asks this, so none keeps a clock of its own.
function Units.Threatened(u, now)
	local t = u.ThreatTime
	return t ~= nil and now - t < THREAT_FADE and Units.ThreatAt(u) ~= nil
end

--- Whether target record T is lost: gone, or more than HEARD_R from the point it was last seen at (where the guns aim),
--- so that point no longer finds it.
function Units.Lost(t)
	local u, e = t.Unit, t.Npc or t.Ply or t.Ent
	local p = u and u.Pos or (not u and IsValid(e) and e:GetPos()) or nil
	return not (p and t.Point and p:DistToSqr(t.Point) < HEARD_R2)
end

--- Whether a candidate may become a new target: one in sight, or one it hears.
function Units.MayAcquire(u, c, visible)
	return visible or Units.Heard(u, c.Unit)
end

function Unit:CanSee(point, targetCheck, arg)
	local from = self:Muzzle()
	if PB.Strike and PB.Strike.Blocks(from, point) then return false, nil end -- nobody sees through a smoke screen
	TrData.start = from
	TrData.endpos = point
	TrData.filter = self.T.Filter
	util_TraceLine(TrData)
	if Units.Unblocked(TrOut.Fraction, from:Distance(point)) then return true, nil end
	local hit = TrOut.Entity
	if IsValid(hit) and targetCheck(hit, arg) then return true, hit end
	return false, hit
end

local SOFT_AIM_Z = 20 -- u above a soldier's feet
local function AimPointFor(u, tgt)
	if tgt.Unit then
		local o = tgt.Unit
		if u.Diff.Weakspot and #o.KeyParts > 0 then
			-- Keep a chosen part for a while; switch if it dies.
			local part = tgt.Part
			if not IsValid(part) then
				part = o.KeyParts[math_random(#o.KeyParts)]
				tgt.Part = IsValid(part) and part or nil
			end
			if IsValid(part) then return part:WorldSpaceCenter() end
		end
		if not IsValid(o.Baseplate) then return o.Pos end
		local c = o.Baseplate:WorldSpaceCenter() -- a new Vector per call: callers may keep it as a seen point
		c.z = c.z + 30
		return c
	end
	if tgt.Npc then
		-- A soldier is aimed at near the knees: a shot a little high still hits the body, a low one bursts at his feet.
		-- Aimed at the chest, every high miss cleared his head and landed far behind him (owner: infantry overshot).
		if not IsValid(tgt.Npc) then return vector_origin end
		local p = tgt.Npc:GetPos() -- a new Vector per call, as WorldSpaceCenter was: callers may keep it as a seen point
		p.z = p.z + SOFT_AIM_Z
		return p
	end
	if tgt.Con then return IsValid(tgt.Ent) and tgt.Ent:WorldSpaceCenter() or vector_origin end
	local p = tgt.Ply
	local veh = p:GetVehicle()
	if IsValid(veh) then return veh:WorldSpaceCenter() end
	local feet = p:GetPos() -- on foot: the same low aim as a soldier
	feet.z = feet.z + SOFT_AIM_Z
	return feet
end

-- Guns above SMALL_CALIBER mm fire on soldiers only when they carry anti-armour weapons (PB_AT).
local SMALL_CALIBER = 30
local function SmallGun(g) return IsValid(g) and (tonumber(g.Caliber) or 0) <= SMALL_CALIBER end
local function GunMayHit(g, tgt) return not tgt.Npc or tgt.Npc.PB_AT or SmallGun(g) end
Units.TestGunMayHit = GunMayHit
Units.AimPointFor = AimPointFor -- tests

-- Any weapon but a machine gun or a smoke launcher lets a vehicle engage anything it can see on the map; machine-gun
-- vehicles keep pb_engage_range.
local MG_CLASSES = { MG = true, HMG = true, SL = true }
local function RealGun(g) return IsValid(g) and not MG_CLASSES[g.Class] end
local MapReach
local function MapSize()
	if not MapReach then
		local ok, mins, maxs = pcall(function() return game.GetWorld():GetModelBounds() end)
		local d = ok and mins and maxs and mins:Distance(maxs) or 0
		MapReach = d > 20000 and d or 60000
	end
	return MapReach
end
function Unit:EngageRange()
	if RealGun(self.Gun1) or RealGun(self.Gun2) or RealGun(self.Gun3) then return MapSize() end
	return math_min(PB.CV.EngageRange:GetFloat(), PB.Grid.MaxRange())
end

-- Sense works on pooled candidate records (no tables or closures per call); a new target gets its own copy.
local SPool, SCands, SN = {}, {}, 0
local function AddCand(unit, npc, ply, d, power, con, ent)
	SN = SN + 1
	local c = SPool[SN]
	if not c then c = {} SPool[SN] = c end
	c.Unit, c.Npc, c.Ply, c.D, c.Power, c.Part, c.Visible, c.Point = unit, npc, ply, d, power, nil, nil, nil
	c.Con, c.Ent = con, ent
	SCands[SN] = c
end
local function ByD(a, b) return a.D < b.D end

--- What killing candidate C is worth beyond its power: 1 + what it has killed of this side (its toll in the side's
--- Intel, fading) over this vehicle's own price. The keys are the ones deaths are booked under (sv_intel.lua).
function Units.TollMult(self, c, now)
	local key
	if c.Unit then key = c.Unit.Id
	else
		local sq = c.Npc and c.Npc.PB_Squad
		if sq then sq.TollKey = sq.TollKey or "s" .. tostring(sq.Id) key = sq.TollKey
		elseif c.Ply then c.Ply.PB_TollKey = c.Ply.PB_TollKey or "p" .. c.Ply:UserID() key = c.Ply.PB_TollKey end
	end
	if key == nil or not (PB.Intel and self.Base) then return 1 end
	return 1 + PB.Intel.For(self.Base):TollOf(key, now) / math_max(self.Price or 100, 1)
end
local function SameTarget(a, b)
	return (a.Unit and b.Unit == a.Unit) or (a.Ply and b.Ply == a.Ply) or (a.Npc and b.Npc == a.Npc) or (a.Con and b.Con == a.Con)
end
local function IsTarget(hit, c)
	if c.Unit then return hit.PB_Unit == c.Unit end
	if c.Npc then return hit == c.Npc end
	if c.Con then return hit.CFW_GetContraption ~= nil and PB.Infantry.ConOf(hit) == c.Con end
	local veh = c.Ply:GetVehicle()
	return hit == c.Ply or hit == veh
		or (hit.CFW_GetContraption and IsValid(veh) and hit:CFW_GetContraption() == veh:CFW_GetContraption())
end

local SNear, SPos = {}, Vector()
function Unit:Sense(now)
	local range = self:EngageRange()
	local range2 = range * range
	local myPos = self.Pos
	for i = SN, 1, -1 do SCands[i] = nil end
	SN = 0

	-- Only what the grid finds near us is examined (dev/docs/MODEL.md G3: a superset of everything in range; the exact
	-- tests below are the same as scanning every vehicle, soldier and player).
	local grid = PB.Grid
	grid.Build(now)
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	local myBase = self.Base
	local safe = PB.CV.SafeZone:GetBool()
	local riflemen = SmallGun(self.Gun1) or SmallGun(self.Gun2)
	for i = 1, grid.Near(myPos.x, myPos.y, range, SNear) do
		local slot = SNear[i]
		local k, r = kind[slot], ref[slot]
		if k == 1 then
			local o = r
			-- No spawn camping: a unit still at home is fair game only while it fights (has a visible target).
			if o ~= self and o.Alive and o.Activated and o.Pos and PB.BasesHostile(o.Base, myBase) and not o.InSafe
				and not (safe and o.AtHome and not (o.Target and o.Target.Visible)) then
				local d = o.Pos:DistToSqr(myPos)
				if d < range2 then AddCand(o, nil, nil, d, o.Power) end
			end
		elseif k == 2 then
			local n, sq = r, aux[slot]
			-- Soldiers by their grid position (at most a grid period old; no engine call per soldier). Soldiers inside
			-- their spawn protection are immune: shooting them only wastes ammo.
			if (riflemen or n.PB_AT) and PB.BasesHostile(sq.Base, myBase) then
				local dx, dy, dz = grid.X[slot] - myPos.x, grid.Y[slot] - myPos.y, grid.Z[slot] - myPos.z
				local d = dx * dx + dy * dy + dz * dz
				if d < range2 then
					SPos:SetUnpacked(grid.X[slot], grid.Y[slot], grid.Z[slot])
					if not (safe and (PB.SoldierShielded(n, sq.Base, SPos) or (not n.Enemy and PB.InSafeZone(sq.Base, SPos)))) and IsValid(n) then
						AddCand(nil, n, nil, d, 0.2) -- a soldier at home is a target only while it fights (no spawn camping)
					end
				end
			end
		else
			local p = r
			if IsValid(p) and p:Alive() and p:GetMoveType() ~= MOVETYPE_NOCLIP and TargetHostile(self, p) and not PB.InAnySafeZone(p:GetPos()) then
				local d = p:GetPos():DistToSqr(myPos)
				if d < range2 then
					local veh = p:GetVehicle()
					AddCand(nil, nil, p, d, IsValid(veh) and 1.2 or 0.4)
				end
			end
		end
	end
	-- Armed player contraptions (sv_infantry_targets.lua). One a hostile player sits in is already their candidate.
	local inf = PB.Infantry
	if inf and inf.PlayerTargets then
		for _, t in ipairs(inf.PlayerTargets(now)) do
			local e = t.Ent
			if t.Armed and IsValid(e) and not (t.Manned and TargetHostile(self, t.Ply)) and inf.ConHostileTo(t, myBase) then
				local p = e:GetPos()
				local d = p:DistToSqr(myPos)
				if d < range2 and not PB.InAnySafeZone(p) then AddCand(nil, nil, nil, d, t.Role == "MBT" and 1.5 or 1, t.Con, e) end
			end
		end
	end
	local cands = SCands
	table.sort(cands, ByD)

	local cur = self.Target
	local best, bestScore = nil, 0
	local pinning = PB.Infantry and PB.Infantry.Pinning
	-- Score = Pre * (visible and 3 or 0.25), where Pre (power over distance, current target, attacker, pinning our
	-- infantry, on our objective) is known before the line-of-sight trace. Candidates are checked in descending Pre and
	-- the search stops once the best score so far reaches 3 * Pre of the next: no later candidate could win even if
	-- visible. Same choice as scoring all of them (ties aside), with fewer traces and aim-point calls.
	local zone = self.Order and self.Order.Zone
	local zPos, zr2
	if zone and IsValid(zone) then
		local zr = zone:GetRadius() * 1.5
		zPos, zr2 = zone:GetPos(), zr * zr
	end
	local nc = math_min(#cands, 6)
	for i = 1, nc do
		local c = cands[i]
		local pre = (0.5 + c.Power) / (1 + math_sqrt(c.D) / 2500)
		if cur and SameTarget(c, cur) then pre = pre * 1.4 end
		if pinning and pinning(myBase, c.Unit or c.Npc or c.Ply, now) then pre = pre * 2 end -- it is fighting our infantry
		pre = pre * Units.TollMult(self, c, now) -- it has been killing our side
		if zPos then
			local tp = c.Unit and c.Unit.Pos or (c.Npc or c.Ply or c.Ent):GetPos()
			if tp:DistToSqr(zPos) < zr2 then pre = pre * 1.5 end
		end
		c.Pre = pre
	end
	for i = 2, nc do -- insertion sort of the (at most 6) examined candidates by Pre, highest first
		local c, j = cands[i], i - 1
		while j >= 1 and cands[j].Pre < c.Pre do cands[j + 1] = cands[j] j = j - 1 end
		cands[j + 1] = c
	end
	for i = 1, nc do
		local c = cands[i]
		if bestScore >= c.Pre * 3 then break end
		local point = AimPointFor(self, c)
		local vis = self:CanSee(point, IsTarget, c)
		local score = c.Pre * (vis and 3 or 0.25)
		if not (cur and SameTarget(c, cur)) and not Units.MayAcquire(self, c, vis) then score = 0 end
		if score > bestScore then
			best, bestScore = c, score
			best.Visible, best.Point = vis, point
		end
	end

	if best then
		local same = cur and SameTarget(best, cur)
		if same then
			Units.Refresh(cur, best, now)
			if not cur.Visible and Units.Lost(cur) then self.Target = nil end -- unseen and moved off where the guns aim
		else
			-- A new target: its own record (the candidate is a pooled one, reused by the next Sense).
			if not cur and best.Visible and PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 1) end -- "contact" on our radio
			self.Target = { Unit = best.Unit, Npc = best.Npc, Ply = best.Ply, Con = best.Con, Ent = best.Ent, D = best.D, Power = best.Power, Visible = best.Visible,
				Point = best.Point, Acquired = now, LastSeen = best.Visible and now or 0 }
		end
	elseif cur then
		self.Target = nil -- no longer a candidate: out of reach, in a safe zone, or no longer hostile
	end

	-- Drop dead / invalid targets.
	local t = self.Target
	if t and ((t.Unit and not t.Unit.Alive) or (t.Ply and (not IsValid(t.Ply) or not t.Ply:Alive()))
		or (t.Npc and (not IsValid(t.Npc) or t.Npc:Health() <= 0)) or (t.Con and not IsValid(t.Ent))) then self.Target = nil end
	-- A player who stopped being hostile (aggro expired) is no longer a target.
	if self.Target and self.Target.Ply and not TargetHostile(self, self.Target.Ply) then self.Target = nil end
	-- A contraption out of ammo is scrap metal, not a threat: dropped once its crates run dry (rechecked every 2 s).
	t = self.Target
	if t and t.Con and now >= (t.ArmedAt or 0) then
		t.ArmedAt = now + 2
		if not (PB.Infantry.ConArmed(t.Con) or t.Ply and TargetHostile(self, t.Ply)) then self.Target = nil end
	end
	-- A fire mission (PB.Strike.Call): with no live target of its own the vehicle shells the marked point; its guns fire
	-- only where the muzzle sees it (UpdateFire's line and splash vetoes), and a real enemy always comes first.
	local m = self.Mission
	if m then
		if now >= m.Until then
			self.Mission = nil
			if self.Target and self.Target.Mission then self.Target = nil end
		elseif not self.Target then
			self.Target = { Mission = true, Point = m.Point, Visible = true, Acquired = now, LastSeen = now, Power = 0, D = self.Pos and self.Pos:Distance(m.Point) or 0 }
		end
	end
end

-- Ballistics: lead, drop and own-motion compensation (skipped where the AIO's FCS already does it).
function Unit:ComputeAim(now)
	local tgt = self.Target
	local muzzle = self:Muzzle()

	if not tgt then
		self.AimValid = false
		local tp = Units.ThreatAt(self)
		local w = not tp and self:WatchPoint(now)
		if w then return w end
		local rest = self.RestAimV
		if not rest then rest = Vector() self.RestAimV = rest end -- one Vector per unit, rewritten each call
		if tp then rest:SetUnpacked(tp.x, tp.y, tp.z + 60) return rest end
		local p, f = self.Pos, self.Baseplate:GetForward()
		rest:SetUnpacked(p.x + f.x * 3000, p.y + f.y * 3000, p.z + f.z * 3000 + 60)
		return rest
	end

	local point = tgt.Point or AimPointFor(self, tgt)
	if tgt.Unit then
		point = (tgt.Unit.Activated and tgt.Visible) and AimPointFor(self, tgt) or point
	elseif (IsValid(tgt.Ply) or IsValid(tgt.Npc) or IsValid(tgt.Ent)) and tgt.Visible then
		point = AimPointFor(self, tgt)
	end

	local tVel = not tgt.Visible and vector_origin or tgt.Unit and tgt.Unit.Vel or (IsValid(tgt.Npc) and tgt.Npc:GetVelocity()) or (IsValid(tgt.Ent) and tgt.Ent:GetVelocity()) or (IsValid(tgt.Ply) and (IsValid(tgt.Ply:GetVehicle()) and tgt.Ply:GetVehicle():GetVelocity() or tgt.Ply:GetVelocity())) or vector_origin
	local myVel = self.Vel or vector_origin
	local mv = self.MuzzleVel
	local lead = self.Diff.Lead

	-- Lead, own-motion and drop in plain numbers (this ran ~15 Vector temporaries a call at 10 Hz per engaged vehicle).
	local mx, my, mz = muzzle.x, muzzle.y, muzzle.z
	local px, py, pz = point.x, point.y, point.z
	local tx, ty, tz = tVel.x, tVel.y, tVel.z
	local vx, vy, vz = myVel.x, myVel.y, myVel.z
	local own = not self.UsesFCS
	local dx, dy, dz = px - mx, py - my, pz - mz
	local t = math_sqrt(dx * dx + dy * dy + dz * dz) / mv
	local qx, qy, qz = px, py, pz
	for _ = 1, 2 do
		local k = t * lead
		qx, qy, qz = px + tx * k, py + ty * k, pz + tz * k
		if own then qx, qy, qz = qx - vx * t, qy - vy * t, qz - vz * t end
		dx, dy, dz = qx - mx, qy - my, qz - mz
		t = math_sqrt(dx * dx + dy * dy + dz * dz) / mv
	end
	if own then
		local g = ACF and ACF.Gravity and -ACF.Gravity.z or 600
		qz = qz + 0.5 * g * t * t * (1 + t * 0.12) -- small drag allowance
	end

	-- Human-like dispersion that shrinks as the crew settles on the target (a uniform draw in the unit cube, as VectorRand).
	local o, ot = self.AimOffset, self.AimOffsetTarget
	if now >= self.NextAimRoll then
		self.NextAimRoll = now + 1.2
		local settle = now - (tgt.Acquired or now)
		local errDeg = self.Diff.AimError * (0.35 + 0.65 * math_exp(-settle / self.Diff.Settle))
		local ex, ey, ez = qx - mx, qy - my, qz - mz
		local r = math.tan(math_rad(errDeg)) * math_sqrt(ex * ex + ey * ey + ez * ez)
		local ez2 = (math_random() * 2 - 1) * r
		if Units.AimRadius(tgt) < 70 then ez2 = -math_abs(ez2) * 0.5 end -- against a soldier a miss falls short, at his feet
		ot:SetUnpacked((math_random() * 2 - 1) * r, (math_random() * 2 - 1) * r, ez2)
	end
	o:SetUnpacked(o.x + (ot.x - o.x) * 0.25, o.y + (ot.y - o.y) * 0.25, o.z + (ot.z - o.z) * 0.25)

	self.AimValid = tgt.Visible
	local ap = self.AimPointV
	if not ap then ap = Vector() self.AimPointV = ap end -- one Vector per unit, rewritten each call
	ap:SetUnpacked(qx + o.x, qy + o.y, qz + o.z)
	self.AimPoint = ap
	return ap
end

-- Watching: with no target of its own, a vehicle lays its turret on the nearest enemy vehicle or squad its side saw in
-- the last WATCH_FRESH s within engage range (the general's contact memory, sv_intel.lua), so it faces where the enemy is
-- known to be before it appears. AI contacts only: players are known to generals exactly, and a turret tracking a player
-- through a wall would be a cheat. Refreshed every WATCH_DT s; nil when there is nothing to watch.
local WATCH_FRESH, WATCH_DT = 30, 2
function Unit:WatchPoint(now)
	if now < (self.WatchAt or 0) then return self.Watch end
	self.WatchAt = now + WATCH_DT
	self.Watch = nil
	local intel = PB.Intel and PB.Intel.For and IsValid(self.Base) and PB.Intel.For(self.Base)
	if not (intel and intel.Mem and self.Pos) then return nil end
	local r = PB.CV.EngageRange:GetFloat()
	local best, bestD = nil, r * r
	local px, py = self.Pos.x, self.Pos.y
	for _, e in pairs(intel.Mem) do
		if not e.Player and now - (e.Seen or -99) < WATCH_FRESH then
			local dx, dy = e.x - px, e.y - py
			local d = dx * dx + dy * dy
			if d < bestD then best, bestD = e, d end
		end
	end
	if not best then return nil end
	local w = self.WatchV
	if not w then w = Vector() self.WatchV = w end
	w:SetUnpacked(best.x, best.y, (best.z or self.Pos.z) + 60)
	self.Watch = w
	return w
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
	local o = self.Order
	if not (o and ADVANCE[o.Type] and o.Pos and not self.Arrived and not self.InHold and self.Pos) then
		self.Overwatch, self.BoundHalt, self.BoundFd, self.Closing, self.PlatFriends, self.PlatD, self.PlatPrevD = false, false, nil, false, 0, nil, nil
		return false
	end
	if now >= (self.BoundAt or 0) then
		self.BoundAt = now + 1
		local goal = o.Pos
		local myD = self.Pos:Distance(goal)
		self.PlatPrevD, self.PlatD = self.PlatD, myD
		local friends, fd, rd = 0, math.huge, nil
		for _, f in ipairs(Units.List) do
			if f ~= self and f.Alive and f.Pos and f.Base == self.Base and f.Order and f.Order.Zone == o.Zone and f.Pos:DistToSqr(self.Pos) < BOUND_NEAR2 then
				friends = friends + 1
				local d = f.Pos:Distance(goal)
				if d < fd then fd = d end
				if f.PlatPrevD and f.PlatD and f.PlatPrevD - f.PlatD >= BOUND_CLOSE and (not rd or d > rd) then rd = d end
			end
		end
		local contact = (self.Target and self.Target.Visible) or Units.Threatened(self, now) or self.Watch ~= nil
		local lead, closing = fd - myD, self.BoundFd ~= nil and self.BoundFd - fd >= BOUND_CLOSE
		self.PlatFriends, self.BoundFriends, self.BoundFd = friends, contact and friends or 0, friends > 0 and fd or nil
		self.BoundHalt = contact and closing and lead >= (self.BoundHalt and 0 or BOUND_LEN)
		self.Closing = not contact and rd ~= nil and rd - myD > (self.Closing and COLUMN_LEN * 0.6 or COLUMN_LEN)
	end
	self.Overwatch = self.BoundHalt == true
	return self.Overwatch
end

-- Tactic label (the HUD's pb_hud_tactics mode and the debugging view of the Phase 4 tactics): what this vehicle is
-- doing right now, most specific first. An index into PB.Tactics; reads state only, no traces.
local TASK_TACTIC = { assault = "assault", stage = "staging", pressure = "pressure", defend = "defending", reserve = "reserve", evade = "evading", support = "fire support", scout = "scouting" }
local STUCK_WHY = { flipped = true, nopath = true, blocked_unit = true, blocked_world = true, nodrive = true, stuck_driving = true }
function Unit:Tactic(now)
	local t = PB.TacticIdx
	local o = self.Order
	if self.Target and self.Target.Visible then return t["engaging"] end
	if o and o.Relocated and not self.Arrived then return t["breaking contact"] end
	if self.Overwatch then return t["overwatch"] end
	if (self.BoundFriends or 0) > 0 and now - (self.BoundAt or -99) < 2 then return t["bounding"] end
	if self.PathWhy == "hulldown" and not self.Arrived then return t["to hull-down"] end
	if self.InHold and self.HullDownSpot then return t["hull-down"] end
	if STUCK_WHY[self.Why] then return t["stuck"] end
	if (self.PlatFriends or 0) > 0 and not self.InHold and not self.Arrived and now - (self.BoundAt or -99) < 2 then return t["column"] end
	local task = o and TASK_TACTIC[o.Task]
	if task then return t[task] end
	if self.InHold or self.Arrived then return t["holding"] end
	if self.Moving then return t["moving"] end
	return 0
end

--- Is gun G pointing at Aim within its tolerance? From is where the line to Aim starts (the cached muzzle for the main
--- gun: it lies on the gun's own axis, so the direction is the same; other guns use their position). In numbers: the only
--- engine objects are the gun's forward (and position when no From is given).
--- Radius is how far off the aim point a shot may pass and still hit (Units.AimRadius); minDeg is the gun's own floor.
local function Aligned(g, minDeg, aim, dist, from, radius)
	if not IsValid(g) then return false end
	local p = from or g:GetPos()
	local dx, dy, dz = aim.x - p.x, aim.y - p.y, aim.z - p.z
	local l = math_sqrt(dx * dx + dy * dy + dz * dz)
	if l < 1e-6 then return true end
	local f = g:GetForward()
	radius = radius or 70
	local tol = math_deg(math.atan(radius / math_max(dist, 1)))
	if radius >= 70 then tol = math_max(minDeg, tol) end -- a soldier-sized target is not given the gun's floor
	return (f.x * dx + f.y * dy + f.z * dz) / l > math_cos(math_rad(tol))
end

Units.Aligned = Aligned -- tests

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
function Unit:FriendNear(point, tgt)
	local grid = PB.Grid
	grid.Build(CurTime())
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	for i = 1, grid.Near(point.x, point.y, 350, FNear) do -- 350 = FF_SPLASH: only entries that can be that close
		local slot = FNear[i]
		local k, r = kind[slot], ref[slot]
		if k == 1 then
			local o = r
			if o ~= self and o.Alive and o ~= tgt.Unit and o.Pos and not PB.BasesHostile(o.Base, self.Base)
				and o.Pos:DistToSqr(point) < FF_SPLASH_SQR then return true end
		elseif k == 2 then
			local n = r
			if n ~= tgt.Npc and IsValid(n) and not PB.BasesHostile(aux[slot].Base, self.Base) and n:GetPos():DistToSqr(point) < FF_SPLASH_SQR then return true end
		end
	end
	return false
end

--- Peeking: a holding vehicle whose muzzle is blocked by cover its eye sees past creeps forward (PeekFrom: where the
--- creep began) until the gun clears. A creep of one hull length (Footprint) that did not clear it ends the peek, and no
--- new peek starts within a hull length of that spot (PeekFailed); a clear line or no target ends it at once.
function Unit:PeekStep(blocked)
	local p, from = self.Pos, self.PeekFrom
	if not (blocked and self.InHold and p) then self.PeekFrom = nil return end
	local r2 = (self.Footprint or 150) ^ 2
	if from then
		if p:DistToSqr(from) > r2 then self.PeekFailed, self.PeekFrom = from, nil end
		return
	end
	local failed = self.PeekFailed
	if not (failed and p:DistToSqr(failed) < r2) then self.PeekFrom = Vector(p.x, p.y, p.z) end
end

function Unit:UpdateFire(now)
	local tgt = self.Target
	local can = tgt and tgt.Visible and self.AimValid and not (self.InSafe and PB.CV.SafeZone:GetBool())
		and now - (tgt.Acquired or now) >= self.Diff.Reaction

	-- Friendly-fire veto: the last LOS trace hit a non-hostile PB vehicle, soldier or player.
	local shield, blocked = false, false
	if can then
		TrData.start = self:Muzzle()
		TrData.endpos = self.AimPoint
		TrData.filter = self.T.Filter
		util_TraceLine(TrData)
		local hit = TrOut.Entity
		-- The eye can see over or around cover the muzzle cannot: a world hit well short of the aim point wastes the shot.
		if TrOut.HitWorld and TrOut.Fraction < 0.92 then
			can = false
			self.MuzzleBlocked = (self.MuzzleBlocked or 0) + 1
			blocked = true
		end
		if IsValid(hit) and not (hit.PB_Unit and hit.PB_Unit == tgt.Unit) and hit ~= tgt.Npc and hit ~= tgt.Ply and PB.Friendly(hit, self.Base) then
			can = false
			shield = hit:IsPlayer()
		end
		-- Splash veto: the line can be clear while an ally stands next to the target (escorts, a brawl at a zone); HE
		-- and near misses kill them. Only on frames we would fire; a few vehicles and squads to scan.
		if can and self.AimPoint and self:FriendNear(self.AimPoint, tgt) then
			can = false
			self.FFHeld = (self.FFHeld or 0) + 1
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
		fire1 = GunMayHit(self.Gun1, tgt) and Aligned(self.Gun1, 0.6, aim, dist, self:Muzzle(), Units.AimRadius(tgt))
		fire2 = GunMayHit(self.Gun2, tgt) and Aligned(self.Gun2, 3, aim, dist) and (dist < 4500 or tgt.Ply ~= nil or tgt.Npc ~= nil)
		if Aligned(self.Gun3, 5, aim, dist) and now >= self.NextMissile and (tgt.Power or 0) >= 1 then
			fire3 = true
			self.NextMissile = now + 5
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

	self:Act("Fire1", fire1)
	self:Act("Fire2", fire2)
	self:Act("Fire3", fire3)
	self:Act("FireSmoke", now < self.SmokeUntil)

	-- Turret computers need a lase to compute superelevation.
	if can and IsValid(PB.ACFLink(self.T, "TurretComputer")) and IsValid(self.Gun1) and now >= self.NextLase then
		self.NextLase = now + 1.5
		self.T.HitPos = self.AimPoint
		self.Ctrl:LaseTarget(self.T)
	end
end
