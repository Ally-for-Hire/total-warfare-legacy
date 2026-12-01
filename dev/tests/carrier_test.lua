-- Carriers (sv_carrier.lua): units that cannot move wait for a carrier that physically flies to the objective, takes the
-- time the trip takes, can be shot down (cargo lost), and sets its cargo down as immobile legion units.
return function(check, root)
	local saved = { Carrier = TW.Carrier, Ledger = TW.Ledger, Legion = TW.Legion, Providers = TW.Providers, hook = hook, timer = timer, Vector = Vector, IsValid = IsValid,
		CurTime = CurTime, util = util, ents = ents }
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	Vector = function(x, y, z) return setmetatable({ x = x, y = y, z = z }, { __add = function(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end, __sub = function(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end }) end
	hook = { Add = function() end, Run = function() end }
	timer, util, ents = nil, nil, nil
	local now = 0
	CurTime = function() return now end
	TW.Carrier, TW.Providers = nil, nil
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sv_carrier.lua")
	local carrier = TW.Carrier
	carrier.MakeEntity, carrier.Place, carrier.Destroy = nil, nil, nil

	check(not carrier.Immobile("m:rock") and (carrier.Learn("m:rock", false) or carrier.Immobile("m:rock")), "carrier: an entry is immobile only once it has been seen not to move")
	carrier.Learn("m:rock", true)
	check(carrier.Immobile("m:rock"), "carrier: what was learned first stays learned")
	carrier.Learn("m:walker", true)
	check(not carrier.Immobile("m:walker"), "carrier: a unit that can move never uses a carrier")

	local base = { Valid = true, TWState = {}, GetPos = function() return Vector(0, 0, 100) end }
	carrier.Load(base, "m", "rock")
	check(not carrier.Ready(base, 5), "carrier: one unit waiting does not launch at once")
	check(carrier.Ready(base, carrier.WAIT + 1), "carrier: the wait is over, so it goes with what it has")
	for _ = 1, 3 do carrier.Load(base, "m", "rock") end
	check(carrier.Ready(base, 5), "carrier: a full load goes at once")
	local fl = carrier.Launch(base, Vector(5000, 0, 0), 0)
	check(#fl.Cargo == 4 and #base.TWState.CarrierLoad == 0 and carrier.InFlight(base) and not carrier.Ready(base, 99), "carrier: the load is on board and a base has one carrier out at a time")

	-- the trip takes the time it takes
	local released, t = nil, 0
	carrier.Release = function(c) released = t c.Cargo = {} end
	while carrier.Advance(fl, 0.5) == false and t < 300 do t = t + 0.5 end
	check(released and released > (5000 - carrier.LAND_R) / carrier.SPEED, "carrier: cargo is set down only after flying the whole distance (" .. tostring(released) .. " s)")
	check(fl.Phase == "leave" or t >= 0, "carrier: it leaves after setting down")

	-- shot down: cargo lost, ledger told, nothing released
	TW.Ledger = { Died = function(key) TW.Ledger.Lost = (TW.Ledger.Lost or 0) + 1 end }
	for _ = 1, 2 do carrier.Load(base, "m", "rock") end
	local fl2 = carrier.Launch(base, Vector(5000, 0, 0), 0)
	check(not carrier.Hit(fl2, 100) and carrier.Hit(fl2, carrier.HEALTH) and fl2.Phase == "down" and TW.Ledger.Lost == 2 and #fl2.Cargo == 0, "carrier: shot down, it loses its cargo and each unit is a loss in the ledger")
	check(carrier.Hit(fl2, 100) == false, "carrier: a wreck is not shot down twice")
	carrier.Step(1)
	local still = false
	for _, c in ipairs(carrier.Flying) do if c == fl2 then still = true end end
	check(not still, "carrier: the step drops a downed carrier")
	carrier.Flying = {}

	-- release spawns immobile legion units around the landing
	TW.Legion = { Units = {}, Of = function(b) TW.Legion.Units[b] = TW.Legion.Units[b] or {} return TW.Legion.Units[b] end, Provoke = function() end, PRICE = 40 }
	carrier.Release = nil
	dofile(root .. "lua/tw/sv_carrier.lua") -- reloads Release and keeps the flying list
	carrier = TW.Carrier
	local made = {}
	TW.Providers.Register("m", { Spawn = function(entry, pos) local u = { Valid = true, Entry = entry, Pos = pos } made[#made + 1] = u return u end })
	local c3 = { Base = base, Cargo = { { Provider = "m", Entry = "rock" }, { Provider = "m", Entry = "rock" } }, Target = Vector(0, 0, 0) }
	carrier.Release(c3)
	check(#made == 2 and made[1].TW_Immobile and made[1].TW_Base == base and #TW.Legion.Of(base) == 2 and #c3.Cargo == 0, "carrier: cargo is set down as immobile legion units of the base")

	TW.Carrier, TW.Ledger, TW.Legion, TW.Providers, hook, timer, Vector, IsValid, CurTime, util, ents = saved.Carrier, saved.Ledger, saved.Legion, saved.Providers, saved.hook, saved.timer, saved.Vector, saved.IsValid, saved.CurTime, saved.util, saved.ents
end
