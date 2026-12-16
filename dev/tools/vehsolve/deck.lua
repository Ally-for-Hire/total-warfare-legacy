-- What shows on the outside of a hull because of what was chosen for the inside and for the enemy.
local Deck = {}
local Parts = dofile("dev/tools/vehsolve/parts.lua")

local abs, ceil, cos, max, min, rad, sin, tan = math.abs, math.ceil, math.cos, math.max, math.min, math.rad, math.sin, math.tan
local Box, Bar = Parts.Box, Parts.Bar

local function Slats(add, y, x0, x1, z0, z1)
	for z = z0, z1 - 0.12, 0.19 do add("cooling grille", "dark", Box(x0, x1, y, y + 0.035, z, z + 0.11)) end
end

-- each kind of engine breathes its own way, and that is most of what the back of a tank looks like
function Deck.Engine(add, brief, plan)
	local w, back, sill, id, y = plan.wide / 2, plan.back, plan.sill, plan.engine.id, plan.rise
	local e0, e1 = plan.pack[1], plan.pack[2]
	local rw = w - math.tan(rad(brief.lean or 0)) * (y - sill) -- half width of the deck inside the leaning sides
	if plan.split then e1 = min(e1, plan.split - 0.42) end
	if plan.front then
		Slats(add, 0, 0.1, rw - 0.1, e0 + 0.12, min(e1 - 0.1, e0 + 0.3 + plan.hp / 900))
		add("exhaust", "dark", Box(w - 0.12, w + 0.07, sill * 0.85, sill * 0.35, e0 + 0.1, e0 + 0.35 + plan.hp / 1500))
	elseif id == "gas turbine" then
		for _, s in ipairs({ -1, 1 }) do Slats(add, y, s * (rw - 0.42) - 0.32, s * (rw - 0.42) + 0.32, e0 + 0.25, e1) end
		add("engine cover", "plate", Box(-rw + 0.82, rw - 0.82, y, y + 0.03, e0 + 0.25, e1))
		for h = sill * 0.9, sill * 0.15, 0.12 do add("exhaust louvre", "dark", Box(-w + 0.45, w - 0.45, h, h + 0.07, back - 0.07, back + 0.01)) end
	elseif id == "V12 diesel" then
		for _, s in ipairs({ -1, 1 }) do
			local x, z = s * rw * 0.48, e0 + 0.66
			add("fan cover", "plate", Bar({ x, y, z }, { x, y + 0.07, z }, min(0.44, rw * 0.38), 14))
			add("fan", "dark", Bar({ x, y + 0.07, z }, { x, y + 0.09, z }, min(0.33, rw * 0.28), 14))
			add("exhaust", "dark", Box(s * (w - 0.35) - 0.24, s * (w - 0.35) + 0.24, sill * 0.8, sill * 0.2, back - 0.1, back + 0.01))
		end
		Slats(add, y, -rw + 0.15, rw - 0.15, e0 + 1.2, e1)
	else
		-- the engine lies across, so it blows out of one side
		Slats(add, y, -rw + 0.1, rw - 0.1, e0 + 0.25, min(e1, e0 + 0.9))
		if e1 - e0 > 1.2 then add("engine cover", "plate", Box(-rw + 0.2, rw - 0.2, y, y + 0.03, e0 + 0.98, e1)) end
		add("side exhaust", "dark", Box(-w - 0.14, -w + 0.12, sill * 0.85, sill * 0.15, e0 + 0.2, e0 + 1.1))
	end
	for i = 1, plan.drums do
		local z = back - 0.3 - (i - 1) * 0.02
		local x0, x1 = i == 1 and -w + 0.15 or 0.1, i == 1 and (plan.drums == 1 and w - 0.15 or -0.1) or w - 0.15
		add("fuel drum", "fitting", Bar({ x0, -0.08, z }, { x1, -0.08, z }, 0.27, 12))
		for _, x in ipairs({ x0 + 0.15, x1 - 0.15 }) do add("drum bracket", "dark", Box(x - 0.04, x + 0.04, -0.2, -0.1, z, back + 0.02)) end
	end
	if brief.soft >= 0.5 then
		-- a log carried to jam under the tracks when it bogs, and flaps against the mud thrown up
		add("unditching log", "dark", Bar({ -w + 0.1, sill + 0.02, back - 0.14 }, { w - 0.1, sill + 0.02, back - 0.14 }, 0.15, 8))
		for _, s in ipairs({ -1, 1 }) do
			add("mud flap", "dark", Box(s * (w - plan.track / 2) - plan.track / 2, s * (w - plan.track / 2) + plan.track / 2, sill - 0.4, sill + 0.02, back - 0.03, back + 0.01))
		end
	end
	-- fuel and stores out on the fenders when the load is long and the money is not
	if brief.range >= 600 and brief.money < 0.8 then
		for _, s in ipairs({ -1, 1 }) do
			for i = 0, 2 do
				local z = (plan.front and plan.back + 0.2 or e1 + 0.2) + i * 0.62
				if z + 0.54 < plan.roofFront then add("fender tank", "fitting", Box(s * (rw - 0.1) - 0.16, s * (rw - 0.1) + 0.16, 0, 0.16, z, z + 0.54)) end
			end
		end
	end
end

--- The front plate and flanks answer the same enemy as the turret does, and with the same armour.
function Deck.Enemy(add, brief, plan, pack, nose)
	local w, zr, sill, back = plan.wide / 2, plan.roofFront, plan.sill, plan.back
	local lay = math.atan((nose - zr) / max(0.05, -sill - plan.fall))
	local n = { 0, sin(lay), cos(lay) }
	local rw = w - math.tan(rad(brief.lean or 0)) * -sill
	local run = (-sill) / max(0.2, cos(rad(plan.angle))) -- length of the front plate down its slope
	-- a slab lying on the front plate, from share a to share b down it
	local function OnPlate(x0, x1, a, b, proud, name, paint)
		local plate = 1 - min(0.16, -sill * 0.3) / (-sill - plan.fall) -- the share of the slope the plate covers before the beak
		a, b = a * plate, b * plate
		local za, ya, zb, yb = zr + (nose - zr) * a, -plan.fall + (sill + plan.fall) * a, zr + (nose - zr) * b, -plan.fall + (sill + plan.fall) * b
		add(name, paint, Parts.Prism({ { za, ya }, { zb, yb }, { zb + n[3] * proud, yb + n[2] * proud }, { za + n[3] * proud, ya + n[2] * proud } }, x0, x1))
	end
	local reactive = pack:match("reactive") ~= nil
	if reactive then
		local rows = max(1, math.floor(run / 0.3))
		for i = 0, rows - 1 do
			for x = -rw + 0.08, rw - 0.34, 0.31 do OnPlate(x, x + 0.27, (i + 0.1) / rows, (i + 0.9) / rows, 0.09, "reactive brick", "plate") end
		end
	elseif pack ~= "" and pack ~= "no add-on armour" then
		for _, s in ipairs({ -1, 1 }) do OnPlate(min(s * 0.12, s * (rw - 0.05)), max(s * 0.12, s * (rw - 0.05)), 0.08, 0.8, 0.12, "glacis module", "armour") end
	end
	if not brief.roads and brief.heat >= 0.4 then
		local from, to = back - 0.05, zr + (nose - zr) * 0.5
		local panels = max(4, ceil((to - from) / 0.8))
		local step = (to - from) / panels
		local thick = pack:match("wedge") or pack:match("arrowhead") or pack:match("composite")
		local low = sill - plan.d * (brief.heat >= 0.8 and 0.7 or 0.5)
		local k0, k1 = back + 0.75, zr + (nose - zr) * 0.5 - 0.75 -- where the track turns up round the end wheels
		local function Bottom(z)
			if z < k0 then return low + (k0 - z) / (k0 - from) * (sill - 0.04 - low) end
			if z > k1 then return low + (z - k1) / (to - k1) * (sill - 0.04 - low) end
			return low
		end
		for _, s in ipairs({ -1, 1 }) do
			for i = 0, panels - 1 do
				local front = i >= panels - 3
				local out = brief.rail and 0.03 or (front and thick and 0.16 or 0.06)
				local z0, z1 = from + i * step + 0.012, from + (i + 1) * step - 0.012
				local outline = { { z0, sill + 0.12 }, { z1, sill + 0.12 }, { z1, Bottom(z1) } }
				for _, kink in ipairs({ k1, k0 }) do if kink > z0 and kink < z1 then outline[#outline + 1] = { kink, low } end end
				outline[#outline + 1] = { z0, Bottom(z0) }
				local panel = Parts.Prism(outline, min(s * (w - 0.02), s * (w + out)), max(s * (w - 0.02), s * (w + out)))
				-- a shoulder that sheds what lands on it, and a foot tucked in so it rides over what it brushes
				panel[#panel + 1] = Parts.P(s * 0.5, 0.866, 0, 0.5 * (w + out) + 0.866 * (sill - 0.02))
				if low < sill - 0.25 then panel[#panel + 1] = Parts.P(s * 0.866, -0.5, 0, 0.866 * (w + out) - 0.5 * (low + 0.14)) end
				add("skirt plate", "plate", panel)
				if front and reactive then
					add("skirt brick", "plate", Box(min(s * w, s * (w + 0.13)), max(s * w, s * (w + 0.13)), sill - 0.18, sill + 0.1, z0 + 0.09, z1 - 0.09))
				end
			end
		end
	end
	if brief.heat >= 0.9 and brief.arc and brief.arc >= 150 then
		-- shot from behind too: bars that crush a rocket's fuse, round the engine
		for y = sill, -0.05, 0.14 do
			add("slat bar", "dark", Bar({ -w - 0.2, y, back - 0.28 }, { w + 0.2, y, back - 0.28 }, 0.018, 6))
			for _, s in ipairs({ -1, 1 }) do add("slat bar", "dark", Bar({ s * (w + 0.2), y, back - 0.28 }, { s * (w + 0.2), y, back + 1.6 }, 0.018, 6)) end
		end
		for _, s in ipairs({ -1, 1 }) do
			for _, z in ipairs({ back - 0.28, back + 0.6, back + 1.6 }) do
				add("slat post", "dark", Bar({ s * (w + 0.2), sill, z }, { s * (w + 0.2), -0.05, z }, 0.025, 6))
				add("slat stay", "dark", Bar({ s * (w - 0.4), -0.12, max(back + 0.05, z) }, { s * (w + 0.2), -0.12, z }, 0.025, 6))
			end
		end
	end
	if brief.rivers then
		add("splash board", "dark", Box(-w + 0.45, w - 0.45, -plan.fall - 0.04, -plan.fall + 0.14, zr - 0.04, zr + 0.02))
		-- air for the engine and a way out for its gases, both taken above the water
		local x, z = -w + 0.45, plan.pack[1] + 0.25
		add("intake trunk", "fitting", Box(x - 0.2, x + 0.2, 0, 0.55, z - 0.18, z + 0.18))
		add("raised exhaust", "dark", Bar({ -x, -0.1, plan.back - 0.12 }, { -x, 0.5, plan.back - 0.12 }, 0.12, 10))
		add("exhaust elbow", "dark", Box(-x - 0.1, -x + 0.1, -0.2, 0, plan.back - 0.14, plan.back + 0.02))
	end
end

return Deck
