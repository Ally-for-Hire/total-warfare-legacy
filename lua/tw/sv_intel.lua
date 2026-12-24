-- Intel: each general's picture of the enemy, in cost units (dev/docs/GENERAL.md).
-- Contacts (enemy AI units, squads and players alike) are known while one of our units, zones or the base can see them,
-- and fade once unseen (fog with decay). No contact is special: what one has cost us (its toll: the cost of ours it
-- killed, halving every TollHalf s) is what makes it a priority (sv_general_think.lua hunts and purchases).
-- The memory core is pure Lua (tests drive it headless); Intel.World is the engine side the commander calls.

TW = TW or {}
TW.Intel = TW.Intel or {}
local Intel = TW.Intel
local max, min, huge = math.max, math.min, math.huge

Intel.Cfg = { Sight = 4500, HalfLife = 60, Forget = 240, ZoneReach = 2.2, OwnReach = 3, Influence = 5000, TollHalf = 120, PlayerFog = true }

local M = {}
M.__index = M

function Intel.New() return setmetatable({ Mem = {}, Tolls = {} }, M) end

--- Books Cost of ours killed by the contact Key (known or not yet seen): its toll, a debt that Pay settles and whose
--- old part fades (half every TollHalf s: confidence in an old grudge).
function M:Toll(key, cost, now)
	local tolls = self.Tolls or {}
	self.Tolls = tolls
	local entry = tolls[key]
	if not entry then entry = { V = 0, T = now } tolls[key] = entry end
	entry.V, entry.T = entry.V * 0.5 ^ ((now - entry.T) / Intel.Cfg.TollHalf) + (cost or 0), now
end
local function TollOf(self, key, now)
	local entry = self.Tolls and self.Tolls[key]
	return entry and entry.V * 0.5 ^ ((now - entry.T) / Intel.Cfg.TollHalf) or 0
end
M.TollOf = TollOf
--- What we made the contact Key pay (our hits and kills on it) comes off its toll, never below 0.
function M:Pay(key, cost, now)
	local entry = self.Tolls and self.Tolls[key]
	if entry then entry.V, entry.T = math.max(TollOf(self, key, now) - (cost or 0), 0), now end
end

--- Records a sighting. Player contacts are re-seen every think, so they never fade.
function M:See(key, cls, cost, pos, now, playerValue, pen)
	local entry = self.Mem[key]
	if not entry then entry = {} self.Mem[key] = entry end
	entry.Cls, entry.Cost, entry.x, entry.y, entry.z, entry.Seen, entry.Player = cls, cost, pos.x, pos.y, pos.z or 0, now, playerValue
	if type(pen) == "number" and pen > (entry.Pen or 0) then entry.Pen = pen end -- the best round this contact was seen to carry
end

--- The best penetration (mm RHA) among the contacts we remember, 0 when none was seen carrying a known round: what our
--- armour has to stop, whether or not it is in sight. Gone with the contact, so a destroyed threat stops being planned for.
function M:BestPen()
	local best = 0
	for _, entry in pairs(self.Mem) do if (entry.Pen or 0) > best then best = entry.Pen end end
	return best
end

--- The contact Key is gone (destroyed, wiped): no memory of it and nothing owed.
function M:Forget(key) self.Mem[key] = nil if self.Tolls then self.Tolls[key] = nil end end

--- Negative information: a remembered contact whose last position we can see now but that was not seen is gone from there.
function M:Sweep(now, observers, sight)
	local sightSqr = (sight or Intel.Cfg.Sight) ^ 2
	for k, entry in pairs(self.Mem) do
		if entry.Seen < now then
			for _, observer in ipairs(observers) do
				local x, y = observer.x - entry.x, observer.y - entry.y
				if x * x + y * y < sightSqr * 0.36 then self.Mem[k] = nil break end -- well inside sight: we would have seen it
			end
		end
	end
end

--- Threat list: seen contacts at full cost, unseen ones halved every HalfLife seconds and dropped after Forget.
function M:Threats(now)
	local out, cfg = {}, Intel.Cfg
	for k, entry in pairs(self.Mem) do
		local age = now - entry.Seen
		if age > cfg.Forget then self.Mem[k] = nil
		else out[#out + 1] = { Key = k, Cls = entry.Cls, Cost = entry.Cost * 0.5 ^ (age / cfg.HalfLife), Pos = entry, Player = entry.Player, Age = age, Toll = TollOf(self, k, now) } end
	end
	for k in pairs(self.Tolls or {}) do if TollOf(self, k, now) < 1 then self.Tolls[k] = nil end end -- faded: bounded memory
	return out
end

--- True when any observer is within sight of the position.
function Intel.Visible(pos, observers, sight)
	local sightSqr = (sight or Intel.Cfg.Sight) ^ 2
	for _, observer in ipairs(observers) do
		local x, y = observer.x - pos.x, observer.y - pos.y
		if x * x + y * y < sightSqr then return true end
	end
	return false
end

--- Fills each zone's Contact (enemy cost on or near it), Enemy (Contact plus what can join the fight soon: cost within
--- Influence is weighted down linearly with distance, so a roaming army a few seconds away counts), EnemyCls (Enemy
--- per class) and ThreatPos. Our own zones look further out (approaches). O(zones x threats), a few hundred numbers.
function Intel.ZoneEstimates(zones, threats)
	local cfg = Intel.Cfg
	local far = cfg.Influence
	for _, z in ipairs(zones) do
		local reach = z.Radius * (z.Owner == 1 and cfg.OwnReach or cfg.ZoneReach)
		local reachSqr, outerSqr, contactSum, enemySum, mix, x, y = reach * reach, (reach + far) ^ 2, 0, 0, {}, 0, 0
		for _, threat in ipairs(threats) do
			local dx, dy = threat.Pos.x - z.Pos.x, threat.Pos.y - z.Pos.y
			local distSqr = dx * dx + dy * dy
			if distSqr < outerSqr then
				local cost = threat.Cost
				if distSqr < reachSqr then contactSum = contactSum + cost else cost = cost * (1 - (math.sqrt(distSqr) - reach) / far) end
				enemySum = enemySum + cost
				mix[threat.Cls] = (mix[threat.Cls] or 0) + cost
				x, y = x + threat.Pos.x * cost, y + threat.Pos.y * cost
			end
		end
		z.Contact, z.Enemy, z.EnemyCls = contactSum, enemySum, mix
		z.ThreatPos = enemySum > 0 and { x = x / enemySum, y = y / enemySum, z = z.Pos.z } or nil
	end
end

-- Engine side ------------------------------------------------------------------------------------------------------

Intel.ByBase = Intel.ByBase or setmetatable({}, { __mode = "k" })
hook.Add("TW_BaseRemoved", "TW_Intel", function(base) Intel.ByBase[base] = nil end)

function Intel.For(base)
	local i = Intel.ByBase[base]
	if not i then i = Intel.New() Intel.ByBase[base] = i end
	return i
end

-- Raw cost of the cheapest enabled library vehicle: player contraptions are priced on the same scale as V.Price.
local Cheapest, CheapestAt = 1, -1
local function CheapestRaw(now)
	if now < CheapestAt then return Cheapest end
	CheapestAt, Cheapest = now + 30, huge
	for _, vehicle in pairs(TW.Vehicles and TW.Vehicles.Library or {}) do
		local price = vehicle.Enabled and ((vehicle.Profile and vehicle.Profile.Cost and vehicle.Profile.Cost > 0 and vehicle.Profile.Cost) or vehicle.MetaCost)
		if price and price > 0 and price < Cheapest then Cheapest = price end
	end
	if Cheapest == huge then Cheapest = 1 end
	return Cheapest
end

local TrOut = {}
local Tr = { output = TrOut }

--- Exact threat profile of a player: on foot, or the contraption they sit in (cost, guns, mass, airborne), weighted by
--- the kills they have made on TW units (proven threat). Re-measured every 5 s; position is always current.
function Intel.PlayerThreat(ply, now)
	local threat = ply.TW_Threat
	if not threat then threat = { Next = 0 } ply.TW_Threat = threat end
	threat.Pos = ply:GetPos()
	if now < threat.Next then return threat end
	threat.Next = now + 5
	local cost, cls = 40, "inf"
	local veh = ply:GetVehicle()
	if IsValid(veh) then
		local mass, cal, guns, racks, raw = TW.Providers.First("Measure", veh)
		mass, cal, guns, racks, raw = mass or 0, cal or 0, guns or 0, racks or 0, raw or 0
		if raw <= 0 then raw = mass / 100 + cal * 3 end -- same fallback as V.Profile
		cost = math.Clamp(100 * raw / CheapestRaw(now), 40, 5000) + racks * 40
		local pos = veh:GetPos()
		Tr.start, Tr.endpos, Tr.mask = pos, pos - Vector(0, 0, 2000), MASK_SOLID_BRUSHONLY
		util.TraceLine(Tr)
		if not TrOut.Hit or pos.z - TrOut.HitPos.z > 350 then threat.AirUntil = now + 30 end
		cls = (threat.AirUntil or 0) > now and "air" or cost >= 400 and "heavy" or (cost >= 200 or cal >= 75) and "armor" or "light"
		threat.Mass, threat.Cal, threat.Guns, threat.Racks = mass, cal, guns, racks
	end
	threat.Cost, threat.Cls = cost * (1 + 0.15 * min(ply.TW_Kills or 0, 6)), cls
	return threat
end

--- Supply points per second of a base: (tw_req_income / 60 + territory) x its own multiplier. The one
--- formula the commander pays with and the general and HUD report.
-- Territory pays (sv_sectors.lua): holding the whole map's worth adds TERRITORY_INCOME a second.
Intel.TERRITORY_INCOME = 25 / 60 -- the rest of a side's economy is its extraction rigs (sv_extract.lua)
function TW.BaseIncome(base)
	local sectors = TW.Sectors
	local gain = sectors and sectors.Total > 0 and Intel.TERRITORY_INCOME * sectors.Share(base) or 0
	-- Forward posts pay nothing here: their supply is carried home by runners (sv_supply.lua), and can be cut.
	return (TW.CV.BaseIncome:GetFloat() / 60 + gain) * base:GetIncomeMult()
end
-- Upkeep (the war eats): everything a side fields costs supply a second while it lives, so a side spends its income
-- keeping its army fed, fuelled and armed, and its treasury fills only in a stalemate where nothing dies or is bought.
-- A vehicle eats a share of its price (fuel, ammunition, spares); a soldier his food and rounds; a creature less; a
-- forward post its garrison's kit. The treasury never goes below zero: a side that cannot pay buys nothing.
Intel.UPKEEP_VEHICLE = 0 -- of the vehicle's price, a second: none, requisition pays only for what is bought
Intel.UPKEEP_SOLDIER, Intel.UPKEEP_CREATURE, Intel.UPKEEP_POST = 0, 0, 0
--- Supply a second Base's army costs to keep: its vehicles, soldiers and creatures, and forward posts.
function TW.BaseUpkeep(base)
	local sum = 0
	local price = TW.Vehicles and TW.Vehicles.Price
	for _, unit in ipairs(TW.Units and TW.Units.ForBase and TW.Units.ForBase(base) or {}) do
		local cost = price and unit.Entry and tonumber(price(unit.Entry)) or 300
		sum = sum + math.Clamp(cost, 0, 5000) * Intel.UPKEEP_VEHICLE
	end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		if squad.Base == base then
			for _, member in ipairs(squad.Members or {}) do
				if IsValid(member) then sum = sum + (member.Arch and Intel.UPKEEP_CREATURE or Intel.UPKEEP_SOLDIER) end
			end
		end
	end
	for _, post in ipairs(TW.Expand and TW.Expand.Posts or {}) do if post.Owner == base then sum = sum + Intel.UPKEEP_POST end end
	return sum
end
local Income = TW.BaseIncome

--- Builds the general's world picture for one base. Mine = that base's vehicle units, Roles = classes it can buy.
-- Pings (sv_escort.lua tw_ping): a player of a side marks a zone; for PING_FOR s that side's general values it PING_VALUE
-- times as much (Gain scales with Value in General:Utility), so it pushes for it when the trade is worth it, not blindly.
Intel.PING_VALUE, Intel.PING_FOR = 2.5, 120
-- A region under an announced assault (sv_assault.lua) is worth TW.Assault.VALUE to every general while it lasts (the
-- hot zone's x2: sim x2 kept trades and zones, x3 cost zones; dev/docs/GENERAL.md).
local function AssaultValue(z) return TW.Assault and TW.Assault.Value(z) or 1 end
-- Commander marks: each side holds one mark per zone (push = PING_VALUE, ignore = IGNORE_VALUE), side by side; the
-- side's objective (PingedZone) is its latest push.
Intel.IGNORE_VALUE = 0.25
Intel.Marks = Intel.Marks or setmetatable({}, { __mode = "k" })
Intel.Pings = Intel.Pings or setmetatable({}, { __mode = "k" })
function Intel.Ping(base, zone, now, value)
	value = value or Intel.PING_VALUE
	local marks = Intel.Marks[base]
	if not marks then marks = setmetatable({}, { __mode = "k" }) Intel.Marks[base] = marks end
	marks[zone] = { Value = value, Until = now + Intel.PING_FOR }
	local prevPing = Intel.Pings[base]
	if value > 1 then Intel.Pings[base] = { Zone = zone, Until = now + Intel.PING_FOR }
	elseif prevPing and prevPing.Zone == zone then Intel.Pings[base] = nil end
end
function Intel.MarkValue(base, zone, now)
	local marks = Intel.Marks[base]
	local mark = marks and marks[zone]
	return mark and now < mark.Until and mark.Value or 1
end
function Intel.PingedZone(base, now)
	local ping = Intel.Pings[base]
	if ping and now < ping.Until and IsValid(ping.Zone) then return ping.Zone end
end

-- Forward depots (sv_resupply.lua R.Rearmed): an enemy side that has the rearming unit in sight (seen within
-- DEPOT_SEEN_S) marks that zone, and its general values it DEPOT_VALUE times as much for DEPOT_FOR s.
Intel.DEPOT_VALUE, Intel.DEPOT_FOR, Intel.DEPOT_SEEN_S = 1.8, 120, 15
Intel.DepotMarks = Intel.DepotMarks or setmetatable({}, { __mode = "k" })
function Intel.MarkDepot(unit, zone, now, bases)
	local heard = {}
	for _, base in ipairs(bases) do
		local mem = base ~= unit.Base and TW.BasesHostile(base, unit.Base) and Intel.ByBase[base]
		local entry = mem and mem.Mem[unit.Id]
		if entry and now - entry.Seen <= Intel.DEPOT_SEEN_S then
			local marks = Intel.DepotMarks[base]
			if not marks then marks = setmetatable({}, { __mode = "k" }) Intel.DepotMarks[base] = marks end
			marks[zone] = now + Intel.DEPOT_FOR
			heard[base] = true
		end
	end
	return heard
end
function Intel.DepotValue(base, zone, now)
	local marks = Intel.DepotMarks[base]
	local markedUntil = marks and marks[zone]
	return markedUntil and now < markedUntil and Intel.DEPOT_VALUE or 1
end

function Intel.World(base, mine, roles)
	local memory, now, inf = Intel.For(base), CurTime(), TW.Infantry
	local home = base:GetPos()
	local obs, units, zones = { home }, {}, {}
	for _, u in ipairs(mine) do
		if u.Alive and u.Pos then
			obs[#obs + 1] = u.Pos
			units[#units + 1] = { Id = u.Id, Cost = u.Price or 100, Class = u.Role, Pos = u.Pos, Ref = u,
				Busy = not u.Activated or u.WingPly ~= nil or u.Errand ~= nil or (u.Order and u.Order.Type == "retreat") or nil }
		end
	end
	local squadCost = inf and inf.Price and inf.Price() or 45
	local army = TW.Army and base.TWState and base.TWState.Army and TW.Army -- the squads are the general's (sv_army.lua)
	local scale = army and army.Scale() or 1
	for _, sq in ipairs(inf and inf.ForBase(base) or {}) do
		if sq.Pos then
			obs[#obs + 1] = sq.Pos
			units[#units + 1] = army and army.Free(sq, now) and army.Unit(sq, scale) or { Id = "s" .. sq.Id, Cost = squadCost * scale, Class = "INF", Pos = sq.Pos, Fixed = true }
		end
	end
	-- Objectives: the regions of the territory (sv_regions.lua), each aimed at the cell this side takes next and weighted by
	-- its worth.
	local regions = TW.Regions
	for _, zone in ipairs(regions and regions.All() or {}) do
		local owner = zone:GetOwnerBase()
		local side = not IsValid(owner) and 0 or TW.BasesHostile(owner, base) and -1 or 1
		if side == 1 then obs[#obs + 1] = zone:GetPos() end
		zones[#zones + 1] = { Id = zone.Id, Ent = zone, Name = zone:GetName(), Pos = zone:AimFor(base), Radius = zone:GetRadius(), Owner = side,
			Value = regions.Weight(zone) * Intel.MarkValue(base, zone, now) * Intel.DepotValue(base, zone, now) * AssaultValue(zone)
				* (TW.Attention and TW.Attention.Weight and TW.Attention.Weight(zone:GetPos()) or 1)
				* (TW.Flow and TW.Flow.Bias and TW.Flow.Bias(zone:GetPos(), "zone") or 1) }
	end

	for _, u in ipairs(TW.Units.All()) do
		if u.Alive and u.Pos and TW.BasesHostile(u.Base, base) and Intel.Visible(u.Pos, obs) then
			memory:See(u.Id, TW.General.ThreatClass(u.Role, u.Price), u.Price or 100, u.Pos, now, nil, TW.Matchup and TW.Matchup.Pen(u, now) or nil)
		end
	end
	memory.PenSeen = memory:BestPen() -- the field the economy reads (TW.Intel.For(base).PenSeen)
	for _, sq in ipairs(inf and inf.All() or {}) do
		if sq.Pos and TW.BasesHostile(sq.Base, base) and Intel.Visible(sq.Pos, obs) then
			memory:See("s" .. sq.Id, "inf", squadCost * #sq.Members / max(TW.CV.SquadSize:GetInt(), 1), sq.Pos, now)
		end
	end
	for _, ply in ipairs(player.GetAll()) do
		if ply:Alive() and TW.PlayerHostileTo(ply, base) then
			local threat = Intel.PlayerThreat(ply, now)
			if not Intel.Cfg.PlayerFog or Intel.Visible(threat.Pos, obs) then memory:See("p" .. ply:UserID(), threat.Cls, threat.Cost, threat.Pos, now, true) end
		end
	end
	memory:Sweep(now, obs)
	local threats = memory:Threats(now)
	if army then for _, threat in ipairs(threats) do threat.Cost, threat.Toll = threat.Cost * scale, threat.Toll * scale end end
	Intel.ZoneEstimates(zones, threats)
	local foes, foeR = {}, {} -- enemy bases are fixed, visible structures: every general knows where they are and how big
	for _, b in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		if b ~= base and TW.BasesHostile(b, base) and (not TW.Camp or TW.Camp.Known(b, base)) then foes[#foes + 1], foeR[#foes + 1] = b:GetPos(), b:GetExclusion() end -- but a hidden camp (sv_camp.lua)
	end
	-- At the cap: the commander buys nothing more (TW.Quota.AtCap, the same check it buys through), so waiting will not
	-- strengthen the army. The base's unit count is the commander's own: live vehicles plus pending purchases.
	local atCap = false
	if TW.Quota and base.GetUnitCount and base.GetMaxUnits then atCap = TW.Quota.AtCap(base, base:GetUnitCount()) end
	local vn = TW.VNav
	local world = { Now = now, Home = home, Zones = zones, Units = units, Threats = threats, Roles = roles, Income = Income(base), Foes = foes, FoeR = foeR,
		Supply = base.GetPoints and base:GetPoints() or nil, Mix = TW.Doctrine and TW.Doctrine.Of(base).Mix or nil, -- the doctrine's army mix
		AtCap = atCap, Geo = vn and vn.Ready and vn.RoomyFrac and vn.RoomyFrac() or nil,
		Frontier = TW.Sectors and TW.Sectors.FrontierSpots and TW.Sectors.FrontierSpots(base) or nil, -- sv_sectors.lua
		Call = TW.Signal and function(pos) return TW.Signal.Value("Call", pos, base, now) end or nil } -- how loud the war is there (sv_signal.lua)
	if army then army.Brief(base, world, obs, now, scale) end
	return world
end

-- A dead unit leaves every memory at once (its killer's side saw it die). The death also teaches the counter table
-- (killer class did well against the victim's, the victim's did badly against the killer's) and books the exchange,
-- in cost units, for both generals. A TW unit killed by a player credits that player (proven-threat weighting).
local function GenOf(base) return IsValid(base) and base.TWState and base.TWState.General end
--- A loss to a killer of class Cls, for the general's open attempt (G:NoteLoss): anti-tank teams count as "at".
local function Noted(gen, cls, cost) if gen and gen.NoteLoss then gen:NoteLoss(cls, cost) end end
local function SquadCls(sq) return sq.Role == "at" and "at" or "inf" end
--- The victim's side books Cost on the killer's contact key (the keys Intel.World sees contacts under).
local function Tolled(victimBase, key, cost)
	if key ~= nil and IsValid(victimBase) then Intel.For(victimBase):Toll(key, cost, CurTime()) end
end

local F, LOSS_R = TW.Field, 500
--- The victim's side remembers what it lost at Pos (field channel "loss:<base>", price / 100).
--- A health drop of a vehicle books its cost against whoever hit it last (LastBy: a unit id, "s"..squad or "p"..player);
--- Tolled sums it so the kill books only the rest and a vehicle's toll never passes its price.
function Intel.Hurt(u, cost)
	if u.LastBy == nil or not IsValid(u.Base) or cost <= 0 then return end
	cost = math.min(cost, (u.Price or 100) - (u.Tolled or 0))
	if cost <= 0 then return end
	u.Tolled = (u.Tolled or 0) + cost
	Tolled(u.Base, u.LastBy, cost)
	if IsValid(u.LastByBase) then Intel.For(u.LastByBase):Pay(u.Id, cost, CurTime()) end -- the hitter's side was paid
end

local function Lost(base, pos, cost) if IsValid(base) and pos then F.Deposit(F.LossOf(base), pos.x, pos.y, cost / F.COST, LOSS_R, CurTime()) end end

function Intel.UnitDied(u, killer)
	for _, memory in pairs(Intel.ByBase) do memory:Forget(u.Id) end
	local gen = TW.General
	if not gen or not u.Role then return end
	local cost, cls = u.Price or 100, gen.ThreatClass(u.Role, u.Price)
	local mine = GenOf(u.Base)
	if mine then mine.Stats.LostCost = mine.Stats.LostCost + cost end
	Lost(u.Base, u.Pos, cost)
	local rest = math.max(cost - (u.Tolled or 0), 0)
	if killer and killer.Role then
		local theirs = GenOf(killer.Base)
		if theirs then theirs.Stats.KilledCost = theirs.Stats.KilledCost + cost end
		killer.KilledCost = (killer.KilledCost or 0) + cost -- the purchase's own record (sv_commander.lua Cmd.PurchaseOutcome)
		Noted(mine, gen.ThreatClass(killer.Role, killer.Price), cost)
		Tolled(u.Base, killer.Id, rest)
		gen.Learn(killer.Role, killer.Price, gen.ThreatClass(killer.Role, killer.Price), u.Role, cost, cls, "unit:" .. tostring(killer.Id))
		return
	end
	-- No TW vehicle killed it: whoever hit it last (LastBy) is credited, a squad or a player, however long ago.
	local by, sq = u.LastBy, u.LastSquad
	if sq and by == "s" .. tostring(sq.Id) then
		Noted(mine, SquadCls(sq), cost)
		Tolled(u.Base, "s" .. tostring(sq.Id), rest)
		local theirs = GenOf(sq.Base)
		if theirs then theirs.Stats.KilledCost = theirs.Stats.KilledCost + cost end
		gen.Learn("INF", sq.Price or 45, "inf", u.Role, cost, cls, "squad:" .. tostring(sq.Id))
		return
	end
	local ply = u.LastPly
	if IsValid(ply) and by == "p" .. ply:UserID() then
		ply.TW_Kills = (ply.TW_Kills or 0) + 1
		local threat = ply.TW_Threat
		Noted(mine, threat and threat.Cls or "inf", cost)
		Tolled(u.Base, "p" .. ply:UserID(), rest)
		gen.Learn(nil, threat and threat.Cost or 40, threat and threat.Cls or "inf", u.Role, cost, cls, "ply:" .. tostring(ply:UserID()))
	end
end
hook.Add("TW_UnitDied", "TW_Intel", function(u, killer) Intel.UnitDied(u, killer) end)

--- A TW soldier died: its side books one soldier's cost lost, the killer's side (a TW vehicle or squad) books it
--- killed, and the counter table learns the killer's class against infantry ("INF" for soldiers).
function Intel.SoldierDied(npc, attacker, inflictor)
	local sq, gen = npc.TW_Squad, TW.General
	if not (sq and gen) then return end
	local cost = TW.Infantry.SoldierCost(sq)
	sq.LastLoss = CurTime()
	local mine = GenOf(sq.Base)
	if mine then mine.Stats.LostCost = mine.Stats.LostCost + cost end
	if IsValid(npc) then Lost(sq.Base, npc:GetPos(), cost) end
	local unit = (IsValid(attacker) and attacker.TW_Unit) or (IsValid(inflictor) and inflictor.TW_Unit)
	local killerSquad = not unit and (TW.Infantry.SquadOf(attacker) or TW.Infantry.SquadOf(inflictor)) or nil
	local kBase = unit and unit.Base or killerSquad and killerSquad.Base
	if kBase == sq.Base then return end -- its own side's fire: no lesson, no kill
	if unit and unit.Role then Noted(mine, gen.ThreatClass(unit.Role, unit.Price), cost) Tolled(sq.Base, unit.Id, cost)
	elseif killerSquad then Noted(mine, SquadCls(killerSquad), cost) Tolled(sq.Base, "s" .. tostring(killerSquad.Id), cost)
	elseif IsValid(attacker) and attacker.IsPlayer and attacker:IsPlayer() then
		local threat = attacker.TW_Threat
		Noted(mine, threat and threat.Cls or "inf", cost)
		Tolled(sq.Base, "p" .. attacker:UserID(), cost)
	end
	local theirs = kBase and GenOf(kBase)
	if theirs then theirs.Stats.KilledCost = theirs.Stats.KilledCost + cost end
	if unit then unit.KilledCost = (unit.KilledCost or 0) + cost end
	if IsValid(kBase) then Intel.For(kBase):Pay("s" .. tostring(sq.Id), cost, CurTime()) end
	if unit and unit.Role then
		gen.Learn(unit.Role, unit.Price, gen.ThreatClass(unit.Role, unit.Price), "INF", cost, "inf", "unit:" .. tostring(unit.Id))
	elseif killerSquad then
		gen.Learn("INF", killerSquad.Price or 45, "inf", "INF", cost, "inf", "squad:" .. tostring(killerSquad.Id))
	end
end
hook.Add("TW_NPCKilled", "TW_Intel", function(npc, attacker, inflictor) Intel.SoldierDied(npc, attacker, inflictor) end)
hook.Add("TW_SquadWiped", "TW_Intel", function(squad) for _, i in pairs(Intel.ByBase) do i:Forget("s" .. tostring(squad.Id)) end end)

-- A TW unit that kills a player: its class answered that player's class (players are priced like vehicles).
hook.Add("PlayerDeath", "TW_Intel", function(ply, inflictor, attacker)
	local killer = (IsValid(inflictor) and inflictor.TW_Unit) or (IsValid(attacker) and attacker.TW_Unit)
	if not killer or not killer.Role or not TW.General then return end
	local threat = ply.TW_Threat
	local theirs = GenOf(killer.Base)
	if theirs then theirs.Stats.KilledCost = theirs.Stats.KilledCost + (threat and threat.Cost or 40) end
	killer.KilledCost = (killer.KilledCost or 0) + (threat and threat.Cost or 40)
	if IsValid(killer.Base) then Intel.For(killer.Base):Pay("p" .. ply:UserID(), threat and threat.Cost or 40, CurTime()) end
	TW.General.Learn(killer.Role, killer.Price, TW.General.ThreatClass(killer.Role, killer.Price), nil, threat and threat.Cost or 40, threat and threat.Cls or "inf", "unit:" .. tostring(killer.Id))
end)
