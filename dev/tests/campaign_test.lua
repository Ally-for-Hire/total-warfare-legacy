-- Campaign (sv_campaign.lua): the war carries over map sessions. A roster of sides (name, colour, days, wins, losses)
-- outlives the map: a new war brings the most-played sides back, their record sets their rank, and every war's end
-- (or the map's) scores the day for the side that was ahead.
return function(check, root)
	dofile(root .. "lua/pb/sv_campaign.lua")
	local camp = PB.Campaign
	local function Base(name, zones, units, points)
		return { Valid = true, GetFactionName = function() return name end, GetFactionColor = function() return Vector(1, 0, 0) end,
			GetZonesHeld = function() return zones end, GetUnitCount = function() return units end, GetPoints = function() return points end,
			GetWarMade = function() return true end }
	end
	local roster = camp.Clean(nil)
	check(roster and #roster.Sides == 0 and roster.Day == 0, "campaign: no save starts an empty roster")
	local winner = camp.Score(roster, { Base("Wolves", 3, 4, 100), Base("Hawks", 1, 6, 900) })
	check(winner == "Wolves" and roster.Day == 1, "campaign: the side holding the most ground wins the day")
	local w, h = camp.Find(roster, "Wolves"), camp.Find(roster, "Hawks")
	check(w.Wins == 1 and w.Days == 1 and h.Losses == 1 and h.Days == 1, "campaign: the day goes on every side's record")
	check(camp.Score(roster, { Base("Wolves", 3, 4, 100) }) == nil and roster.Day == 1, "campaign: a lone side scores no day")
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) })
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) })
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) })
	check(camp.Rank(w) == 4 and camp.Rank(h) == 2 and camp.Rank({ Wins = 0, Losses = 0 }) == 3, "campaign: winning sides field aces, beaten ones regulars")
	camp.Score(roster, { Base("Bears", 5, 5, 0), Base("Hawks", 0, 1, 0) })
	local nx = camp.NextSide(roster, { Wolves = true })
	check(nx and nx.Name == "Hawks", "campaign: a new war brings back the most-played side not already fighting")
	check(camp.NextSide(roster, { Wolves = true, Hawks = true, Bears = true }) == nil, "campaign: no returning side when all are on the map")
	local cfg = camp.Cfg(nx, { Income = 2 })
	check(cfg.Name == "Hawks" and cfg.Difficulty == camp.Rank(nx) and cfg.Income == 2 and cfg.Color, "campaign: a returning side keeps its name, colour and rank")
	local bad = camp.Clean({ Day = "x", Sides = { { Name = string.rep("a", 99), Wins = 1 }, { Name = "Ok", Wins = -3, Days = 1e99, Color = { x = 0.5, y = 2, z = 0 } }, 5 } })
	check(bad and #bad.Sides == 1 and bad.Sides[1].Wins == 0 and bad.Sides[1].Days <= camp.MAX_COUNT and bad.Day == 0, "campaign: a damaged save keeps only sane records")
	check(camp.Summary(roster):find("day 6", 1, true) and camp.Summary(roster):find("Wolves", 1, true), "campaign: the war start names the day and the sides' records")
	local view = camp.View(roster)
	check(view.Day == roster.Day and view.Sides[1].Name == "Wolves" and view.Sides[1].Rank == "Aces" and view.Sides[#view.Sides].Wins <= view.Sides[1].Wins,
		"campaign: PB Command gets the day and the sides, best record first")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/pb/sv_net.lua"):find('Section("Campaign"', 1, true) and Src("lua/pb/cl_menu.lua"):find('Card(side, "Campaign")', 1, true),
		"campaign: the Command page shows the campaign card")
end
