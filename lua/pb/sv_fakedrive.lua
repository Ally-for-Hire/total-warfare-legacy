-- Faked drive (pb_fake_drive): PB moves a vehicle itself instead of letting VPhysics drive it, so it cannot wedge,
-- flip, sink or high-centre, and its frozen parts cost no physics. It must look like real driving: speed, acceleration,
-- climbing and turning come from the vehicle's own parts (engine power, mass, tracks or wheels), calibrated by how the
-- dupe really drove, and the hull follows the ground with pitch, roll and a little suspension.
--
-- This file holds the pure model (no engine calls; tests/fakedrive_test.lua): FD.Model builds a vehicle's limits,
-- FD.Step advances one drive step. Units are GMod's: 1 u = 1 inch, speeds in u/s, angles in degrees.

PB = PB or {}
PB.FakeDrive = PB.FakeDrive or {}
local FD = PB.FakeDrive

local G, U_PER_M = 9.81, 39.37
local ETA = 0.7                                  -- engine power that reaches the ground (transmission, slip)
local CRR = { tracked = 0.060, wheeled = 0.020 } -- rolling resistance (tracks: internal losses too)
local MU = { tracked = 0.80, wheeled = 0.70 }    -- grip: caps acceleration, braking and climbing
local DRAG = 5.0                                 -- 0.5 * air density * Cd * frontal area (kg/m) for a tank-sized hull
local VMAX_M = { 2.5, 26 }                       -- top speed range a model may give (m/s; 9-94 km/h)

--- Top speed (m/s) where the power at the ground equals rolling resistance on a grade plus air drag:
--- ETA * P = (Crr cos a + sin a) m g v + DRAG v^3. Newton on v; P in W, M in kg.
local function TopSpeed(P, M, Crr, Grade)
	local Roll = (Crr * math.cos(Grade) + math.sin(Grade)) * M * G
	local V = 10
	for _ = 1, 12 do
		local F = Roll * V + DRAG * V * V * V - ETA * P
		local D = Roll + 3 * DRAG * V * V
		V = math.max(0.1, V - F / D)
	end
	return V
end
FD.TopSpeed = TopSpeed

--- A vehicle's limits from its parts. PowerKW: summed engine peak power (ACF PeakPower), MassKg: whole vehicle,
--- Tracked: drives on tracks (neutral steer), HalfL / HalfW: hull half length and width (u). Learned (optional): the
--- dupe's measured top speed (u/s) and yaw rate (deg/s) from real driving, which pull the prior toward the truth.
function FD.Model(PowerKW, MassKg, Tracked, HalfL, HalfW, Learned)
	local Kind = Tracked and "tracked" or "wheeled"
	local P, M = math.max(1, (PowerKW or 0) * 1000), math.max(500, MassKg or 0)
	local Vmax = math.min(VMAX_M[2], math.max(VMAX_M[1], TopSpeed(P, M, CRR[Kind], 0)))
	local Mo = { Kind = Kind, P = P, M = M, Crr = CRR[Kind], Mu = MU[Kind], HalfL = HalfL or 120, HalfW = HalfW or 70 }
	Mo.Vmax = Vmax * U_PER_M
	-- Steepest grade it can climb at all: grip, and enough power to hold 1.5 m/s on it.
	local GripMax = math.atan(Mo.Mu)
	local Lo, Hi = 0, GripMax
	for _ = 1, 20 do
		local Mid = (Lo + Hi) / 2
		if TopSpeed(P, M, Mo.Crr, Mid) >= 1.5 then Lo = Mid else Hi = Mid end
	end
	Mo.ClimbDeg = math.deg(Lo)
	-- Turning: tracks pivot (slower for a heavy, weak hull); wheels turn on a circle, faster with speed up to a cap.
	local PW = P / M -- W/kg
	Mo.PivotDps = Tracked and math.min(45, math.max(12, 6 + 1.6 * PW)) or 0
	Mo.TurnRadius = Tracked and 0 or math.max(250, HalfL * 3.2)
	if Learned then
		if Learned.Vmax and Learned.Vmax > 0 then Mo.Vmax = 0.3 * Mo.Vmax + 0.7 * Learned.Vmax end
		if Learned.Yaw and Learned.Yaw > 0 and Tracked then Mo.PivotDps = 0.3 * Mo.PivotDps + 0.7 * Learned.Yaw end
	end
	return Mo
end

--- Acceleration available at speed V (u/s) on grade A (radians, uphill positive), u/s^2: the lesser of grip and power,
--- minus rolling resistance, gravity along the slope and drag.
function FD.Accel(Mo, V, A)
	local Vm = math.max(1.5, math.abs(V) / U_PER_M)
	local Push = math.min(Mo.Mu * G * math.cos(A), ETA * Mo.P / (Mo.M * Vm))
	local Resist = Mo.Crr * G * math.cos(A) + G * math.sin(A) + DRAG * Vm * Vm / Mo.M
	return (Push - Resist) * U_PER_M
end

local function Clamp(X, A, B) return X < A and A or (X > B and B or X) end
local function Approach(X, To, Rate, Dt)
	local K = math.min(1, Rate * Dt)
	return X + (To - X) * K
end

--- One drive step. S = { X, Y, Z, Yaw, V, P, R, PitchV } (P/R: pitch and roll in degrees), In = { Throttle -1..1,
--- Steer -1..1 (left positive) }, Ground(X, Y) -> height or nil. Returns S changed in place and the pitch/roll target.
--- Grade comes from the ground under the hull's four corners; pitch and roll follow it through a spring (suspension),
--- with squat under acceleration and dive under braking.
function FD.Step(Mo, S, In, Dt, Ground)
	local Rad = math.rad(S.Yaw)
	local C, Sn = math.cos(Rad), math.sin(Rad)
	local L, W = Mo.HalfL, Mo.HalfW
	local Zf = Ground(S.X + C * L, S.Y + Sn * L) or S.Z
	local Zb = Ground(S.X - C * L, S.Y - Sn * L) or S.Z
	local Zl = Ground(S.X - Sn * W, S.Y + C * W) or S.Z
	local Zr = Ground(S.X + Sn * W, S.Y - C * W) or S.Z
	local PitchT = math.deg(math.atan2(Zf - Zb, 2 * L)) -- nose up positive
	local RollT = math.deg(math.atan2(Zl - Zr, 2 * W))  -- left side up positive
	local Grade = math.rad(PitchT)
	-- Speed: throttle asks for a share of top speed; the model decides how fast it gets there.
	local Thr = Clamp(In.Throttle or 0, -1, 1)
	local Want = Thr * (Thr >= 0 and Mo.Vmax or Mo.Vmax * 0.4)
	local Climb = math.abs(PitchT) > Mo.ClimbDeg and PitchT * (Thr >= 0 and 1 or -1) > 0
	if Climb then Want = 0 end -- too steep this way: it cannot climb it
	local V0 = S.V
	local A = FD.Accel(Mo, V0, Thr >= 0 and Grade or -Grade)
	local Brake = Mo.Mu * G * U_PER_M
	if Want > V0 then S.V = math.min(Want, V0 + math.max(0, A) * Dt)
	else S.V = math.max(Want, V0 - Brake * Dt) end
	-- Heading: tracks pivot at their rate (slower while moving fast); wheels turn on their circle (none standing still).
	local Steer = Clamp(In.Steer or 0, -1, 1)
	local YawRate
	if Mo.Kind == "tracked" then
		YawRate = Mo.PivotDps * (1 - 0.5 * math.min(1, math.abs(S.V) / Mo.Vmax))
	else
		YawRate = math.deg(math.abs(S.V) / Mo.TurnRadius)
	end
	S.Yaw = (S.Yaw + Steer * YawRate * Dt) % 360
	Rad = math.rad(S.Yaw)
	S.X, S.Y = S.X + math.cos(Rad) * S.V * Dt, S.Y + math.sin(Rad) * S.V * Dt
	S.Z = Ground(S.X, S.Y) or S.Z
	-- Suspension: pitch and roll chase the ground; acceleration squats the rear (nose up), braking dives it.
	local Acc = (S.V - V0) / math.max(Dt, 1e-3) / U_PER_M -- m/s^2
	local Squat = Clamp(Acc * 0.35, -2.5, 2.5)
	S.P = Approach(S.P or PitchT, PitchT + Squat, 6, Dt)
	S.R = Approach(S.R or RollT, RollT, 6, Dt)
	return S, PitchT, RollT
end
