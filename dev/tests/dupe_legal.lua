-- Legality (A11, step 1): the dupe-level part of ACF's own paste tests (acf_baseplate/modules/autotest.lua), read off a
-- decoded dupe so a generated chassis (or any dupe) is judged before it reaches the game. Crew, links, orientation and
-- AIO discovery need the spawned contraption and stay ACF's. Armour is judged from the stored materials only.
local LEGAL = { Entities = 150, Physical = 11, PerEntity = 9, Constraints = 50 }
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
return function(dupe)
	local faults, limits = {}, LEGAL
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
