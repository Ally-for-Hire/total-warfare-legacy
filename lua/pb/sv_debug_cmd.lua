-- PB debug console commands: server console or superadmins only, every argument validated, rate-limited per caller.
-- Output is plain text that reads in a headless console. Commands never throw: a failure prints one line.
-- Guide: docs/DEBUGGING.md (symptom -> command).

local D, Dbg = PB.DebugLog, PB.Debug
local Safe, Log, XY = Dbg.Safe, Dbg.Log, Dbg.XY
local fmt = string.format

local InfoLimit, ActionLimit = D.NewLimiter(4, 10), D.NewLimiter(1, 3)

local function Reply(Ply, Line)
	Line = tostring(Line)
	if not IsValid(Ply) then print(Line) return end
	for I = 1, #Line, 200 do Ply:PrintMessage(HUD_PRINTCONSOLE, Line:sub(I, I + 199)) end
end

local Help = {}

--- Fn(Ply, Args, ArgStr); an action returns true when it did something (that is logged as an "action" event).
local function Command(Name, Usage, Fn, Action)
	Help[#Help + 1] = Name .. " " .. Usage
	concommand.Add(Name, function(Ply, _, Args, ArgStr)
		if IsValid(Ply) then
			if not Ply:IsSuperAdmin() then Reply(Ply, "[PB-debug] superadmin only") return end
			if not (Action and ActionLimit or InfoLimit):Allow(Ply:SteamID(), SysTime()) then Reply(Ply, "[PB-debug] slow down (rate limit)") return end
		end
		local Ok, Err = pcall(Fn, Ply, Args or {}, tostring(ArgStr or ""):sub(1, 240))
		local Done = Ok and Err == true
		if not Ok then Reply(Ply, "[PB-debug] " .. Name .. " failed: " .. tostring(Err)) end
		if Action and Done then Log("action", nil, nil, Name .. " " .. tostring(ArgStr or "") .. " by " .. (IsValid(Ply) and Ply:Nick() or "console")) end
	end, nil, "PB debug: " .. Name .. " " .. Usage)
end

-- Lookups ------------------------------------------------------------------------------------------------------------

local function AimPos(Ply)
	if not IsValid(Ply) then return nil end
	return Ply:GetEyeTrace().HitPos
end

--- Unit by id, or by what the caller looks at ("look": the entity's unit, else the nearest unit to the aim point).
local function FindUnit(Ply, Arg)
	local Want, Err = D.ParseUnitArg(Arg)
	if not Want then return nil, Err end
	local List = PB.Units and PB.Units.List or {}
	if Want ~= "look" then
		for _, U in ipairs(List) do if U.Id == Want then return U end end
		return nil, "no live unit " .. Want .. " (pb_debug_units lists them)"
	end
	if not IsValid(Ply) then return nil, "'look' needs a player; give a unit id" end
	local Tr = Ply:GetEyeTrace()
	if IsValid(Tr.Entity) and Tr.Entity.PB_Unit then return Tr.Entity.PB_Unit end
	local Best, BestD = nil, 800 * 800
	for _, U in ipairs(List) do
		if U.Pos then
			local D2 = U.Pos:DistToSqr(Tr.HitPos)
			if D2 < BestD then Best, BestD = U, D2 end
		end
	end
	return Best, Best == nil and "no PB unit under or near your crosshair" or nil
end

local function FindBase(Arg)
	local Bases = Safe(PB.ActiveBases) or {}
	Arg = tostring(Arg or ""):lower()
	local Idx = tonumber(Arg)
	if Idx and Bases[Idx] then return Bases[Idx] end
	for _, B in ipairs(Bases) do
		local N = Dbg.BaseName(B)
		if N and N:lower():find(Arg, 1, true) and Arg ~= "" then return B end
	end
	return nil, "no base matches '" .. Arg .. "' (pb_debug_base lists them)"
end

local function UnitCtx(U)
	local G = U.Gun1
	return { Speed = U.Vel and U.Vel:Length() * 0.09144 or 0, NavQueue = PB.Nav and PB.Nav.Queue and #PB.Nav.Queue or 0,
		HasGun = IsValid(G), NoAmmo = U.OutOfAmmo and Safe(U.OutOfAmmo, U) or false, SafeZone = PB.CV.SafeZone:GetBool() }
end

local function Why(U)
	local Now, Ctx = CurTime(), UnitCtx(U)
	return "Not moving? " .. D.WhyNotMoving(U, Now, Ctx), "Not shooting? " .. D.WhyNotShooting(U, Now, Ctx)
end

local function PrintEvents(Ply, F, Header)
	local Rows = Dbg.Ring:Query(F, CurTime())
	Reply(Ply, Header .. fmt(" (%d shown; recorder %s, %d recorded)", #Rows, Dbg.On and "on" or "OFF", Dbg.Ring.Seq))
	for _, S in ipairs(Rows) do Reply(Ply, "  " .. D.FormatEvent(S, Dbg.T0)) end
end

-- Status and inspection ------------------------------------------------------------------------------------------------

Command("pb_debug_status", "", function(Ply)
	local S, St = PB.Sched.Stats, Dbg.Stats
	Reply(Ply, fmt("[PB-debug] recorder %s (pb_debug_record), %d events (ring %d), %d dumps (last %s), %d invariant findings, recorder %.3f ms/poll",
		Dbg.On and "ON" or "off", Dbg.Ring.Seq, Dbg.Ring.Size, St.Dumps, tostring(St.LastDump or "none"), St.Findings, St.CostMs))
	Reply(Ply, fmt("  scheduler avg %.3f ms, p99 %.3f, peak %.2f, budget %.2f | units %d | bases %d | nav %s %s (%d nodes) | timescale %.2f",
		S.AvgMs, PB.Sched.Percentile(0.99), S.PeakMs, PB.CV.BudgetMs:GetFloat(), PB.Units and #PB.Units.List or 0, #(Safe(PB.ActiveBases) or {}),
		tostring(PB.Nav and PB.Nav.Source), PB.Nav and PB.Nav.Ready and "ready" or "NOT ready", PB.Nav and PB.Nav.Count or 0, game.GetTimeScale()))
	Reply(Ply, "  commands: " .. table.concat(Help, " | "))
end)

Command("pb_debug_units", "", function(Ply)
	for _, U in ipairs(PB.Units and PB.Units.List or {}) do
		Reply(Ply, fmt("  u%-4d %-10s %-9s hp %3.0f%% order %-18s %s", U.Id, tostring(Dbg.BaseName(U.Base)):sub(1, 10), tostring(U.Role),
			(U.Health or 0) * 100, U.Order and tostring(U.Order.Type) or "none", D.WhyNotMoving(U, CurTime(), UnitCtx(U))))
	end
end)

Command("pb_debug_unit", "<id|look>", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	local Now, O, T = CurTime(), U.Order, U.Target
	Reply(Ply, fmt("[PB-debug] unit %d  %s  %s '%s'  hp %.0f%%  alive %.0f s  kills %d  errors %d", U.Id, tostring(Dbg.BaseName(U.Base)), tostring(U.Role),
		tostring(U.Entry and U.Entry.Name), (U.Health or 0) * 100, Now - (U.Spawned or Now), U.Kills or 0, U.Errors or 0))
	Reply(Ply, fmt("  pos %s  speed %.0f km/h  order %s%s  path %s/%s%s", U.Pos and table.concat(XY(U.Pos), " ") or "?", UnitCtx(U).Speed,
		O and tostring(O.Type) or "none", O and O.Pos and U.Pos and fmt(" (%.0f u)", O.Pos:Distance(U.Pos)) or "",
		tostring(U.PathIdx), U.Path and #U.Path or "-", U.PathPending and " (pending)" or ""))
	Reply(Ply, fmt("  target %s visible %s aim %s | stuck %d (%.1f s) | gun faults %d | in safe zone %s | last hit %s",
		T and (T.Unit and ("unit " .. T.Unit.Id) or IsValid(T.Ply) and T.Ply:Nick() or IsValid(T.Npc) and T.Npc:GetClass() or "?") or "none",
		tostring(T and T.Visible), tostring(U.AimValid), U.StuckCount or 0, U.StuckTime or 0, U.GunFaults or 0, tostring(U.InSafe),
		U.LastDmg and fmt("%s %.0f s ago", tostring(U.LastDmg.Class), Now - (U.LastDmg.At or Now)) or "never"))
	local A, B = Why(U)
	Reply(Ply, "  " .. A)
	Reply(Ply, "  " .. B)
	PrintEvents(Ply, { Unit = U.Id, Last = 10 }, "  recent events")
end)

Command("pb_debug_why", "<id|look>", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	local A, B = Why(U)
	Reply(Ply, fmt("[PB-debug] unit %d (%s %s): %s %s", U.Id, tostring(Dbg.BaseName(U.Base)), tostring(U.Role), A, B))
	PrintEvents(Ply, { Unit = U.Id, Last = 5 }, "  last events")
end)

Command("pb_debug_base", "[name|index]", function(Ply, Args)
	local Only, Err = nil, nil
	if Args[1] then Only, Err = FindBase(Args[1]) end
	if Args[1] and not Only then Reply(Ply, "[PB-debug] " .. Err) return end
	for I, B in ipairs(Safe(PB.ActiveBases) or {}) do
		if not Only or Only == B then
			local S = B.PBState or {}
			local St = S.Stats or {}
			local Mine = PB.Units and PB.Units.ForBase(B) or {}
			Reply(Ply, fmt("[PB-debug] base %d '%s' %s | money %.0f | diff %s | units %d + %d pending (max %s) | zones %s | spawned %s lost %s kills %s",
				I, tostring(Dbg.BaseName(B)), Safe(B.GetBaseActive, B) and "ACTIVE" or "PAUSED", Safe(B.GetPoints, B) or 0, tostring(Safe(B.GetDifficulty, B)),
				#Mine, S.Pending or 0, tostring(Safe(B.GetMaxUnits, B)), tostring(Safe(B.GetZonesHeld, B)), tostring(St.Spawned), tostring(St.Lost), tostring(St.Kills)))
			local Squads = PB.Infantry and PB.Infantry.ForBase and Safe(PB.Infantry.ForBase, B) or {}
			local P = Safe(B.GetPos, B)
			Reply(Ply, fmt("  at %s", P and fmt("%d,%d,%d", P.x, P.y, P.z) or "?"))
			Reply(Ply, fmt("  squads %d | queued pastes %d | last spawn error: %s%s", #Squads, PB.Vehicles and Safe(PB.Vehicles.QueuedFor, B) or 0,
				tostring(S.LastError or "none"), (S.BackoffUntil or 0) > CurTime() and fmt(" (backing off %.0f s)", S.BackoffUntil - CurTime()) or ""))
			PrintEvents(Ply, { Kinds = { plan = true, purchase = true, capture = true, lost = true, spawn = true }, Base = tostring(Dbg.BaseName(B)):lower(), Last = 6 }, "  recent plan/purchase/zone events")
		end
	end
end)

Command("pb_debug_adapt", "[context words]", function(Ply, _, ArgStr)
	local Buy = PB.Commander and PB.Commander.Buy
	if not (Buy and Buy.Stats) then Reply(Ply, "[PB-debug] no adaptive purchase selector loaded") return end
	local Lib = PB.Vehicles and PB.Vehicles.Library or {}
	local Want = ArgStr:lower()
	for Ctx, C in pairs(Buy.Stats) do
		if Want == "" or tostring(Ctx):lower():find(Want, 1, true) then
			local Rows = {}
			for Key, E in pairs(C) do Rows[#Rows + 1] = { Key = Key, E = E, Est = Safe(Buy.Estimate, Buy, Ctx, Key, 0.5) or 0 } end
			table.sort(Rows, function(A, B) return A.Est > B.Est end)
			Reply(Ply, fmt("[PB-debug] adapt '%s' (%d options seen)", tostring(Ctx), #Rows))
			for _, R in ipairs(Rows) do
				local L = Lib[R.Key]
				Reply(Ply, fmt("  %-28s est %.2f  wins %.2f  losses %.2f", tostring(L and L.Name or R.Key):sub(1, 28), R.Est, R.E.Win or 0, R.E.Lose or 0))
			end
		end
	end
	PrintEvents(Ply, { Kinds = { purchase = true }, Last = 8 }, "  recent purchases")
end)

Command("pb_debug_nav", "", function(Ply)
	local Nav = PB.Nav or {}
	local Comps = {}
	local NComp = 0
	for _, C in pairs(Nav.Comp or {}) do if not Comps[C] then Comps[C] = true NComp = NComp + 1 end end
	local Cache = 0
	for _ in pairs(Nav.PathCache or {}) do Cache = Cache + 1 end
	Reply(Ply, fmt("[PB-debug] nav %s, %s, %d nodes, %d components, queue %d, path cache %d, build job %s", tostring(Nav.Source),
		Nav.Ready and "ready" or "NOT ready", Nav.Count or 0, NComp, Nav.Queue and #Nav.Queue or 0, Cache, tostring(PB.Sched.JobRunning("nav_build"))))
	local P = AimPos(Ply)
	if P and Nav.Ready and Nav.Nearest then
		local N, D2 = Nav.Nearest(P)
		if N then
			local Adj = Nav.Adj[N] or {}
			Reply(Ply, fmt("  nearest node to your aim: %d (%.0f u away), component %s, %d links", N, math.sqrt(D2 or 0), tostring(Nav.Comp[N]), #Adj))
		end
	end
	PrintEvents(Ply, { Kinds = { path = true, stall = true }, Last = 8 }, "  recent path/stall events")
end)

-- Garbage per PB task (on demand): every scheduler task, the unit pump and the paste step are wrapped for N seconds
-- with a heap count before and after each call, then restored. Bytes counted include what a call frees by GC steps it
-- triggers only when the heap shrinks; those negative calls are left out, so the totals are what PB allocated.
Command("pb_debug_alloc", "[seconds]", function(Ply, Args)
	local Secs = math.Clamp(tonumber(Args[1]) or 20, 2, 120)
	local Sched, Acc, Restore = PB.Sched, {}, {}
	local function Wrap(Name, Get, Set)
		local Orig = Get()
		if type(Orig) ~= "function" then return end
		local A = { N = 0, KB = 0 }
		Acc[Name] = A
		Set(function(...)
			local K0 = collectgarbage("count")
			local R1, R2, R3 = Orig(...) -- results passed on: wrapped methods (AIO, Slow) return values their callers use
			local D = collectgarbage("count") - K0
			A.N = A.N + 1
			if D > 0 then A.KB = A.KB + D end
			return R1, R2, R3
		end)
		Restore[#Restore + 1] = function() Set(Orig) end
	end
	for Name, Task in pairs(Sched.Tasks) do Wrap("task " .. Name, function() return Task.Fn end, function(F) Task.Fn = F end) end
	Wrap("unit pump", function() return Sched.UnitPump end, function(F) Sched.UnitPump = F end)
	-- Vehicle methods (inclusive; shown alongside the pump that calls them).
	local Meta = PB.Units and PB.Units.Meta
	if Meta then
		for _, M in ipairs({ "Fast", "Slow", "DriveStep", "Drive", "Sense", "UpdateFire", "ComputeAim", "ReadPose", "Classify", "AIO" }) do
			Wrap("unit:" .. M, function() return Meta[M] end, function(F) Meta[M] = F end)
		end
	end
	Reply(Ply, fmt("[PB-debug] counting PB garbage for %d s", Secs))
	timer.Simple(Secs, function()
		for _, R in ipairs(Restore) do R() end
		local L = {}
		for Name, A in pairs(Acc) do if A.KB > 0 then L[#L + 1] = { Name, A.KB / Secs, A.N } end end
		table.sort(L, function(X, Y) return X[2] > Y[2] end)
		local Total = 0
		for _, X in ipairs(L) do Total = Total + X[2] end
		Reply(Ply, fmt("[PB-debug] PB garbage %.0f KB/s over %d s:", Total, Secs))
		for I = 1, math.min(12, #L) do Reply(Ply, fmt("  %-28s %8.1f KB/s  (%d calls, %.2f KB/call)", L[I][1], L[I][2], L[I][3], L[I][2] * Secs / math.max(L[I][3], 1))) end
	end)
end)

-- Each general's main effort and its picture of the enemy: why an army attacks or waits (the live soak's stalemate).
--- What PB knows about water: at a point (x y z), or for every non-amphibious vehicle that is wet now (its route and the
--- next waypoints, each marked wet or dry by Units.Wet), to tell a wet route from a drift off a dry one.
Command("pb_debug_water", "[x y z]", function(Ply, Args)
	local Units, Nav = PB.Units, PB.Nav
	local function Node(P)
		local N, D2 = Nav.Nearest(P)
		return N and fmt("node %d %s %.0f u away", N, Nav.Water and Nav.Water[N] and "WET" or "dry", math.sqrt(D2 or 0)) or "no node"
	end
	if Args[3] then
		local P = Vector(tonumber(Args[1]) or 0, tonumber(Args[2]) or 0, tonumber(Args[3]) or 0)
		Reply(Ply, fmt("[PB-debug] water at %d,%d,%d: wet %s, ground %s, %s, map has water nodes: %s", P.x, P.y, P.z,
			tostring(Units.Wet(P.x, P.y, P.z)), tostring(Units.GroundAt(P.x, P.y, P.z)), Node(P), tostring(Nav.HasWater)))
		return
	end
	local N = 0
	for _, U in ipairs(Units.List or {}) do
		local W = IsValid(U.Baseplate) and U.Baseplate:WaterLevel() or 0
		if not U.Amphibious and W > 0 then
			N = N + 1
			local P, Ws = U.Path, {}
			for I = U.PathIdx or 1, math.min(#(P or {}), (U.PathIdx or 1) + 3) do
				Ws[#Ws + 1] = fmt("%d,%d,%d %s", P[I].x, P[I].y, P[I].z, Units.Wet(P[I].x, P[I].y, P[I].z) and "WET" or "dry")
			end
			Reply(Ply, fmt("  u%d %s water %d at %d,%d,%d order %s why %s route %s pathwhy %s fallback %s; %s; next: %s", U.Id, tostring(U.Entry.Name), W,
				U.Pos.x, U.Pos.y, U.Pos.z, U.Order and tostring(U.Order.Type) or "none", tostring(U.Why), tostring(U.RouteKey), tostring(U.PathWhy),
				tostring(U.PathFallback or false), Node(U.Pos), #Ws > 0 and table.concat(Ws, " | ") or "no path"))
		end
	end
	Reply(Ply, fmt("[PB-debug] %d non-amphibious vehicles in water (water escapes so far: %d)", N, Units.WaterEscapes or 0))
end)

--- PB's retained memory, estimated by one walk of everything reachable from the PB table (tables and strings; not
--- functions, upvalues, userdata or metatables): the 15 largest second-level subtables, and keys that are dead entities
--- (a table keyed by removed entities is the usual leak). Bounded at 3 million nodes; a debug command, not for per-tick use.
function Dbg.MemWalk(Root, Limit)
	local Seen, Sizes, Dead, Nodes, DeadBy = {}, {}, 0, 0, {}
	local function Walk(T)
		local Stack, Top, Bytes = { T }, 1, 0
		while Top > 0 and Nodes < Limit do
			local X = Stack[Top]
			Stack[Top] = nil
			Top = Top - 1
			Bytes = Bytes + 40
			for K, V in pairs(X) do
				if Nodes >= Limit then break end
				Nodes = Nodes + 1
				Bytes = Bytes + 32
				if type(K) == "string" and not Seen[K] then Seen[K] = true Bytes = Bytes + 24 + #K end
				if type(V) == "string" and not Seen[V] then Seen[V] = true Bytes = Bytes + 24 + #V end
				if type(K) == "Entity" and not IsValid(K) then Dead = Dead + 1 end
				if type(K) == "table" and not Seen[K] then Seen[K] = true Top = Top + 1 Stack[Top] = K end
				if type(V) == "table" and not Seen[V] then Seen[V] = true Top = Top + 1 Stack[Top] = V end
			end
		end
		return Bytes
	end
	Seen[Root] = true
	for K1, V1 in pairs(Root) do
		local D0 = Dead
		if type(V1) == "table" and not Seen[V1] then
			Seen[V1] = true
			for K2, V2 in pairs(V1) do
				if type(V2) == "table" and not Seen[V2] then
					Seen[V2] = true
					local D2 = Dead
					Sizes[#Sizes + 1] = { tostring(K1) .. "." .. tostring(K2), Walk(V2) }
					if Dead > D2 then DeadBy[tostring(K1) .. "." .. tostring(K2)] = Dead - D2 end
				end
			end
			Sizes[#Sizes + 1] = { tostring(K1), Walk(V1) }
		end
		if Dead > D0 then DeadBy[tostring(K1)] = Dead - D0 end
	end
	table.sort(Sizes, function(A, B) return A[2] > B[2] end)
	local Total = 0
	for _, S in ipairs(Sizes) do Total = Total + S[2] end
	return Sizes, Total, Dead, Nodes, DeadBy
end

Command("pb_debug_mem", "", function(Ply)
	local T0 = SysTime()
	local Sizes, Total, Dead, Nodes, DeadBy = Dbg.MemWalk(PB, 3000000)
	Reply(Ply, fmt("[PB-debug] PB holds about %.0f KB (%d nodes walked in %.0f ms, %d dead-entity keys); Lua heap %.0f KB",
		Total / 1024, Nodes, (SysTime() - T0) * 1000, Dead, collectgarbage("count")))
	for I = 1, math.min(15, #Sizes) do Reply(Ply, fmt("  %-40s %8.0f KB", Sizes[I][1], Sizes[I][2] / 1024)) end
	for K, N in pairs(DeadBy) do Reply(Ply, fmt("  dead-entity keys under PB.%s: %d", K, N)) end
	Reply(Ply, "  (a table reachable along several paths is counted once, under the first path walked)")
end)

Command("pb_debug_general", "", function(Ply)
	local Now = CurTime()
	for _, B in ipairs(PB.ActiveBases()) do
		local S = B.PBState
		local G = S and S.General
		if G then
			local M = G.Main or {}
			local N = 0
			for _ in pairs(M.Members or {}) do N = N + 1 end
			local St = G.Stats or {}
			Reply(Ply, fmt("[PB-debug] general %s: main %s on %s for %.0f s, %d members (cost %.0f); assaults %d (forced %d), fallbacks %d, evades %d",
				B:GetFactionName(), tostring(M.State), tostring(M.Target), Now - (M.Since or Now), N, M.Cost or 0, St.Assaults or 0,
				St.Forced or 0, St.Fallbacks or 0, St.Evades or 0))
			local I = PB.Intel and PB.Intel.For and PB.Intel.For(B)
			if I then
				local T = I:Threats(Now)
				table.sort(T, function(A, Z) return A.Cost > Z.Cost end)
				local Sum = 0
				for _, X in ipairs(T) do Sum = Sum + X.Cost end
				Reply(Ply, fmt("  remembered enemy: %d contacts, %.0f cost in all", #T, Sum))
				for J = 1, math.min(8, #T) do
					local X = T[J]
					Reply(Ply, fmt("    %s %s cost %.0f, seen %.0f s ago%s", tostring(X.Key), tostring(X.Cls), X.Cost, X.Age, X.Player and " (player)" or ""))
				end
			end
		end
	end
end)

Command("pb_debug_perf", "", function(Ply)
	local P = Dbg.Perf()
	Reply(Ply, fmt("[PB-debug] PB avg %.3f ms, p50 %.3f, p99 %.3f, peak %.2f, budget %.2f, %d ticks, Lua %d KB, recorder %.3f ms/poll, invariants %.2f ms/check",
		P.avg_ms, P.p50, P.p99, P.peak_ms, P.budget_ms, P.ticks, P.lua_kb, P.recorder_ms or 0, P.invariant_ms or 0))
	Reply(Ply, "  tasks: " .. table.concat(P.tasks, " ") .. " | jobs: " .. (#P.jobs > 0 and table.concat(P.jobs, " ") or "none"))
	if P.paste then Reply(Ply, fmt("  pastes %d, last %.0f ms, max %.0f ms", P.paste.Count or 0, P.paste.LastMs or 0, P.paste.MaxMs or 0)) end
	-- The incremental paste (sv_paste.lua): its worst sliced and final ticks, the last final tick's split, and the single
	-- parts that took over 20 ms by themselves (a part cannot be split across ticks).
	local Pa = PB.Paste
	if Pa and Pa.Stats then
		local St, L = Pa.Stats, Pa.Last or {}
		Reply(Ply, fmt("  incremental paste: %d done, worst tick %.0f ms, worst final tick %.0f ms; last: worst part %s %.0f ms",
			St.Count or 0, St.MaxMs or 0, St.FinalMaxMs or 0, tostring(L.WorstEntClass), L.WorstEntMs or 0))
		local S = L.Split
		if S then
			local By = {}
			for K, V in pairs(S.PostBy or {}) do if V >= 1 then By[#By + 1] = fmt("post %s %.0f", K, V) end end
			for K, V in pairs(S.FinishBy or {}) do if V >= 1 then By[#By + 1] = fmt("finish %s %.0f", tostring(K), V) end end
			Reply(Ply, fmt("  last final tick: chips %.0f, post %.0f, finish %.0f ms%s", S.Chips or 0, S.Post or 0, S.Finish or 0,
				#By > 0 and (" [" .. table.concat(By, ", ") .. "]") or ""))
		end
		local G = Pa.Gc
		if G and G.Parts > 0 then
			Reply(Ply, fmt("  paste garbage over %d parts (KB per part): copy %.1f, place %.1f, capture hook %.1f, factory %.1f, modifiers %.1f",
				G.Parts, G.Copy / G.Parts, G.Place / G.Parts, G.Hook / G.Parts, G.Create / G.Parts, G.Finish / G.Parts))
		end
		for _, Sp in ipairs(Pa.Spikes or {}) do
			Reply(Ply, fmt("  slow part: %s %.0f ms (create %.0f, gc %d KB) %s", Sp.Class, Sp.Ms, Sp.CreateMs or 0, Sp.GcKb or 0, Sp.Model or ""))
		end
	end
	local W = PB.Units and PB.Units.Worst
	if W then
		Reply(Ply, fmt("  worst single vehicle steps this map: slow %.1f ms (%s), fast %.1f (%s), aim %.1f (%s), fire %.1f (%s), drive %.1f (%s)",
			W.Slow or 0, tostring(W.SlowWho), W.Fast or 0, tostring(W.FastWho), W.Aim or 0, tostring(W.AimWho), W.Fire or 0, tostring(W.FireWho),
			W.Drive or 0, tostring(W.DriveWho)))
	end
	for _, S in ipairs(P.slow or {}) do
		local Sp = {}
		for K, V in pairs(S.Spans or {}) do if V >= 1 then Sp[#Sp + 1] = fmt("%s %.0f", K, V) end end
		table.sort(Sp)
		-- (the worst single vehicle steps follow the list)
		-- A tick whose heap dropped ran a garbage-collector step (the whole server's Lua, paid by whoever allocated).
		local Gc = (S.GcFreedKb or 0) > 1024 and fmt(" (GC freed %.0f MB)", S.GcFreedKb / 1024) or ""
		Reply(Ply, fmt("  slow tick t=%.0f: %.0f ms = task %s %.0f, units %.0f, job %s %.0f%s%s", (S.At or 0) - (Dbg.T0 or 0), S.Ms or 0, tostring(S.Task), S.TaskMs or 0,
			S.UnitsMs or 0, tostring(S.Job), S.JobMs or 0, #Sp > 0 and (" [" .. table.concat(Sp, ", ") .. "]") or "", Gc))
	end
end)

Command("pb_debug_events", "[kind=a,b unit=N base=name since=S last=N words]", function(Ply, _, ArgStr)
	local F, Err = D.ParseFilter(ArgStr)
	if not F then Reply(Ply, "[PB-debug] " .. Err) return end
	PrintEvents(Ply, F, "[PB-debug] events")
end)

Command("pb_debug_dump", "[unit id]", function(Ply, Args)
	local Id = Args[1] and D.ParseNumber(Args[1], 1, 1e7)
	if Args[1] and not Id then Reply(Ply, "[PB-debug] unit id must be a number") return end
	Reply(Ply, "[PB-debug] dump written: " .. Dbg.Dump(Id and "unit" or "manual", Id, true))
end)

-- Actions -----------------------------------------------------------------------------------------------------------------

Command("pb_debug_kill", "<id|look>", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	U.LastDmg = { Class = "pb_debug_kill", Type = 0, Amount = 0, At = CurTime() }
	U:Die()
	Reply(Ply, "[PB-debug] killed unit " .. U.Id)
	return true
end, true)

Command("pb_debug_recycle", "<id|look>", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	U:Recycle()
	Reply(Ply, "[PB-debug] recycled unit " .. U.Id)
	return true
end, true)

Command("pb_debug_teleport", "<id|look> [x y z]", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	local To
	if Args[4] then
		local X, Y, Z = D.ParseNumber(Args[2], -65536, 65536), D.ParseNumber(Args[3], -65536, 65536), D.ParseNumber(Args[4], -65536, 65536)
		if not (X and Y and Z) then Reply(Ply, "[PB-debug] x y z must be numbers within the map") return end
		To = Vector(X, Y, Z)
	else
		To = AimPos(Ply)
		if not To then Reply(Ply, "[PB-debug] from the console give x y z") return end
	end
	if not IsValid(U.Baseplate) then Reply(Ply, "[PB-debug] unit has no baseplate") return end
	local Delta = To + Vector(0, 0, 60) - U.Baseplate:GetPos()
	for _, E in ipairs(U.Ents or {}) do
		if IsValid(E) and not IsValid(E:GetParent()) then
			E:SetPos(E:GetPos() + Delta)
			local Phys = E:GetPhysicsObject()
			if IsValid(Phys) then Phys:SetVelocityInstantaneous(vector_origin) Phys:Wake() end
		end
	end
	U.ProgPos, U.ProgT = nil, nil
	Safe(U.Repath, U)
	Reply(Ply, "[PB-debug] moved unit " .. U.Id .. " to " .. table.concat(XY(To), " "))
	return true
end, true)

Command("pb_debug_order", "<id|look> <capture|defend|attack|retreat|hold> [zone name|here]", function(Ply, Args)
	local U, Err = FindUnit(Ply, Args[1])
	if not U then Reply(Ply, "[PB-debug] " .. Err) return end
	local Type = tostring(Args[2] or ""):lower()
	if not D.OrderTypes[Type] then Reply(Ply, "[PB-debug] order type must be capture, defend, attack, retreat or hold") return end
	local Where, Zone = tostring(Args[3] or ""):lower(), nil
	local Pos = (Type == "retreat" or Type == "hold") and (Type == "retreat" and IsValid(U.Base) and U.Base:GetPos() or U.Pos) or nil
	if Where == "here" then Pos = AimPos(Ply) end
	if Where ~= "" and Where ~= "here" then
		for _, Z in ipairs(Safe(PB.Zones.All) or {}) do
			if tostring(Safe(Z.GetZoneName, Z)):lower() == Where then Zone, Pos = Z, Z:GetPos() end
		end
		if not Zone then Reply(Ply, "[PB-debug] no zone named '" .. Where .. "'") return end
	end
	if not Pos then Reply(Ply, "[PB-debug] give a zone name or 'here' for " .. Type) return end
	U:SetOrder({ Type = Type, Zone = Zone, Pos = Pos })
	Reply(Ply, fmt("[PB-debug] unit %d ordered to %s %s (the commander may reassign it at its next plan)", U.Id, Type, Zone and Where or table.concat(XY(Pos), " ")))
	return true
end, true)

Command("pb_debug_pause", "<base> [0|1]", function(Ply, Args)
	local B, Err = FindBase(Args[1])
	if not B then Reply(Ply, "[PB-debug] " .. Err) return end
	local Active = not Safe(B.GetBaseActive, B)
	if Args[2] then Active = Args[2] == "0" end
	B:SetBaseActive(Active)
	Reply(Ply, fmt("[PB-debug] base '%s' is now %s (production and planning; live units keep their last orders)", tostring(Dbg.BaseName(B)), Active and "ACTIVE" or "PAUSED"))
	return true
end, true)

Command("pb_debug_spawn", "<base> <library id|name words>", function(Ply, Args)
	local B, Err = FindBase(Args[1])
	if not B then Reply(Ply, "[PB-debug] " .. Err) return end
	local Want = tostring(table.concat(Args, " ", 2)):lower()
	local Pick
	for Id, E in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if Want ~= "" and (tostring(Id):lower() == Want or tostring(E.Name or ""):lower():find(Want, 1, true)) then Pick = E break end
	end
	if not Pick then Reply(Ply, "[PB-debug] no library entry matches '" .. Want .. "'") return end
	if #PB.Vehicles.Queue >= 8 then Reply(Ply, "[PB-debug] paste queue is full (8); wait") return end
	local S = B.PBState
	PB.Vehicles.Enqueue({ Base = B, Entry = Pick, Yaw = B:GetAngles().y,
		OnSpawned = function(List, Controllers)
			if S and S.Stats then S.Stats.Spawned = (S.Stats.Spawned or 0) + 1 end
			PB.Units.Create(B, Pick, List, Controllers)
		end,
		OnFail = function(E) Log("spawn", nil, B, "debug spawn of " .. tostring(Pick.Name) .. " failed: " .. tostring(E)) MsgN("[PB-debug] spawn failed: " .. tostring(E)) end })
	Reply(Ply, fmt("[PB-debug] queued '%s' for base '%s' (pastes respect pb_spawn_interval; free of charge)", tostring(Pick.Name), tostring(Dbg.BaseName(B))))
	return true
end, true)

-- Mobility course ---------------------------------------------------------------------------------------------------
-- A repeatable drive test: N copies of one dupe from a paused base to one zone, each scored (arrival time, stalls, water
-- escapes, recycled or killed), summarised and written to data/pb_live/course.json. Same dupe, base and goal every run,
-- so two runs differ by the code (and the learned route and choke memory, which the report lists), not by the vehicle
-- mix a war buys. The base is paused for the run (no purchases or reassignments) and restored after.
local COURSE_TIMEOUT = 600
hook.Add("PB_UnitRecycled", "PB_DebugCourse", function(U) U.CourseRecycled = true end)
-- The course order is given when the vehicle is ready (activated, drive self-test started), as the commander does: an
-- order set at creation was lost, and a paused base never re-orders (live: test tanks waited for a route forever).
hook.Add("PB_UnitReady", "PB_DebugCourse", function(U)
	local C = Dbg.Course
	if not C then return end
	for _, R in ipairs(C.Runs) do
		if R.U == U and not R.Ordered then
			R.Ordered, R.T0 = true, CurTime()
			U:SetOrder({ Type = "capture", Zone = C.Zone, Pos = C.Zone:GetPos() })
		end
	end
end)

--- One scoring pass over a course (also the test seam): marks each entry arrived, recycled, killed or timed out; true
--- once every queued vehicle is accounted for.
function Dbg.CourseStep(C, Now)
	local Open = C.N - C.Failed - #C.Runs
	for _, R in ipairs(C.Runs) do
		local U = R.U
		if not R.Result then
			R.Stalls, R.Water = U.StuckTotal or 0, U.WaterEsc or 0
			if U.Alive and U.Arrived and R.Ordered then R.Result, R.T = "arrived", Now - R.T0
			elseif not U.Alive then R.Result, R.T = U.CourseRecycled and "recycled" or "killed", Now - R.T0
			elseif Now - R.T0 > COURSE_TIMEOUT then R.Result, R.T = "timeout", Now - R.T0 end
		end
		if not R.Result then Open = Open + 1 end
	end
	return Open <= 0 or Now - C.Start > COURSE_TIMEOUT + 300
end

--- The summary of a finished (or stopped) course, as one table.
function Dbg.CourseSummary(C)
	local Out = { Dupe = C.Name, Base = C.BaseName, Zone = C.ZoneName, N = C.N, Failed = C.Failed, Arrived = 0, Stalls = 0, Water = 0,
		Recycled = 0, Killed = 0, Timeout = 0, Times = {}, Learned = C.Learned }
	for _, R in ipairs(C.Runs) do
		Out.Stalls, Out.Water = Out.Stalls + (R.Stalls or 0), Out.Water + (R.Water or 0)
		if R.Result == "arrived" then Out.Arrived = Out.Arrived + 1 Out.Times[#Out.Times + 1] = math.floor(R.T)
		elseif R.Result == "recycled" then Out.Recycled = Out.Recycled + 1
		elseif R.Result == "killed" then Out.Killed = Out.Killed + 1
		else Out.Timeout = Out.Timeout + 1 end
	end
	table.sort(Out.Times)
	Out.MedianS = Out.Times[math.max(1, math.ceil(#Out.Times / 2))]
	return Out
end

local function CourseEnd(C, Why)
	local S = Dbg.CourseSummary(C)
	S.Ended = Why
	if IsValid(C.Base) then C.Base:SetBaseActive(C.WasActive) end
	Dbg.Course = nil
	file.CreateDir("pb_live")
	file.Write("pb_live/course.json", util.TableToJSON(S, true))
	MsgN(fmt("[PB-course] %s x%d to %s (%s): arrived %d (median %s s), stalls %d, water escapes %d, recycled %d, killed %d, timeout %d, spawn failed %d",
		S.Dupe, S.N, S.Zone, Why, S.Arrived, tostring(S.MedianS or "-"), S.Stalls, S.Water, S.Recycled, S.Killed, S.Timeout, S.Failed))
end

PB.Sched.Every("debug_course", 1, function(Now)
	local C = Dbg.Course
	if C and Dbg.CourseStep(C, Now) then CourseEnd(C, "done") end
end)

Command("pb_debug_course", "<base> <zone> <count 1-8> <library id|name words>", function(Ply, Args)
	if Dbg.Course then Reply(Ply, "[PB-debug] a course is running; pb_debug_course_stop ends it") return end
	local B, Err = FindBase(Args[1])
	if not B then Reply(Ply, "[PB-debug] " .. Err) return end
	local Zone
	for _, Z in ipairs(Safe(PB.Zones.All) or {}) do
		if tostring(Safe(Z.GetZoneName, Z)):lower() == tostring(Args[2] or ""):lower() then Zone = Z end
	end
	if not Zone then Reply(Ply, "[PB-debug] no zone named '" .. tostring(Args[2]) .. "'") return end
	local N = D.ParseNumber(Args[3], 1, 8)
	if not N then Reply(Ply, "[PB-debug] count must be 1-8") return end
	N = math.floor(N)
	local Want = tostring(table.concat(Args, " ", 4)):lower()
	local Pick
	for Id, E in pairs(PB.Vehicles and PB.Vehicles.Library or {}) do
		if Want ~= "" and (tostring(Id):lower() == Want or tostring(E.Name or ""):lower():find(Want, 1, true)) then Pick = E break end
	end
	if not Pick then Reply(Ply, "[PB-debug] no library entry matches '" .. Want .. "'") return end
	if #PB.Vehicles.Queue + N > 8 then Reply(Ply, "[PB-debug] paste queue too full for " .. N .. "; wait") return end
	local Learned = 0
	for _ in pairs(PB.Units.Route and PB.Units.Route.Stats or {}) do Learned = Learned + 1 end
	local C = { Base = B, BaseName = tostring(Dbg.BaseName(B)), WasActive = Safe(B.GetBaseActive, B), ZoneName = tostring(Args[2]), Name = tostring(Pick.Name), Zone = Zone,
		N = N, Failed = 0, Runs = {}, Start = CurTime(), Learned = { RouteContexts = Learned } }
	Dbg.Course = C
	B:SetBaseActive(false)
	for _ = 1, N do
		PB.Vehicles.Enqueue({ Base = B, Entry = Pick, Yaw = B:GetAngles().y,
			OnSpawned = function(List, Controllers)
				local U = PB.Units.Create(B, Pick, List, Controllers)
				if U and Dbg.Course == C then C.Runs[#C.Runs + 1] = { U = U, T0 = CurTime() } end -- ordered when ready
			end,
			OnFail = function() if Dbg.Course == C then C.Failed = C.Failed + 1 end end })
	end
	Reply(Ply, fmt("[PB-debug] course: %d x '%s' from '%s' to '%s'; base paused until done (timeout %d s); result in data/pb_live/course.json",
		N, C.Name, C.BaseName, C.ZoneName, COURSE_TIMEOUT))
	return true
end, true)

Command("pb_debug_course_stop", "", function(Ply)
	if not Dbg.Course then Reply(Ply, "[PB-debug] no course is running") return end
	CourseEnd(Dbg.Course, "stopped")
	return true
end, true)

Command("pb_debug_timescale", "<0.1-4>", function(Ply, Args)
	local S, Err = D.ParseNumber(Args[1], 0.1, 4)
	if not S then Reply(Ply, "[PB-debug] timescale " .. Err) return end
	game.SetTimeScale(S)
	Reply(Ply, fmt("[PB-debug] timescale %.2f (pb_debug_timescale 1 to restore)", S))
	return true
end, true)

Dbg.Command, Dbg.Reply, Dbg.FindUnit = Command, Reply, FindUnit

-- `pb_debug` is the short name for the status command (the old pb_debug draw convar is now pb_debug_draw).
do
	local Table = concommand.GetTable and concommand.GetTable()
	local Status = Table and Table.pb_debug_status
	if Status then concommand.Add("pb_debug", Status, nil, "PB debug status (same as pb_debug_status)") end
end
