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

-- The numeric genes: a mix blends these, the rest are taken from one parent.
Style.NUM_KEYS = { "z0", "z1", "Hy", "glacis", "noseDrop", "noseLift", "sideIn", "rearDrop", "zc", "tF", "tR", "tW", "tH", "taper",
	"rake", "tSide", "lift", "gun" }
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

local function Copy(from)
	local t = {}
	for k, v in pairs(from) do t[k] = v end
	return t
end

--- A new design from two schools at a random ratio (25-75%), numbers jittered by about 6%, choices taken from a parent.
--- Deterministic for a seed. A dome turret is kept round (its two lengths are one and its width is capped).
function Style.Mix(seed)
	local r = Rng(seed)
	local keys = Style.SCHOOLS
	local pValue = Style.DATA[keys[floor(r() * #keys) + 1]]
	local qValue = pValue
	while qValue == pValue do qValue = Style.DATA[keys[floor(r() * #keys) + 1]] end
	local t = 0.25 + r() * 0.5
	local g = {}
	local cat = r() < 0.5 and pValue or qValue
	for k, v in pairs(cat) do g[k] = v end
	if not cat.slat then g.slat = nil end
	for _, k in ipairs(Style.NUM_KEYS) do
		local jitter = UNJITTERED[k] and 1 or 0.94 + r() * 0.12
		g[k] = (pValue[k] * (1 - t) + qValue[k] * t) * jitter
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
	g.name = "Mixed design"
	g.ref = string.format("%d%% %s with %d%% %s, seed %d", floor((1 - t) * 100 + 0.5), pValue.name, floor(t * 100 + 0.5), qValue.name, seed)
	return g
end

-- Control points ------------------------------------------------------------------------------------------------------
-- Hull section: { z, bottom y, roof y, half-width at the track guard, half-width at the roof }.
-- Turret section: { z, half-width low, half-width high, y low, y high }.
-- Lower tiers are the same design, less developed: tier 0 boxes, tier 1 a short glacis, tier 2 as intended, tier 3 with
-- the upgrade package (wedge add-on and longer gun on a wedge school, nothing else changes the shape here).
local TIER_SCALE = { 0, 0.5, 1, 1 }

--- The sections a genome becomes at a research tier (0-3). Returns the hull and turret sections, the gun length, the
--- wedge sections (tier 3 wedge add-ons), the turret's own numbers (T) and the nose and roof heights the fittings use.
function Style.Shape(g, tier)
	local f = TIER_SCALE[tier + 1]
	local hy, h = g.Hy, g.tH
	local y0, y1 = hy, hy + h
	local z0, z1 = g.z0, g.z1
	local gl = g.glacis * (tier == 1 and 0.75 or f)
	local sIn = g.sideIn * f
	local zc = g.zc
	local w = g.tW
	local barrel = g.gun
	local hull, tur, wedges = {}, {}, {}
	local rw

	if tier == 0 then
		hull = { { z0, -60, hy, 60, 60 }, { z1, -60, hy, 60, 60 } }
	else
		hull = {
			{ z0, -60 + 3 * f, hy - g.rearDrop * f, 60, 60 - sIn - 1 },
			{ z0 + 15, -60, hy, 60, 60 - sIn },
			{ z1 - gl, -60, hy, 60, 60 - sIn },
			{ z1, -60 + g.noseLift, hy - g.noseDrop, 60, 60 - sIn * 0.5 },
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
		local tR = tier == 0 and min(g.tR, w) or g.tR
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
	local smk
	if g.tt == "dome" then smk = -9 else smk = g.tF * ((tier >= 2 and g.taper > 0.2) and 0.3 or 0.5) end
	local tValue = {
		h = h, zf = zf, zr = zr, zc = zc, rw = rw, rearW = tur[1][3], dome = g.tt == "dome", smk = smk,
	}
	local l = hull[#hull]
	return {
		hull = hull, tur = tur, T = tValue, Hy = hy, wedges = wedges, barrel = barrel, W = 60, z0 = z0, z1 = z1,
		noseY = (l[2] + min(l[3], -37)) / 2,
		mant = max(12, min(22, wFront * 2 - 5)),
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

-- Hull half-width at height y in a hull section (the loft's outline: 38 wide below the track guard, guard to roof above).
local function HullHalf(s, y)
	if y < s[2] or y > s[3] then return nil end
	if y <= -37 then return 38 end
	if s[3] <= -37 then return nil end
	return max(38, s[4] + (s[5] - s[4]) * (y + 37) / (s[3] + 37))
end

-- Turret half-width at height y in a turret section (a trapezoid from its low to its high width).
local function TurretHalf(s, y)
	if y < s[4] or y > s[5] then return nil end
	return s[2] + (s[3] - s[2]) * (y - s[4]) / max(1e-9, s[5] - s[4])
end

--- The three masks of a design at a tier: { side = {}, top = {}, front = {} }, each a flat array of true/false cells.
function Style.Silhouette(g, tier)
	local shape = Style.Shape(g, tier)
	local gy, gz = shape.Hy + shape.T.h * 0.46, shape.T.zf + 7
	local gz1 = gz + shape.barrel
	local side, top, front, frontHalf = {}, {}, {}, {}
	for yi = 1, NY do frontHalf[yi] = -1 end
	for zi = 1, NZ do
		local z = GRID.z0 + (zi - 0.5) * CELL
		local hs, ts = SectionAt(shape.hull, z), SectionAt(shape.tur, z)
		local gun = z >= gz and z <= gz1
		for yi = 1, NY do
			local y = GRID.y0 + (yi - 0.5) * CELL
			local hh = hs and HullHalf(hs, y)
			local th = ts and TurretHalf(ts, y)
			side[(zi - 1) * NY + yi] = (hh or th or (gun and abs(y - gy) <= GUN_R)) and true or false
			if hh and hh > frontHalf[yi] then frontHalf[yi] = hh end
			if th and th > frontHalf[yi] then frontHalf[yi] = th end
		end
		local topHalf = -1
		if hs then topHalf = max(38, hs[4], hs[5]) end
		if ts then topHalf = max(topHalf, ts[2], ts[3]) end
		if gun then topHalf = max(topHalf, GUN_R) end
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			top[(zi - 1) * NX + xi] = abs(x) <= topHalf
		end
	end
	for yi = 1, NY do
		local y = GRID.y0 + (yi - 0.5) * CELL
		for xi = 1, NX do
			local x = GRID.x0 + (xi - 0.5) * CELL
			front[(yi - 1) * NX + xi] = abs(x) <= frontHalf[yi] or x * x + (y - gy) ^ 2 <= GUN_R * GUN_R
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
