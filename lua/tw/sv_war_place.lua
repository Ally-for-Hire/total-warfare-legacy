-- Where a war goes (review P1-5; the war flow is sv_war.lua): open ground on the navigation graph and the bases (the
-- ground between them is territory, sv_sectors.lua). War.Place(ply, count, add, useNav) makes the bases; War.Tag marks a base as the war's own.

TW.War = TW.War or {}
local War = TW.War
local NC = TW.NetCheck

-- Placement ----------------------------------------------------------------------------------------------------------

local DownTrace = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local HULL_HALF = 70
local HullTrace = { mask = MASK_SOLID, mins = Vector(-HULL_HALF, -HULL_HALF, 4), maxs = Vector(HULL_HALF, HULL_HALF, 120), output = {} }

--- Dry, clear ground at (or just under/over) Pos no steeper than MinNz (default 0.9). Returns the ground position, or
--- nil and why (NC.GroundWhy).
local function Ground(pos, minNz)
	-- From under whatever is over the spot (a ceiling: a site inside a building), else from 160 u up.
	DownTrace.start, DownTrace.endpos = pos + Vector(0, 0, 8), pos + Vector(0, 0, 160)
	local up = util.TraceLine(DownTrace)
	local top, bottom = NC.LegProbe(pos.z, up.Hit and not up.StartSolid and up.HitPos.z or nil, 160)
	DownTrace.start, DownTrace.endpos = Vector(pos.x, pos.y, top), Vector(pos.x, pos.y, bottom)
	local r = util.TraceLine(DownTrace)
	local why = NC.GroundWhy(r.Hit, r.HitSky, r.StartSolid, r.HitNormal.z, false, false, minNz or 0.9)
	if why then return nil, why end
	local g = r.HitPos
	local wet = bit.band(util.PointContents(g + Vector(0, 0, 24)), CONTENTS_WATER) ~= 0
	if wet then return nil, "wet" end
	local lift = NC.HullLift(r.HitNormal.z, HULL_HALF)
	HullTrace.mins:SetUnpacked(-HULL_HALF, -HULL_HALF, lift)
	HullTrace.maxs:SetUnpacked(HULL_HALF, HULL_HALF, lift + 116)
	HullTrace.start, HullTrace.endpos = g, g
	local h = util.TraceHull(HullTrace)
	if h.StartSolid or h.Hit then
		if not War.FirstBlock then
			local e = h.Entity
			local up = util.TraceLine({ start = g + Vector(0, 0, 2), endpos = g + Vector(0, 0, 400), mask = MASK_SOLID })
			local small = util.TraceHull({ start = g, endpos = g, mins = Vector(-8, -8, lift), maxs = Vector(8, 8, lift + 16), mask = MASK_SOLID })
			War.FirstBlock = string.format("%s at %d %d %d%s; nz %.2f lift %.0f, contents %d / %d, ceiling %.0f, 16 u box %s, down from %d",
				IsValid(e) and e:GetClass() or (e == game.GetWorld() and "world" or "nothing"), g.x, g.y, g.z,
				h.StartSolid and " (starts solid)" or "", r.HitNormal.z, lift, util.PointContents(g + Vector(0, 0, 8)),
				util.PointContents(g + Vector(0, 0, 60)), up.Fraction * 398, small.StartSolid and "solid" or "clear", pos.z + 160)
		end
		return nil, "hull"
	end
	return g
end

-- The yard probe is the placer's engine probe (one probe for every placement; it reads water as wet).
local YardProbe = function(x, y, z) return TW.Placer.EngineProbe(x, y, z) end

local Outdoors = TW.Nav.Outdoors -- the war belongs on the surface: dry ground under open sky

-- A map-wide start keeps to the height the player aims at (owner: maps with separate areas at very different heights):
-- open ground within VERT_BAND of the aimed point's height, else anywhere.
local VERT_BAND = 1500
local function NavCandidates(anchor, aimZ)
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Count > 0) then return end
	local root = anchor and nav.Nearest(anchor) -- no anchor: a map-wide start, on the largest open ground
	local compOf = nav.DryComp or nav.Comp -- dry pieces: no war split across water
	local comp = root and compOf[root]
	-- The piece under the crosshair is the war's piece: the player aimed at it, so it is on the surface they can see.
	-- Its open-sky nodes when it has enough of them, else all of its nodes (some maps report no sky to traces). Other
	-- pieces (a generated navmesh can have large ones under or inside the map) are never used for an aimed start.
	if comp and nav.Pos[root]:DistToSqr(anchor) < 1500 * 1500 then
		local all, sky = {}, {}
		local stride = math.max(1, math.floor(nav.Count / 3000))
		for n = 1, nav.Count, stride do
			if compOf[n] == comp then
				all[#all + 1] = n
				if Outdoors(nav.Pos[n]) then sky[#sky + 1] = n end
			end
		end
		local use = #sky >= math.max(20, #all * 0.2) and sky or all
		local cands, comps = {}, {}
		local keep = math.max(1, math.floor(#use / 700))
		for i = 1, #use, keep do
			local n = use[i]
			cands[#cands + 1] = nav.Pos[n]
			comps[#cands] = nav.Comp[n]
		end
		if #cands > 0 then return cands, comps end
	end
	local stride = math.max(1, math.floor(nav.Count / 1500))
	-- Sample the graph, counting nodes under open sky per connected piece.
	local sky, skyBest, skyBestN, outdoor
	for pass = aimZ and 1 or 2, 2 do
		sky, skyBest, skyBestN, outdoor = {}, nil, 0, {}
		for n = 1, nav.Count, stride do
			TW.Yield()
			local c = compOf[n]
			local p = nav.Pos[n]
			if c and (pass == 2 or math.abs(p.z - aimZ) < VERT_BAND) and Outdoors(p) then
				outdoor[#outdoor + 1] = n
				sky[c] = (sky[c] or 0) + 1
				if sky[c] > skyBestN then skyBest, skyBestN = c, sky[c] end
			end
		end
		if skyBestN >= 20 then break end -- enough open ground at the aimed height
	end
	if skyBestN > 0 then
		-- The player's own piece when it has room under the sky; else the piece with the most open ground.
		if not (comp and (sky[comp] or 0) >= math.min(40, skyBestN * 0.4)) then comp = skyBest end
		local cands, comps = {}, {}
		local keep = math.max(1, math.floor(#outdoor / 700))
		for i = 1, #outdoor, keep do
			local n = outdoor[i]
			if compOf[n] == comp then cands[#cands + 1] = nav.Pos[n] comps[#cands] = nav.Comp[n] end
		end
		return cands, comps
	end
	-- No sky anywhere (an indoor map): the largest connected piece, as before.
	local counts, best, bestN = {}, nil, 0
	for n = 1, nav.Count do
		local c = nav.Comp[n]
		if c then
			counts[c] = (counts[c] or 0) + 1
			if counts[c] > bestN then best, bestN = c, counts[c] end
		end
	end
	if not comp or (counts[comp] or 0) < bestN * 0.4 then comp = best end
	if not comp then return end
	local cands, comps = {}, {}
	local stride2 = math.max(1, math.floor(nav.Count / 700))
	for n = 1, nav.Count, stride2 do
		if nav.Comp[n] == comp then cands[#cands + 1] = nav.Pos[n] comps[#cands] = comp end
	end
	return cands, comps
end

TW.WarNavCandidates = NavCandidates

-- Without navigation yet: rings of ground points around the anchor.
local function RingCandidates(anchor, radius)
	local cands = {}
	for ring = 1, 4 do
		for a = 0, 359, 15 do
			local r = radius * ring / 3
			cands[#cands + 1] = Vector(anchor.x + math.cos(math.rad(a)) * r, anchor.y + math.sin(math.rad(a)) * r, anchor.z)
		end
	end
	return cands
end

local WAR_POINTS, WAR_INCOME = 80, 1 -- starts with a couple of vehicles and builds slowly: mostly poking, a big push sometimes

--- Marks Base as made by a war: "End the war" removes it, and it is never written to the map's save.
function War.Tag(base)
	if base.SetWarMade then base:SetWarMade(true) end
	base:SetPersistent(false)
end

--- Whether ground G has a known trap (field "trap": vehicles that drove there wedged for good, kept per map) within the
--- yard's outer ring.
function War.TrapNear(g, now)
	local f = TW.Field
	local c = f and f.Ch.trap
	if not c then return false end
	local r, step = NC.YARD_R and NC.YARD_R[#NC.YARD_R] or 700, f.CELL
	for dx = -r, r, step do
		for dy = -r, r, step do
			if dx * dx + dy * dy <= r * r and f.Read(c, g.x + dx, g.y + dy, now) >= f.GONE then return true end
		end
	end
	return false
end

local function BaseAt(ground, face, ply, config)
	local base = ents.Create("tw_base")
	if not IsValid(base) then return end
	base:SetPos(ground + Vector(0, 0, 2))
	base:SetAngles(Angle(0, (face - ground):Angle().y, 0))
	base:Spawn()
	base:Activate()
	if not IsValid(base) then return end
	if config then base:ApplyConfig(config) end
	War.Tag(base)
	return base
end

--- Measures the map once navigation is ready: TW.MapExtent (units across the open ground a war can use), TW.MapScale
--- and TW.MapVehicles (sv_netcheck.lua NC.WarScale, NC.WarVehicles), which the governor's caps follow.
function War.MeasureMap()
	local cands = NavCandidates(nil, nil)
	local extent = cands and #cands > 0 and NC.Extent(cands) or nil
	TW.MapExtent, TW.MapScale, TW.MapVehicles = extent, NC.WarScale(extent), NC.WarVehicles(extent) and not TW.Nav.FootOnly
	TW.Print(string.format("[TW] map size: %s u of open ground, war scale %.2f%s", extent and math.floor(extent) or "unmeasured", TW.MapScale,
		TW.MapVehicles and "" or " (too small to drive on: infantry only)"))
	return extent
end
hook.Add("TW_NavReady", "TW_MapScale", function() TW.Job("map_measure", War.MeasureMap) end)

--- Places Count new armies. Add = the war already exists (pick the spot relative to the existing bases). MapWide
--- ("Start war"): the player's aim plays no part; the armies stand equidistant from the map's centre on NC.WarAxis.
--- Edge (a side's index, map-wide starts only): that army lands at the far edge or a corner of the open ground and,
--- in a two-sided war, the other holds the middle; War.Landing names the compass side it landed on.
local function Place(ply, count, add, useNav, mapWide, edge)
	War.Landing = nil
	if useNav and TW.MapExtent == nil then War.MeasureMap() end
	local existing = TW.ActiveBases()
	-- "Here" is where the player is aiming (the crosshair's point on the map); the sky or nothing falls back to their feet.
	local eyeTrace = ply:GetEyeTrace()
	local aimed = eyeTrace and eyeTrace.Hit and not eyeTrace.HitSky
	local here = aimed and eyeTrace.HitPos or ply:GetPos()
	local yaw = ply:EyeAngles().y
	local exclusion = TW.CV.Exclusion:GetFloat()

	local anchor = here
	if add and existing[1] then anchor = existing[1]:GetPos() end
	local cands, comps
	local wide = mapWide and not add
	if useNav then cands, comps = NavCandidates(not wide and anchor or nil, wide and here.z or nil) end
	local spacing
	if cands and #cands > 0 then
		spacing = NC.WarSeparation(NC.Extent(cands))
	else
		spacing = 6000
		cands, comps = RingCandidates(add and anchor or here, spacing), nil
	end

	local wantedSpots, center = nil, here
	local anchors = {}
	for _, base in ipairs(existing) do anchors[#anchors + 1] = { x = base:GetPos().x, y = base:GetPos().y } end
	if not add then
		if wide and useNav and comps then
			local centerX, centerY = NC.WarCenter(cands)
			center = Vector(centerX, centerY, here.z)
			wantedSpots = NC.WantPoints(centerX, centerY, count == 2 and NC.WarAxis(cands, centerX, centerY, spacing / 2) or math.random(0, 359), count, spacing / 2)
			local spot = edge and wantedSpots[edge] and NC.EdgePoint(cands, centerX, centerY, math.random(0, 7) * 45)
			if spot then
				local outX, outY = spot.x - centerX, spot.y - centerY
				wantedSpots[edge], War.Landing = spot, NC.Compass(outX, outY)
				if count == 2 then
					local len = math.max(1, math.sqrt(outX * outX + outY * outY))
					wantedSpots[3 - edge] = { x = centerX - outX / len * spacing / 4, y = centerY - outY / len * spacing / 4 }
				end
			end
		else
			-- Map-wide (owner): the armies stand most of the drivable area apart around its middle; the player's view picks
			-- the axis (two armies: either side of the line of sight, so the front runs across where they look).
			local centerX, centerY = here.x, here.y
			if useNav and comps then centerX, centerY = NC.WarCenter(cands) end
			center = Vector(centerX, centerY, here.z)
			wantedSpots = NC.WantPoints(centerX, centerY, count == 2 and yaw + 90 or yaw, count, spacing / 2)
		end
	elseif #existing == 0 then
		wantedSpots = { { x = here.x, y = here.y } } -- the first army of all: where the player aims
	elseif #existing == 1 then
		local anchorPos = existing[1]:GetPos()
		local offsetX, offsetY = here.x - anchorPos.x, here.y - anchorPos.y
		local length = math.sqrt(offsetX * offsetX + offsetY * offsetY)
		if length < 500 then offsetX, offsetY, length = math.cos(math.rad(yaw)), math.sin(math.rad(yaw)), 1 end
		wantedSpots = { { x = anchorPos.x + offsetX / length * spacing, y = anchorPos.y + offsetY / length * spacing } }
		center = anchorPos
	else
		local centerX, centerY = 0, 0
		for _, spot in ipairs(anchors) do centerX, centerY = centerX + spot.x, centerY + spot.y end
		centerX, centerY = centerX / #anchors, centerY / #anchors
		local gapX, gapY = anchors[2].x - anchors[1].x, anchors[2].y - anchors[1].y
		local length = math.max(1, math.sqrt(gapX * gapX + gapY * gapY))
		local side = (#existing % 2 == 0) and 1 or -1
		wantedSpots = { { x = centerX - gapY / length * spacing * 0.5 * side, y = centerY + gapX / length * spacing * 0.5 * side } }
		center = Vector(centerX, centerY, existing[1]:GetPos().z)
	end

	-- A dry yard first (live: a base on a lake rim drowned its vehicles); maps with water everywhere fall back to the
	-- footprint alone, and maps with no flat ground (emp_blackmountain) to steeper footprints (NC.GROUND_NZ).
	local groundOf = {}
	local picked, relaxed
	local fails = { wet = 0, drop = 0, miss = 0, steep = 0, hull = 0, trap = 0 }
	local normalZs = NC.GROUND_NZ
	War.FirstBlock = nil
	for pass = 1, #normalZs + 1 do
		local minNormalZ = normalZs[math.max(1, pass - 1)]
		picked, relaxed = NC.PickSpots(cands, wantedSpots, {
			Comp = comps, Existing = anchors, MinSep = NC.MinBaseGap(spacing), MaxChecks = pass == 1 and 200 or nil,
			Valid = function(index)
				local groundSpot, groundWhy = Ground(cands[index], minNormalZ)
				if not groundSpot then fails[groundWhy] = fails[groundWhy] + 1 return false end
				if pass == 1 then
					local ok, yardWhy = NC.YardOk(groundSpot.x, groundSpot.y, groundSpot.z, YardProbe)
					if not ok then fails[yardWhy] = fails[yardWhy] + 1 return false end
					if War.TrapNear(groundSpot, CurTime()) then fails.trap = fails.trap + 1 return false end
				end
				groundOf[index] = groundSpot
				return true
			end,
		})
		if #picked >= #wantedSpots then break end
		TW.Print(string.format("[TW] war: no base spot at pass %d (%d wet, %d at a drop, %d no ground, %d steep, %d blocked, %d by a known trap); %s",
			pass, fails.wet, fails.drop, fails.miss, fails.steep, fails.hull, fails.trap,
			pass <= #normalZs and ("trying footprints to normal z " .. normalZs[pass]) or "giving up"))
		if War.FirstBlock then TW.Print("[TW] war: first blocked footprint: " .. War.FirstBlock) end
	end
	if #picked < #wantedSpots then return nil, "There is no clear, flat ground big enough for another army near here. Try again from a more open part of the map." end

	local made = {}
	for _, index in ipairs(picked) do
		-- A war someone just started should be fighting within a minute: a starting purse and faster income.
		local config = { Income = WAR_INCOME }
		local newBase = BaseAt(groundOf[index], center, ply, config)
		if newBase then newBase:SetPoints(math.max(newBase:GetPoints(), WAR_POINTS)) end
		if not newBase then
			for _, createdBase in ipairs(made) do if IsValid(createdBase) then createdBase:Remove() end end
			return nil, "The server could not create a base (entity limit?). Nothing was changed."
		end
		made[#made + 1] = newBase
	end

	-- On a small map the bases are closer than the default safe radius allows: shrink it so there is ground to fight over between them.
	local allBases = TW.ActiveBases()
	for _, madeBase in ipairs(made) do
		local nearest = math.huge
		for _, other in ipairs(allBases) do
			if other ~= madeBase then nearest = math.min(nearest, other:GetPos():Distance(madeBase:GetPos())) end
		end
		if nearest < math.huge then madeBase:SetExclusion(NC.ExclusionFor(nearest, exclusion)) end
	end
	return made, nil, relaxed
end

War.Place = Place

War.THROWN = { Points = 300, Income = 1.5 } -- supply a thrown-in side starts with, and its income's factor (a quick one: none)
War.CLOSEST = 700 -- u between two bases

--- Brings a side of Faction in at Pos: a base, and an army of what it draws (sv_draw.lua) by its own entrance
--- (sv_arrive.lua). Opts: Want ({ Come, Men, Nature } picked, the rest is drawn; Dress: a player model its men wear), Length (sv_draw.lua D.Lengths), Face (a
--- position it looks at), Ply, and Parent, a side it breaks away from: part of that army and of its men to come goes over
--- to it (Fresh: it has its own men to come as well). Returns the base, or nil and why.
function War.Bring(pos, faction, opts)
	local others, draws = TW.ActiveBases(), TW.Draw
	local blocked = not TW.CV.Enabled:GetBool() and "Total Warfare is switched off (tw_enabled 0)." or War.Facts and War.Blocked(War.Facts())
	if blocked then return nil, blocked end
	if #others >= NC.MaxBases then return nil, "That is the most armies this map can hold (" .. NC.MaxBases .. ")." end
	local near, distSqr = TW.Least(others, function(base) return base:GetPos():DistToSqr(pos) end)
	if near and distSqr < War.CLOSEST * War.CLOSEST then return nil, "Too close to another base." end
	if not (faction and TW.FactionData.Ready(faction)) then return nil, "That side cannot be fielded here." end
	local ground
	for _, nz in ipairs(NC.GROUND_NZ) do ground = ground or Ground(pos, nz) end
	if not ground then return nil, "A base needs clear, flat, dry ground." end

	local nav = TW.Nav
	if not (nav.Ready and not nav.Stale()) and not TW.JobRunning("nav_build") then nav.Build(nav.Stale()) end
	TW.Battle = true -- the army comes in mass (sv_governor.lua)
	local base = BaseAt(ground, near and near:GetPos() or opts.Face or ground + Vector(1, 0, 0), opts.Ply)
	if not base then return nil, "The server could not create a base (entity limit?)." end

	local parent, want = opts.Parent, table.Copy(opts.Want or {})
	want.Length = opts.Length
	if parent and not draws.Parts.Nature[want.Nature] then want.Nature = "thieves" end -- it starts with stolen men and goes on so
	local kindOf = TW.Infantry.Kinds[faction.Look or ""] or {}
	local draw = draws.Pick(faction.Look, kindOf.Arrive or "march", want)
	local side = { Faction = faction.Id, Points = War.THROWN.Points, Income = draw.Length == "quick" and 0 or War.THROWN.Income }
	if parent then
		local col = faction.Color
		side.Name, side.Color = parent:GetFactionName():gsub(" Splinter$", "") .. " Splinter", { col.r * 0.45, col.g * 0.45, col.b * 0.45 }
	end
	TW.Presets.ApplySides({ base }, { Id = "thrown", Sides = { side } })
	base.TW_Dress = TW.Infantry.PlayerModel(want.Dress) or parent and parent.TW_Dress or nil
	if near then
		local safe = NC.ExclusionFor(math.sqrt(distSqr), TW.CV.Exclusion:GetFloat())
		base:SetExclusion(safe)
		if near:GetWarMade() then near:SetExclusion(math.min(near:GetExclusion(), safe)) end
	end
	if TW.Fort then TW.Fort.Rise(base, ground.x, ground.y, ground.z) end

	local rate = draws.Force(faction.Look, kindOf.SquadMult, others, draw.Length)
	local men = draws.Size(draw, rate, TW.CV.SideMen:GetFloat())
	if parent then
		TW.Arrive.Defect(parent, base)
		local left = draws.Left(parent)
		local taken = math.floor((left or men) * draws.SPLIT)
		if left then draws.Take(parent, taken) end
		men = opts.Fresh and men or taken
	end
	draws.Begin(base, draw, men, CurTime(), rate)
	return base
end

--- The tool's click: Ply brings faction Id in at Pos, or (Splinter) a group that breaks away from the nearest side. Want
--- and Length as in War.Bring. Returns the base, or nil.
function War.ThrowIn(ply, pos, id, splinter, want, length)
	if not (IsValid(ply) and TW.CanEdit(ply)) then return end
	local parent = splinter and TW.Least(TW.ActiveBases(), function(base) return base:GetPos():DistToSqr(pos) end) or nil
	local faction = parent and TW.FactionData.OfBase(parent) or TW.FactionData.Get(id)
	local base, why = War.Bring(pos, faction, { Ply = ply, Face = ply:GetPos(), Parent = parent, Want = want, Length = length })
	if not base then return War.Say(ply, why, true) end
	undo.Create("Total Warfare")
	undo.AddEntity(base)
	undo.SetPlayer(ply)
	undo.Finish()
	return base
end
