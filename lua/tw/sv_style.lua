-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Vehicle style genome (dev/docs/VEHICLE_GEN.md, task G1): the seven design schools as data, mixing two of them, the
-- research tier, and the control points a hull and turret are lofted through. Pure Lua with no engine calls, so
-- dev/tests/run_tests.lua covers it. The numbers are the ones dev/prototypes/tank_style_generator.html computes; the
-- fixture dev/tests/style_fixture.lua (written by dev/tools/style_fixture.js) holds that output for every school at
-- every tier, and the test compares against it.

TW = TW or {}
TW.Style = TW.Style or {}
local Style = TW.Style

local abs, floor, max, min = math.abs, math.floor, math.max, math.min
local EGG_FRONT = 0.7 -- a cast egg turret's length before the ring, of its length behind (M48)

-- A genome: about twenty numbers and a few choices. Units are game units; the hull is 120 wide (half-width 60).
Style.SCHOOLS = { "slab", "desert", "arrow", "heavy", "dome", "unmanned", "front", "cast" }
Style.DATA = {
	slab = { name = "Western slab", z0 = -125, z1 = 138, Hy = -12, glacis = 60, noseDrop = 21, noseLift = 14, sideIn = 4, rearDrop = 3,
		zc = 5, tt = "slab", tF = 50, tR = 88, tW = 35, tH = 24, taper = 0.3, rake = 2, tSide = 3, lift = 5, addon = "wedge", gun = 190,
		wheels = 7, skirt = "panels", skirtUp = "heavyfront", kit = "west" },
	desert = { name = "Desert heavy", z0 = -128, z1 = 140, Hy = -14, glacis = 88, noseDrop = 13, noseLift = 16, sideIn = 2, rearDrop = 0,
		zc = 0, tt = "slab", tF = 62, tR = 92, tW = 41, tH = 20, taper = 0.48, rake = 6, tSide = 2, lift = 6, addon = "none", gun = 185,
		wheels = 7, skirt = "plain", skirtUp = "era", kit = "west" },
	arrow = { name = "Arrow turret", z0 = -114, z1 = 128, Hy = -13, glacis = 56, noseDrop = 20, noseLift = 15, sideIn = 5, rearDrop = 4,
		zc = 2, tt = "slab", tF = 60, tR = 78, tW = 33, tH = 21, taper = 0.62, rake = 5, tSide = 4, lift = 4, addon = "none", gun = 208,
		wheels = 6, skirt = "heavyfront", skirtUp = "heavyfront", slat = true, kit = "west" },
	heavy = { name = "Heavy slab", z0 = -128, z1 = 136, Hy = -10, glacis = 50, noseDrop = 25, noseLift = 12, sideIn = 3, rearDrop = 2,
		zc = 4, tt = "slab", tF = 56, tR = 84, tW = 36, tH = 22, taper = 0.4, rake = 8, tSide = 4, lift = 4, addon = "none", gun = 218,
		wheels = 6, skirt = "plain", skirtUp = "heavyfront", kit = "west" },
	dome = { name = "Eastern dome", z0 = -118, z1 = 132, Hy = -16, glacis = 68, noseDrop = 20, noseLift = 18, sideIn = 0, rearDrop = 2,
		zc = 8, tt = "dome", tF = 47, tR = 47, tW = 33, tH = 17, taper = 0, rake = 0, tSide = 0, lift = 0, addon = "era", gun = 200,
		wheels = 6, skirt = "rubber", skirtUp = "era", kit = "east" },
	unmanned = { name = "Unmanned turret", z0 = -136, z1 = 146, Hy = -13, glacis = 76, noseDrop = 22, noseLift = 16, sideIn = 2,
		rearDrop = 3, zc = -12, tt = "slab", tF = 50, tR = 68, tW = 23, tH = 23, taper = 0.3, rake = 3, tSide = 2, lift = 3, addon = "none",
		gun = 215, wheels = 7, skirt = "heavyfront", skirtUp = "heavyfront", slat = true, unmanned = true, kit = "east" },
	front = { name = "Front engine", z0 = -125, z1 = 140, Hy = -12, glacis = 112, noseDrop = 20, noseLift = 12, sideIn = 3, rearDrop = 0,
		zc = -30, tt = "slab", tF = 68, tR = 58, tW = 38, tH = 18, taper = 0.78, rake = 8, tSide = 5, lift = 2, addon = "none", gun = 182,
		wheels = 6, sprocketFront = true, skirt = "scallop", skirtUp = "heavyfront", kit = "west" },
	-- a western cast turret, longer behind the ring than before it, on a tall hull with a rounded nose and bare tracks (M48, M60)
	cast = { name = "Western cast", z0 = -120, z1 = 134, Hy = -6, glacis = 46, noseDrop = 28, noseLift = 12, sideIn = 6, rearDrop = 4,
		zc = 0, tt = "dome", tF = 44, tR = 62, tW = 34, tH = 22, taper = 0, rake = 0, tSide = 0, lift = 0, addon = "none", gun = 176,
		wheels = 6, skirt = "none", skirtUp = "plain", eggTurret = true, kit = "west" },
}

-- Body genes (VEHICLE_GEN.md G4): hull size and the separate volumes. A missing gene takes the value here, the prototype's
-- single body plan, so a genome without body genes keeps the prototype's shape. hW: hull half-width at the track guard;
-- belly: hull bottom (ground clearance); guard: track guard height; cheek: length of the cheek blocks either side of the
-- mantlet; collar: turret ring height (lifts the turret); deck, deckLen: raised engine deck height and length (deckFront
-- puts it ahead of the turret); bbox: length of a separate bustle box behind the turret.
Style.BODY = { hW = 60, belly = -60, guard = -37, cheek = 0, collar = 0, deck = 0, deckLen = 70, bbox = 0 }
local BODY = Style.BODY
local function Gene(genome, key)
	local value = genome[key]
	if value == nil then return BODY[key] end
	return value
end

-- Each school's body, from the real family's proportions (wide and low, narrow and compact, raised deck, bustle box), and
-- whether it loads by machine (autoload: no loader seat, a carousel under the turret; sv_layout.lua).
local SCHOOL_BODY = {
	slab = {},
	desert = { hW = 63, belly = -58, guard = -36, deck = 3, deckLen = 90, bbox = 24 },
	arrow = { hW = 55, belly = -58, cheek = 12, bbox = 28, autoload = true },
	heavy = { hW = 61, belly = -63, guard = -38, cheek = 6, deck = 4, deckLen = 80 },
	dome = { hW = 56, belly = -56, guard = -40, deck = 6, deckLen = 85, autoload = true },
	unmanned = { hW = 59, belly = -61, collar = 7, deck = 7, deckLen = 105, autoload = true },
	front = { hW = 63, belly = -62, deck = 5, deckLen = 95, deckFront = true, bbox = 20 },
}
for key, genes in pairs(SCHOOL_BODY) do
	for k, v in pairs(genes) do Style.DATA[key][k] = v end
end

-- The numeric genes: a mix blends these, the rest are taken from one parent.
Style.NUM_KEYS = { "z0", "z1", "Hy", "glacis", "noseDrop", "noseLift", "sideIn", "rearDrop", "zc", "tF", "tR", "tW", "tH", "taper",
	"rake", "tSide", "lift", "gun", "hW", "belly", "guard", "cheek", "collar", "deck", "deckLen", "bbox" }
local UNJITTERED = { zc = true, Hy = true, z1 = true } -- z0 jitters: two designs from the same schools differ in length

-- Seeded generator, the prototype's LCG (32-bit, so the same seed gives the same genome in either language).
local TWO_32 = 4294967296
-- a * b mod 2^32, exact in doubles (split in 16-bit halves)
local function Mul32(a, b)
	local high, low = floor(a / 65536), a % 65536
	return ((high * b) % 65536 * 65536 + low * b) % TWO_32
end
local function XorShift16(x) return bit.bxor(x, bit.rshift(x, 16)) % TWO_32 end

-- The seed hashed (xor-shift and multiply, twice) before the generator runs: unhashed, its draws moved a fixed small
-- step a seed, so neighbouring seeds took the same schools.
local function Hash(seed)
	local x = seed % TWO_32
	for _ = 1, 2 do x = Mul32(XorShift16(x), 0x45d9f3b) end
	return XorShift16(x)
end

local function Rng(seed)
	local state = Hash(seed)
	return function()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
end
Style.Rng = Rng

-- Doctrines (VEHICLE_GEN.md G6): what an army asks of its tanks biases the blend. Scale multiplies a gene, add adds to
-- it, wheels changes the road wheel count, skirts are the skirt types it prefers (taken 70% of the time).
-- Protection-first: wider, a longer glacis, a wider and lower turret, cheek blocks, heavy skirts. Mobility-first: a
-- shorter and narrower hull, more ground clearance, a smaller turret and gun, a wheel fewer, light skirts.
-- Firepower-first: a longer gun, a larger turret, a bustle box.
Style.DOCTRINES = {
	protection = { scale = { hW = 1.04, glacis = 1.15, noseDrop = 1.1, tW = 1.06, tH = 0.92, z1 = 1.03 }, add = { cheek = 6 },
		skirts = { "heavyfront", "era" } },
	mobility = { scale = { z0 = 0.92, z1 = 0.92, hW = 0.96, belly = 0.97, glacis = 0.9, tW = 0.95, tH = 0.95, gun = 0.95,
		bbox = 0.7, deck = 0.8 }, wheels = -1, skirts = { "plain", "rubber" } },
	firepower = { scale = { gun = 1.12, tW = 1.05, tR = 1.12, tF = 1.06, tH = 1.05 }, add = { bbox = 10 } },
}

--- A new design from two schools at a random ratio (25-75%), numbers jittered by about 6%, choices taken from a parent.
--- Deterministic for a seed. A dome turret is kept round (its two lengths are one and its width is capped).
--- opts (optional): schools, the faction's schools to blend from (one school gives that school, jittered); doctrine, a
--- key of Style.DOCTRINES. Without opts the result is the plain two-school mix.
function Style.Mix(seed, opts)
	local rand = Rng(seed)
	local keys = opts and opts.schools or Style.SCHOOLS
	local schoolA = Style.DATA[keys[floor(rand() * #keys) + 1]]
	local schoolB = schoolA
	while schoolB == schoolA and #keys > 1 do schoolB = Style.DATA[keys[floor(rand() * #keys) + 1]] end
	local blend = 0.25 + rand() * 0.5
	local g = {}
	local parent = rand() < 0.5 and schoolA or schoolB
	for k, v in pairs(parent) do g[k] = v end
	if not parent.slat then g.slat = nil end
	for _, k in ipairs(Style.NUM_KEYS) do
		local jitter = UNJITTERED[k] and 1 or 0.94 + rand() * 0.12
		g[k] = (Gene(schoolA, k) * (1 - blend) + Gene(schoolB, k) * blend) * jitter
	end
	if g.tt == "dome" then
		g.tR = (g.tF + g.tR) / 2 * 0.75
		g.tF = g.eggTurret and g.tR * EGG_FRONT or g.tR
		g.tW = min(g.tW, 35)
		g.tH = min(g.tH, 19)
		g.lift = 0
	end
	if g.unmanned then g.tW = min(g.tW, 26) end
	g.wheels = rand() < 0.5 and schoolA.wheels or schoolB.wheels
	g.skirt = (rand() < 0.5 and schoolA or schoolB).skirt
	g.skirtUp = (rand() < 0.5 and schoolA or schoolB).skirtUp
	g.sprocketFront = (rand() < 0.5 and schoolA or schoolB).sprocketFront
	g.deckFront = (rand() < 0.5 and schoolA or schoolB).deckFront
	g.name = "Mixed design"
	g.ref = string.format("%d%% %s with %d%% %s, seed %d", floor((1 - blend) * 100 + 0.5), schoolA.name, floor(blend * 100 + 0.5), schoolB.name, seed)
	local doctrine = opts and Style.DOCTRINES[opts.doctrine]
	if doctrine then
		for k, factor in pairs(doctrine.scale or {}) do g[k] = Gene(g, k) * factor end
		for k, addend in pairs(doctrine.add or {}) do g[k] = Gene(g, k) + addend end
		if g.tt == "dome" then g.tF = g.eggTurret and g.tR * EGG_FRONT or g.tR end
		if doctrine.wheels then g.wheels = max(5, g.wheels + doctrine.wheels) end
		if doctrine.skirts and rand() < 0.7 then g.skirt = doctrine.skirts[floor(rand() * #doctrine.skirts) + 1] end
		g.doctrine = opts.doctrine
		g.ref = g.ref .. ", " .. opts.doctrine .. "-first"
	end
	return g
end

-- Vehicle classes (VEHICLE_GEN.md G7): a class is a template over a mixed design. Its genes replace the mix's (jittered
-- about 6%), so a design keeps its school's styling (slopes, skirts, kit) and takes the class's proportions and parts.
-- troops: seats in a rear compartment; remote: a weapon station with nobody in it; twin, radar: anti-aircraft guns either
-- side of the turret and their radar; rearTurret: the gun house at the back of the hull; cargo: a supply carrier's
-- armoured cargo box on the rear deck in place of troops (Style.Shape), a weapon station for its own defence.
Style.CLASSES = {
	tank = {},
	ifv = { Hy = -14, belly = -66, glacis = 50, noseDrop = 30, tt = "slab", tW = 24, tH = 15, tF = 26, tR = 28, taper = 0.25, rake = 3, tSide = 3,
		lift = 0, gun = 100, zc = 0, cheek = 0, bbox = 0, collar = 0, deck = 0, addon = "none", autoload = true, unmanned = false,
		deckFront = true, troops = 6, tShare = 0.68 },
	apc = { Hy = -14, belly = -66, glacis = 40, noseDrop = 34, tt = "slab", tW = 10, tH = 15, tF = 10, tR = 12, taper = 0, rake = 0, tSide = 0,
		lift = 0, gun = 45, zc = 30, cheek = 0, bbox = 0, collar = 0, deck = 0, addon = "none", unmanned = false, remote = true,
		deckFront = true, troops = 8 },
	spg = { Hy = -16, belly = -66, glacis = 60, tt = "slab", tW = 46, tH = 30, tF = 46, tR = 56, taper = 0.15, rake = 2, tSide = 3, lift = 0,
		gun = 240, cheek = 0, bbox = 0, collar = 0, addon = "none", autoload = false, unmanned = false, deckFront = true,
		rearTurret = true },
	aa = { Hy = -18, belly = -66, tt = "slab", tW = 36, tH = 24, tF = 30, tR = 40, taper = 0.2, rake = 2, lift = 0, gun = 110, cheek = 0, bbox = 0,
		addon = "none", autoload = true, unmanned = false, twin = true, radar = true },
	supply = { Hy = -14, belly = -66, glacis = 40, noseDrop = 34, tt = "slab", tW = 10, tH = 15, tF = 10, tR = 12, taper = 0, rake = 0, tSide = 0,
		lift = 0, gun = 45, zc = 30, cheek = 0, bbox = 0, collar = 0, deck = 0, addon = "none", unmanned = false, remote = true,
		deckFront = true, cargo = true },
}
Style.CLASS_ORDER = { "tank", "ifv", "apc", "spg", "aa", "supply" }

-- A carrier's hull plan, drawn by seed, so two carriers of one army differ in outline: how long and steep the glacis is,
-- how far the sides lean in above the track guard, and the step of the engine deck. Real carriers range from the BMP's
-- long shallow wedge to the Marder's sloped box and the M113's blunt one.
Style.CARRIER_PLANS = {
	{ glacis = 100, noseDrop = 34, sideIn = 7, rearDrop = 2 }, -- wedge
	{ glacis = 76, noseDrop = 31, sideIn = 12, rearDrop = 4 }, -- boat: sides leaning well in
	{ glacis = 54, noseDrop = 28, sideIn = 9, rearDrop = 0, deck = 5, deckLen = 90 }, -- stepped engine deck
	{ glacis = 38, noseDrop = 22, sideIn = 4, rearDrop = 6 }, -- blunt nose, cut-down tail
}

-- Turret plan proportions: a turret fits in a square or a slightly long rectangle, so its length
-- (tF + tR) stays between SQUAT_MIN and SQUAT_MAX times its width (2 tW), and it is at most SQUAT_TALL times as tall as
-- wide. A new design outside that keeps its plan area and takes the nearest allowed ratio, no wider than the hull's roof
-- allows (TURRET_MARGIN in from the roof edge); front and rear keep their share of the length. While the fit grows a
-- design (grow = true) nothing shrinks: a long turret widens, a wide one lengthens, and only the height is capped.
local SQUAT_MIN, SQUAT_MAX, SQUAT_TALL, TURRET_MARGIN = 1.0, 1.3, 0.5, 4
Style.SQUAT_MIN, Style.SQUAT_MAX, Style.SQUAT_TALL = SQUAT_MIN, SQUAT_MAX, SQUAT_TALL
Style.EGG_FRONT = EGG_FRONT

--- Bring a genome's turret to those proportions, in place. Returns the genome.
function Style.Squat(g, grow)
	local length, width = g.tF + g.tR, 2 * g.tW
	local ratio = math.max(SQUAT_MIN, math.min(SQUAT_MAX, length / width))
	local roofWidth = 2 * ((g.hW or BODY.hW) - (g.sideIn or 0) - TURRET_MARGIN)
	local newWidth, newLength
	if grow then
		newWidth = math.max(width, math.min(roofWidth, length / SQUAT_MAX))
		newLength = math.max(length, SQUAT_MIN * newWidth)
	else
		newWidth = math.min(roofWidth, math.sqrt(length * width / ratio))
		newLength = ratio * newWidth
	end
	g.tW, g.tF, g.tR = newWidth / 2, g.tF * newLength / length, g.tR * newLength / length
	if not g.remote then g.tH = math.min(g.tH, SQUAT_TALL * newWidth) end -- a weapon station is no tank turret
	return g
end

-- Real main battle tank proportions, as shares of the hull length (Knowledge-Wiki armored-vehicle-design, tank-form-language):
-- the turret ring 0.38-0.45 back from the nose on a rear-engine tank and 0.55-0.6 on a front-engine one, the hull about
-- half as wide as it is long, the belly half a metre up, the turret about 0.78 as wide as the hull and a third of the height,
-- the gun 0.25-0.42 past the nose.
local RING_FROM_NOSE, RING_FROM_NOSE_FRONT_ENGINE = 0.42, 0.57
-- a design's hull length, from its schools' (GENE_SHORT to GENE_LONG) onto real hulls' (REAL_SHORT to REAL_LONG):
-- 6.5 m (T-64) to 8.4 m (Challenger 2); the T-72 lands near 6.9 m, the Leopard 2 near 7.7 m
local GENE_SHORT, GENE_LONG, REAL_SHORT, REAL_LONG = 242, 282, 256, 331
-- a design's hull half-width, from its schools' (GENE_NARROW to GENE_WIDE) onto real hulls' (REAL_NARROW to REAL_WIDE):
-- 3.35 to 3.76 m wide, whatever the length, as rail transport holds every main battle tank near 3.6 m
local GENE_NARROW, GENE_WIDE, REAL_NARROW, REAL_WIDE = 55, 63, 66, 74
local TURRET_TALLER = 1.4
local HULL_LOWER = 6 -- the hull roof comes down, so the hull side above the tracks is a quarter of the height
local GUN_PAST_NOSE = 0.38
local TURRET_WIDTH = 0.78 -- of the hull's width
Style.GROUND = -86 -- where the chassis stands the vehicle (Chassis.GROUND), in this frame
local CLEARANCE = 20 -- the belly above the ground: about half a metre, as real main battle tanks
local LOWER_GLACIS = 1.2 -- run per rise of the lower front plate, about 50 degrees from vertical
local STERN_KICK = 0.3 -- the lower rear plate rises this share of the hull height up to the idler
local STERN_RISE_MAX = 11 -- keeps the rear powerpack inside (14 does not fit every design)

--- Moves a tank design to real proportions: the turret ring forward, the turret wider and taller, the hull wider, the gun no
--- longer than real guns reach past the nose.
function Style.Proportion(g)
	local dome = g.tt == "dome"
	local gene = (g.z1 - g.z0 - GENE_SHORT) / (GENE_LONG - GENE_SHORT)
	g.z0 = g.z1 - (REAL_SHORT + gene * (REAL_LONG - REAL_SHORT)) -- the hull grows or shrinks at the back
	local length = g.z1 - g.z0
	local ringShare = g.deckFront and RING_FROM_NOSE_FRONT_ENGINE or RING_FROM_NOSE
	g.zc = g.z1 - ringShare * length
	if not dome then g.tH = g.tH * TURRET_TALLER end -- a cast dome stays low
	if not g.deckFront then g.Hy = g.Hy - HULL_LOWER end -- a front engine keeps its high nose
	g.belly = Style.GROUND + CLEARANCE
	g.hW = REAL_NARROW + (Gene(g, "hW") - GENE_NARROW) / (GENE_WIDE - GENE_NARROW) * (REAL_WIDE - REAL_NARROW)
	-- the turret's plan: its width a share of the hull's, its length the design's own proportion of that (square to long)
	local turretLength = g.tF + g.tR
	local lengthPerWidth = max(SQUAT_MIN, min(SQUAT_MAX, turretLength / (2 * g.tW)))
	g.tW = TURRET_WIDTH * g.hW
	local grow = lengthPerWidth * 2 * g.tW / turretLength
	g.tF, g.tR = g.tF * grow, g.tR * grow
	g.gun = min(g.gun, g.z1 + GUN_PAST_NOSE * length - (g.zc + g.tF))
	g.lowerGlacis = LOWER_GLACIS
	g.sternKick = STERN_KICK
	g.sweptBack = dome
	g.castDome = dome
	g.deckOnRoof = true
	g.bustleLoft = true
	g.undercut = not dome
end

-- Faction forms (TOTAL_WARFARE.md stroke G): a body language laid over the class, past what any real school builds, so a
-- side's vehicles are known by their outline before their paint. scale multiplies a gene, add adds to it, set replaces it.
-- alien (Combine): an armoured mantlet, long and low, a pointed nose, steeply sloped sides, a flat turret raked back, a long gun.
-- bunker (Civil Protection): tall flat sides with no slope, a blunt glacis, a square turret with cheek blocks.
-- scrap (Resistance): a short tall box with a blunt nose, an upright square turret, cages over the tracks, rubber skirts.
Style.FORMS = {
	alien = { mantletArmor = "heavy", scale = { z0 = 1.22, glacis = 1.9, noseDrop = 1.4, tH = 0.7, tW = 0.84, tF = 1.3, gun = 1.2 },
		add = { sideIn = 8, Hy = -11, taper = 0.4, rake = 10, tSide = 6 }, set = { skirt = "plain", addon = "none", slat = false } },
	bunker = { scale = { glacis = 0.7, tH = 1.2, hW = 1.08, tW = 1.1 }, add = { Hy = 6, cheek = 8 },
		set = { sideIn = 0, taper = 0.05, rake = 0, tSide = 0, skirt = "panels" } },
	scrap = { scale = { z0 = 0.9, glacis = 0.4, noseDrop = 0.55, tH = 1.4, hW = 0.94 }, add = { Hy = 14 },
		set = { sideIn = 0, taper = 0, rake = 0, tSide = 0, lift = 0, slat = true, skirt = "rubber", addon = "none" } },
}

-- Gun-first design (tier 2 and up; AbramsX, T-14 Armata, KF51): the gun and its autoloader are designed first and the
-- rest follows. An autoloader drops the loader, so the turret is unmanned and shrinks to wrap the gun, its breech and
-- ready rounds (narrower and lower than a manned turret); the three crew sit abreast in an armoured capsule in the hull
-- front, apart from the ammunition; the armour goes where the crew are (Plates.Mesh: the hull front is the capsule's,
-- Slabs.ARMOUR_MM.capsule) and round the gun (cheeks), and the turret's saved weight lowers the profile.
local GUN_FIRST_WIDTH, GUN_FIRST_HEIGHT = 0.6, 0.72 -- the turret's width, of a manned turret's (Proportion), and height
Style.GUN_FIRST_TIER = 2

--- Makes a tank genome gun-first, in place.
function Style.GunFirst(g)
	g.unmanned, g.autoload, g.gunFirst = true, true, true
	g.tW, g.tH = g.tW * GUN_FIRST_WIDTH, g.tH * GUN_FIRST_HEIGHT
	g.collar = 0
	return g
end

--- Lays a faction form (Style.FORMS) over a genome, in place.
function Style.Form(g, name)
	local form = Style.FORMS[name]
	if not form then return g end
	for k, factor in pairs(form.scale or {}) do g[k] = Gene(g, k) * factor end
	for k, addend in pairs(form.add or {}) do g[k] = Gene(g, k) + addend end
	for k, value in pairs(form.set or {}) do g[k] = value end
	if form.mantletArmor then g.mantletArmor = form.mantletArmor end
	g.form = name
	return g
end

--- A vehicle of a class: Style.Mix (opts: schools, doctrine) with the class template laid over it; a tank of opts.tier
--- Style.GUN_FIRST_TIER or more designed gun-first (Style.GunFirst); then the faction form (opts.form, Style.FORMS) if
--- any. opts.class defaults to "tank". Deterministic for a seed.
function Style.Vehicle(seed, opts)
	opts = opts or {}
	local g = Style.Mix(seed, opts)
	local name = opts.class or "tank"
	local template = Style.CLASSES[name]
	local function Sorted(t) -- a fixed order, so the jitter draws are the same every run
		local keys = {}
		for k in pairs(t) do keys[#keys + 1] = k end
		table.sort(keys)
		return keys
	end
	local rand = Rng(seed * 7 + 3)
	for _, k in ipairs(Sorted(template)) do
		local v = template[k]
		if type(v) == "number" and v ~= 0 and not UNJITTERED[k] then v = v * (0.94 + rand() * 0.12) end
		g[k] = v
	end
	if template.troops or template.cargo then
		local plan = Style.CARRIER_PLANS[floor(rand() * #Style.CARRIER_PLANS) + 1]
		for _, k in ipairs(Sorted(plan)) do g[k] = plan[k] * (0.92 + rand() * 0.16) end
	end
	if name == "tank" then Style.Proportion(g) end
	if g.tShare then -- the turret's width a share of the hull's (real IFVs 0.6-0.8), its plan kept
		local grow = g.tShare * g.hW / g.tW
		g.tW, g.tF, g.tR = g.tW * grow, g.tF * grow, g.tR * grow
	end
	if name == "tank" and (opts.tier or 0) >= Style.GUN_FIRST_TIER then Style.GunFirst(g) end
	Style.Form(g, opts.form)
	if template.troops or template.cargo then -- a form may lengthen a carrier's glacis only as far as the longest carrier plan's
		local longest = 0
		for _, plan in ipairs(Style.CARRIER_PLANS) do longest = max(longest, plan.glacis) end
		g.glacis = min(g.glacis, longest)
	end
	Style.Squat(g)
	if template.rearTurret then g.zc = g.z0 + g.tR + 6 end
	g.class = name
	return g
end

-- Control points ------------------------------------------------------------------------------------------------------
-- Hull section: { z, bottom y, roof y, half-width at the track guard, half-width at the roof }.
-- Turret section: { z, half-width low, half-width high, y low, y high }.
-- Lower tiers are the same design, less developed: tier 0 boxes, tier 1 a short glacis, tier 2 as intended, tier 3 with
-- the upgrade package (wedge add-on and longer gun on a wedge school, nothing else changes the shape here).
local TIER_SCALE = { 0, 0.5, 1, 1 }
-- the mantlet block (the kit's gun hangs in it): how far it stands out of the turret face, its height as a share of the
-- turret's either side of the gun (GUN_HEIGHT up the turret, as Style.GunPivot), the seam to the cheeks, the least cheek
local MANTLET_DEPTH, MANTLET_HALF_HEIGHT, GUN_HEIGHT, MANTLET_SEAM, CHEEK_MIN = 14, 0.31, 0.46, 2, 8
-- a supply carrier's cargo box: its share of the hull length from the rear plate, its height, in from the hull side
local CARGO_SHARE, CARGO_HEIGHT, CARGO_INSET = 0.55, 30, 0
-- twin guns' side pods: half their size round the gun, and the share of the turret's length they run back from its front
local POD_HALF, POD_SHARE = 6, 0.6
local MIN_VOL = 3
-- The anti-aircraft search radar: a flat antenna about 1.5 m wide on a short mast at the turret rear (Gepard, Tunguska)
local RADAR_HALF_WIDTH, RADAR_HEIGHT, RADAR_THICK, RADAR_MAST = 30, 20, 4, 10

-- An eastern cast turret in plan: widest just ahead of the ring, the sides sweeping back to a narrow rear and rounding
-- in to the front ({ share of tR or tF from the ring, share of the width }).
-- Its cross-section: steep sides up to a shoulder, then rounding in to a narrow crown that falls to the front and back.
local DOME_SHOULDER_Y, DOME_SHOULDER_W, DOME_CROWN_W, DOME_CROWN_DROP = 0.55, 0.94, 0.55, 0.35
local SWEPT_BACK = { { -1, 0.5 }, { -0.6, 0.72 }, { -0.15, 0.92 }, { 0.3, 1 }, { 0.72, 0.9 }, { 1, 0.58 } }
-- A western bustle lofted into the turret (tanks): its width share, how far its roof drops and its floor rises (share of height)
local BUSTLE_NARROW, BUSTLE_DROP, BUSTLE_UNDERCUT = 0.95, 2, 0.2
local WEDGE_TIP = 0.3 -- how much of the turret front's width the wedge arrows keep at their tips
local NOSE_FACE = 6 -- height of the nose face where the upper and lower glacis meet (above the front armour's thickness)
local LOWER_PLATE_MAX = 0.8 -- the lower plate runs back at most this share of the glacis

-- The nose cut to a line: the upper glacis runs on down to a nose NOSE_FACE tall, and a lower plate rises to it from the
-- belly, running back runPerRise for each unit it rises. The nose stays above the track guard. The section where the lower plate starts lies on the upper
-- glacis, so that keeps its angle.
local function PointedNose(hull, runPerRise, glacisLen, guard)
	local nose, glacisTop = hull[#hull], hull[#hull - 1]
	local z1, roof = nose[1], max(nose[3], guard + NOSE_FACE) -- the fenders run to the nose with a face as tall as it
	local belly = glacisTop[2]
	local noseBelly = roof - NOSE_FACE
	local lowerRun = min((noseBelly - belly) * runPerRise, LOWER_PLATE_MAX * glacisLen)
	local along = 1 - lowerRun / glacisLen
	local lowerTop = glacisTop[3] + (roof - glacisTop[3]) * along
	local lowerWidth = glacisTop[5] + (nose[5] - glacisTop[5]) * along
	hull[#hull] = { z1 - lowerRun, belly, lowerTop, nose[4], lowerWidth }
	hull[#hull + 1] = { z1, noseBelly, roof, nose[4], nose[5] }
	return hull
end

local UNDERCUT_HEIGHT = 0.3 -- of the turret's height: the undercut stays below the gun (0.46 up) and its mantlet
local UNDERCUT_RUN = 0.6 -- run back per unit of height, about 30 degrees from vertical

-- The turret's front cut under the gun: a new section UNDERCUT_RUN times the cut's height back from the front keeps the
-- full floor, and the front section's floor rises by the cut's height, so the plate between slopes back to the ring.
local function TurretUndercut(tur, height)
	local front, behind = tur[#tur], tur[#tur - 1]
	local run = min(UNDERCUT_RUN * height, 0.5 * (front[1] - behind[1]))
	local along = 1 - run / (front[1] - behind[1])
	local function Lerp(i) return behind[i] + (front[i] - behind[i]) * along end
	tur[#tur] = { front[1] - run, Lerp(2), Lerp(3), behind[4], Lerp(5) }
	tur[#tur + 1] = { front[1], front[2], front[3], front[4] + height, front[5] }
	return tur
end

--- The sections a genome becomes at a research tier (0-3). Returns the hull and turret sections, the gun length, the
--- wedge sections (tier 3 wedge add-ons), the turret's own numbers (T) and the nose and roof heights the fittings use.
function Style.Shape(g, tier)
	local tierScale = TIER_SCALE[tier + 1]
	local hy, h = g.Hy, g.tH
	local z0, z1 = g.z0, g.z1
	local glacisLen = g.glacis * (tier == 1 and 0.75 or tierScale)
	local sideInset = g.sideIn * tierScale
	local zc = g.zc
	local turW = g.tW
	-- The drawn barrel is the ACF gun's own (Chassis.GUNS: its model's reach at this tier's calibre) from where it leaves the
	-- turret: the gun's origin sits 4 in behind the turret front and the drawn barrel starts 7 in ahead of it (Chassis
	-- BREECH_IN, BARREL_START), so the drawn muzzle is the gun's. Without the chassis loaded, the genome's length.
	local guns = TW.Chassis and TW.Chassis.GUNS
	local gun = guns and guns[g.class]
	local caliber = gun and gun.calibers[tier + 1]
	local gunLen = caliber and max(6, gun.muzzle * caliber / gun.base - 11) or g.gun
	local hW, belly, guard = Gene(g, "hW"), Gene(g, "belly"), Gene(g, "guard")
	local hullLow = hW - 22 -- the hull's half-width below the track guard
	local collar = tier >= 1 and Gene(g, "collar") or 0
	local turBottom, turTop = hy + collar, hy + collar + h -- the turret sits on its ring
	local hull, tur, wedges = {}, {}, {}
	local ringW

	if tier == 0 then
		hull = { { z0, belly, hy, hW, hW }, { z1, belly, hy, hW, hW } }
	else
		local sternRise = g.sternKick and min(STERN_RISE_MAX, g.sternKick * (hy - belly)) or 3 -- the lower rear plate's rise
		hull = {
			{ z0, belly + sternRise * tierScale, hy - g.rearDrop * tierScale, hW, hW - sideInset - 1 },
			{ z0 + 15, belly, hy, hW, hW - sideInset },
			{ z1 - glacisLen, belly, hy, hW, hW - sideInset },
			-- a carrier's low roof and deep glacis: the nose roof stays above the track guard, or the plate under the fender
			-- twists inside out
			{ z1, belly + g.noseLift, max(hy - g.noseDrop, g.class and g.class ~= "tank" and guard + 4 or -math.huge), hW, hW - sideInset * 0.5 },
		}
		if g.lowerGlacis then hull = PointedNose(hull, g.lowerGlacis, glacisLen, guard) end
	end

	if g.tt == "dome" then
		if tier == 0 then
			tur = { { zc - g.tR * 0.7, turW * 0.9, turW * 0.9, turBottom, turTop }, { zc + g.tF * 0.85, turW * 0.9, turW * 0.9, turBottom, turTop } }
			ringW = turW * 0.9
		else
			local profile
			if g.sweptBack then
				profile = SWEPT_BACK
			elseif tier == 1 then
				profile = { { -1, 0.48 }, { -0.55, 0.94 }, { 0.5, 0.94 }, { 1, 0.45 } }
			else
				profile = { { -1, 0.42 }, { -0.74, 0.79 }, { -0.3, 1 }, { 0.3, 1 }, { 0.74, 0.79 }, { 1, 0.42 } }
			end
			local height = turTop - turBottom
			for i, point in ipairs(profile) do
				local along, width = point[1], turW * point[2]
				local z = zc + along * (along < 0 and g.tR or g.tF)
				if g.castDome then
					local crown = turTop - DOME_CROWN_DROP * height * along * along
					tur[i] = { z, width, max(4, width * DOME_CROWN_W), turBottom, crown, width * DOME_SHOULDER_W,
						turBottom + DOME_SHOULDER_Y * height }
				else
					local edge = (i == 1 or i == #profile) and 2 or 0
					tur[i] = { z, width, max(4, width * 0.7 - 1), turBottom, turTop - edge }
				end
			end
			ringW = turW * 0.69
		end
	else
		-- tier 0 is a box turret no longer than it is wide, unless the parts inside need more (tRmin, set by the fit)
		local tR = tier == 0 and min(g.tR, max(turW, g.tRmin or 0)) or g.tR
		local taperFrac = g.taper * (tier == 0 and 0 or tier == 1 and 0.4 or 1)
		local rakeDrop = tier >= 2 and g.rake or 0
		local sideCut = g.tSide * tierScale
		local liftH = tier >= 2 and g.lift or 0
		local frontW = turW * (1 - taperFrac)
		local bodyBack = min(tR - 6, turW * 1.1)
		local lowFrac = tier == 0 and 1 or 0.85
		tur = {
			{ zc - tR, turW * lowFrac, turW * lowFrac - sideCut, turBottom + liftH, turTop - (tier >= 2 and 1 or 0) },
			{ zc - bodyBack, turW, turW - sideCut, turBottom, turTop },
			{ zc + g.tF * (1 - (taperFrac > 0 and 0.55 or 0.02)), turW, turW - sideCut, turBottom, turTop },
			{ zc + g.tF, frontW, frontW - sideCut, turBottom, turTop - rakeDrop },
		}
		ringW = turW - sideCut
		local bustle = tier >= 2 and g.bustleLoft and Gene(g, "bbox") or 0
		if bustle > 0 then -- the bustle as the turret's own rear: a little narrower and lower, its floor rising over the deck
			local rear = tur[1]
			table.insert(tur, 1, { rear[1] - bustle, rear[2] * BUSTLE_NARROW, rear[3] * BUSTLE_NARROW, rear[4] + BUSTLE_UNDERCUT * h,
				rear[5] - BUSTLE_DROP })
		end
		if g.undercut and tier >= 2 then tur = TurretUndercut(tur, UNDERCUT_HEIGHT * h) end
		if tier == 3 and g.addon == "wedge" and frontW > 17 then
			if not caliber then gunLen = g.gun * 1.17 end
			local wedgeZ, wedgeW = zc + g.tF, frontW - sideCut
			local low, high = turBottom + 1, turTop - rakeDrop
			local tipW = 10 + max(4, WEDGE_TIP * (frontW - 10)) -- the arrows' tips, a share of the front's width
			-- every section's outer edge leans as the turret front's does, so the outer faces are flat, not twisted
			local lean = (wedgeW - frontW) / (high - low)
			for _, side in ipairs({ -1, 1 }) do
				-- The wedge arrows: a mirrored pair of thin sections stepping back from the turret front.
				local function Arrow(z, bottomW, y0, y1)
					local topW = max(10.5, bottomW + lean * (y1 - y0))
					if side > 0 then return { z = z, pts = { { 10, y0 }, { bottomW, y0 }, { topW, y1 }, { 10, y1 } } } end
					return { z = z, pts = { { -bottomW, y0 }, { -10, y0 }, { -10, y1 }, { -topW, y1 } } }
				end
				wedges[#wedges + 1] = {
					Arrow(wedgeZ, frontW + 1, low, high),
					Arrow(wedgeZ + 18, frontW + 3, low + 1, high - 1),
					Arrow(wedgeZ + 40, tipW, low + 3, high - 5),
				}
			end
		end
	end

	local frontZ, rearZ = tur[#tur][1], tur[1][1]
	local turFrontW = tur[#tur][2]
	local mantlet = max(12, min(22, turFrontW * 2 - 5))

	-- Separate volumes, each a mirrored box { name, z0, z1, xIn, xOut, y0, y1 } (xIn 0 is one box across the middle).
	-- Tier 0 is blocks over the components; the ring and deck come with tier 1, cheek blocks and the bustle box with tier 2.
	-- A volume thinner than MIN_VOL on any axis is left out: a blend of "none" and "some" gives slivers, not parts.
	local vols = {}
	local function Vol(name, zFrom, zTo, xIn, xOut, yFrom, yTo)
		if zTo - zFrom >= MIN_VOL and xOut - xIn >= MIN_VOL and yTo - yFrom >= MIN_VOL then
			vols[#vols + 1] = { name = name, z0 = zFrom, z1 = zTo, xIn = xIn, xOut = xOut, y0 = yFrom, y1 = yTo }
		end
	end
	if collar > 0 then Vol("collar", zc - ringW * 0.9, zc + ringW * 0.9, 0, ringW * 0.9, hy, turBottom) end
	local deck = tier >= 1 and Gene(g, "deck") or 0
	if deck > 0 then
		local len, deckW = Gene(g, "deckLen"), hW - sideInset - 4
		if g.deckFront then -- the engine in the nose: a raised deck from the turret front toward the glacis (onto it but
			-- for deckOnRoof, which keeps the deck on the flat roof)
			local deckEnd = g.deckOnRoof and z1 - glacisLen or z1 - 10
			Vol("deck", frontZ + 2, min(deckEnd, frontZ + 2 + len), 0, deckW, hy, hy + deck)
		else
			Vol("deck", z0 + 15, z0 + 15 + len, 0, deckW, hy, hy + deck)
		end
	end
	-- The gun mantlet: its own block round the gun, set apart from the turret face by a seam, with cheek blocks either side
	-- (every slab turret from tier 1 has them). The cheeks are the thick armour round the gun; the mantlet and the turret
	-- face behind it, the gun's opening, are thin unless the design armours them (mantletArmor = "heavy"; Plates.Mesh).
	-- Twin guns (anti-aircraft) and weapon stations have no mantlet block.
	local mantletBody = tier >= 1 and not g.remote and not g.twin
	if mantletBody then
		local gunY = turBottom + h * GUN_HEIGHT
		-- a raked turret face lies behind its front edge at the gun's height: the block reaches back into that face, so it
		-- never stands off in front of the turret
		local face = frontZ
		for z = frontZ, rearZ, -0.5 do
			local sec = Style.SectionAt(tur, z)
			local half = sec and Style.TurretHalf(sec, gunY)
			if half and half > 1 then face = z break end
		end
		Vol("mantlet", min(frontZ, face) - 2, frontZ - 2 + MANTLET_DEPTH, 0, mantlet / 2, gunY - h * MANTLET_HALF_HEIGHT, gunY + h * MANTLET_HALF_HEIGHT)
	end
	if g.twin then -- twin guns either side of the turret ride in pods built onto its sides (Gepard), not in the air
		local inner = math.huge
		for _, sec in ipairs(tur) do inner = min(inner, sec[2], sec[3]) end
		local gunY, podX = turBottom + h * GUN_HEIGHT, (g.twin and ringW + 4) + POD_HALF
		Vol("gunPods", frontZ - POD_SHARE * (frontZ - rearZ), frontZ + 4, max(2, inner - 2), podX, gunY - POD_HALF, gunY + POD_HALF)
	end
	local cheek = tier >= 2 and Gene(g, "cheek") or 0
	if mantletBody then cheek = max(cheek, CHEEK_MIN) end
	if cheek > 0 and g.tt ~= "dome" then
		local front = tur[#tur]
		Vol("cheeks", frontZ, frontZ + cheek, mantlet / 2 + MANTLET_SEAM, front[3], turBottom + 1, front[5])
	end
	if g.cargo then -- the cargo box: a raised armoured box over the rear of the hull, what a supply carrier is known by
		Vol("cargo", z0 + 4, min(z0 + 4 + CARGO_SHARE * (z1 - z0), rearZ - 4), 0, hW - sideInset - CARGO_INSET, hy, hy + CARGO_HEIGHT) -- clear of the weapon station
	end
	if tier >= 2 then
		local bbox = Gene(g, "bbox")
		local rear = tur[1]
		if bbox > 0 and not g.bustleLoft then Vol("bustle", rearZ - bbox, rearZ + 2, 0, turW * 0.8, rear[4] + 2, rear[5] - 3) end
	end
	if g.radar and tier >= 1 then
		local mastZ, antennaY = rearZ + 10, turTop + RADAR_MAST
		Vol("radarMast", mastZ - 3, mastZ + 3, 0, 3, turTop, antennaY)
		Vol("radar", mastZ - RADAR_THICK / 2, mastZ + RADAR_THICK / 2, 0, min(RADAR_HALF_WIDTH, turW), antennaY, antennaY + RADAR_HEIGHT)
	end
	local smokeOffset
	if g.tt == "dome" then smokeOffset = -9 else smokeOffset = g.tF * ((tier >= 2 and g.taper > 0.2) and 0.3 or 0.5) end
	local turretInfo = {
		h = h, zf = frontZ, zr = rearZ, zc = zc, rw = ringW, rearW = tur[1][3], dome = g.tt == "dome", smk = smokeOffset,
	}
	local nose = hull[#hull]
	return {
		hull = hull, tur = tur, T = turretInfo, Hy = hy, wedges = wedges, barrel = gunLen, W = hW, z0 = z0, z1 = z1,
		lowW = hullLow, guard = guard, TurY = turBottom, vols = vols,
		gunX = g.twin and ringW + 4 or 0, -- twin guns sit either side of the turret
		noseY = (nose[2] + min(nose[3], guard)) / 2,
		mant = mantlet,
		mantlet = mantletBody and (g.mantletArmor or "thin") or nil, -- the mantlet block's armour (Plates.Mesh)
		gunFirst = g.gunFirst, -- a crew capsule in the hull front (Style.GunFirst, Plates.Mesh)
		roofZ = tier == 0 and z1 or z1 - glacisLen,
		bigWheels = g.kit == "east", -- large road wheels carrying the track's upper run, no return rollers (T-55, T-62)
	}
end

-- Silhouettes (VEHICLE_GEN.md G3) ---------------------------------------------------------------------------------------
-- Three orthographic masks of hull, turret and gun (side z-y, top x-z, front x-y) on a fixed grid in game units, so size
-- counts as well as shape: a light tank and a heavy one of the same proportions are told apart. The distance of two designs
-- is 1 - shared/covered cells per view, averaged over the views: 0 for the same silhouette, 1 for silhouettes that never
-- overlap. Running gear and fittings are left out: every design has the same tracks, and fittings do not set the outline.
local CELL = 4
local GRID = { x0 = -72, x1 = 72, y0 = -92, y1 = 36, z0 = -164, z1 = 324 }
local NX, NY, NZ = (GRID.x1 - GRID.x0) / CELL, (GRID.y1 - GRID.y0) / CELL, (GRID.z1 - GRID.z0) / CELL
local GUN_R = 3.4 -- barrel radius (the prototype's)
Style.SILHOUETTE_CELL = CELL

-- The section a loft passes through at z (fields interpolated between the two neighbours), or nil outside it.
local function SectionAt(sections, z)
	for i = 1, #sections - 1 do
		local lo, hi = sections[i], sections[i + 1]
		if z >= lo[1] and z <= hi[1] then
			local frac = hi[1] > lo[1] and (z - lo[1]) / (hi[1] - lo[1]) or 0
			local sec = {}
			for k = 1, #lo do sec[k] = lo[k] + (hi[k] - lo[k]) * frac end
			return sec
		end
	end
end

-- Hull half-width at height y in a hull section (the loft's outline: the lower hull below the track guard, guard to roof
-- above).
local function HullHalf(sec, y, low, guard)
	if y < sec[2] or y > sec[3] then return nil end
	if y <= guard then return low end
	if sec[3] <= guard then return nil end
	return max(low, sec[4] + (sec[5] - sec[4]) * (y - guard) / (sec[3] - guard))
end

-- Turret half-width at height y in a turret section: a trapezoid from its low to its high width, through the shoulder
-- (fields 6 and 7) when it has one.
local function TurretHalf(sec, y)
	if y < sec[4] or y > sec[5] then return nil end
	local function Between(w0, y0, w1, y1) return w0 + (w1 - w0) * (y - y0) / max(1e-9, y1 - y0) end
	if not sec[6] then return Between(sec[2], sec[4], sec[3], sec[5]) end
	if y <= sec[7] then return Between(sec[2], sec[4], sec[6], sec[7]) end
	return Between(sec[6], sec[7], sec[3], sec[5])
end

--- The three masks of a design at a tier: { side = {}, top = {}, front = {} }, each a flat array of true/false cells.
function Style.Silhouette(g, tier)
	local shape = Style.Shape(g, tier)
	local gunY, gunZ0 = shape.TurY + shape.T.h * 0.46, shape.T.zf + 7
	local gunZ1 = gunZ0 + shape.barrel
	local side, top, front, frontHalf = {}, {}, {}, {}
	for yi = 1, NY do frontHalf[yi] = -1 end
	for zi = 1, NZ do
		local z = GRID.z0 + (zi - 0.5) * CELL
		local hullSec, turSec = SectionAt(shape.hull, z), SectionAt(shape.tur, z)
		local inGun = z >= gunZ0 and z <= gunZ1
		for yi = 1, NY do
			local y = GRID.y0 + (yi - 0.5) * CELL
			local hullHalf = hullSec and HullHalf(hullSec, y, shape.lowW, shape.guard)
			local turHalf = turSec and TurretHalf(turSec, y)
			side[(zi - 1) * NY + yi] = (hullHalf or turHalf or (inGun and abs(y - gunY) <= GUN_R)) and true or false
			if hullHalf and hullHalf > frontHalf[yi] then frontHalf[yi] = hullHalf end
			if turHalf and turHalf > frontHalf[yi] then frontHalf[yi] = turHalf end
		end
		local topHalf = -1
		if hullSec then topHalf = max(shape.lowW, hullSec[4], hullSec[5]) end
		if turSec then topHalf = max(topHalf, turSec[2], turSec[3]) end
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			top[(zi - 1) * NX + xi] = abs(x) <= topHalf or (inGun and abs(abs(x) - shape.gunX) <= GUN_R)
		end
	end
	for yi = 1, NY do
		local y = GRID.y0 + (yi - 0.5) * CELL
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			front[(yi - 1) * NX + xi] = abs(x) <= frontHalf[yi] or (abs(x) - shape.gunX) ^ 2 + (y - gunY) ^ 2 <= GUN_R * GUN_R
		end
	end
	-- the separate volumes: boxes, marked straight into each view
	for _, v in ipairs(shape.vols) do
		for zi = 1, NZ do
			local z = GRID.z0 + (zi - 0.5) * CELL
			if z >= v.z0 and z <= v.z1 then
				for yi = 1, NY do
					local y = GRID.y0 + (yi - 0.5) * CELL
					if y >= v.y0 and y <= v.y1 then side[(zi - 1) * NY + yi] = true end
				end
				for xi = 1, NX do
					local absX = abs(GRID.x0 + (xi - 0.5) * CELL)
					if absX >= v.xIn and absX <= v.xOut then top[(zi - 1) * NX + xi] = true end
				end
			end
		end
		for yi = 1, NY do
			local y = GRID.y0 + (yi - 0.5) * CELL
			if y >= v.y0 and y <= v.y1 then
				for xi = 1, NX do
					local absX = abs(GRID.x0 + (xi - 0.5) * CELL)
					if absX >= v.xIn and absX <= v.xOut then front[(yi - 1) * NX + xi] = true end
				end
			end
		end
	end
	return { side = side, top = top, front = front }
end

local VIEWS = { "side", "top", "front" }

--- Silhouette distance of two mask sets (Style.Silhouette): 0 the same, 1 nothing shared; mean of the three views.
function Style.Distance(a, b)
	local sum = 0
	for _, view in ipairs(VIEWS) do
		local maskA, maskB = a[view], b[view]
		local both, either = 0, 0
		for i = 1, #maskA do
			if maskA[i] or maskB[i] then
				either = either + 1
				if maskA[i] and maskB[i] then both = both + 1 end
			end
		end
		sum = sum + (either > 0 and 1 - both / either or 0)
	end
	return sum / #VIEWS
end

--- Where the gun elevates: the mantlet's centre, as the prototype hangs the gun (the kit draws it there, the chassis puts
--- its trunnion there). A shape that carries its own pivot (one derived from a packed design) keeps it.
function Style.GunPivot(shape)
	if shape.pivot then return shape.pivot end
	local t = shape.T
	return { x = 0, y = shape.TurY + t.h * GUN_HEIGHT, z = t.zf + 3 }
end

--- A coarse armour model of a shape for the mount validator (sv_mount.lua): the hull to its roof width, the turret to its
--- ring width, and every separate volume, as axis-aligned boxes.
function Style.Boxes(shape)
	local roofW = shape.hull[#shape.hull > 2 and 2 or 1][5]
	local t = shape.T
	local boxes = {
		{ min = { x = -roofW, y = shape.hull[2][2], z = shape.z0 }, max = { x = roofW, y = shape.Hy, z = shape.z1 } },
		{ min = { x = -t.rw, y = shape.TurY, z = t.zr }, max = { x = t.rw, y = shape.TurY + t.h, z = t.zf } },
	}
	for _, v in ipairs(shape.vols) do
		if v.xIn == 0 then
			boxes[#boxes + 1] = { min = { x = -v.xOut, y = v.y0, z = v.z0 }, max = { x = v.xOut, y = v.y1, z = v.z1 } }
		else
			boxes[#boxes + 1] = { min = { x = v.xIn, y = v.y0, z = v.z0 }, max = { x = v.xOut, y = v.y1, z = v.z1 } }
			boxes[#boxes + 1] = { min = { x = -v.xOut, y = v.y0, z = v.z0 }, max = { x = -v.xIn, y = v.y1, z = v.z1 } }
		end
	end
	return boxes
end

-- The loft's outline at a point, for the components-first fit (sv_layout.lua).
Style.SectionAt, Style.HullHalf, Style.TurretHalf = SectionAt, HullHalf, TurretHalf
