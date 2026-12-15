-- Score: how well a blueprint solves each problem its specification states, 0 (not at all) to 1 (fully), measured from
-- the geometry and masses and never from the build code. Optimise searches layouts and shapes for one fixed
-- specification and keeps the best. Pure Lua, no engine calls. Frame as sv_form.lua, inches.
TW = TW or {}
local Concept = TW.Concept or {}
TW.Concept = Concept

local abs, atan, deg, exp, huge, log, max, min, sqrt = math.abs, math.atan, math.deg, math.exp, math.huge, math.log, math.max, math.min, math.sqrt

local M_PER_IN = 0.0254
local DEPRESSION_WANTED = 9 -- degrees a gun should dip over its own bow to fire from behind a crest
local AMMO_CLEAR = 30 -- inches between rounds and a person that counts as fully separated

local CHOICES = { name = true, drive = true, mount = true, loader = true, engineAt = true, floor = true } -- redrawn each try

local function Clamp01(v) return v < 0 and 0 or v > 1 and 1 or v end

local function Gap(a, b)
	local d = 0
	for _, axis in ipairs({ "x", "y", "z" }) do
		local g = max(0, a.min[axis] - b.max[axis], b.min[axis] - a.max[axis])
		d = d + g * g
	end
	return sqrt(d)
end

-- The widest thing on the vehicle, in inches: hull, turret and gear, fittings apart.
local function Width(concept)
	local lo, hi = huge, -huge
	for _, body in ipairs(concept.bodies) do
		if not body.detail then
			for _, face in ipairs(body.faces) do
				for _, p in ipairs(face.corners) do lo, hi = min(lo, p.x), max(hi, p.x) end
			end
		end
	end
	return hi - lo
end

-- The top of the vehicle above the ground, in inches, fittings apart.
local function Height(concept)
	local top = -huge
	for _, body in ipairs(concept.bodies) do
		if not body.detail then
			for _, face in ipairs(body.faces) do
				for _, p in ipairs(face.corners) do top = max(top, p.y) end
			end
		end
	end
	return top - concept.support.ground
end

-- Whether the engine stands between a frontal hit and the hull crew, and whether the whole crew rides in the hull.
local function Shielded(concept)
	local engine, crew, low = -huge, -huge, true
	for _, record in ipairs(concept.placed) do
		if record.item.engine then engine = max(engine, record.box.max.z) end
		if record.item.role then
			if record.turret then low = false else crew = max(crew, record.box.max.z) end
		end
	end
	return engine > crew, low
end

--- Why it looks as it does, in plain words: one line for each choice the design made.
function Concept.Why(concept)
	local m, out = concept.mission, {}
	local function Add(text) out[#out + 1] = text end
	local ground = concept.support.kind == "tracks" or concept.support.kind == "wheels"
	if not ground then return out end
	if concept.gun then
		Add(m.mount == "casemate" and "No turret: the gun sits low in the hull and the whole vehicle turns to aim"
			or m.mount == "unmanned" and "Empty turret: it holds only the gun, the crew sits down in the hull"
			or m.mount == "remote" and "Remote weapon: the gunner aims from under armour"
			or "Crewed turret: fires all round, and the commander looks out from the highest point")
	end
	local ahead = Shielded(concept)
	if m.passengers and ahead then Add("Engine forward: the troops need a door at the back")
	elseif ahead then Add("Engine in front: a hit has to get through it before it reaches the crew")
	elseif m.medium == "land" and m.name ~= "truck" then
		local engine, low, high = nil, math.huge, -math.huge
		for _, record in ipairs(concept.placed) do
			if not record.turret then
				low, high = min(low, record.box.min.z), max(high, record.box.max.z)
				if record.item.name == "engine1" then engine = (record.box.min.z + record.box.max.z) / 2 end
			end
		end
		if engine and (engine - low) / (high - low) < 0.4 then Add("Engine at the back: the front stays low and the gun can dip further")
		elseif engine then Add("Engine amidships: it fits beside the crew and keeps the weight centred") end
	end
	Add(concept.support.kind == "tracks" and "Tracks: the weight is spread so it does not sink" or "Wheels: fast and cheap to run on roads")
	if m.floor == "v" then Add("V floor: a mine blast slides off the sides instead of lifting the floor") end
	if m.protect.front >= 40 then Add(string.format("Armour %.0f mm ahead, %.0f mm aside: thickest where it is shot at most", m.protect.front, m.protect.side)) end
	return out
end

-- Degrees the gun can dip ahead before the barrel meets the roof under it.
local function Depression(concept)
	local gun, hull
	for _, record in ipairs(concept.placed) do
		if record.turret and record.item.name == "gun" then gun = record end
	end
	for _, shell in ipairs(concept.shells) do
		if shell.name == "hull" then hull = shell.outer end
	end
	if not (gun and hull and hull.stations) then return nil end
	local y, z = (gun.box.min.y + gun.box.max.y) / 2, (gun.box.min.z + gun.box.max.z) / 2
	local least = 30
	local last = hull.stations[#hull.stations].z
	for at = z + 24, min(last, z + concept.gun.barrel), 6 do
		least = min(least, deg(atan((y - TW.Views.At(hull, at) - concept.gun.bore / 2) / (at - z))))
	end
	return least
end

--- The scorecard: a list of { problem, asked, got, score, weight } and the overall score, a weighted geometric mean, so
--- one problem left unsolved cannot be bought back by the others.
function Concept.Score(concept, asked)
	local m, s, out = concept.mission, concept.support, {}
	asked = asked or concept.asked or m
	local ground = s.kind == "tracks" or s.kind == "wheels"
	local function Add(problem, wanted, got, score, weight)
		out[#out + 1] = { problem = problem, asked = wanted, got = got, score = Clamp01(score), weight = weight or 1 }
	end
	local p, have = asked.protect, m.protect
	local gun = m.gun
	if gun and gun.round and gun.round.pen then
		Add("Get through the target", string.format("%.0f mm", gun.threat), string.format("%.0f mm %s, %.0f mm", gun.caliber, gun.round.ammo, gun.round.pen),
			gun.round.pen / gun.threat, 3)
	end
	if p.front >= 12 then
		Add("Stop hits from ahead", string.format("%.0f mm", p.front), string.format("%.0f mm", have.front), have.front / p.front, 3)
		Add("Protect the sides and belly", string.format("%.0f / %.0f mm", p.side, p.belly), string.format("%.0f / %.0f mm", have.side, have.belly),
			(have.side / p.side + have.belly / max(1, p.belly)) / 2, 1.5)
	end
	Add(m.medium == "air" and "Climb and accelerate" or "Move fast", string.format("%.0f hp/t", asked.power),
		string.format("%.0f hp/t", concept.hpPerTonne), concept.hpPerTonne / asked.power, 2)
	if ground then
		-- the reasons a layout is chosen, each counting as much as this mission says (none given, none counted)
		local function Reason(weight, problem, wanted, got, score)
			if (weight or 0) > 0 then Add(problem, wanted, got, score, weight) end
		end
		Reason(asked.mud or s.kind == "tracks" and 1, "Cross soft ground", string.format("%.2f kg/cm2", asked.pressure),
			string.format("%.2f kg/cm2", s.pressure), asked.pressure / s.pressure)
		Reason(asked.march, "Cover long road marches", "wheels", s.kind, s.kind == "wheels" and 1 or 0.45)
		if concept.gun then
			Reason(asked.allround, "Fire in any direction", "all round", m.mount == "casemate" and "ahead only" or "all round", m.mount == "casemate" and 0.3 or 1)
			-- what a crew can see from its own eyes is the reason crewed turrets are still built
			Reason(asked.see, "Spot the enemy first", "eyes up high", m.mount == "turret" and "commander in the turret" or "cameras only",
				m.mount == "turret" and 1 or 0.5)
		end
		local high = Height(concept) * M_PER_IN
		Reason(asked.ambush, "Hide behind low cover", "2.0 m tall", string.format("%.1f m", high), (2 / high) ^ 2)
		local ahead, low = Shielded(concept)
		Reason(asked.shield, "Keep the crew alive when hit", "engine ahead, nobody up top",
			(ahead and "engine ahead" or "engine behind") .. (low and ", crew low" or ", crew in turret"), 0.4 + (ahead and 0.35 or 0) + (low and 0.25 or 0))
		Reason(asked.mines, "Survive mines", "V floor", m.floor == "v" and "V floor" or "flat floor", m.floor == "v" and 1 or 0.5)
		if asked.trench then
			local can = concept.measure.length * M_PER_IN / 2.6
			Add("Cross trenches", string.format("%.1f m", asked.trench), string.format("%.1f m", can), can / asked.trench)
		end
		local tip = deg(atan(s.span / 2 / (concept.cg.y - s.ground)))
		Add("Stay upright on slopes", "45 deg", string.format("%.0f deg", tip), tip / 45)
		local off = abs(concept.cg.z - s.z) / s.contact
		Add("Weight balanced on its gear", "centred", string.format("%.0f%% off", off * 100), 1 - off / 0.25)
		local width = max(s.span, Width(concept))
		if asked.width then
			Add("Fit down a road", string.format("%.1f m", (asked.width + 8) * M_PER_IN), string.format("%.1f m", width * M_PER_IN), 1 - (width / (asked.width + 8) - 1) * 4, 1.5)
		end
	end
	if asked.limit then
		Add("Stay under the weight limit", string.format("%.0f t", asked.limit), string.format("%.1f t", concept.mass / 1000),
			1 - max(0, concept.mass / 1000 / asked.limit - 1) * 5)
	end
	local depression = Depression(concept)
	if depression then
		Add("Fire from behind a crest", DEPRESSION_WANTED .. " deg down", string.format("%.0f deg", depression), depression / DEPRESSION_WANTED, 1.5)
	end
	local ammo, crew, closest = {}, {}, huge
	for _, record in ipairs(concept.placed) do
		if record.item.name == "magazine" or record.item.name == "ready" then ammo[#ammo + 1] = record end
		if record.item.role or record.item.name == "troops" then crew[#crew + 1] = record end
	end
	for _, a in ipairs(ammo) do
		for _, c in ipairs(crew) do
			if (a.turret and true) == (c.turret and true) then closest = min(closest, Gap(a.box, c.box)) end
		end
	end
	if closest < huge then
		Add("Keep rounds away from people", string.format("%.1f m", AMMO_CLEAR * M_PER_IN), string.format("%.1f m", closest * M_PER_IN), closest / AMMO_CLEAR)
	end
	-- the smaller the target and the less armour spent on air, the better the shape does its job
	local packed, shell = 0, 0
	for _, record in ipairs(concept.placed) do
		local b = record.box
		packed = packed + (b.max.x - b.min.x) * (b.max.y - b.min.y) * (b.max.z - b.min.z)
	end
	for _, body in ipairs(concept.shells) do shell = shell + TW.Plates.Volume(body.inner) end
	local full = packed / max(1, shell)
	Add(m.medium == "air" and "Slip through the air" or "Small, tight target", "no wasted room", string.format("%.0f%% filled", full * 100), full / 0.45, 1.5)
	if s.kind == "wings" then
		local off = abs(s.quarter - concept.cg.z) / s.mac
		Add("Fly stable", "weight at the quarter chord", string.format("%.0f%% off", off * 100), 1 - off / 0.2, 2)
	elseif s.kind == "water" then
		Add("Stay afloat in a swell", "40% freeboard", string.format("%.0f%%", s.freeboard / concept.measure.height * 100), s.freeboard / concept.measure.height / 0.4, 2)
	end
	local sum, weights = 0, 0
	for _, row in ipairs(out) do sum, weights = sum + row.weight * log(max(0.02, row.score)), weights + row.weight end
	return out, exp(sum / weights)
end

--- The best of `tries` blueprints for one specification. spec = a settled mission (TW.Mission.Draw) or nil to draw it
--- from `seed`; want replaces fields of it, usually how much each reason counts. Returns the winner (with .score and .scorecard), the overall score of every try, and the spec.
function Concept.Optimise(name, seed, tries, spec, opts, want)
	spec = spec or TW.Mission.Draw(name, TW.Style.Rng(seed * 31))
	if not spec then return nil end
	for k, v in pairs(want or {}) do spec[k] = v end
	local best, history = nil, {}
	for i = 1, tries do
		local over = {}
		for k, v in pairs(spec) do
			if not CHOICES[k] then over[k] = v end
		end
		-- the specification is fixed; the layout, the shape and the free choices are what is searched
		local protect, gun = {}, {}
		for k, v in pairs(spec.protect) do protect[k] = v end
		for k, v in pairs(spec.gun or {}) do gun[k] = v end
		over.protect, over.gun = protect, spec.gun and gun or nil
		local c = Concept.Design(name, seed * 1009 + i, over, opts)
		if c then
			local broken = 0
			for _, check in ipairs(c.checks) do
				if not check.ok then broken = broken + 1 end
			end
			c.asked = spec
			c.scorecard, c.score = Concept.Score(c, spec)
			c.score = c.score * 0.5 ^ broken
			history[#history + 1] = c.score
			if not best or c.score > best.score then best = c end
		end
	end
	return best, history, spec
end
