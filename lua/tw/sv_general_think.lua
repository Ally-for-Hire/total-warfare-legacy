-- The general's think, one method per phase (review P1-5; the general itself is sv_general.lua, dev/docs/GENERAL.md).
-- Phases run in order on one per-think table T: each reads what earlier phases wrote and writes what later ones read.
-- A phase is a G method, so a hot reload of this file reaches generals already in play.

local Gen = TW.General
local G, Lib = Gen.Meta, Gen.Lib
local VS, Mult, D2, Behind, RankByCost, PoolCost = Lib.VS, Lib.Mult, Lib.D2, Lib.Behind, Lib.RankByCost, Lib.PoolCost
local max, min, sqrt, huge = math.max, math.min, math.sqrt, math.huge
local function Eff(unit, zone) return unit.Cost * (zone.Mz[unit.Class] or 1) end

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
	for _, unit in ipairs(units) do
		if not unit.Busy and not unit.Fixed then
			byId[unit.Id], army, nArmy = unit, army + unit.Cost, nArmy + 1
			byRole[unit.Class] = (byRole[unit.Class] or 0) + unit.Cost
		end
	end
	for _, zone in ipairs(zones) do zById[zone.Id] = zone end
	t.Cfg, t.Now, t.Stats, t.Zones, t.Units, t.Out, t.ById, t.ZById, t.Army, t.NArmy, t.Free, t.ByRole = cfg, now, stats, zones, units, out, byId, zById, army, nArmy, free, byRole
end

--- The war's tempo (sv_flow.lua): a small, even nudge toward the fight the war is building, 1 when it is not loaded.
local function Flow(pos, who) return TW.Flow and TW.Flow.Bias and TW.Flow.Bias(pos, who) or 1 end

function G:PhaseHunts(t)
	local w, cfg, zById = t.W, t.Cfg, t.ZById
	-- Hunts: every fresh contact is also a candidate objective, sized by all the enemy that could join that fight, so an
	-- isolated unit (a straggler, a lone big tank, a player who drove ahead) is worth the main body's time. A contact
	-- stays a hunt while what we believe of it is worth one: its cost fades unseen and its toll fades (Intel:Threats),
	-- and Intel:Sweep forgets it once we look where it was and it is gone. No hunt clock.
	local hunts = {}
	for _, contact in ipairs(w.Threats or {}) do
		local toll = contact.Toll or 0
		if (contact.Cost >= cfg.HuntMin or toll >= cfg.HuntMin) and not Gen.InFoeBase(w, contact.Pos) then
			local threat = self:ThreatAt(w, contact.Pos)
			local hunt = { Id = "h" .. tostring(contact.Key), Name = "hunt " .. contact.Cls, Pos = contact.Pos, Radius = 600, Owner = 0, Value = 0,
				Contact = threat, Enemy = threat, EnemyCls = { [contact.Cls] = threat }, Hunt = true, Player = contact.Player, Toll = toll,
				-- a raider removed is no substitute for holding ground, unless it has been costing us
				KillWorth = (0.75 + min(cfg.TollWorthMax, cfg.TollWorth * toll / max(contact.Cost, 1))) * Flow(contact.Pos, "hunt") }
			hunts[#hunts + 1] = hunt
			zById[hunt.Id] = hunt
		end
	end
	t.Hunts = hunts
end

function G:PhaseSync(t)
	local cfg, zones, units, byId, army, free, byRole, hunts = t.Cfg, t.Zones, t.Units, t.ById, t.Army, t.Free, t.ByRole, t.Hunts
	-- Sync groups with who is still alive and orderable.
	for id, group in pairs(self.Groups) do
		local cost, count = 0, 0
		for uId in pairs(group.Members) do
			local u = byId[uId]
			if u and self.Of[uId] == group then group.Members[uId] = u cost, count = cost + u.Cost, count + 1 else group.Members[uId] = nil end
		end
		group.Cost, group.N = cost, count
		if group.Wave then for uId in pairs(group.Wave) do if not byId[uId] or self.Of[uId] ~= group then group.Wave[uId] = nil end end end
		if count == 0 and group ~= self.Main and group ~= self.Reserve then self.Groups[id] = nil end
	end
	for uId in pairs(self.Of) do if not byId[uId] then self.Of[uId] = nil end end
	for uId in pairs(self.Last) do if not byId[uId] then self.Last[uId], self.Slot[uId] = nil, nil end end
	for _, u in ipairs(units) do if byId[u.Id] and not self.Of[u.Id] then free[#free + 1] = u end end

	-- How well each of our classes answers each objective's enemy mix, and our whole army against it.
	local function Answer(zone)
		local armyValue, mix = 0, {}
		for role, roleCost in pairs(byRole) do
			local mult = Mult(role, zone.EnemyCls or {}, zone.Enemy)
			mix[role] = mult
			armyValue = armyValue + roleCost * mult
		end
		zone.Mz, zone.MArmy = mix, army > 0 and armyValue / army or 1
	end
	for _, zone in ipairs(zones) do Answer(zone) end
	for _, hunt in ipairs(hunts) do Answer(hunt) end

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
	for _, zone in ipairs(zones) do
		zone.Contact = zone.Contact or zone.Enemy
		if zone.Owner == 1 and zone.Contact > 0 then threatened[#threatened + 1] = zone end
		if zone.Owner == -1 and self.Owned[zone.Id] == 1 then self.LostAt[zone.Id] = now end
		self.Owned[zone.Id] = zone.Owner
	end
	table.sort(threatened, function(a, b) return a.Enemy * (a.Value or 1) > b.Enemy * (b.Value or 1) end)
	local localCap = max(cfg.MinCost, army * cfg.LocalFrac)
	local defending = {}
	for id, group in pairs(self.Groups) do
		if group.Task == "defend" then
			local zone = zById[group.Target]
			if not zone or zone.Owner ~= 1 or zone.Contact <= 0 or zone.Enemy * cfg.DefendRatio > localCap * 1.5 then self:Release(group, free) else defending[group.Target] = group end
		end
	end
	for _, zone in ipairs(threatened) do
		local group = defending[zone.Id]
		local have = 0
		if group then for _, unit in pairs(group.Members) do have = have + Eff(unit, zone) end end
		local need = zone.Enemy * cfg.DefendRatio
		if have < need and need <= localCap and zone.Id ~= main.Target then
			local cands = {}
			for _, unit in ipairs(free) do if not self.Of[unit.Id] then cands[#cands + 1] = { unit, "free" } end end
			for _, other in pairs(self.Groups) do
				if other.Task == "pressure" or other == res then
					for _, unit in pairs(other.Members) do cands[#cands + 1] = { unit, other == res and "reserve" or "pressure" } end
				end
			end
			local potential = have
			for _, cand in ipairs(cands) do
				local dist = sqrt(D2(cand[1].Pos, zone.Pos))
				if dist < cfg.LocalReach then potential = potential + Eff(cand[1], zone) end
				cand[3] = dist * PoolCost[cand[2]]
			end
			if potential >= need then
				group = group or self:NewGroup("defend", zone.Id)
				defending[zone.Id] = group
				table.sort(cands, function(a, b) return a[3] < b[3] end)
				for _, cand in ipairs(cands) do
					if have >= need then break end
					if cand[3] < cfg.LocalReach * PoolCost[cand[2]] then
						self:Assign(cand[1], group)
						have = have + Eff(cand[1], zone)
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
	if not known then for _, zone in ipairs(zones) do if zone.Enemy > 0 then known = true break end end end
	local resWant = nArmy >= cfg.ReserveMinUnits and known and not breaking and army * cfg.ReserveFrac or 0
	local resPos, resSafe = w.Home, max(resWant, res.Cost, 1) * 0.8
	for _, zone in ipairs(zones) do
		if zone.Owner == 1 and zone.Contact <= 0 and (resPos == w.Home or D2(zone.Pos, w.Home) < D2(resPos, w.Home)) then
			local candPos = Behind(zone, w.Home)
			if self:ThreatAt(w, candPos) <= resSafe then resPos = candPos end
		end
	end
	-- Territory (sv_sectors.lua, live; W.Frontier: our frontier cells' ground): the reserve covers our ground from the safest
	-- frontier cell nearest home instead of parking behind a zone, and moves on when that cell turns unsafe or inland. Where
	-- it hears guns or a call it counts as that much nearer, and where it already stands as nearer still: it does not dither.
	local frontierPos, frontierD
	for _, spot in ipairs(w.Frontier or {}) do
		local call = w.Call and max(0, w.Call(spot)) or 0
		local dist = D2(spot, w.Home) / (1 + call) ^ 2 * (call > 0 and self.ResAt and D2(spot, self.ResAt) < 1 and 0.5 or 1)
		if (not frontierPos or dist < frontierD) and self:ThreatAt(w, spot) <= resSafe then frontierPos, frontierD = spot, dist end
	end
	if frontierPos then resPos = frontierPos end
	self.ResAt = resPos
	if res.Cost > resWant * 1.5 + 1 then
		for _, unit in pairs(res.Members) do
			if res.Cost <= resWant * 1.2 then break end
			self:Assign(unit, nil)
			free[#free + 1] = unit
		end
	end
	for _, unit in ipairs(free) do
		if res.Cost >= resWant then break end
		if not self.Of[unit.Id] then self:Assign(unit, res) end
	end
	if res.Cost < resWant * 0.6 and main.State == "stage" then -- rebuild a spent reserve from the waiting main body
		for _, unit in pairs(main.Members) do
			if res.Cost >= resWant then break end
			self:Assign(unit, res)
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
	for _, zone in ipairs(zones) do
		zone.Front = nil
		if cfg.Frontier and zone.Owner ~= 1 then -- front: its nearest other zone is ours (scale-free across maps)
			local nd, near = huge, nil
			for _, other in ipairs(zones) do
				local distSq = other ~= zone and (other.Pos.x - zone.Pos.x) ^ 2 + (other.Pos.y - zone.Pos.y) ^ 2 or huge
				if distSq < nd then nd, near = distSq, other end
			end
			zone.Front = near and near.Owner == 1 or nil
		end
		if zone.Owner == -1 then maxE = max(maxE, zone.Enemy) end
		if zone.Owner ~= 1 or (zone.Contact > 0 and not defending[zone.Id]) then
			zone.U, zone.Need = self:Utility(zone, off, w, zone.MArmy)
			if zone.U ~= zone.U and not self.NaNSeen then -- NaN never beats BestU: the general would silently pick nothing
				self.NaNSeen = true
				self.Log(string.format("NaN utility at %s: enemy %s, mix %s, offence %s, income %s, ratio %s", tostring(zone.Name or zone.Id),
					tostring(zone.Enemy), tostring(zone.MArmy), tostring(off), tostring(w.Income), tostring(self.Ratio)))
			end
			if zone.U > bestU then best, bestU, bestNeed = zone, zone.U, zone.Need end
		end
	end
	local prey, preyU = nil, 0
	for _, hunt in ipairs(hunts) do
		hunt.U, hunt.Need = self:Utility(hunt, off, w, hunt.MArmy)
		if hunt.U > bestU then best, bestU, bestNeed = hunt, hunt.U, hunt.Need end
		if hunt.Toll >= cfg.RampageToll and hunt.U > preyU then prey, preyU = hunt, hunt.U end
	end
	if cfg.RampageFirst and prey then best, bestU, bestNeed = prey, prey.U, prey.Need end
	-- Threatened zones neither defended nor chosen are let go on purpose (units are worth more than a lost fight).
	for _, zone in ipairs(threatened) do
		if defending[zone.Id] or zone == best or zone.Id == main.Target then self.Abandoned[zone.Id] = nil
		elseif not self.Abandoned[zone.Id] then
			self.Abandoned[zone.Id] = true
			stats.Abandons = stats.Abandons + 1
			self.Log(string.format("let %s go (enemy %.0f; not worth the units now)", tostring(zone.Name or zone.Id), zone.Enemy))
			self:Tell("abandon", zone)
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
	local function Rampage(zone) return zone and zone.Hunt and (zone.Toll or 0) >= cfg.RampageToll end
	local playerFirst = best and Rampage(best) and best ~= cur and not Rampage(cur) -- a rampaging contact is taken up at once
	if best and (not cur or playerFirst or (main.State == "stage" and best ~= cur and now - main.Since >= cfg.MinCommit and bestU > cur.U * cfg.SwitchMargin + 0.05)) then
		if cur and main.State ~= "stage" then self:EndAssault(main, false) end
		if cur then
			stats.Switches = stats.Switches + 1
			if main.State == "stage" and (cur.Need or 0) > off then stats.Refused = (stats.Refused or 0) + 1 end
		end
		main.Target, main.State, main.Since, main.Wave = best.Id, "stage", now, nil
		main.Name = best.Name
		if best.Hunt then
			if self.Try then self.Try:Abort() self.Try = nil end
		else
			local top, cls = 0, nil
			for enemyClass, enemyMass in pairs(best.EnemyCls or {}) do if enemyMass > top then cls, top = enemyClass, enemyMass end end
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
	for _, group in pairs(self.Groups) do
		if group.Task == "pressure" then
			local zone = zById[group.Target]
			if not zone or zone.Owner == 1 or zone.Enemy > cfg.ProbeCost * 2 or zone == cur then self:Release(group, free) else pressCost, pressed[zone.Id] = pressCost + group.Cost, true end
		end
	end
	-- Front first: the open zones nearest the line where both sides meet (equal distance from our home and the nearest
	-- enemy base) get the probes, so small fights start early in the middle instead of in corners nobody contests.
	local front = zones
	if w.Foes and w.Foes[1] then
		front = {}
		for i, zone in ipairs(zones) do
			local dFoe = huge
			for _, foeBase in ipairs(w.Foes) do dFoe = min(dFoe, D2(zone.Pos, foeBase)) end
			front[i] = zone
			local lean = sqrt(D2(zone.Pos, w.Home)) - sqrt(dFoe) -- > 0: on the enemy's half, where their reinforcements arrive first
			zone.FrontD = lean > 0 and lean * (cfg.FrontLean or 3) or -lean
		end
		table.sort(front, function(a, b) return a.FrontD < b.FrontD end)
	end
	for _, zone in ipairs(front) do
		if pressCost >= army * cfg.PressureFrac then break end
		if zone.Owner ~= 1 and zone.Enemy <= cfg.ProbeCost and zone ~= cur and not pressed[zone.Id] then
			local pick, pickS = nil, huge
			for _, unit in ipairs(free) do
				if not self.Of[unit.Id] then
					local ty = TW.Types[unit.Class] -- fast capturers (sh_config Capturer) go first
					local score = unit.Cost * (ty and ty.Capturer and 0.7 or 1) + sqrt(D2(unit.Pos, zone.Pos)) / 20
					if score < pickS then pick, pickS = unit, score end
				end
			end
			if not pick then break end
			self:Assign(pick, self:NewGroup("pressure", zone.Id))
			pressCost, pressed[zone.Id] = pressCost + pick.Cost, true
		end
	end
end

function G:PhaseMain(t)
	local w, cfg, now, stats, byId, free, main, off, cur = t.W, t.Cfg, t.Now, t.Stats, t.ById, t.Free, t.Main, t.Off, t.Cur
	-- 5. Everything else joins the main effort (it stages first: no unit is fed into a fight on its own).
	for _, unit in ipairs(free) do if not self.Of[unit.Id] then self:Assign(unit, main) end end

	if cur then
		local _, need, enemyValue = self:Utility(cur, off, w, cur.MArmy)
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
				for uId, unit in pairs(main.Members) do if unit.Class == (w.ScoutClass or "LT") and (not scout or uId < scout) then scout = uId end end
			end
			main.Scout = scout
			local got, gotN = 0, 0
			for uId, unit in pairs(main.Members) do
				if uId == scout or D2(unit.Pos, rally) < cfg.GatherR ^ 2 then got, gotN = got + unit.Cost, gotN + 1 end
			end
			-- Nothing known to fight at a place it has looked at: no need to mass, everyone goes now. A place not yet looked
			-- at (A.Brief) is scouted first: unknown is not empty.
			local blind = cur.Unlooked and now - main.Since <= cfg.StageMax
			local open = not blind and enemyValue <= 0 and cur.Contact <= 0
			main.Got, main.Need, main.Foe, main.Blind = got, need, enemyValue, blind or nil
			if open and main.N > 0 then got, gotN = main.Cost, main.N end
			local force = cfg.ForceProgress and w.AtCap and not open and got > 0 and gotN >= min(2, main.N) and got < need
				-- waiting helps only while something could still join: more of the army, or new purchases below the cap
				and (gotN >= t.NArmy or now - (main.LastGo or main.Since) > cfg.NoProgress)
			-- Supply (sv_assault.lua): a launch waits until the side can rebuy what it expects to lose (at most what it
			-- sends, at most the enemy's worth there); an open region needs none.
			local afford = open or (w.Supply or huge) >= min(got, enemyValue)
			if not force and not afford and got >= need then stats.SupplyWaits = (stats.SupplyWaits or 0) + 1 end
			if force or (not blind and afford and got >= need and gotN >= min(2, main.N) and (open or got >= 0.75 * main.Cost or now - main.Since > cfg.StageMax)) then
				main.State, main.LaunchCost, main.Wave, main.GoSince = "go", got, {}, now
				main.K0, main.L0 = stats.KilledCost, stats.LostCost
				for uId, unit in pairs(main.Members) do if open or uId == scout or D2(unit.Pos, rally) < cfg.GatherR ^ 2 then main.Wave[uId] = true end end
				-- The launch, for the commander's strikes (sv_strike.lua): where, what the enemy there is worth, and from where.
				if not open and cur.Pos then t.Strike = { X = cur.Pos.x, Y = cur.Pos.y, Z = cur.Pos.z or 0, Value = enemyValue, RX = rally and rally.x, RY = rally and rally.y } end
				main.Scout, main.LastGo, main.Forced = nil, now, force or nil
				stats.Assaults = stats.Assaults + 1
				if force then
					stats.Forced = (stats.Forced or 0) + 1
					main.Learn = false -- a launch under the threshold on purpose: it must not teach the threshold
					self.Log(string.format("NO PROGRESS: assault %s with %d units anyway (%.0f vs est %.0f, at the unit cap)", tostring(cur.Name or cur.Id), gotN, got, enemyValue))
					self:Tell("forced", cur)
				else
					stats.MinLaunchRatio = min(stats.MinLaunchRatio, got / max(enemyValue, 1))
					stats.MinLaunchMargin = min(stats.MinLaunchMargin or huge, got / max(enemyValue, 1) / self.Ratio) -- >= 1: never under the threshold
					self.Log(string.format("ASSAULT %s with %d units (%.0f vs est %.0f, ratio %.2f)", tostring(cur.Name or cur.Id), gotN, got, enemyValue, got / max(enemyValue, 1)))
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
			elseif not next(main.Wave) or not w.Relentless and (main.Forced and wave < (main.LaunchCost or 0) * 0.5 or not main.Forced and wave < enemyValue * cfg.FallbackRatio) then -- an emptied wave regroups even against nothing
				main.State, main.Since, main.Wave = "stage", now, nil
				stats.Fallbacks = stats.Fallbacks + 1
				self:EndAssault(main, false)
				self.Log(string.format("fall back from %s to regroup (%.0f left vs %.0f)", tostring(cur.Name or cur.Id), wave, enemyValue))
				self:Tell("fallback", cur)
			end
		end
	end
end

function G:PhaseOrders(t)
	local w, cfg, stats, units, out, zById, res, main, resPos = t.W, t.Cfg, t.Stats, t.Units, t.Out, t.ZById, t.Res, t.Main, t.ResPos
	self.Rear = w.Home -- artillery stands off toward it (G:Order)
	-- Orders. A waiting unit (reserve, or staging) that a stronger enemy can reach falls back home instead of being
	-- overrun where it stands: O(waiting units x (units + threats)), a few hundred distance checks.
	local function Evade(unit)
		if w.Relentless then return false end
		local near, mine = cfg.SafeNear ^ 2, 0
		for _, other in ipairs(units) do if D2(other.Pos, unit.Pos) < near then mine = mine + other.Cost end end
		if self:ThreatAt(w, unit.Pos) <= mine * cfg.EvadeRatio then return false end
		local close = cfg.EvadeFightD ^ 2
		for _, threat in ipairs(w.Threats or {}) do if threat.Age < 3 and D2(threat.Pos, unit.Pos) < close then return false end end
		if not (self.Last[unit.Id] and self.Last[unit.Id].Task == "evade") then stats.Evades = stats.Evades + 1 end
		self:Order(out, unit, "hold", nil, w.Home, 500, "evade")
		t.Fallen = (t.Fallen or 0) + unit.Cost -- G:WishPlace: what falls back home
		return true
	end
	for _, group in pairs(self.Groups) do
		local zone = group.Target and zById[group.Target]
		-- Combined arms: a wave that has direct-fire vehicles keeps its artillery back on the rally side of the objective
		-- (SupportD away), firing onto it, instead of driving the SPGs into the zone with the rest.
		local line = false
		if group == main and zone and main.State == "go" and cfg.Support then
			for uId, unit in pairs(group.Members) do if main.Wave[uId] and unit.Class ~= "SPG" and unit.Class ~= "AA" and unit.Class ~= "INF" then line = true break end end
		end
		-- Formations: the staging body forms a line abreast at the rally facing the objective; the assault wave a wedge on
		-- the objective, point toward the enemy. Support SPGs and the scout keep their own posts; hunts stay loose.
		local rank, nForm, fx, fy = nil, 0, 0, 0
		if group == main and zone and main.Rally and (cfg.FormLine or cfg.FormWedge) and not zone.Hunt then
			fx, fy = zone.Pos.x - main.Rally.x, zone.Pos.y - main.Rally.y
			local len = max(sqrt(fx * fx + fy * fy), 1)
			fx, fy = fx / len, fy / len
			rank = {}
			if main.State == "go" then
				nForm = RankByCost(group.Members, function(uId, unit) return main.Wave[uId] and not (line and (unit.Class == "SPG" or unit.Class == "AA")) end, rank)
			else
				nForm = RankByCost(group.Members, function(uId) return uId ~= main.Scout end, rank)
			end
		end
		for uId, unit in pairs(group.Members) do
			if group == res then if not Evade(unit) then self:Order(out, unit, "hold", nil, resPos, 350, "reserve") end
			elseif group.Task == "defend" then
				local p = zone.Pos
				if zone.ThreatPos then
					local dxValue, dyValue = zone.ThreatPos.x - p.x, zone.ThreatPos.y - p.y
					local len = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					p = { x = p.x + dxValue / len * zone.Radius * 0.55, y = p.y + dyValue / len * zone.Radius * 0.55, z = p.z }
				end
				self:Order(out, unit, "defend", zone, p, zone.Radius * 0.3, "defend")
			elseif group.Task == "pressure" then self:Order(out, unit, "capture", zone, zone.Pos, zone.Radius * 0.3, "pressure")
			elseif group == main then
				if line and (unit.Class == "SPG" or unit.Class == "AA") and main.Wave[uId] and not zone.Hunt then
					local from = main.Rally or unit.Pos
					local dxValue, dyValue = from.x - zone.Pos.x, from.y - zone.Pos.y
					local len = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					local scale = min(cfg.SupportD * (unit.Class == "AA" and 0.6 or 1), len) / len -- AA closer: it covers the wave
					local before = #out
					self:Order(out, unit, "hold", zone, { x = zone.Pos.x + dxValue * scale, y = zone.Pos.y + dyValue * scale, z = zone.Pos.z }, 300, "support")
					if #out > before then stats.Supports = stats.Supports + 1 end
				elseif zone and main.State == "go" and main.Wave[uId] then
					local typeValue = zone.Owner == 1 and "defend" or zone.Contact > 0 and "attack" or "capture"
					local slot = cfg.FormWedge and rank and rank[uId]
					if slot then
						local cx, cy = zone.Pos.x + fx * zone.Radius * 0.2, zone.Pos.y + fy * zone.Radius * 0.2 -- the point just past the centre
						-- The last row stays inside the zone (0.8 of its radius), or the rear of the wedge could never capture.
						local sp = min(cfg.FormSpacing, zone.Radius * 0.8 / max(math.floor(nForm / 2), 1))
						local x, y = Gen.Slot("wedge", cx, cy, fx, fy, slot, nForm, sp)
						self:Order(out, unit, typeValue, zone, { x = x, y = y, z = zone.Pos.z }, 0, "assault")
					else
						self:Order(out, unit, typeValue, zone, zone.Pos, zone.Radius * 0.35, "assault", zone.Hunt and (zone.Player and cfg.HuntPlayerTol or cfg.HuntTol) or nil)
					end
				elseif Evade(unit) then -- a stronger enemy within reach: Evade ordered it home
				elseif zone and main.State == "stage" and uId == main.Scout and main.Rally then
					local dxValue, dyValue = main.Rally.x - zone.Pos.x, main.Rally.y - zone.Pos.y
					local len = max(sqrt(dxValue * dxValue + dyValue * dyValue), 1)
					local scale = min(cfg.ScoutD, len * 0.6) / len
					local before = #out
					self:Order(out, unit, "hold", zone, { x = zone.Pos.x + dxValue * scale, y = zone.Pos.y + dyValue * scale, z = zone.Pos.z }, 300, "scout")
					if #out > before then stats.Scouts = stats.Scouts + 1 end
				elseif cfg.FormLine and rank and rank[uId] then
					-- The line stays inside the gather radius (0.8 of it each side), or its flanks would never count as gathered.
					local sp = min(cfg.FormSpacing, 1.6 * cfg.GatherR / max(nForm - 1, 1))
					local x, y = Gen.Slot("line", main.Rally.x, main.Rally.y, fx, fy, rank[uId], nForm, sp)
					self:Order(out, unit, "hold", main.RallyZone, { x = x, y = y, z = main.Rally.z or 0 }, 0, "stage")
				else self:Order(out, unit, "hold", main.RallyZone, main.Rally or resPos, 400, "stage") end
			end
		end
	end
end

--- Heaven's wish for this think, written as place value by time beside the orders (Gen.Wish; nothing here moves a unit).
--- Every place this general just chose is worth its stake in cost units (Gen.Stake): each group's target zone, the rally
--- the main body stages at, the reserve's post, and home for what fell back. A staging body wants its target zone when
--- staging ends at the latest (StageMax after it began), then for AssaultMax; a launched wave wants it until its time
--- runs out. A group's price is what it puts at stake where it waits. The rows replace the last think's.
function G:WishPlace(t)
	local w, cfg, now, zById, main, res, resPos = t.W, t.Cfg, t.Now, t.ZById, t.Main, t.Res, t.ResPos
	local rows, row = {}, Gen.Wish.Row
	local stageEnd = main.Since + cfg.StageMax
	if stageEnd <= now then stageEnd = now + cfg.StageMax end -- overdue staging (a launch held up by supply) still waits a window
	for _, group in pairs(self.Groups) do
		local zone = group.Target and zById[group.Target]
		if zone and zone.Pos and group.N > 0 then
			if group ~= main then row(rows, zone.Pos, Gen.Stake(cfg, zone), now, now + cfg.StageMax)
			elseif main.State == "go" then row(rows, zone.Pos, Gen.Stake(cfg, zone), now, (main.GoSince or main.Since) + cfg.AssaultMax)
			else row(rows, zone.Pos, Gen.Stake(cfg, zone), stageEnd, stageEnd + cfg.AssaultMax) end
		end
	end
	if main.N > 0 and main.Rally and main.State == "stage" then row(rows, main.Rally, main.Cost, now, stageEnd) end
	if res and res.N > 0 and resPos then row(rows, resPos, res.Cost, now, now + cfg.StageMax) end
	if t.Fallen and w.Home then row(rows, w.Home, t.Fallen, now, now + cfg.StageMax) end
	Gen.Wish.Set(self.Name, self, rows, now)
end

function G:PhasePurchase(t)
	local w, units, cur = t.W, t.Units, t.Cur
	-- What to buy: the threat class with the most uncovered cost, answered by what has worked best against it.
	-- A contact's threat is its cost plus half its toll; byPly: the threat of contacts that have been killing us
	-- (toll HuntMin+), which makes the plan "counter".
	local threat, cover, byPly, tollMin = {}, {}, {}, self.Cfg.HuntMin
	for _, contact in ipairs(w.Threats or {}) do
		local value = contact.Cost + 0.5 * (contact.Toll or 0)
		threat[contact.Cls] = (threat[contact.Cls] or 0) + value
		if (contact.Toll or 0) >= tollMin then byPly[contact.Cls] = (byPly[contact.Cls] or 0) + value end
	end
	for _, unit in ipairs(units) do
		if not unit.Busy then for cls in pairs(threat) do cover[cls] = (cover[cls] or 0) + unit.Cost * Gen.Eff(unit.Class, cls) * 2 end end
	end
	local wantCls, gap = nil, 0
	for _, cls in ipairs(Gen.Classes) do
		local deficit = (threat[cls] or 0) - (cover[cls] or 0)
		if deficit > gap then wantCls, gap = cls, deficit end
	end
	if not wantCls then
		local mix, top = cur and cur.EnemyCls or {}, 0
		for cls, share in pairs(mix) do if share > top then wantCls, top = cls, share end end
		wantCls = wantCls or "light"
	end
	local opts = {}
	local held = cur and cur.Owner ~= 1 and cur.Enemy or 0 -- the objective's defence (Gen.DugInMult)
	local geo, scale = Gen.Geo(w.Geo), w.Lag or 1 -- the situation (Gen.ContextMult; Gen.Context(w) keys the attempts)
	for _, role in ipairs(w.Roles or {}) do
		local mix = w.Mix and w.Mix[role] or 1 -- the side's doctrine wants this role more or less (sh_doctrine.lua Mix)
		opts[#opts + 1] = { Key = role, Prior = Gen.Seed[wantCls][role] or 0.3, Mult = Gen.DugInMult(role, held, self.Cfg.DugIn) * Gen.ContextMult(role, geo, scale) * mix }
	end
	-- Drawn once per WantHold s while the main threat class stays the same (and the force can still be fielded).
	local want, now, held = nil, w.Now or 0, self.WantHeld
	local lastWantAt = self.WantAt or -huge
	if held and self.WantHeldCls == wantCls and now >= lastWantAt and now - lastWantAt < self.Cfg.WantHold then
		for _, option in ipairs(opts) do if option.Key == held then want = held break end end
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
		for _, option in ipairs(opts) do if option.Key == try.Key then fieldable = true break end end
		if try.Fix and fieldable then want = try.Key elseif want then try.Key = want end
	end
	t.Threat, t.ByPly, t.Want, t.WantCls, t.Gap = threat, byPly, want, wantCls, gap
end

--- The plan label the HUD and banter show; returns the think result.
function G:PhasePlan(t)
	local now, stats, out, army, res, main, defending, off, bestNeed, maxE, cur, threat, byPly, want, wantCls, gap = t.Now, t.Stats, t.Out, t.Army, t.Res, t.Main, t.Defending, t.Off, t.BestNeed, t.MaxE, t.Cur, t.Threat, t.ByPly, t.Want, t.WantCls, t.Gap
	self:WishPlace(t) -- heaven's wish for this think, beside the orders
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
	-- Assault: the objective the main body is launched at (an announced event, sv_assault.lua), or nil.
	return { Orders = out, Want = want, WantCls = wantCls, Plan = plan, Target = cur, Rally = main.RallyZone, Army = army, Reserve = res.Cost, Defending = defending, Strike = t.Strike,
		Assault = go and cur.Ent and cur or nil }
end
