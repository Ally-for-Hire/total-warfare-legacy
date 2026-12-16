-- Ways blocks: a structure standing on mapped floors takes them out of the soldiers' routes. A block is an oriented
-- footprint (centre X, Y, half sizes HX, HY, Yaw in degrees, height range Z0..Z1); the floors under it leave every route
-- and search until it is given back. Blocked[n] counts the blocks on floor n, so overlapping footprints give a floor
-- back only when the last goes. Each block keeps the floors it covered, so giving it back touches only those. Blocks
-- outlive a new graph (W.Adopt calls W.Reblock). A short log of recent blocks lets a soldier on a route planned before a
-- structure went up find out whether it now crosses one (W.StillOpen). A block may hold a list of footprints (one per
-- standing piece of a structure), so the floors inside a hollow structure stay open.
TW = TW or {}
local W = TW.Ways or {}
TW.Ways = W
W.MAX_BLOCKS, W.BLOCK_HALF, W.BLOCK_BELOW, W.BLOCK_LOG, W.BLOCK_PARTS = 1024, 4096, 64, 32, 64
W.Blocks, W.Blocked, W.BlockGen, W.BlockLog = W.Blocks or {}, W.Blocked or {}, W.BlockGen or 0, W.BlockLog or {}
W.BlockN = 0
for _ in pairs(W.Blocks) do W.BlockN = W.BlockN + 1 end
local abs, floor, ceil, min, max, rad = math.abs, math.floor, math.ceil, math.min, math.max, math.rad
local EMPTY = {}

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- Whether point P (x, y, z) stands on the floor block F covers (a list block: on any of its parts).
local function Inside(f, p)
	if f.Parts then
		for _, part in ipairs(f.Parts) do if Inside(part, p) then return true end end
		return false
	end
	local dx, dy = p.x - f.X, p.y - f.Y
	return abs(dx * f.C + dy * f.S) <= f.HX and abs(-dx * f.S + dy * f.C) <= f.HY and p.z >= f.Z0 - W.BLOCK_BELOW and p.z <= f.Z1
end

--- Whether P stands on a floor any block covers.
function W.PointBlocked(p)
	for _, f in pairs(W.Blocks) do if Inside(f, p) then return true end end
	return false
end

-- Whether the straight way from P to Q runs through one footprint F: sampled every few units (a block is thicker than
-- that), after two cheap tests that rule out a footprint the way passes far from or above or below.
local SAMPLE = 8
local function ThroughPart(f, p, q)
	local z0, z1 = f.Z0 - W.BLOCK_BELOW, f.Z1
	if (p.z > z1 and q.z > z1) or (p.z < z0 and q.z < z0) then return false end
	local mx, my, hx, hy = (p.x + q.x) * 0.5 - f.X, (p.y + q.y) * 0.5 - f.Y, (q.x - p.x) * 0.5, (q.y - p.y) * 0.5
	local reach = math.sqrt(f.HX * f.HX + f.HY * f.HY) + math.sqrt(hx * hx + hy * hy)
	if mx * mx + my * my > reach * reach then return false end
	local len = math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2 + (q.z - p.z) ^ 2)
	local n = max(1, ceil(len / SAMPLE))
	for i = 1, n - 1 do
		local t = i / n
		local dx, dy = p.x + (q.x - p.x) * t - f.X, p.y + (q.y - p.y) * t - f.Y
		local z = p.z + (q.z - p.z) * t
		if abs(dx * f.C + dy * f.S) <= f.HX and abs(-dx * f.S + dy * f.C) <= f.HY and z >= z0 and z <= z1 then return true end
	end
	return false
end

local function Through(f, p, q)
	if f.Parts then
		for _, part in ipairs(f.Parts) do if ThroughPart(part, p, q) then return true end end
		return false
	end
	return ThroughPart(f, p, q)
end

--- Whether the straight way from P to Q runs through any block.
function W.SegmentBlocked(p, q)
	for _, f in pairs(W.Blocks) do if Through(f, p, q) then return true end end
	return false
end

-- Counts F's part on every floor under it (the columns of its turned box's bounds), adding the floors to Nodes.
local function MarkPart(f, nodes)
	local s, cols, pos, blocked = W.Spacing, W.Cols, W.Pos, W.Blocked
	local ex, ey = f.HX * abs(f.C) + f.HY * abs(f.S), f.HX * abs(f.S) + f.HY * abs(f.C)
	for gx = floor((f.X - ex) / s), ceil((f.X + ex) / s) do
		for gy = floor((f.Y - ey) / s), ceil((f.Y + ey) / s) do
			for _, node in ipairs(cols[W.ColKey(gx, gy)] or EMPTY) do
				if Inside(f, pos[node]) then blocked[node], nodes[#nodes + 1] = (blocked[node] or 0) + 1, node end
			end
		end
	end
end

-- A wall thinner than the lattice leaves two open floors with a link straight through it: the walks, drops and mantles
-- that pass through F are taken out of the graph (F.Cuts keeps them) and put back when F goes. Ladders and the like are
-- left alone; so is any link with an end on a floor F blocks.
local CUT_COLS = 2
local function Cut(f)
	local parts, cuts, seen, s = f.Parts or { f }, {}, {}, W.Spacing
	for _, part in ipairs(parts) do
		local ex, ey = part.HX * abs(part.C) + part.HY * abs(part.S), part.HX * abs(part.S) + part.HY * abs(part.C)
		for gx = floor((part.X - ex) / s) - CUT_COLS, ceil((part.X + ex) / s) + CUT_COLS do
			for gy = floor((part.Y - ey) / s) - CUT_COLS, ceil((part.Y + ey) / s) + CUT_COLS do
				for _, n in ipairs(W.Cols[W.ColKey(gx, gy)] or EMPTY) do
					if not seen[n] then
						seen[n] = true
						local adj, p = W.Adj[n], W.Pos[n]
						for i = #adj - 1, 1, -2 do
							local m, kind = adj[i], adj[i + 1]
							local q = W.Pos[m]
							if kind ~= W.LADDER and not Inside(f, p) and not Inside(f, q) and Through(f, p, q) then
								table.remove(adj, i + 1)
								table.remove(adj, i)
								W.Kinds[kind] = max(0, W.Kinds[kind] - 1)
								cuts[#cuts + 1] = { n, m, kind }
							end
						end
					end
				end
			end
		end
	end
	return cuts
end

-- Puts back the links F cut in the live graph (when it is still the graph they were cut from).
local function Restore(f)
	if f.Cuts and f.CutAdj == W.Adj then
		for _, cut in ipairs(f.Cuts) do W.Link(W, cut[1], cut[2], cut[3]) end
	end
	f.Cuts, f.CutAdj = nil, nil
end

local function Mark(f)
	local nodes = {}
	for _, part in ipairs(f.Parts or { f }) do MarkPart(part, nodes) end
	f.Nodes = nodes
	f.Cuts, f.CutAdj = Cut(f), W.Adj
	return #nodes
end

local function Unmark(f)
	local blocked = W.Blocked
	for _, node in ipairs(f.Nodes or EMPTY) do
		local count = (blocked[node] or 0) - 1
		blocked[node] = count > 0 and count or nil
	end
	f.Nodes = nil
	for _, cut in ipairs(f.CutAdj == W.Adj and f.Cuts or EMPTY) do
		local n, m, kind = cut[1], cut[2], cut[3]
		local holder
		if W.Adj[n] and W.Adj[m] then
			for _, other in pairs(W.Blocks) do if Through(other, W.Pos[n], W.Pos[m]) then holder = other break end end
			if holder then holder.Cuts[#holder.Cuts + 1] = cut else W.Link(W, n, m, kind) end
		end
	end
	f.Cuts, f.CutAdj = nil, nil
end

local function Forget() W.Cache, W.CacheN = {}, 0 end

-- One block from a rect table, or nil when a number in it is missing.
local function Shape(rect)
	for _, k in ipairs({ "X", "Y", "HX", "HY", "Yaw", "Z0", "Z1" }) do if not Finite(rect[k]) then return nil end end
	local half, a = W.BLOCK_HALF, rad(rect.Yaw)
	return { X = rect.X, Y = rect.Y, HX = min(half, max(0, rect.HX)), HY = min(half, max(0, rect.HY)), Yaw = rect.Yaw,
		C = math.cos(a), S = math.sin(a), Z0 = min(rect.Z0, rect.Z1), Z1 = max(rect.Z0, rect.Z1) }
end

--- Blocks the floors under footprint Rect for Key (replacing Key's earlier block). Rect is one footprint or a list of at
--- most BLOCK_PARTS of them (a structure's standing pieces): the floors under any count, and a link between two open
--- floors straight through one is cut. Returns how many floors it covers, or nil when the key, a footprint or a number in
--- it is missing, the list is too long, or the registry is full.
function W.Block(key, rect)
	if key == nil or type(rect) ~= "table" then return nil end
	local f
	if rect[1] ~= nil then
		if #rect > W.BLOCK_PARTS then return nil end
		f = { Parts = {} }
		for i, r in ipairs(rect) do
			f.Parts[i] = type(r) == "table" and Shape(r)
			if not f.Parts[i] then return nil end
		end
	else
		f = Shape(rect)
		if not f then return nil end
	end
	if W.Blocks[key] then W.Unblock(key) end
	if W.BlockN >= W.MAX_BLOCKS then return nil end
	W.Blocks[key], W.BlockN, W.BlockGen = f, W.BlockN + 1, W.BlockGen + 1
	local log = W.BlockLog
	log[#log + 1] = { Gen = W.BlockGen, F = f }
	if #log > W.BLOCK_LOG then table.remove(log, 1) end
	Forget()
	return Mark(f)
end

--- Gives Key's floors back. Returns false when Key blocks nothing.
function W.Unblock(key)
	local f = key ~= nil and W.Blocks[key]
	if not f then return false end
	W.Blocks[key], W.BlockN = nil, W.BlockN - 1
	Unmark(f)
	Forget()
	return true
end

--- Marks every block again on the live graph (after it is replaced), then lets the built works (sv_ways_ladders.lua) join it.
function W.Reblock()
	W.Blocked = {}
	for _, f in pairs(W.Blocks) do Restore(f) end -- a graph taken again as it was has its cut links back before they are cut anew
	for _, f in pairs(W.Blocks) do Mark(f) end
	if W.GraphReplaced then W.GraphReplaced() end
end

-- Blocks laid by an older copy of this file (a hot reload) lack the turned axes and floor lists: give them both.
local stale = false
for _, f in pairs(W.Blocks) do
	if not f.Nodes then stale, f.C, f.S = true, math.cos(rad(f.Yaw)), math.sin(rad(f.Yaw)) end
end
if stale and W.ColKey then W.Reblock() end

--- Whether any of Steps from index From on stands on floor blocked after block generation Since. True when the log
--- no longer reaches back that far (assume the worst).
function W.Crosses(steps, from, since)
	if since >= W.BlockGen then return false end
	local log = W.BlockLog
	if not log[1] or log[1].Gen > since + 1 then return true end
	for _, entry in ipairs(log) do
		local f = entry.F
		if entry.Gen > since and f.Nodes then -- still standing (Unmark clears Nodes)
			for i = max(1, from), #steps do if Inside(f, steps[i]) then return true end end
		end
	end
	return false
end

--- Whether route state St ({ Steps, I, BlockGen }) still runs on open floor. A route still being searched, or one that
--- crosses no block laid since it was asked for, is open; an open one is brought up to date.
function W.StillOpen(st)
	if st.BlockGen == W.BlockGen or not st.Steps then return true end
	if W.Crosses(st.Steps, st.I or 1, st.BlockGen or 0) then return false end
	st.BlockGen = W.BlockGen
	return true
end
