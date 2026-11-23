-- Tactics: Unit methods (Units.Meta, sv_unit.lua) for holding and surviving contact: hull-down spots near the hold
-- point, and breaking contact with an unseen shooter (smoke and a sideways move). Loaded right after sv_unit.lua.

local Vector = Vector
local math_abs, math_cos, math_deg, math_rad, math_random, math_sqrt, math_NormalizeAngle =
	math.abs, math.cos, math.deg, math.rad, math.random, math.sqrt, math.NormalizeAngle
local Units = PB.Units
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
local function HdClear(x, y, z, tx, ty, tz)
	HdFrom:SetUnpacked(x, y, z)
	HdTo:SetUnpacked(tx, ty, tz)
	HdTr.start, HdTr.endpos = HdFrom, HdTo
	util.TraceLine(HdTr)
	return not HdTr.output.Hit and not (PB.Strike and PB.Strike.Blocks(HdFrom, HdTo)) -- smoke and placed cover (sv_fort.lua)
end

--- The point a holding vehicle should face: a visible target, where the last hit came from (Units.ThreatAt), or a
--- watched contact. Numbers.
function Unit:ThreatPoint(now)
	local tgt = self.Target
	local p = tgt and tgt.Visible and tgt.Point
	if p then return p.x, p.y, p.z end
	local tp = Units.ThreatAt(self)
	if tp then return tp.x, tp.y, tp.z + 60 end
	local w = self.Watch
	if w then return w.x, w.y, w.z end
end

function Unit:HullDown(now)
	if not (self.InHold and self.Arrived and self.Diff.HullDown and self.Order and self.Order.Pos) then self.HdI = nil return end
	if not self.HdI and now < (self.HdNext or 0) then return end
	local tx, ty, tz = self:ThreatPoint(now)
	if not tx then self.HdI = nil return end
	local px, py = self.Pos.x, self.Pos.y
	local yaw = math_deg(math.atan2(ty - py, tx - px))
	if not self.HdI then
		-- Start a search only when the threat bearing moved since the last one.
		if self.HdYaw and math_abs(math_NormalizeAngle(yaw - self.HdYaw)) < HD_TURN then self.HdNext = now + HD_RETRY return end
		local g = Units.GroundAt(px, py, self.Pos.z)
		local gunH = g and self:Muzzle().z - g
		if not gunH or gunH < 50 then self.HdYaw, self.HdNext = yaw, now + HD_RETRY return end -- no hull to hide below the gun
		self.HdI, self.HdYaw, self.HdGunH, self.HdG0, self.HdBestS, self.HdBestX, self.HdBestY = 1, yaw, gunH, g, -1, px, py
	end
	local h = self.Order.Pos
	local gunH, hullH = self.HdGunH, self.HdGunH * 0.45
	for _ = 1, HD_PER do
		local i = self.HdI
		local c = HD_RING[i]
		local a = math_rad(self.HdYaw + c[2])
		local x, y = px + c[1] * math_cos(a), py + c[1] * math.sin(a)
		local dx, dy = x - h.x, y - h.y
		local g = i == 1 and self.HdG0 or dx * dx + dy * dy <= HD_LEASH2 and Units.GroundAt(x, y, self.Pos.z) -- spot 1 is where it stands
		if g and (self.Amphibious or not Units.Wet(x, y, g, true)) and HdClear(x, y, g + gunH, tx, ty, tz) then -- never a wet spot
			local s = HdClear(x, y, g + hullH, tx, ty, tz) and 1 or 2 -- 2: hull-down, 1: sees but exposed
			if s > self.HdBestS then self.HdBestS, self.HdBestX, self.HdBestY = s, x, y end
			if s == 2 and i == 1 then self.HdI = HD_N end -- already hull-down where it stands
		end
		self.HdI = self.HdI + 1
		if self.HdI > HD_N then break end
	end
	if self.HdI <= HD_N then return end
	self.HdI, self.HdNext = nil, now + HD_RETRY
	local bx, by = self.HdBestX, self.HdBestY
	self.HullDownSpot = self.HdBestS == 2
	if self.HdBestS < 2 or (bx - px) ^ 2 + (by - py) ^ 2 < 80 * 80 then return end
	local g = self:ClearAt(bx, by, self.Pos.z)
	if not g then return end
	self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "hulldown", { Vector(bx, by, g) }, false, 1
	self.Arrived, self.InHold = false, false
end

-- Smoke: a volley from the vehicle's launchers (AIO FireSmoke) at most every SMOKE_EVERY s. With launchers fitted
-- (Ctrl.GunsSmoke) it also stands as a sight screen (PB.Strike.Screen) SMOKE_AHEAD u toward the threat, so the AI
-- cannot see through the smoke players see.
local SMOKE_EVERY, SMOKE_AHEAD, SMOKE_R, SMOKE_LIFE = 30, 260, 320, 20
function Unit:PopSmoke(now)
	if now < self.NextSmoke then return end
	self.SmokeUntil, self.NextSmoke = now + 0.4, now + SMOKE_EVERY
	local c = self.Ctrl
	if not (c and c.GunsSmoke and next(c.GunsSmoke) and PB.Strike and self.Pos) then return end
	local d = self.ThreatDir
	local p = self.Pos
	local dx, dy = 0, 0
	if d then dx, dy = d.x, d.y elseif IsValid(self.Baseplate) then local f = self.Baseplate:GetForward() dx, dy = f.x, f.y end
	PB.Strike.Screen(Vector(p.x + dx * SMOKE_AHEAD, p.y + dy * SMOKE_AHEAD, p.z + 60), SMOKE_R, SMOKE_LIFE, now)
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
	if not dir then local a = math_random() * 6.2832 dir = Vector(math.cos(a), math.sin(a), 0) end
	if self:Sidestep(dir.x, dir.y, now) then
		if PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 3) end -- "displacing"
		return true
	end
	return false
end

--- Moves RELOCATE_DIST sideways to the flat direction (Dx, Dy) (a little back from it) onto clear dry ground, either
--- side, as a "relocated" order the commander's next order replaces.
function Unit:Sidestep(dx, dy, now)
	local l = math_sqrt(dx * dx + dy * dy)
	if l < 1e-6 then return false end
	dx, dy = dx / l, dy / l
	local px, py = -dy, dx
	local first = math_random() < 0.5 and 1 or -1
	for _, side in ipairs({ first, -first }) do
		local x = self.Pos.x + px * side * RELOCATE_DIST - dx * 200
		local y = self.Pos.y + py * side * RELOCATE_DIST - dy * 200
		local g = self:ClearAt(x, y, self.Pos.z)
		if g then
			local o = self.Order or {}
			self:SetOrder({ Type = o.Type or "defend", Zone = o.Zone, Pos = Vector(x, y, g), Task = o.Task, Relocated = true })
			Units.Relocations = Units.Relocations + 1
			return true
		end
	end
	return false
end
