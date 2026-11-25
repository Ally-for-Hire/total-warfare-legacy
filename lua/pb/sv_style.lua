-- Vehicle style genome (dev/docs/VEHICLE_GEN.md, task G1): the seven design schools as data, mixing two of them, the
-- research tier, and the control points a hull and turret are lofted through. Pure Lua with no engine calls, so
-- dev/tests/run_tests.lua covers it. The numbers are the ones dev/prototypes/tank_style_generator.html computes; the
-- fixture dev/tests/style_fixture.lua (written by dev/tools/style_fixture.js) holds that output for every school at
-- every tier, and the test compares against it.

PB = PB or {}
PB.Style = PB.Style or {}
local Style = PB.Style

local abs, floor, max, min = math.abs, math.floor, math.max, math.min

-- A genome: about twenty numbers and a few choices. Units are game units; the hull is 120 wide (half-width 60).
Style.SCHOOLS = { "slab", "desert", "arrow", "heavy", "dome", "unmanned", "front" }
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
}

-- Body genes (VEHICLE_GEN.md G4): hull size and the separate volumes. A missing gene takes the value here, the prototype's
-- single body plan, so a genome without body genes keeps the prototype's shape. hW: hull half-width at the track guard;
-- belly: hull bottom (ground clearance); guard: track guard height; cheek: length of the cheek blocks either side of the
-- mantlet; collar: turret ring height (lifts the turret); deck, deckLen: raised engine deck height and length (deckFront
-- puts it ahead of the turret); bbox: length of a separate bustle box behind the turret.
Style.BODY = { hW = 60, belly = -60, guard = -37, cheek = 0, collar = 0, deck = 0, deckLen = 70, bbox = 0 }
local BODY = Style.BODY
local function Gene(g, k)
	local v = g[k]
	if v == nil then return BODY[k] end
	return v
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
local UNJITTERED = { zc = true, Hy = true, z0 = true, z1 = true }

-- Seeded generator, the prototype's LCG (32-bit, so the same seed gives the same genome in either language).
local function Rng(seed)
	local s = seed
	return function()
		s = (s * 1664525 + 1013904223) % 4294967296
		return s / 4294967296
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
	local r = Rng(seed)
	local keys = opts and opts.schools or Style.SCHOOLS
	local pValue = Style.DATA[keys[floor(r() * #keys) + 1]]
	local qValue = pValue
	while qValue == pValue and #keys > 1 do qValue = Style.DATA[keys[floor(r() * #keys) + 1]] end
	local t = 0.25 + r() * 0.5
	local g = {}
	local cat = r() < 0.5 and pValue or qValue
	for k, v in pairs(cat) do g[k] = v end
	if not cat.slat then g.slat = nil end
	for _, k in ipairs(Style.NUM_KEYS) do
		local jitter = UNJITTERED[k] and 1 or 0.94 + r() * 0.12
		g[k] = (Gene(pValue, k) * (1 - t) + Gene(qValue, k) * t) * jitter
	end
	if g.tt == "dome" then
		g.tR = (g.tF + g.tR) / 2 * 0.75
		g.tF = g.tR
		g.tW = min(g.tW, 35)
		g.tH = min(g.tH, 19)
		g.lift = 0
	end
	if g.unmanned then g.tW = min(g.tW, 26) end
	g.wheels = r() < 0.5 and pValue.wheels or qValue.wheels
	g.skirt = (r() < 0.5 and pValue or qValue).skirt
	g.skirtUp = (r() < 0.5 and pValue or qValue).skirtUp
	g.sprocketFront = (r() < 0.5 and pValue or qValue).sprocketFront
	g.deckFront = (r() < 0.5 and pValue or qValue).deckFront
	g.name = "Mixed design"
	g.ref = string.format("%d%% %s with %d%% %s, seed %d", floor((1 - t) * 100 + 0.5), pValue.name, floor(t * 100 + 0.5), qValue.name, seed)
	local doc = opts and Style.DOCTRINES[opts.doctrine]
	if doc then
		for k, f in pairs(doc.scale or {}) do g[k] = Gene(g, k) * f end
		for k, a in pairs(doc.add or {}) do g[k] = Gene(g, k) + a end
		if g.tt == "dome" then g.tF = g.tR end
		if doc.wheels then g.wheels = max(5, g.wheels + doc.wheels) end
		if doc.skirts and r() < 0.7 then g.skirt = doc.skirts[floor(r() * #doc.skirts) + 1] end
		g.doctrine = opts.doctrine
		g.ref = g.ref .. ", " .. opts.doctrine .. "-first"
	end
	return g
end

-- Vehicle classes (VEHICLE_GEN.md G7): a class is a template over a mixed design. Its genes replace the mix's (jittered
-- about 6%), so a design keeps its school's styling (slopes, skirts, kit) and takes the class's proportions and parts.
-- troops: seats in a rear compartment; remote: a weapon station with nobody in it; twin, radar: anti-aircraft guns either
-- side of the turret and their radar; rearTurret: the gun house at the back of the hull.
Style.CLASSES = {
	tank = {},
	ifv = { Hy = 0, glacis = 50, noseDrop = 30, tt = "slab", tW = 24, tH = 15, tF = 26, tR = 28, taper = 0.25, rake = 3, tSide = 3,
		lift = 0, gun = 100, zc = 0, cheek = 0, bbox = 0, collar = 0, deck = 0, addon = "none", autoload = true, unmanned = false,
		deckFront = true, troops = 6 },
	apc = { Hy = 4, glacis = 40, noseDrop = 34, tt = "slab", tW = 10, tH = 9, tF = 10, tR = 12, taper = 0, rake = 0, tSide = 0,
		lift = 0, gun = 45, zc = 30, cheek = 0, bbox = 0, collar = 0, deck = 0, addon = "none", unmanned = false, remote = true,
		deckFront = true, troops = 8 },
	spg = { Hy = -4, glacis = 60, tt = "slab", tW = 46, tH = 30, tF = 46, tR = 56, taper = 0.15, rake = 2, tSide = 3, lift = 0,
		gun = 240, cheek = 0, bbox = 0, collar = 0, addon = "none", autoload = false, unmanned = false, deckFront = true,
		rearTurret = true },
	aa = { tt = "slab", tW = 36, tH = 24, tF = 30, tR = 40, taper = 0.2, rake = 2, lift = 0, gun = 110, cheek = 0, bbox = 0,
		addon = "none", autoload = true, unmanned = false, twin = true, radar = true },
}
Style.CLASS_ORDER = { "tank", "ifv", "apc", "spg", "aa" }

--- A vehicle of a class: Style.Mix (opts: schools, doctrine) with the class template laid over it. opts.class defaults
--- to "tank". Deterministic for a seed.
function Style.Vehicle(seed, opts)
	opts = opts or {}
	local g = Style.Mix(seed, opts)
	local name = opts.class or "tank"
	local class = Style.CLASSES[name]
	local keys = {}
	for k in pairs(class) do keys[#keys + 1] = k end
	table.sort(keys) -- a fixed order, so the jitter draws are the same every run
	local r = Rng(seed * 7 + 3)
	for _, k in ipairs(keys) do
		local v = class[k]
		if type(v) == "number" and v ~= 0 and not UNJITTERED[k] then v = v * (0.94 + r() * 0.12) end
		g[k] = v
	end
	if class.rearTurret then g.zc = g.z0 + g.tR + 6 end
	g.class = name
	return g
end

-- Control points ------------------------------------------------------------------------------------------------------
-- Hull section: { z, bottom y, roof y, half-width at the track guard, half-width at the roof }.
-- Turret section: { z, half-width low, half-width high, y low, y high }.
-- Lower tiers are the same design, less developed: tier 0 boxes, tier 1 a short glacis, tier 2 as intended, tier 3 with
-- the upgrade package (wedge add-on and longer gun on a wedge school, nothing else changes the shape here).
local TIER_SCALE = { 0, 0.5, 1, 1 }
local MIN_VOL = 3

--- The sections a genome becomes at a research tier (0-3). Returns the hull and turret sections, the gun length, the
--- wedge sections (tier 3 wedge add-ons), the turret's own numbers (T) and the nose and roof heights the fittings use.
function Style.Shape(g, tier)
	local f = TIER_SCALE[tier + 1]
	local hy, h = g.Hy, g.tH
	local z0, z1 = g.z0, g.z1
	local gl = g.glacis * (tier == 1 and 0.75 or f)
	local sIn = g.sideIn * f
	local zc = g.zc
	local w = g.tW
	local barrel = g.gun
	local hW, belly, guard = Gene(g, "hW"), Gene(g, "belly"), Gene(g, "guard")
	local hullLow = hW - 22 -- the hull's half-width below the track guard
	local collar = tier >= 1 and Gene(g, "collar") or 0
	local y0, y1 = hy + collar, hy + collar + h -- the turret sits on its ring
	local hull, tur, wedges = {}, {}, {}
	local rw

	if tier == 0 then
		hull = { { z0, belly, hy, hW, hW }, { z1, belly, hy, hW, hW } }
	else
		hull = {
			{ z0, belly + 3 * f, hy - g.rearDrop * f, hW, hW - sIn - 1 },
			{ z0 + 15, belly, hy, hW, hW - sIn },
			{ z1 - gl, belly, hy, hW, hW - sIn },
			{ z1, belly + g.noseLift, hy - g.noseDrop, hW, hW - sIn * 0.5 },
		}
	end

	if g.tt == "dome" then
		if tier == 0 then
			tur = { { zc - g.tR * 0.7, w * 0.9, w * 0.9, y0, y1 }, { zc + g.tF * 0.85, w * 0.9, w * 0.9, y0, y1 } }
			rw = w * 0.9
		else
			local k
			if tier == 1 then
				k = { { -1, 0.48 }, { -0.55, 0.94 }, { 0.5, 0.94 }, { 1, 0.45 } }
			else
				k = { { -1, 0.42 }, { -0.74, 0.79 }, { -0.3, 1 }, { 0.3, 1 }, { 0.74, 0.79 }, { 1, 0.42 } }
			end
			for i, p in ipairs(k) do
				local edge = (i == 1 or i == #k) and 2 or 0
				local z = zc + p[1] * (p[1] < 0 and g.tR or g.tF)
				tur[i] = { z, w * p[2], max(4, w * p[2] * 0.7 - 1), y0, y1 - edge }
			end
			rw = w * 0.69
		end
	else
		-- tier 0 is a box turret no longer than it is wide, unless the parts inside need more (tRmin, set by the fit)
		local tR = tier == 0 and min(g.tR, max(w, g.tRmin or 0)) or g.tR
		local tp = g.taper * (tier == 0 and 0 or tier == 1 and 0.4 or 1)
		local rk = tier >= 2 and g.rake or 0
		local ts = g.tSide * f
		local lf = tier >= 2 and g.lift or 0
		local wf = w * (1 - tp)
		local bodyR = min(tR - 6, w * 1.1)
		local lowW = tier == 0 and 1 or 0.85
		tur = {
			{ zc - tR, w * lowW, w * lowW - ts, y0 + lf, y1 - (tier >= 2 and 1 or 0) },
			{ zc - bodyR, w, w - ts, y0, y1 },
			{ zc + g.tF * (1 - (tp > 0 and 0.55 or 0.02)), w, w - ts, y0, y1 },
			{ zc + g.tF, wf, wf - ts, y0, y1 - rk },
		}
		rw = w - ts
		if tier == 3 and g.addon == "wedge" and wf > 17 then
			barrel = g.gun * 1.17
			local zf, wt = zc + g.tF, wf - ts
			for _, s in ipairs({ -1, 1 }) do
				-- The wedge arrows: a mirrored pair of thin sections stepping back from the turret front.
				local function q(a, b, c, d)
					if s > 0 then return { a, b, c, d } end
					return { { -b[1], b[2] }, { -a[1], a[2] }, { -d[1], d[2] }, { -c[1], c[2] } }
				end
				wedges[#wedges + 1] = {
					{ z = zf, pts = q({ 10, y0 + 1 }, { wf + 1, y0 + 1 }, { wt + 1, y1 - rk }, { 10, y1 - rk }) },
					{ z = zf + 18, pts = q({ 10, y0 + 2 }, { wf + 3, y0 + 2 }, { wt + 2, y1 - rk - 1 }, { 10, y1 - rk - 1 }) },
					{ z = zf + 40, pts = q({ 10, y0 + 4 }, { 14, y0 + 4 }, { 13, y1 - rk - 5 }, { 10, y1 - rk - 5 }) },
				}
			end
		end
	end

	local zf, zr = tur[#tur][1], tur[1][1]
	local wFront = tur[#tur][2]
	local mant = max(12, min(22, wFront * 2 - 5))

	-- Separate volumes, each a mirrored box { name, z0, z1, xIn, xOut, y0, y1 } (xIn 0 is one box across the middle).
	-- Tier 0 is blocks over the components; the ring and deck come with tier 1, cheek blocks and the bustle box with tier 2.
	-- A volume thinner than MIN_VOL on any axis is left out: a blend of "none" and "some" gives slivers, not parts.
	local vols = {}
	local function Vol(name, za, zb, xIn, xOut, ya, yb)
		if zb - za >= MIN_VOL and xOut - xIn >= MIN_VOL and yb - ya >= MIN_VOL then
			vols[#vols + 1] = { name = name, z0 = za, z1 = zb, xIn = xIn, xOut = xOut, y0 = ya, y1 = yb }
		end
	end
	if collar > 0 then Vol("collar", zc - rw * 0.9, zc + rw * 0.9, 0, rw * 0.9, hy, y0) end
	local deck = tier >= 1 and Gene(g, "deck") or 0
	if deck > 0 then
		local len, deckW = Gene(g, "deckLen"), hW - sIn - 4
		if g.deckFront then -- the engine in the nose: a raised deck from the turret front toward the glacis
			Vol("deck", zf + 2, min(z1 - 10, zf + 2 + len), 0, deckW, hy, hy + deck)
		else
			Vol("deck", z0 + 15, z0 + 15 + len, 0, deckW, hy, hy + deck)
		end
	end
	if tier >= 2 then
		local cheek, bbox = Gene(g, "cheek"), Gene(g, "bbox")
		local front, rear = tur[#tur], tur[1]
		if cheek > 0 and g.tt ~= "dome" then Vol("cheeks", zf, zf + cheek, mant / 2 + 1, front[3], y0 + 1, front[5]) end
		if bbox > 0 then Vol("bustle", zr - bbox, zr + 2, 0, w * 0.8, rear[4] + 2, rear[5] - 3) end
	end
	if g.radar and tier >= 1 then Vol("radar", zr + 4, zr + 18, 0, 6, y1, y1 + 14) end -- the search radar on the turret roof
	local smk
	if g.tt == "dome" then smk = -9 else smk = g.tF * ((tier >= 2 and g.taper > 0.2) and 0.3 or 0.5) end
	local tValue = {
		h = h, zf = zf, zr = zr, zc = zc, rw = rw, rearW = tur[1][3], dome = g.tt == "dome", smk = smk,
	}
	local l = hull[#hull]
	return {
		hull = hull, tur = tur, T = tValue, Hy = hy, wedges = wedges, barrel = barrel, W = hW, z0 = z0, z1 = z1,
		lowW = hullLow, guard = guard, TurY = y0, vols = vols,
		gunX = g.twin and rw + 4 or 0, -- twin guns sit either side of the turret
		noseY = (l[2] + min(l[3], guard)) / 2,
		mant = mant,
		roofZ = tier == 0 and z1 or z1 - gl,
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
local function SectionAt(secs, z)
	for i = 1, #secs - 1 do
		local a, b = secs[i], secs[i + 1]
		if z >= a[1] and z <= b[1] then
			local t = b[1] > a[1] and (z - a[1]) / (b[1] - a[1]) or 0
			local s = {}
			for k = 1, #a do s[k] = a[k] + (b[k] - a[k]) * t end
			return s
		end
	end
end

-- Hull half-width at height y in a hull section (the loft's outline: the lower hull below the track guard, guard to roof
-- above).
local function HullHalf(s, y, low, guard)
	if y < s[2] or y > s[3] then return nil end
	if y <= guard then return low end
	if s[3] <= guard then return nil end
	return max(low, s[4] + (s[5] - s[4]) * (y - guard) / (s[3] - guard))
end

-- Turret half-width at height y in a turret section (a trapezoid from its low to its high width).
local function TurretHalf(s, y)
	if y < s[4] or y > s[5] then return nil end
	return s[2] + (s[3] - s[2]) * (y - s[4]) / max(1e-9, s[5] - s[4])
end

--- The three masks of a design at a tier: { side = {}, top = {}, front = {} }, each a flat array of true/false cells.
function Style.Silhouette(g, tier)
	local shape = Style.Shape(g, tier)
	local gy, gz = shape.TurY + shape.T.h * 0.46, shape.T.zf + 7
	local gz1 = gz + shape.barrel
	local side, top, front, frontHalf = {}, {}, {}, {}
	for yi = 1, NY do frontHalf[yi] = -1 end
	for zi = 1, NZ do
		local z = GRID.z0 + (zi - 0.5) * CELL
		local hs, ts = SectionAt(shape.hull, z), SectionAt(shape.tur, z)
		local gun = z >= gz and z <= gz1
		for yi = 1, NY do
			local y = GRID.y0 + (yi - 0.5) * CELL
			local hh = hs and HullHalf(hs, y, shape.lowW, shape.guard)
			local th = ts and TurretHalf(ts, y)
			side[(zi - 1) * NY + yi] = (hh or th or (gun and abs(y - gy) <= GUN_R)) and true or false
			if hh and hh > frontHalf[yi] then frontHalf[yi] = hh end
			if th and th > frontHalf[yi] then frontHalf[yi] = th end
		end
		local topHalf = -1
		if hs then topHalf = max(shape.lowW, hs[4], hs[5]) end
		if ts then topHalf = max(topHalf, ts[2], ts[3]) end
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			top[(zi - 1) * NX + xi] = abs(x) <= topHalf or (gun and abs(abs(x) - shape.gunX) <= GUN_R)
		end
	end
	for yi = 1, NY do
		local y = GRID.y0 + (yi - 0.5) * CELL
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			front[(yi - 1) * NX + xi] = abs(x) <= frontHalf[yi] or (abs(x) - shape.gunX) ^ 2 + (y - gy) ^ 2 <= GUN_R * GUN_R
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
					local ax = abs(GRID.x0 + (xi - 0.5) * CELL)
					if ax >= v.xIn and ax <= v.xOut then top[(zi - 1) * NX + xi] = true end
				end
			end
		end
		for yi = 1, NY do
			local y = GRID.y0 + (yi - 0.5) * CELL
			if y >= v.y0 and y <= v.y1 then
				for xi = 1, NX do
					local ax = abs(GRID.x0 + (xi - 0.5) * CELL)
					if ax >= v.xIn and ax <= v.xOut then front[(yi - 1) * NX + xi] = true end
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
		local ma, mb = a[view], b[view]
		local both, either = 0, 0
		for i = 1, #ma do
			if ma[i] or mb[i] then
				either = either + 1
				if ma[i] and mb[i] then both = both + 1 end
			end
		end
		sum = sum + (either > 0 and 1 - both / either or 0)
	end
	return sum / #VIEWS
end

--- A coarse armour model of a shape for the mount validator (sv_mount.lua): the hull to its roof width, the turret to its
--- ring width, and every separate volume, as axis-aligned boxes.
function Style.Boxes(shape)
	local roofW = shape.hull[#shape.hull > 2 and 2 or 1][5]
	local T = shape.T
	local boxes = {
		{ min = { x = -roofW, y = shape.hull[2][2], z = shape.z0 }, max = { x = roofW, y = shape.Hy, z = shape.z1 } },
		{ min = { x = -T.rw, y = shape.TurY, z = T.zr }, max = { x = T.rw, y = shape.TurY + T.h, z = T.zf } },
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
