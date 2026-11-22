-- Adaptive choice: pick among options by what has actually worked, keep trying the others a little, and recover on
-- its own when the best option starts failing. Pure Lua (no engine calls) so it is testable headless.
--
--   local S = PB.Adapt.New({ Name = "vehicle", Decay = 0.95 })
--   local Key = S:Choose("base7", { { Key = "mbt", Prior = 0.6 }, { Key = "ifv", Prior = 0.5 } })
--   S:Report("base7", Key, 1, "unit:12")          -- outcome 0..1 (0 = failed, 1 = succeeded), who reported it
--
-- Per (context, option) it keeps decayed Win/Lose counts. The estimate is a Beta-style mean pulled toward the Prior
-- (the designer's belief, so a brand-new option is not at the mercy of one result). Choose draws an option with
-- probability proportional to estimate^Sharp, never below Floor of an even share, so a recovered option is retried.
-- Reports are bounded: outcome is clamped to 0..1, one report weighs at most MaxWeight, and one Source can only add
-- SourceCap of total weight per (context, option) between decays, so a single noisy or hostile reporter cannot steer it.

PB = PB or {}
PB.Adapt = PB.Adapt or {}
local Adapt = PB.Adapt

local huge, floor, max, min = math.huge, math.floor, math.max, math.min

local Defaults = {
	Decay = 0.95,        -- both counts times this on every report to the same (context, option): old evidence fades
	PriorStrength = 2,   -- how many reports the Prior is worth
	Sharp = 3,           -- >1 favours the best estimate harder
	Floor = 0.15,        -- every option keeps at least this share of an even split
	MaxWeight = 1,
	SourceCap = 3,       -- total weight one source may add per (context, option) while its allowance is in use
	SourceDecay = 0.99,  -- its allowance recovers slowly (per report to the same option), so a flood stays capped
	MinWeight = 0.1,     -- a report that would count for less than this is ignored
	MaxContexts = 512,   -- memory bound: oldest contexts are dropped past this
	Rand = math.random,
}

-- One method table for every load of this file: a hot reload adds methods to it instead of building a new table that
-- the selectors already alive (kept across reloads by their owners) would never see.
local Meta = Adapt.Meta or {}
Adapt.Meta = Meta
Meta.__index = Meta

--- An existing selector (made by an older load of this file) on the current methods.
function Adapt.Adopt(s) return setmetatable(s, Meta) end

-- Everything PB learns per map, by its key in data/pb_bases/adapt/<map>.json (sv_persist.lua). Each learner registers
-- itself where it is made; a file key that nothing registers is ignored, a registered one missing from the file is kept.
Adapt.Persisted = Adapt.Persisted or {}
function Adapt.Persist(name, export, import) Adapt.Persisted[name] = { Export = export, Import = import } end
--- A selector made by Adapt.New, read through Get() at save/load time (survives the module reloading it).
function Adapt.PersistSelector(name, get)
	Adapt.Persist(name, function() local s = get() return s and s:Export() end, function(d) local s = get() if s then s:Import(d) end end)
end
function Adapt.ExportAll()
	local out = { Version = 1 }
	for name, p in pairs(Adapt.Persisted) do
		local ok, data = pcall(p.Export)
		if ok then out[name] = data else print("[PB] learned data " .. name .. " not saved: " .. tostring(data)) end
	end
	return out
end
function Adapt.ImportAll(data)
	for name, p in pairs(Adapt.Persisted) do
		if data[name] ~= nil then
			local ok, err = pcall(p.Import, data[name])
			if not ok then print("[PB] learned data " .. name .. " not read: " .. tostring(err)) end
		end
	end
end

--- The one success estimate every PB learner uses (Adapt selectors, sv_brain.lua): Beta mean with the prior worth
--- Strength reports. Weight: the draw weight of an estimate, floored so an option that failed is still retried.
function Adapt.Beta(wins, tries, prior, strength) return (wins + strength * prior) / (tries + strength) end
function Adapt.Weight(chance, sharp) return max(chance, 0.02) ^ sharp end

function Adapt.New(opts)
	local s = setmetatable({}, Meta)
	for k, v in pairs(Defaults) do s[k] = v end
	for k, v in pairs(opts or {}) do s[k] = v end
	s.Stats, s.Order, s.Count = {}, {}, 0 -- Stats[context][key] = { Win, Lose, Src = { source = weight } }
	return s
end

local function Finite(n) return type(n) == "number" and n == n and n > -huge and n < huge end

local function Slot(s, ctx, key, make)
	local c = s.Stats[ctx]
	if not c then
		if not make then return nil end
		if s.Count >= s.MaxContexts then
			local old = table.remove(s.Order, 1)
			if old then s.Stats[old] = nil s.Count = s.Count - 1 end
		end
		c = {}
		s.Stats[ctx] = c
		s.Order[#s.Order + 1] = ctx
		s.Count = s.Count + 1
	end
	local e = c[key]
	if not e and make then
		e = { Win = 0, Lose = 0, Src = {} }
		c[key] = e
	end
	return e
end

--- Estimated success chance of one option in a context (0..1).
function Meta:Estimate(ctx, key, prior)
	local e = Slot(self, ctx, key, false)
	prior = Finite(prior) and min(max(prior, 0), 1) or 0.5
	if not e then return prior end
	return Adapt.Beta(e.Win, e.Win + e.Lose, prior, self.PriorStrength)
end

--- True when the evidence says this option fails: it has been reported on and its estimate is below Below. An option
--- nobody reported on is never shunned, whatever its prior. Callers skip shunned options while others are available.
function Meta:Shunned(ctx, key, prior, below)
	if not Slot(self, ctx, key, false) then return false end
	return self:Estimate(ctx, key, prior) < below
end

--- Picks an option key. Options: array of { Key = any, Prior = 0..1 }. Returns nil for an empty list.
function Meta:Choose(ctx, options)
	local n = #options
	if n == 0 then return nil end
	if n == 1 then return options[1].Key end
	local w, sum = {}, 0
	for i = 1, n do
		local o = options[i]
		local v = Adapt.Weight(self:Estimate(ctx, o.Key, o.Prior), self.Sharp) * (o.Mult or 1) -- Mult: the caller's context weight
		w[i] = v
		sum = sum + v
	end
	local minimum = self.Floor * sum / n
	sum = 0
	for i = 1, n do
		if w[i] < minimum then w[i] = minimum end
		sum = sum + w[i]
	end
	local r = self.Rand() * sum
	for i = 1, n do
		r = r - w[i]
		if r <= 0 then return options[i].Key end
	end
	return options[n].Key
end

--- Records what happened. Outcome 0..1. Returns true when the report counted.
function Meta:Report(ctx, key, outcome, source, weight)
	if ctx == nil or key == nil or not Finite(outcome) then return false end
	outcome = min(max(outcome, 0), 1)
	weight = Finite(weight) and min(max(weight, 0), self.MaxWeight) or 1
	local e = Slot(self, ctx, key, true)
	local src = source ~= nil and source or "?"
	local used = e.Src[src] or 0
	weight = min(weight, self.SourceCap - used)
	if weight < self.MinWeight then return false end
	e.Src[src] = used + weight
	local d = self.Decay
	e.Win, e.Lose = e.Win * d + outcome * weight, e.Lose * d + (1 - outcome) * weight
	for s2, v in pairs(e.Src) do -- source allowances fade with the evidence, so a source can report again later
		v = v * self.SourceDecay
		e.Src[s2] = v > 0.01 and v or nil
	end
	return true
end

--- Plain table for saving (numbers only); Import validates everything it reads.
function Meta:Export()
	local out = {}
	for ctx, c in pairs(self.Stats) do
		if type(ctx) == "string" then
			local t = {}
			for key, e in pairs(c) do
				if type(key) == "string" then t[key] = { floor(e.Win * 1000) / 1000, floor(e.Lose * 1000) / 1000 } end
			end
			out[ctx] = t
		end
	end
	return out
end

function Meta:Import(data)
	if type(data) ~= "table" then return false end
	local cap = 1e4
	for ctx, c in pairs(data) do
		if type(ctx) == "string" and #ctx <= 64 and type(c) == "table" then
			for key, v in pairs(c) do
				if type(key) == "string" and #key <= 64 and type(v) == "table" and Finite(v[1]) and Finite(v[2]) then
					local e = Slot(self, ctx, key, true)
					e.Win, e.Lose = min(max(v[1], 0), cap), min(max(v[2], 0), cap)
				end
			end
		end
	end
	return true
end
