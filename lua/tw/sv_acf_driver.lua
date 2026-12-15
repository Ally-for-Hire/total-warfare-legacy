-- The ACF driver's read side: the one door the vehicle generator and the counter loop use to ask ACF for its numbers.
-- Live ACF class tables are the truth; TW.Toolkit (a generated snapshot) answers only when ACF is absent, as in headless
-- tests, and Drift compares the two so an ACF update shows up as a logged difference, not a silent miscalculation.
-- Every value is type-checked and bounded at the door; a material ACF does not describe well enough is left out.
TW = TW or {}
local Driver = {}
TW.AcfDriver = Driver

local ARMOR_BASE = "ACF.ArmorTypes.BaseArmorType"
local FIELDS = { "Density", "CostMul", "HealthMul", "KineticMul", "ChemicalMul", "SpallMul" } -- compared by Drift
-- ACF's armour entries that stand for something carried inside a vehicle (fuel, flesh, cells, boxed parts), not plate
local CONTENTS = { Default = true, Flesh = true, Diesel = true, Petrol = true, LiIon = true, Component = true }
local BOUND = 1e6

local function Number(value, low) return type(value) == "number" and value == value and value >= (low or 0) and value <= BOUND and value or nil end

-- one armour material in the driver's terms: rho t/m3, cost points/m3, ke and ce RHA multipliers, hp health per volume
-- against RHA, spall multiplier, and the reactive fields when ACF sets them
local function Material(class)
	if type(class) ~= "table" or type(class.ID) ~= "string" then return nil end
	local rho, cost, ke, ce = Number(class.Density, 1e-3), Number(class.CostMul), Number(class.KineticMul), Number(class.ChemicalMul)
	if not (rho and cost and ke and ce) then return nil end
	local mat = { id = class.ID, rho = rho, cost = cost, ke = ke, ce = ce, hp = Number(class.HealthMul) or 0, spall = Number(class.SpallMul) or 1,
		content = CONTENTS[class.ID] == true }
	if class.IsExplosive == true then
		mat.reactive = { threshold = Number(class.ExplosiveThreshold) or 0, filler = Number(class.ExplosiveFiller) or 0,
			unspent = Number(class.UnspentMul) or 1, clearance = Number(class.FlyerClearance) or 0 }
	end
	return mat
end

local function FromSnapshot(row)
	return Material({ ID = row.id, Density = row.Density, CostMul = row.CostMul, HealthMul = row.HealthMul, KineticMul = row.KineticMul,
		ChemicalMul = row.ChemicalMul, SpallMul = row.SpallMul, IsExplosive = row.IsExplosive })
end

--- ACF's armour classes right now, by id, or nil when ACF's class registry is not there.
function Driver.LiveArmor()
	local classes = ACF and ACF.Classes
	if not (type(classes) == "table" and type(classes.GetSubtypesAsList) == "function") then return nil end
	local ok, list = pcall(classes.GetSubtypesAsList, ARMOR_BASE)
	if not (ok and type(list) == "table") then return nil end
	local out = {}
	for _, class in ipairs(list) do
		local mat = Material(class)
		if mat then out[mat.id] = mat end
	end
	return next(out) and out or nil
end

local function Snapshot()
	local out = {}
	for _, row in ipairs(TW.Toolkit and TW.Toolkit.armor or {}) do
		local mat = FromSnapshot(row)
		if mat then out[mat.id] = mat end
	end
	return out
end

local cache
--- Every armour material by id, from live ACF when it answers, else the snapshot. Call Driver.Reset() to read again.
function Driver.Materials()
	if cache then return cache end
	local live = Driver.LiveArmor()
	cache = { by = live or Snapshot(), live = live ~= nil }
	return cache
end
function Driver.Reset() cache = nil end

function Driver.Armor(id) return Driver.Materials().by[id] end

--- The materials a plate can be made of, sorted by id so every caller sees one order.
function Driver.Plate()
	local out = {}
	for _, mat in pairs(Driver.Materials().by) do if not mat.content then out[#out + 1] = mat end end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

--- One of ACF's global numbers (ACF.EngineKwPerPoint, ACF.KwToHp ...): live when ACF has it, else the snapshot's.
function Driver.Global(name)
	local live = ACF and ACF[name]
	if Number(live) then return live end
	local snap = TW.Toolkit and TW.Toolkit.globals and TW.Toolkit.globals[name]
	return Number(snap)
end

--- Every layup that makes up the normal thicknesses Tk (against rods) and Tc (against shaped charges), in RHA metres: a
--- strike face a (m) of one material over an RHA backing b (m). ACF's thickness is line of sight times the material's
--- multiplier (damage_sv.lua getBulletDamage), so a face of a metres presents a * ke and a * ce. Points and mass are
--- linear in a between the places where a bound stops binding, so the cheapest layup of a material sits at one of
--- those: no face (RHA alone), a face that carries the kinetic need, the chemical need, or both.
function Driver.Layups(tk, tc)
	local rha = Driver.Armor("RHA")
	local out = {}
	if not rha then return out end
	local function Try(mat, a)
		local b = math.max(0, tk - mat.ke * a, tc - mat.ce * a)
		if a + b <= 0 then return end
		out[#out + 1] = { mat = mat, a = a, b = b, mass = a * mat.rho + b * rha.rho, points = a * mat.cost + b * rha.cost }
	end
	Try(rha, 0)
	for _, mat in ipairs(Driver.Plate()) do
		if mat ~= rha and not mat.reactive then
			for _, a in ipairs({ tk / mat.ke, tc / mat.ce, math.max(tk / mat.ke, tc / mat.ce) }) do
				if a > 0 and a < math.huge then Try(mat, a) end
			end
		end
	end
	return out
end

--- Where the numbers come from: "live" or "snapshot".
function Driver.Source() return Driver.Materials().live and "live" or "snapshot" end

--- The differences between live ACF and the snapshot: { "<id>.<field> snapshot a, ACF b", ... }, a material one side lacks
--- listed by name. Empty when they agree or when ACF is absent (nothing to compare).
function Driver.Drift()
	local live = Driver.LiveArmor()
	if not live then return {} end
	local out, seen = {}, {}
	for _, row in ipairs(TW.Toolkit and TW.Toolkit.armor or {}) do
		seen[row.id] = true
		local mat = live[row.id]
		if not mat then out[#out + 1] = row.id .. ": in the snapshot, not in ACF"
		else
			for _, field in ipairs(FIELDS) do
				local ours, theirs = row[field], ({ Density = mat.rho, CostMul = mat.cost, HealthMul = mat.hp, KineticMul = mat.ke, ChemicalMul = mat.ce, SpallMul = mat.spall })[field]
				if type(ours) == "number" and math.abs(ours - theirs) > 1e-6 * math.max(1, math.abs(theirs)) then
					out[#out + 1] = string.format("%s.%s: snapshot %s, ACF %s", row.id, field, tostring(ours), tostring(theirs))
				end
			end
		end
	end
	for id in pairs(live) do if not seen[id] then out[#out + 1] = id .. ": in ACF, not in the snapshot" end end
	table.sort(out)
	return out
end

-- The map and line reads of TW.Matter (sv_matter.lua): what ACF's own maths says a line meets. Every ACF function is
-- checked to exist before it is called and every number it returns is type-checked and bounded.
local WORLD_SHARE, WORLD_POWER, WORLD_SCALE, WORLD_UNKNOWN = 0.5, 0.9, 10000, 500

--- RHA millimetres one Source unit of a surface of density `density` (kg/m3) stops: ACF's rule for bullets that meet the
--- map (acf/ballistics/world_pen_sh.lua, GetPenetrationSetup). It is a copy of that rule, so a density the engine did not
--- describe takes ACF's own fallback; the GLuaTest spec lua/tests/tw/matter.lua compares it with ACF's function.
function Driver.WorldRHA(density)
	local d = Number(density, 1e-3)
	return (d and d * WORLD_SHARE or WORLD_UNKNOWN) ^ WORLD_POWER / WORLD_SCALE * (Driver.Global("InchToMm") or 25.4)
end

--- Whether ACF armours this entity: it answers ACF.Check and holds a volumetric mesh. Checking makes ACF set the entity up.
function Driver.Armoured(ent)
	if not (ACF and type(ACF.Check) == "function" and type(ACF.GetConvexHits) == "function") then return false end
	return ACF.Check(ent) and type(ent.ACF_Volumetric_Mesh) == "table" or false
end

--- The armour a line meets in one entity, in RHA mm, or nil when ACF does not armour it. `entry` is where the line enters,
--- `dir` its unit direction, `reach` how far the line goes past `entry`: a convex it ends inside counts only up to there.
--- ACF's own multiplier (kinetic, or chemical for a shaped charge) applies to each convex; destroyed convexes are transparent.
function Driver.LineArmour(ent, entry, dir, reach, chemical)
	if not Driver.Armoured(ent) then return nil end
	local hits = ACF.GetConvexHits(ent, entry, dir)
	if type(hits) ~= "table" then return nil end
	local mul, mm, total = chemical and "ChemicalMul" or "KineticMul", Driver.Global("InchToMm") or 25.4, 0
	for _, hit in ipairs(hits) do
		local kind = type(hit.ArmorType) == "table" and Number(hit.ArmorType[mul]) or nil
		local thick, from = Number(hit.GeoThick), hit.EntryPos
		if kind and thick and from then
			local inside = math.max(0, reach - (from - entry):Dot(dir))
			total = total + math.min(thick, inside * mm) * kind
		end
	end
	return total
end

--- The blast of what an ACF ammo crate or fuel tank holds, by ACF's own formulas (entities/acf_ammo and acf_fueltank,
--- Detonate): { Filler = kg of explosive, Radius = units }, or nil when ACF does not describe the entity or it is empty.
function Driver.StoredBlast(ent)
	local damage = ACF and ACF.Damage
	if not (damage and type(damage.getBlastRadius) == "function") then return nil end
	local class, filler = ent:GetClass(), nil
	if class == "acf_ammo" and type(ent.SumRounds) == "function" then
		local rounds, impetus, power = Number(ent.Ammo), Driver.Global("PropImpetus"), Driver.Global("HEPower")
		if not (rounds and rounds >= 1 and impetus and power and power > 0) then return nil end
		local fill, prop = Number(ent:SumRounds("FillerMass")), Number(ent:SumRounds("PropMass"))
		if fill and prop then filler = (fill / rounds + prop / rounds * impetus / power) * rounds ^ 0.7 end
	elseif class == "acf_fueltank" then
		local amount, capacity, density = Number(ent.Amount), Number(ent.Capacity), Number(ent.FuelDensity, 1e-6)
		if amount and capacity and density then filler = math.max(amount, capacity * 0.0025) / density * 0.1 end
	end
	filler = Number(filler)
	local radius = filler and filler > 0 and Number(damage.getBlastRadius(filler))
	return radius and { Filler = filler, Radius = radius } or nil
end

-- TW.Matter reads the map and lines through this door; it has no other way to reach ACF.
TW.Matter = TW.Matter or {}
TW.Matter.Source = Driver

return Driver
