-- Total Warfare - loader.
-- AI factions that fight over a map's territory with infantry and ACF vehicles, and leave the map with a history.
-- Load order matters: config -> server systems -> client UI. Safe to Lua-refresh.

TW = TW or {}
TW.Version = "0.4.2"

-- Saving this file runs it again in a live game. GMod already re-runs each saved file on its own, so a re-run includes
-- only files not loaded yet: including all of them again rebuilt the vehicle library and froze the game for seconds.
-- Sending a client file again costs as much as running one, so each is sent once too.
-- A game running from before a list was kept (TW.CV set, no list) counts as already loaded or sent.
local Refresh, Seed = TW.CV ~= nil, TW.CV ~= nil and TW.Loaded == nil
local SeedSent = TW.CV ~= nil and TW.Sent == nil
TW.Loaded, TW.Sent = TW.Loaded or {}, TW.Sent or {}
local Started, New = SysTime(), 0
local function Load(path)
	if TW.Loaded[path] then return end
	TW.Loaded[path] = true
	if Seed then return end
	New = New + 1
	include(path)
end

local function Send(path)
	if TW.Sent[path] then return end
	TW.Sent[path] = true
	if not SeedSent then AddCSLuaFile(path) end
end

local function Shared(name)
	if SERVER then Send("tw/" .. name) end
	Load("tw/" .. name)
end

local function Server(name)
	if SERVER then Load("tw/" .. name) end
end

local function Client(name)
	if SERVER then Send("tw/" .. name) else Load("tw/" .. name) end
end

-- Dev tools (lua/tw/dev, never shipped): the server loads them only with tw_dev 1 at boot or data/tw_bases/dev.txt;
-- a client loads its part when the server sent it.
local DevCV = CreateConVar("tw_dev", "0", FCVAR_ARCHIVE, "Load TW's developer tools (live test channel, profiling) at the next map load.")
local IsDev -- asked once: a file lookup searches every mounted addon
local function Dev()
	if IsDev == nil then
		IsDev = file.Exists("tw/dev/sv_live.lua", "LUA") and (DevCV:GetBool() or file.Exists("tw_bases/dev.txt", "DATA"))
	end
	return IsDev
end
local function DevServer(name)
	if SERVER and Dev() then Load("tw/dev/" .. name) end
end
local function DevClient(name)
	if SERVER then
		if Dev() then Send("tw/dev/" .. name) end
	elseif not TW.Loaded["tw/dev/" .. name] and file.Exists("tw/dev/" .. name, "LUA") then
		Load("tw/dev/" .. name)
	end
end
local function DevShared(name)
	DevClient(name)
	DevServer(name)
end

Shared("sh_config.lua")
Shared("sh_broad.lua")
Shared("sh_debuglog.lua")
Shared("sh_arch.lua") -- creature archetypes on the soldier body
Shared("sh_doctrine.lua") -- doctrines: how a faction fights, read by every system
Shared("sh_factions.lua") -- faction data (shipped factions name providers by string; resolved when asked)
Shared("sh_memory.lua") -- battlefield memory: names, text, validation, the network snapshot (pure)

Shared("sh_nemesis.lua") -- commanders: ranks, scars, grudges, temper and lore (pure)
Shared("sh_atlas.lua") -- the atlas: a map's places read from its shape (pure)

Server("sv_patches.lua")
Server("sv_migrate.lua") -- before anything reads data/tw_bases: carries the old PB data over once
Server("sv_providers.lua") -- before every provider file
Server("sv_acf_compat.lua")
Server("sv_acf_provider.lua")
Server("sv_acf_clans.lua") -- OPFOR and BLUFOR, armed from bundled packs (only fielded with ACF installed)
Server("sv_tick.lua")
Server("sv_speed.lua") -- tw_speed: the war sped up, lowered by itself when the machine cannot keep up
Server("sv_cascade.lua") -- cause and effect: queued, budgeted, logged; idle when nothing happens
Server("sv_governor.lua")
Server("sv_truth.lua") -- the truth, level 1: what the engine gives every pillar, as plain numbers (dev/FOUNDATIONS.md)
Server("sv_know.lua") -- what TW knows, level 2: cells, observers, rows, profile, sides, chronicle, budget
Server("sv_know_players.lua") -- what each side knows of the players (level 6 Minds)
Server("sv_rules.lua") -- the rules, level 3: what each pillar decides from what TW knows
Server("sv_place.lua") -- place value by time: the only thing a side's generals write, and the scale bodies weigh it on
Server("sv_abstract.lua") -- unseen rows resolved as outcomes from the same numbers; also the generals' forecast
Server("sv_apply.lua") -- the world does, level 4: the rules applied where the game already does each job
Server("sv_adapt.lua")
Server("sv_brain.lua")
Server("sv_factions.lua")
Server("sv_acf_damage.lua") -- the ACF provider's damage rules (after sv_factions.lua: it calls TW.MarkHeavyHit)
Server("sv_graph.lua")
Server("sv_field.lua")
Server("sv_signal.lua") -- {kind, place, strength} on the ground: fire now; noise or blast are a row each
Server("sv_predict.lua") -- the chance a shot hits, before it is fired; no hooks, decides nothing yet
Server("sv_matter.lua") -- what lies on a line and what it stops; what an object does (burns, blasts, moves); decides nothing yet
Server("sv_nav.lua")
Server("sv_ways.lua") -- the soldiers' own map of every floor, ledge, gap and ladder (after sv_nav, sv_graph)
Server("sv_ways_block.lua") -- structures taking floors out of its routes
Server("sv_ways_ladders.lua") -- the map's own ladders joined into it
Server("sv_ways_path.lua") -- its build, disk cache and path search
Server("sv_ways_follow.lua") -- a soldier walking it
Server("sv_lifts.lua") -- map platforms vehicles ride between lane floors
Server("sv_vnav.lua")
Server("sv_vnav_coarse.lua") -- the lanes seen from far off: the search's guide between levels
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
for _, name in ipairs({ "sv_style.lua", "sv_mount.lua", "sv_layout.lua", "sv_plates.lua", "sv_slabs.lua", "sv_look.lua", "sv_kit.lua", "sv_rounds_table.lua", "sv_rounds.lua", "sv_fit_table.lua", "sv_fit.lua", "sv_chassis.lua", "sv_toolkit.lua", "sv_form.lua", "sv_designer.lua", "sv_pack.lua" }) do
	Server(name)
end
-- The counter loop's ACF door, designer and occupant registration (after sv_toolkit.lua: the driver's fallback snapshot).
for _, name in ipairs({ "sv_acf_driver.lua", "sv_counter.lua", "sv_acf_occupant.lua" }) do
	Server(name)
end
-- Vehicles designed from requirements (dev/docs/GENERATOR.md); the foundry fields them as a faction's tank Mk II and III.
for _, name in ipairs({ "sv_loft.lua", "sv_views.lua", "sv_arrange.lua", "sv_mission.lua", "sv_support.lua", "sv_support_air.lua", "sv_concept_parts.lua",
	"sv_concept_form.lua", "sv_concept.lua", "sv_detail.lua", "sv_detail_kinds.lua", "sv_detail_air.lua", "sv_concept_vehicle.lua" }) do
	Server(name)
end
Shared("sh_marks.lua") -- markings: the server finds them, the client draws them (cl_marks.lua)
Shared("sh_bare.lua") -- bare vehicles: the armour is drawn plain, the side's flag flies over each one
Server("sv_foundry.lua") -- each faction's generated vehicles, in its own style, in the vehicle library
Server("sv_foreign.lua") -- NPCs and NextBots that are not TW's, for the grid
Server("sv_grid.lua")
Server("sv_carry.lua")
Server("sv_ground.lua")
Server("sv_unit.lua")
Server("sv_unit_spawn.lua") -- sv_unit_*.lua: Unit methods, right after sv_unit.lua (spawn sets Units.K.DRIVE_TEST for stall)
Server("sv_unit_rescue.lua")
Server("sv_unit_render.lua")
Server("sv_alarm.lua") -- a side knows whoever attacks it
Server("sv_unit_sense.lua")
Server("sv_unit_rounds.lua") -- HE for men, solid shot for armour
Server("sv_unit_drive.lua")
Server("sv_unit_route.lua")
Server("sv_unit_tactics.lua")
Server("sv_matchup.lua") -- my penetration against its armour, and the reverse
Server("sv_rival_plan.lua") -- what beats a player's vehicle
Server("sv_rival.lua") -- and builds it, sends it, escalates
Server("sv_unit_brace.lua") -- turn the front to an enemy vehicle
Server("sv_unit_engage.lua") -- move for a shot, flank, or get away
Server("sv_unit_health.lua")
Server("sv_unit_stall.lua")
Server("sv_contact.lua") -- vehicle hulls push each other (parented armour has no physics collision)
Server("sv_insert.lua")
Server("sv_escort.lua")
Server("sv_infantry.lua")
Server("sv_medic.lua") -- squad medics heal (after sv_infantry.lua)
Server("sv_infection.lua") -- the horde grows from its victims (after sv_infantry.lua)
Server("sv_infantry_warmup.lua")
Server("sv_infantry_brain.lua")
Server("sv_infantry_ride.lua")
Server("sv_seats.lua") -- where infantry rides on a vehicle
Server("sv_infantry_board.lua") -- walking to it, climbing on and off
Server("sv_infantry_aim.lua")
Server("sv_infantry_targets.lua")
Server("sv_infantry_cover.lua")
Server("sv_infantry_armor.lua") -- out of vehicles' way; no launcher, no fight with armour
Server("sv_infantry_nerve.lua") -- round, down or across in bounds where men just fell
Server("sv_infantry_horde.lua")
Server("sv_infantry_horde_wave.lua")
Server("sv_infantry_pieces.lua") -- melee creatures hunt, swarm and use concealment
Server("sv_infantry_horde_move.lua") -- their leaps, climbing, unsticking and attack timing
Server("sv_infantry_vault.lua") -- anyone on foot over low walls and fences, or round them
Server("sv_brush.lua") -- brush and fog hide men from sight, never from bullets
Server("sv_infantry_hitrun.lua") -- raiders fire, break off into the brush, lie quiet
Server("sv_infantry_support.lua") -- players as powerful friends: squads work around them
Server("sv_infantry_posts.lua") -- knowing the ground: a spot for every gun, held and watched
Server("sv_infantry_idle.lua") -- nothing to do: watch, rest, talk, stroll
Server("sv_infantry_heat.lua") -- under fire: shout, cover, pin, return fire, flank
Server("sv_infantry_hear.lua") -- what a squad hears of fire: walls, weapon weight, where it thinks it came from
Server("sv_infantry_occupy.lua") -- a holding squad sweeps, improves its posts, scouts and calls what it finds
Server("sv_choose.lua") -- what an act is worth to one man or a squad: four terms on TW.Place.Sum (after sv_predict, sv_infantry_heat)
Server("sv_belief.lua") -- what a side believes about an enemy it sensed: chance per cell, cut by what is seen empty
Server("sv_mind.lua") -- one squad on the algorithm, behind tw_mind (default 64: every squad)
Server("sv_garrison.lua") -- holding near a roof or a shelter of the map: some go up or in, and a wall for it
Server("sv_garrison_send.lua") -- spare squads are sent to hold the map's buildings and towers
Server("sv_infantry_swep.lua")
Server("sv_infantry_missile.lua")
Server("sv_infantry_tube.lua") -- the SMAW and its ACF missile against ACF vehicles
Server("sv_infantry_at.lua")
Server("sv_drama.lua") -- staged battles, nerve, the wounded (after the infantry)
Server("sv_wounded.lua")
Server("sv_morale.lua")
Server("sv_stage_pieces.lua") -- ground checks and burning wrecks
Server("sv_stage.lua") -- helpers for sending soldiers already in the war somewhere
Server("sv_folk.lua") -- names, buddies and records for the rank and file
Server("sv_tales.lua") -- the war's events told as stories for the camera
Server("sv_stage_watch.lua") -- the war builds where it is watched
Server("sv_flow.lua") -- the war's tempo: buildup, strike and lull, read from what it does
Server("sv_faction_files.lua") -- saves and loads faction files (after the providers: files name them)
Server("sv_soldier_provider.lua") -- registers the soldier engine as a provider
Server("sv_caps.lua") -- what an unknown mod's unit can be made to do (found by looking, never by knowing the mod)
Server("sv_spawnmenu_provider.lua") -- any NPC pack in the spawn menu's list
Server("sv_lvs_provider.lua") -- LVS Framework vehicles (inert without LVS)
Server("sv_vj_provider.lua") -- VJ Base NPCs, made by the spawn-menu provider above (inert without VJ Base)
Server("sv_world.lua")
Server("sv_general.lua")
Server("sv_general_think.lua") -- the general's think phases, right after sv_general.lua (they extend TW.General.Meta)
Server("sv_quota.lua") -- before sv_intel and sv_commander: both read TW.Quota
Server("sv_army.lua") -- the general's command of squads in a war without vehicles
Server("sv_intel.lua")
Server("sv_ripple.lua") -- order timing: reaction delays and spacing
Server("sv_combined.lua") -- infantry, armour, AT and artillery working together
Server("sv_technicals.lua") -- the rebels' Half-Life 2 buggy
Server("sv_commander.lua")
Server("sv_ledger.lua") -- the equipment ledger: results, prices, ranking (before sv_legion.lua, which prices through it)
Server("sv_acf_ledger.lua") -- vehicles and squads feed the ledger
Server("sv_trials.lua") -- fair trial schedules and evidence-weighted rankings
Server("sv_carrier.lua") -- carries units that cannot move (the legion loads it)
Server("sv_legion.lua") -- after sv_commander.lua: the commander calls it each plan
Server("sv_farfight.lua") -- after sv_legion.lua: far legion units are markers, resolved by measured strength
Server("sv_watch.lua") -- the spectator view: tw_watch
Shared("sv_structure.lua") -- structures as data: pieces, build stages, damage back to a ruin, footprints (tw_structure builds from it; pure, so the client rebuilds the same pieces)
Server("sv_placer.lua") -- one site score for every placement, and the engine's ground probe (before sv_war_place)
Shared("sv_kits.lua") -- building kits: hq, house, depot, workshop as structure templates (shared: the client draws from them)
Shared("sv_kits_field.lua") -- each side's field build of the kits: real props (bunkers, containers, plank shacks), not boxes
Shared("sv_kits_gen.lua") -- generated field builds: modules placed per seed, camp -> outpost -> base
Server("sv_colony.lua") -- the seed colony's ledger: settlements, the founding ladder, births, builder, carriers
Server("sv_colony_site.lua") -- where a settlement builds: candidate sites, the reach ladder, expansion
Server("sv_colony_road.lua") -- the seed colony's roads: door fronts, road requests with deadlines
Server("sv_works.lua") -- works: one registry of what sides build (posts, cover, mines, nests); owns the war map flag
Server("sv_expand.lua") -- resource sites and forward posts: sides expand across the map
Server("sv_voice.lua") -- the one voice: TW.Tell records a happening and says it once
Server("sv_events.lua") -- war events: counter-attacks, offensives, last stands
Server("sv_warplan.lua") -- allied bases' timed attacks, and which way of attacking works
Server("sv_emplace_parts.lua") -- what each emplacement is built from, stage by stage
Server("sv_emplace.lua") -- manned machine-gun nests and mortar pits at forward posts
Server("sv_supply.lua") -- supply runs: a post's stock walks home and can be cut
Server("sv_sound_warm.lua") -- every server sound precached at map load
Server("sv_extract.lua") -- extraction: resource zones built up into rigs that pay, only where the hold is secure
Server("sv_colony_run.lua") -- the seed colony in the world: founding, placing and building (tw_colony)
Server("sv_persist.lua")
Server("sv_netcheck.lua")
Server("sv_acf_netcheck.lua") -- the ACF provider's problems, facts and error text (after sv_netcheck.lua)
Server("sv_net.lua")
Server("sv_banter.lua")
Server("sv_nemesis.lua") -- remembered commanders (after sv_infantry, sv_commander, sv_banter)
Server("sv_nemesis_tactics.lua") -- their temper laid over doctrine and general
Server("sv_nemesis_net.lua") -- what clients see of them
Server("sv_atlas_history.lua") -- the war a map had before anyone came (pure; after sh_atlas, sh_nemesis)
Server("sv_atlas.lua") -- the survey, the kept history, what live commanders inherit from it
Server("sv_reason_words.lua") -- why a man is where he is, in words (pure)
Server("sv_reason.lua") -- every squad leader named, with his reason; players greeted (after sv_infantry, sv_folk, sv_nemesis, sv_atlas)
Server("sv_acquaint.lua") -- what each side remembers of a player, across maps
Server("sv_arrive.lua") -- a player who arrives finds a war begun and a patrol sent to see him
Server("sv_ambience.lua")
Shared("sh_battlecam.lua") -- the battle cam's editorial rules: which story, how long, where the camera stands
Server("sv_battlecam.lua") -- its news desk (after sv_watch, sv_nemesis, sv_ambience)
Server("sv_battlecam_action.lua") -- its war reporter: fights from the shots, hits and deaths
Server("sv_battlecam_clash.lua") -- and from the men: enemies in reach of each other, timed
Server("sv_battlecam_acf.lua") -- and from vehicle guns
Server("sv_air.lua") -- air traffic: dropships and gunships over the war, seen only
Server("sv_war.lua")
Server("sv_war_place.lua") -- after sv_war.lua: where a war goes
Server("sv_campaign.lua") -- the war across map sessions
Server("sv_contract.lua") -- after sv_campaign.lua: contract targets for players
Server("sv_assault.lua") -- announced assaults (the general's main body launched at a region)
Server("sv_memory.lua") -- battlefield memory: chronicle, place names, hulks, scars (after sv_campaign, sv_regions, sv_expand, sv_assault)
Server("sv_memory_ruins.lua") -- ruins: rubble where a work a blast wrecked stood (after sv_memory, sv_works)
Server("sv_acf_memory.lua") -- the vehicle provider's share of it: wrecks and cook-offs
Server("sv_director.lua") -- small happenings between battles that leave traces (after sv_memory)
Server("sv_drop.lua") -- after sv_campaign.lua and sv_assault.lua (TW.Strike is looked up when used): a supply crate in each assaulted region
Server("sv_problems.lua") -- after sv_war.lua: the problem list and its fixes
Server("sv_switch.lua") -- tw_enabled 0 removes everything TW spawned and keeps it out (after sv_persist, sv_memory, sv_fort)
Server("sv_resupply.lua")
Server("sv_strike.lua")
Server("sv_fort_why.lua") -- why a side digs in where it does: the reasons the fort pick, facing and label read
Server("sv_haul.lua") -- a piece of a work is brought and fixed by a man (F2): sv_fort.lua buys the pieces
Server("sv_fort.lua")
Server("sv_grief.lua")
Server("sv_debug.lua")
Server("sv_debug_cmd.lua")
Server("sv_debug_overlay.lua")
DevServer("sv_ad2.lua")
DevServer("sv_paste_prof.lua")
DevServer("sv_debug_dev.lua")
DevServer("sv_live.lua")
DevServer("sv_flight.lua") -- runaway-body recorder
DevServer("sv_spikes.lua") -- frame-spike recorder: what was running when the frame time climbed (data/tw_live/spikes.json)
DevServer("sv_live_cmd.lua")
DevServer("sv_live_anim.lua")
DevServer("sv_live_world.lua") -- world.json: every side, building, vehicle and soldier for the live overseer
DevServer("sv_live_colony.lua") -- live probe "colony": films the colony's buildings for the client layer
DevServer("sv_live_hulk.lua") -- live probe "hulkparts": what each vehicle is drawn from, for its hulk
DevServer("sv_arena.lua")
DevServer("sv_live_truth.lua") -- tw_live_truth, tw_live_know, tw_live_rules: the foundations' levels 1-4 (dev/FOUNDATIONS.md)
DevServer("sv_live_sees.lua") -- tw_live_sees: level 5, what is on his screen
DevServer("sv_evidence.lua") -- the glance mailbox (data/tw_evidence), dev/docs/LIVE.md "Seeing"
DevServer("sv_choice_log.lua") -- predicted and actual hit of every shot (tw_choice_log 1; data/tw_live/choices.txt)

Client("cl_style.lua")
Client("cl_territory.lua")
Client("cl_memory.lua") -- hulk brackets and the place toast
Client("cl_scars.lua") -- what the war left on the ground: blood, craters, burns
Client("cl_chronicle.lua") -- tw_chronicle
Client("cl_atlas_draw.lua") -- the atlas sheet, painted through a small canvas
Client("cl_atlas.lua") -- tw_atlas
Client("cl_hud.lua")
Client("cl_holo.lua") -- the projected HUD's look: panels in the world, clean marks on the screen, flicker within bounds
Client("cl_holo_notice.lua") -- notices: the war's preparation and what comes next
Shared("sh_task.lua") -- background work pop-ups: reloads, builds, measurements
Client("cl_rival.lua") -- what the enemy has learned about your vehicle, hung on it
Client("cl_holo_hud.lua") -- the projected HUD: region plates, the aimed-at card, round clock (after cl_hud.lua: its data)
Client("cl_ambience.lua")
Client("cl_drama.lua")
Client("cl_air.lua")
Client("cl_battlecam_fly.lua")
Client("cl_battlecam.lua") -- the battle cam: films the director's stories
Client("cl_battlecam_screen.lua") -- its captions, and holding back your HUD and body
Client("cl_tracer.lua")
Client("cl_structure_life.lua") -- finished buildings glow, smoke and beam: the colony seen from afar
Client("cl_fort.lua") -- over a fort the player looks at: whose it is and why it stands there
Client("cl_warmap.lua")
Client("cl_menu_kit.lua") -- TW Command: helpers and the area registry, then each area, then the frame
Client("cl_menu_spec.lua") -- the Settings area's plan, from the settings registry
Client("cl_menu_orders.lua") -- Play: every order a player can give, fire support aimed by click
Client("cl_menu_adjust.lua")
Client("cl_menu_bases.lua") -- Play: a base of any faction, placed by click
Client("cl_menu_command.lua")
Client("cl_menu_forces.lua")
Client("cl_menu_factions.lua")
Client("cl_menu_garage.lua")
Client("cl_menu_battlefield.lua")
Client("cl_menu_settings.lua")
Client("cl_menu_world.lua") -- after Settings: it reuses its rows
Client("cl_nemesis.lua") -- war banners and the officers' gear
Client("cl_reason.lua") -- who the man is and why he is here, over his head (after cl_holo.lua)
Client("cl_nemesis_menu.lua") -- TW Command, Commanders
Client("cl_menu_systems.lua")
Client("cl_menu.lua")
Client("cl_debug.lua")
Client("cl_know.lua") -- tells the server what content this machine has (sv_know.lua)
Client("cl_marks.lua")
Client("cl_plate_debris.lua") -- a killed armour plate falls as itself, not the error model
Client("cl_extract.lua") -- signs over resource zones: kind, holder, rig stage and why (sv_extract.lua)
DevClient("cl_live.lua")
DevClient("cl_live_sees.lua") -- the client half of tw_live_sees

if Refresh and TW.Print then TW.Print(string.format("[TW] refresh: %d new files in %d ms", New, (SysTime() - Started) * 1000)) end
