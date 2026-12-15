-- The Rival: what it decides (sv_rival_plan.lua, on ACF's round table) and the whole loop (sv_rival.lua) driven with a
-- scripted player: watched, answered out of sight, paid for, hunted, beaten, answered harder.
return function(check, root)
	local function Load(path, env)
		local chunk = assert(loadfile(root .. path))
		if env then setfenv(chunk, env) end
		return chunk()
	end

	-- a plain vector, only what sv_rival.lua asks of one
	local vValue = {}
	vValue.__index = vValue
	local function Vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vValue) end
	vValue.__add = function(a, b) return Vec(a.x + b.x, a.y + b.y, a.z + b.z) end
	vValue.__sub = function(a, b) return Vec(a.x - b.x, a.y - b.y, a.z - b.z) end
	vValue.__unm = function(a) return Vec(-a.x, -a.y, -a.z) end
	vValue.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return Vec(a.x * b, a.y * b, a.z * b) end
	vValue.__div = function(a, b) return Vec(a.x / b, a.y / b, a.z / b) end
	function vValue:LengthSqr() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
	function vValue:Length() return math.sqrt(self:LengthSqr()) end
	function vValue:GetNormalized() local l = self:Length() return l > 0 and self / l or Vec() end
	function vValue:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
	function vValue:DistToSqr(o) return (self - o):LengthSqr() end

	local tWx = {}
	local env = setmetatable({ TW = tWx }, { __index = _G })
	Load("lua/tw/sv_rounds_table.lua", env)
	Load("lua/tw/sv_rounds.lua", env)
	local rival = Load("lua/tw/sv_rival_plan.lua", env)

	-- the plan -----------------------------------------------------------------------------------------------------
	local function BestPen(class, tier)
		local weapon = class == "tank" and "Cannon" or "Autocannon"
		local caliber = (class == "tank" and { 75, 90, 105, 120 } or { 20, 25, 30, 35 })[tier + 1]
		local pick = tWx.Rounds.Pick(weapon, caliber, 1e9)
		if pick then return pick.pen, caliber, pick.ammo end
	end
	local opts = function(level) return { Level = level, BestPen = BestPen, Vehicles = true, Team = true } end
	check(rival.Plan({ Faces = {} }, opts(1)) == nil, "rival: nothing seen, nothing decided")
	local face, mm = rival.Weakest({ front = 120, side = 40, rear = 40 })
	check(face == "rear" and mm == 40, "rival: the thinnest seen face, rear on a tie")
	local p = rival.Plan({ Faces = { front = 300, side = 80 } }, opts(1))
	check(p.Team and not p.Vehicle and p.Face == "side", "rival: a thin side with no anti-infantry gun draws a missile team")
	p = rival.Plan({ Faces = { front = 300, side = 80 }, AntiInfantry = true }, opts(1))
	check(p.Vehicle and not p.Team and p.Vehicle.Pen >= 80 * rival.MARGIN, "rival: machine guns or HE draw a vehicle instead")
	check(p.Vehicle.Class == "ifv", "rival: the cheapest gun that gets through (an autocannon for 80 mm)")
	local p2 = rival.Plan({ Faces = { front = 300, side = 80 }, AntiInfantry = true }, opts(2))
	check(p2.Vehicle and p2.Head and p2.Vehicle.Pen >= 300 * rival.MARGIN, "rival: beaten once, it comes to beat the front")
	local p3 = rival.Plan({ Faces = { front = 300, side = 80 } }, opts(3))
	check(p3.Vehicle and p3.Team, "rival: beaten twice, vehicle and missile team together")
	local hard = rival.Plan({ Faces = { front = 5000, side = 5000, rear = 5000 } }, opts(1))
	check(hard.None and not hard.Vehicle and not hard.Team, "rival: armour nothing gets through is admitted, not faked")

	-- a front beyond every gun: a guided-missile carrier, from the first answer on
	local thick = { front = 995, side = 90 }
	local function Armed(level) local o = opts(level) o.AntiInfantry = true o.Carrier = { Class = "ifv", Tier = 1, Pen = 1400, Caliber = 150, Ammo = "HEAT", Missile = "X" } return o end
	p = rival.Plan({ Faces = thick, Heat = { front = 1170 }, AntiInfantry = true }, Armed(1))
	check(p.Vehicle and p.Vehicle.Missile == "X" and p.Head, "rival: a front no gun beats draws a missile carrier")
	p = rival.Plan({ Faces = thick, Heat = { front = 1500 }, AntiInfantry = true }, Armed(1))
	check(p.Vehicle and not p.Vehicle.Missile and not p.Head, "rival: a front the missile cannot beat either draws a gun for the side")
	p = rival.Plan({ Faces = { front = 80, side = 40 }, AntiInfantry = true }, Armed(2))
	check(p.Vehicle and not p.Vehicle.Missile, "rival: a front a gun beats needs no missiles")
	p = rival.Plan({ Faces = { side = 90 }, AntiInfantry = true }, Armed(1))
	check(p.Vehicle and not p.Vehicle.Missile, "rival: an unseen front buys no missiles")

	local o = opts(1)
	o.Loads = function(class, tier, mm) local w, c = "Autocannon", ({ 20, 25, 30, 35 })[tier + 1] local pick = tWx.Rounds.Pick(w, c, mm) return pick.pen, c, pick.ammo end
	local thin = rival.Plan({ Faces = { rear = 30 }, AntiInfantry = true }, o)
	check(thin.Vehicle.Ammo == "AP" and thin.Vehicle.Pen >= 30 * rival.MARGIN, "rival: it names the round really loaded (plain AP for thin armour)")

	p = rival.Plan({ Faces = { front = 300, side = 80 }, Heat = { side = 500 } }, opts(1))
	check(not p.Team, "rival: no missile team for a side that HEAT cannot get through, however thin it is to a shell")

	-- reading a hull: every part on the way to crew or ammo protects, however many there are -----------------------
	do
		local parts
		local matchup = { SERVER = true, TW = {}, IsValid = function(e) return e ~= nil end }
		matchup.util = { TraceLine = function(t)
			for _, e in ipairs(parts) do
				if t.filter(e) then return { Hit = true, Entity = e, HitPos = Vec(e.At, 0, 0) } end
			end
			return { Hit = false }
		end }
		matchup.ACF = { Check = function() return true end, GetConvexHits = function(e) return e.Hits end }
		Load("lua/tw/sv_matchup.lua", setmetatable(matchup, { __index = _G }))
		local function Part(class, at, ...)
			local hits = {}
			for _, h in ipairs({ ... }) do
				hits[#hits + 1] = { GeoThick = h[1], EntryPos = Vec(h[4] or at, 0, 0), ArmorType = { KineticMul = h[2], ChemicalMul = h[3] } }
			end
			return { At = at, Hits = hits, GetClass = function() return class end }
		end
		local function Read() return matchup.TW.Matchup.Through(function() return true end, Vec(0, 0, 0), Vec(1, 0, 0), 500) end
		parts = { Part("prop_physics", 10, { 5, 1, 1 }), Part("prop_physics", 30, { 5, 1, 1 }), Part("prop_physics", 50, { 10, 1, 1 }),
			Part("primitive_shape", 150, { 400, 1, 2 }, { 300, 1, 1, 400 }), Part("acf_engine", 180, { 100, 0.1, 0.3 }), Part("acf_crew", 220, { 50, 0.03, 0.03 }) }
		local kinetic, chemical, reaches = Read()
		check(reaches and math.abs(kinetic - 430) < 1e-6, "rival: armour is summed all the way to the crew, past thin trim (" .. tostring(kinetic) .. ")")
		check(math.abs(chemical - 850) < 1e-6, "rival: and apart for HEAT, the far plate beyond the crew not counted (" .. tostring(chemical) .. ")")
		parts = { Part("prop_physics", 10, { 20, 1, 1 }), Part("prop_physics", 400, { 90, 1, 1 }) }
		kinetic, chemical, reaches = Read()
		check(not reaches and kinetic == 20, "rival: a ray that meets no crew counts its near half only")
		parts = {}
		check(Read() == nil, "rival: a ray that meets nothing is no reading")
	end

	-- the loop -----------------------------------------------------------------------------------------------------
	local now, hooks, tick, sent, queue = 0, {}, nil, {}, {}
	local function Bool(v) return { GetBool = function() return v end, GetInt = function() return v and 2 or 0 end, GetFloat = function() return 40 end } end
	local points, spawnedSquads = 500, {}
	local base = { TWState = {}, Valid = true }
	function base:GetFactionName() return "Reds" end
	function base:GetPos() return Vec(20000, 20000, 0) end
	function base:GetAngles() return { y = 0 } end
	function base:GetPoints() return points end
	function base:SetPoints(v) points = v end
	function base:EntIndex() return 3 end
	local seat = { Valid = true }
	function seat:LocalToWorld(v) return v end
	function seat:WorldToLocal(v) return v end
	function seat:GetPos() return Vec(0, 0, 0) end
	function seat:GetForward() return Vec(1, 0, 0) end
	function seat:GetRight() return Vec(0, -1, 0) end
	function seat:EntIndex() return 9 end
	function seat:GetClass() return "acf_baseplate" end
	function seat:WorldSpaceAABB() return Vec(-120, -60, 0), Vec(120, 60, 90) end
	local plate = setmetatable({}, { __index = seat }) -- the baseplate, apart from the seat: its forward is +x
	local mg = setmetatable({ Caliber = 12.7, GetClass = function() return "acf_gun" end }, { __index = seat })
	local con = { ents = { [plate] = true, [mg] = true }, entsbyclass = { acf_baseplate = { [plate] = true } }, totalMass = 30000 }
	local alive, mounted = true, true
	local ply = { Valid = true }
	function ply:Alive() return alive end
	function ply:GetVehicle() return seat end
	function ply:EyePos() return Vec(0, 0, 64) end
	function ply:GetAimVector() return Vec(-1, 0, 0) end

	local eye = Vec(3000, 0, 50) -- the watcher stands ahead: it sees the front first
	local watcher = { Alive = true, Activated = true, Pos = eye, Base = base, Muzzle = function() return eye end }
	local hunter
	local units = { watcher }
	local armour = { front = 300, side = 60, rear = 40 }

	env.SERVER = true
	env.Vector = Vec
	env.IsValid = function(x) return type(x) == "table" and x.Valid == true end
	env.istable = function(x) return type(x) == "table" end
	env.CurTime = function() return now end
	env.MASK_SOLID_BRUSHONLY = 1
	env.util = { AddNetworkString = function() end, IsInWorld = function() return true end, TableToJSON = function(t) return t end,
		TraceLine = function(t) t.output.Hit = false end }
	env.net = { Start = function() end, WriteString = function(t) sent[#sent + 1] = t end, Send = function() end }
	env.timer = { Create = function(_, _, _, fn) tick = fn end, Remove = function() tick = nil end }
	env.hook = { Add = function(name, _, fn) hooks[name] = fn end }
	env.player = { GetAll = function() return { ply } end }
	env.table = setmetatable({ Copy = function(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end }, { __index = table })
	tWx.CV = { Enabled = Bool(true), Rival = Bool(true), ATSquads = Bool(true), ATSquadPrice = Bool(true), SupplyCap = { GetFloat = function() return 1200 end } }
	tWx.InWarVehicle = function() return mounted end
	tWx.PlayerHostileTo = function() return true end
	tWx.Print = function(m) sent.Errors = m print("  rival test error: " .. m) end
	tWx.Matchup = {
		Face = function(pos, fwd, from) local dx = from.x - pos.x local dy = from.y - pos.y return math.abs(dy) > math.abs(dx) and "side" or dx > 0 and "front" or "rear" end,
		Through = function(_, start)
			local mm = math.abs(start.y) > math.abs(start.x) and armour.side or start.x > 0 and armour.front or armour.rear
			return mm, mm * 2, true
		end,
		RoundPen = function() return 200 end,
	}
	tWx.FactionData = { List = { { Id = "reds", Name = "Reds" } } }
	tWx.Foundry = { StyleOf = function() return { Classes = { "tank", "ifv" } } end, TYPES = {}, Seed = function() return 7 end }
	tWx.Chassis = { GUNS = { tank = { weapon = "ACF.Guns.Cannon", calibers = { 75, 90, 105, 120 } }, ifv = { weapon = "ACF.Guns.Autocannon", calibers = { 20, 25, 30, 35 } } } }
	tWx.Quota = { CapNow = function() return 2 end, Used = function() return 0 end, Filled = function() return tWx.Filled or 0 end, GlobalCap = function() return 8 end }
	tWx.Vehicles = { Library = {}, Price = function() return 100 end, Enqueue = function(req) queue[#queue + 1] = req end }
	tWx.Units = { All = function() return units end, Create = function(b, entry)
		hunter = { Alive = true, Activated = true, Pos = Vec(20000, 20000, 0), Base = b, Entry = entry, Muzzle = function() return Vec(20000, 20000, 60) end,
			SetOrder = function(self, o) self.Order = o end }
		units[#units + 1] = hunter
		return hunter
	end }
	tWx.Infantry = { Squads = {}, Kinds = { rifle = {} }, KindFor = function() return "rifle" end, ConOf = function() return con end,
		SetOrder = function(squad, order) squad.Order = order end,
		SpawnSquad = function(_, pos) local squad = { Members = { { Valid = false } }, Pos = pos } spawnedSquads[#spawnedSquads + 1] = squad return squad end }
	function seat:GetAimVector() return Vec(1, 0, 0) end

	Load("lua/tw/sv_rival.lua", env)
	check(tick ~= nil, "rival: its timer is made")
	local function Run(seconds) for _ = 1, seconds * 2 do now = now + 0.5 tick() end end
	local function State() return tWx.Rival.Watch[ply] end

	mounted = false Run(2)
	check(State() == nil, "rival: a player on foot is not studied")
	tWx.Filled, base.TWState = 8, base.TWState or {} -- every vehicle slot taken until the hunter has been asked for
	mounted = true Run(5)
	check(State() and State().Faces.front == 300 and State().Faces.side == nil, "rival: only the face a fighter sees is learned")
	check(#queue == 0, "rival: it watches before it acts")
	eye.x, eye.y = 0, 3000 Run(10) -- the watcher moves round to the side
	check(#queue == 0 and base.TWState.RivalSlot == true, "rival: with every vehicle slot taken, the hunter claims the next one")
	tWx.Filled = 7 Run(3)
	check(base.TWState.RivalSlot == nil, "rival: the claim is dropped once the hunter is ordered")
	local state = State()
	check(state.Faces.side == 60 and state.Heat.side == 120, "rival: the side is learned once seen, with its HEAT figure")
	check(state.Plan and state.Plan.Vehicle and state.Plan.Face == "side", "rival: a gun heavy enough for infantry draws a hunter for the side")
	check(#queue == 1 and queue[1].Entry.Generated.Threat == 60 and queue[1].Entry.Generated.Version == 1, "rival: the hunter is ordered from the foundry for that armour")
	check(points < 500, "rival: the hunter is paid for")
	check(queue[1].SpotOK(Vec(20000, 20000, 0)) == true and queue[1].SpotOK(Vec(500, 0, 0)) == false, "rival: nothing is built where a player would see it")
	queue[1].OnSpawned({}, {})
	Run(6)
	check(hunter and hunter.Errand == "rival" and hunter.Order and hunter.Order.Type == "attack", "rival: the hunter is sent after the player")
	check(sent[#sent].Faces.side == 60 and sent[#sent].Weak == "side", "rival: the player is told what was learned")

	hunter.Alive, hunter.Stalled = false, true Run(2)
	check(State().Level == 1 and #queue == 2, "rival: a hunter that got stuck is built again, no harder")
	queue[2].OnSpawned({}, {})
	Run(6)
	hunter.Alive, hunter.LastAttacker, hunter.LastPly = false, { Base = base }, ply Run(2)
	check(State().Level == 2 and State().Phase == "beaten", "rival: killing the hunter raises the level")
	armour.front = 300
	Run(45)
	check(#queue == 3 and queue[3].Entry.Generated.Threat == 300, "rival: the next hunter is built to beat the front")
	queue[3].OnSpawned({}, {})
	Run(6)
	alive = false Run(2)
	check(State().Phase == "won" and hunter.Errand == nil, "rival: killing the player ends the hunt and frees the hunter")
	alive, mounted = true, false Run(60)
	check(State() == nil, "rival: long out of the vehicle, it forgets")
	check(sent.Errors == nil, "rival: no error on the way (" .. tostring(sent.Errors) .. ")")

	-- the front seen after the choice, while the side is still saving: the choice is made again
	env.ACF = { Missiles = { CreateSpec = function() return { BulletData = {}, Ammo = { GetPenetration = function() return 2000 end } } end } }
	tWx.Chassis.MISSILES = { hellfire = { id = "hellfire", label = "Hellfire", caliber = 180, standoff = 0, liner = 0.4 } }
	armour.front, armour.side = 700, 60
	units, points, alive, mounted = { watcher }, 0, true, true
	for i = #queue, 1, -1 do queue[i] = nil end
	eye.x, eye.y = 0, 3000 Run(30)
	check(State() and State().Plan and State().Plan.Vehicle and not State().Plan.Vehicle.Missile and #queue == 0, "rival: a side seen first buys a gun, once it can pay")
	eye.x, eye.y = 3000, 0 Run(5)
	check(State().Plan.Vehicle.Missile == "hellfire", "rival: a front seen before anything is built changes the choice")
	points = 5000 Run(5)
	check(#queue == 1 and queue[1].Entry.Generated.Missile == "hellfire", "rival: the missile carrier is what gets built")
	tWx.BasesHostile = function(a, b) return a ~= b end
	local function Man(x) return { Valid = true, GetPos = function() return Vec(x, 0, 0) end, Health = function() return 100 end } end
	-- a squad's Pos is an average (or the vehicle it guards): its men decide who is in the way
	local own, foe = { Base = base, Pos = Vec(5000, 0, 0), Members = { Man(5000), Man(300) } }, { Base = {}, Pos = Vec(-300, 0, 0), Members = { Man(-300) } }
	tWx.Infantry.Squads = { own, foe }
	queue[1].OnSpawned({}, {})
	Run(6)
	-- the walking graph ends close in on both sides (a map edge, a shore): a carrier still keeps its distance
	local nav, nodes = tWx.Nav, { Vec(0, 1374, 0), Vec(0, -1374, 0), Vec(4800, 900, 0), Vec(-4900, -900, 0) }
	tWx.Nav = { Ready = true, Pos = nodes, Nearest = function(at)
		local best, bestD
		for i, p in ipairs(nodes) do
			local d = (p.x - at.x) ^ 2 + (p.y - at.y) ^ 2
			if not bestD or d < bestD then best, bestD = i, d end
		end
		return best
	end }
	hunter.Order = nil
	Run(12)
	check(hunter.Order and hunter.Order.Pos:Length() >= 3500, "rival: a missile carrier never takes a goal close to its mark (" .. tostring(hunter.Order and math.floor(hunter.Order.Pos:Length())) .. " u)")
	-- ground hides the mark from the nearest points to the standoff: the carrier goes where it can see it, a little closer
	local strike = tWx.Strike
	tWx.Strike = { Blocks = function(from) return from.y > -2500 end }
	for i = 1, 12 do nodes[#nodes + 1] = Vec(-5000 + i * 3, 300 + i, 0) end
	nodes[#nodes + 1] = Vec(0, -2900, 0)
	hunter.Order = nil
	Run(12)
	check(hunter.Order and hunter.Order.Pos.y == -2900, "rival: a missile carrier takes a point that sees its mark over one that only measures right")
	tWx.Strike = strike
	-- parked on its point with nothing in sight, the carrier gives that point up
	hunter.Order = nil
	Run(6)
	local first = hunter.Order and hunter.Order.Pos
	hunter.Pos, hunter.Target = first, { Visible = true }
	Run(30)
	check(first and hunter.Order.Pos == first, "rival: a carrier that sees something from its point stays there")
	hunter.Target = nil
	Run(30)
	check(first and hunter.Order.Pos ~= first, "rival: a carrier parked blind takes another point")
	tWx.Nav = nav
	check(own.Order and own.Order.Type == "retreat" and own.Order.Pos:Length() >= 900, "rival: its own infantry stands clear of the carrier's mark")
	check(own.Order and (own.Order.Clear or 0) > 0, "rival: and is told to go even while it fights")
	check(own.Errand and own.Errand > now, "rival: the order holds against the squad's own tactics")
	check(foe.Order == nil, "rival: another side's infantry is not ordered about")

	-- the side that is hunting a player who attacked it does not forgive him mid-hunt
	local provoked = 0
	tWx.Attacked = function() return true end
	tWx.Provoke = function(who, b) if who == ply and b == base then provoked = provoked + 1 end end
	Run(10)
	check(provoked > 0, "rival: while it hunts a player who attacked it, its side stays hostile")
	tWx.Attacked = function() return false end
	provoked = 0
	Run(10)
	check(provoked == 0, "rival: a player who never attacked it is not provoked into a fight by the hunt")

	-- a much weaker face seen while still saving: the cheaper answer replaces the dear one
	units, points, alive, mounted = { watcher }, 0, true, false
	tWx.Infantry.Squads = {}
	Run(60)
	for i = #queue, 1, -1 do queue[i] = nil end
	env.ACF = nil
	armour.front, armour.side = 500, 60
	eye.x, eye.y, mounted = 3000, 0, true
	Run(30)
	check(State() and State().Plan and State().Plan.Face == "front" and #queue == 0, "rival: seen only head on, it answers the front")
	eye.x, eye.y = 0, 3000 Run(5)
	check(State().Plan.Face == "side" and #queue == 0, "rival: a far weaker side seen before anything is built changes the answer")

	-- what the player sees: nothing across the view he drives and aims by -------------------------------------------
	do
		local now, hooks, recv, texts, seated, eye, mode, message = 0, {}, nil, {}, true, Vec(-600, 0, 300), 1, nil
		local nop = function() end
		vValue.Normalize = nop -- the only direction drawn here is already of length 1
		function vValue:Distance(o) return (self - o):Length() end
		local cVec = Vec
		local root = { Valid = true, GetPos = function() return cVec(0, 0, 0) end,
			LocalToWorld = function(_, v) return cVec(v.x, v.y, v.z) end }
		local holo = { LIGHT = { 1, 2, 3 }, WARN = { 4, 5, 6 }, Calm = function() return true end, Flicker = function() return 1 end,
			PanelScale = function() return 0.14 end }
		local env = setmetatable({ TW = { Holo = holo, ClientCV = { RivalReadout = { GetInt = function() return mode end } } }, SERVER = false, Vector = cVec, Angle = nop, Color = nop, IsValid = function(e) return e ~= nil end,
			Entity = function() return root end, CurTime = function() return now end, EyePos = function() return cVec(eye.x, eye.y, eye.z) end,
			EyeAngles = function() return { y = 0 } end, istable = function(x) return type(x) == "table" end,
			LocalPlayer = function() return { InVehicle = function() return seated end } end,
			CreateClientConVar = function() return { GetInt = function() return mode end } end, GetConVar = nop, TEXT_ALIGN_CENTER = 1,
			net = { Receive = function(_, fn) recv = fn end, ReadString = function() return "" end },
			util = { JSONToTable = function() return message end },
			hook = { Add = function(name, _, fn) hooks[name] = fn end },
			cam = { Start3D2D = nop, End3D2D = nop, IgnoreZ = nop }, render = { DrawLine = nop },
			surface = { SetDrawColor = nop, DrawRect = nop, DrawOutlinedRect = nop },
			draw = { SimpleText = function(text) texts[#texts + 1] = text end },
		}, { __index = _G })
		Load("lua/tw/cl_rival.lua", env)
		local function Say(level, weak)
			message = { Phase = "ordering", Level = level, Weak = weak, Status = "Saving for it", Root = 1,
				Size = { x = 0, y = 0, z = 40, Along = 120, Across = 60, Height = 90, Fx = 1, Fy = 0 },
				Faces = { front = 1008, side = 129 }, Heat = { front = 1600, side = 420 }, Why = { "Weakest seen: side, 129 mm" } }
			recv()
		end
		local function Draw()
			texts = {}
			hooks.PostDrawTranslucentRenderables()
			return table.concat(texts, "\n")
		end
		Say(1, "side")
		local seen = Draw()
		check(seen:find("side", 1, true) and seen:find("129", 1, true) and not seen:find("Weakest seen", 1, true) and not seen:find("FRONT", 1, true),
			"rival: in the seat, one small card, no plates or panel over the tank")
		now = 8 Say(1, "side")
		check(Draw() == "", "rival: the card goes when nothing has changed")
		Say(2, "side")
		check(Draw() ~= "", "rival: it returns when something does")
		eye = Vec(0, 0, 60)
		check(Draw() == "", "rival: nothing at all from inside the hull, where the sights are")
		eye, seated = Vec(-600, 0, 300), false
		seen = Draw()
		check(seen:find("FRONT", 1, true) and seen:find("1008 mm", 1, true) and seen:find("HEAT 1600", 1, true) and seen:find("Weakest seen", 1, true),
			"rival: on foot, the full readout with the HEAT figure")
		seated, mode, now = true, 2, 30 Say(2, "side")
		check(Draw():find("Weakest seen", 1, true) ~= nil, "rival: 2 keeps the full readout in the seat")
		mode = 0
		check(Draw() == "", "rival: 0 shows none of it")
	end
end
