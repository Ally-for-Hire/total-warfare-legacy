-- Graph helpers shared by the nav graph (sv_nav.lua) and the vehicle lattice (sv_vnav.lua): a binary min-heap for A*
-- and a connected-component labeler for the time-sliced builds. Both reuse their scratch arrays (no per-call tables
-- beyond the result).

PB.Graph = PB.Graph or {}
local G = PB.Graph
local math_floor = math.floor

--- A new min-heap: returns Push(size, id, f) -> size and Pop(size) -> id, size. The caller keeps the size; each heap
--- owns its arrays (upvalues, so the A* inner loop pays no table lookups).
function G.Heap()
	local heapIds, fScores = {}, {}
	local function Push(size, id, f)
		size = size + 1
		local i = size
		while i > 1 do
			local parent = math_floor(i / 2)
			if fScores[parent] <= f then break end
			heapIds[i], fScores[i] = heapIds[parent], fScores[parent]
			i = parent
		end
		heapIds[i], fScores[i] = id, f
		return size
	end
	local function Pop(size)
		local topId = heapIds[1]
		local lastId, lastF = heapIds[size], fScores[size]
		size = size - 1
		local i = 1
		while true do
			local child = i * 2
			if child > size then break end
			if child < size and fScores[child + 1] < fScores[child] then child = child + 1 end
			if fScores[child] >= lastF then break end
			heapIds[i], fScores[i] = heapIds[child], fScores[child]
			i = child
		end
		if size > 0 then heapIds[i], fScores[i] = lastId, lastF end
		return topId, size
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
				local neighbors = adj[node]
				for i = 1, #neighbors do
					local nextNode = neighbors[i]
					if not label[nextNode] and (not pass or pass(nextNode)) then
						label[nextNode] = n
						top = top + 1
						Stack[top] = nextNode
					end
				end
			end
			sizes[n] = size
			if yield then yield() end
		end
	end
	return label, n, sizes
end
