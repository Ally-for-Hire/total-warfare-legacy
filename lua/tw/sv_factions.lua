-- Factions: base registry, hostility rules, and player faction membership
-- hooks that let ownerless NPC vehicles work (fire without a seated player, safe zones, seat lock).

TW.Bases = TW.Bases or {}   -- [base entity] = true
local Bases = TW.Bases

function TW.RegisterBase(base)
	Bases[base] = true
	TW.Wake()
end
function TW.UnregisterBase(base) Bases[base] = nil end

function TW.ActiveBases()
	local out = {}
	for base in pairs(Bases) do
		if IsValid(base) then out[#out + 1] = base else Bases[base] = nil end
	end
	return out
end

function TW.FindBaseByID(id)
	for base in pairs(Bases) do
		if IsValid(base) and base:GetPersistID() == id then return base end
	end
end

--- Two bases are hostile unless they are the same base or share a nonzero alliance number.
function TW.BasesHostile(baseA, baseB)
	if baseA == baseB then return false end
	if not (IsValid(baseA) and IsValid(baseB)) then return false end
	local allianceA, allianceB = baseA:GetAlliance(), baseB:GetAlliance()
	return allianceA == 0 or allianceA ~= allianceB
end

--- The base a player fights for, if any (TW.Join).
function TW.PlayerBase(ply)
	local id = ply.TW_FactionID
	if not id or id == "" then return end
	return TW.FindBaseByID(id)
end

--- Ply fights for Base from now on; nil: for nobody.
function TW.Join(ply, base) ply.TW_FactionID = base and base:GetPersistID() or nil end

--- The players fighting for Base (TW.PlayerBase).
function TW.SidePlayers(base)
	local out = {}
	for _, ply in ipairs(player.GetHumans()) do if TW.PlayerBase(ply) == base then out[#out + 1] = ply end end
	return out
end

--- Tells every player fighting for Base (TW.NotifyPlayer, sv_net.lua).
function TW.NotifySide(base, text, col)
	for _, ply in ipairs(TW.SidePlayers(base)) do TW.NotifyPlayer(ply, text, col) end
end

-- Allied bases share one "side": provoking one provokes its allies.
function TW.SideKey(base)
	local alliance = base:GetAlliance()
	return alliance ~= 0 and ("a" .. alliance) or base:GetPersistID()
end

--- Whether Ply, no ally of Base's side, has attacked it and is not yet forgiven: such a player is no friend, on foot too.
function TW.Attacked(ply, base)
	if not (base and ply.TW_Aggro and TW.AggroLeft(ply, base) > 0) then return false end
	local mine = TW.PlayerBase(ply)
	return not mine or TW.BasesHostile(mine, base)
end

local IgnoreCV -- ai_ignoreplayers, looked up until the engine has it
--- True when no NPC may target Ply: players are friends (tw_player_friend), GMod's "Ignore Players" (ai_ignoreplayers 1)
--- or the player's notarget flag.
function TW.IgnoresPlayer(ply, base)
	if TW.CV.PlayerFriend and TW.CV.PlayerFriend:GetBool() and not (TW.InWarVehicle and TW.InWarVehicle(ply)) and not TW.Attacked(ply, base) then return true end
	IgnoreCV = IgnoreCV or (GetConVar and GetConVar("ai_ignoreplayers"))
	if IgnoreCV and IgnoreCV:GetBool() then return true end
	if ply.GetObserverMode and ply:GetObserverMode() ~= (OBS_MODE_NONE or 0) then return true end -- a watcher (sv_watch.lua) or spectator
	return FL_NOTARGET ~= nil and ply.IsFlagSet ~= nil and ply:IsFlagSet(FL_NOTARGET)
end

function TW.PlayerHostileTo(ply, base)
	if not IsValid(ply) or not ply:Alive() or TW.IgnoresPlayer(ply, base) then return false end
	local mine = TW.PlayerBase(ply)
	if mine and TW.BasesHostile(mine, base) then return true end
	if not mine and TW.CV.HuntPlayers and TW.CV.HuntPlayers:GetBool() then return true end -- no side: fair game for all
	-- Otherwise friendly, unless this player provoked Base's side recently (even its own members).
	local aggro = ply.TW_Aggro
	local aggroEntry = aggro and aggro[TW.SideKey(base)]
	return aggroEntry ~= nil and CurTime() < aggroEntry.Until
end

--- True when Ent is a friend of Base: a TW vehicle part or soldier of a side not at war with it, or a player it is not
--- hostile to. Anything else (props, the world, nothing) is not. Fire vetoes for vehicles and soldiers use this.
function TW.Friendly(ent, base)
	if not IsValid(ent) then return false end
	local side = ent.TW_Unit and ent.TW_Unit.Base or ent.TW_Squad and ent.TW_Squad.Base
	if side then return not TW.BasesHostile(side, base) end
	return ent:IsPlayer() and not TW.PlayerHostileTo(ent, base)
end

--- Seconds left on a player's hostility toward Base's side (0 = friendly).
function TW.AggroLeft(ply, base)
	local aggroEntry = ply.TW_Aggro and ply.TW_Aggro[TW.SideKey(base)]
	return aggroEntry and math.max(0, aggroEntry.Until - CurTime()) or 0
end

--- A player attacked (Killed = false) or killed (true) something belonging to Base.
--- Hostility lasts AGGRO_STEP_S per kill (at least one step for any attack), capped. Repeat offenders: a
--- provocation within REPEAT_S of the last hostility ending starts one step higher than that one did (Repeat), so
--- waiting out the timer and attacking again escalates instead of resetting; REPEAT_S friendly forgets it.
local REPEAT_S, AGGRO_STEP_S, AGGRO_MAX_S = 600, 60, 300
function TW.Provoke(ply, base, killed)
	if not (IsValid(ply) and ply:IsPlayer() and IsValid(base)) then return end
	ply.TW_Aggro = ply.TW_Aggro or {}
	local key, now = TW.SideKey(base), CurTime()
	local aggroEntry = ply.TW_Aggro[key]
	if not aggroEntry or now >= aggroEntry.Until then
		local repeats = (aggroEntry and now - aggroEntry.Until < REPEAT_S) and (aggroEntry.Repeat or 0) + 1 or 0
		aggroEntry = { Kills = 0, Until = now, Repeat = repeats }
		ply.TW_Aggro[key] = aggroEntry
	end
	if killed then aggroEntry.Kills = aggroEntry.Kills + 1 end
	local steps = math.max(aggroEntry.Kills, 1) + aggroEntry.Repeat
	local len = math.min(steps * AGGRO_STEP_S, AGGRO_MAX_S)
	aggroEntry.Until = math.max(aggroEntry.Until, now + len)
	aggroEntry.Base = base
end

-- Who owns a TW thing (vehicle part or soldier)?
local function TWOwner(ent)
	if not IsValid(ent) then return end
	if ent.TW_Unit then return ent.TW_Unit.Base end
	if ent.TW_Squad then return ent.TW_Squad.Base end
	if ent.TW_IsBase then return ent end
end
TW.TWOwner = TWOwner

local function PlayerFrom(attacker)
	if not IsValid(attacker) then return end
	if attacker:IsPlayer() then return attacker end
	if attacker:IsVehicle() and IsValid(attacker:GetDriver()) then return attacker:GetDriver() end
	-- Player-owned guns/props (shells report the gun or its owner).
	local owner = attacker.CPPIGetOwner and attacker:CPPIGetOwner() or (attacker.GetOwner and attacker:GetOwner())
	if IsValid(owner) and owner:IsPlayer() and not attacker.TW_Unit then return owner end
end

--- The player a hit on TW counts against, or nil: the player, the driver of the vehicle, or the owner of the gun, prop
--- or contraption that hit (seated, chip-driven or left alone: what a player owns fights on their account). Builds
--- inserted into a side are TW units and never reach here.
function TW.DamageCredit(attacker, inflictor)
	return PlayerFrom(attacker) or PlayerFrom(inflictor)
end
local DamageCredit = TW.DamageCredit

hook.Add("EntityTakeDamage", "TW_Aggro", function(target, dmg)
	local base = TWOwner(target)
	if not base then return end
	-- TW vehicles are owner-less (world-owned); fire from TW vehicles or soldiers never provokes a faction against a player.
	local inflictor = dmg:GetInflictor()
	if IsValid(inflictor) and (inflictor.TW_Unit or inflictor.TW_Squad) then return end
	local ply = DamageCredit(dmg:GetAttacker(), inflictor)
	if ply and not (target.TW_Unit and target.TW_Unit.InSafe) then
		TW.Provoke(ply, base, false)
		if target.TW_Unit then target.TW_Unit.LastPly, target.TW_Unit.LastBy, target.TW_Unit.LastByBase = ply, "p" .. ply:UserID(), nil end
	end
end)

-- Soldiers killing each other stay out of the game's kill feed, which a war would flood (the gamemode's OnNPCKilled sends
-- it, and a value returned here stops that). A player's kill goes the way any NPC's death does, so the feed and other
-- addons hear of it. TW's own listeners hear every death as TW_NPCKilled.
hook.Add("OnNPCKilled", "TW_QuietDeath", function(npc, attacker, inflictor)
	if not npc.TW_Squad then return end
	if npc:GetClass() ~= "tw_soldier" then hook.Run("TW_NPCKilled", npc, attacker, inflictor) end -- that one tells it himself
	if not DamageCredit(attacker, inflictor) then return true end
end)

hook.Remove("OnNPCKilled", "TW_Aggro")
hook.Add("TW_NPCKilled", "TW_Aggro", function(npc, attacker, inflictor)
	local base = TWOwner(npc)
	local ply = base and DamageCredit(attacker, inflictor)
	if ply then TW.Provoke(ply, base, true) end
end)

-- A vehicle's death provokes its base against the player who hit it last (hits are named in TW_Attribution).
hook.Add("TW_UnitDied", "TW_Aggro", function(unit)
	local ply = unit.LastPly
	if IsValid(ply) and unit.LastBy == "p" .. ply:UserID() and IsValid(unit.Base) then TW.Provoke(ply, unit.Base, true) end
end)
-- Aggro deliberately persists through the player's death.

--- True when a position is inside a base's safe radius.
function TW.InSafeZone(base, pos)
	if not IsValid(base) then return false end
	local radius = base:GetExclusion()
	return base:GetPos():DistToSqr(pos) < radius * radius
end

--- True while a soldier has spawn protection: inside its own base radius and within safe_zone_time of spawning.
function TW.SoldierShielded(ent, base, pos)
	return TW.CV.SafeZone:GetBool() and CurTime() < (ent and ent.TW_ShieldUntil or 0) and TW.InSafeZone(base, pos)
end

function TW.InAnySafeZone(pos)
	for base in pairs(Bases) do
		if IsValid(base) and TW.InSafeZone(base, pos) then return base end
	end
end

-- Soldiers have the same spawn protection as vehicles (engine damage too: bullets, blasts).
hook.Add("EntityTakeDamage", "TW_SafeZoneSoldiers", function(ent)
	local sq = ent.TW_Squad
	if sq and TW.SoldierShielded(ent, sq.Base, ent:GetPos()) then return true end
end)

-- Heavy weapons from a vehicle provider mark a soldier they hit (TW.MarkHeavyHit, called in the same tick as the damage), and
-- those hits are scaled by tw_soldier_vehicle_damage. Bullets one TW soldier puts into another are scaled by
-- tw_infantry_damage; other damage is left alone.
function TW.MarkHeavyHit(ent)
	if ent.TW_Squad then ent.TW_HeavyTick = engine.TickCount() end
end
-- Hits push a living soldier nowhere (blasts and fragments threw NextBots across the map); a killing blow keeps a
-- push of at most FLING_MAX for the corpse.
-- The side a hit came from: a soldier, a vehicle part (TW_Unit) or a squad missile (TW_ATM); nil for anything else.
local function SourceSide(e)
	if not IsValid(e) then return end
	if e.TW_ATM then return e.TW_ATM.Squad and e.TW_ATM.Squad.Base end
	return TWOwner(e)
end
local FLING_MAX = 3000
hook.Add("EntityTakeDamage", "TW_SoldierDamage", function(ent, dmg)
	if not ent.TW_Squad then return end
	-- Friendly veto (vision: units never kill their own side): no hit from a side that is not hostile to the victim's,
	-- whatever carried it (stray rounds, an MG burst past its aim point, a blast).
	local by = SourceSide(dmg:GetAttacker()) or SourceSide(dmg:GetInflictor())
	if IsValid(by) and ent ~= dmg:GetAttacker() and not TW.BasesHostile(by, ent.TW_Squad.Base) then return true end
	-- Vehicles and squads of a side form up and travel together: its own tracks do not kill its soldiers.
	if dmg:IsDamageType(DMG_CRUSH) then
		local by = TWOwner(dmg:GetInflictor()) or TWOwner(dmg:GetAttacker())
		local unit = IsValid(dmg:GetInflictor()) and dmg:GetInflictor().TW_Unit or IsValid(dmg:GetAttacker()) and dmg:GetAttacker().TW_Unit
		if TW.NetCheck.FriendlyCrush(true, unit ~= nil and by ~= nil, by ~= nil and TW.BasesHostile(by, ent.TW_Squad.Base)) then return true end
	end
	if ent.TW_HeavyTick and ent.TW_HeavyTick == engine.TickCount() then
		ent.TW_HeavyTick = nil
		dmg:ScaleDamage(TW.CV.SoldierVehicleDamage:GetFloat())
	elseif dmg:IsBulletDamage() then
		local attacker = dmg:GetAttacker()
		if IsValid(attacker) and attacker.TW_Squad then dmg:ScaleDamage(TW.CV.InfantryDamage:GetFloat()) end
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
-- The same veto for a player who joined a side (TW Menu): TW fire from that side or its allies never hurts him (for example
-- players on Combine were hit by Combine units). Fire from other players is the game's own setting.
hook.Add("EntityTakeDamage", "TW_PlayerFriendly", function(ent, dmg)
	if not ent:IsPlayer() then return end
	local by = SourceSide(dmg:GetAttacker()) or SourceSide(dmg:GetInflictor())
	if not IsValid(by) then return end
	if TW.CV.PlayerFriend and TW.CV.PlayerFriend:GetBool() and not (TW.InWarVehicle and TW.InWarVehicle(ent)) and not TW.Attacked(ent, by) then return true end -- everyone's friend (tw_player_friend)
	local side = TW.PlayerBase(ent)
	if IsValid(side) and not TW.BasesHostile(by, side) then return true end
end)
-- Players may not take the wheel of an NPC vehicle (it would hand the AIO controller to them).
hook.Add("CanPlayerEnterVehicle", "TW_LockSeats", function(ply, veh)
	local unit = veh.TW_Unit
	if not unit then return end
	-- The owner of a vehicle given to the AI (sv_insert.lua) takes the wheel: the AI lets go at once.
	if unit.Inserted and unit.Owner == ply and TW.Insert then TW.Insert.Release(unit, "you took the wheel") return end
	return false
end)

-- Hammer/physgun protection for live NPC vehicles (admins can still remove via the menu).
hook.Add("PhysgunPickup", "TW_NoPickup", function(ply, ent)
	if ent.TW_Unit and not ply:IsAdmin() then return false end
end)
hook.Add("PhysgunDrop", "TW_Settle", function(ply, ent)
	if ent.TW_Squad and TW.Infantry and TW.Infantry.Settle then TW.Infantry.Settle(ent) end
end)

-- The rest of the sandbox's hands stay off TW's war for non-admins too: no toolgun (weld, rope, no-collide, remover,
-- colour, ...), no context-menu properties, no gravity gun, no physgun unfreeze (parts a builder froze stay frozen on purpose).
-- Covers vehicle parts (TW_Unit), soldiers (TW_Squad), bases, zones and structures.
local TW_CLASSES = { tw_base = true, tw_soldier = true, tw_missile = true, tw_structure = true }
function TW.IsWarEntity(ent)
	return IsValid(ent) and (ent.TW_Unit ~= nil or ent.TW_Squad ~= nil or TW_CLASSES[ent:GetClass()] == true) or false
end
local function Hands(ply, ent) if TW.IsWarEntity(ent) and not (IsValid(ply) and ply:IsAdmin()) then return false end end
hook.Add("CanTool", "TW_NoTool", function(ply, tr, tool) if tool ~= "total_warfare" then return Hands(ply, tr and tr.Entity) end end) -- TW's own asks for itself
hook.Add("CanProperty", "TW_NoProperty", function(ply, _, ent) return Hands(ply, ent) end)
hook.Add("GravGunPickupAllowed", "TW_NoGravGun", Hands)
hook.Add("GravGunPunt", "TW_NoGravPunt", Hands)
hook.Add("CanPlayerUnfreeze", "TW_NoUnfreeze", Hands)

--- The duplicator's factory for TW's entity classes (GMod's duplicator and AdvDupe2 both call a registered class's
--- factory). A dupe file is player-supplied data: a base or zone in one is created only for a player who may create one
--- from the menu ("edit"), and soldiers and missiles (made by TW alone) never. TW does not rely on the duplicator's own
--- AdminOnly check.
local PASTABLE = { tw_base = true }
function TW.PasteWarEntity(ply, data)
	if not PASTABLE[data.Class] or (IsValid(ply) and not TW.Allowed(ply, "edit")) then return nil end
	return duplicator.GenericDuplicatorFunction(ply, data)
end
if duplicator and duplicator.RegisterEntityClass then
	for class in pairs(TW_CLASSES) do duplicator.RegisterEntityClass(class, TW.PasteWarEntity, "Data") end
end
