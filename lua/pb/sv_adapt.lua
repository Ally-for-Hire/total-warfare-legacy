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

local Meta = {}
Meta.__index = Meta

function Adapt.New(Opts)
	local S = setmetatable({}, Meta)
	for K, V in pairs(Defaults) do S[K] = V end
	for K, V in pairs(Opts or {}) do S[K] = V end
	S.Stats, S.Order, S.Count = {}, {}, 0 -- Stats[context][key] = { Win, Lose, Src = { source = weight } }
	return S
end

local function Finite(N) return type(N) == "number" and N == N and N > -huge and N < huge end

local function Slot(S, Ctx, Key, Make)
	local C = S.Stats[Ctx]
	if not C then
		if not Make then return nil end
		if S.Count >= S.MaxContexts then
			local Old = table.remove(S.Order, 1)
			if Old then S.Stats[Old] = nil S.Count = S.Count - 1 end
		end
		C = {}
		S.Stats[Ctx] = C
		S.Order[#S.Order + 1] = Ctx
		S.Count = S.Count + 1
	end
	local E = C[Key]
	if not E and Make then
		E = { Win = 0, Lose = 0, Src = {} }
		C[Key] = E
	end
	return E
end

--- Estimated success chance of one option in a context (0..1).
function Meta:Estimate(Ctx, Key, Prior)
	local E = Slot(self, Ctx, Key, false)
	Prior = Finite(Prior) and min(max(Prior, 0), 1) or 0.5
	if not E then return Prior end
	local A = self.PriorStrength
	return (E.Win + A * Prior) / (E.Win + E.Lose + A)
end

--- Picks an option key. Options: array of { Key = any, Prior = 0..1 }. Returns nil for an empty list.
function Meta:Choose(Ctx, Options)
	local N = #Options
	if N == 0 then return nil end
	if N == 1 then return Options[1].Key end
	local W, Sum = {}, 0
	for I = 1, N do
		local O = Options[I]
		local V = max(self:Estimate(Ctx, O.Key, O.Prior), 0.02) ^ self.Sharp
		W[I] = V
		Sum = Sum + V
	end
	local Min = self.Floor * Sum / N
	Sum = 0
	for I = 1, N do
		if W[I] < Min then W[I] = Min end
		Sum = Sum + W[I]
	end
	local R = self.Rand() * Sum
	for I = 1, N do
		R = R - W[I]
		if R <= 0 then return Options[I].Key end
	end
	return Options[N].Key
end

--- Records what happened. Outcome 0..1. Returns true when the report counted.
function Meta:Report(Ctx, Key, Outcome, Source, Weight)
	if Ctx == nil or Key == nil or not Finite(Outcome) then return false end
	Outcome = min(max(Outcome, 0), 1)
	Weight = Finite(Weight) and min(max(Weight, 0), self.MaxWeight) or 1
	local E = Slot(self, Ctx, Key, true)
	local Src = Source ~= nil and Source or "?"
	local Used = E.Src[Src] or 0
	Weight = min(Weight, self.SourceCap - Used)
	if Weight < self.MinWeight then return false end
	E.Src[Src] = Used + Weight
	local D = self.Decay
	E.Win, E.Lose = E.Win * D + Outcome * Weight, E.Lose * D + (1 - Outcome) * Weight
	for S2, V in pairs(E.Src) do -- source allowances fade with the evidence, so a source can report again later
		V = V * self.SourceDecay
		E.Src[S2] = V > 0.01 and V or nil
	end
	return true
end

--- Plain table for saving (numbers only); Import validates everything it reads.
function Meta:Export()
	local Out = {}
	for Ctx, C in pairs(self.Stats) do
		if type(Ctx) == "string" then
			local T = {}
			for Key, E in pairs(C) do
				if type(Key) == "string" then T[Key] = { floor(E.Win * 1000) / 1000, floor(E.Lose * 1000) / 1000 } end
			end
			Out[Ctx] = T
		end
	end
	return Out
end

function Meta:Import(Data)
	if type(Data) ~= "table" then return false end
	local Cap = 1e4
	for Ctx, C in pairs(Data) do
		if type(Ctx) == "string" and #Ctx <= 64 and type(C) == "table" then
			for Key, V in pairs(C) do
				if type(Key) == "string" and #Key <= 64 and type(V) == "table" and Finite(V[1]) and Finite(V[2]) then
					local E = Slot(self, Ctx, Key, true)
					E.Win, E.Lose = min(max(V[1], 0), Cap), min(max(V[2], 0), Cap)
				end
			end
		end
	end
	return true
end
