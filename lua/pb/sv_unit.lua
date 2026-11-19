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

PB.Units = PB.Units or {}
local Units = PB.Units
Units.List = Units.List or {}
Units.NextId = Units.NextId or 0

local Unit = Units.Meta or {}
Unit.__index = Unit
Units.Meta = Unit

local FAST_DT, SLOW_DT = 0.1, 0.5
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
		StuckTime = 0, StuckCount = 0, RecoverUntil = 0, AvoidUntil = 0, AvoidBias = 0, YieldUntil = 0,
		AimOffset = Vector(), AimOffsetTarget = Vector(), NextAimRoll = 0, NextLase = 0, NextMissile = 0,
		SmokeUntil = 0, NextSmoke = 0, HaltUntil = 0, FlipTime = 0, LastHit = 0, KeyParts = {},
	}, Unit)

	for _, Ent in ipairs(Ents) do Ent.PB_Unit = U end
	Units.List[#Units.List + 1] = U
	return U
end

function Unit:Activate()
	-- Pick the controller that is actually wired to a baseplate.
	local Ctrl
	for _, C in ipairs(self.Controllers) do
		if IsValid(C) and IsValid(C.Baseplate) then Ctrl = C break end
	end
	if not Ctrl then
		if CurTime() - self.Spawned > 4 then
			self.Entry.Error = "AIO controller has no baseplate linked"
			return self:Despawn(0)
		end
		return
	end

	self.Ctrl = Ctrl
	local T = Ctrl:GetTable()
	self.T = T
	self.Baseplate = T.Baseplate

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

	for Turret in pairs(T.Turrets or {}) do if IsValid(Turret) then Turret:TriggerInput("Active", true) end end
	for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", true) end end
	if IsValid(T.Gearbox) then T.Gearbox:TriggerInput("Gear", 1) end
	for Gb in pairs(T.GearboxEnds or {}) do if IsValid(Gb) then Gb:TriggerInput("Gear", 1) end end
	for Gb in pairs(T.GearboxIntermediates or {}) do if IsValid(Gb) then Gb:TriggerInput("Gear", 1) end end

	self.CanNeutral = T.CanNeutral and not (T.CanSteer or Ctrl:GetForceCarSteering())
	self.UsesFCS = IsValid(T.TurretComputer) or Ctrl:GetEnableFCS()
	self.Footprint = (PB.Vehicles.Cache[self.Entry.ID] or {}).Footprint or 150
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
	self.Pos = self.Baseplate:GetPos()
	self.Vel = self.Baseplate:GetVelocity()
	hook.Run("PB_UnitReady", self)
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
function Unit:SetOrder(Order)
	self.Order = Order
	self.Arrived = false
	self.InHold = false
	self.StuckCount = 0
	self:Repath()
end

local function Avoidances(U)
	local Avoid = {}
	for _, Base in ipairs(PB.ActiveBases()) do
		if PB.BasesHostile(Base, U.Base) then
			local R = Base:GetExclusion() * 1.1
			Avoid[#Avoid + 1] = { Base:GetPos(), R * R, 25 }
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
	return Avoid
end

function Unit:Repath()
	if not self.Order or not self.Pos then return end
	local Goal = self.Order.Pos
	self.PathPending = true
	PB.Nav.Request(self, self.Pos, Goal, Avoidances(self), function(Path)
		self.PathPending = false
		if not self.Alive then return end
		self.Path = Path or { Goal } -- no graph route: drive straight and let avoidance cope
		self.PathIdx = 1
	end)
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

function Unit:Muzzle()
	local G = self.Gun1
	if IsValid(G) then return G:LocalToWorld(G.Muzzle or vector_origin) end
	return self.Pos + UP * 70
end

--- Line of sight from our muzzle to Point; returns visible, hitEntity.
function Unit:CanSee(Point, TargetCheck)
	TrData.start = self:Muzzle()
	TrData.endpos = Point
	TrData.filter = self.T.Filter
	util_TraceLine(TrData)
	if TrOut.Fraction > 0.97 then return true, nil end
	local Hit = TrOut.Entity
	if IsValid(Hit) and TargetCheck(Hit) then return true, Hit end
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

function Unit:Sense(Now)
	local Range = PB.CV.EngageRange:GetFloat()
	local Range2 = Range * Range
	local MyPos = self.Pos
	local Cands = {}

	for _, O in ipairs(Units.List) do
		if O ~= self and O.Alive and O.Activated and O.Pos and PB.BasesHostile(O.Base, self.Base) and not O.InSafe then
			local D = O.Pos:DistToSqr(MyPos)
			if D < Range2 then Cands[#Cands + 1] = { Unit = O, D = D, Power = O.Power } end
		end
	end
	if PB.Infantry then
		local MyBase = self.Base
		PB.Infantry.EachMember(function(N, Sq)
			if IsValid(N) and PB.BasesHostile(Sq.Base, MyBase) then
				local D = N:GetPos():DistToSqr(MyPos)
				if D < Range2 then Cands[#Cands + 1] = { Npc = N, D = D, Power = 0.2 } end
			end
		end)
	end
	for _, P in ipairs(player.GetAll()) do
		if P:Alive() and P:GetMoveType() ~= MOVETYPE_NOCLIP and TargetHostile(self, P) and not PB.InAnySafeZone(P:GetPos()) then
			local D = P:GetPos():DistToSqr(MyPos)
			if D < Range2 then
				local Veh = P:GetVehicle()
				Cands[#Cands + 1] = { Ply = P, D = D, Power = IsValid(Veh) and 1.2 or 0.4 }
			end
		end
	end

	table.sort(Cands, function(A, B) return A.D < B.D end)

	local Cur = self.Target
	local Best, BestScore = nil, 0
	for I = 1, math_min(#Cands, 6) do
		local C = Cands[I]
		local Point = AimPointFor(self, C)
		local Vis = self:CanSee(Point, function(Hit)
			if C.Unit then return Hit.PB_Unit == C.Unit end
			if C.Npc then return Hit == C.Npc end
			return Hit == C.Ply or Hit == C.Ply:GetVehicle()
				or (Hit.CFW_GetContraption and IsValid(C.Ply:GetVehicle()) and Hit:CFW_GetContraption() == C.Ply:GetVehicle():CFW_GetContraption())
		end)
		local Dist = math_sqrt(C.D)
		local Score = (0.5 + C.Power) / (1 + Dist / 2500) * (Vis and 3 or 0.25)
		local Same = Cur and ((C.Unit and Cur.Unit == C.Unit) or (C.Ply and Cur.Ply == C.Ply) or (C.Npc and Cur.Npc == C.Npc))
		if Same then Score = Score * 1.4 end
		if self.LastAttacker and (C.Unit == self.LastAttacker) and Now - self.LastHit < 6 then Score = Score * 2 end
		if self.Order and self.Order.Zone and IsValid(self.Order.Zone) then
			local ZR = self.Order.Zone:GetRadius() * 1.5
			local TP = C.Unit and C.Unit.Pos or (C.Npc or C.Ply):GetPos()
			if TP:DistToSqr(self.Order.Zone:GetPos()) < ZR * ZR then Score = Score * 1.5 end
		end
		if Score > BestScore then
			Best, BestScore = C, Score
			Best.Visible, Best.Point = Vis, Point
		end
	end

	if Best then
		local Same = Cur and ((Best.Unit and Cur.Unit == Best.Unit) or (Best.Ply and Cur.Ply == Best.Ply) or (Best.Npc and Cur.Npc == Best.Npc))
		if Same then
			Cur.Visible, Cur.Point, Cur.D = Best.Visible, Best.Point, Best.D
			if Best.Visible then Cur.LastSeen = Now end
		else
			Best.Acquired = Now
			Best.LastSeen = Best.Visible and Now or 0
			Best.Part = nil
			self.Target = Best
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

	local T = Muzzle:Distance(Point) / MV
	local Pred = Point
	for _ = 1, 2 do
		Pred = Point + TVel * (T * Lead)
		if not self.UsesFCS then Pred = Pred - MyVel * T end
		T = Muzzle:Distance(Pred) / MV
	end
	if not self.UsesFCS then
		local G = ACF and ACF.Gravity and -ACF.Gravity.z or 600
		Pred = Pred + UP * (0.5 * G * T * T * (1 + T * 0.12)) -- small drag allowance
	end

	-- Human-like dispersion that shrinks as the crew settles on the target.
	if Now >= self.NextAimRoll then
		self.NextAimRoll = Now + 1.2
		local Settle = Now - (Tgt.Acquired or Now)
		local ErrDeg = self.Diff.AimError * (0.35 + 0.65 * math_exp(-Settle / self.Diff.Settle))
		local Dist = Muzzle:Distance(Pred)
		local R = math.tan(math_rad(ErrDeg)) * Dist
		self.AimOffsetTarget = VectorRand() * R
	end
	self.AimOffset = LerpVector(0.25, self.AimOffset, self.AimOffsetTarget)

	self.AimValid = Tgt.Visible
	self.AimPoint = Pred + self.AimOffset
	return self.AimPoint
end

local function Aligned(G, MinDeg, Aim, Dist)
	if not IsValid(G) then return false end
	local Dir = (Aim - G:GetPos()):GetNormalized()
	local Tol = math_max(MinDeg, math_deg(math.atan(70 / math_max(Dist, 1))))
	return G:GetForward():Dot(Dir) > math_cos(math_rad(Tol))
end

function Unit:UpdateFire(Now)
	local Tgt = self.Target
	local Can = Tgt and Tgt.Visible and self.AimValid and not (self.InSafe and PB.CV.SafeZone:GetBool())
		and Now - (Tgt.Acquired or Now) >= self.Diff.Reaction

	-- Friendly-fire veto: the last LOS trace hit a non-hostile PB vehicle.
	if Can then
		TrData.start = self:Muzzle()
		TrData.endpos = self.AimPoint
		TrData.filter = self.T.Filter
		util_TraceLine(TrData)
		local Hit = TrOut.Entity
		if IsValid(Hit) then
			if Hit.PB_Unit and Hit.PB_Unit ~= Tgt.Unit and not PB.BasesHostile(Hit.PB_Unit.Base, self.Base) then Can = false end
			if Hit.PB_Squad and Hit ~= Tgt.Npc and not PB.BasesHostile(Hit.PB_Squad.Base, self.Base) then Can = false end
			if Hit:IsPlayer() and Hit ~= Tgt.Ply and not PB.PlayerHostileTo(Hit, self.Base) then Can = false end
		end
	end

	local Fire1, Fire2, Fire3 = false, false, false
	if Can then
		local Aim = self.AimPoint
		local Dist = self:Muzzle():Distance(Aim)
		Fire1 = Aligned(self.Gun1, 0.6, Aim, Dist)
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
	if Can and IsValid(self.T.TurretComputer) and IsValid(self.Gun1) and Now >= self.NextLase then
		self.NextLase = Now + 1.5
		self.T.HitPos = self.AimPoint
		self.Ctrl:LaseTarget(self.T)
	end
end

-- Driving -----------------------------------------------------------------------------------------

local function Steer(U, Err, Deadband)
	local AbsErr = math_abs(Err)
	local Band = U.Turning and Deadband * 0.4 or Deadband
	if AbsErr <= Band then U.Turning = false return false, false end
	U.Turning = true
	-- Pulse small corrections so brake-steer does not overshoot.
	local Duty = math_Clamp(AbsErr / 25, 0.3, 1)
	U.PWM = U.PWM + Duty
	if U.PWM < 1 then return false, false end
	U.PWM = U.PWM - 1
	return Err > 0, Err < 0
end

function Unit:Drive(Now)
	local W, A, S, D, Brake = false, false, false, false, false
	local BP = self.Baseplate
	local Speed = self.Vel:Length() * KMH
	local Fwd = BP:GetForward()
	local MyYaw = Fwd:Angle().y

	if Now < self.RecoverUntil then
		S = true
		A, D = self.RecoverTurn > 0, self.RecoverTurn < 0
	elseif self.InHold or Now < self.HaltUntil or Now < self.YieldUntil then
		-- Holding: angle the hull toward the threat (armor angling) or just park.
		local Tgt = self.Target
		if Tgt and Tgt.Visible and self.Diff.Angling and Now >= self.HaltUntil then
			local TP = Tgt.Point or self.Pos
			local ToYaw = (TP - self.Pos):Angle().y
			local Off = self.Traits.Angle
			local E1 = math_NormalizeAngle(ToYaw + Off - MyYaw)
			local E2 = math_NormalizeAngle(ToYaw - Off - MyYaw)
			local Err = math_abs(E1) < math_abs(E2) and E1 or E2
			A, D = Steer(self, Err, 12)
			if self.CanNeutral then W = false else W = A or D end
			Brake = not (A or D)
		else
			Brake = true
		end
	else
		local WP = self:Waypoint()
		if not WP then
			Brake = true
		else
			local To = WP - self.Pos
			To.z = 0
			local Dist = To:Length()
			local Last = self.PathIdx >= #self.Path

			local Reach = math_max(220, self.Footprint * 0.8)
			if Dist < Reach then
				if Last then
					self.Arrived = true
					self.InHold = (self.Order and self.Order.Type ~= "retreat")
				else
					self.PathIdx = self.PathIdx + 1
				end
			end

			local Yaw = To:Angle().y
			if Now < self.AvoidUntil then Yaw = Yaw + self.AvoidBias end
			local Err = math_NormalizeAngle(Yaw - MyYaw)
			local AbsErr = math_abs(Err)

			if AbsErr > 55 then
				A, D = Err > 0, Err < 0
				W = not self.CanNeutral -- neutral steer pivots in place; others need throttle
				if Speed > 18 then W, Brake = false, true end
			else
				A, D = Steer(self, Err, 7)
				W = true
				local Cap = (Last and Dist < 700) and 12 or (AbsErr > 25 and 18 or 999)
				if Speed > Cap then W = false end
				if Speed > Cap * 1.8 then Brake = true end
			end
			self.WantsMove = W or A or D
		end
	end

	if not (W or A or D or S) then self.WantsMove = false end

	self:Act("MoveForward", W)
	self:Act("MoveBack", S)
	self:Act("TurnLeft", A)
	self:Act("TurnRight", D)
	self:Act("Brake", Brake)
end

-- Fast / slow ticks -------------------------------------------------------------------------------

function Unit:Fast(Now)
	local BP, C = self.Baseplate, self.Ctrl
	if not IsValid(BP) or not IsValid(C) then return self:Die() end -- removed mid-run; Slow checks the same
	self.Pos = BP:GetPos()
	self.Vel = BP:GetVelocity()

	local T = self.T
	local Aim = self:ComputeAim(Now)
	T.HitPos = Aim
	C:ProcessTurrets(T, Aim)

	self:UpdateFire(Now)
	if Now >= (self.GunsOffUntil or 0) then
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
	if IsValid(T.GuidanceComputer) then C:ProcessGuidance(T) end

	self:Drive(Now)
	C:ProcessDrivetrain(T)

	if Now >= (self.NextShift or 0) then
		self.NextShift = Now + math_max(0.25, (C:GetShiftTime() or 500) / 1000)
		C:ProcessDrivetrainLowFreq(T)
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
local ProbeData = { output = ProbeOut, mask = MASK_SOLID }

function Unit:Slow(Now)
	-- Death / disable checks.
	if not IsValid(self.Ctrl) or not IsValid(self.Baseplate) then return self:Die() end
	local Con = self.Ctrl:CFW_GetContraption()
	if Con and Con.ACF_AllCrewKilled then return self:Die() end

	local Mass = 0
	for _, Ent in ipairs(self.Ents) do
		if IsValid(Ent) then
			local Phys = Ent:GetPhysicsObject()
			if IsValid(Phys) then Mass = Mass + Phys:GetMass() end
		end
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
	if self.Health < 0.2 then return self:Die() end

	if self.Baseplate:GetUp().z < 0.25 then
		self.FlipTime = self.FlipTime + SLOW_DT
		if self.FlipTime > 6 then return self:Die() end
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
	if Order and Order.Type == "retreat" and self.InSafe and self.Pos:DistToSqr(self.Base:GetPos()) < (self.Base:GetExclusion() * 0.6) ^ 2 then
		return self:Recycle()
	end

	-- Stuck detection & recovery.
	local Speed = self.Vel:Length() * KMH
	if self.WantsMove and Now >= self.RecoverUntil and Speed < 2 then
		self.StuckTime = self.StuckTime + SLOW_DT
		if self.StuckTime > 2.5 then
			self.StuckTime = 0
			self.StuckCount = self.StuckCount + 1
			self.RecoverUntil = Now + 1.6
			self.RecoverTurn = math_random(0, 1) == 0 and -1 or 1
			if self.StuckCount >= 4 and self.Order then
				-- Give up on this route; nudge the goal and repath.
				self.Order.Pos = self.Order.Pos + VectorRand() * Vector(600, 600, 0)
				self.StuckCount = 0
			end
			timer.Simple(1.7, function() if self.Alive then self:Repath() end end)
		end
	else
		self.StuckTime = 0
	end

	-- Liveness watchdog, the last rung of the unstuck ladder: a unit that wants to move but has gone nowhere for a long
	-- time (immobilised by damage, wedged, bad dupe) is recycled for a refund so its base can field a working vehicle.
	if not self.ProgPos or self.Pos:DistToSqr(self.ProgPos) > 300 * 300 or not self.WantsMove then
		if self.ProgPos and self.WantsMove then self.EverMoved = true end
		self.ProgPos, self.ProgT = self.Pos, Now
	elseif Now - self.ProgT > (self.EverMoved and 45 or 15) then -- a vehicle that never moved at all is judged sooner
		PB.Units.Recycled = (PB.Units.Recycled or 0) + 1
		self.Stalled = true
		local E = self.Entry
		if E then
			E.Stalls = (E.Stalls or 0) + 1
			if E.Stalls >= 2 then E.Immobile = true end -- pack metadata can be wrong (a helicopter listed as Tracked): trust behaviour
		end
		return self:Recycle()
	end

	-- Obstacle probe ahead (hull trace scaled to speed and footprint).
	if self.WantsMove and Now >= self.AvoidUntil then
		local Fwd = self.Baseplate:GetForward()
		local Len = 220 + self.Vel:Length() * 0.8
		local Half = math_min(self.Footprint * 0.5, 120)
		ProbeData.start = self.Pos + UP * 60
		ProbeData.endpos = ProbeData.start + Fwd * Len
		ProbeData.mins, ProbeData.maxs = Vector(-8, -Half, 0), Vector(8, Half, 60)
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		if ProbeOut.Hit and ProbeOut.HitNormal.z < 0.7 then
			local Ent = ProbeOut.Entity
			local Friendly = IsValid(Ent) and Ent.PB_Unit and not PB.BasesHostile(Ent.PB_Unit.Base, self.Base)
			if Friendly and Ent.PB_Unit.Id < self.Id then
				self.YieldUntil = Now + 1.0 -- lower id has right of way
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
		ProbeData.mins, ProbeData.maxs = Vector(-30, -30, 0), Vector(30, 30, 40)
		ProbeData.filter = self.T.Filter
		util_TraceHull(ProbeData)
		if not ProbeOut.Hit then self.PathIdx = self.PathIdx + 1 end
	end

	-- A held position is re-evaluated when the commander changes orders; leave hold if pushed off.
	if self.InHold and self.Order and self.Order.Pos:DistToSqr(self.Pos) > 900 * 900 then
		self.InHold = false
		self:Repath()
	end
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
	self.Alive = false
	if self.Squad and PB.Infantry then PB.Infantry.Attach(self.Squad, nil) end
	self:ReleaseAll()
	if IsValid(self.Ctrl) then
		local T = self.Ctrl:GetTable()
		T.Active = false
		for Engine in pairs(T.Engines or {}) do if IsValid(Engine) then Engine:TriggerInput("Active", false) end end
		for Turret in pairs(T.Turrets or {}) do if IsValid(Turret) then Turret:TriggerInput("Active", false) end end
		pcall(self.Ctrl.ProcessGuns, self.Ctrl, T) -- releases fire timers
	end
	Remove(self)
end

function Unit:Die()
	if not self.Alive then return end
	self:Shutdown()
	local Killer = self.LastAttacker
	if IsValid(self.Base) and self.Base.PBState then self.Base.PBState.Stats.Lost = self.Base.PBState.Stats.Lost + 1 end
	if Killer and IsValid(Killer.Base) and Killer.Base.PBState then Killer.Base.PBState.Stats.Kills = Killer.Base.PBState.Stats.Kills + 1 end
	if Killer then Killer.Kills = (Killer.Kills or 0) + 1 end
	hook.Run("PB_UnitDied", self, Killer)

	local Ents = self.Ents
	local Wreck = PB.CV.WreckTime:GetFloat()
	timer.Simple(Wreck, function() PB.Vehicles.RemoveEnts(Ents) end)
end

function Unit:Despawn(Delay)
	if self.Alive then self:Shutdown() end
	local Ents = self.Ents
	if (Delay or 0) <= 0 then PB.Vehicles.RemoveEnts(Ents) else timer.Simple(Delay, function() PB.Vehicles.RemoveEnts(Ents) end) end
end

function Unit:Recycle()
	if IsValid(self.Base) then
		self.Base:SetPoints(self.Base:GetPoints() + self.Price * 0.6 * math_Clamp(self.Health, 0, 1))
	end
	hook.Run("PB_UnitRecycled", self)
	self:Despawn(0)
end

-- Round-robin pump --------------------------------------------------------------------------------

local Cursor = 1

local function Pump(U, Now) -- a named function: a closure per unit per tick was steady garbage (task perf)
	if not U.Activated then
		if Now >= U.ActivateAt then local Done = PB.Sched.Span("unit.activate") U:Activate() Done() end -- rare: one span per unit life
		return
	end
	if Now >= U.NextSlow then
		U.NextSlow = Now + SLOW_DT
		U:Slow(Now)
		if not U.Alive then return end
	end
	if Now >= U.NextFast then
		U.NextFast = Now + FAST_DT
		U:Fast(Now)
	end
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
				U.Errors = U.Errors + 1
				ErrorNoHaltWithStack("[PB] unit " .. U.Id .. ": " .. tostring(Err) .. "\n")
				if U.Errors >= 5 then U:Die() end
			end
		end
		Processed = Processed + 1
		if Processed >= 1 and not PB.Sched.HasBudget() then break end
	end
end

concommand.Add("pb_clear_units", function(Ply)
	if IsValid(Ply) and not PB.CanEdit(Ply) then return end
	for I = #Units.List, 1, -1 do Units.List[I]:Despawn(0) end
end)
