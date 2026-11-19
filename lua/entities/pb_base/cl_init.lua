include("shared.lua")

local cam_Start3D2D, cam_End3D2D, draw_SimpleTextOutlined = cam.Start3D2D, cam.End3D2D, draw.SimpleTextOutlined
local BLACK = Color(0, 0, 0, 220)

function ENT:Draw()
	self:DrawModel()

	local EyePos = EyePos()
	if EyePos:DistToSqr(self:GetPos()) > 3000 * 3000 then return end

	local Pos = self:GetPos() + Vector(0, 0, 90)
	local Yaw = (EyePos - Pos):Angle().y

	cam_Start3D2D(Pos, Angle(0, Yaw + 90, 90), 0.25)
		draw_SimpleTextOutlined(self:GetFactionName(), "DermaLarge", 0, 0, self:GetColorObj(), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 2, BLACK)
		draw_SimpleTextOutlined(string.format("%d/%d vehicles  |  %d supply  |  %d zones", self:GetUnitCount(), self:GetMaxUnits(), self:GetPoints(), self:GetZonesHeld()),
			"DermaDefaultBold", 0, 4, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK)
	cam_End3D2D()
end
