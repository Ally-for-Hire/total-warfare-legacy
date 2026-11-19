-- Factions: base registry, hostility rules, player faction membership, and the ACF integration
-- hooks that let ownerless NPC vehicles work (fire without a seated player, safe zones, seat lock).

PB.Bases = PB.Bases or {}   -- [base entity] = true
local Bases = PB.Bases

function PB.RegisterBase(Base) Bases[Base] = true end
function PB.UnregisterBase(Base) Bases[Base] = nil end

function PB.ActiveBases()
	local Out = {}
	for Base in pairs(Bases) do
		if IsValid(Base) then Out[#Out + 1] = Base else Bases[Base] = nil end
	end
	return Out
end

function PB.FindBaseByID(ID)
	for Base in pairs(Bases) do
		if IsValid(Base) and Base:GetPersistID() == ID then return Base end
	end
end

--- Two bases are hostile unless they are the same base or share a nonzero alliance number.
function PB.BasesHostile(A, B)
	if A == B then return false end
	if not (IsValid(A) and IsValid(B)) then return false end
	local AA, BA = A:GetAlliance(), B:GetAlliance()
	return AA == 0 or AA ~= BA
end

--- The base a player fights for, if any (joined via the PB Menu).
function PB.PlayerBase(Ply)
	local ID = Ply.PB_FactionID
	if not ID or ID == "" then return end
	return PB.FindBaseByID(ID)
end

function PB.PlayerHostileTo(Ply, Base)
	if not IsValid(Ply) or not Ply:Alive() then return false end
	local Mine = PB.PlayerBase(Ply)
	if Mine then return PB.BasesHostile(Mine, Base) end
	return PB.CV.PlayersHostile:GetBool()
end

--- True when a position is inside a base's safe radius.
function PB.InSafeZone(Base, Pos)
	if not IsValid(Base) then return false end
	local R = Base:GetExclusion()
	return Base:GetPos():DistToSqr(Pos) < R * R
end

function PB.InAnySafeZone(Pos)
	for Base in pairs(Bases) do
		if IsValid(Base) and PB.InSafeZone(Base, Pos) then return Base end
	end
end

-- ACF integration --------------------------------------------------------------------------------

-- ACF's "a player must be seated in the contraption" lethal check would stop every NPC vehicle from
-- firing. We wrap ONLY that hook, ONLY for entities PB pasted. Crew rules (all-crew-killed, crewless
-- lethals, parent-chain checks) are left fully intact so NPC vehicles obey the same legality as players.
local LETHAL_HOOK = "ACF_CheckPlayerContraptionLethals"

local function WrapLethalCheck()
	local Tbl = hook.GetTable().ACF_PreFireWeapon
	local Orig = Tbl and Tbl[LETHAL_HOOK]
	if not Orig or Orig == PB.LethalWrapper then return end

	PB.LethalOriginal = Orig
	PB.LethalWrapper = function(Ent, ...)
		if Ent.PB_Unit and PB.CV.BypassPlayer:GetBool() then
			local Con = Ent.CFW_GetContraption and Ent:CFW_GetContraption()
			if not Con then return false end
			if Con.ACF_AllCrewKilled then return false end
			return -- fall through to the remaining ACF hooks / gamemode default
		end
		return PB.LethalOriginal(Ent, ...)
	end

	hook.Add("ACF_PreFireWeapon", LETHAL_HOOK, PB.LethalWrapper)
end

hook.Add("InitPostEntity", "PB_WrapLethal", WrapLethalCheck)
timer.Create("PB_WrapLethalWatch", 15, 0, WrapLethalCheck) -- survives ACF Lua refreshes
WrapLethalCheck()

-- Safe zones: PB vehicles inside their own base radius take no ACF damage. Bases themselves are
-- always immune.
hook.Add("ACF_PreDamageEntity", "PB_SafeZones", function(Ent)
	if Ent.PB_Indestructible then return false end

	local Unit = Ent.PB_Unit
	if Unit and PB.CV.SafeZone:GetBool() and Unit.InSafe then return false end
end)

-- Players may not take the wheel of an NPC vehicle (it would hand the AIO controller to them).
hook.Add("CanPlayerEnterVehicle", "PB_LockSeats", function(_, Veh)
	if Veh.PB_Unit then return false end
end)

-- Hammer/physgun protection for live NPC vehicles (admins can still remove via the menu).
hook.Add("PhysgunPickup", "PB_NoPickup", function(Ply, Ent)
	if Ent.PB_Unit and not Ply:IsAdmin() then return false end
end)
