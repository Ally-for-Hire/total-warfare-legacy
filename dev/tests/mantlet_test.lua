-- The kit's mantlet block sits on the drawn turret's face at the gun's height, not at the turret's foremost point
-- (lua/tw/sv_dress.lua KitShape, sv_kit.lua Gun).
return function(check, root)
	TW = TW or {}
	local savedDress = TW.Dress
	if not (TW.Dress and TW.Dress.KitShape) then dofile(root .. "lua/tw/sv_dress.lua") end
	local function P(x, y, z) return { x = x, y = y, z = z } end
	local function Quad(a, b, c, d) return { corners = { a, b, c, d } } end
	-- a turret whose front face rakes back from a nose at its foot (z 40) to z 10 at its roof
	local turret = { faces = {
		Quad(P(-20, 100, 40), P(20, 100, 40), P(20, 130, 10), P(-20, 130, 10)),
		Quad(P(-20, 100, -40), P(20, 100, -40), P(20, 100, 40), P(-20, 100, 40)),
		Quad(P(-20, 130, -40), P(20, 130, -40), P(20, 130, 10), P(-20, 130, 10)),
		Quad(P(-20, 100, -40), P(20, 100, -40), P(20, 130, -40), P(-20, 130, -40)),
	} }
	local hull = { faces = { Quad(P(-30, 60, -80), P(30, 60, -80), P(30, 100, 80), P(-30, 100, 80)) } }
	local shape = TW.Dress.KitShape({ drawnHull = hull, drawnTurret = turret, at = P(0, 115, 0), sign = 1, reach = 200, ringZ = 0,
		ringSize = 40, class = "tank", trackOut = 40, wheelTop = 70 })
	check(shape and shape.face, "mantlet: the kit's shape knows the turret face at the gun's height")
	if shape and shape.face then
		check(shape.face.near < 35 and shape.face.deep < shape.face.near, "mantlet: on a raked face it is behind the nose (" .. tostring(shape.face.near) .. ")")
		check(shape.face.deep > 10, "mantlet: it is on the face, not through it")
	end
	TW.Dress = savedDress or TW.Dress
end
