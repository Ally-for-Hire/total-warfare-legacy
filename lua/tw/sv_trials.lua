-- Trials: a fixed, fair match for an honest comparison of roster entries (keys "provider:entry", as in the ledger). Same
-- supply, mirrored start, sides swapped and replayed. This file is the scheduling and the scoring; a trial is always fought
-- for real (the executor spawns the pairs in an arena), never resolved from markers. The result is a ranked table with how
-- sure it is: a Wilson lower bound on the win rate, evidence and not a timer, so ten wins out of ten rank above three out
-- of three until the three has proved more.
TW = TW or {}
TW.Trials = TW.Trials or {}
local T = TW.Trials
T.Z = 1.96 -- 95 percent

--- Every pair of entries `rounds` times, with sides swapped on alternate rounds so neither entry gets the same corner or
--- side twice in a row. Returns a list of { A, B, Round, Swapped }.
function T.Schedule(keys, rounds)
	local out = {}
	for i = 1, #keys do
		for j = i + 1, #keys do
			for round = 1, rounds do
				local swapped = round % 2 == 0
				out[#out + 1] = { A = swapped and keys[j] or keys[i], B = swapped and keys[i] or keys[j], Round = round, Swapped = swapped }
			end
		end
	end
	return out
end

--- A new tally.
function T.New() return { Games = {} } end

local function Row(tally, key)
	local row = tally.Games[key]
	if not row then row = { Wins = 0, Losses = 0, Draws = 0 } tally.Games[key] = row end
	return row
end

--- Records one match: winner is "A", "B" or nil for a draw (time out, both gone).
function T.Record(tally, match, winner)
	local a, b = Row(tally, match.A), Row(tally, match.B)
	if winner == "A" then a.Wins, b.Losses = a.Wins + 1, b.Losses + 1
	elseif winner == "B" then b.Wins, a.Losses = b.Wins + 1, a.Losses + 1
	else a.Draws, b.Draws = a.Draws + 1, b.Draws + 1 end
end

--- Wilson lower bound of a win rate (a draw counts as half a win).
function T.Lower(wins, games)
	if games <= 0 then return 0 end
	local p, z = wins / games, T.Z
	local denominator = 1 + z * z / games
	local centre = p + z * z / (2 * games)
	local margin = z * math.sqrt((p * (1 - p) + z * z / (4 * games)) / games)
	return math.max(0, (centre - margin) / denominator)
end

--- The ranked table: { Key, Games, Wins, Rate, Lower }, best lower bound first.
function T.Table(tally)
	local out = {}
	for key, row in pairs(tally.Games) do
		local games = row.Wins + row.Losses + row.Draws
		local score = row.Wins + row.Draws / 2
		out[#out + 1] = { Key = key, Games = games, Wins = row.Wins, Rate = games > 0 and score / games or 0, Lower = T.Lower(score, games) }
	end
	table.sort(out, function(a, b) if a.Lower ~= b.Lower then return a.Lower > b.Lower end return a.Key < b.Key end)
	return out
end

--- Whether the table separates two entries: the better one's lower bound is above the other's win rate.
function T.Separated(tally, keyA, keyB)
	local rows = T.Table(tally)
	local a, b
	for _, row in ipairs(rows) do if row.Key == keyA then a = row elseif row.Key == keyB then b = row end end
	if not (a and b) then return false end
	local better, worse = a.Lower >= b.Lower and a or b, a.Lower >= b.Lower and b or a
	return better.Lower > worse.Rate
end
