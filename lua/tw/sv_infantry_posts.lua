-- Knowing the ground: every patch a squad has stood near is learned once (which sides a man can crouch behind and shoot
-- over, how far he sees each way, how thick the brush is) and shared by every squad. Each soldier takes the spot that
-- suits his gun, faces where the enemy comes from, and shifts now and then. Veterans and led squads pick the better
-- spots and hold them longer.
local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local floor, max, min, random = math.floor, math.max, math.min, math.random
local Inf = TW.Infantry

local CELL, LOW, EYE, NEAR_WALL, FAR, STALE, KEEP = 96, 30, 64, 70, 3000, 120, 3000
local PER_SECOND = 14 -- new spots learned a second, over every squad (17 traces each)
local RINGS, SPOKES, APART, HOLD_AT = { 120, 260, 420, 600 }, 8, 100, 700
local HOLD_BASE, HOLD_SKILL, FIGHT_HOLD, FIGHT_LOOKS = 30, 8, 3, 5
-- Every order is held once the squad is there, except the ones that are movement or work all the way.
local BUSY = { retreat = true, dig = true, hunt = true, escort_player = true }
-- Arcs round the front, in 45 degree steps; the last man of four or more watches behind. Long guns watch the front.
local SECTORS, REAR, ALARM = { 0, 1, -1, 2, -2 }, 4, 10

-- Compass: 1 is +x, counting left in 45 degree steps.
local DIRS = {}
for I = 1, 8 do DIRS[I] = Vector(math.cos((I - 1) * math.pi / 4), math.sin((I - 1) * math.pi / 4), 0) end
local function Heading(dx, dy) return floor((math.atan2(dy, dx) / (math.pi / 4)) + 0.5) % 8 + 1 end
Inf.Heading = Heading

local function Solid(ent) return not (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsVehicle() or ent.TW_Unit) end -- a hull drives off
local Tr = { mask = MASK_SOLID, filter = Solid, output = {} }
local function Line(from, to)
	Tr.start, Tr.endpos = from, to
	util.TraceLine(Tr)
	return Tr.output
end

local Spots, Count, Window, Used = {}, 0, 0, 0
function Inf.ForgetGround() Spots, Count, Window, Used = {}, 0, 0, 0 end

--- The learned spot at a point ({ Pos, Cover[8], Reach[8], Brush }), learning it if this second's budget allows.
--- Water over the ankle: nobody is posted or sent into it. Free on a map without water.
function Inf.Wet(pos)
	if TW.Nav and TW.Nav.HasWater == false or not (util.PointContents and CONTENTS_WATER) then return false end
	return bit.band(util.PointContents(pos + Vector(0, 0, 16)) or 0, CONTENTS_WATER) ~= 0
end

--- Pos, or if it is wet the first dry ground from it back toward From; nil when there is none.
function Inf.Dry(pos, from)
	if not Inf.Wet(pos) then return pos end
	local dx, dy = from.x - pos.x, from.y - pos.y
	local len = math.sqrt(dx * dx + dy * dy)
	for d = 64, math.min(len, 1024), 64 do
		local x, y = pos.x + dx / len * d, pos.y + dy / len * d
		local down = util.TraceLine({ start = Vector(x, y, pos.z + 160), endpos = Vector(x, y, pos.z - 200), mask = MASK_SOLID_BRUSHONLY })
		if down.Hit and not down.StartSolid and not Inf.Wet(down.HitPos) then return down.HitPos end
	end
end

function Inf.SpotAt(x, y, z, now)
	local key = (floor(x / CELL) + 1024) * 2048 * 64 + (floor(y / CELL) + 1024) * 64 + floor(z / 256) % 64
	local spot = Spots[key]
	if spot ~= nil and now < spot.Until then return spot or nil end
	local second = floor(now)
	if second ~= Window then Window, Used = second, 0 end
	if Used >= PER_SECOND then return spot or nil end
	Used = Used + 1
	if Count >= KEEP then Inf.ForgetGround() end
	if spot == nil then Count = Count + 1 end
	local down = Line(Vector(x, y, z + 80), Vector(x, y, z - 260))
	local ground = down.Hit and not down.StartSolid and down.HitNormal.z > 0.7 and down.HitPos * 1
	local wet = ground and Inf.Wet(ground)
	if not ground or wet then Spots[key] = { Until = now + STALE, Bad = true } return nil end
	spot = { Pos = ground, Cover = {}, Reach = {}, Until = now + STALE }
	for i = 1, 8 do
		local low = Line(ground + Vector(0, 0, LOW), ground + Vector(0, 0, LOW) + DIRS[i] * NEAR_WALL).Hit
		local sight = Line(ground + Vector(0, 0, EYE), ground + Vector(0, 0, EYE) + DIRS[i] * FAR)
		spot.Reach[i] = sight.Hit and sight.Fraction * FAR or FAR
		spot.Cover[i] = low and spot.Reach[i] > NEAR_WALL * 3 or false -- something to crouch behind and see over
	end
	local brush = TW.Brush
	if brush and not brush.Loaded then brush.Load() end
	spot.Brush = brush and brush.Count > 0 and min(2, brush.Thickness(ground + Vector(0, 0, EYE), ground + Vector(0, 0, 40), 1) / 1.5) or 0
	Spots[key] = spot
	return spot
end

--- What a soldier's gun asks of the ground.
function Inf.PostRole(weapon)
	if weapon == "weapon_crossbow" or weapon == "weapon_357" then return "marksman" end
	if weapon == "weapon_ar2" then return "gunner" end
	if weapon == "weapon_shotgun" or weapon == "weapon_pistol" then return "close" end
	return "rifle"
end
-- The distances each role wants its enemy at.
local BAND = { marksman = { 1100, 3000 }, gunner = { 700, 2200 }, rifle = { 450, 1400 }, close = { 0, 500 } }
Inf.PostBand = BAND

--- How good a spot is for Role with the enemy toward heading Dir, seen from the squad's ground at Anchor.
function Inf.PostScore(role, spot, dir, anchor)
	local left, right = dir % 8 + 1, (dir + 6) % 8 + 1
	local reach = max(spot.Reach[dir], spot.Reach[left] * 0.7, spot.Reach[right] * 0.7) / FAR
	local cover = spot.Cover[dir] and 1 or (spot.Cover[left] or spot.Cover[right]) and 0.6 or 0
	local brush = spot.Brush or 0
	local off = spot.Pos - anchor
	local high = math.Clamp(off.z / 150, -1, 1)
	local side = math.abs(off.x * DIRS[left % 8 + 1].x + off.y * DIRS[left % 8 + 1].y) / 600 -- how far out to a flank
	local far = off:Length2D() / 1200
	if role == "marksman" then return reach * 3 + high * 2 + cover + brush * 0.5 - far * 0.3 end
	if role == "gunner" then return reach * 1.8 + cover * 1.5 + side + high * 0.5 - far * 0.5 end
	if role == "close" then return brush * 1.5 + cover + (1 - reach) * 1.2 - far end
	return cover * 2 + brush * 0.6 + reach * 0.8 - far
end

local function Skill(squad)
	return min(3, (squad.Vet or 0) + (IsValid(squad.Officer) and 1 or 0))
end
Inf.PostSkill = Skill

local function Send(man, pos, run)
	pos = Inf.Dry(pos, man:GetPos())
	if not pos then return end
	man.TW_Goal = pos
	man:SetLastPosition(pos)
	man:SetSchedule(run and SCHED_FORCED_GO_RUN or SCHED_FORCED_GO)
end

local function Postable(man)
	return IsValid(man) and not (man.Arch or man.TW_AT or man.TW_Ride or man.TW_Board or man.TW_Scale) and man.WeaponClass ~= "tw_hmg"
end

local function Taken(taken, pos)
	for i = 1, #taken do if taken[i]:DistToSqr(pos) < APART * APART then return true end end
	return false
end

-- The spots around At, learned as the budget allows.
local function Around(at, now, reach)
	local out = {}
	local first = Inf.SpotAt(at.x, at.y, at.z, now)
	if first and not first.Bad then out[1] = first end
	for r = 1, reach do
		for s = 1, SPOKES do
			local a = (s - 1 + (r % 2) * 0.5) * math.pi * 2 / SPOKES
			local spot = Inf.SpotAt(at.x + math.cos(a) * RINGS[r], at.y + math.sin(a) * RINGS[r], at.z, now)
			if spot and not spot.Bad then out[#out + 1] = spot end
		end
	end
	return out
end

-- Where the enemy comes from: the nearest hostile base, else ahead of the way the squad came.
local function Front(squad, at)
	local best, near
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		if TW.BasesHostile(squad.Base, base) then
			local d = base:GetPos():DistToSqr(at)
			if not near or d < near then best, near = base:GetPos(), d end
		end
	end
	return best or at + Vector(1000, 0, 0)
end

-- The best few spots for a role, then one of them: the greener the squad, the wider the pick.
local function Pick(spots, role, dir, anchor, skill, taken, accept)
	local best, scores = {}, {}
	local width = 4 - skill
	for i = 1, #spots do
		local spot = spots[i]
		if not Taken(taken, spot.Pos) then
			local score = Inf.PostScore(role, spot, dir, anchor)
			local at = #best + 1
			while at > 1 and scores[at - 1] < score do at = at - 1 end
			if at <= FIGHT_LOOKS then
				table.insert(best, at, spot)
				table.insert(scores, at, score)
				best[FIGHT_LOOKS + 1], scores[FIGHT_LOOKS + 1] = nil, nil
			end
		end
	end
	if accept then
		for i = 1, #best do if accept(best[i]) then return best[i], scores[i] end end
		return nil
	end
	local n = min(width, #best)
	if n == 0 then return nil end
	local i = random(1, n)
	return best[i], scores[i]
end

-- A march that goes nowhere (STALL_FOR s within MADE u) is given up for DUG_FOR s: the squad takes position where it is.
local MADE, STALL_FOR, DUG_FOR = 150, 20, 60
local function Stalled(squad, order, now)
	local dug = squad.Dug
	if dug and dug.Type == order.Type and now < dug.Until then return dug.Pos end
	local at = squad.Made
	if not at or at.Type ~= order.Type or now - at.Seen > 3 or at.Pos:DistToSqr(squad.Pos) > MADE * MADE then
		squad.Made = { Pos = squad.Pos * 1, Type = order.Type, Since = now, Seen = now }
		return nil
	end
	at.Seen = now
	if now - at.Since < STALL_FOR then return nil end
	squad.Made, squad.Dug = nil, { Pos = squad.Pos * 1, Type = order.Type, Until = now + DUG_FOR }
	return squad.Dug.Pos
end

--- A squad holding ground (arrived at its order, no contact): every man to a spot for his gun, facing the front, shifting
--- when his hold runs out. False while nothing is learned yet or the order is not one that holds.
function Inf.HoldGround(squad, members, goal, now, standing, clear)
	local order = standing or squad.Order
	if squad.Swarm or squad.Captive or squad.EscortPly or not order then return false end
	-- Fired on: whatever it was doing, it takes cover where it is, facing the shooter.
	local alarm = squad.Alarm and now < squad.Alarm.Until and squad.Alarm
	if not standing then
		if squad.Escort then return false end
		if alarm then
			goal = squad.Pos
		elseif BUSY[order.Type] then
			return false
		elseif Inf.Walkable and not Inf.Walkable(squad.Pos, goal) then
			goal = squad.Pos -- no way there: he takes up position where he is, not in a crowd under open sky
		elseif squad.Pos:DistToSqr(goal) > HOLD_AT * HOLD_AT then
			goal = Stalled(squad, order, now)
			if not goal then return false end
		end
	end
	local spots = Around(goal, now, 4)
	if #spots < #members then return false end
	squad.TW_HoldNow, squad.TW_HoldOrder = now, order -- holding: sv_garrison.lua may send some up or in
	-- Another squad's spots are left to it, while there are enough without them.
	local free = {}
	for i = 1, #spots do
		local spot = spots[i]
		if spot.By == squad or now >= (spot.Held or 0) then free[#free + 1] = spot end
	end
	if #free >= #members then spots = free end
	local front = alarm and alarm.At or Front(squad, goal)
	local dir = Heading(front.x - goal.x, front.y - goal.y)
	local skill, taken = Skill(squad), {}
	if clear then -- not inside what they guard
		for i = #spots, 1, -1 do if spots[i].Pos:DistToSqr(goal) < clear * clear then table.remove(spots, i) end end
	end
	for _, man in ipairs(members) do
		local post = IsValid(man) and man.TW_Post
		if post and now < post.Until then taken[#taken + 1] = post.Pos end
	end
	for index, man in ipairs(members) do
		if Postable(man) then
			local post = man.TW_Post
			-- a man up in his place of the map (sv_garrison.lua) stays there through an alarm
			if not (post and now < post.Until and post.Order == order and (post.Perch or post.Alarm == (alarm or nil))) then
				local role = Inf.PostRole(man.WeaponClass)
				local arc = (role == "marksman" or role == "gunner") and 0 or SECTORS[(index - 1) % #SECTORS + 1]
				if #members >= 4 and index == #members then arc = REAR end
				local watch = (dir - 1 + arc) % 8 + 1
				local spot = Pick(spots, role, watch, goal, skill, taken)
				if spot then
					post = { Pos = spot.Pos, Order = order, Alarm = alarm or nil, Until = now + HOLD_BASE + skill * HOLD_SKILL + random(0, 6),
						Covered = spot.Cover[watch] or false, Dir = watch, Look = Inf.AimLine(spot, watch) }
					post.Low = not post.Covered and index % 3 ~= 0 -- nothing to hide behind: two in three take a knee
					spot.By, spot.Held = squad, post.Until
					man.TW_Post = post
					taken[#taken + 1] = spot.Pos
				end
			end
			if post and man:GetPos():DistToSqr(post.Pos) > 50 * 50 and not (man.TW_Goal and man.TW_Goal:DistToSqr(post.Pos) < 1) then
				Send(man, post.Pos, man:GetPos():DistToSqr(post.Pos) > 500 * 500)
			elseif post and man:GetPos():DistToSqr(post.Pos) > 50 * 50 and man.StopsShort then
				Send(man, post.Pos, false)
			end
		elseif IsValid(man) and man.TW_AT and not man.TW_Board and man:GetPos():DistToSqr(goal) > 300 * 300 then
			Send(man, goal, false)
		end
	end
	return true
end

--- A squad with no job yet holds the ground it stands on, and fights from it.
function Inf.StandGround(squad, members, now)
	local sum, n = Vector(), 0
	for _, man in ipairs(members) do if IsValid(man) then sum:Add(man:GetPos()) n = n + 1 end end
	if n == 0 then return end
	squad.Pos = sum / n
	local stand = squad.Standing
	if not stand or stand.Pos:DistToSqr(squad.Pos) > HOLD_AT * HOLD_AT then
		stand = { Type = "stand", Pos = squad.Pos * 1 }
		squad.Standing = stand
	end
	for _, man in ipairs(members) do
		if IsValid(man) and IsValid(man:GetEnemy()) then return Inf.Positions(squad, members, now) end
	end
	Inf.HoldGround(squad, members, stand.Pos, now, stand)
end

--- A squad beside a parked vehicle covers it from spots around, not from a huddle behind it.
function Inf.Guard(squad, members, unit, now)
	local stand = squad.Standing
	if not stand or stand.Pos:DistToSqr(unit.Pos) > 200 * 200 then
		stand = { Type = "guard", Pos = unit.Pos * 1 }
		squad.Standing = stand
	end
	return Inf.HoldGround(squad, members, stand.Pos, now, stand, (unit.Footprint or 150) + 40)
end

function Inf.AimLine(spot, watch)
	local best = watch
	for _, i in ipairs({ watch % 8 + 1, (watch + 6) % 8 + 1 }) do if spot.Reach[i] > spot.Reach[best] * 1.3 then best = i end end
	return spot.Pos + DIRS[best] * min(spot.Reach[best], 1500) + Vector(0, 0, EYE)
end

local function Sees(spot, at)
	return not Line(spot.Pos + Vector(0, 0, EYE), at).Hit and true or false
end

--- In contact: a man with a poor spot moves to a better one near him that sees his enemy at his gun's distance. Moved
--- men are marked so the squad's close-in leaves them be (TW_ScootUntil).
function Inf.Positions(squad, members, now)
	if squad.Swarm or squad.Captive then return end
	local skill, taken = Skill(squad), {}
	for _, man in ipairs(members) do
		local enemy = Postable(man) and now >= (man.TW_ScootUntil or 0) and not (man.TW_Post and man.TW_Post.Perch) and man:GetEnemy()
		if IsValid(enemy) and now >= (man.TW_RepostAt or 0) then
			man.TW_RepostAt = now + FIGHT_HOLD + skill * 2 + random() * 2
			local pos, at = man:GetPos(), enemy:WorldSpaceCenter()
			local role = Inf.PostRole(man.WeaponClass)
			local band = BAND[role]
			local dist = pos:Distance(at)
			local post = man.TW_Post
			local dir = Heading(at.x - pos.x, at.y - pos.y)
			local good = post and post.Covered and post.Dir == dir and pos:DistToSqr(post.Pos) < 60 * 60 and dist >= band[1] and dist <= band[2]
			if not good and role ~= "close" then -- close guns go in with the squad (CloseIn)
				local spot = Pick(Around(pos, now, 3), role, dir, pos, skill, taken, function(s)
					local d = s.Pos:Distance(at)
					return d >= band[1] * 0.8 and d <= band[2] and (s.Cover[dir] or s.Brush > 0 or s.Pos.z > at.z + 80) and Sees(s, at)
				end)
				if spot then
					man.TW_Post = { Pos = spot.Pos, Until = now + HOLD_BASE, Covered = spot.Cover[dir] or false, Dir = dir, Look = at }
					taken[#taken + 1] = spot.Pos
					man.TW_ScootUntil = now + FIGHT_HOLD + skill
					if pos:DistToSqr(spot.Pos) > 50 * 50 then Send(man, spot.Pos, true) end
				end
			elseif good then
				man.TW_ScootUntil = now + FIGHT_HOLD
			end
		end
	end
end

--- A shot at one of a squad's men turns the whole squad toward where it came from, seen or not.
function Inf.Alarm(squad, from, now)
	local alarm = squad.Alarm
	if alarm and now < alarm.Until and alarm.At:DistToSqr(from) < 600 * 600 then alarm.Until = now + ALARM return end
	squad.Alarm = { At = from * 1, Until = now + ALARM }
end

hook.Add("EntityTakeDamage", "TW_PostAlarm", function(ent, dmg)
	local squad, by = ent.TW_Squad, dmg:GetAttacker()
	if not (squad and IsValid(by)) then return end
	local theirs = by.TW_Squad and by.TW_Squad.Base or by.TW_Unit and by.TW_Unit.Base
	if theirs and TW.BasesHostile(squad.Base, theirs) then Inf.Alarm(squad, by:GetPos(), CurTime()) end
end)
