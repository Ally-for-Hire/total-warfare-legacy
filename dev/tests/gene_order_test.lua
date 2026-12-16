-- A seed must build the same vehicle in every process. LuaJIT's pairs order differs from run to run, so no random draw may
-- depend on it: Style.Vehicle is run with pairs walking the keys forwards and then backwards, and the genes must match.
return function(check, root)
	if not (TW.Style and TW.Style.Vehicle) then dofile(root .. "lua/tw/sv_style.lua") end
	local real = pairs
	local function Ordered(backwards)
		return function(t)
			local keys = {}
			for key in real(t) do keys[#keys + 1] = key end
			table.sort(keys, function(a, b)
				if backwards then a, b = b, a end
				return tostring(a) < tostring(b)
			end)
			local i = 0
			return function()
				i = i + 1
				local key = keys[i]
				if key ~= nil then return key, t[key] end
			end
		end
	end
	local function Genes(class, seed, backwards)
		pairs = Ordered(backwards)
		local ok, genes = pcall(TW.Style.Vehicle, seed, { class = class, schools = { "slab" } })
		pairs = real
		assert(ok, genes)
		return genes
	end
	for _, class in ipairs({ "tank", "ifv", "apc", "spg", "aa", "supply" }) do
		local differ = {}
		for seed = 1, 4 do
			local a, b = Genes(class, seed, false), Genes(class, seed, true)
			for key, value in real(a) do
				if type(value) == "number" and value ~= b[key] then differ[#differ + 1] = key .. " (seed " .. seed .. ")" end
			end
		end
		check(#differ == 0, "gene order: a " .. class .. " seed gives the same genes whatever order pairs walks: " .. table.concat(differ, ", ", 1, math.min(#differ, 4)))
	end
end
