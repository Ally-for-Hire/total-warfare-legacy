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

local Before = Inf.Kinds -- a hot reload keeps the factions' own kinds that squads in play are made of
-- Every model costs a freeze when it is first loaded (a file lookup is slow with many addons mounted), so a side has few.
local function Faces(folder, ...)
	local faces = { ... }
	for i, name in ipairs(faces) do faces[i] = "models/humans/" .. folder .. "/" .. name .. ".mdl" end
	return faces
end
local REBELS = Faces("group03", "male_01", "male_03", "male_05", "male_07", "male_09", "female_01", "female_02", "female_04")
-- Faction looks. Models are the bodies its men wear. Weapons is the kind's roster by slot; each squad draws its slots in a random order (Inf.Roster).
Inf.Kinds = {
	combine = { Class = "npc_combine_s", Models = { "models/combine_soldier.mdl" }, Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun", "weapon_ar2" }, Health = 60 },
	rebels  = { Class = "npc_citizen", Feed = "npc_citizen_rebel", Models = REBELS, KeyValues = { citizentype = "3" }, Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg", "weapon_crossbow", "weapon_shotgun", "weapon_357", "weapon_pistol" }, Health = 50 },
	police  = { Class = "npc_metropolice", Models = { "models/police.mdl" }, KeyValues = { manhacks = "0" }, Weapons = { "weapon_smg1", "weapon_pistol", "weapon_smg1", "weapon_smg1", "weapon_357" }, Health = 45 },
}
-- Specialists by squad slot (a key past #Weapons is that slot only; otherwise slots past #Weapons wrap, like weapons): Model (a path or a list of paths, one picked per soldier; warm-up loads every path listed) and Health
-- (a multiple of the kind's) for our soldier body; Medic heals squadmates (sv_medic.lua); Arch makes the slot a creature body
-- (sh_arch.lua) fighting beside the men. Combine squads lead with an
-- Elite, keep a prison-guard shotgunner and, at full strength, a hunter; rebel squads carry a vortigaunt and a medic.
-- Cover each kind's engineers build (sv_fort.lua), in turn along a wall; a kind without Cover builds the plain barrier.
-- How each kind comes to the war (sv_arrive.lua A.Ways; none: it marches in).
Inf.Kinds.rebels.Arrive, Inf.Kinds.police.Arrive = "woodwork", "raid"
Inf.Kinds.combine.Cover = { "models/props_combine/combine_barricade_med01a.mdl", "models/props_combine/combine_barricade_med02a.mdl", "models/props_combine/combine_barricade_med03a.mdl" }
Inf.Kinds.rebels.Cover = { "models/props_wasteland/barricade001a.mdl", "models/props_c17/concrete_barrier001a.mdl", "models/props_wasteland/barricade002a.mdl" }
Inf.Kinds.combine.Special = { [1] = { Name = "elite", Model = "models/combine_super_soldier.mdl", Health = 1.6 },
	[4] = { Name = "shotgunner", Model = "models/combine_soldier_prisonguard.mdl", Health = 1.2 }, [6] = { Name = "hunter", Arch = "hunter" } }
Inf.Kinds.rebels.Special = { [2] = { Name = "vortigaunt", Arch = "vortigaunt" }, [3] = { Name = "medic", Model = Faces("group03m", "male_02", "male_04", "male_07"), Medic = true } }
-- Creatures (sh_arch.lua) on the same soldier body: Weapons names the archetype of each squad slot in turn, so a squad is a
-- mix. SquadMult: a creature squad is that many times a squad's size for the same price (they win by numbers). Creature kinds are Swarm: no cover, grenades or officer, and no anti-tank team (nothing they carry hurts armour).
Inf.Kinds.zombies = { Class = "npc_zombie", Swarm = true, Weapons = { "zombie", "zombie", "fastzombie", "zombie", "zombine", "poisonzombie" }, Health = 90, SquadMult = 1.5, Arrive = "canister" }
Inf.Kinds.antlions = { Class = "npc_antlion", Swarm = true, Weapons = { "antlion", "antlion", "antlionworker", "antlion", "antlionguard" }, Health = 60, SquadMult = 2, Arrive = "burrow" }
for id, kind in pairs(Before or {}) do if kind.Source then Inf.Kinds[id] = kind end end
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
		TW.MsgN("[TW] Optional: ACF SWEPs (github.com/ACF-Team/ACF-3-SWEPs) are not installed. Infantry use HL2 weapons; anti-armour soldiers fire TW's guided missile instead of ACF launchers.")
	end
end)

local SQUAD_PRICE = 16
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
TW.Every("TW_InfantryRelations", 1, function()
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
					Model = type(spec.Model) == "string" and spec.Model:sub(-4) == ".mdl" and spec.Model or Strings(spec.Model, ".mdl"),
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

--- ACF projectiles and the pack's base entity read the owner's player identity; NPCs have none.
function Inf.ShimOwner(npc)
	npc.Nick = function() return "TW Infantry" end
	npc.SteamID = function() return "NPC" end
	npc.SteamID64 = function() return "0" end
	npc.UniqueID = function() return "0" end
end

--- True when infantry use TW's NextBot soldiers (lua/entities/tw_soldier.lua) instead of HL2 engine NPCs.
function Inf.UseBots() return TW.CV.InfantryEngine and TW.CV.InfantryEngine:GetInt() == 1 and scripted_ents.Get("tw_soldier") ~= nil end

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
	if Inf.TubeArm then Inf.TubeArm(npc) end -- sv_infantry_tube.lua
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
local ENGINE_WEAPON = { weapon_crossbow = "weapon_ar2", weapon_357 = "weapon_pistol" } -- weapons engine NPCs cannot fire

--- Model as this server knows it when it is a player model, else nil (it may come from a dupe or a save).
function Inf.PlayerModel(model)
	if not isstring(model) then return nil end
	local known = player_manager.TranslatePlayerModel(player_manager.TranslateToPlayerModelName(model))
	return string.lower(known) == string.lower(model) and known or nil
end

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
	npc:SetKeyValue("additionalequipment", bot and weapon or ENGINE_WEAPON[weapon] or weapon)
	if arch then
		npc.TWArch, npc.TWModel, npc.TWHealth = weapon, arch.Models[math.random(#arch.Models)], arch.Health
	elseif bot then
		npc.TWModel, npc.TWHealth, npc.TWWeapon = kindDef.Models[math.random(#kindDef.Models)], kindDef.Health, weapon
	end
	Inf.ShimOwner(npc)
	return npc
end

--- A squad's roster: position i takes roster slot Roster[i]. Every slot a kind defines (weapons and one-off specialists)
--- is drawn in a random order, so squads of the same kind differ and small squads still meet the late specialists. A
--- squad that leads with an officer keeps slot 1 in front; positions past the kind's slots keep their own number (wrap).
function Inf.Roster(kindDef, size)
	local last = #kindDef.Weapons
	for slot in pairs(kindDef.Special or {}) do
		if isnumber(slot) and slot > last then last = slot end
	end
	local first = kindDef.Swarm and 1 or 2
	local pool = {}
	for slot = first, last do pool[#pool + 1] = slot end
	for i = #pool, 2, -1 do
		local j = math.random(i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	local roster = {}
	for i = 1, size do roster[i] = i < first and i or pool[i - first + 1] or i end
	return roster
end

-- A kind (TW.Arch name) is fielded only if every machine has its content (sv_rules.lua R.Fielded; level 4). Without the
-- rules loaded (headless tests) every kind is.
local function Fielded(name) return not (TW.Rules and TW.Rules.Fielded) or TW.Rules.Fielded(name) end

local function SpawnSoldier(squad, kind, pos, slot, chosen)
	local kindDef = Inf.Kinds[kind]
	local pick = squad.Roster and squad.Roster[slot] or slot -- the roster slot this position draws (Inf.Roster)
	local weapon = chosen or kindDef.Weapons[(pick - 1) % #kindDef.Weapons + 1] -- chosen: an archetype or weapon by name
	local atValue = not kindDef.Swarm and slot <= Inf.ATCount(squad)
	local specials = not chosen and not atValue and kindDef.Special
	local special = specials and (specials[pick] or specials[(pick - 1) % #kindDef.Weapons + 1]) or nil -- the exact slot first: one-off specialists
	local body = special and special.Arch and TW.Arch and TW.Arch.Get(special.Arch)
	if body and Inf.UseBots() and Fielded(special.Arch) then weapon = special.Arch end -- a body some machine lacks stays a soldier
	local arch = TW.Arch and TW.Arch.Get(weapon)
	if arch and not Fielded(weapon) then return end -- a creature some machine cannot show is not fielded
	-- With the ACF SWEP pack the soldier carries the real launchers; without it the HL2 RPG is only the prop and TW
	-- fires the guided missile (sv_infantry_missile.lua).
	if atValue then weapon = Inf.ATWeapon() end
	local npc = Inf.BuildSoldier(kind, weapon, pos, squad.Name)
	if not npc then return end
	if special and not special.Arch and Inf.UseBots() then
		local model = special.Model
		if istable(model) then model = model[math.random(#model)] elseif isfunction(model) then model = model() end
		npc.TWModel = isstring(model) and model or npc.TWModel
		npc.TW_Medic = special.Medic or nil
	end
	if not arch then npc.TWModel = squad.Base.TW_Dress or npc.TWModel end -- creatures stay what they are
	npc:SetAngles(Angle(0, math.Rand(0, 360), 0))
	npc:Spawn()
	npc:Activate()
	if atValue then Inf.ArmAT(npc, 2) end
	local health = arch and arch.Health or math.floor(kindDef.Health * (special and special.Health or 1))
	npc:SetHealth(health)
	npc:SetMaxHealth(health)
	npc:SetCurrentWeaponProficiency(Inf.Proficiency(squad.Kills)) -- sv_infantry_ride.lua
	local tint = TW.FactionData and TW.FactionData.Tint(squad.Base) -- none for a faction in its own uniforms
	if tint then npc:SetColor(tint) end
	if npc.SetPlayerColor then npc:SetPlayerColor(squad.Base:GetFactionColor()) end -- the shirt of a player model
	npc.TW_Squad = squad
	npc.TW_ShieldUntil = CurTime() + TW.CV.SafeZoneTime:GetFloat() -- spawn protection (TW.SoldierShielded)
	npc.TW_Base = squad.Base
	npc.TW_Range = arch and arch.View or Inf.WeaponRange(npc.TW_AT and "at" or weapon)
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.TW_Range) end
	npc:SetNWBool("TW_Inf", true) -- clients cap this soldier's client-side corpse (tw_soldier.lua, client block)
	npc:CallOnRemove("TW_Squad", function(ent) Inf.OnMemberGone(ent) end)
	return npc
end

-- Warm-up (the engine's first-spawn cost per NPC kind, paid once, ahead of the war) lives in sv_infantry_warmup.lua.

--- Spawns a squad of Role ("rifle", default, or "at": an anti-tank team) next to a base (or at At), of Count soldiers
--- (default: the role's squad size). Work marks a squad outside the standing army (a colony crew, sv_colony_run.lua): it
--- takes only the room no side short of its army needs, and an army squad that finds no room releases such crews
--- (Inf.MakeRoom). Returns the squad or nil.
local SQUAD_RINGS = { 90, 40 }
--- Soldiers in a squad of Role fielded by Base: the role's size, scaled for its kind (a horde wins by numbers).
local function SquadSize(base, role)
	if TW.Draw and role ~= "at" and TW.Draw.Is(base, "Men", "wide") then return 2 end -- thin and wide: they go in pairs
	local size = role == "at" and TW.CV.ATSquadSize:GetInt() or TW.CV.SquadSize:GetInt()
	return math.floor(size * (Inf.Kinds[Inf.KindFor(base)].SquadMult or 1) + 0.5)
end

-- Squads wait for what would freeze the game or cost them their way in: their models, and the map's first navigation
-- (sv_arrive.lua finds its entrances on it) and the first decision on which creatures may be fielded (sv_rules.lua). On a
-- map with no navmesh those can take long, so for them NAV_HOLD s at most.
Inf.NAV_HOLD = 30
function Inf.Preparing()
	if TW.JobRunning("inf_warmup") or timer.Exists("TW_Prepare") then return true end -- TW_Prepare: about to start it
	local nav, rules = TW.Nav, TW.Rules
	if not (nav and nav.Began) or CurTime() - nav.Began >= Inf.NAV_HOLD then return false end
	return not nav.Ready and TW.JobRunning("nav_build") or rules ~= nil and rules.Fielded ~= nil and not rules.Now
end

function Inf.SpawnSquad(base, atPos, role, count, work)
	if Inf.Preparing() then return end
	role = role == "at" and "at" or "rifle"
	local size = count or SquadSize(base, role)
	local left = TW.Draw and TW.Draw.Left(base) -- the men it has still to come (sv_draw.lua)
	if left == 0 then return end
	size = math.min(size, left or size)
	-- governor-scaled cap plus the war squads, shared fairly between the sides
	if work then
		if size > Inf.SpareRoom() then return end
	elseif size > Inf.Room(base) then
		Inf.MakeRoom(base, size) -- the freed places clear when the engine removes the men: the squad fields on the next try
		return
	end

	Inf.NextId = Inf.NextId + 1
	local squad = { Id = Inf.NextId, Base = base, Members = {}, Name = "tw_squad_" .. Inf.NextId, Kind = Inf.KindFor(base),
		Order = nil, Escort = nil, NextThink = 0, Spawned = CurTime(), Role = role, Work = work or nil }
	squad.Swarm = Inf.Kinds[squad.Kind].Swarm or nil
	squad.Roster = Inf.Roster(Inf.Kinds[squad.Kind], size)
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
	if left then TW.Draw.Take(base, #squad.Members) end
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
	if not (squad and IsValid(squad.Base) and #squad.Members > 0) then return end
	if (squad.Work and Inf.SpareRoom() or Inf.NPCCap() - Inf.NPCCount()) < 1 then return end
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
		if IsValid(npc) then squad.LastPos, squad.LastDied = npc:GetPos(), npc:Health() <= 0 end -- where the last man fell
		squad.LastOrder = squad.Order and squad.Order.Type
		for i = #Inf.Squads, 1, -1 do if Inf.Squads[i] == squad then table.remove(Inf.Squads, i) end end
		if squad.Escort then squad.Escort.Squad = nil end
		hook.Run("TW_SquadWiped", squad)
	end
end

function Inf.RemoveSquad(squad)
	if TW.Draw and IsValid(squad.Base) then TW.Draw.Take(squad.Base, -#squad.Members) end -- sent home, not lost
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
	-- a squad in a staged scene or a last stand (sv_stage.lua, sv_morale.lua) takes only their orders until it ends
	if (squad.StageUntil or 0) > (now or CurTime()) and not (order and (order.Stage or order.Type == "retreat")) then return end
	if order and order.Type == "retreat" and not order.Withdraw and TW.Draw and TW.Draw.Is(squad.Base, "Nature", "stubborn") then return end
	squad.Order = order
	squad.Arrived = false
	if TW.Ripple then TW.Ripple.Ordered(squad, order, now or CurTime()) end -- sv_ripple.lua
end

--- Breaks Squad at Now (its officer was killed): it lets go of its vehicle and falls back to its base. Not one a player
--- leads: it has a leader.
function Inf.Break(squad, now)
	if TW.Draw and TW.Draw.Is(squad.Base, "Nature", "stubborn") then return end
	if squad.EscortPly and not squad.Volunteer then return end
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
	cap = math.max(cap, math.min(Inf.WAR_MAX_SQUADS, cap + free * Inf.WAR_SQUADS_PER_SLOT + empty))
	return TW.Draw and TW.Draw.Cap(base, cap, TW.CV.SquadSize:GetInt()) or cap
end
--- The standing army: what a side raises before anything else.
local function Standing(base)
	return TW.Draw and TW.Draw.Cap(base, SquadsPerBase(), TW.CV.SquadSize:GetInt()) or SquadsPerBase()
end
--- S seconds between squads, less for a side whose squads are smaller: men come at the same pace.
local function Gap(base, s) return TW.Draw and TW.Draw.Is(base, "Men", "wide") and s * 2 / TW.CV.SquadSize:GetInt() or s end
--- Whether Base could raise one more squad: it has men to come, or, without a count of them, the price.
local function Pays(base)
	local left = TW.Draw and TW.Draw.Left(base)
	if left then return left > 0 end
	return base:GetPoints() >= SQUAD_PRICE
end

--- How many of Units are carriers (Inf.CARRIER_PULL roles) fielded with no squad.
function Inf.EmptyCarriers(units)
	local count = 0
	for _, unit in ipairs(units) do
		if unit.Alive and unit.Activated and not unit.Squad and Inf.CARRIER_PULL[unit.Role] then count = count + 1 end
	end
	return count
end

--- Live soldier cap: the rule's body cap (sv_rules.lua R.BodyCap: the governor's tw_max_npcs cut by the measured cost)
--- plus every base's war squads, never over the governor's ceiling (tw_max_npcs is a true maximum).
function Inf.NPCCap()
	local gov, now = TW.Gov, TW.Rules and TW.Rules.Now
	local ceiling = gov and gov.MaxNPCs() or TW.CV.MaxNPCs:GetInt()
	local cap = now and now.Cap or ceiling
	local perBase, size, extra = math.max(SquadsPerBase(), 0), TW.CV.SquadSize:GetInt(), 0
	for _, base in ipairs(TW.ActiveBases()) do extra = extra + (Inf.RifleCap(base) - perBase) * size end
	return math.min(cap + math.floor(extra * (gov and gov.Scale or 1) + 0.5), ceiling)
end

--- Soldiers Base may still add: what the cap leaves, less one squad's room for each side that goes before it. The side with
--- fewer men goes first: always while it has less than one squad, and up to an even share of the cap while it can pay for
--- one. What is kept is a squad of the side it is kept for: kept at the asker's size, a horde (big squads) had to find the
--- most room of all and stood at one squad with a full purse (gm_marsh, five sides).
function Inf.Room(base)
	local men, sides = {}, {}
	for _, squad in ipairs(Inf.Squads) do men[squad.Base] = (men[squad.Base] or 0) + #squad.Members end
	for _, side in ipairs(TW.ActiveBases()) do if Inf.RifleCap(side) > 0 then sides[#sides + 1] = side end end
	local cap, own, kept = Inf.NPCCap(), men[base] or 0, 0
	for _, other in ipairs(sides) do
		local has, squad = men[other] or 0, SquadSize(other, "rifle")
		if other ~= base and has < own and (has < squad and not (TW.Draw and TW.Draw.Left(other) == 0) or has < cap / #sides and Pays(other)) then kept = kept + squad end
	end
	return math.max(cap - Inf.NPCCount() - kept, 0)
end

--- Soldiers a squad outside the standing army (Work) may add: what the cap leaves, less one squad's room for every side
--- short of its standing army (Inf.Short), so a crew never holds the places an army needs.
function Inf.SpareRoom()
	local reserve, size = 0, TW.CV.SquadSize:GetInt()
	for _, other in ipairs(TW.ActiveBases()) do
		if Inf.RifleCap(other) > 0 and Inf.Short(other) then reserve = reserve + size end
	end
	return math.max(Inf.NPCCap() - Inf.NPCCount() - reserve, 0)
end

--- Releases the oldest Work squads until a squad of Size fits Base's room, when they hold enough to make it fit (none
--- otherwise: nobody is sent away for nothing). Returns whether any were released. Army squads are never touched.
function Inf.MakeRoom(base, size)
	local need, held, crews = size - Inf.Room(base), 0, {}
	if need <= 0 then return false end
	for _, squad in ipairs(Inf.Squads) do
		if squad.Work then crews[#crews + 1], held = squad, held + #squad.Members end
	end
	if held < need then return false end
	table.sort(crews, function(first, second) return first.Spawned < second.Spawned end)
	for _, squad in ipairs(crews) do
		if need <= 0 then break end
		need = need - #squad.Members
		Inf.RemoveSquad(squad)
	end
	return true
end

--- Whether Base's standing army (tw_squads_per_base rifle or anti-tank squads) is short. The army comes first: until it
--- is whole, squads wait for neither saving nor building (judge, gm_marsh: two squads a side, no shot in ten minutes).
function Inf.Short(base)
	if not (TW.CV.Infantry and TW.CV.Infantry:GetBool()) or TW.Draw and TW.Draw.Left(base) == 0 then return false end -- no infantry, or nobody left: nothing owed
	local count = 0
	for _, squad in ipairs(Inf.Squads) do
		if squad.Base == base and not (squad.Captive or squad.Work) then count = count + 1 end
	end
	return count < Standing(base)
end

-- The opening army: until a side has once had its standing army it marches out free, a squad every DEPLOY_S, so a war
-- starts at its size and not minutes later.
Inf.DEPLOY_S = 3
--- A squad for Base by its side's entrance (sv_arrive.lua), from its HQ and forward posts in turn.
local function Bring(base, role)
	return (TW.Arrive and TW.Arrive.Bring or Inf.SpawnSquad)(base, TW.Expand and TW.Expand.SpawnAt(base), role)
end
local function Deploy(base, squads, now)
	local squad = Bring(base, "rifle")
	if not squad then return false end
	squads[#squads + 1] = squad
	base.TWState.NextSquad = now + Gap(base, Inf.DEPLOY_S)
	return true
end

local function Count(squads)
	local rifles, teams = 0, 0
	for _, squad in ipairs(squads) do -- prisoners carry their captor's base (Inf.Surrender) but fill none of its slots
		if squad.Captive or squad.Work then elseif squad.Role == "at" then teams = teams + 1 else rifles = rifles + 1 end -- a colony crew fills no war slot
	end
	return rifles, teams
end

--- The squad Base buys next beside Squads: its role, nil while the purse less what stays held cannot pay for it, and the
--- price it is bought at; no price when Base wants none. Anti-tank teams first, while the base knows of enemy vehicles
--- and can pay twice their price; then rifle squads, each up to its own cap.
local function NextBuy(base, squads, now)
	local rifles, teams = Count(squads)
	local atPrice, price, points = TW.CV.ATSquadPrice:GetFloat(), SQUAD_PRICE, base:GetPoints()
	local left = TW.Draw and TW.Draw.Left(base)
	if left == 0 then return nil end
	if left then atPrice, price, points = 0, 0, math.huge end -- counted men cost no supply (sv_draw.lua)
	-- the first vehicle comes before more squads, never before the first: a side saving up still has men on the field
	-- Past the first squad the first vehicle is waited for; past the standing army, whatever else is held (Inf.Short).
	if rifles + teams > 0 and TW.Quota and TW.Quota.Held then
		-- short of the standing army, only the first vehicle and a hunter being saved for (sv_rival.lua) are waited for
		local short = math.max(base.TWState.VehicleReserve or 0, base.TWState.RivalHold or 0)
		points = points - (rifles + teams < Standing(base) and short or TW.Quota.Held(base))
	end
	-- War squads (Inf.RifleCap past tw_squads_per_base) are anti-tank teams while the general wants an answer to armour.
	local rifleCap = Inf.RifleCap(base)
	local warAT = base.TWState.WarAT and math.max(rifleCap - Standing(base), 0) or 0
	local times = rifles + teams < Standing(base) and 1 or 2 -- the standing army at its price; more only with as much again
	local at = not Inf.Kinds[Inf.KindFor(base)].Swarm and teams < TW.CV.ATSquads:GetInt() + warAT
	local rifle = rifles < rifleCap - warAT
	if at and points >= atPrice * times and Inf.ArmorKnown(base, now) then return "at", atPrice end
	if rifle and points >= price * times then return "rifle", price end
	if rifle then return nil, price * times end
	if at and Inf.ArmorKnown(base, now) then return nil, atPrice * times end
end

--- What Base's short standing army (Inf.Short) keeps from every other spender (Quota.Free): the price of the squad it
--- buys next, and Ready while that squad could be fielded at once (then it is bought first and nothing else is). A squad
--- the soldier cap leaves no room for, or one waiting out the time between squads or for its price, is not fielded at once:
--- the purse past its price is free meanwhile. Nothing is kept while the army is whole or wants no squad.
function Inf.Owed(base)
	if not (base.TWState and Inf.Short(base)) then return 0, false end
	local now = CurTime()
	local role, price = NextBuy(base, Inf.ForBase(base), now)
	if not price then return 0, false end
	local size = role and SquadSize(base, role)
	local ready = role ~= nil and now >= (base.TWState.NextSquad or 0) and not Inf.Preparing()
		and size <= Inf.Room(base)
	return price, ready
end

--- Production: one squad at a time (8 s apart), appended to Squads (NextBuy picks it).
function Inf.Produce(base, squads, now)
	if now < (base.TWState.NextSquad or 0) then return end
	local rifles = Count(squads)
	if Standing(base) > 0 and rifles >= Standing(base) then base.TWState.Deployed = true end
	if not base.TWState.Deployed and rifles < Standing(base) and base.GetForward and Deploy(base, squads, now) then return end
	local role, price = NextBuy(base, squads, now)
	if not role then return end
	local squad = Bring(base, role)
	base.TWState.NextSquad = now + Gap(base, 8)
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
-- Frontier raids grow a side outward from home; on small or broken maps two sides can grow apart and never meet. A side
-- that has known no enemy for PROBE_BLIND s sends its raiders toward the nearest hostile base until contact returns.
Inf.PROBE_BLIND = 30
Inf.MARCHED2 = 600 * 600 -- a march this close to its target has arrived
--- True while any soldier of Base's side has an enemy in front of him. What the side merely remembers does not count: a
--- memory outlives the fight by minutes, and the squads stand about meanwhile.
function Inf.InContact(base)
	for _, squad in ipairs(Inf.ForBase(base)) do
		for _, member in ipairs(squad.Members or {}) do
			if IsValid(member) and IsValid(member.Enemy) then return true end
		end
	end
	return false
end
--- True once State's side has known no enemy (Known false) for PROBE_BLIND s; any known enemy resets the clock.
function Inf.Blind(state, known, now)
	if known then state.BlindSince = nil return false end
	state.BlindSince = state.BlindSince or now
	return now - state.BlindSince >= Inf.PROBE_BLIND
end
--- True when the walking graph joins From and To, or cannot say. A march on a base on another level never arrives.
function Inf.Walkable(from, to)
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Nearest and nav.Comp) then return true end
	local a, b = nav.Nearest(from), nav.Nearest(to)
	return not (a and b) or nav.Comp[a] == nav.Comp[b] or Inf.Bridged ~= nil and Inf.Bridged(nav, a, b) == true -- sv_infantry_pieces.lua
end
--- The hostile base nearest Pos among Bases (Hostile(a, b) decides sides) that can be walked to, or nil.
function Inf.ProbeTarget(base, pos, bases, hostile)
	return (TW.Least(bases, function(other)
		return other ~= base and IsValid(other) and hostile(base, other) and Inf.Walkable(pos, other:GetPos()) and other:GetPos():DistToSqr(pos)
	end))
end
local function GuerrillaHolds(sectors, order, base)
	local cell = order.Sector
	if order.Gen ~= sectors.Gen or not cell or cell > sectors.N then return false end
	if order.Type == "raid" then return sectors.Owner[cell] ~= base and sectors.EnemyAround(cell, base) < sectors.STRONG end
	return sectors.Frontier(cell, base)
end
--- A vehicle is parked when it is not moving and has no order or stands at its order's place (within PARKED_R u):
--- its escort has nothing to screen and may dig (Inf.Dig).
Inf.PARKED_R = 600
function Inf.Parked(unit)
	if unit.Vel and unit.Vel:Length() > 60 then return false end
	local order = unit.Order
	return not (order and order.Pos and unit.Pos) or order.Pos:DistToSqr(unit.Pos) < Inf.PARKED_R * Inf.PARKED_R
end

--- Squad keeps its dig order while that job stands (its fort renews it while it still wants a piece, sv_fort.lua), and
--- with a Reach it takes its side's nearest open dig job within Reach u. A horde digs nothing. True when it digs.
--- A squad holding a place (HOLD_DIG orders, not one held off the stage) digs only works within DIG_NEAR of it.
Inf.DIG_NEAR, Inf.HOLD_DIG = 1200, { garrison = true, hold = true, defend = true }
function Inf.Dig(squad, claimed, reach)
	local fort, why, order = TW.Fort, TW.FortWhy, squad.Order
	if not (fort and fort.DigList and fort.Digs and why and why.PickHold and squad.Pos) then return false end
	local kind = Inf.Kinds and Inf.Kinds[squad.Kind]
	if kind and kind.Swarm then return false end
	local job = order and order.Type == "dig" and order.Dig
	if job and fort.Digs[job.Site] == job and not claimed[job] then
		claimed[job] = true
		if order.Pos:DistToSqr(job.Pos) > 1 then Inf.SetOrder(squad, { Type = "dig", Dig = job, Pos = Vector(job.Pos.x, job.Pos.y, job.Pos.z) }) end
		return true
	end
	if not reach then return false end
	job = why.PickHold(fort.DigList(CurTime()), squad.Base, squad.Pos, claimed)
	if not (job and squad.Pos:DistToSqr(job.Pos) <= reach * reach) then return false end
	claimed[job] = true
	Inf.SetOrder(squad, { Type = "dig", Dig = job, Pos = Vector(job.Pos.x, job.Pos.y, job.Pos.z) })
	return true
end

--- How far Squad goes for a new dig job from where it stands: an escort only while its vehicle is parked (DIG_REACH), a
--- squad holding a place DIG_NEAR, once it is that near the place (one still on its way walks on); nil when it takes none.
function Inf.DigReach(squad)
	local order, fort = squad.Order, TW.Fort
	if squad.Escort then return Inf.Parked(squad.Escort) and fort and fort.DIG_REACH or nil end
	if not (order and Inf.HOLD_DIG[order.Type]) or order.Stage then return nil end
	local there = not (order.Pos and squad.Pos) or order.Pos:DistToSqr(squad.Pos) <= Inf.DIG_NEAR * Inf.DIG_NEAR
	return there and Inf.DIG_NEAR or nil
end

--- Squad (guerrilla Role) digs or mans its side's forts (sv_fort.lua): first a dig job (Inf.Dig), else one finished
--- fort, keeping the one it holds: an anti-tank team any fort, a rifle squad only a hot one (the enemy seen or men
--- lost there). True when busy.
function Inf.HoldFort(squad, role, claimed)
	local fort, why, base, order = TW.Fort, TW.FortWhy, squad.Base, squad.Order
	if not (fort and fort.Holds and why and why.PickHold) then return false end
	if Inf.Dig(squad, claimed, fort.DIG_REACH) then return true end
	local kind = Inf.Kinds and Inf.Kinds[squad.Kind]
	if kind and kind.Swarm then return false end
	local held = order and order.Type == "hold" and order.Fort
	if held and fort.HoldOf[held.Site] == held and held.Done and held.Owner == base and (role == "patrol" or held.Hot) then
		claimed[held] = true
		return true
	end
	local forts = fort.Holds()
	if role ~= "patrol" then
		for k = #forts, 1, -1 do if not forts[k].Hot then table.remove(forts, k) end end
	end
	local pick = why.PickHold(forts, base, squad.Pos, claimed)
	if not pick then return false end
	claimed[pick] = true
	Inf.SetOrder(squad, { Type = "hold", Fort = pick, Pos = Vector(pick.Pos.x, pick.Pos.y, pick.Pos.z) })
	return true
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
	local role, order = squad.Guerrilla, squad.Order
	-- A quiet side (nobody fighting for PROBE_BLIND s) goes to find the enemy: raiders and main squads alike.
	local blind = role ~= "patrol" and Inf.Blind(base.TWState, Inf.InContact(base), CurTime())
	-- A march under way carries on until it arrives: a shot fired elsewhere does not turn it round.
	if order and order.Probe and IsValid(order.Probe) and Inf.Walkable(squad.Pos, order.Pos) and squad.Pos:DistToSqr(order.Pos) > Inf.MARCHED2 then return true end
	if blind then
		local target = order and order.Type == "sweep" and order.Probe
		if not (IsValid(target) and Inf.Walkable(squad.Pos, target:GetPos())) then target = Inf.ProbeTarget(base, squad.Pos, TW.ActiveBases(), TW.BasesHostile) end
		if target then
			if not (order and order.Probe == target) then
				local p = target:GetPos()
				Inf.SetOrder(squad, { Type = "sweep", Probe = target, Pos = Vector(p.x, p.y, p.z) })
			end
			return true
		end
	end
	if role == "main" then return false end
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
	if Inf.HoldFort(squad, role, claimed) then return true end
	if order and order.Type == role and GuerrillaHolds(sectors, order, base) then return true end
	local pick
	if role == "raid" then pick = sectors.PickRaid(base, squad.Pos, claimed) else pick = sectors.PickPatrol(base, squad.Pos, claimed) end
	if not pick then return role == "raid" and Inf.Round(squad, claimed) end
	claimed[pick] = true
	local spot = sectors.Spot[pick]
	Inf.SetOrder(squad, { Type = role, Sector = pick, Gen = sectors.Gen, Pos = Vector(spot.x, spot.y, spot.z) })
	return true
end

--- The quietest cell Walker (a squad or one creature) can walk to from From, and its spot. Late: the cell it set out for
--- and did not reach. Ground it cannot reach is shut to that walker alone, for S.QUIET_S: to its side it is still unseen.
function Inf.QuietWay(walker, base, from, claimed, now, taken, late)
	local sectors, shut = TW.Sectors, walker.TW_Shut
	if not shut or shut.Gen ~= sectors.Gen then
		shut = { Gen = sectors.Gen, Till = {} }
		walker.TW_Shut = shut
	end
	if late then shut.Till[late] = now + sectors.QUIET_S end
	for _ = 1, Inf.WAY_TRIES do
		local cell = sectors.PickQuiet(base, from, claimed, now, taken, shut.Till)
		if not cell then return end
		if Inf.Walkable(from, sectors.Spot[cell]) then return cell, sectors.Spot[cell] end
		shut.Till[cell] = now + sectors.QUIET_S
	end
end

--- Whether Squad is one of the creature squads its side keeps roaming: all of them while it has no attack under way,
--- every second one while it has (sv_events.lua). When the side defends (any other event) they all answer.
function Inf.Roams(squad)
	if not squad.Swarm then return false end
	local event = TW.Events and TW.Events.Live and TW.Events.Live[squad.Base]
	if not event then return true end
	if event.Kind ~= "offensive" then return false end
	local nth = 0
	for _, other in ipairs(Inf.Squads) do
		if other.Swarm and other.Base == squad.Base then nth = nth + 1 end
		if other == squad then return nth % 2 == 0 end
	end
	return false
end

--- Sends Squad on a round: to the ground its side has not looked at for longest (Sectors.PickQuiet), and on to the next as
--- soon as anyone of its side has seen it. A cell not reached in ROUND_S is given up. False: nowhere to go.
Inf.ROUND_S = 180
Inf.WAY_TRIES = 4 -- cells a walker with no way to the quietest one tries at a time
function Inf.Round(squad, claimed)
	local sectors, base, order, now = TW.Sectors, squad.Base, squad.Order, CurTime()
	if not (sectors and sectors.N > 0 and squad.Pos) then return false end
	local late
	if order and order.Round and order.Gen == sectors.Gen and sectors.LookedAt(order.Sector, base) < order.Round
		and sectors.EnemyAround(order.Sector, base) < sectors.STRONG then
		if now - order.Round < Inf.ROUND_S then return true end
		late = order.Sector
	end
	local taken, eyes = {}, sectors.Eyes(base)
	for _, other in ipairs(Inf.Squads) do
		local going = other ~= squad and other.Order
		if going and going.Round and going.Gen == sectors.Gen and sectors.Eyes(other.Base) == eyes then taken[#taken + 1] = going.Sector end
	end
	local pick, spot = Inf.QuietWay(squad, base, squad.Pos, claimed, now, taken, late)
	if not pick then return false end
	claimed[pick] = true
	Inf.SetOrder(squad, { Type = "sweep", Round = now, Sector = pick, Gen = sectors.Gen, Pos = Vector(spot.x, spot.y, spot.z) })
	return true
end

--- A squad with no other job works the frontier (Inf.Guerrilla), else joins the general's focus zone (its objective, else its rally zone), else sweeps to the
--- position the general hunts (At: a hunt objective has no zone entity; live ws69, an AT team stood idle through every
--- hunt), re-aimed when the hunt moves SWEEP_MOVE; none while it holds.
local SWEEP_MOVE2 = 500 * 500
Inf.SALVAGE_DETOUR = 1500
function Inf.AssignSpare(squad, zone, huntPos, claimed)
	if Inf.Roams(squad) and Inf.Round(squad, claimed or {}) then return end
	local wreck = squad.Pos and TW.Drop and TW.Drop.NearWreck and TW.Drop.NearWreck(TW.Drop.Wrecks, squad.Pos, Inf.SALVAGE_DETOUR)
	if wreck then -- a wreck close by: strip it first (sv_drop.lua salvage)
		if not (squad.Order and squad.Order.Wreck == wreck) then Inf.SetOrder(squad, { Type = "sweep", Pos = Vector(wreck.Pos.x, wreck.Pos.y, wreck.Pos.z), Wreck = wreck }) end
		return
	end
	-- A forward post's garrison holds it; a war event (sv_events.lua) sends every other spare squad of the side.
	local marching = TW.Army and TW.Army.Busy(squad) -- a squad on its way for its general is not peeled off to hold
	local post = not marching and TW.Expand and TW.Expand.GarrisonFor(squad)
	-- creatures work no rig and man no gun: they hold a post by roaming the ground (sv_infantry_horde.lua H.Prowl)
	if post and squad.Swarm and Inf.Round(squad, claimed or {}) then return end
	if post then
		if not (squad.Order and squad.Order.Post == post) then Inf.SetOrder(squad, { Type = "garrison", Post = post, Pos = Vector(post.Pos.x, post.Pos.y, post.Pos.z) }) end
		return
	end
	if not marching and TW.Garrison and TW.Garrison.Send and TW.Garrison.Send(squad) then return end -- hold a building (sv_garrison_send.lua)
	local eventPos, eventKind -- (a call after `and` keeps one value, so ask only when the module is loaded)
	if TW.Events then eventPos, eventKind = TW.Events.Directive(squad.Base, squad) end
	if eventPos and not (eventKind == "offensive" and TW.Army and squad.Directive) then -- its general outranks a timed attack
		local order = squad.Order
		if not (order and order.Type == eventKind and order.Pos:DistToSqr(eventPos) < SWEEP_MOVE2) then Inf.SetOrder(squad, { Type = eventKind, Pos = Vector(eventPos.x, eventPos.y, eventPos.z) }) end
		return
	end
	if TW.Army and TW.Army.Follow(squad) then return end -- its general's order (sv_army.lua)
	if Inf.Guerrilla(squad, claimed or {}) then return end
	if not IsValid(zone) then
		if not huntPos then
			if TW.Apply then TW.Apply.Search(squad) end -- nothing from the war: the side's knowledge and purpose (level 4)
			local target = not squad.Order and squad.Pos and TW.ActiveBases and Inf.ProbeTarget(squad.Base, squad.Pos, TW.ActiveBases(), TW.BasesHostile)
			if target then -- still nothing: no squad stands about with no order at all
				local p = target:GetPos()
				Inf.SetOrder(squad, { Type = "sweep", Probe = target, Pos = Vector(p.x, p.y, p.z) })
			end
			return
		end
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
		elseif s.Errand and now < s.Errand then -- until this time it runs an errand that keeps its own order (sv_colony_run.lua)
		elseif (s.StageUntil or 0) > now then Inf.Attach(s, nil) -- marching for the director (sv_stage_watch.lua)
		elseif Inf.Hunt(s, now, s.Role == "at" and TW.CV.ATRange:GetFloat() or 3000) then -- anti-tank teams look as far as they launch
			Inf.Attach(s, nil)
		elseif TW.Combined and TW.Combined.Cover(s, now) then -- an anti-tank team covering against known armour
			Inf.Attach(s, nil)
		elseif s.Tech then Inf.AssignSpare(s, focus, huntAt, claimed) -- it has its own ride (sv_technicals.lua)
		elseif not (TW.Army and TW.Army.Busy(s)) and Inf.Dig(s, claimed, Inf.DigReach(s)) then
			Inf.Attach(s, nil) -- a digging squad digs on; an escort of a parked vehicle lends a hand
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
-- it goes; dozens of them were steady lag on every map. A TW soldier's corpse becomes debris at once (no collisions
-- with vehicles, props or players). Nothing vanishes in view: past CORPSE_TIME s or over MAX_CORPSES it goes once no
-- player or battle cam could see it (TW.SoldierWatched); only far over the cap does the oldest go anyway.
local CORPSE_TIME, MAX_CORPSES = 8, 6
Inf.Corpses = Inf.Corpses or {}
function Inf.SweepCorpses(now)
	local items, watched = Inf.Corpses, TW.SoldierWatched
	local i = 1
	while i <= #items do
		local body = items[i]
		if IsValid(body) and (now - (body.TW_DiedAt or 0) >= CORPSE_TIME or #items > MAX_CORPSES) and not (watched and watched(body:GetPos())) then body:Remove() end
		if IsValid(body) then i = i + 1 else table.remove(items, i) end
	end
	while #items > MAX_CORPSES * 4 do table.remove(items, 1):Remove() end
end
if timer and timer.Create then timer.Create("TW_CorpseSweep", 1, 0, function() Inf.SweepCorpses(CurTime()) end) end
hook.Add("CreateEntityRagdoll", "TW_Corpses", function(owner, ragdoll)
	if not (IsValid(owner) and owner.TW_Squad and IsValid(ragdoll)) then return end
	ragdoll:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	ragdoll.TW_DiedAt = CurTime()
	Inf.Corpses[#Inf.Corpses + 1] = ragdoll
	Inf.SweepCorpses(CurTime())
end)
