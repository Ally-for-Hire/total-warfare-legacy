-- Doctrine arsenals (dev/docs/ARSENAL.md stage 1), part one: reading a decoded chassis dupe's armour. Pure Lua on the
-- decoded table (V.Decode / TW.Codec), no entities, so it runs headless and at decode time only.
--
-- A plate is a `primitive_shape` cube with an ACF armour mesh. Its normal is its thinnest local axis, pointed away from
-- the middle of the vehicle's armour; its facing is that normal in the baseplate frame (forward = the baseplate's yaw,
-- up = world up): Top, Bottom, Front, Rear or Side. It is external when no other armour part lies beyond it along that
-- normal (a ray against each part's bounding sphere), so only the outer skin takes facing genes (Front/Side/Rear/Top).
TW = TW or {}
TW.Arsenal = TW.Arsenal or {}
local Ar = TW.Arsenal

local rad, cos, sin, sqrt, max = math.rad, math.cos, math.sin, math.sqrt, math.max
Ar.UP_DOT = 0.7      -- a normal this close to straight up (or down) is Top (Bottom)
Ar.FRONT_DOT = 0.5   -- a level normal this close to forward (backward) is Front (Rear); the rest is Side
Ar.SHADOW = 0.8      -- a part covers a ray when the ray passes within this share of its bounding radius

local function Angles(ang)
	return ang.p or ang.pitch or ang[1] or 0, ang.y or ang.yaw or ang[2] or 0, ang.r or ang.roll or ang[3] or 0
end

--- The local axes of a Source angle in world space: forward (local x), left (local y), up (local z), each {x, y, z}.
function Ar.Axes(ang)
	local p, y, r = Angles(ang)
	p, y, r = rad(p), rad(y), rad(r)
	local sp, cp, sy, cy, sr, cr = sin(p), cos(p), sin(y), cos(y), sin(r), cos(r)
	local fwd = { x = cp * cy, y = cp * sy, z = -sp }
	local right = { x = -sr * sp * cy + cr * sy, y = -sr * sp * sy - cr * cy, z = -sr * cp }
	local up = { x = cr * sp * cy + sr * sy, y = cr * sp * sy - sr * cy, z = cr * cp }
	return fwd, { x = -right.x, y = -right.y, z = -right.z }, up
end

local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

--- Armour parts of a decoded dupe: { Id, Pos, Size, Radius, Cube (a primitive cube with a mesh: a plate candidate) }.
function Ar.Parts(dupe)
	local parts = {}
	for id, ent in pairs(dupe.Entities or {}) do
		local phys = ent.PhysicsObjects and ent.PhysicsObjects[0]
		local mods = ent.EntityMods
		local armoured = mods and (mods.ACF_ArmorMesh or mods.ACF_Armor)
		if phys and phys.Pos and armoured then
			local dt, size = ent.DT or {}, nil
			if ent.Class == "primitive_shape" or ent.ClassName == "primitive_shape" then size = dt.PrimSIZE end
			local half = size and sqrt(size.x * size.x + size.y * size.y + size.z * size.z) / 2 or 24
			parts[#parts + 1] = { Id = id, Ent = ent, Pos = phys.Pos, Ang = phys.Angle or { p = 0, y = 0, r = 0 }, Size = size, Radius = half,
				Cube = size ~= nil and dt.PrimTYPE == "cube" and mods.ACF_ArmorMesh ~= nil }
		end
	end
	return parts
end

--- The baseplate's forward (level) and world up of a decoded dupe; forward is +x when there is no baseplate.
function Ar.Frame(dupe)
	for _, ent in pairs(dupe.Entities or {}) do
		local phys = ent.PhysicsObjects and ent.PhysicsObjects[0]
		if ent.Class == "acf_baseplate" and phys and phys.Angle then
			local _, yaw = Angles(phys.Angle)
			return { x = cos(rad(yaw)), y = sin(rad(yaw)), z = 0 }, { x = 0, y = 0, z = 1 }
		end
	end
	return { x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }
end

--- Facing of an outward Normal in the frame (Forward, Up): "Top", "Bottom", "Front", "Rear" or "Side".
function Ar.Facing(normal, forward, up)
	local vertical = Dot(normal, up)
	if vertical >= Ar.UP_DOT then return "Top" end
	if vertical <= -Ar.UP_DOT then return "Bottom" end
	local ahead = Dot(normal, forward) / max(sqrt(max(1 - vertical * vertical, 1e-9)), 1e-9)
	if ahead >= Ar.FRONT_DOT then return "Front" end
	if ahead <= -Ar.FRONT_DOT then return "Rear" end
	return "Side"
end

-- Whether another part lies beyond Plate along Normal (it shields that face from outside).
local function Covered(plate, normal, parts, thick)
	for _, other in ipairs(parts) do
		if other ~= plate then
			local to = { x = other.Pos.x - plate.Pos.x, y = other.Pos.y - plate.Pos.y, z = other.Pos.z - plate.Pos.z }
			local along = Dot(to, normal)
			if along > thick then
				local offSq = Dot(to, to) - along * along
				local reach = other.Radius * Ar.SHADOW
				if offSq < reach * reach then return true end
			end
		end
	end
	return false
end

--- Reads every plate of a decoded dupe: { { Id, Facing, External, Normal, Axis (1 x, 2 y, 3 z: the thin local axis),
--- Thickness }, ... } for each primitive cube with an armour mesh. Pure.
function Ar.Plates(dupe)
	local parts = Ar.Parts(dupe)
	local forward, up = Ar.Frame(dupe)
	local cx, cy, cz, n = 0, 0, 0, 0
	for _, part in ipairs(parts) do cx, cy, cz, n = cx + part.Pos.x, cy + part.Pos.y, cz + part.Pos.z, n + 1 end
	if n == 0 then return {} end
	local mid = { x = cx / n, y = cy / n, z = cz / n }
	local plates = {}
	for _, part in ipairs(parts) do
		if part.Cube then
			local size = part.Size
			local axis, thick = 1, size.x
			if size.y < thick then axis, thick = 2, size.y end
			if size.z < thick then axis, thick = 3, size.z end
			local ax = { Ar.Axes(part.Ang) }
			local normal = ax[axis]
			local out = { x = part.Pos.x - mid.x, y = part.Pos.y - mid.y, z = part.Pos.z - mid.z }
			if Dot(normal, out) < 0 then normal = { x = -normal.x, y = -normal.y, z = -normal.z } end
			plates[#plates + 1] = { Id = part.Id, Axis = axis, Thickness = thick, Normal = normal,
				Facing = Ar.Facing(normal, forward, up), External = not Covered(part, normal, parts, thick / 2) }
		end
	end
	table.sort(plates, function(a, b) return tostring(a.Id) < tostring(b.Id) end)
	return plates
end

-- Thickness (A5) -------------------------------------------------------------------------------------------------------
Ar.THICK_MIN, Ar.THICK_MAX = 0.6, 1.6 -- the facing genes' range (ARSENAL.md)

local function Vec(x, y, z) return Vector and Vector(x, y, z) or { x = x, y = y, z = z } end

--- Thickens Plate (from Ar.Plates) of the decoded entity Ent by Factor (clamped to THICK_MIN..THICK_MAX) outward only:
--- the inner face stays where it is, so nothing inside is crowded. The centre moves out by half the change; every clip
--- plane (proper_clipping, improved_clipping, clips: local to the centre) is moved back by that shift so the plate keeps
--- its clipped shape. The stored volumetric mesh is dropped (ACF rebuilds it from the new shape) and the armour mass
--- scales with the thickness. Edits Ent in place (callers pass a copy). Returns the thickness change in units.
function Ar.Thicken(ent, plate, factor)
	factor = math.Clamp and math.Clamp(factor, Ar.THICK_MIN, Ar.THICK_MAX) or max(Ar.THICK_MIN, math.min(Ar.THICK_MAX, factor))
	local dt, phys = ent.DT, ent.PhysicsObjects and ent.PhysicsObjects[0]
	if not (dt and dt.PrimSIZE and phys and phys.Pos) or factor == 1 then return 0 end
	local key = ({ "x", "y", "z" })[plate.Axis]
	local old = dt.PrimSIZE[key]
	local grow = old * factor - old
	local size = { x = dt.PrimSIZE.x, y = dt.PrimSIZE.y, z = dt.PrimSIZE.z }
	size[key] = old + grow
	dt.PrimSIZE = Vec(size.x, size.y, size.z)
	-- The outward direction in the plate's own frame: + or - along its thin axis.
	local axisWorld = ({ Ar.Axes(phys.Angle or { p = 0, y = 0, r = 0 }) })[plate.Axis]
	local sign = Dot(axisWorld, plate.Normal) >= 0 and 1 or -1
	local shift = { x = 0, y = 0, z = 0 }
	shift[key] = sign * grow / 2
	local n = plate.Normal
	phys.Pos = Vec(phys.Pos.x + n.x * grow / 2, phys.Pos.y + n.y * grow / 2, phys.Pos.z + n.z * grow / 2)
	if ent.Pos then ent.Pos = Vec(ent.Pos.x + n.x * grow / 2, ent.Pos.y + n.y * grow / 2, ent.Pos.z + n.z * grow / 2) end
	local mods = ent.EntityMods or {}
	for _, clip in ipairs(mods.proper_clipping or {}) do clip[2] = clip[2] - Dot(clip[1], shift) end
	local improved = mods.improved_clipping
	if improved and improved.Normals and improved.Distances then
		for i, normal in ipairs(improved.Normals) do improved.Distances[i] = improved.Distances[i] - Dot(normal, shift) end
	end
	for _, clip in ipairs(mods.clips or {}) do
		if clip.n and clip.d then clip.d = clip.d - Dot(({ Ar.Axes(clip.n) })[1], shift) end
	end
	if mods.ACF_ArmorMesh and mods.ACF_ArmorMesh.OriginalMass then mods.ACF_ArmorMesh.OriginalMass = mods.ACF_ArmorMesh.OriginalMass * factor end
	ent.ACF_Volumetric_Mesh = nil
	return grow
end

return Ar
