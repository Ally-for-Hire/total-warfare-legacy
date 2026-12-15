-- Cause and effect: something is raised, handled later under a time budget, and each thing it raises in turn carries its
-- cause. Nothing runs inside whatever raised it; the steps nearest a player go first; a listener reacts to the same
-- subject once per cooldown; a chain stops at a set depth; what was done is kept, so "why" has an answer. Maths, paths,
-- sight and drawing stay plain functions that listeners call. With nothing queued there is no hook and no cost. A TW_
-- event (or an engine one) starts a chain by calling Raise from its ordinary hook.
if not SERVER then return end

TW.Cascade = TW.Cascade or {}
local C = TW.Cascade
local ipairs, pcall, SysTime, huge = ipairs, pcall, SysTime, math.huge

C.SHARE = 0.05 -- of one tick's length spent on steps: the same share of a second at any tick rate
C.DEPTH, C.QUEUE, C.LOG = 6, 512, 256
C.LATE, C.LIFE = 0.5, 5 -- s overdue: goes first whoever is near; is no longer news (a lasting step never is)
C.Listeners, C.Waiting, C.Records = C.Listeners or {}, C.Waiting or {}, C.Records or {}
C.Seq, C.Dropped = C.Seq or 0, C.Dropped or { Depth = 0, Full = 0, Old = 0 }
C.Errors, C.Complained = C.Errors or 0, C.Complained or {}

local function Complain(what, err)
	C.Errors = C.Errors + 1
	local now = SysTime()
	if now - (C.Complained[what] or -huge) < 30 then return end
	C.Complained[what] = now
	ErrorNoHalt("[TW] job Cascade " .. what .. ": " .. tostring(err) .. "\n")
end

--- `name` listens for `kind`: fn(ev, now) returns true when it did something. With a cooldown, a subject (ev.Key) it
--- acted on is left alone that long. The same name again replaces it (hot reload).
function C.On(kind, name, fn, cooldown)
	local list = C.Listeners[kind] or {}
	C.Listeners[kind] = list
	local entry = { Name = name, Fn = fn, Cooldown = cooldown, Last = setmetatable({}, { __mode = "k" }) }
	for i, held in ipairs(list) do
		if held.Name == name then list[i] = entry return end
	end
	list[#list + 1] = entry
end

local function Record(step, dropped)
	step.By = step.By or {} -- shared with the record: a step handled again adds to it
	C.Records[(step.Id - 1) % C.LOG + 1] = { Id = step.Id, Kind = step.Kind, Cause = step.Cause, Depth = step.Depth,
		At = step.Due, Key = step.Ev.Key, By = step.By, Dropped = dropped }
end

local Tick

--- Queues a step; the hook that works the queue exists only while there is one.
local function Wait(step)
	if #C.Waiting == 0 then hook.Add("Tick", "TW_Cascade", Tick) end
	C.Waiting[#C.Waiting + 1] = step
end

--- Something happened. ev.Key: who it is about; ev.Pos: where (players near it hear of it first). Raised by a listener,
--- it is one step further down that chain. Returns its id, or nil when it was not taken.
function C.Raise(kind, ev, delay)
	local parent = C.Current
	C.Seq = C.Seq + 1
	local step = { Id = C.Seq, Kind = kind, Ev = ev, Cause = parent and parent.Id, Depth = parent and parent.Depth + 1 or 1,
		Due = CurTime() + (delay or 0) }
	if step.Depth > C.DEPTH then
		C.Dropped.Depth = C.Dropped.Depth + 1
		Record(step, "depth")
		Complain("depth", kind .. " is step " .. step.Depth .. " of its chain")
		return nil
	end
	if #C.Waiting >= C.QUEUE then C.Dropped.Full = C.Dropped.Full + 1 return nil end
	if parent then parent.Raised = true end
	Wait(step)
	return step.Id
end

--- From inside a listener: this step is not over (a state that lasts). It is handled again after `delay`, the same link
--- of its chain. The listener stops asking when the state ends.
function C.Again(delay)
	if C.Current then C.Current.Next = CurTime() + delay end
end

local function Handle(step, now)
	local key = step.Ev.Key
	C.Current = step
	for _, listener in ipairs(C.Listeners[step.Kind] or {}) do
		local cooldown = key ~= nil and listener.Cooldown
		if not (cooldown and now - (listener.Last[key] or -huge) < cooldown) then
			local ok, acted = pcall(listener.Fn, step.Ev, now)
			if not ok then
				Complain(step.Kind .. "/" .. listener.Name, acted)
			elseif acted then
				step.By = step.By or {}
				if not table.HasValue(step.By, listener.Name) then step.By[#step.By + 1] = listener.Name end
				if cooldown then listener.Last[key] = now end
			end
		end
	end
	C.Current = nil
	if (step.By or step.Raised) and not step.Noted then
		Record(step)
		step.Noted = true
	end
	if step.Next then
		step.Due, step.Next, step.Lasting = step.Next, nil, true
		Wait(step)
	end
end

local function Near(pos, humans)
	local best = huge
	if not pos then return best end
	for _, ply in ipairs(humans) do
		local at = ply:GetPos()
		local x, y, z = at.x - pos.x, at.y - pos.y, at.z - pos.z
		local d = x * x + y * y + z * z
		if d < best then best = d end
	end
	return best
end

local function Sooner(a, b) if a.Rank ~= b.Rank then return a.Rank < b.Rank end return a.Id < b.Id end

--- For the body of an ordinary hook that starts a chain: an error is reported and goes no further.
function C.Try(what, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then Complain(what, err) end
end

--- Handles what is due, for at most `budget` seconds (always at least one step); the rest waits. What is raised meanwhile
--- is for a later run. Returns how many steps were handled.
function C.Run(now, budget)
	if #C.Waiting == 0 then return 0 end
	local due, later = {}, {}
	for _, step in ipairs(C.Waiting) do
		local list = step.Due <= now and due or later
		list[#list + 1] = step
	end
	if #due == 0 then return 0 end
	local humans = player.GetHumans()
	for _, step in ipairs(due) do step.Rank = now - step.Due > C.LATE and -1 or Near(step.Ev.Pos, humans) end
	table.sort(due, Sooner)
	C.Waiting = later
	local started, done = SysTime(), 0
	for i, step in ipairs(due) do
		if done > 0 and SysTime() - started >= budget then
			for j = i, #due do Wait(due[j]) end
			break
		end
		if now - step.Due > C.LIFE and not step.Lasting then
			C.Dropped.Old = C.Dropped.Old + 1
		else
			Handle(step, now)
			done = done + 1
		end
	end
	return done
end

--- The chain that led to step `id`, first cause first (as far back as the log still holds).
function C.Why(id)
	local chain = {}
	while id do
		local record = C.Records[(id - 1) % C.LOG + 1]
		if not record or record.Id ~= id then break end
		table.insert(chain, 1, record)
		id = record.Cause
	end
	return chain
end

function Tick()
	local ok, err = pcall(C.Run, CurTime(), engine.TickInterval() * C.SHARE)
	if not ok then
		C.Current = nil
		Complain("run", err)
	end
	if #C.Waiting == 0 then hook.Remove("Tick", "TW_Cascade") end
end

-- A Tick hook, not a timer (GMod removes a timer for good when it throws). On a reload, what was waiting goes on.
if #C.Waiting > 0 then hook.Add("Tick", "TW_Cascade", Tick) end
