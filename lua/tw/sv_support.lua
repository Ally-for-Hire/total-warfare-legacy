-- Support: what holds a solved body up, sized from physics and fitted round its centre of mass, so no vehicle is built
-- nose-heavy: tracks from ground pressure and the steering ratio, wheels from axle load, wings from wing loading with the
-- quarter chord at the mass, a rotor from disc loading with the mast over it, a boat's draught from what it displaces.
-- Pure Lua, no engine calls. Frame as sv_form.lua, inches and kilograms.
TW = TW or {}
local Support = TW.Support or {}
TW.Support = Support

local ceil, cos, floor, max, min, pi, sin = math.ceil, math.cos, math.floor, math.max, math.min, math.pi, math.sin

local IN_PER_M = 39.3701
local CM_PER_IN = 2.54

-- A closed drum along x (a wheel), as a body.
local function Drum(name, x0, x1, y, z, r, paint, sides)
	local planes = {}
	for i = 0, sides - 1 do
		local a = 2 * pi * i / sides
		local n = { x = 0, y = sin(a), z = cos(a) }
		planes[#planes + 1] = { n = n, d = n.y * y + n.z * z + r }
	end
	local body = TW.Plates.Convex(name, planes, { x0 = x0, x1 = x1, y0 = y - r, y1 = y + r, z0 = z - r, z1 = z + r })
	body.paint = paint
	return body
end

-- A closed slab whose side view is the convex outline of circles (the loop of a track).
local function Loop(name, x0, x1, circles, paint)
	local planes = {}
	for i = 0, 23 do
		local a = 2 * pi * i / 24
		local n = { x = 0, y = sin(a), z = cos(a) }
		local d = -math.huge
		for _, c in ipairs(circles) do d = max(d, n.y * c.y + n.z * c.z + c.r) end
		planes[#planes + 1] = { n = n, d = d }
	end
	local body = TW.Plates.Convex(name, planes, { x0 = x0, x1 = x1, y0 = -400, y1 = 400, z0 = -1500, z1 = 1500 })
	body.paint = paint
	return body
end

Support.Drum = Drum -- sv_support_air.lua draws its wheels with it

--- Tracks: wide enough for the pressure asked, long enough for the hull yet short enough to steer, centred on the mass.
function Support.Tracks(m, hull, mass, cg, pressure)
	local clearance = 0.46 * IN_PER_M * min(1, 0.7 + mass / 60000)
	local radius = max(10, min(17, 8 + mass / 4000))
	local contact = hull.length * 0.74
	local half = hull.width / 2
	local width = max(10, min(30, mass / (2 * pressure * contact * CM_PER_IN * CM_PER_IN)))
	if m.width then width = min(width, max(10, (m.width + 6) / 2 - half - 1)) end -- never wider than the road allows
	local ratio = contact / (2 * (half + width / 2))
	if ratio > 1.75 then contact = 1.75 * 2 * (half + width / 2) end
	if ratio < 1.2 then contact = min(hull.length * 0.92, 1.2 * 2 * (half + width / 2)) end
	local over = hull.length * 0.12
	local z = max(hull.z0 + contact / 2 - over, min(hull.z1 - contact / 2 + over, cg.z))
	local ground = hull.y0 - clearance
	local count = max(4, min(8, floor(contact / (2 * radius + 3)) + 1))
	local bodies, circles = {}, {}
	local endR, endY = radius * 0.65, ground + radius * 1.6
	for _, side in ipairs({ -1, 1 }) do
		local inner = side * (half + 1)
		local x0, x1 = min(inner, inner + side * width), max(inner, inner + side * width)
		circles = { { y = endY, z = z - contact / 2 - radius, r = endR }, { y = endY, z = z + contact / 2 + radius, r = endR },
			{ y = ground + radius, z = z - contact / 2, r = radius }, { y = ground + radius, z = z + contact / 2, r = radius } }
		bodies[#bodies + 1] = Loop("track", x0 + width * 0.12, x1 - width * 0.12, circles, "rubber")
		for i = 0, count - 1 do
			bodies[#bodies + 1] = Drum("roadwheel", x0, x1, ground + radius + 1.5, z - contact / 2 + i * contact / (count - 1), radius - 2.5, "wheel", 14)
		end
	end
	return { kind = "tracks", bodies = bodies, ground = ground, z = z, contact = contact, width = width, count = count,
		span = 2 * (half + 1) + 2 * width, clearance = clearance,
		pressure = mass / (2 * contact * width * CM_PER_IN * CM_PER_IN), ratio = contact / (2 * (half + 1) + width) }
end

--- Wheels: enough axles that none carries more than a road allows, spread about the mass, tyres sized by the load.
function Support.Wheels(m, hull, mass, cg, pressure)
	local axles = max(2, min(4, ceil(mass / 7500)))
	local radius = max(15, min(27, 13 + mass / axles / 600))
	local width = radius * 0.62
	local truck = m.name == "truck" -- the frame rides over the tyres, and they stand under the body
	local clearance = radius * (truck and 2 or 0.95)
	local ground = hull.y0 - clearance
	local span = max(hull.length * 0.66, (axles - 1) * (2 * radius + 4))
	local z = max(hull.z0 + span / 2 - radius, min(hull.z1 - span / 2 + radius, cg.z))
	-- a tall body gets its wheels set further out, as far as a road allows, so it holds a 30 degree side slope
	local stands = truck and hull.width or hull.width + 1.5 * width
	local out = max(0, min((170 - stands) / 2, (cg.y - ground) * 0.6 - stands / 2))
	local bodies = {}
	for i = 0, axles - 1 do
		local at = z - span / 2 + i * span / (axles - 1)
		for _, side in ipairs({ -1, 1 }) do
			local inner = side * (hull.width / 2 - width * (truck and 1 or 0.25) + out)
			local outer = inner + side * width
			bodies[#bodies + 1] = Drum("tyre", min(inner, outer), max(inner, outer), ground + radius, at, radius, "rubber", 18)
			bodies[#bodies + 1] = Drum("hub", min(outer, outer + side), max(outer, outer + side), ground + radius, at, radius * 0.5, "wheel", 10)
		end
	end
	if truck then
		for _, side in ipairs({ -1, 1 }) do
			local x = side * (hull.width / 2 - width - 5)
			local rail = TW.Plates.Convex("rail", {}, { x0 = x - 3, x1 = x + 3, y0 = hull.y0 - 10, y1 = hull.y0 + 2, z0 = hull.z0 + 6, z1 = hull.z1 - 6 })
			rail.paint = "gun"
			bodies[#bodies + 1] = rail
		end
	end
	return { kind = "wheels", bodies = bodies, ground = ground, z = z, contact = span, width = width, axles = axles, clearance = clearance,
		span = stands + 2 * out, axleLoad = mass / axles, pressure = mass / (axles * 2 * width * radius * 0.5 * CM_PER_IN * CM_PER_IN) }
end

--- A boat floats at the depth where the water it pushes aside weighs what it does (block coefficient 0.55).
function Support.Water(m, hull, mass)
	local litres = mass / 1.025
	local draught = litres * 1000 / 16.387 / (hull.length * hull.width * 0.55)
	return { kind = "water", bodies = {}, ground = hull.y0 + min(draught, hull.height), draught = draught, freeboard = hull.height - draught }
end
