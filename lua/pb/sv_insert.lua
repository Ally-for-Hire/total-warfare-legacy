-- Insert AI (PLAN Phase 5): a player hands their own ACF vehicle to PB's AI, which drives and fights it for the player's
-- side through the same unit brain as every PB vehicle, and hands it back on recall or when the player takes the wheel.
--   pb_ai_insert   aim at your vehicle: it must be yours (every owned part), have an ACF All-In-One controller linked to
--                  its baseplate, be empty, not already driven by PB; you must have joined a side; at most
--                  pb_ai_insert_max at once.
--   pb_ai_recall   every vehicle you gave to the AI is yours again, as it is.
--   pb_enlist      aim at your vehicle (same rules, no cap): an AdvDupe2 copy joins the vehicle library, so bases buy and
--                  field your design. Each player keeps I.ENLIST_MAX designs; a new one replaces the oldest.
-- PB never removes an inserted vehicle: recycling, despawning or its death only release it (no supply refund). Its parts
-- stay owned by the player; ACF legality and crew rules apply as to every vehicle.

PB = PB or {}
PB.Insert = PB.Insert or {}
local I = PB.Insert

I.MaxCV = PB.CV.InsertMax

--- Number of live vehicles Ply has given to the AI.
function I.Count(ply)
	local n = 0
	for _, u in ipairs(PB.Units and PB.Units.List or {}) do if u.Inserted and u.Owner == ply and u.Alive then n = n + 1 end end
	return n
end

local function Seated(ent)
	if ent.GetDriver and IsValid(ent:GetDriver()) then return true end
	return IsValid(ent.Driver) and ent.Driver.IsPlayer and ent.Driver:IsPlayer() or false
end

--- Can Ply give the vehicle Ent belongs to to the AI? Returns true, contraption, controller, parts; or false, reason.
--- AnyCount skips the insert cap (enlisting copies the vehicle, the player keeps it).
function I.Check(ply, ent, anyCount)
	if not IsValid(ent) then return false, "Aim at your ACF vehicle." end
	local con = ent.CFW_GetContraption and ent:CFW_GetContraption()
	if not (con and istable(con.ents)) then return false, "That is not part of a vehicle." end
	local ctrl
	for e in pairs(istable(con.entsbyclass) and con.entsbyclass.acf_controller or {}) do
		if IsValid(e) and IsValid(PB.ACFLink(e:GetTable(), "Baseplate")) then ctrl = e break end
	end
	if not ctrl then return false, "It needs an ACF All-In-One controller linked to its baseplate." end
	local entList = {}
	for e in pairs(con.ents) do
		if IsValid(e) then
			if e.PB_Unit then return false, "PB is already driving that vehicle." end
			local owner = e.CPPIGetOwner and e:CPPIGetOwner()
			if IsValid(owner) and owner ~= ply then return false, "Only your own vehicle can be given to the AI." end
			if Seated(e) then return false, "Someone is sitting in it." end
			entList[#entList + 1] = e
		end
	end
	if not anyCount and I.Count(ply) >= I.MaxCV:GetInt() then return false, "You already have " .. I.Count(ply) .. " vehicles with the AI (pb_ai_insert_max)." end
	return true, con, ctrl, entList
end

--- Gives the vehicle under Ply's crosshair to the AI of Ply's side (or Base). Returns true, unit; or false, reason.
function I.Insert(ply, base)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	local tr = ply:GetEyeTrace()
	local ok, con, ctrl, entList = I.Check(ply, tr and tr.Entity)
	if not ok then return false, con end
	base = base or PB.PlayerBase(ply)
	if not IsValid(base) then return false, "Join a side first (PB menu), then give it your vehicle." end
	local entry = { ID = "insert:" .. tostring(ply:SteamID64()) .. ":" .. ctrl:EntIndex(), Name = ply:Nick() .. "'s vehicle", Inserted = true }
	local u = PB.Units.Create(base, entry, entList, { ctrl })
	u.Inserted, u.Owner, u.ActivateAt, u.Price = true, ply, CurTime(), 0
	return true, u
end

I.ENLIST_MAX, I.ENLIST_DIR, I.ENLIST_COOL = 3, "pb_vehicles/enlisted", 10

function I.EnlistPath(sid, slot) return I.ENLIST_DIR .. "/" .. sid .. "_" .. slot .. ".txt" end

--- Slot for Sid's next design: the first free one, else the oldest.
function I.EnlistSlot(lib, sid, max)
	local oldest, at
	for slot = 1, max do
		local e = lib[I.EnlistPath(sid, slot)]
		if not e then return slot end
		if not at or (e.EnlistedAt or 0) < at then oldest, at = slot, e.EnlistedAt or 0 end
	end
	return oldest
end

--- Copies the vehicle under Ply's crosshair into the library through AdvDupe2's own copier and encoder (the same file its
--- tool saves), so every base can buy it. Returns true, library id; or false, reason.
function I.Enlist(ply)
	if not (IsValid(ply) and ply:IsPlayer()) then return false, "Players only." end
	if not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Copy and AdvDupe2.Encode) then
		return false, "Enlisting needs Advanced Duplicator 2 on the server."
	end
	local now = CurTime()
	if now < (ply.PB_EnlistAt or 0) then return false, "Wait a few seconds before enlisting another design." end
	local tr = ply:GetEyeTrace()
	local ok, ctrlOrWhy, ctrl = I.Check(ply, tr and tr.Entity, true)
	if not ok then return false, ctrlOrWhy end
	ply.PB_EnlistAt = now + I.ENLIST_COOL -- the copy, encode, file write and decode below are the costly part
	local plate = PB.ACFLink(ctrl:GetTable(), "Baseplate")
	local at = plate:GetPos()
	local tab = { Entities = {}, Constraints = {}, HeadEnt = { Index = plate:EntIndex(), Pos = at }, Description = "Enlisted by " .. ply:Nick() }
	local g = util.TraceLine({ start = at + Vector(0, 0, 1), endpos = at - Vector(0, 0, 50000), mask = MASK_NPCWORLDSTATIC })
	tab.HeadEnt.Z = g.Hit and math.abs(at.z - g.HitPos.z) or 0
	AdvDupe2.duplicator.Copy(ply, plate, tab.Entities, tab.Constraints, at)
	local keys, sorted = {}, {}
	for k in pairs(tab.Constraints) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	for i2, k in ipairs(keys) do sorted[i2] = tab.Constraints[k] end
	tab.Constraints = sorted
	local v, sid, data = PB.Vehicles, tostring(ply:SteamID64()), nil
	AdvDupe2.Encode(tab, AdvDupe2.GenerateDupeStamp(ply), function(s) data = s end)
	if not data then return false, "AdvDupe2 could not encode it." end
	local slot = I.EnlistSlot(v.Library, sid, I.ENLIST_MAX)
	local path = I.EnlistPath(sid, slot)
	file.CreateDir(I.ENLIST_DIR)
	file.Write(path, data)
	local added, why = v.Add(path, ply:Nick() .. "'s build " .. slot)
	if not added then return false, why end
	local e = v.Library[path]
	e.EnlistedBy, e.EnlistedSID, e.EnlistedAt, e.Enabled = ply:Nick(), sid, os.time(), true
	local readable, decodeErr = v.Decode(e)
	if not readable then v.Remove(path) return false, "PB cannot field it: " .. tostring(decodeErr) end
	v.Save()
	return true, path
end

--- Hands an inserted vehicle back: PB stops driving it and forgets it; nothing is removed.
function I.Release(u, why)
	if not (u and u.Inserted) then return end
	if u.Alive then u:Shutdown() end
	for _, e in ipairs(u.Ents or {}) do if IsValid(e) and e.PB_Unit == u then e.PB_Unit = nil end end
	u.Released = true
	if PB.Units.UnguardCrew then PB.Units.UnguardCrew(u.Ents or {}) end -- a player's crew feels G again
	if IsValid(u.Owner) and PB.NotifyPlayer then PB.NotifyPlayer(u.Owner, "Your vehicle is yours again (" .. tostring(why) .. ").", Color(130, 230, 140)) end
end

--- Recalls every vehicle Ply gave to the AI. Returns how many.
function I.Recall(ply)
	local n = 0
	for i2 = #PB.Units.List, 1, -1 do
		local u = PB.Units.List[i2]
		if u and u.Inserted and u.Owner == ply then I.Release(u, "recalled") n = n + 1 end
	end
	return n
end

if concommand then
	concommand.Add("pb_ai_insert", function(ply)
		local ok, r = I.Insert(ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(ply, ok and "The AI is driving your vehicle for your side. Get in, or pb_ai_recall, to take it back." or r,
				ok and Color(130, 230, 140) or Color(255, 110, 90))
		end
	end, nil, "Give the ACF vehicle you are aiming at to the PB AI of your side.")
	concommand.Add("pb_ai_recall", function(ply)
		local n = I.Recall(ply)
		if PB.NotifyPlayer and n == 0 then PB.NotifyPlayer(ply, "The AI is not driving any of your vehicles.") end
	end, nil, "Take back every vehicle you gave to the PB AI.")
	concommand.Add("pb_enlist", function(ply)
		local ok, r = I.Enlist(ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(ply, ok and "Your design is enlisted: bases now build copies of it for the war. Keep your original." or r,
				ok and Color(130, 230, 140) or Color(255, 110, 90))
		end
	end, nil, "Enlist the ACF vehicle you are aiming at: bases build copies of your design.")
end
if hook then
	hook.Add("PlayerDisconnected", "PB_InsertRelease", function(ply) I.Recall(ply) end)
end
