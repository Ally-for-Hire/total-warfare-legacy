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
Units.List = Units.List or {}
Units.NextId = Units.NextId or 0
-- Route choice learns per (goal area, vehicle size): which cost mode (see PB.Nav.Modes) reached the goal without a stuck event.
Units.Route = Units.Route or PB.Adapt.New({ Name = "route" })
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
local CHOKE_PRIOR, CHOKE_R, CHOKE_W = 1, 330, 12
function Units.ChokeCtx(Footprint) return "c:" .. math.floor((Footprint or 150) / 60) end
function Units.ChokeKey(Pos) return math.floor(Pos.x / 256) .. "," .. math.floor(Pos.y / 256) end

--- Calls Fn(centre Vector, badness 0..1) for every bad cell of the width class (at most 48, the worst first is not needed:
--- unlearned cells are not stored at all).
local function EachChoke(Footprint, Fn)
	local C = Units.Choke.Stats[Units.ChokeCtx(Footprint)]
	if not C then return end
	local N = 0
	for Key, E in pairs(C) do
		local Bad = 1 - (E.Win + 2 * CHOKE_PRIOR) / (E.Win + E.Lose + 2)
		local X, Y = string.match(Key, "^(-?%d+),(-?%d+)$")
		if Bad > 0.2 and X then
			N = N + 1
			if N > 48 then return end
			Fn(Vector(tonumber(X) * 256 + 128, tonumber(Y) * 256 + 128, 0), Bad)
		end
	end
end

--- Appends {pos, radiusSqr, weight} A* avoidances (flat: nodes are matched on x/y only, see Units.ChokeFlat) for a hull.
function Units.ChokeAvoid(Footprint, Avoid)
	EachChoke(Footprint, function(Pos, Bad)
		if #Avoid < 40 then Avoid[#Avoid + 1] = { Pos, CHOKE_R * CHOKE_R, Bad * CHOKE_W, true } end
	end)
end

--- Spawn-spot penalty (0..): bad cells within 350 u of the 700 u leg a vehicle drives first, so the roster leaves the yard
--- by a way that has not wedged this width before.
function Units.ChokePenalty(Footprint, From, Yaw)
	local Dir, Pen = Angle(0, Yaw, 0):Forward(), 0
	EachChoke(Footprint, function(Pos, Bad)
		local D = Pos - From
		D.z = 0
		local T = math.Clamp(D:Dot(Dir), 0, 700)
		if (D - Dir * T):LengthSqr() < 350 * 350 then Pen = Pen + Bad end
	end)
	return Pen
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
local DRIVE_DT_FAR, LOD_FAR2, LOD_ON_COURSE = 1 / 5, 8000 * 8000, 12
-- The fast lane (turret rest, fire, guidance, gear shifts) of such a far, calm vehicle steps at FAST_DT_FAR: Sense runs in
-- the slow step and clears DriveFar the moment a target appears, so no reaction waits on it.
local FAST_DT_FAR = 0.4
local STEER_LEAD = 0.3   -- s of turning momentum to anticipate (yaw rate * lead is where the nose ends up)
-- Inputs hold for a minimum time before they may change: flipping every tick made hulls twitch, wheeled ones worst.
local TURN_HOLD, TURN_HOLD_WHEELS, THROTTLE_HOLD = 0.3, 0.5, 0.25
local TIGHT_FOR = 4      -- s after a block or stuck event in which the unit drives in precision mode
local UP = Vector(0, 0, 1)
local KMH = 0.09144 -- u/s -> km/h (matches the AIO's own conversion)

function Units.All() return Units.List end
function Units.Count() return #Units.List end

function Units.ForBase(Base)
	local Out = {}
	for _, U in ipairs(Units.List) do if U.Base == Base and U.Alive then Out[#Out + 1] = U end end
	return Out
end

local function Remove(U)
	for I = #Units.List, 1, -1 do
		if Units.List[I] == U then table.remove(Units.List, I) end
	end
	-- Entity-keyed caches are weak, but a removed entity's Lua object outlives it while anything refers to it: clear them
	if U.Ctrl and PB.Chips and PB.Chips.ByCtrl then PB.Chips.ByCtrl[U.Ctrl] = nil end
end

-- Creation & activation --------------------------------------------------------------------------

function Units.Create(Base, Entry, Ents, Controllers)
	Units.NextId = Units.NextId + 1
	local Diff = PB.Difficulty[math_Clamp(Base:GetDifficulty(), 1, 4)]
	local U = setmetatable({
		Id = Units.NextId, Base = Base, Entry = Entry, Ents = Ents, Controllers = Controllers,
		Alive = true, Activated = false, Spawned = CurTime(), ActivateAt = CurTime() + 1.2,
		Role = PB.Vehicles.Role(Entry), Traits = PB.TypeTraits(PB.Vehicles.Role(Entry)), Power = PB.Vehicles.Power(Entry), Price = PB.Vehicles.Price(Entry),
		Diff = Diff, NextFast = 0, NextSlow = 0, Health = 1, Errors = 0,
		Path = nil, PathIdx = 1, Order = nil, PWM = 0, Turning = false,
		StuckTime = 0, StuckCount = 0, StuckTotal = 0, YieldTotal = 0, Why = "spawn", RouteTried = {}, RecoverUntil = 0, AvoidUntil = 0, AvoidBias = 0, YieldUntil = 0,
		AimOffset = Vector(), AimOffsetTarget = Vector(), NextAimRoll = 0, NextLase = 0, NextMissile = 0,
		SmokeUntil = 0, NextSmoke = 0, HaltUntil = 0, FlipTime = 0, LastHit = 0, KeyParts = {},
	}, Unit)

	for _, Ent in ipairs(Ents) do Ent.PB_Unit = U end
	Units.List[#Units.List + 1] = U
	return U
end

--- Overlap guard (docs/HANG.md): the spawn spot is hull-checked once when the paste starts, but the incremental paste takes
--- many ticks and a wedged or reversing unit can move into the frozen new vehicle meanwhile. Unfreezing a contraption
--- inside another one gave VPhysics hundreds of deeply interpenetrating convex pairs and stalled the server for good
--- (gm_bigcity_improved, 600 s runs). Returns the intruding unit when at least SPAWN_INTRUDE_PARTS of its parts lie
--- inside this vehicle's bounding box (inset, so a neighbour merely touching it does not count).
local SPAWN_INTRUDE_PARTS, SPAWN_INSET, SPAWN_BLOCK_MAX = 3, 12, 20
-- Drive self-test length per stage, and the gap between two vehicles of one base being unfrozen (they leave in file).
local DRIVE_TEST, RELEASE_GAP = 3, 3
Units.LastRelease = Units.LastRelease or setmetatable({}, { __mode = "k" })
function Unit:SpawnIntruder()
	local Own, X0, Y0, Z0, X1, Y1, Z1 = {}, math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
	for _, E in ipairs(self.Ents) do
		if IsValid(E) then
			Own[E] = true
			local A, B = E:WorldSpaceAABB()
			X0, Y0, Z0 = math_min(X0, A.x), math_min(Y0, A.y), math_min(Z0, A.z)
			X1, Y1, Z1 = math_max(X1, B.x), math_max(Y1, B.y), math_max(Z1, B.z)
		end
	end
	if X1 - X0 <= SPAWN_INSET * 2 or Y1 - Y0 <= SPAWN_INSET * 2 or Z1 - Z0 <= SPAWN_INSET * 2 then return nil end
	local Hits = {}
	for _, E in ipairs(ents.FindInBox(Vector(X0 + SPAWN_INSET, Y0 + SPAWN_INSET, Z0 + SPAWN_INSET), Vector(X1 - SPAWN_INSET, Y1 - SPAWN_INSET, Z1 - SPAWN_INSET))) do
		local O = not Own[E] and E.PB_Unit
		if O and O ~= self then
			local N = (Hits[O] or 0) + 1
			if N >= SPAWN_INTRUDE_PARTS then return O end
			Hits[O] = N
		end
	end
	return nil
end

function Unit:Activate(Now)
	Now = Now or CurTime()
	local Last = Units.LastRelease[self.Base]
	if Last and Now - Last < RELEASE_GAP then self.ActivateAt = Last + RELEASE_GAP return end
	-- Never unfreeze into another vehicle: wait (frozen parts are static to the solver) and give up with a refund.
	local Intruder = self:SpawnIntruder()
	if Intruder then
		self.SpawnBlockedSince = self.SpawnBlockedSince or Now
		self.Why = "spawn_blocked"
		if Now - self.SpawnBlockedSince >= SPAWN_BLOCK_MAX then
			MsgN(string.format("[PB-stall] DESPAWN unit %d %s why=spawn_blocked by unit %s for %d s (refunded, never unfrozen)",
				self.Id or 0, self.Entry and self.Entry.Name or "?", tostring(Intruder.Id), SPAWN_BLOCK_MAX))
			if IsValid(self.Base) and self.Base.SetPoints then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
			return self:Despawn(0)
		end
		self.ActivateAt = Now + 1
		return
	end
	self.SpawnBlockedSince = nil
	-- Pick the controller that is actually wired to a baseplate.
	local Ctrl
	for _, C in ipairs(self.Controllers) do
		if IsValid(C) and IsValid(PB.ACFLink(C, "Baseplate")) then Ctrl = C break end
	end
	if not Ctrl then
		if CurTime() - self.Spawned > 2 and not self.Relinked then -- a link ACF lost or refused: drive it from the dupe's own baseplate
			self.Relinked = true
			local Plate
			for _, E in ipairs(self.Ents) do if IsValid(E) and E:GetClass() == "acf_baseplate" then Plate = E break end end
			for _, C in ipairs(self.Controllers) do
				if IsValid(C) and IsValid(Plate) and C.Link then
					local Ok, Linked, Why = pcall(C.Link, C, Plate)
					MsgN(string.format("[PB-stall] RELINK %s controller to its baseplate: %s", self.Entry.Name or "?", Ok and tostring(Linked) .. " " .. tostring(Why) or "error " .. tostring(Linked)))
				end
			end
			if not IsValid(Plate) then MsgN("[PB-stall] RELINK " .. tostring(self.Entry.Name) .. ": the dupe has no valid baseplate (" .. #self.Ents .. " parts)") end
		end
		if CurTime() - self.Spawned > 4 then
			self.Entry.Error = "AIO controller has no baseplate linked"
			MsgN("[PB-stall] DESPAWN " .. tostring(self.Entry.Name) .. " why=no_baseplate (AIO controller has none linked, even after a relink)")
			return self:Despawn(0)
		end
		return
	end

	self.Ctrl = Ctrl
	local CtrlPlate = PB.ACFLink(Ctrl, "Baseplate")
	if IsValid(CtrlPlate) then -- who removes a vehicle in its first seconds? (the didikrup LT2 loses all its parts at ~4.5 s)
		local U = self
		CtrlPlate:CallOnRemove("PB_EarlyRemove", function()
			if U.Alive and CurTime() - U.Spawned < 12 and not U.RemovalLogged then
				U.RemovalLogged = true
				local Where = string.gsub(debug.traceback("", 2), "[\r\n]+%s*", " < ")
				MsgN("[PB-stall] baseplate of " .. tostring(U.Entry.Name) .. " removed " .. math.floor((CurTime() - U.Spawned) * 10) / 10 .. " s after spawn by " .. Where:sub(1, 400))
			end
		end)
	end
	local T = Ctrl:GetTable()
	self.T = T
	self.Baseplate = PB.ACFLink(T, "Baseplate")

	-- We are the driver: make sure the AIO is allowed to drive, aim and shoot.
	Ctrl:SetDisableMobility(false)
	Ctrl:SetDisableFiring(false)
	Ctrl:SetDisableAIOCam(false)

	for _, Ent in ipairs(self.Ents) do
		if IsValid(Ent) and not IsValid(Ent:GetParent()) then
			local Phys = Ent:GetPhysicsObject()
			if IsValid(Phys) then Phys:EnableMotion(true) Phys:Wake() end
		end
	end

	T.KeyStates, T.ActionStates = {}, {}
	self.Actions = T.ActionStates
	T.Active, T.TurretLocked = true, false
	T.CamParent, T.CamOffset = Ctrl, vector_origin
	Ctrl:AnalyzeCams()

	PB.ACFEach(T, "Turrets", function(Turret) Turret:TriggerInput("Active", true) end)
	self.TurretsOn = true
	for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", true) end end
	local GB = PB.ACFLink(T, "Gearbox") if IsValid(GB) then GB:TriggerInput("Gear", 1) end
	for Gb in pairs(T.GearboxEnds or {}) do if IsValid(Gb) then Gb:TriggerInput("Gear", 1) end end
	for Gb in pairs(T.GearboxIntermediates or {}) do if IsValid(Gb) then Gb:TriggerInput("Gear", 1) end end

	self.CanNeutral = T.CanNeutral and not (T.CanSteer or Ctrl:GetForceCarSteering())
	self.UsesFCS = IsValid(PB.ACFLink(T, "TurretComputer")) or Ctrl:GetEnableFCS()
	self.Footprint = (PB.Vehicles.Cache[self.Entry.ID] or {}).Footprint or 150
	self.HalfW = (PB.Vehicles.Cache[self.Entry.ID] or {}).HalfW or self.Footprint * 0.55
	self.Amphibious = (PB.Vehicles.Cache[self.Entry.ID] or {}).Amphibious or false
	self.Brain = PB.Brain.New("veh:" .. tostring(self.Entry.ID or self.Entry.Name), Units.MOVE_TOOLS) -- shared by every vehicle of this type
	self:RefreshWeapons()
	self:RefreshParts()

	local Mass = 0
	for _, Ent in ipairs(self.Ents) do
		local Phys = IsValid(Ent) and Ent:GetPhysicsObject()
		if Phys and IsValid(Phys) then Mass = Mass + Phys:GetMass() end
	end
	self.InitialMass = math_max(Mass, 1)
	self.LastHealth = 1

	local P = self.Entry.Profile
	if not P or (P.When or 0) < os.time() - 86400 * 7 then
		PB.Vehicles.Profile(self.Entry, Ctrl)
		self.Role, self.Power, self.Price = PB.Vehicles.Role(self.Entry), PB.Vehicles.Power(self.Entry), PB.Vehicles.Price(self.Entry)
		self.Traits = PB.TypeTraits(self.Role)
	end

	self.Activated = true
	self.ActivatedAt = CurTime()
	self.Pos = self.Baseplate:GetPos()
	self.SpawnPos = self.Pos
	local Half = math_min(self.Footprint * 0.5, 120) -- waypoint shortcuts are checked for the real hull width
	self.ShortMins, self.ShortMaxs = Vector(-Half, -Half, 0), Vector(Half, Half, 40)
	if IsValid(self.Base) then Units.LastRelease[self.Base] = Now end
	self.TestUntil, self.TestStage, self.TestPos, self.TestYaw = Now + DRIVE_TEST, 0, self.Pos, self.Baseplate:GetAngles().y
	self.Vel = self.Baseplate:GetVelocity()
	hook.Run("PB_UnitReady", self)
end

--- Position and velocity of the plate, read once per tick however many lanes run on it (docs/MODEL.md G4).
function Unit:ReadPose(BP, Now)
	if self.PoseAt == Now then return end
	self.PoseAt = Now
	self.Pos = BP:GetPos()
	self.Vel = BP:GetVelocity()
end

--- Turrets on or off (an off turret is not slewed by ACF).
function Unit:SetTurrets(On)
	self.TurretsOn = On
	if self.T then PB.ACFEach(self.T, "Turrets", function(Turret) Turret:TriggerInput("Active", On) end) end
end

--- One AIO controller call behind a breaker: ACF (or an addon hooked inside it) throwing here backs off only this call
--- (2, 4, 8 ... 30 s) and the vehicle carries on; the error is reported once per call name. Returns the call's success.
Units.AIOFaults = Units.AIOFaults or 0
function Unit:AIO(Name, Now, ...)
	local Off = self.AIOOff
	if Off and Now < (Off[Name] or 0) then return false end
	local C = self.Ctrl
	local Ok, Err = pcall(C[Name], C, ...)
	if Ok then return true end
	Off = Off or {}
	self.AIOOff = Off
	local N = (self.AIOFails or {})[Name] or 0
	self.AIOFails = self.AIOFails or {}
	self.AIOFails[Name] = N + 1
	Off[Name] = Now + math_min(2 ^ (N + 1), 30)
	Units.AIOFaults = Units.AIOFaults + 1
	if N == 0 then MsgN("[PB-outside] unit " .. tostring(self.Id) .. " " .. Name .. " error, backing off: " .. tostring(Err)) end
	return false
end

function Unit:RefreshWeapons()
	local C = self.Ctrl
	self.Gun1, self.Gun2, self.Gun3 = C:GetGun1(), C:GetGun2(), C:GetGun3()
	local G = self.Gun1
	local MV = IsValid(G) and G.BulletData and G.BulletData.MuzzleVel or 0
	self.MuzzleVel = (MV > 0 and MV or 800) * 39.3701
end

--- Weak-spot candidates on this vehicle, for enemies with the Weakspot skill.
function Unit:RefreshParts()
	local Parts = {}
	local Con = self.Ctrl and self.Ctrl:CFW_GetContraption()
	local ByClass = Con and Con.entsbyclass
	if ByClass then
		for _, Class in ipairs({ "acf_ammo", "acf_crew", "acf_engine", "acf_fueltank" }) do
			for Ent in pairs(ByClass[Class] or {}) do
				if IsValid(Ent) then Parts[#Parts + 1] = Ent end
				if #Parts >= 12 then break end
			end
		end
	end
	self.KeyParts = Parts
	self.Contraption = Con
end

-- Actions -----------------------------------------------------------------------------------------

function Unit:Act(Name, State)
	self.Actions[Name] = State and true or false
end

function Unit:ReleaseAll()
	if not self.Actions then return end
	for K in pairs(self.Actions) do self.Actions[K] = false end
end

-- Orders & pathing --------------------------------------------------------------------------------

--- Order = { Type = "capture"|"defend"|"attack"|"retreat"|"hold", Zone = ent|nil, Pos = Vector }
local GIVEUP_MEMORY, GIVEUP_R2 = 90, 800 * 800

--- True when Pos is near a goal this unit already failed to reach (ladder ran out twice) in the last GIVEUP_MEMORY s.
function Unit:GoalBad(Pos, Now)
	for I = #(self.BadGoals or {}), 1, -1 do
		local G = self.BadGoals[I]
		if Now - G.At > GIVEUP_MEMORY then table.remove(self.BadGoals, I)
		elseif Pos and G.Pos:DistToSqr(Pos) < GIVEUP_R2 then return true end
	end
	return false
end

function Unit:SetOrder(Order)
	if self.Dormant then self:WakeUp("order") end
	self.Order = Order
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
	if Order and Order.Pos then self:BeginReach(CurTime()) end
	self:Repath()
end

--- Starts one attempt at reaching the order's goal with a tool drawn from this vehicle's own record (sv_brain.lua).
function Unit:BeginReach(Now)
	local Goal = self.Order and self.Order.Pos
	if not (Goal and self.Brain and self.Pos) then return end
	local Self = self
	local function Left() local D = Self.Pos - Goal D.z = 0 return D:Length() end
	-- The right tool depends on where from and where to: coarse cells (4096 u), falling back to the type's overall record.
	local Outcome = string.format("reach:%d:%d:%d:%d", math.floor(self.Pos.x / 4096), math.floor(self.Pos.y / 4096), math.floor(Goal.x / 4096), math.floor(Goal.y / 4096))
	self.Reach = self.Brain:Begin(Outcome, { Progress = Left, Done = function() return Self.Arrived end, Gain = REACH_GAIN,
		Stall = REACH_STALL, Expected = Left() / REACH_SPEED + 8 }, Now, self.ReachExclude)
	self.RouteKey = self.Reach.Key
end

local function Avoidances(U)
	local Avoid = {}
	for _, Base in ipairs(PB.ActiveBases()) do
		if PB.BasesHostile(Base, U.Base) then
			local R = Base:GetExclusion() * 1.1
			Avoid[#Avoid + 1] = { Base:GetPos(), R * R, 25 }
		else
			-- A friendly base's console is solid and the nav graph does not know it: routes past it wedged hulls side-on
			-- against it (live, gm_construct: first stalls of 9 vehicles 104-135 u from their own base). Steer wide.
			local R = 160 + (U.Footprint or 150) * 0.6
			Avoid[#Avoid + 1] = { Base:GetPos(), R * R, 6, true }
		end
	end
	if U.Diff.Flank and U.Order and U.Order.Type ~= "retreat" then
		-- Flanking: approach enemy-held ground away from where enemy armor was last seen.
		for _, O in ipairs(Units.List) do
			if O.Alive and O.Pos and PB.BasesHostile(O.Base, U.Base) then
				Avoid[#Avoid + 1] = { O.Pos, 1800 * 1800, U.Traits.Flank }
			end
			if #Avoid > 24 then break end
		end
	end
	Units.ChokeAvoid(U.Footprint, Avoid)
	return Avoid
end

Units.Avoidances = Avoidances

--- Route choice: the cost mode is picked per (goal area, vehicle size) by what reached the goal before (PB.Adapt), skipping
--- modes already tried on this order. Wide vehicles ask for corridors at least as wide as their hull.
function Unit:Repath()
	if not self.Order or not self.Pos then return end
	local Goal = self.Order.Pos
	-- A goal in water (an order spot on a shore) becomes the nearest dry nav node for a vehicle that cannot swim (live:
	-- hold orders on gm_construct's lakeshore put tracked SPGs in the water, 24 escapes in 25 min). Holding allows 900 u.
	if not self.Amphibious and Units.Wet(Goal.x, Goal.y, Goal.z) then Goal = Units.DryNear(Goal) or Goal end
	local FP = self.Footprint or 150
	local Ctx = "r:" .. math.floor(FP / 60) .. ":" .. math.floor(Goal.x / 1024) .. ":" .. math.floor(Goal.y / 1024)
	local Opts = {}
	for _, K in ipairs(PB.Nav.Modes) do
		if not self.RouteTried[K] then Opts[#Opts + 1] = { Key = K, Prior = ROUTE_PRIOR[K] or 0.4 } end
	end
	if #Opts == 0 then
		self.RouteTried = {} -- everything failed once: start over, the learned estimates still order them
		for _, K in ipairs(PB.Nav.Modes) do Opts[#Opts + 1] = { Key = K, Prior = ROUTE_PRIOR[K] or 0.4 } end
	end
	local Key = self.Reach and self.Reach.Key or Units.Route:Choose(Ctx, Opts) or "std"
	self.RouteKey, self.RouteCtx, self.RouteReported, self.RouteStuck = Key, Ctx, false, false
	self.PathPending = true
	-- A straight drive must stay dry (sampled every 200 u), unless the vehicle swims; otherwise it is a normal route.
	if Key == "direct" and not self.Amphibious and util.PointContents then
		local From, D = self.Pos, Goal - self.Pos
		local Steps = math_max(1, math.floor(D:Length() / 200))
		for I = 1, Steps do
			local P = From + D * (I / Steps)
			P.z = P.z + 24
			if bit.band(util.PointContents(P) or 0, CONTENTS_WATER) ~= 0 then Key = "std" self.RouteKey = "std" break end
		end
	end
	if Key == "direct" then -- the attempt drives straight at the goal; avoidance and the drive probe cope with obstacles
		self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "direct", { Goal }, false, 1
		return
	end
	local Planner = (Key == "lane" and PB.VNav and PB.VNav.Ready) and PB.VNav.Request or PB.Nav.Request
	Planner(self, self.Pos, Goal, Avoidances(self), function(Path, Why)
		self.PathPending = false
		if not self.Alive then return end
		self.PathWhy = Why
		self.Path = Path or { Goal } -- no graph route: drive straight and let avoidance cope
		self.PathFallback = Path == nil
		self.PathIdx = 1
	end, { Width = FP * 1.1, Mode = MODE_INDEX[Key] or 1, Seed = self.Id + self.StuckTotal, Water = self.Amphibious,
		Need = PB.VNav and PB.VNav.NeedClass and PB.VNav.NeedClass(self.HalfW or FP * 0.55) })
end

--- Tells PB.Adapt how the current route did (0 = failed, 1 = arrived clean). Once per route.
function Unit:ReportRoute(Outcome)
	if self.RouteReported or not self.RouteKey then return end
	self.RouteReported = true
	Units.Route:Report(self.RouteCtx, self.RouteKey, Outcome, "unit:" .. self.Id)
end

--- Spawn-spot learning: 1 = this spot's vehicle got away (travelled), 0 = it stalled. Once per unit.
function Unit:ReportSpot(Outcome)
	if self.SpotDone or not self.SpawnPos then return end
	self.SpotDone = true
	local V = PB.Vehicles
	if V and V.SpotKey and IsValid(self.Base) then V.Spot:Report(V.SpotCtx(self.Base:GetPos()), V.SpotKey(self.SpawnPos), Outcome, "unit:" .. self.Id) end
end

function Unit:Waypoint()
	local P = self.Path
	return P and P[self.PathIdx]
end

-- Targeting ---------------------------------------------------------------------------------------

local TrOut = {}
local TrData = { output = TrOut, mask = MASK_SHOT }

local function TargetHostile(U, Ply)
	return PB.PlayerHostileTo(Ply, U.Base)
end

--- Muzzle position, computed once per tick (aim, line of sight and fire checks all ask; docs/MODEL.md G6). Callers
--- must not modify the returned Vector.
function Unit:Muzzle()
	local Now = CurTime()
	if self.MuzzleAt == Now and self.MuzzlePos then return self.MuzzlePos end
	local G = self.Gun1
	local P = IsValid(G) and G:LocalToWorld(G.Muzzle or vector_origin) or self.Pos + UP * 70
	self.MuzzleAt, self.MuzzlePos = Now, P
	return P
end

--- Line of sight from our muzzle to Point; returns visible, hitEntity.
--- Line of sight from the muzzle to Point; a hit entity counts as seen when TargetCheck(Hit, Arg) says it is the target.
function Unit:CanSee(Point, TargetCheck, Arg)
	TrData.start = self:Muzzle()
	TrData.endpos = Point
	TrData.filter = self.T.Filter
	util_TraceLine(TrData)
	if TrOut.Fraction > 0.97 then return true, nil end
	local Hit = TrOut.Entity
	if IsValid(Hit) and TargetCheck(Hit, Arg) then return true, Hit end
	return false, Hit
end

local function AimPointFor(U, Tgt)
	if Tgt.Unit then
		local O = Tgt.Unit
		if U.Diff.Weakspot and #O.KeyParts > 0 then
			-- Keep a chosen part for a while; switch if it dies.
			local Part = Tgt.Part
			if not IsValid(Part) then
				Part = O.KeyParts[math_random(#O.KeyParts)]
				Tgt.Part = IsValid(Part) and Part or nil
			end
			if IsValid(Part) then return Part:WorldSpaceCenter() end
		end
		return IsValid(O.Baseplate) and O.Baseplate:WorldSpaceCenter() + UP * 30 or O.Pos
	end
	if Tgt.Npc then return IsValid(Tgt.Npc) and Tgt.Npc:WorldSpaceCenter() or vector_origin end
	local P = Tgt.Ply
	local Veh = P:GetVehicle()
	if IsValid(Veh) then return Veh:WorldSpaceCenter() end
	return P:WorldSpaceCenter()
end

-- Sense works on pooled candidate records (no tables or closures per call); a new target gets its own copy.
local SPool, SCands, SN = {}, {}, 0
local function AddCand(Unit, Npc, Ply, D, Power)
	SN = SN + 1
	local C = SPool[SN]
	if not C then C = {} SPool[SN] = C end
	C.Unit, C.Npc, C.Ply, C.D, C.Power, C.Part, C.Visible, C.Point = Unit, Npc, Ply, D, Power, nil, nil, nil
	SCands[SN] = C
end
local function ByD(A, B) return A.D < B.D end
local function IsTarget(Hit, C)
	if C.Unit then return Hit.PB_Unit == C.Unit end
	if C.Npc then return Hit == C.Npc end
	local Veh = C.Ply:GetVehicle()
	return Hit == C.Ply or Hit == Veh
		or (Hit.CFW_GetContraption and IsValid(Veh) and Hit:CFW_GetContraption() == Veh:CFW_GetContraption())
end

local SNear, SPos = {}, Vector()
function Unit:Sense(Now)
	local Range = math_min(PB.CV.EngageRange:GetFloat(), PB.Grid.MaxRange())
	local Range2 = Range * Range
	local MyPos = self.Pos
	for I = SN, 1, -1 do SCands[I] = nil end
	SN = 0

	-- Only what the grid finds near us is examined (docs/MODEL.md G3: a superset of everything in range; the exact
	-- tests below are the same as scanning every vehicle, soldier and player).
	local Grid = PB.Grid
	Grid.Build(Now)
	local Kind, Ref, Aux = Grid.Kind, Grid.Ref, Grid.Aux
	local MyBase = self.Base
	local Safe = PB.CV.SafeZone:GetBool()
	for I = 1, Grid.Near(MyPos.x, MyPos.y, Range, SNear) do
		local Slot = SNear[I]
		local K, R = Kind[Slot], Ref[Slot]
		if K == 1 then
			local O = R
			if O ~= self and O.Alive and O.Activated and O.Pos and PB.BasesHostile(O.Base, MyBase) and not O.InSafe then
				local D = O.Pos:DistToSqr(MyPos)
				if D < Range2 then AddCand(O, nil, nil, D, O.Power) end
			end
		elseif K == 2 then
			local N, Sq = R, Aux[Slot]
			-- Soldiers by their grid position (at most a grid period old; no engine call per soldier). Soldiers inside
			-- their own safe zone are immune: shooting them only wastes ammo.
			if PB.BasesHostile(Sq.Base, MyBase) then
				local Dx, Dy, Dz = Grid.X[Slot] - MyPos.x, Grid.Y[Slot] - MyPos.y, Grid.Z[Slot] - MyPos.z
				local D = Dx * Dx + Dy * Dy + Dz * Dz
				if D < Range2 then
					SPos:SetUnpacked(Grid.X[Slot], Grid.Y[Slot], Grid.Z[Slot])
					if not (Safe and PB.InSafeZone(Sq.Base, SPos)) and IsValid(N) then AddCand(nil, N, nil, D, 0.2) end
				end
			end
		else
			local P = R
			if IsValid(P) and P:Alive() and P:GetMoveType() ~= MOVETYPE_NOCLIP and TargetHostile(self, P) and not PB.InAnySafeZone(P:GetPos()) then
				local D = P:GetPos():DistToSqr(MyPos)
				if D < Range2 then
					local Veh = P:GetVehicle()
					AddCand(nil, nil, P, D, IsValid(Veh) and 1.2 or 0.4)
				end
			end
		end
	end
	local Cands = SCands
	table.sort(Cands, ByD)

	local Cur = self.Target
	local Best, BestScore = nil, 0
	local Pinning = PB.Infantry and PB.Infantry.Pinning
	-- Score = Pre * (visible and 3 or 0.25), where Pre (power over distance, current target, attacker, pinning our
	-- infantry, on our objective) is known before the line-of-sight trace. Candidates are checked in descending Pre and
	-- the search stops once the best score so far reaches 3 * Pre of the next: no later candidate could win even if
	-- visible. Same choice as scoring all of them (ties aside), with fewer traces and aim-point calls.
	local Zone = self.Order and self.Order.Zone
	local ZPos, ZR2
	if Zone and IsValid(Zone) then
		local ZR = Zone:GetRadius() * 1.5
		ZPos, ZR2 = Zone:GetPos(), ZR * ZR
	end
	local NC = math_min(#Cands, 6)
	for I = 1, NC do
		local C = Cands[I]
		local Pre = (0.5 + C.Power) / (1 + math_sqrt(C.D) / 2500)
		if Cur and ((C.Unit and Cur.Unit == C.Unit) or (C.Ply and Cur.Ply == C.Ply) or (C.Npc and Cur.Npc == C.Npc)) then Pre = Pre * 1.4 end
		if self.LastAttacker and (C.Unit == self.LastAttacker) and Now - self.LastHit < 6 then Pre = Pre * 2 end
		if Pinning and Pinning(MyBase, C.Unit or C.Npc or C.Ply, Now) then Pre = Pre * 2 end -- it is fighting our infantry
		if ZPos then
			local TP = C.Unit and C.Unit.Pos or (C.Npc or C.Ply):GetPos()
			if TP:DistToSqr(ZPos) < ZR2 then Pre = Pre * 1.5 end
		end
		C.Pre = Pre
	end
	for I = 2, NC do -- insertion sort of the (at most 6) examined candidates by Pre, highest first
		local C, J = Cands[I], I - 1
		while J >= 1 and Cands[J].Pre < C.Pre do Cands[J + 1] = Cands[J] J = J - 1 end
		Cands[J + 1] = C
	end
	local Traced = 0
	for I = 1, NC do
		local C = Cands[I]
		if BestScore >= C.Pre * 3 then break end
		local Point = AimPointFor(self, C)
		local Vis = self:CanSee(Point, IsTarget, C)
		Traced = Traced + 1
		local Score = C.Pre * (Vis and 3 or 0.25)
		if Score > BestScore then
			Best, BestScore = C, Score
			Best.Visible, Best.Point = Vis, Point
		end
	end
	Units.SenseTraced, Units.SenseCands = (Units.SenseTraced or 0) + Traced, (Units.SenseCands or 0) + NC

	if Best then
		local Same = Cur and ((Best.Unit and Cur.Unit == Best.Unit) or (Best.Ply and Cur.Ply == Best.Ply) or (Best.Npc and Cur.Npc == Best.Npc))
		if Same then
			Cur.Visible, Cur.Point, Cur.D = Best.Visible, Best.Point, Best.D
			if Best.Visible then Cur.LastSeen = Now end
		else
			-- A new target: its own record (the candidate is a pooled one, reused by the next Sense).
			if not Cur and Best.Visible and PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 1) end -- "contact" on our radio
			self.Target = { Unit = Best.Unit, Npc = Best.Npc, Ply = Best.Ply, D = Best.D, Power = Best.Power, Visible = Best.Visible,
				Point = Best.Point, Acquired = Now, LastSeen = Best.Visible and Now or 0 }
		end
	elseif Cur and Now - (Cur.LastSeen or 0) > 5 then
		self.Target = nil
	end

	-- Drop dead / invalid targets.
	local T = self.Target
	if T and ((T.Unit and not T.Unit.Alive) or (T.Ply and (not IsValid(T.Ply) or not T.Ply:Alive()))
		or (T.Npc and (not IsValid(T.Npc) or T.Npc:Health() <= 0))) then self.Target = nil end
	-- A player who stopped being hostile (aggro expired) is no longer a target.
	if self.Target and self.Target.Ply and not TargetHostile(self, self.Target.Ply) then self.Target = nil end
end

-- Ballistics: lead, drop and own-motion compensation (skipped where the AIO's FCS already does it).
function Unit:ComputeAim(Now)
	local Tgt = self.Target
	local Muzzle = self:Muzzle()

	if not Tgt then
		self.AimValid = false
		local Dir = self.ThreatDir
		if Dir and Now - (self.ThreatTime or 0) < 15 then return Muzzle + Dir * 3000 end
		local W = self:WatchPoint(Now)
		if W then return W end
		return self.Pos + self.Baseplate:GetForward() * 3000 + UP * 60
	end

	local Point = Tgt.Point or AimPointFor(self, Tgt)
	if Tgt.Unit then
		Point = (Tgt.Unit.Activated and Tgt.Visible) and AimPointFor(self, Tgt) or Point
	elseif (IsValid(Tgt.Ply) or IsValid(Tgt.Npc)) and Tgt.Visible then
		Point = AimPointFor(self, Tgt)
	end

	local TVel = Tgt.Unit and Tgt.Unit.Vel or (IsValid(Tgt.Npc) and Tgt.Npc:GetVelocity()) or (IsValid(Tgt.Ply) and (IsValid(Tgt.Ply:GetVehicle()) and Tgt.Ply:GetVehicle():GetVelocity() or Tgt.Ply:GetVelocity())) or vector_origin
	local MyVel = self.Vel or vector_origin
	local MV = self.MuzzleVel
	local Lead = self.Diff.Lead

	-- Lead, own-motion and drop in plain numbers (this ran ~15 Vector temporaries a call at 10 Hz per engaged vehicle).
	local Mx, My, Mz = Muzzle.x, Muzzle.y, Muzzle.z
	local Px, Py, Pz = Point.x, Point.y, Point.z
	local Tx, Ty, Tz = TVel.x, TVel.y, TVel.z
	local Vx, Vy, Vz = MyVel.x, MyVel.y, MyVel.z
	local Own = not self.UsesFCS
	local Dx, Dy, Dz = Px - Mx, Py - My, Pz - Mz
	local T = math_sqrt(Dx * Dx + Dy * Dy + Dz * Dz) / MV
	local Qx, Qy, Qz = Px, Py, Pz
	for _ = 1, 2 do
		local K = T * Lead
		Qx, Qy, Qz = Px + Tx * K, Py + Ty * K, Pz + Tz * K
		if Own then Qx, Qy, Qz = Qx - Vx * T, Qy - Vy * T, Qz - Vz * T end
		Dx, Dy, Dz = Qx - Mx, Qy - My, Qz - Mz
		T = math_sqrt(Dx * Dx + Dy * Dy + Dz * Dz) / MV
	end
	if Own then
		local G = ACF and ACF.Gravity and -ACF.Gravity.z or 600
		Qz = Qz + 0.5 * G * T * T * (1 + T * 0.12) -- small drag allowance
	end

	-- Human-like dispersion that shrinks as the crew settles on the target (a uniform draw in the unit cube, as VectorRand).
	local O, OT = self.AimOffset, self.AimOffsetTarget
	if Now >= self.NextAimRoll then
		self.NextAimRoll = Now + 1.2
		local Settle = Now - (Tgt.Acquired or Now)
		local ErrDeg = self.Diff.AimError * (0.35 + 0.65 * math_exp(-Settle / self.Diff.Settle))
		local Ex, Ey, Ez = Qx - Mx, Qy - My, Qz - Mz
		local R = math.tan(math_rad(ErrDeg)) * math_sqrt(Ex * Ex + Ey * Ey + Ez * Ez)
		OT:SetUnpacked((math_random() * 2 - 1) * R, (math_random() * 2 - 1) * R, (math_random() * 2 - 1) * R)
	end
	O:SetUnpacked(O.x + (OT.x - O.x) * 0.25, O.y + (OT.y - O.y) * 0.25, O.z + (OT.z - O.z) * 0.25)

	self.AimValid = Tgt.Visible
	local AP = self.AimPointV
	if not AP then AP = Vector() self.AimPointV = AP end -- one Vector per unit, rewritten each call
	AP:SetUnpacked(Qx + O.x, Qy + O.y, Qz + O.z)
	self.AimPoint = AP
	return AP
end

-- Watching: with no target of its own, a vehicle lays its turret on the nearest enemy vehicle or squad its side saw in
-- the last WATCH_FRESH s within engage range (the general's contact memory, sv_intel.lua), so it faces where the enemy is
-- known to be before it appears. AI contacts only: players are known to generals exactly, and a turret tracking a player
-- through a wall would be a cheat. Refreshed every WATCH_DT s; nil when there is nothing to watch.
local WATCH_FRESH, WATCH_DT = 30, 2
function Unit:WatchPoint(Now)
	if Now < (self.WatchAt or 0) then return self.Watch end
	self.WatchAt = Now + WATCH_DT
	self.Watch = nil
	local Intel = PB.Intel and PB.Intel.For and IsValid(self.Base) and PB.Intel.For(self.Base)
	if not (Intel and Intel.Mem and self.Pos) then return nil end
	local R = PB.CV.EngageRange:GetFloat()
	local Best, BestD = nil, R * R
	local Px, Py = self.Pos.x, self.Pos.y
	for _, E in pairs(Intel.Mem) do
		if not E.Player and Now - (E.Seen or -99) < WATCH_FRESH then
			local Dx, Dy = E.x - Px, E.y - Py
			local D = Dx * Dx + Dy * Dy
			if D < BestD then Best, BestD = E, D end
		end
	end
	if not Best then return nil end
	local W = self.WatchV
	if not W then W = Vector() self.WatchV = W end
	W:SetUnpacked(Best.x, Best.y, (Best.z or self.Pos.z) + 60)
	self.Watch = W
	return W
end

-- Bounding overwatch: advancing on an objective near the enemy with at least one friend on the same objective, a vehicle
-- alternates BOUND_DT s of driving with BOUND_DT s halted, hull to the threat (Unit:Drive's hold branch), and the two
-- halves of a group are out of step (by unit id), so one half covers while the other moves. Near contact only (a
-- target, a threat in the last 10 s, or a watched contact); plain travel is never slowed. Friends counted once a second.
local BOUND_DT, BOUND_NEAR2 = 9, 2500 * 2500
function Unit:Overwatching(Now)
	local O = self.Order
	if not O or O.Type ~= "capture" or self.Arrived or self.InHold or not self.Pos then self.Overwatch = false return false end
	local Contact = (self.Target and self.Target.Visible) or Now - (self.ThreatTime or -99) < 10 or self.Watch ~= nil
	if not Contact then self.Overwatch = false return false end
	if Now >= (self.BoundAt or 0) then
		self.BoundAt = Now + 1
		local Friends = 0
		for _, F in ipairs(Units.List) do
			if F ~= self and F.Alive and F.Pos and F.Base == self.Base and F.Order and F.Order.Zone == O.Zone and F.Pos:DistToSqr(self.Pos) < BOUND_NEAR2 then
				Friends = Friends + 1
			end
		end
		self.BoundFriends = Friends
	end
	local Halt = (self.BoundFriends or 0) > 0 and (math.floor(Now / BOUND_DT) + (self.Id or 0)) % 2 == 1
	self.Overwatch = Halt
	return Halt
end

-- Tactic label (the HUD's pb_hud_tactics mode and the debugging view of the Phase 4 tactics): what this vehicle is
-- doing right now, most specific first. An index into PB.Tactics; reads state only, no traces.
local TASK_TACTIC = { assault = "assault", stage = "staging", pressure = "pressure", defend = "defending", reserve = "reserve", evade = "evading", support = "fire support", scout = "scouting" }
local STUCK_WHY = { flipped = true, nopath = true, blocked_unit = true, blocked_world = true, nodrive = true, stuck_driving = true }
function Unit:Tactic(Now)
	local T = PB.TacticIdx
	local O = self.Order
	if self.Target and self.Target.Visible then return T["engaging"] end
	if O and O.Relocated and not self.Arrived then return T["breaking contact"] end
	if self.Overwatch then return T["overwatch"] end
	if (self.BoundFriends or 0) > 0 and Now - (self.BoundAt or -99) < 2 then return T["bounding"] end
	if self.PathWhy == "hulldown" and not self.Arrived then return T["to hull-down"] end
	if self.InHold and self.HullDownSpot then return T["hull-down"] end
	if STUCK_WHY[self.Why] then return T["stuck"] end
	local Task = O and TASK_TACTIC[O.Task]
	if Task then return T[Task] end
	if self.InHold or self.Arrived then return T["holding"] end
	if self.Moving then return T["moving"] end
	return 0
end

--- Is gun G pointing at Aim within its tolerance? From is where the line to Aim starts (the cached muzzle for the main
--- gun: it lies on the gun's own axis, so the direction is the same; other guns use their position). In numbers: the only
--- engine objects are the gun's forward (and position when no From is given).
local function Aligned(G, MinDeg, Aim, Dist, From)
	if not IsValid(G) then return false end
	local P = From or G:GetPos()
	local Dx, Dy, Dz = Aim.x - P.x, Aim.y - P.y, Aim.z - P.z
	local L = math_sqrt(Dx * Dx + Dy * Dy + Dz * Dz)
	if L < 1e-6 then return true end
	local F = G:GetForward()
	local Tol = math_max(MinDeg, math_deg(math.atan(70 / math_max(Dist, 1))))
	return (F.x * Dx + F.y * Dy + F.z * Dz) / L > math_cos(math_rad(Tol))
end

local FF_SPLASH_SQR = 350 * 350
local SHIELD_MAX = 4
--- True when a non-hostile vehicle or soldier (not the target) is within splash range of Point.
local FNear = {}
function Unit:FriendNear(Point, Tgt)
	local Grid = PB.Grid
	Grid.Build(CurTime())
	local Kind, Ref, Aux = Grid.Kind, Grid.Ref, Grid.Aux
	for I = 1, Grid.Near(Point.x, Point.y, 350, FNear) do -- 350 = FF_SPLASH: only entries that can be that close
		local Slot = FNear[I]
		local K, R = Kind[Slot], Ref[Slot]
		if K == 1 then
			local O = R
			if O ~= self and O.Alive and O ~= Tgt.Unit and O.Pos and not PB.BasesHostile(O.Base, self.Base)
				and O.Pos:DistToSqr(Point) < FF_SPLASH_SQR then return true end
		elseif K == 2 then
			local N = R
			if N ~= Tgt.Npc and IsValid(N) and not PB.BasesHostile(Aux[Slot].Base, self.Base) and N:GetPos():DistToSqr(Point) < FF_SPLASH_SQR then return true end
		end
	end
	return false
end

function Unit:UpdateFire(Now)
	local Tgt = self.Target
	local Can = Tgt and Tgt.Visible and self.AimValid and not (self.InSafe and PB.CV.SafeZone:GetBool())
		and Now - (Tgt.Acquired or Now) >= self.Diff.Reaction

	-- Friendly-fire veto: the last LOS trace hit a non-hostile PB vehicle, soldier or player.
	local Shield = false
	if Can then
		TrData.start = self:Muzzle()
		TrData.endpos = self.AimPoint
		TrData.filter = self.T.Filter
		util_TraceLine(TrData)
		local Hit = TrOut.Entity
		-- The eye can see over or around cover the muzzle cannot: a world hit well short of the aim point wastes the shot.
		if TrOut.HitWorld and TrOut.Fraction < 0.92 then
			Can = false
			self.MuzzleBlocked = (self.MuzzleBlocked or 0) + 1
			if self.InHold and Now - (self.LastPeek or -99) > 5 then self.LastPeek, self.PeekUntil = Now, Now + 1.5 end
		end
		if IsValid(Hit) then
			if Hit.PB_Unit and Hit.PB_Unit ~= Tgt.Unit and not PB.BasesHostile(Hit.PB_Unit.Base, self.Base) then Can = false end
			if Hit.PB_Squad and Hit ~= Tgt.Npc and not PB.BasesHostile(Hit.PB_Squad.Base, self.Base) then Can = false end
			if Hit:IsPlayer() and Hit ~= Tgt.Ply and not PB.PlayerHostileTo(Hit, self.Base) then Can = false Shield = true end
		end
		-- Splash veto: the line can be clear while an ally stands next to the target (escorts, a brawl at a zone); HE
		-- and near misses kill them. Only on frames we would fire; a few vehicles and squads to scan.
		if Can and self.AimPoint and self:FriendNear(self.AimPoint, Tgt) then
			Can = false
			self.FFHeld = (self.FFHeld or 0) + 1
		end
	end

	-- Body-shielding: a friendly player in the line of fire delays the shot, never forever. After SHIELD_MAX s of
	-- continuous blocking the vehicle sidesteps for a new angle (it never shoots through the friendly).
	if Shield then
		self.ShieldSince = self.ShieldSince or Now
		if Now - self.ShieldSince >= SHIELD_MAX and self.AimPoint and self:Sidestep(self.AimPoint.x - self.Pos.x, self.AimPoint.y - self.Pos.y, Now) then
			self.ShieldSince, Units.Shielded = nil, (Units.Shielded or 0) + 1
		end
	else
		self.ShieldSince = nil
	end

	local Fire1, Fire2, Fire3 = false, false, false
	if Can then
		local Aim = self.AimPoint
		local Dist = self:Muzzle():Distance(Aim)
		Fire1 = Aligned(self.Gun1, 0.6, Aim, Dist, self:Muzzle())
		Fire2 = Aligned(self.Gun2, 3, Aim, Dist) and (Dist < 4500 or Tgt.Ply ~= nil or Tgt.Npc ~= nil)
		if Aligned(self.Gun3, 5, Aim, Dist) and Now >= self.NextMissile and (Tgt.Power or 0) >= 1 then
			Fire3 = true
			self.NextMissile = Now + 5
		end
		if Fire1 and self.Traits.StopToShoot and IsValid(self.Gun1) and self.Gun1.State == "Loaded" and self.Diff.Angling then
			self.HaltUntil = Now + 0.5 -- brief stop for an accurate shot
		end
		-- Standoff types (SPG) hold position and keep firing once the target is far enough away.
		local Standoff = self.Traits.Standoff
		if Standoff > 0 and Dist > Standoff and not (self.Order and self.Order.Type == "retreat") then
			self.HaltUntil = math_max(self.HaltUntil, Now + 1.0)
		end
	end

	self:Act("Fire1", Fire1)
	self:Act("Fire2", Fire2)
	self:Act("Fire3", Fire3)
	self:Act("FireSmoke", Now < self.SmokeUntil)

	-- Turret computers need a lase to compute superelevation.
	if Can and IsValid(PB.ACFLink(self.T, "TurretComputer")) and IsValid(self.Gun1) and Now >= self.NextLase then
		self.NextLase = Now + 1.5
		self.T.HitPos = self.AimPoint
		self.Ctrl:LaseTarget(self.T)
	end
end

-- Driving -----------------------------------------------------------------------------------------

--- Predictive steering: where the nose will point once its current turning momentum runs out decides the input.
--- Releases the turn before the heading is reached and counter-steers when it is about to overshoot.
local function Steer(U, Err, Deadband)
	if U.Wheeled then Deadband = Deadband + 5 end
	local Pred = Err - (U.YawRate or 0) * (U.Wheeled and STEER_LEAD * 1.6 or STEER_LEAD)
	if math_abs(Pred) <= Deadband then U.Turning = false return false, false end
	U.Turning = true
	return Pred > 0, Pred < 0
end
Units.Steer = Steer -- tests

local REVERSE_RANGE_SQR = 3500 * 3500
--- True when the unit should back along its route to keep its front to a close, visible enemy: the route leads more than
--- 110 degrees away from the enemy's bearing, the next waypoint is near enough to reach backwards, and it can reverse.
function Unit:ReverseFacing(RouteYaw, WaypointDist)
	if self.NoReverse or WaypointDist > 2500 then return false end
	local Tgt = self.Target
	local TP = Tgt and Tgt.Visible and (Tgt.Point or self.AimPoint)
	if not TP or self.Pos:DistToSqr(TP) > REVERSE_RANGE_SQR then return false end
	local EnemyYaw = (TP - self.Pos):Angle().y
	return math_abs(math_NormalizeAngle(RouteYaw - EnemyYaw)) > 110
end

--- True when the main gun is not on a turret (casemate, tank destroyer, assault gun). Cached per unit.
function Unit:IsCasemate()
	if self.Casemate ~= nil then return self.Casemate end
	local G, Turret = self.Gun1, false
	local E = IsValid(G) and G:GetParent()
	for _ = 1, 6 do
		if not IsValid(E) then break end
		if E:GetClass() == "acf_turret" then Turret = true break end
		E = E:GetParent()
	end
	self.Casemate = IsValid(G) and not Turret
	return self.Casemate
end

local FIGHT_RANGE_SQR, HIT_MEMORY = 6000 * 6000, 4
--- Stop the route and fight: a casemate with a visible target in range, or any unit hit in the last few seconds by
--- the target it can see. Never while retreating; a standoff hold (SPG) already stops on its own.
function Unit:TurnToFight(Now)
	local Tgt = self.Target
	if not (Tgt and Tgt.Visible) or (self.Order and self.Order.Type == "retreat") then return false end
	if self.InSafe and PB.CV.SafeZone:GetBool() then return false end
	local TP = Tgt.Point or self.AimPoint
	if not TP or self.Pos:DistToSqr(TP) > FIGHT_RANGE_SQR then return false end
	if self:IsCasemate() then return true end
	return Now - (self.LastHit or -99) < HIT_MEMORY and Tgt.Unit ~= nil and Tgt.Unit == self.LastAttacker
end

function Unit:Drive(Now)
	local W, A, S, D, Brake = false, false, false, false, false
	self.DriveIdle = false
	local BP = self.Baseplate
	local Speed = self.Vel:Length() * KMH
	local Fwd = self.Fwd or BP:GetForward() -- read once per step by Unit:DriveStep
	local MyYaw = math_deg(math.atan2(Fwd.y, Fwd.x)) -- the yaw Fwd:Angle() would give, without an Angle per step

	if self.TestUntil then -- drive self-test (Unit:SelfTest): throttle with a turn shows motion on tracks, wheels or neutral steer
		self.WantsMove = false
		self:Act("MoveForward", true) self:Act("MoveBack", false) self:Act("TurnLeft", true) self:Act("TurnRight", false) self:Act("Brake", false)
		return
	end

	if Now < self.RecoverUntil then
		-- A vehicle that cannot reverse arcs forward away from the obstacle instead of pushing a reverse that never comes.
		if self.NoReverse then W = true else S = true end
		A, D = self.RecoverTurn > 0, self.RecoverTurn < 0
	elseif self.PeekUntil and Now < self.PeekUntil then
		-- Muzzle blocked by cover the eye sees past: creep forward until the gun clears it.
		W = true
	elseif self:TurnToFight(Now) then
		-- A fixed gun only bears where the hull points: stop and turn onto the target (fine deadband), fire when aligned.
		local Tgt = self.Target
		local TP = Tgt.Point or self.AimPoint or self.Pos
		local Err = math_NormalizeAngle(math_deg(math.atan2(TP.y - self.Pos.y, TP.x - self.Pos.x)) - MyYaw)
		A, D = Steer(self, Err, self:IsCasemate() and 2 or 10)
		if not self.CanNeutral then W = A or D end
		Brake = not (A or D)
		self.WantsMove = false -- stopped on purpose: not a stall
	elseif self.InHold or Now < self.HaltUntil or Now < self.YieldUntil or self:Overwatching(Now) then
		-- Holding: angle the hull toward the threat (armor angling) or just park.
		-- The threat's flat offset in numbers (no Vector per step): a visible target's point, else a recent hit's direction.
		local Tgt = self.Target
		local Dx, Dy
		if Tgt and Tgt.Visible then
			local TP = Tgt.Point or self.Pos
			Dx, Dy = TP.x - self.Pos.x, TP.y - self.Pos.y
		elseif self.ThreatDir and Now - (self.ThreatTime or -99) < 8 then
			Dx, Dy = self.ThreatDir.x, self.ThreatDir.y
		end
		if Dx and Now >= self.HaltUntil then
			-- Front armour toward the threat whenever stopped (it used to need the angling difficulty to turn at all).
			local ToYaw = math_deg(math.atan2(Dy, Dx))
			local Off = self.Diff.Angling and self.Traits.Angle or 0
			local E1 = math_NormalizeAngle(ToYaw + Off - MyYaw)
			local E2 = math_NormalizeAngle(ToYaw - Off - MyYaw)
			local Err = math_abs(E1) < math_abs(E2) and E1 or E2
			A, D = Steer(self, Err, 12)
			if self.CanNeutral then W = false else W = A or D end
			Brake = not (A or D)
			self.DriveErr = math_abs(Err)
		else
			Brake = true
			self.DriveErr = 0
		end
		self.DriveIdle = Brake -- parked and lined up: the drive lane may step slowly (Units.DriveDt)
		-- Holding is stopped on purpose: turning to face a threat is not travel, so it is never a stall. Before this the
		-- wish to move left over from the drive stayed set, and the watchdog ran the unstick ladder on parked vehicles
		-- (live stall log: why=hold / hulldown / overwatch / arrived) and recycled some.
		self.WantsMove = false
	else
		local WP = self:Waypoint()
		if not WP then
			Brake = true
			self.DriveIdle, self.DriveErr = true, 0 -- nowhere to go: nothing to steer
		else
			local Tx, Ty = WP.x - self.Pos.x, WP.y - self.Pos.y -- flat offset to the waypoint, in numbers
			local Dist = math_sqrt(Tx * Tx + Ty * Ty)
			local Last = self.PathIdx >= #self.Path

			local Reach = self.PathWhy == "hulldown" and 70 or math_max(220, self.Footprint * 0.8) -- a crest is a few dozen units wide
			local Nx = not Last and self.Path[self.PathIdx + 1]
			if Nx then -- a turn over 60 degrees here: get close to the corner before turning, or a wide hull cuts into it
				local Bx, By = Nx.x - WP.x, Nx.y - WP.y
				local L = math_sqrt((Tx * Tx + Ty * Ty) * (Bx * Bx + By * By))
				if L > 0 and Tx * Bx + Ty * By < 0.5 * L then Reach = math_max(120, self.Footprint * 0.45) end
			end
			if Dist < Reach then
				if Last then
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

			local Yaw = math_deg(math.atan2(Ty, Tx))
			if Now < self.AvoidUntil then Yaw = Yaw + self.AvoidBias end
			-- Keep the front to a close visible enemy: when the route leads away from it, back along the route instead of
			-- turning tail. The nose then points opposite the route, and steering inverts while reversing.
			local Rev = self:ReverseFacing(Yaw, Dist)
			local NoseYaw = Rev and Yaw + 180 or Yaw
			local Err = math_NormalizeAngle(NoseYaw - MyYaw)
			local AbsErr = math_abs(Err)
			self.DriveErr = AbsErr -- read by the pump's drive level of detail

			-- Precision mode right after a block or stuck event: line up first, then crawl through (gaps it can pass but
			-- only with a straight approach).
			local Tight = Now - (self.BlockT or -99) < TIGHT_FOR or Now - (self.LastStuckT or -99) < TIGHT_FOR * 2
			local PivotAt = Tight and 20 or (self.Wheeled and 35 or 55)
			if AbsErr > PivotAt then
				A, D = Steer(self, Err, 3)
				W = not self.CanNeutral -- neutral steer pivots in place; others need throttle
				if Speed > (Tight and 6 or 18) then W, Brake = false, true end
			else
				A, D = Steer(self, Err, Tight and 3 or 5)
				W = true
				local Cap = Tight and 8 or ((Last and Dist < 700) and 12 or (AbsErr > 25 and 18 or 999))
				if Rev then Cap = math_min(Cap, 14) end
				if Speed > Cap then W = false end
				if Speed > Cap * 1.8 then Brake = true end
			end
			if Rev and W then
				-- Driving backwards: throttle back, and brake/car steering turn the nose the other way.
				W, S = false, true
				A, D = D, A
			end
			self.WantsMove = W or A or D
		end
	end

	if not (W or A or D or S) then self.WantsMove = false end

	-- Dwell: a turn or throttle command stays at least its hold time before it may change (brake is never delayed).
	local Turn, Thr = A and 1 or (D and -1 or 0), W and 1 or (S and -1 or 0)
	if Turn ~= (self.CmdTurn or 0) and Now - (self.CmdTurnT or -99) >= (self.Wheeled and TURN_HOLD_WHEELS or TURN_HOLD) then
		self.CmdTurn, self.CmdTurnT = Turn, Now
	end
	if Brake then Thr = 0 end
	if Thr ~= (self.CmdThr or 0) and (Brake or Now - (self.CmdThrT or -99) >= THROTTLE_HOLD) then
		self.CmdThr, self.CmdThrT = Thr, Now
	end
	local CT, CW = self.CmdTurn or 0, self.CmdThr or 0
	self:Act("MoveForward", CW == 1)
	self:Act("MoveBack", CW == -1)
	self:Act("TurnLeft", CT == 1)
	self:Act("TurnRight", CT == -1)
	self:Act("Brake", Brake)
end

-- Fast / slow ticks -------------------------------------------------------------------------------

--- The drive lane (DRIVE_DT): fresh pose, yaw rate, the drive decision and the AIO drivetrain inputs.
function Unit:DriveStep(Now)
	local BP, C = self.Baseplate, self.Ctrl
	if not IsValid(BP) or not IsValid(C) then return end -- Fast/Slow handle a removed vehicle
	local T0 = SysTime()
	self:ReadPose(BP, Now)
	-- One forward read per step, shared with Unit:Drive and the no-reverse check (a yaw rate is a derivative: the
	-- forward vector's yaw gives the same rate as the plate's angles).
	local Fwd = BP:GetForward()
	self.Fwd = Fwd
	local Yaw = math_deg(math.atan2(Fwd.y, Fwd.x))
	if self.LastYaw and self.LastYawT and Now > self.LastYawT then
		self.YawRate = math_NormalizeAngle(Yaw - self.LastYaw) / (Now - self.LastYawT)
	end
	self.LastYaw, self.LastYawT = Yaw, Now
	if self.Wheeled == nil then
		local CT = C:GetTable()
		self.Wheeled = (CT.CanSteer or (C.GetForceCarSteering and C:GetForceCarSteering())) and true or false
	end
	-- Can it reverse? Commanded back for 1.2 s without moving backwards, twice: it cannot (some wheeled dupes).
	if not self.NoReverse then
		if (self.CmdThr or 0) == -1 then
			self.BackSince = self.BackSince or Now
			if Now - self.BackSince > 1.2 then
				if self.Vel:Dot(Fwd) > -15 then self.NoReverseHits = (self.NoReverseHits or 0) + 1 end
				self.BackSince = nil
				if (self.NoReverseHits or 0) >= 2 then self.NoReverse = true end
			end
		else
			self.BackSince = nil
		end
	end
	-- Lane experience: each cell boundary crossed while driving proves that edge for vehicles.
	local VN = PB.VNav
	if VN and VN.Ready then
		local LP = self.LanePos
		if not LP then self.LanePos = Vector(self.Pos) elseif LP:DistToSqr(self.Pos) > (VN.Step * 0.9) ^ 2 then
			VN.Drove(LP, self.Pos)
			LP:Set(self.Pos)
		end
	end
	self:Drive(Now)
	self:AIO("ProcessDrivetrain", Now, self.T)
	local Ms = (SysTime() - T0) * 1000
	local W = Units.Worst
	if Ms > W.Drive then W.Drive, W.DriveWho = Ms, self.Entry and self.Entry.Name or "?" end
end

function Unit:Fast(Now)
	local BP, C = self.Baseplate, self.Ctrl
	if not IsValid(BP) or not IsValid(C) then return self:Die("removed") end -- removed mid-run; Slow checks the same
	self:ReadPose(BP, Now)

	local T = self.T
	local W, T0 = Units.Worst, SysTime()
	-- Calm (no target, no threat for a few seconds): the turrets rest forward at IDLE_AIM_DT, and after TURRET_REST s
	-- they are switched off: ACF slews an active turret every tick (5 Angles a tick) even when it has nothing to aim at
	-- (docs/MODEL.md G1). A target or a threat switches them on at once.
	local Calm = not self.Target and Now - (self.ThreatTime or -99) > 3 and not self:WatchPoint(Now)
	if Calm then
		self.RestAt = self.RestAt or Now + TURRET_REST
		if self.TurretsOn and Now >= self.RestAt then self:SetTurrets(false) end
	else
		self.RestAt = nil
		if not self.TurretsOn then self:SetTurrets(true) end
	end
	if self.TurretsOn and (not Calm or Now >= (self.NextIdleAim or 0)) then
		self.NextIdleAim = Now + IDLE_AIM_DT
		local Aim = self:ComputeAim(Now)
		T.HitPos = Aim
		self:AIO("ProcessTurrets", Now, T, Aim)
	end
	local T1 = SysTime()
	if (T1 - T0) * 1000 > W.Aim then W.Aim, W.AimWho = (T1 - T0) * 1000, self.Entry and self.Entry.Name or "?" end

	self:UpdateFire(Now)
	-- The AIO's gun handling only matters while a trigger is held, and once after release (it consumes the release and
	-- stops its fire timers); otherwise it is two tables a call for nothing.
	local A = self.Actions
	local Firing = A.Fire1 or A.Fire2 or A.Fire3 or A.FireSmoke
	local GunsDue = Firing or self.WasFiring
	self.WasFiring = Firing
	-- The main gun went off (Loaded -> anything else while the trigger was held): the distant war hears it (sv_ambience).
	local G1 = self.Gun1
	if GunsDue and IsValid(G1) then
		local St = G1.State
		if self.Gun1State == "Loaded" and St ~= "Loaded" and PB.Amb then PB.Amb.Event(self.Pos, 0, PB.Amb.SizeOf(G1.Caliber)) end
		self.Gun1State = St
	end
	if GunsDue and Now >= (self.GunsOffUntil or 0) then
		-- ACF can throw inside a gun (seen: BulletData.MuzzleVel nil after an ammo crate died, run g1). That is the gun's
		-- problem, not the unit's: stop pulling the trigger for a growing while and keep driving and turning.
		local Ok, Err = pcall(C.ProcessGuns, C, T)
		if not Ok then
			self.GunFaults = (self.GunFaults or 0) + 1
			self.GunsOffUntil = Now + 5 * self.GunFaults
			self:Act("Fire1", false) self:Act("Fire2", false) self:Act("Fire3", false)
			if self.GunFaults == 1 then MsgN("[PB-outside] unit " .. self.Id .. " gun error, firing paused: " .. tostring(Err)) end
		end
	end
	if IsValid(PB.ACFLink(T, "GuidanceComputer")) then self:AIO("ProcessGuidance", Now, T) end
	local T2 = SysTime()
	if (T2 - T1) * 1000 > W.Fire then W.Fire, W.FireWho = (T2 - T1) * 1000, self.Entry and self.Entry.Name or "?" end

	if Now >= (self.NextShift or 0) then
		self.NextShift = Now + math_max(0.25, (C:GetShiftTime() or 500) / 1000)
		self:AIO("ProcessDrivetrainLowFreq", Now, T)
	end

	if PB.CV.Debug:GetBool() and self.Path then
		local Prev = self.Pos
		for I = self.PathIdx, #self.Path do
			debugoverlay.Line(Prev, self.Path[I], FAST_DT * 1.5, self.Base:GetColorObj(), true)
			Prev = self.Path[I]
		end
		if self.AimPoint and self.Target then debugoverlay.Line(self:Muzzle(), self.AimPoint, FAST_DT * 1.5, Color(255, 60, 60), true) end
	end
end

local ProbeOut = {}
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
local function HdClear(X, Y, Z, Tx, Ty, Tz)
	HdFrom:SetUnpacked(X, Y, Z)
	HdTo:SetUnpacked(Tx, Ty, Tz)
	HdTr.start, HdTr.endpos = HdFrom, HdTo
	util.TraceLine(HdTr)
	return not HdTr.output.Hit
end

--- The point a holding vehicle should face: a visible target, a recent hit's direction, or a watched contact. Numbers.
function Unit:ThreatPoint(Now)
	local Tgt = self.Target
	local P = Tgt and Tgt.Visible and Tgt.Point
	if P then return P.x, P.y, P.z end
	if self.ThreatDir and Now - (self.ThreatTime or -99) < 8 then
		local D = self.ThreatDir
		return self.Pos.x + D.x * 1500, self.Pos.y + D.y * 1500, self.Pos.z + 60
	end
	local W = self.Watch
	if W then return W.x, W.y, W.z end
end

function Unit:HullDown(Now)
	if not (self.InHold and self.Arrived and self.Diff.HullDown and self.Order and self.Order.Pos) then self.HdI = nil return end
	if not self.HdI and Now < (self.HdNext or 0) then return end
	local Tx, Ty, Tz = self:ThreatPoint(Now)
	if not Tx then self.HdI = nil return end
	local Px, Py = self.Pos.x, self.Pos.y
	local Yaw = math_deg(math.atan2(Ty - Py, Tx - Px))
	if not self.HdI then
		-- Start a search only when the threat bearing moved since the last one.
		if self.HdYaw and math_abs(math_NormalizeAngle(Yaw - self.HdYaw)) < HD_TURN then self.HdNext = Now + HD_RETRY return end
		local G = Units.GroundAt(Px, Py, self.Pos.z)
		local GunH = G and self:Muzzle().z - G
		if not GunH or GunH < 50 then self.HdYaw, self.HdNext = Yaw, Now + HD_RETRY return end -- no hull to hide below the gun
		self.HdI, self.HdYaw, self.HdGunH, self.HdG0, self.HdBestS, self.HdBestX, self.HdBestY = 1, Yaw, GunH, G, -1, Px, Py
	end
	local H = self.Order.Pos
	local GunH, HullH = self.HdGunH, self.HdGunH * 0.45
	for _ = 1, HD_PER do
		local I = self.HdI
		local C = HD_RING[I]
		local A = math_rad(self.HdYaw + C[2])
		local X, Y = Px + C[1] * math_cos(A), Py + C[1] * math.sin(A)
		local Dx, Dy = X - H.x, Y - H.y
		local G = I == 1 and self.HdG0 or Dx * Dx + Dy * Dy <= HD_LEASH2 and Units.GroundAt(X, Y, self.Pos.z) -- spot 1 is where it stands
		if G and (self.Amphibious or not Units.Wet(X, Y, G, true)) and HdClear(X, Y, G + GunH, Tx, Ty, Tz) then -- never a wet spot
			local S = HdClear(X, Y, G + HullH, Tx, Ty, Tz) and 1 or 2 -- 2: hull-down, 1: sees but exposed
			if S > self.HdBestS then self.HdBestS, self.HdBestX, self.HdBestY = S, X, Y end
			if S == 2 and I == 1 then self.HdI = HD_N end -- already hull-down where it stands
		end
		self.HdI = self.HdI + 1
		if self.HdI > HD_N then break end
	end
	if self.HdI <= HD_N then return end
	self.HdI, self.HdNext = nil, Now + HD_RETRY
	local Bx, By = self.HdBestX, self.HdBestY
	self.HullDownSpot = self.HdBestS == 2
	if self.HdBestS < 2 or (Bx - Px) ^ 2 + (By - Py) ^ 2 < 80 * 80 then return end
	local G = self:ClearAt(Bx, By, self.Pos.z)
	if not G then return end
	self.PathPending, self.PathWhy, self.Path, self.PathFallback, self.PathIdx = false, "hulldown", { Vector(Bx, By, G) }, false, 1
	self.Arrived, self.InHold = false, false
end

function Unit:Slow(Now)
	-- Death / disable checks.
	if not IsValid(self.Ctrl) or not IsValid(self.Baseplate) then return self:Die("removed") end
	local Con = self.Ctrl:CFW_GetContraption()
	if Con and Con.ACF_AllCrewKilled then return self:Die("crew") end

	-- Health is the surviving part mass. It only changes when a part is removed, so it is kept by events: every re-sum
	-- records each part's mass and the EntityRemoved hook below subtracts a removed part's (docs/MODEL.md G2). Re-summed
	-- (hundreds of C calls) only while masses are still settling after the paste and as a slow fallback.
	local Mass = self.MassNow
	if not Mass or not self.MassSettled or Now - self.MassAt >= MASS_EVERY then
		Mass = 0
		for _, Ent in ipairs(self.Ents) do
			if IsValid(Ent) then
				local Phys = Ent:GetPhysicsObject()
				local M = IsValid(Phys) and Phys:GetMass() or 0
				Ent.PB_Mass = M
				Mass = Mass + M
			end
		end
		self.MassNow, self.MassAt = Mass, Now
	end
	-- Part masses are still being applied for a few seconds after a paste (deferred mass modifiers: a vehicle read 90 t at
	-- spawn and 12.7 t once settled), so the baseline is measured after they settle; until then the unit counts as whole.
	if not self.MassSettled then
		if Now - self.Spawned >= 4 then
			self.InitialMass, self.MassSettled = math_max(Mass, 1), true
		else
			Mass = self.InitialMass
		end
	end
	self.Health = Mass / self.InitialMass
	if self.Health < 0.2 then return self:Die("health") end

	if self.Baseplate:GetUp().z < 0.25 then
		self.FlipTime = self.FlipTime + SLOW_DT
		-- Unobserved and upside down: a small flank lift every few seconds (never in front of a player), then give up.
		if self.FlipTime > 3 and Now >= (self.NextNudge or 0) and (self.Nudges or 0) < 6 then
			self.NextNudge, self.Nudges = Now + 4, (self.Nudges or 0) + 1
			if self:Unobserved() then self:Nudge(true) end
		end
		if self.FlipTime > 16 then return self:Die("flipped") end
	else
		self.FlipTime = 0
	end

	if self.Health < self.LastHealth - 0.04 then
		self.LastHit = Now
		if Now >= self.NextSmoke and self.Health < 0.8 then
			self.SmokeUntil, self.NextSmoke = Now + 0.4, Now + 30
		end
	end
	self.LastHealth = self.Health

	self.InSafe = PB.InSafeZone(self.Base, self.Pos)

	if Now >= (self.NextRefresh or 0) then
		self.NextRefresh = Now + 3
		self.Ctrl:RegroupWeapons()
		self:RefreshWeapons()
		self:RefreshParts()
		self.Ctrl:AnalyzeCams()
	end

	self:Sense(Now)

	-- Retreat: badly hurt or out of main-gun ammo -> go home and recycle for a partial refund.
	local Order = self.Order
	if (not Order or Order.Type ~= "retreat") and self.Diff.Retreat > 0 then
		local NoAmmo = self:OutOfAmmo()
		if self.Health < self.Diff.Retreat + 0.1 or NoAmmo then
			self:SetOrder({ Type = "retreat", Pos = self.Base:GetPos() })
			Order = self.Order
		end
	end
	-- Home, or at the end of its retreat route (the ladder may have moved the goal off the base): recycle as planned. An
	-- arrived retreater used to keep "wanting to move" until the stall watchdog recycled it (bigcity mob2b, why=arrived).
	if Order and Order.Type == "retreat" and (self.Arrived or self.InSafe and self.Pos:DistToSqr(self.Base:GetPos()) < (self.Base:GetExclusion() * 0.6) ^ 2) then
		return self:Recycle()
	end

	if self.TestUntil and self:SelfTest(Now) then return end

	-- Stuck detection & the unstick ladder (Unit:Unstick). Turning on the spot is progress, not a stall.
	local Speed = self.Vel:Length() * KMH
	local Phys = self.Baseplate:GetPhysicsObject()
	local Moving = Speed >= 2 or (IsValid(Phys) and math_abs(Phys:GetAngleVelocity().z) > 8)
	self.Moving = Moving
	if Moving then self.YieldTotal = math_max(0, self.YieldTotal - 0.25) end
	if self.WantsMove and Now >= self.RecoverUntil and not Moving then
		self.StuckTime = self.StuckTime + SLOW_DT
		if self.StuckTime > 2.5 then
			self.StuckTime = 0
			self:Unstick(Now)
		end
	else
		self.StuckTime = 0
	end
	-- In water (at least half under): back out, then make for the nearest dry nav node before the rest of the route (a
	-- repath from inside the water led deeper: live, one IFV logged 8 escapes in a row); the lane counts as failed.
	-- InWater (any depth) also turns off the drive probe's water check, which only keeps a dry vehicle dry.
	if not self.Amphibious then
		local WL = self.Baseplate:WaterLevel()
		self.InWater = WL > 0
		if WL == 0 then -- where it last stood dry: the way out it is known to reach (Unit:DryFirst)
			self.WetRun = 0
			local D = self.LastDry
			if D then D:SetUnpacked(self.Pos.x, self.Pos.y, self.Pos.z) else self.LastDry = Vector(self.Pos.x, self.Pos.y, self.Pos.z) end
		end
		if WL >= 2 and Now >= (self.WaterCheckAt or 0) and Now >= self.RecoverUntil then
			self.WaterCheckAt = Now + 3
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
			self:Unstick(Now, "water")
			self:DryFirst()
		end
	end
	if self.RepathAt and Now >= self.RepathAt then self.RepathAt = nil self:Repath() end
	-- The reach attempt: paused while the unit stops on purpose (fighting, holding, yielding, recovering).
	local Try = self.Reach
	if Try then
		if self.InHold or self:TurnToFight(Now) or Now < self.HaltUntil or Now < self.YieldUntil or Now < self.RecoverUntil or self.Overwatch then Try:Hold(SLOW_DT) end
		local St = Try:Step(Now)
		if St == "done" then
			self.Reach = nil
		elseif St ~= "running" then
			-- Failed: exclude this tool for this goal and attempt the next (random tools once all have failed).
			self.ReachExclude[Try.Key] = true
			Units.ReachFails = (Units.ReachFails or 0) + 1
			if Units.StallLogs < 300 then
				MsgN(string.format("[PB-brain] unit %d %s: reach with %s %s after %.0f s (chance %.2f%s); next tool", self.Id, self.Entry.Name or "?",
					Try.Key, St, Now - Try.Started, Try.Chance, Try.Random and ", random" or ""))
			end
			self:BeginReach(Now)
			self.StuckCount, self.StuckAnchor = 0, nil
			self:Repath()
		end
	end
	if self.StuckAnchor and self.Pos:DistToSqr(self.StuckAnchor) > 700 * 700 then
		if self.ChokeKey and self.StuckCount <= 1 then Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 1, "unit:" .. self.Id, 0.5) end
		self.StuckCount, self.StuckAnchor, self.ChokeKey = 0, nil, nil
	end
	if not self.SpotDone and self.SpawnPos and self.Pos:DistToSqr(self.SpawnPos) > 1500 * 1500 then self:ReportSpot(1) end

	-- Liveness watchdog, the last rung of the ladder: a unit that wants to move but has gone nowhere for a long time
	-- (immobilised by damage, wedged, bad dupe) is recycled for a refund so its base can field a working vehicle.
	local GoalD = self.Order and self.Order.Pos and self.Pos:Distance(self.Order.Pos)
	local Closer = GoalD and (not self.GoalBest or GoalD < self.GoalBest - 300)
	if GoalD and (not self.GoalBest or GoalD < self.GoalBest) then self.GoalBest = GoalD end
	if not self.ProgPos or not self.WantsMove or Closer or (not GoalD and self.Pos:DistToSqr(self.ProgPos) > 300 * 300) then
		if self.ProgPos and self.WantsMove then self.EverMoved = true end
		self.ProgPos, self.ProgT = self.Pos, Now
	elseif Now - self.ProgT > (self.EverMoved and 60 or 30) then -- a vehicle that never moved at all is judged sooner
		if self:Rescue(Now) then return end -- unseen: carried past the obstacle instead of recycled and re-pasted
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
	if self.WantsMove and Now >= self.AvoidUntil then
		local Fwd = self.Baseplate:GetForward()
		local Len = 220 + self.Vel:Length() * 0.8
		local Half = math_min(self.Footprint * 0.5, 120)
		-- Low enough to see kerbs, planters and low walls (bigcity mob2a: "stuck_driving" with nothing seen ahead was a
		-- probe that only swept 60-120 u up); ground ramps are ignored by the normal test below.
		ProbeData.start = self.Pos + UP * 16
		ProbeData.endpos = ProbeData.start + Fwd * Len
		if not self.ProbeMins then self.ProbeMins, self.ProbeMaxs = Vector(-8, -Half, 0), Vector(8, Half, 60) end -- per unit, once
		ProbeData.mins, ProbeData.maxs = self.ProbeMins, self.ProbeMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local Wall = ProbeOut.Hit and ProbeOut.HitNormal.z < 0.7
		local Ex, Ey = ProbeData.endpos.x, ProbeData.endpos.y
		if not Wall and not self.Amphibious and not self.InWater and Units.Wet(Ex, Ey, self.Pos.z) then
			-- water at the probe's reach: steer off it like a wall, the side with more dry reach. Checked also when the probe
			-- touched a ramp: a shore slopes into the lake. Not halfway too: that turned vehicles off routes along a shore
			-- (live: stuck_driving rose to 329 in 30 min with it).
			self.BlockT, self.BlockKind, self.Blocker = Now, "world", nil
			local Best, BestS = 40, -1
			for _, Side in ipairs({ 40, -40 }) do
				local D = Angle(0, Fwd:Angle().y + Side, 0):Forward() * Len
				local S = Units.Wet(self.Pos.x + D.x, self.Pos.y + D.y, self.Pos.z) and 0 or 1
				if S > BestS then Best, BestS = Side, S end
			end
			self.AvoidBias, self.AvoidUntil = Best, Now + 1.2
		elseif Wall then
			local Ent = ProbeOut.Entity
			local O = IsValid(Ent) and Ent.PB_Unit
			if O == self then O = nil end
			self.BlockT, self.BlockKind, self.Blocker = Now, O and "unit" or "world", O
			if not O then self.BlockEnt, self.BlockHit, self.BlockNz = Ent, ProbeOut.HitPos, ProbeOut.HitNormal.z end
			-- Right of way: the lower id keeps going, but only while it really is going. A blocker that is parked, holding
			-- or stuck itself is driven around instead of waited for (that wait was the nose-to-nose deadlock), and nobody
			-- waits more than a few seconds in total.
			local Friendly = O and not PB.BasesHostile(O.Base, self.Base)
			if Friendly and O.Id < self.Id and O.Moving and O.WantsMove and not O.InHold and self.YieldTotal < 8 then
				self.YieldUntil = Now + 1.0
				self.YieldTotal = self.YieldTotal + 1
			else
				local Best, BestFrac = 40, -1
				for _, Side in ipairs({ 40, -40 }) do
					ProbeData.endpos = ProbeData.start + Angle(0, Fwd:Angle().y + Side, 0):Forward() * Len
					util_TraceHull(ProbeData)
					if ProbeOut.Fraction > BestFrac then Best, BestFrac = Side, ProbeOut.Fraction end
				end
				self.AvoidBias, self.AvoidUntil = Best, Now + 1.2
			end
		end
	end

	-- Shortcut: skip a waypoint when the next-but-one is already in clear view.
	local P = self.Path
	if P and self.PathIdx < #P then
		ProbeData.start = self.Pos + UP * 60
		ProbeData.endpos = P[self.PathIdx + 1] + UP * 60
		ProbeData.mins, ProbeData.maxs = self.ShortMins, self.ShortMaxs
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		local Nx = P[self.PathIdx + 1]
		if not ProbeOut.Hit and (self.Amphibious or not (Units.Wet((self.Pos.x + Nx.x) * 0.5, (self.Pos.y + Nx.y) * 0.5, (self.Pos.z + Nx.z) * 0.5)
			or Units.Wet(self.Pos.x * 0.25 + Nx.x * 0.75, self.Pos.y * 0.25 + Nx.y * 0.75, self.Pos.z * 0.25 + Nx.z * 0.75))) then
			self.PathIdx = self.PathIdx + 1
		end
	end

	self:Classify(Now)

	self:LeaveHoldIfPushed()
	self:HullDown(Now)

	self:BreakContact(Now)
	self.DriveFar = not self.Target and Now - (self.ThreatTime or -99) > 5 and Now >= self.RecoverUntil
		and Now - (self.BlockT or -99) > TIGHT_FOR * 2 and Units.NearestHuman2(self.Pos) > LOD_FAR2

	-- Calm for SLEEP_AFTER seconds: go dormant (Unit:Sleep); calm and travelling unseen: travel as a ghost.
	if self:CanSleep(Now) then
		self.CalmSince = self.CalmSince or Now
		if Now - self.CalmSince >= SLEEP_AFTER then self:Sleep(Now) end
	elseif self:CanGhost(Now) then
		self.CalmSince = self.CalmSince or Now
		if Now - self.CalmSince >= SLEEP_AFTER then self:StartGhost(Now) end
	else
		self.CalmSince = nil
	end
end

--- Why is this unit (not) moving? One word, cheap, recorded in every probe sample and in the stall log. Deliberate
--- causes: hold, hulldown, halt, arrived, yield, recover, noorder. Faults: flipped, nopath, blocked_unit, blocked_world, nodrive, stuck_driving.
function Unit:Classify(Now)
	local W
	if self.Baseplate:GetUp().z < 0.25 then W = "flipped"
	elseif self.TestUntil then W = "selftest"
	elseif not self.Order then W = "noorder"
	elseif self.InHold then W = self.HullDownSpot and "hulldown" or "hold"
	elseif self.Arrived then W = "arrived"
	elseif Now < self.HaltUntil then W = "halt"
	elseif self.Overwatch then W = "overwatch"
	elseif Now < self.YieldUntil then W = "yield"
	elseif Now < self.RecoverUntil then W = "recover"
	elseif self.Moving then W = "moving"
	elseif self.PathPending then W = "pathwait"
	elseif not self.WantsMove then W = "idle"
	elseif self.PathFallback and self.StuckTotal > 0 then W = "nopath"
	elseif self.BlockT and Now - self.BlockT < 2 then W = self.BlockKind == "unit" and "blocked_unit" or "blocked_world"
	elseif not self:DriveOk() then W = "nodrive"
	else W = "stuck_driving" end -- drivetrain fine, nothing ahead, still not moving: wedged or high-centred
	self.Why = W
	-- A vehicle with no powered ground drive at all (helicopter listed as ground, missing wheels or gearbox) that has never
	-- moved is not worth keeping: refund it and bench its dupe at once instead of letting it sit as a dead unit.
	if W == "nodrive" and not self.EverMoved and not self.Stalled then
		self.NoDriveT = self.NoDriveT or Now
		if Now - self.NoDriveT > 8 and self.T and not next(self.T.Wheels or {}) then
			self.Stalled = true
			PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
			local E = self.Entry
			PB.Vehicles.DriveReport(E, 0, "nodrive:" .. self.Id)
			MsgN(string.format("[PB-stall] RECYCLE unit %d %s why=nodrive no powered wheels or tracks; reported against its drive on this map", self.Id, E and E.Name or "?"))
			return self:Recycle()
		end
	elseif W ~= "nodrive" then
		self.NoDriveT = nil
	end
end

--- Drive self-test right after activation (task mobility-2). Under throttle and a turn the vehicle must move 50 u or turn
--- 20 degrees within DRIVE_TEST s. If not: release the parking brake and re-engage gear 1, then try the other steering mode
--- (car / tank); a dupe still without motion is refunded in full and reported to PB.Vehicles.Drive, so after a second such
--- failure its commander stops buying it on this map. Returns true when the unit was removed.
function Unit:SelfTest(Now)
	local Dx, Dy = self.Pos.x - self.TestPos.x, self.Pos.y - self.TestPos.y
	local Turned = math_abs(math_NormalizeAngle(self.Baseplate:GetAngles().y - self.TestYaw))
	if Dx * Dx + Dy * Dy > 50 * 50 or Turned > 20 then
		self.TestUntil = nil
		PB.Vehicles.DriveReport(self.Entry, 1, "unit:" .. self.Id)
		return false
	end
	if Now < self.TestUntil then return false end
	local T, C = self.T, self.Ctrl
	self.TestStage = self.TestStage + 1
	if self.TestStage == 1 then
		if C.SetWireParkingBrake then C:SetWireParkingBrake(T, false) end
		for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", true) end end
		local GB = PB.ACFLink(T, "Gearbox") if IsValid(GB) then GB:TriggerInput("Gear", 1) end
	elseif self.TestStage == 2 then
		C:SetForceCarSteering(not C:GetForceCarSteering())
		self.CanNeutral = T.CanNeutral and not (T.CanSteer or C:GetForceCarSteering())
	else
		self.TestUntil, self.Stalled = nil, true
		PB.Vehicles.DriveReport(self.Entry, 0, "unit:" .. self.Id)
		MsgN(string.format("[PB-stall] BENCH unit %d %s why=selftest no motion under throttle after brake release and both steering modes; refunded (not a stall recycle)",
			self.Id, self.Entry and self.Entry.Name or "?"))
		if IsValid(self.Base) then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
		self:Despawn(0)
		return true
	end
	self.TestPos, self.TestYaw, self.TestUntil = self.Pos, self.Baseplate:GetAngles().y, Now + DRIVE_TEST
	return false
end

--- Does the drivetrain look able to move the vehicle (gearbox, powered wheels, an engine that is on)?
function Unit:DriveOk()
	local T = self.T
	if not T or not IsValid(PB.ACFLink(T, "Gearbox")) or not next(T.Wheels or {}) then return false end
	for Engine in pairs(T.Engines or {}) do
		if IsValid(Engine) and Engine.Active ~= false then return true end
	end
	return false
end

local ObsData = { mask = MASK_SOLID_BRUSHONLY }
--- True when no living player is within 2500 u with a clear line to the vehicle (so a nudge cannot be seen).
function Unit:Unobserved()
	local Pos = self.Pos + UP * 40
	for _, P in ipairs(player.GetAll()) do
		if P:Alive() and P:GetPos():DistToSqr(Pos) < 2500 * 2500 then
			ObsData.start, ObsData.endpos = P:EyePos(), Pos
			if util_TraceLine(ObsData).Fraction > 0.98 then return false end
		end
	end
	return true
end

--- Small physical help for a wedged or upside-down vehicle (callers check Unobserved first): an upward impulse, or a lift of
--- the lower flank to roll it back onto its tracks. Bounded: the ladder uses it a handful of times per unit.
function Unit:Nudge(Upright)
	local BP = self.Baseplate
	local Phys = IsValid(BP) and BP:GetPhysicsObject()
	if not Phys or not IsValid(Phys) then return end
	-- Only the baseplate simulates (parented parts add no physics mass), so an impulse sized by the whole contraption's
	-- mass launched it at 160 x (total / baseplate mass) u/s: bigcity 300 s run m3 saw 4 units hurled 2300-2900 u up
	-- and removed. Sized by what actually moves, capped: at most ~250 u/s.
	local Total = math.min(self.InitialMass or Phys:GetMass(), Phys:GetMass() * 1.6)
	Phys:Wake()
	if Upright then
		local Right = BP:GetRight()
		local Sign = Right.z > 0.1 and -1 or (Right.z < -0.1 and 1 or ((self.Nudges or 0) % 2 == 0 and 1 or -1))
		Phys:ApplyForceOffset(UP * Total * 300, BP:GetPos() + Right * Sign * 120)
	else
		Phys:ApplyForceCenter(UP * Total * 160 + BP:GetForward() * Total * 60)
	end
end

local function StallLog(U, Rung)
	local W = tostring(U.Why)
	Units.StallWhy[W] = (Units.StallWhy[W] or 0) + 1
	local Now = CurTime()
	if Now - Units.StallLogT0 > 3600 then Units.StallLogs, Units.StallLogT0 = 0, Now end -- 300 lines per rolling hour
	Units.StallLogs = Units.StallLogs + 1
	if Units.StallLogs > 300 or U.StuckTotal > 8 then return end -- bounded: a bad map must not flood the console
	local P = U.Pos
	MsgN(string.format("[PB-stall] unit %d %s #%d rung %d why=%s route=%s path=%s speed=%.1f up=%.2f blocker=%s at %d,%d,%d",
		U.Id, U.Entry.Name or "?", U.StuckTotal, Rung, tostring(U.Why), tostring(U.RouteKey), tostring(U.PathWhy), U.Vel:Length() * KMH,
		U.Baseplate:GetUp().z, U.Blocker and U.Blocker.Entry and U.Blocker.Entry.Name or "-", P.x, P.y, P.z))
	if U.Why == "blocked_world" and U.BlockHit then -- what the world probe hit (the geometry behind a recurring choke)
		local E, H = U.BlockEnt, U.BlockHit
		MsgN(string.format("[PB-stall]   hit %s %s at %d,%d,%d nz=%.2f", IsValid(E) and E:GetClass() or "world", IsValid(E) and tostring(E:GetModel()) or "-", H.x, H.y, H.z, U.BlockNz or 0))
	end
end

--- The unstick ladder, one rung per stuck event (2.5 s of wanting to move without moving); it resets after 700 u of progress.
---  1 reverse and turn away   2 remember the spot as bad, give this route up and try another mode   3 a hop if unobserved
---  4 pick a different goal point and start again. The liveness watchdog in Slow stays the last resort.
--- Why: the cause when the caller knows it ("water"); otherwise Classify names it. A water escape used to be relabelled
--- by Classify as "moving" (the vehicle is still driving), which hid 54 water escapes in the live stall log.
function Unit:Unstick(Now, Why)
	self.StuckCount, self.StuckTotal = self.StuckCount + 1, self.StuckTotal + 1
	self.LastStuckT = Now
	if PB.VNav and PB.VNav.Ready then PB.VNav.Wedged(self.Pos, self.Baseplate:GetForward()) end
	self.StuckAnchor = self.StuckAnchor or self.Pos
	self.RouteStuck = true
	local N = self.StuckCount
	if Why then self.Why = Why else self:Classify(Now) end
	-- Third rung (the hop) with no progress since the first stall: a poor mover here. Once per vehicle life, a low mark
	-- (0.1): with the 0.6 prior and a passed spawn test, five stalled vehicles bring the dupe under the roster's 0.35
	-- (0.33) while one stall among good drives does not (0.78) (live: AA15 made 35% of all throttle-without-motion
	-- stalls, passed its spawn drive test and kept being bought).
	if N == 3 and self.Why ~= "water" and not self.DriveNoted and PB.Vehicles and PB.Vehicles.DriveReport then -- water is a routing fault, not the dupe's
		self.DriveNoted = true
		PB.Vehicles.DriveReport(self.Entry, 0.1, "stalls:" .. tostring(self.Id))
	end
	StallLog(self, N)

	if self.Why == "blocked_world" then -- remember where this width wedged against the world (Units.Choke)
		self.ChokeKey = Units.ChokeKey(self.Pos + self.Baseplate:GetForward() * 100)
		Units.Choke:Report(Units.ChokeCtx(self.Footprint), self.ChokeKey, 0, "unit:" .. self.Id)
	end

	self.RecoverTurn = self.RecoverTurn and -self.RecoverTurn or (math_random(0, 1) == 0 and -1 or 1)
	local Back = N <= 1 and 1.6 or 2.4
	-- Two units queued at the same choke: the later id backs off further and waits, so the other gets through.
	for _, O in ipairs(Units.List) do
		if O ~= self and O.Alive and O.Id < self.Id and O.WantsMove and O.Pos and O.Pos:DistToSqr(self.Pos) < 450 * 450
			and not PB.BasesHostile(O.Base, self.Base) then
			Back = Back + 1.5
			self.YieldUntil = Now + Back + 2
			break
		end
	end
	if self.Blocker and self.Blocker.Id and self.Id > self.Blocker.Id and self.BlockT and Now - self.BlockT < 3 then Back = Back + 1.2 end -- the later id gives way for longer
	self.RecoverUntil = Now + Back
	if N >= 2 then
		PB.Nav.MarkBad(self.Pos + self.Baseplate:GetForward() * ((self.Footprint or 150) + 120), 4 + N)
		self.RouteTried[self.RouteKey or "std"] = true
		self:ReportRoute(0)
		self:ReportSpot(0)
	end
	if N == 3 and self:Unobserved() then self:Nudge(false) end
	-- Rungs 1-3 are reflexes inside an attempt; whether the goal is still reachable this way is the reach attempt's call
	-- (it stalls, records the failure and switches tool).
	self.RepathAt = Now + Back + 0.1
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
function Units.DryNear(P)
	local Nav = PB.Nav
	if not (Nav and Nav.Ready) then return nil end
	local N = Nav.Nearest(P)
	if not N or (Nav.Water and Nav.Water[N]) then return nil end
	local Q = Nav.Pos[N]
	if Units.Wet(Q.x, Q.y, Q.z) then return nil end
	return Q + UP * 8
end

--- Puts the last dry spot (else the nearest dry nav node) in front of the rest of the route and holds the repath (a copy: paths can be shared).
function Unit:DryFirst()
	local P = self.Path
	if not (P and P[self.PathIdx or 1]) then return false end
	-- Back to where it last stood dry (it drove in from there); the nearest dry nav node can lie across the water (live: an
	-- SPG went deeper on each of 7 escapes heading for one).
	local D = self.LastDry and (self.LastDry + UP * 8) or Units.DryNear(self.Pos)
	if not D then return false end
	local New = { D }
	for K = self.PathIdx or 1, #P do New[#New + 1] = P[K] end
	self.Path, self.PathIdx, self.RepathAt = New, 1, nil
	return true
end

function Unit:OutOfAmmo()
	local G = self.Gun1
	if not IsValid(G) or not G.Crates then return false end
	for Crate in pairs(G.Crates) do
		if IsValid(Crate) and (Crate.Amount or 0) > 0 then return false end
	end
	return G.State ~= "Loaded"
end

-- Damage attribution: who shot us (lets units react to unseen attackers).
hook.Add("ACF_OnDamageEntity", "PB_Attribution", function(Ent, _, DmgInfo)
	local Victim = Ent.PB_Unit
	if not Victim or not Victim.Alive or not DmgInfo or not DmgInfo.GetInflictor then return end
	local Inf = DmgInfo:GetInflictor()
	local Attacker = IsValid(Inf) and Inf.PB_Unit
	Victim.LastHit = CurTime()
	if Victim.Dormant then Victim:WakeUp("hit") end
	-- Hits from something it cannot see (one shell damages many parts: hits closer than 0.5 s are one) feed BreakContact.
	local HitNow = CurTime()
	if not (Victim.Target and Victim.Target.Visible) and HitNow - (Victim.UnseenLast or -99) > 0.5 then
		if HitNow - (Victim.UnseenLast or -99) > UNSEEN_WINDOW then Victim.UnseenHits = 0 end
		Victim.UnseenHits, Victim.UnseenLast = (Victim.UnseenHits or 0) + 1, HitNow
	end
	Victim.LastDmg = { Type = DmgInfo.GetDamageType and DmgInfo:GetDamageType() or 0, Class = IsValid(Inf) and Inf:GetClass() or "none", Amount = DmgInfo.GetDamage and DmgInfo:GetDamage() or 0, At = CurTime() }
	if Attacker and Attacker ~= Victim then
		Victim.LastAttacker = Attacker
		if Attacker.Pos and Victim.Pos then
			Victim.ThreatDir = (Attacker.Pos - Victim.Pos):GetNormalized()
			Victim.ThreatTime = CurTime()
		end
	elseif DmgInfo.Origin and Victim.Pos then
		Victim.ThreatDir = (DmgInfo.Origin - Victim.Pos):GetNormalized()
		Victim.ThreatTime = CurTime()
	end
end)

-- A destroyed or removed part takes its mass off its unit's health at once (docs/MODEL.md G2).
hook.Add("EntityRemoved", "PB_UnitMass", function(Ent)
	local U = Ent.PB_Unit
	local M = U and Ent.PB_Mass
	if M and U.Alive and U.MassNow then
		U.MassNow = U.MassNow - M
		Ent.PB_Mass = nil
	end
end)

-- Engine damage (fall, crush, world, blast) never passes the ACF hook; keep the biggest recent hit per type for diagnosis.
hook.Add("EntityTakeDamage", "PB_EngineDamage", function(Ent, DmgInfo)
	local Unit = Ent.PB_Unit
	if not Unit or not Unit.Alive then return end
	local T = Unit.EngineDmg or {}
	Unit.EngineDmg = T
	local Type = DmgInfo:GetDamageType()
	T[Type] = (T[Type] or 0) + DmgInfo:GetDamage()
end)

-- Lifecycle ---------------------------------------------------------------------------------------

function Unit:Shutdown()
	if self.Dormant then self:Unfreeze() self.Dormant = false end -- a wreck falls and burns like any other
	self.Alive = false
	if self.Squad and PB.Infantry then PB.Infantry.Attach(self.Squad, nil) end
	self:ReleaseAll()
	if IsValid(self.Ctrl) then
		local T = self.Ctrl:GetTable()
		T.Active = false
		for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", false) end end
		PB.ACFEach(T, "Turrets", function(Turret) Turret:TriggerInput("Active", false) end)
		pcall(self.Ctrl.ProcessGuns, self.Ctrl, T) -- releases fire timers
	end
	Remove(self)
end

function Unit:Die(Why)
	if not self.Alive then return end
	if Why == "removed" and CurTime() - self.Spawned < 12 then -- every part vanished in the first seconds: not a fight, a bad dupe on this server
		MsgN(string.format("[PB-stall] DESPAWN %s why=removed_early age=%.1f s (parts vanished right after spawn; counted against its drive, not bought again after two)",
			tostring(self.Entry.Name), CurTime() - self.Spawned))
		PB.Vehicles.DriveReport(self.Entry, 0, "early:" .. self.Id)
		if IsValid(self.Base) and self.Base.SetPoints then self.Base:SetPoints(self.Base:GetPoints() + (self.Price or 0)) end
	end
	self.DeathWhy = Why or "?"
	self:Shutdown()
	local Killer = self.LastAttacker
	if IsValid(self.Base) and self.Base.PBState then self.Base.PBState.Stats.Lost = self.Base.PBState.Stats.Lost + 1 end
	if Killer and IsValid(Killer.Base) and Killer.Base.PBState then Killer.Base.PBState.Stats.Kills = Killer.Base.PBState.Stats.Kills + 1 end
	if Killer then Killer.Kills = (Killer.Kills or 0) + 1 end
	hook.Run("PB_UnitDied", self, Killer)

	if self.Inserted then return PB.Insert.Release(self, "destroyed") end -- a player's own vehicle: never removed by PB
	local Ents = self.Ents
	local Wreck = PB.CV.WreckTime:GetFloat()
	timer.Simple(Wreck, function() PB.Vehicles.RemoveEnts(Ents) end)
end

function Unit:Despawn(Delay)
	if self.Inserted then return PB.Insert.Release(self, "the AI let it go") end -- a player's own vehicle: never removed by PB
	if self.Alive then self:Shutdown() end
	local Ents = self.Ents
	if (Delay or 0) <= 0 then PB.Vehicles.RemoveEnts(Ents) else timer.Simple(Delay, function() PB.Vehicles.RemoveEnts(Ents) end) end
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

function Unit:CanSleep(Now)
	if not PB.CV.UnitSleep:GetBool() or self.TestUntil or self.Target or self.WantsMove or self.Moving then return false end
	local O = self.Order
	if O and (O.Type == "retreat" or not (self.InHold or self.Arrived)) then return false end
	if Now - (self.ThreatTime or -99) < SLEEP_CALM or Now - (self.LastHit or -99) < SLEEP_CALM then return false end
	if Now < self.RecoverUntil or Now < self.HaltUntil or Now < self.YieldUntil or Now < (self.PeekUntil or 0) then return false end
	if self.FlipTime > 0 then return false end
	return self.Baseplate:WaterLevel() == 0
end

function Unit:Unfreeze()
	for _, E in ipairs(self.Frozen or {}) do
		local Phys = IsValid(E) and E:GetPhysicsObject()
		if Phys and IsValid(Phys) then Phys:EnableMotion(true) Phys:Wake() end
	end
	self.Frozen = nil
end

function Unit:Sleep(Now)
	-- Brakes on and every input released before the controller stops being driven.
	self:ReleaseAll()
	self:Act("Brake", true)
	self.CmdThr, self.CmdTurn = 0, 0
	pcall(self.Ctrl.ProcessDrivetrain, self.Ctrl, self.T)
	local Frozen = {}
	for _, E in ipairs(self.Ents) do
		if IsValid(E) and not IsValid(E:GetParent()) then
			local Phys = E:GetPhysicsObject()
			if IsValid(Phys) and Phys:IsMotionEnabled() then Phys:EnableMotion(false) Frozen[#Frozen + 1] = E end
		end
	end
	self.Frozen = Frozen
	local T = self.T
	for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", false) end end
	self:SetTurrets(false)
	pcall(self.Ctrl.ProcessGuns, self.Ctrl, T) -- releases fire timers
	self.Dormant, self.SleptAt, self.SleepPos, self.CalmSince = true, Now, self.Pos, nil
	self.Moving, self.WantsMove = false, false
	Units.Sleeps = Units.Sleeps + 1
end

function Unit:WakeUp(Why)
	if not self.Dormant then return end
	self.Dormant = false
	if self.Ghost then self.Ghost = false self:Settle() end
	self:Unfreeze()
	local Now = CurTime()
	local T = self.T
	if IsValid(self.Ctrl) and T then
		for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", true) end end
		self:SetTurrets(true)
	end
	self.RestAt = nil
	if self.Reach then self.Reach:Hold(Now - (self.SleptAt or Now)) end -- asleep is not failing to get somewhere
	self.ProgPos, self.ProgT = self.Pos, Now -- nor a stall
	self.NextSlow, self.NextFast, self.NextDrive = Now, Now, Now
	self.SleptTotal = (self.SleptTotal or 0) + (Now - (self.SleptAt or Now))
	Units.Wakes[Why] = (Units.Wakes[Why] or 0) + 1
end

--- The dormant unit's whole think (every SLEEP_SENSE s): still alive, still where it was parked, anything to fight.
function Unit:DormantSlow(Now)
	local BP, C = self.Baseplate, self.Ctrl
	if not IsValid(C) or not IsValid(BP) then return self:Die("removed") end
	local Con = C:CFW_GetContraption()
	if Con and Con.ACF_AllCrewKilled then return self:Die("crew") end
	if not PB.CV.UnitSleep:GetBool() then return self:WakeUp("off") end
	self.Pos = BP:GetPos()
	if self.Pos:DistToSqr(self.SleepPos) > 2500 then return self:WakeUp("moved") end -- picked up, pushed, physgunned
	if self.Ghost and (not PB.CV.GhostTravel:GetBool() or Units.NearestHuman2(self.Pos) < GHOST_NEAR2) then return self:WakeUp("near") end
	self:Sense(Now)
	if self.Target then return self:WakeUp("target") end
	if Now - (self.ThreatTime or -99) < SLEEP_CALM then return self:WakeUp("threat") end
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
function Units.DriveDt(U)
	return ((U.DriveFar or U.DriveIdle) and (U.DriveErr or 180) < LOD_ON_COURSE) and DRIVE_DT_FAR or DRIVE_DT
end

--- Fast lane interval for this vehicle now.
function Units.FastDt(U) return U.DriveFar and FAST_DT_FAR or FAST_DT end

--- Is there water at (X, Y) near height Z (the ground there, or Z when the ground is not found)? Point contents 24 u up.
--- Ground: Z already is the ground height (no ground trace).
-- Map water never moves, so answers are kept per 128 u cell and 256 u layer (bounded: the table is dropped at 4096).
local WetP, WetCache, WetN = Vector(), {}, 0
function Units.Wet(X, Y, Z, Ground)
	if PB.Nav and PB.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end -- dry map: free
	local K = (math.floor(X / 128) * 1024 + math.floor(Y / 128)) * 64 + math.floor(Z / 256)
	local C = WetCache[K]
	if C ~= nil then return C end
	local G = Ground and Z or Units.GroundAt and Units.GroundAt(X, Y, Z) or Z
	WetP:SetUnpacked(X, Y, (G or Z) + 24)
	C = bit.band(util.PointContents(WetP) or 0, CONTENTS_WATER) ~= 0
	if WetN >= 4096 then WetCache, WetN = {}, 0 end
	WetCache[K], WetN = C, WetN + 1
	return C
end
function Units.WetReset() WetCache, WetN = {}, 0 end

function Units.NearestHuman2(Pos)
	local Best = math.huge
	for _, P in ipairs(player.GetHumans()) do
		if P:Alive() then
			local D = P:GetPos():DistToSqr(Pos)
			if D < Best then Best = D end
		end
	end
	return Best
end

--- World ground height under (X, Y) near Z, or nil.
local function GroundAt(X, Y, Z)
	GFrom:SetUnpacked(X, Y, Z + 300)
	GTo:SetUnpacked(X, Y, Z - 900)
	GTr.start, GTr.endpos = GFrom, GTo
	util.TraceLine(GTr)
	return GOut.Hit and GOut.HitPos.z or nil
end
Units.GroundAt = GroundAt

function Unit:CanGhost(Now)
	if not PB.CV.GhostTravel:GetBool() or not PB.CV.UnitSleep:GetBool() then return false end
	if self.TestUntil or self.Target or not self.WantsMove or not self.Order or self.PathPending then return false end
	local P = self.Path
	if not P or self.PathFallback or self.PathWhy == "direct" or not P[self.PathIdx] then return false end
	if Now - (self.ThreatTime or -99) < SLEEP_CALM or Now - (self.LastHit or -99) < SLEEP_CALM then return false end
	if Now < self.RecoverUntil or self.FlipTime > 0 or self.Baseplate:WaterLevel() > 0 then return false end
	return Units.NearestHuman2(self.Pos) > GHOST_FAR2
end

function Unit:StartGhost(Now)
	local Ground = GroundAt(self.Pos.x, self.Pos.y, self.Pos.z)
	if not Ground then self.CalmSince = nil return end
	self.RideH = math_Clamp(self.Pos.z - Ground, 0, 300)
	self:Sleep(Now)
	self:CaptureOffsets()
	self.Ghost, self.GhostPlaced, self.GhostT, self.NextGhost = true, false, Now, Now
	self.WantsMove, self.Why = true, "ghost"
	Units.Ghosts = (Units.Ghosts or 0) + 1
end

--- Every part not riding on a parent moves (physical or not); parented parts follow their parents. Each is kept as an
--- offset in the plate's yaw frame (read once here), so a move writes positions without reading any (docs/MODEL.md G5).
function Unit:CaptureOffsets()
	local BP = self.Baseplate
	local Pv, PYaw = BP:GetPos(), BP:GetAngles().y
	local R = math_rad(-PYaw)
	local C, S = math.cos(R), math.sin(R)
	local Set = {}
	for _, E in ipairs(self.Ents) do
		if IsValid(E) and not IsValid(E:GetParent()) then
			local EP, EA = E:GetPos(), E:GetAngles()
			local Dx, Dy = EP.x - Pv.x, EP.y - Pv.y
			Set[#Set + 1] = { E = E, X = Dx * C - Dy * S, Y = Dx * S + Dy * C, Z = EP.z - Pv.z, P = EA.p, Yaw = EA.y - PYaw, R = EA.r }
		end
	end
	self.GhostSet, self.GhostYaw = Set, PYaw
end

local GAng -- one Angle reused for every ghost write (created on first use)
--- Moves the whole vehicle: plate to (X, Y, Z), turned DYaw degrees about the world vertical through the plate. Parts
--- are placed from their stored offsets (no reads); angles are only written when the heading changed.
function Unit:GhostMove(X, Y, Z, DYaw)
	local Yaw = (self.GhostYaw or 0) + DYaw
	self.GhostYaw = Yaw
	local R = math_rad(Yaw)
	local C, S = math.cos(R), math.sin(R)
	for _, P in ipairs(self.GhostSet or {}) do
		local E = P.E
		if IsValid(E) then
			GPos:SetUnpacked(X + P.X * C - P.Y * S, Y + P.X * S + P.Y * C, Z + P.Z)
			E:SetPos(GPos)
			if DYaw ~= 0 then
				GAng = GAng or _G.Angle()
				GAng.p, GAng.y, GAng.r = P.P, P.Yaw + Yaw, P.R
				E:SetAngles(GAng)
			end
		end
	end
	self.Pos = Vector(X, Y, Z) -- a new Vector: other fields (SpawnPos, ProgPos) may hold the old one
	self.SleepPos = self.Pos
	self.GhostPlaced = true
end

function Unit:GhostStep(Now)
	if not IsValid(self.Baseplate) then return end
	local Dt = math_min(Now - (self.GhostT or Now), 1)
	self.GhostT = Now
	local P = self.Path
	local WP = P and P[self.PathIdx]
	if not WP then return self:GhostArrive() end
	local Pos, Step = self.Pos, GHOST_SPEED * Dt
	local Dx, Dy = WP.x - Pos.x, WP.y - Pos.y
	local Dist = math_sqrt(Dx * Dx + Dy * Dy)
	local NX, NY
	if Dist <= Step then
		NX, NY = WP.x, WP.y
		self.PathIdx = self.PathIdx + 1
	else
		NX, NY = Pos.x + Dx / Dist * Step, Pos.y + Dy / Dist * Step
	end
	-- Turn toward the travel direction at a tank's pace (heading = the plate's yaw, as Unit:Drive steers it).
	local Heading = self.GhostYaw or self.Baseplate:GetForward():Angle().y
	local Turn = GHOST_TURN * Dt
	local DYaw = Dist > 1 and math_Clamp(math_NormalizeAngle(math.deg(math.atan2(Dy, Dx)) - Heading), -Turn, Turn) or 0
	local Ground = GroundAt(NX, NY, Pos.z)
	self:GhostMove(NX, NY, Ground and Ground + self.RideH or Pos.z, DYaw)
	self.GhostDist = (self.GhostDist or 0) + math_min(Dist, Step)
	if not P[self.PathIdx] then return self:GhostArrive() end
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
function Unit:ClearAt(X, Y, Z)
	local G = GroundAt(X, Y, Z)
	if not G then return nil end
	SWet:SetUnpacked(X, Y, G + 24)
	if util.PointContents and bit.band(util.PointContents(SWet) or 0, CONTENTS_WATER) ~= 0 then return nil end
	local Half = math_min(self.HalfW or 80, 200)
	SFrom:SetUnpacked(X, Y, G + 24)
	STo:SetUnpacked(X, Y, G + 30)
	SMins:SetUnpacked(-Half, -Half, 0)
	SMaxs:SetUnpacked(Half, Half, 60)
	SettleTr.start, SettleTr.endpos, SettleTr.mins, SettleTr.maxs = SFrom, STo, SMins, SMaxs
	SettleTr.filter = self.T and self.T.Filter or self.Ents
	util.TraceHull(SettleTr)
	local O = SettleTr.output
	if O.Hit or O.StartSolid then return nil end
	return G
end

--- Puts a ghost back on real ground before it is unfrozen: here, else the last or next route waypoint that is clear.
function Unit:Settle()
	if not self.GhostPlaced or not IsValid(self.Baseplate) then self.GhostSet = nil return end
	self.GhostPlaced = false
	local Pos = self.Pos
	local X, Y = Pos.x, Pos.y
	local G = self:ClearAt(X, Y, Pos.z)
	if not G then
		local P = self.Path or {}
		for _, I in ipairs({ self.PathIdx - 1, self.PathIdx, self.PathIdx - 2, self.PathIdx + 1 }) do
			local W = P[I]
			if W then
				G = self:ClearAt(W.x, W.y, W.z)
				if G then X, Y = W.x, W.y break end
			end
		end
	end
	if not G then
		G = GroundAt(X, Y, Pos.z) or Pos.z - (self.RideH or 0)
		Units.SettleBlind = (Units.SettleBlind or 0) + 1
	end
	self:GhostMove(X, Y, G + (self.RideH or 0) + 6, 0) -- a few units up: it drops onto its suspension, never into the ground
	self.GhostPlaced, self.GhostSet = false, nil
end

-- Break contact ------------------------------------------------------------------------------------
-- Never stand and die: hit UNSEEN_HITS times within UNSEEN_WINDOW s by something it cannot see (a hidden gun, a peeker
-- behind cover), a vehicle pops smoke and moves RELOCATE_DIST sideways to the threat (out of that gun's lane, a little
-- back) onto clear dry ground, and holds there; the commander's next order replaces it. Not while retreating; at most
-- once per RELOCATE_COOLDOWN s.
Units.Relocations = Units.Relocations or 0
function Unit:BreakContact(Now)
	if (self.UnseenHits or 0) < UNSEEN_HITS or Now - (self.UnseenLast or -99) > UNSEEN_WINDOW then return false end
	if Now < (self.NextRelocate or 0) or (self.Order and self.Order.Type == "retreat") then return false end
	if self.Target and self.Target.Visible then return false end
	self.UnseenHits = 0
	if Now >= self.NextSmoke then self.SmokeUntil, self.NextSmoke = Now + 0.4, Now + 30 end
	local Dir = self.ThreatDir
	if not Dir then local A = math_random() * 6.2832 Dir = Vector(math.cos(A), math.sin(A), 0) end
	if self:Sidestep(Dir.x, Dir.y, Now) then
		if PB.Amb and PB.Amb.Bark then PB.Amb.Bark(self.Base, 3) end -- "displacing"
		return true
	end
	return false
end

--- Moves RELOCATE_DIST sideways to the flat direction (Dx, Dy) (a little back from it) onto clear dry ground, either
--- side, as a "relocated" order the commander's next order replaces. At most once per RELOCATE_COOLDOWN s.
function Unit:Sidestep(Dx, Dy, Now)
	if Now < (self.NextRelocate or 0) then return false end
	self.NextRelocate = Now + RELOCATE_COOLDOWN
	local L = math_sqrt(Dx * Dx + Dy * Dy)
	if L < 1e-6 then return false end
	Dx, Dy = Dx / L, Dy / L
	local Px, Py = -Dy, Dx
	local First = math_random() < 0.5 and 1 or -1
	for _, Side in ipairs({ First, -First }) do
		local X = self.Pos.x + Px * Side * RELOCATE_DIST - Dx * 200
		local Y = self.Pos.y + Py * Side * RELOCATE_DIST - Dy * 200
		local G = self:ClearAt(X, Y, self.Pos.z)
		if G then
			local O = self.Order or {}
			self:SetOrder({ Type = O.Type or "defend", Zone = O.Zone, Pos = Vector(X, Y, G), Task = O.Task, Relocated = true })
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

function Unit:Rescue(Now)
	if (self.Rescues or 0) >= RESCUE_MAX or not self.EverMoved or self.FlipTime > 0 then return false end
	if not (PB.CV.UnitSleep:GetBool() and IsValid(self.Baseplate)) then return false end
	if Units.NearestHuman2(self.Pos) < GHOST_NEAR2 then return false end -- never in sight
	local P = self.Path
	if not P then return false end
	local Spot, Ground, Idx
	for _, I in ipairs({ self.PathIdx + 1, self.PathIdx + 2, self.PathIdx, self.PathIdx - 1 }) do
		local W = P[I]
		if W and W:DistToSqr(self.Pos) > RESCUE_MIN2 then
			local G = self:ClearAt(W.x, W.y, W.z)
			if G then Spot, Ground, Idx = W, G, I break end
		end
	end
	if not Spot then return false end
	local Here = GroundAt(self.Pos.x, self.Pos.y, self.Pos.z)
	self.RideH = Here and math_Clamp(self.Pos.z - Here, 0, 300) or self.RideH or 30
	self:Sleep(Now)
	self:CaptureOffsets()
	local Next = P[Idx + 1] or self.Order and self.Order.Pos
	local DYaw = 0
	if Next then DYaw = math_NormalizeAngle(math.deg(math.atan2(Next.y - Spot.y, Next.x - Spot.x)) - (self.GhostYaw or 0)) end
	self:GhostMove(Spot.x, Spot.y, Ground + self.RideH + 6, DYaw)
	self.GhostPlaced, self.GhostSet = false, nil -- placed on clear ground already: no settle needed
	self.PathIdx = Idx
	self:WakeUp("rescue")
	self.Rescues = (self.Rescues or 0) + 1
	self.StuckTime, self.StuckCount, self.StuckAnchor = 0, 0, nil
	self.GoalBest = nil
	Units.Rescued = Units.Rescued + 1
	return true
end

-- Round-robin pump --------------------------------------------------------------------------------

local Cursor = 1

local function Pump(U, Now) -- a named function: a closure per unit per tick was steady garbage (task perf)
	if not U.Activated then
		if Now >= U.ActivateAt then local Done = PB.Sched.Span("unit.activate") U:Activate(Now) Done() end -- rare: one span per unit life
		return
	end
	if U.Dormant then -- parked: one cheap look around a second, nothing else (Unit:DormantSlow); a ghost also travels
		if U.Ghost and Now >= (U.NextGhost or 0) then
			U.NextGhost = Now + GHOST_DT
			U:GhostStep(Now)
		end
		if U.Dormant and Now >= U.NextSlow then
			U.NextSlow = Now + SLEEP_SENSE
			U:DormantSlow(Now)
		end
		return
	end
	local W = Units.Worst
	if Now >= U.NextSlow then
		U.NextSlow = Now + SLOW_DT
		local T0 = SysTime()
		U:Slow(Now)
		local Ms = (SysTime() - T0) * 1000
		if Ms > W.Slow then W.Slow, W.SlowWho = Ms, U.Entry and U.Entry.Name or "?" end
		if not U.Alive then return end
	end
	if Now >= U.NextFast then
		U.NextFast = Now + Units.FastDt(U)
		local T0 = SysTime()
		U:Fast(Now)
		local Ms = (SysTime() - T0) * 1000
		if Ms > W.Fast then W.Fast, W.FastWho = Ms, U.Entry and U.Entry.Name or "?" end
		if not U.Alive then return end
	end
	if Now >= (U.NextDrive or 0) then
		U.NextDrive = Now + Units.DriveDt(U)
		U:DriveStep(Now)
	end
end
-- Worst single Slow/Fast step this map, with the vehicle that paid it (read by the probe; no per-call allocation).
Units.Worst = Units.Worst or {}
for _, K in ipairs({ "Slow", "Fast", "Aim", "Fire", "Drive" }) do
	Units.Worst[K] = Units.Worst[K] or 0
	Units.Worst[K .. "Who"] = Units.Worst[K .. "Who"] or ""
end

PB.Sched.UnitPump = function(Now)
	local List = Units.List
	local N = #List
	if N == 0 then return end

	local Processed = 0
	for _ = 1, N do
		if Cursor > #List then Cursor = 1 end
		local U = List[Cursor]
		Cursor = Cursor + 1
		if U then
			local Ok, Err = pcall(Pump, U, Now)
			if not Ok then
				-- Errors in a window, not a lifetime: one that keeps failing dies, one hit by a rare outside error lives on.
				if Now - (U.ErrorsSince or Now) > 30 then U.Errors, U.ErrorsSince = 0, nil end
				U.ErrorsSince = U.ErrorsSince or Now
				U.Errors = U.Errors + 1
				ErrorNoHaltWithStack("[PB] unit " .. U.Id .. ": " .. tostring(Err) .. "\n")
				if U.Errors >= 5 then U:Die("errors") end
			end
		end
		Processed = Processed + 1
		if Processed >= 1 and not PB.Sched.HasBudget() then break end
	end
end

concommand.Add("pb_clear_units", function(Ply)
	if IsValid(Ply) and not PB.CanEdit(Ply) then return end
	for I = #Units.List, 1, -1 do Units.List[I]:Despawn(0) end
end, nil, "Remove every live PB vehicle (admins).")

-- Render trim: many dupes draw both their physical props and a visual mesh (prop2mesh) over them, so each vehicle is
-- drawn twice. On a vehicle that has a visual mesh, PB stops drawing the parts ACF's autotester says should be invisible
-- (physical props; parented armour props). NoDraw, not ACF's alpha 0: an alpha-0 prop still goes through the
-- translucent pass. Owner render A/B (gm_guadalcanal): hiding PB vehicles took the client from 6.9 to 22.7 FPS.
local TRIM_CLASSES = { prop_physics = true, primitive_shape = true, primitive_ladder = true, primitive_rail_slider = true, primitive_staircase = true }
function Units.Trim(U)
	if not (U.Alive and IsValid(U.Baseplate)) then return 0 end
	local HasMesh = false
	for _, E in ipairs(U.Ents or {}) do if IsValid(E) and E:GetClass() == "sent_prop2mesh" then HasMesh = true break end end
	if not HasMesh then return 0 end
	local N = 0
	for _, E in ipairs(U.Ents or {}) do
		if IsValid(E) and E ~= U.Baseplate and TRIM_CLASSES[E:GetClass()] and not E:GetNoDraw() then
			E:SetNoDraw(true)
			E:DrawShadow(false)
			N = N + 1
		end
	end
	U.Trimmed = N
	Units.TrimmedParts = (Units.TrimmedParts or 0) + N
	return N
end
hook.Add("PB_UnitReady", "PB_RenderTrim", function(U) timer.Simple(1, function() Units.Trim(U) end) end)

-- Distance detail: past LOD_FAR from every human, a PB vehicle stops drawing its small detail parts (bounding radius
-- under LOD_SMALL: bolts, hatches, track bits); its body and visual mesh stay, so it is still seen and fought at any
-- range. Checked once a second per vehicle; parts come back when a player gets close.
local LOD_FAR2, LOD_NEAR2, LOD_SMALL = 4000 * 4000, 3500 * 3500, 25
local function Detail(U, Show)
	for _, E in ipairs(U.Ents or {}) do
		if IsValid(E) and E ~= U.Baseplate and E:GetClass() ~= "sent_prop2mesh" then
			if Show then
				if E.PB_LodHidden then E.PB_LodHidden = nil E:SetNoDraw(false) end
			elseif not E:GetNoDraw() and E:BoundingRadius() < LOD_SMALL then
				E.PB_LodHidden = true
				E:SetNoDraw(true)
			end
		end
	end
	U.LodFar = not Show
end
timer.Create("PB_UnitLod", 1, 0, function()
	local Humans = player.GetHumans()
	if #Humans == 0 then return end
	for _, U in ipairs(Units.List) do
		if U.Alive and U.Pos then
			local Near = math.huge
			for _, P in ipairs(Humans) do Near = math.min(Near, P:GetPos():DistToSqr(U.Pos)) end
			if not U.LodFar and Near > LOD_FAR2 then Detail(U, false)
			elseif U.LodFar and Near < LOD_NEAR2 then Detail(U, true) end
		end
	end
end)
