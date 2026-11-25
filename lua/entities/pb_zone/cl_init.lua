include("shared.lua")

function ENT:Initialize()
	PB.ClientZones = PB.ClientZones or {}
	PB.ClientZones[self] = true
end

function ENT:OnRemove()
	if PB.ClientZones then PB.ClientZones[self] = nil end
end

function ENT:Draw()
	local color = self:OwnerColor()
	render.SetColorModulation(color.r / 255, color.g / 255, color.b / 255)
	self:DrawModel()
	render.SetColorModulation(1, 1, 1)
end
