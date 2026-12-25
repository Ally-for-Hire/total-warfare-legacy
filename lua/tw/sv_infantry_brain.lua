-- Squad brains: escort slots, movement and the 4 Hz think task (split from sv_infantry.lua).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = TW.Infantry

local SLOT_SPACING = Inf.SlotSpacing

local function Engaged(npc)
	local enemy = npc:GetEnemy()
	return IsValid(enemy) and enemy:GetPos():DistToSqr(npc:GetPos()) < 3500 * 3500
end

-- HL2 soldiers plan routes on the map's AI node graph only. When TW's nav is not that graph (a navmesh, or TW's grid
-- because the nodes are missing or islands) the engine still walks straight local routes of up to ~600 u, so a goal
-- farther than LEG is given as a leg of LEG u toward it, renewed as the soldier arrives (squad think, 1 Hz).
local LEG = 450
local function Legged()
	local nav = TW.Nav
	return nav ~= nil and nav.Ready == true and nav.Source ~= "ai nodes"
end
Inf.Legged = Legged

local LegTr = {}
local LegData = { output = LegTr, mask = MASK_SOLID_BRUSHONLY }
local LEG_CHEST, LEG_HEADROOM = 40, 160
local function LegPoint(from, to)
	local dir = to - from
	local flat = math.sqrt(dir.x * dir.x + dir.y * dir.y)
	local point = from + dir * math.min(1, LEG / math.max(flat, 1)) -- on the line to the goal, height included (stairs)
	-- The ceiling over the leg, so the ground found is this floor's and not the next one up.
	LegData.start = Vector(point.x, point.y, point.z + LEG_CHEST)
	LegData.endpos = Vector(point.x, point.y, point.z + LEG_CHEST + LEG_HEADROOM)
	util.TraceLine(LegData)
	local top, bottom = TW.NetCheck.LegProbe(point.z, LegTr.Hit and not LegTr.StartSolid and LegTr.HitPos.z or nil)
	LegData.start = Vector(point.x, point.y, top)
	LegData.endpos = Vector(point.x, point.y, bottom)
	util.TraceLine(LegData)
	if LegTr.Hit and not LegTr.StartSolid then return LegTr.HitPos end
	return point
end

-- Soldiers run at full speed to anything farther than WALK_WITHIN; walking is only the last stretch of an arrival.
local WALK_WITHIN = 400
local MoveTo
function MoveTo(npc, pos, run)
	local from = npc:GetPos()
	pos = not Inf.Dry and pos or Inf.Dry(pos, from) -- never into water (sv_infantry_posts.lua)
	if not pos then return end
	local dist2 = from:DistToSqr(pos)
	if dist2 < 200 * 200 then return end
	if TW.Ripple and TW.Ripple.Hold(npc, pos, run, MoveTo, CurTime()) then return end -- he has not reacted yet (sv_ripple.lua)
	local sched = (run or dist2 > WALK_WITHIN * WALK_WITHIN) and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO
	local leg = npc.TW_Leg
	if npc:IsCurrentSchedule(sched) and npc.TW_Goal and npc.TW_Goal:DistToSqr(pos) < 150 * 150
		and not (leg and from:DistToSqr(leg) < 200 * 200) then return end
	npc.TW_Goal = pos
	local to = pos
	-- Legs only for engine NPCs: TW's NextBot soldiers steer straight at any distance (a leg made them stop every LEG u).
	if Legged() and npc:IsNPC() and dist2 > LEG * LEG then to = LegPoint(from, pos) npc.TW_Leg = to else npc.TW_Leg = nil end
	npc:SetLastPosition(to)
	npc:SetSchedule(sched)
end

-- Legged squads with an order follow TW's own path to its target (hull-checked grid or navmesh links, so walls and
-- cliffs between legs are routed around), one waypoint at a time; a path is asked again for a new target or after
-- PATH_AGE s, at most every PATH_ASK s per squad.
-- A soldier's box walking straight from the squad to a waypoint (doors pass: soldiers open them, Nav.FootIgnores).
local PATH_AGE, PATH_ASK, WAYPOINT_LOOK = 20, 3, 8
local WpTr, WpFrom, WpTo = {}, Vector(), Vector()
local WpData = { start = WpFrom, endpos = WpTo, mask = MASK_PLAYERSOLID_BRUSHONLY, output = WpTr }
local function WalkClear(fromPos, toPos)
	-- Per call, not at load: TW.Nav is built after this file loads, and a rebuilt grid must reach the box and filter.
	WpData.mins, WpData.maxs, WpData.filter = TW.Nav.FOOT_MINS, TW.Nav.FOOT_MAXS, TW.Nav.FootFilter
	WpFrom:SetUnpacked(fromPos.x, fromPos.y, fromPos.z + 20)
	WpTo:SetUnpacked(toPos.x, toPos.y, toPos.z + 20)
	util.TraceHull(WpData)
	return not WpTr.Hit
end
local RAW = { Raw = true, Reach = WalkClear } -- every node, from one a soldier walks to (sv_nav.lua Solve)
local function Waypoint(squad, target, now)
	if not Legged() then return target end
	local done, near = TW.NetCheck.PathStep(TW.Nav.FootOnly, LEG)
	if squad.Pos:DistToSqr(target) < near * near then return target end
	local fresh = squad.Path and squad.PathTo:DistToSqr(target) < 300 * 300
	if (not fresh or now > squad.PathAt + PATH_AGE) and now > (squad.PathAsk or 0) then
		squad.PathAsk = now + PATH_ASK
		TW.Nav.Request(squad, squad.Pos, target, nil, function(path)
			if path and #path > 0 then squad.Path, squad.PathTo, squad.PathAt, squad.PathI = path, target, CurTime(), 1 end
		end, RAW)
	end
	if not fresh then return target end
	local lost
	squad.PathI, lost = TW.NetCheck.WaypointPick(squad.Path, squad.PathI, squad.Pos, done, WAYPOINT_LOOK, WalkClear)
	if lost then squad.PathAt = -math.huge end -- off the line of its path: a new one from here (at most every PATH_ASK s)
	return squad.Path[squad.PathI]
end

-- Pinners: what our infantry is fighting right now, per base (a vehicle's unit, else the NPC or player). Friendly
-- vehicles weigh these up as targets (Unit:Sense): armour suppresses what pins the infantry. Marked by the 1 Hz squad
-- think, fresh for PIN_FRESH s; entries older than that are dropped whenever the base marks again, so each table holds
-- only the last few seconds' enemies.
local PIN_FRESH = 5
Inf.Pinners = Inf.Pinners or setmetatable({}, { __mode = "k" })
function Inf.MarkPinner(base, enemy, now)
	if not (base and IsValid(enemy)) then return end
	local pinned = Inf.Pinners[base]
	if not pinned then pinned = {} Inf.Pinners[base] = pinned end
	for key, seenAt in pairs(pinned) do if now - seenAt >= PIN_FRESH then pinned[key] = nil end end
	pinned[enemy.TW_Unit or enemy] = now
end
function Inf.Pinning(base, key, now)
	local pinned = key and Inf.Pinners[base]
	local seenAt = pinned and pinned[key]
	return seenAt ~= nil and now - seenAt < PIN_FRESH
end

-- Close terrain around a spot (streets, woods): 3 or more of 4 world diagonals CLOSE_LEN long at hull height hit
-- brushes. Map brushes never move, so the answer belongs to the spot: kept per 128 u cell and 256 u layer for every
-- vehicle (bounded: the table is dropped at 4096), at most 4 traces per cell.
local CLOSE_LEN, SCREEN_LEAD = 900, 300
local CloseTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local CFrom, CTo = Vector(), Vector()
local CLOSE_DIRS = { { 0.7071, 0.7071 }, { 0.7071, -0.7071 }, { -0.7071, 0.7071 }, { -0.7071, -0.7071 } }
local CloseCache, CloseN = {}, 0
function Inf.CloseReset() CloseCache, CloseN = {}, 0 end
function Inf.CloseTerrain(unit, now)
	local pos = unit.Pos
	local key = (math.floor(pos.x / 128) * 1024 + math.floor(pos.y / 128)) * 64 + math.floor(pos.z / 256)
	local cached = CloseCache[key]
	if cached ~= nil then return cached end
	local hits = 0
	for i = 1, 4 do
		local dir = CLOSE_DIRS[i]
		CFrom:SetUnpacked(pos.x, pos.y, pos.z + 60)
		CTo:SetUnpacked(pos.x + dir[1] * CLOSE_LEN, pos.y + dir[2] * CLOSE_LEN, pos.z + 60)
		CloseTr.start, CloseTr.endpos = CFrom, CTo
		util.TraceLine(CloseTr)
		if CloseTr.output.Hit then hits = hits + 1 end
		if hits >= 3 or hits + (4 - i) < 3 then break end -- decided
	end
	cached = hits >= 3
	if CloseN >= 4096 then CloseCache, CloseN = {}, 0 end
	CloseCache[key], CloseN = cached, CloseN + 1
	return cached
end

--- Screening: in close terrain, a vehicle advancing out of contact sends its squad ahead (the riflemen find the AT
--- ambush before the tank drives into it); in contact, they drop back behind the hull.
function Inf.Screening(unit, now, moving)
	return moving and not unit.Target and not TW.Units.Threatened(unit, now)
		and (Inf.CloseTerrain(unit, now) or TW.Combined ~= nil and TW.Combined.ATGround(unit, now))
end

-- Slots behind the escorted vehicle: a shallow wedge on the side away from the threat; screening, a wedge ahead.
local function EscortSlots(unit, count, squad, screen)
	local pos = unit.Pos
	local away
	if screen then
		away = unit.Baseplate:GetForward()
	elseif unit.Target and unit.Target.Point then
		away = (pos - unit.Target.Point)
	elseif TW.Units.ThreatAt(unit) then
		away = pos - TW.Units.ThreatAt(unit)
	else
		away = -unit.Baseplate:GetForward() -- trail behind when no threat is known
	end
	away.z = 0
	away:Normalize()
	local right = away:Cross(Vector(0, 0, 1))
	local back = (unit.Footprint or 150) + 120 + (screen and SCREEN_LEAD or 0)
	local out = {}
	for i = 1, count do
		local side = (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * SLOT_SPACING * 0.8
		local depth = back + math.floor((i - 1) / 2) * 60
		out[i] = pos + away * depth + right * side
	end
	return out
end

Inf.EscortSlots = EscortSlots

-- The squad "reach" outcome (sv_brain.lua): one record per squad kind, shared and saved per map.
Inf.SQUAD_TOOLS = {
	direct      = { Prior = 0.6,  Min = 15, Max = 120 },
	flank_left  = { Prior = 0.4,  Min = 20, Max = 150 },
	flank_right = { Prior = 0.4,  Min = 20, Max = 150 },
	walk        = { Prior = 0.35, Min = 20, Max = 180 },
}
local FLANK_OFFSET, SQUAD_DONE2 = 800, 400 * 400

--- Keeps one reach attempt per squad order; returns the point to move to now and whether to run.
local function SquadReach(squad, goal, now, busy)
	if not TW.Brain then return goal, true end
	-- A squad with a route (its path, or each man's own, sv_ways_follow.lua) already goes round: straight for the order. A flank
	-- point moving with the squad walked it in circles.
	local lead = squad.Members and squad.Members[1]
	if Legged() or lead and IsValid(lead) and TW.Ways and TW.Ways.Routes and TW.Ways.Routes(lead, now) then
		if squad.Reach then squad.Reach:Abort() squad.Reach = nil end
		return goal, true
	end
	squad.Brain = squad.Brain or TW.Brain.New("squad:" .. tostring(squad.Kind), Inf.SQUAD_TOOLS)
	if squad.ReachGoal ~= goal then
		if squad.Reach then squad.Reach:Abort() end
		squad.ReachGoal, squad.ReachExclude, squad.Reach, squad.FlankDone = goal, {}, nil, false
	end
	local function Left() return squad.Pos:Distance(goal) end
	if not squad.Reach then
		local outcome = string.format("sreach:%d:%d:%d:%d", math.floor(squad.Pos.x / 4096), math.floor(squad.Pos.y / 4096), math.floor(goal.x / 4096), math.floor(goal.y / 4096))
		squad.Reach = squad.Brain:Begin(outcome, { Progress = Left, Done = function() return squad.Pos:DistToSqr(goal) < SQUAD_DONE2 end,
			Gain = 150, Stall = 15, Expected = Left() / 150 + 10 }, now, squad.ReachExclude)
		squad.FlankDone = false
	end
	local attempt = squad.Reach
	if busy then attempt:Hold(1) end
	local status = attempt:Step(now)
	if status == "done" then squad.Reach = nil return goal, false end
	if status ~= "running" then
		squad.ReachExclude[attempt.Key] = true
		squad.Reach = nil
		return SquadReach(squad, goal, now, false)
	end
	local key = attempt.Key
	if (key == "flank_left" or key == "flank_right") and not squad.FlankDone then
		local dir = goal - squad.Pos
		dir.z = 0
		dir:Normalize()
		local side = Vector(-dir.y, dir.x, 0) * (key == "flank_left" and FLANK_OFFSET or -FLANK_OFFSET)
		local mid = (squad.Pos + goal) * 0.5 + side
		if squad.Pos:DistToSqr(mid) < 400 * 400 then squad.FlankDone = true else return mid, true end
	end
	return goal, key ~= "walk"
end

-- Engaged riflemen fighting infantry close to CLOSE_FRAC of their weapon's sight range (TW_Range) before they settle:
-- spread at full range wasted most rounds. Anti-armour soldiers and fights against vehicles keep their distance.
local CLOSE_FRAC = 0.55
local function CloseIn(members, now)
	for _, member in ipairs(members) do
		local enemy = IsValid(member) and not member.TW_AT and now >= (member.TW_ScootUntil or 0) and member:GetEnemy()
		if IsValid(enemy) and Inf.OnFoot(enemy) then
			local keepDist, pos, enemyPos = (member.TW_Range or Inf.WeaponRange()) * CLOSE_FRAC, member:GetPos(), enemy:GetPos()
			if pos:DistToSqr(enemyPos) > keepDist * keepDist then
				local away = pos - enemyPos
				away.z = 0
				away:Normalize()
				away:Mul(keepDist)
				away:Add(enemyPos)
				MoveTo(member, away, true)
			end
		end
	end
end
Inf.CloseIn = CloseIn

local function ATIndex(members)
	for i, member in ipairs(members) do if IsValid(member) and member.TW_AT then return i end end
end

--- What a squad does about whoever is near, before it goes on to Goal: true when that is all it does now.
local function InContact(squad, members, goal, fighting, now)
	-- Creatures hunt whoever any of them saw or felt, all of them at once (sv_infantry_horde.lua).
	if squad.Swarm and TW.Horde and TW.Horde.Think(squad, members, now) then return true end

	-- No launcher and a vehicle on them: nothing they carry hurts it, so they get out of its way (sv_infantry_armor.lua).
	if Inf.ArmorDanger and Inf.ArmorDanger(squad, members, now) then return true end

	-- Raiders do not stand and trade fire: shoot, break off, lie quiet (sv_infantry_hitrun.lua).
	if Inf.HitRun and Inf.HitRun(squad, members, fighting, now) then return true end

	-- Men just fell that way: go round, get down, or cross in bounds (sv_infantry_nerve.lua).
	if Inf.Nerve and Inf.Nerve(squad, members, goal, now, MoveTo) then return true end

	if fighting then
		local thrower, mark = nil, nil
		if not squad.Swarm then thrower, mark = Inf.FragTarget(squad, members, now) end -- sv_infantry_cover.lua
		if thrower then Inf.Throw(thrower, mark) end
		if Inf.Positions then Inf.Positions(squad, members, now) end -- a better spot for his gun (sv_infantry_posts.lua)
		CloseIn(members, now)
		return true
	end -- riflemen close in; the engine squad AI handles the contact
	-- A hostile vehicle inside launch range: hide the riflemen, let the AT job peek, fire and scoot (sv_infantry_cover).
	-- Armour inside half the range (every launch range); a light/fast vehicle as soon as it is inside the light reach,
	-- because its autocannon out-ranges the squad (scatter on contact).
	local aim, range = TW.ATAim, TW.CV.ATRange:GetFloat()
	local threat = not squad.Swarm and Inf.VehicleThreat and Inf.VehicleThreat(squad, squad.Pos, now, range * aim.LIGHT_REACH)
	-- Cover only while the vehicle hunts the squad (Inf.Hunted: aiming at one of ours, or its toll on our side); one
	-- parked in range and busy elsewhere does not pin it, and the AT soldier keeps engaging either way.
	if threat and (aim.IsLight(threat.Role) or threat.P:DistToSqr(squad.Pos) < range * range * 0.25) then
		if Inf.Hunted(squad, threat, now) then
			Inf.TakeCover(squad, members, squad.Pos, threat.P, now)
			return true
		end
	end
	-- On its ground, or just fired on: every man to his spot, watching his arc.
	if Inf.HoldGround and Inf.HoldGround(squad, members, goal, now) then return true end
	return false
end

local function ThinkSquad(squad, now)
	local members = squad.Members
	if #members == 0 then return end
	if TW.Escort and squad.EscortPly then TW.Escort.Think(squad, now) end -- led by a player: the goal follows them
	if squad.Riding and squad.Carrier then squad.Pos = squad.Carrier.Pos return end -- riding the player's vehicle (sv_escort.lua E.Ride)

	-- Escort lost? Fall back to the escort's last order.
	local unit = squad.Escort
	if unit and not unit.Alive then
		Inf.Attach(squad, nil)
		unit = nil
	end

	local fighting = false
	if not squad.Captive then -- prisoners walk in unarmed: they never close in on anyone
		for _, member in ipairs(members) do if IsValid(member) and Engaged(member) then fighting = true Inf.MarkPinner(squad.Base, member:GetEnemy(), now) break end end
	end

	-- Told to clear a friendly launcher's blast (sv_rival.lua): they go, escorting or in contact, until it runs out.
	local clear = squad.Order
	if clear and clear.Clear and now < clear.Clear then
		for _, member in ipairs(members) do
			if IsValid(member) and not (member.TW_Ride or member.TW_Board) then MoveTo(member, clear.Pos, true) squad.Pos = member:GetPos() end
		end
		return
	end

	local rideable = unit and unit.Activated and unit.Pos and IsValid(unit.Baseplate) -- baseplate can be gone before the unit notices it died
	if squad.Riding and not rideable then Inf.Dismount(squad, unit) end -- the vehicle vanished under them
	if rideable then
		local moving = unit.Vel and unit.Vel:Length() > 60
		local screen = Inf.Screening(unit, now, moving)
		squad.Screening = screen or nil
		if Inf.RideWant and Inf.RideWant(squad, unit, now) then Inf.Mount(squad, unit) elseif squad.Riding then Inf.Dismount(squad, unit) end -- sv_infantry_ride.lua
		if not (moving or squad.Riding or fighting) and Inf.Guard and Inf.Guard(squad, members, unit, now) then squad.Pos = unit.Pos return end
		local slots = EscortSlots(unit, #members, squad, screen)
		local deep = #members -- the AT soldier takes the deepest slot, the riflemen screen him
		for i, member in ipairs(members) do
			if IsValid(member) and not (member.TW_Ride or member.TW_Board) and now >= (member.TW_ScootUntil or 0) then
				local slot = i
				if member.TW_AT then slot = deep elseif i == deep then slot = ATIndex(members) or i end
				-- Engaged soldiers fight on unless the tank is pulling away from them.
				local gap = member:GetPos():DistToSqr(unit.Pos)
				if not Engaged(member) or (moving and gap > 1200 * 1200) then MoveTo(member, TW.Ripple and TW.Ripple.Spread(member, slots[slot]) or slots[slot], moving or gap > 600 * 600) end
			end
		end
		squad.Pos = unit.Pos
		return
	end

	local order = squad.Order
	if not order then
		if Inf.StandGround then Inf.StandGround(squad, members, now) end -- no job yet: it still takes good spots
		return
	end
	local goal = order.Pos
	local sumPos, count = Vector(), 0
	for _, member in ipairs(members) do
		if IsValid(member) then sumPos:Add(member:GetPos()) count = count + 1 end
	end
	if count == 0 then return end
	squad.Pos = sumPos / count
	TW.Field.Walk(squad, squad.Pos.x, squad.Pos.y, now, (squad.LastLoss or -1e9) < (squad.FieldIn or 0), TW.Field.LossOf(squad.Base))
	-- Stuck (sv_netcheck.lua NC.Stuck): short of its goal and not moving for 30 s, so a new path from where it stands, one
	-- waypoint on. A squad that reached its goal, or is fighting, is not stuck.
	local stuck
	stuck, squad.Prog = TW.NetCheck.Stuck(squad.Prog, squad.Pos, now)
	if stuck and not fighting and squad.Path and squad.Pos:DistToSqr(goal) > SQUAD_DONE2 then
		squad.PathAt = -math.huge
		squad.PathI = math.min((squad.PathI or 1) + 1, #squad.Path)
	end

	if not squad.Behind and InContact(squad, members, goal, fighting, now) then SquadReach(squad, goal, now, true) return end
	local reach, run = SquadReach(squad, goal, now, false)
	local target = Waypoint(squad, reach, now)
	local far = run and squad.Pos:DistToSqr(target) > 900 * 900
	-- A soldier Ways routes (sv_ways_follow.lua W.Routes) is sent where the squad is going; the squad's short legs are
	-- for those that steer themselves (handed out one by one, each leg would make him route afresh).
	local ways = TW.Ways and TW.Ways.Routes
	for i, member in ipairs(members) do
		if IsValid(member) and (squad.Behind or now >= (member.TW_ScootUntil or 0)) then
			local aim = ways and ways(member, now) and reach or target
			local dir = aim - squad.Pos
			dir.z = 0
			dir:Normalize()
			-- riflemen lead, ringed a little ahead of the goal; the AT soldier trails behind them
			local memberGoal = member.TW_AT and aim - dir * 220 or aim + dir * 60 + Angle(0, i * (360 / #members), 0):Forward() * SLOT_SPACING
			MoveTo(member, TW.Ripple and TW.Ripple.Spread(member, memberGoal) or memberGoal, far)
		end
	end
end

Inf.SquadReach = SquadReach
TW.Every("TW_InfantryThink", 0.25, function(now)
	-- Each squad thinks once a second (its NextThink), spread over the timer's four runs a second.
	for _, squad in ipairs(Inf.Squads) do
		if now >= squad.NextThink then
			squad.NextThink = now + 1
			local ok, err = pcall(ThinkSquad, squad, now)
			if not ok then ErrorNoHaltWithStack("[TW] squad " .. squad.Id .. ": " .. tostring(err) .. "\n") end
		end
	end
end)
