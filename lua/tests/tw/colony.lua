-- The seed colony against the engine (lua/tw/sv_colony_run.lua): with tw_colony on, a base founds a settlement, its
-- HQ is placed and spawned as a tw_structure, paid work raises its stage and takes points from the base, a house
-- follows the finished HQ, each foundation gets a road (the house's routed by Ways), and removing the base removes
-- the settlement and its buildings.
-- The live route graph's fields, saved and put back around the case, which floods its own graph round the spot.
local ROUTE_FIELDS = { "Pos", "Adj", "Col", "Cols", "Count", "Spacing", "Kinds", "Piece", "Source", "Gen", "Ready" }
local PATCH = 1024 -- half size of the ground patch the case maps: room for the HQ and a house round the base

-- The case's world: its own graph flooded round the open spot (put back by state.RestoreWays), the colony on, and a
-- base with Points at the spot. Returns the colony module and the base.
local function Setup(state, points)
	TWTest.WaitForReady()
	local ways, colony, spot = TW.Ways, TW.Colony, TWTest.Spot()
	local saved = {}
	for _, k in ipairs(ROUTE_FIELDS) do saved[k] = ways[k] end
	state.RestoreWays = function()
		for _, k in ipairs(ROUTE_FIELDS) do ways[k] = saved[k] end
		ways.Cache, ways.CacheN = {}, 0
		ways.Reblock()
	end
	local engine, patch = ways.EngineWorld(), {}
	for k, fn in pairs(engine) do patch[k] = fn end
	function patch.Ground(x, y, top, bottom)
		if math.abs(x - spot.x) > PATCH or math.abs(y - spot.y) > PATCH then return nil end
		return engine.Ground(x, y, top, bottom)
	end
	ways.Adopt(ways.Flood(patch, { spot + Vector(0, 0, 8) }, 64), "test")
	TWTest.SetConvar(state, "tw_enabled", 1)
	TWTest.SetConvar(state, "tw_ways", 1)
	TWTest.SetConvar(state, "tw_colony", 1)
	local base = TWTest.SpawnBase(state, spot + Vector(0, 0, 4))
	base:SetPoints(points)
	return colony, base
end

return {
	groupName = "TW: Colony",

	afterEach = TWTest.Cleanup,

	cases = {
		{
			name = "A base founds a settlement, builds its HQ with paid work, then a house; removing the base removes them",
			when = function() return TW.Colony ~= nil and TW.Colony.Tick ~= nil and TW.Ways ~= nil and TW.CV.Colony ~= nil end,
			async = true,
			coroutine = true,
			timeout = 40,
			func = function(state)
				local colony, base = Setup(state, 5000)

				-- The timer founds it and the placing job spawns the HQ.
				expect(TWTest.WaitUntil(function() local s = colony.Of(base) return s ~= nil and s.Build ~= nil end, 15)).to.beTrue()
				local s = colony.Of(base)
				local hq = s.Build
				expect(hq.Kind).to.equal("hq")
				local hqEnt = colony.Ents[hq]
				expect(IsValid(hqEnt)).to.beTrue()
				expect(hqEnt:GetClass()).to.equal("tw_structure")

				-- Paid work: ten seconds of building raises the stage and comes out of the purse.
				local stage, points = hq.Stage, base:GetPoints()
				colony.Tick(CurTime(), 10)
				expect(hq.Stage > stage).to.beTrue()
				expect(base:GetPoints() < points).to.beTrue()
				expect(hq.Stage >= 2 and #s.Roads > 0).to.beTrue() -- its foundation stands: the root road starts at its door

				-- Finished, the HQ joins the works and the ladder places a house.
				colony.Tick(CurTime(), 100)
				expect(colony.Has(s, "hq")).to.beTrue()
				expect(TWTest.WaitUntil(function() return s.Build ~= nil and s.Build.Kind == "house" end, 15)).to.beTrue()
				local house = s.Build
				local houseEnt = colony.Ents[house]
				expect(IsValid(houseEnt)).to.beTrue()
				-- The house's foundation up, its road is routed by Ways from its door to the HQ's road.
				local rootRoad = #s.Roads
				colony.Tick(CurTime(), 3)
				expect(house.Stage >= 2).to.beTrue()
				expect(TWTest.WaitUntil(function() return s.Links[house] ~= nil and s.Links[house].Done == true end, 10)).to.beTrue()
				expect(#s.Roads > rootRoad).to.beTrue()

				base:Remove() -- TW_BaseRemoved runs in OnRemove; the removals land at the end of the frame
				TWTest.WaitTicks(2)
				expect(colony.Of(base)).to.beNil()
				expect(IsValid(hqEnt)).to.beFalse()
				expect(IsValid(houseEnt)).to.beFalse()
				state.RestoreWays()
				done()
			end,
			cleanup = function(state) if state.RestoreWays then state.RestoreWays() end end,
		},
		{
			name = "The crew: at most CREW_MAX seated soldiers, carriers crated only on a trip, kept through commander plans",
			when = function() return TW.Colony ~= nil and TW.Colony.Tick ~= nil and TW.Infantry ~= nil and TW.Infantry.UseBots() end,
			async = true,
			coroutine = true,
			timeout = 90,
			func = function(state)
				local colony, base = Setup(state, 20000)
				TWTest.SetConvar(state, "tw_infantry", 1)
				TWTest.SetConvar(state, "tw_squads_per_base", 0)
				TWTest.SetConvar(state, "tw_at_squads_per_base", 0)
				for _, kind in ipairs({ "hq", "house", "depot" }) do -- each placed by the timer, then finished at once
					expect(TWTest.WaitUntil(function() local s = colony.Of(base) return s ~= nil and s.Build ~= nil and s.Build.Kind == kind end, 15)).to.beTrue()
					colony.Tick(CurTime(), 100)
				end
				local s = colony.Of(base)
				expect(colony.Has(s, "depot")).to.beTrue()
				-- The crew joins one a tick up to min(CREW_MAX, People); the workshop's carriers start their trips.
				local size = math.min(colony.CREW_MAX, s.People)
				expect(TWTest.WaitUntil(function() return s.Crew ~= nil and #s.Crew.Members == size end, 20)).to.beTrue()
				expect(TWTest.WaitUntil(function() return s.Build ~= nil and s.Build.Kind == "workshop" and #s.Trips > 0 end, 15)).to.beTrue()
				colony.Tick(CurTime(), 0)
				-- Between ticks: the builder seated at the build's door front, carrier k there while trip k runs (and crated
				-- exactly then), else at the depot's door front.
				local function Shown()
					local crew, build, depot = s.Crew, s.Build and Vector(colony.DoorFront(s.Build, TW.Ways.Spacing)), nil
					for _, st in ipairs(s.Works) do if st.Kind == "depot" then depot = Vector(colony.DoorFront(st, TW.Ways.Spacing)) end end
					if not crew or #crew.Members > colony.CREW_MAX or not build or not depot then return false end
					for i, member in ipairs(crew.Members) do
						if not IsValid(member) then return false end
						local seat, want = member.TW_Seat, (i == 1 or s.Trips[i - 1] ~= nil) and build or depot
						if not (seat and seat:DistToSqr(want) < 1) then return false end
						if IsValid(member.TW_Crate) ~= (i > 1 and s.Trips[i - 1] ~= nil) then return false end
					end
					return true
				end
				expect(Shown()).to.beTrue()
				expect(IsValid(s.Crew.Members[2].TW_Crate)).to.beTrue()
				-- They get there: a seated builder at a door front blocks neither his own way nor the carriers' (COLONY.md).
				expect(TWTest.WaitUntil(function()
					for _, member in ipairs(s.Crew.Members) do
						if not IsValid(member) or not member.TW_Seat then return false end
						local at, seat = member:GetPos(), member.TW_Seat
						if (at.x - seat.x) ^ 2 + (at.y - seat.y) ^ 2 > 128 * 128 then return false end
					end
					return true
				end, 30)).to.beTrue()
				-- Commander plans leave the crew alone: same base, no escort or garrison, still seated as the colony seats it.
				local crew = s.Crew
				for _ = 1, 3 do TW.Infantry.Plan(base, {}, nil, nil) end
				TWTest.WaitTicks(2)
				expect(crew.Base == base and crew.Escort == nil and crew.Work == s and s.Crew == crew).to.beTrue()
				expect(crew.Order == nil or crew.Order.Type ~= "garrison").to.beTrue()
				expect(Shown()).to.beTrue()
				state.RestoreWays()
				done()
			end,
			cleanup = function(state) if state.RestoreWays then state.RestoreWays() end end,
		},
		{
			name = "A refused spawn waits NO_SITE_WAIT before the next try, and a placing job outlives its base quietly",
			when = function() return TW.Colony ~= nil and TW.Colony.Tick ~= nil and TW.Ways ~= nil and TW.CV.Colony ~= nil end,
			async = true,
			coroutine = true,
			timeout = 40,
			func = function(state)
				local colony, base = Setup(state, 5000)
				-- The engine refuses the building (the edict limit, say): a reason, and no new try for NO_SITE_WAIT.
				local create = ents.Create
				state.RestoreCreate = function() ents.Create = create end
				ents.Create = function(class, ...) if class == "tw_structure" then return NULL end return create(class, ...) end
				expect(TWTest.WaitUntil(function() local s = colony.Of(base) return s ~= nil and s.Why == "no entity for hq" end, 15)).to.beTrue()
				state.RestoreCreate()
				local s = colony.Of(base)
				expect(s.NextPlace ~= nil and s.NextPlace > CurTime() + colony.NO_SITE_WAIT - 5).to.beTrue()
				TWTest.WaitUntil(function() return s.Build ~= nil end, 5) -- two timer ticks
				expect(s.Build).to.beNil()

				-- The base goes after the placing job is queued and before it first runs: the job ends without an error.
				s.NextPlace = 0
				colony.Tick(CurTime(), 0)
				local name = "colony_place_" .. s.Id
				local job = TW.Jobs[name]
				expect(job ~= nil).to.beTrue()
				TW.Jobs[name] = nil -- held back from StepJobs, which drops its name
				base:Remove()
				TWTest.WaitTicks(2)
				expect(colony.Of(base)).to.beNil()
				local ok, err = coroutine.resume(job)
				expect(ok).to.beTrue()
				expect(err).to.beNil()
				state.RestoreWays()
				done()
			end,
			cleanup = function(state)
				if state.RestoreCreate then state.RestoreCreate() end
				if state.RestoreWays then state.RestoreWays() end
			end,
		},
	},
}
