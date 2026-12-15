-- Stress test for the generator in dev/tools/tank: builds its briefs and hard variations of them, then judges what comes
-- out against physics and tactics. It only reads the generator: tank.lua's source is loaded up to its file-writing part.
--   luajit dev/tools/realism/tank_stress.lua [streets=<data/tw_live/streets.json copy>] [quick]
-- Frame: metres, x right, y up, z forward; the hull's nose is at z = 0 and it runs to -long.
local abs, atan, deg, floor, max, min, rad, sin, cos, sqrt = math.abs, math.atan, math.deg, math.floor, math.max, math.min, math.rad, math.sin, math.cos, math.sqrt

local source = assert(io.open("dev/tools/tank/tank.lua", "r")):read("*a")
local cut = assert(source:find("-- the briefs: requirements only", 1, true), "tank.lua changed: the briefs marker is gone")
local T = assert(loadstring(source:sub(1, cut - 1) .. "\nreturn { Design = Design, Body = Body, Area = Area, TopOf = TopOf, Dot = Dot }", "tank.lua"))()
local BRIEFS = dofile("dev/tools/tank/briefs.lua")
local Vehicle = dofile("dev/tools/realism/vehicle.lua")

local streetsPath, quick
for _, given in ipairs(arg) do
	if given == "quick" then quick = true else streetsPath = given:match("^streets=(.+)$") or streetsPath end
end

-- Approximate real figures per brief (from memory, unverified): combat mass t, turret ring distance from the nose as a
-- share of hull length, overall height m.
local REAL = {
	["Abrams"] = { mass = { 55, 68 }, ring = { 0.4, 0.6 }, height = { 2.2, 2.7 }, rearEngine = true },
	["T-72"] = { mass = { 40, 47 }, ring = { 0.4, 0.6 }, height = { 2.1, 2.5 }, rearEngine = true },
	["Leopard"] = { mass = { 55, 67 }, ring = { 0.4, 0.6 }, height = { 2.3, 2.8 }, rearEngine = true },
	["Merkava"] = { mass = { 60, 68 }, ring = { 0.45, 0.7 }, height = { 2.3, 2.8 } },
	["IFV"] = { mass = { 23, 40 }, height = { 2.3, 3.2 } },
	["Wheeled carrier"] = { mass = { 13, 25 }, height = { 2.2, 3.1 } },
	["Supply lorry"] = { mass = { 11, 18 }, height = { 2.5, 3.5 } },
	["Technical"] = { mass = { 2.2, 3.8 }, height = { 1.8, 2.8 } },
}

local found, order = {}, {}
local function Gap(who, id, detail)
	if not found[id] then found[id] = {} order[#order + 1] = id end
	found[id][#found[id] + 1] = who .. ": " .. detail
end
local function Outside(v, band) return v < band[1] or v > band[2] end

local function Faces(planes)
	local list = {}
	for _, f in ipairs(planes and T.Body(planes) or {}) do
		local c = { 0, 0, 0 }
		for _, p in ipairs(f.loop) do for k = 1, 3 do c[k] = c[k] + p[k] / #f.loop end end
		list[#list + 1] = { n = f.n, t = f.t or 0, area = T.Area(f.loop), at = c, loop = f.loop }
	end
	return list
end

local function Extent(faces)
	local lo, hi = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
	for _, f in ipairs(faces) do for _, p in ipairs(f.loop) do for k = 1, 3 do lo[k], hi[k] = min(lo[k], p[k]), max(hi[k], p[k]) end end end
	return lo, hi
end

-- Share of the presented area whose line-of-sight thickness is under need, worst over the azimuths.
local function Sweep(faces, from, to, need)
	local worst, thin, square = 0, 1e9, false
	for a = from, to, 5 do
		local d, shown, weak = { sin(rad(a)), 0, cos(rad(a)) }, 0, 0
		for _, f in ipairs(faces) do
			local c = T.Dot(f.n, d)
			if c > 1e-3 then
				shown = shown + f.area * c
				if f.t / c < need * 0.98 then weak, square = weak + f.area * c, square or c >= 0.35 end
				thin = min(thin, f.t / c)
			end
		end
		if shown > 0 then worst = max(worst, weak / shown) end
	end
	return worst, thin, square
end

local function Within(planes, p, slack)
	for _, pl in ipairs(planes) do if T.Dot(pl.n, p) > pl.h - (pl.t or 0) + slack then return false end end
	return true
end

local function Boxes(o)
	local list = {}
	for _, s in ipairs(o.order) do
		if s.z then
			for i, b in ipairs(s.items) do
				list[#list + 1] = { slab = s, x0 = b[1], x1 = b[2], y0 = b[3], y1 = b[4], z0 = s.z + min(b[5], b[6]), z1 = s.z + max(b[5], b[6]),
					name = s.name .. " #" .. i, basket = s.ring ~= nil }
			end
		end
	end
	return list
end

-- where a solid's underside is over (x, z), or nil off its footprint
local function BottomOf(planes, x, z)
	local y = -1e9
	for _, p in ipairs(planes) do
		local rest = p.h - p.n[1] * x - p.n[3] * z
		if p.n[2] < -0.05 then y = max(y, rest / p.n[2]) elseif abs(p.n[2]) <= 0.05 and rest < 0 then return nil end
	end
	local top = T.TopOf(planes, x, z)
	return y > -1e8 and top and top > y and y or nil
end

local function Judge(req, o, who, real)
	local hull = {}
	for _, sh in ipairs(o.shells) do for _, f in ipairs(Faces(sh.g.planes)) do hull[#hull + 1] = f end end
	local turret = Faces(o.turret)
	local lo, hi = Extent(hull)
	local height = max(hi[2], o.turret and select(2, Extent(turret))[2] or 0)
	local mass = o.mass

	if real then
		if Outside(mass, real.mass) then Gap(who, "mass against the real vehicle", string.format("%.0f t, real about %g-%g (%s)", mass, real.mass[1], real.mass[2], o.split)) end
		if Outside(height, real.height) then Gap(who, "overall height", string.format("%.2f m, real %g-%g", height, real.height[1], real.height[2])) end
		if real.rearEngine and o.ch.layout ~= "rear" then Gap(who, "engine not at the rear", "layout " .. o.ch.layout) end
		if real.ring and o.ring then
			local share = (hi[3] - o.ring[2]) / (hi[3] - lo[3])
			if Outside(share, real.ring) then Gap(who, "turret position along the hull", string.format("ring %.2f of the length from the nose, real %g-%g", share, real.ring[1], real.ring[2])) end
		end
	end
	local shield = o.ch.layout == "front" and 0.1 or o.ch.layout == "beside" and 0.05 or 0
	if shield > 0 and req.front > 0 then
		for _, s in ipairs(o.order) do
			if s.engine and s.z then
				local covered = min(1, (s.engine[5] * (s.engine[2] - o.run.belly)) / ((hi[1] - lo[1]) * (hi[2] - o.run.belly)))
				Gap(who, "engine counted as front armour", string.format("hull front is %.0f mm under the brief everywhere, but the engine stands behind only %.0f%% of that face", shield * 1000, covered * 100))
			end
		end
	end
	if o.turret then
		local _, thi = Extent(turret)
		local share = (thi[2] - hi[2]) / (hi[2] - o.run.belly)
		if share > 0.65 then Gap(who, "turret stands too tall", string.format("%.2f of the hull's height above its roof (real 0.55-0.65)", share)) end
		for _, c in ipairs({ { "turret front arc", turret, -30, 30, req.front }, { "hull front arc", hull, -15, 15, max(0, req.front - shield) },
			{ "hull side", hull, 60, 120, req.side }, { "turret side", turret, 60, 120, req.side } }) do
			if c[5] > 0 then
				local share2, thin, square = Sweep(c[2], c[3], c[4], c[5])
				if share2 > 0.05 then Gap(who, "armour short of its own requirement: " .. c[1], string.format("%.0f%% under %.0f mm (thinnest %.0f)%s", share2 * 100, c[5] * 1000, thin * 1000,
					square and "" or ", all on faces met past 70 deg that it expects shot to glance off (ACF long rods only glance past 80)")) end
			end
		end
	elseif req.front + req.side > 0 then
		local share, thin = Sweep(hull, 60, 120, req.side)
		if share > 0.05 then Gap(who, "armour short of its own requirement: hull side", string.format("%.0f%% under %.0f mm (thinnest %.0f)", share * 100, req.side * 1000, thin * 1000)) end
	end

	-- Width, ground, power
	local width = hi[1] - lo[1]
	if max(width, req.width) > req.width + 0.1 then Gap(who, "wider than its brief", string.format("%.2f m for %.2f m asked", width, req.width)) end
	if not o.axles then
		local contact = o.long * 0.85
		local pressure = mass * 9.81 / (2 * o.run.w * contact)
		if pressure > req.soil * 1.05 then Gap(who, "sinks: ground pressure over the soil's", string.format("%.0f kPa on %.0f kPa soil", pressure, req.soil)) end
		local ratio = contact / (req.width - o.run.w)
		if Outside(ratio, { 1.2, 1.8 }) then Gap(who, "steering ratio", string.format("track contact / gauge %.2f (turns on tracks between 1.2 and 1.8)", ratio)) end
	end
	local hpt = o.power * 1.341 / mass
	if hpt < 12 then Gap(who, "underpowered", string.format("%.1f hp/t at the speed asked (%g km/h)", hpt, req.speed)) end

	-- Where the weight is: armour at its faces, engine and gun where they sit, the rest spread over the hull
	local sum, mx, my, mz = 0, 0, 0, 0
	local function Add(kg, x, y, z) sum, mx, my, mz = sum + kg, mx + kg * x, my + kg * y, mz + kg * z end
	for _, list in ipairs({ hull, turret }) do for _, f in ipairs(list) do Add(f.area * f.t * 7.85 / (req.gain or 1), f.at[1], f.at[2] - f.n[2] * f.t / 2, f.at[3]) end end
	local armour = sum
	local engineKg = o.power * (o.ch.engine == "turbine" and 4 or 5) / 1000
	for _, s in ipairs(o.order) do if s.engine and s.z then Add(engineKg, s.engine[1], s.engine[2] - 0.3, s.z + s.engine[3]) end end
	if o.pivot and o.gun then Add(o.gun.mass, 0, o.pivot[2], o.pivot[3]) end
	local rest = max(0, mass - sum)
	Add(rest, 0, o.run.top, (lo[3] + hi[3]) / 2)
	if armour > mass then Gap(who, "weights do not add up", string.format("the armour alone is %.0f t of %.0f t", armour, mass)) end
	local cx, cy, cz = mx / sum, my / sum, mz / sum
	local trim = (cz - (lo[3] + hi[3]) / 2) / (hi[3] - lo[3])
	if abs(trim) > 0.08 then Gap(who, "nose or tail heavy", string.format("centre of gravity %+.2f of the length from the middle", trim)) end
	if abs(cx) > 0.15 then Gap(who, "lopsided", string.format("centre of gravity %+.2f m off centre", cx)) end
	local tip = deg(atan((req.width / 2 - o.run.w / 2) / cy))
	if tip < 40 then Gap(who, "tips over", string.format("rolls at %.0f deg of side slope (centre %.2f m up)", tip, cy)) end

	-- Everything it holds: inside the armour, not inside each other, and clear of the turning basket
	local boxes = Boxes(o)
	for _, b in ipairs(boxes) do
		local planes
		for _, sh in ipairs(o.shells) do if sh.slab == b.slab then planes = sh.g.planes end end
		planes = planes or o.shells[1].g.planes
		local out = 0
		for _, x in ipairs({ b.x0, b.x1 }) do for _, y in ipairs({ b.y0, b.y1 }) do for _, z in ipairs({ b.z0, b.z1 }) do
			if not Within(planes, { x, y, z }, 0.01) then out = out + 1 end
		end end end
		if out > 0 and b.slab.enclose ~= "walls" then Gap(who, "contents poke out of the armour", b.name .. " (" .. out .. " of 8 corners)") end
	end
	for i, a in ipairs(boxes) do
		for j = i + 1, #boxes do
			local b = boxes[j]
			local dx, dy, dz = min(a.x1, b.x1) - max(a.x0, b.x0), min(a.y1, b.y1) - max(a.y0, b.y0), min(a.z1, b.z1) - max(a.z0, b.z0)
			if dx > 0.02 and dy > 0.02 and dz > 0.02 and not (a.basket and b.basket) then Gap(who, "contents overlap", string.format("%s and %s by %.2f x %.2f x %.2f m", a.name, b.name, dx, dy, dz)) end
		end
	end
	if o.ring then
		for _, b in ipairs(boxes) do
			if not b.basket and b.y1 > o.run.belly + 0.1 then
				local nx, nz = max(b.x0, min(0, b.x1)), max(b.z0, min(o.ring[2], b.z1))
				local near = sqrt(nx * nx + (nz - o.ring[2]) ^ 2)
				if near < o.ring[3] * 0.75 and b.y0 < o.ring[1] then Gap(who, "turret basket sweeps through the hull's contents", string.format("%s reaches %.2f m from the ring axis (basket %.2f)", b.name, near, o.ring[3] * 0.75)) end
			end
		end
	end
	-- Turret traverse and gun depression over the whole circle
	if o.turret then
		local rz, worst, at = o.ring[2], 0, 0
		for r = o.ring[3] + 0.05, 4, 0.1 do
			local under, over = 1e9, -1e9
			for a = 0, 355, 5 do
				local x, z = r * sin(rad(a)), rz + r * cos(rad(a))
				local bottom = BottomOf(o.turret, x, z)
				if bottom then under = min(under, bottom) end
				for _, sh in ipairs(o.shells) do over = max(over, T.TopOf(sh.g.planes, x, z) or -1e9) end
			end
			if under < 1e8 and over - under > worst then worst, at = over - under, r end
		end
		if worst > 0.05 then Gap(who, "turret cannot turn: hull in its way", string.format("hull stands %.2f m above the turret's underside %.1f m from the ring axis", worst, at)) end
		local pz, py, blocked, sectors, ways = o.pivot[3], o.pivot[2], 0, 0, {}
		local reach = pz - rz
		for a = 0, 345, 15 do
			sectors = sectors + 1
			local hit = false
			for along = 0.4, o.gun.long, 0.2 do
				local x = (reach + along * cos(rad(req.depression))) * sin(rad(a))
				local z = rz + (reach + along * cos(rad(req.depression))) * cos(rad(a))
				local y = py - along * sin(rad(req.depression)) - o.gun.tube
				for _, sh in ipairs(o.shells) do
					local top = T.TopOf(sh.g.planes, x, z)
					if top and top > y + 0.01 then hit = true end
				end
			end
			-- over its own rear deck a real tank cannot dip either, so only the front and sides count
			if hit and (a <= 120 or a >= 240) then blocked = blocked + 1 ways[#ways + 1] = a end
		end
		if blocked > 0 then Gap(who, "gun hits its own hull at full depression", string.format("%d of %d directions at %g deg (bearings %s)", blocked, sectors, req.depression, table.concat(ways, " "))) end
	end

	-- Nothing floats: every fitting touches another part
	local parts = {}
	for i, part in ipairs(o.parts) do
		local lo2, hi2 = Extent(part.body)
		parts[i] = { name = part.name, lo = lo2, hi = hi2 }
	end
	for i, a in ipairs(parts) do
		if a.name ~= "hull" then
			local touching = false
			for j, b in ipairs(parts) do
				if i ~= j then
					local apart = 0
					for k = 1, 3 do apart = max(apart, a.lo[k] - b.hi[k], b.lo[k] - a.hi[k]) end
					if apart <= 0.05 then touching = true break end
				end
			end
			if not touching then Gap(who, "floating part", a.name) end
		end
	end

	if streetsPath then
		local IN = 39.3701
		local json = assert(io.open(streetsPath)):read("*a")
		local streets = { Map = json:match('"Map"%s*:%s*"([^"]+)"'), Widths = {}, Turns = {} }
		for v in (json:match('"Widths"%s*:%s*%[(.-)%]') or ""):gmatch("[%d%.]+") do streets.Widths[#streets.Widths + 1] = tonumber(v) end
		for block in json:gmatch("{([^{}]-\"turn\"[^{}]-)}") do
			streets.Turns[#streets.Turns + 1] = { a = tonumber(block:match('"a"%s*:%s*([%d%.]+)')), b = tonumber(block:match('"b"%s*:%s*([%d%.]+)')), turn = tonumber(block:match('"turn"%s*:%s*([%d%.]+)')) }
		end
		assert(#streets.Widths > 0 and #streets.Turns > 0, "streets file has no widths or turns")
		local design = { hull = { running = { trackX = (req.width - o.run.w) / 2 * IN, gear = { trackWidth = o.run.w * IN }, shape = { z0 = lo[3] * IN, z1 = hi[3] * IN } } } }
		for _, f in ipairs(Vehicle.Streets(design, streets)) do if f.severity > 0 then Gap(who, "does not fit the map", f.detail) end end
	end
	return height
end

local function Copy(req, change)
	local out = {}
	for k, v in pairs(req) do out[k] = v end
	for k, v in pairs(change) do out[k] = v end
	return out
end

local function Build(req, who)
	local ok, o = pcall(T.Design, req)
	if not ok then Gap(who, "crashes", tostring(o):gsub("\n.*", "")) return nil end
	return o
end

local began, built, byName = os.clock(), 0, {}
for _, req in ipairs(BRIEFS) do
	local o = Build(req, req.name)
	if o then
		built = built + 1
		byName[req.name] = { req = req, o = o }
		Judge(req, o, req.name, REAL[req.name])
		io.stderr:write("judged " .. req.name .. "\n")
	end
end

-- Asking for more must never give less, and the same brief must give the same vehicle.
if not quick then
	local base = byName["T-72"]
	if base then
		local again = Build(base.req, "T-72 again")
		if again and abs(again.mass - base.o.mass) > 1e-6 then Gap("T-72", "same brief, different vehicle", string.format("%.3f t then %.3f t", base.o.mass, again.mass)) end
		for _, step in ipairs({
			{ "thicker front", { front = base.req.front * 1.4 }, "mass" }, { "thicker sides", { side = base.req.side * 2 }, "mass" },
			{ "bigger gun", { gun = 0.152 }, "mass" }, { "faster", { speed = 80 }, "power" },
		}) do
			local o = Build(Copy(base.req, step[2]), "T-72 " .. step[1])
			if o then
				built = built + 1
				if o[step[3]] < base.o[step[3]] * 0.995 then Gap("T-72", "asking for more gives less", string.format("%s: %s %.0f -> %.0f", step[1], step[3], base.o[step[3]], o[step[3]])) end
				Judge(Copy(base.req, step[2]), o, "T-72 " .. step[1])
			end
			io.stderr:write("judged T-72 " .. step[1] .. "\n")
		end
	end
	-- Hostile briefs: the generator must still answer with something buildable
	local seed = BRIEFS[1]
	for _, c in ipairs({
		{ "narrow", { width = 2.4 } }, { "152 mm in 3 m", { gun = 0.152, width = 3.0 } }, { "crew of 2", { crew = 2 } },
		{ "soft ground", { soil = 40 } }, { "no armour tank", { front = 0, side = 0, top = 0, rod = 0 } },
	}) do
		local o = Build(Copy(seed, c[2]), "Abrams " .. c[1])
		if o then built = built + 1 Judge(Copy(seed, c[2]), o, "Abrams " .. c[1]) end
		io.stderr:write("judged Abrams " .. c[1] .. "\n")
	end
end

table.sort(order, function(a, b) return #found[a] > #found[b] end)
print(string.format("# Stress test of dev/tools/tank\n\n%d vehicles built, %d kinds of gap, %.0f s.\n", built, #order, os.clock() - began))
for _, id in ipairs(order) do
	print(string.format("## %s (%d)", id, #found[id]))
	for i, line in ipairs(found[id]) do
		if i > 6 then print("- ... and " .. (#found[id] - 6) .. " more") break end
		print("- " .. line)
	end
	print()
end
