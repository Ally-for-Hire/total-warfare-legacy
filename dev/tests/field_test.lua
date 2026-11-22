-- The field (sv_field.lua): decaying weights on nav nodes, one channel per kind of event. Events add, every channel
-- halves over its half-life, weights are capped, and faded nodes are dropped.
return function(check, root)
	dofile(root .. "lua/pb/sv_field.lua")
	local f = PB.Field
	f.Reset()
	f.Add("stuck", 7, 4, 100)
	check(f.Get("stuck", 7, 100) == 4, "field: a deposit reads back")
	check(math.abs(f.Get("stuck", 7, 100 + f.HalfOf("stuck")) - 2) < 1e-9, "field: a channel halves over its half-life")
	f.Add("stuck", 7, 4, 100 + f.HalfOf("stuck"))
	check(math.abs(f.Get("stuck", 7, 100 + f.HalfOf("stuck")) - 6) < 1e-9, "field: deposits add to what is left")
	check(f.Get("stuck", 8, 100) == 0 and f.Get("loss:a", 7, 100) == 0, "field: other nodes and channels are untouched")
	for _ = 1, 10 do f.Add("stuck", 9, 10, 100) end
	check(f.Get("stuck", 9, 100) == f.MAX, "field: weights are capped")
	f.Prune(100 + 20 * f.HalfOf("stuck"))
	check(f.Count() == 0, "field: faded nodes are dropped")
	local nav = io.open(root .. "lua/pb/sv_nav.lua"):read("*a")
	check(not nav:find("PenW", 1, true), "field: the nav graph keeps no stuck memory of its own")
end
