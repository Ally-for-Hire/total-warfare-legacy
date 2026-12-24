-- The armour layer. The shell is thin; a module on a face makes up what the threat from one direction needs, in ACF's own
-- terms: a round meets the plate's line-of-sight thickness times the material's multiplier (kinetic for rods, chemical
-- for shaped charges; ACF damage_sv.lua getBulletDamage, GeoThick * ArmorType.Mul), so a plate at angle a to the round
-- of normal thickness T presents T / cos a, and the thickness a face needs is its need times cos a. Layer picks, for
-- every material ACF has, the layup of that material over RHA with the lowest ACF points plus the cost of the weight.
-- Slope does not change a plate's volume under this rule (more area, less thickness); it matters through ricochet and
-- standoff, which are not modelled yet, so no sweep, lean or gap is offered.
local Geom = dofile("dev/tools/tank/sv_vehgen_geom.lua")
local Body, Volume = Geom.Body, Geom.Volume
local sqrt, tan, rad, max, min, abs = math.sqrt, math.tan, math.rad, math.max, math.min, math.abs

local M = {}

-- The armour materials come from the ACF driver (lua/tw/sv_acf_driver.lua): ACF's own density, points per m3, kinetic
-- and chemical multipliers and health. Reactive types burst once, so they are a tile on a face, not a layer in a stack.
TW = TW or {}
if not TW.Toolkit then dofile("lua/tw/sv_toolkit.lua") end
local Driver = TW.AcfDriver or dofile("lua/tw/sv_acf_driver.lua")
local KW_PER_POINT = Driver.Global("EngineKwPerPoint")
M.MATS = {}
for _, mat in ipairs(Driver.Plate()) do if not mat.reactive then M.MATS[#M.MATS + 1] = mat end end
local RHA = Driver.Armor("RHA")
local STEEL = RHA.rho -- the density the builder (build.lua Add) counts every plate at

--- Every layup that makes up the normal thicknesses Tk (against rods) and Tc (against shaped charges), in RHA metres: a
--- strike face a (m) of one material over an RHA backing b (m). ACF's thickness is line of sight times the material's
--- multiplier (damage_sv.lua getBulletDamage), so a face of a metres presents a * ke and a * ce. Points and mass are
--- linear in a between the places where a bound stops binding, so the cheapest layup of a material sits at one of
--- those: no face (RHA alone), a face that carries the kinetic need, the chemical need, or both.
function M.Layups(tk, tc)
	local rha = Driver.Armor("RHA")
	local out = {}
	if not rha then return out end
	local function Try(mat, a)
		local b = math.max(0, tk - mat.ke * a, tc - mat.ce * a)
		if a + b <= 0 then return end
		out[#out + 1] = { mat = mat, a = a, b = b, mass = a * mat.rho + b * rha.rho, points = a * mat.cost + b * rha.cost }
	end
	Try(rha, 0)
	for _, mat in ipairs(Driver.Plate()) do
		if mat ~= rha and not mat.reactive then
			for _, a in ipairs({ tk / mat.ke, tc / mat.ce, math.max(tk / mat.ke, tc / mat.ce) }) do
				if a > 0 and a < math.huge then Try(mat, a) end
			end
		end
	end
	return out
end

--- What a tonne more costs in ACF points: the engine power that keeps today's power to weight, at ACF.EngineKwPerPoint.
--- The running gear and fuel that a heavier vehicle also needs are not priced yet. mass: the vehicle's tonnes so far.
function M.TonnePts(power, mass)
	return power / max(1, mass) / KW_PER_POINT
end

--- The cheapest layup for a flat block, a metre square, with tonnePts the points a tonne of weight costs.
function M.Solid(Tk, Tc, tonnePts)
	local best
	for _, lay in ipairs(M.Layups(Tk, Tc)) do
		lay.score = lay.points + tonnePts * lay.mass
		if not best or lay.score < best.score then best = lay end
	end
	return best
end

--- The mantlet's front z: the cheapest layup's depth, held back where it would rise into the driver's view of the ground
--- 7 m ahead (the line run.lua checks). What it cannot carry is a weak spot, returned as a note, never hidden.
function M.Mantlet(t)
	local lay = M.Solid(max(0, t.ke - t.tTF), max(0, t.ce - t.tTF), t.tonnePts)
	local want = t.zTFo + max(0.08, lay.a + lay.b)
	local view = t.y >= t.sightY and t.zRF or t.zRF + (7 - t.zRF) * (1 - t.y / t.sightY)
	local zM = max(t.zTFo + 0.08, min(want, view))
	if want - zM < 1e-3 then return zM end
	return zM, string.format("mantlet: the driver's view leaves it %.0f of the %.0f mm it needs (%s)", (zM - t.zTFo) * 1000, (want - t.zTFo) * 1000, lay.mat.id)
end

local function Said(lay)
	if lay.a <= 0 then return string.format("RHA %.0f mm", lay.b * 1000) end
	return string.format("%s %.0f mm%s", lay.mat.id, lay.a * 1000, lay.b > 0 and string.format(" over RHA %.0f mm", lay.b * 1000) or "")
end

local function Dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function At(fr, a, b, c) return { fr.O[1] + a * fr.u[1] + b * fr.w[1] + c * fr.o[1], fr.O[2] + a * fr.u[2] + b * fr.w[2] + c * fr.o[2], fr.O[3] + a * fr.u[3] + b * fr.w[3] + c * fr.o[3] } end
-- a half-space na*a + nb*b + nc*c <= h in the frame, as a world plane
local function Plane(fr, na, nb, nc, h)
	local n = { na * fr.u[1] + nb * fr.w[1] + nc * fr.o[1], na * fr.u[2] + nb * fr.w[2] + nc * fr.o[2], na * fr.u[3] + nb * fr.w[3] + nc * fr.o[3] }
	return { n = n, h = h + Dot(n, fr.O) }
end

-- the normal thicknesses, in RHA, a module on this face needs: its line-of-sight need times the cosine of the angle
-- between the round's path and the plate's normal (ACF's thickness is the line-of-sight thickness); nil when the shell
-- already meets the threat
local function Need(fr, f)
	local cos = abs(Dot(fr.o, f.d))
	if cos < 1e-6 then return nil end
	local Tk, Tc = max(0, f.Lke) * cos, max(0, f.ce - f.shell) * cos
	if Tk <= 0 and Tc <= 0 then return nil end
	return Tk, Tc
end

-- the module on one frame in layup lay: a strike face over its backing, flat on the face; how far it stands out, its corners
local function Shapes(fr, f, lay)
	local T = lay.a + lay.b
	local function Within(extra)
		local p = { Plane(fr, 1, 0, 0, f.U), Plane(fr, -1, 0, 0, 0), Plane(fr, 0, 1, 0, f.W), Plane(fr, 0, -1, 0, 0), Plane(fr, 0, 0, -1, 0), Plane(fr, 0, 0, 1, T) }
		for _, q in ipairs(extra) do p[#p + 1] = q end
		return p
	end
	local out = {}
	if lay.a > 0 then out[#out + 1] = { f.name .. ", " .. lay.mat.id, Within({ Plane(fr, 0, 0, -1, -lay.b) }), lay.mat } end
	if lay.b > 0 then out[#out + 1] = { f.name, Within({ Plane(fr, 0, 0, 1, lay.b) }), RHA } end
	local corners = {}
	for _, a in ipairs({ 0, f.U }) do for _, b in ipairs({ 0, f.W }) do
		corners[#corners + 1] = At(fr, a, b, 0)
		corners[#corners + 1] = At(fr, a, b, T)
	end end
	return out, T, corners
end

--- face f: { name, group, frames = { { O, u, w, o }, ... } (u across, w up the face, o out; mirrored pieces), U, W
--- (extent along u and w), d (the threat's travel, unit), Lke (rod LOS beyond the shell), ce (shaped-charge LOS need),
--- shell (the shell's LOS along d), reachMax, ok(corners) (optional), tonnePts }.
--- Every layup is a candidate; the score is ACF points plus what the weight costs (tonnePts a tonne), and the lowest
--- wins (a tie goes to the first in ACF's material order). Adds the pick to v.parts and returns { name, reach, mass,
--- points, corners } (reach 0: none needed).
function M.Layer(v, req, f, Add)
	local cands, least = {}, math.huge
	local Tk, Tc = Need(f.frames[1], f)
	if not Tk then return { name = "none needed", reach = 0, mass = 0, points = 0, corners = {} } end
	for _, lay in ipairs(M.Layups(Tk, Tc)) do
		local shapes, reach, corners = Shapes(f.frames[1], f, lay)
		least = min(least, reach)
		if reach <= f.reachMax and (not f.ok or f.ok(corners)) then
			local mass, points = 0, 0
			for _, sh in ipairs(shapes) do local b = Body(sh[2]) if b then local vol = Volume(b) mass, points = mass + vol * sh[3].rho, points + vol * sh[3].cost end end
			mass, points = mass * #f.frames, points * #f.frames
			cands[#cands + 1] = { lay = lay, reach = reach, mass = mass, points = points, score = points + (f.tonnePts or 0) * mass }
		end
	end
	if #cands == 0 then
		local why = least > f.reachMax and string.format("the thinnest %s stands out %.2f m where this hull has %.2f m", f.name, least, f.reachMax)
			or string.format("every %s that fits rises into the driver's view or the gun's depression", f.name)
		return { name = "needs a new hull: " .. why, reach = 0, mass = 0, points = 0, corners = {}, missing = true }
	end
	table.sort(cands, function(a, b) return a.score < b.score end)
	if os.getenv("TW_ARMOUR_LIST") then for _, c in ipairs(cands) do print(string.format("    %s %s: %.2f t, %.0f pts, out %.2f m", f.name, Said(c.lay), c.mass, c.points, c.reach)) end end
	local pick = cands[1]
	local all = {}
	for _, fr in ipairs(f.frames) do
		local shapes, _, corners = Shapes(fr, f, pick.lay)
		for _, sh in ipairs(shapes) do
			local part = Add(v, sh[1], "plate", sh[2], nil, f.group)
			if part then -- the builder counted it as steel
				part.layer = true
				if sh[3] ~= RHA then part.paint = "composite" v.mass[f.group] = v.mass[f.group] + Volume(part.body) * (sh[3].rho - STEEL) end
			end
		end
		for _, p in ipairs(corners) do all[#all + 1] = p end
	end
	return { name = Said(pick.lay) .. ", flat", reach = pick.reach, mass = pick.mass, points = pick.points, corners = all }
end

--- Plates over the turret roof against attack from above, cut round everything standing on it so hatches open, sights
--- see and blow-off panels vent. f: { x0, x1, z0, z1, y (the roof's top), need (m, LOS from above beyond the shell) }.
function M.Roof(v, f, Add, Pieces)
	if f.need <= 0 then return { name = "none needed", mass = 0, points = 0 } end
	local lay = M.Solid(0, f.need, f.tonnePts or 0)
	local holes = {}
	for _, part in ipairs(v.parts) do if part.kind == "fitting" then
		local lo, hi = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
		for _, face in ipairs(part.body) do for _, p in ipairs(face.loop) do for i = 1, 3 do lo[i], hi[i] = min(lo[i], p[i]), max(hi[i], p[i]) end end end
		if lo[2] <= f.y + 0.03 and hi[2] >= f.y - 0.03 and hi[1] > f.x0 and lo[1] < f.x1 and hi[3] > f.z0 and lo[3] < f.z1 then
			holes[#holes + 1] = { lo[1] - 0.04, hi[1] + 0.04, lo[3] - 0.04, hi[3] + 0.04 }
		end
	end end
	local mass, points = 0, 0
	for _, r in ipairs(Pieces(f.x0, f.x1, f.z0, f.z1, holes)) do
		if r[2] - r[1] > 0.06 and r[4] - r[3] > 0.06 then
			for _, layer in ipairs({ { RHA, f.y, f.y + lay.b }, { lay.mat, f.y + lay.b, f.y + lay.b + lay.a } }) do
				local mat, y0, y1 = layer[1], layer[2], layer[3]
				local part = y1 - y0 > 1e-4 and Add(v, "roof armour", "plate", Geom.Box(r[1], r[2], y0, y1, r[3], r[4]), nil, "turret")
				if part then
					part.layer = true
					local vol = Volume(part.body)
					mass, points = mass + vol * mat.rho, points + vol * mat.cost
					if mat ~= RHA then part.paint = "composite" v.mass.turret = v.mass.turret + vol * (mat.rho - STEEL) end
				end
			end
		end
	end
	return { name = string.format("%s plates round %d openings", Said(lay), #holes), mass = mass, points = points }
end

--- The faces of a tank, from the builder's measurements t: the turret cheeks against the front, the turret sides against
--- rockets from the flanks, an add-on over the glacis. Returns the results by face, the turret's new swing radius,
--- the side modules' outer face (kit.lua hangs its side kit there) and the cheek's front at its outer top corner.
function M.Fit(v, req, t, Add)
	local xi, xo, y0 = t.bw + 0.03, t.tw + t.tTS, t.roofOut + 0.02
	local tonnePts = M.TonnePts(req.power, (v.mass.hull or 0) + (v.mass.turret or 0))
	local r = {}
	r.cheek = M.Layer(v, req, { name = "cheek armour", group = "turret", U = xo - xi, W = t.tTop - y0, d = { 0, 0, -1 },
		frames = { { O = { xi, y0, t.zTFo }, u = { 1, 0, 0 }, w = { 0, 1, 0 }, o = { 0, 0, 1 } }, { O = { -xi, y0, t.zTFo }, u = { -1, 0, 0 }, w = { 0, 1, 0 }, o = { 0, 0, 1 } } },
		Lke = t.ke - t.tTF, ce = t.ce, shell = t.tTF, reachMax = t.zRF - 0.15 - t.zTFo, tonnePts = tonnePts }, Add)
	-- the sides, bustle included, flat-faced so the side kit can hang on them; room left outside for that kit
	local z0 = t.zTB - t.tRear
	r.side = M.Layer(v, req, { name = "side armour", group = "turret", U = t.zTFo - z0, W = t.tTop - y0, d = { -1, 0, 0 },
		frames = { { O = { xo, y0, z0 }, u = { 0, 0, 1 }, w = { 0, 1, 0 }, o = { 1, 0, 0 } }, { O = { -xo, y0, z0 }, u = { 0, 0, 1 }, w = { 0, 1, 0 }, o = { -1, 0, 0 } } },
		Lke = max(0, req.side - t.tTS), ce = req.heatSide or 0, shell = t.tTS, reachMax = t.half - xo - 0.43,
		tonnePts = tonnePts }, Add)
	-- the glacis: from just above its knuckle with the lower glacis up to just under the roof's front edge
	local g, k, gl = t.glacis, t.k, t.gl
	local c1 = gl * (g.h + t.tG)
	local c2 = (t.lowerG.h + t.tLG) / math.sqrt(0.5)
	local yb = (c1 - k * c2) / (1 + k) + 0.05
	local o, w = g.n, { 0, k / gl, -1 / gl }
	local cosg = k / gl
	local Ob = { 0, yb, (c1 - yb) / k }
	local depT = tan(rad(t.depression))
	r.glacis = M.Layer(v, req, { name = "glacis armour", group = "hull", U = t.lowerIn - 0.05, W = (t.roofOut - 0.12 - yb) / w[2], d = { 0, 0, -1 },
		frames = { { O = Ob, u = { 1, 0, 0 }, w = w, o = o }, { O = Ob, u = { -1, 0, 0 }, w = w, o = o } },
		-- it lies on the glacis: a lean would stand its lower edge off the front
		Lke = max(0, t.ke - t.tG / cosg), ce = t.ce, shell = t.tG / cosg, reachMax = 0.3, tonnePts = tonnePts,
		-- below the driver's sight of the ground ahead and the gun's line at full depression
		ok = function(corners)
			for _, p in ipairs(corners) do
				if p[3] > t.zRF and p[2] > t.sightY - t.sightY * (p[3] - t.zRF) / (7 - t.zRF) then return false end
				if p[2] > t.yTr - t.tube - depT * (p[3] - t.zTr) - 0.02 then return false end
			end
			return true
		end }, Add)
	local swing, cheekZ = 0, t.zTFo
	for _, f in ipairs({ r.cheek, r.side }) do for _, p in ipairs(f.corners) do swing = max(swing, sqrt(p[1] ^ 2 + (p[3] - t.zRing) ^ 2)) end end
	for _, p in ipairs(r.cheek.corners) do if abs(abs(p[1]) - xo) < 1e-3 and abs(p[2] - t.tTop) < 1e-3 then cheekZ = max(cheekZ, p[3]) end end
	r.tonnePts = tonnePts
	-- the lower glacis keeps the shell alone: below the glacis add-on and behind the tracks' approach, a known weak spot
	local lower = t.tLG / sqrt(0.5)
	r.weak = lower < t.ke and { string.format("lower glacis: the shell alone, %.0f mm in line of sight against %.0f mm needed", lower * 1000, t.ke * 1000) } or {}
	return r, swing, xo + r.side.reach, cheekZ
end

return M
