-- Adaptive choice: pick among options by what has actually worked, keep trying the others a little, and recover on
-- its own when the best option starts failing. Pure Lua (no engine calls) so it is testable headless.
--
--   local S = TW.Adapt.New({ Name = "vehicle", Decay = 0.95 })
--   local Key = S:Choose("base7", { { Key = "mbt", Prior = 0.6 }, { Key = "ifv", Prior = 0.5 } })
--   S:Report("base7", Key, 1, "unit:12")          -- outcome 0..1 (0 = failed, 1 = succeeded), who reported it
--
-- Per (context, option) it keeps decayed Win/Lose counts. The estimate is a Beta-style mean pulled toward the Prior
-- (the designer's belief, so a brand-new option is not at the mercy of one result). Choose draws an option with
-- probability proportional to estimate^Sharp, never below Floor of an even share, so a recovered option is retried.
-- Reports are bounded: outcome is clamped to 0..1, one report weighs at most MaxWeight, and one Source can only add
-- SourceCap of total weight per (context, option) between decays, so a single noisy or hostile reporter cannot steer it.

TW = TW or {}
TW.Adapt = TW.Adapt or {}
local Adapt = TW.Adapt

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
function Adapt.Adopt(selector) return setmetatable(selector, Meta) end

-- Everything TW learns per map, by its key in data/tw_bases/adapt/<map>.json (sv_persist.lua). Each learner registers
-- itself where it is made; a file key that nothing registers is ignored, a registered one missing from the file is kept.
Adapt.Persisted = Adapt.Persisted or {}
function Adapt.Persist(name, export, import) Adapt.Persisted[name] = { Export = export, Import = import } end
--- A selector made by Adapt.New, read through Get() at save/load time (survives the module reloading it).
function Adapt.PersistSelector(name, get)
	Adapt.Persist(name, function() local sel = get() return sel and sel:Export() end, function(data) local sel = get() if sel then sel:Import(data) end end)
end
function Adapt.ExportAll()
	local out = { Version = 1 }
	for name, learner in pairs(Adapt.Persisted) do
		local ok, data = pcall(learner.Export)
		if ok then out[name] = data else print("[TW] learned data " .. name .. " not saved: " .. tostring(data)) end
	end
	return out
end
function Adapt.ImportAll(data)
	for name, learner in pairs(Adapt.Persisted) do
		if data[name] ~= nil then
			local ok, err = pcall(learner.Import, data[name])
			if not ok then TW.Print("[TW] learned data " .. name .. " not read: " .. tostring(err)) end
		end
	end
end

--- The one success estimate every TW learner uses (Adapt selectors, sv_brain.lua): Beta mean with the prior worth
--- Strength reports. Weight: the draw weight of an estimate, floored so an option that failed is still retried.
function Adapt.Beta(wins, tries, prior, strength) return (wins + strength * prior) / (tries + strength) end
function Adapt.Weight(chance, sharp) return max(chance, 0.02) ^ sharp end

function Adapt.New(opts)
	local sel = setmetatable({}, Meta)
	for k, v in pairs(Defaults) do sel[k] = v end
	for k, v in pairs(opts or {}) do sel[k] = v end
	sel.Stats, sel.Order, sel.Count = {}, {}, 0 -- Stats[context][key] = { Win, Lose, Src = { source = weight } }
	return sel
end

local function Finite(n) return type(n) == "number" and n == n and n > -huge and n < huge end

local function Slot(sel, ctx, key, make)
	local ctxStats = sel.Stats[ctx]
	if not ctxStats then
		if not make then return nil end
		if sel.Count >= sel.MaxContexts then
			local old = table.remove(sel.Order, 1)
			if old then sel.Stats[old] = nil sel.Count = sel.Count - 1 end
		end
		ctxStats = {}
		sel.Stats[ctx] = ctxStats
		sel.Order[#sel.Order + 1] = ctx
		sel.Count = sel.Count + 1
	end
	local entry = ctxStats[key]
	if not entry and make then
		entry = { Win = 0, Lose = 0, Src = {} }
		ctxStats[key] = entry
	end
	return entry
end

--- Estimated success chance of one option in a context (0..1).
function Meta:Estimate(ctx, key, prior)
	local entry = Slot(self, ctx, key, false)
	prior = Finite(prior) and min(max(prior, 0), 1) or 0.5
	if not entry then return prior end
	return Adapt.Beta(entry.Win, entry.Win + entry.Lose, prior, self.PriorStrength)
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
	local weights, sum = {}, 0
	for i = 1, n do
		local option = options[i]
		local v = Adapt.Weight(self:Estimate(ctx, option.Key, option.Prior), self.Sharp) * (option.Mult or 1) -- Mult: the caller's context weight
		weights[i] = v
		sum = sum + v
	end
	local minimum = self.Floor * sum / n
	sum = 0
	for i = 1, n do
		if weights[i] < minimum then weights[i] = minimum end
		sum = sum + weights[i]
	end
	local pick = self.Rand() * sum
	for i = 1, n do
		pick = pick - weights[i]
		if pick <= 0 then return options[i].Key end
	end
	return options[n].Key
end

--- Records what happened. Outcome 0..1. Returns true when the report counted.
function Meta:Report(ctx, key, outcome, source, weight)
	if ctx == nil or key == nil or not Finite(outcome) then return false end
	outcome = min(max(outcome, 0), 1)
	weight = Finite(weight) and min(max(weight, 0), self.MaxWeight) or 1
	local entry = Slot(self, ctx, key, true)
	local src = source ~= nil and source or "?"
	local used = entry.Src[src] or 0
	weight = min(weight, self.SourceCap - used)
	if weight < self.MinWeight then return false end
	entry.Src[src] = used + weight
	local decay = self.Decay
	entry.Win, entry.Lose = entry.Win * decay + outcome * weight, entry.Lose * decay + (1 - outcome) * weight
	for srcKey, v in pairs(entry.Src) do -- source allowances fade with the evidence, so a source can report again later
		v = v * self.SourceDecay
		entry.Src[srcKey] = v > 0.01 and v or nil
	end
	return true
end

--- Plain table for saving (numbers only); Import validates everything it reads.
function Meta:Export()
	local out = {}
	for ctx, ctxStats in pairs(self.Stats) do
		if type(ctx) == "string" then
			local tbl = {}
			for key, entry in pairs(ctxStats) do
				if type(key) == "string" then tbl[key] = { floor(entry.Win * 1000) / 1000, floor(entry.Lose * 1000) / 1000 } end
			end
			out[ctx] = tbl
		end
	end
	return out
end

function Meta:Import(data)
	if type(data) ~= "table" then return false end
	local cap = 1e4
	for ctx, ctxStats in pairs(data) do
		if type(ctx) == "string" and #ctx <= 64 and type(ctxStats) == "table" then
			for key, v in pairs(ctxStats) do
				if type(key) == "string" and #key <= 64 and type(v) == "table" and Finite(v[1]) and Finite(v[2]) then
					local entry = Slot(self, ctx, key, true)
					entry.Win, entry.Lose = min(max(v[1], 0), cap), min(max(v[2], 0), cap)
				end
			end
		end
	end
	return true
end
