-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Detail for each running gear and medium (see sv_detail.lua for the kit and the dispatcher): guards, skirts, add-on
-- armour and stowage on ground vehicles; cab and load fittings on trucks; glass, intakes, nozzles and stores on aircraft;
-- wheelhouse, mast and rails on boats.
TW = TW or {}
local Detail = TW.Detail or {}
TW.Detail = Detail

local abs, floor, max, min = math.abs, math.floor, math.max, math.min

function Detail.Gear(kit)
	local concept, rand = kit.concept, kit.rand
	local s, m, hull = concept.support, concept.mission, kit.body
	local z0, z1 = kit.Ends(hull)
	local radius = s.kind == "tracks" and (s.clearance + 10) or s.clearance
	if s.kind == "tracks" then
		local outer = s.span / 2
		local top = s.ground + max(30, min(40, radius * 1.55))
		local from, to = max(z0, s.z - s.contact / 2 - 22), min(z1, s.z + s.contact / 2 + 22)
		for _, side in ipairs({ -1, 1 }) do
			-- fenders over the track, and mud flaps at both ends
			kit.Box(side * (outer - s.width - 2), top, from, side * (outer + 1.5), top + 1.2, to, "paint")
			kit.Box(side * (outer - s.width), top - 11, to, side * (outer + 1), top + 1, to + 1.2, "rubber")
			kit.Box(side * (outer - s.width), top - 11, from - 1.2, side * (outer + 1), top + 1, from, "rubber")
			-- skirt plates, hung with a gap between each: layered side armour
			if m.protect.side >= 18 then
				local panels = max(4, floor((to - from) / 36))
				local step = (to - from) / panels
				for i = 0, panels - 1 do
					local a = from + i * step
					local drop = (i == 0 or i == panels - 1) and 9 or 13 + (m.protect.side > 45 and 3 or 0)
					kit.Box(side * (outer + 1.6), top - drop, a + 0.9, side * (outer + 3.2), top - 0.6, a + step - 0.9, "hatch")
					kit.Box(side * (outer + 3.2), top - 4, a + step / 2 - 2, side * (outer + 3.8), top - 2.6, a + step / 2 + 2, "metal")
				end
			end
			-- stowage along the fender: bins, cans and tools
			local z = from + 4
			while z < to - 18 do
				local long, kind = 12 + rand() * 22, rand()
				local x0, x1 = side * (outer - s.width * 0.8), side * (outer - 1)
				if kind < 0.45 then
					kit.Box(x0, top + 1.2, z, x1, top + 7 + rand() * 3, min(to - 4, z + long), "hatch")
					kit.Box(x1, top + 5, z + 3, x1 + side * 0.5, top + 6, z + 6, "metal")
				elseif kind < 0.6 then
					for i = 0, 2 do kit.Box(x1 - side * 8, top + 1.2, z + i * 7, x1, top + 12, z + i * 7 + 5.5, "paint") end
				elseif kind < 0.78 then
					kit.Box(x1 - side * 4, top + 1.2, z, x1 - side * 2.6, top + 2.6, z + long, "wood")
					kit.Box(x1 - side * 4.6, top + 1.2, z + long, x1 - side * 2, top + 2.2, z + long + 7, "metal")
				end
				z = z + long + 6
			end
		end
	else
		local width = s.width
		local axles, step = s.axles, s.axles > 1 and s.contact / (s.axles - 1) or 0
		local tyre = s.clearance / 0.95
		for i = 0, axles - 1 do
			local z = s.z - s.contact / 2 + i * step
			for _, side in ipairs({ -1, 1 }) do
				local inner, outer = side * (s.span / 2 - width), side * (s.span / 2 + 1.5)
				local top = s.ground + tyre * 2 + 2
				kit.Box(inner, top, z - tyre * 0.7, outer, top + 1.6, z + tyre * 0.7, "hatch")
				kit.Box(inner, top - 8, z + tyre * 0.7, outer, top + 1.6, z + tyre * 0.7 + 4, "hatch")
				kit.Box(inner, top - 8, z - tyre * 0.7 - 4, outer, top + 1.6, z - tyre * 0.7, "hatch")
				kit.Box(inner, top - 17, z - tyre - 4, outer, top - 8, z - tyre - 2.8, "rubber")
			end
		end
		-- lockers between the wheels
		for i = 0, axles - 2 do
			local a = s.z - s.contact / 2 + i * step + tyre + 6
			local b = a + step - 2 * tyre - 12
			if b - a > 10 then
				for _, side in ipairs({ -1, 1 }) do
					local x = side * kit.Side(hull, 20, (a + b) / 2)
					kit.Box(x - side * 2, 6, a, x + side * 6, 24, b, "hatch")
					kit.Box(x + side * 6, 17, (a + b) / 2 - 3, x + side * 6.6, 19, (a + b) / 2 + 3, "metal")
				end
			end
		end
	end
	-- add-on armour bricks on the glacis of a heavily armoured one that chose them
	if m.protect.front >= 120 and rand() < 0.6 then
		for z = z1 - 34, z1 - 10, 12 do
			local y = kit.Roof(hull, z + 5)
			local _, _, half = TW.Views.At(hull, z + 5)
			for x = -half * 0.75, half * 0.75 - 10, 12 do kit.Box(x, y - 1, z, x + 10.5, y + 3, z + 10, "hatch") end
		end
	end
	-- an unditching log or a rolled tarpaulin across the stern
	if rand() < 0.6 then
		local y = kit.Roof(hull, z0 + 4) - 8
		local _, _, half = TW.Views.At(hull, z0 + 2)
		local log = rand() < 0.5
		kit.Round("x", -half * 0.8, half * 0.8, y, z0 - 5, log and 4.5 or 5.5, log and "wood" or "canvas")
		for _, x in ipairs({ -half * 0.5, half * 0.5 }) do kit.Box(x - 1, y - 6, z0 - 11, x + 1, y + 6, z0, "metal") end
	end
end

function Detail.Truck(kit)
	local concept, rand = kit.concept, kit.rand
	local cab, load, m, s = kit.cab or kit.body, kit.load, concept.mission, concept.support
	local z0, z1 = kit.Ends(cab)
	local y = kit.Roof(cab, z1 - 8)
	local _, _, half = TW.Views.At(cab, z1 - 3)
	kit.Box(-half * 0.82, y - 17, z1 - 0.6, -2, y - 4, z1 + 0.8, "glass")
	kit.Box(2, y - 17, z1 - 0.6, half * 0.82, y - 4, z1 + 0.8, "glass")
	for _, side in ipairs({ -1, 1 }) do
		local zm = z1 - 20
		local x = side * kit.Side(cab, y - 10, zm)
		kit.Box(x - side * 1, y - 16, zm - 9, x + side * 0.7, y - 4, zm + 9, "glass")
		kit.Box(x, y - 12, z1 - 4, x + side * 9, y - 11, z1 - 3, "metal")
		kit.Box(x + side * 8, y - 18, z1 - 5, x + side * 10, y - 6, z1 - 2, "metal")
		kit.Round("z", z1, z1 + 3, side * half * 0.65, 6, 3.4, "light")
		kit.Box(x - side * 4, -14, zm - 8, x + side * 3, -12, zm + 8, "metal")
	end
	kit.Box(-half - 3, -6, z1 - 1, half + 3, 3, z1 + 5, "metal")
	kit.Round("y", y - 20, y + 14, half * 0.75, z0 - 4, 3, "metal")
	if load then
		local a, b = kit.Ends(load)
		if m.soft == "bed" or m.soft == "box" then
			for z = a + 6, b - 6, (b - a - 12) / 4 do
				local top = kit.Roof(load, z)
				local _, _, w = TW.Views.At(load, z)
				kit.Box(-w * 0.9, top - 0.6, z - 1, w * 0.9, top + 1, z + 1, m.soft == "bed" and "wood" or "hatch")
				for _, side in ipairs({ -1, 1 }) do
					local x = side * kit.Side(load, top * 0.4, z)
					kit.Box(x - side * 0.5, 1, z - 1, x + side * 1.4, top - 4, z + 1, "hatch")
				end
			end
		else
			for _, z in ipairs({ a + (b - a) * 0.3, a + (b - a) * 0.7 }) do
				local top = kit.Roof(load, z)
				kit.Round("y", top - 2, top + 3, 0, z, 9, "metal", 10)
			end
		end
	end
	local z = s.z - s.contact * 0.25
	for _, side in ipairs({ -1, 1 }) do
		kit.Round("z", z - 16, z + 16, side * (s.span / 2 - 8), -12, 9, "metal", 12)
	end
	if rand() < 0.7 then kit.Round("z", z0 - 12, z0 - 3, 0, 20, 17, "rubber", 14) end
end

function Detail.Boat(kit)
	local hull, rand = kit.body, kit.rand
	local z0, z1 = kit.Ends(hull)
	local long = z1 - z0
	local za, zb = z0 + long * 0.28, z0 + long * 0.52
	local deck = kit.Roof(hull, (za + zb) / 2)
	local _, _, half = TW.Views.At(hull, (za + zb) / 2)
	local w = half * 0.62
	kit.Box(-w, deck - 1, za, w, deck + 30, zb, "paint")
	kit.Box(-w * 0.92, deck + 30, za + 3, w * 0.92, deck + 33, zb - 4, "hatch")
	kit.Box(-w * 0.9, deck + 17, zb, w * 0.9, deck + 27, zb + 0.8, "glass")
	for _, side in ipairs({ -1, 1 }) do
		kit.Box(side * w, deck + 17, za + 6, side * (w + 0.8), deck + 27, zb - 3, "glass")
		-- railing along the deck edge
		local last
		for z = z0 + 6, z0 + long * 0.82, long / 12 do
			local x, y = side * (kit.Side(hull, kit.Roof(hull, z) - 1, z) - 2), kit.Roof(hull, z)
			kit.Box(x - 0.6, y, z - 0.6, x + 0.6, y + 16, z + 0.6, "metal")
			if last then
				kit.Box(min(x, last.x), min(y, last.y) + 15, last.z, max(x, last.x) + 0.8, min(y, last.y) + 16, z, "metal")
			end
			last = { x = x, y = y, z = z }
		end
		kit.Round("z", za - 22, za - 4, side * w * 0.7, deck + 5, 5, "light", 10)
		kit.Round("z", z0 - 5, z0 + 2, side * half * 0.4, kit.Roof(hull, z0 + 2) * 0.45, 5, "metal", 10)
	end
	local zm = za + (zb - za) * 0.3
	kit.Round("y", deck + 33, deck + 70, 0, zm, 1.8, "metal")
	kit.Box(-14, deck + 56, zm - 1, 14, deck + 58, zm + 1, "metal")
	kit.Box(-9, deck + 70, zm - 2, 9, deck + 73, zm + 2, "hatch")
	kit.Antenna(kit, -w * 0.6, deck + 33, za + 6)
	if rand() < 0.7 then kit.Antenna(kit, w * 0.6, deck + 33, za + 6) end
	local zb2 = z0 + long * 0.9
	for _, side in ipairs({ -1, 1 }) do kit.Round("y", kit.Roof(hull, zb2) - 1, kit.Roof(hull, zb2) + 5, side * 5, zb2, 2, "metal") end
end
