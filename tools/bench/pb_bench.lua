-- PB cost bench (docs/BENCH.md). Runs PB's real server code (scheduler, units, brains, ambience) on a counting mock
-- engine and reports, per scenario and army size: PB's own Lua time per tick (mock overhead removed), engine calls,
-- userdata created (what LuaJIT's atomic GC phase walks), Lua table garbage, modelled ACF work PB's state controls,
-- held memory per unit, and the growth exponent between sizes (the empirical complexity).
--
--   luajit tools/bench/pb_bench.lua [--root <pb checkout>] [--sizes 2,4,8,16] [--only park,travel] [--json out.json]
local Args = { ... }
local Opt = { root = nil, sizes = { 2, 4, 8, 16 }, only = nil, json = nil, seconds = 30 }
for I = 1, #Args do
	local A, B = Args[I], Args[I + 1]
	if A == "--root" then Opt.root = B
	elseif A == "--sizes" then Opt.sizes = {} for X in B:gmatch("%d+") do Opt.sizes[#Opt.sizes + 1] = tonumber(X) end
	elseif A == "--only" then Opt.only = {} for X in B:gmatch("[^,]+") do Opt.only[X] = true end
	elseif A == "--json" then Opt.json = B
	elseif A == "--seconds" then Opt.seconds = tonumber(B) end
end
local Here = (arg and arg[0] or "tools/bench/pb_bench.lua"):gsub("pb_bench%.lua$", "")
local Root = Opt.root or (Here .. "../../")
if Root:sub(-1) ~= "/" and Root:sub(-1) ~= "\\" then Root = Root .. "/" end
local Clock = os.clock

-- One fresh PB per run: every scenario and size starts from scratch -----------------------------------------------------
local function LoadPB(Cfg)
	local M = assert(loadfile(Here .. "mock.lua"))()
	local W = assert(loadfile(Here .. "world.lua"))(M)
	PB = {}
	dofile(Root .. "lua/pb/sh_config.lua")
	M.SetCV("pb_budget_ms", 50) -- the bench measures everything PB would do; the real budget would only defer it
	for K, X in pairs(Cfg.CV or {}) do M.SetCV(K, X) end
	for _, F in ipairs({ "sv_acf_compat.lua", "sv_scheduler.lua", "sv_adapt.lua", "sv_brain.lua" }) do dofile(Root .. "lua/pb/" .. F) end
	PB.BasesHostile = function(A, B) return A ~= B end
	PB.PlayerHostileTo = function() return false end
	PB.InSafeZone = function() return false end
	PB.InAnySafeZone = function() return false end
	PB.ActiveBases = function() return {} end
	PB.CanEdit = function() return true end
	local Route = function(U, From, To, _, Cb)
		-- a straight route with a waypoint every 1500 u (what a lane route through open ground looks like)
		local Out, D = {}, To - From
		local N = math.max(1, math.floor(D:Length() / 1500))
		for I = 1, N do Out[I] = From + D * (I / N) end
		Cb(Out, "lane")
	end
	PB.Nav = { Modes = { "std", "wide", "alt" }, Request = Route, MarkBad = function() end }
	PB.VNav = { Ready = true, Request = Route, NeedClass = function() return 1 end, Drove = function() end, Wedged = function() end, Step = 160 }
	PB.Vehicles = { Cache = {}, Role = function() return "MBT" end, Power = function() return 1 end, Price = function() return 50 end,
		Profile = function() end, DriveReport = function() end, RemoveEnts = function(L) for _, E in ipairs(L) do E.Valid = false end end }
	pcall(dofile, Root .. "lua/pb/sv_grid.lua") -- absent in older checkouts (A/B runs)
	dofile(Root .. "lua/pb/sv_unit.lua")
	local AmbOk = pcall(dofile, Root .. "lua/pb/sv_ambience.lua")
	return M, W, AmbOk
end

-- Mock overhead: what one counted call / one counted userdata costs here, to subtract from PB's measured time.
local function Calibrate(M)
	local E = M.Ent("prop_physics", { px = 1, py = 2, pz = 3 })
	local N = 400000
	local T0 = Clock()
	for _ = 1, N do E:GetPos() end
	local PerGetPos = (Clock() - T0) / N
	T0 = Clock()
	for _ = 1, N do E:GetClass() end
	local PerCall = (Clock() - T0) / N
	local Before = collectgarbage("count")
	collectgarbage("stop")
	for _ = 1, 20000 do local _ = M.V(1, 2, 3) end
	local VecKB = (collectgarbage("count") - Before) / 20000
	collectgarbage("restart")
	collectgarbage("collect")
	M.Reset()
	return { Call = PerCall, UD = math.max(PerGetPos - PerCall, 0), VecKB = VecKB }
end

-- Scenarios ---------------------------------------------------------------------------------------------------------------
-- Two armies (sides A and B) of N/2 vehicles each, one human somewhere. Orders are given once all are active.
local SCEN = {
	park = { Doc = "both armies hold their ground, far apart (nothing to do)", Gap = 30000, Order = "hold", HumanAt = { 0, 60000 } },
	park_awake = { Doc = "as park, dormancy off (pb_unit_sleep 0): the cost dormancy removes", Gap = 30000, Order = "hold",
		HumanAt = { 0, 60000 }, CV = { pb_unit_sleep = 0 } },
	travel = { Doc = "both armies drive 20000 u to goals, never meeting, human far away", Gap = 30000, Order = "travel", HumanAt = { 0, 60000 }, Settle = 8 },
	travel_ghost = { Doc = "as travel, ghost travel on (pb_ghost_travel 1)", Gap = 30000, Order = "travel", HumanAt = { 0, 60000 },
		CV = { pb_ghost_travel = 1 }, Settle = 8 },
	fight = { Doc = "armies 3000 u apart hold and fire at each other", Gap = 3000, Order = "hold", HumanAt = { 0, 60000 } },
}
local ORDER = { "park", "park_awake", "travel", "travel_ghost", "fight" }

local function Run(Name, Sc, N)
	local M, W, AmbOk = LoadPB(Sc)
	local Cost = Calibrate(M)
	M.Human(Sc.HumanAt[1], Sc.HumanAt[2])
	local Units = PB.Units
	local Bases = {
		A = M.Ent("pb_base", { px = 0, py = 0, Faction = "A", PBState = { Stats = { Lost = 0, Kills = 0 } } }),
		B = M.Ent("pb_base", { px = 0, py = Sc.Gap, Faction = "B", PBState = { Stats = { Lost = 0, Kills = 0 } } }),
	}
	-- World first, then measure what PB itself holds once its units exist.
	local Built = {}
	for I = 1, N do
		local Side = I % 2 == 1 and "A" or "B"
		local K = math.floor((I - 1) / 2)
		local Y = Side == "A" and 0 or Sc.Gap
		local Ents, Ctrl = W.Vehicle(K * 600, Y, Side == "A" and 90 or -90, { Free = 9, Parts = 100 })
		Built[#Built + 1] = { Side = Side, Ents = Ents, Ctrl = Ctrl }
	end
	collectgarbage("collect")
	collectgarbage("collect")
	local WorldKB = collectgarbage("count")
	for I, B in ipairs(Built) do
		local Entry = { ID = "bench" .. I, Name = "Bench" .. I, Profile = { When = os.time() } }
		PB.Vehicles.Cache[Entry.ID] = { Footprint = 150, HalfW = 80 }
		Units.Create(Bases[B.Side], Entry, B.Ents, { B.Ctrl })
	end
	local Dt = 1 / 66
	local Tick = M.Hooks.Tick and M.Hooks.Tick.PB_Scheduler
	local function Step()
		M.Now = M.Now + Dt
		W.Step(Dt)
		M.RunTimers()
		Tick()
	end
	-- Warm up: activation (3 s apart per base), drive self-test, then the scenario's orders.
	local ActiveBy = 3.5 * N / 2 + 8
	while M.Now < ActiveBy do Step() end
	for _, U in ipairs(Units.List) do
		local P = U.Pos or Vector()
		if Sc.Order == "travel" then U:SetOrder({ Type = "capture", Pos = Vector(P.x + 20000, P.y, 0) })
		else U:SetOrder({ Type = "defend", Pos = Vector(P.x, P.y, 0) }) end
	end
	local Settle = M.Now + (Sc.Settle or 25) -- holding: long enough to settle (or sleep); travelling: mid-route
	while M.Now < Settle do Step() end
	collectgarbage("collect")
	collectgarbage("collect")
	local HeldKB = (collectgarbage("count") - WorldKB) / N
	-- Measured window.
	M.Reset()
	local Ticks, PBTime = 0, 0
	collectgarbage("collect")
	collectgarbage("stop")
	local KB0 = collectgarbage("count")
	local Stop = M.Now + Opt.seconds
	while M.Now < Stop do
		M.Now = M.Now + Dt
		W.Step(Dt)
		M.RunTimers()
		local T0 = Clock()
		Tick()
		PBTime = PBTime + (Clock() - T0)
		Ticks = Ticks + 1
	end
	local KB = collectgarbage("count") - KB0
	collectgarbage("restart")
	collectgarbage("collect")
	-- Split counts: PB's own (inside the scheduler) vs modelled ACF per-tick work (outside it).
	local Calls, UDs, ACF = 0, 0, 0
	local Top = {}
	for K, X in pairs(M.Calls) do
		if K:sub(1, 4) == "acf." then ACF = ACF + X else Calls = Calls + X end
		Top[#Top + 1] = { K, X }
	end
	table.sort(Top, function(X, Y) return X[2] > Y[2] end)
	local SlewAngles = (M.Calls["acf.TurretSlew"] or 0) * 5
	for _, X in pairs(M.UD) do UDs = UDs + X end
	local PBud = UDs - SlewAngles
	local Mock = Calls * Cost.Call + PBud * Cost.UD
	local Lua = math.max(PBTime - Mock, 0)
	local TableKB = math.max(KB - UDs * Cost.VecKB, 0)
	local Dormant, Ghost, Alive = 0, 0, 0
	for _, U in ipairs(Units.List) do
		if U.Alive then Alive = Alive + 1 end
		if U.Dormant then Dormant = Dormant + 1 end
		if U.Ghost then Ghost = Ghost + 1 end
	end
	local R = {
		Scenario = Name, N = N, Ticks = Ticks, Alive = Alive, Dormant = Dormant, Ghost = Ghost,
		LuaUsPerTick = Lua / Ticks * 1e6, RawUsPerTick = PBTime / Ticks * 1e6,
		CallsPerTick = Calls / Ticks, UDPerTick = PBud / Ticks, TableKBps = TableKB / Opt.seconds,
		ACFCallsPerTick = ACF / Ticks, ACFUDPerTick = SlewAngles / Ticks, HeldKBPerUnit = HeldKB,
		Traces = ((M.Calls["util.TraceLine"] or 0) + (M.Calls["util.TraceHull"] or 0)) / Ticks,
		AIO = ((M.Calls.ProcessTurrets or 0) + (M.Calls.ProcessGuns or 0) + (M.Calls.ProcessDrivetrain or 0)) / Ticks,
		Shots = (M.Calls["acf.Shoot"] or 0), Top = {},
	}
	for I = 1, math.min(8, #Top) do R.Top[I] = Top[I][1] .. "=" .. string.format("%.1f", Top[I][2] / Ticks) end
	return R
end

-- Report -------------------------------------------------------------------------------------------------------------------
local Results = {}
local function Exp(A, B, F)
	local X, Y = A[F], B[F]
	if X <= 1e-9 or Y <= 1e-9 then return "-" end
	return string.format("%.2f", math.log(Y / X) / math.log(B.N / A.N))
end
io.write(string.format("PB bench  root=%s  window=%ds/size  (per tick at 66 Hz; Lua = PB's own, mock overhead removed)\n", Root, Opt.seconds))
for _, Name in ipairs(ORDER) do
	if not Opt.only or Opt.only[Name] then
		local Sc = SCEN[Name]
		io.write(string.format("\n%s: %s\n", Name, Sc.Doc))
		io.write(string.format("%5s %9s %8s %8s %7s %7s %8s %8s %9s %8s %6s\n", "N", "Lua us", "calls", "userdata", "traces", "AIO",
			"tblKB/s", "ACFcall", "ACFud", "heldKB/u", "sleep"))
		local Rows = {}
		for _, N in ipairs(Opt.sizes) do
			local Ok, R = pcall(Run, Name, Sc, N)
			if not Ok then io.write(string.format("%5d  ERROR %s\n", N, tostring(R))) else
				Rows[#Rows + 1] = R
				Results[#Results + 1] = R
				io.write(string.format("%5d %9.1f %8.1f %8.1f %7.2f %7.2f %8.1f %8.2f %9.1f %8.1f %3d/%-3d\n", N, R.LuaUsPerTick, R.CallsPerTick,
					R.UDPerTick, R.Traces, R.AIO, R.TableKBps, R.ACFCallsPerTick, R.ACFUDPerTick, R.HeldKBPerUnit, R.Dormant, R.Alive))
			end
		end
		if #Rows >= 2 then
			local A, B = Rows[1], Rows[#Rows]
			io.write(string.format("  growth exponent N=%d..%d (1 = linear, 2 = quadratic): Lua %s, calls %s, userdata %s, traces %s\n",
				A.N, B.N, Exp(A, B, "LuaUsPerTick"), Exp(A, B, "CallsPerTick"), Exp(A, B, "UDPerTick"), Exp(A, B, "Traces")))
			io.write("  top calls/tick at N=" .. B.N .. ": " .. table.concat(B.Top, " ") .. "\n")
		end
	end
end
if Opt.json then
	local F = assert(io.open(Opt.json, "w"))
	local function J(V2)
		if type(V2) == "table" then
			local Parts, IsArr = {}, #V2 > 0
			if IsArr then for _, X in ipairs(V2) do Parts[#Parts + 1] = J(X) end return "[" .. table.concat(Parts, ",") .. "]" end
			for K, X in pairs(V2) do Parts[#Parts + 1] = string.format("%q:%s", K, J(X)) end
			return "{" .. table.concat(Parts, ",") .. "}"
		elseif type(V2) == "string" then return string.format("%q", V2)
		elseif type(V2) == "number" then return string.format("%.4f", V2) end
		return tostring(V2)
	end
	F:write(J(Results))
	F:close()
end
