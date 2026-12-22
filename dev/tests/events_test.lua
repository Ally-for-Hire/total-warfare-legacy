-- War events (sv_events.lua) and post garrisons (sv_expand.lua): each event starts on its condition, holds until it
-- changes, and the more urgent one wins; one squad holds each post.
return function(check, root)
	local savedEvents, savedExpand = TW.Events, TW.Expand
	TW.Events, TW.Expand = nil, nil
	dofile(root .. "lua/tw/sv_events.lua")
	dofile(root .. "lua/tw/sv_expand.lua")
	local events, expand = TW.Events, TW.Expand
	local decide = events.Decide

	-- decide(current, share, enemy, running, now, restUntil)
	check(decide(nil, 0.3, 0.3, 0.3, 0) == nil, "events: an even war has no event")
	check(decide(nil, 0.03, 0.03, 0.02, 0) == nil and decide(nil, 0.03, 0.01, 0.02, 0) == nil,
		"events: the opening, every side on a sliver of the map, is neither a last stand nor an offensive")
	check(decide(nil, 0.5, 0.2, 0.45, 0) == "offensive" and decide(nil, 0.5, 0.2, 0.6, 0) == nil and decide(nil, 0.5, 0.45, 0.4, 0) == nil,
		"events: a clear lead on a real share, still gaining, launches an offensive; losing ground or no lead does not")
	check(decide(nil, 0.5, 0.2, 0.45, 10, 100) == nil, "events: no new offensive while the last one's rest lasts")
	local push = { Kind = "offensive", Until = 200 }
	check(decide(push, 0.4, 0.3, 0.5, 100) == "offensive" and decide(push, 0.3, 0.3, 0.5, 100) == nil and decide(push, 0.5, 0.2, 0.5, 250) == nil,
		"events: an offensive holds while the lead lasts and until its time is up")
	check(decide(nil, 0.08, 0.5, 0.1, 0) == "last_stand", "events: a side with a sliver against an enemy holding half the map makes a last stand")
	local stand = { Kind = "last_stand" }
	check(decide(stand, 0.12, 0.4, 0.1, 0) == "last_stand" and decide(stand, 0.2, 0.4, 0.1, 0) == nil,
		"events: the last stand holds until the side has a third of the contested ground back (no flicker at the line)")
	check(decide(nil, 0.08, 0.5, 0.1, 0, nil, nil, true) == nil and decide(stand, 0.08, 0.5, 0.1, 0, nil, nil, true) == nil,
		"events: with no enemy at its HQ a side makes no last stand, and ends the one it makes")
	local savedSectors, near, memo = TW.Sectors, 3, {}
	TW.Sectors = { At = function() return 1 end, EnemyAround = function() return near end }
	local home = { GetPos = function() return { x = 0, y = 0 } end }
	local pressed = not events.QuietHome(home, memo, 100)
	near = 0
	check(pressed and not events.QuietHome(home, memo, 130) and events.QuietHome(home, memo, 160) and events.QuietHome(home, {}, 0),
		"events: the HQ is quiet once no enemy has been near it for a while")
	TW.Sectors = savedSectors
	local counter = { Kind = "counter", Until = 90 }
	check(decide(counter, 0.5, 0.2, 0.45, 30) == "counter" and decide(counter, 0.3, 0.3, 0.3, 120) == nil, "events: a counter-attack outranks an offensive and ends on time")
	check(decide(counter, 0.05, 0.5, 0.1, 30) == "last_stand", "events: a last stand outranks a counter-attack")

	-- every start and end goes through the one voice, and every kind has its words there
	local told, savedTell = {}, TW.Tell
	TW.Tell = function(kind) told[#told + 1] = kind end
	local side = {}
	events.Set(side, "offensive", "p", 10)
	events.Set(side, "offensive", "p", 10)
	events.Set(side, "last_stand", "h", math.huge)
	events.Set(side, nil)
	check(table.concat(told, ",") == "offensive,offensive_end,last_stand,last_stand_end", "events: each start and end is told once (" .. table.concat(told, ",") .. ")")
	TW.Tell = savedTell
	local lines = TW.Voice and TW.Voice.Lines or {}
	local unvoiced = {}
	for _, kind in ipairs({ "counter", "offensive", "last_stand" }) do
		if not (lines[kind] and lines[kind .. "_end"]) then unvoiced[#unvoiced + 1] = kind end
	end
	check(#unvoiced == 0, "events: every event kind has a start and an end line in the voice (" .. table.concat(unvoiced, ",") .. ")")

	-- doctrines move the thresholds (sh_doctrine.lua)
	local profiles = TW.Doctrine.Profiles
	check(decide(nil, 0.05, 0.5, 0.1, 0, nil, profiles.swarm) == nil and decide(nil, 0.05, 0.5, 0.1, 0, nil, profiles.fortress) == "last_stand",
		"doctrine events: a swarm never falls back; a fortress does")
	check(decide(nil, 0.3, 0.2, 0.25, 0, nil, profiles.blitz) == "offensive" and decide(nil, 0.3, 0.2, 0.25, 0, nil, profiles.fortress) == nil,
		"doctrine events: a blitz attacks on a small lead a fortress would sit on")
	local function Owner() return "me" end
	local function Clear() return 0 end
	local function One() return 1 end
	local one = { { Owner = "me", Cell = 7 } } -- the reserve holds from a side's second post (its first is its economy)
	check(expand.Choose("me", 150, one, { 1 }, Owner, Clear, One, profiles.blitz) == 1 and expand.Choose("me", 150, one, { 1 }, Owner, Clear, One, profiles.fortress) == nil,
		"doctrine posts: a blitz builds with no reserve; a fortress keeps supply back first")
	local three = { { Owner = "me", Cell = 7 }, { Owner = "me", Cell = 8 }, { Owner = "me", Cell = 9 } }
	check(expand.Choose("me", 999, three, { 1 }, Owner, Clear, One, profiles.guerrilla) == nil and expand.Choose("me", 999, three, { 1 }, Owner, Clear, One, profiles.swarm) == 1,
		"doctrine posts: guerrillas keep few posts, a swarm spreads")

	-- garrisons
	local red = {}
	local postA, postB = { Owner = red, Pos = "a" }, { Owner = {}, Pos = "b" }
	expand.Posts = { postA, postB }
	local first, second = { Base = red, Members = { 1 } }, { Base = red, Members = { 1 } }
	check(expand.GarrisonFor(first) == postA and expand.GarrisonFor(second) == nil, "garrison: one squad of the post's own side holds it, the next is free")
	check(expand.GarrisonFor(first) == postA, "garrison: the garrison keeps its post")
	first.Members = {}
	check(expand.GarrisonFor(second) == postA, "garrison: a wiped garrison's post is taken over")
	expand.Posts = {}
	check(expand.GarrisonFor(second) == nil and second.Garrison == nil, "garrison: a fallen post frees its garrison")
	check(expand.GarrisonFor({ Base = red, Role = "at", Members = { 1 } }) == nil, "garrison: anti-tank teams are not tied to posts")

	TW.Events, TW.Expand = savedEvents, savedExpand
end
