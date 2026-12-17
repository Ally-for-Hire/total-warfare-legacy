-- Smoothness probe for headless runs (developer tool, not shipped, not in the loader). The run tools copy it to
-- lua/autorun/0_tw_smooth.lua so it loads before TW, and write data/tw_selftest/smooth.txt ({"limit_ms": N}); without
-- that file it does nothing.
--
-- It measures the gap between consecutive Tick hooks (the server's tick as the players feel it). For each gap over
-- the limit it says who spent the time, from TW's own callbacks timed as they run: every hook, timer, cascade
-- listener and tw_* entity method that is TW's own code (by source file) is wrapped and charged its own time without the
-- TW callbacks it calls. TW's job coroutines run inside the TW_Jobs hook; the step a job last named (TW.JobNote) and the
-- slices TW itself recorded as slow (TW.JobSlow) are attached to the event.
--
-- A gap is TW-caused when taking TW's measured time out leaves it at or under the limit (the stall would not have
-- happened without TW). Otherwise it is outside TW (other addons, engine loads, physics) unless the dev tools and probe
-- are what is needed to pass the limit (harness). A gap during a vehicle paste is also marked as a vehicle-spawn stall.
-- What this cannot see: engine work TW provoked that runs outside any TW callback (it reads as outside TW).
-- Two records keep a long run honest. Smooth.Causes holds one row per (class, cause): count, worst and total ms, first,
-- last and worst T. It is bounded by the number of distinct causes (MaxCauses, then one "other" row per class), never by
-- how long the run is, so a stall at minute 18 is as visible as one at second 2. Smooth.Events holds the KEEP worst stalls
-- with their detail (top callbacks, job slices, vehicle-spawn data). The outside class is one cause: its text carries the
-- stall's own milliseconds, which the row aggregates instead.
-- Writes data/tw_selftest/smooth.json every few seconds while it changes.
if not SERVER then return end
local cfg = util.JSONToTable(file.Read("tw_selftest/smooth.txt", "DATA") or "")
if not cfg or not tonumber(cfg.limit_ms) then return end

local SysTime, CurTime = SysTime, CurTime
local hookAdd, timerCreate, timerSimple = hook.Add, timer.Create, timer.Simple
local getinfo = debug.getinfo
local floor = math.floor

local Smooth = { Limit = tonumber(cfg.limit_ms), Ticks = 0, WorstMs = 0, WorstAt = 0, Over = { tw = 0, harness = 0, outside = 0 },
	SpawnOver = 0, SpawnTwOver = 0, Events = {}, Dropped = 0, Wrapped = { hook = 0, timer = 0, cascade = 0, ent = 0 }, Note = nil,
	RunFlag = false, Dirty = true }
TW_Smooth = Smooth
Smooth.KEEP = 60
Smooth.MaxCauses = 256
Smooth.Causes, Smooth.CauseCount = {}, 0

local function Round(x) return floor(x * 10 + 0.5) / 10 end

--- Whose code a source file is: "tw" for the shipped mod, "harness" for the dev tools and test probes, nil otherwise.
function Smooth.Owner(src)
	if type(src) ~= "string" then return nil end
	if src:find("lua/tw/dev/", 1, true) or src:find("tw_selftest", 1, true) or src:find("0_tw_smooth", 1, true) then return "harness" end
	if src:find("lua/tw/", 1, true) or src:find("tw_total_warfare", 1, true) then return "tw" end
end

--- The gap's class from the time each owner spent in it. parts: { [name] = { Ms = own ms, Owner = "tw" | "harness" } }.
--- Returns nil (not over the limit), or "tw" | "harness" | "outside", then the cause's name, TW's ms, harness ms and
--- the five costliest callbacks of TW and the harness.
function Smooth.Classify(ms, limit, parts)
	if ms <= limit then return nil end
	local tw, harness, topName, topMs = 0, 0, nil, -1
	local list = {}
	for name, part in pairs(parts) do
		if part.Owner == "tw" then tw = tw + part.Ms else harness = harness + part.Ms end
		list[#list + 1] = { Name = name, Ms = part.Ms, Owner = part.Owner }
	end
	table.sort(list, function(a, b) if a.Ms ~= b.Ms then return a.Ms > b.Ms end return a.Name < b.Name end)
	local class
	if ms - tw <= limit and tw > 0 then class = "tw"
	elseif ms - harness <= limit and harness > 0 then class = "harness"
	else class = "outside" end
	local cause
	for _, row in ipairs(list) do
		if class == "outside" or row.Owner == class then cause = row.Name break end
	end
	if class == "outside" then cause = "outside TW: " .. Round(ms - tw - harness) .. " ms in no TW callback" end
	local top = {}
	for i = 1, math.min(5, #list) do top[i] = { Name = list[i].Name, Ms = Round(list[i].Ms), Owner = list[i].Owner } end
	return class, cause, tw, harness, top
end

-- Own time per named callback: each wrapped call charges the time it took without the wrapped calls inside it.
local stack, depth = {}, 0
local cost, owners = {}, {}
local function Enter(name, owner)
	depth = depth + 1
	local f = stack[depth]
	if not f then f = {} stack[depth] = f end
	f.name, f.owner, f.child, f.t = name, owner, 0, SysTime()
end
local function Leave()
	local f = stack[depth]
	if not f then return end
	local dt = SysTime() - f.t
	depth = depth - 1
	if depth > 0 then stack[depth].child = stack[depth].child + dt end
	cost[f.name] = (cost[f.name] or 0) + dt - f.child
	owners[f.name] = f.owner
end
local function Done(...) Leave() return ... end

--- fn timed as `name` of `owner`. Errors pass through untouched.
function Smooth.Wrap(name, owner, fn)
	return function(...) Enter(name, owner) return Done(fn(...)) end
end

local function Source(fn)
	local info = type(fn) == "function" and getinfo(fn, "S")
	return info and info.short_src, info and info.linedefined
end
local function Short(src, line) return tostring(src):match("([^/]*)$") .. ":" .. tostring(line) end

-- What the gap just closed held: filled by the tick close below.
local function Parts()
	local parts = {}
	for name, secs in pairs(cost) do parts[name] = { Ms = secs * 1000, Owner = owners[name] } end
	return parts
end

local function Spawning()
	local p = TW and TW.Paste
	local job = p and p.Active
	return job
end

--- Adds one stall to its cause's row. A new cause past MaxCauses goes into the class's "other" row (folded = true).
function Smooth.Tally(class, cause, ms, t, spawn)
	if class == "outside" then cause = "outside TW" end -- one fixed row: it never counts against MaxCauses
	local key = class .. "\0" .. cause
	local row = Smooth.Causes[key]
	if not row then
		if class ~= "outside" and Smooth.CauseCount >= Smooth.MaxCauses then
			cause = "other"
			key = class .. "\0" .. cause
			row = Smooth.Causes[key]
		elseif class ~= "outside" then
			Smooth.CauseCount = Smooth.CauseCount + 1
		end
		if not row then
			row = { class = class, cause = cause, count = 0, worst_ms = 0, total_ms = 0, first_t = t, last_t = t, worst_t = t, spawn_count = 0,
				folded = cause == "other" or nil }
			Smooth.Causes[key] = row
		end
	end
	row.count, row.total_ms, row.last_t = row.count + 1, row.total_ms + ms, t
	if ms > row.worst_ms then row.worst_ms, row.worst_t = ms, t end
	if spawn then row.spawn_count = row.spawn_count + 1 end
end

-- Every slow job slice of the run, not only those of the KEEP worst events: one row per job and the first word of the
-- step it last named ("decode", "precache", "part"), bounded by MAX_SLICE_ROWS (then one "other" row per job).
Smooth.Slices, Smooth.SliceCount, Smooth.MAX_SLICE_ROWS = {}, 0, 64
local function SliceRow(row)
	local key = tostring(row.Job) .. " " .. (tostring(row.Note or "-"):match("^(%S+)") or "-")
	if not Smooth.Slices[key] and Smooth.SliceCount >= Smooth.MAX_SLICE_ROWS then key = tostring(row.Job) .. " other" end
	local r = Smooth.Slices[key]
	if not r then
		r = { key = key, count = 0, total_ms = 0, worst_ms = 0, first_t = row.At }
		Smooth.Slices[key] = r
		Smooth.SliceCount = Smooth.SliceCount + 1
	end
	r.count, r.total_ms, r.last_t = r.count + 1, r.total_ms + row.Ms, row.At
	if row.Ms > r.worst_ms then r.worst_ms, r.worst_note, r.worst_t = row.Ms, row.Note, row.At end
end

-- The fort pass (TW.Fort.Think: one timer call over every site). While it runs, its named steps are timed inclusive of
-- what they call (a nested step is also inside its caller's time), so a slow pass shows which step cost it: per
-- over-limit gap (event.FortParts) and, for gaps the fort timer caused, over the whole run (Smooth.FortRows).
local fortDepth, fortCost = 0, {}
Smooth.FortRows = {}
local function FortAdd(name, t0, ...)
	fortCost[name] = (fortCost[name] or 0) + SysTime() - t0
	return ...
end
local function FortPart(name, fn)
	return function(...)
		if fortDepth == 0 then return fn(...) end
		return FortAdd(name, SysTime(), fn(...))
	end
end
local function FortLeave(t0, ...)
	fortDepth = fortDepth - 1
	return FortAdd("Think", t0, ...)
end
local function FortThink(fn)
	return function(...)
		fortDepth = fortDepth + 1
		return FortLeave(SysTime(), fn(...))
	end
end
local function FortRecord(event)
	if not next(fortCost) then return end
	event.FortParts = {}
	for name, secs in pairs(fortCost) do
		local ms = Round(secs * 1000)
		event.FortParts[name] = ms
		if event.Cause == "timer TW_Fort" then
			local r = Smooth.FortRows[name]
			if not r then r = { name = name, count = 0, total_ms = 0, worst_ms = 0 } Smooth.FortRows[name] = r end
			r.count, r.total_ms = r.count + 1, r.total_ms + ms
			if ms > r.worst_ms then r.worst_ms, r.worst_t = ms, event.T end
		end
	end
end

local seenSlow = setmetatable({}, { __mode = "k" })
local function Record(ms, parts, spawn)
	local class, cause, twMs, harnessMs, top = Smooth.Classify(ms, Smooth.Limit, parts)
	Smooth.Over[class] = Smooth.Over[class] + 1
	Smooth.Tally(class, cause, ms, CurTime(), spawn)
	local event = { T = Round(CurTime()), Ms = Round(ms), Class = class, Cause = cause, TwMs = Round(twMs), HarnessMs = Round(harnessMs), Top = top,
		Note = Smooth.Note }
	if spawn then
		Smooth.SpawnOver = Smooth.SpawnOver + 1
		if class == "tw" then Smooth.SpawnTwOver = Smooth.SpawnTwOver + 1 end
		event.VehicleSpawn = { Async = spawn.Ticks ~= nil, Sync = Smooth.RunFlag, Ticks = spawn.Ticks, WorstPart = spawn.WorstEntClass, WorstPartMs = spawn.WorstEntMs and Round(spawn.WorstEntMs) or nil }
	end
	local slow = TW and TW.JobSlow
	if slow then
		for _, row in ipairs(slow) do
			if not seenSlow[row] then
				seenSlow[row] = true
				event.JobSlices = event.JobSlices or {}
				event.JobSlices[#event.JobSlices + 1] = { Job = row.Job, Ms = row.Ms, Note = row.Note }
				SliceRow(row)
			end
		end
	end
	FortRecord(event)
	if #Smooth.Events >= Smooth.KEEP then -- the list holds the worst stalls: a longer one takes the place of the shortest held
		local low = 1
		for i, held in ipairs(Smooth.Events) do
			if held.Ms < Smooth.Events[low].Ms then low = i end
		end
		Smooth.Dropped = Smooth.Dropped + 1
		if Smooth.Events[low].Ms >= event.Ms then return end
		table.remove(Smooth.Events, low)
	end
	Smooth.Events[#Smooth.Events + 1] = event
end

local last, wasSpawning = nil, false
--- One Tick hook call: closes the gap since the last one.
function Smooth.Tick()
	depth = 0 -- an error inside a wrapped call leaves the stack open; every tick starts clean
	local now = SysTime()
	local job = Spawning()
	if last then
		local ms = (now - last) * 1000
		Smooth.Ticks, Smooth.Dirty = Smooth.Ticks + 1, true
		if ms > Smooth.WorstMs then Smooth.WorstMs, Smooth.WorstAt = ms, CurTime() end
		if ms > Smooth.Limit then
			Record(ms, Parts(), (job or wasSpawning or Smooth.RunFlag) and (job or {}) or nil)
		end
	end
	for name in pairs(cost) do cost[name] = nil end
	for name in pairs(fortCost) do fortCost[name] = nil end
	fortDepth = 0
	Smooth.Note, Smooth.RunFlag, wasSpawning, last = nil, false, job ~= nil, now
end

--- The summary table written to smooth.json.
function Smooth.Report()
	local over = Smooth.Over
	local causes = {}
	for _, row in pairs(Smooth.Causes) do
		causes[#causes + 1] = { class = row.class, cause = row.cause, count = row.count, worst_ms = Round(row.worst_ms), total_ms = Round(row.total_ms),
			first_t = Round(row.first_t), last_t = Round(row.last_t), worst_t = Round(row.worst_t), spawn_count = row.spawn_count, folded = row.folded }
	end
	table.sort(causes, function(a, b)
		if a.class ~= b.class then return a.class < b.class end
		if a.total_ms ~= b.total_ms then return a.total_ms > b.total_ms end
		return a.cause < b.cause
	end)
	local events = {}
	for i, event in ipairs(Smooth.Events) do events[i] = event end
	table.sort(events, function(a, b) return a.T < b.T end)
	local slices, fortParts = {}, {}
	for _, r in pairs(Smooth.Slices) do slices[#slices + 1] = { key = r.key, count = r.count, total_ms = Round(r.total_ms), worst_ms = Round(r.worst_ms),
		worst_note = r.worst_note, worst_t = r.worst_t, first_t = r.first_t, last_t = r.last_t } end
	table.sort(slices, function(a, b) if a.total_ms ~= b.total_ms then return a.total_ms > b.total_ms end return a.key < b.key end)
	for _, r in pairs(Smooth.FortRows) do fortParts[#fortParts + 1] = { name = r.name, count = r.count, total_ms = Round(r.total_ms),
		worst_ms = Round(r.worst_ms), worst_t = r.worst_t } end
	table.sort(fortParts, function(a, b) if a.total_ms ~= b.total_ms then return a.total_ms > b.total_ms end return a.name < b.name end)
	return { limit_ms = Smooth.Limit, ticks = Smooth.Ticks, worst_ms = Round(Smooth.WorstMs), worst_at = Round(Smooth.WorstAt),
		over_total = over.tw + over.harness + over.outside, tw_over = over.tw, harness_over = over.harness, outside_over = over.outside,
		spawn_over = Smooth.SpawnOver, spawn_tw_over = Smooth.SpawnTwOver, causes = causes, events = events, events_dropped = Smooth.Dropped,
		wrapped = Smooth.Wrapped, job_slices = slices, fort_parts = fortParts }
end

-- Wrapping ---------------------------------------------------------------------------------------------------------
function hook.Add(event, id, fn)
	local src, line = Source(fn)
	local owner = Smooth.Owner(src)
	if owner then
		Smooth.Wrapped.hook = Smooth.Wrapped.hook + 1
		return hookAdd(event, id, Smooth.Wrap("hook " .. tostring(event) .. "/" .. tostring(id), owner, fn))
	end
	return hookAdd(event, id, fn)
end
function timer.Create(id, delay, reps, fn)
	local owner = Smooth.Owner((Source(fn)))
	if owner then
		Smooth.Wrapped.timer = Smooth.Wrapped.timer + 1
		return timerCreate(id, delay, reps, Smooth.Wrap("timer " .. tostring(id), owner, fn))
	end
	return timerCreate(id, delay, reps, fn)
end
function timer.Simple(delay, fn)
	local src, line = Source(fn)
	local owner = Smooth.Owner(src)
	if owner then
		Smooth.Wrapped.timer = Smooth.Wrapped.timer + 1
		return timerSimple(delay, Smooth.Wrap("timer.Simple " .. Short(src, line), owner, fn))
	end
	return timerSimple(delay, fn)
end

-- tw_* scripted entities: their per-tick methods, charged as "ent <class>:<method>".
hookAdd("PreRegisterSENT", "TW_Smooth", function(ent, class)
	if type(class) ~= "string" or class:sub(1, 3) ~= "tw_" then return end
	for _, method in ipairs({ "Think", "BehaveUpdate", "BodyUpdate", "OnTakeDamage", "OnKilled", "HandleStuck" }) do
		if type(ent[method]) == "function" then
			Smooth.Wrapped.ent = Smooth.Wrapped.ent + 1
			ent[method] = Smooth.Wrap("ent " .. class .. ":" .. method, "tw", ent[method])
		end
	end
end)

-- TW's own tables, once it has loaded: cascade listeners (named steps), the job step note and the synchronous paste.
local function WrapListener(kind, entry)
	if entry.Smoothed then return end
	local owner = Smooth.Owner((Source(entry.Fn)))
	if not owner then return end
	entry.Fn, entry.Smoothed = Smooth.Wrap("cascade " .. tostring(kind) .. "/" .. tostring(entry.Name), owner, entry.Fn), true
	Smooth.Wrapped.cascade = Smooth.Wrapped.cascade + 1
end
function Smooth.Attach()
	local c = TW and TW.Cascade
	if c and c.Listeners then
		for kind, list in pairs(c.Listeners) do
			for _, entry in ipairs(list) do WrapListener(kind, entry) end
		end
		if not c.OnSmoothed and c.On then
			c.OnSmoothed = true
			local on = c.On
			c.On = function(kind, name, fn, cooldown)
				on(kind, name, fn, cooldown)
				for _, entry in ipairs(c.Listeners[kind] or {}) do
					if entry.Name == name then WrapListener(kind, entry) end
				end
			end
		end
	end
	if TW and TW.JobNote and not Smooth.JobNoteSmoothed then
		Smooth.JobNoteSmoothed = true
		local note = TW.JobNote
		TW.JobNote = function(text) Smooth.Note = text return note(text) end
	end
	local fort = TW and TW.Fort
	if fort and fort.Think and not Smooth.FortSmoothed then
		Smooth.FortSmoothed = true
		local function Parts(tbl, prefix, names)
			if type(tbl) ~= "table" then return end
			for _, name in ipairs(names) do
				if type(tbl[name]) == "function" then tbl[name] = FortPart(prefix .. name, tbl[name]) end
			end
		end
		Parts(fort, "F.", { "Cap", "Want", "Saving", "Crew", "WallModel", "ModelSpan", "PlanWall", "Occupied", "Depot", "DepotHand",
			"Footing", "Slot", "CellSite", "Recruit", "Strays", "Retire", "Sapper", "MarkPiece" })
		Parts(TW.FortWhy, "Why.", { "Context", "Facts", "Judge", "Facing", "Line", "Text" })
		Parts(TW.Sectors, "Sectors.", { "FortCells", "OutwardYaw" })
		Parts(TW.Units, "Units.", { "GroundAt", "Wet" })
		Parts(TW.Haul, "Haul.", { "Start", "On", "Able" })
		Parts(TW.Garrison, "Garrison.", { "Sites" })
		Parts(TW.Doctrine, "Doctrine.", { "Of" })
		Parts(TW.Structure, "Structure.", { "Seat" })
		Parts(TW.Strike, "Strike.", { "Block" })
		Parts(TW.Works, "Works.", { "Add" })
		Parts(TW, "TW.", { "ActiveBases", "Tell" })
		Parts(ents, "ents.", { "Create" })
		fort.Think = FortThink(fort.Think)
	end
	local p = TW and TW.Paste
	if p and p.Run and not Smooth.RunSmoothed then
		Smooth.RunSmoothed = true
		local run = p.Run
		p.Run = function(...) Smooth.RunFlag = true return run(...) end
	end
end

local function Flush()
	if not Smooth.Dirty then return end
	Smooth.Dirty = false
	file.Write("tw_selftest/smooth.json", util.TableToJSON(Smooth.Report()))
end

hookAdd("Tick", "TW_Smooth", Smooth.Tick)
hookAdd("InitPostEntity", "TW_Smooth", function() timerSimple(0, Smooth.Attach) end)
timerCreate("TW_SmoothFlush", 3, 0, Flush)
Smooth.Flush = Flush
print("[smooth] loaded, limit " .. Smooth.Limit .. " ms")
