-- Tactics: Unit methods (Units.Meta, sv_unit.lua) for holding and surviving contact: hull-down spots near the hold
-- point, and breaking contact with an unseen shooter (smoke and a sideways move). Loaded right after sv_unit.lua.

local Vector = Vector
local math_abs, math_cos, math_deg, math_rad, math_random, math_sqrt, math_NormalizeAngle =
	math.abs, math.cos, math.deg, math.rad, math.random, math.sqrt, math.NormalizeAngle
local Units = TW.Units
local Unit = Units.Meta
local UNSEEN_HITS, RELOCATE_DIST = 3, Units.K.RELOCATE_DIST -- break contact: unseen hits at one spot before moving, sideways u

-- Hull-down: holding with a known threat, a vehicle looks for a spot near its hold point where the gun sees the threat
-- over a crest while the hull is hidden (world line from gun height clear, from mid-hull height blocked), and moves
-- there. HD_PER candidates are scored per slow tick (one ground and two line traces each), so a search of HD_N spots
-- costs 3 * HD_N traces spread over HD_N / HD_PER half-seconds, never a burst. A finished search is kept until the threat
-- bearing turns more than HD_TURN degrees or the order changes; with no threat nothing runs.
local HD_N, HD_PER, HD_RETRY, HD_TURN, HD_LEASH2 = 13, 2, 15, 30, 600 * 600
local HD_RING = { { 0, 0 }, { 220, 0 }, { 220, 45 }, { 220, -45 }, { 220, 90 }, { 220, -90 }, { 440, 0 }, { 440, 30 },
	{ 440, -30 }, { 440, 60 }, { 440, -60 }, { 220, 135 }, { 220, -135 } } -- { radius, degrees off the threat bearing }
local HdTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HdFrom, HdTo = Vector(), Vector()
local function HdClear(fromX, fromY, fromZ, toX, toY, toZ)
	HdFrom:SetUnpacked(fromX, fromY, fromZ)
	HdTo:SetUnpacked(toX, toY, toZ)
	HdTr.start, HdTr.endpos = HdFrom, HdTo
	util.TraceLine(HdTr)
	return not HdTr.output.Hit and not (TW.Strike and TW.Strike.Blocks(HdFrom, HdTo)) -- smoke and placed cover (sv_fort.lua)
end

--- The point a holding vehicle should face: a visible target, where the last hit came from (Units.ThreatAt), or a
--- watched contact. Numbers.
function Unit:ThreatPoint(now)
	local target = self.Target
	local point = target and target.Visible and target.Point
	if point then return point.x, point.y, point.z end
	local threatPt = Units.ThreatAt(self)
	if threatPt then return threatPt.x, threatPt.y, threatPt.z + 60 end
	local watch = self.Watch
	if watch then return watch.x, watch.y, watch.z end
end

function Unit:HullDown(now)
	if not (self.InHold and self.Arrived and self.Diff.HullDown and self.Order and self.Order.Pos) then self.HdI = nil return end
	if not self.HdI and now < (self.HdNext or 0) then return end
	local threatX, threatY, threatZ = self:ThreatPoint(now)
	if not threatX then self.HdI = nil return end
	local myX, myY = self.Pos.x, self.Pos.y
	local yaw = math_deg(math.atan2(threatY - myY, threatX - myX))
	if not self.HdI then
		-- Start a search only when the threat bearing moved since the last one.
		if self.HdYaw and math_abs(math_NormalizeAngle(yaw - self.HdYaw)) < HD_TURN then self.HdNext = now + HD_RETRY return end
		local groundZ = Units.GroundAt(myX, myY, self.Pos.z)
		local gunH = groundZ and self:Muzzle().z - groundZ
		if not gunH or gunH < 50 then self.HdYaw, self.HdNext = yaw, now + HD_RETRY return end -- no hull to hide below the gun
		self.HdI, self.HdYaw, self.HdGunH, self.HdG0, self.HdBestS, self.HdBestX, self.HdBestY = 1, yaw, gunH, groundZ, -1, myX, myY
	end
	local holdPos = self.Order.Pos
	local gunH, hullH = self.HdGunH, self.HdGunH * 0.45
	for _ = 1, HD_PER do
		local ringIdx = self.HdI
		local ring = HD_RING[ringIdx]
		local dirRad = math_rad(self.HdYaw + ring[2])
		local spotX, spotY = myX + ring[1] * math_cos(dirRad), myY + ring[1] * math.sin(dirRad)
		local offHoldX, offHoldY = spotX - holdPos.x, spotY - holdPos.y
		local spotGroundZ = ringIdx == 1 and self.HdG0 or offHoldX * offHoldX + offHoldY * offHoldY <= HD_LEASH2 and Units.GroundAt(spotX, spotY, self.Pos.z) -- spot 1 is where it stands
		if spotGroundZ and (self.Amphibious or not Units.Wet(spotX, spotY, spotGroundZ, true)) and HdClear(spotX, spotY, spotGroundZ + gunH, threatX, threatY, threatZ) then -- never a wet spot
			local score = HdClear(spotX, spotY, spotGroundZ + hullH, threatX, threatY, threatZ) and 1 or 2 -- 2: hull-down, 1: sees but exposed
			if score > self.HdBestS then self.HdBestS, self.HdBestX, self.HdBestY = score, spotX, spotY end
			if score == 2 and ringIdx == 1 then self.HdI = HD_N end -- already hull-down where it stands
		end
		self.HdI = self.HdI + 1
		if self.HdI > HD_N then break end
	end
	if self.HdI <= HD_N then return end
	self.HdI, self.HdNext = nil, now + HD_RETRY
	local bestX, bestY = self.HdBestX, self.HdBestY
	self.HullDownSpot = self.HdBestS == 2
	if self.HdBestS < 2 or (bestX - myX) ^ 2 + (bestY - myY) ^ 2 < 80 * 80 then return end
	local groundZ = self:ClearAt(bestX, bestY, self.Pos.z)
	if not groundZ then return end
	self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "hulldown", { Vector(bestX, bestY, groundZ) }, false, 1
	self.Arrived, self.InHold = false, false
end

-- Smoke: a volley from the vehicle's launchers (AIO FireSmoke) at most every SMOKE_EVERY s. With launchers fitted
-- (Ctrl.GunsSmoke) it also stands as a sight screen (TW.Strike.Screen) SMOKE_AHEAD u toward the threat, so the AI
-- cannot see through the smoke players see.
local SMOKE_EVERY, SMOKE_AHEAD, SMOKE_R, SMOKE_LIFE = 30, 260, 320, 20
function Unit:PopSmoke(now)
	if now < self.NextSmoke then return end
	self.SmokeUntil, self.NextSmoke = now + 0.4, now + SMOKE_EVERY
	local ctrl = self.Ctrl
	if not (ctrl and ctrl.GunsSmoke and next(ctrl.GunsSmoke) and TW.Strike and self.Pos) then return end
	local threatDir = self.ThreatDir
	local pos = self.Pos
	local dirX, dirY = 0, 0
	if threatDir then dirX, dirY = threatDir.x, threatDir.y elseif IsValid(self.Baseplate) then local fwd = self.Baseplate:GetForward() dirX, dirY = fwd.x, fwd.y end
	TW.Strike.Screen(Vector(pos.x + dirX * SMOKE_AHEAD, pos.y + dirY * SMOKE_AHEAD, pos.z + 60), SMOKE_R, SMOKE_LIFE, now)
end

-- Break contact --------------------------------------------------------------------------------------
-- Never stand and die: hit UNSEEN_HITS times at one spot by something it cannot see (a hidden gun, a peeker behind
-- cover; Units.UnseenHit), a vehicle pops smoke and moves RELOCATE_DIST sideways to the threat (out of that gun's lane,
-- a little back) onto clear dry ground, and holds there; the commander's next order replaces it. Not while retreating.
-- The move itself starts a new spot, so it answers again only to fresh hits there.
Units.Relocations = Units.Relocations or 0
function Unit:BreakContact(now)
	if (self.UnseenHits or 0) < UNSEEN_HITS or (self.Order and self.Order.Type == "retreat") then return false end
	if self.Target and self.Target.Visible then return false end
	self.UnseenHits = 0
	self:PopSmoke(now)
	local dir = self.ThreatDir
	if not dir then local randAng = math_random() * 6.2832 dir = Vector(math.cos(randAng), math.sin(randAng), 0) end
	if self:Sidestep(dir.x, dir.y, now) then
		if TW.Amb and TW.Amb.Bark then TW.Amb.Bark(self.Base, 3) end -- "displacing"
		return true
	end
	return false
end

--- Moves RELOCATE_DIST sideways to the flat direction (Dx, Dy) (a little back from it) onto clear dry ground, either
--- side, as a "relocated" order the commander's next order replaces.
function Unit:Sidestep(dirX, dirY, now)
	local dirLen = math_sqrt(dirX * dirX + dirY * dirY)
	if dirLen < 1e-6 then return false end
	dirX, dirY = dirX / dirLen, dirY / dirLen
	local sideX, sideY = -dirY, dirX
	local first = math_random() < 0.5 and 1 or -1
	for _, side in ipairs({ first, -first }) do
		local spotX = self.Pos.x + sideX * side * RELOCATE_DIST - dirX * 200
		local spotY = self.Pos.y + sideY * side * RELOCATE_DIST - dirY * 200
		local groundZ = self:ClearAt(spotX, spotY, self.Pos.z)
		if groundZ then
			local oldOrder = self.Order or {}
			self:SetOrder({ Type = oldOrder.Type or "defend", Zone = oldOrder.Zone, Pos = Vector(spotX, spotY, groundZ), Task = oldOrder.Task, Relocated = true })
			Units.Relocations = Units.Relocations + 1
			return true
		end
	end
	return false
end

-- Out of depression: a crew whose gun is laid on the target in bearing but cannot dip far enough (the target below the
-- barrel and the barrel no longer going down for LOW_HOLD s) backs straight away from it until the angle it needs is
-- inside what the gun reached: the barrel's pitch there is the gun's limit, measured, for any dupe. The drive backs to it
-- with the nose to the front (Unit:ReverseFacing) and no order but a retreat replaces it for LOW_MOVE_S s (SetOrder).
-- Once per LOW_AGAIN s.
local LOW_DEG, LOW_YAW, LOW_HOLD, LOW_AGAIN, LOW_MARGIN, LOW_MIN, LOW_MAX, LOW_MOVE_S = 2, 4, 2, 8, 80, 150, 900, 6
Units.BackOffs = Units.BackOffs or 0

--- How far (degrees) the aim direction Dir lies below the barrel's direction Fwd when the two agree in bearing within
--- LOW_YAW, and the barrel's pitch; nil when the gun is not yet laid in bearing. Unit vectors. Pure.
function Units.DepressionShort(fwd, dir)
	local fwdFlat, dirFlat = math_sqrt(fwd.x * fwd.x + fwd.y * fwd.y), math_sqrt(dir.x * dir.x + dir.y * dir.y)
	if fwdFlat < 1e-3 or dirFlat < 1e-3 then return nil end
	local cosYaw = (fwd.x * dir.x + fwd.y * dir.y) / (fwdFlat * dirFlat)
	if cosYaw < math_cos(math_rad(LOW_YAW)) then return nil end
	local barrel = math_deg(math.asin(math.max(-1, math.min(1, fwd.z))))
	local aim = math_deg(math.asin(math.max(-1, math.min(1, dir.z))))
	return barrel - aim, barrel
end

--- How far to back off so a target Drop u below the muzzle and Flat u away is inside a gun that reaches LimitDeg
--- (negative: below level). Pure.
function Units.BackOffDist(drop, flat, limitDeg)
	local tanLimit = math.tan(math_rad(-math.min(limitDeg, -0.5)))
	return math.max(LOW_MIN, math.min(LOW_MAX, drop / tanLimit - flat + LOW_MARGIN))
end

--- Called each fire check with the gun laid but not on target (UpdateFire): backs off when the gun is at its depression
--- limit. Returns true when it ordered the move, else false and why.
function Unit:DepressionCheck(now, aim, muzzle)
	local gun = self.Gun1
	if not IsValid(gun) or self.NoReverse or (self.Order and self.Order.Type == "retreat") then self.LowSince = nil return false, "cannot back" end
	local dx, dy, dz = aim.x - muzzle.x, aim.y - muzzle.y, aim.z - muzzle.z
	local length = math_sqrt(dx * dx + dy * dy + dz * dz)
	if length < 1 then return false, "no aim" end
	local short, barrel = Units.DepressionShort(gun:GetForward(), { x = dx / length, y = dy / length, z = dz / length })
	if not short or short < LOW_DEG then self.LowSince = nil return false, "not below" end
	if not self.LowSince or barrel < (self.LowPitch or barrel) - 0.5 then -- still dipping: not at the limit yet
		self.LowSince, self.LowPitch = now, barrel
		return false, "dipping"
	end
	if now - self.LowSince < LOW_HOLD or now < (self.BackOffAt or 0) then return false, "waiting" end
	self.LowSince, self.BackOffAt = nil, now + LOW_AGAIN
	local flat = math_sqrt(dx * dx + dy * dy)
	local dist = Units.BackOffDist(-dz, flat, barrel)
	local spotX, spotY = self.Pos.x - dx / flat * dist, self.Pos.y - dy / flat * dist
	local groundZ = self:ClearAt(spotX, spotY, self.Pos.z)
	if not groundZ then return false, "no clear ground behind" end
	local oldOrder = self.Order or {}
	self:SetOrder({ Type = oldOrder.Type or "defend", Zone = oldOrder.Zone, Pos = Vector(spotX, spotY, groundZ), Task = oldOrder.Task, Relocated = true, BackOff = true, Until = now + LOW_MOVE_S })
	Units.BackOffs = Units.BackOffs + 1
	return true
end
