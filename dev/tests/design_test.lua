-- Enlisted designs (sv_insert.lua tw_enlist): a kill by a copy of a player's design credits the designer; each design
-- keeps a kill/loss tally on its library entry.
return function(check)
	local c = TW.Campaign
	local lib = { a = { ID = "a", EnlistedSID = "7" }, b = { ID = "b" } }
	local mine, theirs = { Entry = lib.a }, { Entry = lib.b }
	check(c.DesignTally(lib, theirs, mine) == "7" and lib.a.Kills == 1 and (lib.b.Losses or 0) == 1, "design: a kill by an enlisted design credits its designer and tallies both entries")
	check(c.DesignTally(lib, mine, theirs) == nil and lib.a.Losses == 1, "design: losing one is tallied but credits nobody")
	check(c.DesignTally(lib, mine, nil) == nil and lib.a.Losses == 2, "design: a loss with no unit killer still counts")
end
