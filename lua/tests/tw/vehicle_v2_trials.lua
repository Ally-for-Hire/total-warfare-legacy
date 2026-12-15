-- Fair trials of one tank recipe built by both generators, fought for real in the dev arena (TW.Trials, TW.Arena) at the
-- test spot. Today's tank meets an identical copy of itself first, which measures the noise of a match; then today's tank
-- meets the version 2 tank of the same recipe. Each pairing is fought ROUNDS times with sides swapped, one tank a side.
-- The cases print the ranked tables ("[TW-V2] trial ...") and assert only that every match was fought: the numbers are
-- read against each other, never against a fixed bar.
local RECIPE = { Class = "tank", Seed = 4301, Tier = 2, Schools = { "slab" }, Livery = "woodland" }
-- Short matches, one a side: the suite has to end (four rounds of two minutes ran past its whole time limit)
local ROUNDS = 2
local MATCH_SECONDS = 90
local GAP = 1600
local PREBUILD_TIMEOUT = 120
local TRIAL_TIMEOUT = ROUNDS * (MATCH_SECONDS + 20)
local CASE_TIMEOUT = PREBUILD_TIMEOUT + TRIAL_TIMEOUT + 60

local IDS = { old = "twtest:trial/v1", twin = "twtest:trial/v1-twin", new = "twtest:trial/v2" }

local function Ready()
	return TW and TW.Trials and TW.Trials.Start and TW.Arena and TW.Arena.Start and TW.Vehicles and TW.Vehicles.Library
		and TW.Foundry and TW.Foundry.Prebuild and TW.Job ~= nil
end

-- A library entry of the recipe pinned to a generator version (Foundry.Dupe reads recipe.Version).
local function Entry(id, name, version)
	local recipe = {}
	for key, value in pairs(RECIPE) do recipe[key] = value end
	recipe.Version = version
	return { ID = id, Name = name, Pack = "twtest", PackName = "TW test", Author = "TW test", Type = "MBT", Mobility = "Tracked",
		Enabled = false, Role = "auto", Generated = recipe }
end

local function Register()
	local lib = TW.Vehicles.Library
	lib[IDS.old] = Entry(IDS.old, "Trial today", 1)
	lib[IDS.twin] = Entry(IDS.twin, "Trial today twin", 1)
	lib[IDS.new] = Entry(IDS.new, "Trial version 2", 2)
end

local function Unregister()
	for _, id in pairs(IDS) do
		TW.Vehicles.Library[id] = nil
		if TW.Vehicles.Cache then TW.Vehicles.Cache[id] = nil end
	end
	-- a trial still running (its wait timed out) stops here, as tw_trial stop ends one (sv_trials.lua)
	if TW.Trials.Run then timer.Remove("TW_Trial") TW.Trials.Run = nil end
	if TW.Arena.Clear then TW.Arena.Clear() end
end

local function Key(id) return tostring(TW.Vehicles.PROVIDER) .. ":" .. id end

-- Runs one trial to its end and prints its table. Returns the tally, or nil and why.
local function Fight(label, idA, idB)
	local ok, why = TW.Trials.Start({ Key(idA), Key(idB) }, ROUNDS, 1, MATCH_SECONDS, GAP, TWTest.Spot())
	if not ok then
		print(string.format("[TW-V2] trial %s not started: %s", label, tostring(why)))
		return nil, why
	end
	local finished = TWTest.WaitUntil(function() return TW.Trials.Run == nil end, TRIAL_TIMEOUT)
	if not finished then
		print(string.format("[TW-V2] trial %s still running after %d s", label, TRIAL_TIMEOUT))
		return nil, "timeout"
	end
	local tally = TW.Trials.Last
	for i, row in ipairs(TW.Trials.Table(tally)) do
		print(string.format("[TW-V2] trial %s %d. %s: %d of %d won (%.0f%%), sure at least %.0f%%", label, i, tostring(row.Key), row.Wins, row.Games,
			row.Rate * 100, row.Lower * 100))
	end
	return tally
end

local function Games(tally)
	local most = 0
	for _, row in ipairs(TW.Trials.Table(tally)) do most = math.max(most, row.Games) end
	return most
end

return {
	groupName = "TW: vehicle_v2 trials against today's tank",
	cases = {
		{
			name = "Today's tank against its twin, then against version 2, every match fought",
			when = Ready,
			async = true,
			coroutine = true,
			timeout = CASE_TIMEOUT,
			func = function()
				TWTest.WaitForReady()
				Register()
				-- a running foundry_v2 job (a faction's prebuild) would be replaced by a new one of the same name: let it end first
				TWTest.WaitUntil(function() return not TW.JobRunning("foundry_v2") end, PREBUILD_TIMEOUT)
				TW.Foundry.Prebuild({ TW.Vehicles.Library[IDS.new] })
				local built = TWTest.WaitUntil(function() return not TW.JobRunning("foundry_v2") end, PREBUILD_TIMEOUT)
				print(string.format("[TW-V2] trial version 2 prebuild %s", built and "done" or "still running"))
				expect(built).to.beTrue()
				if not built then Unregister() done() return end

				local noise = Fight("old-vs-old", IDS.old, IDS.twin)
				local versus = Fight("old-vs-v2", IDS.old, IDS.new)
				Unregister()
				expect(noise ~= nil).to.beTrue()
				expect(versus ~= nil).to.beTrue()
				if noise then expect(Games(noise)).to.equal(ROUNDS) end
				if versus then expect(Games(versus)).to.equal(ROUNDS) end
				done()
			end,
		},
	},
}
