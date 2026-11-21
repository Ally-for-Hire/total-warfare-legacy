-- Graph helpers shared by the nav graph (sv_nav.lua) and the vehicle lattice (sv_vnav.lua): a binary min-heap for A*
-- and a connected-component labeler for the time-sliced builds. Both reuse their scratch arrays (no per-call tables
-- beyond the result).

PB.Graph = PB.Graph or {}
local G = PB.Graph
local math_floor = math.floor

--- A new min-heap: returns Push(size, id, f) -> size and Pop(size) -> id, size. The caller keeps the size; each heap
--- owns its arrays (upvalues, so the A* inner loop pays no table lookups).
function G.Heap()
	local ids, fs = {}, {}
	local function Push(size, id, f)
		size = size + 1
		local i = size
		while i > 1 do
			local p = math_floor(i / 2)
			if fs[p] <= f then break end
			ids[i], fs[i] = ids[p], fs[p]
			i = p
		end
		ids[i], fs[i] = id, f
		return size
	end
	local function Pop(size)
		local top = ids[1]
		local lastId, lastF = ids[size], fs[size]
		size = size - 1
		local i = 1
		while true do
			local c = i * 2
			if c > size then break end
			if c < size and fs[c + 1] < fs[c] then c = c + 1 end
			if fs[c] >= lastF then break end
			ids[i], fs[i] = ids[c], fs[c]
			i = c
		end
		if size > 0 then ids[i], fs[i] = lastId, lastF end
		return top, size
	end
	return Push, Pop
end

local Stack = {}
--- Labels the connected components of nodes 1..Count (Adj[n] = neighbour list). Pass(n) (optional) refuses a node: it
--- stays unlabelled and links nothing. Yield (optional) runs once per component. Returns label[n], the number of
--- components and sizes[label].
function G.Label(adj, count, pass, yield)
	local label, sizes, n = {}, {}, 0
	for start = 1, count do
		if not label[start] and (not pass or pass(start)) then
			n = n + 1
			label[start] = n
			local top, size = 1, 0
			Stack[1] = start
			while top > 0 do
				local node = Stack[top]
				Stack[top] = nil
				top, size = top - 1, size + 1
				local l = adj[node]
				for i = 1, #l do
					local m = l[i]
					if not label[m] and (not pass or pass(m)) then
						label[m] = n
						top = top + 1
						Stack[top] = m
					end
				end
			end
			sizes[n] = size
			if yield then yield() end
		end
	end
	return label, n, sizes
end
