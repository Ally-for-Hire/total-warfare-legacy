-- Support for aircraft (see sv_support.lua): wings from wing loading with the quarter chord at the mass, a rotor from
-- disc loading with the mast over it. Everything is seated on the fuselage where it stands (body = the lofted airframe),
-- so no surface, boom or leg hangs in the air. Pure Lua, no engine calls. Frame as sv_form.lua, inches and kilograms.
TW = TW or {}
local Support = TW.Support or {}
TW.Support = Support

local abs, cos, max, min, pi, rad, sin, sqrt, tan = math.abs, math.cos, math.max, math.min, math.pi, math.rad, math.sin, math.sqrt, math.tan

local IN_PER_M = 39.3701

local function Box(x0, y0, z0, x1, y1, z1) return { min = { x = x0, y = y0, z = z0 }, max = { x = x1, y = y1, z = z1 } } end

local function Slab(bodies, name, x0, y0, z0, x1, y1, z1, paint)
	local body = TW.Plates.Convex(name, {}, { x0 = min(x0, x1), x1 = max(x0, x1), y0 = min(y0, y1), y1 = max(y0, y1), z0 = min(z0, z1), z1 = max(z0, z1) })
	body.paint = paint
	bodies[#bodies + 1] = body
end

-- The fuselage at station z: roof, belly, half width.
local function Reader(hull, body)
	return function(z)
		if body and body.stations then return TW.Views.At(body, z) end
		return hull.y1, hull.y0, hull.width / 2
	end
end

--- Wings and tail: area from wing loading, the quarter mean chord at the mass, tail areas from their volume coefficients.
function Support.Wings(m, hull, mass, cg, body)
	local at = Reader(hull, body)
	local area = mass / m.wingLoading * IN_PER_M * IN_PER_M
	local span = sqrt(m.aspect * area)
	local lambda = m.taper
	local root = 2 * area / (span * (1 + lambda))
	local mac = 2 / 3 * root * (1 + lambda + lambda * lambda) / (1 + lambda)
	local back = span / 6 * (1 + 2 * lambda) / (1 + lambda) * tan(rad(m.sweep)) -- the mean chord sits this far aft
	local lead = cg.z + 0.25 * mac + back
	local top, bottom, half = at(lead - root / 2)
	local share = m.wing == "high" and 0.92 or m.wing == "low" and 0.2 or 0.5
	local y = bottom + (top - bottom) * share
	local x = half * 0.6
	local panel = max(12, span / 2 - x)
	local dihedral = m.wing == "low" and 5 or m.wing == "high" and -2 or 0
	local bodies = {}
	local function Surface(name, spec) bodies[#bodies + 1] = TW.Loft.Surface(name, spec) end
	for _, side in ipairs({ -1, 1 }) do
		-- the wing box runs through the fuselage, so the two panels are one wing
		Surface("centre", { root = root, tip = root, span = x, thickness = 0.1, at = { x = 0, y = y, z = lead }, side = side })
		Surface("wing", { root = root, tip = root * lambda, span = panel, sweep = m.sweep, thickness = 0.1, dihedral = dihedral,
			at = { x = side * x, y = y, z = lead }, side = side })
		if m.sweep >= 25 then
			-- a swept fighter's wing root runs forward along the body as a strake
			local reach = panel * 0.2
			local run = reach * tan(rad(76))
			Surface("strake", { root = run + root * 0.35, tip = root * 0.3, span = reach, sweep = 76, thickness = 0.05,
				at = { x = side * x, y = y, z = lead + run * 0.8 }, side = side })
		end
	end
	local arm = max(abs(cg.z - hull.z0) * 0.9, mac, hull.length * 0.42)
	local flat = 0.55 * area * mac / arm
	local flatSpan = sqrt(4.2 * flat)
	local flatRoot = 2 * flat / (flatSpan * 1.45)
	local tailZ = hull.z0 + flatRoot * 1.1
	local tTop, tBottom, tHalf = at(tailZ - flatRoot * 0.5)
	for _, side in ipairs({ -1, 1 }) do
		Surface("tailplane", { root = flatRoot, tip = flatRoot * 0.45, span = flatSpan / 2 + tHalf, sweep = m.sweep + 5, thickness = 0.08,
			at = { x = 0, y = tBottom + (tTop - tBottom) * (m.wing == "high" and 0.85 or 0.55), z = tailZ }, side = side })
	end
	local fins = m.tails or 1
	local finArea = 0.05 * area * span / arm / fins
	local finSpan = sqrt(1.5 * finArea)
	local finRoot = 2 * finArea / (finSpan * 1.45)
	local finZ = hull.z0 + finRoot * 1.15
	local high, low, narrow = -1e9, 1e9, 1e9
	for i = 0, 4 do
		local ft, _, fh = at(finZ - finRoot * i / 4)
		high, low, narrow = max(high, ft), min(low, ft), min(narrow, fh)
	end
	for i = 1, fins do
		local side = fins == 1 and 1 or (i == 1 and -1 or 1)
		Surface("fin", { root = finRoot, tip = finRoot * 0.45, span = finSpan + (high - low), sweep = m.sweep + 12, thickness = 0.08, upright = true,
			cant = fins == 2 and 22 or nil, side = side, at = { x = fins == 1 and 0 or side * narrow * 0.6, y = low - 3, z = finZ } })
	end
	local radius = max(7, hull.height * 0.16)
	local ground = hull.y0 - radius * 2.4
	local function Wheel(wx, z, r)
		local wt, wb = at(z)
		bodies[#bodies + 1] = Support.Drum("tyre", wx - r * 0.35, wx + r * 0.35, ground + r, z, r, "rubber", 14)
		Slab(bodies, "leg", wx - 1.5, ground + r, z - 1.5, wx + 1.5, wb + (wt - wb) * 0.3, z + 1.5, "metal")
	end
	local noseZ, mainZ = hull.z1 - hull.length * 0.2, cg.z - hull.length * 0.07
	Wheel(0, noseZ, radius * 0.8)
	local _, _, mainHalf = at(mainZ)
	for _, side in ipairs({ -1, 1 }) do Wheel(side * mainHalf * 0.75, mainZ, radius) end
	return { kind = "wings", bodies = bodies, ground = ground, area = area, span = 2 * (panel + x), mac = mac,
		quarter = lead - back - 0.25 * mac, wingLoading = m.wingLoading,
		wing = { x = x, y = y, lead = lead, root = root, tip = root * lambda, panel = panel, sweep = m.sweep, dihedral = dihedral } }
end

local function Blade(bodies, a, radius, chord, hubY, z)
	local function P(along, across, y) return { x = sin(a) * along + cos(a) * across, y = y, z = z + cos(a) * along - sin(a) * across } end
	local q = { P(3, -chord / 2, hubY), P(radius, -chord / 2, hubY), P(radius, chord / 2, hubY), P(3, chord / 2, hubY) }
	local t = {}
	for j, p in ipairs(q) do t[j] = { x = p.x, y = hubY + 1.2, z = p.z } end
	local faces = { { corners = q }, { corners = { t[4], t[3], t[2], t[1] } } }
	for j = 1, 4 do
		local k = j % 4 + 1
		faces[#faces + 1] = { corners = { q[j], t[j], t[k], q[k] } }
	end
	bodies[#bodies + 1] = { name = "blade", faces = faces, paint = "blade" }
end

--- Rotor: radius from disc loading, mast over the mass, a boom long enough to clear it, a tail rotor and skids.
function Support.Rotor(m, hull, mass, cg, body)
	local at = Reader(hull, body)
	local radius = sqrt(mass / m.discLoading / pi) * IN_PER_M
	local blades = mass > 7000 and 5 or mass > 3500 and 4 or 2
	local roof = at(cg.z)
	local hubY = roof + max(10, hull.height * 0.22)
	local bodies = {}
	Slab(bodies, "mast", -4, roof - 6, cg.z - 4, 4, hubY + 2, cg.z + 4, "metal")
	for i = 0, blades - 1 do Blade(bodies, 2 * pi * (i + 0.25) / blades, radius, max(8, radius * 0.07), hubY, cg.z) end
	local tailR = radius * 0.18
	local start = hull.z0 + hull.length * 0.2
	local boomEnd = min(cg.z - radius - tailR - 6, hull.z0 - tailR)
	local st, sb, sh = at(start)
	local yc = sb + (st - sb) * 0.62
	local thick = min((st - sb) * 0.28, 12)
	local flatEnd = { top = 90, bottom = 90, side = 90 }
	bodies[#bodies + 1] = TW.Loft.Body("boom", { Box(-min(sh, 11), yc - thick, start, min(sh, 11), yc + thick, start + 6),
		Box(-2.5, yc - 3, boomEnd, 2.5, yc + 4, boomEnd + 6) }, { sides = 8, rings = 1, nose = flatEnd, tail = flatEnd })
	bodies[#bodies + 1] = TW.Loft.Surface("fin", { root = tailR * 1.3, tip = tailR * 0.6, span = tailR * 1.4, sweep = 35, thickness = 0.12,
		upright = true, at = { x = 0, y = yc, z = boomEnd + tailR * 1.1 } })
	for _, side in ipairs({ -1, 1 }) do
		bodies[#bodies + 1] = TW.Loft.Surface("tailplane", { root = tailR * 0.8, tip = tailR * 0.45, span = tailR * 1.2, sweep = 15, thickness = 0.1,
			side = side, at = { x = 0, y = yc, z = boomEnd + tailR * 3 } })
	end
	bodies[#bodies + 1] = Support.Drum("tailrotor", 4, 5, yc + tailR * 0.5, boomEnd + 3, tailR, "blade", 18)
	local ground = hull.y0 - max(14, hull.height * 0.28)
	for _, side in ipairs({ -1, 1 }) do
		local x = side * (hull.width / 2 + 4)
		Slab(bodies, "skid", x - 2, ground, cg.z - hull.length * 0.22, x + 2, ground + 4, cg.z + hull.length * 0.25, "metal")
		for _, z in ipairs({ cg.z - hull.length * 0.1, cg.z + hull.length * 0.12 }) do
			local zt, zb, zh = at(z)
			local under = zb + (zt - zb) * 0.1
			Slab(bodies, "strut", x - 1.2, ground + 3, z - 1.2, x + 1.2, under + 1, z + 1.2, "metal")
			Slab(bodies, "strut", 0, under - 1, z - 1.2, x, under + 1, z + 1.2, "metal")
		end
	end
	return { kind = "rotor", bodies = bodies, ground = ground, radius = radius, blades = blades, discLoading = m.discLoading, mastZ = cg.z, hubY = hubY }
end
