-- The judge's fort-building scenes (dev/judge/build_a.md, requirement F2). build_a_run.py copies this into its own server clone
-- in place of probe.lua; builders do not edit it. It fields two bases and one squad by the mod's normal path, leaves the war
-- alone, and writes engine facts only: where every new prop is every 0.2 s, whether its physics object is frozen, where every
-- soldier is and whether he lives. To decide how a piece behaves it reads no flag or list of the mod; the one mod claim it records
-- is the TW_FortPiece claim (TW_Fort once fixed), to tell a fort piece from a thrown grenade or a vehicle part (a piece is any prop that was
-- not in the world when the part began). build_a_score.py does all the judging. It never sets TW.WatchAll: a watched part
-- has a player, an unwatched one has none.
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
file.CreateDir(DIR)
local G = include("tw_judge/situations_ground.lua")
local M, Errors, Err = G.M, G.Errors, G.Err
local Near, Open, Ground, Flat, V = G.Near, G.Open, G.Ground, G.Flat, G.V
local function Beat(text) file.Write(DIR .. "/progress.txt", text) end

local DT = 0.2 -- sample step, s
local CLASSES = { "prop_physics", "prop_dynamic", "prop_physics_multiplayer" }
local DEPOT = { "depot", "cache", "stockpile", "supplydrop", "yard" } -- class-name words of any place a side keeps material
local CARRIER_FAR = 5 * M -- a piece has been carried this far from where it first stood before the judge shoots its carrier
local LOOSE_S = 20 -- s the carrier's piece is watched after he falls, before the judge shoots every man of the side
local AFTER_S = 40 -- s watched after that

local Dmg, S = {}, nil -- last time each entity took damage; the part being recorded
hook.Add("EntityTakeDamage", "TWJudgeBuildA", function(ent) if S then Dmg[ent] = CurTime() end end)
-- the haul's own account of each piece (bought, lifted, set, fixed, dropped, lost and why), for diagnosis; never judged
local function At(e) if IsValid(e) then local p = e:GetPos() return { math.Round(p.x), math.Round(p.y), math.Round(p.z) } end end
hook.Add("TW_PieceEvent", "TWJudgeBuildA", function(job, event, why)
	if not S or #S.events >= 2000 then return end
	local rec = S.byEnt[job.Ent]
	S.events[#S.events + 1] = { e = job.Ent, t = math.Round(CurTime() - S.T0, 2), piece = rec and rec.id, ent = IsValid(job.Ent) and job.Ent:EntIndex() or nil,
		event = event, why = why ~= nil and tostring(why) or nil, at = At(job.Ent), man = At(job.Man), to = job.To and { math.Round(job.To.x), math.Round(job.To.y), math.Round(job.To.z) } }
end)

local function Wait(secs)
	local till = CurTime() + secs
	while CurTime() < till do coroutine.yield() end
end
local function Alive(e) return IsValid(e) and e:Health() > 0 and e:GetCollisionGroup() ~= COLLISION_GROUP_WEAPON end
local function R1(n) return math.Round(n, 1) end

-- Scene parts ---------------------------------------------------------------------------------------------------------
local function Base(pos, points)
	local b = ents.Create("tw_base")
	b:SetPos(pos + Vector(0, 0, 2))
	b:Spawn()
	b:Activate()
	b:SetExclusion(500)
	b:SetIncomeMult(0) -- nothing is bought but what the scene gives: the points below are the whole budget
	b:SetPoints(points)
	return b
end
local PieceSet = {}
local function Scrub()
	for _, class in ipairs({ "tw_base", "tw_soldier", "prop_ragdoll" }) do
		for _, e in ipairs(ents.FindByClass(class)) do SafeRemoveEntity(e) end
	end
	for _, bot in ipairs(player.GetBots()) do bot:Kick("part over") end
	Wait(1) -- the mod takes a base's own pieces down when the base goes
	for _, class in ipairs(CLASSES) do
		for _, e in ipairs(ents.FindByClass(class)) do if not PieceSet[e] then SafeRemoveEntity(e) end end
	end
end

-- The ground: open, flat ground for the fort side, an enemy base 2200 to 4200 u off, chosen from the mod's own walkable points.
local Site
local function FindSite()
	for _ = 1, 300 do
		local q = G.Node()
		if not q then return end
		coroutine.yield()
		local flat = 0
		for _, p in ipairs(G.Ring(q, 700)) do if math.abs(p.z - q.z) <= 60 then flat = flat + 1 end end
		if Open(q) and flat >= 8 then -- the centre and at least seven of the eight points 700 u round it
			local foe = Near(2200, 4200, q, function(p) return Open(p) end, 80)
			if foe then return { a = q, b = foe } end
		end
	end
end

local function Sample(i, t)
	local S, bases = S, S.bases
	local nearest = function(x, y)
		local best, bi = math.huge, 1
		for k, b in ipairs(bases) do
			local d = (b.x - x) ^ 2 + (b.y - y) ^ 2
			if d < best then best, bi = d, k end
		end
		return bi
	end
	if i % 10 == 0 then -- depots: any entity whose class names a place a side keeps material
		S.depots = {}
		for _, e in ipairs(ents.GetAll()) do
			local c = e:GetClass()
			for _, w in ipairs(DEPOT) do
				if string.find(c, w, 1, true) then
					local p = e:GetPos()
					S.depots[#S.depots + 1] = { math.floor(p.x), math.floor(p.y), math.floor(p.z), c, nearest(p.x, p.y) }
					break
				end
			end
		end
	end
	if i % 10 == 0 then -- a forward post stocks supply of its own (sv_fort.lua F.Depot): the works register names it, by its owner
		for _, w in ipairs(TW and TW.Works and TW.Works.List or {}) do
			if w.Kind == "post" and IsValid(w.Ent) and IsValid(w.Owner) then
				local p, o = w.Ent:GetPos(), w.Owner:GetPos()
				S.depots[#S.depots + 1] = { math.floor(p.x), math.floor(p.y), math.floor(p.z), "post", nearest(o.x, o.y) }
			end
		end
	end
	for _, class in ipairs(CLASSES) do
		for _, e in ipairs(ents.FindByClass(class)) do
			if not S.skip[e] and not S.byEnt[e] and not e:IsWeapon() and #S.pieces < 400 then
				local p = e:GetPos()
				local lo, hi = e:WorldSpaceAABB()
				local tr = util.TraceLine({ start = Vector(p.x, p.y, hi.z + 400), endpos = Vector(p.x, p.y, hi.z - 800), mask = MASK_SOLID_BRUSHONLY })
				local rec = { id = #S.pieces + 1, ent = e, class = e:GetClass(), model = e:GetModel(), side = nearest(p.x, p.y), t0 = t,
					ztop = R1(hi.z), zlow = R1(lo.z), gz = tr.Hit and R1(tr.HitPos.z) or nil, rows = {} }
				S.pieces[#S.pieces + 1], S.byEnt[e] = rec, rec
			end
		end
	end
	for _, rec in ipairs(S.pieces) do
		if not rec.lost then
			local e = rec.ent
			if IsValid(e) then
				local p, ph = e:GetPos(), e:GetPhysicsObject()
				local par = e:GetParent()
				rec.flag = rec.flag or e:GetNW2Bool("TW_FortPiece", false) or e.TW_FortPiece ~= nil or e:GetNW2Bool("TW_Fort", false) or nil -- the builder's own claim, from purchase, that this prop is a fort piece (TW_FortPiece; TW_Fort once fixed): used only to tell a fort piece from a thrown grenade or a vehicle part, never to judge it
				if rec.flag or t - rec.t0 < 25 or i % 5 == 0 then -- an unclaimed prop is followed closely for 25 s, then once a second
				rec.rows[#rec.rows + 1] = { i, t, R1(p.x), R1(p.y), R1(p.z), (not IsValid(ph) or not ph:IsMotionEnabled()) and 1 or 0, IsValid(par) and par:EntIndex() or 0 }
				end
				rec.last = p
			else
				local nearMan = math.huge
				for _, m in ipairs(S.men) do
					local r = m.rows[#m.rows]
					if r and r[6] == 1 and rec.last then nearMan = math.min(nearMan, rec.last:Distance(Vector(r[3], r[4], r[5]))) end
				end
				rec.lost = { i = i, t = t, dmg = Dmg[e] and R1(t - (Dmg[e] - S.T0)) or nil, man = nearMan < math.huge and math.floor(nearMan) or nil }
			end
		end
	end
	for _, e in ipairs(ents.FindByClass("tw_soldier")) do
		local rec = S.manByEnt[e]
		local p = e:GetPos()
		if not rec then
			rec = { id = e:EntIndex(), ent = e, side = nearest(p.x, p.y), rows = {} }
			S.men[#S.men + 1], S.manByEnt[e] = rec, rec
		end
		rec.rows[#rec.rows + 1] = { i, t, R1(p.x), R1(p.y), R1(p.z), Alive(e) and 1 or 0 }
	end
	for _, rec in ipairs(S.men) do
		if not IsValid(rec.ent) and not rec.gone then
			rec.gone = true
			rec.rows[#rec.rows + 1] = { i, t, rec.rows[#rec.rows][3], rec.rows[#rec.rows][4], rec.rows[#rec.rows][5], 0 }
		end
	end
end

local function Shoot(man)
	local d = DamageInfo()
	d:SetDamage(100000) d:SetDamageType(DMG_BULLET)
	d:SetAttacker(game.GetWorld()) d:SetInflictor(game.GetWorld())
	man:TakeDamageInfo(d)
end
local function Kill(man)
	for _ = 1, 6 do
		if not Alive(man) then return true end
		Shoot(man)
		Wait(0.3)
	end
	return not Alive(man)
end
local function NearestAlive(sideIdx, p, maxD)
	local best, bd = nil, maxD
	for _, m in ipairs(S.men) do
		if m.side == sideIdx and Alive(m.ent) then
			local d = m.ent:GetPos():Distance(p)
			if d < bd then best, bd = m, d end
		end
	end
	return best
end

-- One part: stage it, record Secs of game time, and (interrupt) shoot the carrier when a piece is far from where it started.
local function Part(name, o)
	local cv = GetConVar("tw_haul")
	RunConsoleCommand("tw_haul", o.haul and "1" or "0") -- the carried build on, or today's rising path (the opposite)
	Scrub() Wait(3)
	if not Site then return G.Write("ba_" .. name, { staged = false, why = "no flat open ground with an enemy base spot 2200 to 4200 u off", shots = {} }) end
	local a, b = Base(Site.a, 400), Base(Site.b, 0)
	if not (TW.BasesHostile and TW.BasesHostile(a, b)) then
		return G.Write("ba_" .. name, { staged = false, why = "the two bases came out friendly", shots = {} })
	end
	local squad
	for _ = 1, 40 do -- the mod refuses while its NPC count is over its cap or a warm-up runs: the last part's men are still going
		squad = TW.Infantry.SpawnSquad(a, Site.a, "rifle", 7)
		if squad then break end
		Wait(1)
	end
	if not squad or #squad.Members < 4 then return G.Write("ba_" .. name, { staged = false, why = "the squad did not spawn", shots = {} }) end
	local bot
	if o.watched then
		util.PrecacheModel("models/player/kleiner.mdl")
		bot = player.CreateNextBot("Judge")
		if not IsValid(bot) then return G.Write("ba_" .. name, { staged = false, why = "no bot player slot", shots = {} }) end
		Wait(1)
		local away = (Site.a - Site.b):GetNormalized()
		local at = Ground(Site.a.x + away.x * 450, Site.a.y + away.y * 450, Site.a.z) or Site.a
		bot:SetPos(at) bot:GodEnable() bot:SetEyeAngles((Site.a - at):Angle())
		bot:AddFlags(FL_NOTARGET) -- a watcher, not a target: a side-less player is an enemy to every side (tw_hunt_players)
	end
	local skip = {}
	for _, class in ipairs(CLASSES) do for _, e in ipairs(ents.FindByClass(class)) do skip[e] = true PieceSet[e] = true end end
	S = { skip = skip, byEnt = {}, pieces = {}, men = {}, manByEnt = {}, depots = {}, kills = {}, events = {},
		bases = { { x = Site.a.x, y = Site.a.y, z = Site.a.z }, { x = Site.b.x, y = Site.b.y, z = Site.b.z } }, T0 = CurTime() }
	local points0 = IsValid(a) and a:GetPoints() or 0
	local i, nextAt, killed, killedAll, tKill, doomed = 0, 0, nil, false, nil, nil
	local carrier, endAt = nil, o.secs
	while true do
		local t = CurTime() - S.T0
		if t >= nextAt then
			nextAt = nextAt + DT
			i = i + 1
			Sample(i, math.Round(t, 2))
			if o.interrupt and not killed and t < o.secs then
				for _, rec in ipairs(S.pieces) do
					local r, f = rec.rows[#rec.rows], rec.rows[1]
					local prev = rec.rows[#rec.rows - 1]
					local speed = prev and Vector(r[3] - prev[3], r[4] - prev[4], r[5] - prev[5]):Length() / math.max(r[2] - prev[2], 0.05)
					-- only a prop the mod claims as a work can be a piece being carried: a thrown grenade or a driven vehicle is not
					if r and f and not rec.lost and rec.flag and speed and speed > 20
						and Flat(Vector(r[3], r[4], r[5]), Vector(f[3], f[4], f[5])) >= CARRIER_FAR then
						local man = NearestAlive(rec.side, Vector(r[3], r[4], r[5]), 150)
						if man then carrier = { man = man, piece = rec } break end
					end
				end
				if carrier then
					local p = carrier.man.ent:GetPos()
					killed = { kind = "carrier", i = i, t = math.Round(t, 2), man = carrier.man.id, piece = carrier.piece.id, at = V(p) }
					S.kills[#S.kills + 1] = killed
					tKill, endAt = t, t + LOOSE_S + AFTER_S
					Kill(carrier.man.ent)
				end
			end
			if killed and not killedAll and t >= tKill + LOOSE_S then
				killedAll = true
				S.kills[#S.kills + 1] = { kind = "all", i = i, t = math.Round(t, 2) }
				doomed = {}
				for _, m in ipairs(S.men) do if Alive(m.ent) then doomed[#doomed + 1] = m.ent end end
			end
			-- the side's men at the kill are shot once a sample until dead, so the recording never pauses (a wait per man
			-- left a 20 s hole); men the side buys afterwards are not shot
			for _, ent in ipairs(doomed or {}) do if Alive(ent) then Shoot(ent) end end
			if t >= endAt then break end
		end
		coroutine.yield()
	end
	local works = 0
	for _, w in ipairs(TW.Works and TW.Works.List or {}) do if w.Kind == "cover" then works = works + 1 end end
	local diag = { squad_dist = {} }
	local F = TW.Fort
	if F then -- diagnosis only, never judged: why a part built nothing
		diag.plan = F.Plans and F.Plans[a] and #F.Plans[a].Pieces or false
		diag.listed = F.Pieces and F.Pieces[a] and #F.Pieces[a] or 0
		diag.digs = F.Digs and F.Digs[a] and true or false
		diag.mines = F.Mines and #F.Mines or 0
	end
	for _, m in ipairs(S.men) do
		if IsValid(m.ent) and #diag.squad_dist < 12 then diag.squad_dist[#diag.squad_dist + 1] = math.floor(Flat(m.ent:GetPos(), Site.a)) end
	end
	local pieces, men = {}, {}
	for k, rec in ipairs(S.pieces) do
		pieces[k] = { id = rec.id, flag = rec.flag and true or false, class = rec.class, model = rec.model, side = rec.side, t0 = rec.t0, ztop = rec.ztop, zlow = rec.zlow, gz = rec.gz, rows = rec.rows, lost = rec.lost }
	end
	for k, rec in ipairs(S.men) do men[k] = { id = rec.id, side = rec.side, rows = rec.rows } end
	for _, ev in ipairs(S.events) do -- a piece bought before the scan first saw it gets its id now
		local rec = ev.e and S.byEnt[ev.e]
		ev.piece, ev.e = ev.piece or rec and rec.id, nil
	end
	local data = { staged = true, part = name, watched = o.watched and true or false, interrupt = o.interrupt and true or false, secs = o.secs, dt = DT, haul = o.haul and true or false, haul_cvar = cv ~= nil,
		bases = S.bases, depots = S.depots, pieces = pieces, men = men, kills = S.kills, events = S.events, carrier_found = killed ~= nil,
		points = { points0, IsValid(a) and a:GetPoints() or nil }, works_cover = works, diag = diag, shots = {} }
	S = nil
	G.Write("ba_" .. name, data)
end

local function Run()
	local state = (Job.seed or 1) % 2147483646 + 1
	local function Rand(n) state = state * 48271 % 2147483647 return state % n + 1 end
	G.Load(TW.Nav.Pos, TW.Nav.Count, Rand)
	while TW.JobRunning("inf_warmup") do coroutine.yield() end
	Wait(3)
	Site = FindSite()
	local secs = Job.secs or 240
	local order = { "main", "unwatched" }
	if Rand(2) == 2 then order = { "unwatched", "main" } end -- which of the pair runs first is the seed's, so neither is helped by running second
	local parts = { main = { watched = true, secs = secs, haul = true }, unwatched = { watched = false, secs = secs, haul = true },
		interrupt = { watched = true, secs = secs, interrupt = true, haul = true }, legacy = { watched = true, secs = secs, haul = false } }
	local was = GetConVar("tw_haul") and GetConVar("tw_haul"):GetString() or nil
	for _, name in ipairs({ order[1], "interrupt", order[2], "legacy" }) do
		if not Job.parts or table.HasValue(Job.parts, name) then
			Beat("part " .. name)
			local ok, why = xpcall(Part, debug.traceback, name, parts[name])
			if not ok then Err(why) S = nil G.Write("ba_" .. name, { staged = false, why = "probe error: " .. tostring(why), shots = {} }) end
		end
	end
	if was then RunConsoleCommand("tw_haul", was) end -- leave the setting as found
	Scrub()
end

local function Done(why)
	hook.Remove("Think", "TWJudgeBuildA")
	file.Write(DIR .. "/done.txt", why)
end
local function Go()
	local co = coroutine.create(Run)
	local beatAt = 0
	hook.Add("Think", "TWJudgeBuildA", function()
		if SysTime() >= beatAt then beatAt = SysTime() + 3 Beat("scene time " .. math.floor(CurTime())) end
		local ok, why = coroutine.resume(co)
		if not ok then Done("error") Err(why) G.Write("ba_fatal", { staged = false, why = tostring(why), shots = {} }) return end
		if coroutine.status(co) == "dead" then Done("done") end
	end)
end

hook.Add("InitPostEntity", "TWJudgeBuildA", function()
	local tries = 0
	Beat("waiting for the mod and its navigation")
	timer.Create("TWJudgeWait", 2, 0, function()
		tries = tries + 1
		Beat("waiting for navigation " .. tries)
		if TW and TW.War and TW.Nav then
			if TW.Nav.Ready then timer.Remove("TWJudgeWait") return Go() end
			if not TW.JobRunning("nav_build") then TW.Nav.Build() end
		end
		if tries > 150 then timer.Remove("TWJudgeWait") G.Write("ba_fatal", { staged = false, why = "navigation never ready", shots = {} }) Done("no nav") end
	end)
end)
