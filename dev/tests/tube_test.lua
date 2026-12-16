-- The soldier's SMAW (sv_infantry_tube.lua): real ACF missile at ACF vehicles, the TW rocket for the rest.
return function(check, root, file)
	local saved = { weapons = weapons, acf = ACF, ent = TW.Infantry.ATEnt, aim = TW.Infantry.SwepAim, shim = TW.Infantry.ShimOwner,
		each = TW.Infantry.EachMember, trace = util.TraceLine, convar = GetConVar, rand = math.Rand, err = ErrorNoHalt }
	local blocked, made, launched, errors = false, {}, 0, 0
	weapons = { Get = function(class)
		return class == "weapon_acf3r_smaw" and { Missile = "M", MissileAmmo = "HEAT", MissileGuidance = "Dumb", WorldModel = "smaw.mdl",
			ShotSound = "s.wav", ACFMuzzleVel = 208, MissileLaunchVel = 0 } or nil
	end }
	local rocket = { IsValid = function() return true end, NextThink = function() end }
	local refuse = false
	ACF = { Missiles = { CreateSpec = function(p) return { P = p } end,
		Create = function(_, o) made[#made + 1] = o if refuse then return nil, "blocked" end return rocket end,
		Launch = function() launched = launched + 1 end } }
	local inf = TW.Infantry
	inf.EachMember = nil
	local entClass = "prop_physics"
	inf.ATEnt = function() return { IsValid = function() return true end, GetClass = function() return entClass end } end
	inf.SwepAim = function() return Angle(0, 0, 0) end
	inf.ShimOwner = function() end
	util.TraceLine = function() return { Hit = blocked } end
	GetConVar = function() return nil end
	math.Rand = function() return 0 end
	ErrorNoHalt = function() errors = errors + 1 end
	local realAngle = Angle
	Angle = function(p, y, r) local a = realAngle(p, y, r) a.Forward = function() return Vector(1, 0, 0) end a.p, a.y = p, y return a end
	dofile(file or root .. "lua/tw/sv_infantry_tube.lua")

	local model
	local man = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end, GetVelocity = function() return Vector(0, 0, 0) end,
		SetAngles = function() end, EmitSound = function() end, NameWeapon = function(_, m) model = m end }
	local target = { P = Vector(3000, 0, 0), Value = 200 }

	inf.TubeArm(man)
	check(model == "smaw.mdl", "tube: an anti-armour soldier carries the pack's SMAW")
	local tube = inf.TubeFor(man, target)
	check(tube ~= nil, "tube: an ACF vehicle gets the SMAW")
	local shot = inf.FireTube(man, tube, target, "armor", "mid")
	check(shot and shot.Ent == rocket and rocket.TW_ATM == shot and launched == 1 and made[1].Owner == man and made[1].Launcher.GetEntity() == man,
		"tube: the shot is the weapon's ACF missile, owned by the soldier")
	check(not inf.FireTube(man, tube, { P = Vector(20000, 0, 0) }, "armor", "mid") and launched == 1, "tube: too far for a rocket, no shot")
	blocked = true
	check(not inf.FireTube(man, tube, target, "armor", "mid") and launched == 1, "tube: not into his own cover")
	blocked, entClass = false, "gmod_sent_vehicle_fphysics_base"
	check(inf.TubeFor(man, target) == nil, "tube: simfphys gets the TW rocket")
	entClass, refuse = "prop_physics", true
	check(not inf.FireTube(man, tube, target, "armor", "mid") and errors == 1 and inf.TubeFor(man, target) == nil,
		"tube: a refused launch says so once and falls back to the TW rocket")

	Angle = realAngle
	weapons, ACF, inf.ATEnt, inf.SwepAim, inf.ShimOwner, inf.EachMember = saved.weapons, saved.acf, saved.ent, saved.aim, saved.shim, saved.each
	util.TraceLine, GetConVar, math.Rand, ErrorNoHalt = saved.trace, saved.convar, saved.rand, saved.err
end
