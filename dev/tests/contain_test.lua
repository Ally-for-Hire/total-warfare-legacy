-- Every turret box is inside the turret's armour (the owner: "the ammo is ticking out the side"): the coaxial
-- gun's belt box and a weapon station's belt box stay under the roof, inside the walls and behind the front plate, each
-- less the thinnest plate, across the whole box. Checked here against the turret's own sections, not Chassis.Housed.
return function(check, root)
	local saved = TW
	TW = { Print = function() end }
	local files, read = file, file and file.Read
	file = file or {}
	file.Read = read or function() return nil end
	local made, crc, pack, json, count = util, util and util.CRC, util and util.Compress, util and util.TableToJSON, table.Count
	util = util or {}
	util.CRC = crc or function(text) return tostring(#text) end
	util.Compress = pack or function(text) return text end
	util.TableToJSON = json or function() return "{}" end
	table.Count = count or function(t)
		local n = 0
		for _ in pairs(t) do n = n + 1 end
		return n
	end
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sh_marks", "sv_plates", "sv_slabs", "sv_look", "sv_kit",
		"sv_rounds_table", "sv_rounds", "sv_fit_table", "sv_fit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer",
		"sv_pack", "sv_foundry" }) do
		dofile(root .. "lua/tw/" .. name .. ".lua")
	end
	local chassis, styleValue, wall, FRONT_IN = TW.Chassis, TW.Style, 2, 4
	-- how far the box pokes through the turret's armour at its worst point (0 when inside); its centre and half extents
	-- in the generator's frame (x across, y up, z along)
	local function Poke(shape, c, h)
		local worst = 0
		worst = math.max(worst, c.z + h.z - (shape.T.zf - FRONT_IN))
		for at = c.z - h.z, c.z + h.z, math.max(0.5, h.z / 4) do
			local sec = styleValue.SectionAt(shape.tur, at)
			if not sec then return math.huge end
			worst = math.max(worst, c.y + h.y - (sec[5] - wall))
			for _, y in ipairs({ c.y - h.y, c.y, c.y + h.y }) do
				local half = styleValue.TurretHalf(sec, math.max(sec[4], math.min(sec[5], y)))
				if not half then return math.huge end
				worst = math.max(worst, math.abs(c.x) + h.x - (half - wall))
			end
		end
		return worst
	end
	local styles = { blufor = { Schools = { "slab", "heavy" }, Bias = "protection", Tier = 3 },
		opfor = { Schools = { "front", "arrow" }, Bias = "mobility", Tier = 2 } }
	for id, style in pairs(TW.Foundry.STYLES) do styles[id] = style end
	local boxes, outside, first, guns, gunsOut, gunFirst = 0, 0, nil, 0, 0, nil
	local mains, mainsOut, mainFirst, muzzlesIn, muzzleFirst = 0, 0, nil, 0, nil
	for id, style in pairs(styles) do
		for _, class in ipairs({ "tank", "ifv", "apc", "aa", "supply" }) do
			-- the library draws a fresh seed every load (Foundry.Salt): four near seeds and eight spread ones, which hold a
			-- rotary cannon too tall for its turret and a pointed turret nose
			for seed = 1, 12 do
				local recipe = { Class = class, Seed = seed <= 4 and 7919 * seed + #id or 104723 * seed + 7919 + #id, Tier = style.Tier, Schools = style.Schools, Bias = style.Bias, Form = style.Form }
				local design = TW.Foundry.Design(recipe)
				local shape = styleValue.Shape(design, recipe.Tier)
				local bodies = TW.Plates.Mesh(shape)
				local spec = chassis.Spec(shape, design.wheels, recipe.Tier, TW.Layout.Parts(design, shape), design.class, bodies)
				local arm = spec.armament or {}
				-- read where each box ends up in the finished dupe, after Fit.Settle has moved parts clear of each other
				local dupe = chassis.Dupe(spec, TW.Slabs.PropSpecs(TW.Slabs.Pack(TW.Slabs.Build(bodies))))
				local function Placed(caliber)
					for _, e in pairs(dupe.Entities) do
						local data = e.Class == "acf_gun" and e.ACF_UserData
						if data and data.Weapon.Data.Caliber == caliber and data.Crates then return dupe.Entities[data.Crates[1]].PhysicsObjects[0].Pos end
					end
				end
				local found = {}
				if arm.coax then found[#found + 1] = { "coax", arm.coax.crate, 7.62 / 25.4 * chassis.GUNS.apc.case * 1.02, Placed(7.62) } end
				if arm.crate and arm.crate.onGun and not arm.crate.autoload then
					found[#found + 1] = { "belt", arm.crate, arm.caliber / 25.4 * chassis.GUNS[class].case * 1.02, Placed(arm.caliber) }
				end
				for _, box in ipairs(found) do
					local crate, wide, pos = box[2], box[3], box[4]
					local at = { x = pos.x, y = pos.z, z = pos.y } -- the dupe's frame back to the generator's
					local poke = Poke(shape, at, { x = crate.along * crate.length / 2, y = crate.high * wide / 2, z = crate.across * wide / 2 })
					boxes = boxes + 1
					if poke > 0.05 then
						outside = outside + 1
						first = first or string.format("%s %s seed %d %s box %.1f in through the armour", id, class, recipe.Seed, box[1], poke)
					end
				end
				-- each gun's breech: the rear 30% of its body (its model's hull), and for the main gun never past its origin
				-- (a rotary cannon's body is mostly barrels), as the contain bench reads it
				for _, e in pairs(dupe.Entities) do
					local data = e.Class == "acf_gun" and e.ACF_UserData
					local caliber = data and data.Weapon.Data.Caliber
					local coax = caliber == 7.62 and chassis.COAX.classes[class]
					if coax or (data and caliber == arm.caliber) then
						local lo, hi = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
						for _, convex in ipairs(TW.Fit.Convexes(e) or {}) do
							for k = 1, 3 do lo[k], hi[k] = math.min(lo[k], convex.lo[k]), math.max(hi[k], convex.hi[k]) end
						end
						local back = 0.3 * (hi[2] - lo[2])
						if not coax then back = math.min(back, e.PhysicsObjects[0].Pos.y - lo[2]) end
						local poke = Poke(shape, { x = (lo[1] + hi[1]) / 2, y = (lo[3] + hi[3]) / 2, z = lo[2] + back / 2 },
							{ x = (hi[1] - lo[1]) / 2, y = (hi[3] - lo[3]) / 2, z = back / 2 })
						if coax then
							guns = guns + 1
							-- its muzzle out past the turret (ACF starts a shot at the muzzle when nothing outside the
							-- vehicle is in the way, and the shot then meets the vehicle's own plates)
							local scale = caliber / chassis.GUNS.apc.base
							local o = e.PhysicsObjects[0].Pos
							local x, y, z = o.x, o.z, o.y + chassis.GUNS.apc.muzzle * scale
							local sec = styleValue.SectionAt(shape.tur, z)
							local half = sec and y >= sec[4] and y <= sec[5] and styleValue.TurretHalf(sec, y)
							if half and half > math.abs(x) then
								muzzlesIn = muzzlesIn + 1
								muzzleFirst = muzzleFirst or string.format("%s %s seed %d coax muzzle inside the turret", id, class, recipe.Seed)
							end
						else
							mains = mains + 1
						end
						if poke > 0.05 then
							local note = string.format("%s %s seed %d %s breech %.1f in through the armour", id, class, recipe.Seed, coax and "coax" or "main", poke)
							if coax then gunsOut, gunFirst = gunsOut + 1, gunFirst or note else mainsOut, mainFirst = mainsOut + 1, mainFirst or note end
						end
					end
				end
			end
		end
	end
	TW, file, util, table.Count = saved, files, made, count
	if file then file.Read = read end
	if util then util.CRC, util.Compress, util.TableToJSON = crc, pack, json end
	check(boxes >= 60, "contain: the turret boxes are built (" .. boxes .. ")")
	check(outside == 0, "contain: every turret box is inside the turret's armour (" .. outside .. " of " .. boxes .. " outside"
		.. (first and ("; first: " .. first) or "") .. ")")
	check(guns >= 30, "contain: the coaxial guns are built (" .. guns .. ")")
	check(gunsOut == 0, "contain: every coaxial gun's breech is inside the turret's armour (" .. gunsOut .. " of " .. guns .. " outside"
		.. (gunFirst and ("; first: " .. gunFirst) or "") .. ")")
	check(muzzlesIn == 0, "contain: every coaxial gun's muzzle is out past the turret (" .. muzzlesIn .. " inside"
		.. (muzzleFirst and ("; first: " .. muzzleFirst) or "") .. ")")
	check(mains >= 90, "contain: the main guns are built (" .. mains .. ")")
	check(mainsOut == 0, "contain: every main gun's breech is inside the turret's armour (" .. mainsOut .. " of " .. mains .. " outside"
		.. (mainFirst and ("; first: " .. mainFirst) or "") .. ")")
end
