-- Stall attribution, test servers only (drop in lua/autorun/ so it loads first; writes data/tw_judge/stalls2.txt): times hooks, timers, entity callbacks and heavy engine calls per frame.
if not SERVER then return end
local SysTime, unpack = SysTime, unpack
local acc, num = {}, {}
local function Done(t, label, ...) local d = SysTime() - t acc[label] = (acc[label] or 0) + d num[label] = (num[label] or 0) + 1 return ... end
local function Timed(label, fn) return function(...) return Done(SysTime(), label, fn(...)) end end
local function Src(kind, fn) local i = debug.getinfo(fn, "S") return kind .. " " .. (i.source:match("lua/(.*)$") or i.source) .. ":" .. i.linedefined end
local hookAdd, timerCreate, timerSimple = hook.Add, timer.Create, timer.Simple
hook.Add = function(ev, id, fn, ...) if isfunction(fn) then fn = Timed(Src("hook " .. ev, fn), fn) end return hookAdd(ev, id, fn, ...) end
timer.Create = function(id, delay, reps, fn) if isfunction(fn) then fn = Timed(Src("timer", fn), fn) end return timerCreate(id, delay, reps, fn) end
timer.Simple = function(delay, fn) if isfunction(fn) then fn = Timed(Src("simple", fn), fn) end return timerSimple(delay, fn) end
local function Wrap(t, key, label) local fn = t and t[key] if isfunction(fn) then t[key] = Timed("call " .. label, fn) end end
Wrap(util, "PrecacheModel", "util.PrecacheModel") Wrap(util, "PrecacheSound", "util.PrecacheSound")
Wrap(ents, "Create", "ents.Create") Wrap(file, "Read", "file.Read") Wrap(file, "Write", "file.Write") Wrap(file, "Find", "file.Find")
Wrap(util, "Compress", "util.Compress") Wrap(util, "Decompress", "util.Decompress") Wrap(util, "TableToJSON", "util.TableToJSON") Wrap(util, "JSONToTable", "util.JSONToTable") Wrap(util, "CRC", "util.CRC") Wrap(ents, "FindInSphere", "ents.FindInSphere") Wrap(game, "CleanUpMap", "game.CleanUpMap") Wrap(_G, "collectgarbage", "collectgarbage")
local E = FindMetaTable("Entity")
Wrap(E, "Spawn", "Spawn") Wrap(E, "Activate", "Activate") Wrap(E, "SetModel", "SetModel") Wrap(E, "PhysicsInit", "PhysicsInit") Wrap(E, "PhysicsInitConvex", "PhysicsInitConvex") Wrap(E, "PhysicsInitMultiConvex", "PhysicsInitMultiConvex")
for _, n in ipairs({ "Weld", "NoCollide", "Ballsocket", "AdvBallsocket", "Axis", "Rope" }) do Wrap(constraint, n, "constraint." .. n) end
local P = FindMetaTable("PathFollower") if P then Wrap(P, "Compute", "Path:Compute") end
hookAdd("OnEntityCreated", "zzTWProf", function(e)
	timerSimple(0, function()
		if not IsValid(e) or not e:IsScripted() then return end
		local c = e:GetClass()
		for _, n in ipairs({ "Think", "BehaveUpdate", "BodyUpdate", "PhysicsSimulate" }) do
			local fn = e[n] if isfunction(fn) then e[n] = Timed("ent " .. c .. ":" .. n, fn) end
		end
	end)
end)
local start, heap = SysTime(), collectgarbage("count")
hookAdd("Think", "zzTWProf", function()
	local now, kb = SysTime(), collectgarbage("count")
	local d = now - start
	if d > 0.5 then
		local keys = {} for k, v in pairs(acc) do if v > 0.004 then keys[#keys + 1] = k end end
		table.sort(keys, function(a, b) return acc[a] > acc[b] end)
		local out = {} for i = 1, math.min(6, #keys) do local k = keys[i] out[i] = string.format("%.0fms x%d %s", acc[k] * 1000, num[k], k) end
		file.Append("tw_judge/stalls2.txt", string.format("%.1f\t%.0f\t%.0f\t%s\n", CurTime(), d * 1000, (kb - heap) / 1024, table.concat(out, " ;; ")))
	end
	acc, num, start, heap = {}, {}, now, kb
end)
local seen = setmetatable({}, { __mode = "k" })
hookAdd("Think", "zzTWJobs", function()
	for _, s in ipairs(TW and TW.JobSlow or {}) do
		if not seen[s] then seen[s] = true file.Append("tw_judge/jobs.txt", string.format("%.1f\t%s\t%d\t%s\n", CurTime(), s.Job, s.Ms, tostring(s.Note))) end
	end
end)
