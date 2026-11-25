-- PB capture zone: a point the armies fight over (sv_zones.lua runs capture; auto zones are placed from the nav graph).
AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")
include("shared.lua")

function ENT:SpawnFunction(_, spawnTrace, className)
	if not spawnTrace.Hit then return end
	local ent = ents.Create(className)
	ent:SetPos(spawnTrace.HitPos)
	ent:SetManual(true)
	ent:Spawn()
	ent:Activate()
	return ent
end

function ENT:Initialize()
	self:SetModel("models/props_c17/signpole001.mdl")
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_NONE)
	self:SetCollisionGroup(COLLISION_GROUP_IN_VEHICLE)
	self:DrawShadow(false)
	self.PB_Indestructible = true

	if self:GetRadius() <= 0 then self:SetRadius(PB.CV.ZoneRadius:GetFloat()) end
	if self:GetZoneName() == "" then self:SetZoneName(PB.Zones and PB.Zones.NextName() or "Zone") end

	if PB.Zones then PB.Zones.Register(self) end
end

function ENT:UpdateTransmitState()
	return TRANSMIT_ALWAYS
end

function ENT:OnRemove()
	if PB.Zones then PB.Zones.Unregister(self) end
end
