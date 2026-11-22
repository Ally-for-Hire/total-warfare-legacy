-- The field: decaying weights on 256 u map cells, one channel per kind of event ("stuck": hulls wedged or wet here;
-- "loss:<base>": what that side lost here). Events add, each channel halves over its half-life (HALF, or
-- Half[channel]), weights are capped at MAX, and faded cells are dropped by Prune. Whatever weighs ground (both route
-- planners, objectives, spawn spots) reads it by position instead of keeping its own list of places.

PB.Field = PB.Field or {}
local F = PB.Field
local math_floor, math_exp, math_min = math.floor, math.exp, math.min
F.CELL, F.HALF, F.MAX, F.GONE = 256, 120, 20, 0.05
F.Half = { stuck = 50 }
F.Ch = F.Ch or {}

local CELL = F.CELL
function F.Key(x, y) return (math_floor(x / CELL) + 32768) * 65536 + math_floor(y / CELL) + 32768 end
local Key = F.Key

local function Chan(ch)
	local c = F.Ch[ch]
	if not c then c = { W = {}, T = {}, K = math.log(0.5) / (F.Half[ch] or F.HALF) } F.Ch[ch] = c end
	return c
end
F.Chan = Chan

function F.HalfOf(ch) return F.Half[ch] or F.HALF end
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
