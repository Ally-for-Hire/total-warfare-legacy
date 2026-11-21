-- Visual perf hooks are opt-in (sv_unit.lua render trim and distance detail): off by default every part draws, and
-- switching a setting off draws again what it hid.
return function(check)
	local units = PB.Units
	local savedCV = PB.CV
	local trim, detail = false, false
	PB.CV = setmetatable({ RenderTrim = { GetBool = function() return trim end }, DetailLod = { GetBool = function() return detail end } }, { __index = savedCV })
	local function Part(class, radius)
		local e = { Valid = true, NoDraw = false }
		e.GetClass = function() return class end
		e.GetNoDraw = function() return e.NoDraw end
		e.SetNoDraw = function(_, v) e.NoDraw = v end
		e.DrawShadow = function() end
		e.BoundingRadius = function() return radius end
		return e
	end
	local plate, mesh, armour, link = Part("prop_physics", 200), Part("sent_prop2mesh", 300), Part("prop_physics", 80), Part("prop_physics", 10)
	local u = { Alive = true, Activated = true, Pos = {}, Baseplate = plate, Ents = { plate, mesh, armour, link } }
	local savedList = units.List
	units.List = { u }
	local far = { GetPos = function() return { DistToSqr = function() return 1e9 end } end }

	check(units.Trim(u) == 0 and not armour.NoDraw, "render lod: render trim is off by default")
	units.LodStep({ far })
	check(not link.NoDraw, "render lod: distance detail is off by default, so far treads still draw")

	trim, detail = true, true
	check(units.Trim(u) == 2 and armour.NoDraw, "render lod: render trim hides parts under a visual mesh when switched on")
	units.LodStep({ far })
	check(link.NoDraw and not mesh.NoDraw, "render lod: distance detail hides small far parts when switched on")

	trim, detail = false, false
	units.LodStep({ far })
	check(not armour.NoDraw and not link.NoDraw and not plate.NoDraw, "render lod: switching both off draws every hidden part again")
	trim = true
	units.LodStep({ far })
	check(armour.NoDraw, "render lod: switching render trim back on trims the live vehicle again")
	PB.CV, units.List = savedCV, savedList
end
