-- Headless test of lua/tw/sv_matter.lua: what a line passes through, and the facts of an object. The engine is a scripted
-- world along the x axis: slabs with a surface and an owner, a trace that answers like util.TraceLine (filter functions,
-- ignoreworld, StartSolid, FractionLeftSolid), and stubs of util.GetSurfaceData, util.GetModelInfo and ACF.
-- Run alone: luajit -e "dofile('dev/tests/matter_test.lua')(function(ok, what) if not ok then print('FAIL ' .. what) end end, '')"
return function(check, root)
	local keep = { game = game, TW = TW, Vector = Vector, util = util, ACF = ACF, IsValid = IsValid, MASK_SHOT = MASK_SHOT }
	local vValue = {}
	vValue.__index = vValue
	function Vector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	vValue.__add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
	vValue.__sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
	vValue.__mul = function(a, k) return Vector(a.x * k, a.y * k, a.z * k) end
	function vValue:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
	function vValue:Distance(b) return math.sqrt((self.x - b.x) ^ 2 + (self.y - b.y) ^ 2 + (self.z - b.z) ^ 2) end
	MASK_SHOT = 1
	-- as in the engine: the world entity is not "valid" (IsValid(game.GetWorld()) is false) though it is real and can be hit
	IsValid = function(e) return type(e) == "table" and e.gone ~= true and e.class ~= "world" end

	-- the world: slabs { a, b, ent, surf } along x; entities answer the methods Matter asks
	local function Ent(class, props)
		local e = { class = class }
		function e:IsPlayer() return self.class == "player" end
		function e:IsNPC() return self.class == "npc" end
		function e:IsNextBot() return false end
		function e:IsWorld() return self.class == "world" end
		function e:GetBrushPlaneCount() return self.class == "world" and 6 or 0 end
		for k, v in pairs(props or {}) do e[k] = v end
		return e
	end
	local worldValue = Ent("world")
	game = { GetWorld = function() return worldValue end }
	local slabs = {}
	local surfaces = {} -- index -> density
	util = {
		GetSurfaceData = function(i) local d = surfaces[i] if d == "none" then return nil end return d and { density = d } or nil end,
		TraceLine = function(t)
			local s, e, out = t.start.x, t.endpos.x, t.output
			local dx, best = e - s, nil
			for _, sl in ipairs(slabs) do
				local owner = sl.ent
				local isWorld = owner.class == "world" -- worst case: the engine never asks a filter function about the world
				local seen = (isWorld and not t.ignoreworld) or (not isWorld and (t.filter == nil or t.filter(owner)))
				if seen and dx ~= 0 then
					local t1, t2 = (sl.a - s) / dx, (sl.b - s) / dx
					local tin, tout = math.min(t1, t2), math.max(t1, t2)
					local cand
					if tin >= 0 and tin <= 1 then cand = { at = tin, solid = false }
					elseif tin < 0 and tout > 0 then cand = { at = 0, solid = true, left = math.min(tout, 1) } end
					if cand and (not best or cand.at < best.at) then best = cand best.sl = sl end
				end
			end
			for k in pairs(out) do out[k] = nil end
			out.Hit, out.StartSolid, out.FractionLeftSolid = false, false, 0
			if best then
				out.Hit, out.Entity, out.SurfaceProps = true, best.sl.ent, best.sl.surf
				out.HitPos = Vector(s + dx * best.at, t.start.y, t.start.z)
				out.StartSolid, out.FractionLeftSolid = best.solid, best.left or 0
			end
		end,
	}
	local function World1(a, b, surf) slabs[#slabs + 1] = { a = a, b = b, ent = worldValue, surf = surf } end
	local function Prop(a, b, surf, props) local e = Ent("prop", props) slabs[#slabs + 1] = { a = a, b = b, ent = e, surf = surf } return e end
	local function Reset() slabs = {} end
	surfaces[1], surfaces[2], surfaces[3] = 2400, 700, 2700 -- concrete, wood, metal in kg/m3
	surfaces[9] = "none"

	TW = {}
	dofile(root .. "lua/tw/sv_matter.lua")
	dofile(root .. "lua/tw/sv_acf_driver.lua") -- registers itself as TW.Matter.Source
	local m = TW.Matter
	local p0, p1 = Vector(0, 0, 0), Vector(200, 0, 0)
	local function Near(a, b, tol) return math.abs(a - b) <= (tol or 1e-6) * math.max(1, math.abs(b)) end

	-- surface rule: ACF's, from the engine's density
	local concrete, wood = m.RHAPerUnit(2400), m.RHAPerUnit(700)
	check(Near(concrete, (2400 * 0.5) ^ 0.9 / 10000 * 25.4), "matter: a surface stops ACF's share of its thickness in RHA")
	check(wood < concrete and wood > 0, "matter: a lighter surface stops less")
	check(Near(m.RHAPerUnit(nil), 500 ^ 0.9 / 10000 * 25.4) and Near(m.RHAPerUnit(0 / 0), m.RHAPerUnit(nil)) and Near(m.RHAPerUnit(-5), m.RHAPerUnit(nil)),
		"matter: a surface the engine cannot describe takes ACF's fallback")
	check(m.Share(100, 0) == 1 and Near(m.Share(100, 25), 0.75) and m.Share(100, 150) == 0 and m.Share(0, 5) == 0 and m.Share(0, 0) == 1,
		"matter: the share left is one less the armour over the penetration, never below nothing")

	-- an open line, then one wall
	Reset()
	local share, rhae, complete = m.Stop(p0, p1, 100)
	check(share == 1 and rhae == 0 and complete, "matter: an empty line stops nothing")
	World1(50, 62, 1)
	share, rhae, complete = m.Stop(p0, p1, 100)
	check(Near(rhae, 12 * concrete, 1e-4) and Near(share, 1 - 12 * concrete / 100, 1e-4) and complete, "matter: a 12 u concrete wall costs its thickness times its rate")
	local small = m.Stop(p0, p1, 12 * concrete * 0.9)
	check(small == 0, "matter: a weapon with less than the wall is stopped")
	check(m.Stop(p1, p0, 100) == share, "matter: the line reads the same from the other end")
	World1(150, 400, 1) -- a second wall too thick for anything, past the first
	local thick = m.Stop(p0, p1, 100000)
	check(thick > 0 and thick < 1, "matter: a line that ends inside a wall counts it up to the end only")
	Reset()
	World1(50, 62, 2)
	check(m.Stop(p0, p1, 100) > share, "matter: the same wall in wood lets more through (opposite of concrete)")

	-- props, gaps, bodies, skip
	Reset()
	World1(40, 46, 1)
	local crate = Prop(100, 106, 2)
	local layers = {}
	share, rhae = m.Stop(p0, p1, 1000, { Layers = layers })
	check(Near(rhae, 6 * concrete + 6 * wood, 1e-4) and #layers == 2, "matter: two solids with air between add their own thickness, not the gap")
	check(layers[1].By == "surface" and layers[2].Ent == crate and Near(layers[2].Thick, 6), "matter: layers say what and how thick")
	local ok2 = m.Stop(p0, p1, 1000, { Skip = { crate } })
	check(ok2 > share and Near(select(2, m.Stop(p0, p1, 1000, { Skip = { crate } })), 6 * concrete, 1e-4), "matter: an entity on the skip list is passed through")
	Reset()
	slabs[1] = { a = 30, b = 40, ent = Ent("player"), surf = 3 }
	slabs[2] = { a = 60, b = 70, ent = Ent("npc"), surf = 3 }
	check(m.Stop(p0, p1, 100) == 1, "matter: bodies are not terrain")
	Reset()
	local gone = Prop(30, 40, 3, { gone = true })
	check(IsValid(gone) == false and m.Stop(p0, p1, 100) == 1, "matter: an entity removed between two lines is not in the way")

	-- a prop in front of a wall: the wall must not answer for the prop's far side
	Reset()
	Prop(100, 106, 2)
	World1(110, 300, 1)
	check(Near(select(2, m.Stop(p0, p1, 1e6)), 6 * wood + 90 * concrete, 1e-4), "matter: a prop's thickness is its own, though a wall stands close behind it")

	-- a prop that is also behind a wall the weapon cannot cross: the line stops at the wall
	Reset()
	World1(20, 120, 3)
	Prop(130, 136, 3)
	check(m.Stop(p0, p1, 50) == 0, "matter: a wall thicker than the weapon's reach stops it before what lies behind")

	-- too many solids: the answer says it stopped following
	Reset()
	for i = 1, 20 do World1(10 + i * 8, 11 + i * 8, 2) end
	local _, _, done = m.Stop(p0, p1, 1e6)
	check(done == false, "matter: more solids than the bound are reported as not followed to the end")

	-- hostile numbers
	Reset()
	World1(50, 62, 9) -- surface 9: the engine has no data
	check(Near(select(2, m.Stop(p0, p1, 100)), 12 * m.RHAPerUnit(nil), 1e-4), "matter: a surface with no data is stopped by the fallback rate")
	World1(80, 81, 77) -- surface 77: not in the table
	check(select(2, m.Stop(p0, p1, 100)) > 0, "matter: an unknown surface index still stops something")
	check(m.Stop(p0, p0, 100) == 1 and m.Stop(p0, p1, 0 / 0) == 0 and m.Stop(p0, p1, -5) == 0 and m.Stop(p0, p1, math.huge) > 0,
		"matter: a zero-length line, a nan or negative penetration and an infinite one answer without error")

	-- ACF armours the entity: its own maths, kinetic or chemical, clipped where the line ends
	Reset()
	local hull = Prop(60, 80, 3, { ACF_Volumetric_Mesh = {} })
	ACF = { InchToMm = 25.4, Check = function(e) return e == hull end, GetConvexHits = function()
		return { { GeoThick = 20, ArmorType = { KineticMul = 1, ChemicalMul = 0.5 }, EntryPos = Vector(60, 0, 0) },
			{ GeoThick = 10, ArmorType = { KineticMul = 2, ChemicalMul = 1 }, EntryPos = Vector(70, 0, 0) } } end }
	local lay = {}
	_, rhae = m.Stop(p0, p1, 1000, { Layers = lay })
	check(Near(rhae, 20 + 20) and lay[1].By == "armour", "matter: ACF's convex hits, thickness times the kinetic multiplier, are the armour")
	check(Near(select(2, m.Stop(p0, p1, 1000, { Chemical = true })), 10 + 10), "matter: a shaped charge meets the chemical multiplier")
	check(Near(select(2, m.Stop(p0, Vector(75, 0, 0), 1000)), 20 + 0.5 * 25.4 * 0 + math.min(10, 5 * 25.4) * 2), "matter: a line ending inside the hull counts its convexes only up to the end")
	ACF.GetConvexHits = function() return {} end
	check(m.Stop(p0, p1, 1000) == 1, "matter: a destroyed hull (no live convex) is not in the way")
	ACF.GetConvexHits = function() return "junk" end
	check(Near(select(2, m.Stop(p0, p1, 1000)), 20 * wood * 0 + 20 * m.RHAPerUnit(2700), 1e-4), "matter: an answer ACF gives that is not a table falls back to the surface")
	ACF = nil
	check(Near(select(2, m.Stop(p0, p1, 1000)), 20 * m.RHAPerUnit(2700), 1e-4), "matter: without ACF a prop is stopped by its surface")

	-- object facts, from the keyvalue text real models carry (copied from models/props_c17/oildrum001_explosive.mdl and others)
	local drumValue = 'mdlkeyvalue { prop_data {\n"dmg.bullets" "1.0" "health" "20" "explosive_damage" "120" "explosive_radius" "256" }\nfire_interactions {\n"flammable" "yes" "explosive_resist" "yes" "ignite" "halfhealth" } }'
	local crateValue = 'mdlkeyvalue { prop_data {\n"base" "Wooden.Medium" } }'
	local physValue = 'info{ solid { "mass" "35.000000" "surfaceprop" "metal" "explosive_damage" "999" "explosive_radius" "999" } }' -- GetModelInfo's .KeyValues: the physics text, not the model's
	local half = 'prop_data {\n"explosive_damage" "50" }'
	local pd = m.ParseModel(drumValue)
	check(pd.Flammable and pd.Damage == 120 and pd.Radius == 256, "matter: a model's explosive damage, radius and flammability are read")
	pd = m.ParseModel(crateValue)
	check(not pd.Flammable and pd.Damage == nil, "matter: a plain model neither burns nor explodes")
	check(m.ParseModel(half).Damage == nil, "matter: damage without a radius is not an explosion (the engine needs both)")
	check(m.ParseModel('"explosive_damage" "-5" "explosive_radius" "nan"').Damage == nil and m.ParseModel('"explosive_damage" "1e99" "explosive_radius" "9"').Damage == nil,
		"matter: a negative, non-number or absurd blast is not believed")
	check(not m.ParseModel(nil).Flammable and not m.ParseModel(12).Flammable and m.ParseModel(string.rep("x", 1e6) .. drumValue).Damage == nil,
		"matter: no text, the wrong type or a flood of text before the facts gives none")
	check(m.ParseModel('"FLAMMABLE" "YES" "Explosive_Damage" "9" "EXPLOSIVE_RADIUS" "9"').Damage == 9, "matter: key case does not matter")

	local info, asked, burning = { ["m/drum.mdl"] = { ModelKeyValues = drumValue, KeyValues = physValue }, ["m/crate.mdl"] = { ModelKeyValues = crateValue, KeyValues = physValue } }, 0, false
	util.GetModelInfo = function(path) asked = asked + 1 return info[path] end
	local function Thing(model, mass, motion, parent, class, fields)
		local e = Ent(class or "prop", fields)
		function e:GetModel() return model end
		function e:GetClass() return class or "prop_physics" end
		function e:IsOnFire() return burning end
		function e:GetParent() return parent end
		local phys = { gone = mass == nil }
		function phys:GetMass() return mass end
		function phys:IsMotionEnabled() return motion end
		function e:GetPhysicsObject() return phys end
		return e
	end
	local drum = m.Object(Thing("m/drum.mdl", 35, true))
	check(drum.Burns and drum.Blast and drum.Blast.Radius == 256 and drum.Blast.Damage == 120 and drum.Movable and drum.Mass == 35 and not drum.Burning,
		"matter: a drum burns, explodes 120 out to 256 u, moves and weighs 35 kg")
	burning = true
	check(m.Object(Thing("m/crate.mdl", 20, true)).Burning, "matter: what is on fire now says so")
	burning = false
	local crate = m.Object(Thing("m/crate.mdl", 20, true))
	check(not crate.Burns and crate.Blast == nil, "matter: a crate does neither (opposite of the drum)")
	m.Object(Thing("m/drum.mdl", 35, true)) m.Object(Thing("m/drum.mdl", 35, true))
	check(asked == 2, "matter: a model is asked of the engine once, however many props wear it")
	check(not m.Object(Thing("m/crate.mdl", 20, false)).Movable and not m.Object(Thing("m/crate.mdl", 20, true, Ent("prop"))).Movable,
		"matter: a frozen or parented object is not movable")
	check(m.Object(Thing("m/crate.mdl", nil, true)).Mass == 0 and m.Object(Thing("m/crate.mdl", 0 / 0, true)).Mass == 0,
		"matter: no physics object, or a nan mass, gives zero mass without error")
	local world, none = m.Object(worldValue), m.Object({ gone = true })
	check(not world.Movable and world.Mass == 0 and not none.Movable and none.Blast == nil, "matter: the world and a removed entity have no facts")
	check(not m.Object(Thing("m/unknown.mdl", 5, true)).Burns, "matter: a model the engine has no keyvalues for burns not")

	-- ACF's blast for stored ammo and fuel, by ACF's own formulas
	ACF = { PropImpetus = 2, HEPower = 4, Damage = { getBlastRadius = function(filler) return filler ^ 0.33 * 8 * 39.37 end } }
	local crateAmmo = Thing("m/crate.mdl", 40, true, nil, "acf_ammo", { Ammo = 8, SumRounds = function(_, what) return what == "FillerMass" and 16 or 8 end })
	local blast = m.Object(crateAmmo).Blast
	local filler = (16 / 8 + 8 / 8 * 2 / 4) * 8 ^ 0.7
	check(blast and Near(blast.Filler, filler) and Near(blast.Radius, filler ^ 0.33 * 8 * 39.37), "matter: an ammo crate's blast follows from its rounds, by ACF's formula")
	local tank = Thing("m/crate.mdl", 40, true, nil, "acf_fueltank", { Amount = 100, Capacity = 400, FuelDensity = 0.8 })
	blast = m.Object(tank).Blast
	check(blast and Near(blast.Filler, 100 / 0.8 * 0.1), "matter: a fuel tank's blast follows from its fuel")
	tank.Amount = 0
	check(Near(m.Object(tank).Blast.Filler, 400 * 0.0025 / 0.8 * 0.1), "matter: an empty tank still has the least charge ACF gives it")
	check(m.Object(Thing("m/crate.mdl", 40, true, nil, "acf_ammo", { Ammo = 0, SumRounds = function() return 1 end })).Blast == nil, "matter: an empty crate does not explode")
	ACF = nil
	check(m.Object(crateAmmo).Blast == nil, "matter: without ACF its ammo crate is only a prop")

	TW, Vector, util, ACF, IsValid, MASK_SHOT, game = keep.TW, keep.Vector, keep.util, keep.ACF, keep.IsValid, keep.MASK_SHOT, keep.game
end
