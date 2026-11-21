-- NPC vehicle brain. One Unit drives one pasted ACF contraption through its All-In-One controller.
--
-- How the AIO is driven without a player: the controller's own Think() only runs while a valid
-- Driver sits in its seat, so we leave Driver empty, mark it Active, and call the same per-module
-- processors it would call (ProcessTurrets / ProcessGuns / ProcessDrivetrain / ...) at our own
-- cadence, feeding them through the same ActionStates table player keybinds write to. Every ACF
-- rule (crew, turret control, gun alignment gates, reload, brakes, shifting) therefore still applies.
--
-- Cadence: fast tick 10 Hz (aim, fire, steer), slow tick 2 Hz (sense, health, stuck, avoidance).
-- All ticks run inside the scheduler budget, round-robin across units.

local CurTime, IsValid, Vector, Angle = CurTime, IsValid, Vector, Angle
local math_abs, math_min, math_max, math_Clamp, math_rad, math_deg, math_cos, math_exp, math_sqrt =
	math.abs, math.min, math.max, math.Clamp, math.rad, math.deg, math.cos, math.exp, math.sqrt
local math_NormalizeAngle, math_random, math_Rand = math.NormalizeAngle, math.random, math.Rand
local util_TraceLine, util_TraceHull = util.TraceLine, util.TraceHull

-- The shared spatial grid (sv_grid.lua) is loaded by the autorun first; a Lua refresh mid-game can reload this file
-- without it (seen live: "field 'Grid' (a nil value)"), so load it here when missing.
if not PB.Grid and include and file and file.Exists and file.Exists("pb/sv_grid.lua", "LUA") then include("pb/sv_grid.lua") end

PB.Units = PB.Units or {}
local Units = PB.Units
local WP_BELOW, WP_ABOVE = 120, 240 -- a waypoint counts as reached with the baseplate this far under / over it
Units.List = Units.List or {}
Units.NextId = Units.NextId or 0
-- Route choice learns per (goal area, vehicle size): which cost mode (see PB.Nav.Modes) reached the goal without a stuck event.
Units.Route = Units.Route or PB.Adapt.New({ Name = "route" })
PB.Adapt.PersistSelector("Route", function() return Units.Route end)
local ROUTE_PRIOR, MODE_INDEX = { std = 0.6, wide = 0.5, alt = 0.35 }, { std = 1, wide = 2, alt = 3 }
-- The "reach" outcome's tools (sv_brain.lua): PB's vehicle lanes, the three route styles on the general nav graph, and
-- driving straight at the goal. Each vehicle keeps its own record; nothing is shared or trained.
Units.MOVE_TOOLS = {
	lane   = { Prior = 0.65, Min = 15, Max = 150 },
	std    = { Prior = 0.55, Min = 15, Max = 150 },
	wide   = { Prior = 0.5,  Min = 15, Max = 150 },
	alt    = { Prior = 0.4,  Min = 15, Max = 150 },
	direct = { Prior = 0.2,  Min = 10, Max = 60 },
}
local REACH_SPEED, REACH_GAIN, REACH_STALL = 250, 200, 12
Units.StallLogs = Units.StallLogs or 0
local WET_GIVEUP = 6 -- water escapes in a row (3 s apart) before a drowning vehicle is refunded
Units.StallWhy, Units.StallLogT0 = Units.StallWhy or {}, Units.StallLogT0 or 0 -- every stall by cause (never capped; pb_live report)
-- Chokes: 256 u map cells where a hull of this width class (footprint / 60, like the route context) got wedged against the world
-- (blocked_world). Each stuck event is a failure, a unit that gets away at the first wiggle is a (half) success; the estimate
-- fades as reports arrive (PB.Adapt decay) and is saved per map. A* adds cost around bad cells for that width class
-- (Units.ChokeAvoid), and spawn spots near them lose prior (Units.ChokePenalty). Nothing is listed by hand.
Units.Choke = Units.Choke or PB.Adapt.New({ Name = "choke", Decay = 0.9 })
PB.Adapt.PersistSelector("Choke", function() return Units.Choke end) -- wedge cells per hull width (mobility-3)
local CHOKE_PRIOR, CHOKE_R, CHOKE_W = 1, 330, 12
function Units.ChokeCtx(footprint) return "c:" .. math.floor((footprint or 150) / 60) end
function Units.ChokeKey(pos) return math.floor(pos.x / 256) .. "," .. math.floor(pos.y / 256) end

--- Calls Fn(centre Vector, badness 0..1) for every bad cell of the width class (at most 48, the worst first is not needed:
--- unlearned cells are not stored at all).
local function EachChoke(footprint, fn)
	local c = Units.Choke.Stats[Units.ChokeCtx(footprint)]
	if not c then return end
	local n = 0
	for key, e in pairs(c) do
		local bad = 1 - (e.Win + 2 * CHOKE_PRIOR) / (e.Win + e.Lose + 2)
		local x, y = string.match(key, "^(-?%d+),(-?%d+)$")
		if bad > 0.2 and x then
			n = n + 1
			if n > 48 then return end
			fn(Vector(tonumber(x) * 256 + 128, tonumber(y) * 256 + 128, 0), bad)
		end
	end
end

--- Appends {pos, radiusSqr, weight} A* avoidances (flat: nodes are matched on x/y only, see Units.ChokeFlat) for a hull.
function Units.ChokeAvoid(footprint, avoid)
	EachChoke(footprint, function(pos, bad)
		if #avoid < 40 then avoid[#avoid + 1] = { pos, CHOKE_R * CHOKE_R, bad * CHOKE_W, true } end
	end)
end

--- Spawn-spot penalty (0..): bad cells within 350 u of the 700 u leg a vehicle drives first, so the roster leaves the yard
--- by a way that has not wedged this width before.
function Units.ChokePenalty(footprint, from, yaw)
	local dir, pen = Angle(0, yaw, 0):Forward(), 0
	EachChoke(footprint, function(pos, bad)
		local d = pos - from
		d.z = 0
		local t = math.Clamp(d:Dot(dir), 0, 700)
		if (d - dir * t):LengthSqr() < 350 * 350 then pen = pen + bad end
	end)
	return pen
end

local Unit = Units.Meta or {}
Unit.__index = Unit
Units.Meta = Unit

local FAST_DT, SLOW_DT = 0.1, 0.5
local IDLE_AIM_DT, MASS_EVERY, TURRET_REST = 0.5, 30, 2 -- calm turret rest rate; fallback health re-sum (s); calm s before turrets go off
-- Break contact (Unit:BreakContact): unseen hits within the window, sideways move, cooldown
local UNSEEN_HITS, UNSEEN_WINDOW, RELOCATE_DIST, RELOCATE_COOLDOWN = 3, 20, 700, 30
local SLEEP_AFTER, SLEEP_CALM, SLEEP_SENSE = 3, 15, 1 -- dormancy (Unit:Sleep): calm seconds before, calm window, think interval asleep
-- Ghost travel (Unit:GhostStep): enter beyond GHOST_FAR from every human, turn real inside GHOST_NEAR; step rate, speed, turn
local GHOST_FAR2, GHOST_NEAR2, GHOST_DT, GHOST_SPEED, GHOST_TURN = 7000 * 7000, 6000 * 6000, 0.2, 250, 45
-- Driving has its own faster lane: at 10 Hz every steering input lasted 100 ms and brake-steered hulls overshot,
-- corrected and overshot again. Drive decisions and ProcessDrivetrain (a few input writes) are cheap.
local DRIVE_DT = 1 / 15
-- Drive level of detail (PLAN Phase 7): a vehicle far from every player (LOD_FAR), out of contact and not recovering
-- steps its drive lane at DRIVE_DT_FAR while it is on course (heading error under LOD_ON_COURSE degrees: only small
-- corrections); a real turn, contact or block brings it back to DRIVE_DT at once (turns need the fine lane: brake-steered
-- hulls overshoot at 10 Hz). Far/near is decided at the slow rate. A vehicle parked in a hold and lined up on its threat
-- (Unit:Drive's hold branch braking) has nothing to steer either and also steps at DRIVE_DT_FAR, near players or not.
local DRIVE_DT_FAR, DRIVE_LOD_FAR2, LOD_ON_COURSE = 1 / 5, 8000 * 8000, 12
-- The fast lane (turret rest, fire, guidance, gear shifts) of such a far, calm vehicle steps at FAST_DT_FAR: Sense runs in
-- the slow step and clears DriveFar the moment a target appears, so no reaction waits on it.
local FAST_DT_FAR = 0.4
local STEER_LEAD = 0.3   -- s of turning momentum to anticipate (yaw rate * lead is where the nose ends up)
-- Inputs hold for a minimum time before they may change: flipping every tick made hulls twitch, wheeled ones worst.
local TURN_HOLD, TURN_HOLD_WHEELS, THROTTLE_HOLD = 0.3, 0.5, 0.25
local CAP_RESUME = 0.85 -- the brake lets go below this fraction of a speed cap
local TIGHT_FOR = 4      -- s after a block or stuck event in which the unit drives in precision mode
local UP = Vector(0, 0, 1)
local KMH = 0.09144 -- u/s -> km/h (matches the AIO's own conversion)

function Units.All() return Units.List end
function Units.Count() return #Units.List end

function Units.ForBase(base)
	local out = {}
	for _, u in ipairs(Units.List) do if u.Base == base and u.Alive then out[#out + 1] = u end end
	return out
end

local function Remove(u)
	for i = #Units.List, 1, -1 do
		if Units.List[i] == u then table.remove(Units.List, i) end
	end
	-- Entity-keyed caches are weak, but a removed entity's Lua object outlives it while anything refers to it: clear them
	if u.Ctrl and PB.Chips and PB.Chips.ByCtrl then PB.Chips.ByCtrl[u.Ctrl] = nil end
end

-- Creation & activation --------------------------------------------------------------------------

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
local HULL_RANGE = { Vmax = { 1, 5000 }, Yaw = { 1, 720 }, BrakeDecel = { 50, 2000 }, TurnRadius = { 30, 2000 }, Accel = { 1, 3000 }, Climb = { 1, 60 } }
local HULL_MAX = 512
function Units.ExportHull()
	local out = {}
	for id, h in pairs(Units.Hull) do
		if next(h) ~= nil then out[tostring(id)] = { Vmax = h.Vmax, Yaw = h.Yaw, BrakeDecel = h.BrakeDecel, TurnRadius = h.TurnRadius, Accel = h.Accel, Climb = h.Climb } end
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
	local diff = PB.Difficulty[math_Clamp(base:GetDifficulty(), 1, 4)]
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
Units.LastRelease = Units.LastRelease or setmetatable({}, { __mode = "k" })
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

	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) and not IsValid(ent:GetParent()) then
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then phys:EnableMotion(true) phys:Wake() end
		end
	end

	t.KeyStates, t.ActionStates = {}, {}
	self.Actions = t.ActionStates
	t.Active, t.TurretLocked = true, false
	t.CamParent, t.CamOffset = ctrl, vector_origin
	ctrl:AnalyzeCams()

	PB.ACFEach(t, "Turrets", function(turret) turret:TriggerInput("Active", true) end)
	self.TurretsOn = true
	for engineValue in pairs(t.Engines or {}) do if IsValid(engineValue) then engineValue:TriggerInput("Active", true) end end
	local gbValue = PB.ACFLink(t, "Gearbox") if IsValid(gbValue) then gbValue:TriggerInput("Gear", 1) end
	for gb in pairs(t.GearboxEnds or {}) do if IsValid(gb) then gb:TriggerInput("Gear", 1) end end
	for gb in pairs(t.GearboxIntermediates or {}) do if IsValid(gb) then gb:TriggerInput("Gear", 1) end end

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

-- Actions -----------------------------------------------------------------------------------------

function Unit:Act(name, state)
	self.Actions[name] = state and true or false
end

function Unit:ReleaseAll()
	if not self.Actions then return end
	for k in pairs(self.Actions) do self.Actions[k] = false end
end

-- Orders & pathing --------------------------------------------------------------------------------

--- Order = { Type = "capture"|"defend"|"attack"|"retreat"|"hold", Zone = ent|nil, Pos = Vector }
local GIVEUP_MEMORY, GIVEUP_R2 = 90, 800 * 800

--- True when Pos is near a goal this unit already failed to reach (ladder ran out twice) in the last GIVEUP_MEMORY s.
function Unit:GoalBad(pos, now)
	for i = #(self.BadGoals or {}), 1, -1 do
		local g = self.BadGoals[i]
		if now - g.At > GIVEUP_MEMORY then table.remove(self.BadGoals, i)
		elseif pos and g.Pos:DistToSqr(pos) < GIVEUP_R2 then return true end
	end
	return false
end

function Unit:SetOrder(order)
	if self.Dormant then self:WakeUp("order") end
	self.Order = order
	self.Arrived = false
	self.InHold = false
	self.HdI, self.HdYaw, self.HdNext, self.HullDownSpot = nil, nil, 0, nil
	self.StuckCount = 0
	self.LadderLoops = 0
	self.GoalBest, self.GoalBestT = nil, CurTime()
	self.RouteTried = {}
	self.RouteReported = true -- an order replaced mid-route says nothing about that route
	if self.Reach then self.Reach:Abort() end
	self.Reach, self.ReachExclude = nil, {}
	if order and order.Pos then self:BeginReach(CurTime()) end
	self:Repath()
end

--- Starts one attempt at reaching the order's goal with a tool drawn from this vehicle's own record (sv_brain.lua).
function Unit:BeginReach(now)
	local goal = self.Order and self.Order.Pos
	if not (goal and self.Brain and self.Pos) then return end
	local me = self
	local function Left() local d = me.Pos - goal d.z = 0 return d:Length() end
	-- The right tool depends on where from and where to: coarse cells (4096 u), falling back to the type's overall record.
	local outcome = string.format("reach:%d:%d:%d:%d", math.floor(self.Pos.x / 4096), math.floor(self.Pos.y / 4096), math.floor(goal.x / 4096), math.floor(goal.y / 4096))
	-- What routes to this area did for every vehicle of this size (Units.Route) is where this type's brain starts.
	local priors, ctx = self.ReachPriors or {}, self:RouteContext(goal)
	self.ReachPriors = priors
	for k, t in pairs(Units.MOVE_TOOLS) do priors[k] = Units.Route:Estimate(ctx, k, t.Prior) end
	self.Reach = self.Brain:Begin(outcome, { Progress = Left, Done = function() return me.Arrived end, Gain = REACH_GAIN,
		Stall = REACH_STALL, Expected = Left() / REACH_SPEED + 8 }, now, self.ReachExclude, priors)
	self.RouteKey = self.Reach.Key
end

local function Avoidances(u)
	local avoid = {}
	for _, base in ipairs(PB.ActiveBases()) do
		if PB.BasesHostile(base, u.Base) then
			local r = base:GetExclusion() * 1.1
			avoid[#avoid + 1] = { base:GetPos(), r * r, 25 }
		else
			-- A friendly base's console is solid and the nav graph does not know it: routes past it wedged hulls side-on
			-- against it (live, gm_construct: first stalls of 9 vehicles 104-135 u from their own base). Steer wide.
			local r = 160 + (u.Footprint or 150) * 0.6
			avoid[#avoid + 1] = { base:GetPos(), r * r, 6, true }
		end
	end
	if u.Diff.Flank and u.Order and u.Order.Type ~= "retreat" then
		-- Flanking: approach enemy-held ground away from where enemy armor was last seen.
		for _, o in ipairs(Units.List) do
			if o.Alive and o.Pos and PB.BasesHostile(o.Base, u.Base) then
				avoid[#avoid + 1] = { o.Pos, 1800 * 1800, u.Traits.Flank }
			end
			if #avoid > 24 then break end
		end
	end
	Units.ChokeAvoid(u.Footprint, avoid)
	return avoid
end

Units.Avoidances = Avoidances

--- The route learner's context: hull size class and the goal's 1024 u cell.
function Unit:RouteContext(goal)
	return "r:" .. math.floor((self.Footprint or 150) / 60) .. ":" .. math.floor(goal.x / 1024) .. ":" .. math.floor(goal.y / 1024)
end

--- Route choice: the cost mode is picked per (goal area, vehicle size) by what reached the goal before (PB.Adapt), skipping
--- modes already tried on this order. Wide vehicles ask for corridors at least as wide as their hull.
function Unit:Repath()
	if not self.Order or not self.Pos then return end
	local goal = self.Order.Pos
	-- A goal in water (an order spot on a shore) becomes the nearest dry nav node for a vehicle that cannot swim (live:
	-- hold orders on gm_construct's lakeshore put tracked SPGs in the water, 24 escapes in 25 min). Holding allows 900 u.
	if not self.Amphibious and Units.Wet(goal.x, goal.y, goal.z) then goal = Units.DryNear(goal) or goal end
	local ctx = self:RouteContext(goal)
	local fp = self.Footprint or 150
	local opts = {}
	for _, k in ipairs(PB.Nav.Modes) do
		if not self.RouteTried[k] then opts[#opts + 1] = { Key = k, Prior = ROUTE_PRIOR[k] or 0.4 } end
	end
	if #opts == 0 then
		self.RouteTried = {} -- everything failed once: start over, the learned estimates still order them
		for _, k in ipairs(PB.Nav.Modes) do opts[#opts + 1] = { Key = k, Prior = ROUTE_PRIOR[k] or 0.4 } end
	end
	local key = self.Reach and self.Reach.Key or Units.Route:Choose(ctx, opts) or "std"
	self.RouteKey, self.RouteCtx, self.RouteReported, self.RouteStuck = key, ctx, false, false
	self.PathPending = true
	-- A straight drive must stay dry (sampled every 200 u), unless the vehicle swims; otherwise it is a normal route.
	if key == "direct" and not self.Amphibious and util.PointContents then
		local from, d = self.Pos, goal - self.Pos
		local steps = math_max(1, math.floor(d:Length() / 200))
		for i = 1, steps do
			local p = from + d * (i / steps)
			p.z = p.z + 24
			if bit.band(util.PointContents(p) or 0, CONTENTS_WATER) ~= 0 then key = "std" self.RouteKey = "std" break end
		end
	end
	if key == "direct" then -- the attempt drives straight at the goal; avoidance and the drive probe cope with obstacles
		self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "direct", { goal }, false, 1
		return
	end
	local planner = (key == "lane" and PB.VNav and PB.VNav.Ready) and PB.VNav.Request or PB.Nav.Request
	planner(self, self.Pos, goal, Avoidances(self), function(path, why)
		self.PathPending = false
		if not self.Alive then return end
		self.PathWhy = why
		self.Path = path or { goal } -- no graph route: drive straight and let avoidance cope
		self.PathFallback = path == nil
		self.PathIdx = 1
	end, { Width = fp * 1.1, Mode = MODE_INDEX[key] or 1, Seed = self.Id + self.StuckTotal, Water = self.Amphibious,
		Need = PB.VNav and PB.VNav.NeedClass and PB.VNav.NeedClass(self.HalfW or fp * 0.55) })
end

--- Tells PB.Adapt how the current route did (0 = failed, 1 = arrived clean). Once per route.
function Unit:ReportRoute(outcome)
	if self.RouteReported or not self.RouteKey then return end
	self.RouteReported = true
	Units.Route:Report(self.RouteCtx, self.RouteKey, outcome, "unit:" .. self.Id)
end

--- Spawn-spot learning: 1 = this spot's vehicle got away (travelled), 0 = it stalled. Once per unit.
function Unit:ReportSpot(outcome)
	if self.SpotDone or not self.SpawnPos then return end
	self.SpotDone = true
	local v = PB.Vehicles
	if v and v.SpotKey and IsValid(self.Base) then v.Spot:Report(v.SpotCtx(self.Base:GetPos()), v.SpotKey(self.SpawnPos), outcome, "unit:" .. self.Id) end
end

local LegOut = {}
local LegData = { output = LegOut, mask = MASK_SOLID_BRUSHONLY }
local LegFrom, LegTo = Vector(), Vector()
local WALL_REPLAN_S, WALL_HOLD_S, LEG_SLACK = 3, 2, 200
--- The obstacle probe hit the world: does the leg to the waypoint itself go through it? Then sidestepping only turns the
--- vehicle back into the wall once the sidestep ends (owner: it rams the wall for a few seconds). A straight try, the
--- stand-in path after a failed search or the old path while a new one is pending is dropped for a planned route at
--- once (a straight reach attempt fails, so the brain learns it here); a planned leg through a wall is marked bad and
--- planned again. The vehicle brakes for WALL_HOLD_S s or until the route arrives. At most once per WALL_REPLAN_S s.
--- True when it re-planned (the caller skips the sidestep).
function Unit:WallAhead(now)
	local wp = self:Waypoint()
	if not wp or now < (self.WallReplanT or -99) + WALL_REPLAN_S then return false end
	local dx, dy = wp.x - self.Pos.x, wp.y - self.Pos.y
	local len = math_sqrt(dx * dx + dy * dy)
	if len < LEG_SLACK then return false end
	if not self.LegMins then
		local half = math_min((self.Footprint or 150) * 0.4, 100)
		self.LegMins, self.LegMaxs = Vector(-8, -half, 0), Vector(8, half, 50)
	end
	LegFrom:SetUnpacked(self.Pos.x, self.Pos.y, self.Pos.z + 16)
	LegTo:SetUnpacked(wp.x, wp.y, math_max(wp.z, self.Pos.z) + 16)
	LegData.start, LegData.endpos, LegData.filter, LegData.mins, LegData.maxs = LegFrom, LegTo, self.T.Filter, self.LegMins, self.LegMaxs
	util_TraceHull(LegData)
	if not LegOut.Hit or LegOut.Fraction * len > len - LEG_SLACK or (LegOut.HitNormal and LegOut.HitNormal.z >= 0.7) then return false end
	self.WallReplanT, self.WallHoldUntil = now, now + WALL_HOLD_S
	Units.WallReplans = (Units.WallReplans or 0) + 1
	if self.PathWhy == "direct" or self.PathFallback or self.PathPending then
		self.RouteTried.direct = true
		if self.PathWhy == "direct" then self:ReportRoute(0) end
		local try = self.Reach
		if try and try.Key == "direct" and try.Finish then
			try:Finish("stalled", now)
			self.ReachExclude[try.Key] = true
			self:BeginReach(now)
		end
	else
		PB.Nav.MarkBad(LegOut.HitPos, 4)
	end
	self:Repath()
	return true
end

local SPAWN_ESCAPE_S, SPAWN_ESCAPE_R2 = 45, 1500 * 1500
--- Whether this vehicle got away from its spawn spot: 1500 u away is a good spot; SPAWN_ESCAPE_S s of wanting to move
--- while still inside that radius is a bad one, reported then instead of only when the watchdog recycles it, so the
--- next vehicle from this base is not sent to the same walled-in spot (bigcity: generations stuck in one yard).
function Unit:SpawnEscape(now)
	if self.SpotDone or not self.SpawnPos then return end
	if self.Pos:DistToSqr(self.SpawnPos) > SPAWN_ESCAPE_R2 then self:ReportSpot(1) return end
	local last = self.EscapeT or now
	self.EscapeT = now
	if self.WantsMove then self.EscapeS = (self.EscapeS or 0) + math_min(now - last, 2) end
	if (self.EscapeS or 0) >= SPAWN_ESCAPE_S then self:ReportSpot(0) end
end

function Unit:Waypoint()
	local p = self.Path
	return p and p[self.PathIdx]
end

-- Targeting ---------------------------------------------------------------------------------------

local TrOut = {}
local TrData = { output = TrOut, mask = MASK_SHOT }

local function TargetHostile(u, ply)
	return PB.PlayerHostileTo(ply, u.Base)
end

--- Muzzle position, computed once per tick (aim, line of sight and fire checks all ask; dev/docs/MODEL.md G6). Callers
--- must not modify the returned Vector.
function Unit:Muzzle()
	local now = CurTime()
	if self.MuzzleAt == now and self.MuzzlePos then return self.MuzzlePos end
	local g = self.Gun1
	local p = IsValid(g) and g:LocalToWorld(g.Muzzle or vector_origin) or self.Pos + UP * 70
	self.MuzzleAt, self.MuzzlePos = now, p
	return p
end

--- Line of sight from our muzzle to Point; returns visible, hitEntity.
--- Line of sight from the muzzle to Point; a hit entity counts as seen when TargetCheck(Hit, Arg) says it is the target.
-- Sight is blocked by anything more than SIGHT_SLACK u short of the aim point (a share of the distance let a wall 300 u in
-- front of a target 10 000 u away count as clear: vehicles saw through buildings).
local SIGHT_SLACK = 40
function Units.Unblocked(fraction, dist) return (1 - fraction) * dist <= SIGHT_SLACK end

--- The current target after a look: a visible look refreshes where it is; an unseen one keeps where it was last seen.
function Units.Refresh(cur, look, now)
	cur.Visible, cur.D = look.Visible, look.D
	if look.Visible then cur.Point, cur.LastSeen = look.Point, now end
end

--- Whether a candidate may become a new target: one in sight, or the vehicle that hit this one in the last 6 s (heard).
function Units.MayAcquire(u, c, visible, now)
	return visible or (c.Unit ~= nil and c.Unit == u.LastAttacker and now - (u.LastHit or -99) < 6)
end

function Unit:CanSee(point, targetCheck, arg)
	local from = self:Muzzle()
	TrData.start = from
	TrData.endpos = point
	TrData.filter = self.T.Filter
	util_TraceLine(TrData)
	if Units.Unblocked(TrOut.Fraction, from:Distance(point)) then return true, nil end
	local hit = TrOut.Entity
	if IsValid(hit) and targetCheck(hit, arg) then return true, hit end
	return false, hit
end

local SOFT_AIM_Z = 20 -- u above a soldier's feet
local function AimPointFor(u, tgt)
	if tgt.Unit then
		local o = tgt.Unit
		if u.Diff.Weakspot and #o.KeyParts > 0 then
			-- Keep a chosen part for a while; switch if it dies.
			local part = tgt.Part
			if not IsValid(part) then
				part = o.KeyParts[math_random(#o.KeyParts)]
				tgt.Part = IsValid(part) and part or nil
			end
			if IsValid(part) then return part:WorldSpaceCenter() end
		end
		return IsValid(o.Baseplate) and o.Baseplate:WorldSpaceCenter() + UP * 30 or o.Pos
	end
	if tgt.Npc then
		-- A soldier is aimed at near the knees: a shot a little high still hits the body, a low one bursts at his feet.
		-- Aimed at the chest, every high miss cleared his head and landed far behind him (owner: infantry overshot).
		if not IsValid(tgt.Npc) then return vector_origin end
		local p = tgt.Npc:GetPos() -- a new Vector per call, as WorldSpaceCenter was: callers may keep it as a seen point
		p.z = p.z + SOFT_AIM_Z
		return p
	end
	if tgt.Con then return IsValid(tgt.Ent) and tgt.Ent:WorldSpaceCenter() or vector_origin end
	local p = tgt.Ply
	local veh = p:GetVehicle()
	if IsValid(veh) then return veh:WorldSpaceCenter() end
	local feet = p:GetPos() -- on foot: the same low aim as a soldier
	feet.z = feet.z + SOFT_AIM_Z
	return feet
end

-- Guns above SMALL_CALIBER mm fire on soldiers only when they carry anti-armour weapons (PB_AT).
local SMALL_CALIBER = 30
local function SmallGun(g) return IsValid(g) and (tonumber(g.Caliber) or 0) <= SMALL_CALIBER end
local function GunMayHit(g, tgt) return not tgt.Npc or tgt.Npc.PB_AT or SmallGun(g) end
Units.TestGunMayHit = GunMayHit
Units.AimPointFor = AimPointFor -- tests

-- Any weapon but a machine gun or a smoke launcher lets a vehicle engage anything it can see on the map; machine-gun
-- vehicles keep pb_engage_range.
local MG_CLASSES = { MG = true, HMG = true, SL = true }
local function RealGun(g) return IsValid(g) and not MG_CLASSES[g.Class] end
local MapReach
local function MapSize()
	if not MapReach then
		local ok, mins, maxs = pcall(function() return game.GetWorld():GetModelBounds() end)
		local d = ok and mins and maxs and mins:Distance(maxs) or 0
		MapReach = d > 20000 and d or 60000
	end
	return MapReach
end
function Unit:EngageRange()
	if RealGun(self.Gun1) or RealGun(self.Gun2) or RealGun(self.Gun3) then return MapSize() end
	return math_min(PB.CV.EngageRange:GetFloat(), PB.Grid.MaxRange())
end

-- Sense works on pooled candidate records (no tables or closures per call); a new target gets its own copy.
local SPool, SCands, SN = {}, {}, 0
local function AddCand(unit, npc, ply, d, power, con, ent)
	SN = SN + 1
	local c = SPool[SN]
	if not c then c = {} SPool[SN] = c end
	c.Unit, c.Npc, c.Ply, c.D, c.Power, c.Part, c.Visible, c.Point = unit, npc, ply, d, power, nil, nil, nil
	c.Con, c.Ent = con, ent
	SCands[SN] = c
end
local function ByD(a, b) return a.D < b.D end
local function SameTarget(a, b)
	return (a.Unit and b.Unit == a.Unit) or (a.Ply and b.Ply == a.Ply) or (a.Npc and b.Npc == a.Npc) or (a.Con and b.Con == a.Con)
end
local function IsTarget(hit, c)
	if c.Unit then return hit.PB_Unit == c.Unit end
	if c.Npc then return hit == c.Npc end
	if c.Con then return hit.CFW_GetContraption ~= nil and PB.Infantry.ConOf(hit) == c.Con end
	local veh = c.Ply:GetVehicle()
	return hit == c.Ply or hit == veh
		or (hit.CFW_GetContraption and IsValid(veh) and hit:CFW_GetContraption() == veh:CFW_GetContraption())
end

local SNear, SPos = {}, Vector()
function Unit:Sense(now)
	local range = self:EngageRange()
	local range2 = range * range
	local myPos = self.Pos
	for i = SN, 1, -1 do SCands[i] = nil end
	SN = 0

	-- Only what the grid finds near us is examined (dev/docs/MODEL.md G3: a superset of everything in range; the exact
	-- tests below are the same as scanning every vehicle, soldier and player).
	local grid = PB.Grid
	grid.Build(now)
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	local myBase = self.Base
	local safe = PB.CV.SafeZone:GetBool()
	local riflemen = SmallGun(self.Gun1) or SmallGun(self.Gun2)
	for i = 1, grid.Near(myPos.x, myPos.y, range, SNear) do
		local slot = SNear[i]
		local k, r = kind[slot], ref[slot]
		if k == 1 then
			local o = r
			-- No spawn camping: a unit still at home is fair game only while it fights (has a visible target).
			if o ~= self and o.Alive and o.Activated and o.Pos and PB.BasesHostile(o.Base, myBase) and not o.InSafe
				and not (safe and o.AtHome and not (o.Target and o.Target.Visible)) then
				local d = o.Pos:DistToSqr(myPos)
				if d < range2 then AddCand(o, nil, nil, d, o.Power) end
			end
		elseif k == 2 then
			local n, sq = r, aux[slot]
			-- Soldiers by their grid position (at most a grid period old; no engine call per soldier). Soldiers inside
			-- their spawn protection are immune: shooting them only wastes ammo.
			if (riflemen or n.PB_AT) and PB.BasesHostile(sq.Base, myBase) then
				local dx, dy, dz = grid.X[slot] - myPos.x, grid.Y[slot] - myPos.y, grid.Z[slot] - myPos.z
				local d = dx * dx + dy * dy + dz * dz
				if d < range2 then
					SPos:SetUnpacked(grid.X[slot], grid.Y[slot], grid.Z[slot])
					if not (safe and (PB.SoldierShielded(n, sq.Base, SPos) or (not n.Enemy and PB.InSafeZone(sq.Base, SPos)))) and IsValid(n) then
						AddCand(nil, n, nil, d, 0.2) -- a soldier at home is a target only while it fights (no spawn camping)
					end
				end
			end
		else
			local p = r
			if IsValid(p) and p:Alive() and p:GetMoveType() ~= MOVETYPE_NOCLIP and TargetHostile(self, p) and not PB.InAnySafeZone(p:GetPos()) then
				local d = p:GetPos():DistToSqr(myPos)
				if d < range2 then
					local veh = p:GetVehicle()
					AddCand(nil, nil, p, d, IsValid(veh) and 1.2 or 0.4)
				end
			end
		end
	end
	-- Armed player contraptions (sv_infantry_targets.lua). One a hostile player sits in is already their candidate.
	local inf = PB.Infantry
	if inf and inf.PlayerTargets then
		for _, t in ipairs(inf.PlayerTargets(now)) do
			local e = t.Ent
			if t.Armed and IsValid(e) and not (t.Manned and TargetHostile(self, t.Ply)) and inf.ConHostileTo(t, myBase) then
				local p = e:GetPos()
				local d = p:DistToSqr(myPos)
				if d < range2 and not PB.InAnySafeZone(p) then AddCand(nil, nil, nil, d, t.Role == "MBT" and 1.5 or 1, t.Con, e) end
			end
		end
	end
	local cands = SCands
	table.sort(cands, ByD)

	local cur = self.Target
	local best, bestScore = nil, 0
	local pinning = PB.Infantry and PB.Infantry.Pinning
	-- Score = Pre * (visible and 3 or 0.25), where Pre (power over distance, current target, attacker, pinning our
	-- infantry, on our objective) is known before the line-of-sight trace. Candidates are checked in descending Pre and
	-- the search stops once the best score so far reaches 3 * Pre of the next: no later candidate could win even if
	-- visible. Same choice as scoring all of them (ties aside), with fewer traces and aim-point calls.
	local zone = self.Order and self.Order.Zone
	local zPos, zr2
	if zone and IsValid(zone) then
		local zr = zone:GetRadius() * 1.5
		zPos, zr2 = zone:GetPos(), zr * zr
	end
	local nc = math_min(#cands, 6)
	for i = 1, nc do
		local c = cands[i]
		local pre = (0.5 + c.Power) / (1 + math_sqrt(c.D) / 2500)
		if cur and SameTarget(c, cur) then pre = pre * 1.4 end
		if self.LastAttacker and (c.Unit == self.LastAttacker) and now - self.LastHit < 6 then pre = pre * 2 end
		if pinning and pinning(myBase, c.Unit or c.Npc or c.Ply, now) then pre = pre * 2 end -- it is fighting our infantry
		if zPos then
			local tp = c.Unit and c.Unit.Pos or (c.Npc or c.Ply or c.Ent):GetPos()
			if tp:DistToSqr(zPos) < zr2 then pre = pre * 1.5 end
		end
		c.Pre = pre
	end
	for i = 2, nc do -- insertion sort of the (at most 6) examined candidates by Pre, highest first
		local c, j = cands[i], i - 1
		while j >= 1 and cands[j].Pre < c.Pre do cands[j + 1] = cands[j] j = j - 1 end
		cands[j + 1] = c
	end
	local traced = 0
	for i = 1, nc do
		local c = cands[i]
		if bestScore >= c.Pre * 3 then break end
		local point = AimPointFor(self, c)
		local vis = self:CanSee(point, IsTarget, c)
		traced = traced + 1
		local score = c.Pre * (vis and 3 or 0.25)
		if not (cur and SameTarget(c, cur)) and not Units.MayAcquire(self, c, vis, now) then score = 0 end
		if score > bestScore then
			best, bestScore = c, score
			best.Visible, best.Point = vis, point
		end
	end
	Units.SenseTraced, Units.SenseCands = (Units.SenseTraced or 0) + traced, (Units.SenseCands or 0) + nc

	if best then
		local same = cur and SameTarget(best, cur)
		if same then
			Units.Refresh(cur, best, now)
		else
			-- A new target: its own record (the candidate is a pooled one, reused by the next Sense).
			if not cur and best.Visible and PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 1) end -- "contact" on our radio
			self.Target = { Unit = best.Unit, Npc = best.Npc, Ply = best.Ply, Con = best.Con, Ent = best.Ent, D = best.D, Power = best.Power, Visible = best.Visible,
				Point = best.Point, Acquired = now, LastSeen = best.Visible and now or 0 }
		end
	elseif cur and now - (cur.LastSeen or 0) > 5 then
		self.Target = nil
	end

	-- Drop dead / invalid targets.
	local t = self.Target
	if t and ((t.Unit and not t.Unit.Alive) or (t.Ply and (not IsValid(t.Ply) or not t.Ply:Alive()))
		or (t.Npc and (not IsValid(t.Npc) or t.Npc:Health() <= 0)) or (t.Con and not IsValid(t.Ent))) then self.Target = nil end
	-- A player who stopped being hostile (aggro expired) is no longer a target.
	if self.Target and self.Target.Ply and not TargetHostile(self, self.Target.Ply) then self.Target = nil end
	-- A contraption out of ammo is scrap metal, not a threat: dropped once its crates run dry (rechecked every 2 s).
	t = self.Target
	if t and t.Con and now >= (t.ArmedAt or 0) then
		t.ArmedAt = now + 2
		if not (PB.Infantry.ConArmed(t.Con) or t.Ply and TargetHostile(self, t.Ply)) then self.Target = nil end
	end
end

-- Ballistics: lead, drop and own-motion compensation (skipped where the AIO's FCS already does it).
function Unit:ComputeAim(now)
	local tgt = self.Target
	local muzzle = self:Muzzle()

	if not tgt then
		self.AimValid = false
		local dir = self.ThreatDir
		if dir and now - (self.ThreatTime or 0) < 15 then return muzzle + dir * 3000 end
		local w = self:WatchPoint(now)
		if w then return w end
		return self.Pos + self.Baseplate:GetForward() * 3000 + UP * 60
	end

	local point = tgt.Point or AimPointFor(self, tgt)
	if tgt.Unit then
		point = (tgt.Unit.Activated and tgt.Visible) and AimPointFor(self, tgt) or point
	elseif (IsValid(tgt.Ply) or IsValid(tgt.Npc) or IsValid(tgt.Ent)) and tgt.Visible then
		point = AimPointFor(self, tgt)
	end

	local tVel = not tgt.Visible and vector_origin or tgt.Unit and tgt.Unit.Vel or (IsValid(tgt.Npc) and tgt.Npc:GetVelocity()) or (IsValid(tgt.Ent) and tgt.Ent:GetVelocity()) or (IsValid(tgt.Ply) and (IsValid(tgt.Ply:GetVehicle()) and tgt.Ply:GetVehicle():GetVelocity() or tgt.Ply:GetVelocity())) or vector_origin
	local myVel = self.Vel or vector_origin
	local mv = self.MuzzleVel
	local lead = self.Diff.Lead

	-- Lead, own-motion and drop in plain numbers (this ran ~15 Vector temporaries a call at 10 Hz per engaged vehicle).
	local mx, my, mz = muzzle.x, muzzle.y, muzzle.z
	local px, py, pz = point.x, point.y, point.z
	local tx, ty, tz = tVel.x, tVel.y, tVel.z
	local vx, vy, vz = myVel.x, myVel.y, myVel.z
	local own = not self.UsesFCS
	local dx, dy, dz = px - mx, py - my, pz - mz
	local t = math_sqrt(dx * dx + dy * dy + dz * dz) / mv
	local qx, qy, qz = px, py, pz
	for _ = 1, 2 do
		local k = t * lead
		qx, qy, qz = px + tx * k, py + ty * k, pz + tz * k
		if own then qx, qy, qz = qx - vx * t, qy - vy * t, qz - vz * t end
		dx, dy, dz = qx - mx, qy - my, qz - mz
		t = math_sqrt(dx * dx + dy * dy + dz * dz) / mv
	end
	if own then
		local g = ACF and ACF.Gravity and -ACF.Gravity.z or 600
		qz = qz + 0.5 * g * t * t * (1 + t * 0.12) -- small drag allowance
	end

	-- Human-like dispersion that shrinks as the crew settles on the target (a uniform draw in the unit cube, as VectorRand).
	local o, ot = self.AimOffset, self.AimOffsetTarget
	if now >= self.NextAimRoll then
		self.NextAimRoll = now + 1.2
		local settle = now - (tgt.Acquired or now)
		local errDeg = self.Diff.AimError * (0.35 + 0.65 * math_exp(-settle / self.Diff.Settle))
		local ex, ey, ez = qx - mx, qy - my, qz - mz
		local r = math.tan(math_rad(errDeg)) * math_sqrt(ex * ex + ey * ey + ez * ez)
		local ez2 = (math_random() * 2 - 1) * r
		if Units.AimRadius(tgt) < 70 then ez2 = -math_abs(ez2) * 0.5 end -- against a soldier a miss falls short, at his feet
		ot:SetUnpacked((math_random() * 2 - 1) * r, (math_random() * 2 - 1) * r, ez2)
	end
	o:SetUnpacked(o.x + (ot.x - o.x) * 0.25, o.y + (ot.y - o.y) * 0.25, o.z + (ot.z - o.z) * 0.25)

	self.AimValid = tgt.Visible
	local ap = self.AimPointV
	if not ap then ap = Vector() self.AimPointV = ap end -- one Vector per unit, rewritten each call
	ap:SetUnpacked(qx + o.x, qy + o.y, qz + o.z)
	self.AimPoint = ap
	return ap
end

-- Watching: with no target of its own, a vehicle lays its turret on the nearest enemy vehicle or squad its side saw in
-- the last WATCH_FRESH s within engage range (the general's contact memory, sv_intel.lua), so it faces where the enemy is
-- known to be before it appears. AI contacts only: players are known to generals exactly, and a turret tracking a player
-- through a wall would be a cheat. Refreshed every WATCH_DT s; nil when there is nothing to watch.
local WATCH_FRESH, WATCH_DT = 30, 2
function Unit:WatchPoint(now)
	if now < (self.WatchAt or 0) then return self.Watch end
	self.WatchAt = now + WATCH_DT
	self.Watch = nil
	local intel = PB.Intel and PB.Intel.For and IsValid(self.Base) and PB.Intel.For(self.Base)
	if not (intel and intel.Mem and self.Pos) then return nil end
	local r = PB.CV.EngageRange:GetFloat()
	local best, bestD = nil, r * r
	local px, py = self.Pos.x, self.Pos.y
	for _, e in pairs(intel.Mem) do
		if not e.Player and now - (e.Seen or -99) < WATCH_FRESH then
			local dx, dy = e.x - px, e.y - py
			local d = dx * dx + dy * dy
			if d < bestD then best, bestD = e, d end
		end
	end
	if not best then return nil end
	local w = self.WatchV
	if not w then w = Vector() self.WatchV = w end
	w:SetUnpacked(best.x, best.y, (best.z or self.Pos.z) + 60)
	self.Watch = w
	return w
end

-- Bounding overwatch: advancing on an objective near the enemy with at least one friend on the same objective, a vehicle
-- alternates BOUND_DT s of driving with BOUND_DT s halted, hull to the threat (Unit:Drive's hold branch), and the two
-- halves of a group are out of step (by unit id), so one half covers while the other moves. Near contact only (a
-- target, a threat in the last 10 s, or a watched contact); plain travel is never slowed. Friends counted once a second.
local BOUND_DT, BOUND_NEAR2 = 9, 2500 * 2500
function Unit:Overwatching(now)
	local o = self.Order
	if not o or o.Type ~= "capture" or self.Arrived or self.InHold or not self.Pos then self.Overwatch = false return false end
	local contact = (self.Target and self.Target.Visible) or now - (self.ThreatTime or -99) < 10 or self.Watch ~= nil
	if not contact then self.Overwatch = false return false end
	if now >= (self.BoundAt or 0) then
		self.BoundAt = now + 1
		local friends = 0
		for _, f in ipairs(Units.List) do
			if f ~= self and f.Alive and f.Pos and f.Base == self.Base and f.Order and f.Order.Zone == o.Zone and f.Pos:DistToSqr(self.Pos) < BOUND_NEAR2 then
				friends = friends + 1
			end
		end
		self.BoundFriends = friends
	end
	local halt = (self.BoundFriends or 0) > 0 and (math.floor(now / BOUND_DT) + (self.Id or 0)) % 2 == 1
	self.Overwatch = halt
	return halt
end

-- Tactic label (the HUD's pb_hud_tactics mode and the debugging view of the Phase 4 tactics): what this vehicle is
-- doing right now, most specific first. An index into PB.Tactics; reads state only, no traces.
local TASK_TACTIC = { assault = "assault", stage = "staging", pressure = "pressure", defend = "defending", reserve = "reserve", evade = "evading", support = "fire support", scout = "scouting" }
local STUCK_WHY = { flipped = true, nopath = true, blocked_unit = true, blocked_world = true, nodrive = true, stuck_driving = true }
function Unit:Tactic(now)
	local t = PB.TacticIdx
	local o = self.Order
	if self.Target and self.Target.Visible then return t["engaging"] end
	if o and o.Relocated and not self.Arrived then return t["breaking contact"] end
	if self.Overwatch then return t["overwatch"] end
	if (self.BoundFriends or 0) > 0 and now - (self.BoundAt or -99) < 2 then return t["bounding"] end
	if self.PathWhy == "hulldown" and not self.Arrived then return t["to hull-down"] end
	if self.InHold and self.HullDownSpot then return t["hull-down"] end
	if STUCK_WHY[self.Why] then return t["stuck"] end
	local task = o and TASK_TACTIC[o.Task]
	if task then return t[task] end
	if self.InHold or self.Arrived then return t["holding"] end
	if self.Moving then return t["moving"] end
	return 0
end

--- Is gun G pointing at Aim within its tolerance? From is where the line to Aim starts (the cached muzzle for the main
--- gun: it lies on the gun's own axis, so the direction is the same; other guns use their position). In numbers: the only
--- engine objects are the gun's forward (and position when no From is given).
--- Radius is how far off the aim point a shot may pass and still hit (Units.AimRadius); minDeg is the gun's own floor.
local function Aligned(g, minDeg, aim, dist, from, radius)
	if not IsValid(g) then return false end
	local p = from or g:GetPos()
	local dx, dy, dz = aim.x - p.x, aim.y - p.y, aim.z - p.z
	local l = math_sqrt(dx * dx + dy * dy + dz * dz)
	if l < 1e-6 then return true end
	local f = g:GetForward()
	radius = radius or 70
	local tol = math_deg(math.atan(radius / math_max(dist, 1)))
	if radius >= 70 then tol = math_max(minDeg, tol) end -- a soldier-sized target is not given the gun's floor
	return (f.x * dx + f.y * dy + f.z * dz) / l > math_cos(math_rad(tol))
end

Units.Aligned = Aligned -- tests

--- How far off its aim point a shot may pass and still hit this target: a vehicle 70 u, a soldier or a player on foot
--- 24 u (the main gun waited only for 70 u, and every soldier hit was luck: shells went over them).
function Units.AimRadius(tgt)
	if tgt.Npc or (tgt.Ply and not (IsValid(tgt.Ply) and IsValid(tgt.Ply:GetVehicle()))) then return 24 end
	return 70
end

local FF_SPLASH_SQR = 350 * 350
local SHIELD_MAX = 4
--- True when a non-hostile vehicle or soldier (not the target) is within splash range of Point.
local FNear = {}
function Unit:FriendNear(point, tgt)
	local grid = PB.Grid
	grid.Build(CurTime())
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	for i = 1, grid.Near(point.x, point.y, 350, FNear) do -- 350 = FF_SPLASH: only entries that can be that close
		local slot = FNear[i]
		local k, r = kind[slot], ref[slot]
		if k == 1 then
			local o = r
			if o ~= self and o.Alive and o ~= tgt.Unit and o.Pos and not PB.BasesHostile(o.Base, self.Base)
				and o.Pos:DistToSqr(point) < FF_SPLASH_SQR then return true end
		elseif k == 2 then
			local n = r
			if n ~= tgt.Npc and IsValid(n) and not PB.BasesHostile(aux[slot].Base, self.Base) and n:GetPos():DistToSqr(point) < FF_SPLASH_SQR then return true end
		end
	end
	return false
end

function Unit:UpdateFire(now)
	local tgt = self.Target
	local can = tgt and tgt.Visible and self.AimValid and not (self.InSafe and PB.CV.SafeZone:GetBool())
		and now - (tgt.Acquired or now) >= self.Diff.Reaction

	-- Friendly-fire veto: the last LOS trace hit a non-hostile PB vehicle, soldier or player.
	local shield = false
	if can then
		TrData.start = self:Muzzle()
		TrData.endpos = self.AimPoint
		TrData.filter = self.T.Filter
		util_TraceLine(TrData)
		local hit = TrOut.Entity
		-- The eye can see over or around cover the muzzle cannot: a world hit well short of the aim point wastes the shot.
		if TrOut.HitWorld and TrOut.Fraction < 0.92 then
			can = false
			self.MuzzleBlocked = (self.MuzzleBlocked or 0) + 1
			if self.InHold and now - (self.LastPeek or -99) > 5 then self.LastPeek, self.PeekUntil = now, now + 1.5 end
		end
		if IsValid(hit) then
			if hit.PB_Unit and hit.PB_Unit ~= tgt.Unit and not PB.BasesHostile(hit.PB_Unit.Base, self.Base) then can = false end
			if hit.PB_Squad and hit ~= tgt.Npc and not PB.BasesHostile(hit.PB_Squad.Base, self.Base) then can = false end
			if hit:IsPlayer() and hit ~= tgt.Ply and not PB.PlayerHostileTo(hit, self.Base) then can = false shield = true end
		end
		-- Splash veto: the line can be clear while an ally stands next to the target (escorts, a brawl at a zone); HE
		-- and near misses kill them. Only on frames we would fire; a few vehicles and squads to scan.
		if can and self.AimPoint and self:FriendNear(self.AimPoint, tgt) then
			can = false
			self.FFHeld = (self.FFHeld or 0) + 1
		end
	end

	-- Body-shielding: a friendly player in the line of fire delays the shot, never forever. After SHIELD_MAX s of
	-- continuous blocking the vehicle sidesteps for a new angle (it never shoots through the friendly).
	if shield then
		self.ShieldSince = self.ShieldSince or now
		if now - self.ShieldSince >= SHIELD_MAX and self.AimPoint and self:Sidestep(self.AimPoint.x - self.Pos.x, self.AimPoint.y - self.Pos.y, now) then
			self.ShieldSince, Units.Shielded = nil, (Units.Shielded or 0) + 1
		end
	else
		self.ShieldSince = nil
	end

	local fire1, fire2, fire3 = false, false, false
	if can then
		local aim = self.AimPoint
		local dist = self:Muzzle():Distance(aim)
		fire1 = GunMayHit(self.Gun1, tgt) and Aligned(self.Gun1, 0.6, aim, dist, self:Muzzle(), Units.AimRadius(tgt))
		fire2 = GunMayHit(self.Gun2, tgt) and Aligned(self.Gun2, 3, aim, dist) and (dist < 4500 or tgt.Ply ~= nil or tgt.Npc ~= nil)
		if Aligned(self.Gun3, 5, aim, dist) and now >= self.NextMissile and (tgt.Power or 0) >= 1 then
			fire3 = true
			self.NextMissile = now + 5
		end
		if fire1 and self.Traits.StopToShoot and IsValid(self.Gun1) and self.Gun1.State == "Loaded" and self.Diff.Angling then
			self.HaltUntil = now + 0.5 -- brief stop for an accurate shot
		end
		-- Standoff types (SPG) hold position and keep firing once the target is far enough away.
		local standoff = self.Traits.Standoff
		if standoff > 0 and dist > standoff and not (self.Order and self.Order.Type == "retreat") then
			self.HaltUntil = math_max(self.HaltUntil, now + 1.0)
		end
	end

	self:Act("Fire1", fire1)
	self:Act("Fire2", fire2)
	self:Act("Fire3", fire3)
	self:Act("FireSmoke", now < self.SmokeUntil)

	-- Turret computers need a lase to compute superelevation.
	if can and IsValid(PB.ACFLink(self.T, "TurretComputer")) and IsValid(self.Gun1) and now >= self.NextLase then
		self.NextLase = now + 1.5
		self.T.HitPos = self.AimPoint
		self.Ctrl:LaseTarget(self.T)
	end
end

-- Driving -----------------------------------------------------------------------------------------

--- Minimal-input steering (owner: the fewest different presses for the goal; holding W/S is good, A/D is bad). Pred is
--- where the nose will point once its current turning momentum runs out. A turn is pressed only when Pred is off by
--- more than the engage error, then held one way until Pred is half the engage error past the line, and released:
--- never flipped to the other side in one step, so an overshoot inside the engage error is driven straight through.
--- Without Dist the engage error is the deadband. Dist u from the waypoint it is the heading error that passes it
--- STRAIGHT_MISS u to the side (STRAIGHT_MIN_DEG..STRAIGHT_MAX_DEG): driving straight keeps that miss distance while the
--- angle grows on approach, so an angle deadband re-pressed every few seconds of plain straight road. Releasing on the
--- line made each correction a one-tick tap the drift undid at once (dev/tests/presses_test.lua). For REVERSE_S s after a
--- release the other direction needs twice the engage error: the shortest press turns a hull a few degrees, more than a
--- small engage error, and answering that overshoot is a left-right limit cycle.
local STRAIGHT_MISS, STRAIGHT_MIN_DEG, STRAIGHT_MAX_DEG, REVERSE_S = 120, 3, 15, 2
local function Steer(u, err, deadband, dist, now)
	local engage = deadband
	if dist and dist > 1 then
		engage = math_max(STRAIGHT_MIN_DEG, math_min(STRAIGHT_MAX_DEG, math_deg(math.atan(STRAIGHT_MISS / dist))))
		if deadband < 5 then engage = math_min(engage, deadband) end -- precision mode keeps its fine line
	end
	if u.Wheeled then engage = engage + (dist and 2 or 5) end
	local pred = err - (u.YawRate or 0) * (u.Wheeled and STEER_LEAD * 1.6 or STEER_LEAD)
	local side = u.SteerSide or 0
	now = now or CurTime()
	if side ~= 0 then
		if pred * side <= -0.5 * engage then side, u.SteerLast, u.SteerLastT = 0, side, now end
	else
		local want = pred > 0 and 1 or -1
		if want == -(u.SteerLast or 0) and now - (u.SteerLastT or -99) < REVERSE_S then engage = engage * 2 end
		if math_abs(pred) > engage then side = want end
	end
	u.SteerSide = side
	u.Turning = side ~= 0
	return side > 0, side < 0
end
Units.Steer = Steer -- tests

--- The next drive command (-1, 0, 1) from the current one (set at curT) and the wanted one. Letting go is immediate and a
--- reversal goes through 0; only starting a command waits hold s since the last change. Holding a turn for its dwell
--- made the smallest correction a 0.3 s pivot (~12 degrees at 40 deg/s), over twice the deadband: the hull overshot
--- every time and wiggled left-right (dev/tests/wiggle_test.lua: 29 reversals in 10 s, now none).
function Units.Dwell(cur, curT, want, now, hold)
	if want == cur then return cur end
	if want == 0 or cur ~= 0 then return 0 end
	if now - curT >= hold then return want end
	return cur
end

local REVERSE_RANGE_SQR = 3500 * 3500
--- True when the unit should back along its route to keep its front to a close, visible enemy: the route leads more than
--- 110 degrees away from the enemy's bearing, the next waypoint is near enough to reach backwards, and it can reverse.
function Unit:ReverseFacing(routeYaw, waypointDist)
	if self.NoReverse or waypointDist > 2500 then return false end
	local tgt = self.Target
	local tp = tgt and tgt.Visible and (tgt.Point or self.AimPoint)
	if not tp or self.Pos:DistToSqr(tp) > REVERSE_RANGE_SQR then return false end
	local enemyYaw = (tp - self.Pos):Angle().y
	return math_abs(math_NormalizeAngle(routeYaw - enemyYaw)) > 110
end

--- True when the main gun is not on a turret (casemate, tank destroyer, assault gun). Cached per unit.
function Unit:IsCasemate()
	if self.Casemate ~= nil then return self.Casemate end
	local g, turret = self.Gun1, false
	local e = IsValid(g) and g:GetParent()
	for _ = 1, 6 do
		if not IsValid(e) then break end
		if e:GetClass() == "acf_turret" then turret = true break end
		e = e:GetParent()
	end
	self.Casemate = IsValid(g) and not turret
	return self.Casemate
end

local FIGHT_RANGE_SQR, HIT_MEMORY = 6000 * 6000, 4
--- Stop the route and fight: a casemate with a visible target in range, or any unit hit in the last few seconds by
--- the target it can see. Never while retreating; a standoff hold (SPG) already stops on its own.
function Unit:TurnToFight(now)
	local tgt = self.Target
	if not (tgt and tgt.Visible) or (self.Order and self.Order.Type == "retreat") then return false end
	if self.InSafe and PB.CV.SafeZone:GetBool() then return false end
	local tp = tgt.Point or self.AimPoint
	if not tp or self.Pos:DistToSqr(tp) > FIGHT_RANGE_SQR then return false end
	if self:IsCasemate() then return true end
	return now - (self.LastHit or -99) < HIT_MEMORY and tgt.Unit ~= nil and tgt.Unit == self.LastAttacker
end

function Unit:Drive(now)
	self:LearnDrive(now)
	local w, a, s, d, brake = false, false, false, false, false
	self.DriveIdle = false
	local bp = self.Baseplate
	local speed = self.Vel:Length() * KMH
	local fwd = self.Fwd or bp:GetForward() -- read once per step by Unit:DriveStep
	local myYaw = math_deg(math.atan2(fwd.y, fwd.x)) -- the yaw Fwd:Angle() would give, without an Angle per step

	if self.TestUntil then -- drive self-test (Unit:SelfTest): throttle with a turn shows motion on tracks, wheels or neutral steer
		self.WantsMove = false
		self:Act("MoveForward", true) self:Act("MoveBack", false) self:Act("TurnLeft", true) self:Act("TurnRight", false) self:Act("Brake", false)
		return
	end

	if now < self.RecoverUntil then
		-- A vehicle that cannot reverse arcs forward away from the obstacle instead of pushing a reverse that never comes.
		if self.NoReverse then w = true else s = true end
		a, d = self.RecoverTurn > 0, self.RecoverTurn < 0
	elseif self.PeekUntil and now < self.PeekUntil then
		-- Muzzle blocked by cover the eye sees past: creep forward until the gun clears it.
		w = true
	elseif self:TurnToFight(now) then
		-- A fixed gun only bears where the hull points: stop and turn onto the target (fine deadband), fire when aligned.
		local tgt = self.Target
		local tp = tgt.Point or self.AimPoint or self.Pos
		local err = math_NormalizeAngle(math_deg(math.atan2(tp.y - self.Pos.y, tp.x - self.Pos.x)) - myYaw)
		a, d = Steer(self, err, self:IsCasemate() and 2 or 10, nil, now)
		if not self.CanNeutral then w = a or d end
		brake = not (a or d)
		self.WantsMove = false -- stopped on purpose: not a stall
	elseif self.InHold or now < self.HaltUntil or now < self.YieldUntil or self.Overwatch then
		-- Holding: angle the hull toward the threat (armor angling) or just park.
		-- The threat's flat offset in numbers (no Vector per step): a visible target's point, else a recent hit's direction.
		local tgt = self.Target
		local dx, dy
		if tgt and tgt.Visible then
			local tp = tgt.Point or self.Pos
			dx, dy = tp.x - self.Pos.x, tp.y - self.Pos.y
		elseif self.ThreatDir and now - (self.ThreatTime or -99) < 8 then
			dx, dy = self.ThreatDir.x, self.ThreatDir.y
		end
		if dx and now >= self.HaltUntil then
			-- Front armour toward the threat whenever stopped (it used to need the angling difficulty to turn at all).
			local toYaw = math_deg(math.atan2(dy, dx))
			local off = self.Diff.Angling and self.Traits.Angle or 0
			local e1 = math_NormalizeAngle(toYaw + off - myYaw)
			local e2 = math_NormalizeAngle(toYaw - off - myYaw)
			local err = math_abs(e1) < math_abs(e2) and e1 or e2
			a, d = Steer(self, err, 12, nil, now)
			if self.CanNeutral then w = false else w = a or d end
			brake = not (a or d)
			self.DriveErr = math_abs(err)
		else
			brake = true
			self.DriveErr = 0
		end
		self.DriveIdle = brake -- parked and lined up: the drive lane may step slowly (Units.DriveDt)
		-- Holding is stopped on purpose: turning to face a threat is not travel, so it is never a stall. Before this the
		-- wish to move left over from the drive stayed set, and the watchdog ran the unstick ladder on parked vehicles
		-- (live stall log: why=hold / hulldown / overwatch / arrived) and recycled some.
		self.WantsMove = false
	else
		local wp = self:Waypoint()
		if now < (self.WallHoldUntil or 0) and self.PathPending then
			brake = true -- the leg ahead went through a wall (Unit:WallAhead): wait for the new route instead of ramming
			self.DriveErr = 0
		elseif not wp then
			brake = true
			self.DriveIdle, self.DriveErr = true, 0 -- nowhere to go: nothing to steer
		else
			local tx, ty = wp.x - self.Pos.x, wp.y - self.Pos.y -- flat offset to the waypoint, in numbers
			local dist = math_sqrt(tx * tx + ty * ty)
			local last = self.PathIdx >= #self.Path

			-- Precision mode right after a block or stuck event: line up first, then crawl through (gaps it can pass but
			-- only with a straight approach).
			local tight = now - (self.BlockT or -99) < TIGHT_FOR or now - (self.LastStuckT or -99) < TIGHT_FOR * 2
			local turnCap = tight and 6 or (self.Wheeled and 25 or 18) -- one turn speed; a car's turn radius is its lock, not its speed
			local reach = self.PathWhy == "hulldown" and 70 or math_max(220, self.Footprint * 0.8) -- a crest is a few dozen units wide
			local nx = not last and self.Path[self.PathIdx + 1]
			local cornerBrake = false
			if nx then
				-- A corner over 45 degrees: arrive at turn speed (brake on the straight before it: braking is free and nothing
				-- turns while braking) and start turning a turn-in distance R*tan(angle/2) before it, R being this hull's own
				-- measured turn radius (Unit:LearnDrive). Turning at the corner point overshot it by the whole radius,
				-- into the wall beside the next leg (dev/tests/presses_test.lua). A turn over 60 degrees also never starts
				-- before 120 u / half a hull out: a wide hull cuts the inside corner.
				local bx, by = nx.x - wp.x, nx.y - wp.y
				local l = math_sqrt((tx * tx + ty * ty) * (bx * bx + by * by))
				local c = l > 0 and (tx * bx + ty * by) / l or 1
				if c < 0.7 then
					local capU = turnCap / KMH
					local turnIn = math_min(900, (self.TurnRadius or (self.Wheeled and 700 or 300)) * math_sqrt((1 - c) / (1 + math_max(c, -0.8))))
					reach = math_max(c < 0.5 and math_max(120, self.Footprint * 0.45) or reach, turnIn)
					local v = speed / KMH
					if v > capU and dist - reach < (v * v - capU * capU) / (2 * (self.BrakeDecel or 300)) + v * 0.25 then cornerBrake = true end
				end
			end
			-- Reached in height too: a waypoint on the road under a bridge, or on the next level of a ramp, is not reached
			-- from the deck or level above it. The baseplate rides above the ground point a waypoint marks.
			local dz = self.Pos.z - wp.z
			if dist < reach and dz > -WP_BELOW and dz < WP_ABOVE then
				if last then
					if not self.Arrived then
						self:ReportRoute(self.RouteStuck and 0.5 or 1)
						-- How this dupe drives on this map (V.Drive, the roster's drivability): reached a goal with at most
						-- one stall on the way: a good mover. Once per vehicle life (Unit:Unstick reports the poor ones).
						if (self.StuckTotal or 0) <= 1 and not self.DriveNoted and PB.Vehicles.DriveReport then
							self.DriveNoted = true
							PB.Vehicles.DriveReport(self.Entry, 1, "arrived:" .. tostring(self.Id))
						end
					end
					self.Arrived = true
					self.InHold = (self.Order and self.Order.Type ~= "retreat")
				else
					self.PathIdx = self.PathIdx + 1
				end
			end

			local yaw = math_deg(math.atan2(ty, tx))
			if now < self.AvoidUntil then yaw = yaw + self.AvoidBias end
			-- Keep the front to a close visible enemy: when the route leads away from it, back along the route instead of
			-- turning tail. The nose then points opposite the route, and steering inverts while reversing.
			local rev = self:ReverseFacing(yaw, dist)
			local noseYaw = rev and yaw + 180 or yaw
			local err = math_NormalizeAngle(noseYaw - myYaw)
			local absErr = math_abs(err)
			self.DriveErr = absErr -- read by the pump's drive level of detail

			local pivotAt = tight and 20 or (self.Wheeled and 35 or 55)
			-- W (or S) is pressed once and held; speed is kept with the brake, which costs nothing (owner rule). A brake
			-- overrides steering in ACF's controller but A/D stay held through it (no new press), so a tracked turn that
			-- gathers speed is braked back to turn speed instead of widening into the wall. A car's radius is its steering
			-- lock whatever the speed: braking it mid-turn only straightens it, so only far over the cap.
			local cap
			if absErr > pivotAt then
				a, d = Steer(self, err, 3, nil, now)
				w = not self.CanNeutral -- neutral steer pivots in place only with W and S released
				cap = turnCap
			else
				a, d = Steer(self, err, tight and 3 or 5, dist, now)
				w = true
				cap = tight and 8 or ((last and dist < 700) and 12 or (absErr > 25 and turnCap or 999))
				if rev then cap = math_min(cap, 14) end
			end
			-- Brake above the cap until back under CAP_RESUME of it (one brake per slow-down, not a pulse on the cap).
			if speed > cap then self.OverCap = true elseif speed < cap * CAP_RESUME then self.OverCap = false end
			if (self.OverCap or cornerBrake) and not (self.Wheeled and (a or d) and speed < cap * 1.6) then brake = true end
			if rev and w then
				-- Driving backwards: throttle back, and brake/car steering turn the nose the other way.
				w, s = false, true
				a, d = d, a
			end
			self.WantsMove = w or a or d
		end
	end

	if not (w or a or d or s) then self.WantsMove = false end

	-- Dwell (Units.Dwell): a turn or throttle starts at most once per hold time; letting go is never delayed.
	local turn, thr = a and 1 or (d and -1 or 0), w and 1 or (s and -1 or 0)
	local nextTurn = Units.Dwell(self.CmdTurn or 0, self.CmdTurnT or -99, turn, now, self.Wheeled and TURN_HOLD_WHEELS or TURN_HOLD)
	if nextTurn ~= (self.CmdTurn or 0) then
		self.CmdTurn, self.CmdTurnT = nextTurn, now
		Units.TurnChanges = (Units.TurnChanges or 0) + 1 -- input changes, for the live report (pb_live_report)
	end
	-- A brake does not release W: ACF's controller lets a held brake override the throttle, so speed control by brake
	-- costs no W press (W stays down while it brakes and pulls away again).
	local nextThr = Units.Dwell(self.CmdThr or 0, self.CmdThrT or -99, thr, now, THROTTLE_HOLD)
	if nextThr ~= (self.CmdThr or 0) then
		self.CmdThr, self.CmdThrT = nextThr, now
		Units.ThrottleChanges = (Units.ThrottleChanges or 0) + 1
	end
	local ct, cw = self.CmdTurn or 0, self.CmdThr or 0
	self:Act("MoveForward", cw == 1)
	self:Act("MoveBack", cw == -1)
	self:Act("TurnLeft", ct == 1)
	self:Act("TurnRight", ct == -1)
	self:Act("Brake", brake)
	self.Braked = brake
end

--- This hull's own driving numbers, measured as it drives (the corner planner in Unit:Drive uses them): BrakeDecel, the
--- u/s2 it slows by while braking, and TurnRadius, the u radius it turns on while a turn is held on the move without
--- the brake (speed over yaw rate, once the turn has been held TURN_SETTLE s: the yaw rate is still building before
--- that). Running averages, clamped to sane ranges; nil until first measured (the planner then assumes 300 u/s2 and a
--- 700 u radius for wheels, 300 u for tracks).
local TURN_SETTLE = 0.6
function Unit:LearnDrive(now)
	if self.Fake then self.LearnV, self.LearnT = nil, nil return end -- PB's own model would only teach itself
	local v, lastT = self.Vel:Length(), self.LearnT
	if lastT and now > lastT then
		local dt = now - lastT
		if self.Braked and self.LearnV and self.LearnV > 50 then
			local decel = (self.LearnV - v) / dt
			if decel > 0 then self.BrakeDecel = math_min(2000, math_max(50, (self.BrakeDecel or decel) * 0.8 + decel * 0.2)) end
		elseif (self.CmdTurn or 0) ~= 0 and now - (self.CmdTurnT or now) > TURN_SETTLE and v > 40 and math_abs(self.YawRate or 0) > 3 then
			local r = v / math.rad(math_abs(self.YawRate))
			self.TurnRadius = math_min(2000, math_max(30, (self.TurnRadius or r) * 0.9 + r * 0.1))
		end
		local h = Units.HullFor(self.Entry)
		if h then
			h.BrakeDecel, h.TurnRadius = self.BrakeDecel or h.BrakeDecel, self.TurnRadius or h.TurnRadius
			local turn = self.CmdTurn or 0
			-- Top speed: the peak held under full throttle on the straight, slowly forgotten (a damaged engine, a new map).
			if (self.CmdThr or 0) == 1 and turn == 0 and not self.Braked then h.Vmax = math_max((h.Vmax or 0) * (1 - 0.002 * dt * 15), v) end
			-- Acceleration (STATE 159): speed gained at full throttle on the straight below 40 % of top speed.
			local thr = self.CmdThr or 0
			if thr == 1 and turn == 0 and not self.Braked and self.LearnV and v > 5 and v < (h.Vmax or 600) * 0.4 then
				local a = (v - self.LearnV) / dt
				if a > 0 then h.Accel = math_min(3000, (h.Accel or a) * 0.8 + a * 0.2) end
			end
			-- Climb: the steepest smoothed pitch held driving forward at full throttle above walking pace (a bump is not a hill).
			local fwd = self.Fwd
			if fwd then
				local pitch = math_deg(math.asin(math_max(-1, math_min(1, fwd.z))))
				self.PitchAvg = (self.PitchAvg or pitch) * 0.9 + pitch * 0.1
				if thr == 1 and v > 60 and self.PitchAvg > 1 and self.Vel:Dot(fwd) > 0 then h.Climb = math_min(60, math_max(h.Climb or 0, self.PitchAvg)) end
			end
			-- Pivot rate (tracks): a held turn at walking pace, once the yaw rate has built up.
			if not self.Wheeled and turn ~= 0 and v < 60 and now - (self.CmdTurnT or now) > TURN_SETTLE then
				h.Yaw = (h.Yaw or math_abs(self.YawRate or 0)) * 0.9 + math_abs(self.YawRate or 0) * 0.1
			end
		end
	end
	self.LearnV, self.LearnT = v, now
end

-- Fast / slow ticks -------------------------------------------------------------------------------

--- The drive lane (DRIVE_DT): fresh pose, yaw rate, the drive decision and the AIO drivetrain inputs.
function Unit:DriveStep(now)
	local bp, c = self.Baseplate, self.Ctrl
	if not IsValid(bp) or not IsValid(c) then return end -- Fast/Slow handle a removed vehicle
	local t0 = SysTime()
	self:ReadPose(bp, now)
	-- One forward read per step, shared with Unit:Drive and the no-reverse check (a yaw rate is a derivative: the
	-- forward vector's yaw gives the same rate as the plate's angles).
	local fwd = bp:GetForward()
	self.Fwd = fwd
	local yaw = math_deg(math.atan2(fwd.y, fwd.x))
	if self.LastYaw and self.LastYawT and now > self.LastYawT then
		self.YawRate = math_NormalizeAngle(yaw - self.LastYaw) / (now - self.LastYawT)
	end
	self.LastYaw, self.LastYawT = yaw, now
	if self.Wheeled == nil then
		local ct = c:GetTable()
		self.Wheeled = (ct.CanSteer or (c.GetForceCarSteering and c:GetForceCarSteering())) and true or false
	end
	-- Can it reverse? Commanded back for 1.2 s without moving backwards, twice: it cannot (some wheeled dupes).
	if not self.NoReverse then
		if (self.CmdThr or 0) == -1 then
			self.BackSince = self.BackSince or now
			if now - self.BackSince > 1.2 then
				if self.Vel:Dot(fwd) > -15 then self.NoReverseHits = (self.NoReverseHits or 0) + 1 end
				self.BackSince = nil
				if (self.NoReverseHits or 0) >= 2 then self.NoReverse = true end
			end
		else
			self.BackSince = nil
		end
	end
	-- Lane experience: each cell boundary crossed while driving proves that edge for vehicles.
	local vn = PB.VNav
	if vn and vn.Ready then
		local lp = self.LanePos
		if not lp then self.LanePos = Vector(self.Pos) elseif lp:DistToSqr(self.Pos) > (vn.Step * 0.9) ^ 2 then
			vn.Drove(lp, self.Pos)
			lp:Set(self.Pos)
		end
	end
	self:Drive(now)
	-- Faked drive (sv_fakedrive.lua, pb_fake_drive): PB moves the vehicle from the same drive commands; otherwise the
	-- AIO drives it on physics. Taken over once its drive kind is known (and, in mode 2, while no human can see it),
	-- handed back when that ends.
	local fd = PB.FakeDrive
	local fake = fd and fd.Enabled and self.Pos and fd.Enabled(self, now)
	if self.Fake then
		if fake then self:FakeStep(now) else self:FakeEnd() end
	elseif fake and self.Wheeled ~= nil and self:FakeBegin(now) then
		self:FakeStep(now)
	else
		self:AIO("ProcessDrivetrain", now, self.T)
	end
	local ms = (SysTime() - t0) * 1000
	local w = Units.Worst
	if ms > w.Drive then w.Drive, w.DriveWho = ms, self.Entry and self.Entry.Name or "?" end
end

function Unit:Fast(now)
	local bp, c = self.Baseplate, self.Ctrl
	if not IsValid(bp) or not IsValid(c) then return self:Die("removed") end -- removed mid-run; Slow checks the same
	self:ReadPose(bp, now)

	local t = self.T
	local w, t0 = Units.Worst, SysTime()
	-- Calm (no target, no threat for a few seconds): the turrets rest forward at IDLE_AIM_DT, and after TURRET_REST s
	-- they are switched off: ACF slews an active turret every tick (5 Angles a tick) even when it has nothing to aim at
	-- (dev/docs/MODEL.md G1). A target or a threat switches them on at once.
	local calm = not self.Target and now - (self.ThreatTime or -99) > 3 and not self:WatchPoint(now)
	if calm then
		self.RestAt = self.RestAt or now + TURRET_REST
		if self.TurretsOn and now >= self.RestAt then self:SetTurrets(false) end
	else
		self.RestAt = nil
		if not self.TurretsOn then self:SetTurrets(true) end
	end
	if self.TurretsOn and (not calm or now >= (self.NextIdleAim or 0)) then
		self.NextIdleAim = now + IDLE_AIM_DT
		local aim = self:ComputeAim(now)
		t.HitPos = aim
		self:AIO("ProcessTurrets", now, t, aim)
	end
	local t1 = SysTime()
	if (t1 - t0) * 1000 > w.Aim then w.Aim, w.AimWho = (t1 - t0) * 1000, self.Entry and self.Entry.Name or "?" end

	self:UpdateFire(now)
	-- The AIO's gun handling only matters while a trigger is held, and once after release (it consumes the release and
	-- stops its fire timers); otherwise it is two tables a call for nothing.
	local a = self.Actions
	local firing = a.Fire1 or a.Fire2 or a.Fire3 or a.FireSmoke
	local gunsDue = firing or self.WasFiring
	self.WasFiring = firing
	-- The main gun went off (Loaded -> anything else while the trigger was held): the distant war hears it (sv_ambience).
	local g1 = self.Gun1
	if gunsDue and IsValid(g1) then
		local st = g1.State
		if self.Gun1State == "Loaded" and st ~= "Loaded" and PB.Amb then PB.Amb.Event(self.Pos, 0, PB.Amb.SizeOf(g1.Caliber)) end
		self.Gun1State = st
	end
	if gunsDue and now >= (self.GunsOffUntil or 0) then
		-- ACF can throw inside a gun (seen: BulletData.MuzzleVel nil after an ammo crate died, run g1). That is the gun's
		-- problem, not the unit's: stop pulling the trigger for a growing while and keep driving and turning.
		local ok, err = pcall(c.ProcessGuns, c, t)
		if not ok then
			self.GunFaults = (self.GunFaults or 0) + 1
			self.GunsOffUntil = now + 5 * self.GunFaults
			self:Act("Fire1", false) self:Act("Fire2", false) self:Act("Fire3", false)
			if self.GunFaults == 1 then MsgN("[PB-outside] unit " .. self.Id .. " gun error, firing paused: " .. tostring(err)) end
		end
	end
	if IsValid(PB.ACFLink(t, "GuidanceComputer")) then self:AIO("ProcessGuidance", now, t) end
	local t2 = SysTime()
	if (t2 - t1) * 1000 > w.Fire then w.Fire, w.FireWho = (t2 - t1) * 1000, self.Entry and self.Entry.Name or "?" end

	if now >= (self.NextShift or 0) then
		self.NextShift = now + math_max(0.25, (c:GetShiftTime() or 500) / 1000)
		self:AIO("ProcessDrivetrainLowFreq", now, t)
	end

	if PB.CV.Debug:GetBool() and self.Path then
		local prev = self.Pos
		for i = self.PathIdx, #self.Path do
			debugoverlay.Line(prev, self.Path[i], FAST_DT * 1.5, self.Base:GetColorObj(), true)
			prev = self.Path[i]
		end
		if self.AimPoint and self.Target then debugoverlay.Line(self:Muzzle(), self.AimPoint, FAST_DT * 1.5, Color(255, 60, 60), true) end
	end
end

local ProbeOut = {}

-- Ground along a straight drive from A to B: a world trace down at every SHORT_GROUND_EVERY u of the way must find
-- ground no more than SHORT_DROP under the line, and the line must be no steeper than SHORT_SLOPE.
local SHORT_GROUND_EVERY, SHORT_DROP, SHORT_SLOPE = 400, 200, 0.7
local GaOut = {}
local GaData = { output = GaOut, mask = MASK_SOLID_BRUSHONLY }
local GaFrom, GaTo = Vector(), Vector()
function Units.GroundAlong(a, b)
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	local flat = math.sqrt(dx * dx + dy * dy)
	if math.abs(dz) > flat * SHORT_SLOPE + 60 then return false end
	local n = math.max(1, math.min(8, math.ceil(flat / SHORT_GROUND_EVERY)))
	GaData.start, GaData.endpos = GaFrom, GaTo
	for s = 1, n do
		local f = s / (n + 1)
		local x, y, z = a.x + dx * f, a.y + dy * f, a.z + dz * f
		GaFrom:SetUnpacked(x, y, z + 60)
		GaTo:SetUnpacked(x, y, z - SHORT_DROP)
		util.TraceLine(GaData)
		if not GaOut.Hit or GaOut.StartSolid then return false end
	end
	return true
end
-- Soldiers (NPCs, PB NextBots: CONTENTS_MONSTER) move out of the way or get run over; they are not walls to route around.
local ProbeData = { output = ProbeOut, mask = bit.band(MASK_SOLID, bit.bnot(CONTENTS_MONSTER)) }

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
	return not HdTr.output.Hit
end

--- The point a holding vehicle should face: a visible target, a recent hit's direction, or a watched contact. Numbers.
function Unit:ThreatPoint(now)
	local tgt = self.Target
	local p = tgt and tgt.Visible and tgt.Point
	if p then return p.x, p.y, p.z end
	if self.ThreatDir and now - (self.ThreatTime or -99) < 8 then
		local d = self.ThreatDir
		return self.Pos.x + d.x * 1500, self.Pos.y + d.y * 1500, self.Pos.z + 60
	end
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

-- Combat death: a vehicle that can no longer fight is a wreck, not a unit that keeps driving, aiming and holding its
-- base's cap. Out of ammo (every crate empty or gone) is death at once. Heavily damaged (HEAVY_DAMAGE of the settled
-- mass left), crewed by fewer than CREW_LEFT of its crew or by no living driver or no living gunner, without a working
-- engine, or without a working gun is death after its grace (ACF's legality checks disable parts for a few seconds).
-- Parts are listed once after the paste settles, so a check walks only those few parts.
local HEAVY_DAMAGE, CREW_LEFT = 0.5, 0.5
local function Depots() local cv = PB.CV.Resupply return cv ~= nil and cv:GetBool() end -- sv_resupply.lua
local GRACE = { knocked_out = 8, crew = 6, immobile = 20, disarmed = 20 }
local function Working(list)
	local n = 0
	for i = 1, #list do
		local e = list[i]
		if IsValid(e) and not e.Disabled then n = n + 1 end
	end
	return n
end
local function Listed(t, name, out)
	local v = PB.ACFLink(t, name)
	if type(v) ~= "table" then return out end
	for k, x in pairs(v) do
		local e = (type(k) ~= "number" and IsValid(k)) and k or (IsValid(x) and x) or nil
		if e then out[#out + 1] = e end
	end
	return out
end

-- ACF crew take G-force damage from frame-to-frame position (acf_crew EnforceGForces: 5 G hurts, 9 G kills) and ACF
-- destroys the whole contraption at 4 dead crew. PB moves vehicles by position (fake drive, the unseen hand-off, unstick
-- lifts), which reads as huge G: vehicles drove off fine and then blew up. A PB crew gets its own crew type without G
-- damage (shells, fire and spall still kill it); the shared ACF crew type is never touched.
local NO_G = { Damages = false }
function Units.GuardCrew(crews)
	for i = 1, #crews do
		local c = crews[i]
		local real = IsValid(c) and c.CrewType
		if real and not real.PB_Guard then
			local g = setmetatable({ Damages = false }, { __index = real.GForceInfo or NO_G })
			c.PB_RealCrewType = real
			c.CrewType = setmetatable({ PB_Guard = true, GForceInfo = g }, { __index = real })
		end
	end
end

function Units.UnguardCrew(crews)
	for i = 1, #crews do
		local c = crews[i]
		if IsValid(c) and c.PB_RealCrewType then c.CrewType, c.PB_RealCrewType = c.PB_RealCrewType, nil end
	end
end

function Unit:ListCombatParts()
	local crews, crates = {}, {}
	for _, ent in ipairs(self.Ents) do
		if IsValid(ent) then
			local c = ent:GetClass()
			if c == "acf_crew" then crews[#crews + 1] = ent elseif c == "acf_ammo" then crates[#crates + 1] = ent end
		end
	end
	local t = IsValid(self.Ctrl) and self.Ctrl:GetTable() or {}
	self.CombatParts = { Crews = crews, Crates = crates, Engines = Listed(t, "Engines", {}), Weapons = Listed(t, "Weapons", {}) }
end

--- The reason this vehicle can no longer fight, or nil. Returns the reason and whether it counts at once.
function Unit:OutOfFight()
	local p = self.CombatParts
	if not p then return end
	if #p.Crates > 0 then
		local rounds = 0
		for i = 1, #p.Crates do
			local c = p.Crates[i]
			if IsValid(c) then
				-- A crate that reports no count (another ACF version) is never read as empty.
				rounds = rounds + (tonumber(c.Amount) or math.huge)
			end
		end
		-- With supply depots an empty vehicle drives home and rearms (the retreat in Unit:Slow); without, it is done.
		if rounds <= 0 and not Depots() then return "no_ammo", true end
	end
	if self.Health < HEAVY_DAMAGE then return "heavy_damage", true end
	if #p.Crews > 0 then
		local alive, driver, gunner, hasDriver, hasGunner = 0, false, false, false, false
		for i = 1, #p.Crews do
			local c = p.Crews[i]
			local role = c.PB_Role
			if role == nil and IsValid(c) then role = tostring(c.CrewTypeID or "") c.PB_Role = role end
			if role == "Driver" then hasDriver = true elseif role == "Gunner" then hasGunner = true end
			if IsValid(c) and c.IsAlive ~= false then
				alive = alive + 1
				if role == "Driver" then driver = true elseif role == "Gunner" then gunner = true end
			end
		end
		if alive < #p.Crews * CREW_LEFT or (hasDriver and not driver) or (hasGunner and not gunner) then return "crew" end
	end
	local engines, weapons = #p.Engines > 0 and Working(p.Engines), #p.Weapons > 0 and Working(p.Weapons)
	if engines == 0 and weapons == 0 then return "knocked_out" end
	if engines == 0 then return "immobile" end
	if weapons == 0 then return "disarmed" end
end

--- Liveness watchdog test: true when a unit that wants to move has made no progress for 60 s (30 s if it never moved).
--- Progress: 300 u closer to its goal than ever, reaching the next waypoint of the same route (a route that leads away
--- from the goal first, out of a walled spawn or round a block, was recycled while driving fine), or without a goal
--- 300 u from where it last progressed. A new route from a repath is not progress, so a wedged unit still times out.
function Unit:NoProgress(now)
	local goalD = self.Order and self.Order.Pos and self.Pos:Distance(self.Order.Pos)
	local closer = goalD and (not self.GoalBest or goalD < self.GoalBest - 300)
	if goalD and (not self.GoalBest or goalD < self.GoalBest) then self.GoalBest = goalD end
	local path = self.Path
	local advanced = path ~= nil and path == self.ProgPath and (self.PathIdx or 1) > (self.ProgIdx or 1)
	if path ~= self.ProgPath then self.ProgPath, self.ProgIdx = path, self.PathIdx or 1 end
	if not self.ProgPos or not self.WantsMove or closer or advanced or (not goalD and self.Pos:DistToSqr(self.ProgPos) > 300 * 300) then
		if self.ProgPos and self.WantsMove then self.EverMoved = true end
		self.ProgPos, self.ProgT, self.ProgIdx = self.Pos, now, self.PathIdx or 1
		return false
	end
	return now - self.ProgT > (self.EverMoved and 60 or 30) -- a vehicle that never moved at all is judged sooner
end

function Unit:Slow(now)
	-- Death / disable checks.
	if not IsValid(self.Ctrl) or not IsValid(self.Baseplate) then return self:Die("removed") end
	local con = self.Ctrl:CFW_GetContraption()
	if con and con.ACF_AllCrewKilled then return self:Die("crew") end

	-- Health is the surviving part mass. It only changes when a part is removed, so it is kept by events: every re-sum
	-- records each part's mass and the EntityRemoved hook below subtracts a removed part's (dev/docs/MODEL.md G2). Re-summed
	-- (hundreds of C calls) only while masses are still settling after the paste and as a slow fallback.
	local mass = self.MassNow
	if not mass or not self.MassSettled or now - self.MassAt >= MASS_EVERY then
		mass = 0
		for _, ent in ipairs(self.Ents) do
			if IsValid(ent) then
				local phys = ent:GetPhysicsObject()
				local m = IsValid(phys) and phys:GetMass() or 0
				ent.PB_Mass = m
				mass = mass + m
			end
		end
		self.MassNow, self.MassAt = mass, now
	end
	-- Part masses are still being applied for a few seconds after a paste (deferred mass modifiers: a vehicle read 90 t at
	-- spawn and 12.7 t once settled), so the baseline is measured after they settle; until then the unit counts as whole.
	if not self.MassSettled then
		if now - self.Spawned >= 4 then
			self.InitialMass, self.MassSettled = math_max(mass, 1), true
		else
			mass = self.InitialMass
		end
	end
	self.Health = mass / self.InitialMass
	if self.Health < 0.2 then return self:Die("health") end
	if self.MassSettled and not self.Inserted then
		if not self.CombatParts then self:ListCombatParts() end
		local why, atOnce = self:OutOfFight()
		if why then
			if self.OutWhy ~= why then self.OutWhy, self.OutSince = why, now end
			if atOnce or now - self.OutSince >= GRACE[why] then return self:Die(why) end
		else
			self.OutWhy, self.OutSince = nil, nil
		end
	end

	if self.Baseplate:GetUp().z < 0.25 then
		self.FlipTime = self.FlipTime + SLOW_DT
		-- Unobserved and upside down: a small flank lift every few seconds (never in front of a player), then give up.
		if self.FlipTime > 3 and now >= (self.NextNudge or 0) and (self.Nudges or 0) < 6 then
			self.NextNudge, self.Nudges = now + 4, (self.Nudges or 0) + 1
			if self:Unobserved() then self:Nudge(true) end
		end
		if self.FlipTime > 16 then return self:Die("flipped") end
	else
		self.FlipTime = 0
	end

	if self.Health < self.LastHealth - 0.04 then
		self.LastHit = now
		if now >= self.NextSmoke and self.Health < 0.8 then
			self.SmokeUntil, self.NextSmoke = now + 0.4, now + 30
		end
	end
	self.LastHealth = self.Health

	-- Spawn protection only: at home, never left, and within safe_zone_time of activation. Staying home is no shield.
	local home = PB.InSafeZone(self.Base, self.Pos)
	if not home then self.LeftHome = true end
	self.AtHome = home
	self.InSafe = home and not self.LeftHome and now - (self.ActivatedAt or now) < PB.CV.SafeZoneTime:GetFloat()

	if now >= (self.NextRefresh or 0) then
		self.NextRefresh = now + 3
		self.Ctrl:RegroupWeapons()
		self:RefreshWeapons()
		self:RefreshParts()
		self.Ctrl:AnalyzeCams()
	end

	self:Sense(now)

	-- Retreat: badly hurt -> home, recycled for a partial refund; only out of main-gun ammo -> the side's nearest depot
	-- (its HQ or a zone it holds uncontested, sv_resupply.lua), rearmed there and back in the fight.
	local order = self.Order
	local depots = Depots()
	local supply = PB.Resupply
	if (not order or order.Type ~= "retreat") and (self.Diff.Retreat > 0 or depots) then
		local noAmmo = self:OutOfAmmo()
		if self.Diff.Retreat > 0 and self.Health < self.Diff.Retreat + 0.1 or noAmmo then
			local pos, zone = self.Base:GetPos(), nil
			if supply and supply.RetreatTarget then pos, zone = supply.RetreatTarget(self) end
			self:SetOrder({ Type = "retreat", Pos = pos, Depot = zone })
			order = self.Order
		end
	end
	local depot = order and order.Type == "retreat" and order.Depot
	if depot then
		if not (IsValid(depot) and depot:GetOwnerBase() == self.Base and not depot:GetContested()) or not supply.CanRejoin(self) then
			self:SetOrder({ Type = "retreat", Pos = self.Base:GetPos() }) -- the depot fell or the unit got hurt on the way
			order = self.Order
		elseif self.Arrived or supply.AtDepot(self, depot) then
			if supply.Unit(self) then
				supply.Rearmed(self, depot)
				self:SetOrder(nil)
			else
				self:SetOrder({ Type = "retreat", Pos = self.Base:GetPos() })
			end
			order = self.Order
		end
	end
	-- Home, or at the end of its retreat route (the ladder may have moved the goal off the base): recycle as planned. An
	-- arrived retreater used to keep "wanting to move" until the stall watchdog recycled it (bigcity mob2b, why=arrived).
	if order and order.Type == "retreat" and not order.Depot and (self.Arrived or self.AtHome and self.Pos:DistToSqr(self.Base:GetPos()) < (self.Base:GetExclusion() * 0.6) ^ 2) then
		-- The base depot rearms a unit that is still mostly whole; the commander gives it a new order (sv_resupply.lua).
		if PB.Resupply and PB.Resupply.Unit(self) then
			PB.Resupply.Rearmed(self, nil)
			self:SetOrder(nil)
			order = nil
		else
			return self:Recycle()
		end
	end

	if self.TestUntil and self:SelfTest(now) then return end

	-- Stuck detection & the unstick ladder (Unit:Unstick). Turning on the spot is progress, not a stall.
	local speed = self.Vel:Length() * KMH
	local phys = self.Baseplate:GetPhysicsObject()
	local moving = speed >= 2 or (IsValid(phys) and math_abs(phys:GetAngleVelocity().z) > 8)
	self.Moving = moving
	if moving then self.YieldTotal = math_max(0, self.YieldTotal - 0.25) end
	if self.WantsMove and now >= self.RecoverUntil and not moving then
		self.StuckTime = self.StuckTime + SLOW_DT
		if self.StuckTime > 2.5 then
			self.StuckTime = 0
			self:Unstick(now)
		end
	else
		self.StuckTime = 0
	end
	-- In water (at least half under): back out, then make for the nearest dry nav node before the rest of the route (a
	-- repath from inside the water led deeper: live, one IFV logged 8 escapes in a row); the lane counts as failed.
	-- InWater (any depth) also turns off the drive probe's water check, which only keeps a dry vehicle dry.
	if not self.Amphibious then
		local wl = self.Baseplate:WaterLevel()
		self.InWater = wl > 0
		if wl == 0 then -- where it last stood dry: the way out it is known to reach (Unit:DryFirst)
			self.WetRun = 0
			local d = self.LastDry
			if d then d:SetUnpacked(self.Pos.x, self.Pos.y, self.Pos.z) else self.LastDry = Vector(self.Pos.x, self.Pos.y, self.Pos.z) end
		end
		if wl >= 2 and now >= (self.WaterCheckAt or 0) and now >= self.RecoverUntil then
			self.WaterCheckAt = now + 3
			Units.WaterEscapes = (Units.WaterEscapes or 0) + 1
			self.WaterEsc = (self.WaterEsc or 0) + 1
			-- Drowning: six escapes in a row (18 s) without getting dry. It is no use and looks broken, so it is refunded
			-- once no player sees it (live: one stayed in for 39 stuck events, most of a run's 186 escapes were a few such).
			self.WetRun = (self.WetRun or 0) + 1
			if self.WetRun >= WET_GIVEUP and self:Unobserved() then
				Units.Drowned = (Units.Drowned or 0) + 1
				self.Why = "water"
				return self:Recycle()
			end
			self:Unstick(now, "water")
			self:DryFirst()
		end
	end
	if self.RepathAt and now >= self.RepathAt then self.RepathAt = nil self:Repath() end
	-- The reach attempt: paused while the unit stops on purpose (fighting, holding, yielding, recovering).
	local try = self.Reach
	if try then
		if self.InHold or self:TurnToFight(now) or now < self.HaltUntil or now < self.YieldUntil or now < self.RecoverUntil or self.Overwatch then try:Hold(SLOW_DT) end
		local st = try:Step(now)
		if st == "done" then
			self.Reach = nil
		elseif st ~= "running" then
			-- Failed: exclude this tool for this goal and attempt the next (random tools once all have failed).
			self.ReachExclude[try.Key] = true
			Units.ReachFails = (Units.ReachFails or 0) + 1
			if Units.StallLogs < 300 then
				MsgN(string.format("[PB-brain] unit %d %s: reach with %s %s after %.0f s (chance %.2f%s); next tool", self.Id, self.Entry.Name or "?",
					try.Key, st, now - try.Started, try.Chance, try.Random and ", random" or ""))
			end
			self:BeginReach(now)
			self.StuckCount, self.StuckAnchor = 0, nil
			self:Repath()
		end
	end
	if self.StuckAnchor and self.Pos:DistToSqr(self.StuckAnchor) > 700 * 700 then
		if self.ChokeKey and self.StuckCount <= 1 then Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 1, "unit:" .. self.Id, 0.5) end
		self.StuckCount, self.StuckAnchor, self.ChokeKey = 0, nil, nil
	end
	self:SpawnEscape(now)

	-- Liveness watchdog, the last rung of the ladder: a unit that wants to move but has gone nowhere for a long time
	-- (immobilised by damage, wedged, bad dupe) is recycled for a refund so its base can field a working vehicle.
	if self:NoProgress(now) then
		if self:Rescue(now) then return end -- unseen: carried past the obstacle instead of recycled and re-pasted
		PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
		Units.Recycles = Units.Recycles or {}
		table.insert(Units.Recycles, 1, { Name = self.Entry.Name, Why = self.Why, MovedEver = self.EverMoved or false, Stuck = self.StuckTotal,
			Amphibious = self.Amphibious or false, Water = IsValid(self.Baseplate) and self.Baseplate:WaterLevel() or -1 })
		Units.Recycles[11] = nil
		self.Stalled = true
		self:ReportRoute(0)
		self:ReportSpot(0)
		MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=%s moved_ever=%s stuck_events=%d route=%s", self.Id, self.Entry.Name or "?", tostring(self.Why), tostring(self.EverMoved or false), self.StuckTotal, tostring(self.RouteKey)))
		-- Never moved at all: evidence against its drive on this map (PB.Vehicles.Immobile); a unit that drove and then got
		-- wedged says nothing about the dupe.
		if not self.EverMoved then
			PB.Vehicles.DriveReport(self.Entry, 0, "watchdog:" .. self.Id)
			self.Entry.NeverMoved = (self.Entry.NeverMoved or 0) + 1 -- this map: two of these and the type is not bought again
		end
		return self:Recycle()
	end

	-- Water is not solid, so no hull trace sees it: a non-amphibious vehicle checks for it separately (Units.Wet) before
	-- a shortcut and at its probe's reach ahead (live: tracked vehicles drove into gm_construct's water, 54 escapes).
	-- Obstacle probe ahead (hull trace scaled to speed and footprint).
	if self.WantsMove and now >= self.AvoidUntil then
		local fwd = self.Baseplate:GetForward()
		local len = 220 + self.Vel:Length() * 0.8
		local half = math_min(self.Footprint * 0.5, 120)
		-- Low enough to see kerbs, planters and low walls (bigcity mob2a: "stuck_driving" with nothing seen ahead was a
		-- probe that only swept 60-120 u up); ground ramps are ignored by the normal test below.
		ProbeData.start = self.Pos + UP * 16
		ProbeData.endpos = ProbeData.start + fwd * len
		if not self.ProbeMins then self.ProbeMins, self.ProbeMaxs = Vector(-8, -half, 0), Vector(8, half, 60) end -- per unit, once
		ProbeData.mins, ProbeData.maxs = self.ProbeMins, self.ProbeMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local wall = ProbeOut.Hit and ProbeOut.HitNormal.z < 0.7
		local ex, ey = ProbeData.endpos.x, ProbeData.endpos.y
		if not wall and not self.Amphibious and not self.InWater and Units.Wet(ex, ey, self.Pos.z) then
			-- water at the probe's reach: steer off it like a wall, the side with more dry reach. Checked also when the probe
			-- touched a ramp: a shore slopes into the lake. Not halfway too: that turned vehicles off routes along a shore
			-- (live: stuck_driving rose to 329 in 30 min with it).
			self.BlockT, self.BlockKind, self.Blocker = now, "world", nil
			local best, bestS = 40, -1
			for _, side in ipairs({ 40, -40 }) do
				local d = Angle(0, fwd:Angle().y + side, 0):Forward() * len
				local s = Units.Wet(self.Pos.x + d.x, self.Pos.y + d.y, self.Pos.z) and 0 or 1
				if s > bestS then best, bestS = side, s end
			end
			self.AvoidBias, self.AvoidUntil = best, now + 1.2
		elseif wall and not (IsValid(ProbeOut.Entity) and ProbeOut.Entity.PB_Unit) and ProbeOut.HitWorld and self:WallAhead(now) then
			self.BlockT, self.BlockKind, self.Blocker = now, "world", nil
		elseif wall then
			local ent = ProbeOut.Entity
			local o = IsValid(ent) and ent.PB_Unit
			if o == self then o = nil end
			self.BlockT, self.BlockKind, self.Blocker = now, o and "unit" or "world", o
			if not o then self.BlockEnt, self.BlockHit, self.BlockNz = ent, ProbeOut.HitPos, ProbeOut.HitNormal.z end
			-- Right of way: the lower id keeps going, but only while it really is going. A blocker that is parked, holding
			-- or stuck itself is driven around instead of waited for (that wait was the nose-to-nose deadlock), and nobody
			-- waits more than a few seconds in total.
			local friendly = o and not PB.BasesHostile(o.Base, self.Base)
			if friendly and o.Id < self.Id and o.Moving and o.WantsMove and not o.InHold and self.YieldTotal < 8 then
				self.YieldUntil = now + 1.0
				self.YieldTotal = self.YieldTotal + 1
			else
				local best, bestFrac = 40, -1
				for _, side in ipairs({ 40, -40 }) do
					ProbeData.endpos = ProbeData.start + Angle(0, fwd:Angle().y + side, 0):Forward() * len
					util_TraceHull(ProbeData)
					if ProbeOut.Fraction > bestFrac then best, bestFrac = side, ProbeOut.Fraction end
				end
				self.AvoidBias, self.AvoidUntil = best, now + 1.2
			end
		end
	end

	-- Shortcut: skip a waypoint when the next-but-one is already in clear view and there is ground all the way to it
	-- (a clear line across a canyon, off a bridge deck or over a ledge is no drive).
	local p = self.Path
	if p and self.PathIdx < #p then
		ProbeData.start = self.Pos + UP * 60
		ProbeData.endpos = p[self.PathIdx + 1] + UP * 60
		ProbeData.mins, ProbeData.maxs = self.ShortMins, self.ShortMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local nx = p[self.PathIdx + 1]
		if not ProbeOut.Hit and Units.GroundAlong(self.Pos, nx) and (self.Amphibious or not (Units.Wet((self.Pos.x + nx.x) * 0.5, (self.Pos.y + nx.y) * 0.5, (self.Pos.z + nx.z) * 0.5)
			or Units.Wet(self.Pos.x * 0.25 + nx.x * 0.75, self.Pos.y * 0.25 + nx.y * 0.75, self.Pos.z * 0.25 + nx.z * 0.75))) then
			self.PathIdx = self.PathIdx + 1
		end
	end

	self:Overwatching(now) -- sets self.Overwatch for this step's Classify and the drive lane
	self:Classify(now)
	if self:RecycleIfNoDrive(now) then return end

	self:LeaveHoldIfPushed()
	self:HullDown(now)

	self:BreakContact(now)
	self.DriveFar = not self.Target and now - (self.ThreatTime or -99) > 5 and now >= self.RecoverUntil
		and now - (self.BlockT or -99) > TIGHT_FOR * 2 and Units.NearestHuman2(self.Pos) > DRIVE_LOD_FAR2

	-- Calm for SLEEP_AFTER seconds: go dormant (Unit:Sleep); calm and travelling unseen: travel as a ghost.
	if self:CanSleep(now) then
		self.CalmSince = self.CalmSince or now
		if now - self.CalmSince >= SLEEP_AFTER then self:Sleep(now) end
	elseif self:CanGhost(now) then
		self.CalmSince = self.CalmSince or now
		if now - self.CalmSince >= SLEEP_AFTER then self:StartGhost(now) end
	else
		self.CalmSince = nil
	end
end

--- Why is this unit (not) moving? One word, cheap and pure (only sets self.Why), recorded in every probe sample and in
--- the stall log. Deliberate
--- causes: hold, hulldown, halt, arrived, yield, recover, noorder. Faults: flipped, nopath, blocked_unit, blocked_world, nodrive, stuck_driving.
function Unit:Classify(now)
	local w
	if self.Baseplate:GetUp().z < 0.25 then w = "flipped"
	elseif self.TestUntil then w = "selftest"
	elseif not self.Order then w = "noorder"
	elseif self.InHold then w = self.HullDownSpot and "hulldown" or "hold"
	elseif self.Arrived then w = "arrived"
	elseif now < self.HaltUntil then w = "halt"
	elseif self.Overwatch then w = "overwatch"
	elseif now < self.YieldUntil then w = "yield"
	elseif now < self.RecoverUntil then w = "recover"
	elseif self.Moving then w = "moving"
	elseif self.PathPending then w = "pathwait"
	elseif not self.WantsMove then w = "idle"
	elseif self.PathFallback and self.StuckTotal > 0 then w = "nopath"
	elseif self.BlockT and now - self.BlockT < 2 then w = self.BlockKind == "unit" and "blocked_unit" or "blocked_world"
	elseif not self:DriveOk() then w = "nodrive"
	else w = "stuck_driving" end -- drivetrain fine, nothing ahead, still not moving: wedged or high-centred
	self.Why = w
end

--- A vehicle with no powered ground drive at all (helicopter listed as ground, missing wheels or gearbox) that has never
--- moved is not worth keeping: refund it and bench its dupe at once instead of letting it sit as a dead unit. Reads the
--- cause Classify set. Returns true when the unit was recycled (the caller must stop working on it this tick).
function Unit:RecycleIfNoDrive(now)
	local w = self.Why
	if w == "nodrive" and not self.EverMoved and not self.Stalled then
		self.NoDriveT = self.NoDriveT or now
		if now - self.NoDriveT > 8 and self.T and not next(self.T.Wheels or {}) then
			self.Stalled = true
			PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
			local e = self.Entry
			PB.Vehicles.DriveReport(e, 0, "nodrive:" .. self.Id)
			MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=nodrive no powered wheels or tracks; reported against its drive on this map", self.Id, e and e.Name or "?"))
			self:Recycle()
			return true
		end
	elseif w ~= "nodrive" then
		self.NoDriveT = nil
	end
	return false
end

--- Drive self-test right after activation (task mobility-2). Under throttle and a turn the vehicle must move 50 u or turn
--- 20 degrees within DRIVE_TEST s. If not: release the parking brake and re-engage gear 1, then try the other steering mode
--- (car / tank); a dupe still without motion is refunded in full and reported to PB.Vehicles.Drive, so after a second such
--- failure its commander stops buying it on this map. Returns true when the unit was removed.
function Unit:SelfTest(now)
	local dx, dy = self.Pos.x - self.TestPos.x, self.Pos.y - self.TestPos.y
	local turned = math_abs(math_NormalizeAngle(self.Baseplate:GetAngles().y - self.TestYaw))
	if dx * dx + dy * dy > 50 * 50 or turned > 20 then
		self.TestUntil = nil
		PB.Vehicles.DriveReport(self.Entry, 1, "unit:" .. self.Id)
		return false
	end
	if now < self.TestUntil then return false end
	local t, c = self.T, self.Ctrl
	self.TestStage = self.TestStage + 1
	if self.TestStage == 1 then
		if c.SetWireParkingBrake then c:SetWireParkingBrake(t, false) end
		for engineValue in pairs(t.Engines or {}) do if IsValid(engineValue) then engineValue:TriggerInput("Active", true) end end
		local gbValue = PB.ACFLink(t, "Gearbox") if IsValid(gbValue) then gbValue:TriggerInput("Gear", 1) end
	elseif self.TestStage == 2 then
		c:SetForceCarSteering(not c:GetForceCarSteering())
		self.CanNeutral = t.CanNeutral and not (t.CanSteer or c:GetForceCarSteering())
	else
		self.TestUntil, self.Stalled = nil, true
		PB.Vehicles.DriveReport(self.Entry, 0, "unit:" .. self.Id)
		MsgN(string.format("[PB-stall] BENCH unit %d %s why=selftest no motion under throttle after brake release and both steering modes; refunded (not a stall recycle)",
			self.Id, self.Entry and self.Entry.Name or "?"))
		if IsValid(self.Base) then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
		self:Despawn(0)
		return true
	end
	self.TestPos, self.TestYaw, self.TestUntil = self.Pos, self.Baseplate:GetAngles().y, now + DRIVE_TEST
	return false
end

--- Does the drivetrain look able to move the vehicle (gearbox, powered wheels, an engine that is on)?
function Unit:DriveOk()
	local t = self.T
	if not t or not IsValid(PB.ACFLink(t, "Gearbox")) or not next(t.Wheels or {}) then return false end
	for engineValue in pairs(t.Engines or {}) do
		if IsValid(engineValue) and engineValue.Active ~= false then return true end
	end
	return false
end

local ObsData = { mask = MASK_SOLID_BRUSHONLY }
--- True when no living player is within 2500 u with a clear line to the vehicle (so a nudge cannot be seen).
function Unit:Unobserved()
	local pos = self.Pos + UP * 40
	for _, p in ipairs(player.GetAll()) do
		if p:Alive() and p:GetPos():DistToSqr(pos) < 2500 * 2500 then
			ObsData.start, ObsData.endpos = p:EyePos(), pos
			if util_TraceLine(ObsData).Fraction > 0.98 then return false end
		end
	end
	return true
end

--- Small physical help for a wedged or upside-down vehicle (callers check Unobserved first): an upward impulse, or a lift of
--- the lower flank to roll it back onto its tracks. Bounded: the ladder uses it a handful of times per unit.
function Unit:Nudge(upright)
	local bp = self.Baseplate
	local phys = IsValid(bp) and bp:GetPhysicsObject()
	if not phys or not IsValid(phys) then return end
	-- Only the baseplate simulates (parented parts add no physics mass), so an impulse sized by the whole contraption's
	-- mass launched it at 160 x (total / baseplate mass) u/s: bigcity 300 s run m3 saw 4 units hurled 2300-2900 u up
	-- and removed. Sized by what actually moves, capped: at most ~250 u/s.
	local total = math.min(self.InitialMass or phys:GetMass(), phys:GetMass() * 1.6)
	phys:Wake()
	if upright then
		local right = bp:GetRight()
		local sign = right.z > 0.1 and -1 or (right.z < -0.1 and 1 or ((self.Nudges or 0) % 2 == 0 and 1 or -1))
		phys:ApplyForceOffset(UP * total * 300, bp:GetPos() + right * sign * 120)
	else
		phys:ApplyForceCenter(UP * total * 160 + bp:GetForward() * total * 60)
	end
end

local function StallLog(u, rung)
	local w = tostring(u.Why)
	Units.StallWhy[w] = (Units.StallWhy[w] or 0) + 1
	local now = CurTime()
	if now - Units.StallLogT0 > 3600 then Units.StallLogs, Units.StallLogT0 = 0, now end -- 300 lines per rolling hour
	Units.StallLogs = Units.StallLogs + 1
	if Units.StallLogs > 300 or u.StuckTotal > 8 then return end -- bounded: a bad map must not flood the console
	local p = u.Pos
	MsgN(string.format("[PB-stall] unit %d %s #%d rung %d why=%s route=%s path=%s speed=%.1f up=%.2f blocker=%s at %d,%d,%d",
		u.Id, u.Entry.Name or "?", u.StuckTotal, rung, tostring(u.Why), tostring(u.RouteKey), tostring(u.PathWhy), u.Vel:Length() * KMH,
		u.Baseplate:GetUp().z, u.Blocker and u.Blocker.Entry and u.Blocker.Entry.Name or "-", p.x, p.y, p.z))
	if u.Why == "blocked_world" and u.BlockHit then -- what the world probe hit (the geometry behind a recurring choke)
		local e, h = u.BlockEnt, u.BlockHit
		MsgN(string.format("[PB-stall]   hit %s %s at %d,%d,%d nz=%.2f", IsValid(e) and e:GetClass() or "world", IsValid(e) and tostring(e:GetModel()) or "-", h.x, h.y, h.z, u.BlockNz or 0))
	end
end

--- The unstick ladder, one rung per stuck event (2.5 s of wanting to move without moving); it resets after 700 u of progress.
---  1 reverse and turn away   2 remember the spot as bad, give this route up and try another mode   3 a hop if unobserved
---  4 pick a different goal point and start again. The liveness watchdog in Slow stays the last resort.
--- Why: the cause when the caller knows it ("water"); otherwise Classify names it. A water escape used to be relabelled
--- by Classify as "moving" (the vehicle is still driving), which hid 54 water escapes in the live stall log.
function Unit:Unstick(now, why)
	self.StuckCount, self.StuckTotal = self.StuckCount + 1, self.StuckTotal + 1
	self.LastStuckT = now
	if PB.VNav and PB.VNav.Ready then PB.VNav.Wedged(self.Pos, self.Baseplate:GetForward()) end
	self.StuckAnchor = self.StuckAnchor or self.Pos
	self.RouteStuck = true
	local n = self.StuckCount
	if why then self.Why = why else self:Classify(now) end
	-- Third rung (the hop) with no progress since the first stall: a poor mover here. Once per vehicle life, a low mark
	-- (0.1): with the 0.6 prior and a passed spawn test, five stalled vehicles bring the dupe under the roster's 0.35
	-- (0.33) while one stall among good drives does not (0.78) (live: AA15 made 35% of all throttle-without-motion
	-- stalls, passed its spawn drive test and kept being bought).
	if n == 3 and self.Why ~= "water" and not self.DriveNoted and PB.Vehicles and PB.Vehicles.DriveReport then -- water is a routing fault, not the dupe's
		self.DriveNoted = true
		PB.Vehicles.DriveReport(self.Entry, 0.1, "stalls:" .. tostring(self.Id))
	end
	StallLog(self, n)

	if self.Why == "blocked_world" then -- remember where this width wedged against the world (Units.Choke)
		self.ChokeKey = Units.ChokeKey(self.Pos + self.Baseplate:GetForward() * 100)
		Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 0, "unit:" .. self.Id)
	end

	self.RecoverTurn = self.RecoverTurn and -self.RecoverTurn or (math_random(0, 1) == 0 and -1 or 1)
	local back = n <= 1 and 1.6 or 2.4
	-- Two units queued at the same choke: the later id backs off further and waits, so the other gets through.
	for _, o in ipairs(Units.List) do
		if o ~= self and o.Alive and o.Id < self.Id and o.WantsMove and o.Pos and o.Pos:DistToSqr(self.Pos) < 450 * 450
			and not PB.BasesHostile(o.Base, self.Base) then
			back = back + 1.5
			self.YieldUntil = now + back + 2
			break
		end
	end
	if self.Blocker and self.Blocker.Id and self.Id > self.Blocker.Id and self.BlockT and now - self.BlockT < 3 then back = back + 1.2 end -- the later id gives way for longer
	self.RecoverUntil = now + back
	if n >= 2 then
		PB.Nav.MarkBad(self.Pos + self.Baseplate:GetForward() * ((self.Footprint or 150) + 120), 4 + n)
		self.RouteTried[self.RouteKey or "std"] = true
		self:ReportRoute(0)
		self:ReportSpot(0)
	end
	if n == 3 and self:Unobserved() then self:Nudge(false) end
	-- Rungs 1-3 are reflexes inside an attempt; whether the goal is still reachable this way is the reach attempt's call
	-- (it stalls, records the failure and switches tool).
	self.RepathAt = now + back + 0.1
end

--- A held position is re-evaluated when the commander changes orders; pushed over 900 u off it, the vehicle drives back.
--- It is no longer arrived either: a stale Arrived labelled every stall on the way back "arrived" (live, 12-vehicle run:
--- 16 of 53 stalls), hiding the real cause.
function Unit:LeaveHoldIfPushed()
	if self.InHold and self.Order and self.Order.Pos:DistToSqr(self.Pos) > 900 * 900 then
		self.InHold, self.Arrived = false, false
		self:Repath()
		return true
	end
	return false
end

--- The nearest nav node to P with no water, lifted 8 u, or nil.
function Units.DryNear(p)
	local nav = PB.Nav
	if not (nav and nav.Ready) then return nil end
	local n = nav.Nearest(p)
	if not n or (nav.Water and nav.Water[n]) then return nil end
	local q = nav.Pos[n]
	if Units.Wet(q.x, q.y, q.z) then return nil end
	return q + UP * 8
end

--- Puts the last dry spot (else the nearest dry nav node) in front of the rest of the route and holds the repath (a copy: paths can be shared).
function Unit:DryFirst()
	local p = self.Path
	if not (p and p[self.PathIdx or 1]) then return false end
	-- Back to where it last stood dry (it drove in from there); the nearest dry nav node can lie across the water (live: an
	-- SPG went deeper on each of 7 escapes heading for one).
	local d = self.LastDry and (self.LastDry + UP * 8) or Units.DryNear(self.Pos)
	if not d then return false end
	local new = { d }
	for k = self.PathIdx or 1, #p do new[#new + 1] = p[k] end
	self.Path, self.PathIdx, self.RepathAt = new, 1, nil
	return true
end

function Unit:OutOfAmmo()
	local g = self.Gun1
	if not IsValid(g) or not g.Crates then return false end
	for crate in pairs(g.Crates) do
		if IsValid(crate) and (crate.Amount or 0) > 0 then return false end
	end
	return g.State ~= "Loaded"
end

-- Damage attribution: who shot us (lets units react to unseen attackers).
hook.Add("ACF_OnDamageEntity", "PB_Attribution", function(ent, _, dmgInfo)
	local victim = ent.PB_Unit
	if not victim or not victim.Alive or not dmgInfo or not dmgInfo.GetInflictor then return end
	local inf = dmgInfo:GetInflictor()
	local attacker = IsValid(inf) and inf.PB_Unit
	victim.LastHit = CurTime()
	if victim.Dormant then victim:WakeUp("hit") end
	-- Hits from something it cannot see (one shell damages many parts: hits closer than 0.5 s are one) feed BreakContact.
	local hitNow = CurTime()
	if not (victim.Target and victim.Target.Visible) and hitNow - (victim.UnseenLast or -99) > 0.5 then
		if hitNow - (victim.UnseenLast or -99) > UNSEEN_WINDOW then victim.UnseenHits = 0 end
		victim.UnseenHits, victim.UnseenLast = (victim.UnseenHits or 0) + 1, hitNow
	end
	victim.LastDmg = { Type = dmgInfo.GetDamageType and dmgInfo:GetDamageType() or 0, Class = IsValid(inf) and inf:GetClass() or "none", Amount = dmgInfo.GetDamage and dmgInfo:GetDamage() or 0, At = CurTime() }
	if attacker and attacker ~= victim then
		victim.LastAttacker = attacker
		if attacker.Pos and victim.Pos then
			victim.ThreatDir = (attacker.Pos - victim.Pos):GetNormalized()
			victim.ThreatTime = CurTime()
		end
	elseif dmgInfo.Origin and victim.Pos then
		victim.ThreatDir = (dmgInfo.Origin - victim.Pos):GetNormalized()
		victim.ThreatTime = CurTime()
	end
end)

-- A destroyed or removed part takes its mass off its unit's health at once (dev/docs/MODEL.md G2).
hook.Add("EntityRemoved", "PB_UnitMass", function(ent)
	local u = ent.PB_Unit
	local m = u and ent.PB_Mass
	if m and u.Alive and u.MassNow then
		u.MassNow = u.MassNow - m
		ent.PB_Mass = nil
	end
end)

-- Engine damage (fall, crush, world, blast) never passes the ACF hook; keep the biggest recent hit per type for diagnosis.
hook.Add("EntityTakeDamage", "PB_EngineDamage", function(ent, dmgInfo)
	local unit = ent.PB_Unit
	if not unit or not unit.Alive then return end
	local t = unit.EngineDmg or {}
	unit.EngineDmg = t
	local typeValue = dmgInfo:GetDamageType()
	t[typeValue] = (t[typeValue] or 0) + dmgInfo:GetDamage()
end)

-- Lifecycle ---------------------------------------------------------------------------------------

function Unit:Shutdown()
	if self.Fake then self:FakeEnd() end -- a faked drive's wreck falls on physics too
	if self.Dormant then self:Unfreeze() self.Dormant = false end -- a wreck falls and burns like any other
	self.Alive = false
	if self.Squad and PB.Infantry then PB.Infantry.Attach(self.Squad, nil) end
	self:ReleaseAll()
	if IsValid(self.Ctrl) then
		local t = self.Ctrl:GetTable()
		t.Active = false
		for engineValue in pairs(t.Engines or {}) do if IsValid(engineValue) then engineValue:TriggerInput("Active", false) end end
		PB.ACFEach(t, "Turrets", function(turret) turret:TriggerInput("Active", false) end)
		pcall(self.Ctrl.ProcessGuns, self.Ctrl, t) -- releases fire timers
	end
	Remove(self)
end

function Unit:Die(why)
	if not self.Alive then return end
	if why == "removed" and CurTime() - self.Spawned < 12 then -- every part vanished in the first seconds: not a fight, a bad dupe on this server
		MsgN(string.format("[PB-stall] DESPAWN %s why=removed_early age=%.1f s (parts vanished right after spawn; counted against its drive, not bought again after two)",
			tostring(self.Entry.Name), CurTime() - self.Spawned))
		PB.Vehicles.DriveReport(self.Entry, 0, "early:" .. self.Id)
		if IsValid(self.Base) and self.Base.SetPoints then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
	end
	self.DeathWhy = why or "?"
	-- One line per death so a "random" one can be told apart in console.log: a removal long after the last hit is not combat.
	local now = CurTime()
	MsgN(string.format("[PB-death] unit %d %s why=%s age=%.0f s last_hit=%s fake=%s home=%s", self.Id, tostring(self.Entry and self.Entry.Name),
		self.DeathWhy, now - self.Spawned, self.LastHit > 0 and string.format("%.0f s ago", now - self.LastHit) or "never", tostring(self.Fake == true), tostring(self.AtHome == true)))
	Units.DeathWhy = Units.DeathWhy or {} -- deaths by cause since load, uncapped (the live report's Counters.Deaths)
	Units.DeathWhy[self.DeathWhy] = (Units.DeathWhy[self.DeathWhy] or 0) + 1
	self:Shutdown()
	local killer = self.LastAttacker
	if IsValid(self.Base) and self.Base.PBState then self.Base.PBState.Stats.Lost = self.Base.PBState.Stats.Lost + 1 end
	if killer and IsValid(killer.Base) and killer.Base.PBState then killer.Base.PBState.Stats.Kills = killer.Base.PBState.Stats.Kills + 1 end
	if killer then killer.Kills = (killer.Kills or 0) + 1 end
	hook.Run("PB_UnitDied", self, killer)

	if self.Inserted then return PB.Insert.Release(self, "destroyed") end -- a player's own vehicle: never removed by PB
	local entList = self.Ents
	local wreck = PB.CV.WreckTime:GetFloat()
	timer.Simple(wreck, function() PB.Vehicles.RemoveEnts(entList) end)
end

function Unit:Despawn(delay)
	if self.Inserted then return PB.Insert.Release(self, "the AI let it go") end -- a player's own vehicle: never removed by PB
	if self.Alive then self:Shutdown() end
	local entList = self.Ents
	if (delay or 0) <= 0 then PB.Vehicles.RemoveEnts(entList) else timer.Simple(delay, function() PB.Vehicles.RemoveEnts(entList) end) end
end

function Unit:Recycle()
	if self.Inserted then return PB.Insert.Release(self, "it got stuck") end -- no refund, nothing removed
	if IsValid(self.Base) then
		self.Base:SetPoints(self.Base:GetPoints() + self.Price * 0.6 * math_Clamp(self.Health, 0, 1))
	end
	hook.Run("PB_UnitRecycled", self)
	self:Despawn(0)
end

-- Dormancy ---------------------------------------------------------------------------------------
-- A parked vehicle with nothing to do should weigh nothing. After SLEEP_AFTER calm seconds (holding or without an
-- order, no target, no threat or hit for SLEEP_CALM s, not moving, upright, dry) it goes dormant: its physical parts are
-- frozen (VPhysics stops simulating them), its engines and turrets are switched off (no ACF engine think, idle sound or
-- turret slew), and PB skips its aim, fire and drive lanes (no AIO controller calls). It only looks around once every
-- SLEEP_SENSE s (Unit:Sense: the same targets it would engage awake). Anything that needs it wakes it at once: a new
-- order, a target, damage to any part, a threat, being moved. pb_unit_sleep 0 keeps every vehicle awake.
Units.Sleeps, Units.Wakes = Units.Sleeps or 0, Units.Wakes or {}

function Unit:CanSleep(now)
	if not PB.CV.UnitSleep:GetBool() or self.TestUntil or self.Target or self.WantsMove or self.Moving then return false end
	local o = self.Order
	if o and (o.Type == "retreat" or not (self.InHold or self.Arrived)) then return false end
	if now - (self.ThreatTime or -99) < SLEEP_CALM or now - (self.LastHit or -99) < SLEEP_CALM then return false end
	if now < self.RecoverUntil or now < self.HaltUntil or now < self.YieldUntil or now < (self.PeekUntil or 0) then return false end
	if self.FlipTime > 0 then return false end
	return self.Baseplate:WaterLevel() == 0
end

function Unit:Unfreeze()
	for _, e in ipairs(self.Frozen or {}) do
		local phys = IsValid(e) and e:GetPhysicsObject()
		if phys and IsValid(phys) then phys:EnableMotion(true) phys:Wake() end
	end
	self.Frozen = nil
end

function Unit:Sleep(now)
	-- Brakes on and every input released before the controller stops being driven.
	self:ReleaseAll()
	self:Act("Brake", true)
	self.CmdThr, self.CmdTurn = 0, 0
	pcall(self.Ctrl.ProcessDrivetrain, self.Ctrl, self.T)
	local frozen = {}
	for _, e in ipairs(self.Ents) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			local phys = e:GetPhysicsObject()
			if IsValid(phys) and phys:IsMotionEnabled() then phys:EnableMotion(false) frozen[#frozen + 1] = e end
		end
	end
	self.Frozen = frozen
	local t = self.T
	for engineValue in pairs(t.Engines or {}) do if IsValid(engineValue) then engineValue:TriggerInput("Active", false) end end
	self:SetTurrets(false)
	pcall(self.Ctrl.ProcessGuns, self.Ctrl, t) -- releases fire timers
	self.Dormant, self.SleptAt, self.SleepPos, self.CalmSince = true, now, self.Pos, nil
	self.Moving, self.WantsMove = false, false
	Units.Sleeps = Units.Sleeps + 1
end

function Unit:WakeUp(why)
	if not self.Dormant then return end
	self.Dormant = false
	if self.Ghost then self.Ghost = false self:Settle() end
	self:Unfreeze()
	local now = CurTime()
	local t = self.T
	if IsValid(self.Ctrl) and t then
		for engineValue in pairs(t.Engines or {}) do if IsValid(engineValue) then engineValue:TriggerInput("Active", true) end end
		self:SetTurrets(true)
	end
	self.RestAt = nil
	if self.Reach then self.Reach:Hold(now - (self.SleptAt or now)) end -- asleep is not failing to get somewhere
	self.ProgPos, self.ProgT = self.Pos, now -- nor a stall
	self.NextSlow, self.NextFast, self.NextDrive = now, now, now
	self.SleptTotal = (self.SleptTotal or 0) + (now - (self.SleptAt or now))
	Units.Wakes[why] = (Units.Wakes[why] or 0) + 1
end

--- The dormant unit's whole think (every SLEEP_SENSE s): still alive, still where it was parked, anything to fight.
function Unit:DormantSlow(now)
	local bp, c = self.Baseplate, self.Ctrl
	if not IsValid(c) or not IsValid(bp) then return self:Die("removed") end
	local con = c:CFW_GetContraption()
	if con and con.ACF_AllCrewKilled then return self:Die("crew") end
	if not PB.CV.UnitSleep:GetBool() then return self:WakeUp("off") end
	self.Pos = bp:GetPos()
	if self.Pos:DistToSqr(self.SleepPos) > 2500 then return self:WakeUp("moved") end -- picked up, pushed, physgunned
	if self.Ghost and (not PB.CV.GhostTravel:GetBool() or Units.NearestHuman2(self.Pos) < GHOST_NEAR2) then return self:WakeUp("near") end
	self:Sense(now)
	if self.Target then return self:WakeUp("target") end
	if now - (self.ThreatTime or -99) < SLEEP_CALM then return self:WakeUp("threat") end
end

-- Ghost travel -------------------------------------------------------------------------------------
-- Most of a war's driving happens where nobody is. A vehicle on a real route (lanes or the nav graph, not a straight
-- guess) with no target, no threat for SLEEP_CALM s and no human within GHOST_FAR goes dormant (frozen, engines and
-- turrets off) and is carried along its route at GHOST_SPEED, GHOST_DT at a time: its free parts are moved and turned
-- together (parented parts follow), held at its own ride height over the ground below. It turns real (Unit:Settle, then
-- Unit:WakeUp) the moment a human comes within GHOST_NEAR, it sees a target, it is hit, it is given a new order or it
-- arrives. Settle puts it on clear, dry ground first: where it is, else the nearest route waypoint that is clear.
-- pb_ghost_travel 1 turns it on.

local GTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local GOut = GTr.output
local GPos, GFrom, GTo = Vector(), Vector(), Vector()

--- Squared distance to the nearest living human (math.huge with none).
--- Drive lane interval for this vehicle now (the drive level of detail above).
function Units.DriveDt(u)
	return ((u.DriveFar or u.DriveIdle) and (u.DriveErr or 180) < LOD_ON_COURSE) and DRIVE_DT_FAR or DRIVE_DT
end

--- Fast lane interval for this vehicle now.
function Units.FastDt(u) return u.DriveFar and FAST_DT_FAR or FAST_DT end

--- Is there water at (X, Y) near height Z (the ground there, or Z when the ground is not found)? Point contents 24 u up.
--- Ground: Z already is the ground height (no ground trace).
-- Map water never moves, so answers are kept per 128 u cell and 256 u layer (bounded: the table is dropped at 4096).
local WetP, WetCache, WetN = Vector(), {}, 0
function Units.Wet(x, y, z, ground)
	if PB.Nav and PB.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end -- dry map: free
	local k = (math.floor(x / 128) * 1024 + math.floor(y / 128)) * 64 + math.floor(z / 256)
	local c = WetCache[k]
	if c ~= nil then return c end
	local g = ground and z or Units.GroundAt and Units.GroundAt(x, y, z) or z
	WetP:SetUnpacked(x, y, (g or z) + 24)
	c = bit.band(util.PointContents(WetP) or 0, CONTENTS_WATER) ~= 0
	if WetN >= 4096 then WetCache, WetN = {}, 0 end
	WetCache[k], WetN = c, WetN + 1
	return c
end
function Units.WetReset() WetCache, WetN = {}, 0 end

function Units.NearestHuman2(pos)
	local best = math.huge
	for _, p in ipairs(player.GetHumans()) do
		if p:Alive() then
			local d = p:GetPos():DistToSqr(pos)
			if d < best then best = d end
		end
	end
	return best
end

--- World ground height under (X, Y) near Z, or nil.
local function GroundAt(x, y, z)
	GFrom:SetUnpacked(x, y, z + 300)
	GTo:SetUnpacked(x, y, z - 900)
	GTr.start, GTr.endpos = GFrom, GTo
	util.TraceLine(GTr)
	return GOut.Hit and GOut.HitPos.z or nil
end
Units.GroundAt = GroundAt

function Unit:CanGhost(now)
	if self.Fake or not PB.CV.GhostTravel:GetBool() or not PB.CV.UnitSleep:GetBool() then return false end
	if self.TestUntil or self.Target or not self.WantsMove or not self.Order or self.PathPending then return false end
	local p = self.Path
	if not p or self.PathFallback or self.PathWhy == "direct" or not p[self.PathIdx] then return false end
	if now - (self.ThreatTime or -99) < SLEEP_CALM or now - (self.LastHit or -99) < SLEEP_CALM then return false end
	if now < self.RecoverUntil or self.FlipTime > 0 or self.Baseplate:WaterLevel() > 0 then return false end
	return Units.NearestHuman2(self.Pos) > GHOST_FAR2
end

function Unit:StartGhost(now)
	local ground = GroundAt(self.Pos.x, self.Pos.y, self.Pos.z)
	if not ground then self.CalmSince = nil return end
	self.RideH = math_Clamp(self.Pos.z - ground, 0, 300)
	self:Sleep(now)
	self:CaptureOffsets()
	self.Ghost, self.GhostPlaced, self.GhostT, self.NextGhost = true, false, now, now
	self.WantsMove, self.Why = true, "ghost"
	Units.Ghosts = (Units.Ghosts or 0) + 1
end

--- Every part not riding on a parent moves (physical or not); parented parts follow their parents. Each is kept as an
--- offset in the plate's yaw frame (read once here), so a move writes positions without reading any (dev/docs/MODEL.md G5).
function Unit:CaptureOffsets()
	local bp = self.Baseplate
	local pv, pYaw = bp:GetPos(), bp:GetAngles().y
	local r = math_rad(-pYaw)
	local c, s = math.cos(r), math.sin(r)
	local set = {}
	for _, e in ipairs(self.Ents) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			local ep, ea = e:GetPos(), e:GetAngles()
			local dx, dy = ep.x - pv.x, ep.y - pv.y
			set[#set + 1] = { E = e, X = dx * c - dy * s, Y = dx * s + dy * c, Z = ep.z - pv.z, P = ea.p, Yaw = ea.y - pYaw, R = ea.r }
		end
	end
	self.GhostSet, self.GhostYaw = set, pYaw
end

local GAng -- one Angle reused for every ghost write (created on first use)
--- Moves the whole vehicle: plate to (X, Y, Z), turned DYaw degrees about the world vertical through the plate. Parts
--- are placed from their stored offsets (no reads); angles are only written when the heading changed.
function Unit:GhostMove(x, y, z, dYaw)
	local yaw = (self.GhostYaw or 0) + dYaw
	self.GhostYaw = yaw
	local r = math_rad(yaw)
	local c, s = math.cos(r), math.sin(r)
	for _, p in ipairs(self.GhostSet or {}) do
		local e = p.E
		if IsValid(e) then
			GPos:SetUnpacked(x + p.X * c - p.Y * s, y + p.X * s + p.Y * c, z + p.Z)
			e:SetPos(GPos)
			if dYaw ~= 0 then
				GAng = GAng or _G.Angle()
				GAng.p, GAng.y, GAng.r = p.P, p.Yaw + yaw, p.R
				e:SetAngles(GAng)
			end
		end
	end
	self.Pos = Vector(x, y, z) -- a new Vector: other fields (SpawnPos, ProgPos) may hold the old one
	self.SleepPos = self.Pos
	self.GhostPlaced = true
end

function Unit:GhostStep(now)
	if not IsValid(self.Baseplate) then return end
	local dt = math_min(now - (self.GhostT or now), 1)
	self.GhostT = now
	local p = self.Path
	local wp = p and p[self.PathIdx]
	if not wp then return self:GhostArrive() end
	local pos, step = self.Pos, GHOST_SPEED * dt
	local dx, dy = wp.x - pos.x, wp.y - pos.y
	local dist = math_sqrt(dx * dx + dy * dy)
	local nxValue, ny
	if dist <= step then
		nxValue, ny = wp.x, wp.y
		self.PathIdx = self.PathIdx + 1
	else
		nxValue, ny = pos.x + dx / dist * step, pos.y + dy / dist * step
	end
	-- Turn toward the travel direction at a tank's pace (heading = the plate's yaw, as Unit:Drive steers it).
	local heading = self.GhostYaw or self.Baseplate:GetForward():Angle().y
	local turn = GHOST_TURN * dt
	local dYaw = dist > 1 and math_Clamp(math_NormalizeAngle(math.deg(math.atan2(dy, dx)) - heading), -turn, turn) or 0
	local ground = GroundAt(nxValue, ny, pos.z)
	self:GhostMove(nxValue, ny, ground and ground + self.RideH or pos.z, dYaw)
	self.GhostDist = (self.GhostDist or 0) + math_min(dist, step)
	if not p[self.PathIdx] then return self:GhostArrive() end
end

--- End of the route as a ghost: arrive as Unit:Drive would, and turn real (it sleeps again if there is nothing to do).
function Unit:GhostArrive()
	if not self.Arrived then self:ReportRoute(1) end
	self.Arrived = true
	self.InHold = (self.Order and self.Order.Type ~= "retreat") or false
	self.WantsMove = false
	self:WakeUp("arrived")
end

local SettleTr = { mask = MASK_SOLID, output = {} }
local SFrom, STo, SMins, SMaxs, SWet = Vector(), Vector(), Vector(), Vector(), Vector()
--- Is the hull clear with the plate over (X, Y), on dry ground? Returns the ground height when it is.
function Unit:ClearAt(x, y, z)
	local g = GroundAt(x, y, z)
	if not g then return nil end
	SWet:SetUnpacked(x, y, g + 24)
	if util.PointContents and bit.band(util.PointContents(SWet) or 0, CONTENTS_WATER) ~= 0 then return nil end
	local half = math_min(self.HalfW or 80, 200)
	SFrom:SetUnpacked(x, y, g + 24)
	STo:SetUnpacked(x, y, g + 30)
	SMins:SetUnpacked(-half, -half, 0)
	SMaxs:SetUnpacked(half, half, 60)
	SettleTr.start, SettleTr.endpos, SettleTr.mins, SettleTr.maxs = SFrom, STo, SMins, SMaxs
	SettleTr.filter = self.T and self.T.Filter or self.Ents
	util.TraceHull(SettleTr)
	local o = SettleTr.output
	if o.Hit or o.StartSolid then return nil end
	return g
end

--- Puts a ghost back on real ground before it is unfrozen: here, else the last or next route waypoint that is clear.
function Unit:Settle()
	if not self.GhostPlaced or not IsValid(self.Baseplate) then self.GhostSet = nil return end
	self.GhostPlaced = false
	local pos = self.Pos
	local x, y = pos.x, pos.y
	local g = self:ClearAt(x, y, pos.z)
	if not g then
		local p = self.Path or {}
		for _, i in ipairs({ self.PathIdx - 1, self.PathIdx, self.PathIdx - 2, self.PathIdx + 1 }) do
			local w = p[i]
			if w then
				g = self:ClearAt(w.x, w.y, w.z)
				if g then x, y = w.x, w.y break end
			end
		end
	end
	if not g then
		g = GroundAt(x, y, pos.z) or pos.z - (self.RideH or 0)
		Units.SettleBlind = (Units.SettleBlind or 0) + 1
	end
	self:GhostMove(x, y, g + (self.RideH or 0) + 6, 0) -- a few units up: it drops onto its suspension, never into the ground
	self.GhostPlaced, self.GhostSet = false, nil
end

-- Break contact ------------------------------------------------------------------------------------
-- Never stand and die: hit UNSEEN_HITS times within UNSEEN_WINDOW s by something it cannot see (a hidden gun, a peeker
-- behind cover), a vehicle pops smoke and moves RELOCATE_DIST sideways to the threat (out of that gun's lane, a little
-- back) onto clear dry ground, and holds there; the commander's next order replaces it. Not while retreating; at most
-- once per RELOCATE_COOLDOWN s.
Units.Relocations = Units.Relocations or 0
function Unit:BreakContact(now)
	if (self.UnseenHits or 0) < UNSEEN_HITS or now - (self.UnseenLast or -99) > UNSEEN_WINDOW then return false end
	if now < (self.NextRelocate or 0) or (self.Order and self.Order.Type == "retreat") then return false end
	if self.Target and self.Target.Visible then return false end
	self.UnseenHits = 0
	if now >= self.NextSmoke then self.SmokeUntil, self.NextSmoke = now + 0.4, now + 30 end
	local dir = self.ThreatDir
	if not dir then local a = math_random() * 6.2832 dir = Vector(math.cos(a), math.sin(a), 0) end
	if self:Sidestep(dir.x, dir.y, now) then
		if PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 3) end -- "displacing"
		return true
	end
	return false
end

--- Moves RELOCATE_DIST sideways to the flat direction (Dx, Dy) (a little back from it) onto clear dry ground, either
--- side, as a "relocated" order the commander's next order replaces. At most once per RELOCATE_COOLDOWN s.
function Unit:Sidestep(dx, dy, now)
	if now < (self.NextRelocate or 0) then return false end
	self.NextRelocate = now + RELOCATE_COOLDOWN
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

-- Rescue -------------------------------------------------------------------------------------------
-- A vehicle the watchdog gives up on used to be recycled: despawned and a new one pasted (up to ~100 ms of paste,
-- hundreds of entities created and removed). Where no human can see it, one that has driven before is instead carried
-- (the ghost machinery: frozen, moved as one, set down) to the nearest clear, dry waypoint ahead on its route (else just
-- behind), facing along the route, and driven on. At most RESCUE_MAX times per vehicle; then it is recycled as before.
local RESCUE_MAX, RESCUE_MIN2 = 2, 300 * 300
Units.Rescued = Units.Rescued or 0

function Unit:Rescue(now)
	if (self.Rescues or 0) >= RESCUE_MAX or not self.EverMoved or self.FlipTime > 0 then return false end
	local cv = PB.CV.UnseenRescue -- opt-in: a teleport, and distance alone let players watch it happen
	if not (cv and cv:GetBool() and PB.CV.UnitSleep:GetBool() and IsValid(self.Baseplate)) then return false end
	if Units.NearestHuman2(self.Pos) < GHOST_NEAR2 then return false end
	local fd = PB.FakeDrive
	if fd and fd.Seen and fd.Seen(self.Pos) then return false end -- never in anyone's view either
	local p = self.Path
	if not p then return false end
	local spot, ground, idx
	for _, i in ipairs({ self.PathIdx + 1, self.PathIdx + 2, self.PathIdx, self.PathIdx - 1 }) do
		local w = p[i]
		if w and w:DistToSqr(self.Pos) > RESCUE_MIN2 then
			local g = self:ClearAt(w.x, w.y, w.z)
			if g then spot, ground, idx = w, g, i break end
		end
	end
	if not spot then return false end
	local here = GroundAt(self.Pos.x, self.Pos.y, self.Pos.z)
	self.RideH = here and math_Clamp(self.Pos.z - here, 0, 300) or self.RideH or 30
	self:Sleep(now)
	self:CaptureOffsets()
	local nextOne = p[idx + 1] or self.Order and self.Order.Pos
	local dYaw = 0
	if nextOne then dYaw = math_NormalizeAngle(math.deg(math.atan2(nextOne.y - spot.y, nextOne.x - spot.x)) - (self.GhostYaw or 0)) end
	self:GhostMove(spot.x, spot.y, ground + self.RideH + 6, dYaw)
	self.GhostPlaced, self.GhostSet = false, nil -- placed on clear ground already: no settle needed
	self.PathIdx = idx
	self:WakeUp("rescue")
	self.Rescues = (self.Rescues or 0) + 1
	self.StuckTime, self.StuckCount, self.StuckAnchor = 0, 0, nil
	self.GoalBest = nil
	Units.Rescued = Units.Rescued + 1
	return true
end

-- Round-robin pump --------------------------------------------------------------------------------

local Cursor = 1

local function Pump(u, now) -- a named function: a closure per unit per tick was steady garbage (task perf)
	if not u.Activated then
		if now >= u.ActivateAt then local done = PB.Sched.Span("unit.activate") u:Activate(now) done() end -- rare: one span per unit life
		return
	end
	if u.Dormant then -- parked: one cheap look around a second, nothing else (Unit:DormantSlow); a ghost also travels
		if u.Ghost and now >= (u.NextGhost or 0) then
			u.NextGhost = now + GHOST_DT
			u:GhostStep(now)
		end
		if u.Dormant and now >= u.NextSlow then
			u.NextSlow = now + SLEEP_SENSE
			u:DormantSlow(now)
		end
		return
	end
	local w = Units.Worst
	if now >= u.NextSlow then
		u.NextSlow = now + SLOW_DT
		local t0 = SysTime()
		u:Slow(now)
		local ms = (SysTime() - t0) * 1000
		if ms > w.Slow then w.Slow, w.SlowWho = ms, u.Entry and u.Entry.Name or "?" end
		if not u.Alive then return end
	end
	if now >= u.NextFast then
		u.NextFast = now + Units.FastDt(u)
		local t0 = SysTime()
		u:Fast(now)
		local ms = (SysTime() - t0) * 1000
		if ms > w.Fast then w.Fast, w.FastWho = ms, u.Entry and u.Entry.Name or "?" end
		if not u.Alive then return end
	end
	if now >= (u.NextDrive or 0) then
		u.NextDrive = now + Units.DriveDt(u)
		u:DriveStep(now)
	end
end
-- Worst single Slow/Fast step this map, with the vehicle that paid it (read by the probe; no per-call allocation).
Units.Worst = Units.Worst or {}
for _, K in ipairs({ "Slow", "Fast", "Aim", "Fire", "Drive" }) do
	Units.Worst[K] = Units.Worst[K] or 0
	Units.Worst[K .. "Who"] = Units.Worst[K .. "Who"] or ""
end

PB.Sched.UnitPump = function(now)
	local items = Units.List
	local n = #items
	if n == 0 then return end

	local processed = 0
	for _ = 1, n do
		if Cursor > #items then Cursor = 1 end
		local u = items[Cursor]
		Cursor = Cursor + 1
		if u then
			local ok, err = pcall(Pump, u, now)
			if not ok then
				-- Errors in a window, not a lifetime: one that keeps failing dies, one hit by a rare outside error lives on.
				if now - (u.ErrorsSince or now) > 30 then u.Errors, u.ErrorsSince = 0, nil end
				u.ErrorsSince = u.ErrorsSince or now
				u.Errors = u.Errors + 1
				ErrorNoHaltWithStack("[PB] unit " .. u.Id .. ": " .. tostring(err) .. "\n")
				if u.Errors >= 5 then u:Die("errors") end
			end
		end
		processed = processed + 1
		if processed >= 1 and not PB.Sched.HasBudget() then break end
	end
end

concommand.Add("pb_clear_units", function(ply)
	if not PB.Allowed(ply, "destructive") then return end
	for i = #Units.List, 1, -1 do Units.List[i]:Despawn(0) end
end, nil, "Remove every live PB vehicle (admins).")

-- Render trim: many dupes draw both their physical props and a visual mesh (prop2mesh) over them, so each vehicle is
-- drawn twice. On a vehicle that has a visual mesh, PB stops drawing the parts ACF's autotester says should be invisible
-- (physical props; parented armour props). NoDraw, not ACF's alpha 0: an alpha-0 prop still goes through the
-- translucent pass. Owner render A/B (gm_guadalcanal): hiding PB vehicles took the client from 6.9 to 22.7 FPS.
-- Opt-in (pb_render_trim): every part PB hid comes back when the setting is switched off.
local TRIM_CLASSES = { prop_physics = true, primitive_shape = true, primitive_ladder = true, primitive_rail_slider = true, primitive_staircase = true }
function Units.Trim(u)
	if not (PB.CV.RenderTrim:GetBool() and u.Alive and IsValid(u.Baseplate)) then return 0 end
	local hasMesh = false
	for _, e in ipairs(u.Ents or {}) do if IsValid(e) and e:GetClass() == "sent_prop2mesh" then hasMesh = true break end end
	u.Trimmed = 0
	if not hasMesh then return 0 end
	local n = 0
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e ~= u.Baseplate and TRIM_CLASSES[e:GetClass()] and not e:GetNoDraw() then
			e.PB_Trimmed = true
			e:SetNoDraw(true)
			e:DrawShadow(false)
			n = n + 1
		end
	end
	u.Trimmed = n
	Units.TrimmedParts = (Units.TrimmedParts or 0) + n
	return n
end

--- Draws again every part Units.Trim hid on U.
function Units.Untrim(u)
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e.PB_Trimmed then
			e.PB_Trimmed = nil
			e:SetNoDraw(false)
			e:DrawShadow(true)
		end
	end
	u.Trimmed = nil
end
hook.Add("PB_UnitReady", "PB_RenderTrim", function(u) timer.Simple(1, function() Units.Trim(u) end) end)

-- Distance detail: past LOD_FAR from every human, a PB vehicle stops drawing its small detail parts (bounding radius
-- under LOD_SMALL: bolts, hatches, track bits); its body and visual mesh stay, so it is still seen and fought at any
-- range. Checked once a second per vehicle; parts come back when a player gets close. Opt-in (pb_detail_lod): it hides
-- track links, so treads vanish at range; switching it off draws them again.
local DETAIL_FAR2, LOD_NEAR2, LOD_SMALL = 4000 * 4000, 3500 * 3500, 25
local function Detail(u, show)
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e ~= u.Baseplate and e:GetClass() ~= "sent_prop2mesh" then
			if show then
				if e.PB_LodHidden then e.PB_LodHidden = nil e:SetNoDraw(false) end
			elseif not e:GetNoDraw() and e:BoundingRadius() < LOD_SMALL then
				e.PB_LodHidden = true
				e:SetNoDraw(true)
			end
		end
	end
	u.LodFar = not show
end
--- One pass of both visual hooks over every live vehicle, applying the current settings (Humans: the human players).
function Units.LodStep(humans)
	local detail, trim = PB.CV.DetailLod:GetBool(), PB.CV.RenderTrim:GetBool()
	for _, u in ipairs(Units.List) do
		if u.Alive and u.Pos then
			if not trim and u.Trimmed then Units.Untrim(u)
			elseif trim and u.Trimmed == nil and u.Activated then Units.Trim(u) end
			if not detail then
				if u.LodFar then Detail(u, true) end
			else
				local near = math.huge
				for _, p in ipairs(humans) do near = math.min(near, p:GetPos():DistToSqr(u.Pos)) end
				if not u.LodFar and near > DETAIL_FAR2 then Detail(u, false)
				elseif u.LodFar and near < LOD_NEAR2 then Detail(u, true) end
			end
		end
	end
end
timer.Create("PB_UnitLod", 1, 0, function()
	local humans = player.GetHumans()
	if #humans > 0 then Units.LodStep(humans) end
end)
