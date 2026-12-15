-- What a country bolts to the solved shell, each thing because of something its brief asks for: add-on armour for the
-- shot it expects, smoke where there is a face to carry it, and stores, sensors and weapons for how it fights.
local Kit = {}

local Parts = dofile("dev/tools/vehsolve/parts.lua")
local Mounts = dofile("dev/tools/vehsolve/mounts.lua")
local Layers = dofile("dev/tools/vehsolve/layers.lua")

local abs, cos, min, sin = math.abs, math.cos, math.min, math.sin
local P, Box, Bar = Parts.P, Parts.Box, Parts.Bar

-- smoke: a fan of single tubes on the round or bricked faces, otherwise a flat bank on each side
local function Smoke(c, fan)
	for _, s in ipairs({ -1, 1 }) do
		local face
		for _, p in ipairs(c.planes) do if p.n[1] * s > 0.9 and abs(p.n[3]) < 0.01 then face = p end end
		if face then
			local y = c.roof * 0.62
			local x = (face.h - face.n[2] * y) / abs(face.n[1])
			local z = c.coreBack + 0.28
			c.Add("smoke launcher base", "dark", { P(s, 0, 0, x + 0.06), P(-face.n[1], -face.n[2], 0, -face.h), P(0, 1, 0, y + 0.1),
				P(0, -1, 0, -(y - 0.14)), P(0, 0, 1, z + 0.55), P(0, 0, -1, -z) })
			for i = 0, fan and 4 or 3 do
				if fan then
					local a = 0.25 + i * 0.22
					local at = { s * (x + 0.03), y, z + 0.5 - i * 0.11 }
					c.Add("smoke tube", "dark", Bar(at, { at[1] + s * sin(a) * 0.3, y + 0.12, at[3] + cos(a) * 0.3 }, 0.045, 8))
				else
					for row = 0, 1 do
						local at = { s * (x + 0.1), y - 0.09 + row * 0.13, z + 0.03 + i * 0.12 }
						c.Add("smoke launcher", "dark", Bar(at, { at[1], at[2], at[3] + 0.09 }, 0.048, 8))
					end
				end
			end
		end
	end
end

-- a spot on the roof for something of radius r, searched from the back forward on the given side
local function Spot(c, side, r)
	for z = c.coreBack + r, c.front, 0.05 do
		for _, share in ipairs({ 0.62, 0.45, 0.28, 0.1 }) do
			local x = side * c.half * share
			if c.Free(x, z, r) then c.Take(x, z, r) return x, z end
		end
	end
end

local function Weapons(c)
	local problem, roof = c.problem, c.roof
	if problem.lasers then
		local x, z = Spot(c, 1, 0.2)
		if x then
			c.Add("laser warner post", "fitting", Bar({ x, roof, z }, { x, roof + 0.18, z }, 0.07, 8))
			c.Add("laser dazzler", "dark", Bar({ x, roof + 0.18, z }, { x, roof + 0.5, z }, 0.17, 12))
		end
	end
	if problem.rws then
		local x, z = Spot(c, -1, 0.22)
		if x then Mounts.Station(c.Add, x, roof, z) end
	elseif problem.mg and c.cupola then
		Mounts.Pintle(c.Add, c.cupola[1], roof, c.cupola[2] + 0.32)
	end
	if problem.missiles then
		-- guided missiles ride outside, where their backblast is nobody's problem
		local x, z = c.wide / 2, c.coreBack + 0.1
		c.Add("missile launcher arm", "dark", Box(x - 0.2, x + 0.08, roof * 0.45, roof * 0.7, z + 0.3, z + 0.7))
		c.Add("missile launcher", "fitting", Box(x + 0.06, x + 0.5, roof * 0.3, roof + 0.16, z, z + 1.35))
		for _, dx in ipairs({ 0.17, 0.39 }) do
			c.Add("missile tube", "dark", Bar({ x + dx, roof * 0.65 + 0.08, z + 1.35 }, { x + dx, roof * 0.65 + 0.08, z + 1.38 }, 0.09, 10))
		end
	end
end

local function Rear(c)
	local problem, roof, back, w = c.problem, c.roof, c.rear, c.bw
	local low = min(roof - 0.2, c.base + 0.22) -- above the underside where it has climbed to the back
	-- the bustle roof falls away behind the core: what stands on it stands that much lower
	local slope = math.rad(7)
	local function Top(z) return roof - math.tan(slope) * math.max(0, c.coreBack - z) end
	if problem.endurance then
		-- weeks in the field: a rack of rails all round the back for everything that will not fit inside
		for _, y in ipairs({ low, (low + roof) / 2, roof - 0.06 }) do
			c.Add("stowage rail", "dark", Bar({ -w - 0.22, y, back - 0.34 }, { w + 0.22, y, back - 0.34 }, 0.022, 6))
			for _, s in ipairs({ -1, 1 }) do
				c.Add("stowage rail", "dark", Bar({ s * (w + 0.22), y, back - 0.34 }, { s * (w + 0.22), y, back + 0.7 }, 0.022, 6))
				c.Add("rail stay", "dark", Bar({ s * (w - 0.1), y, back + 0.05 }, { s * (w + 0.22), y, back + 0.05 }, 0.018, 6))
				c.Add("rail stay", "dark", Bar({ s * (w - 0.2), y, back + 0.03 }, { s * (w - 0.2), y, back - 0.34 }, 0.018, 6))
			end
		end
		for x = -w - 0.22, w + 0.23, (2 * w + 0.44) / 6 do
			c.Add("rail post", "dark", Bar({ x, low, back - 0.34 }, { x, roof - 0.06, back - 0.34 }, 0.018, 6))
		end
	elseif problem.rail then
		-- it must fit a railway wagon: shut boxes hung close on the back, nothing wider than the shell
		for i = -1, 1 do
			c.Add("stowage box", "fitting", Box(i * w * 0.65 - w * 0.28, i * w * 0.65 + w * 0.28, low, roof - 0.06, back - 0.28, back + 0.01))
		end
	end
	if problem.rivers then
		local y = problem.rail and roof * 0.72 + 0.1 or roof * 0.5
		local z = back - (problem.rail and 0.12 or 0.48)
		c.Add("snorkel tube", "fitting", Bar({ -w - 0.1, y, z }, { w + 0.1, y, z }, 0.11, 10))
		for _, s in ipairs({ -0.6, 0.6 }) do
			c.Add("snorkel strap", "dark", Bar({ s * w, y, z }, { s * w, y, back + 0.02 }, 0.02, 6))
		end
	end
	if problem.escort and problem.heat > 0.4 then
		-- balls on chains under the overhang set off a rocket before it reaches the ring
		for x = -w + 0.06, w - 0.05, 0.15 do
			c.Add("chain", "dark", Bar({ x, low, back + 0.04 }, { x, low - 0.18, back + 0.04 }, 0.012, 5))
			c.Add("chain ball", "dark", Box(x - 0.04, x + 0.04, low - 0.25, low - 0.17, back, back + 0.08))
		end
	end
	if problem.people >= 0.8 and c.stored then
		-- rounds behind the crew: roof panels that blow off and let a fire go up, not forward
		for _, s in ipairs({ -1, 1 }) do
			local panel = Box(s * w * 0.5 - w * 0.3, s * w * 0.5 + w * 0.3, 0, roof + 1, back + 0.2, back + 0.75)
			local n = { 0, math.cos(slope), -math.sin(slope) }
			local on = n[2] * roof + n[3] * c.coreBack
			panel[3] = { n = n, h = on + 0.025 }
			panel[4] = { n = { 0, -n[2], -n[3] }, h = -on + 0.005 }
			c.Add("blow-off panel", "dark", panel)
		end
	end
	if problem.heat >= 0.9 and problem.arc >= 150 then
		local high = math.max(Top(back) - 0.04, low + 0.26) -- never so squat it stops being a cage
		for y = low, high, 0.11 do
			c.Add("turret slat", "dark", Bar({ -w - 0.2, y, back - 0.55 }, { w + 0.2, y, back - 0.55 }, 0.016, 6))
		end
		for _, x in ipairs({ -w * 0.55, 0, w * 0.55 }) do
			c.Add("slat post", "dark", Bar({ x, low, back - 0.55 }, { x, high, back - 0.55 }, 0.022, 6))
			c.Add("slat stay", "dark", Bar({ x * 0.4, high - 0.1, c.coreBack - 0.05 }, { x, high - 0.04, back - 0.55 }, 0.022, 6))
		end
	end
	for _, s in ipairs(c.rich and { -1, 1 } or { 1 }) do
		local x = s * (w - 0.16)
		local y = Top(back + 0.17)
		c.Add("antenna base", "dark", Bar({ x, y - 0.03, back + 0.17 }, { x, y + 0.09, back + 0.17 }, 0.05, 8))
		c.Add("antenna", "dark", Bar({ x, y + 0.09, back + 0.17 }, { x, y + 1.25, back + 0.17 }, 0.012, 6))
	end
end

--- Fits it all. c: the turret so far (see compose.lua). Returns the add-on armour chosen.
function Kit.Fit(c)
	local pack = Layers.Package(c.problem, c.skin)
	Smoke(c, c.round or pack.id:match("reactive") ~= nil)
	Weapons(c)
	Layers.Fit(c, pack.id)
	Rear(c)
	return pack.id, pack.weighs
end

return Kit
