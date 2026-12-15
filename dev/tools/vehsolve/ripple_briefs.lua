-- One middling tank, and one requirement changed at a time.
return {
	base = { name = "Base tank", mount = "turret", fights = "a middling tank, nothing special asked", builds = { "welded steel plate" }, gun = 120,
		depression = 8, front = 0.55, arc = 60, above = 0.2, skin = 0.045, rod = 0.3, heat = 0.3, money = 0.7, people = 0.6, mg = true,
		pace = 20, range = 450, soft = 0, nose = 2.4, half = 1.85, worth = { mass = 0.7, size = 3, aware = 8, life = 5 } },
	changes = {
		{ name = "must travel by rail", set = { rail = true } },
		{ name = "must cross rivers", set = { rivers = true } },
		{ name = "900 km without fuel", set = { range = 900 } },
		{ name = "swamp and snow", set = { soft = 1 } },
		{ name = "must be fast", set = { pace = 30 } },
		{ name = "very little money", set = { money = 0.25 } },
		{ name = "rockets from every side", set = { heat = 1, arc = 180 } },
		{ name = "never lose a crew", set = { people = 1, worth = { mass = 0.7, size = 3, aware = 8, life = 12 } } },
		{ name = "bridges carry only 40 t", set = { bridge = 40 } },
		{ name = "hides behind ridges", set = { depression = 4, worth = { mass = 0.7, size = 9, aware = 8, life = 5 } } },
	},
}
