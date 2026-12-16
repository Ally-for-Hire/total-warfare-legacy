-- Geometry search and recording for the judge's staged scenes (situations.lua includes this in its server clone). Every
-- answer here comes from the engine: traces, hulls, sequences, bullets. Builders do not edit dev/judge.
local G = {}
local DIR = "tw_judge"
local M = 52.49 -- units per metre
local CELL, EYE, CHEST = 96, Vector(0, 0, 60), Vector(0, 0, 36)
local Shots, T0, Errors, Nodes, NodeI = {}, nil, {}, {}, 0

local function Err(msg) Errors[tostring(msg)] = (Errors[tostring(msg)] or 0) + 1 end
hook.Add("OnLuaError", "TWJudge", function(err) Err(err) end)

-- Sight and ground ---------------------------------------------------------------------------------------------------
local function Solid(e) return not (e:IsPlayer() or e:IsNPC() or e:IsNextBot() or e:GetClass() == "tw_base") end
local function Trace(a, b) return util.TraceLine({ start = a, endpos = b, mask = MASK_SHOT, filter = Solid }) end
local function Clear(a, b) local tr = Trace(a, b) return not tr.Hit end
local function Flat(a, b) local x, y = a.x - b.x, a.y - b.y return math.sqrt(x * x + y * y) end

-- The ground under (x, y) near height z where a man can stand, or nil.
local function Ground(x, y, z)
	local tr = util.TraceLine({ start = Vector(x, y, z + 56), endpos = Vector(x, y, z - 200), mask = MASK_SOLID, filter = Solid })
	if not tr.Hit or tr.StartSolid or tr.HitSky or tr.HitNormal.z < 0.7 then return end
	local p = tr.HitPos
	if bit.band(util.PointContents(p + Vector(0, 0, 8)), CONTENTS_WATER) ~= 0 then return end
	local hull = util.TraceHull({ start = p + Vector(0, 0, 20), endpos = p + Vector(0, 0, 20), mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 52), mask = MASK_SOLID, filter = Solid })
	if hull.Hit or hull.StartSolid then return end
	return p
end
local function Walk(a, b)
	if math.abs(a.z - b.z) > 40 then return false end
	local tr = util.TraceHull({ start = a + Vector(0, 0, 22), endpos = b + Vector(0, 0, 22), mins = Vector(-14, -14, 0), maxs = Vector(14, 14, 50), mask = MASK_SOLID, filter = Solid })
	return not tr.Hit and not tr.StartSolid
end
-- Walkable cells reached from Start within Radius of Centre; Pass(p) limits which cells it walks through.
local function Flood(start, centre, radius, pass)
	local out, seen, i = { start }, { ["0 0"] = true }, 1
	local at = { { 0, 0 } }
	while i <= #out and #out < 1500 do
		local p, c = out[i], at[i]
		for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
			local x, y = c[1] + d[1], c[2] + d[2]
			local key = x .. " " .. y
			if not seen[key] then
				local q = Ground(start.x + x * CELL, start.y + y * CELL, p.z)
				if q and Flat(q, centre) <= radius and Walk(p, q) and (not pass or pass(q)) then
					seen[key] = true
					out[#out + 1], at[#out + 1] = q, { x, y }
				end
			end
		end
		i = i + 1
		if i % 40 == 0 then coroutine.yield() end
	end
	return out
end

-- The next candidate node (walkable points the mod's own navigation lists, shuffled; every one is checked by trace).
local function Node()
	NodeI = NodeI + 1
	local n = Nodes[NodeI]
	return n and Ground(n.x, n.y, n.z) or n and Node()
end
local function Near(lo, hi, from, want, limit)
	local n = 0
	for i = 1, #Nodes do
		local p = Nodes[(i + NodeI) % #Nodes + 1]
		local d = Flat(p, from)
		if d >= lo and d <= hi then
			local q = Ground(p.x, p.y, p.z)
			if q and want(q) then return q end
			n = n + 1
			if n >= (limit or 150) then return end
			if n % 30 == 0 then coroutine.yield() end
		end
	end
end
local function Ring(p, r)
	local out = { p }
	for a = 0, 315, 45 do
		local q = Ground(p.x + math.cos(math.rad(a)) * r, p.y + math.sin(math.rad(a)) * r, p.z)
		if q then out[#out + 1] = q end
	end
	return out
end
local function Open(p)
	for a = 0, 315, 45 do
		if not Clear(p + CHEST, p + CHEST + Angle(0, a, 0):Forward() * 96) then return false end
	end
	return true
end
local function SeesAll(eyeAt, spots)
	for _, p in ipairs(spots) do if not Clear(eyeAt, p + CHEST) then return false end end
	return true
end
-- A gunner spot 40 to 60 m from Q that sees Q and the ground round it.
local function Gunner(q)
	local ring = Ring(q, 150)
	if #ring < 7 then return end
	return Near(40 * M + 40, 60 * M - 40, q, function(g) return SeesAll(g + EYE, ring) end, 60)
end
-- Deg between the gunner's bearing to A and to B.
local function Bearing(g, a, b)
	return math.abs(math.NormalizeAngle((a - g):Angle().y - (b - g):Angle().y))
end

-- Open ground Q, a gunner G and solid cover within 15 m (cells hidden from G with the blocker right beside them).
local function FindCover()
	local fallback
	for try = 1, 400 do
		local q = Node()
		if not q then break end
		if try % 5 == 0 then coroutine.yield() end
		local g = Open(q) and Gunner(q)
		if g then
			local eye, cover, kinds = g + EYE, {}, {}
			for _, p in ipairs(Flood(q, q, 15 * M)) do
				local tr = Trace(p + CHEST, eye)
				if tr.Hit and tr.HitPos:Distance(p + CHEST) < 150 then
					cover[#cover + 1] = p
					local what = IsValid(tr.Entity) and tr.Entity:GetClass() or "world" -- what the blocking trace hit: map geometry is "world"
					kinds[what] = (kinds[what] or 0) + 1
				end
			end
			if #cover >= 8 then
				local geo = { q = q, g = g, cover = cover, kinds = kinds }
				-- A covered way round: hidden cells leading from the cover to one that sees the gunner 45 deg or more off Q.
				local hidden = Flood(cover[1], q, 50 * M, function(p) return not Clear(eye, p + CHEST) end)
				for _, p in ipairs(hidden) do
					for a = 0, 270, 90 do
						local f = Ground(p.x + math.cos(math.rad(a)) * CELL, p.y + math.sin(math.rad(a)) * CELL, p.z)
						if f and Walk(p, f) and Bearing(g, q, f) >= 45 and Clear(f + EYE, g + CHEST) then geo.way = f break end
					end
					if geo.way then return geo end
				end
				fallback = fallback or geo
				if try > 120 then break end
			end
		end
	end
	return fallback
end

-- Recording -----------------------------------------------------------------------------------------------------------
local function V(p) return { math.floor(p.x), math.floor(p.y), math.floor(p.z) } end
local function ChestOf(e)
	local bone = e:LookupBone("ValveBiped.Bip01_Spine2")
	local at = bone and e:GetBonePosition(bone)
	local up = at and at.z - e:GetPos().z
	if up and up > 8 and up < 70 and Flat(at, e:GetPos()) < 40 then return at end
	return e:GetPos() + CHEST
end
-- A creature the mod fields inside a squad (vortigaunt, hunter): no gun by design, and Wounded.Catch never takes one.
local function Creature(e)
	local model = e:GetModel() or ""
	for _, name in ipairs({ "vortigaunt", "hunter", "antlion", "zombie", "headcrab" }) do
		if string.find(model, name, 1, true) then return true end
	end
	return false
end
local function Armed(e)
	local model = e.GetTWWepModel and e:GetTWWepModel() or ""
	if model == "" then model = e:GetNW2String("TWWep", "") end -- the networked name of the gun clients draw
	return model ~= "" or Creature(e) -- its body is its weapon
end
local function Row(e, eyeAt)
	if not IsValid(e) then return { alive = false } end
	local p, seq = e:GetPos(), e:GetSequence()
	local mins, maxs = e:GetCollisionBounds() -- its own footprint: a hunter rests on ground a man's box would miss
	local under = util.TraceHull({ start = p + Vector(0, 0, 8), endpos = p - Vector(0, 0, 96), mins = Vector(mins.x, mins.y, 0), maxs = Vector(maxs.x, maxs.y, 1), mask = MASK_NPCSOLID, filter = Solid }) -- what a NextBot stands on, clip brushes too
	return { id = e:EntIndex(), p = V(p), alive = e:Health() > 0, down = e:GetCollisionGroup() == COLLISION_GROUP_WEAPON,
		vis = eyeAt and Clear(eyeAt, ChestOf(e)) or false, seq = e:GetSequenceName(seq), ss = math.floor(e:GetSequenceGroundSpeed(seq)),
		gap = under.Hit and math.floor(p.z - under.HitPos.z) or 96, armed = Armed(e), yaw = math.floor(e:GetAngles().y), mind = e.TW_Mind and true or nil }
end
--- Records every bullet where the engine's own trace lands (the gamemode function runs after every hook), with where it
--- fell inside its cone (o, in units of the spread): situations_score.py fails a run whose bullets do not spread.
function G.HookShots()
	local base = GAMEMODE.EntityFireBullets
	GAMEMODE.EntityFireBullets = function(gm, ent, data)
		local ret = base(gm, ent, data)
		if ret == false or not T0 or not data.Src or not data.Dir then return ret end
		local by = IsValid(data.Attacker) and data.Attacker or ent
		local src, dir = Vector(data.Src.x, data.Src.y, data.Src.z), data.Dir:GetNormalized()
		local id, t, cone, old = by:EntIndex(), math.Round(CurTime() - T0, 2), data.Spread and data.Spread.x or 0, data.Callback
		data.Callback = function(attacker, tr, dmg)
			local went, face = (tr.HitPos - src):GetNormalized(), dir:Angle()
			Shots[#Shots + 1] = { t = t, by = id, s = V(src), e = V(tr.HitPos),
				o = cone > 0 and { math.Round(went:Dot(face:Right()) / cone, 3), math.Round(went:Dot(face:Up()) / cone, 3) } or nil }
			if old then return old(attacker, tr, dmg) end
		end
		return true
	end
end

-- Samples 10 times a second for Secs. Enemy is the soldier or bot watching (or nil: From is where the eye would be).
local function Record(secs, men, enemy, from, each)
	local samples, nextAt, last, had = {}, CurTime(), nil, IsValid(enemy)
	T0, Shots = CurTime(), {}
	local logs = {} -- each man's movement-order log (the tw_mind_trace facts), kept by reference so a man removed later still has his
	G.LogT0 = T0
	local staged = {} -- the soldiers of the scene; one the mod adds at a base later is removed (the set-up is one gunner)
	for _, e in ipairs(ents.FindByClass("tw_soldier")) do staged[e] = true end
	while CurTime() - T0 <= secs do
		if CurTime() >= nextAt then
			nextAt = nextAt + 0.1
			for _, e in ipairs(ents.FindByClass("tw_soldier")) do if not staged[e] then e:Remove() end end
			local bot = IsValid(enemy) and enemy:IsPlayer()
			local eyeAt = IsValid(enemy) and enemy:Health() > 0 and enemy:GetPos() + EYE or not enemy and from or nil
			local s = { t = math.Round(CurTime() - T0, 2), m = {} }
			for i, man in ipairs(men) do
				s.m[i] = Row(man, not bot and eyeAt or nil)
				if IsValid(man) and man.TW_MindLog then logs[i] = man.TW_MindLog end
				-- against the judge's shooter the question is the other way round: does this man see him?
				if bot and IsValid(man) then s.m[i].vis = man:Health() > 0 and Clear(man:GetPos() + EYE, enemy:GetPos() + CHEST) end
			end
			if IsValid(enemy) then
				local aim = enemy:LookupPoseParameter("aim_yaw")
				s.g = { p = V(enemy:GetPos()), alive = enemy:Health() > 0,
					yaw = math.floor(enemy:GetAngles().y + (not bot and aim >= 0 and enemy:GetPoseParameter("aim_yaw") or 0)) }
			end
			last = s.g or last
			if had and not s.g and last then s.g = { p = last.p, yaw = last.yaw, alive = false } end -- shot and removed
			if each then each(s) end
			samples[#samples + 1] = s
		end
		coroutine.yield()
	end
	T0 = nil
	G.Logs = logs
	return samples
end
local function Clean(v, depth)
	if isvector(v) then return V(v) end
	if istable(v) then
		if (depth or 0) > 3 then return "..." end
		local out = {}
		for k, x in pairs(v) do out[tostring(k)] = Clean(x, (depth or 0) + 1) end
		return out
	end
	if isnumber(v) or isstring(v) or isbool(v) then return v end
	return tostring(v)
end
local function Write(test, data)
	file.CreateDir(DIR)
	data.test, data.shots, data.errors, data.mind = test, data.shots or Shots, Errors, G.Mind
	if G.Logs and next(G.Logs) then data.minlog, data.t0 = Clean(G.Logs), G.LogT0 end
	G.Logs = nil
	file.Write(DIR .. "/" .. test .. ".json", util.TableToJSON(data))
end
local function Unstaged(test, why) Write(test, { staged = false, why = why, shots = {} }) end

--- Takes the mod's walkable points as candidates (every one is checked by trace), shuffled; Rewind starts them again.
function G.Load(points, count, rand)
	for i = 1, count do Nodes[i] = points[i] end
	for i = #Nodes, 2, -1 do
		local j = rand(i)
		Nodes[i], Nodes[j] = Nodes[j], Nodes[i]
	end
end
function G.Rewind() NodeI = 0 end
G.M, G.EYE, G.CHEST, G.Errors, G.Err = M, EYE, CHEST, Errors, Err
G.Solid, G.Trace, G.Clear, G.Flat, G.Ground, G.Flood = Solid, Trace, Clear, Flat, Ground, Flood
G.Node, G.Near, G.Ring, G.Open, G.Gunner, G.Bearing, G.FindCover = Node, Near, Ring, Open, Gunner, Bearing, FindCover
G.Creature, G.V, G.ChestOf, G.Row, G.Record, G.Write, G.Unstaged = Creature, V, ChestOf, Row, Record, Write, Unstaged
return G
