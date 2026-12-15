-- Place value by time: the only thing a side's generals write, and the one scale where their wish meets a body's.
-- A row says "side S gets V points for being at or holding cell C during game time [from, to)". A body reads the sum
-- of the rows covering now on its cell and weighs it in Place.Sum against what its own skin costs it. Nothing here
-- moves, aims or fires a body: heaven writes numbers, earth reads them. Pure Lua (no engine calls), so the headless
-- tests and the abstract resolver (sv_abstract.lua) use it as is.
-- Every argument comes from outside the file, so every one is checked at the door and bounded.
TW = TW or {}
TW.Place = TW.Place or {}
local P = TW.Place
local floor, abs = math.floor, math.abs

P.MAX_VALUE = 1000 -- tunable: a row's value is clamped to [-MAX_VALUE, MAX_VALUE] (negative = keep away from there)
P.MAX_ROWS = 20000 -- tunable (owner): most rows one side may hold at once; a write past it is refused until rows are pruned
P.MAX_CELL = 2 ^ 31 - 1

P.Rows = P.Rows or {} -- [side] = { n = rows held, cells = { [cell] = { { V, From, To }, ... } } }

local function Num(v) return type(v) == "number" and v == v and abs(v) ~= math.huge end
local function Side(s) return type(s) == "string" and s ~= "" end
local function Cell(c) return Num(c) and c >= 1 and c <= P.MAX_CELL and c == floor(c) end

--- Heaven's only output. Returns true when the row was kept, false when refused (bad input or the side is full).
--- Rows that overlap in time on one cell add.
function P.Write(side, cell, value, from, to)
	if not (Side(side) and Cell(cell) and Num(value) and Num(from) and Num(to) and to > from) then return false end
	local s = P.Rows[side]
	if not s then s = { n = 0, cells = {} } P.Rows[side] = s end
	if s.n >= P.MAX_ROWS then return false end
	value = math.max(-P.MAX_VALUE, math.min(P.MAX_VALUE, value))
	local list = s.cells[cell]
	if not list then list = {} s.cells[cell] = list end
	list[#list + 1] = { V = value, From = from, To = to }
	s.n = s.n + 1
	return true
end

--- What a body reads: the side's value for cell at time t, the sum of the rows covering t. 0 for none or bad input.
function P.Value(side, cell, t)
	if not (Side(side) and Cell(cell) and Num(t)) then return 0 end
	local s = P.Rows[side]
	local list = s and s.cells[cell]
	if not list then return 0 end
	local sum = 0
	for i = 1, #list do
		local r = list[i]
		if r.From <= t and t < r.To then sum = sum + r.V end
	end
	return sum
end

--- Rows a side holds now.
function P.Count(side)
	local s = Side(side) and P.Rows[side]
	return s and s.n or 0
end

--- Forget a side's rows.
function P.Clear(side)
	if Side(side) then P.Rows[side] = nil end
end

--- Drop every row that ended at or before t (the rows a body can no longer read).
function P.Prune(t)
	if not Num(t) then return end
	for side, s in pairs(P.Rows) do
		for cell, list in pairs(s.cells) do
			local keep = {}
			for i = 1, #list do
				if list[i].To > t then keep[#keep + 1] = list[i] end
			end
			s.n = s.n - (#list - #keep)
			s.cells[cell] = #keep > 0 and keep or nil
		end
		if s.n <= 0 then P.Rows[side] = nil end
	end
end

--- The one scale: hurtW - selfRegard * harmW + place + knowing. hurtW is the summed worth of the enemy times the harm
--- we do it, harmW the summed worth of ours times the harm done to them. A nil or non-finite term counts as 0.
function P.Sum(hurtW, harmW, selfRegard, place, knowing)
	local function N(v) return Num(v) and v or 0 end
	return N(hurtW) - N(selfRegard) * N(harmW) + N(place) + N(knowing)
end
