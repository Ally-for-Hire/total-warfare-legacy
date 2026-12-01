-- Capture zones: registry, auto-generation from the nav graph, and the 1 Hz capture simulation.
-- Zones are pb_zone entities so their state networks for free; manual zones persist per map,
-- auto zones are regenerated (never inside any base's exclusion radius).

PB.Zones = PB.Zones or {}
local Zones = PB.Zones
local Outdoors = PB.Nav.Outdoors -- zones belong on the surface too: dry ground under open sky

--- A player counts toward holding or contesting a zone only while they can be fought there: alive, not noclipping,
--- not spectating, not in god mode (one could otherwise freeze a zone from where nothing can touch them).
function Zones.Fightable(ply)
	if not (IsValid(ply) and ply:Alive()) then return false end
	if ply.GetMoveType and ply:GetMoveType() == MOVETYPE_NOCLIP and not (ply.InVehicle and ply:InVehicle()) then return false end -- seated players report noclip
	if ply.GetObserverMode and ply:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return false end
	if ply.HasGodMode and ply:HasGodMode() then return false end
	return true
end
Zones.Set = Zones.Set or {}

function Zones.Register(zone) Zones.Set[zone] = true end
function Zones.Unregister(zone) Zones.Set[zone] = nil end

function Zones.All()
	local out = {}
	for zone in pairs(Zones.Set) do
		if IsValid(zone) then out[#out + 1] = zone else Zones.Set[zone] = nil end
	end
	return out
end

-- A removed base owns and caps nothing (PB_BaseRemoved, fired by pb_base OnRemove).
hook.Add("PB_BaseRemoved", "PB_Zones", function(base)
	for _, zone in ipairs(Zones.All()) do
		if zone:GetOwnerBase() == base then zone:SetOwnerBase(NULL) zone:SetProgress(0) end
		if zone:GetCapBase() == base then zone:SetCapBase(NULL) end
	end
end)

function Zones.NextName()
	local used = {}
	for _, zone in ipairs(Zones.All()) do used[zone:GetZoneName()] = true end
	for _, name in ipairs(PB.ZoneNames) do
		if not used[name] then return name end
	end
	return "Zone " .. (#Zones.All() + 1)
end

function Zones.Create(pos, name, radius, manual)
	local zone = ents.Create("pb_zone")
	if not IsValid(zone) then return end
	zone:SetPos(pos)
	zone:SetManual(manual and true or false)
	if name then zone:SetZoneName(name) end
	if radius then zone:SetRadius(radius) end
	zone:Spawn()
	return zone
end

function Zones.ClearAuto()
	for _, zone in ipairs(Zones.All()) do
		-- Unregister now: Remove() takes effect at the end of the tick, and a regeneration in this same tick must not
		-- count the old zones (it would want 0 new ones and leave the map with none).
		if not zone:GetManual() then Zones.Set[zone] = nil zone:Remove() end
	end
end

-- A war's bases stand up to most of the drivable area apart (sv_netcheck.lua WarSeparation): the auto zone count grows
-- with the longest base-to-base distance past ZONE_REF_U, up to ZONE_SCALE_MAX times pb_zone_count (at most ZONE_MAX).
-- A small war (bases under ZONE_SMALL_U apart) has fewer zones in proportion, never none.
local ZONE_REF_U, ZONE_SCALE_MAX, ZONE_MAX, ZONE_SMALL_U = 11000, 2, 26, 5000
function Zones.WantCount(count, longest)
	if count <= 0 then return 0 end
	local scale = math.Clamp((longest or ZONE_REF_U) / ZONE_REF_U, 1, ZONE_SCALE_MAX)
	if longest and longest < ZONE_SMALL_U then scale = longest / ZONE_SMALL_U end
	return math.max(1, math.min(ZONE_MAX, math.floor(count * scale + 0.5)))
end

local function OutsideExclusions(pos, pad)
	for _, base in ipairs(PB.ActiveBases()) do
		local reach = base:GetExclusion() + pad
		if base:GetPos():DistToSqr(pos) < reach * reach then return false end
	end
	return true
end

--- Farthest-point sampling over the drivable component of the first base, held to a lane band between the bases (lateral
--- distance from the base-to-base line costs score) so zones sit where the factions meet instead of in map corners.
--- Runs as a budgeted scheduler job (thousands of candidates x anchors would otherwise hitch).
local Generate = function() end
function Zones.AutoGenerate()
	if not PB.Nav.Ready or #PB.ActiveBases() == 0 then return false, "nav not ready or no bases" end
	PB.Job("zones_gen", function()
		local ok, err = Generate()
		if ok == false then print("[PB] zone generation: " .. tostring(err)) end
	end)
	return true
end

function Generate()
	local nav = PB.Nav
	local bases = PB.ActiveBases()
	if not nav.Ready or #bases == 0 then return false, "nav not ready or no bases" end

	Zones.ClearAuto()
	local longest = 0
	for i = 1, #bases do for j = i + 1, #bases do longest = math.max(longest, bases[i]:GetPos():Distance(bases[j]:GetPos())) end end
	local want = Zones.WantCount(PB.CV.ZoneCount:GetInt(), longest) - #Zones.All()
	if want <= 0 then return true end

	local root = nav.Nearest(bases[1]:GetPos())
	if not root then return false, "no nav node near base" end
	-- The first base's dry piece (islands joined by water are separate), else the whole connected piece.
	local compOf = (nav.DryComp and nav.DryComp[root]) and nav.DryComp or nav.Comp
	local comp = compOf[root]
	for i = 2, #bases do
		local node = nav.Nearest(bases[i]:GetPos())
		if not node or compOf[node] ~= comp then print(string.format("[PB] zones: WARNING base %d is not in the first base's navmesh component: its vehicles cannot drive to any zone", i)) end
	end

	local centroid = Vector()
	for _, base in ipairs(bases) do centroid:Add(base:GetPos()) end
	centroid:Div(#bases)

	local exclusion = 0
	for _, base in ipairs(bases) do exclusion = math.max(exclusion, base:GetExclusion()) end
	local radius, pad, minSpacing = PB.NetCheck.ZoneFit(PB.CV.ZoneRadius:GetFloat(), longest > 0 and longest or math.huge, exclusion)
	local candidates = {}
	local stride = math.max(1, math.floor(nav.Count / 4000))
	for node = 1, nav.Count, stride do
		if compOf[node] == comp and OutsideExclusions(nav.Pos[node], pad) then
			candidates[#candidates + 1] = nav.Pos[node]
		end
	end
	if #candidates == 0 then return false, "no candidate nodes outside exclusion radii" end
	-- Under open sky only, when there is any: generated navmeshes reach under and inside maps.
	local sky = {}
	for i, point in ipairs(candidates) do
		if Outdoors(point) then sky[#sky + 1] = point end
		if i % 64 == 0 then PB.Yield() end
	end
	if #sky > 0 then candidates = sky end

	local anchors = {}
	for _, base in ipairs(bases) do anchors[#anchors + 1] = base:GetPos() end
	for _, zone in ipairs(Zones.All()) do anchors[#anchors + 1] = zone:GetPos() end

	-- Spread scale: farther-apart bases => more spread allowed.
	local spread = 4000
	for _, base in ipairs(bases) do spread = math.max(spread, base:GetPos():Distance(centroid)) end
	-- Lanes: each pair of bases spans a band; a candidate pays for its offset from the nearest band beyond LaneW.
	local lanes = {}
	for i = 1, #bases do
		for j = i + 1, #bases do
			local startPos, endPos = bases[i]:GetPos(), bases[j]:GetPos()
			lanes[#lanes + 1] = { A = startPos, D = endPos - startPos, L2 = math.max(startPos:DistToSqr(endPos), 1), W = math.max(1500, startPos:Distance(endPos) * 0.25) }
		end
	end
	local function Off(point)
		local best = math.huge
		for _, lane in ipairs(lanes) do
			local frac = math.Clamp((point - lane.A):Dot(lane.D) / lane.L2, 0, 1)
			best = math.min(best, math.max(0, point:Distance(lane.A + lane.D * frac) - lane.W))
		end
		return best
	end

	local placed = 0
	for _ = 1, want do
		local best, bestScore = nil, -math.huge
		for i = 1, #candidates do
			local candidate = candidates[i]
			local minD = math.huge
			for j = 1, #anchors do
				local distSqr = candidate:DistToSqr(anchors[j])
				if distSqr < minD then minD = distSqr end
			end
			minD = math.sqrt(minD)
			if minD >= minSpacing then
				local score = #lanes > 0 and math.min(minD, 6000) - 1.2 * Off(candidate)
					or math.min(minD, 6000) - 0.35 * math.max(0, candidate:Distance(centroid) - spread * 0.6)
				if score > bestScore then best, bestScore = candidate, score end
			end
			if i % 250 == 0 then PB.Yield() end
		end
		if not best then break end
		local zone = Zones.Create(best + Vector(0, 0, 2), nil, radius, false)
		anchors[#anchors + 1] = best
		placed = placed + 1
		local distances = {}
		for i, base in ipairs(bases) do distances[i] = string.format("%.0f", best:Distance(base:GetPos())) end
		print(string.format("[PB] zone %s at %.0f,%.0f,%.0f: %s u from bases, %.0f u outside the lane", IsValid(zone) and zone.GetZoneName and zone:GetZoneName() or "?",
			best.x, best.y, best.z, table.concat(distances, "/"), #lanes > 0 and Off(best) or 0))
	end

	print(string.format("[PB] zones: placed %d of %d wanted (%d candidate nodes in the base's navmesh component of %d nodes)", placed, want, #candidates, nav.Count))
	hook.Run("PB_ZonesChanged")
	return true, placed
end

-- Generate once nav is ready and at least one base exists (and when the first base appears).
local function MaybeAutoGenerate()
	if not PB.Nav.Ready or #PB.ActiveBases() == 0 then return end
	for _, zone in ipairs(Zones.All()) do
		if not zone:GetManual() then return end -- already have auto zones
	end
	if PB.CV.ZoneCount:GetInt() > #Zones.All() and not PB.JobRunning("zones_gen") then Zones.AutoGenerate() end
end
hook.Add("PB_NavReady", "PB_ZonesAuto", function() timer.Simple(1, MaybeAutoGenerate) end)
hook.Add("PB_BaseChanged", "PB_ZonesAuto", function() timer.Create("PB_ZonesAutoDebounce", 2, 1, MaybeAutoGenerate) end)

-- Capture simulation ---------------------------------------------------------------------------

local function SideKey(base)
	local alliance = base:GetAlliance()
	return alliance ~= 0 and ("a" .. alliance) or base
end

local Present = {}
local CONTEST_SHARE = 0.25

-- Who can be inside a zone: from the shared spatial grid (dev/docs/MODEL.md G3: a superset, the exact tests below decide),
-- or every vehicle, soldier and player when the grid is absent or the zone is wider than the grid answers.
local NU, NS, NSq, NP, ZNear = {}, {}, {}, {}, {}
local function Gather(zPos, r)
	local countU, countS, countP = 0, 0, 0
	local grid = PB.Grid
	if grid and r <= grid.MaxRange() then
		grid.Build(CurTime())
		local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
		for i = 1, grid.Near(zPos.x, zPos.y, r, ZNear) do
			local slot = ZNear[i]
			local kindOf = kind[slot]
			if kindOf == 1 then countU = countU + 1 NU[countU] = ref[slot]
			elseif kindOf == 2 then countS = countS + 1 NS[countS], NSq[countS] = ref[slot], aux[slot]
			else countP = countP + 1 NP[countP] = ref[slot] end
		end
	else
		for _, unit in ipairs(PB.Units and PB.Units.All() or {}) do countU = countU + 1 NU[countU] = unit end
		local inf = PB.Infantry
		for _, squad in ipairs(inf and inf.Squads or {}) do
			for _, member in ipairs(squad.Members) do countS = countS + 1 NS[countS], NSq[countS] = member, squad end
		end
		for _, ply in ipairs(player.GetAll()) do countP = countP + 1 NP[countP] = ply end
	end
	for i = countU + 1, #NU do NU[i] = nil end
	for i = countS + 1, #NS do NS[i], NSq[i] = nil, nil end
	for i = countP + 1, #NP do NP[i] = nil end
	return countU, countS, countP
end

timer.Create("PB_ZonesCapture", 1, 0, function()
	if not PB.CV.Enabled:GetBool() then return end
	local capTime = PB.CV.CaptureTime:GetFloat()
	local allZones = Zones.All()
	if #allZones == 0 then return end

	for _, zone in ipairs(allZones) do
		local zPos, r = zone:GetPos(), zone:GetRadius()
		local r2 = r * r
		table.Empty(Present)
		local nUn, nSn, nPn = Gather(zPos, r)

		-- Power per side (alliance), and the strongest base inside each side.
		for i = 1, nUn do
			local unit = NU[i]
			if unit.Alive and unit.Activated ~= false and unit.Pos and unit.Pos:DistToSqr(zPos) < r2 and IsValid(unit.Base) then -- not while still being pasted
				local key = SideKey(unit.Base)
				local side = Present[key]
				if not side then side = { Power = 0, Best = unit.Base, BestPower = 0, ByBase = {} } Present[key] = side end
				side.Power = side.Power + 1
				side.ByBase[unit.Base] = (side.ByBase[unit.Base] or 0) + 1
				if side.ByBase[unit.Base] > side.BestPower then side.Best, side.BestPower = unit.Base, side.ByBase[unit.Base] end
			end
		end
		-- Infantry count a quarter vehicle each toward capture.
		for i = 1, nSn do
			local member, squad = NS[i], NSq[i]
			if IsValid(member) and IsValid(squad.Base) and member:GetPos():DistToSqr(zPos) < r2 then
				local key = SideKey(squad.Base)
				local side = Present[key]
				if not side then side = { Power = 0, Best = squad.Base, BestPower = 0, ByBase = {} } Present[key] = side end
				side.Power = side.Power + 0.25
			end
		end
		for i = 1, nPn do
			local ply = NP[i]
			local base = Zones.Fightable(ply) and PB.PlayerBase(ply)
			if base and ply:GetPos():DistToSqr(zPos) < r2 then
				local key = SideKey(base)
				local side = Present[key]
				if not side then side = { Power = 0, Best = base, BestPower = 0, ByBase = {} } Present[key] = side end
				side.Power = side.Power + 1
			end
		end

		-- A contest needs comparable power: a side under CONTEST_SHARE of the strongest one does not freeze the zone (one
		-- soldier cannot stall four tanks); the strongest side then captures with what it has beyond the opposition.
		local sides, strongest, runnerUp = 0, nil, nil
		for _, side in pairs(Present) do
			sides = sides + 1
			if not strongest or side.Power > strongest.Power then runnerUp, strongest = strongest, side
			elseif not runnerUp or side.Power > runnerUp.Power then runnerUp = side end
		end
		if sides > 1 and runnerUp.Power < strongest.Power * CONTEST_SHARE then
			sides = 1
			strongest = { Power = strongest.Power - runnerUp.Power, Best = strongest.Best }
		end

		zone:SetContested(sides > 1)
		if sides == 1 then
			local owner, cap = zone:GetOwnerBase(), zone:GetCapBase()
			local rate = math.sqrt(math.min(math.max(strongest.Power, 0.25), 4)) / capTime
			local progress = zone:GetProgress()

			local ownerFriendly = IsValid(owner) and not PB.BasesHostile(owner, strongest.Best)
			if ownerFriendly then
				zone:SetProgress(math.min(1, progress + rate))
				zone:SetCapBase(owner)
			elseif IsValid(owner) then
				-- Neutralize the enemy hold first.
				progress = progress - rate
				if progress <= 0 then
					zone:SetOwnerBase(NULL)
					zone:SetCapBase(strongest.Best)
					zone:SetProgress(0)
					hook.Run("PB_ZoneLost", zone, owner)
				else
					zone:SetProgress(progress)
				end
			else
				if not IsValid(cap) or PB.BasesHostile(cap, strongest.Best) then
					zone:SetCapBase(strongest.Best)
					progress = 0
				end
				progress = progress + rate
				if progress >= 1 then
					zone:SetProgress(1)
					zone:SetOwnerBase(zone:GetCapBase())
					hook.Run("PB_ZoneCaptured", zone, zone:GetCapBase())
				else
					zone:SetProgress(progress)
				end
			end
		elseif sides == 0 and not IsValid(zone:GetOwnerBase()) and zone:GetProgress() > 0 then
			zone:SetProgress(math.max(0, zone:GetProgress() - 0.5 / capTime)) -- abandoned partial caps decay
		end
	end

	-- Per-base zone counts (drives income and the base HUD).
	local held = {}
	for _, zone in ipairs(allZones) do
		local owner = zone:GetOwnerBase()
		if IsValid(owner) then held[owner] = (held[owner] or 0) + 1 end
	end
	for _, base in ipairs(PB.ActiveBases()) do base:SetZonesHeld(held[base] or 0) end
end)

hook.Add("PB_ZoneCaptured", "PB_Notify", function(zone, base)
	if PB.Notify and IsValid(base) then PB.Notify(base:GetFactionName() .. " captured " .. zone:GetZoneName(), base:GetColorObj()) end
end)
