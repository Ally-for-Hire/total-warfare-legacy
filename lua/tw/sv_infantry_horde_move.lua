-- How a creature's body closes the distance (after sv_infantry_horde.lua): it leaps (Arch.Leap), rushes the last stretch
-- (Arch.Rush), claws up walls (Arch.Climb, higher when others of its pack are at the same wall), and when it has made
-- no headway for a while it climbs, tries another way round, and at last, unwatched, finds itself past the obstacle.
-- Also when an attack animation lands (Arch.HitAt, Arch.HitFrac). Hooks: tw_soldier.lua (Think, BehaveUpdate, Melee).
local IsValid, Vector, util, math = IsValid, Vector, util, math

TW.Horde = TW.Horde or {}
local H = TW.Horde

local EVERY, STALL_S, GAIN = 0.25, 3.5, 60 -- checked this often; no GAIN u closer in STALL_S s is stalled
local CLIMB_SPEED, OVER_S = 170, 0.3
local PILE_EACH, PILE_MAX, PILE_NEAR = 60, 180, 110 -- u of extra climb per packmate at the wall
local STEP_UP, REACH_OUT = 24, 52
local YAWS = { 0, 45, -45, 90, -90, 180 }

--- Seconds from the start of the attack animation Act until it touches (Arch.HitAt seconds, or Arch.HitFrac of the
--- sequence's length). 0: at once.
function H.Windup(npc, arch, act)
	if arch.HitFrac and act and npc.SelectWeightedSequence then
		local seq = npc:SelectWeightedSequence(act)
		if seq and seq >= 0 then return arch.HitFrac * npc:SequenceDuration(seq) end
	end
	return arch.HitAt or 0
end

--- The velocity of a jump that takes T s from From to To under Gravity (u/s^2, positive).
function H.Arc(from, to, tValue, gravity)
	return Vector((to.x - from.x) / tValue, (to.y - from.y) / tValue, (to.z - from.z + 0.5 * gravity * tValue * tValue) / tValue)
end

local Tr = { mask = MASK_NPCSOLID, output = {} }
local Out = Tr.output
local function Hit(from, to, me)
	Tr.start, Tr.endpos, Tr.filter = from, to, me
	util.TraceLine(Tr)
	return Out.Hit
end

--- The top of the wall in direction (Dx, Dy) from Pos that a climb of at most MaxH reaches, or nil.
function H.Ledge(me, pos, dx, dy, maxH)
	local function Ahead(h) return Vector(pos.x + dx * REACH_OUT, pos.y + dy * REACH_OUT, pos.z + h) end
	if not Hit(Vector(pos.x, pos.y, pos.z + STEP_UP), Ahead(STEP_UP), me) then return end -- no wall here
	if Out.Entity and IsValid(Out.Entity) and (Out.Entity.TW_Squad or Out.Entity:IsPlayer()) then return end
	for h = STEP_UP * 2, maxH, STEP_UP do
		if Hit(Vector(pos.x, pos.y, pos.z + 40), Vector(pos.x, pos.y, pos.z + h + 40), me) then return end -- a roof overhead
		if not Hit(Vector(pos.x, pos.y, pos.z + h), Ahead(h), me) then
			local top = Ahead(h)
			if not Hit(top, Vector(top.x, top.y, pos.z), me) or Out.StartSolid or Out.HitNormal.z < 0.7 then return end
			local ground = Vector(top.x, top.y, Out.HitPos.z)
			if ground.z - pos.z < STEP_UP or Hit(Vector(ground.x, ground.y, ground.z + 4), Vector(ground.x, ground.y, ground.z + 48), me) then return end
			return ground
		end
	end
end

--- How high Npc can climb here: its own reach plus a share for every packmate bunched against the same spot.
function H.ClimbHeight(npc, pos)
	local base = npc.Arch and npc.Arch.Climb or 0
	if base <= 0 then return 0 end
	local extra = 0
	for _, mate in ipairs(npc.TW_Squad and npc.TW_Squad.Members or {}) do
		if mate ~= npc and IsValid(mate) and mate:GetPos():DistToSqr(pos) < PILE_NEAR * PILE_NEAR then extra = extra + PILE_EACH end
	end
	return base + math.min(extra, PILE_MAX)
end

local function Climb(npc, from, to, now, over)
	over = over or to.z + 4 -- a vault passes above what it clears, then comes down
	npc.TW_Scale = { From = from, To = to, T0 = now, Over = over, Up = math.max(0.2, (over - from.z) / CLIMB_SPEED) }
	npc.Goal = npc.Goal or to -- it thinks every tick while it has a goal
	local act = ACT_CLIMB_UP
	if not (act and (npc:SelectWeightedSequence(act) or -1) >= 0) then act = ACT_JUMP end
	if act and (npc:SelectWeightedSequence(act) or -1) >= 0 then npc.CurAct = act npc:StartActivity(act) end
	npc.TW_Moving = false
	npc.TW_Climbs = (npc.TW_Climbs or 0) + 1
end
H.Climb = Climb

--- Climbs a wall toward To, or the first way round that has one (a pit has walls on every side). True when it did.
function H.TryClimb(npc, from, to, now)
	local maxH = H.ClimbHeight(npc, from)
	if maxH <= 0 then return false end
	local yaw = math.atan2(to.y - from.y, to.x - from.x)
	for i, off in ipairs(YAWS) do
		if i > 1 and to.z < from.z + STEP_UP then return false end -- level or downhill: only a wall in the way is climbed
		local a = yaw + math.rad(off)
		local ledge = H.Ledge(npc, from, math.cos(a), math.sin(a), maxH)
		if ledge then Climb(npc, from, ledge, now) return true end
	end
	return false
end

--- Pounces at To when the arc is clear. True when it left the ground.
function H.TryLeap(npc, from, to, now)
	local leap = npc.Arch and npc.Arch.Leap
	if not leap or now < (npc.TW_LeapAt or 0) or not npc.loco:IsOnGround() then return false end
	local d = from:Distance(to)
	if d > leap.Range or d < (leap.Min or 100) then return false end
	local tValue = math.Clamp(d / leap.Speed, 0.35, 1.1)
	local gravity = 600
	local vel = H.Arc(from, Vector(to.x, to.y, to.z + 20), tValue, gravity)
	local top = Vector((from.x + to.x) * 0.5, (from.y + to.y) * 0.5, (from.z + to.z) * 0.5 + 40 + gravity * tValue * tValue / 8)
	npc.TW_LeapAt = now + 0.5 -- a blocked arc is looked at again, not every check
	if Hit(Vector(from.x, from.y, from.z + 40), top, npc) then return false end
	if Hit(top, Vector(to.x, to.y, to.z + 40), npc) and not (IsValid(Out.Entity) and (Out.Entity.TW_Squad or Out.Entity:IsPlayer())) then return false end
	npc.TW_LeapAt, npc.TW_LeapUntil, npc.TW_LeapFrom = now + leap.Gap * (0.8 + math.random() * 0.4), now + tValue + 0.4, now
	npc.Goal = npc.Goal or to
	npc.loco:Jump()
	npc.loco:SetVelocity(vel)
	local act = ACT_RANGE_ATTACK1 and (npc:SelectWeightedSequence(ACT_RANGE_ATTACK1) or -1) >= 0 and ACT_RANGE_ATTACK1 or ACT_JUMP
	if act then npc:RestartGesture(act) end
	local sound = npc.Arch.Sound and npc.Arch.Sound.attack
	if sound then (TW.Emit or npc.EmitSound)(npc, sound) end
	npc.TW_Leaps = (npc.TW_Leaps or 0) + 1
	return true
end

--- BehaveUpdate while climbing or in the air. True: do not steer.
function H.Moving(npc, now)
	local scale = npc.TW_Scale
	if scale then
		npc.StillSince = nil
		npc.loco:SetVelocity(vector_origin)
		local since = now - scale.T0
		local from, to, over = scale.From, scale.To, scale.Over
		if since < scale.Up then
			npc:SetPos(Vector(from.x, from.y, from.z + (over - from.z) * since / scale.Up))
			return true
		end
		local f = (since - scale.Up) / OVER_S
		if f < 1 then
			npc:SetPos(Vector(from.x + (to.x - from.x) * f, from.y + (to.y - from.y) * f, over))
			return true
		end
		npc:SetPos(Vector(to.x, to.y, to.z + 4))
		npc.loco:SetVelocity(vector_origin) -- the engine reads a placed body's jump as speed
		npc.TW_Scale, npc.GoalChanged, npc.TW_Way = nil, true, nil
		return true
	end
	if not npc.TW_LeapUntil then return false end
	if now < npc.TW_LeapUntil and not (now > npc.TW_LeapFrom + 0.2 and npc.loco:IsOnGround()) then return true end
	npc.TW_LeapUntil, npc.GoalChanged, npc.TW_Way = nil, true, nil
	return false
end

-- Nothing on foot rises this fast by itself (a hop is under 300 u/s): a blast's shove or the engine freeing a body from
-- inside something flung soldiers into the sky. Nothing runs FLUNG u/s either: a pushed or pasted prop did that.
local LAUNCH_Z, FLUNG, CALM_EVERY = 450, 900, 0.1
function H.Calm(npc, now)
	if npc.TW_LeapUntil or npc.TW_Scale or npc.TW_Ride or now < (npc.TW_CalmAt or 0) or not npc.loco then return end
	npc.TW_CalmAt = now + CALM_EVERY
	local vel = npc.loco:GetVelocity()
	local flat = vel.x * vel.x + vel.y * vel.y > FLUNG * FLUNG
	if flat or vel.z > LAUNCH_Z then
		npc.loco:SetVelocity(flat and Vector(0, 0, math.min(vel.z, 0)) or Vector(vel.x * 0.25, vel.y * 0.25, 0))
		npc.TW_Calmed = (npc.TW_Calmed or 0) + 1
	end
end

--- Watches headway toward To. True once for each STALL_S s without getting GAIN u closer.
function H.Stalled(npc, to, dist, now)
	local mark = npc.TW_Head
	if not mark or mark.To:DistToSqr(to) > 600 * 600 or now - mark.Seen > 1 then
		npc.TW_Head = { To = to, Best = dist, At = now, Seen = now, Tries = 0 }
		return false
	end
	mark.Seen = now
	if dist < mark.Best - GAIN then mark.Best, mark.At, mark.Tries = dist, now, 0 return false end
	if now - mark.At < STALL_S then return false end
	mark.At, mark.Tries = now, mark.Tries + 1
	return true
end

-- Walking through other bodies (never walls or props), for a pack jammed against itself in a gap.
local SQUEEZE_S, JAM_NEAR, WATER_RISE, BANK = 2.5, 60, 320, 130
local ThroughBodies = bit.band(MASK_NPCSOLID or 0, bit.bnot(CONTENTS_MONSTER or 0))

function H.Jammed(npc, from)
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.Base == npc.TW_Base then
			for _, mate in ipairs(squad.Members) do
				if mate ~= npc and IsValid(mate) and mate:GetPos():DistToSqr(from) < JAM_NEAR * JAM_NEAR then return true end
			end
		end
	end
	return false
end

local function Squeeze(npc, now)
	if not npc.SetSolidMask then return false end
	npc:SetSolidMask(ThroughBodies)
	npc.TW_SqueezeUntil, npc.GoalChanged = now + SQUEEZE_S, true
	return true
end

--- Dry ground under (X, Y) up to WATER_RISE above From, or nil.
local function Shore(npc, from, x, y)
	if not Hit(Vector(x, y, from.z + WATER_RISE), Vector(x, y, from.z), npc) or Out.StartSolid or Out.HitNormal.z < 0.7 then return end
	local ground = Vector(Out.HitPos.x, Out.HitPos.y, Out.HitPos.z)
	if bit.band(util.PointContents(Vector(x, y, ground.z + 12)), CONTENTS_WATER) == 0 then return ground end
end

--- Out of deep water: up and over to the dry ground round it that lies nearest the target.
function H.Swim(npc, from, to, now)
	local best, bestD
	for _, r in ipairs({ 120, 280, 480 }) do
		for i = 0, 7 do
			local ground = Shore(npc, from, from.x + math.cos(i * math.pi / 4) * r, from.y + math.sin(i * math.pi / 4) * r)
			local d = ground and ground:DistToSqr(to)
			if d and (not bestD or d < bestD) then best, bestD = ground, d end
		end
		if best then break end
	end
	if not best then return false end
	local dx, dy = best.x - from.x, best.y - from.y
	local flat = math.sqrt(dx * dx + dy * dy)
	if flat > BANK then -- wade to the bank first: climbing from mid water carried it through the air
		local at = Vector(best.x - dx / flat * (BANK - 20), best.y - dy / flat * (BANK - 20), from.z)
		npc.Detour, npc.DetourUntil = { at }, now + 1 + flat / 80
		return true
	end
	Climb(npc, from, best, now)
	return true
end

--- Whether the creature stands inside something solid that is not another body (a structure raised round it).
function H.Wedged(npc, from)
	local mins, maxs = npc:GetCollisionBounds()
	local at = Vector(from.x, from.y, from.z + 18)
	Tr.start, Tr.endpos, Tr.filter, Tr.mins, Tr.maxs, Tr.mask = at, at, npc, mins, maxs, ThroughBodies
	util.TraceHull(Tr)
	Tr.mask = MASK_NPCSOLID
	return Out.StartSolid == true
end

local function Relocate(npc, from, to, tries)
	local nav = TW.Nav
	local dir = to - from
	dir:Normalize()
	local node = nav and nav.Ready and nav.Nearest(from + dir * (160 + 60 * math.min(tries, 6)))
	local at = node and nav.Pos[node]
	if not at or at:DistToSqr(from) > 700 * 700 or at.z > from.z + 150 then return false end -- never up where it would fall
	if TW.SoldierWatched and (TW.SoldierWatched(from) or TW.SoldierWatched(at)) then return false end -- seen, that is a teleport
	npc:SetPos(Vector(at.x, at.y, at.z + 4))
	npc.GoalChanged, npc.TW_Way, npc.TW_Head = true, nil, nil
	return true
end

--- Out of a stall, by what holds it: water, its own pack, a wall (claws or burrows or leaps), being inside something;
--- at last on to walkable ground nearby (sooner when nobody is watching), else another way round.
function H.Escape(npc, from, to, now)
	local tries = npc.TW_Head.Tries
	if npc:WaterLevel() >= 2 and H.Swim(npc, from, to, now) then return "swim" end
	if tries == 1 and H.Jammed(npc, from) and Squeeze(npc, now) then return "squeeze" end
	if npc.Arch and H.Vault and H.Vault(npc, from, to, now) then return "vault" end
	if H.TryClimb(npc, from, to, now) then return "climb" end
	if npc.Arch and npc.Arch.Burrow and npc.Burrow and now >= (npc.BurrowAt or 0) then
		local dir = to - from
		dir:Normalize()
		local at = from + dir * math.min(600, from:Distance(to))
		at.z = from.z
		npc:Burrow(at, now)
		return "burrow"
	end
	if H.TryLeap(npc, from, to, now) then return "leap" end
	if H.Jammed(npc, from) and tries < 4 and Squeeze(npc, now) then return "squeeze" end
	if ((tries >= 2 and H.Wedged(npc, from)) or (tries >= 3 and npc.TW_Far) or tries >= 5) and Relocate(npc, from, to, tries) then return "moved" end
	local a = math.atan2(to.y - from.y, to.x - from.x) + math.rad((tries % 2 == 0 and -1 or 1) * (60 + 30 * math.min(tries, 3)))
	local nudge = TW.Infantry and TW.Infantry.SafeNudge
	local side = nudge and nudge(from, math.cos(a) * 160, math.sin(a) * 160)
	if side then
		npc.Detour, npc.DetourUntil = { side }, now + 2
		return "round"
	end
end

--- A creature's think: pounce, rush, and get unstuck.
function H.Move(npc, now)
	H.Calm(npc, now)
	if npc.TW_SqueezeUntil and now >= npc.TW_SqueezeUntil then npc.TW_SqueezeUntil = nil npc:SetSolidMask(MASK_NPCSOLID) end
	if now < (npc.TW_MoveAt or 0) or npc.Burrowed or npc.TW_Ride or npc.TW_Scale or npc.TW_LeapUntil then return end
	npc.TW_MoveAt = now + EVERY
	local arch, enemy, squad = npc.Arch, npc.Enemy, npc.TW_Squad
	local prey = squad and squad.Prey and squad.PreyPos
	local to = IsValid(enemy) and (npc.StrikeAt and npc:StrikeAt(enemy) or enemy:GetPos()) or prey or npc.Goal
	if not to then return end
	local from = npc:GetPos()
	local dist = from:Distance(to)
	if IsValid(enemy) and H.TryLeap(npc, from, to, now) then return end
	local rush = arch.Rush
	if rush and npc.Goal then
		local on = (IsValid(enemy) or prey) and dist < rush.Range and dist > arch.Range
		if on or npc.TW_Rushing then npc.loco:SetDesiredSpeed(on and npc.RunSpeed * rush.Mul or npc.RunSpeed) end
		npc.TW_Rushing = on or nil
	end
	local reach = IsValid(enemy) and math.max(arch.Range, 90) or 160
	local waiting = squad and squad.Pack and squad.Pack.Phase == "mass" -- standing with its pack is not being stuck
	if waiting or dist <= reach then npc.TW_Head = nil return end
	if H.Stalled(npc, to, dist, now) then H.Escape(npc, from, to, now) end
end
