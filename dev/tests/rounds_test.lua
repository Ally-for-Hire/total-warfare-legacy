-- Rounds come first: what a gun must defeat picks the round, and a designed vehicle's gun follows from it.
return function(check)
	if not bit then bit = require("bit") end
	local saved = TW
	TW = {}
	for _, name in ipairs({ "sv_style", "sv_layout", "sv_plates", "sv_slabs", "sv_kit", "sv_rounds_table", "sv_rounds",
		"sv_chassis", "dev/sv_form", "sv_toolkit", "dev/sv_designer", "dev/sv_pack" }) do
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
	local round = r.Pick("Cannon", 105, 400)
	check((r.Line(105, round) or ""):find("penetration against") ~= nil, "rounds: a blueprint can state the round, its penetration and the target")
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
