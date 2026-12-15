-- The seed colony's ledger (lua/tw/sv_colony.lua, dev/docs/COLONY.md): the founding order, the bed cap, births and
-- the one spending door. Pure Lua: a side is a fake with GetPoints/SetPoints; time and chance are injected.
return function(check, root)
	dofile(root .. "lua/tw/sv_structure.lua")
	dofile(root .. "lua/tw/sv_kits.lua")
	dofile(root .. "lua/tw/sv_kits_field.lua")
	dofile(root .. "lua/tw/sv_kits_gen.lua")
	dofile(root .. "lua/tw/sv_colony.lua")
	dofile(root .. "lua/tw/sv_colony_site.lua")
	dofile(root .. "lua/tw/sv_colony_road.lua")
	local colony, structure, k = TW.Colony, TW.Structure, TW.Kits
	local function Side(points)
		local side = { P = points, TWState = { WorksFund = points } } -- what the works have to build with (Colony.Earn)
		function side:GetPoints() return self.P end
		function side:SetPoints(v) self.P = v end
		return side
	end
	-- Builds Kind for S to done and hands it to Finish.
	local function Raise(s, kind)
		local st = structure.New(k.Def(kind, s.X, s.Y, s.Z, 0, s.Side))
		structure.Work(st, st.Cost)
		colony.Finish(s, st)
		return st
	end

	local s = colony.New(Side(1000), 10, 20, 30)
	check(s ~= nil and s.People == 4 and s.Beds == 0 and #s.Works == 0 and s.Stock == 0 and s.X == 10 and s.Radius > 0,
		"colony: a new settlement has 4 people, no beds, no works and no stock")
	check(colony.New(Side(0), 0 / 0, 0, 0) == nil and colony.New(nil, 0, 0, 0) == nil, "colony: no settlement at a non-finite point or with no side")

	-- The founding Ladder: hq, house, depot, workshop, then houses while the beds are full.
	local order = {}
	for _ = 1, 6 do
		local kind = colony.NextKind(s)
		if not kind then break end
		order[#order + 1] = kind
		Raise(s, kind)
	end
	check(table.concat(order, ",") == "hq,house,depot,workshop", "colony: the founding order is hq, house, depot, workshop, then waits (" .. table.concat(order, ",") .. ")")
	check(s.Beds == k.Get("hq").Beds + k.Get("house").Beds, "colony: Finish adds each kit's beds (" .. s.Beds .. ")")
	s.People = s.Beds
	check(colony.NextKind(s) == "house", "colony: a house follows once the beds are full")
	local full = colony.New(Side(0), 0, 0, 0)
	for _ = 1, colony.STRUCTURES_MAX + 3 do
		local kind = colony.NextKind(full)
		if not kind then break end
		Raise(full, kind)
		full.People = full.Beds
	end
	check(#full.Works == colony.STRUCTURES_MAX and colony.NextKind(full) == nil, "colony: never more than STRUCTURES_MAX buildings (" .. #full.Works .. ")")

	-- Growth: a settlement builds camp gear first, then an outpost, then a base, one tier per TIER_EVERY finished
	-- buildings; the tier never falls when a building comes down, and once nothing new is asked the oldest building
	-- below the tier is the one to rebuild.
	local grow = colony.New(Side(0), 0, 0, 0)
	check(colony.Tier(grow) == 0 and colony.Upgrade(grow) == nil, "colony: a new settlement is a camp with nothing to rebuild")
	local first
	for n = 1, colony.TIER_EVERY do
		local st = structure.New(k.Def(colony.NextKind(grow) or "house", 0, 0, 0, 0, grow.Side, nil, "rebels", k.SeedFor(colony.Tier(grow), n)))
		structure.Work(st, st.Cost)
		colony.Finish(grow, st)
		first = first or st
	end
	check(colony.Tier(grow) == 1, "colony: the founding buildings make it an outpost (" .. colony.Tier(grow) .. ")")
	grow.People = 0 -- no one needs a bed: nothing new is asked
	check(colony.NextKind(grow) == nil and colony.Upgrade(grow) == first, "colony: the oldest camp building is rebuilt first")
	colony.Lose(grow, first)
	check(colony.Tier(grow) == 1, "colony: losing a building keeps the tier")
	grow.Build = first
	check(colony.Upgrade(grow) == nil, "colony: no rebuild while a build is on")
	grow.Build = nil
	grow.People = grow.Beds
	check(colony.NextKind(grow) ~= nil and colony.Upgrade(grow) == nil, "colony: a needed new building comes before a rebuild")
	-- A building that is not in its side's style (put up before the side had one) is rebuilt in it, even at the tier.
	local plain, firstPlain = colony.New(Side(0), 0, 0, 0), nil
	for n = 1, colony.TIER_EVERY do
		local st = structure.New(k.Def(colony.NextKind(plain) or "house", 0, 0, 0, 0, plain.Side, nil, nil, k.SeedFor(1, n)))
		structure.Work(st, st.Cost)
		colony.Finish(plain, st)
		firstPlain = firstPlain or st
	end
	plain.People = 0
	check(colony.Upgrade(plain) == nil and colony.Upgrade(plain, "zombies") == firstPlain, "colony: a building out of its side's style is rebuilt in it")

	-- Births: a free bed and two people; the wait grows as the beds fill; a full colony has none.
	local function Wait(people, beds)
		local b = colony.New(Side(0), 0, 0, 0)
		b.People, b.Beds = people, beds
		colony.Births(b, 0, function() return 0.5 end)
		return b.NextBirth
	end
	check(Wait(8, 8) == nil, "colony: a full colony has no birth coming")
	check(Wait(1, 8) == nil, "colony: one person alone has no birth coming")
	local slow, fast = Wait(7, 8), Wait(3, 8)
	check(slow and fast and slow > fast and fast == (300 + 0.5 * 600) * 3 / 8, "colony: births are slower at 7/8 full than at 3/8 (" .. tostring(slow) .. " vs " .. tostring(fast) .. ")")
	local b = colony.New(Side(0), 0, 0, 0)
	b.People, b.Beds = 3, 4
	colony.Births(b, 0, function() return 0 end)
	local due = b.NextBirth
	check(colony.Births(b, due - 1, function() return 0 end) == 0 and b.People == 3, "colony: no birth before it is due")
	check(colony.Births(b, due, function() return 0 end) == 1 and b.People == 4, "colony: a birth when it is due")
	check(colony.Births(b, due + 1e6, function() return 0 end) == 0 and b.People == 4 and b.NextBirth == nil, "colony: the beds cap the people")

	-- One spending rule while a build waits: half of each point earned from then on is the works' (Colony.Earn). Live
	-- gm_marsh: a fixed reserve of 40 sat above the 32 at which squads bought, so building got nothing; then half of the
	-- whole bank went at every new building, so squads got nothing.
	local side = Side(90)
	side.TWState = {}
	local sp = colony.New(side, 0, 0, 0)
	sp.Build = structure.New(k.Def("hq", 0, 0, 0, 0, side))
	check(colony.Spend(sp, 100) == 0 and side.P == 90, "colony: a new build takes nothing the army already has")
	side.P = 100
	colony.Earn(side, 10)
	check(side.TWState.WorksFund == 5 and colony.Spend(sp, 10) == 5 and side.P == 95, "colony: half of every point earned after is the works'")
	local short = TW.Infantry and TW.Infantry.Short
	TW.Infantry = TW.Infantry or {}
	TW.Infantry.Short = function() return true end
	colony.Earn(side, 10)
	-- Camps run, gm_marsh: a side is short until its first vehicle is bought, so both HQs sat at the plan all war.
	check(side.TWState.WorksFund == 5 and colony.Spend(sp, 10) == 5, "colony: the first building is owed from the start, army short or not")
	sp.Works = { {} }
	colony.Earn(side, 10)
	check(side.TWState.WorksFund == nil and colony.Spend(sp, 10) == 0, "colony: after it the works wait while the standing army is short")
	sp.Works = {}
	TW.Infantry.Short = short
	sp.Build.Progress = sp.Build.Cost - 3
	side.P, side.TWState = 500, {}
	colony.Earn(side, 100)
	check(side.TWState.WorksFund == 3, "colony: the works never hold more than the build still needs")
	sp.Build = nil
	colony.Earn(side, 10)
	check(side.TWState.WorksFund == nil, "colony: with nothing to build the army has it all")
	-- a side saving for its hunter builds nothing: the works leave what is held
	sp.Build = structure.New(k.Def("hq", 0, 0, 0, 0, side))
	side.P, side.TWState = 100, { WorksFund = 30, RivalHold = 168 }
	check(colony.Spend(sp, 10) == 0 and side.P == 100 and side.TWState.WorksFund == 30, "colony: the works wait while the side saves for its hunter")
	side.P = 172
	check(colony.Spend(sp, 10) == 4 and side.P == 168, "colony: they build again with what lies above the hunter's price")
	sp.Build = nil
	side.TWState = {}
	side.P = 1000
	check(colony.Spend(sp, -5) == 0 and colony.Spend(sp, 0 / 0) == 0 and colony.Spend(sp, math.huge) == 0 and side.P == 1000, "colony: Spend refuses a negative or non-finite amount")
	sp.Side = { Valid = false, GetPoints = function() return 1e6 end, SetPoints = function() end }
	check(colony.Spend(sp, 10) == 0, "colony: Spend takes nothing from a removed side")

	-- The builder (2c): works delivered stock in; no stock is a stall with a reason, not a number. Before a depot is
	-- done every build is paid straight from the purse (the bootstrap: nothing can be carried yet).
	local function Site(s, kind)
		s.Build = structure.New(k.Def(kind, s.X, s.Y, s.Z, 0, s.Side))
		return s.Build
	end
	local boot = colony.New(Side(10000), 0, 0, 0)
	local hq = Site(boot, "hq")
	colony.Work(boot, 0 / 0)
	check(hq.Progress == 0 and boot.Side.P == 10000, "colony: a non-finite time step does no work")
	for _ = 1, 1000 do if boot.Build then colony.Work(boot, 3) end end
	check(structure.Done(hq) and boot.Build == nil and boot.Works[1] == hq and boot.Side.P == 10000 - hq.Cost,
		"colony: the bootstrap builds the HQ with no depot, paid from the purse (" .. boot.Side.P .. ")")
	local dry = colony.New(Side(0), 0, 0, 0)
	Site(dry, "hq")
	colony.Work(dry, 1)
	check(dry.Build.Progress == 0 and dry.Builder.State == "idle" and dry.Builder.Why == "no money", "colony: a bootstrap with an empty purse idles with a reason")
	local fed = colony.New(Side(0), 0, 0, 0)
	Raise(fed, "hq") Raise(fed, "house") Raise(fed, "depot")
	local shop = Site(fed, "workshop")
	fed.Stock = shop.Cost / 2
	colony.Work(fed, 1)
	check(shop.Progress == math.min(colony.BUILD_RATE, shop.Cost / 2) and fed.Builder.State == "building", "colony: the builder works BUILD_RATE a second from the stock")
	for _ = 1, 1000 do colony.Work(fed, 1) end
	local held = shop.Progress
	check(held == shop.Cost / 2 and fed.Stock == 0 and fed.Builder.State == "idle" and fed.Builder.Why == "no supply" and fed.Side.P == 0,
		"colony: a dry stock stalls the build with Why, and the purse is not touched once a depot stands")
	fed.Stock = shop.Cost
	colony.Work(fed, 1)
	check(shop.Progress == held + colony.BUILD_RATE and fed.Builder.State == "building", "colony: stock back resumes at the same progress")
	for _ = 1, 1000 do if fed.Build then colony.Work(fed, 1) end end
	check(structure.Done(shop) and fed.Build == nil and #fed.Works == 4 and fed.Stock == shop.Cost / 2, "colony: paid in full the build is done, finished, and only its cost was used")

	-- Carriers (2d): with a depot and a build waiting, trips take LOAD through Spend and land after the trip time.
	local nodepot = colony.New(Side(10000), 0, 0, 0)
	Raise(nodepot, "hq")
	Site(nodepot, "house")
	for t = 0, 60 do colony.Haul(nodepot, t, 5) end
	check(nodepot.Stock == 0 and #nodepot.Trips == 0 and nodepot.Side.P == 10000, "colony: no depot, no trips: the stock stays 0 after the HQ")
	local function Hauled(tripTime, people, points)
		local h = colony.New(Side(points or 1e6), 0, 0, 0)
		Raise(h, "hq") Raise(h, "house") Raise(h, "depot")
		Site(h, "workshop").Cost = 1e6
		h.People = people or 4
		local most = 0
		for t = 0, 60 do
			colony.Haul(h, t, tripTime)
			most = math.max(most, #h.Trips)
		end
		return h.Stock, most, h
	end
	local quick, crowd = Hauled(10)
	local slow2 = Hauled(20)
	check(quick > 0 and quick == 2 * slow2 and crowd == colony.CARRIERS, "colony: twice the trip time gives half the loads a minute (" .. quick .. " vs " .. slow2 .. ")")
	local _, few = Hauled(10, 2)
	check(few == 1, "colony: carriers never outnumber the people less one (" .. few .. ")")
	local none, _, poor = Hauled(10, 4, 0)
	check(none == 0 and #poor.Trips == 0, "colony: a dry purse starts no trip")
	local _, _, near = Hauled(10)
	near.Stock, near.Trips = 0, {}
	near.Build.Cost = near.Build.Progress + 1
	colony.Haul(near, 100, 10)
	check(#near.Trips == 1 and near.Trips[1].Load == 1, "colony: carriers bring no more than the build still needs")

	-- Candidates (2e): a lattice at the kit grid inside the radius, nearest first, doors facing the centre, kits on the
	-- grid lines, only on floor the centre's soldiers can reach.
	local g = k.GRID
	local function Near(a, b) return math.abs(a - b) < 1e-6 end
	local function OnGrid(v, o) local r = (v - o - g / 2) % g return Near(r, 0) or Near(r, g) end -- a grid line
	local ground = function(_, _, z) return z, 1 end
	local cs = colony.New(Side(0), 1000, -500, 64, 37)
	cs.Radius = 1e5
	local house = colony.Candidates(cs, "house", ground)
	check(#house == 256, "colony: at most 256 candidates (" .. #house .. ")")
	local ordered, lattice = true, true
	for i, c in ipairs(house) do
		local d = (c.x - cs.X) ^ 2 + (c.y - cs.Y) ^ 2
		if i > 1 and d < (house[i - 1].x - cs.X) ^ 2 + (house[i - 1].y - cs.Y) ^ 2 - 1e-6 then ordered = false end
		if not (Near((c.x - cs.X) % g, 0) or Near((c.x - cs.X) % g, g)) or not (Near((c.y - cs.Y) % g, 0) or Near((c.y - cs.Y) % g, g)) then lattice = false end
	end
	check(ordered and lattice and house[1].x == cs.X and house[1].y == cs.Y and house[1].z == 64, "colony: odd kits sit on the lattice, nearest first, lifted to the floor")
	check(house[1].yaw == 0, "colony: a kit at the centre takes the settlement's yaw rounded to 90 (" .. house[1].yaw .. ")")
	local inward = 0
	for _, c in ipairs(house) do
		local dx, dy = cs.X - c.x, cs.Y - c.y
		if dx * dx + dy * dy > 0 then
			local a = math.rad(c.yaw)
			local facing = math.cos(a) * dx + math.sin(a) * dy
			if facing >= math.max(math.abs(dx), math.abs(dy)) - 1e-6 then inward = inward + 1 end
		end
	end
	check(inward == #house - 1, "colony: every door faces the centre, in all four quadrants (" .. inward .. " of " .. (#house - 1) .. ")")
	local quads = {}
	for _, c in ipairs(house) do quads[c.yaw] = true end
	check(quads[0] and quads[90] and quads[180] and quads[270], "colony: candidates face all four ways")
	local edges, turned = true, false
	for _, c in ipairs(colony.Candidates(cs, "depot", ground)) do
		local st = structure.New(k.Def("depot", c.x, c.y, c.z, c.yaw, nil))
		local x, y, hx, hy = structure.Footprint(st)
		local yawed = c.yaw % 180 == 90
		local ex, ey = yawed and hy or hx, yawed and hx or hy
		if yawed then turned = true end
		if not (OnGrid(x - ex, cs.X) and OnGrid(x + ex, cs.X) and OnGrid(y - ey, cs.Y) and OnGrid(y + ey, cs.Y)) then edges = false end
	end
	check(turned and edges, "colony: a 1x2 depot's edges lie on the grid lines whichever way it turns")
	local hqEdges = true
	for _, c in ipairs(colony.Candidates(cs, "hq", ground)) do
		if not (OnGrid(c.x - g, cs.X) and OnGrid(c.y - g, cs.Y)) then hqEdges = false end
	end
	check(hqEdges, "colony: a 2x2 HQ is moved half a cell onto the grid lines")
	local holes = function(x, y, z)
		if x > cs.X then return nil end
		if y > cs.Y then return z + 5, 2 end
		return z, 1
	end
	local kept, bad = colony.Candidates(cs, "house", holes), 0
	for _, c in ipairs(kept) do if c.x > cs.X or c.y > cs.Y then bad = bad + 1 end end
	check(#kept > 0 and bad == 0, "colony: a point with no floor or a floor in another piece is dropped")
	local small = colony.New(Side(0), 0, 0, 0)
	local inside = true
	for _, c in ipairs(colony.Candidates(small, "house", ground)) do if c.x * c.x + c.y * c.y > small.Radius ^ 2 then inside = false end end
	local asked = 0
	local none = colony.Candidates(small, "house", function() asked = asked + 1 return nil end)
	local cap = math.ceil(small.Radius * (1 + colony.REACH_RING * colony.REACH_MAX) / g) * 2 + 1
	check(inside and #none == 0 and asked <= cap * cap + 1, "colony: candidates stay inside the radius; no floor anywhere gives none, asking a bounded number of points (" .. asked .. ")")
	-- A centre the soldiers' floor never reached (a base dropped on a patch the walking grid missed): the settlement's
	-- home is the floor nearest its centre, so it still builds, on that floor only.
	local isle = colony.New(Side(0), 0, 0, 0)
	local moat = function(x, y, z) if x * x + y * y < 600 * 600 then return nil end return z, x > 0 and 3 or 4 end
	local onIsle, offFloor = colony.Candidates(isle, "hq", moat), 0
	for _, c in ipairs(onIsle) do if select(2, moat(c.x, c.y, 0)) ~= select(2, moat(onIsle[1].x, onIsle[1].y, 0)) then offFloor = offFloor + 1 end end
	check(#onIsle > 0 and offFloor == 0, "colony: no floor at the centre: candidates on the nearest floor's piece only (" .. #onIsle .. ", " .. offFloor .. " off it)")
	check(colony.Expand(colony.New(Side(0), 7e6, 0, 0), 0, function(x, y, z) x = x - 7e6 if x * x + y * y < 600 * 600 then return nil end return z, 1 end) ~= nil,
		"colony: a settlement with no floor at its centre can still expand")

	-- Reach: a settlement with no site does not retry the same ground; each failed pass looks one ring further out and
	-- allows a steeper slope, and wet or blocked ground is never allowed.
	local far = colony.New(Side(0), 0, 0, 0)
	check((far.Reach or 0) == 0, "colony: a new settlement starts at reach 0")
	local r0 = colony.Candidates(far, "house", ground)
	colony.Missed(far)
	local r1 = colony.Candidates(far, "house", ground)
	local ring, outer = true, 0
	for _, c in ipairs(r1) do
		local d = math.sqrt(c.x * c.x + c.y * c.y)
		if d < far.Radius - g then ring = false end
		outer = math.max(outer, d)
	end
	check(far.Reach == 1 and #r1 > 0 and ring and outer > far.Radius, "colony: after a miss the candidates are a ring past the ground tried (" .. #r1 .. ", out to " .. math.floor(outer) .. ")")
	local slopes = { colony.WantAt({}, 0).MaxSlope }
	for _ = 1, colony.REACH_MAX + 2 do colony.Missed(far) slopes[#slopes + 1] = colony.WantAt({}, far.Reach).MaxSlope end
	check(far.Reach == colony.REACH_MAX and slopes[2] > slopes[1] and slopes[#slopes] == slopes[#slopes - 1] and slopes[#slopes] <= 0.8,
		"colony: each miss allows a steeper slope, up to a cap (" .. table.concat(slopes, " ") .. ")")
	local w = colony.WantAt({ MaxSlope = 0.2, Slope = 2 }, 2)
	check(w.Slope == 2 and w.MaxSlope > 0.2 and w.Wet == nil and w.Clear == nil, "colony: reach changes the slope allowance only; the kind's other wants are kept")
	colony.Placed(far)
	check(far.Reach == 0 and #colony.Candidates(far, "house", ground) == #r0, "colony: a placed building starts the next search near the centre again")

	-- Review fixes: a ruin is dropped, never paid; a lost building takes its beds with it; nothing is asked mid-build.
	local ruin = colony.New(Side(10000), 0, 0, 0)
	local rst = Site(ruin, "hq")
	colony.Work(ruin, 10)
	check(colony.NextKind(ruin) == nil, "colony: nothing new is asked while a build is on")
	structure.Damage(rst, 1, 1e9)
	local before = ruin.Side.P
	colony.Work(ruin, 2)
	check(rst.Stage == 0 and ruin.Side.P == before and ruin.Build == nil and ruin.Builder.Why == "ruined", "colony: a ruined build is dropped, not paid (" .. ruin.Side.P .. ")")
	local zero = colony.New(Side(10000), 0, 0, 0)
	local zst = Site(zero, "hq")
	colony.Work(zero, 0)
	check(zero.Side.P == 10000 and zst.Progress == 0 and zero.Builder == nil, "colony: a zero step pays nothing and changes nothing")
	local lost = colony.New(Side(0), 0, 0, 0)
	Raise(lost, "hq") Raise(lost, "house")
	local dep = Raise(lost, "depot")
	lost.Links[dep] = { Tries = 1, Unconnected = true }
	colony.Lose(lost, dep)
	check(not colony.Has(lost, "depot") and colony.NextKind(lost) == "depot" and lost.Beds == 8 and lost.Links[dep] == nil and colony.Unconnected(lost) == 0,
		"colony: Lose drops a building, its beds and its road link; the ladder asks for it again")
	colony.Lose(lost, lost.Works[2])
	check(lost.Beds == k.Get("hq").Beds and colony.NextKind(lost) == "house", "colony: a lost house takes its beds with it")
	local nan = Hauled(10)
	local _, _, hn = Hauled(10)
	hn.Trips = {}
	colony.Haul(hn, 0 / 0, 10)
	colony.Haul(hn, 5, 1e9)
	check(nan > 0 and #hn.Trips <= colony.CARRIERS and hn.Trips[1] and hn.Trips[1].At <= 5 + 600, "colony: a non-finite time starts no trip and a trip takes at most 600 s")
	-- Even kits (2x2 HQ, turned 1x2 depot) face the centre from where they really stand.
	for _, kind in ipairs({ "hq", "depot" }) do
		local list, wrong = colony.Candidates(cs, kind, ground), 0
		for i = 2, #list do
			local c = list[i]
			local dx, dy, a = cs.X - c.x, cs.Y - c.y, math.rad(c.yaw)
			if math.cos(a) * dx + math.sin(a) * dy < math.max(math.abs(dx), math.abs(dy)) - 1e-6 then wrong = wrong + 1 end
		end
		check(wrong == 0, "colony: every " .. kind .. " door faces the centre (" .. wrong .. " wrong)")
	end
	-- Centre: the HQ goes at the centre even with a hill inside the radius; a house rings it.
	dofile(root .. "lua/tw/sv_placer.lua")
	local hill = function(x, y) return math.max(0, 200 - math.max(0, math.sqrt((x - 1300) ^ 2 + y * y) - 400) * 0.25), false, false end -- a plateau
	local cc = colony.New(Side(0), 0, 0, 0)
	local site = TW.Placer.Best(TW.Structure.New(k.Def("hq", 0, 0, 0, 0)), colony.Candidates(cc, "hq", ground),
		{ Probe = hill, Centre = { x = 0, y = 0 }, Want = k.Get("hq").Want })
	check(site and site.X ^ 2 + site.Y ^ 2 <= (g * 1.5) ^ 2, "colony: the HQ is set down at the centre, not on the hill (" .. tostring(site and site.X) .. ")")

	-- Trip time (2k2): there and back between the depot's door and the build's at CARRY_SPEED; none without both.
	local trip = colony.New(Side(0), 0, 0, 0)
	check(colony.TripTime(trip) == nil, "colony: no trip time with no depot")
	local depot = Raise(trip, "depot")
	depot.X = 1000
	check(colony.TripTime(trip) == nil, "colony: no trip time with no build")
	local far = Site(trip, "house")
	local ax, ay = k.Door(depot)
	local bx, by = k.Door(far)
	local span = math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
	check(span > 0 and Near(colony.TripTime(trip), 2 * span / colony.CARRY_SPEED), "colony: a trip is the door-to-door walk there and back")
	colony.Remove(trip)

	-- Founding (2m): one settlement per side, every side its own (the cap is per side, not for all).
	local sides, founded = {}, 0
	for i = 1, colony.SETTLEMENTS_MAX + 1 do
		sides[i] = Side(0)
		if colony.Found(sides[i], i * 1e5, 0, 0, 0) then founded = founded + 1 end
	end
	check(founded == #sides and colony.Count(sides[1]) == 1 and colony.Of(sides[2]).X == 2e5,
		"colony: every side founds its own first settlement, more sides than SETTLEMENTS_MAX included (" .. founded .. ")")
	check(colony.Found(sides[1], 0, 0, 0, 0) == nil and colony.Count(sides[1]) == 1, "colony: a side founds its first settlement once")
	-- Expansion: a cramped settlement founds one more, 1 to 1.5 radii out, inside no settlement's radius, never in a
	-- cell another side holds, once, and never past SETTLEMENTS_MAX for its side.
	local home = colony.Of(sides[1])
	local rival = colony.New(sides[2], home.X - home.Radius * 1.2, home.Y, 0, 0) -- covers the nearest ring point (due -x)
	check(colony.Expand(home, colony.FOUND_FLOOR, ground) == nil, "colony: a settlement with a good site does not expand")
	local child = colony.Expand(home, nil, ground)
	local function Dist(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) end
	check(child ~= nil and child.Side == home.Side and Dist(child, home) >= home.Radius and Dist(child, home) <= home.Radius * 1.5
		and Dist(child, rival) >= rival.Radius, "colony: a cramped settlement founds another 1 to 1.5 radii out, in no other's radius ("
		.. tostring(child and Dist(child, home)) .. ")")
	check(colony.Expand(home, 0, ground) == nil, "colony: a settlement founds one more at most")
	local cramped = colony.New(sides[3], -1e6, 0, 0, 0)
	local held = function(x) return x <= cramped.X and sides[4] or false end
	local east = colony.Expand(cramped, 0, ground, held)
	check(east ~= nil and east.X > cramped.X, "colony: never in a cell another side holds (" .. tostring(east and east.X) .. ")")
	local island = colony.New(sides[4], 9e6, 0, 0, 0)
	local split = function(x, _, z) return z, x < island.X - 1000 and 2 or 1 end -- the near (-x) ring is another piece
	local joined = colony.Expand(island, 0, split)
	check(joined ~= nil and joined.X >= island.X - 1000, "colony: only on floor the settlement's own piece reaches (" .. tostring(joined and joined.X) .. ")")
	local full = colony.New(sides[1], 5e6, 0, 0, 0)
	check(colony.Count(sides[1]) == colony.SETTLEMENTS_MAX and colony.Expand(full, 0, ground) == nil, "colony: no settlement past SETTLEMENTS_MAX for a side")
	check(colony.Expand(colony.New(sides[4], -5e6, 0, 0, 0), 0, function() return nil end) == nil, "colony: no floor, no new settlement")
	for i = #colony.All, 1, -1 do
		for _, side in ipairs(sides) do if colony.All[i] and colony.All[i].Side == side then colony.Remove(colony.All[i]) end end
	end

	-- Obstacles (2n review): a placer keeps clear of its own works, build and roads first, then of every settlement
	-- whose radius meets its own; an expansion child sees its parent's houses and roads
	local ob1 = colony.New(sides[1], 5e6, 0, 0, 0)
	local ob2 = colony.New(sides[2], 5e6 + ob1.Radius * 1.2, 0, 0, 0)
	local ob3 = colony.New(sides[3], -5e6, 0, 0, 0)
	local w1, b1, w2, w3 = { Kind = "hq" }, { Kind = "house" }, { Kind = "hq" }, { Kind = "hq" }
	ob1.Works[1], ob1.Build, ob2.Works[1], ob3.Works[1] = w1, b1, w2, w3
	ob1.Roads = { { x = 5e6, y = 0, z = 0, Break = true }, { x = 5e6 + 64, y = 0, z = 0 } }
	ob2.Roads = { { x = ob2.X, y = 0, z = 0, Break = true } }
	ob3.Roads = { { x = -5e6, y = 0, z = 0, Break = true } }
	local obs, obRoads = colony.Obstacles(ob2)
	local has = {}
	for _, st in ipairs(obs or {}) do has[st] = true end
	check(obs ~= nil and obs[1] == w2 and has[w1] and has[b1] and not has[w3],
		"colony: a placer keeps clear of its own works first, then of every settlement whose radius meets its own")
	local roadHas = {}
	for _, p in ipairs(obRoads or {}) do roadHas[p] = true end
	check(obRoads ~= nil and obRoads[1] == ob2.Roads[1] and roadHas[ob1.Roads[1]] and roadHas[ob1.Roads[2]] and not roadHas[ob3.Roads[1]],
		"colony: and of their roads, its own first, each road still starting with Break")
	colony.Remove(ob1) colony.Remove(ob2) colony.Remove(ob3)

	local stats = colony.Stats()
	check(type(stats) == "table" and stats.Settlements >= 1, "colony: Stats counts the settlements")
	-- An idle crew walks its site instead of standing the whole war on one spot.
	local idle, busy = { Builder = { State = "idle", Why = "no money" } }, { Builder = { State = "building" } }
	check(colony.Pace and colony.Pace(busy, 1, 0) == nil, "colony: a builder at work keeps his place")
	check(colony.Pace and colony.Pace(idle, 1, 0) and colony.Pace(idle, 1, colony.PACE) ~= colony.Pace(idle, 1, 0)
		and colony.Pace(idle, 2, 0) ~= colony.Pace(idle, 1, 0), "colony: an idle crew moves round its site, each man to his own place")

	sp.Why, sp.Builder = "no site for house", { State = "idle", Why = "no money" }
	local row
	for _, x in ipairs(colony.Stats().List) do if x.Id == sp.Id then row = x end end
	check(row ~= nil and row.Why == "no site for house" and row.Builder == "no money", "colony: Stats says why a settlement and its builder wait")
	colony.Remove(sp)
	check(colony.Stats().Settlements == stats.Settlements - 1, "colony: Remove drops a settlement")
end
