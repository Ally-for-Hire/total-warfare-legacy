-- Vehicles against infantry (lua/tw/sv_unit_sense.lua). Live: "vehicles are terrible at killing infantry": a gun over
-- 30 mm never shot a rifleman even with HE, and a group or a swarm at the hull ranked like one distant man.
return function(check, root)
	local units = TW.Units
	local saved = { IsValid = IsValid, Range = TW.CV.EngageRange, Safe = TW.CV.SafeZone, Hostile = TW.BasesHostile, InSafe = TW.InSafeZone,
		InAny = TW.InAnySafeZone, Shielded = TW.SoldierShielded, Inf = TW.Infantry, TL = util.TraceLine, GetAll = player.GetAll, List = {} }
	for i, unit in ipairs(units.List) do saved.List[i] = unit end
	IsValid = function(x) return type(x) == "table" and x.Valid == true end
	TW.CV.EngageRange, TW.CV.SafeZone = { GetFloat = function() return 9000 end }, { GetBool = function() return false end }
	TW.BasesHostile = function(a, b) return a ~= b end
	TW.InSafeZone, TW.InAnySafeZone, TW.SoldierShielded = function() return false end, function() return false end, function() return false end
	util.TraceLine = function(t) local o = t.output or {} o.Fraction, o.Hit, o.Entity = 1, false, nil return o end
	player.GetAll = function() return {} end

	local soldier = { Valid = true, GetPos = function() return Vector(1500, 0, 0) end, Health = function() return 50 end }
	TW.Infantry = { Squads = { { Base = "b", Members = { soldier } } } }
	local ap = { Valid = true, Caliber = 120, BulletData = { AmmoType = "ACF.Ammunition.AP" } }
	local he = { Valid = true, Caliber = 155, BulletData = { AmmoType = "ACF.Ammunition.HE" } }
	local me = setmetatable({ Id = 21, Base = "a", Alive = true, Pos = Vector(0, 0, 0), Diff = { Weakspot = false }, T = { Filter = {} }, Gun1 = ap }, units.Meta)
	me.Muzzle = function() return Vector(0, 0, 60) end
	for i = #units.List, 1, -1 do units.List[i] = nil end
	units.List[1] = me

	me:Sense(500)
	check(me.Target == nil, "anti-infantry: a big gun with solid shot leaves a rifleman alone")
	me.Gun1, me.Target = he, nil
	me:Sense(501)
	check(me.Target ~= nil and me.Target.Npc == soldier, "anti-infantry: a big gun loaded with HE takes a rifleman")

	check(units.BlastGun and units.BlastGun(he) and not units.BlastGun(ap)
		and not units.BlastGun({ Valid = true, BulletData = { AmmoType = "ACF.Ammunition.HEAT" } }), "anti-infantry: HE kills by blast, HEAT and AP do not")
	local may = units.TestGunMayHit
	check(may(he, { Npc = {} }, 3000) == true and may(he, { Npc = {} }, 200) == false and may(ap, { Npc = {} }, 3000) == false,
		"anti-infantry: HE fires at soldiers, but not at its own feet; solid shot does not")
	local power = units.SoldierPower or function() return -1 end
	check(power({}, 5000 ^ 2, 1) >= 0 and power({}, 5000 ^ 2, 1) < 0.5, "anti-infantry: a lone distant rifleman is a small target")
	check(power({ TW_AT = true }, 5000 ^ 2, 1) >= 1.2, "anti-infantry: an anti-armour soldier is a real threat")
	check(power({}, 500 ^ 2, 1) >= 1, "anti-infantry: a soldier at the hull is a threat (melee swarm)")
	check(power({}, 5000 ^ 2, 6) > power({}, 5000 ^ 2, 1) + 0.4, "anti-infantry: a group is worth more than one man")
	local coax = { Valid = true, Caliber = 7.62, BulletData = { MuzzleVel = 850 } }
	local gunner = { Gun1 = ap, Gun2 = coax, MuzzleVel = 12000 }
	local vel = units.LayVelocity or function() return 0 end
	check(math.abs(vel(gunner, { Npc = {} }) - 850 * 39.3701) < 1, "anti-infantry: the coax is laid with its own muzzle velocity")
	check(vel(gunner, { Unit = me }) == 12000, "anti-infantry: vehicles are aimed for the main gun")

	IsValid, TW.CV.EngageRange, TW.CV.SafeZone, TW.BasesHostile, TW.InSafeZone = saved.IsValid, saved.Range, saved.Safe, saved.Hostile, saved.InSafe
	TW.InAnySafeZone, TW.SoldierShielded, TW.Infantry, util.TraceLine, player.GetAll = saved.InAny, saved.Shielded, saved.Inf, saved.TL, saved.GetAll
	for i = #units.List, 1, -1 do units.List[i] = nil end
	for i, unit in ipairs(saved.List) do units.List[i] = unit end
end
