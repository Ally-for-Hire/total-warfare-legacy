-- Battlefield memory (server): the war leaves a trace. Events (a region changing hands, a post overrun, an assault, a
-- day won, a wreck, a cook-off) go into a capped chronicle; regions that see enough of them earn a permanent name;
-- destroyed vehicles can leave a frozen hulk and a scorch mark behind, and a place that earns its name gets one frozen
-- marker (a grave or a pole) where it happened. The remembered heat is also laid on the field at load, so route planners
-- keep away from old killing ground from the first minute. Everything is event-driven (no per-tick work),
-- capped, kept per map in data/tw_bases/maps/<map>_memory.json, and restored on map load and after a map cleanup.
-- The vehicle provider's own events reach this file through its memory file (Record, Hulk and Scar are the interface).
-- The pure parts (names, text, validation, the network snapshot) live in sh_memory.lua.

TW.Memory = TW.Memory or {}
local M = TW.Memory
M.Chronicle = M.Chronicle or {}
M.Regions = M.Regions or {} -- grid name -> region record (heat and naming)
M.Hulks = M.Hulks or {} -- { Ent, Rec }, oldest first
M.Scars = M.Scars or {} -- { x, y, z }, oldest first
M.Marks = M.Marks or {} -- { Ent, Rec }, oldest first: one marker per named place
M.Held = M.Held or {} -- regions seen held at least once this session: only a change of hands is history
M.Suspended = M.Suspended or false -- a cleanup or shutdown is wiping the entities: their removal is not damage

local AMBER = Color(255, 208, 64)
local HULK_COLOR = Color(44, 42, 38)
local DECAL_UP, DECAL_DOWN, SAVE_GAP, PUBLISH_GAP = 48, 256, 30, 2
-- A hulk's hit points come from its physics mass, clamped so a light prop still takes a few hits and a heavy hull still falls.
local HULK_HP_PER_KG, HULK_HP_MIN, HULK_HP_MAX = 0.25, 200, 3000
-- A route avoids each hulk with a flat circle (its radius plus most of the hull's footprint); only those near the start count.
local HULK_AVOID_W, HULK_AVOID_MAX, HULK_AVOID_RANGE2, HULK_AVOID_FOOT = 6, 12, 5000 * 5000, 0.6

-- A marker stands on the first spot of a spiral around the region's heart (MARK_TRIES spots MARK_STEP apart) that is level
-- ground, dry, outside every safe zone and at least MARK_CLEAR from any human.
local MARK_UP, MARK_DOWN, MARK_TRIES, MARK_STEP, MARK_LEVEL, MARK_CLEAR, MARK_DELAY = 256, 512, 14, 48, 0.8, 128, 1
-- Remembered heat on the field: each region lays OLD_PER_HEAT per point of weighted heat (capped at Field.MAX per cell)
-- over a disc of OLD_REACH_MAX at most.
M.OLD_PER_HEAT, M.OLD_CH = 0.25, "old"
local OLD_REACH_MAX = 3000

local function MapFile() return "tw_bases/maps/" .. game.GetMap() .. "_memory.json" end
local function Fail(err) ErrorNoHalt("[TW] memory: " .. tostring(err) .. "\n") end
--- A hook body that cannot break the war: this feature is cosmetic, so its errors are reported and stop there.
local function Safe(fn) return function(...) local ok, err = pcall(fn, ...) if not ok then Fail(err) end end end
M.Safe = Safe

function M.Enabled() return TW.CV.Memory:GetBool() end

-- Nothing TW invents stands on the map. No hulks, marks or ruins are laid, restored or saved; what an older
-- load left standing is removed (M.Purge); scars (TW's drawn ground marks) go the same way. The chronicle and place names stay.
M.PROPS = false

local function SideName(base) return IsValid(base) and base.GetFactionName and base:GetFactionName() or "" end
M.SideName = SideName

--- The chronicle's day number. Nothing advances it: every entry is day 1 unless its facts carry another.
function M.Day() return 1 end

-- Saving and publishing ---------------------------------------------------------------------------------------------

local function PruneHulks()
	for i = #M.Hulks, 1, -1 do if not IsValid(M.Hulks[i].Ent) then table.remove(M.Hulks, i) end end
end

--- Takes a hulk out of the world without it counting as broken (trimming, clearing, restoring).
local function Retire(ent)
	if not IsValid(ent) then return end
	ent.TW_HulkQuiet, ent.TW_MarkQuiet = true, true
	ent:Remove()
end

local function PruneMarks()
	for i = #M.Marks, 1, -1 do if not IsValid(M.Marks[i].Ent) then table.remove(M.Marks, i) end end
end

local function Track(ent, rec) return { Ent = ent, Rec = rec, Pos = ent:GetPos(), Radius = ent:BoundingRadius() } end

function M.Save()
	if not TW.CV.Enabled:GetBool() then return false end -- off: nothing is written over the saves (sv_switch.lua)
	if M.Loaded == nil then M.SaveWanted = true return false end -- never over a file not read yet
	PruneHulks()
	PruneMarks()
	local data = { Version = M.VERSION, Chronicle = M.Chronicle, Regions = {}, Hulks = {}, Scars = M.Scars, Marks = {} }
	for _, rec in pairs(M.Regions) do data.Regions[#data.Regions + 1] = rec end
	table.sort(data.Regions, function(a, b) return a.R < b.R end)
	for _, hulk in ipairs(M.Hulks) do data.Hulks[#data.Hulks + 1] = hulk.Rec end
	for _, mark in ipairs(M.Marks) do data.Marks[#data.Marks + 1] = mark.Rec end
	data.Ruins = M.RuinRecords and M.RuinRecords() or {} -- sv_memory_ruins.lua
	TW.SaveFile(MapFile(), data)
	M.IsDirty = false
	return true
end

function M.Send(target)
	if not (net and TW.Net.Memory) then return end
	net.Start(TW.Net.Memory)
	M.WriteSnapshot(net, M.Snapshot(M))
	if target then net.Send(target) else net.Broadcast() end
end

--- Something changed: a save within SAVE_GAP seconds and one snapshot to the players within PUBLISH_GAP, however many changes.
function M.Dirty()
	M.IsDirty = true
	if not timer.Exists("TW_MemorySave") then timer.Create("TW_MemorySave", SAVE_GAP, 1, M.Save) end
	if not timer.Exists("TW_MemoryPublish") then timer.Create("TW_MemoryPublish", PUBLISH_GAP, 1, function() M.Send() end) end
end

-- Scars --------------------------------------------------------------------------------------------------------------

-- The ground under a point. A scar is not an engine decal: the engine keeps 2048 and drops the oldest, so in a busy
-- war every old scorch went (level 6, FOUNDATIONS "Level 6 built"). Each client draws the kept list itself
-- (cl_memory.lua), from the memory snapshot.
local function Ground(x, y, z)
	local tr = util.TraceLine({ start = Vector(x, y, z + DECAL_UP), endpos = Vector(x, y, z - DECAL_DOWN), mask = MASK_SOLID_BRUSHONLY })
	if not tr.Hit or tr.HitSky then return nil end
	return tr.HitPos
end

--- A mark on the world under Pos, of Kind (M.SCAR_KIND: "blood", "crater", "burn"; a scorch otherwise) and Weight
--- (1..7): the place is kept (up to MAX_SCARS) and drawn by every client (cl_scars.lua). Nothing stays in water.
function M.Scar(pos, kind, weight)
	if not M.PROPS or not M.Enabled() or not pos then return end
	local clean = M.Clean({ Scars = { { x = pos.x, y = pos.y, z = pos.z, k = M.SCAR_KIND[kind], n = weight } } }).Scars[1]
	local hit = clean and Ground(clean.x, clean.y, clean.z)
	if not hit or bit.band(util.PointContents(hit + Vector(0, 0, 4)), CONTENTS_WATER) ~= 0 then return end
	M.Push(M.Scars, { x = hit.x, y = hit.y, z = hit.z, k = clean.k, n = clean.n }, M.MAX_SCARS)
	M.Dirty()
end

-- Hulks --------------------------------------------------------------------------------------------------------------

-- Stock models that once stood in for a dead vehicle: a saved one is never laid again.
local STAND_IN = { ["models/props_vehicles/apc001.mdl"] = true, ["models/props_vehicles/car002a_physics.mdl"] = true }

local function SpawnHulk(rec)
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return nil end
	ent:SetModel(rec.M)
	ent:SetPos(Vector(rec.X, rec.Y, rec.Z))
	ent:SetAngles(Angle(rec.P, rec.W, rec.R))
	ent:Spawn()
	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then ent:Remove() return nil end -- no physics mesh: nothing solid to stand behind
	phys:EnableMotion(false)
	ent:SetColor(HULK_COLOR)
	ent.TW_Hulk, ent.PhysgunDisabled, ent.DoNotDuplicate = true, true, true
	local ok, mass = pcall(phys.GetMass, phys)
	ent.TW_HulkMaxHP = M.HulkHP(ok and mass or nil)
	ent.TW_HulkHP = ent.TW_HulkMaxHP
	ent.CanTool = function() return false end
	ent:SetNW2String("TW_Hulk", rec.C)
	return ent
end

--- True when a standing hulk lies across the line From -> To, so a sight check that passes through props (the
--- anti-armour sight) still stops at a hulk. Each hulk costs a distance check; only one near the line gets its box test.
function M.HulkBlocks(from, to)
	local list = M.Hulks
	if #list == 0 then return false end
	local delta = to - from
	local len2 = delta:Dot(delta)
	for i = 1, #list do
		local ent = list[i].Ent
		if IsValid(ent) then
			local c, r = ent:WorldSpaceCenter(), ent:BoundingRadius()
			local t = len2 > 0 and math.Clamp((c - from):Dot(delta) / len2, 0, 1) or 0
			if (from + delta * t):DistToSqr(c) <= r * r
				and util.IntersectRayWithOBB(from, delta, ent:GetPos(), ent:GetAngles(), ent:OBBMins(), ent:OBBMaxs()) then
				return true
			end
		end
	end
	return false
end

--- Hit points of a hulk of Mass kilograms: proportional, clamped to HULK_HP_MIN..HULK_HP_MAX; anything that is not a finite
--- number counts as the lightest.
function M.HulkHP(mass)
	if type(mass) ~= "number" or mass ~= mass then return HULK_HP_MIN end
	return math.Clamp(math.floor(mass * HULK_HP_PER_KG), HULK_HP_MIN, HULK_HP_MAX)
end

local function DropHulk(ent)
	for i = #M.Hulks, 1, -1 do if M.Hulks[i].Ent == ent then table.remove(M.Hulks, i) return end end
end

--- The hulk is gone for good (shot apart, or removed by something else): a blast, a scar, a line in the chronicle, and it
--- stays gone on the next map load. Counts once per hulk. Removing = true when the entity is already being removed.
local function Shatter(ent, removing)
	if not ent.TW_Hulk or ent.TW_HulkBroken then return false end
	ent.TW_HulkBroken = true
	DropHulk(ent)
	local pos = ent:GetPos()
	local fx = EffectData()
	fx:SetOrigin(pos)
	util.Effect("Explosion", fx, true, true)
	M.Scar(pos, "crater", 5)
	M.Record("event", pos, { Unit = "hulk_broken", Side = "" })
	M.Dirty()
	if not removing then ent:Remove() end
	return true
end

--- Takes Amount hit points off a hulk (Attacker is not used: a hulk has no owner to credit). Returns true when this
--- call broke it. Amount is sanitised: only a positive number counts, and one hit never takes more than a full hulk's worth.
function M.DamageHulk(ent, amount, _attacker)
	if not IsValid(ent) or not ent.TW_Hulk or ent.TW_HulkBroken then return false end
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then return false end
	local hp = type(ent.TW_HulkHP) == "number" and ent.TW_HulkHP or HULK_HP_MAX
	hp = hp - math.min(amount, HULK_HP_MAX)
	ent.TW_HulkHP = hp
	if hp > 0 then return false end
	return Shatter(ent, false)
end

--- Appends flat route avoidances (same shape as the cover avoidance: { pos, radiusSqr, weight, true }) for the standing
--- hulks near From, for a vehicle of Footprint: each is solid and frozen, so a hull that meets one stalls on it. At most
--- HULK_AVOID_MAX, the oldest first.
function M.HulkAvoid(from, footprint, avoid)
	local added = 0
	for i = 1, #M.Hulks do
		local hulk = M.Hulks[i]
		local pos = hulk.Pos
		if pos and IsValid(hulk.Ent) and (pos.x - from.x) ^ 2 + (pos.y - from.y) ^ 2 < HULK_AVOID_RANGE2 then
			local r = hulk.Radius + footprint * HULK_AVOID_FOOT
			avoid[#avoid + 1] = { pos, r * r, HULK_AVOID_W, true }
			added = added + 1
			if added >= HULK_AVOID_MAX then break end
		end
	end
	return added
end

local function Occupied(ent)
	local reach = ent:BoundingRadius() + 32
	for _, ply in ipairs(player.GetAll()) do
		if ply:GetPos():DistToSqr(ent:GetPos()) < reach * reach then return true end
	end
	return false
end

--- Removes the oldest hulks beyond the cap (tw_memory_hulks, at most MAX_HULKS). A vehicle's own wreck is not counted:
--- it steps down only out of sight (Wreck.Age).
function M.TrimHulks()
	PruneHulks()
	local over = -math.Clamp(TW.CV.MemoryHulks:GetInt(), 0, M.MAX_HULKS)
	for _, hulk in ipairs(M.Hulks) do if not hulk.Vehicle then over = over + 1 end end
	local i = 1
	while over > 0 and M.Hulks[i] do
		if M.Hulks[i].Vehicle then i = i + 1
		else
			Retire(table.remove(M.Hulks, i).Ent)
			over = over - 1
		end
	end
end

--- Takes away the stock stand-in hulks (a hulk with a record): models laid for a dead vehicle before the vehicle became its
--- own wreck (laid by an older version; it has no record). Nothing lays one now; saved by older versions they stood about as
--- black wheels, bombs and engine blocks. Once per run of the game, when this file is loaded.
function M.DropStandIns()
	local gone = 0
	for i = #M.Hulks, 1, -1 do
		if M.Hulks[i].Rec then
			Retire(table.remove(M.Hulks, i).Ent)
			gone = gone + 1
		end
	end
	if gone > 0 then M.Dirty() end
	return gone
end
if not M.StandInsDropped then
	M.StandInsDropped = true
	M.DropStandIns()
end

--- Leaves a frozen, darkened copy of Model at Pos/Ang as cover, with its story (Facts: Kind, Day, Side, Unit, Foe, Gun).
--- Returns the entity, or nil (switched off, over nothing, unknown model, a player in the way).
function M.Hulk(model, pos, ang, facts)
	if not M.PROPS or not M.Enabled() or math.Clamp(TW.CV.MemoryHulks:GetInt(), 0, M.MAX_HULKS) == 0 then return nil end
	if type(model) ~= "string" or not util.IsValidModel(model) or not pos or not ang then return nil end
	local rec = M.Clean({ Hulks = { { M = model, X = pos.x, Y = pos.y, Z = pos.z, P = ang.p, W = ang.y, R = ang.r, C = M.Caption(facts or {}) } } }).Hulks[1]
	local ent = rec and SpawnHulk(rec)
	if not ent then return nil end
	if Occupied(ent) then Retire(ent) return nil end
	M.Hulks[#M.Hulks + 1] = Track(ent, rec)
	M.TrimHulks()
	M.Dirty()
	return ent
end

-- Markers ------------------------------------------------------------------------------------------------------------

--- A frozen prop of record Rec that nobody can move or copy, flagged Flag; nil when its model has no physics.
function M.SpawnProp(rec, flag)
	local ent = ents.Create("prop_physics")
	if not IsValid(ent) then return nil end
	ent:SetModel(rec.M)
	ent:SetPos(Vector(rec.X, rec.Y, rec.Z))
	ent:SetAngles(Angle(0, rec.W, 0))
	ent:Spawn()
	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then ent:Remove() return nil end
	phys:EnableMotion(false)
	ent:SetCollisionGroup(COLLISION_GROUP_DEBRIS) -- never in the way of a vehicle or a soldier
	ent[flag], ent.PhysgunDisabled, ent.DoNotDuplicate = true, true, true
	ent.CanTool = function() return false end
	return ent
end

local function SpawnMark(rec)
	local ent = M.SpawnProp(rec, "TW_Mark")
	if ent then ent:SetNW2String("TW_Mark", rec.R) end
	return ent
end

local function DropMark(ent)
	for i = #M.Marks, 1, -1 do if M.Marks[i].Ent == ent then table.remove(M.Marks, i) return end end
end

--- Removes the oldest markers beyond MARKERS_MAX.
function M.TrimMarks()
	PruneMarks()
	while #M.Marks > M.MARKERS_MAX do Retire(table.remove(M.Marks, 1).Ent) end
end

local function Wet(pos)
	return util.PointContents and CONTENTS_WATER and bit.band(util.PointContents(pos + Vector(0, 0, 8)) or 0, CONTENTS_WATER) ~= 0
end

local function NearHuman(pos)
	for _, ply in ipairs(player.GetAll()) do
		if IsValid(ply) and not ply:IsBot() and ply:GetPos():DistToSqr(pos) < MARK_CLEAR * MARK_CLEAR then return true end
	end
	return false
end

--- The ground for a marker around (Cx, Cy, Cz): found by trace on the world only, or nil.
local function MarkSpot(cx, cy, cz)
	for i = 0, MARK_TRIES - 1 do
		local reach, turn = MARK_STEP * math.sqrt(i), i * 2.4
		local x, y = cx + reach * math.cos(turn), cy + reach * math.sin(turn)
		local tr = util.TraceLine({ start = Vector(x, y, cz + MARK_UP), endpos = Vector(x, y, cz - MARK_DOWN), mask = MASK_SOLID_BRUSHONLY })
		if tr.Hit and not tr.HitSky and not tr.StartSolid and tr.HitNormal.z >= MARK_LEVEL then
			local pos = tr.HitPos
			if not Wet(pos) and not (TW.InAnySafeZone and TW.InAnySafeZone(pos)) and not NearHuman(pos) then return pos end
		end
	end
	return nil
end

--- Plants the marker of the place Name (a region grid name) near Pos, its model chosen by Kind (the dominant history).
--- Returns the entity, or nil (switched off, one stands already, no model, no fitting ground).
function M.Mark(name, pos, kind)
	if not M.PROPS or not M.Enabled() or type(name) ~= "string" or not pos then return nil end
	PruneMarks()
	for _, mark in ipairs(M.Marks) do if mark.Rec.R == name then return nil end end
	local model = M.MarkModel(kind, name)
	if not model or not util.IsValidModel(model) then return nil end
	local spot = MarkSpot(pos.x, pos.y, pos.z)
	if not spot then return nil end
	local rec = M.Clean({ Marks = { { M = model, X = spot.x, Y = spot.y, Z = spot.z, W = M.Hash(name) % 360, R = name } } }).Marks[1]
	local ent = rec and SpawnMark(rec)
	if not ent then return nil end
	M.Marks[#M.Marks + 1] = { Ent = ent, Rec = rec }
	M.TrimMarks()
	M.Dirty()
	return ent
end

-- The field --------------------------------------------------------------------------------------------------------

--- The half-width of a region in world units (its block of cells), bounded.
local function RegionReach()
	local size, block = TW.Sectors and TW.Sectors.Size, TW.Regions and TW.Regions.BLOCK
	local reach = type(size) == "number" and type(block) == "number" and size * block / 2 or TW.Field.CELL * 4
	return math.Clamp(reach, TW.Field.CELL, OLD_REACH_MAX)
end

--- Lays the remembered heat of every region on the field's "old" channel (side-agnostic, long half-life, never saved: it is
--- derived from this memory), so planners price last week's killing ground from the first minute. Replaces what was there.
--- Returns the number of regions laid.
function M.SeedField()
	local field = TW.Field
	if not (field and field.Deposit and field.Ch and M.Enabled()) then return 0 end
	field.Ch[M.OLD_CH] = nil
	local reach, now, laid = RegionReach(), CurTime(), 0
	for _, rec in pairs(M.Regions) do
		local heat = M.Heat(rec)
		if heat > 0 then
			field.Deposit(M.OLD_CH, rec.X, rec.Y, math.min(field.MAX, heat * M.OLD_PER_HEAT), reach, now)
			laid = laid + 1
		end
	end
	return laid
end

-- Chronicle and names -----------------------------------------------------------------------------------------------

local HEAT_OF = { wreck = "wreck", cookoff = "cookoff", region = "region", post = "post", assault = "assault", repulse = "assault", stand = "assault" }

local function UsedNames()
	local used = {}
	for _, rec in pairs(M.Regions) do if rec.N then used[rec.N.Kind .. ":" .. rec.N.Idx] = true end end
	return used
end

--- Counts the event in the region it happened in; the region that passes the heat threshold is named and the naming told.
local function Heat(region, kind, side)
	local name = region:GetName()
	local pos = region:GetPos()
	local rec = M.Regions[name]
	if not rec then
		if table.Count(M.Regions) >= M.MAX_REGIONS then return end
		rec = M.NewRegion(name, math.floor(pos.x), math.floor(pos.y))
		M.Regions[name] = rec
	end
	M.Bump(rec, kind, side)
	if not M.Name(rec, game.GetMap(), UsedNames()) then return end
	local text = M.PlaceText(rec.N)
	M.Record("place", pos, { Region = name })
	local kind = rec.N.Kind
	timer.Simple(MARK_DELAY, Safe(function() M.Mark(name, pos, kind) end)) -- not inside whatever event named the place
	if TW.Notify and text then TW.Notify(TW.L("memory.named", "%s is now known as %s.", name, text), AMBER) end
end

--- Adds a chronicle entry for Kind at Pos. Facts: Side, Unit, Foe, Gun, Day, HeatSide (the side the region's history is
--- told for, default Side). Returns the entry, or nil when memory is off or the data is not sound.
function M.Record(kind, pos, facts)
	if not M.Enabled() or not pos then return nil end
	facts = type(facts) == "table" and facts or {}
	local region = TW.Regions and TW.Regions.At and TW.Regions.At(pos.x, pos.y)
	local entry = M.CleanEntry({ Kind = kind, Day = facts.Day or M.Day(), Time = os.time(), X = pos.x, Y = pos.y, Z = pos.z,
		Region = facts.Region or (region and region:GetName() or ""), Side = facts.Side, Unit = facts.Unit, Foe = facts.Foe, Gun = facts.Gun })
	if not entry then return nil end
	M.Push(M.Chronicle, entry, M.MAX_CHRON)
	M.Dirty()
	if region and HEAT_OF[kind] then Heat(region, HEAT_OF[kind], facts.HeatSide or facts.Side) end
	return entry
end

--- Lays every remembered hulk again (map load, or after a cleanup wiped them); a hulk still standing is replaced. Scars are
--- drawn by the clients, so a cleanup cannot wipe them.
--- Removes every hulk, mark, ruin and scar, and forgets them (clients are told).
function M.Purge()
	for _, hulk in ipairs(M.Hulks) do Retire(hulk.Ent) end
	for _, mark in ipairs(M.Marks) do Retire(mark.Ent) end
	M.Hulks, M.Marks, M.Scars = {}, {}, {}
	if M.SetRuins then M.SetRuins({}) end
	for _, ent in ipairs(ents.GetAll()) do
		if ent.TW_Hulk or ent.TW_Mark or ent.TW_Ruin then Retire(ent) end
	end

	if M.Loaded ~= nil then M.Dirty() end
end

function M.Restore()
	if not TW.CV.Enabled:GetBool() then return end -- off: nothing is laid (sv_switch.lua)
	M.Suspended = false
	if not M.PROPS then M.Purge() end
	local list = M.Hulks
	M.Hulks = {}
	for _, hulk in ipairs(list) do
		TW.Yield() -- in the job of a map's start: a few a tick
		Retire(hulk.Ent)
		if hulk.Rec and not STAND_IN[hulk.Rec.M] then -- a vehicle's own wreck has no record: its parts went with it
			local ok, ent = pcall(SpawnHulk, hulk.Rec)
			if ok and ent then M.Hulks[#M.Hulks + 1] = Track(ent, hulk.Rec) elseif not ok then Fail(ent) end
		end
	end
	M.TrimHulks()
	local marks = M.Marks
	M.Marks = {}
	for _, mark in ipairs(marks) do
		TW.Yield()
		Retire(mark.Ent)
		local ok, ent = pcall(SpawnMark, mark.Rec)
		if ok and ent then M.Marks[#M.Marks + 1] = { Ent = ent, Rec = mark.Rec } elseif not ok then Fail(ent) end
	end
	M.TrimMarks()
	if M.RestoreRuins then
		local laid, why = pcall(M.RestoreRuins)
		if not laid then Fail(why) end
	end
	local seeded, why = pcall(M.SeedField)
	if not seeded then Fail(why) end
end

-- Files --------------------------------------------------------------------------------------------------------------

--- Reads the map's memory once (a bad file is set aside as .bad), then lays hulks and scars. Saving waits until this ran.
function M.Load()
	if not TW.CV.Enabled:GetBool() then return end
	local raw = file.Read(MapFile(), "DATA")
	local data = raw and raw ~= "" and #raw < 2e6 and M.Clean(util.JSONToTable(raw)) or nil
	if raw and raw ~= "" and not data then
		if file.Delete then file.Delete(MapFile() .. ".bad") end
		if file.Rename then file.Rename(MapFile(), MapFile() .. ".bad") end
		TW.Print("[TW] memory file " .. MapFile() .. " is unreadable: moved to .bad, starting without it")
	end
	if data then
		for _, hulk in ipairs(M.Hulks) do Retire(hulk.Ent) end
		M.Chronicle, M.Scars, M.Regions, M.Hulks = data.Chronicle, data.Scars, {}, {}
		for _, rec in ipairs(data.Regions) do M.Regions[rec.R] = rec end
		for _, rec in ipairs(data.Hulks) do M.Hulks[#M.Hulks + 1] = { Rec = rec } end
		for _, mark in ipairs(M.Marks) do Retire(mark.Ent) end
		M.Marks = {}
		for _, rec in ipairs(data.Marks) do M.Marks[#M.Marks + 1] = { Rec = rec } end
		if M.SetRuins then M.SetRuins(data.Ruins) end
		M.Restore()
	end
	M.Loaded = true
	if M.SaveWanted then M.SaveWanted = nil M.Dirty() end
end

--- Lays everything again. A load still running is begun anew from the file: it holds records that are not laid yet.
function M.Relay()
	if M.Loaded then M.Restore() else TW.Job("memory_load", M.Load) end
end

--- Wipes this map's memory: the chronicle, the names, the hulks and the saved file (scorch marks fade with the next map load).
function M.Clear()
	for _, hulk in ipairs(M.Hulks) do Retire(hulk.Ent) end
	for _, mark in ipairs(M.Marks) do Retire(mark.Ent) end
	M.Chronicle, M.Regions, M.Hulks, M.Scars, M.Marks, M.Held = {}, {}, {}, {}, {}, {}
	if M.SetRuins then M.SetRuins({}) end
	if TW.Field and TW.Field.Ch then TW.Field.Ch[M.OLD_CH] = nil end
	file.Delete(MapFile())
	if TW.JobRunning("memory_load") then M.Relay() end -- or it would go on laying what was wiped
	M.Send()
end

-- Hooks --------------------------------------------------------------------------------------------------------------

hook.Add("TW_RegionLost", "TW_Memory", Safe(function(region) M.Held[region:GetName()] = true end))
hook.Add("TW_RegionTaken", "TW_Memory", Safe(function(region, base)
	local held = M.Held[region:GetName()]
	M.Held[region:GetName()] = true
	if held then M.Record("region", region:GetPos(), { Side = SideName(base) }) end
end))
hook.Add("TW_PostFell", "TW_Memory", Safe(function(post, taker)
	M.Record("post", post.Pos, { Side = SideName(taker), Foe = SideName(post.Owner), HeatSide = SideName(post.Owner) })
end))
hook.Add("TW_AssaultEnded", "TW_Memory", Safe(function(base, region, taken)
	if IsValid(region) then M.Record(taken and "assault" or "repulse", region:GetPos(), { Side = SideName(base) }) end
end))
-- A squad holding ground (an order in STAND_ORDERS) whose last man died there: a last stand. sv_infantry.lua stamps
-- LastPos, LastDied and LastOrder; a squad cut down on the move, or removed by a cleanup, is no stand.
M.STAND_ORDERS = { garrison = true, ambush = true }
hook.Add("TW_SquadWiped", "TW_Memory", Safe(function(squad)
	if M.Suspended or not (squad and squad.LastDied and squad.LastPos and M.STAND_ORDERS[squad.LastOrder]) then return end
	M.Record("stand", squad.LastPos, { Side = SideName(squad.Base) })
end))
-- Soldiers breaking glass or a breakable on their way (sv_ways_follow.lua): told at most once per region per BREACH_GAP s.
M.BREACH_GAP = 600
M.Breached = M.Breached or {}
hook.Add("TW_Breach", "TW_Memory", Safe(function(soldier, pos)
	if M.Suspended or not pos then return end
	local region = TW.Regions and TW.Regions.At and TW.Regions.At(pos.x, pos.y)
	local key, now = region and region:GetName() or "", CurTime()
	if now < (M.Breached[key] or -math.huge) then return end
	M.Breached[key] = now + M.BREACH_GAP
	local squad = IsValid(soldier) and soldier.TW_Squad
	M.Record("event", pos, { Unit = "breach", Side = SideName(squad and squad.Base) })
end))
hook.Add("ShutDown", "TW_Memory", function()
	M.Suspended = true
	if M.IsDirty then pcall(M.Save) end
end)
hook.Add("PreCleanupMap", "TW_Memory", function() M.Suspended = true end)
-- Generic damage (bullets, explosions, crushing) reaches a hulk here; the vehicle provider adds its own damage on top.
hook.Add("EntityTakeDamage", "TW_Memory", Safe(function(ent, info)
	if not ent.TW_Hulk or ent.TW_Wreck and info:IsDamageType(DMG_BURN) then return end -- a wreck's own fire does not eat it
	M.DamageHulk(ent, info:GetDamage(), info:GetAttacker())
end))
-- A marker takes no damage; one removed by anything but this file is simply gone (see EntityRemoved below).
hook.Add("EntityTakeDamage", "TW_MemoryMark", function(ent) if ent.TW_Mark then return true end end)
-- A hulk removed by anything but this file counts as broken, unless the whole map is being wiped.
hook.Add("EntityRemoved", "TW_Memory", Safe(function(ent)
	if ent.TW_Hulk and not ent.TW_HulkQuiet and not M.Suspended then Shatter(ent, true) end
	if ent.TW_Mark and not ent.TW_MarkQuiet and not M.Suspended then DropMark(ent) M.Dirty() end -- taken away by someone: simply gone
end))
hook.Add("PlayerInitialSpawn", "TW_Memory", function(ply)
	timer.Simple(6, function() if IsValid(ply) then M.Send(ply) end end) -- after the territory (sv_sectors.lua, 5 s)
end)
hook.Add("InitPostEntity", "TW_Memory", function() timer.Simple(4, function() TW.Job("memory_load", M.Load) end) end)
hook.Add("PostCleanupMap", "TW_Memory", function() timer.Simple(2, Safe(M.Relay)) end)
-- Loaded after map start (a Lua refresh): InitPostEntity has passed, so read the file now.
if M.Loaded == nil and CurTime() > 5 then timer.Simple(0, M.Load) end
-- A refresh of this file republishes the snapshot, so the clients (refreshed with it) have the scars to draw.
if M.Loaded ~= nil then timer.Simple(1, function() M.Send() end) end

cvars.AddChangeCallback("tw_memory_hulks", function() M.TrimHulks() end, "TW_Memory")
concommand.Add("tw_memory_clear", function(ply)
	if not TW.Allowed(ply, "destructive") then return end
	M.Clear()
	TW.Notify(TW.L("memory.cleared", "The map's memory was wiped."), AMBER)
end, nil, "Wipes this map's battlefield memory: the chronicle, the place names and the hulks.")

timer.Simple(0, function() if not M.PROPS then M.Purge() end end) -- a reload clears what the last load laid
