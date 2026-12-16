-- Dev probe: a concept tank as a working vehicle. `tw_concept_vehicle <mission> [seed]` builds and pastes one far from
-- the host, facing away; `tw_concept_vehicle check|drive|fire|clear`. Every answer goes to data/tw_live/concept_vehicle.json.
-- It only drives or fires when nothing that lives is in the lane ahead.
for _, name in ipairs({ "sv_loft", "sv_views", "sv_arrange", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts",
	"sv_concept_form", "sv_concept", "sv_detail", "sv_detail_kinds", "sv_detail_air", "sv_concept_vehicle" }) do
	include("tw/" .. name .. ".lua")
end

local Probe = TW.ConceptProbe or { Ents = {} }
TW.ConceptProbe = Probe

local function Report(data)
	file.CreateDir("tw_live")
	file.Write("tw_live/concept_vehicle.json", util.TableToJSON(data, true))
end

local function Clear()
	timer.Remove("TW_ConceptPaste")
	timer.Remove("TW_ConceptDrive")
	for _, e in ipairs(Probe.Ents) do SafeRemoveEntity(e) end
	Probe.Ents = {}
end

local function Ours(class)
	local out = {}
	for _, e in ipairs(Probe.Ents) do
		if IsValid(e) and e:GetClass() == class then out[#out + 1] = e end
	end
	return out
end

local function Why(e)
	if not e.Disabled then return nil end
	local text = tostring(e.Disabled.Reason) .. ": " .. tostring(e.Disabled.Message)
	local other = Entity(tonumber(text:match("Entity %[(%d+)%]")) or -1)
	if IsValid(other) and IsValid(Probe.Ents[1]) then
		local function At(x) local p = Probe.Ents[1]:WorldToLocal(x:GetPos()) return string.format("%.0f,%.0f,%.0f", p.x, p.y, p.z) end
		text = text .. " other " .. tostring(other.BulletData and other.BulletData.Caliber) .. " cm at " .. At(other) .. ", me at " .. At(e)
	end
	return text
end

local function Check()
	local out = { counts = {}, disabled = {}, mass = 0 }
	for _, e in ipairs(Probe.Ents) do
		if IsValid(e) then
			local class = e:GetClass()
			out.counts[class] = (out.counts[class] or 0) + 1
			if Why(e) then out.disabled[#out.disabled + 1] = class .. " " .. tostring(e.CrewTypeID or "") .. " " .. Why(e) end
		end
	end
	local base = Probe.Ents[1]
	if IsValid(base) then
		local contraption = base.CFW_GetContraption and base:CFW_GetContraption()
		out.mass = contraption and math.Round(contraption.totalMass or 0)
		out.pos = { base:GetPos().x, base:GetPos().y, base:GetPos().z }
		out.upright = math.Round(base:GetUp().z, 2)
	end
	local engine = Ours("acf_engine")[1]
	if engine then out.engine = { fuel = table.Count(engine.FuelTanks or {}), gearboxes = table.Count(engine.Gearboxes or {}), torque = engine.PeakTorque } end
	out.crew = {}
	for _, c in ipairs(Ours("acf_crew")) do
		local function P(v) return v and math.Round(v, 2) end
		out.crew[#out.crew + 1] = { type = c.CrewTypeID, total = P(c.TotalEff), lean = P(c.LeanEff), space = P(c.SpaceEff),
			focus = P(c.Focus), move = P(c.MoveEff), model = P(c.ModelEff), health = P(c.HealthEff) }
	end
	local gun = Ours("acf_gun")[1]
	if gun then
		local crates, rounds = 0, 0
		for crate in pairs(gun:ACF_GetUserVar("Crates") or {}) do crates, rounds = crates + 1, rounds + (crate.Ammo or 0) end
		out.gun = { caliber = gun.Caliber, crates = crates, rounds = rounds, state = gun.State, reload = gun.ReloadTime }
	end
	out.guns = {}
	for _, g in ipairs(Ours("acf_gun")) do
		local bullet = g.BulletData or {}
		out.guns[#out.guns + 1] = { weapon = g.Weapon, caliber = g.Caliber, state = g.State, ammo = bullet.AmmoType,
			speed = bullet.MuzzleVel and math.Round(bullet.MuzzleVel), rounds = g.TotalAmmo }
	end
	local ctrl = Ours("acf_controller")[1]
	if ctrl then
		out.slots = {}
		for i = 1, 3 do
			local w = ctrl["GetGun" .. i](ctrl)
			out.slots[i] = IsValid(w) and (w:GetClass() .. " " .. tostring(w.Caliber)) or "none"
		end
	end
	return out
end

-- Anything alive in the lane ahead: players, NPCs and nextbots.
local function Occupied(base, reach)
	local forward = base:GetForward()
	for _, e in ipairs(ents.FindInCone(base:GetPos(), forward, reach, math.cos(math.rad(20)))) do
		if e:IsPlayer() or e:IsNPC() or e:IsNextBot() then return e:GetClass() end
	end
end

local function Drive()
	local ctrl, base = Ours("acf_controller")[1], Probe.Ents[1]
	if not (ctrl and IsValid(base)) then return Report({ err = "nothing to drive" }) end
	local blocked = Occupied(base, 2500)
	if blocked then return Report({ err = "lane ahead is not empty: " .. blocked }) end
	local t = ctrl:GetTable()
	local gearbox = TW.ACFLink(t, "Gearbox")
	ctrl:SetDisableMobility(false)
	t.KeyStates, t.ActionStates, t.Active = {}, { MoveForward = true }, true
	for _, engine in ipairs(Ours("acf_engine")) do engine:TriggerInput("Active", 1) end
	if IsValid(gearbox) then gearbox:TriggerInput("Gear", 1) end
	TW.Carry.Free(Probe.Ents)
	local from, forward, ticks, samples, failed = base:GetPos(), base:GetForward(), 0, {}, nil
	timer.Create("TW_ConceptDrive", 0.06, 100, function()
		if not (IsValid(ctrl) and IsValid(base)) then return timer.Remove("TW_ConceptDrive") end
		ticks = ticks + 1
		local ok, err = pcall(ctrl.ProcessDrivetrain, ctrl, t)
		if ok and ticks % 8 == 0 then ok, err = pcall(ctrl.ProcessDrivetrainLowFreq, ctrl, t) end
		if not ok then failed = failed or tostring(err) end
		if ticks % 16 == 0 then samples[#samples + 1] = math.Round((base:GetPos() - from):Dot(forward)) end
		if ticks == 100 then
			-- brake and shut down: a probe tank left in gear drives on by itself
			t.ActionStates.MoveForward = false
			pcall(ctrl.ProcessDrivetrain, ctrl, t)
			for _, e in ipairs(Ours("acf_engine")) do e:TriggerInput("Active", 0) end
			local out = Check()
			out.drive = { forward = math.Round((base:GetPos() - from):Dot(forward)), speed = math.Round(base:GetVelocity():Length()),
				samples = samples, err = failed }
			Report(out)
		end
	end)
end

local function Fire()
	local gun, base = Ours("acf_gun")[1], Probe.Ents[1]
	if not (gun and IsValid(base)) then return Report({ err = "nothing to fire" }) end
	local blocked = Occupied(base, 12000)
	if blocked then return Report({ err = "lane ahead is not empty: " .. blocked }) end
	local function Rounds()
		local count = 0
		for crate in pairs(gun:ACF_GetUserVar("Crates") or {}) do count = count + (IsValid(crate) and crate.Ammo or 0) end
		return count
	end
	local before = Rounds()
	gun.TW_Unit = gun.TW_Unit or Probe -- TW lets its own units fire with nobody seated
	gun:TriggerInput("Fire", 1)
	timer.Simple(8, function()
		if not IsValid(gun) then return end
		gun:TriggerInput("Fire", 0)
		local out = Check()
		out.fire = { spent = before - Rounds(), left = Rounds(), state = gun.State, reload = gun.ReloadTime, disabled = Why(gun) }
		Report(out)
	end)
end

-- Open ground away from the host, facing further away.
local function Spot()
	local host = player.GetHumans()[1]
	local from = IsValid(host) and host:GetPos() or vector_origin
	for _, away in ipairs({ 1800, 2600, 3400 }) do
		for yaw = 0, 330, 30 do
			local dir = Angle(0, yaw, 0):Forward()
			local at = from + dir * away
			local down = util.TraceLine({ start = at + Vector(0, 0, 300), endpos = at - Vector(0, 0, 1500), mask = MASK_SOLID_BRUSHONLY })
			if down.Hit and not down.StartSolid and not down.HitSky and down.HitNormal.z > 0.95 then
				local up = down.HitPos + Vector(0, 0, 90)
				local box = util.TraceHull({ start = up, endpos = up + dir * 900, mins = Vector(-130, -130, -40), maxs = Vector(130, 130, 60), mask = MASK_SOLID })
				if not box.Hit then return down.HitPos, yaw end
			end
		end
	end
end

local function Spawn(name, seed)
	Clear()
	local pos, yaw = Spot()
	if not pos then return Report({ err = "no open ground" }) end
	TW.Job("concept_vehicle", function()
		local started = SysTime()
		local dupe
		if TW.Chassis.GUNS[name] or name == "supply" then -- a war class, as the foundry builds it
			dupe = TW.Foundry.Dupe({ Class = name, Seed = seed, Tier = 2, Livery = "woodland" })
			if not dupe then return Report({ err = "the foundry refused " .. name }) end
		else
			local built, why = TW.Concept.Chassis(name, seed, nil, { yield = TW.Yield })
			if not built then return Report({ err = why }) end
			dupe = TW.Concept.Dupe(built, { Livery = "woodland", Tier = 3, Seed = seed })
		end
		local seconds = SysTime() - started
		timer.Create("TW_ConceptPaste", 0.5, 120, function()
			-- the war pastes one vehicle at a time: wait for a turn. The dupe faces north (yaw 90).
			local ok = TW.Paste.Start(dupe, pos + Vector(0, 0, -TW.Chassis.GROUND), Angle(0, yaw - 90, 0), { Done = function(list, err)
				Probe.Ents = {}
				for _, e in pairs(list or {}) do Probe.Ents[#Probe.Ents + 1] = e end
				table.sort(Probe.Ents, function(a, b) return a:GetClass() == "acf_baseplate" and b:GetClass() ~= "acf_baseplate" end)
				timer.Simple(4, function()
					local out = Check()
					out.mission, out.seed, out.buildSeconds, out.err, out.yaw = name, seed, math.Round(seconds, 2), err, yaw
					out.asked = table.Count(dupe.Entities)
					Report(out)
				end)
			end })
			if ok then timer.Remove("TW_ConceptPaste") end
		end)
	end)
end

-- Swaps the running war's tank Mk II and III for the designed ones (what a new map would publish) and decodes each.
local function Publish()
	local vValue, foundry = TW.Vehicles, TW.Foundry
	local fresh = {}
	for _, faction in ipairs(TW.FactionData.List) do
		local style = foundry.StyleOf(faction)
		if style then
			for id, entry in pairs(foundry.Entries(faction, style)) do
				if entry.Generated.Concept then vValue.Library[id], vValue.Cache[id], fresh[#fresh + 1] = entry, nil, id end
			end
		end
	end
	table.sort(fresh)
	TW.Job("concept_publish", function()
		local out, from = { entries = {} }, math.floor(CurTime())
		for _, id in ipairs(fresh) do
			local started = SysTime()
			local cache, why = vValue.Decode(vValue.Library[id])
			out.entries[#out.entries + 1] = { id = id, ok = cache ~= nil, why = why, seconds = math.Round(SysTime() - started, 2) }
			coroutine.yield()
		end
		out.slow = {}
		for _, row in ipairs(TW.JobSlow) do if row.Job == "concept_publish" and row.At >= from then out.slow[#out.slow + 1] = row end end
		Report(out)
	end)
end

-- One designed tank into the war, as a base's own purchase would arrive (for the first base whose roster has one).
local function Field()
	for _, base in ipairs(TW.ActiveBases()) do
		for id in pairs(base.TWState and base.TWState.Roster or {}) do
			local entry = TW.Vehicles.Library[id]
			if entry and entry.Generated and entry.Generated.Concept == "mbt" then
				TW.Vehicles.Enqueue({ Base = base, Entry = entry, Yaw = base:GetAngles().y,
					OnSpawned = function(items, controllers) TW.Units.Create(base, entry, items, controllers) Report({ fielded = id }) end,
					OnFail = function(err) Report({ err = tostring(err) }) end })
				return
			end
		end
	end
	Report({ err = "no base has a designed tank in its roster" })
end

-- Which designed vehicles the war has in the field or waiting.
-- Every part ACF has switched off on a fielded vehicle, and each gun drive's limits.
local function Audit()
	local out = { units = {}, total = #TW.Units.List }
	for _, unit in ipairs(TW.Units.List) do
		local row = { id = unit.Entry and unit.Entry.ID, age = math.Round(CurTime() - unit.Spawned), parts = 0, off = {}, drives = {} }
		for _, e in ipairs(unit.Ents or {}) do
			if IsValid(e) then
				row.parts = row.parts + 1
				if e.Disabled then
					local text = tostring(e.Disabled.Message)
					local other = Entity(tonumber(text:match("Entity %[(%d+)%]")) or -1)
					row.off[#row.off + 1] = e:GetClass() .. " " .. tostring(e.CrewTypeID or "") .. " " .. tostring(e.Disabled.Reason) .. (IsValid(other) and " with " .. other:GetClass() .. " " .. tostring(other.CrewTypeID or "") or " " .. text)
				end
				if e:GetClass() == "acf_turret" then row.drives[#row.drives + 1] = string.format("%s %s to %s", tostring(e.Turret), tostring(e.MinDeg), tostring(e.MaxDeg)) end
			end
		end
		out.units[#out.units + 1] = row
	end
	Report(out)
end

local function War()
	local out = { units = {}, queued = {} }
	for _, unit in ipairs(TW.Units.List) do
		local plate
		for _, e in ipairs(unit.Ents or {}) do if IsValid(e) and e:GetClass() == "acf_baseplate" then plate = e end end
		local order = unit.Order
		out.units[#out.units + 1] = { id = unit.Entry and unit.Entry.ID, why = unit.Why, on = unit.Activated, stalled = unit.Stalled,
			age = math.Round(CurTime() - unit.Spawned), order = istable(order) and tostring(order.Type or order.Kind or order[1]) or tostring(order),
			path = unit.Path and #unit.Path or 0, errors = unit.Errors, stuck = unit.StuckTotal, health = unit.Health,
			up = IsValid(plate) and math.Round(plate:GetUp().z, 2) or nil, pos = IsValid(plate) and tostring(plate:GetPos()) or nil }
		-- where each drawn part sits against the baseplate: constant while the vehicle holds together
		local g = unit.Entry and unit.Entry.Generated
		if g and g.Concept and IsValid(plate) then
			local drawn = {}
			for _, e in ipairs(unit.Ents) do
				local class = IsValid(e) and e:GetClass()
				if class == "sent_prop2mesh" or class == "sent_tanktracks_auto" or class == "acf_gun" then
					local at = plate:WorldToLocal(e:GetPos())
					drawn[#drawn + 1] = string.format("%s %d %d %d", class, at.x, at.y, at.z)
				end
			end
			out.units[#out.units].drawn = drawn
		end
	end
	for _, req in ipairs(TW.Vehicles.Queue) do out.queued[#out.queued + 1] = req.Entry.ID end
	out.total = #TW.Units.List
	Report(out)
end

concommand.Add("tw_concept_vehicle", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local verb = args[1]
	if verb == "clear" then Clear() return Report({ cleared = true }) end
	if verb == "check" then return Report(Check()) end
	if verb == "drive" then return Drive() end
	if verb == "fire" then return Fire() end
	if verb == "publish" then return Publish() end
	if verb == "war" then return War() end
	if verb == "audit" then return Audit() end
	if verb == "field" then return Field() end
	if not (verb and (TW.Concept.BUILDABLE[verb] or TW.Chassis.GUNS[verb])) then return Report({ err = "unknown mission" }) end
	Spawn(verb, math.Clamp(math.floor(tonumber(args[2]) or 1), 1, 100000))
end)
