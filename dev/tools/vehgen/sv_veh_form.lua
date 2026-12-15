-- General vehicle design, step 3: THE OTHER SLICES. Each part's side outline (step 2) gets the front and top outlines
-- its job calls for: sloped sides against fragments, cheeks run back from the gun, round barrels, offset crew stations.
-- The solid is what all its views allow (sv_veh_solid.lua). Pure Lua.
TW = TW or {}
local Form = TW.VehForm or {}
TW.VehForm = Form

local cos, floor, max, min, pi, rad, sin, sqrt, tan = math.cos, math.floor, math.max, math.min, math.pi, math.rad, math.sin,
	math.sqrt, math.tan

local function Rect(a0, b0, a1, b1) return { { a0, b0 }, { a1, b0 }, { a1, b1 }, { a0, b1 } } end
local function Circle(a, b, r, n)
	local out = {}
	for i = 0, n - 1 do
		local q = 2 * pi * (i + 0.5) / n
		out[#out + 1] = { a + r * cos(q), b + r * sin(q) }
	end
	return out
end
-- a front section: half widths at heights, { { half, y }, ... } from the bottom up, mirrored
local function Section(levels)
	local out = {}
	for i = 1, #levels do out[#out + 1] = { levels[i][1], levels[i][2] } end
	for i = #levels, 1, -1 do out[#out + 1] = { -levels[i][1], levels[i][2] } end
	return out
end
-- a plan outline: half widths along z, from the stern forward, mirrored
local Plan = Section

local function Span(poly, i)
	local lo, hi = math.huge, -math.huge
	for _, p in ipairs(poly) do lo, hi = min(lo, p[i]), max(hi, p[i]) end
	return lo, hi
end

-- adds a solid of part p; views.side defaults to the part's own side outline
local function Put(g, p, views, paint)
	views.side = views.side or p.side
	local solid = TW.VehSolid.Build(views)
	if not solid then g.broken[#g.broken + 1] = p.name return end
	solid.part, solid.paint = p, paint or "paint"
	local ok, view = TW.VehSolid.Agrees(solid, views, 0.03)
	if not ok then g.disagree[#g.disagree + 1] = p.name .. " (" .. view .. " view)" end
	g.solids[#g.solids + 1] = solid
end
-- between x0 and x1 (a plain slab seen from the front)
local function Slab(g, p, x0, x1, paint, side)
	local y0, y1 = Span(side or p.side, 2)
	Put(g, p, { side = side, front = Rect(x0, y0, x1, y1) }, paint)
end
local function Both(g, p, x0, x1, paint, side)
	Slab(g, p, x0, x1, paint, side)
	Slab(g, p, -x1, -x0, paint, side)
end

local KIND = {}
-- the arm or axle that carries a wheel from the side of the lower hull
local function Arm(g, p, w, outX)
	local z, y = p.round[1], p.round[2]
	local pivot = max(g.floor + 0.26, min(y + 0.04, g.guard - 0.1))
	local zp = z + (z < g.length / 2 and 0.2 or -0.2)
	Both(g, p, w.tub - 0.005, outX, "metal", { { zp - 0.07, pivot }, { z - 0.07, y }, { z, y - 0.07 }, { z + 0.07, y }, { zp + 0.07, pivot }, { zp, pivot + 0.07 } })
end
function KIND.wheel(g, p, w)
	Arm(g, p, w, w.trackIn + 0.04)
	Both(g, p, w.trackIn + 0.03, w.trackOut - 0.04, "wheel")
	local c = p.round
	Both(g, p, w.trackOut - 0.04, w.trackOut - 0.005, "metal", TW.VehSide.Circle(c[1], c[2], c[3] * 0.42, 12))
end
function KIND.tyre(g, p, w)
	Arm(g, p, w, w.half - w.tyre + 0.01)
	Both(g, p, w.half - w.tyre, w.half - 0.02, "rubber")
	local c = p.round
	Both(g, p, w.half - 0.02, w.half, "wheel", TW.VehSide.Circle(c[1], c[2], c[3] * 0.55, 14))
end
function KIND.belt(g, p, w)
	local path, t = p.side, p.thick
	for i = 1, #path do
		local a, b = path[i], path[i % #path + 1]
		local dz, dy = b[1] - a[1], b[2] - a[2]
		local len = sqrt(dz * dz + dy * dy)
		if len > 1e-3 then
			local nz, ny = -dy / len * t, dz / len * t
			Both(g, p, w.trackIn, w.trackOut, "rubber", { a, b, { b[1] + nz, b[2] + ny }, { a[1] + nz, a[2] + ny } })
		end
	end
end
function KIND.skirt(g, p, w) Both(g, p, w.trackOut + 0.01, w.half - (p.heavy and 0 or 0.04), "paint") end
-- belly: from the front a narrow floor with chamfered lower edges, which turns a mine's blast
function KIND.tub(g, p, w)
	local y0, y1 = Span(p.side, 2)
	local chamfer = min(0.22, (y1 - y0) * 0.35)
	Put(g, p, { front = Section({ { w.tub - chamfer, y0 }, { w.tub, y0 + chamfer }, { w.tub, y1 } }) })
end
-- the upper hull: front section leaning in above a knee line, plan drawn in at the nose corners and the stern
function KIND.sponson(g, p, w)
	local y0, y1, h = g.guard, g.roof, w.sponson
	local knee = y0 + (y1 - y0) * w.knee
	local top = h - (y1 - knee) * tan(rad(w.lean))
	Put(g, p, { front = Section({ { h, y0 }, { h, knee }, { top, y1 } }),
		top = Plan({ { h - 0.08, 0 }, { h, 0.35 }, { h, g.glacisZ }, { h - w.noseTaper, g.length } }) })
end
function KIND.ring(g, p) Put(g, p, { top = Circle(0, g.turret.ringZ, g.ring / 2, 20), front = Rect(-g.ring / 2, g.roof, g.ring / 2, g.turret.base) }, "dark") end
function KIND.bustle(g, p, w)
	local t = g.turret
	local z0, z1 = Span(p.side, 1)
	local h = t.halfW - 0.1
	Put(g, p, { front = Section({ { h - 0.08, t.base + 0.14 }, { h, t.base + 0.3 }, { h - 0.14, t.roof } }),
		top = Plan({ { h - 0.25, z0 }, { h, z1 } }) }, "turret")
end
function KIND.mantlet(g, p, w) local m = w.mantlet - 0.008 Slab(g, p, -m, m, "turret") end
function KIND.cradle(g, p) Slab(g, p, -0.14, 0.14, "metal") end
function KIND.pedestal(g, p) Slab(g, p, -0.2, 0.2, "dark") end
function KIND.round(g, p)
	local y0, y1 = Span(p.side, 2)
	Put(g, p, { front = Circle(0, (y0 + y1) / 2, p.r, 12) }, "paint")
end
function KIND.fans(g, p, w)
	local z0, z1 = Span(p.side, 1)
	for _, s in ipairs({ -1, 1 }) do
		Put(g, p, { top = Circle(s * (w.sponsonTop - p.r - 0.08), (z0 + z1) / 2, p.r, 18) }, "dark")
	end
end
function KIND.hatchlong(g, p, w) local h = max(0.25, w.sponsonTop - 2 * 0.42 - 0.2) Slab(g, p, -h, h, "hatch") end
function KIND.grille(g, p, w)
	local z0, z1 = Span(p.side, 1)
	local y0, y1 = Span(p.side, 2)
	local n = floor((z1 - z0) / 0.16)
	for i = 0, n - 1 do
		local z = z0 + (z1 - z0) * i / n
		local x0 = p.wide and -(w.sponsonTop - 0.12) or 0.12
		Slab(g, p, x0, w.sponsonTop - (p.wide and 0.12 or 0.1), "dark", Rect(z, y0, z + 0.09, y1))
	end
end
function KIND.louvre(g, p, w)
	if not p.wide then return Both(g, p, 0.2, w.sponson - 0.4, "dark") end
	local y0, y1 = Span(p.side, 2)
	local z0, z1 = Span(p.side, 1)
	for y = y0, y1 - 0.07, 0.11 do Slab(g, p, -(w.sponson - 0.2), w.sponson - 0.2, "dark", Rect(z0, y, z1, y + 0.065)) end
end
function KIND.hatch(g, p, w)
	local z0, z1 = Span(p.side, 1)
	Put(g, p, { top = Circle(-w.driverX, (z0 + z1) / 2, 0.28, 16) }, "hatch")
end
function KIND.scopes(g, p, w)
	for _, dx in ipairs({ -0.22, 0, 0.22 }) do Slab(g, p, -w.driverX + dx - 0.08, -w.driverX + dx + 0.08, "glass") end
end
function KIND.door(g, p, w) local h = min(0.75, w.tub - 0.1) Slab(g, p, -h, h, "hatch") end
function KIND.hatchpair(g, p) Both(g, p, 0.12, 0.68, "hatch") end
function KIND.lights(g, p, w)
	local x = w.sponson - w.noseTaper - 0.12
	Both(g, p, x - 0.18, x, "glass")
end
function KIND.cupola(g, p)
	local z0, z1 = Span(p.side, 1)
	Put(g, p, { top = Circle(0.45, (z0 + z1) / 2, (z1 - z0) / 2, 16) }, "hatch")
end
function KIND.sight(g, p) if g.manned then Slab(g, p, 0.28, 0.72, "metal") else Slab(g, p, -0.14, 0.14, "metal") end end
function KIND.hatchleft(g, p)
	local z0, z1 = Span(p.side, 1)
	Put(g, p, { top = Circle(-0.5, (z0 + z1) / 2, (z1 - z0) / 2, 14) }, "hatch")
end
function KIND.smoke(g, p, w)
	local t = g.turret
	local z0 = Span(p.side, 1)
	local y0 = Span(p.side, 2)
	for row = 0, 1 do
		local y = y0 + row * 0.12
		-- how far out the turret's side really is at this height
		local skin, section = 0, t.section
		for i = 1, #section do
			local a, b = section[i], section[i % #section + 1]
			if (a[2] - y) * (b[2] - y) <= 0 and a[2] ~= b[2] then skin = max(skin, a[1] + (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2])) end
		end
		for i = 0, 3 do
			local z = z0 + i * 0.13
			Both(g, p, skin, skin + 0.12, "dark", Rect(z, y, z + 0.09, y + 0.09))
		end
	end
end
function KIND.antenna(g, p)
	local x = g.manned and -(g.turret.halfW - 0.42) or -(g.w.sponsonTop - 0.32)
	Slab(g, p, x - 0.012, x + 0.012, "dark")
end

-- fittings say where they sit across the vehicle (p.xs) or where their circles are (p.discs = { { x, r } })
function KIND.box(g, p) for _, x in ipairs(p.xs) do Slab(g, p, x[1], x[2], p.paint) end end
function KIND.disc(g, p)
	local z0, z1 = Span(p.side, 1)
	for _, c in ipairs(p.discs) do Put(g, p, { top = Circle(c[1], (z0 + z1) / 2, c[2], 12) }, p.paint) end
end
function KIND.rod(g, p)
	local y0, y1 = Span(p.side, 2)
	Put(g, p, { front = Circle(p.x, (y0 + y1) / 2, (y1 - y0) / 2, 8) }, p.paint)
end

Form.KIND, Form.Put, Form.Slab, Form.Rect, Form.Section = KIND, Put, Slab, Rect, Section

--- Step 3: draws the front and top slices of every part and builds the solids. The widths each slice needs are
--- decisions taken from the parts around them (g.w).
function Form.Widen(d, g)
	local half = g.width / 2
	local heavy = d.req.frontThreat == "tankgun"
	local w = { half = half, sponson = half - (g.tracked and 0.08 or 0.02),
		-- sloped sides turn fragments, but cost room: wheeled hulls lean more, heavy flat-sided ones barely
		lean = g.tracked and 8 or 20, knee = g.tracked and 0.45 or 0.2, noseTaper = g.tracked and 0.1 or 0.25,
		turretLean = d.autoloader and 24 or 12, cheek = d.autoloader and 40 or 52 }
	-- how the maker builds armour: cast rounded, welded flat, or flat with added arrow wedges
	local industry = d.req.industry or "welded"
	if industry == "cast" then w.turretLean, w.cheek, w.cast = 30, 38, true
	elseif industry == "wedge" then w.turretLean, w.cheek = 4, 28 end
	if d.kit.cast then w.turretLean = 30 elseif d.kit.era or d.kit.wedge then w.turretLean = 18 else w.turretLean = 5 end
	if d.casemate then w.turretLean = 26 end -- a casemate is the hull itself carried upward
	w.sponsonTop = w.sponson - (g.roof - g.guard) * (1 - w.knee) * tan(rad(w.lean))
	if g.tracked then
		w.track = max(0.38, min(0.66, g.mass * 9.81 / (2 * g.contact * (d.req.groundPressure or 90))))
		w.trackOut = half - 0.1
		w.trackIn = w.trackOut - w.track
		w.tub = w.trackIn - 0.015
		g.trackWidth, g.tread = w.track, w.trackIn + w.trackOut
	else
		w.tyre = 0.42
		w.tub = half - w.tyre - 0.06
		g.tread = 2 * half - w.tyre
	end
	w.driverX = d.engineFront and 0.62 or ((d.autoloader or d.hullCrew > 2) and 0 or (heavy and 0.62 or 0.5))
	w.mantlet = d.manned and max(0.28, d.gun.cal * 3.3) or 0.2
	g.w, g.d, g.manned, g.solids, g.broken, g.disagree = w, d, d.manned, {}, {}, {}
	for _, p in ipairs(g.parts) do
		if type(p.xs) == "function" then p.xs = p.xs(w) end
		if type(p.discs) == "function" then p.discs = p.discs(w) end
		assert(KIND[p.kind], p.kind)(g, p, w)
	end
	return g
end

--- The 3D faces of the solids, as { faces = { { corners } }, paint } in inches (x across, y up, z forward).
function Form.Bodies(g)
	local IN, bodies = 39.3701, {}
	for _, s in ipairs(g.solids) do
		local faces = {}
		for i, f in ipairs(s.faces) do
			local corners = {}
			for j, index in ipairs(f.loop) do
				local p = s.v[index]
				corners[j] = { x = p[1] * IN, y = p[2] * IN, z = p[3] * IN }
			end
			faces[i] = { corners = corners }
		end
		bodies[#bodies + 1] = { faces = faces, paint = s.paint, part = s.part.name }
	end
	return bodies
end
