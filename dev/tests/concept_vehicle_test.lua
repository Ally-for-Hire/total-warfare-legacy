-- A concept tank as a working vehicle: what the war's builder is handed must be able to drive and fire.
return function(check)
	if not bit then bit = require("bit") end
	local saved = TW
	TW = {}
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis", "sv_form", "sv_toolkit",
		"sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange", "sv_rounds_table", "sv_rounds", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts",
		"sv_concept_form", "sv_concept", "sv_detail", "sv_detail_kinds", "sv_detail_air", "sv_concept_vehicle" }) do
		dofile("lua/tw/" .. name .. ".lua")
	end
	local concept = TW.Concept
	local function Touch(a, b)
		return a.min.x < b.max.x - 0.5 and a.max.x > b.min.x + 0.5 and a.min.y < b.max.y - 0.5 and a.max.y > b.min.y + 0.5
			and a.min.z < b.max.z - 0.5 and a.max.z > b.min.z + 0.5
	end
	local built, asked, clash, crew, rounds, room, first = 0, 0, {}, 0, 0, 0, nil
	for _, name in ipairs({ "mbt", "light_tank", "tank_destroyer" }) do
		for seed = 1, 12 do
			asked = asked + 1
			local ok, b, why = pcall(concept.Chassis, name, seed)
			if not ok or not b then first = first or tostring(ok and why or b)
			else
				built = built + 1
				local hull = {}
				for _, part in ipairs(b.parts) do hull[#hull + 1] = part end
				for i = 1, #hull do
					for j = i + 1, #hull do
						local a, c = hull[i], hull[j]
						if (a.name == "powerpack" or c.name == "powerpack") and Touch(a, c) then clash[#clash + 1] = name .. seed .. " " .. a.name .. "/" .. c.name end
					end
				end
				if #b.spec.crew >= 4 then crew = crew + 1 end
				local armament = b.spec.armament
				if armament.crate.rounds + (armament.hullCrate and armament.hullCrate.rounds or 0) >= 6 then rounds = rounds + 1 end
				if not armament.breechRoom or armament.breechRoom >= armament.roundLength / 2 then room = room + 1 end
			end
		end
	end
	check(built == asked, "concept vehicle: every buildable tank builds (" .. built .. " of " .. asked .. ", " .. tostring(first) .. ")")
	check(#clash == 0, "concept vehicle: nothing sits in the powerpack (" .. #clash .. ", " .. tostring(clash[1]) .. ")")
	check(crew == built, "concept vehicle: driver, gunner, commander and loader are all seated (" .. crew .. " of " .. built .. ")")
	check(rounds == built, "concept vehicle: the gun has rounds to fire (" .. rounds .. " of " .. built .. ")")
	check(room == built, "concept vehicle: there is room behind the breech to load (" .. room .. " of " .. built .. ")")
	local b = concept.Chassis("mbt", 3)
	local armour, drawn = concept.Bodies(b, 3)
	local thick, turret, gun = 0, 0, 0
	for _, body in ipairs(armour) do
		for _, face in ipairs(body.faces) do thick = math.max(thick, face.need or 0) end
	end
	for _, body in ipairs(drawn) do
		if body.part == "turret" then turret = turret + 1 elseif body.part == "gun" then gun = gun + 1 end
	end
	check(thick > 4, "concept vehicle: the shells carry their armour thickness (" .. string.format("%.1f in", thick) .. ")")
	check(turret > 0 and gun > 0, "concept vehicle: the look has parts that turn and elevate (" .. turret .. " turret, " .. gun .. " gun)")
	local big = concept.Chassis("mbt", 2147483000)
	check(big ~= nil, "concept vehicle: a library recipe's large seed builds")
	check(concept.Chassis("fighter", 1) == nil, "concept vehicle: a kind with no working build is refused")
	TW = saved
end
