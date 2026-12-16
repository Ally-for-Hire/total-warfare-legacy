-- Infantry and vehicles (sv_infantry_armor.lua): a squad with no launcher gets away from armour instead of fighting it,
-- and men get out of the way of a moving vehicle.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	local inf = TW.Infantry
	local saved = { Units = TW.Units, Grid = TW.Grid, Hostile = TW.BasesHostile, timer = timer }
	local kept = {}
	for _, k in ipairs({ "VehicleThreat", "ATVisible", "Hunted", "TakeCover", "ATTargets", "ATHostile" }) do kept[k] = inf[k] end
	timer = setmetatable({ Create = function() end }, { __index = saved.timer })
	dofile(root .. "lua/tw/sv_infantry_armor.lua")

	local tank, seen, covered = { P = Vector(1500, 0, 0) }, true, nil
	inf.VehicleThreat = function(_, from, _, radius) return tank and from:Distance(tank.P) < radius and tank or nil end
	inf.ATVisible = function() return seen end
	inf.Hunted = function() return false end
	inf.TakeCover = function(_, _, _, at) covered = at end

	local rifle, launcher = { IsValid = function() return true end }, { IsValid = function() return true end, TW_AT = true }
	local squad = { Pos = Vector(0, 0, 0) }
	check(inf.ArmorDanger(squad, { rifle }, 10) == true and covered and covered.x == 1500, "armor: riflemen with no launcher get away from a vehicle they can see")
	seen, covered = false, nil
	check(inf.ArmorDanger(squad, { rifle }, 12) == true and covered, "armor: they stay down a while after losing sight of it")
	check(inf.ArmorDanger(squad, { rifle }, 30) == false, "armor: and then carry on")
	seen = true
	check(inf.ArmorDanger({ Pos = Vector(0, 0, 0) }, { rifle, launcher }, 10) == false, "armor: a squad with a launcher stays to fight it")

	-- A tank driving +x at 400 u/s; one man just ahead in its lane, one far off to the side.
	local plate = { IsValid = function() return true end, GetPos = function() return Vector(0, 0, 0) end, OBBMins = function() return Vector(-100, -50, 0) end,
		OBBMaxs = function() return Vector(100, 50, 40) end, GetPhysicsObject = function() return { IsValid = function() return true end, GetVelocity = function() return Vector(400, 0, 0) end } end }
	local function Man(x, y)
		local m = { IsValid = function() return true end, Health = function() return 50 end, GetPos = function() return Vector(x, y, 0) end }
		m.Flee = function(s, from) s.From = from return true end
		return m
	end
	local ahead, aside = Man(500, 20), Man(500, 600)
	TW.Units = { List = { { Alive = true, Baseplate = plate, Base = "foe" } } }
	TW.Grid = { Kind = { 2, 2 }, Ref = { ahead, aside }, Aux = { { Base = "ours" }, { Base = "ours" } }, Build = function() end,
		Near = function(_, _, _, out) out[1], out[2] = 1, 2 return 2 end }
	TW.BasesHostile = function() return false end
	inf.ATTargets = function() return {} end
	inf.Dodge(100)
	check(ahead.From and ahead.From.y < 20 and math.abs(ahead.From.x - 500) < 1, "dodge: a man in a moving vehicle's path steps sideways out of it, friend's or not")
	check(aside.From == nil, "dodge: one well clear of the path is left alone")

	-- Standing still but hostile and close: a rifleman in view of it runs, a launcher man does not.
	plate.GetPhysicsObject = function() return { IsValid = function() return true end, GetVelocity = function() return Vector(0, 0, 0) end } end
	TW.BasesHostile = function() return true end
	local near, at = Man(300, 0), Man(300, 100)
	at.TW_AT = true
	TW.Grid.Ref = { near, at }
	inf.Dodge(200)
	check(near.From ~= nil and at.From == nil, "dodge: close in view of a hostile vehicle, a man without a launcher runs from it")

	for k, v in pairs(kept) do inf[k] = v end
	TW.Units, TW.Grid, TW.BasesHostile, timer = saved.Units, saved.Grid, saved.Hostile, saved.timer
end
