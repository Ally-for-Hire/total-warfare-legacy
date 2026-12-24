-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Total Warfare vehicle generator: the engineers' method (dev/tools/tank/METHOD.md). A country's situation or plain
-- requirements in; a vehicle out, built inside out at real size (sv_vehgen_pack.lua) and resized until its weight
-- settles, checked against hard limits, chosen among layouts by what the buyer values. Plain Lua, no dependencies;
-- offline through dev/tools/tank/tank.lua, in game as TW.VehGen (nothing includes it yet).
--   TW.VehGen.Job(req, rng) -> step(seconds, clock): resume it each frame within a budget until it returns true.
local Geom = TW and TW.VehGeom or dofile("dev/tools/tank/sv_vehgen_geom.lua")
local Pass = TW and TW.VehPass or dofile("dev/tools/tank/sv_vehgen_pack.lua")
local Body, Box, Bar = Geom.Body, Geom.Box, Geom.Bar
local running, yield = coroutine.running, coroutine.yield
local function Pause() if running() then yield() end end
local abs, atan, ceil, cos, deg, floor, max, min, rad, sin = math.abs, math.atan, math.ceil, math.cos, math.deg, math.floor, math.max, math.min, math.rad, math.sin

-- The design spiral: weigh, resize everything from the new weight, and again until the weight stops changing
local function Spiral(req, ch)
	local mass = req.guess or 30
	for _ = 1, 16 do
		Pause()
		local v, why = Pass(req, ch, mass)
		if not v then return nil, why end
		if abs(v.mass - mass) < 0.003 * mass then return v end
		if v.mass > 150 then return nil, "its weight never settles" end
		mass = v.mass
	end
	return nil, "its weight never settles"
end

-- Hard limits: a design that breaks one is thrown away, never patched
local function Judge(req, v)
	local top, wide = 0, 0
	for _, part in ipairs(v.parts) do for _, f in ipairs(part.body) do for _, p in ipairs(f.loop) do top, wide = max(top, p[2]), max(wide, abs(p[1])) end end end
	v.height = top
	if v.broken then return nil, v.broken end
	if wide > req.width / 2 + 0.01 then return nil, "wider than allowed" end
	-- the running gear sits under the weight: the contact (or the wheelbase) centred on it as far as the hull allows
	local span = v.tracks and v.run.contact or v.long - 2 * (0.4 + v.run.d / 2)
	local slack = v.tracks and 0.8 * v.run.d or 0.2
	v.mid = max(-v.long + span / 2 + slack, min(-span / 2 - slack, v.cg[2]))
	if abs(v.cg[2] - v.mid) / span > 0.08 then return nil, "nose or tail heavy" end
	local gauge = v.tracks and v.gauge or req.width - v.run.tw
	if deg(atan(gauge / 2 / v.cg[1])) < 40 then return nil, "tips over on a side slope" end
	return true
end

-- What this buyer values: weight, a low outline, crews that live, money, men
local function Score(req, v)
	local w, ch = req.worth, v.ch
	local life = (ch.ammo == "bustle" or ch.ammo == "rear") and 1 or ch.ammo == "hull" and 0.4 or ch.ammo == "auto" and 0.2 or 0.6
	if ch.engine ~= "rear" then life = life + 0.4 + (req.exit or 0) end
	local price = (ch.ammo == "auto" and 0.5 or 0) + (ch.motor == "turbine" and 1.2 or 0) + (v.tracks and 0.5 or 0)
	return -w.mass * v.mass - w.size * v.height + w.life * life - price * (1.2 - req.money) * 6 - v.crew * (1 - req.people) * 6
end

-- 0. A country's situation, which every requirement follows from: nothing here names a vehicle.
--   enemy:  pen (m of steel their best anti-tank gun pierces where they fight), rod (0..1 of it long rods), light (what
--           their machine guns and cannon pierce), armour (their tanks' front), artillery (0..1)
--   ground: soil (kPa), close (0..1 of fighting in towns and broken hills), hills (0..1), roads (0..1)
--   nation: wealth, industry (0..1), crews (0..1: how hard a lost crew is to replace), people (0..1: what a soldier costs),
--           many (0..1: how many it needs), width (m it may be, rail or roads), reach (km between refuels)
--   job:    "fight", "carry" (squad soldiers) or "goods" (tonnes)
local CALIBRES = { 0.0127, 0.03, 0.105, 0.12, 0.125, 0.14 }
-- A measured enemy vehicle, as the game's threat brief gives it ({front_mm, side_mm, top_mm, mass_t, gun_mm, pen_mm,
-- speed}), is an enemy like any other: its gun is what we must stop, its armour what our gun must pierce
local function Measured(v)
	local num = function(x, lo, hi) x = tonumber(x) or 0 return max(lo, min(hi, x)) end
	local gun, pen = num(v.gun_mm, 0, 200), num(v.pen_mm, 0, 2000) / 1000
	return { pen = pen, rod = gun >= 90 and 1 or 0, light = gun < 50 and pen or 0.03, armour = num(v.front_mm, 0, 2000) / 1000,
		artillery = 0.3, speed = num(v.speed, 0, 150) }
end

local function Needs(s)
	local e, g, n, job = s.enemy, s.ground, s.nation, s.job
	if e.front_mm or e.pen_mm then e = Measured(e) end
	local r = { name = s.name, fights = s.fights, seed = s.seed, spread = s.spread }
	-- armour: stop what the enemy fires where it is met, as far as the nation can pay for it; under 5 mm is not worth fitting
	local afford = min(1, n.wealth * 3)
	r.front = (job == "fight" and e.pen or job == "carry" and e.light * (1 + 3 * g.close) or e.light * g.close) * afford
	r.side = max(e.light, g.close * e.pen * 0.25) * afford * (job == "fight" and 1 or 0.5)
	if r.front < 0.005 then r.front, r.side = 0, 0 end
	r.top, r.rod = r.front > 0 and max(0.006, 0.03 * e.artillery * afford) or 0, e.rod
	-- the gun: a fighter pierces the enemy's tanks (a round pierces about four calibres, six with good industry);
	-- the others keep off soldiers and light vehicles
	local want = job == "fight" and e.armour / (4 + 2 * n.industry) or (job == "carry" and e.light > 0.02 and n.wealth > 0.5) and 0.03
		or (job == "carry" or g.close > 0.3) and 0.0127 or nil
	if want then for _, c in ipairs(CALIBRES) do if c >= want * 0.97 then r.gun = c break end end r.gun = r.gun or CALIBRES[#CALIBRES] end
	r.arc = r.gun and (job == "fight" and 30 + 120 * g.close or 360) or 0
	r.depression = floor(4 + 8 * g.hills)
	r.rounds = r.gun and (r.gun > 0.05 and 40 or r.gun > 0.02 and 900 or 600) or nil
	r.crew = job == "fight" and 3 or 2
	if job == "carry" then r.troops = s.squad elseif job == "goods" then r.cargo, r.load = s.tonnes * 2.4, s.tonnes end
	r.speed = floor(45 + 25 * (1 - g.close) + 35 * g.roads)
	-- to catch, or get away from, an enemy we have measured
	if e.speed then r.speed = max(r.speed, floor(e.speed * 1.1)) end
	r.range, r.soil, r.width = n.reach, g.soil, n.width
	r.money, r.people, r.gain = n.wealth, n.people, 1 + 0.9 * n.industry
	r.industry = n.industry
	-- mines under the belly wherever the enemy fights in close country
	r.mine = r.front > 0 and 0.01 + 0.02 * g.close or nil
	r.guess = 6 + r.front * 80 + (r.gun or 0) * 100
	-- what the buyer pays for: weight when many must move by rail and road, a low outline when the enemy sees far,
	-- the crew when crews are scarce, and a way out away from the enemy for them
	r.worth = { mass = 0.2 + 0.6 * n.many + 0.4 * (1 - g.roads), size = 1 + 10 * (1 - g.close) * (r.front > 0 and 1 or 0.1) * (0.4 + 0.6 * n.many), life = 1 + 19 * n.crews }
	r.exit = 3 * n.crews
	return r
end

-- Fittings, from what the design already fixed: road wheels under the contact, sprocket and idler at the hull's ends
-- and the belt round them; tyres on their axles; the gun from its trunnions; hatches over heads; the engine's grilles
local function Dress(req, v)
	local function Add(name, paint, planes) local b = Body(planes) if b then v.parts[#v.parts + 1] = { name = name, paint = paint, body = b } end end
	local wValue, run, band = req.width, v.run, v.band
	local x0, x1 = wValue / 2 - band.w, wValue / 2
	if v.tracks then
		local r = run.d / 2
		local z0, z1 = v.mid - run.contact / 2 + r, v.mid + run.contact / 2 - r
		local n = max(4, floor((z1 - z0) / (run.d * 1.15)) + 1)
		local hi = run.d + 0.12
		for _, s in ipairs({ -1, 1 }) do
			local circles = {}
			for i = 0, n - 1 do
				local z = z0 + (z1 - z0) * i / (n - 1)
				Add("road wheel", "dark", Bar({ s * (x0 + 0.03), r + 0.08, z }, { s * (x1 - 0.03), r + 0.08, z }, r, 14))
				circles[#circles + 1] = { z, r + 0.08, r }
			end
			local zf, zb = -0.2 - r * 0.6, -v.long + 0.2 + r * 0.6
			circles[#circles + 1] = { zf, hi, r * 0.7 }
			circles[#circles + 1] = { zb, hi, r * 0.65 }
			for _, c in ipairs({ { zf, r * 0.7 }, { zb, r * 0.65 } }) do Add("sprocket", "dark", Bar({ s * (x0 + 0.05), hi, c[1] }, { s * (x1 - 0.05), hi, c[1] }, c[2], 14)) end
			local belt = { { n = { s, 0, 0 }, h = x1 }, { n = { -s, 0, 0 }, h = -x0 } }
			for a = 0, 345, 15 do
				local nn, h = { 0, sin(rad(a)), cos(rad(a)) }, -1e9
				for _, c in ipairs(circles) do h = max(h, nn[3] * c[1] + nn[2] * c[2] + c[3] + 0.06) end
				belt[#belt + 1] = { n = nn, h = h }
			end
			Add("track", "rubber", belt)
		end
	else
		local base = v.long - 2 * (0.4 + run.d / 2)
		for i = 0, run.axles - 1 do
			local z = v.mid + base / 2 - base * i / (run.axles - 1)
			Add("axle", "dark", Bar({ -x1 + 0.1, run.d / 2, z }, { x1 - 0.1, run.d / 2, z }, 0.07, 8))
			for _, s in ipairs({ -1, 1 }) do Add("tyre", "rubber", Bar({ s * (x1 - run.tw), run.d / 2, z }, { s * x1, run.d / 2, z }, run.d / 2, 16)) end
		end
	end
	local gun = v.gun
	if gun and v.pivot then
		local p = v.pivot
		Add("mantlet", "hull", Box(-gun.breech * 0.6, gun.breech * 0.6, p[2] - gun.tube * 2.5, p[2] + gun.tube * 2.5, p[3], p[3] + max(0.15, req.front * 0.5)))
		Add("barrel", "hull", Bar({ 0, p[2], p[3] }, { 0, p[2], p[3] + gun.long }, gun.tube, 10))
	elseif gun then
		local y, z = v.roofOut, v.eye[3] - 0.9
		Add("ring mount", "dark", Bar({ 0, y, z }, { 0, y + 0.06, z }, 0.45, 16))
		Add("post", "dark", Bar({ 0, y, z }, { 0, y + 0.45, z }, 0.04, 8))
		Add("barrel", "dark", Bar({ 0, y + 0.48, z }, { 0, y + 0.48, z + gun.long }, gun.tube, 8))
	end
	local function Hatch(x, z, y) Add("hatch", "dark", Bar({ x, y - 0.02, z }, { x, y + 0.06, z }, 0.28, 12)) end
	Hatch(0, v.eye[3], v.roofOut)
	if v.turret and v.turretPlanes then
		local top = -1e9
		for _, p in ipairs(v.turretPlanes) do if p.n[2] > 0.9 then top = p.h end end
		for i = 1, v.upCrew do Hatch((i == 1 and -1 or 1) * v.ring * 0.25, v.zT - v.ring * 0.2 * (i - 1), top) end
	end
	for _, zz in ipairs(v.zones) do
		if zz.name == "engine" then
			for i = 1, 4 do
				local zc = zz.z1 - zz.len * i / 5
				Add("grille", "dark", Box(-v.outer * 0.6, v.outer * 0.6, v.roofOut, v.roofOut + 0.03, zc - 0.05, zc + 0.05))
			end
		end
	end
end

-- Every way of arranging it that the requirements allow; among the sound ones, any close to the best
local Design
function Design(req, rng)
	local big = req.gun and req.gun >= 0.075
	local ammos = not req.gun and { "none" } or big and { "bustle", "hull", "auto", "rear" } or { "belt" }
	local motors = req.money >= 0.8 and { "diesel", "turbine" } or { "diesel" }
	local found, why = {}, {}
	for _, drive in ipairs({ "tracks", "wheels" }) do for _, engine in ipairs({ "rear", "front", "beside", "under" }) do
		for _, lie in ipairs({ 0, 1 }) do for _, ammo in ipairs(ammos) do for _, motor in ipairs(motors) do
			local ch = { drive = drive, engine = engine, lie = lie, ammo = ammo, motor = motor }
			local v, no = Spiral(req, ch)
			local ok
			if v then ok, no = Judge(req, v) end
			if v and ok then v.score, v.req = Score(req, v), req found[#found + 1] = v else why[no or "?"] = (why[no or "?"] or 0) + 1 end
		end end end
	end end
	if #found == 0 then
		-- nothing meets every requirement: trade, as engineers and buyers do, protection first (10% a round), then speed
		local given = (req.traded or 0) + 1
		if given > 8 then return nil, why end
		local t = {}
		for k, x in pairs(req) do t[k] = x end
		t.traded = given
		if given <= 5 then t.front, t.side, t.top = req.front * 0.9, req.side * 0.9, (req.top or 0) * 0.9 else t.speed = req.speed * 0.9 end
		return Design(t, rng)
	end
	table.sort(found, function(a, b) return a.score > b.score end)
	local near = {}
	for _, v in ipairs(found) do if v.score >= found[1].score - (req.spread or 4) then near[#near + 1] = v end end
	local v = rng and near[rng(#near)] or found[1]
	Dress(req, v)
	return v, why
end

-- A design run in steps: step(budget, clock) resumes it until it finishes or the budget runs out; the longest recent
-- slice fades, so one slow slice does not shrink every later step. Returns done, then the vehicle or nil and reasons.
local function Job(req, rng)
	if req.enemy then req = Needs(req) end
	local co = coroutine.create(function() return Design(req, rng) end)
	local slowest = 0
	return function(budget, clock)
		local t0 = clock()
		repeat
			local t1 = clock()
			local ok, o, w = coroutine.resume(co)
			if not ok then error(o, 0) end
			slowest = max(slowest * 0.9, clock() - t1)
			if coroutine.status(co) == "dead" then return true, o, w end
		until clock() - t0 + slowest >= budget
		return false
	end
end

local VehGen = { Design = Design, Needs = Needs, Measured = Measured, Job = Job, Body = Geom.Body, Area = Geom.Area, TopOf = Geom.TopOf, Dot = Geom.Dot }
if TW then TW.VehGen = VehGen end
return VehGen
