-- The director as a mythical force: temper, Want scores, rest and the choice (sv_director.lua).
return function(check, root)
	dofile(root .. "lua/tw/sv_director.lua")
	local d = TW.Director
	local t = d.TEMPERS

	-- temper: ctx = { Shares, Hostile, Idle, Deaths }
	local function Ctx(shares, idle, deaths, hostile)
		return { Shares = shares, Hostile = hostile ~= false, Idle = idle or 0, Deaths = deaths or 0 }
	end
	check(d.Temper(Ctx({ 0.03, 0.03 })) == t.Watching, "director myth: the opening, every side on a sliver, is Watching")
	check(d.Temper(Ctx({ 0.3 })) == t.Watching and d.Temper(nil) == t.Watching and d.Temper(Ctx({ 0.6, 0.05 }, 0, 0, false)) == t.Watching,
		"director myth: one side, no ctx or no war is Watching")
	check(d.Temper(Ctx({ 0.6, 0.2 })) == t.Wrathful, "director myth: 0.6 against 0.2 is Wrathful")
	check(d.Temper(Ctx({ 0.44, 0.1 })) == t.Watching and d.Temper(Ctx({ 0.45, 0.1 })) == t.Wrathful,
		"director myth: Wrathful starts at the WRATH_TOP share")
	check(d.Temper(Ctx({ 0.5, 0.25 })) == t.Watching and d.Temper(Ctx({ 0.5, 0.2 })) == t.Wrathful,
		"director myth: Wrathful needs the lead (WRATH_LEAD of the two leaders' ground)")
	check(d.Temper(Ctx({ 0.6, 0.05 })) == t.Merciful and d.Temper(Ctx({ 0.4, 0.07 })) == t.Merciful and d.Temper(Ctx({ 0.4, 0.08 })) == t.Watching,
		"director myth: a side at MERCY_LOW or under, against a real power, is Merciful (it outranks Wrathful)")
	check(d.Temper(Ctx({ 0.2, 0.05 })) == t.Watching, "director myth: nobody is near collapse against a weak enemy")
	check(d.Temper(Ctx({ 0.4, 0.3, 0.02 })) == t.Merciful, "director myth: any side near collapse is spared, three sides too")
	check(d.Temper(Ctx({ 0.3, 0.3 }, d.STALE_IDLE, d.STALE_DEATHS)) == t.Restless, "director myth: a long quiet bloody even war is Restless")
	check(d.Temper(Ctx({ 0.3, 0.3 }, d.STALE_IDLE - 1, d.STALE_DEATHS)) == t.Watching and d.Temper(Ctx({ 0.3, 0.3 }, d.STALE_IDLE, d.STALE_DEATHS - 1)) == t.Watching,
		"director myth: Restless needs both the idle time and the deaths")
	check(d.Temper(Ctx({ 0.4, 0.2 }, 1000, 50)) == t.Watching, "director myth: an uneven war that is not dominant is not a stalemate")
	check(d.Temper(Ctx({ 0 / 0, math.huge, "x" })) == t.Watching, "director myth: bad shares do not raise a temper")

	-- The deck holds the radio only: no invented signs, and no side is helped or held back.
	local ids = {}
	for _, e in ipairs(d.Deck) do ids[#ids + 1] = e.Id end
	check(table.concat(ids, " ") == "radio", "director myth: only the radio is in the deck (" .. table.concat(ids, " ") .. ")")
	check(d.Deck[1].Want({ Radio = {} }) == 2 and d.Deck[1].Want({}) == nil, "director myth: the radio wants a chronicle entry to talk about")
	check(d.RumourLine == nil and d.OmenDelay == nil and d.WeatherKind == nil and d.Pick == nil and d.ScavengerTick == nil,
		"director myth: no interventions, weather, scavengers or crows remain")
	local now = 100000
	check(d.Choose(d.Deck, { Radio = {} }, {}, now, function() return 1 end).Id == "radio", "director myth: an entry with something to say is chosen")
	check(d.Choose(d.Deck, { Radio = {} }, { radio = now - 10 }, now) == nil, "director myth: an entry's own rest holds it back")
end
