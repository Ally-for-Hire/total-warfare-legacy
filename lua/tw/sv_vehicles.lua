-- Vehicle library. Default content = the public vehicles bundled with ACF-3
-- (data_static/acf_public_dupes), typed with ACF's own pack metadata (MBT, LT, IFV, SPG, AA,
-- Transport). Extra AdvDupe2 files from data/ can still be added from the TW Menu.
-- Decoded dupes are cached once; every paste goes through one global, rate-limited queue so the
-- unavoidable paste hitch never stacks. Each vehicle is profiled live (ACF cost, mass, guns,
-- power-to-weight) the first time it spawns, which is what the commanders use to pick roles.

TW.Vehicles = TW.Vehicles or {}
local V = TW.Vehicles
V.PROVIDER = "acf" -- the provider name a faction roster row uses for this library's vehicles (sv_acf_provider.lua)

local LIB_FILE = "tw_bases/vehicles.json"
local SEARCH_ROOTS = { "tw_vehicles", "advdupe2" }
V.SEARCH_ROOTS = SEARCH_ROOTS -- the only data folders a menu command may name a dupe in (NC.DupePath)

V.Library    = V.Library or {}   -- [id] = entry
V.Cache      = V.Cache or {}     -- [path] = { Dupe, YawOffset, Footprint, HeadZ }
V.Queue      = V.Queue or {}
V.LastPaste  = V.LastPaste or 0
V.LastByBase = V.LastByBase or {}
hook.Add("TW_BaseRemoved", "TW_Vehicles", function(base)
	V.LastByBase[base] = nil
	for i = #V.Queue, 1, -1 do if V.Queue[i].Base == base then table.remove(V.Queue, i) end end
end)

-- Library persistence ---------------------------------------------------------------------------

function V.Save()
	local saved = {}
	for id, entry in pairs(V.Library) do if not (entry.Designed or entry.Generated) then saved[id] = entry end end -- designs live in the arsenal file; generated vehicles are built again each map (sv_foundry.lua)
	file.CreateDir("tw_bases")
	file.Write(LIB_FILE, util.TableToJSON(saved, true))
end

--- Publishes the arsenal's designs (sv_arsenal.lua) into the library: every drivable chassis gets a seeded design per
--- designing doctrine the first time it is seen; the book is saved when that adds any.
function V.PublishDesigns()
	local arsenal = TW.Arsenal
	if not (arsenal and arsenal.Publish) then return end
	arsenal.Book = arsenal.Book or arsenal.Load()
	local chassis = {}
	for id, entry in pairs(V.Library) do
		if not entry.Designed and not entry.Generated and not entry.Unsupported and entry.Mobility ~= "Aircraft" then chassis[#chassis + 1] = id end
	end
	table.sort(chassis)
	if arsenal.Fill(arsenal.Book, chassis, math.random) then arsenal.Save() end
	TW.Print(string.format("[TW] arsenal: %d designs published", arsenal.Publish(V.Library, arsenal.Book)))
	for id in pairs(V.Cache) do if id:find("#", 1, true) and not V.Library[id] then V.Cache[id] = nil end end -- evolved-away designs (fielded ones keep theirs)
end

function V.Load()
	local raw = file.Read(LIB_FILE, "DATA")
	V.Library = TW.Packs.CleanLibrary(raw and #raw < 8e6 and util.JSONToTable(raw) or nil, SEARCH_ROOTS) -- untrusted file
	for _, entry in pairs(V.Library) do if istable(entry) then entry.Immobile, entry.NeverMoved, entry.Wedged = nil, nil, nil end end -- immobility is per map (V.Immobile), strikes per session (TW.Units.Struck)
end
V.Load()

--- Merges ACF's bundled public dupes into the library. Keeps the user's per-entry choices
--- (enabled, type override, price override, rename, live profile); refreshes the metadata.
function V.SeedBundled()
	local found = TW.Packs.Scan(function(path) return file.Read(path, "GAME") end,
		function(root) local _, dirs = file.Find(root .. "/*", "GAME") return dirs or {} end)
	local seen = {}
	for _, meta in ipairs(found) do
		seen[meta.ID] = true
		local entry = V.Library[meta.ID]
		if not entry then
			entry = { ID = meta.ID, Enabled = true, Role = "auto", CostOverride = 0 }
			V.Library[meta.ID] = entry
		end
		entry.Bundled, entry.File, entry.Root = true, meta.File, "GAME"
		entry.Name = entry.CustomName or meta.Name
		entry.Type, entry.RawType, entry.Mobility = meta.Type, meta.RawType, entry.PartsAir and "Aircraft" or meta.Mobility -- parts beat metadata (V.Decode)
		entry.MetaCost, entry.WeightT, entry.Pack, entry.PackName, entry.Author, entry.Description = meta.Cost, meta.WeightT, meta.Pack, meta.PackName, meta.Author, meta.Description
		entry.Unsupported = nil
		if entry.Mobility == "Aircraft" then
			entry.Unsupported = "aircraft - TW drives ground vehicles only"
		elseif meta.Mobility == "Other" then
			entry.Unsupported = "mobility 'Other': not driven by TW; one with no engine is built at forward posts as an emplacement (sv_emplace.lua)"
		elseif not meta.Type then
			entry.Unsupported = "unknown ACF type '" .. tostring(meta.RawType) .. "' (set a type override)"
		end
		if entry.Unsupported and entry.Role == "auto" then entry.Enabled = false end
	end
	-- Bundled dupes ACF no longer ships disappear from the library.
	for id, entry in pairs(V.Library) do
		if entry.Bundled and not seen[id] then V.Library[id] = nil end
	end
	V.Save()
	V.Seeded = true
	TW.Print(string.format("[TW] Vehicle library: %d bundled ACF public dupes", #found))
	if TW.Foundry then TW.Foundry.Publish(V.Library) end -- each faction's generated vehicles (sv_foundry.lua)
	-- a publish draws new seeds for the same ids: a cached build would field the old design and paint
	for id in pairs(V.Cache) do if id:sub(1, 4) == "gen:" then V.Cache[id] = nil end end
	V.PublishDesigns()
end
hook.Add("InitPostEntity", "TW_SeedBundled", V.SeedBundled)
if V.Seeded then V.SeedBundled() end -- a Lua refresh reloaded the save above: publish again (the world is never IsValid)

local function SafeName(path)
	return string.StripExtension(string.GetFileFromFilename(path))
end

--- Recursively lists dupe files the server can read (depth/entry capped for big collections).
function V.ListFiles()
	local out = {}
	local function Walk(dir, depth)
		if depth > 5 or #out >= 800 then return end
		local files, dirs = file.Find(dir .. "/*", "DATA")
		for _, fileName in ipairs(files or {}) do
			if string.EndsWith(fileName, ".txt") then out[#out + 1] = dir .. "/" .. fileName end
		end
		for _, dirName in ipairs(dirs or {}) do Walk(dir .. "/" .. dirName, depth + 1) end
	end
	for _, root in ipairs(SEARCH_ROOTS) do Walk(root, 0) end
	return out
end

function V.Add(path, name, role)
	if not isstring(path) or not file.Exists(path, "DATA") then return false, "file not found" end
	if string.find(path, "..", 1, true) then return false, "bad path" end
	V.Library[path] = V.Library[path] or { ID = path, File = path, Root = "DATA", Enabled = true, Role = "auto", CostOverride = 0 }
	local entry = V.Library[path]
	entry.Name = name and name ~= "" and string.sub(name, 1, 48) or entry.Name or SafeName(path)
	if role and (role == "auto" or TW.Types[role]) then entry.Role = role end
	V.Cache[path] = nil
	V.Save()
	return true
end

function V.Remove(id)
	local entry = V.Library[id]
	if entry and entry.Bundled then entry.Enabled = false V.Save() return end -- bundled entries just disable
	V.Library[id] = nil
	V.Cache[id] = nil
	V.Save()
end

--- The vehicle's type: menu override first, then ACF's pack metadata, then a guess from the live profile.
function V.Role(entry)
	if entry.Role and entry.Role ~= "auto" and TW.Types[entry.Role] then return entry.Role end
	if entry.Type and TW.Types[entry.Type] then return entry.Type end
	return entry.Profile and entry.Profile.AutoType or "MBT"
end

--- Requisition price: the vehicle's ACF cost in points (ACF.Contraption.CostSystem, as ACF AAS charges it), rounded,
--- at least 5 and never above the bank's cap so every vehicle can be saved for. Unknown cost: 100.
function V.Price(entry)
	if entry.CostOverride and entry.CostOverride > 0 then return entry.CostOverride end
	local cost = (entry.Profile and entry.Profile.Cost and entry.Profile.Cost > 0 and entry.Profile.Cost) or entry.MetaCost
	if not cost or cost <= 0 then return 100 end
	local cap = TW.CV and TW.CV.SupplyCap and TW.CV.SupplyCap:GetFloat() or 500
	return math.Clamp(math.Round(cost), 5, cap)
end

--- Combat power estimate used for force ratios (1 = cheapest vehicle).
function V.Power(entry)
	return V.Price(entry) / 100
end

-- Decoding --------------------------------------------------------------------------------------

local function Analyze(dupe)
	local footprint, baseYaw = 60, nil
	for _, ent in pairs(dupe.Entities) do
		local physObj = ent.PhysicsObjects and ent.PhysicsObjects[0]
		if physObj and physObj.Pos then
			footprint = math.max(footprint, math.sqrt(physObj.Pos.x * physObj.Pos.x + physObj.Pos.y * physObj.Pos.y))
			if ent.Class == "acf_baseplate" and physObj.Angle then baseYaw = physObj.Angle.y end
		end
	end
	-- Half-width across the hull (baseplate frame): what a lane must clear, unlike the turning radius above.
	local yaw, halfW = math.rad(-(baseYaw or 0)), 40
	local cosYaw, sinYaw = math.cos(yaw), math.sin(yaw)
	for _, ent in pairs(dupe.Entities) do
		local physObj = ent.PhysicsObjects and ent.PhysicsObjects[0]
		if physObj and physObj.Pos then halfW = math.max(halfW, math.abs(physObj.Pos.x * sinYaw + physObj.Pos.y * cosYaw)) end
	end
	return footprint + 40, baseYaw or 0, halfW + 30
end

--- Decodes a library entry (or a DATA-relative path for entries not in the library yet).
function V.Decode(entry)
	if isstring(entry) then entry = V.Library[entry] or { ID = entry, File = entry, Root = "DATA" } end
	local path = entry.File or entry.ID
	local cache = V.Cache[entry.ID]
	if cache then return cache end
	-- A design (ARSENAL.md): its chassis decoded once, then an edited copy cached under the design's own id.
	if entry.Designed and entry.Chassis and TW.Arsenal and TW.Arsenal.Design then
		local chassis, err = V.Decode(entry.Chassis)
		if not chassis then return nil, err end
		cache = TW.Arsenal.Design(chassis, entry.Genome)
		if cache.Fallback then TW.Print("[TW] design " .. tostring(entry.ID) .. " fields its chassis unedited: " .. cache.Fallback) end
		V.Cache[entry.ID] = cache
		return cache
	end

	local dupe
	if entry.Generated then -- a faction's generated vehicle (sv_foundry.lua): built from its recipe, never read from a file
		local built, buildErr
		if TW.Foundry then built, buildErr = TW.Foundry.Dupe(entry.Generated) end
		if not built then return nil, "generation failed: " .. tostring(buildErr or "no foundry") end
		dupe = built
	else
		local raw = file.Read(path, entry.Root or "DATA")
		if not raw then return nil, "cannot read " .. path end
		local decodeErr
		dupe, decodeErr = TW.Codec.Decode(raw) -- TW's own reader: AD2's deserializer is ~99 % of its decode time
		if not dupe then return nil, "decode failed: " .. tostring(decodeErr) end
	end

	local hasController = false
	for _, ent in pairs(dupe.Entities) do
		if ent.Class == "acf_controller" then hasController = true break end
	end
	if not hasController then return nil, "dupe has no ACF All-In-One controller (acf_controller)" end

	-- TW never runs a public vehicle's chips: strip them and drive what they fed itself (sv_chips.lua, dev/docs/CHIPS.md).
	local chipBindings, chipReport = TW.Chips.Strip(dupe)
	if chipReport.Removed > 0 or (chipReport.Kept and chipReport.Kept[1]) then
		TW.Print(string.format("[TW] %s: stripped %d chip(s) (%s), kept suspension (%s); %d input(s) now AIO or TW driven%s", tostring(entry.Name or entry.ID),
			chipReport.Removed, table.concat(chipReport.Names, ", "), table.concat(chipReport.Kept or {}, ", "), chipReport.Bound,
			#chipReport.Dropped > 0 and ("; dropped " .. table.concat(chipReport.Dropped, ", ")) or ""))
	end
	if (chipReport.Dangling or 0) > 0 then
		TW.Print(string.format("[TW] %s: dropped %d Wire link(s) from a part the dupe does not contain", tostring(entry.Name or entry.ID), chipReport.Dangling))
	end
	local footprint, baseYaw, halfW = Analyze(dupe)
	-- Amphibious: the dupe carries ACF waterjets (only those vehicles are routed through water).
	local amphibious = false
	for _, ent in pairs(dupe.Entities) do if type(ent) == "table" and ent.Class == "acf_waterjet" then amphibious = true break end end
	cache = { Dupe = dupe, Footprint = footprint, BaseYaw = baseYaw, HalfW = halfW, Amphibious = amphibious, HeadZ = tonumber(dupe.HeadEnt.Z) or 0, ChipBindings = chipBindings,
		Static = TW.Packs.PartsStatic(dupe.Entities) } -- no engine: an emplacement (sv_emplace.lua)
	V.Cache[entry.ID] = cache
	-- Volumetric ACF armours each convex by its saved material; a part with none is "Default", effectively unarmoured.
	-- A dupe made for mass-based armour (no ACF_ArmorMesh / ACF_Armor on any prop) would field paper vehicles.
	if ACF and ACF.ComputeVolumetricMesh and not entry.Paper then
		local props, armoured = 0, 0
		for _, ent in pairs(dupe.Entities) do
			local entClass = type(ent) == "table" and ent.Class
			local mods = type(ent) == "table" and ent.EntityMods
			if mods and (mods.ACF_ArmorMesh or mods.ACF_Armor) then armoured = armoured + 1 end -- any armoured part (a generated vehicle's slabs are custom-convex props)
			if entClass == "prop_physics" or (isstring(entClass) and entClass:sub(1, 10) == "primitive_") then props = props + 1 end
		end
		if props > 0 and armoured == 0 then
			entry.Paper = true
			TW.Print("[TW] " .. tostring(entry.Name) .. ": no armour data for this ACF's volumetric armour (" .. props .. " plates on Default); not bought while armoured vehicles exist")
		end
	end
	-- Its parts decide whether it is a ground vehicle (warmup decodes every enabled entry, so this lands before most buys).
	if TW.Packs.PartsMobility(dupe.Entities) == "Air" and V.Library[entry.ID] == entry and not entry.PartsAir then
		entry.PartsAir, entry.Mobility = true, "Aircraft"
		entry.Unsupported = "aircraft by its parts (airfoils, no wheels or tracks) - TW drives ground vehicles only"
		if entry.Role == "auto" then entry.Enabled = false end
		V.Save()
		TW.Print("[TW] " .. tostring(entry.Name) .. ": typed by its parts as an aircraft, not bought for ground war")
	end
	return cache
end

-- Paste -----------------------------------------------------------------------------------------

hook.Remove("PlayerSpawnedSENT", "TW_BaseOwner") -- an older build recorded who placed a base; nothing ever read it

-- TW pastes with its own paster (sv_paste.lua, no player, no AdvDupe2). The AdvDupe2 path is a dev harness
-- (lua/tw/dev/sv_ad2.lua: V.PasteAD2, V.AD2Fallback), absent from the shipped mod.

local HullTr = {}
local HullData = { output = HullTr, mask = MASK_SOLID }

--- True when a damaging map trigger overlaps the vehicle's footprint (maps have kill zones, acid, out-of-bounds hurt volumes).
local function InHazard(ground, footprint)
	for _, ent in ipairs(ents.FindInBox(ground - Vector(footprint, footprint, 40), ground + Vector(footprint, footprint, 200))) do
		local className = ent:GetClass()
		if className == "trigger_hurt" or className == "trigger_hurt_ghost" or className == "point_hurt" or className == "func_nobuild" then return true end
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

--- Spawn spots learn: every clear candidate is offered to TW.Adapt (context = the base's area, option = a 256 u cell of the
--- map), prior = how good the ray order says it is. A spot whose vehicle stalled (Unit:ReportSpot 0) loses share; one whose
--- vehicle got away keeps it. The map's own geometry decides which spots are bad, nothing is hand-listed.
V.Spot = V.Spot and TW.Adapt.Adopt and TW.Adapt.Adopt(V.Spot) or V.Spot or TW.Adapt.New({ Name = "spawn spot" })
TW.Adapt.PersistSelector("Spot", function() return V.Spot end)
function V.SpotCtx(basePos) return "s:" .. math.floor(basePos.x / 1024) .. ":" .. math.floor(basePos.y / 1024) end
function V.SpotKey(pos) return math.floor(pos.x / 256) .. "," .. math.floor(pos.y / 256) end

--- Drive self-test outcomes (Unit:SelfTest), learned per map like the other selectors (saved in data/tw_bases/adapt/<map>.json):
--- 1 = the dupe moved under throttle here, 0 = it did not even after brake release and the other steering mode. A dupe
--- whose estimate falls below IMMOBILE_AT (two failures on this map, fewer if it never passed) is not bought here again.
V.Drive = V.Drive or TW.Adapt.New({ Name = "drive self-test" })
TW.Adapt.PersistSelector("Drive", function() return V.Drive end) -- drive self-test (per-map immobile)
local DRIVE_PRIOR, IMMOBILE_AT = 0.6, 0.35
function V.DriveReport(e, outcome, source) if e and e.ID then V.Drive:Report("drive", e.ID, outcome, source) end end
function V.Immobile(e) return e ~= nil and e.ID ~= nil and V.Drive:Estimate("drive", e.ID, DRIVE_PRIOR) < IMMOBILE_AT end

-- The exit's ground: EXIT_SAMPLES ground heights along it (live: a spot facing off a ledge scored a full exit, its
-- vehicle fell 460 u). A step down of more than EXIT_DROP between samples is a cliff; a missing sample is a hole.
V.EXIT_SAMPLES, V.EXIT_DROP = 4, 120
--- Fraction (0..1) of the exit before its first missing or cliff sample; Zs[k] is the ground at k / EXIT_SAMPLES of it.
function V.ExitGroundFrac(groundZ, groundZs)
	local prevZ, sampleCount = groundZ, V.EXIT_SAMPLES
	for sample = 1, sampleCount do
		local sampleZ = groundZs[sample]
		if sampleZ == nil or prevZ - sampleZ > V.EXIT_DROP then return (sample - 1) / sampleCount end
		prevZ = sampleZ
	end
	return 1
end

--- How far (0..1 of Len) a hull of the vehicle's width can drive straight out of a spot along Yaw: world and props, so a
--- spot facing a wall, a fence or a parked vehicle scores low, and ground (V.ExitGroundFrac), so one facing off a ledge does.
local ExitTr = { mask = MASK_SOLID, output = {} }
local ExitDown = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local ExitZs, ExitA, ExitB = {}, Vector(), Vector()
local function ExitFrac(ground, footprint, yaw, length, filter)
	local half = math.min(footprint * 0.6, 150)
	local dir = Angle(0, yaw, 0):Forward()
	ExitTr.start = ground + Vector(0, 0, 30)
	ExitTr.endpos = ExitTr.start + dir * length
	ExitTr.mins, ExitTr.maxs = Vector(-8, -half, 0), Vector(8, half, 70)
	ExitTr.filter = filter
	util.TraceHull(ExitTr)
	if ExitTr.output.StartSolid then return 0 end
	local wall = ExitTr.output.Fraction
	local sampleCount = V.EXIT_SAMPLES
	for sample = 1, sampleCount do
		local dist = length * sample / sampleCount
		ExitA:SetUnpacked(ground.x + dir.x * dist, ground.y + dir.y * dist, ground.z + 120)
		ExitB:SetUnpacked(ExitA.x, ExitA.y, ground.z - 600)
		ExitDown.start, ExitDown.endpos = ExitA, ExitB
		util.TraceLine(ExitDown)
		local downOut = ExitDown.output
		ExitZs[sample] = (downOut.Hit and not downOut.StartSolid) and downOut.HitPos.z or nil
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
local function SpotTop(pos)
	UpData.start, UpData.endpos = pos + Vector(0, 0, 40), pos + Vector(0, 0, SPOT_REACH)
	util.TraceLine(UpData)
	return TW.NetCheck.LegProbe(pos.z, UpTr.Hit and not UpTr.StartSolid and UpTr.HitPos.z or nil, SPOT_REACH)
end
V.SpotTop = SpotTop -- the debug overlay draws the same rays

--- Clear spots on rings around Center (up to 5, best first by the ray order); onNav(p) -> ok, node filters them. A spot
--- that has trapped vehicles (V.Spot shunned: estimate under SPOT_SHUN) does not count toward the five, so the search
--- goes out to further rings for spots that work; shunned ones are kept only as a last resort when nothing else is clear.
local SPOT_SHUN, RINGS = 0.5, 6
V.SpotRings, V.SpotShun = RINGS, SPOT_SHUN -- the debug overlay draws the same rings
local function RaySpots(center, footprint, facing, filter, onNav, nav, accept)
	local step = 360 / 12
	local cands, seen, shunned = {}, {}, {}
	local spotCtx = V.SpotCtx(center)
	for ring = 1, RINGS do
		local dist = 250 + footprint * 1.4 * ring
		for i = 0, 11 do
			-- 0, +30, -30, +60, -60 ... degrees around the preferred facing
			local yaw = facing + math.ceil(i / 2) * step * (i % 2 == 0 and 1 or -1)
			local spot = center + Angle(0, yaw, 0):Forward() * dist
			DownData.start = Vector(spot.x, spot.y, SpotTop(spot))
			DownData.endpos = spot - Vector(0, 0, 800)
			util.TraceLine(DownData)
			local down = DownTr
			if down.Hit and down.HitNormal.z > 0.8 and not down.StartSolid then
				local hit = down.HitPos
				local ok, node = onNav(hit)
				local key = V.SpotKey(hit)
				if ok and not seen[key] and HullClear(hit, footprint, filter) and (not accept or accept(hit)) then
					seen[key] = true
					local prior = 0.9 - 0.1 * #cands
					local wid = node and nav.Wid and nav.Wid[node]
					if wid then prior = prior + (wid >= footprint * 2.2 and 0.05 or -0.15) end -- room to drive away
					-- Another level than the base (a pit, a lower road, a roof): graph links down are one way, so a vehicle spawned
					-- there has no route back (bigcity mob3d: AA15 / WCV units at z -11290, 111 noroute searches). Last choice only.
					if math.abs(hit.z - center.z) > SPOT_LEVEL_DZ then prior = prior - 0.5 end
					-- A clear drivable exit toward the front (or 45 degrees off it): spawned facing it. Walled-in spots lose.
					local exitYaw, exitFrac = facing, -1
					for _, off in ipairs(EXIT_OFFSETS) do
						local frac = ExitFrac(hit, footprint, facing + off, 700, filter)
						if frac > exitFrac + 0.05 then exitYaw, exitFrac = facing + off, frac end
					end
					prior = prior + (exitFrac - 0.6) * 0.5 - (exitFrac < 0.35 and 0.3 or 0)
					-- A way out through cells where this width wedged before (learned, Units.Choke) is a worse spot.
					if TW.Units and TW.Units.ChokePenalty then prior = prior - math.min(0.4, 0.15 * TW.Units.ChokePenalty(footprint, hit, exitYaw)) end
					local cand = { P = hit, Key = key, Prior = math.Clamp(prior, 0.1, 0.95), Yaw = exitYaw }
					if V.Spot:Shunned(spotCtx, key, cand.Prior, SPOT_SHUN) then
						shunned[#shunned + 1] = cand
					else
						cands[#cands + 1] = cand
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
	for i, cand in ipairs(cands) do opts[i] = { Key = cand.Key, Prior = cand.Prior } end
	local pick = V.Spot:Choose(V.SpotCtx(center), opts)
	for _, cand in ipairs(cands) do if cand.Key == pick then return cand.P, cand.Yaw end end
	return cands[1].P, cands[1].Yaw
end

local function AnyGround() return true, nil end

--- Finds a clear ground spot around Center for a vehicle with the given footprint radius; returns it and the yaw to spawn
--- with (the clearest exit near Facing; nil from the node fallback, meaning keep Facing).
--- Ladder: rays around the preferred facing on the base's own nav component (several clear candidates, then the
--- learned choice among them); then known-drivable nodes nearest the base (city streets, tight yards); then the rays
--- again on any clear ground, since open ground beats no vehicle. The caller reports failure only when all find nothing.
-- accept: a rule the caller's spot must also pass (a build no player may see appear); spots failing it are passed over.
function V.FindSpawnSpot(center, footprint, facing, filter, accept)
	-- On the base's component a spot must lie within 250 u (3D) of a node: that rules out rooftops, overhangs and
	-- fenced-off islands that a straight-down trace happily accepts on a city map.
	local nav = TW.Nav
	local root, rootD2
	if nav and nav.Ready then root, rootD2 = nav.Nearest(center) end
	local comp = root and rootD2 < NAV_REACH * NAV_REACH and nav.Comp[root]
	local onNav = AnyGround
	if comp then
		onNav = function(pos)
			local node, dist2 = nav.Nearest(pos, comp)
			return node ~= nil and dist2 < 250 * 250, node
		end
	end
	local cands = RaySpots(center, footprint, facing, filter, onNav, nav, accept)
	if #cands > 0 then return Pick(center, cands) end
	if not comp then return end -- the rays above already took any clear ground

	local near, maxD2 = {}, 3500 * 3500
	for nodeIdx = 1, nav.Count do
		local dist2 = nav.Pos[nodeIdx]:DistToSqr(center)
		if dist2 < maxD2 and dist2 > 200 * 200 and nav.Comp[nodeIdx] == comp then near[#near + 1] = { N = nodeIdx, D2 = dist2 } end
	end
	table.sort(near, function(first, second) return first.D2 < second.D2 end)
	for i = 1, math.min(#near, 40) do
		local nodePos = nav.Pos[near[i].N]
		if HullClear(nodePos, footprint, filter) and (not accept or accept(nodePos)) then return nodePos end
	end

	cands = RaySpots(center, footprint, facing, filter, AnyGround, nav, accept)
	if #cands > 0 then return Pick(center, cands) end
end

local function PasteAt(cache, pos, yaw)
	return pos + Vector(0, 0, cache.HeadZ + 6), Angle(0, yaw - cache.BaseYaw, 0)
end

--- Entity list and controllers of a finished paste; removes the parts when no controller came out.
local function Collect(entry, items, err)
	if not items then entry.Error = err return nil, nil, err end
	local controllers = {}
	for _, ent in ipairs(items) do
		if ent:GetClass() == "acf_controller" then controllers[#controllers + 1] = ent end
	end
	if #controllers == 0 then
		V.RemoveEnts(items)
		entry.Error = "paste produced no controller"
		return nil, nil, entry.Error
	end
	entry.Error = nil
	return items, controllers
end

--- Pastes a library entry in this call (admin test spawns, the bench) with TW's paster. With the dev harness loaded,
--- With the dev tools loaded (V.PasteAD2, lua/tw/dev/sv_ad2.lua; not shipped), mode "ad2" forces the AdvDupe2 path and
--- a failed TW paste falls back to it; the shipped mod has TW's paster only. Returns entity list, controllers (or nil, nil, error).
function V.Spawn(entry, pos, yaw, mode)
	local cache, err = V.Decode(entry)
	if not cache then entry.Error = err return nil, nil, err end
	local pastePos, pasteAngle = PasteAt(cache, pos, yaw)
	local items, pErr
	if mode ~= "ad2" then items, pErr = TW.Paste.Run(cache.Dupe, pastePos, pasteAngle) end
	if not items and V.PasteAD2 then items, pErr = V.PasteAD2(cache, pastePos, pasteAngle) end
	return Collect(entry, items, pErr)
end

--- Pastes a library entry over the next ticks with TW's paster. Done(List, Controllers, Err) is called once.
--- Alive() returning false aborts the paste and removes its parts. Returns false when it could not start.
function V.SpawnAsync(entry, pos, yaw, alive, done)
	local cache, err = V.Decode(entry)
	if not cache then entry.Error = err return false, err end
	local pastePos, pasteAngle = PasteAt(cache, pos, yaw)
	return TW.Paste.Start(cache.Dupe, pastePos, pasteAngle, { Alive = alive, Done = function(items, pErr, job)
		if not items and not alive() then return done(nil, nil, pErr, job) end -- aborted with its owner: not the dupe's fault
		local entList, ctrls, collectErr = Collect(entry, items, pErr and ("TW paster: " .. tostring(pErr)))
		if entList and job then TW.Chips.Attach(cache.ChipBindings, job.Created, ctrls) end
		done(entList, ctrls, collectErr, job)
	end })
end

-- Profiling -------------------------------------------------------------------------------------

-- Type guess for custom (non-bundled) dupes that carry no ACF metadata.
local function AutoType(profile)
	if profile.Guns == 0 and profile.Racks == 0 then return "Transport" end
	if profile.Caliber < 50 then return profile.Mass < 10000 and "Transport" or "IFV" end
	if profile.Caliber >= 100 and profile.Mass >= 30000 then return "MBT" end
	if profile.Mass < 22000 then return "LT" end
	return "MBT"
end

--- Measures a live vehicle and stores the profile on its library entry.
function V.Profile(entry, ctrl)
	if not IsValid(ctrl) then return end
	local contraption = ctrl.CFW_GetContraption and ctrl:CFW_GetContraption()
	if not contraption then return end

	local profile = { Mass = 0, Caliber = 0, MuzzleVel = 0, Power = 0, Guns = 0, Racks = 0, Crew = 0, Ents = 0, Cost = 0 }
	for ent in pairs(contraption.ents or {}) do
		if IsValid(ent) then
			profile.Ents = profile.Ents + 1
			local phys = ent:GetPhysicsObject()
			if IsValid(phys) then profile.Mass = profile.Mass + phys:GetMass() end
		end
	end
	for gun in pairs(ctrl.Guns or {}) do
		if IsValid(gun) and not (ctrl.GunsSmoke and ctrl.GunsSmoke[gun]) then
			profile.Guns = profile.Guns + 1
			if (gun.Caliber or 0) > profile.Caliber then
				profile.Caliber = gun.Caliber or 0
				profile.MuzzleVel = gun.BulletData and gun.BulletData.MuzzleVel or 0
			end
		end
	end
	for rack in pairs(ctrl.Racks or {}) do if IsValid(rack) then profile.Racks = profile.Racks + 1 end end
	for engineEnt in pairs(ctrl.Engines or {}) do if IsValid(engineEnt) then profile.Power = profile.Power + (engineEnt.PeakPower or 0) end end
	for _ in pairs(contraption.entsbyclass and contraption.entsbyclass.acf_crew or {}) do profile.Crew = profile.Crew + 1 end

	local costSystem = ACF and ACF.Contraption and ACF.Contraption.CostSystem
	if costSystem and costSystem.CalcCostsFromContraption then
		local ok, cost = pcall(costSystem.CalcCostsFromContraption, contraption)
		if ok and isnumber(cost) then profile.Cost = cost end
	end
	if profile.Cost <= 0 then profile.Cost = profile.Mass / 100 + profile.Caliber * 3 end

	-- What Designer.Counter needs of a hull: the face to armour (m2, the contraption's bounds across its shorter horizontal
	-- side), and the points without the engines (ACF prices an engine at 5 + kW / EngineKwPerPoint)
	local kwPerPoint = TW.AcfDriver and TW.AcfDriver.Global("EngineKwPerPoint")
	if kwPerPoint then
		local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
		for ent in pairs(contraption.ents or {}) do
			if IsValid(ent) then
				local a, b = ent:OBBMins(), ent:OBBMaxs()
				for i = 0, 7 do
					local p = ctrl:WorldToLocal(ent:LocalToWorld(Vector(i % 2 == 0 and a.x or b.x, math.floor(i / 2) % 2 == 0 and a.y or b.y, i < 4 and a.z or b.z)))
					for axis, value in ipairs({ p.x, p.y, p.z }) do lo[axis], hi[axis] = math.min(lo[axis], value), math.max(hi[axis], value) end
				end
			end
		end
		local ex, ey, ez = hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3]
		if ex > 0 and ey > 0 and ez > 0 then profile.FrontM2 = math.min(ex, ey) * ez * 0.0254 ^ 2 end
		local engines = 0
		for engineEnt in pairs(ctrl.Engines or {}) do if IsValid(engineEnt) then engines = engines + 5 + (engineEnt.PeakPower or 0) / kwPerPoint end end
		profile.PointsNoEngine = math.max(0, profile.Cost - engines)
	end
	profile.PW = profile.Mass > 0 and profile.Power / (profile.Mass / 1000) or 0 -- kW per tonne
	profile.AutoType = AutoType(profile)
	profile.When = os.time()
	entry.Profile = profile
	V.Save()
	return profile
end

-- Global paste queue ----------------------------------------------------------------------------

--- Request = { Base, Entry, OnSpawned(entList, controllers) , OnFail(err) }
function V.Enqueue(req)
	V.Queue[#V.Queue + 1] = req
end

--- Library entries a side can build as a post emplacement: mobility 'Other' with no engine (cache.Static).
--- Decodes each candidate once (cached).
function V.Emplacements()
	local out = {}
	for _, entry in pairs(V.Library) do
		if istable(entry) and entry.Mobility == "Other" then
			local cache = V.Decode(entry)
			if cache and cache.Static then out[#out + 1] = entry end
		end
	end
	table.sort(out, function(a, b) return tostring(a.ID) < tostring(b.ID) end)
	return out
end

function V.QueuedFor(base)
	local count = 0
	for _, req in ipairs(V.Queue) do if req.Base == base then count = count + 1 end end
	return count
end

-- Warm-up: decode every enabled dupe and load its models once at map start, before anyone plays. First-use decode
-- (185-764 ms) and cold model loads made the first paste of each dupe cost up to 1.2 s (task 1.9, runs b15, w18).
-- Part warm-up: one part of each class and model, built and removed, one per tick (first-use class cost and a model's
-- first physics init, PASTE.md 3e). ACF installs its mass/model helpers 1 s after Initialize (contraption_sv.lua
-- "ACF Meta Detour"); an ACF part built before that throws inside ACF, so this waits for them (10 s at most).
local function WarmParts(caches)
	local spot = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	if not IsValid(spot) or not (TW.Paste and TW.Paste.WarmPart) then return end
	local warmPos, warmed, wait = spot:GetPos() + Vector(0, 0, 64), {}, SysTime() + 10
	while not (ACF and ACF.Contraption and ACF.Contraption.SetMass) and SysTime() < wait do coroutine.yield() end
	for pass = 1, 2 do -- pass 1: one part per class (the large first-use costs, early); pass 2: every other model
		for _, cache in ipairs(caches) do
			for _, ent in pairs(cache.Dupe.Entities) do
				local entClass = type(ent) == "table" and ent.Class
				local key = isstring(entClass) and entClass .. "|" .. tostring(ent.Model)
				if key and not warmed[key] and (pass == 2 or not warmed[entClass]) then
					warmed[key], warmed[entClass] = true, true
					local startTime = SysTime()
					TW.JobNote("part " .. key)
					local ok, why = TW.Paste.WarmPart(ent, warmPos, Angle(0, 0, 0))
					local ms, oldStat = (SysTime() - startTime) * 1000, V.WarmStats[entClass] -- per class: the worst model, or a failure
					if not oldStat or ms > oldStat.Ms or not ok then
						V.WarmStats[entClass] = { Ms = ms, Ok = ok, Why = why, Model = tostring(ent.Model), N = (oldStat and oldStat.N or 0) + 1 }
					else
						oldStat.N = oldStat.N + 1
					end
					coroutine.yield()
				end
			end
		end
	end
	V.WarmDoneAt = CurTime()
end

--- The enabled library ids Factions can field (nil or none given: all of them). A faction whose roster names no vehicle
--- uses the whole library, so then every id counts.
function V.FieldedIds(factions)
	local named, ids = factions and factions[1] and {} or nil, {}
	for _, faction in ipairs(factions or {}) do
		if faction.Vehicles ~= false then
			local roster = TW.Providers and TW.Providers.Roster(faction)
			if not roster then named = nil break end
			if named then for id in pairs(roster) do named[id] = true end end
		end
	end
	for id, entry in pairs(V.Library) do
		if (entry.Enabled or named and named[id]) and not entry.Unsupported and (not named or named[id] or named[entry.Chassis or ""]) then ids[#ids + 1] = id end
	end
	table.sort(ids)
	return ids
end

function V.Warmup()
	coroutine.yield() -- let every InitPostEntity hook (library seeding) finish first
	local factions
	if TW.Infantry and TW.Infantry.InPlay then factions = select(2, TW.Infantry.InPlay()) end
	local ids, caches = V.FieldedIds(factions), {}
	V.WarmStats = {}
	for _, id in ipairs(ids) do
		TW.JobNote("decode " .. tostring(id))
		local cache = V.Decode(V.Library[id])
		if cache then -- model precache loads from disk: yield between models once the tick budget is spent
			caches[#caches + 1] = cache
			local seen = {}
			for _, ent in pairs(cache.Dupe.Entities) do
				local model = ent.Model
				if isstring(model) and not seen[model] then
					seen[model] = true
					TW.JobNote("precache " .. model)
					if util.IsValidModel(model) then util.PrecacheModel(model) end
					TW.Yield()
				end
			end
		end
		coroutine.yield() -- at most one decode per tick
	end
	WarmParts(caches)
end

-- The models of every vehicle Factions can field, loaded in one go (sv_infantry_warmup.lua says when and why).
-- Step (optional): called after each engine model call, installed or not, so a job can yield between them.
--- Loads the models of every design in Ids (default: what Factions field, V.FieldedIds). Step, when given, yields
--- between models (a job).
function V.PrecacheModels(factions, step, ids)
	local seen = {}
	for _, id in ipairs(ids or V.FieldedIds(factions)) do
		if step then TW.JobNote("decode " .. tostring(id)) end
		local cache = V.Decode(V.Library[id])
		if step then step() end
		for _, ent in pairs(cache and cache.Dupe.Entities or {}) do
			local model = ent.Model
			if isstring(model) and not seen[model] then
				seen[model] = true
				if step then TW.JobNote("precache " .. model) end
				if util.IsValidModel(model) then util.PrecacheModel(model) end
				if step then step() end
			end
		end
	end
end

-- Paste statistics (probe field `paste`): MaxMs is the worst single server tick spent pasting, the hitch a player feels.
local function Record(ms, job, mode)
	local stats = V.PasteStats or { Count = 0, MaxMs = 0, LastMs = 0, Fallbacks = 0 }
	V.PasteStats = stats
	stats.Count, stats.LastMs, stats.Mode = stats.Count + 1, ms, mode
	stats.MaxMs = math.max(stats.MaxMs, ms)
	if job then
		if (job.MaxMs or 0) >= (stats.WorstMs or 0) then -- the worst TW paste's breakdown (numbers only; the job holds a dupe copy)
			stats.WorstMs = job.MaxMs
			stats.Worst = { Final = job.FinalMs, Ent = job.WorstEntClass, EntMs = job.WorstEntMs, Split = job.Split, Ticks = job.Ticks }
		end
		stats.WallMs = math.max(stats.WallMs or 0, job.WallMs or 0)
		stats.FinalMs = math.max(stats.FinalMs or 0, job.FinalMs or 0)
		stats.Ticks = math.max(stats.Ticks or 0, job.Ticks or 0)
	end
end

-- After PASTER_FAILS TW paster failures in a row the paster pauses PASTER_PAUSE s, then tries again. AdvDupe2 is no
-- longer a live fallback: it builds the whole vehicle in one tick (a 0.5-2 s freeze on an average server) and fails the
-- same way TW's paster did (a prop protection addon that rejects owner-less parts breaks both).
local PASTER_FAILS, PASTER_PAUSE = 3, 30
V.PasterFails = V.PasterFails or 0
V.PasterPausedUntil = V.PasterPausedUntil or 0
V.RecordPaste = Record -- the AdvDupe2 dev harness records its pastes too

timer.Create("TW_VehiclePaste", 0.25, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local now = CurTime()
	if #V.Queue == 0 or TW.Paste.Active or now < V.PasterPausedUntil then return end
	-- A paid vehicle never waits for veh_warmup (it only saves lag): loading cold, it ran past a whole 15-minute war.
	if TW.JobRunning("veh_prep") then return end -- one vehicle being built (below); ends on its own
	if now - V.LastPaste < (TW.Gov and TW.Gov.SpawnInterval() or TW.CV.SpawnInterval:GetFloat()) then return end

	-- Fairness: the base that pasted least recently goes first.
	local pick, pickT = nil, math.huge
	for i = #V.Queue, 1, -1 do
		local queued = V.Queue[i]
		if not IsValid(queued.Base) then
			table.remove(V.Queue, i)
		else
			local lastPasteAt = V.LastByBase[queued.Base] or 0
			if lastPasteAt <= pickT then pick, pickT = i, lastPasteAt end
		end
	end
	if not pick then return end
	-- A generated vehicle not built yet (a new war, a reloaded foundry): built in a job first (a build is 50-270 ms on the
	-- main thread); the request waits in the queue meanwhile.
	local waiting = V.Queue[pick].Entry
	if waiting.Generated and not V.Cache[waiting.ID] and not waiting.PrepFailed then -- a failed build goes on below and is reported
		if not TW.JobRunning("veh_prep") then TW.Job("veh_prep", function() if not V.Decode(waiting) then waiting.PrepFailed = true end end) end
		return
	end

	local req = table.remove(V.Queue, pick)
	V.LastPaste = now
	V.LastByBase[req.Base] = now

	local decoded = V.Decode(req.Entry)
	if req.Entry.Mobility == "Aircraft" then -- never sent on ground paths, whatever bought it
		if req.OnFail then req.OnFail(req.Entry.Unsupported or "aircraft") end
		return
	end
	local yaw = req.Yaw or req.Base:GetAngles().y
	local spot, exitYaw = V.FindSpawnSpot(req.At or req.Base:GetPos(), (decoded or {}).Footprint or 150, yaw, {}, req.SpotOK) -- At: a post's emplacement
	yaw = exitYaw or yaw
	if not spot then
		if req.OnFail then req.OnFail(req.SpotOK and "no clear spawn spot out of sight" or "no clear spawn spot near base") end
		return
	end
	local base = req.Base
	local started, err = V.SpawnAsync(req.Entry, spot, yaw, function() return IsValid(base) end, function(items, controllers, pErr, job)
		if items then
			V.PasterFails = 0
			Record(job.MaxMs, job, "tw")
			return req.OnSpawned(items, controllers, spot)
		end
		if not IsValid(base) then return end -- aborted with its base: nothing to report to
		V.PasterFails = V.PasterFails + 1
		if V.PasterFails >= PASTER_FAILS then
			V.PasterFails, V.PasterPausedUntil = 0, CurTime() + PASTER_PAUSE
			TW.Print("[TW] paste: " .. PASTER_FAILS .. " failures in a row; pausing vehicle spawns for " .. PASTER_PAUSE .. " s")
		end
		if V.AllowAD2Fallback and V.AD2Fallback then return V.AD2Fallback(req, spot, yaw, pErr) end
		TW.Print("[TW] paste failed: " .. tostring(pErr))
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
		timer.Remove("TW_RemoveEnts")
	end
end
function V.RemoveEnts(items)
	for _, ent in ipairs(items or {}) do
		RemoveTail = RemoveTail + 1
		RemoveQueue[RemoveTail] = ent
	end
	if RemoveTail >= RemoveHead and not timer.Exists("TW_RemoveEnts") then timer.Create("TW_RemoveEnts", 0, 0, RemoveStep) end
end
