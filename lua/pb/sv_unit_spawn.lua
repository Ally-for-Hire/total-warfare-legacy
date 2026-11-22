-- Creation and activation: a Unit for a freshly pasted contraption (Units.Create), what it learned about its dupe
-- (Units.Hull), and activation (the AIO handed over, parts unfrozen, the drive self-test started). Unit methods on
-- Units.Meta (sv_unit.lua); loaded right after sv_unit.lua, before sv_unit_stall.lua (which reads Units.K.DRIVE_TEST).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local math_min, math_max, math_Clamp = math.min, math.max, math.Clamp
local Units = PB.Units
local Unit = Units.Meta

--- How each dupe drives, measured on real physics by its vehicles (Unit:LearnDrive): [dupe id] = { Vmax (u/s), Yaw
--- (pivot deg/s, tracked), BrakeDecel (u/s2), TurnRadius (u), Accel (low-speed u/s2), Climb (deg held) }. The corner planner of the next vehicle of that dupe
--- starts from it (Units.SeedHull) and fake drive moves it by it (FD.Learned is this table).
Units.Hull = Units.Hull or {}
function Units.HullFor(entry)
	local id = entry and entry.ID
	if id == nil then return nil end
	local h = Units.Hull[id]
	if not h then h = {} Units.Hull[id] = h end
	return h
end
-- Saved with the map's learned data (sv_persist). A field is read back only as a number inside what LearnDrive can write.
local HULL_RANGE = { Vmax = { 1, 5000 }, Yaw = { 1, 720 }, BrakeDecel = { 50, 2000 }, TurnRadius = { 30, 2000 }, Accel = { 1, 3000 }, Climb = { 1, 60 }, TipKmh = { 12, 200 } }
local HULL_MAX = 512
function Units.ExportHull()
	local out = {}
	for id, h in pairs(Units.Hull) do
		if next(h) ~= nil then out[tostring(id)] = { Vmax = h.Vmax, Yaw = h.Yaw, BrakeDecel = h.BrakeDecel, TurnRadius = h.TurnRadius, Accel = h.Accel, Climb = h.Climb, TipKmh = h.TipKmh } end
	end
	return out
end
function Units.ImportHull(data)
	if type(data) ~= "table" then return end
	local n = 0
	for id, src in pairs(data) do
		if n >= HULL_MAX then break end
		if type(src) == "table" then
			local h = Units.Hull[id] or {}
			for key, range in pairs(HULL_RANGE) do
				local v = src[key]
				if type(v) == "number" and v >= range[1] and v <= range[2] and h[key] == nil then h[key] = v end
			end
			if next(h) ~= nil then Units.Hull[id] = h n = n + 1 end
		end
	end
end
PB.Adapt.Persist("Hull", function() return Units.ExportHull() end, function(d) Units.ImportHull(d) end) -- how each dupe drives (194)
function Units.SeedHull(u)
	local h = u.Entry and u.Entry.ID ~= nil and Units.Hull[u.Entry.ID]
	if h then u.BrakeDecel, u.TurnRadius = u.BrakeDecel or h.BrakeDecel, u.TurnRadius or h.TurnRadius end
end

function Units.Create(base, entry, entList, controllers)
	Units.NextId = Units.NextId + 1
	local diff = PB.DiffOf(base)
	local u = setmetatable({
		Id = Units.NextId, Base = base, Entry = entry, Ents = entList, Controllers = controllers,
		Alive = true, Activated = false, Spawned = CurTime(), ActivateAt = CurTime() + 1.2,
		Role = PB.Vehicles.Role(entry), Traits = PB.TypeTraits(PB.Vehicles.Role(entry)), Power = PB.Vehicles.Power(entry), Price = PB.Vehicles.Price(entry),
		Diff = diff, NextFast = 0, NextSlow = 0, Health = 1, Errors = 0,
		Path = nil, PathIdx = 1, Order = nil, PWM = 0, Turning = false,
		StuckTime = 0, StuckCount = 0, StuckTotal = 0, YieldTotal = 0, Why = "spawn", RouteTried = {}, RecoverUntil = 0, AvoidUntil = 0, AvoidBias = 0, YieldUntil = 0,
		AimOffset = Vector(), AimOffsetTarget = Vector(), NextAimRoll = 0, NextLase = 0, NextMissile = 0,
		SmokeUntil = 0, NextSmoke = 0, HaltUntil = 0, FlipTime = 0, LastHit = 0, KeyParts = {},
	}, Unit)
	Units.SeedHull(u)

	for _, ent in ipairs(entList) do ent.PB_Unit = u end
	if Units.GuardCrew then Units.GuardCrew(entList) end -- from the paste on: the spawn drop and every PB move
	Units.List[#Units.List + 1] = u
	return u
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
hook.Add("PB_BaseRemoved", "PB_Units", function(base)
	Units.LastRelease[base] = nil
	for _, u in ipairs(Units.ForBase(base)) do u:Despawn(0) end
end)
function Unit:SpawnIntruder()
	local own, x0, y0, z0, x1, y1, z1 = {}, math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, e in ipairs(self.Ents) do
		if IsValid(e) then
			own[e] = true
			local a, b = e:WorldSpaceAABB()
			x0, y0, z0 = math_min(x0, a.x), math_min(y0, a.y), math_min(z0, a.z)
			x1, y1, z1 = math_max(x1, b.x), math_max(y1, b.y), math_max(z1, b.z)
		end
	end
	if x1 - x0 <= SPAWN_INSET * 2 or y1 - y0 <= SPAWN_INSET * 2 or z1 - z0 <= SPAWN_INSET * 2 then return nil end
	local hits = {}
	for _, e in ipairs(ents.FindInBox(Vector(x0 + SPAWN_INSET, y0 + SPAWN_INSET, z0 + SPAWN_INSET), Vector(x1 - SPAWN_INSET, y1 - SPAWN_INSET, z1 - SPAWN_INSET))) do
		local o = not own[e] and e.PB_Unit
		if o and o ~= self then
			local n = (hits[o] or 0) + 1
			if n >= SPAWN_INTRUDE_PARTS then return o end
			hits[o] = n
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
			MsgN(string.format("[PB-stall] DESPAWN unit %d %s why=spawn_blocked by unit %s for %d s (refunded, never unfrozen)",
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
	for _, c in ipairs(self.Controllers) do
		if IsValid(c) and IsValid(PB.ACFLink(c, "Baseplate")) then ctrl = c break end
	end
	if not ctrl then
		if CurTime() - self.Spawned > 2 and not self.Relinked then -- a link ACF lost or refused: drive it from the dupe's own baseplate
			self.Relinked = true
			local plate
			for _, e in ipairs(self.Ents) do if IsValid(e) and e:GetClass() == "acf_baseplate" then plate = e break end end
			for _, c in ipairs(self.Controllers) do
				if IsValid(c) and IsValid(plate) and c.Link then
					local ok, linked, why = pcall(c.Link, c, plate)
					MsgN(string.format("[PB-stall] RELINK %s controller to its baseplate: %s", self.Entry.Name or "?", ok and tostring(linked) .. " " .. tostring(why) or "error " .. tostring(linked)))
				end
			end
			if not IsValid(plate) then MsgN("[PB-stall] RELINK " .. tostring(self.Entry.Name) .. ": the dupe has no valid baseplate (" .. #self.Ents .. " parts)") end
		end
		if CurTime() - self.Spawned > 4 then
			self.Entry.Error = "AIO controller has no baseplate linked"
			MsgN("[PB-stall] DESPAWN " .. tostring(self.Entry.Name) .. " why=no_baseplate (AIO controller has none linked, even after a relink)")
			return self:Despawn(0)
		end
		return
	end

	self.Ctrl = ctrl
	local ctrlPlate = PB.ACFLink(ctrl, "Baseplate")
	if IsValid(ctrlPlate) then -- who removes a vehicle in its first seconds? (the didikrup LT2 loses all its parts at ~4.5 s)
		local u = self
		ctrlPlate:CallOnRemove("PB_EarlyRemove", function()
			if u.Alive and CurTime() - u.Spawned < 12 and not u.RemovalLogged then
				u.RemovalLogged = true
				local where = string.gsub(debug.traceback("", 2), "[\r\n]+%s*", " < ")
				MsgN("[PB-stall] baseplate of " .. tostring(u.Entry.Name) .. " removed " .. math.floor((CurTime() - u.Spawned) * 10) / 10 .. " s after spawn by " .. where:sub(1, 400))
			end
		end)
	end
	local t = ctrl:GetTable()
	self.T = t
	self.Baseplate = PB.ACFLink(t, "Baseplate")

	-- We are the driver: make sure the AIO is allowed to drive, aim and shoot.
	ctrl:SetDisableMobility(false)
	ctrl:SetDisableFiring(false)
	ctrl:SetDisableAIOCam(false)

	PB.Carry.Free(self.Ents)

	t.KeyStates, t.ActionStates = {}, {}
	self.Actions = t.ActionStates
	t.Active, t.TurretLocked = true, false
	t.CamParent, t.CamOffset = ctrl, vector_origin
	ctrl:AnalyzeCams()

	PB.ACFEach(t, "Turrets", function(turret) turret:TriggerInput("Active", true) end)
	self.TurretsOn = true
	self:SetEngines(true)
	self:EngageGear1()

	self.CanNeutral = t.CanNeutral and not (t.CanSteer or ctrl:GetForceCarSteering())
	self.UsesFCS = IsValid(PB.ACFLink(t, "TurretComputer")) or ctrl:GetEnableFCS()
	self.Footprint = (PB.Vehicles.Cache[self.Entry.ID] or {}).Footprint or 150
	self.HalfW = (PB.Vehicles.Cache[self.Entry.ID] or {}).HalfW or self.Footprint * 0.55
	self.Amphibious = (PB.Vehicles.Cache[self.Entry.ID] or {}).Amphibious or false
	self.Brain = PB.Brain.New("veh:" .. tostring(self.Entry.ID or self.Entry.Name), Units.MOVE_TOOLS) -- shared by every vehicle of this type
	self:RefreshWeapons()
	self:RefreshParts()

	local mass = 0
	for _, ent in ipairs(self.Ents) do
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		if phys and IsValid(phys) then mass = mass + phys:GetMass() end
	end
	self.InitialMass = math_max(mass, 1)
	self.LastHealth = 1

	local p = self.Entry.Profile
	if not p or (p.When or 0) < os.time() - 86400 * 7 then
		PB.Vehicles.Profile(self.Entry, ctrl)
		self.Role, self.Power, self.Price = PB.Vehicles.Role(self.Entry), PB.Vehicles.Power(self.Entry), PB.Vehicles.Price(self.Entry)
		self.Traits = PB.TypeTraits(self.Role)
	end

	self.Activated = true
	self.ActivatedAt = CurTime()
	self.Pos = self.Baseplate:GetPos()
	self.SpawnPos = self.Pos
	local half = math_min(self.Footprint * 0.5, 120) -- waypoint shortcuts are checked for the real hull width
	self.ShortMins, self.ShortMaxs = Vector(-half, -half, 0), Vector(half, half, 40)
	if IsValid(self.Base) then Units.LastRelease[self.Base] = now end
	self.TestUntil, self.TestStage, self.TestPos, self.TestYaw = now + DRIVE_TEST, 0, self.Pos, self.Baseplate:GetAngles().y
	self.Vel = self.Baseplate:GetVelocity()
	hook.Run("PB_UnitReady", self)
end

--- Position and velocity of the plate, read once per tick however many lanes run on it (dev/docs/MODEL.md G4).
function Unit:ReadPose(bp, now)
	if self.PoseAt == now then return end
	self.PoseAt = now
	self.Pos = bp:GetPos()
	self.Vel = self.Fake and self.FakeVel or bp:GetVelocity() -- a faked drive's parts are frozen: its speed is PB's
end

--- Turrets on or off (an off turret is not slewed by ACF).
function Unit:SetTurrets(on)
	self.TurretsOn = on
	if self.T then PB.ACFEach(self.T, "Turrets", function(turret) turret:TriggerInput("Active", on) end) end
end

--- One AIO controller call behind a breaker: ACF (or an addon hooked inside it) throwing here backs off only this call
--- (2, 4, 8 ... 30 s) and the vehicle carries on; the error is reported once per call name. Returns the call's success.
Units.AIOFaults = Units.AIOFaults or 0
function Unit:AIO(name, now, ...)
	local off = self.AIOOff
	if off and now < (off[name] or 0) then return false end
	local c = self.Ctrl
	local ok, err = pcall(c[name], c, ...)
	if ok then return true end
	off = off or {}
	self.AIOOff = off
	local n = (self.AIOFails or {})[name] or 0
	self.AIOFails = self.AIOFails or {}
	self.AIOFails[name] = n + 1
	off[name] = now + math_min(2 ^ (n + 1), 30)
	Units.AIOFaults = Units.AIOFaults + 1
	if n == 0 then MsgN("[PB-outside] unit " .. tostring(self.Id) .. " " .. name .. " error, backing off: " .. tostring(err)) end
	return false
end

function Unit:RefreshWeapons()
	local c = self.Ctrl
	self.Gun1, self.Gun2, self.Gun3 = c:GetGun1(), c:GetGun2(), c:GetGun3()
	local g = self.Gun1
	local mv = IsValid(g) and g.BulletData and g.BulletData.MuzzleVel or 0
	self.MuzzleVel = (mv > 0 and mv or 800) * 39.3701
end

--- Weak-spot candidates on this vehicle, for enemies with the Weakspot skill.
function Unit:RefreshParts()
	local parts = {}
	local con = self.Ctrl and self.Ctrl:CFW_GetContraption()
	local byClass = con and con.entsbyclass
	if byClass then
		for _, class in ipairs({ "acf_ammo", "acf_crew", "acf_engine", "acf_fueltank" }) do
			for ent in pairs(byClass[class] or {}) do
				if IsValid(ent) then parts[#parts + 1] = ent end
				if #parts >= 12 then break end
			end
		end
	end
	self.KeyParts = parts
	self.Contraption = con
end
