-- Shared helpers for PB's GLuaTest suite (lua/tests/pb). GLuaTest loads this file itself; nothing else does.
-- The suite checks what the headless LuaJIT tests (tests/run_tests.lua) can only mock: real convars, real entities and
-- NetworkVars, CFW's contraption data, the engine's LocalToWorld with pitch and roll, real ticks and timers.
-- Every helper leaves the server as it found it: spawned entities are tracked on the case state and removed by
-- PBTest.Cleanup, and every convar set through PBTest.SetConvar is restored to the value read before the change.
if not SERVER then return end

PBTest = PBTest or {}

local READY_TICK = 10
local PROP_MODEL = "models/hunter/blocks/cube05x05x05.mdl"
local Spawned = 0

-- The three waits follow CFW's GLuaTest extension (ACF-Team/CFW lua/gluatest/extensions/cfw.lua): a case with
-- coroutine = true yields here and a timer resumes it, so tests do not depend on how many ticks the engine takes.

--- Yields the running case until cond() is true or timeout seconds pass; returns whether cond was met.
function PBTest.WaitUntil(cond, timeout)
	if cond() then return true end
	local thread = coroutine.running()
	local deadline = CurTime() + (timeout or 2)
	local name = "PBTest_WaitUntil_" .. tostring(thread)
	timer.Create(name, 0, 0, function()
		local isMet = cond() == true
		if not isMet and CurTime() < deadline then return end
		timer.Remove(name)
		local ok, err = coroutine.resume(thread, isMet)
		if not ok then ErrorNoHaltWithStack(err) end
	end)
	return coroutine.yield()
end

function PBTest.WaitTicks(count)
	local target = engine.TickCount() + count
	return PBTest.WaitUntil(function() return engine.TickCount() >= target end)
end

--- Waits for the server to have ticked a few times, then two more so the previous case's removals are complete.
function PBTest.WaitForReady()
	PBTest.WaitUntil(function() return engine.TickCount() >= READY_TICK end, 5)
	return PBTest.WaitTicks(2)
end

--- Records an entity on the case state so PBTest.Cleanup removes it.
function PBTest.Track(state, ent)
	state.Ents = state.Ents or {}
	state.Ents[#state.Ents + 1] = ent
	return ent
end

--- An open spot near the map's spawn point: sky clear for 600 u above and ground within 400 u below. PB's ground trace
--- (Units.GroundAt) starts 300 u up, so a roof over the spot would read as ground. Returns the ground position or nil.
function PBTest.OpenSpot()
	local start = ents.FindByClass("info_player_start")[1]
	local origin = IsValid(start) and start:GetPos() or Vector(0, 0, 0)
	for ring = 0, 4 do
		for side = 0, (ring == 0 and 0 or 7) do
			local rad = side * math.pi / 4
			local probe = origin + Vector(math.cos(rad) * ring * 512, math.sin(rad) * ring * 512, 64)
			local up = util.TraceLine({ start = probe, endpos = probe + Vector(0, 0, 600), mask = MASK_SOLID_BRUSHONLY })
			local down = util.TraceLine({ start = probe, endpos = probe - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY })
			if not up.Hit and not up.StartSolid and down.Hit and not down.StartSolid
				and bit.band(util.PointContents(down.HitPos + Vector(0, 0, 24)), CONTENTS_WATER) == 0 then
				return down.HitPos
			end
		end
	end
	return nil
end

--- PBTest.OpenSpot, found once per map (the map does not change during a run); a fixed fallback when none is found.
function PBTest.Spot()
	PBTest.SpotPos = PBTest.SpotPos or PBTest.OpenSpot() or Vector(0, 0, 0)
	return PBTest.SpotPos
end

--- Spawns a frozen prop at pos (angles ang), tracked on state. With pos nil, each spawn gets its own cell of a 20x20
--- grid 300 u over the open spot, so props of different cases never touch.
function PBTest.SpawnProp(state, pos, ang, model)
	Spawned = Spawned + 1
	local ent = ents.Create("prop_physics")
	ent:SetModel(model or PROP_MODEL)
	ent:SetPos(pos or PBTest.Spot() + Vector((Spawned % 20) * 60, math.floor(Spawned / 20) % 20 * 60, 300))
	if ang then ent:SetAngles(ang) end
	ent:Spawn()
	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	return PBTest.Track(state, ent)
end

--- Spawns a PB base at pos, tracked on state.
function PBTest.SpawnBase(state, pos)
	local base = ents.Create("pb_base")
	base:SetPos(pos)
	base:Spawn()
	return PBTest.Track(state, base)
end

--- Sets a convar for this case, remembering the value read before; PBTest.Cleanup puts it back.
function PBTest.SetConvar(state, name, value)
	local cv = GetConVar(name)
	state.Convars = state.Convars or {}
	if state.Convars[name] == nil then state.Convars[name] = cv:GetString() end
	-- SetString applies at once. RunConsoleCommand would apply on a later command-buffer run, possibly after Cleanup
	-- restored the old value, and leave the test value behind.
	cv:SetString(tostring(value))
end

--- Removes the case's entities and restores its convars. Use as afterEach.
function PBTest.Cleanup(state)
	for _, ent in ipairs(state.Ents or {}) do
		if IsValid(ent) then ent:Remove() end
	end
	state.Ents = nil
	for name, old in pairs(state.Convars or {}) do
		local cv = GetConVar(name)
		if cv then cv:SetString(old) end
	end
	state.Convars = nil
end

--- Did two positions land within tol of each other?
function PBTest.Near(a, b, tol)
	return a:DistToSqr(b) <= (tol or 0.5) ^ 2
end

--- Largest per-axis difference between two angles, in degrees, wrapped to [0, 180].
function PBTest.AngDiff(a, b)
	local worst = 0
	for _, k in ipairs({ "p", "y", "r" }) do
		local d = math.abs(math.NormalizeAngle(a[k] - b[k]))
		if d > worst then worst = d end
	end
	return worst
end
