-- Spike recorder (developer tool, loaded only with tw_dev): when the frame time climbs or one frame stalls, it writes what
-- was going on to data/tw_live/spikes.json (the last KEEP records): the physics step time, how many physics objects are
-- awake and which, what was just created (a dupe pasting, a build), what each player holds and looks at, TW's own counts.
-- It never touches the game: one subtraction a frame, and a record is gathered a few hundred entities per timer tick.
TW = TW or {}
local Sp = TW.Spikes or { Log = {}, Made = {}, Past = {}, Busy = false }
TW.Spikes = Sp
Sp.AVG_MS, Sp.STALL_MS, Sp.COOL_S, Sp.KEEP, Sp.CHUNK = 28, 80, 8, 24, 300

--- Is it time to record? Gap is the last frame's seconds, Avg the smoothed frame seconds, Last when the last record began.
function Sp.Judge(gap, avg, now, last)
	return (avg * 1000 >= Sp.AVG_MS or gap * 1000 >= Sp.STALL_MS) and now - (last or -1e9) >= Sp.COOL_S
end

--- Smooths the frame time (a tenth of the new gap each frame).
function Sp.Smooth(avg, gap) return avg + (gap - avg) * 0.1 end

local function Try(fn, ...)
	local ok, value = pcall(fn, ...)
	if ok then return value end
end

local function Top(counts, limit)
	local list = {}
	for key, n in pairs(counts) do list[#list + 1] = { key, n } end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	while #list > limit do table.remove(list) end
	return list
end

local function Players()
	local out = {}
	for _, ply in ipairs(player.GetHumans()) do
		local weapon = ply:GetActiveWeapon()
		local tr = ply:GetEyeTrace()
		local ent = tr and tr.Entity
		out[#out + 1] = { Weapon = IsValid(weapon) and weapon:GetClass() or nil, Tool = ply:GetInfo("gmod_toolmode"),
			Looking = IsValid(ent) and { ent:GetClass(), ent:GetModel(), ent:IsConstrained() and "constrained" or "free", ent:GetPhysicsObjectCount() } or nil }
	end
	return out
end

-- Gathers one record, a chunk of entities per timer tick, then writes the file.
local function Gather(rec)
	local all = ents.GetAll()
	local at, awake, classes, models = 1, 0, {}, {}
	rec.Ents = #all
	timer.Create("TW_SpikeGather", 0, 0, function()
		for i = at, math.min(at + Sp.CHUNK - 1, #all) do
			local ent = all[i]
			local phys = IsValid(ent) and ent:GetPhysicsObject()
			if phys and phys:IsValid() and not phys:IsAsleep() then
				awake = awake + 1
				classes[ent:GetClass()] = (classes[ent:GetClass()] or 0) + 1
				local model = ent:GetModel()
				if model then models[model] = (models[model] or 0) + 1 end
			end
		end
		at = at + Sp.CHUNK
		if at <= #all then return end
		timer.Remove("TW_SpikeGather")
		rec.Awake, rec.AwakeClasses, rec.AwakeModels = awake, Top(classes, 8), Top(models, 6)
		Sp.Log[#Sp.Log + 1] = rec
		while #Sp.Log > Sp.KEEP do table.remove(Sp.Log, 1) end
		Sp.Busy = false
		file.CreateDir("tw_live")
		file.Write("tw_live/spikes.json", util.TableToJSON(Sp.Log))
	end)
end

function Sp.Record(now, gap, avg)
	if Sp.Busy and now - (Sp.Last or 0) < 30 then return end -- one at a time, unless a record never finished
	Sp.Busy, Sp.Last = true, now
	local made = {}
	for k, n in pairs(Sp.Made) do made[k] = n end
	for k, n in pairs(Sp.Past) do made[k] = (made[k] or 0) + n end
	local rec = { At = os.date("%H:%M:%S"), Time = math.floor(now), GapMs = math.floor(gap * 1000), AvgMs = math.floor(avg * 1000),
		PhysStepMs = Try(function() return physenv.GetLastSimulationTime() * 1000 end), HeapKB = math.floor(collectgarbage("count")),
		Made = Top(made, 8), Players = Try(Players), Constraints = #ents.FindByClass("phys_constraint"),
		Soldiers = #ents.FindByClass("tw_soldier"), Units = Try(function() return #TW.Units.All() end),
		Perf = Try(function() return TW.CV.Performance:GetInt() end) }
	Gather(rec)
end

local last, avg = SysTime(), 0.015
hook.Add("Think", "TW_Spikes", function()
	local now = SysTime()
	local gap = now - last
	last = now
	avg = Sp.Smooth(avg, gap)
	if Sp.Judge(gap, avg, now, Sp.Last) then Sp.Record(now, gap, avg) end
end)

hook.Add("OnEntityCreated", "TW_Spikes", function(ent)
	local class = IsValid(ent) and ent:GetClass()
	if class then Sp.Made[class] = (Sp.Made[class] or 0) + 1 end
end)

timer.Create("TW_SpikesWindow", 5, 0, function() Sp.Past, Sp.Made = Sp.Made, {} end)

-- The curve: every 30 s one row (when, entities, soldiers, TW vehicles, smoothed frame ms, heap MB), the last 240 (two hours),
-- so a slow climb in entities or frame cost over a long war shows without anyone watching. data/tw_live/curve.json
Sp.Curve = Sp.Curve or {}
timer.Create("TW_SpikesCurve", 30, 0, function()
	local row = { At = os.date("%H:%M:%S"), Ents = ents.GetCount(), Soldiers = #ents.FindByClass("tw_soldier"),
		Units = Try(function() return #TW.Units.All() end), FrameMs = math.floor(avg * 1000), HeapMB = math.floor(collectgarbage("count") / 1024) }
	Sp.Curve[#Sp.Curve + 1] = row
	while #Sp.Curve > 240 do table.remove(Sp.Curve, 1) end
	file.Write("tw_live/curve.json", util.TableToJSON(Sp.Curve))
end)
