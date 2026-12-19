-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Concept parts: a settled mission as components of real size (the ACF catalogue) with their spacing rules, split into
-- hull and turret lists. First stage of TW.Concept (sv_concept.lua).
TW = TW or {}
local Concept = TW.Concept or {}
TW.Concept = Concept

local ceil, floor, max, min, sqrt = math.ceil, math.floor, math.max, math.min, math.sqrt

local IN3_PER_LITRE = 61.0237
local POWERPACK_KG_PER_KW = 4.5 -- engine, transmission and cooling together, as real powerpacks weigh (REALISM.md)

local function Size(x, y, z) return { x = x, y = y, z = z } end

local function Entry(list, id)
	for _, entry in ipairs(list) do if entry.id == id then return entry end end
end

local function Engines(m, tonnes, rand)
	local kit = TW.Toolkit
	local kinds = m.medium == "air" and { Turbine = true, Radial = true } or { GenericDiesel = true }
	if m.medium == "water" or m.name == "mbt" then kinds.Turbine = true end
	if m.name == "armoured_car" or m.name == "recon" then kinds.GenericPetrol = true end
	local need = m.power * tonnes / kit.globals.KwToHp / kit.torque_mult
	local options, biggest = {}, nil
	for _, entry in ipairs(kit.engines) do
		if kinds[entry.type] and entry.size_in then
			if not biggest or entry.peak_kw > biggest.peak_kw then biggest = entry end
			for count = 1, (m.medium == "land" and 1 or 2) do
				if entry.peak_kw * count >= need * 0.95 then
					local s = entry.size_in
					options[#options + 1] = { entry = entry, count = count, kw = entry.peak_kw * count,
						score = count * (entry.mass + s[1] * s[2] * s[3] / 40), order = #options }
				end
			end
		end
	end
	if #options == 0 then
		local count = m.medium == "land" and 1 or 2
		return { entry = biggest, count = count, kw = biggest.peak_kw * count, short = true }
	end
	table.sort(options, function(a, b) if a.score ~= b.score then return a.score < b.score end return a.order < b.order end)
	return options[floor(rand() * min(3, #options)) + 1]
end

local function CrewSize(reclined)
	local model = Entry(TW.Toolkit.crew_models, reclined and "SittingSmall" or "Sitting")
	local s = model.size_in
	return Size(s[1], s[3], s[2])
end

-- A turret crewman above the deck: the legs are in the basket below, which the hull carries.
local function UpperBody()
	local s = CrewSize(false)
	return Size(s.x, 28, s.z * 0.75)
end

local function Gun(m)
	local gun = m.gun
	local entry = Entry(TW.Toolkit.guns, gun.id)
	local scale = gun.caliber / entry.cal.Base
	local s, lo = entry.size_in, entry.lo_in
	local breech = (-lo[1] + 4) * scale
	local round = TW.Pack.Round(entry, gun.caliber)
	return { breech = Size(max(6, s[2] * scale), max(6, s[3] * scale), breech * 1.25), barrel = max(8, (s[1] + lo[1] - 4) * scale),
		bore = max(1.4, gun.caliber / 25.4 * 1.5), mass = entry.mass * scale ^ 3, round = round }
end

local function AmmoSize(round, count)
	local area = count * round.diameter * round.diameter * 1.15
	local high = max(round.diameter, min(26, sqrt(area)))
	return Size(round.length, high, max(round.diameter, area / high))
end

-- The parts of a settled mission, split into hull items and turret items, in the order they are placed.
local function Parts(m, pick, rand)
	local hull, turret = {}, {}
	local gun = m.gun and Gun(m)
	local mount = m.mount
	local function Add(list, item) list[#list + 1] = item return item end
	local land, air = m.medium == "land", m.medium == "air"
	local rounds = m.gun and m.gun.rounds or 0
	local roundKg = gun and 20 * (m.gun.caliber / 120) ^ 3 or 0
	-- only ready rounds ride in the turret; the rest stay in the hull, low and away from the crew
	local atHand = m.gun and (m.gun.caliber > 60 and 14 or m.gun.caliber > 22 and 120 or 300) or 0
	local ready = gun and (mount == "turret" or mount == "unmanned" or mount == "remote") and min(rounds, atHand) or 0

	if m.cargo then
		local volume = m.cargo * 61023.7
		local wide, high = m.name == "truck" and 92 or min(92, 50 + m.cargo),
			m.name == "truck" and min(62, 40 + m.cargo) or min(70, 36 + m.cargo)
		Add(hull, { name = "cargo", size = Size(wide, high, volume / (wide * high)), mass = m.cargoKg, mid = true, at = 0, pull = 2,
			access = air and "rear" or nil, kind = m.soft })
	end
	if m.passengers then
		local per = ceil(m.passengers / 2)
		Add(hull, { name = "troops", size = Size(air and 28 or 21, 44, 20 * per), mass = 100 * per, pair = true, at = 0, pull = 2,
			access = land and "rear" or nil, gap = 6 })
	end
	local crewed = mount == "turret"
	if crewed and gun then
		local ring = max(46, min(86, 36 + m.gun.caliber * 0.36))
		-- with troops to carry, the ring moves to one side and leaves them a way past it
		local shift = m.passengers and (rand() < 0.5 and -1 or 1) * (8 + rand() * 8) or nil
		Add(hull, { name = "basket", size = Size(ring * 0.9, 30, ring * 0.9), mass = 150, mid = true, shift = shift, at = m.mountAt or 0.55, pull = 2,
			access = "top", ahead = m.passengers and "troops" or nil, ring = ring })
	end
	-- seating
	local roles = {}
	for _, role in ipairs(m.crew) do
		if not (crewed and role ~= "Driver" and role ~= "Pilot") then roles[#roles + 1] = role end
	end
	if m.loader == "human" and mount == "casemate" then roles[#roles + 1] = "Loader" end
	local last
	for index, role in ipairs(roles) do
		local driver = role == "Driver" or role == "Pilot"
		local item = { name = role .. index, role = role, size = CrewSize(land and role == "Driver" and m.protect.front > 100), mass = 90 }
		if driver then item.at, item.pull, item.low = 1, 4, not air end
		if air then
			item.at, item.pull = 0.85, 4
			if m.seating == "tandem" or m.flight == "wing" and not m.passengers then item.mid = true end
			if m.seating == "tandem" and last then item.behind = last end
		end
		last = item.name
		Add(hull, item)
	end
	if gun and mount == "casemate" then
		Add(hull, { name = "gun", size = gun.breech, mass = gun.mass, mid = rand() < 0.5, at = 0.85, pull = 2, access = "front",
			raise = land and 26 or nil })
	elseif gun and mount == "nose" then
		Add(hull, { name = "gun", size = gun.breech, mass = gun.mass, at = 0.8, access = "front" })
	end
	if m.name == "truck" then
		-- conventional (engine ahead of the cab) or cab-over (cab above it): both are built
		m.cab = rand() < 0.5 and "conventional" or "cabover"
	end
	-- a design that will be built has its powerpack decided: one block holding the ACF engine, gearbox and fuel
	for i = 1, m.pack and 1 or pick.count do
		local s = pick.entry.size_in
		local item = { name = "engine" .. i, size = m.pack and Size(m.pack.x, m.pack.y, m.pack.z) or Size(s[2], s[3], s[1]),
			mass = m.pack and m.pack.kg or pick.entry.mass, turn = land and not m.pack, low = land, engine = true }
		if m.name == "truck" or m.name == "armoured_car" then item.at, item.pull, item.mid = m.cab == "cabover" and 0.75 or 1, 5, true end
		if m.flight == "wing" then item.at, item.pull, item.mid = m.passengers and 0.5 or 0.1, 4, pick.count == 1 end
		if m.flight == "rotor" then item.at, item.pull, item.low = 0.35, 3, false end
		if m.medium == "water" then item.at, item.pull = 0.15, 3 end
		-- troops leave by the back, so a carrier's engine leans forward
		if land and m.passengers and not m.engineAt and m.name ~= "truck" and m.name ~= "armoured_car" then item.at, item.pull = 0.8, 4 end
		if m.engineAt == "front" then
			item.at, item.pull, item.mid = 1, 5, true
			if roles[1] == "Driver" then item.ahead = "Driver1" end
		elseif m.engineAt == "rear" then item.at, item.pull = 0, 5 end
		Add(hull, item)
	end
	local es = pick.entry.size_in
	if not m.pack then Add(hull, { name = "gearbox", size = Size(min(es[2], 36), es[3] * 0.6, 16), mass = 180 * pick.count, near = "engine1", low = true }) end
	-- on the ground the cooling and transmission take real room and weight beside the engine (REALISM.md: nose-heavy)
	local pack = land and not m.pack and max(0, POWERPACK_KG_PER_KW * pick.kw - pick.entry.mass * pick.count - 180 * pick.count) or 0
	if pack > 150 then
		local wideP, highP = max(30, min(80, es[2] * 1.8)), max(16, min(34, es[3]))
		Add(hull, { name = "cooling", size = Size(wideP, highP, max(8, pack * 36 / (wideP * highP))), mass = pack, near = "engine1", mid = true })
	end
	local litres = max(40, TW.Designer.Fuel(pick) * (air and 3 or m.name == "truck" and 2 or 1))
	-- an aircraft with wings carries most of its fuel in them, and none of that takes room in the body
	local tank = litres * IN3_PER_LITRE / 2 * (m.flight == "wing" and 0.35 or 1)
	local wide = max(10, min(land and 30 or 22, (tank / 3) ^ (1 / 3)))
	-- a long tank is split in two, which fits the gaps a single one cannot
	local runs = tank / (wide * wide * 1.3) > 34 and 2 or 1
	for i = 1, m.pack and 0 or runs do
		Add(hull, { name = i == 1 and "fuel" or "fuel2", size = Size(wide, wide * 1.3, tank / runs / (wide * wide * 1.3)), mass = litres * 0.42 / runs,
			pair = true, turn = false, near = "engine1" })
	end
	if gun and rounds - ready > 0 then
		local s = AmmoSize(gun.round, rounds - ready)
		-- on the ground the stowage is low and toward the back, where the fewest shots arrive
		Add(hull, { name = "magazine", size = s, mass = (rounds - ready) * roundKg, low = true, turn = true,
			at = land and 0.2 or nil, pull = land and 4 or nil, behind = land and m.engineAt == "front" and "engine1" or nil })
	end
	if m.stores and m.flight then m.hardpoints = m.stores end

	if gun and (mount == "turret" or mount == "unmanned" or mount == "remote") then
		local guns = m.gun.count or 1
		local breech = gun.breech
		breech = Size(breech.x, max(breech.y, min(22, breech.y + 8)), breech.z)
		if guns == 1 then Add(turret, { name = "gun", size = breech, mass = gun.mass, mid = true, access = "front", floor = true })
		else Add(turret, { name = "gun", size = breech, mass = gun.mass, pair = true, access = "front", gap = 14, floor = true }) end
		if crewed then
			for index, role in ipairs(m.crew) do
				if role ~= "Driver" then
					Add(turret, { name = role .. index, role = role, size = UpperBody(), mass = 90, near = "gun", at = 0.3, floor = true })
				end
			end
			if m.loader == "human" then Add(turret, { name = "Loader", role = "Loader", size = UpperBody(), mass = 90, near = "gun", at = 0.3, floor = true }) end
		end
		if ready > 0 then
			-- built tanks carry the rack the chassis builder fills: rounds lying across, in a bustle behind the gun and its crew
			Add(turret, { name = "ready", size = m.pack and Size(max(40, m.gun.caliber * 0.4), 20, 22) or AmmoSize(gun.round, ready),
				mass = ready * roundKg, turn = not m.pack, near = "gun", floor = true, mid = m.pack and true, gap = m.pack and 10,
				behind = (m.pack or m.loader == "auto" and mount ~= "remote") and "gun" or nil })
		end
		if m.radar then Add(turret, { name = "radar", size = Size(20, 14, 12), mass = 120, behind = "gun" }) end
	end
	return hull, turret, gun
end

Concept.Engines, Concept.Gun, Concept.Parts = Engines, Gun, Parts
