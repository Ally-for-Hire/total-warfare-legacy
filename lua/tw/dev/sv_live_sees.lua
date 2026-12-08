-- Dev tool, level 5 of dev/FOUNDATIONS.md (the player sees): asks the host's machine what it drew (cl_live_sees.lua) and
-- puts it beside what the rules decided at the same moments. Never moves the player. Results: data/tw_live/sees.json
-- (one section per step), the client's data/tw_live/sees_cl_<tag>.json and data/tw_shots/sees_<tag>.jpg.
--   tw_live_sees look <tag>  3 s: soldiers on his screen against those the server kept frozen; orders of what he sees
--   tw_live_sees shoot       a 25-damage bullet hit from the world on the nearest soldier in his view, then a lethal one
--   tw_live_sees scar        films the nearest scar, wipes the decals on his machine, runs the cleanup's restore, films again
AddCSLuaFile("tw/dev/cl_live_sees.lua")
local WINDOW, STEP = 3, 0.25
local R = TW.Rules
TW.LiveSees = TW.LiveSees or {} -- kept across a reload, so sees.json keeps every reading of the session
local Out = TW.LiveSees

local function Host()
	local ply = player.GetHumans()[1]
	return IsValid(ply) and ply or nil
end
local function Save()
	file.CreateDir("tw_live")
	file.Write("tw_live/sees.json", util.TableToJSON(Out, true))
end

-- What each soldier's squad was told and why (Minds, Map, Forces act through these orders: level 4, A.Search).
local function Orders()
	local bySoldier, squads = {}, {}
	local d = R and R.Now
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		local o, base = squad.Order, squad.Base
		local side = IsValid(base) and base.GetFactionName and base:GetFactionName() or "?"
		local row = { Side = side, Purpose = d and d.Purposes[side], Order = o and o.Type, Rule = o and o.Rule, Men = #squad.Members }
		if o and o.Pos then
			local sum, n = 0, 0
			for _, m in ipairs(squad.Members) do if IsValid(m) then sum, n = sum + m:GetPos():Distance(o.Pos), n + 1 end end
			row.ToGoal = n > 0 and math.floor(sum / n) or nil
		end
		squads[#squads + 1] = row
		for _, m in ipairs(squad.Members) do if IsValid(m) then bySoldier[m:EntIndex()] = #squads end end
	end
	return bySoldier, squads
end

local function Look(host, tag)
	host:SendLua(string.format('include("tw/dev/cl_live_sees.lua") RunConsoleCommand("tw_live_cl_sees",%q)', tag))
	local samples = {}
	timer.Create("TW_LiveSees", STEP, WINDOW / STEP + 2, function()
		local far = {}
		for _, s in ipairs(ents.FindByClass("tw_soldier")) do if s.TW_Far then far[s:EntIndex()] = true end end
		samples[#samples + 1] = { T = CurTime(), Far = far }
	end)
	timer.Simple(WINDOW + 2, function()
		local cl = util.JSONToTable(file.Read("tw_live/sees_cl_" .. tag .. ".json", "DATA") or "") or {}
		local bySoldier, squads = Orders()
		-- Players: every (client sample, soldier on screen) pair, and those the nearest server sample had frozen.
		local pairsSeen, frozenSeen, onScreen, ofSquad = 0, {}, {}, {}
		for _, c in ipairs(cl.Samples or {}) do
			local best, gap = nil, math.huge
			for _, s in ipairs(samples) do if math.abs(s.T - c.T) < gap then best, gap = s, math.abs(s.T - c.T) end end
			for _, idx in ipairs(c.Seen or {}) do
				pairsSeen, onScreen[idx] = pairsSeen + 1, true
				if best and best.Far[idx] then frozenSeen[#frozenSeen + 1] = { Idx = idx, T = c.T } end
			end
		end
		local seenCount = 0
		for idx in pairs(onScreen) do
			seenCount = seenCount + 1
			local q = bySoldier[idx]
			if q then ofSquad[q] = (ofSquad[q] or 0) + 1 end
		end
		local seenSquads = {}
		for q, n in pairs(ofSquad) do local row = table.Copy(squads[q]) row.OnScreen = n seenSquads[#seenSquads + 1] = row end
		local d, mem, apply = R and R.Now, TW.Memory, TW.Apply or {}
		Out[tag] = {
			T = math.floor(CurTime()),
			Players = { ClientSamples = #(cl.Samples or {}), ServerSamples = #samples, SoldiersOnScreen = seenCount,
				OnScreenPairs = pairsSeen, FrozenWhileOnScreen = #frozenSeen, Frozen = frozenSeen, Networked = cl.Networked },
			Install = { Models = cl.Models, Kinds = d and d.Kinds },
			Orders = { OnScreen = seenSquads, All = squads, Targets = d and d.Targets, Purposes = d and d.Purposes },
			Bodies = { Hits = apply.Hits, BadHits = apply.BadHits },
			History = { Scars = mem and #mem.Scars, Scarred = apply.Scarred, Marks = d and #d.Marks },
			Cost = { ClientFPS = cl.FPS, ClientAvgMs = cl.AvgMs, ClientWorstMs = cl.WorstMs, Unfocused = cl.Unfocused,
				Cap = d and d.Cap, Ceiling = d and d.Ceiling, SoldierCap = TW.Infantry and TW.Infantry.NPCCap(),
				Soldiers = #ents.FindByClass("tw_soldier"), Budget = d and d.Budget },
		}
		Save()
		MsgN("[TW-live] sees " .. tag .. " written")
	end)
end

-- Bodies: a bullet-type hit dealt by the world (never in his name) to the nearest soldier in his view with a clear line,
-- then one that must kill; each result is set beside R.Hit on the amount the soldier was dealt.
local function Shoot(host, minDot, engineOnly) -- minDot -1: any soldier with a clear line, in view or not
	local eye, aim, best, bestDot = host:GetShootPos(), host:GetAimVector(), nil, tonumber(minDot) or 0.7
	for _, s in ipairs(ents.FindByClass("tw_soldier")) do
		local centre = s:WorldSpaceCenter()
		local dot = (centre - eye):GetNormalized():Dot(aim)
		if s:Health() > 0 and dot > bestDot then
			local tr = util.TraceLine({ start = eye, endpos = centre, filter = host, mask = MASK_SHOT })
			if tr.Entity == s or minDot then best, bestDot = s, dot end -- minDot given: line not needed (the world deals it)
		end
	end
	if not best then Out.shoot = { Error = "no soldier in his view with a clear line" } Save() return end
	local dealt = {}
	hook.Add("EntityTakeDamage", "TW_LiveSees", function(target, dmg) if target == best then dealt[#dealt + 1] = dmg:GetDamage() end end)
	-- The world deals the hit, not him: a shot in his name gave him aggro with the side and career kills (level 5).
	local function Fire(amount)
		local dmg = DamageInfo()
		dmg:SetDamage(amount)
		dmg:SetDamageType(DMG_BULLET)
		dmg:SetAttacker(game.GetWorld())
		dmg:SetInflictor(game.GetWorld())
		dmg:SetDamagePosition(best:WorldSpaceCenter())
		dmg:SetDamageForce((best:WorldSpaceCenter() - eye):GetNormalized() * 1000)
		best:TakeDamageInfo(dmg)
	end
	-- Where the removal the soldier asks for comes from (another addon may have replaced either function).
	local function Src(f) local i = isfunction(f) and debug.getinfo(f, "S") return i and (i.short_src .. ":" .. i.linedefined) or "?" end
	local row = { Soldier = best:EntIndex(), Before = best:Health(), Far = best.TW_Far or false, Attacker = "world",
		Remover = Src(SafeRemoveEntityDelayed), Timer = Src(timer.Simple), OnRemove = Src(best.OnRemove) }
	-- How late a 0.2 s timer really fires here, each way a removal can be scheduled (Q3 of the level-6 handoff).
	local asked = SysTime()
	timer.Simple(0.2, function() row.SimpleLate = SysTime() - asked end)
	timer.Create("TW_LiveSeesLate", 0.2, 1, function() row.CreateLate = SysTime() - asked end)
	Fire(25)
	timer.Simple(0.3, function()
		row.Dealt1, row.After1 = dealt[1], IsValid(best) and best:Health() or "gone"
		row.Rule1 = dealt[1] and R.Hit(row.Before, dealt[1])
		if not IsValid(best) then hook.Remove("EntityTakeDamage", "TW_LiveSees") Out.shoot = row Save() return end
		local shotAt, killed = CurTime(), best.OnKilled
		best.OnKilled = function(self, d) row.KilledAfter = CurTime() - shotAt return killed(self, d) end -- this doomed one only
		local at = best:GetPos()
		row.Pos = { math.floor(at.x), math.floor(at.y), math.floor(at.z) }
		local function Corpses(key) -- server ragdolls within 300 u of where it died
			local n = 0
			for _, r in ipairs(ents.FindInSphere(at, 300)) do if r:GetClass() == "prop_ragdoll" then n = n + 1 end end
			row[key] = n
		end
		Corpses("CorpsesBefore")
		timer.Simple(0.1, function() Corpses("Corpses01") end)
		timer.Simple(1, function() Corpses("Corpses1") end)
		timer.Simple(2.5, function() Corpses("Corpses25") end)
		timer.Simple(0.15, function()
			host:ConCommand(string.format("tw_live_cl_evidence shootbody0 cam %d %d %d 60 %d", at.x - 90, at.y, at.z + 160, 0))
		end)
		timer.Simple(1, function() -- the corpse a killed soldier leaves (sv_infantry.lua's corpse rule), filmed from above
			host:ConCommand(string.format("tw_live_cl_evidence shootbody cam %d %d %d 60 %d", at.x - 90, at.y, at.z + 160, 0))
		end)
		row.RagOnClient, row.SafeRemover = isfunction(best.BecomeRagdollOnClient), Src(SafeRemoveEntity)
		timer.Simple(0.25, function() row.ValidAt025 = IsValid(best) end)
		row.ScanIn, row.HasGoal, row.HasEnemy = (best.NextScan or 0) - shotAt, best.Goal ~= nil, IsValid(best.Enemy)
		local realAt = SysTime()
		hook.Add("EntityRemoved", "TW_LiveSeesGone", function(ent)
			if ent == best then row.RemovedAfter, row.RemovedReal = CurTime() - shotAt, SysTime() - realAt
				row.RemovedBy = (debug.traceback("", 2) or ""):gsub("\n", " <"):sub(1, 600) hook.Remove("EntityRemoved", "TW_LiveSeesGone") end
		end)
		-- "engine": this one kill without TW's own removal (the global is put back on the next line), to compare corpses
		local keep = SafeRemoveEntityDelayed
		if engineOnly then SafeRemoveEntityDelayed = function() end end
		Fire(best:Health() + 10)
		SafeRemoveEntityDelayed = keep
		row.EngineOnly = engineOnly or nil
		timer.Create("TW_LiveSeesGone", 0.03, 100, function() -- when the killed body leaves the world
			if not IsValid(best) and not row.GoneAfter then row.GoneAfter = CurTime() - shotAt timer.Remove("TW_LiveSeesGone") end
		end)
		timer.Simple(0.6, function()
			hook.Remove("EntityTakeDamage", "TW_LiveSees")
			row.Dealt2 = dealt[2]
			if dealt[2] then row.Rule2Hp, row.Rule2Dead = R.Hit(row.After1, dealt[2]) end
			row.Gone = not IsValid(best)
			if IsValid(best) then row.After2 = best:Health() end
			Out.shoot = row
			Save()
			timer.Simple(3, function() -- a body still standing at 0.6 s: does it die late, or never?
				row.Gone3, row.After3 = not IsValid(best), IsValid(best) and best:Health() or nil
				row.DeathsLogged = TW.Truth and TW.Truth.Deaths.Count
				Save()
				MsgN("[TW-live] sees shoot written")
			end)
		end)
	end)
end

-- History: the scar nearest him, filmed from above; then the decals on his machine wiped (what a cleanup does to them)
-- and TW.Memory.Restore run (what PostCleanupMap runs), and filmed again.
local function Scar(host)
	local mem, pos, best, bestD = TW.Memory, host:GetPos(), nil, math.huge
	for _, s in ipairs(mem and mem.Scars or {}) do
		local dist = pos:DistToSqr(Vector(s.x, s.y, s.z))
		if dist < bestD then best, bestD = s, dist end
	end
	if not best then Out.scar = { Error = "no scar kept" } Save() return end
	local function Film(tag) host:ConCommand(string.format("tw_live_cl_sees_from %d %d %d 89 0 %s", best.x, best.y, best.z + 120, tag)) end
	Out.scar = { X = math.floor(best.x), Y = math.floor(best.y), Z = math.floor(best.z), Away = math.floor(math.sqrt(bestD)), Scars = #mem.Scars }
	Film("scar_before")
	timer.Simple(1.5, function() host:SendLua('RunConsoleCommand("r_cleardecals")') end)
	timer.Simple(2.5, function() Film("scar_wiped") end)
	timer.Simple(3.5, function() mem.Restore() end)
	timer.Simple(5, function() Film("scar_restored") Out.scar.Restored = #mem.Scars Save() MsgN("[TW-live] sees scar written") end)
end

concommand.Add("tw_live_sees", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local host = Host()
	if not host then return end
	local step = args[1] or "look"
	if step == "shoot" then Shoot(host, args[2], args[3] == "engine")
	elseif step == "scar" then Scar(host)
	else Look(host, tostring(args[2] or "now"):gsub("[^%w_]", "")) end
end)
