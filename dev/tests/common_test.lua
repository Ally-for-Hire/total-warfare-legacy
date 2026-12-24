-- sh_common.lua: the clock, the number check, the files, the least of a list and a player's request.
return function(check, root)
	local saved = { TW, timer, file, util, concommand, CurTime, IsValid, Color }
	local on, timers, disk, made, commands, told = true, {}, {}, {}, {}, {}
	TW = { CV = { Enabled = { GetBool = function() return on end } }, NotifyPlayer = function(_, text, col) told[#told + 1] = { text, col } end }
	timer = { Create = function(name, dt, reps, fn) timers[name] = { dt, reps, fn } end }
	file = { CreateDir = function(d) made[d] = true end, Write = function(p, d) disk[p] = d end, Read = function(p) return disk[p] end }
	util = { TableToJSON = function(t) return "json " .. t.N end, JSONToTable = function(s) return s:sub(1, 5) == "json " and { N = s:sub(6) } or nil end }
	concommand = { Add = function(name, fn, _, help) commands[name] = { fn, help } end }
	CurTime, IsValid, Color = function() return 7 end, function(e) return e ~= nil end, function(r) return r end
	dofile(root .. "lua/tw/sh_common.lua")

	local huge = math.huge
	check(TW.Finite(-3.5) and not TW.Finite(0 / 0) and not TW.Finite(huge) and not TW.Finite(-huge) and not TW.Finite("1") and not TW.Finite(nil), "common: only a real number is finite")

	local ran
	TW.Every("TW_X", 2, function(now) ran = now end)
	timers.TW_X[3]()
	check(timers.TW_X[1] == 2 and timers.TW_X[2] == 0 and ran == 7, "common: a clock repeats and hands over the time")
	on, ran = false, nil timers.TW_X[3]()
	check(ran == nil, "common: a clock does nothing while TW is off")
	check(not pcall(TW.Every, "TW_Y", 1, nil), "common: a clock with nothing to run is an error at once, not every tick")

	TW.SaveFile("a/b/c.json", { N = "5" })
	check(made["a/b"] and TW.LoadFile("a/b/c.json", 100).N == "5", "common: a file is saved in its folder and read back")
	disk.bad, disk.empty = "nonsense", ""
	check(not TW.LoadFile("none", 100) and not TW.LoadFile("bad", 100) and not TW.LoadFile("empty", 100) and not TW.LoadFile("a/b/c.json", 6), "common: a missing, broken, empty or oversized file is nil")

	local asked, list = 0, { { D = 5 }, { D = 2, Bad = true }, { D = 3 }, { D = 3 }, {}, { D = 9 } }
	local function D(e) return e.D end
	local best, cost = TW.Least(list, D, nil, function(e) asked = asked + 1 return not e.Bad end)
	check(best == list[3] and cost == 3, "common: the least that passes, the first of equals")
	check(asked == 3, "common: the costly test is asked only of an entry that would win (" .. asked .. ")")
	check(TW.Least(list, D, 2) == nil and TW.Least({}, D) == nil and TW.Least(list, function(e) return e.D and -e.D end) == list[6], "common: the bound is not included; negated it finds the most")

	TW.Ask("tw_x", "Help.", function(_, args) if args[1] then return true, "done" end return false, args.Why end)
	commands.tw_x[1]({}, nil, { "1" }) commands.tw_x[1]({}, nil, { Why = "no" }) commands.tw_x[1]({}, nil, {}) commands.tw_x[1](nil, nil, { "1" })
	check(#told == 2 and told[1][1] == "done" and told[1][2] == 130 and told[2][1] == "no" and told[2][2] == 255 and commands.tw_x[2] == "Help.", "common: a request answers green or red, or not at all, and never to the console")
	TW, timer, file, util, concommand, CurTime, IsValid, Color = unpack(saved, 1, 8)
end
