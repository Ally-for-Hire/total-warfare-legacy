-- Squad brains: escort slots, movement and the 4 Hz think task (split from sv_infantry.lua).

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local Inf = PB.Infantry

local SLOT_SPACING = Inf.SlotSpacing

local function Engaged(npc)
	local e = npc:GetEnemy()
	return IsValid(e) and e:GetPos():DistToSqr(npc:GetPos()) < 3500 * 3500
end

local function MoveTo(npc, pos, run)
	if npc:GetPos():DistToSqr(pos) < 200 * 200 then return end
	if npc:IsCurrentSchedule(run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO) and npc.PB_Goal and npc.PB_Goal:DistToSqr(pos) < 150 * 150 then return end
	npc.PB_Goal = pos
	npc:SetLastPosition(pos)
	npc:SetSchedule(run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO)
end

-- Pinners: what our infantry is fighting right now, per base (a vehicle's unit, else the NPC or player). Friendly
-- vehicles weigh these up as targets (Unit:Sense): armour suppresses what pins the infantry. Marked by the 1 Hz squad
-- think, fresh for PIN_FRESH s; entries older than that are dropped whenever the base marks again, so each table holds
-- only the last few seconds' enemies.
local PIN_FRESH = 5
Inf.Pinners = Inf.Pinners or setmetatable({}, { __mode = "k" })
function Inf.MarkPinner(base, e, now)
	if not (base and IsValid(e)) then return end
	local p = Inf.Pinners[base]
	if not p then p = {} Inf.Pinners[base] = p end
	for k, t in pairs(p) do if now - t >= PIN_FRESH then p[k] = nil end end
	p[e.PB_Unit or e] = now
end
function Inf.Pinning(base, key, now)
	local p = key and Inf.Pinners[base]
	local t = p and p[key]
	return t ~= nil and now - t < PIN_FRESH
end

-- Close terrain around a vehicle (streets, woods): 3 or more of 4 world lines CLOSE_LEN long at hull height, diagonal
-- to its heading, hit brushes. Cached CLOSE_DT s per vehicle: at most 4 traces per escorted vehicle per 2 s.
local CLOSE_LEN, CLOSE_DT, SCREEN_LEAD = 900, 2, 300
local CloseTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local CFrom, CTo = Vector(), Vector()
local CLOSE_DIRS = { { 0.7071, 0.7071 }, { 0.7071, -0.7071 }, { -0.7071, 0.7071 }, { -0.7071, -0.7071 } }
function Inf.CloseTerrain(u, now)
	if now < (u.CloseAt or 0) then return u.Close end
	u.CloseAt = now + CLOSE_DT
	local p = u.Pos
	local hits = 0
	for i = 1, 4 do
		local d = CLOSE_DIRS[i]
		CFrom:SetUnpacked(p.x, p.y, p.z + 60)
		CTo:SetUnpacked(p.x + d[1] * CLOSE_LEN, p.y + d[2] * CLOSE_LEN, p.z + 60)
		CloseTr.start, CloseTr.endpos = CFrom, CTo
		util.TraceLine(CloseTr)
		if CloseTr.output.Hit then hits = hits + 1 end
		if hits >= 3 or hits + (4 - i) < 3 then break end -- decided
	end
	u.Close = hits >= 3
	return u.Close
end

--- Screening: in close terrain, a vehicle advancing out of contact sends its squad ahead (the riflemen find the AT
--- ambush before the tank drives into it); in contact, they drop back behind the hull.
function Inf.Screening(u, now, moving)
	return moving and not u.Target and now - (u.ThreatTime or -99) > 10 and Inf.CloseTerrain(u, now)
end

-- Slots behind the escorted vehicle: a shallow wedge on the side away from the threat; screening, a wedge ahead.
local function EscortSlots(unit, count, squad, screen)
	local pos = unit.Pos
	local away
	if screen then
		away = unit.Baseplate:GetForward()
	elseif unit.Target and unit.Target.Point then
		away = (pos - unit.Target.Point)
	elseif unit.ThreatDir and CurTime() - (unit.ThreatTime or 0) < 20 then
		away = -unit.ThreatDir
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

-- The squad "reach" outcome (sv_brain.lua, docs/BRAIN.md): one record per squad kind, shared and saved per map.
Inf.SQUAD_TOOLS = {
	direct      = { Prior = 0.6,  Min = 15, Max = 120 },
	flank_left  = { Prior = 0.4,  Min = 20, Max = 150 },
	flank_right = { Prior = 0.4,  Min = 20, Max = 150 },
	walk        = { Prior = 0.35, Min = 20, Max = 180 },
}
local FLANK_OFFSET, SQUAD_DONE2 = 800, 400 * 400

--- Keeps one reach attempt per squad order; returns the point to move to now and whether to run.
local function SquadReach(squad, goal, now, busy)
	if not PB.Brain then return goal, true end
	squad.Brain = squad.Brain or PB.Brain.New("squad:" .. tostring(squad.Kind), Inf.SQUAD_TOOLS)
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
	local try = squad.Reach
	if busy then try:Hold(1) end
	local st = try:Step(now)
	if st == "done" then squad.Reach = nil return goal, false end
	if st ~= "running" then
		squad.ReachExclude[try.Key] = true
		squad.Reach = nil
		return SquadReach(squad, goal, now, false)
	end
	local k = try.Key
	if (k == "flank_left" or k == "flank_right") and not squad.FlankDone then
		local dir = goal - squad.Pos
		dir.z = 0
		dir:Normalize()
		local side = Vector(-dir.y, dir.x, 0) * (k == "flank_left" and FLANK_OFFSET or -FLANK_OFFSET)
		local mid = (squad.Pos + goal) * 0.5 + side
		if squad.Pos:DistToSqr(mid) < 400 * 400 then squad.FlankDone = true else return mid, true end
	end
	return goal, k ~= "walk"
end

local function ATIndex(members)
	for i, n in ipairs(members) do if IsValid(n) and n.PB_AT then return i end end
end

local function ThinkSquad(squad, now)
	local members = squad.Members
	if #members == 0 then return end
	if PB.Escort and squad.EscortPly then PB.Escort.Think(squad) end -- a player's escort: the goal follows the player

	-- Escort lost? Fall back to the escort's last order.
	local u = squad.Escort
	if u and not u.Alive then
		Inf.Attach(squad, nil)
		u = nil
	end

	local fighting = false
	for _, n in ipairs(members) do if IsValid(n) and Engaged(n) then fighting = true Inf.MarkPinner(squad.Base, n:GetEnemy(), now) break end end

	if u and u.Activated and u.Pos and IsValid(u.Baseplate) then -- baseplate can be gone before the unit notices it died
		local moving = u.Vel and u.Vel:Length() > 60
		local screen = Inf.Screening(u, now, moving)
		squad.Screening = screen or nil
		local slots = EscortSlots(u, #members, squad, screen)
		local deep = #members -- the AT soldier takes the deepest slot, the riflemen screen him
		for i, n in ipairs(members) do
			if IsValid(n) and now >= (n.PB_ScootUntil or 0) then
				local s = i
				if n.PB_AT then s = deep elseif i == deep then s = ATIndex(members) or i end
				-- Engaged soldiers fight on unless the tank is pulling away from them.
				local gap = n:GetPos():DistToSqr(u.Pos)
				if not Engaged(n) or (moving and gap > 1200 * 1200) then MoveTo(n, slots[s], moving or gap > 600 * 600) end
			end
		end
		squad.Pos = u.Pos
		return
	end

	local order = squad.Order
	if not order then return end
	local goal = order.Pos
	local sumPos, count = Vector(), 0
	for _, n in ipairs(members) do
		if IsValid(n) then sumPos:Add(n:GetPos()) count = count + 1 end
	end
	if count == 0 then return end
	squad.Pos = sumPos / count

	if fighting then SquadReach(squad, goal, now, true) return end -- let the engine squad AI handle the contact
	-- A hostile vehicle inside launch range: hide the riflemen, let the AT job peek, fire and scoot (sv_infantry_cover).
	-- Armour inside half the range (every launch range); a light/fast vehicle as soon as it is inside the light reach,
	-- because its autocannon out-ranges the squad (scatter on contact).
	local aim, r = PB.ATAim, PB.CV.ATRange:GetFloat()
	local threat = Inf.VehicleThreat and Inf.VehicleThreat(squad, squad.Pos, now, r * aim.LIGHT_REACH)
	-- Cover is bounded: 25 s against one threat, then 30 s of carrying on with the order (the AT soldier keeps
	-- engaging). A vehicle parked in range used to pin the squad in cover forever.
	if threat and now < (squad.CoverBreakUntil or 0) then threat = nil end
	if threat and (aim.IsLight(threat.Role) or threat.P:DistToSqr(squad.Pos) < r * r * 0.25) then
		squad.CoverSince = squad.CoverSince or now
		if now - squad.CoverSince > 25 then
			squad.CoverSince, squad.CoverBreakUntil = nil, now + 30
			Inf.CoverBreaks = (Inf.CoverBreaks or 0) + 1
		else
			Inf.TakeCover(squad, members, squad.Pos, threat.P, now)
			SquadReach(squad, goal, now, true)
			return
		end
	else
		squad.CoverSince = nil
	end
	local target, run = SquadReach(squad, goal, now, false)
	local dir = target - squad.Pos
	dir.z = 0
	dir:Normalize()
	local far = run and squad.Pos:DistToSqr(target) > 900 * 900
	for i, n in ipairs(members) do
		if IsValid(n) and now >= (n.PB_ScootUntil or 0) then
			-- riflemen lead, ringed a little ahead of the goal; the AT soldier trails behind them
			local at = n.PB_AT and target - dir * 220 or target + dir * 60 + Angle(0, i * (360 / #members), 0):Forward() * SLOT_SPACING
			MoveTo(n, at, far)
		end
	end
end

PB.Sched.Every("infantry_think", 0.25, function(now)
	-- Spread squads across ticks: each squad thinks once a second.
	for _, s in ipairs(Inf.Squads) do
		if now >= s.NextThink then
			s.NextThink = now + 1
			local ok, err = pcall(ThinkSquad, s, now)
			if not ok then ErrorNoHaltWithStack("[PB] squad " .. s.Id .. ": " .. tostring(err) .. "\n") end
			if not PB.Sched.HasBudget() then break end
		end
	end
end)
