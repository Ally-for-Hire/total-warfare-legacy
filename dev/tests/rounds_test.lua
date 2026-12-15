-- Rounds come first: what a gun must defeat picks the round, and a designed vehicle's gun follows from it.
return function(check)
	if not bit then bit = require("bit") end
	local saved = TW
	TW = {}
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_rounds_table", "sv_rounds",
		"sv_chassis", "sv_form", "sv_toolkit", "sv_designer", "sv_pack", "sv_loft", "sv_views", "sv_arrange", "sv_mission", "sv_support",
		"sv_support_air", "sv_concept_parts", "sv_concept_form", "sv_concept", "sv_score", "sv_detail", "sv_detail_kinds", "sv_detail_air" }) do
		dofile("lua/tw/" .. name .. ".lua")
	end
	local r = TW.Rounds
	local short = {}
	for class, gun in pairs(TW.Chassis.GUNS) do
		for tier = 0, 3 do
			local threat = r.Threat(class, tier)
			local pick = r.Pick(gun.weapon, gun.calibers[tier + 1], threat)
			if threat and not (pick and pick.defeats) then short[#short + 1] = class .. " " .. tier end
		end
	end
	check(#short == 0, "rounds: every war gun gets through what it is for (" .. table.concat(short, ", ") .. ")")
	check(r.Pick("Cannon", 105, 400).ammo ~= "AP" and r.Pick("Machinegun", 12.7, 15).ammo == "AP",
		"rounds: a tank front takes a sabot or core, light plate the plain shot")
	check(r.Pick("ACF.Guns.Howitzer", 155).ammo == "HE", "rounds: a howitzer kills by blast")
	local weak, designed, noLine = {}, 0, 0
	for _, name in ipairs(TW.Mission.ORDER) do
		for seed = 1, 6 do
			local m = TW.Mission.Draw(name, TW.Style.Rng(seed * 31))
			if m.gun and m.threat then
				designed = designed + 1
				local round = m.gun.round
				if not (round and round.defeats) then weak[#weak + 1] = name .. " " .. seed end
				if not (r.Line(m.gun.caliber, round) or ""):find("penetration against") then noLine = noLine + 1 end
			end
		end
	end
	check(designed > 40 and #weak == 0, string.format("rounds: every designed gun gets through its mission's target (%d asked; %s)", designed, table.concat(weak, ", ")))
	check(noLine == 0, "rounds: every blueprint can state the round, its penetration and the target")
	local spec = TW.Chassis.Armament and TW.Mission.Draw("mbt", TW.Style.Rng(31))
	local small = TW.Mission.Draw("mbt", TW.Style.Rng(31), { threat = 300 })
	local big = TW.Mission.Draw("mbt", TW.Style.Rng(31), { threat = 560 })
	check(spec and big.gun.caliber > small.gun.caliber, string.format("rounds: a harder target asks for a bigger gun (%d mm against %d mm)", big.gun.caliber, small.gun.caliber))
	-- a second weapon that is a real gun: coaxial on every tank, carrier gun and howitzer, clear of the main gun
	local toDupe = TW.Slabs.ToDupe
	TW.Slabs.ToDupe = function(p) return p end
	local missing, touching = {}, {}
	for _, class in ipairs({ "tank", "ifv", "spg" }) do
		for seed = 1, 6 do
			local design = TW.Layout.Fit(TW.Style.Vehicle(seed * 131, { class = class, tier = 2 }), 2)
			local shape = TW.Style.Shape(design, 2)
			local armament = TW.Chassis.Armament(design.parts or {}, shape, class, 2)
			local coax = armament and armament.coax
			if not (coax and coax.weapon == "ACF.Guns.Machinegun" and coax.crate) then missing[#missing + 1] = class .. " " .. seed
			elseif math.abs(coax.pos.x - armament.pos.x) < TW.Chassis.GUNS[class].side * armament.caliber / TW.Chassis.GUNS[class].base + 2 then
				touching[#touching + 1] = class .. " " .. seed
			end
		end
	end
	TW.Slabs.ToDupe = toDupe
	check(#missing == 0, "rounds: every gun tank, carrier and howitzer carries a real coaxial machine gun (" .. table.concat(missing, ", ") .. ")")
	check(#touching == 0, "rounds: the coaxial gun stands clear of the main gun (" .. table.concat(touching, ", ") .. ")")
	TW = saved
end
