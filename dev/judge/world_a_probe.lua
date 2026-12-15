-- World A probe (WORLD-STOP, WORLD-OBJECT). world_a_run.py copies this into its own server clone as an autorun and the
-- helpers next to it. It draws scenes at run time from the map it finds, measures what the engine does (real bullets, ACF
-- rounds, blasts, physics), asks the module through world_a_adapter.lua, and writes data/tw_judge/world_a.json. All scoring is
-- in world_a_score.py. Builders do not edit dev/judge.
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
file.CreateDir(DIR)
local T = include("tw_judge/world_a_truth.lua")
local A = include("tw_judge/world_a_adapter.lua")
local V, Wait, Rand, RandF, Open = T.V, T.Wait, T.Rand, T.RandF, T.Open

local Out = { seed = Job.seed, map = game.GetMap(), acf = false, lines = {}, scenes = {}, objects = {}, world_objects = {}, pool = {}, notes = {} }
local Present, Why = A.Status()
Out.adapter = Present and "present" or Why
local function Beat(text) file.Write(DIR .. "/progress.txt", text) end
local function Note(text) Out.notes[#Out.notes + 1] = text end
local function Save(final)
	Out.errors, Out.final = T.Errors, final
	file.Write(DIR .. "/world_a.json", util.TableToJSON(Out))
end

local function Ask(fn, ...)
	if not Present then return nil end
	local ok, r, why = pcall(fn, ...)
	if not ok then T.Err("adapter: " .. tostring(r)) return nil end
	return r, why
end
local function Public(w)
	local p = {}
	for k, v in pairs(w) do if k ~= "tpl" then p[k] = v end end
	return p
end

-- Weapons drawn once per run, so scenes can be paired by weapon.
local Weapons = {}
local function DrawWeapons()
	for i = 1, Job.bullets or 2 do
		Weapons[#Weapons + 1] = { kind = "bullet", damage = math.Round(10 ^ (0.7 + RandF() * 1.5)), name = "bullet" .. i }
	end
	if Job.acf then
		local rounds, why = T.ACFRounds(Job.acf_rounds or 2)
		for i, r in ipairs(rounds) do r.name = "acf" .. i Weapons[#Weapons + 1] = r end
		Out.acf = #rounds > 0
		Note("ACF rounds: " .. #rounds .. (why and (" (last failure: " .. why .. ")") or ""))
	end
	Out.weapons = {}
	for i, w in ipairs(Weapons) do Out.weapons[i] = Public(w) end
end

--- The engine's answer for one weapon along a line: { first, burst } for bullets, { res, reached } for ACF rounds.
local BURST = 12
local function Truth(line, w)
	if w.kind == "bullet" then
		local first, frac = T.Burst(line.a, line.dir, line.len, w.damage, BURST)
		return { first = first, truth = frac }
	end
	local res, reached = T.ACFShot(w, line.a, line.dir, line.len)
	if res == nil then return nil end
	return { first = reached, truth = res }
end

-- Phase 1: lines on the map itself -----------------------------------------------------------------------------------------
local function Lines()
	local list = {}
	for i = 1, Job.lines or 60 do
		local line = T.DrawLine(i % 3 == 0)
		if line then list[#list + 1] = line end
		if i % 5 == 0 then Beat("drawing lines " .. i) end
	end
	-- the module is asked about every line before a single shot, so shots that break map props cannot change its answers
	for _, line in ipairs(list) do
		line.ask = {}
		for wi, w in ipairs(Weapons) do line.ask[wi] = Ask(A.Through, line.a, line.b, Public(w)) end
		line.module_obj = line.kind == "stop" and line.front and line.front.world and Ask(A.Object, game.GetWorld(), line.enter) or nil
	end
	for li, line in ipairs(list) do
		local rec = { kind = line.kind, a = V(line.a), b = V(line.b), len = line.len, thick = line.thick, front = line.front, solid = line.kind == "stop", res = {} }
		-- state check: a map entity (a crate, a window) already hurt by an earlier line is flagged, not scored
		local ent = line.kind == "stop" and line.front and not line.front.world and line.front.health
		for wi, w in ipairs(Weapons) do
			local t = Truth(line, w)
			if t then rec.res[#rec.res + 1] = { w = wi, module = line.ask[wi], first = t.first, truth = t.truth } end
		end
		rec.health_after = ent and (util.TraceLine({ start = line.a, endpos = line.b, mask = MASK_SHOT }).Hit and "intact" or "gone") or nil
		rec.module_obj = line.module_obj
		Out.lines[li] = rec
		Beat("shooting line " .. li)
	end
end

-- Phase 2: props set down on the line, then taken away -----------------------------------------------------------------------
local Pool = {}
local EXCLUDE = { "gib", "chunk", "debris", "ragdoll", "zombie", "citizen", "combine", "headcrab", "antlion", "hunter", "strider", "gunship", "helicopter", "dropship", "vehicle" }
local HINTS = { "explosive", "gascan", "propane", "oildrum", "barrel", "canister", "fuel", "jerrycan", "gas_", "tank", "bomb", "mine", "tnt", "dynamite", "grenade", "missile", "rocket", "firework", "drum", "cylinder" }
local function BuildPool()
	local _, dirs = file.Find("models/*", "GAME")
	local all, hinted = {}, {}
	for _, d in ipairs(dirs) do
		if d:find("^props") or d == "hunter" or d == "mechanics" then
			for _, f in ipairs(file.Find("models/" .. d .. "/*.mdl", "GAME")) do
				local name = ("models/" .. d .. "/" .. f):lower()
				local bad = f:find("^%.") ~= nil
				for _, x in ipairs(EXCLUDE) do if name:find(x, 1, true) then bad = true end end
				if not bad then
					all[#all + 1] = name
					for _, h in ipairs(HINTS) do if name:find(h, 1, true) then hinted[#hinted + 1] = name break end end
				end
			end
		end
	end
	local named = {}
	for _, name in ipairs(hinted) do if name:find("explosive", 1, true) then named[#named + 1] = name end end
	Out.pool = { total = #all, hinted = #hinted, named = #named }
	return all, hinted, named
end

local function Spawn(model, pos, ang)
	local e = ents.Create("prop_physics")
	if not IsValid(e) then return end
	e:SetModel(model)
	e:SetPos(pos)
	e:SetAngles(ang or angle_zero)
	e:Spawn()
	e:Activate()
	local ph = e:GetPhysicsObject()
	if not IsValid(ph) then e:Remove() return end
	return e, ph
end
local function Clean(list) for _, e in ipairs(list) do if IsValid(e) then e:Remove() end end end

--- One prop on a horizontal line through its centre. Returns the geometry, or nil when the model could not be used.
local function PropScene(model)
	local g = T.Ground(120)
	if not g then return end
	local yaw = RandF() * 360
	local fwd = Angle(0, yaw, 0):Forward()
	local e, ph = Spawn(model, g + fwd * 260 + Vector(0, 0, 20), Angle(0, RandF() * 360, 0))
	if not e then return end
	ph:EnableMotion(false)
	local size = e:OBBMaxs() - e:OBBMins()
	if size:Length() > 400 or size:Length() < 6 then e:Remove() return end
	local c = e:WorldSpaceCenter()
	local a = Vector(g.x, g.y, c.z)
	local dir = (c - a):GetNormalized()
	local diag = size:Length()
	local b = c + dir * (diag * 0.5 + 150)
	local tr = util.TraceLine({ start = a, endpos = b, mask = MASK_SHOT })
	if not tr.Hit or tr.Entity ~= e then e:Remove() return end
	local back = util.TraceLine({ start = b, endpos = tr.HitPos - dir * 2, mask = MASK_SHOT })
	if back.StartSolid or not Open(b) then e:Remove() return end
	local info = T.Info(tr)
	return { model = model, pos = e:GetPos(), ang = e:GetAngles(), a = a, b = b, dir = dir, len = (b - a):Length(), thick = (back.HitPos - tr.HitPos):Length(), front = info }, e
end

local function Scenes()
	local all, hinted, named = BuildPool()
	Pool = { all = all, hinted = hinted, named = named }
	for s = 1, Job.scenes or 24 do
		local sc, e, model
		for _ = 1, 8 do
			model = (s % 2 == 0 and #hinted > 0) and T.Pick(hinted) or T.Pick(all)
			sc, e = PropScene(model)
			if sc then break end
		end
		if sc then
			local rec = { model = model, thick = sc.thick, front = sc.front, a = V(sc.a), b = V(sc.b), len = sc.len, res = {} }
			for wi, w in ipairs(Weapons) do
				if wi > 1 then -- a fresh prop for each weapon: an earlier burst may have broken it
					if IsValid(e) then e:Remove() end
					local n, ph = Spawn(sc.model, sc.pos, sc.ang)
					if n then ph:EnableMotion(false) e = n end
				end
				local line = { a = sc.a, b = sc.b, dir = sc.dir, len = sc.len }
				local with = IsValid(e) and Ask(A.Through, line.a, line.b, Public(w)) or nil
				local tw = IsValid(e) and Truth(line, w) or nil
				local broke = not IsValid(e)
				if IsValid(e) then e:Remove() end
				Wait(0.1)
				local without = Ask(A.Through, line.a, line.b, Public(w))
				local t0 = Truth(line, w)
				if tw and t0 then
					rec.res[#rec.res + 1] = { w = wi, with = with, without = without, truth_with = tw.truth, first_with = tw.first, truth_without = t0.truth, broke = broke }
				end
			end
			if IsValid(e) then e:Remove() end
			Out.scenes[#Out.scenes + 1] = rec
		end
		Beat("scene " .. s)
	end
end

-- Phase 3: objects -----------------------------------------------------------------------------------------------------------
local PUSH = 300 * 39.37 -- the standard shove: 300 kg m/s (a soldier at about 4 m/s), in kg inch/s
local WITNESS = "models/hunter/blocks/cube025x025x025.mdl"
local witnessModel = util.IsValidModel(WITNESS) and WITNESS or "models/props_junk/wood_crate001a.mdl"

hook.Add("EntityTakeDamage", "TWJudgeWA", function(ent, dmg)
	if ent.TWJW then
		ent.TWJW.dmg = (ent.TWJW.dmg or 0) + dmg:GetDamage()
		if dmg:IsDamageType(DMG_BLAST) then ent.TWJW.blast = (ent.TWJW.blast or 0) + dmg:GetDamage() end
	end
end)

--- Witnesses at geometrically growing distances, each in its own direction (so none shadows another), on the ground, with a clear line.
local function Witnesses(centre)
	local list = {}
	local r, k = 40, 0
	while r < 1200 do
		local ang = k * 137.5
		local dir = Angle(0, ang, 0):Forward()
		local tr = util.TraceLine({ start = centre + dir * r + Vector(0, 0, 300), endpos = centre + dir * r - Vector(0, 0, 400), mask = MASK_SOLID_BRUSHONLY })
		if tr.Hit and not tr.StartSolid and tr.HitNormal.z > 0.7 then
			local p = tr.HitPos + Vector(0, 0, 14)
			local los = not util.TraceLine({ start = centre, endpos = p, mask = MASK_SOLID_BRUSHONLY }).Hit
			local w = ents.Create("prop_physics")
			w:SetModel(witnessModel)
			w:SetPos(p)
			w:Spawn()
			local ph = w:GetPhysicsObject()
			if IsValid(ph) then ph:EnableMotion(false) end
			w.TWJW = { r = (p - centre):Length(), los = los }
			list[#list + 1] = w
		end
		r, k = r * 1.2, k + 1
	end
	return list
end

--- Shoots the entity until it is gone (or 60 rounds), and returns what the engine did to the witnesses.
local function Blast(ent)
	local c = ent:WorldSpaceCenter()
	local ws = Witnesses(c)
	T.Wait(0.2)
	local shooter, fired = nil, 0
	for i = 0, 11 do
		local dir = Angle(0, i * 30, 0):Forward()
		local src = c + dir * 140 + Vector(0, 0, 10)
		if not util.TraceLine({ start = src, endpos = c, mask = MASK_SHOT }).Hit or util.TraceLine({ start = src, endpos = c, mask = MASK_SHOT }).Entity == ent then shooter = { src = src, dir = (c - src):GetNormalized() } break end
	end
	if shooter then
		while IsValid(ent) and fired < 60 do
			for _ = 1, 3 do
				if IsValid(ent) then T.Burst(shooter.src, shooter.dir, 200, 100, 1) fired = fired + 1 end
			end
		end
	end
	local destroyed = not IsValid(ent)
	T.Wait(destroyed and 1.2 or 0.3)
	local rec = { destroyed = destroyed, fired = fired, w = {} }
	for _, w in ipairs(ws) do
		if IsValid(w) then rec.w[#rec.w + 1] = { r = math.Round(w.TWJW.r), los = w.TWJW.los, dmg = w.TWJW.dmg or 0, blast = w.TWJW.blast or 0 } end
	end
	Clean(ws)
	return rec
end

local function Measure(ent, model, hint)
	if not IsValid(ent) then return end
	local ph = ent:GetPhysicsObject()
	local rec = { model = model, hint = hint, class = ent:GetClass(), mapped = model == nil, health = ent:Health(), size = (ent:OBBMaxs() - ent:OBBMins()):Length() }
	if not IsValid(ph) then return end
	rec.mass, rec.motion, rec.moveable = ph:GetMass(), ph:IsMotionEnabled(), ph:IsMoveable()
	rec.module = Ask(A.Object, ent, ent:GetPos())
	local p0 = ent:GetPos()
	ph:Wake()
	ph:ApplyForceCenter(Vector(PUSH, 0, 0))
	T.Wait(0.25)
	local after = IsValid(ent) and ent:GetPhysicsObject()
	rec.speed = IsValid(after) and after:GetVelocity():Length() or 0 -- units/s after the standard shove
	rec.moved = IsValid(ent) and (ent:GetPos() - p0):Length() or 0
	return rec
end

local function Objects()
	local all, hinted, named = Pool.all or {}, Pool.hinted or {}, Pool.named or {}
	if #all == 0 then all, hinted, named = BuildPool() end
	local picks = {}
	for _ = 1, math.min(4, math.floor((Job.hinted or 14) / 3)) do if #named > 0 then picks[#picks + 1] = { T.Pick(named), true } end end
	for _ = 1, Job.hinted or 14 do if #hinted > 0 then picks[#picks + 1] = { T.Pick(hinted), true } end end
	for _ = 1, Job.random or 18 do if #all > 0 then picks[#picks + 1] = { T.Pick(all), false } end end
	local seen = {}
	for i, pk in ipairs(picks) do
		local model, hint = pk[1], pk[2]
		if not seen[model] then
			seen[model] = true
			local g = T.Ground(200)
			if g then
				local e = Spawn(model, g + Vector(0, 0, 8))
				if e then
					T.Wait(0.5)
					local rec = Measure(e, model, hint)
					if rec and IsValid(e) then
						-- burning is measured on the same prop first, then it is replaced by a fresh one for the blast
						e:Ignite(10)
						T.Wait(0.3)
						rec.fire_early = IsValid(e) and e:IsOnFire() or false
						T.Wait(3)
						rec.fire_late = IsValid(e) and e:IsOnFire() or false
						rec.fire_destroyed = not IsValid(e)
						if IsValid(e) then e:Extinguish() e:Remove() end
						local fresh = Spawn(model, g + Vector(0, 0, 8))
						if fresh then
							T.Wait(0.4)
							rec.blast = Blast(fresh)
							if IsValid(fresh) then fresh:Remove() end
						end
						Out.objects[#Out.objects + 1] = rec
					elseif IsValid(e) then e:Remove() end
				end
			end
		end
		Beat("object " .. i .. " of " .. #picks)
	end
	-- props the map placed itself, measured where they stand
	local mapped = {}
	for _, class in ipairs({ "prop_physics", "prop_physics_multiplayer", "func_physbox" }) do
		for _, e in ipairs(ents.FindByClass(class)) do if not e.TWJW and e:GetModel() then mapped[#mapped + 1] = e end end
	end
	for i = 1, math.min(Job.mapped or 10, #mapped) do
		local e = table.remove(mapped, Rand(#mapped))
		local rec = IsValid(e) and Measure(e, nil, false)
		if rec then
			rec.model_name = IsValid(e) and e:GetModel()
			if IsValid(e) then rec.blast = Blast(e) end
			Out.objects[#Out.objects + 1] = rec
		end
		Beat("map object " .. i)
	end
end

-- Run ------------------------------------------------------------------------------------------------------------------------
local function Run()
	T.Seed(Job.seed or 1)
	Wait(3)
	DrawWeapons()
	Beat("lines")
	if (Job.phases or "lso"):find("l") then Lines() end
	Save(false)
	if (Job.phases or "lso"):find("s") then Scenes() end
	Save(false)
	if (Job.phases or "lso"):find("o") then Objects() end
	T.RemoveAttacker()
end
local function Done(why)
	hook.Remove("Think", "TWJudgeWA")
	Save(true)
	file.Write(DIR .. "/done.txt", why)
end
hook.Add("InitPostEntity", "TWJudgeWA", function()
	timer.Simple(4, function()
		local co = coroutine.create(function() local ok, err = xpcall(Run, debug.traceback) if not ok then T.Err(err) end end)
		local beatAt = 0
		hook.Add("Think", "TWJudgeWA", function()
			if SysTime() >= beatAt then beatAt = SysTime() + 3 Beat("t " .. math.floor(CurTime())) end
			local ok, err = coroutine.resume(co)
			if not ok then T.Err(err) Done("error") return end
			if coroutine.status(co) == "dead" then Done("done") end
		end)
	end)
end)
