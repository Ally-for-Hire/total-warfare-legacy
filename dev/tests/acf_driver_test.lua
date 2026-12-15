-- The ACF driver's read side (lua/tw/sv_acf_driver.lua): its numbers are ACF's own class tables, and a drifting snapshot shows.
return function(check, root)
	TW = TW or {}
	local savedAcf, savedTk, savedDriver = ACF, TW.Toolkit, TW.AcfDriver
	dofile(root .. "lua/tw/sv_toolkit.lua")
	local driver = dofile(root .. "lua/tw/sv_acf_driver.lua")

	-- the snapshot alone, as in a headless run
	ACF = nil
	driver.Reset()
	check(driver.Source() == "snapshot", "acf driver: with no ACF the snapshot answers")
	local rha = driver.Armor("RHA")
	check(rha and rha.rho == 7.84 and rha.cost == 38.7 and rha.ke == 1 and rha.ce == 1, "acf driver: RHA from the snapshot")
	local plate = driver.Plate()
	local ids = {}
	for _, m in ipairs(plate) do ids[m.id] = true end
	check(ids.RHA and ids.NERA and ids.SiliconCarbide and ids.DU and not ids.Flesh and not ids.Diesel and not ids.Default, "acf driver: plate materials exclude the contents entries")
	check(#driver.Drift() == 0, "acf driver: no ACF, nothing to compare")

	-- ACF's own file, run under a stand-in registry that records each class: its numbers must equal the snapshot's
	local path = root .. "../ACF-3/lua/acf/entities/armor_types/armor_types.lua"
	local file = io.open(path, "r")
	if not file then print("acf driver: ACF-3 not found beside the addon, drift test skipped") ACF, TW.Toolkit, TW.AcfDriver = savedAcf, savedTk, savedDriver return end
	file:close()
	local made = {}
	local stand = { Classes = { DefineClass = function(name, base, build)
		if type(base) == "function" then build, base = base, nil end
		local class = {}
		if base and base ~= "" then for k, v in pairs(made[base] or {}) do class[k] = v end end
		build(class)
		made[name] = class
	end,
	GetSubtypesAsList = function(baseName)
		local out = {}
		for name, class in pairs(made) do if name ~= baseName and class.ID then out[#out + 1] = class end end
		return out
	end } }
	local savedColor = Color
	Color = function() return {} end
	ACF = stand
	local ran, err = pcall(dofile, path)
	Color = savedColor
	check(ran, "acf driver: ACF's armour file ran under the stand-in registry" .. (ran and "" or (": " .. tostring(err))))
	driver.Reset()
	check(driver.Source() == "live", "acf driver: with ACF's class tables present they answer")
	local drift = driver.Drift()
	check(#drift == 0, "acf driver: the snapshot matches ACF's armour tables" .. (#drift > 0 and (" (" .. drift[1] .. ", " .. #drift .. " differences)") or ""))
	local live = driver.Armor("NERA")
	check(live and live.ke == 0.42 and live.ce == 1 and live.rho == 2.58, "acf driver: NERA read from the live class")
	local era = driver.Armor("LightERA")
	check(era and era.reactive and era.reactive.threshold > 0, "acf driver: reactive armour carries its detonation fields")

	-- a changed ACF shows as drift, and a bad value is left out rather than trusted
	made["ACF.ArmorTypes.RHA"].CostMul = 40
	made["ACF.ArmorTypes.Wood"].Density = "heavy"
	driver.Reset()
	local changed = driver.Drift()
	local text = table.concat(changed, ";")
	check(text:find("RHA.CostMul: snapshot 38.7, ACF 40", 1, true), "acf driver: a changed ACF cost is reported as drift")
	check(driver.Armor("Wood") == nil, "acf driver: a material with a non-number density is left out")

	ACF, TW.Toolkit, TW.AcfDriver = savedAcf, savedTk, savedDriver
	driver.Reset()
end
