-- NPC vehicle brain. One Unit drives one pasted ACF contraption through its All-In-One controller.
--
-- How the AIO is driven without a player: the controller's own Think() only runs while a valid
-- Driver sits in its seat, so we leave Driver empty, mark it Active, and call the same per-module
-- processors it would call (ProcessTurrets / ProcessGuns / ProcessDrivetrain / ...) at our own
-- cadence, feeding them through the same ActionStates table player keybinds write to. Every ACF
-- rule (crew, turret control, gun alignment gates, reload, brakes, shifting) therefore still applies.
--
-- Cadence: fast tick 10 Hz (aim, fire, steer), slow tick 2 Hz (sense, health, stuck, avoidance).
-- All ticks run inside the scheduler budget, round-robin across units.

local CurTime, IsValid, Vector, Angle = CurTime, IsValid, Vector, Angle
local math_abs, math_min, math_max, math_Clamp, math_rad, math_deg, math_cos, math_sqrt =
	math.abs, math.min, math.max, math.Clamp, math.rad, math.deg, math.cos, math.sqrt
local math_NormalizeAngle, math_random, math_Rand = math.NormalizeAngle, math.random, math.Rand
local util_TraceLine, util_TraceHull = util.TraceLine, util.TraceHull

-- The helpers this file uses (sv_carry, sv_ground, sv_grid) are loaded by the autorun first; a Lua refresh mid-game can
-- reload this file without them (seen live: "field 'Grid' (a nil value)"), so each is loaded here when missing. These
-- run once per load, never per tick; each tests a symbol the helper file introduces.
if not PB.Carry and include then include("pb/sv_carry.lua") end
if not (PB.Units and PB.Units.GroundAt) and include then include("pb/sv_ground.lua") end
if not PB.Grid and include and file and file.Exists and file.Exists("pb/sv_grid.lua", "LUA") then include("pb/sv_grid.lua") end

PB.Units = PB.Units or {}
local Units = PB.Units
Units.List = Units.List or {}
Units.NextId = Units.NextId or 0
-- Route choice learns per (goal area, vehicle size): which cost mode (see PB.Nav.Modes) reached the goal without a stuck event.
Units.Route = Units.Route or PB.Adapt.New({ Name = "route" })
PB.Adapt.PersistSelector("Route", function() return Units.Route end)
-- The "reach" outcome's tools (sv_brain.lua): PB's vehicle lanes, the three route styles on the general nav graph, and
-- driving straight at the goal. Each vehicle keeps its own record; nothing is shared or trained.
Units.MOVE_TOOLS = {
	lane   = { Prior = 0.65, Min = 15, Max = 150 },
	std    = { Prior = 0.55, Min = 15, Max = 150 },
	wide   = { Prior = 0.5,  Min = 15, Max = 150 },
	alt    = { Prior = 0.4,  Min = 15, Max = 150 },
	direct = { Prior = 0.2,  Min = 10, Max = 60 },
}
Units.StallLogs = Units.StallLogs or 0
local WET_GIVEUP = 6 -- water escapes in a row (3 s apart) before a drowning vehicle is refunded
Units.StallWhy, Units.StallLogT0 = Units.StallWhy or {}, Units.StallLogT0 or 0 -- every stall by cause (never capped; pb_live report)
-- Chokes: 256 u map cells where a hull of this width class (footprint / 60, like the route context) got wedged on the
-- ground (any stall but one against a unit or in water). Each stuck event is a failure, a unit that gets away at the
-- first wiggle is a (half) success; the estimate fades as reports arrive (PB.Adapt decay) and is saved per map. A* adds cost around bad cells for that width class
-- (Units.ChokeAvoid), and spawn spots near them lose prior (Units.ChokePenalty). Nothing is listed by hand.
Units.Choke = Units.Choke or PB.Adapt.New({ Name = "choke", Decay = 0.9 })
PB.Adapt.PersistSelector("Choke", function() return Units.Choke end) -- wedge cells per hull width (mobility-3)
local CHOKE_PRIOR, CHOKE_R, CHOKE_W = 1, 330, 12
function Units.ChokeCtx(footprint) return "c:" .. math.floor((footprint or 150) / 60) end
function Units.ChokeKey(pos) return math.floor(pos.x / 256) .. "," .. math.floor(pos.y / 256) end

--- Calls Fn(centre Vector, badness 0..1) for every bad cell of the width class (at most 48, the worst first is not needed:
--- unlearned cells are not stored at all).
local function EachChoke(footprint, callback)
	local cells = Units.Choke.Stats[Units.ChokeCtx(footprint)]
	if not cells then return end
	local count = 0
	for key, cell in pairs(cells) do
		local bad = 1 - (cell.Win + 2 * CHOKE_PRIOR) / (cell.Win + cell.Lose + 2)
		local x, y = string.match(key, "^(-?%d+),(-?%d+)$")
		if bad > 0.2 and x then
			count = count + 1
			if count > 48 then return end
			callback(Vector(tonumber(x) * 256 + 128, tonumber(y) * 256 + 128, 0), bad)
		end
	end
end

--- Appends {pos, radiusSqr, weight} A* avoidances (flat: nodes are matched on x/y only, see Units.ChokeFlat) for a hull.
function Units.ChokeAvoid(footprint, avoid)
	EachChoke(footprint, function(pos, bad)
		if #avoid < 40 then avoid[#avoid + 1] = { pos, CHOKE_R * CHOKE_R, bad * CHOKE_W, true } end
	end)
end

--- Spawn-spot penalty (0..): bad cells within 350 u of the 700 u leg a vehicle drives first, so the roster leaves the yard
--- by a way that has not wedged this width before.
function Units.ChokePenalty(footprint, from, yaw)
	local dir, penalty = Angle(0, yaw, 0):Forward(), 0
	EachChoke(footprint, function(pos, bad)
		local offset = pos - from
		offset.z = 0
		local along = math.Clamp(offset:Dot(dir), 0, 700)
		if (offset - dir * along):LengthSqr() < 350 * 350 then penalty = penalty + bad end
	end)
	return penalty
end

local Unit = Units.Meta or {}
Unit.__index = Unit
Units.Meta = Unit

local FAST_DT, SLOW_DT = 0.1, 0.5
local FLIP_GIVEUP, FLIP_SETTLED, FLIP_SEEN_GIVEUP = 16, 8, 60 -- s flipped unseen before giving up; s upright before the clocks clear; s flipped in all
local WET_MARK, WET_MARK_R = 6, 300
local FLIP_MARK, FLIP_MARK_R = 6, 300
local AVOID_SIDES, WALL_WET_PENALTY = { 40, -40 }, 0.1 -- steer-off sides (degrees); a side ending in water counts a tenth -- a flip's spot: as bad as a wet one for graph routes -- nav penalty where a dry vehicle got wet, and its radius (Nav.MarkBad)
local IDLE_AIM_DT, MASS_EVERY, TURRET_REST = 0.5, 30, 2 -- calm turret rest rate; fallback health re-sum (s); calm s before turrets go off
-- Break contact (Unit:BreakContact): unseen hits within the window, sideways move, cooldown
local SLEEP_AFTER, SLEEP_SENSE = 3, 1 -- dormancy (Unit:Sleep, sv_unit_dormancy.lua): calm seconds before, think interval asleep
local GHOST_DT = 0.2 -- ghost travel step interval (Unit:GhostStep, sv_unit_dormancy.lua)
-- Driving has its own faster lane: at 10 Hz every steering input lasted 100 ms and brake-steered hulls overshot,
-- corrected and overshot again. Drive decisions and ProcessDrivetrain (a few input writes) are cheap.
local DRIVE_DT = 1 / 15
-- Drive level of detail (PLAN Phase 7): a vehicle far from every player (LOD_FAR), out of contact and not recovering
-- steps its drive lane at DRIVE_DT_FAR while it is on course (heading error under LOD_ON_COURSE degrees: only small
-- corrections); a real turn, contact or block brings it back to DRIVE_DT at once (turns need the fine lane: brake-steered
-- hulls overshoot at 10 Hz). Far/near is decided at the slow rate. A vehicle parked in a hold and lined up on its threat
-- (Unit:Drive's hold branch braking) has nothing to steer either and also steps at DRIVE_DT_FAR, near players or not.
local DRIVE_DT_FAR, DRIVE_LOD_FAR2, LOD_ON_COURSE = 1 / 5, 8000 * 8000, 12
-- The fast lane (turret rest, fire, guidance, gear shifts) of such a far, calm vehicle steps at FAST_DT_FAR: Sense runs in
-- the slow step and clears DriveFar the moment a target appears, so no reaction waits on it.
local FAST_DT_FAR = 0.4
local STALL_TRAVEL_SQR, STALL_TURN = 40 * 40, 20 -- net u of travel / degrees of turn that end a stall window
local TIGHT_FOR = 4      -- s after a block or stuck event in which the unit drives in precision mode
local UP = Vector(0, 0, 1)
local KMH = 0.09144 -- u/s -> km/h (matches the AIO's own conversion); the one place it is written: Units.K.KMH
-- Constants the unit's other files (sv_unit_*.lua) share.
Units.K = Units.K or {}
Units.K.KMH, Units.K.TIGHT_FOR = KMH, TIGHT_FOR
Units.K.RELOCATE_DIST = 700 -- u: a break-contact move; unseen hits count per spot this wide (BreakContact)
Units.K.THREAT_FADE = 10 -- s: a placed threat is believed this long without fresh evidence (Units.Threatened)

function Units.All() return Units.List end
function Units.Count() return #Units.List end

function Units.ForBase(base)
	local out = {}
	for _, unit in ipairs(Units.List) do if unit.Base == base and unit.Alive then out[#out + 1] = unit end end
	return out
end

local function Remove(unit)
	for i = #Units.List, 1, -1 do
		if Units.List[i] == unit then table.remove(Units.List, i) end
	end
	-- Entity-keyed caches are weak, but a removed entity's Lua object outlives it while anything refers to it: clear them
	if unit.Ctrl and PB.Chips and PB.Chips.ByCtrl then PB.Chips.ByCtrl[unit.Ctrl] = nil end
end

-- Actions -----------------------------------------------------------------------------------------

function Unit:Act(name, state)
	self.Actions[name] = state and true or false
end

function Unit:ReleaseAll()
	if not self.Actions then return end
	for key in pairs(self.Actions) do self.Actions[key] = false end
end

-- Fast / slow ticks -------------------------------------------------------------------------------

--- The drive lane (DRIVE_DT): fresh pose, yaw rate, the drive decision and the AIO drivetrain inputs.
function Unit:DriveStep(now)
	local baseplate, ctrl = self.Baseplate, self.Ctrl
	if not IsValid(baseplate) or not IsValid(ctrl) then return end -- Fast/Slow handle a removed vehicle
	local tStart = SysTime()
	self:ReadPose(baseplate, now)
	-- One forward read per step, shared with Unit:Drive and the no-reverse check (a yaw rate is a derivative: the
	-- forward vector's yaw gives the same rate as the plate's angles).
	local fwd = baseplate:GetForward()
	self.Fwd = fwd
	local yaw = math_deg(math.atan2(fwd.y, fwd.x))
	if self.LastYaw and self.LastYawT and now > self.LastYawT then
		self.YawRate = math_NormalizeAngle(yaw - self.LastYaw) / (now - self.LastYawT)
	end
	self.LastYaw, self.LastYawT = yaw, now
	if self.Wheeled == nil then
		local ctrlTable = ctrl:GetTable()
		self.Wheeled = (ctrlTable.CanSteer or (ctrl.GetForceCarSteering and ctrl:GetForceCarSteering())) and true or false
	end
	-- Can it reverse? Commanded back for 1.2 s without moving backwards, twice: it cannot (some wheeled dupes).
	if self.NoReverse then
		-- Retried reverse (Unit:Unstick) that does back: the mark was a wedged tail, not a missing gear.
		if (self.CmdThr or 0) == -1 and self.Vel:Dot(fwd) < -40 then self.NoReverse, self.NoReverseHits = false, 0 end
	else
		if (self.CmdThr or 0) == -1 then
			self.BackSince = self.BackSince or now
			if now - self.BackSince > 1.2 then
				if self.Vel:Dot(fwd) > -15 then self.NoReverseHits = (self.NoReverseHits or 0) + 1 end
				self.BackSince = nil
				if (self.NoReverseHits or 0) >= 2 then self.NoReverse = true end
			end
		else
			self.BackSince = nil
		end
	end
	-- Lane experience: each cell boundary crossed while driving proves that edge for vehicles.
	local vnav = PB.VNav
	if vnav and vnav.Ready then
		local lastPos = self.LanePos
		if not lastPos then self.LanePos = Vector(self.Pos) elseif lastPos:DistToSqr(self.Pos) > (vnav.Step * 0.9) ^ 2 then
			vnav.Drove(lastPos, self.Pos)
			lastPos:Set(self.Pos)
		end
	end
	local poseEnd = SysTime()
	self:Drive(now)
	local steerEnd = SysTime()
	-- Faked drive (sv_fakedrive.lua, pb_fake_drive): PB moves the vehicle from the same drive commands; otherwise the
	-- AIO drives it on physics. Taken over once its drive kind is known (and, in mode 2, while no human can see it),
	-- handed back when that ends.
	local fakeDrive = PB.FakeDrive
	local fake = fakeDrive and fakeDrive.Enabled and self.Pos and fakeDrive.Enabled(self, now)
	if self.Fake then
		if fake then self:FakeStep(now) else self:FakeEnd() end
	elseif fake and self.Wheeled ~= nil and self:FakeBegin(now) then
		self:FakeStep(now)
	else
		self:AIO("ProcessDrivetrain", now, self.T)
	end
	local trainEnd = SysTime()
	local stepMs = (trainEnd - tStart) * 1000
	local spent = Units.Spent
	spent.Pose, spent.Steer, spent.Train = spent.Pose + (poseEnd - tStart) * 1000, spent.Steer + (steerEnd - poseEnd) * 1000, spent.Train + (trainEnd - steerEnd) * 1000
	local worst = Units.Worst
	if stepMs > worst.Drive then
		-- Which phase: PB's pose and lane bookkeeping, PB's steering (Unit:Drive), or the drivetrain (ACF's AIO, or fake drive).
		local poseSec, steerSec, trainSec = poseEnd - tStart, steerEnd - poseEnd, trainEnd - steerEnd
		worst.Drive, worst.DriveWho = stepMs, self.Entry and self.Entry.Name or "?"
		worst.DriveStep = (trainSec >= steerSec and trainSec >= poseSec) and (self.Fake and "fake" or "aio") or (steerSec >= poseSec and "steer" or "pose")
	end
end

function Unit:Fast(now)
	local baseplate, ctrl = self.Baseplate, self.Ctrl
	if not IsValid(baseplate) or not IsValid(ctrl) then return self:Die("removed") end -- removed mid-run; Slow checks the same
	self:ReadPose(baseplate, now)

	local inputs = self.T
	local sp = Units.Spent
	local worst, tStart = Units.Worst, SysTime()
	-- Calm (no target, no standing threat): the turrets rest forward at IDLE_AIM_DT, and after TURRET_REST s
	-- they are switched off: ACF slews an active turret every tick (5 Angles a tick) even when it has nothing to aim at
	-- (dev/docs/MODEL.md G1). A target or a threat switches them on at once.
	local calm = not self.Target and not Units.Threatened(self, now) and not self:WatchPoint(now)
	if calm then
		self.RestAt = self.RestAt or now + TURRET_REST
		if self.TurretsOn and now >= self.RestAt then self:SetTurrets(false) end
	else
		self.RestAt = nil
		if not self.TurretsOn then self:SetTurrets(true) end
	end
	if self.TurretsOn and (not calm or now >= (self.NextIdleAim or 0)) then
		self.NextIdleAim = now + IDLE_AIM_DT
		local aim = self:ComputeAim(now)
		inputs.HitPos = aim
		local turretStart = SysTime()
		self:AIO("ProcessTurrets", now, inputs, aim)
		local turretEnd = SysTime()
		sp.AimPb, sp.AimAcf = sp.AimPb + (turretStart - tStart) * 1000, sp.AimAcf + (turretEnd - turretStart) * 1000
	else
		sp.AimPb = sp.AimPb + (SysTime() - tStart) * 1000
	end
	local aimEnd = SysTime()
	if (aimEnd - tStart) * 1000 > worst.Aim then worst.Aim, worst.AimWho = (aimEnd - tStart) * 1000, self.Entry and self.Entry.Name or "?" end

	self:UpdateFire(now)
	local fireStart = SysTime()
	sp.FirePb = sp.FirePb + (fireStart - aimEnd) * 1000
	-- The AIO's gun handling only matters while a trigger is held, and once after release (it consumes the release and
	-- stops its fire timers); otherwise it is two tables a call for nothing.
	local acts = self.Actions
	local firing = acts.Fire1 or acts.Fire2 or acts.Fire3 or acts.FireSmoke
	local gunsDue = firing or self.WasFiring
	self.WasFiring = firing
	-- The main gun went off (Loaded -> anything else while the trigger was held): the distant war hears it (sv_ambience).
	local mainGun = self.Gun1
	if gunsDue and IsValid(mainGun) then
		local gunState = mainGun.State
		if self.Gun1State == "Loaded" and gunState ~= "Loaded" and PB.Amb then PB.Amb.Event(self.Pos, 0, PB.Amb.SizeOf(mainGun.Caliber)) end
		self.Gun1State = gunState
	end
	if gunsDue and now >= (self.GunsOffUntil or 0) then
		-- ACF can throw inside a gun (seen: BulletData.MuzzleVel nil after an ammo crate died, run g1). That is the gun's
		-- problem, not the unit's: stop pulling the trigger for a growing while and keep driving and turning.
		local ok, err = pcall(ctrl.ProcessGuns, ctrl, inputs)
		if not ok then
			self.GunFaults = (self.GunFaults or 0) + 1
			self.GunsOffUntil = now + 5 * self.GunFaults
			self:Act("Fire1", false) self:Act("Fire2", false) self:Act("Fire3", false)
			if self.GunFaults == 1 then MsgN("[PB-outside] unit " .. self.Id .. " gun error, firing paused: " .. tostring(err)) end
		end
	end
	if IsValid(PB.ACFLink(inputs, "GuidanceComputer")) then self:AIO("ProcessGuidance", now, inputs) end
	local fireEnd = SysTime()
	sp.FireAcf = sp.FireAcf + (fireEnd - fireStart) * 1000
	if (fireEnd - aimEnd) * 1000 > worst.Fire then worst.Fire, worst.FireWho = (fireEnd - aimEnd) * 1000, self.Entry and self.Entry.Name or "?" end

	if now >= (self.NextShift or 0) then
		self.NextShift = now + math_max(0.25, (ctrl:GetShiftTime() or 500) / 1000)
		self:AIO("ProcessDrivetrainLowFreq", now, inputs)
	end

	if PB.CV.Debug:GetBool() and self.Path then
		local prev = self.Pos
		for i = self.PathIdx, #self.Path do
			debugoverlay.Line(prev, self.Path[i], FAST_DT * 1.5, self.Base:GetColorObj(), true)
			prev = self.Path[i]
		end
		if self.AimPoint and self.Target then debugoverlay.Line(self:Muzzle(), self.AimPoint, FAST_DT * 1.5, Color(255, 60, 60), true) end
	end
end

local ProbeOut = {}

-- Ground along a straight drive from A to B: a world trace down at every SHORT_GROUND_EVERY u of the way must find
-- ground no more than SHORT_DROP under the line, and the line must be no steeper than SHORT_SLOPE.
local SHORT_GROUND_EVERY, SHORT_DROP, SHORT_SLOPE = 400, 200, 0.7
local GaOut = {}
local GaData = { output = GaOut, mask = MASK_SOLID_BRUSHONLY }
local GaFrom, GaTo = Vector(), Vector()
function Units.GroundAlong(fromPos, toPos)
	local dx, dy, dz = toPos.x - fromPos.x, toPos.y - fromPos.y, toPos.z - fromPos.z
	local flat = math.sqrt(dx * dx + dy * dy)
	if math.abs(dz) > flat * SHORT_SLOPE + 60 then return false end
	local steps = math.max(1, math.min(8, math.ceil(flat / SHORT_GROUND_EVERY)))
	GaData.start, GaData.endpos = GaFrom, GaTo
	for step = 1, steps do
		local frac = step / (steps + 1)
		local x, y, z = fromPos.x + dx * frac, fromPos.y + dy * frac, fromPos.z + dz * frac
		GaFrom:SetUnpacked(x, y, z + 60)
		GaTo:SetUnpacked(x, y, z - SHORT_DROP)
		util.TraceLine(GaData)
		if not GaOut.Hit or GaOut.StartSolid then return false end
	end
	return true
end
-- Water along a straight drive from A to B: a Units.Wet sample every 64 u of the way (at most 16).
function Units.LegWet(fromPos, toPos)
	if PB.Nav and PB.Nav.HasWater == false then return false end
	local dx, dy, dz = toPos.x - fromPos.x, toPos.y - fromPos.y, toPos.z - fromPos.z
	local steps = math.max(1, math.min(16, math.floor(math.sqrt(dx * dx + dy * dy) / 64)))
	for step = 1, steps do
		local frac = step / (steps + 1)
		if Units.Wet(fromPos.x + dx * frac, fromPos.y + dy * frac, fromPos.z + dz * frac) then return true end
	end
	return false
end
-- Soldiers (NPCs, PB NextBots: CONTENTS_MONSTER) move out of the way or get run over; they are not walls to route around.
local ProbeData = { output = ProbeOut, mask = bit.band(MASK_SOLID, bit.bnot(CONTENTS_MONSTER)) }

local GRACE = { knocked_out = 8, crew = 6, immobile = 20, disarmed = 20 } -- s out of the fight before death (Unit:OutOfFight)

--- Liveness watchdog test: true when a unit that wants to move has made no progress for 60 s (30 s if it never moved),
--- or has kept driving for WANDER_S without getting anywhere.
--- Progress: 300 u from where it last progressed (a wedged unit rocks in place; a detour out of a walled spawn, round a
--- block or the long way round on a one-waypoint route drives on). Getting somewhere: 300 u closer to its goal than the
--- last time it got somewhere (GoalBest moves only then: measured against the last slow step, a vehicle closing slower
--- than 600 u/s never counted), or the next waypoint of the same route. A new route from a repath is neither.
local WANDER_S = 180
-- Trapped: wanting to move toward a goal over TRAP_GOAL u away and not leaving TRAP_R u of one spot for TRAP_S s. Routes
-- and orders do not reset it (ws82 fuel: a vehicle spent 10 minutes in a pit 1000 u wide, each new reach tool's route
-- and each capture/defend flip counting as progress). 240 s for 1200 u is under 0.5 km/h.
local TRAP_S, TRAP_R2, TRAP_GOAL = 240, 1200 * 1200, 1500
-- Hopeless: every route tool has failed toward this goal and HOPE_TRIES random retries in a row failed at under
-- HOPE_CHANCE: the brain itself expects nothing more here, so the watchdog takes it now (rescue, else recycle) rather
-- than letting reverse-and-turn wiggles hold off the stall and trap rules for minutes.
Unit.HOPE_TRIES, Unit.HOPE_CHANCE = 4, 0.12
function Unit:Despair(try)
	if try.Random and (try.Chance or 1) < Unit.HOPE_CHANCE then self.Hopeless = (self.Hopeless or 0) + 1 else self.Hopeless = 0 end
	return self.Hopeless >= Unit.HOPE_TRIES
end

function Unit:NoProgress(now)
	if (self.Hopeless or 0) >= Unit.HOPE_TRIES then self.NoProgWhy = "hopeless" return true end
	local goalD = self.Order and self.Order.Pos and self.Pos:Distance(self.Order.Pos)
	local trapPos = self.TrapPos
	if not trapPos or self.Pos:DistToSqr(trapPos) > TRAP_R2 or not goalD or goalD < TRAP_GOAL or not self.WantsMove and not self.Overwatch then
		self.TrapPos, self.TrapT = self.Pos, now
	elseif now - self.TrapT > TRAP_S then
		self.NoProgWhy = "trap"
		return true
	end
	local closer = goalD and (not self.GoalBest or goalD < self.GoalBest - 300)
	local path = self.Path
	local away = self.ProgPos ~= nil and self.Pos:DistToSqr(self.ProgPos) > 300 * 300
	local advanced = away and path ~= nil and path == self.ProgPath and (self.PathIdx or 1) > (self.ProgIdx or 1)
	if path ~= self.ProgPath then self.ProgPath, self.ProgIdx = path, self.PathIdx or 1 end
	-- Parked on purpose counts as alive, except an overwatch halt (Unit:Platoon): the vehicle still means to move
	-- on, so a halt is no evidence that it can.
	if not self.ProgPos or not self.WantsMove and not self.Overwatch or closer or advanced or not goalD then
		self.GoalT = now
		if goalD and (not self.GoalBest or goalD < self.GoalBest) then self.GoalBest = goalD end
	elseif now - (self.GoalT or now) > WANDER_S then
		self.NoProgWhy = "wander"
		return true -- driving, but round in circles
	end
	if self.GoalT == now or away then
		if self.ProgPos and self.WantsMove then self.EverMoved = true end
		self.ProgPos, self.ProgT, self.ProgIdx = self.Pos, now, self.PathIdx or 1
		return false
	end
	self.NoProgWhy = "stall"
	return now - self.ProgT > (self.EverMoved and 60 or 30) -- a vehicle that never moved at all is judged sooner
end

--- Death and disable checks, health from the surviving part mass, out of the fight, flipped, hit smoke.
--- True when the turn ends here (the unit died, was recycled or carried).
function Unit:SlowHealth(now)
	-- Death / disable checks.
	if not IsValid(self.Ctrl) or not IsValid(self.Baseplate) then self:Die("removed") return true end
	local contraption = self.Ctrl:CFW_GetContraption()
	if contraption and contraption.ACF_AllCrewKilled then self:Die("crew") return true end

	-- Health is the surviving part mass. It only changes when a part is removed, so it is kept by events: every re-sum
	-- records each part's mass and the EntityRemoved hook below subtracts a removed part's (dev/docs/MODEL.md G2). Re-summed
	-- (hundreds of C calls) only while masses are still settling after the paste and as a slow fallback.
	local mass = self.MassNow
	if not mass or not self.MassSettled or now - self.MassAt >= MASS_EVERY then
		mass = 0
		for _, ent in ipairs(self.Ents) do
			if IsValid(ent) then
				local phys = ent:GetPhysicsObject()
				local partMass = IsValid(phys) and phys:GetMass() or 0
				ent.PB_Mass = partMass
				mass = mass + partMass
			end
		end
		self.MassNow, self.MassAt = mass, now
	end
	-- Part masses are still being applied for a few seconds after a paste (deferred mass modifiers: a vehicle read 90 t at
	-- spawn and 12.7 t once settled), so the baseline is measured after they settle; until then the unit counts as whole.
	if not self.MassSettled then
		if now - self.Spawned >= 4 then
			self.InitialMass, self.MassSettled = math_max(mass, 1), true
		else
			mass = self.InitialMass
		end
	end
	self.Health = mass / self.InitialMass
	if self.Health < 0.2 then self:Die("health") return true end
	if self.MassSettled and not self.Inserted then
		if not self.CombatParts then self:ListCombatParts() end
		local why, atOnce = self:OutOfFight()
		if why then
			if self.OutWhy ~= why then self.OutWhy, self.OutSince = why, now end
			if atOnce or now - self.OutSince >= GRACE[why] then self:Die(why) return true end
		else
			self.OutWhy, self.OutSince = nil, nil
		end
	end

	if self:FlipStep(now) then return true end

	if self.Health < self.LastHealth - 0.04 then
		self.LastHit = now
		if PB.Intel and PB.Intel.Hurt then PB.Intel.Hurt(self, (self.LastHealth - self.Health) * (self.Price or 100)) end
		if self.Health < 0.8 then self:PopSmoke(now) end
	end
	self.LastHealth = self.Health
end

--- Veteran crews: tiers above the base's difficulty a crew has earned with Kills (2: one, 5: two).
function Units.Veterancy(kills) return kills >= 5 and 2 or kills >= 2 and 1 or 0 end
local VET_WORD = { "veteran", "elite" }

--- Fights at its base's difficulty raised by its veterancy, never past Ace (Diff is read every Fast step, so it is a
--- field refreshed here, not a call). A new veterancy tier is told to the side's players once.
function Unit:FollowBase()
	local base = self.Base
	if not IsValid(base) then return end
	local tier = Units.Veterancy(self.Kills or 0)
	self.Diff = PB.Difficulty[math.Clamp(base:GetDifficulty() + tier, 1, 4)]
	if tier > (self.VetLevel or 0) then
		self.VetLevel = tier
		if PB.NotifySide then
			PB.NotifySide(base, "Your " .. tostring(self.Entry and self.Entry.Name or "vehicle") .. " crew is now " .. VET_WORD[tier] .. " (" .. self.Kills .. " kills).", Color(130, 230, 140))
		end
	end
end

function Unit:SlowRefresh(now)
	self:FollowBase()
	-- Spawn protection only: at home, never left, and within safe_zone_time of activation. Staying home is no shield.
	local home = PB.InSafeZone(self.Base, self.Pos)
	if not home then self.LeftHome = true end
	self.AtHome = home
	self.InSafe = home and not self.LeftHome and now - (self.ActivatedAt or now) < PB.CV.SafeZoneTime:GetFloat()

	if now >= (self.NextRefresh or 0) then
		self.NextRefresh = now + 3
		self.Ctrl:RegroupWeapons()
		self:RefreshWeapons()
		self:RefreshParts()
		self.Ctrl:AnalyzeCams()
	end
end

--- Retreat when badly hurt or out of ammo: to a depot (rearmed and back) or home (rearmed or recycled).
--- True when the turn ends here (the unit died, was recycled or carried).
function Unit:SlowRetreat(now)
	-- Retreat: badly hurt -> home, recycled for a partial refund; only out of main-gun ammo -> the side's nearest depot
	-- (its HQ or a zone it holds uncontested, sv_resupply.lua), rearmed there and back in the fight.
	local order = self.Order
	local depots = Units.DepotsOn()
	local supply = PB.Resupply
	if (not order or order.Type ~= "retreat") and (self.Diff.Retreat > 0 or depots) then
		local noAmmo = self:OutOfAmmo()
		if self.Diff.Retreat > 0 and self.Health < self.Diff.Retreat + 0.1 or noAmmo then
			local pos, zone = self.Base:GetPos(), nil
			if supply and supply.RetreatTarget then pos, zone = supply.RetreatTarget(self) end
			self:SetOrder({ Type = "retreat", Pos = pos, Depot = zone })
			order = self.Order
		end
	end
	local depot = order and order.Type == "retreat" and order.Depot
	if depot then
		if not (IsValid(depot) and depot:GetOwnerBase() == self.Base and not depot:GetContested()) or not supply.CanRejoin(self) then
			self:SetOrder({ Type = "retreat", Pos = self.Base:GetPos() }) -- the depot fell or the unit got hurt on the way
			order = self.Order
		elseif self.Arrived or supply.AtDepot(self, depot) then
			if supply.Unit(self) then
				supply.Rearmed(self, depot)
				self:SetOrder(nil)
			else
				self:SetOrder({ Type = "retreat", Pos = self.Base:GetPos() })
			end
			order = self.Order
		end
	end
	-- Home, or at the end of its retreat route (the ladder may have moved the goal off the base): recycle as planned. An
	-- arrived retreater used to keep "wanting to move" until the stall watchdog recycled it (bigcity mob2b, why=arrived).
	if order and order.Type == "retreat" and not order.Depot and (self.Arrived or self.AtHome and self.Pos:DistToSqr(self.Base:GetPos()) < (self.Base:GetExclusion() * 0.6) ^ 2) then
		-- The base depot rearms a unit that is still mostly whole; the commander gives it a new order (sv_resupply.lua).
		if supply and supply.Unit(self) then
			supply.Rearmed(self, nil)
			self:SetOrder(nil)
			order = nil
		else
			self:Recycle() return true
		end
	end
end

--- Stuck detection, the unstick ladder and the water escape (a drowning vehicle is refunded unseen).
--- True when the turn ends here (the unit died, was recycled or carried).
function Unit:SlowStuck(now)
	-- Stuck detection & the unstick ladder (Unit:Unstick). Turning on the spot is progress, not a stall.
	local speed = self.Vel:Length() * KMH
	local phys = self.Baseplate:GetPhysicsObject()
	local moving = speed >= 2 or (IsValid(phys) and math_abs(phys:GetAngleVelocity().z) > 8)
	self.Moving = moving
	if moving then self.YieldTotal = math_max(0, self.YieldTotal - 0.25) end
	-- A stall is wanting to move (or holding the throttle while turning to fight: no neutral steer) without net progress
	-- since the stall began. One fast sample is no progress: a nose grinding on a wall jitters back and forth.
	local pressing = self.WantsMove or (self.CmdThr or 0) ~= 0
	if pressing and now >= self.RecoverUntil then
		local stuckPos, pos = self.StuckPos, self.Pos
		if not self.StuckOn or pos:DistToSqr(stuckPos) > STALL_TRAVEL_SQR or math_abs(math_NormalizeAngle((self.LastYaw or 0) - self.StuckYaw)) > STALL_TURN then
			if stuckPos then stuckPos:SetUnpacked(pos.x, pos.y, pos.z) else self.StuckPos = Vector(pos.x, pos.y, pos.z) end -- the window starts here
			self.StuckOn, self.StuckYaw, self.StuckTime = true, self.LastYaw or 0, 0
		else
			self.StuckTime = self.StuckTime + SLOW_DT
			if self.StuckTime > 2.5 then
				self.StuckOn, self.StuckTime = false, 0
				self:Unstick(now)
			end
		end
	else
		self.StuckOn, self.StuckTime = false, 0
	end
	-- In water (at least half under): back out, then make for the nearest dry nav node before the rest of the route (a
	-- repath from inside the water led deeper: live, one IFV logged 8 escapes in a row); the lane counts as failed.
	-- InWater (any depth) also turns off the drive probe's water check, which only keeps a dry vehicle dry.
	if not self.Amphibious then
		local wl = self.Baseplate:WaterLevel()
		if wl > 0 and not self.InWater then self:WaterLog() PB.Nav.MarkBad(self.Pos, WET_MARK, WET_MARK_R) end
		self.InWater = wl > 0
		if wl > 0 then self.WetAt = now end
		if wl == 0 then -- where it last stood dry: the way out it is known to reach (Unit:DryFirst)
			self.WetRun = 0
			local lastDry = self.LastDry
			if lastDry then lastDry:SetUnpacked(self.Pos.x, self.Pos.y, self.Pos.z) else self.LastDry = Vector(self.Pos.x, self.Pos.y, self.Pos.z) end
		end
		if wl >= 2 and now >= (self.WaterCheckAt or 0) and now >= self.RecoverUntil then
			self.WaterCheckAt = now + 3
			Units.WaterEscapes = (Units.WaterEscapes or 0) + 1
			self.WaterEsc = (self.WaterEsc or 0) + 1
			-- Drowning: six escapes in a row (18 s) without getting dry. It is no use and looks broken, so it is refunded
			-- once no player sees it (live: one stayed in for 39 stuck events, most of a run's 186 escapes were a few such).
			self.WetRun = (self.WetRun or 0) + 1
			if self.WetRun >= WET_GIVEUP and self:Unobserved() then
				Units.Drowned = (Units.Drowned or 0) + 1
				self.Why = "water"
				self:Recycle() return true
			end
			self:Unstick(now, "water")
			self:DryFirst()
		end
	end
end

--- Two lines when a dry vehicle gets wet (Tag "[PB-water]") or dies never hit ("[PB-death]"): where its route was
--- taking it, so a route into trouble can be told from a drive that left the route.
function Unit:WaterLog(tag)
	tag = tag or "[PB-water]"
	local path, i = self.Path, self.PathIdx or 0
	local waypoint = path and path[i]
	local prev = path and path[i - 1]
	local function At(point) return point and string.format("%.0f,%.0f,%.0f wet=%s", point.x, point.y, point.z, tostring(Units.Wet(point.x, point.y, point.z))) or "-" end
	local pts = {}
	for idx = 1, path and math.min(#path, 10) or 0 do pts[idx] = string.format("%.0f,%.0f", path[idx].x, path[idx].y) end
	local vel, now = self.Vel, CurTime()
	print(string.format("%s unit %d %s at %.0f,%.0f,%.0f: route=%s why=%s fallback=%s wp %d/%d %s prev %s goal %s",
		tag, self.Id, self.Entry and self.Entry.Name or "?", self.Pos.x, self.Pos.y, self.Pos.z, tostring(self.RouteKey), tostring(self.PathWhy),
		tostring(self.PathFallback), i, path and #path or 0, At(waypoint), At(prev), At(self.Order and self.Order.Pos)))
	print(string.format("%s   order=%s target=%s vel=%.0f,%.0f lastdry=%s avoid=%s spawn=%s path=%s",
		tag, tostring(self.Order and self.Order.Type), tostring(self.Target ~= nil), vel and vel.x or 0, vel and vel.y or 0, At(self.LastDry),
		now < (self.AvoidUntil or 0) and string.format("%.0f", self.AvoidBias or 0) or "-", At(self.SpawnPos), table.concat(pts, " ")))
end

--- The reach attempt (paused while stopping on purpose), pending repaths, choke reports and the spawn escape.
function Unit:SlowReach(now)
	if self.RepathAt and now >= self.RepathAt then self.RepathAt = nil self:Repath() end
	-- The reach attempt: paused while the unit stops on purpose (fighting, holding, yielding, recovering).
	local try = self.Reach
	if try then
		if self.InHold or self:TurnToFight(now) or now < self.HaltUntil or now < self.YieldUntil or now < self.RecoverUntil or self.Overwatch then try:Hold(SLOW_DT) end
		local status = try:Step(now)
		if status == "done" then
			self.Reach, self.Hopeless = nil, 0
		elseif status ~= "running" then
			-- Failed: exclude this tool for this goal and attempt the next (random tools once all have failed).
			self.ReachExclude[try.Key] = true
			self:Despair(try)
			if Units.StallLogs < 300 then
				MsgN(string.format("[PB-brain] unit %d %s: reach with %s %s after %.0f s (chance %.2f%s); next tool", self.Id, self.Entry.Name or "?",
					try.Key, status, now - try.Started, try.Chance, try.Random and ", random" or ""))
			end
			self:BeginReach(now)
			self.StuckCount, self.StuckAnchor = 0, nil
			self:Repath()
		end
	end
	if self.StuckAnchor and self.Pos:DistToSqr(self.StuckAnchor) > 700 * 700 then
		if self.ChokeKey and self.StuckCount <= 1 then Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 1, "unit:" .. self.Id, 0.5) end
		self.StuckCount, self.StuckAnchor, self.ChokeKey = 0, nil, nil
	end
	self:SpawnEscape(now)
end

--- Struck off this map's roster (Roster, sv_commander.lua) while other types exist: recycled twice for never moving, or
--- twice for wedging after it drove (once is bad luck; the same type wedged twice on one map is how it handles the map).
--- Per session, not saved: the per-map drive estimate (PB.Vehicles.Immobile) learns only from dupes that never moved.
function Units.Struck(entry) return (entry.NeverMoved or 0) >= 2 or (entry.Wedged or 0) >= 2 end

--- Liveness watchdog, the last rung of the ladder: rescued unseen, else recycled for a refund.
--- True when the turn ends here (the unit died, was recycled or carried).
function Unit:SlowWatchdog(now)
	-- Liveness watchdog, the last rung of the ladder: a unit that wants to move but has gone nowhere for a long time
	-- (immobilised by damage, wedged, bad dupe) is recycled for a refund so its base can field a working vehicle.
	if self:NoProgress(now) then
		if self:Rescue(now) then return true end -- unseen: carried past the obstacle instead of recycled and re-pasted
		PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
		Units.Recycles = Units.Recycles or {}
		table.insert(Units.Recycles, 1, { Name = self.Entry.Name, Why = self.Why, MovedEver = self.EverMoved or false, Stuck = self.StuckTotal,
			Amphibious = self.Amphibious or false, Water = IsValid(self.Baseplate) and self.Baseplate:WaterLevel() or -1 })
		Units.Recycles[11] = nil
		self.Stalled = true
		self:ReportRoute(0)
		self:ReportSpot(0)
		if self.Order and self.Order.Pos then Units.GoalFailed(self.Order.Pos) end
		if self.EverMoved and self.Pos then Units.Trapped(self.Pos) end -- drove here and wedged: the ground, not the dupe
		MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=%s rule=%s moved_ever=%s stuck_events=%d route=%s", self.Id, self.Entry.Name or "?", tostring(self.Why), tostring(self.NoProgWhy), tostring(self.EverMoved or false), self.StuckTotal, tostring(self.RouteKey)))
		-- Never moved at all: evidence against its drive on this map (PB.Vehicles.Immobile); a unit that drove and then got
		-- wedged says nothing about the dupe.
		if not self.EverMoved then
			PB.Vehicles.DriveReport(self.Entry, 0, "watchdog:" .. self.Id)
			self.Entry.NeverMoved = (self.Entry.NeverMoved or 0) + 1 -- this map: two of these and the type is not bought again
		else
			self.Entry.Wedged = (self.Entry.Wedged or 0) + 1 -- Units.Struck
		end
		self:Recycle() return true
	end
end

--- The flat direction the vehicle is going, written into Out: its velocity once it moves (a fight halt, a slope or a
--- reverse is not where the nose points), else its nose, backwards while reversing.
function Unit:ProbeDir(out)
	local vel = self.Vel
	local vx, vy = vel.x, vel.y
	local speed = math.sqrt(vx * vx + vy * vy)
	if speed > 60 then out:SetUnpacked(vx / speed, vy / speed, 0) return out end
	local forward = self.Baseplate:GetForward()
	local sign = (self.CmdThr or 0) == -1 and -1 or 1
	local flatLen = math.sqrt(forward.x * forward.x + forward.y * forward.y)
	if flatLen < 1e-3 then out:SetUnpacked(sign, 0, 0) return out end
	out:SetUnpacked(forward.x / flatLen * sign, forward.y / flatLen * sign, 0)
	return out
end

--- A vehicle that is not driving but still moves (rolling down a shore, pushed in a fight) brakes for a second when
--- water lies ahead of its motion.
function Unit:WaterCoast(now)
	if self.Amphibious or self.InWater or self.WantsMove then return end
	local vel = self.Vel
	if vel.x * vel.x + vel.y * vel.y < 60 * 60 then return end
	self.ProbeDirV = self.ProbeDirV or Vector()
	local dir = self:ProbeDir(self.ProbeDirV)
	local len = 220 + math.sqrt(vel.x * vel.x + vel.y * vel.y) * 0.8
	if Units.Wet(self.Pos.x + dir.x * len, self.Pos.y + dir.y * len, self.Pos.z) then self.WaterBrakeUntil = now + 1 end
end

--- Water halfway or LEN u out along yaw A (degrees) from (X, Y, Z): a side is driven through, not jumped to its end.
local function SideWet(x, y, z, yawDeg, len)
	local cosA, sinA = math_cos(math_rad(yawDeg)), math.sin(math_rad(yawDeg))
	return Units.Wet(x + cosA * len * 0.5, y + sinA * len * 0.5, z) or Units.Wet(x + cosA * len, y + sinA * len, z)
end
--- Whether the commander gives this vehicle orders: not on an errand (a crate run) and not in a player's wing. The one
--- place this rule lives: the general, the commander and escort candidates all ask it.
function Units.Commandable(unit) return not unit.WingPly and not unit.Errand end
local SdFrom, SdTo = Vector(), Vector()
local SdData = { start = SdFrom, endpos = SdTo, mask = MASK_SOLID_BRUSHONLY, output = {} }
--- Does the ground fall away (none within SHORT_DROP) halfway or at the end of a LEN u steer at A degrees from x, y, z?
--- Past a bridge deck or a ledge the side probe sees only open air, the clearest way of all.
function Units.SideDrop(x, y, z, yawDeg, len)
	local cosA, sinA = math_cos(math_rad(yawDeg)), math.sin(math_rad(yawDeg))
	for frac = 0.5, 1, 0.5 do
		SdFrom:SetUnpacked(x + cosA * len * frac, y + sinA * len * frac, z + 60)
		SdTo:SetUnpacked(SdFrom.x, SdFrom.y, z - SHORT_DROP)
		local trace = util.TraceLine(SdData)
		if not (trace or SdData.output).Hit then return true end
	end
	return false
end
--- The side to steer off water ahead (degrees, +40 left first, or -40) that is dry and has ground out to LEN u, and
--- whether either is.
function Units.DrySide(x, y, z, yaw, len)
	for _, side in ipairs(AVOID_SIDES) do
		if not SideWet(x, y, z, yaw + side, len) and not Units.SideDrop(x, y, z, yaw + side, len) then return side, true end
	end
	return 40, false
end
--- Should the unstick manoeuvre arc forward instead of reversing? Only with water behind (out to LEN u) and none ahead.
function Units.RecoverForward(x, y, z, yaw, len)
	return SideWet(x, y, z, yaw + 180, len) and not SideWet(x, y, z, yaw, len)
end

--- Obstacle and water probe ahead, and shortcuts past a waypoint already in clear view.
function Unit:SlowProbe(now)
	self:WaterCoast(now)
	-- Water is not solid, so no hull trace sees it: a non-amphibious vehicle checks for it separately (Units.Wet) before
	-- a shortcut and at its probe's reach ahead (live: tracked vehicles drove into gm_construct's water, 54 escapes).
	-- Obstacle probe ahead (hull trace scaled to speed and footprint).
	if self.WantsMove and now >= self.AvoidUntil then
		self.ProbeDirV = self.ProbeDirV or Vector()
		local fwd = self:ProbeDir(self.ProbeDirV) -- where it goes, not where the nose points (live: backed into a lake)
		local len = 220 + self.Vel:Length() * 0.8
		local half = math_min(self.Footprint * 0.5, 120)
		-- Low enough to see kerbs, planters and low walls (bigcity mob2a: "stuck_driving" with nothing seen ahead was a
		-- probe that only swept 60-120 u up); ground ramps are ignored by the normal test below.
		ProbeData.start = self.Pos + UP * 16
		ProbeData.endpos = ProbeData.start + fwd * len
		if not self.ProbeMins then self.ProbeMins, self.ProbeMaxs = Vector(-8, -half, 0), Vector(8, half, 60) end -- per unit, once
		ProbeData.mins, ProbeData.maxs = self.ProbeMins, self.ProbeMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local wall = ProbeOut.Hit and ProbeOut.HitNormal.z < 0.7
		local ex, ey = ProbeData.endpos.x, ProbeData.endpos.y
		if not wall and not self.Amphibious and not self.InWater and Units.Wet(ex, ey, self.Pos.z) then
			-- water at the probe's reach: steer off it like a wall, the side with more dry reach. Checked also when the probe
			-- touched a ramp: a shore slopes into the lake. Not halfway too: that turned vehicles off routes along a shore
			-- (live: stuck_driving rose to 329 in 30 min with it).
			self.BlockT, self.BlockKind, self.Blocker = now, "world", nil
			local best, anyDry = Units.DrySide(self.Pos.x, self.Pos.y, self.Pos.z, math_deg(math.atan2(fwd.y, fwd.x)), len)
			if not anyDry then
				-- Water ahead and on both sides: steering either way drives in. Back off it as from the water itself (ReverseOut,
				-- which keeps the vehicle wanting to move: a halt would reset the watchdog's trap clock), mark it, plan again.
				self.WetAt = now
				if now >= (self.WetReplanAt or 0) then
					self.WetReplanAt = now + 3
					PB.Nav.MarkBad(Vector(ex, ey, self.Pos.z), WET_MARK, WET_MARK_R)
					self:Repath()
				end
			else
				self.AvoidBias, self.AvoidUntil = best, now + 1.2
			end
		elseif wall and not (IsValid(ProbeOut.Entity) and ProbeOut.Entity.PB_Unit) and ProbeOut.HitWorld and self:WallAhead(now) then
			self.BlockT, self.BlockKind, self.Blocker = now, "world", nil
		elseif wall then
			local ent = ProbeOut.Entity
			local other = IsValid(ent) and ent.PB_Unit
			if other == self then other = nil end
			self.BlockT, self.BlockKind, self.Blocker = now, other and "unit" or "world", other
			if not other then self.BlockEnt, self.BlockHit, self.BlockNz = ent, ProbeOut.HitPos, ProbeOut.HitNormal.z end
			-- Right of way: the lower id keeps going, but only while it really is going. A blocker that is parked, holding
			-- or stuck itself is driven around instead of waited for (that wait was the nose-to-nose deadlock), and nobody
			-- waits more than a few seconds in total.
			local friendly = other and not PB.BasesHostile(other.Base, self.Base)
			if friendly and other.Id < self.Id and other.Moving and other.WantsMove and not other.InHold and self.YieldTotal < 8 then
				self.YieldUntil = now + 1.0
				self.YieldTotal = self.YieldTotal + 1
			else
				local best, bestFrac = 40, -1
				local heading = math_deg(math.atan2(fwd.y, fwd.x))
				for _, side in ipairs(AVOID_SIDES) do
					ProbeData.endpos = ProbeData.start + Angle(0, fwd:Angle().y + side, 0):Forward() * len
					util_TraceHull(ProbeData)
					local frac = ProbeOut.Fraction
					if not self.Amphibious and SideWet(self.Pos.x, self.Pos.y, self.Pos.z, heading + side, len) then frac = frac * WALL_WET_PENALTY end -- round a wall, not into a lake
					if Units.SideDrop(self.Pos.x, self.Pos.y, self.Pos.z, heading + side, len) then frac = frac * WALL_WET_PENALTY end -- nor off a bridge or a ledge
					if frac > bestFrac then best, bestFrac = side, frac end
				end
				self.AvoidBias, self.AvoidUntil = best, now + 1.2
			end
		end
	end

	-- Shortcut: skip a waypoint when the next-but-one is already in clear view and there is ground all the way to it
	-- (a clear line across a canyon, off a bridge deck or over a ledge is no drive).
	local p = self.Path
	if p and self.PathIdx < #p and not self.InWater then
		ProbeData.start = self.Pos + UP * 60
		ProbeData.endpos = p[self.PathIdx + 1] + UP * 60
		ProbeData.mins, ProbeData.maxs = self.ShortMins, self.ShortMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local nx = p[self.PathIdx + 1]
		if not ProbeOut.Hit and Units.GroundAlong(self.Pos, nx) and (self.Amphibious or not Units.LegWet(self.Pos, nx)) then
			self.PathIdx = self.PathIdx + 1
		end
	end
end

--- One line per death so a "random" one can be told apart in console.log: a removal long after the last hit is not combat.
--- An engine death also names the drivetrain state (Unit:DriveWhy: ACF's disable reason, fuel, broken links).
local ENGINE_DEATH = { immobile = true, knocked_out = true }
function Unit:DeathLog(now)
	MsgN(string.format("[PB-death] unit %d %s why=%s age=%.0f s last_hit=%s fake=%s home=%s", self.Id, tostring(self.Entry and self.Entry.Name),
		self.DeathWhy, now - self.Spawned, self.LastHit > 0 and string.format("%.0f s ago", now - self.LastHit) or "never", tostring(self.Fake == true), tostring(self.AtHome == true)))
	if ENGINE_DEATH[self.DeathWhy] then MsgN("[PB-death]   drive: " .. self:DriveWhy()) end
	if self.LastHit <= 0 and self.Pos then self:WaterLog("[PB-death]") end
end

--- Upside down (up z < 0.25): turned back onto its wheels (Unit:Right) every 4 s while no player sees it (at most 6 per life); FLIP_GIVEUP s
--- flipped unseen, or FLIP_SEEN_GIVEUP s flipped in all, and the unit dies "flipped". Seen seconds spend neither lifts nor
--- the unseen clock (live ws55: a vehicle flipped in view died before any unseen moment to right it). The clocks clear
--- only after FLIP_SETTLED s upright, so a vehicle righted onto a slope it cannot hold, rolling straight back over, is not
--- given fresh clocks each time. FlipTime is the flipped time in all. True when the unit died.
function Unit:FlipStep(now)
	if self.Baseplate:GetUp().z < 0.25 then
		if self.FlipTime == 0 then
			self:LearnTip(now)
			-- The ground that rolled it rolls the next one: graph routes avoid it, and the lane edge it was on loses trust.
			if self.Pos then
				if PB.Nav and PB.Nav.MarkBad then PB.Nav.MarkBad(self.Pos, FLIP_MARK, FLIP_MARK_R) end
				local vnav = PB.VNav
				if vnav and vnav.Ready and vnav.Wedged and self.Fwd then vnav.Wedged(self.Pos, self.Fwd) end
			end
		end
		self.FlipTime, self.UprightSince = self.FlipTime + SLOW_DT, nil
		if self:Unobserved() then
			self.FlipUnseen = (self.FlipUnseen or 0) + SLOW_DT
			if self.FlipUnseen > 3 and now >= (self.NextNudge or 0) and (self.Nudges or 0) < 6 then
				self.NextNudge, self.Nudges = now + 4, (self.Nudges or 0) + 1
				local ok = self:Right(now)
				print(string.format("[PB-flip] unit %s %s righting %d %s up=%.2f flipped %.0f s (%.0f unseen)", tostring(self.Id),
					self.Entry and self.Entry.Name or "?", self.Nudges, ok and "done" or "failed (no ground)", self.Baseplate:GetUp().z, self.FlipTime, self.FlipUnseen))
			end
		end
		if (self.FlipUnseen or 0) > FLIP_GIVEUP or self.FlipTime > FLIP_SEEN_GIVEUP then self:Die("flipped") return true end
	else
		self.PreFlipV, self.PreFlipZ = self.Vel and self.Vel:Length() or 0, self.Pos and self.Pos.z
		if self.FlipTime > 0 then
			self.UprightSince = self.UprightSince or now
			if now - self.UprightSince >= FLIP_SETTLED then self.FlipTime, self.FlipUnseen, self.UprightSince = 0, 0, nil end
		end
	end
	return false
end

--- Rolled over on the level (within TIP_FALL of the height one slow step before), unhit for TIP_HIT s and above TIP_MIN
--- km/h: the hull's tip speed becomes TIP_SHARE of that speed (never raised, never under TIP_FLOOR), and Unit:TurnCap
--- holds its turns below it. Live data: WTV-12 made 20 of 31 flip deaths, most within 100 u of its driving height at
--- 30-79 km/h.
local TIP_FALL, TIP_HIT, TIP_MIN, TIP_SHARE, TIP_FLOOR = 100, 2, 20, 0.75, 12
function Unit:LearnTip(now)
	if self.Fake or not self.PreFlipZ or not self.Pos then return end
	if self.PreFlipZ - self.Pos.z > TIP_FALL then return end
	if (self.LastHit or 0) > 0 and now - self.LastHit < TIP_HIT then return end
	local kmh = (self.PreFlipV or 0) * KMH
	if kmh <= TIP_MIN then return end
	local hull = Units.HullFor(self.Entry)
	if not hull then return end
	hull.TipKmh = math_max(TIP_FLOOR, math_min(hull.TipKmh or math.huge, kmh * TIP_SHARE))
	MsgN(string.format("[PB-flip] unit %s %s rolled over at %.0f km/h: turns capped at %.0f km/h", tostring(self.Id), tostring(self.Entry and self.Entry.Name), kmh, hull.TipKmh))
end

--- One turn speed in km/h; a car's turn radius is its lock, not its speed. A hull that rolled over turns below its
--- tip speed (Unit:LearnTip).
function Unit:TurnCap(tight)
	if tight then return 6 end
	local cap = self.Wheeled and 25 or 18
	local hull = self.Entry and self.Entry.ID ~= nil and Units.Hull[self.Entry.ID]
	local tip = hull and hull.TipKmh
	return tip and tip < cap and tip or cap
end

--- Holding, hull-down, break contact, the drive level of detail, and going dormant or ghosting when calm.
function Unit:SlowCalm(now)
	self:LeaveHoldIfPushed()
	self:HullDown(now)

	self:BreakContact(now)
	self.DriveFar = not self.Target and not Units.Threatened(self, now) and now >= self.RecoverUntil
		and now - (self.BlockT or -99) > TIGHT_FOR * 2 and Units.NearestHuman2(self.Pos) > DRIVE_LOD_FAR2

	-- Calm for SLEEP_AFTER seconds: go dormant (Unit:Sleep); calm and travelling unseen: travel as a ghost.
	if self:CanSleep(now) then
		self.CalmSince = self.CalmSince or now
		if now - self.CalmSince >= SLEEP_AFTER then self:Sleep(now) end
	elseif self:CanGhost(now) then
		self.CalmSince = self.CalmSince or now
		if now - self.CalmSince >= SLEEP_AFTER then self:StartGhost(now) end
	else
		self.CalmSince = nil
	end
end

--- One slow step (SLOW_DT): the named sub-steps in order; each that can end the turn returns true.
--- Lap(name) starts timing the named sub-step and closes the one before; the worst in one Slow is LapWorst / LapMax (s).
--- Pump resets them before Slow and closes the last after it (Units.Worst.SlowStep: which sub-step a spike was in).
-- Units.Spent: running ms of the unit pump by part (Lap: each Slow sub-step by name; Fast; the drive step's Pose,
-- Steer and Train phases; Fast's aim and fire split into PB's own work and the ACF calls), read by the probe (sched_spent splits pb_avg by system, this splits its units share).
Units.Spent = Units.Spent or { Fast = 0, Pose = 0, Steer = 0, Train = 0, Lap = {} }
for _, statName in ipairs({ "AimPb", "AimAcf", "FirePb", "FireAcf" }) do Units.Spent[statName] = Units.Spent[statName] or 0 end
local Spent = Units.Spent
local LapSpent = Spent.Lap
local LapT, LapName, LapWorst, LapMax = 0, nil, nil, 0
local function Lap(name)
	local stamp = SysTime()
	if LapName then
		local elapsed = stamp - LapT
		LapSpent[LapName] = (LapSpent[LapName] or 0) + elapsed * 1000
		if elapsed > LapMax then LapMax, LapWorst = elapsed, LapName end
	end
	LapT, LapName = stamp, name
end

function Unit:Slow(now)
	Lap("health") if self:SlowHealth(now) then return end
	Lap("refresh") self:SlowRefresh(now)
	Lap("sense") self:Sense(now)
	Lap("retreat") if self:SlowRetreat(now) then return end
	Lap("selftest") if self.TestUntil and self:SelfTest(now) then return end
	Lap("stuck") if self:SlowStuck(now) then return end
	Lap("reach") self:SlowReach(now)
	Lap("watchdog") if self:SlowWatchdog(now) then return end
	Lap("probe") self:SlowProbe(now)
	Lap("platoon") self:Platoon(now) -- sets self.Overwatch and self.Closing for this step's Classify and the drive lane
	Lap("classify") self:Classify(now)
	Lap("engines") self:RestartEngines(now)
	Lap("recycle") if self:RecycleIfNoDrive(now) then return end
	Lap("calm") self:SlowCalm(now)
	Lap("field") self:SlowField(now)
end

--- The field learns from passage: leaving a cell unhit and unwedged is evidence it is safe (PB.Field.Pass) on the
--- stuck channel and this side's loss channel.
function Unit:SlowField(now)
	local pos = self.Pos
	if not pos then return end
	local field = PB.Field
	local clean = (self.LastHit or -1e9) < (self.FieldIn or 0) and self.StuckTotal == self.FieldStuck
	if field.Walk(self, pos.x, pos.y, now, clean, "stuck", field.LossOf(self.Base), "trap") then self.FieldStuck = self.StuckTotal end
end

-- Lifecycle ---------------------------------------------------------------------------------------

function Unit:Shutdown()
	if self.Fake then self:FakeEnd() end -- a faked drive's wreck falls on physics too
	if self.Dormant then self:Unfreeze() self.Dormant = false end -- a wreck falls and burns like any other
	self.Alive = false
	if self.Squad and PB.Infantry then PB.Infantry.Attach(self.Squad, nil) end
	self:ReleaseAll()
	if IsValid(self.Ctrl) then
		local ctrlTable = self.Ctrl:GetTable()
		ctrlTable.Active = false
		self:SetEngines(false, ctrlTable)
		self:SetTurrets(false, ctrlTable)
		pcall(self.Ctrl.ProcessGuns, self.Ctrl, ctrlTable) -- releases fire timers
	end
	Remove(self)
end

function Unit:Die(why)
	if not self.Alive then return end
	if why == "removed" and CurTime() - self.Spawned < 12 then -- every part vanished in the first seconds: not a fight, a bad dupe on this server
		MsgN(string.format("[PB-stall] DESPAWN %s why=removed_early age=%.1f s (parts vanished right after spawn; counted against its drive, not bought again after two)",
			tostring(self.Entry.Name), CurTime() - self.Spawned))
		PB.Vehicles.DriveReport(self.Entry, 0, "early:" .. self.Id)
		if IsValid(self.Base) and self.Base.SetPoints then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
	end
	self.DeathWhy = why or "?"
	local now = CurTime()
	self:DeathLog(now)
	Units.DeathWhy = Units.DeathWhy or {} -- deaths by cause since load, uncapped (the live report's Counters.Deaths)
	Units.DeathWhy[self.DeathWhy] = (Units.DeathWhy[self.DeathWhy] or 0) + 1
	self:Shutdown()
	local killer = self.LastAttacker
	if IsValid(self.Base) and self.Base.PBState then self.Base.PBState.Stats.Lost = self.Base.PBState.Stats.Lost + 1 end
	if killer and IsValid(killer.Base) and killer.Base.PBState then killer.Base.PBState.Stats.Kills = killer.Base.PBState.Stats.Kills + 1 end
	if killer then killer.Kills = (killer.Kills or 0) + 1 end
	hook.Run("PB_UnitDied", self, killer)

	if self.Inserted then return PB.Insert.Release(self, "destroyed") end -- a player's own vehicle: never removed by PB
	local entList = self.Ents
	local wreck = PB.CV.WreckTime:GetFloat()
	timer.Simple(wreck, function() PB.Vehicles.RemoveEnts(entList) end)
end

function Unit:Despawn(delay)
	if self.Inserted then return PB.Insert.Release(self, "the AI let it go") end -- a player's own vehicle: never removed by PB
	if self.Alive then self:Shutdown() end
	local entList = self.Ents
	if (delay or 0) <= 0 then PB.Vehicles.RemoveEnts(entList) else timer.Simple(delay, function() PB.Vehicles.RemoveEnts(entList) end) end
end

function Unit:Recycle()
	if self.Inserted then return PB.Insert.Release(self, "it got stuck") end -- no refund, nothing removed
	if IsValid(self.Base) then
		self.Base:SetPoints(self.Base:GetPoints() + self.Price * 0.6 * math_Clamp(self.Health, 0, 1))
	end
	hook.Run("PB_UnitRecycled", self)
	self:Despawn(0)
end

--- Drive lane interval for this vehicle now (the drive level of detail: DRIVE_DT_FAR at the top of this file).
function Units.DriveDt(unit)
	return ((unit.DriveFar or unit.DriveIdle) and (unit.DriveErr or 180) < LOD_ON_COURSE) and DRIVE_DT_FAR or DRIVE_DT
end

--- Fast lane interval for this vehicle now.
function Units.FastDt(unit) return unit.DriveFar and FAST_DT_FAR or FAST_DT end

-- Round-robin pump --------------------------------------------------------------------------------

local Cursor = 1

local function Pump(unit, now) -- a named function: a closure per unit per tick was steady garbage (task perf)
	if not unit.Activated then
		if now >= unit.ActivateAt then local done = PB.Sched.Span("unit.activate") unit:Activate(now) done() end -- rare: one span per unit life
		return
	end
	if unit.Dormant then -- parked: one cheap look around a second, nothing else (Unit:DormantSlow); a ghost also travels
		if unit.Ghost and now >= (unit.NextGhost or 0) then
			unit.NextGhost = now + GHOST_DT
			unit:GhostStep(now)
		end
		if unit.Dormant and now >= unit.NextSlow then
			unit.NextSlow = now + SLEEP_SENSE
			unit:DormantSlow(now)
		end
		return
	end
	local worst = Units.Worst
	if now >= unit.NextSlow then
		unit.NextSlow = now + SLOW_DT
		local tStart = SysTime()
		LapName, LapWorst, LapMax = nil, nil, 0
		unit:Slow(now)
		Lap(nil)
		local stepMs = (SysTime() - tStart) * 1000
		if stepMs > worst.Slow then worst.Slow, worst.SlowWho, worst.SlowStep, worst.SlowStepMs = stepMs, unit.Entry and unit.Entry.Name or "?", LapWorst, LapMax * 1000 end
		if not unit.Alive then return end
	end
	if now >= unit.NextFast then
		unit.NextFast = now + Units.FastDt(unit)
		local tStart = SysTime()
		unit:Fast(now)
		local stepMs = (SysTime() - tStart) * 1000
		Spent.Fast = Spent.Fast + stepMs
		if stepMs > worst.Fast then worst.Fast, worst.FastWho = stepMs, unit.Entry and unit.Entry.Name or "?" end
		if not unit.Alive then return end
	end
	if now >= (unit.NextDrive or 0) then
		unit.NextDrive = now + Units.DriveDt(unit)
		unit:DriveStep(now)
	end
end
-- Worst single Slow/Fast step this map, with the vehicle that paid it (read by the probe; no per-call allocation).
Units.Worst = Units.Worst or {}
for _, statName in ipairs({ "Slow", "Fast", "Aim", "Fire", "Drive" }) do
	Units.Worst[statName] = Units.Worst[statName] or 0
	Units.Worst[statName .. "Who"] = Units.Worst[statName .. "Who"] or ""
end

PB.Sched.UnitPump = function(now)
	local items = Units.List
	local n = #items
	if n == 0 then return end

	local processed = 0
	for _ = 1, n do
		if Cursor > #items then Cursor = 1 end
		local unit = items[Cursor]
		Cursor = Cursor + 1
		if unit then
			local ok, err = pcall(Pump, unit, now)
			if not ok then
				-- Errors in a window, not a lifetime: one that keeps failing dies, one hit by a rare outside error lives on.
				if now - (unit.ErrorsSince or now) > 30 then unit.Errors, unit.ErrorsSince = 0, nil end
				unit.ErrorsSince = unit.ErrorsSince or now
				unit.Errors = unit.Errors + 1
				ErrorNoHaltWithStack("[PB] unit " .. unit.Id .. ": " .. tostring(err) .. "\n")
				if unit.Errors >= 5 then unit:Die("errors") end
			end
		end
		processed = processed + 1
		if processed >= 1 and not PB.Sched.HasBudget() then break end
	end
end

concommand.Add("pb_clear_units", function(ply)
	if not PB.Allowed(ply, "destructive") then return end
	for i = #Units.List, 1, -1 do Units.List[i]:Despawn(0) end
end, nil, "Remove every live PB vehicle (admins).")

-- The Unit methods live in sv_unit_*.lua, loaded by the autorun right after this file. A Lua refresh can load this file
-- alone, so each part is loaded here when its symbol is missing (spawn first: stall reads Units.K.DRIVE_TEST). A guard
-- must test a symbol new with its file, not a method an older version left in memory (Slow calls Units.DepotsOn).
if not Units.Create and include then include("pb/sv_unit_spawn.lua") end
if not Unit.Sleep and include then include("pb/sv_unit_dormancy.lua") end
if not Units.LodStep and include then include("pb/sv_unit_render.lua") end
if not Unit.Sense and include then include("pb/sv_unit_sense.lua") end
if not Unit.Drive and include then include("pb/sv_unit_drive.lua") end
if not Unit.Repath and include then include("pb/sv_unit_route.lua") end
if not Unit.HullDown and include then include("pb/sv_unit_tactics.lua") end
if not Units.DepotsOn and include then include("pb/sv_unit_health.lua") end
if not Unit.Classify and include then include("pb/sv_unit_stall.lua") end
