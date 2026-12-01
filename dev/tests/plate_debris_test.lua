-- Plate debris (cl_plate_debris.lua): a killed armour plate falls as its own shape, built from its physics convexes.
return function(check, root)
	local saved = TW.PlateDebris
	TW.PlateDebris = nil
	dofile(root .. "lua/tw/cl_plate_debris.lua")
	local pd = TW.PlateDebris
	-- One square face of a plate lying flat, as two triangles, and one degenerate triangle that must be dropped
	local function P(x, y, z) return { pos = Vector(x, y, z) } end
	local convexes = { { P(0, 0, 0), P(64, 0, 0), P(64, 64, 0), P(0, 0, 0), P(64, 64, 0), P(0, 64, 0), P(0, 0, 0), P(1, 0, 0), P(2, 0, 0) } }
	local tris = pd.Tris(convexes, 64)
	check(#tris == 6, "plate debris: every real triangle of the plate, none for a flat sliver (" .. #tris .. ")")
	check(math.abs(tris[1].normal.z) > 0.99 and tris[1].normal.x == 0, "plate debris: each corner carries its face's normal")
	check(tris[2].u == 1 and tris[2].v == 0 and tris[3].v == 1, "plate debris: the texture is laid flat on the face, one repeat per 64 u")
	TW.PlateDebris = saved
end
