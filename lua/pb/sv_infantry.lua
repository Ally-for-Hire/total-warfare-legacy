-- Infantry squads: HL2 engine NPCs (pb_infantry_engine 0) or PB soldiers (1, entities/pb_soldier.lua), grouped into
-- squads that fight alongside the armor.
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

--- True when infantry use PB's NextBot soldiers (lua/entities/pb_soldier.lua) instead of HL2 engine NPCs.
function Inf.UseBots() return PB.CV.InfantryEngine and PB.CV.InfantryEngine:GetInt() == 1 and scripted_ents.Get("pb_soldier") ~= nil end
local BOT_MODELS = {
	combine = function() return "models/combine_soldier.mdl" end,
	rebels = function() return string.format("models/humans/group03/male_0%d.mdl", math.random(1, 9)) end,
	police = function() return "models/police.mdl" end,
}
Inf.BotModels = BOT_MODELS -- the warm-up builds PB soldiers the same way (sv_infantry_warmup.lua)

local AT_SLOT, AT_SLOT2 = 2, 4 -- one anti-armour soldier in every four; a second one when the squad composes "2at"
--- Every launcher an AT soldier carries: the pack's installed launchers (fastest first), else the HL2 RPG prop (PB fires
--- the guided missile). Warm-up spawns each once.
function Inf.ATWeapons()
	if Inf.UseBots() then return { "weapon_rpg" } end -- a NextBot cannot hold a SWEP: PB fires the guided missile
	local L = Inf.HasSweps() and Inf.Launchers and Inf.Launchers()
	return L and #L > 0 and L or { "weapon_rpg" }
end
function Inf.ATWeapon() return Inf.ATWeapons()[1] end

--- Makes a soldier anti-armour: gives him the AT launchers from index From on (the first one may already be his spawn
--- weapon) and holds the first.
function Inf.ArmAT(NPC, From)
	NPC.PB_AT = true
	local L = Inf.ATWeapons()
	for I = From or 1, #L do pcall(NPC.Give, NPC, L[I]) end
	pcall(NPC.SelectWeapon, NPC, L[1])
end

-- Squad composition (PB.Adapt context "comp:<light|armor>"): one or two AT soldiers in four. The general's intel says
-- which vehicles the enemy fields; a squad spawned before anything is known composes on its first vehicle contact (a
-- rifleman takes the spare launchers). Scored when the squad is gone, by the vehicle damage and kills it made.
Inf.CompSelect = Inf.CompSelect or PB.Adapt.New({ Decay = 0.95, Floor = 0.15 })
local COMP = { light = { { Key = "2at", Prior = 0.6 }, { Key = "1at", Prior = 0.45 } },
	armor = { { Key = "1at", Prior = 0.55 }, { Key = "2at", Prior = 0.45 } } }
function Inf.ComposeAT(Squad, Mix)
	if Squad.Comp or not COMP[Mix] then return end
	Squad.Comp, Squad.CompCtx, Squad.ATDmg, Squad.ATKills = Inf.CompSelect:Choose("comp:" .. Mix, COMP[Mix]) or "1at", Mix, 0, 0
	if Squad.Comp ~= "2at" then return end
	for I, N in ipairs(Squad.Members) do
		if IsValid(N) and not N.PB_AT and (I == AT_SLOT2 or I == #Squad.Members) then Inf.ArmAT(N, 1) return end
	end
end
hook.Add("PB_SquadWiped", "PB_InfantryComp", function(Squad)
	if not Squad.Comp then return end
	local Outcome = math.min(1, (Squad.ATKills or 0) * 0.5 + (Squad.ATDmg or 0) / 2000)
	Inf.CompSelect:Report("comp:" .. Squad.CompCtx, Squad.Comp, Outcome, "sq:" .. Squad.Id)
	hook.Run("PB_SquadComp", Squad, Outcome)
end)

local function SpawnSoldier(Squad, Kind, Pos, Slot)
	local Def = Inf.Kinds[Kind]
	local Done = PB.Sched.Span("inf.create")
	local Bot = Inf.UseBots()
	local NPC = ents.Create(Bot and "pb_soldier" or Def.Class)
	Done()
	if not IsValid(NPC) then return end
	NPC:SetPos(Pos)
	NPC:SetAngles(Angle(0, math.Rand(0, 360), 0))
	NPC:SetKeyValue("squadname", Squad.Name)
	NPC:SetKeyValue("spawnflags", tostring(bit.bor(256, 512, 8192))) -- long visibility, fade corpse, no weapon drop
	for K, Val in pairs(Def.KeyValues or {}) do NPC:SetKeyValue(K, Val) end
	local Weapon = Def.Weapons[(Slot - 1) % #Def.Weapons + 1]
	local AT = Slot % 4 == AT_SLOT % 4 or Squad.Comp == "2at" and Slot % 4 == AT_SLOT2 % 4
	-- With the ACF SWEP pack the soldier carries the real launchers; without it the HL2 RPG is only the prop and PB
	-- fires the guided missile (sv_infantry_at.lua).
	if AT then Weapon = Inf.ATWeapon() end
	NPC:SetKeyValue("additionalequipment", Weapon)
	if Bot then NPC.PBModel, NPC.PBHealth, NPC.PBWeapon = (BOT_MODELS[Kind] or BOT_MODELS.combine)(), Def.Health, Weapon end
	Inf.ShimOwner(NPC)
	Done = PB.Sched.Span("inf.spawn")
	NPC:Spawn()
	NPC:Activate()
	Done()
	if AT then Inf.ArmAT(NPC, 2) end
	NPC:SetHealth(Def.Health)
	NPC:SetMaxHealth(Def.Health)
	NPC:SetCurrentWeaponProficiency(PROFICIENCY[math.Clamp(Squad.Base:GetDifficulty(), 1, 4)] or WEAPON_PROFICIENCY_GOOD)
	NPC:SetColor(Squad.Base:GetColorObj())
	NPC.PB_Squad = Squad
	NPC.PB_Base = Squad.Base
	NPC:SetNWBool("PB_Inf", true) -- clients cap this soldier's client-side corpse (cl_hud.lua)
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
	if Inf.NPCCount() + Size > (PB.Gov and PB.Gov.MaxNPCs() or PB.CV.MaxNPCs:GetInt()) then return end -- governor-scaled cap

	Inf.NextId = Inf.NextId + 1
	local Squad = { Id = Inf.NextId, Base = Base, Members = {}, Name = "pb_squad_" .. Inf.NextId, Kind = Inf.KindFor(Base),
		Order = nil, Escort = nil, NextThink = 0, Spawned = CurTime() }
	local Intel = PB.Intel and PB.Intel.For and PB.Intel.For(Base)
	Inf.ComposeAT(Squad, Intel and PB.ATAim.ThreatMix(Intel:Threats(CurTime()))) -- nil mix: compose on first contact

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
		if S.EscortPly then -- escorting a player (sv_escort.lua): no other job until that ends
		elseif Inf.Hunt(S, CurTime(), 3000) then -- a lone hostile vehicle nearby beats escort duty: little units kill big ones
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

-- Corpses -------------------------------------------------------------------------------------
-- A server-side ragdoll per dead soldier is a full multi-bone physics object that keeps colliding with everything until
-- it fades; dozens of them were steady lag on every map. A PB soldier's corpse becomes debris at once (no collisions
-- with vehicles, props or players), lasts CORPSE_TIME s, and at most MAX_CORPSES exist (oldest go first).
local CORPSE_TIME, MAX_CORPSES = 8, 6
Inf.Corpses = Inf.Corpses or {}
hook.Add("CreateEntityRagdoll", "PB_Corpses", function(Owner, Rag)
	if not (IsValid(Owner) and Owner.PB_Squad and IsValid(Rag)) then return end
	Rag:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local List = Inf.Corpses
	for I = #List, 1, -1 do if not IsValid(List[I]) then table.remove(List, I) end end
	List[#List + 1] = Rag
	while #List > MAX_CORPSES do
		local Old = table.remove(List, 1)
		if IsValid(Old) then Old:Remove() end
	end
	SafeRemoveEntityDelayed(Rag, CORPSE_TIME)
end)
