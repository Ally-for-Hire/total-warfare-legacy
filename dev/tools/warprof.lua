-- War profiler for swarm clones only (dev/tools/warprof.py copies it to lua/autorun/0_tw_warprof.lua, so it loads
-- before TW and can wrap its timers, hooks and entities). Writes data/tw_selftest/prof.json.
-- Modes: light = tick intervals and war activity (for before/after numbers); full = light + time per timer, hook and
-- entity method, traces and net bytes; vprof = light + the engine's own profile printed to console.log.
if not SERVER then return end
local cfg = util.JSONToTable(file.Read("tw_selftest/warprof.txt", "DATA") or "")
if not cfg then return end

local SysTime, CurTime, IsValid = SysTime, CurTime, IsValid
local hookAdd, timerCreate = hook.Add, timer.Create
local on = false
local buckets, traces, net_ = {}, {}, {}
-- Slow ticks: what Lua ran in the tick that took long (own time per bucket), against the whole tick.
local tickSelf, spikes = {}, {}
local searches = {} -- full mode: every engine path search a soldier asked for
local aims = {} -- full mode: { across, up } from each search's goal to where it was aimed; -1 across = nowhere
local waits = {} -- full mode: seconds each Ways request waited for its answer
-- Which connected piece of the navmesh each area is in, both directions of every connection counted.
local pieceOf
local function Pieces()
	local parent = {}
	local function Find(a) while parent[a] ~= a do parent[a] = parent[parent[a]] a = parent[a] end return a end
	local areas = navmesh.GetAllNavAreas()
	for _, area in ipairs(areas) do parent[area:GetID()] = area:GetID() end
	local function Join(a, b) if b and parent[b:GetID()] then parent[Find(a)] = Find(b:GetID()) end end
	for _, area in ipairs(areas) do
		local id = area:GetID()
		for _, other in ipairs(area:GetAdjacentAreas()) do Join(id, other) end
		for _, ladder in ipairs(area:GetLadders()) do
			for _, get in ipairs({ "GetTopForwardArea", "GetTopLeftArea", "GetTopRightArea", "GetTopBehindArea", "GetBottomArea" }) do
				local other = ladder[get](ladder)
				if IsValid(other) then Join(id, other) end
			end
		end
	end
	for id in pairs(parent) do parent[id] = Find(id) end
	return parent
end
local function AreaAt(pos) return navmesh.GetNearestNavArea(pos, false, 2000, false, false) end

-- Why a failed search failed, worked out after the run: whether Ways had floor at both ends, and whether the goal's area
-- can be reached from the soldier's following one-way links, then also within his jump and drop heights.
local function Flood(fromID, jump, drop)
	local start = navmesh.GetNavAreaByID(fromID)
	local seen, queue, n = { [fromID] = true }, { start }, 1
	local function Add(area) local id = area:GetID() if not seen[id] then seen[id], n = true, n + 1 queue[n] = area end end
	local i = 1
	while i <= n do
		local area = queue[i]
		i = i + 1
		for _, other in ipairs(area:GetAdjacentAreas()) do
			local dz = jump and area:ComputeAdjacentConnectionHeightChange(other)
			if not dz or (dz < jump and dz > -drop) then Add(other) end
		end
		for _, ladder in ipairs(area:GetLadders()) do
			for _, get in ipairs({ "GetTopForwardArea", "GetTopLeftArea", "GetTopRightArea", "GetTopBehindArea", "GetBottomArea" }) do
				local other = ladder[get](ladder)
				if IsValid(other) then Add(other) end
			end
		end
	end
	return seen, n
end
local function Explain()
	local floods = {}
	for _, s in ipairs(searches) do
		local x = s.extra
		if x and x.fromID and x.toID then
			local key = x.fromID .. " " .. x.jump
			local f = floods[key]
			if not f then
				local any, anyN = Flood(x.fromID)
				local lim, limN = Flood(x.fromID, x.jump, x.drop)
				f = { any = any, anyN = anyN, lim = lim, limN = limN }
				floods[key] = f
			end
			x.directed, x.within, x.anyN, x.limN = f.any[x.toID] == true, f.lim[x.toID] == true, f.anyN, f.limN
		end
	end
end

-- Time per named bucket: self = its own time without the buckets it called.
local stack, depth = {}, 0
local function Enter(name)
	depth = depth + 1
	local f = stack[depth]
	if not f then f = {} stack[depth] = f end
	f.name, f.child, f.t = name, 0, SysTime()
end
local function Leave()
	local f = stack[depth]
	if not f then return end
	local dt = SysTime() - f.t
	depth = depth - 1
	if depth > 0 then stack[depth].child = stack[depth].child + dt end
	if not on then return end
	local b = buckets[f.name]
	if not b then b = { self = 0, total = 0, n = 0, max = 0 } buckets[f.name] = b end
	b.self, b.total, b.n = b.self + dt - f.child, b.total + dt, b.n + 1
	tickSelf[f.name] = (tickSelf[f.name] or 0) + dt - f.child
	if dt > b.max then b.max = dt end
end
local function Done(...) Leave() return ... end
local function Wrap(name, fn)
	return function(...) Enter(name) return Done(fn(...)) end
end

if cfg.mode == "full" then
	function timer.Create(id, delay, reps, fn) return timerCreate(id, delay, reps, Wrap("timer:" .. tostring(id), fn)) end
	function hook.Add(event, id, fn)
		if not isfunction(fn) then return hookAdd(event, id, fn) end
		return hookAdd(event, id, Wrap("hook:" .. tostring(event) .. ":" .. tostring(id), fn))
	end
	for _, name in ipairs({ "TraceLine", "TraceHull" }) do
		local raw = util[name]
		util[name] = function(data)
			local t0 = SysTime()
			local out = raw(data)
			if on then
				local key = name .. " <" .. (stack[depth] and depth > 0 and stack[depth].name or "other") .. ">"
				local r = traces[key]
				if not r then r = { n = 0, t = 0 } traces[key] = r end
				r.n, r.t = r.n + 1, r.t + SysTime() - t0
			end
			return out
		end
	end
	local rawStart, current = net.Start, nil
	function net.Start(name, unreliable) current = name return rawStart(name, unreliable) end
	for _, send in ipairs({ "Send", "Broadcast", "SendPVS", "SendPAS", "SendOmit" }) do
		local raw = net[send]
		net[send] = function(...)
			if on and current then
				local r = net_[current]
				if not r then r = { n = 0, bytes = 0 } net_[current] = r end
				r.n, r.bytes = r.n + 1, r.bytes + (net.BytesWritten() or 0)
			end
			return raw(...)
		end
	end
	hookAdd("PreRegisterSENT", "TW_WarProf", function(ENT, class)
		if not string.StartWith(class, "tw_") then return end
		for _, method in ipairs({ "Think", "BehaveUpdate", "BodyUpdate", "Scan", "Shoot", "AimPose", "OnTakeDamage", "OnKilled", "HandleStuck" }) do
			if isfunction(ENT[method]) then ENT[method] = Wrap(class .. ":" .. method, ENT[method]) end
		end
	end)
end

-- War activity -----------------------------------------------------------------------------------------------------
local act = { inf_shots = 0, other_shots = 0, inf_deaths = 0, zones_taken = 0, zones_lost = 0, moved = 0 }
hookAdd("EntityFireBullets", "TW_WarProf", function(ent)
	if not on then return end
	if IsValid(ent) and ent:GetClass() == "tw_soldier" then act.inf_shots = act.inf_shots + 1 else act.other_shots = act.other_shots + 1 end
end)
hookAdd("TW_NPCKilled", "TW_WarProf", function() if on then act.inf_deaths = act.inf_deaths + 1 end end)
hookAdd("TW_RegionTaken", "TW_WarProf", function() if on then act.zones_taken = act.zones_taken + 1 end end)
hookAdd("TW_RegionLost", "TW_WarProf", function() if on then act.zones_lost = act.zones_lost + 1 end end)

local lastPos, series = {}, {}
local function Sample()
	local alive, moving, engaged, far, stuck, idle = 0, 0, 0, 0, 0, 0
	local seen = {}
	for _, s in ipairs(ents.FindByClass("tw_soldier")) do
		if s:Health() > 0 then
			alive = alive + 1
			local p = s:GetPos()
			local was = lastPos[s]
			if was then
				local d = was:Distance(p)
				if d < 1500 then act.moved = act.moved + (on and d or 0) end
				if d > 40 then moving = moving + 1 elseif s.Goal and was:DistToSqr(s.Goal) > 120 * 120 then
					stuck = stuck + 1
					if not IsValid(s.Enemy) then idle = idle + 1 end -- neither going nor shooting
				end
			end
			seen[s] = p
			if IsValid(s.Enemy) then engaged = engaged + 1 end
			if s.TW_Far then far = far + 1 end
		end
	end
	lastPos = seen
	local Inf, now = TW and TW.Infantry, TW and TW.Rules and TW.Rules.Now
	series[#series + 1] = {
		t = math.Round(CurTime()), alive = alive, moving = moving, engaged = engaged, far = far, goal_still = stuck, idle_still = idle,
		npcs = Inf and Inf.NPCCount() or 0, cap = Inf and Inf.NPCCap() or 0, rule_cap = now and now.Cap or -1,
		ceiling = TW and TW.Gov and TW.Gov.MaxNPCs() or -1, squads = Inf and #Inf.Squads or 0,
		heap_kbs = now and now.Budget and now.Budget.HeapGrowKBs or 0, worst_gap = now and now.Budget and now.Budget.WorstGapMs or 0,
		lua_mb = math.Round(collectgarbage("count") / 1024), edicts = ents.GetEdictCount(), floors = TW and TW.Ways and TW.Ways.Ready and TW.Ways.Count or 0,
	}
end

-- Window -----------------------------------------------------------------------------------------------------------
local ticks, last = {}, nil
local function Percentile(sorted, q) return sorted[math.max(1, math.ceil(#sorted * q))] or 0 end
local function Finish()
	if cfg.mode == "full" then Explain() end
	on = false
	local sorted, sum = {}, 0
	for i, ms in ipairs(ticks) do sorted[i] = ms sum = sum + ms end
	table.sort(sorted)
	local over = 0
	for _, ms in ipairs(ticks) do if ms > 30 then over = over + 1 end end
	if cfg.mode == "vprof" then
		RunConsoleCommand("vprof_generate_report")
		RunConsoleCommand("vprof_generate_report_hierarchy")
		RunConsoleCommand("vprof_off")
	end
	file.Write("tw_selftest/prof.json", util.TableToJSON({
		cfg = cfg, ticks = { n = #ticks, avg = #ticks > 0 and sum / #ticks or 0, p50 = Percentile(sorted, 0.5),
			p95 = Percentile(sorted, 0.95), p99 = Percentile(sorted, 0.99), max = sorted[#sorted] or 0, over30 = over },
		act = act, spikes = spikes, searches = searches, ways = TW and TW.Ways and TW.Ways.Stats, waits = waits, aims = aims, series = series, buckets = buckets, traces = traces, net = net_,
	}))
	print("[warprof] written")
end

local started, finished, stepped = false, false, 0
hookAdd("Tick", "TW_WarProf", function()
	depth = 0 -- an error inside a wrapped call leaves the stack open; every tick starts clean
	local now, t = SysTime(), CurTime()
	if on and last then
		local ms = (now - last) * 1000
		ticks[#ticks + 1] = ms
		if ms > 40 then
			local lua, top, topName = 0, 0, "none"
			for name, secs in pairs(tickSelf) do
				lua = lua + secs
				if secs > top then top, topName = secs, name end
			end
			spikes[#spikes + 1] = { ms = ms, lua = lua * 1000, top = topName, top_ms = top * 1000, t = math.Round(t, 1), heap_mb = math.Round(collectgarbage("count") / 1024) }
		end
	end
	for name in pairs(tickSelf) do tickSelf[name] = nil end
	last = now
	if finished then return end
	if t >= stepped then
		stepped = t + 1
		Sample()
	end
	if not started and t >= cfg.warm then
		started, on = true, true
		if cfg.mode == "vprof" then RunConsoleCommand("vprof_on") end
	elseif started and t >= cfg.warm + cfg.window then
		finished = true
		Finish()
	end
end)

-- Convars set after the Performance preset re-applies itself (sh_broad.lua, 3 s after load) and before the probe's war.
if cfg.cvars then
	hookAdd("InitPostEntity", "TW_WarProf_CVars", function()
		timer.Simple(4, function()
			for name, value in pairs(cfg.cvars) do RunConsoleCommand(name, tostring(value)) end
		end)
	end)
end

-- Full mode: the engine calls a soldier's think makes, each as its own bucket, so a slow one names itself.
if cfg.mode == "full" then
	local meta = FindMetaTable("Entity")
	for _, name in ipairs({ "FireBullets", "EmitSound", "RestartGesture", "LookupSequence", "SelectWeightedSequence", "StartActivity" }) do
		meta[name] = Wrap("engine:" .. name, meta[name])
	end
	hookAdd("InitPostEntity", "TW_WarProf_Parts", function()
		if not TW then return end
		if TW.Friendly then TW.Friendly = Wrap("TW.Friendly", TW.Friendly) end
		if TW.Truth then TW.Truth.Shot = Wrap("TW.Truth.Shot", TW.Truth.Shot) TW.Truth.Hit = Wrap("TW.Truth.Hit", TW.Truth.Hit) end
		if TW.Amb then TW.Amb.Event = Wrap("TW.Amb.Event", TW.Amb.Event) end
		local follower = FindMetaTable("PathFollower")
		if follower and follower.Compute then
			local compute = follower.Compute
			follower.Compute = function(path, bot, goal, ...)
				local t0 = SysTime()
				local arrives = compute(path, bot, goal, ...)
				if on and #searches < 6000 then
					local why = TW.Ways and (not TW.Ways.Ready and "no graph" or bot.TW_WayRest and CurTime() < bot.TW_WayRest and "resting") or "other"
					local from, to, extra = AreaAt(bot:GetPos()), AreaAt(goal), nil
					if arrives == false then
						pieceOf = pieceOf or Pieces()
						extra = { noFrom = not IsValid(from), noTo = not IsValid(to),
							apart = IsValid(from) and IsValid(to) and pieceOf[from:GetID()] ~= pieceOf[to:GetID()],
							offGoal = IsValid(to) and math.Round(to:GetClosestPointOnArea(goal):Distance(goal)) or -1,
							gx = math.floor(goal.x / 256), gy = math.floor(goal.y / 256), t = math.Round(CurTime()) }
						local at, W = bot:GetPos(), TW.Ways
						extra.offFrom = IsValid(from) and math.Round(from:GetClosestPointOnArea(at):Distance(at)) or -1
						extra.fromID, extra.toID = IsValid(from) and from:GetID() or nil, IsValid(to) and to:GetID() or nil
						extra.jump, extra.drop = bot.loco:GetMaxJumpHeight(), bot.loco:GetDeathDropHeight()
						extra.ent, extra.x, extra.y, extra.z = bot:EntIndex(), math.Round(at.x), math.Round(at.y), math.Round(at.z)
						extra.blocked = IsValid(to) and to:IsBlocked()
						local known = bot.GetLastKnownArea and bot:GetLastKnownArea()
						extra.known = IsValid(known) and known:GetID() or nil
						extra.wayFrom = W.Nearest(at) and "near" or W.Nearest(at, W.LOOSE_REACH, true) and "loose" or "none"
						extra.wayTo = W.Nearest(goal) and "near" or W.Nearest(goal, W.LOOSE_REACH, true) and "loose" or "none"
					end
					searches[#searches + 1] = { extra = extra, ms = (SysTime() - t0) * 1000, ok = arrives ~= false, dist = math.Round(bot:GetPos():Distance(goal)), why = why }
				end
				return arrives
			end
		end
		-- how far the search's aim lands from the goal it was asked for
		if TW.SearchGoal then
			local aimAt = TW.SearchGoal
			TW.SearchGoal = function(goal)
				local aim = aimAt(goal)
				if on and #aims < 20000 then
					aims[#aims + 1] = aim and { math.Round(math.sqrt((aim.x - goal.x) ^ 2 + (aim.y - goal.y) ^ 2)), math.Round(aim.z - goal.z) } or { -1, 0 }
				end
				return aim
			end
		end
		-- how long a soldier waits between asking Ways for a route and getting it
		if TW.Ways and TW.Ways.Request then
			local request = TW.Ways.Request
			TW.Ways.Request = function(from, to, callback)
				local asked = CurTime()
				return request(from, to, function(steps)
					if on and #waits < 20000 then waits[#waits + 1] = CurTime() - asked end
					return callback(steps)
				end)
			end
		end
		-- the two route finders a soldier's think can reach
		if TW.Ways and TW.Ways.Follow then TW.Ways.Follow = Wrap("TW.Ways.Follow", TW.Ways.Follow) end
		if TW.SoldierSearch then TW.SoldierSearch = Wrap("TW.SoldierSearch", TW.SoldierSearch) end
	end)
end

-- Soldiers think and animate as if a player watched every one of them.
if cfg.watch_all then hookAdd("InitPostEntity", "TW_WarProf_Watch", function() if TW then TW.WatchAll = true end end) end

if cfg.sides then
	hookAdd("InitPostEntity", "TW_WarProf", function()
		local War = TW and TW.War
		if not War then return end
		local start = War.Start
		function War.Start(ply, args)
			args = args or {}
			args.sides = cfg.sides
			return start(ply, args)
		end
	end)
end
-- Sound mode: what one gunshot sound costs the server, emitted the ways a soldier could emit it.
if cfg.mode == "sound" then
	timerCreate("TW_WarProf_Sound", cfg.warm, 1, function()
		local ent = ents.Create("prop_physics")
		ent:SetModel("models/props_junk/PopCan01a.mdl")
		ent:SetPos(Vector(0, 0, 0))
		ent:Spawn()
		local nobody = RecipientFilter()
		local out = { hooks = {}, cases = {} }
		for id in pairs(hook.GetTable().EntityEmitSound or {}) do out.hooks[#out.hooks + 1] = tostring(id) end
		local function Case(name, n, fn)
			local first, total, worst = 0, 0, 0
			for i = 1, n do
				local t0 = SysTime()
				fn()
				local ms = (SysTime() - t0) * 1000
				if i == 1 then first = ms else total = total + ms worst = math.max(worst, ms) end
			end
			out.cases[#out.cases + 1] = { name = name, first = first, avg = total / (n - 1), worst = worst }
		end
		for _, snd in ipairs({ "Weapon_SMG1.NPC_Single", "Weapon_AR2.NPC_Single", "Weapon_Pistol.NPC_Single", "Weapon_Shotgun.NPC_Single" }) do
			local def = sound.GetProperties(snd)
			local wave = def and (istable(def.sound) and def.sound[1] or def.sound) or ""
			out.cases[#out.cases + 1] = { name = "props " .. snd .. " " .. util.TableToJSON(def or {}), first = 0, avg = 0, worst = 0 }
			if TW.Emit then Case("TW.Emit " .. snd, 30, function() TW.Emit(ent, snd, 80) end) end
			Case("script " .. snd, 30, function() ent:EmitSound(snd, 80) end)
			Case("wave " .. wave, 30, function() ent:EmitSound(wave, 80) end)
			Case("sound.Play " .. wave, 30, function() sound.Play(wave, ent:GetPos(), 80) end)
			Case("no recipients " .. snd, 30, function() ent:EmitSound(snd, 80, 100, 1, CHAN_WEAPON, 0, 0, nobody) end)
		end
		file.Write("tw_selftest/prof.json", util.TableToJSON(out))
		ent:Remove()
		print("[warprof] written")
	end)
end

-- Find mode: what one Ways search costs on this map's graph, as written (positions are Vectors) and with the
-- positions copied into plain number arrays.
if cfg.mode == "find" then
	timerCreate("TW_WarProf_Find", cfg.warm, 1, function()
		local W = TW.Ways
		local Push, Pop = TW.Graph.Heap()
		local X, Y, Z = {}, {}, {}
		for n = 1, W.Count do local p = W.Pos[n] X[n], Y[n], Z[n] = p.x, p.y, p.z end
		local G, Stamp, Closed, gen = {}, {}, {}, 0
		local function Flat(a, b)
			gen = gen + 1
			local adj, cost, rise, blocked, hw, sqrt, abs = W.Adj, W.COST, W.RISE_COST, W.Blocked, W.HEURISTIC_W, math.sqrt, math.abs
			local gx, gy, gz = X[b], Y[b], Z[b]
			Stamp[a], G[a], Closed[a] = gen, 0, nil
			local size, expanded = Push(0, a, 0), 0
			while size > 0 do
				local n
				n, size = Pop(size)
				if n == b then break end
				if Closed[n] ~= gen then
					Closed[n] = gen
					expanded = expanded + 1
					if expanded > W.EXPAND_MAX then return false end
					local px, py, pz, base, links = X[n], Y[n], Z[n], G[n], adj[n]
					for i = 1, #links, 2 do
						local m, kind = links[i], links[i + 1]
						local qx, qy, qz = X[m], Y[m], Z[m]
						local dx, dy, dz = qx - px, qy - py, qz - pz
						local g = base + sqrt(dx * dx + dy * dy + dz * dz) + cost[kind] + abs(dz) * rise[kind]
						if not blocked[m] and (Stamp[m] ~= gen or g < G[m]) then
							Stamp[m], G[m], Closed[m] = gen, g, nil
							local hx, hy, hz = gx - qx, gy - qy, gz - qz
							size = Push(size, m, g + hw * sqrt(hx * hx + hy * hy + hz * hz))
						end
					end
				end
			end
			return Stamp[b] == gen
		end
		math.randomseed(1)
		local list = {}
		for i = 1, 100 do list[i] = { math.random(W.Count), math.random(W.Count) } end
		local out = { floors = W.Count }
		for name, find in pairs({ vectors = W.Find, flat = Flat }) do
			local total, found, worst = 0, 0, 0
			for _, pair in ipairs(list) do
				local t0 = SysTime()
				local r = find(pair[1], pair[2])
				local ms = (SysTime() - t0) * 1000
				total, worst = total + ms, math.max(worst, ms)
				if r then found = found + 1 end
			end
			out[name] = { avg = total / #list, worst = worst, found = found }
		end
		file.Write("tw_selftest/prof.json", util.TableToJSON(out))
		print("[warprof] written")
	end)
end

print("[warprof] loaded, mode " .. tostring(cfg.mode) .. ", TW already loaded: " .. tostring(TW ~= nil and TW.Infantry ~= nil))
