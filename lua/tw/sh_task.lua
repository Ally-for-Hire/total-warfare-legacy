-- Background work, shown while it runs (tw_task_popups, off by default): one pop-up per job from its first second to its
-- end, with how long it has run, how long is left when that is known, and whether it failed. The server keeps the list
-- and sends it; clients show it as notices (cl_holo_notice.lua). Any system reports with
--   TW.Task.Start(id, label, { StartsIn = s, Eta = s, Since = CurTime() it began })
--   TW.Task.Progress(id, share 0..1)
--   TW.Task.End(id, ok, note)
-- Work that already runs as a TW.Job (sv_tick.lua) or a paste needs nothing: the watcher here reports it.
TW.Task = TW.Task or {}
local T = TW.Task
local floor, max, min = math.floor, math.max, math.min
local RUNNING, DONE, FAILED = 0, 1, 2

--- The line and bar (0..1, or nil when unknown) a task shows at Now.
function T.Text(task, now)
	if task.State ~= RUNNING then
		local took = floor(max(0, (task.Ended or now) - task.Began) + 0.5)
		if task.State == DONE then return TW.L("task.done", "Done in %d s", took), 1 end
		return TW.L("task.failed", "Failed after %d s: %s", took, task.Note or ""), nil
	end
	if now < task.Began then return TW.L("task.starts", "starts in %d s", math.ceil(task.Began - now)), nil end
	local ran = now - task.Began
	local share, left = task.Share, nil
	if share and share > 0.05 then
		left = ran * (1 - share) / share
	elseif not share and task.Eta and task.Eta > 0 then
		if ran >= task.Eta then return TW.L("task.over", "%d s so far, longer than last time", floor(ran)), nil end
		share, left = ran / task.Eta, task.Eta - ran
	end
	if left then return TW.L("task.left", "%d s so far, about %d s left", floor(ran), math.ceil(left)), share end
	return TW.L("task.ran", "%d s so far", floor(ran)), share
end

if SERVER or not CLIENT then
	T.List = T.List or {} -- id -> the task, while it is announced or running
	T.Seen = T.Seen or {} -- job name -> { At, Shown, Err }: what the watcher is timing
	T.Last = T.Last or {} -- job name -> how long it took last time (this map)

	function T.On()
		local cv = TW.CV and TW.CV.TaskPopups
		return cv ~= nil and cv:GetBool()
	end

	function T.Send(task, ply)
		if not T.On() then return end
		net.Start(TW.Net.Task)
			net.WriteString(task.Id)
			net.WriteString(task.Label)
			net.WriteUInt(task.State, 2)
			net.WriteFloat(task.Began)
			net.WriteFloat(task.Eta or 0)
			net.WriteFloat(task.Share or -1)
			net.WriteString(task.Note or "")
		if ply then net.Send(ply) else net.Broadcast() end
	end

	function T.Start(id, label, opts)
		opts = opts or {}
		local now = CurTime()
		local task = { Id = id, Label = string.sub(label, 1, 96), State = RUNNING, Eta = opts.Eta, SentAt = now,
			Began = opts.Since or (now + (opts.StartsIn or 0)) }
		T.List[id] = task
		T.Send(task)
	end

	function T.Progress(id, share)
		local task = T.List[id]
		if not task then return end
		task.Share = min(max(share, 0), 1)
		if CurTime() - task.SentAt >= 0.25 then
			task.SentAt = CurTime()
			T.Send(task)
		end
	end

	function T.End(id, ok, note)
		local task = T.List[id]
		if not task then return end
		T.List[id] = nil
		task.State, task.Note = ok == false and FAILED or DONE, note and string.sub(tostring(note), 1, 96) or nil
		T.Send(task)
	end

	-- The watcher ----------------------------------------------------------------------------------------------------------

	local LABEL = {
		nav_build = "Building soldier navigation", inf_warmup = "Loading soldiers", veh_warmup = "Loading vehicles",
		foundry_v2 = "Designing tanks", vnav_build = "Building vehicle routes", vnav_regions = "Mapping vehicle ground",
		ways_build = "Building climbing routes", veh_prep = "Preparing a vehicle", paste = "Building a vehicle",
		nav_solve = "Planning soldier routes", vnav_solve = "Planning vehicle routes", ways_path = "Planning climbing routes",
		concept_vehicle = "Generating a vehicle", concept_publish = "Publishing a vehicle",
	}
	-- Routine route planning runs all war long: shown only when it backs up.
	local DRAIN = { nav_solve = true, vnav_solve = true, ways_path = true }
	local SHOW_AFTER, DRAIN_AFTER = 1, 5

	local function Label(name)
		if LABEL[name] then return LABEL[name] end
		if name:find("^debug_dump") then return "Writing a debug report" end
		if name:find("colony") then return "Building a settlement" end
		return "Background work: " .. name:gsub("_", " ")
	end

	--- A watched job threw (sv_tick.lua): its pop-up ends as failed.
	function T.JobFailed(name, err)
		local seen = T.Seen[name]
		if seen then seen.Err = tostring(err) end
	end

	local Live = {}
	function T.Watch(now)
		for name in pairs(Live) do Live[name] = nil end
		for name in pairs(TW.Jobs or {}) do Live[name] = true end
		local paste = TW.Paste
		if paste and paste.Active then Live.paste = true end
		for name in pairs(Live) do
			local seen = T.Seen[name]
			if not seen then
				seen = { At = now }
				T.Seen[name] = seen
			end
			if not seen.Shown and now - seen.At >= (DRAIN[name] and DRAIN_AFTER or SHOW_AFTER) then
				seen.Shown = true
				T.Start("job:" .. name, Label(name), { Since = seen.At, Eta = not DRAIN[name] and T.Last[name] or nil })
			end
		end
		for name, seen in pairs(T.Seen) do
			if not Live[name] then
				T.Seen[name] = nil
				local err = seen.Err or (name == "paste" and paste and paste.Last and paste.Last.Err)
				if seen.Shown then
					if not err then T.Last[name] = now - seen.At end
					T.End("job:" .. name, not err, err)
				end
			end
		end
	end

	if timer then timer.Create("TW_TaskWatch", 0.5, 0, function() T.Watch(CurTime()) end) end
	if hook then
		hook.Add("PlayerInitialSpawn", "TW_TaskJoin", function(ply)
			timer.Simple(5, function()
				if IsValid(ply) then for _, task in pairs(T.List) do T.Send(task, ply) end end
			end)
		end)
	end
end

if CLIENT then
	T.Shown = T.Shown or {} -- id -> the task as the server last said it, until its notice has ended
	local HOLD, HOLD_FAILED = 3, 12

	net.Receive(TW.Net.Task, function()
		local id, label = net.ReadString(), net.ReadString()
		local task = { State = net.ReadUInt(2), Began = net.ReadFloat(), Eta = net.ReadFloat(), Share = net.ReadFloat(), Note = net.ReadString() }
		if task.Share < 0 then task.Share = nil end
		local h = TW.Holo
		if not (h and h.Notify) then return end
		local now, key = CurTime(), "task:" .. id
		task.Label = label
		if task.State ~= RUNNING then task.Ended = now end
		local text, share = T.Text(task, now)
		h.Notify(key, label, text, share, now).Task = task
		if task.State ~= RUNNING then
			h.Done(key, now, task.State == FAILED and HOLD_FAILED or HOLD)
		end
	end)
end
