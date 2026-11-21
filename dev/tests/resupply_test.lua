-- Base supply crates (sv_resupply.lua): a contraption at a friendly base comes back to full health, ammo and fuel through
-- ACF's own repair path, and a PB unit that went home only for ammo rejoins the fight instead of being recycled.
return function(check, root)
	local savedACF = ACF
	local refreshed, networked, repaired = 0, 0, 0
	ACF = {
		Check = function(e) return e.ACF ~= nil end,
		RefreshCondition = function() refreshed = refreshed + 1 end,
		Damage = { NetworkConvex = function() networked = networked + 1 end },
	}
	local function Ent(t)
		t.IsValid = function() return true end
		return t
	end
	local engine = Ent({ IsACFEntity = true, ACF = { Health = 10, MaxHealth = 100 } })
	engine.ACF_OnRepaired = function() repaired = repaired + 1 end
	local plate = Ent({ ACF = { Health = 5, MaxHealth = 50 }, ACF_Volumetric_Mesh = { Convexes = { { Health = 1, MaxHealth = 30 }, { Health = 20, MaxHealth = 20 } } } })
	local amount = 0
	local crate = Ent({ IsACFEntity = true, ACF = { Health = 50, MaxHealth = 50 }, Amount = 2, Capacity = 40 })
	crate.SetAmount = function(self, a) self.Amount = a amount = a end
	local prop = Ent({}) -- not an ACF entity: left alone
	dofile(root .. "lua/pb/sv_resupply.lua")
	local r = PB.Resupply

	local fixed = r.Contraption({ engine, plate, crate, prop })
	check(engine.ACF.Health == 100 and repaired == 1, "resupply: an ACF part is repaired to full and told so")
	check(plate.ACF_Volumetric_Mesh.Convexes[1].Health == 30 and networked == 1, "resupply: a damaged armour convex is healed and networked")
	check(amount == 40, "resupply: an ammo crate or fuel tank is refilled to capacity")
	check(refreshed >= 3 and fixed >= 3, "resupply: every touched part refreshes its ACF condition (knocked-out parts come back)")
	check(r.Contraption({ engine, plate, crate }) == 0, "resupply: a contraption already full costs nothing and reports no work")

	-- A PB unit home from a retreat: rearmed it rejoins when still mostly whole; a wreck missing parts is still recycled.
	local u = { Ents = { engine }, Health = 0.95, Diff = { Retreat = 0.4 } }
	check(r.Unit(u) == true, "resupply: a unit home only for ammo rejoins the fight")
	u.Health = 0.45
	check(r.Unit(u) == false, "resupply: a unit missing parts (low mass) is still recycled")
	ACF = savedACF
end
