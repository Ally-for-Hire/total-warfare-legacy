-- The leg on from the way out (STATE 242): live ws52 emp_insurrection_rc4, one vehicle got wet 36 times at one bank: each
-- escape put its last dry spot before the old route head 2000 u off, and that leg crossed the water again (nothing ever
-- checked it; the route had been planned from the wet spot). DryFirst now plans on from the dry spot when that leg is wet.
return function(check, root)
	local units = TW.Units
	local m = units and units.Meta
	if not (m and m.DryFirst) then check(false, "dry leg: Unit:DryFirst exists") return end
	local legWet = units.LegWet
	local asked
	local function U() return setmetatable({ Pos = Vector(0, 0, 0), LastDry = Vector(400, 0, 0), Path = { Vector(2000, 0, 0) }, PathIdx = 1,
		Repath = function(_, from) asked = from end }, m) end
	units.LegWet = function() return true end
	asked = nil
	local u = U()
	check(u:DryFirst() == true and asked ~= nil and asked.x == 400, "dry leg: a wet leg on from the way out plans from it")
	units.LegWet = function() return false end
	asked = nil
	u = U()
	check(u:DryFirst() == true and asked == nil, "dry leg: a dry leg on keeps the route")
	units.LegWet = legWet
	local f = io.open(root .. "lua/tw/sv_unit_route.lua", "rb") local s = f:read("*a") f:close()
	check(s:find("function Unit:Repath(from)", 1, true) ~= nil, "dry leg: Repath takes a start")
	check(s:find("Units.Wet(p.x, p.y, p.z)", 1, true) ~= nil, "dry leg: a straight drive's water is sampled at the ground")
end
