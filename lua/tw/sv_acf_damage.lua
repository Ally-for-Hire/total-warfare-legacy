-- The ACF provider's damage rules: the lethal-check patch that lets TW vehicles fire with nobody seated, spawn protection
-- against ACF damage, the mark that scales ACF hits on TW infantry (TW.MarkHeavyHit, sv_factions.lua) and no shove on
-- soldiers. Moved out of sv_factions.lua so the engine names no mod.
TW = TW or {}

-- ACF's "a player must be seated in the contraption" lethal check would stop every NPC vehicle from
-- firing. We wrap ONLY that hook, ONLY for entities TW pasted. Crew rules (all-crew-killed, crewless
-- lethals, parent-chain checks) are left fully intact so NPC vehicles obey the same legality as players.
local LETHAL_HOOK = "ACF_CheckPlayerContraptionLethals"

-- A patch-registry entry (sv_patches.lua) like TW's other outside patches: re-verified by the registry's watch (an ACF
-- Lua refresh puts ACF's hook back), taken off on ShutDown and by tw_compat_patches 0.
if TW.Patches then
	TW.Patches.Register({ Name = "acf_lethal", Watch = true,
		-- a server refreshed from a build before the registry still has that build's wrapper in the slot
		Stale = function(fn) if fn == TW.LethalWrapper then return TW.LethalOriginal end end,
		Get = function() local tbl = hook.GetTable().ACF_PreFireWeapon return tbl and tbl[LETHAL_HOOK] end,
		Set = function(f) hook.Add("ACF_PreFireWeapon", LETHAL_HOOK, f) end,
		Make = function(orig)
			return function(ent, ...)
				if ent.TW_Unit and TW.CV.BypassPlayer:GetBool() then
					local contraption = ent.CFW_GetContraption and ent:CFW_GetContraption()
					if not contraption then return false end
					if contraption.ACF_AllCrewKilled then return false end
					return -- fall through to the remaining ACF hooks / gamemode default
				end
				return orig(ent, ...)
			end
		end })
	hook.Add("InitPostEntity", "TW_WrapLethal", function() TW.Patches.Install("acf_lethal") end)
	if GAMEMODE then TW.Patches.Install("acf_lethal") end -- Lua refresh mid-game
end
if timer and timer.Remove then timer.Remove("TW_WrapLethalWatch") end -- replaced by the registry's watch

-- Spawn protection: a TW vehicle or soldier just spawned inside its own base radius takes no ACF damage (unit.InSafe,
-- TW.SoldierShielded; the engine's EntityTakeDamage hook covers the rest). Bases themselves are always immune.
hook.Add("ACF_PreDamageEntity", "TW_SafeZones", function(ent)
	if ent.TW_Indestructible then return false end

	local unit = ent.TW_Unit
	if unit and TW.CV.SafeZone:GetBool() and unit.InSafe then return false end
	local sq = ent.TW_Squad
	if sq and TW.SoldierShielded(ent, sq.Base, ent:GetPos()) then return false end
end)

-- ACF's squishy damage reaches TakeDamage in the same tick as ACF_OnDamageEntity, so a mark set here picks out exactly ACF's damage.
hook.Add("ACF_OnDamageEntity", "TW_SoldierACFMark", function(ent) TW.MarkHeavyHit(ent) end)

-- ACF's kinetic shove (fragments, rounds) moves nothing on a soldier.
hook.Add("ACF_OnPushEntity", "TW_SoldierNoShove", function(ent)
	if ent.TW_Squad then return false end
end)

--- Whether Ply sits in a war vehicle (an ACF contraption with an engine, gun or turret): friend mode covers a player on
--- foot, never the vehicle they fight in (owner: "enemy vehicle dont shoot at my vehicle"). Looked up once a second.
function TW.InWarVehicle(ply)
	if not (ply.InVehicle and ply:InVehicle()) then return false end
	local now = CurTime()
	if now >= (ply.TW_MountedAt or 0) then
		local veh = ply:GetVehicle()
		local con = IsValid(veh) and TW.Infantry and TW.Infantry.ConOf and TW.Infantry.ConOf(veh)
		local kinds = con and istable(con.entsbyclass) and con.entsbyclass
		ply.TW_Mounted = kinds and (kinds.acf_engine or kinds.acf_gun or kinds.acf_turret) and true or false
		ply.TW_MountedAt = now + 1
	end
	return ply.TW_Mounted
end
