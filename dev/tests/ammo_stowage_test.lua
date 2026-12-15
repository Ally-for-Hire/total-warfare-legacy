-- Autocannon stowage (lua/tw/sv_chassis.lua). Owner: ACF vehicles never carry enough ammo. Live: IFVs fielded 36-40
-- cannon rounds: the carrier's ammo bay was filled as a tank autoloader's ring cassette. Real IFVs carry hundreds.
return function(check)
	local style, layout, chassis = TW.Style, TW.Layout, TW.Chassis
	local need, few, outside, cassette = { [0] = 450, 300, 200, 130 }, {}, 0, 0
	for tier = 0, 3 do
		for seed = 1, 20 do
			local design = layout.Fit(style.Vehicle(seed, { class = "ifv" }), 2)
			local shape = style.Shape(design, tier)
			local parts = layout.Parts(design, shape)
			local arms, rack = chassis.Armament(parts, shape, "ifv", tier), nil
			for _, part in ipairs(parts) do if part.name == "ammo" or part.name == "carousel" then rack = part end end
			local crate = arms.crate
			if rack then
				if crate.rounds < need[tier] then few[#few + 1] = arms.caliber .. "mm " .. crate.rounds end
				if crate.autoload then cassette = cassette + 1 end
				local wide = arms.caliber / 25.4 * chassis.GUNS.ifv.case * 1.02
				if crate.along * crate.length > rack.max.x - rack.min.x + 1e-6 or crate.across * wide > rack.max.z - rack.min.z + 1e-6
					or crate.high * wide > rack.max.y - rack.min.y + 1e-6 then outside = outside + 1 end
			end
		end
	end
	check(#few == 0, "stowage: an IFV carries hundreds of cannon rounds (" .. #few .. " short, first " .. tostring(few[1]) .. ")")
	check(cassette == 0, "stowage: no autoloader cassette without an autoloader (" .. cassette .. ")")
	check(outside == 0, "stowage: the box stays inside the bay the layout reserved (" .. outside .. " outside)")
end
