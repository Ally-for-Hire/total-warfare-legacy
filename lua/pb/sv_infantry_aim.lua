-- Pure maths for infantry anti-armour / anti-air missiles: intercept lead, attack profile waypoints and target choice.
-- No engine calls (only Vector arithmetic), so dev/tests/run_tests.lua checks it headless.

PB.ATAim = PB.ATAim or {}
local Aim = PB.ATAim
local sqrt, min, max = math.sqrt, math.min, math.max

--- Time for a missile at speed S to meet a target at relative position R moving at V (constant velocity), or nil.
function Aim.Intercept(rx, ry, rz, vx, vy, vz, s)
	local a = vx * vx + vy * vy + vz * vz - s * s
	local b = 2 * (rx * vx + ry * vy + rz * vz)
	local c = rx * rx + ry * ry + rz * rz
	if math.abs(a) < 1e-6 then
		if b >= 0 then return nil end
		return -c / b
	end
	local disc = b * b - 4 * a * c
	if disc < 0 then return nil end
	local q = sqrt(disc)
	local t1, t2 = (-b - q) / (2 * a), (-b + q) / (2 * a)
	if t1 > t2 then t1, t2 = t2, t1 end
	if t1 > 0 then return t1 end
	if t2 > 0 then return t2 end
end

--- Where to point now so a missile at Speed meets the target; falls back to the target itself when it cannot catch it.
--- Returns the point and the time to go (seconds, capped at MaxT).
function Aim.LeadPoint(from, tPos, tVel, speed, maxT)
	local t = Aim.Intercept(tPos.x - from.x, tPos.y - from.y, tPos.z - from.z, tVel.x, tVel.y, tVel.z, speed)
	if not t then
		local d = sqrt((tPos.x - from.x) ^ 2 + (tPos.y - from.y) ^ 2 + (tPos.z - from.z) ^ 2)
		return tPos, min(d / speed, maxT)
	end
	t = min(t, maxT)
	return Vector(tPos.x + tVel.x * t, tPos.y + tVel.y * t, tPos.z + tVel.z * t), t
end

Aim.DIVE = 700 -- horizontal distance (units) at which a top-attack missile stops climbing and dives

--- The point a missile flies at. "top" climbs above the target until close, then dives onto the thin roof armour.
function Aim.Waypoint(mPos, goal, profile)
	if profile ~= "top" then return goal end
	local h = sqrt((goal.x - mPos.x) ^ 2 + (goal.y - mPos.y) ^ 2)
	if h <= Aim.DIVE then return goal end
	return Vector(goal.x, goal.y, goal.z + max(250, min(h * 0.35, 800)))
end

-- Missiles one target is expected to need (heavier armour needs a second hit more often).
local NEED = { MBT = 2, SPG = 2 }
function Aim.Need(role) return NEED[role] or 1 end

--- Target score: valuable, lonely, close targets first; focus fire until the expected need is met, then avoid overkill.
--- T = { Value = points, Dist = units, Range = units, Escorts = friendly units near it, Incoming = missiles on the way, Need }
function Aim.Score(t)
	if t.Dist > t.Range then return 0 end
	local value = max(t.Value or 0, 1)
	local lone = 1 / (1 + (t.Escorts or 0) * 0.6)
	local near = 1 - 0.5 * t.Dist / t.Range
	local inc, need = t.Incoming or 0, t.Need or 1
	local focus = inc < need and (1 + 0.5 * inc) or 0.2
	return value * lone * near * focus
end

-- Cadence options for the adaptive AT cooldown (PB.Adapt context "cd:<armor|light|air>").
Aim.CADENCE = { { Key = "quick", Prior = 0.5, F = 0.6 }, { Key = "normal", Prior = 0.55, F = 1 }, { Key = "patient", Prior = 0.45, F = 1.6 } }
local CadF = {}
for _, C in ipairs(Aim.CADENCE) do CadF[C.Key] = C.F end
--- Seconds until a soldier fires again: base cooldown x adaptive cadence x target value (dear targets get it sooner).
function Aim.Cooldown(base, cadKey, value)
	return base * (CadF[cadKey] or 1) * math.Clamp((150 / math.max(value or 150, 1)) ^ 0.25, 0.75, 1.3)
end

-- Light/fast vehicles out-range a squad that closes in (MATCHUPS round 3): against them the AT soldier launches at the
-- longest reach on first sight and hunts from it. Armour keeps the adaptive near/mid/far choice. Role nil = unknown = armour.
Aim.LIGHT_REACH, Aim.FAST = 1.5, 250 -- x pb_at_range; u/s of ground speed that counts as fast
function Aim.IsLight(role) return role ~= nil and role ~= "MBT" and role ~= "SPG" end
--- Launch range against a target of Role: MaxRange x the adaptive range factor for armour, x LIGHT_REACH for the rest.
function Aim.LaunchRange(maxRange, role, rangeF) return maxRange * (Aim.IsLight(role) and Aim.LIGHT_REACH or rangeF or 0.8) end
--- Hunt standoff: half the launch range against armour, just inside the light reach against light vehicles.
function Aim.Standoff(maxRange, role) return maxRange * (Aim.IsLight(role) and Aim.LIGHT_REACH * 0.85 or 0.5) end
--- "fast" or "slow" from a velocity (horizontal speed), for the pack launcher choice.
function Aim.SpeedCtx(v) return v and (v.x * v.x + v.y * v.y) > Aim.FAST * Aim.FAST and "fast" or "slow" end
--- The general's threat picture (Intel threats: { Cls, Cost }) -> "light" when light vehicles are most of the hostile
--- vehicle cost, "armor" when armour/artillery are, nil when no vehicle is known (infantry does not count).
function Aim.ThreatMix(threats)
	local light, all = 0, 0
	for _, t in ipairs(threats or {}) do
		if t.Cls ~= "inf" then
			local c = max(tonumber(t.Cost) or 0, 0)
			all = all + c
			if t.Cls == "light" then light = light + c end
		end
	end
	if all <= 0 then return nil end
	return light * 2 >= all and "light" or "armor"
end
