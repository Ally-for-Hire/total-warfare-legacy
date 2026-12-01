-- Trials (sv_trials.lua): fair schedules and honest, evidence-weighted rankings.
return function(check, root)
	local saved = TW.Trials
	TW.Trials = nil
	dofile(root .. "lua/tw/sv_trials.lua")
	local trials = TW.Trials

	local plan = trials.Schedule({ "a", "b", "c" }, 4)
	check(#plan == 3 * 4, "trials: every pair meets the same number of times")
	local swaps, aFirst = 0, 0
	for _, m in ipairs(plan) do
		if m.Swapped then swaps = swaps + 1 end
		if m.A == "a" then aFirst = aFirst + 1 end
	end
	check(swaps == 6 and aFirst == 4, "trials: sides are swapped on alternate rounds so no entry always gets the same side")

	-- a known-unequal pair: the strong entry wins 9 of 10, and ranks first and is separated
	local tally = trials.New()
	for round = 1, 10 do
		local match = { A = "strong", B = "weak" }
		trials.Record(tally, match, round == 10 and "B" or "A")
	end
	local rows = trials.Table(tally)
	check(rows[1].Key == "strong" and rows[1].Wins == 9 and rows[2].Key == "weak", "trials: two known-unequal entries rank correctly")
	check(trials.Separated(tally, "strong", "weak"), "trials: nine of ten is enough evidence to separate them")

	-- evidence, not a timer: 3 of 3 does not outrank 9 of 10, and does not separate from a fair rival
	local small = trials.New()
	for _ = 1, 3 do trials.Record(small, { A = "lucky", B = "rival" }, "A") end
	for _ = 1, 3 do trials.Record(small, { A = "rival", B = "other" }, "A") end
	check(trials.Lower(3, 3) < trials.Lower(9, 10) and not trials.Separated(small, "lucky", "rival"), "trials: three wins in three rank below nine in ten and are not yet proof")

	-- more games, same rate: sure grows
	check(trials.Lower(90, 100) > trials.Lower(9, 10), "trials: the same win rate over more games is more certain")
	check(trials.Lower(0, 0) == 0, "trials: no games, no certainty")

	-- draws count half
	local draw = trials.New()
	for _ = 1, 10 do trials.Record(draw, { A = "p", B = "q" }, nil) end
	local row = trials.Table(draw)[1]
	check(math.abs(row.Rate - 0.5) < 1e-9, "trials: a draw counts as half a win for both")

	-- The executor's judge: a wiped side loses, both wiped is a draw, a running fight is undecided, the time limit needs a
	-- clear margin of surviving share.
	check(trials.Judge(5, 0, 8, 8, false) == "A" and trials.Judge(0, 3, 8, 8, false) == "B" and trials.Judge(0, 0, 8, 8, false) == nil, "trial judge: wiped out loses, both wiped draws")
	check(trials.Judge(5, 4, 8, 8, false) == false, "trial judge: a running fight is not judged")
	check(trials.Judge(6, 2, 8, 8, true) == "A" and trials.Judge(5, 4, 8, 8, true) == nil and trials.Judge(2, 2, 4, 12, true) == "A",
		"trial judge: at the limit, surviving share decides with a margin (a smaller side holding half beats a larger at a sixth)")
	-- Console words to trial keys: an infantry kind, a library id, a vehicle's name with '_' for spaces; else nil.
	local savedInf, savedVeh = TW.Infantry, TW.Vehicles
	TW.Infantry, TW.Vehicles = { Kinds = { combine = {} } }, { PROVIDER = "acf", Library = { ["acf/pack/t85.txt"] = { Name = "T-85 M" } } }
	check(trials.KeyOf("combine") == "soldier:combine" and trials.KeyOf("acf/pack/t85.txt") == "acf:acf/pack/t85.txt"
		and trials.KeyOf("t-85_m") == "acf:acf/pack/t85.txt" and trials.KeyOf("nothing") == nil, "trial keys: kinds, library ids and vehicle names resolve")
	TW.Infantry, TW.Vehicles = savedInf, savedVeh

	TW.Trials = saved
end
