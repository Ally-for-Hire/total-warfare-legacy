-- Realism lenses for a version 2 generated tank (TW.Pack.Design output). Pure Lua, no engine calls, read-only: it never
-- changes a design. Audit(design, bands) -> findings, measures. A finding is { id, lens, value, band, severity, detail }:
-- severity 0 is inside the real band; otherwise how far outside it, as a share of the band edge (0.5 = 50% off).
-- Frame (sv_pack.lua): inches and kilograms, x right, y up, z forward, hull inner floor at y = 0.

local Vehicle = {}
local abs, max, min, atan, deg, rad, sin, cos, sqrt = math.abs, math.max, math.min, math.atan, math.deg, math.rad, math.sin, math.cos, math.sqrt

local M_PER_IN, CM_PER_IN, MM_PER_IN = 0.0254, 2.54, 25.4
local KG_PER_CUBIC_IN = 0.016387 * 7.84 -- rolled homogeneous armour
local HP_PER_KW, ACF_TORQUE_MULT = 1.341, 2.5 -- ACF-3 globals.lua: DefineSetting("TorqueMult", 2.5); sv_toolkit.lua torque_mult
local SHARE_TOLERANCE = 0.05 -- a threat may find this share of the presented area weak before it is a finding
local LOS_TOLERANCE = 0.98 -- a plate within 2% of the threat holds (rounding of mm to inches and back)

local function Outside(value, band)
	if band.lo and value < band.lo then return (band.lo - value) / max(abs(band.lo), 1e-9) end
	if band.hi and value > band.hi then return (value - band.hi) / max(abs(band.hi), 1e-9) end
	return 0
end

local function Centroid(corners)
	local x, y, z = 0, 0, 0
	for _, p in ipairs(corners) do x, y, z = x + p.x, y + p.y, z + p.z end
	return { x = x / #corners, y = y / #corners, z = z / #corners }
end

local function BoxCentre(box) return { x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 } end

-- Every armour face of both shells: { normal, area (in2), mm, at, body }.
local function Faces(design)
	local list = {}
	for _, body in ipairs({ "hull", "turret" }) do
		for _, face in ipairs(design[body].shell.faces) do
			list[#list + 1] = { normal = face.normal, area = face.area, mm = (face.thickness or face.need) * MM_PER_IN, at = Centroid(face.corners), body = body }
		end
	end
	return list
end

-- A threat sweep: shots from each azimuth (degrees, 0 = dead ahead, + to the right) at an elevation, against the faces of
-- the bodies named. Returns the worst share of presented area whose line-of-sight thickness is below mm, and the thinnest.
local function Sweep(faces, bodies, azimuths, elevation, mm)
	local worst, thinnest = 0, math.huge
	for _, a in ipairs(azimuths) do
		local e = rad(elevation or 0)
		local s = { x = sin(rad(a)) * cos(e), y = sin(e), z = cos(rad(a)) * cos(e) } -- from the vehicle toward the shooter
		local shown, weak = 0, 0
		for _, f in ipairs(faces) do
			local c = f.normal.x * s.x + f.normal.y * s.y + f.normal.z * s.z
			if bodies[f.body] and c > 1e-3 then
				local los = f.mm / c
				shown = shown + f.area * c
				if los < mm * LOS_TOLERANCE then weak = weak + f.area * c end
				thinnest = min(thinnest, los)
			end
		end
		if shown > 0 then worst = max(worst, weak / shown) end
	end
	return worst, thinnest
end

local function Range(from, to, step)
	local list = {}
	for a = from, to, step do list[#list + 1] = a end
	return list
end

-- Centre of gravity: armour faces at their centroids, parts at their box centres, and the rest of the stated total
-- (running gear, drives, structure) at the track's centre at road wheel height.
local function CentreOfGravity(design, faces, groundY)
	local running = design.hull.running
	local sum, mx, my, mz = 0, 0, 0, 0
	local function Add(kg, p) sum, mx, my, mz = sum + kg, mx + kg * p.x, my + kg * p.y, mz + kg * p.z end
	for _, f in ipairs(faces) do Add(f.area * f.mm / MM_PER_IN * KG_PER_CUBIC_IN, f.at) end
	local trunnion = design.turret.trunnion and design.turret.trunnion.pos
	for _, part in ipairs(design.parts) do
		if part.box and part.box.min then
			-- a gun's mass sits at its trunnion (breech-heavy and balanced there), not at the middle of its barrel's box
			Add(part.mass or 0, part.kind == "gun" and trunnion or BoxCentre(part.box))
		end
	end
	local rest = design.mass.total - sum
	if rest > 0 then Add(rest, { x = 0, y = groundY + running.gear.roadRadius, z = (running.first + running.last) / 2 }) end
	return { x = mx / sum, y = my / sum, z = mz / sum }, sum, rest
end

function Vehicle.Audit(design, bands)
	local B, T = bands.tank, bands.threats
	local out, m = {}, {}
	local function Judge(id, lens, value, detail)
		out[#out + 1] = { id = id, lens = lens, value = value, band = B[id], severity = Outside(value, B[id]), detail = detail }
	end
	local function Threat(id, lens, severity, detail) out[#out + 1] = { id = id, lens = lens, value = severity, severity = severity, detail = detail } end

	local tonnes = design.mass.total / 1000
	local running, gear = design.hull.running, design.hull.running.gear
	local need = design.hull.need

	-- Mobility
	m.kw = design.pick.kw * (design.pick.count or 1) * ACF_TORQUE_MULT
	Judge("hpPerTonne", "mobility", m.kw * HP_PER_KW / tonnes, string.format("%.0f kW in game (catalogue %.0f x ACF 2.5) for %.1f t", m.kw, design.pick.kw, tonnes))
	local contactCm2 = 2 * gear.trackWidth * CM_PER_IN * running.span * CM_PER_IN
	Judge("groundPressure", "mobility", design.mass.total / contactCm2, string.format("%.0f in tracks, %.0f in on the ground", gear.trackWidth, running.span))
	Judge("steerRatio", "mobility", running.span / (2 * running.trackX), "track contact over track centres")
	Judge("clearance", "mobility", design.sheet.clearance * M_PER_IN)
	Judge("fuelPerTonne", "mobility", (design.fuel.placed or 0) / tonnes, string.format("%.0f L", design.fuel.placed or 0))

	-- Size
	local groundY = -need.belly / MM_PER_IN - design.sheet.clearance
	local roofY = design.turret.inner.max.y + design.turret.need.top / MM_PER_IN
	Judge("widthM", "size", 2 * (running.trackX + gear.trackWidth / 2) * M_PER_IN, "over the tracks, skirts not counted")
	Judge("heightM", "size", (roofY - groundY) * M_PER_IN, "ground to turret roof")

	-- Mass
	local faces = Faces(design)
	local cog, counted, rest = CentreOfGravity(design, faces, groundY)
	m.cogHeightM = (cog.y - groundY) * M_PER_IN
	Judge("turretShare", "mass", design.mass.turret / design.mass.total,
		string.format("turret %.1f t (armour %.1f t), hull %.1f t; turret side %d mm vs hull side %d mm", design.mass.turret / 1000,
			design.mass.turretArmour / 1000, design.mass.hull / 1000, design.turret.need.side, need.side))
	Judge("rollover", "mass", deg(atan(running.trackX / (cog.y - groundY))), string.format("centre of gravity %.2f m up", m.cogHeightM))
	Judge("balance", "mass", (cog.z - (running.first + running.last) / 2) / running.span,
		string.format("%.0f in from the track centre (+ forward); %.1f t placed, %.1f t spread on the running gear", cog.z - (running.first + running.last) / 2, counted / 1000, max(rest, 0) / 1000))

	-- Protection: plate thicknesses against baseline bands, then shots along real lines of fire
	Judge("sideMm", "protection", need.side, "hull side")
	Judge("roofMm", "protection", min(need.top, design.turret.need.top), "thinnest roof")
	Judge("bellyMm", "protection", need.belly, "hull floor")
	local both, turretOnly, hullOnly = { hull = true, turret = true }, { turret = true }, { hull = true }
	local ke = design.choice and design.choice.need and design.choice.need.ke or need.front
	local share, thin = Sweep(faces, turretOnly, Range(-30, 30, 5), 0, ke)
	Threat("turretFrontArc", "protection", share > SHARE_TOLERANCE and share or 0,
		string.format("%.0f%% of the turret seen within 30 deg of the front is under its own %d mm requirement (thinnest %d mm)", share * 100, ke, thin))
	share, thin = Sweep(faces, hullOnly, Range(-15, 15, 5), 0, ke)
	Threat("hullFrontArc", "protection", share > SHARE_TOLERANCE and share * 0.5 or 0,
		string.format("%.0f%% of the hull seen within 15 deg of the front is under %d mm (thinnest %d mm); the flat hull side shows, where real tanks hang heavy skirt plates (half weight: kit skirts are not counted)", share * 100, ke, thin))
	local sides = Range(60, 120, 10)
	for _, a in ipairs(Range(-120, -60, 10)) do sides[#sides + 1] = a end
	share, thin = Sweep(faces, both, sides, 0, T.kpv500.mm)
	Threat("sideKPV", "protection", share > 0 and share * 2 or 0,
		string.format("%.0f%% of the side is open to %s (%d mm; thinnest %d mm)", share * 100, T.kpv500.name, T.kpv500.mm, thin))
	share, thin = Sweep(faces, both, Range(150, 210, 15), 0, T.kpv1000.mm)
	Threat("rearKPV", "protection", share > SHARE_TOLERANCE and share or 0,
		string.format("%.0f%% of the rear is open to %s (%d mm; thinnest %d mm)", share * 100, T.kpv1000.name, T.kpv1000.mm, thin))
	share, thin = Sweep(faces, both, sides, 0, T.pg7v.mm)
	Threat("sideRPG", "protection", share * 0.25,
		string.format("%.0f%% of the side stops nothing from %s (%d mm); real tanks need skirts or ERA here too, so weighted low", share * 100, T.pg7v.name, T.pg7v.mm))

	-- Survivability and fighting
	local ring = design.turret.ring
	local ringBack = ring.pos.z - ring.size / 2
	for _, part in ipairs(design.parts) do
		if part.kind == "ammo" and part.box and part.box.min then
			local b = part.box
			if part.mount == "turret" and b.max.z <= ringBack + 1 then
				Threat("bustleNoBlastDoor", "survivability", 0.3, string.format("%s: %.1f t of rounds in the bustle with no blast door or blow-off panel (the packer has no such part)", part.name, part.mass / 1000))
			elseif part.mount == "turret" then
				Threat("ammoWithTurretCrew", "survivability", 0.6, string.format("%s: %.1f t of rounds reach %.0f in inside the turret ring, beside the crew, with no blast door", part.name, part.mass / 1000, b.max.z - ringBack))
			elseif b.max.y > design.hull.H / 3 then
				Threat("ammoHighInHull", "survivability", 0.4, string.format("%s: hull rounds up to %.0f in of a %.0f in hull, above the floor", part.name, b.max.y, design.hull.H))
			end
		end
	end
	Judge("depression", "fighting", design.turret.arc.down, "gun depression: hull-down positions need 6-10 deg")
	for _, problem in ipairs(design.problems or {}) do
		if not problem.warn then Threat("packerProblem", "build", 0.5, tostring(problem.rule) .. " " .. tostring(problem.a)) end
	end
	return out, m
end

-- The map lens: a design against the streets the probe measured (lua/tw/dev/probe_streets.lua, data/tw_live/streets.json:
-- sorted clear widths across nav links, inches, and at each corner the clear width of its two legs and how far it turns).
-- A link is closed to a vehicle narrower than its width plus a driving margin either side. A corner is closed only when the
-- hull's footprint physically cannot get round it: a tracked vehicle can creep and pivot, so it can follow any path its
-- rectangle fits along, and the test is the rigid rectangle round a corner, not a pivot on the spot.
-- streets = { Widths, Turns = { { a, b, turn } }, Map }.
local DRIVE_MARGIN = 12 -- inches of room a driver keeps each side (rule, unverified)
local STREETS_OPEN = 0.95 -- a vehicle built for a town uses at least this share of its streets and corners

local function ShareBelow(sorted, limit)
	local below = 0
	for _, v in ipairs(sorted) do if v < limit then below = below + 1 else break end end
	return #sorted > 0 and below / #sorted or 0
end

-- Whether a rectangle w wide and l long gets round a turn of phi degrees from a street a wide into one b wide (wall to
-- wall): at every tilt t its inner side passes the inside corner and its outer corners stay on the outer walls, so it needs
-- a / sin t + b / sin(phi - t) less what its width takes off at each wall (w cot of the angle met, when that angle is
-- acute). At 90 degrees this is l <= 2 (a sqrt 2 - w) for equal streets.
local TILT_STEPS = 64
local function RoundsCorner(a, b, phi, w, l)
	if w >= min(a, b) then return false end
	phi = rad(phi)
	for k = 1, TILT_STEPS - 1 do
		local t, u = phi * k / TILT_STEPS, phi * (TILT_STEPS - k) / TILT_STEPS
		local room = a / sin(t) + b / sin(u) - max(0, w * cos(t) / sin(t)) - max(0, w * cos(u) / sin(u))
		if room < l then return false end
	end
	return true
end

function Vehicle.Streets(design, streets)
	local out = {}
	local running, gear = design.hull.running, design.hull.running.gear
	local width = 2 * (running.trackX + gear.trackWidth / 2)
	local length = running.shape.z1 - running.shape.z0
	local map = tostring(streets.Map or "?")
	local closed = ShareBelow(streets.Widths or {}, width + 2 * DRIVE_MARGIN)
	out[#out + 1] = { id = "streetsClosed", lens = "streets", value = closed, severity = max(0, closed - (1 - STREETS_OPEN)),
		detail = string.format("%.0f%% of %s's %d measured streets are narrower than %.1f m (%.1f m wide + %.1f m margin)", closed * 100, map,
			#(streets.Widths or {}), (width + 2 * DRIVE_MARGIN) * M_PER_IN, width * M_PER_IN, 2 * DRIVE_MARGIN * M_PER_IN) }
	local turns, shut = streets.Turns or {}, 0
	for _, c in ipairs(turns) do
		if not RoundsCorner(tonumber(c.a) or 0, tonumber(c.b) or 0, tonumber(c.turn) or 0, width, length) then shut = shut + 1 end
	end
	closed = #turns > 0 and shut / #turns or 0
	out[#out + 1] = { id = "cornersClosed", lens = "streets", value = closed, severity = max(0, closed - (1 - STREETS_OPEN)),
		detail = string.format("%.0f%% of %s's %d corners are too tight to get a %.1f m long, %.1f m wide hull round at all", closed * 100, map,
			#turns, length * M_PER_IN, width * M_PER_IN) }
	return out
end

return Vehicle
