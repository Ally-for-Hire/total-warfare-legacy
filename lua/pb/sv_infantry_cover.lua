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

local function Blocked(a, b)
	Tr.start, Tr.endpos = a, b
	util.TraceLine(Tr)
	return Out.Hit or (PB.Strike and PB.Strike.Blocks(a, b)) -- smoke and placed cover (sv_fort.lua)
end

--- Up to 6 spots { Pos, Hidden, Peek } near From against a threat at Threat, best first (cached per squad).
function Inf.CoverSpots(squad, from, threat, now)
	local c = squad.Cover
	if c and now < c.Until and c.From:DistToSqr(from) < 300 * 300 and c.Threat:DistToSqr(threat) < 600 * 600 then return c.Spots end
	c = c or { Spots = {} }
	squad.Cover = c
	c.From, c.Threat, c.Until = from * 1, threat * 1, now + TTL
	local yaw = (from - threat):Angle().y
	local far = from:Distance(threat)
	local n = 0
	for _, d in ipairs(DISTS) do
		for _, y in ipairs(YAWS) do
			local p = from + Angle(0, yaw + y, 0):Forward() * d
			Tr.start, Tr.endpos = p + UP * 80, p - UP * 260
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid and Out.HitNormal.z > 0.7 then
				local g = Out.HitPos
				local hidden = Blocked(threat, g + UP * 36)
				n = n + 1
				local e = Cands[n]
				e.Pos, e.Hidden, e.Peek = g, hidden, false
				-- hidden first, then farther from the threat, then shorter run
				e.S = (hidden and 2 or 0) + math.Clamp((g:Distance(threat) - far) / 600, -0.5, 0.5) - d / 1500
			end
		end
	end
	table.sort(Cands, function(a, b) return (a.S or -9) > (b.S or -9) end)
	local spots = c.Spots
	for i = 1, KEEP do
		local e = Cands[i]
		if i <= n and e.Pos then
			local s = spots[i] or {}
			spots[i] = s
			s.Pos, s.Hidden = e.Pos, e.Hidden
			s.Peek = e.Hidden and not Blocked(threat, e.Pos + UP * 64)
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
	local p = npc:GetPos()
	local best
	for _, s in ipairs(Inf.CoverSpots(squad, p, threat, now)) do
		if s.Hidden and s.Pos:DistToSqr(p) > 90 * 90 then best = s.Pos break end
	end
	if not best then
		local side = (threat - p):Cross(UP)
		side.z = 0
		side:Normalize()
		best = p + side * (math.random() < 0.5 and -260 or 260)
	end
	npc.PB_ScootUntil = now + 3.5
	Run(npc, best)
end

--- The best target is hidden: go to a cached Peek spot, else one of six ring spots that can see it (TPG ring).
function Inf.SeekShot(npc, squad, tp, now)
	if now < (npc.PB_ATSeek or 0) then return end
	npc.PB_ATSeek = now + 5
	local c = squad.Cover
	if c and now < c.Until and c.Threat:DistToSqr(tp) < 600 * 600 then
		for _, s in ipairs(c.Spots) do if s.Peek then Run(npc, s.Pos) return end end
	end
	local base = npc:GetPos()
	local yaw = (tp - base):Angle().y
	for _, dist in ipairs({ 220, 420 }) do
		for _, off in ipairs({ 0, -60, 60 }) do
			local spot = base + Angle(0, yaw + off, 0):Forward() * dist
			Tr.start, Tr.endpos = spot + UP * 64, spot - UP * 200
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid then
				local ground = Out.HitPos
				if not Blocked(ground + UP * 60, tp) then Run(npc, ground) return end
			end
		end
	end
end

--- Nearest hostile vehicle within Radius of the squad (shared AT target list), or nil.
function Inf.VehicleThreat(squad, from, now, radius)
	if not Inf.ATTargets then return end
	local best, bestD = nil, radius * radius
	for _, t in ipairs(Inf.ATTargets(now)) do
		if t.P then
			local d = t.P:DistToSqr(from)
			if d < bestD and Inf.ATHostile(squad, t) then best, bestD = t, d end
		end
	end
	return best
end

---- Whether vehicle target T hunts Squad: a PB vehicle aiming at one of its soldiers, or any vehicle (a player's by its
--- driver) whose toll on the squad's side (Intel: our cost it killed, fading) is at least one soldier.
function Inf.Hunted(squad, t, now)
	local u = t.Unit
	local n = u and u.Target and u.Target.Npc
	if n and IsValid(n) and n.PB_Squad == squad then return true end
	local key = u and u.Id or (t.Ply and IsValid(t.Ply) and "p" .. t.Ply:UserID())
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
function Inf.OnFoot(e)
	if e:IsPlayer() then return not e:InVehicle() end
	return e:IsNPC() or e:IsNextBot()
end

--- Who of Members throws a frag now and where: thrower, mark; nil when none (spends the cooldown when one does).
function Inf.FragTarget(squad, members, now)
	if squad.Captive or now < (squad.NextNade or 0) then return end
	local lo, hi, safe = Inf.FRAG_MIN * Inf.FRAG_MIN, Inf.FRAG_MAX * Inf.FRAG_MAX, Inf.FRAG_SAFE * Inf.FRAG_SAFE
	for _, n in ipairs(members) do
		local e = IsValid(n) and not n.PB_AT and n:GetEnemy()
		if e and IsValid(e) and Inf.OnFoot(e) then
			local mark = e:GetPos()
			local d = n:GetPos():DistToSqr(mark)
			local clear = d >= lo and d <= hi
			for _, m in ipairs(members) do
				if clear and m ~= n and IsValid(m) and m:GetPos():DistToSqr(mark) < safe then clear = false end
			end
			if clear then
				squad.NextNade = now + Inf.NADE_EVERY
				return n, mark
			end
		end
	end
end

--- Launch velocity that carries a throw from From to To in T s under gravity G.
function Inf.NadeVel(from, to, t, g)
	return Vector((to.x - from.x) / t, (to.y - from.y) / t, (to.z - from.z) / t + 0.5 * g * t)
end

--- Whether Squad throws smoke now (Hid: hidden cover spots it has); spends the squad's cooldown when it does.
function Inf.SmokeDue(squad, now, hid)
	if hid > 0 or now < (squad.NextNade or 0) then return false end
	squad.NextNade = now + Inf.NADE_EVERY
	return true
end

--- A small debris prop of Model at Pos (grenades, charges); nil when the entity limit refuses it.
local function Prop(model, pos, ang)
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return end
	e:SetModel(model)
	e:SetPos(pos)
	if ang then e:SetAngles(ang) end
	e:Spawn()
	e:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	return e
end

--- Soldier N throws a grenade at To (Frag: a frag, else smoke). True when thrown.
function Inf.Throw(n, to, frag)
	if not IsValid(n) then return false end
	local from = n:EyePos()
	local e = Prop(frag and Inf.FRAG_MODEL or Inf.NADE_MODEL, from + (to - from):GetNormalized() * 20)
	if not e then return false end
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:SetVelocity(Inf.NadeVel(from, to, Inf.NADE_FLIGHT, -physenv.GetGravity().z)) ph:AddAngleVelocity(Vector(300, 200, 0)) end
	if n.RestartGesture then pcall(n.RestartGesture, n, ACT_GESTURE_RANGE_ATTACK_THROW) end
	timer.Simple(Inf.NADE_FUSE, function()
		if not IsValid(e) then return end
		local p = e:GetPos()
		if frag then
			e:Remove()
			PB.Boom(p, Inf.FRAG_FILLER, IsValid(n) and n or nil)
			return
		end
		e:EmitSound("weapons/smokegrenade/sg_explode.wav", 80)
		if PB.Strike then
			PB.Strike.Smoke(p, NADE_SMOKE)
			PB.Strike.Screen(p + Vector(0, 0, 50), Inf.NADE_R, Inf.NADE_LIFE, CurTime())
		end
		SafeRemoveEntityDelayed(e, Inf.NADE_LIFE)
	end)
	return true
end
function Inf.ThrowSmoke(n, to) return Inf.Throw(n, to, false) end
--- The member of Members nearest Pos inside squared distance BestD (riflemen only when Rifle), and its squared distance;
--- Best is the running pick when scanning several squads.
local function Nearest(members, pos, bestD, rifle, best)
	for _, n in ipairs(members) do
		if IsValid(n) and not (rifle and n.PB_AT) then
			local d = n:GetPos():DistToSqr(pos)
			if d < bestD then best, bestD = n, d end
		end
	end
	return best, bestD
end

-- Launcher pickup: when an anti-armour soldier with missiles left falls, his launcher lies where he fell
-- (squad.Launcher) for PICKUP_LIFE s; the squad's nearest rifleman within PICKUP_REACH runs there and, within PICKUP_R,
-- takes it up with the missiles left in it (Inf.ArmAT). Nobody in reach or too late: it is lost.
Inf.PICKUP_R, Inf.PICKUP_REACH, Inf.PICKUP_LIFE = 80, 1500, 60
--- One step of Squad's pickup at Now: "going" while a rifleman runs to it, the soldier who took it up, or nil (lost).
function Inf.Pickup(squad, now)
	local l = squad.Launcher
	if not l then return end
	local best, bestD
	if now <= l.Until then best, bestD = Nearest(squad.Members, l.Pos, Inf.PICKUP_REACH * Inf.PICKUP_REACH, true) end
	if not best then squad.Launcher = nil return end
	if bestD <= Inf.PICKUP_R * Inf.PICKUP_R then
		squad.Launcher = nil
		Inf.ArmAT(best)
		best.PB_ATAmmo = l.Ammo
		return best
	end
	if best.PB_Goal ~= l.Pos then Run(best, l.Pos) end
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
function Inf.ChargeClearer(c, squads, hostile)
	if not c.Side then return end
	local best, bestD = nil, Inf.CLEAR_REACH * Inf.CLEAR_REACH
	for _, s in ipairs(squads) do
		if not s.Captive and s.Base and (s.Base == c.Side or not hostile(s.Base, c.Side)) then
			best, bestD = Nearest(s.Members, c.Pos, bestD, false, best)
		end
	end
	if best then return best, bestD <= Inf.CLEAR_R * Inf.CLEAR_R end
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
	local tr = ply:GetEyeTrace()
	local ent = tr.Entity
	if not IsValid(ent) or ent:IsWorld() then return false, "Get right up against an enemy vehicle." end
	local u, owner = ent.PB_Unit, ent.CPPIGetOwner and ent:CPPIGetOwner()
	local victim = u and u.Base or IsValid(owner) and PB.PlayerBase(owner) or nil
	local hostile = (u and u.Alive and IsValid(u.Base) and PB.BasesHostile(side, u.Base)) or (not u and IsValid(owner) and owner ~= ply and PB.PlayerHostileTo(owner, side)) or false
	local now = CurTime()
	local ok, why = Inf.CanSatchel(tr.HitPos:Distance(ply:GetShootPos()), hostile, side:GetPoints(), now, ply.PB_SatchelAt or 0)
	if not ok then return false, why end
	if not Inf.Plant(ply, ent, victim) then return false, "The charge would not stick." end
	side:SetPoints(side:GetPoints() - Inf.SATCHEL_COST)
	ply.PB_SatchelAt = now + Inf.PLAYER_SATCHEL_EVERY
	return true
end
--- Sapper and target ({ Ent, Pos, Speed, Base | Ply }) for Squad now, or nil (spends the cooldown when one goes).
function Inf.SatchelTarget(squad, targets, now, hostile)
	if now < (squad.NextSatchel or 0) or not squad.Pos or squad.Bailed or squad.Captive or squad.Riding then return end
	local best, bestD = nil, Inf.SATCHEL_REACH * Inf.SATCHEL_REACH
	for _, t in ipairs(targets) do
		if t.Speed < Inf.SATCHEL_STILL and hostile(squad.Base, t) then
			local d = t.Pos:DistToSqr(squad.Pos)
			if d < bestD then best, bestD = t, d end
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
function Inf.Plant(n, ent, side)
	local e = Prop(Inf.SATCHEL_MODEL, ent:NearestPoint(n:EyePos()), n:GetAngles())
	if not e then return false end
	e:SetParent(ent)
	e.PB_Satchel = true
	Inf.Charges[#Inf.Charges + 1] = { Ent = e, Side = side, Pos = e:GetPos() }
	e:EmitSound("weapons/slam/mine_mode.wav", 75)
	if n.RestartGesture then pcall(n.RestartGesture, n, ACT_GESTURE_RANGE_ATTACK_THROW) end
	timer.Simple(Inf.SATCHEL_FUSE, function()
		if not IsValid(e) then return end
		local p = e:GetPos()
		e:Remove()
		PB.Boom(p, Inf.SATCHEL_FILLER, IsValid(n) and n or nil)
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
	local n, ent = job.Sapper, job.Target.Ent
	if not (IsValid(n) and IsValid(ent)) or now > job.Until or squad.Captive or squad.Riding then squad.Satchel = nil return end
	local p = ent:GetPos()
	if n:GetPos():DistToSqr(p) <= Inf.SATCHEL_PLANT_R * Inf.SATCHEL_PLANT_R then
		squad.Satchel = nil
		if Inf.Plant(n, ent, job.Side) and squad.Pos then Run(n, squad.Pos) n.PB_ScootUntil = now + Inf.SATCHEL_FUSE end -- and away before it goes
		return
	end
	if not (n.PB_Goal and n.PB_Goal:DistToSqr(p) < 100 * 100) then Run(n, p) end
	n.PB_ScootUntil = now + 2
end

local Targets, TargetPool, TargetN = {}, {}, 0 -- this tick's targets; the pool keeps their tables across ticks
local function AddTarget(ent, speed, base, ply)
	TargetN = TargetN + 1
	local t = TargetPool[TargetN] or {}
	TargetPool[TargetN], Targets[TargetN] = t, t
	t.Ent, t.Pos, t.Speed, t.Base, t.Ply = ent, ent:GetPos(), speed, base, ply
end
local function SatchelHostile(base, t)
	if t.Ply then return PB.PlayerHostileTo(t.Ply, base) end
	return IsValid(t.Base) and PB.BasesHostile(base, t.Base)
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
		local sq = npc.PB_AT and npc.PB_Squad
		if sq and #sq.Members > 1 then sq.Launcher = { Pos = npc:GetPos(), Ammo = npc.PB_ATAmmo, Until = CurTime() + Inf.PICKUP_LIFE } end
	end)
end
if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("at_pickup", 1, function()
		local now = CurTime()
		for _, s in ipairs(Inf.Squads or {}) do if s.Launcher then Inf.Pickup(s, now) end end
	end)
	PB.Sched.Every("satchel", 1, function()
		local squads = Inf.Squads or {}
		if #squads == 0 then return end
		TargetN = 0
		for _, u in ipairs(PB.Units and PB.Units.List or {}) do
			if u.Alive and IsValid(u.Baseplate) and IsValid(u.Base) then AddTarget(u.Baseplate, u.Vel and u.Vel:Length() or 0, u.Base, nil) end
		end
		for _, p in ipairs(player.GetHumans()) do
			local root = p:InVehicle() and p:GetVehicle()
			while IsValid(root) and IsValid(root:GetParent()) do root = root:GetParent() end
			if IsValid(root) then AddTarget(root, root:GetVelocity():Length(), nil, p) end
		end
		for i = TargetN + 1, #Targets do Targets[i] = nil end
		local now = CurTime()
		for _, s in ipairs(squads) do
			if s.Satchel then Inf.SatchelStep(s, now)
			elseif IsValid(s.Base) then
				local n, t = Inf.SatchelTarget(s, Targets, now, SatchelHostile)
				if n then s.Satchel = { Sapper = n, Target = { Ent = t.Ent }, Side = t.Base or (t.Ply and PB.PlayerBase(t.Ply)) or nil, Until = now + Inf.SATCHEL_LIFE } end
			end
		end
		local charges = Inf.Charges
		for i = #charges, 1, -1 do
			local c = charges[i]
			if not (IsValid(c.Ent) and c.Ent.PB_Satchel) then table.remove(charges, i)
			else
				c.Pos = c.Ent:GetPos()
				local n, close = Inf.ChargeClearer(c, squads, PB.BasesHostile)
				if close then
					Inf.TearOff(c.Ent)
					table.remove(charges, i)
					if PB.NotifySide and IsValid(c.Side) then PB.NotifySide(c.Side, "Your infantry tore an enemy charge off one of our vehicles.", Color(130, 230, 140)) end
				elseif n and not (n.PB_Goal and n.PB_Goal:DistToSqr(c.Pos) < 60 * 60) then
					Run(n, c.Pos)
					n.PB_ScootUntil = now + 2
				end
			end
		end
	end)
end

-- Squad posture against a hostile vehicle: riflemen to hidden spots (or screening forward on open ground), the AT
--- soldier left to the AT job (it peeks, fires and scoots). Returns true when it moved the squad.
function Inf.TakeCover(squad, members, center, threat, now)
	local spots = Inf.CoverSpots(squad, center, threat, now)
	local hid = 0
	for _, s in ipairs(spots) do if s.Hidden then hid = hid + 1 end end
	local fwd = threat - center
	fwd.z = 0
	fwd:Normalize()
	local side = fwd:Cross(UP)
	if Inf.SmokeDue(squad, now, hid) then -- caught in the open: a rifleman screens the squad from the vehicle
		for _, n in ipairs(members) do
			if IsValid(n) and not n.PB_AT then Inf.ThrowSmoke(n, center + fwd * Inf.NADE_AHEAD) break end
		end
	end
	local k, r = 0, 0
	for _, n in ipairs(members) do
		if IsValid(n) and not n.PB_AT and now >= (n.PB_ScootUntil or 0) then
			local goal
			if hid > 0 then
				k = k % hid + 1
				local i = 0
				for _, s in ipairs(spots) do if s.Hidden then i = i + 1 if i == k then goal = s.Pos end end end
			else
				r = r + 1 -- open ground: a loose screen between the vehicle and the launcher, spread so one burst hits one man
				goal = center + fwd * 260 + side * ((r % 2 == 0 and 1 or -1) * math.ceil(r / 2) * 220)
			end
			if not (n.PB_Goal and n.PB_Goal:DistToSqr(goal) < 120 * 120) and n:GetPos():DistToSqr(goal) > 100 * 100 then Run(n, goal) end
		end
	end
	return true
end
