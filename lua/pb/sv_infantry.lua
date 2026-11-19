-- Infantry squads: real HL2 NPCs grouped into engine squads that fight alongside the armor.
--
-- Tactics: a squad escorting a vehicle keeps to slots on the vehicle's far side from the
-- threat (using the hull as cover) and moves when it moves; once engaged, the engine's own squad
-- AI (cover, flanking, grenades, suppression) takes over until the fight is over. Squads with no
-- vehicle take and hold zones on their own. Relationships between factions and toward players are
-- set explicitly, so two Combine factions fight each other and players are friendly until they
-- provoke a faction (see sv_factions.lua).
--
-- Cost: squad brains tick at 1 Hz inside the scheduler budget; NPC count is capped globally.

local CurTime, IsValid, Vector = CurTime, IsValid, Vector

PB.Infantry = PB.Infantry or {}
local Inf = PB.Infantry
Inf.Squads = Inf.Squads or {}
Inf.NextId = Inf.NextId or 0

-- Faction looks. Weapons per slot cycle through the list.
Inf.Kinds = {
	combine = { Class = "npc_combine_s", Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun" }, Health = 60 },
	rebels  = { Class = "npc_citizen", KeyValues = { citizentype = "3" }, Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg" }, Health = 50 },
	police  = { Class = "npc_metropolice", KeyValues = { manhacks = "0" }, Weapons = { "weapon_smg1", "weapon_pistol", "weapon_smg1", "weapon_pistol" }, Health = 45 },
}
Inf.KindOrder = { "combine", "rebels", "police" }

-- The ACF SWEP pack (ACF-Team/ACF-3-SWEPs) is a required component: infantry anti-armour weapons come from it.
-- Without it PB still runs on plain HL2 weapons (a safe fallback), but infantry cannot hurt armour and PB says so.
function Inf.HasSweps()
	return weapons.Get("weapon_acf_bazooka") ~= nil
end

hook.Add("InitPostEntity", "PB_InfantrySwepCheck", function()
	if not Inf.HasSweps() then
		MsgN("[PB] REQUIRED component missing: ACF SWEPs (github.com/ACF-Team/ACF-3-SWEPs). Infantry will use HL2 weapons and cannot hurt armour.")
	end
end)

local PROFICIENCY = { WEAPON_PROFICIENCY_POOR, WEAPON_PROFICIENCY_AVERAGE, WEAPON_PROFICIENCY_GOOD, WEAPON_PROFICIENCY_VERY_GOOD }
local SQUAD_PRICE = 45
Inf.SlotSpacing = 140

function Inf.All() return Inf.Squads end

function Inf.ForBase(Base)
	local Out = {}
	for _, S in ipairs(Inf.Squads) do if S.Base == Base then Out[#Out + 1] = S end end
	return Out
end

function Inf.NPCCount()
	local N = 0
	for _, S in ipairs(Inf.Squads) do N = N + #S.Members end
	return N
end

--- Every live PB soldier, for targeting/capture: calls Fn(npc, squad).
function Inf.EachMember(Fn)
	for _, S in ipairs(Inf.Squads) do
		for _, N in ipairs(S.Members) do Fn(N, S) end
	end
end

-- Relationships --------------------------------------------------------------------------------

local function Relate(A, B, Hostile)
	if not (IsValid(A) and IsValid(B)) then return end
	local Want = Hostile and D_HT or D_LI
	A.PB_Rel = A.PB_Rel or {}
	if A.PB_Rel[B] == Want then return end
	A.PB_Rel[B] = Want
	A:AddEntityRelationship(B, Want, 99)
end

-- Sets one soldier's disposition toward every other PB soldier and every player.
local function RelateAll(NPC, Base)
	Inf.EachMember(function(Other, OS)
		if Other ~= NPC then
			local H = PB.BasesHostile(Base, OS.Base)
			Relate(NPC, Other, H)
			Relate(Other, NPC, H)
		end
	end)
	for _, P in ipairs(player.GetAll()) do Relate(NPC, P, PB.PlayerHostileTo(P, Base)) end
end

-- Player dispositions change over time (aggro timers, faction joins): refresh cheaply.
PB.Sched.Every("infantry_relations", 1, function()
	local Players = player.GetAll()
	if #Players == 0 then return end
	for _, S in ipairs(Inf.Squads) do
		for _, P in ipairs(Players) do
			local H = PB.PlayerHostileTo(P, S.Base)
			for _, N in ipairs(S.Members) do Relate(N, P, H) end
		end
	end
end)

-- Spawning -------------------------------------------------------------------------------------

function Inf.KindFor(Base)
	local K = Base.GetInfantryKind and Base:GetInfantryKind() or ""
	if Inf.Kinds[K] then return K end
	local Idx = 0
	for I, B in ipairs(PB.ActiveBases()) do if B == Base then Idx = I end end
	return Inf.KindOrder[(Idx - 1) % #Inf.KindOrder + 1]
end

--- ACF projectiles and the pack's base entity read the owner's player identity; NPCs have none (docs/SWEPS.md).
function Inf.ShimOwner(NPC)
	NPC.Nick = function() return "PB Infantry" end
	NPC.SteamID = function() return "NPC" end
	NPC.SteamID64 = function() return "0" end
	NPC.UniqueID = function() return "0" end
end

local AT_SLOT, AT_WEAPON = 2, "weapon_acf_bazooka" -- one anti-armour soldier in every four
function Inf.ATWeapon() return Inf.HasSweps() and AT_WEAPON or "weapon_rpg" end -- warm-up spawns it too

local function SpawnSoldier(Squad, Kind, Pos, Slot)
	local Def = Inf.Kinds[Kind]
	local Done = PB.Sched.Span("inf.create")
	local NPC = ents.Create(Def.Class)
	Done()
	if not IsValid(NPC) then return end
	NPC:SetPos(Pos)
	NPC:SetAngles(Angle(0, math.Rand(0, 360), 0))
	NPC:SetKeyValue("squadname", Squad.Name)
	NPC:SetKeyValue("spawnflags", tostring(bit.bor(256, 512, 8192))) -- long visibility, fade corpse, no weapon drop
	for K, Val in pairs(Def.KeyValues or {}) do NPC:SetKeyValue(K, Val) end
	local Weapon = Def.Weapons[(Slot - 1) % #Def.Weapons + 1]
	if Slot % 4 == AT_SLOT % 4 then
		NPC.PB_AT = true
		-- With the ACF SWEP pack the soldier carries the real launcher; without it the HL2 RPG is only the prop and PB
		-- fires the guided missile (sv_infantry_at.lua).
		Weapon = Inf.HasSweps() and AT_WEAPON or "weapon_rpg"
	end
	NPC:SetKeyValue("additionalequipment", Weapon)
	Inf.ShimOwner(NPC)
	Done = PB.Sched.Span("inf.spawn")
	NPC:Spawn()
	NPC:Activate()
	Done()
	NPC:SetHealth(Def.Health)
	NPC:SetMaxHealth(Def.Health)
	NPC:SetCurrentWeaponProficiency(PROFICIENCY[math.Clamp(Squad.Base:GetDifficulty(), 1, 4)] or WEAPON_PROFICIENCY_GOOD)
	NPC:SetColor(Squad.Base:GetColorObj())
	NPC.PB_Squad = Squad
	NPC.PB_Base = Squad.Base
	NPC:CallOnRemove("PB_Squad", function(E) Inf.OnMemberGone(E) end)
	return NPC
end

-- Warm-up ---------------------------------------------------------------------------------------------
-- The engine loads models, weapons and AI data the first time an NPC of a kind spawns: 0.4-1.8 s per kind, and
-- rebels pick a random model each time (task 1.8, run n18). Pay that once at map start, before anyone plays.


--- Spawns a squad next to a base (or at At). Returns the squad or nil.
function Inf.SpawnSquad(Base, At)
	if PB.Sched.JobRunning("inf_warmup") then return end -- finishes or fails on its own; never blocks forever
	local Size = PB.CV.SquadSize:GetInt()
	if Inf.NPCCount() + Size > PB.CV.MaxNPCs:GetInt() then return end

	Inf.NextId = Inf.NextId + 1
	local Squad = { Id = Inf.NextId, Base = Base, Members = {}, Name = "pb_squad_" .. Inf.NextId, Kind = Inf.KindFor(Base),
		Order = nil, Escort = nil, NextThink = 0, Spawned = CurTime() }

	local Center = At or Base:GetPos() + Base:GetForward() * 220
	for I = 1, Size do
		local Off = Angle(0, I * (360 / Size), 0):Forward() * 90
		local Tr = util.TraceHull({ start = Center + Off + Vector(0, 0, 40), endpos = Center + Off - Vector(0, 0, 200),
			mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), mask = MASK_NPCSOLID })
		if Tr.Hit and not Tr.StartSolid then
			local NPC = SpawnSoldier(Squad, Squad.Kind, Tr.HitPos + Vector(0, 0, 2), I)
			if NPC then Squad.Members[#Squad.Members + 1] = NPC end
		end
	end
	if #Squad.Members == 0 then return end

	Inf.Squads[#Inf.Squads + 1] = Squad
	local Done = PB.Sched.Span("inf.relate")
	for _, N in ipairs(Squad.Members) do RelateAll(N, Base) end
	Done()
	hook.Run("PB_SquadSpawned", Squad)
	return Squad
end

function Inf.OnMemberGone(NPC)
	local Squad = NPC.PB_Squad
	if not Squad then return end
	for I = #Squad.Members, 1, -1 do
		if Squad.Members[I] == NPC or not IsValid(Squad.Members[I]) then table.remove(Squad.Members, I) end
	end
	if #Squad.Members == 0 then
		for I = #Inf.Squads, 1, -1 do if Inf.Squads[I] == Squad then table.remove(Inf.Squads, I) end end
		if Squad.Escort then Squad.Escort.Squad = nil end
		hook.Run("PB_SquadWiped", Squad)
	end
end

function Inf.RemoveSquad(Squad)
	for I = #Squad.Members, 1, -1 do
		local N = Squad.Members[I]
		if IsValid(N) then N:Remove() end
	end
end

-- Orders & movement ----------------------------------------------------------------------------

function Inf.SetOrder(Squad, Order)
	Squad.Order = Order
	Squad.Arrived = false
end

function Inf.Attach(Squad, Unit)
	if Squad.Escort == Unit then return end
	if Squad.Escort then Squad.Escort.Squad = nil end
	Squad.Escort = Unit
	if Unit then Unit.Squad = Squad end
end

-- Commander integration: production and assignment -------------------------------------------

function Inf.Price() return SQUAD_PRICE end

--- Called by the commander each plan: keeps squads attached to vehicles that need escorts, and
--- sends spare squads to the zone orders the base's vehicles are working.
function Inf.Plan(Base, Units, Infos)
	if not PB.CV.Infantry:GetBool() then return end
	local Squads = Inf.ForBase(Base)

	-- Production: one squad at a time, up to the per-base cap.
	if #Squads < PB.CV.SquadsPerBase:GetInt() and Base:GetPoints() >= SQUAD_PRICE * 2 and CurTime() >= (Base.PBState.NextSquad or 0) then
		local S = Inf.SpawnSquad(Base)
		Base.PBState.NextSquad = CurTime() + 8
		if S then
			Base:SetPoints(Base:GetPoints() - SQUAD_PRICE)
			Squads[#Squads + 1] = S
		end
	end

	-- Escort priority: MBTs first, then anything going toward contact.
	local Needy = {}
	for _, U in ipairs(Units) do
		if U.Activated and U.Alive and not U.Squad and not (U.Order and U.Order.Type == "retreat") then Needy[#Needy + 1] = U end
	end
	table.sort(Needy, function(A, B)
		local AM, BM = A.Role == "MBT" and 1 or 0, B.Role == "MBT" and 1 or 0
		if AM ~= BM then return AM > BM end
		return (A.Power or 1) > (B.Power or 1)
	end)

	for _, S in ipairs(Squads) do
		if S.Escort and (not S.Escort.Alive or (S.Escort.Order and S.Escort.Order.Type == "retreat")) then Inf.Attach(S, nil) end
		if Inf.Hunt(S, CurTime(), 3000) then -- a lone hostile vehicle nearby beats escort duty: little units kill big ones
			Inf.Attach(S, nil)
		elseif not S.Escort then
			local Pos = S.Pos or Base:GetPos()
			local Best, BestI, BestD = nil, nil, math.huge
			for I, U in ipairs(Needy) do
				local D = U.Pos:DistToSqr(Pos)
				if D < BestD then Best, BestI, BestD = U, I, D end
			end
			if Best and BestD < 6000 * 6000 then
				table.remove(Needy, BestI)
				Inf.Attach(S, Best)
			elseif Infos[1] then
				local Z = Infos[1].Zone
				if not (S.Order and S.Order.Zone == Z) then Inf.SetOrder(S, { Type = "capture", Zone = Z, Pos = Z:GetPos() }) end
			end
		end
	end
end

function Inf.OnBaseRemoved(Base)
	for _, S in ipairs(Inf.ForBase(Base)) do Inf.RemoveSquad(S) end
end
