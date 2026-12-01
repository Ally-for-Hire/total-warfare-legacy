-- One friend check (owner STATE 155, review P1-7): a TW vehicle part, TW soldier or player in the line of fire is a
-- friend of Base by TW.Friendly (sv_factions.lua). Vehicles (sv_unit_sense.lua UpdateFire) and soldiers (tw_soldier.lua) hold
-- fire on the same answer.
return function(check, root)
	if not TW.Friendly then pcall(dofile, root .. "lua/tw/sv_factions.lua") end
	local savedBH, savedPH = TW.BasesHostile, TW.PlayerHostileTo
	local blue, red = {}, {}
	TW.BasesHostile = function(a, b) return a ~= b end
	TW.PlayerHostileTo = function(p, base) return p.Side ~= base end
	local function Ent(t) t.IsValid = function() return true end t.IsPlayer = function() return t.Ply == true end return t end
	local f = TW.Friendly
	check(f and f(Ent({ TW_Unit = { Base = blue } }), blue) == true and f(Ent({ TW_Unit = { Base = red } }), blue) == false,
		"friendly: a TW vehicle part by its unit's side")
	check(f(Ent({ TW_Squad = { Base = blue } }), blue) == true and f(Ent({ TW_Squad = { Base = red } }), blue) == false, "friendly: a TW soldier by its squad's side")
	check(f(Ent({ Ply = true, Side = blue }), blue) == true and f(Ent({ Ply = true, Side = red }), blue) == false, "friendly: a player by TW.PlayerHostileTo")
	check(f(Ent({}), blue) == false and f(nil, blue) == false, "friendly: a prop or nothing is no friend")
	TW.BasesHostile, TW.PlayerHostileTo = savedBH, savedPH
end
