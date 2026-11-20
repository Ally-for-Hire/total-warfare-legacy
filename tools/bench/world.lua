-- Bench world (docs/BENCH.md): bases, ACF-like contraptions driven through PB's real sv_unit.lua, a kinematic stand-in
-- for VPhysics (a plate accelerates and turns from the AIO inputs PB writes), and a model of the per-tick ACF work PB's
-- state controls (turret slew per active turret, engine think per active engine; counts from addons/acf-3 source).
local M = ...
local W = { Units = {}, Plates = {}, Turrets = {}, Engines = {}, Guns = {} }
local Def, V, Alloc, Call = M.Def, M.V, M.Alloc, M.Call

-- Base entity -----------------------------------------------------------------------------------------------------------
Def("GetDifficulty", function() return 2 end)
Def("GetPoints", function(E) return E.Points or 1000 end)
Def("SetPoints", function(E, P) E.Points = P end)
Def("GetExclusion", function() return 2500 end)
Def("GetFactionName", function(E) return E.Faction end)
Def("GetMaxUnits", function() return 16 end)

-- AIO controller (the calls PB makes; allocation per call modelled on acf_controller/modules/*.lua) --------------------
Def("ProcessTurrets", function(C, T, Hit)
	Alloc("Vector", 3) -- AntiDrop, AntiDrift, a GetVelocity
	for Tu in pairs(T.ACF_LiveData.Turrets) do Alloc("Angle", 2) Tu.Aim = Hit end
	if C.Gun and Hit then C.Gun.aimYaw = math.deg(math.atan2(Hit.y - C.Plate.py, Hit.x - C.Plate.px)) end
end)
Def("ProcessGuns", function(C, T)
	local _ = { 1, 2, 3 } -- Fires
	local _ = { 1, 2, 3 } -- Delays
	local G = C.Gun
	if T.ActionStates.Fire1 and G and G.State == "Loaded" then
		G.State, G.ReloadAt = "Loading", M.Now + 4
		Call("acf.Shoot")
		Alloc("Vector", 12) -- bullet creation: flight, position, muzzle effect, overpressure
	end
end)
Def("ProcessDrivetrain", function(C, T)
	Alloc("Vector", 1)
	local A, P = T.ActionStates, C.Plate
	P.cmdThr = A.Brake and 0 or (A.MoveForward and 1 or (A.MoveBack and -1 or 0))
	P.cmdTurn = A.TurnLeft and 1 or (A.TurnRight and -1 or 0)
	P.brake = A.Brake
end)
for _, N in ipairs({ "ProcessDrivetrainLowFreq", "ProcessGuidance", "RegroupWeapons", "AnalyzeCams", "LaseTarget",
	"SetDisableMobility", "SetDisableFiring", "SetDisableAIOCam", "Link" }) do Def(N, function() end) end
Def("GetShiftTime", function() return 500 end)
Def("GetGun1", function(C) return C.Gun or NULL end)
Def("GetGun2", function() return NULL end)
Def("GetGun3", function() return NULL end)
Def("GetEnableFCS", function() return false end)
Def("GetForceCarSteering", function() return false end)
local Fwd0 = M.EntMethods.GetForward
M.EntMethods.GetForward = function(E)
	if E.aimYaw then Call("GetForward") local Y = math.rad(E.aimYaw) return V(math.cos(Y), math.sin(Y), 0) end
	return Fwd0(E)
end

-- Contraption -------------------------------------------------------------------------------------------------------------
-- Parts: Opt.Free unparented physical parts (plate + wheels), Opt.Parts parented ones (armour, mesh, ACF components).
function W.Vehicle(X, Y, Yaw, Opt)
	local Plate = M.Ent("acf_baseplate", { px = X, py = Y, pz = 30, yaw = Yaw, IsPlate = true, speed = 0, yawrate = 0, cmdThr = 0, cmdTurn = 0 })
	Plate.Phys = M.Phys(Plate, 8000)
	local Ents, Wheels = { Plate }, {}
	for I = 1, (Opt.Free or 9) - 1 do
		local Wh = M.Ent("prop_physics", { px = X, py = Y, pz = 15, Follow = Plate, fx = (I % 4) * 40 - 60, fy = (I % 2) * 120 - 60 })
		Wh.Phys = M.Phys(Wh, 300)
		Ents[#Ents + 1], Wheels[Wh] = Wh, true
		Plate.Followers = Plate.Followers or {}
		Plate.Followers[#Plate.Followers + 1] = Wh
	end
	local function Child(Class, F)
		F = F or {}
		F.Parent = Plate
		local E = M.Ent(Class, F)
		E.Phys = M.Phys(E, 50)
		Ents[#Ents + 1] = E
		return E
	end
	local Eng, Gb, Tu = Child("acf_engine", { Active = false }), Child("acf_gearbox"), Child("acf_turret", { Active = false })
	local Crate = Child("acf_ammo", { Amount = 40 })
	local Gun = Child("acf_gun", { oz = 60, State = "Loaded", Caliber = 105, BulletData = { MuzzleVel = 800 }, Crates = { [Crate] = true } })
	Gun.Parent = Tu -- the main gun rides the turret, as on a tank (PB treats a gun parented to the hull as a casemate)
	Child("sent_prop2mesh")
	for _ = 1, (Opt.Parts or 100) - 6 do Child("prop_physics", { Radius = 20 }) end
	local Con = { entsbyclass = { acf_engine = { [Eng] = true }, acf_ammo = { [Crate] = true } }, ACF_AllCrewKilled = false }
	local C = Child("acf_controller", { Plate = Plate, Gun = Gun, Con = Con, CanNeutral = true, Wheels = Wheels, Engines = { [Eng] = true },
		ACF_LiveData = { Baseplate = Plate, Gearbox = Gb, Turrets = { [Tu] = true } } })
	C.Filter = Ents
	for _, E in ipairs(Ents) do E.Con = Con end
	W.Plates[#W.Plates + 1] = Plate
	W.Turrets[#W.Turrets + 1], W.Engines[#W.Engines + 1], W.Guns[#W.Guns + 1] = Tu, Eng, Gun
	return Ents, C, Plate
end

--- One server tick of the world: plates move from their inputs unless frozen; wheels follow; guns reload; and the ACF
--- per-tick work PB's state controls (ACF_OnTick turret slew per active turret: 5 Angles each in GetStab /
--- GetTargetBearing / SetRotatorAngle; engine Think per active engine: CalcRPM).
function W.Step(Dt)
	for _, P in ipairs(W.Plates) do
		if P.Valid and not P.Frozen then
			local Target = P.cmdThr == 1 and 300 or (P.cmdThr == -1 and -150 or 0)
			local D = Target - P.speed
			P.speed = P.speed + math.max(-600 * Dt, math.min(400 * Dt, D))
			P.yawrate = (P.cmdTurn or 0) * 35
			P.yaw = P.yaw + P.yawrate * Dt
			local R = math.rad(P.yaw)
			P.px, P.py = P.px + math.cos(R) * P.speed * Dt, P.py + math.sin(R) * P.speed * Dt
			local C, S = math.cos(R), math.sin(R)
			for _, F in ipairs(P.Followers or {}) do F.px, F.py = P.px + F.fx * C - F.fy * S, P.py + F.fx * S + F.fy * C end
		elseif P.Frozen then
			P.speed, P.yawrate = 0, 0
		end
	end
	for _, Tu in ipairs(W.Turrets) do if Tu.Valid and Tu.Active then M.Call("acf.TurretSlew") M.Alloc("Angle", 5) end end
	for _, E in ipairs(W.Engines) do if E.Valid and E.Active then M.Call("acf.EngineThink") end end
	for _, G in ipairs(W.Guns) do if G.State == "Loading" and M.Now >= G.ReloadAt then G.State = "Loaded" end end
end

return W
