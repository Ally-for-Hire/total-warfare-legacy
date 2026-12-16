-- The dispatcher (sv_cascade.lua): later and never inside the raiser, nearest a player first, a time budget at any tick
-- rate, cooldowns, a depth limit that ends loops, the chain log, errors that stay inside, no hook and no cost while idle.
return function(check, root)
	local keep = { TW = TW, SERVER = SERVER, CurTime = CurTime, SysTime = SysTime, hook = hook, engine = engine,
		player = player, ErrorNoHalt = ErrorNoHalt }
	local clock, wall, interval = 100, 0, 1 / 33
	local hooks, humans, errors = {}, {}, {}
	TW, SERVER = {}, true
	CurTime, SysTime = function() return clock end, function() return wall end
	hook = { Add = function(name, id, fn) hooks[name] = hooks[name] or {} hooks[name][id] = fn end,
		Remove = function(name, id) if hooks[name] then hooks[name][id] = nil end end }
	local keepHas = table.HasValue
	table.HasValue = table.HasValue or function(list, value) for _, v in ipairs(list) do if v == value then return true end end return false end
	engine = { TickInterval = function() return interval end }
	player = { GetHumans = function() return humans end }
	ErrorNoHalt = function(text) errors[#errors + 1] = text end
	dofile(root .. "lua/tw/sv_cascade.lua")
	local c = TW.Cascade
	local function Armed() return hooks.Tick ~= nil and hooks.Tick.TW_Cascade ~= nil end
	local function Tick() if Armed() then hooks.Tick.TW_Cascade() end end
	check(not Armed(), "cascade: with nothing queued there is no hook at all")

	local seen = {}
	c.On("a", "note", function(ev) seen[#seen + 1] = ev.Key return true end)
	c.Raise("a", { Key = "one" })
	check(#seen == 0 and Armed(), "cascade: nothing runs inside the raise")
	Tick()
	check(#seen == 1 and not Armed(), "cascade: it runs on the next tick, and the hook goes")
	c.Raise("a", { Key = "late" }, 2)
	Tick()
	check(#seen == 1, "cascade: a delayed step waits")
	clock = clock + 2
	Tick()
	check(seen[2] == "late", "cascade: and then runs")

	humans = { { GetPos = function() return { x = 1000, y = 0, z = 0 } end } }
	seen = {}
	c.Raise("a", { Key = "far", Pos = { x = -5000, y = 0, z = 0 } })
	c.Raise("a", { Key = "near", Pos = { x = 900, y = 0, z = 0 } })
	Tick()
	check(seen[1] == "near" and seen[2] == "far", "cascade: nearest a player first")

	-- Each step costs 1 ms of wall time: the budget is a share of the tick's length, so a slower tick rate takes more.
	c.On("work", "slow", function() wall = wall + 0.001 return true end)
	local function Handled(rate)
		interval = 1 / rate
		for i = 1, 10 do c.Raise("work", { Key = i }) end
		local before = #c.Waiting
		Tick()
		local done = before - #c.Waiting
		while #c.Waiting > 0 do Tick() end
		return done
	end
	local at33, at66 = Handled(33), Handled(66)
	check(at33 == 2 and at66 == 1, "cascade: a time budget, not a count of ticks (" .. at33 .. " at 33, " .. at66 .. " at 66)")
	c.SHARE, interval = 0, 1 / 33
	c.Raise("work", { Key = 1 }) c.Raise("work", { Key = 2 })
	Tick()
	check(#c.Waiting == 1, "cascade: one step goes through even with no budget")
	while #c.Waiting > 0 do Tick() end
	c.SHARE = 0.05

	local ran = 0
	c.On("b", "once", function() ran = ran + 1 return true end, 5)
	local squad = {}
	c.Raise("b", { Key = squad }) c.Raise("b", { Key = squad }) c.Raise("b", { Key = {} })
	Tick() Tick()
	check(ran == 2, "cascade: the same subject once per cooldown, another subject at once")
	clock = clock + 6
	c.Raise("b", { Key = squad })
	Tick()
	check(ran == 3, "cascade: and again after it")

	-- A causes B causes A: the depth limit ends it.
	local loops, last = 0, nil
	c.On("ping", "p", function(ev) loops = loops + 1 last = c.Raise("pong", ev) or last return true end)
	c.On("pong", "p", function(ev) loops = loops + 1 last = c.Raise("ping", ev) or last return true end)
	c.Raise("ping", { Key = "loop" })
	for _ = 1, 40 do Tick() end
	check(loops == c.DEPTH and #c.Waiting == 0, "cascade: a loop stops at the depth limit (" .. loops .. " steps)")
	check(c.Dropped.Depth == 1 and errors[#errors]:find("depth", 1, true) ~= nil, "cascade: and says so")
	local chain = c.Why(last)
	check(#chain == c.DEPTH and chain[1].Kind == "ping" and chain[2].Kind == "pong" and chain[2].Cause == chain[1].Id
		and chain[1].By[1] == "p", "cascade: the chain log names each step, its cause and who acted")

	local after = 0
	c.On("c", "bad", function() error("boom") end)
	c.On("c", "good", function() after = after + 1 end)
	local said = #errors
	c.Raise("c", {}) c.Raise("c", {})
	Tick() Tick()
	check(after == 2 and #errors == said + 1, "cascade: a listener that throws stops nothing and is reported once")
	c.Raise("a", { Key = "bad pos", Pos = true })
	local ok = pcall(Tick)
	check(ok and c.Current == nil, "cascade: a broken event cannot throw out of the tick")
	c.Waiting = {}

	c.Raise("a", { Key = "stale" })
	clock = clock + c.LIFE + 1
	seen = {}
	Tick()
	check(#seen == 0 and c.Dropped.Old == 1, "cascade: old news is dropped")
	for i = 1, c.QUEUE + 3 do c.Raise("a", { Key = i }) end
	check(#c.Waiting == c.QUEUE and c.Dropped.Full == 3, "cascade: the queue is bounded")
	c.Waiting = {}

	-- A state that lasts is one step handled again, not a longer chain.
	local held, first = 0, nil
	c.On("fire", "hold", function() held = held + 1 if held < 20 then c.Again(0.25) end return true end)
	first = c.Raise("fire", { Key = "squad" })
	for _ = 1, 40 do Tick() clock = clock + 0.25 end
	check(held == 20 and not Armed() and #c.Why(first) == 1 and #c.Why(first)[1].By == 1,
		"cascade: a lasting step runs until it ends (" .. held .. "), then nothing is left")
	held = 0
	c.Raise("fire", { Key = "other" })
	Tick()
	clock = clock + c.LIFE * 3
	Tick()
	check(held == 2, "cascade: a long hitch does not lose a lasting step")
	c.Waiting = {}

	c.On("a", "note", function(ev) seen[#seen + 1] = "new " .. ev.Key return true end)
	c.Raise("a", { Key = "x" })
	Tick()
	check(#seen == 1 and seen[1] == "new x", "cascade: the same name again replaces its listener")

	TW, SERVER, CurTime, SysTime, hook = keep.TW, keep.SERVER, keep.CurTime, keep.SysTime, keep.hook
	engine, player, ErrorNoHalt, table.HasValue = keep.engine, keep.player, keep.ErrorNoHalt, keepHas
end
