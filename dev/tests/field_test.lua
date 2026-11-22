-- The field (sv_field.lua): decaying weights on map cells, one channel per kind of event. Deposits add, every channel
-- halves over its half-life, weights are capped, faded cells are dropped, and a deposit covers its radius.
return function(check, root)
	dofile(root .. "lua/pb/sv_field.lua")
	local f = PB.Field
	f.Reset()
	local half = f.HalfOf("stuck")
	f.Deposit("stuck", 100, 100, 4, 0, 100)
	check(f.At("stuck", 100, 100, 100) == 4, "field: a deposit reads back")
	check(math.abs(f.At("stuck", 100, 100, 100 + half) - 2) < 1e-9, "field: a channel halves over its half-life")
	f.Deposit("stuck", 100, 100, 4, 0, 100 + half)
	check(math.abs(f.At("stuck", 100, 100, 100 + half) - 6) < 1e-9, "field: deposits add to what is left")
	check(f.At("stuck", 900, 100, 100) == 0 and f.At("loss:a", 100, 100, 100) == 0, "field: other places and channels are untouched")
	for _ = 1, 10 do f.Deposit("stuck", 5000, 5000, 10, 0, 100) end
	check(f.At("stuck", 5000, 5000, 100) == f.MAX, "field: weights are capped")
	f.Deposit("loss:a", 0, 0, 1, 600, 100)
	check(f.At("loss:a", 500, 0, 100) > 0 and f.At("loss:a", 0, 1000, 100) == 0, "field: a deposit covers its radius and no more")
	f.Prune(100 + 20 * f.HalfOf("loss:a"))
	check(f.Count() == 0, "field: faded cells are dropped")
	local nav = io.open(root .. "lua/pb/sv_nav.lua"):read("*a")
	check(not nav:find("PenW", 1, true), "field: the nav graph keeps no stuck memory of its own")
end
