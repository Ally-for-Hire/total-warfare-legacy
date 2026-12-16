-- Campaign (sv_campaign.lua): the war carries over map sessions. A roster of sides (name, colour, days, wins, losses)
-- outlives the map: a new war brings the most-played sides back, their record sets their rank, and every war's end
-- (or the map's) scores the day for the side that was ahead.
return function(check, root)
	-- Only the pure parts are tested here: the module's game tasks stay unscheduled (the test world has no players or
	-- sides for them).
	local savedCreate = timer.Create
	timer.Create = function() end
	dofile(root .. "lua/tw/sv_campaign.lua")
	timer.Create = savedCreate
	local camp = TW.Campaign
	local function Base(name, zones, units, points)
		return { Valid = true, GetFactionName = function() return name end, GetFactionColor = function() return Vector(1, 0, 0) end,
			Held = zones, GetUnitCount = function() return units end, GetPoints = function() return points end,
			GetWarMade = function() return true end }
	end
	local function Tenths(base) return base.Held / 10 end -- its share of the map: a tenth per held place
	local roster = camp.Clean(nil)
	check(roster and #roster.Sides == 0 and roster.Day == 0, "campaign: no save starts an empty roster")
	local winner = camp.Score(roster, { Base("Wolves", 3, 4, 100), Base("Hawks", 1, 6, 900) }, nil, Tenths)
	check(winner == "Wolves" and roster.Day == 1, "campaign: the side holding the most ground wins the day")
	local w, h = camp.Find(roster, "Wolves"), camp.Find(roster, "Hawks")
	check(w.Wins == 1 and w.Days == 1 and h.Losses == 1 and h.Days == 1, "campaign: the day goes on every side's record")
	check(camp.Score(roster, { Base("Wolves", 3, 4, 100) }, nil, Tenths) == nil and roster.Day == 1, "campaign: a lone side scores no day")
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) }, nil, Tenths)
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) }, nil, Tenths)
	camp.Score(roster, { Base("Wolves", 2, 4, 0), Base("Hawks", 0, 1, 0) }, nil, Tenths)
	check(camp.Rank(w) == 4 and camp.Rank(h) == 2 and camp.Rank({ Wins = 0, Losses = 0 }) == 3, "campaign: winning sides field aces, beaten ones regulars")
	camp.Score(roster, { Base("Bears", 5, 5, 0), Base("Hawks", 0, 1, 0) }, nil, Tenths)
	local nx = camp.NextSide(roster, { Wolves = true })
	check(nx and nx.Name == "Hawks", "campaign: a new war brings back the most-played side not already fighting")
	check(camp.NextSide(roster, { Wolves = true, Hawks = true, Bears = true }) == nil, "campaign: no returning side when all are on the map")
	local cfg = camp.Cfg(nx, { Income = 2 })
	check(cfg.Name == "Hawks" and cfg.Difficulty == nil and cfg.Income == 2 and cfg.Color, "campaign: a returning side keeps its name and colour; its record buys it no skill")
	local bad = camp.Clean({ Day = "x", Sides = { { Name = string.rep("a", 99), Wins = 1 }, { Name = "Ok", Wins = -3, Days = 1e99, Color = { x = 0.5, y = 2, z = 0 } }, 5 } })
	check(bad and #bad.Sides == 1 and bad.Sides[1].Wins == 0 and bad.Sides[1].Days <= camp.MAX_COUNT and bad.Day == 0, "campaign: a damaged save keeps only sane records")
	check(camp.Summary(roster):find("day 6", 1, true) and camp.Summary(roster):find("Wolves", 1, true), "campaign: the war start names the day and the sides' records")
	local view = camp.View(roster)
	check(view.Day == roster.Day and view.Sides[1].Name == "Wolves" and view.Sides[1].Rank == "Aces" and view.Sides[#view.Sides].Wins <= view.Sides[1].Wins,
		"campaign: TW Command gets the day and the sides, best record first")
	-- Territory: the share of the map a side held at day end carries over as its starting ground next war.
	local tr = camp.Clean(nil)
	camp.Score(tr, { Base("Wolves", 6, 1, 0), Base("Hawks", 2, 1, 0) }, nil, Tenths)
	local tw, th = camp.Find(tr, "Wolves"), camp.Find(tr, "Hawks")
	check(math.abs(tw.Share - 0.6) < 1e-6 and math.abs(th.Share - 0.2) < 1e-6, "territory: a side's share of the map goes on its record at day end")
	camp.Score(tr, { Base("Wolves", 0, 1, 0), Base("Hawks", 8, 1, 0) }, nil, Tenths)
	check(math.abs(tw.Share - 0.3) < 1e-6 and math.abs(th.Share - 0.5) < 1e-6, "territory: shares blend days, so one bad day loses half the ground")
	check(camp.Clean({ Sides = { { Name = "Z", Share = 0.4 }, { Name = "Y", Share = 9 } } }).Sides[2].Share == 1
		and camp.Clean({ Sides = { { Name = "Z", Share = 0.4 } } }).Sides[1].Share == 0.4, "territory: the save keeps sane shares")
	local zp = {}
	for i = 1, 10 do zp[i] = { x = i * 100, y = 0 } end
	local give = camp.StartZones(zp, { { x = 0, y = 0 }, { x = 1100, y = 0 } }, { 0.6, 0.2 })
	local n1, n2 = 0, 0
	for i, s in pairs(give) do if s == 1 then n1 = n1 + 1 check(i <= 4, "territory: a side starts with the places nearest its base") elseif s == 2 then n2 = n2 + 1 end end
	check(n1 + n2 <= 5 and n1 > n2 and n2 >= 1, "territory: the stronger side starts with more ground but half the map stays open")
	check(next(camp.StartZones(zp, { { x = 0, y = 0 } }, { 0 })) == nil, "territory: a new side starts with nothing")
	check(camp.View(tr).Sides[1].Share ~= nil, "territory: the campaign card gets each side's share")
	-- Player careers: kills build a record that lasts across maps, titles come with score, and the top players show.
	local r2 = camp.Clean(nil)
	local rec, promo = camp.Credit(r2, "765", "Ana", "v")
	check(rec.VK == 1 and rec.Score == camp.VEHICLE_SCORE and promo == nil, "career: a vehicle kill goes on the player's record")
	for _ = 1, 9 do camp.Credit(r2, "765", "Ana", "v") end
	check(camp.Title(rec.Score) ~= camp.Title(0), "career: score earns a title")
	local _, p2 = camp.Credit(r2, "999", "Bo", "s")
	for _ = 1, camp.TITLES[2][1] - 2 do camp.Credit(r2, "999", "Bo", "s") end
	local _, p3 = camp.Credit(r2, "999", "Bo", "s")
	check(p2 == nil and p3 == camp.TITLES[2][2], "career: reaching the next title is a promotion")
	check(camp.Bounty(400) == 100 and camp.Bounty(nil) == camp.SOLDIER_BOUNTY, "career: a vehicle kill pays a quarter of its price, a soldier a little")
	local v2 = camp.View(r2)
	check(v2.Players[1].Name == "Ana" and v2.Players[1].Title == camp.Title(rec.Score) and #v2.Players == 2, "career: the campaign card lists the best players first")
	local cl = camp.Clean({ Players = { ["1"] = { Name = "X", VK = 2, SK = -1 }, bad = 5, ["2"] = { Name = 7 } } })
	check(cl.Players["1"] and cl.Players["1"].SK == 0 and cl.Players["1"].Score == 2 * camp.VEHICLE_SCORE and not cl.Players["2"], "career: a damaged save keeps only sane player records")
	-- Rounds: a side holding most of the map for ROUND_HOLD s wins the day; the clock resets when it loses its grip.
	local wa, wb = { Valid = true }, { Valid = true }
	check(camp.Dominant({ wa, wa, wa, wb }) == wa, "round: three of four zones is dominance")
	check(camp.Dominant({ wa, wa, wb, wb }) == nil and camp.Dominant({ wa }) == nil, "round: half the map, or a single zone, is not")
	check(camp.Dominant({ wa, wa, wa, false }) == wa, "round: neutral zones count against nobody but the share")
	local st = {}
	check(camp.RoundStep(st, wa, 10) == nil and st.Hold == 10, "round: holding starts the clock")
	check(camp.RoundStep(st, wa, camp.ROUND_HOLD - 70) == "warn" and camp.RoundStep(st, wa, 1) == nil, "round: the map hears when a win is near, once")
	check(camp.RoundStep(st, nil, 5) == nil and st.Hold == 0, "round: losing the grip resets the clock")
	camp.RoundStep(st, wb, camp.ROUND_HOLD - 1)
	check(camp.RoundStep(st, wb, 2) == "win" and st.Winner == wb, "round: holding long enough wins the day")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/tw/sv_campaign.lua"):find('SetGlobal2Float("TW_RoundAt"', 1, true) and Src("lua/tw/cl_hud.lua"):find('GetGlobal2Float("TW_RoundAt"', 1, true),
		"round: the HUD shows who is about to win the day and when")
	check(Src("lua/tw/sv_net.lua"):find('Section("Campaign"', 1, true) and dofile(root .. "dev/tests/menu_source.lua")(root):find('Card(side, "Campaign")', 1, true),
		"campaign: the Command page shows the campaign card")
	-- Career badge: every credited kill puts the player's title, score and next title's score on them (NW2), which
	-- the HUD shows and chat prefixes.
	local nw = {}
	local ply = { IsValid = function() return true end, IsPlayer = function() return true end, SteamID64 = function() return "4242" end,
		Nick = function() return "Cy" end, SetNW2String = function(_, k, v) nw[k] = v end, SetNW2Int = function(_, k, v) nw[k] = v end }
	camp.Roster = camp.Clean(nil)
	local savedLoad = camp.Load
	camp.Load = function() return camp.Roster end
	local promo = nil
	for _ = 1, 2 do promo = camp.Award(ply, "v") end
	check(nw.TW_Title == "Corporal" and nw.TW_Score == 10 and nw.TW_NextAt == camp.TITLES[3][1] and promo == "Corporal",
		"career: a kill puts the title, score and next title's score on the player")
	camp.Roster.Players["4242"].Score = 10000
	camp.Badge(ply)
	check(nw.TW_Title == camp.TITLES[#camp.TITLES][2] and nw.TW_NextAt == 0, "career: the top title has no next one")
	check(camp.Today["4242"] and camp.Today["4242"].Kills == 2 and camp.Today["4242"].Score == 2 * camp.VEHICLE_SCORE, "day report: the day keeps each player's kills and score")
	camp.Award(ply, "c")
	check(camp.Today["4242"].Kills == 2 and camp.Today["4242"].Score == 2 * camp.VEHICLE_SCORE + camp.CONTRACT_SCORE, "day report: a contract adds score, not a kill")
	local best = camp.Report({ a = { Name = "A", Kills = 3, Score = 9 }, b = { Name = "B", Kills = 1, Score = 25 } })
	check(best and best.Name == "B" and camp.Report({}) == nil, "day report: the best soldier of the day is the one who scored most")
	local before = camp.ScoreOf(camp.Roster.Players["4242"])
	camp.Award(ply, "a")
	local rec = camp.Roster.Players["4242"]
	check(rec.AK == 1 and rec.Score == before + camp.ASSIST_SCORE and camp.Today["4242"].Kills == 2, "spot assist: a spotted kill pays the spotter score, not a kill")
	check(camp.Clean({ Players = { x = { Name = "Z", VK = 1, SK = 0, CK = 0, AK = 3 } } }).Players.x.AK == 3, "spot assist: assists are saved with the career")
	-- Contract history: the last MAX_CONTRACTS completed contracts, newest first, kept across maps and on the card.
	local hist = camp.Clean(nil)
	for d = 1, camp.MAX_CONTRACTS + 2 do camp.LogContract(hist, { Day = d, Side = "Wolves", Target = "MBT", By = "Cy", Reward = 50 }) end
	check(#hist.Contracts == camp.MAX_CONTRACTS and hist.Contracts[1].Day == camp.MAX_CONTRACTS + 2, "contracts: the newest few are kept, newest first")
	local back = camp.Clean({ Contracts = { { Day = 3, Side = "Hawks", Target = "LT", By = "Bo", Reward = 40 }, { Day = "x" }, "junk" } })
	check(#back.Contracts == 1 and back.Contracts[1].By == "Bo" and #camp.View(back).Contracts == 1, "contracts: saved history is checked on load and shown on the card")
	check(Src("lua/tw/sv_contract.lua"):find("TW.Campaign.LogContract", 1, true) and dofile(root .. "dev/tests/menu_source.lua")(root):find("Recent contracts:", 1, true), "contracts: completions are logged and listed")
	-- Friendly fire: a kill on the player's own side or an ally earns no career, streak or supply; an enemy kill does.
	local function Side(a) return { IsValid = function() return true end, GetAlliance = function() return a end, GetPoints = function() return 0 end,
		SetPoints = function() end, GetFactionName = function() return "S" end } end
	local mine, ally, foe = Side(1), Side(1), Side(0)
	local savedPB, savedHostile = TW.PlayerBase, TW.BasesHostile
	TW.PlayerBase = function() return mine end
	TW.BasesHostile = function(a, b) return a ~= b and (a:GetAlliance() == 0 or a:GetAlliance() ~= b:GetAlliance()) end
	local sc = camp.Roster.Players["4242"].Score
	ply.TW_Streak = 0
	camp.OnKill(ply, ally, 500) camp.OnKill(ply, mine, nil)
	check(camp.Roster.Players["4242"].Score == sc and ply.TW_Streak == 0, "friendly fire: killing your own side or an ally earns nothing")
	camp.OnKill(ply, foe, 500)
	check(camp.Roster.Players["4242"].Score == sc + camp.VEHICLE_SCORE and ply.TW_Streak == 1, "friendly fire: an enemy kill still counts")
	TW.PlayerBase, TW.BasesHostile = savedPB, savedHostile
	camp.Load = savedLoad
	local ace = {}
	check(not camp.Streak(ace) and not camp.Streak(ace) and camp.Streak(ace) and ace.TW_FreeStrikes == 1, "kill streak: every third vehicle kill in a life banks a free strike")
	camp.EndStreak(ace)
	check(ace.TW_Streak == 0 and ace.TW_FreeStrikes == 1, "kill streak: dying resets the streak, not the banked strike")
	check(Src("lua/tw/cl_hud.lua"):find('GetNW2String("TW_Title"', 1, true) and Src("lua/tw/cl_hud.lua"):find('"OnPlayerChat"', 1, true),
		"career: chat can prefix the player's title (opt-in)")
end
