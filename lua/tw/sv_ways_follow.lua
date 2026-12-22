-- Ways (sv_ways.lua): a soldier walking a path over it. Walks and drops are steered; a gap is jumped with the bot's own
-- jump; a mantle or ladder is a climb played over time (up at the wall, then over the edge). Doors in the way are opened
-- and glass broken as he reaches them. W.Follow returns false whenever Ways cannot help, and the soldier falls back to
-- its own steering for a while.

TW = TW or {}
TW.Ways = TW.Ways or {}
local W = TW.Ways
local Vector, CurTime, IsValid = Vector, CurTime, IsValid

-- TW.SoldierFace lives in tw_soldier.lua, which can load after this file; until it has, he just is not turned.
local function Face(me, point) if TW.SoldierFace then TW.SoldierFace(me, point) end end

W.ARRIVE2 = 34 * 34      -- close enough to a step, level
W.GOAL_R2 = 24 * 24      -- arrived: this near the goal itself (level) once the route's last floor is passed, when it lies in clear sight
W.GOAL_NEAR2 = 120 * 120 -- arrived without sight of the goal (a wall, another storey): this near it, in space
W.GOAL_DZ = 48           -- the goal counts as level with him within this height
W.GOAL_S = 4             -- the last stretch to a goal is walked this long at most, then he is done where he stands
W.LOOK_AHEAD = 3         -- walk steps steered past when the next ones are plain walking
W.CLIMB_SPEED = 150      -- u/s up a wall or ladder
W.FAIL_MAX, W.REST_S = 3, 6
W.RETARGET = 2           -- a goal within this many lattice steps of the route's end keeps the route; only the end moves
W.RETARGET_FRAC = 0.25   -- or within this share of his distance to the route's end, when that is more
W.DOOR_EVERY = 0.4
W.AIM_EVERY = 0.5        -- seconds between checks that the steered-past steps are still in clear sight
W.JOIN_DZ = 4            -- height weighs this much more than distance when joining a route (another storey is far)
W.SIDESTEP_U = 56        -- how far aside he steps when a body (another soldier, a prop, a vehicle) holds him
W.SIDESTEP_S = 0.7       -- seconds he takes over it
W.SIDESTEP_MAX = 3       -- sidesteps per step of the route before a hold counts as a failed move
local SEE_MINS, SEE_MAXS = Vector(-14, -14, 0), Vector(14, 14, 40)

-- How soldiers used Ways since the map started (read by tw_status and the test probe).
-- NoRoute splits into NoFrom / NoTo (no floor near the soldier / the goal), Apart (the goal's floor is on a piece of the
-- graph his does not reach, with none of his near it), NoPath and Busy (sv_ways_path.lua W.Miss); Nearer counts goals
-- moved to the nearest floor he can reach;
-- Abandoned counts routes dropped because the goal moved on before he arrived; Kept counts goal moves a route absorbed.
-- Stuck splits into StuckWall (brushes stand between him and where he steered) and StuckBody (the way is clear of
-- brushes: other soldiers, props or vehicles held him).
W.Stats = W.Stats or {}
local Stats = W.Stats
for _, key in ipairs({ "Routed", "NoRoute", "Arrived", "Abandoned", "Kept", "Returns", "Climbs", "Ladders", "Gaps", "Stuck", "Rests",
	"Doors", "Glass", "NoFrom", "NoTo", "Apart", "Nearer", "NoPath", "Busy", "StuckWall", "StuckBody", "Sidesteps", "Rounds" }) do Stats[key] = Stats[key] or 0 end
Stats.Misses = Stats.Misses or {}

local function Climbing(me, steps, i, now)
	local from, to = me:GetPos(), steps[i]
	local rise = math.max(8, to.z - from.z)
	local act = steps[i].kind == W.LADDER and ACT_CLIMB_UP or ACT_JUMP
	if (me:SelectWeightedSequence(act) or -1) < 0 then act = nil end
	return { From = from, To = Vector(to.x, to.y, to.z), T0 = now, Up = rise / W.CLIMB_SPEED, Over = 0.35, Act = act }
end

--- One tick of a climb: the body rises at the wall, then steps over onto the floor. True when finished.
local function ClimbTick(me, c, now)
	if c.Path then -- a ladder of the map's own: along its rail (sv_ways_ladders.lua)
		local at, done = W.RailAt(c, now)
		me:SetPos(at)
		return done
	end
	local t = now - c.T0
	local from, to = c.From, c.To
	if t < c.Up then
		local f = t / c.Up
		me:SetPos(Vector(from.x, from.y, from.z + (to.z + 4 - from.z) * f))
		return false
	end
	local f = math.min(1, (t - c.Up) / c.Over)
	me:SetPos(Vector(from.x + (to.x - from.x) * f, from.y + (to.y - from.y) * f, to.z + 4))
	return f >= 1
end

local DoorTr = { output = {} }
--- Opens a door or breaks glass just ahead of Me; breaking something runs hook TW_Breach(soldier, pos).
local function ClearAhead(me)
	local start = me:GetPos() + Vector(0, 0, 40)
	DoorTr.start, DoorTr.endpos, DoorTr.filter = start, start + me:GetForward() * 56, me
	util.TraceLine(DoorTr)
	local e = DoorTr.output.Entity
	if not (DoorTr.output.Hit and IsValid(e)) then return end
	local class = e:GetClass()
	if string.sub(class, 1, 9) == "func_door" or string.sub(class, 1, 9) == "prop_door" then
		e:Fire("Open")
		Stats.Doors = Stats.Doors + 1
	elseif class == "func_breakable" then
		e:Fire("Break")
		Stats.Glass = Stats.Glass + 1
		hook.Run("TW_Breach", me, DoorTr.output.HitPos)
	elseif class == "func_breakable_surf" then
		e:Fire("Shatter", "0.5 0.5 128")
		Stats.Glass = Stats.Glass + 1
		hook.Run("TW_Breach", me, DoorTr.output.HitPos)
	end
end

local function Rest(me, now)
	Stats.Rests = Stats.Rests + 1
	me.TW_Way, me.TW_WayRest = nil, now + W.REST_S
	return false
end

--- Whether a route ending at Last, walked by a soldier at Pos, still serves Goal: the goal may sit RETARGET lattice
--- steps from the route's end, or RETARGET_FRAC of his distance to that end when that is more (a far goal that shifts
--- barely changes the way there; the last stretch is routed afresh when he gets there).
function W.Serves(last, pos, goal)
	local near = W.Spacing * W.RETARGET
	local reach2 = math.max(near * near, W.RETARGET_FRAC * W.RETARGET_FRAC * ((last.x - pos.x) ^ 2 + (last.y - pos.y) ^ 2))
	return (goal.x - last.x) ^ 2 + (goal.y - last.y) ^ 2 <= reach2
end

-- Abandoned routes by how far the goal jumped (Jumps: under 500, 1000, 2000 u, more) and by that jump over his distance
-- to the route's end (Shares: under 0.5, 1, 2, more): small shares mean the follower is too strict, large ones that
-- the goal itself went somewhere else.
local JUMP_EDGES, SHARE_EDGES = { 500, 1000, 2000 }, { 0.5, 1, 2 }
Stats.Jumps, Stats.Shares = Stats.Jumps or { 0, 0, 0, 0 }, Stats.Shares or { 0, 0, 0, 0 }
local function Bucket(edges, v)
	for i = 1, #edges do if v < edges[i] then return i end end
	return #edges + 1
end
function W.CountJump(jump, last, pos)
	local left = math.max(1, math.sqrt((last.x - pos.x) ^ 2 + (last.y - pos.y) ^ 2))
	local j, s = Bucket(JUMP_EDGES, jump), Bucket(SHARE_EDGES, jump / left)
	Stats.Jumps[j], Stats.Shares[s] = Stats.Jumps[j] + 1, Stats.Shares[s] + 1
end

--- The step a soldier at Pos joins Steps at: the one after the step nearest him (height counts JOIN_DZ times), so a
--- route answered after he walked on does not send him back to its start. At least 2 (step 1 is where it was asked).
function W.Join(steps, pos)
	local best, bestD = 1, math.huge
	for i = 1, #steps do
		local s = steps[i]
		local d = (s.x - pos.x) ^ 2 + (s.y - pos.y) ^ 2 + ((s.z - pos.z) * W.JOIN_DZ) ^ 2
		if d < bestD then best, bestD = i, d end
	end
	return math.max(2, math.min(best + 1, #steps))
end

--- Whether a soldier's body sweeps clear from Pos to step S over brushes (other soldiers and props are left to the
--- stuck path): steering cuts straight past a step only where nothing solid stands between.
function W.Sees(pos, s)
	local up = W.STEP + 2
	local tr = util.TraceHull({ start = Vector(pos.x, pos.y, pos.z + up), endpos = Vector(s.x, s.y, s.z + up),
		mins = SEE_MINS, maxs = SEE_MAXS, mask = MASK_NPCSOLID_BRUSHONLY })
	return not tr.Hit and not tr.StartSolid
end

--- A point SIDESTEP_U to one side of the way from Pos to Aim (a little ahead), whose way is clear (W.Sees), or nil.
--- Turn (a count) alternates the side tried first, so a pair of soldiers that meet do not step the same way forever.
function W.Sidestep(pos, aim, turn)
	local dx, dy = aim.x - pos.x, aim.y - pos.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return nil end
	dx, dy = dx / len, dy / len
	local first = turn % 2 == 0 and 1 or -1
	for _, sign in ipairs({ first, -first }) do
		local at = Vector(pos.x - dy * sign * W.SIDESTEP_U + dx * 24, pos.y + dx * sign * W.SIDESTEP_U + dy * 24, pos.z)
		if W.Sees(pos, at) then return at end
	end
end

--- Asks a route to Goal for Me. Old/OldI: the route he is on, walked while this one is found.
local function Ask(me, goal, fails, old, oldI, back)
	local st = { Goal = goal, Asked = goal, Pending = true, I = 2, Fails = fails, Gen = W.Gen, BlockGen = W.BlockGen, Old = old, OldI = oldI, Back = back }
	me.TW_Way = st
	W.Request(me:GetPos(), goal, function(steps)
		if me.TW_Way ~= st then return end
		st.Pending, st.Steps, st.Old = false, steps, nil
		if steps and IsValid(me) then st.I = W.Join(steps, me:GetPos()) end
		if steps then Stats.Routed = Stats.Routed + 1 else Stats.NoRoute = Stats.NoRoute + 1 end
	end)
	return st
end

--- While a new route is found he keeps walking the old one, so a new goal is not a stop; a climb or gap on it, or its
--- end, waits for the new route.
local function Coast(me, st)
	local old = st.Old
	local step = old and old[st.OldI]
	if not old and me.Arch then -- a creature with no route yet runs at a near, level goal instead of standing
		local at, goal = me:GetPos(), st.Goal
		if math.abs(goal.z - at.z) < 60 and at:DistToSqr(goal) < 900 * 900 then me.loco:Approach(goal, 1) Face(me, goal) end
		return true
	end
	if not step or (step.kind ~= W.WALK and step.kind ~= W.DROP) then return true end
	local pos = me:GetPos()
	if (step.x - pos.x) ^ 2 + (step.y - pos.y) ^ 2 < W.ARRIVE2 then st.OldI = st.OldI + 1 return true end
	local at = Vector(step.x, step.y, step.z)
	me.loco:Approach(at, 1)
	Face(me, at)
	return true
end

--- Whether Ways routes Ent now: a NextBot soldier, the graph ready, tw_ways on, and not resting after failures. Such a
--- soldier is given where his squad is going, not the squad's short legs (sv_infantry_brain.lua).
function W.Routes(ent, now)
	local cv = TW.CV and TW.CV.Ways
	if not W.Ready or (cv and not cv:GetBool()) or ent.loco == nil then return false end
	return not (ent.TW_WayRest and now < ent.TW_WayRest)
end

--- Moves Me (a tw_soldier) toward Goal along Ways. Returns "done" on arrival, true while Ways steers, false when the
--- caller should steer instead (no graph, no route, resting after repeated failures).
function W.Follow(me, now, goal, fresh)
	if not W.Routes(me, now) then return false end
	local st = me.TW_Way
	local live = st and st.Gen == W.Gen and W.StillOpen(st) -- a structure raised across the rest of it ends it
	local last = live and st.Steps and st.Steps[#st.Steps]
	if live and (st.Climb or st.JumpAt or (st.Pending and me.Arch)) then
		goal = st.Goal -- a climb or jump finishes first; a creature chasing waits for the route it asked for
	elseif last and W.Serves(last, me:GetPos(), goal) then
		if st.Goal:DistToSqr(goal) > 64 * 64 then Stats.Kept = Stats.Kept + 1 end
		st.Goal = goal
	end
	if not live or st.Goal:DistToSqr(goal) > 64 * 64 then
		if st and st.Steps then
			Stats.Abandoned = Stats.Abandoned + 1
			if last then W.CountJump(st.Goal:Distance(goal), last, me:GetPos()) end
			if st.Back and st.Back:DistToSqr(goal) < 200 * 200 then Stats.Returns = Stats.Returns + 1 end
		end
		local old, oldI
		if live then
			if st.Pending then old, oldI = st.Old, st.OldI else old, oldI = st.Steps, st.I end
		end
		st = Ask(me, goal, st and st.Goal:DistToSqr(goal) <= 64 * 64 and st.Fails or 0, old, oldI, st and st.Goal)
	end
	if st.Pending then return Coast(me, st) end
	local steps = st.Steps
	if not steps then return Rest(me, now) end
	local loco = me.loco
	if st.Climb then
		me.StillSince = nil -- a climb is movement: the stall watchdog must not nudge him off the wall
		loco:SetVelocity(vector_origin)
		if ClimbTick(me, st.Climb, now) then st.Climb, st.I = nil, st.I + 1 end
		return true
	end
	if st.JumpAt then
		if now - st.JumpAt < 0.25 or not loco:IsOnGround() then return true end
		st.JumpAt = nil
		local to = steps[st.I]
		if to and (me:GetPos().x - to.x) ^ 2 + (me:GetPos().y - to.y) ^ 2 > W.ARRIVE2 * 4 then return W.Stuck(me, st, now) end
		st.I = st.I + 1
	end
	if st.Side then
		if now < st.SideUntil then
			loco:Approach(st.Side, 1)
			Face(me, st.Side)
			return true
		end
		st.Side = nil
	end
	local step = steps[st.I]
	if not step then
		if st.Asked and st.Asked:DistToSqr(goal) >(W.Spacing * W.RETARGET) ^ 2 then -- kept while the goal drifted on: route the rest
			Ask(me, goal, st.Fails, nil, nil)
			return true
		end
		local at = me:GetPos()
		local flat = (goal.x - at.x) ^ 2 + (goal.y - at.y) ^ 2
		if flat > W.GOAL_R2 then
			-- The route ends at the floor nearest the goal, which is not the goal: walk the rest while it is in clear sight.
			st.CloseAt = st.CloseAt or now
			if now >= (st.HopUntil or 0) then
				st.Hop, st.HopUntil = math.abs(goal.z - at.z) < W.GOAL_DZ and W.Sees(at, goal), now + W.AIM_EVERY
			end
			if (st.Hop and now - st.CloseAt < W.GOAL_S) or at:DistToSqr(goal) > W.GOAL_NEAR2 then
				loco:Approach(goal, 1)
				Face(me, goal)
				if loco:IsStuck() then return W.Stuck(me, st, now) end
				return true
			end
		end
		me.TW_Way = nil
		Stats.Arrived = Stats.Arrived + 1
		return "done"
	end
	local pos = me:GetPos()
	local dx, dy, dz = step.x - pos.x, step.y - pos.y, step.z - pos.z
	local kind = step.kind
	local rail, up
	if kind == W.LADDER and W.RailFor then rail, up = W.RailFor(step, pos) end
	if rail then
		local start = up and rail.FootNode or rail.HeadNode
		if (start.x - pos.x) ^ 2 + (start.y - pos.y) ^ 2 < (W.Spacing * 0.75) ^ 2 then
			st.Climb = W.RailClimb(rail, up, pos, step, now, W.CLIMB_SPEED)
			Stats.Ladders = Stats.Ladders + 1
			Face(me, up and rail.High or rail.Low)
			if (me:SelectWeightedSequence(ACT_CLIMB_UP) or -1) >= 0 then me.CurAct = ACT_CLIMB_UP me:StartActivity(ACT_CLIMB_UP) me.TW_Moving = false end
			return true
		end
		step = start -- first to the end of the ladder he is at
		dx, dy, dz, kind = step.x - pos.x, step.y - pos.y, step.z - pos.z, W.WALK
		if dx * dx + dy * dy < W.ARRIVE2 then loco:Approach(start, 1) return true end
	end
	if kind == W.MANTLE or kind == W.LADDER then
		if dx * dx + dy * dy < (W.Spacing + 24) ^ 2 then
			st.Climb = Climbing(me, steps, st.I, now)
			if kind == W.LADDER then Stats.Ladders = Stats.Ladders + 1 else Stats.Climbs = Stats.Climbs + 1 end
			if st.Climb.Act then me.CurAct = st.Climb.Act me:StartActivity(st.Climb.Act) me.TW_Moving = false end
			return true
		end
	elseif kind == W.GAP then
		if dx * dx + dy * dy < (W.GAP_MAX + 40) ^ 2 and math.abs(dz) < 48 and loco:IsOnGround() then
			local target = Vector(step.x, step.y, step.z)
			local dir = Vector(dx, dy, 0)
			dir:Normalize()
			loco:JumpAcrossGap(target, dir)
			Stats.Gaps = Stats.Gaps + 1
			st.JumpAt = now
			return true
		end
	elseif dx * dx + dy * dy < W.ARRIVE2 and dz < 48 and dz > -W.DROP_MAX then
		st.I, st.Sidesteps = st.I + 1, 0
		return true
	elseif st.AimFor == st.I and st.AimI > st.I and (st.Aim.x - pos.x) ^ 2 + (st.Aim.y - pos.y) ^ 2 < W.ARRIVE2 and math.abs(st.Aim.z - pos.z) < 48 then
		st.I, st.Sidesteps = st.AimI + 1, 0 -- he cut the corner to a later step: the ones he steered past are behind him
		return true
	end
	-- Steer past plain walking steps: aim at the furthest of the next few that are walked and in clear sight, so a route
	-- that bends round a wall is not cut into the wall. Rechecked when the step changes and every AIM_EVERY.
	local aim, aimI = step, st.I
	if rail then aim = step
	elseif st.AimFor == st.I and now < st.AimUntil then aim = st.Aim
	else
		local j = st.I
		while j < st.I + W.LOOK_AHEAD and steps[j + 1] and steps[j + 1].kind == W.WALK and steps[j].kind == W.WALK and W.Sees(pos, steps[j + 1]) do
			j = j + 1
			aim, aimI = steps[j], j
		end
		st.Aim, st.AimI, st.AimFor, st.AimUntil = aim, aimI, st.I, now + W.AIM_EVERY
	end
	local at = Vector(aim.x, aim.y, aim.z)
	loco:Approach(at, 1)
	Face(me, at)
	if now >= (st.DoorAt or 0) then st.DoorAt = now + W.DOOR_EVERY ClearAhead(me) end
	if loco:IsStuck() then return W.Stuck(me, st, now) end
	return true
end

-- What holds a soldier whose way looks clear (StuckBody): a short sweep at his feet toward where he steered, counted in
-- Stats.StuckBy by the blocking entity's class, "low" for world below the sight sweep (a kerb or a stair lip under
-- W.STEP + 2), or "none".
Stats.StuckBy = Stats.StuckBy or {}
W.STUCKBY_MAX = 24 -- distinct classes kept
local FeetTr = { mask = MASK_NPCSOLID, mins = Vector(-14, -14, 2), maxs = Vector(14, 14, 40), output = {} }
function W.StuckBy(me, aim)
	local pos = me:GetPos()
	local dx, dy = aim.x - pos.x, aim.y - pos.y
	local len = math.sqrt(dx * dx + dy * dy)
	if len < 1 then return "none" end
	FeetTr.start, FeetTr.endpos, FeetTr.filter = pos, Vector(pos.x + dx / len * 32, pos.y + dy / len * 32, pos.z), me
	util.TraceHull(FeetTr)
	local out = FeetTr.output
	if not out.Hit then return "none" end
	if out.HitWorld or not IsValid(out.Entity) then return "low" end
	return out.Entity:GetClass(), out.Entity
end

-- A prop of real size in the way (a car, a crate stack, a hulk) is walked round by its own shape, as a fort piece is
-- (tw_soldier.lua TW.SoldierRoundPiece): back out to his side of it, then to the nearer end toward the goal, as a detour
-- of ROUND_S s per point. Smaller things are stepped past (W.Sidestep).
W.ROUND_MIN, W.ROUND_S = 40, 3
--- The round-about points past Ent toward Goal from Pos, or nil when Ent is too small or not a prop to walk round.
function W.RoundPoints(ent, pos, goal)
	if not (IsValid(ent) and TW.SoldierRoundPiece and string.sub(ent:GetClass(), 1, 12) == "prop_physics") then return nil end
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	local sx, sy = maxs.x - mins.x, maxs.y - mins.y
	if math.max(sx, sy) < W.ROUND_MIN then return nil end
	local axis = sx >= sy and ent:GetForward() or ent:GetRight()
	axis.z = 0
	if axis:Dot(axis) < 1e-4 then return nil end
	axis:Normalize()
	return TW.SoldierRoundPiece(pos, ent:WorldSpaceCenter(), axis, math.max(sx, sy) / 2, math.min(sx, sy), goal)
end

--- A stuck or missed move: route again, and after FAIL_MAX in a row leave the goal to the caller for REST_S.
function W.Stuck(me, st, now)
	me.loco:ClearStuck()
	Stats.Stuck = Stats.Stuck + 1
	local aim = st.Aim or (st.Steps and st.Steps[st.I])
	if aim then
		local wall = not W.Sees(me:GetPos(), aim)
		Stats.StuckWall, Stats.StuckBody = Stats.StuckWall + (wall and 1 or 0), Stats.StuckBody + (wall and 0 or 1)
		if not wall then
			local by, ent = W.StuckBy(me, aim)
			local counts = Stats.StuckBy
			if not counts[by] and (Stats.StuckByKinds or 0) < W.STUCKBY_MAX then Stats.StuckByKinds = (Stats.StuckByKinds or 0) + 1 counts[by] = 0 end
			if counts[by] then counts[by] = counts[by] + 1 end
			local points = ent and not st.Climb and W.RoundPoints(ent, me:GetPos(), st.Goal or aim)
			if points then
				me.Detour, me.DetourUntil = points, now + W.ROUND_S * #points
				Stats.Rounds = (Stats.Rounds or 0) + 1
				return true
			end
		end
		-- A body in a clear way is not the route's fault: routing again from here gives the same route. Step aside instead.
		local turns = st.Sidesteps or 0
		local side = not wall and not st.Climb and turns < W.SIDESTEP_MAX and W.Sidestep(me:GetPos(), aim, turns + (me.EntIndex and me:EntIndex() or 0))
		if side then
			st.Side, st.SideUntil, st.Sidesteps = side, now + W.SIDESTEP_S, turns + 1
			Stats.Sidesteps = Stats.Sidesteps + 1
			return true
		end
	end
	st.Fails = (st.Fails or 0) + 1
	if st.Fails >= W.FAIL_MAX then return Rest(me, now) end
	st.Pending, st.Climb, st.JumpAt, st.I = true, nil, nil, 2
	W.Request(me:GetPos(), st.Goal, function(steps)
		if me.TW_Way ~= st then return end
		st.Pending, st.Steps = false, steps
		if steps and IsValid(me) then st.I = W.Join(steps, me:GetPos()) end
	end)
	return true
end
