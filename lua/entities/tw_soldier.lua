-- TW soldier: a lightweight NextBot replacing HL2 engine NPCs for TW infantry (tw_infantry_engine 1).
-- HL2 NPCs pay for engine schedules, sensing, squad slots and an N x N relationship table, and leave server-side
-- ragdolls. This bot runs TW's own small brain: a 2 Hz target scan (nearest few candidates get a line-of-sight trace),
-- navmesh path following recomputed only when the goal changes, hitscan bursts with a friendly-fire line check, and a
-- client-side ragdoll on death. It answers the NPC methods TW's squad brain uses (SetLastPosition, SetSchedule,
-- IsCurrentSchedule, GetEnemy, AddEntityRelationship, Give, SelectWeapon, SetCurrentWeaponProficiency, GetActiveWeapon).
AddCSLuaFile()

ENT.Base = "base_nextbot"
ENT.Type = "nextbot"
ENT.PrintName = "TW Soldier"
ENT.Spawnable = false
ENT.AutomaticFrameAdvance = true

-- The weapon is drawn by the client: a clientside model bonemerged onto the soldier, drawn right after the body (its bones
-- are set up then). A server prop_dynamic bonemerge was valid, parented and merged on the server (live anims probe), yet
-- clients drew it floating at the soldier's origin with zero angles. The server only names the model, in the soldier's
-- own data table: the engine sends that whenever he comes into a client's view. The NW2 "TWWep" alone, set at spawn,
-- never reached clients for soldiers born out of their sight.
function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "TWWepModel")
	self:NetworkVar("Vector", 0, "PlayerColor") -- the game's own name for it: player models read their clothes' colour there
end
function ENT:NameWeapon(model)
	self:SetNW2String("TWWep", model)
	if self.SetTWWepModel then self:SetTWWepModel(model) end
end
if CLIENT then
	function ENT:Draw()
		self:DrawModel()
		local wepModel = self.GetTWWepModel and self:GetTWWepModel() or ""
		if wepModel == "" then wepModel = self:GetNW2String("TWWep", "") end -- soldiers spawned before a Lua refresh
		local wep = self.TW_Wep
		if wepModel == "" then
			if IsValid(wep) then wep:Remove() self.TW_Wep = nil end
			return
		end
		if not IsValid(wep) or wep.TW_Mdl ~= wepModel then
			if IsValid(wep) then wep:Remove() end
			wep = ClientsideModel(wepModel, RENDERGROUP_OPAQUE)
			if not IsValid(wep) then return end
			wep:SetParent(self)
			wep:AddEffects(EF_BONEMERGE)
			wep:SetNoDraw(true)
			wep.TW_Mdl = wepModel
			self.TW_Wep = wep
		end
		-- A client-side model loses its parent when the soldier goes out of view and back: the gun stayed where it was,
		-- thousands of units away (measured on a client: 40 of 40 guns unparented). Re-attach before drawing.
		if wep:GetParent() ~= self then
			wep:SetParent(self)
			wep:AddEffects(EF_BONEMERGE)
		end
		wep:DrawModel()
	end
	function ENT:OnRemove()
		if IsValid(self.TW_Wep) then self.TW_Wep:Remove() end
	end
	-- Coming back into view, the engine still holds where a soldier was when it left and slides him from there (men seen
	-- dragged across the map, or dropping out of the sky). While the engine's position is far from the server's he is
	-- drawn where the server says he is; near it, the engine is left alone (overriding it then is itself a hitch). A rider's networked origin is relative to his vehicle, so riders are left alone.
	local SNAP_FOR, SNAP_FAR2 = 0.5, 100 * 100
	local Snapping = {}
	local function Snap(ent)
		local at = ent:GetNetworkOrigin()
		local stale = ent:GetPos():DistToSqr(at) > SNAP_FAR2
		ent:SetRenderOrigin(stale and at or nil)
		ent:SetRenderAngles(stale and ent:GetNetworkAngles() or nil)
	end
	hook.Add("NotifyShouldTransmit", "TW_SoldierSnap", function(ent, transmit)
		if not (transmit and IsValid(ent) and ent:GetClass() == "tw_soldier") or IsValid(ent:GetParent()) then return end
		Snapping[ent] = CurTime() + SNAP_FOR
		Snap(ent)
	end)
	hook.Add("Think", "TW_SoldierSnap", function()
		if next(Snapping) == nil then return end
		local now = CurTime()
		for ent, untilAt in pairs(Snapping) do
			if IsValid(ent) and now < untilAt and not IsValid(ent:GetParent()) then
				Snap(ent)
			else
				if IsValid(ent) then
					ent:SetRenderOrigin(nil)
					ent:SetRenderAngles(nil)
				end
				Snapping[ent] = nil
			end
		end
	end)
	-- Client-side corpses of TW soldiers (servers without server ragdolls; both infantry engines mark theirs with NWBool
	-- TW_Inf): the server's rule (sv_infantry.lua CORPSE_TIME, MAX_CORPSES), so a long war does not pile up ragdolls
	-- that cost every client frames. Nothing vanishes on screen: a body goes when it is old or over the cap and outside
	-- the drawn view, the battle cam's too (cl_drama.lua F.Seen). Only far over the cap does the farthest go anyway.
	local CLIENT_CORPSE_TIME, CLIENT_MAX_CORPSES = 8, 6
	local Corpses = {}
	local function Sweep()
		local seen, now = TW and TW.DramaFx and TW.DramaFx.Seen, CurTime()
		local i = 1
		while i <= #Corpses do
			local body = Corpses[i]
			if IsValid(body.Ent) and (now - body.At >= CLIENT_CORPSE_TIME or #Corpses > CLIENT_MAX_CORPSES) and not (seen and seen(body.Ent:GetPos())) then body.Ent:Remove() end
			if IsValid(body.Ent) then i = i + 1 else table.remove(Corpses, i) end
		end
		while #Corpses > CLIENT_MAX_CORPSES * 4 do
			local eye, far, worst = EyePos(), 1, -1
			for k, body in ipairs(Corpses) do
				local d = eye:DistToSqr(body.Ent:GetPos())
				if d > worst then far, worst = k, d end
			end
			table.remove(Corpses, far).Ent:Remove()
		end
	end
	if timer and timer.Create then timer.Create("TW_CorpseSweep", 1, 0, Sweep) end
	hook.Add("CreateClientsideRagdoll", "TW_Corpses", function(owner, rag)
		if not (IsValid(owner) and IsValid(rag) and owner:GetNWBool("TW_Inf", false)) then return end
		if owner.GetPlayerColor then -- the shirt of a player model: once he is gone the game asks the body for its colour
			local shirt = owner:GetPlayerColor()
			rag.GetPlayerColor = function() return shirt end
		end
		local fx = TW and TW.DramaFx
		if fx and fx.Keep and fx.Keep(rag) then return end -- it stays where it falls (cl_drama.lua)
		Corpses[#Corpses + 1] = { Ent = rag, At = CurTime() }
		Sweep()
	end)
	-- The server says a soldier died (ENT:OnKilled); this client makes his corpse.
	if net and net.Receive then
		net.Receive("TW_Corpse", function()
			local ent = net.ReadEntity()
			if IsValid(ent) and isfunction(ent.BecomeRagdollOnClient) then ent:BecomeRagdollOnClient() end
		end)
	end
	return
end

if util and util.AddNetworkString then util.AddNetworkString("TW_Corpse") end

local SysTime, CurTime, IsValid, math_random = SysTime, CurTime, IsValid, math.random
-- Script sounds go through TW.Emit (sv_sound_warm.lua: the engine's own lookup of a script name costs milliseconds).
local function Emit(ent, name, level)
	if TW.Emit then return TW.Emit(ent, name, level) end
	ent:EmitSound(name, level)
end
local SCAN_EVERY, LOS_CHECKS = 0.5, 3
local HEAR2, REAR_COS = 350 * 350, math.cos(math.rad(110)) -- heard inside 350 u; blind to the rear 140 degrees beyond it
-- Animation is server-side: a soldier nobody can see is not animated (it still walks on the engine's NextBot
-- movement). Watched = a Body by the Players rule (sv_rules.lua R.IsBody): his cell is in some player's sight now or
-- soon, or he stands off the cells, where nobody can say he is unseen.
local EYE = Vector(0, 0, 60)

-- Weapon table: world model, damage per bullet, bullets per shot, seconds between shots, burst length, spread. How far
-- the soldier looks is the infantry code's one table (ENT:ViewRange).
local WEAPONS = {
	weapon_smg1    = { Model = "models/weapons/w_smg1.mdl",    Dmg = 5,  Num = 1, Gap = 0.09, Burst = 5, Spread = 0.05, Act = "smg" },
	weapon_ar2     = { Model = "models/weapons/w_irifle.mdl",  Dmg = 8,  Num = 1, Gap = 0.11, Burst = 4, Spread = 0.035, Act = "ar2", Tracer = "AR2Tracer", Impact = "AR2Impact" },
	weapon_shotgun = { Model = "models/weapons/w_shotgun.mdl", Dmg = 6,  Num = 7, Gap = 0.9,  Burst = 1, Spread = 0.09, Act = "shotgun" },
	weapon_pistol  = { Model = "models/weapons/w_pistol.mdl",  Dmg = 6,  Num = 1, Gap = 0.35, Burst = 3, Spread = 0.04, Act = "pistol" },
	weapon_rpg     = { Model = "models/weapons/w_rocket_launcher.mdl", Dmg = 0, Num = 0, Gap = 9, Burst = 0, Spread = 0, Act = "rpg" },
	-- Marksman: one slow, precise, heavy shot; punishes standing in the open at long range.
	weapon_crossbow = { Model = "models/weapons/w_crossbow.mdl", Dmg = 40, Num = 1, Gap = 2.4, Burst = 1, Spread = 0.006, Act = "ar2", Sound = "Weapon_Crossbow.Single", Tracer = false },
	weapon_357     = { Model = "models/weapons/w_357.mdl",     Dmg = 22, Num = 1, Gap = 0.8,  Burst = 2, Spread = 0.02, Act = "pistol", Sound = "Weapon_357.Single" },
}
local DEFAULT_WEAPON = "weapon_smg1"
if SERVER then
	TW.WarmProps.weapons = {}
	for _, weaponDef in pairs(WEAPONS) do table.insert(TW.WarmProps.weapons, weaponDef.Model) end
end
-- An emplacement's heavy machine gun (sv_emplace.lua): fired only by a gunner manning one; the gun is the nest's prop,
-- so he holds nothing. Look: how far he sees while on it.
WEAPONS.tw_hmg = { Model = "", Dmg = 12, Num = 1, Gap = 0.07, Burst = 12, Spread = 0.03, Act = "ar2", Look = 5200 }
local PROF_SPREAD = { [0] = 2, [1] = 1.6, [2] = 1.25, [3] = 1, [4] = 0.8 } -- WEAPON_PROFICIENCY_* -> spread multiplier

--- True when a soldier at Pos is a Body by the Players rule (level 4). Without the rules (headless tests) every one is.
local function Watched(pos)
	-- TW.WatchAll: test runs with no human (selftest --watch-all) judge every soldier's animation
	local know, rules = TW.Know, TW.Rules
	if TW.CamSees and TW.CamSees(pos.x, pos.y, pos.z) then return true end
	return TW.WatchAll or not (know and rules) or rules.IsBody(know.CellAt(pos.x, pos.y, pos.z + 8) or 0)
end
TW.SoldierWatched = Watched

-- An archetype's "weapon": nothing to shoot (Shoot returns at once), and the animation set comes from the archetype itself.
local ARCH_WEP = { Num = 0, Act = "melee", Dmg = 0, Gap = 1, Burst = 0, Spread = 0 }

function ENT:Initialize()
	local arch = self.TWArch and TW.Arch and TW.Arch.Get(self.TWArch) -- a creature (sh_arch.lua), or nil for a man with a gun
	self.Arch = arch or false
	self:SetModel(self.TWModel or "models/combine_soldier.mdl")
	self:SetHealth(self.TWHealth or 50)
	local bounds = arch and arch.Bounds
	self:SetCollisionBounds(bounds and bounds[1] or Vector(-13, -13, 0), bounds and bounds[2] or Vector(13, 13, 72))
	self.WalkSpeed, self.RunSpeed = arch and arch.Walk or 110, arch and arch.Run or 230
	-- Aim pose parameters of this model (HL2 humans: aim_yaw, aim_pitch), with their ranges; -1 when it has none.
	self.AimYaw, self.AimPitch = self:LookupPoseParameter("aim_yaw"), self:LookupPoseParameter("aim_pitch")
	if self.AimYaw >= 0 then self.AimYawMin, self.AimYawMax = self:GetPoseParameterRange(self.AimYaw) end
	if self.AimPitch >= 0 then self.AimPitchMin, self.AimPitchMax = self:GetPoseParameterRange(self.AimPitch) end
	-- A physics shadow that follows the bot: ACF deals damage only to entities with a physics object (ACF.Check), so
	-- without it every ACF round and blast hit a soldier and did nothing. Locomotion is unchanged (the shadow follows).
	self:PhysicsInitShadow(false, false)
	self.loco:SetStepHeight(20)
	self.loco:SetJumpHeight(58) -- hops a wall up to chest height (HandleStuck)
	self.loco:SetDeathDropHeight(400)
	self.loco:SetAcceleration(600)
	self.loco:SetDeceleration(900)
	self:SetUseType(SIMPLE_USE) -- once a press (ENT:Use)
	self.Rel = {}
	self.NextScan, self.NextShot, self.BurstLeft, self.SpreadMul = 0, 0, 0, 1
	if arch then
		self.Wep, self.WeaponClass = ARCH_WEP, "melee"
		self:NameWeapon("")
	else
		self:SelectWeapon(self.TWWeapon or DEFAULT_WEAPON)
	end
	-- Standing in its stance from the first frame: until its first think (an idle soldier thinks twice a second) a new
	-- soldier showed the model's reference T-pose.
	local idle = self:PickAnims().idle
	self.CurAct = idle
	self:StartActivity(idle)
	self.TW_ActSeq = self:GetSequence()
end

-- NPC compatibility ---------------------------------------------------------------------------------------------------

function ENT:SetLastPosition(pos) self.TWGoalPos = pos end
-- Every order that moves a soldier reports itself to the mind's trace (tw_mind_trace; free when it is 0).
local function Traced(self, kind, pos, refused)
	local mind = TW.Mind
	if mind and mind.Trace then mind.Trace(self, kind, pos, refused, 4) end
end
function ENT:SetSchedule(sched)
	local mind = self.TW_Mind and not self.TW_Seat -- the mind leaves a seated man to his seat (sv_mind.lua Men)
	Traced(self, "SetSchedule", self.TWGoalPos, mind and true or self.TW_Down and true or nil)
	if mind then return end -- a squad driven by sv_mind.lua chooses its own acts
	if self.TW_Down then return end -- down wounded or dying (sv_wounded.lua): no order moves him
	if self.TW_Seat then self.TWGoalPos = self.TW_Seat end -- a gunner's every order is his emplacement (ENT:Seat)
	if not self.TWGoalPos then return end
	if self.Arch and IsValid(self.Enemy) then return end -- a creature with an enemy chases it; the squad's order waits
	self.Goal, self.GoalRun, self.GoalChanged, self.TWSched = self.TWGoalPos, sched == SCHED_FORCED_GO_RUN, true, sched
end
function ENT:IsCurrentSchedule(sched) return self.Goal ~= nil and self.TWSched == sched end
function ENT:GetEnemy() return self.Enemy end
function ENT:SetEnemy(enemy) self.Enemy = enemy if enemy then self.LimbsAt = 0 self:NextThink(CurTime()) end end -- react now, not at the next scan
function ENT:AddEntityRelationship(ent, disp) self.Rel[ent] = disp end
function ENT:Disposition(ent) return self.Rel[ent] or D_NU end
function ENT:SetCurrentWeaponProficiency(proficiency) self.SpreadMul = PROF_SPREAD[proficiency] or 1 end
function ENT:GetActiveWeapon() return self.WeaponEnt or NULL end
function ENT:SetMaxLookDistance(distance) self.LookDist = distance end
--- Pins the soldier to an emplacement's seat (sv_emplace.lua): he goes there and every squad order sends him back; nil
--- frees him.
function ENT:Seat(pos)
	self.TW_Seat = pos
	if pos then self.TWGoalPos = pos self:SetSchedule(SCHED_FORCED_GO_RUN) end
end
-- Fleeing: Dist straight away from a danger (stopping short of a wall), run for at most Secs as a detour, then back to
-- his order. A rider, a gunner, a creature, or a soldier in the middle of a climb or a jump stays where he is.
local FleeTr = { mask = MASK_NPCSOLID_BRUSHONLY, mins = Vector(-14, -14, 4), maxs = Vector(14, 14, 60), output = {} }
function ENT:Flee(from, dist, secs)
	local way = self.TW_Way
	if self.TW_Down or self.TW_Ride or self.TW_Seat or self.Arch or (way and (way.Climb or way.JumpAt)) then return false end
	local pos = self:GetPos()
	local away = pos - from
	away.z = 0
	if away:LengthSqr() < 1 then away = Vector(math.random() - 0.5, math.random() - 0.5, 0) end
	away:Normalize()
	FleeTr.start, FleeTr.endpos, FleeTr.filter = pos, pos + away * dist, self
	util.TraceHull(FleeTr)
	local out = FleeTr.output
	if out.StartSolid or out.Fraction * dist < 48 then return false end -- a wall at his back: he cannot back away
	local to = out.HitPos - away * 16
	Traced(self, "Flee", to)
	self.Detour, self.DetourUntil = { to }, CurTime() + secs
	if not self.Goal then self.Goal = to end
	self.loco:SetDesiredSpeed(self.RunSpeed or 200)
	self.StillSince = nil
	self:NewGoalAnim(CurTime())
	return true
end
--- Fires the emplacement weapon Class (a WEAPONS entry) and sees as far as it reaches; nil: back to his own weapon.
function ENT:Man(class)
	local weaponDef = class and WEAPONS[class]
	if weaponDef then
		if self.Wep == weaponDef then return end
		if not self.TW_Manned then self.TW_Manned, self.TW_OwnLook = true, self.LookDist end
		self.Wep, self.LookDist, self.AnimSet = weaponDef, weaponDef.Look or self.LookDist, nil
		if weaponDef.Model ~= "" then self:NameWeapon(weaponDef.Model) end -- a mounted gun: he keeps his own in his hands
	elseif self.TW_Manned then
		self.TW_Manned, self.LookDist = nil, self.TW_OwnLook
		self:SelectWeapon(self.WeaponClass)
	end
end
--- How far this soldier looks for enemies: what the infantry code set, else Inf.WeaponRange for its weapon; never
--- farther than anyone can see on this map now (TW.Truth.Sight).
function ENT:ViewRange()
	local inf, truth = TW.Infantry, TW.Truth
	local range = self.LookDist or inf and inf.WeaponRange and inf.WeaponRange(self.WeaponClass) or 3200
	return truth and truth.Sight and math.min(range, truth.Sight()) or range
end
--- Takes his gun for good (a prisoner): nothing in his hands, and no shot or covering fire (both wait for NextShot).
function ENT:Disarm()
	self.NextShot, self.TW_SupAt, self.TW_SupUntil = math.huge, nil, nil
	self:NameWeapon("")
end
function ENT:Give(class) self.Weapons = self.Weapons or {} self.Weapons[class] = true return NULL end
function ENT:SelectWeapon(class)
	local weaponDef = WEAPONS[class] or WEAPONS[DEFAULT_WEAPON]
	self.WeaponClass, self.Wep = WEAPONS[class] and class or DEFAULT_WEAPON, weaponDef
	self.AnimSet = nil -- activities depend on the weapon: picked again on the next animation change
	if IsValid(self.WeaponEnt) then self.WeaponEnt:Remove() self.WeaponEnt = nil end -- the old server prop (Lua refresh)
	self:NameWeapon(weaponDef.Model)
end
-- A Lua refresh: soldiers already alive drop the old server weapon prop for the client-drawn one.
if ents and ents.FindByClass then
	timer.Simple(0, function()
		for _, soldier in ipairs(ents.FindByClass("tw_soldier")) do
			if IsValid(soldier.WeaponEnt) and soldier.WeaponClass then soldier:SelectWeapon(soldier.WeaponClass) end
		end
	end)
end

-- Targets -------------------------------------------------------------------------------------------------------------

local LosTr = { mask = MASK_SHOT, output = {} }
local function Root(ent)
	for _ = 1, 8 do
		local parent = ent:GetParent()
		if not IsValid(parent) then return ent end
		ent = parent
	end
	return ent
end
--- True when Hit is part of the vehicle Ply sits in: the seat, anything parented with it, or the same contraption.
local function RidesIn(ply, hit)
	local seat = ply:IsPlayer() and ply:GetVehicle()
	if not (IsValid(seat) and IsValid(hit)) then return false end
	if hit == seat or Root(hit) == Root(seat) then return true end
	local con = hit.GetContraption and hit:GetContraption()
	return con ~= nil and seat.GetContraption ~= nil and seat:GetContraption() == con
end
-- World geometry this close to the aim point is the target's own footing or cover it leans on, not a wall between
-- (shared with Shoot). A fraction of the line would be tens of units on a long sight line: a thin wall beside the target.
local WORLD_SLACK = 20
--- Whether a trace output stopped on world geometry more than WORLD_SLACK u short of a line of length Len.
local function WorldBlocks(o, len) return o.HitWorld and (1 - o.Fraction) * len > WORLD_SLACK end
local function Visible(me, pos, ent)
	local eye = me:GetPos() + EYE
	if TW.Strike and TW.Strike.Blocks(eye, pos) then return false end -- nobody sees through smoke
	LosTr.start, LosTr.endpos, LosTr.filter = eye, pos, me
	util.TraceLine(LosTr)
	local o = LosTr.output
	if WorldBlocks(o, eye:Distance(pos)) then return false end
	return o.Fraction > 0.97 or o.Entity == ent or (IsValid(o.Entity) and o.Entity.TW_Unit and o.Entity.TW_Unit == ent.TW_Unit and ent.TW_Unit ~= nil)
		or RidesIn(ent, o.Entity) -- a seated player is seen through the vehicle he rides, and shot through it
end

--- Candidates: hostile TW soldiers and vehicles, and hostile players, nearest first; only the nearest LOS_CHECKS get a trace.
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
	local base = self.TW_Base
	Here, N = self:GetPos(), 0
	-- CandD is keyed by entity: clear last scan's keys, or it keeps every entity this soldier ever saw alive.
	for i = #Cands, 1, -1 do CandD[Cands[i]] = nil Cands[i] = nil end
	-- Only what the shared grid finds near us (dev/docs/MODEL.md G3; exact range test in Add, as before).
	if not TW.Grid then include("tw/sv_grid.lua") end -- a Lua refresh can load this before the grid
	local grid = TW.Grid
	grid.Build(CurTime())
	local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
	local view = self:ViewRange()
	local camp = TW.CV.SafeZone:GetBool()
	ViewR2 = view * view
	for i = 1, grid.Near(Here.x, Here.y, view, ScanNear) do
		local slot = ScanNear[i]
		local kindOf, entry = kind[slot], ref[slot]
		if kindOf == 2 then
			-- Soldiers by their grid position (at most a grid period old): engine calls only for the few checked below.
			-- No spawn camping (tw_safe_zone): enemies still at home are targets only while they fight.
			local soldierBase = aux[slot].Base
			if not (entry.Burrowed or entry.TW_Down) and TW.BasesHostile(soldierBase, base) and (entry.Enemy or not (camp and TW.InSafeZone(soldierBase, SPosOf(grid, slot)))) then AddXYZ(entry, grid.X[slot], grid.Y[slot], grid.Z[slot]) end
		elseif kindOf == 1 then
			local unit = entry
			if not self.Arch and unit.Alive and unit.Activated and unit.Pos and TW.BasesHostile(unit.Base, base) and IsValid(unit.Baseplate) and not unit.InSafe
				and not (camp and unit.AtHome and not (unit.Target and unit.Target.Visible)) then Add(unit.Baseplate, unit.Pos) end
		elseif kindOf == 4 then
			if IsValid(entry) and TW.Foreign.HostileTo(entry, self.TW_Squad and self.TW_Squad.Kind) then Add(entry, entry:GetPos()) end -- sv_foreign.lua: never its own kin
		elseif IsValid(entry) and entry:Alive() and (self.Rel[entry] == D_HT and not TW.IgnoresPlayer(entry) or TW.PlayerHostileTo(entry, base)) then
			Add(entry, entry:GetPos())
		end
	end
	-- Whoever has attacked this side (sv_alarm.lua) is a candidate at any range, first in line, in front or behind.
	local known = TW.Alarm and TW.Alarm.Of(base)
	if known then
		for who, untilAt in pairs(known) do
			local e = who.KeyParts and who.Baseplate or who
			if untilAt > CurTime() and IsValid(e) and (not self.Arch or not who.KeyParts) and (not e:IsPlayer() or e:Alive() and TW.PlayerHostileTo(e, base)) then
				if not CandD[e] then N = N + 1 Cands[N] = e end
				CandD[e] = Here:DistToSqr(e:GetPos()) * 0.1
			end
		end
	end
	table.sort(Cands, ByDist)
	local checked = 0
	local front = self:GetForward()
	local brush, now = TW.Brush, CurTime()
	for i = 1, N do
		local e = Cands[i]
		if IsValid(e) and (not e.TW_Squad or e:Health() > 0) then -- a soldier that died since the grid was built is skipped
			local aim = e:IsPlayer() and e:EyePos() or e:WorldSpaceCenter()
			-- Nobody sees behind him: past 350 u, a target in his rear arc is not noticed (a creature smells, so it is exempt).
			local dx, dy = aim.x - Here.x, aim.y - Here.y
			local len2 = dx * dx + dy * dy
			local attacker = known and known[e.TW_Unit or e]
			if attacker or (self.Arch or len2 < HEAR2 or dx * front.x + dy * front.y >= REAR_COS * math.sqrt(len2))
				and not (brush and brush.Hides(self, e, aim, now)) then -- lost in the leaves or the fog (sv_brush.lua)
				checked = checked + 1
				if Visible(self, aim, e) then self.Enemy, self.TW_Saw, self.TW_SawAt = e, e, now return end
				if checked >= LOS_CHECKS then break end
			end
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
-- Player models (any model a faction names, Troops.Models: CS:S, HL2 citizens' player versions, workshop player models)
-- have the HL2MP set instead: each list also offers it, just before its generic fallback (fire gestures: last).
local PLAYER = {
	rifle = { run = ACT_HL2MP_RUN_AR2, walk = ACT_HL2MP_WALK_AR2, runAim = ACT_HL2MP_RUN_AR2, walkAim = ACT_HL2MP_WALK_AR2,
		idle = ACT_HL2MP_IDLE_AR2, angry = ACT_HL2MP_IDLE_AR2, fire = ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2 },
	pistol = { run = ACT_HL2MP_RUN_PISTOL, walk = ACT_HL2MP_WALK_PISTOL, runAim = ACT_HL2MP_RUN_PISTOL, walkAim = ACT_HL2MP_WALK_PISTOL,
		idle = ACT_HL2MP_IDLE_PISTOL, angry = ACT_HL2MP_IDLE_PISTOL, fire = ACT_HL2MP_GESTURE_RANGE_ATTACK_PISTOL },
	rpg = { run = ACT_HL2MP_RUN_RPG, walk = ACT_HL2MP_WALK_RPG, runAim = ACT_HL2MP_RUN_RPG, walkAim = ACT_HL2MP_WALK_RPG,
		idle = ACT_HL2MP_IDLE_RPG, angry = ACT_HL2MP_IDLE_RPG, fire = ACT_HL2MP_GESTURE_RANGE_ATTACK_RPG },
	shotgun = { runAim = ACT_HL2MP_RUN_SHOTGUN, walkAim = ACT_HL2MP_WALK_SHOTGUN, angry = ACT_HL2MP_IDLE_SHOTGUN, fire = ACT_HL2MP_GESTURE_RANGE_ATTACK_SHOTGUN },
	ar2 = { fire = ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2 },
}
local added = {} -- a list shared by two sets (a shotgun runs like a rifle) gets its player activity once
for setName, acts in pairs(PLAYER) do
	for key, act in pairs(acts) do
		local list = ANIMS[setName][key]
		if act and list and not added[list] then
			added[list] = true
			if key == "fire" then list[#list + 1] = act else table.insert(list, math.max(#list, 1), act) end
		end
	end
end
-- The first of these the model has, else nil: told to play an activity it lacks, a model stands in its T-pose.
local function Pick(me, items)
	for _, act in ipairs(items or {}) do if act and (me:SelectWeightedSequence(act) or -1) >= 0 then return act end end
end
--- A creature's animations: the first activity in each list that its model has.
local function ArchAnims(me)
	local def = me.Arch.Anims
	local function Choose(names)
		local acts = {}
		for _, name in ipairs(names) do if _G[name] then acts[#acts + 1] = _G[name] end end
		return Pick(me, acts) or ACT_IDLE
	end
	local run, walk = Choose(def.run), Choose(def.walk)
	me.AnimSet = { run = run, walk = walk, runAim = run, walkAim = walk, idle = Choose(def.idle), angry = Choose(def.angry), fire = Choose(def.attack) }
	return me.AnimSet
end

-- Crouching in cover: HL2 NPC activities first, then the player model's crouch for what it holds.
local DUCK = {}
for kind, hold in pairs({ rifle = "AR2", ar2 = "AR2", pistol = "PISTOL", rpg = "RPG", shotgun = "SHOTGUN" }) do
	DUCK[kind] = { ACT_COVER_LOW, ACT_RANGE_AIM_SMG1_LOW, ACT_CROUCHIDLE, _G["ACT_HL2MP_IDLE_CROUCH_" .. hold] }
end
local function AnimSet(me)
	if me.AnimSet then return me.AnimSet end
	if me.Arch then return ArchAnims(me) end
	local kind = me.Wep and me.Wep.Act
	local animTable = ANIMS[kind] or RIFLE
	-- A weapon the model has no pose for (a Combine soldier with a pistol) is carried like a rifle.
	local function Of(key) return Pick(me, animTable[key]) or Pick(me, RIFLE[key]) or ACT_IDLE end
	me.AnimSet = { run = Of("run"), walk = Of("walk"), runAim = Of("runAim"), walkAim = Of("walkAim"), idle = Of("idle"), angry = Of("angry"),
		fire = Pick(me, animTable.fire), duck = Pick(me, DUCK[kind] or DUCK.rifle) }
	return me.AnimSet
end
ENT.PickAnims = AnimSet

-- Fire ----------------------------------------------------------------------------------------------------------------

-- While SourceTV runs the engine keeps one random seed and every round leaves at the same offset from the aim, so the
-- spread is drawn here then, in the engine's own shape (two uniforms averaged per axis, inside the circle). What was
-- aimed stays on the man: the hooks on a bullet see only where it went. Pellets keep the engine's.
local TV = GetConVar and GetConVar("tv_enable") -- headless tests load this file without ConVars
local function Scatter(man, bullet)
	man.TW_AimDir, man.TW_AimSpread = nil, nil
	if bullet.Num ~= 1 or not (TV and TV:GetBool()) then return end
	local spread, dir, x, y = bullet.Spread.x, bullet.Dir, 0, 0
	repeat x, y = math.random() - math.random(), math.random() - math.random() until x * x + y * y <= 1
	local right = dir:Cross(Vector(0, 0, 1))
	right:Normalize()
	local up = right:Cross(dir)
	man.TW_AimDir, man.TW_AimSpread = dir, spread
	bullet.Dir = (dir + right * (x * spread) + up * (y * spread)):GetNormalized()
	bullet.Spread:SetUnpacked(0, 0, 0)
end

local Bullet = { Num = 1, Tracer = 2, TracerName = "tw_tracer", Force = 2, Spread = Vector() }
-- Each bullet reports where it hit to TW's truth (sv_truth.lua): the trace's own hit position, exact.
-- A gun with its own impact (the AR2's) draws it there.
local ImpactFx -- one reused EffectData, made on the first hit
Bullet.Callback = function(attacker, tr, dmg)
	if not tr.Hit then return end
	if TW.Truth then TW.Truth.Hit(tr.Entity, tr.HitPos, dmg:GetDamage()) end
	local weapon = attacker.Wep
	if not (weapon and weapon.Impact) or tr.HitSky or attacker.TW_Far then return end
	ImpactFx = ImpactFx or EffectData()
	ImpactFx:SetOrigin(tr.HitPos)
	ImpactFx:SetNormal(tr.HitNormal)
	util.Effect(weapon.Impact, ImpactFx, true, true)
end
local FFTr = { mask = MASK_SHOT, output = {} }
local BEYOND = 160 -- u past the target checked for allies: a near miss flies on into whoever stands behind (a man in melee)
local BeyondFilter = {}
local FFHull = { mask = MASK_SHOT, mins = Vector(-10, -10, -10), maxs = Vector(10, 10, 10), output = {} }
-- Spread carries a round off the line by up to spread * distance on each axis, so the ally check is a cone: the line in
-- FF_SEGMENTS pieces plus BEYOND past the target, each swept with a hull as wide as the spread at its far end (a hull as
-- wide as the far end everywhere would catch the squadmate beside the shooter). Tall boxes would stop on the floor.
local FF_SEGMENTS, FF_MIN, FF_MAX, FF_TALL, FF_DIAG = 3, 10, 64, 20, 1.4
--- True when an ally of Base stands where a round from Src along Aim (length Len, spread Spread) can land.
local function AllyInCone(base, src, aim, len, spread)
	local reach = 1 + BEYOND / len
	for k = 1, FF_SEGMENTS + 1 do
		local from, to = (k - 1) / FF_SEGMENTS, k / FF_SEGMENTS
		if k > FF_SEGMENTS then from, to = 1, reach end
		local half = math.min(FF_MIN + spread * len * to * FF_DIAG, FF_MAX)
		local tall = math.min(half, FF_TALL)
		FFHull.mins:SetUnpacked(-half, -half, -tall)
		FFHull.maxs:SetUnpacked(half, half, tall)
		FFHull.start, FFHull.endpos = src + aim * from, src + aim * to
		util.TraceHull(FFHull)
		if TW.Friendly(FFHull.output.Entity, base) then return true end
	end
	return false
end
function ENT:Shoot(now)
	local enemy, weapon = self.Enemy, self.Wep
	if not (IsValid(enemy) and weapon and weapon.Num > 0) then return end
	if now < self.NextShot then return end
	local src = self:GetPos() + EYE
	local aim = (enemy:IsPlayer() and enemy:EyePos() or enemy:WorldSpaceCenter()) - src
	-- Never fire through an ally (soldier, TW vehicle) or a friendly player standing in the line, or just behind the target.
	FFTr.start, FFTr.endpos, FFTr.filter = src, src + aim, self
	util.TraceLine(FFTr)
	local hitEnt = FFTr.output.Entity
	if hitEnt ~= enemy and TW.Friendly(hitEnt, self.TW_Base) then self.NextShot = now + 0.4 return end
	local len = aim:Length()
	if WorldBlocks(FFTr.output, len) then self.NextShot = now + 0.4 return end -- a wall in the line: no shot into it
	BeyondFilter[1], BeyondFilter[2] = self, enemy
	-- Bullets hit hit boxes, which reach past a soldier's movement box (arms, weapon), and spread carries them off the
	-- line: an ally anywhere a round can land holds the shot.
	FFHull.filter = BeyondFilter
	if len > 1 and AllyInCone(self.TW_Base, src, aim, len, weapon.Spread * (self.SpreadMul or 1) * (self.TW_ShakeMul or 1)) then self.NextShot = now + 0.4 return end
	if len > 1 then
		FFTr.start, FFTr.endpos, FFTr.filter = src + aim, src + aim * (1 + BEYOND / len), BeyondFilter
		util.TraceLine(FFTr)
		if TW.Friendly(FFTr.output.Entity, self.TW_Base) then self.NextShot = now + 0.4 return end
	end
	if not self.TW_Ride then
		local off = math.abs(math.NormalizeAngle(aim:Angle().y - self:GetAngles().y))
		if off > (self.AimYawMax or 60) then -- outside what the arms can turn: turn the body first
			self.loco:FaceTowards(enemy:GetPos())
			self.NextShot = now + 0.1
			return
		end
		self.loco:FaceTowards(enemy:GetPos())
	end
	local spread = weapon.Spread * self.SpreadMul * (self.TW_ShakeMul or 1) -- under fire he shoots worse (sv_infantry_heat.lua)
	Bullet.Src, Bullet.Dir, Bullet.Damage, Bullet.Num, Bullet.Attacker = src, aim:GetNormalized(), weapon.Dmg, weapon.Num, self
	Bullet.Spread:SetUnpacked(spread, spread, 0)
	-- The AR2 draws HL2's pulse tracer, a bolt none, every other gun TW's streak (cl_tracer.lua).
	Bullet.TracerName, Bullet.Tracer = weapon.Tracer or "tw_tracer", weapon.Tracer == false and 0 or 2
	Scatter(self, Bullet)
	self.TW_ShieldUntil = nil -- who attacks can be hurt (spawn protection, sv_factions.lua)
	self:FireBullets(Bullet)
	if TW.Truth then TW.Truth.Shot(self, src) end
	if now >= (self.TW_AmbAt or 0) and TW.Amb then self.TW_AmbAt = now + 4 TW.Amb.Event(src, 2, 0) end -- distant firefight
	local fire = AnimSet(self).fire
	if fire then self:RestartGesture(fire) end
	Emit(self, weapon.Sound or weapon.Act == "shotgun" and "Weapon_Shotgun.NPC_Single" or (weapon.Act == "ar2" and "Weapon_AR2.NPC_Single" or (weapon.Act == "pistol" and "Weapon_Pistol.NPC_Single" or "Weapon_SMG1.NPC_Single")), 80)
	self.BurstLeft = self.BurstLeft - 1
	if self.BurstLeft <= 0 then
		self.BurstLeft = weapon.Burst
		self.NextShot = now + weapon.Gap * weapon.Burst * (1.5 + math_random())
	else
		self.NextShot = now + weapon.Gap
	end
end

--- Fire to keep heads down: a short burst at where the rounds came from (TW_SupAt), with nobody in sight. Held for the
--- same allies a shot would be; cover in the way is hit, which is the point, unless it is right in front of him.
function ENT:Suppress(now)
	local mark, weapon = self.TW_SupAt, self.Wep
	if not (mark and weapon and weapon.Num > 0) or now < self.NextShot then return end
	local src = self:GetPos() + EYE
	local aim = mark + Vector(0, 0, 40) - src
	local len = aim:Length()
	if len < 1 then return end
	FFTr.start, FFTr.endpos, FFTr.filter = src, src + aim, self
	util.TraceLine(FFTr)
	local o = FFTr.output
	FFHull.filter = self
	if TW.Friendly(o.Entity, self.TW_Base) or (o.HitWorld and o.Fraction * len < 120)
		or AllyInCone(self.TW_Base, src, aim, len, weapon.Spread * self.SpreadMul * 2.5) then
		self.NextShot = now + 0.5
		return
	end
	self.loco:FaceTowards(mark)
	local spread = weapon.Spread * self.SpreadMul * 2.5
	Bullet.Src, Bullet.Dir, Bullet.Damage, Bullet.Num, Bullet.Attacker = src, aim:GetNormalized(), weapon.Dmg, weapon.Num, self
	Bullet.Spread:SetUnpacked(spread, spread, 0)
	Bullet.TracerName, Bullet.Tracer = weapon.Tracer or "tw_tracer", weapon.Tracer == false and 0 or 2
	Scatter(self, Bullet)
	self:FireBullets(Bullet)
	if TW.Truth then TW.Truth.Shot(self, src) end
	local fire = AnimSet(self).fire
	if fire then self:RestartGesture(fire) end
	Emit(self, weapon.Sound or weapon.Act == "shotgun" and "Weapon_Shotgun.NPC_Single" or (weapon.Act == "ar2" and "Weapon_AR2.NPC_Single" or (weapon.Act == "pistol" and "Weapon_Pistol.NPC_Single" or "Weapon_SMG1.NPC_Single")), 80)
	self.NextShot = now + weapon.Gap * 4 + math_random() * 0.4
end

-- Melee (creatures): run at the enemy, and strike when within reach. A creature's chase overrides the squad's order while it
-- has an enemy (SetSchedule ignores orders then); the order resumes when the enemy is gone.
local Strike = DamageInfo and DamageInfo() or nil
-- Burrow (archetypes with Burrow): under the ground for Time s, out of sight and of every trace, then up on the walkable
-- node nearest a spot short of the enemy. The squad's order and the chase resume once it is up.
local SURFACE_S = 0.3
--- Keeps the man out of the world (unseen, not solid, nobody's target, still) until Surface.
function ENT:Hold()
	self.TW_Held, self.Burrowed = true, true
	self:SetNoDraw(true)
	self:SetNotSolid(true)
end
--- He comes up where he stands.
function ENT:Surface()
	self:SetNoDraw(false)
	self:SetNotSolid(false)
	self.TW_Held, self.Burrowed = nil, nil
	if not (self.Arch and self.Arch.Burrow) then return end
	Emit(self, "NPC_Antlion.BurrowOut")
	if ACT_ANTLION_BURROW_OUT then self:RestartGesture(ACT_ANTLION_BURROW_OUT) end
end

function ENT:Burrow(to, now)
	local burrow = self.Arch.Burrow
	self.BurrowAt, self.Burrowed = now + burrow.Gap, true
	Emit(self, "NPC_Antlion.BurrowIn")
	self:SetNoDraw(true)
	self:SetNotSolid(true)
	timer.Simple(burrow.Time, function()
		if not IsValid(self) then return end
		local from = self:GetPos()
		local short = to + (from - to):GetNormalized() * math.Rand(120, 260)
		local nav = TW.Nav
		local node = nav and nav.Ready and nav.Nearest(short)
		self:SetPos((node and nav.Pos[node] or short) + Vector(0, 0, 4))
		timer.Simple(SURFACE_S, function() -- shown once clients hold the new spot, or he is seen sliding to it
			if IsValid(self) then self:Surface() end
		end)
	end)
end

function ENT:Melee(now)
	local enemy, arch = self.Enemy, self.Arch
	if not IsValid(enemy) or self.Burrowed then return end
	local from, to = self:GetPos(), enemy:GetPos()
	local burrow = arch.Burrow
	if burrow and now >= (self.BurrowAt or 0) and from:DistToSqr(to) > burrow.Min * burrow.Min then return self:Burrow(to, now) end
	local reach = arch.Range
	local far = from:DistToSqr(to) > reach * reach
	if not far and arch.Attack == "spit" then -- a spitter needs a clear line, else it keeps closing in
		local tr = util.TraceLine({ start = self:WorldSpaceCenter(), endpos = enemy:WorldSpaceCenter(), filter = { self, enemy }, mask = MASK_SOLID_BRUSHONLY })
		far = tr.Hit
	end
	if far then
		if now >= (self.ChaseAt or 0) and not (self.HitDue and arch.Attack == "spit") then
			self.ChaseAt = now + 0.4
			local go = arch.Attack == "melee" and TW.Horde and TW.Horde.Approach(self, from, to, now) or to
			local goal, slack = self.Goal, math.max(96, from:Distance(go) * 0.12) -- a far goal that shifts a little is not rerouted
			if not goal and from:DistToSqr(go) < 96 * 96 then
				self.loco:FaceTowards(to) -- waiting with its pack, eyes on the prey
			elseif not goal or goal:DistToSqr(go) > slack * slack then
				self.TWGoalPos = go
				self.Goal, self.GoalRun, self.GoalChanged, self.TWSched = go, true, true, SCHED_FORCED_GO_RUN
			end
		end
		return
	end
	self.loco:FaceTowards(to)
	if now < self.NextShot then return end
	self.NextShot = now + arch.Gap * (0.85 + math_random() * 0.3)
	self.TW_ShieldUntil = nil
	local fire = AnimSet(self).fire
	if fire then
		self:RestartGesture(fire)
		local seq = self:SelectWeightedSequence(fire)
		if seq and seq >= 0 then self.Swing, self.SwingEnd = fire, now + self:SequenceDuration(seq) end -- none: no swing to time
	end
	local sound = arch.Sound and (arch.Sound.charge or arch.Sound.attack)
	if sound then Emit(self, sound) end
	local wait = TW.Horde and TW.Horde.Windup and TW.Horde.Windup(self, arch, fire) or 0
	if wait <= 0 then return self:Land(enemy) end
	self.HitDue, self.HitOn, self.NextShot = now + wait, enemy, math.max(self.NextShot, now + wait + 0.1)
	if arch.Attack == "spit" then self:StopGoal() end -- a spitter stands to cast
end

--- The moment an attack touches: the harm, if the target is still within it, with the shot and its sound.
function ENT:Land(enemy)
	local arch = self.Arch
	self.HitDue, self.HitOn = nil, nil
	if not IsValid(enemy) then return end
	local from, to = self:GetPos(), enemy:GetPos()
	if from:DistToSqr(to) > (arch.Range * 1.35) ^ 2 then return end -- it got away during the swing
	Strike:SetAttacker(self)
	Strike:SetInflictor(self)
	Strike:SetDamage(arch.Dmg)
	Strike:SetDamageType(DMG_SLASH)
	Strike:SetDamageForce((to - from):GetNormalized() * arch.Dmg * 30)
	Strike:SetDamagePosition(enemy:WorldSpaceCenter())
	enemy:TakeDamageInfo(Strike)
	if (arch.Tracer or arch.Impact) and not self.TW_Far then self:Shot(arch, enemy) end
	if arch.Sound and arch.Sound.charge then Emit(self, arch.Sound.attack) end
end

-- A ranged attack players can see: Arch.Tracer from the creature's chest to the target, Arch.Impact where it lands.
local ShotFx -- one reused EffectData, made on the first shot
function ENT:Shot(arch, enemy)
	ShotFx = ShotFx or EffectData()
	local hit = enemy:WorldSpaceCenter()
	ShotFx:SetStart(self:WorldSpaceCenter() + self:GetForward() * 20)
	ShotFx:SetOrigin(hit)
	ShotFx:SetEntity(self)
	ShotFx:SetScale(5000)
	ShotFx:SetFlags(0)
	if arch.Tracer then util.Effect(arch.Tracer, ShotFx, true, true) end
	if arch.Impact then util.Effect(arch.Impact, ShotFx, true, true) end
end

local LIMBS = 0.045 -- s at most between looks at what a walking soldier's eyes and arms have to do (three ticks at 66)
function ENT:Think()
	local now = CurTime()
	if self.TW_Down or self.TW_Dead or self.TW_Held then self:NextThink(now + 0.25) return true end
	-- The engine walks a NextBot in this think, so one with a goal thinks every tick; the rest is done when it is due.
	if self.Goal and now < (self.LimbsAt or 0) then self:NextThink(now) return true end
	if now >= self.NextScan then
		self.NextScan = now + SCAN_EVERY * (0.8 + math_random() * 0.4) * (self.TW_Post and 0.7 or 1) -- watching a line, he reacts sooner
		self:Scan()
		-- Nobody can see it: no server animation (hit boxes keep the last pose).
		self.TW_Far = not Watched(self:GetPos())
	end
	if not self.TW_Far then self:AimPose() end
	-- Think only when there is something to do: the next scan, or the next shot while engaged (an idle soldier thinks
	-- about twice a second instead of twenty times).
	local horde = TW.Horde
	if self.Arch then
		if horde and horde.Move then horde.Move(self, now) end
	elseif horde and horde.Soldier then
		horde.Soldier(self, now)
	end
	local nextOne = self.NextScan
	if self.Swing then -- some attacks are looping animations (Hunter, fast zombie): off after one swing
		if now >= self.SwingEnd then self:RemoveGesture(self.Swing) self.Swing = nil elseif self.SwingEnd < nextOne then nextOne = self.SwingEnd end
	end
	if self.HitDue then
		if now >= self.HitDue then self:Land(self.HitOn) elseif self.HitDue < nextOne then nextOne = self.HitDue end
	end
	if self.Enemy then
		if self.Arch then
			self:Melee(now)
			if now + 0.15 < nextOne then nextOne = now + 0.15 end -- chase and strike at a steady pace
		elseif not (self.TW_Scale or self.TW_Panic) then -- no firing while running for his life, or while hauling himself over something
			self:Shoot(now)
		end
		local shotAt = self.NextShot
		if shotAt > now then
			if shotAt < nextOne then nextOne = shotAt end
		elseif now + 0.1 < nextOne then
			nextOne = now + 0.1 -- could not fire this think (ally in the line, launcher): look again soon
		end
	end
	if not (self.Enemy or self.Arch or self.TW_Scale or self.TW_Panic) and self.TW_SupUntil and now < self.TW_SupUntil then
		self:Suppress(now)
		self:AimPose()
		if self.NextShot < nextOne then nextOne = math.max(self.NextShot, now + 0.1) end
	end
	self.LimbsAt = math.min(nextOne, now + LIMBS)
	self:NextThink(self.Goal and now or nextOne)
	return true
end

--- Points the weapon at the enemy through the model's aim pose parameters (the body faces where it walks; without these
--- the gun pointed straight ahead while the bullets went to the target). Back to neutral once, when the enemy is gone.
function ENT:AimPose()
	local enemy, yawId, pitchId = self.Enemy, self.AimYaw or -1, self.AimPitch or -1
	if yawId < 0 and pitchId < 0 then return end
	local mark = not IsValid(enemy) and self.TW_SupUntil and CurTime() < self.TW_SupUntil and self.TW_SupAt
	if not (IsValid(enemy) or mark) then
		if self.Aiming then
			self.Aiming = false
			if yawId >= 0 then self:SetPoseParameter("aim_yaw", 0) end
			if pitchId >= 0 then self:SetPoseParameter("aim_pitch", 0) end
		end
		return
	end
	self.Aiming = true
	local myPos, targetPos = self:GetPos(), mark and mark + Vector(0, 0, 40) or enemy:WorldSpaceCenter()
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

--- Turns a walking soldier: toward Point, or toward his enemy while he has one and a gun, so he strafes along his route
--- with his legs following his movement (BodyUpdate's move_yaw) instead of the route and his aim taking turns at his
--- facing every tick (seen as snapping, particularly when shooting). Creatures face where they go.
function TW.SoldierFace(me, point)
	local enemy = me.Enemy
	if IsValid(enemy) and not me.Arch and not me.TW_Ride then point = enemy:GetPos() end
	me.loco:FaceTowards(point)
end

local ON_POST2 = 100 * 100 -- walking counts as arrived this near (REACH2 90 u)
local function Act(me, moving)
	moving = moving and not me.TW_Ride -- a rider stands at his seat whatever orders reach him
	if me.TW_Down then return end
	if me.TW_Panic and moving then
		local seq = TW.Wounded and TW.Wounded.PanicSeq(me)
		if seq then
			if me:GetSequence() ~= seq then me:ResetSequence(seq) me:SetPlaybackRate(1) end
			me.TW_Moving, me.CurAct, me.TW_ActSeq = true, "panic", seq
			return
		end
	end
	local set = AnimSet(me)
	local enemy = me.Enemy
	-- At ease, sat or kneeling (sv_infantry_idle.lua).
	local rest = not (moving or enemy) and me.TW_Idle and me.TW_Idle.Seq
	if rest then
		if me:GetSequence() ~= rest then me:ResetSequence(rest) me:SetPlaybackRate(1) end
		me.TW_Moving, me.CurAct, me.TW_ActSeq = false, "rest", rest
		return
	end
	local still = enemy and set.angry or set.idle
	-- On his spot he stays ready (sv_infantry_posts.lua): weapon up, down behind cover between shots.
	local post = not moving and me.TW_Post
	if post and me:GetPos():DistToSqr(post.Pos) < ON_POST2 then
		still = (post.Covered or post.Low) and set.duck and (not enemy or (me.NextShot or 0) - CurTime() > 0.5) and set.duck or set.angry
		if me.TW_Idle and not (enemy or post.Covered) then still = set.idle end -- nothing about: weapon down, on his feet
	end
	-- A walking soldier keeps his weapon up; only a run lowers it without an enemy.
	local want = moving and (me.GoalRun and (enemy and set.runAim or set.run) or set.walkAim) or still
	me.TW_Moving = moving
	-- The engine can swap the sequence under us (a landing, a hop): re-apply when the sequence is no longer the one
	-- StartActivity gave, or the soldier slid along in his standing pose (seen on gm_trench). Compared by
	-- sequence, not activity: some models translate the activity, and re-applying on that restarted the animation
	-- every 0.2 s (Combine "glitching", same day).
	if me.CurAct == want and (me.TW_ActSeq == nil or me:GetSequence() == me.TW_ActSeq) then return end
	me.CurAct = want
	me:StartActivity(want)
	-- The engine can leave the old walk playing (a zombie's idle is sequence 0): a standing man never plays a moving one.
	if not moving and me.GetSequenceGroundSpeed and me:GetSequenceGroundSpeed(me:GetSequence()) > 40 then
		local seq = me:SelectWeightedSequence(want) or -1
		if seq >= 0 then me:ResetSequence(seq) me:SetPlaybackRate(1) end
	end
	me.TW_ActSeq = me:GetSequence()
end

-- The NextBot base only plays movement for plain ACT_RUN / ACT_WALK; weapon-named runs need BodyMoveXY too.
-- Moving is the behaviour's own state (Act): no velocity Vector per bot per tick.
local MOVE_YAW_MIN2, MOVE_YAW_RATE = 30 * 30, 720 -- legs follow above 30 u/s, turning at most 720 degrees a second
-- A soldier nobody watches steps his animation FAR_STEP s at a time instead of every tick (the cycle still advances by the
-- time passed): he is one a player can turn round to see within a few thousand units, and frozen he glided in the pose he
-- stopped animating in (measured: 37 unanimated soldiers within 6000 u of a human, 20 of them at run speed).
local FAR_STEP = 0.2
function ENT:BodyUpdate()
	if self.TW_Far then
		local now = CurTime()
		if now >= (self.FarStepAt or 0) then self.FarStepAt = now + FAR_STEP self:FrameAdvance() end
		return
	end
	-- A rider (parented to his seat) never moves by animation: one that boarded mid-run walked across the deck.
	if self.TW_Moving and not self.TW_Ride then
		-- HL2 NPC models (Combine, zombies) blend their run by move_yaw, which BodyMoveXY leaves at 0: a soldier aiming
		-- one way while moving another ran straight ahead and glided sideways ("ice skating"; measured: 6 of 29
		-- moving soldiers 53-86 degrees off their facing). Point the legs where he is going.
		local moveYaw = self.MoveYawId
		if moveYaw == nil then moveYaw = self:LookupPoseParameter("move_yaw") self.MoveYawId = moveYaw end
		if moveYaw >= 0 then
			local vel = self.loco:GetVelocity()
			if vel.x * vel.x + vel.y * vel.y > MOVE_YAW_MIN2 then -- turned at a limited rate: a jittery velocity must not flip the legs
				local want = math.NormalizeAngle(math.deg(math.atan2(vel.y, vel.x)) - self:GetAngles().y)
				local step = MOVE_YAW_RATE * engine.TickInterval()
				self:SetPoseParameter("move_yaw", math.ApproachAngle(self:GetPoseParameter("move_yaw"), want, step))
			end
		end
		self:BodyMoveXY()
	else
		self:FrameAdvance()
	end
end

-- Movement runs in this per-tick update itself, with no behaviour coroutine. With a navmesh the soldier follows an engine
-- path (one Path("Follow") per soldier, computed when the goal changes and again after a stuck or PATH_LIFE s). The
-- engine's path:Update costs about 20 us, so it runs every PATH_EVERY s (staggered); between, the soldier steers at the
-- point TW.SoldierAim picks further along the path that the last update left (Approach + FaceTowards, under 1 us). Without a
-- navmesh it steers straight at the goal (TW never asks anyone to generate one). NavLoaded is read every NAV_EVERY s.
local NAV_EVERY, REACH2, STEER_LIFE, PATH_LIFE, IDLE_EVERY = 2, 90 * 90, 40, 60, 0.3
local PATH_EVERY = 0.2
-- How far ahead along the path the soldier steers, farthest first: the farthest whose straight line from the soldier keeps
-- the path's midpoint within AIM_BEND u. A fixed 150 u cut the inside of every bend and ran soldiers into corners.
local AIM_STEPS, AIM_BEND = { 150, 90, 45 }, 20

--- Steering point on a path (path:GetPositionOnPath(d)): cursor is the soldier's progress, from its position.
function TW.SoldierAim(path, cursor, from)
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

-- A path search is a soldier's dearest step: one that cannot arrive searches the whole navmesh, which takes long on a
-- big map. A failed one is not run again for DEAD_S s from the same ground to the same place, and once searches have
-- had SEARCH_MS in SEARCH_WINDOW s the other soldiers wait their turn.
local SEARCH_MS, SEARCH_WINDOW, DEAD_S, DEAD_MAX = 4, 0.1, 20, 256
local Dead, DeadN, Spent, SpentFrom = {}, 0, 0, 0
local floor = math.floor

--- Where a search is aimed: the goal set onto the mesh. The engine searches the whole mesh, slowly, and fails when the
--- goal is not a place it can stand (off the mesh, or in a blocked area), so a blocked area gives way to an open one
--- beside it. nil: nowhere open near the goal.
function TW.SearchGoal(goal)
	if not (navmesh and navmesh.GetNearestNavArea) then return goal end
	local area = navmesh.GetNearestNavArea(goal, false, 2000, false, false)
	if not IsValid(area) then return goal end
	if area:IsBlocked() then
		local best, bestD
		for _, other in ipairs(area:GetAdjacentAreas()) do
			if not other:IsBlocked() then
				local d = other:GetClosestPointOnArea(goal):DistToSqr(goal)
				if not bestD or d < bestD then best, bestD = other, d end
			end
		end
		if not best then return nil end
		area = best
	end
	return area:GetClosestPointOnArea(goal)
end

--- "ok" once searched (a failed search still leaves the way to the nearest point), "dead" when this search is known to
--- fail, "wait" when the others have used the time.
function TW.SoldierSearch(me, path, goal, now)
	local at = me:GetPos()
	local key = floor(at.x / 512) .. " " .. floor(at.y / 512) .. " " .. floor(at.z / 128) .. " " .. floor(goal.x / 256) .. " " ..
		floor(goal.y / 256) .. " " .. floor(goal.z / 128)
	if (Dead[key] or 0) > now then return "dead" end
	if now - SpentFrom >= SEARCH_WINDOW then Spent, SpentFrom = 0, now end
	if Spent >= SEARCH_MS then return "wait" end
	local aim = TW.SearchGoal(goal)
	local arrives = false
	if aim then
		local began = SysTime()
		arrives = path:Compute(me, aim)
		Spent = Spent + (SysTime() - began) * 1000
	end
	if arrives == false then
		if DeadN >= DEAD_MAX then Dead, DeadN = {}, 0 end
		Dead[key], DeadN = now + DEAD_S, DeadN + 1
	end
	return aim and "ok" or "dead"
end

function ENT:BehaveStart() end -- no coroutine: BehaveUpdate moves the soldier

local function Stop(me)
	me.Goal, me.SteerAt, me.StillSince = nil, nil, nil -- a finished goal is not standing stuck
	Act(me, false)
end
--- Drops the current goal (a soldier boarding a vehicle stops walking).
function ENT:StopGoal()
	Traced(self, "StopGoal", nil)
	self.TWPath, self.TWGoalPos = nil, nil
	Stop(self)
end

-- The body follows the legs: a soldier with a goal that stands still for STALL_S (blocked, at its goal, waiting on its
-- path) plays its stance instead of running on the spot, and runs again once it moves; a new order does not restart the
-- run while it stands (squads re-order every second). Still for STUCK_S with a goal (on a cliff face, off the navmesh)
-- it is stuck: the safe nudge (HandleStuck) and a new route. Read every MOTION_EVERY s while someone could see it (one
-- velocity Vector), not every tick.
local STALL_SPEED2, STALL_S, STUCK_S, MOTION_EVERY = 20 * 20, 0.4, 4, 0.2
local RUNNING2 = 120 * 120 -- unmistakably on the move
local THERE2 = 120 * 120 -- a goal this near counts as reached (sv_ways_follow.lua calls it done)

--- Picks the moving or standing animation from the soldier's horizontal speed squared (u/s) at time now.
function ENT:MotionAnim(now, speed2)
	if speed2 >= STALL_SPEED2 then
		self.StillSince = nil
		-- One who has just stopped and only creeps stays stopped a moment: a crawl round the threshold flicked him run, stand, run.
		if self.TW_Moving and self:GetSequence() ~= self.TW_ActSeq or not self.TW_Moving and (speed2 >= RUNNING2 or now - (self.StoodAt or -1e9) >= STALL_S) then Act(self, true) end
		return
	end
	local since = self.StillSince
	if not since then self.StillSince = now return end
	local still = now - since
	if still >= STALL_S then
		if self.TW_Moving then
			self.StoodAt = now
			Act(self, false)
		elseif self.TW_ActSeq and self:GetSequence() ~= self.TW_ActSeq and (not self.loco or self.loco:IsOnGround()) then
			Act(self, false) -- a jump or a landing replaced his stance, and nothing else puts it back while he has a goal
		end
	end
	if still >= STUCK_S then
		-- Routed afresh next tick (SteerAt is BehaveUpdate's to clear). Still counts as standing still (not nil): a nil
		-- let the new goal restart his run on the spot, a 0.6 s run burst every STUCK_S s in a soldier walled in by a
		-- building (measured: 4 Combine soldiers at their HQ, 50 s at one spot, Idle/RunALL flipping).
		self.StillSince, self.GoalChanged = now - STALL_S, true
		self:HandleStuck()
	end
end

--- A new goal: the run starts unless the soldier has been standing still (it starts once it moves, MotionAnim).
function ENT:NewGoalAnim(now)
	local since = self.StillSince
	if since and now - since >= STALL_S then return end
	if self.Goal and self.GetPos and self:GetPos():DistToSqr(self.Goal) <= THERE2 then return end -- there already: no step to take
	Act(self, true)
end

function ENT:BehaveUpdate()
	if self.TW_Ride or self.TW_Down or self.TW_Held then return end -- riding a hull: parented, it does not walk
	local now = CurTime()
	if (self.TW_Scale or self.TW_LeapUntil) and TW.Horde.Moving(self, now) then return end
	if now >= NavAt then NavAt, NavLoaded = now + NAV_EVERY, navmesh.IsLoaded() end
	local goal = self.Goal
	if not goal then
		-- Idle or angry stance follows the enemy state every IDLE_EVERY s; a held goal is routed afresh when resumed.
		local coasting = self.TW_Moving and self.loco:GetVelocity():Length2DSqr() >= STALL_SPEED2 -- still sliding to a halt
		if not coasting and (self.TW_Moving or now >= (self.IdleAt or 0)) then self.IdleAt = now + IDLE_EVERY Act(self, false) end
		local post = self.TW_Post
		local look = self.TW_IdleLook or post and self:GetPos():DistToSqr(post.Pos) < ON_POST2 and post.Look
		if look and not self.Enemy then self.loco:FaceTowards(look) end
		self.SteerAt = nil
		return
	end
	local loco = self.loco
	local detour = self.Detour and self.Detour[1]
	if detour then -- walking its waypoints round a wall (HandleStuck), then routed afresh
		if CurTime() >= self.DetourUntil then
			self.Detour, self.GoalChanged = nil, true
		elseif self:GetPos():DistToSqr(detour) <= 40 * 40 then
			table.remove(self.Detour, 1)
			if not self.Detour[1] then self.Detour, self.GoalChanged = nil, true end
		else
			loco:Approach(detour, 1)
			TW.SoldierFace(self, detour)
			if not self.TW_Moving and now - (self.StoodAt or -1e9) >= STALL_S and loco:GetVelocity():Length2DSqr() >= STALL_SPEED2 then Act(self, true) end
			if loco:IsStuck() then self.loco:ClearStuck() self.Detour, self.GoalChanged = nil, true end
			return
		end
	end
	local fresh = self.GoalChanged or not self.SteerAt
	if fresh then
		self.GoalChanged, self.SteerAt = false, now
		loco:SetDesiredSpeed(self.GoalRun and self.RunSpeed or self.WalkSpeed)
		self:NewGoalAnim(now)
	end
	if not self.TW_Far and now >= (self.MotionAt or 0) then
		self.MotionAt = now + MOTION_EVERY
		self:MotionAnim(now, loco:GetVelocity():Length2DSqr())
	end
	-- Ways (sv_ways.lua): the soldiers' own map of every floor, ledge, gap and ladder; the navmesh and straight steering
	-- below remain for whatever it cannot route.
	local ways = TW.Ways and TW.Ways.Follow and TW.Ways.Follow(self, now, goal, fresh)
	if ways == "done" then return Stop(self) end
	if ways then return end
	-- no navmesh, or none that leads there: straight at it
	if not NavLoaded or (self.NoRoute == goal and now < self.NoRouteUntil) then
		if self:GetPos():DistToSqr(goal) <= REACH2 or now - self.SteerAt >= STEER_LIFE then return Stop(self) end
		loco:Approach(goal, 1)
		TW.SoldierFace(self, goal)
		if loco:IsStuck() then
			self:HandleStuck()
			Stop(self)
		end
		return
	end
	local path = self.TWPath
	if not path then
		path = Path("Follow")
		path:SetMinLookAheadDistance(120)
		path:SetGoalTolerance(70)
		self.TWPath, fresh = path, true
	end
	if fresh or self.SearchOwed then
		local how = TW.SoldierSearch(self, path, goal, now)
		self.SearchOwed = how == "wait"
		if how == "dead" then self.NoRoute, self.NoRouteUntil = goal, now + DEAD_S return end
		if how == "wait" and not path:IsValid() then return end -- it stands a moment rather than give the goal up
		fresh = how == "ok"
	end
	if not path:IsValid() then return Stop(self) end -- arrived, or no route there
	if fresh or now >= (self.PathAt or 0) then
		self.PathAt = now + PATH_EVERY * (0.8 + math_random() * 0.4)
		path:Update(self)
		if path:IsValid() then
			self.PathAim = TW.SoldierAim(path, path:GetCursorPosition(), self:GetPos())
		else
			self.PathAim = nil
		end
	else
		local aim = self.PathAim
		if aim then
			loco:Approach(aim, 1)
			TW.SoldierFace(self, aim)
		end
	end
	if loco:IsStuck() then
		self:HandleStuck()
		self.SteerAt = nil -- route again next tick
	elseif now - self.SteerAt > PATH_LIFE then
		self.SteerAt = nil
	end
end

-- Unsticking like a person: a low wall (blocked at the knee, clear at HOP_CLEAR) is hopped; a fort piece is gone round
-- by its own shape, another tall wall walked along DETOUR u toward the goal's side, then the route is taken again;
-- anything else gets the safe nudge.
local KNEE, HOP_CLEAR, DETOUR, DETOUR_S = 24, 52, 140, 4
-- A nudge is walked for NUDGE_S s; a soldier still within NUDGE_MOVED u of where it started at his next stuck (within
-- NUDGE_KEEP s of its end) is set there directly.
local NUDGE_S, NUDGE_MOVED, NUDGE_KEEP = 1.5, 12, 6

--- What a stuck soldier does about what is ahead of it: Blocked(h) says whether a short trace ahead at h u over its feet
--- hits something. "hop", "detour" or "nudge".
function TW.SoldierUnstick(blocked)
	if not blocked(KNEE) then return "nudge" end
	if not blocked(HOP_CLEAR) then return "hop" end
	return "detour"
end

--- Where a soldier at Pos walks along a wall whose face points Normal (out toward it), to get round toward Goal: Dist u
--- along the wall on the goal's side, a little off its face.
function TW.SoldierDetour(pos, normal, goal, dist)
	local alongX, alongY = -normal.y, normal.x
	local len = math.sqrt(alongX * alongX + alongY * alongY)
	if len < 1e-3 then return nil end
	alongX, alongY = alongX / len, alongY / len
	if (goal.x - pos.x) * alongX + (goal.y - pos.y) * alongY < 0 then alongX, alongY = -alongX, -alongY end
	return Vector(pos.x + alongX * dist + normal.x * 30, pos.y + alongY * dist + normal.y * 30, pos.z)
end

--- How a soldier at Pos gets round a fort piece toward Goal, as a person would: step back out to its own side of the
--- piece (out of the pocket its end wings make), then to the corner past the end that is the shorter way overall.
--- Center, Axis (unit, along the piece), Half (half its length), Depth: the piece. Returns { back, corner }.
function TW.SoldierRoundPiece(pos, center, axis, half, depth, goal)
	local sideX, sideY = -axis.y, axis.x
	if (pos.x - center.x) * sideX + (pos.y - center.y) * sideY < 0 then sideX, sideY = -sideX, -sideY end
	local off = depth / 2 + 60
	local along = (pos.x - center.x) * axis.x + (pos.y - center.y) * axis.y
	local back = Vector(center.x + axis.x * along + sideX * off, center.y + axis.y * along + sideY * off, pos.z)
	local best, bestCost
	for _, sign in ipairs({ 1, -1 }) do
		local reach = sign * (half + 50)
		local corner = Vector(center.x + axis.x * reach + sideX * off, center.y + axis.y * reach + sideY * off, pos.z)
		local cost = math.abs(reach - along) + math.sqrt((goal.x - corner.x) ^ 2 + (goal.y - corner.y) ^ 2)
		if not bestCost or cost < bestCost then best, bestCost = corner, cost end
	end
	return { back, best }
end

--- Waypoints round what LastHit hit: a fort piece by its own shape, a wall by walking along it.
local function DetourPoints(self, pos, hit)
	local ent = hit.Entity
	if IsValid(ent) and ent.TW_Fort and TW.Fort then
		local length, turn, depth = TW.Fort.ModelSpan(ent:GetModel())
		local axis = turn == 0 and ent:GetForward() or ent:GetRight()
		axis.z = 0
		axis:Normalize()
		return TW.SoldierRoundPiece(pos, ent:WorldSpaceCenter(), axis, length / 2, depth, self.Goal)
	end
	local to = TW.SoldierDetour(pos, hit.HitNormal, self.Goal, DETOUR)
	return to and { to }
end

function ENT:HandleStuck()
	self.TW_Stucks = (self.TW_Stucks or 0) + 1 -- how often it was stuck (the stuck probe, sv_live.lua)
	self.loco:ClearStuck()
	if self.TW_Ride then return end
	local pos, ahead = self:GetPos(), self:GetForward()
	local lastHit
	local function Blocked(height)
		local start = pos + Vector(0, 0, height)
		local trace = util.TraceLine({ start = start, endpos = start + ahead * 40, filter = self, mask = MASK_SOLID })
		if trace.Hit then lastHit = trace end
		return trace.Hit
	end
	local move = TW.SoldierUnstick(Blocked)
	if move == "hop" then
		self.TW_Hops = (self.TW_Hops or 0) + 1 -- how often it hopped (the anims probe, sv_live.lua)
		self.loco:Jump()
		local up = self.loco:GetVelocity().z -- the jump's lift, carried forward over the wall
		self.loco:SetVelocity(Vector(ahead.x * 160, ahead.y * 160, up))
		return
	end
	if move == "detour" and self.Goal and lastHit then
		local points = DetourPoints(self, pos, lastHit)
		local onNav = points ~= nil
		for _, point in ipairs(points or {}) do if not navmesh.GetNavArea(point, 80) then onNav = false end end
		if onNav then
			self.Detour, self.DetourUntil = points, CurTime() + DETOUR_S * #points
			return
		end
	end
	-- Only to a checked spot (inside the world, in reach, ground under it): a blind nudge pushed soldiers through walls and
	-- displacements, and they fought on under the map (sv_world.lua).
	-- The nudge is walked, as a person shuffles aside; only a soldier whose last walked nudge left him where he was (wedged
	-- on a cliff face or in a prop) is set there directly. Set every time, it read as a jump toward where he was going.
	local nudge = TW.Infantry.SafeNudge
	local here = self:GetPos()
	local to = nudge and nudge(here, math_random(-40, 40), math_random(-40, 40))
	if not to then return end
	local last = self.TW_NudgeFrom
	if last and here:DistToSqr(last) < NUDGE_MOVED * NUDGE_MOVED and CurTime() < (self.TW_NudgeUntil or 0) + NUDGE_KEEP
		and not (TW.SoldierWatched and TW.SoldierWatched(here)) then -- seen, he keeps shuffling instead
		self.TW_NudgeFrom, self.TW_NudgeUntil = nil, nil
		self.TW_Nudged = (self.TW_Nudged or 0) + 1 -- set in place (the anims probe, sv_live.lua)
		Traced(self, "Nudge", to)
		self:SetPos(to)
		return
	end
	self.TW_NudgeFrom, self.TW_NudgeUntil = here, CurTime() + NUDGE_S
	self.Detour, self.DetourUntil = { to }, CurTime() + NUDGE_S
	self.TW_Shuffles = (self.TW_Shuffles or 0) + 1
	self.StillSince = nil
	Act(self, true)
end

function ENT:OnContact(ent)
	if ent:IsPlayer() and TW.Escort then TW.Escort.Pass(self, ent) end
end

-- Death: no server ragdoll (the client builds its own, which cl_hud caps). TW's listeners hear TW_NPCKilled; the game's
-- OnNPCKilled (and its kill feed) never sees a TW soldier.
-- Every hit through the Bodies rule (sv_rules.lua R.Hit, level 4): an amount it rejects (not a number, NaN, negative)
-- does nothing; a good one is left to the engine, which takes it from health and calls OnKilled at 0 (base_nextbot).
function ENT:OnTakeDamage(dmg)
	local rules, apply = TW.Rules, TW.Apply
	if not rules then return end
	if self.TW_Held then dmg:SetDamage(0) return end -- not here yet
	local hp, amount = self:Health(), dmg:GetDamage()
	if apply then apply.Hits = (apply.Hits or 0) + 1 end
	if amount > 0 then self:NextThink(CurTime() + 0.05) end -- awake at once: a shove is checked before it carries him off (H.Calm)
	if amount >= hp and TW.Wounded and TW.Wounded.Catch(self, dmg) then dmg:SetDamage(0) return end -- a death someone sees
	if amount ~= 0 and rules.Hit(hp, amount) == hp then
		dmg:SetDamage(0)
		if apply then apply.BadHits = (apply.BadHits or 0) + 1 end
	elseif amount > 0 and self.Arch and TW.Horde then
		TW.Horde.Hurt(self, dmg:GetAttacker(), CurTime())
	end
end

function ENT:Use(ply)
	if ply:IsPlayer() and TW.Escort then TW.Escort.Use(ply, self) end
end

function ENT:OnKilled(dmg)
	local t0 = SysTime()
	if TW.Truth then TW.Truth.Died(self) end
	local t1 = SysTime()
	local attacker, inflictor = dmg:GetAttacker(), dmg:GetInflictor()
	hook.Run("TW_NPCKilled", self, attacker, inflictor)
	local ply = TW.DamageCredit(attacker, inflictor)
	if ply then hook.Run("OnNPCKilled", self, ply, inflictor) end -- as any NPC's death: the game's kill feed (sv_factions.lua)
	local t2 = SysTime()
	if self.TW_Ride then self.loco:SetVelocity(vector_origin) end -- his body does not take a rider's false speed
	-- A corpse is scenery: each client near him makes its own (the client block above, which caps them), and the server
	-- never builds one. A server ragdoll took 30-200 ms for a man and up to 7 s for one body, all in a single tick, and
	-- Entity:BecomeRagdollOnClient is a client function, absent on a dedicated server. The bot stays a moment, still and
	-- not solid, so the message reaches clients while he exists.
	self.TW_Dead = true
	self:SetNotSolid(true)
	if self.loco then self.loco:SetDesiredSpeed(0) end
	net.Start("TW_Corpse")
	net.WriteEntity(self)
	net.SendPVS(self:GetPos())
	SafeRemoveEntityDelayed(self, 0.2)
	local t3 = SysTime()
	if t3 - t0 > 0.03 and TW.Print then -- a slow death, split by step (silent unless tw_debug_print)
		TW.Print(string.format("[TW] slow death %.0f ms: truth %.0f, listeners %.0f, corpse %.0f (%s)", (t3 - t0) * 1000, (t1 - t0) * 1000,
			(t2 - t1) * 1000, (t3 - t2) * 1000, self:GetModel() or "?"))
	end
end

-- The mod was PB NPC Bases: dupes and saves that name the old class still create this one.
if scripted_ents and scripted_ents.Alias then scripted_ents.Alias("pb_soldier", "tw_soldier") end
