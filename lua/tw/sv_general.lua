-- The general: one faction's strategy layer (dev/docs/GENERAL.md). Pure Lua, no engine calls (Gen.Wish reaches TW.Know and TW.Place only when they exist), so two generals can fight
-- headless in dev/tests/run_tests.lua. Each Think reads a world picture in cost units (built by sv_intel.lua) and returns
-- orders for its units, what to buy next and a plan label. Every choice is scored as expected value per cost risked.

TW = TW or {}
TW.General = TW.General or {}
local Gen = TW.General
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
-- A faction's doctrine profile (sh_doctrine.lua, field General) fixes its general's; a profile without one, like
-- standard, leaves the general to draw. A faction doctrine that is itself a general doctrine name is used as it is.
-- Vehicle taste (ARSENAL.md stage 0): weights over a vehicle's measured features (PW kW/t, Caliber mm, MuzzleVel, Cost),
-- each judged against the best of the vehicles on offer. Positive likes more, negative likes less. Standard has none.
Gen.Taste = {
	raider = { PW = 1, Cost = -1 },
	hunter = { Caliber = 1, MuzzleVel = 0.5 },
	prober = { Cost = -1 },
}
Gen.TASTE_SWING = 0.4 -- the furthest taste moves a purchase prior: x0.6 to x1.4
--- How much Taste likes a vehicle with Features (name -> number; a missing feature is neutral), against Maxes (name ->
--- the largest value among the vehicles on offer). Returns a multiplier in 1 +- TASTE_SWING. Pure.
function Gen.TasteScore(taste, features, maxes)
	local sum, weight = 0, 0
	for name, w in pairs(taste) do
		local value, top = features[name], maxes[name]
		if value and top and top > 0 then sum = sum + w * (2 * value / top - 1) end
		weight = weight + math.abs(w)
	end
	if weight == 0 then return 1 end
	return 1 + Gen.TASTE_SWING * math.Clamp(sum / weight, -1, 1)
end

-- What players are told when a general takes the field (sv_commander.lua).
Gen.DoctrineText = {
	standard = "fights by the book",
	raider = "raids: fast, cheap vehicles snatching empty zones",
	hunter = "hunts with big, fast-firing guns: lone vehicles and soldiers will be chased down",
	prober = "probes with many cheap vehicles: expect even well-held zones to be tested",
}
for _, doctrine in pairs(Gen.Doctrines) do setmetatable(doctrine, { __index = Gen.Cfg }) end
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
Gen.Counter = Gen.Counter or TW.Adapt.New({ Name = "counter", Decay = 0.97 })
-- Assault threshold, learned per map (the adapt file is per map): outcome = cost exchange of the assault plus whether it
-- took the objective. A dense city wants a different margin than an open field.
Gen.Assault = Gen.Assault or TW.Adapt.New({ Name = "assault ratio", Decay = 0.9 })
TW.Adapt.PersistSelector("Counter", function() return Gen.Counter end) -- threat -> counter table
TW.Adapt.PersistSelector("Assault", function() return Gen.Assault end) -- assault threshold
-- Doctrine record, per map: a drawn general's assault outcomes, so the draw leans to what has worked on this map.
Gen.DoctrineAdapt = Gen.DoctrineAdapt or TW.Adapt.New({ Name = "doctrine", Decay = 0.95 })
TW.Adapt.PersistSelector("Doctrine", function() return Gen.DoctrineAdapt end)
local VS = {}
for _, C in ipairs(Gen.Classes) do VS[C] = "vs:" .. C end

--- True when Pos lies inside a hostile base's radius (w.Foes / w.FoeR). No hunt goes there: chasing a unit back into
--- its base is spawn camping.
function Gen.InFoeBase(w, pos)
	local foes, radii = w.Foes, w.FoeR
	if not (foes and pos) then return false end
	for i, base in ipairs(foes) do
		local radius = radii and radii[i] or 2500
		local dx, dy = pos.x - base.x, pos.y - base.y
		if dx * dx + dy * dy < radius * radius then return true end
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
	local mass = DUG_MASS[role]
	if not mass then return 1 end
	return 1 + mass * min(1, max(0, (enemy or 0) / (dugIn or Gen.DUG_IN)))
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
	local geoMults = GEO_MULT[geo]
	local mult = geoMults and geoMults[force] or 1
	local load = 1 - min(1, max(0, scale or 1))
	return mult * (force == "INF" and 1 + LAG_INF * load or 1 - LAG_VEH * load)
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
	local weight = max(0.2, min(1, (victimCost or 1) / max(killerCost or 1, 1)))
	if killerRole and VS[victimCls] then Gen.Counter:Report(VS[victimCls], killerRole, 1, src, weight) end
	if victimRole and VS[killerCls] then Gen.Counter:Report(VS[killerCls], victimRole, 0, src, weight) end
end

-- Effectiveness multiplier of a class against a zone's enemy mix (1 = even).
local function Mult(role, mix, total)
	if total <= 0 then return 1 end
	local sum = 0
	for cls, cost in pairs(mix) do sum = sum + cost * Gen.Eff(role, cls) end
	return max(0.1, min(2, sum / total / 0.5))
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

--- Switches the general to doctrine Name (its side's stance changed, sh_doctrine.lua D.Think); unknown: standard.
function G:SetDoctrine(name)
	self.Doctrine = Gen.Doctrines[name] and name or "standard"
	setmetatable(self.Cfg, { __index = Gen.Doctrines[self.Doctrine] })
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
function G:Order(out, u, typeValue, zone, center, spread, task, tol)
	local real = u.Ref or u -- the general's unit is an intel view; its Ref is the vehicle or soldier that holds the order
	-- Units on an errand or in a wing are not ordered by the commander (sv_commander.lua): nothing to send them, no slot.
	if not TW.Units.Commandable(real) then return end
	-- Empty or broken and on its way to be fixed (Unit:SlowRetreat): a new order would turn it round again.
	if real.Order and real.Order.Type == "retreat" then return end
	-- Artillery never takes ground: told to, it holds SupportD short of the place on the home side and fires onto it.
	if u.Class == "SPG" and zone and (typeValue == "capture" or typeValue == "attack") then
		local from = self.Rear or u.Pos
		local dx, dy = from.x - zone.Pos.x, from.y - zone.Pos.y
		local len = max(sqrt(dx * dx + dy * dy), 1)
		local scale = min(self.Cfg.SupportD, len) / len
		center = { x = zone.Pos.x + dx * scale, y = zone.Pos.y + dy * scale, z = zone.Pos.z }
		typeValue, spread, task = "hold", 300, "support"
	end
	if not self.Slot[u.Id] then self.NextSlot = self.NextSlot + 1 self.Slot[u.Id] = self.NextSlot end
	local slot = self.Slot[u.Id]
	local angle = slot * 2.39996 -- golden angle on a slot that never changes: members spread instead of stacking
	local x, y = center.x + math.cos(angle) * spread, center.y + math.sin(angle) * spread
	local last, zId = self.Last[u.Id], zone and zone.Id -- zone tables are rebuilt every think: compare ids
	local held = real.Order and real.Order.Type == typeValue and real.Order.Zone == (zone and zone.Ent) and real.Order.Task == task
	if held and last and last.Type == typeValue and last.Zone == zId and last.Task == task and (last.X - x) ^ 2 + (last.Y - y) ^ 2 < (tol or self.Cfg.MoveTol) ^ 2 then return end
	self.Last[u.Id] = { Type = typeValue, Zone = zId, X = x, Y = y, Task = task }
	self.Stats.Orders = self.Stats.Orders + 1
	out[#out + 1] = { Unit = u, Type = typeValue, Zone = zone, X = x, Y = y, Z = center.z or 0, Task = task }
end

--- Formation slot K of N (Cfg.Formations): "line" is a line abreast across Dir centred on C; "wedge" puts slot 1 at C
--- and pairs 2/3, 4/5, ... in widening rows behind it. Dir is a unit vector (Dx, Dy) toward the enemy. Returns x, y.
function Gen.Slot(kind, cx, cy, dx, dy, slot, count, spacing)
	local px, py = -dy, dx
	if kind == "line" then
		local offset = (slot - (count + 1) / 2) * spacing
		return cx + px * offset, cy + py * offset
	end
	local row = math.floor(slot / 2)
	local side = slot % 2 == 0 and -1 or 1
	return cx - dx * row * spacing + px * side * row * spacing, cy - dy * row * spacing + py * side * row * spacing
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

--- What holding ground Z is worth to a side in cost units (requisition points): its worth, scaled up on the front and by
--- who holds it (Owner -1 enemy, 1 ours). The enemy cost standing on it is not in this number: killing it is the hurt
--- term every body already weighs, and it grows with what the enemy fields (armoured vehicles cost thousands), which would
--- push the place value to its clamp. The general's utility and the place value heaven writes (Gen.Wish) both read it. Pure.
function Gen.Stake(cfg, z)
	return cfg.ZoneWorth * (z.Value or 1) * (z.Front and 1 + cfg.FrontierBonus or 1) * (z.Owner == -1 and 1.6 or z.Owner == 1 and 1.3 or 1)
end

-- Heaven's wishes (dev/docs/BUILD_PLAN.md section 4, "Heaven and earth"): what the generals and the war plan want, written
-- as place value by time (sv_place.lua) beside the orders they already give. Each writer (a general, a war plan) hands
-- over ALL its rows each time it thinks; a side's rows are cleared and rewritten from every writer's current list, so
-- one writer's rewrite never erases another's and nothing old lingers. Rows that ended are dropped and pruned here.
-- Nothing in this block moves a body, and every call is safe with TW.Place or TW.Know missing or not ready (they are
-- engine-side files, and a timer that throws is removed for good).
Gen.Wish = Gen.Wish or {}
local Wish = Gen.Wish
Wish.Of = Wish.Of or {} -- [side] = { [writer] = { { Cell, V, From, To }, ... } }

local function Num(v) return type(v) == "number" and v == v and v ~= huge and v ~= -huge end

--- The map cell under Pos ({x, y, z} or a Vector), or nil (no Know, no map yet, or no cell there).
function Wish.Cell(pos)
	local know = TW.Know
	if not (pos and know and know.CellAt) then return nil end
	local x, y, z = pos.x, pos.y, pos.z or 0
	if not (Num(x) and Num(y) and Num(z)) then return nil end
	return know.CellAt(x, y, z)
end

--- Appends a row "Value points at Pos over [From, To)" to Rows when the place has a cell and the numbers are sound.
function Wish.Row(rows, pos, value, from, to)
	if not (Num(value) and value > 0 and Num(from) and Num(to) and to > from) then return end
	local cell = Wish.Cell(pos)
	if cell then rows[#rows + 1] = { Cell = cell, V = value, From = from, To = to } end
end

--- Replaces everything Writer wrote for Side with Rows (nil or empty: it wants nothing now), rewrites the side from
--- every writer's rows that have not ended at Now, and prunes the rows that have.
function Wish.Set(side, writer, rows, now)
	local place = TW.Place
	if not (place and type(side) == "string" and side ~= "" and writer ~= nil and Num(now)) then return end
	local mine = Wish.Of[side]
	if not mine then
		if not (rows and #rows > 0) then return end
		mine = {}
		Wish.Of[side] = mine
	end
	mine[writer] = rows and #rows > 0 and rows or nil
	place.Clear(side)
	for who, list in pairs(mine) do
		local keep = {}
		for _, r in ipairs(list) do
			if r.To > now then
				keep[#keep + 1] = r
				place.Write(side, r.Cell, r.V, r.From, r.To)
			end
		end
		mine[who] = #keep > 0 and keep or nil
	end
	if next(mine) == nil then Wish.Of[side] = nil end
	place.Prune(now)
end

-- Expected net value (gain minus expected losses, in cost units) of the main body taking (or, for our own zone,
-- holding) Z with up to F of offensive force, discounted by the wait to gather enough and by travel. Absolute, not per
-- cost: the whole main body moves, so small grabs are left to pressure units and big trades are judged by what they net.
Gen.AIM = 1.5
function G:Utility(z, force, w, mz)
	local cfg = self.Cfg
	local enemyCost = z.Enemy / max(mz, 0.1) -- enemy strength in our cost units, after how well our mix answers its mix
	local need = max(cfg.MinCost, enemyCost * (self.Ratio or cfg.AssaultRatio))
	local commit = max(need, min(force, need * 1.5))
	local ratio = commit / max(enemyCost, 1)
	local winChance = ratio * ratio / (1 + ratio * ratio)
	local lossWin = ratio > 1 and commit * (1 - sqrt(1 - 1 / (ratio * ratio))) or commit -- Lanchester square: winner's losses
	local gain = winChance * (Gen.Stake(cfg, z) + z.Enemy * (z.KillWorth or cfg.KillWorth))
	local aim = self.WarAim or self.PactAim -- a declared offensive (sv_nemesis_tactics.lua, else sv_warplan.lua): ground toward it is worth more
	if aim then gain = gain * (1 + Gen.AIM / (1 + sqrt(D2(aim, z.Pos)) / cfg.DistScale)) end
	local loss = winChance * lossWin + (1 - winChance) * 0.5 * commit
	local field, zx, zy = TW.Field, z.Pos.x, z.Pos.y
	-- What this ground already cost the side (its loss field, in cost units) is expected again.
	if self.LossCh then loss = loss + field.At(self.LossCh, zx, zy, self.Now) * field.COST end
	local wait = max(0, need - force) / max(w.Income or 1, 0.5)
	local travel = sqrt(D2(w.Home, z.Pos)) / cfg.DistScale * (1 + field.At("stuck", zx, zy, self.Now))
	return (gain - loss) / (1 + wait / cfg.Patience) / (1 + travel), need, enemyCost
end

-- Enemy cost that can reach point P soon: full inside Near, fading linearly to zero Far beyond it (same kernel as intel).
function G:ThreatAt(w, point)
	local near, far, sum = self.Cfg.SafeNear, self.Cfg.SafeFar, 0
	for _, threat in ipairs(w.Threats or {}) do
		local dist = sqrt(D2(threat.Pos, point))
		if dist < near + far then sum = sum + threat.Cost * min(1, 1 - (dist - near) / far) end
	end
	return sum
end

-- A point behind our zone Z (toward home), so a staged group does not sit on the zone the enemy is driving for.
local function Behind(z, home)
	local dx, dy = home.x - z.Pos.x, home.y - z.Pos.y
	local dist = sqrt(dx * dx + dy * dy)
	local frac = dist > 1 and min(z.Radius * 1.5, dist) / dist or 0
	return { x = z.Pos.x + dx * frac, y = z.Pos.y + dy * frac, z = z.Pos.z }
end

-- Staging point: behind our zone nearest the target (not on top of it) where the enemy that could reach it is under
-- half our group (Cost), else 55 % of the way from home, else home itself.
function G:RallyFor(target, w, cost)
	local best, bestDistSqr, safe = nil, huge, max(cost or 0, 1) * 0.5
	for _, z in ipairs(w.Zones) do
		if z.Owner == 1 and (z.Contact or z.Enemy) <= 0 then
			local distSqr = D2(z.Pos, target.Pos)
			if distSqr < bestDistSqr and distSqr > self.Cfg.RallyMin ^ 2 and self:ThreatAt(w, Behind(z, w.Home)) <= safe then best, bestDistSqr = z, distSqr end
		end
	end
	if best then return Behind(best, w.Home), best end
	local home = w.Home
	local point = { x = home.x + (target.Pos.x - home.x) * 0.55, y = home.y + (target.Pos.y - home.y) * 0.55, z = home.z + ((target.Pos.z or 0) - (home.z or 0)) * 0.55 }
	if self:ThreatAt(w, point) <= safe then return point, nil end
	return home, nil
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
	local brain = TW.Brain
	if not (brain and brain.New) or self.Cfg.Brain == false then return end
	if not self.Brain then self.Brain = brain.New("general", FORCE_TOOLS, Gen.Remedies) end
	if self.Try and not self.Try.Result then self.Try:Abort() end
	local allowed, exclude = {}, {}
	for _, role in ipairs(roles or {}) do allowed[role] = true end
	for tool in pairs(FORCE_TOOLS) do if not allowed[tool] then exclude[tool] = true end end
	local geo, scale = Gen.Geo(w and w.Geo), w and w.Lag or 1
	local priors = {}
	for tool in pairs(FORCE_TOOLS) do
		priors[tool] = min(0.95, (cls and Gen.Seed[cls] and Gen.Eff(tool, cls) or 0.5) * Gen.ContextMult(tool, geo, scale))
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
		local killed = main.K0 and self.Stats.KilledCost - main.K0 or 0
		local lost = main.L0 and self.Stats.LostCost - main.L0 or 0
		if lost > Gen.COSTLY * killed + Gen.COSTLY_FLOOR then try:Fail(now, "costly") else try:Finish("done", now) end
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
	local killed, lost = self.Stats.KilledCost - main.K0, self.Stats.LostCost - main.L0
	local outcome = killed + lost > 0 and (0.65 * killed / (killed + lost) + 0.35 * (took and 1 or 0)) or (took and 0.8 or 0.3)
	Gen.Assault:Report(self.Ctx or "assault", tostring(main.Ratio or self.Cfg.AssaultRatio), outcome, "gen:" .. tostring(self.Name), 1)
	if self.LearnDoctrine then Gen.DoctrineAdapt:Report("doctrine", self.Doctrine, outcome, "gen:" .. tostring(self.Name), 1) end
	self.Stats.AssaultOut = (self.Stats.AssaultOut or 0) + 1
	main.K0, main.L0 = nil, nil
end

-- Shared with the think phases (sv_general_think.lua).
Gen.Lib = { VS = VS, Mult = Mult, D2 = D2, Behind = Behind, RankByCost = RankByCost, PoolCost = PoolCost }
if not G.PhaseCount and include then include("tw/sv_general_think.lua") end -- hot reload: the think phases load with the general
