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
function I.Count(Ply)
	local N = 0
	for _, U in ipairs(PB.Units and PB.Units.List or {}) do if U.Inserted and U.Owner == Ply and U.Alive then N = N + 1 end end
	return N
end

local function Seated(Ent)
	if Ent.GetDriver and IsValid(Ent:GetDriver()) then return true end
	return IsValid(Ent.Driver) and Ent.Driver.IsPlayer and Ent.Driver:IsPlayer() or false
end

--- Can Ply give the vehicle Ent belongs to to the AI? Returns true, contraption, controller, parts; or false, reason.
function I.Check(Ply, Ent)
	if not IsValid(Ent) then return false, "Aim at your ACF vehicle." end
	local Con = Ent.CFW_GetContraption and Ent:CFW_GetContraption()
	if not (Con and istable(Con.ents)) then return false, "That is not part of a vehicle." end
	local Ctrl
	for E in pairs(istable(Con.entsbyclass) and Con.entsbyclass.acf_controller or {}) do
		if IsValid(E) and IsValid(PB.ACFLink(E:GetTable(), "Baseplate")) then Ctrl = E break end
	end
	if not Ctrl then return false, "It needs an ACF All-In-One controller linked to its baseplate." end
	local Ents = {}
	for E in pairs(Con.ents) do
		if IsValid(E) then
			if E.PB_Unit then return false, "PB is already driving that vehicle." end
			local Owner = E.CPPIGetOwner and E:CPPIGetOwner()
			if IsValid(Owner) and Owner ~= Ply then return false, "Only your own vehicle can be given to the AI." end
			if Seated(E) then return false, "Someone is sitting in it." end
			Ents[#Ents + 1] = E
		end
	end
	if I.Count(Ply) >= I.MaxCV:GetInt() then return false, "You already have " .. I.Count(Ply) .. " vehicles with the AI (pb_ai_insert_max)." end
	return true, Con, Ctrl, Ents
end

--- Gives the vehicle under Ply's crosshair to the AI of Ply's side (or Base). Returns true, unit; or false, reason.
function I.Insert(Ply, Base)
	if not (IsValid(Ply) and Ply:IsPlayer()) then return false, "Players only." end
	local Tr = Ply:GetEyeTrace()
	local Ok, Con, Ctrl, Ents = I.Check(Ply, Tr and Tr.Entity)
	if not Ok then return false, Con end
	Base = Base or PB.PlayerBase(Ply)
	if not IsValid(Base) then return false, "Join a side first (PB menu), then give it your vehicle." end
	local Entry = { ID = "insert:" .. tostring(Ply:SteamID64()) .. ":" .. Ctrl:EntIndex(), Name = Ply:Nick() .. "'s vehicle", Inserted = true }
	local U = PB.Units.Create(Base, Entry, Ents, { Ctrl })
	U.Inserted, U.Owner, U.ActivateAt, U.Price = true, Ply, CurTime(), 0
	return true, U
end

--- Hands an inserted vehicle back: PB stops driving it and forgets it; nothing is removed.
function I.Release(U, Why)
	if not (U and U.Inserted) then return end
	if U.Alive then U:Shutdown() end
	for _, E in ipairs(U.Ents or {}) do if IsValid(E) and E.PB_Unit == U then E.PB_Unit = nil end end
	U.Released = true
	if IsValid(U.Owner) and PB.NotifyPlayer then PB.NotifyPlayer(U.Owner, "Your vehicle is yours again (" .. tostring(Why) .. ").", Color(130, 230, 140)) end
end

--- Recalls every vehicle Ply gave to the AI. Returns how many.
function I.Recall(Ply)
	local N = 0
	for I2 = #PB.Units.List, 1, -1 do
		local U = PB.Units.List[I2]
		if U and U.Inserted and U.Owner == Ply then I.Release(U, "recalled") N = N + 1 end
	end
	return N
end

if concommand then
	concommand.Add("pb_ai_insert", function(Ply)
		local Ok, R = I.Insert(Ply)
		if PB.NotifyPlayer then
			PB.NotifyPlayer(Ply, Ok and "The AI is driving your vehicle for your side. Get in, or pb_ai_recall, to take it back." or R,
				Ok and Color(130, 230, 140) or Color(255, 110, 90))
		end
	end, nil, "Give the ACF vehicle you are aiming at to the PB AI of your side.")
	concommand.Add("pb_ai_recall", function(Ply)
		local N = I.Recall(Ply)
		if PB.NotifyPlayer and N == 0 then PB.NotifyPlayer(Ply, "The AI is not driving any of your vehicles.") end
	end, nil, "Take back every vehicle you gave to the PB AI.")
end
if hook then
	hook.Add("PlayerDisconnected", "PB_InsertRelease", function(Ply) I.Recall(Ply) end)
end
