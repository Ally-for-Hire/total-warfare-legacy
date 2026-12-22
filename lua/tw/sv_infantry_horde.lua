-- The horde: how creatures that must touch their enemy close on one who shoots them. A squad remembers its prey (seen by
-- any member, or felt: whoever hurt one of them, however far off), calls the side's other creature squads near it, and
-- runs the whole pack in. Far off they split into lanes that come at the prey from several sides; under fire they hop
-- between spots the prey cannot see; close in they spread round it. With nothing to hunt and no attack to join, a pack
-- scatters over the ground (H.Prowl), and gathers again on the first prey one of them meets. Hooks: tw_soldier.lua (Melee, OnTakeDamage),
-- sv_infantry_brain.lua (squad think).
local IsValid, Vector, util, math = IsValid, Vector, util, math
local Inf = TW.Infantry

TW.Horde = TW.Horde or {}
local H = TW.Horde

H.REMEMBER = 14 -- s a pack hunts prey nobody has seen or felt again
H.CALL = 2500 -- u: creature squads of the same base this near a squad with new prey hunt it too
H.HEAR = 4000 -- u: a scattered creature this near the prey comes running; one farther off prowls on
H.SURROUND = 450 -- u: inside this they spread round the prey instead of running in lanes
H.UNDER_FIRE = 4 -- s after a hit a creature still looks for concealment
local LANES = { 0, -1, 1, -0.5, 0.5 }
local LANE_SHARE, LANE_MAX = 0.4, 700 -- a lane's sideways offset, as a share of the distance left and at most
local AHEAD = 0.5 -- the lane point lies this share of the way short of the prey
local HOP, SIDES = { 380, 220 }, { 1, -1, 2.2 } -- concealment candidates: u ahead, and sideways in steps of STEP_SIDE
local STEP_SIDE, HOP_EVERY, TRACE_BUDGET = 170, 1.6, 8 -- TRACE_BUDGET: concealment searches a second, all creatures
local EYE, CHEST = 62, 36

--- This creature's own lane, -1 (wide left) to 1 (wide right): fixed for its life, so it commits to a side.
function H.Lane(npc) return LANES[npc:EntIndex() % #LANES + 1] end

--- Where a creature at From heading for prey at To runs now, on Lane: wide of it while far, beside it when close.
function H.Point(from, to, lane)
	local dx, dy = to.x - from.x, to.y - from.y
	local dist = math.sqrt(dx * dx + dy * dy)
	if dist <= 140 then return to end
	local ux, uy = dx / dist, dy / dist
	if dist <= H.SURROUND then -- round it: the same reach from a different bearing
		local turn = lane * 1.4
		local c, s = math.cos(turn), math.sin(turn)
		return Vector(to.x - (ux * c - uy * s) * 40, to.y - (ux * s + uy * c) * 40, to.z)
	end
	local side = lane * math.min(dist * LANE_SHARE, LANE_MAX)
	return Vector(to.x - ux * dist * AHEAD - uy * side, to.y - uy * dist * AHEAD + ux * side, from.z + (to.z - from.z) * (1 - AHEAD))
end

local Tr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Out = Tr.output
local SearchAt, Searches = 0, 0

local function Hidden(eye, pos)
	Tr.start, Tr.endpos = eye, pos
	util.TraceLine(Tr)
	return Out.Hit or (TW.Strike ~= nil and TW.Strike.Blocks(eye, pos) == true) -- smoke and placed cover
end

--- A spot ahead of From toward To that the prey cannot see, or nil. Bounded: TRACE_BUDGET searches a second.
function H.Conceal(from, to, lane, now)
	if now >= SearchAt + 1 or now < SearchAt then SearchAt, Searches = now, 0 end
	if Searches >= TRACE_BUDGET then return end
	Searches = Searches + 1
	local dx, dy = to.x - from.x, to.y - from.y
	local dist = math.sqrt(dx * dx + dy * dy)
	if dist < H.SURROUND then return end
	local ux, uy = dx / dist, dy / dist
	local eye = Vector(to.x, to.y, to.z + EYE)
	local first = lane < 0 and -1 or 1
	for _, ahead in ipairs(HOP) do
		for _, step in ipairs(SIDES) do
			local side = step * first * STEP_SIDE
			local x, y = from.x + ux * ahead - uy * side, from.y + uy * ahead + ux * side
			Tr.start, Tr.endpos = Vector(x, y, from.z + 90), Vector(x, y, from.z - 260)
			util.TraceLine(Tr)
			if Out.Hit and not Out.StartSolid and Out.HitNormal.z > 0.7 then
				local ground = Out.HitPos
				if Hidden(eye, Vector(ground.x, ground.y, ground.z + CHEST)) then return ground end
			end
		end
	end
end

--- The point a chasing creature runs to. Under fire and still far: from concealment to concealment; else its lane.
function H.Approach(npc, from, to, now)
	local wave = H.WaveGoal and H.WaveGoal(npc, from, to, now) -- a pack goes in together (sv_infantry_horde_wave.lua)
	if wave then return wave end
	local lane = H.Lane(npc)
	if now - (npc.TW_UnderFire or -1e9) < H.UNDER_FIRE then
		local hop = npc.TW_Hop
		if hop and now < hop.Until and from:DistToSqr(hop.Pos) > 80 * 80 and from:DistToSqr(to) > H.SURROUND * H.SURROUND then return hop.Pos end
		if now >= (npc.TW_HopAt or 0) then
			npc.TW_HopAt = now + HOP_EVERY
			local pos = H.Conceal(from, to, lane, now)
			npc.TW_Hop = pos and { Pos = pos, Until = now + HOP_EVERY * 2 } or nil
			if pos then return pos end
		end
	end
	local point = H.Point(from, to, lane)
	if point == to then return to end
	local nav = TW.Nav
	if nav and nav.Ready and from:DistToSqr(to) > H.SURROUND * H.SURROUND then -- a lane point off the map or in a wall
		local node = nav.Nearest(point)
		local at = node and nav.Pos[node]
		if not at or at:DistToSqr(point) > 500 * 500 then return to end
		return at
	end
	return point
end

--- Whether Ent is something a pack of Squad can hunt on foot: a hostile soldier, player or foreign fighter (not a hull).
function H.Prey(squad, ent)
	if not IsValid(ent) then return false end
	if ent.TW_Squad then return ent:Health() > 0 and TW.BasesHostile(ent.TW_Base, squad.Base) end
	if ent:IsPlayer() then return TW.PlayerHostileTo(ent, squad.Base) == true end
	if (ent:IsNPC() or ent:IsNextBot()) and TW.Foreign and TW.Foreign.HostileTo then return TW.Foreign.HostileTo(ent, squad.Kind) == true end
	return false
end

--- Whether Squad's creatures are each on their own way (a round) and not a pack in one place.
function H.Scattered(squad)
	return squad.Order ~= nil and squad.Order.Round ~= nil and TW.Sectors ~= nil and TW.Sectors.N > 0
end

local function Take(squad, ent, pos, now)
	squad.Prey, squad.PreyPos, squad.PreyAt = ent, pos, now
end

--- Squad has seen or felt Ent: it is its prey, and the base's other creature squads nearby with none hear of it.
function H.Mark(squad, ent, now)
	local pos = ent:GetPos()
	-- It stays on its prey: under a squad's fire, taking every new shooter turned the pack to and fro.
	local old, here = squad.Prey, squad.Pos
	if old and old ~= ent and here and now - (squad.PreyAt or -1e9) < H.REMEMBER * 0.5 and H.Prey(squad, old)
		and here:Distance(pos) > here:Distance(squad.PreyPos) * 0.6 then return end
	local news = squad.Prey ~= ent
	Take(squad, ent, pos, now)
	if not news and now < (squad.CalledAt or 0) then return end
	squad.CalledAt = now + 2
	local here = squad.Pos or pos
	for _, other in ipairs(Inf.Squads) do
		if other ~= squad and other.Swarm and other.Base == squad.Base and other.Pos and other.Pos:DistToSqr(here) < H.CALL * H.CALL
			and (not IsValid(other.Prey) or now - (other.PreyAt or -1e9) > H.REMEMBER * 0.5) then
			Take(other, ent, pos, now)
			other.NextThink = math.min(other.NextThink or now, now)
		end
	end
end

--- A creature was hurt by Attacker: it knows it is under fire, and its pack knows who did it.
function H.Hurt(npc, attacker, now)
	npc.TW_UnderFire = now
	if now < (npc.TW_HurtAt or 0) then return end
	npc.TW_HurtAt = now + 0.5
	local squad = npc.TW_Squad
	if not (squad and squad.Swarm and attacker ~= npc and H.Prey(squad, attacker)) then return end
	squad.NextThink = math.min(squad.NextThink or now, now) -- react on the next squad run, not up to a second later
	H.Mark(squad, attacker, now)
end

local function Send(npc, pos, walk)
	local goal = npc.Goal
	if goal and goal:DistToSqr(pos) < 150 * 150 then return end
	if not goal and npc:GetPos():DistToSqr(pos) < 96 * 96 then return end -- there already: it waits
	npc.TW_Goal = pos
	npc:SetLastPosition(pos)
	npc:SetSchedule(walk and SCHED_FORCED_GO or SCHED_FORCED_GO_RUN)
end

--- Ground for a scattered creature to walk to: the cell its side has not seen for longest, away from where the side's
--- and its allies' other creatures are going (Sectors.PickQuiet). It keeps one until somebody has seen it.
function H.Ground(member, squad, now)
	local sectors, base, mine = TW.Sectors, squad.Base, member.TW_Prowl
	local late
	if mine and mine.Gen == sectors.Gen and sectors.LookedAt(mine.Cell, base) < mine.At then
		if now - mine.At < Inf.ROUND_S then return mine.Pos end
		late = mine.Cell
	end
	local taken, eyes = {}, sectors.Eyes(base)
	for _, other in ipairs(Inf.Squads) do
		if other.Swarm and other.Order and other.Order.Round and sectors.Eyes(other.Base) == eyes then
			for _, mate in ipairs(other.Members) do
				local going = mate ~= member and IsValid(mate) and mate.TW_Prowl
				if going and going.Gen == sectors.Gen then taken[#taken + 1] = going.Cell end
			end
		end
	end
	member.TW_Prowl = nil
	local cell, spot = Inf.QuietWay(member, base, member:GetPos(), {}, now, taken, late)
	if not cell then return end
	member.TW_Prowl = { Cell = cell, Gen = sectors.Gen, At = now, Pos = Vector(spot.x, spot.y, spot.z) }
	return member.TW_Prowl.Pos
end

local function Free(member) return IsValid(member) and not member.TW_Ride and not member.TW_Seat and not IsValid(member:GetEnemy()) end
--- A pack on a round (Inf.Round) scatters: each creature walks ground of its own. False when it is on none.
function H.Prowl(squad, members, now)
	if not H.Scattered(squad) then return false end
	for _, member in ipairs(members) do
		local ground = Free(member) and H.Ground(member, squad, now)
		if ground then Send(member, ground, true) end
	end
	return true
end

--- Hides the pack from a hull that hunts it (nothing it carries hurts armour). True when it did.
local function Shelter(squad, members, now)
	if not (Inf.VehicleThreat and Inf.Hunted and Inf.CoverSpots) then return false end
	local threat = Inf.VehicleThreat(squad, squad.Pos, now, 2000)
	if not (threat and Inf.Hunted(squad, threat, now)) then return false end
	local spots = Inf.CoverSpots(squad, squad.Pos, threat.P, now)
	local hidden = {}
	for _, spot in ipairs(spots) do if spot.Hidden then hidden[#hidden + 1] = spot.Pos end end
	if #hidden == 0 then return false end -- nowhere to go: they keep to their order
	for i, member in ipairs(members) do
		if IsValid(member) and not member.TW_Ride and not IsValid(member:GetEnemy()) then Send(member, hidden[(i - 1) % #hidden + 1]) end
	end
	return true
end

--- A creature squad's turn: with prey, every member not already on an enemy runs at it. True when the horde moved the
--- squad (its order waits).
function H.Think(squad, members, now)
	for _, member in ipairs(members) do
		local enemy = IsValid(member) and member:GetEnemy()
		if IsValid(enemy) and H.Prey(squad, enemy) then H.Mark(squad, enemy, now) break end
	end
	local prey = squad.Prey
	if prey and (now - (squad.PreyAt or -1e9) > H.REMEMBER or not H.Prey(squad, prey)) then
		squad.Prey, prey = nil, nil
	end
	if not prey then return H.Prowl(squad, members, now) or Shelter(squad, members, now) end
	local to, scattered = squad.PreyPos, H.Scattered(squad)
	for _, member in ipairs(members) do
		if IsValid(member) and not member.TW_Ride and not member.TW_Seat and not IsValid(member:GetEnemy()) and now >= (member.TW_ScootUntil or 0) then
			local from = member:GetPos()
			local far = scattered and from:DistToSqr(to) > H.HEAR * H.HEAR
			if far then
				local ground = H.Ground(member, squad, now)
				if ground then Send(member, ground, true) end
			elseif from:DistToSqr(to) > 150 * 150 then Send(member, H.Approach(member, from, to, now)) end
		end
	end
	return true
end
