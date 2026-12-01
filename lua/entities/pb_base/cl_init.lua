include("shared.lua")

PB = PB or {}
-- Every base the client knows about (the HUD scoreboard reads this instead of scanning all entities).
PB.ClientBases = PB.ClientBases or {}

local cam_Start3D2D, cam_End3D2D, draw_SimpleTextOutlined = cam.Start3D2D, cam.End3D2D, draw.SimpleTextOutlined
local BLACK = Color(0, 0, 0, 220)
local Tmp, Ang = Vector(), Angle()
local LABEL_DIST_SQR = 3000 * 3000
local DEPOT_COL = Color(0, 208, 255)
local Depot = GetConVar("pb_resupply")

-- The depot (sv_resupply.lua): client-only crates beside the HQ, parented so they follow it; nothing is networked.
local CRATES = {
	{ "models/items/ammocrate_smg1.mdl", Vector(90, 40, 0), Angle(0, 90, 0) },
	{ "models/items/ammocrate_rockets.mdl", Vector(90, -40, 0), Angle(0, 90, 0) },
	{ "models/items/item_item_crate.mdl", Vector(70, 0, 0), Angle(0, 20, 0) },
}

function ENT:MakeCrates()
	if self.PB_Crates then return end
	local list = {}
	for i, def in ipairs(CRATES) do
		local crate = ClientsideModel(def[1], RENDERGROUP_OPAQUE)
		if IsValid(crate) then
			crate:SetParent(self)
			crate:SetLocalPos(def[2])
			crate:SetLocalAngles(def[3])
			crate:SetColor(Color(150, 235, 255))
			list[i] = crate
		end
	end
	self.PB_Crates = list
end

function ENT:Initialize()
	PB.ClientBases[self] = true
	self:MakeCrates()
end

function ENT:OnRemove()
	if PB.ClientBases then PB.ClientBases[self] = nil end
	for _, crate in pairs(self.PB_Crates or {}) do if IsValid(crate) then crate:Remove() end end
	self.PB_Crates = nil
end

function ENT:Draw()
	self:DrawModel()

	local eye = EyePos()
	local pos = self:GetPos()
	if eye:DistToSqr(pos) > LABEL_DIST_SQR then return end

	-- The text changes a few times a minute: rebuild it twice a second, not every frame.
	local now = CurTime()
	if now >= (self.PB_LabelAt or 0) then
		self.PB_LabelAt = now + 0.5
		self.PB_Label = string.format("%d/%d vehicles  |  %d supply  |  %d regions", self:GetUnitCount(), self:GetMaxUnits(), self:GetPoints(), self:GetRegionsHeld())
		self.PB_Name = self:GetFactionName()
		self.PB_NameCol = self:GetColorObj()
		self.PB_Depot = PB.L("base.depot", "SUPPLY DEPOT - park here to repair, rearm and refuel")
		if not self.PB_Crates then self:MakeCrates() end
	end

	Tmp:Set(pos)
	Tmp.z = Tmp.z + 90
	Ang:SetUnpacked(0, math.deg(math.atan2(eye.y - Tmp.y, eye.x - Tmp.x)) + 90, 90)

	cam_Start3D2D(Tmp, Ang, 0.25)
		draw_SimpleTextOutlined(self.PB_Name, "DermaLarge", 0, 0, self.PB_NameCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM, 2, BLACK)
		draw_SimpleTextOutlined(self.PB_Label, "DermaDefaultBold", 0, 4, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK)
		if not Depot or Depot:GetBool() then draw_SimpleTextOutlined(self.PB_Depot, "DermaDefaultBold", 0, 22, DEPOT_COL, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP, 1, BLACK) end
	cam_End3D2D()
end
