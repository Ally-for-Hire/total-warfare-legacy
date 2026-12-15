-- Mounted infantry (sv_infantry_ride.lua): an escort squad rides its vehicle while it travels out of contact to a far
-- goal and gets off on contact, near the goal, when the vehicle stops, retreats or dies. Riders sit on the hull
-- (parented), board only when close, and are back on their feet beside it when they dismount.
return function(check, root)
	dofile(root .. "lua/tw/sv_infantry_ride.lua")
	dofile(root .. "lua/tw/sv_seats.lua")
	dofile(root .. "lua/tw/sv_infantry_board.lua")
	local inf = TW.Infantry
	local calm = inf.CALM_S
	inf.CALM_S = 0 -- the wait before boarding has its own check below
	local savedThr = TW.Units.Threatened
	TW.Units.Threatened = function(u) return u.Hit == true end
	local bp = { Valid = true, IsValid = function() return true end, WorldToLocal = function(_, p) return p end,
		LocalToWorld = function(_, p) return p end, OBBMins = function() return Vector(-110, -40, -5) end, OBBMaxs = function() return Vector(110, 40, 5) end }
	-- Deck rows: a turret roof (high) and a sloped glacis (not flat) are no seats; the rows farthest from the gun first.
	local deck = inf.DeckRows({ { X = -100, Z = 10, Flat = true }, { X = -50, Z = 12, Flat = true }, { X = -20, Z = 50, Flat = true },
		{ X = 20, Z = 52, Flat = true }, { X = 60, Z = 11, Flat = true }, { X = 100, Z = 5, Flat = false } }, 0)
	check(#deck == 2 and deck[1].X == -100 and deck[2].X == -50,
		"ride: riders sit on the flat low deck behind the gun, never under the barrel, on the turret roof or the glacis")
	local rearTurret = inf.DeckRows({ { X = -100, Z = 48, Flat = true }, { X = -60, Z = 50, Flat = true }, { X = 20, Z = 10, Flat = true }, { X = 60, Z = 10, Flat = true } }, -80)
	check(#rearTurret == 2 and rearTurret[1].X == 60, "ride: with the turret at the rear they sit on the front deck")
	local u = { Alive = true, Activated = true, Pos = Vector(0, 0, 0), Baseplate = bp, Order = { Type = "capture", Pos = Vector(9000, 0, 0) } }
	local sq = { Members = {} }
	check(inf.RideWant(sq, u, 10) == true, "ride: travelling out of contact to a far goal, the squad rides")
	u.Target = { Visible = true }
	check(inf.RideWant(sq, u, 10) == false, "ride: a visible target puts them on their feet")
	u.Target, u.Hit = nil, true
	check(inf.RideWant(sq, u, 10) == false, "ride: a vehicle under fire unloads")
	u.Hit = nil
	u.Pos = Vector(8000, 0, 0)
	check(inf.RideWant(sq, u, 10) == false, "ride: near the goal they get off")
	u.Pos, u.InHold = Vector(0, 0, 0), true
	check(inf.RideWant(sq, u, 10) == false, "ride: a vehicle that stopped unloads")
	u.InHold, u.Order.Type = nil, "retreat"
	check(inf.RideWant(sq, u, 10) == false, "ride: a retreating vehicle unloads")
	u.Order.Type, u.Alive = "capture", false
	check(inf.RideWant(sq, u, 10) == false, "ride: a dead vehicle unloads")
	u.Alive = true

	local function Npc(x, y)
		local n = { Valid = true, P = Vector(x, y or 0, 0), Hurt = 0 }
		n.IsValid = function() return true end
		n.GetPos = function(s) return s.P end
		n.SetPos = function(s, p) s.P = p end
		n.SetParent = function(s, p) s.Parent = p end
		n.GetLocalPos = function(s) return s.P end -- the stub baseplate sits at the world's origin
		n.SetLocalPos = function(s, p) s.P = p end
		n.SetMoveType = function(s, m) s.Move = m end
		n.GetMoveType = function(s) return s.Move or 10 end
		n.Ang = Angle(15, 40, -20)
		n.GetAngles = function(s) return s.Ang end
		n.SetAngles = function(s, a) s.Ang = a end
		n.SetLocalAngles = function(s, a) s.Ang = a end
		n.SetNoDraw = function(s, v) s.Hidden = v end
		n.TakeDamage = function(s, d) s.Hurt = s.Hurt + d end
		n.SetLastPosition = function(s, p) s.Goal = p end
		n.SetSchedule = function() end
		n.StopGoal = function(s) s.Goal = nil end
		n.loco = { Step = 18, Grav = 1000, SetVelocity = function() end,
			GetStepHeight = function(l) return l.Step end, SetStepHeight = function(l, v) l.Step = v end,
			GetGravity = function(l) return l.Grav end, SetGravity = function(l, v) l.Grav = v end }
		return n
	end
	local clock, saved = 100, CurTime
	CurTime = function() return clock end
	local function Run(seconds)
		for _ = 1, math.floor(seconds / 0.05) do clock = clock + 0.05 inf.Climbing(clock) end
	end
	local near, far = Npc(300), Npc(2000)
	sq.Members = { near, far }
	inf.Mount(sq, u)
	check(not near.TW_Ride and near.Parent == nil and near.P.x == 300 and near.TW_Board and near.Goal and sq.Riding,
		"ride: a soldier by the vehicle is not put on it: he walks to his door")
	check(not far.TW_Board, "ride: a soldier far off is not called aboard")
	check(u.BoardUntil and u.BoardUntil > clock, "ride: the vehicle waits while a soldier walks to it")
	near.P = Vector(near.Goal.x, near.Goal.y, 0) -- walked there
	inf.Mount(sq, u)
	check(near.TW_Ride == u and near.Parent == bp, "ride: at the door he starts to climb")
	local before, jump = near.P, 0
	for _ = 1, 30 do
		clock = clock + 0.05 inf.Climbing(clock)
		jump, before = math.max(jump, near.P:Distance(before)), near.P
	end
	check(jump > 0 and jump < 25, "ride: he climbs to the seat a little at a time (largest step " .. math.floor(jump) .. " u)")
	check(near.TW_RideAt and near.P:Distance(near.TW_RideAt) < 1 and not near.TW_Board, "ride: and ends up on his seat")
	-- A NextBot steps up 18 u (and sinks) on his own while parented: seen live as riders jumping between top and hull.
	check(near.loco.Step == 0 and near.loco.Grav == 0, "ride: a seated soldier neither steps up nor falls")
	-- Live, the engine's legs gave seated riders speeds over 100000 u/s, which a dying rider's body took with it.
	local speed
	near.loco.SetVelocity = function(_, v) speed = v end
	inf.Climbing(clock)
	check(speed and speed:Length() == 0, "ride: a seated rider keeps no speed of his own")
	near.loco.SetVelocity = function() end
	near.P = Vector(near.P.x, near.P.y, near.P.z + 19)
	inf.Climbing(clock + 0.015)
	check(near.P:Distance(near.TW_RideAt) < 1, "ride: a rider moved off his seat is back on it the next tick")
	u.Vel = Vector(200, 0, 0)
	far.P = Vector(200, 0, 0)
	inf.Mount(sq, u)
	far.P = Vector(far.TW_Board and far.Goal.x or 0, far.TW_Board and far.Goal.y or 0, 0)
	clock = clock + 1
	inf.Mount(sq, u)
	check(not far.TW_Ride, "ride: nobody climbs onto a vehicle that is driving")
	u.Vel = nil
	inf.Mount(sq, u)
	Run(1.5)
	check(far.TW_Ride == u and far.TW_RideAt ~= nil, "ride: a straggler boards once it catches up and the vehicle stands")
	local savedSpot = inf.ClearSpot
	inf.ClearSpot = function(c, reach) return Vector(c.x + reach + 40, c.y, c.z) end
	before = near.P
	inf.Dismount(sq, u)
	check(near.Parent == bp and near.P:Distance(before) < 1 and not sq.Riding, "ride: getting off does not teleport him off his seat")
	jump = 0
	for _ = 1, 60 do
		clock = clock + 0.05 inf.Climbing(clock)
		jump, before = math.max(jump, near.P:Distance(before)), near.P
	end
	check(jump < 30, "ride: he climbs down a little at a time (largest step " .. math.floor(jump) .. " u)")
	check(not near.TW_Ride and near.Parent == nil and near.Hurt == 0 and (math.abs(near.P.y) > 40 or math.abs(near.P.x) > 110),
		"ride: dismounted soldiers stand beside the hull, not inside it")
	check(near.Move == 10 and near.Ang.p == 0 and near.Ang.r == 0, "ride: off the hull they stand upright with the movetype they boarded with")
	check(near.loco.Step == 18 and near.loco.Grav == 1000, "ride: on foot he steps and falls as before")
	near.P = Vector(300, 0, 0)
	inf.Mount(sq, u)
	check(not near.TW_Board, "ride: a man who just got off does not climb straight back on")
	local function Seat(man)
		man.P, man.TW_NoBoardUntil = Vector(300, 0, 0), nil
		inf.Mount(sq, u)
		man.P = Vector(man.Goal.x, man.Goal.y, 0)
		clock = clock + 1
		inf.Mount(sq, u)
		Run(1.5)
	end
	sq.Members = { near }
	Seat(near)
	u.Alive = false
	inf.Dismount(sq, u)
	Run(1)
	check(not near.TW_Ride and near.Parent == nil and near.Hurt > 0, "ride: off a dead vehicle they bail out hurt")
	u.Alive = true
	Seat(near)
	u.Baseplate = { Valid = false, IsValid = function() return false end }
	inf.Dismount(sq, u)
	check(not near.TW_Ride and near.Parent == nil, "ride: with the hull gone they are on foot at once")
	u.Baseplate = bp
	near.P = Vector(300, 0, 0)
	inf.Mount(sq, u)
	inf.Dismount(sq, u)
	check(not near.TW_Board and near.Goal == nil, "ride: a soldier still walking to it is let go")
	inf.ClearSpot = savedSpot
	-- The engine's child list need not start at 1: a hull's seats must all be found whatever its keys.
	local pod = { Valid = true, GetClass = function() return "prop_vehicle_prisoner_pod" end }
	local hull = { Valid = true, GetChildren = function() return { [0] = pod } end }
	check(#TW.Seats.Pods(hull) == 1, "ride: a seat in a child list keyed from 0 is found")
	-- The ground at a door is never the vehicle itself (a soldier would be sent, or set down, up on the hull).
	local savedTrace, filter, savedMask = util.TraceLine, nil, MASK_PLAYERSOLID
	MASK_PLAYERSOLID = 33636363
	util.TraceLine =function(data) if data.mask == MASK_PLAYERSOLID then filter = data.filter end return { Hit = false } end
	near.P, near.TW_NoBoardUntil, u.Alive, u.Baseplate = Vector(300, 0, 0), nil, true, bp
	sq.Members = { near }
	inf.Mount(sq, u)
	local part = { Valid = true, GetParent = function() return bp end, IsPlayer = function() return false end }
	local rock = { Valid = true, IsPlayer = function() return false end }
	bp.IsPlayer = rock.IsPlayer
	check(filter and not filter(part) and not filter(bp) and filter(rock), "ride: the ground trace passes through the vehicle")
	util.TraceLine, MASK_PLAYERSOLID = savedTrace, savedMask
	-- Vaulting: a low wall is vaulted, a vehicle never.
	local savedLine, savedHull, savedHorde, obstacle = util.TraceLine, util.TraceHull, TW.Horde, rock
	util.TraceLine = function(d)
		local o = d.output
		o.Hit, o.Entity, o.StartSolid, o.Fraction = false, nil, false, 1
		if d.start.z == 10 and d.endpos.z == 10 then o.Hit, o.Entity, o.Fraction = true, obstacle, 0.5
		elseif d.endpos.z < -100 then o.Hit, o.HitPos, o.HitNormal = true, Vector(d.endpos.x, d.endpos.y, 0), Vector(0, 0, 1) end
	end
	util.TraceHull = function(d) local o = d.output o.Hit, o.Entity, o.StartSolid = false, nil, false end
	TW.Horde = {}
	dofile(root .. "lua/tw/sv_infantry_vault.lua")
	local from, aim = Vector(0, 0, 0), Vector(200, 0, 0)
	check(TW.Horde.VaultPlan(near, from, aim, 112) ~= nil, "ride: a low wall is still vaulted")
	obstacle = { Valid = true, IsPlayer = function() return false end, GetClass = function() return "prop_physics" end,
		GetParent = function() return { Valid = true, GetClass = function() return "acf_baseplate" end } end }
	check(TW.Horde.VaultPlan(near, from, aim, 112) == nil, "ride: nobody vaults onto a vehicle")
	util.TraceLine, util.TraceHull, TW.Horde = savedLine, savedHull, savedHorde
	-- Climbing is a scramble, never the jump animation; seated he holds his weapon; on foot his own animation returns.
	local acts = { ACT_JUMP = 1, ACT_HL2MP_WALK_CROUCH_AR2 = 2, ACT_HL2MP_SIT_AR2 = 3 }
	local was = {}
	for name, id in pairs(acts) do was[name], _G[name] = _G[name], id end
	local played, stops = {}, 0
	near.SelectWeightedSequence = function() return 1 end
	near.StartActivity = function(_, act) played[#played + 1] = act near.Seq = act end
	near.GetSequence = function() return near.Seq end
	near.StopGoal = function(s) stops, s.Goal = stops + 1, nil end
	near.P = Vector(near.Goal.x, near.Goal.y, 0)
	clock = clock + 1
	inf.Mount(sq, u)
	Run(1.5)
	check(played[1] == 2 and played[#played] == 3, "ride: climbs with a crouching scramble, sits with his weapon")
	local before2 = stops
	inf.Dismount(sq, u)
	Run(1.5)
	check(played[#played] == 2 and stops > before2, "ride: down he scrambles, and on landing takes his own stance again")
	for name in pairs(acts) do _G[name] = was[name] end
	-- A vehicle that stops and starts must not have its soldiers hopping on and off: boarding waits for a calm spell.
	inf.CALM_S = calm
	inf.Dismount(sq, u)
	Run(3)
	near.P, near.TW_NoBoardUntil, near.TW_Board, sq.MountSeen = Vector(300, 0, 0), nil, nil, nil
	sq.Members = { near }
	inf.Mount(sq, u)
	check(calm and calm >= 3 and not near.TW_Board, "ride: nobody sets off to board the moment riding is wanted")
	for _ = 1, calm or 0 do clock = clock + 1 inf.Mount(sq, u) end
	check(near.TW_Board ~= nil, "ride: after a calm spell he walks to board")
	inf.Dismount(sq, u)
	clock = clock + 20
	near.TW_NoBoardUntil = nil
	inf.Mount(sq, u)
	check(not near.TW_Board, "ride: a break in wanting to ride starts the wait again")
	inf.CALM_S = calm
	-- Something too big for a seat (a Hunter, 100 tall) walks alongside.
	inf.CALM_S = 0
	clock = clock + 20
	near.P, near.TW_NoBoardUntil, near.TW_Board, near.TW_Ride = Vector(300, 0, 0), nil, nil, nil
	near.OBBMaxs = function() return Vector(24, 24, 100) end
	inf.Mount(sq, u)
	check(not near.TW_Board, "ride: a Hunter is not given a seat")
	near.OBBMaxs, inf.CALM_S = nil, calm
	-- A supply carrier's crate is pinned at a standing man's back: seated or inside he would leave it hanging in the air.
	inf.CALM_S = 0
	clock = clock + 20
	local drawn = true
	near.P, near.TW_NoBoardUntil, near.TW_Board, near.TW_Ride = Vector(300, 0, 0), nil, nil, nil
	near.TW_Crate = { Valid = true, SetNoDraw = function(_, hidden) drawn = not hidden end }
	sq.Members = { near }
	Seat(near)
	check(near.TW_Ride == u and not drawn, "ride: the supply crate on his back is hidden while he rides")
	drawn = true
	inf.Mount(sq, u)
	check(not drawn, "ride: a crate handed to a seated rider is hidden too")
	inf.Dismount(sq, u)
	Run(3)
	check(not near.TW_Ride and drawn, "ride: on his feet again his crate shows")
	near.TW_Crate, inf.CALM_S = nil, calm
	-- A turret laid on a distant contact would sweep through the men on the deck: it stays forward while they ride.
	inf.CALM_S = 0
	clock = clock + 20
	near.P, near.TW_NoBoardUntil, near.TW_Board, near.TW_Ride = Vector(300, 0, 0), nil, nil, nil
	sq.Members, u.DeckUntil = { near }, nil
	Seat(near)
	inf.Mount(sq, u)
	check((u.DeckUntil or 0) > clock, "ride: a vehicle knows it has men on its deck")
	local watching = { WatchAt = clock + 10, Watch = "contact" }
	check(TW.Units.Meta.WatchPoint(watching, clock) == "contact", "ride: with nobody on deck the turret watches contacts")
	watching.DeckUntil = clock + 2
	check(TW.Units.Meta.WatchPoint(watching, clock) == nil, "ride: with men on deck the turret stays forward")
	inf.Dismount(sq, u)
	Run(3)
	inf.CALM_S = calm
	CurTime = saved
	local soldier = io.open(root .. "lua/entities/tw_soldier.lua", "rb"):read("*a")
	check(soldier:find("moving = moving and not me.TW_Ride", 1, true) and soldier:find("if self.TW_Moving and not self.TW_Ride then", 1, true),
		"ride: a rider never runs or walks off his seat by animation")
	local src = io.open(root .. "lua/tw/sv_infantry_brain.lua", "rb"):read("*a")
	check(src:find("Inf.RideWant", 1, true) ~= nil, "ride: the escort brain decides riding")
	TW.Units.Threatened = savedThr
end
