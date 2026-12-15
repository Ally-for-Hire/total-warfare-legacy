-- The seed colony's ledger (dev/docs/COLONY.md): a Settlement is an actor owned by a tw_base. People are a count,
-- beds come from finished kits, one build at a time follows the founding Ladder, and every spend goes through
-- Colony.Spend (the reserve rule; unit 3's auction replaces only its body). Pure Lua: time and chance are passed in,
-- so the ledger runs the same with no entities at all.
TW = TW or {}
local C = TW.Colony or {}
TW.Colony = C

-- Tunable starting values (COLONY.md sections 1, 5, 7), not measurements.
C.PEOPLE, C.RADIUS = 4, 1536
C.STRUCTURES_MAX, C.SETTLEMENTS_MAX, C.CREW_MAX = 12, 3, 3
C.BIRTH_BASE, C.BIRTH_SPREAD = 300, 600
C.BUILD_RATE = 2 -- points of work a second
C.CARRIERS, C.LOAD, C.TRIP_MAX = 2, 5, 600 -- trips at once, points a trip carries, longest trip (s)
C.CARRY_SPEED = 100 -- units a second a carrier walks
C.FOUND_FLOOR = 0.35 -- a best site scoring under this (or none) means the settlement is cramped: it expands
C.FOUNDING = { "hq", "house", "depot", "workshop" }
C.TIER_EVERY = 4 -- finished buildings per tier (TW.Kits tiers: 0 camp, 1 outpost, 2 base): the founding four are the camp

C.All = C.All or {}
C.NextId = C.NextId or 0

local function Finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

--- A new settlement of Side centred at (X, Y, Z) facing Yaw (the base's; default 0), registered; nil for no side or a
--- non-finite point.
function C.New(side, x, y, z, yaw)
	if side == nil or not (Finite(x) and Finite(y) and Finite(z)) then return nil end
	C.NextId = C.NextId + 1
	local s = { Id = C.NextId, Side = side, X = x, Y = y, Z = z, Yaw = Finite(yaw) and yaw or 0, Radius = C.RADIUS,
		People = C.PEOPLE, Beds = 0,
		Works = {}, Build = nil, Stock = 0, Roads = {}, Links = {}, Trips = {}, NextBirth = nil }
	C.All[#C.All + 1] = s
	return s
end

--- The first settlement Side owns, or nil.
function C.Of(side)
	for _, s in ipairs(C.All) do if s.Side == side then return s end end
end

--- How many settlements Side owns.
function C.Count(side)
	local n = 0
	for _, s in ipairs(C.All) do if s.Side == side then n = n + 1 end end
	return n
end

--- Side's first settlement at (X, Y, Z) facing Yaw, or nil when it has one already (the cap is per side).
function C.Found(side, x, y, z, yaw)
	if C.Of(side) then return nil end
	return C.New(side, x, y, z, yaw)
end

--- Drops S from the registry (its entities are the run tick's to remove).
function C.Remove(s)
	for i = #C.All, 1, -1 do if C.All[i] == s then table.remove(C.All, i) end end
end

--- The kind to build next (the Ladder): the founding kinds in order, then a house while the beds are full; nil when
--- there is nothing to build, a build is on, or STRUCTURES_MAX is reached.
function C.NextKind(s)
	if s.Build or #s.Works >= C.STRUCTURES_MAX then return nil end
	local have = {}
	for _, st in ipairs(s.Works) do have[st.Kind] = (have[st.Kind] or 0) + 1 end
	for _, kind in ipairs(C.FOUNDING) do
		if (have[kind] or 0) == 0 then return kind end
	end
	if s.People >= s.Beds then return "house" end
	return nil
end

--- The tier S builds at (0 camp, 1 outpost, 2 base): the most it has reached, so a building lost never lowers it.
function C.Tier(s) return s.Tier or 0 end

--- The oldest finished building of S below its tier or, with Style, not in that style, to rebuild in place (the
--- Ladder's last rung): nil while a build is on or a new building is asked for.
function C.Upgrade(s, style)
	if s.Build or C.NextKind(s) then return nil end
	local tier, kits = C.Tier(s), TW.Kits
	for _, st in ipairs(s.Works) do if kits.TierOf(st.Seed) < tier or (style and st.Style ~= style) then return st end end
	return nil
end

--- A finished structure St joins S: its kit's beds are added, it stops being the build, and the tier may rise.
function C.Finish(s, st)
	s.Works[#s.Works + 1] = st
	s.Tier = math.max(C.Tier(s), math.min(2, math.floor(#s.Works / C.TIER_EVERY)))
	local def = TW.Kits.Get(st.Kind)
	s.Beds = s.Beds + (def and def.Beds or 0)
	if s.Build == st then s.Build = nil end
end

--- St is gone from S (ruined or removed; the Handle the run tick calls): a finished building takes its beds with it,
--- the build is dropped, and its road link goes, so the Ladder asks for it again.
function C.Lose(s, st)
	for i = #s.Works, 1, -1 do
		if s.Works[i] == st then
			table.remove(s.Works, i)
			local def = TW.Kits.Get(st.Kind)
			s.Beds = math.max(0, s.Beds - (def and def.Beds or 0))
		end
	end
	if s.Build == st then s.Build = nil end
	s.Links[st] = nil
end

-- The wait for the next birth: slower as the beds fill (MineColonies' ReproductionManager, scaled by People / Beds).
local function BirthWait(s, rand)
	return (C.BIRTH_BASE + rand() * C.BIRTH_SPREAD) * s.People / s.Beds
end

--- Births at time Now with chance Rand (a function returning [0, 1)): needs a free bed and two people. Returns how
--- many were born (0 or 1); keeps S.NextBirth as the time of the next one, or nil when none can come.
function C.Births(s, now, rand)
	if s.People < 2 or s.People >= s.Beds then s.NextBirth = nil return 0 end
	if not s.NextBirth then s.NextBirth = now + BirthWait(s, rand) return 0 end
	if now < s.NextBirth then return 0 end
	s.People = s.People + 1
	s.NextBirth = nil
	if s.People < s.Beds then s.NextBirth = now + BirthWait(s, rand) end
	return 1
end

--- The one spending rule while a build waits: of every point earned (C.Earn) half is the works' (TWState.WorksFund, kept
--- from the army's spenders by sv_quota.lua Q.Held). What the army already has stays its own. Returns that fund.
function C.Fund(side)
	return side.TWState and side.TWState.WorksFund or 0
end

--- Side earned Gain points (the commander's income tick): half joins the works' fund while a build still needs material,
--- from the start for the side's first building (its HQ, as the first squad is owed), after it while the standing army
--- is whole (Inf.Short). The fund never holds more than that need or the purse, and otherwise it is the army's again.
function C.Earn(side, gain)
	local need, built = 0, false
	for _, s in ipairs(C.All) do
		if s.Side == side and #s.Works > 0 then built = true end
		if s.Side == side and s.Build then
			local left = s.Build.Cost - s.Build.Progress - s.Stock
			for _, trip in ipairs(s.Trips) do left = left - trip.Load end
			need = need + math.max(left, 0)
		end
	end
	if need <= 0 or built and TW.Infantry and TW.Infantry.Short and TW.Infantry.Short(side) then
		if side.TWState then side.TWState.WorksFund = nil end
		return
	end
	side.TWState = side.TWState or {}
	local fund = C.Fund(side) + (Finite(gain) and math.max(gain, 0) / 2 or 0)
	side.TWState.WorksFund = math.min(fund, need, math.max(side:GetPoints(), 0))
end

--- The one door to the purse: takes up to Amount from S's side, out of the works' fund (C.Fund). Returns what it took.
function C.Spend(s, amount)
	local side = s.Side
	if not Finite(amount) or amount <= 0 or not IsValid(side) then return 0 end
	local points = side:GetPoints()
	if not Finite(points) then return 0 end
	local held = side.TWState and side.TWState.RivalHold or 0 -- saving for a hunter (sv_rival.lua): not for building
	local take = math.min(amount, points - held, C.Fund(side))
	if take <= 0 then return 0 end
	side:SetPoints(points - take)
	side.TWState.WorksFund = side.TWState.WorksFund - take
	return take
end

--- Whether S has a finished building of Kind.
function C.Has(s, kind)
	for _, st in ipairs(s.Works) do if st.Kind == kind then return true end end
	return false
end

--- Which place round the site (1 to CREW_MAX) crew member I walks to at Now while nothing is being built, or nil: at
--- work each keeps his own. A new place every PACE s.
C.PACE = 20
function C.Pace(s, i, now)
	if s.Builder and s.Builder.State == "building" then return nil end
	return (i + math.floor(now / C.PACE)) % C.CREW_MAX + 1
end

--- The builder's Dt seconds: BUILD_RATE points a second of work into the build. Once a depot stands the work comes from
--- the delivered stock; before that every build is paid straight from the purse (the bootstrap: nothing can be carried
--- yet). No work to put in leaves S.Builder idle with the reason (the stall rule: a state, not a number).
function C.Work(s, dt)
	local st = s.Build
	if not st then s.Builder = { State = "idle", Why = "no build" } return end
	if st.Stage == 0 then C.Lose(s, st) s.Builder = { State = "idle", Why = "ruined" } return end
	local want = math.min(C.BUILD_RATE * (Finite(dt) and math.max(dt, 0) or 0), st.Cost - st.Progress)
	if want <= 0 then return end
	local depot = C.Has(s, "depot")
	local give = depot and math.min(want, s.Stock) or C.Spend(s, want)
	if give <= 0 then s.Builder = { State = "idle", Why = depot and "no supply" or "no money" } return end
	local taken = TW.Structure.Work(st, give)
	if depot then s.Stock = s.Stock - taken end
	s.Builder = { State = "building" }
	if TW.Structure.Done(st) then C.Finish(s, st) end
end

--- The carriers at time Now: trips that have arrived land in the stock; then, with a finished depot and a build
--- waiting, new trips start up to min(CARRIERS, People - 1) at once, each taking LOAD (or what the build still needs)
--- through Spend and landing at Now + TripTime (route length / CARRY_SPEED, from the run tick).
function C.Haul(s, now, tripTime)
	for i = #s.Trips, 1, -1 do
		if s.Trips[i].At <= now then s.Stock = s.Stock + s.Trips[i].Load table.remove(s.Trips, i) end
	end
	local st = s.Build
	if not st or not C.Has(s, "depot") or not Finite(now) or not Finite(tripTime) then return end
	local need = st.Cost - st.Progress - s.Stock
	for _, trip in ipairs(s.Trips) do need = need - trip.Load end
	while #s.Trips < math.min(C.CARRIERS, s.People - 1) do
		local want = math.min(C.LOAD, need)
		if want <= 0 or C.Fund(s.Side) < want then return end -- a carrier waits for a full load, not one per trickle
		local load = C.Spend(s, want)
		if load <= 0 then return end
		s.Trips[#s.Trips + 1] = { At = now + math.min(C.TRIP_MAX, math.max(1, tripTime)), Load = load }
		need = need - load
	end
end

--- Seconds of one carrier trip in S: from the depot's door to the build's and back at CARRY_SPEED; nil with no
--- finished depot or no build (Haul then starts no trip).
function C.TripTime(s)
	local build = s.Build
	if not build then return nil end
	for _, st in ipairs(s.Works) do
		if st.Kind == "depot" then
			local ax, ay = TW.Kits.Door(st)
			local bx, by = TW.Kits.Door(build)
			if not (ax and bx) then return nil end
			return 2 * math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) / C.CARRY_SPEED
		end
	end
end

--- A summary of every settlement, for the probe's result and the log.
function C.Stats()
	local out = { Settlements = #C.All, Why = C.Why, List = {} }
	for _, s in ipairs(C.All) do
		local kinds = {}
		for _, st in ipairs(s.Works) do kinds[#kinds + 1] = st.Kind end
		out.List[#out.List + 1] = { Id = s.Id, People = s.People, Beds = s.Beds, Works = kinds, Stock = s.Stock,
			Build = s.Build and s.Build.Kind or nil, BuildStage = s.Build and s.Build.Stage or nil, Roads = #s.Roads, Unconnected = C.Unconnected(s),
			Why = s.Why, Builder = s.Builder and s.Builder.Why or nil }
	end
	return out
end
