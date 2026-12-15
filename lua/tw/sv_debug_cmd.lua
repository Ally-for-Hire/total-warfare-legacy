-- TW debug console commands: server console or superadmins only, every argument validated, rate-limited per caller.
-- Output is plain text that reads in a headless console. Commands never throw: a failure prints one line.
-- Guide: dev/docs/DEBUGGING.md (symptom -> command).

local D, Dbg = TW.DebugLog, TW.Debug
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
			if not TW.Allowed(ply, "debug") then Reply(ply, "[TW-debug] superadmin only") return end
			if not (action and ActionLimit or InfoLimit):Allow(ply:SteamID(), SysTime()) then Reply(ply, "[TW-debug] slow down (rate limit)") return end
		end
		local ok, err = pcall(fn, ply, args or {}, tostring(argStr or ""):sub(1, 240))
		local didAction = ok and err == true
		if not ok then Reply(ply, "[TW-debug] " .. name .. " failed: " .. tostring(err)) end
		if action and didAction then Log("action", nil, nil, name .. " " .. tostring(argStr or "") .. " by " .. (IsValid(ply) and ply:Nick() or "console")) end
	end, nil, "TW debug: " .. name .. " " .. usage)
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
	local items = TW.Units and TW.Units.List or {}
	if want ~= "look" then
		for _, unit in ipairs(items) do if unit.Id == want then return unit end end
		return nil, "no live unit " .. want .. " (tw_debug_units lists them)"
	end
	if not IsValid(ply) then return nil, "'look' needs a player; give a unit id" end
	local trace = ply:GetEyeTrace()
	if IsValid(trace.Entity) and trace.Entity.TW_Unit then return trace.Entity.TW_Unit end
	local nearest, nearestDistSqr = nil, 800 * 800
	for _, unit in ipairs(items) do
		if unit.Pos then
			local distSqr = unit.Pos:DistToSqr(trace.HitPos)
			if distSqr < nearestDistSqr then nearest, nearestDistSqr = unit, distSqr end
		end
	end
	return nearest, nearest == nil and "no TW unit under or near your crosshair" or nil
end

local function FindBase(arg)
	local bases = Safe(TW.ActiveBases) or {}
	arg = tostring(arg or ""):lower()
	local idx = tonumber(arg)
	if idx and bases[idx] then return bases[idx] end
	for _, base in ipairs(bases) do
		local name = Dbg.BaseName(base)
		if name and name:lower():find(arg, 1, true) and arg ~= "" then return base end
	end
	return nil, "no base matches '" .. arg .. "' (tw_debug_base lists them)"
end

local function UnitCtx(unit)
	local gun = unit.Gun1
	return { Speed = unit.Vel and unit.Vel:Length() * TW.Units.K.KMH or 0, NavQueue = TW.Nav and TW.Nav.Queue and #TW.Nav.Queue or 0,
		HasGun = IsValid(gun), NoAmmo = unit.OutOfAmmo and Safe(unit.OutOfAmmo, unit) or false, SafeZone = TW.CV.SafeZone:GetBool() }
end

local function Why(unit)
	local now, ctx = CurTime(), UnitCtx(unit)
	return "Not moving? " .. D.WhyNotMoving(unit, now, ctx), "Not shooting? " .. D.WhyNotShooting(unit, now, ctx)
end

local function PrintEvents(ply, filter, header)
	local rows = Dbg.Ring:Query(filter, CurTime())
	Reply(ply, header .. fmt(" (%d shown; recorder %s, %d recorded)", #rows, Dbg.On and "on" or "OFF", Dbg.Ring.Seq))
	for _, row in ipairs(rows) do Reply(ply, "  " .. D.FormatEvent(row, Dbg.T0)) end
end

-- Status and inspection ------------------------------------------------------------------------------------------------

Command("tw_debug_status", "", function(ply)
	local dbgStats = Dbg.Stats
	Reply(ply, fmt("[TW-debug] recorder %s (tw_debug_record), %d events (ring %d), %d dumps (last %s), %d invariant findings, recorder %.3f ms/poll",
		Dbg.On and "ON" or "off", Dbg.Ring.Seq, Dbg.Ring.Size, dbgStats.Dumps, tostring(dbgStats.LastDump or "none"), dbgStats.Findings, dbgStats.CostMs))
	Reply(ply, fmt("  server tick avg %.1f ms, peak %.1f | units %d | bases %d | nav %s %s (%d nodes) | timescale %.2f",
		TW.TickTime.AvgMs, TW.TickTime.PeakMs, TW.Units and #TW.Units.List or 0, #(Safe(TW.ActiveBases) or {}),
		tostring(TW.Nav and TW.Nav.Source), TW.Nav and TW.Nav.Ready and "ready" or "NOT ready", TW.Nav and TW.Nav.Count or 0, game.GetTimeScale()))
	Reply(ply, "  commands: " .. table.concat(Help, " | "))
end)

Command("tw_debug_units", "", function(ply)
	for _, unit in ipairs(TW.Units and TW.Units.List or {}) do
		Reply(ply, fmt("  u%-4d %-10s %-9s hp %3.0f%% order %-18s %s", unit.Id, tostring(Dbg.BaseName(unit.Base)):sub(1, 10), tostring(unit.Role),
			(unit.Health or 0) * 100, unit.Order and tostring(unit.Order.Type) or "none", D.WhyNotMoving(unit, CurTime(), UnitCtx(unit))))
	end
end)

Command("tw_debug_unit", "<id|look>", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	local now, order, target = CurTime(), unit.Order, unit.Target
	Reply(ply, fmt("[TW-debug] unit %d  %s  %s '%s'  hp %.0f%%  alive %.0f s  kills %d  errors %d", unit.Id, tostring(Dbg.BaseName(unit.Base)), tostring(unit.Role),
		tostring(unit.Entry and unit.Entry.Name), (unit.Health or 0) * 100, now - (unit.Spawned or now), unit.Kills or 0, unit.Errors or 0))
	Reply(ply, fmt("  pos %s  speed %.0f km/h  order %s%s  path %s/%s%s", unit.Pos and table.concat(XY(unit.Pos), " ") or "?", UnitCtx(unit).Speed,
		order and tostring(order.Type) or "none", order and order.Pos and unit.Pos and fmt(" (%.0f u)", order.Pos:Distance(unit.Pos)) or "",
		tostring(unit.PathIdx), unit.Path and #unit.Path or "-", unit.PathPending and " (pending)" or ""))
	Reply(ply, fmt("  target %s visible %s aim %s | stuck %d (%.1f s) | gun faults %d | in safe zone %s | last hit %s",
		target and (target.Unit and ("unit " .. target.Unit.Id) or IsValid(target.Ply) and target.Ply:Nick() or IsValid(target.Npc) and target.Npc:GetClass() or target.Con and "contraption" or "?") or "none",
		tostring(target and target.Visible), tostring(unit.AimValid), unit.StuckCount or 0, unit.StuckTime or 0, unit.GunFaults or 0, tostring(unit.InSafe),
		unit.LastDmg and fmt("%s %.0f s ago", tostring(unit.LastDmg.Class), now - (unit.LastDmg.At or now)) or "never"))
	local whyMoving, whyShooting = Why(unit)
	Reply(ply, "  " .. whyMoving)
	Reply(ply, "  " .. whyShooting)
	PrintEvents(ply, { Unit = unit.Id, Last = 10 }, "  recent events")
end)

Command("tw_debug_why", "<id|look>", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	local whyMoving, whyShooting = Why(unit)
	Reply(ply, fmt("[TW-debug] unit %d (%s %s): %s %s", unit.Id, tostring(Dbg.BaseName(unit.Base)), tostring(unit.Role), whyMoving, whyShooting))
	PrintEvents(ply, { Unit = unit.Id, Last = 5 }, "  last events")
end)

Command("tw_debug_base", "[name|index]", function(ply, args)
	local only, err = nil, nil
	if args[1] then only, err = FindBase(args[1]) end
	if args[1] and not only then Reply(ply, "[TW-debug] " .. err) return end
	for i, base in ipairs(Safe(TW.ActiveBases) or {}) do
		if not only or only == base then
			local baseState = base.TWState or {}
			local stats = baseState.Stats or {}
			local mine = TW.Units and TW.Units.ForBase(base) or {}
			Reply(ply, fmt("[TW-debug] base %d '%s' %s | money %.0f | diff %s | units %d + %d pending (max %s) | zones %s | spawned %s lost %s kills %s",
				i, tostring(Dbg.BaseName(base)), Safe(base.GetBaseActive, base) and "ACTIVE" or "PAUSED", Safe(base.GetPoints, base) or 0, tostring(Safe(base.GetDifficulty, base)),
				#mine, baseState.Pending or 0, tostring(Safe(base.GetMaxUnits, base)), tostring(Safe(base.GetRegionsHeld, base)), tostring(stats.Spawned), tostring(stats.Lost), tostring(stats.Kills)))
			local squads = TW.Infantry and TW.Infantry.ForBase and Safe(TW.Infantry.ForBase, base) or {}
			local pos = Safe(base.GetPos, base)
			Reply(ply, fmt("  at %s", pos and fmt("%d,%d,%d", pos.x, pos.y, pos.z) or "?"))
			local allowed = 0
			for _ in pairs(baseState.Roster or {}) do allowed = allowed + 1 end
			Reply(ply, fmt("  vehicles it may buy: %s", allowed > 0 and (allowed .. " chosen (its roster)") or "the whole library"))
			if baseState.ProduceWhy then Reply(ply, fmt("  last vehicle pass bought nothing: %s", tostring(baseState.ProduceWhy))) end
			Reply(ply, fmt("  squads %d | queued pastes %d | last spawn error: %s%s", #squads, TW.Vehicles and Safe(TW.Vehicles.QueuedFor, base) or 0,
				tostring(baseState.LastError or "none"), (baseState.BackoffUntil or 0) > CurTime() and fmt(" (backing off %.0f s)", baseState.BackoffUntil - CurTime()) or ""))
			local book = {}
			for by, sum in pairs(base.TWPurse or {}) do book[#book + 1] = fmt("%s %+.0f", by, sum) end
			table.sort(book)
			if book[1] then Reply(ply, "  points since it appeared, by file: " .. table.concat(book, ", ")) end
			PrintEvents(ply, { Kinds = { plan = true, purchase = true, capture = true, lost = true, spawn = true }, Base = tostring(Dbg.BaseName(base)):lower(), Last = 6 }, "  recent plan/purchase/zone events")
		end
	end
end)

Command("tw_debug_adapt", "[context words]", function(ply, _, argStr)
	local buy = TW.Commander and TW.Commander.Buy
	if not (buy and buy.Stats) then Reply(ply, "[TW-debug] no adaptive purchase selector loaded") return end
	local lib = TW.Vehicles and TW.Vehicles.Library or {}
	local want = argStr:lower()
	for ctx, options in pairs(buy.Stats) do
		if want == "" or tostring(ctx):lower():find(want, 1, true) then
			local rows = {}
			for key, entry in pairs(options) do rows[#rows + 1] = { Key = key, E = entry, Est = Safe(buy.Estimate, buy, ctx, key, 0.5) or 0 } end
			table.sort(rows, function(first, second) return first.Est > second.Est end)
			Reply(ply, fmt("[TW-debug] adapt '%s' (%d options seen)", tostring(ctx), #rows))
			for _, row in ipairs(rows) do
				local libEntry = lib[row.Key]
				Reply(ply, fmt("  %-28s est %.2f  wins %.2f  losses %.2f", tostring(libEntry and libEntry.Name or row.Key):sub(1, 28), row.Est, row.E.Win or 0, row.E.Lose or 0))
			end
		end
	end
	PrintEvents(ply, { Kinds = { purchase = true }, Last = 8 }, "  recent purchases")
end)

Command("tw_debug_nav", "", function(ply)
	local nav = TW.Nav or {}
	local comps = {}
	local nComp = 0
	for _, component in pairs(nav.Comp or {}) do if not comps[component] then comps[component] = true nComp = nComp + 1 end end
	Reply(ply, fmt("[TW-debug] nav %s, %s, %d nodes, %d components, queue %d, build job %s", tostring(nav.Source),
		nav.Ready and "ready" or "NOT ready", nav.Count or 0, nComp, nav.Queue and #nav.Queue or 0, tostring(TW.JobRunning("nav_build"))))
	local aimPos = AimPos(ply)
	if aimPos and nav.Ready and nav.Nearest then
		local node, dist2 = nav.Nearest(aimPos)
		if node then
			local adj = nav.Adj[node] or {}
			Reply(ply, fmt("  nearest node to your aim: %d (%.0f u away), component %s, %d links", node, math.sqrt(dist2 or 0), tostring(nav.Comp[node]), #adj))
		end
	end
	PrintEvents(ply, { Kinds = { path = true, stall = true }, Last = 8 }, "  recent path/stall events")
end)

-- Each general's main effort and its picture of the enemy: why an army attacks or waits (the live soak's stalemate).
--- What TW knows about water: at a point (x y z), or for every non-amphibious vehicle that is wet now (its route and the
--- next waypoints, each marked wet or dry by Units.Wet), to tell a wet route from a drift off a dry one.
Command("tw_debug_water", "[x y z]", function(ply, args)
	local units, nav = TW.Units, TW.Nav
	local function Node(point)
		local node, dist2 = nav.Nearest(point)
		return node and fmt("node %d %s %.0f u away", node, nav.Water and nav.Water[node] and "WET" or "dry", math.sqrt(dist2 or 0)) or "no node"
	end
	if args[3] then
		local point = Vector(tonumber(args[1]) or 0, tonumber(args[2]) or 0, tonumber(args[3]) or 0)
		Reply(ply, fmt("[TW-debug] water at %d,%d,%d: wet %s, ground %s, %s, map has water nodes: %s", point.x, point.y, point.z,
			tostring(units.Wet(point.x, point.y, point.z)), tostring(units.GroundAt(point.x, point.y, point.z)), Node(point), tostring(nav.HasWater)))
		return
	end
	local count = 0
	for _, unit in ipairs(units.List or {}) do
		local waterLevel = IsValid(unit.Baseplate) and unit.Baseplate:WaterLevel() or 0
		if not unit.Amphibious and waterLevel > 0 then
			count = count + 1
			local route, ws = unit.Path, {}
			for i = unit.PathIdx or 1, math.min(#(route or {}), (unit.PathIdx or 1) + 3) do
				ws[#ws + 1] = fmt("%d,%d,%d %s", route[i].x, route[i].y, route[i].z, units.Wet(route[i].x, route[i].y, route[i].z) and "WET" or "dry")
			end
			Reply(ply, fmt("  u%d %s water %d at %d,%d,%d order %s why %s route %s pathwhy %s fallback %s; %s; next: %s", unit.Id, tostring(unit.Entry.Name), waterLevel,
				unit.Pos.x, unit.Pos.y, unit.Pos.z, unit.Order and tostring(unit.Order.Type) or "none", tostring(unit.Why), tostring(unit.RouteKey), tostring(unit.PathWhy),
				tostring(unit.PathFallback or false), Node(unit.Pos), #ws > 0 and table.concat(ws, " | ") or "no path"))
		end
	end
	Reply(ply, fmt("[TW-debug] %d non-amphibious vehicles in water (water escapes so far: %d)", count, units.WaterEscapes or 0))
end)

Command("tw_debug_general", "", function(ply)
	local now = CurTime()
	for _, base in ipairs(TW.ActiveBases()) do
		local baseState = base.TWState
		local general = baseState and baseState.General
		if general then
			local main = general.Main or {}
			local count = 0
			for _ in pairs(main.Members or {}) do count = count + 1 end
			local stats = general.Stats or {}
			Reply(ply, fmt("[TW-debug] general %s: main %s on %s for %.0f s, %d members (cost %.0f); assaults %d (forced %d), fallbacks %d, evades %d",
				base:GetFactionName(), tostring(main.State), tostring(main.Target), now - (main.Since or now), count, main.Cost or 0, stats.Assaults or 0,
				stats.Forced or 0, stats.Fallbacks or 0, stats.Evades or 0))
			local intel = TW.Intel and TW.Intel.For and TW.Intel.For(base)
			if intel then
				local threats = intel:Threats(now)
				table.sort(threats, function(first, second) return first.Cost > second.Cost end)
				local sum = 0
				for _, threat in ipairs(threats) do sum = sum + threat.Cost end
				Reply(ply, fmt("  remembered enemy: %d contacts, %.0f cost in all", #threats, sum))
				for j = 1, math.min(8, #threats) do
					local threat = threats[j]
					Reply(ply, fmt("    %s %s cost %.0f, seen %.0f s ago%s", tostring(threat.Key), tostring(threat.Cls), threat.Cost, threat.Age, threat.Player and " (player)" or ""))
				end
			end
		end
	end
end)

Command("tw_debug_perf", "", function(ply)
	local perf = Dbg.Perf()
	Reply(ply, fmt("[TW-debug] server tick avg %.1f ms, peak %.1f, Lua %d KB, recorder %.3f ms/poll, invariants %.2f ms/check",
		perf.tick_avg_ms, perf.tick_peak_ms, perf.lua_kb, perf.recorder_ms or 0, perf.invariant_ms or 0))
	Reply(ply, "  jobs: " .. (#perf.jobs > 0 and table.concat(perf.jobs, " ") or "none"))
	if perf.paste then Reply(ply, fmt("  pastes %d, last %.0f ms, max %.0f ms", perf.paste.Count or 0, perf.paste.LastMs or 0, perf.paste.MaxMs or 0)) end
	-- The incremental paste (sv_paste.lua): its worst sliced and final ticks, the last final tick's split, and the single
	-- parts that took over 20 ms by themselves (a part cannot be split across ticks).
	local paste = TW.Paste
	if paste and paste.Stats then
		local stats, last = paste.Stats, paste.Last or {}
		Reply(ply, fmt("  incremental paste: %d done, worst tick %.0f ms, worst final tick %.0f ms; last: worst part %s %.0f ms",
			stats.Count or 0, stats.MaxMs or 0, stats.FinalMaxMs or 0, tostring(last.WorstEntClass), last.WorstEntMs or 0))
		local split = last.Split
		if split then
			local by = {}
			for key, value in pairs(split.PostBy or {}) do if value >= 1 then by[#by + 1] = fmt("post %s %.0f", key, value) end end
			for key, value in pairs(split.FinishBy or {}) do if value >= 1 then by[#by + 1] = fmt("finish %s %.0f", tostring(key), value) end end
			Reply(ply, fmt("  last final tick: chips %.0f, post %.0f, finish %.0f ms%s", split.Chips or 0, split.Post or 0, split.Finish or 0,
				#by > 0 and (" [" .. table.concat(by, ", ") .. "]") or ""))
		end
		local garbage = paste.Gc
		if garbage and garbage.Parts > 0 then
			Reply(ply, fmt("  paste garbage over %d parts (KB per part): copy %.1f, place %.1f, capture hook %.1f, factory %.1f, modifiers %.1f",
				garbage.Parts, garbage.Copy / garbage.Parts, garbage.Place / garbage.Parts, garbage.Hook / garbage.Parts, garbage.Create / garbage.Parts, garbage.Finish / garbage.Parts))
		end
		for _, spike in ipairs(paste.Spikes or {}) do
			Reply(ply, fmt("  slow part: %s %.0f ms (create %.0f, gc %d KB) %s", spike.Class, spike.Ms, spike.CreateMs or 0, spike.GcKb or 0, spike.Model or ""))
		end
	end
end)

Command("tw_debug_events", "[kind=a,b unit=N base=name since=S last=N words]", function(ply, _, argStr)
	local filter, err = D.ParseFilter(argStr)
	if not filter then Reply(ply, "[TW-debug] " .. err) return end
	PrintEvents(ply, filter, "[TW-debug] events")
end)

Command("tw_debug_dump", "[unit id]", function(ply, args)
	local id = args[1] and D.ParseNumber(args[1], 1, 1e7)
	if args[1] and not id then Reply(ply, "[TW-debug] unit id must be a number") return end
	Reply(ply, "[TW-debug] dump written: " .. Dbg.Dump(id and "unit" or "manual", id, true))
end)

-- Actions -----------------------------------------------------------------------------------------------------------------

Command("tw_debug_kill", "<id|look>", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	unit.LastDmg = { Class = "tw_debug_kill", Type = 0, Amount = 0, At = CurTime() }
	unit:Die()
	Reply(ply, "[TW-debug] killed unit " .. unit.Id)
	return true
end, true)

Command("tw_debug_recycle", "<id|look>", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	unit:Recycle()
	Reply(ply, "[TW-debug] recycled unit " .. unit.Id)
	return true
end, true)

Command("tw_debug_teleport", "<id|look> [x y z]", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	local to
	if args[4] then
		local x, y, z = D.ParseNumber(args[2], -65536, 65536), D.ParseNumber(args[3], -65536, 65536), D.ParseNumber(args[4], -65536, 65536)
		if not (x and y and z) then Reply(ply, "[TW-debug] x y z must be numbers within the map") return end
		to = Vector(x, y, z)
	else
		to = AimPos(ply)
		if not to then Reply(ply, "[TW-debug] from the console give x y z") return end
	end
	if not IsValid(unit.Baseplate) then Reply(ply, "[TW-debug] unit has no baseplate") return end
	local delta = to + Vector(0, 0, 60) - unit.Baseplate:GetPos()
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and not IsValid(ent:GetParent()) then
			ent:SetPos(ent:GetPos() + delta)
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then phys:SetVelocityInstantaneous(vector_origin) phys:Wake() end
		end
	end
	unit.ProgPos, unit.ProgT = nil, nil
	Safe(unit.Repath, unit)
	Reply(ply, "[TW-debug] moved unit " .. unit.Id .. " to " .. table.concat(XY(to), " "))
	return true
end, true)

Command("tw_debug_order", "<id|look> <capture|defend|attack|retreat|hold> [zone name|here]", function(ply, args)
	local unit, err = FindUnit(ply, args[1])
	if not unit then Reply(ply, "[TW-debug] " .. err) return end
	local kind = tostring(args[2] or ""):lower()
	if not D.OrderTypes[kind] then Reply(ply, "[TW-debug] order type must be capture, defend, attack, retreat or hold") return end
	local where, zone = tostring(args[3] or ""):lower(), nil
	local pos = (kind == "retreat" or kind == "hold") and (kind == "retreat" and IsValid(unit.Base) and unit.Base:GetPos() or unit.Pos) or nil
	if where == "here" then pos = AimPos(ply) end
	if where ~= "" and where ~= "here" then
		for _, zoneEnt in ipairs(Safe(TW.Regions.All) or {}) do
			if tostring(Safe(zoneEnt.GetName, zoneEnt)):lower() == where then zone, pos = zoneEnt, zoneEnt:GetPos() end
		end
		if not zone then Reply(ply, "[TW-debug] no zone named '" .. where .. "'") return end
	end
	if not pos then Reply(ply, "[TW-debug] give a zone name or 'here' for " .. kind) return end
	unit:SetOrder({ Type = kind, Zone = zone, Pos = pos }, true)
	Reply(ply, fmt("[TW-debug] unit %d ordered to %s %s (the commander may reassign it at its next plan)", unit.Id, kind, zone and where or table.concat(XY(pos), " ")))
	return true
end, true)

Command("tw_debug_pause", "<base> [0|1]", function(ply, args)
	local base, err = FindBase(args[1])
	if not base then Reply(ply, "[TW-debug] " .. err) return end
	local active = not Safe(base.GetBaseActive, base)
	if args[2] then active = args[2] == "0" end
	base:SetBaseActive(active)
	Reply(ply, fmt("[TW-debug] base '%s' is now %s (production and planning; live units keep their last orders)", tostring(Dbg.BaseName(base)), active and "ACTIVE" or "PAUSED"))
	return true
end, true)

Command("tw_debug_spawn", "<base> <library id|name words>", function(ply, args)
	local base, err = FindBase(args[1])
	if not base then Reply(ply, "[TW-debug] " .. err) return end
	local want = tostring(table.concat(args, " ", 2)):lower()
	local pick
	for id, entry in pairs(TW.Vehicles and TW.Vehicles.Library or {}) do
		if want ~= "" and (tostring(id):lower() == want or tostring(entry.Name or ""):lower():find(want, 1, true)) then pick = entry break end
	end
	if not pick then Reply(ply, "[TW-debug] no library entry matches '" .. want .. "'") return end
	if #TW.Vehicles.Queue >= 8 then Reply(ply, "[TW-debug] paste queue is full (8); wait") return end
	local baseState = base.TWState
	TW.Vehicles.Enqueue({ Base = base, Entry = pick, Yaw = base:GetAngles().y,
		OnSpawned = function(items, controllers)
			if baseState and baseState.Stats then baseState.Stats.Spawned = (baseState.Stats.Spawned or 0) + 1 end
			TW.Units.Create(base, pick, items, controllers)
		end,
		OnFail = function(reason) Log("spawn", nil, base, "debug spawn of " .. tostring(pick.Name) .. " failed: " .. tostring(reason)) MsgN("[TW-debug] spawn failed: " .. tostring(reason)) end })
	Reply(ply, fmt("[TW-debug] queued '%s' for base '%s' (pastes respect tw_spawn_interval; free of charge)", tostring(pick.Name), tostring(Dbg.BaseName(base))))
	return true
end, true)

Dbg.Command, Dbg.Reply, Dbg.FindUnit, Dbg.FindBase = Command, Reply, FindUnit, FindBase -- for lua/tw/dev/sv_debug_dev.lua

-- `tw_debug` is the short name for the status command (the old tw_debug draw convar is now tw_debug_draw).
do
	local Table = concommand.GetTable and concommand.GetTable()
	local Status = Table and Table.tw_debug_status
	if Status then concommand.Add("tw_debug", Status, nil, "TW debug status (same as tw_debug_status)") end
end
