-- Rebel technicals: Half-Life 2's scout buggy (and the Episode 2 jalopy where mounted) as a squad's own ride. A rebel
-- rifle squad near home with a long way to go takes one, drives to near its goal and gets down; in a firefight on the
-- way the driver pulls up, the others jump off and one man stays on the mounted gun. The crew are ordinary soldiers
-- (seats and climbing: sv_infantry_board.lua), so enemies shoot them as usual. The body is moved along the walking
-- graph's route, not simulated, and only ever appears or goes where no player can see it.
TW = TW or {}
local T = TW.Technicals or {}
TW.Technicals = T
T.List = T.List or {}

T.MODELS = { "models/buggy.mdl", "models/vehicle.mdl" }
T.PER_BASE = 2
T.HEALTH = 450
T.FAR, T.STOP = 3000, 700   -- u: how far a goal must be to drive, and where they get down short of it
T.HOME = 2500               -- u from the HQ a squad may take one
T.SPEED, T.ACCEL, T.TURN = 420, 260, 80 -- u/s, u/s2, deg/s
T.GUN_RANGE, T.GUN_DMG = 3500, 7
T.WRECK_FOR, T.IDLE_FOR, T.AGAIN = 40, 60, 90

local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt
local Down, Level = Vector(0, 0, 300), Vector(0, 0, 40)

local function Flat(a, b) local x, y = a.x - b.x, a.y - b.y return sqrt(x * x + y * y) end

local function World(from, to, ignore)
	return util.TraceLine({ start = from, endpos = to, mask = MASK_SOLID_BRUSHONLY, filter = ignore })
end

local function Model()
	local out = {}
	for _, path in ipairs(T.MODELS) do if util.IsValidModel(path) then out[#out + 1] = path end end
	return out[math.random(max(#out, 1))]
end

for _, path in ipairs(T.MODELS) do if util.IsValidModel and util.IsValidModel(path) then util.PrecacheModel(path) end end

local function Hidden(pos) return TW.Infantry.InView ~= nil and not TW.Infantry.InView(pos) end

--- Three places on the body (local; Half-Life 2 vehicles face +y): driver, passenger, gunner at the back.
local function Seats(ent)
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local w, l, h = maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z
	local function Seat(x, y, z)
		local side = x >= 0 and 1 or -1
		return { At = Vector(x, y, z), Yaw = 90, Face = Vector(side * w / 2, y, 0), Door = Vector(side * (w / 2 + 30), y, 0) }
	end
	local mid = mins.y + l * 0.45
	return { Seat(-w * 0.18, mid, mins.z + h * 0.3), Seat(w * 0.18, mid, mins.z + h * 0.3), Seat(0, mins.y + l * 0.18, mins.z + h * 0.45) }
end

--- A technical for Squad beside it, or nil: only on open flat ground nobody is looking at.
function T.Spawn(squad)
	local model, pos = Model(), squad.Pos
	if not (model and pos) then return end
	for i = 0, 5 do
		local a = i * math.pi / 3
		local at = Vector(pos.x + math.cos(a) * 220, pos.y + math.sin(a) * 220, pos.z + 80)
		local ground = World(at, at - Down)
		if ground.Hit and not ground.StartSolid and ground.HitNormal.z > 0.85 and Hidden(ground.HitPos) then
			local spot = ground.HitPos + Vector(0, 0, 4)
			local clear = util.TraceHull({ start = spot + Level, endpos = spot + Level, mins = Vector(-90, -90, 0), maxs = Vector(90, 90, 60), mask = MASK_SOLID })
			if not clear.Hit then
				local ent = ents.Create("prop_physics")
				if not IsValid(ent) then return end
				ent:SetModel(model)
				ent:SetPos(spot)
				ent:Spawn()
				local phys = ent:GetPhysicsObject()
				if IsValid(phys) then phys:EnableMotion(false) end
				ent:SetCollisionGroup(COLLISION_GROUP_WORLD) -- shot at and seen, never a thing that blocks or crushes
				local tech = { Ent = ent, Squad = squad, Base = squad.Base, Health = T.HEALTH, Speed = 0, Yaw = math.deg(a) }
				tech.Carrier = { Alive = true, Baseplate = ent, Pos = spot, Vel = vector_origin, TW_Seats = Seats(ent), TW_SeatsOf = ent, Footprint = 130 }
				ent:SetAngles(Angle(0, tech.Yaw - 90, 0))
				ent.TW_Tech = tech
				T.List[#T.List + 1], squad.Tech = tech, tech
				return tech
			end
		end
	end
end

local function Aboard(squad, carrier)
	local n = 0
	for _, man in ipairs(squad.Members) do if IsValid(man) and man.TW_Ride == carrier then n = n + 1 end end
	return n
end

--- Everyone but `keep` gets down; the squad goes back to its own brain.
local function GetDown(tech, keep)
	local squad = tech.Squad
	tech.Speed, tech.Carrier.Vel = 0, vector_origin
	local off = {}
	for _, man in ipairs(squad.Members) do if man ~= keep then off[#off + 1] = man end end
	TW.Infantry.Dismount({ Members = off }, tech.Carrier)
	squad.Riding, squad.Carrier = nil, nil
	tech.Gunner, tech.Path = keep, nil
end

local function Leave(tech, now)
	if tech.Squad then
		tech.Squad.NoTechUntil = now + T.AGAIN
		if tech.Squad.Tech == tech then tech.Squad.Tech = nil end
		GetDown(tech)
		tech.Squad = nil
	end
	tech.Gunner, tech.Left = nil, now
end

--- The mounted gun: a short burst at the gunner's enemy.
local function Gun(tech, now)
	local man = tech.Gunner
	if not (IsValid(man) and man.TW_Ride == tech.Carrier) then tech.Gunner = nil return false end
	local enemy = man.GetEnemy and man:GetEnemy()
	if not (enemy and IsValid(enemy)) then return false end
	local ent = tech.Ent
	local from = ent:GetPos() + Vector(0, 0, ent:OBBMaxs().z + 10)
	local to = enemy:WorldSpaceCenter()
	if from:DistToSqr(to) > T.GUN_RANGE * T.GUN_RANGE or World(from, to).Hit then return false end
	if now >= (tech.NextShot or 0) then
		tech.Shots = (tech.Shots or 0) + 1
		tech.NextShot = now + (tech.Shots % 8 == 0 and 1.4 or 0.1)
		ent:FireBullets({ Attacker = man, Damage = T.GUN_DMG, Num = 1, Src = from, Dir = (to - from):GetNormalized(), Spread = Vector(0.035, 0.035, 0),
			TracerName = "AirboatGunTracer", Tracer = 1, IgnoreEntity = man })
		local emit = TW.Emit or ent.EmitSound
		emit(ent, "Airboat.FireGunHeavy", 85, 100, 0.7, CHAN_WEAPON)
	end
	return true
end

--- Moves the body `dt` seconds along its path; false when it cannot go on.
local function Drive(tech, dt)
	local ent, path = tech.Ent, tech.Path
	local pos = ent:GetPos()
	local to = path[tech.I]
	while to and Flat(pos, to) < 140 do tech.I = tech.I + 1 to = path[tech.I] end
	if not to then return false end
	local want = math.deg(math.atan2(to.y - pos.y, to.x - pos.x))
	local err = math.NormalizeAngle(want - tech.Yaw)
	tech.Yaw = tech.Yaw + max(-T.TURN * dt, min(T.TURN * dt, err))
	local pace = abs(err) > 45 and T.SPEED * 0.3 or T.SPEED
	tech.Speed = min(pace, tech.Speed + T.ACCEL * dt)
	local rad = math.rad(tech.Yaw)
	local dx, dy = math.cos(rad), math.sin(rad)
	local step = tech.Speed * dt
	local ahead = Vector(pos.x + dx * (step + 80), pos.y + dy * (step + 80), pos.z)
	if World(pos + Level, ahead + Level).Hit then return false end
	local nx, ny = pos.x + dx * step, pos.y + dy * step
	local ground = World(Vector(nx, ny, pos.z + 60), Vector(nx, ny, pos.z - 140))
	if not ground.Hit or ground.StartSolid or ground.HitNormal.z < 0.7 then return false end
	local to3 = Vector(nx, ny, ground.HitPos.z + 4)
	local pitch = math.deg(math.atan2(to3.z - pos.z, max(step, 1)))
	tech.Pitch = (tech.Pitch or 0) + (max(-30, min(30, pitch)) - (tech.Pitch or 0)) * min(1, dt * 4)
	ent:SetPos(to3)
	tech.Carrier.Vel = Vector(dx * tech.Speed, dy * tech.Speed, 0)
	ent:SetAngles(Angle(0, tech.Yaw - 90, tech.Pitch)) -- the body faces +y, so its nose pitches by roll
	tech.Carrier.Pos = to3
	return true
end

--- Once a second per technical: who gets on, where to, and when everyone gets down.
function T.Plan(tech, now)
	local squad, carrier = tech.Squad, tech.Carrier
	if not squad then return end
	if #squad.Members == 0 or squad.EscortPly or squad.Bailed or squad.Captive then Leave(tech, now) return end
	local order = squad.Order
	local goal = order and order.Pos
	if TW.Combined and TW.Combined.Contact(squad) then
		if squad.Riding then
			local gunner
			for _, man in ipairs(squad.Members) do if IsValid(man) and man.TW_Ride == carrier and not man.TW_Climb then gunner = man end end
			GetDown(tech, gunner)
		end
		return
	end
	if not goal or order.Type == "retreat" or Flat(carrier.Pos, goal) < T.STOP then
		if squad.Riding or tech.Gunner then GetDown(tech) end
		tech.IdleSince = tech.IdleSince or now
		if now - tech.IdleSince > T.IDLE_FOR then Leave(tech, now) end
		return
	end
	if Flat(carrier.Pos, squad.Pos) > 900 and not squad.Riding then Leave(tech, now) return end
	tech.IdleSince = nil
	-- no calm wait before boarding: the squad would walk away from its ride meanwhile
	if not squad.Riding then squad.MountSeen, squad.MountFrom = now, now - TW.Infantry.CALM_S end
	TW.Infantry.Mount(squad, carrier)
	if squad.Riding then squad.Carrier = carrier end
	if (not tech.Path or Flat(tech.PathTo, goal) > 600) and now >= (tech.AskAt or 0) then
		tech.AskAt = now + 5
		TW.Nav.Request(tech, carrier.Pos, goal, nil, function(path)
			if path and #path > 0 then tech.Path, tech.PathTo, tech.I = path, goal, 1 end
		end, { Raw = true })
	end
end

function T.Wreck(tech, now, by)
	local ent = tech.Ent
	tech.Health, tech.Carrier.Alive = 0, false
	Leave(tech, now)
	tech.WreckedAt = now
	if IsValid(ent) then
		ent:SetColor(Color(45, 40, 38))
		ent:Ignite(15)
		if TW.Boom then TW.Boom(ent:GetPos() + Level, 0.6, by) end
	end
end

local function CanTake(squad)
	return squad.Kind == "rebels" and not (squad.Tech or squad.Escort or squad.EscortPly or squad.Riding or squad.Bailed or squad.Errand or squad.Swarm)
		and CurTime() >= (squad.NoTechUntil or 0) and squad.Role ~= "at" and IsValid(squad.Base) and squad.Pos and squad.Order and squad.Order.Pos and squad.Order.Type ~= "retreat"
		and Flat(squad.Pos, squad.Order.Pos) > T.FAR and Flat(squad.Pos, squad.Base:GetPos()) < T.HOME
end

--- Plans every technical, drops spent ones out of sight and gives out new ones.
function T.Think(now)
	local count = {}
	for i = #T.List, 1, -1 do
		local tech = T.List[i]
		if not IsValid(tech.Ent) then
			Leave(tech, now)
			table.remove(T.List, i)
		else
			local gone = tech.WreckedAt and now - tech.WreckedAt > T.WRECK_FOR or not tech.Squad and not tech.WreckedAt
			if gone and Hidden(tech.Ent:GetPos()) then
				tech.Ent:Remove()
				table.remove(T.List, i)
			else
				if tech.Squad then count[tech.Base] = (count[tech.Base] or 0) + 1 end
				T.Plan(tech, now)
			end
		end
	end
	for _, squad in ipairs(TW.Infantry.Squads) do
		if CanTake(squad) and (count[squad.Base] or 0) < T.PER_BASE and T.Spawn(squad) then count[squad.Base] = (count[squad.Base] or 0) + 1 end
	end
end

--- Drives and shoots, by the time that really passed.
function T.Frame(now)
	for _, tech in ipairs(T.List) do
		local dt = min(now - (tech.Moved or now), 0.1)
		tech.Moved = now
		if IsValid(tech.Ent) and tech.Squad then
			local firing = tech.Gunner and Gun(tech, now)
			local squad = tech.Squad
			if not firing and tech.Path and squad.Riding and dt > 0 and Aboard(squad, tech.Carrier) > 0 and now >= (tech.Carrier.BoardUntil or 0) then
				if not Drive(tech, dt) then Leave(tech, now) end
			else
				tech.Carrier.Vel = vector_origin -- standing: soldiers climb on only then
			end
		end
	end
end

if hook and hook.Add then
	hook.Add("Tick", "TW_Technicals", function() if T.List[1] then T.Frame(CurTime()) end end)
	hook.Add("EntityTakeDamage", "TW_Technicals", function(ent, dmg)
		local tech = ent.TW_Tech
		if not tech or tech.Health <= 0 then return end
		tech.Health = tech.Health - dmg:GetDamage()
		if tech.Health <= 0 then T.Wreck(tech, CurTime(), dmg:GetAttacker()) end
		return true
	end)
	timer.Create("TW_TechnicalsPlan", 1, 0, function()
		if TW.CV.Enabled:GetBool() and TW.Infantry and TW.Nav and TW.Nav.Ready then T.Think(CurTime()) end
	end)
end
