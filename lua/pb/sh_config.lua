-- Shared configuration: convars, roles, difficulty tables, net message names.

local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)
local QUIET_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED)

-- The settings registry (review P2-1): every server setting is a Var here. PB.CVInfo[name] holds its metadata for the
-- menu and the docs: Default, Help, Min, Max, Group (GROUP_OF: the menu's Rules tab) and Apply (APPLY_OF; "live": read
-- on use; "new": applies to what is created next; "rebuild": needs a rebuild). A perf, debug or maintenance setting
-- changes without the chat line FCVAR_NOTIFY shows every player.
local GROUP_OF, APPLY_OF = {}, {}
for group, names in pairs({
	war = { "enabled", "max_units", "spawn_interval", "engage_range", "resupply", "resupply_radius", "wreck_time", "min_players",
		"bypass_player_check", "banter", "banter_gap", "comeback", "war_rounds", "map_scale", "battle_mass" },
	zones = { "spawn_exclusion", "zone_count", "zone_radius", "capture_time", "safe_zone", "safe_zone_time", "hot_zone", "supply_drop" },
	players = { "players_hostile", "aggro_minutes_per_kill", "aggro_max_minutes", "armed_hostile", "menu_admin_only", "ai_insert_max" },
	infantry = { "infantry", "squads_per_base", "squad_size", "infantry_engine", "max_npcs", "soldier_acf_damage", "infantry_damage",
		"squad_mixed_at", "at_filler", "at_range", "at_cooldown", "at_squads_per_base", "at_squad_size", "at_launchers", "at_squad_price",
		"at_ammo", "at_pen", "at_speed", "at_turn", "at_aim_error" },
	perf = { "fake_drive", "render_trim", "detail_lod", "fake_drive_unseen", "soldier_fake_walk", "unseen_rescue", "unit_sleep",
		"ghost_travel", "budget_ms", "governor", "vnav" },
	debug = { "debug_draw", "debug_record" },
	maintenance = { "nav_source", "compat_patches" },
}) do for _, name in ipairs(names) do GROUP_OF[name] = group end end
for _, name in ipairs({ "spawn_exclusion", "zone_radius", "zone_count", "squad_size", "at_squad_size", "at_launchers", "at_ammo",
	"infantry_engine" }) do APPLY_OF[name] = "new" end
APPLY_OF.nav_source = "rebuild"
local QUIET = { perf = true, debug = true, maintenance = true }

PB.Convars = PB.Convars or {}
PB.CVInfo = PB.CVInfo or {}
local function Var(name, default, help, min, max)
	local group = GROUP_OF[name]
	local convar = CreateConVar("pb_" .. name, tostring(default), QUIET[group] and QUIET_FLAGS or SHARED_FLAGS, help, min, max)
	PB.Convars[name] = convar
	PB.CVInfo[name] = { Default = default, Help = help, Min = min, Max = max, Group = group, Apply = APPLY_OF[name] or "live" }
	return convar
end

PB.CV = {
	Enabled        = Var("enabled", 1, "Master switch for PB NPC bases (0 pauses all AI and production).", 0, 1),
	MaxUnits       = Var("max_units", 4, "Global cap on live PB vehicles, shared fairly between the bases (low by default: average servers lag first).", 0, 128),
	SpawnInterval  = Var("spawn_interval", 20, "Minimum seconds between any two vehicle pastes (spreads paste hitches).", 1, 120),
	Exclusion      = Var("spawn_exclusion", 2500, "Default radius (units) around a base that is never a capture zone and is a safe zone.", 500, 20000),
	ZoneCount      = Var("zone_count", 7, "Auto-generated capture zones per map; a war whose bases stand more than 11000 u apart gets more, up to twice this.", 0, 26),
	ZoneRadius     = Var("zone_radius", 650, "Default capture radius of a zone.", 150, 4000),
	CaptureTime    = Var("capture_time", 25, "Seconds for one vehicle to fully capture a neutral zone.", 3, 600),
	EngageRange    = Var("engage_range", 9000, "Max range (units) at which PB vehicles without a real gun engage targets (vehicles with one engage at any range they can see).", 1000, 60000),
	PlayersHostile = Var("players_hostile", 0, "1 = players without a faction are always targets. 0 = friendly until they attack a faction (see pb_aggro_*).", 0, 1),
	AggroMinutes   = Var("aggro_minutes_per_kill", 1, "Minutes a player stays an enemy of a faction per kill against it (attacking without a kill = one step).", 0, 60),
	AggroMax       = Var("aggro_max_minutes", 5, "Cap on how long a provoked faction stays hostile to a player.", 0, 120),
	Infantry       = Var("infantry", 1, "1 = bases field NPC infantry squads that escort their armor (0 stops new squads; squads already out keep their last orders until they die).", 0, 1),
	SquadsPerBase  = Var("squads_per_base", 2, "Rifle squads each base keeps alive (anti-tank teams: pb_at_squads_per_base); a base that can field no vehicle here keeps two more per empty vehicle slot, up to 8.", 0, 8),
	SquadSize      = Var("squad_size", 3, "Soldiers per infantry squad.", 1, 8),
	InfantryEngine = Var("infantry_engine", 0, "Infantry body: 0 = HL2 engine NPCs, 1 = PB's lightweight NextBot soldiers (no engine AI, client-side corpses).", 0, 1),
	MaxNPCs        = Var("max_npcs", 12, "Global cap on live PB infantry NPCs.", 0, 200),
	SafeZone       = Var("safe_zone", 1, "1 = spawn protection: a vehicle or soldier inside its own base radius cannot be damaged and does not fire for safe_zone_time s after it spawns, or until it first leaves.", 0, 1),
	SafeZoneTime   = Var("safe_zone_time", 20, "Seconds of spawn protection inside the own base radius (safe_zone 1); after that, or once it leaves, it can be hurt anywhere.", 0, 300),
	Resupply       = Var("resupply", 1, "1 = every base is a supply depot, and so is every zone a base holds uncontested: a vehicle parked by a base (or in a zone) whose side it is not at war with is repaired, rearmed and refuelled for free (not while under fire).", 0, 1),
	ResupplyRadius = Var("resupply_radius", 600, "Radius (units) around a base's HQ that counts as its supply depot.", 100, 5000),
	FakeDrive      = Var("fake_drive", 0, "1 = PB moves its vehicles itself (speed, climbing and turning from each vehicle's engine, mass and tracks), following the ground, instead of physics: they cannot wedge, flip or sink, and cost no physics.", 0, 1),
	RenderTrim     = Var("render_trim", 0, "1 = a PB vehicle with a visual mesh stops drawing the physical props under it (a dupe drawn twice). Faster; a badly built dupe can lose visible parts.", 0, 1),
	DetailLod      = Var("detail_lod", 0, "1 = PB vehicles farther than 4000 units from every player stop drawing small parts (bolts, hatches, track links). Faster; treads vanish at range.", 0, 1),
	FakeUnseen     = Var("fake_drive_unseen", 0, "1 = vehicles no player can see are moved by PB instead of physics (faster; physics is most of a vehicle's cost). Opt-in: a faked vehicle can look wrong when it comes into view.", 0, 1),
	SoldierFakeWalk = Var("soldier_fake_walk", 0, "1 = soldiers no player can see are slid along their path instead of walking (faster). Opt-in: they can end up above or below the ground.", 0, 1),
	UnseenRescue   = Var("unseen_rescue", 0, "1 = a stuck vehicle nobody can see is lifted to the next clear spot on its route instead of being recycled. Opt-in: it is a teleport.", 0, 1),
	UnitSleep      = Var("unit_sleep", 1, "1 = a parked vehicle with nothing to do freezes, stops its engines and turrets and thinks once a second (wakes on orders, targets, hits).", 0, 1),
	GhostTravel    = Var("ghost_travel", 0, "1 = a vehicle travelling on a known route with no enemy and no player within ~7000 u moves frozen along it (no physics, engine or drive cost) and turns real when anyone comes near.", 0, 1),
	BudgetMs       = Var("budget_ms", 2.0, "Server milliseconds per tick the PB scheduler may spend; pastes wait while it runs over 1.5x this.", 0.25, 20),
	WreckTime      = Var("wreck_time", 25, "Seconds a destroyed vehicle wreck stays before cleanup.", 0, 600),
	MinPlayers     = Var("min_players", 1, "Bases only produce vehicles while at least this many players are connected.", 0, 64),
	AdminOnly      = Var("menu_admin_only", 1, "1 = only admins may change bases/vehicles/zones from the PB Menu.", 0, 1),
	ATFiller       = Var("at_filler", 8, "HE filler (kg) of a PB guided missile when ACF cannot build its HEAT warhead (fallback only).", 0.5, 60),
	-- Max 10000: light targets are engaged at 1.5x, and a missile (1900 u/s for 9 s) still reaches 15000 u.
	ATRange        = Var("at_range", 6500, "Base range (units) at which anti-armour infantry launch missiles; the adaptive range uses 0.55-1x of it, 1.5x against light targets.", 500, 10000),
	SoldierACFDamage = Var("soldier_acf_damage", 4, "Multiplier on ACF damage (rounds, blasts, fragments) dealt to PB infantry.", 0, 20),
	InfantryDamage = Var("infantry_damage", 2, "Multiplier on bullet damage PB infantry deal to each other.", 0, 10),
	ArmedHostile   = Var("armed_hostile", 1, "1 = a player contraption with loaded ACF ammo is a target for every faction its owner has not joined.", 0, 1),
	ATCooldown     = Var("at_cooldown", 12, "Base seconds between launches from one anti-armour soldier; the adaptive cadence scales it about 0.4-2.4x by results and target value.", 1, 60),
	-- Anti-tank teams: their own squad type, bought separately while enemy armour is known.
	ATSquads       = Var("at_squads_per_base", 1, "Anti-tank teams each base keeps alive (bought only while it knows of enemy vehicles).", 0, 6),
	ATSquadSize    = Var("at_squad_size", 2, "Soldiers per anti-tank team.", 1, 6),
	ATLaunchers    = Var("at_launchers", 1, "Soldiers in an anti-tank team who carry launchers; the rest are riflemen guarding them.", 1, 6),
	ATSquadPrice   = Var("at_squad_price", 90, "Points an anti-tank team costs its base (a rifle squad costs 45).", 0, 1000),
	ATAmmo         = Var("at_ammo", 3, "Missiles each anti-tank soldier carries; when they run out he fights as a rifleman (0 = unlimited).", 0, 50),
	ATPen          = Var("at_pen", 400, "Anti-tank warhead: the ACF HEAT round (among ACF's rocket and missile specs) whose penetration is nearest this many mm.", 50, 1000),
	ATSpeed        = Var("at_speed", 1900, "Anti-tank missile speed (u/s); its reach is this x 30 s.", 500, 5000),
	ATTurn         = Var("at_turn", 35, "Anti-tank missile guidance turn rate (degrees per second): lower misses fast or close targets more.", 5, 180),
	ATAimError     = Var("at_aim_error", 1, "Gunner aim error (degrees): each missile is steered up to this far off the target's line (misses grow with range).", 0, 10),
	MixedAT        = Var("squad_mixed_at", 0, "1 = rifle squads also carry one or two anti-tank soldiers (the older mixed squads), as well as the teams.", 0, 1),
	Debug          = Var("debug_draw", 0, "Draw PB paths/targets with debugoverlay (listen/singleplayer). (pb_debug is the debug status command.)", 0, 1),
	BattleMass     = Var("battle_mass", 3, "An event battle (pb_war_start battle, or Start a battle in the menu) fields this many times the usual soldiers and squads (never more than the biggest map already does) with every vehicle slot filled, all deployed at once. The lag governor still shrinks it on a struggling server.", 1, 6),
	MapScale       = Var("map_scale", 1, "1 = war size follows map size: the vehicle, soldier, squad and zone numbers are these settings on a map about 10000 units across, fewer on a smaller map and up to 3x on a bigger one (infantry only on a map too small to drive on). Vehicles stop at 6 in all however big the map, unless pb_max_units is set higher. 0 = exactly as set.", 0, 1),
	BypassPlayer   = Var("bypass_player_check", 1, "1 = PB vehicles may fire without a seated player (ACF crew rules still apply).", 0, 1),
	CompatPatches  = Var("compat_patches", 1, "1 = PB's compatibility patches over ACF and prop protection are active (README: What PB changes outside itself). 0 removes them within 15 s; PB's owner-less vehicles may then fail to spawn or take no damage.", 0, 1),
	NavSource      = Var("nav_source", "auto", "Navigation source: auto, navmesh, ain or grid (rebuild with pb_nav_rebuild)."),
	Governor       = Var("governor", 1, "1 = while the server is lagging PB fields fewer vehicles and soldiers, pastes less often and gives its scheduler less time; it eases back as the server recovers.", 0, 1),
	VNav           = Var("vnav", 1, "1 = vehicles route on PB's own vehicle lanes (built once per map, cached).", 0, 1),
	Banter         = Var("banter", 1, "1 = the generals trash-talk each other on the HUD radio feed; each line signals what that general just decided.", 0, 1),
	BanterGap      = Var("banter_gap", 20, "Seconds at least between two lines from the same general (important ones: 8).", 3, 600),
	HotZone        = Var("hot_zone", 300, "Seconds each hot zone lasts: the war names one contested zone every side values twice, announced, then moves it on; 0 = off.", 0, 1800),
	SupplyDrop     = Var("supply_drop", 250, "Supply in the crate dropped into each new hot zone, for the first side to reach it uncontested; 0 = no drops.", 0, 5000),
	WarRounds      = Var("war_rounds", 1, "A side that holds three quarters of the zones for 3 minutes wins the day; the war then starts over with the campaign's sides. 0 = the war never ends by itself.", 0, 1),
	Comeback       = Var("comeback", 1, "How strongly a side that is well behind earns more (up to +75% income) and one far ahead pays upkeep for holding so much (down to -15%); 0 = off.", 0, 1),
	DebugRecord    = Var("debug_record", 0, "1 = PB flight recorder, invariant checks and black-box dumps (see pb_debug_status).", 0, 1),
	InsertMax      = Var("ai_insert_max", 2, "How many of their own vehicles each player may give to the PB AI at once.", 0, 8),
}

-- Infantry kinds a base can field, in the order bases take them by default; the menu offers them by Label. The
-- server's spawn data for each is sv_infantry.lua Inf.Kinds (infantry_kinds_test: every Id has one).
PB.InfantryKinds = {
	{ Id = "combine", Label = "Combine soldiers" },
	{ Id = "rebels", Label = "Rebels" },
	{ Id = "police", Label = "Metro police" },
}

-- Each player's own settings (HUD, sound): metadata in PB.ClientCVInfo on both realms, the convar only on the client
-- (PB.ClientCV; nil on the server). UserInfo: the server may read it from the player.
PB.ClientCVInfo = PB.ClientCVInfo or {}
local function ClientVar(name, default, help, userInfo, min, max, opts)
	PB.ClientCVInfo[name] = { Default = default, Help = help, Min = min, Max = max, Group = (opts and opts.Group) or "hud" }
	if CLIENT then return CreateClientConVar("pb_" .. name, tostring(default), true, userInfo, help, min, max) end
end

PB.ClientCV = {
	Hud           = ClientVar("hud", 1, "Show the PB HUD (minimal by default: zone markers). 0 also keeps the war's news out of your chat; messages about your own actions still show.", true),
	HudUnits      = ClientVar("hud_units", 0, "Show PB unit markers and labels.", true),
	HudTactics    = ClientVar("hud_tactics", 0, "Label every PB vehicle with the tactic it is using (engaging, overwatch, hull-down, staging...).", true),
	HudScores     = ClientVar("hud_scores", 0, "Show the PB scoreboard.", false),
	SpotKey       = ClientVar("spot_key", 109, "Key code that spots the enemy in your sights for your side (default 109, middle mouse; 0 = off).", true, 0, 512),
	HudFeed       = ClientVar("hud_feed", 0, "Show the PB kill feed, top left (PB soldier deaths never appear in GMod's own kill feed).", true),
	HudIntel      = ClientVar("hud_intel", 0, "Show faction intel: the generals' banter (what each side just decided) and which factions treat you as an enemy, and for how long.", true),
	HudRings      = ClientVar("hud_rings", 0, "Draw capture-zone rings on the ground.", false),
	HudScale      = ClientVar("hud_scale", 1, "Size of the PB HUD text and markers (0.75 - 2).", false, 0.75, 2),
	HudColorBlind = ClientVar("hud_colorblind", 0, "Colour-blind safe faction colours on the PB HUD (Okabe-Ito palette).", false),
	Ambience      = ClientVar("ambience", 1, "Hear and see distant PB battles (directional, delayed by the speed of sound).", true, nil, nil, { Group = "sound" }),
	Stingers      = ClientVar("stingers", 1, "Radio stinger when your side takes or loses a zone, or a zone near you changes hands.", true, nil, nil, { Group = "sound" }),
	BattleCamDead = ClientVar("battlecam_dead", 0, "1 = while you are dead, the camera follows the war's hottest fight until you respawn (pb_battlecam toggles it any time). Off by default: the gamemode's own death camera stays.", false),
	ChatTitles    = ClientVar("chat_titles", 0, "1 = chat lines show each player's PB career title. Off by default: PB then leaves every chat line to the gamemode and other addons.", false),
	Radio         = ClientVar("radio", 1, "Hear your side's radio (contact, unit down, displacing).", true, nil, nil, { Group = "sound" }),
}

-- Vehicle types: the same type names ACF uses for its bundled public dupes
-- (data_static/acf_public_dupes/*/pack.txt). Traits drive how each type fights:
--   StopToShoot  halt briefly for an accurate main-gun shot
--   Angle        hull angle offset (deg) presented to the threat while holding (0 = nose on)
--   Standoff     hold and shoot once a visible target is farther than this (units); 0 = never
--   Flank        weight of the "avoid known enemies" path penalty (higher = wider flanks)
--   Capturer     preferred for fast, uncontested captures
-- A base's own settings (the menu's Bases form, pb_base ApplyConfig): { min, max } for the form's sliders and the
-- server's clamp (sv_netcheck.lua NC.CleanConfig), so applying the form never cuts a value saved outside it.
PB.BaseLimits = { Alliance = { 0, 99 }, Difficulty = { 1, 4 }, MaxUnits = { 0, 32 }, Exclusion = { 500, 20000 }, Income = { 0, 10 } }

PB.Types = {
	MBT       = { Label = "Main Battle Tank", StopToShoot = true,  Angle = 25, Standoff = 0,    Flank = 1.2, Capturer = false },
	LT        = { Label = "Light Tank",       StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 3.0, Capturer = true },
	IFV       = { Label = "Infantry Fighting Vehicle", StopToShoot = false, Angle = 15, Standoff = 0, Flank = 2.0, Capturer = true },
	SPG       = { Label = "Self-Propelled Gun", StopToShoot = true, Angle = 0, Standoff = 2500, Flank = 2.0, Capturer = false },
	AA        = { Label = "Anti-Air",         StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 2.0, Capturer = false },
	Transport = { Label = "Transport",        StopToShoot = false, Angle = 0,  Standoff = 0,    Flank = 4.0, Capturer = true },
}
PB.TypeOrder = { "MBT", "LT", "IFV", "SPG", "AA", "Transport" }

-- Spellings seen in ACF pack metadata -> canonical type.
PB.TypeAliases = { ["light tank"] = "LT", lt = "LT", mbt = "MBT", ifv = "IFV", spg = "SPG", aa = "AA", spaa = "AA", transport = "Transport", apc = "Transport" }

local Types, Aliases = PB.Types, PB.TypeAliases

function PB.NormalizeType(typeName)
	if not isstring(typeName) then return end
	if Types[typeName] then return typeName end
	return Aliases[string.lower(typeName)]
end

function PB.TypeTraits(typeName)
	return Types[typeName] or Types.MBT
end

-- Difficulty tiers. Aim error is in degrees of cone at full unsettled error.
PB.Difficulty = {
	[1] = { Name = "Recruit", AimError = 3.0, Settle = 4.0, Reaction = 1.6, Lead = 0.5, Income = 0.75, Angling = false, Flank = false, Weakspot = false, HullDown = false, Retreat = 0.0 },
	[2] = { Name = "Regular", AimError = 1.6, Settle = 3.0, Reaction = 1.0, Lead = 0.8, Income = 1.00, Angling = false, Flank = true,  Weakspot = false, HullDown = true , Retreat = 0.25 },
	[3] = { Name = "Veteran", AimError = 0.8, Settle = 2.0, Reaction = 0.6, Lead = 1.0, Income = 1.15, Angling = true,  Flank = true,  Weakspot = true,  HullDown = true , Retreat = 0.30 },
	[4] = { Name = "Ace",     AimError = 0.35, Settle = 1.2, Reaction = 0.3, Lead = 1.0, Income = 1.35, Angling = true,  Flank = true,  Weakspot = true,  HullDown = true , Retreat = 0.35 },
}
--- The difficulty entry a base fights at now (it can change mid-war: the automatic difficulty, sv_war.lua).
function PB.DiffOf(base) return PB.Difficulty[math.Clamp(base:GetDifficulty(), 1, 4)] end

PB.Net = {
	Cmd   = "pb_cmd",    -- client -> server menu commands
	State = "pb_state",  -- server -> client menu snapshot
	Units = "pb_units",  -- server -> client compact unit markers for the HUD
	Note  = "pb_note",   -- server -> client notifications
	Feed  = "pb_feed",   -- server -> client kill feed (merged, 2 Hz)
	Amb   = "pb_amb",    -- server -> client distant battle events (sv_ambience.lua)
	Zone  = "pb_zone",   -- server -> client capture stinger (2 bits: gained / lost / nearby)
	Bark  = "pb_bark",   -- server -> client a radio bark from the player's own side (2 bits: contact / unit down / displacing)
	Aggro = "pb_aggro",  -- server -> client the factions hostile to this player and until when (HUD countdown)
	Say   = "pb_say",    -- server -> client a general's banter line (HUD radio feed, not chat)
	Strike = "pb_strike_fx", -- server -> client a strike landing (sv_strike.lua): kind, x, y, radius, seconds (war map)
}

--- Player-facing text (localization): the phrase "pb.<Key>" from resource/localization/<language>/pb_npc_bases.properties
--- on the client, else Default (English); extra arguments are formatted into it. The client looks each key up once per
--- language (gmod_language) and keeps it: the HUD card, battle cam and war map draw their text every frame. Capped:
--- keys come from PB's own tables, so the cap only guards against a leak.
local Phrase, PhraseLang, PhraseN, CACHE_MAX = {}, nil, 0, 1024
function PB.L(key, default, ...)
	local text = default
	if CLIENT and language and language.GetPhrase then
		local langConvar = GetConVar and GetConVar("gmod_language")
		local lang = langConvar and langConvar:GetString() or ""
		if lang ~= PhraseLang or PhraseN >= CACHE_MAX then Phrase, PhraseLang, PhraseN = {}, lang, 0 end
		local phrase = Phrase[key]
		if phrase == nil then
			local name = "pb." .. key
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

--- Menu text keyed by its own English wording: the phrase "pb.menu.<slug of Text>" (dev/tools/l10n.py writes the English
--- file from the literal strings in cl_menu.lua, with the same slug rule: lower case, runs of other characters to "_",
--- at most 60 characters).
function PB.LSlug(text)
	return (text:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""):sub(1, 60))
end
local Slug, SlugN = {}, 0 -- [English text] = its phrase key (the slug is the same in every language)
function PB.LT(text, ...)
	local key = Slug[text]
	if not key then
		if SlugN >= CACHE_MAX then Slug, SlugN = {}, 0 end
		key = "menu." .. PB.LSlug(text)
		Slug[text], SlugN = key, SlugN + 1
	end
	return PB.L(key, text, ...)
end

-- Tactic words for the HUD's tactics labels (pb_hud_tactics): sent as a 5-bit index into this list (0 = none), so the
-- order of entries is the wire format; at most 31.
PB.Tactics = { "engaging", "breaking contact", "overwatch", "bounding", "hull-down", "to hull-down", "assault", "staging",
	"pressure", "defending", "reserve", "evading", "holding", "fire support", "stuck", "scouting", "moving", "column", "mounted" }
PB.TacticIdx = {}
for index, word in ipairs(PB.Tactics) do PB.TacticIdx[word] = index end

PB.ZoneNames = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett",
	"Kilo", "Lima", "Mike", "November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform",
	"Victor", "Whiskey", "X-ray", "Yankee", "Zulu" }

function PB.CanEdit(ply)
	if game.SinglePlayer() then return true end
	if not IsValid(ply) then return true end -- server console
	if not PB.CV.AdminOnly:GetBool() then return true end
	if CAMI and CAMI.PlayerHasAccess then
		local has = CAMI.PlayerHasAccess(ply, "PB Menu Edit", nil)
		if has ~= nil then return has end
	end
	return ply:IsAdmin()
end

--- Who may run a PB command or menu action. Tiers:
---   info         anyone (read-only status)
---   edit         PB.CanEdit: build and change bases, vehicles, zones, settings (pb_menu_admin_only 0 opens it to all)
---   destructive  remove or despawn things, end a war, rebuild navigation: listen host or admin ("PB Destructive")
---   debug        debug and live tools: listen host or superadmin ("PB Debug")
--- pb_menu_admin_only relaxes only edit. The server console and singleplayer may do everything.
local TIER_PRIV = { destructive = { "PB Destructive", "IsAdmin" }, debug = { "PB Debug", "IsSuperAdmin" } }
function PB.Allowed(ply, tier)
	if not IsValid(ply) or game.SinglePlayer() then return true end
	if tier == "info" then return true end
	if tier == "edit" then return PB.CanEdit(ply) end
	local privs = TIER_PRIV[tier]
	if not privs then return false end
	if ply.IsListenServerHost and ply:IsListenServerHost() then return true end
	if CAMI and CAMI.PlayerHasAccess then
		local has = CAMI.PlayerHasAccess(ply, privs[1], nil)
		if has ~= nil then return has end
	end
	return ply[privs[2]](ply)
end

if CAMI and CAMI.RegisterPrivilege then
	CAMI.RegisterPrivilege({ Name = "PB Menu Edit", MinAccess = "admin", Description = "Edit PB NPC bases, vehicles and zones" })
	CAMI.RegisterPrivilege({ Name = "PB Destructive", MinAccess = "admin", Description = "Remove PB bases and units, end wars, rebuild PB navigation" })
	CAMI.RegisterPrivilege({ Name = "PB Debug", MinAccess = "superadmin", Description = "PB debug and live testing tools" })
end

if SERVER then
	for _, netName in pairs(PB.Net) do util.AddNetworkString(netName) end
end
