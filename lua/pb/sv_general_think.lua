-- The general's think, one method per phase (review P1-5; the general itself is sv_general.lua, dev/docs/GENERAL.md).
-- Phases run in order on one per-think table T: each reads what earlier phases wrote and writes what later ones read.
-- A phase is a G method, so a hot reload of this file reaches generals already in play.

local Gen = PB.General
local G, Lib = Gen.Meta, Gen.Lib
local VS, Mult, D2, Behind, RankByCost, PoolCost = Lib.VS, Lib.Mult, Lib.D2, Lib.Behind, Lib.RankByCost, Lib.PoolCost
local max, min, sqrt, huge = math.max, math.min, math.sqrt, math.huge
local function Eff(u, z) return u.Cost * (z.Mz[u.Class] or 1) end

--- One decision pass over World W (sv_intel.lua Intel.World): returns { Orders, Want, WantCls, Plan, Target, Rally, ... }.
function G:Think(w)
	local t = { W = w }
	self:PhaseCount(t)
	self:PhaseHunts(t)
	self:PhaseSync(t)
	self:PhaseLocalDefence(t)
	self:PhaseReserve(t)
	self:PhaseObjective(t)
	self:PhasePressure(t)
	self:PhaseMain(t)
	self:PhaseOrders(t)
	self:PhasePurchase(t)
	return self:PhasePlan(t)
end

--- Totals: the orderable army by id and class, zones by id.
function G:PhaseCount(t)
	local w = t.W
	local cfg, now, stats = self.Cfg, w.Now, self.Stats
	self.Now = now
	stats.Thinks = stats.Thinks + 1
	local zones, units, out = w.Zones, w.Units, {}
	local byId, zById, army, nArmy, free, byRole = {}, {}, 0, 0, {}, {}
	for _, u in ipairs(units) do
		if not u.Busy and not u.Fixed then
			byId[u.Id], army, nArmy = u, army + u.Cost, nArmy + 1
			byRole[u.Class] = (byRole[u.Class] or 0) + u.Cost
		end
	end
	for _, z in ipairs(zones) do zById[z.Id] = z end
	t.Cfg, t.Now, t.Stats, t.Zones, t.Units, t.Out, t.ById, t.ZById, t.Army, t.NArmy, t.Free, t.ByRole = cfg, now, stats, zones, units, out, byId, zById, army, nArmy, free, byRole
end

function G:PhaseHunts(t)
	local w, cfg, zById = t.W, t.Cfg, t.ZById
	-- Hunts: every fresh contact is also a candidate objective, sized by all the enemy that could join that fight, so an
	-- isolated unit (a straggler, a lone big tank, a player who drove ahead) is worth the main body's time. A contact
	-- stays a hunt while what we believe of it is worth one: its cost fades unseen and its toll fades (Intel:Threats),
	-- and Intel:Sweep forgets it once we look where it was and it is gone. No hunt clock.
	local hunts = {}
	for _, t in ipairs(w.Threats or {}) do
		local toll = t.Toll or 0
		if (t.Cost >= cfg.HuntMin or toll >= cfg.HuntMin) and not Gen.InFoeBase(w, t.Pos) then
			local l = self:ThreatAt(w, t.Pos)
			local h = { Id = "h" .. tostring(t.Key), Name = "hunt " .. t.Cls, Pos = t.Pos, Radius = 600, Owner = 0, Value = 0,
				Contact = l, Enemy = l, EnemyCls = { [t.Cls] = l }, Hunt = true, Player = t.Player, Toll = toll,
				-- a raider removed is no substitute for holding ground, unless it has been costing us
				KillWorth = 0.75 + min(cfg.TollWorthMax, cfg.TollWorth * toll / max(t.Cost, 1)) }
			hunts[#hunts + 1] = h
			zById[h.Id] = h
		end
	end
	t.Hunts = hunts
end

function G:PhaseSync(t)
	local cfg, zones, units, byId, army, free, byRole, hunts = t.Cfg, t.Zones, t.Units, t.ById, t.Army, t.Free, t.ByRole, t.Hunts
	-- Sync groups with who is still alive and orderable.
	for id, gr in pairs(self.Groups) do
		local cost, n = 0, 0
		for uId in pairs(gr.Members) do
			local u = byId[uId]
			if u and self.Of[uId] == gr then gr.Members[uId] = u cost, n = cost + u.Cost, n + 1 else gr.Members[uId] = nil end
		end
		gr.Cost, gr.N = cost, n
		if gr.Wave then for uId in pairs(gr.Wave) do if not byId[uId] or self.Of[uId] ~= gr then gr.Wave[uId] = nil end end end
		if n == 0 and gr ~= self.Main and gr ~= self.Reserve then self.Groups[id] = nil end
	end
	for uId in pairs(self.Of) do if not byId[uId] then self.Of[uId] = nil end end
	for uId in pairs(self.Last) do if not byId[uId] then self.Last[uId], self.Slot[uId] = nil, nil end end
	for _, u in ipairs(units) do if byId[u.Id] and not self.Of[u.Id] then free[#free + 1] = u end end

	-- How well each of our classes answers each objective's enemy mix, and our whole army against it.
	local function Answer(z)
		local m, mix = 0, {}
		for role, c in pairs(byRole) do
			local x = Mult(role, z.EnemyCls or {}, z.Enemy)
			mix[role] = x
			m = m + c * x
		end
		z.Mz, z.MArmy = mix, army > 0 and m / army or 1
	end
	for _, z in ipairs(zones) do Answer(z) end
	for _, h in ipairs(hunts) do Answer(h) end

	self.Reserve = self.Reserve or self:NewGroup("reserve")
	self.Main = self.Main or self:NewGroup("assault")
	local res, main = self.Reserve, self.Main
	self.Ratio = main.Ratio or cfg.AssaultRatio
	t.Res, t.Main = res, main
end

function G:PhaseLocalDefence(t)
	local cfg, now, zones, zById, army, free, res, main = t.Cfg, t.Now, t.Zones, t.ZById, t.Army, t.Free, t.Res, t.Main
	-- 1. Local defence: a small threat to a zone we hold is answered by nearby spare units (never the main body), with
	-- enough to win or not at all. Anything bigger becomes a main-effort objective (concentrated, staged) or is let go.
	local threatened = {}
	for _, z in ipairs(zones) do
		z.Contact = z.Contact or z.Enemy
		if z.Owner == 1 and z.Contact > 0 then threatened[#threatened + 1] = z end
		if z.Owner == -1 and self.Owned[z.Id] == 1 then self.LostAt[z.Id] = now end
		self.Owned[z.Id] = z.Owner
	end
	table.sort(threatened, function(a, b) return a.Enemy * (a.Value or 1) > b.Enemy * (b.Value or 1) end)
	local localCap = max(cfg.MinCost, army * cfg.LocalFrac)
	local defending = {}
	for id, gr in pairs(self.Groups) do
		if gr.Task == "defend" then
			local z = zById[gr.Target]
			if not z or z.Owner ~= 1 or z.Contact <= 0 or z.Enemy * cfg.DefendRatio > localCap * 1.5 then self:Release(gr, free) else defending[gr.Target] = gr end
		end
	end
	for _, z in ipairs(threatened) do
		local gr = defending[z.Id]
		local have = 0
		if gr then for _, u in pairs(gr.Members) do have = have + Eff(u, z) end end
		local need = z.Enemy * cfg.DefendRatio
		if have < need and need <= localCap and z.Id ~= main.Target then
			local cands = {}
			for _, u in ipairs(free) do if not self.Of[u.Id] then cands[#cands + 1] = { u, "free" } end end
			for _, o in pairs(self.Groups) do
				if o.Task == "pressure" or o == res then
					for _, u in pairs(o.Members) do cands[#cands + 1] = { u, o == res and "reserve" or "pressure" } end
				end
			end
			local potential = have
			for _, c in ipairs(cands) do
				local d = sqrt(D2(c[1].Pos, z.Pos))
				if d < cfg.LocalReach then potential = potential + Eff(c[1], z) end
				c[3] = d * PoolCost[c[2]]
			end
			if potential >= need then
				gr = gr or self:NewGroup("defend", z.Id)
				defending[z.Id] = gr
				table.sort(cands, function(a, b) return a[3] < b[3] end)
				for _, c in ipairs(cands) do
					if have >= need then break end
					if c[3] < cfg.LocalReach * PoolCost[c[2]] then
						self:Assign(c[1], gr)
						have = have + Eff(c[1], z)
					end
				end
			end
		end
	end
	t.Threatened, t.Defending = threatened, defending
end

function G:PhaseReserve(t)
	local w, cfg, stats, zones, zById, army, nArmy, free, res, main = t.W, t.Cfg, t.Stats, t.Zones, t.ZById, t.Army, t.NArmy, t.Free, t.Res, t.Main
	-- 2. Reserve: a share of the army waits near home; surplus beyond 1.5x the share goes back to work.
	local prevT = main.Target and zById[main.Target]
	local breaking = prevT and prevT.Owner == 1 and (prevT.Contact or 0) > 0 -- the main body defends: the reserve joins it
	local known = w.Threats and #w.Threats > 0 -- a reserve backs us against a known enemy, not against nothing
	if not known then for _, z in ipairs(zones) do if z.Enemy > 0 then known = true break end end end
	local resWant = nArmy >= cfg.ReserveMinUnits and known and not breaking and army * cfg.ReserveFrac or 0
	local resPos, resSafe = w.Home, max(resWant, res.Cost, 1) * 0.8
	for _, z in ipairs(zones) do
		if z.Owner == 1 and z.Contact <= 0 and (resPos == w.Home or D2(z.Pos, w.Home) < D2(resPos, w.Home)) then
			local p = Behind(z, w.Home)
			if self:ThreatAt(w, p) <= resSafe then resPos = p end
		end
	end
	if res.Cost > resWant * 1.5 + 1 then
		for _, u in pairs(res.Members) do
			if res.Cost <= resWant * 1.2 then break end
			self:Assign(u, nil)
			free[#free + 1] = u
		end
	end
	for _, u in ipairs(free) do
		if res.Cost >= resWant then break end
		if not self.Of[u.Id] then self:Assign(u, res) end
	end
	if res.Cost < resWant * 0.6 and main.State == "stage" then -- rebuild a spent reserve from the waiting main body
		for _, u in pairs(main.Members) do
			if res.Cost >= resWant then break end
			self:Assign(u, res)
		end
	end
	if resWant > 0 then
		stats.ResSamples = stats.ResSamples + 1
		if res.Cost >= resWant * 0.6 then stats.ResHeld = stats.ResHeld + 1 end
	end
	t.ResPos = resPos
end

function G:PhaseObjective(t)
	local w, cfg, now, stats, zones, zById, army, hunts, res, main, threatened, defending, resPos = t.W, t.Cfg, t.Now, t.Stats, t.Zones, t.ZById, t.Army, t.Hunts, t.Res, t.Main, t.Threatened, t.Defending, t.ResPos
	-- 3. Main effort: choose the objective with the best expected net value; stick to it unless clearly beaten.
	local off = army - res.Cost
	for _, gr in pairs(defending) do off = off - gr.Cost end
	local best, bestU, bestNeed, maxE = nil, -huge, 0, 0
	for _, z in ipairs(zones) do
		z.Front = nil
		if cfg.Frontier and z.Owner ~= 1 then -- front: its nearest other zone is ours (scale-free across maps)
			local nd, near = huge, nil
			for _, o in ipairs(zones) do
				local d = o ~= z and (o.Pos.x - z.Pos.x) ^ 2 + (o.Pos.y - z.Pos.y) ^ 2 or huge
				if d < nd then nd, near = d, o end
			end
			z.Front = near and near.Owner == 1 or nil
		end
		if z.Owner == -1 then maxE = max(maxE, z.Enemy) end
		if z.Owner ~= 1 or (z.Contact > 0 and not defending[z.Id]) then
			z.U, z.Need = self:Utility(z, off, w, z.MArmy)
			if z.U ~= z.U and not self.NaNSeen then -- NaN never beats BestU: the general would silently pick nothing
				self.NaNSeen = true
				self.Log(string.format("NaN utility at %s: enemy %s, mix %s, offence %s, income %s, ratio %s", tostring(z.Name or z.Id),
					tostring(z.Enemy), tostring(z.MArmy), tostring(off), tostring(w.Income), tostring(self.Ratio)))
			end
			if z.U > bestU then best, bestU, bestNeed = z, z.U, z.Need end
		end
	end
	local prey, preyU = nil, 0
	for _, h in ipairs(hunts) do
		h.U, h.Need = self:Utility(h, off, w, h.MArmy)
		if h.U > bestU then best, bestU, bestNeed = h, h.U, h.Need end
		if h.Toll >= cfg.RampageToll and h.U > preyU then prey, preyU = h, h.U end
	end
	if cfg.RampageFirst and prey then best, bestU, bestNeed = prey, prey.U, prey.Need end
	-- Threatened zones neither defended nor chosen are let go on purpose (units are worth more than a lost fight).
	for _, z in ipairs(threatened) do
		if defending[z.Id] or z == best or z.Id == main.Target then self.Abandoned[z.Id] = nil
		elseif not self.Abandoned[z.Id] then
			self.Abandoned[z.Id] = true
			stats.Abandons = stats.Abandons + 1
			self.Log(string.format("let %s go (enemy %.0f; not worth the units now)", tostring(z.Name or z.Id), z.Enemy))
			self:Tell("abandon", z)
		end
	end
	local cur = main.Target and zById[main.Target]
	if cur and cur.Owner == 1 and cur.Contact <= 0 then
		self.Log(string.format("took %s", tostring(cur.Name or cur.Id)))
		self:Tell("took", cur)
		self:EndAssault(main, true)
		main.Target, main.State, main.Wave, cur = nil, "stage", nil, nil
	end
	if cur and not cur.U then cur = nil main.Target = nil self:EndAssault(main, false) end
	local function Rampage(z) return z and z.Hunt and (z.Toll or 0) >= cfg.RampageToll end
	local playerFirst = best and Rampage(best) and best ~= cur and not Rampage(cur) -- a rampaging contact is taken up at once
	if best and (not cur or playerFirst or (main.State == "stage" and best ~= cur and now - main.Since >= cfg.MinCommit and bestU > cur.U * cfg.SwitchMargin + 0.05)) then
		if cur and main.State ~= "stage" then self:EndAssault(main, false) end
		if cur then stats.Switches = stats.Switches + 1 end
		main.Target, main.State, main.Since, main.Wave = best.Id, "stage", now, nil
		if best.Hunt then
			if self.Try then self.Try:Abort() self.Try = nil end
		else
			local top, cls = 0, nil
			for c, v in pairs(best.EnemyCls or {}) do if v > top then cls, top = c, v end end
			self:StartTry(best.Id, w.Roles, cls, w)
		end
		main.Learn = not best.Hunt -- a fresh contact is hunted now or never: fixed margin, and it teaches nothing
		main.Ratio = main.Learn and self:PickRatio() or cfg.AssaultRatio
		self.Ratio = main.Ratio
		if best.Hunt then main.Rally, main.RallyZone = self:Centroid(main, resPos), nil -- strike from where the body is
		else main.Rally, main.RallyZone = self:RallyFor(best, w, main.Cost) end
		cur = best
		self.Log(string.format("objective %s (enemy est %.0f, need %.0f, offence %.0f, value %.0f)", tostring(best.Name or best.Id), best.Enemy, bestNeed, off, bestU))
		self:Tell("objective", best)
	end
	t.Off, t.Best, t.BestU, t.BestNeed, t.MaxE, t.Cur = off, best, bestU, bestNeed, maxE, cur
end

function G:PhasePressure(t)
	local w, cfg, zones, zById, army, free, cur = t.W, t.Cfg, t.Zones, t.ZById, t.Army, t.Free, t.Cur
	-- 4. Pressure: cheap units take empty zones and probe enemy zones whose estimate has faded, for tempo and intel.
	local pressCost = 0
	local pressed = {}
	for _, gr in pairs(self.Groups) do
		if gr.Task == "pressure" then
			local z = zById[gr.Target]
			if not z or z.Owner == 1 or z.Enemy > cfg.ProbeCost * 2 or z == cur then self:Release(gr, free) else pressCost, pressed[z.Id] = pressCost + gr.Cost, true end
		end
	end
	-- Front first: the open zones nearest the line where both sides meet (equal distance from our home and the nearest
	-- enemy base) get the probes, so small fights start early in the middle instead of in corners nobody contests.
	local front = zones
	if w.Foes and w.Foes[1] then
		front = {}
		for i, z in ipairs(zones) do
			local f = huge
			for _, b in ipairs(w.Foes) do f = min(f, D2(z.Pos, b)) end
			front[i] = z
			local lean = sqrt(D2(z.Pos, w.Home)) - sqrt(f) -- > 0: on the enemy's half, where their reinforcements arrive first
			z.FrontD = lean > 0 and lean * (cfg.FrontLean or 3) or -lean
		end
		table.sort(front, function(a, b) return a.FrontD < b.FrontD end)
	end
	for _, z in ipairs(front) do
		if pressCost >= army * cfg.PressureFrac then break end
		if z.Owner ~= 1 and z.Enemy <= cfg.ProbeCost and z ~= cur and not pressed[z.Id] then
			local pick, pickS = nil, huge
			for _, u in ipairs(free) do
				if not self.Of[u.Id] then
					local ty = PB.Types[u.Class] -- fast capturers (sh_config Capturer) go first
					local s = u.Cost * (ty and ty.Capturer and 0.7 or 1) + sqrt(D2(u.Pos, z.Pos)) / 20
					if s < pickS then pick, pickS = u, s end
				end
			end
			if not pick then break end
			self:Assign(pick, self:NewGroup("pressure", z.Id))
			pressCost, pressed[z.Id] = pressCost + pick.Cost, true
		end
	end
end

function G:PhaseMain(t)
	local w, cfg, now, stats, byId, free, main, off, cur = t.W, t.Cfg, t.Now, t.Stats, t.ById, t.Free, t.Main, t.Off, t.Cur
	-- 5. Everything else joins the main effort (it stages first: no unit is fed into a fight on its own).
	for _, u in ipairs(free) do if not self.Of[u.Id] then self:Assign(u, main) end end

	if cur then
		local _, need, e = self:Utility(cur, off, w, cur.MArmy)
		if main.State == "stage" and not cur.Hunt and self:ThreatAt(w, main.Rally) > max(main.Cost, 1) * 0.8 then
			main.Rally, main.RallyZone = self:RallyFor(cur, w, main.Cost) -- a stronger enemy is coming to the staging area
			stats.RallyMoves = stats.RallyMoves + 1
		end
		local rally = main.Rally
		if main.State == "stage" then
			-- Scouting: the main body's light tank (lowest id: stable across thinks) watches the objective while the rest
			-- gather; what it sees feeds the side's contact memory and so the estimate the assault decision uses. It
			-- counts as gathered and goes with the wave.
			local scout
			if cfg.Scout and not cur.Hunt then
				for uId, u in pairs(main.Members) do if u.Class == "LT" and (not scout or uId < scout) then scout = uId end end
			end
			main.Scout = scout
			local got, gotN = 0, 0
			for uId, u in pairs(main.Members) do
				if uId == scout or D2(u.Pos, rally) < cfg.GatherR ^ 2 then got, gotN = got + u.Cost, gotN + 1 end
			end
			local open = e <= 0 and cur.Contact <= 0 -- nothing known to fight there: no need to mass, everyone goes now
			if open and main.N > 0 then got, gotN = main.Cost, main.N end
			local force = cfg.ForceProgress and w.AtCap and not open and got > 0 and gotN >= min(2, main.N) and got < need
				and now - (main.LastGo or main.Since) > cfg.NoProgress
			if force or (got >= need and gotN >= min(2, main.N) and (open or got >= 0.75 * main.Cost or now - main.Since > cfg.StageMax)) then
				main.State, main.LaunchCost, main.Wave, main.GoSince = "go", got, {}, now
				main.K0, main.L0 = stats.KilledCost, stats.LostCost
				for uId, u in pairs(main.Members) do if open or uId == scout or D2(u.Pos, rally) < cfg.GatherR ^ 2 then main.Wave[uId] = true end end
				-- The launch, for the commander's strikes (sv_strike.lua): where, what the enemy there is worth, and from where.
				if not open and cur.Pos then t.Strike = { X = cur.Pos.x, Y = cur.Pos.y, Z = cur.Pos.z or 0, Value = e, RX = rally and rally.x, RY = rally and rally.y } end
				main.Scout, main.LastGo, main.Forced = nil, now, force or nil
				stats.Assaults = stats.Assaults + 1
				if force then
					stats.Forced = (stats.Forced or 0) + 1
					main.Learn = false -- a launch under the threshold on purpose: it must not teach the threshold
					self.Log(string.format("NO PROGRESS: assault %s with %d units anyway (%.0f vs est %.0f, at the unit cap)", tostring(cur.Name or cur.Id), gotN, got, e))
					self:Tell("forced", cur)
				else
					stats.MinLaunchRatio = min(stats.MinLaunchRatio, got / max(e, 1))
					stats.MinLaunchMargin = min(stats.MinLaunchMargin or huge, got / max(e, 1) / self.Ratio) -- >= 1: never under the threshold
					self.Log(string.format("ASSAULT %s with %d units (%.0f vs est %.0f, ratio %.2f)", tostring(cur.Name or cur.Id), gotN, got, e, got / max(e, 1)))
					self:Tell("assault", cur)
				end
			end
		else
			local wave = 0
			for uId in pairs(main.Wave) do wave = wave + byId[uId].Cost end
			if now - (main.GoSince or main.Since) > cfg.AssaultMax and next(main.Wave) then
				-- A wave that lives but never gets there (blocked, lost, pinned): bounded, like every other attempt.
				main.State, main.Since, main.Wave = "stage", now, nil
				stats.AssaultTimeouts = (stats.AssaultTimeouts or 0) + 1
				self:EndAssault(main, false)
				self.Log(string.format("assault on %s ran out of time; regrouping", tostring(cur.Name or cur.Id)))
				self:Tell("timeout", cur)
			-- A forced wave (no progress) went in under strength on purpose: it falls back only once it has lost half of
			-- what it launched with, not at once (live: the first forced wave turned back on the next think).
			elseif (main.Forced and wave < (main.LaunchCost or 0) * 0.5) or (not main.Forced and wave < e * cfg.FallbackRatio) or not next(main.Wave) then -- an emptied wave regroups even against nothing
				main.State, main.Since, main.Wave = "stage", now, nil
				stats.Fallbacks = stats.Fallbacks + 1
				self:EndAssault(main, false)
				self.Log(string.format("fall back from %s to regroup (%.0f left vs %.0f)", tostring(cur.Name or cur.Id), wave, e))
				self:Tell("fallback", cur)
			end
		end
	end
end

function G:PhaseOrders(t)
	local w, cfg, stats, units, out, zById, res, main, resPos = t.W, t.Cfg, t.Stats, t.Units, t.Out, t.ZById, t.Res, t.Main, t.ResPos
	-- Orders. A waiting unit (reserve, or staging) that a stronger enemy can reach falls back home instead of being
	-- overrun where it stands: O(waiting units x (units + threats)), a few hundred distance checks.
	local function Evade(u)
		local near, mine = cfg.SafeNear ^ 2, 0
		for _, o in ipairs(units) do if D2(o.Pos, u.Pos) < near then mine = mine + o.Cost end end
		if self:ThreatAt(w, u.Pos) <= mine * cfg.EvadeRatio then return false end
		local close = cfg.EvadeFightD ^ 2
		for _, t in ipairs(w.Threats or {}) do if t.Age < 3 and D2(t.Pos, u.Pos) < close then return false end end
		if not (self.Last[u.Id] and self.Last[u.Id].Task == "evade") then stats.Evades = stats.Evades + 1 end
		self:Order(out, u, "hold", nil, w.Home, 500, "evade")
		return true
	end
	for _, gr in pairs(self.Groups) do
		local z = gr.Target and zById[gr.Target]
		-- Combined arms: a wave that has direct-fire vehicles keeps its artillery back on the rally side of the objective
		-- (SupportD away), firing onto it, instead of driving the SPGs into the zone with the rest.
		local line = false
		if gr == main and z and main.State == "go" and cfg.Support then
			for uId, u in pairs(gr.Members) do if main.Wave[uId] and u.Class ~= "SPG" and u.Class ~= "INF" then line = true break end end
		end
		-- Formations: the staging body forms a line abreast at the rally facing the objective; the assault wave a wedge on
		-- the objective, point toward the enemy. Support SPGs and the scout keep their own posts; hunts stay loose.
		local rank, nForm, fx, fy = nil, 0, 0, 0
		if gr == main and z and main.Rally and (cfg.FormLine or cfg.FormWedge) and not z.Hunt then
			fx, fy = z.Pos.x - main.Rally.x, z.Pos.y - main.Rally.y
			local l = max(sqrt(fx * fx + fy * fy), 1)
			fx, fy = fx / l, fy / l
			rank = {}
			if main.State == "go" then
				nForm = RankByCost(gr.Members, function(uId, u) return main.Wave[uId] and not (line and u.Class == "SPG") end, rank)
			else
				nForm = RankByCost(gr.Members, function(uId) return uId ~= main.Scout end, rank)
			end
		end
		for uId, u in pairs(gr.Members) do
			if gr == res then if not Evade(u) then self:Order(out, u, "hold", nil, resPos, 350, "reserve") end
			elseif gr.Task == "defend" then
				local p = z.Pos
				if z.ThreatPos then
					local dxValue, dyValue = z.ThreatPos.x - p.x, z.ThreatPos.y - p.y
					local l = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					p = { x = p.x + dxValue / l * z.Radius * 0.55, y = p.y + dyValue / l * z.Radius * 0.55, z = p.z }
				end
				self:Order(out, u, "defend", z, p, z.Radius * 0.3, "defend")
			elseif gr.Task == "pressure" then self:Order(out, u, "capture", z, z.Pos, z.Radius * 0.3, "pressure")
			elseif gr == main then
				if line and u.Class == "SPG" and main.Wave[uId] and not z.Hunt then
					local from = main.Rally or u.Pos
					local dxValue, dyValue = from.x - z.Pos.x, from.y - z.Pos.y
					local l = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					local k = min(cfg.SupportD, l) / l
					local n = #out
					self:Order(out, u, "hold", z, { x = z.Pos.x + dxValue * k, y = z.Pos.y + dyValue * k, z = z.Pos.z }, 300, "support")
					if #out > n then stats.Supports = stats.Supports + 1 end
				elseif z and main.State == "go" and main.Wave[uId] then
					local typeValue = z.Owner == 1 and "defend" or z.Contact > 0 and "attack" or "capture"
					local k = cfg.FormWedge and rank and rank[uId]
					if k then
						local cx, cy = z.Pos.x + fx * z.Radius * 0.2, z.Pos.y + fy * z.Radius * 0.2 -- the point just past the centre
						-- The last row stays inside the zone (0.8 of its radius), or the rear of the wedge could never capture.
						local sp = min(cfg.FormSpacing, z.Radius * 0.8 / max(math.floor(nForm / 2), 1))
						local x, y = Gen.Slot("wedge", cx, cy, fx, fy, k, nForm, sp)
						self:Order(out, u, typeValue, z, { x = x, y = y, z = z.Pos.z }, 0, "assault")
					else
						self:Order(out, u, typeValue, z, z.Pos, z.Radius * 0.35, "assault", z.Hunt and (z.Player and cfg.HuntPlayerTol or cfg.HuntTol) or nil)
					end
				elseif Evade(u) then -- a stronger enemy within reach: Evade ordered it home
				elseif z and main.State == "stage" and uId == main.Scout and main.Rally then
					local dxValue, dyValue = main.Rally.x - z.Pos.x, main.Rally.y - z.Pos.y
					local l = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					local k = min(cfg.ScoutD, l * 0.6) / l
					local n = #out
					self:Order(out, u, "hold", z, { x = z.Pos.x + dxValue * k, y = z.Pos.y + dyValue * k, z = z.Pos.z }, 300, "scout")
					if #out > n then stats.Scouts = stats.Scouts + 1 end
				elseif cfg.FormLine and rank and rank[uId] then
					-- The line stays inside the gather radius (0.8 of it each side), or its flanks would never count as gathered.
					local sp = min(cfg.FormSpacing, 1.6 * cfg.GatherR / max(nForm - 1, 1))
					local x, y = Gen.Slot("line", main.Rally.x, main.Rally.y, fx, fy, rank[uId], nForm, sp)
					self:Order(out, u, "hold", main.RallyZone, { x = x, y = y, z = main.Rally.z or 0 }, 0, "stage")
				else self:Order(out, u, "hold", main.RallyZone, main.Rally or resPos, 400, "stage") end
			end
		end
	end
end

function G:PhasePurchase(t)
	local w, units, cur = t.W, t.Units, t.Cur
	-- What to buy: the threat class with the most uncovered cost, answered by what has worked best against it.
	-- A contact's threat is its cost plus half its toll; byPly: the threat of contacts that have been killing us
	-- (toll HuntMin+), which makes the plan "counter".
	local threat, cover, byPly, tollMin = {}, {}, {}, self.Cfg.HuntMin
	for _, t in ipairs(w.Threats or {}) do
		local v = t.Cost + 0.5 * (t.Toll or 0)
		threat[t.Cls] = (threat[t.Cls] or 0) + v
		if (t.Toll or 0) >= tollMin then byPly[t.Cls] = (byPly[t.Cls] or 0) + v end
	end
	for _, u in ipairs(units) do
		if not u.Busy then for c in pairs(threat) do cover[c] = (cover[c] or 0) + u.Cost * Gen.Eff(u.Class, c) * 2 end end
	end
	local wantCls, gap = nil, 0
	for _, c in ipairs(Gen.Classes) do
		local d = (threat[c] or 0) - (cover[c] or 0)
		if d > gap then wantCls, gap = c, d end
	end
	if not wantCls then
		local mix, top = cur and cur.EnemyCls or {}, 0
		for c, v in pairs(mix) do if v > top then wantCls, top = c, v end end
		wantCls = wantCls or "light"
	end
	local opts = {}
	local held = cur and cur.Owner ~= 1 and cur.Enemy or 0 -- the objective's defence (Gen.DugInMult)
	local geo, scale = Gen.Geo(w.Geo), w.Lag or 1 -- the situation (Gen.ContextMult; Gen.Context(w) keys the attempts)
	for _, role in ipairs(w.Roles or {}) do
		opts[#opts + 1] = { Key = role, Prior = Gen.Seed[wantCls][role] or 0.3, Mult = Gen.DugInMult(role, held, self.Cfg.DugIn) * Gen.ContextMult(role, geo, scale) }
	end
	-- Drawn once per WantHold s while the main threat class stays the same (and the force can still be fielded).
	local want, now, held = nil, w.Now or 0, self.WantHeld
	local at = self.WantAt or -huge
	if held and self.WantHeldCls == wantCls and now >= at and now - at < self.Cfg.WantHold then
		for _, o in ipairs(opts) do if o.Key == held then want = held break end end
	end
	if not want then
		want = Gen.Counter:Choose(VS[wantCls], opts)
		self.WantHeld, self.WantHeldCls, self.WantAt = want, wantCls, now
	end
	-- The attempt on the objective (G:StartTry): against a problem there its remedy force gets new resources, while the
	-- side can field it; otherwise the learned counter's pick is the force, and the attempt is booked to it.
	local try = self.Try
	if try and not try.Result and cur and try.Zone == cur.Id then
		local fieldable = false
		for _, o in ipairs(opts) do if o.Key == try.Key then fieldable = true break end end
		if try.Fix and fieldable then want = try.Key elseif want then try.Key = want end
	end
	t.Threat, t.ByPly, t.Want, t.WantCls, t.Gap = threat, byPly, want, wantCls, gap
end

--- The plan label the HUD and banter show; returns the think result.
function G:PhasePlan(t)
	local now, stats, out, army, res, main, defending, off, bestNeed, maxE, cur, threat, byPly, want, wantCls, gap = t.Now, t.Stats, t.Out, t.Army, t.Res, t.Main, t.Defending, t.Off, t.BestNeed, t.MaxE, t.Cur, t.Threat, t.ByPly, t.Want, t.WantCls, t.Gap
	local defCost = 0
	for _, gr in pairs(defending) do defCost = defCost + gr.Cost end
	local countering = gap > army * 0.3 and (byPly[wantCls] or 0) > 0.5 * threat[wantCls]
	local go = cur and main.State == "go"
	local plan = (defCost > army * 0.3 or go and cur.Owner == 1) and "defend"
		or countering and not go and "counter"
		or not cur and "hold"
		or go and (cur.Owner == -1 and now - (self.LostAt[cur.Id] or -huge) < 180 and "retake"
			or cur.Owner == -1 and cur.Enemy < 0.5 * maxE and "flank" or "assault")
		or off < bestNeed and "build-up" or "stage"
	stats.Plans[plan] = (stats.Plans[plan] or 0) + 1
	self.Plan, self.Want, self.WantCls, self.Army, self.ResCost = plan, want, wantCls, army, res.Cost
	return { Orders = out, Want = want, WantCls = wantCls, Plan = plan, Target = cur, Rally = main.RallyZone, Army = army, Reserve = res.Cost, Defending = defending, Strike = t.Strike }
end
