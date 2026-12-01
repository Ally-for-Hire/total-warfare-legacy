-- Doctrine arsenals (dev/docs/ARSENAL.md stage 1), part one: reading a decoded chassis dupe's armour. Pure Lua on the
-- decoded table (V.Decode / TW.Codec), no entities, so it runs headless and at decode time only.
--
-- A plate is a `primitive_shape` cube with an ACF armour mesh. Its normal is its thinnest local axis, pointed away from
-- the middle of the vehicle's armour; its facing is that normal in the baseplate frame (forward = the baseplate's yaw,
-- up = world up): Top, Bottom, Front, Rear or Side. It is external when no other armour part lies beyond it along that
-- normal (a ray from its outer face against each part's oriented box), so only the outer skin takes facing genes (Front/Side/Rear/Top).
TW = TW or {}
TW.Arsenal = TW.Arsenal or {}
local Ar = TW.Arsenal

local rad, cos, sin, sqrt, max = math.rad, math.cos, math.sin, math.sqrt, math.max
Ar.UP_DOT = 0.7      -- a normal this close to straight up (or down) is Top (Bottom)
Ar.FRONT_DOT = 0.5   -- a level normal this close to forward (backward) is Front (Rear); the rest is Side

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
			local ang = phys.Angle or { p = 0, y = 0, r = 0 }
			parts[#parts + 1] = { Id = id, Ent = ent, Pos = phys.Pos, Ang = ang, Axes = { Ar.Axes(ang) }, Size = size, Radius = half,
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

-- Where a ray (origin O, unit direction D) enters Part's oriented box, or nil (slab test in the part's own frame).
-- A part with no primitive size is a small sphere of NO_SIZE_R.
Ar.NO_SIZE_R = 12
local function RayHits(part, o, d)
	local to = { x = part.Pos.x - o.x, y = part.Pos.y - o.y, z = part.Pos.z - o.z }
	if not part.Size then
		local along = Dot(to, d)
		local offSq = Dot(to, to) - along * along
		if along > 0 and offSq < Ar.NO_SIZE_R * Ar.NO_SIZE_R then return along end
		return nil
	end
	local axes, half = part.Axes, { part.Size.x / 2, part.Size.y / 2, part.Size.z / 2 }
	local enter, leave = -math.huge, math.huge
	for k = 1, 3 do
		local e = Dot(axes[k], to)  -- the part's centre along this axis, seen from O
		local f = Dot(axes[k], d)
		if math.abs(f) < 1e-9 then
			if math.abs(e) > half[k] then return nil end
		else
			local t1, t2 = (e - half[k]) / f, (e + half[k]) / f
			if t1 > t2 then t1, t2 = t2, t1 end
			if t1 > enter then enter = t1 end
			if t2 < leave then leave = t2 end
			if enter > leave then return nil end
		end
	end
	return leave > 0 and enter or nil
end

-- Whether another armour part lies beyond Plate along Normal (it shields that face from outside): a ray from the plate's
-- outer face against every other part's box.
local function Covered(plate, normal, parts, thick)
	local o = { x = plate.Pos.x + normal.x * thick, y = plate.Pos.y + normal.y * thick, z = plate.Pos.z + normal.z * thick }
	for _, other in ipairs(parts) do
		if other ~= plate then
			local t = RayHits(other, o, normal)
			if t and t > 0 then return true end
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
				Facing = Ar.Facing(normal, forward, up), External = not Covered(part, normal, parts, thick / 2 + 0.5) }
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

-- Designs (A7) ---------------------------------------------------------------------------------------------------------
Ar.FACINGS = { "Front", "Side", "Rear", "Top" } -- the facing genes; Bottom plates are left alone
Ar.FACING_SET = { Front = true, Side = true, Rear = true, Top = true }

--- A deep copy of a decoded table: engine vectors and angles are copied by value, test tables keep their metatables.
--- A live decode holds cycles and shared tables (an entity referenced from two places): each table is copied once
--- (Seen), so the copy has the same shape.
function Ar.Copy(value, seen)
	local kind = type(value)
	if kind == "Vector" then return Vector(value.x, value.y, value.z) end
	if kind == "Angle" then return Angle(value.p, value.y, value.r) end
	if kind ~= "table" then return value end
	seen = seen or {}
	if seen[value] then return seen[value] end
	local out = {}
	seen[value] = out
	for key, item in pairs(value) do out[Ar.Copy(key, seen)] = Ar.Copy(item, seen) end
	return setmetatable(out, getmetatable(value))
end

--- Whether Genome is a usable design genome: a table whose facing genes, if set, are numbers. Untrusted input.
function Ar.ValidGenome(genome)
	if type(genome) ~= "table" then return false end
	for _, facing in ipairs(Ar.FACINGS) do
		local gene = genome[facing]
		if gene ~= nil and (type(gene) ~= "number" or gene ~= gene) then return false end
	end
	local ammo = genome.Ammo
	if not (ammo == nil or type(ammo) == "number" and ammo >= 0 and ammo <= 1) then return false end
	local mat = genome.Mat
	if mat == nil then return true end
	if type(mat) ~= "table" then return false end
	for facing, name in pairs(mat) do
		if not (Ar.FACING_SET[facing] and (name == "RHA" or Ar.MATERIALS[name])) then return false end
	end
	return true
end

-- The material gene (A5): Mat = { [facing] = "HHRHA" | "NERA" }. On the external plates of that facing, convexes of
-- plain RHA become that material at the same thickness (HHRHA: same mass, harder, brittle; NERA: a third of the mass,
-- as good against HEAT, weak against kinetic rounds). Materials a builder chose on purpose stay; ACF rebuilds the mesh
-- and its mass from the new densities.
Ar.MATERIALS = { HHRHA = true, NERA = true }
Ar.MAT_ALLOWED = { hunter = { HHRHA = true, NERA = true }, prober = { HHRHA = true, NERA = true }, raider = { NERA = true } }

--- Sets every RHA convex of Ent's armour mesh to Material. Returns how many changed.
function Ar.SetMaterial(ent, material)
	local mesh = ent.EntityMods and ent.EntityMods.ACF_ArmorMesh
	if not (mesh and type(mesh.Materials) == "table" and Ar.MATERIALS[material]) then return 0 end
	local changed = 0
	for convex, name in pairs(mesh.Materials) do
		if name == "RHA" then mesh.Materials[convex], changed = material, changed + 1 end
	end
	if changed > 0 then ent.ACF_Volumetric_Mesh = nil end
	return changed
end

-- The ammo gene (A6): Ammo is the kinetic share, 0 to 1. A gun fires from the lowest AmmoStage crate that still has
-- rounds, so for every gun carrying both kinetic and chemical crates the favoured class goes to stage 1 and the other
-- to stage 2. Crates of other types (HE, smoke) and guns with one class keep their stages; nothing else is edited.
Ar.AMMO_CLASS = { AP = "KE", APHE = "KE", APFSDS = "KE", APDS = "KE", APCR = "KE", HEAT = "CE", HEATFS = "CE" }

--- "KE", "CE" or nil for a crate's ammo type name ("ACF.Ammunition.HEAT" or "HEAT").
function Ar.AmmoClass(typeName)
	if type(typeName) ~= "string" then return nil end
	return Ar.AMMO_CLASS[typeName:match("([%w_]+)$") or ""]
end

--- Restages Dupe's crates for the kinetic share Ammo. Returns how many crates changed.
function Ar.SetAmmo(dupe, ammo)
	local byGun = {}
	for _, ent in pairs(dupe.Entities) do
		local data = type(ent) == "table" and ent.Class == "acf_ammo" and ent.ACF_UserData
		local class = data and type(data.AmmoType) == "table" and Ar.AmmoClass(data.AmmoType.Type)
		local gun = class and type(data.Weapon) == "table" and data.Weapon.Type
		if gun then
			byGun[gun] = byGun[gun] or { KE = {}, CE = {} }
			table.insert(byGun[gun][class], data)
		end
	end
	local first = ammo >= 0.5 and "KE" or "CE"
	local changed = 0
	for _, crates in pairs(byGun) do
		if #crates.KE > 0 and #crates.CE > 0 then
			for class, list in pairs(crates) do
				local stage = class == first and 1 or 2
				for _, data in ipairs(list) do
					if data.AmmoStage ~= stage then data.AmmoStage, changed = stage, changed + 1 end
				end
			end
		end
	end
	return changed
end

--- Applies Genome's facing genes to every external plate of Dupe (edits it in place). Returns how many plates changed.
function Ar.Apply(dupe, genome)
	local changed = 0
	for _, plate in ipairs(Ar.Plates(dupe)) do
		local gene = plate.External and genome[plate.Facing]
		if gene and gene ~= 1 and Ar.Thicken(dupe.Entities[plate.Id], plate, gene) ~= 0 then changed = changed + 1 end
		local material = plate.External and genome.Mat and genome.Mat[plate.Facing]
		if material and Ar.SetMaterial(dupe.Entities[plate.Id], material) > 0 then changed = changed + 1 end
	end
	if genome.Ammo then changed = changed + Ar.SetAmmo(dupe, genome.Ammo) end
	return changed
end

--- A design's decode cache from its chassis's (sv_vehicles.lua V.Decode): the same fields over an edited deep copy of
--- the dupe. A bad genome or a failed edit gives the unedited chassis (Fallback set). The chassis cache is never touched.
function Ar.Design(chassisCache, genome)
	local design = {}
	for key, item in pairs(chassisCache) do design[key] = item end
	if not Ar.ValidGenome(genome) then design.Fallback = "bad genome" return design end
	local dupe = Ar.Copy(chassisCache.Dupe)
	local ok, changed = pcall(Ar.Apply, dupe, genome)
	if not ok then design.Fallback = tostring(changed) return design end
	design.Dupe, design.Changed = dupe, changed
	return design
end

-- Legality (A11, step 1): the dupe-level part of ACF's own paste tests (acf_baseplate/modules/autotest.lua), read off a
-- decoded dupe so a generated chassis (or any dupe) is judged before it reaches the game. Crew, links, orientation and
-- AIO discovery need the spawned contraption and stay ACF's. Armour is judged from the stored materials only.
Ar.LEGAL = { Entities = 150, Physical = 11, PerEntity = 9, Constraints = 50 }
local PARENTED_VISIBLE = { prop_physics = true, primitive_shape = true } -- the classes ACF checks when parented
local RENDERMODE_NONE = 10

local function Visible(ent)
	local colour = ent.EntityMods and ent.EntityMods.colour
	if ent.NoDraw or colour and colour.RenderMode == RENDERMODE_NONE then return false end
	local alpha = colour and colour.Color and tonumber(colour.Color.a)
	return alpha == nil or alpha ~= 0
end

local function Whitelisted(model)
	local name = type(model) == "string" and model:match("([^/]+)%.mdl$") or ""
	local prefix = name:match("^(%a+_)")
	return prefix == "antenna_" or prefix == "light_"
end

--- The faults of Dupe against ACF's paste tests: { { Test, Msg }, ... } (empty: legal by the dupe-level tests).
function Ar.Legal(dupe)
	local faults, limits = {}, Ar.LEGAL
	local function Fault(test, msg) faults[#faults + 1] = { Test = test, Msg = msg } end
	local entities, count = dupe.Entities or {}, 0
	local constrained, constraints = {}, 0
	for _, con in pairs(dupe.Constraints or {}) do
		constraints = constraints + 1
		for _, side in pairs(type(con) == "table" and con.Entity or {}) do
			local index = type(side) == "table" and side.Index
			if index then constrained[index] = (constrained[index] or 0) + 1 end
		end
	end
	local physical, p2m = 0, false
	for index, ent in pairs(entities) do
		if type(ent) == "table" then
			count = count + 1
			local parented = ent.BuildDupeInfo and ent.BuildDupeInfo.DupeParentID ~= nil
			local mods = ent.EntityMods or {}
			if ent.Class == "sent_prop2mesh" then p2m = true end
			if parented then
				if constrained[index] then Fault("ParentedConstraints", tostring(ent.Class) .. " " .. index .. " is both parented and constrained") end
				if PARENTED_VISIBLE[ent.Class] and not Whitelisted(ent.Model) and Visible(ent) then
					Fault("ParentedVisibility", tostring(ent.Class) .. " " .. index .. " is parented and visible")
				end
			else
				physical = physical + 1
				if ent.Class ~= "acf_baseplate" then
					if not mods.MakeSphericalCollisions and Visible(ent) then Fault("PhysicalVisibility", tostring(ent.Class) .. " " .. index .. " is physical and visible") end
					if (constrained[index] or 0) > limits.PerEntity then Fault("PhysicalConstraints", tostring(ent.Class) .. " " .. index .. " has " .. constrained[index] .. " constraints") end
				end
			end
			local stored = mods.ACF_ArmorMesh
			if stored and type(stored.Materials) == "table" and not mods.ACF_Armor then
				for convex, name in pairs(stored.Materials) do
					if name == "Default" then Fault("Unarmored", tostring(ent.Class) .. " " .. index .. " convex " .. tostring(convex) .. " has no armour") break end
				end
			end
		end
	end
	if count > limits.Entities then Fault("EntityCount", count .. " entities > " .. limits.Entities) end
	if physical > limits.Physical then Fault("PhysicalCount", physical .. " physical entities > " .. limits.Physical) end
	if constraints > limits.Constraints then Fault("ConstraintCount", constraints .. " constraints > " .. limits.Constraints) end
	if not p2m then Fault("P2MController", "no prop2mesh controller") end
	return faults
end

-- The arsenal (A8): each doctrine keeps one design per chassis (up to SIZE chassis), each a chassis id and a genome,
-- persisted in FILE. Seeds follow
-- the doctrine's taste (raiders strip armour for speed, hunters thicken the front they fight with); mutations stay
-- inside the gene bounds. Files are untrusted: Ar.Validate keeps only well-formed designs and is the only way in.
Ar.SIZE, Ar.FILE = 32, "tw_bases/arsenal.json"
Ar.MAX_ID = 160
Ar.SEED = {
	standard = { Front = 1, Side = 1, Rear = 1, Top = 1, Ammo = 0.5 },
	raider = { Front = 0.8, Side = 0.7, Rear = 0.7, Top = 0.8, Ammo = 0.3 }, -- ambushers: HEAT first
	hunter = { Front = 1.35, Side = 0.9, Rear = 0.8, Top = 0.9, Ammo = 0.75 }, -- tank killers: kinetic first
	prober = { Front = 0.9, Side = 0.85, Rear = 0.8, Top = 0.85, Ammo = 0.5 },
}
Ar.SEED_SPREAD, Ar.MUTATE_STEP = 0.1, 0.12

-- Doctrine bounds keep the sides apart (ARSENAL.md stage 2): mutation and directed steps stay inside them, so doctrines
-- counter-adapt without converging. { [facing] = { min, max } }; a missing facing has the global range.
Ar.BOUNDS = {
	hunter = { Front = { 1.2, 1.6 } },
	raider = { Front = { 0.6, 1 }, Side = { 0.6, 1 }, Rear = { 0.6, 1 }, Top = { 0.6, 1 } },
	prober = { Front = { 0.6, 1.1 }, Side = { 0.6, 1.1 }, Rear = { 0.6, 1.1 }, Top = { 0.6, 1.1 } },
}

local function Share(v) return max(0, math.min(1, v)) end

local function Clamp(v, doctrine, facing)
	local range = Ar.BOUNDS[doctrine] and Ar.BOUNDS[doctrine][facing]
	return max(range and range[1] or Ar.THICK_MIN, math.min(range and range[2] or Ar.THICK_MAX, v))
end

--- A new genome for Doctrine: its seed with each gene moved by up to SEED_SPREAD. Rand() gives 0..1.
function Ar.Seed(doctrine, rand)
	local seed, genome = Ar.SEED[doctrine] or Ar.SEED.standard, {}
	for _, facing in ipairs(Ar.FACINGS) do genome[facing] = Clamp(seed[facing] + (rand() * 2 - 1) * Ar.SEED_SPREAD, doctrine, facing) end
	genome.Ammo = Share(seed.Ammo + (rand() * 2 - 1) * Ar.SEED_SPREAD)
	return genome
end

--- A copy of Genome with each gene moved by up to MUTATE_STEP (times Scale, default 1), kept in bounds.
function Ar.Mutate(genome, rand, scale)
	local out = {}
	for _, facing in ipairs(Ar.FACINGS) do out[facing] = Clamp((genome[facing] or 1) + (rand() * 2 - 1) * Ar.MUTATE_STEP * (scale or 1)) end
	out.Ammo = Share((genome.Ammo or 0.5) + (rand() * 2 - 1) * Ar.MUTATE_STEP * (scale or 1))
	if genome.Mat then
		out.Mat = {}
		for facing, name in pairs(genome.Mat) do out.Mat[facing] = name end -- materials change only by a directed step
	end
	return out
end

-- Evolution (A9): each hit on a designed vehicle is classed by where it came from in the vehicle's frame; a death adds its
-- hits' shares to its doctrine's record. When a doctrine evolves, every design takes a small random step and, if one
-- facing took at least DIRECT_SHARE of the lethal hits, a directed step: that facing up, another down by the same
-- amount (Front pays for the rest; Side pays for Front), all within the doctrine's bounds.
Ar.EVOLVE_JITTER, Ar.DIRECT_STEP, Ar.DIRECT_SHARE = 0.25, 0.1, 0.4
Ar.EVOLVE_DEATHS, Ar.DAY_DEATHS = 6, 2
Ar.AMMO_STEP, Ar.DRY_SHARE = 0.2, 0.5
Ar.HEAT_SHARE = 0.5 -- the directed facing's lethal hits from chemical rounds: NERA at or above, a kinetic answer at 1 - it or below -- at least DRY_SHARE of deaths without a kill: Ammo steps toward the other class

--- The facing a shot came from, given the unit direction toward the shooter as (forward, right, up) components.
function Ar.FacingOf(forward, right, up)
	if up >= 0.6 then return "Top" end
	if math.abs(forward) >= math.abs(right) then return forward >= 0 and "Front" or "Rear" end
	return "Side"
end

--- Adds one death to Record[doctrine]: each facing gains its share of Hits ({ [facing] = count }). A death with no
--- recorded hits counts as a death only; KilledNothing also counts it as dry (it died without a kill). Hits.CE
--- ({ [facing] = count }) are the hits by chemical rounds; Rec.CE[facing] gains their share the same way.
function Ar.RecordDeath(record, doctrine, hits, killedNothing)
	local rec = record[doctrine] or { Deaths = 0 }
	record[doctrine] = rec
	rec.Deaths = rec.Deaths + 1
	if killedNothing then rec.Dry = (rec.Dry or 0) + 1 end
	local total = 0
	for _, facing in ipairs(Ar.FACINGS) do total = total + (hits and hits[facing] or 0) end
	if total > 0 then
		rec.CE = rec.CE or {}
		for _, facing in ipairs(Ar.FACINGS) do
			rec[facing] = (rec[facing] or 0) + (hits[facing] or 0) / total
			rec.CE[facing] = (rec.CE[facing] or 0) + (hits.CE and hits.CE[facing] or 0) / total
		end
	end
	return rec
end

--- Evolves List (a doctrine's designs) from Rec (its record): new genomes, N up by one. Returns the facing that took the
--- directed step and its share, or nil; third, true when the ammo stepped toward the other class; fourth, the material
--- the directed facing changed to, if any.
function Ar.Evolve(list, doctrine, rec, rand)
	local top, share = nil, 0
	for _, facing in ipairs(Ar.FACINGS) do
		local part = (rec[facing] or 0) / math.max(rec.Deaths, 1)
		if part > share then top, share = facing, part end
	end
	local directed = share >= Ar.DIRECT_SHARE and top or nil
	local payer = directed == "Front" and "Side" or "Front"
	local dry = (rec.Dry or 0) / math.max(rec.Deaths, 1) >= Ar.DRY_SHARE
	-- The directed facing's material: mostly HEAT -> NERA; NERA losing to kinetic rounds -> HHRHA (or back to RHA).
	local material, allowed = nil, Ar.MAT_ALLOWED[doctrine] or {}
	if directed then
		local heat = (rec.CE and rec.CE[directed] or 0) / math.max(rec[directed] or 0, 1e-9)
		if heat >= Ar.HEAT_SHARE and allowed.NERA then material = "NERA"
		elseif heat <= 1 - Ar.HEAT_SHARE then material = allowed.HHRHA and "HHRHA" or "RHA" end
	end
	local changedMat
	for _, design in ipairs(list) do
		local genome = Ar.Mutate(design.Genome, rand, Ar.EVOLVE_JITTER)
		if directed then
			genome[directed] = genome[directed] + Ar.DIRECT_STEP
			genome[payer] = genome[payer] - Ar.DIRECT_STEP
		end
		for _, facing in ipairs(Ar.FACINGS) do genome[facing] = Clamp(genome[facing], doctrine, facing) end
		if dry then genome.Ammo = Share(genome.Ammo + (genome.Ammo >= 0.5 and -1 or 1) * Ar.AMMO_STEP) end
		local current = genome.Mat and genome.Mat[directed]
		if material and (material == "NERA" or current == "NERA") and material ~= current then
			genome.Mat = genome.Mat or {}
			genome.Mat[directed] = material ~= "RHA" and material or nil
			changedMat = material
		end
		design.Genome, design.N = genome, design.N + 1
	end
	return directed, share, dry, changedMat
end

local MAT_WORDS = { Front = "front", Side = "sides", Rear = "rear", Top = "roof" }

--- ", front NERA" style text for the materials most of List's designs carry ("" for none).
function Ar.MaterialText(list)
	local counts, parts = {}, {}
	for _, design in ipairs(list) do
		for facing, name in pairs(design.Genome.Mat or {}) do
			local key = MAT_WORDS[facing] .. " " .. name
			counts[key] = (counts[key] or 0) + 1
		end
	end
	for key, count in pairs(counts) do if count * 2 > #list then parts[#parts + 1] = key end end
	table.sort(parts)
	return #parts > 0 and (", " .. table.concat(parts, ", ")) or ""
end

local REPORT_WORDS = { Front = "front", Rear = "rear", Top = "roof", Left = "the left side", Right = "the right side" }

--- One line for a builder about a dead vehicle: "T-85M died after 7 hits: 4 from the left side, 2 front, 1 rear;
--- finished by Y-266 G with HEAT." Hits is the unit's record (facing counts, Side split into Left and Right).
function Ar.DeathReport(name, hits, killerName, round)
	hits = hits or {}
	local parts, total = {}, 0
	for _, facing in ipairs(Ar.FACINGS) do total = total + (hits[facing] or 0) end
	local counts = {}
	for _, key in ipairs({ "Left", "Right", "Front", "Rear", "Top" }) do counts[#counts + 1] = { Key = key, Count = hits[key] or 0 } end
	local unsplit = (hits.Side or 0) - (hits.Left or 0) - (hits.Right or 0)
	if unsplit > 0 then counts[#counts + 1] = { Key = "Side", Count = unsplit } end
	table.sort(counts, function(a, b) if a.Count ~= b.Count then return a.Count > b.Count end return a.Key < b.Key end)
	for _, item in ipairs(counts) do
		if item.Count > 0 then
			local word = REPORT_WORDS[item.Key] or "the side"
			parts[#parts + 1] = item.Count .. (word:find("side", 1, true) and " from " or " ") .. word
		end
	end
	local text = tostring(name) .. (total > 0 and string.format(" died after %d hit%s: %s", total, total == 1 and "" or "s", table.concat(parts, ", ")) or " died without a recorded hit")
	if killerName then text = text .. "; finished by " .. tostring(killerName) .. (round and (" with " .. round) or "") end
	return text .. "."
end

Ar.LastChange = Ar.LastChange or {} -- [doctrine] = short text of its last evolution, for Ar.Summary

--- One line for the side rows: the doctrine's arsenal mark and average armour per facing (1 = the stock vehicle), with
--- its last change. Nil for a doctrine that designs nothing.
function Ar.Summary(book, doctrine)
	local list = book and book[doctrine]
	if not (list and #list > 0) then return nil end
	local sum, mark, kinetic = {}, 1, 0
	for _, design in ipairs(list) do
		mark = math.max(mark, design.N)
		kinetic = kinetic + (design.Genome.Ammo or 0.5)
		for _, facing in ipairs(Ar.FACINGS) do sum[facing] = (sum[facing] or 0) + design.Genome[facing] end
	end
	local function Avg(facing) return sum[facing] / #list end
	local text = string.format("%s arsenal mk%d: front %.2f, sides %.2f, rear %.2f, roof %.2f", doctrine, mark, Avg("Front"), Avg("Side"), Avg("Rear"), Avg("Top"))
		.. (kinetic / #list >= 0.5 and ", kinetic first" or ", HEAT first") .. Ar.MaterialText(list)
	return Ar.LastChange[doctrine] and (text .. " (" .. Ar.LastChange[doctrine] .. ")") or text
end

--- The well-formed part of an arsenal read from a file: { [doctrine] = { { Chassis, Genome, N }, ... } }. Unknown
--- doctrines, bad chassis ids, bad genes and designs past SIZE are dropped; genes are clamped. Never errors.
function Ar.Validate(data)
	local out = {}
	if type(data) ~= "table" then return out end
	for doctrine, list in pairs(data) do
		if Ar.SEED[doctrine] and type(list) == "table" then
			local kept, seen = {}, {}
			for _, design in ipairs(list) do
				if #kept >= Ar.SIZE then break end
				local chassis = type(design) == "table" and design.Chassis
				if type(chassis) == "string" and #chassis > 0 and #chassis <= Ar.MAX_ID and not chassis:find("#", 1, true) and not seen[chassis] and Ar.ValidGenome(design.Genome) then
					seen[chassis] = true
					local genome = {}
					for _, facing in ipairs(Ar.FACINGS) do genome[facing] = Clamp(tonumber(design.Genome[facing]) or 1, doctrine, facing) end
					genome.Ammo = Share(tonumber(design.Genome.Ammo) or Ar.SEED[doctrine].Ammo) -- older books had no ammo gene
					local allowed = Ar.MAT_ALLOWED[doctrine] or {}
					for facing, name in pairs(type(design.Genome.Mat) == "table" and design.Genome.Mat or {}) do
						if Ar.FACING_SET[facing] and allowed[name] then genome.Mat = genome.Mat or {} genome.Mat[facing] = name end
					end
					kept[#kept + 1] = { Chassis = chassis, Genome = genome, N = math.floor(tonumber(design.N) or #kept + 1) }
				end
			end
			out[doctrine] = kept
		end
	end
	return out
end

-- Doctrines that design: standard's taste is the chassis itself, so it fields the chassis unedited.
Ar.DESIGNERS = { "hunter", "prober", "raider" }

--- Gives each designing doctrine a seeded design for every chassis id in Chassis (a sorted list) it has none for, up to
--- SIZE. Returns true when the book changed (so the caller saves it).
function Ar.Fill(book, chassis, rand)
	local changed = false
	for _, doctrine in ipairs(Ar.DESIGNERS) do
		local list = book[doctrine] or {}
		book[doctrine] = list
		local have = {}
		for _, design in ipairs(list) do have[design.Chassis] = true end
		for _, id in ipairs(chassis) do
			if #list >= Ar.SIZE then break end
			if not have[id] and not id:find("#", 1, true) and #id <= Ar.MAX_ID then
				list[#list + 1] = { Chassis = id, Genome = Ar.Seed(doctrine, rand), N = 1 }
				changed = true
			end
		end
	end
	return changed
end

-- Chassis metadata a design shows and is priced, typed and sorted by (its own live profile replaces Cost once fielded).
local COPIED = { "Type", "RawType", "Mobility", "MetaCost", "WeightT", "Pack", "PackName", "Author", "Role", "Bundled", "File", "Root" }

--- Replaces the designs in Library with Book's: one entry per design whose chassis is in Library, id
--- "chassis#doctrine#n", Designed, Enabled false (the commander judges it by its chassis; the menu lists chassis only).
function Ar.Publish(library, book)
	for id, entry in pairs(library) do if entry.Designed then library[id] = nil end end
	local count = 0
	for doctrine, list in pairs(book or {}) do
		for _, design in ipairs(list) do
			local chassis = library[design.Chassis]
			if chassis and not chassis.Designed then
				local id = design.Chassis .. "#" .. doctrine .. "#" .. design.N
				local entry = { ID = id, Designed = true, Chassis = design.Chassis, Genome = design.Genome, Doctrine = doctrine, Enabled = false, CostOverride = 0,
					Name = tostring(chassis.Name or design.Chassis) .. " (" .. doctrine .. " mk" .. design.N .. ")" }
				for _, key in ipairs(COPIED) do entry[key] = chassis[key] end
				library[id] = entry
				count = count + 1
			end
		end
	end
	return count
end

--- Loads the arsenal file (a missing or corrupt file is an empty arsenal) into Ar.Book.
function Ar.Load()
	local raw = file and file.Read(Ar.FILE, "DATA")
	local ok, data = pcall(function() return raw and #raw < 1e6 and util.JSONToTable(raw) or nil end)
	Ar.Book = Ar.Validate(ok and data or nil)
	return Ar.Book
end

--- Saves Ar.Book.
function Ar.Save()
	if not (file and util) then return end
	file.CreateDir("tw_bases")
	file.Write(Ar.FILE, util.TableToJSON(Ar.Book or {}))
end

return Ar
