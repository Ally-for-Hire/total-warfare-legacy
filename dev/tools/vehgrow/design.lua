-- Tries every internal layout, grows the shells round each, and keeps the one this country would buy.
local Skin = dofile("dev/tools/vehgrow/skin.lua")
local Inside = dofile("dev/tools/vehgrow/inside.lua")

local abs, floor, max, min = math.abs, math.floor, math.max, math.min

-- what a factory can make: the cost of one more plate, how thick its own shell can be (past that the rest bolts on),
-- the most faces, and the weight of a metre of equivalent armour
local MAKES = {
	["welded steel plate"] = { plate = 0.12, cap = 0.28, faces = 24, density = 6.2 },
	["cast steel"] = { plate = 0.015, cap = 0.5, faces = 60, density = 7.2 },
	["angled composite array"] = { plate = 0.35, cap = 0.8, faces = 20, density = 4.8 },
	["flat composite modules"] = { plate = 0.5, cap = 0.4, faces = 16, density = 4.8 },
	["shallow wedge modules"] = { plate = 0.2, cap = 0.3, faces = 26, density = 5.2 },
}
local THIN = { plate = 0.03, cap = 1, faces = 18, density = 6.2 }

local function Corners(faces)
	local out = {}
	for _, f in ipairs(faces) do for _, p in ipairs(f.loop) do out[#out + 1] = p end end
	return out
end

local function Silhouette(faces)
	local wide, lo, hi = 0, 1e9, -1e9
	for _, p in ipairs(Corners(faces)) do wide, lo, hi = max(wide, abs(p[1])), min(lo, p[2]), max(hi, p[2]) end
	return 2 * wide * (hi - lo), hi
end

local function One(brief, d, make)
	local points, at = Inside.Hull(brief, d)
	local threat = Skin.Threat(brief.front, 45, brief.above or 0, brief.skin, brief.rod or 0, brief.people)
	local hull, hullMass = Skin.Grow(points, threat, make, at.belly)
	local out = { d = d, at = at, hull = hull, make = make, points = points, mass = hullMass }
	if brief.mount == "turret" then
		local tp, inner = Inside.Turret(brief, d, at, Corners(hull))
		local tt = Skin.Threat(brief.front * 1.1, brief.arc, brief.above or 0, brief.skin * 1.2, brief.rod or 0, 0)
		local turret, mass = Skin.Grow(tp, tt, make, at.roof + 0.04)
		out.turret, out.inner, out.turretPoints, out.mass = turret, inner, tp, out.mass + mass
	end
	return out
end

local function Score(brief, one)
	local d, w = one.d, brief.worth
	local area, high = Silhouette(one.turret or one.hull)
	local aware = d.up == 3 and 1 or d.up == 2 and 0.3 or 0
	local life = d.up == 0 and 1 or d.carousel and 0 or 0.7
	-- an engine ahead of the crew is one more thing a shot has to get through
	-- but it is nose heavy, and its heat boils the air in front of the sights
	local shield = d.front and brief.people * brief.people * 8 - 6 or 0
	return (w.aware or 6) * aware + (w.life or 6) * life + shield
		- (w.mass or 0.6) * one.mass - (w.size or 2) * (high * 2.2 + area * 0.4)
		- 8 * d.engine.cost * (1.2 - brief.money) + (brief.anyfuel and d.engine.id == "gas turbine" and 12 or 0)
		- d.lie * 2.5 * brief.people - (d.carousel and 6 or 0) * max(0, 0.7 - brief.money)
end

--- brief -> the winning layout with its grown shells.
return function(brief)
	local make = {}
	for k, v in pairs(MAKES[brief.builds and brief.builds[1] or ""] or THIN) do make[k] = v end
	make.plate = make.plate * (1.5 - brief.money)
	local mass, best = brief.carries and 30 or 40, nil
	-- weight sets power and track, which change the shape, which changes the weight
	for round = 1, 3 do
		local hp = mass * (brief.pace or 20)
		local limit = brief.rail and 1.66 or 1.88
		local track = max(0.3, min(0.7, mass / ((brief.swims and 12 or 15) * (brief.pace and 0.4 + brief.pace / 40 or 1)) * 0.22))
		local wheel = max(0.55, min(0.85, 0.45 + (brief.pace or 20) * 0.012))
		best = nil
		local ups = brief.mount ~= "turret" and { 1 } or brief.gun == 30 and { 0, 2 } or { 0, 2, 3 }
		local engines = round == 1 and { Inside.ENGINES[1] } or Inside.ENGINES
		for _, up in ipairs(ups) do
			-- a country without the technology or the men cannot choose these
			if not (up == 0 and brief.money < 0.8) and not (up == 3 and brief.people < 0.5) then
				for _, carousel in ipairs((up == 3 or brief.gun == 30 or brief.mount ~= "turret") and { false } or { false, true }) do
					-- soldiers leave by the back, so an engine cannot be there
					for _, front in ipairs(brief.carries and { true } or { false, true }) do
						for _, engine in ipairs(engines) do
							for _, lie in ipairs({ 0, 0.5, 1 }) do
								local ring = up == 3 and 1.12 or up == 2 and 0.98 or up == 0 and 0.85 or 0.7
								if brief.gun == 30 then ring = ring * 0.8 end
								local d = { up = up, carousel = carousel, front = front, engine = engine, lie = lie, ring = ring, hp = hp,
									track = track, wheel = wheel, half = limit }
								-- a turbine's exhaust is too hot and too big to blow out beside the driver
								if not (front and engine.id == "gas turbine") then
									local one = One(brief, d, make)
									one.score = Score(brief, one)
									if not best or one.score > best.score then best = one end
								end
							end
						end
					end
				end
			end
		end
		best.hp, best.track = hp, track
		mass = max(8, best.mass + 8 + hp * 0.006 + best.at.length * 1.2)
		best.weight = mass
	end
	return best
end
