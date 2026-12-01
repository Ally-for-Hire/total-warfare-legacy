-- Righting and rescue: Unit methods (Units.Meta, sv_unit.lua) that move a whole vehicle by hand where no player sees it.
-- Its free parts are frozen (PB.Carry), moved as one and let go; parented parts follow their parents.
-- Loaded right after sv_unit.lua.

if not (PB.Units and PB.Units.GroundAt) and include then include("pb/sv_ground.lua") end
local IsValid, Vector = IsValid, Vector
local math_min, math_Clamp, math_rad, math_deg = math.min, math.Clamp, math.rad, math.deg
local Units = PB.Units
local Unit = Units.Meta
local GroundAt = Units.GroundAt
-- Rescue (Unit:Rescue) carries a stuck vehicle only beyond RESCUE_NEAR of every human and out of everyone's view (within
-- SEEN_NEAR, or within SEEN_FAR inside a human's view cone of half-angle acos(SEEN_COS), with no world brush between).
-- A spot to set a vehicle down (Unit:ClearAt) has ground within FLOOR_DZ of a route waypoint's height (the trace can
-- pass through a prop road to the floor below) whose normal is within ~37 degrees of vertical (SETTLE_NZ): on a
-- mountainside it tipped over.
local RESCUE_NEAR2 = 6000 * 6000
local SEEN_NEAR2, SEEN_FAR2, SEEN_COS = 3000 * 3000, 30000 * 30000, 0.45
local FLOOR_DZ, SETTLE_NZ = 150, 0.8

--- After a move by hand the vehicle has neither stalled nor wandered: its progress clocks start again where it stands.
local function Placed(unit, pos, now)
	unit.Pos = pos
	unit.ProgPos, unit.ProgT, unit.GoalT = pos, now, now
end

local SettleTr = { mask = MASK_SOLID, output = {} }
local SFrom, STo, SMins, SMaxs, SPt = Vector(), Vector(), Vector(), Vector(), Vector()
--- Is the hull clear with the plate over (X, Y), on dry ground? Returns the ground height when it is. DZ: the ground must
--- lie within DZ of Z (Z a known floor height: a route waypoint).
function Unit:ClearAt(x, y, z, dz)
	local ground = GroundAt(x, y, z)
	if not ground or dz and (math.abs(ground - z) > dz or Units.GroundNz() < SETTLE_NZ) then return nil end
	if Units.Wet(x, y, ground, true) then return nil end -- the drive probe's own answer for this ground
	SPt:SetUnpacked(x, y, ground + 24)
	if util.IsInWorld and not util.IsInWorld(SPt) then return nil end -- the world check would recycle it there
	local inf = PB.Infantry
	if inf and inf.UnderTerrain and inf.UnderTerrain(x, y, ground + 24) then return nil end -- under a hill's displacement
	local half = math_min(self.HalfW or 80, 200)
	SFrom:SetUnpacked(x, y, ground + 24)
	STo:SetUnpacked(x, y, ground + 30)
	SMins:SetUnpacked(-half, -half, 0)
	SMaxs:SetUnpacked(half, half, 60)
	SettleTr.start, SettleTr.endpos, SettleTr.mins, SettleTr.maxs = SFrom, STo, SMins, SMaxs
	SettleTr.filter = self.T and self.T.Filter or self.Ents
	util.TraceHull(SettleTr)
	local out = SettleTr.output
	if out.Hit or out.StartSolid then return nil end
	return ground
end

-- Righting ----------------------------------------------------------------------------------------
-- A vehicle on its back where nobody sees it (Unit:FlipStep checks) has every free part turned with the plate onto an
-- upright plate (same heading) RIGHT_LIFT u above the ground under it, and is let go to drop onto its wheels. A single
-- flank impulse cannot roll a hull off its roof: the wheels and suspension on top resist it, so the whole contraption
-- is turned instead.
local RIGHT_LIFT, RIGHT_RIDE = 40, 30
function Unit:Right(now)
	local baseplate = self.Baseplate
	if not IsValid(baseplate) then return false end
	local pv, pa = baseplate:GetPos(), baseplate:GetAngles()
	local ground = GroundAt(pv.x, pv.y, pv.z + 150)
	if not ground then return false end
	local forward = baseplate:GetForward()
	if math.abs(forward.z) > 0.9 then forward = baseplate:GetUp() * (forward.z < 0 and 1 or -1) end -- on its nose or tail: the belly faced along the heading
	local to = Vector(pv.x, pv.y, ground + math_Clamp(self.RideH or RIGHT_RIDE, 10, 120) + RIGHT_LIFT)
	local ta = Angle(0, math_deg(math.atan2(forward.y, forward.x)), 0)
	local parts = PB.Carry.Begin(self.Ents)
	for _, part in ipairs(parts) do
		local ent = part.E
		local lp, la = WorldToLocal(ent:GetPos(), ent:GetAngles(), pv, pa)
		local np, na = LocalToWorld(lp, la, to, ta)
		ent:SetPos(np)
		ent:SetAngles(na)
	end
	PB.Carry.End(parts)
	Placed(self, to, now)
	Units.Righted = (Units.Righted or 0) + 1
	return true
end

-- Rescue -------------------------------------------------------------------------------------------
-- A vehicle the watchdog gives up on used to be recycled: despawned and a new one pasted (up to ~100 ms of paste,
-- hundreds of entities created and removed). Where no human can see it, one that has driven before is instead carried
-- to the nearest clear, dry waypoint ahead on its route (else just behind), facing along the route, and driven on. Each
-- free part keeps its place beside the plate, turned about the vertical. At most RESCUE_MAX times per vehicle; then it
-- is recycled as before.
local RESCUE_MAX, RESCUE_MIN2 = 2, 300 * 300
Units.Rescued = Units.Rescued or 0

function Unit:Rescue(now)
	if (self.Rescues or 0) >= RESCUE_MAX or not self.EverMoved or self.FlipTime > 0 then return false end
	local cv = PB.CV.UnseenRescue
	local baseplate = self.Baseplate
	if not (cv and cv:GetBool() and IsValid(baseplate)) then return false end
	local pos = self.Pos
	if Units.NearestHuman2(pos) < RESCUE_NEAR2 then return false end
	if PB.HumanSees(pos.x, pos.y, pos.z + 60, SEEN_NEAR2, SEEN_FAR2, SEEN_COS, 0) then return false end -- a teleport: never in view
	local path = self.Path
	if not path then return false end
	local spot, ground, idx
	for _, i in ipairs({ self.PathIdx + 1, self.PathIdx + 2, self.PathIdx, self.PathIdx - 1 }) do
		local waypoint = path[i]
		if waypoint and waypoint:DistToSqr(pos) > RESCUE_MIN2 then
			local clearZ = self:ClearAt(waypoint.x, waypoint.y, waypoint.z, FLOOR_DZ)
			if clearZ then spot, ground, idx = waypoint, clearZ, i break end
		end
	end
	if not spot then return false end
	local here = GroundAt(pos.x, pos.y, pos.z)
	self.RideH = here and math_Clamp(pos.z - here, 0, 300) or self.RideH or 30
	local pv, plateYaw = baseplate:GetPos(), baseplate:GetAngles().y
	local nextOne = path[idx + 1] or self.Order and self.Order.Pos
	local yaw = nextOne and math_deg(math.atan2(nextOne.y - spot.y, nextOne.x - spot.x)) or plateYaw
	local to = Vector(spot.x, spot.y, ground + self.RideH + 6)
	local turn = math_rad(yaw - plateYaw)
	local cosTurn, sinTurn = math.cos(turn), math.sin(turn)
	local parts = PB.Carry.Begin(self.Ents)
	for _, part in ipairs(parts) do
		local ent = part.E
		local ep, ea = ent:GetPos(), ent:GetAngles()
		local dx, dy = ep.x - pv.x, ep.y - pv.y
		ent:SetPos(Vector(to.x + dx * cosTurn - dy * sinTurn, to.y + dx * sinTurn + dy * cosTurn, to.z + ep.z - pv.z))
		ent:SetAngles(Angle(ea.p, ea.y + yaw - plateYaw, ea.r))
	end
	PB.Carry.End(parts)
	Placed(self, to, now)
	self.PathIdx = idx
	self.Rescues = (self.Rescues or 0) + 1
	self.StuckTime, self.StuckCount, self.StuckAnchor = 0, 0, nil
	self.GoalBest = nil
	Units.Rescued = Units.Rescued + 1
	return true
end
