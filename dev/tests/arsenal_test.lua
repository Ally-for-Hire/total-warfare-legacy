-- Doctrine arsenals, plate reading (sv_arsenal.lua, ARSENAL.md A4): every external plate of a box hull gets the right
-- facing in the baseplate frame, an inner plate is not external, and a real decoded chassis reads sensibly.
return function(check, root)
	dofile(root .. "lua/tw/sv_arsenal.lua")
	local ar = TW.Arsenal
	local function Plate(x, y, z, sx, sy, sz, ang)
		return { Class = "primitive_shape", DT = { PrimTYPE = "cube", PrimSIZE = Vector(sx, sy, sz) },
			PhysicsObjects = { [0] = { Pos = Vector(x, y, z), Angle = ang or { p = 0, y = 0, r = 0 } } },
			EntityMods = { ACF_ArmorMesh = { Materials = { "RHA" } } } }
	end
	-- A 200 x 100 x 60 box, its baseplate turned to face +y: so "front" is the +y face.
	local hull = { Entities = {
		front = Plate(0, 100, 30, 200, 4, 60), rear = Plate(0, -100, 30, 200, 4, 60),
		left = Plate(-100, 0, 30, 4, 200, 60), right = Plate(100, 0, 30, 4, 200, 60),
		top = Plate(0, 0, 60, 200, 200, 4), floor = Plate(0, 0, 0, 200, 200, 4),
		inner = Plate(0, 60, 30, 150, 4, 50),
		base = { Class = "acf_baseplate", PhysicsObjects = { [0] = { Pos = Vector(0, 0, 10), Angle = { p = 0, y = 90, r = 0 } } } },
	} }
	local got = {}
	for _, plate in ipairs(ar.Plates(hull)) do got[plate.Id] = plate end
	check(got.front and got.front.Facing == "Front" and got.rear.Facing == "Rear", "arsenal: front and rear plates face along the baseplate")
	check(got.left and got.left.Facing == "Side" and got.right.Facing == "Side", "arsenal: the side plates face sideways")
	check(got.top and got.top.Facing == "Top" and got.floor.Facing == "Bottom", "arsenal: the roof faces up, the floor down")
	local outer = true
	for _, id in ipairs({ "front", "rear", "left", "right", "top", "floor" }) do outer = outer and got[id].External end
	check(outer, "arsenal: every face of the box is external")
	check(got.inner and got.inner.External == false and got.inner.Facing == "Front", "arsenal: a plate behind the front plate is internal")
	check(got.front.Axis == 2 and got.front.Thickness == 4, "arsenal: a plate's normal is its thinnest axis")
	-- A turned plate: the same front plate yawed 90 degrees has its thin axis along local x.
	local turned = { Entities = { a = Plate(0, 100, 30, 4, 200, 60, { p = 0, y = 90, r = 0 }), b = Plate(0, -100, 30, 200, 4, 60) } }
	local tp = ar.Plates(turned)
	check(tp[1] and tp[1].Facing == "Side" and tp[1].Axis == 1 and tp[1].Normal.y > 0.99, "arsenal: a rotated plate reads its normal through its angle (no baseplate: forward is +x)")

	local load = loadfile(root .. "dev/tests/fixtures/norinco_ground__lt85.oracle.txt")
	local ok, dupe = pcall(load)
	if ok and dupe then
		local plates, faces, ext = ar.Plates(dupe), {}, 0
		for _, plate in ipairs(plates) do faces[plate.Facing] = (faces[plate.Facing] or 0) + 1 if plate.External then ext = ext + 1 end end
		check(#plates > 0 and ext > 0 and ext < #plates + 1, "arsenal: a real chassis has plates, some external (" .. #plates .. " plates, " .. ext .. " external)")
		check((faces.Front or 0) > 0 and (faces.Side or 0) > 0, "arsenal: a real chassis has front and side plates")
	else
		check(false, "arsenal: the lt85 fixture loads (" .. tostring(dupe) .. ")")
	end
end
