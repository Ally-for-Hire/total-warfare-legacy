-- Arrivals: how each side comes to the war. Every squad a base raises, for the whole war, comes through its side's
-- entrance: the one it drew (sv_draw.lua Come), else its kind's (Arrive, sv_infantry.lua Inf.Kinds; none: it marches):
--   march     walks in from out of sight behind its base, one squad after another on the same road
--   raid      walks in from out of sight on the enemy's flank
--   canister  falls from the sky in a headcrab canister on open ground between the bases; indoors it digs itself out
--   burrow    comes up out of the ground: round its base at first, later under the front. Each time it leaves a hole
--   woodwork  is simply there: out of corners nobody is looking at, under a roof if there is one, far from its friends
-- A hole stays open. Any side with a man by it and no enemy near may bring its next squad up through it; HOLE_HEALTH of
-- damage (one good blast) shuts it.
-- An entrance is a row of A.Ways: Spot(home, foe, opening, base) gives the ground (nil: beside the base), Begin(squad, at)
-- what happens there. A new one is a new row, its cost in D.Parts.Come, and a word in the menu (cl_menu.lua).

TW = TW or {}
TW.Arrive = TW.Arrive or {}
local A = TW.Arrive
local Inf = TW.Infantry
local rand, rad, cos, sin = math.Rand, math.rad, math.cos, math.sin

A.TRIES, A.ROAD_S = 8, 15 -- spots tried; s the squads of a column share one road
A.FLIGHT, A.LANDED_S = 5, 120 -- s a canister falls, s it lies there
A.HOLES_MAX, A.HOLE_HEALTH, A.HOLE_R, A.HOLE_CHANCE = 8, 150, 700, 0.5 -- a man this near (u) holds a hole; the chance a held one is used
A.CORNER_TRIES, A.CLEAR_R = 24, 900 -- corners looked at; none this near (u) an enemy base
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

--- An unseen corner, of those tried the one farthest from Base's own squads; one under a roof counts as twice as far.
local function Corner(home, foe, _, base)
	local own, reach = {}, home:Distance(foe)
	for _, squad in ipairs(Inf.ForBase(base)) do if IsValid(squad.Members[1]) then own[#own + 1] = squad.Members[1]:GetPos() end end
	local best, most
	for _ = 1, A.CORNER_TRIES do
		local x, y = Along(home, foe, rand(-0.3, 1), reach * 0.6)
		local at = GroundNear(home, x, y)
		if at and at:DistToSqr(foe) > A.CLEAR_R * A.CLEAR_R and Unseen(at) then
			local near = 4000
			for _, other in ipairs(own) do near = math.min(near, at:Distance(other)) end
			if not TW.Nav.Outdoors(at) then near = near * 2 end
			if not most or near > most then best, most = at, near end
		end
	end
	return best
end

-- Holes ------------------------------------------------------------------------------------------------------------------

A.Holes = A.Holes or {} -- open holes (props), oldest first
local function Dust(at)
	local effect = EffectData()
	effect:SetOrigin(at)
	effect:SetScale(1)
	util.Effect("ThumperDust", effect, true, true)
end
local function OpenHole(at)
	for i = #A.Holes, 1, -1 do
		local hole = A.Holes[i]
		if not IsValid(hole) then table.remove(A.Holes, i) elseif hole:GetPos():DistToSqr(at) < 200 * 200 then return end
	end
	local down = util.TraceLine({ start = at + Vector(0, 0, 40), endpos = at - Vector(0, 0, 80), mask = MASK_SOLID_BRUSHONLY })
	local hole = down.Hit and ents.Create("prop_physics") or nil
	if not IsValid(hole) then return end
	hole:SetModel("models/props_debris/concrete_spawnhole001a.mdl")
	hole.DoNotDuplicate = true -- the sandbox's save leaves it out: nothing would own it
	hole:SetPos(down.HitPos)
	local angles = down.HitNormal:Angle()
	angles:RotateAroundAxis(angles:Right(), -90)
	hole:SetAngles(angles)
	hole:Spawn()
	hole:SetCollisionGroup(COLLISION_GROUP_DEBRIS) -- men and vehicles pass over it; shots and blasts find it
	local phys = hole:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	hole.TW_Hole = A.HOLE_HEALTH
	A.Holes[#A.Holes + 1] = hole
	if #A.Holes > A.HOLES_MAX then table.remove(A.Holes, 1):Remove() end
end
hook.Add("EntityTakeDamage", "TW_Hole", function(hole, info)
	if not hole.TW_Hole then return end
	hole.TW_Hole = hole.TW_Hole - info:GetDamage()
	if hole.TW_Hole > 0 or hole.TW_Shut then return end
	hole.TW_Shut = true
	Dust(hole:GetPos())
	SafeRemoveEntityDelayed(hole, 0)
end)

--- The hole Base holds that is nearest to Foe, or nil: one that saves some of the way from Home.
function A.HeldHole(base, home, foe)
	return (TW.Least(A.Holes, function(hole)
		if not IsValid(hole) or hole.TW_Shut then return nil end
		local at, held = hole:GetPos(), false
		for _, squad in ipairs(Inf.Squads) do
			for _, man in ipairs(squad.Captive and {} or squad.Members) do
				if IsValid(man) and man:GetPos():DistToSqr(at) < A.HOLE_R * A.HOLE_R then
					if TW.BasesHostile(base, squad.Base) then return nil end
					held = held or squad.Base == base
				end
			end
		end
		return held and at:DistToSqr(foe)
	end, home:DistToSqr(foe) * 0.8 ^ 2))
end

-- What happens there -----------------------------------------------------------------------------------------------------

--- Squad waits out of the world until each man's turn to come up (Man:Hold, Man:Surface: tw_soldier.lua).
local function Hold(squad) for _, man in ipairs(squad.Members) do man:Hold() end end
local function Surface(squad, over)
	for _, man in ipairs(squad.Members) do
		timer.Simple(rand(0, over), function() if IsValid(man) then man:Surface() end end)
	end
end
local function DigOut(squad, at)
	Hold(squad)
	timer.Simple(rand(0.5, 1.5), function() Dust(at) OpenHole(at) Surface(squad, 2) end)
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

A.Ways = {
	march = { Spot = March, Road = true },
	raid = { Spot = Raid },
	canister = { Spot = Sky, Begin = Fall },
	burrow = { Spot = Under, Begin = DigOut },
	woodwork = { Spot = Corner },
}

--- Raises a squad for Base through its side's entrance; the arguments and the answer are Inf.SpawnSquad's. At: the forward
--- post that raises it.
function A.Bring(base, at, role)
	local way = Inf.UseBots() and A.Ways[base.TW_Draw and base.TW_Draw.Come or Inf.Kinds[Inf.KindFor(base)].Arrive or "march"]
	if not way then return Inf.SpawnSquad(base, at, role) end
	local home, state, now = at or base:GetPos(), base.TWState, CurTime()
	local foe = TW.NearestEnemyBase(base, home)
	local hole = foe and #A.Holes > 0 and rand(0, 1) < A.HOLE_CHANCE and A.HeldHole(base, home, foe:GetPos())
	if hole then way = A.Ways.burrow end
	local spot = hole and hole:GetPos() or way.Road and state.Road and now < state.Road.Until and state.Road.Pos
	if not spot and foe and way.Spot then
		spot = way.Spot(home, foe:GetPos(), not state.Deployed, base)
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
