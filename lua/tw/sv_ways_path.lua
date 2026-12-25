-- Ways (sv_ways.lua): building the graph for the map, keeping it on disk, and finding paths over it. A path is a list
-- of { x, y, z, kind } steps, kind being the move that reaches the step (W.WALK ...). Searches run in one time-sliced
-- job and share results for a short while (a squad going to one place costs one search).

TW = TW or {}
TW.Ways = TW.Ways or {}
local W = TW.Ways
if not TW.Graph then include("tw/sv_graph.lua") end
local Graph = TW.Graph
local math_floor, math_sqrt, math_abs = math.floor, math.sqrt, math.abs

W.VERSION = 3 -- 3: the whole map, hillsides included
W.VERSION_USED = 2 -- a disk copy this old still routes, until the map is flooded again behind it (W.Old, TW_WaysRetry)
-- What each move costs on top of its length: a soldier prefers to walk, and climbs or jumps when it saves real distance.
W.COST = { 0, 40, 90, 140, 120 }
W.RISE_COST = { 0, 0.2, 1, 1, 1.5 } -- per unit of height climbed (or dropped)
W.EXPAND_MAX = 20000
W.HEURISTIC_W = 1.25 -- the distance-to-goal estimate is weighted: far fewer floors searched, a route at most this much longer
W.CACHE_S, W.CACHE_MAX = 15, 256

-- Graph adoption --------------------------------------------------------------------------------------------------------

-- A goal whose floor lies on another piece of the graph than the soldier's (a roof or a sealed room no link reaches) is
-- tied to the nearest floor of his own piece within APART_REACH columns, so he goes as near as he can; with none there
-- the request fails at once (Apart) instead of searching his whole piece.
W.APART_REACH = 6

--- Labels each node with the piece of the graph it belongs to (nodes joined by links either way): piece[n].
function W.Pieces(count, adj)
	local root = {}
	for n = 1, count do root[n] = n end
	local function Find(n)
		while root[n] ~= n do
			root[n] = root[root[n]]
			n = root[n]
		end
		return n
	end
	for n = 1, count do
		if n % 512 == 0 and TW and TW.Yield then TW.Yield() end
		local links = adj[n]
		for i = 1, #links, 2 do
			local a, b = Find(n), Find(links[i])
			if a ~= b then root[b] = a end
		end
	end
	local piece = {}
	for n = 1, count do piece[n] = Find(n) end
	return piece
end

--- Node positions as three number arrays. A search reads them instead of the Vectors: each read of a Vector's field goes
--- through the engine, and one search makes hundreds of thousands.
function W.Flat(pos)
	local xValue, yValue, zValue = {}, {}, {}
	for n = 1, #pos do
		local p = pos[n]
		xValue[n], yValue[n], zValue[n] = p.x, p.y, p.z
		if n % 4096 == 0 and TW and TW.Yield then TW.Yield() end
	end
	return xValue, yValue, zValue
end

-- Lets the tick go inside a job (nothing outside one), naming the step for a long slice's report.
local function Stage(name)
	if TW.Yield then TW.Yield() end
	if TW.JobNote then TW.JobNote("ways " .. name) end
end

--- Joins the pieces of G (Piece, W.Pieces) that a man walks between, by the rule the planners use (Graph.Bridges). A side
--- more than a step higher is climbed onto and dropped from (he walks up to it first); else the gap is walked. Returns
--- how many crossings it made. Done once, when the map's graph is loaded or built: a structure raised later cuts floors
--- off on purpose (sv_ways_block.lua). The disk copy holds the graph without them.
function W.Bridge(g)
	local piece = W.Pieces(g.Count, g.Adj)
	local function Edge(n) return #g.Adj[n] < 16 end -- a floor with all eight neighbours linked borders no gap
	local pairsFound = Graph.Bridges(g.Count, g.Pos, piece, Edge, true, TW.Yield)
	for _, pair in ipairs(pairsFound) do
		local a, b = pair[1], pair[2]
		if g.Pos[a].z > g.Pos[b].z then a, b = b, a end -- a: the lower
		local climb = g.Pos[b].z - g.Pos[a].z > W.STEP
		W.Link(g, a, b, climb and W.MANTLE or W.WALK)
		W.Link(g, b, a, climb and W.DROP or W.WALK)
	end
	return #pairsFound
end

--- Makes G the live graph.
function W.Adopt(g, source)
	Stage("pieces")
	local piece = W.Pieces(g.Count, g.Adj) -- before any field changes, so a pause never shows half a graph
	local xValue, yValue, zValue = W.Flat(g.Pos)
	Stage("regions")
	local region = W.Regions(g.Count, g.Adj, g.Col, xValue, yValue, zValue)
	Stage("adopt")
	W.X, W.Y, W.Z, W.FlatOf = xValue, yValue, zValue, g.Pos
	W.Pos, W.Adj, W.Col, W.Cols, W.Count, W.Spacing, W.Kinds = g.Pos, g.Adj, g.Col, g.Cols, g.Count, g.Spacing, g.Kinds
	W.Piece, W.Region = piece, region
	W.Source, W.Gen, W.Ready = source, (W.Gen or 0) + 1, g.Count > 0
	W.Cache, W.CacheN = {}, 0
	if W.Reblock then W.Reblock() end
end

-- A place with no floor close by (a goal on a prop or a roof the map does not hold, or just off the mapped ground) is
-- tied to a floor further out: LOOSE_REACH columns round it, up to LOOSE_BELOW under it or LOOSE_ABOVE over it.
W.LOOSE_REACH, W.LOOSE_BELOW, W.LOOSE_ABOVE = 4, 400, 120

--- The node nearest Pos within Reach columns (default 2): floors above Pos count only within a step, below within 160 u;
--- Loose uses the LOOSE bounds instead. Piece (optional) only counts floors of that piece (W.Pieces).
function W.Nearest(pos, reach, loose, piece)
	if not W.Ready then return nil end
	local s = W.Spacing
	local gx, gy = math_floor(pos.x / s + 0.5), math_floor(pos.y / s + 0.5)
	local best, bestD
	local r = reach or 2
	local above, below = loose and W.LOOSE_ABOVE or 40, loose and -W.LOOSE_BELOW or -160
	for dx = -r, r do
		for dy = -r, r do
			local col = W.Cols[W.ColKey(gx + dx, gy + dy)]
			if col then
				for i = 1, #col do
					local p = W.Pos[col[i]]
					local dz = p.z - pos.z
					if dz < above and dz > below and (not piece or W.Piece[col[i]] == piece) and not W.Blocked[col[i]] then
						local d = (p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2 + (dz * 3) ^ 2
						if not bestD or d < bestD then best, bestD = col[i], d end
					end
				end
			end
		end
	end
	return best
end

-- A* --------------------------------------------------------------------------------------------------------------------

local Push, Pop = Graph.Heap()
local GScore, Came, CameKind, Stamp, Closed = {}, {}, {}, {}, {}
local SearchGen = 0

-- A* from node A to node B over the floors, only those in the regions of Allow when it is given. A floor is searched
-- once: with a weighted estimate a cheaper way to a finished floor can still turn up, and going back for it cost up to
-- the whole EXPAND_MAX while the route stays within HEURISTIC_W of the shortest either way.
local function Search(a, b, yield, allow)
	local region = allow and W.Region.Of
	SearchGen = SearchGen + 1
	local gen, pos, adj, cost, rise, blocked = SearchGen, W.Pos, W.Adj, W.COST, W.RISE_COST, W.Blocked
	local xValue, yValue, zValue = W.X, W.Y, W.Z
	if W.FlatOf ~= pos then -- a graph adopted before positions were copied out (a code reload)
		xValue, yValue, zValue = W.Flat(pos)
		W.X, W.Y, W.Z, W.FlatOf = xValue, yValue, zValue, pos
	end
	local goalX, goalY, goalZ, hw = xValue[b], yValue[b], zValue[b], W.HEURISTIC_W
	Stamp[a], GScore[a], Came[a], CameKind[a], Closed[a] = gen, 0, nil, W.WALK, nil
	local size, expanded = Push(0, a, 0), 0
	while size > 0 do
		local n
		n, size = Pop(size)
		if n == b then break end
		if Closed[n] ~= gen then
			Closed[n] = gen
			expanded = expanded + 1
			if expanded > W.EXPAND_MAX then return nil end
			if yield and expanded % 256 == 0 then yield() end
			local px, py, pz, base, links = xValue[n], yValue[n], zValue[n], GScore[n], adj[n]
			for i = 1, #links, 2 do
				local m, kind = links[i], links[i + 1]
				local qx, qy, qz = xValue[m], yValue[m], zValue[m]
				local dx, dy, dz = qx - px, qy - py, qz - pz
				local g = base + math_sqrt(dx * dx + dy * dy + dz * dz) + cost[kind] + math_abs(dz) * rise[kind]
				if not blocked[m] and Closed[m] ~= gen and (not allow or allow[region[m]]) and (Stamp[m] ~= gen or g < GScore[m]) then
					Stamp[m], GScore[m], Came[m], CameKind[m] = gen, g, n, kind
					local hx, hy, hz = goalX - qx, goalY - qy, goalZ - qz
					size = Push(size, m, g + hw * math_sqrt(hx * hx + hy * hy + hz * hz))
				end
			end
		end
	end
	if Stamp[b] ~= gen then return nil end
	local steps, n = {}, b
	while n do
		table.insert(steps, 1, { x = xValue[n], y = yValue[n], z = zValue[n], kind = CameKind[n] })
		n = Came[n]
	end
	return steps
end

--- A path from node A to node B as steps, or nil. Yield (optional) runs every 256 expansions. The regions it crosses are
--- picked first (sv_ways_far.lua); when structures close that way, every floor is searched.
function W.Find(a, b, yield)
	if not (a and b and W.Pos[a] and W.Pos[b]) then return nil end
	if W.Blocked[a] or W.Blocked[b] then return nil end -- asked before a structure went up on one end
	local set = W.Region
	if not set or #set.Of ~= #W.Pos then return Search(a, b, yield) end -- a graph adopted before regions (a code reload)
	local allow = W.Corridor(set, set.Of[a], set.Of[b])
	if not allow then return nil end
	return Search(a, b, yield, allow) or Search(a, b, yield)
end

-- Requests --------------------------------------------------------------------------------------------------------------

W.Queue = W.Queue or {}

W.MISS_SAMPLES = 8

--- Counts a request that found no route under Why (NoFrom, NoTo, Apart, NoPath, Busy) and keeps the first few as samples.
function W.Miss(why, from, to)
	local stats = W.Stats
	if not stats then return end
	stats[why] = (stats[why] or 0) + 1
	local samples = stats.Misses
	if samples and #samples < W.MISS_SAMPLES then
		samples[#samples + 1] = { why = why, from = { math_floor(from.x), math_floor(from.y), math_floor(from.z) },
			to = { math_floor(to.x), math_floor(to.y), math_floor(to.z) } }
	end
end

--- Asks for a path From -> To; Callback(steps or nil) runs once, maybe in the same call (a cached path).
function W.Request(from, to, callback)
	if not W.Ready then return callback(nil) end
	local a = W.Nearest(from) or W.Nearest(from, W.LOOSE_REACH, true)
	local b = W.Nearest(to) or W.Nearest(to, W.LOOSE_REACH, true)
	if not a then W.Miss("NoFrom", from, to) return callback(nil) end
	if not b then W.Miss("NoTo", from, to) return callback(nil) end
	local pieces = W.Piece
	if not pieces or #pieces ~= W.Count then -- a graph adopted before pieces were labelled (a code reload)
		pieces = W.Pieces(W.Count, W.Adj)
		W.Piece = pieces
	end
	local piece = pieces[a]
	if pieces[b] ~= piece then
		b = W.Nearest(to, W.APART_REACH, true, piece)
		if not b then W.Miss("Apart", from, to) return callback(nil) end
		if W.Stats then W.Stats.Nearer = (W.Stats.Nearer or 0) + 1 end
	end
	local key = a * 1048576 + b
	local hit = W.Cache[key]
	if hit and hit.Until > CurTime() then return callback(hit.Steps) end
	local q = W.Queue
	if #q >= 512 then W.Miss("Busy", from, to) return callback(nil) end -- overloaded: the caller steers itself
	q[#q + 1] = { A = a, B = b, Key = key, Cb = callback, Gen = W.Gen }
	if not TW.JobRunning("ways_path") then TW.Job("ways_path", W.Drain) end
end

function W.Drain()
	local q = W.Queue
	while q[1] do
		local r = table.remove(q, 1)
		if r.Gen == W.Gen then
			local hit = W.Cache[r.Key]
			local steps
			if hit and hit.Until > CurTime() then steps = hit.Steps
			else
				steps = W.Find(r.A, r.B, TW.Yield)
				if r.Gen == W.Gen then -- its node numbers mean nothing in a graph adopted while it ran
					if not steps then W.Miss("NoPath", W.Pos[r.A], W.Pos[r.B]) end
					if W.CacheN >= W.CACHE_MAX then W.Cache, W.CacheN = {}, 0 end
					W.Cache[r.Key], W.CacheN = { Steps = steps, Until = CurTime() + W.CACHE_S }, W.CacheN + 1
				end
			end
			local ok, err = pcall(r.Cb, steps)
			if not ok then ErrorNoHalt("[TW] ways path callback: " .. tostring(err) .. "\n") end
		end
		TW.Yield()
	end
end

-- Disk cache ------------------------------------------------------------------------------------------------------------

local function CacheFile() return "tw_bases/ways/" .. game.GetMap() .. ".txt" end
local function MapStamp() return tostring(file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME") or 0) end

--- The graph as text: a header line, then one line per node "x y z col to kind to kind ...".
function W.Encode(g, stamp)
	local lines = { string.format("TWWAYS %d %s %d %d", W.VERSION, stamp, g.Spacing, g.Count) }
	for n = 1, g.Count do
		local p, adj = g.Pos[n], g.Adj[n]
		local parts = { math_floor(p.x + 0.5), math_floor(p.y + 0.5), math_floor(p.z + 0.5) }
		for i = 1, #adj do parts[#parts + 1] = adj[i] end
		lines[#lines + 1] = table.concat(parts, " ")
		if n % 256 == 0 then Stage("encode") end
	end
	return table.concat(lines, "\n")
end

--- The graph from W.Encode's text, or nil and why. The text is untrusted: every number is bounded and checked.
function W.Decode(text, stamp)
	if type(text) ~= "string" or #text > 64 * 1024 * 1024 then return nil, "size" end
	local lineIter = string.gmatch(text, "[^\n]+")
	local version, fileStamp, spacing, count = string.match(lineIter() or "", "^TWWAYS (%d+) (%d+) (%d+) (%d+)$")
	version = tonumber(version)
	if not version or version < W.VERSION_USED or version > W.VERSION then return nil, "version" end
	if fileStamp ~= stamp then return nil, "map changed" end
	spacing, count = tonumber(spacing), tonumber(count)
	if spacing < 16 or spacing > 512 or count < 1 or count > W.NODES_MAX then return nil, "header" end
	local g = W.NewGraph(spacing)
	g.Scans, g.Old = nil, version < W.VERSION
	for n = 1, count do
		if n % 256 == 0 then Stage("decode") end
		local line = lineIter()
		if not line then return nil, "short" end
		local nums = {}
		for v in string.gmatch(line, "%-?%d+") do nums[#nums + 1] = tonumber(v) end
		if #nums < 3 or #nums % 2 == 0 or #nums > 3 + 64 then return nil, "node " .. n end
		local x, y, z = nums[1], nums[2], nums[3]
		if math_abs(x) > 1e6 or math_abs(y) > 1e6 or math_abs(z) > 1e6 then return nil, "node " .. n end
		local gx, gy = math_floor(x / spacing + 0.5), math_floor(y / spacing + 0.5)
		local key = W.ColKey(gx, gy)
		g.Count, g.Pos[n], g.Adj[n], g.Col[n] = n, Vector(x, y, z), {}, key
		g.Cols[key] = g.Cols[key] or {}
		table.insert(g.Cols[key], n)
		for i = 4, #nums, 2 do
			local m, kind = nums[i], nums[i + 1]
			if m < 1 or m > count or kind < 1 or kind > 5 then return nil, "link " .. n end
			local adj = g.Adj[n]
			adj[#adj + 1], adj[#adj + 2] = m, kind
			g.Kinds[kind] = g.Kinds[kind] + 1
		end
	end
	return g
end

-- Building --------------------------------------------------------------------------------------------------------------

local SPAWNS = { "info_player_start", "info_player_deathmatch", "info_player_combine", "info_player_rebel",
	"info_player_terrorist", "info_player_counterterrorist", "gmod_player_start", "info_player_teamspawn" }

--- Where the flood starts: player spawns, bases, and a spread of the squads' nav nodes (they reach the playable ground).
function W.Seeds()
	local seeds = {}
	for _, cls in ipairs(SPAWNS) do
		for _, e in ipairs(ents.FindByClass(cls)) do if #seeds < 64 then seeds[#seeds + 1] = e:GetPos() end end
	end
	for _, b in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do seeds[#seeds + 1] = b:GetPos() end
	local nav = TW.Nav
	if nav and nav.Ready and nav.Count > 0 then
		local stride = math.max(1, math_floor(nav.Count / 96))
		for n = 1, nav.Count, stride do seeds[#seeds + 1] = nav.Pos[n] end
	end
	for _, ply in ipairs(player.GetHumans()) do seeds[#seeds + 1] = ply:GetPos() end
	for _, r in ipairs(W.MapRails and W.MapRails() or {}) do seeds[#seeds + 1], seeds[#seeds + 2] = r.Foot, r.Head end
	return seeds
end

W.NAV_WAITS = 4 -- retries (TW_WaysRetry, 15 s apart) a build waits, with no nav being built, before flooding without it

--- Builds (or loads) the map's graph in a job. Force: ignore the disk copy. A build waits for the squads' nav, whose
--- nodes seed the flood: from player spawns alone it stays where they are (a closed spawn room gave 135 floors on
--- gm_genesis) and that small graph would be cached.
function W.Build(force)
	if TW.JobRunning("ways_build") or (TW.CV and TW.CV.Ways and not TW.CV.Ways:GetBool()) then return end
	TW.Job("ways_build", function()
		local stamp, path = MapStamp(), CacheFile()
		if not force and file.Exists(path, "DATA") then
			local g, why = W.Decode(file.Read(path, "DATA"), stamp)
			if g then
				if W.JoinLadders then W.JoinLadders(g, W.MapRails()) end
				W.Bridge(g)
				W.Adopt(g, "cache")
				W.Old = g.Old
				return TW.MsgN(string.format("[TW] Ways: %d floors loaded from the map's cache%s", g.Count, W.Old and ", an old copy: building a new one" or ""))
			end
			TW.MsgN("[TW] Ways: cache refused (" .. tostring(why) .. "), building")
		end
		local nav = TW.Nav
		local building = TW.JobRunning("nav_build")
		if nav and not nav.Ready and (building or (W.NavWaits or 0) < W.NAV_WAITS) then
			if not building then W.NavWaits = (W.NavWaits or 0) + 1 end
			return TW.MsgN("[TW] Ways: waiting for the squads' nav before building")
		end
		local seeds = W.Seeds()
		if #seeds == 0 then return TW.MsgN("[TW] Ways: nothing to start from yet") end
		W.Old = false
		local mins, maxs = TW.Nav.WorldBox()
		local half = mins and math.max(maxs.x - mins.x, maxs.y - mins.y) * 0.5 or 4000
		local spacing = W.SpacingFor(half)
		W.Spacing = spacing
		local started = SysTime()
		local g = W.Flood(W.EngineWorld(), seeds, spacing, TW.Yield)
		if W.JoinLadders then W.JoinLadders(g, W.MapRails()) end
		local text = W.Encode(g, stamp)
		W.Bridge(g)
		W.Adopt(g, "built")
		file.CreateDir("tw_bases/ways")
		file.Write(path, text)
		local k = g.Kinds
		TW.MsgN(string.format("[TW] Ways: %d floors at %d u in %.1f s; walk %d, drop %d, mantle %d, gap %d, ladder %d",
			g.Count, spacing, SysTime() - started, k[1], k[2], k[3], k[4], k[5]))
	end)
end

TW.OnWake("ways", function() W.Build() end)
hook.Add("TW_NavReady", "TW_WaysBuild", function() if not W.Ready then W.Build() end end)
TW.Every("TW_WaysRetry", 15, function()
	if W.Ready and not W.Old or TW.JobRunning("ways_build") then return end
	if #player.GetAll() > 0 or #(TW.ActiveBases and TW.ActiveBases() or {}) > 0 then W.Build(W.Old) end
end)

-- A base off the graph (spawned after the build, or the map's cache was built with the bases elsewhere) gives its
-- settlement no floor, so nothing is ever built there (seen on gm_trench, gm_tankmania). Each such base asks for
-- one rebuild, which seeds from every base; a base still off the graph after it (no ground a soldier stands on) asks no more.
local OffAsked = setmetatable({}, { __mode = "k" })
TW.Every("TW_WaysCover", 30, function()
	if not W.Ready or TW.JobRunning("ways_build") or not (TW.CV and TW.CV.Ways and TW.CV.Ways:GetBool()) then return end
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		if IsValid(base) and not OffAsked[base] and not W.Nearest(base:GetPos(), W.LOOSE_REACH, true) then
			OffAsked[base] = true
			TW.MsgN("[TW] Ways: a base stands off the graph, rebuilding")
			return W.Build(true) -- the old graph routes until the new one is adopted
		end
	end
end)

concommand.Add("tw_ways_rebuild", function(ply)
	if not TW.Allowed(ply, "destructive") then return end
	W.Ready = false
	W.Build(true)
end, nil, "Rebuild the soldiers' map of every floor, ledge, gap and ladder (slow; the result is cached).")

local KIND_COLOR = { Color(255, 208, 64), Color(255, 120, 40), Color(255, 255, 255), Color(80, 200, 255), Color(140, 255, 120) }
concommand.Add("tw_ways_show", function(ply, _, args)
	if not (IsValid(ply) and TW.Allowed(ply, "info")) then return end
	if not W.Ready then return ply:PrintMessage(HUD_PRINTCONSOLE, "Ways not built yet") end
	local radius, at, shown = math.Clamp(tonumber(args[1]) or 1200, 200, 4000), ply:GetPos(), 0
	local r2 = radius * radius
	for n = 1, W.Count do
		local p = W.Pos[n]
		if p:DistToSqr(at) < r2 then
			local adj = W.Adj[n]
			for i = 1, #adj, 2 do
				local q = W.Pos[adj[i]]
				debugoverlay.Line(p + Vector(0, 0, 4), q + Vector(0, 0, 4), 20, KIND_COLOR[adj[i + 1]], true)
				shown = shown + 1
			end
		end
	end
	ply:PrintMessage(HUD_PRINTCONSOLE, string.format("Ways: %d moves near you for 20 s (amber walk, orange drop, white mantle, blue gap, green ladder; needs developer 1)", shown))
end, nil, "Dev: draw the soldiers' moves around you for 20 s (singleplayer or listen host with developer 1).")
