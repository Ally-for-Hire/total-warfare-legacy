-- Cells for a map with no navmesh: TW's own walking grid (TW.Nav, the nodes the soldiers route on) grouped into the same
-- cells as navmesh areas, and each cell's sight found by world traces between cell centres, a slice per tick. One sight
-- rule for every map: a cell sees what an eye above its centre sees, out to GRID_SIGHT.
-- Cost: one pass over the grid's nodes at build; then at most BUILD_MS a tick until every pair within sight is traced.
local K = TW.Know
local bor, lshift, floor = bit.bor, bit.lshift, math.floor

K.GRID_SIGHT, K.GRID_EYE = 6000, 64 -- how far a cell can see, and the eye's height above its centre

--- Is TW's walking grid built, so cells can come from it?
function K.GridReady()
	local nav = TW.Nav
	return nav ~= nil and nav.Ready == true and (nav.Count or 0) > 0
end

--- Groups the grid's nodes into map m's cells (key: sv_know.lua's cell key). False when the grid is not built yet.
function K.GridCells(m, key)
	if not K.GridReady() then return false end
	local nav = TW.Nav
	for n = 1, nav.Count do
		local p = nav.Pos[n]
		local k = key(p.x, p.y, p.z)
		if not m.Of[k] then
			m.N = m.N + 1
			m.Of[k], m.Key[m.N], m.X[m.N], m.Y[m.N], m.Z[m.N] = m.N, k, p.x, p.y, p.z
		end
	end
	m.Grid, m.A, m.B = true, 1, 1
	return true
end

local Out, Start, End = {}, Vector(), Vector()
local Trace = { start = Start, endpos = End, mask = MASK_SOLID_BRUSHONLY, output = Out }
local function Set(row, c) local w = floor((c - 1) / 32) + 1 row[w] = bor(row[w], lshift(1, (c - 1) % 32)) end

--- One slice of the grid's sight build: the next pairs of cells (a < b) within GRID_SIGHT are traced, eye to eye.
function K.GridStep(m, budgetMs)
	local t0, sight2, eye, n = SysTime(), K.GRID_SIGHT * K.GRID_SIGHT, K.GRID_EYE, 0
	local xs, ys, zs, a, b = m.X, m.Y, m.Z, m.A, m.B
	Trace.mask = MASK_SOLID_BRUSHONLY
	while a <= m.N do
		b = b + 1
		if b > m.N then a, b = a + 1, a + 1
		else
			local dx, dy, dz = xs[b] - xs[a], ys[b] - ys[a], zs[b] - zs[a]
			if dx * dx + dy * dy + dz * dz < sight2 then
				Start:SetUnpacked(xs[a], ys[a], zs[a] + eye)
				End:SetUnpacked(xs[b], ys[b], zs[b] + eye)
				util.TraceLine(Trace)
				if not Out.Hit then Set(m.Vis[a], b) Set(m.Vis[b], a) end
			end
		end
		n = n + 1
		if n % 64 == 0 and SysTime() - t0 > budgetMs / 1000 then break end
	end
	m.A, m.B = a, b
	m.BuildMs = m.BuildMs + (SysTime() - t0) * 1000
	if a > m.N then m.Ready = true end
end

--- The grid cell under a point: its own storey band, else the band below (a standing eye is above the ground node).
function K.GridCellAt(m, key, x, y, z)
	return m.Of[key(x, y, z)] or m.Of[key(x, y, z - K.BAND)]
end

return K
