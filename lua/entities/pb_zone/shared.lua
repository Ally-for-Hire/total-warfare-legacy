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
	self:NetworkVar("Bool",   2, "Hot") -- the war's hot zone (sv_war.lua, pb_hot_zone)
end

local NEUTRAL = Color(200, 200, 200) -- drawn every frame (cl_init.lua Draw): one shared colour, read-only

function ENT:OwnerColor()
	local owner = self:GetOwnerBase()
	if IsValid(owner) and owner.GetColorObj then return owner:GetColorObj() end
	return NEUTRAL
end
