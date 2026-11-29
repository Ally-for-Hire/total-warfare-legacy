-- Render trim is opt-in (sv_unit_render.lua): off by default every part draws, and switching it off draws again what
-- it hid.
return function(check)
	local units = PB.Units
	local savedCV = PB.CV
	local trim = false
	PB.CV = setmetatable({ RenderTrim = { GetBool = function() return trim end } }, { __index = savedCV })
	local function Part(class)
		local e = { Valid = true, NoDraw = false }
		e.GetClass = function() return class end
		e.GetNoDraw = function() return e.NoDraw end
		e.SetNoDraw = function(_, v) e.NoDraw = v end
		e.DrawShadow = function() end
		return e
	end
	local plate, mesh, armour, link = Part("prop_physics"), Part("sent_prop2mesh"), Part("prop_physics"), Part("prop_physics")
	local u = { Alive = true, Activated = true, Pos = {}, Baseplate = plate, Ents = { plate, mesh, armour, link } }
	local savedList = units.List
	units.List = { u }
	check(units.Trim(u) == 0 and not armour.NoDraw, "render lod: render trim is off by default")
	trim = true
	check(units.Trim(u) == 2 and armour.NoDraw and not mesh.NoDraw and not plate.NoDraw, "render lod: render trim hides parts under a visual mesh when switched on")
	trim = false
	units.LodStep()
	check(not armour.NoDraw and not link.NoDraw, "render lod: switching it off draws every hidden part again")
	trim = true
	units.LodStep()
	check(armour.NoDraw, "render lod: switching render trim back on trims the live vehicle again")
	PB.CV, units.List = savedCV, savedList
end
