-- Repair and rearm cost supply (sv_resupply.lua R.Service), in proportion to what was put back and always less than a
-- new vehicle; a vehicle worth fixing is fixed rather than scrapped and bought again.
return function(check, root)
	local savedACF, savedTW = ACF, TW
	TW = { CV = {} }
	ACF = { Check = function(e) return e.ACF ~= nil end }
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sv_acf_provider.lua")
	local savedCreate, savedAdd = timer.Create, hook.Add
	timer.Create, hook.Add = function() end, function() end
	dofile(root .. "lua/tw/sv_resupply.lua")
	timer.Create, hook.Add = savedCreate, savedAdd
	local r = TW.Resupply
	local function Part(t) t.IsValid = function() return true end t.IsACFEntity = true return t end
	local function Crate(amount, cap)
		local c = Part({ ACF = { Health = 10, MaxHealth = 10 }, Amount = amount, Capacity = cap })
		c.SetAmount = function(self, a) self.Amount = a end
		return c
	end
	local points = 1000
	local side = { IsValid = function() return true end, GetPoints = function() return points end, SetPoints = function(_, v) points = v end }
	local function Unit(ents) points = 1000 return { Ents = ents, Price = 400, Base = side, Health = 1, Diff = { Retreat = 0.3 } } end
	local service = r.Service or function() end

	service(Unit({ Crate(0, 40) }))
	local rearm = 1000 - points
	check(rearm > 0 and rearm < 100, "service: rearming an empty vehicle costs a small part of its price (" .. rearm .. ")")
	service(Unit({ Crate(39, 40) }))
	check(points < 1000 and 1000 - points < rearm / 10, "service: a top-up costs next to nothing")
	service(Unit({ Crate(40, 40) }))
	check(points == 1000, "service: a full, whole vehicle costs nothing")
	service(Unit({ Part({ ACF = { Health = 0, MaxHealth = 100 } }), Crate(0, 40) }))
	local wreck = 1000 - points
	check(wreck > rearm and wreck < 400, "service: repair costs more than rearming and less than a new vehicle (" .. wreck .. ")")

	local post = { Cell = 1, Stock = 200 }
	service(Unit({ Crate(0, 40) }), post)
	check(points == 1000 and math.abs(200 - post.Stock - rearm) < 0.01, "service: a forward post pays from its own stock, not twice")
	local poor = Unit({ Crate(0, 40) })
	points = 5
	service(poor)
	check(points == 0 and poor.Ents[1].Amount == 40, "service: a poor side pays what it has and is not left with a dead vehicle")

	-- The army comes first: what its next squad is saved from is never charged for a top-up.
	points = 20
	local savedQuota = TW.Quota
	TW.Quota = { Free = function() return points - 16 end }
	local parked = Unit({ Crate(0, 40) })
	points = 20
	service(parked)
	check(points == 16 and parked.Ents[1].Amount == 40, "service: a top-up leaves the price of the next squad in the purse (" .. points .. ")")
	points = 10
	parked.Ents[1].Amount = 0
	service(parked)
	check(points == 10 and parked.Ents[1].Amount == 40, "service: with nothing to spare it is served and the purse is left alone (" .. points .. ")")
	TW.Quota = savedQuota

	local damaged = Unit({ Crate(0, 40) })
	damaged.Health = 0.7
	check(r.Unit(damaged) == true, "service: a vehicle home with some of it shot off is fixed and sent back, not scrapped")
	dofile(root .. "lua/tw/sv_quota.lua")
	check(TW.Quota.UPGRADE_RICH >= TW.Quota.SURPLUS, "service: a working vehicle is only swapped for a better one with supply that would be lost")
	ACF, TW = savedACF, savedTW
end
