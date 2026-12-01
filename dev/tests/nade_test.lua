-- Smoke grenades (sv_infantry_cover.lua): a soldier caught on open ground by a vehicle throws a real grenade prop
-- between his squad and it; the smoke rises where it comes to rest. Also how a smoke call with no launcher vehicle near
-- gets laid (sv_strike.lua).
return function(check, root)
	local inf = TW.Infantry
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
	local rifle, at = Ent(0, 0, { GetEnemy = function() return foe end }), Ent(0, 50, { TW_AT = true, GetEnemy = function() return foe end })
	local squad = {}
	check(inf.FragTarget ~= nil, "frag grenade: thrower picker exists")
	local who, mark = inf.FragTarget(squad, { at, rifle }, 100)
	check(who == rifle and mark == foe:GetPos(), "frag grenade: a rifleman throws at the soldier he is fighting")
	check(inf.FragTarget(squad, { rifle }, 110) == nil, "frag grenade: on the squad's grenade cooldown")
	foe.P = Vector(150, 0, 0)
	check(inf.FragTarget({}, { rifle }, 100) == nil, "frag grenade: never point blank")
	foe.P = Vector(600, 0, 0)
	check(inf.FragTarget({ Captive = true }, { rifle }, 100) == nil, "frag grenade: prisoners throw nothing")
	foe.P = Vector(150, 0, 0)
	foe.P = Vector(600, 0, 0)
	check(inf.FragTarget({}, { rifle, Ent(550, 0) }, 100) == nil, "frag grenade: never onto one of our own")
	foe.InVehicle = function() return true end
	foe.IsPlayer = function() return true end
	check(inf.FragTarget({}, { rifle }, 100) == nil, "frag grenade: not at a vehicle")
	-- Launcher pickup: the AT soldier falls, the nearest rifleman runs to his body and takes up the launcher with the
	-- missiles left in it; nobody in reach or too long: the launcher is lost.
	local savedArm = inf.ArmAT
	inf.ArmAT = function(n) n.TW_AT, n.TW_ATAmmo = true, 9 end
	local function Runner(x)
		local m = Ent(x, 0)
		function m:SetLastPosition(p) self.Goal = p end
		function m:SetSchedule() end
		return m
	end
	local r1, r2 = Runner(400), Runner(900)
	local team = { Members = { r2, r1 }, Launcher = { Pos = Vector(0, 0, 0), Ammo = 2, Until = 200 } }
	check(inf.Pickup and inf.Pickup(team, 100) == "going" and r1.Goal == team.Launcher.Pos and r2.Goal == nil, "launcher: the nearest rifleman runs to it")
	r1.P = Vector(30, 0, 0)
	check(inf.Pickup(team, 101) == r1 and r1.TW_AT and r1.TW_ATAmmo == 2 and team.Launcher == nil, "launcher: taken up with the missiles left in it")
	local lone = { Members = { Runner(5000) }, Launcher = { Pos = Vector(0, 0, 0), Until = 200 } }
	check(inf.Pickup(lone, 100) == nil and lone.Launcher == nil, "launcher: lost when nobody is in reach")
	local late = { Members = { Runner(400) }, Launcher = { Pos = Vector(0, 0, 0), Until = 200 } }
	check(inf.Pickup(late, 201) == nil and late.Launcher == nil, "launcher: lost when nobody got to it in time")
	inf.ArmAT = savedArm
	-- Satchel charges: a squad close to a hostile vehicle standing still sends one rifleman to plant a charge on it.
	local tankEnt = { IsValid = function() return true end }
	local still = { Ent = tankEnt, Pos = Vector(800, 0, 0), Base = "red", Speed = 5 }
	local moving = { Ent = tankEnt, Pos = Vector(300, 0, 0), Base = "red", Speed = 200 }
	local friend = { Ent = tankEnt, Pos = Vector(200, 0, 0), Base = "blue", Speed = 0 }
	local hostileTo = function(base, e) return e.Base ~= base end
	local sapperSquad = { Base = "blue", Pos = Vector(0, 0, 0), Members = { Runner(0), Runner(20) } }
	sapperSquad.Members[1].TW_AT = true
	local who2, tgt = inf.SatchelTarget(sapperSquad, { moving, friend, still }, 100, hostileTo)
	check(who2 == sapperSquad.Members[2] and tgt == still, "satchel: a rifleman goes for the enemy vehicle standing still")
	check(inf.SatchelTarget(sapperSquad, { still }, 110, hostileTo) == nil, "satchel: one charge per squad per cooldown")
	check(inf.SatchelTarget({ Base = "blue", Pos = Vector(0, 0, 0), Members = { Runner(0) } }, { moving, friend }, 100, hostileTo) == nil, "satchel: never a moving or friendly vehicle")
	check(inf.SatchelTarget({ Base = "blue", Pos = Vector(5000, 0, 0), Members = { Runner(5000) } }, { still }, 100, hostileTo) == nil, "satchel: only within reach")
	check(inf.SatchelTarget({ Base = "blue", Pos = Vector(0, 0, 0), Members = { Runner(0) }, Bailed = true }, { still }, 100, hostileTo) == nil, "satchel: not crews going home or prisoners")
	-- Tearing a charge off: a player who uses a planted charge pulls it off before it goes.
	local removed = 0
	local charge = { TW_Satchel = true, IsValid = function() return true end, Remove = function() removed = removed + 1 end }
	check(inf.TearOff and inf.TearOff(charge) == true and removed == 1 and inf.TearOff({ IsValid = function() return true end }) == false, "satchel: a player can tear a planted charge off (nothing else)")
	-- Players plant charges too (tw_satchel): on foot, right at a hostile vehicle, for side supply, one every while.
	check(inf.CanSatchel and inf.CanSatchel(80, true, 100, 50, 0) == true, "satchel: a player can plant one at a hostile vehicle")
	check(not inf.CanSatchel(400, true, 100, 50, 0) and not inf.CanSatchel(80, false, 100, 50, 0) and not inf.CanSatchel(80, true, 5, 50, 0)
		and not inf.CanSatchel(80, true, 100, 50, 60), "satchel: not from afar, not on a friend, not without supply, not again at once")
	-- Friendly infantry clear charges: the nearest soldier of the vehicle's side runs to a charge and tears it off.
	local chg = { Pos = Vector(0, 0, 0), Side = "blue" }
	local mates = { Base = "blue", Members = { Runner(500), Runner(300) } }
	local foes = { Base = "red", Members = { Runner(50) } }
	local caged = { Base = "blue", Captive = true, Members = { Runner(20) } }
	local hostileB = function(a, b) return a ~= b end
	local cl, close = inf.ChargeClearer(chg, { foes, caged, mates }, hostileB)
	check(cl == mates.Members[2] and close == false, "charge: the nearest friendly soldier goes for it (never an enemy or a prisoner)")
	mates.Members[2].P = Vector(60, 0, 0)
	cl, close = inf.ChargeClearer(chg, { mates }, hostileB)
	check(cl == mates.Members[2] and close == true, "charge: close enough, he tears it off")
	check(inf.ChargeClearer(chg, { { Base = "blue", Members = { Runner(3000) } } }, hostileB) == nil, "charge: nobody near, nobody goes")
	local function Src(f) local h = io.open(root .. "lua/tw/" .. f, "rb") local s = h:read("*a") h:close() return s end
	check(Src("sv_infantry_cover.lua"):find('ents.Create("prop_physics")', 1, true) and Src("sv_infantry_cover.lua"):find("Inf.ThrowSmoke(", 1, true)
		and Src("sv_strike.lua"):find("TW.Infantry.ThrowSmoke", 1, true), "smoke grenade: a real prop, thrown when caught in the open and for a smoke call nobody else can lay")
	check(Src("sv_infantry_cover.lua"):find('"PlayerUse", "TW_Satchel"', 1, true) and Src("sv_infantry_cover.lua"):find("e.TW_Satchel = true", 1, true), "satchel: planted charges can be used")
	check(Src("sv_infantry_brain.lua"):find("Inf.FragTarget(", 1, true) and Src("sv_infantry_cover.lua"):find("TW.Boom(", 1, true), "frag grenade: thrown in firefights and goes off as a real blast")
end
