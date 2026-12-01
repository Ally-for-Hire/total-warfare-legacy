-- Providers: what a unit physically is. The engine (generals, sectors, regions, assaults, economy) never names a mod; it
-- asks providers. A provider is a table registered under a name:
--   Available()        is the mod installed
--   Repair(parts)      optional: repair and refill a list of entities, returns how many parts needed work
--   Strike(...)        optional: more operations are added as the engine needs them (see dev/docs/TOTAL_WARFARE.md)
-- The engine calls an operation across every provider that has it: Sum adds the numbers, First takes the first answer,
-- Any is true when some provider says true. A provider that lacks an operation is skipped, so a mod with no support for
-- it still plays at the bottom rung.
TW = TW or {}
local P = TW.Providers or { List = {}, ByName = {} }
TW.Providers = P

--- Registers (or replaces, on a Lua refresh) the provider `name`.
function P.Register(name, def)
	def.Name = name
	if not P.ByName[name] then P.List[#P.List + 1] = def else
		for i, old in ipairs(P.List) do if old.Name == name then P.List[i] = def end end
	end
	P.ByName[name] = def
	return def
end

function P.Get(name) return P.ByName[name] end

--- True when the provider is registered and its mod is installed.
function P.Available(name)
	local def = P.ByName[name]
	return def ~= nil and (def.Available == nil or def.Available() == true)
end

function P.Sum(op, ...)
	local total = 0
	for _, def in ipairs(P.List) do
		local fn = def[op]
		if fn and (def.Available == nil or def.Available()) then total = total + (fn(...) or 0) end
	end
	return total
end

function P.First(op, ...)
	for _, def in ipairs(P.List) do
		local fn = def[op]
		if fn and (def.Available == nil or def.Available()) then
			local a, b = fn(...)
			if a ~= nil then return a, b end
		end
	end
end

function P.Any(op, ...)
	for _, def in ipairs(P.List) do
		local fn = def[op]
		if fn and (def.Available == nil or def.Available()) and fn(...) then return true end
	end
	return false
end

--- Appends the lists every provider's `op` returns (problem rows and the like) to one list. Unavailable providers answer too:
--- a missing mod is the problem they report.
function P.Collect(op, ...)
	local out = {}
	for _, def in ipairs(P.List) do
		local fn = def[op]
		if fn then
			for _, row in ipairs(fn(...) or {}) do out[#out + 1] = row end
		end
	end
	return out
end

--- Lets every provider add its own fields to `into` (facts about what is installed). Unavailable providers still answer:
--- the facts are how the problem list learns a mod is missing.
function P.Merge(op, into)
	for _, def in ipairs(P.List) do
		local fn = def[op]
		if fn then fn(into) end
	end
	return into
end
