-- Stalls: Unit methods (Units.Meta, sv_unit.lua) for a vehicle that is not getting anywhere: why it is not moving
-- (Classify), the drive self-test and drivetrain check, the unstick ladder (nudge, flip, recycle), water and ammo.
-- Loaded right after sv_unit.lua.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_abs, math_random, math_NormalizeAngle = math.abs, math.random, math.NormalizeAngle
local Units = TW.Units
local Unit = Units.Meta
local KMH, DRIVE_TEST = Units.K.KMH, Units.K.DRIVE_TEST
local UP = Vector(0, 0, 1)

--- Why is this unit (not) moving? One word, cheap and pure (only sets self.Why), recorded in every probe sample and in
--- the stall log. Deliberate
--- causes: hold, hulldown, halt, arrived, yield, recover, noorder. Faults: flipped, nopath, blocked_unit, blocked_world, nodrive, stuck_driving,
--- turn_slow (turning on the spot to face, throttle held for brake steer, under the stall window's turn).
function Unit:Classify(now)
	local why
	if self.Baseplate:GetUp().z < 0.25 then why = "flipped"
	elseif self.TestUntil then why = "selftest"
	elseif not self.Order then why = "noorder"
	elseif self.InHold then why = self.HullDownSpot and "hulldown" or "hold"
	elseif self.Arrived then why = "arrived"
	elseif now < self.HaltUntil then why = "halt"
	elseif self.Overwatch then why = "overwatch"
	elseif now < self.YieldUntil then why = "yield"
	elseif now < self.RecoverUntil then why = "recover"
	elseif self.Moving then why = "moving"
	elseif self.PathPending then why = "pathwait"
	elseif not self.WantsMove then why = (self.CmdThr or 0) ~= 0 and "turn_slow" or "idle" -- turning on the spot to face (brake steer holds W) under the stall window's turn
	elseif self.PathFallback and self.StuckTotal > 0 then why = "nopath"
	elseif self.BlockT and now - self.BlockT < 2 then why = self.BlockKind == "unit" and "blocked_unit" or "blocked_world"
	elseif not self:DriveOk() then why = "nodrive"
	else why = "stuck_driving" end -- drivetrain fine, nothing ahead, still not moving: wedged or high-centred
	self.Why = why
end

--- A vehicle with no powered ground drive at all (helicopter listed as ground, missing wheels or gearbox) that has never
--- moved is not worth keeping: refund it and bench its dupe at once instead of letting it sit as a dead unit. Reads the
--- cause Classify set. Returns true when the unit was recycled (the caller must stop working on it this tick).
function Unit:RecycleIfNoDrive(now)
	local why = self.Why
	if why == "nodrive" and not self.EverMoved and not self.Stalled then
		self.NoDriveT = self.NoDriveT or now
		if now - self.NoDriveT > 8 and self.T and not next(self.T.Wheels or {}) then
			self.Stalled = true
			TW.Units.Recycled = (TW.Units.Recycled or 0) + 1
			local entry = self.Entry
			TW.Vehicles.DriveReport(entry, 0, "nodrive:" .. self.Id)
			TW.MsgN(string.format("[TW-stall] RECYCLE unit %d %s why=nodrive no powered wheels or tracks; reported against its drive on this map", self.Id, entry and entry.Name or "?"))
			self:Recycle()
			return true
		end
	elseif why ~= "nodrive" then
		self.NoDriveT = nil
	end
	return false
end

--- Drive self-test right after activation (task mobility-2). Under throttle and a turn the vehicle must move 50 u or turn
--- 20 degrees within DRIVE_TEST s. If not: release the parking brake and re-engage gear 1, then try the other steering mode
--- (car / tank); a dupe still without motion is refunded in full and reported to TW.Vehicles.Drive, so after a second such
--- failure its commander stops buying it on this map. Returns true when the unit was removed.
function Unit:SelfTest(now)
	local dx, dy = self.Pos.x - self.TestPos.x, self.Pos.y - self.TestPos.y
	local turned = math_abs(math_NormalizeAngle(self.Baseplate:GetAngles().y - self.TestYaw))
	if dx * dx + dy * dy > 50 * 50 or turned > 20 then
		self.TestUntil = nil
		TW.Vehicles.DriveReport(self.Entry, 1, "unit:" .. self.Id)
		return false
	end
	if now < self.TestUntil then return false end
	local parts, ctrl = self.T, self.Ctrl
	self.TestStage = self.TestStage + 1
	if self.TestStage == 1 then
		if ctrl.SetWireParkingBrake then ctrl:SetWireParkingBrake(parts, false) end
		self:SetEngines(true)
		self:EngageGear1()
	elseif self.TestStage == 2 then
		ctrl:SetForceCarSteering(not ctrl:GetForceCarSteering())
		self.CanNeutral = parts.CanNeutral and not (parts.CanSteer or ctrl:GetForceCarSteering())
	else
		self.TestUntil, self.Stalled = nil, true
		TW.Vehicles.DriveReport(self.Entry, 0, "unit:" .. self.Id)
		TW.MsgN(string.format("[TW-stall] BENCH unit %d %s why=selftest no motion under throttle after brake release and both steering modes; refunded (not a stall recycle)",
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
function Unit:SetEngines(on, parts)
	for engine in pairs((parts or self.T or NO_PARTS).Engines or NO_PARTS) do if IsValid(engine) then engine:TriggerInput("Active", on) end end
end

--- Puts the gearbox and its end and intermediate boxes in first gear.
function Unit:EngageGear1()
	local parts = self.T or NO_PARTS
	local gearbox = TW.ACFLink(parts, "Gearbox")
	if IsValid(gearbox) then gearbox:TriggerInput("Gear", 1) end
	for part in pairs(parts.GearboxEnds or NO_PARTS) do if IsValid(part) then part:TriggerInput("Gear", 1) end end
	for part in pairs(parts.GearboxIntermediates or NO_PARTS) do if IsValid(part) then part:TriggerInput("Gear", 1) end end
end

--- Does the drivetrain look able to move the vehicle (gearbox, powered wheels, an engine that is on)?
function Unit:DriveOk()
	local parts = self.T
	if not parts or not IsValid(TW.ACFLink(parts, "Gearbox")) or not next(parts.Wheels or {}) then return false end
	for engineValue in pairs(parts.Engines or {}) do
		if IsValid(engineValue) and engineValue.Active ~= false then return true end
	end
	return false
end

--- Why DriveOk says no, for the stall log: the missing link, or each engine's state (ACF will not start an engine its
--- legality check disabled: Entity.Disabled = { Reason, Message }).
--- Tanks linked to an ACF engine that can feed it now: ACF burns only from these (tanks sharing the engine's parent)
--- and switches an engine with none off again on its next think.
--- ACF leaves a part shot to zero health in place, destroyed (ACF.IsDestroyed): it does nothing until repaired.
local function Wrecked(ent)
	local acfData = ent.ACF
	return acfData ~= nil and acfData.Health ~= nil and acfData.Health <= 0
end

local function LinkedFuel(ent)
	local count = 0
	for tank in pairs(ent.FuelTanks or {}) do
		if IsValid(tank) and (tank.CanConsume and tank.CanConsume(tank) or not tank.CanConsume and tank.Active and (tank.Amount or 0) > 0 and not Wrecked(tank)) then count = count + 1 end
	end
	return count
end

--- Links ACF's engine and gearbox clocks broke (stretched or bent too far), which ACF lists on the source for 60 s:
--- "" or "; broken links: source->target reason N s ago, ..." (at most 3).
local function BrokenLinks(ents)
	local out, count = {}, 0
	for _, ent in ipairs(ents or {}) do
		local brokenLinks = IsValid(ent) and ent.ACF_BrokenLinks
		for target, entry in pairs(brokenLinks or {}) do
			count = count + 1
			if count <= 3 then
				out[count] = string.format("%s->%s %s %d s ago", ent:GetClass(), IsValid(target) and target:GetClass() or "?",
					tostring(entry.Reason), math.floor(CurTime() - (entry.Stamp or CurTime())))
			end
		end
	end
	if count == 0 then return "" end
	return "; broken links: " .. table.concat(out, ", ") .. (count > 3 and string.format(" (+%d)", count - 3) or "")
end

function Unit:DriveWhy()
	local parts = self.T
	if not parts then return "no drivetrain" end
	if not IsValid(TW.ACFLink(parts, "Gearbox")) then return "no gearbox link" .. BrokenLinks(self.Ents) end
	if not next(parts.Wheels or {}) then return "no wheels" .. BrokenLinks(self.Ents) end
	local states = {}
	for engine in pairs(parts.Engines or {}) do
		if IsValid(engine) then
			local disabled = engine.Disabled
			states[#states + 1] = disabled and ("disabled: " .. tostring(disabled.Reason)) or Wrecked(engine) and "destroyed" or (engine.Active == false and "off" or "on")
		end
	end
	if #states == 0 then return "no engine" end
	local out = "engines " .. table.concat(states, ", ")
	if not out:find("off", 1, true) then return out end
	-- ACF stops an engine that finds no usable fuel tank (operational, switched on, not empty).
	local tankCount, fuel, onCount, why, linked, wrecked = 0, 0, 0, nil, 0, 0
	for engine in pairs(parts.Engines) do
		if IsValid(engine) and engine.Active == false then linked = linked + LinkedFuel(engine) end
	end
	for _, ent in ipairs(self.Ents or {}) do
		if IsValid(ent) and ent:GetClass() == "acf_fueltank" then
			tankCount, fuel = tankCount + 1, fuel + (ent.Amount or 0)
			if ent.Active then onCount = onCount + 1 end
			if Wrecked(ent) then wrecked = wrecked + 1 end
			why = why or ent.Disabled and ent.Disabled.Reason
		end
	end
	return string.format("%s; fuel tanks %d, fuel %d, on %d%s, linked %d%s", out, tankCount, math.floor(fuel), onCount, why and (", disabled: " .. tostring(why)) or "", linked,
		wrecked > 0 and (", destroyed " .. wrecked) or "")
end

--- What the drivetrain is doing while the unit wants to move and does not: main gearbox gear, the fastest engine's rpm
--- and throttle, gearbox brakes (left/right), wheels the controller latched (welded to the plate as a parking lock) of all.
function Unit:DriveState()
	local parts = self.T
	if not parts then return "no drivetrain" end
	local gearbox = TW.ACFLink(parts, "Gearbox")
	local rpm, throttle = 0, 0
	for engine in pairs(parts.Engines or {}) do
		if IsValid(engine) and (engine.FlyRPM or 0) >= rpm then rpm, throttle = engine.FlyRPM or 0, engine.Throttle or 0 end
	end
	local wheels, latched = 0, 0
	for wheel in pairs(parts.Wheels or {}) do
		wheels = wheels + 1
		if IsValid((parts.ControllerWelds or {})[wheel]) then latched = latched + 1 end
	end
	return string.format("gear %s, rpm %d, throttle %.2f, brakes %d/%d, latched %d/%d", tostring(IsValid(gearbox) and gearbox.Gear or "-"),
		math.floor(rpm), throttle, IsValid(gearbox) and gearbox.LBrake or 0, IsValid(gearbox) and gearbox.RBrake or 0, latched, wheels)
end

--- A unit that cannot drive because an engine is merely off (not disabled by ACF) switches its engines on again, at
--- most every ENGINE_RETRY s (Units.EngineRestarts).
local ENGINE_RETRY = 2
function Unit:RestartEngines(now)
	if self.Why ~= "nodrive" or now < (self.EngineRetryAt or 0) then return end
	local off = false
	local fuel = ACF and ACF.Mobility and ACF.Mobility.Fuel
	for engine in pairs((self.T or NO_PARTS).Engines or NO_PARTS) do
		if IsValid(engine) and engine.Active == false and not engine.Disabled and not Wrecked(engine) then
			-- Re-pair it with the tanks on its parent, as ACF does when it is parented; still starved, ACF would stop it again.
			if fuel and fuel.Join and LinkedFuel(engine) == 0 then fuel.Join(engine) end
			if not (fuel and ACF.RequireFuel and LinkedFuel(engine) == 0) then off = true end
		end
	end
	if not off then return end
	self.EngineRetryAt = now + ENGINE_RETRY
	self:SetEngines(true)
	Units.EngineRestarts = (Units.EngineRestarts or 0) + 1
end

local OBS_NEAR2, OBS_FAR2, OBS_COS = 700 * 700, 12000 * 12000, 0.45
--- True when no player could be watching the vehicle (so a nudge or a lift cannot be seen): TW.HumanSees, out to the
--- far end of a clear map, and never what a battle-cam screen shows.
function Unit:Unobserved()
	local pos = self.Pos
	return not TW.HumanSees(pos.x, pos.y, pos.z + 40, OBS_NEAR2, OBS_FAR2, OBS_COS, 0)
end

--- Small physical help for a wedged vehicle (callers check Unobserved first): an upward impulse. Bounded: the ladder uses
--- it once per attempt. (Upside-down vehicles are turned over whole: Unit:Right.)
function Unit:Nudge()
	local baseplate = self.Baseplate
	local phys = IsValid(baseplate) and baseplate:GetPhysicsObject()
	if not phys or not IsValid(phys) then return end
	-- Only the baseplate simulates (parented parts add no physics mass), so an impulse sized by the whole contraption's
	-- mass launched it at 160 x (total / baseplate mass) u/s: bigcity 300 s run m3 saw 4 units hurled 2300-2900 u up
	-- and removed. Sized by what actually moves, capped: at most ~250 u/s.
	local total = math.min(self.InitialMass or phys:GetMass(), phys:GetMass() * 1.6)
	phys:Wake()
	phys:ApplyForceCenter(UP * total * 160 + baseplate:GetForward() * total * 60)
end

local ROLLBACK_MAX, ROLLBACK_SPEED, ROLLBACK_COAST = 12, 110, 1.2 -- per vehicle life; u/s backwards; s of coasting
--- A vehicle with no reverse gear nosed into a wall cannot leave it under power: a short roll back (one impulse sized by
--- what simulates, as in Unit:Nudge), coasting on full lock so the nose swings away. Bounded per life.
function Unit:RollBack(now)
	local baseplate = self.Baseplate
	local phys = IsValid(baseplate) and baseplate:GetPhysicsObject()
	if not phys or not IsValid(phys) then return end
	self.RollBacks = (self.RollBacks or 0) + 1
	local total = math.min(self.InitialMass or phys:GetMass(), phys:GetMass() * 1.6)
	phys:Wake()
	phys:ApplyForceCenter(baseplate:GetForward() * (-total * ROLLBACK_SPEED) + UP * total * 15)
	self.CoastUntil = now + ROLLBACK_COAST
end

-- What a wedged vehicle touches: eight directions round its hull (front, front-left ... by its own heading), a trace at
-- track height (8 u) and one at hull height (40 u) each out to its footprint, and its clearance under the belly. A
-- stall with nothing ahead is a side, rear or belly contact (a corner cut, a low prop, a crest); this names it.
local RING = { "F", "FL", "L", "BL", "B", "BR", "R", "FR" }
local RingTrace = {}
function Units.ContactRing(unit)
	local plate, out = unit.Baseplate, {}
	if not IsValid(plate) then return "no baseplate" end
	local yaw, reach = plate:GetAngles().y, math.min(unit.Footprint or 150, 300)
	RingTrace.filter, RingTrace.mask = unit.T and unit.T.Filter or plate, MASK_SOLID
	for i, name in ipairs(RING) do
		local rad = math.rad(yaw + (i - 1) * 45)
		local dir = Vector(math.cos(rad), math.sin(rad), 0)
		for _, h in ipairs({ 8, 40 }) do
			RingTrace.start = unit.Pos + Vector(0, 0, h)
			RingTrace.endpos = RingTrace.start + dir * reach
			local tr = util.TraceLine(RingTrace)
			if tr.Hit then
				local ent = tr.Entity
				local what = tr.HitWorld and "world" or IsValid(ent) and (ent.TW_Unit and "unit" or ent.TW_Fort and "fort " .. tostring(ent:GetModel()) or ent:GetClass()) or "?"
				out[#out + 1] = string.format("%s@%d %s %.0f%%", name, h, what, tr.Fraction * 100)
				break
			end
		end
	end
	RingTrace.start, RingTrace.endpos = unit.Pos + Vector(0, 0, 40), unit.Pos - Vector(0, 0, 60)
	local belly = util.TraceLine(RingTrace)
	out[#out + 1] = string.format("belly %s", belly.Hit and string.format("%.0f u", (unit.Pos.z + 40) - belly.HitPos.z - 40) or "none")
	return table.concat(out, ", ")
end

local function StallLog(unit, rung)
	local why = tostring(unit.Why)
	Units.StallWhy[why] = (Units.StallWhy[why] or 0) + 1
	local now = CurTime()
	if now - Units.StallLogT0 > 3600 then Units.StallLogs, Units.StallLogT0 = 0, now end -- 300 lines per rolling hour
	Units.StallLogs = Units.StallLogs + 1
	if Units.StallLogs > 300 or unit.StuckTotal > 8 then return end -- bounded: a bad map must not flood the console
	local pos = unit.Pos
	TW.MsgN(string.format("[TW-stall] unit %d %s #%d rung %d why=%s route=%s path=%s speed=%.1f up=%.2f blocker=%s at %d,%d,%d",
		unit.Id, unit.Entry.Name or "?", unit.StuckTotal, rung, tostring(unit.Why), tostring(unit.RouteKey), tostring(unit.PathWhy), unit.Vel:Length() * KMH,
		unit.Baseplate:GetUp().z, unit.Blocker and unit.Blocker.Entry and unit.Blocker.Entry.Name or "-", pos.x, pos.y, pos.z))
	if unit.Why == "nodrive" then TW.MsgN("[TW-stall]   drive: " .. unit:DriveWhy()) end
	if unit.Why == "stuck_driving" or unit.Why == "turn_slow" then
		TW.MsgN("[TW-stall]   drivestate: " .. unit:DriveState())
		TW.MsgN(string.format("[TW-stall]   turning: %.1f deg/s, %.0f deg over the window, steer error %.0f, neutral steer %s", unit.YawRate or 0,
			math_NormalizeAngle((unit.LastYaw or 0) - (unit.StuckYaw or 0)), unit.SteerErr or 0, tostring(unit.CanNeutral)))
		TW.MsgN("[TW-stall]   contacts: " .. Units.ContactRing(unit))
	end
	if unit.Why == "blocked_world" and unit.BlockHit then -- what the world probe hit (the geometry behind a recurring choke)
		local hitEnt, hitPos = unit.BlockEnt, unit.BlockHit
		TW.MsgN(string.format("[TW-stall]   hit %s %s at %d,%d,%d nz=%.2f", IsValid(hitEnt) and hitEnt:GetClass() or "world", IsValid(hitEnt) and tostring(hitEnt:GetModel()) or "-", hitPos.x, hitPos.y, hitPos.z, unit.BlockNz or 0))
		-- the route it was on: is the wall on the path (a lane through it) or beside it (a corner cut, a hull too wide)
		local path, idx, legs = unit.Path, unit.PathIdx or 1, {}
		for i = idx, math.min(idx + 1, path and #path or 0) do
			local p = path[i]
			legs[#legs + 1] = string.format("wp%d %d u off, %d u from the hit", i, unit.Pos:Distance2D(p), hitPos:Distance2D(p))
		end
		TW.MsgN(string.format("[TW-stall]   route halfW %d need class %s heading %d to wp %d: %s", unit.HalfW or -1,
			tostring(TW.VNav and TW.VNav.NeedClass and TW.VNav.NeedClass(unit.HalfW or 80)), unit.Baseplate:GetAngles().y,
			path and path[idx] and (path[idx] - unit.Pos):Angle().y or -1, #legs > 0 and table.concat(legs, ", ") or "no path"))
	end
end

local NOT_A_WEDGE = { water = true, blocked_unit = true }
local WEDGE_AHEAD, WEDGE_KEEP = 0.75, 6 -- circle centre ahead of the nose in footprints; circles kept per ladder

--- The unstick ladder, one rung per stuck event (2.5 s of wanting to move without moving); it resets after 700 u of progress.
---  1 reverse and turn away   2 remember the spot as bad, give this route up and try another mode   3 a hop if unobserved
---  4 pick a different goal point and start again. The liveness watchdog in Slow stays the last resort.
--- Why: the cause when the caller knows it ("water"); otherwise Classify names it. A water escape used to be relabelled
--- by Classify as "moving" (the vehicle is still driving), which hid 54 water escapes in the live stall log.
function Unit:Unstick(now, why)
	self.StuckCount, self.StuckTotal = self.StuckCount + 1, self.StuckTotal + 1
	self.LastStuckT = now
	self.StuckAnchor = self.StuckAnchor or self.Pos
	self.RouteStuck = true
	local rung = self.StuckCount
	if why then self.Why = why else self:Classify(now) end
	-- Third rung (the hop) with no progress since the first stall: a poor mover here. Once per vehicle life, a low mark
	-- (0.1): with the 0.6 prior and a passed spawn test, five stalled vehicles bring the dupe under the roster's 0.35
	-- (0.33) while one stall among good drives does not (0.78) (live: AA15 made 35% of all throttle-without-motion
	-- stalls, passed its spawn drive test and kept being bought).
	if rung == 3 and self.Why ~= "water" and not self.DriveNoted and TW.Vehicles and TW.Vehicles.DriveReport then -- water is a routing fault, not the dupe's
		self.DriveNoted = true
		TW.Vehicles.DriveReport(self.Entry, 0.1, "stalls:" .. tostring(self.Id))
	end
	StallLog(self, rung)

	-- Remember where this width wedged (Units.Choke), whatever Classify named the stall: hung on a lip or its belly reads
	-- "moving" (live ws81-103: one LT2 wedged in the same insurrection yard cell every run and taught nothing). Another
	-- vehicle or water is not the ground's fault.
	if not NOT_A_WEDGE[self.Why] then
		-- The lane edge it was trying counts against itself, unless a standing wall or wreck is what stopped it.
		local vnav, ahead = TW.VNav, self.Pos + self.Baseplate:GetForward() * 200
		if vnav and vnav.Ready and not (self.Walls and vnav.Crosses and vnav.Crosses(self.Pos.x, self.Pos.y, ahead.x, ahead.y, self.Walls)) then
			vnav.Wedged(self.Pos, self.Baseplate:GetForward())
		end
		self.ChokeKey = Units.ChokeKey(self.Pos + self.Baseplate:GetForward() * 100)
		Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 0, "unit:" .. self.Id)
		-- The blocked heading, kept for this vehicle's own next routes (Avoidances): the cell above is map-wide and centred
		-- on the cell, not on what stopped the nose, so a repath from inside it chose the same approach again. Forgotten
		-- once the vehicle has driven clear (Unit:SlowReach).
		local fwd, wedges = self.Baseplate:GetForward(), self.Wedges or {}
		local reach = (self.Footprint or 150) * WEDGE_AHEAD
		wedges[#wedges + 1] = Vector(self.Pos.x + fwd.x * reach, self.Pos.y + fwd.y * reach, self.Pos.z)
		if #wedges > WEDGE_KEEP then table.remove(wedges, 1) end
		self.Wedges = wedges
	end

	self.RecoverTurn = self.RecoverTurn and -self.RecoverTurn or (math_random(0, 1) == 0 and -1 or 1)
	local back = rung <= 1 and 1.6 or 2.4
	-- Two units queued at the same choke: the later id backs off further and waits, so the other gets through.
	for _, other in ipairs(Units.List) do
		if other ~= self and other.Alive and other.Id < self.Id and other.WantsMove and other.Pos and other.Pos:DistToSqr(self.Pos) < 450 * 450
			and not TW.BasesHostile(other.Base, self.Base) then
			back = back + 1.5
			self.YieldUntil = now + back + 2
			break
		end
	end
	if self.Blocker and self.Blocker.Id and self.Id > self.Blocker.Id and self.BlockT and now - self.BlockT < 3 then back = back + 1.2 end -- the later id gives way for longer
	self.RecoverUntil = now + back
	-- Reverse unless marked NoReverse; that mark is retried every second rung (a wedged tail looks the same as no reverse
	-- gear, and Unit:DriveStep clears it once the vehicle backs). A NoReverse vehicle nosed into the world rolls back.
	self.RecoverBack = not self.NoReverse or rung % 2 == 0
	if self.RecoverBack and not self.Amphibious and Units.Wet then -- never back into water off a bank (Units.RecoverForward)
		local pos, fwdVec = self.Pos, self.Baseplate:GetForward()
		if Units.RecoverForward(pos.x, pos.y, pos.z, math.deg(math.atan2(fwdVec.y, fwdVec.x)), (self.Footprint or 150) + 200) then self.RecoverBack = false end
	end
	if self.NoReverse and (self.Why == "blocked_world" or self.Why == "stuck_driving") and (self.RollBacks or 0) < ROLLBACK_MAX then
		self:RollBack(now)
	end
	if rung >= 2 and self.WantsMove then -- a stall while turning to fight is no fault of the route
		TW.Nav.MarkBad(self.Pos + self.Baseplate:GetForward() * ((self.Footprint or 150) + 120), 4 + rung)
		self.RouteTried[self.RouteKey or "std"] = true
		self:ReportRoute(0)
		self:ReportSpot(0)
	end
	if rung == 3 and self:Unobserved() then self:Nudge() end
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
	local nav = TW.Nav
	if not (nav and nav.Ready) then return nil end
	local node = nav.Nearest(p)
	if not node or (nav.Water and nav.Water[node]) then return nil end
	local dryPos = nav.Pos[node]
	if Units.Wet(dryPos.x, dryPos.y, dryPos.z) then return nil end
	return dryPos + UP * 8
end

--- Puts the last dry spot (else the nearest dry nav node) in front of the rest of the route and holds the repath (a copy: paths can be shared).
local ESCAPE_NEAR2, ESCAPE_PAST = 150 ^ 2, 300 -- escape target closer than this is the waterline; how far past it to aim
function Unit:DryFirst()
	local path = self.Path
	if not (path and path[self.PathIdx or 1]) then return false end
	-- Back to where it last stood dry (it drove in from there); the nearest dry nav node can lie across the water (live: an
	-- SPG went deeper on each of 7 escapes heading for one).
	local dest = self.LastDry and (self.LastDry + UP * 8) or Units.DryNear(self.Pos)
	if not dest then return false end
	-- Backing out reads dry at the waterline, so the last dry spot creeps to the edge (live ws59: 16 entries at one
	-- puddle); aim past it along the backing line when that point is dry.
	if self.LastDry and (dest:DistToSqr(self.Pos) < ESCAPE_NEAR2 or Units.Wet(dest.x, dest.y, dest.z)) then
		local dx, dy = dest.x - self.Pos.x, dest.y - self.Pos.y
		local len = math.sqrt(dx * dx + dy * dy)
		if len > 1 then
			local qx, qy = dest.x + dx / len * ESCAPE_PAST, dest.y + dy / len * ESCAPE_PAST
			if not Units.Wet(qx, qy, dest.z) then dest = Vector(qx, qy, dest.z) end
		end
	end
	local head = path[self.PathIdx or 1]
	if head:DistToSqr(dest) < 64 then self.RepathAt = nil return true end -- already heading for it (repeated escapes)
	local new = { dest }
	for idx = self.PathIdx or 1, #path do new[#new + 1] = path[idx] end
	self.Path, self.PathIdx, self.RepathAt = new, 1, nil
	-- The route was planned from the wet spot: when its next leg from the way out crosses water too, plan on from there
	-- (live ws52 emp_insurrection_rc4: 36 wet entries at one bank, each back across the same water).
	if new[2] and Units.LegWet(dest, new[2]) then self:Repath(dest) end
	return true
end

--- Rounds at or below which the main gun's crates count as spent, so a vehicle pulls back to resupply rather than hold a
--- duel it can no longer fight. A round already in the chamber still counts as ammo.
Units.AMMO_RESERVE = 1

--- Whether the main gun's linked crates hold no more than the reserve and the chamber is empty. The crate list is a
--- link variable (TW.ACFLink), not a field of the gun; a crate that reports no count is never read as empty.
function Unit:OutOfAmmo()
	local gun = self.Gun1
	if not IsValid(gun) then return false end
	local crates = TW.ACFLink(gun, "Crates")
	if type(crates) ~= "table" then return false end
	-- Either link format (crate keys or crate values), as TW.ACFEach reads it.
	local rounds, unknown = 0, false
	TW.ACFEach(gun, "Crates", function(crate)
		local amount = tonumber(crate.Amount)
		if amount then rounds = rounds + amount else unknown = true end
	end)
	if unknown then return false end
	return rounds <= Units.AMMO_RESERVE and gun.State ~= "Loaded"
end
