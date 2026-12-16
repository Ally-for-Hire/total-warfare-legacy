-- Version 2 tanks pasted in the real game with the installed ACF-3, against their plan. Three of today's tanks (tiers 1-3)
-- run first, so a difference is read against how today's dupes fare; then one version 2 tank per designer school the
-- foundry maps (Foundry.Brief), at designer levels 1 and 2. Each case pastes its dupe with TW.Paste.Run, prints one
-- "[TW-V2]" row per ACF part (planned and live position and size, how far the live box reaches outside the planned one,
-- ACF's disabled state and hints), then the links, the
-- crew, the reload and the mass, and asserts last, so a failing run still prints the whole story.
-- Positions and sizes are read at once after the paste, relative to the baseplate (entity 1), in the dupe's frame (the
-- paste angle is zero). ACF's disabled state and hints are read after the paste settles: ACF's overlap sampler visits one
-- convex every 0.1 s (ACF-3 lua/acf/combat/overlap_check_sv.lua), so the wait is 0.1 s x the convexes x 3, at most 60 s.
-- ACF fields read here, each cited where ACF-3 sets it:
--   Disabled = { Reason, Message }          lua/acf/core/legality/state_sv.lua (Apply)
--   ACF_Hints = { [id] = data }             lua/acf/core/hints/state_sv.lua (Hints.Set)
--   CrewModelID user var (unknown ids become "Sitting"), SpaceEff, TotalEff   lua/entities/acf_crew/init.lua
--   ReloadTime                              lua/entities/acf_gun/init.lua
--   engine user var Gearboxes { [gearbox] = link }   lua/entities/acf_engine/init.lua
--   autoloader user var AmmoCrates { [crate] = true }   lua/entities/acf_autoloader/init.lua
--   gearbox Wheels and gun Crates in ACF_LiveData (TW.ACFLink)   lua/entities/acf_gearbox/init.lua, acf_gun/init.lua
--   contraption totalMass (CFW_GetContraption)   lua/acf/contraption/contraption_sv.lua
-- The remote screen's, the controller's and the autoloader's gun links are read the same way and are unverified.
local POSITION_TOLERANCE = 0.5
local SIZE_TOLERANCE = 0.5
local SETTLE_PER_CONVEX = 0.1 * 3
local SETTLE_MAX = 60
local RELOAD_MARGIN = 2
local CASE_TIMEOUT = 120

local V1_TANKS = { { tier = 1, seed = 4101 }, { tier = 2, seed = 4102 }, { tier = 3, seed = 4103 } }
-- One per designer school the foundry maps, at designer levels 1 (tier 2) and 2 (tier 3).
local V2_TANKS = { { school = "slab", tier = 2, seed = 4201 }, { school = "heavy", tier = 3, seed = 4202 }, { school = "dome", tier = 2, seed = 4203 },
	{ school = "cast", tier = 3, seed = 4204 }, { school = "unmanned", tier = 2, seed = 4205 }, { school = "front", tier = 3, seed = 4206 } }

local function Ready()
	return ACF ~= nil and TW and TW.Paste and TW.Paste.Run and TW.Foundry and TW.Foundry.DupeV2 and TW.Pack and TW.Designer ~= nil
end

-- Foundry.DupeV2 and Pack.Design yield through TW.Yield whenever a coroutine runs them (sv_tick.lua), and a case's coroutine
-- is not a TW job, so nothing would resume it: they run in their own coroutine here, resumed until it ends.
local function RunToEnd(fn, ...)
	local co = coroutine.create(fn)
	local ok, first, second = coroutine.resume(co, ...)
	while ok and coroutine.status(co) ~= "dead" do ok, first, second = coroutine.resume(co) end
	if not ok then return nil, tostring(first) end
	return first, second
end

-- ACF defines Contraption.SetModel and Contraption.SetMass one second after Initialize (ACF-3
-- lua/acf/contraption/contraption_sv.lua, the "ACF Meta Detour" Initialize hook's timer), and every ACF part's spawn calls
-- them, so nothing is pasted before both exist. Prints one failure row when they never appear.
local ACF_READY_TIMEOUT = 15
local function WaitForAcf(label)
	local function Ready()
		local contraption = ACF and ACF.Contraption
		return contraption ~= nil and isfunction(contraption.SetModel) and isfunction(contraption.SetMass)
	end
	if TWTest.WaitUntil(Ready, ACF_READY_TIMEOUT) then return true end
	print(string.format("[TW-V2] %s ACF not ready: ACF.Contraption.SetModel and SetMass still missing after %d s", label, ACF_READY_TIMEOUT))
	return false
end

local function Show(v)
	if v == nil then return "-" end
	if type(v) == "number" then return string.format("%.2f", v) end
	if isvector(v) then return string.format("(%.2f %.2f %.2f)", v.x, v.y, v.z) end
	return tostring(v)
end

-- A user var of an ACF entity, or nil (ACF_GetUserVar is ACF-3's accessor; a missing one reads nil).
local function UserVar(ent, name)
	if not (IsValid(ent) and ent.ACF_GetUserVar) then return nil end
	local ok, value = pcall(ent.ACF_GetUserVar, ent, name)
	return ok and value or nil
end

-- The entities a link field of ent names: its ACF_LiveData or entity field (TW.ACFEach), and its user var of that name.
local function Linked(ent, name)
	local out = {}
	TW.ACFEach(ent, name, function(target) out[target] = true end)
	local var = UserVar(ent, name)
	if type(var) == "table" then
		for key, value in pairs(var) do
			local target = (type(key) ~= "number" and IsValid(key)) and key or (IsValid(value) and value) or nil
			if target then out[target] = true end
		end
	elseif IsValid(var) then
		out[var] = true
	end
	return out
end

local function Count(set)
	local n = 0
	for _ in pairs(set) do n = n + 1 end
	return n
end

-- The live entity's box in the dupe frame relative to the baseplate: the world-space box of its turned OBB.
local function LiveBox(ent, origin)
	local lo, hi = ent:OBBMins(), ent:OBBMaxs()
	local min, max = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
	for _, x in ipairs({ lo.x, hi.x }) do
		for _, y in ipairs({ lo.y, hi.y }) do
			for _, z in ipairs({ lo.z, hi.z }) do
				local p = ent:LocalToWorld(Vector(x, y, z)) - origin
				min = Vector(math.min(min.x, p.x), math.min(min.y, p.y), math.min(min.z, p.z))
				max = Vector(math.max(max.x, p.x), math.max(max.y, p.y), math.max(max.z, p.z))
			end
		end
	end
	return min, max
end

-- The plan of a version 2 tank: for each dupe index of an ACF part, { name, pos, min, max } in the dupe frame (Chassis.FromPack
-- then Slabs.ToDupe), matched as Chassis.Dupe orders its entities.
local function PlanOf(dupe, design)
	local move = TW.Chassis.FromPack(design).move
	local function At(p) local q = TW.Slabs.ToDupe(move(p)) return Vector(q.x, q.y, q.z) end
	local function Entry(part)
		local a, b = At(part.box.min), At(part.box.max)
		return { name = part.name or part.kind, mass = part.mass, pos = At(part.origin), min = Vector(math.min(a.x, b.x), math.min(a.y, b.y), math.min(a.z, b.z)),
			max = Vector(math.max(a.x, b.x), math.max(a.y, b.y), math.max(a.z, b.z)) }
	end
	local listed, single = { fuel = {}, ammo = {}, crew = {} }, { acf_engine = "engine", acf_gearbox = "gearbox", acf_gun = "gun",
		acf_turret_gyro = "gyro", acf_turret_controller = "screen", acf_autoloader = "autoloader" }
	local motors = {}
	for _, part in ipairs(design.parts) do
		if listed[part.kind] then table.insert(listed[part.kind], part) end
		if part.kind == "motor" then motors[part.acf.drives] = part end
	end
	local kindOf, nth, plan = { acf_fueltank = "fuel", acf_ammo = "ammo", acf_crew = "crew" }, {}, {}
	local ringId, trunnionId
	for index, ent in ipairs(dupe.Entities) do
		local turret = ent.Class == "acf_turret" and ent.ACF_UserData.Turret.Type
		if turret == "ACF.Turrets.Drive.Horizontal" then ringId = index end
		if turret == "ACF.Turrets.Drive.Vertical" then trunnionId = index end
	end
	for index, ent in ipairs(dupe.Entities) do
		local part
		if single[ent.Class] then part = design.byName[single[ent.Class]] end
		if kindOf[ent.Class] then
			nth[ent.Class] = (nth[ent.Class] or 0) + 1
			part = listed[kindOf[ent.Class]][nth[ent.Class]]
		end
		if ent.Class == "acf_turret_motor" then
			part = (ringId and dupe.Entities[ringId].ACF_UserData.Motor == index) and motors.ring
				or (trunnionId and dupe.Entities[trunnionId].ACF_UserData.Motor == index) and motors.trunnion or nil
		end
		if part and part.box then plan[index] = Entry(part) end
		if index == ringId then plan[index] = { name = "ring", pos = At(design.turret.ring.pos) } end
		if index == trunnionId then plan[index] = { name = "trunnion", pos = At(design.turret.trunnion.pos) } end
	end
	return plan
end

-- One tank: paste, print its rows, settle, print ACF's verdict, and return the counts the case asserts.
local function RunTank(state, label, dupe, design)
	-- standing on its wheels, as the game fields a vehicle: the ground, plus the dupe's head height, plus 6 (sv_vehicles.lua)
	local origin = TWTest.Spot() + Vector(0, 0, (tonumber(dupe.HeadEnt and dupe.HeadEnt.Z) or 0) + 6)
	local _, err, job = TW.Paste.Run(dupe, origin, Angle(0, 0, 0))
	if err or not job then
		print(string.format("[TW-V2] %s paste failed: %s", label, tostring(err)))
		return { pasted = false }
	end
	for _, ent in pairs(job.Created) do if IsValid(ent) then TWTest.Track(state, ent) end end
	local created, ents = job.Created, dupe.Entities
	local base = created[1]
	local plan = design and PlanOf(dupe, design) or {}
	local result = { pasted = IsValid(base), missing = 0, offPos = 0, offSize = 0, outside = 0, disabled = 0, hints = 0, acf = 0, linkFaults = 0 }
	-- every part still gets its row when the baseplate is missing: live and the deltas read "-"
	if not result.pasted then print(string.format("[TW-V2] %s no baseplate; the paste's last reason: %s", label, tostring(TW.Paste.LastWhy or job.Why))) end
	local baseDupe = ents[1].PhysicsObjects[0].Pos
	local baseLive = result.pasted and base:GetPos() or nil

	-- positions and sizes, at once
	local rows, convexes = {}, 0
	for index, src in ipairs(ents) do
		if src.Class == "starfall_prop" then convexes = convexes + #(src.sfmeshdata or {}) end
		if src.Class:sub(1, 4) == "acf_" then
			result.acf = result.acf + 1
			local ent, want = created[index], plan[index]
			local row = { index = index, class = src.Class, name = want and want.name or "-", ent = ent }
			if not IsValid(ent) then
				result.missing = result.missing + 1
				row.planned = want and want.pos - baseDupe or nil
			elseif baseLive then
				row.live = ent:GetPos() - baseLive
				if want then
					row.planned = want.pos - baseDupe
					row.dpos = (row.live - row.planned):Length()
					if row.dpos > POSITION_TOLERANCE then result.offPos = result.offPos + 1 end
					if want.min then
						local lo, hi = LiveBox(ent, baseLive)
						local plo, phi = want.min - baseDupe, want.max - baseDupe
						row.dsize = math.max(math.abs(lo.x - plo.x), math.abs(lo.y - plo.y), math.abs(lo.z - plo.z), math.abs(hi.x - phi.x),
							math.abs(hi.y - phi.y), math.abs(hi.z - phi.z))
						row.liveSize, row.plannedSize = hi - lo, phi - plo
						if row.dsize > SIZE_TOLERANCE then result.offSize = result.offSize + 1 end
						-- the plan's box is the model's hull box, ACF's the physics box (ACF-3
						-- lua/acf/core/networking/model_data/model_data_sv.lua), so live may be smaller; it must not reach outside
						row.outside = math.max(plo.x - lo.x, plo.y - lo.y, plo.z - lo.z, hi.x - phi.x, hi.y - phi.y, hi.z - phi.z, 0)
						if row.outside > SIZE_TOLERANCE then result.outside = result.outside + 1 end
					end
				end
			end
			rows[#rows + 1] = row
		end
	end

	-- ACF's verdict, after its overlap sampler has had time to visit every convex and the gun its first load (ACF.InitReloadDelay
	-- after the crate links, ACF-3 lua/acf/core/globals.lua; until then ReloadTime holds its spawn value)
	local settle = math.min(SETTLE_MAX, math.max(1, convexes * SETTLE_PER_CONVEX, (ACF.InitReloadDelay or 10) + RELOAD_MARGIN))
	if result.pasted then TWTest.WaitUntil(function() return false end, settle) end
	-- a live entity by its dupe index and plan name, for the hints that name another entity
	local indexOf = {}
	for index, ent in pairs(created) do if IsValid(ent) then indexOf[ent] = index end end
	local function Named(ent)
		if not IsValid(ent) then return tostring(ent) end
		local index = indexOf[ent]
		return string.format("%s#%s(%s)", ent:GetClass(), tostring(index), index and plan[index] and plan[index].name or "-")
	end
	for _, row in ipairs(rows) do
		local ent = row.ent
		local disabled, hints, notes = "-", {}, {}
		if IsValid(ent) then
			if ent.Disabled then
				disabled = tostring(ent.Disabled.Reason) .. ": " .. tostring(ent.Disabled.Message)
				result.disabled = result.disabled + 1
			end
			-- a remote controller sets its crew hint only when its entity data updates (ACF-3
			-- lua/entities/acf_turret_controller/init.lua, UpdateLinkHints), before a paste restores its Crew link: refresh it first
			if row.class == "acf_turret_controller" then
				local crew = UserVar(ent, "Crew")
				notes[#notes + 1] = "crew=" .. (IsValid(crew) and Named(crew) or "none")
				-- unlinked: link it to the dupe's crew again and print ACF's answer (its link checks name what they refuse)
				local want = not IsValid(crew) and ents[row.index].ACF_UserData and created[ents[row.index].ACF_UserData.Crew]
				if IsValid(want) and ent.Link then
					local ok, linked, why = pcall(ent.Link, ent, want)
					notes[#notes + 1] = string.format("relink=%s:%s sameParent=%s", tostring(ok and linked), tostring(ok and why or linked),
						tostring(ent:GetParent() == want:GetParent()))
				end
				if ent.UpdateLinkHints then ent:UpdateLinkHints() end
			end
			if row.class == "acf_ammo" then notes[#notes + 1] = "stage=" .. tostring(ent.AmmoStage) end
			for id, data in pairs(ent.ACF_Hints or {}) do
				hints[#hints + 1] = tostring(id)
				-- crew_breech_los holds { Gun, Blocker } (ACF-3 lua/entities/acf_gun/init.lua, GetReloadEff)
				if type(data) == "table" and data.Blocker then notes[#notes + 1] = tostring(id) .. " blocker=" .. Named(data.Blocker) end
				-- the sight line ACF traces, eye (CrewModel.ScanOffsetL) to breech (the gun's BreechPos), relative to the
				-- baseplate, with the ground under the eye and where a world-only trace along the line stops
				if id == "crew_breech_los" and type(data) == "table" and IsValid(data.Gun) and ent.CrewModel and ent.CrewModel.ScanOffsetL and baseLive then
					local eye = ent:LocalToWorld(ent.CrewModel.ScanOffsetL)
					local breech = data.Gun.BreechPos and data.Gun:LocalToWorld(data.Gun.BreechPos) or data.Gun:GetPos()
					local ground = util.TraceLine({ start = eye, endpos = eye - Vector(0, 0, 4096), mask = MASK_SOLID_BRUSHONLY }).HitPos
					local hit = util.TraceLine({ start = eye, endpos = breech, mask = MASK_SOLID_BRUSHONLY })
					notes[#notes + 1] = string.format("eye=%s breech=%s groundUnderEye=%s worldHit=%s startSolid=%s baseAboveSpot=%.2f eyeSolid=%s",
						Show(eye - base:GetPos()), Show(breech - base:GetPos()), Show(ground - base:GetPos()), hit.Hit and Show(hit.HitPos - base:GetPos()) or "none",
						tostring(hit.StartSolid), base:GetPos().z - TWTest.Spot().z, tostring(bit.band(util.PointContents(eye), CONTENTS_SOLID) ~= 0))
				end
			end
			table.sort(hints)
			result.hints = result.hints + #hints
		end
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		local want = plan[row.index]
		print(string.format("[TW-V2] %s part=%s class=%s planned=%s live=%s dpos=%s dsize=%s outside=%s plannedSize=%s liveSize=%s mass=%s/%s disabled=%s hints=%s%s", label,
			row.name, row.class, Show(row.planned), Show(row.live), Show(row.dpos), Show(row.dsize), Show(row.outside), Show(row.plannedSize), Show(row.liveSize),
			Show(IsValid(phys) and phys:GetMass() or nil), Show(want and want.mass),
			disabled, #hints > 0 and table.concat(hints, ",") or "-", #notes > 0 and (" " .. table.concat(notes, " ")) or ""))
	end

	-- links ACF made, by class, against the dupe's own
	local function First(class)
		for index, src in ipairs(ents) do if src.Class == class then return created[index], index end end
	end
	local engine, gearbox, gun, autoloader = First("acf_engine"), First("acf_gearbox"), First("acf_gun"), First("acf_autoloader")
	local stageOne = 0
	local main; for _, src in ipairs(ents) do if src.Class == "acf_gun" then main = src.ACF_UserData.Weapon break end end -- the coax has its own box
	for _, src in ipairs(ents) do
		local d = src.Class == "acf_ammo" and src.ACF_UserData
		if d and d.AmmoStage == 1 and d.Weapon.Type == main.Type then stageOne = stageOne + 1 end
	end
	print(string.format("[TW-V2] %s links engine->gearbox %d/1, gearbox->wheels %d/4, gun->stage 1 crates %d/%d, autoloader->crates %s", label,
		Count(Linked(engine, "Gearboxes")), Count(Linked(gearbox, "Wheels")), Count(Linked(gun, "Crates")), stageOne,
		autoloader and tostring(Count(Linked(autoloader, "AmmoCrates"))) or "-"))
	result.linkFaults = (Count(Linked(engine, "Gearboxes")) == 1 and 0 or 1) + (Count(Linked(gearbox, "Wheels")) == 4 and 0 or 1)
		+ (Count(Linked(gun, "Crates")) == stageOne and 0 or 1)

	-- crew: the model id in effect against the planned one, and ACF's efficiencies
	local crewPlan = {}
	if design then
		for _, part in ipairs(design.parts) do if part.kind == "crew" then crewPlan[#crewPlan + 1] = part end end
	end
	local nthCrew = 0
	for index, src in ipairs(ents) do
		if src.Class == "acf_crew" then
			nthCrew = nthCrew + 1
			local ent, planned = created[index], crewPlan[nthCrew]
			print(string.format("[TW-V2] %s crew %s model planned=%s dupe=%s live=%s space=%s total=%s", label, tostring(src.ACF_UserData.CrewTypeID),
				planned and tostring(planned.modelId) or "-", tostring(src.ACF_UserData.CrewModelID), tostring(UserVar(ent, "CrewModelID")),
				Show(IsValid(ent) and ent.SpaceEff), Show(IsValid(ent) and ent.TotalEff)))
		end
	end

	-- reload and mass
	local reload = design and design.reload or nil
	-- the plan's reload is a factor, not a time (Pack.Design: manual = the loaders' reach and ergonomics, auto = the loader's gap)
	print(string.format("[TW-V2] %s reload live=%s planned manual=%s auto=%s", label, Show(IsValid(gun) and gun.ReloadTime),
		Show(reload and reload.manual), Show(reload and reload.auto)))
	if result.pasted then print(string.format("[TW-V2] %s baseplate above the spot %.2f (pasted at %.2f)", label, base:GetPos().z - TWTest.Spot().z,
		origin.z - TWTest.Spot().z)) end
	local con = result.pasted and base.CFW_GetContraption and base:CFW_GetContraption() or nil
	print(string.format("[TW-V2] %s mass live=%s planned=%s", label, Show(con and con.totalMass), Show(design and design.mass.total)))
	-- the same mass split by what carries it: the armour props, the ACF parts, and the rest (baseplate, wheels, looks)
	local split = { armour = 0, acf = 0, other = 0 }
	local drives = 0 -- the ring and the trunnion (acf_turret), which the plan weighs as design.mass.drives
	for index, ent in pairs(created) do
		local phys = IsValid(ent) and ent:GetPhysicsObject()
		if IsValid(phys) then
			local class = ents[index] and ents[index].Class or ent:GetClass()
			local group = class == "starfall_prop" and "armour" or class:sub(1, 4) == "acf_" and "acf" or "other"
			split[group] = split[group] + phys:GetMass()
			if class == "acf_turret" then drives = drives + phys:GetMass() end
		end
	end
	print(string.format("[TW-V2] %s mass drives live=%s planned=%s", label, Show(result.pasted and drives or nil), Show(design and design.mass.drives)))
	local plannedArmour = design and (design.mass.hull + design.mass.turretArmour) or nil
	print(string.format("[TW-V2] %s mass split live armour=%s acf=%s other=%s planned armour=%s rest=%s", label, Show(split.armour), Show(split.acf),
		Show(split.other), Show(plannedArmour), Show(design and design.mass.total - plannedArmour)))
	print(string.format("[TW-V2] %s summary acf=%d missing=%d offPos=%d offSize=%d outside=%d disabled=%d hints=%d linkFaults=%d", label, result.acf,
		result.missing, result.offPos, result.offSize, result.outside, result.disabled, result.hints, result.linkFaults))
	return result
end

local cases = {}
for _, tank in ipairs(V1_TANKS) do
	cases[#cases + 1] = {
		name = string.format("Today's tank, tier %d, pastes with no ACF part disabled", tank.tier),
		when = Ready,
		async = true,
		coroutine = true,
		timeout = CASE_TIMEOUT,
		func = function(state)
			TWTest.WaitForReady()
			local acfReady = WaitForAcf(string.format("v1-t%d", tank.tier))
			expect(acfReady).to.beTrue()
			if not acfReady then done() return end
			local recipe = { Class = "tank", Seed = tank.seed, Tier = tank.tier, Schools = { "slab" }, Livery = "woodland" }
			local dupe, why = RunToEnd(TW.Foundry.Dupe, recipe) -- it yields between steps, as inside a job
			expect(dupe ~= nil).to.beTrue()
			if not dupe then print("[TW-V2] v1 refused: " .. tostring(why)) done() return end
			local result = RunTank(state, string.format("v1-t%d", tank.tier), dupe, nil)
			expect(result.pasted).to.beTrue()
			expect(result.missing).to.equal(0)
			expect(result.disabled).to.equal(0)
			done()
		end,
	}
end
for _, tank in ipairs(V2_TANKS) do
	cases[#cases + 1] = {
		name = string.format("Version 2 %s tank, tier %d, pastes as planned with no ACF part disabled", tank.school, tank.tier),
		when = Ready,
		async = true,
		coroutine = true,
		timeout = CASE_TIMEOUT,
		func = function(state)
			TWTest.WaitForReady()
			local acfReady = WaitForAcf(string.format("v2-%s-t%d", tank.school, tank.tier))
			expect(acfReady).to.beTrue()
			if not acfReady then done() return end
			local recipe = { Class = "tank", Seed = tank.seed, Tier = tank.tier, Schools = { tank.school }, Livery = "woodland" }
			local dupe, why = RunToEnd(TW.Foundry.DupeV2, recipe)
			expect(dupe ~= nil).to.beTrue()
			if not dupe then print("[TW-V2] v2 refused: " .. tostring(why)) done() return end
			local design = RunToEnd(function() return TW.Pack.Design(TW.Designer.Choose(TW.Foundry.Brief(recipe)), { seed = recipe.Seed }) end)
			local result = RunTank(state, string.format("v2-%s-t%d", tank.school, tank.tier), dupe, design)
			expect(result.pasted).to.beTrue()
			expect(result.missing).to.equal(0)
			expect(result.offPos).to.equal(0)
			expect(result.outside).to.equal(0)
			expect(result.disabled).to.equal(0)
			expect(result.linkFaults).to.equal(0)
			done()
		end,
	}
end

return {
	groupName = "TW: vehicle_v2 tanks pasted against their plan",
	afterEach = TWTest.Cleanup,
	cases = cases,
}
