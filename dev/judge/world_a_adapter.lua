-- World A: the one place the judge's tests call the module under test (lua/tw/sv_matter.lua). The coordinator fills the
-- NAMES table and the two translate functions once the builder's public names are known; nothing else in world_a_* calls
-- the module. Builders do not edit dev/judge.
--
-- Units the probe uses: Hammer units for positions and radii, kilograms for mass, millimetres and metres per second for
-- ACF rounds. Translate here if the module uses others.
local A = {}

local NAMES = {
	Table = "Matter",     -- TW.<Table>: the module's table
	Through = "Through",  -- function(from, to, item) -> number 0..1, how much of the item gets through (1 = all)
	Object = "Object",    -- function(ent, pos) -> { Burns, Explosive, Radius, Movable, Mass } or nil
}

local function Module() return TW and type(TW[NAMES.Table]) == "table" and TW[NAMES.Table] or nil end

--- true when the module is loaded and has both calls; else false and a reason that starts with MISSING.
function A.Status()
	local m = Module()
	if not m then return false, "MISSING: TW." .. NAMES.Table .. " is not loaded (lua/tw/sv_matter.lua absent or not in the loader)" end
	for _, name in ipairs({ NAMES.Through, NAMES.Object }) do
		if type(m[name]) ~= "function" then return false, "MISSING: TW." .. NAMES.Table .. "." .. name .. " is not a function" end
	end
	return true
end

--- weapon is the judge's description: { kind = "bullet", damage } or { kind = "acf", ammo, caliber_mm, speed_ms, mass_kg, pen_mm }.
--- Returns how much gets through the line from..to as 0..1, or nil when the module has no answer.
function A.Through(from, to, weapon)
	local m = Module()
	local item = weapon -- translate to the module's item here
	local v = m[NAMES.Through](from, to, item)
	if type(v) == "number" and v == v and v >= 0 and v <= 1 then return v end
	return nil, "bad value " .. tostring(v)
end

--- Returns { Burns = bool, Explosive = bool, Radius = units, Movable = bool, Mass = kg } for an entity (world for map
--- geometry; pos is where the line touched it).
function A.Object(ent, pos)
	local m = Module()
	local r = m[NAMES.Object](ent, pos)
	if type(r) ~= "table" then return nil, "no table" end
	return { Burns = r.Burns, Explosive = r.Explosive, Radius = r.Radius, Movable = r.Movable, Mass = r.Mass }
end

return A
