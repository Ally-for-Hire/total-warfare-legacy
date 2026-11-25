-- Infantry cover against vehicles (dev/docs/R7_FINDINGS.md (b), the TPG-bot pattern), shoot-and-scoot and firing spots.
--
-- Around a squad, 15 candidate spots (3 distances x 5 yaws, centred on "away from the threat") get two brush-only
-- traces each: ground, and "hidden from the threat at crouch height". The 6 best are kept; each hidden one gets one more
-- trace: "a standing man sees the threat" (a hull-down firing spot = Peek). The set is cached 15 s, or until the squad or the
-- threat has moved far. Riflemen hide in it, the AT soldier fires from a Peek spot and runs to a hidden one after each
-- launch. On open ground (nothing hidden) riflemen screen forward and the AT soldier keeps the far side.
--
-- Cost: at most 15 * 2 + 6 = 36 traces per squad per 15 s, inside the 1 Hz squad think (PB.Sched budget).

local IsValid, Vector = IsValid, Vector
local Inf = PB.Infantry

local DISTS, YAWS, KEEP, TTL = { 170, 340, 540 }, { 0, -50, 50, -100, 100 }, 6, 15
local UP = Vector(0, 0, 1)
local Tr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Out = Tr.output
local Cands = {}
for I = 1, #DISTS * #YAWS do Cands[I] = {} end

local function Blocked(fromPos, toPos)
	Tr.start, Tr.endpos = fromPos, toPos
	util.TraceLine(Tr)
	return Out.Hit or (PB.Strike and PB.Strike.Blocks(fromPos, toPos)) -- smoke and placed cover (sv_fort.lua)
end

--- Up to 6 spots { Pos, Hidden, Peek } near From against a threat at Threat, best first (cached per squad).
function Inf.CoverSpots(squad, from, threat, now)
	local cover = squad.Cover
	if cover and now < cover.Until and cover.From:DistToSqr(from) < 300 * 300 and cover.Threat:DistToSqr(threat) < 600 * 600 then return cover.Spots end
	cover = cover or { Spots = {} }
	squad.Cover = cover
	cover.From, cover.Threat, cover.Until = from * 1, threat * 1, now + TTL
	local yaw = (from - threat):Angle().y
	local far = from:Distance(threat)
	local spotCount = 0
	for _, dist in ipairs(DISTS) do
		for _, yawOff in ipairs(YAWS) do
			local spotPos = from + Angle(0, yaw + yawOff, 0):Forward() * dist
			Tr.start, Tr.endpos = spotPos + UP * 80, spotPos - UP * 260
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid and Out.HitNormal.z > 0.7 then
				local groundPos = Out.HitPos
				local hidden = Blocked(threat, groundPos + UP * 36)
				spotCount = spotCount + 1
				local cand = Cands[spotCount]
				cand.Pos, cand.Hidden, cand.Peek = groundPos, hidden, false
				-- hidden first, then farther from the threat, then shorter run
				cand.S = (hidden and 2 or 0) + math.Clamp((groundPos:Distance(threat) - far) / 600, -0.5, 0.5) - dist / 1500
			end
		end
	end
	table.sort(Cands, function(first, second) return (first.S or -9) > (second.S or -9) end)
	local spots = cover.Spots
	for i = 1, KEEP do
		local cand = Cands[i]
		if i <= spotCount and cand.Pos then
			local spot = spots[i] or {}
			spots[i] = spot
			spot.Pos, spot.Hidden = cand.Pos, cand.Hidden
			spot.Peek = cand.Hidden and not Blocked(threat, cand.Pos + UP * 64)
		else
			spots[i] = nil
		end
	end
	for i = 1, #Cands do Cands[i].S = nil end
	return spots
end

local function Run(npc, pos)
	npc.PB_Goal = pos
	npc:SetLastPosition(pos)
	npc:SetSchedule(SCHED_FORCED_GO_RUN)
end

--- After a launch: run to a hidden spot (else sideways), and keep the squad brain off him for a few seconds.
function Inf.Scoot(npc, squad, threat, now)
	local pos = npc:GetPos()
	local best
	for _, spot in ipairs(Inf.CoverSpots(squad, pos, threat, now)) do
		if spot.Hidden and spot.Pos:DistToSqr(pos) > 90 * 90 then best = spot.Pos break end
	end
	if not best then
		local side = (threat - pos):Cross(UP)
		side.z = 0
		side:Normalize()
		best = pos + side * (math.random() < 0.5 and -260 or 260)
	end
	npc.PB_ScootUntil = now + 3.5
	Run(npc, best)
end

--- The best target is hidden: go to a cached Peek spot, else one of six ring spots that can see it (TPG ring).
function Inf.SeekShot(npc, squad, targetPos, now)
	if now < (npc.PB_ATSeek or 0) then return end
	npc.PB_ATSeek = now + 5
	local cover = squad.Cover
	if cover and now < cover.Until and cover.Threat:DistToSqr(targetPos) < 600 * 600 then
		for _, spot in ipairs(cover.Spots) do if spot.Peek then Run(npc, spot.Pos) return end end
	end
	local base = npc:GetPos()
	local yaw = (targetPos - base):Angle().y
	for _, dist in ipairs({ 220, 420 }) do
		for _, yawOff in ipairs({ 0, -60, 60 }) do
			local spot = base + Angle(0, yaw + yawOff, 0):Forward() * dist
			Tr.start, Tr.endpos = spot + UP * 64, spot - UP * 200
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid then
				local ground = Out.HitPos
				if not Blocked(ground + UP * 60, targetPos) then Run(npc, ground) return end
			end
		end
	end
end

--- Nearest hostile vehicle within Radius of the squad (shared AT target list), or nil.
function Inf.VehicleThreat(squad, from, now, radius)
	if not Inf.ATTargets then return end
	local best, bestDistSq = nil, radius * radius
	for _, target in ipairs(Inf.ATTargets(now)) do
		if target.P then
			local distSq = target.P:DistToSqr(from)
			if distSq < bestDistSq and Inf.ATHostile(squad, target) then best, bestDistSq = target, distSq end
		end
	end
	return best
end

---- Whether vehicle target T hunts Squad: a PB vehicle aiming at one of its soldiers, or any vehicle (a player's by its
--- driver) whose toll on the squad's side (Intel: our cost it killed, fading) is at least one soldier.
function Inf.Hunted(squad, target, now)
	local unit = target.Unit
	local npc = unit and unit.Target and unit.Target.Npc
	if npc and IsValid(npc) and npc.PB_Squad == squad then return true end
	local key = unit and unit.Id or (target.Ply and IsValid(target.Ply) and "p" .. target.Ply:UserID())
	if key == nil or not PB.Intel or not IsValid(squad.Base) then return false end
	return PB.Intel.For(squad.Base):TollOf(key, now) >= Inf.SoldierCost(squad)
end

-- Smoke grenades: a squad on open ground (no hidden spot) facing a hostile vehicle has a rifleman throw a real grenade
-- prop NADE_AHEAD u toward it, at most once per NADE_EVERY s per squad; NADE_FUSE s after the throw the smoke rises
-- wherever the grenade came to rest (PB.Strike.Smoke, and a PB.Strike.Screen sight blocker there for NADE_LIFE s).
Inf.NADE_MODEL, Inf.NADE_FLIGHT, Inf.NADE_FUSE, Inf.NADE_EVERY, Inf.NADE_AHEAD, Inf.NADE_R, Inf.NADE_LIFE = "models/items/grenadeammo.mdl", 1, 1.8, 45, 280, 260, 18
local NADE_SMOKE = { Radius = 260, Life = 18 }
-- Frag grenades: in a firefight on foot a rifleman lobs a frag (same throw, same squad cooldown) at the soldier or player
-- he fights FRAG_MIN..FRAG_MAX u away, never with one of ours within FRAG_SAFE u of the mark; it goes off as a real
-- blast of FRAG_FILLER kg credited to the thrower.
Inf.FRAG_MODEL, Inf.FRAG_MIN, Inf.FRAG_MAX, Inf.FRAG_SAFE, Inf.FRAG_FILLER = "models/weapons/w_grenade.mdl", 300, 900, 250, 0.4

--- A soldier, NPC or player not in a vehicle.
function Inf.OnFoot(ent)
	if ent:IsPlayer() then return not ent:InVehicle() end
	return ent:IsNPC() or ent:IsNextBot()
end

--- Who of Members throws a frag now and where: thrower, mark; nil when none (spends the cooldown when one does).
function Inf.FragTarget(squad, members, now)
	if squad.Captive or now < (squad.NextNade or 0) then return end
	local minSq, maxSq, safeSq = Inf.FRAG_MIN * Inf.FRAG_MIN, Inf.FRAG_MAX * Inf.FRAG_MAX, Inf.FRAG_SAFE * Inf.FRAG_SAFE
	for _, thrower in ipairs(members) do
		local enemy = IsValid(thrower) and not thrower.PB_AT and thrower:GetEnemy()
		if enemy and IsValid(enemy) and Inf.OnFoot(enemy) then
			local mark = enemy:GetPos()
			local distSq = thrower:GetPos():DistToSqr(mark)
			local clear = distSq >= minSq and distSq <= maxSq
			for _, mate in ipairs(members) do
				if clear and mate ~= thrower and IsValid(mate) and mate:GetPos():DistToSqr(mark) < safeSq then clear = false end
			end
			if clear then
				squad.NextNade = now + Inf.NADE_EVERY
				return thrower, mark
			end
		end
	end
end

--- Launch velocity that carries a throw from From to To in T s under gravity G.
function Inf.NadeVel(from, to, flightTime, gravity)
	return Vector((to.x - from.x) / flightTime, (to.y - from.y) / flightTime, (to.z - from.z) / flightTime + 0.5 * gravity * flightTime)
end

--- Whether Squad throws smoke now (Hid: hidden cover spots it has); spends the squad's cooldown when it does.
function Inf.SmokeDue(squad, now, hiddenCount)
	if hiddenCount > 0 or now < (squad.NextNade or 0) then return false end
	squad.NextNade = now + Inf.NADE_EVERY
	return true
end

--- A small debris prop of Model at Pos (grenades, charges); nil when the entity limit refuses it.
local function Prop(model, pos, angles)
	local prop = ents.Create("prop_physics")
	if not IsValid(prop) then return end
	prop:SetModel(model)
	prop:SetPos(pos)
	if angles then prop:SetAngles(angles) end
	prop:Spawn()
	prop:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	return prop
end

--- Soldier N throws a grenade at To (Frag: a frag, else smoke). True when thrown.
function Inf.Throw(soldier, to, frag)
	if not IsValid(soldier) then return false end
	local from = soldier:EyePos()
	local grenade = Prop(frag and Inf.FRAG_MODEL or Inf.NADE_MODEL, from + (to - from):GetNormalized() * 20)
	if not grenade then return false end
	local physObj = grenade:GetPhysicsObject()
	if IsValid(physObj) then physObj:SetVelocity(Inf.NadeVel(from, to, Inf.NADE_FLIGHT, -physenv.GetGravity().z)) physObj:AddAngleVelocity(Vector(300, 200, 0)) end
	if soldier.RestartGesture then pcall(soldier.RestartGesture, soldier, ACT_GESTURE_RANGE_ATTACK_THROW) end
	timer.Simple(Inf.NADE_FUSE, function()
		if not IsValid(grenade) then return end
		local pos = grenade:GetPos()
		if frag then
			grenade:Remove()
			PB.Boom(pos, Inf.FRAG_FILLER, IsValid(soldier) and soldier or nil)
			return
		end
		grenade:EmitSound("weapons/smokegrenade/sg_explode.wav", 80)
		if PB.Strike then
			PB.Strike.Smoke(pos, NADE_SMOKE)
			PB.Strike.Screen(pos + Vector(0, 0, 50), Inf.NADE_R, Inf.NADE_LIFE, CurTime())
		end
		SafeRemoveEntityDelayed(grenade, Inf.NADE_LIFE)
	end)
	return true
end
function Inf.ThrowSmoke(soldier, to) return Inf.Throw(soldier, to, false) end
--- The member of Members nearest Pos inside squared distance BestD (riflemen only when Rifle), and its squared distance;
--- Best is the running pick when scanning several squads.
local function Nearest(members, pos, bestDistSq, rifle, nearestSoFar)
	for _, soldier in ipairs(members) do
		if IsValid(soldier) and not (rifle and soldier.PB_AT) then
			local distSq = soldier:GetPos():DistToSqr(pos)
			if distSq < bestDistSq then nearestSoFar, bestDistSq = soldier, distSq end
		end
	end
	return nearestSoFar, bestDistSq
end

-- Launcher pickup: when an anti-armour soldier with missiles left falls, his launcher lies where he fell
-- (squad.Launcher) for PICKUP_LIFE s; the squad's nearest rifleman within PICKUP_REACH runs there and, within PICKUP_R,
-- takes it up with the missiles left in it (Inf.ArmAT). Nobody in reach or too late: it is lost.
Inf.PICKUP_R, Inf.PICKUP_REACH, Inf.PICKUP_LIFE = 80, 1500, 60
--- One step of Squad's pickup at Now: "going" while a rifleman runs to it, the soldier who took it up, or nil (lost).
function Inf.Pickup(squad, now)
	local launcher = squad.Launcher
	if not launcher then return end
	local best, bestDistSq
	if now <= launcher.Until then best, bestDistSq = Nearest(squad.Members, launcher.Pos, Inf.PICKUP_REACH * Inf.PICKUP_REACH, true) end
	if not best then squad.Launcher = nil return end
	if bestDistSq <= Inf.PICKUP_R * Inf.PICKUP_R then
		squad.Launcher = nil
		Inf.ArmAT(best)
		best.PB_ATAmmo = launcher.Ammo
		return best
	end
	if best.PB_Goal ~= launcher.Pos then Run(best, launcher.Pos) end
	best.PB_ScootUntil = now + 2 -- the squad brain leaves him to it
	return "going"
end
-- Satchel charges: a squad (not a crew going home, not prisoners, not riding) within SATCHEL_REACH of a hostile vehicle
-- moving slower than SATCHEL_STILL sends one rifleman, at most once per SATCHEL_EVERY s; he runs to it and, within
-- SATCHEL_PLANT_R, plants a real charge parented to it that goes off SATCHEL_FUSE s later as a SATCHEL_FILLER kg blast
-- credited to him. He gives up after SATCHEL_LIFE s or when the vehicle is gone. A player who uses a planted charge
-- tears it off (Inf.TearOff), and so does the nearest soldier of the vehicle's side within CLEAR_REACH (he runs to it and
-- pulls it off within CLEAR_R; Inf.ChargeClearer). Players plant them too (pb_satchel): on foot, within PLAYER_SATCHEL_R of a hostile vehicle
-- (a hostile PB unit, or one owned by a hostile player), SATCHEL_COST side supply, one per PLAYER_SATCHEL_EVERY s.
Inf.SATCHEL_MODEL, Inf.SATCHEL_REACH, Inf.SATCHEL_STILL, Inf.SATCHEL_EVERY = "models/weapons/w_slam.mdl", 1200, 30, 90
Inf.SATCHEL_PLANT_R, Inf.SATCHEL_FUSE, Inf.SATCHEL_FILLER, Inf.SATCHEL_LIFE = 110, 5, 5, 30
Inf.PLAYER_SATCHEL_R, Inf.SATCHEL_COST, Inf.PLAYER_SATCHEL_EVERY = 120, 15, 30
Inf.CLEAR_REACH, Inf.CLEAR_R = 600, 120
Inf.Charges = Inf.Charges or {} -- { Ent, Side, Pos } planted charges
--- The soldier who clears charge C ({ Pos, Side }) and whether he is close enough to pull it off now; nil: nobody near.
function Inf.ChargeClearer(charge, squads, hostile)
	if not charge.Side then return end
	local best, bestDistSq = nil, Inf.CLEAR_REACH * Inf.CLEAR_REACH
	for _, squad in ipairs(squads) do
		if not squad.Captive and squad.Base and (squad.Base == charge.Side or not hostile(squad.Base, charge.Side)) then
			best, bestDistSq = Nearest(squad.Members, charge.Pos, bestDistSq, false, best)
		end
	end
	if best then return best, bestDistSq <= Inf.CLEAR_R * Inf.CLEAR_R end
end
--- Whether a player can plant a charge: Dist to the vehicle, whether it is hostile, side Points, Now, ReadyAt.
function Inf.CanSatchel(dist, hostile, points, now, readyAt)
	if now < readyAt then return false, "You are still rigging the last charge." end
	if dist > Inf.PLAYER_SATCHEL_R or not hostile then return false, "Get right up against an enemy vehicle." end
	if points < Inf.SATCHEL_COST then return false, "Your side needs " .. Inf.SATCHEL_COST .. " supply for a charge." end
	return true
end
--- Ply plants a charge on the hostile vehicle they aim at. Returns true, or false and why.
function Inf.PlayerSatchel(ply)
	local side = IsValid(ply) and PB.PlayerBase and PB.PlayerBase(ply)
	if not IsValid(side) then return false, "Join a side first (PB menu)." end
	if ply:InVehicle() then return false, "Get out to plant a charge." end
	local trace = ply:GetEyeTrace()
	local ent = trace.Entity
	if not IsValid(ent) or ent:IsWorld() then return false, "Get right up against an enemy vehicle." end
	local unit, owner = ent.PB_Unit, ent.CPPIGetOwner and ent:CPPIGetOwner()
	local victim = unit and unit.Base or IsValid(owner) and PB.PlayerBase(owner) or nil
	local hostile = (unit and unit.Alive and IsValid(unit.Base) and PB.BasesHostile(side, unit.Base)) or (not unit and IsValid(owner) and owner ~= ply and PB.PlayerHostileTo(owner, side)) or false
	local now = CurTime()
	local ok, why = Inf.CanSatchel(trace.HitPos:Distance(ply:GetShootPos()), hostile, side:GetPoints(), now, ply.PB_SatchelAt or 0)
	if not ok then return false, why end
	if not Inf.Plant(ply, ent, victim) then return false, "The charge would not stick." end
	side:SetPoints(side:GetPoints() - Inf.SATCHEL_COST)
	ply.PB_SatchelAt = now + Inf.PLAYER_SATCHEL_EVERY
	return true
end
--- Sapper and target ({ Ent, Pos, Speed, Base | Ply }) for Squad now, or nil (spends the cooldown when one goes).
function Inf.SatchelTarget(squad, targets, now, hostile)
	if now < (squad.NextSatchel or 0) or not squad.Pos or squad.Bailed or squad.Captive or squad.Riding then return end
	local best, bestDistSq = nil, Inf.SATCHEL_REACH * Inf.SATCHEL_REACH
	for _, target in ipairs(targets) do
		if target.Speed < Inf.SATCHEL_STILL and hostile(squad.Base, target) then
			local distSq = target.Pos:DistToSqr(squad.Pos)
			if distSq < bestDistSq then best, bestDistSq = target, distSq end
		end
	end
	if not best then return end
	for _, n in ipairs(squad.Members) do
		if IsValid(n) and not n.PB_AT then
			squad.NextSatchel = now + Inf.SATCHEL_EVERY
			return n, best
		end
	end
end
--- Soldier (or player) N plants a charge on Ent, a vehicle of side Side (nil: nobody clears it).
function Inf.Plant(soldier, ent, side)
	local e = Prop(Inf.SATCHEL_MODEL, ent:NearestPoint(soldier:EyePos()), soldier:GetAngles())
	if not e then return false end
	e:SetParent(ent)
	e.PB_Satchel = true
	Inf.Charges[#Inf.Charges + 1] = { Ent = e, Side = side, Pos = e:GetPos() }
	e:EmitSound("weapons/slam/mine_mode.wav", 75)
	if soldier.RestartGesture then pcall(soldier.RestartGesture, soldier, ACT_GESTURE_RANGE_ATTACK_THROW) end
	timer.Simple(Inf.SATCHEL_FUSE, function()
		if not IsValid(e) then return end
		local pos = e:GetPos()
		e:Remove()
		PB.Boom(pos, Inf.SATCHEL_FILLER, IsValid(soldier) and soldier or nil)
	end)
	return true
end
--- A player used Ent: a planted charge is torn off (true); anything else is left alone (false).
function Inf.TearOff(ent)
	if not (IsValid(ent) and ent.PB_Satchel) then return false end
	ent.PB_Satchel = nil
	ent:Remove()
	return true
end
--- One step of Squad's charge run at Now.
function Inf.SatchelStep(squad, now)
	local job = squad.Satchel
	local sapper, ent = job.Sapper, job.Target.Ent
	if not (IsValid(sapper) and IsValid(ent)) or now > job.Until or squad.Captive or squad.Riding then squad.Satchel = nil return end
	local pos = ent:GetPos()
	if sapper:GetPos():DistToSqr(pos) <= Inf.SATCHEL_PLANT_R * Inf.SATCHEL_PLANT_R then
		squad.Satchel = nil
		if Inf.Plant(sapper, ent, job.Side) and squad.Pos then Run(sapper, squad.Pos) sapper.PB_ScootUntil = now + Inf.SATCHEL_FUSE end -- and away before it goes
		return
	end
	if not (sapper.PB_Goal and sapper.PB_Goal:DistToSqr(pos) < 100 * 100) then Run(sapper, pos) end
	sapper.PB_ScootUntil = now + 2
end

local Targets, TargetPool, TargetN = {}, {}, 0 -- this tick's targets; the pool keeps their tables across ticks
local function AddTarget(ent, speed, base, ply)
	TargetN = TargetN + 1
	local target = TargetPool[TargetN] or {}
	TargetPool[TargetN], Targets[TargetN] = target, target
	target.Ent, target.Pos, target.Speed, target.Base, target.Ply = ent, ent:GetPos(), speed, base, ply
end
local function SatchelHostile(base, target)
	if target.Ply then return PB.PlayerHostileTo(target.Ply, base) end
	return IsValid(target.Base) and PB.BasesHostile(base, target.Base)
end

if hook and hook.Add then
	if concommand and concommand.Add then
		concommand.Add("pb_satchel", function(ply)
			local ok, why = Inf.PlayerSatchel(ply)
			if PB.NotifyPlayer then PB.NotifyPlayer(ply, ok and "Charge planted: it goes in " .. Inf.SATCHEL_FUSE .. " s. Get clear." or why, ok and Color(130, 230, 140) or Color(255, 110, 90)) end
		end, nil, "Plant a satchel charge on the enemy vehicle you are touching (costs your side supply).")
	end
	hook.Add("PlayerUse", "PB_Satchel", function(ply, ent)
		if not Inf.TearOff(ent) then return end
		if PB.NotifyPlayer then PB.NotifyPlayer(ply, "You tore the charge off.", Color(130, 230, 140)) end
		return false
	end)
	hook.Add("PB_NPCKilled", "PB_ATPickup", function(npc)
		local squad = npc.PB_AT and npc.PB_Squad
		if squad and #squad.Members > 1 then squad.Launcher = { Pos = npc:GetPos(), Ammo = npc.PB_ATAmmo, Until = CurTime() + Inf.PICKUP_LIFE } end
	end)
end
if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("at_pickup", 1, function()
		local now = CurTime()
		for _, squad in ipairs(Inf.Squads or {}) do if squad.Launcher then Inf.Pickup(squad, now) end end
	end)
	PB.Sched.Every("satchel", 1, function()
		local squads = Inf.Squads or {}
		if #squads == 0 then return end
		TargetN = 0
		for _, unit in ipairs(PB.Units and PB.Units.List or {}) do
			if unit.Alive and IsValid(unit.Baseplate) and IsValid(unit.Base) then AddTarget(unit.Baseplate, unit.Vel and unit.Vel:Length() or 0, unit.Base, nil) end
		end
		for _, ply in ipairs(player.GetHumans()) do
			local vehicleRoot = ply:InVehicle() and ply:GetVehicle()
			while IsValid(vehicleRoot) and IsValid(vehicleRoot:GetParent()) do vehicleRoot = vehicleRoot:GetParent() end
			if IsValid(vehicleRoot) then AddTarget(vehicleRoot, vehicleRoot:GetVelocity():Length(), nil, ply) end
		end
		for i = TargetN + 1, #Targets do Targets[i] = nil end
		local now = CurTime()
		for _, squad in ipairs(squads) do
			if squad.Satchel then Inf.SatchelStep(squad, now)
			elseif IsValid(squad.Base) then
				local sapper, target = Inf.SatchelTarget(squad, Targets, now, SatchelHostile)
				if sapper then squad.Satchel = { Sapper = sapper, Target = { Ent = target.Ent }, Side = target.Base or (target.Ply and PB.PlayerBase(target.Ply)) or nil, Until = now + Inf.SATCHEL_LIFE } end
			end
		end
		local charges = Inf.Charges
		for i = #charges, 1, -1 do
			local charge = charges[i]
			if not (IsValid(charge.Ent) and charge.Ent.PB_Satchel) then table.remove(charges, i)
			else
				charge.Pos = charge.Ent:GetPos()
				local clearer, inReach = Inf.ChargeClearer(charge, squads, PB.BasesHostile)
				if inReach then
					Inf.TearOff(charge.Ent)
					table.remove(charges, i)
					if PB.NotifySide and IsValid(charge.Side) then PB.NotifySide(charge.Side, "Your infantry tore an enemy charge off one of our vehicles.", Color(130, 230, 140)) end
				elseif clearer and not (clearer.PB_Goal and clearer.PB_Goal:DistToSqr(charge.Pos) < 60 * 60) then
					Run(clearer, charge.Pos)
					clearer.PB_ScootUntil = now + 2
				end
			end
		end
	end)
end

-- Squad posture against a hostile vehicle: riflemen to hidden spots (or screening forward on open ground), the AT
--- soldier left to the AT job (it peeks, fires and scoots). Returns true when it moved the squad.
function Inf.TakeCover(squad, members, center, threat, now)
	local spots = Inf.CoverSpots(squad, center, threat, now)
	local hiddenCount = 0
	for _, spot in ipairs(spots) do if spot.Hidden then hiddenCount = hiddenCount + 1 end end
	local fwd = threat - center
	fwd.z = 0
	fwd:Normalize()
	local side = fwd:Cross(UP)
	if Inf.SmokeDue(squad, now, hiddenCount) then -- caught in the open: a rifleman screens the squad from the vehicle
		for _, soldier in ipairs(members) do
			if IsValid(soldier) and not soldier.PB_AT then Inf.ThrowSmoke(soldier, center + fwd * Inf.NADE_AHEAD) break end
		end
	end
	local hiddenSlot, screenIndex = 0, 0
	for _, soldier in ipairs(members) do
		if IsValid(soldier) and not soldier.PB_AT and now >= (soldier.PB_ScootUntil or 0) then
			local goal
			if hiddenCount > 0 then
				hiddenSlot = hiddenSlot % hiddenCount + 1
				local hiddenSeen = 0
				for _, spot in ipairs(spots) do if spot.Hidden then hiddenSeen = hiddenSeen + 1 if hiddenSeen == hiddenSlot then goal = spot.Pos end end end
			else
				screenIndex = screenIndex + 1 -- open ground: a loose screen between the vehicle and the launcher, spread so one burst hits one man
				goal = center + fwd * 260 + side * ((screenIndex % 2 == 0 and 1 or -1) * math.ceil(screenIndex / 2) * 220)
			end
			if not (soldier.PB_Goal and soldier.PB_Goal:DistToSqr(goal) < 120 * 120) and soldier:GetPos():DistToSqr(goal) > 100 * 100 then Run(soldier, goal) end
		end
	end
	return true
end
