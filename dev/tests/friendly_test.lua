-- One friend check (owner STATE 155, review P1-7): a PB vehicle part, PB soldier or player in the line of fire is a
-- friend of Base by PB.Friendly (sv_factions.lua). Vehicles (sv_unit_sense.lua UpdateFire) and soldiers (pb_soldier.lua) hold
-- fire on the same answer.
return function(check, root)
	if not PB.Friendly then pcall(dofile, root .. "lua/pb/sv_factions.lua") end
	local savedBH, savedPH = PB.BasesHostile, PB.PlayerHostileTo
	local blue, red = {}, {}
	PB.BasesHostile = function(a, b) return a ~= b end
	PB.PlayerHostileTo = function(p, base) return p.Side ~= base end
	local function Ent(t) t.IsValid = function() return true end t.IsPlayer = function() return t.Ply == true end return t end
	local f = PB.Friendly
	check(f and f(Ent({ PB_Unit = { Base = blue } }), blue) == true and f(Ent({ PB_Unit = { Base = red } }), blue) == false,
		"friendly: a PB vehicle part by its unit's side")
	check(f(Ent({ PB_Squad = { Base = blue } }), blue) == true and f(Ent({ PB_Squad = { Base = red } }), blue) == false, "friendly: a PB soldier by its squad's side")
	check(f(Ent({ Ply = true, Side = blue }), blue) == true and f(Ent({ Ply = true, Side = red }), blue) == false, "friendly: a player by PB.PlayerHostileTo")
	check(f(Ent({}), blue) == false and f(nil, blue) == false, "friendly: a prop or nothing is no friend")
	PB.BasesHostile, PB.PlayerHostileTo = savedBH, savedPH
end
