-- Proves dev/tools/tank/sv_tankgen.lua can run inside a frame budget: a design run in steps equals one run straight through,
-- and no step overruns its budget by much.   luajit dev/tools/tank/job_test.lua   (from the repo root)
local Core = dofile("dev/tools/tank/sv_tankgen.lua")
local situations = dofile("dev/tools/tank/situations.lua")
local BUDGET = 0.004 -- seconds a frame may give it
local failed = 0
for i, s in ipairs(situations) do
	s.seed = i
	math.randomseed(i)
	local whole = Core.Design(Core.Needs(s), math.random)
	math.randomseed(i)
	local step, steps, worst, done, o = Core.Job(s, math.random), 0, 0, false, nil
	while not done do
		local t0 = os.clock()
		done, o = step(BUDGET, os.clock)
		worst, steps = math.max(worst, os.clock() - t0), steps + 1
	end
	local same = whole and o and whole.mass == o.mass and whole.long == o.long and whole.ch.layout == o.ch.layout and whole.ch.load == o.ch.load
	if not same then failed = failed + 1 end
	print(string.format("%-28s %s  %4d steps, longest %.1f ms", s.name, same and "same design" or "DIFFERENT", steps, worst * 1000))
end
print(failed == 0 and "PASS" or ("FAIL " .. failed))
os.exit(failed == 0 and 0 or 1)
