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
Inf.KindOrder = {}
for i, k in ipairs(PB.InfantryKinds) do Inf.KindOrder[i] = k.Id end

-- The ACF SWEP pack (ACF-Team/ACF-3-SWEPs) is optional: with it, anti-armour soldiers of the HL2 NPC engine carry its
-- launchers. Without it infantry carry plain HL2 weapons and AT soldiers fire PB's own guided missile from the HL2 RPG;
-- PB says so once at start.
function Inf.HasSweps()
	return weapons.Get("weapon_acf_bazooka") ~= nil
end

hook.Add("InitPostEntity", "PB_InfantrySwepCheck", function()
	if not Inf.HasSweps() then
		MsgN("[PB] Optional: ACF SWEPs (github.com/ACF-Team/ACF-3-SWEPs) are not installed. Infantry use HL2 weapons; anti-armour soldiers fire PB's guided missile instead of ACF launchers.")
	end
end)

local SQUAD_PRICE = 45
Inf.SlotSpacing = 140

function Inf.All() return Inf.Squads end

function Inf.ForBase(base)
	local out = {}
	for _, s in ipairs(Inf.Squads) do if s.Base == base then out[#out + 1] = s end end
	return out
end

function Inf.NPCCount()
	local n = 0
	for _, s in ipairs(Inf.Squads) do n = n + #s.Members end
	return n
end

--- Every live PB soldier, for targeting/capture: calls Fn(npc, squad).
function Inf.EachMember(fn)
	for _, s in ipairs(Inf.Squads) do
		for _, n in ipairs(s.Members) do fn(n, s) end
	end
end

-- Relationships --------------------------------------------------------------------------------

local function Relate(a, b, hostile)
	if not (IsValid(a) and IsValid(b)) then return end
	local want = hostile and D_HT or D_LI
	a.PB_Rel = a.PB_Rel or {}
	if a.PB_Rel[b] == want then return end
	a.PB_Rel[b] = want
	a:AddEntityRelationship(b, want, 99)
end

-- Sets one soldier's disposition toward every other PB soldier and every player.
local function RelateAll(npc, base)
	Inf.EachMember(function(other, osName)
		if other ~= npc then
			local h = PB.BasesHostile(base, osName.Base)
			Relate(npc, other, h)
			Relate(other, npc, h)
		end
	end)
	for _, p in ipairs(player.GetAll()) do Relate(npc, p, PB.PlayerHostileTo(p, base)) end
end
Inf.RelateAll = RelateAll -- prisoners change sides (sv_infantry_ride.lua Inf.Surrender)

-- Player dispositions change over time (aggro timers, faction joins): refresh cheaply.
PB.Sched.Every("infantry_relations", 1, function()
	local players = player.GetAll()
	if #players == 0 then return end
	for _, s in ipairs(Inf.Squads) do
		for _, p in ipairs(players) do
			local h = PB.PlayerHostileTo(p, s.Base)
			for _, n in ipairs(s.Members) do Relate(n, p, h) end
		end
	end
end)

-- Spawning -------------------------------------------------------------------------------------

function Inf.KindFor(base)
	local k = base.GetInfantryKind and base:GetInfantryKind() or ""
	if Inf.Kinds[k] then return k end
	local idx = 0
	for i, b in ipairs(PB.ActiveBases()) do if b == base then idx = i end end
	return Inf.KindOrder[(idx - 1) % #Inf.KindOrder + 1]
end

--- ACF projectiles and the pack's base entity read the owner's player identity; NPCs have none (dev/docs/SWEPS.md).
function Inf.ShimOwner(npc)
	npc.Nick = function() return "PB Infantry" end
	npc.SteamID = function() return "NPC" end
	npc.SteamID64 = function() return "0" end
	npc.UniqueID = function() return "0" end
end

--- True when infantry use PB's NextBot soldiers (lua/entities/pb_soldier.lua) instead of HL2 engine NPCs.
function Inf.UseBots() return PB.CV.InfantryEngine and PB.CV.InfantryEngine:GetInt() == 1 and scripted_ents.Get("pb_soldier") ~= nil end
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

--- Every launcher an AT soldier carries: the pack's installed launchers (fastest first), else the HL2 RPG prop (PB fires
--- the guided missile). Warm-up spawns each once.
function Inf.ATWeapons()
	if Inf.UseBots() then return { "weapon_rpg" } end -- a NextBot cannot hold a SWEP: PB fires the guided missile
	local l = Inf.HasSweps() and Inf.Launchers and Inf.Launchers()
	return l and #l > 0 and l or { "weapon_rpg" }
end
function Inf.ATWeapon() return Inf.ATWeapons()[1] end

--- Makes a soldier anti-armour: gives him the AT launchers from index From on (the first one may already be his spawn
--- weapon) and holds the first.
function Inf.ArmAT(npc, from)
	local ammo = PB.CV.ATAmmo:GetInt()
	npc.PB_AT, npc.PB_ATAmmo = true, ammo > 0 and ammo or nil
	local l = Inf.ATWeapons()
	for i = from or 1, #l do pcall(npc.Give, npc, l[i]) end
	pcall(npc.SelectWeapon, npc, l[1])
	npc.PB_Range = Inf.WeaponRange("at")
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.PB_Range) end
end

--- An anti-armour soldier out of missiles takes up his squad's first weapon and fights as a rifleman.
function Inf.DisarmAT(npc)
	npc.PB_AT, npc.PB_ATAmmo, npc.PB_WasAT = nil, nil, true -- re-armed at a depot (sv_resupply.lua R.Squad)
	local sq = npc.PB_Squad
	local def = sq and Inf.Kinds[sq.Kind]
	local w = def and def.Weapons[1] or "weapon_smg1"
	pcall(npc.Give, npc, w)
	pcall(npc.SelectWeapon, npc, w)
	npc.PB_Range = Inf.WeaponRange(w)
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.PB_Range) end
end

-- Squad roles: rifle squads, and anti-tank teams (squad.Role "at": pb_at_squad_size soldiers), each bought and capped
-- separately (Inf.Plan). How many carry launchers is Inf.ATCount; spawn arms the first that many.
-- Mixed composition (pb_squad_mixed_at 1; PB.Adapt context "comp:<light|armor>"): one or two AT soldiers in a rifle
-- squad. The general's intel says which vehicles the enemy fields; a squad spawned before anything is known has one and
-- composes once on its first vehicle contact (riflemen take the spare launchers). Scored when the squad is gone, by the
-- vehicle damage and kills it made.
Inf.CompSelect = Inf.CompSelect or PB.Adapt.New({ Decay = 0.95, Floor = 0.15 })
local COMP = { light = { { Key = "2at", Prior = 0.6 }, { Key = "1at", Prior = 0.45 } },
	armor = { { Key = "1at", Prior = 0.55 }, { Key = "2at", Prior = 0.45 } } }
--- How many of Squad's soldiers carry launchers.
function Inf.ATCount(squad)
	if squad.Role == "at" then return PB.CV.ATLaunchers:GetInt() end
	if not PB.CV.MixedAT:GetBool() then return 0 end
	return squad.Comp == "2at" and 2 or 1
end
function Inf.ComposeAT(squad, mix)
	if squad.Comp or not COMP[mix] or squad.Role == "at" or not PB.CV.MixedAT:GetBool() then return end
	squad.Comp, squad.CompCtx, squad.ATDmg, squad.ATKills = Inf.CompSelect:Choose("comp:" .. mix, COMP[mix]) or "1at", mix, 0, 0
	local need = Inf.ATCount(squad)
	for _, n in ipairs(squad.Members) do
		if need <= 0 then break end
		if IsValid(n) and n.PB_AT then need = need - 1 end
	end
	for _, n in ipairs(squad.Members) do
		if need <= 0 then return end
		if IsValid(n) and not n.PB_AT then Inf.ArmAT(n, 1) need = need - 1 end
	end
end
hook.Add("PB_SquadWiped", "PB_InfantryComp", function(squad)
	if not squad.Comp then return end
	local outcome = math.min(1, (squad.ATKills or 0) * 0.5 + (squad.ATDmg or 0) / 2000)
	Inf.CompSelect:Report("comp:" .. squad.CompCtx, squad.Comp, outcome, "sq:" .. squad.Id)
	hook.Run("PB_SquadComp", squad, outcome)
end)

Inf.SOLDIER_FLAGS = bit.bor(256, 512, 8192) -- long visibility, fade corpse, no weapon drop

--- A soldier of Kind with Weapon at Pos in squad SquadName, created but not spawned (squad spawns and the warm-up).
function Inf.BuildSoldier(kind, weapon, pos, squadName)
	local def = Inf.Kinds[kind]
	local bot = Inf.UseBots()
	local npc = ents.Create(bot and "pb_soldier" or def.Class)
	if not IsValid(npc) then return end
	npc:SetPos(pos)
	npc:SetKeyValue("squadname", squadName)
	npc:SetKeyValue("spawnflags", tostring(Inf.SOLDIER_FLAGS))
	for k, val in pairs(def.KeyValues or {}) do npc:SetKeyValue(k, val) end
	npc:SetKeyValue("additionalequipment", weapon)
	if bot then npc.PBModel, npc.PBHealth, npc.PBWeapon = (BOT_MODELS[kind] or BOT_MODELS.combine)(), def.Health, weapon end
	Inf.ShimOwner(npc)
	return npc
end

local function SpawnSoldier(squad, kind, pos, slot)
	local def = Inf.Kinds[kind]
	local weapon = def.Weapons[(slot - 1) % #def.Weapons + 1]
	local atValue = slot <= Inf.ATCount(squad)
	-- With the ACF SWEP pack the soldier carries the real launchers; without it the HL2 RPG is only the prop and PB
	-- fires the guided missile (sv_infantry_missile.lua).
	if atValue then weapon = Inf.ATWeapon() end
	local done = PB.Sched.Span("inf.create")
	local npc = Inf.BuildSoldier(kind, weapon, pos, squad.Name)
	done()
	if not npc then return end
	npc:SetAngles(Angle(0, math.Rand(0, 360), 0))
	done = PB.Sched.Span("inf.spawn")
	npc:Spawn()
	npc:Activate()
	done()
	if atValue then Inf.ArmAT(npc, 2) end
	npc:SetHealth(def.Health)
	npc:SetMaxHealth(def.Health)
	npc:SetCurrentWeaponProficiency(Inf.Proficiency(squad.Base:GetDifficulty(), squad.Kills)) -- sv_infantry_ride.lua
	npc:SetColor(squad.Base:GetColorObj())
	npc.PB_Squad = squad
	npc.PB_ShieldUntil = CurTime() + PB.CV.SafeZoneTime:GetFloat() -- spawn protection (PB.SoldierShielded)
	npc.PB_Base = squad.Base
	npc.PB_Range = Inf.WeaponRange(npc.PB_AT and "at" or weapon)
	if npc.SetMaxLookDistance then npc:SetMaxLookDistance(npc.PB_Range) end
	npc:SetNWBool("PB_Inf", true) -- clients cap this soldier's client-side corpse (pb_soldier.lua, client block)
	npc:CallOnRemove("PB_Squad", function(e) Inf.OnMemberGone(e) end)
	return npc
end

-- Warm-up (the engine's first-spawn cost per NPC kind, paid once at map start) lives in sv_infantry_warmup.lua.

--- Spawns a squad of Role ("rifle", default, or "at": an anti-tank team) next to a base (or at At), of Count soldiers
--- (default: the role's squad size). Returns the squad or nil.
local SQUAD_RINGS = { 90, 40 }
function Inf.SpawnSquad(base, at, role, count)
	if PB.Sched.JobRunning("inf_warmup") then return end -- finishes or fails on its own; never blocks forever
	role = role == "at" and "at" or "rifle"
	local size = count or (role == "at" and PB.CV.ATSquadSize:GetInt() or PB.CV.SquadSize:GetInt())
	if Inf.NPCCount() + size > Inf.NPCCap() then return end -- governor-scaled cap plus the war squads

	Inf.NextId = Inf.NextId + 1
	local squad = { Id = Inf.NextId, Base = base, Members = {}, Name = "pb_squad_" .. Inf.NextId, Kind = Inf.KindFor(base),
		Order = nil, Escort = nil, NextThink = 0, Spawned = CurTime(), Role = role }
	local intel = PB.Intel and PB.Intel.For and PB.Intel.For(base)
	Inf.ComposeAT(squad, intel and PB.ATAim.ThreatMix(intel:Threats(CurTime()))) -- nil mix: compose on first contact

	-- In front of the base; where that is walled in (a room), around the walkable node nearest the base.
	local centers = { at or base:GetPos() + base:GetForward() * 220 }
	local near = not at and PB.Nav.Ready and PB.Nav.Nearest(base:GetPos())
	if near then centers[2] = PB.Nav.Pos[near] end
	local hull = { mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 72), mask = MASK_NPCSOLID }
	local spots = PB.NetCheck.SquadSpots(centers, size, SQUAD_RINGS, function(x, y, z)
		hull.start, hull.endpos = Vector(x, y, z + 40), Vector(x, y, z - 200)
		local tr = util.TraceHull(hull)
		return tr.Hit and not tr.StartSolid and tr.HitPos or nil
	end)
	for i, p in ipairs(spots) do
		local npc = SpawnSoldier(squad, squad.Kind, p + Vector(0, 0, 2), i)
		if npc then squad.Members[#squad.Members + 1] = npc end
	end
	if #squad.Members == 0 then return end
	squad.Officer = squad.Members[1] -- leads the squad: killing it breaks the squad (Inf.Break)
	squad.Officer.PB_Officer = true
	if squad.Officer.SetColor then squad.Officer:SetColor(Color(255, 225, 150)) end -- a warm tint players can pick out
	squad.Size, squad.Price = #squad.Members, role == "at" and PB.CV.ATSquadPrice:GetFloat() or SQUAD_PRICE

	Inf.Squads[#Inf.Squads + 1] = squad
	local done = PB.Sched.Span("inf.relate")
	for _, n in ipairs(squad.Members) do RelateAll(n, base) end
	done()
	hook.Run("PB_SquadSpawned", squad)
	return squad
end

function Inf.OnMemberGone(npc)
	local squad = npc.PB_Squad
	if not squad then return end
	for i = #squad.Members, 1, -1 do
		if squad.Members[i] == npc or not IsValid(squad.Members[i]) then table.remove(squad.Members, i) end
	end
	if #squad.Members == 0 then
		for i = #Inf.Squads, 1, -1 do if Inf.Squads[i] == squad then table.remove(Inf.Squads, i) end end
		if squad.Escort then squad.Escort.Squad = nil end
		hook.Run("PB_SquadWiped", squad)
	end
end

function Inf.RemoveSquad(squad)
	for i = #squad.Members, 1, -1 do
		local n = squad.Members[i]
		if IsValid(n) then n:Remove() end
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
	if squad.EscortPly and PB.Escort then PB.Escort.Release(squad, "its officer fell") end
	if squad.Escort then Inf.Attach(squad, nil) end
	local home = IsValid(squad.Base) and squad.Base:GetPos() or squad.Pos
	squad.BrokenUntil = nil
	if home then Inf.SetOrder(squad, { Type = "retreat", Pos = Vector(home.x, home.y, home.z) }) end
	squad.BrokenUntil = now + Inf.BROKEN_FOR
end
if hook and hook.Add then
	hook.Add("PB_NPCKilled", "PB_Officer", function(npc)
		local squad = npc.PB_Officer and npc.PB_Squad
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
	return (squad.Price or SQUAD_PRICE) / math.max(squad.Size or PB.CV.SquadSize:GetInt(), 1)
end

--- The PB squad an entity fights for: a soldier, or what a soldier owns (its weapon, rocket or missile); else nil.
function Inf.SquadOf(ent)
	if not IsValid(ent) then return nil end
	if ent.PB_Squad then return ent.PB_Squad end
	if ent.PB_ATM and ent.PB_ATM.Squad then return ent.PB_ATM.Squad end -- a squad's guided missile
	local owner = ent.GetOwner and ent:GetOwner()
	return IsValid(owner) and owner.PB_Squad or nil
end

--- True when Base knows of an enemy vehicle: its general's intel, else a hostile vehicle among the anti-armour targets.
local ArmorProbe = {}
function Inf.ArmorKnown(base, now)
	local intel = PB.Intel and PB.Intel.For and PB.Intel.For(base)
	if intel and PB.ATAim.ThreatMix(intel:Threats(now)) then return true end
	if not (Inf.ATTargets and Inf.ATHostile) then return false end
	ArmorProbe.Base = base
	for _, t in ipairs(Inf.ATTargets(now)) do if Inf.ATHostile(ArmorProbe, t) then return true end end
	return false
end

-- Infantry war: a base that can field no vehicle here (every type struck or immobile, or pb_max_units 0) turns each
-- vehicle slot it cannot fill into WAR_SQUADS_PER_SLOT rifle squads, up to WAR_MAX_SQUADS, and the soldier cap grows by
-- those squads (governor-scaled). Three soldiers cost the server far less than one vehicle.
Inf.WAR_SQUADS_PER_SLOT, Inf.WAR_MAX_SQUADS, Inf.WAR_DEFAULT_UNITS = 2, 8, 4

--- Vehicle slots a base cannot fill: its fair share of the global cap (pb_max_units 0: of WAR_DEFAULT_UNITS), bounded
--- by its own cap, minus what it fields; 0 while it has a usable roster.
function Inf.WarSlots(starved, own, global, nb, baseMax)
	if not starved then return 0 end
	if global <= 0 then global = Inf.WAR_DEFAULT_UNITS end
	local share = math.min(math.max(1, math.ceil(global / math.max(nb or 1, 1))), baseMax or math.huge)
	return math.max(0, share - own)
end

--- Rifle squads Base keeps alive: pb_squads_per_base plus its war squads plus one per carrier with no squad
--- (PBState.EmptyCarriers, counted each plan), never past WAR_MAX_SQUADS (0 stays 0).
local function SquadsPerBase() return PB.Gov and PB.Gov.SquadsPerBase and PB.Gov.SquadsPerBase() or PB.CV.SquadsPerBase:GetInt() end
function Inf.RifleCap(base)
	local cap = SquadsPerBase()
	if cap <= 0 then return 0 end
	local st = base.PBState
	local free, empty = st and st.FreeSlots or 0, st and st.EmptyCarriers or 0
	return math.max(cap, math.min(Inf.WAR_MAX_SQUADS, cap + free * Inf.WAR_SQUADS_PER_SLOT + empty))
end

--- How many of Units are carriers (Inf.CARRIER_PULL roles) fielded with no squad.
function Inf.EmptyCarriers(units)
	local n = 0
	for _, u in ipairs(units) do
		if u.Alive and u.Activated and not u.Squad and Inf.CARRIER_PULL[u.Role] then n = n + 1 end
	end
	return n
end

--- Live soldier cap: the governor-scaled pb_max_npcs plus every base's war squads at the same scale.
function Inf.NPCCap()
	local gov = PB.Gov
	local cap = gov and gov.MaxNPCs() or PB.CV.MaxNPCs:GetInt()
	local per, size, extra = math.max(SquadsPerBase(), 0), PB.CV.SquadSize:GetInt(), 0
	for _, b in ipairs(PB.ActiveBases()) do extra = extra + (Inf.RifleCap(b) - per) * size end
	return cap + math.floor(extra * (gov and gov.Scale or 1) + 0.5)
end

--- Production: one squad at a time (8 s apart), appended to Squads. Anti-tank teams first, while the base knows of
--- enemy vehicles and can pay twice their price; then rifle squads, each up to its own cap.
function Inf.Produce(base, squads, now)
	if now < (base.PBState.NextSquad or 0) then return end
	local rifles, teams = 0, 0
	for _, s in ipairs(squads) do -- prisoners carry their captor's base (Inf.Surrender) but fill none of its slots
		if s.Captive then elseif s.Role == "at" then teams = teams + 1 else rifles = rifles + 1 end
	end
	local atPrice, points = PB.CV.ATSquadPrice:GetFloat(), base:GetPoints()
	-- War squads (Inf.RifleCap past pb_squads_per_base) are anti-tank teams while the general wants an answer to armour.
	local rifleCap = Inf.RifleCap(base)
	local warAT = base.PBState.WarAT and rifleCap - math.max(SquadsPerBase(), 0) or 0
	local role, price
	if teams < PB.CV.ATSquads:GetInt() + warAT and points >= atPrice * 2 and Inf.ArmorKnown(base, now) then
		role, price = "at", atPrice
	elseif rifles < rifleCap - warAT and points >= SQUAD_PRICE * 2 then
		role, price = "rifle", SQUAD_PRICE
	end
	if not role then return end
	local s = Inf.SpawnSquad(base, nil, role)
	base.PBState.NextSquad = now + 8
	if s then
		base:SetPoints(base:GetPoints() - price)
		squads[#squads + 1] = s
	end
end

-- Escort priority: MBTs first, then the most powerful. One reused list (the commander plans every few seconds).
local Needy = {}
local function EscortFirst(a, b)
	local am, bm = a.Role == "MBT" and 1 or 0, b.Role == "MBT" and 1 or 0
	if am ~= bm then return am > bm end
	return (a.Power or 1) > (b.Power or 1)
end
--- The base's vehicles that want an escort and have none, best first. The list is reused: read it before the next call.
function Inf.EscortNeeds(units)
	for i = #Needy, 1, -1 do Needy[i] = nil end
	for _, u in ipairs(units) do
		if u.Activated and u.Alive and not u.Squad and not (u.Order and u.Order.Type == "retreat") then Needy[#Needy + 1] = u end
	end
	table.sort(Needy, EscortFirst)
	return Needy
end

--- A squad with no other job joins the general's focus zone (its objective, else its rally zone), else sweeps to the
--- position the general hunts (At: a hunt objective has no zone entity; live ws69, an AT team stood idle through every
--- hunt), re-aimed when the hunt moves SWEEP_MOVE; none while it holds.
local SWEEP_MOVE2 = 500 * 500
Inf.SALVAGE_DETOUR = 1500
function Inf.AssignSpare(s, z, at)
	local w = s.Pos and PB.Drop and PB.Drop.NearWreck and PB.Drop.NearWreck(PB.Drop.Wrecks, s.Pos, Inf.SALVAGE_DETOUR)
	if w then -- a wreck close by: strip it first (sv_drop.lua salvage)
		if not (s.Order and s.Order.Wreck == w) then Inf.SetOrder(s, { Type = "sweep", Pos = Vector(w.Pos.x, w.Pos.y, w.Pos.z), Wreck = w }) end
		return
	end
	if not IsValid(z) then
		if not at then return end
		local o = s.Order
		if o and o.Type == "sweep" and (o.Pos.x - at.x) ^ 2 + (o.Pos.y - at.y) ^ 2 < SWEEP_MOVE2 then return end
		Inf.SetOrder(s, { Type = "sweep", Pos = Vector(at.x, at.y, at.z) })
		return
	end
	if not (s.Order and s.Order.Zone == z) then Inf.SetOrder(s, { Type = "capture", Zone = z, Pos = z:GetPos() }) end
end

--- Every squad's job, in order: a player it escorts, a lone hostile vehicle nearby to hunt, the nearest vehicle that
--- wants an escort (within 6000 u; Needy is used up), else a spare squad's zone order. An escort ESCORT_LEASH u behind
--- its vehicle lets go (LostEscort) and does not take that vehicle back while it is still out of the leash.
Inf.ESCORT_LEASH = 4000
-- Carriers pull escorts from further away (squared-distance factor): soldiers ride them (sv_infantry_ride.lua).
Inf.CARRIER_PULL = { Transport = 0.25, IFV = 0.4 }
local LEASH2 = Inf.ESCORT_LEASH * Inf.ESCORT_LEASH
function Inf.AssignEscorts(base, squads, needy, focus, now, huntAt)
	for _, s in ipairs(squads) do
		if s.Escort and (not s.Escort.Alive or (s.Escort.Order and s.Escort.Order.Type == "retreat")) then Inf.Attach(s, nil) end
		local e = s.Escort
		if e and s.Pos and e.Pos and s.Pos:DistToSqr(e.Pos) > LEASH2 then
			Inf.Attach(s, nil)
			s.LostEscort = e
		end
		if s.EscortPly then -- escorting a player (sv_escort.lua): no other job until that ends
		elseif s.Bailed then -- a crew out of its wreck runs home (sv_infantry_ride.lua bail-out)
		elseif Inf.Hunt(s, now, s.Role == "at" and PB.CV.ATRange:GetFloat() or 3000) then -- anti-tank teams look as far as they launch
			Inf.Attach(s, nil)
		elseif not s.Escort then
			local pos = s.Pos or base:GetPos()
			local best, bestI, bestD = nil, nil, math.huge
			local lost = s.LostEscort
			if lost and not lost.Alive then s.LostEscort, lost = nil, nil end
			for i, u in ipairs(needy) do
				local d = u.Pos:DistToSqr(pos)
				local w = d * (Inf.CARRIER_PULL[u.Role] or 1)
				if w < bestD and d < 6000 * 6000 and not (u == lost and d > LEASH2) then best, bestI, bestD = u, i, w end
			end
			if best then
				table.remove(needy, bestI)
				Inf.Attach(s, best)
			else
				Inf.AssignSpare(s, focus, huntAt)
			end
		end
	end
end

--- Called by the commander each plan: buys squads, then gives every squad its job (Focus: the general's zone, or nil; HuntAt: the position of a hunt objective, or nil).
function Inf.Plan(base, units, focus, huntAt)
	if not PB.CV.Infantry:GetBool() then return end
	local squads, now = Inf.ForBase(base), CurTime()
	base.PBState.EmptyCarriers = Inf.EmptyCarriers(units)
	local done = PB.Sched.Span("inf.produce")
	Inf.Produce(base, squads, now)
	done()
	done = PB.Sched.Span("inf.assign")
	Inf.AssignEscorts(base, squads, Inf.EscortNeeds(units), focus, now, huntAt)
	done()
end

-- Base-keyed state goes with the base (PB_BaseRemoved, fired by pb_base OnRemove): weak keys do not free a removed
-- entity that other tables still name, and a dead base's pinner table held whole dead vehicles (pb_debug_mem: 2 MB,
-- 953 dead-entity keys after wars).
hook.Add("PB_BaseRemoved", "PB_Infantry", function(base)
	for _, s in ipairs(Inf.ForBase(base)) do Inf.RemoveSquad(s) end
	if Inf.Pinners then Inf.Pinners[base] = nil end
end)

-- Corpses -------------------------------------------------------------------------------------
-- A server-side ragdoll per dead soldier is a full multi-bone physics object that keeps colliding with everything until
-- it fades; dozens of them were steady lag on every map. A PB soldier's corpse becomes debris at once (no collisions
-- with vehicles, props or players), lasts CORPSE_TIME s, and at most MAX_CORPSES exist (oldest go first).
local CORPSE_TIME, MAX_CORPSES = 8, 6
Inf.Corpses = Inf.Corpses or {}
hook.Add("CreateEntityRagdoll", "PB_Corpses", function(owner, rag)
	if not (IsValid(owner) and owner.PB_Squad and IsValid(rag)) then return end
	rag:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local items = Inf.Corpses
	for i = #items, 1, -1 do if not IsValid(items[i]) then table.remove(items, i) end end
	items[#items + 1] = rag
	while #items > MAX_CORPSES do
		local old = table.remove(items, 1)
		if IsValid(old) then old:Remove() end
	end
	SafeRemoveEntityDelayed(rag, CORPSE_TIME)
end)
