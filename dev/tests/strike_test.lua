-- Strikes (sv_strike.lua): off-map fire a side buys with supply when its general launches an assault. Smoke screens
-- block PB sight lines while they stand; a barrage is bought only when the enemy there is worth it and no friend is in
-- the impact area. Every blast goes through one helper (PB.Blast), the infantry missile's too.
return function(check, root)
	dofile(root .. "lua/pb/sv_strike.lua")
	local sValue = PB.Strike
	sValue.Screens = {}
	sValue.Screen(Vector(0, 0, 0), 500, 30, 100)
	check(sValue.Blocks(Vector(-1000, 0, 0), Vector(1000, 0, 0), 110), "strike: a sight line through a smoke screen is blocked")
	check(not sValue.Blocks(Vector(-1000, 800, 0), Vector(1000, 800, 0), 110), "strike: a line past the screen is clear")
	check(not sValue.Blocks(Vector(-1000, 0, 0), Vector(-600, 0, 0), 110), "strike: a line that stops short of the screen is clear")
	check(not sValue.Blocks(Vector(-1000, 0, 0), Vector(1000, 0, 0), 131) and #sValue.Screens == 0, "strike: a screen lifts after its life and is forgotten")

	local points = 1000
	local base = { Valid = true, GetPoints = function() return points end, SetPoints = function(_, v) points = v end, GetFactionName = function() return "A" end }
	local savedList, savedInf = PB.Units.List, PB.Infantry
	PB.Units.List, PB.Infantry = {}, nil
	-- Fire support is physical: the side's own vehicles shoot it. A gun vehicle in reach gets a fire mission on the mark;
	-- a vehicle with smoke launchers near the screen point fires them toward it.
	local function Shooters() 
		local gunner = { Alive = true, Base = base, Pos = Vector(2500, 0, 0), Gun1 = { Valid = true } }
		local smoker = { Alive = true, Base = base, Pos = Vector(3000, 0, 0), Ctrl = { GunsSmoke = { 1 } }, NextSmoke = 99, PopSmoke = function(u) u.Popped = true end }
		return gunner, smoker
	end
	local gunner, smoker = Shooters()
	PB.Units.List = { gunner, smoker }
	local s = { X = 5000, Y = 0, Z = 0, Value = 1000, RX = 0, RY = 0 }
	local got = sValue.Decide(base, s, 100)
	check(got.he and got.smoke and points == 1000 - sValue.KINDS.he.Cost - sValue.KINDS.smoke.Cost, "strike: a valuable defended objective gets a barrage and a screen, paid from supply")
	check(gunner.Mission and gunner.Mission.Point.x == 5000 and gunner.Mission.Until > 100, "fire support: the barrage is a fire mission for a real gun vehicle in reach")
	check(smoker.Popped and smoker.ThreatDir and smoker.ThreatDir.x > 0, "fire support: the screen is laid by a vehicle's own smoke launchers toward the mark")
	check(#sValue.Pick(base, Vector(0, 0, 0), { gunner, { Alive = true, Base = {}, Pos = Vector(10, 0, 0), Gun1 = { Valid = true } } }, 4, 7000, function(u) return true end) == 1,
		"fire support: only the side's own vehicles are tasked")
	points = 1000
	PB.Units.List = {}
	got = sValue.Decide(base, s, 150)
	check(not got.he and not got.smoke and points == 1000, "fire support: nothing to fire it, nothing bought")
	local function Src2(f) return io.open(root .. "lua/pb/" .. f, "rb"):read("*a") end
	check(not Src2("sv_strike.lua"):find("Shells", 1, true) and Src2("sv_unit_sense.lua"):find("self.Mission", 1, true), "fire support: no off-map shells; a mission is a point target for the unit's guns")
	gunner, smoker = Shooters()
	PB.Units.List = { gunner, smoker }
	points = 1000
	got = sValue.Decide(base, { X = 5000, Y = 0, Z = 0, Value = 100, RX = 0, RY = 0 }, 200)
	check(not got.he and got.smoke, "strike: an enemy worth less than the barrage gets only smoke")
	points = 1000
	PB.Units.List = { gunner, { Alive = true, Base = base, Pos = Vector(5100, 0, 0) } }
	got = sValue.Decide(base, s, 300)
	check(not got.he, "strike: no barrage with a friend in the impact area")
	PB.Units.List = {}
	points = 10
	got = sValue.Decide(base, s, 400)
	check(not got.he and not got.smoke and points == 10, "strike: nothing bought without the supply for it")
	got = sValue.Decide(base, { X = 5000, Y = 0, Z = 0, Value = 0, RX = 0, RY = 0 }, 500)
	check(not got.he and not got.smoke, "strike: an empty objective gets nothing")
	PB.Units.List, PB.Infantry = savedList, savedInf

	-- A player on a side calls a strike on the war map: paid from that side's supply, once per cooldown, never unaligned.
	points = 1000
	local savedPB = PB.PlayerBase
	local caller = { Valid = true, IsPlayer = function() return true end }
	local g0, s0 = Shooters()
	g0.Pos, s0.Pos = Vector(1500, 0, 0), Vector(800, 0, 0)
	PB.Units.List = { g0, s0 }
	PB.PlayerBase = function() return nil end
	check(sValue.PlayerCall(caller, "he", Vector(0, 0, 0), 1000) == false and points == 1000, "commander strike: needs a side")
	PB.PlayerBase = function() return base end
	check(sValue.PlayerCall(caller, "he", Vector(0, 0, 0), 1000) == true and points == 1000 - sValue.KINDS.he.Cost, "commander strike: paid from the side's supply")
	check(sValue.PlayerCall(caller, "smoke", Vector(0, 0, 0), 1005) == false, "commander strike: one call per cooldown")
	check(sValue.PlayerCall(caller, "smoke", Vector(0, 0, 0), 1000 + sValue.PLAYER_COOLDOWN) == true, "commander strike: again after the cooldown")
	check(sValue.PlayerCall(caller, "nuke", Vector(0, 0, 0), 5000) == false, "commander strike: unknown kinds are refused")
	points, caller.PB_FreeStrikes = 0, 1
	check(sValue.PlayerCall(caller, "he", Vector(0, 0, 0), 6000) == true and points == 0 and caller.PB_FreeStrikes == 0, "kill streak: a free strike fires without supply, once")
	check(sValue.PlayerCall(caller, "he", Vector(0, 0, 0), 7000) == false, "kill streak: then strikes cost supply again")
	PB.PlayerBase = savedPB
	PB.Units.List = savedList
	sValue.Screens = {}
	-- Defensive fire: enemy vehicles on a held zone with no friend near draw a barrage on them.
	local own, foe = { Valid = true }, { Valid = true }
	local savedHostile = PB.BasesHostile
	PB.BasesHostile = function(x, y) return x ~= y end
	local list = { { Alive = true, Base = foe, Pos = Vector(100, 0, 0) }, { Alive = true, Base = foe, Pos = Vector(300, 0, 0) }, { Alive = true, Base = foe, Pos = Vector(5000, 0, 0) } }
	local dx, dy = sValue.DefendAt(own, Vector(0, 0, 0), 650, list, {})
	check(dx == 200 and dy == 0, "defend: a barrage falls on the enemy vehicles taking the zone")
	list[4] = { Alive = true, Base = own, Pos = Vector(400, 0, 0) }
	check(sValue.DefendAt(own, Vector(0, 0, 0), 650, list, {}) == nil, "defend: never on the side's own vehicles")
	list[4] = nil
	check(sValue.DefendAt(own, Vector(0, 0, 0), 650, list, { { Base = own, Pos = Vector(250, 0, 0) } }) == nil, "defend: never on the side's own soldiers")
	check(sValue.DefendAt(own, Vector(0, 0, 0), 650, { list[3] }, {}) == nil, "defend: nothing to shell on an empty zone")
	list[5] = { Alive = false, Base = foe, Pos = Vector(50, 0, 0) }
	local rn = sValue.Raiders(own, Vector(0, 0, 0), 650, list)
	check(rn == 2, "base alarm: counts the live enemy vehicles near the base")
	list[5] = nil
	local hSrc = io.open(root .. "lua/pb/cl_hud.lua", "rb") local hud = hSrc:read("*a") hSrc:close()
	check(hud:find('GetNW2Float("PB_Alarm"', 1, true), "base alarm: the side's players see it on the HUD")
	PB.BasesHostile = savedHostile
	-- A vehicle's own smoke launchers lay a real screen in front of it toward the threat; one without launchers only
	-- gets the cooldown.
	sValue.Screens = {}
	local meta = PB.Units.Meta
	local gun = { Valid = true }
	local car = setmetatable({ Pos = Vector(0, 0, 0), NextSmoke = 0, SmokeUntil = 0, ThreatDir = Vector(1, 0, 0), Ctrl = { GunsSmoke = { [gun] = true } } }, { __index = meta })
	car:PopSmoke(10)
	check(car.SmokeUntil > 10 and #sValue.Screens == 1 and sValue.Screens[1].X > 0, "smoke: a vehicle's launchers lay a screen toward the threat")
	check(sValue.Blocks(Vector(-200, 0, 60), Vector(3000, 0, 60), 11), "smoke: the enemy cannot see the vehicle through it")
	car:PopSmoke(12)
	check(#sValue.Screens == 1, "smoke: one volley per cooldown")
	local bare = setmetatable({ Pos = Vector(0, 0, 0), NextSmoke = 0, SmokeUntil = 0, Ctrl = {} }, { __index = meta })
	bare:PopSmoke(10)
	check(#sValue.Screens == 1 and bare.NextSmoke > 10, "smoke: no launchers, no screen")
	sValue.Screens = {}
	local function Src(f) return io.open(root .. "lua/pb/" .. f, "rb"):read("*a") end
	check(Src("sv_strike.lua"):find("if sq.Base == base and not sq.Bailed and sq.Pos", 1, true) ~= nil, "strike: prisoners and crews running home throw no smoke for a mission")
	check(Src("sv_infantry_missile.lua"):find("PB.Blast(", 1, true) ~= nil, "strike: the missile's blast is the shared PB.Blast")
	check(Src("sv_unit_sense.lua"):find("PB.Strike.Blocks", 1, true) ~= nil, "strike: vehicle sight respects smoke screens")
	check(Src("sv_general_think.lua"):find("t.Strike", 1, true) ~= nil and Src("sv_commander.lua"):find("PB.Strike.Decide", 1, true) ~= nil,
		"strike: the general reports an assault launch and the commander buys the strikes")
	-- Forward observers: a squad calls its side's guns on the most valuable hostile vehicle it can see within OBS_R.
	local blueS, redS = {}, {}
	local function HostileS(a, b) return a ~= b end
	local cheap = { Alive = true, Base = redS, Price = 80, Pos = Vector(1000, 0, 0) }
	local big = { Alive = true, Base = redS, Price = 300, Pos = Vector(1500, 0, 0) }
	local hidden = { Alive = true, Base = redS, Price = 900, Pos = Vector(0, 1200, 0) }
	local far = { Alive = true, Base = redS, Price = 900, Pos = Vector(9000, 0, 0) }
	local ours = { Alive = true, Base = blueS, Price = 900, Pos = Vector(500, 0, 0) }
	local sq = { Base = blueS, Pos = Vector(0, 0, 0) }
	local function Sees(a, b) return b.y == 0 end
	check(PB.Strike.ObserveTarget(sq, { cheap, big, hidden, far, ours }, HostileS, Sees) == big, "observers: the squad marks the most valuable hostile vehicle it can see in range")
	check(PB.Strike.ObserveTarget(sq, { cheap, hidden, far, ours }, HostileS, Sees) == nil, "observers: nothing worth a barrage in sight, no call")
end
