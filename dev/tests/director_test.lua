-- World director (lua/tw/sv_director.lua): which happening runs, and what a side's radio says about a place.
return function(check, root)
	dofile(root .. "lua/tw/sv_director.lua")
	local d = TW.Director
	local seen, allNamed = {}, true
	for _, voice in ipairs({ "overwatch", "radio" }) do
		for _, kind in ipairs({ "cookoff", "region" }) do
			for v = 1, 3 do
				local line = d.RadioLine(voice, kind, "Bonfire Row", v)
				if type(line) ~= "string" or not line:find("Bonfire Row", 1, true) then allNamed = false end
				seen[line] = true
			end
		end
	end
	local n = 0
	for _ in pairs(seen) do n = n + 1 end
	check(allNamed and n == 12, "director: every radio line names the place, and the twelve are all different (" .. n .. ")")
	check(d.RadioLine("overwatch", "wreck", "X", 7) == d.RadioLine("overwatch", "wreck", "X", 1), "director: a variant out of range wraps")
end
