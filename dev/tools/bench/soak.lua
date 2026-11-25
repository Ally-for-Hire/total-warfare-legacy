-- Heap soak (STATE P5, dev/docs/BENCH.md): does PB's own retained memory creep? PB's real server code fights in the bench world
-- for many simulated minutes (vehicles die and are replaced so lifecycles turn over); after a full collect every minute
-- the Lua heap is sampled. A leak shows as a steady slope; bounded buffers flatten out.
--   luajit dev/tools/bench/soak.lua [--minutes 30] [--n 8]
local Args = { ... }
local Opt = { minutes = 30, n = 8 }
for I = 1, #Args do
	if Args[I] == "--minutes" then Opt.minutes = tonumber(Args[I + 1]) end
	if Args[I] == "--n" then Opt.n = tonumber(Args[I + 1]) end
end
local Here = (arg and arg[0] or "dev/tools/bench/soak.lua"):gsub("soak%.lua$", "")
local Root = Here .. "../../../"
math.randomseed(3)

local M = assert(loadfile(Here .. "mock.lua"))()
local W = assert(loadfile(Here .. "world.lua"))(M)
ErrorNoHaltWithStack, ErrorNoHalt = function() end, function() end
PB = {}
dofile(Root .. "lua/pb/sh_config.lua")
for _, F in ipairs({ "sv_acf_compat.lua", "sv_scheduler.lua", "sv_governor.lua", "sv_adapt.lua", "sv_brain.lua", "sv_field.lua", "sv_grid.lua", "sv_route.lua" }) do dofile(Root .. "lua/pb/" .. F) end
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
local Route = function(_, from, to, _, cb) local out, d = {}, to - from for i = 1, 4 do out[i] = from + d * (i / 4) end cb(out, "lane") end
PB.Nav = { Modes = { "std", "wide", "alt" }, Request = Route, MarkBad = function() end, InWorld = function() return true end }
PB.VNav = { Ready = true, Request = Route, NeedClass = function() return 1 end, Drove = function() end, Wedged = function() end, Step = 160 }
PB.Vehicles = { Cache = {}, Role = function() return "MBT" end, Power = function() return 1 end, Price = function() return 50 end,
	Profile = function() end, DriveReport = function() end, RemoveEnts = function(l) for _, e in ipairs(l) do e.Valid = false end end }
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
pcall(dofile, Root .. "lua/pb/sv_fakedrive.lua")
pcall(dofile, Root .. "lua/pb/sv_ambience.lua")
M.SetCV("pb_budget_ms", 50)
M.Human(0, 60000)
local Bases = { A = M.Ent("pb_base", { Faction = "A", PBState = { Stats = { Lost = 0, Kills = 0 } } }), B = M.Ent("pb_base", { px = 0, py = 3000, Faction = "B", PBState = { Stats = { Lost = 0, Kills = 0 } } }) }
local Made = 0
local function Spawn(side)
	Made = Made + 1
	local entList, ctrl = W.Vehicle(math.random(-2000, 2000), side == "A" and 0 or 3000, side == "A" and 90 or -90, { Free = 9, Parts = 40 })
	local entry = { ID = "soak" .. (Made % 6), Name = "Soak", Profile = { When = os.time() } }
	PB.Units.Create(Bases[side], entry, entList, { ctrl })
end
for I = 1, Opt.n do Spawn(I % 2 == 1 and "A" or "B") end

local Tick = M.Hooks.Tick.PB_Scheduler
local Dt = 1 / 66
local Samples = {}
local NextSample, NextChurn = 60, 20
while M.Now < Opt.minutes * 60 do
	M.Now = M.Now + Dt
	W.Step(Dt)
	M.RunTimers()
	pcall(Tick)
	-- Turn the war over: every 20 s one vehicle dies and a fresh one takes its place; orders change now and then.
	if M.Now >= NextChurn then
		NextChurn = M.Now + 20
		local U = PB.Units.List[math.random(math.max(#PB.Units.List, 1))]
		if U and U.Activated then
			local Side = U.Base == Bases.A and "A" or "B"
			U:Die("soak")
			Spawn(Side)
		end
		for _, X in ipairs(PB.Units.List) do
			if X.Activated and X.Pos and math.random() < 0.3 then X:SetOrder({ Type = "capture", Pos = Vector(X.Pos.x + math.random(-3000, 3000), X.Pos.y, 0) }) end
		end
	end
	if M.Now >= NextSample then
		NextSample = NextSample + 60
		M.Timers = {} -- wreck removal timers of dead vehicles: world bookkeeping, not PB's state
		for _, L in ipairs({ W.Plates, W.Turrets, W.Engines, W.Guns }) do -- the bench world's own lists keep dead vehicles: prune
			for I = #L, 1, -1 do local E = L[I] if not E.Valid or (E.PB_Unit and not E.PB_Unit.Alive) then table.remove(L, I) end end
		end
		collectgarbage("collect")
		collectgarbage("collect")
		Samples[#Samples + 1] = collectgarbage("count")
	end
end
-- Sizes of PB's long-lived tables (a leak names itself here).
local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function Deep(t, seen) seen = seen or {} if type(t) ~= "table" or seen[t] then return 0 end seen[t] = true local n = 0 for k, v in pairs(t) do n = n + 1 + Deep(v, seen) end return n end
local Sizes = {
	{ "Units.List", #PB.Units.List }, { "Brain.Store (deep)", Deep(PB.Brain.Store) }, { "Brain.Log", #PB.Brain.Log },
	{ "Units.Route (deep)", Deep(PB.Units.Route) }, { "Units.Choke (deep)", Deep(PB.Units.Choke) }, { "Intel.ByBase (deep)", Deep(PB.Intel and PB.Intel.ByBase) },
	{ "Units.Recycles", #(PB.Units.Recycles or {}) }, { "Grid.Ref", #PB.Grid.Ref }, { "Vehicles.Cache", Count(PB.Vehicles.Cache) },
	{ "Units.LastRelease", Count(PB.Units.LastRelease) }, { "Sched.Tasks", Count(PB.Sched.Tasks) }, { "Sched.Stats (deep)", Deep(PB.Sched.Stats) },
}
for _, S in ipairs(Sizes) do io.write(string.format("  %-22s %d\n", S[1], S[2])) end

-- Slope over the second half (after warm-up), KB per simulated minute, by least squares.
local H = math.floor(#Samples / 2)
local SX, SY, SXX, SXY, N = 0, 0, 0, 0, 0
for I = H + 1, #Samples do
	local X, Y = I, Samples[I]
	SX, SY, SXX, SXY, N = SX + X, SY + Y, SXX + X * X, SXY + X * Y, N + 1
end
local Slope = N > 1 and (N * SXY - SX * SY) / (N * SXX - SX * SX) or 0
io.write(string.format("soak: %d simulated minutes, %d vehicles made; heap after full collect: first %.0f KB, last %.0f KB; slope (second half) %.1f KB/min\n",
	Opt.minutes, Made, Samples[1] or 0, Samples[#Samples] or 0, Slope))
local Pass = Slope < 50
io.write(Pass and "SOAK PASS (under 50 KB/min)\n" or "SOAK FAIL\n")
os.exit(Pass and 0 or 1)
