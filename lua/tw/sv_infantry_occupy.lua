-- What a holding squad does with its time. A squad that has reached its ground and is not fighting picks a job by what
-- it lacks: look through the ground around it (sweep), take a better spot for a man (improve), or walk a little way
-- toward where the enemy would come from and look (scout). One or two men go, never more than half; the squad's own
-- hold (Inf.HoldGround) walks them there and back, because the errand is only a post with a longer life (Keep). They
-- call what they find in the voice their model has. Shot at, every errand ends at once. Runs from Inf.IdleLife (1 Hz).
if not SERVER then return end

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
local O = {}
Inf.Occupy = O
local IsValid, Vector, ipairs, math = IsValid, Vector, ipairs, math

O.CALM = 25 -- s a squad has held quietly before it sends anyone off
O.EVERY = 8 -- s between one errand and the next
local CELL, STALE = 150, 300 -- ground is known per cell, and forgotten after STALE s
local RING, REACH, SCOUT = 320, 70, 650
local NEAR_PLACE, GATHER = 700, 500 -- GATHER: how close to the squad a man must be to be sent, or to count toward it

--- The needs, each 0..1: ground near it unseen, men on poor posts, time since anyone looked toward the enemy.
function O.Needs(unknown, poor, since)
	return { sweep = unknown, improve = poor * 0.6, scout = math.min(1, since / 90) }
end

--- The job a draw r (0..1) lands on: shares follow the needs; when they add to less than 1 the rest is rest.
function O.Pick(needs, r)
	local total = needs.sweep + needs.improve + needs.scout
	if total <= 0 then return nil end
	if total > 1 then r = r * total end
	for _, name in ipairs({ "sweep", "improve", "scout" }) do
		r = r - needs[name]
		if r < 0 then return name end
	end
	return nil
end

-- Voices by what the man wears: Combine and police have their own radio, everyone else speaks as a citizen. A line is a wave
-- under Dir, or a few to draw from. follow, hold, sent, up: what he answers the player who leads him (sv_escort.lua).
O.VOICE = {
	combine = { Dir = "npc/combine_soldier/vo/", clear = "reportingclear", ok = "stayalert", contact = "contact", go = "movein",
		fire = "contact", pinned = "coverme", recover = "stayalert", flank = "movein",
		follow = { "affirmative", "copythat" }, hold = "stayalert", sent = { "movein", "sweepingin" }, up = "affirmative2", win = { "contained", "cleaned" } },
	police = { Dir = "npc/metropolice/vo/", clear = "nocontact", ok = "allunitsmovein", contact = "contactwithpriority2", go = "takecover",
		fire = "takecover", pinned = "getdown", recover = "nocontact", flank = "allunitsmovein",
		follow = { "rodgerthat", "affirmative" }, hold = "holdthisposition", sent = "responding2", up = "affirmative2",
		win = { "protectioncomplete", "control100percent" } },
	male = { Dir = "vo/npc/male01/", clear = "ok01", ok = "ok02", contact = { "headsup01", "incoming02", "heretheycome01" }, go = "letsgo01",
		fire = "headsup02", pinned = "help01", recover = "ok01", flank = "letsgo02",
		follow = { "leadtheway01", "leadtheway02" }, hold = { "holddownspot01", "imstickinghere01" }, sent = { "squad_approach03", "letsgo01" },
		up = { "okimready01", "okimready03" }, win = { "yeah02", "finally" } },
}
O.VOICE.female = setmetatable({ Dir = "vo/npc/female01/" }, { __index = O.VOICE.male }) -- she has every line he has

-- Whose voice a model has, the first word its path holds; the rest speak like the citizens' men.
local SPEAKS = { { "combine", "combine" }, { "police", "police" }, { "female", "female" }, { "alyx", "female" }, { "mossman", "female" }, { "chell", "female" } }

--- Man says his line for What. A creature makes its own noise.
function O.Say(man, what)
	local own = man.Arch and man.Arch.Sound
	if own then if own.idle then TW.Emit(man, own.idle, 70) end return end
	local model = string.lower(man.GetModel and man:GetModel() or "")
	local set = O.VOICE.male
	for _, row in ipairs(SPEAKS) do if model:find(row[1], 1, true) then set = O.VOICE[row[2]] break end end
	local line = set[what]
	if istable(line) then line = line[math.random(#line)] end
	if man.EmitSound then man:EmitSound(set.Dir .. line .. ".wav", 70) end
end

local function Key(x, y) return math.floor(x / CELL) .. "," .. math.floor(y / CELL) end
local function Known(occ, x, y, now) local t = occ.Known[Key(x, y)] return t ~= nil and now - t < STALE end

local function Mark(occ, pos, now)
	for dx = -1, 1 do for dy = -1, 1 do occ.Known[Key(pos.x + dx * CELL, pos.y + dy * CELL)] = now end end
end

local function Errand(man) return man.TW_Post and man.TW_Post.Keep end

local function Go(man, pos)
	if not (man.SetLastPosition and man.SetSchedule) then return end
	if Inf.Dry then pos = Inf.Dry(pos, man:GetPos()) end
	if not pos then return end
	man.TW_Goal = pos
	man:SetLastPosition(pos)
	man:SetSchedule(SCHED_FORCED_GO)
end

local function Free(man, squad)
	return IsValid(man) and man ~= squad.Officer and not Errand(man) and not (man.TW_Post and man.TW_Post.Perch)
		and not (man.Arch or man.TW_AT or man.TW_Ride or man.TW_Board or man.TW_Scale or man.TW_Down) and man.WeaponClass ~= "tw_hmg"
		and man:GetPos():DistToSqr(squad.Pos) < GATHER * GATHER
end

local function Calm(squad, now)
	if squad.Swarm or squad.Captive or squad.EscortPly or squad.Escort or squad.Riding then return false end
	if squad.Alarm and now < squad.Alarm.Until then return false end
	if not squad.TW_HoldNow or now - squad.TW_HoldNow > 3 then return false end
	local n = 0
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then
			if IsValid(man:GetEnemy()) then return false end
			if man:GetPos():DistToSqr(squad.Pos) < GATHER * GATHER then n = n + 1 end -- stragglers still walking in do not count
		end
	end
	return n >= 3
end

-- The nearest enemy base's direction from here, the way a fight would come.
local function Toward(squad)
	local base = TW.NearestEnemyBase(squad.Base, squad.Pos)
	return base and base:GetPos()
end

local function Cands(squad, occ, now)
	local out, at = {}, squad.Pos
	for s = 0, 7 do
		local a = s * math.pi / 4 + occ.Turn
		local spot = Inf.SpotAt and Inf.SpotAt(at.x + math.cos(a) * RING, at.y + math.sin(a) * RING, at.z, now)
		if spot and not spot.Bad then out[#out + 1] = spot end
	end
	return out
end

local function Fresh(occ, pos, now)
	local sent = occ.Sent[Key(pos.x, pos.y)]
	return not (sent and now - sent < 90)
end

local function Cover(spot)
	local n = 0
	for _, c in pairs(spot.Cover or {}) do if c then n = n + 1 end end
	return n
end

-- Where a job sends a man, or nil.
local function Target(squad, occ, job, now)
	local spots = Cands(squad, occ, now)
	if job == "sweep" then
		-- a roof or room nearby first (sv_garrison.lua), then the unseen ground around
		local places = TW.Garrison and TW.Garrison.Places
		if places then
			for _, place in ipairs(places) do
				local at = Vector(place.Pos.x, place.Pos.y, place.Ground or place.Pos.z)
				if at:DistToSqr(squad.Pos) < NEAR_PLACE * NEAR_PLACE and not Known(occ, at.x, at.y, now) and Fresh(occ, at, now) then return at end
			end
		end
		for _, spot in ipairs(spots) do
			if not Known(occ, spot.Pos.x, spot.Pos.y, now) and Fresh(occ, spot.Pos, now) then return spot.Pos end
		end
	elseif job == "improve" then
		local best, score = nil, -1
		for _, spot in ipairs(spots) do
			local s = Cover(spot) * 2 + math.min(spot.Brush or 0, 3) + (spot.Pos.z - squad.Pos.z) / 80
			if s > score and Fresh(occ, spot.Pos, now) then best, score = spot.Pos, s end
		end
		return best
	elseif job == "scout" then
		local enemy = Toward(squad)
		if not enemy then return nil end
		local away = enemy - squad.Pos
		local len = math.sqrt(away.x * away.x + away.y * away.y)
		if len < 1 then return nil end
		local x, y = squad.Pos.x + away.x / len * SCOUT, squad.Pos.y + away.y / len * SCOUT
		local spot = Inf.SpotAt and Inf.SpotAt(x, y, squad.Pos.z, now)
		return spot and not spot.Bad and Fresh(occ, spot.Pos, now) and spot.Pos or nil
	end
end

local function Dispatch(squad, occ, now)
	local valid, active, poor, unknown = 0, 0, 0, 0
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then
			valid = valid + 1
			if Errand(man) and now < man.TW_Post.Until then active = active + 1 end
			if not (man.TW_Post and man.TW_Post.Covered) then poor = poor + 1 end
		end
	end
	if active >= math.floor(valid / 2) then return end
	local cells = Cands(squad, occ, now)
	for _, spot in ipairs(cells) do if not Known(occ, spot.Pos.x, spot.Pos.y, now) then unknown = unknown + 1 end end
	local needs = O.Needs(#cells > 0 and unknown / #cells or 0, poor / valid, now - occ.Scouted)
	local job = O.Pick(needs, math.random())
	local target = job and Target(squad, occ, job, now)
	if not target then return end
	local best, near = TW.Least(squad.Members, function(man) return Free(man, squad) and man:GetPos():DistToSqr(target) end)
	if not best then return end
	occ.Sent[Key(target.x, target.y)] = now
	occ.Turn = occ.Turn + 0.7 -- the next ring is offset, so the same eight points are not always the ones that come up
	if job == "scout" then occ.Scouted = now end
	best.TW_Post = { Pos = target, Order = squad.TW_HoldOrder, Until = now + 14 + math.sqrt(near) / 100, Keep = job, Covered = false, Dir = 1,
		Look = target + (target - squad.Pos) * 0.5 }
	best.TW_Post.Low = false
	Go(best, target) -- told at once: the hold only re-sends a man whose goal differs from his post
	occ.Last = now
end

local function Arrive(squad, occ, now)
	for _, man in ipairs(squad.Members) do
		local post = IsValid(man) and Errand(man) and man.TW_Post
		-- a soldier whose goal was dropped (no way found, stopped short) is told again; after three tries it is no way there
		if post and not post.Arrived and man.TWGoalPos ~= nil and man.Goal == nil and man:GetPos():DistToSqr(post.Pos) >= REACH * REACH then
			post.Tries = (post.Tries or 0) + 1
			if post.Tries > 3 then man.TW_Post, post = nil, nil else Go(man, post.Pos) end
		end
		if post and not post.Arrived and man:GetPos():DistToSqr(post.Pos) < REACH * REACH then
			post.Arrived = now
			post.Until = now + 4 + math.random() * 4 -- a look around, then back
			Mark(occ, post.Pos, now)
			if now - occ.Talked > 6 then
				occ.Talked = now
				O.Say(man, "clear")
				for _, mate in ipairs(squad.Members) do
					if mate ~= man and IsValid(mate) then occ.Reply = { Man = mate, At = now + 1.5 } break end
				end
			end
		end
	end
	local r = occ.Reply
	if r then
		if now > r.At + 3 then occ.Reply = nil
		elseif now >= r.At then occ.Reply = nil if IsValid(r.Man) then O.Say(r.Man, "ok") end end
	end
end

local function Contact(squad, occ, now)
	for _, man in ipairs(squad.Members) do
		if IsValid(man) and Errand(man) and man.TW_Post.Keep ~= "flank" then man.TW_Post = nil end -- a flanker goes on (sv_infantry_heat.lua)
	end
	occ.Reply, occ.Since = nil, nil
	local last = occ.ContactAt
	occ.ContactAt = now
	if last and now - last < O.CALM then return end -- the same fight: every shooter starts an alarm of his own
	local from, near = squad.Alarm.At, nil
	local caller
	for _, man in ipairs(squad.Members) do
		if IsValid(man) then
			local d = from and man:GetPos():DistToSqr(from) or 0
			if not near or d < near then caller, near = man, d end
		end
	end
	if caller then O.Say(caller, "contact") end
end

--- One squad's pass (1 Hz).
function O.Think(squad, now)
	if squad.Swarm or squad.Captive or not squad.Pos then return end
	local occ = squad.TW_Occ
	if not occ then
		occ = { Known = {}, Sent = {}, Scouted = now, Talked = -99, Last = 0, Turn = math.random() * 6 }
		squad.TW_Occ = occ
	end
	for _, man in ipairs(squad.Members) do
		-- an errand that ran out is over whatever the squad is doing now, so he can be sent again
		if IsValid(man) and Errand(man) and now >= man.TW_Post.Until then man.TW_Post = nil end
	end
	if squad.Alarm and now < squad.Alarm.Until then return Contact(squad, occ, now) end
	if not Calm(squad, now) then
		occ.Since = nil
		return
	end
	occ.Since = occ.Since or now
	Arrive(squad, occ, now)
	if now - occ.Since >= O.CALM and now - occ.Last >= O.EVERY then Dispatch(squad, occ, now) end
end
