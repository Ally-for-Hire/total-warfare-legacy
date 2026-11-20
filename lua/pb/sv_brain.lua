-- PB brains (docs/BRAIN.md): every decision is an attempt at an outcome, made with one tool from a fixed set.
--   predict -> attempt -> record, per owner (one brain per vehicle, squad...), purely probabilistic, no training:
--   - predict: each tool's chance for this outcome = (successes + Prior * 2) / (tries + 2), from this owner's own record;
--     the expected time comes from its own successes (else the tool's guess). A tool is drawn with weight chance^3.
--   - attempt: one tool, a deadline (2.5x the expected time, clamped) and a progress probe; no gain for Stall seconds
--     ends it early. Nothing runs open-ended.
--   - record: done / stalled / expired go into the owner's record. A failed tool is excluded for the current goal;
--     when every tool has failed, tools are drawn uniformly at random (each attempt still bounded).
-- Records are shared by name (one per vehicle type: every T-85M uses and adds to the same counts) and saved per map,
-- so a later vehicle of that type starts from what earlier ones found (Brain.Save / Brain.Load). An outcome "kind:ctx"
-- with no record yet falls back to the kind's overall record ("reach:..." -> "reach").
-- Pure Lua apart from Save/Load, tested headless in tests/brain_test.lua.

PB = PB or {}
PB.Brain = PB.Brain or {}
local Brain = PB.Brain
local max, min, random = math.max, math.min, math.random

Brain.Stats = Brain.Stats or { Begun = 0, Done = 0, Stalled = 0, Expired = 0, Random = 0 }
Brain.Log = Brain.Log or {} -- last results across all owners (newest first), for debugging and live reports
Brain.Store = Brain.Store or {} -- [name] = record table, shared by every brain of that name
local LOG_MAX = 40

local Meta = {}
Meta.__index = Meta
local TryMeta = {}
TryMeta.__index = TryMeta

--- Tools: { [key] = { Prior = 0..1, Guess = seconds, Min = s, Max = s } }. Name labels log entries.
function Brain.New(Name, Tools)
	local Rec = Brain.Store[Name]
	if not Rec then Rec = {} Brain.Store[Name] = Rec end
	return setmetatable({ Name = Name, Tools = Tools, Rec = Rec }, Meta)
end

local function Kind(Outcome) return (tostring(Outcome):match("^([^:]+)")) end
local function Lookup(B, Outcome, Key)
	local R = B.Rec[Outcome] and B.Rec[Outcome][Key]
	if R and R.Tries > 0 then return R end
	local K = Kind(Outcome)
	return K ~= Outcome and B.Rec[K] and B.Rec[K][Key] or nil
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
	local R = Lookup(self, Outcome, Key)
	if not R then return Prior end
	return (R.Wins + Prior * 2) / (R.Tries + 2)
end

--- Expected seconds for Key to achieve Outcome (own successes, else the tool's guess, else Fallback).
function Meta:Expected(Outcome, Key, Fallback)
	local R = Lookup(self, Outcome, Key)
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
	-- Into the specific outcome and the kind's overall record (the fallback for places this type has not seen).
	local K = Kind(self.Outcome)
	for _, O in ipairs(K ~= self.Outcome and { self.Outcome, K } or { self.Outcome }) do
		local R = Record(self.Brain, O, self.Key)
		R.Tries = R.Tries + 1
		if Result == "done" then R.Wins, R.Secs = R.Wins + 1, R.Secs + (Now - self.Started) end
	end
	Brain.Dirty = true
	local S = Brain.Stats
	if Result == "done" then S.Done = S.Done + 1 elseif Result == "stalled" then S.Stalled = S.Stalled + 1 else S.Expired = S.Expired + 1 end
	table.insert(Brain.Log, 1, { Brain = self.Brain.Name, Outcome = self.Outcome, Tool = self.Key, Result = Result, Random = self.Random,
		Secs = math.floor(Now - self.Started + 0.5), Chance = math.floor(self.Chance * 100 + 0.5) / 100 })
	Brain.Log[LOG_MAX + 1] = nil
	return Result
end

-- Persistence (per map) ---------------------------------------------------------------------------------------------

local MAX_OUTCOMES = 400 -- per name; the oldest-tried are dropped first when a type has seen too many places

function Brain.Save(Path)
	if not Brain.Dirty or not file then return end
	Brain.Dirty = false
	for _, Rec in pairs(Brain.Store) do
		local N = 0
		for _ in pairs(Rec) do N = N + 1 end
		if N > MAX_OUTCOMES then
			for O, Tools in pairs(Rec) do
				local T = 0
				for _, R in pairs(Tools) do T = T + R.Tries end
				if T <= 1 and O:find(":", 1, true) then Rec[O] = nil N = N - 1 end
				if N <= MAX_OUTCOMES then break end
			end
		end
	end
	file.CreateDir("pb/brains")
	file.Write(Path, util.TableToJSON(Brain.Store))
end

function Brain.Load(Path)
	local T = file and util.JSONToTable(file.Read(Path, "DATA") or "") or nil
	if type(T) ~= "table" then return false end
	-- Untrusted file: only string names and outcomes of bounded length, record tables, finite non-negative counts.
	local function N(X) X = tonumber(X) return X and X == X and X >= 0 and X < 1e9 and X or nil end
	for Name, Rec in pairs(T) do
		if type(Name) == "string" and #Name <= 128 and type(Rec) == "table" then
			local Live = Brain.Store[Name] or {}
			Brain.Store[Name] = Live
			for O, Tools in pairs(Rec) do
				if type(O) == "string" and #O <= 128 and type(Tools) == "table" then
					Live[O] = Live[O] or {}
					for K, R in pairs(Tools) do
						if type(K) == "string" and #K <= 64 and type(R) == "table" and N(R.Tries) then
							local Tries = N(R.Tries)
							Live[O][K] = { Tries = Tries, Wins = math.min(N(R.Wins) or 0, Tries), Secs = N(R.Secs) or 0 }
						end
					end
				end
			end
		end
	end
	return true
end

if hook and timer and game then
	local function Path() return "pb/brains/" .. game.GetMap() .. ".json" end
	hook.Add("InitPostEntity", "PB_BrainLoad", function()
		if Brain.Load(Path()) then print("[PB] brains: loaded what earlier vehicles learned on " .. game.GetMap()) end
	end)
	timer.Create("PB_BrainSave", 60, 0, function() Brain.Save(Path()) end)
	hook.Add("ShutDown", "PB_BrainSave", function() Brain.Save(Path()) end)
end
