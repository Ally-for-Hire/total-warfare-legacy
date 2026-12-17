-- Haul (sv_haul.lua, F2): a piece is bought at the depot, fetched, carried and set by a man, and fixed after he has
-- worked at it. Killing the man leaves the piece where it fell and stops the work; another man picks it up. Every piece
-- is counted from purchase to fixed or lost. Run through dev/tests/run_tests.lua; entities and men are tables here.
return function(check, root)
	local realTime, realAngle, realLerp, realSched, realPlayer = CurTime, Angle, LerpAngle, SCHED_FORCED_GO_RUN, player
	local t = 1000
	CurTime = function() return t end
	Angle = function(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
	LerpAngle = function(f, a, b) return { p = a.p + (b.p - a.p) * f, y = a.y + (b.y - a.y) * f, r = a.r + (b.r - a.r) * f } end
	SCHED_FORCED_GO_RUN = 7
	local watched = 0 -- every way the haul could ask about a player counts here
	player = { GetAll = function() watched = watched + 1 return {} end, GetHumans = function() watched = watched + 1 return {} end }
	dofile(root .. "lua/tw/sv_haul.lua")
	local h = TW.Haul
	h.Log, h.Stats, h.Jobs = {}, { Bought = 0, Fixed = 0, Lost = 0 }, {}

	local function Ph(ent)
		return { Valid = true, EnableMotion = function(_, on) ent.Frozen = not on end, EnableGravity = function(_, on) ent.Gravity = on end,
			EnableCollisions = function(_, on) ent.Collides = on end, SetVelocity = function() end, Wake = function() end }
	end
	local function Piece(x, y)
		local ent = { Valid = true, Pos = Vector(x, y, 0), Ang = Angle(0, 0, 0), Frozen = false, Solid = true, Gravity = true, Collides = true }
		ent.Phys = Ph(ent)
		function ent:GetPos() return self.Pos end
		function ent:GetAngles() return self.Ang end
		function ent:SetPos(v) self.Pos = Vector(v.x, v.y, v.z) end
		function ent:SetAngles(a) self.Ang = a end
		function ent:SetParent(p) self.Parent = p end
		function ent:SetNotSolid(on) self.Solid = not on end
		function ent:GetPhysicsObject() return self.Phys end
		function ent:OBBMins() return Vector(-8, -50, 0) end
		function ent:OBBMaxs() return Vector(8, 50, 40) end
		function ent:EmitSound() self.Knocks = (self.Knocks or 0) + 1 end
		function ent:Remove() self.Valid, self.Removed = false, true end
		return ent
	end
	local function Man(x, y)
		local man = { Valid = true, Pos = Vector(x, y, 0), Hp = 100, Yaw = 0 }
		function man:GetPos() return self.Pos end
		function man:GetAngles() return Angle(0, self.Yaw, 0) end
		function man:Health() return self.Hp end
		function man:GetClass() return "tw_soldier" end
		function man:SetLastPosition(v) self.Wants = v end
		function man:SetSchedule() self.Goal = self.Wants end
		function man:LocalToWorld(v)
			local c, s = math.cos(math.rad(self.Yaw)), math.sin(math.rad(self.Yaw))
			return Vector(self.Pos.x + v.x * c - v.y * s, self.Pos.y + v.x * s + v.y * c, self.Pos.z + v.z)
		end
		return man
	end
	-- A man runs at his goal at 200 u/s, turning to face it, and stops 120 u short of it, as a soldier does.
	local function Walk(man, dt)
		if man.Hp <= 0 or not man.Goal then return end
		local d = man.Goal - man.Pos
		d.z = 0
		local len = d:Length()
		if len <= 120 then return end
		man.Yaw = math.deg(math.atan2(d.y, d.x))
		local step = math.min(200 * dt, len - 120)
		man.Pos = man.Pos + d * (step / len)
	end
	local function Run(secs, men, each)
		for _ = 1, secs * 10 do
			t = t + 0.1
			for _, man in ipairs(men) do Walk(man, 0.1) end
			h.Tick(t)
			if each then each() end
		end
	end
	local owner = { Valid = true }
	local site = { Cell = 1 }
	local to, ang = Vector(600, 0, 0), Angle(0, 90, 0)
	local function Fixed3(a, b) return (a - b):Length() end

	-- 1. A whole haul, watched tick by tick. The piece is in a man's hands from the first tick (no man, no piece), is
	-- never frozen or parented while it travels, never moves faster than a man runs plus a margin, is always within a
	-- man's reach while it moves, and is fixed only after he has stood at it for the working time.
	local ent, man = Piece(0, 0), Man(60, 30)
	local fixed, states, last, worst, worst02, farMove, froze, parented = 0, {}, nil, 0, 0, 0, false, false
	local job = h.Start(ent, owner, site, man, to, ang, function() fixed = fixed + 1 end)
	check(job and h.Count(owner) == 1 and h.ByMan[man] == job and ent.TW_Haul == job, "haul: a bought piece is a job of one man, counted in transit")
	check(job and job.State == "carried" and not ent.Solid, "haul: it is in his hands from the first moment, not solid, nobody else's to take")
	local setAt, fixedAt, hist = nil, nil, {}
	last = ent:GetPos()
	Run(120, { man }, function()
		local at = ent:GetPos()
		local step = Fixed3(at, last)
		worst = math.max(worst, step)
		hist[#hist + 1] = at
		if #hist > 2 then worst02 = math.max(worst02, Fixed3(at, hist[#hist - 2]) / 0.2) end
		if step >= 2 and Fixed3(at, man.Pos) > h.REACH and not job.Done then farMove = math.max(farMove, Fixed3(at, man.Pos)) end
		last = at
		if not job.Done and ent.Frozen then froze = true end
		if ent.Parent then parented = true end
		if states[#states] ~= job.State then states[#states + 1] = job.State end
		if job.State == "set" and not setAt then setAt = t end
		if job.Done and not fixedAt then fixedAt = t end
	end)
	check(table.concat(states, ">") == "carried>set", "haul: carried, then set down (" .. table.concat(states, ">") .. ")")
	check(worst <= h.STEP_MAX + 0.01, "haul: the piece never jumps: the largest step in one tick is " .. math.floor(worst) .. " u")
	check(worst02 <= 400, "haul: no sample 0.2 s apart sees it faster than 400 u/s (" .. math.floor(worst02) .. ")")
	check(farMove == 0, "haul: it only moves with a man within reach of it (" .. math.floor(farMove) .. ")")
	check(not froze and not parented, "haul: it is neither frozen nor parented until it is fixed")
	check(fixed == 1 and job.Done and ent.Frozen and ent.Solid and ent.Gravity and ent.Collides and ent.TW_Haul == nil, "haul: fixed once, frozen, solid again")
	check(setAt and fixedAt and fixedAt - setAt >= h.WORK_S - 0.3, "haul: working time at the slot before it is fixed, not at once")
	check(ent:GetPos():Distance(to) < 2, "haul: it ends at its slot")
	check(h.Stats.Bought == 1 and h.Stats.Fixed == 1 and h.Count(owner) == 0 and not h.ByMan[man], "haul: counted from purchase to fixed, the man free again")
	check(watched == 0, "haul: nothing asked who is watching")

	-- 1b. No man at the piece, no piece: a man out of reach or one who is down is given none, and nothing is counted.
	local before0 = h.Stats.Bought
	local lone, farMan, downMan = Piece(0, 0), Man(400, 0), Man(10, 0)
	downMan.Hp = 0
	check(h.Start(lone, owner, site, farMan, to, ang) == nil and h.Start(lone, owner, site, downMan, to, ang) == nil, "appear: a piece is given only to a living man standing at it")
	check(h.Stats.Bought == before0 and h.Count(owner) == 0 and lone.TW_Haul == nil, "appear: nothing is bought, nothing counted, the piece is not a job")

	-- 1c. A man who turns on the spot every tick cannot fling the piece: it follows at a bounded speed and stays in reach.
	local spinPiece, spinner = Piece(0, 0), Man(40, 0)
	local spinJob = h.Start(spinPiece, owner, site, spinner, Vector(5000, 0, 0), ang)
	local at0, spinWorst, spinFar = spinPiece:GetPos(), 0, 0
	for _ = 1, 40 do
		t = t + 0.1
		spinner.Yaw = spinner.Yaw + 90
		h.Tick(t)
		local at = spinPiece:GetPos()
		spinWorst, spinFar, at0 = math.max(spinWorst, Fixed3(at, at0)), math.max(spinFar, Fixed3(at, spinner.Pos)), at
	end
	check(spinWorst <= h.STEP_MAX + 0.01 and spinFar <= h.REACH, "haul: a man turning 90 degrees a tick does not fling it (" .. math.floor(spinWorst) .. " u a tick, " .. math.floor(spinFar) .. " u from him)")
	h.Lose(spinJob, "retired")

	-- 2. The carrier falls halfway: the piece stays where it fell, loose, and nothing works it.
	ent, man = Piece(0, 0), Man(60, 30)
	fixed = 0
	job = h.Start(ent, owner, site, man, to, ang, function() fixed = fixed + 1 end)
	Run(60, { man }, function() if job.State == "carried" and not job.Placing and ent:GetPos().x > 250 then man.Hp = 0 end end)
	local fell = ent:GetPos()
	check(job.State == "loose" and not job.Man and not ent.Parent and ent.Solid and not ent.Frozen and ent.Gravity and ent.Collides, "interrupt: the piece is loose where the carrier fell")
	check(fell.x > 200 and fell.x < 590, "interrupt: halfway (" .. math.floor(fell.x) .. ")")
	Run(120, { man })
	check(ent:GetPos():Distance(fell) < 1 and fixed == 0 and job.Work == 0 and not job.Done, "interrupt: with nobody the piece does not move and the work does not go on")
	check(#h.Idle() == 1 and h.Idle()[1] == job and h.Count(owner) == 1, "interrupt: it is listed as waiting for a man, still counted")
	local dead = Man(0, 0)
	dead.Hp = 0
	check(not h.Take(job, dead), "interrupt: a dead man cannot take it up")
	local second = Man(fell.x - 400, 0)
	check(h.Take(job, second) and job.Man == second and not h.Take(job, Man(1, 1)), "interrupt: another living man takes it, and only one")
	Run(0.5, { second })
	check(job.State == "loose" and ent:GetPos():Distance(fell) < 1, "interrupt: he has to walk to it first; it does not come to him")
	Run(120, { second })
	check(fixed == 1 and job.Done and ent:GetPos():Distance(to) < 2, "interrupt: the second man carries it to its slot and it is fixed")

	-- 2b. The carrier is taken out of the world mid-carry (removed, not killed): the same.
	ent, man = Piece(0, 0), Man(60, 30)
	job = h.Start(ent, owner, site, man, to, ang)
	Run(1.2, { man })
	local lifted = ent:GetPos()
	check(job.State == "carried" and lifted.x > 100 and lifted.x < 500, "interrupt: carried a good way before he goes (" .. math.floor(lifted.x) .. ")")
	man.Valid = false
	hook.GetTable().EntityRemoved.TW_Haul(man)
	Run(30, { man })
	check(job.State == "loose" and not job.Man and ent.Solid and not ent.Frozen and Fixed3(ent:GetPos(), lifted) <= h.STEP_MAX + 0.01, "interrupt: a removed carrier lets go; the piece does not move after")
	h.Lose(job, "retired")

	-- 3. The man dies while working: the work stops where it is, and goes on only when another man stands at it.
	ent, man = Piece(550, 0), Man(560, 0)
	fixed = 0
	job = h.Start(ent, owner, site, man, Vector(550, 0, 0), ang, function() fixed = fixed + 1 end)
	Run(20, { man }, function() if job.State == "set" and job.Work > 2 and man.Hp > 0 then man.Hp = 0 end end)
	local done = job.Work
	check(job.State == "set" and done > 2 and done < h.WORK_S and not job.Man, "interrupt: the man falls mid-work; the piece waits, set but not fixed")
	Run(60, { man })
	check(job.Work == done and fixed == 0 and not ent.Frozen, "interrupt: no man, no work: the progress does not move (" .. job.Work .. ")")
	local third = Man(500, 0)
	check(h.Take(job, third), "interrupt: a living man takes the half-done piece")
	Run(30, { third })
	check(fixed == 1 and ent.Frozen and (job.Work >= h.WORK_S), "interrupt: he finishes it and it is fixed")

	-- 3b. A worker who leaves at 0.6 s leaves a piece that is not fixed, and one who only paces about it does not fix it.
	ent, man = Piece(550, 0), Man(560, 0)
	fixed = 0
	job = h.Start(ent, owner, site, man, Vector(550, 0, 0), ang, function() fixed = fixed + 1 end)
	Run(20, { man }, function() if job.State == "set" and job.Work >= 0.5 and man.Pos.x < 5000 then man.Pos, man.Goal = Vector(9000, 0, 0), nil end end)
	check(job.State == "set" and job.Work > 0.3 and job.Work < 1.5 and fixed == 0, "work: a man who leaves at 0.6 s has worked about that long (" .. job.Work .. ")")
	Run(60, { man }, function() man.Pos, man.Goal = Vector(9000, 0, 0), nil end)
	check(fixed == 0 and not ent.Frozen and job.Work < 1.5, "work: and the piece is not fixed after he is gone")
	local pacer, pacePiece = Man(560, 0), Piece(550, 0)
	local paceJob = h.Start(pacePiece, owner, site, pacer, Vector(550, 0, 0), ang)
	local flip = 1
	Run(40, { pacer }, function()
		if paceJob.State == "set" then flip = -flip pacer.Pos = Vector(560 + (flip > 0 and 0 or 15), 0, 0) pacer.Goal = nil end
	end)
	check(paceJob.State == "set" and paceJob.Work < 1 and not paceJob.Done, "work: a man pacing at 150 u/s about it does no work (" .. paceJob.Work .. ")")
	h.Lose(paceJob, "retired")
	h.Lose(job, "retired")

	-- 3c. Every man of the side down: nothing moves, nothing is fixed, nothing new is bought.
	local crew, crewPieces, crewJobs = {}, {}, {}
	for k = 1, 3 do
		crew[k], crewPieces[k] = Man(60 + k, 30 * k), Piece(0, 30 * k)
		crewJobs[k] = h.Start(crewPieces[k], owner, site, crew[k], k == 3 and Vector(100, 90, 0) or to, ang)
	end
	Run(1, crew)
	for _, m in ipairs(crew) do m.Hp = 0 end
	local frozenAt = {}
	for k = 1, 3 do frozenAt[k] = crewPieces[k]:GetPos() end
	Run(60, crew)
	local still, anyFixed = true, false
	for k = 1, 3 do
		if Fixed3(crewPieces[k]:GetPos(), frozenAt[k]) > 0.5 then still = false end
		if crewJobs[k].Done or crewPieces[k].Frozen then anyFixed = true end
	end
	check(still and not anyFixed, "dead side: with every man down no piece moves and none is fixed")
	check(h.Start(Piece(0, 0), owner, site, crew[1], to, ang) == nil and h.Start(Piece(0, 0), owner, site, Man(900, 900), to, ang) == nil, "dead side: and no new piece is given to anyone but a man at it")
	for k = 1, 3 do h.Lose(crewJobs[k], "retired") end

	-- 3d. The same job with a player on the server and with none runs through the same states at the same times.
	local function Trace(withPlayer)
		player.GetAll = function() watched = watched + 1 return withPlayer and { {} } or {} end
		local e, m = Piece(0, 0), Man(60, 30)
		local j = h.Start(e, owner, site, m, to, ang)
		local out = {}
		Run(60, { m }, function() out[#out + 1] = j.State .. ":" .. math.floor(e:GetPos().x) .. ":" .. math.floor(j.Work * 10) end)
		return table.concat(out, ","), j.Done
	end
	local seen, doneSeen = Trace(true)
	local unseen, doneUnseen = Trace(false)
	check(seen == unseen and doneSeen and doneUnseen, "look away: the same states at the same times with a player on the server and with none")

	-- 4. Bounds and the count.
	local before = h.Stats.Bought
	local side, men, pieces = { Valid = true }, {}, {}
	for k = 1, h.TRANSIT_MAX do
		men[k], pieces[k] = Man(k, 0), Piece(0, k)
		check(h.Start(pieces[k], side, site, men[k], to, ang), "bounds: piece " .. k .. " of the side's cap is bought")
	end
	local extraMan, extra = Man(99, 0), Piece(0, 99)
	local refused, why = h.Start(extra, side, site, extraMan, to, ang)
	check(refused == nil and why and h.Count(side) == h.TRANSIT_MAX, "bounds: past the cap in transit nothing is bought (" .. tostring(why) .. ")")
	check(h.Start(extra, { Valid = true }, site, men[1], to, ang) == nil, "bounds: one piece per man")
	check(h.Start(extra, { Valid = true }, site, Man(5, 5), to, nil) == nil and h.Start(Piece(1, 1), { Valid = true }, site, Man(7, 7), nil, ang) == nil, "bounds: a piece with no slot is refused")
	local weak = Man(8, 8)
	weak.Hp = 0
	check(h.Start(extra, { Valid = true }, site, weak, to, ang) == nil, "bounds: a dead man is given no piece")
	-- a piece nobody brings for LIFETIME s is lost, with a cause, and its entity freed
	t = t + h.LIFETIME + 1
	h.Tick(t)
	local last = h.Log[#h.Log]
	check(pieces[1].Removed and last.Event == "lost" and last.Why == "timed out" and h.Count(side) == 0, "count: a piece never fixed is lost with its cause and its entity freed")
	-- an entity removed by someone else is lost as gone
	local g, gm = Piece(0, 0), Man(0, 0)
	local gj = h.Start(g, owner, site, gm, to, ang)
	g.Valid = false
	h.Tick(t + 1)
	check(gj.Done and h.Log[#h.Log].Why == "gone" and h.Count(owner) == 0, "count: a piece removed from outside is lost as gone")
	local r, rm = Piece(0, 0), Man(0, 0)
	h.Start(r, owner, site, rm, to, ang)
	h.Retire(r, "site gone")
	check(r.Removed and h.Log[#h.Log].Why == "site gone" and not h.ByMan[rm], "count: a piece of a site that goes is lost with that cause, the man freed")
	local live = 0
	for _ in pairs(h.Jobs) do live = live + 1 end
	check(h.Stats.Bought == live + h.Stats.Fixed + h.Stats.Lost, "count: bought == in transit + fixed + lost (" .. h.Stats.Bought .. " = " .. live .. " + " .. h.Stats.Fixed .. " + " .. h.Stats.Lost .. ")")
	check(h.Stats.Bought - before >= h.TRANSIT_MAX, "count: every purchase was logged")

	-- 5. Carrier killed through the hook drops the piece in the same instant, before his body can take it with it.
	local k, km = Piece(0, 0), Man(50, 0)
	local kj = h.Start(k, owner, site, km, to, ang)
	h.Tick(t + 2)
	check(kj.State == "carried" and not k.Solid and not k.Frozen, "interrupt: in his arms, not solid, not frozen")
	hook.GetTable().TW_NPCKilled.TW_Haul(km) -- the haul's own listener: the others need a world
	check(kj.State == "loose" and not k.Parent and not kj.Man and k.Solid, "interrupt: a killed carrier lets go at once")
	h.Lose(kj, "retired")

	-- 6. The men: the nearest able man of the side's squads, not a swarm, a prisoner or a man already busy.
	local fValue = TW.Fort
	local hostile = function(a, b) return a ~= b end
	local near, far, busy, fallen = Man(100, 0), Man(900, 0), Man(50, 0), Man(60, 0)
	fallen.TW_Down = true
	local seat = { [busy] = true }
	local squads = {
		{ Base = owner, Members = { far, near }, Kind = "rifle" },
		{ Base = owner, Members = { busy, fallen } },
		{ Base = {}, Members = { Man(10, 0) } },
		{ Base = owner, Members = { Man(20, 0) }, Bailed = true },
		{ Base = owner, Members = { Man(30, 0) }, Kind = "zombie" },
	}
	local kinds = { zombie = { Swarm = true } }
	check(fValue.Hand(squads, owner, Vector(0, 0, 0), 2000, hostile, seat, kinds) == near, "hands: the nearest able man of the side's own squads")
	check(fValue.Hand(squads, owner, Vector(0, 0, 0), 60, hostile, seat, kinds) == nil, "hands: none out of reach")

	-- 6b. The depot: a piece is bought where a man stands, never out of nothing. With no able man within reach of the
	-- depot point the nearest one is sent there and nothing is bought; with one there he is the hand.
	local spawn = Vector(160, 0, 2)
	local ordered = {}
	local function Crew(...) local out = {} for _, m in ipairs({ ... }) do out[#out + 1] = m end return out end
	local away, nearer = Man(900, 0), Man(500, 0)
	check(fValue.DepotHand(h, owner, Crew(away, nearer), spawn) == nil and nearer.Wants and nearer.Wants.x == 160 and not away.Wants,
		"depot: no man at the depot point buys nothing and sends the nearest man there")
	local atDepot = Man(100, 0)
	local pick = fValue.DepotHand(h, owner, Crew(away, atDepot, nearer), spawn)
	check(pick == atDepot and not atDepot.Wants, "depot: a man within reach of the depot point is the hand, and is not ordered")
	local upstairs = Man(150, 0)
	upstairs.Pos.z = 300
	check(fValue.DepotHand(h, owner, Crew(upstairs), spawn) == nil and upstairs.Wants, "depot: a man on another floor is not at the depot")
	local capped = Man(900, 0)
	h.Transit[owner] = h.TRANSIT_MAX
	check(fValue.DepotHand(h, owner, Crew(capped), spawn) == nil and not capped.Wants, "depot: a side at its cap sends nobody")
	h.Transit[owner] = nil
	check(fValue.DepotHand(h, owner, {}, spawn) == nil, "depot: no crew, no hand")
	local base = { Valid = true, Pos = Vector(0, 0, 100) }
	function base:GetPos() return self.Pos end
	local sGround = TW.Units and TW.Units.GroundAt
	TW.Units = TW.Units or {}
	TW.Units.GroundAt = function(_, _, z) return z + 300 >= 323 and 323 or 100 end -- a roof 223 u over the base
	local dx, dy, dz = fValue.Depot(base, 1000, 0)
	check(dx == 160 and dy == 0 and dz == 100, "depot: the point is at the base's own height, not on a roof above it (" .. tostring(dz) .. ")")
	TW.Units.GroundAt = function() return 400 end -- only a roof there
	local _, _, dz2 = fValue.Depot(base, 1000, 0)
	check(dz2 == 100, "depot: ground far from the base's height falls back to the base's height")
	TW.Units.GroundAt = function() return 80 end
	local _, _, dz3 = fValue.Depot(base, 1000, 0)
	check(dz3 == 80, "depot: a step down within reach is taken")
	-- A forward post is a supply point of its own: a piece for a slot by it is bought at the post, not carried from the base.
	TW.Units.GroundAt = function(_, _, z) return z - 50 end
	local sExpand, other = TW.Expand, { Valid = true }
	TW.Expand = { Posts = { { Owner = base, Pos = Vector(2000, 0, 100) }, { Owner = other, Pos = Vector(2300, 0, 100) } } }
	local px, py = fValue.Depot(base, 2400, 0)
	check(px == 2160 and py == 0, "depot: a slot by the side's own forward post gets its piece at that post (" .. tostring(px) .. ")")
	local hx = fValue.Depot(base, 600, 0)
	check(hx == 160, "depot: a slot nearer the base than any post gets its piece at the base (" .. tostring(hx) .. ")")
	TW.Expand = sExpand
	TW.Units.GroundAt = sGround

	-- 7. What the fort no longer does: no piece rises, and a piece still in transit is no standing wall.
	local src = io.open(root .. "lua/tw/sv_fort.lua", "rb") local ftext = src:read("*a"):gsub("\r", "") src:close()
	check(ftext:find("\tif haul then\n\t\tent:SetPos(spawn)", 1, true) and ftext:find("\telse\n\t\tent:SetPos(Vector(x, y, ground - F.SINK))", 1, true),
		"fort: with tw_haul on a wall piece is brought, not raised; with it off it rises as before")
	check(ftext:find("local haul = TW.Haul and TW.Haul.On() and TW.Haul", 1, true) and ftext:find("IsValid(npc) and not (haul and", 1, true),
		"fort: with tw_haul off the crew and the pick are exactly as before")
	local real = h.CV
	h.CV = nil
	check(h.On() == false, "tw_haul: off when the setting does not exist")
	h.CV = { GetBool = function() return false end }
	check(h.On() == false, "tw_haul: 0 is off, the legacy behaviour")
	h.CV = { GetBool = function() return true end }
	check(h.On() == true, "tw_haul: 1 is on")
	h.CV = real
	
	check(ftext:find("haul.Start(", 1, true), "fort: a wall piece is brought by a man")
	local hsrc = io.open(root .. "lua/tw/sv_haul.lua", "rb") local htext = hsrc:read("*a") hsrc:close()
	local csrc = io.open(root .. "lua/tw/sh_config.lua", "rb") local ctext = csrc:read("*a") csrc:close()
	check(ctext:find('Var("haul", 1,', 1, true) and htext:find("TW.CV.Haul", 1, true), "tw_haul: the registry creates it, defaulting to 1")
	for _, word in ipairs({ "player", "IsPlayer", "PVS", "Visible", "ViewEntity", "InViewCone", "SetModelScale", "SetColor", "SetRenderMode" }) do
		check(not htext:gsub("%-%-[^\n]*", ""):find(word, 1, true), "look away: the haul has no " .. word)
	end
	local bought, grenade, bsite = Piece(0, 0), Piece(5, 5), { Cell = 3 }
	bought.NW2, grenade.NW2 = {}, {}
	function bought:SetNW2Bool(name, on) self.NW2[name] = on end
	function grenade:SetNW2Bool(name, on) self.NW2[name] = on end
	TW.Fort.MarkPiece(bought, bsite)
	check(bought.TW_FortPiece == bsite and bought.NW2.TW_FortPiece == true and bought.TW_Fort == nil, "mark: a bought piece carries the fort-piece mark before it is fixed, and is no cover yet")
	check(grenade.TW_FortPiece == nil and not grenade.NW2.TW_FortPiece, "mark: a prop that is no piece does not carry it")
	local fetch, create = ftext:find("F.DepotHand(haul", 1, true), ftext:find('ents.Create("prop_physics")', ftext:find("F.DepotHand(haul", 1, true), true)
	check(fetch and create and fetch < create and ftext:find("if not hand then return end", 1, true), "fort: with no man at the depot nothing is spawned or charged")
	check(ftext:find("F.MarkPiece(ent, site)\n\t\tif not haul.Start(", 1, true), "mark: the haul marks the piece before the first man is sent")
	local transit = { Valid = true, TW_Haul = {} }
	local standing = { Valid = true }
	check(#fValue.Strays({ [{}] = { transit } }, 1e6) == 0 and #fValue.Strays({ [{}] = { transit, standing } }, 1e6) == 1, "fort: a piece in transit is not a stray wall")
	local brought = { Valid = true, TW_FortPiece = {}, TW_Built = 0 }
	check(#fValue.Strays({ [{}] = { brought } }, 1e6) == 0, "fort: a piece a man brought and fixed is never sunk by the clock, even standing alone")

	-- 8. A man on a piece answers to the piece, as a gunner answers to his gun (tw_soldier.lua ENT:Seat): his squad's own
	-- orders, given every tick, do not walk him off the piece he carries or works; once it is fixed, or he leaves the job,
	-- they move him again. A man held at another post (a gunner) is no hand.
	local function Soldier(x, y)
		local s = Man(x, y)
		function s:SetSchedule() self.Goal = self.TW_Seat or self.Wants end
		function s:Seat(pos)
			self.TW_Seat = pos
			if pos then self.Wants = pos self:SetSchedule() end
		end
		return s
	end
	local away = Vector(-900, 0, 0)
	local function SquadOrder(men) return function() for _, m in ipairs(men) do m:SetLastPosition(away) m:SetSchedule() end end end
	local worker, wfixed = Soldier(60, 30), 0
	local wjob = h.Start(Piece(0, 0), owner, site, worker, to, ang, function() wfixed = wfixed + 1 end)
	Run(30, { worker }, SquadOrder({ worker }))
	check(wjob and wfixed == 1, "pin: a man his squad orders elsewhere every tick still carries, sets and fixes his piece (fixed " .. wfixed .. ")")
	check(worker.TW_Seat == nil and worker.Goal == away, "pin: once the piece is fixed his squad's orders move him again")
	local gunner = Soldier(0, 10)
	gunner:Seat(Vector(300, 300, 0))
	local gjob = h.Start(Piece(0, 0), owner, site, gunner, to, ang)
	check(gjob == nil and not h.Able(gunner), "pin: a man held at another post (a gunner) is no hand")
	if gjob then h.Lose(gjob, "retired") end
	check(gunner.TW_Seat ~= nil, "pin: the gunner keeps his post")
	local leaver = Soldier(60, 30)
	local ljob = h.Start(Piece(0, 0), owner, site, leaver, to, ang)
	Run(1, { leaver }, SquadOrder({ leaver }))
	local pinned = leaver.TW_Seat ~= nil
	h.Drop(ljob, "given another")
	SquadOrder({ leaver })()
	check(pinned and leaver.TW_Seat == nil and leaver.Goal == away, "pin: a man taken off the job is free again at once")
	h.Lose(ljob, "retired")
	-- The soldier's own orders (tw_soldier.lua SetLastPosition .. Seat): a man the mind decides for (TW_Mind) ignores
	-- every other order, yet the mind leaves a seated man alone, so the seat must still move him or nobody does.
	local stext = io.open(root .. "lua/entities/tw_soldier.lua", "rb"):read("*a"):gsub("\r", "")
	local from = stext:find("function ENT:SetLastPosition(", 1, true)
	local seatAt = from and stext:find("function ENT:Seat(", from, true)
	local upto = seatAt and stext:find("\nend\n", seatAt, true)
	local chunk = upto and loadstring("local ENT = {}\n" .. stext:sub(from, upto + 4) .. "return ENT")
	local orders = chunk and chunk()
	check(orders and orders.SetSchedule and orders.Seat, "pin: the soldier's own order functions load")
	if orders and orders.SetSchedule and orders.Seat then
		local function MindMan(x, y)
			local s = Man(x, y)
			s.SetLastPosition, s.SetSchedule, s.Seat, s.TW_Mind = orders.SetLastPosition, orders.SetSchedule, orders.Seat, true
			return s
		end
		local free = MindMan(0, 0)
		free:SetLastPosition(away)
		free:SetSchedule(SCHED_FORCED_GO_RUN)
		check(free.Goal == nil, "pin: a man the mind decides for is moved by no other order")
		local mfixed, mind = 0, MindMan(60, 30)
		local mjob = h.Start(Piece(0, 0), owner, site, mind, to, ang, function() mfixed = mfixed + 1 end)
		Run(30, { mind }, SquadOrder({ mind }))
		check(mjob and mfixed == 1, "pin: a man the mind decides for, held to a piece, walks it to its slot and fixes it (fixed " .. mfixed .. ")")
		check(mind.TW_Seat == nil, "pin: the mind's man is let go once his piece is fixed")
		if mjob and not mjob.Done then h.Lose(mjob, "retired") end
	end

	-- 8b. A carrier whose way ends short of the slot (a ledge he cannot climb, a route that stops on the floor nearest it)
	-- never stands holding it: once he has stood WORK_S without coming nearer, the piece leaves his arms where he is,
	-- solid and falling free, the job is lost with its cause, he is free, and nobody is sent to bring it there again. The
	-- opposites: a man who pauses less than that, or walks a long way round without coming nearer, still sets and fixes it.
	if orders and orders.SetSchedule and orders.Seat then
		local function Real(x, y)
			local s = Man(x, y)
			s.SetLastPosition, s.SetSchedule, s.Seat = orders.SetLastPosition, orders.SetSchedule, orders.Seat
			return s
		end
		local function Haul(secs, man, move)
			for _ = 1, secs * 10 do
				t = t + 0.1
				if not move(man) then Walk(man, 0.1) end
				h.Tick(t)
			end
		end
		local ledge = 380 -- he cannot pass this line: more than REACH short of the slot
		local stuckEnt, stuck, sfixed = Piece(0, 0), Real(60, 30), 0
		local boughtBefore = h.Count(owner)
		local sjob = h.Start(stuckEnt, owner, site, stuck, to, ang, function() sfixed = sfixed + 1 end)
		local held, longest = 0, 0
		Haul(60, stuck, function(m)
			Walk(m, 0.1)
			if m.Pos.x > ledge then m.Pos = Vector(ledge, m.Pos.y, 0) end
			held = (sjob.State == "carried" and not sjob.Done) and held + 0.1 or 0
			longest = math.max(longest, held)
			return true
		end)
		local why = h.Log[#h.Log]
		check(to:Distance(stuck.Pos) > h.REACH, "stranded: the ledge keeps him out of reach of the slot (" .. math.floor(to:Distance(stuck.Pos)) .. " u)")
		check(longest <= 20, "stranded: a still man short of the slot holds the piece at most a few seconds (held " .. math.floor(longest) .. " s)")
		check(sjob.Done and sfixed == 0 and why.Id == sjob.Id and why.Event == "lost" and why.Why == "no way to its slot", "stranded: the job ends unfixed, lost with its cause (" .. tostring(why.Event) .. ", " .. tostring(why.Why) .. ")")
		check(not stuckEnt.Removed and stuckEnt.Solid and stuckEnt.Gravity and stuckEnt.Collides and not stuckEnt.Frozen and stuckEnt.TW_Haul == nil, "stranded: the piece stays in the world, loose and solid, out of the haul")
		check(stuckEnt:GetPos():Distance(stuck.Pos) <= h.REACH, "stranded: it leaves his arms where he stands")
		check(not h.ByMan[stuck] and stuck.TW_Seat == nil and h.Count(owner) == boughtBefore, "stranded: he is free and the side's count in transit is back")
		local idle = false
		for _, j in ipairs(h.Idle()) do if j == sjob then idle = true end end
		check(not idle, "stranded: nobody is sent to carry it to that slot again")
		local live2 = 0
		for _ in pairs(h.Jobs) do live2 = live2 + 1 end
		check(h.Stats.Bought == live2 + h.Stats.Fixed + h.Stats.Lost, "stranded: bought == in transit + fixed + lost")
		-- opposite: he stops for less than WORK_S on the way, then walks on
		local pfixed, pause = 0, Real(60, 30)
		local pjob = h.Start(Piece(0, 0), owner, site, pause, to, ang, function() pfixed = pfixed + 1 end)
		local paused = 0
		Haul(60, pause, function(m)
			if m.Pos.x >= 300 and paused < h.WORK_S - 1 then paused = paused + 0.1 return true end
			return false
		end)
		check(pjob.Done and pfixed == 1, "stranded opposite: a pause shorter than the working time does not end the job (fixed " .. pfixed .. ")")
		-- opposite: a long way round, moving all the time and no nearer for twice WORK_S, then on to the slot
		local rfixed, round = 0, Real(60, 30)
		local rjob = h.Start(Piece(0, 0), owner, site, round, to, ang, function() rfixed = rfixed + 1 end)
		local away0 = 0
		Haul(80, round, function(m)
			if away0 < 2 * h.WORK_S then
				away0 = away0 + 0.1
				m.Yaw = 270
				m.Pos = m.Pos + Vector(-20, -60, 0) * 0.1
				return true
			end
			return false
		end)
		check(rjob.Done and rfixed == 1, "stranded opposite: a man walking the long way round is not taken for a stranded one (fixed " .. rfixed .. ")")

		-- 8c. His way ends at the foot of a step he cannot climb, the piece in his arms over it. It rides CARRY_UP over his
		-- own feet, so its foot is inside the step; made solid there, the physics throws it out of the step. Let go there,
		-- given up or dropped as he falls, it is first set on top of the step, moved straight up and by no more than one
		-- step of the haul (STEP_MAX), and lies beside him. Opposite: over open ground it stays exactly where he held it.
		local STEP_TOP, stepX = 28, nil -- the ground rises to STEP_TOP from x = stepX on; he stands at the ledge on z 0
		local function OverStep(lo, hi) return stepX and hi.x > stepX and lo.z < STEP_TOP - 0.01 end
		local function StepHull(tr) -- the piece's box swept straight down onto the floor at 0 or the step
			local o, s, e = tr.output or {}, tr.start, tr.endpos
			local top = stepX and s.x + tr.maxs.x > stepX and STEP_TOP or 0
			local foot0, foot1 = s.z + tr.mins.z, e.z + tr.mins.z
			o.StartSolid = foot0 < top
			o.Hit = o.StartSolid or foot1 < top
			o.Fraction = o.StartSolid and 0 or o.Hit and (foot0 - top) / (foot0 - foot1) or 1
			o.HitPos = Vector(s.x, s.y, s.z + (e.z - s.z) * o.Fraction)
			return o
		end
		local realHull = util.TraceHull
		util.TraceHull = StepHull
		local function LetGo(kill, made)
			local piece, carrier = Piece(0, 0), Real(60, 30)
			if made then made(carrier) end
			function piece:WorldSpaceAABB() return self.Pos + self:OBBMins(), self.Pos + self:OBBMaxs() end
			local sj = h.Start(piece, owner, site, carrier, to, ang)
			local heldAt, atLedge = nil, 0
			Haul(30, carrier, function(m)
				Walk(m, 0.1)
				if m.Pos.x > ledge then m.Pos = Vector(ledge, m.Pos.y, 0) atLedge = atLedge + 0.1 end
				if kill and atLedge >= 1 then m.Hp = 0 end
				if sj.State == "carried" and not sj.Done then heldAt = piece:GetPos() end
				return true
			end)
			return piece, carrier, sj, heldAt
		end
		for _, kill in ipairs({ false, true }) do
			stepX = ledge + 20
			local piece, carrier, sj, heldAt = LetGo(kill)
			local how = kill and "dropped as he falls" or "given up"
			local lo, hi = piece:WorldSpaceAABB()
			local lift = heldAt and piece:GetPos() - heldAt
			check((sj.Done or sj.State == "loose") and heldAt and OverStep(heldAt + piece:OBBMins(), heldAt + piece:OBBMaxs()), "step: held over the step, its foot was inside it (" .. how .. ")")
			check(piece.Solid and not OverStep(lo, hi), "step: let go, it is solid on top of the step, never inside it (" .. how .. ", foot at " .. math.floor(lo.z) .. ")")
			check(lift and lift.x == 0 and lift.y == 0 and lift.z > 0 and lift.z <= h.STEP_MAX, "step: moved straight up, by one step of the haul at most (" .. how .. ", " .. (lift and math.floor(lift.z) or "?") .. " u)")
			check(piece:GetPos():Distance(carrier.Pos) <= h.REACH, "step: it lies beside the man who held it (" .. how .. ")")
			if not sj.Done then h.Lose(sj, "test over") end
			stepX = nil
			local flat, _, fj, flatAt = LetGo(kill)
			check(flatAt and flat.Solid and flat:GetPos() == flatAt, "step opposite: over open ground it stays exactly where he held it (" .. how .. ")")
			if not fj.Done then h.Lose(fj, "test over") end
		end

		-- 8d. His way ends against a wall higher than one haul step (a fence, a building's side), the piece in his arms held
		-- into it. Swept down from a step above, it is still inside, so it is swept instead from over his own feet, where he
		-- stands clear, out to where he held it, and stops at the wall. Let go, it is out of the wall, moved only toward him
		-- and by less than one 0.2 s sample at 400 u/s, and lies beside him. Opposite: held clear of a wall standing just
		-- beyond it, it stays exactly where he held it.
		local wallX, wallMan
		local function WallHull(tr) -- the piece's box swept against the wall (x over wallX), the floor at 0 and the man
			local o, s, e = tr.output or {}, tr.start, tr.endpos
			local filtered = false
			for _, f in ipairs(tr.filter and tr.filter[1] and tr.filter or { tr.filter }) do if f == wallMan then filtered = true end end
			local function Inside(p)
				if wallX and p.x + tr.maxs.x > wallX or p.z + tr.mins.z < 0 then return true end
				local m = not filtered and wallMan and wallMan.Pos
				return m and p.x + tr.mins.x < m.x + 16 and p.x + tr.maxs.x > m.x - 16 and p.y + tr.mins.y < m.y + 16
					and p.y + tr.maxs.y > m.y - 16 and p.z + tr.mins.z < m.z + 72 or false
			end
			o.StartSolid, o.Hit, o.Fraction = Inside(s), false, 1
			if o.StartSolid then o.Hit, o.Fraction = true, 0 else
				for i = 1, 400 do
					if Inside(s + (e - s) * (i / 400)) then o.Hit, o.Fraction = true, (i - 1) / 400 break end
				end
			end
			o.HitPos = s + (e - s) * o.Fraction
			return o
		end
		util.TraceHull = WallHull
		for _, kill in ipairs({ false, true }) do
			local how = kill and "dropped as he falls" or "given up"
			wallX = ledge + 20 -- he stands at the ledge with his back clear; the piece rides 44 u in front of him
			local piece, carrier, wj, heldAt = LetGo(kill, function(m) wallMan = m end)
			local at = piece:GetPos()
			local toMan = heldAt and Vector(carrier.Pos.x - heldAt.x, carrier.Pos.y - heldAt.y, 0)
			local moved = heldAt and at - heldAt
			check((wj.Done or wj.State == "loose") and heldAt and heldAt.x + piece:OBBMaxs().x > wallX, "wall: held into the wall when he let go (" .. how .. ")")
			check(piece.Solid and at.x + piece:OBBMaxs().x <= wallX + 0.01 and at.z + piece:OBBMins().z >= 0, "wall: let go, it is out of the wall, over the floor (" .. how .. ", its face at " .. math.floor(at.x + piece:OBBMaxs().x) .. ")")
			check(moved and moved:Length() > 0 and moved:Length() <= 400 * 0.2 and moved.x * toMan.x + moved.y * toMan.y > 0, "wall: moved toward him, less than one 0.2 s sample at 400 u/s (" .. how .. ", " .. (moved and math.floor(moved:Length()) or "?") .. " u)")
			check(at:Distance(carrier.Pos) <= h.REACH, "wall: it lies beside the man who held it (" .. how .. ")")
			if not wj.Done then h.Lose(wj, "test over") end
			wallX = ledge + 60 -- the wall stands just beyond the piece's face
			local clear, _, cj, clearAt = LetGo(kill, function(m) wallMan = m end)
			check(clearAt and clear.Solid and clear:GetPos() == clearAt, "wall opposite: held clear of a wall just beyond it, it stays exactly where he held it (" .. how .. ")")
			if not cj.Done then h.Lose(cj, "test over") end
		end
		wallX, wallMan = nil, nil
		util.TraceHull = realHull
	end

	-- 9. Nest parts (sv_emplace.lua Em.Raise) with tw_haul on go the way wall pieces go: each is bought at its side's
	-- nearest supply point (F.Depot) in a crew member's hands (F.DepotHand), carried to its place and fixed by him. A part
	-- that stands on another waits until that one is fixed, each stage waits for the last, and the gun fixed arms the nest
	-- as a work. Nothing rises. The opposite: with tw_haul off a nest rises at its place as before.
	do
		local keep = { TW.Emplace, TW.Units, TW.Infantry, TW.Expand, TW.Works, TW.BasesHostile, TW.Tell, ents, h.CV, TW.Fort.Rise }
		TW.Emplace, TW.Tell = nil, nil
		dofile(root .. "lua/tw/sv_emplace.lua")
		local em, fort = TW.Emplace, TW.Fort
		local rises, made, works, lostWorks = 0, {}, {}, 0
		local byModel, order = {}, {}
		fort.Rise = function() rises = rises + 1 end
		ents = { Create = function()
			local p = Piece(0, 0)
			p.NW2 = {}
			local set = p.SetPos
			function p:SetPos(v) self.First = self.First or Vector(v.x, v.y, v.z) set(self, v) end
			function p:SetModel(m)
				self.Model = m
				byModel[m] = self
				order[#order + 1] = { m, byModel.wall and byModel.wall.Frozen, byModel.stand and byModel.stand.Frozen, byModel.gun and byModel.gun.Frozen, #works }
			end
			function p:Spawn() self.Spawned = true end
			function p:SetNW2Bool(k, v) self.NW2[k] = v end
			made[#made + 1] = p
			return p
		end }
		TW.Units = { GroundAt = function() return 0 end, Wet = function() return false end }
		TW.Works = { Add = function(kind, ent) works[#works + 1] = { kind, ent } end, Lose = function() lostWorks = lostWorks + 1 end }
		TW.BasesHostile = function(a, b) return a ~= b end
		local side = { Valid = true, GetPos = function() return Vector(-6000, 0, 0) end }
		local post = { Owner = side, Pos = Vector(0, 0, 0) }
		TW.Expand = { Posts = { post }, POST_R = 500 }
		local crew = { Soldier(0, 40), Soldier(0, -40) }
		TW.Infantry = { Squads = { { Base = side, Pos = Vector(0, 0, 0), Members = crew } }, Kinds = {} }
		h.CV = { GetBool = function() return true end }
		local plan = {
			{ Stage = 1, F = 46, S = 0, Yaw = 0, Pitch = 0, Model = "wall" },
			{ Stage = 2, F = 8, S = 0, Yaw = 0, Pitch = 0, Model = "stand" },
			{ Stage = 2, F = 0, S = 0, Yaw = 0, Pitch = 0, Model = "gun", On = 2, Weapon = true },
			{ Stage = 3, F = -40, S = 30, Yaw = 0, Pitch = 0, Model = "ammo" },
		}
		local function Rec(jobs) return { Post = post, Kind = "mg", Plan = plan, Parts = {}, Placed = {}, Stage = 0, X = 170, Y = 0, Z = 0, Yaw = 0, Jobs = jobs } end
		local fixedBefore = h.Stats.Fixed
		local rec = Rec({})
		em.List = { rec }
		local carriedOk, depotOk = true, true
		for _ = 1, 24 do
			if em.Rising(rec) then em.Raise(rec) end
			for _, p in ipairs(made) do
				local job = h.Jobs[p]
				if job and not (job.Man == crew[1] or job.Man == crew[2] or job.Man == nil) then carriedOk = false end
				if job and p.Frozen then carriedOk = false end
			end
			Run(5, crew)
		end
		for _, p in ipairs(made) do
			local part
			for _, q in ipairs(plan) do if q.Model == p.Model then part = q end end
			local px, py = fort.Depot(side, rec.X + part.F, rec.Y + part.S)
			if not (p.First and math.abs(p.First.x - px) < 1e-6 and math.abs(p.First.y - py) < 1e-6) then depotOk = false end
		end
		check(#made == 4 and rises == 0, "nest haul: every part is bought once and none rises (" .. #made .. " bought, " .. rises .. " risen)")
		check(depotOk, "nest haul: each part first stands at its side's nearest supply point, not at its place")
		check(carriedOk and byModel.wall and byModel.wall.NW2.TW_FortPiece == true, "nest haul: each part is in a crew member's hands, never frozen in transit, and marked from purchase")
		local allFixed = true
		for _, p in ipairs(made) do if not (p.Frozen and p.TW_Nest == rec) then allFixed = false end end
		check(allFixed and h.Stats.Fixed - fixedBefore == 4 and #rec.Parts == 4, "nest haul: every part is fixed by a man and belongs to the nest (" .. (h.Stats.Fixed - fixedBefore) .. " fixed)")
		local o = {}
		for _, row in ipairs(order) do o[row[1]] = row end
		check(o.stand and o.stand[2] == true and o.gun and o.gun[3] == true and o.ammo and o.ammo[4] == true and o.ammo[5] == 1,
			"nest haul: a stage starts once the last is fixed, the gun waits for its stand, and the nest is armed before its kit")
		check(rec.Ent == byModel.gun and works[1] and works[1][1] == "nest" and works[1][2] == byModel.gun and not em.Rising(rec),
			"nest haul: the gun fixed arms the nest as a work, and the finished nest no longer rises")
		-- a post lost while a part is on its way: the part is lost with a cause, never left in transit
		made, byModel, order = {}, {}, {}
		local gone = Rec({})
		gone.Ent = Piece(0, 0) -- an entity with no mount (the test runner's IsValid takes false for valid)
		em.List = { gone }
		local lostBefore = h.Stats.Lost
		for _ = 1, 3 do if em.Rising(gone) then em.Raise(gone) end Run(1, crew) end
		local inTransit = made[1] and h.Jobs[made[1]]
		em.PostGone(post)
		check(inTransit and h.Stats.Lost - lostBefore == 1 and made[1].Removed and not h.Jobs[made[1]], "nest haul: a part on its way when its post falls is lost, with a cause")
		-- the opposite, tw_haul off: each stage rises at its place, frozen, as before
		h.CV = { GetBool = function() return false end }
		made, byModel, order, works, rises = {}, {}, {}, {}, 0
		local old = Rec(nil)
		em.List = { old }
		em.Raise(old)
		local wall = byModel.wall
		check(wall and math.abs(wall.First.x - 216) < 1e-6 and wall.Frozen and rises == 1 and not h.Jobs[wall], "nest legacy: with tw_haul off a part rises at its place, frozen, with no man")
		em.Raise(old) em.Raise(old)
		check(#made == 4 and rises == 4 and works[1] and works[1][2] == byModel.gun and not em.Rising(old), "nest legacy: three passes raise the whole nest and arm it")
		local emSrc = io.open(root .. "lua/tw/sv_emplace.lua", "rb") local emText = emSrc:read("*a") emSrc:close()
		check(emText:find("Jobs = TW.Haul and TW.Haul.On() and {} or nil", 1, true), "nest haul: a nest is hauled when tw_haul is on as it starts, and raised when it is off")
		TW.Emplace, TW.Units, TW.Infantry, TW.Expand, TW.Works, TW.BasesHostile, TW.Tell, ents, h.CV = unpack(keep, 1, 9)
		fort.Rise = keep[10]
	end

	-- 10. A wall piece (sv_fort.lua F.Think, tw_haul on) is bought whole over the depot's ground, in the hands of the man
	-- standing there: its lowest point starts above the ground whatever the model's origin (a barricade's origin stands
	-- well over its foot plate), never inside it. It is bought only for a slot a man of the crew stands by, within REACH
	-- and on its floor (F.Builder, as the legacy path): a slot whose ground was found on a level under the street, with
	-- the man standing above it, is never bought for, and the crew is sent there to dig as the legacy path sends it.
	-- Opposites: the same slots on the man's level with him beside one are bought for; with nobody by any yet, the crew
	-- is sent to dig first.
	local function FortScene(slotGround, digger, split)
		local fort = TW.Fort
		local keep = { TW.ActiveBases, TW.BasesHostile, TW.Infantry, TW.Expand, TW.Units, TW.Sectors, TW.FortWhy, TW.Garrison, TW.Quota, TW.Tell, ents, util, h.CV }
		local model, foot = "foot_test_barricade.mdl", 31
		local made = {}
		ents = { FindInBox = function() return {} end, Create = function()
			local p = Piece(0, 0)
			local set = p.SetPos
			function p:SetPos(v) self.First = self.First or Vector(v.x, v.y, v.z) set(self, v) end
			function p:SetModel(m) self.Model = m end
			function p:OBBMins() return Vector(-10, -50, -foot) end
			function p:OBBMaxs() return Vector(10, 50, 40) end
			function p:Spawn() end
			function p:SetNW2Bool() end
			function p:SetNW2String() end
			function p:SetNW2Int() end
			function p:SetNW2Entity() end
			made[#made + 1] = p
			return p
		end }
		util = setmetatable({ TraceLine = function() return { Hit = false } end }, { __index = keep[12] })
		fort.Valid[model] = true
		-- the street at 0 round the base; the wall's ring (about BASE_R out) finds its ground at SlotGround
		-- Split: the plan's trace (from the base's height) finds the street, the build's (from over the slot) the level below
		local function underCorner(x, y) -- "corner": the level below shows only off a planned piece's centre (its corners)
			for _, plan in pairs(fort.Plans) do
				for _, p in ipairs(plan.Pieces or {}) do
					local d = math.sqrt((x - p.X) ^ 2 + (y - p.Y) ^ 2)
					if d > 40 and d < 60 then return true end -- its corners lie ~51 u out; the next centre ~97 u
				end
			end
		end
		TW.Units = { GroundAt = function(x, y, z)
			if split == "corner" then return underCorner(x, y) and slotGround or 0 end
			return x * x + y * y > 400 * 400 and (not split or z > 10) and slotGround or 0
		end,
			Wet = function() return false end }
		TW.Sectors, TW.FortWhy, TW.Garrison, TW.Quota, TW.Tell = nil, nil, nil, nil, nil
		TW.Expand = { Posts = {} }
		local side = { Valid = true, Points = 1000 }
		function side:GetPos() return Vector(0, 0, 0) end
		function side:GetPoints() return self.Points end
		function side:SetPoints(n) self.Points = n end
		local foe = { Valid = true, GetPos = function() return Vector(3000, 0, 0) end, GetPoints = function() return 0 end, SetPoints = function() end }
		TW.ActiveBases = function() return { side, foe } end
		TW.BasesHostile = function(a, b) return a ~= b end
		local hand, mate = Soldier(0, 0), Soldier(0, 50)
		TW.Infantry = { Squads = { { Base = side, Pos = Vector(0, 0, 0), Members = { hand, mate }, Kind = "rifle" } }, Kinds = { rifle = { Cover = { model } } } }
		h.CV = { GetBool = function() return true end }
		local now = t
		for _ = 1, 3 do -- the wall is planned; the mate stands by its first slot on the street (Digger); the hand fetches
			fort.Think(now)
			local first = fort.Plans[side] and fort.Plans[side].Pieces[1]
			if digger and first then mate.Pos = Vector(first.X, first.Y, 0) end
			if hand.Wants then hand.Pos = Vector(hand.Wants.x, hand.Wants.y, 0) end
			now = now + fort.EVERY + 1
		end
		local bought
		for _, p in ipairs(made) do if h.Jobs[p] then bought = p end end
		local low = bought and bought.First.z - foot
		local dig = fort.Digs[side]
		local job = bought and h.Jobs[bought]
		local out = { Bought = bought, Hand = hand, Man = job and job.Man, Low = low, Dig = dig and dig.Pos, To = job and job.To }
		if bought then h.Lose(h.Jobs[bought], "test over") end
		for _, map in ipairs({ fort.Plans, fort.Pieces, fort.Next, fort.HoldOf, fort.Digs }) do map[side], map[foe] = nil, nil end
		fort.Spans[model], fort.Valid[model] = nil, nil
		TW.ActiveBases, TW.BasesHostile, TW.Infantry, TW.Expand, TW.Units, TW.Sectors, TW.FortWhy, TW.Garrison, TW.Quota, TW.Tell, ents, util, h.CV = unpack(keep, 1, 13)
		return out
	end
	local under = FortScene(-540, true)
	check(not under.Bought, "fort haul: a slot whose ground is 540 u under the man standing above it is never bought for (bought for z " .. tostring(under.To and math.floor(under.To.z)) .. ")")
	check(under.Dig and under.Dig.z == -540, "fort haul: the crew is sent to dig at it instead, as the legacy path sends it")
	local split = FortScene(-540, true, true)
	check(not split.Bought, "fort haul: a slot the plan saw on the street but whose build ground is 540 u under it is never bought for (bought for z " .. tostring(split.To and math.floor(split.To.z)) .. ")")
	check(not (split.Dig and split.Dig.z < -100), "fort haul: nor is the crew sent to dig toward that ground under the street")
	local corner = FortScene(-540, true, "corner")
	check(corner.Bought and corner.To and corner.To.z > -100, "fort haul: a piece with one corner over a level 540 u below is set on the street, not sunk to it (slot z " .. tostring(corner.To and math.floor(corner.To.z)) .. ")")
	local nobody = FortScene(0, false)
	check(nobody.Bought and nobody.Man == nobody.Hand, "fort haul: a slot on the crew's floor is bought for though none of them stands by it yet: the carrier walks there")
	local level = FortScene(0, true)
	check(level.Bought and level.To and math.abs(level.To.z) <= h.FLOOR, "fort haul: opposite: the same slot on the man's level, with him by it, is bought for")
	check(level.Bought and level.Man == level.Hand, "fort haul: a wall piece is bought in the hands of the man at the depot")
	check(level.Low and level.Low >= -1e-6, "fort haul: a bought wall piece starts whole over the ground, not with its foot in it (lowest point " .. tostring(level.Low) .. " u against ground 0)")

	CurTime, Angle, LerpAngle, SCHED_FORCED_GO_RUN, player = realTime, realAngle, realLerp, realSched, realPlayer
end
