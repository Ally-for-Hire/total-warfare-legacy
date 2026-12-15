-- Dev probe (G8; tw_live_report chassis show): three generated vehicles side by side, frozen on the ground with their
-- prop2mesh look (the armour stays invisible, as on a real vehicle), and the first player stood looking at them.
-- They are pasted at the map's info_player_start: run it on an open map (gm_flatgrass); on gm_genesis the start is
-- enclosed and the vehicles land inside the walls (only their decals show).
local function Say(...) print("[TWCH] " .. string.format(...)) end
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sh_marks", "sv_chassis" }) do include("tw/" .. name .. ".lua") end
local Style, Layout, Plates, Slabs, Chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis

local probe = TW.ChassisProbe
-- The views (the vehicle looked at, 1-3 from the left, and the eye's offset from it), and the client-side capture:
-- render.Capture into the client's data/tw_shots/<n>.jpg on the next frame. `tw_live_report chassis shot <n>` moves the
-- first player and captures. 1-4 frame the row (4 from above); 5-7 are close three-quarter views of each vehicle's front,
-- 8-10 of its rear (turret rear, bustle, deck grilles, rear kit), 11-13 along its gun from the side (mantlet to muzzle,
-- wherever the turret points), 14-16 steeply from above and behind (roof kit: hatches, cupolas, bins), 17-19 along its
-- gun from the other side (the coaxial MG), 20-22 of its rear from the left (the left hull side's rear kit).
local CLOSE, REAR_CLOSE, TOP_CLOSE = Vector(-170, 210, 60), Vector(190, -260, 80), Vector(70, -120, 240)
local REAR_LEFT = Vector(-190, -260, 80)
local GUN_SEARCH, GUN_AHEAD, GUN_SIDE, GUN_UP = 420, 110, 190, 70 -- find the gun this near; look at this far along it
local VIEWS = { { at = 2, eye = Vector(-260, 520, 90) }, { at = 2, eye = Vector(-120, 300, 50) }, { at = 2, eye = Vector(260, 520, 90) },
	{ at = 2, eye = Vector(0, 40, 700) }, { at = 1, eye = CLOSE }, { at = 2, eye = CLOSE }, { at = 3, eye = CLOSE },
	{ at = 1, eye = REAR_CLOSE }, { at = 2, eye = REAR_CLOSE }, { at = 3, eye = REAR_CLOSE },
	{ at = 1, gun = true }, { at = 2, gun = true }, { at = 3, gun = true },
	{ at = 1, eye = TOP_CLOSE }, { at = 2, eye = TOP_CLOSE }, { at = 3, eye = TOP_CLOSE },
	{ at = 1, gun = true, right = true }, { at = 2, gun = true, right = true }, { at = 3, gun = true, right = true },
	{ at = 1, eye = REAR_LEFT }, { at = 2, eye = REAR_LEFT }, { at = 3, eye = REAR_LEFT } }
-- The point along a shown vehicle's gun to look at, and the eye beside it, or nil without a gun near its spot.
local function GunView(centre, right)
	local gun, best = nil, GUN_SEARCH
	for _, ent in ipairs(ents.FindByClass("acf_gun")) do
		local dist = ent:GetPos():Distance(centre)
		if dist < best then gun, best = ent, dist end
	end
	if not gun then return end
	local look = gun:GetPos() + gun:GetForward() * GUN_AHEAD
	return look, look + gun:GetRight() * (right and GUN_SIDE or -GUN_SIDE) + Vector(0, 0, GUN_UP)
end
local function Shoot(n)
	local view = VIEWS[n]
	local ply, centre = player.GetAll()[1], view and (probe.Spots or {})[view.at]
	if not IsValid(ply) or not centre then Say("no player, no such view or no vehicles to shoot") return end
	local eye = view.eye and centre + view.eye
	if view.gun then centre, eye = GunView(centre, view.right) end
	if not eye then Say("no gun near vehicle %d", view.at) return end
	ply:SetMoveType(MOVETYPE_NOCLIP)
	ply:DrawViewModel(false)
	-- a clean frame: no HUD (cl_drawhud is a cheat, singleplayer allows it) and no welcome window over the vehicles
	if game.SinglePlayer() then game.ConsoleCommand("sv_cheats 1\n") end
	ply:ConCommand("cl_drawhud 0")
	ply:SendLua([[for _,p in ipairs(vgui.GetWorldPanel():GetChildren())do if p.GetTitle and p:GetTitle()=="ULX MOTD" then p:Remove()end end gui.EnableScreenClicker(false)]])
	ply:SetPos(eye - Vector(0, 0, 64))
	ply:SetEyeAngles((centre - eye):Angle())
	timer.Simple(1.5, function()
		if not IsValid(ply) then return end
		ply:SendLua(string.format([[hook.Add("PostRender","tw_shot",function() hook.Remove("PostRender","tw_shot") file.CreateDir("tw_shots") file.Write("tw_shots/%d.jpg",render.Capture({format="jpeg",x=0,y=0,w=ScrW(),h=ScrH(),quality=92})) end)]], n))
		Say("captured view %d", n)
	end)
end
if probe.Shot then Shoot(probe.Shot) return end

-- `tw_live_report chassis drive`: each shown vehicle driven forward as TW drives one (sv_unit_spawn.lua: the AIO's
-- ActionStates, engines on, gear 1, unfrozen) for DRIVE_SECONDS; reports how far it went along its own forward.
local DRIVE_SECONDS = 6
local DRIVE_TICK = 0.06 -- seconds between the AIO's drive steps
local SHIFT_EVERY = 8 -- drive steps between its gear and clutch steps
local SAMPLE_EVERY = 16 -- drive steps between speed samples (about a second)
local function DriveOne(ctrl)
	local ctrlTable = ctrl:GetTable()
	local baseplate = TW.ACFLink(ctrlTable, "Baseplate")
	local gearbox = TW.ACFLink(ctrlTable, "Gearbox")
	if not IsValid(baseplate) then Say("drive: a controller with no baseplate") return end
	ctrl:SetDisableMobility(false)
	ctrlTable.KeyStates, ctrlTable.ActionStates = {}, { MoveForward = true }
	ctrlTable.Active = true
	for _, ent in ipairs(probe.Ents) do
		if IsValid(ent) and ent:GetClass() == "acf_engine" and ent:GetParent() == baseplate then ent:TriggerInput("Active", 1) end
	end
	if IsValid(gearbox) then gearbox:TriggerInput("Gear", 1) end
	TW.Carry.Free(probe.Ents)
	local from, forward, fromYaw = baseplate:GetPos(), baseplate:GetForward(), baseplate:GetAngles().y
	-- TW runs the AIO's processors itself (sv_unit.lua), as its Think does only with a player driving
	local ticks, name = 0, "tw_chassis_drive" .. ctrl:EntIndex()
	local speeds, errors, gears = {}, {}, {}
	timer.Create(name, DRIVE_TICK, DRIVE_SECONDS / DRIVE_TICK, function()
		if not IsValid(ctrl) then timer.Remove(name) return end
		ticks = ticks + 1
		local ok, err = pcall(ctrl.ProcessDrivetrain, ctrl, ctrlTable)
		if not ok and not errors[1] then errors[1] = tostring(err) end
		if ticks % SHIFT_EVERY == 0 then
			local shifted, shiftErr = pcall(ctrl.ProcessDrivetrainLowFreq, ctrl, ctrlTable)
			if not shifted and not errors[2] then errors[2] = tostring(shiftErr) end
			gears[#gears + 1] = IsValid(gearbox) and gearbox.Gear or "-"
		end
		if ticks % SAMPLE_EVERY == 0 and IsValid(baseplate) then speeds[#speeds + 1] = math.Round((baseplate:GetPos() - from):Dot(forward)) .. "@" .. math.Round(math.AngleDifference(baseplate:GetAngles().y, fromYaw)) end
	end)
	timer.Simple(DRIVE_SECONDS / 2, function()
		if not IsValid(baseplate) then return end
		local engine
		for _, ent in ipairs(probe.Ents) do
			if IsValid(ent) and ent:GetClass() == "acf_engine" and ent:GetParent() == baseplate then engine = ent end
		end
		if not engine then Say("drive midway: no engine") return end
		local off = engine.Disabled
		Say("drive midway: engine %.0f rpm, torque %.0f, throttle %s, disabled %s, fuel tanks %d, gearbox torque in %s, driver mod %s, gear %s",
			engine.FlyRPM or 0, engine.Torque or 0, tostring(engine.Throttle), off and (tostring(off.Reason) .. ": " .. tostring(off.Message)) or "no",
			table.Count(engine.FuelTanks or {}),
			IsValid(gearbox) and tostring(gearbox.TotalReqTq) or "-", IsValid(gearbox) and tostring(gearbox.DriverCrewMod) or "-",
			IsValid(gearbox) and tostring(gearbox.Gear) or "-")
	end)
	timer.Simple(DRIVE_SECONDS, function()
		if not IsValid(baseplate) then return end
		local moved = baseplate:GetPos() - from
		Say("drive errors: %s / %s; gears %s", tostring(errors[1]), tostring(errors[2]), table.concat(gears, ""))
		Say("drive distance@yaw turned each second: %s (pitch %.1f)", table.concat(speeds, " "), baseplate:GetAngles().p)
		Say("drive: %.0f u along its forward, %.0f sideways, %.0f u/s at the end (wheels %s)", moved:Dot(forward),
			(moved - forward * moved:Dot(forward)):Length2D(), baseplate:GetVelocity():Length(),
			IsValid(gearbox) and tostring(table.Count(gearbox:ACF_GetUserVar("Wheels") or {})) or "?")
		local engine
		for _, ent in ipairs(probe.Ents) do
			if IsValid(ent) and ent:GetClass() == "acf_engine" and ent:GetParent() == baseplate then engine = ent end
		end
		local contraption = baseplate.CFW_GetContraption and baseplate:CFW_GetContraption()
		local wheelMass = 0
		for wheel in pairs(IsValid(gearbox) and gearbox:ACF_GetUserVar("Wheels") or {}) do
			if IsValid(wheel) then wheelMass = wheelMass + wheel:GetPhysicsObject():GetMass() end
		end
		Say("drive mass: %s kg in all, driven wheels %.0f kg, engine peak torque %s Nm, hull rose %.0f u",
			contraption and tostring(math.Round(contraption.totalMass or 0)) or "?", wheelMass,
			engine and tostring(engine.PeakTorque) or "-", baseplate:GetPos().z - from.z)
		local spins = {}
		for wheel, link in pairs(IsValid(gearbox) and gearbox:ACF_GetUserVar("Wheels") or {}) do
			if IsValid(wheel) then spins[#spins + 1] = string.format("%s%.0f", link.Side == 0 and "L" or "R", link.Vel or 0) end
		end
		Say("drive gearbox: final drive %s, ratio %s, torque in %s, wheel spins %s", tostring(gearbox.FinalDrive), tostring(gearbox.GearRatio),
			tostring(gearbox.TotalReqTq), table.concat(spins, " "))
		local listed, frozen = {}, {}
		for _, ent in ipairs(probe.Ents) do listed[ent] = true end
		for _, ent in ipairs(ents.FindInSphere(baseplate:GetPos(), 200)) do
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) and not IsValid(ent:GetParent()) and not phys:IsMotionEnabled() then
				frozen[#frozen + 1] = ent:GetClass() .. (listed[ent] and "" or "(not ours)")
			end
		end
		Say("drive frozen free parts near: %s; constraints on the baseplate: %d", #frozen > 0 and table.concat(frozen, ", ") or "none",
			#constraint.GetTable(baseplate))
		local gaps = {}
		for wheel in pairs(IsValid(gearbox) and gearbox:ACF_GetUserVar("Wheels") or {}) do
			local down = util.TraceLine({ start = wheel:GetPos(), endpos = wheel:GetPos() - Vector(0, 0, 200), filter = probe.Ents, mask = MASK_SOLID_BRUSHONLY })
			gaps[#gaps + 1] = string.format("w%.0f", down.HitPos:Distance(wheel:GetPos()))
		end
		local mins, maxs = baseplate:OBBMins(), baseplate:OBBMaxs()
		for _, x in ipairs({ maxs.x, 0, mins.x }) do
			local top = baseplate:LocalToWorld(Vector(x, 0, mins.z))
			local down = util.TraceLine({ start = top, endpos = top - Vector(0, 0, 200), filter = probe.Ents, mask = MASK_SOLID_BRUSHONLY })
			gaps[#gaps + 1] = string.format("h%.0f", down.HitPos:Distance(top))
		end
		Say("drive ground: %s", table.concat(gaps, " "))
		local ahead = util.TraceHull({ start = baseplate:GetPos() + Vector(0, 0, 20), endpos = baseplate:GetPos() + Vector(0, 0, 20) + forward * 300,
			mins = Vector(-40, -40, -10), maxs = Vector(40, 40, 30), filter = probe.Ents })
		Say("drive ahead: %s", ahead.Hit and string.format("%s %.0f u in front", IsValid(ahead.Entity) and ahead.Entity:GetClass() or "world", ahead.Fraction * 300) or "clear for 300 u")
		ctrlTable.ActionStates.MoveForward = false
	end)
end
local function Drive()
	for _, ctrl in ipairs(probe.Ents or {}) do
		if IsValid(ctrl) and ctrl:GetClass() == "acf_controller" then DriveOne(ctrl) end
	end
end
if probe.Drive then Drive() return end

-- `tw_live_report chassis fire`: each shown gun holds its trigger for FIRE_SECONDS; reports the rounds it spent and,
-- when none, what ACF says stops it.
local FIRE_SECONDS = 5
local function Fire()
	for _, gun in ipairs(probe.Ents or {}) do
		if IsValid(gun) and gun:GetClass() == "acf_gun" then
			local function Rounds()
				local count = 0
				for crate in pairs(gun:ACF_GetUserVar("Crates") or {}) do count = count + (IsValid(crate) and crate.Ammo or 0) end
				return count
			end
			local before = Rounds()
			gun.TW_Unit = gun.TW_Unit or probe -- TW lets its own units fire with nobody seated (sv_factions.lua acf_lethal)
			gun:TriggerInput("Fire", 1)
			timer.Simple(FIRE_SECONDS, function()
				if not IsValid(gun) then return end
				gun:TriggerInput("Fire", 0)
				Say("fire %s %s mm: %d rounds spent in %d s (%d left), state %s, operational %s, guns can fire %s, reload %.1f s",
					tostring(gun.Weapon), gun.Caliber or 0, before - Rounds(), FIRE_SECONDS, Rounds(), tostring(gun.State),
					tostring(ACF.IsOperational and ACF.IsOperational(gun, gun:GetTable())), tostring(ACF.GunsCanFire), gun.ReloadTime or -1)
				if gun.Disabled then Say("  disabled: %s (%s)", tostring(gun.Disabled.Reason), tostring(gun.Disabled.Message)) end
				for crate in pairs(gun:ACF_GetUserVar("Crates") or {}) do
					if IsValid(crate) and (crate.Disabled or not crate.Load) then
						Say("  crate: load %s, disabled %s (%s)", tostring(crate.Load), tostring(crate.Disabled and crate.Disabled.Reason),
							tostring(crate.Disabled and crate.Disabled.Message))
						local blocker = crate.Disabled and crate.Disabled.Message and tonumber(crate.Disabled.Message:match("%[(%d+)%]"))
						local other = blocker and Entity(blocker)
						if IsValid(other) then
							local at = crate:WorldToLocal(other:GetPos())
							Say("  blocker %s %s (ours %s) at %.0f %.0f %.0f from the crate, %.0f u away; its box %s", other:GetClass(), tostring(other.CrewTypeID),
								tostring(table.HasValue(probe.Ents, other)), at.x, at.y, at.z, at:Length(), tostring(other:OBBMaxs() - other:OBBMins()))
						end
					end
				end
			end)
		end
	end
end
if probe.Fire then Fire() return end
for _, e in ipairs(probe.Ents or {}) do SafeRemoveEntity(e) end
probe.Ents = {}

-- the tank in the middle: on gm_bigcity_improved_lite its rear pastes into a raised kerb at the left spot (STATE 495)
local PICKS = { { class = "tank", seed = 60, tier = 3, livery = "desert" }, { class = "tank", seed = 1, tier = 3, livery = "woodland" },
	{ class = "spg", seed = 3, tier = 3, livery = "winter" } }
-- `tw_live_report chassis show tank6 ifv1 spg3t1` swaps the first picks' class and seed, and the tier when a `t` suffix
-- gives one (the livery stays), to look at a design the usual three do not carry (no colon: the Source console splits
-- arguments at ":"). A `v1` or `v2` suffix (tank4301t2v2) builds the pick as a faction recipe of school slab through the
-- foundry instead: v1 as Foundry.Dupe builds today's tank, v2 as Foundry.DupeV2 (on this thread, a pause of seconds);
-- a further `d` (tank4301t2v2d) dresses version 2 (TW.Dress: chamfered drawn shell, paint groups, octagonal barrel).
for i, arg in ipairs(probe.PickArgs or {}) do
	local class, seed, tier, version, dressed = tostring(arg):match("^(%a+)(%d+)t?(%d*)v?(%d*)(d?)$")
	if class and PICKS[i] then
		PICKS[i] = { class = class, seed = tonumber(seed), tier = tonumber(tier) or PICKS[i].tier, livery = PICKS[i].livery, version = tonumber(version), dress = dressed == "d" }
	end
end
local GAP = 260

local spawn = ents.FindByClass("info_player_start")[1]
local base = (IsValid(spawn) and spawn:GetPos() or Vector(0, 0, 0)) + Vector(0, 0, 60)
local centre
-- A pick's dupe and its drawn barrel's reach ahead of the gun's pivot (-1 when the build does not say), or nil and why.
local function Build(pick)
	if pick.version then
		local recipe = { Class = pick.class, Seed = pick.seed, Tier = pick.tier, Schools = { "slab" }, Livery = pick.livery, Version = pick.version }
		local dupe, why
		if pick.version == 2 then dupe, why = TW.Foundry.DupeV2(recipe, { dress = pick.dress }) else dupe, why = TW.Foundry.Dupe(recipe) end
		return dupe, -1, why
	end
	local design = Layout.Fit(Style.Vehicle(pick.seed, { class = pick.class }), 2)
	local shape = Style.Shape(design, pick.tier)
	local bodies = Plates.Mesh(shape)
	TW.Look.PaintPlates(bodies, shape, pick.tier, pick.seed)
	local dupe = Chassis.Dupe(Chassis.Spec(shape, design.wheels, pick.tier, Layout.Parts(design, shape), design.class, bodies), Slabs.PropSpecs(Slabs.Pack(Slabs.Build(bodies))),
		TW.Look.Parts(bodies, (TW.Kit.Bodies(design, shape, pick.tier, bodies))), TW.Look.Paints(pick.livery, pick.tier),
		TW.Marks.Find(shape, pick.tier, bodies, pick.livery, pick.seed))
	return dupe, shape.barrel + 4 -- the drawn barrel's muzzle ahead of the gun's pivot (Style.Silhouette)
end
for i, pick in ipairs(PICKS) do
	local started = SysTime()
	local dupe, barrelEnd, why = Build(pick)
	Say("%s seed %d tier %d%s built in %.0f ms%s", pick.class, pick.seed, pick.tier, pick.version and (" v" .. pick.version .. (pick.dress and " dressed" or "")) or "",
		(SysTime() - started) * 1000, dupe and "" or (": " .. tostring(why)))
	local from = base + Vector((i - 2) * GAP, 0, 0)
	local hit = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
	local made = dupe and hit.Hit and TW.Paste.Run(dupe, hit.HitPos + Vector(0, 0, -Chassis.GROUND), Angle(0, 0, 0))
	if not made then Say("%s: no ground or paste failed", pick.class) else
		Say("%s pasted at %d %d %d, facing north", pick.class, hit.HitPos.x, hit.HitPos.y, hit.HitPos.z) -- where to aim a camera
		local counts = {}
		for _, e in ipairs(made) do
			probe.Ents[#probe.Ents + 1] = e
			counts[e:GetClass()] = (counts[e:GetClass()] or 0) + 1
		end
		local list = {}
		for class, n in pairs(counts) do list[#list + 1] = class .. " x" .. n end
		Say("%s seed %d tier %d: %s", pick.class, pick.seed, pick.tier, table.concat(list, ", "))
		local buried = {} -- a prop lit from an origin inside the world draws black
		for _, e in ipairs(made) do
			if bit.band(util.PointContents(e:GetPos()), CONTENTS_SOLID) ~= 0 then buried[#buried + 1] = e:GetClass() .. " " .. e:EntIndex() end
		end
		Say("%s origins in the world: %s", pick.class, #buried > 0 and table.concat(buried, ", ") or "none")
		-- what each turret drive carries (ACF moves a drive's children onto its rotator)
		for _, e in ipairs(made) do
			if e:GetClass() == "acf_turret" then
				local carried = {}
				for _, holder in ipairs({ e, e.Rotator }) do
					for _, child in ipairs(IsValid(holder) and holder:GetChildren() or {}) do
						if child ~= e.Rotator then carried[#carried + 1] = child:GetClass() end
					end
				end
				Say("  %s %s carries: %s", e:GetModel():match("t_%a+") or "?", tostring(e.Turret), table.concat(carried, ", "))
				local motor, gyro = e.ACF_GetUserVar and e:ACF_GetUserVar("Motor"), e.ACF_GetUserVar and e:ACF_GetUserVar("Gyro")
				Say("    motor %s (placement %s, active %s), gyro %s", tostring(motor), IsValid(motor) and tostring(motor.ValidPlacement) or "-",
					IsValid(motor) and tostring(motor:IsActive()) or "-", tostring(gyro))
			end
		end
		-- ACF's paste tests on the baseplate (ARSENAL A11: all pass, none suppressed), once the contraption exists
		local baseplate, class = made[1], pick.class
		timer.Simple(3, function()
			if not (IsValid(baseplate) and ACF.RunAllBaseplateAutotests) then return end
			-- the drivetrain's link, tried again for ACF's reason, with each shaft end's position along the hull
			local engine, gearbox
			for _, e in ipairs(made) do
				if IsValid(e) and e:GetClass() == "acf_engine" then engine = e end
				if IsValid(e) and e:GetClass() == "acf_gearbox" then gearbox = e end
			end
			if engine and gearbox and engine.Out and gearbox.In then
				local _, reason = engine:Link(gearbox)
				local out, input = engine:LocalToWorld(engine.Out.Pos), gearbox:LocalToWorld(gearbox.In.Pos)
				Say("%s drivetrain: %s; engine at %.0f, its output at %.0f; gearbox at %.0f, its input at %.0f (y)", class, tostring(reason),
					engine:GetPos().y, out.y, gearbox:GetPos().y, input.y)
			end
			-- the main gun: its calibre, crates, and who loads it
			for _, e in ipairs(made) do
				if IsValid(e) and e:GetClass() == "acf_gun" then
					local crates, rounds, size, speed = 0, 0, "-", 0
					for crate in pairs(e:ACF_GetUserVar("Crates") or {}) do
						crates, rounds = crates + 1, rounds + (crate.Ammo or 0)
						local extent = crate:OBBMaxs() - crate:OBBMins()
						size = string.format("%.0fx%.0fx%.0f", extent.x, extent.y, extent.z)
						speed = crate.BulletData and crate.BulletData.MuzzleVel or 0
					end
					local held = false
					for _, ctrl in ipairs(made) do
						if IsValid(ctrl) and ctrl:GetClass() == "acf_controller" and (ctrl:ACF_GetUserVar("Guns") or {})[e] then held = true end
					end
					local loaders = 0
					for _, crew in ipairs(made) do
						if IsValid(crew) and crew:GetClass() == "acf_crew" and (crew:ACF_GetUserVar("Targets") or {})[e] then loaders = loaders + 1 end
					end
					Say("%s gun: %s %s mm, model %s; crates %d (%s, %d rounds, %.0f m/s); crew on it %d, autoloader %s; controller has it %s", class, tostring(e.Weapon),
						tostring(e.Caliber), e:GetModel(), crates, size, rounds, speed, loaders, tostring(IsValid(e.Autoloader)), tostring(held))
					local trunnion = e:GetParent()
					local muzzleAhead = (e.Muzzle and IsValid(trunnion)) and (e:LocalToWorld(e.Muzzle) - trunnion:GetPos()):Dot(e:GetForward()) or -1
					Say("%s muzzle: ACF's %.0f u ahead of the pivot; the drawn barrel ends %.0f u ahead", class, muzzleAhead, barrelEnd)
					local crateParent
					for _, crate in ipairs(made) do
						if IsValid(crate) and crate:GetClass() == "acf_ammo" then
							crateParent = crate:GetParent()
							if not (e:ACF_GetUserVar("Crates") or {})[crate] then
								local _, why = e:Link(crate)
								Say("%s crate link refused: %s", class, tostring(why))
							end
						end
					end
					local propagator = e.FindPropagator and e:FindPropagator(crateParent)
					Say("%s parents: gun on %s, crate on %s, the gun's propagator %s", class, IsValid(trunnion) and trunnion:GetClass() or "-",
						IsValid(crateParent) and crateParent:GetClass() or "-", IsValid(propagator) and propagator:GetClass() or "-")
				end
			end
			local results, faults = ACF.RunAllBaseplateAutotests(baseplate)
			local failed = {}
			for _, result in ipairs(results) do
				if not result.OK then
					local first = istable(result.Results) and result.Results[1]
					failed[#failed + 1] = result.Test.ID .. " (" .. tostring(first and first.Msg or result.Results) .. ")"
				end
			end
			Say("%s autotests: %d run, %d faults%s", class, #results, faults, #failed > 0 and ": " .. table.concat(failed, "; ") or "")
		end)
		probe.Spots = probe.Spots or {}
		probe.Spots[i] = hit.HitPos + Vector(0, 0, 40)
		if i == 2 then centre = probe.Spots[i] probe.Centre = centre end
	end
end

local ply = player.GetAll()[1]
if not IsValid(ply) or not centre then Say("no player to stand in front (players: %d)", player.GetCount()) return end
local eye = centre + Vector(-260, 520, 90) -- ahead and to the left, a three-quarter view of the fronts
ply:SetPos(eye - Vector(0, 0, 64))
ply:SetEyeAngles((centre - eye):Angle())
Say("stood %s at %s", ply:Nick(), tostring(eye))
