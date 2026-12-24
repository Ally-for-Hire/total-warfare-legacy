-- The field: decaying weights on 256 u map cells, one channel per kind of event ("stuck": hulls wedged or wet here;
-- "trap": a vehicle that drove there wedged for good, kept per map across sessions; "loss:<base>": what that side
-- lost here; "old": ground that earned a name in the map's battlefield memory (sv_memory.lua), laid again from that
-- memory at every load, side-agnostic and never saved itself). Failures add weight; a safe passage takes PASS of it away (Pass); with
-- no fresh evidence a channel's confidence halves over the half-life of its kind (Half, else HALF). Weights are
-- capped at MAX and faded cells are dropped by Prune. A planner pays LOSS_K x its side's loss weight per cell, and
-- OLD_K (half of LOSS_K) x the old weight, so routes keep away from old killing ground from the first minute without
-- treating it as a fresh loss; a loss weight is a cost / COST. Whatever weighs ground (both route
-- planners, objectives, spawn spots) reads it by position instead of keeping its own list of places.

TW.Field = TW.Field or {}
local F = TW.Field
local math_floor, math_exp, math_min = math.floor, math.exp, math.min
F.CELL, F.HALF, F.MAX, F.GONE, F.PASS, F.LOSS_K, F.COST = 256, 120, 20, 0.05, 0.2, 0.25, 100
F.OLD_K = F.LOSS_K / 2
F.Side = F.Side or setmetatable({}, { __mode = "v" }) -- [loss channel] = whose it is
F.Half = { stuck = 50, trap = 1800, loss = 300, old = 1800 }
F.Keep = { trap = true } -- kinds saved per map (Adapt "Field"), re-dated at load: they fade with play time only
F.Ch = F.Ch or {}

local CELL = F.CELL
function F.Key(x, y) return (math_floor(x / CELL) + 32768) * 65536 + math_floor(y / CELL) + 32768 end
local Key = F.Key

local function Chan(ch)
	local chan = F.Ch[ch]
	if not chan then chan = { W = {}, T = {}, K = math.log(0.5) / F.HalfOf(ch) } F.Ch[ch] = chan end
	return chan
end
F.Chan = Chan

function F.HalfOf(ch) return F.Half[string.match(ch, "^[^:]*")] or F.HALF end
function F.Reset() F.Ch = {} end

--- Weight at (X, Y) on a channel table Chan (F.Chan) at Now: the raw read the planners use in their inner loops.
function F.Read(chan, x, y, now)
	local k = Key(x, y)
	local stamp = chan.T[k]
	if not stamp then return 0 end
	return chan.W[k] * math_exp(chan.K * (now - stamp))
end
--- What the ground adds to a route's cost: a list of { channel table, cost a unit of weight }. Every search pays the same
--- ones: where vehicles got stuck or trapped, its side's losses (Loss: that side's channel, F.LossOf), old killing
--- ground (sv_memory.lua), and every signal that has a Toll (sv_signal.lua).
function F.Tolls(loss, now)
	local list = {}
	local function Add(chan, each) if chan and next(chan.T) then list[#list + 1] = { chan, each } end end
	Add(F.Ch.stuck, 1) Add(F.Ch.trap, 1) Add(F.Ch.old, F.OLD_K)
	if loss then Add(F.Ch[loss], F.LOSS_K) end
	if TW.Signal and TW.Signal.Tolls and IsValid(F.Side[loss]) then TW.Signal.Tolls(F.Side[loss], now, Add) end
	return list
end
--- The sum of such a list at (X, Y).
function F.Toll(list, x, y, now)
	local k, sum = Key(x, y), 0
	for i = 1, #list do
		local chan = list[i][1]
		local stamp = chan.T[k]
		if stamp then sum = sum + list[i][2] * chan.W[k] * math_exp(chan.K * (now - stamp)) end
	end
	return sum
end
function F.At(ch, x, y, now) local chan = F.Ch[ch] return chan and F.Read(chan, x, y, now) or 0 end

--- Adds Weight on channel Ch to every cell whose centre is within Radius of (X, Y) (at least the cell holding it).
--- Slope: the weight falls to nothing at Radius, so the ground tells which way the source lies.
function F.Deposit(ch, x, y, w, radius, now, slope)
	local chan = Chan(ch)
	local r = radius or 0
	local x0, x1, y0, y1 = math_floor((x - r) / CELL), math_floor((x + r) / CELL), math_floor((y - r) / CELL), math_floor((y + r) / CELL)
	local own, r2 = Key(x, y), r * r
	for cx = x0, x1 do
		local dx = (cx + 0.5) * CELL - x
		for cy = y0, y1 do
			local dy = (cy + 0.5) * CELL - y
			local k = (cx + 32768) * 65536 + cy + 32768
			if k == own or dx * dx + dy * dy <= r2 then
				local stamp = chan.T[k]
				local left = stamp and chan.W[k] * math_exp(chan.K * (now - stamp)) or 0
				local add = slope and w * math.max(k == own and 0.5 or 0, 1 - math.sqrt(dx * dx + dy * dy) / r) or w
				chan.W[k], chan.T[k] = math_min(F.MAX, left + add), now
			end
		end
	end
end

--- Evidence against channel Ch in cell K (F.Key): something got through unharmed.
function F.Pass(ch, k)
	local chan = F.Ch[ch]
	local w = chan and chan.W[k]
	if w then chan.W[k] = w * (1 - F.PASS) end
end

--- A mover (a unit or a squad) at (X, Y): when it leaves a cell it crossed Clean (nothing went wrong while it was in
--- it), that cell is safe-passage evidence for channels ChA, ChB and ChC. FieldCell / FieldIn hold the cell it is in and
--- since when. True when it changed cell.
function F.Walk(mover, x, y, now, clean, chA, chB, chC)
	local k = F.Key(x, y)
	local was = mover.FieldCell
	if was == k then return false end
	if was and clean then
		if chA then F.Pass(chA, was) end
		if chB then F.Pass(chB, was) end
		if chC then F.Pass(chC, was) end
	end
	mover.FieldCell, mover.FieldIn = k, now
	return true
end

--- The loss channel of Base's side (nil without a valid base).
function F.LossOf(base)
	local state = IsValid(base) and base.TWState
	if not state then return end
	state.LossCh = state.LossCh or "loss:" .. base:EntIndex()
	F.Side[state.LossCh] = base
	return state.LossCh
end

function F.Prune(now)
	for _, chan in pairs(F.Ch) do
		for k, stamp in pairs(chan.T) do
			if chan.W[k] * math_exp(chan.K * (now - stamp)) < F.GONE then chan.W[k], chan.T[k] = nil, nil end
		end
	end
end

--- Cells held on every channel.
function F.Count()
	local n = 0
	for _, chan in pairs(F.Ch) do for _ in pairs(chan.T) do n = n + 1 end end
	return n
end

--- The kept kinds as { kind = { [key string] = weight at Now } }: what a save holds.
function F.Export(now)
	local out = {}
	for ch in pairs(F.Keep) do
		local chan = F.Ch[ch]
		if chan then
			local cells = {}
			for k, w in pairs(chan.W) do
				local weight = w * math_exp(chan.K * (now - chan.T[k]))
				if weight >= F.GONE then cells[tostring(k)] = weight end
			end
			out[ch] = cells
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
		local cells = data[ch]
		if type(cells) == "table" then
			local chan, n = Chan(ch), 0
			for ks, w in pairs(cells) do
				local k = tonumber(ks)
				if n < KEEP_N and k and k == math_floor(k) and k > 0 and k < 4294967296 and type(w) == "number" and w == w and w >= F.GONE and w <= F.MAX then
					chan.W[k], chan.T[k], n = w, now, n + 1
				end
			end
		end
	end
end
if TW.Adapt and TW.Adapt.Persist then
	TW.Adapt.Persist("Field", function() return F.Export(CurTime()) end, function(d) F.Import(d, CurTime()) end)
end
