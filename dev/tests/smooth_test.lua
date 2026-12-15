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

	for k, v in pairs(keep) do _G[k] = v end
	TW_Smooth = keep.TW_Smooth
end
