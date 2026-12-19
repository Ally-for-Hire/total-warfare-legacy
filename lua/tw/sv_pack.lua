-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Pack: where every part of a vehicle goes, and the armour that costs least round them. Every part is a box of its real
-- ACF size; parts sit where a real vehicle has them, spaced by the least ACF allows, and among the arrangements a class
-- sheet allows the one whose armour (TW.Form's wrap) costs least is chosen. One call: Pack.Design(choice, opts).
-- Pure Lua 5.1, no engine calls. Frame as sv_form.lua: x across (+x the vehicle's right), y up, z forward, inches; y = 0 is the
-- hull's inner floor, z = 0 its inner rear wall, x = 0 the centreline.
--
-- ACF facts the placement obeys (read from the installed ACF-3 lua folder):
--   overlap       acf/combat/overlap_check_sv.lua: every ACF entity of a contraption is tested against every other with its
--                 collision shape; an overlap disables the part. Exempt: acf_baseplate, acf_waterjet, acf_controller and
--                 acf_turret (ring and trunnion). Armour props are not ACF entities. A model's bounding box holds its
--                 collision shape, so boxes that do not intersect are safe at any turret traverse and gun elevation.
--   crate sizes   acf/core/round_functions.lua GetRoundProperties, GetCassetteGrid, GetCassetteCapacity.
--   gearbox       entities/acf_gearbox/init.lua UpdateGearbox: ports of shape T; the model scales by GearboxScale.
--   engine        entities/acf_engine/init.lua: a transaxial engine's output is at its origin, along its local -y.
--   drive angle   acf/core/utilities/util_sh.lua DetermineDriveshaftAngle; above ACF.MaxDriveshaftAngle the link breaks.
--   turret motor  entities/acf_turret/init.lua: a motor links within ringSize / 2 * 1.2 + 12 + motorSize * 7.5 of the ring.
--   lines of sight  entities/acf_gun/init.lua (crew to breech, breech room), entities/acf_autoloader/init.lua.
--
-- Units: inches, kilograms, millimetres for armour and calibre, degrees for angles.
-- Sections: sheet, geometry, sizes, sweep and spot, needs, parts, turret, hull, search, design, check.

TW = TW or {}
local Pack = TW.Pack or {}
TW.Pack = Pack

local abs, ceil, cos, floor, huge, max, min, rad, sin, sqrt = math.abs, math.ceil, math.cos, math.floor, math.huge, math.max, math.min, math.rad, math.sin, math.sqrt

-- The yield of the Pack.Design call in progress (opts.yield, such as TW.Yield, which yields only once its slice is spent):
-- the heavy steps of a design call it between them so a live build never holds a tick.
local DesignYield
local function Breathe() if DesignYield then DesignYield() end end
local deg, acos = math.deg, math.acos

local CM_PER_INCH, MM_PER_INCH = 2.54, 25.4
local EPS = 1e-6 -- boxes that overlap by no more than this are touching
local LINK_DISTANCE = 650 -- ACF.LinkDistance: the longest link between two entities
local WARN_ANGLE, BREAK_ANGLE = 68, 85 -- driveshaft angle above which ACF warns, and above which the link breaks
local SPOT_STEP = 2 -- inches between the candidate centres Pack.Spot tries

---------------------------------------------------------------------------------------------------------------------
-- The class sheet
---------------------------------------------------------------------------------------------------------------------

--- The class sheets: every number a class's placement depends on, with where it comes from. Class knowledge stays in
--- these tables; the code reads the sheet it is given. A sheet is chosen by Pack.Design's opts.sheet.
Pack.SHEETS = {
	tank = {
		gap = 1, -- least space between two ACF parts (sv_chassis.lua FUEL_CLEARANCE; ACF's overlap test insets its samples at least 0.5)
		shaft = 4, -- between the engine's port and the gearbox's input along the shaft (sv_chassis.lua SHAFT)
		loaderGap = 6, -- least distance of the autoloader's front behind the breech (sv_chassis.lua LOADER_GAP; ACF's efficiency is full at 6)
		breechIn = 4, -- the armour covers the gun from its rear end to this far ahead of its origin (sv_chassis.lua BREECH_IN)
		arc = { up = 20, down = 10, least = 3 }, -- elevation and depression wanted when the choice asks none (sv_chassis.lua ELEVATION_MAX, ELEVATION_MIN), depression at least (DEPRESSION_LEAST)
		reach = 100, -- D1 + D2 for full manual loading (ACF Normalize(D1 + D2, 300, 100), LoaderBestDist)
		reachMost = 300, -- D1 + D2 where ACF's loading factor reaches nothing (LoaderWorstDist)
		steer = { low = 1.25, high = 1.8 }, -- track on the ground over track spacing (dev/docs/TANK_DESIGNER.md step 9)
		balance = { low = 0.42, high = 0.58 }, -- centre of mass along the road wheel span: real tanks keep within 5% of the middle, 8% at most (dev/docs/REALISM.md)
		ergo = { Driver = 1, Gunner = 1, Commander = 1, Loader = 1 }, -- least crew_models ergo score a role accepts
		crewMass = 80, -- kg (catalogue crew)
		pivots = { 0, 0.5, 1 }, -- trunnion behind the gun's origin, as a share of the breech's distance
		rings = { "middle", "breech" }, -- where the ring's centre goes along the turret
		cassettes = { "above", "below", "beside", "behind" }, -- where a cassette sits relative to its autoloader
		turretCrew = { -- per crew count in the turret: the patterns to try; each is { left column, right column }, front to back
			[2] = { { { "Gunner" }, { "Commander" } }, { { "Gunner", "Commander" }, {} } },
			[3] = { { { "Gunner", "Commander" }, { "Loader" } }, { { "Gunner" }, { "Commander", "Loader" } }, { { "Gunner", "Loader" }, { "Commander" } } },
		},
		capsule = { -- all crew in the hull (unmanned turret): rows front to back, each row left to right
			{ { "Driver", "Gunner", "Commander" } },
			{ { "Driver" }, { "Gunner", "Commander" } },
		},
		driver = { "centre", "left" }, -- where a lone driver sits across the hull
		order = { -- stations from the hull's rear wall forward, by the engine's end (choice.engineAt); passengers ride with it in front,
			-- so the troop bay is the rearmost station and nothing lies between it and the rear wall
			rear = { "powerpack", "tank", "magazine", "fighting", "front" },
			front = { "bay", "magazine", "fighting", "tank", "front" },
		},
		-- what the armour is asked for where the choice states no figure (Pack.Needs): frontal arcs in degrees each side as real
		-- tanks rate theirs (dev/tools/realism/vehicle.lua sweeps the same); rear = share of the side, belly = share of the roof
		-- below level 2, turretSide = least share of the front (the prototype's armour())
		needs = { hullArc = 15, sideArc = 30, turretArc = 30, rear = 0.6, belly = 0.6, turretSide = 0.45 },
		-- Running gear (tracks, wheels, torsion bars, final drives) is 15-21% of a real tank's weight (M1A2 ~9.2 t of 62; track
		-- pair 4.6-5.3 t); the physics wheels carry WHEEL_MASS each and the rest is real ACF armour round each track run
		-- (dev/docs/REALISM.md). A tank figure, used for every tracked vehicle.
		runningShare = 0.18,
		-- A real powerpack (engine, transmission, cooling, final drives) weighs 3.44 (M1, 3.855 t / 1120 kW) to 5.56 kg/kW
		-- (Leopard 2, 6.12 t / 1100 kW); ACF's engine and gearbox are lighter, and the rest is a housing of real ACF armour round
		-- them, rated for the power the vehicle needs. A tank figure, used for every vehicle.
		powerpackKgPerKw = 4.5,
		-- A passenger takes the crew model of the sitting posture that needs least floor, and the way out between the seats is as
		-- wide as the narrowest standing model's shoulders (catalogue crew_models; the fit of a seated soldier is unmeasured).
		passenger = { seat = "Sitting", walk = "Standing" },
		fuel = { "besideEngine", "besideGearbox", "aboveGearbox", "underBasket", "besideBasket", "besideDriver" }, -- slots fuel fills, in order, before the "tank" station
		ammo = { "underBasket", "besideBasket" }, -- slots hull ammunition fills, in order, before the "magazine" station
		motor = { -- sv_chassis.lua Chassis.Spec
			-- the traverse motor: size = clamp(ringSize / per, low, high), made larger when turning the turret needs it, and
			-- geared for `rate` degrees a second, the slowest power traverse of a modern main battle tank (T-72; an M1A2 does a
			-- turn in 9 s, which is 40)
			ring = { per = 55, low = 0.5, high = 2, rate = 24, rates = { 20, 16 }, reserve = 1.15, spread = 1.3 }, -- rates: a turret whose motor would widen the ring past spread x the crew's takes a slower traverse; reserve: armour as cut outweighs the estimate the motor is sized on
			gun = { per = 12, low = 0.5, high = 1.5, teeth = 40, reach = 11 }, -- size from the trunnion's; at most `reach` from the pivot along the trunnion's axis
		},
		wrap = { budget = 6, gain = 0.01 }, -- Form.Wrap's stop rule when the caller gives none (measured: cuts stop paying at 6 to 8)
		sweep = { segment = 8, step = 2.5 }, -- accuracy of the swept boxes: slice length (inches) and angle step (degrees)
		keep = 3, -- how many of the cheapest arrangements (by box cost) are wrapped and compared
		clearance = 20, -- the hull's outer belly above the ground (today's generator: Chassis.GROUND -86, belly -66)
		-- ACF's Remote Turret Controller, which a hull gunner needs to aim the gun: model models/props_c17/tv_monitor01.mdl
		-- (acf/entities/turrets/turrets.lua, entities/acf_turret_controller/init.lua). lo and size are the model's hull box in
		-- inches along its local axes, read from the game's hl2_misc_dir.vpk (the model is not in the part catalogue); the
		-- gunner's line to it must be within `cone` degrees of the gunner's forward.
		screen = { lo = { -7.28, -11.21, -8.28 }, size = { 14.56, 22.42, 16.56 }, cone = 60, facing = "rear" },
	},
}

---------------------------------------------------------------------------------------------------------------------
-- Boxes and facings
---------------------------------------------------------------------------------------------------------------------

--- A box { min = { x, y, z }, max = { x, y, z } } from its two corners' numbers (what Form.Wrap takes).
function Pack.NewBox(x0, y0, z0, x1, y1, z1)
	return { min = { x = x0, y = y0, z = z0 }, max = { x = x1, y = y1, z = z1 } }
end
local NewBox = Pack.NewBox

--- Whether two boxes are closer than gap on every axis (gap 0: they overlap by more than 1e-6; touching is not near).
function Pack.Near(a, b, gap)
	local limit = (gap or 0) - EPS
	local am, ax, bm, bx = a.min, a.max, b.min, b.max
	return max(am.x - bx.x, bm.x - ax.x) < limit and max(am.y - bx.y, bm.y - ax.y) < limit and max(am.z - bx.z, bm.z - ax.z) < limit
end

--- Whether box a lies inside box b, give or take tolerance.
function Pack.Inside(a, b, tolerance)
	tolerance = tolerance or EPS
	return a.min.x >= b.min.x - tolerance and a.min.y >= b.min.y - tolerance and a.min.z >= b.min.z - tolerance
		and a.max.x <= b.max.x + tolerance and a.max.y <= b.max.y + tolerance and a.max.z <= b.max.z + tolerance
end
local Inside = Pack.Inside

local function Bounds(boxes)
	local x0, y0, z0, x1, y1, z1 = huge, huge, huge, -huge, -huge, -huge
	for _, box in ipairs(boxes) do
		x0, y0, z0 = min(x0, box.min.x), min(y0, box.min.y), min(z0, box.min.z)
		x1, y1, z1 = max(x1, box.max.x), max(y1, box.max.y), max(z1, box.max.z)
	end
	return NewBox(x0, y0, z0, x1, y1, z1)
end

local function Shifted(box, dx, dy, dz)
	return NewBox(box.min.x + dx, box.min.y + dy, box.min.z + dz, box.max.x + dx, box.max.y + dy, box.max.z + dz)
end

local function Grown(box, by)
	return NewBox(box.min.x - by, box.min.y - by, box.min.z - by, box.max.x + by, box.max.y + by, box.max.z + by)
end

local function Volume(box)
	return (box.max.x - box.min.x) * (box.max.y - box.min.y) * (box.max.z - box.min.z)
end

local function Round(value) return floor(value + 0.5) end

-- A facing's map from a model's local axes (x forward, y left, z up) to the pack frame.
local FACING_MAP = {
	front = function(lx, ly, lz) return -ly, lz, lx end,
	left = function(lx, ly, lz) return -lx, lz, -ly end,
	rear = function(lx, ly, lz) return ly, lz, -lx end,
	right = function(lx, ly, lz) return lx, lz, ly end,
}
--- The four facings a part can have: "front", "left", "rear", "right" (the direction its model's +x points in the pack frame).
Pack.FACINGS = { "front", "left", "rear", "right" }

--- A local offset (lx, ly, lz) of an entity whose model's +x points `facing` ("front" | "left" | "rear" | "right"), as the
--- pack frame's x, y, z (before the entity's origin is added). Front: x = -ly, z = lx; left: x = -lx, z = -ly; rear: x = ly,
--- z = -lx; right: x = lx, z = ly; always y = lz.
function Pack.Facing(facing, lx, ly, lz)
	return FACING_MAP[facing](lx, ly, lz)
end
local Facing = Pack.Facing

--- The pack-frame box of a model box (lo = its minimum corner, size = its extents, both { lx, ly, lz } in local axes)
--- for an entity facing `facing` at `origin` = { x, y, z }.
function Pack.BoxAt(lo, size, facing, origin)
	local ax, ay, az = Facing(facing, lo[1], lo[2], lo[3])
	local bx, by, bz = Facing(facing, lo[1] + size[1], lo[2] + size[2], lo[3] + size[3])
	return NewBox(min(ax, bx) + origin.x, min(ay, by) + origin.y, min(az, bz) + origin.z,
		max(ax, bx) + origin.x, max(ay, by) + origin.y, max(az, bz) + origin.z)
end
local BoxAt = Pack.BoxAt

local ZERO = { x = 0, y = 0, z = 0 }

-- A placed copy of a part spec ({ name, kind, mount, lo, size, mass, acf }): facing, origin and box added.
local function Placed(spec, facing, origin)
	local part = {}
	for key, value in pairs(spec) do part[key] = value end
	part.facing, part.origin = facing, { x = origin.x, y = origin.y, z = origin.z }
	part.box = BoxAt(spec.lo, spec.size, facing, origin)
	return part
end

-- The same, placed so that the box's minimum corner is at (x, y, z).
local function PlacedMin(spec, facing, x, y, z)
	local rel = BoxAt(spec.lo, spec.size, facing, ZERO)
	return Placed(spec, facing, { x = x - rel.min.x, y = y - rel.min.y, z = z - rel.min.z })
end

-- The same, placed so that the box's centre is at (x, y, z).
local function PlacedCentre(spec, facing, x, y, z)
	local rel = BoxAt(spec.lo, spec.size, facing, ZERO)
	return Placed(spec, facing, { x = x - (rel.min.x + rel.max.x) / 2, y = y - (rel.min.y + rel.max.y) / 2, z = z - (rel.min.z + rel.max.z) / 2 })
end

-- A local point of a placed part in the pack frame.
local function WorldPoint(part, point)
	local x, y, z = Facing(part.facing, point[1], point[2], point[3])
	return { x = part.origin.x + x, y = part.origin.y + y, z = part.origin.z + z }
end
--- A local point of a placed part, as pack-frame { x, y, z }: Pack.WorldPoint(part, { lx, ly, lz }).
Pack.WorldPoint = WorldPoint

local function Centre(box)
	return { x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 }
end

local function Distance(a, b)
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return sqrt(dx * dx + dy * dy + dz * dz)
end

---------------------------------------------------------------------------------------------------------------------
-- Sizes
---------------------------------------------------------------------------------------------------------------------

local function Toolkit() return TW.Toolkit end

local function Find(list, id)
	for _, entry in ipairs(list) do if entry.id == id then return entry end end
	return nil
end

--- The full-length round of a gun at a calibre, in inches: { length, diameter, caliber, lengthCm, caseMm } where length =
--- the catalogue's round.MaxLength (cm at the base calibre) scaled by calibre over cal.Base, diameter = caliber * CaseScale
--- over 25.4 (acf/core/round_functions.lua GetRoundProperties).
function Pack.Round(entry, caliber)
	local lengthCm = entry.round.MaxLength * caliber / entry.cal.Base
	return { length = lengthCm / CM_PER_INCH, diameter = caliber * entry.round.CaseScale / MM_PER_INCH, caliber = caliber,
		lengthCm = lengthCm, caseMm = caliber * entry.round.CaseScale }
end

local AP_NOSE = 0.84 -- ACF.APNoseFactor (acf/core/globals.lua): an AP projectile's share of a full cylinder of steel
local MM_TO_CM = 0.0393701 * 2.54 -- ACF.MmToInch * ACF.InchToCm, the factor ACF turns a calibre into centimetres with

local function Round2(value) return floor(value * 100 + 0.5) / 100 end

--- The mass in kg of one AP cartridge of a gun at a calibre, lengthIn inches long, as ACF weighs it with the case at its
--- widest (NeckingScale 1) and the most propellant the length allows (PropellantScale 1): the projectile's area times its
--- length times SteelDensity times APNoseFactor, plus the case's area times the propellant's length times PDensity
--- (acf/core/round_functions.lua RoundBaseGunpowder, UpdateRoundSpecs, UpdateRoundVolumes; acf/entities/ammo_types/ap.lua
--- UpdateRoundData, CartMass = PropMass + ProjMass). Densities are the catalogue's globals, in g/cm3.
function Pack.CartKg(entry, caliber, lengthIn)
	local globals = Toolkit().globals
	local scale = caliber / entry.cal.Base
	local maxLength = Round2(entry.round.MaxLength * scale)
	local calCm = caliber * MM_TO_CM
	local area = math.pi * (calCm / 2) ^ 2
	local caseScale = entry.round.CaseScale or globals.AmmoCaseScale
	local propArea = area * (1 + (caseScale * caseScale - 1) * globals.AmmoCaseFill)
	local minProj, minProp = Round2(calCm * 1.5), 0.01
	local maxProp = min(entry.round.PropLength * scale, maxLength - minProj)
	local maxProj = min(entry.round.ProjLength and entry.round.ProjLength * scale or maxLength, maxLength - minProp)
	local length = max(minProj + minProp, min(lengthIn * CM_PER_INCH, min(maxLength, maxProj + maxProp)))
	local ratio = min(1, maxProp / length, 1 - minProj / length)
	local propLength, projLength = Round2(length * ratio), Round2(length * (1 - ratio))
	return propArea * propLength * globals.PDensity / 1000 + area * projLength * globals.SteelDensity / 1000 * AP_NOSE
end

--- A Box crate of along * across * high rounds: its size along its local x, y, z and the rounds it holds.
function Pack.BoxCrate(round, along, across, high)
	return { along * round.length, across * round.diameter, high * round.diameter }, along * across * high
end

--- A Cassette crate (the mechanised shape an autoloader needs) of `stacks` (1 or 2) conveyor `width` and `height`: its
--- size along its local x, y, z and the rounds it holds (acf/core/round_functions.lua GetCassetteGrid, GetCassetteCapacity).
function Pack.CassetteCrate(round, stacks, width, height)
	local across, high = width + 2 * stacks, height + 2 * stacks
	return { round.length, across * round.diameter, high * round.diameter }, across * high - width * height
end

--- Whether a crate of this size (along its local x, y, z) is within ACF's limits (catalogue globals AmmoMaxLength along
--- x, AmmoMaxWidth along y and z).
function Pack.CrateLegal(size)
	local globals = Toolkit().globals
	return size[1] <= globals.AmmoMaxLength + EPS and size[2] <= globals.AmmoMaxWidth + EPS and size[3] <= globals.AmmoMaxWidth + EPS
end

--- A gun's box at a calibre: { lo, size, breech, scale } in the gun's local axes. ACF scales the model by caliber over
--- cal.Base on every axis; the breech point is breech.pos * ((caliber / 10) / breech.caliber).
function Pack.GunBox(entry, caliber)
	local scale = caliber / entry.cal.Base
	local box = { lo = {}, size = {}, scale = scale }
	for axis = 1, 3 do
		box.lo[axis], box.size[axis] = entry.lo_in[axis] * scale, entry.size_in[axis] * scale
	end
	if entry.breech then
		local factor = (caliber / 10) / entry.breech.caliber
		box.breech = { entry.breech.pos[1] * factor, entry.breech.pos[2] * factor, entry.breech.pos[3] * factor }
	end
	return box
end

local AUTOLOADER_KG = 250 -- entities/acf_autoloader/init.lua: an autoloader's mass is pi * scale.y ^ 2 * scale.x times this

--- The smallest legal autoloader for a round: { caliber (mm), length (cm), lo, size, scale, mass } with the box in its local
--- axes. AutoloaderCaliber is at least the case's diameter and AutoloaderLength at least the round's length, within the
--- catalogue's limits (entities/acf_autoloader/init.lua); the model scales per axis by (length_in / ref[1],
--- caliber_in / ref[2], caliber_in / ref[3]), and its mass is pi * scale[2] ^ 2 * scale[1] * AUTOLOADER_KG as ACF sets it.
function Pack.Autoloader(round)
	local kit = Toolkit()
	local globals, auto = kit.globals, kit.turret.autoloader
	local caliber = max(globals.MinAutoloaderCaliber, ceil(round.caseMm - 1e-9))
	local length = max(globals.MinAutoloaderLength, ceil(round.lengthCm - 1e-9))
	if caliber > globals.MaxAutoloaderCaliber or length > globals.MaxAutoloaderLength then return nil, "round outside the autoloader's limits" end
	local scale = { length / CM_PER_INCH / auto.ref_size[1], caliber / MM_PER_INCH / auto.ref_size[2], caliber / MM_PER_INCH / auto.ref_size[3] }
	local box = { caliber = caliber, length = length, lo = {}, size = {}, scale = scale, mass = math.pi * scale[2] ^ 2 * scale[1] * AUTOLOADER_KG }
	for axis = 1, 3 do
		box.lo[axis], box.size[axis] = auto.lo_in[axis] * scale[axis], auto.size_in[axis] * scale[axis]
	end
	return box
end

local GEARBOX_ID = "CVT-T"

--- The CVT-T gearbox for an engine: { entry, scale, mass, lo, size, ports } with the model box and the attachment positions
--- scaled by TW.Chassis.GearboxScale(engine entry) on every axis (ACF scales the attachments with the entity). ports.input
--- points local +x, ports.left (driveshaftL) local -y and ports.right (driveshaftR) local +y (acf_gearbox/init.lua UpdateGearbox,
--- shape T); each is { pos = { x, y, z }, dir = { x, y, z } } in the gearbox's local axes.
function Pack.Gearbox(engineEntry)
	local entry = Find(Toolkit().gearboxes, GEARBOX_ID)
	local scale = TW.Chassis.GearboxScale(engineEntry)
	local box = { entry = entry, scale = scale, mass = Round(entry.mass * scale ^ 3), lo = {}, size = {}, ports = {} }
	for axis = 1, 3 do
		box.lo[axis], box.size[axis] = entry.lo_in[axis] * scale, entry.size_in[axis] * scale
	end
	local function Port(attachment, direction)
		local pos = attachment.pos
		return { pos = { pos[1] * scale, pos[2] * scale, pos[3] * scale }, dir = direction }
	end
	box.ports.input = Port(entry.attach.input, { 1, 0, 0 })
	box.ports.left = Port(entry.attach.driveshaftL, { 0, -1, 0 })
	box.ports.right = Port(entry.attach.driveshaftR, { 0, 1, 0 })
	return box
end

--- An engine's output port in its local axes: { pos, dir }. A normal engine's is at shaft.pos pointing along local -x; a
--- transaxial one's (trans = true) is at its origin pointing along local -y (acf_engine/init.lua, IsTrans).
function Pack.EnginePort(entry)
	if entry.trans then return { pos = { 0, 0, 0 }, dir = { 0, -1, 0 } } end
	local pos = entry.shaft.pos
	return { pos = { pos[1], pos[2], pos[3] }, dir = { -1, 0, 0 } }
end

local function Angle(a, b)
	local la, lb = sqrt(a.x * a.x + a.y * a.y + a.z * a.z), sqrt(b.x * b.x + b.y * b.y + b.z * b.z)
	if la < EPS or lb < EPS then return 0 end
	return deg(acos(max(-1, min(1, (a.x * b.x + a.y * b.y + a.z * b.z) / (la * lb)))))
end

local function Sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end

-- A port of a placed part in the pack frame: { pos, dir }.
local function WorldPort(part, port)
	local dx, dy, dz = Facing(part.facing, port.dir[1], port.dir[2], port.dir[3])
	return { pos = WorldPoint(part, port.pos), dir = { x = dx, y = dy, z = dz } }
end

--- The driveshaft angle in degrees between a sending port and a receiving one, each { pos, dir } in the pack frame with dir
--- pointing out of the part: max(angle(OP - IP, Sin), angle(IP - OP, Sout)) (acf/core/utilities/util_sh.lua).
function Pack.LinkAngle(out, into)
	return max(Angle(Sub(out.pos, into.pos), into.dir), Angle(Sub(into.pos, out.pos), out.dir))
end

--- The angle in degrees of a gearbox output port's link to a wheel: angle(wheel - OP, Sout).
function Pack.WheelAngle(out, wheel)
	return Angle(Sub(wheel, out.pos), out.dir)
end

---------------------------------------------------------------------------------------------------------------------
-- Sweeping a box through the gun's elevation
---------------------------------------------------------------------------------------------------------------------

-- The elevations in degrees from -down to +up in steps of at most `step`, both ends and 0 included, and the largest step.
local function Elevations(down, up, step)
	local list, largest = {}, 0
	local below = down > 0 and ceil(down / step - 1e-9) or 0
	for i = below, 1, -1 do list[#list + 1] = -down * i / below end
	list[#list + 1] = 0
	local above = up > 0 and ceil(up / step - 1e-9) or 0
	for i = 1, above do list[#list + 1] = up * i / above end
	if below > 0 then largest = max(largest, down / below) end
	if above > 0 then largest = max(largest, up / above) end
	return list, largest
end

--- The boxes that hold a box at every gun elevation from -down to +up degrees about the x axis through `pivot` ({ y, z }):
--- the box is cut along z into slices no longer than opts.segment (default the tank sheet's), and each slice's box holds
--- its corners at every sampled elevation (opts.step degrees at most between samples, 0 and both ends included), grown by
--- the most a point can leave the sampled corners' range between two samples (radius * (1 - cos(half a step))). Elevation
--- a (muzzle up positive) moves z, y to z' = pivot.z + r cos a - s sin a, y' = pivot.y + r sin a + s cos a, with r = z - pivot.z
--- and s = y - pivot.y.
function Pack.Sweep(box, pivot, down, up, opts)
	opts = opts or Pack.SHEETS.tank.sweep
	local angles, largest = Elevations(down, up, opts.step)
	local cosines, sines = {}, {}
	for i, angle in ipairs(angles) do cosines[i], sines[i] = cos(rad(angle)), sin(rad(angle)) end
	local factor = 1 - cos(rad(largest / 2))
	local count = max(1, ceil((box.max.z - box.min.z - EPS) / opts.segment))
	local width = (box.max.z - box.min.z) / count
	local boxes = {}
	for slice = 1, count do
		local z0 = box.min.z + (slice - 1) * width
		local z1 = slice == count and box.max.z or z0 + width
		local y0, y1, zlo, zhi, radius = huge, -huge, huge, -huge, 0
		for _, y in ipairs({ box.min.y, box.max.y }) do
			for _, z in ipairs({ z0, z1 }) do
				local r, s = z - pivot.z, y - pivot.y
				radius = max(radius, sqrt(r * r + s * s))
				for i = 1, #angles do
					local zz, yy = pivot.z + r * cosines[i] - s * sines[i], pivot.y + r * sines[i] + s * cosines[i]
					y0, y1, zlo, zhi = min(y0, yy), max(y1, yy), min(zlo, zz), max(zhi, zz)
				end
			end
		end
		local grow = radius * factor
		boxes[slice] = NewBox(box.min.x, y0 - grow, zlo - grow, box.max.x, y1 + grow, zhi + grow)
	end
	return boxes
end

---------------------------------------------------------------------------------------------------------------------
-- First-fit placement of small parts
---------------------------------------------------------------------------------------------------------------------

-- The first candidate centre inside `allowed`, nearest to opts.prefer on a grid, that is free; the best so far is kept
-- until no later ring of the grid can be nearer. The obstacles are read as flat arrays.
local function SearchIn(allowed, half, flat, opts)
	local prefer, step, gap, accept, acceptAt = opts.prefer, opts.step or SPOT_STEP, opts.gap or 0, opts.ok, opts.okAt
	local lows, highs = {}, {}
	for index, axis in ipairs({ "x", "y", "z" }) do
		local low = ceil((allowed.min[axis] + half[axis] - prefer[axis]) / step - 1e-9)
		local high = floor((allowed.max[axis] - half[axis] - prefer[axis]) / step + 1e-9)
		if low > high then return nil end
		lows[index], highs[index] = low, high
	end
	local first = 0
	local last = 0
	for index = 1, 3 do
		first = max(first, lows[index] > 0 and lows[index] or (highs[index] < 0 and -highs[index] or 0))
		last = max(last, abs(lows[index]), abs(highs[index]))
	end
	local best, bestDistance = nil, huge
	local count, limit = flat.n, gap - EPS
	local x0, x1, y0, y1, z0, z1 = flat.x0, flat.x1, flat.y0, flat.y1, flat.z0, flat.z1
	local hx, hy, hz = half.x, half.y, half.z
	local px, py, pz = prefer.x, prefer.y, prefer.z
	local function Try(i, j, k)
		local distance = (i * i + j * j + k * k) * step * step
		if distance >= bestDistance then return end
		local cx, cy, cz = px + i * step, py + j * step, pz + k * step
		if acceptAt and not acceptAt(cx, cy, cz) then return end
		for n = 1, count do
			if max(x0[n] - (cx + hx), (cx - hx) - x1[n]) < limit and max(y0[n] - (cy + hy), (cy - hy) - y1[n]) < limit
				and max(z0[n] - (cz + hz), (cz - hz) - z1[n]) < limit then return end
		end
		if accept and not accept(NewBox(cx - hx, cy - hy, cz - hz, cx + hx, cy + hy, cz + hz)) then return end
		best, bestDistance = { x = cx, y = cy, z = cz }, distance
	end
	for c = first, last do
		if best and c * step > sqrt(bestDistance) then break end
		for i = max(-c, lows[1]), min(c, highs[1]) do
			local faceI = i == c or i == -c
			for j = max(-c, lows[2]), min(c, highs[2]) do
				if faceI or j == c or j == -c then
					for k = max(-c, lows[3]), min(c, highs[3]) do Try(i, j, k) end
				else
					if -c >= lows[3] and -c <= highs[3] then Try(i, j, -c) end
					if c >= lows[3] and c <= highs[3] then Try(i, j, c) end
				end
			end
		end
	end
	return best
end

--- A first-fit place for a box of `size` ({ x, y, z } extents): a deterministic search over a grid of candidate centres
--- (opts.step, default 2 inches) by increasing distance from opts.prefer ({ x, y, z }), inside opts.region (a box the part's
--- box must lie in), taking the first where the part's box grown by opts.gap meets no box of `obstacles`, opts.okAt(x, y, z) (a
--- quick test of the centre alone, tried first) and opts.ok(box)
--- (optional) agrees. When opts.envelope is given, places that keep the part inside it are preferred; only when there is
--- none is the envelope enlarged on every side, by one step and then doubling, until a place is found. Returns the centre { x, y, z }
--- and how far the envelope was enlarged (0 when the part lies inside it), or nil.
function Pack.Spot(size, obstacles, opts)
	local half = { x = size.x / 2, y = size.y / 2, z = size.z / 2 }
	local region, envelope, gap = opts.region, opts.envelope, opts.gap or 0
	-- only the obstacles near the region matter
	local flat = { n = 0, x0 = {}, x1 = {}, y0 = {}, y1 = {}, z0 = {}, z1 = {} }
	for _, box in ipairs(obstacles) do
		if box.max.x > region.min.x - size.x - gap and box.min.x < region.max.x + size.x + gap and box.max.y > region.min.y - size.y - gap
			and box.min.y < region.max.y + size.y + gap and box.max.z > region.min.z - size.z - gap and box.min.z < region.max.z + size.z + gap then
			local n = flat.n + 1
			flat.n = n
			flat.x0[n], flat.x1[n], flat.y0[n], flat.y1[n], flat.z0[n], flat.z1[n] = box.min.x, box.max.x, box.min.y, box.max.y, box.min.z, box.max.z
		end
	end
	if not envelope then
		local found = SearchIn(region, half, flat, opts)
		return found, found and 0 or nil
	end
	local step = opts.step or SPOT_STEP
	local most = 0
	for _, axis in ipairs({ "x", "y", "z" }) do
		most = max(most, envelope.min[axis] - region.min[axis], region.max[axis] - envelope.max[axis])
	end
	local grow = 0
	while true do
		local allowed = Grown(envelope, grow)
		for _, axis in ipairs({ "x", "y", "z" }) do
			allowed.min[axis], allowed.max[axis] = max(allowed.min[axis], region.min[axis]), min(allowed.max[axis], region.max[axis])
		end
		local found = SearchIn(allowed, half, flat, opts)
		if found then return found, grow end
		if grow >= most then return nil end
		grow = grow == 0 and step or min(grow * 2, ceil(most / step) * step)
	end
end

---------------------------------------------------------------------------------------------------------------------
-- Needs, cost, drive sizes
---------------------------------------------------------------------------------------------------------------------

--- The armour a design asks for, in mm along each direction: { hull, turret }, each { front, rear, side, top, belly }.
--- Front = the kinetic requirement, side and top the choice's side and roof; rear and belly are the choice's when it states
--- them, else the sheet's shares (the belly is the whole roof figure at level 2); the turret's side is at least the sheet's
--- share of the front. The front holds in line of sight across the sheet's arcs, and the hull's side and rear across its
--- side arc each side of the beam and of astern, so a corner plate is as good as the wall it turns from.
function Pack.Needs(choice, sheet)
	local need, rule = choice.need, (sheet or Pack.SHEETS.tank).needs
	local belly = need.belly or (choice.level >= 2 and need.roof or rule.belly * need.roof)
	local rear = need.rear or rule.rear * need.side
	return {
		hull = { front = need.ke, rear = rear, side = need.side, top = need.roof, belly = belly, arc = rule.hullArc, sideArc = rule.sideArc, rearArc = rule.sideArc },
		turret = { front = need.ke, rear = rear, side = max(need.side, rule.turretSide * need.ke), top = need.roof, belly = belly, arc = rule.turretArc },
	}
end

-- The side wall's thickness in mm under a need: Form.Need for a face square to x, which a frontal arc (need.arc) can raise
-- above need.side (the front times the sine of the arc).
local function SideMm(need) return TW.Form.Need({ x = 1, y = 0, z = 0 }, need) * MM_PER_INCH end

--- The cost in cubic inches of plate of a box's six faces under a need, the box mirrored about x = 0 as Form.Wrap's default
--- does (each face's area times the thickness Form.Need gives its normal).
function Pack.BoxCost(box, need)
	local width = 2 * max(abs(box.min.x), abs(box.max.x))
	local height, length = box.max.y - box.min.y, box.max.z - box.min.z
	return (width * height * (need.front + need.rear) + 2 * height * length * SideMm(need) + width * length * (need.top + need.belly)) / MM_PER_INCH
end
local BoxCost = Pack.BoxCost

--- The most a turret drive of this size carries, in kg: (MassLimit.Min * (1 - p) + MassLimit.Max * p) ^ 2 with
--- p = (size - Size.Min) / (Size.Max - Size.Min). drive is a catalogue turret.drives entry.
function Pack.DriveLoad(drive, size)
	local p = (size - drive.Size.Min) / (drive.Size.Max - drive.Size.Min)
	return (drive.MassLimit.Min * (1 - p) + drive.MassLimit.Max * p) ^ 2
end

--- The mass in kg of a turret drive of this size: max(Mass * size / Size.Base, 5) ^ 1.5, one decimal (entities/acf_turret/init.lua
--- GetMass). drive is a catalogue turret.drives entry.
function Pack.DriveMass(drive, size)
	return floor(max(drive.Mass * size / drive.Size.Base, 5) ^ 1.5 * 10 + 0.5) / 10
end

--- The smallest whole size of a drive that is at least `atLeast` and carries `mass`; nil when none does.
function Pack.DriveSize(drive, atLeast, mass)
	local size = max(drive.Size.Min, ceil(atLeast - 1e-9))
	while size <= drive.Size.Max do
		if Pack.DriveLoad(drive, size) >= mass then return size end
		size = size + 1
	end
	return nil
end

local function Clamp(value, low, high) return max(low, min(high, value)) end

local function RingTeeth(drive, size)
	local share = (size - drive.Size.Min) / (drive.Size.Max - drive.Size.Min)
	return floor(drive.Teeth.Min * (1 - share) + drive.Teeth.Max * share + 0.5)
end

--- How fast a horizontal drive of `size` turns `mass` kg whose centre is `offset` inches off its axis, on level ground, in
--- degrees a second; 0 when it cannot. ACF-3's arithmetic (acf/entities/turrets/turrets.lua, Drive.CalcSpeed): the gearing
--- sets the speed, and the motor either has the power for it or the turret does not move at all. drive is a catalogue
--- turret.drives entry, motor a turret.motors entry.
function Pack.SlewRate(drive, motor, size, mass, offset, motorSize, motorTeeth)
	local teeth, rated = RingTeeth(drive, size), Pack.DriveLoad(drive, size)
	local over = mass > rated and max(0, 1 - (mass - rated) / rated / 2) or 1
	local share = (motorSize - motor.ScaleLimit.Min) / (motor.ScaleLimit.Max - motor.ScaleLimit.Min)
	local torque = floor(motor.Torque.Min * (1 - share) + motor.Torque.Max * share + 0.5)
	local ratio = motorTeeth / teeth
	local rpm = ratio * motor.Speed / 6
	local power = torque / ratio * rpm / (9550 * motor.Efficiency)
	local diameter, weight, d = size * 25.4, mass * 9.81 / 1000, offset * 0.0254
	local friction = 0.004 * 4.4 * (weight * d * 1000 / diameter + weight * Clamp(1 - d * 2, 0, 1) / 4.4) * (diameter / 2000)
	local need = friction * rpm / (9.55 * motor.Efficiency * over)
	if max(1, need) / max(power, 1) > 1 then return 0 end
	local speed = rpm * min(1, power / need) * 6
	local accel = math.pi * speed / (30 * motor.Accel)
	local moment = 0.01 * mass * d * d * ratio * ratio * accel
	if max(1, (moment + friction) * accel / (9.55 * motor.Efficiency)) / max(1, accel) > 5 then return 0 end
	return speed
end

--- The smallest motor that turns `mass` kg on a ring of this size at `rate`, the mass centred anywhere over the ring: size (ACF's CompSize, one decimal) and teeth (the fewest that give the rate); nil when no motor does.
function Pack.RingMotor(drive, motor, size, mass, rate)
	local teeth = Clamp(math.ceil(rate * RingTeeth(drive, size) / motor.Speed), motor.Teeth.Min, motor.Teeth.Max)
	for tenths = math.ceil(motor.ScaleLimit.Min * 10), floor(motor.ScaleLimit.Max * 10) do
		if Pack.SlewRate(drive, motor, size, mass, size / 2, tenths / 10, teeth) >= rate then return tenths / 10, teeth end
	end
	return nil
end

local function Spec(name, kind, mount, lo, size, mass, acf)
	return { name = name, kind = kind, mount = mount, lo = lo, size = size, mass = mass, acf = acf }
end

-- The motor for a drive, a catalogue turret.motors entry (kind: its id, electric when nil) scaled by its size (mass: ACF's
-- max(Mass * size ^ 2, 5), one decimal, entities/acf_turret_motor/init.lua GetMass).
local function MotorSpec(name, size, teeth, drives, kind)
	local entry = Find(Toolkit().turret.motors, kind or "Electric")
	local lo, extent = {}, {}
	for axis = 1, 3 do lo[axis], extent[axis] = entry.lo_in[axis] * size, entry.size_in[axis] * size end
	local mass = floor(max(entry.Mass * size ^ 2, 5) * 10 + 0.5) / 10
	local spec = Spec(name, "motor", "turret", lo, extent, mass, { size = size, teeth = teeth, drives = drives, type = kind })
	return spec
end
--- A turret motor part spec of a size: Pack.MotorSpec(name, size, teeth, drives) (mass ACF's max(Mass * size ^ 2, 5), one decimal).
Pack.MotorSpec = MotorSpec

---------------------------------------------------------------------------------------------------------------------
-- The parts that depend only on the choice and the engine
---------------------------------------------------------------------------------------------------------------------

local ROLE_NAMES = { Driver = "driver", Gunner = "gunner", Commander = "commander", Loader = "loader" }

-- Crew models for a role: those the sheet accepts that no other beats on all three sizes (equal sizes keep the first).
local function CrewModels(role, sheet, mount)
	local pool = {}
	for _, model in ipairs(Toolkit().crew_models) do
		if (model.ergo[role] or 0) >= sheet.ergo[role] then pool[#pool + 1] = model end
	end
	local out = {}
	for index, model in ipairs(pool) do
		local beaten = false
		for other, rival in ipairs(pool) do
			if other ~= index and rival.size_in[1] <= model.size_in[1] and rival.size_in[2] <= model.size_in[2] and rival.size_in[3] <= model.size_in[3]
				and (rival.size_in[1] < model.size_in[1] or rival.size_in[2] < model.size_in[2] or rival.size_in[3] < model.size_in[3] or other < index) then
				beaten = true
				break
			end
		end
		if not beaten then
			local spec = Spec(ROLE_NAMES[role], "crew", mount, model.lo_in, model.size_in, sheet.crewMass, { role = role, model = model.id })
			spec.scan, spec.ergo, spec.role, spec.modelId = model.scan, model.ergo[role], role, model.id
			out[#out + 1] = spec
		end
	end
	return out
end

-- The crew model among those whose posture id starts with `posture` with the least measure(size_in), the earlier on a tie.
local function Smallest(posture, measure)
	local best, least = nil, huge
	for _, model in ipairs(Toolkit().crew_models) do
		if model.id:sub(1, #posture) == posture and measure(model.size_in) < least then best, least = model, measure(model.size_in) end
	end
	return best, least
end

--- Everything about a design that depends only on the choice and the engine, once: Pack.Parts(choice, pick, sheet, opts) ->
--- kit | nil, reason. pick is an engine pick from Designer.Engine (pick.entry the catalogue entry, pick.count 1). kit has the
--- rigid part specs ({ name, kind, mount, lo, size, mass, acf } in local axes before placement): gun, autoloader (when the gun
--- loads automatically), a passenger's seated box and the aisle's width (when the choice asks dismounts), crew candidates by role (kit.crew[role] = specs, the models no other beats on all sizes), engine,
--- gearbox, screen (a hull gunner's), the gyro (unless opts.gyro == false), and the sizes the elastic parts are made from
--- (kit.round, kit.fuel, kit.ammo). Ring, trunnion and their motors depend on the turret and are made by Pack.Turret.
function Pack.Parts(choice, pick, sheet, opts)
	sheet = sheet or Pack.SHEETS.tank
	opts = opts or {}
	if type(choice) ~= "table" or type(pick) ~= "table" or not pick.entry or pick.count ~= 1 then return nil, "no choice or not one engine" end
	local catalogue = Toolkit()
	local gunEntry = Find(catalogue.guns, choice.gun.id)
	if not gunEntry then return nil, "the gun is not in the catalogue" end
	local belted = TW.Designer.Belted(gunEntry)
	if not belted and not gunEntry.breech then return nil, "the gun has no breech in the catalogue" end
	local designerSchool = TW.Designer.SCHOOLS[choice.school]
	local round = Pack.Round(gunEntry, choice.gun.caliber)
	local gunBox = Pack.GunBox(gunEntry, choice.gun.caliber)
	local kit = { choice = choice, pick = pick, sheet = sheet, entry = pick.entry, gunEntry = gunEntry, round = round, gunBox = gunBox,
		needs = Pack.Needs(choice, sheet), manned = not choice.unmanned, auto = choice.loading == "auto", belted = belted,
		engineAt = choice.engineAt or designerSchool.engine, passengers = choice.dismounts or 0 }
	-- the gun angles the choice asks for, the sheet's for one that asks none; the least depression is always the sheet's
	local asked = choice.arc or sheet.arc
	kit.arc = { up = asked.up, down = asked.down, least = min(sheet.arc.least, asked.down) }
	kit.gunSpec = Spec("gun", "gun", "gun", gunBox.lo, gunBox.size, choice.gun.mass, { id = choice.gun.id, caliber = choice.gun.caliber })
	if gunBox.breech then
		local x, y, z = Facing("front", gunBox.breech[1], gunBox.breech[2], gunBox.breech[3]) -- the breech point in the pack frame, gun origin at 0
		kit.breech = { x = x, y = y, z = z }
	else
		-- a gun with no breech point in the catalogue: the ring's "breech" place and the pivot shares go by its rear face
		kit.breech = { x = 0, y = 0, z = BoxAt(gunBox.lo, gunBox.size, "front", ZERO).min.z }
	end
	if kit.auto then
		local loader, why = Pack.Autoloader(round)
		if not loader then return nil, why end
		kit.loader = loader
		kit.autoSpec = Spec("autoloader", "autoloader", "turret", loader.lo, loader.size, loader.mass, { caliber = loader.caliber, length = loader.length })
	end
	kit.crew = {}
	kit.roles = { turret = {}, hull = { "Driver" } }
	kit.crew.Driver = CrewModels("Driver", sheet, "hull")
	if kit.manned then
		kit.roles.turret = { "Gunner", "Commander" }
		kit.crew.Gunner, kit.crew.Commander = CrewModels("Gunner", sheet, "turret"), CrewModels("Commander", sheet, "turret")
	else
		kit.roles.hull = { "Driver", "Gunner", "Commander" }
		kit.crew.Gunner, kit.crew.Commander = CrewModels("Gunner", sheet, "hull"), CrewModels("Commander", sheet, "hull")
		kit.screenSpec = Spec("screen", "screen", "hull", sheet.screen.lo, sheet.screen.size, 0, { crew = "Gunner" })
	end
	if choice.loading == "loader" then
		kit.roles.turret[#kit.roles.turret + 1] = "Loader"
		kit.crew.Loader = CrewModels("Loader", sheet, "turret")
	end
	for _, role in ipairs({ "Driver", "Gunner", "Commander", "Loader" }) do
		if kit.crew[role] and #kit.crew[role] == 0 then return nil, "no crew model for " .. role end
	end
	if kit.passengers > 0 then
		local seat = Smallest(sheet.passenger.seat, function(size) return size[1] * size[2] end)
		local walker, aisle = Smallest(sheet.passenger.walk, function(size) return max(size[1], size[2]) end)
		if not (seat and walker) then return nil, "no crew model for a passenger" end
		kit.passengerSpec = Spec("passenger", "passenger", "hull", seat.lo_in, seat.size_in, sheet.crewMass, { model = seat.id })
		kit.aisle = aisle
	end
	-- engine and gearbox
	kit.engineSpec = Spec("engine", "engine", "hull", pick.entry.lo_in, pick.entry.size_in, pick.entry.mass, { id = pick.entry.id })
	kit.enginePort = Pack.EnginePort(pick.entry)
	local gearbox = Pack.Gearbox(pick.entry)
	kit.gearbox = gearbox
	kit.gearboxSpec = Spec("gearbox", "gearbox", "hull", gearbox.lo, gearbox.size, gearbox.mass, { id = GEARBOX_ID, scale = gearbox.scale })
	-- fuel and ammunition
	local litres = TW.Designer.Fuel(pick)
	local fuelType = pick.entry.fuel and pick.entry.fuel[1] or "Diesel"
	local density = 0.832
	for _, fuel in ipairs(catalogue.fuel) do if fuel.id == fuelType then density = fuel.density end end
	kit.fuel = { litres = litres, type = fuelType, density = density }
	local ammo = choice.ammo
	local readyRounds = (kit.auto or ammo.plan == "bustle" or ammo.plan == "split") and ammo.ready or 0
	-- a crate's mass is its capacity in rounds: ACF scales RoundCounts to fill the crate (acf/core/round_functions.lua FitRoundCounts)
	kit.ammo = { count = ammo.count, plan = ammo.plan, ready = readyRounds, roundMass = Pack.CartKg(gunEntry, choice.gun.caliber, round.length),
		hull = ammo.plan == "split" and ammo.count - ammo.ready or (ammo.plan == "rear" and ammo.count or 0) }
	kit.manual = choice.loading == "loader"
	-- the dual gyro
	if opts.gyro ~= false then
		local entry = Find(catalogue.turret.gyros, "Dual")
		kit.gyroSpec = Spec("gyro", "gyro", "turret", entry.lo_in, entry.size_in, entry.Mass, { id = "Dual" })
	end
	return kit
end

---------------------------------------------------------------------------------------------------------------------
-- Lines, sizes of the crates a turret holds
---------------------------------------------------------------------------------------------------------------------

-- Whether the segment a-b passes through the interior of the box (slab test; a box shrunk by 1e-6 so grazing is not a hit).
local function SegmentHits(a, b, box)
	local t0, t1 = 0, 1
	for _, axis in ipairs({ "x", "y", "z" }) do
		local from, delta = a[axis], b[axis] - a[axis]
		local low, high = box.min[axis] + EPS, box.max[axis] - EPS
		if abs(delta) < 1e-12 then
			if from <= low or from >= high then return false end
		else
			local ta, tb = (low - from) / delta, (high - from) / delta
			if ta > tb then ta, tb = tb, ta end
			t0, t1 = max(t0, ta), min(t1, tb)
			if t0 >= t1 then return false end
		end
	end
	return true
end
--- Whether the segment a to b ({ x, y, z } points) passes through the interior of a box: Pack.SegmentHits(a, b, box).
Pack.SegmentHits = SegmentHits

local function Normalize(value, high, low)
	if value <= low then return 1 end
	if value >= high then return 0 end
	return (high - value) / (high - low)
end

-- The ready crate's options for a manual loader: facings front (rounds along z) and right (rounds across x, one or two
-- along), every height from 1 up, across = ceil(n / (along * high)), within ACF's limits; options another is no larger than
-- on all three pack extents are dropped.
local function CrateOptions(kit, count)
	local round = kit.round
	local options = {}
	for _, facing in ipairs({ "front", "right" }) do
		for along = 1, facing == "front" and 1 or 2 do
			local high = 1
			while high * round.diameter <= Toolkit().globals.AmmoMaxWidth + EPS do
				local across = ceil(count / (along * high))
				local size, rounds = Pack.BoxCrate(round, along, across, high)
				if Pack.CrateLegal(size) then
					local x, z = size[2], size[1]
					if facing == "right" then x, z = size[1], size[2] end
					options[#options + 1] = { facing = facing, along = along, across = across, high = high, size = size, rounds = rounds, v = { x, size[3], z } }
				end
				high = high + 1
			end
		end
	end
	return options
end

-- The options no other option is smaller than (or equal to, the earlier winning) on every number of v.
local function Pareto(options)
	local out = {}
	for index, option in ipairs(options) do
		local beaten = false
		for other, rival in ipairs(options) do
			if other ~= index then
				local all, strict = true, false
				for i = 1, #option.v do
					if rival.v[i] > option.v[i] then all = false break end
					if rival.v[i] < option.v[i] then strict = true end
				end
				if all and (strict or other < index) then beaten = true break end
			end
		end
		if not beaten then out[#out + 1] = option end
	end
	return out
end

-- The cassette grids: stacks 1 or 2, every conveyor width and height whose capacity is at least the ready count and falls short
-- when either is one less, within the crate limits; the ones no other is no larger than on across and high are dropped.
local function CassetteOptions(kit)
	local round, count = kit.round, kit.ammo.ready
	local options = {}
	for stacks = 1, 2 do
		for width = 1, 99 do
			for height = 1, 99 do
				local size, rounds = Pack.CassetteCrate(round, stacks, width, height)
				if not Pack.CrateLegal(size) then break end
				local _, lessWidth = Pack.CassetteCrate(round, stacks, width - 1, height)
				local _, lessHeight = Pack.CassetteCrate(round, stacks, width, height - 1)
				if rounds >= count and (width == 1 or lessWidth < count) and (height == 1 or lessHeight < count) then
					options[#options + 1] = { stacks = stacks, width = width, height = height, size = size, rounds = rounds, v = { size[2], size[3] } }
				end
			end
		end
	end
	return Pareto(options)
end

-- The carousel arrangement of an autoloader: the gun carries only ACF's smallest cassette (the ramming path's tray, stage 1) and
-- the rest of the ready rounds lie in a crate on the basket floor that turns with the ring and never elevates. It is a later
-- stage, which ACF restocks the tray from: an autoloader links only crates that share its parent. Returns the tray's cassette
-- option and the carousel's crate options, or nil when the smallest cassette already holds the ready rounds.
local function Carousel(kit)
	local size, rounds = Pack.CassetteCrate(kit.round, 1, 1, 1)
	local rest = kit.ammo.ready - rounds
	if rest <= 0 or not Pack.CrateLegal(size) then return nil end
	-- a centred crate reaches the turret only through its plan diagonal (the basket's radius) and its height
	local options = CrateOptions(kit, rest)
	for _, option in ipairs(options) do option.v = { option.v[1] ^ 2 + option.v[3] ^ 2, option.v[2] } end
	return { stacks = 1, width = 1, height = 1, size = size, rounds = rounds, loaded = rounds }, Pareto(options)
end

---------------------------------------------------------------------------------------------------------------------
-- The turret: the gun group
---------------------------------------------------------------------------------------------------------------------
-- The turret is built in its own frame: x across, z along the bore with the gun's origin at z = 0, y as the hull's (the hull's
-- floor at 0). The gun group (gun, breech room or autoloader and cassette) is built with the bore at y = 0 and lifted once the
-- bore height is known.

local function Rel(spec, facing)
	spec.rel = spec.rel or {}
	local rel = spec.rel[facing]
	if not rel then
		rel = BoxAt(spec.lo, spec.size, facing, ZERO)
		spec.rel[facing] = rel
	end
	return rel
end

local function Mapped(list, fn)
	local out = {}
	for index, item in ipairs(list) do out[index] = fn(item) end
	return out
end

-- A copy of a placed part moved by (dx, dy, dz), its sweeps moved with it.
local function ShiftPart(part, dx, dy, dz)
	local copy = {}
	for key, value in pairs(part) do copy[key] = value end
	copy.origin = { x = part.origin.x + dx, y = part.origin.y + dy, z = part.origin.z + dz }
	copy.box = Shifted(part.box, dx, dy, dz)
	if part.sweep then copy.sweep = Mapped(part.sweep, function(box) return Shifted(box, dx, dy, dz) end) end
	if part.cover then copy.cover = Mapped(part.cover, function(box) return Shifted(box, dx, dy, dz) end) end
	return copy
end

local function ShiftVoid(void, dx, dy, dz)
	return { name = void.name, of = void.of, mount = void.mount, box = Shifted(void.box, dx, dy, dz), sweep = Mapped(void.sweep, function(box) return Shifted(box, dx, dy, dz) end) }
end

-- The gun group for a pivot (a share of the breech's distance behind the gun's origin) and a cassette option: parts, voids and
-- the swept boxes the armour must cover, with their extents. Cached on the kit.
local function GunGroup(kit, pivotShare, option, place)
	kit.groupCache = kit.groupCache or {}
	local key = pivotShare .. (option and (":" .. option.stacks .. "x" .. option.width .. "x" .. option.height .. place) or "")
	if kit.groupCache[key] then return kit.groupCache[key] end
	local sheet, round, breech = kit.sheet, kit.round, kit.breech
	local gap = sheet.gap
	local pivot = { y = 0, z = pivotShare * breech.z }
	local gun = Placed(kit.gunSpec, "front", ZERO)
	gun.sweep = Pack.Sweep(gun.box, pivot, kit.arc.down, kit.arc.up, sheet.sweep)
	-- the part of the gun the armour covers: from its rear end to breechIn ahead of its origin
	local cover = NewBox(gun.box.min.x, gun.box.min.y, gun.box.min.z, gun.box.max.x, gun.box.max.y, min(gun.box.max.z, sheet.breechIn))
	gun.cover = Pack.Sweep(cover, pivot, kit.arc.down, kit.arc.up, sheet.sweep)
	local armour, parts, voids = {}, { gun }, {}
	for _, box in ipairs(gun.cover) do armour[#armour + 1] = box end
	local mass, held = gun.mass, 0 -- what the trunnion carries, and what stays on the ring with the gun group
	if kit.auto then
		-- The autoloader and its cassette stay on the turret (ACF asks only that the two share a parent), so neither elevates with the
		-- gun. ACF then loads only while the breech is within AutoloaderMaxAngleDiff of the loader's line (entities/acf_autoloader/
		-- init.lua GetReloadEffAuto): the gun has to come near level to reload, as with a real autoloader's loading angle.
		-- The autoloader sits on the bore: its front face at least loaderGap behind the breech point, and behind all the gun's rear
		-- sweeps through.
		local rel = Rel(kit.autoSpec, "front")
		local front = breech.z - sheet.loaderGap
		for _, box in ipairs(gun.sweep) do front = min(front, box.min.z - gap) end
		local loader = Placed(kit.autoSpec, "front", { x = 0, y = 0, z = front - rel.max.z })
		parts[#parts + 1] = loader
		local size = option.size
		local cassetteSpec = Spec("cassette", "ammo", "turret", { -size[1] / 2, -size[2] / 2, -size[3] / 2 }, size, option.rounds * kit.ammo.roundMass,
			{ shape = "Cassette", x = option.stacks, y = option.width, z = option.height, rounds = option.loaded or kit.ammo.ready, roundLength = round.length, stage = 1 })
		local lb = loader.box
		local cx, cy, cz = 0, 0, (lb.min.z + lb.max.z) / 2
		if place == "above" then cy = lb.max.y + gap + size[3] / 2
		elseif place == "below" then cy = lb.min.y - gap - size[3] / 2
		elseif place == "beside" then cx = lb.min.x - gap - size[2] / 2
		elseif place == "behind" then cz = lb.min.z - gap - size[1] / 2 end
		local cassette = PlacedCentre(cassetteSpec, "front", cx, cy, cz)
		parts[#parts + 1] = cassette
		armour[#armour + 1], armour[#armour + 2] = loader.box, cassette.box
		held = loader.mass + cassette.mass
	elseif kit.manual then
		local d = round.diameter
		local room = NewBox(-d / 2, breech.y - d / 2, breech.z - (round.length / 2 + gap), d / 2, breech.y + d / 2, breech.z)
		local void = { name = "breechRoom", of = "gun", mount = "gun", box = room, sweep = Pack.Sweep(room, pivot, kit.arc.down, kit.arc.up, sheet.sweep) }
		voids[1] = void
		for _, box in ipairs(void.sweep) do armour[#armour + 1] = box end
	end
	local group = { key = key, pivotShare = pivotShare, pivot = pivot, option = option, place = place, parts = parts, voids = voids, armour = armour, mass = mass, held = held,
		hw = 0, zmin = huge, zmax = -huge, ymin = huge, ymax = -huge }
	for _, box in ipairs(armour) do
		group.hw = max(group.hw, abs(box.min.x), abs(box.max.x))
		group.zmin, group.zmax = min(group.zmin, box.min.z), max(group.zmax, box.max.z)
		group.ymin, group.ymax = min(group.ymin, box.min.y), max(group.ymax, box.max.y)
	end
	kit.groupCache[key] = group
	return group
end

-- Every gun group for a kit (each pivot, and for an autoloader each cassette grid at each place), the ones another is no larger
-- than on width, rear and front extent, depth below the bore and height above it dropped. Cached on the kit.
local function GunGroups(kit)
	if kit.groups then return kit.groups end
	local list = {}
	local tray, carousels
	if kit.auto then tray, carousels = Carousel(kit) end
	for _, share in ipairs(kit.sheet.pivots) do
		if kit.auto then
			local options = CassetteOptions(kit)
			if tray then options[#options + 1] = tray end
			for _, option in ipairs(options) do
				for _, place in ipairs(kit.sheet.cassettes) do
					local group = GunGroup(kit, share, option, place)
					group.carousels = option == tray and carousels or nil
					group.v = { group.hw, -group.zmin, group.zmax, -group.ymin, group.ymax }
					list[#list + 1] = group
				end
			end
		else
			local group = GunGroup(kit, share, nil, nil)
			group.v = { group.hw, -group.zmin, group.zmax, -group.ymin, group.ymax }
			list[#list + 1] = group
		end
	end
	-- a group is dropped only for one with the same pivot: a pivot changes the depression the hull allows
	local out = {}
	for index, group in ipairs(list) do
		local beaten = false
		for other, rival in ipairs(list) do
			if other ~= index and rival.pivotShare == group.pivotShare and rival.carousels == group.carousels then
				local all, strict = true, false
				for i = 1, #group.v do
					if rival.v[i] > group.v[i] then all = false break end
					if rival.v[i] < group.v[i] then strict = true end
				end
				if all and (strict or other < index) then beaten = true break end
			end
		end
		if not beaten then out[#out + 1] = group end
	end
	kit.groups = out
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- The turret: crew, bore height, crate, the numbers of a variant
---------------------------------------------------------------------------------------------------------------------

-- Every way to seat the turret's crew: each pattern for the crew count with each choice of model per role.
local function CrewOptions(kit)
	if kit.crewOptions then return kit.crewOptions end
	local roles = kit.roles.turret
	local list = {}
	local patterns = kit.sheet.turretCrew[#roles]
	if #roles > 0 and patterns then
		for patternIndex, pattern in ipairs(patterns) do
			local function Choose(index, models)
				if index > #roles then
					local copy = {}
					for role, spec in pairs(models) do copy[role] = spec end
					list[#list + 1] = { pattern = pattern, patternIndex = patternIndex, models = copy }
					return
				end
				for _, spec in ipairs(kit.crew[roles[index]]) do
					models[roles[index]] = spec
					Choose(index + 1, models)
				end
				models[roles[index]] = nil
			end
			Choose(1, {})
		end
	end
	kit.crewOptions = list
	return list
end

-- With no manual loader nothing about a crew option but its size matters, so the options another is no larger than are dropped:
-- the widest column, the longest column, the height above the deck, the depth below it, and (larger is better: more of the gun group
-- may dip between the columns) the length the columns have in common.
local function CrewSizes(ctx, option)
	local width, length, common, top, low = 0, 0, huge, 0, huge
	for side = 1, 2 do
		local roles = option.pattern[side]
		if #roles > 0 then
			local columnWidth, columnLength = 0, 0
			for index, role in ipairs(roles) do
				local spec = option.models[role]
				local rel = Rel(spec, "right")
				columnWidth = max(columnWidth, rel.max.x - rel.min.x)
				columnLength = columnLength + (rel.max.z - rel.min.z) + (index > 1 and ctx.sheet.gap or 0)
				local floorY = max(ctx.deck + ctx.sheet.gap - spec.scan[3], -spec.lo[3])
				top, low = max(top, floorY + rel.max.y), min(low, floorY + rel.min.y)
			end
			width, length, common = max(width, columnWidth), max(length, columnLength), min(common, columnLength)
		end
	end
	return { width, length, top, -low, -common }
end

-- The crew seated at a ring centre: columns left and right of the gun group, members front to back a gap apart, each column
-- centred on ringZ along z, each crewman as low as he may hang (his scan point a gap above the deck, his floor not below the
-- hull's). Returns the placed crew and the z range of each column that has crew.
local function SeatCrew(ctx, group, option, ringZ, floor)
	local gap = ctx.sheet.gap
	local crew, ranges = {}, {}
	for side = 1, 2 do
		local roles = option.pattern[side]
		if #roles > 0 then
			local width, total = 0, 0
			for index, role in ipairs(roles) do
				local rel = Rel(option.models[role], "right")
				width = max(width, rel.max.x - rel.min.x)
				total = total + (rel.max.z - rel.min.z) + (index > 1 and gap or 0)
			end
			local centre = (side == 1 and -1 or 1) * (group.hw + gap + width / 2)
			local top = ringZ + total / 2
			for _, role in ipairs(roles) do
				local spec = option.models[role]
				local rel = Rel(spec, "right")
				local length = rel.max.z - rel.min.z
				local floorY = max(ctx.deck + gap - spec.scan[3], floor - spec.lo[3])
				crew[#crew + 1] = Placed(spec, "right", { x = centre - (rel.min.x + rel.max.x) / 2, y = floorY, z = top - length / 2 - (rel.min.z + rel.max.z) / 2 })
				top = top - length - gap
			end
			ranges[side] = { lo = ringZ + total / 2 - total, hi = ringZ + total / 2 }
		end
	end
	return crew, ranges
end

-- The common z range of the crew columns (the well between them), or nil.
local function WellRange(ranges)
	local lo, hi
	for side = 1, 2 do
		local range = ranges[side]
		if range then
			lo, hi = lo and max(lo, range.lo) or range.lo, hi and min(hi, range.hi) or range.hi
		end
	end
	return lo, hi
end

-- The least bore height above the deck at which every swept box of the group either stays at or above the deck or, when the
-- turret is manned, has its z range inside the well and stays a gap above the basket's floor; never below riseMin.
local function BoreRise(ctx, group, wellLo, wellHi, riseMin, floor)
	local rise = riseMin or 0
	local gap, deck = ctx.sheet.gap, ctx.deck
	for _, box in ipairs(group.armour) do
		local need = -box.min.y
		if wellLo and box.min.z >= wellLo - EPS and box.max.z <= wellHi + EPS then need = floor + gap - deck - box.min.y end
		rise = max(rise, need)
	end
	return rise
end

-- The ready crate of a manual loader, centred on x = 0 with its floor on the deck and its front face a gap behind the
-- rearmost of the breech room's and the gun group's swept boxes and the crew's boxes.
local function SeatCrate(ctx, group, crateOption, crew)
	local kit, gap = ctx.kit, ctx.sheet.gap
	local rear = group.zmin
	for _, part in ipairs(crew) do rear = min(rear, part.box.min.z) end
	local size = crateOption.size
	local spec = Spec("ready", "ammo", "turret", { -size[1] / 2, -size[2] / 2, -size[3] / 2 }, size,
		crateOption.along * crateOption.across * crateOption.high * kit.ammo.roundMass,
		{ shape = "Box", x = crateOption.along, y = crateOption.across, z = crateOption.high, rounds = kit.ammo.ready, roundLength = kit.round.length, stage = 1 })
	local rel = Rel(spec, crateOption.facing)
	return PlacedMin(spec, crateOption.facing, -(rel.max.x - rel.min.x) / 2, ctx.deck, rear - gap - (rel.max.z - rel.min.z))
end

-- The carousel: a crate lying on the hull's floor, centred on the ring's axis.
local function SeatCarousel(ctx, option, rounds, ringZ)
	local size = option.size
	local spec = Spec("carousel", "ammo", "turret", { -size[1] / 2, -size[2] / 2, -size[3] / 2 }, size,
		option.along * option.across * option.high * ctx.kit.ammo.roundMass,
		{ shape = "Box", x = option.along, y = option.across, z = option.high, rounds = rounds, roundLength = ctx.kit.round.length, stage = 2 })
	local rel = Rel(spec, option.facing)
	return PlacedMin(spec, option.facing, -(rel.max.x - rel.min.x) / 2, 0, ringZ - (rel.max.z - rel.min.z) / 2)
end

-- The manual loader's checks of a crew and crate: every crewman's line from his scan point to the breech crosses no other crew or
-- the crate, and the loader's scan point is within reach of breech and crate. Returns nil, or why not.
local function LoaderChecks(ctx, crew, crate, breech)
	for _, part in ipairs(crew) do
		local scan = WorldPoint(part, part.scan)
		for _, other in ipairs(crew) do
			if other ~= part and SegmentHits(scan, breech, other.box) then return "a line to the breech is blocked" end
		end
		if crate and SegmentHits(scan, breech, crate.box) then return "a line to the breech is blocked" end
		if part.role == "Loader" and crate then
			if Distance(scan, breech) + Distance(scan, Centre(crate.box)) > ctx.sheet.reach + EPS then return "the loader is out of reach of breech and crate" end
		end
	end
	return nil
end

-- The shape of one turret variant: everything but the small parts and the drives. A variant is { group, crew (an option or nil),
-- crate (an option) or crates (options: the cheapest feasible is taken), carousel (a crate option, for a group with a tray),
-- ring }; riseMin raises the bore (the depression repair).
-- Returns the shape, or nil and why the variant is not feasible.
local function TurretShape(ctx, variant, riseMin)
	local kit, sheet, gap = ctx.kit, ctx.sheet, ctx.sheet.gap
	local group, ringKind = variant.group, variant.ring
	local ringZ = ringKind == "breech" and kit.breech.z or (group.zmin + group.zmax) / 2
	local crew, ranges = {}, {}
	-- a carousel's top is the basket floor the crew and the gun's swept boxes stay above
	local carousel = variant.carousel and SeatCarousel(ctx, variant.carousel, variant.carouselRounds, ringZ)
	local floor = carousel and carousel.box.max.y or 0
	if floor > ctx.H - gap + EPS then return nil, "the carousel is deeper than the hull" end
	if variant.crew then crew, ranges = SeatCrew(ctx, group, variant.crew, ringZ, floor) end
	local wellLo, wellHi = WellRange(ranges)
	local rise = BoreRise(ctx, group, wellLo, wellHi, riseMin, floor)
	local boreY, deck = ctx.deck + rise, ctx.deck
	local breech = { x = kit.breech.x, y = boreY + kit.breech.y, z = kit.breech.z }
	-- the covered extent above the deck, and the basket's numbers below it
	local x1, y0, y1, z0, z1 = 0, huge, -huge, huge, -huge
	local radius, floorY = 0, huge
	local function Take(box, lift)
		local bottom, top = box.min.y + lift, box.max.y + lift
		if top > deck + EPS then
			x1, y0, y1 = max(x1, abs(box.min.x), abs(box.max.x)), min(y0, max(bottom, deck)), max(y1, top)
			z0, z1 = min(z0, box.min.z), max(z1, box.max.z)
		end
		if bottom < deck - EPS then
			local dz = max(abs(box.min.z - ringZ), abs(box.max.z - ringZ))
			local dx = max(abs(box.min.x), abs(box.max.x))
			radius, floorY = max(radius, sqrt(dx * dx + dz * dz)), min(floorY, bottom)
		end
	end
	for _, box in ipairs(group.armour) do Take(box, boreY) end
	for _, part in ipairs(crew) do Take(part.box, 0) end
	if y1 < y0 then return nil, "nothing above the deck" end
	local crate = carousel
	if carousel then Take(carousel.box, 0) end
	if kit.manual then
		local why = LoaderChecks(ctx, crew, nil, breech)
		if why then return nil, why end
	end
	local options = variant.crates or (variant.crate and { variant.crate })
	if options then
		local rear = group.zmin
		for _, part in ipairs(crew) do rear = min(rear, part.box.min.z) end
		local ranked = {}
		for index, option in ipairs(options) do
			local width, length = option.size[2], option.size[1]
			if option.facing == "right" then width, length = option.size[1], option.size[2] end
			local half, top, back = max(x1, width / 2), max(y1, deck + option.size[3]), min(z0, rear - gap - length)
			ranked[#ranked + 1] = { option = option, index = index, cost = BoxCost(NewBox(-half, deck, back, half, top, z1), ctx.needs.turret) }
		end
		table.sort(ranked, function(a, b)
			if a.cost ~= b.cost then return a.cost < b.cost end
			return a.index < b.index
		end)
		local why
		for _, entry in ipairs(ranked) do
			local seated = SeatCrate(ctx, group, entry.option, crew)
			why = kit.manual and LoaderChecks(ctx, crew, seated, breech) or nil
			if not why then
				crate = seated
				break
			end
		end
		if not crate then return nil, why or "no crate" end
		Take(crate.box, 0)
	end
	local inner = NewBox(-x1, y0, z0, x1, y1, z1)
	return { variant = variant, ctx = ctx, ringZ = ringZ, rise = rise, boreY = boreY, crew = crew, ranges = ranges, crate = crate, breech = breech, inner = inner,
		cost = BoxCost(inner, ctx.needs.turret), radius = radius, floorY = floorY < huge and floorY or nil, basketDepth = floorY < huge and (ctx.H - floorY) or 0,
		pivotAhead = group.pivot.z - ringZ }
end
--- The shape of one turret variant (everything but the small parts and the drives): Pack.TurretShape(ctx, variant, riseMin) -> shape | nil, why.
Pack.TurretShape = TurretShape

---------------------------------------------------------------------------------------------------------------------
-- The turret: small parts, drives, the finished turret
---------------------------------------------------------------------------------------------------------------------

local CC_PER_CUBIC_INCH = 16.387 -- cubic centimetres in a cubic inch (litres per cubic inch times a thousand: sv_chassis.lua LITRES_PER_CUBIC_INCH)

--- The mass in kg of an armour volume of cubic inches of RHA (the catalogue's armor "RHA" density, g/cm3).
function Pack.ArmourKg(cubicInches)
	return cubicInches * CC_PER_CUBIC_INCH * Find(Toolkit().armor, "RHA").Density / 1000
end
local ArmourKg = Pack.ArmourKg

-- The volume in cubic inches of one slab (Slabs.ForBody): the closed solid of its outer face, its inner face and the sides
-- between them, as the sum of signed tetrahedra from its first point (exact for flat sides, as ACF's convex volume is).
local function SlabVolume(slab)
	local outer, inner = slab.outer, slab.inner
	local n = #outer
	local o = outer[1]
	local sum = 0
	local function Tri(a, b, c)
		local ax, ay, az = a.x - o.x, a.y - o.y, a.z - o.z
		local bx, by, bz = b.x - o.x, b.y - o.y, b.z - o.z
		local cx, cy, cz = c.x - o.x, c.y - o.y, c.z - o.z
		sum = sum + ax * (by * cz - bz * cy) + ay * (bz * cx - bx * cz) + az * (bx * cy - by * cx)
	end
	for i = 2, n - 1 do Tri(outer[1], outer[i], outer[i + 1]) Tri(inner[1], inner[i + 1], inner[i]) end
	for i = 1, n do
		local j = i % n + 1
		Tri(outer[j], outer[i], inner[i])
		Tri(outer[j], inner[i], inner[j])
	end
	local volume = abs(sum) / 6
	return volume == volume and volume or 0
end

--- The mass in kg of the armour TW.Slabs makes of a shell (Form.Shell's outer body): every slab Slabs.ForBody cuts from it,
--- by volume, in RHA (Pack.ArmourKg), as ACF weighs an armour mesh (acf/core/networking/model_data/volumetrics_sh.lua:
--- a convex's volume times its material's density). The shell is left as it is. name is the body's name ("hull", "turret").
function Pack.SlabKg(shell, name)
	local faces = {}
	for i, face in ipairs(shell.faces) do
		local copy = {}
		for key, value in pairs(face) do copy[key] = value end
		faces[i] = copy
	end
	local volume = 0
	for _, slab in ipairs(TW.Slabs.ForBody({ name = name, faces = faces })) do volume = volume + SlabVolume(slab) end
	return ArmourKg(volume)
end

--- Where the armour of a shell is: the centre of the slabs Pack.SlabKg weighs, each slab's volume at the middle of its corners.
--- A thick front plate pulls it forward of the middle of the volume the shell wraps. Returns { x, y, z } or nil (no slabs).
function Pack.ArmourCentroid(shell, name)
	local faces = {}
	for i, face in ipairs(shell.faces) do
		local copy = {}
		for key, value in pairs(face) do copy[key] = value end
		faces[i] = copy
	end
	local volume, x, y, z = 0, 0, 0, 0
	for _, slab in ipairs(TW.Slabs.ForBody({ name = name, faces = faces })) do
		local part, count, cx, cy, cz = SlabVolume(slab), 0, 0, 0, 0
		for _, side in ipairs({ slab.outer, slab.inner }) do
			for _, p in ipairs(side) do count, cx, cy, cz = count + 1, cx + p.x, cy + p.y, cz + p.z end
		end
		if count > 0 and part > 0 then volume, x, y, z = volume + part, x + part * cx / count, y + part * cy / count, z + part * cz / count end
	end
	if volume <= 0 then return nil end
	return { x = x / volume, y = y / volume, z = z / volume }
end

--- The mass in kg of the slabs that would armour a box (mirrored about x = 0, as Pack.BoxCost) under a need: the box grown
--- outward by each face's thickness, less the box (slabs meet at mitred edges, so their volumes fill that difference).
function Pack.BoxSlabKg(box, need)
	local width = 2 * max(abs(box.min.x), abs(box.max.x))
	local height, length = box.max.y - box.min.y, box.max.z - box.min.z
	local outer = (width + 2 * SideMm(need) / MM_PER_INCH) * (height + (need.top + need.belly) / MM_PER_INCH) * (length + (need.front + need.rear) / MM_PER_INCH)
	return ArmourKg(outer - width * height * length)
end

-- The part of a box at or above the deck. A box that ends flush at the deck keeps its top face, so the turret's armour is
-- drawn over it even where nothing stands higher.
local function Clipped(box, deck)
	if box.max.y < deck - EPS then return nil end
	if box.min.y >= deck then return box end
	return NewBox(box.min.x, deck, box.min.z, box.max.x, box.max.y, box.max.z)
end

-- The extents of a set of covered boxes: the inner box above the deck (x symmetric), and the basket's radius and floor: the
-- largest plan distance from the ring's axis of any corner of a box that reaches below the deck, and the lowest floor.
local function CoverExtents(boxes, deck, ringZ)
	local x1, y0, y1, z0, z1 = 0, huge, -huge, huge, -huge
	local radius, floorY = 0, huge
	local clipped = {}
	for _, box in ipairs(boxes) do
		local top = Clipped(box, deck)
		if top then
			clipped[#clipped + 1] = top
			x1, y0, y1 = max(x1, abs(box.min.x), abs(box.max.x)), min(y0, top.min.y), max(y1, top.max.y)
			z0, z1 = min(z0, box.min.z), max(z1, box.max.z)
		end
		if box.min.y < deck - EPS then
			local dz, dx = max(abs(box.min.z - ringZ), abs(box.max.z - ringZ)), max(abs(box.min.x), abs(box.max.x))
			radius, floorY = max(radius, sqrt(dx * dx + dz * dz)), min(floorY, box.min.y)
		end
	end
	return clipped, NewBox(-x1, y0, z0, x1, y1, z1), radius, floorY < huge and floorY or nil
end

-- The three small parts of a turret placed with Pack.Spot, last, once the ring has a size: the ring's motor under the deck at the
-- ring's centre, within ACF's reach of the ring; the gun's motor beside the pivot, the nearest place to a point `reach` across from
-- it that is within ACF's reach of the trunnion (trunnion size / 2 * 1.2 + 12 + motor size * 7.5, entities/acf_turret/init.lua); the gyro on the deck at the ring's centre. Each prefers a place inside the turret's
-- boxes. Returns the placed parts, or nil and why not.
local function SmallParts(shape, ringSize, trunnionSize, obstacles, cover, lines, load, motorId, reserve, rate)
	local ctx = shape.ctx
	local kit, sheet = ctx.kit, ctx.sheet
	local gap, deck, boreY, ringZ = sheet.gap, ctx.deck, shape.boreY, shape.ringZ
	local pivot = { x = 0, y = boreY, z = shape.variant.group.pivot.z }
	local envelope = Bounds(cover)
	local placed, boxes = {}, {}
	for _, box in ipairs(obstacles) do boxes[#boxes + 1] = box end
	local function Clear(box)
		for _, line in ipairs(lines) do
			if SegmentHits(line[1], line[2], box) then return false end
		end
		return true
	end
	local function Put(spec, prefer, region, accept)
		local rel = Rel(spec, "front")
		local size = { x = rel.max.x - rel.min.x, y = rel.max.y - rel.min.y, z = rel.max.z - rel.min.z }
		local mid = { x = (rel.min.x + rel.max.x) / 2, y = (rel.min.y + rel.max.y) / 2, z = (rel.min.z + rel.max.z) / 2 }
		local centre = Pack.Spot(size, boxes, { region = region, envelope = envelope, prefer = prefer(size), gap = gap, ok = function(box)
			-- between the hull's roof (H) and the deck lie the roof and floor plates, inside neither wrap: no face of the box may end there
			if (box.min.y > ctx.H + EPS and box.min.y < deck - EPS) or (box.max.y > ctx.H + EPS and box.max.y < deck - EPS) then return false end
			if not Clear(box) then return false end
			local at = Centre(box)
			return accept(at, { x = at.x - mid.x, y = at.y - mid.y, z = at.z - mid.z })
		end })
		if not centre then return nil end
		local part = PlacedCentre(spec, "front", centre.x, centre.y, centre.z)
		placed[#placed + 1] = part
		boxes[#boxes + 1] = part.box
		return part
	end
	local ringMotor = sheet.motor.ring
	local catalogue = Toolkit().turret
	local ringDrive, motor = Find(catalogue.drives, "Horizontal"), Find(catalogue.motors, motorId)
	local kind = motorId ~= "Electric" and motorId or nil
	local ringPos = { x = 0, y = (ctx.H + deck) / 2, z = ringZ }
	local lift = max(ringSize * 0.1, 4) * 1.5 + 12
	-- a carousel can push the ring's motor out from under the turret's boxes: it then stays in the basket, under the hull's armour
	local motorTop = shape.variant.carousel and ctx.H or ringPos.y + lift
	local size, teeth = Pack.RingMotor(ringDrive, motor, ringSize, load * reserve, rate)
	if size then -- the motor rides on the ring too
		local own = MotorSpec("ringMotor", size, teeth, "ring", motorId).mass
		size, teeth = Pack.RingMotor(ringDrive, motor, ringSize, load * reserve + own, rate)
	end
	if not size then return nil, "no motor turns a ring this size" end
	-- a hydraulic turret is the heavy one, its slabs as cut not yet known: one step of ACF's motor size in hand
	if kind then size = size + 0.1 end
	if not kind then size = max(size, Clamp(ringSize / ringMotor.per, ringMotor.low, ringMotor.high)) end
	local reach = ringSize / 2 * 1.2 + 12 + size * 7.5
	local part = Put(MotorSpec("ringMotor", size, teeth, "ring", kind), function(extent) return { x = 0, y = deck - extent.y / 2, z = ringZ } end,
		NewBox(-reach, max(gap, ringPos.y - lift), ringZ - reach, reach, motorTop, ringZ + reach),
		function(_, origin) return Distance(origin, ringPos) <= reach and abs(origin.y - ringPos.y) <= lift and sqrt(origin.x ^ 2 + (origin.z - ringZ) ^ 2) <= reach end)
	if not part then return nil, "no place for the ring's motor" end
	local gunMotor = sheet.motor.gun
	local gunSize = Clamp(trunnionSize / gunMotor.per, gunMotor.low, gunMotor.high)
	local gunReach = trunnionSize / 2 * 1.2 + 12 + gunSize * 7.5
	local gunSpec = MotorSpec("gunMotor", gunSize, gunMotor.teeth, "trunnion")
	local function Ball(origin) return Distance(origin, pivot) <= gunReach end
	local region = NewBox(-gunReach, max(gap, boreY - gunReach), pivot.z - gunReach, gunReach, boreY + gunReach, pivot.z + gunReach)
	local function Beside() return function() return { x = gunMotor.reach, y = boreY, z = pivot.z } end end
	part = Put(gunSpec, Beside(), region, function(_, origin) return Ball(origin) end)
	if not part then return nil, "no place for the gun's motor" end
	if kit.gyroSpec then
		local gyro = Put(kit.gyroSpec, function(extent) return { x = 0, y = deck + extent.y / 2, z = ringZ } end,
			NewBox(envelope.min.x - 40, deck, envelope.min.z - 40, envelope.max.x + 40, deck + 60, envelope.max.z + 40), function() return true end)
		if not gyro then return nil, "no place for the gyro" end
	end
	return placed
end

--- The finished turret of a variant shape (TurretShape): the gun group lifted to the bore, the small parts placed, the drives
--- sized (ring: the smallest whole size at least twice the basket's radius that carries the whole turret, including armourKg of
--- armour, the slabs of the box (Pack.BoxSlabKg) when not given, and the trunnion drive; trunnion: the smallest that carries the gun mount;
--- each drive's mass is Pack.DriveMass), the covering boxes clipped
--- to the deck, the inner box and the basket. In the turret's frame: z = 0 at the gun's origin, y as the hull's. Returns nil
--- and why when the turret cannot be finished.
function Pack.FinishTurret(shape, armourKg)
	local ctx = shape.ctx
	local kit, sheet = ctx.kit, ctx.sheet
	local variant, deck, boreY, ringZ = shape.variant, ctx.deck, shape.boreY, shape.ringZ
	local group = variant.group
	local parts, voids, cover, obstacles = {}, {}, {}, {}
	for _, part in ipairs(group.parts) do parts[#parts + 1] = ShiftPart(part, 0, boreY, 0) end
	for _, void in ipairs(group.voids) do voids[#voids + 1] = ShiftVoid(void, 0, boreY, 0) end
	for _, part in ipairs(parts) do
		for _, box in ipairs(part.cover or part.sweep or { part.box }) do cover[#cover + 1] = box end
		for _, box in ipairs(part.sweep or { part.box }) do obstacles[#obstacles + 1] = box end
	end
	for _, void in ipairs(voids) do
		for _, box in ipairs(void.sweep) do cover[#cover + 1], obstacles[#obstacles + 1] = box, box end
	end
	for _, part in ipairs(shape.crew) do parts[#parts + 1] = part cover[#cover + 1], obstacles[#obstacles + 1] = part.box, part.box end
	if shape.crate then parts[#parts + 1] = shape.crate cover[#cover + 1], obstacles[#obstacles + 1] = shape.crate.box, shape.crate.box end
	local lines = {}
	if kit.manual then
		for _, part in ipairs(shape.crew) do lines[#lines + 1] = { WorldPoint(part, part.scan), shape.breech } end
	end
	local drives = Toolkit().turret.drives
	local ringDrive, trunnionDrive = Find(drives, "Horizontal"), Find(drives, "Vertical")
	local trunnionSize = Pack.DriveSize(trunnionDrive, trunnionDrive.Size.Min, group.mass)
	if not trunnionSize then return nil, "the gun mount is too heavy for a trunnion" end
	local trunnionKg = Pack.DriveMass(trunnionDrive, trunnionSize)
	local fixed = trunnionKg + group.held -- what the ring carries besides the gun mount: the trunnion drive, autoloader and cassette, crew, crate with its rounds, the gyro
	for _, part in ipairs(shape.crew) do fixed = fixed + part.mass end
	if shape.crate then fixed = fixed + shape.crate.mass end
	if kit.gyroSpec then fixed = fixed + kit.gyroSpec.mass end
	local _, inner0 = CoverExtents(cover, deck, ringZ)
	local armour = armourKg or Pack.BoxSlabKg(inner0, ctx.needs.turret)
	local _, _, radius0 = CoverExtents(cover, deck, ringZ)
	local ringSize = Pack.DriveSize(ringDrive, 2 * radius0, group.mass + fixed + armour)
	if not ringSize then return nil, "the turret is too heavy or too wide for a ring" end
	-- a ring and the motor that turns it, sized together until the ring holds the motor: an electric motor where one does,
	-- and a hydraulic one (more than twice the torque at a size) where no electric motor turns it or can be housed
	-- each pass that does not settle grows the ring, and DriveSize ends at the drive's largest, so `passes` may be huge
	local function Drive(motorId, size, passes, reserve, rate)
		for _ = 1, passes do
			local small, why = SmallParts(shape, size, trunnionSize, obstacles, cover, lines, group.mass + fixed + armour, motorId, reserve, rate)
			if not small then return nil, why end
			local boxes = {}
			for _, box in ipairs(cover) do boxes[#boxes + 1] = box end
			local extra = 0
			for _, part in ipairs(small) do boxes[#boxes + 1] = part.box extra = extra + part.mass end
			local _, _, radius = CoverExtents(boxes, deck, ringZ)
			local needed = Pack.DriveSize(ringDrive, 2 * radius, group.mass + fixed - (kit.gyroSpec and kit.gyroSpec.mass or 0) + extra + armour)
			if not needed then return nil, "the turret is too heavy or too wide for a ring" end
			if needed <= size then return small, nil, size end
			size = needed
		end
		return nil, "the ring's size did not settle"
	end
	-- the motor keeps a power reserve where one can be housed, electric or hydraulic; else the exact size (Pack.Check
	-- refuses a turret too heavy for it)
	-- the ring is what sets the basket, and so the hull's width: where the fastest traverse's motor would widen it, a slower
	-- one with a smaller motor is taken (the smallest ring found when none stays close to the crew's)
	local small, why, settled, rate
	local close = ringSize * sheet.motor.ring.spread
	local speeds = { sheet.motor.ring.rate }
	for _, speed in ipairs(sheet.motor.ring.rates) do speeds[#speeds + 1] = speed end
	for _, speed in ipairs(speeds) do
		local parts2, why2, size2
		for _, reserve in ipairs({ sheet.motor.ring.reserve, 1 }) do
			parts2, why2, size2 = Drive("Electric", ringSize, 4, reserve, speed)
			if not parts2 then parts2, why2, size2 = Drive("Hydraulic", ringSize, huge, reserve, speed) end
			if parts2 then break end
		end
		why = why2 or why
		if parts2 and (not settled or size2 < settled) then small, settled, rate = parts2, size2, speed end
		if settled and settled <= close then break end
	end
	if not small then return nil, why end
	ringSize = settled
	local everything = {}
	for _, box in ipairs(cover) do everything[#everything + 1] = box end
	local ringLoad = group.mass + group.held + armour + trunnionKg
	for _, part in ipairs(shape.crew) do ringLoad = ringLoad + part.mass end
	if shape.crate then ringLoad = ringLoad + shape.crate.mass end
	for _, part in ipairs(small) do
		parts[#parts + 1] = part
		everything[#everything + 1] = part.box
		ringLoad = ringLoad + part.mass
	end
	local clipped, inner, radius, floorY = CoverExtents(everything, deck, ringZ)
	local basket
	-- a part wholly between the hull's roof and the deck lies in the plates, not in the hull: it needs no basket
	if floorY and floorY < ctx.H - EPS then basket = NewBox(-radius, floorY, ringZ - radius, radius, ctx.H, ringZ + radius) end
	return {
		variant = variant, deck = deck, rate = rate, rise = shape.rise, boreY = boreY, ringZ = ringZ, parts = parts, voids = voids, breech = shape.breech,
		boxes = clipped, inner = inner, basket = basket, radius = radius, need = ctx.needs.turret, cost = BoxCost(inner, ctx.needs.turret),
		pivot = { x = 0, y = boreY, z = group.pivot.z },
		ring = { pos = { x = 0, y = (ctx.H + deck) / 2, z = ringZ }, size = ringSize, basket = basket, mass = Pack.DriveMass(ringDrive, ringSize) },
		trunnion = { pos = { x = 0, y = boreY, z = group.pivot.z }, size = trunnionSize, mass = trunnionKg },
		load = { ring = ringLoad, gun = group.mass, armour = armour }, crewRanges = shape.ranges,
	}
end

---------------------------------------------------------------------------------------------------------------------
-- Turret variants
---------------------------------------------------------------------------------------------------------------------

--- Every feasible turret shape for a kit under the hull's inner height H: TurretShape of each pivot, ring place, crew pattern
--- with models, cassette grid and place (and, for a manual loader's ready crate, the cheapest feasible crate grid and lie: the crate
--- adds only to the box cost, so a dearer one is beaten); a shape another variant beats or equals on box cost, basket radius, basket depth
--- and pivot position (further ahead of the ring is better: it asks the hull for less bore height) is dropped. Returns the shapes
--- (cheapest box first) and { tried, feasible, kept, reasons = { [why] = n } }.
function Pack.TurretShapes(kit, h, riseMin)
	local sheet = kit.sheet
	local ctx = { kit = kit, sheet = sheet, H = h, needs = kit.needs, deck = h + (kit.needs.hull.top + kit.needs.turret.belly) / MM_PER_INCH }
	local crews = CrewOptions(kit)
	if #kit.roles.turret == 0 then
		crews = { false }
	elseif not kit.manual then
		for _, option in ipairs(crews) do option.v = CrewSizes(ctx, option) end
		crews = Pareto(crews)
	end
	local crates = false
	-- an autoloader is fed by its cassette; a loader and a belt take their ready rounds from a crate in the turret
	if not kit.auto and kit.ammo.ready > 0 then crates = Pareto(CrateOptions(kit, kit.ammo.ready)) end
	local stats = { tried = 0, feasible = 0, reasons = {} }
	local shapes = {}
	for _, group in ipairs(GunGroups(kit)) do
		for _, crew in ipairs(crews) do
			for _, ring in ipairs(sheet.rings) do
				for _, carousel in ipairs(group.carousels or { false }) do
					stats.tried = stats.tried + 1
					local order = stats.tried
					local shape, why = TurretShape(ctx, { group = group, crew = crew or nil, crates = crates or nil, carousel = carousel or nil,
						carouselRounds = carousel and kit.ammo.ready - group.option.loaded or nil, ring = ring }, riseMin)
					Breathe()
					if shape then
						stats.feasible = stats.feasible + 1
						shape.v, shape.order = { shape.cost, shape.radius, shape.basketDepth, -shape.pivotAhead }, order
						shapes[#shapes + 1] = shape
					else
						stats.reasons[why] = (stats.reasons[why] or 0) + 1
					end
				end
			end
		end
	end
	local kept = Pareto(shapes)
	table.sort(kept, function(a, b)
		if a.cost ~= b.cost then return a.cost < b.cost end
		return a.order < b.order
	end)
	stats.kept = #kept
	return kept, stats
end

---------------------------------------------------------------------------------------------------------------------
-- The hull: stations
---------------------------------------------------------------------------------------------------------------------
-- The hull is a row of stations along z. Each station is built in its own coordinates (x as the hull's, y with the floor at 0, z from
-- the station's rear end), then moved to its place in the row. The powerpack is built once, gearbox against the rear wall; a
-- powerpack in the nose is that one turned half a turn about the vertical.

local TURNED = { front = "rear", rear = "front", left = "right", right = "left" }

local function Turned(part, length)
	return Placed(part, TURNED[part.facing], { x = -part.origin.x, y = part.origin.y, z = length - part.origin.z })
end

-- The powerpack: the gearbox against the rear wall facing front, the engine ahead of it faced so its port points at the gearbox's
-- input, both ports on x = 0 on one line along z, the shaft between them at least sheet.shaft and long enough that the engine's box
-- (which can reach behind its port) clears the gearbox by the part gap; then the part whose port is lower is raised so the ports are
-- level.
local function Powerpack(kit)
	if kit.powerpack then return kit.powerpack end
	local sheet = kit.sheet
	local gearRel = Rel(kit.gearboxSpec, "front")
	local gearbox = Placed(kit.gearboxSpec, "front", { x = 0, y = -gearRel.min.y, z = -gearRel.min.z })
	local input = WorldPort(gearbox, kit.gearbox.ports.input)
	local facing = kit.entry.trans and "right" or "front"
	local rel = Rel(kit.engineSpec, facing)
	local pos = kit.enginePort.pos
	local px, py, pz = Facing(facing, pos[1], pos[2], pos[3])
	local run = max(sheet.shaft, pz - rel.min.z + sheet.gap)
	local engine = Placed(kit.engineSpec, facing, { x = input.pos.x - px, y = -rel.min.y, z = input.pos.z + run - pz })
	local rise = WorldPort(engine, kit.enginePort).pos.y - input.pos.y
	if rise > 0 then gearbox = ShiftPart(gearbox, 0, rise, 0) elseif rise < 0 then engine = ShiftPart(engine, 0, -rise, 0) end
	local box = Bounds({ gearbox.box, engine.box })
	local pack = { gearbox = gearbox, engine = engine, length = box.max.z, half = max(abs(box.min.x), abs(box.max.x)), height = box.max.y,
		run = run, angle = Pack.LinkAngle(WorldPort(engine, kit.enginePort), WorldPort(gearbox, kit.gearbox.ports.input)) }
	kit.powerpack = pack
	return pack
end
--- The engine and gearbox of a kit placed for a rear powerpack, gearbox against the rear wall: { gearbox, engine, length, half, height, run, angle }.
Pack.Powerpack = Powerpack

-- The crew stations. A driver variant is { kind = "driver", spec, place }: one driver facing right at the centre or the left wall; a
-- capsule variant { kind = "capsule", rows = the sheet's pattern, models = { [role] = spec } }: rows front to back, crew left to
-- right; a nose powerpack variant { kind = "nose", crew = { spec, ... } } has the powerpack with every hull crewman in the
-- column to its left, one behind another in the order of kit.roles.hull, the first foremost.
local function FrontVariants(kit)
	if kit.frontVariants then return kit.frontVariants end
	local sheet = kit.sheet
	local list = {}
	if kit.engineAt == "front" then
		local roles, models = kit.roles.hull, {}
		local function Column(index)
			if index > #roles then
				local crew, half, length, height = {}, 0, 0, 0
				for slot, role in ipairs(roles) do
					local rel = Rel(models[role], "right")
					crew[slot] = models[role]
					half, height = max(half, (rel.max.x - rel.min.x) / 2), max(height, rel.max.y)
					length = length + (rel.max.z - rel.min.z) + (slot > 1 and sheet.gap or 0)
				end
				list[#list + 1] = { kind = "nose", crew = crew, group = "nose", v = { half, length, height } }
				return
			end
			for _, spec in ipairs(kit.crew[roles[index]]) do
				models[roles[index]] = spec
				Column(index + 1)
			end
		end
		Column(1)
	elseif not kit.manned then
		for patternIndex, rows in ipairs(sheet.capsule) do
			local function Choose(index, roles, models)
				if index > #roles then
					local copy = {}
					for role, spec in pairs(models) do copy[role] = spec end
					local half, length, height = 0, 0, 0
					for rowIndex, row in ipairs(rows) do
						local width, deep = 0, 0
						for slot, role in ipairs(row) do
							local rel = Rel(copy[role], "right")
							width, deep = width + (rel.max.x - rel.min.x) + (slot > 1 and sheet.gap or 0), max(deep, rel.max.z - rel.min.z)
							height = max(height, rel.max.y)
						end
						half, length = max(half, width / 2), length + deep + (rowIndex > 1 and sheet.gap or 0)
					end
					list[#list + 1] = { kind = "capsule", pattern = patternIndex, rows = rows, models = copy, group = "capsule" .. patternIndex, v = { half, length, height } }
					return
				end
				for _, spec in ipairs(kit.crew[roles[index]]) do
					models[roles[index]] = spec
					Choose(index + 1, roles, models)
				end
				models[roles[index]] = nil
			end
			local roles, seen = {}, {}
			for _, row in ipairs(rows) do
				for _, role in ipairs(row) do if not seen[role] then seen[role] = true roles[#roles + 1] = role end end
			end
			Choose(1, roles, {})
		end
	else
		for _, spec in ipairs(kit.crew.Driver) do
			local rel = Rel(spec, "right")
			local v = { (rel.max.x - rel.min.x) / 2, rel.max.z - rel.min.z, rel.max.y }
			for _, place in ipairs(sheet.driver) do list[#list + 1] = { kind = "driver", spec = spec, place = place, group = place, v = v } end
		end
	end
	-- a variant is dropped for another of the same group no larger in half width, length and height
	local out = {}
	for index, variant in ipairs(list) do
		local beaten = false
		for other, rival in ipairs(list) do
			if other ~= index and rival.group == variant.group then
				local all, strict = true, false
				for i = 1, 3 do
					if rival.v[i] > variant.v[i] then all = false break end
					if rival.v[i] < variant.v[i] then strict = true end
				end
				if all and (strict or other < index) then beaten = true break end
			end
		end
		if not beaten then out[#out + 1] = variant end
	end
	kit.frontVariants = out
	return out
end

--- The front-station variants of a kit (driver places, capsule patterns or the nose), those another beats on half width, length and height dropped.
Pack.FrontVariants = FrontVariants

-- The front station of a variant in its own coordinates and a hull of inner width `width`: { parts, length, half, height, anchors }.
local function FrontStation(kit, variant, width)
	local gap = kit.sheet.gap
	if variant.kind == "driver" then
		local rel = Rel(variant.spec, "right")
		local wide = rel.max.x - rel.min.x
		local centre = variant.place == "left" and (-width / 2 + wide / 2) or 0
		local driver = Placed(variant.spec, "right", { x = centre - (rel.min.x + rel.max.x) / 2, y = -rel.min.y, z = -rel.min.z })
		return { parts = { driver }, length = rel.max.z - rel.min.z, half = wide / 2, height = rel.max.y - rel.min.y, anchors = { driver = driver } }
	elseif variant.kind == "capsule" then
		local rows = variant.rows
		local depths, widths = {}, {}
		local length = 0
		for rowIndex, row in ipairs(rows) do
			local wide, deep = 0, 0
			for slot, role in ipairs(row) do
				local rel = Rel(variant.models[role], "right")
				wide, deep = wide + (rel.max.x - rel.min.x) + (slot > 1 and gap or 0), max(deep, rel.max.z - rel.min.z)
			end
			depths[rowIndex], widths[rowIndex] = deep, wide
			length = length + deep + (rowIndex > 1 and gap or 0)
		end
		local parts, half, height = {}, 0, 0
		local top = length
		for rowIndex, row in ipairs(rows) do
			local x = -widths[rowIndex] / 2
			for _, role in ipairs(row) do
				local spec = variant.models[role]
				local rel = Rel(spec, "right")
				local part = Placed(spec, "right", { x = x - rel.min.x, y = -rel.min.y, z = top - depths[rowIndex] / 2 - (rel.min.z + rel.max.z) / 2 })
				parts[#parts + 1] = part
				x = x + (rel.max.x - rel.min.x) + gap
				height = max(height, rel.max.y - rel.min.y)
			end
			half = max(half, widths[rowIndex] / 2)
			top = top - depths[rowIndex] - gap
		end
		return { parts = parts, length = length, half = half, height = height, anchors = {} }
	end
	-- the nose: the powerpack turned, its column at x = 0, the hull's crew in the column to its left from the rear end
	local pack = Powerpack(kit)
	local gearbox, engine = Turned(pack.gearbox, pack.length), Turned(pack.engine, pack.length)
	local wide = 0
	for _, spec in ipairs(variant.crew) do
		local rel = Rel(spec, "right")
		wide = max(wide, rel.max.x - rel.min.x)
	end
	local centre = -(pack.half + gap + wide / 2)
	local seats, boxes, z = {}, {}, 0
	for slot = #variant.crew, 1, -1 do
		local spec = variant.crew[slot]
		local rel = Rel(spec, "right")
		seats[slot] = Placed(spec, "right", { x = centre - (rel.min.x + rel.max.x) / 2, y = -rel.min.y, z = z - rel.min.z })
		boxes[slot] = seats[slot].box
		z = z + (rel.max.z - rel.min.z) + gap
	end
	local column = Bounds(boxes)
	local parts = { gearbox, engine }
	for _, part in ipairs(seats) do parts[#parts + 1] = part end
	return { parts = parts, length = max(pack.length, z - gap), half = pack.half + gap + wide, height = max(pack.height, column.max.y - column.min.y),
		anchors = { gearbox = gearbox, engine = engine, column = column }, left = pack.half + gap + wide, right = pack.half }
end

-- The troop bay: passengers along both side walls of a hull of inner width `width`, backs to the walls and facing the aisle
-- that runs between them to the rear wall, filled in pairs from the rear. { parts, length, half (its least half width),
-- height }, or nil with no passengers.
local function TroopBay(kit, width)
	if kit.passengers == 0 then return nil end
	local gap = kit.sheet.gap
	local rel = Rel(kit.passengerSpec, "front") -- x: a sitter's front to back, z: across the shoulders
	local deep, broad = rel.max.x - rel.min.x, rel.max.z - rel.min.z
	local parts = {}
	for index = 1, kit.passengers do
		local left = index % 2 == 1
		local z = (ceil(index / 2) - 1) * (broad + gap)
		-- facing "rear" points a sitter's forward to +x, "front" to -x
		local part = PlacedMin(kit.passengerSpec, left and "rear" or "front", left and -width / 2 or width / 2 - deep, 0, z)
		part.name = "passenger" .. index
		parts[index] = part
	end
	local rows = ceil(kit.passengers / 2)
	return { parts = parts, length = rows * broad + (rows - 1) * gap, half = deep + kit.aisle / 2, height = rel.max.y - rel.min.y }
end

---------------------------------------------------------------------------------------------------------------------
-- The hull: elastic parts (fuel and hull ammunition)
---------------------------------------------------------------------------------------------------------------------

local LITRES_PER_CUBIC_INCH = 0.016387 -- sv_chassis.lua LITRES_PER_CUBIC_INCH

-- Fuel tanks filling a free box (opts: litres wanted): across the box as many tanks as its 96 inch sides need, rows along z as long as fit,
-- the last row shortened to the least whole length that covers what is wanted. Returns the tanks { box, x, y, z } (integer sides along the
-- tank's local axes: x along z, y across, z up) and the litres they hold.
local function TankRows(box, litres, gap)
	local limits = Toolkit().containers
	local width, height, length = box.max.x - box.min.x, box.max.y - box.min.y, box.max.z - box.min.z
	if litres <= 0 or width < limits.ContainerMinSize or height < limits.ContainerMinSize or length < limits.ContainerMinSize then return {}, 0 end
	local across = ceil((width + gap) / (limits.ContainerMaxSize + gap))
	local high = ceil((height + gap) / (limits.ContainerMaxSize + gap))
	local wx, hy = floor((width - (across - 1) * gap + 1e-9) / across), floor((height - (high - 1) * gap + 1e-9) / high)
	if wx < limits.ContainerMinSize or hy < limits.ContainerMinSize then return {}, 0 end
	local rate = across * high * wx * hy * LITRES_PER_CUBIC_INCH
	local tanks, held, cursor = {}, 0, box.min.z
	while litres - held > 1e-9 do
		local room = box.max.z - cursor
		if room < limits.ContainerMinSize - 1e-9 then break end
		local len = min(limits.ContainerMaxSize, floor(room + 1e-9))
		local need = litres - held
		if rate * len >= need then len = min(len, max(limits.ContainerMinSize, ceil(need / rate - 1e-9))) end
		for column = 1, across do
			for row = 1, high do
				local x0 = box.min.x + (column - 1) * (wx + gap)
				local y0 = box.min.y + (row - 1) * (hy + gap)
				tanks[#tanks + 1] = { box = NewBox(x0, y0, cursor, x0 + wx, y0 + hy, cursor + len), x = len, y = wx, z = hy }
			end
		end
		held, cursor = held + rate * len, cursor + len + gap
	end
	return tanks, held
end

-- The Box crate for a free box and the rounds still needed: along x (facing "right": rounds across the box) or along z (facing "front"),
-- the counts that hold the least that covers the need, else the most that fits; within ACF's limits. Returns { facing, along, across,
-- high, rounds, size = { x, y, z extents in the pack frame } } or nil.
local function AmmoCrate(round, box, need)
	local limits = Toolkit().globals
	local best
	local width, height, length = box.max.x - box.min.x, box.max.y - box.min.y, box.max.z - box.min.z
	for _, facing in ipairs({ "front", "right" }) do
		local alongRoom, acrossRoom = length, width
		if facing == "right" then alongRoom, acrossRoom = width, length end
		for along = 1, min(floor(limits.AmmoMaxLength / round.length + 1e-9), floor(alongRoom / round.length + 1e-9)) do
			for across = 1, min(floor(limits.AmmoMaxWidth / round.diameter + 1e-9), floor(acrossRoom / round.diameter + 1e-9)) do
				for high = 1, min(floor(limits.AmmoMaxWidth / round.diameter + 1e-9), floor(height / round.diameter + 1e-9)) do
					local rounds = along * across * high
					local covers = rounds >= need
					local better
					if not best then better = true
					elseif covers ~= best.covers then better = covers
					elseif covers then better = rounds < best.rounds
					else better = rounds > best.rounds end
					if better then
						local ax, az = across * round.diameter, along * round.length
						if facing == "right" then ax, az = along * round.length, across * round.diameter end
						best = { facing = facing, along = along, across = across, high = high, rounds = rounds, covers = covers, size = { x = ax, y = high * round.diameter, z = az } }
					end
				end
			end
		end
	end
	return best
end

-- The crates of a magazine across the hull's full width and height, as short along z as holds `need` rounds: rounds along x when one
-- round fits the width (else along z), every layer the height holds, as many across as the rest needs, split into several crates where
-- ACF's limits ask. Returns the crates { facing, along, across, high, rounds, length (z extent), width (x extent), height } in order from
-- the rear and the station's length, or nil.
local function MagazineCrates(round, width, height, need, gap)
	local limits = Toolkit().globals
	local best
	for _, facing in ipairs({ "right", "front" }) do
		local along = 1
		local alongRoom = facing == "right" and width or limits.AmmoMaxLength
		along = min(floor(limits.AmmoMaxLength / round.length + 1e-9), floor(alongRoom / round.length + 1e-9))
		local high = min(floor(limits.AmmoMaxWidth / round.diameter + 1e-9), floor(height / round.diameter + 1e-9))
		local lateral = facing == "right" and 1 or min(floor(limits.AmmoMaxWidth / round.diameter + 1e-9), floor(width / round.diameter + 1e-9))
		if along >= 1 and high >= 1 and lateral >= 1 then
			if facing == "front" then along = 1 end
			local layers = ceil(need / (along * high * (facing == "right" and 1 or lateral)))
			local crates, length = {}, 0
			local left = layers
			local most = facing == "right" and floor(limits.AmmoMaxWidth / round.diameter + 1e-9) or 1
			while left > 0 do
				local across = min(most, left)
				local rounds = along * high * across * (facing == "right" and 1 or lateral)
				local crate = { facing = facing, along = along, high = high, rounds = rounds }
				if facing == "right" then
					crate.across, crate.length, crate.width = across, across * round.diameter, along * round.length
				else
					crate.across, crate.length, crate.width = lateral, along * round.length, lateral * round.diameter
				end
				crate.height = high * round.diameter
				crates[#crates + 1] = crate
				length = length + crate.length + (#crates > 1 and gap or 0)
				left = left - across
			end
			if not best or length < best.length - EPS then best = { crates = crates, length = length } end
		end
	end
	return best
end

---------------------------------------------------------------------------------------------------------------------
-- The hull: layout
---------------------------------------------------------------------------------------------------------------------

local WIDEN_MAX = 80 -- the most a hull is widened to hold its fuel beside the engine, inches

-- A slot's free box beside, above or below an anchor, less the gap to the other rigid boxes in its station (the side that touches the
-- anchor is kept: an obstacle between the slot's outer edge and the anchor takes the outer part).
local function SlotBox(box, kind, others, gap)
	local out = NewBox(box.min.x, box.min.y, box.min.z, box.max.x, box.max.y, box.max.z)
	for _, other in ipairs(others) do
		if other.max.y > out.min.y - gap + EPS and other.min.y < out.max.y + gap - EPS and other.max.z > out.min.z - gap + EPS and other.min.z < out.max.z + gap - EPS then
			if kind == "left" and other.max.x > out.min.x - gap + EPS and other.min.x < out.max.x then out.min.x = max(out.min.x, other.max.x + gap)
			elseif kind == "right" and other.min.x < out.max.x + gap - EPS and other.max.x > out.min.x then out.max.x = min(out.max.x, other.min.x - gap) end
		end
	end
	if out.max.x - out.min.x < EPS or out.max.y - out.min.y < EPS or out.max.z - out.min.z < EPS then return nil end
	return out
end

-- The slots of a powerpack's parts (station coordinates) in a hull of width W and height H: besideEngine, besideGearbox, aboveGearbox.
local function PowerSlots(engine, gearbox, others, w, h, gap)
	local slots = {}
	local function Sides(name, part)
		local box = part.box
		slots[name] = {}
		local left = NewBox(-w / 2, 0, box.min.z, box.min.x - gap, h, box.max.z)
		local right = NewBox(box.max.x + gap, 0, box.min.z, w / 2, h, box.max.z)
		slots[name][1] = left.max.x - left.min.x > EPS and SlotBox(left, "left", others, gap) or nil
		slots[name][2] = right.max.x - right.min.x > EPS and SlotBox(right, "right", others, gap) or nil
	end
	Sides("besideEngine", engine)
	Sides("besideGearbox", gearbox)
	local box = gearbox.box
	if h - (box.max.y + gap) > EPS then slots.aboveGearbox = { NewBox(box.min.x, box.max.y + gap, box.min.z, box.max.x, h, box.max.z) } end
	return slots
end

-- Builds the hull at a given inner width. Returns the hull or nil and why.
local function BuildHull(kit, front, w, h, basket, padLength)
	local sheet = kit.sheet
	local gap = sheet.gap
	local nose = kit.engineAt == "front"
	local order = sheet.order[kit.engineAt]
	local stations, byName = {}, {}
	local slots = {} -- slot name -> list of { box, station }
	local function AddSlots(station, list)
		for name, boxes in pairs(list) do
			slots[name] = slots[name] or {}
			for index = 1, 2 do
				if boxes[index] then slots[name][#slots[name] + 1] = { box = boxes[index], station = station, order = index } end
			end
		end
	end
	local function NewStation(name, length) local st = { name = name, length = length, parts = {}, items = {}, boxes = {} } stations[#stations + 1], byName[name] = st, st return st end
	if not nose then
		local pack = Powerpack(kit)
		local st = NewStation("powerpack", pack.length)
		st.parts = { pack.gearbox, pack.engine }
		AddSlots(st, PowerSlots(pack.engine, pack.gearbox, {}, w, h, gap))
	end
	local bay = TroopBay(kit, w)
	if bay then NewStation("bay", bay.length).parts = bay.parts end
	local frontStation = FrontStation(kit, front, w)
	local st = NewStation("front", frontStation.length)
	st.parts = frontStation.parts
	local rigid = {}
	for _, part in ipairs(st.parts) do rigid[#rigid + 1] = part.box end
	if front.kind == "nose" then
		local a = frontStation.anchors
		local list = PowerSlots(a.engine, a.gearbox, { a.column }, w, h, gap)
		list.besideDriver = { SlotBox(NewBox(-w / 2, 0, 0, a.column.min.x - gap, h, frontStation.length), "left", {}, gap) }
		AddSlots(st, list)
	elseif front.kind == "driver" then
		local box = frontStation.anchors.driver.box
		local list = { besideDriver = {} }
		if box.min.x - gap - (-w / 2) > EPS then list.besideDriver[1] = NewBox(-w / 2, 0, 0, box.min.x - gap, h, frontStation.length) end
		if w / 2 - (box.max.x + gap) > EPS then list.besideDriver[2] = NewBox(box.max.x + gap, 0, 0, w / 2, h, frontStation.length) end
		AddSlots(st, list)
	end
	local basketBox
	if basket then
		local station = NewStation("fighting", 2 * basket.radius)
		basketBox = NewBox(-basket.radius, basket.floorY, 0, basket.radius, h, 2 * basket.radius)
		station.boxes = { basketBox }
		local list = { underBasket = {}, besideBasket = {} }
		if basket.floorY - gap > EPS then list.underBasket[1] = NewBox(-basket.radius, 0, 0, basket.radius, basket.floorY - gap, 2 * basket.radius) end
		if w / 2 - basket.radius - gap > EPS then
			list.besideBasket[1] = NewBox(-w / 2, 0, 0, -basket.radius - gap, h, 2 * basket.radius)
			list.besideBasket[2] = NewBox(basket.radius + gap, 0, 0, w / 2, h, 2 * basket.radius)
		end
		AddSlots(station, list)
	end
	-- hull ammunition into its slots (one crate each), then a magazine station
	local used, serial = {}, 0
	local ammoNeed, ammoPlaced = kit.ammo.hull, 0
	local function Crate(station, crate, box, loaded)
		serial = serial + 1
		local size = { crate.along * kit.round.length, crate.across * kit.round.diameter, crate.high * kit.round.diameter }
		local spec = Spec("ammo" .. serial, "ammo", "hull", { -size[1] / 2, -size[2] / 2, -size[3] / 2 }, size, crate.along * crate.across * crate.high * kit.ammo.roundMass,
			{ shape = "Box", x = crate.along, y = crate.across, z = crate.high, rounds = loaded, roundLength = kit.round.length, stage = kit.ammo.ready > 0 and 2 or 1 })
		station.items[#station.items + 1] = { spec = spec, facing = crate.facing, centre = Centre(box) }
	end
	for _, name in ipairs(sheet.ammo) do
		for _, slot in ipairs(slots[name] or {}) do
			if ammoNeed - ammoPlaced > 0 then
				local crate = AmmoCrate(kit.round, slot.box, ammoNeed - ammoPlaced)
				if crate then
					local box = NewBox(slot.box.min.x, slot.box.min.y, slot.box.min.z, slot.box.min.x + crate.size.x, slot.box.min.y + crate.size.y, slot.box.min.z + crate.size.z)
					-- a crate sits against the slot's floor and the side that touches the anchor
					if slot.box.max.x - slot.box.min.x - crate.size.x > EPS and slot.order == 1 and name ~= "underBasket" then
						box = Shifted(box, slot.box.max.x - slot.box.min.x - crate.size.x, 0, 0)
					end
					Crate(slot.station, crate, box, min(crate.rounds, ammoNeed - ammoPlaced))
					used[slot] = true
					ammoPlaced = ammoPlaced + crate.rounds
				end
			end
		end
	end
	local magazine
	if ammoNeed - ammoPlaced > 0 then
		local best = MagazineCrates(kit.round, w, h, ammoNeed - ammoPlaced, gap)
		if not best then return nil, "no room for the magazine" end
		magazine = NewStation("magazine", best.length)
		local z, left = 0, ammoNeed - ammoPlaced
		for _, crate in ipairs(best.crates) do
			local box = NewBox(-crate.width / 2, 0, z, crate.width / 2, crate.height, z + crate.length)
			Crate(magazine, crate, box, min(crate.rounds, left))
			left, ammoPlaced, z = left - crate.rounds, ammoPlaced + crate.rounds, z + crate.length + gap
		end
	end
	-- fuel into the slots ammunition left, then a tank station
	local fuelNeed, fuelPlaced = kit.fuel.litres, 0
	local tanks = 0
	local function Tank(station, tank)
		tanks = tanks + 1
		local size = { tank.x, tank.y, tank.z }
		local volume = tank.x * tank.y * tank.z
		local spec = Spec("fuel" .. tanks, "fuel", "hull", { -size[1] / 2, -size[2] / 2, -size[3] / 2 }, size, volume * LITRES_PER_CUBIC_INCH * kit.fuel.density,
			{ x = tank.x, y = tank.y, z = tank.z, fuelType = kit.fuel.type, litres = volume * LITRES_PER_CUBIC_INCH })
		station.items[#station.items + 1] = { spec = spec, facing = "front", centre = Centre(tank.box) }
	end
	for _, name in ipairs(sheet.fuel) do
		for _, slot in ipairs(slots[name] or {}) do
			if fuelNeed - fuelPlaced > 1e-9 and not used[slot] then
				local list, held = TankRows(slot.box, fuelNeed - fuelPlaced, gap)
				for _, tank in ipairs(list) do Tank(slot.station, tank) end
				fuelPlaced = fuelPlaced + held
			end
		end
	end
	local tankStation
	local rest = fuelNeed - fuelPlaced
	if rest > 1e-9 or (padLength or 0) > 0 then
		local list, held, length = {}, 0, 0
		if rest > 1e-9 then
			list, held = TankRows(NewBox(-w / 2, 0, 0, w / 2, h, 1e5), rest, gap)
			if held + 1e-9 < rest then return nil, "no room for the fuel" end
			for _, tank in ipairs(list) do length = max(length, tank.box.max.z) end
		end
		tankStation = NewStation("tank", length + (padLength or 0))
		for _, tank in ipairs(list) do Tank(tankStation, tank) end
		fuelPlaced = fuelPlaced + held
	end
	-- the row of stations, from the rear wall
	local row, cursor = {}, 0
	for _, name in ipairs(order) do
		local station = byName[name]
		if station and station.length > 0 then
			station.z0 = cursor
			row[#row + 1] = station
			cursor = cursor + station.length + gap
		end
	end
	local parts, stationList = {}, {}
	for _, station in ipairs(row) do
		stationList[#stationList + 1] = { name = station.name, min = station.z0, max = station.z0 + station.length }
		for _, part in ipairs(station.parts) do parts[#parts + 1] = ShiftPart(part, 0, 0, station.z0) end
		for _, item in ipairs(station.items) do
			parts[#parts + 1] = PlacedCentre(item.spec, item.facing, item.centre.x, item.centre.y, item.centre.z + station.z0)
		end
	end
	local hull = { parts = parts, stations = stationList, W = w, H = h, basket = basketBox and Shifted(basketBox, 0, 0, byName.fighting.z0) or nil,
		fuel = { asked = fuelNeed, placed = fuelPlaced }, ammo = { asked = kit.ammo.hull, placed = ammoPlaced }, pad = { length = padLength or 0, width = 0 } }
	return hull
end

-- The litres the two besideEngine slots hold in a hull of width W.
local function EngineSlotLitres(kit, front, w, h)
	local gap = kit.sheet.gap
	local engine, gearbox, others
	if front.kind == "nose" then
		local station = FrontStation(kit, front, w)
		engine, gearbox, others = station.anchors.engine, station.anchors.gearbox, { station.anchors.column }
	else
		local pack = Powerpack(kit)
		engine, gearbox, others = pack.engine, pack.gearbox, {}
	end
	local slots = PowerSlots(engine, gearbox, others, w, h, gap)
	local litres = 0
	for _, box in pairs(slots.besideEngine) do
		local _, held = TankRows(box, 1e9, gap)
		litres = litres + held
	end
	return litres
end

-- The outer measures of a hull from its inner box and the hull's need: the running gear's shape and the steering ratio (the road
-- wheel span over twice the track's distance from the centreline).
local function RunningMeasures(inner, need)
	local half = inner.max.x + SideMm(need) / MM_PER_INCH
	local shape = { z0 = inner.min.z - need.rear / MM_PER_INCH, z1 = inner.max.z + need.front / MM_PER_INCH, lowW = half, W = half + 19, bigWheels = false }
	local gear = TW.Chassis.RunningGear(shape, 6)
	local span = gear.roadZ[#gear.roadZ] - gear.roadZ[1]
	return { shape = shape, gear = gear, span = span, trackX = gear.trackX, ratio = span / (2 * gear.trackX), first = gear.roadZ[1], last = gear.roadZ[#gear.roadZ] }
end
--- The running gear of an inner hull box under a need: { shape, gear, span, trackX, ratio, first, last } (ratio = road wheel span over twice the track's distance from the centreline).
Pack.RunningMeasures = RunningMeasures

-- A hull gunner's screen (ACF's Remote Turret Controller): the first free place, nearest the floor ahead of the gunner, whose line from
-- the gunner's scan point is within the cone of his forward (+z) and no longer than ACF's link distance; the hull grows by the least
-- amount when there is none inside it.
local function PlaceScreen(kit, parts, inner, basketBox, h, w)
	local gunner
	for _, part in ipairs(parts) do if part.name == "gunner" then gunner = part end end
	if not gunner then return nil, "no gunner for the screen" end
	local sheet = kit.sheet
	local scan = WorldPoint(gunner, gunner.scan)
	local rel = Rel(kit.screenSpec, sheet.screen.facing)
	local size = { x = rel.max.x - rel.min.x, y = rel.max.y - rel.min.y, z = rel.max.z - rel.min.z }
	local obstacles = {}
	for _, part in ipairs(parts) do obstacles[#obstacles + 1] = part.box end
	if basketBox then obstacles[#obstacles + 1] = basketBox end
	local cone = math.cos(rad(sheet.screen.cone))
	local mid = { x = (rel.min.x + rel.max.x) / 2, y = (rel.min.y + rel.max.y) / 2, z = (rel.min.z + rel.max.z) / 2 }
	local region = NewBox(min(inner.min.x, -w / 2) - 40, 0, 0, max(inner.max.x, w / 2) + 40, h, inner.max.z + 60)
	local envelope = NewBox(min(inner.min.x, -w / 2), 0, 0, max(inner.max.x, w / 2), h, inner.max.z)
	local centre = Pack.Spot(size, obstacles, { region = region, envelope = envelope, gap = sheet.gap,
		prefer = { x = gunner.box.min.x / 2 + gunner.box.max.x / 2, y = size.y / 2, z = gunner.box.max.z + sheet.gap + size.z / 2 },
		okAt = function(cx, cy, cz)
			local dx, dy, dz = cx - mid.x - scan.x, cy - mid.y - scan.y, cz - mid.z - scan.z
			local length = sqrt(dx * dx + dy * dy + dz * dz)
			return length <= LINK_DISTANCE and dz >= cone * length
		end })
	if not centre then return nil, "no place for the screen" end
	return PlacedCentre(kit.screenSpec, sheet.screen.facing, centre.x, centre.y, centre.z)
end

--- The hull's inner height for a kit and a front-station variant: the tallest of the front station, a rear powerpack and the
--- troop bay.
function Pack.HullHeight(kit, front)
	local bay = TroopBay(kit, 0)
	return max(FrontStation(kit, front, 0).height, kit.engineAt ~= "front" and Powerpack(kit).height or 0, bay and bay.height or 0)
end

--- One hull layout for an engine kit and a front-station variant: Pack.Layout(kit, front, opts) -> hull | nil, reason. opts =
--- { basket = { radius, floorY } or nil (the turret's, which no hull part may enter), widen = widen the hull just enough that the
--- besideEngine slots alone hold all the fuel (nil, "same" when the natural width already does) }. The hull is its stations in the
--- sheet's order from the rear wall, the steering ratio brought into the sheet's band by empty length (pad.length) or width
--- (pad.width). hull = { parts, boxes (what the armour wraps), inner, stations, W, H, basket (a box), ringZ, fuel, ammo, pad,
--- ratio, running, nose = true for a powerpack in the nose }.
function Pack.Layout(kit, front, opts)
	opts = opts or {}
	local sheet = kit.sheet
	local nose = kit.engineAt == "front"
	local pack = not nose and Powerpack(kit) or nil
	local probe = FrontStation(kit, front, 0)
	local bay = TroopBay(kit, 0)
	local h = Pack.HullHeight(kit, front)
	local half = max(probe.half, pack and pack.half or 0, bay and bay.half or 0, opts.basket and opts.basket.radius or 0)
	local natural = 2 * half
	local w = natural
	if opts.widen then
		local found
		if EngineSlotLitres(kit, front, natural, h) >= kit.fuel.litres then return nil, "same" end
		for extra = 2, WIDEN_MAX, 2 do
			if EngineSlotLitres(kit, front, natural + extra, h) >= kit.fuel.litres then found = natural + extra break end
		end
		if not found then return nil, "the hull cannot be widened enough" end
		w = found
	end
	local padLength, padWidth = 0, 0
	local need = kit.needs.hull
	local hull, why
	for _ = 1, 4 do
		hull, why = BuildHull(kit, front, w + padWidth, h, opts.basket, padLength)
		if not hull then return nil, why end
		local boxes = {}
		for _, part in ipairs(hull.parts) do boxes[#boxes + 1] = part.box end
		if hull.basket then boxes[#boxes + 1] = hull.basket end
		if w + padWidth > natural + EPS then boxes[#boxes + 1] = NewBox(-(w + padWidth) / 2, 0, 0, (w + padWidth) / 2, 1, 1) end
		local inner = Bounds(boxes)
		if kit.screenSpec then
			local screen, reason = PlaceScreen(kit, hull.parts, inner, hull.basket, h, w + padWidth)
			if not screen then return nil, reason end
			hull.parts[#hull.parts + 1] = screen
			boxes[#boxes + 1] = screen.box
			inner = Bounds(boxes)
		end
		-- the pad's floor strip carries the length of the empty tank station as well
		inner = NewBox(-max(abs(inner.min.x), abs(inner.max.x)), 0, inner.min.z, max(abs(inner.min.x), abs(inner.max.x)), h, inner.max.z)
		hull.boxes, hull.inner = boxes, inner
		hull.running = RunningMeasures(inner, need)
		hull.pad = { length = padLength, width = padWidth }
		local ratio = hull.running.ratio
		if ratio >= sheet.steer.low - 1e-9 and ratio <= sheet.steer.high + 1e-9 then break end
		if ratio < sheet.steer.low then
			padLength = padLength + sheet.steer.low * 2 * hull.running.trackX - hull.running.span + 1e-3
		else
			padWidth = padWidth + 2 * (hull.running.span / (2 * sheet.steer.high) - hull.running.trackX + 1e-3)
		end
	end
	hull.ringZ = hull.basket and (hull.basket.min.z + hull.basket.max.z) / 2 or (hull.inner.min.z + hull.inner.max.z) / 2
	hull.nose = nose
	return hull
end

---------------------------------------------------------------------------------------------------------------------
-- The gun's depression over the hull, and the turret moved onto the hull
---------------------------------------------------------------------------------------------------------------------

local DEPRESSION_STEP = 0.25 -- degrees between the depressions tried when finding how far the gun goes down
local RISE_MARGIN = 0.05 -- inches added to a bore raise so the repaired gun clears the roof rather than touches it
local REPAIR_ROUNDS = 5 -- the most times the bore is raised and the hull laid out again for the depression

-- How far the underside of the gun (its box's lowest face) is below the hull roof's outer top at the hull's outer front when the
-- gun is depressed by `degrees` about the pivot; negative or zero when it clears. A barrel that does not reach the front edge
-- clears it.
local function Underside(gun, pivot, frontZ, topY, degrees)
	local angle = rad(degrees)
	local drop = gun.box.min.y - pivot.y
	local along = (frontZ - pivot.z - drop * sin(angle)) / cos(angle)
	if along > gun.box.max.z - pivot.z or along < gun.box.min.z - pivot.z then return -huge end
	return topY - (pivot.y - along * sin(angle) + drop * cos(angle))
end

-- The gun's swept boxes in its group's frame (bore height 0) for a depression, made once per value.
local function GunSweepAt(group, sheet, up, down)
	group.gunSweeps = group.gunSweeps or {}
	if not group.gunSweeps[down] then
		group.gunSweeps[down] = Pack.Sweep(group.parts[1].box, group.pivot, down, up, sheet.sweep)
	end
	return group.gunSweeps[down]
end

-- How far the gun, depressed by `degrees`, is short of clearing the hull: the most its underside is below the roof at the hull's
-- front and the most a hull part's top is above the lowest of the gun's swept boxes it lies under (0 when it clears everything).
local function Shortfall(group, sheet, arc, turret, hull, hullNeed, degrees)
	local gun = group.parts[1]
	local frontZ = hull.inner.max.z + hullNeed.front / MM_PER_INCH
	local topY = hull.H + hullNeed.top / MM_PER_INCH
	local short = max(0, Underside({ box = Shifted(gun.box, 0, turret.pivot.y, turret.pivot.z - group.pivot.z) }, turret.pivot, frontZ, topY, degrees))
	local dz = turret.pivot.z - group.pivot.z
	for _, sweep in ipairs(GunSweepAt(group, sheet, arc.up, degrees)) do
		local box = Shifted(sweep, 0, turret.pivot.y, dz)
		for _, part in ipairs(hull.parts) do
			if min(part.box.max.x, box.max.x) - max(part.box.min.x, box.min.x) > EPS and min(part.box.max.z, box.max.z) - max(part.box.min.z, box.min.z) > EPS then
				short = max(short, part.box.max.y - box.min.y)
			end
		end
	end
	return short
end

-- The depression the gun reaches (`want` exactly, or more in DEPRESSION_STEP steps up to arc.down) with its swept boxes clear of
-- the hull's roof front and parts, and, when it cannot reach `want`, how far it is short of clearing there.
local function Depression(group, sheet, arc, turret, hull, hullNeed, want)
	local short = Shortfall(group, sheet, arc, turret, hull, hullNeed, want)
	if short > EPS then return 0, short end
	if want >= arc.down then return want, 0 end
	local low, high = ceil(want / DEPRESSION_STEP - 1e-9), floor(arc.down / DEPRESSION_STEP + 1e-9)
	while low < high do
		local middle = ceil((low + high) / 2)
		if Shortfall(group, sheet, arc, turret, hull, hullNeed, middle * DEPRESSION_STEP) > EPS then high = middle - 1 else low = middle end
	end
	return max(want, low * DEPRESSION_STEP), 0
end

-- A finished turret moved dz along z (from its own frame, gun origin at 0, to the hull's).
local function ShiftTurret(turret, dz)
	local copy = {}
	for key, value in pairs(turret) do copy[key] = value end
	copy.parts = Mapped(turret.parts, function(part) return ShiftPart(part, 0, 0, dz) end)
	copy.voids = Mapped(turret.voids, function(void) return ShiftVoid(void, 0, 0, dz) end)
	copy.boxes = Mapped(turret.boxes, function(box) return Shifted(box, 0, 0, dz) end)
	copy.inner = Shifted(turret.inner, 0, 0, dz)
	copy.basket = turret.basket and Shifted(turret.basket, 0, 0, dz) or nil
	copy.breech = { x = turret.breech.x, y = turret.breech.y, z = turret.breech.z + dz }
	copy.pivot = { x = turret.pivot.x, y = turret.pivot.y, z = turret.pivot.z + dz }
	copy.ringZ = turret.ringZ + dz
	copy.ring = { pos = { x = turret.ring.pos.x, y = turret.ring.pos.y, z = turret.ring.pos.z + dz }, size = turret.ring.size, basket = copy.basket, mass = turret.ring.mass }
	copy.trunnion = { pos = { x = turret.trunnion.pos.x, y = turret.trunnion.pos.y, z = turret.trunnion.pos.z + dz }, size = turret.trunnion.size,
		mass = turret.trunnion.mass }
	copy.crewRanges = nil
	return copy
end

---------------------------------------------------------------------------------------------------------------------
-- The search
---------------------------------------------------------------------------------------------------------------------

local MAX_KEPT = 12 -- the most arrangements wrapped when slack widens the kept set

-- A shape's finished turret in its own frame, made once.
local function Finished(shape)
	if shape.finished == nil then
		local turret, why = Pack.FinishTurret(shape, nil)
		shape.finished, shape.finishWhy = turret or false, why
	end
	return shape.finished or nil, shape.finishWhy
end

-- A shape with the bore raised to at least riseMin, made once per value.
local function Repaired(shape, riseMin)
	shape.repairs = shape.repairs or {}
	local key = string.format("%.3f", riseMin)
	if shape.repairs[key] == nil then
		local raised = TurretShape(shape.ctx, shape.variant, riseMin)
		shape.repairs[key] = raised or false
	end
	return shape.repairs[key] or nil
end

-- The four wheels (first and last road wheel each side) of a hull: the track's distance from the centreline, the wheel's centre a wheel
-- radius above the ground, which lies the sheet's clearance below the hull's outer belly.
local function WheelPoints(kit, hull)
	local y = -(kit.needs.hull.belly / MM_PER_INCH + kit.sheet.clearance) + TW.Chassis.WHEEL_RADIUS
	local wheels = {}
	for _, side in ipairs({ 1, -1 }) do
		for _, z in ipairs({ hull.running.last, hull.running.first }) do wheels[#wheels + 1] = { x = side * hull.running.trackX, y = y, z = z } end
	end
	return wheels
end

-- The driveshaft angle of each wheel's link from the gearbox output on its side (nil for a wheel with no output on its side).
local function WheelLinks(kit, gearbox, wheels)
	local angles = {}
	for _, key in ipairs({ "left", "right" }) do
		local port = WorldPort(gearbox, kit.gearbox.ports[key])
		for index, wheel in ipairs(wheels) do
			if (wheel.x > 0) == (port.dir.x > 0) then angles[index] = Pack.WheelAngle(port, wheel) end
		end
	end
	return angles
end

-- The largest wheel link angle of a hull, made once.
local function WorstWheelAngle(kit, hull)
	if not hull.wheelWorst then
		local gearbox
		for _, part in ipairs(hull.parts) do if part.name == "gearbox" then gearbox = part end end
		local worst = 0
		for _, angle in pairs(WheelLinks(kit, gearbox, WheelPoints(kit, hull))) do worst = max(worst, angle) end
		hull.wheelWorst = worst
	end
	return hull.wheelWorst
end

-- The hull for a kit, a front variant (by index), the width option and a basket, made once.
local function LayoutOf(kit, frontIndex, widen, basket)
	kit.layouts = kit.layouts or {}
	local key = string.format("%d|%s|%s", frontIndex, widen and "wide" or "natural", basket and string.format("%.4f,%.4f", basket.radius, basket.floorY) or "none")
	local entry = kit.layouts[key]
	if entry == nil then
		local hull, why = Pack.Layout(kit, FrontVariants(kit)[frontIndex], { basket = basket, widen = widen or nil })
		entry = hull and { hull = hull } or { why = why }
		kit.layouts[key] = entry
	end
	return entry.hull, entry.why
end

-- One arrangement: a kit, a front variant, a width option and a turret shape, the turret moved onto the hull and the bore raised
-- (the hull laid out again for the smaller basket) until the gun depresses `want` degrees: the turret's height follows from that
-- angle. Returns the arrangement or nil
-- and why not.
local function Assemble(kit, frontIndex, widen, shape, want, slower)
	local sheet, needs = kit.sheet, kit.needs
	local current = shape
	for _ = 1, REPAIR_ROUNDS do
		local turret, why = Finished(current)
		if not turret then return nil, why end
		local basket = turret.basket and { radius = turret.radius, floorY = turret.basket.min.y } or nil
		local hull, hullWhy = LayoutOf(kit, frontIndex, widen, basket)
		if not hull then return nil, hullWhy end
		if WorstWheelAngle(kit, hull) > BREAK_ANGLE - EPS then return nil, "a wheel link would break" end
		local moved = ShiftTurret(turret, hull.ringZ - turret.ringZ)
		local slow = 1 -- ACF's loading factor for the loader's distances: 1 up to the full speed reach
		if kit.manual and kit.ammo.ready == 0 then
			-- every round is in the hull: the loader reaches the nearest hull crate
			for _, part in ipairs(moved.parts) do
				if part.role == "Loader" then
					local scan = WorldPoint(part, part.scan)
					local nearest = huge
					for _, other in ipairs(hull.parts) do
						if other.kind == "ammo" then nearest = min(nearest, Distance(scan, other.origin)) end
					end
					local far = Distance(scan, moved.breech) + nearest
					if far > sheet.reach + EPS then
						slow = Normalize(far, sheet.reachMost, sheet.reach)
						if not slower or slow <= 0 then return nil, "the loader is out of reach of the hull's ammunition" end
					end
				end
			end
		end
		local group = current.variant.group
		local reached, deficit = Depression(group, sheet, kit.arc, moved, hull, needs.hull, want)
		if reached >= want - EPS then
			-- the gun's swept boxes are those of the depression it reaches
			for index, part in ipairs(moved.parts) do
				if part.kind == "gun" then
					local copy = {}
					for key, value in pairs(part) do copy[key] = value end
					copy.sweep = Mapped(GunSweepAt(group, sheet, kit.arc.up, reached), function(box) return Shifted(box, 0, moved.pivot.y, moved.pivot.z - group.pivot.z) end)
					moved.parts[index] = copy
				end
			end
			return { kit = kit, frontIndex = frontIndex, front = FrontVariants(kit)[frontIndex], widen = widen, shape = current, hull = hull, turret = moved,
				depression = reached, slow = slow, cost = (BoxCost(hull.inner, needs.hull) + BoxCost(moved.inner, needs.turret)) / slow }
		end
		current = Repaired(current, current.rise + deficit + RISE_MARGIN)
		if not current then return nil, "the gun cannot clear the hull's front" end
	end
	return nil, "the depression repair did not settle"
end

-- What the hull's armour must hold: its parts and basket, the pad's strip, and a strip under the turret ring (the roof the ring
-- sits on, which a turret with no basket would otherwise leave out).
local function HullBoxes(arrangement)
	local hull, ring = arrangement.hull, arrangement.turret.ring
	local boxes = {}
	for _, box in ipairs(hull.boxes) do boxes[#boxes + 1] = box end
	local radius, gap = ring.size / 2, arrangement.kit.sheet.gap
	boxes[#boxes + 1] = NewBox(max(hull.inner.min.x, -radius), max(0, hull.H - gap), max(hull.inner.min.z, ring.pos.z - radius),
		min(hull.inner.max.x, radius), hull.H, min(hull.inner.max.z, ring.pos.z + radius))
	return boxes
end

-- The wraps of an arrangement's hull and turret: { hull = body, hullInfo, turret = body, turretInfo, cost }, or nil and why.
local function WrapArrangement(arrangement, wrap)
	local needs = arrangement.kit.needs
	local hull, hullInfo = TW.Form.Wrap("hull", HullBoxes(arrangement), { need = needs.hull, budget = wrap.budget, gain = wrap.gain, yield = DesignYield })
	if not hull then return nil, hullInfo end
	Breathe()
	local turret, turretInfo = TW.Form.Wrap("turret", arrangement.turret.boxes, { need = needs.turret, budget = wrap.budget, gain = wrap.gain, yield = DesignYield })
	if not turret then return nil, turretInfo end
	return { hull = hull, hullInfo = hullInfo, turret = turret, turretInfo = turretInfo, cost = hullInfo.cost + turretInfo.cost }
end

--- The best arrangement over engine kits: Pack.Best(kits, opts) -> arrangement, stats | nil, reason. kits are Pack.Parts results
--- (one per engine candidate). The arrangements are every engine kit, front variant, width option (natural, and widened so the
--- besideEngine slots hold the fuel) and turret shape (Pack.TurretShapes: a shape another beats on box cost, basket and pivot is
--- already dropped; a front variant another beats on half width, length and height is dropped). A candidate is ranked by an
--- estimate (the hull for the shape's basket plus the shape's box cost) and assembled cheapest first until the next estimate is
--- above the assembled arrangements' cutoff; the `keep` cheapest by box cost (more, up to 12, when opts.slack > 0: every one within
--- slack of the cheapest, slack a share) are wrapped (Form.Wrap, opts.wrap or sheet.wrap) and the least wrapped cost wins, ties to
--- the earlier. With opts.slack > 0 one of those within slack of the least wrapped cost is drawn with TW.Style.Rng(opts.seed).
--- opts.shared (a table kept between calls for the same choice) holds the turret shapes. opts.exhaustive assembles and wraps every candidate (stats.all lists each arrangement's wrapped cost). Returns the arrangement
--- (with .wrapped = { hull, hullInfo, turret, turretInfo, cost }) and stats = { candidates, assembled, kept, runnerUp, reasons }.
function Pack.Best(kits, opts)
	opts = opts or {}
	local sheet = kits[1].sheet
	local wrap = opts.wrap or sheet.wrap
	local keep = opts.keep or sheet.keep
	local slack = opts.slack or 0
	local stats = { candidates = 0, assembled = 0, kept = 0, reasons = {} }
	-- turret shapes depend on the choice and the hull's height, not on the engine: kits of one choice may share them
	local shared = opts.shared or {}
	shared.shapeLists = shared.shapeLists or {}
	local function Fail(why) stats.reasons[why] = (stats.reasons[why] or 0) + 1 end
	local candidates = {}
	for kitIndex, kit in ipairs(kits) do
		local lists = shared.shapeLists
		for frontIndex, front in ipairs(FrontVariants(kit)) do
			local height = Pack.HullHeight(kit, front)
			local key = string.format("%.4f", height)
			if not lists[key] then
				local shapes, shapeStats = Pack.TurretShapes(kit, height, 0)
				lists[key] = shapes
				if shared.yield then shared.yield() end
				for why, count in pairs(shapeStats.reasons) do stats.reasons["turret: " .. why] = (stats.reasons["turret: " .. why] or 0) + count end
			end
			for _, widen in ipairs({ false, true }) do
				for _, shape in ipairs(lists[key]) do
					local basket = shape.floorY and { radius = shape.radius, floorY = shape.floorY } or nil
					local hull, why = LayoutOf(kit, frontIndex, widen, basket)
					if shared.yield then shared.yield() end
					if hull then
						candidates[#candidates + 1] = { kitIndex = kitIndex, frontIndex = frontIndex, widen = widen, shape = shape, order = #candidates + 1,
							estimate = BoxCost(hull.inner, kit.needs.hull) + shape.cost }
					elseif why ~= "same" then
						Fail("hull: " .. tostring(why))
					end
				end
			end
		end
	end
	stats.candidates = #candidates
	table.sort(candidates, function(a, b)
		if a.estimate ~= b.estimate then return a.estimate < b.estimate end
		return a.order < b.order
	end)
	local assembled = {}
	-- The depression the choice asks for with the loader at full speed; where nothing has both, the depression with a slower
	-- loader, whose costs are divided by ACF's factor for it; where that is impossible too, the sheet's least depression, so that
	-- the brief still gets a vehicle (its arc.down says what its gun really reaches).
	for _, tier in ipairs({ { "down", false }, { "down", true }, { "least", false } }) do
		if #assembled > 0 then break end
		for _, candidate in ipairs(candidates) do
			local want = kits[candidate.kitIndex].arc[tier[1]]
			if shared.yield then shared.yield() end
			if not opts.exhaustive and #assembled >= keep then
				local cutoff = max(assembled[keep].cost, assembled[1].cost * (1 + slack))
				if candidate.estimate > cutoff + EPS then break end
			end
			local arrangement, why = Assemble(kits[candidate.kitIndex], candidate.frontIndex, candidate.widen, candidate.shape, want, tier[2])
			if arrangement then
				arrangement.order = candidate.order
				local at = #assembled + 1
				while at > 1 and (assembled[at - 1].cost > arrangement.cost or (assembled[at - 1].cost == arrangement.cost and assembled[at - 1].order > arrangement.order)) do at = at - 1 end
				table.insert(assembled, at, arrangement)
			else
				Fail("arrangement: " .. tostring(why))
			end
		end
	end
	stats.assembled = #assembled
	if #assembled == 0 then
		local reasons = {}
		for why, count in pairs(stats.reasons) do reasons[#reasons + 1] = why .. " x" .. count end
		table.sort(reasons)
		return nil, "no arrangement is feasible: " .. table.concat(reasons, "; "), stats
	end
	local kept = {}
	for index, arrangement in ipairs(assembled) do
		if opts.exhaustive or index <= keep or (slack > 0 and #kept < MAX_KEPT and arrangement.cost <= assembled[1].cost * (1 + slack) + EPS) then kept[#kept + 1] = arrangement end
	end
	local wrapped = {}
	stats.all = opts.exhaustive and {} or nil
	for _, arrangement in ipairs(kept) do
		local result, why = WrapArrangement(arrangement, wrap)
		if shared.yield then shared.yield() end
		if result then
			arrangement.wrapped = result
			wrapped[#wrapped + 1] = arrangement
			if stats.all then stats.all[#stats.all + 1] = result.cost end
		else
			Fail("wrap: " .. tostring(why))
		end
	end
	stats.kept = #kept
	if #wrapped == 0 then return nil, "no arrangement could be wrapped", stats end
	local function Ranked(a) return a.wrapped.cost / a.slow end
	table.sort(wrapped, function(a, b)
		if Ranked(a) ~= Ranked(b) then return Ranked(a) < Ranked(b) end
		return a.order < b.order
	end)
	stats.runnerUp = wrapped[2] and wrapped[2].wrapped.cost or nil
	local chosen = wrapped[1]
	if slack > 0 then
		local near = {}
		for _, arrangement in ipairs(wrapped) do
			if Ranked(arrangement) <= Ranked(wrapped[1]) * (1 + slack) + EPS then near[#near + 1] = arrangement end
		end
		chosen = near[floor(TW.Style.Rng(opts.seed or 0)() * #near) + 1]
	end
	return chosen, stats
end

---------------------------------------------------------------------------------------------------------------------
-- The design
---------------------------------------------------------------------------------------------------------------------

local WHEEL_MASS = 100 -- kg of a physical wheel (sv_chassis.lua WHEEL_MASS, which is not exported)
local WHEEL_TRACK_GAP_AND_WIDTH = 19 -- the running gear's width beyond the hull's half width (sv_chassis.lua TRACK_GAP + TRACK_WIDTH, not exported)
local SPROCKET_RADIUS = 10 -- the drawn sprocket and idler (sv_chassis.lua SPROCKET_RADIUS, not exported): the track's top and ends

-- The corners of a convex body's faces.
local function BodyCorners(body)
	local corners = {}
	for _, face in ipairs(body.faces) do
		for _, corner in ipairs(face.corners) do corners[#corners + 1] = corner end
	end
	return corners
end

-- The bounding box of a body.
local function BodyBounds(body)
	local x0, y0, z0, x1, y1, z1 = huge, huge, huge, -huge, -huge, -huge
	for _, corner in ipairs(BodyCorners(body)) do
		x0, y0, z0 = min(x0, corner.x), min(y0, corner.y), min(z0, corner.z)
		x1, y1, z1 = max(x1, corner.x), max(y1, corner.y), max(z1, corner.z)
	end
	return NewBox(x0, y0, z0, x1, y1, z1)
end

-- The centroid of a closed body (volume-weighted over the tetrahedra its faces make with the origin).
local function BodyCentroid(body)
	local volume, x, y, z = 0, 0, 0, 0
	for _, face in ipairs(body.faces) do
		local a = face.corners[1]
		for index = 2, #face.corners - 1 do
			local b, c = face.corners[index], face.corners[index + 1]
			local part = (a.x * (b.y * c.z - b.z * c.y) + a.y * (b.z * c.x - b.x * c.z) + a.z * (b.x * c.y - b.y * c.x)) / 6
			volume, x, y, z = volume + part, x + part * (a.x + b.x + c.x) / 4, y + part * (a.y + b.y + c.y) / 4, z + part * (a.z + b.z + c.z) / 4
		end
	end
	if abs(volume) < EPS then return Centre(BodyBounds(body)) end
	return { x = x / volume, y = y / volume, z = z / volume }
end

-- The overlap of a box with a clip box, or nil.
local function Clip(box, clip)
	local out = NewBox(max(box.min.x, clip.min.x), max(box.min.y, clip.min.y), max(box.min.z, clip.min.z),
		min(box.max.x, clip.max.x), min(box.max.y, clip.max.y), min(box.max.z, clip.max.z))
	if out.min.x >= out.max.x or out.min.y >= out.max.y or out.min.z >= out.max.z then return nil end
	return out
end

-- The share of a body's volume that boxes (clipped to `clip`) take.
local function FillShare(body, boxes, clip)
	local taken = 0
	for _, box in ipairs(boxes) do
		local inside = Clip(box, clip)
		if inside then taken = taken + Volume(inside) end
	end
	local volume = TW.Plates.Volume(body)
	return volume > 0 and taken / volume or 0
end

-- The centre of mass of a design along z as a share of the road wheel span from the first road wheel.
-- A closed RHA box (Plates.Convex) whose walls are as thick as makes it weigh kg as ACF weighs it (Pack.SlabKg), solid at most.
local function SteelBox(name, box, kg)
	local function Body(wall)
		local body = TW.Plates.Convex(name, {}, box)
		for _, face in ipairs(body.faces) do face.need = wall end
		return body
	end
	local low, high = 0, min(box.x1 - box.x0, box.y1 - box.y0, box.z1 - box.z0) / 2 * 0.999
	for _ = 1, 24 do -- a millionth of an inch
		local wall = (low + high) / 2
		if Pack.SlabKg(Body(wall), name) < kg then low = wall else high = wall end
		Breathe()
	end
	local body = Body(low)
	return body, Pack.SlabKg(body, name)
end

-- The track steel: one box a side round the track run (track wide, ground to the top of the idler, sprocket to idler), the pair
-- weighing kg. Returns { left, right } and their kg.
local function TrackArmour(hull, groundY, kg)
	local gear, running = hull.running.gear, hull.running
	local bodies, total = {}, 0
	for _, side in ipairs({ -1, 1 }) do
		local body, bodyKg = SteelBox(side > 0 and "track_right" or "track_left", { x0 = side * running.trackX - gear.trackWidth / 2,
			x1 = side * running.trackX + gear.trackWidth / 2, y0 = groundY, y1 = groundY + gear.idlerY - gear.ground + SPROCKET_RADIUS,
			z0 = gear.sprocketZ - SPROCKET_RADIUS, z1 = gear.idlerZ + SPROCKET_RADIUS }, kg / 2)
		bodies[#bodies + 1], total = body, total + bodyKg
	end
	return bodies, total
end

-- The powerpack's housing: one box round the engine and gearbox bringing the pack to perKw kilograms for each of kw, the
-- power the vehicle needs in game (so a larger engine fitted for packing adds only its own mass). Returns { body } and its kg.
local function BayArmour(engine, gearbox, kw, perKw)
	local a, b = engine.box, gearbox.box
	local body, kg = SteelBox("powerpack", { x0 = min(a.min.x, b.min.x), x1 = max(a.max.x, b.max.x), y0 = min(a.min.y, b.min.y),
		y1 = max(a.max.y, b.max.y), z0 = min(a.min.z, b.min.z), z1 = max(a.max.z, b.max.z) },
		max(0, perKw * kw - engine.mass - gearbox.mass))
	return { body }, kg
end

local function BalanceShare(design)
	local weight, moment = 0, 0
	local function Add(mass, z) weight, moment = weight + mass, moment + mass * z end
	for _, part in ipairs(design.parts) do Add(part.mass, Centre(part.box).z) end
	-- armour where its slabs are (thick front plates forward), not at the middle of the volume it wraps
	Add(design.mass.hull, (Pack.ArmourCentroid(design.hull.shell, "hull") or BodyCentroid(design.hull.wrap)).z)
	Add(design.mass.turretArmour, (Pack.ArmourCentroid(design.turret.shell, "turret") or BodyCentroid(design.turret.wrap)).z)
	Add(design.turret.ring.mass, design.turret.ring.pos.z)
	Add(design.turret.trunnion.mass, design.turret.trunnion.pos.z)
	for _, wheel in ipairs(design.wheels) do Add(WHEEL_MASS, wheel.z) end
	for _, body in ipairs(design.bayArmour) do Add(Pack.SlabKg(body, body.name), (Pack.ArmourCentroid(body, body.name) or BodyCentroid(body)).z) end
	for _, body in ipairs(design.trackArmour) do Add(Pack.SlabKg(body, body.name), (Pack.ArmourCentroid(body, body.name) or BodyCentroid(body)).z) end
	Add(TW.Chassis.PLATE_MASS_MAX, (design.hull.inner.min.z + design.hull.inner.max.z) / 2)
	local first, last = design.wheels[1].z, design.wheels[1].z
	for _, wheel in ipairs(design.wheels) do first, last = min(first, wheel.z), max(last, wheel.z) end
	return (moment / weight - first) / (last - first)
end

local function ArrangementKey(arrangement)
	local variant = arrangement.shape.variant
	local group, front = variant.group, arrangement.front
	local fields = { arrangement.kit.entry.id, front.kind .. (front.place and (":" .. front.place) or (front.pattern and (":" .. front.pattern) or "")), arrangement.widen and "wide" or "natural",
		"pivot " .. group.pivotShare, "ring " .. variant.ring }
	if group.option then fields[#fields + 1] = string.format("cassette %dx%dx%d %s", group.option.stacks, group.option.width, group.option.height, group.place) end
	local carousel = variant.carousel
	if carousel then fields[#fields + 1] = string.format("carousel %dx%dx%d %s", carousel.along, carousel.across, carousel.high, carousel.facing) end
	if variant.crew then fields[#fields + 1] = "crew " .. variant.crew.patternIndex end
	return table.concat(fields, " | ")
end

-- A finished design table from the arrangement the search chose.
local function BuildDesign(choice, pick, arrangement, stats, passes, tonnes)
	local kit, sheet = arrangement.kit, arrangement.kit.sheet
	local needs, hull, turret = kit.needs, arrangement.hull, arrangement.turret
	local wrapped = arrangement.wrapped
	Breathe()
	local hullShell = TW.Form.Shell(wrapped.hull, needs.hull)
	Breathe()
	local turretShell = TW.Form.Shell(wrapped.turret, needs.turret)
	Breathe()
	local parts, byName = {}, {}
	for _, list in ipairs({ hull.parts, turret.parts }) do
		for _, part in ipairs(list) do
			parts[#parts + 1] = part
			byName[part.name] = part
		end
	end
	local design = { choice = choice, pick = pick, tonnes = tonnes, passes = passes, sheet = sheet, kit = kit, parts = parts, byName = byName, voids = turret.voids }
	design.hull = { inner = hull.inner, boxes = HullBoxes(arrangement), wrap = wrapped.hull, shell = hullShell, need = needs.hull, stations = hull.stations,
		pad = hull.pad, H = hull.H, W = hull.W, basket = hull.basket, ringZ = hull.ringZ, running = hull.running }
	design.turret = { inner = turret.inner, boxes = turret.boxes, wrap = wrapped.turret, shell = turretShell, need = needs.turret, deck = turret.deck, rate = turret.rate, ring = turret.ring,
		trunnion = turret.trunnion, arc = { up = kit.arc.up, down = arrangement.depression }, basket = turret.basket, pivot = turret.pivot, breech = turret.breech,
		rise = turret.rise, load = turret.load }
	local variant = arrangement.shape.variant
	design.arrangement = { engine = kit.entry.id, front = arrangement.front.kind, place = arrangement.front.place, pattern = arrangement.front.pattern, widen = arrangement.widen,
		pivot = variant.group.pivotShare, ring = variant.ring, cassette = variant.group.option, cassettePlace = variant.group.place, carousel = variant.carousel, crew = variant.crew and variant.crew.patternIndex or nil }
	design.key = ArrangementKey(arrangement)
	design.score = { cost = wrapped.cost, box = arrangement.cost, tried = stats.candidates, kept = stats.kept, assembled = stats.assembled, runnerUp = stats.runnerUp }
	-- mass: armour of the slabs cut from each shell (of the wrap when a shell did not form), parts (fuel by the designer's
	-- kilograms), the two turret drives, wheels and the baseplate
	local hullArmour = hullShell and Pack.SlabKg(hullShell, "hull") or ArmourKg(wrapped.hullInfo.cost)
	local turretArmour = turretShell and Pack.SlabKg(turretShell, "turret") or ArmourKg(wrapped.turretInfo.cost)
	local _, fuelKg = TW.Designer.Fuel(pick)
	local partMass = 0
	for _, part in ipairs(parts) do if part.kind ~= "fuel" then partMass = partMass + part.mass end end
	partMass = partMass + fuelKg
	-- the ring was sized on an estimate of the armour: the slabs as cut may weigh more than it carries
	local ringDrive = Find(Toolkit().turret.drives, "Horizontal")
	local ringKg = turret.load.ring - turret.load.armour + turretArmour
	if Pack.DriveLoad(ringDrive, design.turret.ring.size) < ringKg then
		local ring = {}
		for key, value in pairs(design.turret.ring) do ring[key] = value end
		ring.size = Pack.DriveSize(ringDrive, ring.size, ringKg) or ring.size
		ring.mass = Pack.DriveMass(ringDrive, ring.size)
		design.turret.ring = ring
		-- a larger ring has more teeth: its motor takes more to keep its speed (its size, mass and box do not change)
		for index, part in ipairs(design.parts) do
			if part.name == "ringMotor" then
				local motor = Find(Toolkit().turret.motors, part.acf.type or "Electric")
				local _, teeth = Pack.RingMotor(ringDrive, motor, ring.size, turret.load.ring, turret.rate)
				if teeth then
					local regeared, acf = {}, {}
					for key, value in pairs(part) do regeared[key] = value end
					for key, value in pairs(part.acf) do acf[key] = value end
					acf.teeth, regeared.acf = teeth, acf
					design.parts[index], design.byName[part.name] = regeared, regeared
				end
			end
		end
	end
	local drives = design.turret.ring.mass + turret.trunnion.mass
	local bayArmour, bay = BayArmour(byName.engine, byName.gearbox, choice.power * tonnes / Toolkit().globals.KwToHp, sheet.powerpackKgPerKw)
	local rest = hullArmour + turretArmour + partMass + drives + TW.Chassis.PLATE_MASS_MAX + bay
	local wheels = WheelPoints(kit, hull)
	local trackArmour, track = TrackArmour(hull, wheels[1].y - TW.Chassis.WHEEL_RADIUS, max(0, sheet.runningShare * rest / (1 - sheet.runningShare) - 4 * WHEEL_MASS))
	local total = rest + 4 * WHEEL_MASS + track
	design.trackArmour, design.bayArmour = trackArmour, bayArmour
	design.mass = { hull = hullArmour, turretArmour = turretArmour, parts = partMass, drives = drives, track = track, bay = bay, total = total,
		turret = turret.load.ring - turret.load.armour + turretArmour, gun = turret.load.gun }
	design.fill = { hull = FillShare(wrapped.hull, (function()
		local boxes = {}
		for _, part in ipairs(hull.parts) do boxes[#boxes + 1] = part.box end
		return boxes
	end)(), hull.inner), turret = FillShare(wrapped.turret, (function()
		local boxes = {}
		for _, part in ipairs(turret.parts) do boxes[#boxes + 1] = part.cover and part.cover[1] and Bounds(part.cover) or part.box end
		for _, void in ipairs(turret.voids) do boxes[#boxes + 1] = Bounds(void.sweep) end
		return boxes
	end)(), NewBox(turret.inner.min.x, turret.deck, turret.inner.min.z, turret.inner.max.x, turret.inner.max.y, turret.inner.max.z)) }
	-- wheels (four: the first and last road wheel each side) and the links to them
	design.wheels = wheels
	local engine, gearbox = byName.engine, byName.gearbox
	design.links = { engine = Pack.LinkAngle(WorldPort(engine, kit.enginePort), WorldPort(gearbox, kit.gearbox.ports.input)), wheels = WheelLinks(kit, gearbox, design.wheels) }
	-- reload
	design.reload = { crew = {} }
	local breech = turret.breech
	if kit.manual then
		local sum = 0
		for _, part in ipairs(turret.parts) do
			if part.role == "Loader" then
				local scan = WorldPoint(part, part.scan)
				local nearest, farthest = huge, 0
				for _, other in ipairs(parts) do
					if other.kind == "ammo" and other.acf.stage == 1 then
						local distance = Distance(scan, other.origin)
						nearest, farthest = min(nearest, distance), max(farthest, distance)
					end
				end
				local d1 = Distance(scan, breech)
				design.reload.crew[part.name] = { d1 = d1, d2 = nearest, farthest = farthest }
				sum = sum + Normalize(d1 + nearest, 300, sheet.reach) * part.ergo
			end
		end
		design.reload.manual = sum
	elseif kit.auto then
		local loader = byName.autoloader
		local gap = breech.z - loader.box.max.z
		design.reload.auto = Normalize(gap, 1000, sheet.loaderGap) -- ACF's horizontal score (AutoloaderWorstDistHorizontal, BestDistHorizontal)
	end
	-- fuel and ammunition
	local fuelPlaced, ammoPlaced, ready = 0, 0, 0
	for _, part in ipairs(parts) do
		if part.kind == "fuel" then fuelPlaced = fuelPlaced + part.acf.litres end
		if part.kind == "ammo" then
			ammoPlaced = ammoPlaced + part.acf.rounds
			if part.acf.stage == 1 then ready = ready + part.acf.rounds end
		end
	end
	design.fuel = { asked = kit.fuel.litres, placed = fuelPlaced }
	design.ammo = { asked = choice.ammo.count, placed = ammoPlaced, ready = ready }
	Breathe()
	design.balance = BalanceShare(design)
	Breathe()
	design.problems = Pack.Check(design)
	return design
end

--- A design for a choice: Pack.Design(choice, opts) -> design | nil, reason. choice is Designer.Choose's result; opts = { sheet (default
--- Pack.SHEETS.tank), tonnes (the first mass guess, default the choice's, else Designer.FIRST_PASS_TONNES), slack (share of cost, default 0), seed,
--- wrap = { budget, gain }, gyro (default true) }. Each pass takes the engine Designer.Engine gives for the mass guess (one engine
--- only) and its runners-up, searches (Pack.Best) and takes the design's mass as the next guess, until the mass moves less than half a
--- tonne or Designer.PASSES passes are done. Slack is spent once the mass has settled: the passes search strictly, then one search at the
--- settled mass may take any arrangement within the slack, so a looser pick never drags the mass (and the engine) away. The design holds parts, byName, voids, hull, turret, arrangement, key, score, mass, fill, wheels, links, reload, fuel, ammo and problems (Pack.Check's result);
--- design.converged says whether the mass settled.
function Pack.Design(choice, opts)
	opts = opts or {}
	local sheet = opts.sheet or Pack.SHEETS.tank
	local designer = TW.Designer
	local tonnes = opts.tonnes or choice.tonnes or designer.FIRST_PASS_TONNES
	local kits, design, shared = {}, nil, {}
	shared.yield = opts.yield
	DesignYield = opts.yield
	local last
	for pass = 1, designer.PASSES do
		if opts.yield then opts.yield() end
		local pick, others = designer.Engine(choice, tonnes, function(_, count) return count == 1 end)
		if not pick then return nil, others end
		local candidates, list, why = { pick }, {}, nil
		for _, other in ipairs(others or {}) do candidates[#candidates + 1] = other end
		for _, candidate in ipairs(candidates) do
			local key = candidate.entry.id .. "|" .. candidate.kw
			if kits[key] == nil then
				local kit, reason = Pack.Parts(choice, candidate, sheet, { gyro = opts.gyro })
				kits[key] = kit or false
				if opts.yield then opts.yield() end
				if not kit then why = reason end
			end
			if kits[key] then list[#list + 1] = kits[key] end
		end
		if #list == 0 then return nil, why or "no engine kit" end
		local arrangement, stats, extra = Pack.Best(list, { seed = opts.seed, wrap = opts.wrap, shared = shared })
		if not arrangement then return nil, stats, extra end
		design = BuildDesign(choice, arrangement.kit.pick, arrangement, stats, pass, tonnes)
		last = { list = list, pass = pass, tonnes = tonnes }
		local newTonnes = design.mass.total / 1000
		local settled = abs(newTonnes - tonnes) < 0.5
		design.guess, design.tonnes, design.converged = tonnes, newTonnes, settled
		tonnes = newTonnes
		if settled then break end
	end
	if design and opts.slack and opts.slack > 0 then
		local arrangement, stats = Pack.Best(last.list, { slack = opts.slack, seed = opts.seed, wrap = opts.wrap, shared = shared })
		if arrangement then
			local strict = design
			design = BuildDesign(choice, arrangement.kit.pick, arrangement, stats, last.pass, last.tonnes)
			design.guess, design.tonnes, design.converged = strict.guess, design.mass.total / 1000, strict.converged
		end
	end
	return design
end

---------------------------------------------------------------------------------------------------------------------
-- The check
---------------------------------------------------------------------------------------------------------------------
-- Written apart from the construction code: it reads only the design's table and plain geometry, so a mistake in the builder shows up
-- here.

local INSIDE_TOLERANCE = 1e-4 -- inches a corner may lie outside a wrap's plane (the wrap is built from floating point planes)

local function Overlaps(a, b)
	return min(a.max.x, b.max.x) - max(a.min.x, b.min.x) > EPS and min(a.max.y, b.max.y) - max(a.min.y, b.min.y) > EPS
		and min(a.max.z, b.max.z) - max(a.min.z, b.min.z) > EPS
end

local function CornersOfBox(box)
	local corners = {}
	for _, x in ipairs({ box.min.x, box.max.x }) do
		for _, y in ipairs({ box.min.y, box.max.y }) do
			for _, z in ipairs({ box.min.z, box.max.z }) do corners[#corners + 1] = { x = x, y = y, z = z } end
		end
	end
	return corners
end

-- Whether a point is inside a convex body, give or take a tolerance (every face's plane has it on or behind it).
local function InBody(body, point)
	for _, face in ipairs(body.faces) do
		local corner, normal = face.corners[1], face.normal
		if (point.x - corner.x) * normal.x + (point.y - corner.y) * normal.y + (point.z - corner.z) * normal.z > INSIDE_TOLERANCE then return false end
	end
	return true
end

local function BoxInBody(body, box)
	for _, corner in ipairs(CornersOfBox(box)) do
		if not InBody(body, corner) then return false end
	end
	return true
end

local function ShapesOf(part) return part.sweep or { part.box } end

--- The problems of a design: { { rule, a, b, value, warn }, ... }, empty when it is legal. Rules: overlap, void, hull (a part outside the
--- hull's wrap, inside the basket or above H), turret (a box outside the turret's wrap), limits (ACF's size limits), link, wheel, reach,
--- sight, scan, mount, depression, steering, balance (warn), driver, screen, passengers (as many seats as asked), exit (the
--- way from the seats to the rear wall is clear), fuel, ammo, stack (fuel above ammunition), names.
function Pack.Check(design)
	local problems = {}
	local function Problem(rule, a, b, value, warn) problems[#problems + 1] = { rule = rule, a = a, b = b, value = value, warn = warn or nil } end
	local sheet, kit = design.sheet, design.kit
	local globals, catalogue = Toolkit().globals, Toolkit()
	local parts = design.parts
	-- names
	local seen = {}
	for _, part in ipairs(parts) do
		if seen[part.name] then Problem("names", part.name) end
		seen[part.name] = true
	end
	-- overlap: ACF tests collision shapes; swept boxes stand for a gun mount's parts at every elevation
	for index = 1, #parts do
		for other = index + 1, #parts do
			local a, b = parts[index], parts[other]
			local hit = false
			if a.mount == "gun" and b.mount == "gun" then
				hit = Overlaps(a.box, b.box)
			else
				for _, boxA in ipairs(ShapesOf(a)) do
					for _, boxB in ipairs(ShapesOf(b)) do
						if Overlaps(boxA, boxB) then hit = true end
					end
				end
			end
			if hit then Problem("overlap", a.name, b.name) end
		end
	end
	-- voids: nothing but the part they belong to enters
	for _, void in ipairs(design.voids) do
		for _, part in ipairs(parts) do
			if part.name ~= void.of then
				for _, box in ipairs(ShapesOf(part)) do
					for _, voidBox in ipairs(void.sweep) do
						if Overlaps(box, voidBox) then Problem("void", void.name, part.name) end
					end
				end
			end
		end
	end
	-- the hull's parts: inside its wrap, under H, outside the basket
	local hull, turret = design.hull, design.turret
	for _, part in ipairs(parts) do
		if part.mount == "hull" then
			if not BoxInBody(hull.wrap, part.box) then Problem("hull", part.name, "wrap") end
			if part.box.max.y > hull.H + EPS then Problem("hull", part.name, "above H", part.box.max.y - hull.H) end
			if turret.basket and Overlaps(part.box, turret.basket) then Problem("hull", part.name, "basket") end
		end
	end
	-- the turret: what it covers lies inside its wrap
	local function Covered(name, box)
		if box.max.y <= turret.deck + EPS then return end
		local clipped = NewBox(box.min.x, max(box.min.y, turret.deck), box.min.z, box.max.x, box.max.y, box.max.z)
		if not BoxInBody(turret.wrap, clipped) then Problem("turret", name, "wrap") end
	end
	for _, part in ipairs(parts) do
		if part.mount ~= "hull" then
			for _, box in ipairs(part.cover or ShapesOf(part)) do Covered(part.name, box) end
		end
	end
	for _, void in ipairs(design.voids) do
		for _, box in ipairs(void.sweep) do Covered(void.name, box) end
	end
	-- the clipped test above passes a box that ends between the hull's roof and the deck; every corner of a part other than the gun
	-- must lie inside one of the two wraps
	for _, part in ipairs(parts) do
		if part.mount ~= "hull" and part.kind ~= "gun" then
			for _, corner in ipairs(CornersOfBox(part.box)) do
				if not InBody(turret.wrap, corner) and not InBody(hull.wrap, corner) then
					Problem("turret", part.name, "outside both wraps")
					break
				end
			end
		end
	end
	-- ACF's size limits
	local round = Pack.Round(kit.gunEntry, design.choice.gun.caliber)
	for _, part in ipairs(parts) do
		local acf = part.acf
		if part.kind == "fuel" then
			for _, side in ipairs({ acf.x, acf.y, acf.z }) do
				if side ~= floor(side) or side < catalogue.containers.ContainerMinSize or side > catalogue.containers.ContainerMaxSize then Problem("limits", part.name, "fuel side", side) end
			end
		elseif part.kind == "ammo" then
			local size, rounds
			if acf.shape == "Box" then size, rounds = Pack.BoxCrate(round, acf.x, acf.y, acf.z) else size, rounds = Pack.CassetteCrate(round, acf.x, acf.y, acf.z) end
			if not Pack.CrateLegal(size) then Problem("limits", part.name, "crate", size[1]) end
			if rounds < acf.rounds then Problem("limits", part.name, "rounds", rounds) end
		elseif part.kind == "autoloader" then
			if acf.caliber < globals.MinAutoloaderCaliber or acf.caliber > globals.MaxAutoloaderCaliber or acf.length < globals.MinAutoloaderLength or acf.length > globals.MaxAutoloaderLength
				or acf.caliber < round.caseMm - EPS or acf.length < round.lengthCm - EPS then Problem("limits", part.name, "autoloader") end
		elseif part.kind == "motor" then
			local motor = Find(catalogue.turret.motors, part.acf.type or "Electric")
			if acf.size < motor.ScaleLimit.Min or acf.size > motor.ScaleLimit.Max then Problem("limits", part.name, "motor", acf.size) end
		end
	end
	local drives = catalogue.turret.drives
	local ringDrive, trunnionDrive = Find(drives, "Horizontal"), Find(drives, "Vertical")
	local ring, trunnion = turret.ring, turret.trunnion
	if ring.size < ringDrive.Size.Min or ring.size > ringDrive.Size.Max or Pack.DriveLoad(ringDrive, ring.size) < design.mass.turret - EPS then Problem("limits", "ring", "size", ring.size) end
	if turret.basket and ring.size < turret.basket.max.x * 2 - 1e-6 then Problem("limits", "ring", "basket", ring.size) end
	for _, part in ipairs(design.parts) do
		if part.name == "ringMotor" then
			local motor = Find(catalogue.turret.motors, part.acf.type or "Electric")
			local rate = Pack.SlewRate(ringDrive, motor, ring.size, design.mass.turret, ring.size / 2, part.acf.size, part.acf.teeth)
			if rate < turret.rate then Problem("traverse", part.name, "rate", rate) end
		end
	end
	if trunnion.size < trunnionDrive.Size.Min or trunnion.size > trunnionDrive.Size.Max or Pack.DriveLoad(trunnionDrive, trunnion.size) < design.mass.gun - EPS then Problem("limits", "trunnion", "size", trunnion.size) end
	-- links
	local engine, gearbox = design.byName.engine, design.byName.gearbox
	local function Link(angle, length, name)
		if angle > WARN_ANGLE + EPS then Problem("link", name, nil, angle) end
		if length > LINK_DISTANCE + EPS then Problem("link", name, "length", length) end
	end
	local enginePort, input = WorldPort(engine, kit.enginePort), WorldPort(gearbox, kit.gearbox.ports.input)
	local angle = Pack.LinkAngle(enginePort, input)
	Link(angle, Distance(enginePort.pos, input.pos), "engine")
	for index, wheel in ipairs(design.wheels) do
		local value = design.links.wheels[index]
		local best
		for _, key in ipairs({ "left", "right" }) do
			local port = WorldPort(gearbox, kit.gearbox.ports[key])
			if (wheel.x > 0) == (port.dir.x > 0) then best = { value = Pack.WheelAngle(port, wheel), length = Distance(port.pos, wheel) } end
		end
		if best then
			if best.value > BREAK_ANGLE + EPS then Problem("wheel", "wheel" .. index, nil, best.value)
			elseif best.value > WARN_ANGLE + EPS then Problem("wheel", "wheel" .. index, nil, best.value, true) end
			if best.length > LINK_DISTANCE + EPS then Problem("wheel", "wheel" .. index, "length", best.length) end
		end
		if value == nil then Problem("wheel", "wheel" .. index, "no link") end
	end
	-- the crew: scan points, lines to the breech, reach, facing
	for _, part in ipairs(parts) do
		if part.kind == "crew" then
			if part.facing ~= "right" then Problem("driver", part.name, "facing", part.facing) end
			local scan = WorldPoint(part, part.scan)
			if part.mount == "turret" and scan.y < turret.deck - EPS then Problem("scan", part.name, nil, scan.y) end
			if kit.manual and part.mount == "turret" then
				for _, other in ipairs(parts) do
					if other ~= part and other.kind ~= "gun" and SegmentHits(scan, turret.breech, other.box) then Problem("sight", part.name, other.name) end
				end
			end
		end
	end
	if kit.manual then
		for _, part in ipairs(parts) do
			if part.role == "Loader" then
				local scan = WorldPoint(part, part.scan)
				local nearest = huge
				for _, other in ipairs(parts) do
					if other.kind == "ammo" and other.acf.stage == 1 then nearest = min(nearest, Distance(scan, other.origin)) end
				end
				if Distance(scan, turret.breech) + nearest >= sheet.reachMost then Problem("reach", part.name, nil, Distance(scan, turret.breech) + nearest) end
			end
		end
	end
	-- passengers: as many as asked, and an aisle's width clear from the foremost seat back to the rear wall
	local seated, foremost, top = 0, -huge, 0
	for _, part in ipairs(parts) do
		if part.kind == "passenger" then seated, foremost, top = seated + 1, max(foremost, part.box.max.z), max(top, part.box.max.y) end
	end
	if seated ~= kit.passengers then Problem("passengers", nil, nil, seated) end
	if seated > 0 then
		local way = NewBox(-kit.aisle / 2, 0, hull.inner.min.z, kit.aisle / 2, top, foremost)
		for _, part in ipairs(parts) do
			for _, box in ipairs(ShapesOf(part)) do
				if Overlaps(way, box) then Problem("exit", part.name) break end
			end
		end
	end
	-- the gun mount
	if kit.auto then
		for _, name in ipairs({ "autoloader", "cassette" }) do
			if not design.byName[name] or design.byName[name].mount ~= "turret" then Problem("mount", name) end
		end
	end
	if turret.arc.down < kit.arc.least - EPS then Problem("depression", nil, nil, turret.arc.down) end
	-- a hull gunner needs a screen within the cone and the link distance
	local gunner = design.byName.gunner
	if gunner and gunner.mount == "hull" then
		local screen = design.byName.screen
		if not screen then
			Problem("screen", "gunner", "missing")
		else
			local scan = WorldPoint(gunner, gunner.scan)
			local dx, dy, dz = screen.origin.x - scan.x, screen.origin.y - scan.y, screen.origin.z - scan.z
			local length = sqrt(dx * dx + dy * dy + dz * dz)
			if length > LINK_DISTANCE + EPS then Problem("screen", "gunner", "distance", length) end
			if length > EPS and dz < math.cos(rad(sheet.screen.cone)) * length - EPS then Problem("screen", "gunner", "cone", deg(acos(max(-1, min(1, dz / length))))) end
		end
	end
	-- fuel and rounds placed, and no fuel over ammunition
	if design.fuel.placed < design.fuel.asked - EPS then Problem("fuel", nil, nil, design.fuel.placed - design.fuel.asked) end
	if design.ammo.placed < design.ammo.asked - EPS then Problem("ammo", nil, nil, design.ammo.placed - design.ammo.asked) end
	for _, tank in ipairs(parts) do
		if tank.kind == "fuel" then
			for _, crate in ipairs(parts) do
				if crate.kind == "ammo" and crate.mount == "hull" and tank.box.min.y >= crate.box.max.y - EPS
					and min(tank.box.max.x, crate.box.max.x) - max(tank.box.min.x, crate.box.min.x) > EPS and min(tank.box.max.z, crate.box.max.z) - max(tank.box.min.z, crate.box.min.z) > EPS then
					Problem("stack", tank.name, crate.name)
				end
			end
		end
	end
	-- steering and balance, measured on the outer hull
	local bounds = BodyBounds(hull.shell)
	local half = max(abs(bounds.min.x), abs(bounds.max.x))
	local gear = TW.Chassis.RunningGear({ z0 = bounds.min.z, z1 = bounds.max.z, lowW = half, W = half + WHEEL_TRACK_GAP_AND_WIDTH, bigWheels = false }, 6)
	local ratio = (gear.roadZ[#gear.roadZ] - gear.roadZ[1]) / (2 * gear.trackX)
	if ratio < sheet.steer.low - 1e-6 or ratio > sheet.steer.high + 1e-6 then Problem("steering", nil, nil, ratio) end
	local balance = BalanceShare(design)
	if balance < sheet.balance.low or balance > sheet.balance.high then Problem("balance", nil, nil, balance, true) end
	return problems
end
