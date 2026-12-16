-- General vehicle design, step 2 continued: the side view drawn as named parts. Each part: { name, job, on (the part it
-- is fixed to), side (a convex outline { z, y }), kind (how step 3 widens it) }. Pure Lua.
TW = TW or {}
local Side = TW.VehSide

local ceil, cos, floor, max, min, pi, rad, sin, sqrt = math.ceil, math.cos, math.floor, math.max, math.min, math.pi,
	math.rad, math.sin, math.sqrt
local Rect, Circle = Side.Rect, Side.Circle
local TRACK_T, ROAD_R = 0.07, 0.35

-- the taut belt round a set of circles { z, y, r }: their convex hull, anticlockwise
local function Belt(circles)
	local pts = {}
	for _, c in ipairs(circles) do
		for _, p in ipairs(Circle(c[1], c[2], c[3], 36)) do pts[#pts + 1] = p end
	end
	table.sort(pts, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
	local function Cross(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]) end
	local hull = {}
	local function Run(from, to, step)
		local start = #hull
		for i = from, to, step do
			while #hull >= start + 2 and Cross(hull[#hull - 1], hull[#hull], pts[i]) <= 1e-9 do hull[#hull] = nil end
			hull[#hull + 1] = pts[i]
		end
		hull[#hull] = nil
	end
	Run(1, #pts, 1)
	Run(#pts, 1, -1)
	return hull
end

local function Add(g, name, job, on, side, kind, extra)
	local part = extra or {}
	part.name, part.job, part.on, part.side, part.kind = name, job, on, side, kind
	g.parts[#g.parts + 1] = part
	return part
end

local function Tracks(d, g)
	local zR, zF = 0.48, g.length - 0.36
	local first, last = zR + 0.7, zF - 0.92
	local fit = floor((last - first) / (2 * ROAD_R + 0.08)) + 1 -- how many wheels the track has room for
	-- enough to carry the weight, and no gap so long that the track goes slack between wheels
	local n = max(4, min(fit, max(ceil(g.mass / 8), ceil((last - first) / 0.95) + 1)))
	g.contact = last - first
	g.wheels = n
	local circles = { { zR, g.idlerY + 0.02, g.endR }, { zF, g.idlerY, g.endR } }
	for i = 0, n - 1 do
		local z = first + (last - first) * i / (n - 1)
		circles[#circles + 1] = { z, ROAD_R + TRACK_T, ROAD_R + TRACK_T }
		Add(g, "road wheel " .. (i + 1), "carries a share of the weight onto the track", "lower hull",
			Circle(z, ROAD_R + TRACK_T, ROAD_R), "wheel", { round = { z, ROAD_R + TRACK_T, ROAD_R } })
	end
	Add(g, "drive sprocket", d.engineFront and "carries the track back" or "drives the track", "lower hull",
		Circle(zR, g.idlerY + 0.02, g.endR - TRACK_T), "wheel", { round = { zR, g.idlerY + 0.02, g.endR - TRACK_T } })
	Add(g, "idler", d.engineFront and "drives the track" or "tensions the track", "lower hull",
		Circle(zF, g.idlerY, g.endR - TRACK_T), "wheel", { round = { zF, g.idlerY, g.endR - TRACK_T } })
	Add(g, "track", "spreads the weight over the ground", "road wheel 1", Belt(circles), "belt", { thick = TRACK_T })
	Add(g, "side skirt", "sets off warheads before the hull and keeps dust down", "sponson",
		Rect(zR + 0.05, d.kit.deepSkirt and 0.52 or 0.84, g.glacisZ - 0.2, g.guard), "skirt")
	Add(g, "front skirt", "heavier plate where the hit is likeliest", "sponson",
		Rect(g.glacisZ - 0.2, d.kit.deepSkirt and 0.55 or 0.86, zF - 0.05, g.guard), "skirt", { heavy = true })
end

--- Where along the hull the weight sits.
function Side.CG(g)
	local mp = g.massParts
	local engineZ = (g.engine[1] + g.engine[2]) / 2
	local rest = mp.armour + mp.people + mp.fittings + mp.gear
	return (mp.power * engineZ + mp.weapon * g.turret.ringZ + rest * g.length * 0.5) / (mp.power + mp.weapon + rest)
end

local function Wheels(d, g)
	local r, n = g.tyreR, g.axles
	local first, last = r + 0.3, g.length - r - 0.85
	local need = (n - 1) * (2 * r + 0.1)
	if last - first < need then last = first + need g.length = last + r + 0.85 end
	g.contact = last - first
	local spare = (last - first) - need
	-- spare room goes between a front group and a rear group; with an odd count the larger group goes under the weight
	local function At(i, split)
		local z = first + i * (2 * r + 0.1)
		if n == 2 then return z + spare * i end
		return i >= split and z + spare or z
	end
	local split, best = n / 2, nil
	if n > 2 and n % 2 == 1 then
		for _, k in ipairs({ floor(n / 2), ceil(n / 2) }) do
			local sum = 0
			for i = 0, n - 1 do sum = sum + At(i, k) end
			local off = math.abs(sum / n - Side.CG(g))
			if not best or off < best then split, best = k, off end
		end
	end
	for i = 0, n - 1 do
		local z = At(i, split)
		Add(g, "wheel " .. (i + 1), "carries a share of the weight; the front ones steer", "lower hull", Circle(z, r, r), "tyre",
			{ round = { z, r, r } })
	end
end

local function Hull(d, g)
	local L, guard, roof, floor_ = g.length, g.guard, g.roof, g.floor
	local gz = g.glacisZ
	-- between the running gear: belly, the lower front plate up to the nose
	local run = g.tracked and 0.95 or min(1.5, L - (L - 0.85) + 0.45)
	g.lowerRun = run
	Add(g, "lower hull", "holds the floor, the suspension and the belly armour", nil,
		{ { 0.12, floor_ }, { L - run, floor_ }, { L - 0.06, guard }, { 0.02, guard }, { 0.02, floor_ + 0.25 } }, "tub")
	Add(g, "sponson", "widens the crew space out over the running gear", "lower hull",
		{ { 0, guard }, { L, guard }, { L, g.noseY }, { gz, roof }, { 0, roof } }, "sponson")
end

local function Deck(d, g)
	local roof, t = g.roof, g.turret
	local sweepR = d.casemate and 0 or d.manned and max(t.front - t.ringZ, t.ringZ - t.rear) or 0.6
	-- the engine's cooling sits over the engine, the driver's hatch and periscopes ahead of the turret
	local ez0, ez1 = g.engine[1] + 0.15, g.engine[2] - 0.15
	if d.engineFront and d.manned and not d.casemate then ez0 = max(ez0, t.ringZ + g.ring / 2 + 0.08) end -- clear of the ring
	if d.kit.turbine and not d.engineFront then
		Add(g, "radiator grille", "the turbine breathes through the whole deck", "sponson", Rect(ez0, roof - 0.02, ez1, roof + 0.025), "grille", { wide = true })
		Add(g, "exhaust louvre", "a turbine's hot gas needs the whole stern to leave by", "sponson", Rect(-0.07, g.guard + 0.02, 0, roof - 0.04), "louvre", { wide = true })
	elseif d.engineFront then
		Add(g, "radiator grille", "lets the engine's heat out", "sponson", Rect(ez0, roof - 0.02, min(ez1, g.glacisZ - 0.1), roof + 0.025), "grille")
	else
		local r = min(0.42, (ez1 - ez0) / 2)
		Add(g, "cooling fans", "draw air through the radiators", "sponson", Rect(ez0, roof, ez0 + 2 * r, roof + 0.05), "fans", { r = r })
		Add(g, "engine hatch", "lifts out the powerpack", "sponson", Rect(ez0 + 2 * r + 0.06, roof, ez1 + 0.1, roof + 0.025), "hatchlong")
		Add(g, "exhaust louvre", "vents the exhaust astern, away from the crew", "sponson", Rect(-0.05, g.guard + 0.05, 0, roof - 0.06), "louvre")
	end
	-- in a casemate the driver sits behind the sloped plate and leaves through its roof
	local dz, dy, on = g.driverZ, roof, "sponson"
	if d.casemate then dz, dy, on = t.trunnionZ + 0.55 - 0.93, t.roof, "turret" end
	Add(g, "driver hatch", "the driver's way in and head-out position", on, Rect(dz - 0.28, dy, dz + 0.28, dy + 0.05), "hatch")
	Add(g, "driver periscopes", "see the road with the hatch shut", on, Rect(dz + 0.29, dy, dz + 0.37, dy + 0.07), "scopes")
	if g.bay then
		Add(g, "rear door", "the troops' way out, away from the enemy", "sponson", Rect(-0.05, g.guard + 0.02, 0, roof - 0.1), "door")
		Add(g, "troop hatches", "air sentries and a second way out", "sponson", Rect(g.bay[1] + 0.2, roof, g.bay[1] + 0.85, roof + 0.05), "hatchpair")
	end
	Add(g, "headlights", "drive on roads by night", "sponson", Rect(g.length - 0.004, g.noseY - 0.1, g.length + 0.05, g.noseY - 0.01), "lights")
	g.sweep = sweepR
end

local function Weapon(d, g)
	local t, gun = g.turret, d.gun
	if not d.casemate then
		Add(g, "turret ring", "carries the turret and passes the recoil into the hull", "sponson",
			Rect(t.ringZ - g.ring / 2, g.roof, t.ringZ + g.ring / 2, t.base), "ring")
	end
	local mz = t.trunnionZ
	if d.manned then
		local plate = t.front - mz
		local step = d.casemate and t.rear or (t.ringZ - g.ring / 2)
		-- the bustle behind the ring is cut up to clear the engine deck as the turret turns
		if step - t.rear > 0.25 then
			Add(g, "bustle", "ready rounds behind a blast door, and the radio", "turret", { { t.rear, t.base + 0.14 }, { step, t.base + 0.14 },
				{ step, t.roof }, { t.rear, t.roof } }, "bustle")
		end
		t.hasBustle = step - t.rear > 0.25
		local back = t.hasBustle and step or t.rear
		-- the turret face and the gun are one assembly: a slot in the face for the trunnioned mantlet to elevate in
		local ty = t.trunnionY
		local lean = min(d.kit.rake * (t.roof - ty), t.front - t.trunnionZ + 0.05)
		local lowZ, highZ = t.front - plate * (d.kit.rake > 0.4 and 0.3 or 0.08), t.front - max(0.02, lean)
		if d.casemate then lowZ, highZ = t.front - 0.02, t.front - 0.6 end -- the upper plate slopes back like a glacis
		t.back, t.slotZ, t.slotLo, t.slotHi = back, t.trunnionZ - 0.15, ty - 0.22, ty + 0.22
		local function Face(y) -- how far forward the turret's face reaches at height y
			if y < ty - 0.12 then return lowZ + (t.front - lowZ) * (y - t.base) / (ty - 0.12 - t.base) end
			if y > ty + 0.12 then return t.front + (highZ - t.front) * (y - ty - 0.12) / (t.roof - ty - 0.12) end
			return t.front
		end
		t.Face = Face
		t.profile = { { back, t.base }, { lowZ, t.base }, { t.front, ty - 0.12 }, { t.front, ty + 0.12 }, { highZ, t.roof }, { back, t.roof } }
		Add(g, "turret", d.casemate and "a fixed house for the gun and crew" or "holds the gun and its armour",
			d.casemate and "sponson" or "turret ring", t.profile, "turret")
		Add(g, "mantlet", "the gun's own piece of the turret face: it elevates in the slot and closes it", "turret",
			{ { t.slotZ, t.slotLo }, { Face(t.slotLo) + 0.04, t.slotLo }, { t.front + 0.04, ty - 0.12 }, { t.front + 0.04, ty + 0.12 },
				{ Face(t.slotHi) + 0.04, t.slotHi }, { t.slotZ, t.slotHi } }, "mantlet")
		mz = t.front + 0.04
		if d.kit.wedge and not d.casemate then
			local reach = 0.35 + d.gun.cal * 2
			Add(g, "wedge modules", "set a shot off and bend it before it reaches the face", "turret",
				{ { t.front, t.base + 0.02 }, { t.front + reach, ty - 0.02 }, { t.front, t.roof } }, "wedge", { reach = reach })
		end
	else
		Add(g, "turret", "a remote mount: the gunner stays under armour", "turret ring", Rect(t.ringZ - 0.22, t.base, t.ringZ + 0.22, t.trunnionY - 0.06), "pedestal")
		Add(g, "mantlet", "the gun's cradle and its motors", "turret", Rect(t.ringZ - 0.35, t.trunnionY - 0.06, t.trunnionZ + 0.15, t.trunnionY + 0.14), "cradle")
		mz = t.trunnionZ + 0.15
		t.roof = t.trunnionY + 0.34
		Add(g, "gunner sight", "aims the gun from under armour", "mantlet", Rect(t.ringZ - 0.2, t.trunnionY + 0.14, t.ringZ + 0.12, t.roof), "sight")
	end
	local muzzle = t.trunnionZ + gun.cal * gun.lcal
	local r = max(0.02, gun.cal * 0.72)
	if gun.sleeve then
		local mid = mz + (muzzle - mz) * 0.55
		Add(g, "barrel root", "the thick end that takes the pressure", "mantlet", Rect(mz, t.trunnionY - r * 1.35, mid, t.trunnionY + r * 1.35), "round", { r = r * 1.35 })
		Add(g, "fume extractor", "clears propellant gas before the breech opens", "barrel root", Rect(mid, t.trunnionY - r * 1.7, mid + 0.7, t.trunnionY + r * 1.7), "round", { r = r * 1.7 })
		Add(g, "barrel", "gives the shot its speed", "fume extractor", Rect(mid + 0.7, t.trunnionY - r, muzzle, t.trunnionY + r), "round", { r = r })
	else
		Add(g, "barrel", "gives the shot its speed", "mantlet", Rect(mz, t.trunnionY - r, muzzle, t.trunnionY + r), "round", { r = r })
	end
	g.muzzle = muzzle
	if d.manned and not d.crewed then
		Add(g, "gunner sight", "the crew aim from the hull through it", "turret", Rect(t.ringZ + 0.2, t.roof, t.ringZ + 0.62, t.roof + 0.2), "sight")
		if d.req.obscurants then Add(g, "smoke dischargers", "hide the vehicle at once", "turret",
			Rect(t.ringZ - 0.55, t.roof - 0.32, t.ringZ - 0.05, t.roof - 0.1), "smoke") end
		Add(g, "radio antenna", "talks to the rest of the unit", t.hasBustle and "bustle" or "turret",
			Rect(t.rear + 0.12, t.roof, t.rear + 0.18, t.roof + 1.2), "antenna")
	elseif d.manned then
		local cz = t.ringZ - 0.35
		Add(g, "commander cupola", "all-round view, head out or shut in", "turret", Rect(cz - 0.34, t.roof, cz + 0.34, t.roof + 0.13), "cupola")
		Add(g, "gunner sight", "finds and ranges the target", "turret", Rect(t.ringZ + 0.2, t.roof, t.ringZ + 0.62, t.roof + 0.2), "sight")
		if not d.autoloader and not d.casemate then
			Add(g, "loader hatch", "the loader's way in", "turret", Rect(cz - 0.3, t.roof, cz + 0.3, t.roof + 0.04), "hatchleft")
		end
		if d.req.obscurants then Add(g, "smoke dischargers", "hide the vehicle at once", "turret", Rect(t.ringZ - 0.55, t.roof - 0.32, t.ringZ - 0.05, t.roof - 0.1), "smoke") end
		Add(g, "radio antenna", "talks to the rest of the unit", t.hasBustle and "bustle" or "turret", Rect(t.rear + 0.12, t.roof, t.rear + 0.18, t.roof + 1.2), "antenna")
	else
		Add(g, "radio antenna", "talks to the rest of the unit", "sponson", Rect(0.15, g.roof, 0.21, g.roof + 1.2), "antenna")
	end
end

--- Step 2: the whole vehicle as seen from the side.
function Side.Draw(d)
	local g = Side.Settle(d)
	if g.tracked then Hull(d, g) Tracks(d, g) else Wheels(d, g) Hull(d, g) end
	Deck(d, g)
	Weapon(d, g)
	if d.kit.era and g.tracked then
		Add(g, "reactive bricks", "explode against a shaped charge or a long rod", "sponson",
			{ { g.glacisZ, g.roof }, { g.length, g.noseY } }, "era")
	end
	Side.Fittings(d, g)
	return g
end
