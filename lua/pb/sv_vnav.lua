-- PB vehicle lanes (docs/VNAV.md): a vehicle-only navigation lattice. The NPC navmesh is sized for people, so wide
-- hulls were routed into gaps they could not pass. Lanes are built by sweeping vehicle-sized hulls, cached per map,
-- and corrected by experience: edges vehicles drove cleanly become proven, wedges count against an edge until it is
-- dropped. Routing prefers proven, roomy ground and pays for exposure to known enemies.
--
-- Layout (compact, no per-cell tables): lattice of Step units from (X0, Y0), W x H cells, cell i = Y * W + X + 1.
--   Z[i]   ground height, or false when the cell is not drivable
--   Cl     string, byte i = clearance class 0..4 of the cell (largest RADII hull that fits there)
--   E      string, byte (i - 1) * 8 + d = class of the edge from cell i in direction d (0 = no edge)
--   Trust  [edge key] = proven (+) / failed (-) count; key = lower cell * 8 + forward direction

PB.VNav = PB.VNav or { Ready = false, Trust = {}, Stats = { Searches = 0, Fails = 0, Fallbacks = 0, Iter = 0 } }
local VN = PB.VNav
local math_floor, math_abs, math_max, math_min, math_sqrt = math.floor, math.abs, math.max, math.min, math.sqrt
local string_byte, SysTime, Vector = string.byte, SysTime, Vector

local VERSION = 2 -- 2: water cells are not drivable
local BASE_STEP, MAX_CELLS = 160, 90000
VN.RADII = { 72, 120, 168, 216 }      -- clearance classes: hull half-size in units
local RADII = VN.RADII
local DX = { 1, 1, 0, -1, -1, -1, 0, 1 }
local DY = { 0, 1, 1, 1, 0, -1, -1, -1 }
local DLEN = { 1, 1.4142, 1, 1.4142, 1, 1.4142, 1, 1.4142 }
local function Opp(d) return (d + 3) % 8 + 1 end
local UNKNOWN_K, TIGHT_K, FAIL_K, STEEP_K, DROP_AT = 0.35, 0.25, 1.5, 2, -3
local TRUST_MAX, TRUST_MIN = 10, -6

local Yield = function() PB.Sched.Yield() end

--- Clearance class a vehicle of half-width HalfW needs (1..4); nil when it is wider than every class.
function VN.NeedClass(halfW)
	for k, r in ipairs(RADII) do if r >= halfW then return k end end
	return nil
end

-- Cell helpers -------------------------------------------------------------------------------------------------------

local function CellXY(x, y) return math_floor(x / VN.Step) - VN.X0, math_floor(y / VN.Step) - VN.Y0 end
local function Index(CX, CY)
	if CX < 0 or CY < 0 or CX >= VN.W or CY >= VN.H then return nil end
	return CY * VN.W + CX + 1
end
local function Center(i)
	local CX, CY = (i - 1) % VN.W, math_floor((i - 1) / VN.W)
	return (CX + VN.X0 + 0.5) * VN.Step, (CY + VN.Y0 + 0.5) * VN.Step
end
local function EdgeClass(i, d) return string_byte(VN.E, (i - 1) * 8 + d) or 0 end
local function Neighbor(i, d)
	local CX, CY = (i - 1) % VN.W, math_floor((i - 1) / VN.W)
	return Index(CX + DX[d], CY + DY[d])
end
local function EdgeKey(i, d)
	if d <= 4 then return i * 8 + d end
	return Neighbor(i, d) * 8 + Opp(d)
end
VN.EdgeKey, VN.Neighbor, VN.EdgeClass = EdgeKey, Neighbor, EdgeClass

--- Installs a lattice (from a build, the cache, or a test).
function VN.FromArrays(t)
	VN.Step, VN.X0, VN.Y0, VN.W, VN.H = t.Step, t.X0, t.Y0, t.W, t.H
	VN.Z, VN.Cl, VN.E = t.Z, t.Cl, t.E
	VN.Gen = (VN.Gen or 0) + 1
	VN.Ready = true
end

--- Nearest drivable cell to Pos for class Need: the cell itself, else the closest within Rings, at a height near Pos.
function VN.Nearest(pos, need, rings)
	if not VN.Ready or not PB.Nav.InWorld(pos) then return nil end
	local CX, CY = CellXY(pos.x, pos.y)
	local best, bestD
	for r = 0, rings or 3 do
		for OX = -r, r do
			for OY = -r, r do
				if math_max(math_abs(OX), math_abs(OY)) == r then
					local i = Index(CX + OX, CY + OY)
					local z = i and VN.Z[i]
					if z and math_abs(z - pos.z) < 220 and (string_byte(VN.Cl, i) or 0) >= need then
						local d = OX * OX + OY * OY
						if not bestD or d < bestD then best, bestD = i, d end
					end
				end
			end
		end
		if best then return best end
	end
end

-- Building (time-sliced job) -----------------------------------------------------------------------------------------

local GTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HTr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local Mins, Maxs = {}, {}
for K, R in ipairs(RADII) do Mins[K], Maxs[K] = Vector(-R, -R, 0), Vector(R, R, 64) end
local TA, TB = Vector(), Vector()
local Traces = 0
local function Counted() Traces = Traces + 1 if Traces % 8 == 0 then Yield() end end

local function Ground(x, y, zHint)
	TA:SetUnpacked(x, y, zHint + 150) TB:SetUnpacked(x, y, zHint - 260)
	GTr.start, GTr.endpos = TA, TB
	util.TraceLine(GTr)
	Counted()
	local o = GTr.output
	if not o.Hit or o.StartSolid or o.HitNormal.z < 0.72 then return nil end
	return o.HitPos.z
end

local function Fits(x, y, z, k)
	TA:SetUnpacked(x, y, z + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TA, Mins[k], Maxs[k]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

local function Sweeps(AX, AY, AZ, BX, BY, BZ, k)
	TA:SetUnpacked(AX, AY, AZ + 28) TB:SetUnpacked(BX, BY, BZ + 28)
	HTr.start, HTr.endpos, HTr.mins, HTr.maxs = TA, TB, Mins[k], Maxs[k]
	util.TraceHull(HTr)
	Counted()
	return not HTr.output.Hit
end

--- Builds the lattice over the area the NPC graph covers (its nodes seed ground heights). Runs inside a PB job.
function VN.Build()
	local nav = PB.Nav
	if not nav.Ready or nav.Count == 0 then return end
	local T0 = SysTime()
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for n = 1, nav.Count do
		local p = nav.Pos[n]
		if nav.InWorld(p) then
			minX, minY, maxX, maxY = math_min(minX, p.x), math_min(minY, p.y), math_max(maxX, p.x), math_max(maxY, p.y)
		end
	end
	local step = math_max(BASE_STEP, math.ceil(math_sqrt((maxX - minX) * (maxY - minY) / MAX_CELLS)))
	local X0, Y0 = math_floor(minX / step) - 2, math_floor(minY / step) - 2
	local w, h = math_floor(maxX / step) + 3 - X0, math_floor(maxY / step) + 3 - Y0
	local n = w * h
	-- Seed heights from the NPC graph (the node nearest each cell centre), then let neighbours of seeded cells try too.
	local hint, hintD = {}, {}
	for node = 1, nav.Count do
		local p = nav.Pos[node]
		if nav.InWorld(p) then
			local CX, CY = math_floor(p.x / step) - X0, math_floor(p.y / step) - Y0
			local i = CY * w + CX + 1
			local mx, my = (CX + X0 + 0.5) * step, (CY + Y0 + 0.5) * step
			local d = (p.x - mx) ^ 2 + (p.y - my) ^ 2
			if not hintD[i] or d < hintD[i] then hint[i], hintD[i] = p.z, d end
		end
	end
	for i in pairs(hintD) do
		local CX, CY = (i - 1) % w, math_floor((i - 1) / w)
		for d = 1, 8 do
			local NX, NY = CX + DX[d], CY + DY[d]
			if NX >= 0 and NY >= 0 and NX < w and NY < h then
				local j = NY * w + NX + 1
				if not hint[j] then hint[j] = hint[i] end
			end
		end
	end
	Yield()

	local z, cl = {}, {}
	for i = 1, n do z[i], cl[i] = false, 0 end
	for i, ZH in pairs(hint) do
		local CX, CY = (i - 1) % w, math_floor((i - 1) / w)
		local x, y = (CX + X0 + 0.5) * step, (CY + Y0 + 0.5) * step
		local g = Ground(x, y, ZH)
		-- Water deeper than a hull's belly drowns engines and floats tanks off their tracks: not a lane.
		if g then TA:SetUnpacked(x, y, g + 24) if bit.band(util.PointContents(TA), CONTENTS_WATER) ~= 0 then g = nil end end
		if g then
			local k = 0
			while k < #RADII and Fits(x, y, g, k + 1) do k = k + 1 end
			if k > 0 then z[i], cl[i] = g, k end
		end
	end

	local e = {}
	for i = 1, n * 8 do e[i] = 0 end
	local edges = 0
	for i = 1, n do
		local ZA = z[i]
		if ZA then
			local CX, CY = (i - 1) % w, math_floor((i - 1) / w)
			local AX, AY = (CX + X0 + 0.5) * step, (CY + Y0 + 0.5) * step
			for d = 1, 4 do
				local NX, NY = CX + DX[d], CY + DY[d]
				local j = (NX >= 0 and NY >= 0 and NX < w and NY < h) and NY * w + NX + 1 or nil
				local ZB = j and z[j]
				if ZB then
					local len = step * DLEN[d]
					local BX, BY = (NX + X0 + 0.5) * step, (NY + Y0 + 0.5) * step
					if math_abs(ZB - ZA) <= len * 0.6 then
						local g = Ground((AX + BX) * 0.5, (AY + BY) * 0.5, (ZA + ZB) * 0.5)
						if g and math_abs(g - (ZA + ZB) * 0.5) < 48 then
							for k = math_min(cl[i], cl[j]), 1, -1 do
								if Sweeps(AX, AY, ZA, BX, BY, ZB, k) then
									e[(i - 1) * 8 + d], e[(j - 1) * 8 + Opp(d)] = k, k
									edges = edges + 1
									break
								end
							end
						end
					end
				end
			end
		end
	end

	local bytes = {}
	for i = 1, n * 8 do bytes[i] = string.char(e[i]) end
	local clB = {}
	for i = 1, n do clB[i] = string.char(cl[i]) end
	local t = { V = VERSION, Map = game.GetMap(), MapSize = file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME"), Step = step,
		X0 = X0, Y0 = Y0, W = w, H = h, Z = z, Cl = table.concat(clB), E = table.concat(bytes) }
	VN.FromArrays(t)
	VN.Save(t)
	VN.Stats.BuildS, VN.Stats.Cells, VN.Stats.Edges = SysTime() - T0, n, edges
	print(string.format("[PB] vehicle lanes: %dx%d cells of %d u, %d edges, built in %.1f s (cached)", w, h, step, edges, SysTime() - T0))
end

-- Cache --------------------------------------------------------------------------------------------------------------

local function CachePath() return "pb/vnav/" .. game.GetMap() .. ".dat" end
local function TrustPath() return "pb/vnav/" .. game.GetMap() .. "_trust.txt" end

function VN.Save(t)
	file.CreateDir("pb/vnav")
	local z = {}
	for i = 1, t.W * t.H do z[i] = t.Z[i] and math_floor(t.Z[i] + 0.5) or false end
	local out = { V = t.V, Map = t.Map, MapSize = t.MapSize, NavSource = PB.Nav.Source, NavCount = PB.Nav.Count, Step = t.Step, X0 = t.X0, Y0 = t.Y0, W = t.W, H = t.H, Z = z,
		Cl = util.Base64Encode(t.Cl, true), E = util.Base64Encode(t.E, true) }
	file.Write(CachePath(), util.Compress(util.TableToJSON(out)))
end

function VN.Load()
	local raw = file.Read(CachePath(), "DATA")
	local t = raw and util.JSONToTable(util.Decompress(raw) or "")
	if not t or t.V ~= VERSION or t.MapSize ~= file.Size("maps/" .. game.GetMap() .. ".bsp", "GAME") then return false end
	-- Lanes are seeded from the general graph: a new navmesh (or other source) on this map means a better seed, so build
	-- once more (a few seconds, sliced) and cache that.
	if t.NavSource and (t.NavSource ~= PB.Nav.Source or math.abs((t.NavCount or 0) - PB.Nav.Count) > PB.Nav.Count * 0.2) then return false end
	-- An untrusted cache must not drive a huge loop: sane dimensions, numbers and arrays, else rebuild.
	local function N(x) return type(x) == "number" and x == x and x > -1e7 and x < 1e7 end
	if not (N(t.W) and N(t.H) and N(t.Step) and N(t.X0) and N(t.Y0) and t.W >= 1 and t.H >= 1 and t.Step > 0
		and t.W * t.H <= MAX_CELLS * 4 and type(t.Z) == "table" and type(t.Cl) == "string" and type(t.E) == "string") then return false end
	t.Cl, t.E = util.Base64Decode(t.Cl), util.Base64Decode(t.E)
	if not (t.Cl and t.E and #t.E == t.W * t.H * 8) then return false end
	for i = 1, t.W * t.H do if t.Z[i] == nil then t.Z[i] = false end end
	VN.FromArrays(t)
	local TR = util.JSONToTable(file.Read(TrustPath(), "DATA") or "") or {}
	VN.Trust = {}
	for k, v in pairs(type(TR) == "table" and TR or {}) do
		local key, val = tonumber(k), tonumber(v)
		if key and val then VN.Trust[key] = math.Clamp(val, TRUST_MIN, TRUST_MAX) end
	end
	print(string.format("[PB] vehicle lanes: loaded %dx%d cells of %d u from cache", t.W, t.H, t.Step))
	return true
end

function VN.SaveTrust()
	if not VN.TrustDirty then return end
	VN.TrustDirty = false
	file.CreateDir("pb/vnav")
	file.Write(TrustPath(), util.TableToJSON(VN.Trust))
end

-- Experience ---------------------------------------------------------------------------------------------------------

local function DirBetween(i, j)
	for d = 1, 8 do if Neighbor(i, d) == j then return d end end
end

--- A vehicle moved from cell A to the neighbouring cell B along an edge: one more proof that edge drives.
function VN.Drove(PA, PB_)
	if not VN.Ready then return end
	local CX, CY = CellXY(PA.x, PA.y)
	local i = Index(CX, CY)
	local BX, BY = CellXY(PB_.x, PB_.y)
	local j = Index(BX, BY)
	if not (i and j) or i == j then return end
	local d = DirBetween(i, j)
	if not d or EdgeClass(i, d) == 0 then return end
	local k = EdgeKey(i, d)
	VN.Trust[k] = math_min((VN.Trust[k] or 0) + 1, TRUST_MAX)
	VN.TrustDirty = true
end

--- A vehicle wedged at Pos facing Fwd: the edge it was trying counts against itself.
function VN.Wedged(pos, fwd)
	if not VN.Ready then return end
	local CX, CY = CellXY(pos.x, pos.y)
	local i = Index(CX, CY)
	if not i then return end
	local best, bestDot
	for d = 1, 8 do
		local l = DLEN[d]
		local dot = (DX[d] * fwd.x + DY[d] * fwd.y) / l
		if EdgeClass(i, d) > 0 and (not bestDot or dot > bestDot) then best, bestDot = d, dot end
	end
	if not best or bestDot < 0.5 then return end
	local k = EdgeKey(i, best)
	VN.Trust[k] = math_max(math_min(VN.Trust[k] or 0, 0) - 1, TRUST_MIN)
	VN.TrustDirty = true
end

-- Search -------------------------------------------------------------------------------------------------------------

local Stamp, GS, Came, HeapN, HeapF = {}, {}, {}, {}, {}
local SGen = 0

local function Push(size, n, f)
	size = size + 1
	local i = size
	while i > 1 do
		local p = math_floor(i / 2)
		if HeapF[p] <= f then break end
		HeapN[i], HeapF[i] = HeapN[p], HeapF[p]
		i = p
	end
	HeapN[i], HeapF[i] = n, f
	return size
end
local function Pop(size)
	local top = HeapN[1]
	local LN, LF = HeapN[size], HeapF[size]
	size = size - 1
	local i = 1
	while true do
		local c = i * 2
		if c > size then break end
		if c < size and HeapF[c + 1] < HeapF[c] then c = c + 1 end
		if HeapF[c] >= LF then break end
		HeapN[i], HeapF[i] = HeapN[c], HeapF[c]
		i = c
	end
	if size > 0 then HeapN[i], HeapF[i] = LN, LF end
	return top, size
end

local function AvoidPenalty(x, y, avoid)
	local p = 0
	for i = 1, #avoid do
		local a = avoid[i]
		local D2 = (x - a[1].x) ^ 2 + (y - a[1].y) ^ 2
		if D2 < a[2] then p = p + a[3] * (1 - D2 / a[2]) end
	end
	return p
end

--- A* over the lattice for class Need. Returns the cell list from start to goal, or nil.
function VN.Search(s, g, need, avoid, maxIter)
	SGen = SGen + 1
	local gen, gen0 = SGen, VN.Gen
	-- Pinned for this search: the lattice can be rebuilt while a search is paused between slices.
	local w, step, z, trust, e = VN.W, VN.Step, VN.Z, VN.Trust, VN.E
	local GX, GY = (g - 1) % w, math_floor((g - 1) / w)
	local function H(i)
		local dXc, dYc = math_abs((i - 1) % w - GX), math_abs(math_floor((i - 1) / w) - GY)
		return (math_max(dXc, dYc) + 0.4142 * math_min(dXc, dYc)) * step
	end
	Stamp[s], GS[s], Came[s] = gen, 0, nil
	local size = Push(0, s, H(s))
	local iter = 0
	while size > 0 do
		local cur
		cur, size = Pop(size)
		if cur == g then
			local out, n = {}, g
			while n do out[#out + 1] = n n = Came[n] end
			for i = 1, math_floor(#out / 2) do out[i], out[#out - i + 1] = out[#out - i + 1], out[i] end
			VN.LastIter = iter
			return out
		end
		iter = iter + 1
		if iter > (maxIter or 60000) then break end
		if iter % 256 == 0 then
			Yield()
			if VN.Gen ~= gen0 then return nil end
		end
		local CG, ZC = GS[cur], z[cur]
		local base = (cur - 1) * 8
		for d = 1, 8 do
			local k = string_byte(e, base + d) or 0
			local nb = k >= need and Neighbor(cur, d)
			if nb and z[nb] then
				local t = trust[EdgeKey(cur, d)]
				if not (t and t <= DROP_AT) then
					local len = step * DLEN[d]
					local mul = 1 + (t == nil and UNKNOWN_K or (t < 0 and -t * FAIL_K or 0)) + (k == need and TIGHT_K or 0)
					mul = mul + math_abs(z[nb] - ZC) / len * STEEP_K
					if avoid and #avoid > 0 then
						local x, y = Center(nb)
						mul = mul + AvoidPenalty(x, y, avoid)
					end
					local TG = CG + len * mul
					if Stamp[nb] ~= gen or TG < GS[nb] then
						Stamp[nb], GS[nb], Came[nb] = gen, TG, cur
						size = Push(size, nb, TG + H(nb))
					end
				end
			end
		end
	end
	VN.LastIter = iter
	return nil
end

--- True when a straight drive from cell A to cell B stays on edges of class Need (samples every half cell).
function VN.Straight(a, b, need)
	local AX, AY = Center(a)
	local BX, BY = Center(b)
	local l = math_sqrt((BX - AX) ^ 2 + (BY - AY) ^ 2)
	local steps = math.ceil(l / (VN.Step * 0.5))
	local prev = a
	for s = 1, steps do
		local f = s / steps
		local CX, CY = CellXY(AX + (BX - AX) * f, AY + (BY - AY) * f)
		local i = Index(CX, CY)
		if not i then return false end
		if i ~= prev then
			local d = DirBetween(prev, i)
			if not d or EdgeClass(prev, d) < need then return false end
			local t = VN.Trust[EdgeKey(prev, d)]
			if t and t < 0 then return false end
			prev = i
		end
	end
	return true
end

--- Cell list -> few long legs: each leg is as long as the lattice allows a straight drive (at most 24 cells).
function VN.Smooth(cells, need, to)
	local out, a, i = {}, 1, 1
	while a < #cells do
		local far = a + 1
		for k = math_min(#cells, a + 24), a + 2, -1 do
			if VN.Straight(cells[a], cells[k], need) then far = k break end
		end
		local x, y = Center(cells[far])
		out[#out + 1] = Vector(x, y, VN.Z[cells[far]] + 8)
		a = far
		i = i + 1
		if i % 8 == 0 then Yield() end
	end
	if to then out[#out] = to end
	return out
end

-- Requests (same contract as PB.Nav.Request; falls back to it when the lattice cannot answer) -------------------------

VN.Queue = VN.Queue or {}

function VN.Request(requester, from, to, avoid, callback, opts)
	local need = opts and opts.Need
	if not (VN.Ready and need) then return PB.Nav.Request(requester, from, to, avoid, callback, opts) end
	for i = #VN.Queue, 1, -1 do if VN.Queue[i].Requester == requester then table.remove(VN.Queue, i) end end
	VN.Queue[#VN.Queue + 1] = { Requester = requester, From = from, To = to, Avoid = avoid, Callback = callback, Opts = opts }
	if not PB.Sched.JobRunning("vnav_solve") then PB.Sched.Job("vnav_solve", VN.Drain) end
end

function VN.Drain()
	local st = VN.Stats
	while #VN.Queue > 0 do
		local req = table.remove(VN.Queue, 1)
		local need = req.Opts.Need
		local s, g = VN.Nearest(req.From, need), VN.Nearest(req.To, need, 6)
		local cells = s and g and (s == g and { s } or VN.Search(s, g, need, req.Avoid))
		st.Searches, st.Iter = st.Searches + 1, st.Iter + (VN.LastIter or 0)
		if cells then
			req.Callback(VN.Smooth(cells, need, req.To), "lane")
		else
			-- Off the lattice or no lane for this hull: the general graph still gives a route rather than none.
			st.Fails, st.Fallbacks = st.Fails + 1, st.Fallbacks + 1
			local why = not s and "NoStart" or (not g and "NoGoal" or "NoRoute")
			st[why] = (st[why] or 0) + 1
			st["Need" .. tostring(need)] = (st["Need" .. tostring(need)] or 0) + 1
			PB.Nav.Request(req.Requester, req.From, req.To, req.Avoid, req.Callback, req.Opts)
		end
		Yield()
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------

local VNavCV = CreateConVar("pb_vnav", "1", FCVAR_ARCHIVE, "1 = vehicles route on PB's own vehicle lanes (built once per map, cached).", 0, 1)

hook.Add("PB_NavReady", "PB_VNav", function()
	if not VNavCV:GetBool() then return end
	VN.Ready = false
	if VN.Load() then return end
	PB.Sched.Job("vnav_build", VN.Build)
end)

timer.Create("PB_VNavTrust", 60, 0, function() if VN.Ready then VN.SaveTrust() end end)

-- Debug: draw the lanes near the caller for 15 s (colour = clearance class; red = failed, green = proven).
concommand.Add("pb_vnav_draw", function(ply)
	if IsValid(ply) and not (ply:IsListenServerHost() or ply:IsAdmin()) then return end
	if not VN.Ready then MsgN("[PB] vehicle lanes not ready") return end
	local p = IsValid(ply) and ply:GetPos() or Vector()
	local CX, CY = CellXY(p.x, p.y)
	local cols = { Color(120, 120, 120), Color(80, 140, 255), Color(255, 220, 60), Color(255, 255, 255) }
	for OX = -25, 25 do
		for OY = -25, 25 do
			local i = Index(CX + OX, CY + OY)
			if i and VN.Z[i] then
				local AX, AY = Center(i)
				for d = 1, 4 do
					local k = EdgeClass(i, d)
					local j = k > 0 and Neighbor(i, d)
					if j then
						local BX, BY = Center(j)
						local t = VN.Trust[EdgeKey(i, d)]
						local c = t and (t < 0 and Color(255, 40, 40) or Color(40, 255, 80)) or cols[k]
						debugoverlay.Line(Vector(AX, AY, VN.Z[i] + 12), Vector(BX, BY, VN.Z[j] + 12), 15, c, true)
					end
				end
			end
		end
	end
	MsgN(string.format("[PB] vehicle lanes drawn around you (step %d u, %d searches, %d fallbacks)", VN.Step, VN.Stats.Searches, VN.Stats.Fallbacks))
end, nil, "Draw the vehicle lanes around you for a while (debug overlay, listen/singleplayer).")

concommand.Add("pb_vnav_rebuild", function(ply)
	if IsValid(ply) and not (ply:IsListenServerHost() or ply:IsAdmin()) then return end
	VN.Ready = false
	PB.Sched.Job("vnav_build", VN.Build)
end, nil, "Rebuild the vehicle lanes for this map (cached afterwards).")
