-- The match (sv_match.lua) on a stand-in war: armies that trade at unequal rates, buy again and hit the enemy base with
-- what they have over. It shows the clock and the edge do what they claim whatever the armies are; it says nothing of how
-- the real armies fight.
return function(check, root)
	local savedMatch, savedCV, savedHook, savedRandom = TW.Match, TW.CV, hook, math.random
	TW.Match, TW.CV, hook = nil, { WarMinutes = { GetFloat = function() return 5 end } }, nil
	dofile(root .. "lua/tw/sv_match.lua")
	local M = TW.Match
	local seed = 1
	local function Rand() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
	local function Hostile(a, b) return a ~= b end

	-- Power: what each side's men are worth in a fight. Help(t): army worth a player kills on side 2 each second.
	local function War(power, run, help)
		seed = run * 7919 + (MATCH_SEED or 13)
		for _ = 1, 5 do Rand() end
		M.Now, M.Worst, M.Sides = nil, nil, {}
		local sides = {}
		for i, p in ipairs(power) do sides[i] = { Power = p, Hold = 100, Army = 60, Points = 100, Name = i } end
		local out, first = {}, nil
		for step = 1, 2000 do
			local now, rows = step * 2, {}
			for _, s in ipairs(sides) do rows[#rows + 1] = { Base = s, Name = s.Name, Hold = s.Hold, Army = s.Army } end
			M.Step(rows, Hostile, now, 2)
			for _, s in ipairs(sides) do s.Loss, s.Dent = 0, 0 end
			for _, s in ipairs(sides) do
				local foe = sides[1 + math.floor(Rand() * #sides)]
				if foe ~= s then
					local force = s.Army * s.Power * M.Scale(s, foe) * (0.4 + 1.2 * Rand())
					foe.Loss = foe.Loss + force * 0.05 * #sides / 2
					if Rand() < 0.1 then foe.Dent = foe.Dent + 6 * M.Scale(s, foe) * s.Army / (s.Army + foe.Army + 1) * s.Power end -- a push that got through
				end
			end
			for _, s in ipairs(sides) do
				if help and s.Name == 2 then
					local kill = math.min(s.Army, help * 2)
					s.Army = s.Army - kill
					M.Credit(s, 0, kill)
				end
				s.Army = math.max(0, s.Army - s.Loss)
				s.Points = s.Points + 2 * 1.2 * M.Edge(s)
				if s.Points >= 20 and s.Army < 100 then s.Army, s.Points = s.Army + 20, s.Points - 20 end
				s.Hold = math.max(0, s.Hold - s.Dent)
				s.Hold = s.Hold - M.Wear(s, s.Hold, now, 2)
			end
			for i = #sides, 1, -1 do
				if sides[i].Hold <= 0.01 and #sides > 1 then
					first = first or now
					table.remove(sides, i)
				end
			end
			if #sides == 1 then return sides[1].Name, now, first end
		end
	end
	local function Share(power, help, runs)
		local wins, longest, shortest = {}, 0, math.huge
		M.Known = {} -- the first war of these armies teaches the next ones
		for run = 1, runs or 300 do
			local winner, took, first = War(power, run, help)
			wins[winner or 0] = (wins[winner or 0] or 0) + 1
			longest, shortest = math.max(longest, took or math.huge), math.min(shortest, first or math.huge)
		end
		return wins, longest, shortest, runs or 300
	end
	if MATCH_REPORT then MATCH_REPORT(M, Share) end

	for _, power in ipairs({ { 1, 1 }, { 1, 1.5 }, { 2, 1 }, { 1, 2.5 }, { 4, 1 } }) do
		local wins, longest, shortest, runs = Share(power)
		local share = (wins[1] or 0) / runs
		check(share > 0.4 and share < 0.6, string.format("match: %g against %g is an even fight (%.0f %%)", power[1], power[2], share * 100))
		check(longest <= 602, string.format("match: two bases are decided in 10 minutes (%d s at most)", longest))
	end
	local wins, longest = Share({ 1, 1.6, 0.8 })
	check((wins[1] or 0) > 60 and (wins[2] or 0) > 60 and (wins[3] or 0) > 60 and longest <= 902, "match: any of three sides may win, within 15 minutes")
	wins = Share({ 1, 1 }, 0.6)
	check(wins[1] > 210, "match: a player who fights for a side wins it the war far more often than not (" .. wins[1] .. " of 300)")

	-- The clock.
	local clock = M.Clock(nil, 2, 1, 100, 300)
	check(clock.Due == 700 and M.Clock(clock, 2, 1, 500, 300) == clock, "match: two bases have ten minutes")
	local third = M.Clock(clock, 3, 2, 400, 300)
	check(third.End == 1000 and third.Due == 700, "match: a base that joins brings its five minutes")
	local fell = M.Clock(third, 2, 1, 600, 300)
	check(fell.Due == 1000 and M.Clock(fell, 1, 0, 700, 300) == nil and M.Clock(nil, 2, 1, 0, 0) == nil, "match: a fall hands the rest its time; peace or 0 minutes stops the clock")
	check(M.Falls({ 1, 2, 3 }, function(a, b) return a ~= b and (a == 3 or b == 3) end) == 1, "match: friends need not fight each other")
	TW.Match, TW.CV, hook, math.random = savedMatch, savedCV, savedHook, savedRandom
end
