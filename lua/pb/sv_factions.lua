-- Factions: base registry, hostility rules, player faction membership, and the ACF integration
-- hooks that let ownerless NPC vehicles work (fire without a seated player, safe zones, seat lock).

PB.Bases = PB.Bases or {}   -- [base entity] = true
local Bases = PB.Bases

function PB.RegisterBase(base) Bases[base] = true end
function PB.UnregisterBase(base) Bases[base] = nil end

function PB.ActiveBases()
	local out = {}
	for base in pairs(Bases) do
		if IsValid(base) then out[#out + 1] = base else Bases[base] = nil end
	end
	return out
end

function PB.FindBaseByID(id)
	for base in pairs(Bases) do
		if IsValid(base) and base:GetPersistID() == id then return base end
	end
end

--- Two bases are hostile unless they are the same base or share a nonzero alliance number.
function PB.BasesHostile(baseA, baseB)
	if baseA == baseB then return false end
	if not (IsValid(baseA) and IsValid(baseB)) then return false end
	local allianceA, allianceB = baseA:GetAlliance(), baseB:GetAlliance()
	return allianceA == 0 or allianceA ~= allianceB
end

--- The base a player fights for, if any (joined via the PB Menu).
function PB.PlayerBase(ply)
	local id = ply.PB_FactionID
	if not id or id == "" then return end
	return PB.FindBaseByID(id)
end

--- The players fighting for Base (PB.PlayerBase).
function PB.SidePlayers(base)
	local out = {}
	for _, ply in ipairs(player.GetHumans()) do if PB.PlayerBase(ply) == base then out[#out + 1] = ply end end
	return out
end

--- Tells every player fighting for Base (PB.NotifyPlayer, sv_net.lua).
function PB.NotifySide(base, text, col)
	for _, ply in ipairs(PB.SidePlayers(base)) do PB.NotifyPlayer(ply, text, col) end
end

-- Allied bases share one "side": provoking one provokes its allies.
function PB.SideKey(base)
	local alliance = base:GetAlliance()
	return alliance ~= 0 and ("a" .. alliance) or base:GetPersistID()
end

local IgnoreCV -- ai_ignoreplayers, looked up until the engine has it
--- True when no NPC may target Ply: GMod's "Ignore Players" (ai_ignoreplayers 1) or the player's notarget flag.
function PB.IgnoresPlayer(ply)
	IgnoreCV = IgnoreCV or (GetConVar and GetConVar("ai_ignoreplayers"))
	if IgnoreCV and IgnoreCV:GetBool() then return true end
	return FL_NOTARGET ~= nil and ply.IsFlagSet ~= nil and ply:IsFlagSet(FL_NOTARGET)
end

function PB.PlayerHostileTo(ply, base)
	if not IsValid(ply) or not ply:Alive() or PB.IgnoresPlayer(ply) then return false end
	local mine = PB.PlayerBase(ply)
	if mine and PB.BasesHostile(mine, base) then return true end
	if not mine and PB.CV.PlayersHostile:GetBool() then return true end
	-- Otherwise friendly, unless this player provoked Base's side recently (even its own members).
	local aggro = ply.PB_Aggro
	local aggroEntry = aggro and aggro[PB.SideKey(base)]
	return aggroEntry ~= nil and CurTime() < aggroEntry.Until
end

--- True when Ent is a friend of Base: a PB vehicle part or soldier of a side not at war with it, or a player it is not
--- hostile to. Anything else (props, the world, nothing) is not. Fire vetoes for vehicles and soldiers use this.
function PB.Friendly(ent, base)
	if not IsValid(ent) then return false end
	local side = ent.PB_Unit and ent.PB_Unit.Base or ent.PB_Squad and ent.PB_Squad.Base
	if side then return not PB.BasesHostile(side, base) end
	return ent:IsPlayer() and not PB.PlayerHostileTo(ent, base)
end

--- Seconds left on a player's hostility toward Base's side (0 = friendly).
function PB.AggroLeft(ply, base)
	local aggroEntry = ply.PB_Aggro and ply.PB_Aggro[PB.SideKey(base)]
	return aggroEntry and math.max(0, aggroEntry.Until - CurTime()) or 0
end

--- A player attacked (Killed = false) or killed (true) something belonging to Base.
--- Hostility lasts aggro_minutes_per_kill per kill (at least one step for any attack), capped. Repeat offenders: a
--- provocation within REPEAT_S of the last hostility ending starts one step higher than that one did (Repeat), so
--- waiting out the timer and attacking again escalates instead of resetting; REPEAT_S friendly forgets it.
local REPEAT_S = 600
function PB.Provoke(ply, base, killed)
	if not (IsValid(ply) and ply:IsPlayer() and IsValid(base)) then return end
	ply.PB_Aggro = ply.PB_Aggro or {}
	local key, now = PB.SideKey(base), CurTime()
	local aggroEntry = ply.PB_Aggro[key]
	if not aggroEntry or now >= aggroEntry.Until then
		local repeats = (aggroEntry and now - aggroEntry.Until < REPEAT_S) and (aggroEntry.Repeat or 0) + 1 or 0
		aggroEntry = { Kills = 0, Until = now, Repeat = repeats }
		ply.PB_Aggro[key] = aggroEntry
	end
	local was = aggroEntry.Until > now
	if killed then aggroEntry.Kills = aggroEntry.Kills + 1 end
	local steps = math.max(aggroEntry.Kills, 1) + aggroEntry.Repeat
	local len = math.min(steps * PB.CV.AggroMinutes:GetFloat(), PB.CV.AggroMax:GetFloat()) * 60
	aggroEntry.Until = math.max(aggroEntry.Until, now + len)
	aggroEntry.Base = base
	PB.SendAggro(ply)
	-- Said only to a player who opted into faction intel (pb_hud_intel): how a faction treats you is its own business.
	if PB.NotifyPlayer and (not was or killed) and ply.GetInfoNum and ply:GetInfoNum("pb_hud_intel", 0) ~= 0 then
		PB.NotifyPlayer(ply, string.format("%s now treats you as an enemy for %d:%02d", base:GetFactionName(),
			math.floor((aggroEntry.Until - now) / 60), math.floor((aggroEntry.Until - now) % 60)), Color(255, 90, 70))
	end
end

--- Tells a player which factions are hostile to them and until when (HUD countdown, cl_hud.lua). Sent on change only.
function PB.SendAggro(ply)
	if not (net and PB.Net and PB.Net.Aggro and IsValid(ply)) then return end
	local now, items = CurTime(), {}
	for _, aggroEntry in pairs(ply.PB_Aggro or {}) do
		if aggroEntry.Until > now and IsValid(aggroEntry.Base) and #items < 7 then items[#items + 1] = aggroEntry end
	end
	net.Start(PB.Net.Aggro)
	net.WriteUInt(#items, 3)
	for _, aggroEntry in ipairs(items) do
		net.WriteUInt(aggroEntry.Base:EntIndex(), MAX_EDICT_BITS)
		net.WriteFloat(aggroEntry.Until)
	end
	net.Send(ply)
end

-- Who owns a PB thing (vehicle part or soldier)?
local function PBOwner(ent)
	if not IsValid(ent) then return end
	if ent.PB_Unit then return ent.PB_Unit.Base end
	if ent.PB_Squad then return ent.PB_Squad.Base end
	if ent.PB_IsBase then return ent end
end
PB.PBOwner = PBOwner

local function PlayerFrom(attacker)
	if not IsValid(attacker) then return end
	if attacker:IsPlayer() then return attacker end
	if attacker:IsVehicle() and IsValid(attacker:GetDriver()) then return attacker:GetDriver() end
	-- Player-owned guns/props (ACF shells report the gun or its owner).
	local owner = attacker.CPPIGetOwner and attacker:CPPIGetOwner() or (attacker.GetOwner and attacker:GetOwner())
	if IsValid(owner) and owner:IsPlayer() and not attacker.PB_Unit then return owner end
end

local function ConOf(ent)
	local ok, contraption = pcall(ent.CFW_GetContraption, ent)
	return ok and contraption or nil
end

-- Ent belongs to a contraption Ply is not seated in: one of their AI- or chip-driven contraptions.
local function Unmanned(ent, ply)
	if not IsValid(ent) or ent == ply or not ent.CFW_GetContraption or ent:IsWeapon() then return false end
	local contraption = ConOf(ent)
	if not contraption then return false end
	local veh = ply:InVehicle() and ply:GetVehicle() or nil
	return not (IsValid(veh) and veh.CFW_GetContraption and ConOf(veh) == contraption)
end

--- The player a hit on PB counts against, or nil. A player's unmanned contraption fights on its own account: its hits
--- never provoke a faction against its owner.
function PB.DamageCredit(attacker, inflictor)
	local ply = PlayerFrom(attacker) or PlayerFrom(inflictor)
	if not ply or Unmanned(inflictor, ply) or Unmanned(attacker, ply) then return end
	return ply
end
local DamageCredit = PB.DamageCredit

hook.Add("EntityTakeDamage", "PB_Aggro", function(target, dmg)
	local base = PBOwner(target)
	if not base then return end
	-- PB vehicles are owner-less (world-owned); fire from PB vehicles or soldiers never provokes a faction against a player.
	local inflictor = dmg:GetInflictor()
	if IsValid(inflictor) and (inflictor.PB_Unit or inflictor.PB_Squad) then return end
	local ply = DamageCredit(dmg:GetAttacker(), inflictor)
	if ply and not (target.PB_Unit and target.PB_Unit.InSafe) then
		PB.Provoke(ply, base, false)
		if target.PB_Unit then target.PB_Unit.LastPly, target.PB_Unit.LastBy, target.PB_Unit.LastByBase = ply, "p" .. ply:UserID(), nil end
	end
end)

-- PB soldier deaths stay out of the game's kill feed (the gamemode's OnNPCKilled sends it): PB's listeners hear
-- PB_NPCKilled instead, and returning a value here stops the gamemode's own handler. Other NPCs are untouched.
hook.Add("OnNPCKilled", "PB_QuietDeath", function(npc, attacker, inflictor)
	if not npc.PB_Squad then return end
	hook.Run("PB_NPCKilled", npc, attacker, inflictor)
	return true
end)

hook.Remove("OnNPCKilled", "PB_Aggro")
hook.Add("PB_NPCKilled", "PB_Aggro", function(npc, attacker, inflictor)
	local base = PBOwner(npc)
	local ply = base and DamageCredit(attacker, inflictor)
	if ply then PB.Provoke(ply, base, true) end
end)

-- A vehicle's death provokes its base against the player who hit it last (ACF hits are named in PB_Attribution).
hook.Add("PB_UnitDied", "PB_Aggro", function(unit)
	local ply = unit.LastPly
	if IsValid(ply) and unit.LastBy == "p" .. ply:UserID() and IsValid(unit.Base) then PB.Provoke(ply, unit.Base, true) end
end)
-- Aggro deliberately persists through the player's death.

--- True when a position is inside a base's safe radius.
function PB.InSafeZone(base, pos)
	if not IsValid(base) then return false end
	local radius = base:GetExclusion()
	return base:GetPos():DistToSqr(pos) < radius * radius
end

--- True while a soldier has spawn protection: inside its own base radius and within safe_zone_time of spawning.
function PB.SoldierShielded(ent, base, pos)
	return PB.CV.SafeZone:GetBool() and CurTime() < (ent and ent.PB_ShieldUntil or 0) and PB.InSafeZone(base, pos)
end

function PB.InAnySafeZone(pos)
	for base in pairs(Bases) do
		if IsValid(base) and PB.InSafeZone(base, pos) then return base end
	end
end

-- ACF integration --------------------------------------------------------------------------------

-- ACF's "a player must be seated in the contraption" lethal check would stop every NPC vehicle from
-- firing. We wrap ONLY that hook, ONLY for entities PB pasted. Crew rules (all-crew-killed, crewless
-- lethals, parent-chain checks) are left fully intact so NPC vehicles obey the same legality as players.
local LETHAL_HOOK = "ACF_CheckPlayerContraptionLethals"

-- A patch-registry entry (sv_patches.lua) like PB's other outside patches: re-verified by the registry's watch (an ACF
-- Lua refresh puts ACF's hook back), taken off on ShutDown and by pb_compat_patches 0.
if PB.Patches then
	PB.Patches.Register({ Name = "acf_lethal", Watch = true,
		-- a server refreshed from a build before the registry still has that build's wrapper in the slot
		Stale = function(fn) if fn == PB.LethalWrapper then return PB.LethalOriginal end end,
		Get = function() local tbl = hook.GetTable().ACF_PreFireWeapon return tbl and tbl[LETHAL_HOOK] end,
		Set = function(f) hook.Add("ACF_PreFireWeapon", LETHAL_HOOK, f) end,
		Make = function(orig)
			return function(ent, ...)
				if ent.PB_Unit and PB.CV.BypassPlayer:GetBool() then
					local contraption = ent.CFW_GetContraption and ent:CFW_GetContraption()
					if not contraption then return false end
					if contraption.ACF_AllCrewKilled then return false end
					return -- fall through to the remaining ACF hooks / gamemode default
				end
				return orig(ent, ...)
			end
		end })
	hook.Add("InitPostEntity", "PB_WrapLethal", function() PB.Patches.Install("acf_lethal") end)
	if GAMEMODE then PB.Patches.Install("acf_lethal") end -- Lua refresh mid-game
end
if timer and timer.Remove then timer.Remove("PB_WrapLethalWatch") end -- replaced by the registry's watch

-- Spawn protection: a PB vehicle or soldier just spawned inside its own base radius takes no ACF damage (unit.InSafe,
-- PB.SoldierShielded). Bases themselves are always immune.
hook.Add("ACF_PreDamageEntity", "PB_SafeZones", function(ent)
	if ent.PB_Indestructible then return false end

	local unit = ent.PB_Unit
	if unit and PB.CV.SafeZone:GetBool() and unit.InSafe then return false end
	local sq = ent.PB_Squad
	if sq and PB.SoldierShielded(ent, sq.Base, ent:GetPos()) then return false end
end)

-- Soldiers have the same spawn protection as vehicles (engine damage too: bullets, blasts).
hook.Add("EntityTakeDamage", "PB_SafeZoneSoldiers", function(ent)
	local sq = ent.PB_Squad
	if sq and PB.SoldierShielded(ent, sq.Base, ent:GetPos()) then return true end
end)

-- ACF hits on PB infantry are scaled by pb_soldier_acf_damage. ACF's squishy damage applies them through TakeDamage in
-- the same tick as ACF_OnDamageEntity, so a tick mark set there picks out exactly ACF's damage. Bullets one PB soldier
-- puts into another are scaled by pb_infantry_damage; other damage is left alone.
hook.Add("ACF_OnDamageEntity", "PB_SoldierACFMark", function(ent)
	if ent.PB_Squad then ent.PB_ACFTick = engine.TickCount() end
end)
-- Hits push a living soldier nowhere (ACF blasts and fragments threw NextBots across the map); a killing blow keeps a
-- push of at most FLING_MAX for the corpse.
local FLING_MAX = 3000
hook.Add("EntityTakeDamage", "PB_SoldierDamage", function(ent, dmg)
	if not ent.PB_Squad then return end
	-- Vehicles and squads of a side form up and travel together: its own tracks do not kill its soldiers.
	if dmg:IsDamageType(DMG_CRUSH) then
		local by = PBOwner(dmg:GetInflictor()) or PBOwner(dmg:GetAttacker())
		local unit = IsValid(dmg:GetInflictor()) and dmg:GetInflictor().PB_Unit or IsValid(dmg:GetAttacker()) and dmg:GetAttacker().PB_Unit
		if PB.NetCheck.FriendlyCrush(true, unit ~= nil and by ~= nil, by ~= nil and PB.BasesHostile(by, ent.PB_Squad.Base)) then return true end
	end
	if ent.PB_ACFTick and ent.PB_ACFTick == engine.TickCount() then
		ent.PB_ACFTick = nil
		dmg:ScaleDamage(PB.CV.SoldierACFDamage:GetFloat())
	elseif dmg:IsBulletDamage() then
		local attacker = dmg:GetAttacker()
		if IsValid(attacker) and attacker.PB_Squad then dmg:ScaleDamage(PB.CV.InfantryDamage:GetFloat()) end
	end
	if dmg:GetDamage() < ent:Health() then
		dmg:SetDamageForce(vector_origin)
	else
		local force = dmg:GetDamageForce()
		if force:LengthSqr() > FLING_MAX * FLING_MAX then
			force:Normalize() force:Mul(FLING_MAX) dmg:SetDamageForce(force)
		end
	end
end)
-- ACF's kinetic shove (fragments, rounds) moves nothing on a soldier.
hook.Add("ACF_OnPushEntity", "PB_SoldierNoShove", function(ent)
	if ent.PB_Squad then return false end
end)

-- Players may not take the wheel of an NPC vehicle (it would hand the AIO controller to them).
hook.Add("CanPlayerEnterVehicle", "PB_LockSeats", function(ply, veh)
	local unit = veh.PB_Unit
	if not unit then return end
	-- The owner of a vehicle given to the AI (sv_insert.lua) takes the wheel: the AI lets go at once.
	if unit.Inserted and unit.Owner == ply and PB.Insert then PB.Insert.Release(unit, "you took the wheel") return end
	return false
end)

-- Hammer/physgun protection for live NPC vehicles (admins can still remove via the menu).
hook.Add("PhysgunPickup", "PB_NoPickup", function(ply, ent)
	if ent.PB_Unit and not ply:IsAdmin() then return false end
end)

-- The rest of the sandbox's hands stay off PB's war for non-admins too: no toolgun (weld, rope, no-collide, remover,
-- colour, ...), no context-menu properties, no gravity gun, no physgun unfreeze (a dormant vehicle is frozen on purpose).
-- Covers vehicle parts (PB_Unit), soldiers (PB_Squad), bases and zones.
local PB_CLASSES = { pb_base = true, pb_zone = true, pb_soldier = true, pb_missile = true }
function PB.IsWarEntity(ent)
	return IsValid(ent) and (ent.PB_Unit ~= nil or ent.PB_Squad ~= nil or PB_CLASSES[ent:GetClass()] == true) or false
end
local function Hands(ply, ent) if PB.IsWarEntity(ent) and not (IsValid(ply) and ply:IsAdmin()) then return false end end
hook.Add("CanTool", "PB_NoTool", function(ply, tr) return Hands(ply, tr and tr.Entity) end)
hook.Add("CanProperty", "PB_NoProperty", function(ply, _, ent) return Hands(ply, ent) end)
hook.Add("GravGunPickupAllowed", "PB_NoGravGun", Hands)
hook.Add("GravGunPunt", "PB_NoGravPunt", Hands)
hook.Add("CanPlayerUnfreeze", "PB_NoUnfreeze", Hands)

--- The duplicator's factory for PB's entity classes (GMod's duplicator and AdvDupe2 both call a registered class's
--- factory). A dupe file is player-supplied data: a base or zone in one is created only for a player who may create one
--- from the menu ("edit"), and soldiers and missiles (made by PB alone) never. PB does not rely on the duplicator's own
--- AdminOnly check.
local PASTABLE = { pb_base = true, pb_zone = true }
function PB.PasteWarEntity(ply, data)
	if not PASTABLE[data.Class] or (IsValid(ply) and not PB.Allowed(ply, "edit")) then return nil end
	return duplicator.GenericDuplicatorFunction(ply, data)
end
if duplicator and duplicator.RegisterEntityClass then
	for class in pairs(PB_CLASSES) do duplicator.RegisterEntityClass(class, PB.PasteWarEntity, "Data") end
end
