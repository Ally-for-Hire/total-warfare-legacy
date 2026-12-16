-- What keeps a vehicle running, at real size.. Inside: torsion bars, air
-- cleaners, batteries, filtration, power unit, radios, fire control, extinguishers. Outside: what each of those needs
-- (grilles, hatches, antennas), the crew's kit in bins, recovery and track-repair gear, lights, and the fixed small
-- parts (lifting eyes, hooks, arms, hinges, handles). Each item goes into free room on a real surface or is reported.
local Geom = dofile("lua/tw/sv_vehgen_geom.lua")
local Body, Box, Bar = Geom.Body, Geom.Box, Geom.Bar
local floor, max, min, sqrt, rad, sin, cos = math.floor, math.max, math.min, math.sqrt, math.rad, math.sin, math.cos

local function Kit(v, req)
	local F = v.frame
	local missing = {}
	local function Part(name, kind, paint, planes, why) local b = Body(planes) if b then v.parts[#v.parts + 1] = { name = name, kind = kind, paint = paint, body = b, why = why } end return b end
	local function Fit(name, paint, planes, why) return Part(name, "fitting", paint, planes, why) end
	local function Content(name, paint, x0, x1, y0, y1, z0, z1, turns)
		if Part(name, "content", paint, Box(x0, x1, y0, y1, z0, z1)) then
			local p = v.parts[#v.parts]
			p.box, p.turns = { x0, x1, y0, y1, z0, z1 }, turns
			v.contents[name] = p
		end
	end

	-- A flat surface: a rectangle in two axes, what is already on it, and how an item d0..d1 off it is built.
	local function Surface(a0, a1, b0, b1, place, keep) return { a0 = a0, a1 = a1, b0 = b0, b1 = b1, taken = {}, place = place, keep = keep } end
	local function Taken(s, a0, a1, b0, b1) s.taken[#s.taken + 1] = { a0, a1, b0, b1 } end
	local function Free(s, a0, a1, b0, b1)
		if a0 < s.a0 - 1e-6 or a1 > s.a1 + 1e-6 or b0 < s.b0 - 1e-6 or b1 > s.b1 + 1e-6 then return false end
		for _, t in ipairs(s.taken) do if a0 < t[2] and t[1] < a1 and b0 < t[4] and t[3] < b1 then return false end end
		return not s.keep or s.keep(a0, a1, b0, b1)
	end
	-- the first free spot for a w by h item, scanning from the corner the item prefers (sa, sb: +1 high end, -1 low)
	local function Find(s, w, h, sa, sb)
		local step = 0.04
		for j = 0, floor((s.b1 - s.b0 - h) / step) do for i = 0, floor((s.a1 - s.a0 - w) / step) do
			local a0 = sa > 0 and s.a1 - w - i * step or s.a0 + i * step
			local b0 = sb > 0 and s.b1 - h - j * step or s.b0 + j * step
			if Free(s, a0, a0 + w, b0, b0 + h) then Taken(s, a0 - 0.03, a0 + w + 0.03, b0 - 0.03, b0 + h + 0.03) return a0, b0 end
		end end
	end
	local Put
	-- an item built of its real pieces: each { a0, a1, b0, b1 } as fractions of its w by h, d0..d1 off the surface, paint, name
	local function Shape(surfaces, name, w, h, depth, why, sa, sb, pieces)
		return Put(surfaces, name, nil, w, h, depth, why, sa, sb, function(ss, a, b)
			for _, p in ipairs(pieces) do Fit(p[8] or name, p[7], ss.place(a + p[1] * w, a + p[2] * w, b + p[3] * h, b + p[4] * h, p[5], p[6]), why) end
		end)
	end
	function Put(surfaces, name, paint, w, h, depth, why, sa, sb, dress)
		for _, s in ipairs(surfaces) do
			local a0, b0 = Find(s, w, h, sa or -1, sb or -1)
			if a0 then
				if paint then Fit(name, paint, s.place(a0, a0 + w, b0, b0 + h, 0, depth), why) end -- no paint: dress builds it
				if dress then dress(s, a0, b0) end
				return true
			end
		end
		missing[#missing + 1] = name
	end

	-- 1. Inside: torsion bars across the belly under the false floor, two per station (left and right arms, staggered)
	for i, z in ipairs(F.wheelZ) do
		for k, s in ipairs({ -1, 1 }) do
			Content("torsion bar " .. i .. (s > 0 and "R" or "L"), "dark", -F.lowerIn + 0.02, F.lowerIn - 0.02, F.floorIn + 0.02, F.floorIn + 0.08, z + s * 0.06 - 0.03, z + s * 0.06 + 0.03)
		end
	end
	-- air cleaners beside the engine, as long as it is (big boxes: 0.8-1.2 m in real packs)
	local ax0, ax1 = F.engW / 2 + 0.02, F.lowerIn - 0.02
	if ax1 - ax0 > 0.2 then
		Content("air cleaner, left", "cooling", -ax1, -ax0, F.fl, F.fl + 0.6, F.zEng - F.engL, F.zEng)
		Content("air cleaner, right", "cooling", ax0, ax1, F.fl, F.fl + 0.6, F.zEng - F.engL, F.zEng)
	end
	-- the sponsons beside the fighting compartment: batteries left, filtration and a power unit right
	-- the sponson's items keep outside the basket's sweep, so they can run the whole length of the ring
	local sx0, sx1 = max(F.lowerOut, F.ring) + 0.02, F.spIn - 0.02
	local sz1, sz0 = F.zRing + F.ring - 0.02, F.zEng + 0.05
	-- each sponson is filled from the front in order of need; what does not fit is listed, the rest becomes a bin
	local y0 = F.guardIn
	local nBat = req.money >= 0.8 and 8 or 4
	local Mod = req.modern and dofile("dev/tools/plate/modern.lua")
	local queue = {
		left = { { "batteries", "engine", math.ceil(nBat / 2) * 0.27, 0.24, "battery hatch" } },
		right = { { "filtration unit", "cooling", 0.65, 0.42, "filtration intake", 4 } },
	}
	if req.money >= 0.8 then table.insert(queue.right, { "power unit", "engine", 0.65, 0.42, "power unit exhaust", 4 }) end
	if Mod then Mod.Sponsons(queue) end
	local hatches = {}
	for side, items in pairs(queue) do
		local s, z = side == "right" and 1 or -1, sz1
		for _, it in ipairs(items) do
			if z - it[3] < sz0 then missing[#missing + 1] = it[1] else
				Content(it[1], it[2], s > 0 and sx0 or -sx1, s > 0 and sx1 or -sx0, y0, y0 + it[4], z - it[3], z)
				if it[5] then hatches[#hatches + 1] = { it[5], it[1], it[6] } end
				z = z - it[3] - 0.05
			end
		end
		-- recessed bin in what is left, lid flush with the deck: tools and track-repair gear
		if z - sz0 > 0.5 then Content("sponson bin, " .. side, "dark", s > 0 and sx0 or -sx1, s > 0 and sx1 or -sx0, F.roofIn - 0.35, F.roofIn - 0.02, sz0, z) end
	end
	-- extinguishers behind the driver; radios on the turret wall above the loader; fire control by the gunner
	-- extinguishers just ahead of the basket, beside the driver or against a hull wall, as near the basket as they fit
	local ez = F.zRing + F.ring + 0.03
	local function Clear(x0, x1, z0, z1)
		for _, c in pairs(v.contents) do local b = c.box if x0 < b[2] and b[1] < x1 and F.fl < b[4] and b[3] < F.fl + 0.48 and z0 < b[6] and b[5] < z1 then return false end end
		return true
	end
	local placed
	for dz = 0, 1.2, 0.05 do for _, x in ipairs({ { -0.75, -0.45 }, { 0.45, 0.75 }, { -F.lowerIn + 0.02, -F.lowerIn + 0.32 }, { F.lowerIn - 0.32, F.lowerIn - 0.02 } }) do
		if not placed and Clear(x[1], x[2], ez + dz, ez + dz + 0.15) then Content("extinguishers", "fuel", x[1], x[2], F.fl, F.fl + 0.48, ez + dz, ez + dz + 0.15) placed = true end
	end end
	if not placed then missing[#missing + 1] = "extinguishers" end
	Content("radios", "engine", -F.tw + 0.01, -F.bw - 0.72, F.fl + 1.7, F.tRoofIn - 0.02, F.zRing - 0.4, F.zRing + 0.2, true)
	Content("fire control computer", "engine", F.bw + 0.68, F.tw - 0.01, F.roofOut + 0.05, F.roofOut + 0.3, F.zRing, F.zRing + 0.35, true)
	-- a current-generation vehicle's systems (modern.lua) take their room before the crew's comforts
	local k = { v = v, F = F, req = req, Fit = Fit, Content = Content, Put = Put, Shape = Shape, sx0 = sx0, sx1 = sx1, sz0 = sz0, sz1 = sz1 }
	if Mod then Mod.Inside(k) end

	-- 2. What those need outside: flush grilles and hatches in the deck (they lie under the turret's overhang)
	local top = F.roofOut
	local function Flush(name, why, x0, x1, z0, z1, slats)
		if slats then
			for i = 0, slats - 1 do local z = z0 + (z1 - z0) * (i + 0.5) / slats Fit(name, "dark", Box(x0, x1, top - 0.005, top + 0.015, z - 0.02, z + 0.02), why) end
		else
			Fit(name, "hull", Box(x0, x1, top, top + 0.02, z0, z1), why)
			Fit("handle", "dark", Box((x0 + x1) / 2 - 0.08, (x0 + x1) / 2 + 0.08, top + 0.02, top + 0.05, z1 - 0.06, z1 - 0.03), why)
		end
	end
	for _, s in ipairs({ -1, 1 }) do
		if v.contents["air cleaner, left"] then Flush("air intake", s > 0 and "air cleaner, right" or "air cleaner, left", s > 0 and ax0 or -ax1, s > 0 and ax1 or -ax0, F.zEng - F.engL + 0.1, F.zEng - 0.1, 5) end
	end
	Flush("engine deck plate", "engine", -F.engW / 2, F.engW / 2, F.zEng - F.engL - 0.1, F.zEng)
	for _, x in ipairs({ -F.engW / 2 + 0.08, F.engW / 2 - 0.08 }) do for _, z in ipairs({ F.zEng - 0.08, F.zEng - F.engL - 0.02 }) do
		Fit("lifting eye", "dark", Box(x - 0.02, x + 0.02, top + 0.02, top + 0.09, z - 0.05, z + 0.05), "engine")
	end end
	for _, h in ipairs(hatches) do
		local b = v.contents[h[2]].box
		Flush(h[1], h[2], b[1] + 0.03, b[2] - 0.03, b[5] + 0.05, b[6] - 0.05, h[3])
	end
	for _, side in ipairs({ "right", "left" }) do
		local b = v.contents["sponson bin, " .. side]
		if b then Flush("bin lid", "sponson bin, " .. side, b.box[1] + 0.02, b.box[2] - 0.02, b.box[5] + 0.02, b.box[6] - 0.02) end
	end
	-- escape hatch in the belly behind the driver
	Fit("belly escape hatch", "dark", Bar({ 0, F.belly - 0.03, -1.95 }, { 0, F.belly, -1.95 }, 0.26, 12), "driver")

	-- 3. Running gear's fixed parts: an arm from the hull to each wheel, the final drive in the sprocket's hub,
	-- fender ends over the tracks and mud flaps behind them
	local ti, to = F.trackOut - F.trackW, F.trackOut
	for _, s in ipairs({ -1, 1 }) do
		for _, z in ipairs(F.wheelZ) do Fit("wheel arm", "dark", Box(s > 0 and F.lowerOut or -ti, s > 0 and ti or -F.lowerOut, F.wheelY - 0.06, F.wheelY + 0.06, z - 0.05, z + 0.35), "tracks") end
		Fit("final drive", "dark", Bar({ s * F.lowerOut, F.guardY - 0.4, F.zS }, { s * ti, F.guardY - 0.4, F.zS }, 0.33, 14), "transmission")
		local x0, x1 = s > 0 and ti or -to, s > 0 and to or -ti
		Fit("fender", "hull", Box(x0, x1, F.guardY, F.guardY + 0.01, -0.05, 0.25), "tracks")
		Fit("mud flap", "rubber", Box(x0, x1, F.wheelY + 0.1, F.guardY, F.zBack - F.tRear - 0.06, F.zBack - F.tRear - 0.05), "tracks")
	end

	-- 4. The turret's outside: crew bins on its sides, a basket on its back, smoke dischargers at its front corners,
	-- the commander's machine gun, antennas, the crosswind sensor, lifting eyes and grab handles
	local xo = F.tw + F.tTS
	local xs = F.sideOut or xo -- the side kit hangs on the side armour's face
	local deep = F.half - xs
	local zt0, zt1, ty0, ty1 = F.zTB - F.tRear + 0.05, F.zTFo - 0.05, F.roofOut + 0.12, F.tTop - 0.06
	local tRight = Surface(zt0, zt1, ty0, ty1, function(a0, a1, b0, b1, d0, d1) return Box(xs + d0, xs + d1, b0, b1, a0, a1) end)
	local tLeft = Surface(zt0, zt1, ty0, ty1, function(a0, a1, b0, b1, d0, d1) return Box(-xs - d1, -xs - d0, b0, b1, a0, a1) end)
	local zo = F.zTB - F.tRear
	local tBack = Surface(-xo + 0.05, xo - 0.05, ty0, ty1, function(a0, a1, b0, b1, d0, d1) return Box(a0, a1, b0, b1, zo - d1, zo - d0) end)
	k.tRight, k.tLeft, k.tBack, k.xo = tRight, tLeft, tBack, xo
	if Mod then Mod.Turret(k) end
	-- a bin: box, a lid a little proud of it, two hinges and a latch
	local function Lid(s, a0, b0, w, h, d)
		local function P(da0, da1, db0, db1, dd0, dd1, name, paint) Fit(name, paint, s.place(a0 + da0, a0 + da1, b0 + db0, b0 + db1, dd0, dd1), "crew kit, no room inside") end
		P(-0.01, w + 0.01, h - 0.02, h + 0.02, -0.0, d + 0.02, "bin lid", "hull")
		P(0.12, 0.2, h - 0.01, h + 0.03, 0, 0.03, "hinge", "dark")
		P(w - 0.2, w - 0.12, h - 0.01, h + 0.03, 0, 0.03, "hinge", "dark")
		P(w / 2 - 0.05, w / 2 + 0.05, h - 0.12, h - 0.02, d, d + 0.03, "latch", "dark")
	end
	-- the crew's kit: packs, bedrolls, rations, camouflage net; about 0.15 m3 a man (unverified)
	local need = (req.crew or 4) * 0.15
	local smoke = 4
	for _, s in ipairs({ tRight, tLeft }) do
		local a0, b0 = Find(s, 0.32, 0.3, 1, 1)
		if a0 then
			for i = 0, smoke - 1 do
				local z, y = a0 + 0.08 * i + 0.04, b0 + 0.15
				local x = s == tRight and xs or -xs
				local dx = s == tRight and 1 or -1
				Fit("smoke discharger", "dark", Bar({ x, y, z }, { x + dx * 0.15, y + 0.12, z + 0.08 }, 0.038, 8), "commander")
			end
		end
		for _ = 1, 2 do
			local d = min(0.42, deep - 0.03)
			local h, w = 0.42, max(0.5, min(1.1, need / 4 / (0.42 * d)))
			if d > 0.15 and Put({ s }, "turret bin", "hull", w, h, d, "crew kit, no room inside", -1, 1, function(ss, a, b) Lid(ss, a, b, w, h, d) end) then need = need - w * h * d end
		end
		Put({ s }, "grab handle", "dark", 0.3, 0.06, 0.06, "climbing aboard", 1, 1)
	end
	if need > 0 then
		-- an open basket of rails: a slatted floor, posts at the corners and middle, a rail round the top
		local bw, bh, bd = 2 * xo - 0.2, 0.42, 0.45
		Put({ tBack }, "bustle basket", nil, bw, bh, bd, "crew kit, no room inside", -1, 1, function(ss, a, b)
			local why = "crew kit, no room inside"
			Fit("basket floor", "dark", ss.place(a, a + bw, b, b + 0.025, 0, bd), why)
			for _, da in ipairs({ 0, bw / 2 - 0.015, bw - 0.03 }) do Fit("basket post", "dark", ss.place(a + da, a + da + 0.03, b, b + bh, bd - 0.03, bd), why) end
			for _, da in ipairs({ 0, bw - 0.03 }) do Fit("basket post", "dark", ss.place(a + da, a + da + 0.03, b, b + bh, 0, 0.03), why) end
			Fit("basket rail", "dark", ss.place(a, a + bw, b + bh - 0.03, b + bh, bd - 0.03, bd), why)
			Fit("basket rail", "dark", ss.place(a, a + bw, b + bh * 0.5 - 0.015, b + bh * 0.5 + 0.015, bd - 0.03, bd), why)
			for _, da in ipairs({ 0, bw - 0.03 }) do Fit("basket rail", "dark", ss.place(a + da, a + da + 0.03, b + bh - 0.03, b + bh, 0, bd), why) end
			for _, da in ipairs({ 0.3, 0.9, 1.5 }) do if a + da < ss.a1 then Fit("jerrycan", "hull", ss.place(a + da, a + da + 0.345, b + 0.02, b + 0.4, 0.05, 0.215), "crew kit, no room inside") end end
		end)
	end
	-- the commander's machine gun on a ring round his hatch; its ammunition box
	local ty = F.tTop
	if not Mod then -- a modern turret has a remote gun instead
		Fit("gun ring", "dark", Bar({ F.cx, ty, F.cz }, { F.cx, ty + 0.06, F.cz }, 0.42, 16), "commander")
		Fit("pintle", "dark", Bar({ F.cx - 0.35, ty + 0.06, F.cz }, { F.cx - 0.35, ty + 0.4, F.cz }, 0.025, 8), "commander")
		Fit("machine gun", "dark", Bar({ F.cx - 0.35, ty + 0.42, F.cz - 0.4 }, { F.cx - 0.35, ty + 0.42, F.cz + 1.2 }, 0.03, 8), "commander")
		Fit("ammunition box", "hull", Box(F.cx - 0.28, F.cx - 0.17, ty + 0.3, ty + 0.5, F.cz - 0.15, F.cz + 0.15), "commander")
	end
	-- two antenna bases at the turret's back corners over the radios, whips up; the crosswind sensor's mast
	for _, x in ipairs({ -xo + 0.15, xo - 0.15 }) do
		Fit("antenna base", "dark", Bar({ x, ty, zo + 0.15 }, { x, ty + 0.12, zo + 0.15 }, 0.06, 10), "radios")
		Fit("antenna", "dark", Bar({ x, ty + 0.12, zo + 0.15 }, { x, ty + 1.6, zo + 0.15 }, 0.008, 6), "radios")
	end
	Fit("crosswind sensor", "dark", Bar({ 0, ty, zo + 0.25 }, { 0, ty + 0.55, zo + 0.25 }, 0.02, 6), "fire control computer")
	Fit("crosswind sensor", "dark", Box(-0.05, 0.05, ty + 0.55, ty + 0.62, zo + 0.15, zo + 0.35), "fire control computer")
	for _, x in ipairs({ -xo + 0.1, xo - 0.1 }) do for _, z in ipairs({ zo + 0.1, F.zTFo - 0.15 }) do
		Fit("lifting eye", "dark", Box(x - 0.02, x + 0.02, ty, ty + 0.08, z - 0.05, z + 0.05), "turret ring")
	end end

	-- 5. The hull's back: tow cables, shackles, pintle, spare track links, tools, phone, tail lights
	local zr = F.zBack - F.tRear
	local hBack = Surface(-F.half + 0.05, F.half - 0.05, F.guardY + 0.02, F.roofOut - 0.03, function(a0, a1, b0, b1, d0, d1) return Box(a0, a1, b0, b1, zr - d1, zr - d0) end)
	local hLow = Surface(-F.lowerOut + 0.05, F.lowerOut - 0.05, F.belly + 0.05, F.guardY - 0.02, function(a0, a1, b0, b1, d0, d1) return Box(a0, a1, b0, b1, zr - d1, zr - d0) end)
	Taken(hBack, -F.engW / 2 - 0.05, F.engW / 2 + 0.05, F.fl + 0.35, F.fl + 0.85) -- the exhaust louvre: nothing in its blast
	Taken(hLow, -F.engW / 2 - 0.05, F.engW / 2 + 0.05, F.fl + 0.35, F.fl + 0.85)
	k.hBack, k.hLow = hBack, hLow
	if Mod then Mod.Hull(k) end
	for _, s in ipairs({ -1, 1 }) do Put({ hBack }, "tail light", "glass", 0.16, 0.1, 0.08, "driving in convoy", s, 1) end
	Put({ hBack }, "infantry phone", "hull", 0.25, 0.25, 0.12, "radios", 1, -1)
	-- a tow cable folded double, an eye at each end, held by two clips
	local cable = { { 0.04, 0.96, 0.1, 0.35, 0, 0.04, "dark" }, { 0.04, 0.96, 0.65, 0.9, 0, 0.04, "dark" }, { 0, 0.05, 0, 1, 0, 0.05, "dark", "cable eye" },
		{ 0.95, 1, 0, 1, 0, 0.05, "dark", "cable eye" }, { 0.3, 0.32, 0, 1, 0, 0.06, "hull", "cable clip" }, { 0.68, 0.7, 0, 1, 0, 0.06, "hull", "cable clip" } }
	for i = 1, 2 do Shape({ hBack, hLow, tRight, tLeft }, "tow cable", 2.2, 0.12, 0.06, "recovery", -1, 1, cable) end
	for _, s in ipairs({ -1, 1 }) do Put({ hLow }, "tow hook", "dark", 0.14, 0.14, 0.16, "recovery", s, -1) end
	Put({ hLow }, "pintle", "dark", 0.12, 0.12, 0.2, "recovery", -1, -1)
	for _, s in ipairs({ -1, 1 }) do Put({ hBack, hLow }, "shackle", "dark", 0.12, 0.1, 0.08, "recovery", s, -1) end
	-- a spare link as it is: a steel shoe, two rubber pads, the centre guide horn, end connectors at both edges
	local link = { { 0, 1, 0.1, 0.9, 0, 0.03, "dark", "track shoe" }, { 0.06, 0.44, 0.15, 0.85, 0.03, 0.07, "rubber", "track pad" },
		{ 0.56, 0.94, 0.15, 0.85, 0.03, 0.07, "rubber", "track pad" }, { 0.46, 0.54, 0.2, 0.8, 0.03, 0.12, "dark", "guide horn" },
		{ 0, 0.05, 0, 1, 0, 0.06, "dark", "end connector" }, { 0.95, 1, 0, 1, 0, 0.06, "dark", "end connector" } }
	for i = 1, 4 do Shape({ hBack, hLow, tRight, tLeft }, "spare track link", F.trackW, 0.19, 0.12, "tracks", -1, -1, link) end
	-- tools in their brackets: a handle along the length, the working end at one end
	local function Clips(t) t[#t + 1] = { 0.2, 0.24, 0.15, 0.85, 0, 0.055, "hull", "tool bracket" } t[#t + 1] = { 0.6, 0.64, 0.15, 0.85, 0, 0.055, "hull", "tool bracket" } return t end
	local handle = function(to, b0, b1) return { 0, to, b0 or 0.4, b1 or 0.6, 0, 0.035, "dark", "handle" } end
	for _, t in ipairs({
		{ "sledgehammer", 0.9, 0.12, Clips({ handle(0.82), { 0.82, 1, 0, 1, 0, 0.09, "dark", "hammer head" } }) },
		{ "crowbar", 1.5, 0.06, Clips({ handle(0.93, 0.25, 0.75), { 0.93, 1, 0, 1, 0, 0.05, "dark", "bent tip" } }) },
		{ "shovel", 1.0, 0.25, Clips({ handle(0.7, 0.43, 0.57), { 0, 0.07, 0.3, 0.7, 0, 0.035, "dark", "grip" }, { 0.7, 1, 0.06, 0.94, 0, 0.02, "dark", "blade" } }) },
		{ "pickaxe", 0.9, 0.4, Clips({ handle(1, 0.46, 0.54), { 0.88, 0.96, 0, 1, 0, 0.05, "dark", "pick head" } }) },
		{ "axe", 0.85, 0.18, Clips({ handle(0.86), { 0.82, 0.95, 0.3, 1, 0, 0.025, "dark", "axe head" } }) },
		{ "track jack", 0.5, 0.25, { { 0, 0.15, 0, 1, 0, 0.05, "dark", "jack base" }, { 0.15, 0.85, 0.25, 0.75, 0, 0.12, "dark", "jack body" }, { 0.85, 1, 0.35, 0.65, 0, 0.08, "dark", "jack ram" } } },
	}) do Shape({ hBack, hLow, tRight, tLeft }, t[1], t[2], t[3], 0.12, "track repair", -1, -1, t[4]) end

	-- 6. The nose: tow eyes low on the lower glacis, headlights with guards at the top corners under the driver's sight
	local fl = F.floorIn
	for _, s in ipairs({ -1, 1 }) do
		local x = s * (F.lowerOut - 0.25)
		Fit("tow eye", "dark", Box(x - 0.07, x + 0.07, fl + 0.18, fl + 0.32, -0.32, 0.08), "recovery")
		-- headlights on the fender ends over the tracks, low enough to stay under the driver's sight
		local xl = s * (F.trackOut - F.trackW / 2)
		Fit("headlight", "glass", Box(xl - 0.09, xl + 0.09, F.guardY + 0.01, F.guardY + 0.14, 0.02, 0.14), "driver")
		Fit("light guard", "dark", Box(xl - 0.11, xl + 0.11, F.guardY + 0.14, F.guardY + 0.16, 0.0, 0.2), "driver")
	end
	v.missing = missing
	return v
end

return Kit
