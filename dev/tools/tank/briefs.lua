-- Requirements only: who, against what, over what ground, with what money and people. No shapes.
return {
	{ name = "Abrams", gain = 1.9, fights = "tank against tank, far from home", front = 0.65, side = 0.07, top = 0.04, rod = 1, arc = 60, gun = 0.12, depression = 10, rounds = 40,
		crew = 4, speed = 68, range = 430, soil = 100, width = 3.66, money = 1, people = 0.9, plate = 0.15, guess = 60, worth = { mass = 0.3, size = 4, life = 4 } },
	{ name = "T-72", gain = 1.15, fights = "thousands of them, by rail", front = 0.5, side = 0.06, top = 0.03, rod = 0.5, arc = 60, gun = 0.125, depression = 5, rounds = 40,
		crew = 3, speed = 60, range = 500, soil = 100, width = 3.4, money = 0.3, people = 0.4, plate = 0.02, guess = 42, worth = { mass = 1.2, size = 12, life = 2 } },
	{ name = "Leopard", gain = 1.9, fights = "holds a line against massed tank guns", front = 0.65, side = 0.07, top = 0.04, rod = 1, arc = 60, gun = 0.12, depression = 9, rounds = 42,
		crew = 4, speed = 70, range = 450, soil = 100, width = 3.75, money = 0.9, people = 0.8, plate = 0.35, guess = 60, worth = { mass = 0.4, size = 4, life = 4 } },
	{ name = "Merkava", gain = 1.6, fights = "towns and hills, never lose a crew", front = 0.6, side = 0.12, top = 0.06, rod = 0.6, arc = 90, gun = 0.12, depression = 7, rounds = 48,
		crew = 4, speed = 64, range = 500, soil = 110, width = 3.72, money = 0.9, people = 1, plate = 0.15, guess = 65, worth = { mass = 0.2, size = 3, life = 20 } },
	{ name = "IFV", fights = "keep up with tanks, put six down", front = 0.1, side = 0.03, top = 0.015, rod = 0, arc = 360, gun = 0.03, depression = 10, rounds = 900,
		crew = 3, troops = 6, speed = 66, range = 480, soil = 90, width = 3.3, money = 0.8, people = 0.7, plate = 0.06, guess = 28, worth = { mass = 0.6, size = 4, life = 6 } },
	{ name = "Wheeled carrier", fights = "eight soldiers, road miles, rifle fire", front = 0.015, side = 0.01, top = 0.006, rod = 0, arc = 360, gun = 0.0127, depression = 10, rounds = 600,
		crew = 2, troops = 8, speed = 100, range = 800, soil = 450, width = 2.9, money = 0.6, people = 0.6, plate = 0.03, guess = 16, worth = { mass = 1, size = 2, life = 4 } },
	{ name = "Supply lorry", fights = "five tonnes to the front, nobody shooting", front = 0, side = 0, top = 0, arc = 0, crew = 2, cargo = 12, load = 5,
		speed = 90, range = 600, soil = 450, width = 2.5, money = 0.3, people = 0.5, plate = 0.03, guess = 9, worth = { mass = 1, size = 0.5, life = 1 } },
	{ name = "Technical", fights = "a squad and a machine gun, cheaply", front = 0, side = 0, top = 0, arc = 360, gun = 0.0127, depression = 10, rounds = 400, crew = 3, cargo = 4, load = 1,
		speed = 100, range = 500, soil = 400, width = 2.2, money = 0.1, people = 0.3, plate = 0.03, guess = 4, worth = { mass = 1, size = 0.5, life = 1 } },
}
