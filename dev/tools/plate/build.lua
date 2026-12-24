-- Vehicles built the way a factory builds them: the contents at full size first, then a short list
-- of flat welded plates round them, then openings cut through the plates where something inside needs one. Every
-- outside fitting names what it serves (why); dev/tools/plate/run.lua checks that and draws a cutaway.
-- Metres; x across (right +), y up, z along (nose forward +). Geometry: dev/tools/tank/sv_vehgen_geom.lua.
local Geom = dofile("dev/tools/tank/sv_vehgen_geom.lua")
local Body, Box, Bar, Volume = Geom.Body, Geom.Box, Geom.Bar, Geom.Volume
local floor, max, min, rad, sin, cos, tan, sqrt = math.floor, math.max, math.min, math.rad, math.sin, math.cos, math.tan, math.sqrt
TW = TW or {}
if not TW.Toolkit then dofile("lua/tw/sv_toolkit.lua") end
local STEEL = (TW.AcfDriver or dofile("lua/tw/sv_acf_driver.lua")).Armor("RHA").rho -- every plate is RHA until armour.lua says otherwise

local function Join(a, b) local o = {} for _, p in ipairs(a) do o[#o + 1] = p end for _, p in ipairs(b or {}) do o[#o + 1] = p end return o end
local AXIS = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
local function Rect(a, a0, a1, b, b0, b1)
	local A, B = AXIS[a], AXIS[b]
	return { { n = A, h = a1 }, { n = { -A[1], -A[2], -A[3] }, h = -a0 }, { n = B, h = b1 }, { n = { -B[1], -B[2], -B[3] }, h = -b0 } }
end

-- A rectangle less rectangular holes { a0, a1, b0, b1 }, as rectangles: how a plate is cut round its openings.
local function Pieces(a0, a1, b0, b1, holes)
	local bs = { b0, b1 }
	for _, h in ipairs(holes) do bs[#bs + 1] = max(b0, min(b1, h[3])) bs[#bs + 1] = max(b0, min(b1, h[4])) end
	table.sort(bs)
	local out = {}
	for i = 1, #bs - 1 do
		local lo, hi = bs[i], bs[i + 1]
		if hi - lo > 1e-4 then
			local as, cut = { a0, a1 }, {}
			for _, h in ipairs(holes) do
				if h[3] < hi - 1e-4 and h[4] > lo + 1e-4 then cut[#cut + 1] = h as[#as + 1] = max(a0, min(a1, h[1])) as[#as + 1] = max(a0, min(a1, h[2])) end
			end
			table.sort(as)
			for j = 1, #as - 1 do
				local x0, x1, inside = as[j], as[j + 1], false
				for _, h in ipairs(cut) do if (x0 + x1) / 2 > h[1] and (x0 + x1) / 2 < h[2] then inside = true end end
				if x1 - x0 > 1e-4 and not inside then out[#out + 1] = { x0, x1, lo, hi } end
			end
		end
	end
	return out
end

local function New() return { parts = {}, mass = {}, contents = {}, holes = {} } end
local function Add(v, name, kind, planes, why, group)
	local b = Body(planes)
	if not b then return nil end
	local part = { name = name, kind = kind, body = b, why = why, group = group }
	v.parts[#v.parts + 1] = part
	if kind == "plate" then v.mass[group] = (v.mass[group] or 0) + Volume(b) * STEEL end
	return part
end
-- a content: a full-size thing inside, as its envelope
local function Content(v, name, paint, x0, x1, y0, y1, z0, z1)
	local p = Add(v, name, "content", Box(x0, x1, y0, y1, z0, z1))
	if p then p.paint, p.box = paint, { x0, x1, y0, y1, z0, z1 } v.contents[name] = p end
	return p
end

-- The steel round an inner space: plane i pushed out by t[i]. Plate i is the outer solid beyond inner plane i, cut to
-- the rectangles that remain once its openings are taken out (axes a, b of the plate's face).
local function Plates(v, group, inner, t, names, cuts)
	local outer = {}
	for i, p in ipairs(inner) do outer[i] = { n = p.n, h = p.h + t[i] } end
	for i, p in ipairs(inner) do
		if t[i] > 0 then
			local slab = Join(outer, { { n = { -p.n[1], -p.n[2], -p.n[3] }, h = -p.h } })
			local c = cuts and cuts[i]
			if c then
				for _, r in ipairs(Pieces(c.a0, c.a1, c.b0, c.b1, c.holes)) do Add(v, names[i], "plate", Join(slab, Join(Rect(c.a, r[1], r[2], c.b, r[3], r[4]), c.keep)), nil, group) end
			else
				Add(v, names[i], "plate", slab, nil, group)
			end
		end
	end
	return outer
end

local function Fit(v, name, paint, planes, why) local p = Add(v, name, "fitting", planes, why) if p then p.paint = paint end return p end
local function Hatch(v, x, y, z, r, why) Fit(v, "hatch", "hull", Bar({ x, y, z }, { x, y + 0.05, z }, r, 14), why) Fit(v, "hinge", "dark", Box(x - 0.08, x + 0.08, y, y + 0.08, z - r - 0.06, z - r + 0.02), why) end

--- req { gun (bore m), front, side, top, mine (m of steel to stop), heat (m RHA against shaped charges), width, power (kW),
--- fuel (litres), depression (deg), rounds } -> the tank, built and fitted
local function Tank(req)
	local v = New()
	local c, W = req.gun, req.width
	-- plate thicknesses: what each face must stop, through its slope; composite where the front arc is met
	local tSide, tRoof, tBelly, tGuard = req.side, req.top, req.mine, 0.015
	local tRear = max(0.02, req.side * 0.5)
	-- the turret's front is a structural shell; the cheek modules (armour.lua) and the mantlet carry the frontal arc
	-- The shell carries only the minimum; add-on armour (armour.lua) makes up each threat on top
	local tTF, tTS = max(req.side, 0.05), max(req.side, 0.05)
	-- running gear: wheels, the track's outer edge inside a skirt, the hull between the tracks and over them
	local d, trackW, skirt = 0.7, 0.635, req.skirt or 0.04 -- a 0.04 m skirt, thicker with tiles hung on it
	local wheelY = d / 2 + 0.08
	local guardY = wheelY + d / 2 + 0.2
	local belly = 0.48
	-- the crew stand on a false floor over the torsion bars that run across the belly (0.10-0.15 m)
	local floorIn = belly + tBelly
	local fl = floorIn + 0.12
	local half = W / 2
	local trackOut = half - skirt - 0.01
	local lowerOut = trackOut - trackW - 0.04
	local lowerIn, spIn, guardIn = lowerOut - tSide, half - tSide, guardY + tGuard
	-- the automotive contents at their real size: an engine of 900 kW a cubic metre, a radiator face of 11 cm2 a kW
	local engH, engW = 1.0, min(2 * lowerIn - 0.25, 1.3)
	local engL = req.power / 900 / (engH * engW)
	local radW = spIn - lowerOut - 0.04
	local radL, radH = req.power * 0.0011 / 2 / radW, 0.3
	local roofIn = max(fl + 0.85, fl + engH + 0.08, guardIn + radH + 0.05)
	local roofOut = roofIn + tRoof

	-- the driver, lying back: body and head behind, legs and feet forward and raised; his eye behind the roof's front edge
	Content(v, "driver", "crew", -0.33, 0.33, fl, fl + 0.8, -1.8, -0.6)
	Content(v, "driver's legs", "crew", -0.28, 0.28, fl + 0.35, fl + 0.65, -0.6, -0.1)
	local eyeZ = -1.55
	local zRF = eyeZ + 0.45
	-- beside him a rack of rounds lying fore and aft, and a fuel tank
	local pitch = 1.6 * c
	Content(v, "hull rack", "ammo", -lowerIn + 0.02, -0.38, fl, fl + 0.8, -1.6, -1.6 + 8.2 * c + 0.05)
	v.rounds = floor((lowerIn - 0.4) / pitch) * floor(0.8 / pitch)
	Content(v, "fuel, right of the driver", "fuel", 0.38, lowerIn - 0.02, fl, fl + 0.8, -1.6, -0.55)
	-- the glacis: from the roof's front edge, as steep as it can lie and still clear everything ahead of the eye
	local k = 1e9
	for _, q in ipairs({ { fl + 0.83, -0.55 }, { fl + 0.68, -0.1 }, { fl + 0.83, -1.6 + 8.2 * c + 0.05 } }) do
		if q[2] > zRF then k = min(k, (roofIn - q[1]) / (q[2] - zRF)) end
	end
	local gl = sqrt(1 + k * k)
	local glacis = { n = { 0, 1 / gl, k / gl }, h = (roofIn + k * zRF) / gl }
	local lowerG = { n = { 0, -sqrt(0.5), sqrt(0.5) }, h = sqrt(0.5) * (-floorIn - 0.45) }
	local nose = { n = { 0, 0, 1 }, h = 0 }
	local function GlacisZ(y) return (glacis.h * gl - y) / k end
	-- a long rod is not thrown by a slope it meets nearer than 75 deg from square, so a plate keeps a quarter of the front
	local tG = max(tRoof, req.side)
	local tLG = max(tBelly, req.side)

	-- The turret. Its crew turn with it, so whatever of them is below the hull roof stands in the basket under the
	-- ring: the ring is as wide as they need. The front clears the driver's hatch; the trunnions sit just behind the
	-- front armour, high enough for the gun at full depression to clear the hull's front edge and its periscopes.
	local tube, bw = 0.7 * c, 2.4 * c
	local zTFo = eyeZ - 0.3 - 0.05
	local zTFi = zTFo - tTF
	local zTr = zTFi - 0.02
	local yTr = roofOut + 0.1 + 0.08 + (zRF - zTr) * tan(rad(req.depression)) + tube
	local eyeG, eyeC = yTr + 0.05, yTr + 0.35
	-- each station about the ring's centre: name, x0, x1, y0, y1, z0, z1
	local crew = {
		{ "gunner", bw + 0.05, bw + 0.6, eyeG - 0.8, eyeG + 0.15, 0, 0.5 },
		{ "gunner's legs", bw + 0.08, bw + 0.45, eyeG - 1.3, eyeG - 0.8, 0.45, 0.75 },
		{ "commander", bw + 0.05, bw + 0.65, eyeC - 0.8, eyeC + 0.15, -0.55, -0.05 },
		{ "commander's legs", bw + 0.1, bw + 0.5, eyeC - 1.3, eyeC - 0.8, -0.45, -0.1 },
		{ "loader", -bw - 0.65, -bw - 0.05, fl, fl + 1.65, -0.45, 0.25 },
	}
	local R = 0
	for _, s in ipairs(crew) do
		if s[4] < roofOut then for _, x in ipairs({ s[2], s[3] }) do for _, z in ipairs({ s[6], s[7] }) do R = max(R, sqrt(x * x + z * z) + 0.03) end end end
	end
	local D = 2 * R
	local zRing = zTFi - R + 0.2
	local zFW = zRing - R - 0.1
	local tRoofIn = max(fl + 1.65, yTr + 1.05 * sin(rad(20)) + 0.17, roofOut + 0.82, eyeC + 0.2)
	local tw = R + 0.05
	local zTB = zRing - R - 1.15
	Content(v, "turret ring", "dark", -R, R, roofIn - 0.08, roofIn, zRing - R, zRing + R)
	for _, s in ipairs(crew) do Content(v, s[1], "crew", s[2], s[3], s[4], s[5], zRing + s[6], zRing + s[7]).turns = true end
	Content(v, "breech", "gun", -bw, bw, yTr - 0.17, yTr + 0.17, zTr - 8.75 * c, zTr - 0.05).turns = true
	Content(v, "bustle rack", "ammo", -tw + 0.05, tw - 0.05, roofOut + 0.04, roofOut + 0.74, zTB + 0.05, zTB + 0.05 + 8.2 * c + 0.05).turns = true
	v.rounds = v.rounds + floor((2 * tw - 0.1) / pitch) * floor(0.7 / pitch)

	-- the engine bay behind the fighting compartment: engine, transmission at the back, a radiator over each track
	local zEng = zFW - 0.1
	Content(v, "engine", "engine", -engW / 2, engW / 2, fl, fl + engH, zEng - engL, zEng)
	Content(v, "transmission", "engine", -lowerIn + 0.05, lowerIn - 0.05, fl, fl + 0.75, zEng - engL - 0.7, zEng - engL - 0.05)
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s > 0 and lowerOut + 0.02 or -spIn + 0.02, s > 0 and spIn - 0.02 or -lowerOut - 0.02
		Content(v, s > 0 and "radiator, right" or "radiator, left", "cooling", x0, x1, guardIn, guardIn + radH, zEng - radL, zEng)
	end
	local zBack = min(zEng - engL - 0.75, zEng - radL - 0.05)
	-- fuel in the sponsons over the tracks, ahead of the turret ring and behind the radiators, up to what is asked
	local litres = 0.38 * 0.8 * 1.05 * 1000
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s > 0 and lowerOut + 0.02 or -spIn + 0.02, s > 0 and spIn - 0.02 or -lowerOut - 0.02
		local zf = min(-0.3, GlacisZ(roofIn - 0.02) - 0.05)
		local zr = max(zRing + D / 2 + 0.05, zf - 1.6)
		Content(v, s > 0 and "fuel, right sponson" or "fuel, left sponson", "fuel", x0, x1, guardIn, roofIn - 0.02, zr, zf)
		litres = litres + (x1 - x0) * (roofIn - 0.02 - guardIn) * (zf - zr) * 1000
	end
	if litres < req.fuel then
		local need = (req.fuel - litres) / 1000 / (2 * radW * (roofIn - guardIn - 0.04))
		for _, s in ipairs({ -1, 1 }) do
			local x0, x1 = s > 0 and lowerOut + 0.02 or -spIn + 0.02, s > 0 and spIn - 0.02 or -lowerOut - 0.02
			Content(v, s > 0 and "fuel, right rear" or "fuel, left rear", "fuel", x0, x1, guardIn, roofIn - 0.02, zEng - radL - 0.05 - need, zEng - radL - 0.05)
		end
		zBack = min(zBack, zEng - radL - 0.1 - need)
		litres = req.fuel
	end
	v.litres = litres

	-- the hull: a tub between the tracks and a box over them, one glacis across both; each a list of flat plates
	local roofHoles = { { -0.3, 0.3, eyeZ - 0.3, eyeZ + 0.3 }, { -D / 2, D / 2, zRing - D / 2, zRing + D / 2 } }
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s > 0 and lowerOut + 0.04 or -spIn + 0.04, s > 0 and spIn - 0.04 or -lowerOut - 0.04
		roofHoles[#roofHoles + 1] = { x0, x1, zEng - radL + 0.05, zEng - 0.05 }
	end
	local tub = Join(Box(-lowerIn, lowerIn, floorIn, guardIn, zBack, 0), { glacis, lowerG })
	Plates(v, "hull", tub, { tSide, tSide, 0, tBelly, tG, tRear, tG, tLG }, { "side", "side", "", "belly", "nose", "rear", "glacis", "lower glacis" })
	local over = Join(Box(-spIn, spIn, guardIn, roofIn, zBack, 0), { glacis })
	local wide = Join(Box(-half, half, guardY - 0.01, roofOut + 0.01, zBack - tRear - 0.01, 1), {})
	Plates(v, "hull", over, { tSide, tSide, tRoof, tGuard, tG, tRear, tG }, { "upper side", "upper side", "roof", "track guard", "nose", "rear", "glacis" },
		{ [4] = { a = 1, a0 = -half, a1 = half, b = 3, b0 = zBack - 1, b1 = 1, holes = { { -lowerOut, lowerOut, zBack - 1, 1 } }, keep = wide },
		  [3] = { a = 1, a0 = -half, a1 = half, b = 3, b0 = zBack - 1, b1 = 1, holes = roofHoles, keep = wide } })

	-- the turret: flat plates round the crew, the breech's recoil and the bustle rack; open underneath at the ring
	local tIn = Box(-tw, tw, roofOut + 0.02, tRoofIn, zTB, zTFi)
	local tWide = Box(-tw - tTS - 0.01, tw + tTS + 0.01, roofOut, tRoofIn + tRoof + 0.01, zTB - tRear - 0.01, zTFo + 0.01)
	local hatchC = v.contents.commander.box
	local hatchL = v.contents.loader.box
	local cx, cz = (hatchC[1] + hatchC[2]) / 2, (hatchC[5] + hatchC[6]) / 2
	local lx, lz = (hatchL[1] + hatchL[2]) / 2, (hatchL[5] + hatchL[6]) / 2
	Plates(v, "turret", tIn, { tTS, tTS, tRoof, 0, tTF, tRear }, { "turret side", "turret side", "turret roof", "", "turret front", "turret rear" },
		{ [3] = { a = 1, a0 = -tw - 1, a1 = tw + 1, b = 3, b0 = zTB - 1, b1 = zTFo + 1, keep = tWide, holes = { { cx - 0.3, cx + 0.3, cz - 0.3, cz + 0.3 }, { lx - 0.3, lx + 0.3, lz - 0.3, lz + 0.3 },
			{ -tw + 0.1, tw - 0.1, zTB + 0.1, zTB + 8.2 * c } } },
		  [5] = { a = 1, a0 = -tw - 1, a1 = tw + 1, b = 2, b0 = roofOut - 1, b1 = tRoofIn + 1, keep = tWide, holes = { { -2.4 * c - 0.03, 2.4 * c + 0.03, yTr - 0.22, yTr + 0.22 } } } })
	-- the turret's floor outside the ring, where it overhangs the hull
	for _, r in ipairs(Pieces(-tw - tTS, tw + tTS, zTB - tRear, zTFo, { { -D / 2, D / 2, zRing - D / 2, zRing + D / 2 } })) do
		Add(v, "turret floor", "plate", Join(Box(r[1], r[2], roofOut + 0.02 - 0.015, roofOut + 0.02, r[3], r[4]), {}), nil, "turret")
	end

	-- openings and what fills them, each for something inside
	local tTop = tRoofIn + tRoof
	Hatch(v, 0, roofOut, eyeZ, 0.3, "driver")
	for i = -1, 1 do Fit(v, "periscope", "glass", Box(i * 0.2 - 0.07, i * 0.2 + 0.07, roofOut, roofOut + 0.09, zRF - 0.12, zRF - 0.01), "driver") end
	Hatch(v, cx, tTop, cz, 0.3, "commander")
	Fit(v, "commander's sight", "glass", Bar({ cx - 0.45, tTop, cz + 0.1 }, { cx - 0.45, tTop + 0.3, cz + 0.1 }, 0.12, 10), "commander")
	Hatch(v, lx, tTop, lz, 0.3, "loader")
	local gb = v.contents.gunner.box
	Fit(v, "gunner's sight", "glass", Box(gb[1] + 0.1, gb[2] - 0.1, tTop, tTop + 0.32, gb[6] - 0.45, gb[6] - 0.05), "gunner")
	Fit(v, "blow-off panels", "dark", Box(-tw + 0.1, tw - 0.1, tRoofIn + tRoof * 0.5, tRoofIn + tRoof * 0.8, zTB + 0.1, zTB + 8.2 * c), "bustle rack")
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s > 0 and lowerOut + 0.04 or -spIn + 0.04, s > 0 and spIn - 0.04 or -lowerOut - 0.04
		for i = 0, 5 do
			local z = zEng - radL + 0.05 + (radL - 0.1) * (i + 0.5) / 6
			Fit(v, "grille", "dark", Box(x0, x1, roofIn + 0.01, roofOut, z - 0.03, z + 0.03), s > 0 and "radiator, right" or "radiator, left")
		end
		Fit(v, "filler cap", "dark", Bar({ (x0 + x1) / 2, roofOut, zRing + D / 2 + 0.25 }, { (x0 + x1) / 2, roofOut + 0.04, zRing + D / 2 + 0.25 }, 0.08, 10), s > 0 and "fuel, right sponson" or "fuel, left sponson")
	end
	Fit(v, "exhaust louvre", "dark", Box(-engW / 2, engW / 2, fl + 0.4, fl + 0.8, zBack - tRear - 0.08, zBack - tRear), "engine")
	-- the gun: mantlet in the front plate's opening, barrel 44 bores from the breech face, fume extractor midway
	-- the frontal need in RHA: rods and shaped charges; the mantlet is the cheapest layup that meets it beyond the shell
	local Armour, ke, ce = dofile("dev/tools/plate/armour.lua"), req.front, req.heat or 0
	local zM, mantletWeak = Armour.Mantlet({ ke = ke, ce = ce, tTF = tTF, zTFo = zTFo, zRF = zRF, sightY = roofOut + 0.06, y = yTr - 0.2,
		tonnePts = Armour.TonnePts(req.power, (v.mass.hull or 0) + (v.mass.turret or 0)) })
	local tip = zTr - 0.4 + 44 * c
	Fit(v, "mantlet", "hull", Box(-2.4 * c, 2.4 * c, yTr - 0.2, yTr + 0.2, zTFi, zM), "breech")
	Fit(v, "barrel", "hull", Bar({ 0, yTr, zM }, { 0, yTr, tip }, tube, 12), "breech")
	Fit(v, "fume extractor", "hull", Bar({ 0, yTr, tip - 2.6 }, { 0, yTr, tip - 1.9 }, tube * 1.6, 12), "breech")
	v.turretBox = { tw + tTS, zTB - tRear, zTFo, zRing }

	-- running gear: idler at the front, sprocket at the back by the transmission, road wheels between, the belt round
	local zI, zS = -0.45, zBack + 0.3
	local n = floor((zI - zS - 1.1) / (1.15 * d)) + 1
	local wheels, wz = {}, {}
	for _, s in ipairs({ -1, 1 }) do
		local x0, x1 = s * (trackOut - trackW), s * trackOut
		if s < 0 then x0, x1 = x1, x0 end
		local circles = { { zI, guardY - 0.42, 0.28 }, { zS, guardY - 0.4, 0.3 } }
		Fit(v, "idler", "dark", Bar({ x0 + 0.05, guardY - 0.42, zI }, { x1 - 0.05, guardY - 0.42, zI }, 0.28, 14), "tracks")
		Fit(v, "sprocket", "dark", Bar({ x0 + 0.05, guardY - 0.4, zS }, { x1 - 0.05, guardY - 0.4, zS }, 0.3, 14), "transmission")
		for i = 0, n - 1 do
			local z = zI - 0.55 - (zI - zS - 1.1) * i / max(1, n - 1)
			Fit(v, "road wheel", "dark", Bar({ x0 + 0.03, wheelY, z }, { x1 - 0.03, wheelY, z }, d / 2, 14), "tracks")
			circles[#circles + 1] = { z, wheelY, d / 2 }
			if s > 0 then wz[#wz + 1] = z end
		end
		local belt = { { n = { 1, 0, 0 }, h = x1 }, { n = { -1, 0, 0 }, h = -x0 } }
		for a = 0, 345, 15 do
			local nn, h = { 0, sin(rad(a)), cos(rad(a)) }, -1e9
			for _, q in ipairs(circles) do h = max(h, nn[3] * q[1] + nn[2] * q[2] + q[3] + 0.08) end
			belt[#belt + 1] = { n = nn, h = h }
		end
		Fit(v, "track", "rubber", belt, "tracks")
		Fit(v, "skirt", "hull", Box(s > 0 and half - skirt or -half + skirt - 0.04, s > 0 and half - skirt + 0.04 or -half + skirt, wheelY, guardY, zS + 0.2, zI), "tracks")
		wheels[#wheels + 1] = n
	end
	v.wheels, v.long, v.height, v.zBack = n, -zBack + tRear, tTop, zBack

	-- what the outside kit (kit.lua) needs to know of the frame
	local swing = 0
	for _, z in ipairs({ zTB - tRear, zTFo }) do swing = max(swing, sqrt((tw + tTS) ^ 2 + (z - zRing) ^ 2)) end
	local arm, sideOut, cheekZ
	v.armour, arm, sideOut, cheekZ = Armour.Fit(v, req, { ke = ke, ce = ce, tTF = tTF, tTS = tTS, tG = tG, tLG = tLG,
		bw = bw, tw = tw, roofOut = roofOut, tTop = tTop, zTFo = zTFo, zTB = zTB, tRear = tRear, zRF = zRF, zRing = zRing, half = half, glacis = glacis,
		gl = gl, k = k, lowerG = lowerG, lowerIn = lowerIn, yTr = yTr, zTr = zTr, tube = tube, depression = req.depression, sightY = roofOut + 0.06 }, Add)
	swing = max(swing, arm)
	if mantletWeak then table.insert(v.armour.weak, 1, mantletWeak) end
	v.frame = { half = half, lowerIn = lowerIn, lowerOut = lowerOut, spIn = spIn, guardY = guardY, guardIn = guardIn, roofIn = roofIn, roofOut = roofOut,
		fl = fl, belly = belly, tBelly = tBelly, zBack = zBack, tRear = tRear, zRF = zRF, eyeZ = eyeZ, zRing = zRing, ring = D / 2, swing = swing,
		tw = tw, tTS = tTS, zTB = zTB, zTFo = zTFo, zTFi = zTFi, tRoofIn = tRoofIn, tTop = tTop, yTr = yTr, zTr = zTr, bw = bw,
		zEng = zEng, engL = engL, engW = engW, radL = radL, trackOut = trackOut, trackW = trackW, wheelY = wheelY, d = d, wheelZ = wz,
		zI = zI, zS = zS, tG = tG, skirt = skirt, sideOut = sideOut, cheekZ = cheekZ, floorIn = floorIn, sightY = roofOut + 0.06, holes = roofHoles, crew = v.contents, gl = glacis, glacisZ = GlacisZ, cx = cx, cz = cz, lx = lx, lz = lz }
	v.inside = { tub = tub, over = over, turret = tIn, ring = { zRing, D / 2, fl, tRoofIn } }
	return v
end

return { Tank = Tank, Pieces = Pieces, Add = Add }
