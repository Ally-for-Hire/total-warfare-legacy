-- The lanes seen from far off, so a search between levels follows the ramp or lift instead of flooding every floor:
-- each TILE x TILE columns' connected floors are one block, blocks are joined where lanes (or lifts) cross between
-- them, and the driving distance from the goal's block over that small graph is the search's estimate (VN.Search).
-- Built once per lattice per clearance class by a TW job.

local VN = TW.VNav
local string_byte, math_floor, math_sqrt = string.byte, math.floor, math.sqrt
local TILE = 8
local Push, Pop = TW.Graph.Heap()

local function Build(need, gen, portals)
	local width, clBytes = VN.W, VN.Cl
	local of, x, y, z, links, n = {}, {}, {}, {}, {}, 0
	local function Tile(i)
		local c = VN.Col[i] - 1
		return math_floor((c % width) / TILE) + math_floor(math_floor(c / width) / TILE) * 65536
	end
	local stack = {}
	for s = 1, VN.N do
		if not of[s] and (string_byte(clBytes, s) or 0) >= need then
			n = n + 1
			local tile, top, sx, sy, sz, count = Tile(s), 1, 0, 0, 0, 0
			of[s], stack[1] = n, s
			while top > 0 do
				local i = stack[top]
				top = top - 1
				local cx, cy = VN.Center(i)
				sx, sy, sz, count = sx + cx, sy + cy, sz + VN.Z[i], count + 1
				for d = 1, 8 do
					local nb = VN.EdgeClass(i, d) >= need and VN.Neighbor(i, d)
					if nb and not of[nb] and Tile(nb) == tile then of[nb], top = n, top + 1 stack[top] = nb end
				end
			end
			x[n], y[n], z[n], links[n] = sx / count, sy / count, sz / count, {}
		end
		if s % 256 == 0 then
			TW.Yield()
			if VN.Gen ~= gen then return nil end
		end
	end
	-- links[b][a] = the cost of getting from a to b (the search below walks them backwards from the goal)
	local function Link(a, b, cost)
		if a ~= b and (not links[b][a] or cost < links[b][a]) then links[b][a] = cost end
	end
	for i = 1, VN.N do
		local a = of[i]
		if a then
			for d = 1, 8 do
				local nb = VN.EdgeClass(i, d) >= need and VN.Neighbor(i, d)
				local b = nb and of[nb]
				if b and b ~= a then Link(a, b, math_sqrt((x[a] - x[b]) ^ 2 + (y[a] - y[b]) ^ 2 + (z[a] - z[b]) ^ 2)) end
			end
			for _, port in ipairs(portals and portals[i] or {}) do
				local b = port.Cls >= need and of[port.To]
				if b then Link(a, b, port.Cost) end
			end
		end
		if i % 256 == 0 then
			TW.Yield()
			if VN.Gen ~= gen then return nil end
		end
	end
	return { Of = of, Links = links, N = n }
end

--- The block graph for class Need, or nil until its job has run.
function VN.Coarse(need)
	local portals = TW.Lifts and TW.Lifts.Portals and TW.Lifts.Portals()
	local cache = VN.CoarseCache
	if not cache or cache.Gen ~= VN.Gen or cache.Portals ~= portals then
		cache = { Gen = VN.Gen, Portals = portals }
		VN.CoarseCache = cache
	end
	if cache[need] then return cache[need] end
	local job = "vnav_coarse" .. need
	if TW.Job and not TW.JobRunning(job) then
		local gen = VN.Gen
		TW.Job(job, function() cache[need] = Build(need, gen, portals) end)
	end
	return nil
end

--- Estimate of the way to node Goal for class Need: a function node -> cost, math.huge where no lane leads there. Nil
--- while the block graph is not built.
function VN.Guide(goal, need)
	local coarse = VN.Coarse(need)
	local from = coarse and coarse.Of[goal]
	if not from then return nil end
	local of, links, dist = coarse.Of, coarse.Links, { [from] = 0 }
	local size, done = Push(0, from, 0), {}
	while size > 0 do
		local b
		b, size = Pop(size)
		if not done[b] then
			done[b] = true
			local base = dist[b]
			for a, cost in pairs(links[b]) do
				local through = base + cost
				if not dist[a] or through < dist[a] then
					dist[a] = through
					size = Push(size, a, through)
				end
			end
		end
	end
	return function(i)
		local b = of[i]
		return b and dist[b] or math.huge
	end
end
