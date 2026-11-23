-- Stalls: Unit methods (Units.Meta, sv_unit.lua) for a vehicle that is not getting anywhere: why it is not moving
-- (Classify), the drive self-test and drivetrain check, the unstick ladder (nudge, flip, recycle), water and ammo.
-- Loaded right after sv_unit.lua.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_abs, math_random, math_NormalizeAngle = math.abs, math.random, math.NormalizeAngle
local util_TraceLine = util.TraceLine
local Units = PB.Units
local Unit = Units.Meta
local KMH, DRIVE_TEST = Units.K.KMH, Units.K.DRIVE_TEST
local UP = Vector(0, 0, 1)

--- Why is this unit (not) moving? One word, cheap and pure (only sets self.Why), recorded in every probe sample and in
--- the stall log. Deliberate
--- causes: hold, hulldown, halt, arrived, yield, recover, noorder. Faults: flipped, nopath, blocked_unit, blocked_world, nodrive, stuck_driving.
function Unit:Classify(now)
	local w
	if self.Baseplate:GetUp().z < 0.25 then w = "flipped"
	elseif self.TestUntil then w = "selftest"
	elseif not self.Order then w = "noorder"
	elseif self.InHold then w = self.HullDownSpot and "hulldown" or "hold"
	elseif self.Arrived then w = "arrived"
	elseif now < self.HaltUntil then w = "halt"
	elseif self.Overwatch then w = "overwatch"
	elseif now < self.YieldUntil then w = "yield"
	elseif now < self.RecoverUntil then w = "recover"
	elseif self.Moving then w = "moving"
	elseif self.PathPending then w = "pathwait"
	elseif not self.WantsMove then w = "idle"
	elseif self.PathFallback and self.StuckTotal > 0 then w = "nopath"
	elseif self.BlockT and now - self.BlockT < 2 then w = self.BlockKind == "unit" and "blocked_unit" or "blocked_world"
	elseif not self:DriveOk() then w = "nodrive"
	else w = "stuck_driving" end -- drivetrain fine, nothing ahead, still not moving: wedged or high-centred
	self.Why = w
end

--- A vehicle with no powered ground drive at all (helicopter listed as ground, missing wheels or gearbox) that has never
--- moved is not worth keeping: refund it and bench its dupe at once instead of letting it sit as a dead unit. Reads the
--- cause Classify set. Returns true when the unit was recycled (the caller must stop working on it this tick).
function Unit:RecycleIfNoDrive(now)
	local w = self.Why
	if w == "nodrive" and not self.EverMoved and not self.Stalled then
		self.NoDriveT = self.NoDriveT or now
		if now - self.NoDriveT > 8 and self.T and not next(self.T.Wheels or {}) then
			self.Stalled = true
			PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
			local e = self.Entry
			PB.Vehicles.DriveReport(e, 0, "nodrive:" .. self.Id)
			MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=nodrive no powered wheels or tracks; reported against its drive on this map", self.Id, e and e.Name or "?"))
			self:Recycle()
			return true
		end
	elseif w ~= "nodrive" then
		self.NoDriveT = nil
	end
	return false
end

--- Drive self-test right after activation (task mobility-2). Under throttle and a turn the vehicle must move 50 u or turn
--- 20 degrees within DRIVE_TEST s. If not: release the parking brake and re-engage gear 1, then try the other steering mode
--- (car / tank); a dupe still without motion is refunded in full and reported to PB.Vehicles.Drive, so after a second such
--- failure its commander stops buying it on this map. Returns true when the unit was removed.
function Unit:SelfTest(now)
	local dx, dy = self.Pos.x - self.TestPos.x, self.Pos.y - self.TestPos.y
	local turned = math_abs(math_NormalizeAngle(self.Baseplate:GetAngles().y - self.TestYaw))
	if dx * dx + dy * dy > 50 * 50 or turned > 20 then
		self.TestUntil = nil
		PB.Vehicles.DriveReport(self.Entry, 1, "unit:" .. self.Id)
		return false
	end
	if now < self.TestUntil then return false end
	local t, c = self.T, self.Ctrl
	self.TestStage = self.TestStage + 1
	if self.TestStage == 1 then
		if c.SetWireParkingBrake then c:SetWireParkingBrake(t, false) end
		self:SetEngines(true)
		self:EngageGear1()
	elseif self.TestStage == 2 then
		c:SetForceCarSteering(not c:GetForceCarSteering())
		self.CanNeutral = t.CanNeutral and not (t.CanSteer or c:GetForceCarSteering())
	else
		self.TestUntil, self.Stalled = nil, true
		PB.Vehicles.DriveReport(self.Entry, 0, "unit:" .. self.Id)
		MsgN(string.format("[PB-stall] BENCH unit %d %s why=selftest no motion under throttle after brake release and both steering modes; refunded (not a stall recycle)",
			self.Id, self.Entry and self.Entry.Name or "?"))
		if IsValid(self.Base) then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
		self:Despawn(0)
		return true
	end
	self.TestPos, self.TestYaw, self.TestUntil = self.Pos, self.Baseplate:GetAngles().y, now + DRIVE_TEST
	return false
end

local NO_PARTS = {}
--- Switches every engine on or off (T: the controller table, default self.T).
function Unit:SetEngines(on, t)
	for e in pairs((t or self.T or NO_PARTS).Engines or NO_PARTS) do if IsValid(e) then e:TriggerInput("Active", on) end end
end

--- Puts the gearbox and its end and intermediate boxes in first gear.
function Unit:EngageGear1()
	local t = self.T or NO_PARTS
	local gb = PB.ACFLink(t, "Gearbox")
	if IsValid(gb) then gb:TriggerInput("Gear", 1) end
	for e in pairs(t.GearboxEnds or NO_PARTS) do if IsValid(e) then e:TriggerInput("Gear", 1) end end
	for e in pairs(t.GearboxIntermediates or NO_PARTS) do if IsValid(e) then e:TriggerInput("Gear", 1) end end
end

--- Does the drivetrain look able to move the vehicle (gearbox, powered wheels, an engine that is on)?
function Unit:DriveOk()
	local t = self.T
	if not t or not IsValid(PB.ACFLink(t, "Gearbox")) or not next(t.Wheels or {}) then return false end
	for engineValue in pairs(t.Engines or {}) do
		if IsValid(engineValue) and engineValue.Active ~= false then return true end
	end
	return false
end

--- Why DriveOk says no, for the stall log: the missing link, or each engine's state (ACF will not start an engine its
--- legality check disabled: Entity.Disabled = { Reason, Message }).
--- Tanks linked to an ACF engine that can feed it now: ACF burns only from these (tanks sharing the engine's parent)
--- and switches an engine with none off again on its next think.
--- ACF leaves a part shot to zero health in place, destroyed (ACF.IsDestroyed): it does nothing until repaired.
local function Wrecked(e)
	local a = e.ACF
	return a ~= nil and a.Health ~= nil and a.Health <= 0
end

local function LinkedFuel(e)
	local n = 0
	for t in pairs(e.FuelTanks or {}) do
		if IsValid(t) and (t.CanConsume and t.CanConsume(t) or not t.CanConsume and t.Active and (t.Amount or 0) > 0 and not Wrecked(t)) then n = n + 1 end
	end
	return n
end

--- Links ACF's engine and gearbox clocks broke (stretched or bent too far), which ACF lists on the source for 60 s:
--- "" or "; broken links: source->target reason N s ago, ..." (at most 3).
local function BrokenLinks(ents)
	local out, n = {}, 0
	for _, e in ipairs(ents or {}) do
		local b = IsValid(e) and e.ACF_BrokenLinks
		for target, entry in pairs(b or {}) do
			n = n + 1
			if n <= 3 then
				out[n] = string.format("%s->%s %s %d s ago", e:GetClass(), IsValid(target) and target:GetClass() or "?",
					tostring(entry.Reason), math.floor(CurTime() - (entry.Stamp or CurTime())))
			end
		end
	end
	if n == 0 then return "" end
	return "; broken links: " .. table.concat(out, ", ") .. (n > 3 and string.format(" (+%d)", n - 3) or "")
end

function Unit:DriveWhy()
	local t = self.T
	if not t then return "no drivetrain" end
	if not IsValid(PB.ACFLink(t, "Gearbox")) then return "no gearbox link" .. BrokenLinks(self.Ents) end
	if not next(t.Wheels or {}) then return "no wheels" .. BrokenLinks(self.Ents) end
	local states = {}
	for e in pairs(t.Engines or {}) do
		if IsValid(e) then
			local d = e.Disabled
			states[#states + 1] = d and ("disabled: " .. tostring(d.Reason)) or Wrecked(e) and "destroyed" or (e.Active == false and "off" or "on")
		end
	end
	if #states == 0 then return "no engine" end
	local out = "engines " .. table.concat(states, ", ")
	if not out:find("off", 1, true) then return out end
	-- ACF stops an engine that finds no usable fuel tank (operational, switched on, not empty).
	local n, fuel, on, why, linked, wrecked = 0, 0, 0, nil, 0, 0
	for e in pairs(t.Engines) do
		if IsValid(e) and e.Active == false then linked = linked + LinkedFuel(e) end
	end
	for _, e in ipairs(self.Ents or {}) do
		if IsValid(e) and e:GetClass() == "acf_fueltank" then
			n, fuel = n + 1, fuel + (e.Amount or 0)
			if e.Active then on = on + 1 end
			if Wrecked(e) then wrecked = wrecked + 1 end
			why = why or e.Disabled and e.Disabled.Reason
		end
	end
	return string.format("%s; fuel tanks %d, fuel %d, on %d%s, linked %d%s", out, n, math.floor(fuel), on, why and (", disabled: " .. tostring(why)) or "", linked,
		wrecked > 0 and (", destroyed " .. wrecked) or "")
end

--- What the drivetrain is doing while the unit wants to move and does not: main gearbox gear, the fastest engine's rpm
--- and throttle, gearbox brakes (left/right), wheels the controller latched (welded to the plate as a parking lock) of all.
function Unit:DriveState()
	local t = self.T
	if not t then return "no drivetrain" end
	local gb = PB.ACFLink(t, "Gearbox")
	local rpm, thr = 0, 0
	for e in pairs(t.Engines or {}) do
		if IsValid(e) and (e.FlyRPM or 0) >= rpm then rpm, thr = e.FlyRPM or 0, e.Throttle or 0 end
	end
	local wheels, latched = 0, 0
	for w in pairs(t.Wheels or {}) do
		wheels = wheels + 1
		if IsValid((t.ControllerWelds or {})[w]) then latched = latched + 1 end
	end
	return string.format("gear %s, rpm %d, throttle %.2f, brakes %d/%d, latched %d/%d", tostring(IsValid(gb) and gb.Gear or "-"),
		math.floor(rpm), thr, IsValid(gb) and gb.LBrake or 0, IsValid(gb) and gb.RBrake or 0, latched, wheels)
end

--- An awake unit that cannot drive because an engine is merely off (not disabled by ACF) switches its engines on again,
--- at most every ENGINE_RETRY s: a wake from dormancy sometimes left them off with fuel to spare (Units.EngineRestarts).
local ENGINE_RETRY = 2
function Unit:RestartEngines(now)
	if self.Dormant or self.Why ~= "nodrive" or now < (self.EngineRetryAt or 0) then return end
	local off = false
	local fuel = ACF and ACF.Mobility and ACF.Mobility.Fuel
	for e in pairs((self.T or NO_PARTS).Engines or NO_PARTS) do
		if IsValid(e) and e.Active == false and not e.Disabled and not Wrecked(e) then
			-- Re-pair it with the tanks on its parent, as ACF does when it is parented; still starved, ACF would stop it again.
			if fuel and fuel.Join and LinkedFuel(e) == 0 then fuel.Join(e) end
			if not (fuel and ACF.RequireFuel and LinkedFuel(e) == 0) then off = true end
		end
	end
	if not off then return end
	self.EngineRetryAt = now + ENGINE_RETRY
	self:SetEngines(true)
	Units.EngineRestarts = (Units.EngineRestarts or 0) + 1
end

local ObsData = { mask = MASK_SOLID_BRUSHONLY }
--- True when no living player is within 2500 u with a clear line to the vehicle (so a nudge cannot be seen).
function Unit:Unobserved()
	local pos = self.Pos + UP * 40
	for _, p in ipairs(player.GetAll()) do
		if p:Alive() and p:GetPos():DistToSqr(pos) < 2500 * 2500 then
			ObsData.start, ObsData.endpos = p:EyePos(), pos
			if util_TraceLine(ObsData).Fraction > 0.98 then return false end
		end
	end
	return true
end

--- Small physical help for a wedged or upside-down vehicle (callers check Unobserved first): an upward impulse, or a lift of
--- the lower flank to roll it back onto its tracks. Bounded: the ladder uses it a handful of times per unit.
function Unit:Nudge(upright)
	local bp = self.Baseplate
	local phys = IsValid(bp) and bp:GetPhysicsObject()
	if not phys or not IsValid(phys) then return end
	-- Only the baseplate simulates (parented parts add no physics mass), so an impulse sized by the whole contraption's
	-- mass launched it at 160 x (total / baseplate mass) u/s: bigcity 300 s run m3 saw 4 units hurled 2300-2900 u up
	-- and removed. Sized by what actually moves, capped: at most ~250 u/s.
	local total = math.min(self.InitialMass or phys:GetMass(), phys:GetMass() * 1.6)
	phys:Wake()
	if upright then
		local right = bp:GetRight()
		local sign = right.z > 0.1 and -1 or (right.z < -0.1 and 1 or ((self.Nudges or 0) % 2 == 0 and 1 or -1))
		phys:ApplyForceOffset(UP * total * 300, bp:GetPos() + right * sign * 120)
	else
		phys:ApplyForceCenter(UP * total * 160 + bp:GetForward() * total * 60)
	end
end

local ROLLBACK_MAX, ROLLBACK_SPEED, ROLLBACK_COAST = 12, 110, 1.2 -- per vehicle life; u/s backwards; s of coasting
--- A vehicle with no reverse gear nosed into a wall cannot leave it under power: a short roll back (one impulse sized by
--- what simulates, as in Unit:Nudge), coasting on full lock so the nose swings away. Bounded per life.
function Unit:RollBack(now)
	local bp = self.Baseplate
	local phys = IsValid(bp) and bp:GetPhysicsObject()
	if not phys or not IsValid(phys) then return end
	self.RollBacks = (self.RollBacks or 0) + 1
	local total = math.min(self.InitialMass or phys:GetMass(), phys:GetMass() * 1.6)
	phys:Wake()
	phys:ApplyForceCenter(bp:GetForward() * (-total * ROLLBACK_SPEED) + UP * total * 15)
	self.CoastUntil = now + ROLLBACK_COAST
end

local function StallLog(u, rung)
	local w = tostring(u.Why)
	Units.StallWhy[w] = (Units.StallWhy[w] or 0) + 1
	local now = CurTime()
	if now - Units.StallLogT0 > 3600 then Units.StallLogs, Units.StallLogT0 = 0, now end -- 300 lines per rolling hour
	Units.StallLogs = Units.StallLogs + 1
	if Units.StallLogs > 300 or u.StuckTotal > 8 then return end -- bounded: a bad map must not flood the console
	local p = u.Pos
	MsgN(string.format("[PB-stall] unit %d %s #%d rung %d why=%s route=%s path=%s speed=%.1f up=%.2f blocker=%s at %d,%d,%d",
		u.Id, u.Entry.Name or "?", u.StuckTotal, rung, tostring(u.Why), tostring(u.RouteKey), tostring(u.PathWhy), u.Vel:Length() * KMH,
		u.Baseplate:GetUp().z, u.Blocker and u.Blocker.Entry and u.Blocker.Entry.Name or "-", p.x, p.y, p.z))
	if u.Why == "nodrive" then MsgN("[PB-stall]   drive: " .. u:DriveWhy()) end
	if u.Why == "stuck_driving" then MsgN("[PB-stall]   drivestate: " .. u:DriveState()) end
	if u.Why == "blocked_world" and u.BlockHit then -- what the world probe hit (the geometry behind a recurring choke)
		local e, h = u.BlockEnt, u.BlockHit
		MsgN(string.format("[PB-stall]   hit %s %s at %d,%d,%d nz=%.2f", IsValid(e) and e:GetClass() or "world", IsValid(e) and tostring(e:GetModel()) or "-", h.x, h.y, h.z, u.BlockNz or 0))
	end
end

local NOT_A_WEDGE = { water = true, blocked_unit = true }

--- The unstick ladder, one rung per stuck event (2.5 s of wanting to move without moving); it resets after 700 u of progress.
---  1 reverse and turn away   2 remember the spot as bad, give this route up and try another mode   3 a hop if unobserved
---  4 pick a different goal point and start again. The liveness watchdog in Slow stays the last resort.
--- Why: the cause when the caller knows it ("water"); otherwise Classify names it. A water escape used to be relabelled
--- by Classify as "moving" (the vehicle is still driving), which hid 54 water escapes in the live stall log.
function Unit:Unstick(now, why)
	self.StuckCount, self.StuckTotal = self.StuckCount + 1, self.StuckTotal + 1
	self.LastStuckT = now
	if PB.VNav and PB.VNav.Ready then PB.VNav.Wedged(self.Pos, self.Baseplate:GetForward()) end
	self.StuckAnchor = self.StuckAnchor or self.Pos
	self.RouteStuck = true
	local n = self.StuckCount
	if why then self.Why = why else self:Classify(now) end
	-- Third rung (the hop) with no progress since the first stall: a poor mover here. Once per vehicle life, a low mark
	-- (0.1): with the 0.6 prior and a passed spawn test, five stalled vehicles bring the dupe under the roster's 0.35
	-- (0.33) while one stall among good drives does not (0.78) (live: AA15 made 35% of all throttle-without-motion
	-- stalls, passed its spawn drive test and kept being bought).
	if n == 3 and self.Why ~= "water" and not self.DriveNoted and PB.Vehicles and PB.Vehicles.DriveReport then -- water is a routing fault, not the dupe's
		self.DriveNoted = true
		PB.Vehicles.DriveReport(self.Entry, 0.1, "stalls:" .. tostring(self.Id))
	end
	StallLog(self, n)

	-- Remember where this width wedged (Units.Choke), whatever Classify named the stall: hung on a lip or its belly reads
	-- "moving" (live ws81-103: one LT2 wedged in the same insurrection yard cell every run and taught nothing). Another
	-- vehicle or water is not the ground's fault.
	if not NOT_A_WEDGE[self.Why] then
		self.ChokeKey = Units.ChokeKey(self.Pos + self.Baseplate:GetForward() * 100)
		Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 0, "unit:" .. self.Id)
	end

	self.RecoverTurn = self.RecoverTurn and -self.RecoverTurn or (math_random(0, 1) == 0 and -1 or 1)
	local back = n <= 1 and 1.6 or 2.4
	-- Two units queued at the same choke: the later id backs off further and waits, so the other gets through.
	for _, o in ipairs(Units.List) do
		if o ~= self and o.Alive and o.Id < self.Id and o.WantsMove and o.Pos and o.Pos:DistToSqr(self.Pos) < 450 * 450
			and not PB.BasesHostile(o.Base, self.Base) then
			back = back + 1.5
			self.YieldUntil = now + back + 2
			break
		end
	end
	if self.Blocker and self.Blocker.Id and self.Id > self.Blocker.Id and self.BlockT and now - self.BlockT < 3 then back = back + 1.2 end -- the later id gives way for longer
	self.RecoverUntil = now + back
	-- Reverse unless marked NoReverse; that mark is retried every second rung (a wedged tail looks the same as no reverse
	-- gear, and Unit:DriveStep clears it once the vehicle backs). A NoReverse vehicle nosed into the world rolls back.
	self.RecoverBack = not self.NoReverse or n % 2 == 0
	if self.RecoverBack and not self.Amphibious and Units.Wet then -- never back into water off a bank (Units.RecoverForward)
		local p, f = self.Pos, self.Baseplate:GetForward()
		if Units.RecoverForward(p.x, p.y, p.z, math.deg(math.atan2(f.y, f.x)), (self.Footprint or 150) + 200) then self.RecoverBack = false end
	end
	if self.NoReverse and (self.Why == "blocked_world" or self.Why == "stuck_driving") and (self.RollBacks or 0) < ROLLBACK_MAX then
		self:RollBack(now)
	end
	if n >= 2 and self.WantsMove then -- a stall while turning to fight is no fault of the route
		PB.Nav.MarkBad(self.Pos + self.Baseplate:GetForward() * ((self.Footprint or 150) + 120), 4 + n)
		self.RouteTried[self.RouteKey or "std"] = true
		self:ReportRoute(0)
		self:ReportSpot(0)
	end
	if n == 3 and self:Unobserved() then self:Nudge(false) end
	-- Rungs 1-3 are reflexes inside an attempt; whether the goal is still reachable this way is the reach attempt's call
	-- (it stalls, records the failure and switches tool).
	self.RepathAt = now + back + 0.1
end

--- A held position is re-evaluated when the commander changes orders; pushed over 900 u off it, the vehicle drives back.
--- It is no longer arrived either: a stale Arrived labelled every stall on the way back "arrived" (live, 12-vehicle run:
--- 16 of 53 stalls), hiding the real cause.
function Unit:LeaveHoldIfPushed()
	if self.InHold and self.Order and self.Order.Pos:DistToSqr(self.Pos) > 900 * 900 then
		self.InHold, self.Arrived = false, false
		self:Repath()
		return true
	end
	return false
end

--- The nearest nav node to P with no water, lifted 8 u, or nil.
function Units.DryNear(p)
	local nav = PB.Nav
	if not (nav and nav.Ready) then return nil end
	local n = nav.Nearest(p)
	if not n or (nav.Water and nav.Water[n]) then return nil end
	local q = nav.Pos[n]
	if Units.Wet(q.x, q.y, q.z) then return nil end
	return q + UP * 8
end

--- Puts the last dry spot (else the nearest dry nav node) in front of the rest of the route and holds the repath (a copy: paths can be shared).
local ESCAPE_NEAR2, ESCAPE_PAST = 150 ^ 2, 300 -- escape target closer than this is the waterline; how far past it to aim
function Unit:DryFirst()
	local p = self.Path
	if not (p and p[self.PathIdx or 1]) then return false end
	-- Back to where it last stood dry (it drove in from there); the nearest dry nav node can lie across the water (live: an
	-- SPG went deeper on each of 7 escapes heading for one).
	local d = self.LastDry and (self.LastDry + UP * 8) or Units.DryNear(self.Pos)
	if not d then return false end
	-- Backing out reads dry at the waterline, so the last dry spot creeps to the edge (live ws59: 16 entries at one
	-- puddle); aim past it along the backing line when that point is dry.
	if self.LastDry and (d:DistToSqr(self.Pos) < ESCAPE_NEAR2 or Units.Wet(d.x, d.y, d.z)) then
		local dx, dy = d.x - self.Pos.x, d.y - self.Pos.y
		local len = math.sqrt(dx * dx + dy * dy)
		if len > 1 then
			local qx, qy = d.x + dx / len * ESCAPE_PAST, d.y + dy / len * ESCAPE_PAST
			if not Units.Wet(qx, qy, d.z) then d = Vector(qx, qy, d.z) end
		end
	end
	local head = p[self.PathIdx or 1]
	if head:DistToSqr(d) < 64 then self.RepathAt = nil return true end -- already heading for it (repeated escapes)
	local new = { d }
	for k = self.PathIdx or 1, #p do new[#new + 1] = p[k] end
	self.Path, self.PathIdx, self.RepathAt = new, 1, nil
	-- The route was planned from the wet spot: when its next leg from the way out crosses water too, plan on from there
	-- (live ws52 emp_insurrection_rc4: 36 wet entries at one bank, each back across the same water).
	if new[2] and Units.LegWet(d, new[2]) then self:Repath(d) end
	return true
end

function Unit:OutOfAmmo()
	local g = self.Gun1
	if not IsValid(g) or not g.Crates then return false end
	for crate in pairs(g.Crates) do
		if IsValid(crate) and (crate.Amount or 0) > 0 then return false end
	end
	return g.State ~= "Loaded"
end
