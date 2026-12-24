-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- One pass of the engineers' method (dev/tools/tank/METHOD.md): from requirements, a layout choice and a weight
-- guess, size every component at its real size, arrange them inside out, wrap the protected volume in armour and
-- weigh the result. sv_vehgen.lua repeats the pass until the weight settles. Metres, tonnes, kW; x across, y up,
-- z along (nose 0, tail negative).
local Geom = TW and TW.VehGeom or dofile("dev/tools/tank/sv_vehgen_geom.lua")
local Body, Box, Bar, Area, Dot = Geom.Body, Geom.Box, Geom.Bar, Geom.Area, Geom.Dot
local abs, ceil, cos, floor, max, min, rad, sin, sqrt, tan = math.abs, math.ceil, math.cos, math.floor, math.max, math.min, math.rad, math.sin, math.sqrt, math.tan
local G, STEEL, FUEL = 9.81, 7.85, 0.84

-- Real sizes (METHOD.md, with sources there)
local DRIVER = { [0] = { l = 1.30, h = 1.15 }, [1] = { l = 1.75, h = 0.80 } }
local STATION, SEATED, LOADER = 0.70, 1.40, { w = 0.80, h = 1.65 }
local TROOP = { pitch = 0.55, deep = 0.75, aisle = 0.50, h = 1.45 }
local CAROUSEL = { d = 1.8, h = 0.48, n = 22 }
local BUSTLE_DEEP, RACK_HIGH, RADIOS = 1.1, 0.65, 0.6
local BELLY, CLEARANCE, BED_WALL = 0.46, 0.42, 0.8

-- A gun at real size from its bore c: one-piece round 8.2 c long, 1.4 c across, racked at 1.6 c; breech 4.8 c wide;
-- breech and recoil 8.75 c behind the trunnions (120 mm: 0.98 m round, 0.17 m rim, 0.19 m pitch, 0.58 m breech).
local function Gun(c)
	local big = c >= 0.075
	return { c = c, big = big, round = 8.2 * c, pitch = 1.6 * c, breech = max(0.25, 4.8 * c), back = big and 8.75 * c or 0.5,
		long = (c < 0.02 and 130 or big and 44 or 80) * c, tube = max(0.02, 0.7 * c), mass = big and 3.2 * (c / 0.12) ^ 2 or c < 0.02 and 0.04 or 0.5,
		perRound = big and 0.02 * (c / 0.12) ^ 2 or c < 0.02 and 0.00012 or 0.0009 }
end

-- What a face with outward normal n must stop: the frontal arc's threat within +-30 deg of ahead, the all-round threat,
-- and fragments from above; seen through the face's slope. Full-bore shot glances off past about 70 deg, long rods
-- only past 80 deg (ACF).
-- On the hull only faces looking within 60 deg of ahead take the frontal arc: a hull side met by a shot from 30 deg
-- off the nose is hit at 60 deg, so real hulls leave it to the glacis, the turret and skirts.
local function Need(req, n, hull)
	local t, front = 0, false
	for az = -30, 30, 10 do
		if hull and n[3] < 0.5 then break end
		local c = n[3] * cos(rad(az)) + n[1] * sin(rad(az))
		if c > 0 and c >= 0.35 - 0.18 * (req.rod or 0) then
			if req.front * c > t then t, front = req.front * c, true end
		end
	end
	for az = 0, 345, 15 do
		local c = n[3] * cos(rad(az)) + n[1] * sin(rad(az))
		if c > 0 and req.side * c > t then t, front = req.side * c, false end
	end
	if n[2] > 0 and (req.top or 0) * n[2] > t then t, front = req.top * n[2], false end
	if n[2] < -0.5 then t = max(t, req.mine or (req.top or 0)) end
	-- every armoured hull needs plate stiff enough to carry itself; a soft-skinned one only sheet
	return max(t, (req.front + req.side > 0) and 0.008 or 0.002), front
end

-- the protected volume's faces pushed out by their armour: the outer planes, and the armour's mass
local function Armour(req, planes, hull)
	local out, mass = {}, 0
	for i, p in ipairs(planes) do
		local t, front = Need(req, p.n, hull)
		out[i] = { n = p.n, h = p.h + t, t = t, front = front }
	end
	local body, ym, zm = Body(out), 0, 0
	for _, f in ipairs(body or {}) do
		local t, front = 0, false
		for _, p in ipairs(out) do if p.n == f.n then t, front = p.t, p.front end end
		local m = Area(f.loop) * t * STEEL / (front and (req.gain or 1) or 1)
		local cy, cz = 0, 0
		for _, q in ipairs(f.loop) do cy, cz = cy + q[2] / #f.loop, cz + q[3] / #f.loop end
		mass, ym, zm = mass + m, ym + m * cy, zm + m * cz
	end
	return out, mass, body, mass > 0 and ym / mass or 0, mass > 0 and zm / mass or 0
end

local Pass
--- req, ch { engine = rear|front|beside|under, lie = 0|1, ammo = bustle|hull|auto|rear|belt|none, motor = diesel|turbine,
--- drive = tracks|wheels }, mass guess -> the vehicle (v.mass is the weight this pass adds up to), or nil and why.
function Pass(req, ch, mass)
	local w, armoured = req.width, req.front + req.side > 0
	local gun = req.gun and Gun(req.gun)
	local v = { ch = ch, parts = {}, blocks = {}, why = {} } -- v.broken: a limit that depends on the weight, judged once it settles
	local function Part(name, paint, planes) local b = Body(planes) if b then v.parts[#v.parts + 1] = { name = name, paint = paint, body = b } end return b end

	-- 1. Automotive, from the weight: power for the speed, the pack's real volume, fuel for the range
	local tracks = ch.drive == "tracks"
	local power = mass * (tracks and 0.25 or 0.13) * req.speed
	local packVol = power / ((ch.motor == "turbine" and 1.15 or 1) * (190 + 150 * (req.industry or 0.5)))
	local packT = power * (ch.motor == "turbine" and 4.5 or 5.5) / 1000
	local fuelVol = req.range * mass * 0.045 * (ch.motor == "turbine" and 1.6 or 1) * (tracks and 1 or 0.6) / 1000

	-- 2. Running gear: a band of track or wheels down each side, with the hull between the bands and over them
	local band, run = {}, {}
	if tracks then
		run.d = max(0.55, min(0.8, 0.5 + 0.004 * mass))
		band.w = max(0.38, min(0.7, mass * G / (2 * req.soil * 4.2)))
		band.h, run.belly = run.d + 0.28, BELLY
	else
		local per = armoured and 9.5 or 8
		run.axles = max(2, ceil(mass / per))
		local tyre = mass / (2 * run.axles)
		run.d, run.tw = 0.77 + 0.083 * tyre, 0.30 + 0.025 * tyre
		if tyre * G / (run.tw * 0.35 * run.d) > req.soil * 1.05 then v.broken = "its tyres sink: the ground is too soft for wheels" end
		band.w, band.h = run.tw + 0.08, run.d + 0.12
		run.belly = armoured and CLEARANCE + 0.1 or run.d / 2 + 0.35
	end

	-- 3. The payload at real size, arranged inside out: zones front to back, each a box of what it holds
	local side = Need(req, { 1, 0, 0 })
	local outer = w / 2 - side
	local inner = outer - band.w
	if inner < 0.45 then return nil, "too narrow between its running gear for anyone to sit" end
	local floorY = run.belly + Need(req, { 0, -1, 0 })
	local drv = DRIVER[ch.lie]
	local packH = min(1.15, 2 * inner * 0.9)
	-- engine under the crew (a cab-over truck): the pack under the driver's floor, which rises over it
	if ch.engine == "under" then floorY = floorY + packH + 0.05 end
	local high = max(drv.h, packH) + 0.05
	local crew = req.crew or 2
	local zones = {}
	local function Zone(name, len, h, rigid) zones[#zones + 1] = { name = name, len = len, h = h or high, rigid = rigid ~= false } return zones[#zones] end

	-- the gun and its turret basket: a station each side of the breech, a standing loader unless the rounds load themselves
	local turret = gun and gun.c >= 0.02
	local ring, upCrew = 0, 0
	if turret then
		upCrew = gun.big and (ch.ammo == "auto" and 2 or 3) or 2
		ring = gun.breech + STATION + (upCrew == 3 and LOADER.w or STATION) + 0.2
		if ring > 2 * outer - 0.1 then return nil, "the turret ring does not fit the hull's width" end
	end
	crew = max(crew, upCrew + 1)
	local hullCrew = crew - upCrew
	local rounds = req.rounds or 0
	local rackRounds = gun and gun.big and (ch.ammo == "hull" and rounds or ch.ammo == "auto" and max(0, rounds - CAROUSEL.n) or 0) or 0
	local besideW = 2 * inner - 0.65 * hullCrew
	-- beside the driver: the engine, a rack of rounds, or nothing
	local front = Zone("driver", drv.l)
	front.beside = ch.engine == "beside" and "engine" or rackRounds > 0 and "rack" or nil
	if ch.engine == "beside" and besideW < 0.6 then return nil, "no room for the engine beside the driver" end
	if ch.engine == "front" then table.insert(zones, 1, { name = "engine", len = 0, h = packH + 0.1, rigid = true }) end
	if turret then Zone("fighting", ring + 0.1, high).turret = true end
	if req.troops then
		if 2 * inner < 2 * TROOP.deep + TROOP.aisle then return nil, "too narrow for two benches of soldiers" end
		high = max(high, TROOP.h + 0.05)
		Zone("troops", ceil(req.troops / 2) * TROOP.pitch + 0.4, TROOP.h + 0.05).door = true
	end
	if ch.ammo == "rear" then Zone("ammunition", gun.round + 0.25, high) end
	-- a crew worth saving leaves by the back, away from the enemy: a passage, when nothing else back there has a door
	if (req.exit or 0) > 0 and ch.engine ~= "rear" and not (req.troops or req.cargo) then Zone("way out", 1.0, high).door = true end
	if req.cargo then
		local bedW = 2 * outer
		Zone("cargo", req.cargo / (bedW * BED_WALL), BED_WALL, false).door = true
	end
	if ch.engine == "rear" then
		if req.troops or req.cargo then return nil, "soldiers and loads cannot get out past a rear engine" end
		Zone("engine", 0, packH + 0.1)
	end
	-- the pack between the bands, its cooling over them; fuel fills the room over the bands and beside the driver
	local engineZone
	for _, z in ipairs(zones) do if z.name == "engine" then engineZone = z end end
	local packW = ch.engine == "beside" and besideW or 2 * inner
	local packLen = packVol * 2 / 3 / (packW * packH)
	if engineZone then engineZone.len = packLen else front.len = max(front.len, packLen) end
	-- 4. The hull's length, from the zones and from the tracks' need to steer: contact 1.4-1.8 times the track centres
	local long = 0.15
	for _, z in ipairs(zones) do long = long + z.len end
	local gauge = w - band.w
	if tracks then
		local overhang = 3.4 * run.d
		run.contact = long - overhang
		-- long enough to steer, and to spread the weight on the widest track it can carry (0.7 m)
		local need = max(1.4 * gauge, mass * G / (2 * req.soil * 0.7))
		if run.contact < need then
			local extra = need - run.contact
			table.insert(zones, #zones + (ch.engine == "rear" and 0 or 1), { name = "stowage", len = extra, h = high, rigid = false })
			long, run.contact = long + extra, need
		end
		if run.contact > 1.8 * gauge then v.broken = "too long to steer on tracks" end
		band.w = max(band.w, mass * G / (2 * req.soil * run.contact))
		if band.w > 0.7 then v.broken, band.w = "sinks: no track it can carry spreads its weight", 0.7 end
	end
	local roofIn = floorY + high
	local overBand = 2 * band.w * max(0, roofIn - band.h) * long * 0.8
	local spare = overBand - packVol / 3 - (front.beside == nil and (2 * inner - 0.65 * hullCrew) * drv.h * drv.l or 0)
	if fuelVol > max(0, spare) then
		local more = (fuelVol - max(0, spare)) / (2 * inner * high)
		if engineZone then engineZone.len = engineZone.len + more else front.len = front.len + more end
		long = long + more
	end
	if tracks then run.contact = min(run.contact + 0, long - 3.4 * run.d) end

	-- place the zones front to back
	local z = -0.15
	for _, zz in ipairs(zones) do zz.z1, zz.z0 = z, z - zz.len z = zz.z0 end
	v.zones, v.long = zones, long

	-- 5. The turret: its floor on the hull floor (or on the carousel), its roof over a seated crew, a standing loader
	-- and the breech at full depression; its trunnions high enough for the gun to clear the deck ahead
	local zT, yT, tPlanes
	local roofT = Need(req, { 0, 1, 0 })
	local roofOut = roofIn + roofT
	if turret then
		for _, zz in ipairs(zones) do if zz.turret then zT = (zz.z0 + zz.z1) / 2 end end
		local basket = floorY + (ch.ammo == "auto" and CAROUSEL.h or 0)
		local deck = -zT - ring / 2
		yT = max(roofOut + gun.tube + 0.15 + deck * tan(rad(req.depression or 8)), basket + 0.3 + gun.back * sin(rad(20)) + gun.breech * 0.3)
		local top = max(basket + (upCrew == 3 and LOADER.h or SEATED), yT + gun.back * sin(rad(req.depression or 8)) + gun.breech * 0.35)
		local back = ch.ammo == "bustle" and BUSTLE_DEEP or RADIOS / (ring * RACK_HIGH)
		local half = ring / 2 + 0.05
		tPlanes = Box(-half, half, roofOut, top, zT - ring / 2 - back, zT + ring / 2)
		v.pivot = { 0, yT, zT + ring / 2 }
	end

	-- 6. The hull's protected volume: between the bands up to them, over them to the roof; its front set by the
	-- driver's sight to the ground 7 m ahead, its belly plate swept up to meet the ground ahead
	local eye = { 0, roofOut + 0.06, front.z1 - drv.l * 0.75 }
	local dz, dy = 7 - (eye[3] - 0), eye[2]
	local sl = sqrt(dz * dz + dy * dy)
	local glacisN = { 0, dz / sl, dy / sl }
	local glacisOut = Dot(glacisN, { 0, 0, eye[3] + 7 })
	local glacisIn = glacisOut - Need(req, glacisN)
	local lowerN = { 0, -0.6, 0.8 }
	local lowerIn = Dot(lowerN, { 0, floorY, -0.4 })
	-- the rigid things ahead of the driver's eye must sit under his line of sight
	-- (ahead of his eye the driver is only knees and feet)
	for _, zz in ipairs(zones) do
		local pts = zz == front and { { 0.6, eye[3] + 0.35 }, { 0.35, zz.z1 } } or { { zz.h, min(zz.z1, 0) } }
		for _, p in ipairs(pts) do
			if zz.rigid and zz.z1 > eye[3] + 0.05 and Dot(glacisN, { 0, floorY + p[1], p[2] }) > glacisIn + 1e-3 then return nil, "the " .. zz.name .. " blocks the driver's view" end
		end
	end
	local lower = { { n = { 1, 0, 0 }, h = inner }, { n = { -1, 0, 0 }, h = inner }, { n = { 0, -1, 0 }, h = -floorY }, { n = { 0, 1, 0 }, h = band.h },
		{ n = { 0, 0, 1 }, h = 0 }, { n = { 0, 0, -1 }, h = long }, { n = glacisN, h = glacisIn }, { n = lowerN, h = lowerIn } }
	local upper = { { n = { 1, 0, 0 }, h = outer }, { n = { -1, 0, 0 }, h = outer }, { n = { 0, -1, 0 }, h = -band.h }, { n = { 0, 1, 0 }, h = roofIn },
		{ n = { 0, 0, 1 }, h = 0 }, { n = { 0, 0, -1 }, h = long }, { n = glacisN, h = glacisIn } }
	local shellMass, shellY, shellZ = 0, 0, 0
	local cargoZone
	for _, zz in ipairs(zones) do if zz.name == "cargo" then cargoZone = zz end end
	if cargoZone and not armoured then
		-- a soft-skinned load carrier: the crew's cab and the engine are boxes, the load rides on an open bed
		local cabEnd = cargoZone.z1
		lower[6].h, upper[6].h = -cabEnd, -cabEnd
		local bedY = run.belly + 0.25
		Part("bed", "hull", Box(-outer, outer, bedY, bedY + 0.08, cargoZone.z0, cargoZone.z1))
		for _, s in ipairs({ -1, 1 }) do Part("bed side", "hull", Box(s > 0 and outer - 0.04 or -outer, s > 0 and outer or -outer + 0.04, bedY, bedY + BED_WALL, cargoZone.z0, cargoZone.z1)) end
		Part("tailgate", "hull", Box(-outer, outer, bedY, bedY + BED_WALL, cargoZone.z0, cargoZone.z0 + 0.04))
		for _, s in ipairs({ -0.5, 0.5 }) do Part("frame rail", "dark", Box(s - 0.06, s + 0.06, run.d / 2 + 0.1, bedY, -long, -0.3)) end
		shellMass = shellMass + 2 * outer * cargoZone.len * 0.08 * 0.6 * STEEL / 7.85 + 0.25 * long
	end
	for _, list in ipairs({ lower, upper }) do
		local planes, m, body, cy, cz = Armour(req, list, true)
		shellY, shellZ = shellY + m * cy, shellZ + m * cz
		shellMass = shellMass + m
		if body then v.parts[#v.parts + 1] = { name = list == lower and "lower hull" or "upper hull", paint = "hull", body = body } end
		if list == upper then v.hullPlanes = planes end
	end
	local turretMass = 0
	if tPlanes then
		local planes, m, body = Armour(req, tPlanes)
		turretMass = m
		if body then v.parts[#v.parts + 1] = { name = "turret", paint = "hull", body = body } end
		v.turretPlanes = planes
	end

	-- 7. The weight: armour, then every component at its real mass
	local gunT = gun and gun.mass + rounds * gun.perRound or 0
	local runT = tracks and (2 * (2 * long + 1) * band.w * 0.35 + 0.06 * mass) or (run.axles * 0.3 + 0.08 * mass)
	local systems = 0.04 * mass + (gun and gun.big and 0.015 * mass or 0)
	v.mass = shellMass + turretMass + gunT + packT + fuelVol * FUEL + runT + systems + crew * 0.1 + (req.troops or 0) * 0.11 + (req.load or 0) + 0.5
	v.split = { hull = shellMass, turret = turretMass, gun = gunT, engine = packT, fuel = fuelVol * FUEL, running = runT, systems = systems }
	v.power, v.fuel, v.run, v.band, v.crew, v.turret, v.ring, v.floorY, v.roofIn, v.roofOut, v.outer, v.inner = power, fuelVol, run, band, crew, turret, ring, floorY, roofIn, roofOut, outer, inner
	v.gun, v.eye, v.zT, v.gauge, v.armoured, v.tracks, v.upCrew = gun, eye, zT, gauge, armoured, tracks, upCrew
	-- where the weight sits, for balance and tipping: shell at the hull's middle and height, the rest where it is
	local zm, ym, mm = 0, 0, 0
	local function Put(m, y, zz) zm, ym, mm = zm + m * zz, ym + m * y, mm + m end
	Put(shellMass, shellMass > 0 and shellY / shellMass or floorY, shellMass > 0 and shellZ / shellMass or -long / 2)
	if zT then Put(turretMass + gunT, (roofOut + yT) / 2, zT) end
	for _, zz in ipairs(zones) do if zz.name == "engine" then Put(packT, floorY + packH / 2, (zz.z0 + zz.z1) / 2) end end
	if ch.engine == "beside" then Put(packT, floorY + packH / 2, (front.z0 + front.z1) / 2) end
	if ch.engine == "under" then Put(packT, floorY - packH / 2, (front.z0 + front.z1) / 2) end
	Put(v.mass - mm, run.belly + 0.3, -long / 2)
	v.cg = { ym / mm, zm / mm }
	return v
end

if TW then TW.VehPass = Pass end
return Pass
