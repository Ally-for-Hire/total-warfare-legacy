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
	check(n == #foundry.STYLES.combine.Classes and tank and tank.Pack == "works_combine" and tank.Type == "MBT" and tank.Generated.Tier == 3
		and tank.Generated.Livery == "overwatch" and entries["gen:combine/aa"].Type == "AA",
		"foundry: one library entry per class, in the faction's works pack, typed by class, carrying its recipe")
	check(foundry.Arm(combine) and not foundry.Arm(combine) and combine.Roster[2].Entry == "works_combine" and combine.Roster[2].Provider == "acf",
		"foundry: the faction is armed from its works pack once")

	local styles = {}
	for _, style in pairs(foundry.STYLES) do styles[style.Livery] = true end
	local liveries = TW.Look and TW.Look.LIVERIES or {}
	check(liveries.overwatch and liveries.metro and liveries.scrap and styles.overwatch and styles.scrap,
		"foundry: each shipped style paints in its own livery")
	if TW.Look and TW.Look.Paints then
		local surfaces, distinct = {}, true
		for _, style in pairs(foundry.STYLES) do
			local surface = TW.Look.Paints(style.Livery, style.Tier).paint.material
			if surfaces[surface] or surface == TW.Look.MATERIAL then distinct = false end
			surfaces[surface] = true
		end
		check(distinct and TW.Look.Paints("woodland", 2).paint.material == TW.Look.MATERIAL
			and TW.Look.Paints("overwatch", 3).camo2.material == TW.Look.Paints("overwatch", 3).paint.material,
			"foundry: each faction's armour wears its own surface (Combine metal, city steel, rust); the other liveries keep the default")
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
	TW.Foundry = saved or TW.Foundry
end
