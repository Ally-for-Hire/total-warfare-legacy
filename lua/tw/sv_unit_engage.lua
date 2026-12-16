-- Engage: a vehicle never sits and watches. Twice a second, for an enemy it cares about:
--   outmatched by it (TW.Matchup "avoid")        smoke, get out of its sight, call the side
--   able to hurt only its sides ("flank")        drive round to its flank
--   holding without a line to it for WAIT s      find a spot that has one (hull-down first), else close in a step
-- Each move is an order marked Engage: it stands HOLD s against the commander, but never against a retreat.
if not SERVER then return end

local Units = TW.Units
local Unit = Units.Meta
local math_cos, math_sin, math_rad, math_deg, math_sqrt = math.cos, math.sin, math.rad, math.deg, math.sqrt

local NEAR = 7000 -- u: an enemy this close is this vehicle's business even unseen
local WAIT = 6 -- s without a shot before it moves
local AGAIN = 20 -- s between moves of its own
local HOLD = 30 -- s such a move stands against the commander's next order (Unit:SetOrder)
local PER_STEP = 3 -- spots scored per slow tick (a ground trace and two lines each)
local CLOSE_IN = 0.35 -- share of the way to the enemy when no spot near has a line
local EYE = 60 -- u above an enemy's origin its hull can be seen
local REMEMBER = 60 -- s a player's vehicle out of sight is still this vehicle's business, where it was last seen

-- { distance, degrees off the bearing to the enemy }: sideways and back first (hull-down ground), then forward.
local SPOTS = {
	{ 350, 90 }, { 350, -90 }, { 400, 180 }, { 600, 45 }, { 600, -45 }, { 700, 90 }, { 700, -90 }, { 800, 135 },
	{ 800, -135 }, { 900, 0 }, { 1100, 60 }, { 1100, -60 }, { 1400, 90 }, { 1400, -90 }, { 1600, 30 }, { 1600, -30 },
}
Units.FIRE_SPOTS = SPOTS
Units.Engaged = Units.Engaged or { fire = 0, close = 0, withdraw = 0, flank = 0 }

local TrOut = {}
local TrData = { mask = MASK_OPAQUE, output = TrOut }
local function Sees(fromX, fromY, fromZ, to)
	TrData.start = Vector(fromX, fromY, fromZ)
	TrData.endpos = Vector(to.x, to.y, to.z)
	util.TraceLine(TrData)
	return TrOut.Fraction > 0.97
end

--- The enemy vehicle this one has to deal with: its target, else the nearest hostile within NEAR, a player's war vehicle
--- it remembers included. Returns the foe (nil for a soldier or a player on foot), the point to see, and whether it is
--- seen now.
function Unit:Quarry(now)
	local matchup = TW.Matchup
	local tgt = self.Target
	if tgt then
		if tgt.Mission then return nil end
		local foe = tgt.Unit or tgt.Ply and matchup and matchup.PlayerFoe(tgt.Ply, now)
		return foe, tgt.Point or foe and foe.Pos, tgt.Visible
	end
	local best, bestSq = nil, NEAR * NEAR
	for _, other in ipairs(Units.All()) do
		if other ~= self and other.Alive and other.Pos and not other.InSafe and TW.BasesHostile(other.Base, self.Base) then
			local distSq = other.Pos:DistToSqr(self.Pos)
			if distSq < bestSq then best, bestSq = other, distSq end
		end
	end
	for _, ply in ipairs(matchup and player.GetAll() or {}) do
		local foe = matchup.PlayerFoe(ply, now)
		if foe and now - foe.SeenAt < REMEMBER and TW.PlayerHostileTo(ply, self.Base) then
			local distSq = foe.Pos:DistToSqr(self.Pos)
			if distSq < bestSq then best, bestSq = foe, distSq end
		end
	end
	if best then return best, best.Pos + Vector(0, 0, EYE), false end
end

local function MoveTo(self, x, y, z, why, now)
	local old = self.Order or {}
	self:SetOrder({ Type = old.Type or "defend", Zone = old.Zone, Pos = Vector(x, y, z), Task = old.Task, Relocated = true, Engage = why, Until = now + HOLD })
	self.EngageAt, self.BlindSince = now + AGAIN, nil
	Units.Engaged[why] = Units.Engaged[why] + 1
end

-- One search over SPOTS, PER_STEP a tick. Kind "fire": a spot whose gun sees the point (hull hidden preferred).
-- Kind "withdraw": a spot the enemy does not see.
local function Search(self, now)
	local job = self.Spot
	local point = job.Point
	local bearing = math_deg(math.atan2(point.y - job.Y, point.x - job.X))
	for _ = 1, PER_STEP do
		local spot = SPOTS[job.I]
		if not spot then break end
		job.I = job.I + 1
		local ang = math_rad(bearing + spot[2])
		local x, y = job.X + spot[1] * math_cos(ang), job.Y + spot[1] * math_sin(ang)
		local z = self:ClearAt(x, y, self.Pos.z)
		if z and (self.Amphibious or not Units.Wet(x, y, z, true)) then
			if job.Kind == "withdraw" then
				if not Sees(x, y, z + job.GunH, point) then MoveTo(self, x, y, z, "withdraw", now) self.Spot = nil return end
			elseif Sees(x, y, z + job.GunH, point) then
				if not Sees(x, y, z + job.GunH * 0.45, point) then MoveTo(self, x, y, z, "fire", now) self.Spot = nil return end
				if not job.Best then job.Best = { x, y, z } end
			end
		end
	end
	if SPOTS[job.I] then return end
	self.Spot = nil
	if job.Best then MoveTo(self, job.Best[1], job.Best[2], job.Best[3], "fire", now) return end
	-- Nothing near has it: close in (or, withdrawing, simply back off) and look again from there.
	local share = job.Kind == "withdraw" and -CLOSE_IN or CLOSE_IN
	local x, y = job.X + (point.x - job.X) * share, job.Y + (point.y - job.Y) * share
	local z = self:ClearAt(x, y, self.Pos.z)
	if not z and job.Kind == "fire" and TW.Nav and TW.Nav.Ready then z = self.Pos.z end -- the route finds the ground
	if z then MoveTo(self, x, y, z, job.Kind == "withdraw" and "withdraw" or "close", now) else self.EngageAt = now + AGAIN end
end

local function Begin(self, kind, point)
	local muzzle = self:Muzzle()
	self.Spot = { Kind = kind, I = 1, X = self.Pos.x, Y = self.Pos.y, Point = Vector(point.x, point.y, point.z),
		GunH = math.max(50, muzzle.z - self.Pos.z) }
end

local function Flank(self, foe, now)
	local plate = foe.Baseplate
	if not IsValid(plate) then return false end
	local fwd = plate:GetForward()
	local len = math_sqrt(fwd.x * fwd.x + fwd.y * fwd.y)
	if len < 1e-3 then return false end
	local sideX, sideY = -fwd.y / len, fwd.x / len
	if (self.Pos.x - foe.Pos.x) * sideX + (self.Pos.y - foe.Pos.y) * sideY < 0 then sideX, sideY = -sideX, -sideY end
	local dist = math.Clamp(self.Pos:Distance(foe.Pos) * 0.7, 900, 3500)
	local x, y = foe.Pos.x + sideX * dist, foe.Pos.y + sideY * dist
	local z = self:ClearAt(x, y, foe.Pos.z)
	if not z then return false end
	MoveTo(self, x, y, z, "flank", now)
	return true
end

--- Called twice a second (the slow turn). Moves only vehicles the war commands that can move.
function Unit:EngageStep(now)
	local order = self.Order
	-- Its own move is over and nothing is in its sights: back to what the war had it doing.
	if order and order.Relocated and now >= (order.Until or 0) and not (self.Target and self.Target.Visible) then
		self.Spot, self.BlindSince, self.EngageAt = nil, nil, now + AGAIN
		self:SetOrder(order.Back)
		return
	end
	if not (self.Pos and self.Base and self.Diff and self.Diff.Angling) or (order and order.Type == "retreat") or self.Errand
		or self.InSafe or not IsValid(self.Gun1) then self.Spot, self.BlindSince = nil, nil return end
	local foe, point, seen = self:Quarry(now)
	if not point then self.Spot, self.BlindSince = nil, nil return end
	if self.Spot then return Search(self, now) end
	if now < (self.EngageAt or 0) then return end
	local close = foe and foe.Pos and foe.Pos:DistToSqr(self.Pos) < NEAR * NEAR -- across the map, a bad match is no reason to drive
	local verdict = close and TW.Matchup and TW.Matchup.Verdict(self, foe, now) or "fight"
	if verdict == "avoid" then
		TW.Matchup.Call(self.Base, foe, now)
		self:PopSmoke(now)
		return Begin(self, "withdraw", point)
	end
	if verdict == "flank" then
		TW.Matchup.Call(self.Base, foe, now)
		if Flank(self, foe, now) then return end
	end
	if verdict == "shrug" or seen or not (self.InHold or self.Arrived) then self.BlindSince = nil return end
	self.BlindSince = self.BlindSince or now
	if now - self.BlindSince >= WAIT then Begin(self, "fire", point) end
end
