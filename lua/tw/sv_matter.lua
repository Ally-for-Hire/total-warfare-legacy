-- Matter: what lies on a line and what it does. World lane step 1 (dev/docs/BUILD_PLAN.md section 6), the Map facts of
-- section 4: what each surface or object stops, and whether it burns, explodes or moves.
--   TW.Matter.Stop(from, to, pen, opts)  how much of a weapon gets through everything on the line (the gets_through term)
--   TW.Matter.Object(ent)                the facts about one object: burns, blast, movable, mass
-- Everything is read from the engine: surface density (util.GetSurfaceData), the keyvalues a model carries (util.GetModelInfo),
-- the physics object. Where the armoured-combat addon is present, its driver registers itself as TW.Matter.Source and answers for
-- the entities that addon armours, the map's penetration rule and the ammo and fuel it stores. This file calls only
-- Source. No list of models or maps.
-- Decides nothing and hooks nothing; nothing calls it yet. Per-model and per-surface answers are cached, per-line ones not.
TW = TW or {}
TW.Matter = TW.Matter or {} -- kept across a reload: the driver's registration (Source) lives in it
local M = TW.Matter

local BOUND = 1e6 -- no engine or addon number above this is believed
local MAX_LAYERS = 12 -- solids one line is followed through: a work bound, not a rule (Stop says when it ran out)
local CACHE_LIMIT = 4096 -- models and surfaces remembered before the table starts again (a hostile pack cannot grow it)

local function Num(v, low) return type(v) == "number" and v == v and v >= (low or 0) and v <= BOUND and v or nil end

-- What a surface stops --------------------------------------------------------------------------------------------------
-- M.Source, set by the driver file, supplies WorldRHA, Armoured, LineArmour and StoredBlast (it loads after this file).
local function Source() return M.Source end

--- RHA millimetres one Source unit of a surface of this density (kg/m3) stops; nil density is a surface the engine did not describe.
function M.RHAPerUnit(density) return Source().WorldRHA(density) end

--- The share of a weapon left after `rhae` millimetres of RHA-equivalent material: the speed falls by thickness over
--- penetration, and a penetration-less weapon gets through only air.
function M.Share(pen, rhae)
	if rhae <= 0 then return 1 end
	if pen <= 0 then return 0 end
	return math.max(0, 1 - rhae / pen)
end

local Rates = {} -- surface index -> RHA mm per unit
local RateCount = 0
local function Rate(index)
	if type(index) ~= "number" then return M.RHAPerUnit(nil) end
	local rate = Rates[index]
	if not rate then
		local data = util.GetSurfaceData(index)
		rate = M.RHAPerUnit(type(data) == "table" and data.density or nil)
		if RateCount >= CACHE_LIMIT then Rates, RateCount = {}, 0 end
		Rates[index], RateCount = rate, RateCount + 1
	end
	return rate
end

-- The line ---------------------------------------------------------------------------------------------------------------
local Skip, Target = {}, nil -- entities this line ignores; the one entity a back trace may hit
local FwdOut, BackOut = {}, {}
local Fwd = { output = FwdOut, mask = MASK_SHOT }
local Back = { output = BackOut, mask = MASK_SHOT }

local function Living(ent) return ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() end -- bodies are not terrain here
local function Hittable(ent) return IsValid(ent) and not Skip[ent] and not Living(ent) end
local function IsTarget(ent) return ent == Target end
-- The world entity is not "valid" (IsValid(game.GetWorld()) is false) but a trace hits it, so it is recognised by identity.
local function Map(ent) return ent == game.GetWorld() or (IsValid(ent) and ent:GetBrushPlaneCount() > 0) end
local function Brush(ent) return Map(ent) and not Skip[ent] end
Fwd.filter = Hittable

--- How much of a weapon gets through whatever lies on the line from `from` to `to`.
--- pen: its penetration in RHA mm (the addon's own figure for a shell; the item's measured one for anything else).
--- opts (all optional): Chemical (the weapon is a shaped charge: the addon's armour answers with its chemical multiplier),
--- Skip (a list of entities the line passes through: the shooter, the target's own mount), Layers (a table emptied and
--- filled with { Ent, Thick (units), Rhae (mm), By = "armour" or "surface" } per solid crossed).
--- Returns share (0 to 1 of the weapon left at `to`), rhae (mm in the way), complete (false when the line held more solids
--- than MAX_LAYERS: the share counts only those followed). A line that ends inside a solid counts it up to the end.
--- An incomplete line (complete == false) is the caller's to judge: the share is an upper bound, and nothing here decides what it means.
--- Living things and the weapon's own Skip list are not in the way; map brushes, props and armoured parts are.
function M.Stop(from, to, pen, opts)
	opts = opts or {}
	pen = type(pen) == "number" and pen == pen and math.min(math.max(pen, 0), BOUND) or 0 -- a nan is nothing; infinity is the bound
	local layers = opts.Layers
	if layers then for i = #layers, 1, -1 do layers[i] = nil end end
	local len = from:Distance(to)
	if len < 1e-3 then return 1, 0, true end
	local dir = (to - from) * (1 / len)
	for e in pairs(Skip) do Skip[e] = nil end
	for _, e in ipairs(opts.Skip or {}) do if IsValid(e) then Skip[e] = true end end

	local at, rhae = 0, 0 -- distance along the line already followed; RHA mm met so far
	for _ = 1, MAX_LAYERS do
		Fwd.start, Fwd.endpos = from + dir * at, to
		util.TraceLine(Fwd)
		if not FwdOut.Hit then return M.Share(pen, rhae), rhae, true end
		local entry, ent, rate = FwdOut.HitPos, FwdOut.Entity, Rate(FwdOut.SurfaceProps)
		local map = Map(ent)
		local armoured = not map and IsValid(ent) and Source().Armoured(ent)
		local depth = from:Distance(entry)
		local reach = len - depth
		local budget = (pen - rhae) / rate -- units of this surface the weapon could still cross: bounds the trace below
		local limit = math.min(reach, math.max(budget, 0.5))
		local thick, blocked

		if map then -- map solid: the trace from just inside says where the solid ends
			Back.start, Back.endpos, Back.filter, Back.ignoreworld = entry + dir * 0.5, entry + dir * limit, Brush, false
			util.TraceLine(Back)
			if not BackOut.StartSolid then thick = 0.5
			elseif BackOut.FractionLeftSolid >= 1 then thick, blocked = limit, limit < reach
			else thick = 0.5 + (limit - 0.5) * BackOut.FractionLeftSolid end
		else -- an entity: a trace from beyond it, back, that only it can answer
			Target = ent
			Back.start, Back.endpos, Back.filter, Back.ignoreworld = entry + dir * (armoured and reach or limit), entry, IsTarget, true
			util.TraceLine(Back)
			Target = nil
			if BackOut.StartSolid then thick = limit
			elseif BackOut.Hit then thick = math.max(entry:Distance(BackOut.HitPos), 0) else thick = 0 end
			blocked = BackOut.StartSolid and limit < reach
		end

		local layer, by = thick * rate, "surface"
		local armour = armoured and Source().LineArmour(ent, entry, dir, reach, opts.Chemical)
		if armour then layer, by, blocked = armour, "armour", nil Skip[ent] = true end
		if layers then layers[#layers + 1] = { Ent = ent, Thick = thick, Rhae = layer, By = by } end
		rhae = rhae + (blocked and math.max(pen - rhae, layer) or layer)
		if rhae > 0 and rhae >= pen then return 0, rhae, true end
		at = depth + math.max(thick, 0) + 0.1
		if at >= len then return M.Share(pen, rhae), rhae, true end
	end
	return M.Share(pen, rhae), rhae, false
end

-- What an object is ------------------------------------------------------------------------------------------------------
-- A model carries its own facts as keyvalues (util.GetModelInfo(model).ModelKeyValues; the engine reads them to make a prop
-- explode or catch fire): prop_data
-- "explosive_damage" and "explosive_radius" (both set: the prop explodes when it breaks, with that damage out to that
-- radius in units) and fire_interactions "flammable" "yes". Read once per model.
local Models, ModelCount = {}, 0
local KV_LIMIT = 16384 -- characters of a model's keyvalues read: a pack's text is not trusted to be short

local function Field(kv, key)
	local value = kv:match('"' .. key .. '"%s+"([^"]*)"')
	return value and Num(tonumber(value)) or nil
end

--- The facts in one model's keyvalues text: { Flammable, Damage, Radius } (Damage and Radius are nil unless both are set).
function M.ParseModel(kv)
	local out = { Flammable = false }
	if type(kv) ~= "string" then return out end
	kv = kv:sub(1, KV_LIMIT):lower()
	out.Flammable = kv:match('"flammable"%s+"([^"]*)"') == "yes"
	local damage, radius = Field(kv, "explosive_damage"), Field(kv, "explosive_radius")
	if damage and radius and damage > 0 and radius > 0 then out.Damage, out.Radius = damage, radius end
	return out
end

--- One model's facts, cached by model path.
function M.Model(path)
	if type(path) ~= "string" or path == "" then return M.ParseModel(nil) end
	local facts = Models[path]
	if not facts then
		local info = util.GetModelInfo(path)
		facts = M.ParseModel(type(info) == "table" and info.ModelKeyValues or nil) -- not .KeyValues: that is the physics text
		if ModelCount >= CACHE_LIMIT then Models, ModelCount = {}, 0 end
		Models[path], ModelCount = facts, ModelCount + 1
	end
	return facts
end

--- The facts about one object: { Burns (catches fire), Burning (is on fire now), Blast ({ Radius units, Damage hp }
--- from its model, or { Radius, Filler kg } for stored ammo and fuel; nil if it does not explode), Movable (physics can move it now),
--- Mass (kg, 0 when it has no physics) }. A world brush or a removed entity answers Movable false and nothing else.
function M.Object(ent)
	local out = { Burns = false, Burning = false, Movable = false, Mass = 0 }
	if not IsValid(ent) or ent:IsWorld() then return out end
	local facts = M.Model(ent:GetModel())
	out.Burns, out.Burning = facts.Flammable, ent:IsOnFire() == true
	out.Blast = Source().StoredBlast(ent) or (facts.Radius and { Radius = facts.Radius, Damage = facts.Damage }) or nil
	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then
		out.Mass = Num(phys:GetMass()) or 0
		out.Movable = phys:IsMotionEnabled() == true and not IsValid(ent:GetParent())
	end
	return out
end
