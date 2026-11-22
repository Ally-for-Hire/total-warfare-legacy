-- Brains learn why: a failed attempt names its cause, the outcome remembers its recent causes (newest weigh most), and
-- while a cause is the problem the tools are judged on fixing it ("fix:<cause>"): the remedies listed for that cause
-- start at their remedy prior, every other tool at its own. Remedies that keep failing drop below the rest, so the
-- draw moves on to anything else; a success clears the problem.
return function(check, root)
	local brain = PB.Brain
	local b = brain.New("why_t", { inf = { Prior = 0.5 }, veh = { Prior = 0.5 }, arty = { Prior = 0.5 } },
		{ ["killed:inf"] = { inf = 0.75, veh = 0.75 } })
	check(b.Problem and brain.New and true, "brain why: Brain:Problem exists")
	if not b.Problem then return end
	check(b:Problem("take:A") == nil, "brain why: no failures, no problem")
	local probe = { Progress = function() return 100 end, Done = function() return false end, Gain = 5, Stall = 10, Expected = 10 }
	local t = b:Begin("take:A", probe, 0)
	check(t:Fail(5, "killed:inf") == "failed", "brain why: an attempt can fail with a cause")
	check(b:Problem("take:A") == "killed:inf", "brain why: the cause is the outcome's problem")
	check(b:Chance("take:A", t.Key) < 0.5, "brain why: a failure with a cause still lowers the tool's chance")
	local n = { inf = 0, veh = 0, arty = 0 }
	for _ = 1, 300 do local k = b:Pick("take:A") n[k] = n[k] + 1 end
	check(n.inf + n.veh > 3 * n.arty, "brain why: the remedies for the problem are drawn first (" .. n.inf .. "/" .. n.veh .. "/" .. n.arty .. ")")
	-- The remedies keep failing against that cause: confidence in them drops and the draw turns to something else.
	for i = 1, 6 do
		for _, k in ipairs({ "inf", "veh" }) do
			local tr = b:Begin("take:A", probe, 10 * i)
			tr.Key = k
			tr:Fail(10 * i + 1, "killed:inf")
		end
	end
	n = { inf = 0, veh = 0, arty = 0 }
	for _ = 1, 300 do local k = b:Pick("take:A") n[k] = n[k] + 1 end
	check(n.arty > n.inf and n.arty > n.veh, "brain why: failed remedies give way to the rest of the list (" .. n.inf .. "/" .. n.veh .. "/" .. n.arty .. ")")
	-- A newer cause takes over as the problem; a success clears it.
	for i = 1, 4 do b:Begin("take:A", probe, 100 + i):Fail(100 + i, "killed:at") end
	check(b:Problem("take:A") == "killed:at", "brain why: the newest repeated cause becomes the problem")
	local ok = b:Begin("take:A", { Progress = function() return 0 end, Done = function() return true end }, 200)
	check(ok:Step(201) == "done" and b:Problem("take:A") == nil, "brain why: a success clears the problem")
	check(brain.Log[1].T == 200, "brain why: every decision is logged with its time")
end
