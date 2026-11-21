-- One registry for everything PB learns per map (review P1-8, STATE 155; owner STATE 194). sv_persist.lua named every
-- learned table by hand in SaveAdapt and LoadAdapt; a new learner (the hull record) had to be added twice there or it
-- was silently never saved. Each learner now registers itself where it is made (Adapt.Persist); the save is
-- Adapt.ExportAll and the load Adapt.ImportAll, with the same file keys as before.
return function(check)
	local adapt = PB.Adapt
	local got
	adapt.Persist("RegTest", function() return { 1, 2 } end, function(d) got = d end)
	adapt.Persist("RegBroken", function() return { 3 } end, function() error("bad file") end)
	local all = adapt.ExportAll()
	check(all.Version == 1 and all.RegTest and all.RegTest[2] == 2, "adapt registry: a registered learner is saved under its name")
	adapt.ImportAll({ RegBroken = { 3 }, RegTest = { 9 } })
	check(got and got[1] == 9, "adapt registry: and read back, even when another learner's import throws")
	adapt.ImportAll({})
	check(got[1] == 9, "adapt registry: a learner missing from the file is left as it is")
	adapt.Persisted.RegTest, adapt.Persisted.RegBroken = nil, nil
	for _, key in ipairs({ "Route", "Choke", "Hull", "Counter", "Assault" }) do
		check(adapt.Persisted[key] ~= nil, "adapt registry: " .. key .. " registers itself")
	end
end
