-- Infantry warm-up: pays first-use model and NPC spawn costs at map start, one step per tick (split from sv_infantry.lua).
-- Each warm-up soldier is built the way SpawnSoldier builds a real one (the same class: a TW soldier when
-- tw_infantry_engine is 1, else the engine NPC; squad, spawn flags, Activate, every weapon a kind can carry including the
-- anti-armour one), so nothing is first-used by the first real squad. TW soldiers have a first-use cost too: live on
-- gm_construct the first real TW squad cost 1229 ms in one tick before they were warmed.

local IsValid, Vector, SysTime = IsValid, Vector, SysTime
local Inf = TW.Infantry

local function AddModels(models, seen, value)
	if type(value) == "string" then
		if not seen[value] then seen[value], models[#models + 1] = true, value end
	elseif type(value) == "table" then
		for _, model in ipairs(value) do AddModels(models, seen, model) end
	end
end

local function ArchModels(name)
	local arch = TW.Arch and TW.Arch.Get(name)
	return arch and arch.Models
end

-- The engine bodies a kind without its own Models wears, by NPC class.
local STOCK = {
	npc_combine_s = { "models/combine_soldier.mdl", "models/combine_soldier_prisonguard.mdl", "models/combine_super_soldier.mdl" },
	npc_metropolice = { "models/police.mdl" },
	npc_citizen = {},
}
for _, pattern in ipairs({ "models/humans/group03/male_%02d.mdl", "models/humans/group03/female_%02d.mdl", "models/humans/group01/male_%02d.mdl", "models/humans/group01/female_%02d.mdl" }) do
	for i = 1, 9 do STOCK.npc_citizen[#STOCK.npc_citizen + 1] = string.format(pattern, i) end
end

--- Every model the squads of Kinds (a set of kind ids; nil: every kind) can field: each kind's Models or its stock bodies,
--- its creature bodies and its specialists'.
function Inf.WarmModels(kinds)
	local models, seen = {}, {}
	if not kinds then for _, stock in SortedPairs(STOCK) do AddModels(models, seen, stock) end end
	for id, kindDef in SortedPairs(Inf.Kinds) do
		if not kinds or kinds[id] then
			AddModels(models, seen, kindDef.Models or STOCK[kindDef.Class])
			for _, weapon in ipairs(kindDef.Weapons or {}) do AddModels(models, seen, ArchModels(weapon)) end
			for _, special in SortedPairs(kindDef.Special or {}) do
				AddModels(models, seen, special.Model)
				AddModels(models, seen, special.Arch and ArchModels(special.Arch))
			end
			AddModels(models, seen, kindDef.Cover) -- the wall pieces its engineers build (TW.Fort.WallModel checks each one)
		end
	end
	if TW.Fort and TW.Fort.MODEL then AddModels(models, seen, TW.Fort.MODEL) end
	-- props other modules spawn mid-war (TW.WarmProps: name = model, set beside each definition), so none is a first load
	for _, model in SortedPairs(TW.WarmProps or {}) do AddModels(models, seen, model) end
	return models
end

function Inf.WarmPairs(kinds) -- every distinct (kind, weapon) a real squad of Kinds (nil: every kind) can field
	local result, atWeapons = {}, Inf.ATWeapons and Inf.ATWeapons() or {}
	for kind, kindDef in SortedPairs(Inf.Kinds) do
		if not kinds or kinds[kind] then
			local seen = {}
			for _, weapon in ipairs(kindDef.Weapons) do
				if not seen[weapon] then seen[weapon] = true result[#result + 1] = { kind, kindDef, weapon } end
			end
			for _, atWeapon in ipairs(atWeapons) do if not seen[atWeapon] then seen[atWeapon] = true result[#result + 1] = { kind, kindDef, atWeapon } end end
			for _, special in SortedPairs(kindDef.Special or {}) do -- a specialist creature body is spawned like the pairs above
				local arch = special.Arch
				if arch and not seen[arch] and Inf.UseBots() and TW.Arch and TW.Arch.Get(arch) then seen[arch] = true result[#result + 1] = { kind, kindDef, arch } end
			end
		end
	end
	return result
end

--- What is in play on this map: the standing bases' soldier kinds and factions, or with no base yet those of the two
--- armies a new war takes (TW.FactionData.Next's order). Returns the kind set (nil: unknown, so every kind) and factions.
function Inf.InPlay()
	local kinds, factions = {}, {}
	local function Take(kind, faction)
		if kind then kinds[kind] = true end
		if faction then factions[#factions + 1] = faction end
	end
	local data, bases = TW.FactionData, TW.ActiveBases()
	for _, base in ipairs(bases) do Take(Inf.KindFor(base), data and data.ByName(base:GetFactionName())) end
	if #bases == 0 and data then
		local standing = {}
		for i = 1, 2 do
			local faction, name = data.Next(standing)
			if not faction then break end
			standing[i] = { GetFactionName = function() return name end }
			local kind = faction.Troops and Inf.FactionKind(faction) or faction.Look
			Take(Inf.Kinds[kind] and kind or Inf.KindOrder[(i - 1) % #Inf.KindOrder + 1], faction)
		end
	end
	return next(kinds) and kinds or nil, factions
end

-- A player start, else any in-world info_* point (Empire maps have no info_player_*: live emp_blackmountain warmed
-- nothing and its first squad cost ~200 ms at war start), else the map origin when it is in the world.
local function SpawnPoint()
	local start = ents.FindByClass("info_player_start")[1] or ents.FindByClass("info_player_*")[1]
	if IsValid(start) then return start:GetPos() end
	for _, ent in ipairs(ents.FindByClass("info_*")) do
		if IsValid(ent) and util.IsInWorld(ent:GetPos()) then return ent:GetPos() end
	end
	return util.IsInWorld(vector_origin) and Vector(0, 0, 0) or nil
end

-- Already in the engine's model cache (a model another addon or the map loaded), so there is nothing to pay.
local function Loaded(model) return isfunction(util.IsModelLoaded) and util.IsModelLoaded(model) end

-- Inf.WarmStats: one row per warm-up NPC ({ Kind, Weapon, Ms }); the probe reports it (cold cost per pair).
function Inf.Warmup()
	local kinds = Inf.InPlay()
	local models = Inf.WarmModels(kinds)
	for _, model in ipairs(Inf.MissileModels and Inf.MissileModels() or {}) do models[#models + 1] = model end
	if Inf.LAUNCH_SOUND then util.PrecacheSound(Inf.LAUNCH_SOUND) end
	for _, model in ipairs(models) do
		if not Loaded(model) then
			TW.JobNote("precache " .. model)
			if util.IsValidModel(model) then util.PrecacheModel(model) end
			coroutine.yield() -- a model load cannot be split: one a tick
		end
	end
	-- Each warhead's ACF round, tuned once (up to 40 ACF CreateSpec calls): otherwise paid at the first impact.
	for _, kind in SortedPairs(Inf.ATKinds or {}) do
		TW.JobNote("warhead " .. tostring(kind))
		if Inf.ATWarheadOf then Inf.ATWarheadOf(kind) end
		coroutine.yield()
	end
	local pos, stats = SpawnPoint(), {}
	Inf.WarmStats = stats
	if not pos then stats.NoSpawnPoint = true return end
	for _, pair in ipairs(Inf.WarmPairs(kinds)) do
		local kind, weapon = pair[1], pair[3]
		local startedAt = SysTime()
		TW.JobNote("soldier " .. tostring(kind) .. " " .. tostring(weapon))
		local npc = Inf.BuildSoldier(kind, weapon, pos + Vector(0, 0, 8), "tw_warmup") -- the same soldier a squad spawns
		if npc then
			npc:Spawn()
			npc:Activate()
			npc:Remove() -- gone before its first AI think
		end
		stats[#stats + 1] = { Kind = kind, Weapon = weapon, Ms = (SysTime() - startedAt) * 1000 }
		coroutine.yield() -- one kind-weapon pair per tick
	end
	-- One missile body: its entity class is first used here, not by the first launch in a fight.
	if scripted_ents.Get("tw_missile") then
		local missile = ents.Create("tw_missile")
		if IsValid(missile) then missile:SetPos(pos + Vector(0, 0, 8)) missile:Spawn() missile:Remove() end
	end
end

-- A model's first load stalls the game, up to seconds on a cold disk, and cannot be split. So what is in play is loaded
-- at map load, on a listen and a dedicated server alike, and a new army's when its base appears: paid later, the same
-- loads are freezes in the middle of the war.
-- tw_preload 0 (command line, short test runs only): no models are loaded ahead at map load, so a server boots about a
-- minute sooner and pays for each first load in the war instead. Never measure stalls with it off.

-- Spread: true when running as a job (a base added after map load): one model a tick, so a war that starts with four new
-- armies is not one stall of tens of seconds (a dedicated server answers nothing, and a harness reads it as a hang).
function Inf.PreloadSides(spread)
	local wanted = GetConVar and GetConVar("tw_preload")
	if wanted and not wanted:GetBool() then return end
	local startedAt = SysTime()
	local kinds, factions = Inf.InPlay()
	local step = spread and coroutine.yield or nil
	for _, list in ipairs({ Inf.WarmModels(kinds), Inf.MissileModels and Inf.MissileModels() or {} }) do
		for _, model in ipairs(list) do
			if not Loaded(model) then -- first: IsValidModel itself loads the model (1 s or more cold), so it must not run for a loaded one
				if spread then TW.JobNote("precache " .. model) end
				if util.IsValidModel(model) then util.PrecacheModel(model) end
				if step then step() end
			end
		end
	end
	-- With bases on the map, what they can buy (TW.Commander.Roster); a base's faction is found by its name, and a
	-- renamed base matches none, which would mean every enabled design in the library. Before any base: what the
	-- factions a war would pick field.
	local ids
	local bases, roster = TW.ActiveBases(), TW.Commander and TW.Commander.Roster
	if #bases > 0 and roster then
		local seen = {}
		ids = {}
		for _, base in ipairs(bases) do
			for _, entry in ipairs((roster(base))) do
				if entry.ID and not seen[entry.ID] then seen[entry.ID], ids[#ids + 1] = true, entry.ID end
			end
		end
		table.sort(ids)
	else
		ids = TW.Vehicles and TW.Vehicles.FieldedIds and TW.Vehicles.FieldedIds(factions) or {}
	end
	if TW.Vehicles and TW.Vehicles.PrecacheModels then TW.Vehicles.PrecacheModels(factions, step, ids) end
	local names = {}
	for _, faction in ipairs(factions) do names[#names + 1] = tostring(faction.Id or faction.Name) end
	TW.Print(string.format("[TW] preload%s: %s, %d vehicle designs, %.1f s", spread and " (job)" or "", table.concat(names, ","), #ids, SysTime() - startedAt))
	-- What this cost on this machine (a load screen's share), for the developer's folder when there is one.
	if file.IsDir and file.IsDir("tw_live", "DATA") then
		file.Write("tw_live/preload.json", util.TableToJSON({ Map = game.GetMap(), Seconds = SysTime() - startedAt, Dedicated = game.IsDedicated() }))
	end
end

hook.Add("InitPostEntity", "TW_InfantryWarmup", function()
	timer.Simple(0, function() -- after every InitPostEntity hook (the library and factions are seeded in them)
		Inf.PreloadSides()
		TW.Job("inf_warmup", Inf.Warmup)
		TW.Job("veh_warmup", TW.Vehicles.Warmup)
	end)
end)

-- A base added or restored later: its faction is set just after it is created, so look a moment later.
hook.Add("OnEntityCreated", "TW_SidePreload", function(ent)
	if not (IsValid(ent) and ent:GetClass() == "tw_base") then return end
	timer.Create("TW_SidePreload", 0.5, 1, function() TW.Job("side_preload", function() Inf.PreloadSides(true) end) end)
end)
