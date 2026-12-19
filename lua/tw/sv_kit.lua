-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Kit (VEHICLE_GEN.md G8, step 5): the look's detail, after the style prototype (dev/prototypes/tank_style_generator.html):
-- the gun, the side skirts and the fittings (hatches, sights, lights, stowage, tools ...), built from boxes and cylinders.
-- Each fitting is placed by the mount validator (sv_mount.lua) against the real plates, so it sits on the armour it is
-- fixed to and turns with that part. Pure Lua: Kit.Bodies returns bodies { name, part, paint, faces } in the generator's
-- frame (x right, y up, z forward), which sv_look.lua draws next to the plates.
TW = TW or {}
local Kit = {}
TW.Kit = Kit

local sin, cos, pi, abs, max, min, floor, sqrt = math.sin, math.cos, math.pi, math.abs, math.max, math.min, math.floor, math.sqrt

local SIDES = 10 -- a cylinder's sides
local DOWN, BACK_TO_FRONT, FRONT_TO_BACK = { x = 0, y = -1, z = 0 }, { x = 0, y = 0, z = 1 }, { x = 0, y = 0, z = -1 }
local FAR = 400 -- rays start this far out
-- Engine deck grilles: louvres over the powerpack, sized from the hull (most of a real engine deck is grilles)
local GRILLE_WIDTH, GRILLE_LENGTH, GRILLE_LENGTH_MAX, GRILLE_SLAT = 0.6, 0.14, 44, 4.4
-- Eastern fender stowage: a row of boxes and fuel tanks on each upper hull side, above the tracks
local FENDER_PIECES, FENDER_LENGTH, FENDER_HEIGHT, FENDER_DEPTH = 4, 24, 10, 7
-- the mantlet block: how far it stands out of the turret face, its front chamfer, and the collar round the barrel root
local MANTLET_DEPTH, MANTLET_CHAMFER, COLLAR_LENGTH, COLLAR_WIDTH = 14, 2.5, 9, 1.8
-- the barrel: a thicker breech end (its share of the length and width) and the thermal sleeve's clamp bands
-- a western turret's side stowage bin: lengths along the side to try, how far it stands out, height as a share of the turret's
local SIDE_BIN_LENGTHS, SIDE_BIN_DEPTH, SIDE_BIN_HEIGHT = { 40, 28 }, 6, 0.42 -- the longest that fits
-- an SPG's travel lock: tried this far behind the nose, its cradle this far under the barrel's centre (just clear of the
-- gun's keep-out band), and the shortest and tallest posts worth drawing
local LOCK_BACKS, LOCK_GAP, LOCK_MIN, LOCK_MAX, LOCK_SLOPE = { 40, 52, 30 }, 5.5, 8, 60, 0.9 -- slope: least upward normal
-- a howitzer's double-baffle muzzle brake: baffle width (of the barrel radius) and thickness, the core's length
local BAFFLE_WIDTH, BAFFLE_THICK, BRAKE_LENGTH = 1.85, 4, 14
-- an early tank gun's T-shaped blast deflector: its length and its span across (of the barrel radius)
local DEFLECTOR_LENGTH, DEFLECTOR_SPAN = 10, 3.4
-- a front-engine vehicle's rear door: width, height, how far its centre sits under the hull roof, and where across to try
local DOOR_WIDTH, DOOR_HEIGHT, DOOR_DROP, DOOR_XS = 30, 24, 22, { 0, 16, -16 }
local RAMP_WIDTH, RAMP_HEIGHT = 46, 30 -- an infantry carrier's troop ramp, centred, tried before the door
-- an eastern glacis splash guard: a low V ridge, point forward; each arm's length and its angle off straight ahead
local SPLASH_ARM, SPLASH_ANGLE = 26, 0.62
-- a rear-engine western tank's exhaust louvres on the rear plate: width, height, slat pitch, how far under the hull
-- roof and how far out (of the hull's half-width) each sits
local REACH_MARGIN = 6
local TROOP_HATCH_W, TROOP_HATCH_D, TROOP_HATCH_OUT, TROOP_HATCH_BACKS = 16, 20, 0.3, { 30, 38, 22, 46 }
local PORT_BACKS, PORT_HEIGHTS = { 22, 40, 58 }, { 16, 20, 12, 8 }
local EXHAUST_LENGTH, EXHAUST_HEIGHT, EXHAUST_UPS = 12, 8, { 17, 7 }
local VANE_SHARE, VANE_DEPTH, VANE_BACKS = 0.7, 12, { 8, 10, 12, 14, 6 }
-- blow-off panels over a bustle magazine (Abrams, Leopard 2): a pair on the turret roof's rear, width x depth, each
-- sought across (shares of the ring's radius, outermost first) and back from the turret's rear edge
local BLOWOFF_W, BLOWOFF_D, BLOWOFF_ACROSS, BLOWOFF_BACKS = 16, 16, { 0.42, 0.32, 0.24 }, { 10, 13, 16, 20, 24, 28, 32, 38 }
local VENT_RADIUS, VENT_SPOTS = 4.5, { { 0, 14 }, { -0.35, 14 }, { 0.35, 14 }, { 0, 24 }, { -0.35, 24 } }
local SNORKEL_LENGTH, SNORKEL_RADIUS, SNORKEL_HEIGHTS = 44, 2.6, { 0.88, 0.14, 0.94, 0.08, 0.8, 0.22 }
local AMMO_DOOR_WIDTH, AMMO_DOOR_HEIGHT, AMMO_DOOR_HEIGHTS = 20, 16, { 0.5, 0.42, 0.58 }
local VISION_INSET, VISION_START, VISION_PITCH, VISION_CLEAR = 7, 14, 16, 6
local BLADE_SHARE, BLADE_HEIGHT, BLADE_DROPS = 0.7, 5, { 6, 9, 12 }
local DAZZLER_OUTS, DAZZLER_HEIGHT = { 9, 14, 19 }, 0.5
local LWR_BACKS, LWR_HEIGHT = { 14, 22, 30 }, 0.62
local APS_BACKS, APS_OUTS = { 14, 22, 30 }, { 0.78, 0.88 } -- the launchers' spots in from the turret's back, out of its half-width
local ARENA_MAST, ARENA_MAST_BACKS, ARENA_CELLS = 10, { 16, 24, 32 }, { 6, 4, 3 } -- the eastern radar's mast and spots, cells a row
local ARENA_CELL_HEIGHTS, ARENA_CELL_BACKS = { 0.5, 0.3, 0.7 }, { 30, 40, 50 } -- the cell rows' spots up the flank, in from its front
-- the gun's depression: at most this, checked all round in steps, the barrel's radius below
-- its axis, and how far ahead of the pivot the barrel starts
local DEPRESSION_MAX, DEPRESSION_STEP, BARREL_CLEARANCE, BARREL_ROOT = 10, 5, 3, 4
local RAISE_MOST = -30 -- degrees up: the most a blocked gun is asked to lift before the design is hopeless
local APS_PANEL_INSETS, APS_PANEL_HEIGHTS = { 14, 24, 34, 46 }, { 0.5, 0.75, 0.3 } -- the radar panels' spots in from the turret's ends, up its side
local PHONE_OUTS, PHONE_DROP = { 0.82, 0.72, 0.9 }, 12
local SCOPE_AHEAD = { 14, 20, 26, 32 } -- the driver's periscopes ahead of the driver's seat, nearest first
local CABLE_BACKS = { 18, 38 } -- the tow cable's other places behind the nose when the periscopes hold its first
local PHONE_FENDER_BACK = 6 -- on a shape with fenders: the phone's centre ahead of the right fender's back end
local EYE_SHARES, EYE_INSET = { 0.78, 0.66, 0.54, 0.54, 0.42 }, { 8, 12, 16, 24, 24 }
local LOUVRE_WIDTH, LOUVRE_HEIGHT, LOUVRE_SLAT, LOUVRE_DROP, LOUVRE_OUT = 26, 14, 3.2, 18, 0.5
local COAX_RADIUS, COAX_LENGTH, COAX_PORT, COAX_GAP = 0.6, 7, 3.2, 0.5
local BREECH_SHARE, BREECH_WIDTH, SLEEVE_BANDS, BAND_WIDTH = 0.3, 1.16, { 0.24, 0.68 }, 1.12
local EAST_SLEEVE_BANDS = { 0.22, 0.6, 0.72, 0.84 } -- the 125 mm sleeve comes in more, shorter segments
local INSIDE_TOLERANCE = 1e-4

local function V(x, y, z) return { x = x, y = y, z = z } end
local function Sub(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end
local function Add(a, b, s) return V(a.x + b.x * s, a.y + b.y * s, a.z + b.z * s) end
local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Cross(a, b) return V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end

-- Solids ---------------------------------------------------------------------------------------------------------------
-- A builder draws into a frame (origin; x across, y out of the surface, z along) and appends bodies to its list.

local IDENTITY = { origin = V(0, 0, 0), x = V(1, 0, 0), y = V(0, 1, 0), z = V(0, 0, 1) }

local function ToWorld(frame, p)
	local o, fx, fy, fz = frame.origin, frame.x, frame.y, frame.z
	return V(o.x + fx.x * p.x + fy.x * p.y + fz.x * p.z, o.y + fx.y * p.x + fy.y * p.y + fz.y * p.z,
		o.z + fx.z * p.x + fy.z * p.y + fz.z * p.z)
end

-- A face's outward normal: Newell's, turned away from the solid's centre.
local function Outward(corners, centre)
	local n = V(0, 0, 0)
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		n.x, n.y, n.z = n.x + (a.y - b.y) * (a.z + b.z), n.y + (a.z - b.z) * (a.x + b.x), n.z + (a.x - b.x) * (a.y + b.y)
	end
	local faceCentre = V(0, 0, 0)
	for _, p in ipairs(corners) do faceCentre = Add(faceCentre, p, 1 / #corners) end
	if Dot(n, Sub(faceCentre, centre)) < 0 then n = V(-n.x, -n.y, -n.z) end
	return n
end

-- A prism between two rings of local points (same count, matching order) as one body.
local function Prism(builder, ringA, ringB, paint)
	local a, b, centre = {}, {}, V(0, 0, 0)
	for i = 1, #ringA do
		a[i], b[i] = ToWorld(builder.frame, ringA[i]), ToWorld(builder.frame, ringB[i])
		centre = Add(Add(centre, a[i], 0.5 / #ringA), b[i], 0.5 / #ringA)
	end
	local faces = {}
	local function Face(corners) faces[#faces + 1] = { corners = corners, normal = Outward(corners, centre) } end
	for i = 1, #a do
		local j = i % #a + 1
		Face({ a[i], a[j], b[j], b[i] })
	end
	Face(a)
	local reversed = {}
	for i = #b, 1, -1 do reversed[#reversed + 1] = b[i] end
	Face(reversed)
	builder.out[#builder.out + 1] = { name = builder.name, part = builder.part, paint = paint, faces = faces }
end

--- A box w x h x d centred at (x, y, z) in the builder's frame, turned by turn radians about its own y.
local function Box(builder, w, h, d, x, y, z, paint, turn)
	local c, s = cos(turn or 0), sin(turn or 0)
	local function P(px, py, pz) return V(x + px * c + pz * s, y + py, z - px * s + pz * c) end
	local hw, hh, hd = w / 2, h / 2, d / 2
	Prism(builder, { P(-hw, -hh, -hd), P(hw, -hh, -hd), P(hw, hh, -hd), P(-hw, hh, -hd) },
		{ P(-hw, -hh, hd), P(hw, -hh, hd), P(hw, hh, hd), P(-hw, hh, hd) }, paint)
end

--- A cylinder of radius r and length len centred at (x, y, z), along the frame's "x", "y" or "z".
local function Cylinder(builder, r, len, x, y, z, axis, paint)
	local ringA, ringB = {}, {}
	for i = 1, SIDES do
		local u, v = r * cos(2 * pi * i / SIDES), r * sin(2 * pi * i / SIDES)
		local a, b
		if axis == "x" then a, b = V(x - len / 2, y + u, z + v), V(x + len / 2, y + u, z + v)
		elseif axis == "y" then a, b = V(x + u, y - len / 2, z + v), V(x + u, y + len / 2, z + v)
		else a, b = V(x + u, y + v, z - len / 2), V(x + u, y + v, z + len / 2) end
		ringA[i], ringB[i] = a, b
	end
	Prism(builder, ringA, ringB, paint)
end

-- The plates as a ray target for the mount validator ----------------------------------------------------------------

local function InsideFace(face, p)
	local corners, sign = face.corners, 0
	for i, a in ipairs(corners) do
		local b = corners[i % #corners + 1]
		local side = Dot(Cross(Sub(b, a), Sub(p, a)), face.normal)
		if abs(side) > INSIDE_TOLERANCE then
			local s = side > 0 and 1 or -1
			if sign ~= 0 and s ~= sign then return false end
			sign = s
		end
	end
	return true
end

-- cast(origin, unitDir): the nearest plate facing the ray: distance, outward normal and the part it belongs to.
local function PlateCaster(bodies)
	local faces = {}
	for _, body in ipairs(bodies) do
		local part = TW.Slabs.PartOf(body.name)
		for _, face in ipairs(body.faces) do faces[#faces + 1] = { corners = face.corners, normal = face.normal, part = part } end
	end
	return function(origin, dir)
		local nearest, normal, part
		for _, face in ipairs(faces) do
			local facing = Dot(face.normal, dir)
			if facing < -1e-9 then
				local dist = Dot(face.normal, Sub(face.corners[1], origin)) / facing
				if dist >= 0 and (not nearest or dist < nearest) and InsideFace(face, Add(origin, dir, dist)) then
					nearest, normal, part = dist, face.normal, face.part
				end
			end
		end
		return nearest, normal, part
	end
end
Kit.PlateCaster = PlateCaster

-- Fittings -------------------------------------------------------------------------------------------------------------

-- The local box of a fitting's solids: width and depth about its origin, height out of the surface.
local function LocalSize(bodies)
	local w, h, d = 0, 0, 0
	for _, body in ipairs(bodies) do
		for _, face in ipairs(body.faces) do
			for _, p in ipairs(face.corners) do w, h, d = max(w, 2 * abs(p.x)), max(h, p.y), max(d, 2 * abs(p.z)) end
		end
	end
	return w, h, d
end

-- Mount one fitting: built once in its own frame to size it, checked by the validator, then built where it landed.
local function Fit(kit, name, froms, dir, fx, fz, rules, build)
	if TW.Yield then TW.Yield() end -- inside a build job: each fitting's search is a step of its own
	local probe = { frame = IDENTITY, out = {} }
	build(probe)
	local w, h, d = LocalSize(probe.out)
	local part = { name = name, w = w, h = h, d = d, fx = fx, fz = fz, minY = rules.minY, hull = rules.hull }
	local why = TW.Mount.Place(kit.ctx, part, froms, dir)
	if why then
		kit.dropped[#kit.dropped + 1] = name .. " (" .. why .. ")"
		return
	end
	local spot = kit.ctx.placed[#kit.ctx.placed]
	local frame = { origin = spot.at, x = spot.across, y = spot.normal, z = spot.along }
	build({ frame = frame, out = kit.bodies, name = name, part = spot.surface })
	kit.placed = kit.placed + 1
end

-- A round hatch: a dark raised rim, the painted lid sitting on it, and a hinge block at the back.
local function Hatch(b, r, rim)
	rim = rim or 1.2 -- a hull hatch lies nearly flush, under a low weapon station's gun
	Cylinder(b, r, rim, 0, rim / 2, 0, "y", "dark")
	Cylinder(b, r - 1.2, rim, 0, rim * 1.5, 0, "y", "paint")
	Box(b, 3, rim * 5 / 6, 2.4, 0, rim * 5 / 3, -(r - 2), "dark") -- low enough to pass under the gun
end

local function Gun(b, s, gy, gz, gunX, tier, east, class)
	local bl, turret = s.barrel, s.T
	-- the barrel's outside: the calibre's bore and its wall (about 1.7 bores across plus half an inch, as real tubes near
	-- the muzzle); without the chassis loaded, by length
	local guns = TW.Chassis and TW.Chassis.GUNS
	local gun = guns and guns[class]
	local caliber = gun and gun.calibers[tier + 1]
	local r = caliber and (caliber / 25.4 * 1.7 + 0.5) / 2 or 3.4 * max(0.5, min(1.1, bl / 190))
	local halfW, halfH = s.mant / 2, turret.h * 0.31
	-- on the face at the gun's height (s.face, Dress.KitShape), which a raked or wedge turret has behind its foremost point
	local face = s.face or { near = turret.zf, deep = turret.zf }
	local back, front, inset = face.deep - 2, (face.mid or face.near) + (s.face and MANTLET_CHAMFER or MANTLET_DEPTH - 2), MANTLET_CHAMFER
	if not s.mantlet then -- a mantlet block of the shape's own (Style.Shape) is armour; without one, the kit draws it
		Prism(b, { V(gunX - halfW, gy - halfH, back), V(gunX + halfW, gy - halfH, back), V(gunX + halfW, gy + halfH, back), V(gunX - halfW, gy + halfH, back) },
			{ V(gunX - halfW + inset, gy - halfH + inset, front), V(gunX + halfW - inset, gy - halfH + inset, front),
				V(gunX + halfW - inset, gy + halfH - inset, front), V(gunX - halfW + inset, gy + halfH - inset, front) }, "paint")
	end
	Cylinder(b, r * COLLAR_WIDTH, COLLAR_LENGTH, gunX, gy, front + COLLAR_LENGTH / 2, "z", "steel")
	if class == "tank" and tier == 1 and not east then -- an older western gun's canvas dust cover over the mantlet face
		Box(b, 2 * (halfW - inset) + 1, 2 * (halfH - inset) + 1, 0.8, gunX, gy, front + 0.2, "canvas")
		Cylinder(b, r * COLLAR_WIDTH + 0.8, COLLAR_LENGTH * 0.6, gunX, gy, front + COLLAR_LENGTH * 0.3, "z", "canvas") -- the boot
	end
	-- the coaxial MG in the mantlet face's upper outboard corner, clear of the collar
	local coaxX, coaxY = halfW - inset - COAX_PORT / 2, halfH - inset - COAX_PORT / 2
	if (class == "tank" or class == "ifv") and sqrt(coaxX ^ 2 + coaxY ^ 2) > r * COLLAR_WIDTH + COAX_PORT / 2 + COAX_GAP then
		local x = gunX + (gunX < 0 and -coaxX or coaxX)
		Box(b, COAX_PORT, COAX_PORT, 1, x, gy + coaxY, front + 0.5, "dark")
		Cylinder(b, COAX_RADIUS, COAX_LENGTH, x, gy + coaxY, front + COAX_LENGTH / 2, "z", "dark")
	end
	Cylinder(b, r, bl, gunX, gy, gz + bl / 2, "z", "paint")
	if front < gz then Cylinder(b, r, gz - front, gunX, gy, (front + gz) / 2, "z", "paint") end -- the root, back to the block
	Cylinder(b, r * BREECH_WIDTH, bl * BREECH_SHARE, gunX, gy, gz + bl * BREECH_SHARE / 2, "z", "paint")
	if class == "tank" and tier >= 2 then -- an MBT gun: thermal sleeve, and a muzzle sensor on western ones
		if not east then Box(b, r * 1.5, 2.4, 5, gunX, gy + r + 1.2, gz + bl - 8, "dark") end -- behind the muzzle ring
		for _, at in ipairs(east and EAST_SLEEVE_BANDS or SLEEVE_BANDS) do
			Cylinder(b, r * BAND_WIDTH, 2, gunX, gy, gz + bl * at, "z", "steel")
		end
	end
	if bl > 120 then Cylinder(b, r * 1.47, 26, gunX, gy, gz + bl * 0.45, "z", "paint") end -- bore evacuator
	local early = class == "tank" and tier == 0
	if class == "spg" or (early and east) then -- a double-baffle brake (an early heavy eastern gun's, as the IS-3's)
		Cylinder(b, r * 1.3, BRAKE_LENGTH, gunX, gy, gz + bl - BRAKE_LENGTH / 2, "z", "steel")
		for _, back in ipairs({ BAFFLE_THICK / 2, BRAKE_LENGTH - BAFFLE_THICK / 2 }) do
			Cylinder(b, r * BAFFLE_WIDTH, BAFFLE_THICK, gunX, gy, gz + bl - back, "z", "steel")
		end
	elseif early then -- an early western gun's T-shaped blast deflector (M47, M48)
		Cylinder(b, r * 1.3, DEFLECTOR_LENGTH, gunX, gy, gz + bl - DEFLECTOR_LENGTH / 2, "z", "steel")
		Box(b, r * DEFLECTOR_SPAN, r * 1.4, DEFLECTOR_LENGTH - 2, gunX, gy, gz + bl - DEFLECTOR_LENGTH / 2, "steel")
	else
		Cylinder(b, r * 1.24, 8, gunX, gy, gz + bl, "z", "steel")
	end
	if east and tier >= 1 then Cylinder(b, r * 1.09, 7, gunX, gy, gz + bl * 0.72, "z", "accent") end
	if tier == 3 then
		for i = 0, 3 do Cylinder(b, r * 1.07, 1.6, gunX, gy, gz + bl - 26 + i * 4, "z", "mark") end
	end
end

-- The side skirts over the track, by the design's style and the tier: outside the hull's side, or outside skirtW where the
-- shape gives one (a hull that sits between its tracks).
local SKIRT_STEP = 8 -- the rear panel's rise over a rear sprocket (M1, Leopard 2)
local function Skirts(b, g, s, tier)
	local skA, skB = s.z0 + 5, s.z1 - 24
	local skL = skB - skA
	local skirt = ({ [0] = "none", "plain", g.skirt, g.skirtUp })[tier]
	local guard = s.guard
	for _, side in ipairs({ -1, 1 }) do
		local x = side * ((s.skirtW or s.W) + 0.7)
		local function Panel(th, drop, za, zb, paint) Box(b, th, drop, zb - za, x + side * (th - 1.2) / 2, guard - drop / 2, (za + zb) / 2, paint) end
		local function Panels(za, zb, n, drop, paint, th)
			local len = (zb - za) / n
			for i = 0, n - 1 do
				local shaped = type(drop) == "function" -- scallop and rubber skirts shape their own edge
				local d = shaped and drop(i, n) or drop
				if i == 0 and za == skA and not shaped and not g.deckFront then d = d - SKIRT_STEP end -- the rear panel steps up, clear of the sprocket
				Panel(th or 1.4, d, za + i * len + 0.8, za + (i + 1) * len - 0.8, paint)
			end
		end
		if skirt == "plain" then Panel(1.2, tier == 1 and 17 or 25, skA, skB, "low") end
		if skirt == "panels" then Panels(skA, skB, floor(skL / 36 + 0.5), 24, "low") end
		if skirt == "heavyfront" then
			Panels(skB - skL * 0.4, skB, 3, 28, "paint", 5)
			Panels(skA, skB - skL * 0.4, floor(skL * 0.6 / 36 + 0.5), 22, "low")
		end
		if skirt == "rubber" then
			Box(b, 1.6, 3, skL, x, guard - 1.5, (skA + skB) / 2, "steel")
			Panels(skA, skB, floor(skL / 22 + 0.5), function(i) return i % 2 == 1 and 25 or 21 end, "rubber", 1)
		end
		if skirt == "scallop" then Panels(skA, skB, floor(skL / 30 + 0.5), function(i, n) return 15 + 11 * i / (n - 1) end, "low", 2.2) end
		if skirt == "era" then
			Panel(1.2, 24, skA, skB, "low")
			for i = 0, floor(skL * 0.66 / 15) - 1 do
				for row = 0, 1 do Box(b, 2.4, 9.5, 13, x + side * 1.8, guard - 6 - row * 10.5, skB - 8 - i * 15, "era") end
			end
		end
		if tier == 3 and g.slat and skirt ~= "era" then -- a slat cage over the rear of the track
			local za, zb, xs = skA, skA + skL * 0.34, side * ((s.skirtW or s.W) + 7)
			for _, y in ipairs({ -3, -13, -23 }) do Box(b, 0.8, 0.8, zb - za, xs, guard + y, (za + zb) / 2, "dark") end
			for z = za, zb, 4 do Box(b, 0.5, 22, 0.5, xs, guard - 13, z, "dark") end
		end
	end
end

-- The prototype's fittings, each tried where a crew or factory would put it. Rays come from above (TOP), the rear or
-- the front; the validator drops any that has no fully supporting surface, overlaps another, or is in the gun's way.
local function Fittings(kit, g, s, tier, gy)
	local turret, hullW, z0, z1, roofZ, turTop = s.T, s.W, s.z0, s.z1, s.roofZ, s.TurY + s.T.h
	local west, rw = g.kit ~= "east", turret.rw
	local onHull, onTurret, anywhere = { hull = true }, { minY = turTop - 5 }, {}
	local function Top(x, z) return { V(x, FAR, z) } end

	if not g.unmanned then
		Fit(kit, "commander's cupola", Top(rw * 0.45, turret.zc - 10), DOWN, 9, 9, onTurret, function(b)
			Cylinder(b, 10, 3, 0, 1.5, 0, "y", "dark")
			Cylinder(b, 8.6, 1.6, 0, 3.8, 0, "y", "paint")
			for i = 0, 4 do
				local a = -1 + i * 0.5
				Box(b, 4, 2.4, 2, sin(a) * 8, 4.2, cos(a) * 8, "glass", a)
			end
		end)
		Fit(kit, "loader's hatch", Top(-rw * 0.45, turret.zc - 6), DOWN, 7, 7, onTurret, function(b)
			Hatch(b, 8)
			Box(b, 3, 1.4, 3, 0, 3, 4.5, "dark")
		end)
	else
		Fit(kit, "panoramic sight", Top(0, turret.zc - 4), DOWN, 5, 5, onTurret, function(b)
			Cylinder(b, 5, 3, 0, 1.5, 0, "y", "dark")
			Box(b, 8, 9, 8, 0, 7.5, 0, "dark")
			Box(b, 6, 5, 0.6, 0, 8, 4.1, "glass")
		end)
		for i, x in ipairs({ -30, 0, 30 }) do -- the crew's own hatches, the driver's among them
			local before = kit.placed
			Fit(kit, "hull hatch " .. i, { V(x, FAR, roofZ - 18), V(x, FAR, roofZ - 8), V(x, FAR, roofZ + 2), V(x, FAR, roofZ + 10), V(x, FAR, roofZ + 18), V(x, FAR, roofZ + 26) }, DOWN, 7, 7, onHull, function(b)
				Hatch(b, 8)
				Box(b, 6, 1, 2, 0, 2.6, 5, "glass")
			end)
			kit.crewHatch = kit.crewHatch or kit.placed > before
		end
	end
	Fit(kit, "gunner's sight", Top(-rw * 0.55, turret.zc + (turret.dome and 14 or g.tF * 0.3)), DOWN, 4.5, 4, onTurret, function(b)
		Box(b, 9, 6, 8, 0, 3, 0, "dark")
		Box(b, 7, 4, 0.6, 0, 3.4, 4.1, "glass")
	end)
	if not g.unmanned then
		local froms = { V(-42, FAR, roofZ - 9), V(-42, FAR, roofZ - 20), V(-24, FAR, roofZ - 9), V(-42, FAR, roofZ + 6), V(-42, FAR, roofZ + 14) }
		if s.driverAt then -- a shape that knows its driver's seat: on the roof just ahead of it, past the turret's overhang
			froms = {}
			for i, ahead in ipairs(SCOPE_AHEAD) do froms[i] = V(s.driverAt.x, FAR, s.driverAt.z + ahead) end
		end
		Fit(kit, "driver's periscopes", froms, DOWN, 7, 3.5, onHull,
			function(b)
				Box(b, 14, 2.2, 7, 0, 1.1, 0, "dark")
				Box(b, 12, 1.4, 0.6, 0, 1.3, 3.6, "glass")
			end)
	end
	-- over a rear powerpack across the back deck; over a nose one on the glacis beside the driver (the right), fitted
	-- last there so the headlights, tow cable and glacis bricks keep their places
	local grilleLength = min(GRILLE_LENGTH_MAX, GRILLE_LENGTH * (z1 - z0))
	local grilleWidth = GRILLE_WIDTH * hullW * (g.deckFront and 1 or 2)
	local function Grilles(froms)
		Fit(kit, "engine deck grilles", froms, DOWN, grilleWidth / 2 - 1, grilleLength / 2 - 1, onHull, function(b)
			Box(b, grilleWidth, 0.6, grilleLength, 0, 0.3, 0, "dark")
			local slats = floor(grilleLength / GRILLE_SLAT)
			for i = 0, slats - 1 do
				Box(b, grilleWidth - 4, 0.5, 2.4, 0, 0.85, (i - (slats - 1) / 2) * GRILLE_SLAT, "steel")
			end
		end)
	end
	if not g.deckFront then Grilles(Top(0, z0 + 12 + grilleLength / 2)) end
	local tailY = max(s.Hy - 19, s.guard + 4) -- the round exhaust stays above the track's upper run
	if west or g.class ~= "tank" then
		Fit(kit, "exhaust", { V(-(hullW - 9), tailY, -FAR), V(-(hullW - 20), tailY, -FAR) }, BACK_TO_FRONT, 3.5, 3.5, onHull, function(b)
			Cylinder(b, 3.5, 7, 0, 3.5, 0, "y", "dark")
		end)
	else -- an eastern exhaust: a louvred outlet in the left hull side above the track, near the back
		local froms = {}
		for _, up in ipairs(EXHAUST_UPS) do
			for _, q in ipairs({ 10, 18 }) do froms[#froms + 1] = V(-FAR, s.guard + up, z0 + q) end
		end
		Fit(kit, "exhaust", froms, V(1, 0, 0), EXHAUST_LENGTH / 2, EXHAUST_HEIGHT / 2, onHull, function(b)
			Box(b, EXHAUST_LENGTH, 1, EXHAUST_HEIGHT, 0, 0.5, 0, "dark")
			for i = -2, 2 do Box(b, EXHAUST_LENGTH - 1, 1, 0.8, 0, 1.2, i * 1.6, "steel", -0.5) end -- the louvres
		end)
	end
	if tier >= 1 then
		for _, side in ipairs({ -1, 1 }) do
			local sd = side > 0 and "right" or "left"
			Fit(kit, sd .. " headlight", Top(side * (s.fenderX or hullW - 16), z1 - 16), DOWN, 3, 2, onHull, function(b)
				Box(b, 6, 5, 4, 0, 2.5, 0, "dark")
				Cylinder(b, 2.4, 0.8, 0, 2.6, 2.3, "z", "light")
				for _, x in ipairs({ -3.4, 3.4 }) do Box(b, 0.5, 5.4, 0.5, x, 2.7, 2.8, "steel") end -- the brush guard's hoops
				Box(b, 7.3, 0.5, 0.5, 0, 5.4, 2.8, "steel")
				Box(b, 0.5, 0.5, 4.6, 0, 5.4, 0.7, "steel")
			end)
			if g.class == "apc" or g.class == "ifv" then -- a driving mirror on a post at the glacis corner, for the road
				Fit(kit, sd .. " mirror", { V(side * (hullW - 5), FAR, z1 - 24), V(side * (hullW - 5), FAR, z1 - 32), V(side * (hullW - 7), FAR, z1 - 40) }, DOWN, 1.5, 1.5, onHull, function(b)
					Box(b, 0.6, 8, 0.6, 0, 4, 0, "steel")
					Box(b, 3, 0.6, 0.6, side * 1.5, 7.7, 0, "steel")
					Box(b, 2.6, 3.6, 0.6, side * 3.6, 7.7, 0, "dark")
				end)
			end
			Fit(kit, sd .. " tail light", { V(side * (hullW - 8), s.Hy - 9, -FAR) }, BACK_TO_FRONT, 2, 1.5, onHull, function(b)
				Box(b, 4, 1.2, 3, 0, 0.6, 0, "tail")
			end)
			Fit(kit, sd .. " rear tow hook", { V(side * 30, s.Hy - 39, -FAR), V(side * 30, s.Hy - 33, -FAR), V(side * 30, s.Hy - 45, -FAR),
				V(side * 24, s.Hy - 39, -FAR) }, BACK_TO_FRONT, 1.5, 2, onHull, function(b)
				Box(b, 3, 3.5, 4, 0, 1.75, 0, "steel")
			end)
			Fit(kit, sd .. " front tow hook", { V(side * 30, s.noseY, FAR), V(side * 30, s.noseY + 3, FAR) }, FRONT_TO_BACK, 1.5, 2, onHull, function(b)
				Box(b, 3, 3.5, 5, 0, 1.75, 0, "steel")
			end)
			local smokeFroms = {}
			for _, q in ipairs({ 0, -8, 8 }) do
				for _, up in ipairs({ 0.5, 0.35, 0.65 }) do smokeFroms[#smokeFroms + 1] = V(side * FAR, s.TurY + turret.h * up, turret.zc + turret.smk + q) end
			end
			Fit(kit, sd .. " smoke launchers", smokeFroms, V(-side, 0, 0), 6, 4, anywhere, function(b)
				if west then
					Box(b, 12, 1.5, 8, 0, 0.75, 0, "dark")
					for i = 0, 3 do Cylinder(b, 1.7, 8, i % 2 == 1 and 3 or -3, 3.4, i >= 2 and 2.1 or -2.1, "y", "dark") end
				else -- an eastern launcher: a single row of bare tubes on a thin rail
					Box(b, 12, 1, 2, 0, 0.5, 0, "steel")
					for i = 0, 3 do Cylinder(b, 1.4, 7, -4.5 + i * 3, 4.5, 0, "y", "paint") end
				end
			end)
			if west and not turret.dome and tier >= 2 and not (g.class == "ifv" and side < 0) then -- an IFV's left side carries its missiles
				local binY, binH = s.TurY + turret.h * 0.45, turret.h * SIDE_BIN_HEIGHT
				local froms = {}
				for i, back in ipairs({ 26, 34, 20, 42, 50 }) do froms[i] = V(side * FAR, binY, turret.zr + back) end
				for _, binL in ipairs(SIDE_BIN_LENGTHS) do
					local before = kit.placed
					Fit(kit, sd .. " turret side bin", froms, V(-side, 0, 0), binL / 2, binH / 2, anywhere, function(b)
						Box(b, binL, SIDE_BIN_DEPTH, binH, 0, SIDE_BIN_DEPTH / 2, 0, "low")
						Box(b, binL + 0.6, 0.8, 2, 0, SIDE_BIN_DEPTH, binH / 2 - 1.5, "dark")
					end)
					if kit.placed > before then break end
				end
			end
			if not turret.dome or side < 0 then
				local froms = turret.dome and { V(0, FAR, turret.zc - 24) } or { V(side * (turret.rearW - 7), FAR, turret.zr + 9),
					V(side * (turret.rearW - 12), FAR, turret.zr + 14),
					V(side * (turret.rearW - 22), FAR, turret.zr + 10),
					V(side * (turret.rearW - 4), FAR, turret.zr + 22), V(side * (turret.rearW - 34), FAR, turret.zr + 10) }
				local tall = side > 0 and 40 or 56
				local function Antenna(b)
					Cylinder(b, 2, 4, 0, 2, 0, "y", "dark")
					Cylinder(b, 0.45, tall, 0, 4 + tall / 2, 0, "y", "dark")
				end
				local before = kit.placed
				Fit(kit, sd .. " antenna", froms, DOWN, 2, 2, onTurret, Antenna)
				if kit.placed == before then -- no room on the turret: the hull roof's rear corner
					local hullFroms = {}
					for i, q in ipairs({ 8, 14, 20 }) do hullFroms[i] = V(side * (hullW - 8), FAR, z0 + q) end
					local turretMiss = #kit.dropped
					Fit(kit, sd .. " antenna", hullFroms, DOWN, 2, 2, onHull, Antenna)
					if kit.placed > before then table.remove(kit.dropped, turretMiss) end
				end
			end
			local binH = min(5, gy - 5.6 - s.Hy)
			if west and binH >= 2.4 then
				local froms = {}
				local binX = s.fenderX or g.class == "ifv" and hullW - 21 or hullW - 15 -- an IFV's bins sit inboard of the troops' vision blocks; on the fenders where the shape has them
				for i, q in ipairs({ 26, 18, 36, 44 }) do froms[i] = V(side * binX, FAR, z0 + q) end
				Fit(kit, sd .. " rear stowage bin", froms, DOWN, 8, 9, onHull, function(b)
					Box(b, 18, binH, 20, 0, binH / 2, 0, "low")
					Box(b, 18.6, 0.8, 3, 0, binH, -6, "dark")
					Box(b, 18.6, 0.8, 3, 0, binH, 6, "dark")
				end)
			end
		end
		if not west then
			Fit(kit, "turret stowage bin", { V(0, s.TurY + turret.h * 0.5, -FAR) }, BACK_TO_FRONT, 5, 5, anywhere, function(b)
				Box(b, 12, 7, 11, 0, 3.5, 0, "low")
				Box(b, 12.6, 0.8, 2, 0, 7, 0, "dark")
			end)
		end
		local cableFroms = Top(0, z1 - 28)
		if s.driverAt then -- the periscopes stand by the driver's seat and may hold this spot: then ahead of or behind them
			for _, back in ipairs(CABLE_BACKS) do cableFroms[#cableFroms + 1] = V(0, FAR, z1 - back) end
		end
		Fit(kit, "tow cable", cableFroms, DOWN, 18, 4, onHull, function(b)
			for i = 0, 7 do Cylinder(b, 0.9, 6.2, -17.5 + i * 5, 0.9, (i % 2) * 1.6 - 0.8, "x", "steel") end
		end)
		local froms = {}
		for i, q in ipairs({ 18, -8, 40, -30 }) do froms[i] = V(-(s.fenderX or hullW - 13), FAR, turret.zc + q) end
		for _, q in ipairs({ -95, -115 }) do froms[#froms + 1] = V(0, FAR, turret.zc + q) end -- out of a remote gun's reach
		Fit(kit, "pioneer tools", froms, DOWN, 8, 20, onHull, function(b)
			Box(b, 2.4, 1.2, 40, -5, 0.6, 0, "wood")
			Box(b, 6, 1.2, 7, -5, 0.6, 22, "steel")
			Box(b, 1.6, 1.4, 36, 2, 0.7, 0, "steel")
			Box(b, 2.2, 1.2, 30, 7, 0.6, -2, "wood")
		end)
	end
	if tier >= 2 and west then
		Fit(kit, "commander's independent sight", { V(rw * 0.5, FAR, turret.zc + g.tF * 0.34),
			V(rw * 0.75, FAR, turret.zc + g.tF * 0.5) }, DOWN, 5, 5, onTurret, function(b)
			Cylinder(b, 5, 2, 0, 1, 0, "y", "dark")
			Box(b, 9, 9, 9, 0, 6.5, 0, "dark")
			Box(b, 7, 5, 0.6, 0, 7, 4.6, "glass")
		end)
		local sensorZ = turret.dome and (turret.zr + turret.zc) / 2 or turret.zr + 34 -- a cast dome's crown is flat only near the ring
		Fit(kit, "wind sensor", { V(-rw * 0.7, FAR, sensorZ), V(-rw * 0.85, FAR, sensorZ), V(-rw * 0.5, FAR, sensorZ) }, DOWN, 1.5, 1.5, onTurret, function(b)
			Cylinder(b, 1, 9, 0, 4.5, 0, "y", "steel")
			Box(b, 3.6, 1.6, 1.6, 0, 9.6, 0, "steel")
		end)
		local function Panel(b) Box(b, 22, 0.5, 16, 0, 0.25, 0, "panel") end
		local before = kit.placed
		Fit(kit, "air-recognition panel", Top(2, turret.zr + 17), DOWN, 10, 7, onTurret, Panel)
		if kit.placed == before then -- a turret too small for it: the hull roof behind the turret
			local turretMiss = #kit.dropped
			Fit(kit, "air-recognition panel", { V(0, FAR, z0 + 14), V(0, FAR, z0 + 24), V(0, FAR, z0 + 34) }, DOWN, 10, 7, onHull, Panel)
			if kit.placed > before then table.remove(kit.dropped, turretMiss) end
		end
		local rack = turret.dome and 8 or 22 -- a cast dome's curved back holds the rack on brackets (M48, M60)
		Fit(kit, "bustle basket", { V(0, s.TurY + turret.h * 0.55, -FAR), V(0, s.TurY + turret.h * 0.35, -FAR) }, BACK_TO_FRONT, rack, 6, anywhere, function(b)
			Box(b, 54, 16, 1, 0, 8, -8, "steel")
			for _, z in ipairs({ -8, 4 }) do Box(b, 54, 1, 1, 0, 16, z, "steel") end
			for i = 0, 6 do Box(b, 1, 1, 12, -27 + i * 9, 16, -2, "steel") end
			for _, x in ipairs({ -27, 27 }) do Box(b, 1, 16, 1, x, 8, 4, "steel") end
			Box(b, 18, 12, 10, -16, 7, -2.5, "canvas")
			Box(b, 14, 11, 8, 2, 6.5, -3.5, "canvas")
			Box(b, 12, 10, 8, 18, 6, -3.5, "mark")
		end)
		local froms = {}
		for i, q in ipairs({ 14, 30, 46, 62 }) do froms[i] = V(hullW - 14, FAR, roofZ - q) end
		for _, q in ipairs({ 14, 26, 38 }) do froms[#froms + 1] = V(hullW - 24, FAR, z0 + q) end -- else at the roof's back, clear of the gun
		Fit(kit, "jerrycans", froms, DOWN, 8, 10, onHull, function(b)
			for i = 0, 2 do Box(b, 16, 2.2, 5.4, 0, 1.1, -7 + i * 7, "jerry") end
		end)
	end
	if tier >= 2 and not west then
		if not g.deckFront then -- a nose engine leaves the rear plate to a door
			for _, side in ipairs({ -1, 1 }) do
				Fit(kit, (side > 0 and "right" or "left") .. " fuel drum", { V(side * 14, s.Hy - 13, -FAR) }, BACK_TO_FRONT, 10, 7, onHull,
					function(b)
						Box(b, 21, 2, 2, 0, 1, -6, "steel")
						Box(b, 21, 2, 2, 0, 1, 6, "steel")
						Cylinder(b, 8.5, 21, 0, 10.5, 0, "x", "low")
						for _, x in ipairs({ -6, 6 }) do Cylinder(b, 8.8, 1.2, x, 10.5, 0, "x", "steel") end
					end)
			end
		end
		-- along the upper hull sides above the tracks, from the ring back: stowage boxes, then external fuel tanks (T-72)
		for _, side in ipairs({ -1, 1 }) do
			local sd, inward = side > 0 and "right" or "left", V(-side, 0, 0)
			for i = 0, FENDER_PIECES - 1 do
				local z, tank = turret.zc - i * (FENDER_LENGTH + 3), i >= FENDER_PIECES / 2
				Fit(kit, sd .. (tank and " fender fuel tank " or " fender box ") .. i + 1, { V(side * FAR, s.guard + FENDER_HEIGHT / 2 + 1, z) },
					inward, FENDER_LENGTH / 2 - 0.5, FENDER_HEIGHT / 2 - 0.5, onHull, function(b)
						Box(b, FENDER_LENGTH, FENDER_DEPTH, FENDER_HEIGHT, 0, FENDER_DEPTH / 2, 0, tank and "low" or "paint")
						if tank then
							for _, x in ipairs({ -FENDER_LENGTH / 4, FENDER_LENGTH / 4 }) do
								Box(b, 1.6, FENDER_DEPTH + 0.6, FENDER_HEIGHT + 0.6, x, FENDER_DEPTH / 2, 0, "steel")
							end
						else
							Box(b, FENDER_LENGTH - 2, 0.6, 1.2, 0, FENDER_DEPTH + 0.3, FENDER_HEIGHT / 2 - 1.5, "steel") -- the lid's edge
						end
					end)
			end
		end
		if not g.deckFront then
			Fit(kit, "unditching log", { V(0, s.Hy - 37, -FAR) }, BACK_TO_FRONT, 20, 3.5, onHull, function(b)
				Cylinder(b, 4, 46, 0, 5, 0, "x", "wood")
				for _, x in ipairs({ -18, 18 }) do Box(b, 2, 5.5, 9.5, x, 2.75, 0, "steel") end
			end)
		end
		Fit(kit, "searchlight", { V(rw * 0.55, FAR, turret.zc + 14), V(rw * 0.4, FAR, turret.zc + 6), V(rw * 0.3, FAR, turret.zc) }, DOWN, 4.5, 4.5, onTurret, function(b)
			Box(b, 4, 7, 4, 0, 3.5, 0, "steel")
			Cylinder(b, 4.6, 6, 0, 9.5, 0, "z", "dark")
			Cylinder(b, 4.2, 0.8, 0, 9.5, 3.2, "z", "light")
		end)
		if g.addon ~= "era" then -- reactive bricks cover that glacis instead
			local froms = {}
			for i, back in ipairs({ 46, 52, 58, 40, 34 }) do froms[i] = V(0, FAR, z1 - back) end -- else nearer the glacis edge
			local halfW, halfD = SPLASH_ARM * sin(SPLASH_ANGLE), SPLASH_ARM * cos(SPLASH_ANGLE) / 2
			Fit(kit, "splash guard", froms, DOWN, halfW + 1, halfD + 1, onHull, function(b)
				for _, side in ipairs({ -1, 1 }) do
					Box(b, 1.6, 2.6, SPLASH_ARM, side * halfW / 2, 1.3, 0, "paint", -side * SPLASH_ANGLE)
				end
			end)
		end
	end
	if tier == 3 then
		if west then
			local froms = {}
			for i, q in ipairs({ 36, 50, 24, 62 }) do froms[i] = V(0, FAR, turret.zr + q) end
			Fit(kit, "camouflage net roll", froms, DOWN, 16, 4, onTurret, function(b)
				Cylinder(b, 4.6, 36, 0, 4.6, 0, "x", "net")
				for _, x in ipairs({ -11, 11 }) do Box(b, 1.4, 9.6, 9.6, x, 4.7, 0, "dark") end
			end)
		end
		for _, side in ipairs({ -1, 1 }) do
			Fit(kit, (side > 0 and "right" or "left") .. " spare track links", { V(side * 13, s.noseY, FAR), V(side * 13, s.noseY + 3, FAR) }, FRONT_TO_BACK, 10, 3, onHull,
				function(b)
					for i = 0, 3 do Box(b, 5.2, 1.6, 7, -8.4 + i * 5.6, 0.8, 0, "steel") end
				end)
		end
	end
	-- reactive bricks on the glacis and the turret front, each mounted and checked: from g.eraTier (a research upgrade at
	-- tier 3 unless the design says when its armour carries them)
	if g.addon == "era" and tier >= (g.eraTier or 3) then
		for row = 0, 1 do
			for i = 0, 5 do
				Fit(kit, "glacis brick", Top(-45 + i * 18, z1 - 44 - row * 13), DOWN, 7, 4.5, onHull, function(b)
					Box(b, 15, 2.2, 10, 0, 1.1, 0, "era")
				end)
			end
		end
		for _, side in ipairs({ -1, 1 }) do
			for i = 0, 1 do
				local a = (30 + i * 26) * pi / 180
				Fit(kit, "turret brick", { V(side * sin(a) * FAR, s.TurY + turret.h * 0.5, turret.zc + cos(a) * FAR) }, V(-side * sin(a), 0, -cos(a)),
					5, 4.5, anywhere, function(b) Box(b, 11, 4, 10, 0, 2, 0, "era") end)
			end
		end
	end
	if g.deckFront then
		local x, glacisTop = hullW * 0.45, roofZ + grilleLength / 2 + 2
		local roofFront = roofZ - grilleLength / 2 - 4 -- else on the roof behind the glacis, as on most IFVs
		Grilles({ V(x, FAR, glacisTop), V(x, FAR, glacisTop + 10), V(x * 0.8, FAR, glacisTop + 20), V(x, FAR, roofFront),
			V(x * 0.8, FAR, roofFront - 12), V(x, FAR, roofFront - 12), V(x, FAR, roofFront - 24), V(x * 0.6, FAR, roofFront - 12), V(x, FAR, roofFront - 36), V(x * 0.6, FAR, roofFront - 36) })
	end
end

--- The detail of a design (Style.Vehicle) at a tier, on its shape (Style.Shape) and plates (Plates.Mesh): bodies
--- { name, part ("hull", "turret" or "gun"), paint, faces = { { corners, normal } } }, plus how many fittings were placed
--- and why the others were left off.
-- The SPG's travel lock: an A-frame on the flat front deck that the barrel rests in on the move.
local function TravelLock(kit, s, gy, cast)
	for _, back in ipairs(LOCK_BACKS) do
		local z = s.z1 - back
		local dist, normal, part = cast(V(0, FAR, z), DOWN)
		local height = dist and gy - LOCK_GAP - (FAR - dist)
		if height and part == "hull" and normal.y > LOCK_SLOPE and height >= LOCK_MIN and height <= LOCK_MAX then
			local before = kit.placed
			Fit(kit, "travel lock", { V(0, FAR, z) }, DOWN, 6, 2.5, { hull = true }, function(b)
				Box(b, 12, 1.2, 5, 0, 0.6, 0, "steel")
				for _, x in ipairs({ -4, 4 }) do Box(b, 1.6, height - 2, 1.6, x, (height - 2) / 2, 0, "dark") end
				Box(b, 11, 2, 3, 0, height - 1, 0, "dark")
			end)
			if kit.placed > before then return end
		end
	end
end

-- A front-engine vehicle's rear door (Merkava, PzH 2000, IFVs): a plate with hinges and a handle on the rear hull face.
local function RearDoor(kit, s, troops)
	local function Door(name, froms, w, h)
		local before = kit.placed
		Fit(kit, name, froms, BACK_TO_FRONT, w / 2, h / 2, { hull = true }, function(b)
			Box(b, w, 1.4, h, 0, 0.7, 0, "paint")
			for _, along in ipairs({ -h / 3, h / 3 }) do Box(b, 3, 2.2, 3.5, -w / 2 + 1.5, 1.1, along, "dark") end
			Box(b, 2, 2.4, 6, w / 2 - 5, 1.2, 0, "steel")
		end)
		return kit.placed > before
	end
	local y = s.Hy - DOOR_DROP
	if troops and Door("troop ramp", { V(0, s.Hy - 7 - RAMP_HEIGHT / 2, -FAR) }, RAMP_WIDTH, RAMP_HEIGHT) then return end
	local froms = {}
	for i, x in ipairs(DOOR_XS) do froms[i] = V(x, y, -FAR) end
	Door("rear door", froms, DOOR_WIDTH, DOOR_HEIGHT)
end

-- The driver's hatch in the hull roof: behind the driver's periscopes, or beside them where the turret's sweep leaves
-- no room behind; fitted after the other fittings so it takes no one's place
local function DriverHatch(kit, s)
	local roofZ = s.roofZ
	local froms = { V(-42, FAR, roofZ - 24), V(-25, FAR, roofZ - 10), V(-59, FAR, roofZ - 10) }
	for _, back in ipairs({ 32, 40, 48 }) do -- further back, past a deck's break, before giving up
		for _, x in ipairs({ -42, -30 }) do froms[#froms + 1] = V(x, FAR, roofZ - back) end
	end
	Fit(kit, "driver's hatch", froms, DOWN, 7, 7, { hull = true }, function(b) Hatch(b, 7, 0.6) end)
end

-- four lifting eyes near the turret roof's corners, each tried a little further in when the corner is not flat
local function LiftingEyes(kit, s)
	local turret, onTurret = s.T, { minY = s.TurY + s.T.h - 5 }
	for _, corner in ipairs({ { -1, turret.zf }, { 1, turret.zf }, { -1, turret.zr }, { 1, turret.zr } }) do
		local side, z = corner[1], corner[2]
		local inward = z == turret.zf and -1 or 1
		local froms = {}
		for i, share in ipairs(EYE_SHARES) do froms[i] = V(side * turret.rw * share, FAR, z + inward * EYE_INSET[i]) end
		Fit(kit, "lifting eye", froms, DOWN, 2, 1, onTurret, function(b)
			for _, x in ipairs({ -1.2, 1.2 }) do Box(b, 0.8, 2.2, 0.8, x, 1.1, 0, "steel") end
			Box(b, 3.2, 0.8, 0.8, 0, 2.4, 0, "steel")
		end)
	end
end

-- the infantry telephone: a small box with a handset door on the rear plate, outboard on the right, or on the right
-- fender's back end where the shape has fenders (shape.fenderX)
local function InfantryPhone(kit, s)
	local froms, dir = {}, BACK_TO_FRONT
	if s.fenderX then froms, dir = { V(s.fenderX, FAR, s.z0 + PHONE_FENDER_BACK) }, DOWN else
		for i, out in ipairs(PHONE_OUTS) do froms[i] = V(s.W * out, s.Hy - PHONE_DROP, -FAR) end
	end
	Fit(kit, "infantry phone", froms, dir, 3.5, 4.5, { hull = true }, function(b)
		Box(b, 7, 3, 9, 0, 1.5, 0, "paint")
		Box(b, 5.4, 0.6, 6, 0, 3.3, 0.6, "dark")
	end)
end

-- a laser warning receiver on each turret side near its front: a small sensor box with a dark window
local function WarningReceivers(kit, s)
	local turret = s.T
	for _, side in ipairs({ -1, 1 }) do
		local froms = {}
		for i, back in ipairs(LWR_BACKS) do froms[i] = V(side * FAR, s.TurY + turret.h * LWR_HEIGHT, turret.zf - back) end
		Fit(kit, (side > 0 and "right" or "left") .. " laser warning receiver", froms, V(-side, 0, 0), 2.5, 2.5, {}, function(b)
			Box(b, 5, 3, 5, 0, 1.5, 0, "dark")
			Box(b, 3.6, 0.6, 3.6, 0, 3.3, 0, "glass")
		end)
	end
end

-- Place a group of fittings that only make sense together: if some but not all land, take the landed ones off again.
local function AllOrNone(kit, name, count, place)
	local placed, bodies, spots = kit.placed, #kit.bodies, #kit.ctx.placed
	place()
	local landed = kit.placed - placed
	if landed == count then return true end
	if landed == 0 then return false end
	for i = #kit.bodies, bodies + 1, -1 do kit.bodies[i] = nil end
	for i = #kit.ctx.placed, spots + 1, -1 do kit.ctx.placed[i] = nil end
	kit.placed = placed
	kit.dropped[#kit.dropped + 1] = name .. " (not all fit)"
	return false
end

-- an active protection system (Trophy on the Merkava 4 and the M1 SEPv3): a launcher on each rear corner of the turret
-- roof, a turntable and a head that swings to meet an incoming missile, cued by four flat radar panels that together see
-- all round: one on each launcher's outer face and one on the front of each turret flank
local function ActiveProtection(kit, s)
	local turret, turTop = s.T, s.TurY + s.T.h
	local launchers = AllOrNone(kit, "protection launchers", 2, function()
		for _, side in ipairs({ -1, 1 }) do
			local froms = {}
			for _, back in ipairs(APS_BACKS) do
				for _, out in ipairs(APS_OUTS) do froms[#froms + 1] = V(side * turret.rw * out, FAR, turret.zr + back) end
			end
			Fit(kit, (side > 0 and "right" or "left") .. " protection launcher", froms, DOWN, 6, 7, { minY = turTop - 5 }, function(b)
				Cylinder(b, 6, 3, 0, 1.5, 0, "y", "dark")
				Box(b, 12, 10, 14, 0, 8, 0, "paint")
				Box(b, 9, 6, 0.8, 0, 8, 7.2, "dark")
				Box(b, 0.8, 8, 11, side * 6.4, 8, 0, "dark") -- the radar panel looking out to its side and back
			end)
		end
	end)
	if not launchers then return end
	AllOrNone(kit, "protection radars", 2, function()
		for _, side in ipairs({ -1, 1 }) do
			for _, ends in ipairs({ { turret.zf, -1, "front" } }) do
				local froms = {}
				for _, up in ipairs(APS_PANEL_HEIGHTS) do
					for _, inset in ipairs(APS_PANEL_INSETS) do
						froms[#froms + 1] = V(side * FAR, s.TurY + turret.h * up, ends[1] + ends[2] * inset)
					end
				end
				Fit(kit, (side > 0 and "right " or "left ") .. ends[3] .. " protection radar", froms, V(-side, 0, 0), 7, 6, {}, function(b)
					Box(b, 14, 1.5, 12, 0, 0.75, 0, "paint")
					Box(b, 12, 0.5, 10, 0, 1.75, 0, "dark")
				end)
			end
		end
	end)
end

-- the eastern IR dazzlers either side of the gun on the turret front: a dark box with a glass lamp
local function Dazzlers(kit, s)
	local turret = s.T
	for _, side in ipairs({ -1, 1 }) do
		local froms = {}
		for i, out in ipairs(DAZZLER_OUTS) do froms[i] = V(s.gunX + side * (s.mant / 2 + out), s.TurY + turret.h * DAZZLER_HEIGHT, FAR) end
		Fit(kit, (side > 0 and "right" or "left") .. " IR dazzler", froms, FRONT_TO_BACK, 4.5, 3.5, {}, function(b)
			Box(b, 9, 6, 7, 0, 3, 0, "dark")
			Box(b, 5, 0.6, 4, 0, 6.3, 0, "glass")
		end)
	end
end

-- the eastern active protection (Arena on the T-80UM-1): a radar block on a mast at the back of the turret roof, and a
-- row of launcher cells along the front of each turret flank that fire down onto an incoming missile
local function ArenaProtection(kit, s)
	local turret, froms = s.T, {}
	for i, back in ipairs(ARENA_MAST_BACKS) do froms[i] = V(0, FAR, turret.zr + back) end
	Fit(kit, "protection radar mast", froms, DOWN, 6, 6, { minY = s.TurY + turret.h - 5 }, function(b)
		Cylinder(b, 2, ARENA_MAST, 0, ARENA_MAST / 2, 0, "y", "dark")
		Box(b, 16, 12, 12, 0, ARENA_MAST + 6, 0, "paint")
		Box(b, 13, 9, 0.6, 0, ARENA_MAST + 6, 6.2, "dark")
		Box(b, 13, 9, 0.6, 0, ARENA_MAST + 6, -6.2, "dark")
	end)
	if kit.dropped[#kit.dropped] and kit.dropped[#kit.dropped]:find("^protection radar mast") then return end
	local misses = #kit.dropped
	for _, count in ipairs(ARENA_CELLS) do -- the longest row a rounded flank carries, the same both sides
		local placed = AllOrNone(kit, "protection cells", 2, function()
			for _, side in ipairs({ -1, 1 }) do
				local spots = {}
				for _, up in ipairs(ARENA_CELL_HEIGHTS) do
					for _, back in ipairs(ARENA_CELL_BACKS) do spots[#spots + 1] = V(side * FAR, s.TurY + turret.h * up, turret.zf - back) end
				end
				Fit(kit, (side > 0 and "right" or "left") .. " protection cells", spots, V(-side, 0, 0), count * 3.5, 3.5, {}, function(b)
					Box(b, count * 7, 5, 7, 0, 2.5, 0, "paint")
					for i = 1, count do Box(b, 5.6, 0.6, 5.4, (i - (count + 1) / 2) * 7, 5.3, 0, "dark") end
				end)
			end
		end)
		if placed then
			for i = #kit.dropped, misses + 1, -1 do kit.dropped[i] = nil end -- the longer rows tried first
			return
		end
	end
end

-- the eastern self-entrenching blade folded across the lower front plate, under the spare track links
local function DozerBlade(kit, s)
	-- no wider than the lower plate it folds on, which sits between the tracks
	local width, froms = min(s.W * BLADE_SHARE, (s.trackIn or s.lowW or s.W) - 0.5) * 2, {}
	for i, drop in ipairs(BLADE_DROPS) do froms[i] = V(0, s.noseY - drop, FAR) end
	Fit(kit, "dozer blade", froms, FRONT_TO_BACK, width / 2, BLADE_HEIGHT / 2, { hull = true }, function(b)
		Box(b, width, 1.6, BLADE_HEIGHT, 0, 0.8, 0, "paint")
		Box(b, width, 1, 1.2, 0, 2.1, -BLADE_HEIGHT / 2 + 0.6, "steel") -- the cutting edge
	end)
end

-- the troops' vision blocks along each roof edge over the troop compartment, from the rear forward to the turret
local function TroopPeriscopes(kit, s)
	local turretBack = s.T.zc - s.T.rw - VISION_CLEAR
	for _, side in ipairs({ -1, 1 }) do
		local x, i = side * (s.W - VISION_INSET), 0
		for z = s.z0 + VISION_START, turretBack, VISION_PITCH do
			i = i + 1
			Fit(kit, (side > 0 and "right" or "left") .. " vision block " .. i, { V(x, FAR, z) }, DOWN, 3, 2.5, { hull = true }, function(b)
				Box(b, 6, 2, 5, 0, 1, 0, "dark")
				Box(b, 0.6, 1.2, 4, side * 3.1, 1.2, 0, "glass")
			end)
		end
	end
end

-- a turret door: a framed panel with hinges and a handle
local function Door(b)
	Box(b, AMMO_DOOR_WIDTH, 0.8, AMMO_DOOR_HEIGHT, 0, 0.4, 0, "dark")
	Box(b, AMMO_DOOR_WIDTH - 2, 0.8, AMMO_DOOR_HEIGHT - 2, 0, 1.2, 0, "paint")
	for _, z in ipairs({ -AMMO_DOOR_HEIGHT / 3, AMMO_DOOR_HEIGHT / 3 }) do
		Box(b, 2, 1.4, 3, -AMMO_DOOR_WIDTH / 2 + 1, 1.3, z, "dark") -- hinges
	end
	Box(b, 1, 1.6, 5, AMMO_DOOR_WIDTH / 2 - 4, 2, 0, "steel") -- the handle
end

-- a self-propelled gun's crew doors in the turret's sides, toward the rear (the M109 layout)
local function TurretSideDoors(kit, s)
	local turret = s.T
	for _, side in ipairs({ -1, 1 }) do
		local froms = {}
		for _, share in ipairs(AMMO_DOOR_HEIGHTS) do
			for _, q in ipairs({ -20, -30, -10, 0, 8 }) do froms[#froms + 1] = V(side * FAR, s.TurY + turret.h * share, turret.zc + q) end
		end
		Fit(kit, (side > 0 and "right" or "left") .. " turret door", froms, V(-side, 0, 0), AMMO_DOOR_WIDTH / 2, AMMO_DOOR_HEIGHT / 2, {}, Door)
	end
end

-- the howitzer's ammunition door in the turret rear
local function AmmoDoor(kit, s)
	local turret, froms = s.T, {}
	for i, share in ipairs(AMMO_DOOR_HEIGHTS) do froms[i] = V(0, s.TurY + turret.h * share, -FAR) end
	Fit(kit, "ammunition door", froms, BACK_TO_FRONT, AMMO_DOOR_WIDTH / 2, AMMO_DOOR_HEIGHT / 2, {}, Door)
end

-- the deep-wading snorkel stowed across the turret rear on its two brackets
local function SnorkelTube(kit, s)
	local froms = {}
	for i, share in ipairs(SNORKEL_HEIGHTS) do froms[i] = V(0, s.TurY + s.T.h * share, -FAR) end
	Fit(kit, "snorkel tube", froms, BACK_TO_FRONT, SNORKEL_LENGTH / 2, SNORKEL_RADIUS, {}, function(b)
		Cylinder(b, SNORKEL_RADIUS, SNORKEL_LENGTH, 0, 0, SNORKEL_RADIUS + 1, "x", "paint")
		for _, x in ipairs({ -SNORKEL_LENGTH / 3, SNORKEL_LENGTH / 3 }) do
			Box(b, 2, 2 * SNORKEL_RADIUS + 1, 1, x, 0, 0.5, "dark") -- brackets
		end
	end)
end

-- blow-off panels over the bustle magazine: flush lids in a dark seam with lifting handles, the vent path that sends a
-- cook-off up and away from the crew
local function BlowOffPanels(kit, s)
	local turret = s.T
	for _, side in ipairs({ -1, 1 }) do
		local froms = {}
		for _, across in ipairs(BLOWOFF_ACROSS) do
			for _, back in ipairs(BLOWOFF_BACKS) do froms[#froms + 1] = V(side * turret.rw * across, FAR, turret.zr + back) end
		end
		Fit(kit, (side > 0 and "right" or "left") .. " blow-off panel", froms, DOWN, BLOWOFF_W / 2, BLOWOFF_D / 2, { minY = s.TurY + turret.h - 5 }, function(b)
			Box(b, BLOWOFF_W, 0.6, BLOWOFF_D, 0, 0.3, 0, "dark")
			Box(b, BLOWOFF_W - 1.6, 0.6, BLOWOFF_D - 1.6, 0, 0.7, 0, "paint")
			for _, z in ipairs({ -BLOWOFF_D / 3, BLOWOFF_D / 3 }) do Box(b, 4, 1.2, 1, 0, 1.4, z, "steel") end -- lifting handles
		end)
	end
end

-- the crew compartment's ventilator: a low fan housing with a wider cap, toward the turret roof's rear
local function Ventilator(kit, s)
	local turret, froms = s.T, {}
	for i, spot in ipairs(VENT_SPOTS) do froms[i] = V(turret.rw * spot[1], FAR, turret.zr + spot[2]) end
	Fit(kit, "ventilator", froms, DOWN, VENT_RADIUS + 0.5, VENT_RADIUS + 0.5, { minY = s.TurY + turret.h - 5 }, function(b)
		Cylinder(b, VENT_RADIUS, 2, 0, 1, 0, "y", "paint")
		Cylinder(b, VENT_RADIUS + 0.5, 0.8, 0, 2.4, 0, "y", "dark")
	end)
end

-- an IFV's firing ports along the troop compartment's sides: an armoured collar round a ball mount
local function FiringPorts(kit, s)
	for _, side in ipairs({ -1, 1 }) do
		for i, back in ipairs(PORT_BACKS) do
			local froms = {}
			for j, up in ipairs(PORT_HEIGHTS) do froms[j] = V(side * FAR, s.guard + up, s.z0 + back) end
			Fit(kit, (side > 0 and "right" or "left") .. " firing port " .. i, froms, V(-side, 0, 0), 2.5, 2.5, { hull = true }, function(b)
				Box(b, 5, 1.2, 5, 0, 0.6, 0, "paint")
				Cylinder(b, 1.8, 1.4, 0, 1.6, 0, "y", "dark")
				Cylinder(b, 0.7, 2.4, 0, 2.6, 0, "y", "steel")
			end)
		end
	end
end

-- an air-defence vehicle's stabilised optical sight on the turret roof: a pedestal, the armoured head and its window
local function AirSight(kit, s)
	local turret, froms = s.T, {}
	for _, x in ipairs({ 0.4, -0.4, 0.2, -0.2 }) do
		for _, q in ipairs({ -14, -24, -4 }) do froms[#froms + 1] = V(turret.rw * x, FAR, turret.zc + q) end
	end
	Fit(kit, "optical sight", froms, DOWN, 4, 4, { minY = s.TurY + turret.h - 5 }, function(b)
		Cylinder(b, 2.6, 4, 0, 2, 0, "y", "dark")
		Box(b, 8, 6, 8, 0, 7, 0, "paint")
		Box(b, 6, 2.4, 0.6, 0, 7.6, 4.2, "glass")
	end)
end

-- the amphibious trim vane folded flat on the glacis: a wide plate with a stiffening rib and two hinges
local function TrimVane(kit, s)
	local width, froms = s.W * 2 * VANE_SHARE, {}
	for i, back in ipairs(VANE_BACKS) do froms[i] = V(0, FAR, s.z1 - back) end
	Fit(kit, "trim vane", froms, DOWN, width / 2, VANE_DEPTH / 2, { hull = true }, function(b)
		Box(b, width, 0.8, VANE_DEPTH, 0, 0.4, 0, "paint")
		Box(b, width - 4, 1, 1.4, 0, 1.3, 0, "paint") -- the rib
		for _, x in ipairs({ -width / 3, width / 3 }) do Box(b, 3, 2, 2.4, x, 1, -VANE_DEPTH / 2 + 1.2, "dark") end
	end)
end

-- the troop compartment's roof hatches, one each side of the centreline: a framed lid with two hinges and a handle
local function TroopHatches(kit, s)
	for _, side in ipairs({ -1, 1 }) do
		local froms = {}
		for i, back in ipairs(TROOP_HATCH_BACKS) do froms[i] = V(side * s.W * TROOP_HATCH_OUT, FAR, s.z0 + back) end
		Fit(kit, (side > 0 and "right" or "left") .. " troop hatch", froms, DOWN, TROOP_HATCH_W / 2, TROOP_HATCH_D / 2, { hull = true },
			function(b)
				Box(b, TROOP_HATCH_W, 0.6, TROOP_HATCH_D, 0, 0.3, 0, "dark") -- nearly flush, low enough to pass under the gun
				Box(b, TROOP_HATCH_W - 2, 0.6, TROOP_HATCH_D - 2, 0, 0.9, 0, "paint")
				for _, z in ipairs({ -TROOP_HATCH_D / 3, TROOP_HATCH_D / 3 }) do
					Box(b, 2, 1.2, 3, -side * (TROOP_HATCH_W / 2 - 1), 0.9, z, "dark") -- hinges on the inboard edge
				end
				Box(b, 5, 0.3, 1, side * (TROOP_HATCH_W / 2 - 4), 1.35, 0, "steel") -- the handle
			end)
	end
end

-- A rear-engine western tank's exhaust louvres (Leopard 2, M1): a slatted grille either side of the rear plate.
local function RearLouvres(kit, s)
	local slats = floor(LOUVRE_HEIGHT / LOUVRE_SLAT)
	for _, side in ipairs({ -1, 1 }) do
		Fit(kit, (side > 0 and "right" or "left") .. " exhaust louvres", { V(side * s.W * LOUVRE_OUT, s.Hy - LOUVRE_DROP, -FAR) },
			BACK_TO_FRONT, LOUVRE_WIDTH / 2, LOUVRE_HEIGHT / 2, { hull = true }, function(b)
				Box(b, LOUVRE_WIDTH, 0.8, LOUVRE_HEIGHT, 0, 0.4, 0, "dark")
				for i = 0, slats - 1 do
					Box(b, LOUVRE_WIDTH - 3, 1.2, 1.6, 0, 1.1, (i - (slats - 1) / 2) * LOUVRE_SLAT, "steel")
				end
			end)
	end
end

-- A test of one bearing and dip: whether the barrel clears the hull. Only plates the barrel can reach are kept: nothing
-- wholly under the muzzle's lowest point.
local function BarrelTest(s, plates)
	local pivot, turret = TW.Style.GunPivot(s), s.T
	local floorY = pivot.y - BARREL_CLEARANCE - (s.barrel + BARREL_ROOT) * sin(math.rad(DEPRESSION_MAX)) - 1
	local hull = {}
	for _, body in ipairs(plates) do
		if TW.Slabs.PartOf(body.name) == "hull" then -- the turret's plates turn with the gun
			local faces = {}
			for _, face in ipairs(body.faces) do
				for _, corner in ipairs(face.corners) do
					if corner.y >= floorY then faces[#faces + 1] = face break end
				end
			end
			if #faces > 0 then hull[#hull + 1] = { name = body.name, faces = faces } end
		end
	end
	local cast, back, gunX = PlateCaster(hull), pivot.z - turret.zc, s.gunX or 0
	return function(bearing, dip)
		local traverse, down = math.rad(bearing), math.rad(dip)
		local st, ct, sd, cd = sin(traverse), cos(traverse), sin(down), cos(down)
		local dir = V(st * cd, -sd, ct * cd)
		local from = V(gunX * ct + back * st, pivot.y - BARREL_CLEARANCE, -gunX * st + back * ct + turret.zc)
		local hit = cast(from, dir)
		return not hit or hit > s.barrel + BARREL_ROOT
	end
end

--- The gun's depression limit in degrees, negative: the deepest the barrel dips on every bearing within `arc` either side
--- (180: all round) without meeting the hull (a low turret over a long glacis or a high engine deck dips less, as on the
--- eastern tanks). ACF's drive has one limit for every bearing, so the worst sets it. Positive: it cannot even lie level.
function Kit.Depression(s, plates, arc)
	local clear = BarrelTest(s, plates)
	local worst = DEPRESSION_MAX
	arc = arc or 180
	for bearing = -arc, arc, DEPRESSION_STEP do
		if TW.Yield and bearing % 30 == 0 then TW.Yield() end -- inside a build job: slices stay short
		-- only a bearing that is worse than the worst so far needs its own limit
		if not clear(bearing, worst) then
			local low, high = RAISE_MOST, worst
			for _ = 1, 9 do
				local mid = (low + high) / 2
				if clear(bearing, mid) then low = mid else high = mid end
			end
			worst = low
		end
	end
	return -floor(worst * 2) / 2
end

--- The widest traverse either side of the front, in degrees, over which the gun still dips `dip` degrees clear of the
--- hull: what a ring is limited to when something tall stands behind the gun (a supply carrier's cargo box). 180: all round.
function Kit.Traverse(s, plates, dip)
	local clear = BarrelTest(s, plates)
	if not clear(0, dip) then return 0 end
	for bearing = DEPRESSION_STEP, 180, DEPRESSION_STEP do
		if not (clear(bearing, dip) and clear(-bearing, dip)) then return bearing - DEPRESSION_STEP end
	end
	return 180
end

function Kit.Bodies(g, s, tier, plates)
	local turret = s.T
	local gy, gz = TW.Style.GunPivot(s).y, turret.zf + 7
	local reach = s.gunX + s.mant / 2
	local keep = {
		{ min = V(-reach, gy - turret.h * 0.31, turret.zf - 1), max = V(reach, gy + turret.h * 0.31, turret.zf + 9) },
		{ min = V(-s.gunX - 5, gy - 5, turret.zf + 9), max = V(s.gunX + 5, gy + 5, gz + s.barrel + 10) },
	}
	local sweepR = 0
	for _, section in ipairs(s.tur) do sweepR = max(sweepR, sqrt(section[2] ^ 2 + (section[1] - turret.zc) ^ 2) + 3) end
	local reach = sqrt(s.gunX ^ 2 + (gz - turret.zc + s.barrel) ^ 2) + REACH_MARGIN -- past this the gun sweeps nothing
	local sweep = { zc = turret.zc, Hy = s.Hy, gy = gy, swR = sweepR, reach = reach }
	local kit = { ctx = TW.Mount.Context({}, keep, sweep, PlateCaster(plates)), bodies = {}, dropped = {}, placed = 0 }

	local gun = { frame = IDENTITY, out = kit.bodies, name = "gun", part = "gun" } -- elevates on its own (the trunnion)
	local east = g.kit == "east"
	if s.gunX == 0 then Gun(gun, s, gy, gz, 0, tier, east, g.class) else
		for _, side in ipairs({ -1, 1 }) do Gun(gun, s, gy, gz, side * s.gunX, tier, east, g.class) end
	end
	Skirts({ frame = IDENTITY, out = kit.bodies, name = "skirts", part = "hull" }, g, s, tier)
	if g.class == "spg" and s.gunX == 0 then -- the barrel's rest comes before the deck's other kit
		TravelLock(kit, s, gy, PlateCaster(plates))
	end
	if (g.class == "ifv" or g.class == "apc") and g.deckFront and tier >= 1 then TroopPeriscopes(kit, s) end -- the troops' view out comes before their stowage
	Fittings(kit, g, s, tier, gy)
	if not kit.crewHatch then DriverHatch(kit, s) end -- an unmanned turret's crew rides in the hull, by its own hatches if it has room
	if g.class == "tank" or g.class == "spg" then LiftingEyes(kit, s) end
	if not g.deckFront and g.kit ~= "east" and tier >= 2 then RearLouvres(kit, s) end
	if g.class == "tank" and g.kit ~= "east" and tier >= 2 then InfantryPhone(kit, s) end
	if g.class == "tank" and g.kit ~= "east" and tier == 3 then
		WarningReceivers(kit, s)
		ActiveProtection(kit, s)
	end
	if g.class == "tank" and g.kit == "east" and tier == 3 and s.gunX == 0 then Dazzlers(kit, s) end
	if g.class == "tank" and g.kit == "east" and tier == 3 then ArenaProtection(kit, s) end
	if g.class == "tank" and g.kit == "east" and tier >= 1 then DozerBlade(kit, s) end
	if g.class == "tank" and g.kit == "east" then SnorkelTube(kit, s) end
	if g.class == "tank" and g.bustle then BlowOffPanels(kit, s) end -- before the ventilator: the magazine owns the roof over it
	if g.class == "tank" and not g.unmanned then Ventilator(kit, s) end
	if g.class == "ifv" or g.class == "apc" then TrimVane(kit, s) end
	if g.class == "ifv" then FiringPorts(kit, s) end
	if g.class == "aa" then AirSight(kit, s) end

	if (g.class == "ifv" or g.class == "apc") and g.deckFront then TroopHatches(kit, s) end
	if g.class == "spg" and tier == 1 then AmmoDoor(kit, s) end
	if g.class == "spg" then TurretSideDoors(kit, s) end
	if g.deckFront and tier >= 1 then RearDoor(kit, s, g.class == "ifv" or g.class == "apc" or g.class == "supply") end
	return kit.bodies, kit.placed, kit.dropped
end
