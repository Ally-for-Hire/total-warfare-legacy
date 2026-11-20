-- PB's scheduler on real server ticks: a periodic task runs on its interval; a task that keeps failing is switched off
-- by the breaker (5 errors in 60 s) and listed by Sched.Tripped, without stopping the other tasks. Every task a case
-- adds is removed by the case's cleanup. The failing task prints four "[PB] task pbtest_fail" errors: expected.
local function DropTasks()
	PB.Sched.Tasks.pbtest_every = nil
	PB.Sched.Tasks.pbtest_fail = nil
end

local function Tripped(name)
	for _, t in ipairs(PB.Sched.Tripped(CurTime())) do
		if t.Name == name then return true end
	end
	return false
end

return {
	groupName = "PB: Scheduler",

	afterEach = DropTasks,

	cases = {
		{
			name = "A periodic task runs repeatedly on its interval",
			when = function() return PB.CV.Enabled:GetBool() end,
			async = true,
			coroutine = true,
			timeout = 5,
			func = function()
				PBTest.WaitForReady()
				local runs = 0
				PB.Sched.Every("pbtest_every", 0.1, function() runs = runs + 1 end)
				expect(PBTest.WaitUntil(function() return runs >= 3 end, 3)).to.beTrue()
				done()
			end,
		},
		{
			name = "A task failing five times is switched off and reported, while other tasks keep running",
			when = function() return PB.CV.Enabled:GetBool() end,
			async = true,
			coroutine = true,
			timeout = 8,
			func = function()
				PBTest.WaitForReady()
				local fails, runs = 0, 0
				PB.Sched.Every("pbtest_fail", 0, function() fails = fails + 1 error("pbtest: deliberate failure") end)
				PB.Sched.Every("pbtest_every", 0, function() runs = runs + 1 end)
				expect(PBTest.WaitUntil(function() return Tripped("pbtest_fail") end, 5)).to.beTrue()
				local failsAtTrip, runsAtTrip = fails, runs
				PBTest.WaitTicks(5)
				expect(fails).to.equal(failsAtTrip) -- off: no more runs during the backoff
				expect(runs).to.beGreaterThan(runsAtTrip) -- the healthy task was not affected
				done()
			end,
		},
	},
}
