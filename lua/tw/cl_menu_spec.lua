-- The Settings area's plan (cl_menu_settings.lua draws it): one page per registry group (sh_config.lua TW.CVInfo and
-- TW.ClientCVInfo), each setting's short title and hint, and the control that fits its value. Pure data and lookups, no
-- panels, so dev/tests/menu_spec_test.lua checks that every registered setting has exactly one row. A new setting needs
-- only its line in L below; its page comes from its group. Titles are English and translated when drawn (LT).
TW = TW or {}
local S = {}
TW.MenuSpec = S

S.Pages = {
	{ Id = "main", Realm = "server", Section = "main", Label = "The game", Note = "Hard limits and broad strokes; TW sets the rest" },
	{ Id = "war", Realm = "server", Label = "War", Note = "How the war is fought" },
	{ Id = "territory", Realm = "server", Label = "Territory", Note = "Where the war is fought" },
	{ Id = "infantry", Realm = "server", Label = "Infantry", Note = "Squads and soldiers" },
	{ Id = "at", Realm = "server", Label = "Anti-tank", Note = "Teams that hunt armour" },
	{ Id = "world", Realm = "server", Label = "World", Note = "Memory, the director and the generals" },
	{ Id = "access", Realm = "server", Label = "Access", Note = "Who may do what" },
	{ Id = "perf", Realm = "server", Label = "Performance", Note = "Shortcuts are opt-in" },
	{ Id = "maintenance", Realm = "server", Label = "Maintenance", Note = "Navigation and compatibility" },
	{ Id = "debug", Realm = "server", Label = "Debug", Note = "For finding faults" },
	{ Id = "hud", Realm = "client", Label = "HUD", Note = "Just for you" },
	{ Id = "sound", Realm = "client", Label = "Sound", Note = "Just for you" },
	{ Id = "camera", Realm = "client", Label = "Camera and view", Note = "Just for you" },
}

S.Choices = { nav_source = { "auto", "navmesh", "ain", "grid" } }
S.Keys = { spot_key = true }
-- The main page reads in this order; every other page keeps registry order.
S.Order = { performance = 0, max_npcs = 1, max_units = 2, pace = 3, lethality = 4, player_role = 5, enabled = 8, war_rounds = 9 }
S.Dec = { battle_mass = 1, at_aim_error = 1, soldier_vehicle_damage = 1, infantry_damage = 1, at_filler = 1 }

local L = {}
S.Label = L
L.performance = { "Performance", "1 Low, 2 Medium, 3 High: how many battles play at once and how much background the world keeps; actions and their speed never change" }
L.enabled = { "TW enabled", "Master switch: off pauses every TW army" }
L.pace = { "Pace", "Slow and deliberate to frantic; sets arrivals, rocket cadence and battle size" }
L.lethality = { "Lethality", "Forgiving to brutal; sets damage, rocket aim and penetration" }
L.player_role = { "You in the war", "0 neutral, 1 fair game, 2 hunted" }
L.living_world = { "Living world", "Set by Performance: bare war to a world with memory, a director, banter and settlements" }
L.spectacle = { "Spectacle or smoothness", "Set by Performance: how long wrecks stay and whether vehicles draw every prop" }
L.max_units = { "Vehicles at most", "A true ceiling, shared fairly between the sides" }
L.spawn_interval = { "Seconds between vehicle spawns" }
L.engage_range = { "Engagement range (units)" }
L.resupply = { "Bases repair, rearm and refuel", "Park by a friendly base; not while under fire" }
L.resupply_radius = { "Depot radius (units)" }
L.wreck_time = { "Wreck cleanup (s)" }
L.min_players = { "Players needed before bases produce" }
L.bypass_player_check = { "Vehicles fire without a seated player", "The vehicle mod's crew rules still apply" }
L.hunt_players = { "Hunt players on no side", "Every side shoots and hunts a player who has not joined one" }
L.rival = { "The Rival", "Your enemy studies your war vehicle, builds its counter and hunts you" }
L.player_friend = { "Players are friends", "No side targets you on foot; in a war vehicle your side's enemies do. Nearby squads fight beside you and back your pushes" }
L.war_rounds = { "Days end in a win", "Hold three quarters of the regions for 3 minutes; the war then starts over" }
L.map_scale = { "War size follows map size", "Fewer units on small maps; up to 3x the infantry and 6 vehicles on big ones" }
L.battle_mass = { "Battle size (x the usual infantry)" }
L.vehicle_livery = { "Vehicles wear their side's colour", "Bundled and generated vehicles; your own dupes keep their look" }
L.vehicle_gen = { "Vehicle generator", "1 = today's generator; 2 = packed-design tanks (applies to the vehicles created next)" }
L.builder = { "Purpose-built vehicles", "On: tanks, fighting vehicles, carriers and the Rival's hunters are designed from their purpose; off: the generator above" }
L.req_drop = { "Points in an assault's crate", "Dropped into each region a side assaults" }
L.req_cap = { "Most requisition a side can bank", "ACF AAS uses 500; lower makes every vehicle matter more" }
L.req_income = { "Requisition a minute before ground", "ACF AAS pays 25 to 50 a minute; held ground pays on top of this" }
L.arrive = { "War starts when you arrive", "1 starts a war by itself on a new map, 2 also for bots and dedicated servers (testing)" }
L.haul = { "Crews carry fort cover", "On: a fort's cover is carried to its place and fixed by the crew; off: it rises out of the ground" }
L.factions = { "Faction order for new bases", "Faction ids, comma separated; empty = the shipped order" }
L.spawn_exclusion = { "Default base safe radius" }
L.territory_layer = { "Territory on a fixed height", "Off: on the surface; Use my height below sets both" }
L.territory_layer_z = { "Territory height" }
L.safe_zone = { "Base safe zones", "No damage and no firing inside a side's own base" }
L.safe_zone_time = { "Safe-zone protection (s)", "After a spawn, or until it first leaves" }
L.infantry = { "Bases field infantry squads" }
L.squads_per_base = { "Squads per base" }
L.squad_size = { "Soldiers per squad" }
L.infantry_engine = { "Lightweight soldiers", "Off: HL2 engine NPCs" }
L.max_npcs = { "Soldiers at most", "A true ceiling; war size scales inside it" }
L.legion_cap = { "Units from other mods per base" }
L.legion_real = { "Units from other mods at once", "All sides together" }
L.soldier_vehicle_damage = { "Vehicle weapons vs soldiers (x)" }
L.infantry_damage = { "Soldier bullets vs soldiers (x)" }
L.ways = { "Soldiers find their own way", "Over floors, ledges, gaps and ladders instead of the navmesh" }
L.foreign = { "Fight other NPCs and NextBots", "Zombie-survival maps, spawned NPCs" }
L.mind_trace = { "Mind: trace movement orders", "Dev: record every movement order a soldier gets and who gave it" }
L.mind = { "Squads that think for themselves", "How many squads decide by the Total Warfare mind; 0 none" }
L.infantry_command = { "Generals command infantry", "In a war without vehicles each side scouts, masses, strikes or refuses; off: every squad acts on its own" }
L.squad_mixed_at = { "Rifle squads carry launchers too", "The older mixed squads" }
L.at_filler = { "Fallback missile filler (kg)" }
L.at_range = { "Missile range (units)" }
L.at_cooldown = { "Seconds between launches" }
L.at_squads_per_base = { "Anti-tank teams per base", "Bought only while enemy armour is known" }
L.at_squad_size = { "Soldiers per team" }
L.at_launchers = { "Launchers per team" }
L.at_squad_price = { "Team price (points)", "A rifle squad costs 45" }
L.at_ammo = { "Missiles per soldier", "0 = unlimited" }
L.at_pen = { "Warhead penetration" }
L.at_speed = { "Missile speed (u/s)" }
L.at_turn = { "Missile turn rate (degrees/s)" }
L.at_aim_error = { "Gunner aim error (degrees)" }
L.memory = { "Battlefield memory", "Chronicle, place names, hulks, scorch marks and ruins" }
L.memory_hulks = { "Hulks left standing" }
L.reason = { "Squad leaders show who they are", "Name and purpose over each squad leader; 2 also greets bots (testing)" }
L.director = { "The director", "A side's radio talking about the places the war has changed" }
L.drama = { "Staged battles and horror", "Set pieces, routs, the wounded and dying, dread" }
L.colony = { "Factions build settlements", "Each base founds a settlement and builds it up" }
L.banter = { "Generals' banter" }
L.banter_gap = { "Seconds between a general's lines" }
L.menu_admin_only = { "Only admins change the war", "Bases, vehicles and regions from this menu" }
L.ai_insert_max = { "Vehicles each player may give the AI" }
L.preload = { "Load the war's models at map load", "Off: the map loads about a minute sooner and each model freezes the game the first time it is used" }
L.render_trim = { "Hide props under visual meshes", "Faster; a badly built dupe can lose visible parts" }
L.unseen_rescue = { "Lift stuck vehicles nobody sees", "A teleport, only out of every player's sight" }
L.vnav = { "Vehicle lanes", "Built once per map, then cached" }
L.nav_source = { "Navigation source", "Rebuild navigation to apply" }
L.compat_patches = { "Compatibility patches", "Over the vehicle mod and prop protection" }
L.debug_draw = { "Debug overlay", "Paths and aim lines" }
L.debug_record = { "Flight recorder", "Invariant checks and black-box dumps" }
L.task_popups = { "Background work pop-ups", "Builds, reloads and measurements, with time and result" }
L.debug_print = { "Console notes", "TW's startup, navigation and war notes in the console; errors always show" }
L.hud = { "War HUD", "Regions, vehicles, scores and the radio" }
L.hud_units = { "Vehicle markers" }
L.hud_tactics = { "Tactic labels", "Overwatch, hull-down, staging..." }
L.chat_news = { "War news in chat", "Debug: zone, offensive and supply lines also go to chat" }
L.hud_scores = { "Scoreboard", "While you hold the scoreboard key" }
L.spot_key = { "Spot key", "Marks the enemy in your sights for your side" }
L.hud_feed = { "Kill feed" }
L.hud_intel = { "Faction intel", "Generals' banter" }
L.hud_scale = { "HUD size" }
L.hud_colorblind = { "Colour-blind safe colours" }
L.world_markers = { "Floating markers", "Base name tags, building beacons and place names over the world" }
L.hud_holo = { "Projected HUD", "Plates in the world over what they describe" }
L.hud_calm = { "Reduced motion", "No flicker, tearing or sliding" }
L.hud_contrast = { "High contrast", "Solid backing behind every word" }
L.hud_notice_time = { "Notice time", "Seconds a notice stays after it ends" }
L.hud_notice_pos = { "Notice position", "0 bottom right, 1 top right, 2 bottom left, 3 top centre" }
L.hud_screen_text = { "Screen text", "Kill feed, radio, clock and notices also flat on screen" }
L.chat_titles = { "Career titles in chat", "Replaces the chat line; leave off with other chat addons" }
L.atlas_banner = { "Place names ahead of you", "A place's name and history appear as you walk into it" }
L.reason_tags = { "Squad leader tags", "Who each squad leader is and why he is there" }
L.rival_readout = { "The Rival's readout", "0 never, 1 full on foot and a short card in a seat, 2 always full" }
L.ambience = { "Distant battles", "Hear and see fighting far away" }
L.radio = { "Side radio", "Contact, unit down, displacing" }
L.battlecam_dead = { "Battle cam while dead", "Watch the hottest fight until you respawn" }

local function InfoOf(realm) return realm == "client" and (TW.ClientCVInfo or {}) or (TW.CVInfo or {}) end

--- The control a setting's row gets: choice, key, text, toggle or slider.
function S.Kind(name, info)
	if S.Choices[name] then return "choice" end
	if S.Keys[name] then return "key" end
	if type(info.Default) == "string" then return "text" end
	if (info.Min == 0 and info.Max == 1) or (info.Min == nil and info.Max == nil) then return "toggle" end
	return "slider"
end

local function MakeRow(name, info, realm)
	local label = L[name] or {}
	local min, max = info.Min, info.Max
	local fractional = min and max and (math.floor(min) ~= min or math.floor(max) ~= max)
	return { Name = name, Realm = realm, Info = info, Title = label[1] or name, Hint = label[2], Help = info.Help or "",
		Kind = S.Kind(name, info), Min = min, Max = max, Dec = S.Dec[name] or (fractional and 2 or 0), Choices = S.Choices[name] }
end

--- The rows of page Id, in registry order.
function S.Rows(id)
	local page
	for _, p in ipairs(S.Pages) do if p.Id == id then page = p end end
	if not page then return {} end
	local rows = {}
	for name, info in pairs(InfoOf(page.Realm)) do
		if info.Group == id then rows[#rows + 1] = MakeRow(name, info, page.Realm) end
	end
	local function Rank(row) return id == "main" and S.Order[row.Name] or row.Info.Order or 0 end
	table.sort(rows, function(a, b) return Rank(a) < Rank(b) end)
	return rows
end

--- Every row whose title or console name holds Query (case ignored) first, then those whose hint or help does; page
--- order within each. Nothing typed finds nothing.
function S.Search(query)
	query = string.lower(string.Trim and string.Trim(query or "") or (query or ""):match("^%s*(.-)%s*$"))
	if query == "" then return {} end
	local first, second = {}, {}
	for _, page in ipairs(S.Pages) do
		for _, row in ipairs(S.Rows(page.Id)) do
			local function Has(text) return text and string.find(string.lower(text), query, 1, true) ~= nil end
			if Has(row.Title) or Has("tw_" .. row.Name) then first[#first + 1] = row
			elseif Has(row.Hint) or Has(row.Help) then second[#second + 1] = row end
		end
	end
	for _, row in ipairs(second) do first[#first + 1] = row end
	return first
end

--- What the menu would miss: settings with no label or no page, and labels for no setting. Empty when whole.
function S.Missing()
	local out, pageOf = {}, {}
	for _, page in ipairs(S.Pages) do pageOf[page.Realm .. ":" .. page.Id] = true end
	local known = {}
	for _, realm in ipairs({ "server", "client" }) do
		for name, info in pairs(InfoOf(realm)) do
			known[name] = true
			if not L[name] then out[#out + 1] = "tw_" .. name .. "(label)" end
			if not pageOf[realm .. ":" .. tostring(info.Group)] then out[#out + 1] = "tw_" .. name .. "(page)" end
		end
	end
	for name in pairs(L) do if not known[name] then out[#out + 1] = "tw_" .. name .. "(unknown)" end end
	table.sort(out)
	return out
end
