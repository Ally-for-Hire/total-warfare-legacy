-- Pack (lua/tw/sv_pack.lua): where a vehicle's parts go. Sizes against values worked out by hand from the catalogue, the
-- facing map, the sweep against random elevations, first-fit placement, then whole designs: legal under an overlap test
-- written here (not Pack.Check), every part placed, fuel and rounds as asked, the same answer twice, and the search against
-- a brute-force one. TW_PACK_REPORT=1 prints a table per school and level.
return function(check, root)
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack" }) do
		local module = name:gsub("^sv_", "")
		module = module:sub(1, 1):upper() .. module:sub(2)
		if not TW[module] or (module == "Toolkit" and not TW.Toolkit.engines) then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local pack, kit, designer, form = TW.Pack, TW.Toolkit, TW.Designer, TW.Form
	local abs, max, min = math.abs, math.max, math.min
	local function Near(a, b, tolerance) return type(a) == "number" and type(b) == "number" and abs(a - b) <= (tolerance or 1e-6) end
	local function Find(list, id)
		for _, entry in ipairs(list) do if entry.id == id then return entry end end
	end

	-- Sizes -----------------------------------------------------------------------------------------------------------
	local cannon = Find(kit.guns, "Cannon")
	local round = pack.Round(cannon, 140)
	-- 95 cm * 140 / 100 / 2.54 = 52.3622 in; 140 * 1.33 / 25.4 = 7.3307 in
	check(Near(round.length, 52.36220472, 1e-6) and Near(round.diameter, 7.330708661, 1e-6), "pack: a 140 mm Cannon round is 52.362 by 7.331 inches")
	local size, rounds = pack.BoxCrate(round, 2, 3, 4)
	check(Near(size[1], 104.72440945, 1e-6) and Near(size[2], 21.992125984, 1e-6) and Near(size[3], 29.322834646, 1e-6) and rounds == 24,
		"pack: a 2 x 3 x 4 Box crate is 2 round lengths by 3 and 4 diameters and holds 24")
	local one, many = pack.CassetteCrate(round, 1, 3, 2)
	check(Near(one[1], 52.36220472) and Near(one[2], 5 * 7.330708661, 1e-6) and Near(one[3], 4 * 7.330708661, 1e-6) and many == 14,
		"pack: a one stack 3 x 2 cassette is 5 by 4 diameters and holds 20 - 6 = 14")
	local two, more = pack.CassetteCrate(round, 2, 3, 2)
	check(Near(two[2], 7 * 7.330708661, 1e-6) and Near(two[3], 6 * 7.330708661, 1e-6) and more == 36, "pack: a two stack 3 x 2 cassette is 7 by 6 diameters and holds 42 - 6 = 36")
	check(pack.CrateLegal({ 192, 96, 96 }) and not pack.CrateLegal({ 192.5, 10, 10 }) and not pack.CrateLegal({ 10, 96.5, 10 }) and not pack.CrateLegal({ 10, 10, 97 }),
		"pack: ACF's crate limits are 192 along the rounds and 96 across")
	local auto = pack.Autoloader(round)
	-- caliber ceil(140 * 1.33) = 187 mm; length ceil(133) = 133 cm; scale (133 / 2.54, 187 / 25.4, 187 / 25.4) over the model's reference size
	local sx, sy = 133 / 2.54 / 43.233333587646, 187 / 25.4 / 7.2349619865417
	check(auto.caliber == 187 and auto.length == 133, "pack: the smallest autoloader for a 140 mm round is 187 mm by 133 cm, got " .. auto.caliber .. " by " .. auto.length)
	check(Near(auto.lo[1], -23.05 * sx) and Near(auto.size[1], 44.1 * sx) and Near(auto.lo[2], -6.72 * sy) and Near(auto.size[2], 13.45 * sy)
		and Near(auto.lo[3], -5.15 * sy) and Near(auto.size[3], 11.45 * sy), "pack: the autoloader's model scales by length over its reference on x and by calibre on y and z")
	local small = pack.Autoloader(pack.Round(cannon, 20))
	check(small.caliber == kit.globals.MinAutoloaderCaliber, "pack: an autoloader is never smaller than ACF's least caliber")
	check(pack.Autoloader({ caseMm = 300, lengthCm = 100 }) == nil and pack.Autoloader({ caseMm = 100, lengthCm = 201 }) == nil, "pack: a round past the autoloader's limits has none")
	check(Near(auto.mass, math.pi * sy ^ 2 * sx * 250, 1e-9), "pack: an autoloader weighs pi * scale.y ^ 2 * scale.x * 250 as ACF sets it, got " .. auto.mass)
	-- a full-length 120 mm AP round: 114 cm, 70.8 of propellant (59 * 1.2) and 43.2 of projectile; radius 6 cm, the case 1.33 wide
	-- filled to 0.75 of its extra area: 9.469 kg of propellant at 0.75 g/cm3 and 32.422 kg of steel at 7.9 g/cm3 times 0.84
	local area = math.pi * (120 * 0.0393701 * 2.54 / 2) ^ 2
	local cart = area * (1 + (1.33 ^ 2 - 1) * 0.75) * 70.8 * 0.75 / 1000 + area * 43.2 * 7.9 / 1000 * 0.84
	check(Near(pack.CartKg(cannon, 120, pack.Round(cannon, 120).length), cart, 1e-9) and Near(cart, 41.89, 0.01),
		"pack: a full-length 120 mm AP cartridge weighs 41.89 kg as ACF reckons it, got " .. pack.CartKg(cannon, 120, pack.Round(cannon, 120).length))
	local ringDrive, trunnionDrive = Find(kit.turret.drives, "Horizontal"), Find(kit.turret.drives, "Vertical")
	check(pack.DriveMass(ringDrive, 70) == 207.1 and pack.DriveMass(trunnionDrive, 4) == 22.6 and pack.DriveMass(ringDrive, 2) == 11.2,
		"pack: a drive weighs max(Mass * size / Base, 5) ^ 1.5: a 70 ring 207.1 kg, a 4 trunnion 22.6, a 2 ring at the floor 11.2")
	-- a 20 inch cube whose faces each need 1 inch: its slabs fill the cube less the inner one, each inner corner 1 / 1.001 in
	-- from the faces (Slabs.ForBody pulls it 0.001 toward the outer corner)
	local cubeFaces = {}
	for _, axis in ipairs({ "x", "y", "z" }) do
		local u, v = axis == "x" and "y" or "x", axis == "z" and "y" or "z"
		for _, sign in ipairs({ -1, 1 }) do
			local corners = {}
			for i, uv in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
				corners[i] = { [axis] = 10 * sign, [u] = 10 * uv[1], [v] = 10 * uv[2] }
			end
			cubeFaces[#cubeFaces + 1] = { normal = { x = 0, y = 0, z = 0, [axis] = sign }, corners = corners, role = "side", need = 1 }
		end
	end
	local cubeKg = pack.SlabKg({ faces = cubeFaces }, "hull")
	check(Near(cubeKg, pack.ArmourKg(20 ^ 3 - (20 - 2 / 1.001) ^ 3), 1e-6) and cubeFaces[1].thickness == nil,
		"pack: a cube shell's slabs weigh its 2166 cubic inches of RHA and the shell is left as it was, got " .. cubeKg)
	local inch = { front = 25.4, rear = 25.4, side = 25.4, top = 25.4, belly = 25.4 }
	check(Near(pack.BoxSlabKg({ min = { x = -9, y = 0, z = 0 }, max = { x = 9, y = 18, z = 18 } }, inch), pack.ArmourKg(20 ^ 3 - 18 ^ 3), 1e-6),
		"pack: an 18 inch box under an inch of armour on every face takes the slabs of a 20 inch cube less the box, 2168 cubic inches")
	local engine = Find(kit.engines, "4.0-V12")
	local box = pack.Gearbox(engine)
	local scale = TW.Chassis.GearboxScale(engine)
	local cvt = Find(kit.gearboxes, "CVT-T")
	check(box.scale == scale and scale >= 1 and scale <= kit.globals.GearboxMaxSize, "pack: the gearbox scale is the chassis's, " .. scale)
	check(Near(box.size[2], 23.2 * scale) and Near(box.lo[1], -4 * scale) and Near(box.size[3], 8.27 * scale) and box.mass == math.floor(65 * scale ^ 3 + 0.5),
		"pack: the CVT-T's box and mass scale by the gearbox scale (cubed for mass)")
	check(Near(box.ports.input.pos[1], 8 * scale) and Near(box.ports.input.pos[3], 3.2 * scale) and box.ports.input.dir[1] == 1
		and Near(box.ports.left.pos[2], -8 * scale) and box.ports.left.dir[2] == -1 and Near(box.ports.right.pos[2], 8 * scale) and box.ports.right.dir[2] == 1,
		"pack: the gearbox's input is at 8 s ahead pointing +x, its outputs at -8 s and +8 s pointing -y and +y")
	local gun = pack.GunBox(cannon, 140)
	check(Near(gun.scale, 1.4) and Near(gun.size[1], 216.75 * 1.4) and Near(gun.lo[3], -7.12 * 1.4) and Near(gun.breech[1], -58.9363 * (14 / 17), 1e-4)
		and gun.breech[2] == 0, "pack: a 140 mm Cannon is its model scaled by 1.4 with the breech at -58.9363 * (14 / 17)")
	local port = pack.EnginePort(engine)
	local trans = pack.EnginePort(Find(kit.engines, "Turbine-Small-Trans"))
	check(port.dir[1] == -1 and Near(port.pos[1], -18.09) and trans.dir[2] == -1 and trans.pos[1] == 0 and trans.pos[2] == 0 and trans.pos[3] == 0,
		"pack: a normal engine's port is at its shaft pointing -x; a transaxial one's at its origin pointing -y")

	-- The facing map ---------------------------------------------------------------------------------------------------
	local expect = { front = { -2, 3, 1 }, left = { -1, 3, -2 }, rear = { 2, 3, -1 }, right = { 1, 3, 2 } }
	for _, facing in ipairs(pack.FACINGS) do
		local x, y, z = pack.Facing(facing, 1, 2, 3)
		check(x == expect[facing][1] and y == expect[facing][2] and z == expect[facing][3], "pack: facing " .. facing .. " maps (1, 2, 3) to " .. table.concat(expect[facing], ", "))
	end
	-- local +x is where the model looks and +y is 90 degrees counter-clockwise of it, seen from above
	for _, facing in ipairs(pack.FACINGS) do
		local fx, _, fz = pack.Facing(facing, 1, 0, 0)
		local lx, _, lz = pack.Facing(facing, 0, 1, 0)
		-- x across (right), z forward: a counter-clockwise quarter turn from above takes (x, z) to (-z, x)
		check(lx == -fz and lz == fx, "pack: facing " .. facing .. " turns +y counter-clockwise from +x seen from above")
	end
	local placed = pack.BoxAt({ -2, -3, -1 }, { 10, 4, 6 }, "rear", { x = 100, y = 50, z = 20 })
	-- rear: x = ly, z = -lx, y = lz: lo (-2, -3, -1) -> (-3, -1, 2); hi (8, 1, 5) -> (1, 5, -8)
	check(placed.min.x == 97 and placed.max.x == 101 and placed.min.y == 49 and placed.max.y == 55 and placed.min.z == 12 and placed.max.z == 22,
		"pack: a box faced rear maps its corners and moves to the origin")

	-- Sweep ------------------------------------------------------------------------------------------------------------
	local rand = TW.Style.Rng(4242)
	local source = pack.NewBox(-9, -9, -60, 9, 9, 150)
	local pivot = { y = 2, z = -20 }
	local coarse = pack.Sweep(source, pivot, 10, 20)
	local missed = 0
	for _ = 1, 1000 do
		local angle = math.rad(-10 + rand() * 30)
		local px, py, pz = (rand() * 2 - 1) * 9, source.min.y + rand() * 18, source.min.z + rand() * 210
		local corners = { { source.min.y, source.min.z }, { source.max.y, source.min.z }, { source.min.y, source.max.z }, { source.max.y, source.max.z } }
		corners[#corners + 1] = { py, pz }
		for _, c in ipairs(corners) do
			local r, s = c[2] - pivot.z, c[1] - pivot.y
			local z2, y2 = pivot.z + r * math.cos(angle) - s * math.sin(angle), pivot.y + r * math.sin(angle) + s * math.cos(angle)
			local inside = false
			for _, b in ipairs(coarse) do
				if y2 >= b.min.y - 1e-9 and y2 <= b.max.y + 1e-9 and z2 >= b.min.z - 1e-9 and z2 <= b.max.z + 1e-9 and px >= b.min.x and px <= b.max.x then inside = true break end
			end
			if not inside then missed = missed + 1 end
		end
	end
	check(missed == 0, "pack: every point of the source box at 1000 random elevations lies inside a swept box (" .. missed .. " missed)")
	local fine = pack.Sweep(source, pivot, 10, 20, { segment = 0.5, step = 0.1 })
	-- the area (x is constant) of the union of boxes in the y-z plane, on a raster of 0.25 inch cells
	local function Area(boxes)
		local cells = {}
		for _, b in ipairs(boxes) do
			for iy = math.floor(b.min.y * 4 + 0.5), math.floor(b.max.y * 4 - 0.5) do
				for iz = math.floor(b.min.z * 4 + 0.5), math.floor(b.max.z * 4 - 0.5) do cells[iy * 100000 + iz] = true end
			end
		end
		local n = 0
		for _ in pairs(cells) do n = n + 1 end
		return n / 16
	end
	local ratio = Area(coarse) / Area(fine)
	check(ratio >= 1 - 1e-9 and ratio <= 1.25, string.format("pack: the swept boxes' area is under 1.25 times a fine reference's (%.3f)", ratio))
	check(#coarse == math.ceil(210 / 8) and Near(coarse[1].min.z, source.min.z - 0, 3) and Near(coarse[#coarse].max.z, source.max.z, 6), "pack: the box is cut into slices of at most 8 inches")
	local still = pack.Sweep(source, pivot, 0, 0, { segment = 1000, step = 2.5 })
	check(#still == 1 and Near(still[1].min.y, -9) and Near(still[1].max.z, 150), "pack: with no arc the sweep is the box")

	-- Spot ------------------------------------------------------------------------------------------------------------
	local region = pack.NewBox(-50, 0, -50, 50, 40, 50)
	local free = pack.Spot({ x = 10, y = 10, z = 10 }, {}, { region = region, prefer = { x = 0, y = 20, z = 0 }, gap = 1 })
	check(free and free.x == 0 and free.y == 20 and free.z == 0, "pack: a free place is the preferred point")
	local blocker = pack.NewBox(-6, 14, -6, 6, 26, 6)
	local moved = pack.Spot({ x = 10, y = 10, z = 10 }, { blocker }, { region = region, prefer = { x = 0, y = 20, z = 0 }, gap = 1 })
	check(moved and not pack.Near(pack.NewBox(moved.x - 5, moved.y - 5, moved.z - 5, moved.x + 5, moved.y + 5, moved.z + 5), blocker, 1), "pack: a place keeps the gap to every obstacle")
	local nearest = math.huge
	for dx = -16, 16, 2 do
		for dy = -16, 16, 2 do
			for dz = -16, 16, 2 do
				local c = pack.NewBox(dx - 5, 20 + dy - 5, dz - 5, dx + 5, 20 + dy + 5, dz + 5)
				if not pack.Near(c, blocker, 1) then nearest = min(nearest, dx * dx + dy * dy + dz * dz) end
			end
		end
	end
	check(moved and Near((moved.x) ^ 2 + (moved.y - 20) ^ 2 + moved.z ^ 2, nearest), "pack: the first-fit place is the nearest on the grid (" .. tostring(nearest) .. ")")
	local tight = pack.Spot({ x = 10, y = 10, z = 10 }, { pack.NewBox(-60, -1, -60, 60, 50, 60) }, { region = region, prefer = { x = 0, y = 20, z = 0 } })
	check(tight == nil, "pack: no place is nil")
	local envelope = pack.NewBox(-5, 10, -5, 5, 30, 5)
	local roomy = pack.Spot({ x = 4, y = 4, z = 4 }, { pack.NewBox(-3, 14, -3, 3, 26, 3) }, { region = region, envelope = envelope, prefer = { x = 0, y = 20, z = 0 }, gap = 0 })
	check(roomy and pack.Inside(pack.NewBox(roomy.x - 2, roomy.y - 2, roomy.z - 2, roomy.x + 2, roomy.y + 2, roomy.z + 2), envelope), "pack: a part that fits inside the envelope stays inside it")
	local grown, by = pack.Spot({ x = 10, y = 10, z = 10 }, { pack.NewBox(-3, 14, -3, 3, 26, 3) }, { region = region, envelope = envelope, prefer = { x = 0, y = 20, z = 0 }, gap = 0 })
	check(grown and by and by > 0, "pack: when the envelope has no place it is enlarged by the least amount (" .. tostring(by) .. ")")

	-- Engine and gearbox links ----------------------------------------------------------------------------------------
	local function vectorAngle(a, b)
		local la, lb = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2), math.sqrt(b[1] ^ 2 + b[2] ^ 2 + b[3] ^ 2)
		if la < 1e-9 or lb < 1e-9 then return 0 end
		return math.deg(math.acos(max(-1, min(1, (a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (la * lb)))))
	end
	local function worldPort(part, port)
		local px, py, pz = pack.Facing(part.facing, port.pos[1], port.pos[2], port.pos[3])
		local dx, dy, dz = pack.Facing(part.facing, port.dir[1], port.dir[2], port.dir[3])
		return { pos = { part.origin.x + px, part.origin.y + py, part.origin.z + pz }, dir = { dx, dy, dz } }
	end
	local function linkAngle(engine, gearbox, theKit)
		local out, into = worldPort(engine, theKit.enginePort), worldPort(gearbox, theKit.gearbox.ports.input)
		local forward = { into.pos[1] - out.pos[1], into.pos[2] - out.pos[2], into.pos[3] - out.pos[3] }
		local back = { -forward[1], -forward[2], -forward[3] }
		return max(vectorAngle(back, into.dir), vectorAngle(forward, out.dir))
	end
	local function partNamed(parts, name)
		for _, part in ipairs(parts) do if part.name == name then return part end end
	end
	local normalEngine, transEngine
	for _, entry in ipairs(kit.engines) do
		if entry.size_in and (entry.trans or entry.type == "GenericDiesel") then
			if entry.trans and not transEngine then transEngine = entry end
			if not entry.trans and not normalEngine then normalEngine = entry end
		end
	end
	check(normalEngine and transEngine, "pack: the catalogue has a normal diesel and a transaxial engine")
	for _, spec in ipairs({ { "protected", "rear" }, { "frontengine", "front" } }) do
		for _, entry in ipairs({ normalEngine, transEngine }) do
			local choice = designer.Choose({ school = spec[1], level = 1, seed = 4, vary = 0 })
			local theKit = pack.Parts(choice, { entry = entry, count = 1, kw = entry.peak_kw })
			local hull = theKit and pack.Layout(theKit, pack.FrontVariants(theKit)[1], {})
			local engine, gearbox = hull and partNamed(hull.parts, "engine"), hull and partNamed(hull.parts, "gearbox")
			check(engine and gearbox and linkAngle(engine, gearbox, theKit) < 0.01,
				string.format("pack: the %s engine %s at the %s links to the gearbox at 0 degrees (got %s)", entry.trans and "transaxial" or "normal", entry.id, spec[2],
					engine and gearbox and tostring(linkAngle(engine, gearbox, theKit)) or "no layout"))
		end
	end

	-- Designs ---------------------------------------------------------------------------------------------------------
	local schools = { "protected", "compact", "frontengine", "fast", "unmanned", "acf" }
	local briefCount = tonumber(os.getenv("TW_PACK_BRIEFS")) or 100
	local briefs = {}
	local seed = 1
	while #briefs < briefCount do
		for _, school in ipairs(schools) do
			for level = 0, 2 do
				if #briefs < briefCount then briefs[#briefs + 1] = { school = school, level = level, seed = seed, vary = seed % 5 == 0 and 0 or 0.35 } end
			end
		end
		seed = seed + 1
	end
	local function overlaps(a, b)
		return min(a.max.x, b.max.x) - max(a.min.x, b.min.x) > 1e-6 and min(a.max.y, b.max.y) - max(a.min.y, b.min.y) > 1e-6
			and min(a.max.z, b.max.z) - max(a.min.z, b.min.z) > 1e-6
	end
	local function insideWrap(body, box)
		for _, x in ipairs({ box.min.x, box.max.x }) do
			for _, y in ipairs({ box.min.y, box.max.y }) do
				for _, z in ipairs({ box.min.z, box.max.z }) do
					for _, face in ipairs(body.faces) do
						local c, n = face.corners[1], face.normal
						if (x - c.x) * n.x + (y - c.y) * n.y + (z - c.z) * n.z > 1e-4 then return false end
					end
				end
			end
		end
		return true
	end
	-- every corner of a part's box inside the wrap of its mount or the other wrap (parts other than the gun, whose barrel leaves the armour)
	local function outsideWraps(design, tolerance)
		for _, part in ipairs(design.parts) do
			if part.kind ~= "gun" then
				local box = part.box
				for _, x in ipairs({ box.min.x, box.max.x }) do
					for _, y in ipairs({ box.min.y, box.max.y }) do
						for _, z in ipairs({ box.min.z, box.max.z }) do
							local inside = false
							for _, body in ipairs({ design.hull.wrap, design.turret.wrap }) do
								local ok = true
								for _, face in ipairs(body.faces) do
									local c, n = face.corners[1], face.normal
									if (x - c.x) * n.x + (y - c.y) * n.y + (z - c.z) * n.z > tolerance then ok = false break end
								end
								if ok then inside = true break end
							end
							if not inside then return part.name end
						end
					end
				end
			end
		end
		return nil
	end
	do
		local design = pack.Design(designer.Choose({ school = "acf", level = 0, seed = 51369, vary = 0.35, room = 0 }), { seed = 51369 })
		local outside = design and outsideWraps(design, 1e-3)
		check(design and not outside, "pack: acf level 0 seed 51369: every part's corners are inside a wrap (outside: " .. tostring(outside) .. ")")
		local hard = 0
		for _, problem in ipairs(design and design.problems or {}) do if not problem.warn then hard = hard + 1 end end
		check(design and (outside == nil) == (hard == 0), "pack: acf level 0 seed 51369: Pack.Check agrees with the wrap test")
	end
	local function missingPart(design)
		local names = { "gun", "engine", "gearbox", "driver", "gyro", "ringMotor", "gunMotor", "gunner", "commander" }
		local school = designer.SCHOOLS[design.choice.school]
		if design.choice.loading == "auto" then names[#names + 1], names[#names + 2] = "autoloader", "cassette" else names[#names + 1] = "loader" end
		if school.turret ~= "manned" then names[#names + 1] = "screen" end
		for _, name in ipairs(names) do
			if not design.byName[name] then return name end
		end
		local fuel, ammo = 0, 0
		for _, part in ipairs(design.parts) do
			if part.kind == "fuel" then fuel = fuel + 1 end
			if part.kind == "ammo" then ammo = ammo + 1 end
		end
		if fuel == 0 then return "fuel" end
		if ammo == 0 and design.choice.ammo.count > 0 then return "ammo" end
		return nil
	end
	local counts = { made = 0, none = 0, errors = 0, warnings = 0, overlap = 0, hullWrap = 0, turretWrap = 0, bothWraps = 0, missing = 0, fuel = 0, ammo = 0, unconverged = 0 }
	local failures, reasons, rules, byGroup, times = {}, {}, {}, {}, {}
	local function note(kind, brief, detail)
		counts[kind] = counts[kind] + 1
		if #failures < 12 then failures[#failures + 1] = string.format("%s: %s level %d seed %d %s", kind, brief.school, brief.level, brief.seed, detail or "") end
	end
	local designs = {}
	local started = os.clock()
	for index, brief in ipairs(briefs) do
		local choice = designer.Choose(brief)
		local before = os.clock()
		local design, why = pack.Design(choice, { seed = brief.seed })
		local spent = os.clock() - before
		times[#times + 1] = spent
		if not design then
			note("none", brief, tostring(why))
			reasons[tostring(why):sub(1, 90)] = (reasons[tostring(why):sub(1, 90)] or 0) + 1
		else
			counts.made = counts.made + 1
			designs[index] = design
			local group = byGroup[brief.school .. " " .. brief.level] or { times = {}, designs = {} }
			byGroup[brief.school .. " " .. brief.level] = group
			group.times[#group.times + 1] = spent
			group.designs[#group.designs + 1] = design
			if not design.converged then counts.unconverged = counts.unconverged + 1 end
			local errors = 0
			for _, problem in ipairs(design.problems) do
				rules[problem.rule .. (problem.warn and " (warning)" or "")] = (rules[problem.rule .. (problem.warn and " (warning)" or "")] or 0) + 1
				if not problem.warn then errors = errors + 1 end
			end
			if errors > 0 then note("errors", brief, design.problems[1].rule) end
			if missingPart(design) then note("missing", brief, missingPart(design)) end
			local parts = design.parts
			for first = 1, #parts do
				for second = first + 1, #parts do
					local a, b = parts[first], parts[second]
					local hit = false
					if a.mount == "gun" and b.mount == "gun" then
						hit = overlaps(a.box, b.box)
					else
						for _, boxA in ipairs(a.sweep or { a.box }) do
							for _, boxB in ipairs(b.sweep or { b.box }) do
								if overlaps(boxA, boxB) then hit = true end
							end
						end
					end
					if hit then note("overlap", brief, a.name .. " and " .. b.name) end
				end
			end
			for _, part in ipairs(parts) do
				if part.mount == "hull" and not insideWrap(design.hull.wrap, part.box) then note("hullWrap", brief, part.name) end
			end
			if outsideWraps(design, 1e-3) then note("bothWraps", brief, outsideWraps(design, 1e-3)) end
			for _, box in ipairs(design.turret.boxes) do
				if not insideWrap(design.turret.wrap, box) then note("turretWrap", brief, "a turret box") break end
			end
			if design.fuel.placed < design.fuel.asked - 1e-9 then note("fuel", brief) end
			if design.ammo.placed < design.ammo.asked - 1e-9 then note("ammo", brief) end
		end
	end
	local elapsed = os.clock() - started
	local function plural(count) return string.format("%d of %d", count, #briefs) end
	check(counts.none == 0, "pack: every brief gets a design (" .. plural(counts.none) .. " without; " .. table.concat(failures, "; ") .. ")")
	check(counts.errors == 0, "pack: every design's problems are only warnings (" .. plural(counts.errors) .. " with an error; " .. table.concat(failures, "; ") .. ")")
	check(counts.missing == 0, "pack: every part of the kit is placed (" .. plural(counts.missing) .. " missing one)")
	check(counts.overlap == 0, "pack: no two parts overlap under the test's own overlap check (" .. plural(counts.overlap) .. ")")
	check(counts.hullWrap == 0, "pack: every hull part's corners are inside the hull wrap's planes (" .. plural(counts.hullWrap) .. ")")
	check(counts.turretWrap == 0, "pack: every turret box's corners are inside the turret wrap's planes (" .. plural(counts.turretWrap) .. ")")
	check(counts.bothWraps == 0, "pack: every part's corners but the gun's are inside the wrap of its mount or the other (" .. plural(counts.bothWraps) .. ")")
	check(counts.fuel == 0 and counts.ammo == 0, "pack: fuel and rounds placed are at least what was asked (" .. counts.fuel .. " short of fuel, " .. counts.ammo .. " of rounds)")
	check(counts.made > 0, "pack: designs were made")
	-- a second run gives the same design (every fourth brief, to bound the time)
	local differing, rerun = 0, 0
	for index = 1, #briefs, 4 do
		local first = designs[index]
		if first then
			local second = pack.Design(designer.Choose(briefs[index]), { seed = briefs[index].seed })
			rerun = rerun + 1
			if not second or second.key ~= first.key or second.score.cost ~= first.score.cost or second.mass.total ~= first.mass.total then differing = differing + 1 end
		end
	end
	check(rerun > 0 and differing == 0, "pack: a second run of " .. rerun .. " briefs gives the same designs (" .. differing .. " differ)")

	-- A turret may be as tall as it must be and no taller: its armoured roof sits no higher than the highest thing it holds,
	-- plus the roof plate and the solver's part gap. The height needed is measured here from where the parts are, not from the
	-- solver's swept boxes or inner box: gun-mounted boxes (the gun only as far forward as the armour covers it) and the breech
	-- room turn about the trunnion through the brief's depression and elevation; everything else the turret holds stays still.
	local function RoofExcess(design)
		local turret, sheet = design.turret, design.sheet
		local pivot, arc = turret.pivot, design.choice.arc or sheet.arc
		local highest, holder = -math.huge, "nothing"
		local function Take(name, y) if y > highest then highest, holder = y, name end end
		local function Swung(name, box, front)
			local steps = math.ceil((arc.down + arc.up) * 4)
			for step = 0, steps do
				local angle = math.rad(-arc.down + (arc.down + arc.up) * step / steps) -- positive raises the muzzle
				for _, y in ipairs({ box.min.y, box.max.y }) do
					for _, z in ipairs({ box.min.z, min(box.max.z, front) }) do
						Take(name, pivot.y + (z - pivot.z) * math.sin(angle) + (y - pivot.y) * math.cos(angle))
					end
				end
			end
		end
		for _, part in ipairs(design.parts) do
			if part.mount == "gun" then
				Swung(part.name, part.box, part.kind == "gun" and part.origin.z + sheet.breechIn or math.huge)
			elseif part.mount == "turret" then
				Take(part.name, part.box.max.y)
			end
		end
		for _, void in ipairs(design.voids) do Swung(void.name, void.box, math.huge) end
		local roof = -math.huge
		for _, face in ipairs(turret.shell.faces) do for _, c in ipairs(face.corners) do roof = max(roof, c.y) end end
		return roof - (highest + turret.need.top / 25.4 + sheet.gap), holder
	end
	local measured, empty, worst, worstNote, planted, caught = 0, 0, 0, "none", 0, 0
	for index = 1, #briefs do
		local design = designs[index]
		if design and design.turret.shell then
			measured = measured + 1
			local excess, holder = RoofExcess(design)
			if excess > 1e-3 then
				empty = empty + 1
				if excess > worst then worst, worstNote = excess, string.format("%s level %d seed %d, above the %s", briefs[index].school, briefs[index].level, briefs[index].seed, holder) end
			end
			-- the same design with every top corner of its turret raised 2.5 in: the check must see each one
			local top, faces = -math.huge, {}
			for _, face in ipairs(design.turret.shell.faces) do for _, c in ipairs(face.corners) do top = max(top, c.y) end end
			local lift = 2.5
			for i, face in ipairs(design.turret.shell.faces) do
				local corners = {}
				for j, c in ipairs(face.corners) do corners[j] = { x = c.x, y = c.y > top - 1e-3 and c.y + lift or c.y, z = c.z } end
				faces[i] = { corners = corners }
			end
			local turret = setmetatable({ shell = { faces = faces } }, { __index = design.turret })
			planted = planted + 1
			if RoofExcess(setmetatable({ turret = turret }, { __index = design })) > 1e-3 then caught = caught + 1 end
		end
	end
	check(measured > 0 and measured == counts.made, "pack: every design has a turret shell to measure (" .. measured .. " of " .. counts.made .. ")")
	check(empty == 0, string.format("pack: no turret has empty height under its roof (%d do; worst %.1f in, %s)", empty, worst, worstNote))
	check(planted > 0 and caught == planted, "pack: a roof planted too high is caught (" .. caught .. " of " .. planted .. ")")

	-- The gun reaches the depression its brief asks for: laid that far down, no point of the barrel's underside is inside the
	-- hull's armour. The hull is read from its finished shell (the highest face above or below the point), not from the
	-- solver's own clearance figures.
	local function TopAt(faces, x, z)
		local top = -math.huge
		for _, face in ipairs(faces) do
			local corners = face.corners
			local a = corners[1]
			-- a fan of triangles: the height of the one the point lies over
			for i = 2, #corners - 1 do
				local b, c = corners[i], corners[i + 1]
				local det = (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
				if math.abs(det) > 1e-6 then
					local u = ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / det
					local v = ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / det
					if u >= -1e-6 and v >= -1e-6 and u + v <= 1 + 1e-6 then top = max(top, u * a.y + v * b.y + (1 - u - v) * c.y) end
				end
			end
		end
		return top
	end
	local function Fouls(design, degrees)
		local gun, pivot = design.byName.gun, design.turret.pivot
		local angle = math.rad(degrees)
		local sine, cosine = math.sin(angle), math.cos(angle)
		local from = design.turret.inner.max.z -- ahead of the turret's own inside: behind that the turret holds the gun
		for _, x in ipairs({ gun.box.min.x, (gun.box.min.x + gun.box.max.x) / 2, gun.box.max.x }) do
			for z = pivot.z, gun.box.max.z, 1 do
				local r, s = z - pivot.z, gun.box.min.y - pivot.y
				local atZ, atY = pivot.z + r * cosine + s * sine, pivot.y - r * sine + s * cosine
				if atZ > from and atY < TopAt(design.hull.shell.faces, x, atZ) - 0.1 then return true end
			end
		end
		return false
	end
	local short, fouled, worstShort, planted2 = 0, 0, 0, 0
	for index = 1, #briefs do
		local design = designs[index]
		if design and design.hull.shell then
			local asked = (design.choice.arc or design.sheet.arc).down
			if design.turret.arc.down < asked - 1e-6 then short, worstShort = short + 1, max(worstShort, asked - design.turret.arc.down) end
			if Fouls(design, asked) then fouled = fouled + 1 end
			if Fouls(design, 45) then planted2 = planted2 + 1 end
		end
	end
	check(short == 0, string.format("pack: every gun reaches the depression its brief asks for (%d do not; worst %.2f deg short)", short, worstShort))
	check(fouled == 0, string.format("pack: no barrel laid to the brief's depression is inside the hull's armour (%d are)", fouled))
	check(planted2 > 0, "pack: a barrel laid 45 degrees down is caught in the hull (" .. planted2 .. ")")

	-- Search against every arrangement ---------------------------------------------------------------------------------
	local gapBriefs, gaps = 0, {}
	for index, brief in ipairs(briefs) do
		local design = designs[index]
		if design and gapBriefs < 12 and (brief.school == "protected" or brief.school == "frontengine" or brief.school == "unmanned") and brief.level < 2 then
			local pick, others = designer.Engine(design.choice, design.guess, function(_, count) return count == 1 end)
			local kits = {}
			for _, candidate in ipairs({ pick, others[1], others[2], others[3] }) do
				local theKit = candidate and pack.Parts(design.choice, candidate)
				if theKit then kits[#kits + 1] = theKit end
			end
			local _, stats = pack.Best(kits, { exhaustive = true })
			if stats and stats.all and #stats.all > 0 then
				table.sort(stats.all)
				gapBriefs = gapBriefs + 1
				gaps[#gaps + 1] = (design.score.cost - stats.all[1]) / stats.all[1]
				check(design.score.cost >= stats.all[1] - 1e-6, string.format("pack: no arrangement is cheaper than the chosen one (%s %d: chosen %.1f, least %.1f)", brief.school, brief.level, design.score.cost, stats.all[1]))
				check(not design.score.runnerUp or design.score.runnerUp >= design.score.cost - 1e-9, "pack: the chosen design is the cheapest of those it wrapped")
			end
		end
	end
	check(gapBriefs >= 12, "pack: the search was compared with every arrangement on at least 12 briefs (" .. gapBriefs .. ")")
	table.sort(gaps)
	print(string.format("pack search gap over %d briefs: median %.4f, worst %.4f (share of the least wrapped cost)", #gaps, gaps[math.ceil(#gaps / 2)] or 0, gaps[#gaps] or 0))

	-- Slack -----------------------------------------------------------------------------------------------------------
	local slackBriefs, slackOk, seedOk, variety = 0, true, true, 0
	for index, brief in ipairs(briefs) do
		local design = designs[index]
		if design and slackBriefs < 8 and brief.school ~= "acf" and brief.school ~= "fast" and brief.school ~= "compact" and brief.level == 1 then
			slackBriefs = slackBriefs + 1
			local alike = pack.Design(design.choice, { seed = brief.seed + 100 })
			if not alike or alike.key ~= design.key then seedOk = false end
			local keys = {}
			for drawn = 1, 4 do
				local loose = pack.Design(design.choice, { seed = drawn, slack = 0.05 })
				if not loose or loose.score.cost > design.score.cost * 1.05 + 1e-6 then slackOk = false end
				if loose then keys[loose.key] = true end
			end
			for _ in pairs(keys) do variety = variety + 1 end
		end
	end
	check(slackBriefs > 0 and seedOk, "pack: with no slack the seed changes nothing")
	check(slackBriefs > 0 and slackOk, "pack: with slack every result is within the slack of the best")

	-- Report ----------------------------------------------------------------------------------------------------------
	local function median(list)
		local sorted = {}
		for _, value in ipairs(list) do sorted[#sorted + 1] = value end
		table.sort(sorted)
		return sorted[math.ceil(#sorted / 2)] or 0
	end
	if os.getenv("TW_PACK_REPORT") == "1" then
		print(string.format("pack briefs: %d, designs %d, without %d, with an error %d, unconverged %d, %.1f s in total", #briefs, counts.made, counts.none, counts.errors, counts.unconverged, elapsed))
		for rule, count in pairs(rules) do print("  problems " .. rule .. ": " .. count) end
		for reason, count in pairs(reasons) do print("  no design: " .. reason .. " x" .. count) end
		print(string.format("pack search: slack variety %d keys over %d briefs", variety, slackBriefs))
		for _, school in ipairs(schools) do
			for level = 0, 2 do
				local group = byGroup[school .. " " .. level]
				if group then
					local design = group.designs[1]
					local worst = 0
					for _, value in ipairs(group.times) do worst = max(worst, value) end
					local inner, turret = design.hull.inner, design.turret.inner
					local angles = {}
					for _, angle in ipairs(design.links.wheels) do angles[#angles + 1] = string.format("%.0f", angle) end
					local byRule = {}
					for _, problem in ipairs(design.problems) do byRule[#byRule + 1] = problem.rule .. (problem.warn and "(w)" or "") end
					print(string.format("%s L%d: hull %.0f x %.0f x %.0f, turret %.0f x %.0f x %.0f, ring %d trunnion %d, armour %.0f+%.0f kg, total %.1f t, fill %.2f/%.2f, depression %.2f, reload %s, engine link %.1f, wheel links %s, problems %s, time median %.0f ms worst %.0f ms, key %s",
						school, level, inner.max.z - inner.min.z, inner.max.x - inner.min.x, inner.max.y - inner.min.y, turret.max.x - turret.min.x, turret.max.z - turret.min.z, turret.max.y - turret.min.y,
						design.turret.ring.size, design.turret.trunnion.size, design.mass.hull, design.mass.turretArmour, design.mass.total / 1000, design.fill.hull, design.fill.turret,
						design.turret.arc.down, design.reload.manual and string.format("manual %.2f", design.reload.manual) or string.format("auto %.2f", design.reload.auto or 0), design.links.engine,
						table.concat(angles, "/"), #byRule > 0 and table.concat(byRule, ",") or "none", median(group.times) * 1000, worst * 1000, design.key))
				end
			end
		end
	end
	-- Balance weighs each shell's armour where its slabs are, not at the middle of the volume it wraps: a 440 mm front plate
	-- and 55 mm sides put the hull's armour well forward (dev/docs/REALISM.md; realism audit found tanks ~20 in nose-heavy).
	do
		local choice = designer.Choose(TW.Foundry and TW.Foundry.Brief({ Class = "tank", Seed = 1001, Tier = 2 })
			or { school = "protected", level = 1, seed = 1001, room = 0, vary = 1 })
		local design = choice and pack.Design(choice, { seed = 1001 })
		local hullAt = design and pack.ArmourCentroid and pack.ArmourCentroid(design.hull.shell, "hull")
		local turretAt = design and pack.ArmourCentroid and pack.ArmourCentroid(design.turret.shell, "turret")
		check(hullAt ~= nil and turretAt ~= nil, "pack: Pack.ArmourCentroid gives the centre of a shell's armour slabs")
		-- The frontal arc: every level shot within 30 degrees of the turret's front, and 15 of the hull's, meets the design's
		-- kinetic requirement in line of sight on every face it sees (dev/tools/realism/vehicle.lua's sweep).
		if design then
			local ke = design.choice.need.ke
			for _, case in ipairs({ { "turret", 30 }, { "hull", 15 } }) do
				local worst = math.huge
				for _, face in ipairs(design[case[1]].shell.faces) do
					local mm = (face.thickness or face.need) * 25.4
					for shot = -case[2], case[2], 1 do
						local c = face.normal.x * math.sin(math.rad(shot)) + face.normal.z * math.cos(math.rad(shot))
						if c > 1e-3 then worst = min(worst, mm / c) end
					end
				end
				check(worst >= ke * 0.98, string.format("pack: no shot within %d degrees of the %s's front meets under %d mm (worst %.0f mm)", case[2], case[1], ke, worst))
			end
		end
		if hullAt and turretAt then
			local inner = design.hull.inner
			check(hullAt.z > (inner.min.z + inner.max.z) / 2, string.format("pack: the hull's armour centre (z %.1f) is forward of the hull's middle (z %.1f) when the front plate is the thickest",
				hullAt.z, (inner.min.z + inner.max.z) / 2))
			local weight, moment = 0, 0
			local function Add(mass, z) weight, moment = weight + mass, moment + mass * z end
			for _, part in ipairs(design.parts) do Add(part.mass, (part.box.min.z + part.box.max.z) / 2) end
			Add(design.mass.hull, hullAt.z)
			Add(design.mass.turretArmour, turretAt.z)
			Add(design.turret.ring.mass, design.turret.ring.pos.z)
			Add(design.turret.trunnion.mass, design.turret.trunnion.pos.z)
			local first, last = math.huge, -math.huge
			for _, wheel in ipairs(design.wheels) do Add(100, wheel.z) first, last = min(first, wheel.z), max(last, wheel.z) end -- sv_pack.lua WHEEL_MASS
			Add(TW.Chassis.PLATE_MASS_MAX, (inner.min.z + inner.max.z) / 2)
			-- Track and suspension steel: real running gear is 15-21% of a tank's weight (M1A2 ~9.2 t of 62), the physics
			-- wheels are 100 kg each, so the rest is real ACF armour, one closed body a side round the track run.
			local bodies = design.trackArmour or {}
			check(#bodies == 2, string.format("pack: a tank has track steel on each side (%d bodies)", #bodies))
			local trackKg = 0
			for _, body in ipairs(bodies) do
				local kg, at = pack.SlabKg(body, body.name), pack.ArmourCentroid(body, body.name)
				trackKg = trackKg + kg
				if at then Add(kg, at.z) end
				local inside = 0
				for _, face in ipairs(body.faces) do
					for _, p in ipairs(face.corners) do
						local within = true
						for _, wall in ipairs(design.hull.shell.faces) do
							local c, n = wall.corners[1], wall.normal
							if n.x * (p.x - c.x) + n.y * (p.y - c.y) + n.z * (p.z - c.z) > 0.01 then within = false break end
						end
						if within then inside = inside + 1 end
					end
				end
				check(inside == 0, string.format("pack: %s lies outside the hull (%d corners inside)", body.name, inside))
			end
			check(design.mass.track ~= nil and Near(design.mass.track, trackKg, 1e-6), string.format("pack: design.mass.track is the track steel's slab mass (%s of %.0f kg)", tostring(design.mass.track), trackKg))
			-- The powerpack's housings (transmission case, cooling, final drives): real packs weigh 3.44 (M1, 3.855 t / 1120 kW)
			-- to 5.56 kg/kW (Leopard 2, 6.12 t / 1100 kW); ACF's engine and gearbox are lighter, and the rest is RHA round them,
			-- rated for the power the tank needs (its hp/t at the mass guess the pass sized for).
			local bay = design.bayArmour or {}
			check(#bay == 1, string.format("pack: a tank has its powerpack housing (%d bodies)", #bay))
			local bayKg = 0
			for _, body in ipairs(bay) do
				local kg, at = pack.SlabKg(body, body.name), pack.ArmourCentroid(body, body.name)
				bayKg = bayKg + kg
				if at then Add(kg, at.z) end
			end
			check(design.mass.bay ~= nil and Near(design.mass.bay, bayKg, 1e-6), string.format("pack: design.mass.bay is the housing's slab mass (%s of %.0f kg)", tostring(design.mass.bay), bayKg))
			local packKg = design.byName.engine.mass + design.byName.gearbox.mass + bayKg
			local perKw = packKg / (design.choice.power * design.guess / TW.Toolkit.globals.KwToHp)
			check(perKw > 4.4 and perKw < 4.6, string.format("pack: the powerpack weighs 4.5 kg per kW the tank needs in game (%.2f kg/kW, %.0f kg)", perKw, packKg))
			local gear = (trackKg + 4 * 100) / design.mass.total
			check(gear > 0.17 and gear < 0.19, string.format("pack: running gear is 18%% of the tank (%.1f%% of %.0f kg)", gear * 100, design.mass.total))
			-- The baseplate is the hull's floor: inside the shell's flat bottom (a sloped lower hull is narrower there than the
			-- inner box), so no solid plate hangs out under the armour to snag terrain or take hits outside it.
			local spec = TW.Chassis.SpecOf(design)
			local move = TW.Chassis.FromPack(design).move
			local bottom
			for _, face in ipairs(design.hull.shell.faces) do if face.normal.y < -0.99 then bottom = face end end
			local poly, area = {}, 0
			for i, p in ipairs(bottom and bottom.corners or {}) do local m = move(p) poly[i] = { x = m.x, z = m.z } end
			for i = 1, #poly do local a, b = poly[i], poly[i % #poly + 1] area = area + a.x * b.z - b.x * a.z end
			local function Inside(x, z)
				local sign
				for i = 1, #poly do
					local a, b = poly[i], poly[i % #poly + 1]
					local c = (b.x - a.x) * (z - a.z) - (b.z - a.z) * (x - a.x)
					if abs(c) > 0.01 * math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2) then
						if sign == nil then sign = c > 0 elseif sign ~= (c > 0) then return false end
					end
				end
				return true
			end
			local plate = spec and spec.plate
			check(bottom ~= nil and plate ~= nil, "pack: the hull shell has a flat bottom and the spec a baseplate")
			if plate and #poly >= 3 then
				local px0, px1 = plate.pos.x - plate.width / 2, plate.pos.x + plate.width / 2
				local pz0, pz1 = plate.pos.y - plate.length / 2, plate.pos.y + plate.length / 2 -- dupe y is the generator's z
				local outside = 0
				for _, c in ipairs({ { px0, pz0 }, { px1, pz0 }, { px0, pz1 }, { px1, pz1 } }) do if not Inside(c[1], c[2]) then outside = outside + 1 end end
				check(outside == 0, string.format("pack: the baseplate lies inside the hull's flat bottom, chamfers included (%d corners outside)", outside))
				-- as large as fits: 2 in wider or longer puts a corner past the bottom's edge
				local function Fits(x0, x1, z0, z1)
					for _, c in ipairs({ { x0, z0 }, { x1, z0 }, { x0, z1 }, { x1, z1 } }) do if not Inside(c[1], c[2]) then return false end end
					return true
				end
				local wider = Fits(px0 - 1, px1 + 1, pz0, pz1)
				local longer = Fits(px0, px1, pz0 - 1, pz1 + 1) or Fits(px0, px1, pz0 - 2, pz1) or Fits(px0, px1, pz0, pz1 + 2)
				check(not wider and not longer, string.format("pack: the baseplate is as large as the hull's flat bottom allows (%.0f%% of it; grows wider %s, longer %s)",
					(px1 - px0) * (pz1 - pz0) / (abs(area) / 2) * 100, tostring(wider), tostring(longer)))
			end
			local expected = (moment / weight - first) / (last - first)
			check(Near(design.balance, expected, 1e-6), string.format("pack: design.balance %.4f is the centre of mass with armour at its slabs, %.4f", design.balance, expected))
		end
	end
	dofile(root .. "dev/tests/dress_test.lua")(check, root) -- the drawn shell and fittings over the packed designs
	dofile(root .. "dev/tests/classes_test.lua")(check, root) -- the same chooser and packer for vehicles other than tanks
end
