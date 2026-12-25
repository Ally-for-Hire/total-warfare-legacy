-- Warm-up: pays the first-use costs of the sides in play (models, first spawns) one step a tick, when TW wakes and again
-- for each new side, so a fight pays none of them.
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
for _, pattern in ipairs({ "models/humans/group03/male_%02d.mdl", "models/humans/group03/female_%02d.mdl" }) do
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

--- The factions a new base may take, each with its name: those chosen on somebody's tool, and while no base stands enough
--- of the ones a new war picks (TW.FactionData.Next's order) to make two sides.
function Inf.Coming()
	local out, data = {}, TW.FactionData
	if not data then return out end
	local function Add(faction, name) out[#out + 1] = { Faction = faction, GetFactionName = function() return name end } end
	for id in SortedPairs(TW.Expected or {}) do
		local faction = data.Get(id)
		if faction then Add(faction, faction.Name) end
	end
	while #out < 2 and #TW.ActiveBases() == 0 do
		local faction, name = data.Next(out)
		if not faction then break end
		Add(faction, name)
	end
	return out
end

--- The soldier kinds to make ready: the standing bases' and the coming sides'. A set; nil: unknown, so every kind.
function Inf.InPlay()
	local kinds = {}
	for _, base in ipairs(TW.ActiveBases()) do
		local kind = Inf.KindFor(base)
		if kind then kinds[kind] = true end
	end
	for i, side in ipairs(Inf.Coming()) do
		local kind = side.Faction.Troops and Inf.FactionKind(side.Faction) or side.Faction.Look
		kinds[Inf.Kinds[kind] and kind or Inf.KindOrder[(i - 1) % #Inf.KindOrder + 1]] = true
	end
	return next(kinds) and kinds or nil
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

-- Inf.WarmStats: one row per warm-up NPC ({ Kind, Weapon, Ms }); the probe reports it (cold cost per pair).
Inf.WarmStats = Inf.WarmStats or {}
local Done = {} -- pairs and bodies already spawned once
local function Once(key)
	if Done[key] then return false end
	Done[key] = true
	return true
end

function Inf.Warmup()
	local kinds = Inf.InPlay()
	for _, model in ipairs(Inf.WarmModels(kinds)) do TW.Precache(model) end
	for _, model in ipairs(Inf.MissileModels and Inf.MissileModels() or {}) do TW.Precache(model) end
	if Inf.LAUNCH_SOUND then util.PrecacheSound(Inf.LAUNCH_SOUND) end
	-- Each warhead's ACF round, tuned once (up to 40 ACF CreateSpec calls): otherwise paid at the first impact.
	for _, kind in SortedPairs(Inf.ATKinds or {}) do
		TW.JobNote("warhead " .. tostring(kind))
		if Inf.ATWarheadOf then Inf.ATWarheadOf(kind) end
		coroutine.yield()
	end
	local pos, stats = SpawnPoint(), Inf.WarmStats
	if not pos then stats.NoSpawnPoint = true return end
	for _, pair in ipairs(Inf.WarmPairs(kinds)) do
		local kind, weapon = pair[1], pair[3]
		if Once(tostring(kind) .. "|" .. tostring(weapon)) then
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
	end
	-- One missile body: its entity class is first used here, not by the first launch in a fight.
	if scripted_ents.Get("tw_missile") and Once("tw_missile") then
		local missile = ents.Create("tw_missile")
		if IsValid(missile) then missile:SetPos(pos + Vector(0, 0, 8)) missile:Spawn() missile:Remove() end
	end
end

-- What is not a soldier or a vehicle: building pieces, rigs, crates, mines.
local function WarmProps()
	local props, bodies = {}, {}
	for _, list in SortedPairs(TW.WarmProps) do AddModels(props, {}, list) end
	for _, list in SortedPairs(TW.WarmBodies) do AddModels(bodies, {}, list) end
	for _, model in ipairs(props) do TW.Precache(model) end
	for _, model in ipairs(bodies) do
		TW.Precache(model)
		local ent = Once(model) and util.IsValidModel(model) and ents.Create("prop_physics")
		if ent and IsValid(ent) then
			TW.JobNote("body " .. model)
			ent:SetModel(model)
			ent:Spawn()
			ent:Remove()
			coroutine.yield()
		end
	end
end

--- Starts the warm-ups for what is in play now. Squads wait for inf_warmup (Inf.SpawnSquad); nothing waits for the others.
--- tw_preload 0 (short test runs only): nothing is loaded ahead and each first load freezes the game. Never measure so.
function Inf.Prepare()
	if not TW.CV.Preload:GetBool() then return end
	TW.Job("inf_warmup", Inf.Warmup)
	TW.Job("veh_warmup", TW.Vehicles.Warmup)
	TW.Job("prop_warmup", WarmProps)
end

local function PrepareSoon() timer.Create("TW_Prepare", 0.5, 1, Inf.Prepare) end -- a base's faction is set just after it is created
TW.OnWake("prepare", PrepareSoon)
hook.Add("OnEntityCreated", "TW_Prepare", function(ent)
	if IsValid(ent) and ent:GetClass() == "tw_base" then PrepareSoon() end
end)
