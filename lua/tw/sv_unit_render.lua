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

-- Livery: a side's vehicles wear its colour as worn military paint, over the whole vehicle, never a toy colour or a
-- half-painted one. The side's hue is toned down and mixed with grime, never a toy colour; each part keeps its own light and dark
-- (compressed, so white panels do not glow) and weathers a little differently. Every drawn part is painted: each visual
-- mesh (prop2mesh) controller and each drawn prop, parented or not; near-black parts (tracks, barrels), hidden or clear
-- parts and glass keep their look. A part's colour before painting is kept, so painting again never darkens it. Once, when
-- the vehicle is ready: a few colour updates, nothing per tick. Bundled and generated (arsenal) vehicles only: a player's
-- own dupe, a recreated clan tank say, keeps the look its builder gave it.
local LIVERY_DARK = 25 -- brightness (0-255) under which a part keeps its colour
local KNEE = 110 -- brightness over which a part is compressed, so pale panels read as paint, not glow
local GRIME = { 0.40, 0.38, 0.32 } -- the dirt every paint is mixed with
local SATURATION, GRIME_SHARE, WEAR = 0.45, 0.30, 0.07 -- share of the side's saturation kept; of grime; panel-to-panel spread
-- Drawn classes that are not body panels: their own look stays.
local UNPAINTED = { sent_tanktracks_auto = true, sent_tanktracks_legacy = true, gmod_wire_lamp = true, gmod_lamp = true, gmod_light = true,
	gmod_wire_light = true, acf_crew = true, prop_vehicle_prisoner_pod = true }
local UNPAINTED_MAT = { "glass", "window", "light", "chrome", "sprites" }

--- Col (a part colour, 0-255) as the side colour Side (a Vector, 0-1) in worn paint; Wear (a number) varies the coat from
--- panel to panel. Returns a new table.
function Units.LiveryColor(col, side, wear)
	local bright = 0.299 * col.r + 0.587 * col.g + 0.114 * col.b
	local sideBright = 0.299 * side.x + 0.587 * side.y + 0.114 * side.z
	if bright < LIVERY_DARK or sideBright <= 0 then return { r = col.r, g = col.g, b = col.b, a = col.a } end
	-- The paint: the side's colour with its saturation cut, then grime mixed in.
	local s = { side.x, side.y, side.z }
	local paint = {}
	for i = 1, 3 do
		local toned = sideBright + (s[i] - sideBright) * SATURATION
		paint[i] = toned * (1 - GRIME_SHARE) + GRIME[i] * GRIME_SHARE
	end
	local paintBright = 0.299 * paint[1] + 0.587 * paint[2] + 0.114 * paint[3]
	-- The part's own brightness, compressed (white panels read as painted steel), with a little wear.
	local jitter = wear and ((math.sin(wear * 12.9898) * 43758.5453) % 1 - 0.5) * 2 * WEAR or 0
	local knee = bright > KNEE and KNEE + (bright - KNEE) * 0.45 or bright -- highlights pulled down, mid tones kept
	local target = knee * 0.92 * (1 + jitter)
	local scale = target / (paintBright * 255)
	local warm = jitter * 0.5 -- worn panels drift a touch towards rust, fresh ones towards the paint
	local function Channel(value, i)
		local v = value * 255 * scale
		if i == 1 then v = v * (1 + warm) elseif i == 3 then v = v * (1 - warm) end
		return math.Clamp(math.floor(v + 0.5), 0, 255)
	end
	return { r = Channel(paint[1], 1), g = Channel(paint[2], 2), b = Channel(paint[3], 3), a = col.a }
end

local function Paintable(ent)
	if UNPAINTED[ent:GetClass()] or ent:GetNoDraw() then return false end
	local col = ent:GetColor()
	if not col or col.a == 0 then return false end
	local mat = string.lower(ent:GetMaterial() or "")
	for _, word in ipairs(UNPAINTED_MAT) do if mat:find(word, 1, true) then return false end end
	return true
end

--- Paints Unit in its side's colour: every visual-mesh controller and every drawn prop. Returns how many changed.
function Units.Livery(unit)
	local entry, base = unit.Entry, unit.Base
	if not (TW.CV.Livery:GetBool() and entry and (entry.Bundled or entry.Designed) and IsValid(base)) then return 0 end
	local side, changed = base:GetFactionColor(), 0
	for n, ent in ipairs(unit.Ents or {}) do
		if not IsValid(ent) then -- gone between two lines: nothing to paint
		elseif ent:GetClass() == "sent_prop2mesh" then
			if ent.SetControllerCol then
				ent.TW_LiveryFrom = ent.TW_LiveryFrom or {}
				for index, info in ipairs(ent.prop2mesh_controllers or {}) do
					if info.col then
						local c = info.col -- prop2mesh writes a new colour into this same table: keep a copy
						local from = ent.TW_LiveryFrom[index] or { r = c.r, g = c.g, b = c.b, a = c.a }
						ent.TW_LiveryFrom[index] = from
						-- wear by the source colour, not the part: plates painted one colour stay one flat colour
						ent:SetControllerCol(index, Units.LiveryColor(from, side, (from.r * 3 + from.g * 5 + from.b * 7) % 97))
						changed = changed + 1
					end
				end
			end
		elseif ent.SetColor and Paintable(ent) then
			local from = ent.TW_LiveryFrom or ent:GetColor()
			ent.TW_LiveryFrom = from
			local c = Units.LiveryColor(from, side, n)
			ent:SetColor(Color and Color(c.r, c.g, c.b, c.a) or c)
			changed = changed + 1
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
