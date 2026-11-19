ENT.Type        = "anim"
ENT.Base        = "base_anim"
ENT.PrintName   = "PB Capture Zone"
ENT.Author      = "PB NPC Bases"
ENT.Category    = "PB NPC Bases"
ENT.Spawnable   = true
ENT.AdminOnly   = true
ENT.RenderGroup = RENDERGROUP_OPAQUE
ENT.PB_IsZone   = true
ENT.ACF_InvisibleToBallistics = true

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "ZoneName",  { KeyName = "pb_zname" })
	self:NetworkVar("Float",  0, "Radius",    { KeyName = "pb_radius" })
	self:NetworkVar("Float",  1, "Progress")
	self:NetworkVar("Entity", 0, "OwnerBase")
	self:NetworkVar("Entity", 1, "CapBase")
	self:NetworkVar("Bool",   0, "Contested")
	self:NetworkVar("Bool",   1, "Manual",    { KeyName = "pb_manual" })
end

function ENT:OwnerColor()
	local Owner = self:GetOwnerBase()
	if IsValid(Owner) and Owner.GetColorObj then return Owner:GetColorObj() end
	return Color(200, 200, 200)
end
