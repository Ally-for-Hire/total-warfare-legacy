-- Why a man is where he is, in words. Pure: facts in, sentences out, so it runs headless. Every sentence is true of the
-- facts given: the squad's order and its side's purpose. Nothing is invented here; with nothing known, less is said.
TW = TW or {}
TW.Reason = TW.Reason or {}
local W = TW.Reason

W.NEAR = 700 -- a squad this close to its goal is there, not on its way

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

--- The reason: what the side was sent here to do (sv_rules.lua R.Purpose).
function W.Purpose(purpose)
	if purpose == "hold" then return TW.L("reason.sent_hold", "Orders are to hold what we have.") end
	if purpose == "raid" then return TW.L("reason.sent_raid", "They have what we need.") end
end

--- What a leader says to a player he meets. f: { Nick, Hostile, Kills (of his side, by this player, this war),
--- Met (he has greeted them before), Doing, Visit (the ground's name,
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
		if f.Met then return TW.L("reason.greet_again_hostile", "You again, %s. Turn around.", nick) end
		return TW.L("reason.greet_hostile", "%s, is it? Turn around. This is our ground.", nick)
	end
	if f.Met then return TW.L("reason.greet_again", "%s again. Stay close or stay clear.", nick) end
	local doing = f.Doing:sub(1, 1):lower() .. f.Doing:sub(2)
	return TW.L("reason.greet", "%s. Good timing. We are %s.", nick, doing)
end

return W
