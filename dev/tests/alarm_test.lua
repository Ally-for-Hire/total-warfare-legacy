-- Return fire (lua/tw/sv_alarm.lua + Unit:Sense). Owner, gm_marsh: enemies shot only at point-blank range, and not at all
-- when shot at (the map's fog caps sight at 2004 u). A side knows whoever attacks it.
return function(check, root)
	local saved = { TW.Alarm, TW.SideKey, TW.BasesHostile, TW.DamageCredit, TW.TWOwner, TW.Grid, hook.Add, CurTime, TW.Matchup, TW.Amb }
	local hooks = {}
	hook.Add = function(ev, id, fn) hooks[ev] = fn end
	TW.SideKey = function(base) return base.Side end
	TW.BasesHostile = function(a, b) return a ~= b end
	TW.TWOwner = function(e) return e.TW_Unit and e.TW_Unit.Base or e.TW_Squad and e.TW_Squad.Base end
	TW.DamageCredit = function(attacker) return attacker.Ply and attacker or nil end
	local now = 100
	CurTime = function() return now end
	TW.Alarm = nil
	dofile(root .. "lua/tw/sv_alarm.lua")
	local aValue = TW.Alarm
	local red, blue = { Valid = true, Side = "red" }, { Valid = true, Side = "blue" }
	local function Info(attacker, inflictor) return { GetAttacker = function() return attacker end, GetInflictor = function() return inflictor end } end
	local shooterUnit = { Alive = true, Activated = true, Base = red, Pos = Vector(9000, 0, 0), Power = 2, KeyParts = {} }
	local victim = { Base = blue }
	hooks.ACF_OnDamageEntity({ Valid = true, TW_Unit = victim }, nil, Info(nil, { Valid = true, TW_Unit = shooterUnit }))
	check(aValue.Knows(blue, shooterUnit, now) and not aValue.Knows(red, shooterUnit, now), "alarm: the side that was hit knows the vehicle that hit it")
	local man = { Valid = true, TW_Squad = { Base = red } }
	hooks.EntityTakeDamage({ Valid = true, TW_Squad = { Base = blue } }, Info(man, man))
	check(aValue.Knows(blue, man, now), "alarm: a soldier who shoots a soldier is known to the whole side")
	local ply = { Valid = true, Ply = true, Alive = function() return false end }
	hooks.ACF_OnDamageEntity({ Valid = true, TW_Unit = victim }, nil, Info(ply, { Valid = true }))
	check(aValue.Knows(blue, ply, now), "alarm: a player who shoots a vehicle is known")
	local friendly = { Base = blue }
	hooks.ACF_OnDamageEntity({ Valid = true, TW_Unit = victim }, nil, Info(nil, { Valid = true, TW_Unit = friendly }))
	check(not aValue.Knows(blue, friendly, now), "alarm: friendly fire raises none")

	-- A vehicle of the hit side acquires the attacker far past its sight range, even without a line to it yet.
	TW.Grid = { Build = function() end, Near = function() return 0 end, Kind = {}, Ref = {}, Aux = {}, MaxRange = function() return 60000 end }
	TW.Matchup, TW.Amb = nil, nil
	local seen = false
	local me = setmetatable({ Base = blue, Pos = Vector(0, 0, 0), Diff = {}, Alive = true,
		EngageRange = function() return 2000 end, CanSee = function() return seen end }, { __index = TW.Units.Meta })
	me:Sense(now)
	check(me.Target ~= nil and me.Target.Unit == shooterUnit and not me.Target.Visible, "alarm: the attacker at 9000 u is its target past a 2000 u sight")
	shooterUnit.Pos = Vector(9000, 3000, 0)
	me:Sense(now + 1)
	check(me.Target ~= nil and me.Target.Point.y == 3000, "alarm: it follows the attacker's live position")
	seen = true
	me:Sense(now + 2)
	check(me.Target ~= nil and me.Target.Visible, "alarm: with a clear line it can fire")
	-- A soldier attacker (his entity has a Base of its own, its parent class) is taken for a man, not a vehicle.
	aValue.Sides = {}
	local rifle = { Valid = true, Base = "base_nextbot", TW_Squad = { Base = red }, Health = function() return 50 end, GetPos = function() return Vector(7000, 0, 0) end }
	aValue.Raise(blue, rifle, now)
	me.Target, me.HasBlast = nil, function() return true end
	me:Sense(now)
	check(me.Target ~= nil and me.Target.Npc == rifle, "alarm: a soldier attacker is its target")
	now = now + aValue.HOLD + 5
	me:Sense(now)
	check(me.Target == nil, "alarm: forgotten after a while, past sight range again")

	TW.Alarm, TW.SideKey, TW.BasesHostile, TW.DamageCredit, TW.TWOwner, TW.Grid, hook.Add, CurTime, TW.Matchup, TW.Amb = unpack(saved, 1, 10)
end
