include("shared.lua")

function ENT:Initialize()
	PB.ClientZones = PB.ClientZones or {}
	PB.ClientZones[self] = true
end

function ENT:OnRemove()
	if PB.ClientZones then PB.ClientZones[self] = nil end
end

function ENT:Draw()
	local c = self:OwnerColor()
	render.SetColorModulation(c.r / 255, c.g / 255, c.b / 255)
	self:DrawModel()
	render.SetColorModulation(1, 1, 1)
end
