-- Driving: Unit methods (Units.Meta, sv_unit.lua) that steer a vehicle along its path through the AIO's inputs: pose,
-- waypoint progress, the steering decision (Unit:Drive), speed caps and input holds. Loaded right after sv_unit.lua.

local CurTime, IsValid, Vector, Angle = CurTime, IsValid, Vector, Angle
local math_abs, math_min, math_max, math_deg, math_sqrt, math_NormalizeAngle =
	math.abs, math.min, math.max, math.deg, math.sqrt, math.NormalizeAngle
local Units = TW.Units
local Unit = Units.Meta
local KMH, TIGHT_FOR = Units.K.KMH, Units.K.TIGHT_FOR
local WP_BELOW, WP_ABOVE = 120, 240 -- a waypoint counts as reached with the baseplate this far under / over it
local STEER_LEAD = 0.3   -- s of turning momentum to anticipate (yaw rate * lead is where the nose ends up)
-- Inputs hold for a minimum time before they may change: flipping every tick made hulls twitch, wheeled ones worst.
local TURN_HOLD, TURN_HOLD_WHEELS, THROTTLE_HOLD = 0.3, 0.5, 0.25
local CAP_RESUME = 0.85 -- the brake lets go below this fraction of a speed cap
local COLUMN_KMH = 14 -- a platoon leader closing up (Unit:Platoon) drives at this pace until its friends catch up

--- Minimal-input steering (owner: the fewest different presses for the goal; holding W/S is good, A/D is bad). Pred is
--- where the nose will point once its current turning momentum runs out. A turn is pressed only when Pred is off by
--- more than the engage error, then held one way until Pred is half the engage error past the line, and released:
--- never flipped to the other side in one step, so an overshoot inside the engage error is driven straight through.
--- Without Dist the engage error is the deadband. Dist u from the waypoint it is the heading error that passes it
--- STRAIGHT_MISS u to the side (STRAIGHT_MIN_DEG..STRAIGHT_MAX_DEG): driving straight keeps that miss distance while the
--- angle grows on approach, so an angle deadband re-pressed every few seconds of plain straight road. Releasing on the
--- line made each correction a one-tick tap the drift undid at once (dev/tests/presses_test.lua). For REVERSE_S s after a
--- release the other direction needs twice the engage error: the shortest press turns a hull a few degrees, more than a
--- small engage error, and answering that overshoot is a left-right limit cycle.
local STRAIGHT_MISS, STRAIGHT_MIN_DEG, STRAIGHT_MAX_DEG, REVERSE_S = 120, 3, 15, 2
local function Steer(unit, err, deadband, dist, now)
	local engage = deadband
	if dist and dist > 1 then
		engage = math_max(STRAIGHT_MIN_DEG, math_min(STRAIGHT_MAX_DEG, math_deg(math.atan(STRAIGHT_MISS / dist))))
		if deadband < 5 then engage = math_min(engage, deadband) end -- precision mode keeps its fine line
	end
	if unit.Wheeled then engage = engage + (dist and 2 or 5) end
	local pred = err - (unit.YawRate or 0) * (unit.Wheeled and STEER_LEAD * 1.6 or STEER_LEAD)
	local side = unit.SteerSide or 0
	now = now or CurTime()
	if side ~= 0 then
		if pred * side <= -0.5 * engage then side, unit.SteerLast, unit.SteerLastT = 0, side, now end
	else
		local want = pred > 0 and 1 or -1
		if want == -(unit.SteerLast or 0) and now - (unit.SteerLastT or -99) < REVERSE_S then engage = engage * 2 end
		if math_abs(pred) > engage then side = want end
	end
	unit.SteerSide = side
	unit.Turning = side ~= 0
	return side > 0, side < 0
end
Units.Steer = Steer -- tests

--- The next drive command (-1, 0, 1) from the current one (set at curT) and the wanted one. Letting go is immediate and a
--- reversal goes through 0; only starting a command waits hold s since the last change. Holding a turn for its dwell
--- made the smallest correction a 0.3 s pivot (~12 degrees at 40 deg/s), over twice the deadband: the hull overshot
--- every time and wiggled left-right (dev/tests/wiggle_test.lua: 29 reversals in 10 s, now none).
function Units.Dwell(cur, curT, want, now, hold)
	if want == cur then return cur end
	if want == 0 or cur ~= 0 then return 0 end
	if now - curT >= hold then return want end
	return cur
end

local REVERSE_RANGE_SQR = 3500 * 3500
--- True when the unit should back along its route to keep its front to a close, visible enemy: the route leads more than
--- 110 degrees away from the enemy's bearing, the next waypoint is near enough to reach backwards, and it can reverse.
--- A back-off order (Unit:DepressionCheck) always backs to a spot behind its nose: the crew keeps its gun to the front.
function Unit:ReverseFacing(routeYaw, waypointDist)
	if self.NoReverse or waypointDist > 2500 then return false end
	local fwd = self.Order and self.Order.BackOff and self.Fwd
	if fwd then return math_abs(math_NormalizeAngle(routeYaw - math_deg(math.atan2(fwd.y, fwd.x)))) > 110 end
	local target = self.Target
	local tp = target and target.Visible and (target.Point or self.AimPoint)
	if not tp or self.Pos:DistToSqr(tp) > REVERSE_RANGE_SQR then return false end
	local enemyYaw = math_deg(math.atan2(tp.y - self.Pos.y, tp.x - self.Pos.x)) -- numbers: this runs every drive step in a fight
	return math_abs(math_NormalizeAngle(routeYaw - enemyYaw)) > 110
end

-- Out of water backwards: the way out (LastDry, Unit:DryFirst) is usually behind, and a car turns with W held, so a
-- forward U-turn on a flooded ramp went deeper (live: two vehicles slid ~500 u down and died).
-- It holds REVERSE_OUT_HOLD s past the last wet moment: a car reads dry at the waterline, and turning forward there
-- swung it back in (live ws60: 17 entries at one bank).
local REVERSE_OUT_DEG, REVERSE_OUT_DIST, REVERSE_OUT_HOLD = 100, 1000, 3
--- True when a wet unit that can reverse should back straight to a waypoint Err degrees off its nose, Dist away.
function Unit:ReverseOut(err, dist)
	local wet = self.InWater == true or (self.WetAt ~= nil and CurTime() - self.WetAt < REVERSE_OUT_HOLD)
	return wet and not self.NoReverse and dist < REVERSE_OUT_DIST and math_abs(err) > REVERSE_OUT_DEG
end

--- True when the main gun is not on a turret (casemate, tank destroyer, assault gun). Cached per unit.
function Unit:IsCasemate()
	if self.Casemate ~= nil then return self.Casemate end
	local gun, turret = self.Gun1, false
	local parent = IsValid(gun) and gun:GetParent()
	for _ = 1, 6 do
		if not IsValid(parent) then break end
		if parent:GetClass() == "acf_turret" then turret = true break end
		parent = parent:GetParent()
	end
	self.Casemate = IsValid(gun) and not turret
	return self.Casemate
end

local FIGHT_RANGE_SQR = 6000 * 6000
--- Stop the route and fight: a casemate with a visible target in range, or any unit that hears the target it can see
--- (Units.Heard: it hit this unit and has not moved off from where it fired). Never while retreating; a standoff hold (SPG) already stops on its own.
function Unit:TurnToFight(now)
	local target = self.Target
	if not (target and target.Visible) or (self.Order and self.Order.Type == "retreat") then return false end
	if self.InSafe and TW.CV.SafeZone:GetBool() then return false end
	local tp = target.Point or self.AimPoint
	if not tp or self.Pos:DistToSqr(tp) > FIGHT_RANGE_SQR then return false end
	if self:IsCasemate() then return true end
	return Units.Heard(self, target.Unit)
end

-- What ACF's controller can carry out when S is wanted: it applies no brake while reversing, so a vehicle still
-- rolling forward brakes first; and a tracked hull brake-steering from a standstill bogs its engine at idle, so it
-- backs straight until it is rolling, then turns for as long as it keeps rolling. Returns back, left, right, brake.
local ROLLING_FWD, ROLLING_BACK, STOPPED_BACK = 80, -60, -20 -- u/s along the hull
function Unit:ReverseInputs(fwd, back, left, right, brake)
	if not back then self.RollingBack = nil return back, left, right, brake end
	local along = self.Vel:Dot(fwd)
	if along > ROLLING_FWD then return false, false, false, true end
	if along < ROLLING_BACK then self.RollingBack = true elseif along > STOPPED_BACK then self.RollingBack = nil end
	if not (self.Wheeled or self.CanNeutral or self.RollingBack) then return true, false, false, brake end
	return back, left, right, brake
end

function Unit:Drive(now)
	self:LearnDrive(now)
	if TW.Lifts and TW.Lifts.Wheels then TW.Lifts.Wheels(self) end
	local throttleFwd, turnLeft, throttleBack, turnRight, brake = false, false, false, false, false
	local baseplate = self.Baseplate
	local speed = self.Vel:Length() * KMH
	local fwd = self.Fwd or baseplate:GetForward() -- read once per step by Unit:DriveStep
	local myYaw = math_deg(math.atan2(fwd.y, fwd.x)) -- the yaw Fwd:Angle() would give, without an Angle per step

	if self.TestUntil then -- drive self-test (Unit:SelfTest): throttle with a turn shows motion on tracks, wheels or neutral steer
		self.WantsMove = false
		self:Act("MoveForward", true) self:Act("MoveBack", false) self:Act("TurnLeft", true) self:Act("TurnRight", false) self:Act("Brake", false)
		return
	end

	if now < self.RecoverUntil then
		-- Back off; a vehicle that cannot reverse arcs forward away from the obstacle instead of pushing a reverse that
		-- never comes, after coasting through its roll back (Unit:RollBack) on full lock.
		if self.RecoverBack ~= false then throttleBack = true elseif now >= (self.CoastUntil or 0) then throttleFwd = true end
		turnLeft, turnRight = self.RecoverTurn > 0, self.RecoverTurn < 0
	elseif self.PeekFrom then
		-- Muzzle blocked by cover the eye sees past: creep forward until the gun clears it.
		throttleFwd = true
	elseif self:TurnToFight(now) then
		-- A fixed gun only bears where the hull points: stop and turn onto the target (fine deadband), fire when aligned.
		local target = self.Target
		local tp = target.Point or self.AimPoint or self.Pos
		local err = math_NormalizeAngle(math_deg(math.atan2(tp.y - self.Pos.y, tp.x - self.Pos.x)) - myYaw)
		turnLeft, turnRight = Steer(self, err, self:IsCasemate() and 2 or 10, nil, now)
		if not self.CanNeutral then throttleFwd = turnLeft or turnRight end
		brake = not (turnLeft or turnRight)
		self.WantsMove = false -- stopped on purpose: not a stall
	elseif self.BraceError and not (self.InHold or self.LiftWheels) and self:BraceError(now, fwd, myYaw) then
		-- An enemy vehicle is on its flank or rear (sv_unit_brace.lua): turn the front to it before driving on.
		turnLeft, turnRight = Steer(self, self.BraceErr, 12, nil, now)
		if not self.CanNeutral then throttleFwd = turnLeft or turnRight end
		brake = not (turnLeft or turnRight)
		self.WantsMove = false
	elseif self.InHold or now < self.HaltUntil or now < self.YieldUntil or self.Overwatch then
		-- Holding: angle the hull toward the threat (armor angling) or just park.
		-- The threat's flat offset in numbers (no Vector per step): a visible target's point, else where the last hit came from (Units.ThreatAt).
		local target = self.Target
		local dx, dy
		if target and target.Visible then
			local tp = target.Point or self.Pos
			dx, dy = tp.x - self.Pos.x, tp.y - self.Pos.y
		else
			local tp = Units.ThreatAt(self)
			if tp then dx, dy = tp.x - self.Pos.x, tp.y - self.Pos.y end
		end
		if dx and now >= self.HaltUntil then
			-- Front armour toward the threat whenever stopped (it used to need the angling difficulty to turn at all).
			local toYaw = math_deg(math.atan2(dy, dx))
			local off = self.Diff.Angling and self.Traits.Angle or 0
			local errPlus = math_NormalizeAngle(toYaw + off - myYaw)
			local errMinus = math_NormalizeAngle(toYaw - off - myYaw)
			local err = math_abs(errPlus) < math_abs(errMinus) and errPlus or errMinus
			turnLeft, turnRight = Steer(self, err, 12, nil, now)
			if self.CanNeutral then throttleFwd = false else throttleFwd = turnLeft or turnRight end
			brake = not (turnLeft or turnRight)
		else
			brake = true
		end
		-- Holding is stopped on purpose: turning to face a threat is not travel, so it is never a stall. Before this the
		-- wish to move left over from the drive stayed set, and the watchdog ran the unstick ladder on parked vehicles
		-- (live stall log: why=hold / hulldown / overwatch / arrived) and recycled some.
		self.WantsMove = false
	else
		local wp = self:Waypoint()
		if now < (self.BoardUntil or 0) then
			brake = true -- infantry getting on or off (sv_infantry_board.lua)
		elseif now < (self.WallHoldUntil or 0) and self.PathPending then
			brake = true -- the leg ahead went through a wall (Unit:WallAhead): wait for the new route instead of ramming
		elseif not wp then
			brake = true -- nowhere to go: nothing to steer
		elseif TW.Lifts and TW.Lifts.Hold and TW.Lifts.Hold(self, wp, now) then
			brake, self.WantsMove = true, false -- waiting for, or riding, a lift (sv_lifts.lua)
		else
			local tx, ty = wp.x - self.Pos.x, wp.y - self.Pos.y -- flat offset to the waypoint, in numbers
			local dist = math_sqrt(tx * tx + ty * ty)
			local last = self.PathIdx >= #self.Path

			-- Precision mode right after a block or stuck event: line up first, then crawl through (gaps it can pass but
			-- only with a straight approach).
			local tight = now - (self.BlockT or -99) < TIGHT_FOR or now - (self.LastStuckT or -99) < TIGHT_FOR * 2
			local turnCap = self:TurnCap(tight)
			local tipped = not tight and turnCap < (self.Wheeled and 25 or 18) -- a hull that rolled over: its turns stay under its tip speed
			local reach = self.PathWhy == "hulldown" and 70 or math_max(220, self.Footprint * 0.8) -- a crest is a few dozen units wide
			local nx = not last and self.Path[self.PathIdx + 1]
			local cornerBrake = false
			if nx then
				-- A corner over 45 degrees: arrive at turn speed (brake on the straight before it: braking is free and nothing
				-- turns while braking) and start turning a turn-in distance R*tan(angle/2) before it, R being this hull's own
				-- measured turn radius (Unit:LearnDrive). Turning at the corner point overshot it by the whole radius,
				-- into the wall beside the next leg (dev/tests/presses_test.lua). A turn over 60 degrees also never starts
				-- before 120 u / half a hull out: a wide hull cuts the inside corner.
				local bx, by = nx.x - wp.x, nx.y - wp.y
				local legLen = math_sqrt((tx * tx + ty * ty) * (bx * bx + by * by))
				local cosTurn = legLen > 0 and (tx * bx + ty * by) / legLen or 1
				if cosTurn < 0.7 then
					local capU = turnCap / KMH
					local turnIn = math_min(900, (self.TurnRadius or (self.Wheeled and 700 or 300)) * math_sqrt((1 - cosTurn) / (1 + math_max(cosTurn, -0.8))))
					reach = math_max(cosTurn < 0.5 and math_max(120, self.Footprint * 0.45) or reach, turnIn)
					local v = speed / KMH
					if v > capU and dist - reach < (v * v - capU * capU) / (2 * (self.BrakeDecel or 300)) + v * 0.25 then cornerBrake = true end
				end
			end
			-- Reached in height too: a waypoint on the road under a bridge, or on the next level of a ramp, is not reached
			-- from the deck or level above it. The baseplate rides above the ground point a waypoint marks.
			local dz = self.Pos.z - wp.z
			if dist < reach and dz > -WP_BELOW and dz < WP_ABOVE then
				if last then
					if not self.Arrived then
						self:ReportRoute(self.RouteStuck and 0.5 or 1)
						-- How this dupe drives on this map (V.Drive, the roster's drivability): reached a goal with at most
						-- one stall on the way: a good mover. Once per vehicle life (Unit:Unstick reports the poor ones).
						if (self.StuckTotal or 0) <= 1 and not self.DriveNoted and TW.Vehicles.DriveReport then
							self.DriveNoted = true
							TW.Vehicles.DriveReport(self.Entry, 1, "arrived:" .. tostring(self.Id))
						end
					end
					self.Arrived = true
					self.InHold = (self.Order and self.Order.Type ~= "retreat")
				else
					self.PathIdx = self.PathIdx + 1
				end
			end

			local yaw = math_deg(math.atan2(ty, tx))
			if now < self.AvoidUntil then yaw = yaw + self.AvoidBias end
			-- Keep the front to a close visible enemy: when the route leads away from it, back along the route instead of
			-- turning tail. The nose then points opposite the route, and steering inverts while reversing.
			local rev = self:ReverseFacing(yaw, dist) or self:ReverseOut(math_NormalizeAngle(yaw - myYaw), dist)
			local noseYaw = rev and yaw + 180 or yaw
			local err = math_NormalizeAngle(noseYaw - myYaw)
			local absErr = math_abs(err)
			self.SteerErr = err -- for the stall log: a pivot too slow to count as progress

			local pivotAt = tight and 20 or (self.Wheeled and 35 or 55)
			-- W (or S) is pressed once and held; speed is kept with the brake, which costs nothing (owner rule). A brake
			-- overrides steering in ACF's controller but A/D stay held through it (no new press), so a tracked turn that
			-- gathers speed is braked back to turn speed instead of widening into the wall. A car's radius is its steering
			-- lock whatever the speed: braking it mid-turn only straightens it, so only far over the cap.
			local cap
			if absErr > pivotAt then
				turnLeft, turnRight = Steer(self, err, 3, nil, now)
				throttleFwd = not self.CanNeutral -- neutral steer pivots in place only with W and S released
				-- A brake-steer pivot rolls the hull forward round its braked track: with a wall ahead that only pushes the nose
				-- into it (live: a carrier ground a wall at heading 0 with its waypoint at 177). Blocked ahead, it pivots
				-- backwards instead (S, the turn keys mirrored, as when reversing) until it is lined up.
				if throttleFwd and not rev and not self.NoReverse and (self.PivotBack or now - (self.BlockT or -99) < 2) then
					self.PivotBack = true
					throttleFwd, throttleBack = false, true
					turnLeft, turnRight = turnRight, turnLeft
				end
				cap = turnCap
			else
				self.PivotBack = nil
				turnLeft, turnRight = Steer(self, err, tight and 3 or 5, dist, now)
				throttleFwd = true
				cap = tight and 8 or ((last and dist < 700) and 12 or (absErr > 25 and turnCap or 999))
				if rev then cap = math_min(cap, 14) end
				if tipped and absErr > 10 then cap = math_min(cap, turnCap) end
				if self.Closing then cap = math_min(cap, COLUMN_KMH) end
			end
			local board = TW.Lifts and TW.Lifts.Cap and TW.Lifts.Cap(wp, dist)
			if board then cap = math_min(cap, board) end
			-- Brake above the cap until back under CAP_RESUME of it (one brake per slow-down, not a pulse on the cap).
			if speed > cap then self.OverCap = true elseif speed < cap * CAP_RESUME then self.OverCap = false end
			if (self.OverCap or cornerBrake) and not (not tipped and self.Wheeled and (turnLeft or turnRight) and speed < cap * 1.6) then brake = true end
			if rev and throttleFwd then
				-- Driving backwards: throttle back, and brake/car steering turn the nose the other way.
				throttleFwd, throttleBack = false, true
				turnLeft, turnRight = turnRight, turnLeft
			end
			self.WantsMove = throttleFwd or turnLeft or turnRight
		end
	end

	if not (throttleFwd or turnLeft or turnRight or throttleBack) then self.WantsMove = false end
	throttleBack, turnLeft, turnRight, brake = self:ReverseInputs(fwd, throttleBack, turnLeft, turnRight, brake)

	-- Dwell (Units.Dwell): a turn or throttle starts at most once per hold time; letting go is never delayed.
	local turn, thr = turnLeft and 1 or (turnRight and -1 or 0), throttleFwd and 1 or (throttleBack and -1 or 0)
	local nextTurn = Units.Dwell(self.CmdTurn or 0, self.CmdTurnT or -99, turn, now, self.Wheeled and TURN_HOLD_WHEELS or TURN_HOLD)
	if nextTurn ~= (self.CmdTurn or 0) then
		self.CmdTurn, self.CmdTurnT = nextTurn, now
		Units.TurnChanges = (Units.TurnChanges or 0) + 1 -- input changes, for the live report (tw_live_report)
	end
	-- A brake does not release W: ACF's controller lets a held brake override the throttle, so speed control by brake
	-- costs no W press (W stays down while it brakes and pulls away again).
	local nextThr = Units.Dwell(self.CmdThr or 0, self.CmdThrT or -99, thr, now, THROTTLE_HOLD)
	if nextThr ~= (self.CmdThr or 0) then
		self.CmdThr, self.CmdThrT = nextThr, now
		Units.ThrottleChanges = (Units.ThrottleChanges or 0) + 1
	end
	local cmdTurn, cmdThr = self.CmdTurn or 0, self.CmdThr or 0
	self:Act("MoveForward", cmdThr == 1)
	self:Act("MoveBack", cmdThr == -1)
	self:Act("TurnLeft", cmdTurn == 1)
	self:Act("TurnRight", cmdTurn == -1)
	if now < (self.WaterBrakeUntil or 0) then brake = true end -- coasting toward water (Unit:WaterCoast)
	self:Act("Brake", brake)
	self.Braked = brake
end

--- This hull's own driving numbers, measured as it drives (the corner planner in Unit:Drive uses them): BrakeDecel, the
--- u/s2 it slows by while braking, and TurnRadius, the u radius it turns on while a turn is held on the move without
--- the brake (speed over yaw rate, once the turn has been held TURN_SETTLE s: the yaw rate is still building before
--- that). Running averages, clamped to sane ranges; nil until first measured (the planner then assumes 300 u/s2 and a
--- 700 u radius for wheels, 300 u for tracks).
local TURN_SETTLE = 0.6
function Unit:LearnDrive(now)
	local speed, lastT = self.Vel:Length(), self.LearnT
	if lastT and now > lastT then
		local dt = now - lastT
		if self.Braked and self.LearnV and self.LearnV > 50 then
			local decel = (self.LearnV - speed) / dt
			if decel > 0 then self.BrakeDecel = math_min(2000, math_max(50, (self.BrakeDecel or decel) * 0.8 + decel * 0.2)) end
		elseif (self.CmdTurn or 0) ~= 0 and now - (self.CmdTurnT or now) > TURN_SETTLE and speed > 40 and math_abs(self.YawRate or 0) > 3 then
			local radius = speed / math.rad(math_abs(self.YawRate))
			self.TurnRadius = math_min(2000, math_max(30, (self.TurnRadius or radius) * 0.9 + radius * 0.1))
		end
		local hull = Units.HullFor(self.Entry)
		if hull then hull.BrakeDecel, hull.TurnRadius = self.BrakeDecel or hull.BrakeDecel, self.TurnRadius or hull.TurnRadius end
	end
	self.LearnV, self.LearnT = speed, now
end
