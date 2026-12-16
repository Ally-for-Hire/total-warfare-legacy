-- Puts a turret together the way it is built: a thick core round the gun and crew, a thin box behind for what only needs
-- keeping dry and apart, the gun's own mount in the face, and then only what the crew needs, each seated on a face of
-- the solid under it. Lines are shared: one roof height, and the rear box carries the core's side line back.
local Compose = {}
local Geom = dofile("dev/tools/vehsolve/geom.lua")
local Armour = dofile("dev/tools/vehsolve/armour.lua")
local Mantlet = dofile("dev/tools/vehsolve/mantlet.lua")
local Kit = dofile("dev/tools/vehsolve/kit.lua")

local abs, cos, max, min, pi, sin = math.abs, math.cos, math.max, math.min, math.pi, math.sin

local PAINT = { armour = "112,118,88", plate = "104,110,82", fitting = "88,94,70", dark = "44,46,40", glass = "84,128,150" }

Compose.PAINT = PAINT

local function P(nx, ny, nz, h) return { n = { nx, ny, nz }, h = h } end
local function Box(x0, x1, y0, y1, z0, z1)
	return { P(1, 0, 0, x1), P(-1, 0, 0, -x0), P(0, 1, 0, y1), P(0, -1, 0, -y0), P(0, 0, 1, z1), P(0, 0, -1, -z0) }
end
-- a round thing along axis 2 (upright) or 3 (fore and aft)
local function Round(axis, cx, cy, cz, r, from, to, sides)
	local planes = {}
	for i = 0, sides - 1 do
		local a = 2 * pi * (i + 0.5) / sides
		if axis == 2 then planes[#planes + 1] = P(cos(a), 0, sin(a), cos(a) * cx + sin(a) * cz + r)
		else planes[#planes + 1] = P(cos(a), sin(a), 0, cos(a) * cx + sin(a) * cy + r) end
	end
	local n = axis == 2 and { 0, 1, 0 } or { 0, 0, 1 }
	planes[#planes + 1] = P(n[1], n[2], n[3], to)
	planes[#planes + 1] = P(-n[1], -n[2], -n[3], -from)
	return planes
end

--- The finished turret: { parts = { { name, paint, body } }, skin = core armour, roof, front }.
function Compose.Turret(win, problem)
	local parts, n = {}, 0
	local function Add(name, paint, planes)
		local body = Geom.Body(planes)
		if body then parts[#parts + 1] = { name = name, paint = PAINT[paint], body = body, planes = planes } end
		return body
	end
	local ty, arr, gun = win.ty, win.arr, win.gun
	local core, store = {}, nil
	local crewRear = 9
	for _, b in ipairs(win.boxes) do
		if b.who == "crew" then core[#core + 1] = b crewRear = min(crewRear, b[5]) end
		if b.what == "breech" then core[#core + 1] = b end
		if b.who == "ammo" and b[4] > 0.02 then store = b end
	end
	-- the roof sits over the crew's heads; a gun that tips higher gets its own hump, not a taller turret
	local breech
	for _, b in ipairs(core) do if b.what == "breech" then breech = b end end
	local heads = ty + 0.3
	for _, b in ipairs(core) do if b.who == "crew" then heads = max(heads, b[4]) end end
	-- a hump a few centimetres high is nothing: raise the one roof instead
	if breech[4] - heads < 0.2 then heads = max(heads, breech[4]) end
	local low = {}
	for i, b in ipairs(core) do low[i] = { b[1], b[2], b[3], min(b[4], heads), b[5], b[6], what = b.what, who = b.who } end
	local back = min(crewRear, breech[5]) - 0.05
	for _, b in ipairs(low) do if b.what == "breech" then b[5] = back end end
	-- the roof must be big enough for each person's hatch, so the armour is solved round them too
	for _, b in ipairs(core) do
		if b.who == "crew" then
			local x, z = (b[1] + b[2]) / 2, (b[5] + b[6]) / 2 - 0.05
			back = min(back, z - 0.31)
			low[#low + 1] = { x - 0.26, x + 0.26, heads - 0.02, heads, z - 0.26, z + 0.26, who = "roof" }
		end
	end
	-- one shape both sides: one jig, one set of plates, and no weak side
	for i = 1, #low do
		local b = low[i]
		low[#low + 1] = { -b[2], -b[1], b[3], b[4], b[5], b[6], what = b.what, who = b.who }
	end
	local coreBack = back - problem.skin
	local need = setmetatable({ back = coreBack }, { __index = problem })
	local skin = assert(Armour.Solve(low, need, win.means), "no skin round the core")
	local planes = skin.planes
	-- the roof runs down over whatever stands below its height at the front, never into it
	local top = -9
	for _, p in ipairs(Geom.Body(planes).v) do top = max(top, p[2]) end
	local nose = -9
	for _, p in ipairs(Geom.Body(planes).v) do nose = max(nose, p[3]) end
	local tilt = math.rad(13)
	local n = { 0, math.cos(tilt), math.sin(tilt) }
	planes[#planes + 1] = { n = n, h = max(Geom.Reach(low, n) + problem.skin, n[2] * top + n[3] * (nose - 1.1)), t = problem.skin, kind = "roof" }
	local body = assert(Geom.Body(planes))
	parts[#parts + 1] = { name = "armoured core", paint = PAINT.armour, body = body, planes = planes }
	local roof, half = 0, 0
	for _, v in ipairs(body.v) do
		roof = max(roof, v[2])
		if v[3] < coreBack + 0.01 then half = max(half, abs(v[1])) end
	end
	-- where the face is at gun height
	local front = 9
	for _, p in ipairs(planes) do
		if p.n[3] > 0.05 then front = min(front, (p.h - p.n[2] * ty) / p.n[3]) end
	end

	-- seen from above a turret is never wider than it is long: the length behind the gun balances it on the ring and
	-- holds rounds or stores. The core's own sides run on back, so it stays one turret.
	local tip, width = -9, 0
	for _, v in ipairs(body.v) do tip, width = max(tip, v[3]), max(width, 2 * abs(v[1])) end
	local floor = max(0.12, (problem.deck or 0) + 0.07)
	local rear = min(store and store[5] - problem.skin or coreBack, tip - width * 1.22)
	local bw = half
	if rear < coreBack - 0.0005 then
		local box = { P(0, 1, 0, roof), P(0, -1, 0, -floor), P(0, 0, 1, coreBack), P(0, 0, -1, -rear) }
		for _, p in ipairs(planes) do
			if abs(p.n[1]) > 0.9 and abs(p.n[3]) < 0.01 then box[#box + 1] = p end
		end
		-- it hangs out over the deck, so its underside climbs to the back and its corners are drawn in to swing clear
		local long, lift = coreBack - rear, min(0.22, (roof - floor) * 0.45)
		if long > 0.25 then
			local up = math.atan(lift / long)
			box[#box + 1] = P(0, -math.cos(up), -math.sin(up), -math.cos(up) * floor - math.sin(up) * coreBack)
			local t, x = math.rad(24), half * 0.8
			for _, s in ipairs({ -1, 1 }) do box[#box + 1] = P(s * math.sin(t), 0, -math.cos(t), math.sin(t) * x - math.cos(t) * rear) end
		end
		-- nothing out here to protect: the sides fold in underneath, and the roof falls away to the rear
		local fold = math.rad(34)
		for _, s in ipairs({ -1, 1 }) do
			box[#box + 1] = P(s * math.cos(fold), -math.sin(fold), 0, math.cos(fold) * half - math.sin(fold) * (floor + (roof - floor) * 0.55))
		end
		local drop = math.rad(7)
		box[#box + 1] = P(0, math.cos(drop), -math.sin(drop), math.cos(drop) * roof - math.sin(drop) * coreBack)
		local made = Add(store and "ammunition bustle" or "rear stowage box", "armour", box)
		bw = 0
		for _, v in ipairs(made.v) do if v[2] > roof - 0.01 then bw = max(bw, abs(v[1])) end end
	else
		rear = coreBack
		for _, v in ipairs(body.v) do if v[2] > roof - 0.01 and v[3] < coreBack + 0.01 then bw = min(bw, abs(v[1])) end end
	end

	-- where the face is at a point of the front
	local function Face(x, y)
		local z = 9
		for _, p in ipairs(planes) do
			if p.n[3] > 0.05 then z = min(z, (p.h - p.n[1] * x - p.n[2] * y) / p.n[3]) end
		end
		return z
	end
	local m = Mantlet.Design(setmetatable({ gunData = gun }, { __index = problem }), win.means, skin, front, roof, ty, win.zt)
	m.down = problem.depression
	-- the face is recessed round the mantlet: a wall it closes against, with the cheeks running past on each side
	local notch = m.wide / 2 + 0.02
	local function Cut(...)
		local cut = { ... }
		for _, p in ipairs(planes) do cut[#cut + 1] = p end
		return cut
	end
	-- a face where two pieces of the one shell meet is inside it: marked, so it is never drawn
	local function In(nx, ny, nz, h) return { n = { nx, ny, nz }, h = h, cut = true } end
	table.remove(parts, 1)
	Add("armoured core", "armour", Cut(P(0, 0, 1, m.wall), In(1, 0, 0, notch), In(-1, 0, 0, notch)))
	for _, side in ipairs({ -1, 1 }) do
		Add("cheek root", "armour", Cut(In(-side, 0, 0, -notch), In(0, 0, 1, m.wall)))
		Add("cheek", "armour", Cut(P(-side, 0, 0, -notch), In(0, 0, -1, -m.wall)))
	end
	for _, part in ipairs(parts) do part.q = 1 end -- one welded shell: no seam lines in the drawing

	-- the hump over the breech
	local top = breech[4]
	if top > roof + 0.12 then -- anything less is swallowed by the roof plate
		Add("breech hump", "armour", { P(1, 0, 0, gun.half + 0.02), P(-1, 0, 0, gun.half + 0.02), P(0, 1, 0, top + 0.05),
			P(0, -1, 0, -roof), P(0, 0, -1, -coreBack), P(0, 0, 1, front - 0.25) })
	end
	local nose = win.zt + m.reach -- where the barrel leaves the mount
	Add("mantlet", "fitting", Mantlet.Shield(m))
	local tube = gun.tube or 0.083
	-- the collar the barrel is clamped in
	Add("barrel collar", "dark", Round(3, 0, ty, 0, tube * 1.9, nose - 0.04, nose + 0.08, 12))
	local muzzle = win.zt + (gun.long or gun.back * 5)
	Add("gun sleeve", "fitting", Round(3, 0, ty, 0, tube * 1.4, nose, nose + 0.6, 12))
	Add("barrel", "armour", Round(3, 0, ty, 0, tube, nose + 0.6, muzzle, 12))
	if arr.up > 0 and not gun.tube then Add("fume extractor", "fitting", Round(3, 0, ty, 0, 0.125, nose + 2.3, nose + 2.95, 12)) end
	-- the coaxial gun rides in a wide mantlet; otherwise it needs its own port in the wall beside the gun
	local cx, cy = m.coax and m.wide / 2 - 0.12 or notch + 0.1, ty + 0.05
	local at = m.coax and nose or Face(cx, cy)
	Add("coaxial gun", "dark", Round(3, cx, cy, 0, 0.032, at - 0.15, at + 0.09, 8))

	-- is a spot on the core roof wide enough for something of radius r there?
	local function OnRoof(x, z, r)
		for _, p in ipairs(planes) do
			if p.n[2] < 0.999 and p.n[1] * x + p.n[2] * roof + p.n[3] * z > p.h - r * math.sqrt(1 - p.n[2] ^ 2) + 1e-6 then return false end
		end
		if abs(x) - r < notch and z + r > m.wall then return false end
		return z - r >= coreBack
	end
	local function Seat(x, z, r)
		for _ = 1, 40 do
			if OnRoof(x, z, r) then return x, z end
			x, z = x * 0.97, z - 0.015
		end
		return x, z
	end
	local cupola
	local taken = {} -- circles { x, z, r } of roof already spoken for
	local function Take(x, z, r) taken[#taken + 1] = { x, z, r } end
	local function Free(x, z, r)
		for _, c in ipairs(taken) do
			if (x - c[1]) ^ 2 + (z - c[2]) ^ 2 < (r + c[3]) ^ 2 then return false end
		end
		return OnRoof(x, z, r)
	end
	local function Hatch(x, z, name)
		Take(x, z, 0.29)
		Add(name, "fitting", Round(2, x, 0, z, 0.29, roof, roof + 0.05, 14))
	end
	local function Sight(name, x, z, w, h, d)
		Add(name, "fitting", Box(x - w, x + w, roof, roof + h, z - d, z + d))
		Add(name .. " window", "glass", Box(x - w + 0.04, x + w - 0.04, roof + h * 0.35, roof + h - 0.04, z + d, z + d + 0.015))
	end
	local function Cupola(x, z)
		cupola = { x, z }
		Take(x, z, 0.33)
		Add("commander cupola", "fitting", Round(2, x, 0, z, 0.31, roof, roof + 0.1, 14))
		Add("commander hatch", "armour", Round(2, x, 0, z, 0.23, roof + 0.1, roof + 0.15, 14))
		Add("vision band", "glass", Round(2, x, 0, z, 0.32, roof + 0.035, roof + 0.075, 14))
	end
	for _, b in ipairs(win.boxes) do
		if b.who == "crew" then
			local x, z = Seat((b[1] + b[2]) / 2, (b[5] + b[6]) / 2 - 0.05, 0.3)
			local name = b.what:match("^%a+")
			if name == "commander" then Cupola(x, z)
			elseif name == "gunner" then
				Hatch(x, z - 0.02, "gunner hatch")
				local sx, sz = Seat(x, z + 0.62, 0.22)
				if sz > z + 0.45 then Take(sx, sz, 0.2) Sight("gunner sight", sx, sz, 0.2, 0.2, 0.2) end
			else Hatch(x, z, "loader hatch") end
		end
	end
	local rich = problem.money >= 0.8
	if arr.up == 0 then
		Sight("gunner sight", -(half * 0.55), (coreBack + front) / 2 + 0.1, 0.16, 0.24, 0.2)
		Add("sight mast", "fitting", Round(2, half * 0.5, 0, coreBack + 0.25, 0.09, roof, roof + 0.22, 8))
		Add("panoramic sight", "fitting", Box(half * 0.5 - 0.14, half * 0.5 + 0.14, roof + 0.22, roof + 0.46, coreBack + 0.11, coreBack + 0.39))
		Add("panoramic sight window", "glass", Box(half * 0.5 - 0.1, half * 0.5 + 0.1, roof + 0.27, roof + 0.42, coreBack + 0.39, coreBack + 0.405))
	elseif rich then
		-- the commander's own sight: the clear spot furthest back, where it sees over everything else
		local px, pz
		for z = coreBack + 0.17, front, 0.05 do
			for _, x in ipairs({ half * 0.62, -half * 0.62, half * 0.35, -half * 0.35 }) do
				if not px and abs(x) - 0.14 > gun.half + 0.02 and Free(x, z, 0.16) then px, pz = x, z end
			end
		end
		if px then
			Add("sight mast", "fitting", Round(2, px, 0, pz, 0.09, roof, roof + 0.24, 8))
			Add("panoramic sight", "fitting", Box(px - 0.13, px + 0.13, roof + 0.24, roof + 0.46, pz - 0.13, pz + 0.13))
			Add("panoramic sight window", "glass", Box(px - 0.09, px + 0.09, roof + 0.28, roof + 0.42, pz + 0.13, pz + 0.145))
		end
	end

	local pack, weighs = Kit.Fit({ Add = Add, Face = Face, Free = Free, Take = Take, planes = skin.planes, problem = problem, skin = skin,
		roof = roof, front = front, coreBack = coreBack, rear = rear, base = floor, bw = bw, half = half, notch = notch, wide = width,
		rich = rich, round = win.means.round, cupola = cupola, stored = arr.store == "rack" or arr.store == "magazine" })

	return { parts = parts, skin = skin, roof = roof, front = front, rear = rear, mantlet = m, long = tip - rear, wide = width,
		pack = pack, weighs = weighs,
		section = Mantlet.Section(m, function(y) return Face(0, y) end, ty, win.zt, roof, gun) }
end

return Compose
