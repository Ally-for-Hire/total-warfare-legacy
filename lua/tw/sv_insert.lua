-- Insert AI (PLAN Phase 5): a player hands their own ACF vehicle to TW's AI, which drives and fights it for the player's
-- side through the same unit brain as every TW vehicle, and hands it back on recall or when the player takes the wheel.
--   tw_ai_insert   aim at your vehicle: it must be yours (every owned part), have an ACF All-In-One controller linked to
--                  its baseplate, be empty, not already driven by TW; you must have joined a side; at most
--                  tw_ai_insert_max at once.
--   tw_ai_recall   every vehicle you gave to the AI is yours again, as it is.
--   tw_enlist      aim at your vehicle (same rules, no cap): an AdvDupe2 copy joins the vehicle library, so bases buy and
--                  field your design. Each player keeps insert.ENLIST_MAX designs; a new one replaces the oldest.
-- TW never removes an inserted vehicle: recycling, despawning or its death only release it (no supply refund). Its parts
-- stay owned by the player; ACF legality and crew rules apply as to every vehicle.

TW = TW or {}
TW.Insert = TW.Insert or {}
local insert = TW.Insert

insert.MaxCV = TW.CV.InsertMax

--- Number of live vehicles Ply has given to the AI.
function insert.Count(ply)
	local count = 0
	for _, unit in ipairs(TW.Units and TW.Units.List or {}) do if unit.Inserted and unit.Owner == ply and unit.Alive then count = count + 1 end end
	return count
end

local function Seated(ent)
	if ent.GetDriver and IsValid(ent:GetDriver()) then return true end
	return IsValid(ent.Driver) and ent.Driver.IsPlayer and ent.Driver:IsPlayer() or false
end

--- Can Ply give the vehicle Ent belongs to to the AI? Returns true, contraption, controller, parts; or false, reason.
--- AnyCount skips the insert cap (enlisting copies the vehicle, the player keeps it).
function insert.Check(ply, ent, anyCount)
	if not IsValid(ent) then return false, "Aim at your ACF vehicle." end
	local contraption = ent.CFW_GetContraption and ent:CFW_GetContraption()
	if not (contraption and istable(contraption.ents)) then return false, "That is not part of a vehicle." end
	local ctrl
	for part in pairs(istable(contraption.entsbyclass) and contraption.entsbyclass.acf_controller or {}) do
		if IsValid(part) and IsValid(TW.ACFLink(part:GetTable(), "Baseplate")) then ctrl = part break end
	end
	if not ctrl then return false, "It needs an ACF All-In-One controller linked to its baseplate." end
	local entList = {}
	for part in pairs(contraption.ents) do
		if IsValid(part) then
			if part.TW_Unit then return false, "TW is already driving that vehicle." end
			local owner = part.CPPIGetOwner and part:CPPIGetOwner()
			if IsValid(owner) and owner ~= ply then return false, "Only your own vehicle can be given to the AI." end
			if Seated(part) then return false, "Someone is sitting in it." end
			entList[#entList + 1] = part
		end
	end
	if not anyCount and insert.Count(ply) >= insert.MaxCV:GetInt() then return false, "You already have " .. insert.Count(ply) .. " vehicles with the AI (tw_ai_insert_max)." end
	return true, contraption, ctrl, entList
end

--- Gives the vehicle under Ply's crosshair to the AI of Ply's side (or Base). Returns true, unit; or false, reason.
function insert.Insert(ply, base)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	local trace = ply:GetEyeTrace()
	local ok, contraption, ctrl, entList = insert.Check(ply, trace and trace.Entity)
	if not ok then return false, contraption end
	base = base or TW.PlayerBase(ply)
	if not IsValid(base) then return false, "Join a side first (TW menu), then give it your vehicle." end
	local quota = TW.Quota
	if quota and quota.Used() >= quota.Ceiling() then -- the war is full: your side hands back a calm vehicle for yours
		local mine = {}
		for _, u in ipairs(TW.Units.All()) do if u.Base == base then mine[#mine + 1] = u end end
		local victim = quota.Victim(mine, CurTime(), TW.Vehicles.Price, function() return math.huge end, 0, nil, false)
		if not victim then return false, "The war already fields tw_max_units vehicles and your side has none calm to hand back." end
		victim:Recycle()
	end
	local entry = { ID = "insert:" .. tostring(ply:SteamID64()) .. ":" .. ctrl:EntIndex(), Name = ply:Nick() .. "'s vehicle", Inserted = true }
	local unit = TW.Units.Create(base, entry, entList, { ctrl })
	unit.Inserted, unit.Owner, unit.ActivateAt, unit.Price = true, ply, CurTime(), 0
	return true, unit
end

insert.ENLIST_MAX, insert.ENLIST_DIR, insert.ENLIST_COOL = 3, "tw_vehicles/enlisted", 10

function insert.EnlistPath(sid, slot) return insert.ENLIST_DIR .. "/" .. sid .. "_" .. slot .. ".txt" end

--- Slot for Sid's next design: the first free one, else the oldest.
function insert.EnlistSlot(lib, sid, max)
	local oldest, oldestAt
	for slot = 1, max do
		local entry = lib[insert.EnlistPath(sid, slot)]
		if not entry then return slot end
		if not oldestAt or (entry.EnlistedAt or 0) < oldestAt then oldest, oldestAt = slot, entry.EnlistedAt or 0 end
	end
	return oldest
end

--- Copies the vehicle under Ply's crosshair into the library through AdvDupe2's own copier and encoder (the same file its
--- tool saves), so every base can buy it. Returns true, library id; or false, reason.
function insert.Enlist(ply)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	if not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Copy and AdvDupe2.Encode) then
		return false, "Enlisting needs Advanced Duplicator 2 on the server."
	end
	local now = CurTime()
	if now < (ply.TW_EnlistAt or 0) then return false, "Wait a few seconds before enlisting another design." end
	local trace = ply:GetEyeTrace()
	local ok, ctrlOrWhy, ctrl = insert.Check(ply, trace and trace.Entity, true)
	if not ok then return false, ctrlOrWhy end
	ply.TW_EnlistAt = now + insert.ENLIST_COOL -- the copy, encode, file write and decode below are the costly part
	local plate = TW.ACFLink(ctrl:GetTable(), "Baseplate")
	local platePos = plate:GetPos()
	local tab = { Entities = {}, Constraints = {}, HeadEnt = { Index = plate:EntIndex(), Pos = platePos }, Description = "Enlisted by " .. ply:Nick() }
	local ground = util.TraceLine({ start = platePos + Vector(0, 0, 1), endpos = platePos - Vector(0, 0, 50000), mask = MASK_NPCWORLDSTATIC })
	tab.HeadEnt.Z = ground.Hit and math.abs(platePos.z - ground.HitPos.z) or 0
	AdvDupe2.duplicator.Copy(ply, plate, tab.Entities, tab.Constraints, platePos)
	local keys, sorted = {}, {}
	for key in pairs(tab.Constraints) do keys[#keys + 1] = key end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for index, key in ipairs(keys) do sorted[index] = tab.Constraints[key] end
	tab.Constraints = sorted
	local vehicles, sid, data = TW.Vehicles, tostring(ply:SteamID64()), nil
	AdvDupe2.Encode(tab, AdvDupe2.GenerateDupeStamp(ply), function(encoded) data = encoded end)
	if not data then return false, "AdvDupe2 could not encode it." end
	local slot = insert.EnlistSlot(vehicles.Library, sid, insert.ENLIST_MAX)
	local path = insert.EnlistPath(sid, slot)
	file.CreateDir(insert.ENLIST_DIR)
	file.Write(path, data)
	local added, why = vehicles.Add(path, ply:Nick() .. "'s build " .. slot)
	if not added then return false, why end
	local libEntry = vehicles.Library[path]
	libEntry.EnlistedBy, libEntry.EnlistedSID, libEntry.EnlistedAt, libEntry.Enabled = ply:Nick(), sid, os.time(), true
	local readable, decodeErr = vehicles.Decode(libEntry)
	if not readable then vehicles.Remove(path) return false, "TW cannot field it: " .. tostring(decodeErr) end
	vehicles.Save()
	return true, path
end

--- Hands an inserted vehicle back: TW stops driving it and forgets it; nothing is removed.
function insert.Release(unit, why)
	if not (unit and unit.Inserted) then return end
	if unit.Alive then unit:Shutdown() end
	for _, part in ipairs(unit.Ents or {}) do if IsValid(part) and part.TW_Unit == unit then part.TW_Unit = nil end end
	unit.Released = true
	if TW.Units.UnguardCrew then TW.Units.UnguardCrew(unit.Ents or {}) end -- a player's crew feels G again
	if IsValid(unit.Owner) and TW.NotifyPlayer then TW.NotifyPlayer(unit.Owner, "Your vehicle is yours again (" .. tostring(why) .. ").", Color(130, 230, 140)) end
end

--- Recalls every vehicle Ply gave to the AI. Returns how many.
function insert.Recall(ply)
	local recalled = 0
	for index = #TW.Units.List, 1, -1 do
		local unit = TW.Units.List[index]
		if unit and unit.Inserted and unit.Owner == ply then insert.Release(unit, "recalled") recalled = recalled + 1 end
	end
	return recalled
end

if concommand then
	concommand.Add("tw_ai_insert", function(ply)
		local ok, reason = insert.Insert(ply)
		if TW.NotifyPlayer then
			TW.NotifyPlayer(ply, ok and "The AI is driving your vehicle for your side. Get in, or tw_ai_recall, to take it back." or reason,
				ok and Color(130, 230, 140) or Color(255, 110, 90))
		end
	end, nil, "Give the ACF vehicle you are aiming at to the TW AI of your side.")
	concommand.Add("tw_ai_recall", function(ply)
		local count = insert.Recall(ply)
		if TW.NotifyPlayer and count == 0 then TW.NotifyPlayer(ply, "The AI is not driving any of your vehicles.") end
	end, nil, "Take back every vehicle you gave to the TW AI.")
	concommand.Add("tw_enlist", function(ply)
		local ok, reason = insert.Enlist(ply)
		if TW.NotifyPlayer then
			TW.NotifyPlayer(ply, ok and "Your design is enlisted: bases now build copies of it for the war. Keep your original." or reason,
				ok and Color(130, 230, 140) or Color(255, 110, 90))
		end
	end, nil, "Enlist the ACF vehicle you are aiming at: bases build copies of your design.")
end
if hook then
	hook.Add("PlayerDisconnected", "TW_InsertRelease", function(ply) insert.Recall(ply) end)
end
