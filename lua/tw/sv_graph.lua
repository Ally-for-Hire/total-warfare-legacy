-- Graph helpers shared by the nav graph (sv_nav.lua) and the vehicle lattice (sv_vnav.lua): a binary min-heap for A*
-- and a connected-component labeler for the time-sliced builds. Both reuse their scratch arrays (no per-call tables
-- beyond the result).

TW.Graph = TW.Graph or {}
local G = TW.Graph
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

-- Pieces. A graph cut into pieces is not a map cut into islands: a short, level gap with nothing solid across it is
-- walked over by a man on foot, whatever kept the build from linking its two sides (a bank, a puddle, a kerb).
G.BRIDGE, G.BRIDGE_Z = 350, 64 -- u across and u of height a man crosses between two pieces
local CHEST, TRIES = Vector(0, 0, 48), 12 -- TRIES: blocked lines tried for one crossing before it is given up
local BridgeTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }

--- The piece Label joined Piece into (Into: the second result of G.Bridges).
function G.PieceOf(into, piece)
	while into[piece] do piece = into[piece] end
	return piece
end

--- The crossings between the pieces of nodes 1..Count (Pos[n], Piece[n]): a list of { a, b } node pairs, and Into, which
--- piece each joined piece went into (G.PieceOf). Edge(n) (optional): only these nodes are looked at. Every: the shortest
--- crossing in each BRIDGE-wide square, so a long border has many; else one a pair of pieces, which is enough to say they
--- are joined. Yield (optional) runs once a node.
function G.Bridges(count, pos, piece, edge, every, yield)
	local into, cells, best, tries, found = {}, {}, {}, {}, {}
	local size = G.BRIDGE
	for i = 1, count do
		local p = pos[i]
		if p and (not edge or edge(i)) then
			local cx, cy = math_floor(p.x / size), math_floor(p.y / size)
			local here = cx * 65536 + cy
			for x = cx - 1, cx + 1 do -- the nodes already filed: each pair is met once
				for y = cy - 1, cy + 1 do
					for _, j in ipairs(cells[x * 65536 + y] or {}) do
						local q = pos[j]
						local far = (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2
						if piece[i] ~= piece[j] and math.abs(p.z - q.z) <= G.BRIDGE_Z and far <= size * size then
							local a, b = G.PieceOf(into, piece[i]), G.PieceOf(into, piece[j])
							local from, to = every and piece[i] or a, every and piece[j] or b
							local key = math.min(from, to) * 100000 + math.max(from, to)
							if every then key = key .. ":" .. here end
							if (every or a ~= b) and far < (best[key] or math.huge) and (tries[key] or 0) < TRIES then
								BridgeTr.start, BridgeTr.endpos = p + CHEST, q + CHEST
								util.TraceLine(BridgeTr)
								if BridgeTr.output.Hit then tries[key] = (tries[key] or 0) + 1
								else
									best[key], found[key] = far, { i, j }
									if a ~= b then into[a] = b end
								end
							end
						end
					end
				end
			end
			cells[here] = cells[here] or {}
			table.insert(cells[here], i)
			if yield then yield() end
		end
	end
	local list = {}
	for _, pair in pairs(found) do list[#list + 1] = pair end
	table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	return list, into
end
