-- The realism audit's map lens (dev/tools/realism/vehicle.lua Vehicle.Streets) against hand-made streets.
-- A corner is judged as the physical question it is: can the hull's footprint get round it at all. A tracked vehicle can
-- creep and pivot, so it can follow any path its rectangle fits along; a rectangle w wide and l long gets round a right
-- angle between streets a wide only when l <= 2 (a sqrt 2 - w) (the corridor-and-ladder bound).
return function(check, root)
	local vehicle = dofile(root .. "dev/tools/realism/vehicle.lua")
	local w, l = 134, 272 -- a 3.4 m wide, 6.9 m long hull (inches)
	local design = { hull = { running = { trackX = (w - 20) / 2, gear = { trackWidth = 20 }, shape = { z0 = 0, z1 = l } } } }
	local function Corners(turns)
		local found
		for _, f in ipairs(vehicle.Streets(design, { Map = "test", Widths = { 600 }, Turns = turns })) do
			if f.id == "cornersClosed" then found = f end
		end
		return found
	end
	local right = 90
	check(Corners({ { a = 236, b = 236, turn = right } }).value == 0, "realism: a right angle between 6 m streets is open to a 6.9 m hull (2(236 sqrt2 - 134) = 400 in)")
	check(Corners({ { a = 177, b = 177, turn = right } }).value == 1, "realism: a right angle between 4.5 m streets is closed to it (233 in < 272 in)")
	check(Corners({ { a = 126, b = 400, turn = right } }).value == 1, "realism: a street narrower than the hull is closed whatever it turns into")
	check(Corners({ { a = 177, b = 400, turn = right } }).value == 0, "realism: a narrow street turning into a wide avenue is open")
	check(Corners({ { a = 200, b = 200, turn = 40 } }).value == 0, "realism: a gentle bend of 5 m streets is open")
	local mixed = Corners({ { a = 236, b = 236, turn = right }, { a = 177, b = 177, turn = right }, { a = 600, b = 600, turn = 150 }, { a = 300, b = 300, turn = 60 } })
	check(math.abs(mixed.value - 0.25) < 1e-9, "realism: the closed share counts each corner once (1 of 4)")
	check(math.abs(mixed.severity - 0.20) < 1e-9, "realism: severity is the closed share past the 5% a town vehicle may lose")
end
