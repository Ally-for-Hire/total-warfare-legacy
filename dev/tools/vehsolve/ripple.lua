-- How far does one requirement reach? Changes it alone on one tank and counts what moved: measured facts, and kinds of
-- part whose number changed.   luajit dev/tools/vehsolve/ripple.lua
local Build = dofile("dev/tools/vehsolve/build.lua")
local BASE = dofile("dev/tools/vehsolve/ripple_briefs.lua")

local function Kinds(parts)
	local n = {}
	for _, p in ipairs(parts) do n[p.name] = (n[p.name] or 0) + 1 end
	return n
end

local function Differ(a, b)
	if type(a) == "number" and type(b) == "number" then return math.abs(a - b) > 0.02 * math.max(1, math.abs(a)) end
	return a ~= b
end

local function Count(a, b)
	local moved, kinds = {}, 0
	local keys = {}
	for k in pairs(a.facts) do keys[k] = true end
	for k in pairs(b.facts) do keys[k] = true end
	for k in pairs(keys) do
		if Differ(a.facts[k], b.facts[k]) then moved[#moved + 1] = k end
	end
	table.sort(moved)
	local x, y = Kinds(a.parts), Kinds(b.parts)
	for k, n in pairs(x) do if y[k] ~= n then kinds = kinds + 1 end end
	for k in pairs(y) do if not x[k] then kinds = kinds + 1 end end
	return moved, kinds
end

local base = Build(BASE.base)
local total, parts = 0, 0
for _, change in ipairs(BASE.changes) do
	local brief = {}
	for k, v in pairs(BASE.base) do brief[k] = v end
	for k, v in pairs(change.set) do brief[k] = v end
	brief.name = change.name
	local built = Build(brief)
	local moved, kinds = Count(base, built)
	total, parts = total + #moved, parts + kinds
	print(string.format("%-28s %2d facts, %2d kinds of part, floating %d: %s", change.name, #moved, kinds, #built.loose, table.concat(moved, ", ")))
end
print(string.format("average: %.1f facts and %.1f kinds of part per requirement", total / #BASE.changes, parts / #BASE.changes))
