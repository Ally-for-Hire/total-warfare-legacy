-- The field: decaying weights on 256 u map cells, one channel per kind of event ("stuck": hulls wedged or wet here;
-- "trap": a vehicle that drove there wedged for good, kept per map across sessions; "loss:<base>": what that side
-- lost here). Failures add weight; a safe passage takes PASS of it away (Pass); with
-- no fresh evidence a channel's confidence halves over the half-life of its kind (Half, else HALF). Weights are
-- capped at MAX and faded cells are dropped by Prune. A planner pays LOSS_K x its side's loss weight per cell; a
-- loss weight is a cost / COST. Whatever weighs ground (both route
-- planners, objectives, spawn spots) reads it by position instead of keeping its own list of places.

PB.Field = PB.Field or {}
local F = PB.Field
local math_floor, math_exp, math_min = math.floor, math.exp, math.min
F.CELL, F.HALF, F.MAX, F.GONE, F.PASS, F.LOSS_K, F.COST = 256, 120, 20, 0.05, 0.2, 0.25, 100
F.Half = { stuck = 50, trap = 1800, loss = 300 }
F.Keep = { trap = true } -- kinds saved per map (Adapt "Field"), re-dated at load: they fade with play time only
F.Ch = F.Ch or {}

local CELL = F.CELL
function F.Key(x, y) return (math_floor(x / CELL) + 32768) * 65536 + math_floor(y / CELL) + 32768 end
local Key = F.Key

local function Chan(ch)
	local c = F.Ch[ch]
	if not c then c = { W = {}, T = {}, K = math.log(0.5) / F.HalfOf(ch) } F.Ch[ch] = c end
	return c
end
F.Chan = Chan

function F.HalfOf(ch) return F.Half[string.match(ch, "^[^:]*")] or F.HALF end
function F.Reset() F.Ch = {} end

--- Weight at (X, Y) on a channel table C (F.Chan) at Now: the raw read the planners use in their inner loops.
function F.Read(c, x, y, now)
	local k = Key(x, y)
	local t = c.T[k]
	if not t then return 0 end
	return c.W[k] * math_exp(c.K * (now - t))
end
function F.At(ch, x, y, now) local c = F.Ch[ch] return c and F.Read(c, x, y, now) or 0 end

--- Adds Weight on channel Ch to every cell whose centre is within Radius of (X, Y) (at least the cell holding it).
function F.Deposit(ch, x, y, w, radius, now)
	local c = Chan(ch)
	local r = radius or 0
	local x0, x1, y0, y1 = math_floor((x - r) / CELL), math_floor((x + r) / CELL), math_floor((y - r) / CELL), math_floor((y + r) / CELL)
	local own, r2 = Key(x, y), r * r
	for cx = x0, x1 do
		local dx = (cx + 0.5) * CELL - x
		for cy = y0, y1 do
			local dy = (cy + 0.5) * CELL - y
			local k = (cx + 32768) * 65536 + cy + 32768
			if k == own or dx * dx + dy * dy <= r2 then
				local t = c.T[k]
				local left = t and c.W[k] * math_exp(c.K * (now - t)) or 0
				c.W[k], c.T[k] = math_min(F.MAX, left + w), now
			end
		end
	end
end

--- Evidence against channel Ch in cell K (F.Key): something got through unharmed.
function F.Pass(ch, k)
	local c = F.Ch[ch]
	local w = c and c.W[k]
	if w then c.W[k] = w * (1 - F.PASS) end
end

--- A mover (a unit or a squad) at (X, Y): when it leaves a cell it crossed Clean (nothing went wrong while it was in
--- it), that cell is safe-passage evidence for channels A, B and C. FieldCell / FieldIn hold the cell it is in and
--- since when. True when it changed cell.
function F.Walk(m, x, y, now, clean, a, b, c)
	local k = F.Key(x, y)
	local was = m.FieldCell
	if was == k then return false end
	if was and clean then
		if a then F.Pass(a, was) end
		if b then F.Pass(b, was) end
		if c then F.Pass(c, was) end
	end
	m.FieldCell, m.FieldIn = k, now
	return true
end

--- The loss channel of Base's side (nil without a valid base).
function F.LossOf(base)
	local st = IsValid(base) and base.PBState
	if not st then return end
	st.LossCh = st.LossCh or "loss:" .. base:EntIndex()
	return st.LossCh
end

function F.Prune(now)
	for _, c in pairs(F.Ch) do
		for k, t in pairs(c.T) do
			if c.W[k] * math_exp(c.K * (now - t)) < F.GONE then c.W[k], c.T[k] = nil, nil end
		end
	end
end

--- Cells held on every channel.
function F.Count()
	local n = 0
	for _, c in pairs(F.Ch) do for _ in pairs(c.T) do n = n + 1 end end
	return n
end

--- The kept kinds as { kind = { [key string] = weight at Now } }: what a save holds.
function F.Export(now)
	local out = {}
	for ch in pairs(F.Keep) do
		local c = F.Ch[ch]
		if c then
			local t = {}
			for k, w in pairs(c.W) do
				local v = w * math_exp(c.K * (now - c.T[k]))
				if v >= F.GONE then t[tostring(k)] = v end
			end
			out[ch] = t
		end
	end
	return out
end

--- Reads a save made by F.Export (untrusted: only integer cell keys and finite weights up to MAX, at most KEEP_N cells
--- per kind), dated Now.
local KEEP_N = 4096
function F.Import(data, now)
	if type(data) ~= "table" then return end
	for ch in pairs(F.Keep) do
		local t = data[ch]
		if type(t) == "table" then
			local c, n = Chan(ch), 0
			for ks, w in pairs(t) do
				local k = tonumber(ks)
				if n < KEEP_N and k and k == math_floor(k) and k > 0 and k < 4294967296 and type(w) == "number" and w == w and w >= F.GONE and w <= F.MAX then
					c.W[k], c.T[k], n = w, now, n + 1
				end
			end
		end
	end
end
if PB.Adapt and PB.Adapt.Persist then
	PB.Adapt.Persist("Field", function() return F.Export(CurTime()) end, function(d) F.Import(d, CurTime()) end)
end
