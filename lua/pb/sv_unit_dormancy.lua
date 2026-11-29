-- Dormancy, righting and rescue: Unit methods (Units.Meta, sv_unit.lua) for a vehicle that should weigh nothing.
-- Loaded right after sv_unit.lua.

if not (PB.Units and PB.Units.GroundAt) and include then include("pb/sv_ground.lua") end -- a Lua refresh can load this first
local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_min, math_Clamp, math_rad, math_NormalizeAngle = math.min, math.Clamp, math.rad, math.NormalizeAngle
local Units = PB.Units
local Unit = Units.Meta
local GroundAt = Units.GroundAt
-- Rescue (Unit:Rescue) carries a stuck vehicle only beyond RESCUE_NEAR of every human. A spot to set a vehicle down
-- (Unit:ClearAt) has ground within FLOOR_DZ of a route waypoint's height (the trace can pass through a prop road to the
-- floor below) whose normal is within ~37 degrees of vertical (SETTLE_NZ): on a mountainside it tipped over.
local RESCUE_NEAR2 = 6000 * 6000
local FLOOR_DZ, SETTLE_NZ = 150, 0.8

-- Dormancy ---------------------------------------------------------------------------------------
-- A parked vehicle with nothing to do should weigh nothing. After SLEEP_AFTER calm seconds (holding or without an
-- order, no target, no standing threat (Units.Threatened), not moving, upright, dry) it goes dormant: its physical parts are
-- frozen (VPhysics stops simulating them), its engines and turrets are switched off (no ACF engine think, idle sound or
-- turret slew), and PB skips its aim, fire and drive lanes (no AIO controller calls). It only looks around once every
-- SLEEP_SENSE s (Unit:Sense: the same targets it would engage awake). Anything that needs it wakes it at once: a new
-- order, a target, damage to any part, a threat, being moved. pb_unit_sleep 0 keeps every vehicle awake.
Units.Sleeps, Units.Wakes = Units.Sleeps or 0, Units.Wakes or {}

function Unit:CanSleep(now)
	if not PB.CV.UnitSleep:GetBool() or self.TestUntil or self.Target or self.WantsMove or self.Moving then return false end
	local order = self.Order
	if order and (order.Type == "retreat" or not (self.InHold or self.Arrived)) then return false end
	if Units.Threatened(self, now) then return false end
	if now < self.RecoverUntil or now < self.HaltUntil or now < self.YieldUntil or self.PeekFrom then return false end
	if self.FlipTime > 0 then return false end
	return self.Baseplate:WaterLevel() == 0
end

function Unit:Unfreeze()
	PB.Carry.End(self.Frozen)
	self.Frozen = nil
end

function Unit:Sleep(now)
	-- Brakes on and every input released before the controller stops being driven.
	self:ReleaseAll()
	self:Act("Brake", true)
	self.CmdThr, self.CmdTurn = 0, 0
	pcall(self.Ctrl.ProcessDrivetrain, self.Ctrl, self.T)
	self.Frozen = PB.Carry.Begin(self.Ents)
	local drive = self.T
	self:SetEngines(false, drive)
	self:SetTurrets(false)
	pcall(self.Ctrl.ProcessGuns, self.Ctrl, drive) -- releases fire timers
	self.Dormant, self.SleptAt, self.SleepPos, self.CalmSince = true, now, self.Pos, nil
	self.Moving, self.WantsMove = false, false
	Units.Sleeps = Units.Sleeps + 1
end

function Unit:WakeUp(why)
	if not self.Dormant then return end
	self.Dormant = false
	self:Unfreeze()
	local now = CurTime()
	local drive = self.T
	if IsValid(self.Ctrl) and drive then
		self:SetEngines(true, drive)
		self:SetTurrets(true)
	end
	self.RestAt = nil
	if self.Reach then self.Reach:Hold(now - (self.SleptAt or now)) end -- asleep is not failing to get somewhere
	self.ProgPos, self.ProgT, self.GoalT = self.Pos, now, now -- nor a stall, nor wandering
	self.NextSlow, self.NextFast, self.NextDrive = now, now, now
	self.SleptTotal = (self.SleptTotal or 0) + (now - (self.SleptAt or now))
	Units.Wakes[why] = (Units.Wakes[why] or 0) + 1
end

--- The dormant unit's whole think (every SLEEP_SENSE s): still alive, still where it was parked, anything to fight.
function Unit:DormantSlow(now)
	local baseplate, ctrl = self.Baseplate, self.Ctrl
	if not IsValid(ctrl) or not IsValid(baseplate) then return self:Die("removed") end
	local con = ctrl:CFW_GetContraption()
	if con and con.ACF_AllCrewKilled then return self:Die("crew") end
	if not PB.CV.UnitSleep:GetBool() then return self:WakeUp("off") end
	self.Pos = baseplate:GetPos()
	if self.Pos:DistToSqr(self.SleepPos) > 2500 then return self:WakeUp("moved") end -- picked up, pushed, physgunned
	self:Sense(now)
	if self.Target then return self:WakeUp("target") end
	if Units.Threatened(self, now) then return self:WakeUp("threat") end
end


-- Moving a whole vehicle by hand (Unit:Rescue): frozen, its free parts moved together, set down.
local GPos = Vector()

--- Every part not riding on a parent moves (physical or not); parented parts follow their parents. Each is kept as an
--- offset in the plate's yaw frame (read once here), so a move writes positions without reading any (dev/docs/MODEL.md G5).
function Unit:CaptureOffsets()
	local baseplate = self.Baseplate
	local pv, pYaw = baseplate:GetPos(), baseplate:GetAngles().y
	local rad = math_rad(-pYaw)
	local cosYaw, sinYaw = math.cos(rad), math.sin(rad)
	local set = {}
	for _, e in ipairs(self.Ents) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			local ep, ea = e:GetPos(), e:GetAngles()
			local dx, dy = ep.x - pv.x, ep.y - pv.y
			set[#set + 1] = { E = e, X = dx * cosYaw - dy * sinYaw, Y = dx * sinYaw + dy * cosYaw, Z = ep.z - pv.z, P = ea.p, Yaw = ea.y - pYaw, R = ea.r }
		end
	end
	self.GhostSet, self.GhostYaw = set, pYaw
end

local GAng -- one Angle reused for every whole-vehicle write (created on first use)
--- Moves the whole vehicle: plate to (X, Y, Z), turned DYaw degrees about the world vertical through the plate. Parts
--- are placed from their stored offsets (no reads); angles are only written when the heading changed.
function Unit:GhostMove(x, y, z, dYaw)
	local yaw = (self.GhostYaw or 0) + dYaw
	self.GhostYaw = yaw
	local rad = math_rad(yaw)
	local cosYaw, sinYaw = math.cos(rad), math.sin(rad)
	for _, part in ipairs(self.GhostSet or {}) do
		local e = part.E
		if IsValid(e) then
			GPos:SetUnpacked(x + part.X * cosYaw - part.Y * sinYaw, y + part.X * sinYaw + part.Y * cosYaw, z + part.Z)
			e:SetPos(GPos)
			if dYaw ~= 0 then
				GAng = GAng or _G.Angle()
				GAng.p, GAng.y, GAng.r = part.P, part.Yaw + yaw, part.R
				e:SetAngles(GAng)
			end
		end
	end
	self.Pos = Vector(x, y, z) -- a new Vector: other fields (SpawnPos, ProgPos) may hold the old one
	self.SleepPos = self.Pos
	self.GhostPlaced = true
end

local SettleTr = { mask = MASK_SOLID, output = {} }
local SFrom, STo, SMins, SMaxs, SPt = Vector(), Vector(), Vector(), Vector(), Vector()
--- Is the hull clear with the plate over (X, Y), on dry ground? Returns the ground height when it is. DZ: the ground must
--- lie within DZ of Z (Z a known floor height: a route waypoint, or a ghost's ride height less RideH).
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
-- A vehicle on its back where nobody sees it (Unit:FlipStep checks) is frozen, every free part is turned with the plate
-- onto an upright plate (same heading) RIGHT_LIFT u above the ground under it, and let go to drop onto its wheels.
-- Parented parts follow their parents. A single flank impulse cannot roll a hull off its roof: the wheels and
-- suspension on top resist it, so the whole contraption is turned instead.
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
	local ta = Angle(0, math.deg(math.atan2(forward.y, forward.x)), 0)
	local wasDormant = self.Dormant
	if not wasDormant then self:Sleep(now) end
	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) and not IsValid(ent:GetParent()) then
			local lp, la = WorldToLocal(ent:GetPos(), ent:GetAngles(), pv, pa)
			local np, na = LocalToWorld(lp, la, to, ta)
			ent:SetPos(np)
			ent:SetAngles(na)
		end
	end
	self.Pos, self.SleepPos = to, to
	if not wasDormant then self:WakeUp("righted") end
	Units.Righted = (Units.Righted or 0) + 1
	return true
end

-- Rescue -------------------------------------------------------------------------------------------
-- A vehicle the watchdog gives up on used to be recycled: despawned and a new one pasted (up to ~100 ms of paste,
-- hundreds of entities created and removed). Where no human can see it, one that has driven before is instead carried
-- (frozen, moved as one, set down) to the nearest clear, dry waypoint ahead on its route (else just
-- behind), facing along the route, and driven on. At most RESCUE_MAX times per vehicle; then it is recycled as before.
local RESCUE_MAX, RESCUE_MIN2 = 2, 300 * 300
Units.Rescued = Units.Rescued or 0

function Unit:Rescue(now)
	if (self.Rescues or 0) >= RESCUE_MAX or not self.EverMoved or self.FlipTime > 0 then return false end
	local cv = PB.CV.UnseenRescue -- a teleport: distance alone let players watch it happen, so also never in view
	if not (cv and cv:GetBool() and PB.CV.UnitSleep:GetBool() and IsValid(self.Baseplate)) then return false end
	if Units.NearestHuman2(self.Pos) < RESCUE_NEAR2 then return false end
	local fd = PB.FakeDrive
	if fd and fd.Seen and fd.Seen(self.Pos) then return false end -- never in anyone's view either
	local path = self.Path
	if not path then return false end
	local spot, ground, idx
	for _, i in ipairs({ self.PathIdx + 1, self.PathIdx + 2, self.PathIdx, self.PathIdx - 1 }) do
		local waypoint = path[i]
		if waypoint and waypoint:DistToSqr(self.Pos) > RESCUE_MIN2 then
			local clearZ = self:ClearAt(waypoint.x, waypoint.y, waypoint.z, FLOOR_DZ)
			if clearZ then spot, ground, idx = waypoint, clearZ, i break end
		end
	end
	if not spot then return false end
	local here = GroundAt(self.Pos.x, self.Pos.y, self.Pos.z)
	self.RideH = here and math_Clamp(self.Pos.z - here, 0, 300) or self.RideH or 30
	self:Sleep(now)
	self:CaptureOffsets()
	local nextOne = path[idx + 1] or self.Order and self.Order.Pos
	local dYaw = 0
	if nextOne then dYaw = math_NormalizeAngle(math.deg(math.atan2(nextOne.y - spot.y, nextOne.x - spot.x)) - (self.GhostYaw or 0)) end
	self:GhostMove(spot.x, spot.y, ground + self.RideH + 6, dYaw)
	self.GhostPlaced, self.GhostSet = false, nil
	self.PathIdx = idx
	self:WakeUp("rescue")
	self.Rescues = (self.Rescues or 0) + 1
	self.StuckTime, self.StuckCount, self.StuckAnchor = 0, 0, nil
	self.GoalBest = nil
	Units.Rescued = Units.Rescued + 1
	return true
end
