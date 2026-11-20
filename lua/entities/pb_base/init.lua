-- PB base: a faction's spawn point and identity (name, colour, difficulty, income, exclusion radius); the commander
-- (sv_commander.lua) runs its army.
AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")
include("shared.lua")

local MODEL = "models/props_combine/combine_interface001.mdl"
local PALETTE = {
	Vector(0.85, 0.2, 0.2), Vector(0.2, 0.45, 0.9), Vector(0.25, 0.75, 0.3), Vector(0.95, 0.75, 0.15),
	Vector(0.6, 0.3, 0.85), Vector(0.1, 0.8, 0.8), Vector(0.95, 0.5, 0.15), Vector(0.8, 0.8, 0.8),
}

-- Auto names match the auto colour (same index), so a new team is recognisable at a glance with no setup.
local COLOR_WORDS = { "Crimson", "Azure", "Verdant", "Amber", "Violet", "Teal", "Ember", "Slate" }
local NOUNS = { "Guard", "Legion", "Vanguard", "Wolves", "Corps", "Talons", "Hawks", "Armor" }

local function AutoName(Index)
	local Word = COLOR_WORDS[(Index - 1) % #COLOR_WORDS + 1]
	local Round = math.floor((Index - 1) / #COLOR_WORDS)
	return Word .. " " .. NOUNS[(Index - 1 + Round) % #NOUNS + 1] .. (Round > 0 and " " .. (Round + 1) or "")
end

-- First palette slot no other base uses (by colour or by auto name), so a removed base's look is reused and two bases
-- never look alike. All slots taken: continue the sequence (names get a numeral).
local function FreeIndex()
	local Bases = PB.ActiveBases()
	for I = 1, #PALETTE do
		local Used = false
		for _, B in ipairs(Bases) do
			local C = B:GetFactionColor()
			if B:GetFactionName() == AutoName(I) or (math.abs(C.x - PALETTE[I].x) < 0.02 and math.abs(C.y - PALETTE[I].y) < 0.02 and math.abs(C.z - PALETTE[I].z) < 0.02) then
				Used = true
				break
			end
		end
		if not Used then return I end
	end
	return #Bases + 1
end

local function NewID()
	return string.format("%08x%06x", os.time(), math.random(0, 0xFFFFFF))
end

function ENT:SpawnFunction(Ply, Tr, ClassName)
	if not Tr.Hit then return end
	local Ent = ents.Create(ClassName)
	Ent:SetPos(Tr.HitPos + Tr.HitNormal * 2)
	Ent:SetAngles(Angle(0, Ply:EyeAngles().y + 180, 0))
	Ent:Spawn()
	Ent:Activate()
	return Ent
end

function ENT:Initialize()
	self:SetModel(MODEL)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)
	local Phys = self:GetPhysicsObject()
	if IsValid(Phys) then Phys:EnableMotion(false) end

	self.PB_Indestructible = true
	self.PBState = self.PBState or { Roster = {}, Units = {}, Stats = { Spawned = 0, Lost = 0, Kills = 0 }, Saving = 0 }

	-- Defaults only for fields nothing (dupe / persistence) has filled yet.
	local Fresh = self:GetPersistID() == ""
	local Slot = FreeIndex()
	if Fresh then
		self:SetPersistID(NewID())
		self:SetBaseActive(true)
		self:SetPersistent(true)
	end
	if self:GetFactionName() == "" then self:SetFactionName(AutoName(Slot)) end
	if self:GetFactionColor() == vector_origin then self:SetFactionColor(PALETTE[(Slot - 1) % #PALETTE + 1]) end
	if self:GetDifficulty() == 0 then self:SetDifficulty(3) end
	if self:GetMaxUnits() == 0 and Fresh then self:SetMaxUnits(6) end
	if self:GetExclusion() <= 0 then self:SetExclusion(PB.CV.Exclusion:GetFloat()) end
	if self:GetIncomeMult() <= 0 and Fresh then self:SetIncomeMult(1) end
	if self:GetPoints() <= 0 then self:SetPoints(300) end

	PB.RegisterBase(self)
	timer.Simple(0, function()
		if not IsValid(self) then return end
		self:ResolveIDConflict()
		hook.Run("PB_BaseChanged", self)
	end)
end

--- Pasting a copy of a base must not create two bases with one identity.
function ENT:ResolveIDConflict()
	for _, Other in ipairs(ents.FindByClass("pb_base")) do
		if Other ~= self and Other:GetPersistID() == self:GetPersistID() then
			self:SetPersistID(NewID())
			return
		end
	end
end

function ENT:GetConfig()
	local Roster = {}
	for ID in pairs(self.PBState.Roster) do Roster[#Roster + 1] = ID end
	return {
		ID = self:GetPersistID(), Name = self:GetFactionName(), Color = self:GetFactionColor(),
		Alliance = self:GetAlliance(), Difficulty = self:GetDifficulty(), MaxUnits = self:GetMaxUnits(),
		Exclusion = self:GetExclusion(), Income = self:GetIncomeMult(), Active = self:GetBaseActive(),
		Persistent = self:GetPersistent(), Roster = Roster, Infantry = self:GetInfantryKind(),
		AutoDiff = self.PBState.AutoDiff ~= false,
	}
end

function ENT:ApplyConfig(Cfg)
	if not istable(Cfg) then return end
	if isstring(Cfg.ID) and Cfg.ID ~= "" then self:SetPersistID(Cfg.ID) end
	if isstring(Cfg.Name) then self:SetFactionName(string.sub(Cfg.Name, 1, 32)) end
	if isvector(Cfg.Color) then self:SetFactionColor(Cfg.Color)
	elseif istable(Cfg.Color) then self:SetFactionColor(Vector(Cfg.Color.x or Cfg.Color[1] or 1, Cfg.Color.y or Cfg.Color[2] or 1, Cfg.Color.z or Cfg.Color[3] or 1)) end
	if isnumber(Cfg.Alliance) then self:SetAlliance(math.Clamp(math.floor(Cfg.Alliance), 0, 99)) end
	if isnumber(Cfg.Difficulty) then self:SetDifficulty(math.Clamp(math.floor(Cfg.Difficulty), 1, 4)) end
	if isnumber(Cfg.MaxUnits) then self:SetMaxUnits(math.Clamp(math.floor(Cfg.MaxUnits), 0, 32)) end
	if isnumber(Cfg.Exclusion) then self:SetExclusion(math.Clamp(Cfg.Exclusion, 300, 20000)) end
	if isnumber(Cfg.Income) then self:SetIncomeMult(math.Clamp(Cfg.Income, 0, 10)) end
	if isbool(Cfg.Active) then self:SetBaseActive(Cfg.Active) end
	if isbool(Cfg.Persistent) then self:SetPersistent(Cfg.Persistent) end
	if isbool(Cfg.AutoDiff) then self.PBState = self.PBState or { Roster = {}, Units = {}, Stats = { Spawned = 0, Lost = 0, Kills = 0 } } self.PBState.AutoDiff = Cfg.AutoDiff end
	if isstring(Cfg.Infantry) and (Cfg.Infantry == "" or (PB.Infantry and PB.Infantry.Kinds[Cfg.Infantry])) then self:SetInfantryKind(Cfg.Infantry) end
	if istable(Cfg.Roster) then
		local Roster = {}
		for _, ID in ipairs(Cfg.Roster) do if isstring(ID) then Roster[ID] = true end end
		self.PBState = self.PBState or { Roster = {}, Units = {}, Stats = { Spawned = 0, Lost = 0, Kills = 0 } }
		self.PBState.Roster = Roster
	end
	hook.Run("PB_BaseChanged", self)
end

function ENT:PreEntityCopy()
	duplicator.StoreEntityModifier(self, "PB_BaseConfig", self:GetConfig())
end

duplicator.RegisterEntityModifier("PB_BaseConfig", function(_, Ent, Data)
	if IsValid(Ent) and Ent.ApplyConfig then
		Ent:ApplyConfig(Data)
		timer.Simple(0, function() if IsValid(Ent) then Ent:ResolveIDConflict() end end)
	end
end)

function ENT:Use(Activator)
	if IsValid(Activator) and Activator:IsPlayer() then Activator:ConCommand("pb_menu") end
end

function ENT:OnTakeDamage() end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

function ENT:OnRemove()
	PB.UnregisterBase(self)
	if PB.Infantry then PB.Infantry.OnBaseRemoved(self) end
	if PB.Commander then PB.Commander.OnBaseRemoved(self) end
	hook.Run("PB_BaseChanged", self)
end
