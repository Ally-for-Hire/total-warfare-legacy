-- Infantry squads: HL2 engine NPCs (tw_infantry_engine 0) or TW soldiers (1, entities/tw_soldier.lua), grouped into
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

TW.Infantry = TW.Infantry or {}
local Inf = TW.Infantry
Inf.Squads = Inf.Squads or {}
Inf.NextId = Inf.NextId or 0

-- Faction looks. Weapons per slot cycle through the list.
Inf.Kinds = {
	combine = { Class = "npc_combine_s", Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun" }, Health = 60 },
	rebels  = { Class = "npc_citizen", KeyValues = { citizentype = "3" }, Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg" }, Health = 50 },
	police  = { Class = "npc_metropolice", KeyValues = { manhacks = "0" }, Weapons = { "weapon_smg1", "weapon_pistol", "weapon_smg1", "weapon_pistol" }, Health = 45 },
}
-- Specialists by squad slot (a key past #Weapons is that slot only; otherwise slots past #Weapons wrap, like weapons): Model (a path, or a function returning one) and Health
-- (a multiple of the kind's) for our soldier body; Medic heals squadmates (sv_medic.lua); Arch makes the slot a creature body
-- (sh_arch.lua) fighting beside the men. Combine squads lead with an
-- Elite, keep a prison-guard shotgunner and, at full strength, a hunter; rebel squads carry a vortigaunt and a medic.
-- Cover each kind's engineers build (sv_fort.lua), in turn along a wall; a kind without Cover builds the plain barrier.
Inf.Kinds.combine.Cover = { "models/props_combine/combine_barricade_med01a.mdl", "models/props_combine/combine_barricade_med02a.mdl", "models/props_combine/combine_barricade_med03a.mdl" }
Inf.Kinds.rebels.Cover = { "models/props_wasteland/barricade001a.mdl", "models/props_c17/concrete_barrier001a.mdl", "models/props_wasteland/barricade002a.mdl" }
Inf.Kinds.combine.Special = { [1] = { Name = "elite", Model = "models/combine_super_soldier.mdl", Health = 1.6 },
	[4] = { Name = "shotgunner", Model = "models/combine_soldier_prisonguard.mdl", Health = 1.2 }, [6] = { Name = "hunter", Arch = "hunter" } }
Inf.Kinds.rebels.Special = { [2] = { Name = "vortigaunt", Arch = "vortigaunt" }, [3] = { Name = "medic", Model = function() return string.format("models/humans/group03m/male_0%d.mdl", math.random(1, 9)) end, Medic = true } }
-- Creatures (sh_arch.lua) on the same soldier body: Weapons names the archetype of each squad slot in turn, so a squad is a
-- mix. SquadMult: a creature squad is that many times a squad's size for the same price (they win by numbers). Creature kinds are Swarm: no cover, grenades or officer, and no anti-tank team (nothing they carry hurts armour).
Inf.Kinds.zombies = { Class = "npc_zombie", Swarm = true, Weapons = { "zombie", "zombie", "fastzombie", "zombie", "zombine", "poisonzombie" }, Health = 90, SquadMult = 1.5 }
Inf.Kinds.antlions = { Class = "npc_antlion", Swarm = true, Weapons = { "antlion", "antlion", "antlionworker", "antlion", "antlionguard" }, Health = 60, SquadMult = 2 }
Inf.KindOrder = {}
for _, kind in ipairs(TW.InfantryKinds) do
	if not Inf.Kinds[kind.Id].Swarm then Inf.KindOrder[#Inf.KindOrder + 1] = kind.Id end -- bases take the three human looks in turn
end

-- The ACF SWEP pack (ACF-Team/ACF-3-SWEPs) is optional: with it, anti-armour soldiers of the HL2 NPC engine carry its
-- launchers. Without it infantry carry plain HL2 weapons and AT soldiers fire TW's own guided missile from the HL2 RPG;
-- TW says so once at start. NextBot soldiers (tw_infantry_engine 1) never use it: they cannot hold a SWEP.
function Inf.HasSweps()
	return weapons.Get("weapon_acf_bazooka") ~= nil
end

hook.Add("InitPostEntity", "TW_InfantrySwepCheck", function()
	if not Inf.HasSweps() and not Inf.UseBots() then
		MsgN("[TW] Optional: ACF SWEPs (github.com/ACF-Team/ACF-3-SWEPs) are not installed. Infantry use HL2 weapons; anti-armour soldiers fire TW's guided missile instead of ACF launchers.")
	end
end)

local SQUAD_PRICE = 45
Inf.SlotSpacing = 140

function Inf.All() return Inf.Squads end

function Inf.ForBase(base)
	local out = {}
	for _, squad in ipairs(Inf.Squads) do if squad.Base == base then out[#out + 1] = squad end end
	return out
end

function Inf.NPCCount()
	local count = 0
	for _, squad in ipairs(Inf.Squads) do count = count + #squad.Members end
	return count
end

--- Every live TW soldier, for targeting/capture: calls Fn(npc, squad).
function Inf.EachMember(fn)
	for _, squad in ipairs(Inf.Squads) do
		for _, member in ipairs(squad.Members) do fn(member, squad) end
	end
end

-- Relationships --------------------------------------------------------------------------------

local function Relate(from, to, hostile)
	if not (IsValid(from) and IsValid(to)) then return end
	local want = hostile and D_HT or D_LI
	from.TW_Rel = from.TW_Rel or {}
	if from.TW_Rel[to] == want then return end
	from.TW_Rel[to] = want
	from:AddEntityRelationship(to, want, 99)
end

-- Sets one soldier's disposition toward every other TW soldier and every player.
local function RelateAll(npc, base)
	Inf.EachMember(function(other, otherSquad)
		if other ~= npc then
			local hostile = TW.BasesHostile(base, otherSquad.Base)
			Relate(npc, other, hostile)
			Relate(other, npc, hostile)
		end
	end)
	for _, ply in ipairs(player.GetAll()) do Relate(npc, ply, TW.PlayerHostileTo(ply, base)) end
	if TW.Foreign then TW.Foreign.RelateSoldier(npc) end -- hostile NPCs that are not TW's (sv_foreign.lua)
end
Inf.RelateAll = RelateAll -- prisoners change sides (sv_infantry_ride.lua Inf.Surrender)

-- Player dispositions change over time (aggro timers, faction joins): refresh cheaply.
timer.Create("TW_InfantryRelations", 1, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	local players = player.GetAll()
	if #players == 0 then return end
	for _, squad in ipairs(Inf.Squads) do
		for _, ply in ipairs(players) do
			local hostile = TW.PlayerHostileTo(ply, squad.Base)
			for _, member in ipairs(squad.Members) do Relate(member, ply, hostile) end
		end
	end
end)

-- Spawning -------------------------------------------------------------------------------------

-- A faction's own troops (its file's Troops block): a base kind (Base, default the faction's Look) with any of these
-- replaced. Files are untrusted: lists are capped, numbers clamped, strings only; an archetype name in Weapons or a
-- Special's Arch makes that slot a creature body (sh_arch.lua), so a faction can mix men and creatures.
local TROOP_MAX = 16
local function Strings(list, suffix)
	if type(list) ~= "table" then return nil end
	local out = {}
	for _, value in ipairs(list) do
		if type(value) == "string" and #value <= 128 and (not suffix or value:sub(-#suffix) == suffix) then out[#out + 1] = value end
		if #out >= TROOP_MAX then break end
	end
	return #out > 0 and out or nil
end
local function Num(value, lo, hi) value = tonumber(value) return value and math.Clamp(value, lo, hi) or nil end

--- Registers infantry kind Id as kind Troops.Base (or Fallback) with Troops' fields replaced. Returns Id, or nil and why.
function Inf.DeriveKind(id, troops, fallback)
	local baseId = type(troops.Base) == "string" and troops.Base or fallback or "combine"
	local base = Inf.Kinds[baseId]
	if not base then return nil, "no infantry kind " .. baseId end
	local kind = {}
	for key, value in pairs(base) do kind[key] = value end
	kind.Base = base.Base or baseId
	kind.Weapons = Strings(troops.Weapons) or base.Weapons
	kind.Cover = Strings(troops.Cover, ".mdl") or base.Cover
	kind.Models = Strings(troops.Models, ".mdl") or base.Models
	kind.Health = Num(troops.Health, 1, 5000) or base.Health
	kind.SquadMult = Num(troops.SquadMult, 0.5, 3) or base.SquadMult
	if type(troops.Swarm) == "boolean" then kind.Swarm = troops.Swarm or nil end
	if type(troops.Special) == "table" then
		kind.Special = {}
		for slot, spec in pairs(troops.Special) do
			slot = math.floor(tonumber(slot) or 0)
			if slot >= 1 and slot <= TROOP_MAX and type(spec) == "table" then
				kind.Special[slot] = { Name = type(spec.Name) == "string" and spec.Name:sub(1, 32) or nil,
					Model = type(spec.Model) == "string" and spec.Model:sub(-4) == ".mdl" and spec.Model or nil,
					Arch = type(spec.Arch) == "string" and spec.Arch or nil, Medic = spec.Medic == true or nil, Health = Num(spec.Health, 0.1, 10) }
			end
		end
	end
	Inf.Kinds[id] = kind
	return id
end

--- The infantry kind of a faction with its own Troops, derived on first use and again when the faction is replaced.
function Inf.FactionKind(faction)
	local id = "faction_" .. faction.Id
	local kind = Inf.Kinds[id]
	if kind and kind.Source == faction.Troops then return id end
	if not Inf.DeriveKind(id, faction.Troops, Inf.Kinds[faction.Look] and faction.Look) then return nil end
	Inf.Kinds[id].Source = faction.Troops
	return id
end

function Inf.KindFor(base)
	local kind = base.GetInfantryKind and base:GetInfantryKind() or ""
	if Inf.Kinds[kind] then return kind end
	local faction = TW.FactionData and base.GetFactionName and TW.FactionData.ByName(base:GetFactionName())
	if faction and faction.Troops then
		local own = Inf.FactionKind(faction)
		if own then return own end
	end
	if faction and Inf.Kinds[faction.Look] then return faction.Look end -- a faction's own look (sh_factions.lua)
	local idx = 0
	for i, activeBase in ipairs(TW.ActiveBases()) do if activeBase == base then idx = i end end
	return Inf.KindOrder[(idx - 1) % #Inf.KindOrder + 1]
end

--- ACF projectiles and the pack's base entity read the owner's player identity; NPCs have none (dev/docs/SWEPS.md).
function Inf.ShimOwner(npc)
	npc.Nick = function() return "TW Infantry" end
	npc.SteamID = function() return "NPC" end
	npc.SteamID64 = function() return "0" end
	npc.UniqueID = function() return "0" end
end

--- True when infantry use TW's NextBot soldiers (lua/entities/tw_soldier.lua) instead of HL2 engine NPCs.
function Inf.UseBots() return TW.CV.InfantryEngine and TW.CV.InfantryEngine:GetInt() == 1 and scripted_ents.Get("tw_soldier") ~= nil end
local BOT_MODELS = {
	combine = function() return "models/combine_soldier.mdl" end,
	rebels = function() return string.format("models/humans/group03/male_0%d.mdl", math.random(1, 9)) end,
	police = function() return "models/police.mdl" end,
}

-- Sight range by weapon: shotguns close, pistols short, SMGs mid, rifles far. Anti-armour soldiers ("at") see far;
-- their missiles have no range limit but sight (sv_infantry_missile.lua).
Inf.WEAPON_RANGE = { weapon_shotgun = 900, weapon_pistol = 1600, weapon_357 = 2200, weapon_smg1 = 2600, weapon_ar2 = 4500,
	weapon_crossbow = 6000, weapon_rpg = 8000, at = 8000 }
local DEFAULT_RANGE = 3000
function Inf.WeaponRange(class) return Inf.WEAPON_RANGE[class] or DEFAULT_RANGE end

--- Every launcher an AT soldier carries: the pack's installed launchers (fastest first), else the HL2 RPG prop (TW fires
--- the guided missile). Warm-up spawns each once.
function Inf.ATWeapons()
	if Inf.UseBots() then return { "weapon_rpg" } end -- a NextBot cannot hold a SWEP: TW fires the guided missile
	local launchers = Inf.HasSweps() and Inf.Launchers and Inf.Launchers()
	return launchers and #launchers > 0 and launchers or { "weapon_rpg" }
end
function Inf.ATWeapon() return Inf.ATWeapons()[1] end

--- Makes a soldier anti-armour: gives him the AT launchers from index From on (the first one may already be his spawn
--- weapon) and holds the first.
function Inf.ArmAT(npc, from)
	local ammo = TW.CV.ATAmmo:GetInt()
	npc.TW_AT, npc.TW_ATAmmo = true, ammo > 0 and ammo or nil
	local launchers = Inf.ATWeapons()
	for i = from or 1, #launchers do pcall(npc.Give, npc, launchers[i]) end
	pcall(npc.SelectWeapon, npc, launchers[1])
	npc.TW_Range = Inf.WeaponRange("at")
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.TW_Range) end
end

--- An anti-armour soldier out of missiles takes up his squad's first weapon and fights as a rifleman.
function Inf.DisarmAT(npc)
	npc.TW_AT, npc.TW_ATAmmo, npc.TW_WasAT = nil, nil, true -- re-armed at a depot (sv_resupply.lua R.Squad)
	local squad = npc.TW_Squad
	local kindDef = squad and Inf.Kinds[squad.Kind]
	local weapon = kindDef and kindDef.Weapons[1] or "weapon_smg1"
	pcall(npc.Give, npc, weapon)
	pcall(npc.SelectWeapon, npc, weapon)
	npc.TW_Range = Inf.WeaponRange(weapon)
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.TW_Range) end
end

-- Squad roles: rifle squads, and anti-tank teams (squad.Role "at": tw_at_squad_size soldiers), each bought and capped
-- separately (Inf.Plan). How many carry launchers is Inf.ATCount; spawn arms the first that many.
-- Mixed composition (tw_squad_mixed_at 1; TW.Adapt context "comp:<light|armor>"): one or two AT soldiers in a rifle
-- squad. The general's intel says which vehicles the enemy fields; a squad spawned before anything is known has one and
-- composes once on its first vehicle contact (riflemen take the spare launchers). Scored when the squad is gone, by the
-- vehicle damage and kills it made.
Inf.CompSelect = Inf.CompSelect or TW.Adapt.New({ Decay = 0.95, Floor = 0.15 })
local COMP = { light = { { Key = "2at", Prior = 0.6 }, { Key = "1at", Prior = 0.45 } },
	armor = { { Key = "1at", Prior = 0.55 }, { Key = "2at", Prior = 0.45 } } }
--- How many of Squad's soldiers carry launchers.
function Inf.ATCount(squad)
	if squad.Role == "at" then return TW.CV.ATLaunchers:GetInt() end
	if not TW.CV.MixedAT:GetBool() then return 0 end
	return squad.Comp == "2at" and 2 or 1
end
function Inf.ComposeAT(squad, mix)
	if squad.Comp or not COMP[mix] or squad.Role == "at" or not TW.CV.MixedAT:GetBool() then return end
	squad.Comp, squad.CompCtx, squad.ATDmg, squad.ATKills = Inf.CompSelect:Choose("comp:" .. mix, COMP[mix]) or "1at", mix, 0, 0
	local need = Inf.ATCount(squad)
	for _, member in ipairs(squad.Members) do
		if need <= 0 then break end
		if IsValid(member) and member.TW_AT then need = need - 1 end
	end
	for _, member in ipairs(squad.Members) do
		if need <= 0 then return end
		if IsValid(member) and not member.TW_AT then Inf.ArmAT(member, 1) need = need - 1 end
	end
end
hook.Add("TW_SquadWiped", "TW_InfantryComp", function(squad)
	if not squad.Comp then return end
	local outcome = math.min(1, (squad.ATKills or 0) * 0.5 + (squad.ATDmg or 0) / 2000)
	Inf.CompSelect:Report("comp:" .. squad.CompCtx, squad.Comp, outcome, "sq:" .. squad.Id)
	hook.Run("TW_SquadComp", squad, outcome)
end)

Inf.SOLDIER_FLAGS = bit.bor(256, 512, 8192) -- long visibility, fade corpse, no weapon drop

--- A soldier of Kind with Weapon at Pos in squad SquadName, created but not spawned (squad spawns and the warm-up).
function Inf.BuildSoldier(kind, weapon, pos, squadName)
	local kindDef = Inf.Kinds[kind]
	local bot = Inf.UseBots()
	local npc = ents.Create(bot and "tw_soldier" or kindDef.Class)
	if not IsValid(npc) then return end
	local arch = TW.Arch and TW.Arch.Get(weapon) -- creature kinds name archetypes; a specialist slot may too (Special.Arch)
	npc:SetPos(pos)
	npc:SetKeyValue("squadname", squadName)
	npc:SetKeyValue("spawnflags", tostring(Inf.SOLDIER_FLAGS))
	for key, value in pairs(kindDef.KeyValues or {}) do npc:SetKeyValue(key, value) end
	npc:SetKeyValue("additionalequipment", weapon)
	if arch then
		npc.TWArch, npc.TWModel, npc.TWHealth = weapon, arch.Models[math.random(#arch.Models)], arch.Health
	elseif bot then
		local models = kindDef.Models
		local model = models and models[math.random(#models)] or (BOT_MODELS[kind] or BOT_MODELS[kindDef.Base] or BOT_MODELS.combine)()
		npc.TWModel, npc.TWHealth, npc.TWWeapon = model, kindDef.Health, weapon
	end
	Inf.ShimOwner(npc)
	return npc
end

local function SpawnSoldier(squad, kind, pos, slot, chosen)
	local kindDef = Inf.Kinds[kind]
	local weapon = chosen or kindDef.Weapons[(slot - 1) % #kindDef.Weapons + 1] -- chosen: an archetype or weapon by name
	local atValue = not kindDef.Swarm and slot <= Inf.ATCount(squad)
	local specials = not chosen and not atValue and kindDef.Special
	local special = specials and (specials[slot] or specials[(slot - 1) % #kindDef.Weapons + 1]) or nil -- the exact slot first: one-off specialists
	local body = special and special.Arch and TW.Arch and TW.Arch.Get(special.Arch)
	if body and Inf.UseBots() and (not (util and util.IsValidModel) or util.IsValidModel(body.Models[1])) then weapon = special.Arch end -- a body whose content is missing stays a soldier
	local arch = TW.Arch and TW.Arch.Get(weapon)
	-- With the ACF SWEP pack the soldier carries the real launchers; without it the HL2 RPG is only the prop and TW
	-- fires the guided missile (sv_infantry_missile.lua).
	if atValue then weapon = Inf.ATWeapon() end
	local npc = Inf.BuildSoldier(kind, weapon, pos, squad.Name)
	if not npc then return end
	if special and not special.Arch and Inf.UseBots() then
		local model = special.Model
		npc.TWModel = isfunction(model) and model() or model or npc.TWModel
		npc.TW_Medic = special.Medic or nil
	end
	npc:SetAngles(Angle(0, math.Rand(0, 360), 0))
	npc:Spawn()
	npc:Activate()
	if atValue then Inf.ArmAT(npc, 2) end
	local health = arch and arch.Health or math.floor(kindDef.Health * (special and special.Health or 1))
	npc:SetHealth(health)
	npc:SetMaxHealth(health)
	npc:SetCurrentWeaponProficiency(Inf.Proficiency(squad.Base:GetDifficulty(), squad.Kills)) -- sv_infantry_ride.lua
	local tint = TW.FactionData and TW.FactionData.Tint(squad.Base) -- none for a faction in its own uniforms
	if tint then npc:SetColor(tint) end
	npc.TW_Squad = squad
	npc.TW_ShieldUntil = CurTime() + TW.CV.SafeZoneTime:GetFloat() -- spawn protection (TW.SoldierShielded)
	npc.TW_Base = squad.Base
	npc.TW_Range = arch and arch.View or Inf.WeaponRange(npc.TW_AT and "at" or weapon)
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.TW_Range) end
	npc:SetNWBool("TW_Inf", true) -- clients cap this soldier's client-side corpse (tw_soldier.lua, client block)
	npc:CallOnRemove("TW_Squad", function(ent) Inf.OnMemberGone(ent) end)
	return npc
end

-- Warm-up (the engine's first-spawn cost per NPC kind, paid once at map start) lives in sv_infantry_warmup.lua.

--- Spawns a squad of Role ("rifle", default, or "at": an anti-tank team) next to a base (or at At), of Count soldiers
--- (default: the role's squad size). Returns the squad or nil.
local SQUAD_RINGS = { 90, 40 }
function Inf.SpawnSquad(base, atPos, role, count)
	if TW.JobRunning("inf_warmup") then return end -- finishes or fails on its own; never blocks forever
	role = role == "at" and "at" or "rifle"
	local size = count or (role == "at" and TW.CV.ATSquadSize:GetInt() or TW.CV.SquadSize:GetInt())
	if not count then size = math.floor(size * (Inf.Kinds[Inf.KindFor(base)].SquadMult or 1) + 0.5) end -- a horde wins by numbers
	if Inf.NPCCount() + size > Inf.NPCCap() then return end -- governor-scaled cap plus the war squads

	Inf.NextId = Inf.NextId + 1
	local squad = { Id = Inf.NextId, Base = base, Members = {}, Name = "tw_squad_" .. Inf.NextId, Kind = Inf.KindFor(base),
		Order = nil, Escort = nil, NextThink = 0, Spawned = CurTime(), Role = role }
	squad.Swarm = Inf.Kinds[squad.Kind].Swarm or nil
	local intel = TW.Intel and TW.Intel.For and TW.Intel.For(base)
	if not squad.Swarm then Inf.ComposeAT(squad, intel and TW.ATAim.ThreatMix(intel:Threats(CurTime()))) end -- nil mix: compose on first contact

	-- In front of the base; where that is walled in (a room), around the walkable node nearest the base.
	local centers = { atPos or base:GetPos() + base:GetForward() * 220 }
	local near = not atPos and TW.Nav.Ready and TW.Nav.Nearest(base:GetPos())
	if near then centers[2] = TW.Nav.Pos[near] end
	local hull = { mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), mask = MASK_NPCSOLID }
	local spots = TW.NetCheck.SquadSpots(centers, size, SQUAD_RINGS, function(x, y, z)
		hull.start, hull.endpos = Vector(x, y, z + 40), Vector(x, y, z - 200)
		local trace = util.TraceHull(hull)
		if not trace.Hit or trace.StartSolid then return nil end
		local at = trace.HitPos
		if Inf.UnderTerrain and Inf.UnderTerrain(at.x, at.y, at.z + 16) then return nil end -- the trace began inside a hill
		return at
	end)
	for i, spot in ipairs(spots) do
		local npc = SpawnSoldier(squad, squad.Kind, spot + Vector(0, 0, 2), i)
		if npc then squad.Members[#squad.Members + 1] = npc end
	end
	if #squad.Members == 0 then return end
	if not squad.Swarm then
		squad.Officer = squad.Members[1] -- leads the squad: killing it breaks the squad (Inf.Break)
		squad.Officer.TW_Officer = true
		-- a warm tint players can pick out, only in a faction with no uniforms of its own (a uniformed one is never tinted)
		if squad.Officer.SetColor and (not TW.FactionData or TW.FactionData.Tint(squad.Base)) then squad.Officer:SetColor(Color(255, 225, 150)) end
	end
	squad.Size, squad.Price = #squad.Members, role == "at" and TW.CV.ATSquadPrice:GetFloat() or SQUAD_PRICE

	Inf.Squads[#Inf.Squads + 1] = squad
	for _, member in ipairs(squad.Members) do RelateAll(member, base) end
	hook.Run("TW_SquadSpawned", squad)
	return squad
end

--- Adds one member with Weapon (an archetype name for creature kinds) at Pos to a living squad, within the NPC cap.
--- Returns it, or nil (the squad is gone, the cap is reached, or it could not spawn). Infection uses it (sv_infection.lua).
function Inf.AddMember(squad, weapon, pos)
	if not (squad and IsValid(squad.Base) and #squad.Members > 0) or Inf.NPCCount() >= Inf.NPCCap() then return end
	local npc = SpawnSoldier(squad, squad.Kind, pos, #squad.Members + 1, weapon)
	if not npc then return end
	squad.Members[#squad.Members + 1] = npc
	RelateAll(npc, squad.Base)
	return npc
end

function Inf.OnMemberGone(npc)
	local squad = npc.TW_Squad
	if not squad then return end
	for i = #squad.Members, 1, -1 do
		if squad.Members[i] == npc or not IsValid(squad.Members[i]) then table.remove(squad.Members, i) end
	end
	if #squad.Members == 0 then
		for i = #Inf.Squads, 1, -1 do if Inf.Squads[i] == squad then table.remove(Inf.Squads, i) end end
		if squad.Escort then squad.Escort.Squad = nil end
		hook.Run("TW_SquadWiped", squad)
	end
end

function Inf.RemoveSquad(squad)
	for i = #squad.Members, 1, -1 do
		local member = squad.Members[i]
		if IsValid(member) then member:Remove() end
	end
end

-- Orders & movement ----------------------------------------------------------------------------

-- A squad whose officer fell is broken: it falls back to its base and takes no other order for BROKEN_FOR s.
Inf.BROKEN_FOR = 30
function Inf.SetOrder(squad, order, now)
	if (squad.BrokenUntil or 0) > (now or CurTime()) and not (order and order.Type == "retreat") then return end
	squad.Order = order
	squad.Arrived = false
end

--- Breaks Squad at Now (its officer was killed): it lets go of its vehicle or player and falls back to its base.
function Inf.Break(squad, now)
	if squad.EscortPly and TW.Escort then TW.Escort.Release(squad, "its officer fell") end
	if squad.Escort then Inf.Attach(squad, nil) end
	local home = IsValid(squad.Base) and squad.Base:GetPos() or squad.Pos
	squad.BrokenUntil = nil
	if home then Inf.SetOrder(squad, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) }) end
	squad.BrokenUntil = now + Inf.BROKEN_FOR
end
if hook and hook.Add then
	hook.Add("TW_NPCKilled", "TW_Officer", function(npc)
		local squad = npc.TW_Officer and npc.TW_Squad
		if squad and #squad.Members > 1 then Inf.Break(squad, CurTime()) end
	end)
end

function Inf.Attach(squad, unit)
	if squad.Escort == unit then return end
	if squad.Riding and Inf.Dismount then Inf.Dismount(squad, squad.Escort) end -- riders get off before the escort ends
	if squad.Escort then squad.Escort.Squad = nil end
	squad.Escort = unit
	if unit then unit.Squad = squad end
end

-- Commander integration: production and assignment -------------------------------------------

function Inf.Price() return SQUAD_PRICE end

--- One soldier's share of its squad's price (the cost the generals book for a soldier lost or killed).
function Inf.SoldierCost(squad)
	return (squad.Price or SQUAD_PRICE) / math.max(squad.Size or TW.CV.SquadSize:GetInt(), 1)
end

--- The TW squad an entity fights for: a soldier, or what a soldier owns (its weapon, rocket or missile); else nil.
function Inf.SquadOf(ent)
	if not IsValid(ent) then return nil end
	if ent.TW_Squad then return ent.TW_Squad end
	if ent.TW_ATM and ent.TW_ATM.Squad then return ent.TW_ATM.Squad end -- a squad's guided missile
	local owner = ent.GetOwner and ent:GetOwner()
	return IsValid(owner) and owner.TW_Squad or nil
end

--- True when Base knows of an enemy vehicle: its general's intel, else a hostile vehicle among the anti-armour targets.
local ArmorProbe = {}
function Inf.ArmorKnown(base, now)
	local intel = TW.Intel and TW.Intel.For and TW.Intel.For(base)
	if intel and TW.ATAim.ThreatMix(intel:Threats(now)) then return true end
	if not (Inf.ATTargets and Inf.ATHostile) then return false end
	ArmorProbe.Base = base
	for _, threat in ipairs(Inf.ATTargets(now)) do if Inf.ATHostile(ArmorProbe, threat) then return true end end
	return false
end

-- Infantry war: a base that can field no vehicle here (every type struck or immobile, or tw_max_units 0) turns each
-- vehicle slot it cannot fill into WAR_SQUADS_PER_SLOT rifle squads, up to WAR_MAX_SQUADS, and the soldier cap grows by
-- those squads (governor-scaled). Three soldiers cost the server far less than one vehicle.
Inf.WAR_SQUADS_PER_SLOT, Inf.WAR_MAX_SQUADS, Inf.WAR_DEFAULT_UNITS = 2, 8, 4

--- Vehicle slots a base cannot fill: its share of the global cap (tw_max_units 0: of WAR_DEFAULT_UNITS), bounded
--- by its own cap, minus what it fields; 0 while it has a usable roster.
function Inf.WarSlots(starved, own, global, baseCount, baseMax)
	if not starved then return 0 end
	if global <= 0 then global = Inf.WAR_DEFAULT_UNITS end
	local share = math.min(math.max(1, math.ceil(global / math.max(baseCount or 1, 1))), baseMax or math.huge)
	return math.max(0, share - own)
end

--- Rifle squads Base keeps alive: tw_squads_per_base plus its war squads plus one per carrier with no squad
--- (TWState.EmptyCarriers, counted each plan), never past WAR_MAX_SQUADS (0 stays 0).
local function SquadsPerBase() return TW.Gov and TW.Gov.SquadsPerBase and TW.Gov.SquadsPerBase() or TW.CV.SquadsPerBase:GetInt() end
function Inf.RifleCap(base)
	local cap = SquadsPerBase()
	if cap <= 0 then return 0 end
	local state = base.TWState
	local free, empty = state and state.FreeSlots or 0, state and state.EmptyCarriers or 0
	return math.max(cap, math.min(Inf.WAR_MAX_SQUADS, cap + free * Inf.WAR_SQUADS_PER_SLOT + empty))
end

--- How many of Units are carriers (Inf.CARRIER_PULL roles) fielded with no squad.
function Inf.EmptyCarriers(units)
	local count = 0
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Activated and not unit.Squad and Inf.CARRIER_PULL[unit.Role] then count = count + 1 end
	end
	return count
end

--- Live soldier cap: the governor-scaled tw_max_npcs plus every base's war squads at the same scale.
function Inf.NPCCap()
	local gov = TW.Gov
	local cap = gov and gov.MaxNPCs() or TW.CV.MaxNPCs:GetInt()
	local perBase, size, extra = math.max(SquadsPerBase(), 0), TW.CV.SquadSize:GetInt(), 0
	for _, base in ipairs(TW.ActiveBases()) do extra = extra + (Inf.RifleCap(base) - perBase) * size end
	return cap + math.floor(extra * (gov and gov.Scale or 1) + 0.5)
end

--- Production: one squad at a time (8 s apart), appended to Squads. Anti-tank teams first, while the base knows of
--- enemy vehicles and can pay twice their price; then rifle squads, each up to its own cap.
function Inf.Produce(base, squads, now)
	if now < (base.TWState.NextSquad or 0) then return end
	local rifles, teams = 0, 0
	for _, squad in ipairs(squads) do -- prisoners carry their captor's base (Inf.Surrender) but fill none of its slots
		if squad.Captive then elseif squad.Role == "at" then teams = teams + 1 else rifles = rifles + 1 end
	end
	local atPrice, points = TW.CV.ATSquadPrice:GetFloat(), base:GetPoints()
	-- War squads (Inf.RifleCap past tw_squads_per_base) are anti-tank teams while the general wants an answer to armour.
	local rifleCap = Inf.RifleCap(base)
	local warAT = base.TWState.WarAT and rifleCap - math.max(SquadsPerBase(), 0) or 0
	local role, price
	if not Inf.Kinds[Inf.KindFor(base)].Swarm and teams < TW.CV.ATSquads:GetInt() + warAT and points >= atPrice * 2 and Inf.ArmorKnown(base, now) then
		role, price = "at", atPrice
	elseif rifles < rifleCap - warAT and points >= SQUAD_PRICE * 2 then
		role, price = "rifle", SQUAD_PRICE
	end
	if not role then return end
	local squad = Inf.SpawnSquad(base, TW.Expand and TW.Expand.SpawnAt(base), role) -- HQ and forward posts in turn
	base.TWState.NextSquad = now + 8
	if squad then
		base:SetPoints(base:GetPoints() - price)
		squads[#squads + 1] = squad
	end
end

-- Escort priority: MBTs first, then the most powerful. One reused list (the commander plans every few seconds).
local Needy = {}
local function EscortFirst(first, second)
	local firstMbt, secondMbt = first.Role == "MBT" and 1 or 0, second.Role == "MBT" and 1 or 0
	if firstMbt ~= secondMbt then return firstMbt > secondMbt end
	return (first.Power or 1) > (second.Power or 1)
end
--- The base's vehicles that want an escort and have none, best first. The list is reused: read it before the next call.
function Inf.EscortNeeds(units)
	for i = #Needy, 1, -1 do Needy[i] = nil end
	for _, unit in ipairs(units) do
		if unit.Activated and unit.Alive and not unit.Squad and not (unit.Order and unit.Order.Type == "retreat") then Needy[#Needy + 1] = unit end
	end
	table.sort(Needy, EscortFirst)
	return Needy
end

-- Guerrilla (sv_sectors.lua frontier): spare squads work the frontier instead of all massing on the general's zone.
-- Rifle squads raid: each takes the best weakly held cell along our ground (never a strong point, Sectors.STRONG), a
-- different one per squad; every GUERRILLA_MAIN-th rifle squad stays with the general's push. Anti-tank squads lie in
-- wait in our frontier cells where enemy ground touches ours. An order holds until its cell changes: taken, lost, turned
-- strong, off the frontier, or the cells were laid again.
Inf.GUERRILLA_MAIN = 3
local function GuerrillaHolds(sectors, order, base)
	local cell = order.Sector
	if order.Gen ~= sectors.Gen or not cell or cell > sectors.N then return false end
	if order.Type == "raid" then return sectors.Owner[cell] ~= base and sectors.EnemyAround(cell, base) < sectors.STRONG end
	return sectors.Frontier(cell, base)
end
--- Gives Squad a guerrilla order (a cell not in Claimed, which it then claims), or keeps the one it has. False: the
--- squad is one of the general's, or there is no cell for it.
function Inf.Guerrilla(squad, claimed)
	local sectors, base = TW.Sectors, squad.Base
	if not (sectors and sectors.N > 0 and squad.Pos and base and base.TWState) then return false end
	if not squad.Guerrilla then
		local state = base.TWState
		state.GuerrillaN = (state.GuerrillaN or 0) + 1
		local mainEvery = TW.Doctrine and TW.Doctrine.Of(base).MainEvery or Inf.GUERRILLA_MAIN -- sh_doctrine.lua
		squad.Guerrilla = squad.Role == "at" and "patrol" or state.GuerrillaN % mainEvery == 0 and "main" or "raid"
	end
	local role = squad.Guerrilla
	if role == "main" then return false end
	local order = squad.Order
	local supply, expand = TW.Supply, TW.Expand
	if role == "raid" and supply and expand then -- a supply route its side has seen: lie in ambush on it (sv_supply.lua)
		local now = CurTime()
		if order and order.Type == "ambush" and supply.AmbushHolds(base, order.Post, expand.Posts, now) then claimed[order.Post] = true return true end
		local post, x, y = supply.PickAmbush(base, squad.Pos, expand.Posts, claimed, now, TW.BasesHostile)
		if post then
			claimed[post] = true
			local z = TW.Units.GroundAt(x, y, post.Pos.z) or post.Pos.z
			Inf.SetOrder(squad, { Type = "ambush", Post = post, Pos = Vector(x, y, z) })
			return true
		end
	end
	if order and order.Type == role and GuerrillaHolds(sectors, order, base) then return true end
	local pick
	if role == "raid" then pick = sectors.PickRaid(base, squad.Pos, claimed) else pick = sectors.PickPatrol(base, squad.Pos, claimed) end
	if not pick then return false end
	claimed[pick] = true
	local spot = sectors.Spot[pick]
	Inf.SetOrder(squad, { Type = role, Sector = pick, Gen = sectors.Gen, Pos = Vector(spot.x, spot.y, spot.z) })
	return true
end

--- A squad with no other job works the frontier (Inf.Guerrilla), else joins the general's focus zone (its objective, else its rally zone), else sweeps to the
--- position the general hunts (At: a hunt objective has no zone entity; live ws69, an AT team stood idle through every
--- hunt), re-aimed when the hunt moves SWEEP_MOVE; none while it holds.
local SWEEP_MOVE2 = 500 * 500
Inf.SALVAGE_DETOUR = 1500
function Inf.AssignSpare(squad, zone, huntPos, claimed)
	local wreck = squad.Pos and TW.Drop and TW.Drop.NearWreck and TW.Drop.NearWreck(TW.Drop.Wrecks, squad.Pos, Inf.SALVAGE_DETOUR)
	if wreck then -- a wreck close by: strip it first (sv_drop.lua salvage)
		if not (squad.Order and squad.Order.Wreck == wreck) then Inf.SetOrder(squad, { Type = "sweep", Pos = Vector(wreck.Pos.x, wreck.Pos.y, wreck.Pos.z), Wreck = wreck }) end
		return
	end
	-- A forward post's garrison holds it; a war event (sv_events.lua) sends every other spare squad of the side.
	local post = TW.Expand and TW.Expand.GarrisonFor(squad)
	if post then
		if not (squad.Order and squad.Order.Post == post) then Inf.SetOrder(squad, { Type = "garrison", Post = post, Pos = Vector(post.Pos.x, post.Pos.y, post.Pos.z) }) end
		return
	end
	local eventPos, eventKind -- (a call after `and` keeps one value, so ask only when the module is loaded)
	if TW.Events then eventPos, eventKind = TW.Events.Directive(squad.Base) end
	if eventPos then
		local order = squad.Order
		if not (order and order.Type == eventKind and order.Pos:DistToSqr(eventPos) < SWEEP_MOVE2) then Inf.SetOrder(squad, { Type = eventKind, Pos = Vector(eventPos.x, eventPos.y, eventPos.z) }) end
		return
	end
	if Inf.Guerrilla(squad, claimed or {}) then return end
	if not IsValid(zone) then
		if not huntPos then return end
		local order = squad.Order
		if order and order.Type == "sweep" and (order.Pos.x - huntPos.x) ^ 2 + (order.Pos.y - huntPos.y) ^ 2 < SWEEP_MOVE2 then return end
		Inf.SetOrder(squad, { Type = "sweep", Pos = Vector(huntPos.x, huntPos.y, huntPos.z) })
		return
	end
	-- A region (sv_regions.lua) is swept cell by cell: the squad moves on to the side's next cell in it as each is taken.
	local aim = zone.AimFor and zone:AimFor(squad.Base) or zone:GetPos()
	local order = squad.Order
	if order and order.Zone == zone and (order.Pos.x - aim.x) ^ 2 + (order.Pos.y - aim.y) ^ 2 < SWEEP_MOVE2 then return end
	Inf.SetOrder(squad, { Type = "capture", Zone = zone, Pos = Vector(aim.x, aim.y, aim.z) })
end

--- Every squad's job, in order: a player it escorts, a lone hostile vehicle nearby to hunt, the nearest vehicle that
--- wants an escort (within 6000 u; Needy is used up), else a spare squad's zone order. An escort ESCORT_LEASH u behind
--- its vehicle lets go (LostEscort) and does not take that vehicle back while it is still out of the leash.
Inf.ESCORT_LEASH = 4000
-- Carriers pull escorts from further away (squared-distance factor): soldiers ride them (sv_infantry_ride.lua).
Inf.CARRIER_PULL = { Transport = 0.25, IFV = 0.4 }
local LEASH2 = Inf.ESCORT_LEASH * Inf.ESCORT_LEASH
function Inf.AssignEscorts(base, squads, needy, focus, now, huntAt)
	local claimed = {} -- frontier cells already given to a squad (Inf.Guerrilla)
	for _, s in ipairs(squads) do local order = s.Order if order and order.Sector then claimed[order.Sector] = true end end
	for _, s in ipairs(squads) do
		if s.Escort and (not s.Escort.Alive or (s.Escort.Order and s.Escort.Order.Type == "retreat")) then Inf.Attach(s, nil) end
		local escort = s.Escort
		if escort and s.Pos and escort.Pos and s.Pos:DistToSqr(escort.Pos) > LEASH2 then
			Inf.Attach(s, nil)
			s.LostEscort = escort
		end
		if s.EscortPly then -- escorting a player (sv_escort.lua): no other job until that ends
		elseif s.Bailed then -- a crew out of its wreck runs home (sv_infantry_ride.lua bail-out)
		elseif Inf.Hunt(s, now, s.Role == "at" and TW.CV.ATRange:GetFloat() or 3000) then -- anti-tank teams look as far as they launch
			Inf.Attach(s, nil)
		elseif not s.Escort then
			local pos = s.Pos or base:GetPos()
			local best, bestI, bestD = nil, nil, math.huge
			local lost = s.LostEscort
			if lost and not lost.Alive then s.LostEscort, lost = nil, nil end
			for i, unit in ipairs(needy) do
				local dist = unit.Pos:DistToSqr(pos)
				local weight = dist * (Inf.CARRIER_PULL[unit.Role] or 1)
				if weight < bestD and dist < 6000 * 6000 and not (unit == lost and dist > LEASH2) then best, bestI, bestD = unit, i, weight end
			end
			if best then
				table.remove(needy, bestI)
				Inf.Attach(s, best)
			else
				Inf.AssignSpare(s, focus, huntAt, claimed)
			end
		end
	end
end

--- Called by the commander each plan: buys squads, then gives every squad its job (Focus: the general's zone, or nil; HuntAt: the position of a hunt objective, or nil).
function Inf.Plan(base, units, focus, huntAt)
	if not TW.CV.Infantry:GetBool() then return end
	local squads, now = Inf.ForBase(base), CurTime()
	base.TWState.EmptyCarriers = Inf.EmptyCarriers(units)
	Inf.Produce(base, squads, now)
	Inf.AssignEscorts(base, squads, Inf.EscortNeeds(units), focus, now, huntAt)
end

-- Base-keyed state goes with the base (TW_BaseRemoved, fired by tw_base OnRemove): weak keys do not free a removed
-- entity that other tables still name, and a dead base's pinner table held whole dead vehicles (tw_debug_mem: 2 MB,
-- 953 dead-entity keys after wars).
hook.Add("TW_BaseRemoved", "TW_Infantry", function(base)
	for _, squad in ipairs(Inf.ForBase(base)) do Inf.RemoveSquad(squad) end
	if Inf.Pinners then Inf.Pinners[base] = nil end
end)

-- Corpses -------------------------------------------------------------------------------------
-- A server-side ragdoll per dead soldier is a full multi-bone physics object that keeps colliding with everything until
-- it fades; dozens of them were steady lag on every map. A TW soldier's corpse becomes debris at once (no collisions
-- with vehicles, props or players), lasts CORPSE_TIME s, and at most MAX_CORPSES exist (oldest go first).
local CORPSE_TIME, MAX_CORPSES = 8, 6
Inf.Corpses = Inf.Corpses or {}
hook.Add("CreateEntityRagdoll", "TW_Corpses", function(owner, ragdoll)
	if not (IsValid(owner) and owner.TW_Squad and IsValid(ragdoll)) then return end
	ragdoll:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local items = Inf.Corpses
	for i = #items, 1, -1 do if not IsValid(items[i]) then table.remove(items, i) end end
	items[#items + 1] = ragdoll
	while #items > MAX_CORPSES do
		local old = table.remove(items, 1)
		if IsValid(old) then old:Remove() end
	end
	SafeRemoveEntityDelayed(ragdoll, CORPSE_TIME)
end)
