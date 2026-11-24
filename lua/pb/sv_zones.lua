-- Capture zones: registry, auto-generation from the nav graph, and the 1 Hz capture simulation.
-- Zones are pb_zone entities so their state networks for free; manual zones persist per map,
-- auto zones are regenerated (never inside any base's exclusion radius).

PB.Zones = PB.Zones or {}
local Zones = PB.Zones
local Outdoors = PB.Nav.Outdoors -- zones belong on the surface too: dry ground under open sky

--- A player counts toward holding or contesting a zone only while they can be fought there: alive, not noclipping,
--- not spectating, not in god mode (one could otherwise freeze a zone from where nothing can touch them).
function Zones.Fightable(p)
	if not (IsValid(p) and p:Alive()) then return false end
	if p.GetMoveType and p:GetMoveType() == MOVETYPE_NOCLIP then return false end
	if p.GetObserverMode and p:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return false end
	if p.HasGodMode and p:HasGodMode() then return false end
	return true
end
Zones.Set = Zones.Set or {}

function Zones.Register(z) Zones.Set[z] = true end
function Zones.Unregister(z) Zones.Set[z] = nil end

function Zones.All()
	local out = {}
	for z in pairs(Zones.Set) do
		if IsValid(z) then out[#out + 1] = z else Zones.Set[z] = nil end
	end
	return out
end

-- A removed base owns and caps nothing (PB_BaseRemoved, fired by pb_base OnRemove).
hook.Add("PB_BaseRemoved", "PB_Zones", function(base)
	for _, z in ipairs(Zones.All()) do
		if z:GetOwnerBase() == base then z:SetOwnerBase(NULL) z:SetProgress(0) end
		if z:GetCapBase() == base then z:SetCapBase(NULL) end
	end
end)

function Zones.NextName()
	local used = {}
	for _, z in ipairs(Zones.All()) do used[z:GetZoneName()] = true end
	for _, name in ipairs(PB.ZoneNames) do
		if not used[name] then return name end
	end
	return "Zone " .. (#Zones.All() + 1)
end

function Zones.Create(pos, name, radius, manual)
	local z = ents.Create("pb_zone")
	if not IsValid(z) then return end
	z:SetPos(pos)
	z:SetManual(manual and true or false)
	if name then z:SetZoneName(name) end
	if radius then z:SetRadius(radius) end
	z:Spawn()
	return z
end

function Zones.ClearAuto()
	for _, z in ipairs(Zones.All()) do
		-- Unregister now: Remove() takes effect at the end of the tick, and a regeneration in this same tick must not
		-- count the old zones (it would want 0 new ones and leave the map with none).
		if not z:GetManual() then Zones.Set[z] = nil z:Remove() end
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
		local r = base:GetExclusion() + pad
		if base:GetPos():DistToSqr(pos) < r * r then return false end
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
		local n = nav.Nearest(bases[i]:GetPos())
		if not n or compOf[n] ~= comp then print(string.format("[PB] zones: WARNING base %d is not in the first base's navmesh component: its vehicles cannot drive to any zone", i)) end
	end

	local centroid = Vector()
	for _, b in ipairs(bases) do centroid:Add(b:GetPos()) end
	centroid:Div(#bases)

	local exclusion = 0
	for _, b in ipairs(bases) do exclusion = math.max(exclusion, b:GetExclusion()) end
	local radius, pad, minSpacing = PB.NetCheck.ZoneFit(PB.CV.ZoneRadius:GetFloat(), longest > 0 and longest or math.huge, exclusion)
	local candidates = {}
	local stride = math.max(1, math.floor(nav.Count / 4000))
	for n = 1, nav.Count, stride do
		if compOf[n] == comp and OutsideExclusions(nav.Pos[n], pad) then
			candidates[#candidates + 1] = nav.Pos[n]
		end
	end
	if #candidates == 0 then return false, "no candidate nodes outside exclusion radii" end
	-- Under open sky only, when there is any: generated navmeshes reach under and inside maps.
	local sky = {}
	for i, p in ipairs(candidates) do
		if Outdoors(p) then sky[#sky + 1] = p end
		if i % 64 == 0 then PB.Sched.Yield() end
	end
	if #sky > 0 then candidates = sky end

	local anchors = {}
	for _, b in ipairs(bases) do anchors[#anchors + 1] = b:GetPos() end
	for _, z in ipairs(Zones.All()) do anchors[#anchors + 1] = z:GetPos() end

	-- Spread scale: farther-apart bases => more spread allowed.
	local spread = 4000
	for _, b in ipairs(bases) do spread = math.max(spread, b:GetPos():Distance(centroid)) end
	-- Lanes: each pair of bases spans a band; a candidate pays for its offset from the nearest band beyond LaneW.
	local lanes = {}
	for i = 1, #bases do
		for j = i + 1, #bases do
			local a, b = bases[i]:GetPos(), bases[j]:GetPos()
			lanes[#lanes + 1] = { A = a, D = b - a, L2 = math.max(a:DistToSqr(b), 1), W = math.max(1500, a:Distance(b) * 0.25) }
		end
	end
	local function Off(p)
		local best = math.huge
		for _, l in ipairs(lanes) do
			local t = math.Clamp((p - l.A):Dot(l.D) / l.L2, 0, 1)
			best = math.min(best, math.max(0, p:Distance(l.A + l.D * t) - l.W))
		end
		return best
	end

	local placed = 0
	for _ = 1, want do
		local best, bestScore = nil, -math.huge
		for i = 1, #candidates do
			local p = candidates[i]
			local minD = math.huge
			for j = 1, #anchors do
				local d = p:DistToSqr(anchors[j])
				if d < minD then minD = d end
			end
			minD = math.sqrt(minD)
			if minD >= minSpacing then
				local score = #lanes > 0 and math.min(minD, 6000) - 1.2 * Off(p)
					or math.min(minD, 6000) - 0.35 * math.max(0, p:Distance(centroid) - spread * 0.6)
				if score > bestScore then best, bestScore = p, score end
			end
			if i % 250 == 0 then PB.Sched.Yield() end
		end
		if not best then break end
		local z = Zones.Create(best + Vector(0, 0, 2), nil, radius, false)
		anchors[#anchors + 1] = best
		placed = placed + 1
		local ds = {}
		for i, b in ipairs(bases) do ds[i] = string.format("%.0f", best:Distance(b:GetPos())) end
		print(string.format("[PB] zone %s at %.0f,%.0f,%.0f: %s u from bases, %.0f u outside the lane", IsValid(z) and z.GetZoneName and z:GetZoneName() or "?",
			best.x, best.y, best.z, table.concat(ds, "/"), #lanes > 0 and Off(best) or 0))
	end

	print(string.format("[PB] zones: placed %d of %d wanted (%d candidate nodes in the base's navmesh component of %d nodes)", placed, want, #candidates, nav.Count))
	hook.Run("PB_ZonesChanged")
	return true, placed
end

-- Generate once nav is ready and at least one base exists (and when the first base appears).
local function MaybeAutoGenerate()
	if not PB.Nav.Ready or #PB.ActiveBases() == 0 then return end
	for _, z in ipairs(Zones.All()) do
		if not z:GetManual() then return end -- already have auto zones
	end
	if PB.CV.ZoneCount:GetInt() > #Zones.All() and not PB.Sched.JobRunning("zones_gen") then Zones.AutoGenerate() end
end
hook.Add("PB_NavReady", "PB_ZonesAuto", function() timer.Simple(1, MaybeAutoGenerate) end)
hook.Add("PB_BaseChanged", "PB_ZonesAuto", function() timer.Create("PB_ZonesAutoDebounce", 2, 1, MaybeAutoGenerate) end)

-- Capture simulation ---------------------------------------------------------------------------

local function SideKey(base)
	local a = base:GetAlliance()
	return a ~= 0 and ("a" .. a) or base
end

local Present = {}
local CONTEST_SHARE = 0.25

-- Who can be inside a zone: from the shared spatial grid (dev/docs/MODEL.md G3: a superset, the exact tests below decide),
-- or every vehicle, soldier and player when the grid is absent or the zone is wider than the grid answers.
local NU, NS, NSq, NP, ZNear = {}, {}, {}, {}, {}
local function Gather(zPos, r)
	local u, s, p = 0, 0, 0
	local grid = PB.Grid
	if grid and r <= grid.MaxRange() then
		grid.Build(CurTime())
		local kind, ref, aux = grid.Kind, grid.Ref, grid.Aux
		for i = 1, grid.Near(zPos.x, zPos.y, r, ZNear) do
			local slot = ZNear[i]
			local k = kind[slot]
			if k == 1 then u = u + 1 NU[u] = ref[slot]
			elseif k == 2 then s = s + 1 NS[s], NSq[s] = ref[slot], aux[slot]
			else p = p + 1 NP[p] = ref[slot] end
		end
	else
		for _, x in ipairs(PB.Units and PB.Units.All() or {}) do u = u + 1 NU[u] = x end
		local inf = PB.Infantry
		for _, sq in ipairs(inf and inf.Squads or {}) do
			for _, n in ipairs(sq.Members) do s = s + 1 NS[s], NSq[s] = n, sq end
		end
		for _, x in ipairs(player.GetAll()) do p = p + 1 NP[p] = x end
	end
	for i = u + 1, #NU do NU[i] = nil end
	for i = s + 1, #NS do NS[i], NSq[i] = nil, nil end
	for i = p + 1, #NP do NP[i] = nil end
	return u, s, p
end

PB.Sched.Every("zones_capture", 1, function()
	local capTime = PB.CV.CaptureTime:GetFloat()
	local allZones = Zones.All()
	if #allZones == 0 then return end

	for _, z in ipairs(allZones) do
		local zPos, r = z:GetPos(), z:GetRadius()
		local r2 = r * r
		table.Empty(Present)
		local nUn, nSn, nPn = Gather(zPos, r)

		-- Power per side (alliance), and the strongest base inside each side.
		for i = 1, nUn do
			local u = NU[i]
			if u.Alive and u.Activated ~= false and u.Pos and u.Pos:DistToSqr(zPos) < r2 and IsValid(u.Base) then -- not while still being pasted
				local key = SideKey(u.Base)
				local s = Present[key]
				if not s then s = { Power = 0, Best = u.Base, BestPower = 0, ByBase = {} } Present[key] = s end
				s.Power = s.Power + 1
				s.ByBase[u.Base] = (s.ByBase[u.Base] or 0) + 1
				if s.ByBase[u.Base] > s.BestPower then s.Best, s.BestPower = u.Base, s.ByBase[u.Base] end
			end
		end
		-- Infantry count a quarter vehicle each toward capture.
		for i = 1, nSn do
			local n, sq = NS[i], NSq[i]
			if IsValid(n) and IsValid(sq.Base) and n:GetPos():DistToSqr(zPos) < r2 then
				local key = SideKey(sq.Base)
				local s = Present[key]
				if not s then s = { Power = 0, Best = sq.Base, BestPower = 0, ByBase = {} } Present[key] = s end
				s.Power = s.Power + 0.25
			end
		end
		for i = 1, nPn do
			local p = NP[i]
			local base = Zones.Fightable(p) and PB.PlayerBase(p)
			if base and p:GetPos():DistToSqr(zPos) < r2 then
				local key = SideKey(base)
				local s = Present[key]
				if not s then s = { Power = 0, Best = base, BestPower = 0, ByBase = {} } Present[key] = s end
				s.Power = s.Power + 1
			end
		end

		-- A contest needs comparable power: a side under CONTEST_SHARE of the strongest one does not freeze the zone (one
		-- soldier cannot stall four tanks); the strongest side then captures with what it has beyond the opposition.
		local sides, only, second = 0, nil, nil
		for _, s in pairs(Present) do
			sides = sides + 1
			if not only or s.Power > only.Power then second, only = only, s
			elseif not second or s.Power > second.Power then second = s end
		end
		if sides > 1 and second.Power < only.Power * CONTEST_SHARE then
			sides = 1
			only = { Power = only.Power - second.Power, Best = only.Best }
		end

		z:SetContested(sides > 1)
		if sides == 1 then
			local owner, cap = z:GetOwnerBase(), z:GetCapBase()
			local rate = math.sqrt(math.min(math.max(only.Power, 0.25), 4)) / capTime
			local progress = z:GetProgress()

			local ownerFriendly = IsValid(owner) and not PB.BasesHostile(owner, only.Best)
			if ownerFriendly then
				z:SetProgress(math.min(1, progress + rate))
				z:SetCapBase(owner)
			elseif IsValid(owner) then
				-- Neutralize the enemy hold first.
				progress = progress - rate
				if progress <= 0 then
					z:SetOwnerBase(NULL)
					z:SetCapBase(only.Best)
					z:SetProgress(0)
					hook.Run("PB_ZoneLost", z, owner)
				else
					z:SetProgress(progress)
				end
			else
				if not IsValid(cap) or PB.BasesHostile(cap, only.Best) then
					z:SetCapBase(only.Best)
					progress = 0
				end
				progress = progress + rate
				if progress >= 1 then
					z:SetProgress(1)
					z:SetOwnerBase(z:GetCapBase())
					hook.Run("PB_ZoneCaptured", z, z:GetCapBase())
				else
					z:SetProgress(progress)
				end
			end
		elseif sides == 0 and not IsValid(z:GetOwnerBase()) and z:GetProgress() > 0 then
			z:SetProgress(math.max(0, z:GetProgress() - 0.5 / capTime)) -- abandoned partial caps decay
		end
	end

	-- Per-base zone counts (drives income and the base HUD).
	local held = {}
	for _, z in ipairs(allZones) do
		local o = z:GetOwnerBase()
		if IsValid(o) then held[o] = (held[o] or 0) + 1 end
	end
	for _, base in ipairs(PB.ActiveBases()) do base:SetZonesHeld(held[base] or 0) end
end)

hook.Add("PB_ZoneCaptured", "PB_Notify", function(z, base)
	if PB.Notify and IsValid(base) then PB.Notify(base:GetFactionName() .. " captured " .. z:GetZoneName(), base:GetColorObj()) end
end)
