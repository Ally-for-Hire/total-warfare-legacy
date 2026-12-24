-- How each side comes to the war (sv_arrive.lua): where its squads appear, what they do there, and who changes sides.
return function(check, root)
	local keys = { "Arrive", "Infantry", "Nav", "NearestEnemyBase", "SoldierWatched", "BasesHostile", "Every" }
	local saved, savedEnts, savedTimer, savedCur, savedUtil, savedFx, savedRemove, savedAngle = {}, ents, timer, CurTime, util, EffectData, SafeRemoveEntityDelayed, Angle
	for _, key in ipairs(keys) do saved[key] = TW[key] end
	local now, due, ticks = 0, {}, {}
	CurTime = function() return now end
	timer = { Simple = function(s, fn) due[#due + 1] = { now + s, fn } end, Create = function(id, s, _, fn) ticks[id] = { s, fn, now + s } end, Remove = function(id) ticks[id] = nil end }
	local function Run(to)
		while now < to do
			now = now + 0.25
			for i = #due, 1, -1 do if due[i][1] <= now then table.remove(due, i)[2]() end end
			for _, tick in pairs(ticks) do if tick[3] <= now then tick[3] = now + tick[1] tick[2](now) end end
		end
	end
	TW.Every = function(name, s, fn) timer.Create(name, s, 0, fn) end
	EffectData = function() return { SetOrigin = function() end, SetScale = function() end } end
	Angle = function() return { Forward = function() return Vector(1, 0, 0) end } end
	util = { Effect = function() end, TraceLine = function(t) return { Hit = true, HitPos = Vector(t.start.x, t.start.y, 0), HitNormal = { Angle = function() return { Right = function() end, RotateAroundAxis = function() end } end } } end }
	SafeRemoveEntityDelayed = function(ent) if ent then ent.Valid = ent.class ~= "prop_physics" and ent.Valid end end

	local can
	ents = { Create = function(class)
		can = { Valid = true, class = class, kv = {}, EntIndex = function() return 7 end, GetInternalVariable = function(self, name) return name == "m_bLanded" and self.landed or false end }
		for _, name in ipairs({ "SetAngles", "Spawn", "Activate", "SetModel", "SetCollisionGroup", "GetPhysicsObject" }) do can[name] = function() end end
		function can:SetPos(p) self.pos = p end
		function can:GetPos() return self.pos end
		function can:SetKeyValue(k, v) self.kv[k] = v end
		function can:Fire(input) self.fired = input end
		return can
	end }

	local sky, seen = true, function() return false end
	TW.Nav = { Ready = true, Comp = setmetatable({}, { __index = function() return 1 end }), Pos = {}, Outdoors = function() return sky end }
	function TW.Nav.Nearest(pos) TW.Nav.Pos[1] = Vector(pos.x, pos.y, 0) return 1 end
	TW.SoldierWatched = function(at) return seen(at) end
	TW.BasesHostile = function(a, b) return a ~= b end
	local function Base(x, kind) return { Valid = true, kind = kind, TWState = {}, GetPos = function() return Vector(x, 0, 0) end, DeleteOnRemove = function() end } end
	local home, foe = Base(0, "march"), Base(10000, "march")
	TW.NearestEnemyBase = function(base) return base == home and foe or home end
	local function Man(at, model)
		local m = { Valid = true, at = at, model = model or "models/humans/group03/male_04.mdl" }
		function m:GetPos() return self.at end
		function m:GetModel() return self.model end
		function m:Hold() self.TW_Held = true end
		function m:Surface() self.TW_Held = nil end
		return m
	end
	local Inf = { Squads = {}, Kinds = {}, UseBots = function() return true end, KindFor = function(base) return base.kind end, RelateAll = function() end }
	for _, way in ipairs({ "march", "raid", "canister", "burrow", "woodwork" }) do Inf.Kinds[way] = { Arrive = way } end
	function Inf.SpawnSquad(base, at, role)
		at = at or base:GetPos()
		local squad = { Base = base, Role = role, At = at, Members = { Man(at), Man(at) } }
		Inf.Squads[#Inf.Squads + 1] = squad
		return squad
	end
	function Inf.ForBase(base) local out = {} for _, s in ipairs(Inf.Squads) do if s.Base == base then out[#out + 1] = s end end return out end
	TW.Infantry = Inf
	dofile(root .. "lua/tw/sv_arrive.lua")
	local A = TW.Arrive

	local first, second = A.Bring(home), A.Bring(home)
	check(first.At.x < 0 and first.At == second.At and not first.Members[1].TW_Held, "arrive: a column marches in from behind its base, all on one road")
	seen = function() return true end
	home.TWState = {}
	check(A.Bring(home).At.x == 0, "arrive: nobody marches out of thin air in front of a player")
	seen = function() return false end
	home.kind = "raid"
	check(A.Bring(home).At.x > 5000, "arrive: a raid comes in on the enemy's side of the map")

	home.kind = "canister"
	local fell = A.Bring(home, nil, "rifle")
	check(can.class == "env_headcrabcanister" and can.kv.HeadcrabCount == "0" and can.fired == "FireCanister" and fell.At.x > 1000 and fell.At.x < 8000, "arrive: a canister falls between the bases")
	Run(6)
	check(fell.Members[1].TW_Held, "arrive: nobody climbs out before it lands")
	can.landed = true
	Run(10)
	check(not fell.Members[1].TW_Held and not fell.Members[2].TW_Held and next(ticks, next(ticks)) == nil, "arrive: then they all do")
	fell = A.Bring(home)
	can.Valid = false
	Run(16)
	check(not fell.Members[1].TW_Held, "arrive: a canister taken off the map leaves nobody stuck in it")
	sky, can = false, nil
	fell = A.Bring(home)
	Run(21)
	check(can.class == "prop_physics" and not fell.Members[1].TW_Held, "arrive: under a roof they dig themselves out")
	sky, home.kind = true, "burrow"
	check(math.abs(A.Bring(home).At.x) <= 700, "arrive: antlions first come up round their base")
	home.TWState.Deployed = true
	check(A.Bring(home).At.x > 2000, "arrive: and later under the front")

	-- Holes: whoever stands by one with no enemy near may use it, and a blast shuts it.
	local hole = A.Holes[1]
	Inf.Squads = { { Base = foe, Members = { Man(hole:GetPos()) } } }
	check(A.HeldHole(foe, foe:GetPos(), home:GetPos()) == hole and A.HeldHole(home, home:GetPos(), foe:GetPos()) == nil, "arrive: a hole is whoever's stands by it")
	A.HOLE_CHANCE = 2
	check(A.Bring(foe).At.x == hole:GetPos().x, "arrive: marchers come up through a hole they hold")
	A.HOLE_CHANCE = 0.5
	Inf.Squads[2] = { Base = home, Members = { Man(hole:GetPos()) } }
	check(A.HeldHole(foe, foe:GetPos(), home:GetPos()) == nil, "arrive: nobody climbs out into the enemy")
	Inf.Squads[2] = nil
	local function Blast(damage) hook.GetTable().EntityTakeDamage.TW_Hole(hole, { GetDamage = function() return damage end }) end
	Blast(100)
	check(A.HeldHole(foe, foe:GetPos(), home:GetPos()) == hole, "arrive: it takes some damage")
	Blast(60)
	check(A.HeldHole(foe, foe:GetPos(), home:GetPos()) == nil, "arrive: a good blast shuts it")

	-- The woodwork: out of the way of everybody.
	Inf.Squads, home.TW_Draw = {}, { Come = "woodwork" }
	home.kind = "march"
	local spots, close = {}, 0
	for i = 1, 5 do
		local at = A.Bring(home).At
		for _, other in ipairs(spots) do if at:Distance(other) < 1000 then close = close + 1 end end
		spots[i] = at
		close = close + (at:Distance(foe:GetPos()) < A.CLEAR_R and 1 or 0)
	end
	check(close == 0, "arrive: from the woodwork they come far apart, whatever kind drew it")
	home.TW_Draw = nil

	Inf.Squads = {}
	for i = 1, 6 do Inf.Squads[i] = { Base = foe, Order = {}, Members = { Man(Vector(i * 100, 0, 0)) } } end
	Inf.Squads[1].Captive = true
	local splinter = Base(0, "march")
	check(A.Defect(foe, splinter) == 1 and Inf.Squads[2].Base == splinter and Inf.Squads[2].Members[1].TW_Base == splinter and Inf.Squads[1].Base == foe and Inf.Squads[3].Base == foe,
		"arrive: a splinter group takes up to a third of the free squads, the nearest first")
	Inf.Squads = { { Base = foe, Members = { Man(Vector(0, 0, 0)) } } }
	check(A.Defect(foe, splinter) == 0, "arrive: an army of one squad does not split")

	for _, key in ipairs(keys) do TW[key] = saved[key] end
	ents, timer, CurTime, util, EffectData, SafeRemoveEntityDelayed, Angle = savedEnts, savedTimer, savedCur, savedUtil, savedFx, savedRemove, savedAngle
	hook.Remove("EntityTakeDamage", "TW_Hole")
end
