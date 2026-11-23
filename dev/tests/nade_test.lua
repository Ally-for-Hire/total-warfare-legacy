-- Smoke grenades (sv_infantry_cover.lua): a soldier caught on open ground by a vehicle throws a real grenade prop
-- between his squad and it; the smoke rises where it comes to rest. Also how a smoke call with no launcher vehicle near
-- gets laid (sv_strike.lua).
return function(check, root)
	local inf = PB.Infantry
	local from, to, g = Vector(0, 0, 64), Vector(300, 100, 0), 600
	local v = inf.NadeVel(from, to, inf.NADE_FLIGHT, g)
	local t = inf.NADE_FLIGHT
	local lx, ly, lz = from.x + v.x * t, from.y + v.y * t, from.z + v.z * t - 0.5 * g * t * t
	check(math.abs(lx - to.x) < 1 and math.abs(ly - to.y) < 1 and math.abs(lz - to.z) < 1, "smoke grenade: the throw lands where it was aimed")
	local sq = {}
	check(inf.SmokeDue(sq, 100, 0) == true and inf.SmokeDue(sq, 110, 0) == false, "smoke grenade: one throw per squad per cooldown")
	check(inf.SmokeDue({}, 100, 3) == false, "smoke grenade: not when there is cover to hide behind")
	-- Frag grenades: in a firefight on foot a rifleman lobs a frag at an enemy soldier or player inside the throw (not
	-- point blank, not one of ours close to the mark), on the squad's grenade cooldown.
	local function Ent(x, y, extra)
		local e = { P = Vector(x, y, 0), IsValid = function() return true end }
		function e:GetPos() return self.P end
		function e:IsPlayer() return false end
		function e:IsNPC() return true end
		function e:IsNextBot() return false end
		function e:InVehicle() return false end
		function e:GetEnemy() return nil end
		for k, v in pairs(extra or {}) do e[k] = v end
		return e
	end
	local foe = Ent(600, 0)
	local rifle, at = Ent(0, 0, { GetEnemy = function() return foe end }), Ent(0, 50, { PB_AT = true, GetEnemy = function() return foe end })
	local squad = {}
	check(inf.FragTarget ~= nil, "frag grenade: thrower picker exists")
	local who, mark = inf.FragTarget(squad, { at, rifle }, 100)
	check(who == rifle and mark == foe:GetPos(), "frag grenade: a rifleman throws at the soldier he is fighting")
	check(inf.FragTarget(squad, { rifle }, 110) == nil, "frag grenade: on the squad's grenade cooldown")
	foe.P = Vector(150, 0, 0)
	check(inf.FragTarget({}, { rifle }, 100) == nil, "frag grenade: never point blank")
	foe.P = Vector(600, 0, 0)
	check(inf.FragTarget({}, { rifle, Ent(550, 0) }, 100) == nil, "frag grenade: never onto one of our own")
	foe.InVehicle = function() return true end
	foe.IsPlayer = function() return true end
	check(inf.FragTarget({}, { rifle }, 100) == nil, "frag grenade: not at a vehicle")
	local function Src(f) local h = io.open(root .. "lua/pb/" .. f, "rb") local s = h:read("*a") h:close() return s end
	check(Src("sv_infantry_cover.lua"):find('ents.Create("prop_physics")', 1, true) and Src("sv_infantry_cover.lua"):find("Inf.ThrowSmoke(", 1, true)
		and Src("sv_strike.lua"):find("PB.Infantry.ThrowSmoke", 1, true), "smoke grenade: a real prop, thrown when caught in the open and for a smoke call nobody else can lay")
	check(Src("sv_infantry_brain.lua"):find("Inf.FragTarget(", 1, true) and Src("sv_infantry_cover.lua"):find("PB.Blast(", 1, true), "frag grenade: thrown in firefights and goes off as a real blast")
end
