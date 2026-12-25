-- The Total Warfare tool: click the ground and an army comes in there (TW.War.ThrowIn, sv_war_place.lua). Its panel is the
-- mod's menu (cl_menu.lua).
TOOL.Category = "Construction"
TOOL.Name = "#tool.total_warfare.name"
TOOL.ClientConVar = { side = "combine", splinter = "0", dress = "0", come = "any", men = "any", nature = "any", length = "quick" }
TOOL.Information = { { name = "info_load", stage = 0 }, { name = "info_off", stage = 2 }, "left", "right", "reload", "use" }

if CLIENT then
	language.Add("tool.total_warfare.name", "Total Warfare")
	language.Add("tool.total_warfare.desc", "Throw armies into the map")
	language.Add("tool.total_warfare.info_load", "The first base of a side loads its models: expect a short stutter")
	language.Add("tool.total_warfare.info_off", "Switched off: type tw_enabled 1 in the console")
	language.Add("tool.total_warfare.left", "Bring the chosen side in here")
	language.Add("tool.total_warfare.right", "Join or leave the side of the base you aim at")
	language.Add("tool.total_warfare.reload", "Remove the base you aim at")
	language.Add("tool.total_warfare.use", "On a soldier: fight for his side and lead his squad; middle mouse sends it")
end

-- Nothing loads while the tool is only held. Stage 0 shows the warning, until the chosen side has been on this map; a
-- splinter group comes from a side that is already here. Stage 2: the mod is switched off, and a click does nothing.
function TOOL:Think()
	if CLIENT then return end
	local stage = not TW.CV.Enabled:GetBool() and 2 or (self:GetClientNumber("splinter") == 1 or TW.Infantry.Met[self:GetClientInfo("side")]) and 1 or 0
	if self:GetStage() ~= stage then self:SetStage(stage) end
end

local function Aimed(trace) return IsValid(trace.Entity) and trace.Entity.TW_IsBase and trace.Entity end

function TOOL:LeftClick(trace)
	if not trace.Hit or trace.HitSky then return false end
	if CLIENT then return true end
	local ply = self:GetOwner()
	return TW.War.ThrowIn(ply, trace.HitPos, self:GetClientInfo("side"), self:GetClientNumber("splinter") == 1, { Come = self:GetClientInfo("come"),
		Men = self:GetClientInfo("men"), Nature = self:GetClientInfo("nature"), Dress = self:GetClientNumber("dress") == 1 and ply:GetModel() or nil },
		self:GetClientInfo("length")) ~= nil
end

function TOOL:RightClick(trace)
	local base = Aimed(trace)
	if not base then return false end
	if SERVER then
		local ply = self:GetOwner()
		TW.Join(ply, TW.PlayerBase(ply) ~= base and base or nil)
	end
	return true
end

function TOOL:Reload(trace)
	local base = Aimed(trace)
	if not base then return false end
	if SERVER then
		if not TW.CanEdit(self:GetOwner()) then return false end
		base:Remove()
	end
	return true
end

function TOOL.BuildCPanel(panel) if TW and TW.BuildMenu then TW.BuildMenu(panel) end end
