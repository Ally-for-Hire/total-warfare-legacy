-- The general: one faction's strategy layer (dev/docs/GENERAL.md). Pure Lua, no engine calls, so two generals can fight
-- headless in dev/tests/run_tests.lua. Each Think reads a world picture in cost units (built by sv_intel.lua) and returns
-- orders for its units, what to buy next and a plan label. Every choice is scored as expected value per cost risked.

PB = PB or {}
PB.General = PB.General or {}
local Gen = PB.General
local max, min, sqrt, huge = math.max, math.min, math.sqrt, math.huge

Gen.Cfg = {
	ReserveFrac = 0.15, ReserveMinUnits = 5, -- share of the army held back; joins the main body when it defends our zone.
	                                          -- Under 5 units a reserve only splits a force too small to win anything
	AssaultRatio = 1.5,   -- gathered strength over the (effective) enemy estimate before an assault launches (fallback)
	AssaultRatios = { 1.2, 1.5, 2 }, -- candidates for the learned threshold (Gen.Assault, per map file): cost efficiency
	MinCost = 150,        -- smallest force sent anywhere
	DefendRatio = 1.5,    -- a local defence brings 1.5x the threat, or does not go
	LocalFrac = 0.45, LocalReach = 5000, -- local defence: threats up to 45 % of the army, from units within reach
	FallbackRatio = 0.9,  -- an attacking wave under 0.9x of what it faces regroups at the rally point (sim: 0.7 traded 0.58, 0.9 traded 1.00)
	PressureFrac = 0.2, ProbeCost = 60, -- cheap units take empty zones and probe faded enemy zones
	AssaultMax = 300,     -- an assault that has not taken its objective by then ends as a failure and stages again
	GatherR = 1000, RallyMin = 1800, StageMax = 240, MinCommit = 25, SwitchMargin = 1.35,
	ZoneWorth = 300, KillWorth = 0.5, -- a held zone pays on; destroyed enemy cost is rebought, so it counts half
	DistScale = 9000, Patience = 90, MoveTol = 600,
	SafeNear = 1500, SafeFar = 5000, -- threat kernel for rally, reserve and hunt sizing
	EvadeRatio = 1.2,                 -- a waiting unit falls back when the reachable enemy exceeds 1.2x our cost around it
	EvadeFightD = 2000,               -- ...unless an enemy is already this close: running under fire costs more than fighting
	-- Formations (Gen.Slot): assault wedge on the objective, staging line abreast at the rally. Sim, 24 seeds vs the rusher
	-- with scouting: wedge alone exchange 0.53 -> 0.80 (zone margin +74 -> +50); the line cost zones (dev/docs/GENERAL.md).
	FormLine = false, FormWedge = true, FormSpacing = 300,
	Scout = true, ScoutD = 2500,                    -- while the main body stages, one light tank watches the objective from this far out
	-- No progress: a side that has not launched for NoProgress s and cannot grow (at its unit cap: waiting will not raise
	-- its strength) attacks with what it has gathered instead of staging forever (live soak: the losing side held 0 zones
	-- for over an hour). Forced launches teach the assault threshold nothing (Stats.Forced).
	ForceProgress = true, NoProgress = 300,
	Support = true, SupportD = 2200,                  -- an SPG in a wave with direct-fire vehicles holds this far back from the objective
	HuntMin = 90, HuntTol = 2000, -- contacts believed worth 90+ (cost fading unseen) are hunt objectives; re-order a chase per 2000 moved
	-- Toll (Intel: the cost of ours a contact killed, fading): a contact with a toll of HuntMin or more is a hunt even
	-- cheap; a kill is worth 0.75 + TollWorth x toll / its cost (at most
	-- TollWorthMax more); one with RampageToll or more is taken up at once, even mid-assault (RampageFirst: before
	-- every zone while the main body can win it). A player's chase re-orders per HuntPlayerTol (players move fast).
	WantHold = 90, -- a drawn purchase want is held this long while the threat it answers stays the main one
	TollWorth = 0.1, TollWorthMax = 1.25, RampageToll = 400, RampageFirst = true, HuntPlayerTol = 1000,
	Frontier = true, FrontierBonus = 0.3, -- a zone whose nearest other zone we hold (the front) is worth more
	Doctrines = true, -- a live general draws a doctrine (Gen.Doctrines) per match; off: every general is standard
}

-- Doctrines: Cfg overlays between a general's own Cfg and Gen.Cfg. Only doctrines that held their own in the sim are
-- here (seeded sims, fresh learned state, dev/docs/GENERAL.md): each took as many zones from the rusher and traded
-- even with a standard general. Aggressive, cautious, flanker, screen and patient variants lost exchange or zones.
Gen.Doctrines = {
	standard = {},
	raider = { PressureFrac = 0.35, ProbeCost = 100, HuntMin = 60 }, -- more cheap units out taking and probing zones
	hunter = { HuntMin = 45, HuntTol = 1500 },                       -- chases smaller and staler contacts (a fading belief stays over 45 longer)
	prober = { ProbeCost = 140 },                                    -- probes more strongly held enemy zones
}
Gen.DoctrineNames = { "standard", "raider", "hunter", "prober" }
-- What players are told when a general takes the field (sv_commander.lua).
Gen.DoctrineText = {
	standard = "fights by the book",
	raider = "raids: expect cheap vehicles snatching empty zones",
	hunter = "hunts: lone vehicles and soldiers will be chased down",
	prober = "probes: expect even well-held zones to be tested",
}
for _, d in pairs(Gen.Doctrines) do setmetatable(d, { __index = Gen.Cfg }) end
--- A doctrine for a new general; Taken (name -> true, the war's other generals) is skipped while another is left. The
--- draw follows this map's record (Gen.DoctrineAdapt: assault outcomes of generals that drew each doctrine); Rand(n)
--- instead draws evenly (tests).
function Gen.PickDoctrine(rand, taken)
	if not Gen.Cfg.Doctrines then return "standard" end
	local names = Gen.DoctrineNames
	if taken then
		local free = {}
		for _, n in ipairs(names) do if not taken[n] then free[#free + 1] = n end end
		if #free > 0 then names = free end
	end
	if rand then return names[rand(#names)] end
	local opts = {}
	for i, n in ipairs(names) do opts[i] = { Key = n, Prior = 0.5 } end
	return Gen.DoctrineAdapt:Choose("doctrine", opts) or names[1]
end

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
-- Doctrine record, per map: a drawn general's assault outcomes, so the draw leans to what has worked on this map.
Gen.DoctrineAdapt = Gen.DoctrineAdapt or PB.Adapt.New({ Name = "doctrine", Decay = 0.95 })
PB.Adapt.PersistSelector("Doctrine", function() return Gen.DoctrineAdapt end)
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

-- A dug-in objective: an enemy estimate of DUG_IN cost units there (about two tanks or a dozen squads) or more weighs
-- infantry down to half in the purchase draw, so armour answers a fortress; the counter table still learns outcomes.
Gen.DUG_IN = 600
local DUG_MASS = { INF = -0.5 }
function Gen.DugInMult(role, enemy, dugIn)
	local k = DUG_MASS[role]
	if not k then return 1 end
	return 1 + k * min(1, max(0, (enemy or 0) / (dugIn or Gen.DUG_IN)))
end

-- Context: map geometry (Gen.Geo from VNav.RoomyFrac), human players among the threats, server load (the load
-- governor's scale). Derived weights start each force where the situation suggests; the brain learns per context.
local GEO_MULT = {
	tight = { INF = 1.3, LT = 0.9, IFV = 0.9, MBT = 0.7, SPG = 0.6, AA = 0.8, Transport = 0.8 },
	open = { INF = 0.85, LT = 1.1, IFV = 1, MBT = 1.15, SPG = 1.2, AA = 1, Transport = 1 },
}
-- Under load a soldier costs the server far less than a vehicle: at scale 0.5 infantry x1.15, vehicles x0.95.
local LAG_INF, LAG_VEH = 0.3, 0.1
function Gen.Geo(roomy)
	if not roomy then return "mixed" end
	return roomy < 0.25 and "tight" or roomy > 0.6 and "open" or "mixed"
end
function Gen.ContextMult(force, geo, scale)
	local g = GEO_MULT[geo]
	local m = g and g[force] or 1
	local load = 1 - min(1, max(0, scale or 1))
	return m * (force == "INF" and 1 + LAG_INF * load or 1 - LAG_VEH * load)
end
--- "<geometry>:<players>:<load>" for the brain's outcome keys, from the general's world (Geo, Lag, Threats).
function Gen.Context(w)
	local pvp = false
	for _, t in ipairs(w.Threats or {}) do if t.Player then pvp = true break end end
	return Gen.Geo(w.Geo) .. (pvp and ":pvp" or ":bots") .. ((w.Lag or 1) < 0.75 and ":lag" or ":ok")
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

local G = Gen.Meta or {} -- kept across reloads: generals in play pick up new methods
Gen.Meta = G
G.__index = G

function Gen.New(opts)
	local s = setmetatable({ Groups = {}, Of = {}, Last = {}, NextGroup = 0, Name = "?", Log = function() end, Intent = function() end, Abandoned = {},
		Owned = {}, LostAt = {}, Slot = {}, NextSlot = 0,
		Stats = { Thinks = 0, Plans = {}, Groups = 0, Assaults = 0, Fallbacks = 0, Abandons = 0, Switches = 0, Orders = 0, MinLaunchRatio = huge,
			ResSamples = 0, ResHeld = 0, KilledCost = 0, LostCost = 0, RallyMoves = 0, Evades = 0, Supports = 0, Scouts = 0 } }, G)
	for k, v in pairs(opts or {}) do s[k] = v end
	s.LearnDoctrine = s.Doctrine ~= nil and Gen.Doctrines[s.Doctrine] ~= nil -- drawn (live), not defaulted (tests, sims)
	s.Doctrine = Gen.Doctrines[s.Doctrine or "standard"] and s.Doctrine or "standard"
	s.Cfg = setmetatable(opts and opts.Cfg or {}, { __index = Gen.Doctrines[s.Doctrine] })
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

-- Emits an order only when it differs from the unit's last one (every order costs a repath). The last one only holds
-- while the unit still has it: an order cleared elsewhere (a rearm, an errand's end, a sidestep) is sent again.
function G:Order(out, u, typeValue, zone, p, spread, task, tol)
	local real = u.Ref or u -- the general's unit is an intel view; its Ref is the vehicle or soldier that holds the order
	-- Units on an errand or in a wing are not ordered by the commander (sv_commander.lua): nothing to send them, no slot.
	if not PB.Units.Commandable(real) then return end
	if not self.Slot[u.Id] then self.NextSlot = self.NextSlot + 1 self.Slot[u.Id] = self.NextSlot end
	local slot = self.Slot[u.Id]
	local a = slot * 2.39996 -- golden angle on a slot that never changes: members spread instead of stacking
	local x, y = p.x + math.cos(a) * spread, p.y + math.sin(a) * spread
	local l, zId = self.Last[u.Id], zone and zone.Id -- zone tables are rebuilt every think: compare ids
	local held = real.Order and real.Order.Type == typeValue and real.Order.Zone == (zone and zone.Ent) and real.Order.Task == task
	if held and l and l.Type == typeValue and l.Zone == zId and l.Task == task and (l.X - x) ^ 2 + (l.Y - y) ^ 2 < (tol or self.Cfg.MoveTol) ^ 2 then return end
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
	local gain = p * (cfg.ZoneWorth * (z.Value or 1) * (z.Front and 1 + cfg.FrontierBonus or 1) * (z.Owner == -1 and 1.6 or z.Owner == 1 and 1.3 or 1) + z.Enemy * (z.KillWorth or cfg.KillWorth))
	local loss = p * lossWin + (1 - p) * 0.5 * commit
	local fValue, zx, zy = PB.Field, z.Pos.x, z.Pos.y
	-- What this ground already cost the side (its loss field, in cost units) is expected again.
	if self.LossCh then loss = loss + fValue.At(self.LossCh, zx, zy, self.Now) * fValue.COST end
	local wait = max(0, need - f) / max(w.Income or 1, 0.5)
	local travel = sqrt(D2(w.Home, z.Pos)) / cfg.DistScale * (1 + fValue.At("stuck", zx, zy, self.Now))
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


--- An assault ended (taken, fell back, or the objective vanished): teach the threshold what it bought, cost exchange first.
-- The general as a brain (dev/docs/BRAIN.md): an objective is an attempt "take:<zone>" whose tool is the force new
-- resources go to (the purchase want). EndAssault resolves it: taken at a fair price = done; taken while losing over
-- COSTLY x what it killed plus COSTLY_FLOOR = failed "costly"; not taken = failed, caused by the killer class that cost
-- the most during the attempt (NoteLoss), or "held" when nothing died. Remedies: what is believed to answer a cause.
Gen.Forces = { "INF", "LT", "IFV", "MBT", "SPG", "AA", "Transport" }
Gen.Remedies = {
	inf = { IFV = 0.75, INF = 0.75, LT = 0.75 }, at = { INF = 0.75, IFV = 0.75 }, light = { MBT = 0.75, IFV = 0.75 },
	armor = { INF = 0.75, SPG = 0.75, MBT = 0.75 }, heavy = { INF = 0.75, SPG = 0.75 }, arty = { LT = 0.75, IFV = 0.75 },
	air = { AA = 0.75 }, costly = { SPG = 0.75, MBT = 0.75 }, held = { SPG = 0.75, MBT = 0.75, INF = 0.75 },
}
Gen.COSTLY, Gen.COSTLY_FLOOR = 2, 150
local FORCE_TOOLS = {}
for _, f in ipairs(Gen.Forces) do FORCE_TOOLS[f] = { Prior = 0.5, Min = 60, Max = 900 } end
local TRY_PROBE = { Progress = function() return 0 end, Done = function() return false end, Expected = 120 }

--- Starts the attempt on objective ZoneId with a force the side can field (Roles); Cls: the enemy class there, whose
--- learned counters (Gen.Eff) are the priors. Ends any attempt still open, without a lesson.
function G:StartTry(zoneId, roles, cls, w)
	local brain = PB.Brain
	if not (brain and brain.New) or self.Cfg.Brain == false then return end
	if not self.Brain then self.Brain = brain.New("general", FORCE_TOOLS, Gen.Remedies) end
	if self.Try and not self.Try.Result then self.Try:Abort() end
	local ok, exclude = {}, {}
	for _, r in ipairs(roles or {}) do ok[r] = true end
	for k in pairs(FORCE_TOOLS) do if not ok[k] then exclude[k] = true end end
	local geo, scale = Gen.Geo(w and w.Geo), w and w.Lag or 1
	local priors = {}
	for k in pairs(FORCE_TOOLS) do
		priors[k] = min(0.95, (cls and Gen.Seed[cls] and Gen.Eff(k, cls) or 0.5) * Gen.ContextMult(k, geo, scale))
	end
	local ctx = w and "@" .. Gen.Context(w) or ""
	self.Try, self.TryLoss = self.Brain:Begin("take:" .. tostring(zoneId) .. ctx, TRY_PROBE, self.Now or 0, exclude, priors), {}
	self.Try.Zone = zoneId
end

--- A loss of ours (Cost) to a killer of class Cls ("inf", "at", "armor"...), counted toward the open attempt's cause.
function G:NoteLoss(cls, cost)
	local l = self.TryLoss
	if l and cls then l[cls] = (l[cls] or 0) + (cost or 0) end
end

function G:EndTry(main, took)
	local try = self.Try
	if not (try and not try.Result and main.Target ~= nil and try.Zone == main.Target) then return end
	self.Try = nil
	local now = self.Now or 0
	if took then
		local k = main.K0 and self.Stats.KilledCost - main.K0 or 0
		local l = main.L0 and self.Stats.LostCost - main.L0 or 0
		if l > Gen.COSTLY * k + Gen.COSTLY_FLOOR then try:Fail(now, "costly") else try:Finish("done", now) end
		return
	end
	local cause, top = "held", 0
	for c, v in pairs(self.TryLoss or {}) do if v > top then cause, top = c, v end end
	try:Fail(now, cause)
end

function G:EndAssault(main, took)
	self:EndTry(main, took)
	if main.Target ~= nil and not took then self.Stats.Failures = (self.Stats.Failures or 0) + 1 end
	if not main.K0 then return end
	if not main.Learn then main.K0, main.L0 = nil, nil return end
	local k, l = self.Stats.KilledCost - main.K0, self.Stats.LostCost - main.L0
	local out = k + l > 0 and (0.65 * k / (k + l) + 0.35 * (took and 1 or 0)) or (took and 0.8 or 0.3)
	Gen.Assault:Report(self.Ctx or "assault", tostring(main.Ratio or self.Cfg.AssaultRatio), out, "gen:" .. tostring(self.Name), 1)
	if self.LearnDoctrine then Gen.DoctrineAdapt:Report("doctrine", self.Doctrine, out, "gen:" .. tostring(self.Name), 1) end
	self.Stats.AssaultOut = (self.Stats.AssaultOut or 0) + 1
	main.K0, main.L0 = nil, nil
end

-- Shared with the think phases (sv_general_think.lua).
Gen.Lib = { VS = VS, Mult = Mult, D2 = D2, Behind = Behind, RankByCost = RankByCost, PoolCost = PoolCost }
if not G.PhaseCount and include then include("pb/sv_general_think.lua") end -- hot reload: the think phases load with the general
