-- TW base: a faction's spawn point and identity (name, colour, difficulty, income, exclusion radius); the commander
-- (sv_commander.lua) runs its army.
AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")
include("shared.lua")

local MODEL = "models/props_combine/combine_interface001.mdl"
-- Nothing collides with a base (players, props, vehicles and soldiers pass through it); traces still hit it, so use,
-- physgun and toolgun work. The same group as GMod's "Disable collisions" property.
local BASE_COLLISION = COLLISION_GROUP_WORLD
local PALETTE = {
	Vector(0.85, 0.2, 0.2), Vector(0.2, 0.45, 0.9), Vector(0.25, 0.75, 0.3), Vector(0.95, 0.75, 0.15),
	Vector(0.6, 0.3, 0.85), Vector(0.1, 0.8, 0.8), Vector(0.95, 0.5, 0.15), Vector(0.8, 0.8, 0.8),
}

-- Auto names match the auto colour (same index): only when no faction is ready at all. Bases saved under one of these
-- names from before every base took a faction take one now (IsAutoName).
local COLOR_WORDS = { "Crimson", "Azure", "Verdant", "Amber", "Violet", "Teal", "Ember", "Slate" }
local NOUNS = { "Guard", "Legion", "Vanguard", "Wolves", "Corps", "Talons", "Hawks", "Armor" }

local function AutoName(index)
	local word = COLOR_WORDS[(index - 1) % #COLOR_WORDS + 1]
	local round = math.floor((index - 1) / #COLOR_WORDS)
	return word .. " " .. NOUNS[(index - 1 + round) % #NOUNS + 1] .. (round > 0 and " " .. (round + 1) or "")
end

local function IsAutoName(name)
	local word, noun = string.match(name, "^(%a+) (%a+)")
	return word ~= nil and table.HasValue(COLOR_WORDS, word) and table.HasValue(NOUNS, noun)
end

-- First palette slot no other base uses (by colour or by auto name), so a removed base's look is reused and two bases
-- never look alike. All slots taken: continue the sequence (names get a numeral).
local function FreeIndex()
	local bases = TW.ActiveBases()
	for i = 1, #PALETTE do
		local used = false
		for _, base in ipairs(bases) do
			local baseColor = base:GetFactionColor()
			if base:GetFactionName() == AutoName(i) or (math.abs(baseColor.x - PALETTE[i].x) < 0.02 and math.abs(baseColor.y - PALETTE[i].y) < 0.02 and math.abs(baseColor.z - PALETTE[i].z) < 0.02) then
				used = true
				break
			end
		end
		if not used then return i end
	end
	return #bases + 1
end

local function NewID()
	return string.format("%08x%06x", os.time(), math.random(0, 0xFFFFFF))
end

function ENT:SpawnFunction(ply, tr, className)
	if not tr.Hit then return end
	local ent = ents.Create(className)
	ent:SetPos(tr.HitPos + tr.HitNormal * 2)
	ent:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	ent:Spawn()
	ent:Activate()
	return ent
end

--- A base's server-side state: its roster, live units and stats (one shape for Initialize and the config paths).
local function NewState() return { Roster = {}, Units = {}, Stats = { Spawned = 0, Lost = 0, Kills = 0 } } end

function ENT:Initialize()
	self:SetModel(MODEL)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetCollisionGroup(BASE_COLLISION)
	self:SetUseType(SIMPLE_USE)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end

	self.TWState = self.TWState or NewState()

	-- Defaults only for fields nothing (dupe / persistence) has filled yet.
	local fresh = self:GetPersistID() == ""
	local slot = FreeIndex()
	if fresh then
		self:SetPersistID(NewID())
		self:SetBaseActive(true)
		self:SetPersistent(true)
	end
	-- A new base is a faction of sh_factions.lua (an unused one first, then a numbered second base of one). An auto-named
	-- team only when no faction is ready.
	if self:GetFactionName() == "" then self:TakeFaction(false) end
	if self:GetFactionName() == "" then self:SetFactionName(AutoName(slot)) end
	if self:GetFactionColor() == vector_origin then self:SetFactionColor(PALETTE[(slot - 1) % #PALETTE + 1]) end
	if self:GetDifficulty() == 0 then self:SetDifficulty(3) end
	if self:GetMaxUnits() == 0 and fresh then self:SetMaxUnits(6) end
	if self:GetExclusion() <= 0 then self:SetExclusion(TW.CV.Exclusion:GetFloat()) end
	if self:GetIncomeMult() <= 0 and fresh then self:SetIncomeMult(1) end
	if TW.Quota and TW.Quota.Watch then TW.Quota.Watch(self) end
	if self:GetPoints() <= 0 then self:SetPoints(TW.Doctrine and TW.Doctrine.StartOf and TW.Doctrine.StartOf(self) or 60) end -- its doctrine's or faction's start

	TW.RegisterBase(self)
	timer.Simple(0, function()
		if not IsValid(self) then return end
		self:ResolveIDConflict()
		hook.Run("TW_BaseChanged", self)
	end)
end

--- Pasting a copy of a base must not create two bases with one identity.
function ENT:ResolveIDConflict()
	for _, other in ipairs(ents.FindByClass("tw_base")) do
		if other ~= self and other:GetPersistID() == self:GetPersistID() then
			self:SetPersistID(NewID())
			return
		end
	end
end

function ENT:GetConfig()
	local roster = {}
	for id in pairs(self.TWState.Roster) do roster[#roster + 1] = id end
	return {
		ID = self:GetPersistID(), Name = self:GetFactionName(), Color = self:GetFactionColor(),
		Alliance = self:GetAlliance(), Difficulty = self:GetDifficulty(), MaxUnits = self:GetMaxUnits(),
		Exclusion = self:GetExclusion(), Income = self:GetIncomeMult(), Active = self:GetBaseActive(),
		Persistent = self:GetPersistent(), Roster = roster, Infantry = self:GetInfantryKind(), Dress = self.TW_Dress,
	}
end

--- Takes the next free faction (TW.FactionData.Next): its name, its roster when the base has none, and its colour when
--- Recolour (a base saved under an old auto colour name, whose colour was that name's) or the base has none.
-- Chosen (a faction Id, optional): the faction a player picked; this base's own name never counts as taken.
function ENT:TakeFaction(recolour, chosen)
	local faction, factionName
	if TW.FactionData and chosen then
		local others = {}
		for _, base in ipairs(TW.ActiveBases()) do if base ~= self then others[#others + 1] = base end end
		faction, factionName = TW.FactionData.Pick(others, chosen)
	end
	if TW.FactionData and not faction then faction, factionName = TW.FactionData.Next(TW.ActiveBases()) end
	if not faction then return end
	self:SetFactionName(factionName)
	if recolour or self:GetFactionColor() == vector_origin then self:SetFactionColor(TW.FactionData.ColorVector(faction)) end
	local vehicles = TW.Providers and TW.Providers.Roster(faction) -- the faction's own vehicles, when its roster names any
	if vehicles and (next(self.TWState.Roster) == nil or self.TWState.RosterFromFaction) then self.TWState.Roster, self.TWState.RosterFromFaction = vehicles, true end
	if not vehicles and chosen and self.TWState.RosterFromFaction then self.TWState.Roster, self.TWState.RosterFromFaction = {}, false end
end

-- Cfg may come from a dupe file (TW_BaseConfig below), which a player wrote: every field is typed and bounded here.
local ROSTER_MAX, ROSTER_ID_MAX = 64, 160
local function Unit01(x) return isnumber(x) and x == x and math.Clamp(x, 0, 1) or 1 end
function ENT:ApplyConfig(cfg)
	if not istable(cfg) then return end
	if isstring(cfg.ID) and cfg.ID ~= "" and #cfg.ID <= 40 then self:SetPersistID(cfg.ID) end
	if isstring(cfg.Name) then self:SetFactionName(string.sub(cfg.Name, 1, 32)) end
	local factionColor = cfg.Color
	if isvector(factionColor) then self:SetFactionColor(Vector(Unit01(factionColor.x), Unit01(factionColor.y), Unit01(factionColor.z)))
	elseif istable(factionColor) then self:SetFactionColor(Vector(Unit01(factionColor.x or factionColor[1]), Unit01(factionColor.y or factionColor[2]), Unit01(factionColor.z or factionColor[3]))) end
	-- A base saved under an old colour auto name (from before every base took a faction) takes a faction now. Here, not
	-- in Initialize: a saved base gets its name from this call after it spawned (sv_persist.lua).
	if isstring(cfg.Name) and IsAutoName(cfg.Name) then self:TakeFaction(true) end
	if isnumber(cfg.Alliance) then self:SetAlliance(math.Clamp(math.floor(cfg.Alliance), 0, 99)) end
	if isnumber(cfg.Difficulty) then self:SetDifficulty(math.Clamp(math.floor(cfg.Difficulty), 1, 4)) end
	if isnumber(cfg.MaxUnits) then self:SetMaxUnits(math.Clamp(math.floor(cfg.MaxUnits), 0, 32)) end
	if isnumber(cfg.Exclusion) then self:SetExclusion(math.Clamp(cfg.Exclusion, 500, 20000)) end
	if isnumber(cfg.Income) then self:SetIncomeMult(math.Clamp(cfg.Income, 0, 10)) end
	if isbool(cfg.Active) then self:SetBaseActive(cfg.Active) end
	if isbool(cfg.Persistent) then self:SetPersistent(cfg.Persistent) end
	if isstring(cfg.Infantry) and (cfg.Infantry == "" or (TW.Infantry and TW.Infantry.Kinds[cfg.Infantry])) then self:SetInfantryKind(cfg.Infantry) end
	self.TW_Dress = TW.Infantry and TW.Infantry.PlayerModel(cfg.Dress) or self.TW_Dress
	if istable(cfg.Roster) then
		local roster = {}
		for i = 1, math.min(#cfg.Roster, ROSTER_MAX) do
			local id = cfg.Roster[i]
			if isstring(id) and #id <= ROSTER_ID_MAX then roster[id] = true end
		end
		self.TWState = self.TWState or NewState()
		self.TWState.Roster = roster
	end
	hook.Run("TW_BaseChanged", self)
end

function ENT:PreEntityCopy()
	duplicator.StoreEntityModifier(self, "TW_BaseConfig", self:GetConfig())
end

-- A save or a dupe brings the whole table back, with moments of another session's clock in it: only its settings
-- (TW_BaseConfig) and its men still to come are kept.
function ENT:OnDuplicated()
	self.TWState, self.TW_HitAt, self.TW_FallAt, self.TW_Withdraw, self.TW_Dress = NewState(), nil, nil, nil, nil
	if self.TW_Draw then self.TW_Draw.Strike, self.TW_Draw.Empty = nil, nil end
end

local function RestoreConfig(_, ent, data)
	if IsValid(ent) and ent.ApplyConfig then
		ent:ApplyConfig(data)
		timer.Simple(0, function() if IsValid(ent) then ent:ResolveIDConflict() end end)
	end
end
duplicator.RegisterEntityModifier("TW_BaseConfig", RestoreConfig)
duplicator.RegisterEntityModifier("PB_BaseConfig", RestoreConfig) -- dupes saved by PB NPC Bases
function ENT:Use(activator)
	if IsValid(activator) and activator:IsPlayer() then activator:ConCommand("tw_menu") end
end

-- Damage from its enemies breaks a base (sv_siege.lua). A vehicle mod's shells come through ACF_OnDamage, which it calls
-- in place of its own prop damage.
function ENT:OnTakeDamage(dmg) if TW.Siege then TW.Siege.Hit(self, dmg:GetDamage(), dmg) end end
function ENT:Hit(_, amount, info) if TW.Siege then TW.Siege.Hit(self, amount, info) end end
function ENT:ACF_OnDamage(result, info)
	return TW.Providers and TW.Providers.First("StructureDamage", self, result, info) or nil
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

function ENT:OnRemove()
	TW.UnregisterBase(self)
	hook.Run("TW_BaseRemoved", self) -- each module drops what it keys by this base
	hook.Run("TW_BaseChanged", self)
end

-- Bases already spawned when this file reloads keep their old collision group otherwise.
for _, base in ipairs(ents.FindByClass("tw_base")) do
	if base:GetCollisionGroup() ~= BASE_COLLISION then base:SetCollisionGroup(BASE_COLLISION) end
end
