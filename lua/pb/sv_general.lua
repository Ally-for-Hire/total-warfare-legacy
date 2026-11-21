-- The general: one faction's strategy layer (dev/docs/GENERAL.md). Pure Lua, no engine calls, so two generals can fight
-- headless in dev/tests/run_tests.lua. Each Think reads a world picture in cost units (built by sv_intel.lua) and returns
-- orders for its units, what to buy next and a plan label. Every choice is scored as expected value per cost risked.

PB = PB or {}
PB.General = PB.General or {}
local Gen = PB.General
local max, min, sqrt, huge = math.max, math.min, math.sqrt, math.huge

Gen.Cfg = {
	ReserveFrac = 0.25, ReserveMinUnits = 5, -- share of the army held back; joins the main body when it defends our zone.
	                                          -- Under 5 units a reserve only splits a force too small to win anything
	AssaultRatio = 1.5,   -- gathered strength over the (effective) enemy estimate before an assault launches (fallback)
	AssaultRatios = { 1.2, 1.5, 2 }, -- candidates for the learned threshold (Gen.Assault, per map file): cost efficiency
	MinCost = 150,        -- smallest force sent anywhere
	DefendRatio = 1.5,    -- a local defence brings 1.5x the threat, or does not go
	LocalFrac = 0.3, LocalReach = 5000, -- local defence: threats up to 30 % of the army, from units within reach
	FallbackRatio = 0.9,  -- an attacking wave under 0.9x of what it faces regroups at the rally point (sim: 0.7 traded 0.58, 0.9 traded 1.00)
	PressureFrac = 0.2, ProbeCost = 60, -- cheap units take empty zones and probe faded enemy zones
	AssaultMax = 300,     -- an assault that has not taken its objective by then ends as a failure and stages again
	GatherR = 1000, RallyMin = 1800, StageMax = 240, MinCommit = 25, SwitchMargin = 1.35,
	ZoneWorth = 400, KillWorth = 0.5, -- a held zone pays on; destroyed enemy cost is rebought, so it counts half
	DistScale = 9000, Patience = 90, MoveTol = 600,
	SafeNear = 1500, SafeFar = 5000, -- threat kernel for rally, reserve and hunt sizing
	EvadeRatio = 1.2,                 -- a waiting unit falls back when the reachable enemy exceeds 1.2x our cost around it
	EvadeFightD = 2000,               -- ...unless an enemy is already this close: running under fire costs more than fighting
	-- Formations (Gen.Slot): assault wedge on the objective, staging line abreast at the rally. Sim, 24 seeds vs the rusher
	-- with scouting: wedge alone exchange 0.53 -> 0.80 (zone margin +74 -> +50); the line cost zones (dev/docs/GENERAL.md).
	FormLine = false, FormWedge = true, FormSpacing = 300,
	Scout = true, ScoutD = 2500,                    -- while the main body stages, one light tank watches the objective from this far out
	-- Stalemate: every failed assault on an objective takes FailPenalty off its utility, halving every FailHalf s, so the
	-- general stops feeding waves into the one objective it cannot take and tries another (it may come back later).
	Stalemate = true, FailPenalty = 150, FailHalf = 180,
	-- No progress: a side that has not launched for NoProgress s and cannot grow (at its unit cap: waiting will not raise
	-- its strength) attacks with what it has gathered instead of staging forever (live soak: the losing side held 0 zones
	-- for over an hour). Forced launches teach the assault threshold nothing (Stats.Forced).
	ForceProgress = true, NoProgress = 300,
	Support = true, SupportD = 2200,                  -- an SPG in a wave with direct-fire vehicles holds this far back from the objective
	HuntAge = 8, HuntMin = 90, HuntTol = 2000, -- contacts seen in the last 8 s worth 90+ are hunt objectives; re-order a chase per 2000 moved
	-- Players are hunted harder (owner: make hunts more extreme; the player gets no warning): any player the side knows
	-- about, however cheap, for HuntPlayerAge s after last seen (the chase goes on to where he was), worth HuntPlayerWorth
	-- of his cost, re-ordered per HuntPlayerTol he moves, and taken up at once, even mid-assault. HuntPlayerFirst: a
	-- player hunt the main body can win (positive utility) comes before every zone.
	HuntPlayerAge = 30, HuntPlayerWorth = 2, HuntPlayerTol = 1000, HuntPlayerFirst = true,
}

-- Threat classes (what the enemy is) and our classes (vehicle roles plus infantry squads).
Gen.Classes = { "inf", "light", "armor", "heavy", "arty", "air" }
-- Designer prior: how cost-efficiently our class trades against a threat class (0.5 = even trade at equal cost).
Gen.Seed = {
	inf   = { IFV = 0.7, LT = 0.6, INF = 0.55, AA = 0.5, SPG = 0.45, MBT = 0.4, Transport = 0.3 },
	light = { MBT = 0.65, IFV = 0.6, INF = 0.55, LT = 0.5, SPG = 0.45, AA = 0.4, Transport = 0.1 },
	armor = { INF = 0.6, SPG = 0.6, MBT = 0.55, IFV = 0.35, LT = 0.3, AA = 0.15, Transport = 0.05 },
	heavy = { INF = 0.65, SPG = 0.6, MBT = 0.45, IFV = 0.25, LT = 0.2, AA = 0.1, Transport = 0.05 },
	arty  = { LT = 0.7, IFV = 0.6, MBT = 0.5, INF = 0.4, SPG = 0.4, AA = 0.3, Transport = 0.2 },
	air   = { AA = 0.85, INF = 0.5, IFV = 0.3, LT = 0.2, MBT = 0.1, SPG = 0.05, Transport = 0.05 },
}
Gen.Counter = Gen.Counter or PB.Adapt.New({ Name = "counter", Decay = 0.97 })
-- Assault threshold, learned per map (the adapt file is per map): outcome = cost exchange of the assault plus whether it
-- took the objective. A dense city wants a different margin than an open field.
Gen.Assault = Gen.Assault or PB.Adapt.New({ Name = "assault ratio", Decay = 0.9 })
PB.Adapt.PersistSelector("Counter", function() return Gen.Counter end) -- threat -> counter table
PB.Adapt.PersistSelector("Assault", function() return Gen.Assault end) -- assault threshold
local VS = {}
for _, C in ipairs(Gen.Classes) do VS[C] = "vs:" .. C end

--- True when Pos lies inside a hostile base's radius (w.Foes / w.FoeR). No hunt goes there: chasing a unit back into
--- its base is spawn camping.
function Gen.InFoeBase(w, pos)
	local foes, r = w.Foes, w.FoeR
	if not (foes and pos) then return false end
	for i, b in ipairs(foes) do
		local rad = r and r[i] or 2500
		local x, y = pos.x - b.x, pos.y - b.y
		if x * x + y * y < rad * rad then return true end
	end
	return false
end

function Gen.ThreatClass(role, cost)
	if role == "INF" then return "inf" end
	if role == "SPG" then return "arty" end
	if role == "MBT" then return (cost or 0) >= 400 and "heavy" or "armor" end
	return "light"
end

--- Learned effectiveness of our class against a threat class (0..1).
function Gen.Eff(role, cls)
	local s = Gen.Seed[cls]
	return Gen.Counter:Estimate(VS[cls] or "vs:?", role, s and s[role] or 0.3)
end

--- One kill: the killer's class did well against the victim's class, the victim's class badly against the killer's.
--- Weighted by cost: killing something pricier counts fully, a cheap unit dying to an expensive one counts little.
function Gen.Learn(killerRole, killerCost, killerCls, victimRole, victimCost, victimCls, src)
	local w = max(0.2, min(1, (victimCost or 1) / max(killerCost or 1, 1)))
	if killerRole and VS[victimCls] then Gen.Counter:Report(VS[victimCls], killerRole, 1, src, w) end
	if victimRole and VS[killerCls] then Gen.Counter:Report(VS[killerCls], victimRole, 0, src, w) end
end

-- Effectiveness multiplier of a class against a zone's enemy mix (1 = even).
local function Mult(role, mix, total)
	if total <= 0 then return 1 end
	local m = 0
	for c, cost in pairs(mix) do m = m + cost * Gen.Eff(role, c) end
	return max(0.1, min(2, m / total / 0.5))
end

local function D2(a, b) local x, y = a.x - b.x, a.y - b.y return x * x + y * y end

local G = {}
G.__index = G

function Gen.New(opts)
	local s = setmetatable({ Groups = {}, Of = {}, Last = {}, NextGroup = 0, Name = "?", Log = function() end, Intent = function() end, Abandoned = {},
		Owned = {}, LostAt = {}, Slot = {}, NextSlot = 0,
		Stats = { Thinks = 0, Plans = {}, Groups = 0, Assaults = 0, Fallbacks = 0, Abandons = 0, Switches = 0, Orders = 0, MinLaunchRatio = huge,
			ResSamples = 0, ResHeld = 0, KilledCost = 0, LostCost = 0, RallyMoves = 0, Evades = 0, Supports = 0, Scouts = 0 } }, G)
	for k, v in pairs(opts or {}) do s[k] = v end
	s.Cfg = setmetatable(opts and opts.Cfg or {}, { __index = Gen.Cfg })
	return s
end

local HUNTED = { inf = "your infantry", arty = "your artillery", heavy = "your heavy tank", armor = "your tank", light = "your light vehicle" }

--- Raises a decision as an intent (Intent(kind, zone name); sv_banter.lua voices it). A hunt of a single contact
--- raises "hunt" once, when it is picked, naming what is hunted.
function G:Tell(kind, z)
	local f = self.Intent
	if not (f and z) then return end
	if not z.Hunt then return f(kind, z.Name or z.Id) end
	if kind == "objective" then
		local cls = next(z.EnemyCls or {})
		f("hunt", HUNTED[cls] or "your raider")
	end
end

function G:NewGroup(task, target)
	self.NextGroup = self.NextGroup + 1
	local gr = { Id = self.NextGroup, Task = task, Target = target, Members = {}, Cost = 0, N = 0, State = "stage", Since = self.Now }
	self.Groups[gr.Id] = gr
	self.Stats.Groups = self.Stats.Groups + 1
	return gr
end

function G:Assign(u, gr)
	local old = self.Of[u.Id]
	if old == gr then return end
	if old then old.Members[u.Id] = nil old.Cost, old.N = old.Cost - u.Cost, old.N - 1 end
	self.Of[u.Id] = gr
	if gr then gr.Members[u.Id] = u gr.Cost, gr.N = gr.Cost + u.Cost, gr.N + 1 end
end

function G:Release(gr, free)
	for _, u in pairs(gr.Members) do self.Of[u.Id] = nil free[#free + 1] = u end
	gr.Members, gr.Cost, gr.N = {}, 0, 0
	if gr ~= self.Main and gr ~= self.Reserve then self.Groups[gr.Id] = nil end
end

-- Emits an order only when it differs from the unit's last one (every order costs a repath).
function G:Order(out, u, typeValue, zone, p, spread, task, tol)
	local slot = self.Slot[u.Id]
	if not slot then self.NextSlot = self.NextSlot + 1 slot = self.NextSlot self.Slot[u.Id] = slot end
	local a = slot * 2.39996 -- golden angle on a slot that never changes: members spread instead of stacking
	local x, y = p.x + math.cos(a) * spread, p.y + math.sin(a) * spread
	local l, zId = self.Last[u.Id], zone and zone.Id -- zone tables are rebuilt every think: compare ids
	if l and l.Type == typeValue and l.Zone == zId and l.Task == task and (l.X - x) ^ 2 + (l.Y - y) ^ 2 < (tol or self.Cfg.MoveTol) ^ 2 then return end
	self.Last[u.Id] = { Type = typeValue, Zone = zId, X = x, Y = y, Task = task }
	self.Stats.Orders = self.Stats.Orders + 1
	out[#out + 1] = { Unit = u, Type = typeValue, Zone = zone, X = x, Y = y, Z = p.z or 0, Task = task }
end

--- Formation slot K of N (Cfg.Formations): "line" is a line abreast across Dir centred on C; "wedge" puts slot 1 at C
--- and pairs 2/3, 4/5, ... in widening rows behind it. Dir is a unit vector (Dx, Dy) toward the enemy. Returns x, y.
function Gen.Slot(kind, cx, cy, dx, dy, k, n, sp)
	local px, py = -dy, dx
	if kind == "line" then
		local o = (k - (n + 1) / 2) * sp
		return cx + px * o, cy + py * o
	end
	local row = math.floor(k / 2)
	local side = k % 2 == 0 and -1 or 1
	return cx - dx * row * sp + px * side * row * sp, cy - dy * row * sp + py * side * row * sp
end

--- Ranks of the kept ids by cost (heaviest first: the strongest vehicle takes the point), ties by id. Fills Rank, returns N.
local RankIds = {}
local function RankByCost(members, keep, rank)
	for i = #RankIds, 1, -1 do RankIds[i] = nil end
	for uId, u in pairs(members) do if keep(uId, u) then RankIds[#RankIds + 1] = uId end end
	table.sort(RankIds, function(a, b)
		local ca, cb = members[a].Cost, members[b].Cost
		if ca ~= cb then return ca > cb end
		return a < b
	end)
	for i, uId in ipairs(RankIds) do rank[uId] = i end
	return #RankIds
end

-- Expected net value (gain minus expected losses, in cost units) of the main body taking (or, for our own zone,
-- holding) Z with up to F of offensive force, discounted by the wait to gather enough and by travel. Absolute, not per
-- cost: the whole main body moves, so small grabs are left to pressure units and big trades are judged by what they net.
function G:Utility(z, f, w, mz)
	local cfg = self.Cfg
	local e = z.Enemy / max(mz, 0.1) -- enemy strength in our cost units, after how well our mix answers its mix
	local need = max(cfg.MinCost, e * (self.Ratio or cfg.AssaultRatio))
	local commit = max(need, min(f, need * 1.5))
	local r = commit / max(e, 1)
	local p = r * r / (1 + r * r)
	local lossWin = r > 1 and commit * (1 - sqrt(1 - 1 / (r * r))) or commit -- Lanchester square: winner's losses
	local gain = p * (cfg.ZoneWorth * (z.Value or 1) * (z.Owner == -1 and 1.6 or z.Owner == 1 and 1.3 or 1) + z.Enemy * (z.KillWorth or cfg.KillWorth))
	local loss = p * lossWin + (1 - p) * 0.5 * commit
	local wait = max(0, need - f) / max(w.Income or 1, 0.5)
	local travel = sqrt(D2(w.Home, z.Pos)) / cfg.DistScale
	return (gain - loss) / (1 + wait / cfg.Patience) / (1 + travel), need, e
end

-- Enemy cost that can reach point P soon: full inside Near, fading linearly to zero Far beyond it (same kernel as intel).
function G:ThreatAt(w, p)
	local near, far, sum = self.Cfg.SafeNear, self.Cfg.SafeFar, 0
	for _, t in ipairs(w.Threats or {}) do
		local d = sqrt(D2(t.Pos, p))
		if d < near + far then sum = sum + t.Cost * min(1, 1 - (d - near) / far) end
	end
	return sum
end

-- A point behind our zone Z (toward home), so a staged group does not sit on the zone the enemy is driving for.
local function Behind(z, h)
	local x, y = h.x - z.Pos.x, h.y - z.Pos.y
	local l = sqrt(x * x + y * y)
	local k = l > 1 and min(z.Radius * 1.5, l) / l or 0
	return { x = z.Pos.x + x * k, y = z.Pos.y + y * k, z = z.Pos.z }
end

-- Staging point: behind our zone nearest the target (not on top of it) where the enemy that could reach it is under
-- half our group (Cost), else 55 % of the way from home, else home itself.
function G:RallyFor(t, w, cost)
	local best, bestD, safe = nil, huge, max(cost or 0, 1) * 0.5
	for _, z in ipairs(w.Zones) do
		if z.Owner == 1 and (z.Contact or z.Enemy) <= 0 then
			local d = D2(z.Pos, t.Pos)
			if d < bestD and d > self.Cfg.RallyMin ^ 2 and self:ThreatAt(w, Behind(z, w.Home)) <= safe then best, bestD = z, d end
		end
	end
	if best then return Behind(best, w.Home), best end
	local h = w.Home
	local p = { x = h.x + (t.Pos.x - h.x) * 0.55, y = h.y + (t.Pos.y - h.y) * 0.55, z = h.z + ((t.Pos.z or 0) - (h.z or 0)) * 0.55 }
	if self:ThreatAt(w, p) <= safe then return p, nil end
	return h, nil
end

function G:Centroid(gr, default)
	local x, y, z, n = 0, 0, 0, 0
	for _, u in pairs(gr.Members) do x, y, z, n = x + u.Pos.x, y + u.Pos.y, z + (u.Pos.z or 0), n + 1 end
	if n == 0 then return default end
	return { x = x / n, y = y / n, z = z / n }
end

local PoolCost = { free = 1, pressure = 1.3, reserve = 2, assault = 3 }

--- Picks the assault threshold for a new objective (learned per map, Gen.Assault).
function G:PickRatio()
	local opts = {}
	for i, r in ipairs(self.Cfg.AssaultRatios) do opts[i] = { Key = tostring(r), Prior = r == self.Cfg.AssaultRatio and 0.6 or 0.5 } end
	local k = Gen.Assault:Choose(self.Ctx or "assault", opts)
	return tonumber(k) or self.Cfg.AssaultRatio
end

--- Failed assaults on objective Id still remembered now (each one's weight halves every FailHalf s).
function G:FailWeight(id)
	local f = self.Failed and self.Failed[id]
	if not f then return 0 end
	return f.N * 0.5 ^ ((self.Now - f.At) / self.Cfg.FailHalf)
end

--- An assault ended (taken, fell back, or the objective vanished): teach the threshold what it bought, cost exchange first.
function G:EndAssault(main, took)
	if main.Target ~= nil then
		self.Failed = self.Failed or {}
		if took then self.Failed[main.Target] = nil
		else
			self.Failed[main.Target] = { N = self:FailWeight(main.Target) + 1, At = self.Now }
			self.Stats.Failures = (self.Stats.Failures or 0) + 1
		end
	end
	if not main.K0 then return end
	if not main.Learn then main.K0, main.L0 = nil, nil return end
	local k, l = self.Stats.KilledCost - main.K0, self.Stats.LostCost - main.L0
	local out = k + l > 0 and (0.65 * k / (k + l) + 0.35 * (took and 1 or 0)) or (took and 0.8 or 0.3)
	Gen.Assault:Report(self.Ctx or "assault", tostring(main.Ratio or self.Cfg.AssaultRatio), out, "gen:" .. tostring(self.Name), 1)
	self.Stats.AssaultOut = (self.Stats.AssaultOut or 0) + 1
	main.K0, main.L0 = nil, nil
end

function G:Think(w)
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
	-- Hunts: every fresh contact is also a candidate objective, sized by all the enemy that could join that fight, so an
	-- isolated unit (a straggler, a lone big tank, a player who drove ahead) is worth the main body's time.
	local hunts = {}
	for _, t in ipairs(w.Threats or {}) do
		local fresh = t.Player and t.Age <= cfg.HuntPlayerAge or (t.Age <= cfg.HuntAge and t.Cost >= cfg.HuntMin)
		if fresh and not Gen.InFoeBase(w, t.Pos) then
			local l = self:ThreatAt(w, t.Pos)
			local h = { Id = "h" .. tostring(t.Key), Name = "hunt " .. t.Cls, Pos = t.Pos, Radius = 600, Owner = 0, Value = 0,
				Contact = l, Enemy = l, EnemyCls = { [t.Cls] = l }, Hunt = true, Player = t.Player,
				KillWorth = t.Player and cfg.HuntPlayerWorth or 0.75 } -- a raider removed, but no substitute for holding ground
			hunts[#hunts + 1] = h
			zById[h.Id] = h
		end
	end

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
	local function Eff(u, z) return u.Cost * (z.Mz[u.Class] or 1) end

	self.Reserve = self.Reserve or self:NewGroup("reserve")
	self.Main = self.Main or self:NewGroup("assault")
	local res, main = self.Reserve, self.Main
	self.Ratio = main.Ratio or cfg.AssaultRatio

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

	-- 3. Main effort: choose the objective with the best expected net value; stick to it unless clearly beaten.
	local off = army - res.Cost
	for _, gr in pairs(defending) do off = off - gr.Cost end
	local best, bestU, bestNeed, maxE = nil, -huge, 0, 0
	for _, z in ipairs(zones) do
		if z.Owner == -1 then maxE = max(maxE, z.Enemy) end
		if z.Owner ~= 1 or (z.Contact > 0 and not defending[z.Id]) then
			z.U, z.Need = self:Utility(z, off, w, z.MArmy)
			if cfg.Stalemate and self.Failed then z.U = z.U - cfg.FailPenalty * self:FailWeight(z.Id) end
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
		if h.Player and h.U > preyU then prey, preyU = h, h.U end
	end
	if cfg.HuntPlayerFirst and prey then best, bestU, bestNeed = prey, prey.U, prey.Need end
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
	local playerFirst = best and best.Player and best ~= cur and not (cur and cur.Player) -- a player hunt is taken up at once
	if best and (not cur or playerFirst or (main.State == "stage" and best ~= cur and now - main.Since >= cfg.MinCommit and bestU > cur.U * cfg.SwitchMargin + 0.05)) then
		if cur and main.State ~= "stage" then self:EndAssault(main, false) end
		if cur then stats.Switches = stats.Switches + 1 end
		main.Target, main.State, main.Since, main.Wave = best.Id, "stage", now, nil
		main.Learn = not best.Hunt -- a fresh contact is hunted now or never: fixed margin, and it teaches nothing
		main.Ratio = main.Learn and self:PickRatio() or cfg.AssaultRatio
		self.Ratio = main.Ratio
		if best.Hunt then main.Rally, main.RallyZone = self:Centroid(main, resPos), nil -- strike from where the body is
		else main.Rally, main.RallyZone = self:RallyFor(best, w, main.Cost) end
		cur = best
		self.Log(string.format("objective %s (enemy est %.0f, need %.0f, offence %.0f, value %.0f)", tostring(best.Name or best.Id), best.Enemy, bestNeed, off, bestU))
		self:Tell("objective", best)
	end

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
					local s = u.Cost * ((u.Class == "LT" or u.Class == "Transport" or u.Class == "IFV") and 0.7 or 1) + sqrt(D2(u.Pos, z.Pos)) / 20
					if s < pickS then pick, pickS = u, s end
				end
			end
			if not pick then break end
			self:Assign(pick, self:NewGroup("pressure", z.Id))
			pressCost, pressed[z.Id] = pressCost + pick.Cost, true
		end
	end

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

	-- What to buy: the threat class with the most uncovered cost, answered by what has worked best against it.
	local threat, cover, byPly = {}, {}, {}
	for _, t in ipairs(w.Threats or {}) do
		threat[t.Cls] = (threat[t.Cls] or 0) + t.Cost * (t.Player and 1.25 or 1)
		if t.Player then byPly[t.Cls] = (byPly[t.Cls] or 0) + t.Cost * 1.25 end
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
	for _, role in ipairs(w.Roles or {}) do opts[#opts + 1] = { Key = role, Prior = Gen.Seed[wantCls][role] or 0.3 } end
	local want = Gen.Counter:Choose(VS[wantCls], opts)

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
	return { Orders = out, Want = want, WantCls = wantCls, Plan = plan, Target = cur, Rally = main.RallyZone, Army = army, Reserve = res.Cost, Defending = defending }
end
