-- Faked drive (pb_fake_drive): PB moves a vehicle itself instead of letting VPhysics drive it, so it cannot wedge,
-- flip, sink or high-centre, and its frozen parts cost no physics. It must look like real driving: speed, acceleration,
-- climbing and turning come from the vehicle's own parts (engine power, mass, tracks or wheels), calibrated by how the
-- dupe really drove, and the hull follows the ground with pitch, roll and a little suspension.
--
-- The model (FD.Model, FD.Accel, FD.Step) is pure (no engine calls; dev/tests/fakedrive_test.lua). The Unit methods at the
-- bottom take a vehicle over: its free parts are frozen and placed every drive step from offsets read once; parented
-- parts follow their parents. Units are GMod's: 1 u = 1 inch, speeds in u/s, angles in degrees.
-- Naming: SCREAMING_SNAKE constants, PascalCase for state outside this scope and functions with side effects, camelCase
-- for locals and parameters.

if not PB.Carry and include then include("pb/sv_carry.lua") end -- a Lua refresh can load this before the carry helpers
PB = PB or {}
PB.FakeDrive = PB.FakeDrive or {}
local FD = PB.FakeDrive

local GRAVITY, U_PER_M = 9.81, 39.37
local ETA = 0.7                                  -- engine power that reaches the ground (transmission, slip)
local CRR = { tracked = 0.060, wheeled = 0.020 } -- rolling resistance (tracks: internal losses too)
local MU = { tracked = 0.80, wheeled = 0.70 }    -- grip: caps acceleration, braking and climbing
local DRAG = 5.0                                 -- 0.5 * air density * Cd * frontal area (kg/m) for a tank-sized hull
local VMAX_MIN, VMAX_MAX = 2.5, 26               -- top speed range a model may give (m/s; 9-94 km/h)

--- Top speed (m/s) where the power at the ground equals rolling resistance on a grade plus air drag:
--- ETA * P = (Crr cos a + sin a) m g v + DRAG v^3. Newton on v; power in W, mass in kg.
local function topSpeed(power, mass, crr, grade)
	local roll = (crr * math.cos(grade) + math.sin(grade)) * mass * GRAVITY
	local speed = 10
	for _ = 1, 12 do
		local residual = roll * speed + DRAG * speed * speed * speed - ETA * power
		local slope = roll + 3 * DRAG * speed * speed
		speed = math.max(0.1, speed - residual / slope)
	end
	return speed
end
FD.TopSpeed = topSpeed

--- A vehicle's limits from its parts. powerKw: summed engine peak power (ACF PeakPower), massKg: whole vehicle,
--- tracked: drives on tracks (neutral steer), halfL / halfW: hull half length and width (u). learned (optional): the
--- dupe's measured top speed (u/s), pivot rate (deg/s) and turning circle (u) from real driving (PB.Units.Hull), which
--- pull the prior toward the truth; also its low-speed acceleration (u/s2) and the steepest grade it held (deg).
function FD.Model(powerKw, massKg, tracked, halfL, halfW, learned)
	local kind = tracked and "tracked" or "wheeled"
	local power, mass = math.max(1, (powerKw or 0) * 1000), math.max(500, massKg or 0)
	local vmax = math.min(VMAX_MAX, math.max(VMAX_MIN, topSpeed(power, mass, CRR[kind], 0)))
	local model = { Kind = kind, P = power, M = mass, Crr = CRR[kind], Mu = MU[kind], HalfL = halfL or 120, HalfW = halfW or 70 }
	model.Vmax = vmax * U_PER_M
	-- Steepest grade it can climb at all: grip, and enough power to hold 1.5 m/s on it.
	local lo, hi = 0, math.atan(model.Mu)
	for _ = 1, 20 do
		local mid = (lo + hi) / 2
		if topSpeed(power, mass, model.Crr, mid) >= 1.5 then lo = mid else hi = mid end
	end
	model.ClimbDeg = math.deg(lo)
	-- Turning: tracks pivot (slower for a heavy, weak hull); wheels turn on a circle, faster with speed.
	local powerPerKg = power / mass
	model.PivotDps = tracked and math.min(45, math.max(12, 6 + 1.6 * powerPerKg)) or 0
	model.TurnRadius = tracked and 0 or math.max(250, model.HalfL * 3.2)
	if learned then
		if learned.Climb and learned.Climb > model.ClimbDeg then model.ClimbDeg = learned.Climb end -- seen climbing it
		if learned.Vmax and learned.Vmax > 0 then model.Vmax = 0.3 * model.Vmax + 0.7 * learned.Vmax end
		if learned.Yaw and learned.Yaw > 0 and tracked then model.PivotDps = 0.3 * model.PivotDps + 0.7 * learned.Yaw end
		if learned.TurnRadius and learned.TurnRadius > 0 and not tracked then model.TurnRadius = 0.3 * model.TurnRadius + 0.7 * learned.TurnRadius end
		-- Measured low-speed acceleration: the drive force is scaled so the model gives it at 20 % of top speed.
		if learned.Accel and learned.Accel > 0 then
			local speedMs = math.max(1.5, model.Vmax * 0.2 / U_PER_M)
			local push = math.min(model.Mu * GRAVITY, ETA * model.P / (model.M * speedMs))
			local resist = model.Crr * GRAVITY + DRAG * speedMs * speedMs / model.M
			model.PushScale = math.Clamp(learned.Accel / U_PER_M + resist, push * 0.3, push * 3) / push
		end
	end
	return model
end

--- Acceleration available at speed v (u/s) on grade a (radians, uphill positive), u/s^2: the lesser of grip and power,
--- minus rolling resistance, gravity along the slope and drag.
function FD.Accel(model, v, a)
	local speedMs = math.max(1.5, math.abs(v) / U_PER_M)
	local push = math.min(model.Mu * GRAVITY * math.cos(a), ETA * model.P / (model.M * speedMs)) * (model.PushScale or 1)
	local resist = model.Crr * GRAVITY * math.cos(a) + GRAVITY * math.sin(a) + DRAG * speedMs * speedMs / model.M
	return (push - resist) * U_PER_M
end

local function clamp(x, lo, hi) return x < lo and lo or (x > hi and hi or x) end
local function approach(x, to, rate, dt) return x + (to - x) * math.min(1, rate * dt) end

--- One drive step. state = { X, Y, Z, Yaw, V, P, R } (P/R: pitch and roll in degrees, nose up / left side up
--- positive), input = { Throttle -1..1, Steer -1..1 (left positive) }, ground(x, y) -> height or nil. Changes state in
--- place; returns it with the ground's pitch and roll, and whether the ground stopped the move. Grade comes from the ground under the hull's four corners;
--- pitch and roll follow it through a spring (suspension), with squat under acceleration and dive under braking.
-- A move whose ground is not found, or lies further down than a climbable slope over the move (the trace started inside
-- a hill, went through its displacement from below and found a floor under the map), is refused: the hull stops.
local STEP_UP, SLOPE_UP = 48, 0.75
function FD.Step(model, state, input, dt, ground)
	local rad = math.rad(state.Yaw)
	local cosYaw, sinYaw = math.cos(rad), math.sin(rad)
	local halfL, halfW = model.HalfL, model.HalfW
	local zFront = ground(state.X + cosYaw * halfL, state.Y + sinYaw * halfL) or state.Z
	local zBack = ground(state.X - cosYaw * halfL, state.Y - sinYaw * halfL) or state.Z
	local zLeft = ground(state.X - sinYaw * halfW, state.Y + cosYaw * halfW) or state.Z
	local zRight = ground(state.X + sinYaw * halfW, state.Y - cosYaw * halfW) or state.Z
	local pitchT = math.deg(math.atan2(zFront - zBack, 2 * halfL))
	local rollT = math.deg(math.atan2(zLeft - zRight, 2 * halfW))
	-- Speed: throttle asks for a share of top speed; the model decides how fast it gets there.
	local thr = clamp(input.Throttle or 0, -1, 1)
	local want = thr * (thr >= 0 and model.Vmax or model.Vmax * 0.4)
	if math.abs(pitchT) > model.ClimbDeg and pitchT * (thr >= 0 and 1 or -1) > 0 then want = 0 end -- too steep this way
	local v0 = state.V
	local a = FD.Accel(model, v0, math.rad(thr >= 0 and pitchT or -pitchT))
	local brake = model.Mu * GRAVITY * U_PER_M
	if want > v0 then state.V = math.min(want, v0 + math.max(0, a) * dt)
	else state.V = math.max(want, v0 - brake * dt) end
	-- Heading: tracks pivot at their rate (slower while moving fast); wheels turn on their circle (none standing still).
	local yawRate
	if model.Kind == "tracked" then yawRate = model.PivotDps * (1 - 0.5 * math.min(1, math.abs(state.V) / model.Vmax))
	else yawRate = math.deg(math.abs(state.V) / model.TurnRadius) end
	state.Yaw = (state.Yaw + clamp(input.Steer or 0, -1, 1) * yawRate * dt) % 360
	rad = math.rad(state.Yaw)
	local step = state.V * dt
	local x, y = state.X + math.cos(rad) * step, state.Y + math.sin(rad) * step
	local z = ground(x, y) -- sampled from the old centre: the trace starts high enough for a slope over the move
	local blocked = not z or z < state.Z - STEP_UP - math.abs(step) * SLOPE_UP
	if blocked then state.V = 0 else state.X, state.Y, state.Z = x, y, z end
	-- Suspension: pitch and roll chase the ground; acceleration squats the rear (nose up), braking dives it.
	local acc = (state.V - v0) / math.max(dt, 1e-3) / U_PER_M
	state.P = approach(state.P or pitchT, pitchT + clamp(acc * 0.35, -2.5, 2.5), 6, dt)
	state.R = approach(state.R or rollT, rollT, 6, dt)
	return state, pitchT, rollT, blocked
end

-- Taking a vehicle over (server, with the unit code loaded) ----------------------------------------------------------

-- [dupe id] = { Vmax, Yaw, BrakeDecel, TurnRadius }: PB.Units.Hull, filled by Unit:LearnDrive while it drove on real physics.
FD.Learned = PB.Units and PB.Units.Hull or FD.Learned or {}

local Units = PB.Units
local Unit = Units and Units.Meta
-- Physics LOD (pb_fake_drive_unseen, on by default): VPhysics is most of a vehicle's cost and only matters while a human
-- can see it. Seen = a human within SEEN_NEAR, or within SEEN_FAR inside their view cone (half-angle acos(SEEN_COS))
-- with no world brush in between (one trace). Unseen for HIDE_AFTER s: PB drives it; seen again: back on physics.
local SEEN_NEAR2, SEEN_FAR2, SEEN_COS, HIDE_AFTER = 3000 * 3000, 30000 * 30000, 0.45, 3
local SeenData = { output = {}, mask = MASK_SOLID_BRUSHONLY }
local SeenEnd = Vector and Vector() or {}

--- True when a living human could see the point (px, py, pz): within near2 of their eye always; within far2 when closer
--- than open2 or inside their view cone (cos: of its half-angle), with no world brush in between (one trace). The one
--- sight test of PB's LODs: vehicle physics (FD.Seen) and soldier animation (pb_soldier.lua).
function PB.HumanSees(px, py, pz, near2, far2, cosHalf, open2)
	for _, human in ipairs(player.GetHumans()) do
		if human:Alive() then
			local eye = human:EyePos()
			local dx, dy, dz = px - eye.x, py - eye.y, pz - eye.z
			local distSqr = dx * dx + dy * dy + dz * dz
			if distSqr < near2 then return true end
			if distSqr < far2 then
				local aim = human:GetAimVector()
				if distSqr < open2 or (aim.x * dx + aim.y * dy + aim.z * dz) > cosHalf * math.sqrt(distSqr) then
					if SeenEnd.SetUnpacked then SeenEnd:SetUnpacked(px, py, pz) else SeenEnd.x, SeenEnd.y, SeenEnd.z = px, py, pz end
					SeenData.start, SeenData.endpos = eye, SeenEnd
					if not util.TraceLine(SeenData).Hit then return true end
				end
			end
		end
	end
	return false
end

--- True when some human could see a vehicle at Pos (a table or Vector with x, y, z).
function FD.Seen(pos) return PB.HumanSees(pos.x, pos.y, pos.z + 60, SEEN_NEAR2, SEEN_FAR2, SEEN_COS, 0) end

--- Whether PB should drive a vehicle (mode: 0 physics, 1 always PB (pb_fake_drive), 2 PB while unseen
--- (pb_fake_drive_unseen); lastSeen: when a human last could see it, nil before the
--- first look).
function FD.WantFake(mode, lastSeen, now)
	if mode == 1 then return true end
	if mode ~= 2 or not lastSeen then return false end
	return now - lastSeen > HIDE_AFTER
end

-- Ground under a faked hull. The trace starts a climbable step above the hull's own ground, plus what a 37 degree slope
-- rises over the sample's distance from the hull centre (its corners): starting higher put vehicles under an overpass or
-- in a building's shadow onto the deck or roof above (bigcity). Brushes only, so the vehicle's own parts are never hit.
local DROP = 900
local GroundTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local GroundFrom, GroundTo = Vector and Vector() or {}, Vector and Vector() or {}
local function SetVec(vec, x, y, z) if vec.SetUnpacked then vec:SetUnpacked(x, y, z) else vec.x, vec.y, vec.z = x, y, z end end

--- Ground height at (x, y) for a hull standing on refZ, the sample dist u from its centre; nil when none is found.
function FD.Ground(x, y, refZ, dist)
	local top = refZ + STEP_UP + dist * SLOPE_UP
	SetVec(GroundFrom, x, y, top)
	SetVec(GroundTo, x, y, top - DROP)
	GroundTr.start, GroundTr.endpos = GroundFrom, GroundTo
	local tr = util.TraceLine(GroundTr)
	return tr.Hit and not tr.StartSolid and tr.HitPos.z or nil
end

-- Hull points (along, across) as shares of half length and half width: corners and side middles.
local HULL_POINTS = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local LIFT_MAX, LIFT_PAD = 200, 6
--- How deep the faked hull sits in the ground: the most the ground under its corners and side middles rises above the
--- hull's plane (it is placed by the ground under its centre, its pitch and roll lag behind). 0 when clear.
function FD.Buried(state, halfL, halfW, ground)
	local rad = math.rad(state.Yaw)
	local cosYaw, sinYaw = math.cos(rad), math.sin(rad)
	local tanP, tanR = math.tan(math.rad(state.P or 0)), math.tan(math.rad(state.R or 0))
	local deepest = 0
	for _, point in ipairs(HULL_POINTS) do
		local along, across = point[1] * halfL, point[2] * halfW -- across: left positive
		local z = ground(state.X + cosYaw * along - sinYaw * across, state.Y + sinYaw * along + cosYaw * across)
		if z then deepest = math.max(deepest, z - (state.Z + along * tanP + across * tanR)) end
	end
	return math.min(deepest, LIFT_MAX)
end

if not (Unit and SERVER) then return end

local platePos, plateAng = Vector(), Angle()

local SEEN_EVERY = 1 -- s between two looks for one vehicle

--- Whether PB drives this vehicle now (pb_fake_drive always; pb_fake_drive_unseen while no human can see it, looked at
--- once a second). Without a unit: whether PB drives every vehicle.
function FD.Enabled(unit, now)
	local cv = PB.CV
	local mode = (cv and cv.FakeDrive and cv.FakeDrive:GetBool()) and 1 or (cv and cv.FakeUnseen and cv.FakeUnseen:GetBool()) and 2 or 0
	if mode ~= 2 or not unit then return mode == 1 end
	if now >= (unit.SeenCheckAt or 0) then
		unit.SeenCheckAt = now + SEEN_EVERY * (0.8 + math.random() * 0.4)
		if not unit.LastSeen or FD.Seen(unit.Pos) then unit.LastSeen = now end
	end
	return FD.WantFake(mode, unit.LastSeen, now)
end

--- Builds this vehicle's model from its contraption: summed engine peak power, its mass, tracks or wheels.
function Unit:FakeModel()
	local con = IsValid(self.Ctrl) and self.Ctrl:CFW_GetContraption()
	local powerKw = 0
	for engine in pairs(con and con.entsbyclass and con.entsbyclass.acf_engine or {}) do
		if IsValid(engine) then powerKw = powerKw + (tonumber(engine.PeakPower) or 0) end
	end
	local halfL = math.max(80, (self.Footprint or 150) * 0.5)
	return FD.Model(powerKw, self.MassNow or 20000, not self.Wheeled, halfL, self.HalfW or halfL * 0.6, FD.Learned[self.Entry and self.Entry.ID])
end

--- Takes the vehicle over: freezes its free parts and records each one's offset from the baseplate (read once).
function Unit:FakeBegin(now)
	local bp = self.Baseplate
	if self.Fake or self.Inserted or not IsValid(bp) then return false end
	local pos, ang = bp:GetPos(), bp:GetAngles()
	local groundZ = Units.GroundAt(pos.x, pos.y, pos.z)
	if not groundZ then return false end
	local set = PB.Carry.Begin(self.Ents)
	for _, part in ipairs(set) do
		part.Pos, part.Ang = WorldToLocal(part.E:GetPos(), part.E:GetAngles(), pos, ang)
	end
	local state = { X = pos.x, Y = pos.y, Z = groundZ, Yaw = ang.y, V = 0, P = -ang.p, R = ang.r }
	self.FakeSet, self.FakeState, self.FakeRide, self.FakeT = set, state, pos.z - groundZ, now
	self.FakeModelData = self:FakeModel()
	-- Keep the speed it had: starting from 0 stopped a vehicle dead the moment nobody could see it.
	local vmax = self.FakeModelData.Vmax
	state.V = math.Clamp(bp:GetVelocity():Dot(bp:GetForward()), -0.4 * vmax, vmax)
	local rad = math.rad(state.Yaw)
	self.FakeVel = Vector(math.cos(rad) * state.V, math.sin(rad) * state.V, 0)
	self.FakeGround = function(x, y)
		local dx, dy = x - state.X, y - state.Y
		return FD.Ground(x, y, state.Z, math.sqrt(dx * dx + dy * dy))
	end
	self.TestUntil = nil -- the physics self-test means nothing for a vehicle PB moves
	self.Fake = true
	return true
end

--- Hands the vehicle back to physics (seen again, death, the setting turned off): parts unfrozen where they stand, moving.
--- A hull that sank into a slope or a dip while faked is lifted clear first: unfrozen inside the ground, physics threw it.
function Unit:FakeEnd()
	if not self.Fake then return end
	self.Fake = false
	local state, model = self.FakeState, self.FakeModelData
	local buried = state and model and self.FakeGround and FD.Buried(state, model.HalfL, model.HalfW, self.FakeGround) or 0
	if buried > 0 then
		for _, part in ipairs(self.FakeSet or {}) do
			if IsValid(part.E) then part.E:SetPos(part.E:GetPos() + Vector(0, 0, buried + LIFT_PAD)) end
		end
	end
	PB.Carry.End(self.FakeSet, self.FakeVel) -- physics carries on at PB's speed, no dead stop
	self.FakeSet, self.FakeState = nil, nil
end

--- One faked drive step from the drive brain's commands (CmdThr, CmdTurn): the model moves the state, a wall or unit
--- the probe saw ahead or water stops it, and every free part is placed with the hull's pitch and roll.
function Unit:FakeStep(now)
	if now >= (self.FakeModelAt or 0) then -- mass settles after the paste and parts get shot off: refresh the limits
		self.FakeModelData, self.FakeModelAt = self:FakeModel(), now + 5
	end
	local state, model = self.FakeState, self.FakeModelData
	local dt = math.min(0.3, now - (self.FakeT or now))
	self.FakeT = now
	if dt <= 0 then return end
	local thr, turn = self.CmdThr or 0, self.CmdTurn or 0
	if thr > 0 and self.BlockT and now - self.BlockT < 0.5 then thr = 0 state.V = math.min(state.V, 30) end
	local oldX, oldY, oldZ = state.X, state.Y, state.Z
	local _, _, _, blocked = FD.Step(model, state, { Throttle = thr, Steer = turn }, dt, self.FakeGround)
	if blocked then self.BlockT = now end
	if not self.Amphibious and Units.Wet(state.X, state.Y, state.Z) then
		state.X, state.Y, state.Z, state.V = oldX, oldY, oldZ, 0
	end
	platePos:SetUnpacked(state.X, state.Y, state.Z + self.FakeRide)
	plateAng.p, plateAng.y, plateAng.r = -state.P, state.Yaw, state.R
	for _, part in ipairs(self.FakeSet) do
		local ent = part.E
		if IsValid(ent) then
			local worldPos, worldAng = LocalToWorld(part.Pos, part.Ang, platePos, plateAng)
			ent:SetPos(worldPos)
			ent:SetAngles(worldAng)
		end
	end
	local rad = math.rad(state.Yaw)
	self.FakeVel:SetUnpacked(math.cos(rad) * state.V, math.sin(rad) * state.V, 0)
end
