-- A version 2 tank is its parts and the least armour round them: nothing overlaps or pokes out (Pack.Check) and the
-- parts fill a fair share of the inside. A ring motor that widened the basket once left tier 3 hulls 3.6 m wide and
-- three quarters empty. The armour is what is seen (sh_bare.lua), so there is no drawn shell to check.
return function(check, root)
	local saved = TW
	TW = { Print = function() end }
	local files, read = file, file and file.Read
	file = file or {}
	file.Read = read or function() return nil end
	-- the dupe's prop2mesh keys and the build's log line
	local made, crc, pack, json, count = util, util and util.CRC, util and util.Compress, util and util.TableToJSON, table.Count
	util = util or {}
	util.CRC = crc or function(text) return tostring(#text) end
	util.Compress = pack or function(text) return text end
	util.TableToJSON = json or function() return "{}" end
	table.Count = count or function(t)
		local n = 0
		for _ in pairs(t) do n = n + 1 end
		return n
	end
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sh_marks", "sv_plates", "sv_slabs", "sv_look", "sv_kit",
		"sv_rounds_table", "sv_rounds", "sv_fit_table", "sv_fit", "sv_chassis", "sv_toolkit", "sv_form", "sv_designer",
		"sv_pack", "sv_foundry" }) do
		dofile(root .. "lua/tw/" .. name .. ".lua")
	end
	-- parts' share of the two wraps' volume: real tanks are packed; below this the armour wraps air
	local LEAST_FILL = 0.35
	local problems, hollow, built = {}, {}, 0
	for tier = 1, 3 do
		for _, seed in ipairs({ 5037, 5074, 5111 }) do
			local name, recipe = "tier " .. tier .. " seed " .. seed, { Class = "tank", Seed = seed, Tier = tier, Livery = "woodland" }
			local dupe, why = TW.Foundry.DupeV2(recipe)
			local choice = dupe and TW.Designer.Choose(TW.Foundry.Brief(recipe)) -- the design DupeV2 built, as it builds it
			local design = choice and TW.Pack.Design(choice, { seed = seed })
			if not (dupe and design) then
				problems[#problems + 1] = name .. " not built: " .. tostring(why)
			else
				built = built + 1
				for _, problem in ipairs(design.problems or {}) do
					if not problem.warn then problems[#problems + 1] = name .. " " .. problem.rule .. " " .. tostring(problem.a) end
				end
				local used = 0
				for _, part in ipairs(design.parts) do
					if part.kind ~= "gun" then
						local b = part.box
						used = used + (b.max.x - b.min.x) * (b.max.y - b.min.y) * (b.max.z - b.min.z)
					end
				end
				local fill = used / (TW.Plates.Volume(design.hull.wrap) + TW.Plates.Volume(design.turret.wrap))
				if fill < LEAST_FILL then hollow[#hollow + 1] = string.format("%s %.0f%%", name, fill * 100) end
			end
		end
	end
	TW = saved
	if files then files.Read = read else file = nil end
	if made then made.CRC, made.Compress, made.TableToJSON = crc, pack, json else util = nil end
	table.Count = count
	check(built == 9 and #problems == 0, "shell fit: every tank builds with no part overlapping or outside its armour (" .. built .. ", " .. tostring(problems[1]) .. ")")
	check(#hollow == 0, "shell fit: the parts fill the armour (" .. #hollow .. " hollow, first " .. tostring(hollow[1]) .. ")")
end
