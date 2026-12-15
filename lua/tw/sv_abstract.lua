-- The abstract resolver: bodies nobody can see, resolved as outcomes from the same numbers a body uses (hurt, harm,
-- worth W, self regard, place value) in steps of a second or more. A side's generals also run it ahead to forecast
-- their options, so it is a pure function: no engine calls, no clock, it never edits its input, and every random
-- choice comes from ctx.Seed, so one seed gives one outcome.
-- Each step every living row weighs staying where it is against each exit on the one scale (TW.Place.Sum), and the
-- larger value moves it. Holding, breaking and leaving come only out of that sum: there is no threshold and no mode.
--   rows  { Id, Side, Cell, Hp, W, SelfRegard, Hurt = { [enemyId] = hp/s this row takes off that enemy while both
--           stay engaged }, Exits = { cell, ... } (cells it could leave to) }
--   ctx   { Seconds, Step (1), Seed, T0, Place = function(side, cell, t) (TW.Place.Value) }
--   out   { Rows = { [Id] = { Hp, Cell, Dead, Refused } }, Steps = steps run, Cut = true when more steps than
--           MAX_STEPS were asked for (the run is then shorter than asked; never pass it off as whole), Events = { { T, Kind = "death"|"moved", Who = killer (nil when none) or the mover, Whom = the dead row, From, To } },
--           Lost = { [side] = deaths } }
-- A row whose Hp is not a positive finite number, or whose Cell is not a whole number >= 1, cannot fight: it stays in
-- out.Rows (every Id once) as Dead = true, Refused = true. It is never alive, so it takes and deals no damage and
-- leaves no death event and no entry in Lost. A row that dies in the fight has Refused = nil.
TW = TW or {}
TW.Abstract = TW.Abstract or {}
local A = TW.Abstract
local floor, abs = math.floor, math.abs

A.MAX_STEPS = 3600 -- tunable: longest run in steps; a longer Seconds is cut here so one call stays bounded

local function Num(v) return type(v) == "number" and v == v and abs(v) ~= math.huge end
local function Pos(v) return Num(v) and v > 0 and v or 0 end
local function Cell(c) return Num(c) and c >= 1 and c == floor(c) end

-- Damage never takes a row below 0 and heals nobody (the same rule as TW.Rules.Hit, which is used when loaded).
local function Hit(hp, amount)
	if TW.Rules and TW.Rules.Hit then return TW.Rules.Hit(hp, amount) end
	if not Num(amount) or amount < 0 then amount = 0 end
	local left = math.max(0, (tonumber(hp) or 0) - amount)
	return left, left <= 0
end

-- A repeatable number in [0, 1) from the seed, the step and a salt.
local function Rand(seed, step, salt)
	local h = (seed * 7919 + step * 104729 + salt * 1299709) % 2147483647
	h = (h * 48271) % 2147483647
	h = (h * 48271 + step) % 2147483647
	return h / 2147483647
end

--- Resolve the rows for ctx.Seconds. Returns out (see the file header); rows is never edited.
function A.Resolve(rows, ctx)
	local place = TW.Place
	ctx = type(ctx) == "table" and ctx or {}
	local dt = Pos(ctx.Step) > 0 and ctx.Step or 1
	local seconds = ctx.Seconds == math.huge and math.huge or Pos(ctx.Seconds)
	local asked = floor(seconds / dt) -- may be math.huge: an endless run is asked for, then cut
	local steps = math.min(A.MAX_STEPS, asked)
	local seed = Num(ctx.Seed) and ctx.Seed or 0
	local t0 = Num(ctx.T0) and ctx.T0 or 0
	local read = type(ctx.Place) == "function" and ctx.Place or place.Value

	local out = { Rows = {}, Events = {}, Lost = {}, Steps = steps, Cut = asked > A.MAX_STEPS }
	local live, order = {}, {} -- private copies of the rows that can still fight, in input order
	for _, r in ipairs(type(rows) == "table" and rows or {}) do
		if type(r) == "table" and r.Id ~= nil and out.Rows[r.Id] == nil then
			local hp = Pos(r.Hp)
			local fights = hp > 0 and Cell(r.Cell)
			out.Rows[r.Id] = { Hp = hp, Cell = fights and r.Cell or 0, Dead = not fights, Refused = not fights or nil }
			if fights then
				local exits = {}
				for _, e in ipairs(type(r.Exits) == "table" and r.Exits or {}) do
					if Cell(e) then exits[#exits + 1] = e end
				end
				live[r.Id] = { Id = r.Id, Side = r.Side, W = Pos(r.W), SR = Pos(r.SelfRegard),
					Hurt = type(r.Hurt) == "table" and r.Hurt or {}, Exits = exits, Out = out.Rows[r.Id] }
				order[#order + 1] = live[r.Id]
			end
		end
	end

	local function Dealt(from, to) return Pos(from.Hurt[to.Id]) * dt end -- hp `from` takes off `to` this step

	for step = 0, steps - 1 do
		local t = t0 + step * dt
		local by = {} -- who stands in each cell at the start of the step
		for _, r in ipairs(order) do
			if not r.Out.Dead then
				local list = by[r.Out.Cell] or {}
				by[r.Out.Cell] = list
				list[#list + 1] = r
			end
		end
		-- harm and hurt of row r if it stands in cell c: what the enemies there do to it, what it does to them
		local function Fight(r, c)
			local hurtW, harm = 0, 0
			for _, e in ipairs(by[c] or {}) do
				if e.Side ~= r.Side then
					hurtW = hurtW + e.W * Dealt(r, e)
					harm = harm + Dealt(e, r)
				end
			end
			return hurtW, r.W * harm
		end
		local goes = {}
		for k, r in ipairs(order) do
			if not r.Out.Dead then
				local cell = r.Out.Cell
				local hurtW, harmW = Fight(r, cell)
				local best = place.Sum(hurtW, harmW, r.SR, read(r.Side, cell, t), 0)
				for i, e in ipairs(r.Exits) do
					if e ~= cell then
						local _, leaveHarm = Fight(r, e) -- no hurt while leaving; the harm met at the far end
						local v = place.Sum(0, leaveHarm, r.SR, read(r.Side, e, t), 0)
						-- a tie between exits is broken by the seed, never in favour of leaving over staying
						if v > best or (v == best and goes[k] and Rand(seed, step, k * 131 + i) < 0.5) then
							best, goes[k] = v, e
						end
					end
				end
			end
		end
		for k, to in pairs(goes) do
			local r = order[k]
			out.Events[#out.Events + 1] = { T = t, Kind = "moved", Who = r.Id, From = r.Out.Cell, To = to }
			r.Out.Cell = to
		end
		-- the damage of the step is worked out from the positions after the moves, then applied together
		by = {}
		for _, r in ipairs(order) do
			if not r.Out.Dead then
				local list = by[r.Out.Cell] or {}
				by[r.Out.Cell] = list
				list[#list + 1] = r
			end
		end
		local taken = {}
		for _, list in pairs(by) do
			for _, a in ipairs(list) do
				for _, b in ipairs(list) do
					if a.Side ~= b.Side then taken[b] = (taken[b] or 0) + Dealt(a, b) end
				end
			end
		end
		for _, r in ipairs(order) do
			if taken[r] then
				local hp, dead = Hit(r.Out.Hp, taken[r])
				r.Out.Hp = hp
				if dead then
					r.Out.Dead = true
					out.Lost[r.Side] = (out.Lost[r.Side] or 0) + 1
					local killer
					for _, a in ipairs(by[r.Out.Cell]) do
						if a.Side ~= r.Side and Pos(a.Hurt[r.Id]) > 0 then killer = a.Id break end
					end
					out.Events[#out.Events + 1] = { T = t + dt, Kind = "death", Who = killer, Whom = r.Id,
						From = r.Out.Cell, To = r.Out.Cell }
				end
			end
		end
	end
	return out
end
