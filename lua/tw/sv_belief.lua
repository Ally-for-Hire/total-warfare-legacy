-- What one side believes about one enemy it has sensed (BUILD_PLAN.md section 4, "Belief"): for each cell of ground, the
-- chance he is there. Pure: cells are opaque keys, the caller says which cells touch and who can see what, so the headless
-- tests and the engine module (sv_mind.lua) use it as it is.
--   Sensed: all the mass is on one cell (he was seen or heard there).
--   Time: the mass spreads one hop to the touching cells each time he could have walked a cell's length (B.Spread).
--   Seen empty: a body that looks at a cell finds him there with chance detect(range), so what is left in that cell is
--     P * (1 - detect) (B.Look). Cells are not cleared by a clock; a cell no one can see keeps its mass until he is sensed.
--   Knowing: what looking from a spot would find out is the chance of finding him from it, that no mate's spot would
--     already find, times what finding him is worth (B.Knowing). It is the fourth term of the value (sv_choose.lua).
-- The mass left in the cells is the chance he is in this ground at all; the rest is "elsewhere". A belief with no mass
-- left is empty and the side holds no belief about him.
TW = TW or {}
TW.Belief = TW.Belief or {}
local B = TW.Belief
local max, min, pairs, ipairs, sort = math.max, math.min, pairs, ipairs, table.sort

B.CELLS = 96 -- budget: cells kept per enemy; the least likely go first
B.MIN = 1e-4 -- budget: a cell holding less is dropped
B.NEAR, B.LOOKERS = 8, 32 -- bounds: cells that touch one cell, spots that look or are compared at once

--- The chance one look finds a body `range` away in a cell the looker can see, for a looker who sees `sight` far: 1 at his
--- feet, 0 at the edge of his sight.
function B.Detect(range, sight)
	if not (range and sight and sight > 0) then return 0 end
	return min(1, max(0, 1 - range / sight))
end

--- A belief with the enemy on `cell`.
function B.New(cell) return { P = { [cell] = 1 } } end

--- The mass left (chance he is on this ground at all).
function B.Mass(bel)
	local sum = 0
	for _, p in pairs(bel.P) do sum = sum + p end
	return sum
end

-- The most likely cells, at most B.CELLS of them, ties by key (so the same belief always keeps the same cells).
local function Likely(pValue, n)
	local list = {}
	for c, p in pairs(pValue) do list[#list + 1] = { C = c, P = p } end
	sort(list, function(a, b) if a.P ~= b.P then return a.P > b.P end return a.C < b.C end)
	for i = #list, n + 1, -1 do list[i] = nil end
	return list
end

--- He has walked a cell's length: each cell gives its mass evenly to itself and the cells touching it (near(cell) lists
--- them). The cells that hold the least are dropped past the budget.
function B.Spread(bel, near)
	local out = {}
	for c, p in pairs(bel.P) do
		local list = near(c)
		local n = math.min(#list, B.NEAR)
		local share = p / (n + 1)
		out[c] = (out[c] or 0) + share
		for i = 1, n do out[list[i]] = (out[list[i]] or 0) + share end
	end
	bel.P = out
	B.Trim(bel)
end

--- Drops the cells below B.MIN and, past B.CELLS cells, the least likely.
function B.Trim(bel)
	local kept, count = {}, 0
	for c, p in pairs(bel.P) do
		if p >= B.MIN then kept[c], count = p, count + 1 end
	end
	if count > B.CELLS then
		local list = Likely(kept, B.CELLS)
		kept = {}
		for _, e in ipairs(list) do kept[e.C] = e.P end
	end
	bel.P = kept
end

--- He was seen or heard on `cell`: nothing else is left.
function B.Seen(bel, cell) bel.P = { [cell] = 1 } end

--- Bodies at `from` (a list of spots) look: in each cell, the mass left is what none of them would have found.
--- detect(spot, cell) -> chance one look from spot finds him in cell (0 when it cannot see the cell).
function B.Look(bel, from, detect)
	for c, p in pairs(bel.P) do
		local miss = 1
		for i = 1, min(#from, B.LOOKERS) do miss = miss * (1 - min(1, max(0, detect(from[i], c)))) end
		p = p * miss
		bel.P[c] = p >= B.MIN and p or nil
	end
end

--- What a look from `at` would find out: the chance it finds him, and that no spot in `others` (mates, where the plan
--- has them) would, summed over the cells he may be on, times `stake` (what finding him is worth: a number, or a
--- function of the cell).
function B.Knowing(bel, at, others, detect, stake)
	local sum = 0
	for c, p in pairs(bel.P) do
		local d = min(1, max(0, detect(at, c)))
		if d > 0 then
			for i = 1, min(#others, B.LOOKERS) do d = d * (1 - min(1, max(0, detect(others[i], c)))) end
			sum = sum + p * d * (type(stake) == "function" and stake(c) or stake)
		end
	end
	return sum
end

--- The likeliest `n` cells as a table cell -> chance, carrying the whole mass (the cells left out count for the cells
--- kept), for a caller that weighs only a few places (sv_choose.lua).
function B.Top(bel, n)
	local list, total, kept = Likely(bel.P, n), B.Mass(bel), 0
	for _, e in ipairs(list) do kept = kept + e.P end
	local out = {}
	if kept <= 0 then return out end
	for _, e in ipairs(list) do out[e.C] = e.P * total / kept end
	return out
end
