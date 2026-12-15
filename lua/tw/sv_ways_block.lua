-- Ways blocks: a structure standing on mapped floors takes them out of the soldiers' routes. A block is an oriented
-- footprint (centre X, Y, half sizes HX, HY, Yaw in degrees, height range Z0..Z1); the floors under it leave every route
-- and search until it is given back. Blocked[n] counts the blocks on floor n, so overlapping footprints give a floor
-- back only when the last goes. Each block keeps the floors it covered, so giving it back touches only those. Blocks
-- outlive a new graph (W.Adopt calls W.Reblock). A short log of recent blocks lets a soldier on a route planned before a
-- structure went up find out whether it now crosses one (W.StillOpen).
TW = TW or {}
local W = TW.Ways or {}
TW.Ways = W
W.MAX_BLOCKS, W.BLOCK_HALF, W.BLOCK_BELOW, W.BLOCK_LOG = 1024, 4096, 64, 32
W.Blocks, W.Blocked, W.BlockGen, W.BlockLog = W.Blocks or {}, W.Blocked or {}, W.BlockGen or 0, W.BlockLog or {}
W.BlockN = 0
for _ in pairs(W.Blocks) do W.BlockN = W.BlockN + 1 end
local abs, floor, ceil, min, max, rad = math.abs, math.floor, math.ceil, math.min, math.max, math.rad
local EMPTY = {}

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- Whether point P (x, y, z) stands on the floor block F covers.
local function Inside(f, p)
	local dx, dy = p.x - f.X, p.y - f.Y
	return abs(dx * f.C + dy * f.S) <= f.HX and abs(-dx * f.S + dy * f.C) <= f.HY and p.z >= f.Z0 - W.BLOCK_BELOW and p.z <= f.Z1
end

-- Counts F on every floor under it (the columns of its turned box's bounds) and keeps that list; returns how many.
local function Mark(f)
	local s, cols, pos, blocked, nodes = W.Spacing, W.Cols, W.Pos, W.Blocked, {}
	local ex, ey = f.HX * abs(f.C) + f.HY * abs(f.S), f.HX * abs(f.S) + f.HY * abs(f.C)
	for gx = floor((f.X - ex) / s), ceil((f.X + ex) / s) do
		for gy = floor((f.Y - ey) / s), ceil((f.Y + ey) / s) do
			for _, node in ipairs(cols[W.ColKey(gx, gy)] or EMPTY) do
				if Inside(f, pos[node]) then blocked[node], nodes[#nodes + 1] = (blocked[node] or 0) + 1, node end
			end
		end
	end
	f.Nodes = nodes
	return #nodes
end

local function Unmark(f)
	local blocked = W.Blocked
	for _, node in ipairs(f.Nodes or EMPTY) do
		local count = (blocked[node] or 0) - 1
		blocked[node] = count > 0 and count or nil
	end
	f.Nodes = nil
end

local function Forget() W.Cache, W.CacheN = {}, 0 end

--- Blocks the floors under footprint Rect for Key (replacing Key's earlier block). Returns how many floors it covers,
--- or nil when the key, the footprint or a number in it is missing, or the registry is full.
function W.Block(key, rect)
	if key == nil or type(rect) ~= "table" then return nil end
	for _, k in ipairs({ "X", "Y", "HX", "HY", "Yaw", "Z0", "Z1" }) do if not Finite(rect[k]) then return nil end end
	if W.Blocks[key] then W.Unblock(key) end
	if W.BlockN >= W.MAX_BLOCKS then return nil end
	local half, a = W.BLOCK_HALF, rad(rect.Yaw)
	local f = { X = rect.X, Y = rect.Y, HX = min(half, max(0, rect.HX)), HY = min(half, max(0, rect.HY)), Yaw = rect.Yaw,
		C = math.cos(a), S = math.sin(a), Z0 = min(rect.Z0, rect.Z1), Z1 = max(rect.Z0, rect.Z1) }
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

--- Marks every block again on the live graph (after it is replaced).
function W.Reblock()
	W.Blocked = {}
	for _, f in pairs(W.Blocks) do Mark(f) end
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
