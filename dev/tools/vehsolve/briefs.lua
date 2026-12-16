-- The countries and jobs. Nothing here names a shape.
-- front: steel-equivalent metres to stop; arc: degrees of the front that must be protected; skin: metres elsewhere;
-- above: shooting from higher up; rod, heat: how much long-rod shot and shaped charges it expects; money, people: 0..1;
-- builds: what its factories can make; escort: fights beside its own foot soldiers; endurance: weeks away from supply;
-- rail: must travel by train; rivers: must wade; lasers: the enemy aims with them; rws, mg: roof gun; worth: what this
-- designer pays, in points, for each thing. mount: what carries the weapon; carries: soldiers; roads: lives on roads;
-- swims: crosses water by itself
return {
	{ name = "Abrams brief", anyfuel = true, pace = 24, range = 430, mount = "turret", fights = "long wars far from home, tank against tank", builds = { "angled composite array" }, gun = 120,
		depression = 10, front = 0.65, arc = 60, above = 0.2, skin = 0.05, rod = 0.2, heat = 0.2, money = 1, people = 0.9, endurance = true, mg = true,
		nose = 2.5, half = 1.9, worth = { mass = 0.3, size = 1, aware = 14, life = 6 } },
	{ name = "ZTZ-99 brief", pace = 24, range = 450, mount = "turret", fights = "a peer with good guns and lasers", builds = { "welded steel plate" }, gun = 125,
		depression = 6, front = 0.55, arc = 60, above = 0.2, skin = 0.04, rod = 0.9, heat = 0.8, money = 0.7, people = 0.4, lasers = true, mg = true,
		endurance = true, nose = 2.4, half = 1.8, worth = { mass = 0.8, size = 3, aware = 6, life = 4 } },
	{ name = "VT4 brief", pace = 23, range = 500, mount = "turret", fights = "sold abroad, rockets and older tanks", builds = { "welded steel plate" }, gun = 125,
		depression = 6, front = 0.55, arc = 90, above = 0.4, skin = 0.04, rod = 0.7, heat = 0.9, money = 0.65, people = 0.4, rws = true,
		nose = 2.3, half = 1.8, worth = { mass = 0.8, size = 3, aware = 6, life = 4 } },
	{ name = "T-72 brief", pace = 19, range = 650, mount = "turret", fights = "thousands of them, across rivers by rail", builds = { "cast steel" }, gun = 125,
		depression = 5, front = 0.5, arc = 60, above = 0, skin = 0.04, rod = 0.5, heat = 0.9, money = 0.3, people = 0.4, rail = true, rivers = true, mg = true,
		nose = 2.0, half = 1.7, worth = { mass = 1.2, size = 6, aware = 2, life = 2 } },
	{ name = "Leopard brief", pace = 25, range = 450, mount = "turret", fights = "holds a line against massed tank guns", builds = { "flat composite modules" }, gun = 120,
		depression = 9, front = 0.65, arc = 60, above = 0.2, skin = 0.05, rod = 1, heat = 0.2, money = 0.9, people = 0.8, mg = true,
		nose = 2.3, half = 1.9, worth = { mass = 0.4, size = 1, aware = 14, life = 6 } },
	{ name = "Merkava brief", pace = 19, range = 450, mount = "turret", fights = "towns and hills, never lose a crew", builds = { "shallow wedge modules" }, gun = 120,
		depression = 7, front = 0.5, arc = 90, above = 1, skin = 0.05, rod = 0.2, heat = 0.6, money = 0.9, people = 1, escort = true, mg = true,
		endurance = true, nose = 3.0, half = 2.0, worth = { mass = 0.3, size = 1, aware = 12, life = 8 } },
	{ name = "Namer brief", pace = 19, range = 500, mount = "station", fights = "carry nine through the worst of a town", carries = 9, front = 0.55, skin = 0.09, heat = 0.9,
		money = 0.9, people = 1, worth = { size = 1 } },
	{ name = "Bradley brief", pace = 20, range = 450, mount = "turret", fights = "keep up with tanks, put six men down, swim", builds = { "welded steel plate" }, gun = 30,
		carries = 6, swims = true, missiles = true, depression = 10, front = 0.12, arc = 120, above = 0.4, skin = 0.03, rod = 0, heat = 0.5, money = 0.8,
		people = 0.7, nose = 1.7, half = 1.5, worth = { mass = 1, size = 2, aware = 10, life = 6 } },
	{ name = "Wheeled carrier brief", pace = 22, range = 800, mount = "station", fights = "eight soldiers, hundreds of road miles, small arms", carries = 8, roads = true,
		front = 0.05, skin = 0.015, heat = 0.1, money = 0.7, people = 0.7, worth = { size = 2 } },
	{ name = "Utility truck brief", mount = "truck", fights = "supplies and a squad behind the front, cheaply", carries = 8, front = 0, skin = 0.003,
		heat = 0, money = 0.15, people = 0.3, worth = { size = 1 } },
}
