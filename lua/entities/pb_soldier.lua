-- PB soldier: a lightweight NextBot replacing HL2 engine NPCs for PB infantry (pb_infantry_engine 1, docs/SOLDIER.md).
-- HL2 NPCs pay for engine schedules, sensing, squad slots and an N x N relationship table, and leave server-side
-- ragdolls. This bot runs PB's own small brain: a 2 Hz target scan (nearest few candidates get a line-of-sight trace),
-- navmesh path following recomputed only when the goal changes, hitscan bursts with a friendly-fire line check, and a
-- client-side ragdoll on death. It answers the NPC methods PB's squad brain uses (SetLastPosition, SetSchedule,
-- IsCurrentSchedule, GetEnemy, AddEntityRelationship, Give, SelectWeapon, SetCurrentWeaponProficiency, GetActiveWeapon).
AddCSLuaFile()

ENT.Base = "base_nextbot"
ENT.Type = "nextbot"
ENT.PrintName = "PB Soldier"
ENT.Spawnable = false
ENT.AutomaticFrameAdvance = true

if CLIENT then return end

local SysTime, CurTime, IsValid, math_random = SysTime, CurTime, IsValid, math.random
local SCAN_EVERY, VIEW_RANGE2, LOS_CHECKS = 0.5, 3200 * 3200, 3
local EYE = Vector(0, 0, 60)

-- Weapon table: world model, damage per bullet, bullets per shot, seconds between shots, burst length, spread.
local WEAPONS = {
	weapon_smg1    = { Model = "models/weapons/w_smg1.mdl",    Dmg = 5,  Num = 1, Gap = 0.09, Burst = 5, Spread = 0.05, Act = "smg" },
	weapon_ar2     = { Model = "models/weapons/w_irifle.mdl",  Dmg = 8,  Num = 1, Gap = 0.11, Burst = 4, Spread = 0.035, Act = "ar2" },
	weapon_shotgun = { Model = "models/weapons/w_shotgun.mdl", Dmg = 6,  Num = 7, Gap = 0.9,  Burst = 1, Spread = 0.09, Act = "shotgun" },
	weapon_pistol  = { Model = "models/weapons/w_pistol.mdl",  Dmg = 6,  Num = 1, Gap = 0.35, Burst = 3, Spread = 0.04, Act = "pistol" },
	weapon_rpg     = { Model = "models/weapons/w_rocket_launcher.mdl", Dmg = 0, Num = 0, Gap = 9, Burst = 0, Spread = 0, Act = "rpg" },
}
local DEFAULT_WEAPON = "weapon_smg1"
local PROF_SPREAD = { [0] = 2, [1] = 1.6, [2] = 1.25, [3] = 1, [4] = 0.8 } -- WEAPON_PROFICIENCY_* -> spread multiplier

function ENT:Initialize()
	self:SetModel(self.PBModel or "models/combine_soldier.mdl")
	self:SetHealth(self.PBHealth or 50)
	self:SetCollisionBounds(Vector(-13, -13, 0), Vector(13, 13, 72))
	self.loco:SetStepHeight(20)
	self.loco:SetJumpHeight(40)
	self.loco:SetDeathDropHeight(400)
	self.loco:SetAcceleration(600)
	self.loco:SetDeceleration(900)
	self.Rel = {}
	self.NextScan, self.NextShot, self.BurstLeft, self.SpreadMul = 0, 0, 0, 1
	self:SelectWeapon(self.PBWeapon or DEFAULT_WEAPON)
end

-- NPC compatibility ---------------------------------------------------------------------------------------------------

function ENT:SetLastPosition(Pos) self.PBGoalPos = Pos end
function ENT:SetSchedule(S)
	if not self.PBGoalPos then return end
	self.Goal, self.GoalRun, self.GoalChanged, self.PBSched = self.PBGoalPos, S == SCHED_FORCED_GO_RUN, true, S
end
function ENT:IsCurrentSchedule(S) return self.Goal ~= nil and self.PBSched == S end
function ENT:GetEnemy() return self.Enemy end
function ENT:SetEnemy(E) self.Enemy = E end
function ENT:AddEntityRelationship(E, Disp) self.Rel[E] = Disp end
function ENT:Disposition(E) return self.Rel[E] or D_NU end
function ENT:SetCurrentWeaponProficiency(P) self.SpreadMul = PROF_SPREAD[P] or 1 end
function ENT:GetActiveWeapon() return self.WeaponEnt or NULL end
function ENT:Give(Class) self.Weapons = self.Weapons or {} self.Weapons[Class] = true return NULL end
function ENT:SelectWeapon(Class)
	local W = WEAPONS[Class] or WEAPONS[DEFAULT_WEAPON]
	self.WeaponClass, self.Wep = WEAPONS[Class] and Class or DEFAULT_WEAPON, W
	if not IsValid(self.WeaponEnt) then
		local P = ents.Create("prop_dynamic")
		if not IsValid(P) then return end
		P:SetModel(W.Model)
		P:SetParent(self)
		P:AddEffects(EF_BONEMERGE)
		P:SetSolid(SOLID_NONE)
		P:Spawn()
		self.WeaponEnt = P
		self:DeleteOnRemove(P)
	else
		self.WeaponEnt:SetModel(W.Model)
	end
	-- GetClass on the visual returns prop_dynamic; PB's AT code reads the launcher through this field instead.
	self.WeaponEnt.PB_WeaponClass = self.WeaponClass
end

-- Targets -------------------------------------------------------------------------------------------------------------

local LosTr = { mask = MASK_SHOT, output = {} }
local function Visible(Self, Pos, Ent)
	LosTr.start, LosTr.endpos, LosTr.filter = Self:GetPos() + EYE, Pos, Self
	util.TraceLine(LosTr)
	local O = LosTr.output
	return O.Fraction > 0.97 or O.Entity == Ent or (IsValid(O.Entity) and O.Entity.PB_Unit and O.Entity.PB_Unit == Ent.PB_Unit and Ent.PB_Unit ~= nil)
end

--- Candidates: hostile PB soldiers and vehicles, and hostile players, nearest first; only the nearest LOS_CHECKS get a trace.
local Cands, CandD = {}, {}
local function ByDist(A, B) return CandD[A] < CandD[B] end
function ENT:Scan()
	local Base, Here = self.PB_Base, self:GetPos()
	local N = 0
	for I = #Cands, 1, -1 do Cands[I] = nil end
	local function Add(E, Pos)
		local D = Here:DistToSqr(Pos)
		if D < VIEW_RANGE2 then N = N + 1 Cands[N], CandD[E] = E, D end
	end
	local Inf = PB.Infantry
	for _, S in ipairs(Inf and Inf.Squads or {}) do
		if PB.BasesHostile(S.Base, Base) then
			for _, M in ipairs(S.Members) do if IsValid(M) and M:Health() > 0 then Add(M, M:GetPos()) end end
		end
	end
	for _, U in ipairs(PB.Units and PB.Units.All() or {}) do
		if U.Alive and U.Activated and U.Pos and PB.BasesHostile(U.Base, Base) and IsValid(U.Baseplate) then Add(U.Baseplate, U.Pos) end
	end
	for _, P in ipairs(player.GetAll()) do
		if P:Alive() and (self.Rel[P] == D_HT or PB.PlayerHostileTo(P, Base)) then Add(P, P:GetPos()) end
	end
	table.sort(Cands, ByDist)
	for I = 1, math.min(N, LOS_CHECKS) do
		local E = Cands[I]
		local Aim = E:IsPlayer() and E:EyePos() or E:WorldSpaceCenter()
		if Visible(self, Aim, E) then self.Enemy = E return end
	end
	self.Enemy = nil
end

-- Fire ----------------------------------------------------------------------------------------------------------------

local Bullet = { Num = 1, Tracer = 2, TracerName = "Tracer", Force = 2, Spread = Vector() }
local FFTr = { mask = MASK_SHOT, output = {} }
function ENT:Shoot(Now)
	local E, W = self.Enemy, self.Wep
	if not (IsValid(E) and W and W.Num > 0) then return end
	if Now < self.NextShot then return end
	local Src = self:GetPos() + EYE
	local Aim = (E:IsPlayer() and E:EyePos() or E:WorldSpaceCenter()) - Src
	-- Never fire through an ally (soldier, PB vehicle) or a friendly player standing in the line.
	FFTr.start, FFTr.endpos, FFTr.filter = Src, Src + Aim, self
	util.TraceLine(FFTr)
	local H = FFTr.output.Entity
	if IsValid(H) and H ~= E then
		local HB = H.PB_Squad and H.PB_Squad.Base or (H.PB_Unit and H.PB_Unit.Base)
		if HB and not PB.BasesHostile(HB, self.PB_Base) then self.NextShot = Now + 0.4 return end
		if H:IsPlayer() and not PB.PlayerHostileTo(H, self.PB_Base) then self.NextShot = Now + 0.4 return end
	end
	self.loco:FaceTowards(E:GetPos())
	local S = W.Spread * self.SpreadMul
	Bullet.Src, Bullet.Dir, Bullet.Damage, Bullet.Num, Bullet.Attacker = Src, Aim:GetNormalized(), W.Dmg, W.Num, self
	Bullet.Spread:SetUnpacked(S, S, 0)
	self:FireBullets(Bullet)
	self:EmitSound(W.Act == "shotgun" and "Weapon_Shotgun.NPC_Single" or (W.Act == "ar2" and "Weapon_AR2.NPC_Single" or (W.Act == "pistol" and "Weapon_Pistol.NPC_Single" or "Weapon_SMG1.NPC_Single")), 80)
	self.BurstLeft = self.BurstLeft - 1
	if self.BurstLeft <= 0 then
		self.BurstLeft = W.Burst
		self.NextShot = Now + W.Gap * W.Burst * (1.5 + math_random())
	else
		self.NextShot = Now + W.Gap
	end
end

function ENT:Think()
	local Now = CurTime()
	if Now >= self.NextScan then
		self.NextScan = Now + SCAN_EVERY * (0.8 + math_random() * 0.4)
		self:Scan()
	end
	if self.Enemy then self:Shoot(Now) end
	self:NextThink(Now + 0.05)
	return true
end

-- Movement ------------------------------------------------------------------------------------------------------------

local function Act(Self, Moving)
	local Want = Moving and (Self.GoalRun and ACT_RUN or ACT_WALK) or (Self.Enemy and ACT_IDLE_ANGRY or ACT_IDLE)
	if Self.CurAct == Want then return end
	Self.CurAct = Want
	if Self:SelectWeightedSequence(Want) < 0 then Want = Moving and ACT_RUN or ACT_IDLE end
	Self:StartActivity(Want)
end

function ENT:RunBehaviour()
	while true do
		if self.Goal and not navmesh.IsLoaded() then
			-- No navmesh on this map: steer straight at the goal (PB never asks anyone to generate one).
			self.loco:SetDesiredSpeed(self.GoalRun and 230 or 110)
			Act(self, true)
			local Started = CurTime()
			while self.Goal and self:GetPos():DistToSqr(self.Goal) > 90 * 90 and CurTime() - Started < 40 do
				if self.GoalChanged then self.GoalChanged = false Started = CurTime() end
				self.loco:Approach(self.Goal, 1)
				self.loco:FaceTowards(self.Goal)
				if self.loco:IsStuck() then self:HandleStuck() break end
				coroutine.yield()
			end
			self.Goal = nil
			Act(self, false)
		elseif self.Goal and not (self.Enemy and self.HoldWhenEngaged) then
			local Path = Path("Follow")
			Path:SetMinLookAheadDistance(120)
			Path:SetGoalTolerance(70)
			Path:Compute(self, self.Goal)
			self.GoalChanged = false
			self.loco:SetDesiredSpeed(self.GoalRun and 230 or 110)
			Act(self, true)
			local Started = CurTime()
			while Path:IsValid() and self.Goal do
				if self.GoalChanged then
					self.GoalChanged = false
					Path:Compute(self, self.Goal)
					self.loco:SetDesiredSpeed(self.GoalRun and 230 or 110)
				end
				Path:Update(self)
				if self.loco:IsStuck() then self:HandleStuck() break end
				if CurTime() - Started > 60 then break end
				coroutine.yield()
			end
			if not Path:IsValid() or self.Goal and self:GetPos():DistToSqr(self.Goal) < 100 * 100 then self.Goal = nil end
			Act(self, false)
		else
			Act(self, false)
			coroutine.wait(0.3)
		end
	end
end

function ENT:HandleStuck()
	self.loco:ClearStuck()
	self:SetPos(self:GetPos() + Vector(math_random(-40, 40), math_random(-40, 40), 16))
end

-- Death: no server ragdoll (the client builds its own, which cl_hud caps), and the NPC hooks PB listens to still run.
function ENT:OnKilled(Dmg)
	hook.Run("OnNPCKilled", self, Dmg:GetAttacker(), Dmg:GetInflictor())
	self:BecomeRagdollOnClient()
	SafeRemoveEntityDelayed(self, 0.2)
end
