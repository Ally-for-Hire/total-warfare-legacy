ENT.Type           = "anim"
ENT.Base           = "base_anim"
ENT.PrintName      = "Total Warfare Base"
ENT.Author         = "TW NPC Bases"
ENT.Category       = "TW NPC Bases"
ENT.Spawnable      = true
ENT.AdminOnly      = true
ENT.RenderGroup    = RENDERGROUP_OPAQUE
ENT.TW_IsBase      = true
ENT.ACF_InvisibleToBallistics = true -- shells pass through the HQ; it is never a target

-- Config lives in NetworkVars so the duplicator, sandbox "Make Persistent" and perma-prop addons that
-- restore DT vars all carry it automatically. The roster (a list) rides a duplicator modifier instead.
function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "FactionName", { KeyName = "tw_name" })
	self:NetworkVar("String", 1, "PersistID",   { KeyName = "tw_id" })
	self:NetworkVar("Vector", 0, "FactionColor", { KeyName = "tw_color" })
	self:NetworkVar("Int",    0, "Alliance",    { KeyName = "tw_alliance" })
	self:NetworkVar("Int",    1, "Difficulty",  { KeyName = "tw_difficulty" })
	self:NetworkVar("Int",    2, "MaxUnits",    { KeyName = "tw_maxunits" })
	self:NetworkVar("Int",    3, "UnitCount")
	self:NetworkVar("Int",    4, "RegionsHeld") -- sv_regions.lua
	self:NetworkVar("Int",    5, "CapNow") -- vehicles it may field now: own cap, the global cap left, the fair share (HUD)
	self:NetworkVar("Float",  0, "Exclusion",   { KeyName = "tw_exclusion" })
	self:NetworkVar("Float",  1, "Points")
	self:NetworkVar("Float",  2, "IncomeMult",  { KeyName = "tw_income" })
	self:NetworkVar("Bool",   0, "BaseActive",  { KeyName = "tw_active" })
	self:NetworkVar("Bool",   1, "Persistent",  { KeyName = "tw_persist" })
	self:NetworkVar("Bool",   2, "WarMade",     { KeyName = "tw_war" }) -- placed by "Start a war"; removed when it ends, never saved
	self:NetworkVar("String", 2, "InfantryKind", { KeyName = "tw_infantry" })
end

--- The faction colour as a Color. The same table is returned until the colour changes (no allocation per call
--- apart from the engine's Vector); callers must not modify it.
function ENT:GetColorObj()
	local factionColor = self:GetFactionColor()
	local r, g, b = math.floor(factionColor.x * 255 + 0.5), math.floor(factionColor.y * 255 + 0.5), math.floor(factionColor.z * 255 + 0.5)
	local colorObj = self.TW_ColObj
	if not colorObj or colorObj.r ~= r or colorObj.g ~= g or colorObj.b ~= b then
		colorObj = Color(r, g, b)
		self.TW_ColObj = colorObj
	end
	return colorObj
end

-- The mod was PB NPC Bases: dupes and saves that name the old class still create this one.
if scripted_ents and scripted_ents.Alias then scripted_ents.Alias("pb_base", "tw_base") end
