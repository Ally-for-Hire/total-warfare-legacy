ENT.Type           = "anim"
ENT.Base           = "base_anim"
ENT.PrintName      = "PB NPC Base"
ENT.Author         = "PB NPC Bases"
ENT.Category       = "PB NPC Bases"
ENT.Spawnable      = true
ENT.AdminOnly      = true
ENT.RenderGroup    = RENDERGROUP_OPAQUE
ENT.PB_IsBase      = true
ENT.ACF_InvisibleToBallistics = true -- shells pass through the HQ; it is never a target

-- Config lives in NetworkVars so the duplicator, sandbox "Make Persistent" and perma-prop addons that
-- restore DT vars all carry it automatically. The roster (a list) rides a duplicator modifier instead.
function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "FactionName", { KeyName = "pb_name" })
	self:NetworkVar("String", 1, "PersistID",   { KeyName = "pb_id" })
	self:NetworkVar("Vector", 0, "FactionColor", { KeyName = "pb_color" })
	self:NetworkVar("Int",    0, "Alliance",    { KeyName = "pb_alliance" })
	self:NetworkVar("Int",    1, "Difficulty",  { KeyName = "pb_difficulty" })
	self:NetworkVar("Int",    2, "MaxUnits",    { KeyName = "pb_maxunits" })
	self:NetworkVar("Int",    3, "UnitCount")
	self:NetworkVar("Int",    4, "ZonesHeld")
	self:NetworkVar("Float",  0, "Exclusion",   { KeyName = "pb_exclusion" })
	self:NetworkVar("Float",  1, "Points")
	self:NetworkVar("Float",  2, "IncomeMult",  { KeyName = "pb_income" })
	self:NetworkVar("Bool",   0, "BaseActive",  { KeyName = "pb_active" })
	self:NetworkVar("Bool",   1, "Persistent",  { KeyName = "pb_persist" })
	self:NetworkVar("String", 2, "InfantryKind", { KeyName = "pb_infantry" })
end

function ENT:GetColorObj()
	local V = self:GetFactionColor()
	return Color(V.x * 255, V.y * 255, V.z * 255)
end
