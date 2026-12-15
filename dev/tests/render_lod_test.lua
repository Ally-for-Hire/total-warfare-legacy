-- Render trim is opt-in (sv_unit_render.lua): off by default every part draws, and switching it off draws again what
-- it hid.
return function(check, root)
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
	-- Livery: worn military paint in the side's colour. The hue reads as the side's, toned down (no toy colours), at the
	-- part's own light and dark; near-black parts and a player's own dupes keep their look.
	local red = { x = 0.9, y = 0.2, z = 0.2 }
	local grey = units.LiveryColor({ r = 120, g = 120, b = 120, a = 255 }, red)
	local bright = 0.299 * grey.r + 0.587 * grey.g + 0.114 * grey.b
	check(grey.r > grey.g and grey.r > grey.b and grey.a == 255, "livery: a grey panel turns the side's colour")
	check(grey.g > grey.r * 0.4 and bright < 120 and bright > 120 * 0.55, "livery: the paint is toned down and weathered darker, never crushed to black")
	local white = units.LiveryColor({ r = 255, g = 255, b = 255, a = 255 }, red)
	check(0.299 * white.r + 0.587 * white.g + 0.114 * white.b < 200, "livery: a white part is painted, not left glowing")
	local black = units.LiveryColor({ r = 10, g = 10, b = 10, a = 200 }, red)
	check(black.r == 10 and black.g == 10 and black.a == 200, "livery: near-black parts keep their colour")
	local worn1, worn2 = units.LiveryColor({ r = 120, g = 120, b = 120, a = 255 }, red, 1), units.LiveryColor({ r = 120, g = 120, b = 120, a = 255 }, red, 2)
	check(worn1.r ~= worn2.r or worn1.g ~= worn2.g, "livery: panels weather a little differently")
	local liveryOn = true
	TW.CV = setmetatable({ Livery = { GetBool = function() return liveryOn end } }, { __index = savedCV })
	local controllers = { { col = { r = 120, g = 120, b = 120, a = 255 } } }
	local meshEnt = Part("sent_prop2mesh")
	meshEnt.prop2mesh_controllers = controllers
	meshEnt.SetControllerCol = function(_, index, col) -- as prop2mesh: written into the controller's own colour table
		local c = controllers[index].col
		c.r, c.g, c.b, c.a = col.r, col.g, col.b, col.a
	end
	-- Physical props are painted too: the dupe draws them (render trim is off by default), parented or not.
	local function Prop(class, col, nodraw)
		local e = Part(class)
		e.Col, e.NoDraw = col, nodraw or false
		e.GetColor = function() return e.Col end
		e.SetColor = function(_, c) e.Col = c end
		e.GetMaterial = function() return "" end
		e.EntIndex = function() return 7 end
		return e
	end
	local panel = Prop("prop_physics", { r = 200, g = 200, b = 200, a = 255 })
	local hidden = Prop("prop_physics", { r = 200, g = 200, b = 200, a = 255 }, true)
	local clear = Prop("prop_physics", { r = 200, g = 200, b = 200, a = 0 })
	local track = Prop("sent_tanktracks_auto", { r = 200, g = 200, b = 200, a = 255 })
	local savedIsValid = IsValid
	IsValid = function(e) return e ~= nil and e ~= false end
	local side = { Valid = true, GetFactionColor = function() return red end }
	local own = { Entry = { Name = "mine" }, Base = side, Ents = { meshEnt, panel } }
	check(units.Livery(own) == 0 and controllers[1].col.r == 120 and panel.Col.g == 200, "livery: a player's own dupe keeps its look")
	local bundled = { Entry = { Bundled = true }, Base = side, Ents = { meshEnt, panel, hidden, clear, track } }
	check(units.Livery(bundled) == 2 and controllers[1].col.r > controllers[1].col.g, "livery: a bundled vehicle wears its side's colour")
	check(panel.Col.r > panel.Col.g and hidden.Col.g == 200 and clear.Col.g == 200 and track.Col.g == 200,
		"livery: every drawn prop is painted; hidden and clear props and the tracks are left alone")
	local first, firstMesh = panel.Col, { r = controllers[1].col.r, g = controllers[1].col.g }
	units.Livery(bundled)
	check(panel.Col.r == first.r and panel.Col.g == first.g and controllers[1].col.r == firstMesh.r and controllers[1].col.g == firstMesh.g,
		"livery: painting twice gives the same paint, never a darker coat")
	for i = 1, 3 do controllers[i] = { col = { r = 91, g = 107, b = 58, a = 255 } } end
	local turretControllers = { { col = { r = 91, g = 107, b = 58, a = 255 } } }
	local turretMesh = Part("sent_prop2mesh")
	turretMesh.prop2mesh_controllers = turretControllers
	turretMesh.SetControllerCol = function(_, index, col)
		local c = turretControllers[index].col
		c.r, c.g, c.b, c.a = col.r, col.g, col.b, col.a
	end
	meshEnt.TW_LiveryFrom = nil
	units.Livery({ Entry = { Designed = true }, Base = side, Ents = { meshEnt, turretMesh } })
	local one, flat = controllers[1].col, true
	for _, c in ipairs({ controllers[2].col, controllers[3].col, turretControllers[1].col }) do
		flat = flat and c.r == one.r and c.g == one.g and c.b == one.b
	end
	check(flat, "livery: mesh groups of one colour stay one colour across hull and turret, no patches")
	controllers[2], controllers[3] = nil, nil
	liveryOn = false
	controllers[1].col = { r = 120, g = 120, b = 120, a = 255 }
	check(units.Livery(bundled) == 0 and controllers[1].col.r == 120, "livery: switched off, nothing is tinted")
	IsValid = savedIsValid
	TW.CV, units.List = savedCV, savedList
	-- A Lua refresh of the vehicle library reloads it from its save file, which holds no generated or arsenal vehicle, so
	-- it must publish them again. The world entity is never IsValid (measured live), so that cannot be the refresh sign.
	local h = io.open((root or "") .. "lua/tw/sv_vehicles.lua", "rb")
	local src = h and h:read("*a") or ""
	if h then h:close() end
	check(not src:find("IsValid(game.GetWorld())", 1, true) and src:find("if V.Seeded then V.SeedBundled() end", 1, true) ~= nil,
		"vehicle library: a Lua refresh publishes the generated and arsenal vehicles again")
	-- A republish draws new seeds for the same generated ids (Foundry.Salt), so a dupe cached under one would field the old
	-- design and paint until the map reloads.
	local seed = src:match("function V%.SeedBundled%(%)(.-)\nend")
	check(seed and seed:find('V.Cache[id] = nil', 1, true) and seed:find('"gen:"', 1, true),
		"vehicle library: republishing drops the cached generated dupes, so new spawns are built from the new seeds and paints")
end
