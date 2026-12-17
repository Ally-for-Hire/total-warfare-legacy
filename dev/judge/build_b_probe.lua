-- The judge's recorder for Building B (dev/judge/build_b.md, requirement F3 "Works"). build_b_run.py copies this into its own server
-- clone in place of probe.lua; it is never part of the mod and builders do not edit it. It starts a war the way the "Start a war here"
-- button does, lets it run, and writes engine facts only: where every soldier near a work stands each second, every bullet a soldier
-- fires near one, and, at 55% of the war and at its end, what a player-sized hull, a line trace and a bot can do at each site (doors,
-- slits, guns, ladders). At the end it builds control structures of plain props and measures them with the same functions, so the
-- scorer can tell a measurement that works from one that does not. build_b_score.py does all the judging. The one claim of the mod it
-- reads is TW_Fort / TW_FortPiece (and the class tw_structure), to tell a work from a grenade or a vehicle part.
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
local DURATION, SIDES, SEED = Job.duration or 900, Job.sides or 2, Job.seed or 1
file.CreateDir(DIR)
local G = include("tw_judge/situations_ground.lua")
local Errors, Err = G.Errors, G.Err

local function Beat(text) file.Write(DIR .. "/progress.txt", text) end
local function R1(n) return math.Round(n, 1) end
local function P3(p) return { R1(p.x), R1(p.y), R1(p.z) } end
local HMIN, HMAX = Vector(-16, -16, 0), Vector(16, 16, 72)

-- Engine questions -------------------------------------------------------------------------------------------------
local function Solid(e) return not (e:IsPlayer() or e:IsNPC() or e:IsNextBot() or e:GetClass() == "tw_soldier" or e:GetClass() == "tw_base") end
local function Hull(a, b, mins, maxs)
	return util.TraceHull({ start = a, endpos = b, mins = mins or HMIN, maxs = maxs or HMAX, mask = MASK_PLAYERSOLID, filter = Solid })
end
local function Fits(p)
	local t = Hull(p, p)
	return not t.Hit and not t.StartSolid
end
local function Line(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK_SHOT, filter = Solid }) end
-- The floor under (x, y), searched from z + up down to z - down; nil under a roof's solid or on a steep face.
local function Floor(x, y, z, up, down)
	local t = util.TraceHull({ start = Vector(x, y, z + up), endpos = Vector(x, y, z - down), mins = Vector(-4, -4, 0), maxs = Vector(4, 4, 1), mask = MASK_PLAYERSOLID, filter = Solid })
	if t.StartSolid or not t.Hit or t.HitNormal.z < 0.7 then return nil end
	return t.HitPos.z
end

-- Time ---------------------------------------------------------------------------------------------------------------
local nextBeat = 0
local function Wait(secs)
	local till = CurTime() + secs
	while CurTime() < till do
		if SysTime() > nextBeat then nextBeat = SysTime() + 3 Beat("measuring " .. math.floor(CurTime())) end
		coroutine.yield()
	end
end
local function Pace(n, every) if n % every == 0 then coroutine.yield() end end

-- The war: bases, soldiers, claimed works ---------------------------------------------------------------------------
local Init, Recs, RecN, Bases, SideOf, Hostile = {}, {}, 0, {}, setmetatable({}, { __mode = "k" }), {}
local Rows, Shots, Centres, Start = {}, {}, {}, nil
local MAXROWS, MAXSHOTS = 160000, 6000

local function NearestBase(p)
	local best, bi = math.huge, 0
	for i, b in ipairs(Bases) do
		local d = (b.x - p.x) ^ 2 + (b.y - p.y) ^ 2
		if d < best then best, bi = d, i end
	end
	return bi
end
local GUNWORDS = { "gun", "cannon", "mortar", "howitzer", "launcher", "tube", "flak", "fim_92", "amraam" }
local function GunLike(e)
	local s = string.lower(e:GetClass() .. " " .. (e:GetModel() or ""))
	for _, w in ipairs(GUNWORDS) do if string.find(s, w, 1, true) then return true end end
	return false
end
local function Claimed(e)
	return e:GetClass() == "tw_structure" or e:GetNW2Bool("TW_Fort", false) or e:GetNW2Bool("TW_FortPiece", false) or e.TW_Fort ~= nil or e.TW_FortPiece ~= nil
end
local SKIP = { tw_soldier = true, tw_base = true, tw_missile = true, prop_ragdoll = true, player = true }
local function Eligible(e)
	return IsValid(e) and not Init[e] and not Recs[e] and not SKIP[e:GetClass()] and not e:IsPlayer() and not e:IsNPC() and not e:IsWeapon() and not e:IsNextBot()
end
local function Frozen(e)
	local ph = e:GetPhysicsObject()
	return not IsValid(ph) or not ph:IsMotionEnabled()
end
local function Add(e, claim, t)
	RecN = RecN + 1
	local p = e:GetPos()
	Recs[e] = { id = RecN, ent = e, class = e:GetClass(), model = e:GetModel(), claim = claim, t0 = t, p0 = P3(p), side = NearestBase(p) }
end

local function Scan(t)
	local fresh = {}
	for _, e in ipairs(ents.GetAll()) do
		if Eligible(e) then
			if Claimed(e) then Add(e, true, t) else fresh[#fresh + 1] = e end
		end
	end
	for _, e in ipairs(fresh) do -- a door, ladder or fixed gun within 150 u of a claimed piece belongs to the work
		local c = e:GetClass()
		local name = string.find(c, "door", 1, true) or string.find(c, "ladder", 1, true)
		if (name or (GunLike(e) and Frozen(e))) and not e:GetParent():IsValid() then
			local p = e:GetPos()
			for other, r in pairs(Recs) do
				if r.claim and IsValid(other) and other:GetPos():DistToSqr(p) < 150 * 150 then Add(e, false, t) break end
			end
		end
	end
	Centres = {}
	for e, r in pairs(Recs) do
		if IsValid(e) then
			local p = e:GetPos()
			Centres[#Centres + 1] = { p.x, p.y }
		end
	end
end
local function NearAWork(p, r)
	local r2 = r * r
	for _, c in ipairs(Centres) do
		if (c[1] - p.x) ^ 2 + (c[2] - p.y) ^ 2 < r2 then return true end
	end
	return false
end

local function Men(t)
	for _, e in ipairs(ents.FindByClass("tw_soldier")) do
		if IsValid(e) then
			local p = e:GetPos()
			local side = SideOf[e]
			if not side then side = NearestBase(p) SideOf[e] = side end
			local alive = e:Health() > 0 and e:GetCollisionGroup() ~= COLLISION_GROUP_WEAPON
			local near = #Rows < MAXROWS and NearAWork(p, 1600)
			if near then Rows[#Rows + 1] = { t, e:EntIndex(), side, R1(p.x), R1(p.y), R1(p.z), alive and 1 or 0 } end
		end
	end
end

hook.Add("EntityFireBullets", "TWJudgeBuildB", function(ent, data)
	if not Start or #Shots >= MAXSHOTS or not IsValid(ent) or ent:GetClass() ~= "tw_soldier" or not data.Src then return end
	if NearAWork(data.Src, 800) then
		local p = ent:GetPos()
		Shots[#Shots + 1] = { R1(CurTime() - Start), ent:EntIndex(), SideOf[ent] or NearestBase(p), R1(p.x), R1(p.y), R1(p.z), R1(data.Src.x), R1(data.Src.y), R1(data.Src.z) }
	end
end)

-- Sites ----------------------------------------------------------------------------------------------------------------
local function Cluster()
	local list = {}
	for e, r in pairs(Recs) do
		if IsValid(e) then
			r.lo, r.hi = e:WorldSpaceAABB()
			list[#list + 1] = r
		end
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	local parent = {}
	for i = 1, #list do parent[i] = i end
	local function Find(i) while parent[i] ~= i do parent[i] = parent[parent[i]] i = parent[i] end return i end
	for i = 1, #list do
		local a = list[i]
		for j = i + 1, #list do
			local b = list[j]
			if a.lo.x - 80 <= b.hi.x and b.lo.x - 80 <= a.hi.x and a.lo.y - 80 <= b.hi.y and b.lo.y - 80 <= a.hi.y and a.lo.z - 80 <= b.hi.z and b.lo.z - 80 <= a.hi.z then
				parent[Find(j)] = Find(i)
			end
		end
		Pace(i, 80)
	end
	local sites, by = {}, {}
	for i, r in ipairs(list) do
		local k = Find(i)
		local s = by[k]
		if not s then s = { recs = {} } by[k], sites[#sites + 1] = s, s end
		s.recs[#s.recs + 1] = r
	end
	for _, s in ipairs(sites) do
		local lo, hi = Vector(math.huge, math.huge, math.huge), Vector(-math.huge, -math.huge, -math.huge)
		s.key, s.claimed, s.special, s.set = s.recs[1].id, 0, false, {}
		for _, r in ipairs(s.recs) do
			lo = Vector(math.min(lo.x, r.lo.x), math.min(lo.y, r.lo.y), math.min(lo.z, r.lo.z))
			hi = Vector(math.max(hi.x, r.hi.x), math.max(hi.y, r.hi.y), math.max(hi.z, r.hi.z))
			s.set[r.ent] = true
			if r.claim then s.claimed = s.claimed + 1 end
			if r.gunlike == nil then r.gunlike = GunLike(r.ent) end
			if string.find(r.class, "door", 1, true) or string.find(r.class, "ladder", 1, true) or r.gunlike or r.class == "tw_structure" then s.special = true end
		end
		s.lo, s.hi, s.side = lo, hi, s.recs[1].side
	end
	return sites
end

-- Measurements -------------------------------------------------------------------------------------------------------
local Bot, Drive
hook.Add("StartCommand", "TWJudgeBuildB", function(ply, cmd)
	if not Drive or ply ~= Bot then return end
	cmd:ClearMovement()
	cmd:ClearButtons()
	cmd:SetViewAngles(Drive.ang)
	cmd:SetForwardMove(Drive.fwd or 0)
	cmd:SetButtons(Drive.buttons or 0)
end)
local function EnsureBot()
	if IsValid(Bot) then return Bot end
	util.PrecacheModel("models/player/kleiner.mdl")
	Bot = player.CreateNextBot("Judge")
	if IsValid(Bot) then Bot:GodEnable() Bot:SetNoTarget(true) end
	return Bot
end

--- Standing-hull places inside the site: { x, y, z, closed } with at least 5 of 8 chest-height rays ending on the site's own pieces within 300 u.
local function Interior(site)
	local pts, n = {}, 0
	local lo, hi, set = site.lo, site.hi, site.set
	for x = lo.x, hi.x, 24 do
		for y = lo.y, hi.y, 24 do
			n = n + 1
			Pace(n, 60)
			local z = Floor(x, y, lo.z + 30, 0, 100)
			if z then
				local p = Vector(x, y, z + 1)
				if Fits(p) then
					local closed = 0
					for a = 0, 315, 45 do
						local d = Angle(0, a, 0):Forward()
						local t = Line(p + Vector(0, 0, 40), p + Vector(0, 0, 40) + d * 300)
						if t.Hit and not t.HitSky and set[t.Entity] then closed = closed + 1 end
					end
					if closed >= 5 then pts[#pts + 1] = { x = x, y = y, z = z + 1, closed = closed } end
				end
			end
		end
	end
	return pts
end

-- Reach: can the standing hull walk from outside to any inside point; returns ok and the entities that blocked a step.
local STEP = 16
local function Reach(site, pts)
	local M = 140
	local lo, hi = site.lo, site.hi
	local x0, y0 = lo.x - M, lo.y - M
	local nx, ny = math.ceil((hi.x - lo.x + 2 * M) / STEP), math.ceil((hi.y - lo.y + 2 * M) / STEP)
	if nx * ny > 12000 then return nil, {}, "site too large" end
	local goal = {}
	for _, p in ipairs(pts) do
		local ci, cj = math.floor((p.x - x0) / STEP), math.floor((p.y - y0) / STEP)
		for di = -1, 1 do for dj = -1, 1 do goal[(ci + di) * 4096 + cj + dj] = true end end
	end
	local seen, queue, blockers, head = {}, {}, {}, 1
	local function Cell(i, j, from)
		local k = i * 4096 + j
		if seen[k] or i < 0 or j < 0 or i >= nx or j >= ny then return end
		local x, y = x0 + i * STEP + STEP / 2, y0 + j * STEP + STEP / 2
		local z = Floor(x, y, from and from.z or lo.z, from and 20 or 60, from and 24 or 160)
		if not z then return end
		local p = Vector(x, y, z + 1)
		if not Fits(p) then return end
		if from then
			local top = math.max(from.z, p.z)
			local t = Hull(Vector(from.x, from.y, top + 1), Vector(x, y, top + 1))
			if t.Hit or t.StartSolid then
				if IsValid(t.Entity) and not t.Entity:IsWorld() then blockers[t.Entity] = true end
				return
			end
		end
		seen[k] = true
		queue[#queue + 1] = { x = x, y = y, z = z + 1, i = i, j = j }
	end
	for i = 0, nx - 1 do for _, j in ipairs({ 0, 1, ny - 2, ny - 1 }) do Cell(i, j) end end
	for j = 0, ny - 1 do for _, i in ipairs({ 0, 1, nx - 2, nx - 1 }) do Cell(i, j) end end
	while head <= #queue do
		local c = queue[head]
		head = head + 1
		if goal[c.i * 4096 + c.j] then return true, blockers end
		Cell(c.i + 1, c.j, c) Cell(c.i - 1, c.j, c) Cell(c.i, c.j + 1, c) Cell(c.i, c.j - 1, c)
		Pace(head, 60)
	end
	return false, blockers
end

local function Door(site, pts)
	local res = { reach = "none", used = 0, blockers = {} }
	if #pts == 0 then res.reach = "no inside" return res end
	for round = 0, 2 do
		local ok, blockers, why = Reach(site, pts)
		if ok == nil then res.reach, res.why = "unknown", why return res end
		if ok then res.reach = round == 0 and "gap" or "opened" return res end
		local n = 0
		for e in pairs(blockers) do
			if IsValid(e) and n < 8 and (site.set[e] or Recs[e] or string.find(e:GetClass(), "door", 1, true)) then
				n = n + 1
				res.blockers[#res.blockers + 1] = e:GetClass()
				local lo, hi = e:WorldSpaceAABB()
				local body = false
				for _, o in ipairs(ents.FindInBox(lo - Vector(48, 48, 8), hi + Vector(48, 48, 8))) do
					if o:IsPlayer() or o:IsNPC() or o:IsNextBot() or o:GetClass() == "tw_soldier" then body = true end
				end
				if body then
					res.skipped = (res.skipped or 0) + 1
				elseif IsValid(EnsureBot()) then
					local okc, why2 = pcall(function() e:Use(Bot, Bot, USE_TOGGLE, 1) end)
					if not okc then Err("Use: " .. tostring(why2)) end
					res.used = res.used + 1
				end
			end
		end
		if n == 0 or round == 2 then break end
		Wait(2.5)
	end
	return res
end

local function Slit(site, pts)
	local res = { points = 0, blocked_share = 0, slit = 0, slit_both = 0, door_rays = 0, open = 0 }
	if #pts == 0 then return res end
	table.sort(pts, function(a, b) return a.closed > b.closed end)
	local set, best = site.set, nil
	for k = 1, math.min(8, #pts) do
		local pt = pts[k]
		local p = Vector(pt.x, pt.y, pt.z)
		local s = p + Vector(0, 0, 50)
		local blocked, slit, both, door, open = 0, 0, 0, 0, 0
		for a = 0, 350, 10 do
			local d = Angle(0, a, 0):Forward()
			local e = s + d * 600
			local t = Line(s, e)
			if t.Hit and not t.HitSky and set[t.Entity] and t.Fraction * 600 <= 300 then
				blocked = blocked + 1
			elseif not t.Hit or t.HitSky then
				open = open + 1
				local h = Hull(p + Vector(0, 0, 1), p + d * 200 + Vector(0, 0, 1))
				if not h.Hit and not h.StartSolid then
					door = door + 1
				else
					slit = slit + 1
					local back = Line(e, s)
					if not back.Hit or back.HitPos:Distance(s) < 6 then both = both + 1 end
				end
			end
		end
		local row = { blocked = blocked, slit = slit, both = both, door = door, open = open, at = P3(p) }
		if not best or (both > 0 and blocked >= 18) and not (best.both > 0 and best.blocked >= 18) or both > best.both then best = row end
		res.points = res.points + 1
		Pace(k, 1)
	end
	for k, v in pairs(best or {}) do res[k] = v end
	res.blocked_share = (best and best.blocked or 0) / 36
	res.slit_both = best and best.both or 0
	return res
end

local function Guns(site)
	local out = {}
	for _, r in ipairs(site.recs) do
		local g = r.ent
		if IsValid(g) and (r.gunlike or r.forceGun) then
			local p = g:LocalToWorld(g:OBBCenter())
			local glo, ghi = g:WorldSpaceAABB()
			local f = g:GetForward()
			local att = g:LookupAttachment("muzzle")
			if att > 0 then
				local a = g:GetAttachment(att)
				if a then f = a.Ang:Forward() end
			end
			f = Vector(f.x, f.y, 0)
			if f:LengthSqr() < 0.01 then f = Vector(1, 0, 0) end
			f:Normalize()
			local cover, cset = {}, {}
			for _, o in ipairs(site.recs) do
				if o ~= r and not o.gunlike and not o.forceGun and IsValid(o.ent) and o.ent:GetPos():Distance(p) < 400 then cover[#cover + 1] = o.ent cset[o.ent] = true end
			end
			local row = { class = r.class, model = r.model, pos = P3(p), fwd = { R1(f.x), R1(f.y) }, n_cover = #cover, fits = false }
			if #cover == 0 then
				row.why = "no pit"
			else
				local clo, chi = Vector(math.huge, math.huge, 0), Vector(-math.huge, -math.huge, 0)
				for _, c in ipairs(cover) do
					local a, b = c:WorldSpaceAABB()
					clo = Vector(math.min(clo.x, a.x), math.min(clo.y, a.y), 0)
					chi = Vector(math.max(chi.x, b.x), math.max(chi.y, b.y), 0)
				end
				row.inside = p.x >= clo.x and p.x <= chi.x and p.y >= clo.y and p.y <= chi.y
				local mins, maxs = glo - p + Vector(4, 4, 4), ghi - p - Vector(4, 4, 4)
				if maxs.x <= mins.x then mins.x, maxs.x = -1, 1 end
				if maxs.y <= mins.y then mins.y, maxs.y = -1, 1 end
				if maxs.z <= mins.z then mins.z, maxs.z = -1, 1 end
				local t = util.TraceHull({ start = p, endpos = p, mins = mins, maxs = maxs, mask = MASK_SOLID, filter = function(e) return e ~= g and (cset[e] or e:IsWorld()) end })
				row.penetrates = t.StartSolid or t.Hit
				local len = math.max(ghi.x - glo.x, ghi.y - glo.y) / 2 + 4
				local m = p + f * len
				local tr = util.TraceLine({ start = m, endpos = m + f * 400, mask = MASK_SHOT, filter = function(e) return e ~= g and Solid(e) end })
				row.clear = (not tr.Hit) or tr.Fraction * 400 >= 300
				row.first_hit = tr.Hit and R1(tr.Fraction * 400) or nil
				local sides = 0
				for _, d in ipairs({ -f, Vector(-f.y, f.x, 0), Vector(f.y, -f.x, 0) }) do
					local s = util.TraceLine({ start = p, endpos = p + d * 160, mask = MASK_SHOT, filter = function(e) return e ~= g and Solid(e) end })
					if s.Hit and cset[s.Entity] then sides = sides + 1 end
				end
				row.sides = sides
				row.fits = row.inside and not row.penetrates and row.clear and sides >= 2 or false
			end
			out[#out + 1] = row
		end
	end
	return out
end

local MAPLADDER = { "func_useableladder", "func_ladder", "info_ladder", "func_simpleladder" }
local function MapLadders()
	local out = {}
	for _, c in ipairs(MAPLADDER) do
		for _, e in ipairs(ents.FindByClass(c)) do
			local lo, hi = e:WorldSpaceAABB()
			out[#out + 1] = { lo = lo - Vector(40, 40, 40), hi = hi + Vector(40, 40, 40) }
		end
	end
	return out
end
local MapSet

local function InMap(x, y, z)
	for _, m in ipairs(MapSet or {}) do
		if x >= m.lo.x and x <= m.hi.x and y >= m.lo.y and y <= m.hi.y and z >= m.lo.z and z <= m.hi.z then return true end
	end
	return false
end

local function KV(e, k)
	local ok, kv = pcall(function() return e:GetKeyValues() end)
	local v = ok and kv and kv[k]
	if isvector(v) then return v end
	if type(v) == "string" then
		local x, y, z = string.match(v, "(%S+)%s+(%S+)%s+(%S+)")
		if x then return Vector(tonumber(x), tonumber(y), tonumber(z)) end
	end
end

local function Ladders(site, climb)
	local found = {}
	for _, r in ipairs(site.recs) do
		if IsValid(r.ent) and string.find(r.class, "ladder", 1, true) then
			local a, b = r.ent.JudgeFoot or KV(r.ent, "point0"), r.ent.JudgeTop or KV(r.ent, "point1")
			local lo, hi = r.ent:WorldSpaceAABB()
			local foot, top
			if a and b then
				foot, top = (a.z < b.z) and a or b, (a.z < b.z) and b or a
			else
				foot, top = Vector((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z), Vector((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, hi.z)
			end
			found[#found + 1] = { kind = "entity:" .. r.class, foot = foot, top = top, unbroken = true }
		end
	end
	if #site.recs >= 2 then
		local cols, n = {}, 0
		local lo, hi = site.lo, site.hi
		for x = lo.x - 60, hi.x + 60, 16 do
			for y = lo.y - 60, hi.y + 60, 16 do
				local zmin, zmax, gaps, last
				for z = lo.z - 24, lo.z + 520, 12 do
					n = n + 1
					Pace(n, 4000)
					if bit.band(util.PointContents(Vector(x, y, z)), CONTENTS_LADDER) ~= 0 and not InMap(x, y, z) then
						if not zmin then zmin, gaps = z, 0 elseif z - last > 12 then gaps = gaps + 1 end
						zmax, last = z, z
					end
				end
				if zmin then cols[#cols + 1] = { x = x, y = y, zmin = zmin, zmax = zmax, gaps = gaps } end
			end
		end
		local used = {}
		for i, c in ipairs(cols) do
			if not used[i] then
				local sx, sy, k, zmin, zmax, gaps = c.x, c.y, 1, c.zmin, c.zmax, c.gaps
				used[i] = true
				for j = i + 1, #cols do
					local d = cols[j]
					if not used[j] and math.abs(d.x - c.x) <= 24 and math.abs(d.y - c.y) <= 24 then
						used[j] = true
						sx, sy, k = sx + d.x, sy + d.y, k + 1
						zmin, zmax, gaps = math.min(zmin, d.zmin), math.max(zmax, d.zmax), math.max(gaps, d.gaps)
					end
				end
				found[#found + 1] = { kind = "contents", foot = Vector(sx / k, sy / k, zmin), top = Vector(sx / k, sy / k, zmax), unbroken = gaps == 0 }
			end
		end
	end
	local out = {}
	for idx, l in ipairs(found) do
		if #out >= 4 then break end
		local height = l.top.z - l.foot.z
		local row = { kind = l.kind, foot = P3(l.foot), top = P3(l.top), height = R1(height), unbroken = l.unbroken }
		local spot
		for _, r in ipairs({ 24, 36 }) do
			for a = 0, 315, 45 do
				local d = Angle(0, a, 0):Forward()
				local x, y = l.foot.x + d.x * r, l.foot.y + d.y * r
				local z = Floor(x, y, l.foot.z + 24, 0, 48)
				if z and math.abs(z - l.foot.z) <= 24 and Fits(Vector(x, y, z + 1)) then spot = spot or { pos = Vector(x, y, z + 1), dir = -d } end
			end
		end
		row.foot_ok = spot and true or false
		local landing = false
		for _, r in ipairs({ 24, 40, 56 }) do
			for a = 0, 315, 45 do
				local d = Angle(0, a, 0):Forward()
				local x, y = l.top.x + d.x * r, l.top.y + d.y * r
				local z = Floor(x, y, l.top.z + 40, 0, 80)
				if z and z >= l.top.z - 40 and z <= l.top.z + 30 and Fits(Vector(x, y, z + 1)) then landing = true end
			end
		end
		row.top_ok = landing
		if climb and spot and row.height >= 64 and IsValid(EnsureBot()) then
			Bot:SetMoveType(MOVETYPE_WALK)
			Bot:SetPos(spot.pos)
			Bot:SetVelocity(-Bot:GetVelocity())
			local ang = spot.dir:Angle()
			ang.p = -45
			local z0, best, t0 = Bot:GetPos().z, 0, CurTime()
			Drive = { ang = ang, fwd = 450, buttons = bit.bor(IN_FORWARD, IN_USE) }
			Bot:SetEyeAngles(ang)
			while CurTime() - t0 < 8 do
				if CurTime() - t0 > 0.6 then Drive.buttons = IN_FORWARD end
				best = math.max(best, Bot:GetPos().z - z0)
				coroutine.yield()
				if not IsValid(Bot) then break end
			end
			Drive = nil
			row.climbed = best >= math.min(height * 0.8, height - 30)
			row.rise = R1(best)
		end
		out[#out + 1] = row
		Pace(idx, 1)
	end
	return out
end

local function Measure(site, climb)
	local pts = Interior(site)
	local out = { key = site.key, side = site.side, n = #site.recs, claimed = site.claimed, lo = P3(site.lo), hi = P3(site.hi), n_interior = #pts, classes = {}, models = {} }
	for _, r in ipairs(site.recs) do
		out.classes[r.class] = (out.classes[r.class] or 0) + 1
		if r.model then out.models[r.model] = (out.models[r.model] or 0) + 1 end
	end
	out.first_t = site.recs[1].t0
	out.p0 = site.recs[1].p0
	out.inside = {}
	for i, p in ipairs(pts) do if i <= 60 then out.inside[#out.inside + 1] = { R1(p.x), R1(p.y), R1(p.z) } end end
	local s = Slit(site, pts)
	local d = Door(site, pts)
	out.door, out.slit = d, s
	out.guns = Guns(site)
	out.ladders = Ladders(site, climb)
	return out
end

-- Controls -----------------------------------------------------------------------------------------------------------
local CUBE, SMALL = "models/hunter/blocks/cube1x1x1.mdl", "models/hunter/blocks/cube025x025x025.mdl"
local function Prop(model, pos)
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return nil end
	e:SetModel(model)
	e:SetPos(pos)
	e:Spawn()
	e:Activate()
	local ph = e:GetPhysicsObject()
	if IsValid(ph) then ph:EnableMotion(false) end
	return e
end

local function ControlGround()
	for _ = 1, 400 do
		local q = G.Node()
		if not q then return end
		coroutine.yield()
		local ok = true
		for gx = -4, 4 do
			for gy = -4, 4 do
				local z = Floor(q.x + gx * 60, q.y + gy * 60, q.z + 20, 40, 40)
				if not z or math.abs(z - q.z) > 4 or not Fits(Vector(q.x + gx * 60, q.y + gy * 60, z + 1)) then ok = false break end
			end
			if not ok then break end
		end
		if ok and not NearAWork(q, 700) then return q end
	end
end

local function Control(name, origin, make)
	local made, size = {}, nil
	local probe = Prop(CUBE, origin + Vector(0, 0, 400))
	if not probe then return { name = name, staged = false, why = "no prop" } end
	local a, b = probe:OBBMins(), probe:OBBMaxs()
	size = b.x - a.x
	probe:Remove()
	local function Cube(gx, gy, layer, lift, model)
		local e = Prop(model or CUBE, origin + Vector(gx * size, gy * size, (layer + 0.5) * size + (lift or 0)))
		if e then made[#made + 1] = e end
		return e
	end
	local extra = make(Cube, size, origin, made) or {}
	local site = { recs = {}, set = {}, lo = Vector(math.huge, math.huge, math.huge), hi = Vector(-math.huge, -math.huge, -math.huge), key = -1, side = 0, claimed = 0 }
	for _, e in ipairs(made) do
		if IsValid(e) then
			local lo, hi = e:WorldSpaceAABB()
			local rec = { ent = e, class = e:GetClass(), model = e:GetModel(), claim = false, t0 = 0, p0 = P3(e:GetPos()), side = 0, gunlike = false, forceGun = extra.gun == e }
			if string.find(e:GetClass(), "ladder", 1, true) then rec.gunlike = false end
			site.recs[#site.recs + 1] = rec
			site.set[e] = true
			site.lo = Vector(math.min(site.lo.x, lo.x), math.min(site.lo.y, lo.y), math.min(site.lo.z, lo.z))
			site.hi = Vector(math.max(site.hi.x, hi.x), math.max(site.hi.y, hi.y), math.max(site.hi.z, hi.z))
		end
	end
	Wait(0.5)
	local m = Measure(site, extra.climb)
	m.name, m.staged, m.cube = name, true, size
	for _, e in ipairs(made) do SafeRemoveEntity(e) end
	return m
end

local function Ring(Cube, omit, lift2, roof)
	for gx = -2, 2 do
		for gy = -2, 2 do
			local edge = math.abs(gx) == 2 or math.abs(gy) == 2
			if edge and not (omit and gx == 0 and gy == -2) then
				Cube(gx, gy, 0)
				Cube(gx, gy, 1, gy == -2 and lift2 or 0)
			end
			if roof then Cube(gx, gy, 2, lift2) end
		end
	end
end

local function Controls()
	local q = ControlGround()
	if not q then return { { name = "all", staged = false, why = "no flat open ground for the controls" } } end
	local out = {}
	local function At(i) return q + Vector(0, 0, 1) + Vector((i - 4) * 0, 0, 0) end
	local specs = {
		{ "room_gap", function(Cube) Ring(Cube, true, 0, true) end },
		{ "room_solid", function(Cube) Ring(Cube, false, 0, true) end },
		{ "room_slit", function(Cube) Ring(Cube, false, 16, true) end },
		{ "pit_ok", function(Cube)
			for gy = -1, 1 do Cube(-1, gy, 0) end
			for _, gy in ipairs({ -1, 1 }) do Cube(0, gy, 0) Cube(1, gy, 0) end
			return { gun = Cube(0, 0, 0, 0, SMALL) }
		end },
		{ "pit_inside_wall", function(Cube)
			for gy = -1, 1 do Cube(-1, gy, 0) end
			for _, gy in ipairs({ -1, 1 }) do Cube(0, gy, 0) Cube(1, gy, 0) end
			return { gun = Cube(-1, 0, 0, 0, SMALL) }
		end },
		{ "pit_blocked", function(Cube)
			for gy = -1, 1 do Cube(-1, gy, 0) end
			for _, gy in ipairs({ -1, 1 }) do Cube(0, gy, 0) Cube(1, gy, 0) end
			Cube(2, 0, 0) Cube(2, -1, 0) Cube(2, 1, 0)
			return { gun = Cube(0, 0, 0, 0, SMALL) }
		end },
		{ "ladder_control", function(Cube, size, origin, made)
			for gx = 0, 1 do for layer = 0, 2 do Cube(gx, 0, layer) end end
			local l = ents.Create("func_useableladder")
			if IsValid(l) then
				local x = origin.x - size / 2 - 6
				l:SetKeyValue("point0", string.format("%f %f %f", x, origin.y, origin.z + 2))
				l:SetKeyValue("point1", string.format("%f %f %f", x, origin.y, origin.z + 3 * size))
				l:SetPos(Vector(x, origin.y, origin.z + 3 * size / 2))
				l.JudgeFoot, l.JudgeTop = Vector(x, origin.y, origin.z + 2), Vector(x, origin.y, origin.z + 3 * size)
				l:Spawn()
				l:Activate()
				made[#made + 1] = l
			end
			return { climb = true }
		end },
	}
	for i, spec in ipairs(specs) do
		Beat("controls " .. spec[1])
		local origin = Vector(q.x + 0, q.y, q.z + 1)
		local ok, res = pcall(Control, spec[1], origin, spec[2])
		if ok then out[#out + 1] = res else Err("control " .. spec[1] .. ": " .. tostring(res)) out[#out + 1] = { name = spec[1], staged = false, why = tostring(res) } end
		Pace(i, 1)
	end
	return out
end

-- The run ------------------------------------------------------------------------------------------------------------
local Result = { checkpoints = {}, controls = {}, census = {} }
local function Census(t)
	local c = {}
	for _, w in ipairs(TW.Works and TW.Works.List or {}) do c[w.Kind] = (c[w.Kind] or 0) + 1 end
	local why = { nest = {}, post = {} }
	pcall(function()
		for i, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do why.nest[i] = tostring(post.NestWhy) end
		for i, b in ipairs(TW.ActiveBases()) do why.post[i] = tostring(b.TWState and b.TWState.PostWhy) end
	end)
	Result.census[#Result.census + 1] = { t = R1(t), kinds = c, recs = RecN, why = why }
end


-- Every 30 s: why each side and post built nothing (PostWhy, NestWhy), the cover a post has of its cap, the ladders near it, and its fort plan.
local function WhyLog(t)
	local row = { t = R1(t), sides = {}, posts = {} }
	for i, b in ipairs(TW.ActiveBases()) do local inf, q = TW.Infantry, TW.Quota
		row.sides[i] = { faction = b:GetFactionName(), post_why = tostring(b.TWState and b.TWState.PostWhy), points = b:GetPoints(),
			held = q and q.Held and q.Held(b) or -1, free = q and q.Free and q.Free(b) or -1, short = inf and inf.Short and inf.Short(b) or false } end
	local fort, expand = TW.Fort, TW.Expand
	-- Each squad: role, guerrilla role, order, general's task, escort, distance to its side's nearest post, and whether a dig job stands there.
	for i, b in ipairs(TW.ActiveBases()) do
		local list = {}
		for _, s in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
			if s.Base == b then
				local near, nd = nil, math.huge
				for _, post in ipairs(expand and expand.Posts or {}) do
					if post.Owner == b and s.Pos then local d = s.Pos:Distance(post.Pos) if d < nd then near, nd = post, d end end
				end
				local job = near and fort and fort.Digs and fort.Digs[near]
				list[#list + 1] = { role = tostring(s.Role), g = tostring(s.Guerrilla), order = tostring(s.Order and s.Order.Type), task = tostring(s.Directive and s.Directive.Task),
					escort = s.Escort ~= nil, work = s.Work and true or false, men = #(s.Members or {}), post_d = near and R1(nd) or -1,
					dig = job and (job.Until >= CurTime() and (job.Manned and "manned" or "open") or "lapsed") or "none" }
			end
		end
		row.sides[i].squads = list
		row.sides[i].for_cover = TW.Quota and TW.Quota.ForCover and TW.Quota.ForCover(b) or -1
	end
	local ladders = {}
	for _, e in ipairs(ents.FindByClass("func_useableladder")) do if e.TW_Rail then ladders[#ladders + 1] = e:GetPos() end end
	for i, post in ipairs(expand and expand.Posts or {}) do
		local plan = fort and fort.Plans[post]
		local list = fort and fort.Pieces[post]
		local near = 0
		for _, p in ipairs(ladders) do if p:Distance(post.Pos) < (expand.POST_R or 600) + 300 then near = near + 1 end end
		local pieces = {}
		for k, pc in ipairs(plan and plan.Pieces or {}) do pieces[k] = { R1(pc.X), R1(pc.Y), R1(pc.Z), R1(pc.Yaw) } end
		local owner = post.Owner
		row.posts[i] = { pos = IsValid(owner) and P3(post.Pos) or nil, owner = IsValid(owner) and owner:GetFactionName() or nil, nest_why = tostring(post.NestWhy),
			had = list and #list or 0, cap = fort and expand and fort.Cap(post, expand.PER_POST) or -1, ladders = near, plan_n = #pieces, plan = pieces }
		-- The dig job (where, seconds left, manned) and, per plan slot, whether something stands in it and the nearest own man.
		local job = fort and fort.Digs and fort.Digs[post]
		if job then row.posts[i].job = { pos = P3(job.Pos), left = R1(job.Until - CurTime()), manned = job.Manned and true or false } end
		if plan and plan.Model and fort.Occupied and fort.ModelSpan then
			local length, _, depth = fort.ModelSpan(plan.Model)
			local slots = {}
			for k, pc in ipairs(plan.Pieces) do
				local man = math.huge
				for _, s in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
					if s.Base == owner then for _, m in ipairs(s.Members or {}) do if IsValid(m) then man = math.min(man, m:GetPos():Distance(Vector(pc.X, pc.Y, pc.Z))) end end end
				end
				slots[k] = { occupied = fort.Occupied(pc.X, pc.Y, TW.Units.GroundAt(pc.X, pc.Y, pc.Z + 30) or pc.Z, pc.Yaw, length, depth), man = man < math.huge and R1(man) or -1 }
			end
			row.posts[i].slots = slots
		end
	end
	Result.why_log = Result.why_log or {}
	Result.why_log[#Result.why_log + 1] = row
end

-- Men get in: a soldier of the owner, put outside the work, is routed by the mod's own movement to a point inside it.
local function GetIn(m)
	local out = { key = m.key, route = false, arrived = false }
	local pin = m.inside and m.inside[1]
	if not pin then out.why = "no inside point" return out end
	local goal = Vector(pin[1], pin[2], pin[3])
	local cx, cy = (m.lo[1] + m.hi[1]) / 2, (m.lo[2] + m.hi[2]) / 2
	local r = math.max(m.hi[1] - m.lo[1], m.hi[2] - m.lo[2]) / 2 + 160
	local start
	for a = 0, 315, 45 do
		local d = Angle(0, a, 0):Forward()
		local x, y = cx + d.x * r, cy + d.y * r
		local z = Floor(x, y, m.lo[3] + 40, 60, 160)
		if z and Fits(Vector(x, y, z + 1)) then start = Vector(x, y, z + 1) break end
	end
	if not start then out.why = "no outside spot" return out end
	local Ways = TW.Ways
	local okr, a, b = pcall(function() return Ways.Nearest(start, 2, true), Ways.Nearest(goal, 2, true) end)
	if okr and a and b then
		local okf, path = pcall(Ways.Find, a, b)
		out.route = okf and path ~= nil
	end
	local base = Bases[m.side] and Bases[m.side].ent
	if not IsValid(base) then out.why = "no owner base" return out end
	local oks, squad = pcall(TW.Infantry.SpawnSquad, base, start, "rifle", 1)
	local man = oks and squad and squad.Members and squad.Members[1]
	if not IsValid(man) then out.why = "no soldier" return out end
	man:SetPos(start)
	local t0, best, first = CurTime(), math.huge, true
	while CurTime() - t0 < 45 and IsValid(man) do
		pcall(Ways.Follow, man, CurTime(), goal, first)
		first = false
		local p = man:GetPos()
		best = math.min(best, math.sqrt((p.x - goal.x) ^ 2 + (p.y - goal.y) ^ 2) + math.abs(p.z - goal.z) * 0.5)
		if best < 40 then out.arrived = true break end
		coroutine.yield()
	end
	out.min = R1(best == math.huge and -1 or best)
	for _, e in ipairs(squad.Members or {}) do SafeRemoveEntity(e) end
	return out
end

local function Checkpoint(label, climb)
	Scan(CurTime() - Start)
	local sites = Cluster()
	local rank = {}
	for _, s in ipairs(sites) do
		if #s.recs >= 2 or s.special then rank[#rank + 1] = s end
	end
	table.sort(rank, function(a, b)
		if a.special ~= b.special then return a.special end
		return #a.recs > #b.recs
	end)
	local out = { label = label, t = R1(CurTime() - Start), n_sites = #sites, n_pieces = RecN, measured = {} }
	local began = SysTime()
	for i = 1, math.min(10, #rank) do
		if SysTime() - began > 300 then break end
		Beat("measuring site " .. i .. " of " .. math.min(10, #rank))
		local ok, m = pcall(Measure, rank[i], climb)
		if ok then out.measured[#out.measured + 1] = m else Err("Measure: " .. tostring(m)) end
	end
	if climb then
		out.getin = {}
		for _, m in ipairs(out.measured) do
			if m.n_interior > 0 and #out.getin < 2 then
				local ok, r = pcall(GetIn, m)
				out.getin[#out.getin + 1] = ok and r or { key = m.key, why = tostring(r) }
			end
		end
	end
	Result.checkpoints[#Result.checkpoints + 1] = out
end

local function Write(why)
	Result.why, Result.map, Result.seed, Result.duration = why, game.GetMap(), SEED, DURATION
	Result.bases, Result.hostile = {}, Hostile
	for i, b in ipairs(Bases) do Result.bases[i] = { R1(b.x), R1(b.y), R1(b.z), b.faction } end
	Result.rows, Result.shots, Result.errors = Rows, Shots, Errors
	Result.n_rows, Result.n_pieces = #Rows, RecN
	file.Write(DIR .. "/bb_war.json", util.TableToJSON(Result))
end

local function Run()
	Beat("war running")
	local mid, done = false, false
	while CurTime() - Start < DURATION do
		if not mid and CurTime() - Start >= DURATION * 0.55 then mid = true Checkpoint("mid", false) end
		coroutine.yield()
	end
	Census(CurTime() - Start)
	Checkpoint("end", true)
	Result.controls = Controls()
	Write("full duration")
	file.Write(DIR .. "/done.txt", "done")
end

-- Door reproduction: does the game alone wedge when a map door closes on a soldier? No use is pressed: the door is fired shut, as a trigger would.
local function Repro()
	local function Log(t) file.Append(DIR .. "/repro.txt", string.format("%.1f %s\n", CurTime() - Start, t)) Beat("repro " .. t) end
	local doors = ents.FindByClass("func_door")
	Log("func_door count " .. #doors)
	local base = Bases[1] and Bases[1].ent
	for i = 1, math.min(3, #doors) do
		local d = doors[i]
		if IsValid(d) and IsValid(base) then
			local lo, hi = d:WorldSpaceAABB()
			local c = (lo + hi) / 2
			local z = Floor(c.x, c.y, lo.z + 30, 40, 80) or lo.z
			Log(string.format("door %d index %d class %s model %s at %.0f %.0f %.0f size %.0f %.0f %.0f", i, d:EntIndex(), d:GetClass(), tostring(d:GetModel()), c.x, c.y, c.z, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z))
			d:Fire("Open")
			Wait(4)
			local ok, squad = pcall(TW.Infantry.SpawnSquad, base, Vector(c.x, c.y, z + 2), "rifle", 1)
			local man = ok and squad and squad.Members and squad.Members[1]
			if IsValid(man) then
				man:SetPos(Vector(c.x, c.y, z + 2))
				Log("soldier in the open doorway; closing the door")
				d:Fire("Close")
				for k = 1, 12 do Wait(1) Log("closing " .. k .. " man " .. tostring(IsValid(man) and man:Health() or "gone")) end
				for _, e in ipairs(squad.Members) do SafeRemoveEntity(e) end
				d:Fire("Open")
			else
				Log("no soldier")
			end
		end
	end
	Log("repro finished")
end

local function Go()
	math.randomseed(SEED)
	RunConsoleCommand("tw_min_players", "0")
	local state = SEED % 2147483646 + 1
	G.Load(TW.Nav.Pos, TW.Nav.Count, function(n) state = state * 48271 % 2147483647 return state % n + 1 end)
	util.PrecacheModel("models/player/kleiner.mdl")
	local bot = player.CreateNextBot("Judge")
	if not IsValid(bot) then Write("no bot") file.Write(DIR .. "/done.txt", "no bot") return end
	local spawns = ents.FindByClass("info_player_*")
	if #spawns > 0 then bot:SetPos(spawns[math.random(#spawns)]:GetPos() + Vector(0, 0, 8)) end
	timer.Simple(1, function()
		math.randomseed(SEED)
		for _, e in ipairs(ents.GetAll()) do Init[e] = true end
		MapSet = MapLadders()
		local ok, made = pcall(TW.War.Start, bot, { sides = SIDES })
		if not ok or not made then Err("War.Start: " .. tostring(made)) Write("war did not start") file.Write(DIR .. "/done.txt", "no war") return end
		for _, b in ipairs(TW.ActiveBases()) do
			local p = b:GetPos()
			Bases[#Bases + 1] = { x = p.x, y = p.y, z = p.z, faction = b:GetFactionName(), ent = b }
		end
		for i, a in ipairs(Bases) do
			Hostile[i] = {}
			for j, b in ipairs(Bases) do
				local okh, h = pcall(function() return TW.BasesHostile(a.ent, b.ent) end)
				Hostile[i][j] = (okh and h == true) or (not okh and i ~= j)
			end
		end
		if IsValid(bot) then bot:Kick("war started") end
		Start = CurTime()
		timer.Create("TWJudgeBuildBScan", 2, 0, function()
			Beat("war " .. math.floor(CurTime() - Start))
			local alive, why = pcall(Scan, CurTime() - Start)
			if not alive then Err("Scan: " .. tostring(why)) end
			if math.floor(CurTime() - Start) % 60 < 2 then pcall(Census, CurTime() - Start) end
			if math.floor(CurTime() - Start) % 30 < 2 then pcall(WhyLog, CurTime() - Start) end
		end)
		timer.Create("TWJudgeBuildBMen", 1, 0, function()
			local alive, why = pcall(Men, CurTime() - Start)
			if not alive then Err("Men: " .. tostring(why)) end
		end)
		local co = coroutine.create(Job.repro and function() Wait(45) Repro() Write("repro") file.Write(DIR .. "/done.txt", "repro") end or Run)
		hook.Add("Think", "TWJudgeBuildB", function()
			local okc, why = coroutine.resume(co)
			if not okc then
				hook.Remove("Think", "TWJudgeBuildB")
				Err("Run: " .. tostring(why))
				Write("error")
				file.Write(DIR .. "/done.txt", "error")
			elseif coroutine.status(co) == "dead" then
				hook.Remove("Think", "TWJudgeBuildB")
				timer.Remove("TWJudgeBuildBScan")
				timer.Remove("TWJudgeBuildBMen")
			end
		end)
	end)
end

hook.Add("InitPostEntity", "TWJudgeBuildB", function()
	local tries = 0
	Beat("waiting for the mod and its navigation")
	timer.Create("TWJudgeBuildBWait", 2, 0, function()
		tries = tries + 1
		Beat("waiting for navigation " .. tries)
		if TW and TW.War and TW.Nav then
			if TW.Nav.Ready then timer.Remove("TWJudgeBuildBWait") return Go() end
			if not TW.JobRunning("nav_build") then TW.Nav.Build() end
		end
		if tries > 150 then
			timer.Remove("TWJudgeBuildBWait")
			Write("navigation never ready")
			file.Write(DIR .. "/done.txt", "no nav")
		end
	end)
end)
