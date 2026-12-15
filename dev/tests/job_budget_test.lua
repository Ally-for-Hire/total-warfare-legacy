-- Jobs (lua/tw/sv_tick.lua): every running job shares one budget a tick, takes turns, and is dropped when it ends.
return function(check, root)
	local realClock, fake = SysTime, 0
	SysTime = function() return fake end
	dofile(root .. "lua/tw/sv_tick.lua")
	for name in pairs(TW.Jobs) do TW.Jobs[name] = nil end
	for i = #TW.JobOrder, 1, -1 do TW.JobOrder[i] = nil end

	local steps = { a = 0, b = 0, c = 0 }
	local function Busy(id, limit)
		return function()
			for _ = 1, limit do
				fake = fake + 0.0006
				steps[id] = steps[id] + 1
				TW.Yield()
			end
		end
	end
	TW.Job("a", Busy("a", 1e6)) TW.Job("b", Busy("b", 1e6)) TW.Job("c", Busy("c", 4))

	local start = fake
	TW.StepJobs()
	local spent = (fake - start) * 1000
	check(spent <= TW.JOB_MS + 0.7, "jobs: all jobs together keep to one budget a tick (" .. spent .. " ms)")
	for _ = 1, 6 do TW.StepJobs() end
	check(steps.a > 0 and steps.b > 0 and steps.c == 4, "jobs: every job gets its turn (" .. steps.a .. "/" .. steps.b .. "/" .. steps.c .. ")")
	check(not TW.JobRunning("c") and TW.JobRunning("a") and #TW.JobOrder == 2, "jobs: a finished job is dropped")
	TW.Job("a", Busy("a", 1))
	check(#TW.JobOrder == 2, "jobs: restarting a job keeps one turn for it")

	-- A step that cannot yield runs long: the ticks after it sit out until the average is back to the budget.
	local runs, cost = 0, 0.022
	local paced = TW.Paced(function() runs, fake = runs + 1, fake + cost end)
	paced()
	cost = 0.001
	for _ = 1, 10 do paced() end
	check(runs == 1, "jobs: a 22 ms step is repaid over ten idle ticks (" .. runs .. " runs)")
	paced()
	check(runs == 2, "jobs: work resumes once the debt is paid (" .. runs .. " runs)")
	cost = 5
	paced()
	cost = 0.001
	local before = runs
	for _ = 1, math.ceil(TW.DEBT_MAX_MS / TW.JOB_MS) + 1 do paced() end
	check(runs == before + 1, "jobs: the debt is capped, so one freeze never stalls the work for good")

	-- Slow frames on the listen host shrink the job budget: the server runs inside the frame.
	check(TW.JobBudgetFor(nil) == TW.JOB_FULL_MS and TW.JobBudgetFor(0) == TW.JOB_FULL_MS and TW.JobBudgetFor(16) == TW.JOB_FULL_MS, "budget: full with no host or good frames")
	check(TW.JobBudgetFor(0 / 0) == TW.JOB_FULL_MS, "budget: a broken frame time is ignored")
	check(TW.FRAME_OK_MS <= 17 and math.abs(TW.JobBudgetFor(2 * TW.FRAME_OK_MS) - TW.JOB_FULL_MS / 2) < 1e-9, "budget: frames twice as slow halve it")
	check(TW.JobBudgetFor(500) == TW.JOB_FULL_MS / 5 and TW.JobBudgetFor(1 / 0) == TW.JOB_FULL_MS / 5, "budget: never below a fifth, so work still moves")

	-- Preload progress for the HUD: which preload runs, and done out of all seen.
	for name in pairs(TW.Jobs) do TW.Jobs[name] = nil end
	TW.PreloadSeen = {}
	TW.Jobs.nav_build, TW.Jobs.inf_warmup, TW.Jobs.nav_solve = true, true, true
	local step, done, total = TW.PreloadState()
	check(step == TW.PRELOADS[1][2] and done == 0 and total == 2, "preload: two running, path searches are not a preload (" .. step .. " " .. done .. "/" .. total .. ")")
	TW.Jobs.nav_build = nil
	step, done, total = TW.PreloadState()
	check(step ~= "" and done == 1 and total == 2, "preload: one of two done (" .. done .. "/" .. total .. ")")
	TW.Jobs.inf_warmup = nil
	step, done, total = TW.PreloadState()
	check(step == "" and done == 2 and total == 2, "preload: all done reads as no step")
	step, done, total = TW.PreloadState()
	check(total == 0, "preload: the next round starts from nothing")

	for name in pairs(TW.Jobs) do TW.Jobs[name] = nil end
	for i = #TW.JobOrder, 1, -1 do TW.JobOrder[i] = nil end
	SysTime = realClock
	dofile(root .. "lua/tw/sv_tick.lua")
end
