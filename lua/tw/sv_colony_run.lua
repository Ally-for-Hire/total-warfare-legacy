-- The seed colony in the world (dev/docs/COLONY.md): a TICK-second timer founds a settlement at each active base, places
-- each build in a job (TW.Placer over Colony.Candidates, yielding between candidates), spawns it as a tw_structure and
-- runs the ledger (sv_colony.lua) on it, with its carriers and its road requests to Ways. An entity that is gone
-- (ruined, or removed by anyone) is lost from the ledger (Colony.Lose); a removed base takes its settlements and their
-- buildings with it.
local C = TW.Colony
C.TICK, C.NO_SITE_WAIT = 2, 30 -- seconds between ticks; seconds before a kind with no site is tried again

local Ents = C.Ents or setmetatable({}, { __mode = "k" }) -- structure -> its tw_structure
C.Ents = Ents
local Shown = setmetatable({}, { __mode = "k" }) -- structure -> the stage its physics was built at

local function Live(s)
	for _, other in ipairs(C.All) do if other == s then return IsValid(s.Side) end end
	return false
end

-- The soldiers' floor under (X, Y) near Z: its height and graph piece, or nil (Candidates' FloorAt).
local function FloorAt(x, y, z)
	local ways = TW.Ways
	local n = ways.Nearest(Vector(x, y, z), 2, true)
	if not n then return nil end
	return ways.Pos[n].z, ways.Piece[n]
end

-- The side holding the territory cell over (X, Y), or nil (no cells yet, or nobody): Expand's Held.
local function Held(x, y)
	local sectors = TW.Sectors
	if not (sectors and sectors.N and sectors.N > 0) then return nil end
	local i = sectors.At(x, y)
	return i and sectors.Owner[i] or nil
end

-- The base as a one-piece structure from its bounding box, so nothing is placed on it.
local function BaseBox(base)
	local mins, maxs, pos = base:OBBMins(), base:OBBMaxs(), base:GetPos()
	local c, h = (mins + maxs) / 2, (maxs - mins) / 2
	return { X = pos.x, Y = pos.y, Z = pos.z, Yaw = base:GetAngles().y,
		Pieces = { { X = c.x, Y = c.y, Z = c.z, HX = h.x, HY = h.y, HZ = h.z, Stage = 2 } } }
end

local function JobName(s) return "colony_place_" .. s.Id end

-- St (a TW.Structure of Kind, or nil) spawned as S's build; on a refusal S waits and says why.
local function Raise(s, st, kind)
	local ent = st and ents.Create("tw_structure")
	s.Why, s.NextPlace = "no entity for " .. kind, CurTime() + C.NO_SITE_WAIT -- cleared below once it stands
	if not IsValid(ent) then return end
	ent:SetStructure(st)
	ent:Spawn()
	if not IsValid(ent) then return end -- Initialize refuses bad data by removing itself
	s.NextPlace = nil
	s.Build, s.Why, Ents[st], Shown[st] = st, nil, ent, st.Stage
end

-- The job: the best site for Kind, then the structure spawned as S's build (nothing if S or its base went meanwhile).
-- The style S's side builds in (its faction's Build, else its Look; sv_kits.lua K.BuildStyle); a side with neither
-- builds the default camp, so no settlement ever raises the plain box kit.
local function StyleOf(s)
	local faction = TW.FactionData and TW.FactionData.OfBase and TW.FactionData.OfBase(s.Side)
	return TW.Kits.BuildStyle(faction and (faction.Build or faction.Look)) or TW.Kits.DEFAULT_STYLE
end

local function Place(s, kind)
	if not Live(s) then return end -- the base can go between the job's queueing and its first resume
	local base, kits = s.Side, TW.Kits
	local others, roads = C.Obstacles(s)
	table.insert(others, 1, BaseBox(base))
	local ctx = { Probe = TW.Placer.EngineProbe, Clear = TW.Placer.EngineClear, Structures = others, Roads = roads, Centre = { x = s.X, y = s.Y },
		Want = C.WantAt(kits.Get(kind).Want, s.Reach), Z = s.Z }
	local cands = C.Candidates(s, kind, FloorAt)
	local site, score, fails = TW.Placer.Best(kits.Templates[kind], cands, ctx, TW.Yield)
	s.Tried = { Kind = kind, Cands = #cands, Fails = fails } -- why the last placement went as it did (the live overseer reads it)
	if not Live(s) or s.Build then return end
	if not site or score < C.FOUND_FLOOR then C.Expand(s, site and score or nil, FloorAt, Held) end -- cramped: grow out
	if not site then -- the next pass looks further out and allows steeper ground, soon while there is further to look
		local wait = (s.Reach or 0) < C.REACH_MAX and C.NO_SITE_WAIT / 3 or C.NO_SITE_WAIT
		C.Missed(s)
		s.Why, s.NextPlace = "no site for " .. kind .. " (reach " .. s.Reach .. ")", CurTime() + wait
		return
	end
	C.Placed(s)
	local seed = kits.SeedFor(C.Tier(s), site.X * 7 + site.Y * 13) -- the settlement's tier, varied by the site
	Raise(s, TW.Structure.New(kits.Def(kind, site.X, site.Y, site.Z, site.Yaw, base, site.Drop, StyleOf(s), seed)), kind)
end

-- The job: Old rebuilt in place at S's tier (C.Upgrade), same kind, site and side's style: the old building comes down
-- and the new one goes up as S's build, so a camp hardens into an outpost and a base where it stands.
local function Rebuild(s, old)
	local ent = Ents[old]
	if not Live(s) or s.Build or not IsValid(ent) then return end
	local kits = TW.Kits
	local st = TW.Structure.New(kits.Def(old.Kind, old.X, old.Y, old.Z, old.Yaw, s.Side, old.Drop, StyleOf(s) or old.Style, kits.SeedFor(C.Tier(s), old.Seed)))
	if not st then return end
	ent:Remove()
	C.Lose(s, old)
	Ents[old], Shown[old] = nil, nil
	Raise(s, st, old.Kind)
end

-- Nothing vanishes: a building to be replaced (C.Upgrade) is torn down where it stands, one stage every DEMOLISH_STEP s
-- in dust (as forts rise), and only its bare plot is swapped for the new build.
C.DEMOLISH_STEP = 6
local Demolish = C.Demolish or setmetatable({}, { __mode = "k" }) -- settlement -> { St, At }; kept across a Lua refresh
C.Demolish = Demolish
local function TearDown(s, now)
	local job = Demolish[s]
	local st, ent = job.St, Ents[job.St]
	if not IsValid(ent) then Demolish[s] = nil return end
	if now < job.At then return end
	if st.Stage > 2 then
		st.Stage = st.Stage - 1
		Shown[st] = st.Stage
		ent:Rebuild()
		local effect = EffectData()
		effect:SetOrigin(ent:GetPos())
		effect:SetScale(1)
		util.Effect("ThumperDust", effect, true, true)
		job.At = now + C.DEMOLISH_STEP
	elseif not TW.JobRunning(JobName(s)) then
		Demolish[s] = nil
		TW.Job(JobName(s), function() Rebuild(s, st) end)
	end
end

-- S's road requests due now, each to Ways; the answer (maybe in this call) goes back to the ledger.
local function Roads(s, now)
	local ways = TW.Ways
	for _, ask in ipairs(C.RoadAsks(s, now, ways.Spacing)) do
		local from, goal = ask.From, ask.Goal
		ways.Request(Vector(from.x, from.y, from.z), Vector(goal.x, goal.y, goal.z), function(steps)
			C.RoadAnswer(s, ask.St, ask.Token, steps, CurTime())
		end)
	end
end

-- The crew (COLONY.md section 5): up to min(CREW_MAX, People) soldiers of the base's kind showing the ledger, one squad
-- on a standing errand (squad.Errand: no other system takes it) that fills no war slot (squad.Work). Member 1 is the
-- builder, seated at the build's door front; member k > 1 carries trip k - 1: seated at the build wearing a crate while
-- that trip runs, else at the depot. Only kinds with seated human bodies show one, and members join with the kind's
-- first weapon (no creature specialists) on a spot of their own; a refused spawn (warm-up, NPC cap, no clear spot) is
-- tried again next tick, one at a time.
local function Front(st)
	if not st then return nil end
	local x, y, z = C.DoorFront(st, TW.Ways.Spacing)
	return Vector(x, y, z)
end

local function DepotOf(s)
	for _, st in ipairs(s.Works) do if st.Kind == "depot" then return st end end
end

-- Seats Member at Pos unless he already sits there (a new seat restarts his run).
local function SeatAt(member, pos)
	local seat = member.TW_Seat
	if not (seat and seat:DistToSqr(pos) < 1) then member:Seat(pos) end
end

-- A spot for crew member K near Home: a soldier's hull traced down to the ground, so he never stands on a slab's edge
-- or inside a member still there (spawned at the raw door front, members stayed stuck: GLuaTest, STATE 2l). Nil when
-- no hull fits; a ring place per member lets several join without waiting for the spot to clear.
local SpotTr = { mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), mask = MASK_NPCSOLID }
local PACE_OUT = 180
local function SpawnSpot(home, k, out)
	local a = k * math.pi * 2 / C.CREW_MAX
	SpotTr.start = home + Vector(math.cos(a) * (out or 64), math.sin(a) * (out or 64), 48)
	SpotTr.endpos = SpotTr.start - Vector(0, 0, 240)
	local tr = util.TraceHull(SpotTr)
	if not tr.Hit or tr.StartSolid then return nil end
	return tr.HitPos + Vector(0, 0, 2)
end

local function Crew(s)
	local inf, sup, base = TW.Infantry, TW.Supply, s.Side
	local kind = inf and inf.Kinds[inf.KindFor(base)]
	if not (kind and not kind.Swarm and inf.UseBots()) then return end
	local squad = s.Crew
	if squad and #squad.Members == 0 then squad = nil end -- wiped: Infantry dropped it
	local home = Front(s.Build) or Front(s.Works[1]) or Vector(s.X, s.Y, s.Z)
	if not squad then
		squad = inf.SpawnSquad(base, home, "rifle", 1, true)
		s.Crew = squad
		if not squad then return end
		squad.Work, squad.Errand = s, math.huge
	elseif #squad.Members < math.min(C.CREW_MAX, s.People) then
		local spot = SpawnSpot(home, #squad.Members)
		if spot then inf.AddMember(squad, kind.Weapons[1], spot) end
	end
	local depot = Front(DepotOf(s)) or home
	for i, member in ipairs(squad.Members) do
		local trip = i > 1 and s.Trips[i - 1] or nil
		if IsValid(member) and member.Seat then
			local place = not trip and C.Pace(s, i, CurTime())
			local pace = place and SpawnSpot(home, place, PACE_OUT)
			if pace and not (inf.Wet and inf.Wet(pace)) then
				-- nothing to build: he walks the site (a seat forces a run, so the walk is ordered after it)
				if member.TW_Seat ~= pace then SeatAt(member, pace) if member.SetSchedule then member:SetSchedule(SCHED_FORCED_GO) end end
			else SeatAt(member, (i == 1 or trip) and home or depot) end
			if trip and not IsValid(member.TW_Crate) then sup.Crate(member)
			elseif not trip and member.TW_Crate then sup.Uncrate(member) end
		end
	end
end

-- One settlement's tick: lose what is gone, carriers, put work in, rebuild what rose a stage, roads, births, its
-- crew, and the next build.
local function Step(s, now, dt)
	for i = #s.Works, 1, -1 do
		if not IsValid(Ents[s.Works[i]]) then C.Lose(s, s.Works[i]) end
	end
	if s.Build and not IsValid(Ents[s.Build]) then C.Lose(s, s.Build) end
	local st = s.Build
	-- The base draws its side's props and swaps its console for a stand while the hq is up or rising (tw_base cl_init).
	local hq = st ~= nil and st.Kind == "hq"
	for _, w in ipairs(s.Works) do hq = hq or w.Kind == "hq" end
	s.Side:SetNW2String("TW_Build", StyleOf(s))
	s.Side:SetNW2Bool("TW_HQ", hq)
	C.Haul(s, now, C.TripTime(s))
	C.Work(s, dt)
	local ent = st and Ents[st]
	if IsValid(ent) and Shown[st] ~= st.Stage then
		Shown[st] = st.Stage
		ent:Rebuild()
	end
	Roads(s, now)
	C.Births(s, now, math.random)
	Crew(s)
	if Demolish[s] then TearDown(s, now)
	elseif not s.Build and now >= (s.NextPlace or 0) and not TW.JobRunning(JobName(s)) then
		local kind, old = C.NextKind(s), C.Upgrade(s, StyleOf(s))
		if kind then TW.Job(JobName(s), function() Place(s, kind) end)
		elseif old then Demolish[s] = { St = old, At = now + C.DEMOLISH_STEP } end
	end
end

--- One tick at time Now, Dt seconds after the last: founds each active base's first settlement (Colony.Found) and steps
--- every settlement.
function C.Tick(now, dt)
	local ways = TW.Ways
	if not (ways and ways.Ready and TW.CV.Ways:GetBool()) then C.Why = "no ways" return end
	C.Why = nil
	if ways.Gen ~= C.Gen then -- a new graph: requests to the old one are gone, so waiting buildings ask again
		C.Gen = ways.Gen
		for _, s in ipairs(C.All) do C.RoadReset(s) end
	end
	for _, base in ipairs(TW.ActiveBases()) do
		if not C.Of(base) then
			local pos = base:GetPos()
			C.Found(base, pos.x, pos.y, pos.z, base:GetAngles().y)
		end
	end
	for _, s in ipairs(C.All) do if IsValid(s.Side) then Step(s, now, dt) end end
end

-- A removed base takes its settlements and every building of theirs with it.
hook.Add("TW_BaseRemoved", "TW_Colony", function(base)
	for i = #C.All, 1, -1 do
		local s = C.All[i]
		if s.Side == base then
			for _, st in ipairs(s.Works) do if IsValid(Ents[st]) then Ents[st]:Remove() end end
			if s.Build and IsValid(Ents[s.Build]) then Ents[s.Build]:Remove() end
			C.Remove(s)
		end
	end
end)

timer.Create("TW_Colony", C.TICK, 0, function()
	if TW.CV.Enabled:GetBool() and TW.CV.Colony:GetBool() then C.Tick(CurTime(), C.TICK) end
end)
