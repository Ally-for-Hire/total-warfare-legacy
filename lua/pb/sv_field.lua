-- The field: decaying weights on nav nodes, one channel per kind of event ("stuck": hulls wedged or wet here). Events
-- add, each channel halves over its half-life (HALF, or Half[channel]), weights are capped at MAX, and faded nodes are
-- dropped by Prune. Whatever weighs ground (routes, objectives, spawn spots) reads it instead of keeping its own list.

PB.Field = PB.Field or {}
local F = PB.Field
F.HALF, F.MAX, F.GONE = 120, 20, 0.05
F.Half = { stuck = 50 }
F.Ch = F.Ch or {}

local function Chan(ch)
	local c = F.Ch[ch]
	if not c then c = { W = {}, T = {}, K = math.log(0.5) / (F.Half[ch] or F.HALF) } F.Ch[ch] = c end
	return c
end
F.Chan = Chan

function F.HalfOf(ch) return F.Half[ch] or F.HALF end
function F.Reset() F.Ch = {} end

--- Weight of node N on a channel table C (F.Chan) at Now: the raw read A* uses in its inner loop.
function F.Read(c, n, now)
	local t = c.T[n]
	if not t then return 0 end
	return c.W[n] * math.exp(c.K * (now - t))
end
function F.Get(ch, n, now) local c = F.Ch[ch] return c and F.Read(c, n, now) or 0 end

function F.Add(ch, n, w, now)
	local c = Chan(ch)
	c.W[n], c.T[n] = math.min(F.MAX, F.Read(c, n, now) + w), now
end

function F.Prune(now)
	for _, c in pairs(F.Ch) do
		for n in pairs(c.T) do
			if F.Read(c, n, now) < F.GONE then c.W[n], c.T[n] = nil, nil end
		end
	end
end

--- Nodes held on every channel.
function F.Count()
	local n = 0
	for _, c in pairs(F.Ch) do for _ in pairs(c.T) do n = n + 1 end end
	return n
end
