-- Bench world (dev/docs/BENCH.md): bases, ACF-like contraptions driven through PB's real sv_unit.lua, a kinematic stand-in
-- for VPhysics (a plate accelerates and turns from the AIO inputs PB writes), and a model of the per-tick ACF work PB's
-- state controls (turret slew per active turret, engine think per active engine; counts from addons/acf-3 source).
local M = ...
local W = { Units = {}, Plates = {}, Turrets = {}, Engines = {}, Guns = {} }
local Def, V, Alloc, Call = M.Def, M.V, M.Alloc, M.Call

-- Base entity -----------------------------------------------------------------------------------------------------------
Def("GetDifficulty", function() return 2 end)
Def("GetPoints", function(e) return e.Points or 1000 end)
Def("SetPoints", function(e, p) e.Points = p end)
Def("GetExclusion", function() return 2500 end)
Def("GetFactionName", function(e) return e.Faction end)
Def("GetMaxUnits", function() return 16 end)

-- AIO controller (the calls PB makes; allocation per call modelled on acf_controller/modules/*.lua) --------------------
Def("ProcessTurrets", function(c, t, hit)
	Alloc("Vector", 3) -- AntiDrop, AntiDrift, a GetVelocity
	for tu in pairs(t.ACF_LiveData.Turrets) do Alloc("Angle", 2) tu.Aim = hit end
	if c.Gun and hit then c.Gun.aimYaw = math.deg(math.atan2(hit.y - c.Plate.py, hit.x - c.Plate.px)) end
end)
Def("ProcessGuns", function(c, t)
	local _ = { 1, 2, 3 } -- Fires
	local _ = { 1, 2, 3 } -- Delays
	local g = c.Gun
	if t.ActionStates.Fire1 and g and g.State == "Loaded" then
		g.State, g.ReloadAt = "Loading", M.Now + 4
		Call("acf.Shoot")
		Alloc("Vector", 12) -- bullet creation: flight, position, muzzle effect, overpressure
	end
end)
Def("ProcessDrivetrain", function(c, t)
	Alloc("Vector", 1)
	local a, p = t.ActionStates, c.Plate
	p.cmdThr = a.Brake and 0 or (a.MoveForward and 1 or (a.MoveBack and -1 or 0))
	p.cmdTurn = a.TurnLeft and 1 or (a.TurnRight and -1 or 0)
	p.brake = a.Brake
end)
for _, N in ipairs({ "ProcessDrivetrainLowFreq", "ProcessGuidance", "RegroupWeapons", "AnalyzeCams", "LaseTarget",
	"SetDisableMobility", "SetDisableFiring", "SetDisableAIOCam", "Link" }) do Def(N, function() end) end
Def("GetShiftTime", function() return 500 end)
Def("GetGun1", function(c) return c.Gun or NULL end)
Def("GetGun2", function() return NULL end)
Def("GetGun3", function() return NULL end)
Def("GetEnableFCS", function() return false end)
Def("GetForceCarSteering", function() return false end)
local Fwd0 = M.EntMethods.GetForward
M.EntMethods.GetForward = function(e)
	if e.aimYaw then Call("GetForward") local y = math.rad(e.aimYaw) return V(math.cos(y), math.sin(y), 0) end
	return Fwd0(e)
end

-- Contraption -------------------------------------------------------------------------------------------------------------
-- Parts: Opt.Free unparented physical parts (plate + wheels), Opt.Parts parented ones (armour, mesh, ACF components).
function W.Vehicle(x, y, yaw, opt)
	local plate = M.Ent("acf_baseplate", { px = x, py = y, pz = 30, yaw = yaw, IsPlate = true, speed = 0, yawrate = 0, cmdThr = 0, cmdTurn = 0 })
	plate.Phys = M.Phys(plate, 8000)
	local entList, wheels = { plate }, {}
	for i = 1, (opt.Free or 9) - 1 do
		local wh = M.Ent("prop_physics", { px = x, py = y, pz = 15, Follow = plate, fx = (i % 4) * 40 - 60, fy = (i % 2) * 120 - 60 })
		wh.Phys = M.Phys(wh, 300)
		entList[#entList + 1], wheels[wh] = wh, true
		plate.Followers = plate.Followers or {}
		plate.Followers[#plate.Followers + 1] = wh
	end
	local function Child(class, f)
		f = f or {}
		f.Parent = plate
		local e = M.Ent(class, f)
		e.Phys = M.Phys(e, 50)
		entList[#entList + 1] = e
		return e
	end
	local eng, gb, tu = Child("acf_engine", { Active = false, PeakPower = 450 }), Child("acf_gearbox"), Child("acf_turret", { Active = false })
	local crate = Child("acf_ammo", { Amount = 40 })
	local gun = Child("acf_gun", { oz = 60, State = "Loaded", Caliber = 105, BulletData = { MuzzleVel = 800 }, Crates = { [crate] = true } })
	gun.Parent = tu -- the main gun rides the turret, as on a tank (PB treats a gun parented to the hull as a casemate)
	Child("sent_prop2mesh")
	for _ = 1, (opt.Parts or 100) - 6 do Child("prop_physics", { Radius = 20 }) end
	local con = { entsbyclass = { acf_engine = { [eng] = true }, acf_ammo = { [crate] = true } }, ACF_AllCrewKilled = false }
	local c = Child("acf_controller", { Plate = plate, Gun = gun, Con = con, CanNeutral = true, Wheels = wheels, Engines = { [eng] = true },
		ACF_LiveData = { Baseplate = plate, Gearbox = gb, Turrets = { [tu] = true } } })
	c.Filter = entList
	for _, e in ipairs(entList) do e.Con = con end
	W.Plates[#W.Plates + 1] = plate
	W.Turrets[#W.Turrets + 1], W.Engines[#W.Engines + 1], W.Guns[#W.Guns + 1] = tu, eng, gun
	return entList, c, plate
end

--- One server tick of the world: plates move from their inputs unless frozen; wheels follow; guns reload; and the ACF
--- per-tick work PB's state controls (ACF_OnTick turret slew per active turret: 5 Angles each in GetStab /
--- GetTargetBearing / SetRotatorAngle; engine Think per active engine: CalcRPM).
function W.Step(dt)
	for _, p in ipairs(W.Plates) do
		if p.Valid and not p.Frozen then
			local target = p.cmdThr == 1 and 300 or (p.cmdThr == -1 and -150 or 0)
			local d = target - p.speed
			p.speed = p.speed + math.max(-600 * dt, math.min(400 * dt, d))
			p.yawrate = (p.cmdTurn or 0) * 35
			p.yaw = p.yaw + p.yawrate * dt
			local r = math.rad(p.yaw)
			p.px, p.py = p.px + math.cos(r) * p.speed * dt, p.py + math.sin(r) * p.speed * dt
			local c, s = math.cos(r), math.sin(r)
			for _, f in ipairs(p.Followers or {}) do f.px, f.py = p.px + f.fx * c - f.fy * s, p.py + f.fx * s + f.fy * c end
		elseif p.Frozen then
			p.speed, p.yawrate = 0, 0
		end
	end
	for _, tu in ipairs(W.Turrets) do if tu.Valid and tu.Active then M.Call("acf.TurretSlew") M.Alloc("Angle", 5) end end
	for _, e in ipairs(W.Engines) do if e.Valid and e.Active then M.Call("acf.EngineThink") end end
	for _, g in ipairs(W.Guns) do if g.State == "Loading" and M.Now >= g.ReloadAt then g.State = "Loaded" end end
end

return W
