-- Capture zones: registry, auto-generation from the nav graph, and the 1 Hz capture simulation.
-- Zones are pb_zone entities so their state networks for free; manual zones persist per map,
-- auto zones are regenerated (never inside any base's exclusion radius).

PB.Zones = PB.Zones or {}
local Zones = PB.Zones

--- A player counts toward holding or contesting a zone only while they can be fought there: alive, not noclipping,
--- not spectating, not in god mode (one could otherwise freeze a zone from where nothing can touch them).
function Zones.Fightable(P)
	if not (IsValid(P) and P:Alive()) then return false end
	if P.GetMoveType and P:GetMoveType() == MOVETYPE_NOCLIP then return false end
	if P.GetObserverMode and P:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return false end
	if P.HasGodMode and P:HasGodMode() then return false end
	return true
end
Zones.Set = Zones.Set or {}

function Zones.Register(Z) Zones.Set[Z] = true end
function Zones.Unregister(Z) Zones.Set[Z] = nil end

function Zones.All()
	local Out = {}
	for Z in pairs(Zones.Set) do
		if IsValid(Z) then Out[#Out + 1] = Z else Zones.Set[Z] = nil end
	end
	return Out
end

function Zones.NextName()
	local Used = {}
	for _, Z in ipairs(Zones.All()) do Used[Z:GetZoneName()] = true end
	for _, Name in ipairs(PB.ZoneNames) do
		if not Used[Name] then return Name end
	end
	return "Zone " .. (#Zones.All() + 1)
end

function Zones.Create(Pos, Name, Radius, Manual)
	local Z = ents.Create("pb_zone")
	if not IsValid(Z) then return end
	Z:SetPos(Pos)
	Z:SetManual(Manual and true or false)
	if Name then Z:SetZoneName(Name) end
	if Radius then Z:SetRadius(Radius) end
	Z:Spawn()
	return Z
end

function Zones.ClearAuto()
	for _, Z in ipairs(Zones.All()) do
		-- Unregister now: Remove() takes effect at the end of the tick, and a regeneration in this same tick must not
		-- count the old zones (it would want 0 new ones and leave the map with none).
		if not Z:GetManual() then Zones.Set[Z] = nil Z:Remove() end
	end
end

local function OutsideExclusions(Pos, Pad)
	for _, Base in ipairs(PB.ActiveBases()) do
		local R = Base:GetExclusion() + Pad
		if Base:GetPos():DistToSqr(Pos) < R * R then return false end
	end
	return true
end

--- Farthest-point sampling over the drivable component of the first base, held to a lane band between the bases (lateral
--- distance from the base-to-base line costs score) so zones sit where the factions meet instead of in map corners.
--- Runs as a budgeted scheduler job (thousands of candidates x anchors would otherwise hitch).
local Generate = function() end
function Zones.AutoGenerate()
	if not PB.Nav.Ready or #PB.ActiveBases() == 0 then return false, "nav not ready or no bases" end
	PB.Sched.Job("zones_gen", function()
		local Ok, Err = Generate()
		if Ok == false then print("[PB] zone generation: " .. tostring(Err)) end
	end)
	return true
end

function Generate()
	local Nav = PB.Nav
	local Bases = PB.ActiveBases()
	if not Nav.Ready or #Bases == 0 then return false, "nav not ready or no bases" end

	Zones.ClearAuto()
	local Want = PB.CV.ZoneCount:GetInt() - #Zones.All()
	if Want <= 0 then return true end

	local Root = Nav.Nearest(Bases[1]:GetPos())
	if not Root then return false, "no nav node near base" end
	-- The first base's dry piece (islands joined by water are separate), else the whole connected piece.
	local CompOf = (Nav.DryComp and Nav.DryComp[Root]) and Nav.DryComp or Nav.Comp
	local Comp = CompOf[Root]
	for I = 2, #Bases do
		local N = Nav.Nearest(Bases[I]:GetPos())
		if not N or CompOf[N] ~= Comp then print(string.format("[PB] zones: WARNING base %d is not in the first base's navmesh component: its vehicles cannot drive to any zone", I)) end
	end

	local Centroid = Vector()
	for _, B in ipairs(Bases) do Centroid:Add(B:GetPos()) end
	Centroid:Div(#Bases)

	local Radius = PB.CV.ZoneRadius:GetFloat()
	local Candidates = {}
	local Stride = math.max(1, math.floor(Nav.Count / 4000))
	for N = 1, Nav.Count, Stride do
		if CompOf[N] == Comp and OutsideExclusions(Nav.Pos[N], Radius) then
			Candidates[#Candidates + 1] = Nav.Pos[N]
		end
	end
	if #Candidates == 0 then return false, "no candidate nodes outside exclusion radii" end
	-- Under open sky only, when there is any: generated navmeshes reach under and inside maps.
	local Sky = {}
	local SkyTr, Up = { mask = MASK_SOLID_BRUSHONLY, output = {} }, Vector(0, 0, 32768)
	for I, P in ipairs(Candidates) do
		SkyTr.start, SkyTr.endpos = P + Vector(0, 0, 40), P + Up
		util.TraceLine(SkyTr)
		local Dry = not util.PointContents or bit.band(util.PointContents(P + Vector(0, 0, 24)) or 0, CONTENTS_WATER) == 0
		-- A real skybox hit only: a trace that hits nothing left the world (a point under the map).
		if Dry and SkyTr.output.HitSky == true and not SkyTr.output.StartSolid then Sky[#Sky + 1] = P end
		if I % 64 == 0 then PB.Sched.Yield() end
	end
	if #Sky > 0 then Candidates = Sky end

	local Anchors = {}
	for _, B in ipairs(Bases) do Anchors[#Anchors + 1] = B:GetPos() end
	for _, Z in ipairs(Zones.All()) do Anchors[#Anchors + 1] = Z:GetPos() end

	-- Spread scale: farther-apart bases => more spread allowed.
	local Spread = 4000
	for _, B in ipairs(Bases) do Spread = math.max(Spread, B:GetPos():Distance(Centroid)) end
	local MinSpacing = math.max(Radius * 2.4, 1400)
	-- Lanes: each pair of bases spans a band; a candidate pays for its offset from the nearest band beyond LaneW.
	local Lanes = {}
	for I = 1, #Bases do
		for J = I + 1, #Bases do
			local A, B = Bases[I]:GetPos(), Bases[J]:GetPos()
			Lanes[#Lanes + 1] = { A = A, D = B - A, L2 = math.max(A:DistToSqr(B), 1), W = math.max(1500, A:Distance(B) * 0.25) }
		end
	end
	local function Off(P)
		local Best = math.huge
		for _, L in ipairs(Lanes) do
			local T = math.Clamp((P - L.A):Dot(L.D) / L.L2, 0, 1)
			Best = math.min(Best, math.max(0, P:Distance(L.A + L.D * T) - L.W))
		end
		return Best
	end

	local Placed = 0
	for _ = 1, Want do
		local Best, BestScore = nil, -math.huge
		for I = 1, #Candidates do
			local P = Candidates[I]
			local MinD = math.huge
			for J = 1, #Anchors do
				local D = P:DistToSqr(Anchors[J])
				if D < MinD then MinD = D end
			end
			MinD = math.sqrt(MinD)
			if MinD >= MinSpacing then
				local Score = #Lanes > 0 and math.min(MinD, 6000) - 1.2 * Off(P)
					or math.min(MinD, 6000) - 0.35 * math.max(0, P:Distance(Centroid) - Spread * 0.6)
				if Score > BestScore then Best, BestScore = P, Score end
			end
			if I % 250 == 0 then PB.Sched.Yield() end
		end
		if not Best then break end
		local Z = Zones.Create(Best + Vector(0, 0, 2), nil, Radius, false)
		Anchors[#Anchors + 1] = Best
		Placed = Placed + 1
		local Ds = {}
		for I, B in ipairs(Bases) do Ds[I] = string.format("%.0f", Best:Distance(B:GetPos())) end
		print(string.format("[PB] zone %s at %.0f,%.0f,%.0f: %s u from bases, %.0f u outside the lane", IsValid(Z) and Z.GetZoneName and Z:GetZoneName() or "?",
			Best.x, Best.y, Best.z, table.concat(Ds, "/"), #Lanes > 0 and Off(Best) or 0))
	end

	print(string.format("[PB] zones: placed %d of %d wanted (%d candidate nodes in the base's navmesh component of %d nodes)", Placed, Want, #Candidates, Nav.Count))
	hook.Run("PB_ZonesChanged")
	return true, Placed
end

-- Generate once nav is ready and at least one base exists (and when the first base appears).
local function MaybeAutoGenerate()
	if not PB.Nav.Ready or #PB.ActiveBases() == 0 then return end
	for _, Z in ipairs(Zones.All()) do
		if not Z:GetManual() then return end -- already have auto zones
	end
	if PB.CV.ZoneCount:GetInt() > #Zones.All() and not PB.Sched.JobRunning("zones_gen") then Zones.AutoGenerate() end
end
hook.Add("PB_NavReady", "PB_ZonesAuto", function() timer.Simple(1, MaybeAutoGenerate) end)
hook.Add("PB_BaseChanged", "PB_ZonesAuto", function() timer.Create("PB_ZonesAutoDebounce", 2, 1, MaybeAutoGenerate) end)

-- Capture simulation ---------------------------------------------------------------------------

local function SideKey(Base)
	local A = Base:GetAlliance()
	return A ~= 0 and ("a" .. A) or Base
end

local Present = {}
local CONTEST_SHARE = 0.25

-- Who can be inside a zone: from the shared spatial grid (docs/MODEL.md G3: a superset, the exact tests below decide),
-- or every vehicle, soldier and player when the grid is absent or the zone is wider than the grid answers.
local NU, NS, NSq, NP, ZNear = {}, {}, {}, {}, {}
local function Gather(ZPos, R)
	local U, S, P = 0, 0, 0
	local Grid = PB.Grid
	if Grid and R <= Grid.MaxRange() then
		Grid.Build(CurTime())
		local Kind, Ref, Aux = Grid.Kind, Grid.Ref, Grid.Aux
		for I = 1, Grid.Near(ZPos.x, ZPos.y, R, ZNear) do
			local Slot = ZNear[I]
			local K = Kind[Slot]
			if K == 1 then U = U + 1 NU[U] = Ref[Slot]
			elseif K == 2 then S = S + 1 NS[S], NSq[S] = Ref[Slot], Aux[Slot]
			else P = P + 1 NP[P] = Ref[Slot] end
		end
	else
		for _, X in ipairs(PB.Units and PB.Units.All() or {}) do U = U + 1 NU[U] = X end
		local Inf = PB.Infantry
		for _, Sq in ipairs(Inf and Inf.Squads or {}) do
			for _, N in ipairs(Sq.Members) do S = S + 1 NS[S], NSq[S] = N, Sq end
		end
		for _, X in ipairs(player.GetAll()) do P = P + 1 NP[P] = X end
	end
	for I = U + 1, #NU do NU[I] = nil end
	for I = S + 1, #NS do NS[I], NSq[I] = nil, nil end
	for I = P + 1, #NP do NP[I] = nil end
	return U, S, P
end

PB.Sched.Every("zones_capture", 1, function()
	local CapTime = PB.CV.CaptureTime:GetFloat()
	local AllZones = Zones.All()
	if #AllZones == 0 then return end

	for _, Z in ipairs(AllZones) do
		local ZPos, R = Z:GetPos(), Z:GetRadius()
		local R2 = R * R
		table.Empty(Present)
		local NUn, NSn, NPn = Gather(ZPos, R)

		-- Power per side (alliance), and the strongest base inside each side.
		for I = 1, NUn do
			local U = NU[I]
			if U.Alive and U.Activated ~= false and U.Pos and U.Pos:DistToSqr(ZPos) < R2 and IsValid(U.Base) then -- not while still being pasted
				local Key = SideKey(U.Base)
				local S = Present[Key]
				if not S then S = { Power = 0, Best = U.Base, BestPower = 0, ByBase = {} } Present[Key] = S end
				S.Power = S.Power + 1
				S.ByBase[U.Base] = (S.ByBase[U.Base] or 0) + 1
				if S.ByBase[U.Base] > S.BestPower then S.Best, S.BestPower = U.Base, S.ByBase[U.Base] end
			end
		end
		-- Infantry count a quarter vehicle each toward capture.
		for I = 1, NSn do
			local N, Sq = NS[I], NSq[I]
			if IsValid(N) and IsValid(Sq.Base) and N:GetPos():DistToSqr(ZPos) < R2 then
				local Key = SideKey(Sq.Base)
				local S = Present[Key]
				if not S then S = { Power = 0, Best = Sq.Base, BestPower = 0, ByBase = {} } Present[Key] = S end
				S.Power = S.Power + 0.25
			end
		end
		for I = 1, NPn do
			local P = NP[I]
			local Base = Zones.Fightable(P) and PB.PlayerBase(P)
			if Base and P:GetPos():DistToSqr(ZPos) < R2 then
				local Key = SideKey(Base)
				local S = Present[Key]
				if not S then S = { Power = 0, Best = Base, BestPower = 0, ByBase = {} } Present[Key] = S end
				S.Power = S.Power + 1
			end
		end

		-- A contest needs comparable power: a side under CONTEST_SHARE of the strongest one does not freeze the zone (one
		-- soldier cannot stall four tanks); the strongest side then captures with what it has beyond the opposition.
		local Sides, Only, Second = 0, nil, nil
		for _, S in pairs(Present) do
			Sides = Sides + 1
			if not Only or S.Power > Only.Power then Second, Only = Only, S
			elseif not Second or S.Power > Second.Power then Second = S end
		end
		if Sides > 1 and Second.Power < Only.Power * CONTEST_SHARE then
			Sides = 1
			Only = { Power = Only.Power - Second.Power, Best = Only.Best }
		end

		Z:SetContested(Sides > 1)
		if Sides == 1 then
			local Owner, Cap = Z:GetOwnerBase(), Z:GetCapBase()
			local Rate = math.sqrt(math.min(math.max(Only.Power, 0.25), 4)) / CapTime
			local Progress = Z:GetProgress()

			local OwnerFriendly = IsValid(Owner) and not PB.BasesHostile(Owner, Only.Best)
			if OwnerFriendly then
				Z:SetProgress(math.min(1, Progress + Rate))
				Z:SetCapBase(Owner)
			elseif IsValid(Owner) then
				-- Neutralize the enemy hold first.
				Progress = Progress - Rate
				if Progress <= 0 then
					Z:SetOwnerBase(NULL)
					Z:SetCapBase(Only.Best)
					Z:SetProgress(0)
					hook.Run("PB_ZoneLost", Z, Owner)
				else
					Z:SetProgress(Progress)
				end
			else
				if not IsValid(Cap) or PB.BasesHostile(Cap, Only.Best) then
					Z:SetCapBase(Only.Best)
					Progress = 0
				end
				Progress = Progress + Rate
				if Progress >= 1 then
					Z:SetProgress(1)
					Z:SetOwnerBase(Z:GetCapBase())
					hook.Run("PB_ZoneCaptured", Z, Z:GetCapBase())
				else
					Z:SetProgress(Progress)
				end
			end
		elseif Sides == 0 and not IsValid(Z:GetOwnerBase()) and Z:GetProgress() > 0 then
			Z:SetProgress(math.max(0, Z:GetProgress() - 0.5 / CapTime)) -- abandoned partial caps decay
		end
	end

	-- Per-base zone counts (drives income and the base HUD).
	local Held = {}
	for _, Z in ipairs(AllZones) do
		local O = Z:GetOwnerBase()
		if IsValid(O) then Held[O] = (Held[O] or 0) + 1 end
	end
	for _, Base in ipairs(PB.ActiveBases()) do Base:SetZonesHeld(Held[Base] or 0) end
end)

hook.Add("PB_ZoneCaptured", "PB_Notify", function(Z, Base)
	if PB.Notify and IsValid(Base) then PB.Notify(Base:GetFactionName() .. " captured " .. Z:GetZoneName(), Base:GetColorObj()) end
end)
