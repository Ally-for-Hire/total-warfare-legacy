-- TW NPC Bases - loader.
-- Persistent ACF NPC bases that fight over the map's territory with AIO-controlled ACF vehicles.
-- Load order matters: config -> server systems -> client UI. Safe to Lua-refresh.

TW = TW or {}
TW.Version = "0.1.0"

local function Shared(name)
	if SERVER then AddCSLuaFile("tw/" .. name) end
	include("tw/" .. name)
end

local function Server(name)
	if SERVER then include("tw/" .. name) end
end

local function Client(name)
	if SERVER then AddCSLuaFile("tw/" .. name) else include("tw/" .. name) end
end

-- Dev tools (lua/tw/dev, never shipped): the server loads them only with tw_dev 1 at boot or data/tw_bases/dev.txt;
-- a client loads its part when the server sent it.
local DevCV = CreateConVar("tw_dev", "0", FCVAR_ARCHIVE, "Load TW's developer tools (live test channel, profiling) at the next map load.")
local function Dev()
	return file.Exists("tw/dev/sv_live.lua", "LUA") and (DevCV:GetBool() or file.Exists("tw_bases/dev.txt", "DATA"))
end
local function DevServer(name)
	if SERVER and Dev() then include("tw/dev/" .. name) end
end
local function DevClient(name)
	if SERVER then
		if Dev() then AddCSLuaFile("tw/dev/" .. name) end
	elseif file.Exists("tw/dev/" .. name, "LUA") then
		include("tw/dev/" .. name)
	end
end
local function DevShared(name)
	DevClient(name)
	DevServer(name)
end

Shared("sh_config.lua")
Shared("sh_debuglog.lua")
Shared("sh_arch.lua") -- creature archetypes on the soldier body
Shared("sh_doctrine.lua") -- doctrines: how a faction fights, read by every system
Shared("sh_factions.lua") -- faction data (shipped factions name providers by string; resolved when asked)

Server("sv_patches.lua")
Server("sv_migrate.lua") -- before anything reads data/tw_bases: carries the old PB data over once
Server("sv_providers.lua") -- before every provider file
Server("sv_acf_compat.lua")
Server("sv_acf_provider.lua")
Server("sv_acf_clans.lua") -- OPFOR and BLUFOR, armed from bundled packs (only fielded with ACF installed)
Server("sv_tick.lua")
Server("sv_governor.lua")
Server("sv_adapt.lua")
Server("sv_brain.lua")
Server("sv_factions.lua")
Server("sv_acf_damage.lua") -- the ACF provider's damage rules (after sv_factions.lua: it calls TW.MarkHeavyHit)
Server("sv_graph.lua")
Server("sv_field.lua")
Server("sv_nav.lua")
Server("sv_vnav.lua")
Server("sv_route.lua")
Server("sv_acf_guards.lua")
Server("sv_sectors.lua")
Server("sv_regions.lua")
Server("sv_packs.lua")
Server("sv_dupecodec.lua")
Server("sv_paste.lua")
Server("sv_paste_constraints.lua")
Server("sv_chips.lua")
Server("sv_arsenal.lua") -- chassis designs (ARSENAL.md): V.Decode edits a design's copy of its chassis
Server("sv_vehicles.lua")
-- The procedural vehicle generator (dev/docs/VEHICLE_GEN.md): style, fit, mounts, plates, armour slabs, look, chassis;
-- the foundry (sv_foundry.lua) builds each faction's own vehicles with it.
for _, name in ipairs({ "sv_style.lua", "sv_mount.lua", "sv_layout.lua", "sv_plates.lua", "sv_slabs.lua", "sv_look.lua", "sv_kit.lua", "sv_chassis.lua" }) do
	Server(name)
end
Shared("sh_marks.lua") -- markings: the server finds them, the client draws them (cl_marks.lua)
Server("sv_foundry.lua") -- each faction's generated vehicles, in its own style, in the vehicle library
Server("sv_foreign.lua") -- NPCs and NextBots that are not TW's, for the grid
Server("sv_grid.lua")
Server("sv_carry.lua")
Server("sv_ground.lua")
Server("sv_unit.lua")
Server("sv_unit_spawn.lua") -- sv_unit_*.lua: Unit methods, right after sv_unit.lua (spawn sets Units.K.DRIVE_TEST for stall)
Server("sv_unit_rescue.lua")
Server("sv_unit_render.lua")
Server("sv_unit_sense.lua")
Server("sv_unit_drive.lua")
Server("sv_unit_route.lua")
Server("sv_unit_tactics.lua")
Server("sv_unit_health.lua")
Server("sv_unit_stall.lua")
Server("sv_insert.lua")
Server("sv_escort.lua")
Server("sv_infantry.lua")
Server("sv_medic.lua") -- squad medics heal (after sv_infantry.lua)
Server("sv_infection.lua") -- the horde grows from its victims (after sv_infantry.lua)
Server("sv_infantry_warmup.lua")
Server("sv_infantry_brain.lua")
Server("sv_infantry_ride.lua")
Server("sv_infantry_aim.lua")
Server("sv_infantry_targets.lua")
Server("sv_infantry_cover.lua")
Server("sv_infantry_swep.lua")
Server("sv_infantry_missile.lua")
Server("sv_infantry_at.lua")
Server("sv_faction_files.lua") -- saves and loads faction files (after the providers: files name them)
Server("sv_soldier_provider.lua") -- registers the soldier engine as a provider
Server("sv_caps.lua") -- what an unknown mod's unit can be made to do (found by looking, never by knowing the mod)
Server("sv_spawnmenu_provider.lua") -- any NPC pack in the spawn menu's list
Server("sv_world.lua")
Server("sv_general.lua")
Server("sv_general_think.lua") -- the general's think phases, right after sv_general.lua (they extend TW.General.Meta)
Server("sv_quota.lua") -- before sv_intel and sv_commander: both read TW.Quota
Server("sv_intel.lua")
Server("sv_commander.lua")
Server("sv_ledger.lua") -- the equipment ledger: results, prices, ranking (before sv_legion.lua, which prices through it)
Server("sv_acf_ledger.lua") -- vehicles and squads feed the ledger
Server("sv_trials.lua") -- fair trial schedules and evidence-weighted rankings
Server("sv_carrier.lua") -- carries units that cannot move (the legion loads it)
Server("sv_legion.lua") -- after sv_commander.lua: the commander calls it each plan
Server("sv_farfight.lua") -- after sv_legion.lua: far legion units are markers, resolved by measured strength
Server("sv_watch.lua") -- the spectator view: tw_watch
Server("sv_expand.lua") -- resource sites and forward posts: sides expand across the map
Server("sv_events.lua") -- war events: counter-attacks, offensives, last stands
Server("sv_emplace.lua") -- manned machine-gun nests and mortar pits at forward posts
Server("sv_supply.lua") -- supply runs: a post's stock walks home and can be cut
Server("sv_persist.lua")
Server("sv_netcheck.lua")
Server("sv_acf_netcheck.lua") -- the ACF provider's problems, facts and error text (after sv_netcheck.lua)
Server("sv_net.lua")
Server("sv_banter.lua")
Server("sv_ambience.lua")
Server("sv_war.lua")
Server("sv_war_place.lua") -- after sv_war.lua: where a war goes
Server("sv_campaign.lua") -- the war across map sessions
Server("sv_contract.lua") -- after sv_campaign.lua: contract targets for players
Server("sv_assault.lua") -- announced assaults (the general's main body launched at a region)
Server("sv_drop.lua") -- after sv_strike.lua, sv_campaign.lua and sv_assault.lua: a supply crate in each assaulted region
Server("sv_problems.lua") -- after sv_war.lua: the problem list and its fixes
Server("sv_resupply.lua")
Server("sv_strike.lua")
Server("sv_fort.lua")
Server("sv_grief.lua")
Server("sv_debug.lua")
Server("sv_debug_cmd.lua")
Server("sv_debug_overlay.lua")
DevServer("sv_ad2.lua")
DevServer("sv_paste_prof.lua")
DevServer("sv_debug_dev.lua")
DevServer("sv_live.lua")
DevServer("sv_live_cmd.lua")
DevServer("sv_live_anim.lua")
DevServer("sv_arena.lua")

Client("cl_style.lua")
Client("cl_territory.lua")
Client("cl_hud.lua")
Client("cl_ambience.lua")
Client("cl_warmap.lua")
Client("cl_menu.lua")
Client("cl_debug.lua")
Client("cl_marks.lua")
Client("cl_plate_debris.lua") -- a killed armour plate falls as itself, not the error model
DevClient("cl_live.lua")
