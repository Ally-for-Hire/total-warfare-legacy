-- Vehicles other than tanks through the same designer (lua/tw/sv_designer.lua) and packer (lua/tw/sv_pack.lua): a brief states
-- requirements (gun effect, passengers, protection, power, mount), taken from a TW.Mission row, and the design must meet
-- them. Overlap and containment are checked by code written here, not by Pack.Check. Run by pack_test.lua, which loads the
-- modules. TW_CLASS_SEEDS sets how many briefs the last block designs.
return function(check, root)
	for _, name in ipairs({ "sv_rounds_table", "sv_rounds", "sv_mission" }) do
		local module = ({ sv_rounds_table = "RoundTable", sv_rounds = "Rounds", sv_mission = "Mission" })[name]
		if not TW[module] then dofile(root .. "lua/tw/" .. name .. ".lua") end
	end
	local pack, designer, mission = TW.Pack, TW.Designer, TW.Mission
	local abs, max, min = math.abs, math.max, math.min
	local schools = { "protected", "compact", "frontengine", "fast", "unmanned", "acf" }

	-- Tanks: a brief without requirements resolves to these designs, whatever other classes need --------------------------
	local tanks = {
		protected = { "Turbine-Large-Ground-Trans | driver:centre | natural | pivot 0 | ring middle | crew 2", 269866.011457, 58591.768285 },
		compact = { "14.5-B6 | driver:centre | natural | pivot 0 | ring middle | cassette 1x1x1 below | carousel 1x7x2 front | crew 1", 205657.732492, 45694.671595 },
		frontengine = { "9.2-V12 | nose | natural | pivot 0 | ring breech | crew 2", 231205.995054, 49923.834062 },
		fast = { "Turbine-Medium | driver:centre | natural | pivot 0 | ring middle | cassette 1x1x1 below | carousel 1x11x2 front | crew 1", 192285.380479, 44403.500967 },
		unmanned = { "20.0-I6 | capsule:2 | natural | pivot 0.5 | ring middle | cassette 2x4x1 behind", 243244.028811, 53236.122375 },
		acf = { "Turbine-Large | capsule:1 | natural | pivot 0.5 | ring middle | cassette 2x2x1 behind", 265392.563007, 62146.924273 },
	}
	for _, school in ipairs(schools) do
		local want = tanks[school]
		local d = pack.Design(designer.Choose({ school = school, level = 1, seed = 3, vary = 0.35 }))
		check(d and d.key == want[1] and abs(d.score.cost - want[2]) < 1e-3 and abs(d.mass.total - want[3]) < 1e-3,
			"classes: the " .. school .. " tank brief gives the same design" .. (d and string.format(" (%s, %.6f, %.6f)", d.key, d.score.cost, d.mass.total) or ""))
	end

	-- Briefs from mission rows -----------------------------------------------------------------------------------------
	local function Brief(class, seed, over)
		local asked = { drive = { "tracks" } }
		for key, value in pairs(over or {}) do asked[key] = value end
		local settled = mission.Draw(class, TW.Style.Rng(seed * 7919 + 1), asked)
		return designer.FromMission and designer.FromMission(settled, { school = schools[seed % #schools + 1], level = 1, seed = seed, vary = 0.35 }), settled
	end
	local function Overlap(a, b)
		return min(a.max.x, b.max.x) - max(a.min.x, b.min.x) > 1e-6 and min(a.max.y, b.max.y) - max(a.min.y, b.min.y) > 1e-6
			and min(a.max.z, b.max.z) - max(a.min.z, b.min.z) > 1e-6
	end
	local function InBody(body, box)
		for _, x in ipairs({ box.min.x, box.max.x }) do
			for _, y in ipairs({ box.min.y, box.max.y }) do
				for _, z in ipairs({ box.min.z, box.max.z }) do
					for _, face in ipairs(body.faces) do
						local c, n = face.corners[1], face.normal
						if (x - c.x) * n.x + (y - c.y) * n.y + (z - c.z) * n.z > 1e-4 then return false end
					end
				end
			end
		end
		return true
	end
	local function Kinds(design, kind)
		local out = {}
		for _, part in ipairs(design.parts) do if part.kind == kind then out[#out + 1] = part end end
		return out
	end
	local function HasRule(problems, rule)
		for _, problem in ipairs(problems) do if problem.rule == rule then return true end end
		return false
	end

	for _, mount in ipairs({ "turret", "unmanned" }) do
		local name = "classes: the " .. mount .. " IFV "
		local brief, asked = Brief("ifv", 4, { mount = { mount } })
		local choice = brief and designer.Choose(brief)
		check(choice ~= nil and choice.gun.id == "Autocannon" and choice.gun.caliber >= 25 and choice.gun.caliber <= 40,
			name .. "brief chooses a 25-40 mm Autocannon (got " .. tostring(choice and (choice.gun.id .. " " .. choice.gun.caliber)) .. ")")
		if choice and choice.gun.id == "Autocannon" then
			check(choice.loading == "belt" and choice.crew == 3 and choice.unmanned == (mount == "unmanned") and not choice.loader,
				name .. "is belt fed with three crew and no loader")
			check(choice.ammo.count == asked.gun.rounds and choice.ammo.count >= 200 and choice.ammo.ready == choice.ammo.count,
				name .. "carries the asked " .. asked.gun.rounds .. " rounds, all ready")
			check(choice.need.ke == math.floor(asked.protect.front + 0.5) and choice.need.side == math.floor(asked.protect.side + 0.5),
				name .. "is armoured to the row's protection, not a tank level's")
			local engine = designer.Engine(choice, 24, function(_, count) return count == 1 end)
			local kit, why = pack.Parts(choice, engine)
			check(kit ~= nil, name .. "has a parts kit (" .. tostring(why) .. ")")
			local design, reason = pack.Design(choice)
			check(design ~= nil, name .. "is designed (" .. tostring(reason) .. ")")
			if design then
				local ready, inHull = 0, 0
				for _, part in ipairs(Kinds(design, "ammo")) do
					if part.acf.stage == 1 then ready = ready + 1 end
					if part.mount == "hull" then inHull = inHull + 1 end
				end
				check(ready > 0 and inHull == 0, name .. "has its ammunition on the turret, a ready crate among it")
				check(#Kinds(design, "autoloader") == 0 and not design.byName.loader, name .. "has no loader and no autoloader")
				local seats = Kinds(design, "passenger")
				check(#seats == asked.passengers and #seats >= 6, name .. "seats the asked " .. tostring(asked.passengers) .. " passengers (got " .. #seats .. ")")
				local clear, inside = true, true
				for index, seat in ipairs(seats) do
					for _, part in ipairs(design.parts) do
						if part ~= seat then
							for _, box in ipairs(part.sweep or { part.box }) do if Overlap(seat.box, box) then clear = false end end
						end
					end
					if not InBody(design.hull.wrap, seat.box) then inside = false end
				end
				check(clear and inside, name .. "has every passenger inside the hull's armour, overlapping nothing")
				-- the way out: a soldier's width along the centreline, from the foremost seat back to the rear wall
				local front, height = -math.huge, 0
				for _, seat in ipairs(seats) do front, height = max(front, seat.box.max.z), max(height, seat.box.max.y) end
				local way = pack.NewBox(-12, 0, design.hull.inner.min.z, 12, height, front)
				local blocked = nil
				for _, part in ipairs(design.parts) do
					for _, box in ipairs(part.sweep or { part.box }) do if Overlap(way, box) then blocked = part.name end end
				end
				check(#seats > 0 and not blocked, name .. "leaves a clear way from the seats to the rear wall (" .. tostring(blocked) .. " is in it)")
				local engineBox = design.byName.engine.box
				check(#seats > 0 and engineBox.min.z >= front, name .. "has its engine ahead of the passengers")
				-- the check itself catches a part in the way and a missing passenger
				if #seats > 0 then
					local moved = {}
					for index, part in ipairs(design.parts) do moved[index] = part end
					local parts = design.parts
					design.parts = moved
					local engine = {}
					for key, value in pairs(design.byName.engine) do engine[key] = value end
					engine.box = pack.NewBox(-10, 5, design.hull.inner.min.z, 10, 25, design.hull.inner.min.z + 20)
					moved[#moved + 1] = engine
					check(HasRule(pack.Check(design), "exit"), name .. "check reports a part in the way out")
					moved[#moved] = nil
					for index, part in ipairs(moved) do if part.kind == "passenger" then table.remove(moved, index) break end end
					check(HasRule(pack.Check(design), "passengers"), name .. "check reports a missing passenger")
					design.parts = parts
				end
			end
		end
	end

	local brief = Brief("ifv", 4, { drive = { "wheels" } })
	local choice, why = designer.Choose(brief or {})
	check(not choice and tostring(why):find("wheeled", 1, true) ~= nil, "classes: a wheeled brief is refused, there is no wheeled chassis (" .. tostring(why) .. ")")
	brief = Brief("apc", 4)
	choice, why = designer.Choose(brief or {})
	check(not choice and tostring(why):find("remote", 1, true) ~= nil, "classes: a remote weapon mount is refused until it is built (" .. tostring(why) .. ")")

	-- Every IFV brief designs, legally, and the same way twice ----------------------------------------------------------
	local count = tonumber(os.getenv("TW_CLASS_SEEDS")) or 30
	local built, legal, same, failures = 0, 0, 0, {}
	local function Summary(d) return string.format("%s|%.6f|%.6f|%d", d.key, d.score.cost, d.mass.total, #d.parts) end
	for seed = 1, count do
		local asked = Brief("ifv", seed)
		local choice = asked and designer.Choose(asked)
		local design, reason
		if choice then design, reason = pack.Design(choice) end
		if design then
			built = built + 1
			local bad = {}
			for _, problem in ipairs(design.problems) do if not problem.warn then bad[#bad + 1] = problem.rule .. " " .. tostring(problem.a) .. " " .. tostring(problem.b) end end
			if #bad == 0 then legal = legal + 1 else failures[#failures + 1] = "seed " .. seed .. ": " .. bad[1] end
			local again = pack.Design(designer.Choose((Brief("ifv", seed))))
			if again and Summary(again) == Summary(design) then same = same + 1 end
		else
			failures[#failures + 1] = "seed " .. seed .. ": " .. tostring(reason)
		end
	end
	check(built == count, "classes: " .. built .. " of " .. count .. " IFV briefs are designed")
	check(legal == count, "classes: " .. legal .. " of " .. count .. " IFV designs have no problem (" .. table.concat(failures, "; ", 1, min(3, #failures)) .. ")")
	check(same == count, "classes: " .. same .. " of " .. count .. " IFV briefs give the same design twice")

	-- One chooser and one packer: neither names a class -----------------------------------------------------------------
	for _, name in ipairs({ "sv_designer", "sv_pack" }) do
		local file = io.open(root .. "lua/tw/" .. name .. ".lua", "rb")
		local source = file:read("*a")
		file:close()
		local named = source:find("class%s*==") or source:find("\"ifv\"", 1, true) or source:find("\"apc\"", 1, true) or source:find("\"tank\" then")
		check(not named, "classes: " .. name .. ".lua has no per-class branch")
	end

	-- Every turret turns --------------------------------------------------------------------------------------------------
	-- The traverse speed as ACF-3 works it out (acf/entities/turrets/turrets.lua, Drive.CalcSpeed, level ground), for a
	-- horizontal drive of `size` inches carrying `mass` kg whose centre is `offset` inches off the axis. 0: it does not turn.
	-- acf/entities/turrets/turrets.lua's two motors
	local motors = { Electric = { speed = 720, efficiency = 0.9, accel = 2, least = 20, most = 400 },
		Hydraulic = { speed = 360, efficiency = 0.98, accel = 8, least = 50, most = 1000 } }
	local function Traverse(size, mass, offset, motorSize, motorTeeth, kind)
		local motor = motors[kind or "Electric"]
		local share = (size - 2) / 510
		local teeth = math.floor(12 * (1 - share) + 2304 * share + 0.5)
		local rated = (16 * (1 - share) + 1024 * share) ^ 2
		local over = mass > rated and max(0, 1 - (mass - rated) / rated / 2) or 1
		local torque = math.floor(motor.least + (motor.most - motor.least) * (motorSize - 0.5) / 5.5 + 0.5)
		local ratio = motorTeeth / teeth
		local rpm = ratio * motor.speed / 6
		local power = torque / ratio * rpm / (9550 * motor.efficiency)
		local diameter, weight, d = size * 25.4, mass * 9.81 / 1000, offset * 0.0254
		local friction = 0.004 * 4.4 * (weight * d * 1000 / diameter + weight * min(1, max(0, 1 - d * 2)) / 4.4) * (diameter / 2000)
		local need = friction * rpm / (9.55 * motor.efficiency * over)
		if max(1, need) / max(power, 1) > 1 then return 0 end
		local speed = rpm * min(1, power / need) * 6
		local accel = math.pi * speed / (30 * motor.accel)
		local mg = 0.01 * mass * d * d * ratio * ratio * accel
		if max(1, (mg + friction) * accel / (9.55 * motor.efficiency)) / max(1, accel) > 5 then return 0 end
		return speed
	end
	-- 24 degrees a second (T-72) wherever its motor fits the crew's ring; a heavy turret whose motor would widen the
	-- basket, and so the whole hull, turns slower, never under 16
	local turning, slow, turrets, fast = 0, {}, 0, 0
	for _, school in ipairs({ "protected", "compact", "frontengine", "fast", "unmanned", "acf" }) do
		for _, brief in ipairs({ { 0, 3 }, { 1, 3 }, { 2, 3 }, { 2, 11 } }) do
			local level = brief[1]
			local design = pack.Design(designer.Choose({ school = school, level = level, seed = brief[2], vary = 0.35 }))
			local motor = design and design.parts
			for _, part in ipairs(motor or {}) do
				if part.name == "ringMotor" then
					turrets = turrets + 1
					local size = design.turret.ring.size
					-- the turret as built, its mass centred over the ring's rim
					local rate = Traverse(size, design.mass.turret, size / 2, part.acf.size, part.acf.teeth, part.acf.type)
					local fine = part.acf.teeth >= 8 and part.acf.teeth <= 48 and part.acf.size >= 0.5 and part.acf.size <= 6
					if rate >= 24 then fast = fast + 1 end
					if rate >= 16 and fine then turning = turning + 1
					else slow[#slow + 1] = string.format("%s %d: %.1f deg/s", school, level, rate) end
				end
			end
		end
	end
	-- the dupe asks ACF for the motor the design chose
	-- held to 24 deg/s, so its motor is the hydraulic one
	local rates = pack.SHEETS.tank.motor.ring.rates
	pack.SHEETS.tank.motor.ring.rates = {}
	local heavy = pack.Design(designer.Choose({ school = "protected", level = 2, seed = 3, vary = 0.35 }))
	pack.SHEETS.tank.motor.ring.rates = rates
	local kind, asked
	if heavy then
		for _, part in ipairs(heavy.parts) do if part.name == "ringMotor" then kind = part.acf.type or "Electric" end end
		local spec = TW.Chassis.SpecOf(heavy)
		asked = spec and (spec.ring.motor.type or "Electric")
	end
	check(heavy ~= nil and kind == "Hydraulic" and asked == kind,
		"classes: the heaviest protected tank is designed, its motor hydraulic in the dupe's spec (" .. tostring(kind) .. ", " .. tostring(asked) .. ")")
	check(turrets > 0 and turning == turrets, "classes: " .. turning .. " of " .. turrets .. " tank turrets turn at 16 deg/s or better as built (" .. table.concat(slow, "; ", 1, min(3, #slow)) .. ")")
	check(fast * 4 >= turrets * 3, "classes: at least three turrets in four still turn at 24 deg/s (" .. fast .. " of " .. turrets .. ")")
end
