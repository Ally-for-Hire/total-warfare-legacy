-- Arrivals: how each side comes to the war. Every squad a base raises, for the whole war, comes through its kind's
-- entrance (the kind's Arrive, sv_infantry.lua Inf.Kinds; a kind without one marches):
--   march     walks in from out of sight behind its base, one squad after another on the same road
--   raid      walks in from out of sight on the enemy's flank
--   canister  falls from the sky in a headcrab canister on open ground between the bases; indoors it digs itself out
--   burrow    comes up out of the ground: round its base at first, later under the front
--   folk      comes as unarmed citizens nobody shoots at; near an enemy, when hurt or after FOLK_S they turn out to be
--             fighters, and the plain citizens standing by take up arms with them
-- An entrance is a row of A.Ways: Spot(home, foe, opening) gives the ground (nil: beside the base), Begin(squad, at) what
-- happens there. A new one is a new row and a kind that names it.

TW = TW or {}
TW.Arrive = TW.Arrive or {}
local A = TW.Arrive
local Inf = TW.Infantry
local rand, rad, cos, sin = math.Rand, math.rad, math.cos, math.sin

A.TRIES, A.ROAD_S = 8, 15 -- spots tried; s the squads of a column share one road
A.FLIGHT, A.LANDED_S = 5, 120 -- s a canister falls, s it lies there
A.FOLK_S, A.FOLK_R, A.BASE_R, A.CROWD_R = 40, 1100, 1500, 600 -- the longest disguise; an enemy, an enemy base, and citizens who join, this near (u)
A.DEFECT = 1 / 3 -- of the nearest army goes over to a splinter group

-- Where -----------------------------------------------------------------------------------------------------------------

--- The walkable ground nearest to X, Y that joins Home's and passes Ok(pos), or nil.
local function GroundNear(home, x, y, ok)
	local nav = TW.Nav
	local root = nav and nav.Ready and nav.Nearest(home)
	if not root then return nil end
	local node = nav.Nearest(Vector(x, y, home.z), nav.Comp[root], ok and function(_, at) return ok(at) end)
	local at = node and nav.Pos[node]
	return at and (not ok or ok(at)) and at or nil
end

--- Ground Ok accepts at Out(home, foe) -> x, y (a new draw each try), or nil.
local function Draw(home, foe, out, ok)
	for _ = 1, A.TRIES do
		local x, y = out(home, foe)
		local at = GroundNear(home, x, y, ok)
		if at then return at end
	end
end

--- A point T of the way from Home to Foe, up to Off to any side of it.
local function Along(home, foe, t, off)
	return home.x + (foe.x - home.x) * t + rand(-off, off), home.y + (foe.y - home.y) * t + rand(-off, off)
end
--- A point R from From, away from To and up to Turn degrees to either side of that.
local function Behind(from, to, r, turn)
	local yaw = math.atan2(from.y - to.y, from.x - to.x) + rad(rand(-turn, turn))
	return from.x + cos(yaw) * r, from.y + sin(yaw) * r
end
local function Unseen(at) return not (TW.SoldierWatched and TW.SoldierWatched(at)) end

local function March(home, foe) return Draw(home, foe, function() return Behind(home, foe, math.min(rand(1200, 2400), home:Distance(foe) * 0.5), 70) end, Unseen) end
--- Off to one side of the enemy's base, out of its sight.
local function Raid(home, foe)
	return Draw(home, foe, function()
		local r = math.min(rand(2200, 3200), home:Distance(foe) * 0.5)
		local yaw = math.atan2(home.y - foe.y, home.x - foe.x) + rad(rand(50, 100)) * (math.random(2) == 1 and 1 or -1)
		return foe.x + cos(yaw) * r, foe.y + sin(yaw) * r
	end, Unseen)
end
local function Sky(home, foe) return Draw(home, foe, function() return Along(home, foe, rand(0.25, 0.7), 700) end, TW.Nav.Outdoors) end
local function Under(home, foe, opening)
	return Draw(home, foe, function()
		if opening then return Behind(home, foe, rand(250, 700), 180) end
		return Along(home, foe, rand(0.35, 0.65), 600)
	end)
end

-- What happens there -----------------------------------------------------------------------------------------------------

--- Squad waits out of the world until each man's turn to come up (Man:Hold, Man:Surface: tw_soldier.lua).
local function Hold(squad) for _, man in ipairs(squad.Members) do man:Hold() end end
local function Surface(squad, over)
	for _, man in ipairs(squad.Members) do
		timer.Simple(rand(0, over), function() if IsValid(man) then man:Surface() end end)
	end
end
local function Dust(at)
	local effect = EffectData()
	effect:SetOrigin(at)
	effect:SetScale(1)
	util.Effect("ThumperDust", effect, true, true)
end

local function DigOut(squad, at)
	Hold(squad)
	timer.Simple(rand(0.5, 1.5), function() Dust(at) Surface(squad, 2) end)
end

--- A headcrab canister with no headcrabs in it: Squad climbs out where it comes down (env_headcrabcanister: it flies in
--- along its own forward, lands where it was placed, and m_bLanded says when).
local function Fall(squad, at)
	local can = TW.Nav.Outdoors(at) and ents.Create("env_headcrabcanister") or nil
	if not IsValid(can) then return DigOut(squad, at) end
	Hold(squad)
	local yaw = rand(0, 360)
	local beside = at + Angle(0, yaw, 0):Forward() * 150 -- the wreck is solid: not on top of the men
	local down = util.TraceLine({ start = beside + Vector(0, 0, 80), endpos = beside - Vector(0, 0, 160), mask = MASK_SOLID_BRUSHONLY })
	can:SetPos(down.Hit and not down.StartSolid and down.HitPos or at)
	can:SetAngles(Angle(-rand(45, 70), yaw, 0))
	for key, value in pairs({ HeadcrabType = 0, HeadcrabCount = 0, FlightSpeed = 3500, FlightTime = A.FLIGHT, StartingHeight = 0,
		Damage = 90, DamageRadius = 260, SmokeLifetime = 25, spawnflags = 8192 }) do can:SetKeyValue(key, tostring(value)) end -- 8192: land where placed
	can.TW_Squad = squad -- whoever it hits was hit by this side
	can:Spawn()
	can:Activate()
	can:Fire("FireCanister")
	squad.Base:DeleteOnRemove(can)
	SafeRemoveEntityDelayed(can, A.LANDED_S)
	local id, late = "TW_Canister" .. can:EntIndex(), CurTime() + A.FLIGHT + 4
	timer.Create(id, 0.25, 0, function()
		if IsValid(can) and not can:GetInternalVariable("m_bLanded") and CurTime() < late then return end
		timer.Remove(id)
		Surface(squad, 2.5)
	end)
end

local PLAIN = { "models/humans/group01/male_0%d.mdl", "models/humans/group01/female_0%d.mdl" }
A.Folk = A.Folk or {} -- squads still in disguise
local function Mingle(squad)
	for _, man in ipairs(squad.Members) do
		local kind, face = string.match(man:GetModel() or "", "/group03m?/(f?e?male)_0(%d)%.mdl$")
		if kind then man:Disguise(string.format(PLAIN[kind == "male" and 1 or 2], tonumber(face))) squad.Folk = CurTime() + A.FOLK_S end
	end
	if squad.Folk then A.Folk[#A.Folk + 1] = squad end
end

--- Squad drops its disguise, and the plain citizens near it that are not the mod's join it while there is room.
function A.Rise(squad)
	if not (squad and squad.Folk) then return end
	squad.Folk = nil
	local at
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then at = at or man:GetPos() if man.TW_Plain then man:Disguise(nil) end end
	end
	for _, who in ipairs(at and ents.FindInSphere(at, A.CROWD_R) or {}) do
		if who:GetClass() == "npc_citizen" and who:Health() > 0 and string.find(who:GetModel() or "", "/group0[12]/") then
			local from, look = who:GetPos(), who:GetAngles()
			local man = Inf.AddMember(squad, nil, from)
			if not man then break end
			man:SetAngles(look)
			who:Remove()
		end
	end
end

--- Whether a squad in disguise at At stands near enough to an enemy to strike.
local function Close(squad, at)
	for _, other in ipairs(Inf.Squads) do
		local man = other.Members[1]
		if IsValid(man) and not man.Burrowed and TW.BasesHostile(squad.Base, other.Base) and man:GetPos():DistToSqr(at) < A.FOLK_R * A.FOLK_R then return true end
	end
	local base = TW.NearestEnemyBase(squad.Base, at)
	return base ~= nil and base:GetPos():DistToSqr(at) < A.BASE_R * A.BASE_R
end
TW.Every("TW_ArriveFolk", 0.5, function(now)
	for i = #A.Folk, 1, -1 do
		local squad = A.Folk[i]
		local man = squad.Members[1]
		if not (squad.Folk and IsValid(man) and IsValid(squad.Base)) then table.remove(A.Folk, i)
		elseif now >= squad.Folk or Close(squad, man:GetPos()) then A.Rise(squad) end
	end
end)

A.Ways = {
	march = { Spot = March, Road = true },
	raid = { Spot = Raid },
	canister = { Spot = Sky, Begin = Fall },
	burrow = { Spot = Under, Begin = DigOut },
	folk = { Begin = Mingle },
}

--- Raises a squad for Base through its kind's entrance; the arguments and the answer are Inf.SpawnSquad's. At: the forward
--- post that raises it.
function A.Bring(base, at, role)
	local way = Inf.UseBots() and A.Ways[Inf.Kinds[Inf.KindFor(base)].Arrive or "march"]
	if not way then return Inf.SpawnSquad(base, at, role) end
	local home, state, now = at or base:GetPos(), base.TWState, CurTime()
	local foe = TW.NearestEnemyBase(base, home)
	local spot = way.Road and state.Road and now < state.Road.Until and state.Road.Pos
	if not spot and foe and way.Spot then
		spot = way.Spot(home, foe:GetPos(), not state.Deployed)
		if way.Road and spot then state.Road = { Pos = spot, Until = now + A.ROAD_S } end
	end
	local squad = Inf.SpawnSquad(base, spot or at, role)
	if squad and way.Begin then way.Begin(squad, spot or squad.Members[1]:GetPos()) end
	return squad
end

--- Up to DEFECT of side From's squads, those nearest To first, change to side To where they stand. Returns how many.
function A.Defect(from, to)
	local free, at = {}, to:GetPos()
	for _, squad in ipairs(Inf.ForBase(from)) do
		if IsValid(squad.Members[1]) and not (squad.Captive or squad.Work or squad.Riding or squad.EscortPly) then free[#free + 1] = squad end
	end
	table.sort(free, function(a, b) return a.Members[1]:GetPos():DistToSqr(at) < b.Members[1]:GetPos():DistToSqr(at) end)
	local count = #free > 1 and math.max(1, math.floor(#free * A.DEFECT)) or 0
	for i = 1, count do
		local squad = free[i]
		if squad.Escort then Inf.Attach(squad, nil) end
		squad.Base, squad.Order = to, nil
		for _, man in ipairs(squad.Members) do
			man.TW_Base = to
			if man.SetEnemy then man:SetEnemy(nil) end
			Inf.RelateAll(man, to)
		end
	end
	return count
end
