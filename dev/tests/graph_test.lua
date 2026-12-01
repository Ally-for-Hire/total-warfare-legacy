-- Shared graph helpers (owner STATE 155, review P1-9; sv_graph.lua): one binary heap and one connected-component labeler
-- for the nav graph (sv_nav.lua: components, dry pieces, largest share) and the vehicle lattice search (sv_vnav.lua).
return function(check, root)
	dofile(root .. "lua/tw/sv_graph.lua")
	local g = TW.Graph
	local push, pop = g.Heap()
	local push2, pop2 = g.Heap()
	local size = 0
	for _, f in ipairs({ 5, 1, 9, 3, 7, 2 }) do size = push(size, "n" .. f, f) end
	local size2 = push2(0, "other", 0)
	local got = {}
	while size > 0 do
		local id
		id, size = pop(size)
		got[#got + 1] = id
	end
	check(table.concat(got, ",") == "n1,n2,n3,n5,n7,n9", "graph: the heap pops lowest cost first (" .. table.concat(got, ",") .. ")")
	check(size2 == 1 and pop2(size2) == "other", "graph: each heap keeps its own entries")

	-- 1-2-3 joined, 4 alone, 5-6 joined through water node 6 only
	local adj = { { 2 }, { 1, 3 }, { 2 }, {}, { 6 }, { 5 } }
	local yields = 0
	local label, n, sizes = g.Label(adj, 6, nil, function() yields = yields + 1 end)
	check(n == 3 and label[1] == label[3] and label[1] ~= label[4] and label[5] == label[6], "graph: connected components are labelled")
	check(sizes[label[1]] == 3 and sizes[label[4]] == 1, "graph: with their sizes")
	check(yields == 3, "graph: yields once per component (time-sliced builds)")
	local water = { [6] = true }
	local dry, dn = g.Label(adj, 6, function(i) return not water[i] end)
	check(dn == 3 and dry[6] == nil and dry[5] ~= nil, "graph: a node the pass test refuses is unlabelled and joins nothing")
end
