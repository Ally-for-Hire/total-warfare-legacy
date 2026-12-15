-- TW brains (dev/docs/BRAIN.md): every decision is an attempt at an outcome, made with one tool from a fixed set.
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
-- Pure Lua apart from Save/Load, tested headless in dev/tests/brain_test.lua.

TW = TW or {}
TW.Brain = TW.Brain or {}
local Brain = TW.Brain
local max, min, random = math.max, math.min, math.random
local Adapt = TW.Adapt -- one estimate and one draw weight for every learner (sv_adapt.lua)
local PRIOR_STRENGTH, SHARP = 2, 3

Brain.Stats = Brain.Stats or { Begun = 0, Done = 0, Stalled = 0, Expired = 0, Random = 0 }
Brain.Stats.Failed = Brain.Stats.Failed or 0
-- Why attempts failed: [name][outcome][cause] = weight; each new failure of an outcome fades the older causes by
-- WHY_FADE, so the problem is what has been going wrong lately. Situational, so not saved.
Brain.Why = Brain.Why or {}
local WHY_FADE, PROBLEM_MIN = 0.7, 1
Brain.Log = Brain.Log or {} -- last results across all owners (newest first), for debugging and live reports
Brain.Store = Brain.Store or {} -- [name] = record table, shared by every brain of that name
local LOG_MAX = 40

local Meta = {}
Meta.__index = Meta
local TryMeta = {}
TryMeta.__index = TryMeta

--- Tools: { [key] = { Prior = 0..1, Guess = seconds, Min = s, Max = s } }. Name labels log entries.
--- Remedies (optional): { [cause] = { [key] = prior } }: the tools believed to fix that cause, and how likely.
function Brain.New(name, tools, remedies)
	local rec = Brain.Store[name]
	if not rec then rec = {} Brain.Store[name] = rec end
	local why = Brain.Why[name]
	if not why then why = {} Brain.Why[name] = why end
	return setmetatable({ Name = name, Tools = tools, Rec = rec, Remedies = remedies or {}, WhyRec = why }, Meta)
end

--- The cause that has been failing Outcome lately (weight PROBLEM_MIN or more), or nil.
function Meta:Problem(outcome)
	local w = self.WhyRec[outcome]
	if not w then return nil end
	local best, bestW = nil, PROBLEM_MIN - 1e-9
	for c, v in pairs(w) do if v > bestW then best, bestW = c, v end end
	return best
end

-- Outcome keys: "kind:detail@context". Lookups fall back from the full key to the key without its context, then to
-- the kind; results are recorded into each of them (Outcomes), so learning carries over between contexts.
local function Kind(outcome) return (tostring(outcome):match("^([^:@]+)")) end
local function Bare(outcome) return (tostring(outcome):match("^([^@]+)")) end
local function Lookup(b, outcome, key)
	local r = b.Rec[outcome] and b.Rec[outcome][key]
	if r and r.Tries > 0 then return r end
	local bare = Bare(outcome)
	if bare ~= outcome then
		r = b.Rec[bare] and b.Rec[bare][key]
		if r and r.Tries > 0 then return r end
	end
	local k = Kind(outcome)
	return k ~= bare and b.Rec[k] and b.Rec[k][key] or nil
end
local Chain = {}
local function Outcomes(outcome)
	local bare, k = Bare(outcome), Kind(outcome)
	Chain[1], Chain[2], Chain[3] = outcome, nil, nil
	if bare ~= outcome then Chain[#Chain + 1] = bare end
	if k ~= bare then Chain[#Chain + 1] = k end
	return Chain
end

local function Record(b, outcome, key)
	local orValue = b.Rec[outcome]
	if not orValue then orValue = {} b.Rec[outcome] = orValue end
	local r = orValue[key]
	if not r then r = { Tries = 0, Wins = 0, Secs = 0 } orValue[key] = r end
	return r
end

--- This owner's chance that Key achieves Outcome. Priors (optional): [key] = 0..1 for this call, replacing the tool's.
function Meta:Chance(outcome, key, priors)
	local t = self.Tools[key]
	local prior = priors and priors[key] or t and t.Prior or 0.5
	local r = Lookup(self, outcome, key)
	if not r then return prior end
	return Adapt.Beta(r.Wins, r.Tries, prior, PRIOR_STRENGTH)
end

--- Expected seconds for Key to achieve Outcome (own successes, else the tool's guess, else Fallback).
function Meta:Expected(outcome, key, fallback)
	local r = Lookup(self, outcome, key)
	if r and r.Wins > 0 then return r.Secs / r.Wins end
	local t = self.Tools[key]
	return t and t.Guess or fallback or 30
end

--- Picks a tool: weighted by chance^3 among tools not in Exclude; uniformly at random once every tool is excluded.
--- While Outcome has a problem, chances are those of fixing it ("fix:<cause>", remedy priors first). Third result:
--- that cause, or nil.
function Meta:Pick(outcome, exclude, priors)
	local cause = self:Problem(outcome)
	if cause then
		local rem = self.Remedies[cause]
		if rem then
			local merged = {}
			if priors then for k, v in pairs(priors) do merged[k] = v end end
			for k, v in pairs(rem) do merged[k] = v end
			priors = merged
		end
		outcome = "fix:" .. cause .. (tostring(outcome):match("(@.+)$") or "")
	end
	local key, rnd = self:PickIn(outcome, exclude, priors)
	return key, rnd, cause
end

function Meta:PickIn(outcome, exclude, priors)
	local keys, w, sum = {}, {}, 0
	for k in pairs(self.Tools) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end) -- stable order, so draws are reproducible
	for _, k in ipairs(keys) do
		if not (exclude and exclude[k]) then
			local v = Adapt.Weight(self:Chance(outcome, k, priors), SHARP)
			w[#w + 1], sum = { k, v }, sum + v
		end
	end
	if #w == 0 then
		Brain.Stats.Random = Brain.Stats.Random + 1
		return keys[random(#keys)], true
	end
	local r = random() * sum
	for _, e in ipairs(w) do
		r = r - e[2]
		if r <= 0 then return e[1], false end
	end
	return w[#w][1], false
end

--- Starts an attempt. Probe: { Progress = fn() -> number (lower = closer), Done = fn() -> bool, Gain = number, Stall = s,
--- Expected = s (overrides the prediction, e.g. distance / speed), Basis = fn() -> what Progress measures along (a
--- route): when it changes the best is rebased, so a longer new route is not a stall }.
function Meta:Begin(outcome, probe, now, exclude, priors)
	local key, rnd, cause = self:Pick(outcome, exclude, priors)
	local t = self.Tools[key] or {}
	local exp = probe.Expected or self:Expected(outcome, key)
	local rem = cause and self.Remedies[cause]
	local ctx = tostring(outcome):match("(@.+)$") or ""
	local chance = cause and self:Chance("fix:" .. cause .. ctx, key, rem and rem[key] and { [key] = rem[key] } or priors) or self:Chance(outcome, key, priors)
	local try = setmetatable({ Brain = self, Outcome = outcome, Key = key, Random = rnd, Probe = probe, Started = now, Fix = cause,
		Deadline = now + min(max(exp * 2.5, t.Min or 10), t.Max or 180), Best = probe.Progress(), BestT = now, Chance = chance, Basis = probe.Basis and probe.Basis() }, TryMeta)
	Brain.Stats.Begun = Brain.Stats.Begun + 1
	return try
end

--- Advances an attempt: "running", or its result "done" / "stalled" / "expired" (recorded once).
function TryMeta:Step(now)
	if self.Result then return self.Result end
	local p = self.Probe
	if p.Done() then return self:Finish("done", now) end
	local v = p.Progress()
	if p.Basis then
		local k = p.Basis()
		if k ~= self.Basis then self.Basis, self.Best = k, max(self.Best, v) end
	end
	if v < self.Best - (p.Gain or 0) then self.Best, self.BestT = v, now end
	if now - self.BestT > (p.Stall or 15) then return self:Finish("stalled", now) end
	if now > self.Deadline then return self:Finish("expired", now) end
	return "running"
end

--- Pauses the clocks for Dt seconds (the owner was busy with something else, e.g. a fight, not failing this).
function TryMeta:Hold(dt)
	self.Deadline, self.BestT = self.Deadline + dt, self.BestT + dt
end

--- Ends the attempt without a lesson (the goal was replaced: says nothing about the tool).
function TryMeta:Abort() self.Result = self.Result or "aborted" end

--- Ends the attempt as a failure with a cause (e.g. "killed:at"): recorded like a stall, and the cause is remembered.
function TryMeta:Fail(now, cause)
	if self.Result then return self.Result end
	return self:Finish("failed", now, cause)
end

function TryMeta:Finish(result, now, cause)
	if self.Result then return self.Result end
	self.Result = result
	-- Into the specific outcome and the kind's overall record (the fallback for places this type has not seen).
	for _, o in ipairs(Outcomes(self.Outcome)) do
		local r = Record(self.Brain, o, self.Key)
		r.Tries = r.Tries + 1
		if result == "done" then r.Wins, r.Secs = r.Wins + 1, r.Secs + (now - self.Started) end
	end
	-- Started against a problem: also how well this tool fixes that cause (specific record only, no kind fallback).
	if self.Fix then
		local fixKey = "fix:" .. self.Fix
		local outcomeCtx = tostring(self.Outcome):match("(@.+)$")
		for pass = 1, outcomeCtx and 2 or 1 do
			local record = Record(self.Brain, pass == 1 and fixKey .. (outcomeCtx or "") or fixKey, self.Key)
			record.Tries = record.Tries + 1
			if result == "done" then record.Wins, record.Secs = record.Wins + 1, record.Secs + (now - self.Started) end
		end
	end
	local whyStats = self.Brain.WhyRec
	if result == "done" then
		whyStats[self.Outcome] = nil
	elseif cause then
		local causes = whyStats[self.Outcome]
		if not causes then causes = {} whyStats[self.Outcome] = causes end
		for causeName, weight in pairs(causes) do causes[causeName] = weight * WHY_FADE end
		causes[cause] = (causes[cause] or 0) + 1
	end
	Brain.Dirty = true
	local stats = Brain.Stats
	if result == "done" then stats.Done = stats.Done + 1 elseif result == "stalled" then stats.Stalled = stats.Stalled + 1
	elseif result == "failed" then stats.Failed = stats.Failed + 1 else stats.Expired = stats.Expired + 1 end
	table.insert(Brain.Log, 1, { Brain = self.Brain.Name, Outcome = self.Outcome, Tool = self.Key, Result = result, Random = self.Random,
		Secs = math.floor(now - self.Started + 0.5), Chance = math.floor(self.Chance * 100 + 0.5) / 100, T = self.Started, Why = cause, Fix = self.Fix })
	Brain.Log[LOG_MAX + 1] = nil
	return result
end

-- Persistence (per map) ---------------------------------------------------------------------------------------------

local MAX_OUTCOMES = 400 -- per name; the oldest-tried are dropped first when a type has seen too many places

function Brain.Save(path)
	if not Brain.Dirty or not file then return end
	Brain.Dirty = false
	for _, outcomes in pairs(Brain.Store) do
		local outcomeCount = 0
		for _ in pairs(outcomes) do outcomeCount = outcomeCount + 1 end
		if outcomeCount > MAX_OUTCOMES then
			for outcome, tools in pairs(outcomes) do
				local tries = 0
				for _, toolRec in pairs(tools) do tries = tries + toolRec.Tries end
				if tries <= 1 and outcome:find(":", 1, true) then outcomes[outcome] = nil outcomeCount = outcomeCount - 1 end
				if outcomeCount <= MAX_OUTCOMES then break end
			end
		end
	end
	file.CreateDir("tw/brains")
	file.Write(path, util.TableToJSON(Brain.Store))
end

function Brain.Load(path)
	local saved = file and util.JSONToTable(file.Read(path, "DATA") or "") or nil
	if type(saved) ~= "table" then return false end
	-- Untrusted file: only string names and outcomes of bounded length, record tables, finite non-negative counts.
	local function validCount(value) value = tonumber(value) return value and value == value and value >= 0 and value < 1e9 and value or nil end
	for name, outcomes in pairs(saved) do
		if type(name) == "string" and #name <= 128 and type(outcomes) == "table" then
			local live = Brain.Store[name] or {}
			Brain.Store[name] = live
			for outcome, tools in pairs(outcomes) do
				if type(outcome) == "string" and #outcome <= 128 and type(tools) == "table" then
					live[outcome] = live[outcome] or {}
					for toolKey, toolRec in pairs(tools) do
						if type(toolKey) == "string" and #toolKey <= 64 and type(toolRec) == "table" and validCount(toolRec.Tries) then
							local tries = validCount(toolRec.Tries)
							live[outcome][toolKey] = { Tries = tries, Wins = math.min(validCount(toolRec.Wins) or 0, tries), Secs = validCount(toolRec.Secs) or 0 }
						end
					end
				end
			end
		end
	end
	return true
end

if hook and timer and game then
	local function Path() return "tw/brains/" .. game.GetMap() .. ".json" end
	hook.Add("InitPostEntity", "TW_BrainLoad", function()
		if Brain.Load(Path()) then TW.Print("[TW] brains: loaded what earlier vehicles learned on " .. game.GetMap()) end
	end)
	timer.Create("TW_BrainSave", 60, 0, function() Brain.Save(Path()) end)
	hook.Add("ShutDown", "TW_BrainSave", function() Brain.Save(Path()) end)
end
