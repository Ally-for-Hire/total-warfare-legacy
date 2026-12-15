-- Armour put on outside a turret too small to hold it inside: a small base shell, composite blocks ahead of its cheeks,
-- reactive tiles over whatever faces the enemy or the sky, and side blocks that follow the base shell's lean.
local Layers = {}
local Geom = dofile("dev/tools/vehsolve/geom.lua")
local Parts = dofile("dev/tools/vehsolve/parts.lua")

local abs, max, min = math.abs, math.max, math.min
local P, Unit, Cross, Along = Parts.P, Parts.Unit, Parts.Cross, Parts.Along

-- rod, heat: how much each stops of long-rod shot and of shaped charges; price: share of a country's means it takes;
-- weighs: tonnes on the turret
Layers.PACKS = {
	{ id = "no add-on armour", rod = 0, heat = 0, price = 0, weighs = 0 },
	{ id = "arrowhead spaced armour", rod = 1, heat = 0.4, price = 0.8, weighs = 1.8 },
	{ id = "sloped wedge modules", rod = 0.8, heat = 0.8, price = 0.6, weighs = 1.8 },
	{ id = "reactive armour bricks", rod = 0.35, heat = 1, price = 0.15, weighs = 0.8 },
	{ id = "reactive clamshell", rod = 0.8, heat = 1.1, price = 0.35, weighs = 1.5 },
	{ id = "composite blocks under reactive armour", rod = 1.3, heat = 1.2, price = 1.2, weighs = 4.5 },
}

--- The add-on armour this brief is worth. Reactive armour throws fragments, so nobody who fights beside their own foot
--- soldiers fits it; a shell already built as a shallow wedge has nothing to gain from another wedge; and only a turret
--- too small to carry its protection inside is worth wrapping in a second one.
function Layers.Package(problem, skin)
	local best, value = Layers.PACKS[1], 0.5 -- it must be worth the trouble
	for _, pack in ipairs(Layers.PACKS) do
		local v = problem.rod * pack.rod + problem.heat * pack.heat - pack.price * (1.1 - problem.money)
		-- and a country that guards its crews first only wraps them in explosives when rockets are the main danger
		if pack.id:match("reactive") and (problem.escort or (problem.people >= 0.8 and problem.heat < 0.8)) then v = 0 end
		if skin.slope >= 50 and pack.id:match("wedge") then v = 0 end
		if pack.id:match("composite") and skin.wide * 2 > 3.05 then v = 0 end
		if v > value then best, value = pack, v end
	end
	return best
end

-- reactive tiles in courses over every face of a body that looks forward, out or up, keeping `clear` metres off centre
local function Tiles(c, planes, clear)
	local body = Geom.Body(planes)
	if not body then return end
	for _, f in ipairs(body.faces) do
		local n = f.plane.n
		if (n[3] > 0.2 or n[2] > 0.45 or abs(n[1]) > 0.9) and n[2] > -0.3 and not f.plane.cut then
			local u = Unit(Cross(abs(n[2]) > 0.95 and { 0, 0, 1 } or { 0, 1, 0 }, n))
			local v = Cross(n, u)
			local poly, u0, u1, v0, v1 = {}, 9, -9, 9, -9
			for i, p in ipairs(f.loop) do
				local a, b = Geom.Dot(u, p), Geom.Dot(v, p)
				poly[i] = { a, b }
				u0, u1, v0, v1 = min(u0, a), max(u1, a), min(v0, b), max(v1, b)
			end
			local function Inside(a, b)
				local sign
				for i, p in ipairs(poly) do
					local q = poly[i % #poly + 1]
					local cr = (q[1] - p[1]) * (b - p[2]) - (q[2] - p[2]) * (a - p[1])
					if abs(cr) > 1e-6 then
						if sign ~= nil and (cr > 0) ~= sign then return false end
						sign = cr > 0
					end
				end
				return true
			end
			for a = u0 + 0.02, u1 - 0.2, 0.235 do
				for b = v0 + 0.02, v1 - 0.14, 0.175 do
					local x = abs(u[1] * (a + 0.11) + v[1] * (b + 0.075) + n[1] * f.plane.h)
					if x > clear and Inside(a, b) and Inside(a + 0.21, b) and Inside(a, b + 0.15) and Inside(a + 0.21, b + 0.15) then
						c.Add("reactive brick", "plate", { P(u[1], u[2], u[3], a + 0.215), P(-u[1], -u[2], -u[3], -a), P(v[1], v[2], v[3], b + 0.155),
							P(-v[1], -v[2], -v[3], -b), P(n[1], n[2], n[3], f.plane.h + 0.07), P(-n[1], -n[2], -n[3], -f.plane.h) })
					end
				end
			end
		end
	end
end

-- a wedge ahead of each cheek, pointed in plan. reach: how far past the face; ridge: pointed from the side too;
-- over: how far it stands above the roof; wider: past the turret side; slices: separate blocks across
local function Wedges(c, opt)
	local made = {}
	for _, s in ipairs({ -1, 1 }) do
		local ix, ox = c.notch + 0.02, c.wide / 2 + opt.wider
		local roof = c.roof + opt.over
		local iz, oz = c.Face(s * ix, c.roof * 0.5), c.Face(s * (c.wide / 2 - 0.02), c.roof * 0.5) - 0.2
		local tip = iz + opt.reach
		local line = Unit({ s * (tip - oz), 0, ox - ix })
		local step = (ox - ix) / opt.slices
		for i = 0, opt.slices - 1 do
			local a, b = ix + i * step, ix + (i + 1) * step - (i < opt.slices - 1 and 0.02 or 0)
			local planes = { P(s, 0, 0, b), P(-s, 0, 0, -a), P(0, 1, 0, roof), P(0, -1, 0, -0.1),
				P(0, 0, -1, -(min(iz, oz) - 0.5)), Along(line, { s * ix, 0, tip }, 0) }
			local mid = c.roof * 0.5
			local top = Unit({ 0, 1, (roof - mid) / (opt.ridge and opt.reach * 0.65 or 1.1) })
			planes[#planes + 1] = Along(top, { 0, opt.ridge and mid or c.roof * 0.3, tip }, 0)
			if opt.ridge then planes[#planes + 1] = Along(Unit({ 0, -1, (mid - 0.1) / (opt.reach * 0.65) }), { 0, mid, tip }, 0) end
			c.Add("add-on wedge", "armour", planes)
			made[#made + 1] = planes
		end
	end
	return made
end

-- blocks along the turret sides, lying on the side face at whatever it leans, ahead of the smoke launchers
local function Sides(c)
	local from = c.coreBack + 0.9
	for _, s in ipairs({ -1, 1 }) do
		local face
		for _, p in ipairs(c.planes) do if p.n[1] * s > 0.85 and abs(p.n[3]) < 0.01 then face = p end end
		local to = face and c.Face(s * (c.wide / 2 - 0.1), c.roof * 0.5) - 0.05
		if face and to - from > 0.3 then
			local n = face.n
			local planes = { P(n[1], n[2], 0, face.h + 0.16), P(-n[1], -n[2], 0, -face.h), P(0, 1, 0, c.roof), P(0, -1, 0, -0.12),
				P(0, 0, 1, to), P(0, 0, -1, -from) }
			c.Add("side armour block", "armour", planes)
			Tiles(c, planes, c.wide * 0.3)
		end
	end
end

-- flat tiles over the forward roof, wherever no hatch, sight or weapon has taken the room
local function Roof(c)
	for z = c.front - 0.95, c.front + 0.1, 0.21 do
		for x = -c.wide / 2 + 0.17, c.wide / 2 - 0.15, 0.27 do
			if c.Free(x, z, 0.13) then
				c.Add("roof brick", "plate", Parts.Box(x - 0.12, x + 0.12, c.roof, c.roof + 0.055, z - 0.095, z + 0.095))
			end
		end
	end
end

--- Puts the chosen package on. Call once the roof's hatches, sights and weapons are placed.
function Layers.Fit(c, id)
	if id == "arrowhead spaced armour" then
		Wedges(c, { reach = 0.75, ridge = true, over = -0.02, wider = 0.025, slices = 1 })
	elseif id == "sloped wedge modules" then
		Wedges(c, { reach = 0.9, ridge = false, over = -0.02, wider = 0.025, slices = 1 })
	elseif id == "reactive armour bricks" then
		Tiles(c, c.planes, c.notch + 0.12)
		Roof(c)
	elseif id == "reactive clamshell" then
		-- slabs of tiles set in a vee, standing off the cheeks so a shot meets them slanted from above or below
		for _, planes in ipairs(Wedges(c, { reach = 0.55, ridge = true, over = 0.03, wider = 0.12, slices = 2 })) do Tiles(c, planes, c.notch + 0.05) end
		Roof(c)
	elseif id == "composite blocks under reactive armour" then
		for _, planes in ipairs(Wedges(c, { reach = 0.95, ridge = true, over = 0.09, wider = 0.2, slices = 1 })) do Tiles(c, planes, c.notch + 0.05) end
		Sides(c)
		Roof(c)
	end
end

return Layers
