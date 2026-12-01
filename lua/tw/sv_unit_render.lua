-- What players see of TW vehicles: their side's livery, and render trim (a vehicle with a visual mesh stops drawing its
-- physical props; opt-in, undone when switched off). Loaded right after sv_unit.lua.

local IsValid = IsValid
local Units = TW.Units

-- Render trim: many dupes draw both their physical props and a visual mesh (prop2mesh) over them, so each vehicle is
-- drawn twice. On a vehicle that has a visual mesh, TW stops drawing the parts ACF's autotester says should be invisible
-- (physical props; parented armour props). NoDraw, not ACF's alpha 0: an alpha-0 prop still goes through the
-- translucent pass. Owner render A/B (gm_guadalcanal): hiding TW vehicles took the client from 6.9 to 22.7 FPS.
-- Opt-in (tw_render_trim): every part TW hid comes back when the setting is switched off.
local TRIM_CLASSES = { prop_physics = true, primitive_shape = true, primitive_ladder = true, primitive_rail_slider = true, primitive_staircase = true }
function Units.Trim(unit)
	if not (TW.CV.RenderTrim:GetBool() and unit.Alive and IsValid(unit.Baseplate)) then return 0 end
	local hasMesh = false
	for _, ent in ipairs(unit.Ents or {}) do if IsValid(ent) and ent:GetClass() == "sent_prop2mesh" then hasMesh = true break end end
	unit.Trimmed = 0
	if not hasMesh then return 0 end
	local hidden = 0
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent ~= unit.Baseplate and TRIM_CLASSES[ent:GetClass()] and not ent:GetNoDraw() then
			ent.TW_Trimmed = true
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
		if IsValid(ent) and ent.TW_Trimmed then
			ent.TW_Trimmed = nil
			ent:SetNoDraw(false)
			ent:DrawShadow(true)
		end
	end
	unit.Trimmed = nil
end
hook.Add("TW_UnitReady", "TW_RenderTrim", function(unit) timer.Simple(1, function() Units.Trim(unit) end) end)

-- Livery: a side's vehicles wear its colour. Each visual-mesh (prop2mesh) controller keeps its brightness and takes the
-- side's hue, so dark running gear stays dark and pale panels show the colour; near-black parts (tracks, barrels) are
-- left as they are. Once, when the vehicle is ready: a few small controller updates, nothing per tick. Bundled and
-- generated (arsenal) vehicles only: a player's own dupe, a recreated clan tank say, keeps the look its builder gave it.
local LIVERY_DARK = 25 -- brightness (0-255) under which a part keeps its colour

--- Col (a controller colour, 0-255) in the side colour Side (a Vector, 0-1) at Col's own brightness. Returns a new table.
function Units.LiveryColor(col, side)
	local bright = 0.299 * col.r + 0.587 * col.g + 0.114 * col.b
	local sideBright = 0.299 * side.x + 0.587 * side.y + 0.114 * side.z
	if bright < LIVERY_DARK or sideBright <= 0 then return { r = col.r, g = col.g, b = col.b, a = col.a } end
	local scale = bright / (sideBright * 255)
	local function Channel(value) return math.Clamp(math.floor(value * 255 * scale + 0.5), 0, 255) end
	return { r = Channel(side.x), g = Channel(side.y), b = Channel(side.z), a = col.a }
end

--- Tints Unit's visual meshes in its side's colour. Returns how many controllers changed.
function Units.Livery(unit)
	local entry, base = unit.Entry, unit.Base
	if not (TW.CV.Livery:GetBool() and entry and (entry.Bundled or entry.Designed) and IsValid(base)) then return 0 end
	local side, changed = base:GetFactionColor(), 0
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent:GetClass() == "sent_prop2mesh" and ent.SetControllerCol then
			for index, info in ipairs(ent.prop2mesh_controllers or {}) do
				if info.col then
					ent:SetControllerCol(index, Units.LiveryColor(info.col, side))
					changed = changed + 1
				end
			end
		end
	end
	unit.Livery = changed
	return changed
end
hook.Add("TW_UnitReady", "TW_Livery", function(unit) Units.Livery(unit) end)

--- One pass over every live vehicle, applying the current render trim setting.
function Units.LodStep()
	local trim = TW.CV.RenderTrim:GetBool()
	for _, unit in ipairs(Units.List) do
		if unit.Alive and unit.Pos then
			if not trim and unit.Trimmed then Units.Untrim(unit)
			elseif trim and unit.Trimmed == nil and unit.Activated then Units.Trim(unit) end
		end
	end
end
timer.Create("TW_UnitLod", 1, 0, function()
	if #player.GetHumans() > 0 then Units.LodStep() end
end)
