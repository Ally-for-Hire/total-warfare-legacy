-- The battle cam is a director flying a drone. This file is its editorial rules, with no engine calls so they run
-- headless: which story to show next and how long to stay on it. sv_battlecam.lua
-- finds the stories; cl_battlecam.lua films them.
TW = TW or {}
TW.Cam = TW.Cam or {}
local Cam = TW.Cam

Cam.NET_WATCH, Cam.NET_LIST = "TW_CamWatch", "TW_CamList"
Cam.KIND = { Duel = 1, Fire = 2, Fight = 3, Wreck = 4, Officer = 5, Fall = 6, Command = 7, Assault = 8, Taken = 9, Move = 10, Base = 11, Air = 12 }
local K = Cam.KIND

-- Seconds a story is held before the director looks elsewhere.
Cam.LEN = { [K.Duel] = 13, [K.Fire] = 9, [K.Fight] = 11, [K.Wreck] = 7, [K.Officer] = 9, [K.Fall] = 7, [K.Command] = 9,
	[K.Assault] = 8, [K.Taken] = 8, [K.Move] = 8, [K.Base] = 7, [K.Air] = 9 }
Cam.BREAKING = { [K.Wreck] = true } -- news that may cut into a shot
Cam.PEOPLE = { [K.Officer] = true, [K.Fall] = true, [K.Command] = true } -- never filmed: the show is the battle's, not a man's
Cam.MIN_SHOT, Cam.SETTLE, Cam.MAX_SHOT, Cam.FRESH = 3.5, 6, 22, 60
Cam.STILL = 8 -- the score of a story with nothing moving or firing by it (sv_battlecam_action.lua)

--- What a story is worth now: its score, less when it was on screen lately or is the same kind as the last shot.
function Cam.Worth(story, history, now)
	local worth = story.Score
	local seen = history.Seen[story.Id]
	if seen and Cam.BREAKING[story.Kind] then worth = worth * 0.1 -- told once
	elseif seen and now - seen < Cam.FRESH then worth = worth * (0.2 + 0.8 * (now - seen) / Cam.FRESH) end
	if story.Kind == history.LastKind and story.Score < 60 then worth = worth * 0.65 end
	return worth
end

--- The story to cut to now, or nil to hold the shot. current is the story on screen (nil: none), age its seconds.
function Cam.Decide(stories, current, age, history, now)
	local live, best, bestWorth, news
	for _, story in ipairs(stories) do
		if current and story.Id == current.Id then
			live = story
		else
			local worth = Cam.Worth(story, history, now)
			if not best or worth > bestWorth then best, bestWorth = story, worth end
			if Cam.BREAKING[story.Kind] and not history.Seen[story.Id] and (not news or story.Score > news.Score) then news = story end
		end
	end
	if not current then return best end
	if age < Cam.MIN_SHOT then return nil end
	if news and news.Score > current.Score then return news end
	if best and live and live.Score <= Cam.STILL and best.Score > Cam.STILL then return best end -- always something moving
	if best and best.Score >= 45 and (not live or live.Score < 40) then return best end -- never a dull frame while there is fighting
	if age < Cam.SETTLE then return nil end
	-- The story is over (its moment lingered), has had its time, or something far bigger is happening.
	local length = Cam.LEN[current.Kind] or 9
	if live and live.Score >= 75 and not Cam.BREAKING[live.Kind] then length = length + 5 end
	if not live or age >= math.min(length, Cam.MAX_SHOT) then return best or live end
	if best and bestWorth > live.Score * 2 then return best end
	return nil
end

local min, max, sqrt = math.min, math.max, math.sqrt

-- Storylines. A drama follows one developing fight through its turns instead of jumping to the loudest second: action
-- close together is one storyline, with a middle, a running toll and a direction (growing or dying down).
Cam.JOIN, Cam.LINGER, Cam.HOLD, Cam.LONG, Cam.FORGET, Cam.MAX_ARCS = 2200, 4, 15, 90, 14, 8
-- The kinds that are action, ranked by whose title best names the whole storyline.
local TELLS = { [K.Assault] = 3, [K.Duel] = 2, [K.Fight] = 2, [K.Fire] = 1, [K.Wreck] = 1, [K.Taken] = 1 }
local function Action(story) return TELLS[story.Kind] ~= nil end

-- Still going on, not just a thing that happened: only these make a storyline worth moving to.
local ONGOING = { [K.Assault] = true, [K.Duel] = true, [K.Fight] = true, [K.Fire] = true }

local function Far2(arc, pos) local dx, dy = arc.X - pos.x, arc.Y - pos.y return dx * dx + dy * dy end

local function ArcFor(arcs, story)
	for _, arc in ipairs(arcs) do -- a story stays with its storyline while it has not run far from it
		if arc.Ids[story.Id] and Far2(arc, story.Pos) < Cam.JOIN * Cam.JOIN * 2.25 then return arc end
	end
	local near, best = nil, Cam.JOIN * Cam.JOIN
	for _, arc in ipairs(arcs) do
		local d = Far2(arc, story.Pos)
		if d < best then near, best = arc, d end
	end
	return near
end

local function Join(arc, story)
	if not arc.Ids[story.Id] and story.Kind == K.Wreck then arc.Losses = arc.Losses + 1 end
	arc.Ids[story.Id] = true
	arc.Stories[#arc.Stories + 1] = story
end

-- The middle, spread and heat of a storyline from what is happening in it now.
local function Measure(arc, now)
	local sum, x, y, z, top = 0, 0, 0, 0, 0
	arc.Ongoing = false
	local named = false -- the story it is named for is still going on
	for _, story in ipairs(arc.Live) do named = named or story.Id == arc.By end
	for _, story in ipairs(arc.Live) do
		local w, p = story.Score, story.Pos
		sum, x, y, z, top = sum + w, x + p.x * w, y + p.y * w, z + p.z * w, max(top, w)
		arc.Ongoing = arc.Ongoing or ONGOING[story.Kind] == true and story.Score > Cam.STILL
		local rank = TELLS[story.Kind] or 0
		if rank > arc.Rank or story.Id == arc.By or (rank == arc.Rank and not named) then
			arc.Rank, arc.Name, arc.By, named = rank, story.Title, story.Id, true
		end
	end
	if sum > 0 then
		arc.X, arc.Y, arc.Z = arc.X + (x / sum - arc.X) * 0.5, arc.Y + (y / sum - arc.Y) * 0.5, arc.Z + (z / sum - arc.Z) * 0.5
		local spread = 0
		for _, story in ipairs(arc.Live) do spread = max(spread, Far2(arc, story.Pos)) end
		arc.Spread, arc.At = min(sqrt(spread), 1200), now
	end
	local heat = sum > 0 and top + (sum - top) * 0.25 or 0
	arc.Slow = arc.Slow + (heat - arc.Slow) * min((now - arc.Woven) / 10, 1)
	arc.Heat, arc.Woven = heat, now
end

--- Sorts the stories on the wire into drama.Arcs, keeping each storyline from one look to the next.
function Cam.Weave(drama, stories, now)
	local arcs = drama.Arcs
	for _, arc in ipairs(arcs) do arc.Stories, arc.Live = {}, {} end
	for _, story in ipairs(stories) do
		if Action(story) then
			local arc = ArcFor(arcs, story)
			if not arc and #arcs < Cam.MAX_ARCS then
				local p = story.Pos
				arc = { X = p.x, Y = p.y, Z = p.z, Since = now, At = now, Woven = now, Heat = 0, Slow = 0, Spread = 0,
					Rank = 0, Losses = 0, Ids = {}, Stories = {}, Live = {} }
				arcs[#arcs + 1] = arc
			end
			if arc then
				Join(arc, story)
				arc.Live[#arc.Live + 1] = story
			end
		end
	end
	for _, story in ipairs(stories) do -- the quiet pictures near a fight are part of it: the march that joins it
		local arc = not Action(story) and ArcFor(arcs, story)
		if arc then Join(arc, story) end
	end
	for i = #arcs, 1, -1 do
		Measure(arcs[i], now)
		if now - arcs[i].At > Cam.FORGET then table.remove(arcs, i) end
	end
end

--- How much a storyline is worth following: its heat, more while it grows and the more it has cost.
function Cam.Interest(arc)
	if not arc.Ongoing then return 0 end
	return arc.Heat + (arc.Heat > arc.Slow + 8 and 20 or 0) + min(arc.Losses * 5, 20)
end

--- Keeps drama.Main: loyal to the fight it is on while it lasts, unless another is clearly the better drama.
function Cam.Follow(drama, now)
	local main, best, worth, found = drama.Main, nil, 0, false
	for _, arc in ipairs(drama.Arcs) do
		if arc == main then
			found = true
		else
			local interest = Cam.Interest(arc)
			if interest > worth then best, worth = arc, interest end
		end
	end
	local switch = not found
	if found and best then
		local quiet, held, mine = now - main.At, now - drama.Chosen, Cam.Interest(main)
		switch = quiet >= Cam.LINGER or (mine == 0 and worth >= 45) -- never wait out a lull while there is fighting
			or (mine > 0 and (held >= Cam.HOLD and worth > mine * (held > Cam.LONG and 1.1 or 1.3) + 10
				or held >= Cam.MIN_SHOT and worth > mine * 2 + 30))
	end
	if switch then drama.Main, drama.Chosen, drama.Opening = best, now, best ~= nil end
end

--- The drama's next shot: the story to cut to, or nil to hold. Shots come from the storyline being followed; anything
--- else gets in only when it is far more interesting than what that storyline has now.
function Cam.Next(drama, all, current, age, history, now)
	local stories = {}
	for _, story in ipairs(all) do
		if not Cam.PEOPLE[story.Kind] then
			stories[#stories + 1] = story
		elseif story.Kind ~= K.Officer and not history.Seen[story.Id] then -- a commander's news: a headline, once
			history.Seen[story.Id], drama.Flash, drama.FlashAt = now, story.Title, now
		end
	end
	Cam.Weave(drama, stories, now)
	Cam.Follow(drama, now)
	local arc = drama.Main
	if not arc then return Cam.Decide(stories, current, age, history, now) end
	if drama.Opening then
		if current and age < Cam.MIN_SHOT then return nil end
		drama.Opening = false
		local best, worth
		for _, story in ipairs(arc.Live) do
			local w = Cam.Worth(story, history, now)
			if not best or w > worth then best, worth = story, w end
		end
		if best then return best end
	end
	local lead, pool, mine = 0, {}, {}
	for _, story in ipairs(arc.Live) do lead = max(lead, story.Score) end
	for _, story in ipairs(arc.Stories) do pool[#pool + 1], mine[story.Id] = story, true end
	for _, story in ipairs(stories) do
		local onScreen = current and story.Id == current.Id
		-- A storyline with nothing going on gives the whole war a turn.
		if not mine[story.Id] and (lead < 20 or onScreen or story.Score >= lead + 25) then pool[#pool + 1] = story end
	end
	return Cam.Decide(pool, current, age, history, now)
end

--- Where to aim: the subject pulled toward the middle of the action (a duel: between the two), and how far it spreads.
function Cam.Focus(x, y, z, arc, ox, oy, oz)
	if ox then
		local dx, dy = (ox - x) * 0.5, (oy - y) * 0.5
		local half = sqrt(dx * dx + dy * dy)
		local k = half > 600 and 600 / half or 1
		return x + dx * k, y + dy * k, max(z, (z + oz) * 0.5), min(half, 1200)
	end
	if arc then
		local dx, dy = arc.X - x, arc.Y - y
		local d = sqrt(dx * dx + dy * dy)
		if d < Cam.JOIN then
			local pull = min(d * 0.5, 450) / max(d, 1)
			return x + dx * pull, y + dy * pull, z, max(d * (1 - pull), arc.Spread * 0.7)
		end
	end
	return x, y, z, 0
end

--- How far to open the lens (a gain on the picture) for a picture this bright on average (0 to 1), its brightest
--- tenth at high: 1 in daylight. A pale sky over dark ground is not burnt out to lift the ground.
Cam.LIT, Cam.OPEN, Cam.WHITE = 0.18, 3, 0.6 -- a middle grey needs no help; the most gain, so night stays night; the highlights' limit
function Cam.Exposure(bright, high)
	return max(min(Cam.LIT / max(bright, 0.001), Cam.WHITE / max(high, 0.001), Cam.OPEN), 1)
end

local sin = math.sin

--- A drone filmed by hand: degrees of pitch and yaw to add at time t.
function Cam.Sway(t)
	return sin(t * 0.83) * 0.22 + sin(t * 2.31) * 0.09, sin(t * 0.57 + 1.3) * 0.3 + sin(t * 1.87) * 0.08
end
