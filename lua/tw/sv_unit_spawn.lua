-- Creation and activation: a Unit for a freshly pasted contraption (Units.Create), what it learned about its dupe
-- (Units.Hull), and activation (the AIO handed over, parts unfrozen, the drive self-test started). Unit methods on
-- Units.Meta (sv_unit.lua); loaded right after sv_unit.lua, before sv_unit_stall.lua (which reads Units.K.DRIVE_TEST).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_min, math_max, math_Clamp = math.min, math.max, math.Clamp
local Units = TW.Units
local Unit = Units.Meta

--- How each dupe drives, measured on real physics by its vehicles (Unit:LearnDrive, Unit:LearnTip): [dupe id] =
--- { BrakeDecel (u/s2), TurnRadius (u), TipKmh }. The corner planner of the next vehicle of that dupe starts from it
--- (Units.SeedHull).
Units.Hull = Units.Hull or {}
--- Flies base's colours over a vehicle's baseplate (drawn by sh_bare.lua).
function Units.SetFlag(plate, base)
	plate:SetNW2Entity("TW_FlagBase", base)
	local c = base.GetColorObj and base:GetColorObj()
	if c then plate:SetNW2Vector("TW_FlagColor", Vector(c.r, c.g, c.b)) end
end

function Units.HullFor(entry)
	local id = entry and entry.ID
	if id == nil then return nil end
	local hull = Units.Hull[id]
	if not hull then hull = {} Units.Hull[id] = hull end
	return hull
end
-- Saved with the map's learned data (sv_persist). A field is read back only as a number inside what LearnDrive can write.
local HULL_RANGE = { BrakeDecel = { 50, 2000 }, TurnRadius = { 30, 2000 }, TipKmh = { 12, 200 } }
local HULL_MAX = 512
function Units.ExportHull()
	local out = {}
	for id, hull in pairs(Units.Hull) do
		if next(hull) ~= nil then out[tostring(id)] = { BrakeDecel = hull.BrakeDecel, TurnRadius = hull.TurnRadius, TipKmh = hull.TipKmh } end
	end
	return out
end
function Units.ImportHull(data)
	if type(data) ~= "table" then return end
	local count = 0
	for id, src in pairs(data) do
		if count >= HULL_MAX then break end
		if type(src) == "table" then
			local hull = Units.Hull[id] or {}
			for key, range in pairs(HULL_RANGE) do
				local value = src[key]
				if type(value) == "number" and value >= range[1] and value <= range[2] and hull[key] == nil then hull[key] = value end
			end
			if next(hull) ~= nil then Units.Hull[id] = hull count = count + 1 end
		end
	end
end
TW.Adapt.Persist("Hull", function() return Units.ExportHull() end, function(d) Units.ImportHull(d) end) -- how each dupe drives (194)
function Units.SeedHull(unit)
	local hull = unit.Entry and unit.Entry.ID ~= nil and Units.Hull[unit.Entry.ID]
	if hull then unit.BrakeDecel, unit.TurnRadius = unit.BrakeDecel or hull.BrakeDecel, unit.TurnRadius or hull.TurnRadius end
end

function Units.Create(base, entry, entList, controllers)
	Units.NextId = Units.NextId + 1
	local diff = TW.DiffOf(base)
	local unit = setmetatable({
		Id = Units.NextId, Base = base, Entry = entry, Ents = entList, Controllers = controllers,
		Alive = true, Activated = false, Spawned = CurTime(), ActivateAt = CurTime() + 1.2,
		Role = TW.Vehicles.Role(entry), Traits = TW.TypeTraits(TW.Vehicles.Role(entry)), Power = TW.Vehicles.Power(entry), Price = TW.Vehicles.Price(entry),
		Diff = diff, Health = 1, Errors = 0,
		Path = nil, PathIdx = 1, Order = nil, PWM = 0, Turning = false,
		StuckTime = 0, StuckCount = 0, StuckTotal = 0, YieldTotal = 0, Why = "spawn", RouteTried = {}, RecoverUntil = 0, AvoidUntil = 0, AvoidBias = 0, YieldUntil = 0,
		AimOffset = Vector(), AimOffsetTarget = Vector(), NextAimRoll = 0, NextLase = 0, NextMissile = 0,
		SmokeUntil = 0, NextSmoke = 0, HaltUntil = 0, FlipTime = 0, LastHit = 0, KeyParts = {},
	}, Unit)
	Units.SeedHull(unit)

	for _, ent in ipairs(entList) do
		ent.TW_Unit = unit
		if IsValid(ent) and ent:GetClass() == "acf_baseplate" then Units.SetFlag(ent, base) end -- the flag's colour (sh_bare.lua)
	end
	if Units.GuardCrew then Units.GuardCrew(entList) end -- from the paste on: the spawn drop and every TW move
	Units.List[#Units.List + 1] = unit
	return unit
end

--- Overlap guard (dev/docs/HANG.md): the spawn spot is hull-checked once when the paste starts, but the incremental paste takes
--- many ticks and a wedged or reversing unit can move into the frozen new vehicle meanwhile. Unfreezing a contraption
--- inside another one gave VPhysics hundreds of deeply interpenetrating convex pairs and stalled the server for good
--- (gm_bigcity_improved, 600 s runs). Returns the intruding unit when at least SPAWN_INTRUDE_PARTS of its parts lie
--- inside this vehicle's bounding box (inset, so a neighbour merely touching it does not count).
local SPAWN_INTRUDE_PARTS, SPAWN_INSET, SPAWN_BLOCK_MAX = 3, 12, 20
-- Drive self-test length per stage, and the gap between two vehicles of one base being unfrozen (they leave in file).
local DRIVE_TEST, RELEASE_GAP = 3, 3
Units.K.DRIVE_TEST = DRIVE_TEST -- the drive self-test also runs in sv_unit_stall.lua
Units.LastRelease = Units.LastRelease or setmetatable({}, { __mode = "k" })
hook.Add("TW_BaseRemoved", "TW_Units", function(base)
	Units.LastRelease[base] = nil
	for _, u in ipairs(Units.ForBase(base)) do u:Despawn(0) end
end)
function Unit:SpawnIntruder()
	local own, x0, y0, z0, x1, y1, z1 = {}, math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) then
			own[ent] = true
			local mins, maxs = ent:WorldSpaceAABB()
			x0, y0, z0 = math_min(x0, mins.x), math_min(y0, mins.y), math_min(z0, mins.z)
			x1, y1, z1 = math_max(x1, maxs.x), math_max(y1, maxs.y), math_max(z1, maxs.z)
		end
	end
	if x1 - x0 <= SPAWN_INSET * 2 or y1 - y0 <= SPAWN_INSET * 2 or z1 - z0 <= SPAWN_INSET * 2 then return nil end
	local hits = {}
	for _, ent in ipairs(ents.FindInBox(Vector(x0 + SPAWN_INSET, y0 + SPAWN_INSET, z0 + SPAWN_INSET), Vector(x1 - SPAWN_INSET, y1 - SPAWN_INSET, z1 - SPAWN_INSET))) do
		local other = not own[ent] and ent.TW_Unit
		if other and other ~= self then
			local hitCount = (hits[other] or 0) + 1
			if hitCount >= SPAWN_INTRUDE_PARTS then return other end
			hits[other] = hitCount
		end
	end
	return nil
end

function Unit:Activate(now)
	now = now or CurTime()
	local last = Units.LastRelease[self.Base]
	if last and now - last < RELEASE_GAP then self.ActivateAt = last + RELEASE_GAP return end
	-- Never unfreeze into another vehicle: wait (frozen parts are static to the solver) and give up with a refund.
	local intruder = self:SpawnIntruder()
	if intruder then
		self.SpawnBlockedSince = self.SpawnBlockedSince or now
		self.Why = "spawn_blocked"
		if now - self.SpawnBlockedSince >= SPAWN_BLOCK_MAX then
			TW.MsgN(string.format("[TW-stall] DESPAWN unit %d %s why=spawn_blocked by unit %s for %d s (refunded, never unfrozen)",
				self.Id or 0, self.Entry and self.Entry.Name or "?", tostring(intruder.Id), SPAWN_BLOCK_MAX))
			if IsValid(self.Base) and self.Base.SetPoints then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
			return self:Despawn(0)
		end
		self.ActivateAt = now + 1
		return
	end
	self.SpawnBlockedSince = nil
	-- Pick the controller that is actually wired to a baseplate.
	local ctrl
	for _, controller in ipairs(self.Controllers) do
		if IsValid(controller) and IsValid(TW.ACFLink(controller, "Baseplate")) then ctrl = controller break end
	end
	if not ctrl then
		if CurTime() - self.Spawned > 2 and not self.Relinked then -- a link ACF lost or refused: drive it from the dupe's own baseplate
			self.Relinked = true
			local plate
			for _, ent in ipairs(self.Ents) do if IsValid(ent) and ent:GetClass() == "acf_baseplate" then plate = ent break end end
			for _, controller in ipairs(self.Controllers) do
				if IsValid(controller) and IsValid(plate) and controller.Link then
					local ok, linked, why = pcall(controller.Link, controller, plate)
					TW.MsgN(string.format("[TW-stall] RELINK %s controller to its baseplate: %s", self.Entry.Name or "?", ok and tostring(linked) .. " " .. tostring(why) or "error " .. tostring(linked)))
				end
			end
			if not IsValid(plate) then TW.MsgN("[TW-stall] RELINK " .. tostring(self.Entry.Name) .. ": the dupe has no valid baseplate (" .. #self.Ents .. " parts)") end
		end
		if CurTime() - self.Spawned > 4 then
			self.Entry.Error = "AIO controller has no baseplate linked"
			TW.MsgN("[TW-stall] DESPAWN " .. tostring(self.Entry.Name) .. " why=no_baseplate (AIO controller has none linked, even after a relink)")
			return self:Despawn(0)
		end
		return
	end

	self.Ctrl = ctrl
	local ctrlTable = ctrl:GetTable()
	self.T = ctrlTable
	self.Baseplate = TW.ACFLink(ctrlTable, "Baseplate")

	-- We are the driver: make sure the AIO is allowed to drive, aim and shoot.
	ctrl:SetDisableMobility(self.Static == true) -- an emplacement never drives (sv_emplace.lua)
	ctrl:SetDisableFiring(false)
	ctrl:SetDisableAIOCam(false)

	TW.Carry.Free(self.Ents)

	ctrlTable.KeyStates, ctrlTable.ActionStates = {}, {}
	self.Actions = ctrlTable.ActionStates
	ctrlTable.Active, ctrlTable.TurretLocked = true, false
	ctrlTable.CamParent, ctrlTable.CamOffset = ctrl, vector_origin
	ctrl:AnalyzeCams()

	self:SetTurrets(true)
	self:SetEngines(true)
	self:EngageGear1()

	self.CanNeutral = ctrlTable.CanNeutral and not (ctrlTable.CanSteer or ctrl:GetForceCarSteering())
	self.UsesFCS = IsValid(TW.ACFLink(ctrlTable, "TurretComputer")) or ctrl:GetEnableFCS()
	self.Footprint = (TW.Vehicles.Cache[self.Entry.ID] or {}).Footprint or 150
	self.HalfW = (TW.Vehicles.Cache[self.Entry.ID] or {}).HalfW or self.Footprint * 0.55
	self.Amphibious = (TW.Vehicles.Cache[self.Entry.ID] or {}).Amphibious or false
	self.Brain = TW.Brain.New("veh:" .. tostring(self.Entry.ID or self.Entry.Name), Units.MOVE_TOOLS) -- shared by every vehicle of this type
	self:RefreshWeapons()
	self:RefreshParts()

	local mass = 0
	for _, ent in ipairs(self.Ents) do
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		if phys and IsValid(phys) then mass = mass + phys:GetMass() end
	end
	self.InitialMass = math_max(mass, 1)
	self.LastHealth = 1

	local profile = self.Entry.Profile
	if not profile or (profile.When or 0) < os.time() - 86400 * 7 then
		TW.Vehicles.Profile(self.Entry, ctrl)
		self.Role, self.Power, self.Price = TW.Vehicles.Role(self.Entry), TW.Vehicles.Power(self.Entry), TW.Vehicles.Price(self.Entry)
		self.Traits = TW.TypeTraits(self.Role)
	end

	self.Activated = true
	self.ActivatedAt = CurTime()
	self.Pos = self.Baseplate:GetPos()
	self.SpawnPos = self.Pos
	local half = math_min(self.Footprint * 0.5, 120) -- waypoint shortcuts are checked for the real hull width
	self.ShortMins, self.ShortMaxs = Vector(-half, -half, 0), Vector(half, half, 40)
	if IsValid(self.Base) then Units.LastRelease[self.Base] = now end
	if not self.Static then self.TestUntil, self.TestStage, self.TestPos, self.TestYaw = now + DRIVE_TEST, 0, self.Pos, self.Baseplate:GetAngles().y end
	self.Vel = self.Baseplate:GetVelocity()
	hook.Run("TW_UnitReady", self)
end

--- Position and velocity of the plate, read once per tick however many lanes run on it (dev/docs/MODEL.md G4).
function Unit:ReadPose(bp, now)
	if self.PoseAt == now then return end
	self.PoseAt = now
	self.Pos = bp:GetPos()
	self.Vel = bp:GetVelocity()
end

--- Turrets on or off (an off turret is not slewed by ACF); ctrlTable: the controller table when self.T is not it (removal).
function Unit:SetTurrets(on, ctrlTable)
	self.TurretsOn, ctrlTable = on, ctrlTable or self.T
	if ctrlTable then TW.ACFEach(ctrlTable, "Turrets", function(turret) turret:TriggerInput("Active", on) end) end
end

--- One AIO controller call behind a breaker: ACF (or an addon hooked inside it) throwing here backs off only this call
--- (2, 4, 8 ... 30 s) and the vehicle carries on; the error is reported once per call name. Returns the call's success.
function Unit:AIO(name, now, ...)
	local off = self.AIOOff
	if off and now < (off[name] or 0) then return false end
	local controller = self.Ctrl
	local ok, err = pcall(controller[name], controller, ...)
	if ok then return true end
	off = off or {}
	self.AIOOff = off
	local fails = (self.AIOFails or {})[name] or 0
	self.AIOFails = self.AIOFails or {}
	self.AIOFails[name] = fails + 1
	off[name] = now + math_min(2 ^ (fails + 1), 30)
	if fails == 0 then TW.MsgN("[TW-outside] unit " .. tostring(self.Id) .. " " .. name .. " error, backing off: " .. tostring(err)) end
	return false
end

-- ACF's All-In-One lays the main gun at its ReloadAngle while the gun reloads, then back on the aim point (acf_controller/
-- modules/fire_control.lua ProcessTurrets). 0 turns that off, so "level on the turret" is a hair above it. An autoloader on the
-- turret loads only with the gun near level (acf_autoloader GetReloadEffAuto, ACF.AutoloaderMaxAngleDiff).
local LOADING_ANGLE = 0.01

function Unit:RefreshWeapons()
	local controller = self.Ctrl
	self.Gun1, self.Gun2, self.Gun3 = controller:GetGun1(), controller:GetGun2(), controller:GetGun3()
	local gun = self.Gun1
	local mv = IsValid(gun) and gun.BulletData and gun.BulletData.MuzzleVel or 0
	self.MuzzleVel = (mv > 0 and mv or 800) * 39.3701
	if IsValid(gun) and IsValid(gun.Autoloader) and controller.SetReloadAngle and controller:GetReloadAngle() == 0 then
		controller:SetReloadAngle(LOADING_ANGLE)
	end
end

--- Weak-spot candidates on this vehicle, for enemies with the Weakspot skill: its crew first (ACF knocks a vehicle out
--- when they are dead), then what kills or stops them.
function Unit:RefreshParts()
	local parts = {}
	local contraption = self.Ctrl and self.Ctrl:CFW_GetContraption()
	local byClass = contraption and contraption.entsbyclass
	if byClass then
		for _, class in ipairs({ "acf_crew", "acf_ammo", "acf_engine", "acf_fueltank" }) do
			for ent in pairs(byClass[class] or {}) do
				if IsValid(ent) then parts[#parts + 1] = ent end
				if #parts >= 12 then break end
			end
		end
	end
	self.KeyParts = parts
	self.Contraption = contraption
	if TW.Occupant then TW.Occupant.Ensure(contraption) end -- the seated crew are ACF's tracked occupants (sv_acf_occupant.lua)
end
