-- Render trim is opt-in (sv_unit_render.lua): off by default every part draws, and switching it off draws again what
-- it hid.
return function(check)
	local units = TW.Units
	local savedCV = TW.CV
	local trim = false
	TW.CV = setmetatable({ RenderTrim = { GetBool = function() return trim end } }, { __index = savedCV })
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
	-- Livery: the side's hue at the part's own brightness; near-black parts and a player's own dupes keep their look.
	local red = { x = 0.9, y = 0.2, z = 0.2 }
	local grey = units.LiveryColor({ r = 120, g = 120, b = 120, a = 255 }, red)
	local bright = 0.299 * grey.r + 0.587 * grey.g + 0.114 * grey.b
	check(grey.r > grey.g and grey.g == grey.b and math.abs(bright - 120) < 6 and grey.a == 255, "livery: a grey panel turns red at the same brightness")
	local black = units.LiveryColor({ r = 10, g = 10, b = 10, a = 200 }, red)
	check(black.r == 10 and black.g == 10 and black.a == 200, "livery: near-black parts keep their colour")
	local liveryOn = true
	TW.CV = setmetatable({ Livery = { GetBool = function() return liveryOn end } }, { __index = savedCV })
	local controllers = { { col = { r = 120, g = 120, b = 120, a = 255 } } }
	local meshEnt = Part("sent_prop2mesh")
	meshEnt.prop2mesh_controllers = controllers
	meshEnt.SetControllerCol = function(_, index, col) controllers[index].col = col end
	local savedIsValid = IsValid
	IsValid = function(e) return e ~= nil and e ~= false end
	local side = { Valid = true, GetFactionColor = function() return red end }
	local own = { Entry = { Name = "mine" }, Base = side, Ents = { meshEnt } }
	check(units.Livery(own) == 0 and controllers[1].col.r == 120, "livery: a player's own dupe keeps its look")
	local bundled = { Entry = { Bundled = true }, Base = side, Ents = { meshEnt } }
	check(units.Livery(bundled) == 1 and controllers[1].col.r > controllers[1].col.g, "livery: a bundled vehicle wears its side's colour")
	liveryOn = false
	controllers[1].col = { r = 120, g = 120, b = 120, a = 255 }
	check(units.Livery(bundled) == 0 and controllers[1].col.r == 120, "livery: switched off, nothing is tinted")
	IsValid = savedIsValid
	TW.CV, units.List = savedCV, savedList
end
