-- Map scenery (lua/tw/sv_unit_route.lua). Live gm_marsh: an IFV hung 150 s on a motor boat the map placed as a
-- prop_dynamic; the lanes are traced against brushes only and never saw it.
return function(check)
	local units = TW.Units
	local savedEnts, savedValid = ents, IsValid
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	local function Prop(x, hx, hy, h, byMap)
		return { Valid = true, CreatedByMap = function() return byMap end, IsSolid = function() return true end,
			OBBMins = function() return Vector(-hx, -hy, 0) end, OBBMaxs = function() return Vector(hx, hy, h) end,
			WorldSpaceCenter = function() return Vector(x, 0, h / 2) end }
	end
	local boat, spawned, bridge, litter, far = Prop(100, 150, 60, 60, true), Prop(300, 150, 60, 60, false), Prop(500, 900, 200, 100, true), Prop(700, 10, 10, 8, true), Prop(20000, 150, 60, 60, true)
	ents = { FindByClass = function(class) return class == "prop_dynamic" and { boat, spawned, bridge, litter, far } or {} end }
	units.Scenery = nil
	local avoid = {}
	if units.SceneryAvoid then units.SceneryAvoid(Vector(0, 0, 0), 150, avoid) end
	check(#avoid == 1 and avoid[1][1].x == 100 and avoid[1][4] == true, "scenery: a solid map prop nearby is a flat avoid circle (" .. #avoid .. ")")
	check(avoid[1] and math.abs(math.sqrt(avoid[1][2]) - 180) < 0.01, "scenery: the circle is the prop's footprint plus half the hull")
	ents, IsValid, units.Scenery = savedEnts, savedValid, nil
end
