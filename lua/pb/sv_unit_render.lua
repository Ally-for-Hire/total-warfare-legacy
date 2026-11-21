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
function Units.Trim(u)
	if not (PB.CV.RenderTrim:GetBool() and u.Alive and IsValid(u.Baseplate)) then return 0 end
	local hasMesh = false
	for _, e in ipairs(u.Ents or {}) do if IsValid(e) and e:GetClass() == "sent_prop2mesh" then hasMesh = true break end end
	u.Trimmed = 0
	if not hasMesh then return 0 end
	local n = 0
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e ~= u.Baseplate and TRIM_CLASSES[e:GetClass()] and not e:GetNoDraw() then
			e.PB_Trimmed = true
			e:SetNoDraw(true)
			e:DrawShadow(false)
			n = n + 1
		end
	end
	u.Trimmed = n
	Units.TrimmedParts = (Units.TrimmedParts or 0) + n
	return n
end

--- Draws again every part Units.Trim hid on U.
function Units.Untrim(u)
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e.PB_Trimmed then
			e.PB_Trimmed = nil
			e:SetNoDraw(false)
			e:DrawShadow(true)
		end
	end
	u.Trimmed = nil
end
hook.Add("PB_UnitReady", "PB_RenderTrim", function(u) timer.Simple(1, function() Units.Trim(u) end) end)

-- Distance detail: past LOD_FAR from every human, a PB vehicle stops drawing its small detail parts (bounding radius
-- under LOD_SMALL: bolts, hatches, track bits); its body and visual mesh stay, so it is still seen and fought at any
-- range. Checked once a second per vehicle; parts come back when a player gets close. Opt-in (pb_detail_lod): it hides
-- track links, so treads vanish at range; switching it off draws them again.
local DETAIL_FAR2, LOD_NEAR2, LOD_SMALL = 4000 * 4000, 3500 * 3500, 25
local function Detail(u, show)
	for _, e in ipairs(u.Ents or {}) do
		if IsValid(e) and e ~= u.Baseplate and e:GetClass() ~= "sent_prop2mesh" then
			if show then
				if e.PB_LodHidden then e.PB_LodHidden = nil e:SetNoDraw(false) end
			elseif not e:GetNoDraw() and e:BoundingRadius() < LOD_SMALL then
				e.PB_LodHidden = true
				e:SetNoDraw(true)
			end
		end
	end
	u.LodFar = not show
end
--- One pass of both visual hooks over every live vehicle, applying the current settings (Humans: the human players).
function Units.LodStep(humans)
	local detail, trim = PB.CV.DetailLod:GetBool(), PB.CV.RenderTrim:GetBool()
	for _, u in ipairs(Units.List) do
		if u.Alive and u.Pos then
			if not trim and u.Trimmed then Units.Untrim(u)
			elseif trim and u.Trimmed == nil and u.Activated then Units.Trim(u) end
			if not detail then
				if u.LodFar then Detail(u, true) end
			else
				local near = math.huge
				for _, p in ipairs(humans) do near = math.min(near, p:GetPos():DistToSqr(u.Pos)) end
				if not u.LodFar and near > DETAIL_FAR2 then Detail(u, false)
				elseif u.LodFar and near < LOD_NEAR2 then Detail(u, true) end
			end
		end
	end
end
timer.Create("PB_UnitLod", 1, 0, function()
	local humans = player.GetHumans()
	if #humans > 0 then Units.LodStep(humans) end
end)
