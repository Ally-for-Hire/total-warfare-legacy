-- Foreign fighters: NPCs and NextBots that are not TW's own (a map's zombies, a zombie-survival wave, anything spawned
-- from the spawn menu). TW soldiers see the hostile ones through the shared grid (sv_grid.lua kind 4) and shoot them, and
-- hostile engine NPCs are told to hate TW soldiers, so a base placed on a survival map fights the horde both ways.
--
-- Hostile means: an engine NPC that hates the players (its own disposition to the first living human), or with no human
-- on the server one of the monster classes below; any NextBot that is not TW's. Friendly HL2 citizens stay friendly.
-- Event driven: an entity is judged when it appears and again every REJUDGE seconds (its disposition can change); the
-- list only changes on creation and removal. Cost per rejudge: O(foreign), no per-tick work.
TW = TW or {}
TW.Foreign = TW.Foreign or { List = {}, Index = {}, Hostile = {} }
local Fo = TW.Foreign

local REJUDGE = 5
local Enabled = TW.CV.Foreign -- tw_foreign (sh_config.lua)

-- Classes hostile to everyone when there is no player to ask (CLASS_* exist only on the server).
local MONSTER = {}
for _, name in ipairs({ "CLASS_ZOMBIE", "CLASS_HEADCRAB", "CLASS_ANTLION", "CLASS_BARNACLE", "CLASS_ALIEN_MONSTER", "CLASS_ALIEN_PREDATOR" }) do
	if _G[name] then MONSTER[_G[name]] = true end
end

local function Ours(ent) return ent.TW_Base ~= nil or ent.TW_Squad ~= nil or ent.TW_Crow ~= nil or ent:GetClass() == "tw_soldier" end

-- Kin: a foreign fighter of a side's own kind is never its enemy (a horde does not fight the map's zombies, the Combine
-- not the map's metrocops). Engine NPCs by their class (Classify), NextBots by their entity class name.
local KIN_CLASSES = {
	zombies = { "CLASS_ZOMBIE", "CLASS_HEADCRAB" },
	antlions = { "CLASS_ANTLION" },
	combine = { "CLASS_COMBINE", "CLASS_COMBINE_HUNTER", "CLASS_METROPOLICE", "CLASS_MANHACK", "CLASS_SCANNER", "CLASS_COMBINE_GUNSHIP" },
	rebels = { "CLASS_PLAYER_ALLY", "CLASS_PLAYER_ALLY_VITAL", "CLASS_CITIZEN_REBEL", "CLASS_VORTIGAUNT" },
}
KIN_CLASSES.police = KIN_CLASSES.combine
local KIN_NAMES = { zombies = { "zombie", "zombine", "headcrab" }, antlions = { "antlion" }, combine = { "combine", "metrocop", "hunter" },
	police = { "combine", "metrocop", "metropolice" }, rebels = { "rebel", "citizen", "vortigaunt" } }
local KinSets = {}
local function KinSet(kind)
	local set = KinSets[kind]
	if set then return set end
	set = {}
	for _, name in ipairs(KIN_CLASSES[kind] or {}) do if _G[name] then set[_G[name]] = true end end
	KinSets[kind] = set
	return set
end

--- True when the foreign Ent is of Kind's own kind (TW.Infantry.Kinds key: zombies, antlions, combine, police, rebels).
function Fo.Kin(ent, kind)
	if not kind or not IsValid(ent) then return false end
	if not KIN_NAMES[kind] then -- a faction's own troop kind: kin by the look it is built on
		local def = TW.Infantry and TW.Infantry.Kinds[kind]
		kind = def and def.Base or kind
	end
	if ent:IsNPC() and KinSet(kind)[ent:Classify()] then return true end
	local class = string.lower(ent:GetClass())
	for _, word in ipairs(KIN_NAMES[kind] or {}) do
		if class:find(word, 1, true) then return true end
	end
	return false
end

--- True when the foreign Ent is an enemy of a side of Kind: hostile (Fo.Judge) and not its kin.
function Fo.HostileTo(ent, kind) return Fo.Hostile[ent] == true and not Fo.Kin(ent, kind) end

local function KindOf(soldier) return soldier.TW_Squad and soldier.TW_Squad.Kind end

local function FirstHuman()
	for _, ply in ipairs(player.GetHumans()) do if IsValid(ply) and ply:Alive() then return ply end end
end

--- Whether a foreign entity fights everyone (see the header). Pure of side effects.
function Fo.Judge(ent)
	if ent:IsNextBot() then return true end
	if not ent:IsNPC() then return false end
	local human = FirstHuman()
	if human then return ent:Disposition(human) == D_HT end
	return MONSTER[ent:Classify()] == true
end

--- Makes one TW soldier and every hostile engine NPC hate each other, or like each other when they are kin (called when a
--- soldier spawns).
function Fo.RelateSoldier(soldier)
	if not Enabled:GetBool() then return end
	local kind = KindOf(soldier)
	for _, ent in ipairs(Fo.List) do
		if Fo.Hostile[ent] and IsValid(ent) then
			local disp = Fo.Kin(ent, kind) and D_LI or D_HT
			if ent:IsNPC() then ent:AddEntityRelationship(soldier, disp, 50) end
			if soldier.AddEntityRelationship then soldier:AddEntityRelationship(ent, disp, 50) end
		end
	end
end

local function RelateHostile(ent)
	if not (ent:IsNPC() and TW.Infantry and TW.Infantry.EachMember) then return end
	TW.Infantry.EachMember(function(soldier)
		if IsValid(soldier) then
			local disp = Fo.Kin(ent, KindOf(soldier)) and D_LI or D_HT
			ent:AddEntityRelationship(soldier, disp, 50)
			if soldier.AddEntityRelationship then soldier:AddEntityRelationship(ent, disp, 50) end
		end
	end)
end

local function SetHostile(ent, hostile)
	if (Fo.Hostile[ent] or false) == hostile then return end
	Fo.Hostile[ent] = hostile or nil
	if hostile then RelateHostile(ent) end
end

local function Track(ent)
	if not IsValid(ent) or Fo.Index[ent] or Ours(ent) or not (ent:IsNPC() or ent:IsNextBot()) then return end
	local list = Fo.List
	list[#list + 1] = ent
	Fo.Index[ent] = #list
	SetHostile(ent, Fo.Judge(ent))
end

local function Untrack(ent)
	local slot = Fo.Index[ent]
	if not slot then return end
	local list = Fo.List
	local last = list[#list]
	list[slot], Fo.Index[last] = last, slot
	list[#list] = nil
	Fo.Index[ent], Fo.Hostile[ent] = nil, nil
end

-- A new entity is judged on the next tick: TW sets its own markers (TW_Base) right after spawning one.
hook.Add("OnEntityCreated", "TW_Foreign", function(ent)
	if TW.Asleep or not Enabled:GetBool() then return end
	timer.Simple(0, function() Track(ent) end)
end)
hook.Add("EntityRemoved", "TW_Foreign", Untrack)

TW.Every("TW_ForeignJudge", REJUDGE, function()
	if not Enabled:GetBool() then return end
	for i = #Fo.List, 1, -1 do
		local ent = Fo.List[i]
		if IsValid(ent) then SetHostile(ent, Fo.Judge(ent)) else Untrack(ent) end
	end
end)

-- Entities that were there before TW woke or this file was refreshed.
local function TrackAll() for _, ent in ipairs(ents.GetAll()) do Track(ent) end end
TW.OnWake("foreign", TrackAll)
if not TW.Asleep then timer.Simple(0, TrackAll) end
