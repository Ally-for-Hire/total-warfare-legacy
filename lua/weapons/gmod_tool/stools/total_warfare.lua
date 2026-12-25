-- The Total Warfare tool: click the ground and an army comes in there (TW.War.ThrowIn, sv_war_place.lua). Its panel is the
-- mod's menu (cl_menu.lua).
TOOL.Category = "Construction"
TOOL.Name = "#tool.total_warfare.name"
TOOL.ClientConVar = { side = "combine", splinter = "0", come = "any", men = "any", nature = "any", length = "quick" }
TOOL.Information = { "left", "right", "reload" }

if CLIENT then
	language.Add("tool.total_warfare.name", "Total Warfare")
	language.Add("tool.total_warfare.desc", "Throw armies into the map")
	language.Add("tool.total_warfare.left", "Bring the chosen side in here")
	language.Add("tool.total_warfare.right", "Join or leave the side of the base you aim at")
	language.Add("tool.total_warfare.reload", "Remove the base you aim at")
end

-- Taking the tool out is the first sign of a war: what it needs starts loading now, not at the click.
function TOOL:Deploy() if SERVER then TW.Wake(self:GetClientInfo("side")) end end

local function Aimed(trace) return IsValid(trace.Entity) and trace.Entity.TW_IsBase and trace.Entity end

function TOOL:LeftClick(trace)
	if not trace.Hit or trace.HitSky then return false end
	if CLIENT then return true end
	return TW.War.ThrowIn(self:GetOwner(), trace.HitPos, self:GetClientInfo("side"), self:GetClientNumber("splinter") == 1,
		{ Come = self:GetClientInfo("come"), Men = self:GetClientInfo("men"), Nature = self:GetClientInfo("nature") }, self:GetClientInfo("length")) ~= nil
end

function TOOL:RightClick(trace)
	local base = Aimed(trace)
	if not base then return false end
	if SERVER then
		local ply = self:GetOwner()
		ply.TW_FactionID = TW.PlayerBase(ply) ~= base and base:GetPersistID() or nil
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
