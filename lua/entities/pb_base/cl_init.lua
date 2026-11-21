include("shared.lua")

PB = PB or {}
-- Every base the client knows about (the HUD scoreboard reads this instead of scanning all entities).
PB.ClientBases = PB.ClientBases or {}

local cam_Start3D2D, cam_End3D2D, draw_SimpleTextOutlined = cam.Start3D2D, cam.End3D2D, draw.SimpleTextOutlined
local BLACK = Color(0, 0, 0, 220)
local Tmp, Ang = Vector(), Angle()
local LABEL_DIST_SQR = 3000 * 3000

function ENT:Initialize()
	PB.ClientBases[self] = true
end

function ENT:OnRemove()
	if PB.ClientBases then PB.ClientBases[self] = nil end
end

function ENT:Draw()
	self:DrawModel()

	local eye = EyePos()
	local p = self:GetPos()
	if eye:DistToSqr(p) > LABEL_DIST_SQR then return end

	-- The text changes a few times a minute: rebuild it twice a second, not every frame.
	local now = CurTime()
	if now >= (self.PB_LabelAt or 0) then
		self.PB_LabelAt = now + 0.5
		self.PB_Label = string.format("%d/%d vehicles  |  %d supply  |  %d zones", self:GetUnitCount(), self:GetMaxUnits(), self:GetPoints(), self:GetZonesHeld())
		self.PB_Name = self:GetFactionName()
		self.PB_NameCol = self:GetColorObj()
	end

	Tmp:Set(p)
	Tmp.z = Tmp.z + 90
	Ang:SetUnpacked(0, math.deg(math.atan2(eye.y - Tmp.y, eye.x - Tmp.x)) + 90, 90)

	cam_Start3D2D(Tmp, Ang, 0.25)
		draw_SimpleTextOutlined(self.PB_Name, "DermaLarge", 0, 0, self.PB_NameCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 2, BLACK)
		draw_SimpleTextOutlined(self.PB_Label, "DermaDefaultBold", 0, 4, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK)
	cam_End3D2D()
end
