-- Place value by time (lua/tw/sv_place.lua): what heaven writes, what a body reads, the one scale they meet on.
return function(check, root)
	local savedTW = TW
	TW = {}
	dofile(root .. "lua/tw/sv_place.lua")
	local p = TW.Place
	local inf = math.huge

	check(p.Write("red", 5, 10, 0, 60) == true, "place: a good row is kept")
	check(p.Value("red", 5, 0) == 10 and p.Value("red", 5, 59.9) == 10, "place: the row reads inside [from, to)")
	check(p.Value("red", 5, 60) == 0 and p.Value("red", 5, -1) == 0, "place: nothing at or after to, nor before from")
	check(p.Value("red", 6, 30) == 0 and p.Value("blue", 5, 30) == 0, "place: another cell or side reads 0")
	p.Write("red", 5, 4, 30, 90)
	check(p.Value("red", 5, 45) == 14 and p.Value("red", 5, 10) == 10, "place: rows that overlap in time on one cell add")

	for name, args in pairs({
		nan = { "red", 1, 0 / 0, 0, 1 }, inf = { "red", 1, inf, 0, 1 }, backwards = { "red", 1, 1, 5, 5 },
		reversed = { "red", 1, 1, 6, 5 }, noside = { "", 1, 1, 0, 1 }, numside = { 3, 1, 1, 0, 1 },
		cell0 = { "red", 0, 1, 0, 1 }, cellfrac = { "red", 1.5, 1, 0, 1 }, cellnil = { "red", nil, 1, 0, 1 },
		cellhuge = { "red", 2 ^ 40, 1, 0, 1 }, fromnan = { "red", 1, 1, 0 / 0, 1 }, toinf = { "red", 1, 1, 0, inf },
		valstr = { "red", 1, "9", 0, 1 } }) do
		check(p.Write(unpack(args, 1, 5)) == false, "place: refused input " .. name)
	end
	check(p.Count("red") == 2, "place: refused writes keep nothing")

	p.Write("red", 9, 1e9, 0, 10)
	p.Write("red", 8, -1e9, 0, 10)
	check(p.Value("red", 9, 1) == p.MAX_VALUE and p.Value("red", 8, 1) == -p.MAX_VALUE, "place: value is clamped to a named bound")

	check(p.Value(nil, 5, 1) == 0 and p.Value("red", "x", 1) == 0 and p.Value("red", 5, 0 / 0) == 0 and p.Value({}, {}, {}) == 0,
		"place: Value never errors on bad input and reads 0")

	p.Clear("blue")
	for i = 1, p.MAX_ROWS + 20 do p.Write("blue", i, 1, 0, 100) end
	check(p.Count("blue") == p.MAX_ROWS, "place: a side holds at most MAX_ROWS rows (" .. p.Count("blue") .. ")")
	check(p.Write("blue", 1, 1, 0, 100) == false, "place: a full side refuses a write")
	check(p.MAX_ROWS == 20000 and p.Count("blue") >= 1000, "place: a flood still keeps at least 1000 rows")
	p.Write("red", 3, 1, 0, 100)
	p.Prune(60)
	check(p.Value("red", 5, 70) == 4 and p.Value("red", 3, 70) == 1, "place: Prune keeps rows still running")
	check(p.Count("red") == 2 and p.Count("blue") == p.MAX_ROWS, "place: Prune drops rows that ended before t (" .. p.Count("red") .. ")")
	p.Prune(1000)
	check(p.Count("blue") == 0 and p.Count("red") == 0, "place: Prune empties a side whose rows all ended")
	p.Write("red", 1, 1, 0, 1) p.Write("blue", 1, 1, 0, 1)
	p.Clear("red")
	check(p.Value("red", 1, 0) == 0 and p.Value("blue", 1, 0) == 1, "place: Clear removes one side only")

	check(p.Sum(10, 4, 0.5, 3, 2) == 10 - 2 + 3 + 2, "place: the scale is hurtW - selfRegard*harmW + place + knowing")
	check(p.Sum() == 0 and p.Sum(nil, nil, nil, 5, nil) == 5, "place: nil terms count as 0")
	check(p.Sum(0 / 0, inf, inf, -inf, "x") == 0, "place: non-finite terms count as 0")
	check(p.Sum(0, 10, 1, 8, 0) < 0 and p.Sum(0, 10, 0, 8, 0) > 0, "place: a body with no regard for itself follows heaven, one with regard may not")
	TW = savedTW
end
