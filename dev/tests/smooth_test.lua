-- The smoothness probe (lua/tw/dev/sv_smooth.lua): which tick gaps are TW-caused, outside TW or the harness's, own-time
-- accounting of wrapped callbacks, vehicle-spawn marking, and that it stays silent without its config file.
return function(check, root)
	local keep = { TW = TW, SERVER = SERVER, SysTime = SysTime, CurTime = CurTime, hook = hook, timer = timer, util = util, file = file,
		TW_Smooth = TW_Smooth, debug = debug }
	local clock, written, cfgText = 0, nil, '{"limit_ms":50}'
	local hooks = {}
	SERVER, TW = true, {}
	SysTime, CurTime = function() return clock end, function() return clock end
	hook = { Add = function(event, id, fn) hooks[event] = hooks[event] or {} hooks[event][id] = fn end }
	timer = { Create = function() end, Simple = function() end }
	util = { JSONToTable = function(text) return text ~= "" and { limit_ms = tonumber(text:match("%d+")) } or nil end,
		TableToJSON = function(t) written = t return "{}" end }
	file = { Read = function() return cfgText end, Write = function() end }
	print = print
	TW_Smooth = nil
	cfgText = ""
	dofile(root .. "lua/tw/dev/sv_smooth.lua")
	check(TW_Smooth == nil, "smooth: without its config file the probe loads nothing")
	cfgText = '{"limit_ms":50}'
	dofile(root .. "lua/tw/dev/sv_smooth.lua")
	local s = TW_Smooth
	check(s ~= nil and s.Limit == 50, "smooth: the limit comes from the config file")

	local function Parts(...) local p = {} for _, v in ipairs({ ... }) do p[v[1]] = { Ms = v[2], Owner = v[3] } end return p end
	check(s.Classify(50, 50, Parts({ "a", 50, "tw" })) == nil, "smooth: a gap at the limit is not a stall")
	local class, cause = s.Classify(80, 50, Parts({ "hook Tick/TW_Jobs", 60, "tw" }, { "hook Tick/TW_Cascade", 5, "tw" }))
	check(class == "tw" and cause == "hook Tick/TW_Jobs", "smooth: 80 ms with 65 ms in TW is TW's, named by its costliest callback")
	class, cause = s.Classify(90, 50, Parts({ "hook Tick/TW_Jobs", 20, "tw" }))
	check(class == "outside" and cause:find("outside TW", 1, true), "smooth: 90 ms with 20 ms in TW stays over without it: outside TW")
	class = s.Classify(120, 50, Parts({ "hook Tick/TW_Jobs", 30, "tw" }, { "hook Think/TWTest", 40, "harness" }))
	check(class == "outside", "smooth: removing only one of TW or the harness leaves it over: outside")
	class, cause = s.Classify(80, 50, Parts({ "hook Think/TWTest", 40, "harness" }, { "x", 3, "tw" }))
	check(class == "harness" and cause == "hook Think/TWTest", "smooth: the probe's own time was needed for the stall: harness")
	class = s.Classify(80, 50, Parts({ "x", 30, "tw" }, { "y", 20, "harness" }, { "z", 1, "tw" }))
	check(class == "tw", "smooth: removing TW's 31 ms leaves exactly the limit: TW's")
	check(s.Owner("addons/total_warfare/lua/tw/sv_tick.lua") == "tw" and s.Owner("addons/total_warfare/lua/tw/dev/sv_live.lua") == "harness"
		and s.Owner("lua/autorun/server/tw_selftest.lua") == "harness" and s.Owner("addons/acf-3/lua/acf/x.lua") == nil and s.Owner(nil) == nil,
		"smooth: source files are TW's, the harness's or another addon's")

	-- Own time: a wrapped callback charged without the wrapped callbacks it calls; errors pass through.
	local inner = s.Wrap("inner", "tw", function(x) clock = clock + 0.030 return x, 2 end)
	local outer = s.Wrap("outer", "tw", function() clock = clock + 0.010 local a, b = inner(7) return a, b end)
	s.Tick()                         -- first call only starts the clock
	outer()
	clock = clock + 0.020            -- 20 ms nobody accounts for
	local a, b = outer()
	check(a == 7 and b == 2, "smooth: a wrapped callback returns what it returned")
	clock = clock + 0.001
	s.Tick()
	check(s.Over.tw == 1 and s.Over.outside == 0 and s.Ticks == 1, "smooth: a gap of 101 ms with 80 ms in TW is one TW stall")
	local event = s.Events[1]
	check(event.Class == "tw" and event.Cause == "inner" and event.Top[1].Ms == 60 and event.Top[2].Name == "outer" and event.Top[2].Ms == 20,
		"smooth: inner 60 ms and outer 20 ms (own time, not nested)")
	check(s.WorstMs > 100 and s.WorstMs < 102, "smooth: the worst gap is kept")

	-- A quiet gap adds nothing; the next gap starts clean.
	clock = clock + 0.0152
	s.Tick()
	check(s.Ticks == 2 and s.Over.tw == 1 and #s.Events == 1, "smooth: a 15 ms gap is not an event and holds no earlier cost")

	-- Vehicle spawn: a long gap while a paste is active is marked, whoever caused it.
	TW.Paste = { Active = { Ticks = 4, WorstEntClass = "acf_gun", WorstEntMs = 30 } }
	s.Tick()
	clock = clock + 0.200
	s.Tick()
	local last = s.Events[#s.Events]
	check(s.SpawnOver == 1 and last.Class == "outside" and last.VehicleSpawn and last.VehicleSpawn.WorstPart == "acf_gun",
		"smooth: 200 ms with nothing in TW during a paste is an outside stall marked as a vehicle-spawn stall")
	TW.Paste.Active = nil
	clock = clock + 0.200
	s.Tick()
	check(s.SpawnOver == 2, "smooth: the tick in which a paste ended still counts as during it")
	clock = clock + 0.200
	s.Tick()
	check(s.SpawnOver == 2 and s.Over.outside == 3, "smooth: after the paste the same stall is no spawn stall")
	local rep = s.Report()
	check(rep.tw_over == 1 and rep.outside_over == 3 and rep.over_total == 4 and rep.spawn_over == 2 and rep.limit_ms == 50,
		"smooth: the report carries the counts the verdict reads")

	-- A long war: the record is bounded by the number of distinct causes, not by time. 500 TW stalls over 1200 s from three
	-- causes, three outside stalls and one TW stall from a cause seen once, late.
	local function Probe()
		dofile(root .. "lua/tw/dev/sv_smooth.lua")
		local p = TW_Smooth
		clock = 0
		p.Tick()
		return p
	end
	local function Advance(p, to) -- quiet ticks of 40 ms up to `to`
		while clock + 0.04 < to do clock = clock + 0.04 p.Tick() end
		clock = to
	end
	local function Stall(p, at, ms, name, owner) -- a gap of exactly `ms`, `name` of `owner` holding all of it when given
		Advance(p, at)
		p.Tick()
		if name then p.Wrap(name, owner, function() clock = clock + ms / 1000 end)() else clock = clock + ms / 1000 end
		p.Tick()
	end
	local function Find(rep, class, cause)
		for _, row in ipairs(rep.causes or {}) do if row.class == class and row.cause == cause then return row end end
	end
	local war = Probe()
	local plan, want = {}, {}
	for k = 0, 499 do
		local cause = "hook Tick/TW_Cause" .. (k % 3)
		plan[#plan + 1] = { at = 5 + k * 2.39, ms = 55 + (k * 7) % 23 + k * 0.001, name = cause, owner = "tw" }
	end
	plan[#plan + 1] = { at = 300.01, ms = 140, class = "outside" }
	plan[#plan + 1] = { at = 600.01, ms = 90, class = "outside" }
	plan[#plan + 1] = { at = 1100.01, ms = 210, class = "outside" }
	plan[#plan + 1] = { at = 1150.01, ms = 75, name = "timer TW_Once", owner = "tw" }
	table.sort(plan, function(a, b) return a.at < b.at end)
	for _, st in ipairs(plan) do
		local key = (st.class or "tw") .. "|" .. (st.name or "outside TW")
		local row = want[key] or { n = 0, worst = 0, total = 0 }
		want[key] = row
		row.n, row.total = row.n + 1, row.total + st.ms
		local stop = st.at + st.ms / 1000 -- a stall is stamped when its gap closes
		if st.ms > row.worst then row.worst, row.worstAt = st.ms, stop end
		row.first = row.first or stop
		row.last = stop
		Stall(war, st.at, st.ms, st.name, st.owner)
	end
	local rep = war.Report()
	check(rep.tw_over == 501 and rep.outside_over == 3 and rep.over_total == 504, "smooth: the war's counts are exact (501 TW, 3 outside)")
	local near = function(a, b) return a and math.abs(a - b) < 0.06 end
	for k = 0, 2 do
		local name = "hook Tick/TW_Cause" .. k
		local row, w = Find(rep, "tw", name), want["tw|" .. name]
		check(row and row.count == w.n and near(row.worst_ms, w.worst) and near(row.total_ms, w.total) and near(row.first_t, w.first)
			and near(row.last_t, w.last) and near(row.worst_t, w.worstAt),
			"smooth: cause " .. name .. " keeps its count, worst, total, first, last and worst T across 1200 s")
	end
	local out = Find(rep, "outside", "outside TW")
	local w = want["outside|outside TW"]
	check(out and out.count == 3 and near(out.worst_ms, 210) and near(out.worst_t, 1100.22) and near(out.first_t, 300.15) and near(out.last_t, 1100.22)
		and near(out.total_ms, w.total), "smooth: the three outside stalls (300, 600, 1100 s) stay one outside cause")
	local once = Find(rep, "tw", "timer TW_Once")
	check(once and once.count == 1 and near(once.last_t, 1150.085) and near(once.worst_ms, 75), "smooth: the unique cause at 1150 s is present")
	check(Find(rep, "tw", "outside TW") == nil and Find(rep, "outside", "hook Tick/TW_Cause0") == nil, "smooth: outside stalls never carry a TW cause and the reverse")
	local sum = 0
	for _, row in ipairs(rep.causes) do sum = sum + row.count end
	check(sum == rep.over_total and #rep.causes == 5, "smooth: the causes' counts add up to every stall fed, in five causes")
	check(#rep.events <= war.KEEP, "smooth: the event list stays bounded")
	local seenWorst = false
	for _, e in ipairs(rep.events) do if e.T > 1099 and e.T < 1101 and e.Class == "outside" then seenWorst = true end end
	check(seenWorst, "smooth: the kept events are the worst ones, not the first ones")
	for i = 2, #rep.events do
		if rep.events[i].T < rep.events[i - 1].T then seenWorst = false end
	end
	check(seenWorst, "smooth: the kept events are listed in time order")

	-- Many distinct causes: the record stays bounded, the overflow is folded per class and counted, and nothing is lost.
	local many = Probe()
	local fed, foldedWant = 0, { tw = 0, harness = 0 }
	for i = 1, 10000 do
		local cls = i % 10 == 0 and "harness" or "tw"
		Stall(many, clock + 1, 60, "timer.Simple f" .. i .. ".lua:" .. i, cls)
		fed = fed + 1
	end
	for i = 1, 40 do Stall(many, clock + 1, 100 + i) fed = fed + 1 end
	local big = many.Report()
	local rows, total, others = #big.causes, 0, {}
	for _, row in ipairs(big.causes) do
		total = total + row.count
		if row.cause == "other" then others[row.class] = row end
	end
	check(rows <= many.MaxCauses + 3, "smooth: 10000 distinct causes keep at most " .. many.MaxCauses .. " rows plus one other row per class (" .. rows .. ")")
	check(total == fed and total == big.over_total, "smooth: folding loses no stall: the counts still sum to " .. fed)
	check(others.tw and others.tw.count > 0 and others.harness and others.harness.count > 0 and others.tw.folded and others.tw.worst_ms >= 60,
		"smooth: each class that overflowed has its own counted other row")
	local outsideOnly = Find(big, "outside", "outside TW")
	check(outsideOnly and outsideOnly.count == 40 and others.outside == nil, "smooth: outside stalls of every length are one cause and never overflow")
	check(#big.events <= many.KEEP and big.events_dropped == fed - #big.events, "smooth: events held plus dropped equals every stall")

	for k, v in pairs(keep) do _G[k] = v end
	TW_Smooth = keep.TW_Smooth
end
