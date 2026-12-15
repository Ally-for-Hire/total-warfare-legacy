-- The quantities that feed each other, solved together: weight needs power, power needs an engine, the engine and its
-- fuel need length, length is armour, armour is weight, and weight needs track under it inside whatever width is allowed.
local Size = {}
local Gear = dofile("dev/tools/vehsolve/gear.lua")

local abs, ceil, cos, floor, max, min, rad, sin, tan = math.abs, math.ceil, math.cos, math.floor, math.max, math.min, math.rad, math.sin, math.tan

-- perM: horsepower in each metre of engine room; thirst: fuel against a plain diesel; cost: 0..1; weighs: t per 1000 hp
Size.ENGINES = {
	{ id = "transverse diesel", cost = 0.15, perM = 520, thirst = 1.0, weighs = 2.6, most = 1100 },
	{ id = "V12 diesel", cost = 0.55, perM = 700, thirst = 0.92, weighs = 2.9, most = 1700 },
	{ id = "gas turbine", cost = 0.9, perM = 1000, thirst = 1.65, weighs = 1.3, most = 2000 },
}

-- the front plate: leaning it back stops more per tonne but costs length, side area and the room under it
local function Glacis(brief, h, wide, front, skin)
	-- a bow that must ride up banks, enter water or let a front-seated driver see past it cannot be a wall
	local least = (brief.roads or brief.swims or (brief.carries or 0) > 0) and 45 or 0
	local best, angle
	for _, a in ipairs({ 0, 30, 45, 55, 65, 72, 77 }) do
		local c, s = cos(rad(a)), sin(rad(a))
		local t = max(skin, front * c / (1 + 0.45 * s))
		local long = h * tan(rad(a))
		local cost = (t * wide * (h / c) + h * long * skin) * 7.8 * brief.worth.mass + long * 0.05 * brief.worth.size
		if a >= least and (not best or cost < best) then best, angle = cost, a end
	end
	return angle
end

local function Engine(brief, hp)
	local best, score
	for _, e in ipairs(Size.ENGINES) do
		if hp <= e.most then
			local bay = 0.7 + hp / e.perM * 0.9
			local fuel = hp * brief.range * 0.0016 * e.thirst
			-- a turbine swallows a great deal of air, which is the last thing to want under water
			local s = bay * (1 + brief.worth.size * 0.4) + (brief.rivers and e.id == "gas turbine" and 3 or 0)
				-- and it burns whatever fuel can be found far from home
				- (brief.anyfuel and e.id == "gas turbine" and 2.5 or 0) + fuel / 1000 * (1 + brief.range / 600) + hp / 1000 * e.weighs * brief.worth.mass * 0.5
				+ e.cost * 7 * (1.2 - brief.money)
			if not score or s < score then best, score = e, s end
		end
	end
	return best or Size.ENGINES[#Size.ENGINES]
end

--- ring: half width the weapon mount needs on the roof (0 for none); load: tonnes of that mount.
function Size.Plan(brief, ring, load)
	local n = brief.carries or 0
	local plan = { troops = n, front = n > 0 or brief.people >= 0.95, ring = ring }
	local low = brief.worth.size >= 5
	plan.depth = (n > 0 and 1.45 or (low and 0.9 or (brief.people >= 0.9 and 1.05 or 0.98))) + (brief.rivers and 0.1 or 0)
	local widest = brief.rail and 3.3 or 3.75
	plan.inside = min(widest - 0.75, max(2 * ring + 0.1, n > 0 and 2.1 or 1.9))
	local bay = n > 0 and ceil(n / 2) * 0.62 + 0.2 or (plan.front and 1.0 or 0)
	local station = ring > 0 and ring or 0.55
	local mass, keep, extra = 40, 1, 0
	local engine, hp, fuel, room, long, contact
	for _ = 1, 14 do
		hp = brief.pace * mass
		engine = Engine(brief, hp)
		room = max(1.35, 0.7 + hp / engine.perM * 0.9)
		fuel = hp * brief.range * 0.0016 * engine.thirst
		-- fuel that will not fit inside rides outside if money or the loading gauge say so, else the hull grows
		local over = max(0, fuel - 900)
		plan.drums = over > 0 and (brief.money < 0.5 or brief.rail or false) and min(2, ceil(over / 250)) or 0
		local grow = max(0, over - plan.drums * 220) / 1000 * 0.5
		long = plan.front and station * 2 + bay + room or station * 2 + room + 1.9
		long = long + grow + extra
		contact = long - 0.35
		local pressure = 95 - 40 * brief.soft
		local track = mass * 9.81 / (2 * contact * pressure)
		local fits = (widest - plan.inside) / 1.7
		if track > fits and extra < 1.2 then extra = extra + 0.1 end -- no wider: so longer on the ground
		plan.track = max(0.34, min(0.72, fits, track))
		plan.skin = brief.skin * keep
		local sides = 2 * long * (plan.depth + 0.2) * plan.skin + 2 * long * plan.inside * plan.skin * 0.9
		local next = 6.4 * (sides + brief.front * keep ^ 0.3 * plan.inside * plan.depth * 0.8) + load + hp / 1000 * engine.weighs + fuel * 0.00085
			+ long * 1.5 + 3 + plan.track * 6
		if brief.bridge and next > brief.bridge then keep = max(0.45, keep * 0.92) end
		-- to float it must weigh less than the water it pushes aside: a bigger boat, or thinner sides
		if brief.swims and next > long * (plan.inside + plan.track) * (plan.depth + 0.35) * 0.9 then
			keep, extra = max(0.45, keep * 0.94), min(1.2, extra + 0.1)
		end
		mass = (mass + next) / 2
	end
	plan.mass, plan.engine, plan.hp, plan.fuel, plan.room = mass, engine, hp, fuel, room
	plan.wide = min(widest, plan.inside + 2 * plan.track * (brief.roads and 0.6 or 0.85))
	if plan.front then
		plan.back, plan.roofFront = -station - bay - 0.1, long - station - bay - 0.1
		plan.bay = { plan.back + 0.1, -station }
		plan.pack = { station + 0.1, plan.roofFront - 0.05 }
	else
		plan.roofFront = station + 1.9
		plan.back = plan.roofFront - long
		plan.pack = { plan.back + 0.1, -station - 0.05 }
	end
	-- an engine taller than the hull is deep raises the deck over it, and everything that overhangs it must clear that
	local tall = engine.id == "gas turbine" and 1.38 or engine.id == "V12 diesel" and 1.32 or 1.12
	plan.rise = plan.front and 0 or min(0.34, max(0, tall - plan.depth))
	if plan.rise > 0.06 then plan.split = -station - 0.02 else plan.rise = 0 end
	-- cheap: big wheels carry the track's own top run; dearer: more, smaller ones with rollers above for speed
	if brief.money < 0.5 then
		plan.wheels = mass > 48 and 6 or 5
		plan.d = min(0.76, (contact / plan.wheels) - 0.04)
	else
		plan.wheels, plan.d = Gear.Wheels(mass, contact)
	end
	plan.d = max(0.46, plan.d)
	plan.rollers = plan.d < 0.7 and ceil(plan.wheels / 2) or 0
	local sill = brief.roads and -plan.depth + 0.55 or min(-0.44, -plan.depth - 0.45 + plan.d + 0.2)
	plan.sill = sill
	-- ahead of the turret the deck falls away, so the driver sees the ground and the gun can dip
	plan.fall = plan.front and 0.07 or 0.13
	plan.crest = station + 0.12
	plan.angle = Glacis(brief, -sill, plan.wide, brief.front * keep ^ 0.3, plan.skin)
	plan.facts = { engine = engine.id, power = floor(hp / 50 + 0.5) * 50, fuel = floor(fuel / 100 + 0.5) * 100, ["fuel drums"] = plan.drums,
		wheels = plan.wheels, ["wheel size"] = plan.d, ["return rollers"] = plan.rollers, ["glacis angle"] = plan.angle,
		["deck rise"] = plan.rise, ["side lean"] = brief.lean, ["side armour mm"] = floor(plan.skin * 1000 + 0.5), ["track on ground"] = contact }
	if brief.roads then plan.facts.wheels, plan.facts["return rollers"] = nil, nil end
	return plan
end

return Size
