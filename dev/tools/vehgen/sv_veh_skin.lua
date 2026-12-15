-- The solids of the armour surfaces sv_veh_armour.lua decides: the turret from its plan, and the add-ons laid on it and
-- on the glacis. Replaces the one-recipe turret of sv_veh_form.lua. Pure Lua.
TW = TW or {}
local Form = TW.VehForm
local Armour = TW.VehArmour

local abs, floor, max, min, rad, sqrt, tan = math.abs, math.floor, math.max, math.min, math.rad, math.sqrt, math.tan
local KIND, Put, Slab, Rect, Section = Form.KIND, Form.Put, Form.Slab, Form.Rect, Form.Section
local Clip = Armour.Clip
local Solid = TW.VehSolid

local function Ready(poly) return #poly >= 3 and poly or nil end
-- a side outline { z, y } cut to the stretch of length one piece covers
local function Between(side, z0, z1) return Clip(Clip(side, 1, 0, z1), -1, 0, -z0) end

function KIND.turret(g, p, w)
	local d, t, m = g.d, g.turret, w.mantlet
	local y0, y1 = t.base, t.roof
	local plan = Armour.Plan(d, g, w)
	t.plan = plan
	local h = t.halfW
	local waist = y0 + (y1 - y0) * 0.38
	local lean = w.turretLean
	local topHalf = h - (y1 - waist) * tan(rad(lean))
	local section = Section({ { h - 0.1, y0 }, { h, waist }, { topHalf, y1 } })
	if d.kit.cast then section = Section({ { h - 0.14, y0 }, { h, waist }, { h * 0.92, waist + (y1 - waist) * 0.55 }, { topHalf, y1 } }) end
	t.section = section
	-- behind the slot
	local rear = Ready(Clip(plan, 0, 1, t.slotZ))
	if rear then Put(g, p, { side = Rect(t.back, y0, t.slotZ, y1), front = section, top = rear }, "turret") end
	local cheek = { { t.slotZ, y0 }, p.side[2], p.side[3], p.side[4], p.side[5], { t.slotZ, y1 } }
	for _, s in ipairs({ 1, -1 }) do
		local top = Clip(Clip(plan, 0, -1, -t.slotZ), -s, 0, -m)
		-- the front section on this side of the slot
		local half = Clip(section, -s, 0, -m)
		if Ready(top) and Ready(half) then Put(g, p, { side = cheek, front = half, top = top }, "turret") end
	end
	-- the lips under and over the slot
	Slab(g, p, -m, m, "turret", { { t.slotZ, y0 }, p.side[2], { t.Face(t.slotLo), t.slotLo }, { t.slotZ, t.slotLo } })
	Slab(g, p, -m, m, "turret", { { t.slotZ, t.slotHi }, { t.Face(t.slotHi), t.slotHi }, p.side[5], { t.slotZ, y1 } })
end

-- The outside faces of a part that look the way asked: what a bolt-on can really stand on. A face buried against another
-- piece of the same part is not outside.
local function Surfaces(g, name, wanted)
	local out = {}
	for _, s in ipairs(g.solids) do
		if s.part.name == name then
			for _, f in ipairs(s.faces) do
				if wanted(f.n) then
					local loop, c = {}, { 0, 0, 0 }
					for i, index in ipairs(f.loop) do
						loop[i] = s.v[index]
						for a = 1, 3 do c[a] = c[a] + s.v[index][a] / #f.loop end
					end
					local probe = { c[1] + f.n[1] * 0.01, c[2] + f.n[2] * 0.01, c[3] + f.n[3] * 0.01 }
					local buried = false
					for _, o in ipairs(g.solids) do
						if o ~= s and o.part.name == name and Solid.Contains(o, probe) then buried = true break end
					end
					if not buried then out[#out + 1] = { n = f.n, loop = loop, c = c } end
				end
			end
		end
	end
	return out
end

local function Keep(g, p, solid, paint)
	if not solid then return false end
	solid.part, solid.paint = p, paint
	for _, o in ipairs(g.solids) do
		if o.part ~= p and Solid.Depth(solid, o, 0.012) > 0.012 then return false end
	end
	g.solids[#g.solids + 1] = solid
	return true
end

-- tiles a face with one size of brick: across is level, up runs up the slope; only whole bricks that stay on the face
local function Tile(g, p, face, bw, bh, thick)
	local n = face.n
	local ux, uz = n[3], -n[1]
	local len = sqrt(ux * ux + uz * uz)
	if len < 1e-4 then ux, uz, len = 1, 0, 1 end
	local u = { ux / len, 0, uz / len }
	local v = { n[2] * u[3] - n[3] * u[2], n[3] * u[1] - n[1] * u[3], n[1] * u[2] - n[2] * u[1] }
	local flat, u0, u1, v0, v1 = {}, 99, -99, 99, -99
	for i, q in ipairs(face.loop) do
		local a, b = 0, 0
		for k = 1, 3 do a, b = a + (q[k] - face.c[k]) * u[k], b + (q[k] - face.c[k]) * v[k] end
		flat[i] = { a, b }
		u0, u1, v0, v1 = min(u0, a), max(u1, a), min(v0, b), max(v1, b)
	end
	local function On(a, b) -- inside the face outline, which is convex
		local sign
		for i = 1, #flat do
			local q, r = flat[i], flat[i % #flat + 1]
			local side = (r[1] - q[1]) * (b - q[2]) - (r[2] - q[2]) * (a - q[1])
			if abs(side) > 1e-6 then
				if sign and (side > 0) ~= sign then return false end
				sign = side > 0
			end
		end
		return true
	end
	local cols, rows = floor((u1 - u0) / bw), floor((v1 - v0) / bh)
	for c = 0, cols - 1 do
		for r = 0, rows - 1 do
			local a = u0 + (u1 - u0 - cols * bw) / 2 + c * bw
			local b = v0 + (v1 - v0 - rows * bh) / 2 + r * bh
			local corners = { { a + 0.012, b + 0.012 }, { a + bw - 0.012, b + 0.012 }, { a + bw - 0.012, b + bh - 0.012 }, { a + 0.012, b + bh - 0.012 } }
			if On(corners[1][1], corners[1][2]) and On(corners[2][1], corners[2][2]) and On(corners[3][1], corners[3][2]) and On(corners[4][1], corners[4][2]) then
				local points = {}
				for i, q in ipairs(corners) do
					local base, top = {}, {}
					for k = 1, 3 do
						base[k] = face.c[k] + u[k] * q[1] + v[k] * q[2]
						top[k] = base[k] + n[k] * thick
					end
					points[i], points[i + 4] = base, top
				end
				Keep(g, p, Solid.Hull(points), "hatch")
			end
		end
	end
end

local function FacingOut(n) return n[3] > 0.45 and abs(n[1]) > 0.15 end

-- wedge modules: a spaced shell raised from each cheek face itself to a ridge level with the gun
function KIND.wedge(g, p, w)
	local t = g.turret
	for _, s in ipairs({ 1, -1 }) do
		local best, width = nil, 0.2
		for _, face in ipairs(Surfaces(g, "turret", FacingOut)) do
			local x0, x1 = 99, -99
			for _, q in ipairs(face.loop) do x0, x1 = min(x0, q[1] * s), max(x1, q[1] * s) end
			if x0 > 0 and x1 - x0 > width then best, width = face, x1 - x0 end
		end
		if best then
			local n, points, x0, x1 = best.n, {}, 99, -99
			for _, q in ipairs(best.loop) do
				points[#points + 1] = q
				x0, x1 = min(x0, q[1] * s), max(x1, q[1] * s)
			end
			-- the ridge: well ahead of the face beside the gun, running back into the flank
			local mid = t.trunnionY
			local function Ridge(x, reach)
				local z = best.c[3] - (n[1] * (s * x - best.c[1]) + n[2] * (mid - best.c[2])) / n[3]
				return { s * x, mid, z + reach }
			end
			points[#points + 1] = Ridge(x0 + 0.02, p.reach)
			points[#points + 1] = Ridge(x1, p.reach * 0.2)
			Keep(g, p, Solid.Hull(points), "turret")
		end
	end
end

-- reactive bricks: the same small box laid over whatever real surface faces the threat
function KIND.era(g, p)
	local d = g.d
	for _, face in ipairs(Surfaces(g, "sponson", function(n) return n[3] > 0.2 and n[2] > 0.5 end)) do Tile(g, p, face, 0.36, 0.32, 0.08) end
	if not d.manned or d.kit.wedge or d.casemate then return end
	for _, face in ipairs(Surfaces(g, "turret", FacingOut)) do Tile(g, p, face, 0.24, 0.2, 0.08) end
end
