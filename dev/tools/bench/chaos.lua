-- Chaos gate (PLAN Phase 6, dev/docs/BENCH.md): PB's real server code in the bench world while the engine misbehaves.
-- Every tick, at random: an AIO controller call throws (another addon erroring inside our call), a vehicle part is
-- removed mid-fight, an engine position comes back NaN. The gate: no error ever escapes PB's tick, the scheduler keeps
-- ticking, and every unit either keeps working or is shut down cleanly (no half-dead units).
--   luajit dev/tools/bench/chaos.lua [--seconds 60] [--n 8] [--seed 7]
local Args = { ... }
local Opt = { seconds = 60, n = 8, seed = 7 }
for I = 1, #Args do
	if Args[I] == "--seconds" then Opt.seconds = tonumber(Args[I + 1]) end
	if Args[I] == "--n" then Opt.n = tonumber(Args[I + 1]) end
	if Args[I] == "--seed" then Opt.seed = tonumber(Args[I + 1]) end
end
local Here = (arg and arg[0] or "dev/tools/bench/chaos.lua"):gsub("chaos%.lua$", "")
local Root = Here .. "../../../"
math.randomseed(Opt.seed)

local M = assert(loadfile(Here .. "mock.lua"))()
local W = assert(loadfile(Here .. "world.lua"))(M)
local Logged = 0
ErrorNoHaltWithStack = function() Logged = Logged + 1 end
ErrorNoHalt = ErrorNoHaltWithStack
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

-- Chaos switches on the AIO calls and engine positions.
local Faults = { Throws = 0, Removed = 0, NaN = 0 }
local P_THROW, P_REMOVE, P_NAN = 0.02, 0.004, 0.002
for _, Name in ipairs({ "ProcessTurrets", "ProcessGuns", "ProcessDrivetrain" }) do
	local F = M.EntMethods[Name]
	M.EntMethods[Name] = function(...)
		if math.random() < P_THROW then Faults.Throws = Faults.Throws + 1 error("chaos: another addon errored inside " .. Name) end
		return F(...)
	end
end
local GetPos = M.EntMethods.GetPos
M.EntMethods.GetPos = function(e, ...)
	if math.random() < P_NAN then Faults.NaN = Faults.NaN + 1 return M.V(0 / 0, 0 / 0, 0 / 0) end
	return GetPos(e, ...)
end

local Bases = { A = M.Ent("pb_base", { Faction = "A", PBState = { Stats = { Lost = 0, Kills = 0 } } }), B = M.Ent("pb_base", { px = 0, py = 3000, Faction = "B", PBState = { Stats = { Lost = 0, Kills = 0 } } }) }
local AllParts = {}
for I = 1, Opt.n do
	local Side = I % 2 == 1 and "A" or "B"
	local Ents, Ctrl = W.Vehicle(math.floor((I - 1) / 2) * 600, Side == "A" and 0 or 3000, Side == "A" and 90 or -90, { Free = 9, Parts = 60 })
	for _, E in ipairs(Ents) do AllParts[#AllParts + 1] = E end
	local Entry = { ID = "chaos" .. I, Name = "Chaos" .. I, Profile = { When = os.time() } }
	PB.Units.Create(Bases[Side], Entry, Ents, { Ctrl })
end

local Tick = M.Hooks.Tick.PB_Scheduler
local Escaped, Ticks, LastErr = 0, 0, nil
local Dt = 1 / 66
local Ordered = false
while M.Now < Opt.seconds do
	M.Now = M.Now + Dt
	W.Step(Dt)
	M.RunTimers()
	if M.Now > 3.5 * Opt.n / 2 + 8 and not Ordered then
		Ordered = true
		for _, U in ipairs(PB.Units.List) do if U.Pos then U:SetOrder({ Type = "defend", Pos = U.Pos }) end end
	end
	if math.random() < P_REMOVE then
		local E = AllParts[math.random(#AllParts)]
		if E.Valid then E.Valid = false Faults.Removed = Faults.Removed + 1 hook.Run("EntityRemoved", E) end
	end
	local Ok, Err = pcall(Tick) -- the tick hook guards itself (Sched.GuardedTick): escapes are counted in Sched.TickEscapes
	if not Ok then Escaped = Escaped + 1 LastErr = Err end
	Ticks = Ticks + 1
end

Escaped = Escaped + (PB.Sched.TickEscapes or 0)
LastErr = LastErr or PB.Sched.LastTickErr
local Paused = PB.Sched.PausedUntil ~= nil

-- Half-dead: a unit still listed but without a valid plate or controller (it should have died/despawned cleanly).
local HalfDead, Alive = 0, 0
for _, U in ipairs(PB.Units.List) do
	if U.Alive then
		Alive = Alive + 1
		if U.Activated and not (IsValid(U.Baseplate) and IsValid(U.Ctrl)) then HalfDead = HalfDead + 1 end
	end
end
io.write(string.format("chaos: %d ticks, faults: %d throws, %d parts removed, %d NaN positions; PB logged %d contained errors",
	Ticks, Faults.Throws, Faults.Removed, Faults.NaN, Logged) .. "\n")
io.write(string.format("chaos: escaped errors %d%s; units alive %d/%d, half-dead %d", Escaped, LastErr and (" (last: " .. tostring(LastErr) .. ")") or "", Alive, Opt.n, HalfDead) .. "\n")
local Pass = Escaped == 0 and HalfDead == 0 and Ticks > 0 and not Paused
io.write(Pass and "CHAOS PASS\n" or "CHAOS FAIL\n")
os.exit(Pass and 0 or 1)
