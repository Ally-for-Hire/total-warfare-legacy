-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Dress form: the drawn outer form of a version 2 tank, derived from its armour, its running gear and a
-- seed. Each drawn body is a convex body of chosen plane normals (glacis, nose, sponson sides, bevels, cheeks, bustle),
-- every plane pushed out to the farthest of the armour's corners (plus Dress.STANDOFF) and of a few guide points the
-- style places (the nose ahead of the armour, the sponsons out over the tracks, the turret's width and bustle). So the
-- armour is always inside what is drawn, and the guide points give each design its own outline. Pure Lua, the generator's
-- frame (x across, y up, z forward, inches), bodies as sv_plates.lua builds them.
TW = TW or {}
local Dress = TW.Dress or {}
TW.Dress = Dress

local cos, max, min, rad, sin, sqrt = math.cos, math.max, math.min, math.rad, math.sin, math.sqrt
local TURRET_FAMILIES = { "wedge", "box", "cast" }
local LOWER_TOP_HIDDEN = 0.99 -- the lower hull's top face lies under the upper hull: not drawn
-- the drawn turret's height over the drawn deck (clears the deck's flat fittings and hatches as it turns), and the
-- sides of the ring that fills it
local RING_GAP, COLLAR_SIDES = 3, 16

local function P(x, y, z) return { x = x, y = y, z = z } end
local function Unit(x, y, z)
	local len = sqrt(x * x + y * y + z * z)
	return P(x / len, y / len, z / len)
end

-- Every corner of a body's faces, once each.
local function Corners(body)
	local out, seen = {}, {}
	for _, face in ipairs(body.faces) do
		for _, p in ipairs(face.corners) do
			local key = string.format("%.3f %.3f %.3f", p.x, p.y, p.z)
			if not seen[key] then seen[key], out[#out + 1] = true, p end
		end
	end
	return out
end

local function Bounds(points)
	local lo, hi = P(math.huge, math.huge, math.huge), P(-math.huge, -math.huge, -math.huge)
	for _, p in ipairs(points) do
		lo.x, lo.y, lo.z = min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)
		hi.x, hi.y, hi.z = max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)
	end
	return lo, hi
end

--- A convex body of the given normals, each plane at the support of the armour corners (pushed out by STANDOFF) and the
--- guide points, cut by the fixed planes `cuts` ({ n, d }). nil when nothing is left.
function Dress.SupportBody(name, normals, armour, guides, cuts)
	local planes = {}
	for _, n in ipairs(normals) do
		local d = -math.huge
		for _, p in ipairs(armour) do d = max(d, n.x * p.x + n.y * p.y + n.z * p.z + Dress.STANDOFF) end
		for _, p in ipairs(guides) do d = max(d, n.x * p.x + n.y * p.y + n.z * p.z) end
		planes[#planes + 1] = { n = n, d = d }
	end
	for _, cut in ipairs(cuts or {}) do planes[#planes + 1] = cut end
	local all = {}
	for _, p in ipairs(armour) do all[#all + 1] = p end
	for _, p in ipairs(guides) do all[#all + 1] = p end
	local lo, hi = Bounds(all)
	local margin = Dress.STANDOFF + 40
	return TW.Plates.Convex(name, planes, { x0 = lo.x - margin, x1 = hi.x + margin, y0 = lo.y - margin, y1 = hi.y + margin,
		z0 = lo.z - margin, z1 = hi.z + margin })
end

--- The style of a seed: the numbers the form takes, each in a band real tanks span.
function Dress.FormStyle(seed)
	local rand = TW.Style.Rng(seed + 7177)
	local function Band(a, b) return a + (b - a) * rand() end
	return {
		noseH = Band(0.38, 0.6), noseExt = Band(4, 14), upperRun = Band(0.16, 0.34), lowerRun = Band(0.07, 0.16),
		bevel = Band(1.5, 5), rearIn = Band(1, 7), rearUnder = Band(4, 14), sponsonLean = Band(0, 14),
		family = TURRET_FAMILIES[math.floor(rand() * #TURRET_FAMILIES) + 1], turretW = Band(0.68, 0.82), aspect = Band(1.1, 1.5), bustle = Band(0.1, 0.35),
		sideLean = Band(12, 26), wedgeExt = Band(6, 18), cheek = Band(24, 40), cheekRun = Band(0.25, 0.45), bustleUnder = Band(0.2, 0.45),
		roofLean = Band(2, 8),
	}
end

-- The hull: a lower body between the tracks (belly, lower glacis, lower rear) and an upper body out over the tracks
-- (sponsons, upper glacis to the nose, bevels, rear plate). Returns one body of both (part "hull").
local function Hull(armour, v, s)
	local lo, hi = Bounds(armour)
	local length, height = hi.z - lo.z, hi.y - lo.y
	local top = hi.y + Dress.STANDOFF
	local guard = v.guard
	local noseY = max(lo.y + s.noseH * height, guard + 2) -- the upper hull, out over the tracks, stays above the fender line
	local noseZ = hi.z + Dress.STANDOFF + s.noseExt
	local outer = max(v.trackOut + 1, hi.x + Dress.STANDOFF) -- the sponsons reach the track's outer edge
	local glacisZ = hi.z - s.upperRun * length -- where the upper glacis meets the roof
	local bellyZ = hi.z - s.lowerRun * length -- where the lower glacis meets the belly
	-- between the tracks: armour wider than this under the fender line stands in the track's space and is left undrawn
	local lowerW = min(hi.x + Dress.STANDOFF, v.trackIn)
	local function Glacis(fromY, fromZ, toY, toZ, up) -- the outward normal of the line (y, z) from -> to, in the yz plane
		local dy, dz = toY - fromY, toZ - fromZ
		local n = up and Unit(0, dz, -dy) or Unit(0, -dz, dy)
		if n.z < 0 then n = P(0, -n.y, -n.z) end
		return n
	end
	-- lower body: guides on the nose line and the belly's front edge; its top is the upper body's floor
	local lowerGuides = { P(lowerW, noseY, noseZ), P(-lowerW, noseY, noseZ), P(lowerW, lo.y, bellyZ), P(-lowerW, lo.y, bellyZ) }
	local lowerNormals = { P(0, -1, 0), P(0, 0, 1), Glacis(noseY, noseZ, lo.y, bellyZ, false),
		Unit(0, -s.rearUnder / height, -1), P(0, 0, -1) }
	local lower = Dress.SupportBody("lower hull", lowerNormals, armour, lowerGuides, { { n = P(0, 1, 0), d = guard + 1 },
		{ n = P(1, 0, 0), d = lowerW }, { n = P(-1, 0, 0), d = lowerW } })
	-- upper body: from the fender line up, out to the sponsons, the glacis from the nose up to the roof
	local lean = rad(s.sponsonLean)
	local upperGuides = { P(outer, guard, noseZ - 4), P(-outer, guard, noseZ - 4), P(outer, noseY, noseZ), P(-outer, noseY, noseZ),
		P(outer - s.bevel, top, glacisZ), P(-(outer - s.bevel), top, glacisZ), P(outer, guard, lo.z - Dress.STANDOFF),
		P(-outer, guard, lo.z - Dress.STANDOFF) }
	local upperNormals = { P(0, 1, 0), P(0, 0, 1), P(0, 0, -1), Unit(cos(lean), sin(lean), 0), Unit(-cos(lean), sin(lean), 0),
		Unit(1, 1, 0), Unit(-1, 1, 0), Glacis(noseY, noseZ, top, glacisZ, true), Unit(0, s.rearIn / height, -1),
		Unit(1, 1, 1), Unit(-1, 1, 1) }
	local upper = Dress.SupportBody("upper hull", upperNormals, armour, upperGuides, { { n = P(0, -1, 0), d = -(guard - 1) } })
	if not (lower and upper) then return nil end
	local faces = {}
	for _, face in ipairs(lower.faces) do
		if face.normal.y < LOWER_TOP_HIDDEN then faces[#faces + 1] = face end
	end
	for _, face in ipairs(upper.faces) do faces[#faces + 1] = face end
	return { name = "hull", part = "hull", faces = faces }
end

-- The ring the turret stands on, filling the gap between the deck and its floor.
local function Collar(z, size, deck)
	local normals, points = { P(0, -1, 0), P(0, 1, 0) }, {}
	for i = 0, COLLAR_SIDES - 1 do
		local a = rad(i * 360 / COLLAR_SIDES)
		normals[#normals + 1] = P(sin(a), 0, cos(a))
		for _, y in ipairs({ deck + Dress.STANDOFF, deck + RING_GAP - Dress.STANDOFF }) do
			points[#points + 1] = P(sin(a) * size / 2, y, z + cos(a) * size / 2)
		end
	end
	local body = Dress.SupportBody("turret", normals, points, {})
	if body then body.part = "turret" end
	return body
end

-- The turret: as wide as the hull's style says (a share of the sponsons' width), its bustle behind the ring, sides leaning in;
-- a wedge (two cheeks to the mantlet), a box (bevelled cheeks) or a cast shape (many facets round an oval).
local function Turret(armour, v, s, hullOuter, hullRear)
	-- the drawn turret starts a ring's gap above the drawn deck: sunk into the hull it clips the deck fittings as it turns
	local floor = v.deck + RING_GAP + Dress.STANDOFF
	local raised = {}
	for i, p in ipairs(armour) do raised[i] = p.y < floor and P(p.x, floor, p.z) or p end
	armour = raised
	local lo, hi = Bounds(armour)
	local top, bottom = hi.y + Dress.STANDOFF, lo.y - Dress.STANDOFF
	local height = top - bottom
	local front = hi.z + Dress.STANDOFF
	-- wide, but never wider than its height above the deck allows (a real turret stands 2.2 to 3 times as wide as it is tall)
	local halfW = max(hi.x + Dress.STANDOFF, min(s.turretW * hullOuter, s.aspect * (top - v.deck)))
	-- the bustle: behind the ring by a share of its diameter, never past the hull's rear
	local rear = max(hullRear + 6, min(lo.z - Dress.STANDOFF, v.ringZ - v.ringSize * (0.5 + s.bustle)))
	local lean = rad(s.sideLean)
	local topW = halfW - height * math.tan(lean)
	local guides, normals = {}, { P(0, -1, 0), P(0, 0, -1), Unit(cos(lean), sin(lean), 0), Unit(-cos(lean), sin(lean), 0),
		P(0, 1, 0), Unit(0, 1, s.roofLean / 10), Unit(0, -1, -s.bustleUnder) } -- a flat roof, its front edge sloped
	for _, side in ipairs({ -1, 1 }) do
		guides[#guides + 1] = P(side * topW, top, rear)
		guides[#guides + 1] = P(side * halfW, bottom + 0.4 * height, rear)
	end
	local cheekZ = front - s.cheekRun * (front - rear)
	if s.family == "wedge" then
		local a = rad(s.cheek)
		normals[#normals + 1], normals[#normals + 1] = Unit(sin(a), 0, cos(a)), Unit(-sin(a), 0, cos(a))
		-- add-on wedge armour: the cheeks meet ahead of the armour's face, over the mantlet (a narrow nose plane keeps
		-- the point blunt)
		for _, side in ipairs({ -1, 1 }) do guides[#guides + 1] = P(side * halfW, bottom + 0.5 * height, cheekZ) end
		guides[#guides + 1] = P(0, bottom + 0.55 * height, front + s.wedgeExt)
		normals[#normals + 1] = P(0, 0, 1)
	elseif s.family == "box" then
		normals[#normals + 1], normals[#normals + 1], normals[#normals + 1] = P(0, 0, 1), Unit(1, 0, 1), Unit(-1, 0, 1)
		for _, side in ipairs({ -1, 1 }) do guides[#guides + 1] = P(side * (halfW - 6), bottom + 0.5 * height, front) end
	else -- cast: facets round an oval, the upper ring drawn in
		local cz, rz = (front + rear) / 2, (front - rear) / 2
		for i = 0, 11 do
			local a = rad(i * 30)
			normals[#normals + 1] = Unit(sin(a), 0.25, cos(a))
			guides[#guides + 1] = P(sin(a) * halfW, bottom + 0.45 * height, cz + cos(a) * rz)
			guides[#guides + 1] = P(sin(a) * topW * 0.85, top, cz + cos(a) * rz * 0.85)
		end
	end
	local body = Dress.SupportBody("turret", normals, armour, guides)
	if body then body.part = "turret" end
	return body
end

--- The drawn hull and turret of a version 2 tank. v: { hull, turret = the armour shells (moved frame), seed, trackOut =
--- the track's outer half-width, guard = the fender line's height, trackIn = the
--- lower hull's greatest half-width (Dress.TrackClearance), ringZ, ringSize = the turret ring's place and
--- diameter }. Returns drawnHull, drawnTurret and the style, or nil
--- when a body did not form.
function Dress.Form(v)
	local s = Dress.FormStyle(v.seed or 0)
	local hullArmour, turretArmour = Corners(v.hull), Corners(v.turret)
	local hullLo, hullHi = Bounds(hullArmour)
	local hull = Hull(hullArmour, v, s)
	if not hull then return nil end
	local outer = max(v.trackOut + 1, hullHi.x + Dress.STANDOFF)
	local turret = Turret(turretArmour, { ringZ = v.ringZ, ringSize = v.ringSize, deck = hullHi.y + Dress.STANDOFF }, s, outer, hullLo.z)
	if not turret then return nil end
	local collar = Collar(v.ringZ, v.ringSize, hullHi.y + Dress.STANDOFF)
	return hull, turret, s, collar
end

return Dress
