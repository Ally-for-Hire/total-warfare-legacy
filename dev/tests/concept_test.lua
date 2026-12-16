-- The general vehicle generator (sv_mission, sv_arrange, sv_loft, sv_support, sv_concept*): every mission solves, parts
-- stay inside the shell and apart, the same seed gives the same vehicle, seeds differ, and sizes stay near real ones.
return function(check, root)
	for _, name in ipairs({ "sv_style", "sv_plates", "sv_slabs", "sv_form", "sv_toolkit", "sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange", "sv_rounds_table", "sv_rounds", "sv_mission", "sv_support", "sv_support_air", "sv_concept_parts", "sv_concept_form", "sv_concept", "sv_score", "sv_detail", "sv_detail_kinds", "sv_detail_air" }) do
		dofile(root .. "lua/tw/" .. name .. ".lua")
	end
	local concept, mission = TW.Concept, TW.Mission
	local bands = dofile(root .. "dev/tools/realism/concept_bands.lua")

	do -- a flat-ended body does not run on past its parts, and a sloped nose does
		local box = { { min = { x = -20, y = 0, z = 0 }, max = { x = 20, y = 30, z = 60 } } }
		local flat = { top = 90, bottom = 90, side = 90 }
		local inner = TW.Loft.Body("flat", box, { sides = 8, rings = 1, nose = flat, tail = flat })
		local m = TW.Loft.Measure(inner)
		check(math.abs(m.length - 60) < 1, "concept: flat ends stop at the parts (" .. m.length .. ")")
		local sloped = TW.Loft.Body("glacis", box, { sides = 8, rings = 1, corners = false, tip = 10, nose = { top = 20, bottom = 90, side = 90 }, tail = flat })
		m = TW.Loft.Measure(sloped)
		check(m.length > 100, "concept: a full-width glacis runs on ahead of the parts (" .. m.length .. ")")
	end

	local refused, unsound, overlaps, wide, total = {}, {}, 0, {}, 0
	for _, name in ipairs(mission.ORDER) do
		local band = bands[name]
		check(band ~= nil, "concept: " .. name .. " has a real size range")
		local masses = {}
		for seed = 1, 4 do
			local c, why = concept.Design(name, seed)
			total = total + 1
			if not c then refused[#refused + 1] = name .. " " .. seed .. ": " .. tostring(why)
			else
				masses[#masses + 1] = c.mass
				for _, item in ipairs(c.checks) do
					if not item.ok and item.check == "parts inside the shell" then unsound[#unsound + 1] = name .. " " .. seed end
				end
				for i, a in ipairs(c.placed) do
					for j = i + 1, #c.placed do
						local b = c.placed[j]
						local hit = a.turret == b.turret
						for _, axis in ipairs({ "x", "y", "z" }) do
							hit = hit and math.min(a.box.max[axis], b.box.max[axis]) - math.max(a.box.min[axis], b.box.min[axis]) > 0.01
						end
						if hit then overlaps = overlaps + 1 end
					end
				end
				local t = c.mass / 1000
				if t < band.t[1] * 0.6 or t > band.t[2] * 1.25 then wide[#wide + 1] = string.format("%s %d: %.1f t", name, seed, t) end
				local again = concept.Design(name, seed)
				check(again and math.abs(again.mass - c.mass) < 1e-6, "concept: " .. name .. " seed " .. seed .. " builds the same twice")
			end
		end
		local differ = false
		for i = 2, #masses do differ = differ or math.abs(masses[i] - masses[1]) > 1 end
		check(differ, "concept: " .. name .. " seeds do not all build one vehicle")
	end
	check(#refused == 0, "concept: every mission solves (" .. total .. "; " .. table.concat(refused, ", ") .. ")")
	check(#unsound == 0, "concept: every part is inside its shell (" .. table.concat(unsound, ", ") .. ")")
	check(overlaps == 0, "concept: no two parts share space (" .. overlaps .. ")")
	check(#wide == 0, "concept: weights stay near real ones (" .. table.concat(wide, ", ") .. ")")

	do -- a blueprint is searched for one fixed specification and every problem in it is scored
		local broken = {}
		for _, name in ipairs(mission.ORDER) do
			local ok, best, history, spec = pcall(concept.Optimise, name, 3, 3)
			if not (ok and best) then broken[#broken + 1] = name .. ": " .. tostring(best)
			else
				for _, row in ipairs(best.scorecard) do
					if not (row.score >= 0 and row.score <= 1) then broken[#broken + 1] = name .. " " .. row.problem end
				end
				for _, value in ipairs(history) do
					if value > best.score then broken[#broken + 1] = name .. " kept a worse design" end
				end
				if spec.power ~= best.asked.power and best.asked.power ~= best.mission.power then broken[#broken + 1] = name .. " moved the goal" end
			end
		end
		do -- the road score measures the widest thing on the vehicle, an overhanging turret included
			local c = concept.Optimise("ifv", 3, 1)
			c.bodies[#c.bodies + 1] = { faces = { { corners = { { x = -120, y = 0, z = 0 }, { x = 120, y = 0, z = 0 }, { x = 120, y = 9, z = 0 } } } } }
			local got
			for _, row in ipairs(concept.Score(c, c.asked)) do
				if row.problem == "Fit down a road" then got = row.got end
			end
			check(got == "6.1 m", "concept: the road score counts a part wider than the hull (" .. tostring(got) .. ")")
		end
		check(#broken == 0, "concept: every mission searches and scores (" .. table.concat(broken, ", ") .. ")")
	end

	do -- an aircraft is one machine: every structural piece reaches the fuselage, directly or through a strut or boom
		local loose = {}
		local function Points(body)
			local out = {}
			for _, face in ipairs(body.faces) do
				for i, p in ipairs(face.corners) do
					local q = face.corners[i % #face.corners + 1]
					for t = 0, 4 do out[#out + 1] = { x = p.x + (q.x - p.x) * t / 4, y = p.y + (q.y - p.y) * t / 4, z = p.z + (q.z - p.z) * t / 4 } end
				end
			end
			return out
		end
		local function Bounds(body)
			local lo, hi = { x = 1e9, y = 1e9, z = 1e9 }, { x = -1e9, y = -1e9, z = -1e9 }
			for _, p in ipairs(Points(body)) do
				for _, k in ipairs({ "x", "y", "z" }) do lo[k], hi[k] = math.min(lo[k], p[k] - 1.5), math.max(hi[k], p[k] + 1.5) end
			end
			return lo, hi
		end
		local connects = { leg = true, strut = true, boom = true, mast = true, chin = true, skid = true, centre = true }
		for _, name in ipairs({ "fighter", "attack_aircraft", "transport_aircraft", "attack_helicopter", "transport_helicopter" }) do
			for seed = 1, 6 do
				local c = concept.Design(name, seed)
				local hull = c.shells[1].outer
				local z0, z1 = hull.stations[1].z, hull.stations[#hull.stations].z
				local waiting, via = {}, {}
				for _, body in ipairs(c.bodies) do
					if not body.detail and body ~= hull and body.name ~= "turret" then waiting[#waiting + 1] = body end
				end
				local moved = true
				while moved do
					moved = false
					for i = #waiting, 1, -1 do
						local body, on = waiting[i], false
						for _, p in ipairs(Points(body)) do
							if p.z >= z0 and p.z <= z1 then
								local top, bottom, half = TW.Views.At(hull, p.z)
								on = on or (p.y <= top + 1.5 and p.y >= bottom - 1.5 and math.abs(p.x) <= half + 1.5)
							end
							for _, box in ipairs(via) do
								on = on or (p.x >= box[1].x and p.x <= box[2].x and p.y >= box[1].y and p.y <= box[2].y and p.z >= box[1].z and p.z <= box[2].z)
							end
							if on then break end
						end
						if on then
							if connects[body.name] then via[#via + 1] = { Bounds(body) } end
							table.remove(waiting, i)
							moved = true
						end
					end
				end
				for _, body in ipairs(waiting) do loose[#loose + 1] = name .. " " .. seed .. " " .. body.name end
			end
		end
		check(#loose == 0, "concept: no piece of an aircraft hangs in the air (" .. #loose .. ": " .. table.concat(loose, ", ", 1, math.min(8, #loose)) .. ")")
	end

	do -- the reasons decide the layout: change only what is wanted and a different vehicle wins
		local function Best(name, want) return (concept.Optimise(name, 5, 30, nil, nil, want)) end
		local c = Best("tank_destroyer", { ambush = 6, allround = 0 })
		check(c.mission.mount == "casemate", "concept: an ambusher drops the turret (" .. c.mission.mount .. ")")
		c = Best("tank_destroyer", { ambush = 0, allround = 6 })
		check(c.mission.mount ~= "casemate", "concept: a gun that must fire all round gets a turret (" .. c.mission.mount .. ")")
		c = Best("ifv", { march = 8, mud = 0 })
		check(c.support.kind == "wheels", "concept: long road marches ask for wheels (" .. c.support.kind .. ")")
		c = Best("ifv", { march = 0, mud = 8 })
		check(c.support.kind == "tracks", "concept: soft ground asks for tracks (" .. c.support.kind .. ")")
		c = Best("apc", { mines = 8 })
		check(c.mission.floor == "v", "concept: a mine threat asks for a V floor (" .. tostring(c.mission.floor) .. ")")
		c = Best("mbt", { shield = 8 })
		check(c.mission.engineAt == "front", "concept: a crew that must survive hits puts the engine ahead of itself (" .. tostring(c.mission.engineAt) .. ")")
		check(#concept.Why(c) >= 3, "concept: a design can say why it looks as it does")
		c = Best("mbt", { see = 8, shield = 0, ambush = 0 })
		check(c.mission.mount == "turret", "concept: a commander who must spot first rides in the turret (" .. c.mission.mount .. ")")
		local mounts, kinds = {}, 0
		for seed = 1, 10 do
			local d = concept.Optimise("mbt", seed, 25)
			if not mounts[d.mission.mount] then mounts[d.mission.mount], kinds = true, kinds + 1 end
		end
		check(kinds >= 2, "concept: one role does not always end in one layout (" .. kinds .. " mounts)")
		-- ammunition is never the first thing a shot from ahead meets, and a troop carrier keeps its rear for the door
		local function Middle(d, name)
			for _, record in ipairs(d.placed) do
				if record.item.name == name then return (record.box.min.z + record.box.max.z) / 2 end
			end
		end
		local exposed, back, seen = 0, 0, 0
		for _, name in ipairs({ "mbt", "tank_destroyer", "ifv", "apc" }) do
			for seed = 1, 12 do
				local d = concept.Design(name, seed)
				if d and Middle(d, "magazine") and Middle(d, "engine1") then
					seen = seen + 1
					if Middle(d, "magazine") > Middle(d, "engine1") and d.mission.engineAt == "front" then exposed = exposed + 1 end
				end
				if d and d.mission.passengers and Middle(d, "engine1") < Middle(d, "troops") then back = back + 1 end
			end
		end
		check(seen > 10 and exposed == 0, "concept: ammunition is not stowed ahead of a front engine (" .. exposed .. " of " .. seen .. ")")
		check(back == 0, "concept: a troop carrier's engine is ahead of its troops (" .. back .. ")")
		local sunk, casemates = 0, 0
		for _, drive in ipairs({ "tracks", "wheels" }) do
			for seed = 1, 20 do
				local d = concept.Design("tank_destroyer", seed, { mount = "casemate", drive = drive })
				for _, record in ipairs(d and d.placed or {}) do
					if record.item.name == "gun" then
						casemates = casemates + 1
						if (record.box.min.y + record.box.max.y) / 2 < 28 then sunk = sunk + 1 end
					end
				end
			end
		end
		local tippy = 0
		for seed = 1, 20 do
			for _, row in ipairs((concept.Design("recon", seed) or { checks = {} }).checks) do
				if row.check:find("side slope", 1, true) and not row.ok then tippy = tippy + 1 end
			end
		end
		check(tippy == 0, "concept: a tall scout car sets its wheels wide enough not to roll (" .. tippy .. " of 20)")
		check(casemates > 20 and sunk == 0, "concept: a hull gun fires well above the belly (" .. sunk .. " of " .. casemates .. ")")
	end

	local asked = concept.Design("mbt", 3, { gun = { id = "Cannon", caliber = 140, rounds = 20 } })
	check(asked and asked.mission.gun.caliber == 140, "concept: a requirement can be overridden")
	check(concept.Design("zeppelin", 1) == nil, "concept: an unknown mission is refused, not guessed")
end
