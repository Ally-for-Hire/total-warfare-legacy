-- Ways over long distances (sv_ways_path.lua W.Find): the map is cut into regions, a route is planned over the regions
-- first, and floors are searched only inside the regions that plan crosses. A region is a set of floors in one square of
-- W.SECTOR columns that all reach each other without leaving it, one-way drops counted, so a plan exists over regions
-- exactly when a route exists over floors: ground nobody can reach is refused without searching for it.

TW = TW or {}
TW.Ways = TW.Ways or {}
local W = TW.Ways
if not TW.Graph then include("tw/sv_graph.lua") end
local math_floor, math_sqrt, math_abs, math_min = math.floor, math.sqrt, math.abs, math.min

W.SECTOR = 8 -- columns along a region's square

-- The square a column key (W.ColKey) lies in.
local function Sector(key)
	local gx, gy = math_floor(key / 65536), key % 65536
	return math_floor(gx / W.SECTOR) * 65536 + math_floor(gy / W.SECTOR)
end

-- Which region each floor is in, and how many there are: Tarjan's strongly connected parts, looking only at links that
-- stay inside a square.
local function Label(count, adj, col)
	local region, regions, square = {}, 0, {}
	for n = 1, count do square[n] = Sector(col[n]) end
	local index, low, open, openN, seen = {}, {}, {}, 0, 0
	local path, at = {}, {} -- the walk under way: its floors and the link each is at
	for start = 1, count do
		if start % 256 == 0 and TW.Yield then TW.Yield() end
		if not index[start] then
			local depth = 1
			path[1], at[1], seen = start, 1, seen + 1
			index[start], low[start], openN = seen, seen, openN + 1
			open[openN] = start
			while depth > 0 do
				local n = path[depth]
				local links, i = adj[n], at[depth]
				local m = links[i]
				if m then
					at[depth] = i + 2
					if square[m] == square[n] then
						if not index[m] then
							depth, seen, openN = depth + 1, seen + 1, openN + 1
							path[depth], at[depth], index[m], low[m], open[openN] = m, 1, seen, seen, m
						elseif not region[m] then low[n] = math_min(low[n], index[m]) end
					end
				else
					depth = depth - 1
					if depth > 0 then low[path[depth]] = math_min(low[path[depth]], low[n]) end
					if low[n] == index[n] then
						regions = regions + 1
						repeat
							m = open[openN]
							open[openN], openN = nil, openN - 1
							region[m] = regions
						until m == n
					end
				end
			end
		end
	end
	return region, regions
end

--- The regions of a graph: { Of = region of each floor, Count, X, Y, Z = their middles, Adj = { region, cost, ... } each }.
function W.Regions(count, adj, col, xValue, yValue, zValue)
	local of, regions = Label(count, adj, col)
	local x, y, z, floors, links, slot = {}, {}, {}, {}, {}, {}
	for r = 1, regions do x[r], y[r], z[r], floors[r], links[r], slot[r] = 0, 0, 0, 0, {}, {} end
	for n = 1, count do
		local r = of[n]
		x[r], y[r], z[r], floors[r] = x[r] + xValue[n], y[r] + yValue[n], z[r] + zValue[n], floors[r] + 1
	end
	for r = 1, regions do x[r], y[r], z[r] = x[r] / floors[r], y[r] / floors[r], z[r] / floors[r] end
	local cost, rise = W.COST, W.RISE_COST
	for n = 1, count do
		if n % 256 == 0 and TW.Yield then TW.Yield() end
		local r, list = of[n], adj[n]
		for i = 1, #list, 2 do
			local m, kind = list[i], list[i + 1]
			local s = of[m]
			if s ~= r then
				local price = cost[kind] + math_abs(zValue[m] - zValue[n]) * rise[kind]
				local out, k = links[r], slot[r][s]
				if not k then
					k = #out + 1
					slot[r][s], out[k], out[k + 1] = k, s, price
				elseif price < out[k + 1] then out[k + 1] = price end
			end
		end
	end
	for r = 1, regions do -- each crossing: from middle to middle, and its cheapest move
		local out = links[r]
		for k = 1, #out, 2 do
			local s = out[k]
			out[k + 1] = out[k + 1] + math_sqrt((x[s] - x[r]) ^ 2 + (y[s] - y[r]) ^ 2 + (z[s] - z[r]) ^ 2)
		end
	end
	return { Of = of, Count = regions, X = x, Y = y, Z = z, Adj = links }
end

local Push, Pop = TW.Graph.Heap()
local GScore, Came, Stamp, Closed = {}, {}, {}, {}
local Gen = 0

--- The regions a route from region A to region B may cross, as a set, or nil when none leads there.
function W.Corridor(set, a, b)
	Gen = Gen + 1
	local gen, x, y, z = Gen, set.X, set.Y, set.Z
	local gx, gy, gz = x[b], y[b], z[b]
	Stamp[a], GScore[a], Came[a] = gen, 0, nil
	local size = Push(0, a, 0)
	while size > 0 do
		local r
		r, size = Pop(size)
		if r == b then
			local allow = {}
			while r do allow[r], r = true, Came[r] end
			return allow
		end
		if Closed[r] ~= gen then
			Closed[r] = gen
			local base, out = GScore[r], set.Adj[r]
			for k = 1, #out, 2 do
				local s, g = out[k], base + out[k + 1]
				if Closed[s] ~= gen and (Stamp[s] ~= gen or g < GScore[s]) then
					Stamp[s], GScore[s], Came[s] = gen, g, r
					size = Push(size, s, g + math_sqrt((x[s] - gx) ^ 2 + (y[s] - gy) ^ 2 + (z[s] - gz) ^ 2))
				end
			end
		end
	end
	return nil
end
