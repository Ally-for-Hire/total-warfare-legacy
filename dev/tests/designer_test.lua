-- Designer part choice (sv_designer.lua): the decision chain against what dev/tools/vehicle_model/designer.js chooses
-- (dev/tests/designer_fixture.lua, written by dev/tools/designer_fixture.js), plus invariants under variation.
return function(check, root)
	if not (TW and TW.Style and TW.Style.Rng) then dofile(root .. "lua/tw/sv_style.lua") end
	if not (TW.Toolkit and TW.Toolkit.engines) then dofile(root .. "lua/tw/sv_toolkit.lua") end
	if not TW.Designer or not TW.Designer.Choose then dofile(root .. "lua/tw/dev/sv_designer.lua") end
	local designer = TW.Designer
	local kit = TW.Toolkit
	local rows = dofile(root .. "dev/tests/designer_fixture.lua")

	local function Near(actual, expected)
		if type(actual) ~= "number" or type(expected) ~= "number" then return false end
		return math.abs(actual - expected) <= 1e-9 * math.max(1, math.abs(expected))
	end
	local function Round(value) return math.floor(value + 0.5) end
	local function Label(row)
		local brief = row.brief
		return brief.school .. " L" .. brief.level .. " room " .. brief.room .. (brief.budget and (" budget " .. brief.budget) or "")
	end

	-- Constants the prototype hard-codes that the catalogue also holds.
	check(kit.torque_mult == 2.5, "designer: catalogue torque_mult equals the prototype's 2.5")
	check(kit.globals.KwToHp == 1.341, "designer: catalogue KwToHp equals the prototype's 1.341")
	check(kit.globals.FuelRate == 15, "designer: catalogue FuelRate equals the prototype's 15")
	local crewMass = {}
	for _, member in ipairs(kit.crew) do crewMass[member.mass] = true end
	check(crewMass[80] and next(crewMass, 80) == nil, "designer: every catalogue crew member weighs the prototype's 80 kg")

	check(#rows == 54, "designer: fixture holds 54 rows, got " .. #rows)
	local compared = 0
	for _, row in ipairs(rows) do
		local label = Label(row)
		local choice, why = designer.Choose(row.brief)
		check(choice ~= nil, "designer " .. label .. ": Choose gave " .. tostring(why))
		if choice then
			local want = row.expect
			check(choice.need.ke == want.need.ke and choice.need.ce == want.need.ce and choice.need.side == want.need.side
				and choice.need.roof == want.need.roof, "designer " .. label .. ": requirement equals the prototype's")
			check(choice.budget == want.budget, "designer " .. label .. ": budget equals the prototype's")
			check(choice.gun.id == "Cannon" and choice.gun.caliber == want.gun.caliber and choice.gun.mass == want.gun.mass
				and Near(choice.gun.cost, want.gun.cost), "designer " .. label .. ": gun equals the prototype's")
			check(Near(choice.round.length, want.round.length), "designer " .. label .. ": round length equals the prototype's")
			check(Round(choice.round.mass * choice.ammo.count) == want.ammo.mass, "designer " .. label .. ": round mass times count gives the ammunition mass")
			check(choice.loading == want.loading and choice.crew == want.crew and choice.unmanned == want.unmanned,
				"designer " .. label .. ": loading, crew and turret kind equal the prototype's")
			check(choice.ammo.count == want.ammo.count and choice.ammo.plan == want.ammo.plan and choice.ammo.ready == want.ammo.ready
				and choice.ammo.mass == want.ammo.mass, "designer " .. label .. ": ammunition equals the prototype's")
			check(Near(choice.driver, want.driver), "designer " .. label .. ": driver height equals the prototype's")
			if want.loader then
				check(choice.loader and choice.loader.mass == want.loader.mass and Near(choice.loader.cost, want.loader.cost),
					"designer " .. label .. ": autoloader equals the prototype's")
			else
				check(choice.loader == nil, "designer " .. label .. ": no autoloader when a human loads")
			end
			if want.powerRounded then
				check(Round(choice.power) == want.powerRounded, "designer " .. label .. ": rounded power target equals the prototype's")
			end

			for index, pass in ipairs(row.passes) do
				local pick = designer.Engine(choice, pass.tonnes)
				local plabel = "designer " .. label .. " pass " .. index
				check(pick and pick.id == pass.id and pick.count == pass.count, plabel .. ": engine and count equal the prototype's")
				if pick then
					-- Exemption (fuel): the prototype divides the fuel mass of every engine by 0.745 (diesel's density in its
					-- catalogue); this ACF-3 gives each fuel its own density. Parity is on the fuel mass: the prototype's litres
					-- times 0.745, to its 10-litre rounding step.
					local litres, kilograms = designer.Fuel(pick)
					check(type(litres) == "number" and litres % 10 == 0 and math.abs(kilograms - pass.litres * 0.745) <= 5 * 0.745,
						plabel .. ": fuel mass equals the prototype's (exempt from litre parity: density)")
					compared = compared + 1
				end
			end

			if row.final then
				local cut = choice
				for step = 0, designer.CUTS_MAX - 1 do cut = designer.Cut(cut, step) end
				check(cut.need.ke == row.final.ke and cut.need.ce == row.final.ce and cut.need.side == row.final.side
					and cut.need.roof == row.final.roof, "designer " .. label .. ": requirement after eight cuts equals the prototype's")
				check(Round(cut.power) == row.final.powerRounded, "designer " .. label .. ": rounded power after eight cuts equals the prototype's")
				check(choice.need.ke ~= cut.need.ke and choice.power == choice.powerUncut, "designer " .. label .. ": Cut returns a new choice and leaves the old one alone")
			end
		end
	end
	check(compared == 54 * 5, "designer: every pass of every row was compared, got " .. compared)

	-- Cut names follow the school's order, two steps each.
	local cutChoice = designer.Choose({ school = "fast", level = 1, seed = 1 })
	local names = {}
	for step = 0, 7 do local _, what = designer.Cut(cutChoice, step) names[#names + 1] = what end
	check(table.concat(names, ",") == "front,front,side,side,roof,roof,mobility,mobility", "designer: fast school cuts front, side, roof, mobility, twice each")

	-- Invariants under variation.
	local calibres, ammoCounts = {}, {}
	for school, def in pairs(designer.SCHOOLS) do
		local kinds = {}
		for _, kind in ipairs(def.fuel) do kinds[kind] = true end
		for level = 0, 2 do
			local range = designer.LEVELS[level]
			for seed = 1, 200 do
				local brief = { school = school, level = level, seed = seed, vary = 1, room = 0.3 }
				local a, b = designer.Choose(brief), designer.Choose(brief)
				local ok = a ~= nil and b ~= nil
				ok = ok and a.gun.caliber == b.gun.caliber and a.ammo.count == b.ammo.count and a.power == b.power
				check(ok, "designer " .. school .. " L" .. level .. " seed " .. seed .. ": same brief gives the same choice")
				if not ok then break end
				check(a.gun.caliber >= range.calMin and a.gun.caliber <= range.calMax and a.gun.caliber % 5 == 0,
					"designer " .. school .. " L" .. level .. " seed " .. seed .. ": calibre " .. a.gun.caliber .. " is in range and a multiple of 5")
				check((a.loading == "auto" and a.crew == 3) or (a.loading == "loader" and a.crew == 4),
					"designer " .. school .. " L" .. level .. " seed " .. seed .. ": crew matches loading")
				check(a.ammo.count > 0 and a.ammo.ready <= a.ammo.count, "designer " .. school .. " L" .. level .. " seed " .. seed .. ": ammunition count is positive")
				local pick = designer.Engine(a, 40)
				local pickAgain = designer.Engine(a, 40)
				check(pick and kinds[pick.entry.type] and pickAgain and pickAgain.id == pick.id and pickAgain.count == pick.count,
					"designer " .. school .. " L" .. level .. " seed " .. seed .. ": engine fits the school's fuel list and repeats")
				calibres[a.gun.caliber] = true
				ammoCounts[a.ammo.count] = true
			end
		end
	end
	local function Size(set) local n = 0 for _ in pairs(set) do n = n + 1 end return n end
	check(Size(calibres) >= 2 and Size(ammoCounts) >= 2, "designer: variation changes calibre and ammunition count across seeds")

	-- The allowed predicate: engines it rejects are not chosen; rejecting all gives nil and a reason.
	local base = designer.Choose({ school = "acf", level = 2, seed = 1 })
	local first = designer.Engine(base, 40)
	local second = designer.Engine(base, 40, function(entry) return entry.id ~= first.id end)
	check(second and second.id ~= first.id, "designer: an engine the predicate rejects is not chosen")
	local none, reason = designer.Engine(base, 40, function() return false end)
	check(none == nil and type(reason) == "string", "designer: rejecting every engine gives nil and a reason")
	local _, others = designer.Engine(base, 40)
	check(#others == 3 and others[1] ~= first, "designer: three runners-up are returned")

	local singles = true
	for level = 0, 2 do
		local single = designer.Choose({ school = "acf", level = level, seed = 1 })
		for _, tonnes in ipairs({ 20, 40, 60, 90 }) do
			local one = designer.Engine(single, tonnes, function(_, count) return count == 1 end)
			singles = singles and one ~= nil and one.count == 1
		end
	end
	check(singles, "designer: a predicate that refuses count above 1 never gets a multi-engine pick from the acf school")
	local multi = false
	for _, tonnes in ipairs({ 40, 60, 90, 150 }) do
		local pick = designer.Engine(base, tonnes)
		multi = multi or (pick and pick.count > 1)
	end
	check(multi, "designer: the acf school can pick several engines when allowed")

	-- Bad input.
	local bad = {
		{ { school = "nonesuch", level = 1, seed = 1 }, "unknown school" },
		{ { school = "fast", level = 3, seed = 1 }, "level 3" },
		{ { school = "fast", level = 1 }, "missing seed" },
		{ { school = "fast", level = 1.5, seed = 1 }, "fractional level" },
		{ { school = "fast", level = 1, seed = "x" }, "text seed" },
	}
	for _, case in ipairs(bad) do
		local result, why = designer.Choose(case[1])
		check(result == nil and type(why) == "string", "designer: " .. case[2] .. " gives nil and a reason")
	end
	local result, why = designer.Choose(nil)
	check(result == nil and type(why) == "string", "designer: a missing brief gives nil and a reason")
end
