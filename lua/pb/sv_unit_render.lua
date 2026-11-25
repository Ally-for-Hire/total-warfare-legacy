-- What players see of PB vehicles: render trim (a vehicle with a visual mesh stops drawing its physical props) and
-- distance detail (small parts hidden far from every player). Both opt-in, both undone when switched off. Loaded right
-- after sv_unit.lua.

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

-- Distance detail: past LOD_FAR from every human, a PB vehicle stops drawing its small detail parts (bounding radius
-- under LOD_SMALL: bolts, hatches, track bits); its body and visual mesh stay, so it is still seen and fought at any
-- range. Checked once a second per vehicle; parts come back when a player gets close. Opt-in (pb_detail_lod): it hides
-- track links, so treads vanish at range; switching it off draws them again.
local DETAIL_FAR2, LOD_NEAR2, LOD_SMALL = 4000 * 4000, 3500 * 3500, 25
local function Detail(unit, show)
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent ~= unit.Baseplate and ent:GetClass() ~= "sent_prop2mesh" then
			if show then
				if ent.PB_LodHidden then ent.PB_LodHidden = nil ent:SetNoDraw(false) end
			elseif not ent:GetNoDraw() and ent:BoundingRadius() < LOD_SMALL then
				ent.PB_LodHidden = true
				ent:SetNoDraw(true)
			end
		end
	end
	unit.LodFar = not show
end
--- One pass of both visual hooks over every live vehicle, applying the current settings (Humans: the human players).
function Units.LodStep(humans)
	local detail, trim = PB.CV.DetailLod:GetBool(), PB.CV.RenderTrim:GetBool()
	for _, unit in ipairs(Units.List) do
		if unit.Alive and unit.Pos then
			if not trim and unit.Trimmed then Units.Untrim(unit)
			elseif trim and unit.Trimmed == nil and unit.Activated then Units.Trim(unit) end
			if not detail then
				if unit.LodFar then Detail(unit, true) end
			else
				local nearestSqr = math.huge
				for _, human in ipairs(humans) do nearestSqr = math.min(nearestSqr, human:GetPos():DistToSqr(unit.Pos)) end
				if not unit.LodFar and nearestSqr > DETAIL_FAR2 then Detail(unit, false)
				elseif unit.LodFar and nearestSqr < LOD_NEAR2 then Detail(unit, true) end
			end
		end
	end
end
timer.Create("PB_UnitLod", 1, 0, function()
	local humans = player.GetHumans()
	if #humans > 0 then Units.LodStep(humans) end
end)
