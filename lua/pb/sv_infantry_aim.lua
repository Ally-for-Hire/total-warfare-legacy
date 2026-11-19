-- Pure maths for infantry anti-armour / anti-air missiles: intercept lead, attack profile waypoints and target choice.
-- No engine calls (only Vector arithmetic), so tests/run_tests.lua checks it headless.

PB.ATAim = PB.ATAim or {}
local Aim = PB.ATAim
local sqrt, min, max = math.sqrt, math.min, math.max

--- Time for a missile at speed S to meet a target at relative position R moving at V (constant velocity), or nil.
function Aim.Intercept(Rx, Ry, Rz, Vx, Vy, Vz, S)
	local A = Vx * Vx + Vy * Vy + Vz * Vz - S * S
	local B = 2 * (Rx * Vx + Ry * Vy + Rz * Vz)
	local C = Rx * Rx + Ry * Ry + Rz * Rz
	if math.abs(A) < 1e-6 then
		if B >= 0 then return nil end
		return -C / B
	end
	local Disc = B * B - 4 * A * C
	if Disc < 0 then return nil end
	local Q = sqrt(Disc)
	local T1, T2 = (-B - Q) / (2 * A), (-B + Q) / (2 * A)
	if T1 > T2 then T1, T2 = T2, T1 end
	if T1 > 0 then return T1 end
	if T2 > 0 then return T2 end
end

--- Where to point now so a missile at Speed meets the target; falls back to the target itself when it cannot catch it.
--- Returns the point and the time to go (seconds, capped at MaxT).
function Aim.LeadPoint(From, TPos, TVel, Speed, MaxT)
	local T = Aim.Intercept(TPos.x - From.x, TPos.y - From.y, TPos.z - From.z, TVel.x, TVel.y, TVel.z, Speed)
	if not T then
		local D = sqrt((TPos.x - From.x) ^ 2 + (TPos.y - From.y) ^ 2 + (TPos.z - From.z) ^ 2)
		return TPos, min(D / Speed, MaxT)
	end
	T = min(T, MaxT)
	return Vector(TPos.x + TVel.x * T, TPos.y + TVel.y * T, TPos.z + TVel.z * T), T
end

Aim.DIVE = 700 -- horizontal distance (units) at which a top-attack missile stops climbing and dives

--- The point a missile flies at. "top" climbs above the target until close, then dives onto the thin roof armour.
function Aim.Waypoint(MPos, Goal, Profile)
	if Profile ~= "top" then return Goal end
	local H = sqrt((Goal.x - MPos.x) ^ 2 + (Goal.y - MPos.y) ^ 2)
	if H <= Aim.DIVE then return Goal end
	return Vector(Goal.x, Goal.y, Goal.z + max(250, min(H * 0.35, 800)))
end

-- Missiles one target is expected to need (heavier armour needs a second hit more often).
local NEED = { MBT = 2, SPG = 2 }
function Aim.Need(Role) return NEED[Role] or 1 end

--- Target score: valuable, lonely, close targets first; focus fire until the expected need is met, then avoid overkill.
--- T = { Value = points, Dist = units, Range = units, Escorts = friendly units near it, Incoming = missiles on the way, Need }
function Aim.Score(T)
	if T.Dist > T.Range then return 0 end
	local Value = max(T.Value or 0, 1)
	local Lone = 1 / (1 + (T.Escorts or 0) * 0.6)
	local Near = 1 - 0.5 * T.Dist / T.Range
	local Inc, Need = T.Incoming or 0, T.Need or 1
	local Focus = Inc < Need and (1 + 0.5 * Inc) or 0.2
	return Value * Lone * Near * Focus
end

-- Cadence options for the adaptive AT cooldown (PB.Adapt context "cd:<armor|light|air>").
Aim.CADENCE = { { Key = "quick", Prior = 0.5, F = 0.6 }, { Key = "normal", Prior = 0.55, F = 1 }, { Key = "patient", Prior = 0.45, F = 1.6 } }
local CadF = {}
for _, C in ipairs(Aim.CADENCE) do CadF[C.Key] = C.F end
--- Seconds until a soldier fires again: base cooldown x adaptive cadence x target value (dear targets get it sooner).
function Aim.Cooldown(Base, CadKey, Value)
	return Base * (CadF[CadKey] or 1) * math.Clamp((150 / math.max(Value or 150, 1)) ^ 0.25, 0.75, 1.3)
end

-- Light/fast vehicles out-range a squad that closes in (MATCHUPS round 3): against them the AT soldier launches at the
-- longest reach on first sight and hunts from it. Armour keeps the adaptive near/mid/far choice. Role nil = unknown = armour.
Aim.LIGHT_REACH, Aim.FAST = 1.5, 250 -- x pb_at_range; u/s of ground speed that counts as fast
function Aim.IsLight(Role) return Role ~= nil and Role ~= "MBT" and Role ~= "SPG" end
--- Launch range against a target of Role: MaxRange x the adaptive range factor for armour, x LIGHT_REACH for the rest.
function Aim.LaunchRange(MaxRange, Role, RangeF) return MaxRange * (Aim.IsLight(Role) and Aim.LIGHT_REACH or RangeF or 0.8) end
--- Hunt standoff: half the launch range against armour, just inside the light reach against light vehicles.
function Aim.Standoff(MaxRange, Role) return MaxRange * (Aim.IsLight(Role) and Aim.LIGHT_REACH * 0.85 or 0.5) end
--- "fast" or "slow" from a velocity (horizontal speed), for the pack launcher choice.
function Aim.SpeedCtx(V) return V and (V.x * V.x + V.y * V.y) > Aim.FAST * Aim.FAST and "fast" or "slow" end
--- The general's threat picture (Intel threats: { Cls, Cost }) -> "light" when light vehicles are most of the hostile
--- vehicle cost, "armor" when armour/artillery are, nil when no vehicle is known (infantry does not count).
function Aim.ThreatMix(Threats)
	local Light, All = 0, 0
	for _, T in ipairs(Threats or {}) do
		if T.Cls ~= "inf" then
			local C = max(tonumber(T.Cost) or 0, 0)
			All = All + C
			if T.Cls == "light" then Light = Light + C end
		end
	end
	if All <= 0 then return nil end
	return Light * 2 >= All and "light" or "armor"
end
