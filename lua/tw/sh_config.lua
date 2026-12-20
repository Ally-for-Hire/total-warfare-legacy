-- Shared configuration: convars, roles, difficulty tables, net message names.

local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)
local QUIET_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED)

-- The settings registry (review P2-1): every server setting is a Var here. TW.CVInfo[name] holds its metadata for the
-- menu and the docs: Default, Help, Min, Max, Group (GROUP_OF: its page in the menu's Settings area, sh_menu_spec.lua),
-- Apply (APPLY_OF; "live": read on use; "new": applies to what is created next; "rebuild": needs a rebuild) and Order
-- (registry order, the menu's row order). A perf, debug or maintenance setting changes without the chat line
-- FCVAR_NOTIFY shows every player.
local GROUP_OF, APPLY_OF = {}, {}
for group, names in pairs({
	main = { "performance", "enabled", "max_units", "max_npcs", "pace", "lethality", "player_role" },
	war = { "spawn_interval", "engage_range", "resupply", "resupply_radius", "wreck_time", "min_players",
		"bypass_player_check", "hunt_players", "player_friend", "rival", "skill_aim", "skill_detect", "skill_rival", "map_scale", "battle_mass", "vehicle_livery", "req_drop", "req_cap", "req_income", "factions",
		"arrive" },
	territory = { "spawn_exclusion", "territory_layer", "territory_layer_z", "safe_zone", "safe_zone_time" },
	access = { "menu_admin_only", "ai_insert_max" },
	infantry = { "infantry", "squads_per_base", "squad_size", "soldier_vehicle_damage", "infantry_damage",
		"foreign", "infantry_command" },
	at = { "at_filler", "at_range", "at_cooldown", "at_squads_per_base", "at_squad_size", "at_launchers", "at_squad_price",
		"at_ammo", "at_pen", "at_speed", "at_turn", "at_aim_error" },
	world = { "memory", "memory_hulks", "director", "drama", "banter", "banter_gap", "colony", "reason" },
	perf = { "living_world", "spectacle", "render_trim", "unseen_rescue", "vnav", "preload" },
	debug = { "debug_draw", "debug_record", "debug_print", "task_popups", "mind_trace",
		"infantry_engine", "vehicle_gen", "ways", "squad_mixed_at", "builder", "haul", "mind" },
	maintenance = { "nav_source", "compat_patches" },
}) do for _, name in ipairs(names) do GROUP_OF[name] = group end end
for _, name in ipairs({ "spawn_exclusion", "squad_size", "at_squad_size", "at_launchers", "at_ammo",
	"infantry_engine", "vehicle_livery", "builder", "haul" }) do APPLY_OF[name] = "new" end
APPLY_OF.nav_source = "rebuild"
APPLY_OF.vehicle_gen = "new" -- the generator applies to the vehicles created next; the ones already built stay until the next map
APPLY_OF.territory_layer, APPLY_OF.territory_layer_z = "rebuild", "rebuild"
local QUIET = { perf = true, debug = true, maintenance = true }

TW.Convars = TW.Convars or {}
TW.CVInfo = TW.CVInfo or {}
local Count = 0
local function Var(name, default, help, min, max)
	local group = GROUP_OF[name]
	Count = Count + 1
	local convar = CreateConVar("tw_" .. name, tostring(default), QUIET[group] and QUIET_FLAGS or SHARED_FLAGS, help, min, max)
	TW.Convars[name] = convar
	TW.CVInfo[name] = { Default = default, Help = help, Min = min, Max = max, Group = group, Apply = APPLY_OF[name] or "live", Order = Count }
	return convar
end

-- The fastest war speed (tw_speed): game.SetTimeScale delivers at most 5x whatever is asked for, and the twin wars
-- (dev/tools/speed.py) kept the war the same war up to it.
TW.SPEED_MAX = 5

TW.CV = {
	Performance    = Var("performance", 2, "Performance level, 1 Low, 2 Medium, 3 High: how many fights the war keeps going at once (Low 1-2, Medium 2-4, High 4-6, more on a bigger war) and how much background the world keeps. What happens and how fast it happens is the same at every level.", 1, 3),
	Enabled        = Var("enabled", 1, "Master switch for TW NPC bases (0 pauses all AI and production).", 0, 1),
	MaxUnits       = Var("max_units", 4, "The most TW vehicles on the map, shared fairly between the bases; vehicles over it (after lowering it, or a player's insert) are handed back, calm ones first.", 0, 128),
	SpawnInterval  = Var("spawn_interval", 12, "Seconds between any two vehicle builds (at least 12: each build costs frames).", 1, 120),
	Exclusion      = Var("spawn_exclusion", 2500, "Default radius (units) around a base that is its safe zone.", 500, 20000),
	TerritoryLayer = Var("territory_layer", 0, "0 = the territory lies on the surface (ground under open sky); 1 = on the ground within 400 u of tw_territory_layer_z (the menu's Use my height sets both). Lays the territory again.", 0, 1),
	TerritoryLayerZ = Var("territory_layer_z", 0, "The height the territory lies at while tw_territory_layer is 1.", -65536, 65536),
	EngageRange    = Var("engage_range", 6430, "Max range (units) at which TW vehicles without a real gun engage targets (vehicles with one engage at any range they can see).", 1000, 60000),
	Infantry       = Var("infantry", 1, "1 = bases field NPC infantry squads that escort their armor (0 stops new squads; squads already out keep their last orders until they die).", 0, 1),
	SquadsPerBase  = Var("squads_per_base", 3, "Rifle squads each base keeps alive (anti-tank teams: tw_at_squads_per_base); a base that can field no vehicle here keeps two more per empty vehicle slot, up to 8.", 0, 12),
	SquadSize      = Var("squad_size", 4, "Soldiers per infantry squad.", 1, 8),
	InfantryEngine = Var("infantry_engine", 1, "Infantry body: 0 = HL2 engine NPCs, 1 = TW's lightweight NextBot soldiers (no engine AI, client-side corpses).", 0, 1),
	MaxNPCs        = Var("max_npcs", 24, "Global cap on live TW infantry NPCs.", 0, 200),
	HuntPlayers    = Var("hunt_players", 0, "1 = a player who has not joined a side is fair game: every side shoots and hunts them on sight. 0 = such a player is neutral until they attack a side. Joining a side always makes it and its allies friendly.", 0, 1),
	Rival          = Var("rival", 0, "1 = the side fighting your war vehicle studies it, builds what beats its weakest armour and hunts you with it, escalating when you win. You see what it learned on your own vehicle.", 0, 1),
	SkillAim       = Var("skill_aim", 4, "AI aim, 1 (raw recruits) to 4 (the best TW's crews can do): how wide gunners, riflemen and missile teams miss.", 1, 4),
	SkillDetect    = Var("skill_detect", 4, "AI detection speed, 1 (slow) to 4 (instant): how long a crew takes from first seeing a target to opening fire.", 1, 4),
	SkillRival     = Var("skill_rival", 4, "Rival speed, 1 (slow) to 4 (fastest): how long the Rival studies your vehicle before it orders its counter.", 1, 4),
	PlayerFriend   = Var("player_friend", 0, "1 = players on foot are powerful friends: no side targets or hurts them (a player in a war vehicle follows the usual rules), and nearby squads work around them and back their pushes. 0 = the usual rules (hunt_players, sides, provocation).", 0, 1),
	SafeZone       = Var("safe_zone", 1, "1 = spawn protection: a vehicle or soldier inside its own base radius cannot be damaged and does not fire for safe_zone_time s after it spawns, or until it first leaves.", 0, 1),
	SafeZoneTime   = Var("safe_zone_time", 30, "Seconds of spawn protection inside the own base radius (safe_zone 1); after that, or once it leaves, it can be hurt anywhere.", 0, 300),
	Resupply       = Var("resupply", 1, "1 = every base is a supply depot, and so is every zone a base holds uncontested: a vehicle parked by a base (or in a zone) whose side it is not at war with is repaired, rearmed and refuelled for free (not while under fire).", 0, 1),
	ResupplyRadius = Var("resupply_radius", 600, "Radius (units) around a base's HQ that counts as its supply depot.", 100, 5000),
	VehicleGen     = Var("vehicle_gen", 2, "1 = today's procedural generator. 2 = version 2 where a class supports it (tanks today): each tank is designed as one packed vehicle and built as a real dupe in a background job; a tank not ready yet uses version 1. Applies to the vehicles created next.", 1, 2),
	Livery         = Var("vehicle_livery", 1, "1 = bundled and generated TW vehicles wear their side's colour (their visual mesh is tinted, near-black parts kept). A player's own dupes keep their look.", 0, 1),
	RenderTrim     = Var("render_trim", 0, "1 = a TW vehicle with a visual mesh stops drawing the physical props under it (a dupe drawn twice). Faster; a badly built dupe can lose visible parts.", 0, 1),
	UnseenRescue   = Var("unseen_rescue", 1, "1 = a stuck vehicle nobody can see is lifted to the next clear spot on its route instead of being recycled. It is a teleport, done only where no player can see it.", 0, 1),
	WreckTime      = Var("wreck_time", 6, "Seconds a destroyed vehicle wreck stays before cleanup.", 0, 600),
	Memory         = Var("memory", 0, "1 = the war leaves a trace on the map: a chronicle, names for the places where most happened, hulks and scorch marks (kept per map).", 0, 1),
	Ways           = Var("ways", 1, "1 = soldiers find their own way over every floor, ledge, gap and ladder instead of the navmesh.", 0, 1),
	Director       = Var("director", 0, "1 = the director: an unseen force that leaves signs between battles (crows, smouldering hulks, radio talk) and answers how the war goes with omens, interventions and rumours.", 0, 1),
	Drama          = Var("drama", 0, "1 = staged battles, nerve and routs, wounded and dying soldiers and battlefield horror.", 0, 1),
	Colony         = Var("colony", 0, "Factions found settlements and build them up (the seed colony; dev/docs/COLONY.md). Off by default (on from Living world 60, the High level): its building ticks cost up to a second of server time.", 0, 1),
	MemoryHulks    = Var("memory_hulks", 0, "Most hulks of destroyed vehicles left standing as cover, the oldest going first; 0 = none.", 0, 32),
	MinPlayers     = Var("min_players", 1, "Bases only produce vehicles while at least this many players are connected.", 0, 64),
	AdminOnly      = Var("menu_admin_only", 1, "1 = only admins may change bases/vehicles/zones from the TW Menu.", 0, 1),
	ATFiller       = Var("at_filler", 8, "HE filler (kg) of a TW guided missile when the vehicle mod cannot build its HEAT warhead (fallback only).", 0.5, 60),
	-- Max 10000: light targets are engaged at 1.5x, and a missile (1900 u/s for 9 s) still reaches 15000 u.
	ATRange        = Var("at_range", 10000, "Base range (units) at which anti-armour infantry launch missiles; the adaptive range uses 0.55-1x of it, 1.5x against light targets.", 500, 10000),
	SoldierVehicleDamage = Var("soldier_vehicle_damage", 8, "Multiplier on vehicle-weapon damage (rounds, blasts, fragments) dealt to TW infantry.", 0, 20),
	InfantryDamage = Var("infantry_damage", 2, "Multiplier on bullet damage TW infantry deal to each other.", 0, 10),
	ATCooldown     = Var("at_cooldown", 5, "Base seconds between launches from one anti-armour soldier; the adaptive cadence scales it about 0.4-2.4x by results and target value.", 1, 60),
	-- Anti-tank teams: their own squad type, bought separately while enemy armour is known.
	ATSquads       = Var("at_squads_per_base", 1, "Anti-tank teams each base keeps alive (bought only while it knows of enemy vehicles).", 0, 6),
	ATSquadSize    = Var("at_squad_size", 2, "Soldiers per anti-tank team.", 1, 6),
	ATLaunchers    = Var("at_launchers", 1, "Soldiers in an anti-tank team who carry launchers; the rest are riflemen guarding them.", 1, 6),
	ATSquadPrice   = Var("at_squad_price", 40, "Requisition points an anti-tank team costs its base (a rifle squad costs 16; the same scale as a vehicle's cost).", 0, 1000),
	ATAmmo         = Var("at_ammo", 3, "Missiles each anti-tank soldier carries; when they run out he fights as a rifleman (0 = unlimited).", 0, 50),
	ATPen          = Var("at_pen", 400, "Anti-tank warhead: the vehicle mod's HEAT round (among its rocket and missile specs) whose penetration is nearest this many mm.", 50, 1000),
	ATSpeed        = Var("at_speed", 1900, "Anti-tank missile speed (u/s); its reach is this x 30 s.", 500, 5000),
	ATTurn         = Var("at_turn", 35, "Anti-tank missile guidance turn rate (degrees per second): lower misses fast or close targets more.", 5, 180),
	ATAimError     = Var("at_aim_error", 1, "Gunner aim error (degrees): each missile is steered up to this far off the target's line (misses grow with range).", 0, 10),
	MixedAT        = Var("squad_mixed_at", 0, "1 = rifle squads also carry one or two anti-tank soldiers (the older mixed squads), as well as the teams.", 0, 1),
	Debug          = Var("debug_draw", 0, "Draw TW paths/targets with debugoverlay (listen/singleplayer). (tw_debug is the debug status command.)", 0, 1),
	BattleMass     = Var("battle_mass", 3, "An event battle (tw_war_start battle, or Start a battle in the menu) fields this many times the usual soldiers and squads (never more than the biggest map already does) with every vehicle slot filled, all deployed at once.", 1, 6),
	MapScale       = Var("map_scale", 1, "1 = war size follows map size: the soldier, squad and zone numbers are these settings on a map about 10000 units across, fewer on a smaller map and up to 3x on a bigger one (infantry only on a map too small to drive on). Vehicles: fewer on a small map, never more than tw_max_units. 0 = exactly as set.", 0, 1),
	BypassPlayer   = Var("bypass_player_check", 1, "1 = TW vehicles may fire without a seated player (the vehicle mod's crew rules still apply).", 0, 1),
	CompatPatches  = Var("compat_patches", 1, "1 = TW's compatibility patches over the vehicle mod and prop protection are active (README: What TW changes outside itself). 0 removes them within 15 s; TW's owner-less vehicles may then fail to spawn or take no damage.", 0, 1),
	NavSource      = Var("nav_source", "auto", "Navigation source: auto, navmesh, ain or grid (rebuild with tw_nav_rebuild)."),
	VNav           = Var("vnav", 1, "1 = vehicles route on TW's own vehicle lanes (built once per map, cached).", 0, 1),
	Banter         = Var("banter", 0, "1 = the generals trash-talk each other on the HUD radio feed; each line signals what that general just decided.", 0, 1),
	BanterGap      = Var("banter_gap", 20, "Seconds at least between two lines from the same general (important ones: 8).", 3, 600),
	SupplyDrop     = Var("req_drop", 0, "Requisition points in the crate dropped into each region a side launches an assault on, for the first side to reach it uncontested; 0 = no drops.", 0, 5000),
	SupplyCap      = Var("req_cap", 500, "The most requisition points a side can bank, whatever they came from.", 50, 5000),
	BaseIncome     = Var("req_income", 25, "Requisition points a minute every side earns before the ground it holds; holding the whole map doubles it.", 0, 600),

	DebugPrint     = Var("debug_print", 0, "1 = TW writes its notes (startup, navigation, builds, war reports) to the console. Errors always show.", 0, 1),
	TaskPopups     = Var("task_popups", 0, "1 = a pop-up for every background job while it runs (builds, reloads, measurements), with its time and whether it failed. Off by default: a developer view.", 0, 1),
	DebugRecord    = Var("debug_record", 0, "1 = TW flight recorder, invariant checks and black-box dumps (see tw_debug_status).", 0, 1),
	InsertMax      = Var("ai_insert_max", 2, "How many of their own vehicles each player may give to the TW AI at once.", 0, 8),
	Foreign        = Var("foreign", 1, "1 = TW soldiers fight hostile NPCs and NextBots that are not TW's own (zombie-survival maps, spawned NPCs).", 0, 1),
	Factions       = Var("factions", "", "Factions new bases become, in order, comma separated (ids). Empty = the shipped order."),
	-- The broad dials (sh_broad.lua): moving one sets the detailed settings it stands for; each stays editable after.
	Pace           = Var("pace", 50, "How fast the war moves: vehicle arrivals, rocket cadence and the size of event battles. 0 slow, 100 frantic.", 0, 100),
	Lethality      = Var("lethality", 50, "How deadly every weapon is: bullet and blast damage to soldiers, rocket aim and penetration. 0 forgiving, 100 brutal.", 0, 100),
	PlayerRole     = Var("player_role", 0, "You in the war: 0 neutral (no side hunts you), 1 fair game (shot on sight), 2 hunted (barely any spawn protection).", 0, 2),
	LivingWorld    = Var("living_world", 0, "How much happens around the fighting: the chronicle and hulks, the director, banter, settlements, supply drops. 0 bare war.", 0, 100),
	Spectacle      = Var("spectacle", 50, "Spectacle against smoothness: how long wrecks stay and whether vehicles draw every prop. 0 smoothest, 100 everything shown.", 0, 100),
	-- Settings whose files create them (sv_arrive, sv_haul, sv_army, sv_reason, sv_infantry_warmup, sv_foundry): the same
	-- name, default and help, so the menu and the server's setting check reach them like every other.
	Arrive         = Var("arrive", 0, "1 = a war starts by itself when you arrive on a map (singleplayer or the listen host), and a patrol comes to see who you are. 2 = for bots and dedicated servers too, with a log (testing).", 0, 2),
	Haul           = Var("haul", 1, "1 = a fort's cover is carried to its place and fixed by the crew. 0 = the legacy behaviour: pieces rise out of the ground. Applies to pieces bought next.", 0, 1),
	InfantryCommand = Var("infantry_command", 1, "In a war without vehicles each side's general commands its squads: scout, mass, strike or refuse (0: every squad on its own).", 0, 1),
	Reason         = Var("reason", 0, "1 = each squad leader shows who he is and why he is there, and greets players by name. 2 = greet bots too and log it (testing).", 0, 2),
	Preload        = Var("preload", 1, "Load the war's models at map load, behind the loading screen (0: test runs only; each first load then freezes the game).", 0, 1),
	Mind           = Var("mind", 64, "How many squads decide by the Total Warfare mind (0 = none: every squad uses the legacy squad brain)", 0, 64),
	MindTrace      = Var("mind_trace", 0, "1 = record every movement order a soldier gets and who gave it (man.TW_MindLog, TW.Mind.Log), for the test judges.", 0, 1),
	Builder        = Var("builder", 1, "1 = tanks, IFVs, APCs and the Rival's hunters are designed by the builder from their purpose. 0 = the legacy generator. Applies to the vehicles created next.", 0, 1),
}

-- TW's notes go to the console only with tw_debug_print 1; errors (ErrorNoHalt) always show. Each looks the engine's
-- printer up when called, so a test that captures print still sees the line.
local function Quiet() local cv = TW.CV and TW.CV.DebugPrint return not (cv and cv:GetBool()) end
function TW.Print(...) if not Quiet() then print(...) end end
function TW.MsgN(...) if not Quiet() then MsgN(...) end end
function TW.Msg(...) if not Quiet() then Msg(...) end end
function TW.MsgC(...) if not Quiet() then MsgC(...) end end

-- Infantry kinds a base can field, in the order bases take them by default; the menu offers them by Label. The
-- server's spawn data for each is sv_infantry.lua Inf.Kinds (infantry_kinds_test: every Id has one).
TW.InfantryKinds = {
	{ Id = "combine", Label = "Combine soldiers" },
	{ Id = "rebels", Label = "Rebels" },
	{ Id = "police", Label = "Metro police" },
	{ Id = "zombies", Label = "Zombie horde" },
	{ Id = "antlions", Label = "Antlion hive" },
}

-- Each player's own settings (HUD, sound): metadata in TW.ClientCVInfo on both realms, the convar only on the client
-- (TW.ClientCV; nil on the server). UserInfo: the server may read it from the player.
TW.ClientCVInfo = TW.ClientCVInfo or {}
local ClientCount = 0
local function ClientVar(name, default, help, userInfo, min, max, opts)
	ClientCount = ClientCount + 1
	TW.ClientCVInfo[name] = { Default = default, Help = help, Min = min, Max = max, Group = (opts and opts.Group) or "hud", Order = ClientCount }
	if CLIENT then return CreateClientConVar("tw_" .. name, tostring(default), true, userInfo, help, min, max) end
end

TW.ClientCV = {
	Hud           = ClientVar("hud", 1, "Show the TW HUD (minimal by default: the scoreboard and kill feed). 0 also keeps the war's news out of your chat; messages about your own actions still show.", true),
	HudUnits      = ClientVar("hud_units", 0, "Show TW unit markers and labels.", true),
	HudTactics    = ClientVar("hud_tactics", 0, "Label every TW vehicle with the tactic it is using (engaging, overwatch, hull-down, staging...).", true),
	HudScores     = ClientVar("hud_scores", 0, "Show the TW scoreboard while you hold the scoreboard key.", false),
	SpotKey       = ClientVar("spot_key", 0, "Key code that spots the enemy in your sights for your side (default 109, middle mouse; 0 = off).", true, 0, 512),
	HudFeed       = ClientVar("hud_feed", 0, "Show the TW kill feed, top left (TW soldier deaths never appear in GMod's own kill feed).", true),
	HudIntel      = ClientVar("hud_intel", 0, "Show faction intel: the generals' banter (what each side just decided).", true),
	HudScale      = ClientVar("hud_scale", 1, "Size of the TW HUD text and markers (0.75 - 2).", false, 0.75, 2),
	HudColorBlind = ClientVar("hud_colorblind", 0, "Colour-blind safe faction colours on the TW HUD (Okabe-Ito palette).", false),
	WorldMarkers  = ClientVar("world_markers", 0, "Floating markers in the world: each base's name tag, the beacons over buildings and the place names the memory sets out. Off: nothing hangs over a place.", false),
	HudCalm       = ClientVar("hud_calm", 0, "Reduced motion: the HUD never flickers, tears, drifts or slides.", false),
	HudContrast   = ClientVar("hud_contrast", 0, "High contrast: solid backing behind every HUD word, no scanlines or colour fringes.", false),
	HudNoticeTime = ClientVar("hud_notice_time", 6, "Seconds a HUD notice stays after its thing ends (2 - 20).", false, 2, 20),
	HudNoticePos  = ClientVar("hud_notice_pos", 0, "Where HUD notices show: 0 bottom right, 1 top right, 2 bottom left, 3 top centre.", false, 0, 3),
	HudScreen     = ClientVar("hud_screen_text", 0, "Screen text: the kill feed, radio lines, round clock, alarm and notices also draw flat on your screen. Off by default: the war speaks through the world (the base holograms).", false),
	Ambience      = ClientVar("ambience", 1, "Hear and see distant TW battles (directional, delayed by the speed of sound).", true, nil, nil, { Group = "sound" }),
	BattleCamDead = ClientVar("battlecam_dead", 0, "1 = while you are dead, the camera follows the war's hottest fight until you respawn (tw_battlecam toggles it any time). Off by default: the gamemode's own death camera stays.", false, nil, nil, { Group = "camera" }),
	ChatNews      = ClientVar("chat_news", 0, "1 = the war's news (zones taken, offensives, supply drops) also goes to your chat, for debugging. Off by default: it goes to the console only; messages about your own actions always show.", true, nil, nil, { Group = "hud" }),
	Radio         = ClientVar("radio", 0, "Hear your side's radio (contact, unit down, displacing).", true, nil, nil, { Group = "sound" }),
	ReasonTags    = ClientVar("reason_tags", 0, "1 = squad leaders show who they are and why they are there.", false, 0, 1),
	RivalReadout  = ClientVar("rival_readout", 0, "The enemy's readout on your vehicle: 0 never, 1 in full on foot and a short card in the seat, 2 always in full", false, 0, 2),
	MenuDebug     = ClientVar("menu_debug", 0, "1 = the Total Warfare Menu also shows every setting and the Systems read-outs.", false, 0, 1),
}

-- Vehicle types: the same type names the vehicle mod uses for its bundled public dupes
-- (its pack.txt files). Traits drive how each type fights:
--   StopToShoot  halt briefly for an accurate main-gun shot
--   Angle        hull angle offset (deg) presented to the threat while holding (0 = nose on)
--   Standoff     hold and shoot once a visible target is farther than this (units); 0 = never
--   Flank        weight of the "avoid known enemies" path penalty (higher = wider flanks)
--   Capturer     preferred for fast, uncontested captures
-- A base's own settings (the menu's Bases form, tw_base ApplyConfig): { min, max } for the form's sliders and the
-- server's clamp (sv_netcheck.lua NC.CleanConfig), so applying the form never cuts a value saved outside it.
TW.BaseLimits = { Alliance = { 0, 99 }, Difficulty = { 1, 4 }, MaxUnits = { 0, 32 }, Exclusion = { 500, 20000 }, Income = { 0, 10 } }

TW.Types = {
	MBT       = { Label = "Main Battle Tank", StopToShoot = true,  Angle = 25, Standoff = 0,    Flank = 1.2, Capturer = false },
	LT        = { Label = "Light Tank",       StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 3.0, Capturer = true },
	IFV       = { Label = "Infantry Fighting Vehicle", StopToShoot = false, Angle = 15, Standoff = 0, Flank = 2.0, Capturer = true },
	SPG       = { Label = "Self-Propelled Gun", StopToShoot = true, Angle = 0, Standoff = 2500, Flank = 2.0, Capturer = false },
	AA        = { Label = "Anti-Air",         StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 2.0, Capturer = false },
	Transport = { Label = "Transport",        StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 4.0, Capturer = true },
	-- supply carriers and the like: never bought to fight (sv_commander.lua Roster), they carry a side's supply
	Logistics = { Label = "Logistics",        StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 4.0, Capturer = false },
}
TW.TypeOrder = { "MBT", "LT", "IFV", "SPG", "AA", "Transport", "Logistics" }

-- Spellings seen in vehicle pack metadata -> canonical type.
TW.TypeAliases = { ["light tank"] = "LT", lt = "LT", mbt = "MBT", ifv = "IFV", spg = "SPG", aa = "AA", spaa = "AA", transport = "Transport", apc = "Transport",
	logistics = "Logistics", supply = "Logistics", truck = "Logistics" }

local Types, Aliases = TW.Types, TW.TypeAliases

function TW.NormalizeType(typeName)
	if not isstring(typeName) then return end
	if Types[typeName] then return typeName end
	return Aliases[string.lower(typeName)]
end

function TW.TypeTraits(typeName)
	return Types[typeName] or Types.MBT
end

-- How every side's crews fight: one standard for all sides, no automatic difficulty, no comeback income. Aim error is
-- in degrees of cone at full unsettled error. The skill dials (tw_skill_aim, tw_skill_detect, tw_skill_rival, 1-4)
-- scale it for every side alike; level 4 is the base values below, unchanged.
local SKILL_BASE = { AimError = 0.35, Reaction = 0.3 }
TW.Skill = { AimError = SKILL_BASE.AimError, Settle = 1.2, Reaction = SKILL_BASE.Reaction, Lead = 1.0, Angling = true, Flank = true, Weakspot = true, HullDown = true, Retreat = 0.35 }
function TW.DiffOf() return TW.Skill end

local AIM_MULT = { 6, 3.5, 2, 1 } -- vehicle gun cone and missile aim error, times the base
local PROFICIENCY = { -2, -1, -1, 0 } -- added to a squad's weapon proficiency (0 poor .. 4 perfect)
local REACTION = { 2.0, 1.0, 0.55, SKILL_BASE.Reaction } -- s from acquiring a target to the first shot
local RIVAL_MULT = { 2.5, 1.8, 1.3, 1 } -- the Rival's study time, times its base
local function Level(convar)
	local value = convar and ((convar.GetInt and convar:GetInt()) or (convar.GetFloat and convar:GetFloat()))
	return tonumber(value) and math.Clamp(math.floor(value), 1, 4) or 4
end
TW.SkillScale = {
	Aim = function() return AIM_MULT[Level(TW.CV.SkillAim)] end,
	Proficiency = function() return PROFICIENCY[Level(TW.CV.SkillAim)] end,
	Rival = function() return RIVAL_MULT[Level(TW.CV.SkillRival)] end,
}
--- Writes the dials into TW.Skill in place: every crew holds this one table and reads it on each use.
function TW.ApplySkill()
	TW.Skill.AimError = SKILL_BASE.AimError * TW.SkillScale.Aim()
	TW.Skill.Reaction = REACTION[Level(TW.CV.SkillDetect)]
end
TW.ApplySkill()
if cvars and cvars.AddChangeCallback then
	for _, name in ipairs({ "tw_skill_aim", "tw_skill_detect" }) do
		cvars.AddChangeCallback(name, function() TW.ApplySkill() end, "TW_Skill")
	end
end

TW.Net = {
	Cmd   = "tw_cmd",    -- client -> server menu commands
	State = "tw_state",  -- server -> client menu snapshot
	Units = "tw_units",  -- server -> client compact unit markers for the HUD
	Note  = "tw_note",   -- server -> client notifications
	Feed  = "tw_feed",   -- server -> client kill feed (merged, 2 Hz)
	Amb   = "tw_amb",    -- server -> client distant battle events (sv_ambience.lua)
	Sectors = "tw_sectors", -- server -> client the territory cells and their holders, when one changes (sv_sectors.lua)
	Bark  = "tw_bark",   -- server -> client a radio bark from the player's own side (2 bits: contact / unit down / displacing)
	Say   = "tw_say",    -- server -> client a general's banter line (HUD radio feed, not chat)
	Strike = "tw_strike_fx", -- server -> client a strike landing (sv_strike.lua): kind, x, y, radius, seconds (war map)
	Memory = "tw_memory", -- server -> client the named places and the chronicle's newest lines (sv_memory.lua)
	Air = "tw_air",      -- server -> client one flight: kind, from, over, delay (sv_air.lua)
	Task = "tw_task",    -- server -> client one background job's state (sh_task.lua)
}

--- Player-facing text (localization): the phrase "tw.<Key>" from resource/localization/<language>/tw_total_warfare.properties
--- on the client, else Default (English); extra arguments are formatted into it. The client looks each key up once per
--- language (gmod_language) and keeps it: the HUD card, battle cam and war map draw their text every frame. Capped:
--- keys come from TW's own tables, so the cap only guards against a leak.
local Phrase, PhraseLang, PhraseN, CACHE_MAX = {}, nil, 0, 1024
function TW.L(key, default, ...)
	local text = default
	if CLIENT and language and language.GetPhrase then
		local langConvar = GetConVar and GetConVar("gmod_language")
		local lang = langConvar and langConvar:GetString() or ""
		if lang ~= PhraseLang or PhraseN >= CACHE_MAX then Phrase, PhraseLang, PhraseN = {}, lang, 0 end
		local phrase = Phrase[key]
		if phrase == nil then
			local name = "tw." .. key
			phrase = language.GetPhrase(name)
			if not phrase or phrase == name or phrase == "" then phrase = false end
			Phrase[key], PhraseN = phrase, PhraseN + 1
		end
		if phrase then text = phrase end
	end
	if select("#", ...) > 0 then
		local ok, out = pcall(string.format, text, ...)
		if ok then return out end
		return string.format(default, ...) -- a translation with the wrong placeholders falls back to English
	end
	return text
end

--- Menu text keyed by its own English wording: the phrase "tw.menu.<slug of Text>" (dev/tools/l10n.py writes the English
--- file from the literal strings in cl_menu.lua, with the same slug rule: lower case, runs of other characters to "_",
--- at most 60 characters).
function TW.LSlug(text)
	return (text:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""):sub(1, 60))
end
local Slug, SlugN = {}, 0 -- [English text] = its phrase key (the slug is the same in every language)
function TW.LT(text, ...)
	local key = Slug[text]
	if not key then
		if SlugN >= CACHE_MAX then Slug, SlugN = {}, 0 end
		key = "menu." .. TW.LSlug(text)
		Slug[text], SlugN = key, SlugN + 1
	end
	return TW.L(key, text, ...)
end

-- Tactic words for the HUD's tactics labels (tw_hud_tactics): sent as a 5-bit index into this list (0 = none), so the
-- order of entries is the wire format; at most 31.
TW.Tactics = { "engaging", "breaking contact", "overwatch", "bounding", "hull-down", "to hull-down", "assault", "staging",
	"pressure", "defending", "reserve", "evading", "holding", "fire support", "stuck", "scouting", "moving", "column", "mounted" }
TW.TacticIdx = {}
for index, word in ipairs(TW.Tactics) do TW.TacticIdx[word] = index end

--- CAMI's verdict on Ply for Priv, or nil when no provider answered during the call. The answer comes through the
--- callback (ULib's handler calls it and throws on nil, H51); a provider that answers later leaves the rank to decide.
local function CamiAccess(ply, priv)
	if not (CAMI and CAMI.PlayerHasAccess) then return nil end
	local has
	CAMI.PlayerHasAccess(ply, priv, function(ok) has = ok end)
	if has == nil then return nil end
	return has == true
end

function TW.CanEdit(ply)
	if game.SinglePlayer() then return true end
	if not IsValid(ply) then return true end -- server console
	if not TW.CV.AdminOnly:GetBool() then return true end
	local has = CamiAccess(ply, "TW Menu Edit")
	if has ~= nil then return has end
	return ply:IsAdmin()
end

--- Who may run a TW command or menu action. Tiers:
---   info         anyone (read-only status)
---   edit         TW.CanEdit: build and change bases, vehicles, zones, settings (tw_menu_admin_only 0 opens it to all)
---   destructive  remove or despawn things, end a war, rebuild navigation: listen host or admin ("TW Destructive")
---   debug        debug and live tools: listen host or superadmin ("TW Debug")
--- tw_menu_admin_only relaxes only edit. The server console and singleplayer may do everything.
local TIER_PRIV = { destructive = { "TW Destructive", "IsAdmin" }, debug = { "TW Debug", "IsSuperAdmin" } }
function TW.Allowed(ply, tier)
	if not IsValid(ply) or game.SinglePlayer() then return true end
	if tier == "info" then return true end
	if tier == "edit" then return TW.CanEdit(ply) end
	local privs = TIER_PRIV[tier]
	if not privs then return false end
	if ply.IsListenServerHost and ply:IsListenServerHost() then return true end
	local has = CamiAccess(ply, privs[1])
	if has ~= nil then return has end
	return ply[privs[2]](ply)
end

if CAMI and CAMI.RegisterPrivilege then
	CAMI.RegisterPrivilege({ Name = "TW Menu Edit", MinAccess = "admin", Description = "Edit TW NPC bases, vehicles and zones" })
	CAMI.RegisterPrivilege({ Name = "TW Destructive", MinAccess = "admin", Description = "Remove TW bases and units, end wars, rebuild TW navigation" })
	CAMI.RegisterPrivilege({ Name = "TW Debug", MinAccess = "superadmin", Description = "TW debug and live testing tools" })
end

if SERVER then
	for _, netName in pairs(TW.Net) do util.AddNetworkString(netName) end
end
