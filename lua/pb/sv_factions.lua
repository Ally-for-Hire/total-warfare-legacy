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

-- Allied bases share one "side": provoking one provokes its allies.
function PB.SideKey(Base)
	local A = Base:GetAlliance()
	return A ~= 0 and ("a" .. A) or Base:GetPersistID()
end

function PB.PlayerHostileTo(Ply, Base)
	if not IsValid(Ply) or not Ply:Alive() then return false end
	local Mine = PB.PlayerBase(Ply)
	if Mine and PB.BasesHostile(Mine, Base) then return true end
	if not Mine and PB.CV.PlayersHostile:GetBool() then return true end
	-- Otherwise friendly, unless this player provoked Base's side recently (even its own members).
	local Aggro = Ply.PB_Aggro
	local A = Aggro and Aggro[PB.SideKey(Base)]
	return A ~= nil and CurTime() < A.Until
end

--- Seconds left on a player's hostility toward Base's side (0 = friendly).
function PB.AggroLeft(Ply, Base)
	local A = Ply.PB_Aggro and Ply.PB_Aggro[PB.SideKey(Base)]
	return A and math.max(0, A.Until - CurTime()) or 0
end

--- A player attacked (Killed = false) or killed (true) something belonging to Base.
--- Hostility lasts aggro_minutes_per_kill per kill (at least one step for any attack), capped. Repeat offenders: a
--- provocation within REPEAT_S of the last hostility ending starts one step higher than that one did (Repeat), so
--- waiting out the timer and attacking again escalates instead of resetting; REPEAT_S friendly forgets it.
local REPEAT_S = 600
function PB.Provoke(Ply, Base, Killed)
	if not (IsValid(Ply) and Ply:IsPlayer() and IsValid(Base)) then return end
	Ply.PB_Aggro = Ply.PB_Aggro or {}
	local Key, Now = PB.SideKey(Base), CurTime()
	local A = Ply.PB_Aggro[Key]
	if not A or Now >= A.Until then
		local Repeat = (A and Now - A.Until < REPEAT_S) and (A.Repeat or 0) + 1 or 0
		A = { Kills = 0, Until = Now, Repeat = Repeat }
		Ply.PB_Aggro[Key] = A
	end
	local Was = A.Until > Now
	if Killed then A.Kills = A.Kills + 1 end
	local Steps = math.max(A.Kills, 1) + A.Repeat
	local Len = math.min(Steps * PB.CV.AggroMinutes:GetFloat(), PB.CV.AggroMax:GetFloat()) * 60
	A.Until = math.max(A.Until, Now + Len)
	A.Base = Base
	PB.SendAggro(Ply)
	if PB.NotifyPlayer and (not Was or Killed) then
		PB.NotifyPlayer(Ply, string.format("%s now treats you as an enemy for %d:%02d", Base:GetFactionName(),
			math.floor((A.Until - Now) / 60), math.floor((A.Until - Now) % 60)), Color(255, 90, 70))
	end
end

--- Tells a player which factions are hostile to them and until when (HUD countdown, cl_hud.lua). Sent on change only.
function PB.SendAggro(Ply)
	if not (net and PB.Net and PB.Net.Aggro and IsValid(Ply)) then return end
	local Now, List = CurTime(), {}
	for _, A in pairs(Ply.PB_Aggro or {}) do
		if A.Until > Now and IsValid(A.Base) and #List < 7 then List[#List + 1] = A end
	end
	net.Start(PB.Net.Aggro)
	net.WriteUInt(#List, 3)
	for _, A in ipairs(List) do
		net.WriteUInt(A.Base:EntIndex(), MAX_EDICT_BITS)
		net.WriteFloat(A.Until)
	end
	net.Send(Ply)
end

-- Who owns a PB thing (vehicle part or soldier)?
local function PBOwner(Ent)
	if not IsValid(Ent) then return end
	if Ent.PB_Unit then return Ent.PB_Unit.Base end
	if Ent.PB_Squad then return Ent.PB_Squad.Base end
	if Ent.PB_IsBase then return Ent end
end
PB.PBOwner = PBOwner

local function PlayerFrom(Attacker)
	if not IsValid(Attacker) then return end
	if Attacker:IsPlayer() then return Attacker end
	if Attacker:IsVehicle() and IsValid(Attacker:GetDriver()) then return Attacker:GetDriver() end
	-- Player-owned guns/props (ACF shells report the gun or its owner).
	local Owner = Attacker.CPPIGetOwner and Attacker:CPPIGetOwner() or (Attacker.GetOwner and Attacker:GetOwner())
	if IsValid(Owner) and Owner:IsPlayer() and not Attacker.PB_Unit then return Owner end
end

hook.Add("EntityTakeDamage", "PB_Aggro", function(Target, Dmg)
	local Base = PBOwner(Target)
	if not Base then return end
	-- PB vehicles are owner-less (world-owned); fire from PB vehicles or soldiers never provokes a faction against a player.
	local Inflictor = Dmg:GetInflictor()
	if IsValid(Inflictor) and (Inflictor.PB_Unit or Inflictor.PB_Squad) then return end
	local Ply = PlayerFrom(Dmg:GetAttacker()) or PlayerFrom(Dmg:GetInflictor())
	if Ply and not (Target.PB_Unit and Target.PB_Unit.InSafe) then
		PB.Provoke(Ply, Base, false)
		if Target.PB_Unit then Target.PB_Unit.LastPlayerHit, Target.PB_Unit.LastPlayerHitT = Ply, CurTime() end
	end
end)

hook.Add("ACF_OnDamageEntity", "PB_Aggro", function(Ent, _, DmgInfo)
	local Unit = Ent.PB_Unit
	if not Unit or not DmgInfo or not DmgInfo.GetAttacker then return end
	local Inf = DmgInfo.GetInflictor and DmgInfo:GetInflictor()
	if IsValid(Inf) and Inf.PB_Unit then return end -- NPC vs NPC (attribution player is irrelevant)
	local Ply = PlayerFrom(DmgInfo:GetAttacker()) or PlayerFrom(Inf)
	if Ply then
		PB.Provoke(Ply, Unit.Base, false)
		Unit.LastPlayerHit, Unit.LastPlayerHitT = Ply, CurTime()
	end
end)

hook.Add("OnNPCKilled", "PB_Aggro", function(NPC, Attacker, Inflictor)
	local Base = PBOwner(NPC)
	local Ply = Base and (PlayerFrom(Attacker) or PlayerFrom(Inflictor))
	if Ply then PB.Provoke(Ply, Base, true) end
end)

hook.Add("PB_UnitDied", "PB_Aggro", function(U)
	if IsValid(U.LastPlayerHit) and CurTime() - (U.LastPlayerHitT or 0) < 15 and IsValid(U.Base) then
		PB.Provoke(U.LastPlayerHit, U.Base, true)
	end
end)
-- Aggro deliberately persists through the player's death.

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
	local Sq = Ent.PB_Squad
	if Sq and PB.CV.SafeZone:GetBool() and PB.InSafeZone(Sq.Base, Ent:GetPos()) then return false end
end)

-- Soldiers are as safe in their own base as its vehicles are (engine damage too: bullets, blasts).
hook.Add("EntityTakeDamage", "PB_SafeZoneSoldiers", function(Ent)
	local Sq = Ent.PB_Squad
	if Sq and PB.CV.SafeZone:GetBool() and PB.InSafeZone(Sq.Base, Ent:GetPos()) then return true end
end)

-- Players may not take the wheel of an NPC vehicle (it would hand the AIO controller to them).
hook.Add("CanPlayerEnterVehicle", "PB_LockSeats", function(Ply, Veh)
	local U = Veh.PB_Unit
	if not U then return end
	-- The owner of a vehicle given to the AI (sv_insert.lua) takes the wheel: the AI lets go at once.
	if U.Inserted and U.Owner == Ply and PB.Insert then PB.Insert.Release(U, "you took the wheel") return end
	return false
end)

-- Hammer/physgun protection for live NPC vehicles (admins can still remove via the menu).
hook.Add("PhysgunPickup", "PB_NoPickup", function(Ply, Ent)
	if Ent.PB_Unit and not Ply:IsAdmin() then return false end
end)

-- The rest of the sandbox's hands stay off PB's war for non-admins too: no toolgun (weld, rope, no-collide, remover,
-- colour, ...), no context-menu properties, no gravity gun, no physgun unfreeze (a dormant vehicle is frozen on purpose).
-- Covers vehicle parts (PB_Unit), soldiers (PB_Squad), bases and zones.
local PB_CLASSES = { pb_base = true, pb_zone = true, pb_soldier = true, pb_missile = true }
function PB.IsWarEntity(Ent)
	return IsValid(Ent) and (Ent.PB_Unit ~= nil or Ent.PB_Squad ~= nil or PB_CLASSES[Ent:GetClass()] == true) or false
end
local function Hands(Ply, Ent) if PB.IsWarEntity(Ent) and not (IsValid(Ply) and Ply:IsAdmin()) then return false end end
hook.Add("CanTool", "PB_NoTool", function(Ply, Tr) return Hands(Ply, Tr and Tr.Entity) end)
hook.Add("CanProperty", "PB_NoProperty", function(Ply, _, Ent) return Hands(Ply, Ent) end)
hook.Add("GravGunPickupAllowed", "PB_NoGravGun", Hands)
hook.Add("GravGunPunt", "PB_NoGravPunt", Hands)
hook.Add("CanPlayerUnfreeze", "PB_NoUnfreeze", Hands)
