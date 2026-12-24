-- The foundry (sv_foundry.lua): each styled faction's generated vehicles enter the library as recipes, arm the faction
-- through its works pack, and build into a TW-drivable dupe (controller, head height) the same way every time.
return function(check, root)
	local saved = TW.Foundry
	TW.Foundry = nil
	dofile(root .. "lua/tw/sv_foundry.lua")
	local foundry = TW.Foundry

	local combine = { Id = "combine", Name = "Combine Overwatch", Roster = { { Provider = "soldier", Entry = "combine", Role = "line" } } }
	local horde = { Id = "zombies", Name = "Zombie Horde", Roster = {} }
	check(foundry.StyleOf(combine) == foundry.STYLES.combine and foundry.StyleOf(horde) == nil
		and foundry.StyleOf({ Id = "combine", Works = false }) == nil and foundry.StyleOf({ Id = "mine", Works = { Tier = 1 } }).Tier == 1,
		"foundry: a shipped faction has its style, a horde none, a faction file may set its own or none")
	check(foundry.Seed("combine", 1) == foundry.Seed("combine", 1) and foundry.Seed("combine", 1) ~= foundry.Seed("combine", 2)
		and foundry.Seed("combine", 1) ~= foundry.Seed("resistance", 1), "foundry: seeds are fixed per faction and class")
	local entries = foundry.Entries(combine, foundry.STYLES.combine)
	local tank = entries["gen:combine/tank"]
	local n = 0
	for _ in pairs(entries) do n = n + 1 end
	check(n == #foundry.STYLES.combine.Classes * foundry.MARKS and tank and tank.Pack == "works_combine" and tank.Type == "MBT" and tank.Generated.Tier == 3
		and tank.Generated.Livery == "overwatch" and entries["gen:combine/aa"].Type == "AA",
		"foundry: MARKS library entries per class, in the faction's works pack, typed by class, carrying its recipe")
	local mk2, mk3 = entries["gen:combine/tank/2"], entries["gen:combine/tank/3"]
	check(mk2 and mk3 and mk2.Generated.Class == "tank" and mk2.Generated.Seed ~= tank.Generated.Seed and mk3.Generated.Seed ~= mk2.Generated.Seed
		and tank.Generated.Fallback == foundry.Seed("combine", 1) and mk2.Name ~= tank.Name,
		"foundry: a class's marks are distinct designs with their own names, each falling back to the class's base seed")
	do -- a recipe goes to the first maker that handles it and builds; a refusal or an error passes it on
		local held, asked = foundry.Makers, {}
		foundry.Makers = {}
		local function Add(name, order, handles, make)
			foundry.Maker({ Name = name, Order = order, Handles = handles, Make = function(recipe) asked[#asked + 1] = name return make(recipe) end })
		end
		Add("last", 100, nil, function() return { Entities = {}, From = "last" } end)
		Add("other", 5, function(recipe) return recipe.Class == "aa" end, function() return { Entities = {}, From = "other" } end)
		Add("throws", 10, nil, function() error("broken") end)
		Add("refuses", 20, nil, function() return nil, "too heavy" end)
		local dupe = foundry.Dupe({ Class = "tank", Seed = 1, Tier = 1 })
		check(dupe and dupe.From == "last" and table.concat(asked, " ") == "throws refuses last", "foundry: makers are asked in order until one builds (" .. table.concat(asked, " ") .. ")")
		Add("last", 100, nil, function() return nil, "no hull" end)
		local none, why = foundry.Dupe({ Class = "tank", Seed = 1, Tier = 1 })
		check(#foundry.Makers == 4 and none == nil and why == "no hull", "foundry: a maker added again replaces itself, and the last refusal is the reason given")
		foundry.Makers = held
	end
	local salt = foundry.Salt
	foundry.Salt = salt + 1
	local salted = foundry.Entries(combine, foundry.STYLES.combine)["gen:combine/tank"]
	foundry.Salt = salt
	check(salted.Generated.Seed ~= tank.Generated.Seed and salted.Generated.Fallback == tank.Generated.Fallback,
		"foundry: a new salt (one per load) gives new designs over the same fallback")
	check(foundry.Arm(combine) and not foundry.Arm(combine) and combine.Roster[2].Entry == "works_combine" and combine.Roster[2].Provider == "acf",
		"foundry: the faction is armed from its works pack once")

	local style = TW.Style
	if style and style.FORMS and TW.Layout then -- every shipped design fits
		local misfits, designs, fellBack = {}, 0, 0
		local savedSalt = foundry.Salt
		for _, salt in ipairs({ 0, 1234, 777777 }) do -- the salt a load draws: every mark of every load must fit
			foundry.Salt = salt
			for id, works in pairs(foundry.STYLES) do
				for key, entry in pairs(foundry.Entries({ Id = id, Name = id }, works)) do
					local recipe = entry.Generated
					local _, seed = foundry.Design(recipe)
					designs = designs + 1
					if seed == recipe.Fallback and seed ~= recipe.Seed then fellBack = fellBack + 1 end
					local _, _, _, misfit = TW.Layout.Fit(style.Vehicle(seed, { class = recipe.Class, schools = works.Schools, doctrine = works.Bias, form = works.Form, tier = works.Tier }), 2)
					if misfit then misfits[#misfits + 1] = key .. " salt " .. salt .. " " .. misfit end
				end
			end
		end
		foundry.Salt = savedSalt
		print(string.format("foundry: %d designs over 3 salts, %d fell back to the base design", designs, fellBack))
		check(#misfits == 0, "foundry: every shipped faction design (every mark, any salt) fits its crew, engine and troops: " .. table.concat(misfits, ", "))
	end

	if style and TW.Layout and TW.Plates and TW.Slabs then -- the gun mantlet: its own block, thin unless armoured, cheeks either side
		local function Build(schools, form, class)
			local shape = style.Shape(TW.Layout.Fit(style.Vehicle(5, { class = class or "tank", schools = schools, form = form }), 2), 2)
			local bodies = {}
			for _, body in ipairs(TW.Plates.Mesh(shape)) do
				local roles = {}
				for _, face in ipairs(body.faces) do roles[face.role] = (roles[face.role] or 0) + 1 end
				bodies[body.name] = roles
			end
			return shape.mantlet, bodies
		end
		local slabArmour, slab = Build({ "slab" })
		local domeArmour, dome = Build({ "dome" })
		local heavyArmour, heavy = Build({ "slab" }, "alien")
		local aaArmour = Build({ "slab" }, nil, "aa")
		check(slabArmour == "thin" and slab.mantlet and slab.mantlet.mantlet and slab.turret.mantlet and slab.turret.front
			and slab.cheeksL and slab.cheeksL.front and TW.Slabs.ARMOUR_MM.mantlet < TW.Slabs.ARMOUR_MM.front / 2,
			"mantlet: a slab turret's gun mantlet is its own thin block over a thin opening, the thick cheeks either side")
		check(domeArmour == "thin" and dome.mantlet and dome.turret.front and not dome.cheeksL,
			"mantlet: a cast dome has the mantlet block and keeps its cast front round the gun")
		check(heavyArmour == "heavy" and heavy.mantlet.front and not heavy.mantlet.mantlet and not heavy.turret.mantlet and aaArmour == nil,
			"mantlet: a design may armour its mantlet (the Combine form does); twin anti-aircraft guns have none")
	end

	if style and style.GunFirst and TW.Layout and TW.Plates then -- gun-first from tier 2: unmanned turret round the gun, crew in a hull capsule
		local function Design(tier)
			local g = TW.Layout.Fit(style.Vehicle(9, { class = "tank", schools = { "slab", "heavy" }, tier = tier }), 2)
			local shape = style.Shape(g, 2)
			local inTurret, capsule = 0, false
			for _, part in ipairs(TW.Layout.Parts(g, shape)) do if part.inTurret then inTurret = inTurret + 1 end end
			for _, body in ipairs(TW.Plates.Mesh(shape)) do
				for _, face in ipairs(body.faces) do if body.name == "hull" and face.role == "capsule" then capsule = true end end
			end
			return g, inTurret, capsule
		end
		local manned, crewUp, armouredBefore = Design(1)
		local gunFirst, crewUpNow, capsule = Design(2)
		check(not manned.gunFirst and crewUp > 0 and not armouredBefore and gunFirst.gunFirst and gunFirst.autoload and crewUpNow == 0
			and capsule and gunFirst.tW < manned.tW and gunFirst.tH < manned.tH and TW.Slabs.ARMOUR_MM.capsule > TW.Slabs.ARMOUR_MM.front,
			"gun-first: from tier 2 a tank's turret is unmanned, smaller and lower, its crew in a hull capsule with the heaviest armour")
	end

	-- logistics: every styled faction fields a supply carrier, known by its cargo box and never bought to fight
	local supply = entries["gen:combine/supply"]
	local cargo = false
	if style and TW.Layout then
		local shape = style.Shape(TW.Layout.Fit(style.Vehicle(3, { class = "supply" }), 2), 2)
		for _, vol in ipairs(shape.vols) do if vol.name == "cargo" then cargo = vol.y1 > shape.T.h + shape.TurY - 40 end end
	end
	local commander = io.open(root .. "lua/tw/sv_commander.lua"):read("*a")
	check(supply and supply.Type == "Logistics" and (not TW.Types or TW.Types.Logistics) and (not style or cargo)
		and commander:find('V.Role(entry) ~= "Logistics"', 1, true),
		"logistics: each faction's works include a supply carrier with a cargo box, of a type the bases never buy to fight")

	if style and TW.Layout and TW.Chassis and TW.Chassis.SeatedFor then -- the crew fit and see the breech; the mantlet joins the turret
		local detached, outTop, ahead, models = 0, 0, 0, {}
		for _, works in pairs(foundry.STYLES) do
			for seed = 1, 12 do
				for _, class in ipairs({ "tank", "ifv", "spg" }) do
					local g = TW.Layout.Fit(style.Vehicle(seed * 37, { class = class, schools = works.Schools, form = works.Form, tier = works.Tier }), 2)
					local shape = style.Shape(g, 2)
					local parts = TW.Layout.Parts(g, shape)
					for _, vol in ipairs(shape.vols) do
						if vol.name == "mantlet" then
							local sec = style.SectionAt(shape.tur, vol.z0 + 1)
							local half = sec and style.TurretHalf(sec, (vol.y0 + vol.y1) / 2)
							if not (half and half > 1) then detached = detached + 1 end
						end
					end
					for _, member in ipairs(TW.Chassis.Crew(parts, shape)) do
						local roof = member.inTurret and shape.TurY + shape.T.h or shape.Hy
						local floor = member.pos.z -- dupe frame: z up
						models[member.seated.id] = (models[member.seated.id] or 0) + 1
						if member.seated ~= TW.Chassis.SEATED[#TW.Chassis.SEATED] and floor + member.seated.head > roof + 1e-6 then outTop = outTop + 1 end
					end
					local arms = TW.Chassis.Armament(parts, shape, class, works.Tier)
					if arms and arms.pos.y > shape.T.zf then ahead = ahead + 1 end
				end
			end
		end
		check(detached == 0 and outTop == 0 and ahead == 0, string.format(
			"crew and mantlet: the mantlet reaches into the turret face (%d off), every crew head under its roof (%d off), the gun's breech inside the turret (%d off)",
			detached, outTop, ahead))
	end

	local chassis = TW.Chassis
	if chassis and chassis.GearboxScale and chassis.Engine then -- the gearbox carries the engine with room to spare; reverse has torque
		local short = 0
		for _, class in ipairs({ "tank", "ifv", "apc" }) do
			for tier = 0, 3 do
				local engine = chassis.Engine(class, tier)
				local scale = chassis.GearboxScale(engine)
				local rating = math.floor(chassis.CVT_RATING * scale ^ 3 / 10) * 10 -- ACF.GetGearboxStats
				if rating < chassis.TORQUE_MARGIN * engine.torque - 10 then short = short + 1 end
			end
		end
		check(short == 0 and chassis.REVERSE_RATIO < 0.5, "drivetrain: every gearbox is rated past its engine's peak torque with margin, and reverse is geared low (" .. short .. " short)")
	end

	if chassis and chassis.Armament and TW.Layout then -- an autoloader rides behind its gun inside the turret, its crate over it
		local outside, loaders = {}, 0
		for id, works in pairs(foundry.STYLES) do
			for _, class in ipairs(works.Classes) do
				local recipe = foundry.Entries({ Id = id, Name = id }, works)["gen:" .. id .. "/" .. class].Generated
				local design = foundry.Design(recipe)
				local shape = TW.Style.Shape(design, recipe.Tier)
				local arms = chassis.Armament(TW.Layout.Parts(design, shape), shape, design.class, recipe.Tier)
				if arms and arms.loader then
					loaders = loaders + 1
					local rear = arms.crate.pos.y - arms.crate.length / 2
					if rear < shape.T.zr or arms.loader.y >= arms.pos.y or arms.crate.pos.z < arms.loader.z - 0.01 or arms.crate.pos.z > shape.TurY + shape.T.h then outside[#outside + 1] = string.format("%s/%s %.0f behind", id, class, shape.T.zr - rear) end
				end
			end
		end
		check(loaders > 0 and #outside == 0, "autoloader: each sits behind its gun inside the turret, its crate over or beside it under the roof (" .. loaders .. " loaders; " .. table.concat(outside, ", ") .. ")")
	end

	if chassis and chassis.Armament and TW.Layout then -- a battle tank carries a fight's worth of rounds (a gun that runs dry kills nobody)
		local short = {}
		for id, works in pairs(foundry.STYLES) do
			for _, class in ipairs(works.Classes) do
				local recipe = foundry.Entries({ Id = id, Name = id }, works)["gen:" .. id .. "/" .. class].Generated
				local design = foundry.Design(recipe)
				local shape = TW.Style.Shape(design, recipe.Tier)
				local arms = class == "tank" and chassis.Armament(TW.Layout.Parts(design, shape), shape, design.class, recipe.Tier)
				if arms then
					local function Count(crate) return crate and (crate.rounds or crate.along * crate.across * crate.high) or 0 end
					local total = Count(arms.crate) + Count(arms.magazine) + Count(arms.hullCrate)
					if total < 12 then short[#short + 1] = string.format("%s %d mm: %d = %d + magazine %d + hull %d", id, arms.caliber, total, Count(arms.crate), Count(arms.magazine), Count(arms.hullCrate)) end
				end
			end
		end
		check(#short == 0, "ammunition: every battle tank carries at least 12 rounds (a fight's worth), its autoloader's ready cassette fed from a magazine (" .. table.concat(short, ", ") .. ")")
	end

	if chassis and chassis.Armament and TW.Layout then -- half a round clear behind every breech (ACF weapon_breech_room), with a full charge
		local cut = {}
		for id, works in pairs(foundry.STYLES) do
			for _, class in ipairs(works.Classes) do
				local gun = chassis.GUNS[class]
				if gun and gun.breech then
					local recipe = foundry.Entries({ Id = id, Name = id }, works)["gen:" .. id .. "/" .. class].Generated
					local design = foundry.Design(recipe)
					local shape = TW.Style.Shape(design, recipe.Tier)
					local arms = chassis.Armament(TW.Layout.Parts(design, shape), shape, design.class, recipe.Tier)
					local full = gun.roundLength * arms.caliber / gun.base / 2.54
					if arms.roundLength < full * 0.8 then cut[#cut + 1] = string.format("%s/%s %.0f of %.0f in (room %d)", id, class, arms.roundLength, full, arms.breechRoom or -1) end
				end
			end
		end
		check(#cut == 0, "breech room: every gun has half its round clear behind the breech, at 80% of a full charge or more (" .. table.concat(cut, ", ") .. ")")
	end


	if TW.Chassis and TW.Layout and TW.Plates and TW.Slabs and TW.Kit and file and file.Read then -- the chassis reads its track template from the game (checked live)
		local recipe = tank.Generated
		local dupe, why = foundry.Dupe(recipe)
		local controller, count = false, 0
		for _, ent in pairs(dupe and dupe.Entities or {}) do
			count = count + 1
			if ent.Class == "acf_controller" then controller = true end
		end
		check(dupe ~= nil and controller and dupe.HeadEnt.Z == -TW.Chassis.GROUND and count > 10,
			"foundry: a recipe builds a dupe TW drives (an AIO controller) that stands on its wheels when pasted at the ground: " .. tostring(why))
		local again = foundry.Dupe(recipe)
		local same = again and #again.Entities == #dupe.Entities
		check(same, "foundry: the same recipe builds the same vehicle")
	end
	local vehicles = io.open(root .. "lua/tw/sv_vehicles.lua"):read("*a")
	check(vehicles:find("TW.Foundry.Dupe(entry.Generated)", 1, true) and vehicles:find("not (entry.Designed or entry.Generated)", 1, true)
		and vehicles:find("TW.Foundry.Publish(V.Library)", 1, true), "foundry: the library builds generated entries, never saves them, publishes them with the bundled packs")
	-- an AA turret's gun ammunition box stays inside: under the roof's armour, within the turret's sides (or under its ring)
	local styleValue, layout, chassisValue = TW.Style, TW.Layout, TW.Chassis
	local boxes, outside = 0, {}
	for seed = 1, 30 do
		local design = layout.Fit(styleValue.Vehicle(seed, { class = "aa" }), 2)
		for tier = 0, 3 do
			local shape = styleValue.Shape(design, tier)
			local arm = chassisValue.Armament(layout.Parts(design, shape), shape, "aa", tier)
			local box = arm and arm.crate
			if box and box.onGun then
				boxes = boxes + 1
				local roundWidth = 2 * box.half / math.max(box.across, box.high)
				local top, mid, bottom = box.pos.z + box.high * roundWidth / 2, box.pos.z, box.pos.z - box.high * roundWidth / 2
				local section = styleValue.SectionAt(shape.tur, box.pos.y)
				-- in the turret at its middle, or (below the turret's floor) through the ring into the hull, above its belly
				local inHull = mid < shape.TurY and bottom >= chassisValue.Belly(shape)
				local half = section and styleValue.TurretHalf(section, inHull and shape.TurY + 1e-3 or mid)
				local reach = math.abs(box.pos.x) + box.across * roundWidth / 2
				if top > shape.TurY + shape.T.h - 2 + 1e-6 or not half or reach > half + 1e-6 then
					outside[#outside + 1] = string.format("seed %d tier %d (top %.1f, roof %.1f)", seed, tier, top, shape.TurY + shape.T.h)
				end
			end
		end
	end
	check(boxes > 0 and #outside == 0, "foundry: an AA turret's ammunition box is inside the turret (" .. #outside .. " of " .. boxes .. " outside"
		.. (outside[1] and (": " .. outside[1]) or "") .. ")")
	TW.Foundry = saved or TW.Foundry
end
