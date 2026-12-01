-- Medics (sv_medic.lua): a medic heals the most hurt squadmate within reach, never itself and never a dead one.
return function(check, root)
	local saved = { timer = timer, Med = TW.Medic }
	timer = { Create = function() end }
	TW.Medic = nil
	dofile(root .. "lua/tw/sv_medic.lua")
	local med = TW.Medic
	local function Man(health, max, dist)
		return { H = health, M = max, D = dist, IsValid = function() return true end, Health = function(self) return self.H end,
			GetMaxHealth = function(self) return self.M end, GetPos = function(self) return { DistToSqr = function() return self.D * self.D end } end }
	end
	local medic, scratched, badly, far, dead, full = Man(20, 60, 0), Man(50, 60, 100), Man(20, 60, 150), Man(5, 60, 900), Man(0, 60, 50), Man(60, 60, 10)
	check(med.Patient(medic, { medic, scratched, badly, far, dead, full }, nil) == badly, "medic: heals the most hurt squadmate within reach")
	check(med.Patient(medic, { medic, far, dead, full }, nil) == nil, "medic: not itself, the dead, the unhurt or one out of reach")
	timer, TW.Medic = saved.timer, saved.Med
end
