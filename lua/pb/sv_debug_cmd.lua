-- PB debug console commands: server console or superadmins only, every argument validated, rate-limited per caller.
-- Output is plain text that reads in a headless console. Commands never throw: a failure prints one line.
-- Guide: dev/docs/DEBUGGING.md (symptom -> command).

local D, Dbg = PB.DebugLog, PB.Debug
local Safe, Log, XY = Dbg.Safe, Dbg.Log, Dbg.XY
local fmt = string.format

local InfoLimit, ActionLimit = D.NewLimiter(4, 10), D.NewLimiter(1, 3)

local function Reply(ply, line)
	line = tostring(line)
	if not IsValid(ply) then print(line) return end
	for i = 1, #line, 200 do ply:PrintMessage(HUD_PRINTCONSOLE, line:sub(i, i + 199)) end
end

local Help = {}

--- Fn(Ply, Args, ArgStr); an action returns true when it did something (that is logged as an "action" event).
local function Command(name, usage, fn, action)
	Help[#Help + 1] = name .. " " .. usage
	concommand.Add(name, function(ply, _, args, argStr)
		if IsValid(ply) then
			if not PB.Allowed(ply, "debug") then Reply(ply, "[PB-debug] superadmin only") return end
			if not (action and ActionLimit or InfoLimit):Allow(ply:SteamID(), SysTime()) then Reply(ply, "[PB-debug] slow down (rate limit)") return end
		end
		local ok, err = pcall(fn, ply, args or {}, tostring(argStr or ""):sub(1, 240))
		local done = ok and err == true
		if not ok then Reply(ply, "[PB-debug] " .. name .. " failed: " .. tostring(err)) end
		if action and done then Log("action", nil, nil, name .. " " .. tostring(argStr or "") .. " by " .. (IsValid(ply) and ply:Nick() or "console")) end
	end, nil, "PB debug: " .. name .. " " .. usage)
end

-- Lookups ------------------------------------------------------------------------------------------------------------

local function AimPos(ply)
	if not IsValid(ply) then return nil end
	return ply:GetEyeTrace().HitPos
end

--- Unit by id, or by what the caller looks at ("look": the entity's unit, else the nearest unit to the aim point).
local function FindUnit(ply, arg)
	local want, err = D.ParseUnitArg(arg)
	if not want then return nil, err end
	local items = PB.Units and PB.Units.List or {}
	if want ~= "look" then
		for _, u in ipairs(items) do if u.Id == want then return u end end
		return nil, "no live unit " .. want .. " (pb_debug_units lists them)"
	end
	if not IsValid(ply) then return nil, "'look' needs a player; give a unit id" end
	local tr = ply:GetEyeTrace()
	if IsValid(tr.Entity) and tr.Entity.PB_Unit then return tr.Entity.PB_Unit end
	local best, bestD = nil, 800 * 800
	for _, u in ipairs(items) do
		if u.Pos then
			local d2 = u.Pos:DistToSqr(tr.HitPos)
			if d2 < bestD then best, bestD = u, d2 end
		end
	end
	return best, best == nil and "no PB unit under or near your crosshair" or nil
end

local function FindBase(arg)
	local bases = Safe(PB.ActiveBases) or {}
	arg = tostring(arg or ""):lower()
	local idx = tonumber(arg)
	if idx and bases[idx] then return bases[idx] end
	for _, b in ipairs(bases) do
		local n = Dbg.BaseName(b)
		if n and n:lower():find(arg, 1, true) and arg ~= "" then return b end
	end
	return nil, "no base matches '" .. arg .. "' (pb_debug_base lists them)"
end

local function UnitCtx(u)
	local g = u.Gun1
	return { Speed = u.Vel and u.Vel:Length() * 0.09144 or 0, NavQueue = PB.Nav and PB.Nav.Queue and #PB.Nav.Queue or 0,
		HasGun = IsValid(g), NoAmmo = u.OutOfAmmo and Safe(u.OutOfAmmo, u) or false, SafeZone = PB.CV.SafeZone:GetBool() }
end

local function Why(u)
	local now, ctx = CurTime(), UnitCtx(u)
	return "Not moving? " .. D.WhyNotMoving(u, now, ctx), "Not shooting? " .. D.WhyNotShooting(u, now, ctx)
end

local function PrintEvents(ply, f, header)
	local rows = Dbg.Ring:Query(f, CurTime())
	Reply(ply, header .. fmt(" (%d shown; recorder %s, %d recorded)", #rows, Dbg.On and "on" or "OFF", Dbg.Ring.Seq))
	for _, s in ipairs(rows) do Reply(ply, "  " .. D.FormatEvent(s, Dbg.T0)) end
end

-- Status and inspection ------------------------------------------------------------------------------------------------

Command("pb_debug_status", "", function(ply)
	local s, st = PB.Sched.Stats, Dbg.Stats
	Reply(ply, fmt("[PB-debug] recorder %s (pb_debug_record), %d events (ring %d), %d dumps (last %s), %d invariant findings, recorder %.3f ms/poll",
		Dbg.On and "ON" or "off", Dbg.Ring.Seq, Dbg.Ring.Size, st.Dumps, tostring(st.LastDump or "none"), st.Findings, st.CostMs))
	Reply(ply, fmt("  scheduler avg %.3f ms, p99 %.3f, peak %.2f, budget %.2f | units %d | bases %d | nav %s %s (%d nodes) | timescale %.2f",
		s.AvgMs, PB.Sched.Percentile(0.99), s.PeakMs, PB.CV.BudgetMs:GetFloat(), PB.Units and #PB.Units.List or 0, #(Safe(PB.ActiveBases) or {}),
		tostring(PB.Nav and PB.Nav.Source), PB.Nav and PB.Nav.Ready and "ready" or "NOT ready", PB.Nav and PB.Nav.Count or 0, game.GetTimeScale()))
	Reply(ply, "  commands: " .. table.concat(Help, " | "))
end)

Command("pb_debug_units", "", function(ply)
	for _, u in ipairs(PB.Units and PB.Units.List or {}) do
		Reply(ply, fmt("  u%-4d %-10s %-9s hp %3.0f%% order %-18s %s", u.Id, tostring(Dbg.BaseName(u.Base)):sub(1, 10), tostring(u.Role),
			(u.Health or 0) * 100, u.Order and tostring(u.Order.Type) or "none", D.WhyNotMoving(u, CurTime(), UnitCtx(u))))
	end
end)

Command("pb_debug_unit", "<id|look>", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	local now, o, t = CurTime(), u.Order, u.Target
	Reply(ply, fmt("[PB-debug] unit %d  %s  %s '%s'  hp %.0f%%  alive %.0f s  kills %d  errors %d", u.Id, tostring(Dbg.BaseName(u.Base)), tostring(u.Role),
		tostring(u.Entry and u.Entry.Name), (u.Health or 0) * 100, now - (u.Spawned or now), u.Kills or 0, u.Errors or 0))
	Reply(ply, fmt("  pos %s  speed %.0f km/h  order %s%s  path %s/%s%s", u.Pos and table.concat(XY(u.Pos), " ") or "?", UnitCtx(u).Speed,
		o and tostring(o.Type) or "none", o and o.Pos and u.Pos and fmt(" (%.0f u)", o.Pos:Distance(u.Pos)) or "",
		tostring(u.PathIdx), u.Path and #u.Path or "-", u.PathPending and " (pending)" or ""))
	Reply(ply, fmt("  target %s visible %s aim %s | stuck %d (%.1f s) | gun faults %d | in safe zone %s | last hit %s",
		t and (t.Unit and ("unit " .. t.Unit.Id) or IsValid(t.Ply) and t.Ply:Nick() or IsValid(t.Npc) and t.Npc:GetClass() or t.Con and "contraption" or "?") or "none",
		tostring(t and t.Visible), tostring(u.AimValid), u.StuckCount or 0, u.StuckTime or 0, u.GunFaults or 0, tostring(u.InSafe),
		u.LastDmg and fmt("%s %.0f s ago", tostring(u.LastDmg.Class), now - (u.LastDmg.At or now)) or "never"))
	local a, b = Why(u)
	Reply(ply, "  " .. a)
	Reply(ply, "  " .. b)
	PrintEvents(ply, { Unit = u.Id, Last = 10 }, "  recent events")
end)

Command("pb_debug_why", "<id|look>", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	local a, b = Why(u)
	Reply(ply, fmt("[PB-debug] unit %d (%s %s): %s %s", u.Id, tostring(Dbg.BaseName(u.Base)), tostring(u.Role), a, b))
	PrintEvents(ply, { Unit = u.Id, Last = 5 }, "  last events")
end)

Command("pb_debug_base", "[name|index]", function(ply, args)
	local only, err = nil, nil
	if args[1] then only, err = FindBase(args[1]) end
	if args[1] and not only then Reply(ply, "[PB-debug] " .. err) return end
	for i, b in ipairs(Safe(PB.ActiveBases) or {}) do
		if not only or only == b then
			local s = b.PBState or {}
			local st = s.Stats or {}
			local mine = PB.Units and PB.Units.ForBase(b) or {}
			Reply(ply, fmt("[PB-debug] base %d '%s' %s | money %.0f | diff %s | units %d + %d pending (max %s) | zones %s | spawned %s lost %s kills %s",
				i, tostring(Dbg.BaseName(b)), Safe(b.GetBaseActive, b) and "ACTIVE" or "PAUSED", Safe(b.GetPoints, b) or 0, tostring(Safe(b.GetDifficulty, b)),
				#mine, s.Pending or 0, tostring(Safe(b.GetMaxUnits, b)), tostring(Safe(b.GetZonesHeld, b)), tostring(st.Spawned), tostring(st.Lost), tostring(st.Kills)))
			local squads = PB.Infantry and PB.Infantry.ForBase and Safe(PB.Infantry.ForBase, b) or {}
			local p = Safe(b.GetPos, b)
			Reply(ply, fmt("  at %s", p and fmt("%d,%d,%d", p.x, p.y, p.z) or "?"))
			Reply(ply, fmt("  squads %d | queued pastes %d | last spawn error: %s%s", #squads, PB.Vehicles and Safe(PB.Vehicles.QueuedFor, b) or 0,
				tostring(s.LastError or "none"), (s.BackoffUntil or 0) > CurTime() and fmt(" (backing off %.0f s)", s.BackoffUntil - CurTime()) or ""))
			PrintEvents(ply, { Kinds = { plan = true, purchase = true, capture = true, lost = true, spawn = true }, Base = tostring(Dbg.BaseName(b)):lower(), Last = 6 }, "  recent plan/purchase/zone events")
		end
	end
end)

Command("pb_debug_adapt", "[context words]", function(ply, _, argStr)
	local buy = PB.Commander and PB.Commander.Buy
	if not (buy and buy.Stats) then Reply(ply, "[PB-debug] no adaptive purchase selector loaded") return end
	local lib = PB.Vehicles and PB.Vehicles.Library or {}
	local want = argStr:lower()
	for ctx, c in pairs(buy.Stats) do
		if want == "" or tostring(ctx):lower():find(want, 1, true) then
			local rows = {}
			for key, e in pairs(c) do rows[#rows + 1] = { Key = key, E = e, Est = Safe(buy.Estimate, buy, ctx, key, 0.5) or 0 } end
			table.sort(rows, function(a, b) return a.Est > b.Est end)
			Reply(ply, fmt("[PB-debug] adapt '%s' (%d options seen)", tostring(ctx), #rows))
			for _, r in ipairs(rows) do
				local l = lib[r.Key]
				Reply(ply, fmt("  %-28s est %.2f  wins %.2f  losses %.2f", tostring(l and l.Name or r.Key):sub(1, 28), r.Est, r.E.Win or 0, r.E.Lose or 0))
			end
		end
	end
	PrintEvents(ply, { Kinds = { purchase = true }, Last = 8 }, "  recent purchases")
end)

Command("pb_debug_nav", "", function(ply)
	local nav = PB.Nav or {}
	local comps = {}
	local nComp = 0
	for _, c in pairs(nav.Comp or {}) do if not comps[c] then comps[c] = true nComp = nComp + 1 end end
	local cache = 0
	for _ in pairs(nav.PathCache or {}) do cache = cache + 1 end
	Reply(ply, fmt("[PB-debug] nav %s, %s, %d nodes, %d components, queue %d, path cache %d, build job %s", tostring(nav.Source),
		nav.Ready and "ready" or "NOT ready", nav.Count or 0, nComp, nav.Queue and #nav.Queue or 0, cache, tostring(PB.Sched.JobRunning("nav_build"))))
	local p = AimPos(ply)
	if p and nav.Ready and nav.Nearest then
		local n, d2 = nav.Nearest(p)
		if n then
			local adj = nav.Adj[n] or {}
			Reply(ply, fmt("  nearest node to your aim: %d (%.0f u away), component %s, %d links", n, math.sqrt(d2 or 0), tostring(nav.Comp[n]), #adj))
		end
	end
	PrintEvents(ply, { Kinds = { path = true, stall = true }, Last = 8 }, "  recent path/stall events")
end)

-- Garbage per PB task (on demand): every scheduler task, the unit pump and the paste step are wrapped for N seconds
-- with a heap count before and after each call, then restored. Bytes counted include what a call frees by GC steps it
-- triggers only when the heap shrinks; those negative calls are left out, so the totals are what PB allocated.
Command("pb_debug_alloc", "[seconds]", function(ply, args)
	local secs = math.Clamp(tonumber(args[1]) or 20, 2, 120)
	local sched, acc, restore = PB.Sched, {}, {}
	local function Wrap(name, get, set)
		local orig = get()
		if type(orig) ~= "function" then return end
		local a = { N = 0, KB = 0 }
		acc[name] = a
		set(function(...)
			local k0 = collectgarbage("count")
			local r1, r2, r3 = orig(...) -- results passed on: wrapped methods (AIO, Slow) return values their callers use
			local d = collectgarbage("count") - k0
			a.N = a.N + 1
			if d > 0 then a.KB = a.KB + d end
			return r1, r2, r3
		end)
		restore[#restore + 1] = function() set(orig) end
	end
	for name, task in pairs(sched.Tasks) do Wrap("task " .. name, function() return task.Fn end, function(f) task.Fn = f end) end
	Wrap("unit pump", function() return sched.UnitPump end, function(f) sched.UnitPump = f end)
	-- Vehicle methods (inclusive; shown alongside the pump that calls them).
	local meta = PB.Units and PB.Units.Meta
	if meta then
		for _, m in ipairs({ "Fast", "Slow", "DriveStep", "Drive", "Sense", "UpdateFire", "ComputeAim", "ReadPose", "Classify", "AIO" }) do
			Wrap("unit:" .. m, function() return meta[m] end, function(f) meta[m] = f end)
		end
	end
	Reply(ply, fmt("[PB-debug] counting PB garbage for %d s", secs))
	timer.Simple(secs, function()
		for _, r in ipairs(restore) do r() end
		local l = {}
		for name, a in pairs(acc) do if a.KB > 0 then l[#l + 1] = { name, a.KB / secs, a.N } end end
		table.sort(l, function(x, y) return x[2] > y[2] end)
		local total = 0
		for _, x in ipairs(l) do total = total + x[2] end
		Reply(ply, fmt("[PB-debug] PB garbage %.0f KB/s over %d s:", total, secs))
		for i = 1, math.min(12, #l) do Reply(ply, fmt("  %-28s %8.1f KB/s  (%d calls, %.2f KB/call)", l[i][1], l[i][2], l[i][3], l[i][2] * secs / math.max(l[i][3], 1))) end
	end)
end)

-- Each general's main effort and its picture of the enemy: why an army attacks or waits (the live soak's stalemate).
--- What PB knows about water: at a point (x y z), or for every non-amphibious vehicle that is wet now (its route and the
--- next waypoints, each marked wet or dry by Units.Wet), to tell a wet route from a drift off a dry one.
Command("pb_debug_water", "[x y z]", function(ply, args)
	local units, nav = PB.Units, PB.Nav
	local function Node(p)
		local n, d2 = nav.Nearest(p)
		return n and fmt("node %d %s %.0f u away", n, nav.Water and nav.Water[n] and "WET" or "dry", math.sqrt(d2 or 0)) or "no node"
	end
	if args[3] then
		local p = Vector(tonumber(args[1]) or 0, tonumber(args[2]) or 0, tonumber(args[3]) or 0)
		Reply(ply, fmt("[PB-debug] water at %d,%d,%d: wet %s, ground %s, %s, map has water nodes: %s", p.x, p.y, p.z,
			tostring(units.Wet(p.x, p.y, p.z)), tostring(units.GroundAt(p.x, p.y, p.z)), Node(p), tostring(nav.HasWater)))
		return
	end
	local n = 0
	for _, u in ipairs(units.List or {}) do
		local w = IsValid(u.Baseplate) and u.Baseplate:WaterLevel() or 0
		if not u.Amphibious and w > 0 then
			n = n + 1
			local p, ws = u.Path, {}
			for i = u.PathIdx or 1, math.min(#(p or {}), (u.PathIdx or 1) + 3) do
				ws[#ws + 1] = fmt("%d,%d,%d %s", p[i].x, p[i].y, p[i].z, units.Wet(p[i].x, p[i].y, p[i].z) and "WET" or "dry")
			end
			Reply(ply, fmt("  u%d %s water %d at %d,%d,%d order %s why %s route %s pathwhy %s fallback %s; %s; next: %s", u.Id, tostring(u.Entry.Name), w,
				u.Pos.x, u.Pos.y, u.Pos.z, u.Order and tostring(u.Order.Type) or "none", tostring(u.Why), tostring(u.RouteKey), tostring(u.PathWhy),
				tostring(u.PathFallback or false), Node(u.Pos), #ws > 0 and table.concat(ws, " | ") or "no path"))
		end
	end
	Reply(ply, fmt("[PB-debug] %d non-amphibious vehicles in water (water escapes so far: %d)", n, units.WaterEscapes or 0))
end)

--- PB's retained memory, estimated by one walk of everything reachable from the PB table (tables and strings; not
--- functions, upvalues, userdata or metatables): the 15 largest second-level subtables, and keys that are dead entities
--- (a table keyed by removed entities is the usual leak). Bounded at 3 million nodes; a debug command, not for per-tick use.
function Dbg.MemWalk(root, limit)
	local seen, sizes, dead, nodes, deadBy = {}, {}, 0, 0, {}
	local function Walk(t)
		local stack, top, bytes = { t }, 1, 0
		while top > 0 and nodes < limit do
			local x = stack[top]
			stack[top] = nil
			top = top - 1
			bytes = bytes + 40
			for k, v in pairs(x) do
				if nodes >= limit then break end
				nodes = nodes + 1
				bytes = bytes + 32
				if type(k) == "string" and not seen[k] then seen[k] = true bytes = bytes + 24 + #k end
				if type(v) == "string" and not seen[v] then seen[v] = true bytes = bytes + 24 + #v end
				if type(k) == "Entity" and not IsValid(k) then dead = dead + 1 end
				if type(k) == "table" and not seen[k] then seen[k] = true top = top + 1 stack[top] = k end
				if type(v) == "table" and not seen[v] then seen[v] = true top = top + 1 stack[top] = v end
			end
		end
		return bytes
	end
	seen[root] = true
	for k1, v1 in pairs(root) do
		local d0 = dead
		if type(v1) == "table" and not seen[v1] then
			seen[v1] = true
			for k2, v2 in pairs(v1) do
				if type(v2) == "table" and not seen[v2] then
					seen[v2] = true
					local d2 = dead
					sizes[#sizes + 1] = { tostring(k1) .. "." .. tostring(k2), Walk(v2) }
					if dead > d2 then deadBy[tostring(k1) .. "." .. tostring(k2)] = dead - d2 end
				end
			end
			sizes[#sizes + 1] = { tostring(k1), Walk(v1) }
		end
		if dead > d0 then deadBy[tostring(k1)] = dead - d0 end
	end
	table.sort(sizes, function(a, b) return a[2] > b[2] end)
	local total = 0
	for _, s in ipairs(sizes) do total = total + s[2] end
	return sizes, total, dead, nodes, deadBy
end

Command("pb_debug_mem", "", function(ply)
	local t0 = SysTime()
	local sizes, total, dead, nodes, deadBy = Dbg.MemWalk(PB, 3000000)
	Reply(ply, fmt("[PB-debug] PB holds about %.0f KB (%d nodes walked in %.0f ms, %d dead-entity keys); Lua heap %.0f KB",
		total / 1024, nodes, (SysTime() - t0) * 1000, dead, collectgarbage("count")))
	for i = 1, math.min(15, #sizes) do Reply(ply, fmt("  %-40s %8.0f KB", sizes[i][1], sizes[i][2] / 1024)) end
	for k, n in pairs(deadBy) do Reply(ply, fmt("  dead-entity keys under PB.%s: %d", k, n)) end
	Reply(ply, "  (a table reachable along several paths is counted once, under the first path walked)")
end)

Command("pb_debug_general", "", function(ply)
	local now = CurTime()
	for _, b in ipairs(PB.ActiveBases()) do
		local s = b.PBState
		local g = s and s.General
		if g then
			local m = g.Main or {}
			local n = 0
			for _ in pairs(m.Members or {}) do n = n + 1 end
			local st = g.Stats or {}
			Reply(ply, fmt("[PB-debug] general %s: main %s on %s for %.0f s, %d members (cost %.0f); assaults %d (forced %d), fallbacks %d, evades %d",
				b:GetFactionName(), tostring(m.State), tostring(m.Target), now - (m.Since or now), n, m.Cost or 0, st.Assaults or 0,
				st.Forced or 0, st.Fallbacks or 0, st.Evades or 0))
			local i = PB.Intel and PB.Intel.For and PB.Intel.For(b)
			if i then
				local t = i:Threats(now)
				table.sort(t, function(a, z) return a.Cost > z.Cost end)
				local sum = 0
				for _, x in ipairs(t) do sum = sum + x.Cost end
				Reply(ply, fmt("  remembered enemy: %d contacts, %.0f cost in all", #t, sum))
				for j = 1, math.min(8, #t) do
					local x = t[j]
					Reply(ply, fmt("    %s %s cost %.0f, seen %.0f s ago%s", tostring(x.Key), tostring(x.Cls), x.Cost, x.Age, x.Player and " (player)" or ""))
				end
			end
		end
	end
end)

Command("pb_debug_perf", "", function(ply)
	local p = Dbg.Perf()
	Reply(ply, fmt("[PB-debug] PB avg %.3f ms, p50 %.3f, p99 %.3f, peak %.2f, budget %.2f, %d ticks, Lua %d KB, recorder %.3f ms/poll, invariants %.2f ms/check",
		p.avg_ms, p.p50, p.p99, p.peak_ms, p.budget_ms, p.ticks, p.lua_kb, p.recorder_ms or 0, p.invariant_ms or 0))
	Reply(ply, "  tasks: " .. table.concat(p.tasks, " ") .. " | jobs: " .. (#p.jobs > 0 and table.concat(p.jobs, " ") or "none"))
	if p.paste then Reply(ply, fmt("  pastes %d, last %.0f ms, max %.0f ms", p.paste.Count or 0, p.paste.LastMs or 0, p.paste.MaxMs or 0)) end
	-- The incremental paste (sv_paste.lua): its worst sliced and final ticks, the last final tick's split, and the single
	-- parts that took over 20 ms by themselves (a part cannot be split across ticks).
	local pa = PB.Paste
	if pa and pa.Stats then
		local st, l = pa.Stats, pa.Last or {}
		Reply(ply, fmt("  incremental paste: %d done, worst tick %.0f ms, worst final tick %.0f ms; last: worst part %s %.0f ms",
			st.Count or 0, st.MaxMs or 0, st.FinalMaxMs or 0, tostring(l.WorstEntClass), l.WorstEntMs or 0))
		local s = l.Split
		if s then
			local by = {}
			for k, v in pairs(s.PostBy or {}) do if v >= 1 then by[#by + 1] = fmt("post %s %.0f", k, v) end end
			for k, v in pairs(s.FinishBy or {}) do if v >= 1 then by[#by + 1] = fmt("finish %s %.0f", tostring(k), v) end end
			Reply(ply, fmt("  last final tick: chips %.0f, post %.0f, finish %.0f ms%s", s.Chips or 0, s.Post or 0, s.Finish or 0,
				#by > 0 and (" [" .. table.concat(by, ", ") .. "]") or ""))
		end
		local g = pa.Gc
		if g and g.Parts > 0 then
			Reply(ply, fmt("  paste garbage over %d parts (KB per part): copy %.1f, place %.1f, capture hook %.1f, factory %.1f, modifiers %.1f",
				g.Parts, g.Copy / g.Parts, g.Place / g.Parts, g.Hook / g.Parts, g.Create / g.Parts, g.Finish / g.Parts))
		end
		for _, sp in ipairs(pa.Spikes or {}) do
			Reply(ply, fmt("  slow part: %s %.0f ms (create %.0f, gc %d KB) %s", sp.Class, sp.Ms, sp.CreateMs or 0, sp.GcKb or 0, sp.Model or ""))
		end
	end
	local w = PB.Units and PB.Units.Worst
	if w then
		Reply(ply, fmt("  worst single vehicle steps this map: slow %.1f ms (%s), fast %.1f (%s), aim %.1f (%s), fire %.1f (%s), drive %.1f (%s)",
			w.Slow or 0, tostring(w.SlowWho), w.Fast or 0, tostring(w.FastWho), w.Aim or 0, tostring(w.AimWho), w.Fire or 0, tostring(w.FireWho),
			w.Drive or 0, tostring(w.DriveWho)))
	end
	for _, s in ipairs(p.slow or {}) do
		local sp = {}
		for k, v in pairs(s.Spans or {}) do if v >= 1 then sp[#sp + 1] = fmt("%s %.0f", k, v) end end
		table.sort(sp)
		-- (the worst single vehicle steps follow the list)
		-- A tick whose heap dropped ran a garbage-collector step (the whole server's Lua, paid by whoever allocated).
		local gc = (s.GcFreedKb or 0) > 1024 and fmt(" (GC freed %.0f MB)", s.GcFreedKb / 1024) or ""
		Reply(ply, fmt("  slow tick t=%.0f: %.0f ms = task %s %.0f, units %.0f, job %s %.0f%s%s", (s.At or 0) - (Dbg.T0 or 0), s.Ms or 0, tostring(s.Task), s.TaskMs or 0,
			s.UnitsMs or 0, tostring(s.Job), s.JobMs or 0, #sp > 0 and (" [" .. table.concat(sp, ", ") .. "]") or "", gc))
	end
end)

Command("pb_debug_events", "[kind=a,b unit=N base=name since=S last=N words]", function(ply, _, argStr)
	local f, err = D.ParseFilter(argStr)
	if not f then Reply(ply, "[PB-debug] " .. err) return end
	PrintEvents(ply, f, "[PB-debug] events")
end)

Command("pb_debug_dump", "[unit id]", function(ply, args)
	local id = args[1] and D.ParseNumber(args[1], 1, 1e7)
	if args[1] and not id then Reply(ply, "[PB-debug] unit id must be a number") return end
	Reply(ply, "[PB-debug] dump written: " .. Dbg.Dump(id and "unit" or "manual", id, true))
end)

-- Actions -----------------------------------------------------------------------------------------------------------------

Command("pb_debug_kill", "<id|look>", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	u.LastDmg = { Class = "pb_debug_kill", Type = 0, Amount = 0, At = CurTime() }
	u:Die()
	Reply(ply, "[PB-debug] killed unit " .. u.Id)
	return true
end, true)

Command("pb_debug_recycle", "<id|look>", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	u:Recycle()
	Reply(ply, "[PB-debug] recycled unit " .. u.Id)
	return true
end, true)

Command("pb_debug_teleport", "<id|look> [x y z]", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	local to
	if args[4] then
		local x, y, z = D.ParseNumber(args[2], -65536, 65536), D.ParseNumber(args[3], -65536, 65536), D.ParseNumber(args[4], -65536, 65536)
		if not (x and y and z) then Reply(ply, "[PB-debug] x y z must be numbers within the map") return end
		to = Vector(x, y, z)
	else
		to = AimPos(ply)
		if not to then Reply(ply, "[PB-debug] from the console give x y z") return end
	end
	if not IsValid(u.Baseplate) then Reply(ply, "[PB-debug] unit has no baseplate") return end
	local delta = to + Vector(0, 0, 60) - u.Baseplate:GetPos()
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			e:SetPos(e:GetPos() + delta)
			local phys = e:GetPhysicsObject()
			if IsValid(phys) then phys:SetVelocityInstantaneous(vector_origin) phys:Wake() end
		end
	end
	u.ProgPos, u.ProgT = nil, nil
	Safe(u.Repath, u)
	Reply(ply, "[PB-debug] moved unit " .. u.Id .. " to " .. table.concat(XY(to), " "))
	return true
end, true)

Command("pb_debug_order", "<id|look> <capture|defend|attack|retreat|hold> [zone name|here]", function(ply, args)
	local u, err = FindUnit(ply, args[1])
	if not u then Reply(ply, "[PB-debug] " .. err) return end
	local kind = tostring(args[2] or ""):lower()
	if not D.OrderTypes[kind] then Reply(ply, "[PB-debug] order type must be capture, defend, attack, retreat or hold") return end
	local where, zone = tostring(args[3] or ""):lower(), nil
	local pos = (kind == "retreat" or kind == "hold") and (kind == "retreat" and IsValid(u.Base) and u.Base:GetPos() or u.Pos) or nil
	if where == "here" then pos = AimPos(ply) end
	if where ~= "" and where ~= "here" then
		for _, z in ipairs(Safe(PB.Zones.All) or {}) do
			if tostring(Safe(z.GetZoneName, z)):lower() == where then zone, pos = z, z:GetPos() end
		end
		if not zone then Reply(ply, "[PB-debug] no zone named '" .. where .. "'") return end
	end
	if not pos then Reply(ply, "[PB-debug] give a zone name or 'here' for " .. kind) return end
	u:SetOrder({ Type = kind, Zone = zone, Pos = pos })
	Reply(ply, fmt("[PB-debug] unit %d ordered to %s %s (the commander may reassign it at its next plan)", u.Id, kind, zone and where or table.concat(XY(pos), " ")))
	return true
end, true)

Command("pb_debug_pause", "<base> [0|1]", function(ply, args)
	local b, err = FindBase(args[1])
	if not b then Reply(ply, "[PB-debug] " .. err) return end
	local active = not Safe(b.GetBaseActive, b)
	if args[2] then active = args[2] == "0" end
	b:SetBaseActive(active)
	Reply(ply, fmt("[PB-debug] base '%s' is now %s (production and planning; live units keep their last orders)", tostring(Dbg.BaseName(b)), active and "ACTIVE" or "PAUSED"))
	return true
end, true)

Command("pb_debug_spawn", "<base> <library id|name words>", function(ply, args)
	local b, err = FindBase(args[1])
	if not b then Reply(ply, "[PB-debug] " .. err) return end
	local want = tostring(table.concat(args, " ", 2)):lower()
	local pick
	for id, e in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if want ~= "" and (tostring(id):lower() == want or tostring(e.Name or ""):lower():find(want, 1, true)) then pick = e break end
	end
	if not pick then Reply(ply, "[PB-debug] no library entry matches '" .. want .. "'") return end
	if #PB.Vehicles.Queue >= 8 then Reply(ply, "[PB-debug] paste queue is full (8); wait") return end
	local s = b.PBState
	PB.Vehicles.Enqueue({ Base = b, Entry = pick, Yaw = b:GetAngles().y,
		OnSpawned = function(items, controllers)
			if s and s.Stats then s.Stats.Spawned = (s.Stats.Spawned or 0) + 1 end
			PB.Units.Create(b, pick, items, controllers)
		end,
		OnFail = function(e) Log("spawn", nil, b, "debug spawn of " .. tostring(pick.Name) .. " failed: " .. tostring(e)) MsgN("[PB-debug] spawn failed: " .. tostring(e)) end })
	Reply(ply, fmt("[PB-debug] queued '%s' for base '%s' (pastes respect pb_spawn_interval; free of charge)", tostring(pick.Name), tostring(Dbg.BaseName(b))))
	return true
end, true)

-- Mobility course ---------------------------------------------------------------------------------------------------
-- A repeatable drive test: N copies of one dupe from a paused base to one zone, each scored (arrival time, stalls, water
-- escapes, recycled or killed), summarised and written to data/pb_live/course.json. Same dupe, base and goal every run,
-- so two runs differ by the code (and the learned route and choke memory, which the report lists), not by the vehicle
-- mix a war buys. The base is paused for the run (no purchases or reassignments) and restored after.
local COURSE_TIMEOUT = 600
hook.Add("PB_UnitRecycled", "PB_DebugCourse", function(u) u.CourseRecycled = true end)
-- The course order is given when the vehicle is ready (activated, drive self-test started), as the commander does: an
-- order set at creation was lost, and a paused base never re-orders (live: test tanks waited for a route forever).
hook.Add("PB_UnitReady", "PB_DebugCourse", function(u)
	local c = Dbg.Course
	if not c then return end
	for _, r in ipairs(c.Runs) do
		if r.U == u and not r.Ordered then
			r.Ordered, r.T0 = true, CurTime()
			u:SetOrder({ Type = "capture", Zone = c.Zone, Pos = c.Zone:GetPos() })
		end
	end
end)

--- One scoring pass over a course (also the test seam): marks each entry arrived, recycled, killed or timed out; true
--- once every queued vehicle is accounted for.
function Dbg.CourseStep(c, now)
	local open = c.N - c.Failed - #c.Runs
	for _, r in ipairs(c.Runs) do
		local u = r.U
		if not r.Result then
			r.Stalls, r.Water = u.StuckTotal or 0, u.WaterEsc or 0
			if u.Alive and u.Arrived and r.Ordered then r.Result, r.T = "arrived", now - r.T0
			elseif not u.Alive then r.Result, r.T = u.CourseRecycled and "recycled" or "killed", now - r.T0
			elseif now - r.T0 > COURSE_TIMEOUT then r.Result, r.T = "timeout", now - r.T0 end
		end
		if not r.Result then open = open + 1 end
	end
	return open <= 0 or now - c.Start > COURSE_TIMEOUT + 300
end

--- The summary of a finished (or stopped) course, as one table.
function Dbg.CourseSummary(c)
	local out = { Dupe = c.Name, Base = c.BaseName, Zone = c.ZoneName, N = c.N, Failed = c.Failed, Arrived = 0, Stalls = 0, Water = 0,
		Recycled = 0, Killed = 0, Timeout = 0, Times = {}, Learned = c.Learned }
	for _, r in ipairs(c.Runs) do
		out.Stalls, out.Water = out.Stalls + (r.Stalls or 0), out.Water + (r.Water or 0)
		if r.Result == "arrived" then out.Arrived = out.Arrived + 1 out.Times[#out.Times + 1] = math.floor(r.T)
		elseif r.Result == "recycled" then out.Recycled = out.Recycled + 1
		elseif r.Result == "killed" then out.Killed = out.Killed + 1
		else out.Timeout = out.Timeout + 1 end
	end
	table.sort(out.Times)
	out.MedianS = out.Times[math.max(1, math.ceil(#out.Times / 2))]
	return out
end

local function CourseEnd(c, why)
	local s = Dbg.CourseSummary(c)
	s.Ended = why
	if IsValid(c.Base) then c.Base:SetBaseActive(c.WasActive) end
	Dbg.Course = nil
	file.CreateDir("pb_live")
	file.Write("pb_live/course.json", util.TableToJSON(s, true))
	MsgN(fmt("[PB-course] %s x%d to %s (%s): arrived %d (median %s s), stalls %d, water escapes %d, recycled %d, killed %d, timeout %d, spawn failed %d",
		s.Dupe, s.N, s.Zone, why, s.Arrived, tostring(s.MedianS or "-"), s.Stalls, s.Water, s.Recycled, s.Killed, s.Timeout, s.Failed))
end

PB.Sched.Every("debug_course", 1, function(now)
	local c = Dbg.Course
	if c and Dbg.CourseStep(c, now) then CourseEnd(c, "done") end
end)

Command("pb_debug_course", "<base> <zone> <count 1-8> <library id|name words>", function(ply, args)
	if Dbg.Course then Reply(ply, "[PB-debug] a course is running; pb_debug_course_stop ends it") return end
	local b, err = FindBase(args[1])
	if not b then Reply(ply, "[PB-debug] " .. err) return end
	local zone
	for _, z in ipairs(Safe(PB.Zones.All) or {}) do
		if tostring(Safe(z.GetZoneName, z)):lower() == tostring(args[2] or ""):lower() then zone = z end
	end
	if not zone then Reply(ply, "[PB-debug] no zone named '" .. tostring(args[2]) .. "'") return end
	local n = D.ParseNumber(args[3], 1, 8)
	if not n then Reply(ply, "[PB-debug] count must be 1-8") return end
	n = math.floor(n)
	local want = tostring(table.concat(args, " ", 4)):lower()
	local pick
	for id, e in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if want ~= "" and (tostring(id):lower() == want or tostring(e.Name or ""):lower():find(want, 1, true)) then pick = e break end
	end
	if not pick then Reply(ply, "[PB-debug] no library entry matches '" .. want .. "'") return end
	if #PB.Vehicles.Queue + n > 8 then Reply(ply, "[PB-debug] paste queue too full for " .. n .. "; wait") return end
	local learned = 0
	for _ in pairs(PB.Units.Route and PB.Units.Route.Stats or {}) do learned = learned + 1 end
	local c = { Base = b, BaseName = tostring(Dbg.BaseName(b)), WasActive = Safe(b.GetBaseActive, b), ZoneName = tostring(args[2]), Name = tostring(pick.Name), Zone = zone,
		N = n, Failed = 0, Runs = {}, Start = CurTime(), Learned = { RouteContexts = learned } }
	Dbg.Course = c
	b:SetBaseActive(false)
	for _ = 1, n do
		PB.Vehicles.Enqueue({ Base = b, Entry = pick, Yaw = b:GetAngles().y,
			OnSpawned = function(items, controllers)
				local u = PB.Units.Create(b, pick, items, controllers)
				if u and Dbg.Course == c then c.Runs[#c.Runs + 1] = { U = u, T0 = CurTime() } end -- ordered when ready
			end,
			OnFail = function() if Dbg.Course == c then c.Failed = c.Failed + 1 end end })
	end
	Reply(ply, fmt("[PB-debug] course: %d x '%s' from '%s' to '%s'; base paused until done (timeout %d s); result in data/pb_live/course.json",
		n, c.Name, c.BaseName, c.ZoneName, COURSE_TIMEOUT))
	return true
end, true)

Command("pb_debug_course_stop", "", function(ply)
	if not Dbg.Course then Reply(ply, "[PB-debug] no course is running") return end
	CourseEnd(Dbg.Course, "stopped")
	return true
end, true)

Command("pb_debug_timescale", "<0.1-4>", function(ply, args)
	local s, err = D.ParseNumber(args[1], 0.1, 4)
	if not s then Reply(ply, "[PB-debug] timescale " .. err) return end
	game.SetTimeScale(s)
	Reply(ply, fmt("[PB-debug] timescale %.2f (pb_debug_timescale 1 to restore)", s))
	return true
end, true)

Dbg.Command, Dbg.Reply, Dbg.FindUnit = Command, Reply, FindUnit

-- `pb_debug` is the short name for the status command (the old pb_debug draw convar is now pb_debug_draw).
do
	local Table = concommand.GetTable and concommand.GetTable()
	local Status = Table and Table.pb_debug_status
	if Status then concommand.Add("pb_debug", Status, nil, "PB debug status (same as pb_debug_status)") end
end
