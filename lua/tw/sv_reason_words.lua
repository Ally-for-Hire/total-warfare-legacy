-- Why a man is where he is, in words. Pure: facts in, sentences out, so it runs headless. Every sentence is true of the
-- facts given: the squad's order, its side's purpose and what the atlas history records about the ground. Nothing is
-- invented here; with nothing recorded, less is said.
TW = TW or {}
TW.Reason = TW.Reason or {}
local W = TW.Reason

W.NEAR = 700 -- a squad this close to its goal is there, not on its way
local floor, max = math.floor, math.max

local function The(name)
	if TW.Atlas and TW.Atlas.The then return TW.Atlas.The(name) end
	return name
end
local function Sentence(s) return s:sub(1, 1):upper() .. s:sub(2) end

--- What the squad is doing. f: { Type, Rule, Goal (place name of the order), Here (place name underfoot), Near,
--- Wreck, Probe, Who (the player walked with or sought), Visit (sent to a newcomer, sv_arrive.lua), Known (to this side),
--- Armour (it walks beside a vehicle) }.
function W.Doing(f)
	local goal = f.Goal or TW.L("reason.that_ground", "that ground")
	local here = f.Here or f.Goal or TW.L("reason.this_ground", "this ground")
	local kind = f.Type
	if f.Visit then
		if f.Known then return TW.L("reason.seek", "Coming to find %s", f.Who or "you") end
		return TW.L("reason.visit", "Coming to see who walks %s", goal)
	end
	if kind == "escort_player" then return TW.L("reason.walk_with", "Walking with %s", f.Who or "you") end
	if kind == "retreat" then
		return f.Near and TW.L("reason.fell_back", "Back at %s", goal) or TW.L("reason.falling_back", "Falling back to %s", goal)
	end
	if f.Armour then return TW.L("reason.armour", "Walking the armour to %s", goal) end
	if kind == "capture" then
		return f.Near and TW.L("reason.taking", "Taking %s", goal) or TW.L("reason.marching", "Marching on %s", goal)
	end
	if kind == "hunt" then return TW.L("reason.hunting", "Closing on an enemy near %s", goal) end
	if kind == "sweep" then
		if f.Wreck then return TW.L("reason.wreck", "Going to the wreck at %s", goal) end
		if f.Rule == "search" then return TW.L("reason.searching", "Looking for the enemy near %s", goal) end
		if f.Rule == "watch" then return TW.L("reason.watching", "Going to keep watch at %s", goal) end
		if f.Rule == "cover" then return TW.L("reason.cover", "Going to lie low at %s", goal) end
		if f.Probe then return TW.L("reason.scouting", "Scouting %s", goal) end
		return TW.L("reason.sweeping", "Sweeping %s", goal)
	end
	if kind == "dig" then return TW.L("reason.digging", "Digging in at %s", goal) end
	if kind == "hold" then return TW.L("reason.holding", "Holding the line at %s", goal) end
	if kind == "stand" or kind == "guard" then return TW.L("reason.guarding", "Standing guard at %s", goal) end
	if kind == "ambush" then return TW.L("reason.ambush", "Lying in wait at %s", goal) end
	if kind == "garrison" then
		if not f.Goal then return TW.L("reason.garrison_building", "Going to man a building") end
		return f.Near and TW.L("reason.garrisoned", "Holding %s from inside", goal) or TW.L("reason.garrisoning", "Going to man %s", goal)
	end
	return TW.L("reason.watch", "Standing watch at %s", here)
end

local function Ago(years)
	if years <= 0 then return TW.L("reason.this_year", "this past year") end
	if years == 1 then return TW.L("reason.one_year", "a year ago") end
	return TW.L("reason.years", "%d years ago", years)
end

local function HouseIndex(history, side)
	for i, house in ipairs(history.Houses) do if house.Name == side then return i end end
end

-- The history keeps its dead as "Captain Marta Vasko, the Drowned. Fell at <place>." (sv_atlas_history.lua).
local function FallenAt(house, place)
	local tail = ". Fell at " .. place .. "."
	for i = #house.Fallen, 1, -1 do
		local line = house.Fallen[i]
		if line:sub(-#tail) == tail then return line:sub(1, -#tail - 1) end
	end
end

local RANK = { death = 5, lost = 4, thrown = 3, held = 2, won = 1, claim = 0 }

--- What this side remembers of a place: a sentence, or nil when nothing about it is recorded. history: A.History;
--- live: what this server's war has added (A.Live); place: its number; side: the faction's name; original: the name the
--- ground had before the war renamed it (the dead are filed under it).
function W.Past(history, live, place, side, original)
	if not (history and place) then return nil end
	local me = HouseIndex(history, side)
	for i = #(live or {}), 1, -1 do -- what this server's wars did outranks sixteen written years; kept between sessions, so never "today"
		local e = live[i]
		if e.P == place and e.H then
			local ours = me and e.H == me
			local them = history.Houses[e.H]
			if e.K == "battle" then
				if ours then return TW.L("reason.took_lately", "We took it not long ago.") end
				if them then return TW.L("reason.lost_lately", "%s took it not long ago.", Sentence(The(them.Name))) end
			elseif e.K == "repulse" and ours then
				return TW.L("reason.thrown_lately", "They threw us back from it not long ago.")
			end
		end
	end
	local best, kind
	if me then
		for _, e in ipairs(history.Events) do
			if e.P == place and (e.H == me or e.F == me) then
				local k
				if e.K == "death" then k = e.H == me and "death" or nil
				elseif e.K == "battle" then k = e.H == me and "won" or "lost"
				elseif e.K == "repulse" then k = e.H == me and "thrown" or "held"
				elseif e.K == "claim" then k = "claim" end
				if k and (not best or e.Y > best.Y or e.Y == best.Y and RANK[k] > RANK[kind]) then best, kind = e, k end
			end
		end
	end
	if best then
		local ago = Ago(max(0, floor(history.Years - best.Y)))
		local other = history.Houses[(best.H == me and best.F) or best.H]
		local them = other and The(other.Name) or TW.L("reason.the_enemy", "the enemy")
		if kind == "death" then
			local who = FallenAt(history.Houses[me], original or history.PlaceNames[place])
			if who and who:find(", ", 1, true) then who = who .. "," end -- "Marta Vasko, the Drowned, died there"
			if who then return TW.L("reason.died", "%s died there %s.", who, ago) end
			return TW.L("reason.one_died", "One of our officers died there %s.", ago)
		end
		if kind == "lost" then return TW.L("reason.lost", "%s took it from us %s.", Sentence(them), ago) end
		if kind == "thrown" then return TW.L("reason.thrown", "They threw us back from there %s.", ago) end
		if kind == "held" then return TW.L("reason.held", "We held it against %s %s.", them, ago) end
		if kind == "won" then return TW.L("reason.won", "We took it from %s %s.", them, ago) end
		return TW.L("reason.claimed", "We claimed it %s.", ago)
	end
	local holder = history.Present[place]
	local house = holder and holder ~= me and history.Houses[holder]
	if house then return TW.L("reason.theirs", "%s held it before this war.", Sentence(The(house.Name))) end
end

--- The reason when the ground remembers nothing: what the side was sent here to do (sv_rules.lua R.Purpose).
function W.Purpose(purpose)
	if purpose == "hold" then return TW.L("reason.sent_hold", "Orders are to hold what we have.") end
	if purpose == "raid" then return TW.L("reason.sent_raid", "They have what we need.") end
end

--- What a leader says to a player he meets. f: { Nick, Hostile, Kills (of his side, by this player, this war),
--- Grudge (the officer's heat against this player), Met (he has greeted them before), Doing, Visit (the ground's name,
--- when he was sent to find the player), Known (the side's record of him, sv_acquaint.lua) }.
function W.Greet(f)
	local nick = f.Nick
	if f.Visit then
		local known = f.Known
		if known and known.Killed > 0 then
			local where = known.Place ~= "" and known.Place or TW.L("reason.that_ground", "that ground")
			if known.Killed == 1 then return TW.L("reason.known_one", "%s. One of ours did not get up at %s. You may not remember it. We do.", nick, where) end
			return TW.L("reason.known_many", "%s. %d of ours did not get up at %s. You may not remember it. We do.", nick, known.Killed, where)
		end
		if known and known.Met > 0 and known.Place ~= "" then return TW.L("reason.known_met", "%s. We have met, at %s. You do not remember, do you?", nick, known.Place) end
		if f.Hostile then return TW.L("reason.stranger", "%s. Word was a stranger walked %s. This is our ground. You will not be told twice.", nick, f.Visit) end
		return TW.L("reason.stranger_let_be", "%s. Word was a stranger walked %s. Stay out of our way and we will stay out of yours.", nick, f.Visit)
	end
	if f.Hostile then
		if (f.Kills or 0) == 1 then return TW.L("reason.greet_one", "%s. One of mine is dead because of you.", nick) end
		if (f.Kills or 0) > 1 then return TW.L("reason.greet_many", "%s. %d of mine are dead because of you.", nick, f.Kills) end
		if (f.Grudge or 0) > 0 then return TW.L("reason.greet_grudge", "I know you, %s. I have not forgotten.", nick) end
		if f.Met then return TW.L("reason.greet_again_hostile", "You again, %s. Turn around.", nick) end
		return TW.L("reason.greet_hostile", "%s, is it? Turn around. This is our ground.", nick)
	end
	if (f.Grudge or 0) > 0 then return TW.L("reason.greet_wary", "%s. I remember what you did. Stay where I can see you.", nick) end
	if f.Met then return TW.L("reason.greet_again", "%s again. Stay close or stay clear.", nick) end
	local doing = f.Doing:sub(1, 1):lower() .. f.Doing:sub(2)
	return TW.L("reason.greet", "%s. Good timing. We are %s.", nick, doing)
end

return W
