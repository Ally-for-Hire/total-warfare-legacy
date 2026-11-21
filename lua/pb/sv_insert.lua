-- Insert AI (PLAN Phase 5): a player hands their own ACF vehicle to PB's AI, which drives and fights it for the player's
-- side through the same unit brain as every PB vehicle, and hands it back on recall or when the player takes the wheel.
--   pb_ai_insert   aim at your vehicle: it must be yours (every owned part), have an ACF All-In-One controller linked to
--                  its baseplate, be empty, not already driven by PB; you must have joined a side; at most
--                  pb_ai_insert_max at once.
--   pb_ai_recall   every vehicle you gave to the AI is yours again, as it is.
-- PB never removes an inserted vehicle: recycling, despawning or its death only release it (no supply refund). Its parts
-- stay owned by the player; ACF legality and crew rules apply as to every vehicle.

PB = PB or {}
PB.Insert = PB.Insert or {}
local I = PB.Insert

I.MaxCV = CreateConVar("pb_ai_insert_max", "2", FCVAR_ARCHIVE, "How many of their own vehicles each player may give to the PB AI at once.", 0, 8)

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
function I.Check(ply, ent)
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
	if I.Count(ply) >= I.MaxCV:GetInt() then return false, "You already have " .. I.Count(ply) .. " vehicles with the AI (pb_ai_insert_max)." end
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
end
if hook then
	hook.Add("PlayerDisconnected", "PB_InsertRelease", function(ply) I.Recall(ply) end)
end
