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

	local function Free() return setmetatable({}, {}) end
	local function Ph(ent) return { Valid = true, EnableMotion = function(_, on) ent.Frozen = not on end, Wake = function() end } end
	local function Piece(x, y)
		local ent = { Valid = true, Pos = Vector(x, y, 0), Ang = Angle(0, 0, 0), LocalAng = Angle(0, 0, 0), Frozen = false, Solid = true }
		ent.Phys = Ph(ent)
		function ent:GetPos() return self.Parent and self.Parent.Pos + self.Local or self.Pos end
		function ent:GetAngles() return self.Ang end
		function ent:SetPos(v) self.Pos = Vector(v.x, v.y, v.z) end
		function ent:SetAngles(a) self.Ang = a end
		function ent:GetLocalPos() return self.Local end
		function ent:SetLocalPos(v) self.Local = Vector(v.x, v.y, v.z) end
		function ent:GetLocalAngles() return self.LocalAng end
		function ent:SetLocalAngles(a) self.LocalAng = a end
		function ent:SetParent(p) -- keeps the world place, as the engine does
			if p then self.Local = self:GetPos() - p.Pos self.Parent = p else self.Pos = self:GetPos() self.Parent = nil end
		end
		function ent:SetNotSolid(on) self.Solid = not on end
		function ent:GetPhysicsObject() return self.Phys end
		function ent:OBBMins() return Vector(-8, -50, 0) end
		function ent:OBBMaxs() return Vector(8, 50, 40) end
		function ent:EmitSound() self.Knocks = (self.Knocks or 0) + 1 end
		function ent:Remove() self.Valid, self.Removed = false, true end
		return ent
	end
	local function Man(x, y)
		local man = { Valid = true, Pos = Vector(x, y, 0), Hp = 100 }
		function man:GetPos() return self.Pos end
		function man:Health() return self.Hp end
		function man:GetClass() return "tw_soldier" end
		function man:SetLastPosition(v) self.Wants = v end
		function man:SetSchedule() self.Goal = self.Wants end
		function man:WorldToLocal(v) return v - self.Pos end
		function man:WorldToLocalAngles(a) return a end
		return man
	end
	-- A man runs at his goal at 200 u/s and stops 120 u short of it, as a soldier does.
	local function Walk(man, dt)
		if man.Hp <= 0 or not man.Goal then return end
		local d = man.Goal - man.Pos
		d.z = 0
		local len = d:Length()
		if len <= 120 then return end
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

	-- 1. A whole haul, watched tick by tick: the piece is never anywhere it was not carried to.
	local ent, man = Piece(0, 0), Man(300, 100)
	local fixed, states, last, worst = 0, {}, nil, 0
	local job = h.Start(ent, owner, site, man, to, ang, function() fixed = fixed + 1 end)
	check(job and h.Count(owner) == 1 and h.ByMan[man] == job and ent.TW_Haul == job, "haul: a bought piece is a job of one man, counted in transit")
	local setAt, fixedAt
	last = ent:GetPos()
	Run(120, { man }, function()
		local at = ent:GetPos()
		worst = math.max(worst, at:Distance(last))
		last = at
		if states[#states] ~= job.State then states[#states + 1] = job.State end
		if job.State == "set" and not setAt then setAt = t end
		if job.Done and not fixedAt then fixedAt = t end
	end)
	check(table.concat(states, ">") == "loose>carried>set", "haul: loose, then carried, then set down (" .. table.concat(states, ">") .. ")")
	check(worst < 40, "haul: the piece never jumps: the largest step in one tick is " .. math.floor(worst) .. " u")
	check(fixed == 1 and job.Done and ent.Frozen and not ent.Parent and ent.TW_Haul == nil, "haul: fixed once and frozen, free of the man")
	check(setAt and fixedAt and fixedAt - setAt >= h.WORK_S - 0.3, "haul: working time at the slot before it is fixed, not at once")
	check(ent:GetPos():Distance(to) < 2, "haul: it ends at its slot")
	check(h.Stats.Bought == 1 and h.Stats.Fixed == 1 and h.Count(owner) == 0 and not h.ByMan[man], "haul: counted from purchase to fixed, the man free again")
	check(watched == 0, "haul: nothing asked who is watching")

	-- 2. The carrier falls halfway: the piece stays where it fell, loose, and nothing works it.
	ent, man = Piece(0, 0), Man(300, 100)
	fixed = 0
	job = h.Start(ent, owner, site, man, to, ang, function() fixed = fixed + 1 end)
	Run(60, { man }, function() if job.State == "carried" and not job.Placing and ent:GetPos().x > 250 then man.Hp = 0 end end)
	local fell = ent:GetPos()
	check(job.State == "loose" and not job.Man and not ent.Parent and ent.Solid and not ent.Frozen, "interrupt: the piece is loose where the carrier fell")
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
	local k, km = Piece(0, 0), Man(0, 0)
	local kj = h.Start(k, owner, site, km, to, ang)
	km.Pos = k:GetPos() + Vector(50, 0, 0)
	h.Tick(t + 2)
	check(kj.State == "carried" and k.Parent == km, "interrupt: lifted into his arms")
	hook.GetTable().TW_NPCKilled.TW_Haul(km) -- the haul's own listener: the others need a world
	check(kj.State == "loose" and not k.Parent and not kj.Man, "interrupt: a killed carrier lets go at once")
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

	-- 7. What the fort no longer does: no piece rises, and a piece still in transit is no standing wall.
	local src = io.open(root .. "lua/tw/sv_fort.lua", "rb") local ftext = src:read("*a"):gsub("\r", "") src:close()
	check(ftext:find("\tif haul then\n\t\tlocal depotX", 1, true) and ftext:find("\telse\n\t\tent:SetPos(Vector(x, y, ground - F.SINK))", 1, true),
		"fort: with tw_haul on a wall piece is brought, not raised; with it off it rises as before")
	check(ftext:find("local haul = TW.Haul and TW.Haul.On() and TW.Haul", 1, true) and ftext:find("IsValid(npc) and not (haul and", 1, true),
		"fort: with tw_haul off the crew and the pick are exactly as before")
	local real = h.CV
	h.CV = nil
	check(h.On() == false, "tw_haul: off when the setting does not exist")
	h.CV = { GetBool = function() return false end }
	check(h.On() == false, "tw_haul: 0 is off, the default")
	h.CV = { GetBool = function() return true end }
	check(h.On() == true, "tw_haul: 1 is on")
	h.CV = real
	
	check(ftext:find("haul.Start(", 1, true), "fort: a wall piece is brought by a man")
	local hsrc = io.open(root .. "lua/tw/sv_haul.lua", "rb") local htext = hsrc:read("*a") hsrc:close()
	local csrc = io.open(root .. "lua/tw/sh_config.lua", "rb") local ctext = csrc:read("*a") csrc:close()
	check(ctext:find('Var("haul", 0,', 1, true) and htext:find("TW.CV.Haul", 1, true), "tw_haul: the registry creates it, defaulting to 0")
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
	check(ftext:find("F.MarkPiece(ent, site)\n\t\tif not haul.Start(", 1, true), "mark: the haul marks the piece before the first man is sent")
	local transit = { Valid = true, TW_Haul = {} }
	local standing = { Valid = true }
	check(#fValue.Strays({ [{}] = { transit } }, 1e6) == 0 and #fValue.Strays({ [{}] = { transit, standing } }, 1e6) == 1, "fort: a piece in transit is not a stray wall")

	CurTime, Angle, LerpAngle, SCHED_FORCED_GO_RUN, player = realTime, realAngle, realLerp, realSched, realPlayer
end
