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

--- A match's winner from what is left: a side wiped out loses (both: a draw). At the time limit the side keeping a
--- clearly larger share of its start (MARGIN) wins; closer than that is a draw.
T.MARGIN = 0.25
function T.Judge(aliveA, aliveB, startA, startB, timedOut)
	if aliveA <= 0 and aliveB <= 0 then return nil end
	if aliveB <= 0 then return "A" end
	if aliveA <= 0 then return "B" end
	if not timedOut then return false end -- still fighting
	local shareA, shareB = aliveA / math.max(startA, 1), aliveB / math.max(startB, 1)
	if shareA - shareB >= T.MARGIN then return "A" end
	if shareB - shareA >= T.MARGIN then return "B" end
	return nil
end

-- The executor: plays a schedule in the arena (sv_arena.lua), one real match at a time, and prints the ranked table.
-- Keys are "soldier:<kind>" or "<vehicle provider>:<library id>" (either against either); a match ends when a side is wiped out or at
-- the time limit.
T.SETTLE = 3 -- seconds between matches, for the arena to clear

-- The arena side a key names: an infantry kind bare, a vehicle as its "<vehicle provider>:<id>" key.
local function KindOf(key) return (tostring(key):match("^soldier:(.+)$")) or key end

-- The key of a library vehicle: the library's provider name and its id (sv_vehicles.lua V.PROVIDER).
local function VehicleKey(id) return tostring(TW.Vehicles.PROVIDER or "vehicle") .. ":" .. id end

-- What the table prints for a key: the kind, or the vehicle's name.
local function NameOf(key)
	local provider, id = tostring(key):match("^([^:]+):(.+)$")
	local entry = id and TW.Vehicles and provider == TW.Vehicles.PROVIDER and TW.Vehicles.Library[id]
	return entry and entry.Name or KindOf(key)
end

--- The trial key a console word names: an infantry kind, a library id, or a vehicle's name ('_' for spaces), or nil.
function T.KeyOf(word)
	word = tostring(word or "")
	if TW.Infantry and TW.Infantry.Kinds[word] then return "soldier:" .. word end
	local lib = TW.Vehicles and TW.Vehicles.Library or {}
	if lib[word] then return VehicleKey(word) end
	local want = word:gsub("_", " "):lower()
	for id, entry in pairs(lib) do
		if tostring(entry.Name or ""):lower() == want then return VehicleKey(id) end
	end
	return nil
end

local function Finish(run, why)
	timer.Remove("TW_Trial")
	if TW.Arena then TW.Arena.Clear() end
	TW.Print("[TW] trial: " .. why)
	for i, row in ipairs(T.Table(run.Tally)) do
		TW.Print(string.format("[TW] trial %d. %s: %d of %d won (%.0f%%), sure at least %.0f%%", i, NameOf(row.Key), row.Wins, row.Games, row.Rate * 100, row.Lower * 100))
	end
	T.Last, T.Run = run.Tally, nil
end

local function Tick(run)
	local arena, now = TW.Arena, CurTime()
	local match = run.Matches[run.Index]
	if not match then return Finish(run, "done, " .. #run.Matches .. " matches") end
	if not run.Started then
		if now < run.NextAt then return end
		local ok, why = arena.Start(KindOf(match.A), run.Size, KindOf(match.B), run.Size, run.Gap, true, run.At)
		if not ok then return Finish(run, "stopped: " .. tostring(why)) end
		run.Started, run.Deadline, run.Peak = now, now + run.Seconds, { 0, 0 }
		return
	end
	local alive = { arena.Alive(1), arena.Alive(2) }
	for i = 1, 2 do run.Peak[i] = math.max(run.Peak[i], alive[i]) end
	local fielding = arena.Fielding()
	local timedOut = now >= run.Deadline
	if fielding and not timedOut then return end
	local winner = T.Judge(alive[1], alive[2], run.Peak[1], run.Peak[2], timedOut)
	if winner == false then return end
	T.Record(run.Tally, match, winner)
	TW.Print(string.format("[TW] trial match %d of %d: %s %d left vs %s %d left -> %s", run.Index, #run.Matches, NameOf(match.A), alive[1], NameOf(match.B), alive[2],
		winner and NameOf(match[winner]) or "draw"))
	arena.Clear()
	run.Index, run.Started, run.NextAt = run.Index + 1, nil, now + T.SETTLE
end

--- Starts a trial of Keys ("soldier:<kind>" or "<vehicle provider>:<library id>"), each pair Rounds times (sides swapped), Size a side, Seconds a match.
--- At: a ground point to fight at instead of in front of the first human (headless servers), as Arena.Start takes it.
function T.Start(keys, rounds, size, seconds, gap, at)
	if not (TW.Arena and TW.Arena.Start) then return false, "no arena" end
	if T.Run then return false, "a trial is running" end
	local run = { Matches = T.Schedule(keys, rounds), Index = 1, NextAt = 0, Size = size, Seconds = seconds, Gap = gap or 900, At = at, Tally = T.New() }
	if #run.Matches == 0 then return false, "nothing to compare" end
	T.Run = run
	timer.Create("TW_Trial", 1, 0, function()
		local ok, err = pcall(Tick, run)
		if not ok then Finish(run, "stopped on an error: " .. tostring(err)) end
	end)
	return true
end

if concommand and concommand.Add then
	concommand.Add("tw_trial", function(ply, _, args)
		if IsValid(ply) and not ply:IsAdmin() then return end
		if args[1] == "stop" then if T.Run then Finish(T.Run, "stopped") end return end
		local keyA, keyB = T.KeyOf(args[1] or "combine"), T.KeyOf(args[2] or "rebels")
		if not (keyA and keyB) then TW.Print("[TW] trial: not started: unknown kind or vehicle " .. tostring(keyA and args[2] or args[1])) return end
		local ok, why = T.Start({ keyA, keyB }, math.Clamp(tonumber(args[3]) or 2, 1, 20), math.Clamp(tonumber(args[4]) or 8, 1, 60), math.Clamp(tonumber(args[5]) or 90, 20, 600))
		TW.Print("[TW] trial: " .. (ok and "started" or ("not started: " .. tostring(why))))
	end, nil, "Dev: proving ground: tw_trial <A> <B> [rounds] [size] [seconds] fights two infantry kinds or library vehicles (id, or name with _ for spaces) in the arena, sides swapped each round, and prints the ranked table. tw_trial stop ends it.")
end
