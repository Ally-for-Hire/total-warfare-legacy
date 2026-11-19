include("shared.lua")

function ENT:Initialize()
	PB.ClientZones = PB.ClientZones or {}
	PB.ClientZones[self] = true
end

function ENT:OnRemove()
	if PB.ClientZones then PB.ClientZones[self] = nil end
end

function ENT:Draw()
	local C = self:OwnerColor()
	render.SetColorModulation(C.r / 255, C.g / 255, C.b / 255)
	self:DrawModel()
	render.SetColorModulation(1, 1, 1)
end
