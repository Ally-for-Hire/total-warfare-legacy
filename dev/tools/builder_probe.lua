-- Function checks for generated vehicles on a headless clone (dev/tools/builder_bench.py copies this into its autorun).
-- For each case and builder: build, paste, weigh, read the armour (Rival.FaceRead, Matchup.Through), turn the turret,
-- fire, drive on the flat and up a ramp. One JSON row per vehicle in data/tw_selftest/result.txt.
if not SERVER then return end

local DIR = "tw_selftest"
local Rows, Errors, Done = {}, {}, false
local SLOPES = { 4, 8, 12, 15 }

local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}

hook.Add("OnLuaError", "builder_probe", function(err) if #Errors < 40 then Errors[#Errors + 1] = tostring(err) end end)

local function Write(reason)
	file.Write(DIR .. "/result.txt", util.TableToJSON({ reason = reason, rows = Rows, errors = Errors }, true))
	file.Write(DIR .. "/done.txt", reason)
	Done = true
	print("[BUILDER] DONE " .. reason)
end

-- A script of steps run in one coroutine; Wait yields for game seconds.
local function Wait(seconds)
	local untilT = CurTime() + seconds
	while CurTime() < untilT do coroutine.yield() end
end

local function Cases()
	local style = TW.Foundry.STYLES.civil_protection
	local function Recipe(class, extra)
		local r = { Class = class, Seed = 40961, Tier = 2, Livery = style.Livery, Schools = style.Schools, Bias = style.Bias, Form = style.Form }
		for k, v in pairs(extra or {}) do r[k] = v end
		return r
	end
	-- Threat: the armour the gun must get through (the Rival's field); front: what the front must stop (the war's table).
	return {
		{ name = "tank", recipe = Recipe("tank"), front = 400, kill = 400 },
		{ name = "ifv", recipe = Recipe("ifv"), front = 60, kill = 60 },
		{ name = "apc", recipe = Recipe("apc"), front = 15, kill = 15 },
		{ name = "hunter_gun", recipe = Recipe("tank", { Threat = 300 }), front = 400, kill = 300 },
		{ name = "hunter_missile", recipe = Recipe("ifv", { Missile = "hellfire", Threat = 600 }), front = 60, kill = 600 },
	}
end

-- Open, level ground far enough from any ledge to drive on: the widest such disk among a grid of candidates.
local function Ground()
	local function Down(x, y)
		local tr = util.TraceLine({ start = Vector(x, y, 4000), endpos = Vector(x, y, -30000), mask = MASK_SOLID_BRUSHONLY })
		if not util.IsInWorld(tr.HitPos + Vector(0, 0, 8)) or tr.StartSolid or tr.HitSky then return nil end
		return tr.HitPos, tr.HitNormal
	end
	for _, radius in ipairs({ 6000, 5000, 4000, 3000 }) do
		for x = -10000, 10000, 2000 do
			for y = -10000, 10000, 2000 do
				local at, normal = Down(x, y)
				local flat = at and normal.z > 0.999
				for dx = -radius, radius, 500 do
					if not flat then break end
					for dy = -radius, radius, 500 do
						if dx * dx + dy * dy <= radius * radius then
							local p = Down(x + dx, y + dy)
							if not p or math.abs(p.z - at.z) > 2 then flat = false break end
						end
					end
				end
				if flat then print("[BUILDER] ground", at, radius) return at end
			end
		end
	end
	error("no open level ground on this map")
end

local Spot

local function Build(case, which, row)
	local setting = GetConVar("tw_builder")
	if setting then setting:SetInt(which == "new" and 1 or 0) elseif which == "new" then error("no tw_builder setting") end
	local recipe = table.Copy(case.recipe)
	local id = "bench:" .. case.name .. ":" .. which
	-- the overlap settler's time and what it could not part, separated out of the build
	if not TW.Fit.BenchSettle then
		TW.Fit.BenchSettle = TW.Fit.Settle
		TW.Fit.Settle = function(dupe)
			local found, pairsBefore = TW.Fit.Overlaps(dupe), {}
			local before = #found
			for i = 1, math.min(before, 12) do
				local p = found[i]
				local a, b = dupe.Entities[p.ia].PhysicsObjects[0].Pos, dupe.Entities[p.ib].PhysicsObjects[0].Pos
				pairsBefore[i] = string.format("%s(%.0f,%.0f,%.0f) x %s(%.0f,%.0f,%.0f) %.1f", p.a, a.x, a.y, a.z, p.b, b.x, b.y, b.z, p.depth)
			end
			local t1 = SysTime()
			local left = TW.Fit.BenchSettle(dupe)
			TW.Fit.Last = { before = before, pairs = pairsBefore, ms = math.Round((SysTime() - t1) * 1000), left = {} }
			for i = 1, math.min(#left, 12) do TW.Fit.Last.left[i] = string.format("%s x %s %.1f", left[i].a, left[i].b, left[i].depth) end
			return left
		end
	end
	TW.Fit.Last = nil
	local t0 = SysTime()
	if which == "old" and recipe.Class == "tank" and not recipe.Threat then -- today's war fields the version 2 tank
		local dupe, why = TW.Foundry.DupeV2(recipe)
		if dupe then
			TW.Foundry.V2Built[table.concat({ recipe.Class, tostring(recipe.Seed), tostring(recipe.Tier), tostring(recipe.Livery) }, ":")] = dupe
			row.version = 2
		else
			row.v2_refused = tostring(why)
			recipe.Version = 1
		end
	elseif which ~= "new" then
		recipe.Version = 1
	end
	local entry = { ID = id, Name = id, Type = TW.Foundry.TYPES[recipe.Class], Mobility = "Tracked", Enabled = true, Generated = recipe }
	TW.Vehicles.Cache[id] = nil
	local cache, why = TW.Vehicles.Decode(entry)
	row.build_ms = math.Round((SysTime() - t0) * 1000, 1)
	row.settle = TW.Fit.Last
	if not cache then error("decode: " .. tostring(why)) end
	return entry
end

local function Paste(entry, row)
	local list, controllers, err, finished
	local t0 = SysTime()
	local ok, why = TW.Vehicles.SpawnAsync(entry, Spot + Vector(0, 0, 4), 0, function() return true end, function(items, ctrls, e, job)
		list, controllers, err, finished = items, ctrls, e, true
		row.paste_ms = math.Round((SysTime() - t0) * 1000)
		row.paste_worst_tick_ms = job and math.Round(job.MaxMs or 0, 1)
	end)
	if not ok then error("paste: " .. tostring(why)) end
	while not finished do coroutine.yield() end
	if not list then error("paste: " .. tostring(err)) end
	return list, controllers
end

local function Count(list, row)
	local by, mass, disabled = {}, 0, {}
	for _, ent in ipairs(list) do
		if IsValid(ent) then
			by[ent:GetClass()] = (by[ent:GetClass()] or 0) + 1
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then mass = mass + phys:GetMass() end
			if ent.Disabled then
				disabled[#disabled + 1] = ent:GetClass() .. " " .. tostring(ent.Caliber or ent.CrewTypeID or "") .. ": " .. tostring(ent.Disabled.Reason)
					.. " - " .. tostring(ent.Disabled.Message)
			end
		end
	end
	row.ents, row.by_class, row.tonnes, row.disabled = #list, by, math.Round(mass / 1000, 2), disabled
end

local function Armour(list, plate, row)
	local set, lo, hi = {}, Vector(1e9, 1e9, 1e9), Vector(-1e9, -1e9, -1e9)
	for _, ent in ipairs(list) do
		if IsValid(ent) then
			set[ent] = true
			local a, b = ent:WorldSpaceAABB()
			lo = Vector(math.min(lo.x, a.x), math.min(lo.y, a.y), math.min(lo.z, a.z))
			hi = Vector(math.max(hi.x, b.x), math.max(hi.y, b.y), math.max(hi.z, b.z))
		end
	end
	local centre, half = (lo + hi) / 2, (hi - lo) / 2
	local fwd = plate:GetForward()
	fwd.z = 0
	fwd:Normalize()
	local veh = { Root = plate, Con = { ents = set } }
	local size = { Centre = plate:WorldToLocal(centre), Along = math.abs(fwd.x) * half.x + math.abs(fwd.y) * half.y,
		Across = math.abs(fwd.y) * half.x + math.abs(fwd.x) * half.y, Height = half.z * 2 }
	row.size_u = { math.Round(size.Along * 2), math.Round(size.Across * 2), math.Round(size.Height) }
	row.faces = {}
	for face, deg in pairs({ front = 0, side = 90, rear = 180 }) do
		local mm, heat = TW.Rival.FaceRead(veh, size, face)
		-- which vital parts a level ray from this face gets to at all
		local a = math.rad(math.deg(math.atan2(fwd.y, fwd.x)) + deg)
		local out = Vector(math.cos(a), math.sin(a), 0)
		local across = Vector(-out.y, out.x, 0)
		local span, reach = face == "side" and size.Along or size.Across, math.max(size.Along, size.Across) + 60
		local reached = { acf_crew = {}, acf_ammo = {} }
		local before = {} -- mm in front of the first crew or ammo, on every ray that gets to one
		for up = -6, 6 do
			for over = -8, 8 do
				local from = centre + out * reach + across * (span * over / 8.5) + Vector(0, 0, size.Height * up / 13)
				local kinetic, _, vital = TW.Matchup.Through(function(e) return set[e] end, from, -out, reach * 2)
				if vital then before[#before + 1] = kinetic end
				local passed = {}
				for _ = 1, 40 do
					local tr = util.TraceLine({ start = from, endpos = from - out * reach * 2, ignoreworld = true,
						filter = function(e) return set[e] and not passed[e] end })
					local e = tr.Entity
					if not (tr.Hit and IsValid(e)) then break end
					passed[e] = true
					if reached[e:GetClass()] then reached[e:GetClass()][e] = true break end
				end
			end
		end
		row.faces[face] = { mm = mm and math.Round(mm), heat = heat and math.Round(heat),
			crew = table.Count(reached.acf_crew), ammo = table.Count(reached.acf_ammo) }
		table.sort(before)
		row.faces[face].rays = #before
		row.faces[face].least = before[1] and math.Round(before[1])
		row.faces[face].median = before[1] and math.Round(before[math.ceil(#before / 2)])
	end
end

-- Vital parts behind armour. Points, Dirs and Read are the containment check of tw_selftest_probe.lua (contain_bench),
-- the same measurement (only the local names differ), so both generators are scored alike.
local Contain
do
local VITAL = { acf_crew = true, acf_ammo = true, acf_engine = true, acf_gearbox = true, acf_fueltank = true, acf_gun = true }
local Dirs = {}
for I = 0, 47 do -- even directions on the sphere (Fibonacci)
	local Z = 1 - (I + 0.5) / 24
	local R, Phi = math.sqrt(math.max(0, 1 - Z * Z)), I * math.pi * (3 - math.sqrt(5))
	Dirs[#Dirs + 1] = Vector(R * math.cos(Phi), R * math.sin(Phi), Z)
end
local function Points(en)
	local loValue, hiValue = en:OBBMins(), en:OBBMaxs()
	if en:GetClass() == "acf_gun" then hiValue = Vector(loValue.x <= 0 and math.min(0, loValue.x + (hiValue.x - loValue.x) * 0.3) or loValue.x + (hiValue.x - loValue.x) * 0.2, hiValue.y, hiValue.z) end
	local c, h = (loValue + hiValue) / 2, (hiValue - loValue) / 2 * 0.8
	local outValue = { c }
	for _, off in ipairs({ Vector(h.x, 0, 0), Vector(-h.x, 0, 0), Vector(0, h.y, 0), Vector(0, -h.y, 0), Vector(0, 0, h.z), Vector(0, 0, -h.z) }) do outValue[#outValue + 1] = c + off end
	for iValue, pValue in ipairs(outValue) do outValue[iValue] = en:LocalToWorld(pValue) end
	return outValue
end
local function Read(ownValue, part)
	local resValue = { exposed = 0, covered = 0, unread = 0, exposed_below = 0, rays_below = 0 }
	for _, pValue in ipairs(Points(part)) do
		for _, d in ipairs(Dirs) do
			local startValue, passedValue, armour, verdict = pValue + d * 600, {}, false, "unread"
			for _ = 1, 40 do
				local trValue = util.TraceLine({ start = startValue, endpos = pValue - d, ignoreworld = true, filter = function(en) return ownValue[en] and not passedValue[en] end })
				local en = trValue.Hit and trValue.Entity
				if not (en and IsValid(en)) then break end
				if en == part then verdict = armour and "covered" or "exposed" break end
				if en:GetClass() == "starfall_prop" then armour = true end
				passedValue[en] = true
			end
			resValue[verdict] = resValue[verdict] + 1
			if d.z < -0.3 and verdict ~= "unread" then -- the shot comes up from below the hull (mines, a crest)
				resValue.rays_below = resValue.rays_below + 1
				if verdict == "exposed" then resValue.exposed_below = resValue.exposed_below + 1 end
			end
		end
	end
	return resValue
end
	function Contain(list, row)
		local own, by = {}, {}
		for _, ent in ipairs(list) do if IsValid(ent) then own[ent] = true end end
		for _, ent in ipairs(list) do
			if IsValid(ent) and VITAL[ent:GetClass()] then
				local res, key = Read(own, ent), ent:GetClass():sub(5)
				local sum = by[key] or { exposed = 0, covered = 0 }
				sum.exposed, sum.covered = sum.exposed + res.exposed, sum.covered + res.covered
				by[key] = sum
				coroutine.yield()
			end
		end
		local exposed, total = 0, 0
		row.contain = {}
		for key, sum in pairs(by) do
			local rays = sum.exposed + sum.covered
			row.contain[key] = rays > 0 and math.Round(100 * sum.exposed / rays, 1) or -1
			exposed, total = exposed + sum.exposed, total + rays
		end
		row.exposed_pct = total > 0 and math.Round(100 * exposed / total, 2) or -1
	end
end

-- The vehicle as its driver: what sv_unit_spawn.lua does to the controller.
local function Take(list, controllers)
	local ctrl = controllers[1]
	local t = ctrl:GetTable()
	ctrl:SetDisableMobility(false)
	ctrl:SetDisableFiring(false)
	ctrl:SetDisableAIOCam(false)
	TW.Carry.Free(list)
	t.KeyStates, t.ActionStates = {}, {}
	t.Active, t.TurretLocked = true, false
	t.CamParent, t.CamOffset = ctrl, vector_origin
	ctrl:AnalyzeCams()
	TW.ACFEach(t, "Turrets", function(turret) turret:TriggerInput("Active", true) end)
	for engine in pairs(t.Engines or {}) do if IsValid(engine) then engine:TriggerInput("Active", true) end end
	local gearbox = TW.ACFLink(t, "Gearbox")
	if IsValid(gearbox) then gearbox:TriggerInput("Gear", 1) end
	return ctrl, t
end

-- One second of game time is many of these; aim is a world point.
local function Run(ctrl, t, seconds, aim, sample)
	local stop, nextShift, nextSample = CurTime() + seconds, 0, CurTime()
	while CurTime() < stop do
		if not IsValid(ctrl) then error("controller removed") end
		t.HitPos = aim
		ctrl:ProcessTurrets(t, aim)
		ctrl:ProcessDrivetrain(t)
		ctrl:ProcessGuns(t)
		if IsValid(TW.ACFLink(t, "GuidanceComputer")) then ctrl:ProcessGuidance(t) end
		if CurTime() >= nextShift then
			nextShift = CurTime() + 0.3
			ctrl:ProcessDrivetrainLowFreq(t)
		end
		if sample and CurTime() >= nextSample then nextSample = CurTime() + 0.25 sample() end
		coroutine.yield()
	end
end

-- Rounds that really left: each gun's own Shoot, and ACF's launch hook for missiles.
local Shots = {}
local function Counted(list)
	for _, ent in ipairs(list) do
		if IsValid(ent) and ent:GetClass() == "acf_gun" then
			local shoot, key = ent.Shoot, tostring(math.Round(tonumber(ent.Caliber) or 0)) .. "mm"
			ent.Shoot = function(self, ...)
				Shots[key] = (Shots[key] or 0) + 1
				return shoot(self, ...)
			end
		end
	end
end
hook.Add("ACF_OnLaunchMissile", "builder_probe", function() Shots.missile = (Shots.missile or 0) + 1 end)

local function Turret(list, ctrl, t, plate, row)
	local gun = ctrl:GetGun1()
	if not IsValid(gun) then row.turret = { err = "no gun linked" } return end
	local function Yaw() return math.NormalizeAngle(gun:GetForward():Angle().y - plate:GetForward():Angle().y) end
	local aim = plate:GetPos() + plate:GetRight() * 4000 + Vector(0, 0, 60)
	local want = math.NormalizeAngle((aim - gun:GetPos()):Angle().y - plate:GetForward():Angle().y)
	local from, last, lastT, best, arrived = Yaw(), Yaw(), CurTime(), 0, nil
	local began = CurTime()
	Run(ctrl, t, 12, aim, function()
		local now, at = CurTime(), Yaw()
		best = math.max(best, math.abs(math.AngleDifference(at, last)) / math.max(now - lastT, 0.01))
		last, lastT = at, now
		if not arrived and math.abs(math.AngleDifference(at, want)) < 3 then arrived = now - began end
	end)
	row.turret = { turned = math.Round(math.abs(math.AngleDifference(Yaw(), from))), off = math.Round(math.abs(math.AngleDifference(Yaw(), want)), 1),
		deg_s = math.Round(best, 1), s_to_90 = arrived and math.Round(arrived, 1) }
	-- fire where the gun now points
	Shots = {}
	t.ActionStates.Fire1, t.ActionStates.Fire2, t.ActionStates.Fire3 = true, true, true
	for _ = 1, 24 do -- a press is consumed by the controller: hold it
		t.ActionStates.Fire1, t.ActionStates.Fire2, t.ActionStates.Fire3 = true, true, true
		Run(ctrl, t, 0.5, aim)
	end
	t.ActionStates.Fire1, t.ActionStates.Fire2, t.ActionStates.Fire3 = false, false, false
	Run(ctrl, t, 0.3, aim)
	row.fired = table.Copy(Shots)
	-- what each weapon says about itself, for a gun that stayed silent
	row.weapons = {}
	for _, ent in ipairs(list) do
		if IsValid(ent) and (ent:GetClass() == "acf_gun" or ent:GetClass() == "acf_rack") then
			local crates, rounds = 0, 0
			for crate in pairs(ent:ACF_GetUserVar("Crates") or {}) do
				if IsValid(crate) then crates, rounds = crates + 1, rounds + (tonumber(crate.Amount) or 0) end
			end
			row.weapons[#row.weapons + 1] = string.format("%.0fmm %s state %s crates %d rounds %d", tonumber(ent.Caliber) or 0, ent:GetClass(), tostring(ent.State), crates, rounds)
		end
	end
end

local function Drive(list, ctrl, t, plate, row)
	local function Aim() return plate:GetPos() + plate:GetForward() * 4000 end
	local start, top, trail, ticks = plate:GetPos(), 0, {}, 0
	-- once a second: distance, height change, speed, how upright
	local function Trace()
		if ticks % 4 == 0 then
			local at = plate:GetPos()
			trail[#trail + 1] = string.format("%.0f %.0f %.0f %.2f", at:Distance2D(start), at.z - start.z, plate:GetVelocity():Length2D() * 0.09144, plate:GetUp().z)
		end
		ticks = ticks + 1
	end
	t.ActionStates.MoveForward = true
	Run(ctrl, t, 10, Aim(), function() t.ActionStates.MoveForward = true top = math.max(top, plate:GetVelocity():Length2D()) Trace() end)
	t.ActionStates.MoveForward, t.ActionStates.Brake = false, true
	Run(ctrl, t, 3, Aim(), Trace)
	t.ActionStates.Brake = false
	row.trail = trail
	row.flat = { u = math.Round(plate:GetPos():Distance2D(start)), top_kmh = math.Round(top * 0.09144, 1), upright = math.Round(plate:GetUp().z, 2) }

	Wait(1)
	local was = physenv.GetGravity()
	local g = was:Length()
	row.slope = { steps = {}, climbs_deg = 0 }
	for _, deg in ipairs(SLOPES) do
		if plate:GetUp().z < 0.8 then row.slope.steps[#row.slope.steps + 1] = deg .. ": not upright" break end
		local fwd = plate:GetForward()
		fwd.z = 0
		fwd:Normalize()
		local rad = math.rad(deg)
		physenv.SetGravity(-fwd * (g * math.sin(rad)) + Vector(0, 0, -g * math.cos(rad)))
		for _, ent in ipairs(list) do
			if IsValid(ent) then
				local p = ent:GetPhysicsObject()
				if IsValid(p) then p:Wake() end
			end
		end
		local from = plate:GetPos()
		t.ActionStates.MoveForward = true
		Run(ctrl, t, 8, Aim(), function() t.ActionStates.MoveForward = true end)
		local climbed = (plate:GetPos() - from):Dot(fwd)
		t.ActionStates.MoveForward, t.ActionStates.Brake = false, true
		local held = plate:GetPos()
		Run(ctrl, t, 3, Aim())
		t.ActionStates.Brake = false
		physenv.SetGravity(was)
		local back, up = -(plate:GetPos() - held):Dot(fwd), plate:GetUp().z
		row.slope.steps[#row.slope.steps + 1] = string.format("%d: climbed %.0f, braked back %.0f, upright %.2f", deg, climbed, back, up)
		if climbed < 100 or up < 0.8 then break end
		row.slope.climbs_deg = deg
		Wait(1)
	end
	physenv.SetGravity(was)
end

local function One(case, which)
	local row = { case = case.name, builder = which, want_front = case.front, want_kill = case.kill }
	Rows[#Rows + 1] = row
	local entry = Build(case, which, row)
	local list, controllers = Paste(entry, row)
	Wait(3) -- ACF's links and armour setup
	Count(list, row)
	local planned = 0
	for _, e in pairs((TW.Vehicles.Cache[entry.ID] and TW.Vehicles.Cache[entry.ID].Dupe or {}).Entities or {}) do
		if e.Class == "starfall_prop" then planned = planned + 1 end
	end
	row.armour_props = { planned = planned, pasted = row.by_class.starfall_prop or 0 }
	local plate
	for _, ent in ipairs(list) do if IsValid(ent) and ent:GetClass() == "acf_baseplate" then plate = ent end end
	local ctrl, t = Take(list, controllers)
	Wait(3)
	row.settled_upright = math.Round(plate:GetUp().z, 2)
	Armour(list, plate, row)
	Contain(list, row)
	row.crates = {} -- each crate's real box, in the baseplate's frame: size, then centre
	for _, ent in ipairs(list) do
		if IsValid(ent) and ent:GetClass() == "acf_ammo" then
			local size, at = ent:OBBMaxs() - ent:OBBMins(), plate:WorldToLocal(ent:LocalToWorld(ent:OBBCenter()))
			local ahead, right = plate:WorldToLocal(plate:GetPos() + ent:GetForward()), plate:WorldToLocal(plate:GetPos() + ent:GetRight())
			row.crates[#row.crates + 1] = string.format("size %.0f %.0f %.0f at %.0f %.0f %.0f forward %.0f %.0f %.0f right %.0f %.0f %.0f",
				size.x, size.y, size.z, at.x, at.y, at.z, ahead.x, ahead.y, ahead.z, right.x, right.y, right.z)
		end
	end
	local gun = ctrl:GetGun1()
	row.gun = IsValid(gun) and { caliber = gun.Caliber, pen = TW.Matchup.RoundPen(gun.BulletData) and math.Round(TW.Matchup.RoundPen(gun.BulletData)) }
	-- the best penetration ACF gives each crate's round, against what the gun was asked to get through
	row.pens = {}
	for _, ent in ipairs(list) do
		if IsValid(ent) and ent:GetClass() == "acf_ammo" then
			local pen = TW.Matchup.RoundPen(ent.BulletData)
			local data = ent.BulletData or {}
			row.pens[#row.pens + 1] = string.format("%.0fmm %s pen %s", (data.Caliber or 0) * 10, tostring(data.Type), pen and math.Round(pen) or "?")
		end
	end
	Counted(list)
	Turret(list, ctrl, t, plate, row)
	Drive(list, ctrl, t, plate, row)
	Count(list, row)
	t.Active = false
	TW.Vehicles.RemoveEnts(list)
	Wait(2)
end

local Script = coroutine.create(function()
	Wait(8)
	RunConsoleCommand("tw_enabled", "1")
	ACF.LethalEntityPlayerChecks = false
	Spot = Ground()
	for _, case in ipairs(Cases()) do
		for _, which in ipairs({ "old", "new" }) do
			if (not Job.only or Job.only == case.name) and (not Job.builder or Job.builder == which) then
				local co = coroutine.create(One)
				local ok, err = coroutine.resume(co, case, which)
				while ok and coroutine.status(co) ~= "dead" do
					coroutine.yield()
					ok, err = coroutine.resume(co)
				end
				if not ok then Rows[#Rows].err = tostring(err) Errors[#Errors + 1] = tostring(err) .. "\n" .. debug.traceback(co) end
				file.Write(DIR .. "/progress.txt", case.name .. " " .. which)
				for _, class in ipairs({ "acf_baseplate", "prop_physics" }) do
					for _, ent in ipairs(ents.FindByClass(class)) do if not ent:CreatedByMap() then ent:Remove() end end
				end
				Wait(2)
			end
		end
	end
	Write("done")
end)

hook.Add("Tick", "builder_probe", function()
	if Done or not TW or not TW.Vehicles then return end
	if coroutine.status(Script) == "dead" then return end
	local ok, err = coroutine.resume(Script)
	if not ok then
		Errors[#Errors + 1] = tostring(err) .. "\n" .. debug.traceback(Script)
		Write("probe error")
	end
end)
