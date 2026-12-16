-- Pins today's generated dupes (Foundry.Dupe -> Chassis.Spec -> Chassis.Dupe). Each recipe in the grid (every class,
-- tiers 0-3, two seeds) is built and serialised with sorted keys and numbers to six decimals, then hashed. The fixture
-- holds those hashes. It is written once, the first time this test runs, from the code as it stands at that point, and
-- never rewritten after that: a hash that changes means today's output changed, and the code is what gets fixed.
-- Headless there is no game track template (file.Read), so the track is absent from these dupes; the live check covers it.
-- The GMod util functions the dupe needs (CRC, Compress, TableToJSON) are stubbed for the build only, then restored.
-- Prints "chassis pin: N dupes (R refused)", N being the recipes that built.
return function(check, root)
	local foundry = TW and TW.Foundry
	check(foundry and foundry.Dupe ~= nil, "chassis pin: the foundry is loaded")
	if not foundry or not foundry.Dupe then return end

	local classes = { "tank", "ifv", "apc", "spg", "aa", "supply" }
	local schools = { { "slab" }, { "dome" }, { "unmanned", "arrow" } }

	local function Serialise(value, out, seen)
		local kind = type(value)
		if kind == "number" then
			out[#out + 1] = string.format("%.6f", value)
		elseif kind == "string" then
			out[#out + 1] = string.format("%q", value)
		elseif kind == "boolean" then
			out[#out + 1] = tostring(value)
		elseif kind == "table" then
			if seen[value] then out[#out + 1] = "<cycle>" return end
			seen[value] = true
			local keys = {}
			for key in pairs(value) do
				local sortKey = type(key) == "number" and string.format("n%.6f", key) or (type(key) .. tostring(key))
				keys[#keys + 1] = { sort = sortKey, key = key }
			end
			table.sort(keys, function(a, b) return a.sort < b.sort end)
			out[#out + 1] = "{"
			for _, item in ipairs(keys) do
				Serialise(item.key, out, seen)
				out[#out + 1] = "="
				Serialise(value[item.key], out, seen)
				out[#out + 1] = ","
			end
			out[#out + 1] = "}"
			seen[value] = nil
		else
			out[#out + 1] = "<" .. kind .. ">"
		end
	end

	local function Digest(text)
		local a, b = 0, 0
		for i = 1, #text do
			local c = text:byte(i)
			a = (a * 31 + c) % 2147483647
			b = (b * 131 + c) % 1000000007
		end
		return a, string.format("%d:%d:%d", #text, a, b)
	end

	local grid = {}
	for ci, class in ipairs(classes) do
		for tier = 0, 3 do
			for seed = 1, 2 do
				local label = string.format("%s t%d s%d", class, tier, seed)
				grid[#grid + 1] = { label = label, recipe = { Class = class, Seed = 1000 * ci + 37 * tier + 101 * seed, Tier = tier,
					Schools = schools[(ci + tier + seed) % #schools + 1], Livery = "woodland" } }
			end
		end
	end

	-- The build needs util.CRC, util.Compress and util.TableToJSON (prop2mesh keys), file.Read (the track template)
	-- and table.Count (the build's log line); stub them for this build only, and put back whatever was there.
	util = util or {}
	file = file or {}
	table = table or {}
	local saved = { CRC = util.CRC, Compress = util.Compress, TableToJSON = util.TableToJSON, Read = file.Read, Count = table.Count }
	table.Count = table.Count or function(tbl)
		local count = 0
		for _ in pairs(tbl) do count = count + 1 end
		return count
	end
	util.CRC = function(text) local a = Digest(text) return tostring(a) end
	util.Compress = function(text) return text end
	util.TableToJSON = function(tbl)
		local out = {}
		Serialise(tbl, out, {})
		return table.concat(out)
	end
	file.Read = function() return nil end

	local got, built, refused = {}, 0, 0
	for _, item in ipairs(grid) do
		local dupe, why = foundry.Dupe(item.recipe)
		if dupe then
			local out = {}
			Serialise(dupe, out, {})
			local _, digest = Digest(table.concat(out))
			got[item.label] = digest
			built = built + 1
		else
			got[item.label] = "refused: " .. tostring(why)
			refused = refused + 1
		end
	end
	util.CRC, util.Compress, util.TableToJSON, file.Read, table.Count = saved.CRC, saved.Compress, saved.TableToJSON, saved.Read, saved.Count

	print(string.format("chassis pin: %d dupes (%d refused)", built, refused))
	check(built >= 30, "chassis pin: at least 30 recipes build a dupe (" .. built .. ")")

	local fixtureFile = root .. "dev/tests/chassis_pin_fixture.lua"
	local handle = io.open(fixtureFile, "r")
	local fixture = nil
	if handle then
		handle:close()
		fixture = dofile(fixtureFile)
	end

	if not fixture then -- first run: pin the code as it stands now
		local lines = { "-- Written by dev/tests/chassis_pin_test.lua from the code as it stood when it was first run.",
			"-- Do not regenerate: a hash that no longer matches means today's dupe changed.", "return {" }
		for _, item in ipairs(grid) do
			lines[#lines + 1] = string.format("\t[%q] = %q,", item.label, got[item.label])
		end
		lines[#lines + 1] = "}"
		local writer = io.open(fixtureFile, "w")
		if writer then
			writer:write(table.concat(lines, "\n") .. "\n")
			writer:close()
		end
		fixture = got
	end

	local drift = {}
	for _, item in ipairs(grid) do
		if got[item.label] ~= fixture[item.label] then drift[#drift + 1] = item.label end
	end
	check(#drift == 0, "chassis pin: today's dupe changed for " .. #drift .. " recipe(s): " .. table.concat(drift, ", "))
end
