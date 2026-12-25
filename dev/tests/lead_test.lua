-- A player who leads soldiers. First the real mind (sv_mind.lua) on an open field: a squad in sight of an enemy, whose
-- leader walks away. Then leading itself (sv_escort.lua, sv_infantry_support.lua, sv_factions.lua): E, holding, pointing,
-- dying and walking off. Everything the files put into TW, hook and timer is taken out again.
return function(check, root)
	local saved, env = {}, { hook = hook, timer = timer, CurTime = CurTime, SysTime = SysTime, SERVER = SERVER, Vector = Vector, Angle = Angle, TestTrace = TestTrace }
	for name, value in pairs(TW) do saved[name] = value end
	local hooks = {}
	hook = {
		Add = function(name, id, fn) hooks[name] = hooks[name] or {} hooks[name][id] = fn end,
		Remove = function(name, id) if hooks[name] then hooks[name][id] = nil end end,
		Run = function(name, ...) for _, fn in pairs(hooks[name] or {}) do local result = fn(...) if result ~= nil then return result end end end,
	}
	timer = { Create = function() end, Simple = function() end, Remove = function() end, Exists = function() return false end }
	local vector = getmetatable(Vector())
	vector.GetNormalized = vector.GetNormalized or function(v) local len = v:Length() return len > 0 and v / len or Vector() end
	vector.LengthSqr = vector.LengthSqr or function(v) return v.x * v.x + v.y * v.y + v.z * v.z end
	vector.Length2D = vector.Length2D or function(v) return math.sqrt(v.x * v.x + v.y * v.y) end
	Vector = function(x, y, z) if type(x) == "table" then return env.Vector(x.x, x.y, x.z) end return env.Vector(x, y, z) end
	local now = 5000
	SERVER, CurTime, SysTime = true, function() return now end, function() return now end -- a clock that stands still in a tick: work is never cut by the machine's speed
	D_HT, D_NU, D_LI = D_HT or 1, D_NU or 4, D_LI or 3
	Color = Color or function(r, g, b) return { r = r, g = g, b = b } end
	local function Dial(v) return { GetInt = function() return v end, GetFloat = function() return v end, GetBool = function() return v ~= 0 end } end
	TW.CV = setmetatable({ Mind = Dial(64), MindTrace = Dial(0), PlayerFriend = Dial(0), HuntPlayers = Dial(0) }, { __index = saved.CV })
	TW.Infantry, TW.Ways, TW.Know = { Squads = {} }, nil, nil
	for _, name in ipairs({ "Mind", "Choose", "Belief", "Signal", "Cascade", "Place", "Predict", "Escort" }) do TW[name] = nil end
	for _, file in ipairs({ "sv_cascade", "sv_place", "sv_signal", "sv_predict", "sv_infantry_heat", "sv_infantry_hear", "sv_choose", "sv_belief", "sv_mind" }) do
		dofile(root .. "lua/tw/" .. file .. ".lua")
	end

	local count = 0
	local function Body(x, y)
		count = count + 1
		local body = { Valid = true, id = count, pos = Vector(x, y, 0), hp = 60 }
		function body:GetPos() return Vector(self.pos) end
		function body:WorldSpaceCenter() return self.pos + Vector(0, 0, 40) end
		function body:Health() return self.hp end
		function body:GetMaxHealth() return 60 end
		function body:EntIndex() return self.id end
		function body:GetForward() return Vector(1, 0, 0) end
		function body:GetEnemy() return self.Enemy end
		function body:SetEnemy(enemy) self.Enemy = enemy end
		function body:Disposition(other) return other.foe and D_HT or D_LI end
		function body:IsNPC() return false end
		function body:IsNextBot() return true end
		function body:IsPlayer() return false end
		function body:NextThink() end
		function body:StopGoal() self.Goal = nil end
		return body
	end

	TW.Units, TW.Intel = { All = function() return {} end }, {}
	dofile(root .. "lua/tw/sv_escort.lua")
	--- Ten seconds of a squad with this order: the leader (its place) walks 200 u/s along y, the enemy stands at (1800, 0).
	--- Returns how far the squad's middle ends from its leader, and whether the mind had the men.
	local function Walk(fields)
		TW.Mind.Squads = {}
		local foe, leader = Body(1800, 0), Vector(0, 0, 0)
		foe.foe = true
		local squad = { Members = {}, Pos = Vector(0, 0, 0), Base = { Valid = true, GetFactionName = function() return "Rebels" end }, Order = { Type = "move" } }
		for key, value in pairs(fields) do squad[key] = value end
		for i = 1, 4 do
			squad.Members[i] = Body(0, i * 60 - 150)
			squad.Members[i].TW_Squad, squad.Members[i].Enemy = squad, foe
		end
		TW.Infantry.Squads = { squad }
		local owned = 0
		for _ = 1, 660 do
			now = now + 1 / 66
			leader.y = leader.y + 200 / 66
			squad.Order.Pos = Vector(leader)
			if squad.EscortPly then TW.Escort.Lag(squad) end
			hook.Run("Think")
			local middle = Vector()
			for _, man in ipairs(squad.Members) do
				if man.TW_Mind then owned = owned + 1 end
				local to = man.TW_Mind and man.Goal or not man.TW_Mind and squad.Order.Pos
				local step = to and to - man.pos
				if step then
					local far = step:Length()
					man.pos = far > 230 / 66 and man.pos + step * (230 / 66 / far) or Vector(to)
				end
				middle = middle + man.pos / 4
			end
			squad.Pos = middle
		end
		return squad.Pos:Distance(leader), owned / (660 * 4)
	end
	local _, held = Walk({})
	check(held > 0.9, "lead: the mind owns men who know of an enemy (" .. held .. " of the time)")
	local behind = Walk({ EscortPly = {} })
	check(behind < 450, "lead: a squad in sight of the enemy keeps up with the player who leads it (" .. math.floor(behind) .. " u behind)")

	-- Leading ------------------------------------------------------------------------------------------------------------
	OBS_MODE_NONE, MOVETYPE_WALK, MOVETYPE_NOCLIP = OBS_MODE_NONE or 0, MOVETYPE_WALK or 2, MOVETYPE_NOCLIP or 8
	Angle = function(_, yaw)
		local turn = math.rad(yaw)
		return { Forward = function() return Vector(math.cos(turn), math.sin(turn), 0) end, Right = function() return Vector(math.sin(turn), -math.cos(turn), 0) end }
	end
	local said, inf = {}, TW.Infantry
	inf.Attach = function(squad, unit) squad.Escort = unit end
	inf.SetOrder = function(squad, order) squad.Order = order end
	inf.Occupy = { Say = function(man, what) said[#said + 1] = { man = man, what = what } end }
	inf.ATVisible = function() return true end
	TW.Units, TW.Intel, TW.NotifyPlayer, TW.Wake = { All = function() return {} end }, { For = function() return { See = function() end } end }, function() end, function() end
	TW.Bases = {}
	for _, file in ipairs({ "sv_factions", "sv_escort", "sv_infantry_support" }) do dofile(root .. "lua/tw/" .. file .. ".lua") end
	local escort = TW.Escort

	local function Base(id)
		local base = { Valid = true, GetPersistID = function() return id end, GetAlliance = function() return 0 end, GetFactionName = function() return id end }
		TW.RegisterBase(base)
		return base
	end
	local mine, theirs = Base("mine"), Base("theirs")
	local function Squad(base, x, y)
		local squad = { Id = #inf.Squads + 1, Base = base, Members = {}, Pos = Vector(x, y, 0) }
		for i = 1, 3 do
			squad.Members[i] = Body(x + i * 30, y)
			squad.Members[i].TW_Squad = squad
		end
		inf.Squads[#inf.Squads + 1] = squad
		return squad
	end
	local function Player(x, y)
		local ply = Body(x, y)
		ply.vel, ply.yaw, ply.alive, ply.move = Vector(), 0, true, MOVETYPE_WALK
		function ply:IsPlayer() return true end
		function ply:Alive() return self.alive end
		function ply:InVehicle() return false end
		function ply:GetVelocity() return self.vel end
		function ply:EyeAngles() return { y = self.yaw } end
		function ply:GetObserverMode() return OBS_MODE_NONE end
		function ply:GetMoveType() return self.move end
		function ply:GetShootPos() return self.pos + Vector(0, 0, 64) end
		function ply:GetAimVector() return self.aim or Vector(1, 0, 0) end
		function ply:GetInfoNum(name) return name == "tw_order_key" and self.key or 0 end
		function ply:Nick() return "Player" end
		function ply:SetPos(pos) self.pos = pos end
		return ply
	end
	--- S seconds of ply walking at Vel, the squads thinking once a second and reaching their goals at once.
	local function Pass(ply, s, vel)
		ply.vel = vel or Vector()
		for _ = 1, s do
			now, ply.pos = now + 1, ply.pos + ply.vel
			for _, squad in ipairs(inf.Squads) do if escort.Think(squad, now) then squad.Pos = Vector(squad.Order.Pos) end end
		end
	end
	local function Fresh()
		inf.Squads, said = {}, {}
		return Player(0, 0), Squad(mine, 200, 0)
	end
	--- The player presses the order key looking along Aim; the world is hit at At, or nowhere.
	local function Point(ply, aim, at)
		ply.aim, now = aim, now + 10
		TestTrace = function(t, o) o.Hit, o.Fraction, o.HitPos = at ~= nil, at and 0.5 or 1, at or t.endpos return o end
		hook.Run("PlayerButtonDown", ply, 109)
		TestTrace = env.TestTrace
		Pass(ply, 1)
	end
	local walk = Vector(200, 0, 0)

	local ply, squad = Fresh()
	escort.Use(ply, squad.Members[2])
	check(TW.PlayerBase(ply) == mine and squad.EscortPly == ply, "lead: E on a soldier puts the player on his side and his squad behind the player")
	check(#said == 1 and said[1].man == squad.Members[2] and said[1].what == "follow", "lead: the man answers")
	Pass(ply, 5, walk)
	local off = squad.Order.Pos - ply.pos
	check(off:Length() < 500 and math.abs(off.y) > 100, "lead: the squad keeps beside the player, out of the line of aim (" .. off.x .. ", " .. off.y .. ")")
	Pass(ply, 5)
	local order = squad.Order
	Pass(ply, 5)
	check(squad.Halt and squad.Order == order, "lead: when the player stops the squad takes up positions, under one order while he stands")
	escort.Use(ply, squad.Members[1])
	local spot = Vector(squad.Pos)
	Pass(ply, 80, walk)
	check(said[2].what == "hold" and squad.EscortPly == ply and squad.Halt and squad.Order.Pos == spot, "lead: E again, and the squad holds where it is however far the player goes")
	escort.Use(ply, squad.Members[1])
	Pass(ply, 2, walk)
	check(said[3].what == "follow" and not squad.Halt and squad.Order.Pos:Distance(ply.pos) < 500, "lead: and E once more brings it along")

	ply, squad = Fresh()
	local second, foe, other = Squad(mine, 0, 300), Squad(theirs, 5000, 0), Player(50, 0)
	escort.Use(ply, squad.Members[1])
	escort.Use(ply, second.Members[1])
	Pass(ply, 5, walk)
	check(#escort.Led(ply) == 2 and squad.Order.Pos.y < ply.pos.y and second.Order.Pos.y > ply.pos.y, "lead: a second squad joins the first, one on each side of the player")
	TW.Join(other, mine)
	escort.Use(other, squad.Members[1])
	escort.Use(ply, foe.Members[1])
	check(squad.EscortPly == ply and not squad.HoldPos and not foe.EscortPly and TW.PlayerBase(ply) == mine, "lead: another player's squad and the enemy's do not listen")

	ply.pos = Vector(0, 0, 0)
	Point(ply, Vector(0, 1, 0), Vector(1500, 900, 0))
	check(not squad.HoldPos, "lead: the order key is the player's own setting")
	ply.key = 109
	Point(ply, Vector(0, 1, 0), Vector(1500, 900, 0))
	check(squad.HoldPos == Vector(1500, 900, 0) and second.Order.Pos == squad.HoldPos and squad.Halt and said[#said].what == "sent", "lead: pointing at the ground sends every squad there to hold it")
	Point(ply, Vector(1, 0, 0))
	check(squad.SpotTarget == foe and squad.Order.Pos == foe.Pos and not squad.Halt, "lead: pointing at an enemy sends them at him")
	Point(ply, Vector(0, 0, -1), Vector(100, 0, 0))
	check(not squad.HoldPos and not squad.SpotTarget and squad.Order.Pos:Distance(ply.pos) < 800, "lead: pointing at his feet calls them back, off the enemy too")

	Pass(ply, 5)
	ply.alive = false
	Pass(ply, 25)
	check(squad.EscortPly == ply and squad.Halt, "lead: a fallen leader's squad waits where he fell")
	ply.alive = true
	Pass(ply, 2)
	ply.alive = false
	Pass(ply, 25)
	check(squad.EscortPly == ply, "lead: back in time, they are his again")
	Pass(ply, 10)
	check(not squad.EscortPly and not squad.Order and not squad.Halt and not squad.Place, "lead: too long gone, and the squad goes back to its general with nothing left of him")

	ply, squad = Fresh()
	squad.BrokenUntil = now + 30
	escort.Use(ply, squad.Members[1])
	check(not squad.BrokenUntil and squad.Order.Type == "escort_player", "lead: E stops a squad that runs")
	ply.pos = Vector(20000, 0, 0)
	for _ = 1, 40 do now = now + 1 escort.Think(squad, now) end -- it gets no nearer
	check(not squad.EscortPly, "lead: a player who is gone for good leads nobody")

	TestTrace = function(t, o) -- a wall on the right, floor everywhere
		local wall = t.start.z == t.endpos.z and t.endpos.y < -100
		o.Hit, o.Fraction, o.HitPos = wall or t.start.z ~= t.endpos.z, wall and 0.4 or 1, Vector(t.endpos.x, t.endpos.y, 0)
		return o
	end
	ply = Player(0, 0)
	check(math.abs(inf.SupportGoal(ply, 1).y) < 0.3 * 260, "lead: beside a wall the squad's place is on this side of it")
	TestTrace = function(t, o) o.Hit, o.Fraction, o.HitPos = false, 1, t.endpos return o end
	check(inf.SupportGoal(ply, 1) == ply.pos, "lead: with no floor beside the player they come to him")

	-- Coming back ----------------------------------------------------------------------------------------------------------
	local taken, left, home, map = 0, nil, Vector(-3000, 0, 0), Vector(9999, 0, 0)
	TW.Draw = { Left = function() return left end, Take = function(_, n) taken = taken + n end }
	TW.Asleep, TW.CV.Respawn = false, Dial(1)
	mine.GetPos = function() return home end
	inf.ClearSpot = function(center) return center + Vector(0, 50, 0) end
	--- Ply falls at At; returns where he stands once the map has spawned him, and how many men that cost his side.
	local function Die(ply, at)
		ply.pos = Vector(at)
		hook.Run("PlayerDeath", ply)
		ply.pos, taken = map, 0
		hook.Run("PlayerSpawn", ply)
		return ply.pos, taken
	end
	ply, squad = Fresh()
	check(Die(ply, Vector()) == map, "back: a player on no side comes back where the map puts players")
	TW.Join(ply, mine)
	local where, cost = Die(ply, Vector(4000, 0, 0))
	check(where == home + Vector(0, 50, 0) and cost == 1, "back: a player on a side comes back at its base, one of its men")
	escort.Use(ply, squad.Members[1])
	where, cost = Die(ply, Vector(4000, 0, 0))
	check(where == squad.Members[3].pos + Vector(0, 50, 0) and cost == 1, "back: one who leads comes back beside the man nearest to where he fell")
	squad.Members[3].TW_Down = true
	check(Die(ply, Vector(4000, 0, 0)) == squad.Members[2].pos + Vector(0, 50, 0), "back: not beside a man who lies wounded")
	left = 0
	where, cost = Die(ply, Vector())
	check(where == map and cost == 0, "back: with no men to come the side cannot send him")
	left, mine.TW_FallAt = 10, 1
	check(Die(ply, Vector()) == map, "back: nor once its base has fallen")
	mine.TW_FallAt, TW.CV.Respawn = nil, Dial(0)
	check(Die(ply, Vector()) == map, "back: nor with tw_respawn 0")
	TW.CV.Respawn, ply.pos = Dial(1), map
	hook.Run("PlayerSpawn", ply)
	check(ply.pos == map, "back: a spawn without a death is left alone")

	local man, step, simple = squad.Members[2], nil, timer.Simple
	timer.Simple = function(_, fn) step = fn end
	COLLISION_GROUP_WEAPON = COLLISION_GROUP_WEAPON or 11
	man.group, man.pos, ply.pos = 0, Vector(), Vector(30, 0, 0)
	function man:OBBMaxs() return Vector(13, 13, 72) end
	function man:GetCollisionGroup() return self.group end
	function man:SetCollisionGroup(group) self.group = group end
	local function Bump() step = nil escort.Pass(man, ply) if step then step() end return man.group end
	local side = TW.PlayerBase
	TW.PlayerBase = function() return foe.Base end
	check(Bump() == 0, "pass: a man blocks a player of another side")
	TW.PlayerBase = function() return mine end
	man.TW_Down = true
	check(Bump() == 0, "pass: one who lies wounded keeps the group he has")
	man.TW_Down = nil
	check(Bump() == COLLISION_GROUP_WEAPON, "pass: a man of the player's side lets him through")
	step()
	check(man.group == COLLISION_GROUP_WEAPON, "pass: and stays so while the player is in him")
	ply.pos = Vector(80, 0, 0)
	step()
	check(man.group == 0 and not man.TW_Pass, "pass: then he is solid again, and can be bumped into anew")
	timer.Simple, TW.PlayerBase = simple, side

	for name in pairs(TW) do TW[name] = nil end
	for name, value in pairs(saved) do TW[name] = value end
	hook, timer, CurTime, SysTime, SERVER, Vector, Angle, TestTrace = env.hook, env.timer, env.CurTime, env.SysTime, env.SERVER, env.Vector, env.Angle, env.TestTrace
end
