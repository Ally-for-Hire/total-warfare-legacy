-- What players see of PB vehicles: render trim (a vehicle with a visual mesh stops drawing its physical props). Opt-in,
-- undone when switched off. Loaded right after sv_unit.lua.

local IsValid = IsValid
local Units = PB.Units

-- Render trim: many dupes draw both their physical props and a visual mesh (prop2mesh) over them, so each vehicle is
-- drawn twice. On a vehicle that has a visual mesh, PB stops drawing the parts ACF's autotester says should be invisible
-- (physical props; parented armour props). NoDraw, not ACF's alpha 0: an alpha-0 prop still goes through the
-- translucent pass. Owner render A/B (gm_guadalcanal): hiding PB vehicles took the client from 6.9 to 22.7 FPS.
-- Opt-in (pb_render_trim): every part PB hid comes back when the setting is switched off.
local TRIM_CLASSES = { prop_physics = true, primitive_shape = true, primitive_ladder = true, primitive_rail_slider = true, primitive_staircase = true }
function Units.Trim(unit)
	if not (PB.CV.RenderTrim:GetBool() and unit.Alive and IsValid(unit.Baseplate)) then return 0 end
	local hasMesh = false
	for _, ent in ipairs(unit.Ents or {}) do if IsValid(ent) and ent:GetClass() == "sent_prop2mesh" then hasMesh = true break end end
	unit.Trimmed = 0
	if not hasMesh then return 0 end
	local hidden = 0
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent ~= unit.Baseplate and TRIM_CLASSES[ent:GetClass()] and not ent:GetNoDraw() then
			ent.PB_Trimmed = true
			ent:SetNoDraw(true)
			ent:DrawShadow(false)
			hidden = hidden + 1
		end
	end
	unit.Trimmed = hidden
	Units.TrimmedParts = (Units.TrimmedParts or 0) + hidden
	return hidden
end

--- Draws again every part Units.Trim hid on Unit.
function Units.Untrim(unit)
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent.PB_Trimmed then
			ent.PB_Trimmed = nil
			ent:SetNoDraw(false)
			ent:DrawShadow(true)
		end
	end
	unit.Trimmed = nil
end
hook.Add("PB_UnitReady", "PB_RenderTrim", function(unit) timer.Simple(1, function() Units.Trim(unit) end) end)

--- One pass over every live vehicle, applying the current render trim setting.
function Units.LodStep()
	local trim = PB.CV.RenderTrim:GetBool()
	for _, unit in ipairs(Units.List) do
		if unit.Alive and unit.Pos then
			if not trim and unit.Trimmed then Units.Untrim(unit)
			elseif trim and unit.Trimmed == nil and unit.Activated then Units.Trim(unit) end
		end
	end
end
timer.Create("PB_UnitLod", 1, 0, function()
	if #player.GetHumans() > 0 then Units.LodStep() end
end)
