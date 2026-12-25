-- What every part of TW needs, written once. Loaded before everything else; needs nothing loaded before it.

local huge = math.huge

--- Whether V is a real number: not NaN, not infinite.
function TW.Finite(v) return type(v) == "number" and v == v and v > -huge and v < huge end

-- TW sleeps until somebody wants a war: a base is placed or a war is started. Holding the tool loads nothing. What a war
-- needs made ready is registered with TW.OnWake and started then, so a map nobody fights on pays for none of it.
-- TW.Asleep is set by the loader when a map starts; TW stays awake until the next one.
TW.WakeList = TW.WakeList or {}
TW.WarmProps = TW.WarmProps or {} -- models a war can need, by owner: a path or a list (loaded by sv_infantry_warmup.lua)
TW.WarmBodies = TW.WarmBodies or {} -- the same for props whose first spawn loads more than the model (break pieces)
TW.WarmLater = TW.WarmLater or {} -- what most wars never build, by owner: { Models, Body = as WarmBodies }; loaded when TW.Warmed(owner) is first asked

--- Fn starts work a war needs; it runs once, when TW wakes, in whatever tick that is: long work goes in a job.
function TW.OnWake(name, fn) TW.WakeList[name] = fn end

--- Somebody wants a war.
function TW.Wake()
	if not TW.Asleep or not TW.CV.Enabled:GetBool() then return end
	TW.Asleep = false
	for _, fn in SortedPairs(TW.WakeList) do fn() end
end

--- Runs Fn(now) every Dt seconds while TW is on and awake. A second call with the same Name replaces the first. Nothing
--- where there are no timers (the headless tests).
function TW.Every(name, dt, fn)
	assert(type(fn) == "function", name .. ": no function to run")
	if not (timer and timer.Create) then return end
	timer.Create(name, dt, 0, function() if not TW.Asleep and TW.CV.Enabled:GetBool() then fn(CurTime()) end end)
end

--- Saves Data at Path under data/, making its folder.
function TW.SaveFile(path, data, pretty)
	file.CreateDir(path:match("^(.*)/") or "")
	file.Write(path, util.TableToJSON(data, pretty))
end

--- The table saved at Path, or nil: none there, over Most bytes, or not one. Its content is still untrusted.
function TW.LoadFile(path, most)
	local text = file.Read(path, "DATA")
	local data = text and text ~= "" and #text < most and util.JSONToTable(text)
	return type(data) == "table" and data or nil
end

--- The entry of List with the least Cost(entry), and that cost; nil when none has one under Under (default: any). Cost
--- gives nil or false for an entry that does not count. Ok(entry), when given, is asked only of one that would win, so a
--- costly test belongs there. The first of equals wins. For the most of something, give it negated.
function TW.Least(list, cost, under, ok)
	local best, least = nil, under or huge
	for _, entry in ipairs(list) do
		local value = cost(entry)
		if value and value < least and (not ok or ok(entry)) then best, least = entry, value end
	end
	return best, best and least
end

--- The base hostile to Base that is nearest to Pos, or nil. Server only.
function TW.NearestEnemyBase(base, pos)
	return (TW.Least(TW.ActiveBases(), function(other) return TW.BasesHostile(base, other) and other:GetPos():DistToSqr(pos) end))
end

--- Man makes the first gesture of Names (activities, by name) his model has, looking from the From-th on.
function TW.Gesture(man, names, from)
	if not (man.RestartGesture and man.SelectWeightedSequence) then return end
	for i = 0, #names - 1 do
		local act = _G[names[((from or 1) + i - 1) % #names + 1]]
		if act and (man:SelectWeightedSequence(act) or -1) >= 0 then man:RestartGesture(act) return end
	end
end

--- Console command Name, for a player who asks for something: Act(ply, args) returns whether it worked and what to tell
--- them (nil: nothing).
function TW.Ask(name, help, act)
	if not concommand then return end
	concommand.Add(name, function(ply, _, args)
		if not IsValid(ply) then return end
		local ok, text = act(ply, args)
		if text then TW.NotifyPlayer(ply, text, ok and Color(130, 230, 140) or Color(255, 110, 90)) end
	end, nil, help)
end
