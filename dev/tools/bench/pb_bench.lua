-- PB cost bench (dev/docs/BENCH.md). Runs PB's real server code (scheduler, units, brains, ambience) on a counting mock
-- engine and reports, per scenario and army size: PB's own Lua time per tick (mock overhead removed), engine calls,
-- userdata created (what LuaJIT's atomic GC phase walks), Lua table garbage, modelled ACF work PB's state controls,
-- held memory per unit, and the growth exponent between sizes (the empirical complexity).
--
--   luajit dev/tools/bench/pb_bench.lua [--root <pb checkout>] [--sizes 2,4,8,16] [--only park,travel] [--json out.json]
local Args = { ... }
local Opt = { root = nil, sizes = { 2, 4, 8, 16 }, soldiers = { 6, 12, 24, 48 }, only = nil, json = nil, seconds = 30 }
for I = 1, #Args do
	local A, B = Args[I], Args[I + 1]
	if A == "--root" then Opt.root = B
	elseif A == "--sizes" then Opt.sizes = {} for X in B:gmatch("%d+") do Opt.sizes[#Opt.sizes + 1] = tonumber(X) end
	elseif A == "--only" then Opt.only = {} for X in B:gmatch("[^,]+") do Opt.only[X] = true end
	elseif A == "--json" then Opt.json = B
	elseif A == "--seconds" then Opt.seconds = tonumber(B)
	elseif A == "--allocprof" then Opt.allocprof = true
	elseif A == "--calib" then Opt.calib = B
	elseif A == "--soldiers" then Opt.soldiers = {} for X in B:gmatch("%d+") do Opt.soldiers[#Opt.soldiers + 1] = tonumber(X) end
	elseif A == "--repeat" then Opt.rep = math.max(1, tonumber(B) or 1) end
end
-- --repeat R: each size runs R times and the run with the least Lua time is reported. On a busy machine (other programs,
-- a hybrid CPU's slow cores) the same counted work timed 116-670 us; the fastest run carries the least interference.
-- The counted columns (calls, userdata, traces) are the same in every run.
local function Best(fn, ...)
	local best
	for _ = 1, Opt.rep or 1 do
		local ok, r = pcall(fn, ...)
		if not ok then return false, r end
		if not best or r.LuaUsPerTick < best.LuaUsPerTick then best = r end
	end
	return true, best
end
local Here = (arg and arg[0] or "dev/tools/bench/pb_bench.lua"):gsub("pb_bench%.lua$", "")
local Root = Opt.root or (Here .. "../../../")
if Root:sub(-1) ~= "/" and Root:sub(-1) ~= "\\" then Root = Root .. "/" end
-- High-resolution clock (os.clock ticks once a millisecond on Windows): QueryPerformanceCounter through the FFI.
local Clock = os.clock
do
	local Ok, ffi = pcall(require, "ffi")
	if Ok and ffi.os == "Windows" then
		pcall(ffi.cdef, "int QueryPerformanceCounter(int64_t *c); int QueryPerformanceFrequency(int64_t *f);")
		local C, F = ffi.new("int64_t[1]"), ffi.new("int64_t[1]")
		if pcall(function() return ffi.C.QueryPerformanceFrequency(F) end) and tonumber(F[0]) > 0 then
			local Freq = tonumber(F[0])
			Clock = function() ffi.C.QueryPerformanceCounter(C) return tonumber(C[0]) / Freq end
		end
	end
end
-- Measured engine call costs from the owner's game (pb_live_report calib -> data/pb_live/calib.txt): { [call] = { Us, KB } }.
local Calib = Opt.calib and assert(loadfile(Opt.calib))() or nil
local CALIB_ALIAS = { ["Phys.GetMass"] = "Phys.GetMass", ["Phys.IsMotionEnabled"] = "Phys.IsMotionEnabled" }
local function Predict(calls, luaUs)
	if not Calib then return nil end
	local us = luaUs
	for k, x in pairs(calls) do
		local c = Calib[CALIB_ALIAS[k] or k]
		if c then us = us + x * c.Us end
	end
	return us
end

-- One fresh PB per run: every scenario and size starts from scratch -----------------------------------------------------
local function LoadPB(cfg)
	local m = assert(loadfile(Here .. "mock.lua"))()
	local w = assert(loadfile(Here .. "world.lua"))(m)
	PB = {}
	dofile(Root .. "lua/pb/sh_config.lua")
	m.SetCV("pb_budget_ms", 50) -- the bench measures everything PB would do; the real budget would only defer it
	for k, x in pairs(cfg.CV or {}) do m.SetCV(k, x) end
	for _, f in ipairs({ "sv_acf_compat.lua", "sv_scheduler.lua", "sv_adapt.lua", "sv_brain.lua" }) do dofile(Root .. "lua/pb/" .. f) end
	PB.BasesHostile = function(a, b) return a ~= b end
	PB.PlayerHostileTo = function() return false end
	PB.Friendly = function(e, base) -- the fire-veto friend check (sv_factions.lua), on the stubs above
		if not IsValid(e) then return false end
		local side = e.PB_Unit and e.PB_Unit.Base or e.PB_Squad and e.PB_Squad.Base
		if side then return not PB.BasesHostile(side, base) end
		return e:IsPlayer() == true and not PB.PlayerHostileTo(e, base)
	end
	PB.InSafeZone = function() return false end
	PB.InAnySafeZone = function() return false end
	PB.ActiveBases = function() return {} end
	PB.CanEdit = function() return true end
	local route = function(u, from, to, _, cb)
		-- a straight route with a waypoint every 1500 u (what a lane route through open ground looks like)
		local out, d = {}, to - from
		local n = math.max(1, math.floor(d:Length() / 1500))
		for i = 1, n do out[i] = from + d * (i / n) end
		cb(out, "lane")
	end
	PB.Nav = { Modes = { "std", "wide", "alt" }, Request = route, MarkBad = function() end }
	PB.VNav = { Ready = true, Request = route, NeedClass = function() return 1 end, Drove = function() end, Wedged = function() end, Step = 160 }
	PB.Vehicles = { Cache = {}, Role = function() return "MBT" end, Power = function() return 1 end, Price = function() return 50 end,
		Profile = function() end, DriveReport = function() end, RemoveEnts = function(l) for _, e in ipairs(l) do e.Valid = false end end }
	pcall(dofile, Root .. "lua/pb/sv_field.lua") -- absent in older checkouts (A/B runs)
	pcall(dofile, Root .. "lua/pb/sv_grid.lua") -- absent in older checkouts (A/B runs)
	pcall(dofile, Root .. "lua/pb/sv_route.lua") -- absent in older checkouts (A/B runs)
	dofile(Root .. "lua/pb/sv_carry.lua")
	dofile(Root .. "lua/pb/sv_ground.lua")
	dofile(Root .. "lua/pb/sv_unit.lua")
	dofile(Root .. "lua/pb/sv_unit_spawn.lua")
	dofile(Root .. "lua/pb/sv_unit_dormancy.lua")
	dofile(Root .. "lua/pb/sv_unit_render.lua")
	dofile(Root .. "lua/pb/sv_unit_sense.lua")
	dofile(Root .. "lua/pb/sv_unit_drive.lua")
	if not PB.NetCheck then dofile(Root .. "lua/pb/sv_netcheck.lua") end
	dofile(Root .. "lua/pb/sv_unit_route.lua")
	dofile(Root .. "lua/pb/sv_unit_tactics.lua")
	dofile(Root .. "lua/pb/sv_unit_health.lua")
	dofile(Root .. "lua/pb/sv_unit_stall.lua")
	pcall(dofile, Root .. "lua/pb/sv_fakedrive.lua") -- absent in older checkouts (A/B runs)
	local ambOk = pcall(dofile, Root .. "lua/pb/sv_ambience.lua")
	return m, w, ambOk
end

-- Mock overhead: what one counted call / one counted userdata costs here, to subtract from PB's measured time.
local function Calibrate(m)
	local e = m.Ent("prop_physics", { px = 1, py = 2, pz = 3 })
	local n = 400000
	local t0 = Clock()
	for _ = 1, n do e:GetPos() end
	local perGetPos = (Clock() - t0) / n
	t0 = Clock()
	for _ = 1, n do e:GetClass() end
	local perCall = (Clock() - t0) / n
	local before = collectgarbage("count")
	collectgarbage("stop")
	for _ = 1, 20000 do local _ = m.V(1, 2, 3) end
	local vecKB = (collectgarbage("count") - before) / 20000
	collectgarbage("restart")
	collectgarbage("collect")
	m.Reset()
	return { Call = perCall, UD = math.max(perGetPos - perCall, 0), VecKB = vecKB }
end

-- Scenarios ---------------------------------------------------------------------------------------------------------------
-- Two armies (sides A and B) of N/2 vehicles each, one human somewhere. Orders are given once all are active.
-- FAR_GAP / FAR_HUMAN: out of sight. A vehicle with a real gun engages at any range it can see (Unit:EngageRange: the map size, 60000
-- on the boundless mock world) and the mock has no cover, so armies 30000 apart stayed locked on each other and park
-- measured a standoff (no unit ever slept) instead of nothing to do.
local FAR_GAP, FAR_HUMAN = 90000, { 0, -90000 }
local SCEN = {
	park = { Doc = "both armies hold their ground, far apart (nothing to do)", Gap = FAR_GAP, Order = "hold", HumanAt = FAR_HUMAN },
	park_awake = { Doc = "as park, dormancy off (pb_unit_sleep 0): the cost dormancy removes", Gap = FAR_GAP, Order = "hold",
		HumanAt = FAR_HUMAN, CV = { pb_unit_sleep = 0 } },
	travel = { Doc = "both armies drive 20000 u to goals, never meeting, human far away", Gap = FAR_GAP, Order = "travel", HumanAt = FAR_HUMAN, Settle = 8 },
	travel_ghost = { Doc = "as travel, ghost travel on (pb_ghost_travel 1)", Gap = FAR_GAP, Order = "travel", HumanAt = FAR_HUMAN,
		CV = { pb_ghost_travel = 1 }, Settle = 8 },
	travel_fake = { Doc = "as travel, faked drive on (pb_fake_drive 1): PB moves the vehicles, no physics", Gap = FAR_GAP, Order = "travel",
		HumanAt = FAR_HUMAN, CV = { pb_fake_drive = 1 }, Settle = 8 },
	fight = { Doc = "armies 3000 u apart hold and fire at each other", Gap = 3000, Order = "hold", HumanAt = FAR_HUMAN },
}
local ORDER = { "park", "park_awake", "travel", "travel_ghost", "travel_fake", "fight" }

local function Run(name, sc, n)
	local m, w, ambOk = LoadPB(sc)
	local cost = Calibrate(m)
	m.Human(sc.HumanAt[1], sc.HumanAt[2])
	local units = PB.Units
	local bases = {
		A = m.Ent("pb_base", { px = 0, py = 0, Faction = "A", PBState = { Stats = { Lost = 0, Kills = 0 } } }),
		B = m.Ent("pb_base", { px = 0, py = sc.Gap, Faction = "B", PBState = { Stats = { Lost = 0, Kills = 0 } } }),
	}
	-- World first, then measure what PB itself holds once its units exist.
	local built = {}
	for i = 1, n do
		local side = i % 2 == 1 and "A" or "B"
		local k = math.floor((i - 1) / 2)
		local y = side == "A" and 0 or sc.Gap
		local entList, ctrl = w.Vehicle(k * 600, y, side == "A" and 90 or -90, { Free = 9, Parts = 100 })
		built[#built + 1] = { Side = side, Ents = entList, Ctrl = ctrl }
	end
	collectgarbage("collect")
	collectgarbage("collect")
	local worldKB = collectgarbage("count")
	for i, b in ipairs(built) do
		local entry = { ID = "bench" .. i, Name = "Bench" .. i, Profile = { When = os.time() } }
		PB.Vehicles.Cache[entry.ID] = { Footprint = 150, HalfW = 80 }
		units.Create(bases[b.Side], entry, b.Ents, { b.Ctrl })
	end
	local dt = 1 / 66
	local tick = m.Hooks.Tick and m.Hooks.Tick.PB_Scheduler
	local function Step()
		m.Now = m.Now + dt
		w.Step(dt)
		m.RunTimers()
		tick()
	end
	-- Warm up: activation (3 s apart per base), drive self-test, then the scenario's orders.
	local activeBy = 3.5 * n / 2 + 8
	while m.Now < activeBy do Step() end
	for _, u in ipairs(units.List) do
		local p = u.Pos or Vector()
		if sc.Order == "travel" then u:SetOrder({ Type = "capture", Pos = Vector(p.x + 20000, p.y, 0) })
		else u:SetOrder({ Type = "defend", Pos = Vector(p.x, p.y, 0) }) end
	end
	local settle = m.Now + (sc.Settle or 25) -- holding: long enough to settle (or sleep); travelling: mid-route
	while m.Now < settle do Step() end
	collectgarbage("collect")
	collectgarbage("collect")
	local heldKB = (collectgarbage("count") - worldKB) / n
	-- --allocprof: KB allocated per call of each unit method (inclusive of what it calls; GC is stopped in the window).
	local prof = {}
	if Opt.allocprof then
		for _, name in ipairs({ "Fast", "Slow", "DriveStep", "Drive", "Sense", "ComputeAim", "UpdateFire", "FriendNear", "Classify", "BreakContact",
			"CanSleep", "CanGhost", "CanSee", "Muzzle", "AIO", "WatchPoint", "Platoon", "HullDown", "TurnToFight", "ReadPose" }) do
			local orig = PB.Units.Meta[name]
			if orig then
				local p = { Name = name, N = 0, KB = 0, S = 0 } -- S: inclusive seconds (QPC), mock engine calls included
				prof[#prof + 1] = p
				PB.Units.Meta[name] = function(...)
					local k0, t0 = collectgarbage("count"), Clock()
					local a, b2 = orig(...)
					p.N, p.KB, p.S = p.N + 1, p.KB + (collectgarbage("count") - k0), p.S + (Clock() - t0)
					return a, b2
				end
			end
		end
		-- Scheduler tasks and the unit pump itself (everything else PB runs in a tick).
		local function Wrap(label, get, set)
			local orig = get()
			if not orig then return end
			local p = { Name = label, N = 0, KB = 0, S = 0 }
			prof[#prof + 1] = p
			set(function(...)
				local k0, t0 = collectgarbage("count"), Clock()
				orig(...)
				p.N, p.KB, p.S = p.N + 1, p.KB + (collectgarbage("count") - k0), p.S + (Clock() - t0)
			end)
		end
		for tName, task in pairs(PB.Sched.Tasks) do Wrap("task:" .. tName, function() return task.Fn end, function(f) task.Fn = f end) end
		Wrap("UnitPump", function() return PB.Sched.UnitPump end, function(f) PB.Sched.UnitPump = f end)
		if PB.Grid and PB.Grid.Build then Wrap("Grid.Build", function() return PB.Grid.Build end, function(f) PB.Grid.Build = f end) end
	end
	-- Measured window.
	m.Reset()
	local ticks, pbTime = 0, 0
	collectgarbage("collect")
	collectgarbage("stop")
	local kb0 = collectgarbage("count")
	local stop = m.Now + Opt.seconds
	while m.Now < stop do
		m.Now = m.Now + dt
		w.Step(dt)
		m.RunTimers()
		local t0 = Clock()
		tick()
		pbTime = pbTime + (Clock() - t0)
		ticks = ticks + 1
	end
	local kb = collectgarbage("count") - kb0
	collectgarbage("restart")
	collectgarbage("collect")
	-- Split counts: PB's own (inside the scheduler) vs modelled ACF per-tick work (outside it).
	local calls, uDs, ACF = 0, 0, 0
	local top = {}
	for k, x in pairs(m.Calls) do
		if k:sub(1, 4) == "acf." then ACF = ACF + x else calls = calls + x end
		top[#top + 1] = { k, x }
	end
	table.sort(top, function(x, y) return x[2] > y[2] end)
	local slewAngles = (m.Calls["acf.TurretSlew"] or 0) * 5
	for _, x in pairs(m.UD) do uDs = uDs + x end
	local pBud = uDs - slewAngles
	local mock = calls * cost.Call + pBud * cost.UD
	local lua = math.max(pbTime - mock, 0)
	local tableKB = math.max(kb - uDs * cost.VecKB, 0)
	local dormant, ghost, alive, moved = 0, 0, 0, 0
	for _, u in ipairs(units.List) do
		if u.Pos and u.SpawnPos then moved = moved + math.sqrt((u.Pos.x - u.SpawnPos.x) ^ 2 + (u.Pos.y - u.SpawnPos.y) ^ 2) end
		if u.Alive then alive = alive + 1 end
		if u.Dormant then dormant = dormant + 1 end
		if u.Ghost then ghost = ghost + 1 end
	end
	local r = {
		Scenario = name, N = n, Ticks = ticks, Alive = alive, Dormant = dormant, Ghost = ghost, MovedU = moved / math.max(1, #units.List),
		LuaUsPerTick = lua / ticks * 1e6, RawUsPerTick = pbTime / ticks * 1e6,
		CallsPerTick = calls / ticks, UDPerTick = pBud / ticks, TableKBps = tableKB / Opt.seconds,
		ACFCallsPerTick = ACF / ticks, ACFUDPerTick = slewAngles / ticks, HeldKBPerUnit = heldKB,
		Traces = ((m.Calls["util.TraceLine"] or 0) + (m.Calls["util.TraceHull"] or 0)) / ticks,
		AIO = ((m.Calls.ProcessTurrets or 0) + (m.Calls.ProcessGuns or 0) + (m.Calls.ProcessDrivetrain or 0)) / ticks,
		Shots = (m.Calls["acf.Shoot"] or 0), Top = {},
	}
	local perTick = {}
	for k, x in pairs(m.Calls) do if k:sub(1, 4) ~= "acf." then perTick[k] = x / ticks end end
	r.PredUsPerTick = Predict(perTick, r.LuaUsPerTick)
	for i = 1, math.min(8, #top) do r.Top[i] = top[i][1] .. "=" .. string.format("%.1f", top[i][2] / ticks) end
	if Opt.allocprof then
		table.sort(prof, function(x, y) return x.KB > y.KB end)
		r.Alloc = {}
		for _, p in ipairs(prof) do
			if p.N > 0 then r.Alloc[#r.Alloc + 1] = string.format("%s %.1f KB/s (%.0f B/call)", p.Name, p.KB / Opt.seconds, p.KB * 1024 / p.N) end
		end
		-- Time per method (inclusive, mock engine calls included; the wrappers add a little): where the tick goes.
		table.sort(prof, function(x, y) return x.S > y.S end)
		r.Time = {}
		for _, p in ipairs(prof) do
			if p.N > 0 then r.Time[#r.Time + 1] = string.format("%s %.1f us/tick (%.1f us/call, %.2f calls/tick)", p.Name, p.S / ticks * 1e6, p.S / p.N * 1e6, p.N / ticks) end
		end
	end
	return r
end

-- Soldiers (pb_soldier.lua, PB's NextBot): Think when its NextThink is due and BodyUpdate every tick, as the engine runs
-- them; movement (RunBehaviour / locomotion) is engine work and is not run. Squads of 6 per side.
local SOLDIER_SCEN = {
	soldiers_idle = { Doc = "squads out of sight of each other (4000 u apart), nobody near", Gap = 4000, HumanAt = { 0, 60000 } },
	soldiers_fight = { Doc = "squads 1500 u apart in a firefight", Gap = 1500, HumanAt = { 0, 60000 } },
	soldiers_near = { Doc = "idle squads with the player standing among them (animation runs)", Gap = 4000, HumanAt = { 0, 200 } },
}
local SOLDIER_ORDER = { "soldiers_idle", "soldiers_near", "soldiers_fight" }

local function RunSoldiers(name, sc, s)
	local m = LoadPB(sc)
	local cost = Calibrate(m)
	m.Human(sc.HumanAt[1], sc.HumanAt[2])
	for _, n in ipairs({ "SetParent", "SetMoveType", "SetSolid", "Spawn", "AddEffects", "SetColor", "Remove" }) do m.Def(n, function() end) end
	AddCSLuaFile = function() end
	ENT = {}
	dofile(Root .. "lua/entities/pb_soldier.lua")
	local SENT = ENT
	ENT = nil
	local loco = {}
	for _, n in ipairs({ "SetStepHeight", "SetJumpHeight", "SetDeathDropHeight", "SetAcceleration", "SetDeceleration", "FaceTowards",
		"Approach", "SetDesiredSpeed", "ClearStuck" }) do loco[n] = function() m.Call("loco." .. n) end end
	loco.IsStuck = function() return false end
	local meta = { __index = function(t, k) local f = SENT[k] if f ~= nil then return f end return m.EntMethods[k] end }
	local squads, all = {}, {}
	local bases = { A = m.Ent("pb_base", { Faction = "A" }), B = m.Ent("pb_base", { Faction = "B" }) }
	for i = 1, s do
		local side = i % 2 == 1 and "A" or "B"
		local k = math.floor((i - 1) / 2)
		local bot = setmetatable({ Class = "pb_soldier", Valid = true, px = (k % 6) * 80, py = side == "A" and 0 or sc.Gap, pz = 0,
			yaw = 0, HP = 50, loco = loco, PB_Base = bases[side] }, meta)
		bot:Initialize()
		all[#all + 1] = bot
		local sq = squads[math.floor((i - 1) / 12) * 2 + (side == "A" and 1 or 2)]
		if not sq then
			sq = { Base = bases[side], Members = {} }
			squads[math.floor((i - 1) / 12) * 2 + (side == "A" and 1 or 2)] = sq
		end
		sq.Members[#sq.Members + 1] = bot
		bot.PB_Squad = sq
	end
	PB.Infantry = { Squads = {} }
	for _, sq in pairs(squads) do PB.Infantry.Squads[#PB.Infantry.Squads + 1] = sq end
	local dt = 1 / 66
	local function Tick(measure)
		m.Now = m.Now + dt
		m.RunTimers()
		local t0 = Clock()
		for _, bot in ipairs(all) do
			if bot.Valid then
				if m.Now >= (bot.NextThinkAt or 0) then bot.NextThinkAt = m.Now + 1 / 66 bot:Think() end
				bot:BodyUpdate()
			end
		end
		return Clock() - t0
	end
	for _ = 1, 66 * 5 do Tick() end
	m.Reset()
	collectgarbage("collect")
	collectgarbage("stop")
	local kb0, time, ticks = collectgarbage("count"), 0, 0
	for _ = 1, 66 * Opt.seconds do time = time + Tick() ticks = ticks + 1 end
	local kb = collectgarbage("count") - kb0
	collectgarbage("restart")
	local calls, uDs = 0, 0
	local top = {}
	for k, x in pairs(m.Calls) do calls = calls + x top[#top + 1] = { k, x } end
	table.sort(top, function(x, y) return x[2] > y[2] end)
	for _, x in pairs(m.UD) do uDs = uDs + x end
	local lua = math.max(time - calls * cost.Call - uDs * cost.UD, 0)
	local thinks = m.Calls.NextThink or 0
	local r = { Scenario = name, N = s, LuaUsPerTick = lua / ticks * 1e6, CallsPerTick = calls / ticks, UDPerTick = uDs / ticks,
		Traces = ((m.Calls["util.TraceLine"] or 0) + (m.Calls["util.TraceHull"] or 0)) / ticks, AIO = 0, TableKBps = math.max(kb - uDs * cost.VecKB, 0) / Opt.seconds,
		ACFCallsPerTick = 0, ACFUDPerTick = 0, HeldKBPerUnit = 0, Dormant = 0, Alive = s, ThinksPerSec = thinks / Opt.seconds / s,
		Shots = m.Calls.FireBullets or 0, Top = {} }
	local perTick = {}
	for k, x in pairs(m.Calls) do perTick[k] = x / ticks end
	r.PredUsPerTick = Predict(perTick, r.LuaUsPerTick)
	for i = 1, math.min(8, #top) do r.Top[i] = top[i][1] .. "=" .. string.format("%.1f", top[i][2] / ticks) end
	return r
end

-- Report -------------------------------------------------------------------------------------------------------------------
local Results = {}
local function Exp(a, b, f)
	local x, y = a[f], b[f]
	if x <= 1e-9 or y <= 1e-9 then return "-" end
	return string.format("%.2f", math.log(y / x) / math.log(b.N / a.N))
end
io.write(string.format("PB bench  root=%s  window=%ds/size  (per tick at 66 Hz; Lua = PB's own, mock overhead removed)\n", Root, Opt.seconds))
if Calib then io.write("calibrated: real us per tick = PB Lua + engine calls x costs measured in the owner's game (" .. Opt.calib .. ")\n") end
for _, Name in ipairs(ORDER) do
	if not Opt.only or Opt.only[Name] then
		local Sc = SCEN[Name]
		io.write(string.format("\n%s: %s\n", Name, Sc.Doc))
		io.write(string.format("%5s %9s %8s %8s %7s %7s %8s %8s %9s %8s %6s\n", "N", "Lua us", "calls", "userdata", "traces", "AIO",
			"tblKB/s", "ACFcall", "ACFud", "heldKB/u", "sleep"))
		local Rows = {}
		for _, N in ipairs(Opt.sizes) do
			local Ok, R = Best(Run, Name, Sc, N)
			if not Ok then io.write(string.format("%5d  ERROR %s\n", N, tostring(R))) else
				Rows[#Rows + 1] = R
				Results[#Results + 1] = R
				io.write(string.format("%5d %9.1f %8.1f %8.1f %7.2f %7.2f %8.1f %8.2f %9.1f %8.1f %3d/%-3d%s\n", N, R.LuaUsPerTick, R.CallsPerTick,
					R.UDPerTick, R.Traces, R.AIO, R.TableKBps, R.ACFCallsPerTick, R.ACFUDPerTick, R.HeldKBPerUnit, R.Dormant, R.Alive,
					R.PredUsPerTick and string.format("  real~%.0fus", R.PredUsPerTick) or ""))
				io.write(string.format("      moved %.0f u per vehicle on average\n", R.MovedU or 0))
			end
		end
		if #Rows >= 2 then
			local A, B = Rows[1], Rows[#Rows]
			io.write(string.format("  growth exponent N=%d..%d (1 = linear, 2 = quadratic): Lua %s, calls %s, userdata %s, traces %s\n",
				A.N, B.N, Exp(A, B, "LuaUsPerTick"), Exp(A, B, "CallsPerTick"), Exp(A, B, "UDPerTick"), Exp(A, B, "Traces")))
			io.write("  top calls/tick at N=" .. B.N .. ": " .. table.concat(B.Top, " ") .. "\n")
		end
		local Last = Rows[#Rows]
		if Last and Last.Alloc then io.write("  allocation (inclusive) at N=" .. Last.N .. ": " .. table.concat(Last.Alloc, ", ") .. "\n") end
		if Last and Last.Time then io.write("  time (inclusive) at N=" .. Last.N .. ":\n    " .. table.concat(Last.Time, "\n    ") .. "\n") end
	end
end
for _, Name in ipairs(SOLDIER_ORDER) do
	if not Opt.only or Opt.only[Name] then
		local Sc = SOLDIER_SCEN[Name]
		io.write(string.format("\n%s: %s\n", Name, Sc.Doc))
		io.write(string.format("%5s %9s %8s %8s %7s %8s %10s %7s\n", "S", "Lua us", "calls", "userdata", "traces", "tblKB/s", "thinks/s/bot", "shots"))
		local Rows = {}
		for _, S in ipairs(Opt.soldiers) do
			local Ok, R = Best(RunSoldiers, Name, Sc, S)
			if not Ok then io.write(string.format("%5d  ERROR %s\n", S, tostring(R))) else
				Rows[#Rows + 1] = R
				Results[#Results + 1] = R
				io.write(string.format("%5d %9.1f %8.1f %8.1f %7.2f %8.1f %10.1f %7d%s\n", S, R.LuaUsPerTick, R.CallsPerTick, R.UDPerTick, R.Traces,
					R.TableKBps, R.ThinksPerSec, R.Shots, R.PredUsPerTick and string.format("  real~%.0fus", R.PredUsPerTick) or ""))
			end
		end
		if #Rows >= 2 then
			local A, B = Rows[1], Rows[#Rows]
			io.write(string.format("  growth exponent S=%d..%d: Lua %s, calls %s, userdata %s, traces %s\n", A.N, B.N, Exp(A, B, "LuaUsPerTick"),
				Exp(A, B, "CallsPerTick"), Exp(A, B, "UDPerTick"), Exp(A, B, "Traces")))
			io.write("  top calls/tick at S=" .. B.N .. ": " .. table.concat(B.Top, " ") .. "\n")
		end
	end
end
if Opt.json then
	local F = assert(io.open(Opt.json, "w"))
	local function J(v2)
		if type(v2) == "table" then
			local parts, isArr = {}, #v2 > 0
			if isArr then for _, x in ipairs(v2) do parts[#parts + 1] = J(x) end return "[" .. table.concat(parts, ",") .. "]" end
			for k, x in pairs(v2) do parts[#parts + 1] = string.format("%q:%s", k, J(x)) end
			return "{" .. table.concat(parts, ",") .. "}"
		elseif type(v2) == "string" then return string.format("%q", v2)
		elseif type(v2) == "number" then return string.format("%.4f", v2) end
		return tostring(v2)
	end
	F:write(J(Results))
	F:close()
end
