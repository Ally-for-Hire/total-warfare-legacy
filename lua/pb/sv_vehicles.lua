-- Vehicle library. Default content = the public vehicles bundled with ACF-3
-- (data_static/acf_public_dupes), typed with ACF's own pack metadata (MBT, LT, IFV, SPG, AA,
-- Transport). Extra AdvDupe2 files from data/ can still be added from the PB Menu.
-- Decoded dupes are cached once; every paste goes through one global, rate-limited queue so the
-- unavoidable paste hitch never stacks. Each vehicle is profiled live (ACF cost, mass, guns,
-- power-to-weight) the first time it spawns, which is what the commanders use to pick roles.

PB.Vehicles = PB.Vehicles or {}
local V = PB.Vehicles

local LIB_FILE = "pb_bases/vehicles.json"
local SEARCH_ROOTS = { "pb_vehicles", "advdupe2" }
V.SEARCH_ROOTS = SEARCH_ROOTS -- the only data folders a menu command may name a dupe in (NC.DupePath)

V.Library    = V.Library or {}   -- [id] = entry
V.Cache      = V.Cache or {}     -- [path] = { Dupe, YawOffset, Footprint, HeadZ }
V.Queue      = V.Queue or {}
V.LastPaste  = V.LastPaste or 0
V.LastByBase = V.LastByBase or {}
hook.Add("PB_BaseRemoved", "PB_Vehicles", function(base)
	V.LastByBase[base] = nil
	for i = #V.Queue, 1, -1 do if V.Queue[i].Base == base then table.remove(V.Queue, i) end end
end)

-- Library persistence ---------------------------------------------------------------------------

function V.Save()
	file.CreateDir("pb_bases")
	file.Write(LIB_FILE, util.TableToJSON(V.Library, true))
end

function V.Load()
	local raw = file.Read(LIB_FILE, "DATA")
	V.Library = PB.Packs.CleanLibrary(raw and #raw < 8e6 and util.JSONToTable(raw) or nil, SEARCH_ROOTS) -- untrusted file
	for _, e in pairs(V.Library) do if istable(e) then e.Immobile, e.NeverMoved, e.Wedged = nil, nil, nil end end -- immobility is per map (V.Immobile), strikes per session (PB.Units.Struck)
end
V.Load()

--- Merges ACF's bundled public dupes into the library. Keeps the user's per-entry choices
--- (enabled, type override, price override, rename, live profile); refreshes the metadata.
function V.SeedBundled()
	local found = PB.Packs.Scan(function(path) return file.Read(path, "GAME") end,
		function(root) local _, dirs = file.Find(root .. "/*", "GAME") return dirs or {} end)
	local seen = {}
	for _, m in ipairs(found) do
		seen[m.ID] = true
		local e = V.Library[m.ID]
		if not e then
			e = { ID = m.ID, Enabled = true, Role = "auto", CostOverride = 0 }
			V.Library[m.ID] = e
		end
		e.Bundled, e.File, e.Root = true, m.File, "GAME"
		e.Name = e.CustomName or m.Name
		e.Type, e.RawType, e.Mobility = m.Type, m.RawType, e.PartsAir and "Aircraft" or m.Mobility -- parts beat metadata (V.Decode)
		e.MetaCost, e.WeightT, e.Pack, e.PackName, e.Author, e.Description = m.Cost, m.WeightT, m.Pack, m.PackName, m.Author, m.Description
		e.Unsupported = nil
		if e.Mobility == "Aircraft" then
			e.Unsupported = "aircraft - PB drives ground vehicles only"
		elseif m.Mobility == "Other" then
			e.Unsupported = "mobility 'Other' (boats, emplacements): not driven over land by PB"
		elseif not m.Type then
			e.Unsupported = "unknown ACF type '" .. tostring(m.RawType) .. "' (set a type override)"
		end
		if e.Unsupported and e.Role == "auto" then e.Enabled = false end
	end
	-- Bundled dupes ACF no longer ships disappear from the library.
	for id, e in pairs(V.Library) do
		if e.Bundled and not seen[id] then V.Library[id] = nil end
	end
	V.Save()
	print(string.format("[PB] Vehicle library: %d bundled ACF public dupes", #found))
end
hook.Add("InitPostEntity", "PB_SeedBundled", V.SeedBundled)
if game.GetWorld and IsValid(game.GetWorld()) then V.SeedBundled() end -- Lua refresh

local function SafeName(path)
	return string.StripExtension(string.GetFileFromFilename(path))
end

--- Recursively lists dupe files the server can read (depth/entry capped for big collections).
function V.ListFiles()
	local out = {}
	local function Walk(dir, depth)
		if depth > 5 or #out >= 800 then return end
		local files, dirs = file.Find(dir .. "/*", "DATA")
		for _, f in ipairs(files or {}) do
			if string.EndsWith(f, ".txt") then out[#out + 1] = dir .. "/" .. f end
		end
		for _, d in ipairs(dirs or {}) do Walk(dir .. "/" .. d, depth + 1) end
	end
	for _, root in ipairs(SEARCH_ROOTS) do Walk(root, 0) end
	return out
end

function V.Add(path, name, role)
	if not isstring(path) or not file.Exists(path, "DATA") then return false, "file not found" end
	if string.find(path, "..", 1, true) then return false, "bad path" end
	V.Library[path] = V.Library[path] or { ID = path, File = path, Root = "DATA", Enabled = true, Role = "auto", CostOverride = 0 }
	local e = V.Library[path]
	e.Name = name and name ~= "" and string.sub(name, 1, 48) or e.Name or SafeName(path)
	if role and (role == "auto" or PB.Types[role]) then e.Role = role end
	V.Cache[path] = nil
	V.Save()
	return true
end

function V.Remove(id)
	local e = V.Library[id]
	if e and e.Bundled then e.Enabled = false V.Save() return end -- bundled entries just disable
	V.Library[id] = nil
	V.Cache[id] = nil
	V.Save()
end

--- The vehicle's type: menu override first, then ACF's pack metadata, then a guess from the live profile.
function V.Role(e)
	if e.Role and e.Role ~= "auto" and PB.Types[e.Role] then return e.Role end
	if e.Type and PB.Types[e.Type] then return e.Type end
	return e.Profile and e.Profile.AutoType or "MBT"
end

--- Supply price. The cheapest profiled enabled vehicle costs 100; others scale by ACF cost.
function V.Price(e)
	if e.CostOverride and e.CostOverride > 0 then return e.CostOverride end
	local function CostOf(o) return (o.Profile and o.Profile.Cost and o.Profile.Cost > 0 and o.Profile.Cost) or o.MetaCost end
	local cost = CostOf(e)
	if not cost or cost <= 0 then return 150 end
	local cheapest = math.huge
	for _, o in pairs(V.Library) do
		local c = o.Enabled and CostOf(o)
		if c and c > 0 and c < cheapest then cheapest = c end
	end
	return math.Clamp(math.Round(100 * cost / cheapest), 60, 600)
end

--- Combat power estimate used for force ratios (1 = cheapest vehicle).
function V.Power(e)
	return V.Price(e) / 100
end

-- Decoding --------------------------------------------------------------------------------------

local function Analyze(dupe)
	local footprint, baseYaw = 60, nil
	for _, ent in pairs(dupe.Entities) do
		local p = ent.PhysicsObjects and ent.PhysicsObjects[0]
		if p and p.Pos then
			footprint = math.max(footprint, math.sqrt(p.Pos.x * p.Pos.x + p.Pos.y * p.Pos.y))
			if ent.Class == "acf_baseplate" and p.Angle then baseYaw = p.Angle.y end
		end
	end
	-- Half-width across the hull (baseplate frame): what a lane must clear, unlike the turning radius above.
	local yaw, halfW = math.rad(-(baseYaw or 0)), 40
	local c, s = math.cos(yaw), math.sin(yaw)
	for _, ent in pairs(dupe.Entities) do
		local p = ent.PhysicsObjects and ent.PhysicsObjects[0]
		if p and p.Pos then halfW = math.max(halfW, math.abs(p.Pos.x * s + p.Pos.y * c)) end
	end
	return footprint + 40, baseYaw or 0, halfW + 30
end

--- Decodes a library entry (or a DATA-relative path for entries not in the library yet).
function V.Decode(e)
	if isstring(e) then e = V.Library[e] or { ID = e, File = e, Root = "DATA" } end
	local path = e.File or e.ID
	local c = V.Cache[e.ID]
	if c then return c end

	local raw = file.Read(path, e.Root or "DATA")
	if not raw then return nil, "cannot read " .. path end

	local dupe, decodeErr = PB.Codec.Decode(raw) -- PB's own reader: AD2's deserializer is ~99 % of its decode time
	if not dupe then return nil, "decode failed: " .. tostring(decodeErr) end

	local hasController = false
	for _, ent in pairs(dupe.Entities) do
		if ent.Class == "acf_controller" then hasController = true break end
	end
	if not hasController then return nil, "dupe has no ACF All-In-One controller (acf_controller)" end

	-- PB never runs a public vehicle's chips: strip them and drive what they fed itself (sv_chips.lua, dev/docs/CHIPS.md).
	local chipBindings, chipReport = PB.Chips.Strip(dupe)
	if chipReport.Removed > 0 or (chipReport.Kept and chipReport.Kept[1]) then
		print(string.format("[PB] %s: stripped %d chip(s) (%s), kept suspension (%s); %d input(s) now AIO or PB driven%s", tostring(e.Name or e.ID),
			chipReport.Removed, table.concat(chipReport.Names, ", "), table.concat(chipReport.Kept or {}, ", "), chipReport.Bound,
			#chipReport.Dropped > 0 and ("; dropped " .. table.concat(chipReport.Dropped, ", ")) or ""))
	end
	local footprint, baseYaw, halfW = Analyze(dupe)
	-- Amphibious: the dupe carries ACF waterjets (only those vehicles are routed through water).
	local amphibious = false
	for _, ent in pairs(dupe.Entities) do if type(ent) == "table" and ent.Class == "acf_waterjet" then amphibious = true break end end
	c = { Dupe = dupe, Footprint = footprint, BaseYaw = baseYaw, HalfW = halfW, Amphibious = amphibious, HeadZ = tonumber(dupe.HeadEnt.Z) or 0, ChipBindings = chipBindings }
	V.Cache[e.ID] = c
	-- Volumetric ACF armours each convex by its saved material; a part with none is "Default", effectively unarmoured.
	-- A dupe made for mass-based armour (no ACF_ArmorMesh / ACF_Armor on any prop) would field paper vehicles.
	if ACF and ACF.ComputeVolumetricMesh and not e.Paper then
		local props, armoured = 0, 0
		for _, ent in pairs(dupe.Entities) do
			local cl = type(ent) == "table" and ent.Class
			if cl == "prop_physics" or (isstring(cl) and cl:sub(1, 10) == "primitive_") then
				props = props + 1
				local m = ent.EntityMods
				if m and (m.ACF_ArmorMesh or m.ACF_Armor) then armoured = armoured + 1 end
			end
		end
		if props > 0 and armoured == 0 then
			e.Paper = true
			print("[PB] " .. tostring(e.Name) .. ": no armour data for this ACF's volumetric armour (" .. props .. " plates on Default); not bought while armoured vehicles exist")
		end
	end
	-- Its parts decide whether it is a ground vehicle (warmup decodes every enabled entry, so this lands before most buys).
	if PB.Packs.PartsMobility(dupe.Entities) == "Air" and V.Library[e.ID] == e and not e.PartsAir then
		e.PartsAir, e.Mobility = true, "Aircraft"
		e.Unsupported = "aircraft by its parts (airfoils, no wheels or tracks) - PB drives ground vehicles only"
		if e.Role == "auto" then e.Enabled = false end
		V.Save()
		print("[PB] " .. tostring(e.Name) .. ": typed by its parts as an aircraft, not bought for ground war")
	end
	return c
end

-- Paste -----------------------------------------------------------------------------------------

hook.Remove("PlayerSpawnedSENT", "PB_BaseOwner") -- an older build recorded who placed a base; nothing ever read it

-- PB pastes with its own paster (sv_paste.lua, no player, no AdvDupe2). The AdvDupe2 path is a dev harness
-- (lua/pb/dev/sv_ad2.lua: V.PasteAD2, V.AD2Fallback), absent from the shipped mod.

local HullTr = {}
local HullData = { output = HullTr, mask = MASK_SOLID }

--- True when a damaging map trigger overlaps the vehicle's footprint (maps have kill zones, acid, out-of-bounds hurt volumes).
local function InHazard(ground, footprint)
	for _, e in ipairs(ents.FindInBox(ground - Vector(footprint, footprint, 40), ground + Vector(footprint, footprint, 200))) do
		local c = e:GetClass()
		if c == "trigger_hurt" or c == "trigger_hurt_ghost" or c == "point_hurt" or c == "func_nobuild" then return true end
	end
	return false
end

local function HullClear(ground, footprint, filter)
	if InHazard(ground, footprint) then return false end
	-- Not into water: every vehicle recycled on gm_guadalcanal had spawned into water and never moved.
	if util.PointContents and bit.band(util.PointContents(ground + Vector(0, 0, 24)) or 0, CONTENTS_WATER) ~= 0 then return false end
	HullData.start = ground + Vector(0, 0, 24)
	HullData.endpos = ground + Vector(0, 0, 26)
	HullData.mins = Vector(-footprint, -footprint, 0)
	HullData.maxs = Vector(footprint, footprint, 120)
	HullData.filter = filter
	util.TraceHull(HullData)
	return not HullTr.Hit
end

--- Spawn spots learn: every clear candidate is offered to PB.Adapt (context = the base's area, option = a 256 u cell of the
--- map), prior = how good the ray order says it is. A spot whose vehicle stalled (Unit:ReportSpot 0) loses share; one whose
--- vehicle got away keeps it. The map's own geometry decides which spots are bad, nothing is hand-listed.
V.Spot = V.Spot and PB.Adapt.Adopt and PB.Adapt.Adopt(V.Spot) or V.Spot or PB.Adapt.New({ Name = "spawn spot" })
PB.Adapt.PersistSelector("Spot", function() return V.Spot end)
function V.SpotCtx(basePos) return "s:" .. math.floor(basePos.x / 1024) .. ":" .. math.floor(basePos.y / 1024) end
function V.SpotKey(pos) return math.floor(pos.x / 256) .. "," .. math.floor(pos.y / 256) end

--- Drive self-test outcomes (Unit:SelfTest), learned per map like the other selectors (saved in data/pb_bases/adapt/<map>.json):
--- 1 = the dupe moved under throttle here, 0 = it did not even after brake release and the other steering mode. A dupe
--- whose estimate falls below IMMOBILE_AT (two failures on this map, fewer if it never passed) is not bought here again.
V.Drive = V.Drive or PB.Adapt.New({ Name = "drive self-test" })
PB.Adapt.PersistSelector("Drive", function() return V.Drive end) -- drive self-test (per-map immobile)
local DRIVE_PRIOR, IMMOBILE_AT = 0.6, 0.35
function V.DriveReport(e, outcome, source) if e and e.ID then V.Drive:Report("drive", e.ID, outcome, source) end end
function V.Immobile(e) return e ~= nil and e.ID ~= nil and V.Drive:Estimate("drive", e.ID, DRIVE_PRIOR) < IMMOBILE_AT end

-- The exit's ground: EXIT_SAMPLES ground heights along it (live: a spot facing off a ledge scored a full exit, its
-- vehicle fell 460 u). A step down of more than EXIT_DROP between samples is a cliff; a missing sample is a hole.
V.EXIT_SAMPLES, V.EXIT_DROP = 4, 120
--- Fraction (0..1) of the exit before its first missing or cliff sample; Zs[k] is the ground at k / EXIT_SAMPLES of it.
function V.ExitGroundFrac(z, zs)
	local prev, n = z, V.EXIT_SAMPLES
	for k = 1, n do
		local g = zs[k]
		if g == nil or prev - g > V.EXIT_DROP then return (k - 1) / n end
		prev = g
	end
	return 1
end

--- How far (0..1 of Len) a hull of the vehicle's width can drive straight out of a spot along Yaw: world and props, so a
--- spot facing a wall, a fence or a parked vehicle scores low, and ground (V.ExitGroundFrac), so one facing off a ledge does.
local ExitTr = { mask = MASK_SOLID, output = {} }
local ExitDown = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local ExitZs, ExitA, ExitB = {}, Vector(), Vector()
local function ExitFrac(ground, footprint, yaw, len, filter)
	local half = math.min(footprint * 0.6, 150)
	local dir = Angle(0, yaw, 0):Forward()
	ExitTr.start = ground + Vector(0, 0, 30)
	ExitTr.endpos = ExitTr.start + dir * len
	ExitTr.mins, ExitTr.maxs = Vector(-8, -half, 0), Vector(8, half, 70)
	ExitTr.filter = filter
	util.TraceHull(ExitTr)
	if ExitTr.output.StartSolid then return 0 end
	local wall = ExitTr.output.Fraction
	local n = V.EXIT_SAMPLES
	for k = 1, n do
		local d = len * k / n
		ExitA:SetUnpacked(ground.x + dir.x * d, ground.y + dir.y * d, ground.z + 120)
		ExitB:SetUnpacked(ExitA.x, ExitA.y, ground.z - 600)
		ExitDown.start, ExitDown.endpos = ExitA, ExitB
		util.TraceLine(ExitDown)
		local o = ExitDown.output
		ExitZs[k] = (o.Hit and not o.StartSolid) and o.HitPos.z or nil
	end
	return math.min(wall, V.ExitGroundFrac(ground.z, ExitZs))
end

local SPOT_LEVEL_DZ = 120 -- a spawn spot this far above or below the base is on another level
local EXIT_OFFSETS = { 0, 45, -45 }
-- The on-nav rule applies only where the graph reaches the base: a base with no node within NAV_REACH (sparse map
-- nodes, a partial navmesh) has nothing to check spots against, and plain clear ground counts.
local NAV_REACH = 1500
local DownTr = {}
local DownData = { output = DownTr, mask = MASK_SOLID_BRUSHONLY }
local UpTr = {}
local UpData = { output = UpTr, mask = MASK_SOLID_BRUSHONLY }
local SPOT_REACH = 300
--- Where a spot's down ray starts: SPOT_REACH up, or just under a ceiling lower than that (a ray begun above a roof
--- lands on it, outside the world).
local function SpotTop(p)
	UpData.start, UpData.endpos = p + Vector(0, 0, 40), p + Vector(0, 0, SPOT_REACH)
	util.TraceLine(UpData)
	return PB.NetCheck.LegProbe(p.z, UpTr.Hit and not UpTr.StartSolid and UpTr.HitPos.z or nil, SPOT_REACH)
end
V.SpotTop = SpotTop -- the debug overlay draws the same rays

--- Clear spots on rings around Center (up to 5, best first by the ray order); onNav(p) -> ok, node filters them. A spot
--- that has trapped vehicles (V.Spot shunned: estimate under SPOT_SHUN) does not count toward the five, so the search
--- goes out to further rings for spots that work; shunned ones are kept only as a last resort when nothing else is clear.
local SPOT_SHUN, RINGS = 0.5, 6
V.SpotRings, V.SpotShun = RINGS, SPOT_SHUN -- the debug overlay draws the same rings
local function RaySpots(center, footprint, facing, filter, onNav, nav)
	local step = 360 / 12
	local cands, seen, shunned = {}, {}, {}
	local ctx = V.SpotCtx(center)
	for ring = 1, RINGS do
		local dist = 250 + footprint * 1.4 * ring
		for i = 0, 11 do
			-- 0, +30, -30, +60, -60 ... degrees around the preferred facing
			local yaw = facing + math.ceil(i / 2) * step * (i % 2 == 0 and 1 or -1)
			local p = center + Angle(0, yaw, 0):Forward() * dist
			DownData.start = Vector(p.x, p.y, SpotTop(p))
			DownData.endpos = p - Vector(0, 0, 800)
			util.TraceLine(DownData)
			local down = DownTr
			if down.Hit and down.HitNormal.z > 0.8 and not down.StartSolid then
				local hit = down.HitPos
				local ok, node = onNav(hit)
				local key = V.SpotKey(hit)
				if ok and not seen[key] and HullClear(hit, footprint, filter) then
					seen[key] = true
					local prior = 0.9 - 0.1 * #cands
					local wid = node and nav.Wid and nav.Wid[node]
					if wid then prior = prior + (wid >= footprint * 2.2 and 0.05 or -0.15) end -- room to drive away
					-- Another level than the base (a pit, a lower road, a roof): graph links down are one way, so a vehicle spawned
					-- there has no route back (bigcity mob3d: AA15 / WCV units at z -11290, 111 noroute searches). Last choice only.
					if math.abs(hit.z - center.z) > SPOT_LEVEL_DZ then prior = prior - 0.5 end
					-- A clear drivable exit toward the front (or 45 degrees off it): spawned facing it. Walled-in spots lose.
					local exitYaw, exit = facing, -1
					for _, off in ipairs(EXIT_OFFSETS) do
						local f = ExitFrac(hit, footprint, facing + off, 700, filter)
						if f > exit + 0.05 then exitYaw, exit = facing + off, f end
					end
					prior = prior + (exit - 0.6) * 0.5 - (exit < 0.35 and 0.3 or 0)
					-- A way out through cells where this width wedged before (learned, Units.Choke) is a worse spot.
					if PB.Units and PB.Units.ChokePenalty then prior = prior - math.min(0.4, 0.15 * PB.Units.ChokePenalty(footprint, hit, exitYaw)) end
					local c = { P = hit, Key = key, Prior = math.Clamp(prior, 0.1, 0.95), Yaw = exitYaw }
					if V.Spot:Shunned(ctx, key, c.Prior, SPOT_SHUN) then
						shunned[#shunned + 1] = c
					else
						cands[#cands + 1] = c
						if #cands >= 5 then return cands end
					end
				end
			end
		end
	end
	if #cands == 0 then return shunned end
	return cands
end

local function Pick(center, cands)
	local opts = {}
	for i, c in ipairs(cands) do opts[i] = { Key = c.Key, Prior = c.Prior } end
	local pick = V.Spot:Choose(V.SpotCtx(center), opts)
	for _, c in ipairs(cands) do if c.Key == pick then return c.P, c.Yaw end end
	return cands[1].P, cands[1].Yaw
end

local function AnyGround() return true, nil end

--- Finds a clear ground spot around Center for a vehicle with the given footprint radius; returns it and the yaw to spawn
--- with (the clearest exit near Facing; nil from the node fallback, meaning keep Facing).
--- Ladder: rays around the preferred facing on the base's own nav component (several clear candidates, then the
--- learned choice among them); then known-drivable nodes nearest the base (city streets, tight yards); then the rays
--- again on any clear ground, since open ground beats no vehicle. The caller reports failure only when all find nothing.
function V.FindSpawnSpot(center, footprint, facing, filter)
	-- On the base's component a spot must lie within 250 u (3D) of a node: that rules out rooftops, overhangs and
	-- fenced-off islands that a straight-down trace happily accepts on a city map.
	local nav = PB.Nav
	local root, rootD2
	if nav and nav.Ready then root, rootD2 = nav.Nearest(center) end
	local comp = root and rootD2 < NAV_REACH * NAV_REACH and nav.Comp[root]
	local onNav = AnyGround
	if comp then
		onNav = function(p)
			local n, d2 = nav.Nearest(p, comp)
			return n ~= nil and d2 < 250 * 250, n
		end
	end
	local cands = RaySpots(center, footprint, facing, filter, onNav, nav)
	if #cands > 0 then return Pick(center, cands) end
	if not comp then return end -- the rays above already took any clear ground

	local near, maxD2 = {}, 3500 * 3500
	for n = 1, nav.Count do
		local d2 = nav.Pos[n]:DistToSqr(center)
		if d2 < maxD2 and d2 > 200 * 200 and nav.Comp[n] == comp then near[#near + 1] = { N = n, D2 = d2 } end
	end
	table.sort(near, function(a, b) return a.D2 < b.D2 end)
	for i = 1, math.min(#near, 40) do
		local p = nav.Pos[near[i].N]
		if HullClear(p, footprint, filter) then return p end
	end

	cands = RaySpots(center, footprint, facing, filter, AnyGround, nav)
	if #cands > 0 then return Pick(center, cands) end
end

local function PasteAt(c, pos, yaw)
	return pos + Vector(0, 0, c.HeadZ + 6), Angle(0, yaw - c.BaseYaw, 0)
end

--- Entity list and controllers of a finished paste; removes the parts when no controller came out.
local function Collect(e, items, err)
	if not items then e.Error = err return nil, nil, err end
	local controllers = {}
	for _, ent in ipairs(items) do
		if ent:GetClass() == "acf_controller" then controllers[#controllers + 1] = ent end
	end
	if #controllers == 0 then
		V.RemoveEnts(items)
		e.Error = "paste produced no controller"
		return nil, nil, e.Error
	end
	e.Error = nil
	return items, controllers
end

--- Pastes a library entry in this call (admin test spawns, the bench) with PB's paster. With the dev harness loaded,
--- With the dev tools loaded (V.PasteAD2, lua/pb/dev/sv_ad2.lua; not shipped), mode "ad2" forces the AdvDupe2 path and
--- a failed PB paste falls back to it; the shipped mod has PB's paster only. Returns entity list, controllers (or nil, nil, error).
function V.Spawn(e, pos, yaw, mode)
	local c, err = V.Decode(e)
	if not c then e.Error = err return nil, nil, err end
	local p, a = PasteAt(c, pos, yaw)
	local items, pErr
	if mode ~= "ad2" then items, pErr = PB.Paste.Run(c.Dupe, p, a) end
	if not items and V.PasteAD2 then items, pErr = V.PasteAD2(c, p, a) end
	return Collect(e, items, pErr)
end

--- Pastes a library entry over the next ticks with PB's paster. Done(List, Controllers, Err) is called once.
--- Alive() returning false aborts the paste and removes its parts. Returns false when it could not start.
function V.SpawnAsync(e, pos, yaw, alive, done)
	local c, err = V.Decode(e)
	if not c then e.Error = err return false, err end
	local p, a = PasteAt(c, pos, yaw)
	return PB.Paste.Start(c.Dupe, p, a, { Alive = alive, Done = function(items, pErr, job)
		if not items and not alive() then return done(nil, nil, pErr, job) end -- aborted with its owner: not the dupe's fault
		local l, ctrls, cErr = Collect(e, items, pErr and ("PB paster: " .. tostring(pErr)))
		if l and job then PB.Chips.Attach(c.ChipBindings, job.Created, ctrls) end
		done(l, ctrls, cErr, job)
	end })
end

-- Profiling -------------------------------------------------------------------------------------

-- Type guess for custom (non-bundled) dupes that carry no ACF metadata.
local function AutoType(p)
	if p.Guns == 0 and p.Racks == 0 then return "Transport" end
	if p.Caliber < 50 then return p.Mass < 10000 and "Transport" or "IFV" end
	if p.Caliber >= 100 and p.Mass >= 30000 then return "MBT" end
	if p.Mass < 22000 then return "LT" end
	return "MBT"
end

--- Measures a live vehicle and stores the profile on its library entry.
function V.Profile(e, ctrl)
	if not IsValid(ctrl) then return end
	local con = ctrl.CFW_GetContraption and ctrl:CFW_GetContraption()
	if not con then return end

	local p = { Mass = 0, Caliber = 0, MuzzleVel = 0, Power = 0, Guns = 0, Racks = 0, Crew = 0, Ents = 0, Cost = 0 }
	for ent in pairs(con.ents or {}) do
		if IsValid(ent) then
			p.Ents = p.Ents + 1
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then p.Mass = p.Mass + phys:GetMass() end
		end
	end
	for gun in pairs(ctrl.Guns or {}) do
		if IsValid(gun) and not (ctrl.GunsSmoke and ctrl.GunsSmoke[gun]) then
			p.Guns = p.Guns + 1
			if (gun.Caliber or 0) > p.Caliber then
				p.Caliber = gun.Caliber or 0
				p.MuzzleVel = gun.BulletData and gun.BulletData.MuzzleVel or 0
			end
		end
	end
	for rack in pairs(ctrl.Racks or {}) do if IsValid(rack) then p.Racks = p.Racks + 1 end end
	for eng in pairs(ctrl.Engines or {}) do if IsValid(eng) then p.Power = p.Power + (eng.PeakPower or 0) end end
	for _ in pairs(con.entsbyclass and con.entsbyclass.acf_crew or {}) do p.Crew = p.Crew + 1 end

	local costSystem = ACF and ACF.Contraption and ACF.Contraption.CostSystem
	if costSystem and costSystem.CalcCostsFromContraption then
		local ok, cost = pcall(costSystem.CalcCostsFromContraption, con)
		if ok and isnumber(cost) then p.Cost = cost end
	end
	if p.Cost <= 0 then p.Cost = p.Mass / 100 + p.Caliber * 3 end

	p.PW = p.Mass > 0 and p.Power / (p.Mass / 1000) or 0 -- kW per tonne
	p.AutoType = AutoType(p)
	p.When = os.time()
	e.Profile = p
	V.Save()
	return p
end

-- Global paste queue ----------------------------------------------------------------------------

--- Request = { Base, Entry, OnSpawned(entList, controllers) , OnFail(err) }
function V.Enqueue(req)
	V.Queue[#V.Queue + 1] = req
end

function V.QueuedFor(base)
	local n = 0
	for _, r in ipairs(V.Queue) do if r.Base == base then n = n + 1 end end
	return n
end

-- Warm-up: decode every enabled dupe and load its models once at map start, before anyone plays. First-use decode
-- (185-764 ms) and cold model loads made the first paste of each dupe cost up to 1.2 s (task 1.9, runs b15, w18).
-- Part warm-up: one part of each class and model, built and removed, one per tick (first-use class cost and a model's
-- first physics init, PASTE.md 3e). ACF installs its mass/model helpers 1 s after Initialize (contraption_sv.lua
-- "ACF Meta Detour"); an ACF part built before that throws inside ACF, so this waits for them (10 s at most).
local function WarmParts(caches)
	local spot = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	if not IsValid(spot) or not (PB.Paste and PB.Paste.WarmPart) then return end
	local warmPos, warmed, wait = spot:GetPos() + Vector(0, 0, 64), {}, SysTime() + 10
	while not (ACF and ACF.Contraption and ACF.Contraption.SetMass) and SysTime() < wait do coroutine.yield() end
	for pass = 1, 2 do -- pass 1: one part per class (the large first-use costs, early); pass 2: every other model
		for _, c in ipairs(caches) do
			for _, ent in pairs(c.Dupe.Entities) do
				local cl = type(ent) == "table" and ent.Class
				local key = isstring(cl) and cl .. "|" .. tostring(ent.Model)
				if key and not warmed[key] and (pass == 2 or not warmed[cl]) then
					warmed[key], warmed[cl] = true, true
					local done, t0 = PB.Sched.Span("veh.warmpart"), SysTime()
					local ok, why = PB.Paste.WarmPart(ent, warmPos, Angle(0, 0, 0))
					local ms, old = (SysTime() - t0) * 1000, V.WarmStats[cl] -- per class: the worst model, or a failure
					if not old or ms > old.Ms or not ok then
						V.WarmStats[cl] = { Ms = ms, Ok = ok, Why = why, Model = tostring(ent.Model), N = (old and old.N or 0) + 1 }
					else
						old.N = old.N + 1
					end
					done()
					coroutine.yield()
				end
			end
		end
	end
	V.WarmDoneAt = CurTime()
end

function V.Warmup()
	coroutine.yield() -- let every InitPostEntity hook (library seeding) finish first
	local ids, caches = {}, {}
	for id, e in pairs(V.Library) do
		if e.Enabled and not e.Unsupported then ids[#ids + 1] = id end
	end
	table.sort(ids)
	V.WarmStats = {}
	for _, id in ipairs(ids) do
		local done = PB.Sched.Span("veh.decode")
		local c = V.Decode(V.Library[id])
		done()
		if c then -- model precache loads from disk: yield between models once the tick budget is spent
			caches[#caches + 1] = c
			local seen = {}
			for _, ent in pairs(c.Dupe.Entities) do
				local m = ent.Model
				if isstring(m) and not seen[m] then
					seen[m] = true
					done = PB.Sched.Span("veh.precache")
					if util.IsValidModel(m) then util.PrecacheModel(m) end
					done()
					PB.Sched.Yield()
				end
			end
		end
		coroutine.yield() -- at most one decode per tick
	end
	WarmParts(caches)
end

hook.Add("InitPostEntity", "PB_VehicleWarmup", function() PB.Sched.Job("veh_warmup", V.Warmup) end)

-- Paste statistics (probe field `paste`): MaxMs is the worst single server tick spent pasting, the hitch a player feels.
local function Record(ms, job, mode)
	local st = V.PasteStats or { Count = 0, MaxMs = 0, LastMs = 0, Fallbacks = 0 }
	V.PasteStats = st
	st.Count, st.LastMs, st.Mode = st.Count + 1, ms, mode
	st.MaxMs = math.max(st.MaxMs, ms)
	if job then
		if (job.MaxMs or 0) >= (st.WorstMs or 0) then -- the worst PB paste's breakdown (numbers only; the job holds a dupe copy)
			st.WorstMs = job.MaxMs
			st.Worst = { Final = job.FinalMs, Ent = job.WorstEntClass, EntMs = job.WorstEntMs, Split = job.Split, Ticks = job.Ticks }
		end
		st.WallMs = math.max(st.WallMs or 0, job.WallMs or 0)
		st.FinalMs = math.max(st.FinalMs or 0, job.FinalMs or 0)
		st.Ticks = math.max(st.Ticks or 0, job.Ticks or 0)
	end
end

-- After PASTER_FAILS PB paster failures in a row the paster pauses PASTER_PAUSE s, then tries again. AdvDupe2 is no
-- longer a live fallback: it builds the whole vehicle in one tick (a 0.5-2 s freeze on an average server) and fails the
-- same way PB's paster did (a prop protection addon that rejects owner-less parts breaks both).
local PASTER_FAILS, PASTER_PAUSE = 3, 30
V.PasterFails = V.PasterFails or 0
V.PasterPausedUntil = V.PasterPausedUntil or 0
V.RecordPaste = Record -- the AdvDupe2 dev harness records its pastes too

PB.Sched.Every("vehicle_paste", 0.25, function(now)
	if #V.Queue == 0 or PB.Paste.Active or now < V.PasterPausedUntil then return end
	if PB.Sched.JobRunning("veh_warmup") then return end -- ends or fails on its own; never blocks forever
	if now - V.LastPaste < (PB.Gov and PB.Gov.SpawnInterval() or PB.CV.SpawnInterval:GetFloat()) then return end -- slower while the server lags
	if PB.Sched.Stats.AvgMs > PB.CV.BudgetMs:GetFloat() * 1.5 then return end -- AI already busy; wait

	-- Fairness: the base that pasted least recently goes first.
	local pick, pickT = nil, math.huge
	for i = #V.Queue, 1, -1 do
		local r = V.Queue[i]
		if not IsValid(r.Base) then
			table.remove(V.Queue, i)
		else
			local t = V.LastByBase[r.Base] or 0
			if t <= pickT then pick, pickT = i, t end
		end
	end
	if not pick then return end

	local req = table.remove(V.Queue, pick)
	V.LastPaste = now
	V.LastByBase[req.Base] = now

	local dec = V.Decode(req.Entry)
	if req.Entry.Mobility == "Aircraft" then -- never sent on ground paths, whatever bought it
		if req.OnFail then req.OnFail(req.Entry.Unsupported or "aircraft") end
		return
	end
	local yaw = req.Yaw or req.Base:GetAngles().y
	local spot, exitYaw = V.FindSpawnSpot(req.Base:GetPos(), (dec or {}).Footprint or 150, yaw, {})
	yaw = exitYaw or yaw
	if not spot then
		if req.OnFail then req.OnFail("no clear spawn spot near base") end
		return
	end

	local base = req.Base
	local started, err = V.SpawnAsync(req.Entry, spot, yaw, function() return IsValid(base) end, function(items, controllers, pErr, job)
		if items then
			V.PasterFails = 0
			Record(job.MaxMs, job, "pb")
			return req.OnSpawned(items, controllers, spot)
		end
		if not IsValid(base) then return end -- aborted with its base: nothing to report to
		V.PasterFails = V.PasterFails + 1
		if V.PasterFails >= PASTER_FAILS then
			V.PasterFails, V.PasterPausedUntil = 0, CurTime() + PASTER_PAUSE
			print("[PB] paste: " .. PASTER_FAILS .. " failures in a row; pausing vehicle spawns for " .. PASTER_PAUSE .. " s")
		end
		if V.AllowAD2Fallback and V.AD2Fallback then return V.AD2Fallback(req, spot, yaw, pErr) end
		print("[PB] paste failed: " .. tostring(pErr))
		if req.OnFail then req.OnFail(pErr) end
	end)
	if not started then
		if req.OnFail then req.OnFail(err) end
	end
end)

-- A vehicle is 100-200 parts with their constraints: removed REMOVE_PER_TICK per tick, so a wreck's cleanup is no
-- spike. Removals keep the list's order; a part already gone is skipped.
local REMOVE_PER_TICK = 24
local RemoveQueue, RemoveHead, RemoveTail = {}, 1, 0 -- queued parts are RemoveQueue[RemoveHead .. RemoveTail]
local function RemoveStep()
	local stop = math.min(RemoveTail, RemoveHead + REMOVE_PER_TICK - 1)
	for i = RemoveHead, stop do
		local ent = RemoveQueue[i]
		RemoveQueue[i] = nil
		if IsValid(ent) then ent:Remove() end
	end
	RemoveHead = stop + 1
	if RemoveHead > RemoveTail then
		RemoveHead, RemoveTail = 1, 0
		timer.Remove("PB_RemoveEnts")
	end
end
function V.RemoveEnts(items)
	for _, ent in ipairs(items or {}) do
		RemoveTail = RemoveTail + 1
		RemoveQueue[RemoveTail] = ent
	end
	if RemoveTail >= RemoveHead and not timer.Exists("PB_RemoveEnts") then timer.Create("PB_RemoveEnts", 0, 0, RemoveStep) end
end
