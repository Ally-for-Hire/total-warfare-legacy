-- PB soldier: a lightweight NextBot replacing HL2 engine NPCs for PB infantry (pb_infantry_engine 1, dev/docs/SOLDIER.md).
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

-- The weapon is drawn by the client: a clientside model bonemerged onto the soldier, drawn right after the body (its bones
-- are set up then). A server prop_dynamic bonemerge was valid, parented and merged on the server (live anims probe), yet
-- clients drew it floating at the soldier's origin with zero angles. The server only names the model (NW2 "PBWep").
if CLIENT then
	function ENT:Draw()
		self:DrawModel()
		local wepModel = self:GetNW2String("PBWep", "")
		local wep = self.PB_Wep
		if wepModel == "" then
			if IsValid(wep) then wep:Remove() self.PB_Wep = nil end
			return
		end
		if not IsValid(wep) or wep.PB_Mdl ~= wepModel then
			if IsValid(wep) then wep:Remove() end
			wep = ClientsideModel(wepModel, RENDERGROUP_OPAQUE)
			if not IsValid(wep) then return end
			wep:SetParent(self)
			wep:AddEffects(EF_BONEMERGE)
			wep:SetNoDraw(true)
			wep.PB_Mdl = wepModel
			self.PB_Wep = wep
		end
		wep:DrawModel()
	end
	function ENT:OnRemove()
		if IsValid(self.PB_Wep) then self.PB_Wep:Remove() end
	end
	-- Client-side corpses of PB soldiers (servers without server ragdolls; both infantry engines mark theirs with NWBool
	-- PB_Inf): the server's rule (sv_infantry.lua CORPSE_TIME, MAX_CORPSES), so a long war does not pile up ragdolls
	-- that cost every client frames.
	local CLIENT_CORPSE_TIME, CLIENT_MAX_CORPSES = 8, 6
	local Corpses = {}
	hook.Add("CreateClientsideRagdoll", "PB_Corpses", function(owner, rag)
		if not (IsValid(owner) and IsValid(rag) and owner:GetNWBool("PB_Inf", false)) then return end
		for i = #Corpses, 1, -1 do if not IsValid(Corpses[i]) then table.remove(Corpses, i) end end
		Corpses[#Corpses + 1] = rag
		while #Corpses > CLIENT_MAX_CORPSES do
			local old = table.remove(Corpses, 1)
			if IsValid(old) then old:Remove() end
		end
		timer.Simple(CLIENT_CORPSE_TIME, function() if IsValid(rag) then rag:Remove() end end)
	end)
	return
end

local SysTime, CurTime, IsValid, math_random = SysTime, CurTime, IsValid, math.random
local SCAN_EVERY, LOS_CHECKS = 0.5, 3
local FAKE_WALK_DT, WALK_SPEED, RUN_SPEED, FACE_AHEAD = 0.2, 110, 230, 60 -- faked walk: think rate (s), speeds (u/s)
-- Animation and the engine's NextBot movement are server-side: a soldier nobody can see is neither animated nor moved
-- by the engine (it walks a faked path, ENT:FakeWalk). Watched = within WATCH_NEAR of a human, or within ANIM_VIEW and
-- either within ANIM_NEAR or inside the human's view cone (half-angle acos(ANIM_VIEW_COS)), with no world brush
-- between (one trace; PB.HumanSees in sv_fakedrive.lua).
local WATCH_NEAR2, ANIM_NEAR2, ANIM_VIEW2, ANIM_VIEW_COS = 2500 * 2500, 5000 * 5000, 25000 * 25000, 0.5
local EYE = Vector(0, 0, 60)

-- Weapon table: world model, damage per bullet, bullets per shot, seconds between shots, burst length, spread. How far
-- the soldier looks is the infantry code's one table (ENT:ViewRange).
local WEAPONS = {
	weapon_smg1    = { Model = "models/weapons/w_smg1.mdl",    Dmg = 5,  Num = 1, Gap = 0.09, Burst = 5, Spread = 0.05, Act = "smg" },
	weapon_ar2     = { Model = "models/weapons/w_irifle.mdl",  Dmg = 8,  Num = 1, Gap = 0.11, Burst = 4, Spread = 0.035, Act = "ar2" },
	weapon_shotgun = { Model = "models/weapons/w_shotgun.mdl", Dmg = 6,  Num = 7, Gap = 0.9,  Burst = 1, Spread = 0.09, Act = "shotgun" },
	weapon_pistol  = { Model = "models/weapons/w_pistol.mdl",  Dmg = 6,  Num = 1, Gap = 0.35, Burst = 3, Spread = 0.04, Act = "pistol" },
	weapon_rpg     = { Model = "models/weapons/w_rocket_launcher.mdl", Dmg = 0, Num = 0, Gap = 9, Burst = 0, Spread = 0, Act = "rpg" },
}
local DEFAULT_WEAPON = "weapon_smg1"
for _, weaponDef in pairs(WEAPONS) do util.PrecacheModel(weaponDef.Model) end
local PROF_SPREAD = { [0] = 2, [1] = 1.6, [2] = 1.25, [3] = 1, [4] = 0.8 } -- WEAPON_PROFICIENCY_* -> spread multiplier

--- True when some living human could see Pos (near, or far but in front of them).
local function Watched(pos)
	-- PB.WatchAll: test runs with no human (selftest --watch-all) judge every soldier's animation
	return PB.WatchAll or PB.HumanSees(pos.x, pos.y, pos.z + 48, WATCH_NEAR2, ANIM_VIEW2, ANIM_VIEW_COS, ANIM_NEAR2)
end
PB.SoldierWatched = Watched

function ENT:Initialize()
	self:SetModel(self.PBModel or "models/combine_soldier.mdl")
	self:SetHealth(self.PBHealth or 50)
	self:SetCollisionBounds(Vector(-13, -13, 0), Vector(13, 13, 72))
	-- Aim pose parameters of this model (HL2 humans: aim_yaw, aim_pitch), with their ranges; -1 when it has none.
	self.AimYaw, self.AimPitch = self:LookupPoseParameter("aim_yaw"), self:LookupPoseParameter("aim_pitch")
	if self.AimYaw >= 0 then self.AimYawMin, self.AimYawMax = self:GetPoseParameterRange(self.AimYaw) end
	if self.AimPitch >= 0 then self.AimPitchMin, self.AimPitchMax = self:GetPoseParameterRange(self.AimPitch) end
	-- A physics shadow that follows the bot: ACF deals damage only to entities with a physics object (ACF.Check), so
	-- without it every ACF round and blast hit a soldier and did nothing. Locomotion is unchanged (the shadow follows).
	self:PhysicsInitShadow(false, false)
	self.loco:SetStepHeight(20)
	self.loco:SetJumpHeight(40)
	self.loco:SetDeathDropHeight(400)
	self.loco:SetAcceleration(600)
	self.loco:SetDeceleration(900)
	self.Rel = {}
	self.NextScan, self.NextShot, self.BurstLeft, self.SpreadMul = 0, 0, 0, 1
	self:SelectWeapon(self.PBWeapon or DEFAULT_WEAPON)
	-- Standing in its stance from the first frame: until its first think (an idle soldier thinks twice a second) a new
	-- soldier showed the model's reference T-pose.
	local idle = self:PickAnims().idle
	self.CurAct = idle
	self:StartActivity(idle)
end

-- NPC compatibility ---------------------------------------------------------------------------------------------------

function ENT:SetLastPosition(pos) self.PBGoalPos = pos end
function ENT:SetSchedule(sched)
	if not self.PBGoalPos then return end
	self.Goal, self.GoalRun, self.GoalChanged, self.PBSched = self.PBGoalPos, sched == SCHED_FORCED_GO_RUN, true, sched
end
function ENT:IsCurrentSchedule(sched) return self.Goal ~= nil and self.PBSched == sched end
function ENT:GetEnemy() return self.Enemy end
function ENT:SetEnemy(enemy) self.Enemy = enemy if enemy then self:NextThink(CurTime()) end end -- react now, not at the next scan
function ENT:AddEntityRelationship(ent, disp) self.Rel[ent] = disp end
function ENT:Disposition(ent) return self.Rel[ent] or D_NU end
function ENT:SetCurrentWeaponProficiency(proficiency) self.SpreadMul = PROF_SPREAD[proficiency] or 1 end
function ENT:GetActiveWeapon() return self.WeaponEnt or NULL end
function ENT:SetMaxLookDistance(distance) self.LookDist = distance end
--- How far this soldier looks for enemies: what the infantry code set, else Inf.WeaponRange for its weapon.
function ENT:ViewRange()
	local inf = PB.Infantry
	return self.LookDist or inf and inf.WeaponRange and inf.WeaponRange(self.WeaponClass) or 3200
end
function ENT:Give(class) self.Weapons = self.Weapons or {} self.Weapons[class] = true return NULL end
function ENT:SelectWeapon(class)
	local weaponDef = WEAPONS[class] or WEAPONS[DEFAULT_WEAPON]
	self.WeaponClass, self.Wep = WEAPONS[class] and class or DEFAULT_WEAPON, weaponDef
	self.AnimSet = nil -- activities depend on the weapon: picked again on the next animation change
	if IsValid(self.WeaponEnt) then self.WeaponEnt:Remove() self.WeaponEnt = nil end -- the old server prop (Lua refresh)
	self:SetNW2String("PBWep", weaponDef.Model)
end
-- A Lua refresh: soldiers already alive drop the old server weapon prop for the client-drawn one.
if ents and ents.FindByClass then
	timer.Simple(0, function()
		for _, soldier in ipairs(ents.FindByClass("pb_soldier")) do
			if IsValid(soldier.WeaponEnt) and soldier.WeaponClass then soldier:SelectWeapon(soldier.WeaponClass) end
		end
	end)
end

-- Targets -------------------------------------------------------------------------------------------------------------

local LosTr = { mask = MASK_SHOT, output = {} }
local function Visible(me, pos, ent)
	local eye = me:GetPos() + EYE
	if PB.Strike and PB.Strike.Blocks(eye, pos) then return false end -- nobody sees through smoke
	LosTr.start, LosTr.endpos, LosTr.filter = eye, pos, me
	util.TraceLine(LosTr)
	local o = LosTr.output
	return o.Fraction > 0.97 or o.Entity == ent or (IsValid(o.Entity) and o.Entity.PB_Unit and o.Entity.PB_Unit == ent.PB_Unit and ent.PB_Unit ~= nil)
end

--- Candidates: hostile PB soldiers and vehicles, and hostile players, nearest first; only the nearest LOS_CHECKS get a trace.
local Cands, CandD = {}, {}
local function ByDist(a, b) return CandD[a] < CandD[b] end
local Here, N, ViewR2 -- Scan's state for Add (no closure per scan: steady garbage)
local function Add(cand, pos)
	local distSqr = Here:DistToSqr(pos)
	if distSqr < ViewR2 then N = N + 1 Cands[N], CandD[cand] = cand, distSqr end
end
--- Add from coordinates (the grid's stored position of a soldier: no engine call per candidate).
local function AddXYZ(cand, x, y, z)
	local dx, dy, dz = x - Here.x, y - Here.y, z - Here.z
	local distSqr = dx * dx + dy * dy + dz * dz
	if distSqr < ViewR2 then N = N + 1 Cands[N], CandD[cand] = cand, distSqr end
end

local ScanNear, GridPos = {}, Vector()
local function SPosOf(grid, slot) GridPos:SetUnpacked(grid.X[slot], grid.Y[slot], grid.Z[slot]) return GridPos end
function ENT:Scan()
	local base = self.PB_Base
	Here, N = self:GetPos(), 0
	-- CandD is keyed by entity: clear last scan's keys, or it keeps every entity this soldier ever saw alive.
	for i = #Cands, 1, -1 do CandD[Cands[i]] = nil Cands[i] = nil end
	-- Only what the shared grid finds near us (dev/docs/MODEL.md G3; exact range test in Add, as before).
	if not PB.Grid then include("pb/sv_grid.lua") end -- a Lua refresh can load this before the grid
	local grid = PB.Grid
	grid.Build(CurTime())
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	local view = self:ViewRange()
	local camp = PB.CV.SafeZone:GetBool()
	ViewR2 = view * view
	for i = 1, grid.Near(Here.x, Here.y, view, ScanNear) do
		local slot = ScanNear[i]
		local kindOf, entry = kind[slot], ref[slot]
		if kindOf == 2 then
			-- Soldiers by their grid position (at most a grid period old): engine calls only for the few checked below.
			-- No spawn camping (pb_safe_zone): enemies still at home are targets only while they fight.
			local soldierBase = aux[slot].Base
			if PB.BasesHostile(soldierBase, base) and (entry.Enemy or not (camp and PB.InSafeZone(soldierBase, SPosOf(grid, slot)))) then AddXYZ(entry, grid.X[slot], grid.Y[slot], grid.Z[slot]) end
		elseif kindOf == 1 then
			local unit = entry
			if unit.Alive and unit.Activated and unit.Pos and PB.BasesHostile(unit.Base, base) and IsValid(unit.Baseplate) and not unit.InSafe
				and not (camp and unit.AtHome and not (unit.Target and unit.Target.Visible)) then Add(unit.Baseplate, unit.Pos) end
		elseif IsValid(entry) and entry:Alive() and (self.Rel[entry] == D_HT and not PB.IgnoresPlayer(entry) or PB.PlayerHostileTo(entry, base)) then
			Add(entry, entry:GetPos())
		end
	end
	table.sort(Cands, ByDist)
	local checked = 0
	for i = 1, N do
		local e = Cands[i]
		if IsValid(e) and (not e.PB_Squad or e:Health() > 0) then -- a soldier that died since the grid was built is skipped
			checked = checked + 1
			local aim = e:IsPlayer() and e:EyePos() or e:WorldSpaceCenter()
			if Visible(self, aim, e) then self.Enemy = e return end
			if checked >= LOS_CHECKS then break end
		end
	end
	self.Enemy = nil
end

-- HL2 models name activities by weapon; the first one this model actually has is used.
local ANIMS = {
	rifle  = { run = { ACT_RUN_RIFLE, ACT_RUN_AIM_RIFLE, ACT_RUN }, walk = { ACT_WALK_RIFLE, ACT_WALK_AIM_RIFLE, ACT_WALK },
		runAim = { ACT_RUN_AIM_RIFLE, ACT_RUN_RIFLE, ACT_RUN }, walkAim = { ACT_WALK_AIM_RIFLE, ACT_WALK_RIFLE, ACT_WALK },
		idle = { ACT_IDLE_SMG1, ACT_IDLE_RIFLE, ACT_IDLE }, angry = { ACT_IDLE_ANGRY_SMG1, ACT_IDLE_ANGRY, ACT_IDLE_SMG1, ACT_IDLE },
		fire = { ACT_GESTURE_RANGE_ATTACK_SMG1, ACT_GESTURE_RANGE_ATTACK_AR2 } },
	pistol = { run = { ACT_RUN_PISTOL, ACT_RUN }, walk = { ACT_WALK_PISTOL, ACT_WALK }, idle = { ACT_IDLE_PISTOL, ACT_IDLE },
		runAim = { ACT_RUN_AIM_PISTOL, ACT_RUN_PISTOL, ACT_RUN }, walkAim = { ACT_WALK_AIM_PISTOL, ACT_WALK_PISTOL, ACT_WALK },
		angry = { ACT_IDLE_ANGRY_PISTOL, ACT_IDLE_ANGRY, ACT_IDLE }, fire = { ACT_GESTURE_RANGE_ATTACK_PISTOL } },
	rpg    = { run = { ACT_RUN_RPG, ACT_RUN_RIFLE, ACT_RUN }, walk = { ACT_WALK_RPG, ACT_WALK_RIFLE, ACT_WALK },
		runAim = { ACT_RUN_RPG, ACT_RUN_RIFLE, ACT_RUN }, walkAim = { ACT_WALK_RPG, ACT_WALK_RIFLE, ACT_WALK },
		idle = { ACT_IDLE_RPG, ACT_IDLE_SMG1, ACT_IDLE }, angry = { ACT_IDLE_ANGRY_RPG, ACT_IDLE_ANGRY, ACT_IDLE }, fire = {} },
}
-- HL2's weapon tables: a shotgun is carried like a rifle but aimed, held ready and fired with its own poses; an AR2 is
-- held like an SMG and fired with its own gesture.
local RIFLE = ANIMS.rifle
ANIMS.shotgun = { run = RIFLE.run, walk = RIFLE.walk, idle = RIFLE.idle,
	runAim = { ACT_RUN_AIM_SHOTGUN, ACT_RUN_AIM_RIFLE, ACT_RUN }, walkAim = { ACT_WALK_AIM_SHOTGUN, ACT_WALK_AIM_RIFLE, ACT_WALK },
	angry = { ACT_IDLE_ANGRY_SHOTGUN, ACT_IDLE_SHOTGUN_AGITATED, ACT_IDLE_ANGRY_SMG1, ACT_IDLE },
	fire = { ACT_GESTURE_RANGE_ATTACK_SHOTGUN, ACT_GESTURE_RANGE_ATTACK_SMG1 } }
ANIMS.ar2 = { run = RIFLE.run, walk = RIFLE.walk, idle = RIFLE.idle, runAim = RIFLE.runAim, walkAim = RIFLE.walkAim, angry = RIFLE.angry,
	fire = { ACT_GESTURE_RANGE_ATTACK_AR2, ACT_GESTURE_RANGE_ATTACK_SMG1 } }
local function Pick(me, items)
	for _, act in ipairs(items or {}) do if act and me:SelectWeightedSequence(act) >= 0 then return act end end
	return items and items[#items] or ACT_IDLE
end
local function AnimSet(me)
	if me.AnimSet then return me.AnimSet end
	local kind = me.Wep and me.Wep.Act
	local animTable = ANIMS[kind] or RIFLE
	me.AnimSet = { run = Pick(me, animTable.run), walk = Pick(me, animTable.walk), runAim = Pick(me, animTable.runAim), walkAim = Pick(me, animTable.walkAim),
		idle = Pick(me, animTable.idle), angry = Pick(me, animTable.angry), fire = animTable.fire[1] and Pick(me, animTable.fire) or nil }
	return me.AnimSet
end
ENT.PickAnims = AnimSet

-- Fire ----------------------------------------------------------------------------------------------------------------

local Bullet = { Num = 1, Tracer = 2, TracerName = "Tracer", Force = 2, Spread = Vector() }
local FFTr = { mask = MASK_SHOT, output = {} }
function ENT:Shoot(now)
	local enemy, weapon = self.Enemy, self.Wep
	if not (IsValid(enemy) and weapon and weapon.Num > 0) then return end
	if now < self.NextShot then return end
	local src = self:GetPos() + EYE
	local aim = (enemy:IsPlayer() and enemy:EyePos() or enemy:WorldSpaceCenter()) - src
	-- Never fire through an ally (soldier, PB vehicle) or a friendly player standing in the line.
	FFTr.start, FFTr.endpos, FFTr.filter = src, src + aim, self
	util.TraceLine(FFTr)
	local hitEnt = FFTr.output.Entity
	if hitEnt ~= enemy and PB.Friendly(hitEnt, self.PB_Base) then self.NextShot = now + 0.4 return end
	if not self.PB_Ride then
		local off = math.abs(math.NormalizeAngle(aim:Angle().y - self:GetAngles().y))
		if off > (self.AimYawMax or 60) then -- outside what the arms can turn: turn the body first
			self.loco:FaceTowards(enemy:GetPos())
			self.NextShot = now + 0.1
			return
		end
		self.loco:FaceTowards(enemy:GetPos())
	end
	local spread = weapon.Spread * self.SpreadMul
	Bullet.Src, Bullet.Dir, Bullet.Damage, Bullet.Num, Bullet.Attacker = src, aim:GetNormalized(), weapon.Dmg, weapon.Num, self
	Bullet.Spread:SetUnpacked(spread, spread, 0)
	self:FireBullets(Bullet)
	if now >= (self.PB_AmbAt or 0) and PB.Amb then self.PB_AmbAt = now + 4 PB.Amb.Event(src, 2, 0) end -- distant firefight
	local fire = AnimSet(self).fire
	if fire then self:RestartGesture(fire) end
	self:EmitSound(weapon.Act == "shotgun" and "Weapon_Shotgun.NPC_Single" or (weapon.Act == "ar2" and "Weapon_AR2.NPC_Single" or (weapon.Act == "pistol" and "Weapon_Pistol.NPC_Single" or "Weapon_SMG1.NPC_Single")), 80)
	self.BurstLeft = self.BurstLeft - 1
	if self.BurstLeft <= 0 then
		self.BurstLeft = weapon.Burst
		self.NextShot = now + weapon.Gap * weapon.Burst * (1.5 + math_random())
	else
		self.NextShot = now + weapon.Gap
	end
end

-- Faked walking for unseen soldiers is an opt-in shortcut (pb_soldier_fake_walk): placed along the nav path, a soldier
-- took the nav mesh's height, which on some maps floats above or sinks below the ground.
local function FakeWalkOn() local cv = PB.CV and PB.CV.SoldierFakeWalk return cv ~= nil and cv:GetBool() end

function ENT:Think()
	local now = CurTime()
	if now >= self.NextScan then
		self.NextScan = now + SCAN_EVERY * (0.8 + math_random() * 0.4)
		self:Scan()
		-- Nobody can see it: no server animation (hit boxes keep the last pose).
		self.PB_Far = not Watched(self:GetPos())
	end
	if not self.PB_Far then self:AimPose() end
	-- Think only when there is something to do: the next scan, or the next shot while engaged (an idle soldier thinks
	-- about twice a second instead of twenty times). A NextBot's behaviour and locomotion run in this same think, so a
	-- soldier with a goal thinks every tick: throttled, it stood still with a goal set.
	local nextOne = self.Goal and (self.PB_Far and FakeWalkOn() and now + FAKE_WALK_DT or now) or self.NextScan
	if self.Enemy then
		self:Shoot(now)
		local shotAt = self.NextShot
		if shotAt > now then
			if shotAt < nextOne then nextOne = shotAt end
		elseif now + 0.1 < nextOne then
			nextOne = now + 0.1 -- could not fire this think (ally in the line, launcher): look again soon
		end
	end
	self:NextThink(nextOne)
	return true
end

--- Points the weapon at the enemy through the model's aim pose parameters (the body faces where it walks; without these
--- the gun pointed straight ahead while the bullets went to the target). Back to neutral once, when the enemy is gone.
function ENT:AimPose()
	local enemy, yawId, pitchId = self.Enemy, self.AimYaw or -1, self.AimPitch or -1
	if yawId < 0 and pitchId < 0 then return end
	if not IsValid(enemy) then
		if self.Aiming then
			self.Aiming = false
			if yawId >= 0 then self:SetPoseParameter("aim_yaw", 0) end
			if pitchId >= 0 then self:SetPoseParameter("aim_pitch", 0) end
		end
		return
	end
	self.Aiming = true
	local myPos, targetPos = self:GetPos(), enemy:WorldSpaceCenter()
	local dx, dy, dz = targetPos.x - myPos.x, targetPos.y - myPos.y, targetPos.z - myPos.z - EYE.z
	if yawId >= 0 then
		local yaw = math.NormalizeAngle(math.deg(math.atan2(dy, dx)) - self:GetAngles().y)
		self:SetPoseParameter("aim_yaw", math.Clamp(yaw, self.AimYawMin or -60, self.AimYawMax or 60))
	end
	if pitchId >= 0 then
		local pitch = -math.deg(math.atan2(dz, math.sqrt(dx * dx + dy * dy)))
		self:SetPoseParameter("aim_pitch", math.Clamp(pitch, self.AimPitchMin or -45, self.AimPitchMax or 45))
	end
end

-- Movement ------------------------------------------------------------------------------------------------------------

local function Act(me, moving)
	local set = AnimSet(me)
	local enemy = me.Enemy
	local want = moving and (enemy and (me.GoalRun and set.runAim or set.walkAim) or (me.GoalRun and set.run or set.walk)) or (enemy and set.angry or set.idle)
	me.PB_Moving = moving
	if me.CurAct == want then return end
	me.CurAct = want
	me:StartActivity(want)
end

-- The NextBot base only plays movement for plain ACT_RUN / ACT_WALK; weapon-named runs need BodyMoveXY too.
-- Moving is the behaviour's own state (Act): no velocity Vector per bot per tick.
function ENT:BodyUpdate()
	if self.PB_Far then return end
	if self.PB_Moving then self:BodyMoveXY() else self:FrameAdvance() end
end

-- Movement runs in this per-tick update itself, with no behaviour coroutine. With a navmesh the soldier follows an engine
-- path (one Path("Follow") per soldier, computed when the goal changes and again after a stuck or PATH_LIFE s). The
-- engine's path:Update costs about 20 us, so it runs every PATH_EVERY s (staggered); between, the soldier steers at the
-- point PB.SoldierAim picks further along the path that the last update left (Approach + FaceTowards, under 1 us). Without a
-- navmesh it steers straight at the goal (PB never asks anyone to generate one). NavLoaded is read every NAV_EVERY s.
local NAV_EVERY, REACH2, STEER_LIFE, PATH_LIFE, IDLE_EVERY = 2, 90 * 90, 40, 60, 0.3
local PATH_EVERY = 0.2
-- How far ahead along the path the soldier steers, farthest first: the farthest whose straight line from the soldier keeps
-- the path's midpoint within AIM_BEND u. A fixed 150 u cut the inside of every bend and ran soldiers into corners.
local AIM_STEPS, AIM_BEND = { 150, 90, 45 }, 20

--- Steering point on a path (path:GetPositionOnPath(d)): cursor is the soldier's progress, from its position.
function PB.SoldierAim(path, cursor, from)
	local fx, fy = from.x, from.y
	local point
	for _, ahead in ipairs(AIM_STEPS) do
		point = path:GetPositionOnPath(cursor + ahead)
		local mid = path:GetPositionOnPath(cursor + ahead * 0.5)
		local dx, dy = point.x - fx, point.y - fy
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 1 or math.abs(dx * (mid.y - fy) - dy * (mid.x - fx)) / len <= AIM_BEND then return point end
	end
	return point
end
local NavLoaded, NavAt = false, -1

function ENT:BehaveStart() end -- no coroutine: BehaveUpdate moves the soldier

local function Stop(me)
	me.Goal, me.SteerAt, me.StillSince = nil, nil, nil -- a finished goal is not standing stuck
	Act(me, false)
end
--- Drops the current goal (a soldier boarding a vehicle stops walking).
function ENT:StopGoal() self.PBPath, self.PBGoalPos = nil, nil Stop(self) end

-- The body follows the legs: a soldier with a goal that stands still for STALL_S (blocked, at its goal, waiting on its
-- path) plays its stance instead of running on the spot, and runs again once it moves; a new order does not restart the
-- run while it stands (squads re-order every second). Still for STUCK_S with a goal (on a cliff face, off the navmesh)
-- it is stuck: the safe nudge (HandleStuck) and a new route. Read every MOTION_EVERY s while someone could see it (one
-- velocity Vector), not every tick.
local STALL_SPEED2, STALL_S, STUCK_S, MOTION_EVERY = 20 * 20, 0.4, 4, 0.2

--- Picks the moving or standing animation from the soldier's horizontal speed squared (u/s) at time now.
function ENT:MotionAnim(now, speed2)
	if speed2 >= STALL_SPEED2 then
		self.StillSince = nil
		if not self.PB_Moving then Act(self, true) end
		return
	end
	local since = self.StillSince
	if not since then self.StillSince = now return end
	local still = now - since
	if self.PB_Moving and still >= STALL_S then Act(self, false) end
	if still >= STUCK_S then
		self.StillSince, self.GoalChanged = nil, true -- routed afresh next tick (SteerAt is BehaveUpdate's to clear)
		self:HandleStuck()
	end
end

--- A new goal: the run starts unless the soldier has been standing still (it starts once it moves, MotionAnim).
function ENT:NewGoalAnim(now)
	local since = self.StillSince
	if since and now - since >= STALL_S then return end
	Act(self, true)
end

function ENT:BehaveUpdate()
	if self.PB_Ride then return end -- riding a hull: parented, it does not walk
	local now = CurTime()
	if now >= NavAt then NavAt, NavLoaded = now + NAV_EVERY, navmesh.IsLoaded() end
	local goal = self.Goal
	if not goal then
		-- Idle or angry stance follows the enemy state every IDLE_EVERY s; a held goal is routed afresh when resumed.
		if self.PB_Moving or now >= (self.IdleAt or 0) then self.IdleAt = now + IDLE_EVERY Act(self, false) end
		self.SteerAt = nil
		return
	end
	local loco = self.loco
	if self.WalkD and not self.PB_Far then self.WalkD, self.WalkT, self.GoalChanged = nil, nil, true end -- seen: route afresh
	local fresh = self.GoalChanged or not self.SteerAt
	if fresh then
		self.GoalChanged, self.SteerAt = false, now
		loco:SetDesiredSpeed(self.GoalRun and 230 or 110)
		self:NewGoalAnim(now)
	end
	if not self.PB_Far and now >= (self.MotionAt or 0) then
		self.MotionAt = now + MOTION_EVERY
		self:MotionAnim(now, loco:GetVelocity():Length2DSqr())
	end
	if not NavLoaded then
		if self:GetPos():DistToSqr(goal) <= REACH2 or now - self.SteerAt >= STEER_LIFE then return Stop(self) end
		loco:Approach(goal, 1)
		loco:FaceTowards(goal)
		if loco:IsStuck() then
			self:HandleStuck()
			Stop(self)
		end
		return
	end
	local path = self.PBPath
	if not path then
		path = Path("Follow")
		path:SetMinLookAheadDistance(120)
		path:SetGoalTolerance(70)
		self.PBPath, fresh = path, true
	end
	if fresh then path:Compute(self, goal) end
	if not path:IsValid() then return Stop(self) end -- arrived, or no route there
	if self.PB_Far and FakeWalkOn() then return self:FakeWalk(now, path) end
	if fresh or now >= (self.PathAt or 0) then
		self.PathAt = now + PATH_EVERY * (0.8 + math_random() * 0.4)
		path:Update(self)
		if path:IsValid() then
			self.PathAim = PB.SoldierAim(path, path:GetCursorPosition(), self:GetPos())
		else
			self.PathAim = nil
		end
	else
		local aim = self.PathAim
		if aim then
			loco:Approach(aim, 1)
			loco:FaceTowards(aim)
		end
	end
	if loco:IsStuck() then
		self:HandleStuck()
		self.SteerAt = nil -- route again next tick
	elseif now - self.SteerAt > PATH_LIFE then
		self.SteerAt = nil
	end
end

--- Faked walk of a soldier nobody can see: placed along its path at walk or run speed, facing along it, with no engine
--- locomotion (the most expensive part of a moving soldier). Ends with Stop at the path's end.
local FaceAng = Angle()
function ENT:FakeWalk(now, path)
	local dt = math.min(0.5, now - (self.WalkT or now))
	self.WalkT = now
	if not self.WalkD then
		self.WalkD = path:GetCursorPosition()
		self.loco:SetVelocity(vector_origin)
	end
	local len = path:GetLength()
	local dist = math.min(len, self.WalkD + (self.GoalRun and RUN_SPEED or WALK_SPEED) * dt)
	self.WalkD = dist
	local here = path:GetPositionOnPath(dist)
	if dist >= len then
		self:SetPos(here)
		return self:FakeStop()
	end
	local ahead = path:GetPositionOnPath(math.min(len, dist + FACE_AHEAD))
	FaceAng.y = math.deg(math.atan2(ahead.y - here.y, ahead.x - here.x))
	self:SetPos(here)
	self:SetAngles(FaceAng)
end
function ENT:FakeStop()
	self.WalkD, self.WalkT = nil, nil
	return Stop(self)
end

function ENT:HandleStuck()
	self.loco:ClearStuck()
	if self.PB_Ride then return end
	-- Only to a checked spot (inside the world, in reach, ground under it): a blind nudge pushed soldiers through walls and
	-- displacements, and they fought on under the map (sv_world.lua).
	local nudge = PB.Infantry.SafeNudge
	local to = nudge and nudge(self:GetPos(), math_random(-40, 40), math_random(-40, 40))
	if to then self:SetPos(to) end
end

-- Death: no server ragdoll (the client builds its own, which cl_hud caps). PB's listeners hear PB_NPCKilled; the game's
-- OnNPCKilled (and its kill feed) never sees a PB soldier.
function ENT:OnKilled(dmg)
	hook.Run("PB_NPCKilled", self, dmg:GetAttacker(), dmg:GetInflictor())
	if isfunction(self.BecomeRagdollOnClient) then
		self:BecomeRagdollOnClient()
		SafeRemoveEntityDelayed(self, 0.2)
	else
		-- Not available on NextBots in every build: a server ragdoll, which PB's corpse rule (sv_infantry.lua) turns to
		-- debris, removes after 8 s and caps at 6. BecomeRagdoll removes the bot itself.
		self:BecomeRagdoll(dmg)
	end
end
