-- The atlas, part one: what a map is, read from its shape alone (dev/docs/ATLAS.md). A height grid seen from the sky
-- goes in; named places, their territories and which of them touch come out. Pure and deterministic: the same ground
-- gives the same places and names on every machine. No engine calls; sv_atlas.lua supplies the grid.
TW = TW or {}
local A = TW.Atlas or {}
TW.Atlas = A

A.VERSION, A.CELLS, A.MIN_PLACES, A.MAX_PLACES = 1, 96, 7, 13
-- The sheet, the asking for it, and the name of the ground underfoot: both realms read these.
A.NET, A.ASK, A.HERE = "tw_atlas", "tw_atlas_ask", "tw_atlas_here"

local floor, ceil, sqrt, abs, max, min = math.floor, math.ceil, math.sqrt, math.abs, math.max, math.min

-- Deterministic chance ------------------------------------------------------------------------------------------------

--- A generator of numbers in [0, 1) from a seed (Park-Miller: exact in doubles on every platform).
function A.Rand(seed)
	local s = floor(abs(seed or 1)) % 2147483646 + 1
	local function Next()
		s = s * 16807 % 2147483647
		return (s - 1) / 2147483646
	end
	Next() Next()
	return Next
end

function A.Hash(text)
	local h = 5381
	for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483629 end
	return h
end

local function Pick(list, rand) return list[min(#list, floor(rand() * #list) + 1)] end
A.Pick = Pick

-- The grid ------------------------------------------------------------------------------------------------------------
-- Cells are numbered row by row from the south-west: i = y * W + x + 1. Z[i] is the ground seen from the sky (false:
-- none), Wet[i] is true where that surface is water.

function A.Grid(w, h, cell, minx, miny)
	return { W = w, H = h, Cell = cell, MinX = minx, MinY = miny, Z = {}, Wet = {} }
end

function A.Index(g, x, y)
	if x < 0 or y < 0 or x >= g.W or y >= g.H then return nil end
	return y * g.W + x + 1
end

function A.CellPos(g, i)
	local x, y = (i - 1) % g.W, floor((i - 1) / g.W)
	return g.MinX + (x + 0.5) * g.Cell, g.MinY + (y + 0.5) * g.Cell, x, y
end

function A.CellOf(g, wx, wy)
	return A.Index(g, floor((wx - g.MinX) / g.Cell), floor((wy - g.MinY) / g.Cell))
end

-- The rise a person manages between neighbouring cells: a walkable slope, or a step and a climb.
function A.Climb(g) return max(56, g.Cell * 0.7) end

local NEIGHBOURS = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 }, { 1, 1, 1.41421 }, { -1, 1, 1.41421 }, { 1, -1, 1.41421 }, { -1, -1, 1.41421 } }

--- The effort of one step: distance, far dearer up a face a person cannot climb and across water. One rule for every
--- map, so a building's roof is simply very far away and a lake is a long way round, with nothing named.
function A.StepCost(g, i, j, len)
	local a, b = g.Z[i], g.Z[j]
	if not a or not b then return nil end
	local steep = abs(b - a) / A.Climb(g)
	local cost = len * (1 + (steep > 1 and 40 * steep * steep or steep * steep))
	if g.Wet[j] then cost = cost * 6 end
	return cost
end

-- Binary heap of (key, value).
local function Push(heap, key, value)
	local n = #heap + 1
	while n > 1 do
		local parent = floor(n / 2)
		if heap[parent][1] <= key then break end
		heap[n], n = heap[parent], parent
	end
	heap[n] = { key, value }
end

local function Pop(heap)
	local top, last = heap[1], table.remove(heap)
	local n = #heap
	if n == 0 then return top end
	local i = 1
	while true do
		local c = i * 2
		if c > n then break end
		if c < n and heap[c + 1][1] < heap[c][1] then c = c + 1 end
		if heap[c][1] >= last[1] then break end
		heap[i], i = heap[c], c
	end
	heap[i] = last
	return top
end

--- Walking effort from every source at once. Returns dist and, for each cell reached, the number of the nearest source.
function A.Spread(g, sources)
	local dist, owner, heap = {}, {}, {}
	for n, i in ipairs(sources) do
		dist[i], owner[i] = 0, n
		Push(heap, 0, i)
	end
	while #heap > 0 do
		if A.Yield then A.Yield() end
		local top = Pop(heap)
		local d, i = top[1], top[2]
		if d <= dist[i] then
			local x, y = (i - 1) % g.W, floor((i - 1) / g.W)
			for _, s in ipairs(NEIGHBOURS) do
				local j = A.Index(g, x + s[1], y + s[2])
				local cost = j and A.StepCost(g, i, j, s[3])
				if cost and (not dist[j] or d + cost < dist[j]) then
					dist[j], owner[j] = d + cost, owner[i]
					Push(heap, d + cost, j)
				end
			end
		end
	end
	return dist, owner
end

--- The largest body of cells joined by steps a person can make on dry ground: where a war can be fought on foot.
function A.Walkable(g)
	local seen, best = {}, {}
	local climb = A.Climb(g)
	for start = 1, g.W * g.H do
		if g.Z[start] and not g.Wet[start] and not seen[start] then
			local body, head = { start }, 1
			seen[start] = true
			while head <= #body do
				local i = body[head]
				head = head + 1
				local x, y = (i - 1) % g.W, floor((i - 1) / g.W)
				for _, s in ipairs(NEIGHBOURS) do
					local j = A.Index(g, x + s[1], y + s[2])
					if j and not seen[j] and g.Z[j] and not g.Wet[j] and abs(g.Z[j] - g.Z[i]) <= climb then
						seen[j] = true
						body[#body + 1] = j
					end
				end
			end
			if #body > #best then best = body end
		end
	end
	local set = {}
	for _, i in ipairs(best) do set[i] = true end
	return set, best
end

-- What a spot is ------------------------------------------------------------------------------------------------------

-- How much each kind of ground helps whoever holds it.
A.DEFENCE = { heights = 0.5, tower = 0.45, pass = 0.4, shore = 0.15, hollow = 0, field = 0 }

local NOUNS = {
	heights = { "Ridge", "Crown", "Heights", "Rise", "Shoulder" },
	tower = { "Watch", "Keep", "Bastion", "Tower", "Bulwark" },
	pass = { "Gate", "Stair", "Narrows", "Passage", "Throat" },
	shore = { "Shore", "Ford", "Landing", "Strand", "Reach" },
	hollow = { "Hollow", "Cut", "Basin", "Sink", "Well" },
	field = { "Field", "Yard", "Common", "Flats", "Green" },
}
local DESCRIBE = { "Grey", "Salt", "Mercy", "Widow's", "Iron", "Cold", "Lantern", "Quiet", "Ninth", "Rusted", "Black", "Pale",
	"Long", "Drowned", "Saint's", "Burnt", "Crow", "Amber", "Hunger", "Sorrow", "Founders'", "Glass", "Winter", "Orphan" }

-- Scores every walkable cell by how strongly it shows each kind of ground.
local function Scores(g, walk, cells)
	local climb, out = A.Climb(g), {}
	-- summed heights, so the lie of the land round a cell costs four lookups
	local sum, count = {}, {}
	local wValue = g.W + 1
	for y = 0, g.H do
		for x = 0, g.W do
			local k = y * wValue + x
			if x == 0 or y == 0 then sum[k], count[k] = 0, 0
			else
				local i = A.Index(g, x - 1, y - 1)
				local z = g.Z[i]
				sum[k] = (z or 0) + sum[k - 1] + sum[k - wValue] - sum[k - wValue - 1]
				count[k] = (z and 1 or 0) + count[k - 1] + count[k - wValue] - count[k - wValue - 1]
			end
		end
	end
	local function Mean(x, y, r)
		local x0, y0, x1, y1 = max(0, x - r), max(0, y - r), min(g.W, x + r + 1), min(g.H, y + r + 1)
		local n = count[y1 * wValue + x1] - count[y0 * wValue + x1] - count[y1 * wValue + x0] + count[y0 * wValue + x0]
		if n == 0 then return nil end
		return (sum[y1 * wValue + x1] - sum[y0 * wValue + x1] - sum[y1 * wValue + x0] + sum[y0 * wValue + x0]) / n
	end
	-- whether walking from cell i in direction (dx, dy) is stopped within reach cells
	local function Stopped(x, y, dx, dy, reach, z)
		for k = 1, reach do
			local j = A.Index(g, x + dx * k, y + dy * k)
			if not j or not g.Z[j] or g.Wet[j] or abs(g.Z[j] - z) > climb * k then return true end
		end
		return false
	end
	for _, i in ipairs(cells) do
		if A.Yield then A.Yield() end
		local x, y, z = (i - 1) % g.W, floor((i - 1) / g.W), g.Z[i]
		local relief = (z - (Mean(x, y, 9) or z)) / (climb * 2)
		local wet, tall, open = 0, 0, 0
		for dy = -3, 3 do
			for dx = -3, 3 do
				local j = A.Index(g, x + dx, y + dy)
				if j and g.Z[j] then
					if g.Wet[j] then wet = wet + 1
					elseif g.Z[j] - z > climb * 3 then tall = tall + 1
					elseif walk[j] and abs(g.Z[j] - z) <= climb then open = open + 1 end
				end
			end
		end
		local pinched = 0
		if Stopped(x, y, 1, 0, 3, z) and Stopped(x, y, -1, 0, 3, z) and not Stopped(x, y, 0, 1, 3, z) and not Stopped(x, y, 0, -1, 3, z) then pinched = 1 end
		if Stopped(x, y, 0, 1, 3, z) and Stopped(x, y, 0, -1, 3, z) and not Stopped(x, y, 1, 0, 3, z) and not Stopped(x, y, -1, 0, 3, z) then pinched = 1 end
		out[i] = {
			heights = max(0, relief) * 1.6,
			hollow = max(0, -relief) * 1.2,
			shore = min(1, wet / 12),
			tower = min(1, tall / 8),
			pass = pinched * 0.9,
			field = max(0, open / 49 - 0.8) * 2.5,
		}
	end
	return out
end

local KINDS = { "tower", "heights", "pass", "shore", "hollow", "field" }

--- Chooses the places: the strongest features first, each a fair walk from the others, then open ground to fill what is
--- left so no corner of the map belongs to nobody.
local function Choose(g, walk, cells, scores)
	local area = #cells
	local want = max(A.MIN_PLACES, min(A.MAX_PLACES, floor(sqrt(area) / 6 + 0.5)))
	local apart = sqrt(area / want) * 0.8
	local ranked = {}
	for _, i in ipairs(cells) do
		local best, kind = 0, "field"
		for _, k in ipairs(KINDS) do
			if scores[i][k] > best then best, kind = scores[i][k], k end
		end
		if best > 0.25 then ranked[#ranked + 1] = { i = i, s = best, kind = kind } end
	end
	table.sort(ranked, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.i < b.i end)
	local chosen, used = {}, {}
	local function Far(i, gap)
		local x, y = (i - 1) % g.W, floor((i - 1) / g.W)
		for _, p in ipairs(chosen) do
			if (x - p.X) ^ 2 + (y - p.Y) ^ 2 < gap * gap then return false end
		end
		return true
	end
	local function Take(i, kind)
		chosen[#chosen + 1] = { Id = #chosen + 1, Kind = kind, I = i, X = (i - 1) % g.W, Y = floor((i - 1) / g.W) }
		used[kind] = (used[kind] or 0) + 1
	end
	-- one of each kind the map has, then the strongest of the rest, no kind more than a third
	for _, kind in ipairs(KINDS) do
		for _, c in ipairs(ranked) do
			if c.kind == kind and #chosen < want and Far(c.i, apart) then Take(c.i, kind) break end
		end
	end
	for _, c in ipairs(ranked) do
		if #chosen >= want then break end
		if (used[c.kind] or 0) < ceil(want / 3) and Far(c.i, apart) then Take(c.i, c.kind) end
	end
	while #chosen < want do
		local bestI, bestD = nil, 0
		for _, i in ipairs(cells) do
			local x, y, d = (i - 1) % g.W, floor((i - 1) / g.W), math.huge
			for _, p in ipairs(chosen) do d = min(d, (x - p.X) ^ 2 + (y - p.Y) ^ 2) end
			if d > bestD then bestI, bestD = i, d end
		end
		if not bestI or bestD < (apart * 0.5) ^ 2 then break end
		Take(bestI, "field")
	end
	return chosen
end

local function Name(places, rand)
	local nouns, words = {}, {}
	for _, p in ipairs(places) do
		local noun, word
		for _ = 1, 20 do
			noun = Pick(NOUNS[p.Kind], rand)
			if not nouns[noun] then break end
		end
		for _ = 1, 20 do
			word = Pick(DESCRIBE, rand)
			if not words[word] then break end
		end
		nouns[noun], words[word] = true, true
		p.Name = word .. " " .. noun
	end
end

-- How often each place lies on the shortest way between two others: what makes a crossroads worth a war.
local function Between(places)
	local score = {}
	for _, p in ipairs(places) do score[p.Id] = 0 end
	for _, from in ipairs(places) do
		local dist, paths, before, order = { [from.Id] = 0 }, { [from.Id] = 1 }, {}, { from.Id }
		local head = 1
		while head <= #order do
			local v = order[head]
			head = head + 1
			for _, w in ipairs(places[v].Adj) do
				if not dist[w] then
					dist[w] = dist[v] + 1
					order[#order + 1] = w
				end
				if dist[w] == dist[v] + 1 then
					paths[w] = (paths[w] or 0) + paths[v]
					before[w] = before[w] or {}
					before[w][#before[w] + 1] = v
				end
			end
		end
		local carry = {}
		for k = #order, 2, -1 do
			local w = order[k]
			for _, v in ipairs(before[w] or {}) do
				carry[v] = (carry[v] or 0) + paths[v] / paths[w] * (1 + (carry[w] or 0))
			end
			score[w] = score[w] + (carry[w] or 0)
		end
	end
	return score
end

--- Reads a grid: { Grid, Places = { { Id, Name, Kind, X, Y (cells), I, Size, Value, Defence, Adj = { ids } } },
--- Land = { [cell] = place id } }. Map names the map and seeds the names. Nil when there is no ground to fight on.
function A.Read(g, map)
	local walk, cells = A.Walkable(g)
	if #cells < 40 then return nil end
	local places = Choose(g, walk, cells, Scores(g, walk, cells))
	if #places < 2 then return nil end
	Name(places, A.Rand(A.Hash(map)))
	local sources = {}
	for n, p in ipairs(places) do sources[n], p.Size, p.Adj = p.I, 0, {} end
	local _, land = A.Spread(g, sources)
	local touching = {}
	for y = 0, g.H - 1 do
		for x = 0, g.W - 1 do
			local i = y * g.W + x + 1
			local a = land[i]
			if a and walk[i] then
				places[a].Size = places[a].Size + 1
				for _, j in ipairs({ A.Index(g, x + 1, y) or false, A.Index(g, x, y + 1) or false }) do
					local b = j and walk[j] and land[j]
					if b and b ~= a then touching[min(a, b) * 100 + max(a, b)] = { min(a, b), max(a, b) } end
				end
			end
		end
	end
	local keys = {}
	for k in pairs(touching) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do
		local a, b = touching[k][1], touching[k][2]
		places[a].Adj[#places[a].Adj + 1] = b
		places[b].Adj[#places[b].Adj + 1] = a
	end
	local between = Between(places)
	local most = 1
	for _, p in ipairs(places) do most = max(most, between[p.Id]) end
	for _, p in ipairs(places) do
		p.Defence = A.DEFENCE[p.Kind]
		p.Value = 1 + 2 * between[p.Id] / most + min(1.5, p.Size / (#cells / #places))
	end
	return { Grid = g, Places = places, Land = land }
end

--- The places' names as they were in the view's year: each renaming up to then applied.
function A.Names(view)
	local names = {}
	for i, name in ipairs(view.Names) do names[i] = name end
	for _, e in ipairs(view.Events) do
		if e.N and e.P and e.Y <= view.Year then names[e.P] = e.N end
	end
	return names
end

--- What the sheet shows of an atlas and its history: plain data, safe to send to a client.
function A.View(atlas, history, live)
	local view = { Grid = atlas.Grid, Land = atlas.Land, Places = {}, Names = {}, Houses = {}, Owners = {}, Events = {}, Years = history.Years }
	for i, p in ipairs(atlas.Places) do
		view.Places[i] = { X = p.X, Y = p.Y }
		view.Names[i] = p.Name -- as first named; renamings are events
	end
	for i, side in ipairs(history.Houses) do
		local chief = TW.Nemesis.Chief(side.Officers, side.ChiefId)
		view.Houses[i] = { Name = side.Name, R = side.R or 120, G = side.G or 120, B = side.B or 120, Chief = chief and TW.Nemesis.Title(chief) or "" }
	end
	for year = 0, history.Years do view.Owners[year + 1] = history.Owners[year] end
	for _, e in ipairs(history.Events) do view.Events[#view.Events + 1] = e end
	view.LastYear = history.Years
	if live and #live > 0 then -- what has happened since, in the war being fought now
		local now = {}
		for k, v in pairs(history.Present) do now[k] = v end
		for _, e in ipairs(live) do
			if e.P and e.H and view.Places[e.P] and view.Houses[e.H] then now[e.P] = e.H end
			view.Events[#view.Events + 1] = { Y = history.Years + 1, K = e.K, T = e.T, P = e.P, H = e.H }
		end
		view.Owners[history.Years + 2] = now
		view.LastYear = history.Years + 1
	end
	return view
end

-- The wire ------------------------------------------------------------------------------------------------------------
-- A view travels as a small header (plain arrays only) and two bytes a cell: the height in 126 steps (0: no ground,
-- +128: water) and the place whose ground it is.

function A.Pack(view)
	local g, lo, hi = view.Grid, 1e9, -1e9
	for i = 1, g.W * g.H do
		local z = g.Z[i]
		if z then lo, hi = min(lo, z), max(hi, z) end
	end
	if hi <= lo then lo, hi = 0, 1 end
	local step = (hi - lo) / 126
	local heights, land = {}, {}
	for i = 1, g.W * g.H do
		local z = g.Z[i]
		heights[i] = string.char(z and floor((z - lo) / step + 0.5) + 1 + (g.Wet[i] and 128 or 0) or 0)
		land[i] = string.char(view.Land[i] or 0)
	end
	local owners = {}
	for year = 1, view.LastYear + 1 do
		local row = {}
		for p = 1, #view.Places do row[p] = view.Owners[year] and view.Owners[year][p] or 0 end
		owners[year] = row
	end
	local head = { V = A.VERSION, W = g.W, H = g.H, Cell = g.Cell, MinX = g.MinX, MinY = g.MinY, Lo = lo, Step = step,
		Places = view.Places, Names = view.Names, Houses = view.Houses, Owners = owners, Events = view.Events,
		Years = view.Years, LastYear = view.LastYear }
	return head, table.concat(heights) .. table.concat(land)
end

--- The view again, or nil when the message does not hold together.
function A.Unpack(head, bytes)
	if type(head) ~= "table" or head.V ~= A.VERSION or type(bytes) ~= "string" then return nil end
	local w, h = tonumber(head.W), tonumber(head.H)
	if not w or not h or w < 1 or h < 1 or w > A.CELLS + 1 or h > A.CELLS + 1 or #bytes ~= w * h * 2 then return nil end
	if type(head.Places) ~= "table" or type(head.Names) ~= "table" or type(head.Houses) ~= "table" or type(head.Owners) ~= "table" or type(head.Events) ~= "table" then return nil end
	local g = A.Grid(w, h, tonumber(head.Cell) or 1, tonumber(head.MinX) or 0, tonumber(head.MinY) or 0)
	local land = {}
	for i = 1, w * h do
		local v = bytes:byte(i)
		if v == 0 then g.Z[i] = false
		else
			g.Wet[i] = v >= 128
			g.Z[i] = (tonumber(head.Lo) or 0) + (v % 128 - 1) * (tonumber(head.Step) or 1)
		end
		local p = bytes:byte(w * h + i)
		if p > 0 then land[i] = p end
	end
	local owners = {}
	for year, row in ipairs(head.Owners) do
		local set = {}
		for p, house in ipairs(row) do if house ~= 0 then set[p] = house end end
		owners[year] = set
	end
	return { Grid = g, Land = land, Places = head.Places, Names = head.Names, Houses = head.Houses, Owners = owners,
		Events = head.Events, Years = tonumber(head.Years) or 0, LastYear = tonumber(head.LastYear) or 0 }
end
