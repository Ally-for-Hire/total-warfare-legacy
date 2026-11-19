-- PB brains (docs/BRAIN.md): every decision is an attempt at an outcome, made with one tool from a fixed set.
--   predict -> attempt -> record, per owner (one brain per vehicle, squad...), purely probabilistic, no training:
--   - predict: each tool's chance for this outcome = (successes + Prior * 2) / (tries + 2), from this owner's own record;
--     the expected time comes from its own successes (else the tool's guess). A tool is drawn with weight chance^3.
--   - attempt: one tool, a deadline (2.5x the expected time, clamped) and a progress probe; no gain for Stall seconds
--     ends it early. Nothing runs open-ended.
--   - record: done / stalled / expired go into the owner's record. A failed tool is excluded for the current goal;
--     when every tool has failed, tools are drawn uniformly at random (each attempt still bounded).
-- Pure Lua (no engine calls), tested headless in tests/brain_test.lua.

PB = PB or {}
PB.Brain = PB.Brain or {}
local Brain = PB.Brain
local max, min, random = math.max, math.min, math.random

Brain.Stats = Brain.Stats or { Begun = 0, Done = 0, Stalled = 0, Expired = 0, Random = 0 }
Brain.Log = Brain.Log or {} -- last results across all owners (newest first), for debugging and live reports
local LOG_MAX = 40

local Meta = {}
Meta.__index = Meta
local TryMeta = {}
TryMeta.__index = TryMeta

--- Tools: { [key] = { Prior = 0..1, Guess = seconds, Min = s, Max = s } }. Name labels log entries.
function Brain.New(Name, Tools)
	return setmetatable({ Name = Name, Tools = Tools, Rec = {} }, Meta)
end

local function Record(B, Outcome, Key)
	local OR = B.Rec[Outcome]
	if not OR then OR = {} B.Rec[Outcome] = OR end
	local R = OR[Key]
	if not R then R = { Tries = 0, Wins = 0, Secs = 0 } OR[Key] = R end
	return R
end

--- This owner's chance that Key achieves Outcome.
function Meta:Chance(Outcome, Key)
	local T = self.Tools[Key]
	local Prior = T and T.Prior or 0.5
	local R = self.Rec[Outcome] and self.Rec[Outcome][Key]
	if not R then return Prior end
	return (R.Wins + Prior * 2) / (R.Tries + 2)
end

--- Expected seconds for Key to achieve Outcome (own successes, else the tool's guess, else Fallback).
function Meta:Expected(Outcome, Key, Fallback)
	local R = self.Rec[Outcome] and self.Rec[Outcome][Key]
	if R and R.Wins > 0 then return R.Secs / R.Wins end
	local T = self.Tools[Key]
	return T and T.Guess or Fallback or 30
end

--- Picks a tool: weighted by chance^3 among tools not in Exclude; uniformly at random once every tool is excluded.
function Meta:Pick(Outcome, Exclude)
	local Keys, W, Sum = {}, {}, 0
	for K in pairs(self.Tools) do Keys[#Keys + 1] = K end
	table.sort(Keys, function(A, B) return tostring(A) < tostring(B) end) -- stable order, so draws are reproducible
	for _, K in ipairs(Keys) do
		if not (Exclude and Exclude[K]) then
			local V = max(self:Chance(Outcome, K), 0.02) ^ 3
			W[#W + 1], Sum = { K, V }, Sum + V
		end
	end
	if #W == 0 then
		Brain.Stats.Random = Brain.Stats.Random + 1
		return Keys[random(#Keys)], true
	end
	local R = random() * Sum
	for _, E in ipairs(W) do
		R = R - E[2]
		if R <= 0 then return E[1], false end
	end
	return W[#W][1], false
end

--- Starts an attempt. Probe: { Progress = fn() -> number (lower = closer), Done = fn() -> bool, Gain = number, Stall = s,
--- Expected = s (overrides the prediction, e.g. distance / speed) }.
function Meta:Begin(Outcome, Probe, Now, Exclude)
	local Key, Random = self:Pick(Outcome, Exclude)
	local T = self.Tools[Key] or {}
	local Exp = Probe.Expected or self:Expected(Outcome, Key)
	local Try = setmetatable({ Brain = self, Outcome = Outcome, Key = Key, Random = Random, Probe = Probe, Started = Now,
		Deadline = Now + min(max(Exp * 2.5, T.Min or 10), T.Max or 180), Best = Probe.Progress(), BestT = Now, Chance = self:Chance(Outcome, Key) }, TryMeta)
	Brain.Stats.Begun = Brain.Stats.Begun + 1
	return Try
end

--- Advances an attempt: "running", or its result "done" / "stalled" / "expired" (recorded once).
function TryMeta:Step(Now)
	if self.Result then return self.Result end
	local P = self.Probe
	if P.Done() then return self:Finish("done", Now) end
	local V = P.Progress()
	if V < self.Best - (P.Gain or 0) then self.Best, self.BestT = V, Now end
	if Now - self.BestT > (P.Stall or 15) then return self:Finish("stalled", Now) end
	if Now > self.Deadline then return self:Finish("expired", Now) end
	return "running"
end

--- Pauses the clocks for Dt seconds (the owner was busy with something else, e.g. a fight, not failing this).
function TryMeta:Hold(Dt)
	self.Deadline, self.BestT = self.Deadline + Dt, self.BestT + Dt
end

--- Ends the attempt without a lesson (the goal was replaced: says nothing about the tool).
function TryMeta:Abort() self.Result = self.Result or "aborted" end

function TryMeta:Finish(Result, Now)
	self.Result = Result
	local R = Record(self.Brain, self.Outcome, self.Key)
	R.Tries = R.Tries + 1
	if Result == "done" then R.Wins, R.Secs = R.Wins + 1, R.Secs + (Now - self.Started) end
	local S = Brain.Stats
	if Result == "done" then S.Done = S.Done + 1 elseif Result == "stalled" then S.Stalled = S.Stalled + 1 else S.Expired = S.Expired + 1 end
	table.insert(Brain.Log, 1, { Brain = self.Brain.Name, Outcome = self.Outcome, Tool = self.Key, Result = Result, Random = self.Random,
		Secs = math.floor(Now - self.Started + 0.5), Chance = math.floor(self.Chance * 100 + 0.5) / 100 })
	Brain.Log[LOG_MAX + 1] = nil
	return Result
end
