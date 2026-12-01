-- A toll is a debt: what a contact cost us, less what we made it pay. Each hit or kill a side lands on a contact pays
-- that side's toll on it down (never below 0); a contact that is gone (a destroyed vehicle, a wiped squad) owes nothing.
-- The half-life stays only as fading confidence in an old grudge.
return function(check, root)
	local i = TW.Intel
	local savedGen, savedBy = TW.General, i.ByBase
	i.ByBase = {}
	TW.General = setmetatable({ ThreatClass = function() return "mbt" end, Learn = function() end }, { __index = savedGen })
	local function Base() return { TWState = {}, IsValid = function() return true end } end
	local a, b = Base(), Base()
	local ia, ib = i.For(a), i.For(b)
	check(ia.Pay ~= nil, "toll paid: Intel:Pay exists")
	if not ia.Pay then i.ByBase, TW.General = savedBy, savedGen return end
	local now = CurTime()
	ia:Toll(7, 300, now)
	ia:Pay(7, 100, now)
	check(math.abs(ia:TollOf(7, now) - 200) < 1e-6, "toll paid: a hit worth 100 pays 100 of the debt")
	ia:Pay(7, 500, now)
	check(ia:TollOf(7, now) == 0, "toll paid: never below nothing owed")
	ia:Toll(9, 150, now)
	i.Hurt({ Id = 9, Base = b, Price = 1000, LastBy = 5, LastByBase = a }, 100)
	check(math.abs(ia:TollOf(9, now) - 50) < 1e-6 and math.abs(ib:TollOf(5, now) - 100) < 1e-6,
		"toll paid: a hit books on the victim's side and pays the hitter's side's debt on the victim")
	i.UnitDied({ Id = 9, Base = b, Price = 1000, Role = "MBT", Tolled = 100, LastBy = 5, LastByBase = a }, nil)
	check(ia:TollOf(9, now) == 0, "toll paid: a destroyed vehicle owes nothing")
	ia:Toll("s4", 100, now)
	local wiped = hook.GetTable().TW_SquadWiped
	local fn = wiped and wiped.TW_Intel
	check(fn ~= nil, "toll paid: a wiped squad is heard")
	if fn then fn({ Id = 4 }) check(ia:TollOf("s4", now) == 0, "toll paid: a wiped squad owes nothing") end
	local src = io.open(root .. "lua/tw/sv_intel.lua"):read("*a")
	check(src:find(':Pay("s" .. tostring(sq.Id)', 1, true) ~= nil and src:find(':Pay("p" .. ply:UserID()', 1, true) ~= nil,
		"toll paid: killing a soldier or a player pays the killer's side's debt on its squad or player")
	i.ByBase, TW.General = savedBy, savedGen
end
